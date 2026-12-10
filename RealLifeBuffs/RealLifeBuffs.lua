-- Real-Life Buffs: buffs for the player, not the character.
-- Small buff icons count down; when one fades (out of combat) you get a gentle,
-- silly reminder: drink water, fix your posture, rest your eyes, stretch.
-- Click "Done" to refresh the buff, or snooze it for 10 minutes.

local RLB = {}
_G.RealLifeBuffs = RLB
RLB.VERSION = "0.1.5"
RLB.CMD = "/reallifebuffs"   -- "/rlb" once it is known to be free (PLAYER_LOGIN)

RLB.BUFFS = {
  { key = "water",   name = "Hydrated",        minutes = 45, icon = "Interface\\Icons\\INV_Drink_07",
    fade = "Your Hydrated buff has faded. Drink a glass of water, adventurer." },
  { key = "posture", name = "Proper Posture",  minutes = 30, icon = "Interface\\Icons\\Spell_Holy_Devotion",
    fade = "Proper Posture faded. Shoulders back, feet flat, sit like a paladin." },
  { key = "eyes",    name = "Eagle Eye",       minutes = 20, icon = "Interface\\Icons\\Ability_Hunter_EagleEye",
    fade = "Eagle Eye faded. Look at something 6 metres away for 20 seconds." },
  { key = "stretch", name = "Limber",          minutes = 60, icon = "Interface\\Icons\\Ability_Rogue_Sprint",
    fade = "Limber faded. Stand up and stretch. Your character can wait." },
}
local DEFAULTS = { enabled = true, sound = true, off = {}, minutes = {}, done = {}, day = nil }
local db
local char = {}      -- per character: { paused = true } after /rlb off
local expires = {}   -- [key] = GetTime() when the buff fades
local queued = {}    -- faded during combat, shown afterwards

local RESUME = 900        -- a /reload or relog within 15 minutes goes on with the running timers
local AWAY_REFRESH = 300  -- away this long: you stood up, so posture, eyes and stretch count as done
local awaySince

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8ad1ffReal-Life Buffs:|r " .. msg) end
local function duration(b) return (db.minutes[b.key] or b.minutes) * 60 end
local function paused() return char.paused and true or false end
RLB.Paused = paused

function RLB.Apply(key, seconds)
  for _, b in ipairs(RLB.BUFFS) do
    if b.key == key then expires[key] = GetTime() + (seconds or duration(b)) end
  end
end

-- GetTime() starts over with every /reload; the time left on each buff is saved with the clock time instead.
function RLB.Save()
  local now, left = GetTime(), {}
  for key, at in pairs(expires) do left[key] = at - now end
  db.timers = { at = time(), left = left }
end

function RLB.Restore()
  local saved = db.timers
  db.timers = nil
  if type(saved) ~= "table" or type(saved.at) ~= "number" or type(saved.left) ~= "table" then return false end
  local gone = time() - saved.at
  if gone < 0 or gone > RESUME then return false end
  local now = GetTime()
  for _, b in ipairs(RLB.BUFFS) do
    local left = saved.left[b.key]
    if type(left) == "number" and left == left then expires[b.key] = now + math.min(duration(b), math.max(0, left - gone)) else RLB.Apply(b.key) end
  end
  return true
end

local function newDay()
  local today = date("%Y-%m-%d")
  if db.day ~= today then db.day = today; db.done = {} end
end

function RLB.Done(key)
  newDay()
  db.done[key] = (db.done[key] or 0) + 1
  RLB.Apply(key)
  RLB.UpdateBar()
end

-- Reminder popup -----------------------------------------------------------------------------
local popup
local function buildPopup()
  popup = CreateFrame("Frame", "RealLifeBuffsPopup", UIParent, "BasicFrameTemplateWithInset")
  popup:SetSize(360, 130)
  popup:SetPoint("TOP", UIParent, "TOP", 0, -130)
  popup:SetFrameStrata("DIALOG")
  popup.icon = popup:CreateTexture(nil, "ARTWORK")
  popup.icon:SetSize(40, 40); popup.icon:SetPoint("TOPLEFT", 16, -32)
  popup.title = popup:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  popup.title:SetPoint("TOP", 0, -5)
  popup.text = popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  popup.text:SetPoint("TOPLEFT", 66, -32); popup.text:SetWidth(276); popup.text:SetJustifyH("LEFT")
  local done = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
  done:SetSize(150, 24); done:SetPoint("BOTTOMLEFT", 16, 12); done:SetText("Done, buff me!")
  done:SetScript("OnClick", function() popup.handled = true; RLB.Done(popup.key); popup:Hide(); RLB.Next() end)
  local snooze = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
  snooze:SetSize(150, 24); snooze:SetPoint("BOTTOMRIGHT", -16, 12); snooze:SetText("Snooze 10 min")
  snooze:SetScript("OnClick", function() popup.handled = true; RLB.Apply(popup.key, 600); popup:Hide(); RLB.Next() end)
  -- closed with the X (or Escape): this reminder is dismissed; the buff starts over and comes back next interval
  popup:SetScript("OnHide", function()
    -- hidden with the whole UI (Alt+Z, a screenshot, a cinematic): it comes back with it, no change
    if UIParent and UIParent.IsShown and not UIParent:IsShown() then return end
    if not popup.handled and popup.key then RLB.Apply(popup.key); RLB.UpdateBar() end
    popup.handled = nil
  end)
  if UISpecialFrames then table.insert(UISpecialFrames, "RealLifeBuffsPopup") end
end

function RLB.Remind(b)
  if not popup then buildPopup() end
  popup.key = b.key
  popup.handled = nil
  popup.icon:SetTexture(b.icon)
  popup.title:SetText(b.name .. " has faded")
  popup.text:SetText(b.fade)
  popup:Show()
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_QUEST_LOG_OPEN or 875, "Master") end
end

function RLB.Next()
  if popup and popup:IsShown() then return end
  if InCombatLockdown and InCombatLockdown() then return end
  if awaySince or paused() then return end
  while #queued > 0 do
    local key = table.remove(queued, 1)
    -- /rlb popup off: a faded buff only shows "!" on the bar
    if db.enabled and not db.off[key] and db.popup ~= false then
      for _, b in ipairs(RLB.BUFFS) do if b.key == key then RLB.Remind(b) end end
      return
    end
  end
end

local function isAFK()
  if not UnitIsAFK then return false end
  local ok, v = pcall(UnitIsAFK, "player")
  if not ok or (issecretvalue and issecretvalue(v)) then return false end
  return v and true or false
end

-- Away from keyboard: no popups. Back after 5+ minutes: posture, eyes and stretch are refreshed.
function RLB.AwayChanged()
  local afk = isAFK()
  if afk and not awaySince then
    awaySince = GetTime()
  elseif not afk and awaySince then
    local away = GetTime() - awaySince
    awaySince = nil
    if away >= AWAY_REFRESH then
      for _, key in ipairs({ "posture", "eyes", "stretch" }) do
        RLB.Apply(key)
        for i = #queued, 1, -1 do if queued[i] == key then table.remove(queued, i) end end
      end
    end
    RLB.UpdateBar()
    RLB.Next()
  end
end

function RLB.Check()
  if not db.enabled or paused() then return end
  local now = GetTime()
  for _, b in ipairs(RLB.BUFFS) do
    if not db.off[b.key] and expires[b.key] and now >= expires[b.key] then
      expires[b.key] = nil
      local already = false
      for _, k in ipairs(queued) do if k == b.key then already = true end end
      if not already then queued[#queued + 1] = b.key end
    end
  end
  RLB.Next()
end

-- Buff bar ----------------------------------------------------------------------------------------
local bar
local function buildBar()
  bar = CreateFrame("Frame", "RealLifeBuffsBar", UIParent)
  bar:SetSize(4 * 34 + 14, 44)
  bar:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -230, -80)
  bar:SetMovable(true); bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", bar.StartMoving)
  bar:SetScript("OnDragStop", bar.StopMovingOrSizing)
  -- small close button: the bar stays hidden (reminders still come) until /rlb show
  local x = CreateFrame("Button", nil, bar)
  x:SetSize(14, 14); x:SetPoint("TOPRIGHT", 0, 0)
  x:SetNormalFontObject("GameFontNormalSmall"); x:SetText("x")
  x:SetScript("OnClick", function() db.hideBar = true; RLB.UpdateBar(); say("bar hidden. " .. RLB.CMD .. " show brings it back.") end)
  bar.close = x
  bar.slots = {}
  for i, b in ipairs(RLB.BUFFS) do
    local s = CreateFrame("Button", nil, bar)
    s:SetSize(30, 30)
    s:SetPoint("TOPLEFT", (i - 1) * 34, 0)
    s.tex = s:CreateTexture(nil, "ARTWORK"); s.tex:SetAllPoints(); s.tex:SetTexture(b.icon)
    s.time = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    s.time:SetPoint("TOP", s, "BOTTOM", 0, -1)
    s:SetScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
      newDay()   -- after midnight "today" starts at 0, not with yesterday's count
      GameTooltip:AddLine(b.name)
      GameTooltip:AddLine(("Every %d min. Done today: %d. Click if you just did it."):format(db.minutes[b.key] or b.minutes, db.done[b.key] or 0), 1, 1, 1, true)
      GameTooltip:Show()
    end)
    s:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    s:SetScript("OnClick", function() RLB.Done(b.key) end)
    bar.slots[i] = s
  end
end

function RLB.UpdateBar()
  if not bar then return end
  if not db.enabled or paused() or db.hideBar then bar:Hide(); return end
  bar:Show()
  local now = GetTime()
  for i, b in ipairs(RLB.BUFFS) do
    local s = bar.slots[i]
    if db.off[b.key] then s:Hide()
    else
      s:Show()
      local left = expires[b.key] and (expires[b.key] - now) or 0
      if left > 0 then
        s.tex:SetDesaturated(false)
        s.time:SetText(left >= 60 and (math.floor(left / 60) .. "m") or (math.floor(left) .. "s"))
      else
        s.tex:SetDesaturated(true)
        s.time:SetText("|cffff6060!|r")
      end
    end
  end
end

-- Saved settings, checked on load: a broken interval (0 minutes) would open a reminder every second.
function RLB.Sanitize(d)
  for k, v in pairs(DEFAULTS) do
    if type(v) == "table" then if type(d[k]) ~= "table" then d[k] = {} end
    elseif type(v) == "boolean" and type(d[k]) ~= "boolean" then d[k] = v end
  end
  local valid = {}
  for _, b in ipairs(RLB.BUFFS) do valid[b.key] = true end
  for k, m in pairs(d.minutes) do
    m = tonumber(m)
    if valid[k] and m and m == m then d.minutes[k] = math.min(600, math.max(5, math.floor(m))) else d.minutes[k] = nil end
  end
  for k, n in pairs(d.done) do
    n = tonumber(n)
    if valid[k] and n and n == n and n >= 0 then d.done[k] = math.min(1000000, math.floor(n)) else d.done[k] = nil end
  end
  for k, v in pairs(d.off) do if not valid[k] or v ~= true then d.off[k] = nil end end
  if d.day ~= nil and type(d.day) ~= "string" then d.day = nil end
  if d.popup ~= nil and type(d.popup) ~= "boolean" then d.popup = nil end
  if d.hideBar ~= nil and d.hideBar ~= true then d.hideBar = nil end
end

-- Is a slash command free (not used by the game or another addon)? Checked at PLAYER_LOGIN.
function RLB.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.REALLIFEBUFFS then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "REALLIFEBUFFS" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Events ----------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:RegisterEvent("PLAYER_FLAGS_CHANGED")
ev:RegisterEvent("PLAYER_LOGOUT")
RLB.events = ev
-- the clock runs on the event frame, so reminders keep coming with the bar or the whole UI hidden
local elapsed = 0
ev:SetScript("OnUpdate", function(_, e)
  if not db or paused() then return end
  elapsed = elapsed + e
  if elapsed >= 1 then elapsed = 0; RLB.Check(); RLB.UpdateBar() end
end)
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "RealLifeBuffs" then return end
    if type(RealLifeBuffsDB) ~= "table" then RealLifeBuffsDB = {} end
    db = RealLifeBuffsDB
    RLB.Sanitize(db)
    if type(RealLifeBuffsCharDB) ~= "table" then RealLifeBuffsCharDB = {} end
    char = RealLifeBuffsCharDB
  elseif event == "PLAYER_LOGIN" and db then
    if SLASH_REALLIFEBUFFS2 == "/rlb" or RLB.SlashFree("/rlb") then SLASH_REALLIFEBUFFS2 = "/rlb"; RLB.CMD = "/rlb" end
    if not RLB.Restore() then
      for _, b in ipairs(RLB.BUFFS) do RLB.Apply(b.key) end -- a fresh session starts fully buffed
    end
    buildBar()
    RLB.UpdateBar()
  elseif event == "PLAYER_LOGOUT" and db then
    RLB.Save()
  elseif event == "PLAYER_REGEN_ENABLED" and db then
    RLB.Next()
  elseif event == "PLAYER_FLAGS_CHANGED" and db and arg1 == "player" then
    RLB.AwayChanged()
  end
end)

SLASH_REALLIFEBUFFS1 = "/reallifebuffs"
SlashCmdList.REALLIFEBUFFS = function(input)
  local cmd, a, b = (input or ""):lower():match("^%s*(%S*)%s*(%S*)%s*(%S*)")
  local valid = {}
  for _, x in ipairs(RLB.BUFFS) do valid[x.key] = x end
  if (cmd == "off" or cmd == "pause") and a == "" then
    char.paused = true
    for i = #queued, 1, -1 do queued[i] = nil end
    if popup and popup:IsShown() then popup.handled = true; popup:Hide() end
    RLB.UpdateBar(); say("paused on this character. " .. RLB.CMD .. " on to resume.")
  elseif (cmd == "on" or cmd == "resume") and a == "" then
    char.paused = nil
    for _, x in ipairs(RLB.BUFFS) do RLB.Apply(x.key) end   -- start fresh
    RLB.UpdateBar(); say("on again for this character.")
  elseif cmd == "" and paused() then say("paused – " .. RLB.CMD .. " on to resume")
  elseif cmd == "hide" or cmd == "show" then
    db.hideBar = (cmd == "hide") or nil; RLB.UpdateBar(); say("bar " .. (db.hideBar and "hidden" or "shown"))
  elseif cmd == "popup" and (a == "on" or a == "off") then
    db.popup = (a == "on"); say("reminder popups " .. a .. (a == "off" and " (faded buffs show ! on the bar)" or ""))
  elseif cmd == "toggle" then
    db.enabled = not db.enabled
    -- back on: start fresh instead of firing everything that ran out meanwhile
    if db.enabled then for i = #queued, 1, -1 do queued[i] = nil end; for _, x in ipairs(RLB.BUFFS) do RLB.Apply(x.key) end end
    say("buffs " .. (db.enabled and "on" or "off")); RLB.UpdateBar()
  elseif cmd == "off" or cmd == "on" then
    if valid[a] then
      db.off[a] = (cmd == "off") or nil
      if cmd == "on" then RLB.Apply(a) end
      say(valid[a].name .. " " .. cmd); RLB.UpdateBar()
    else say("buffs: water, posture, eyes, stretch") end
  elseif cmd == "every" and valid[a] and tonumber(b) then
    db.minutes[a] = math.min(600, math.max(5, math.floor(tonumber(b)))); RLB.Apply(a); RLB.UpdateBar(); say(("%s every %d min"):format(valid[a].name, db.minutes[a]))
  elseif cmd == "stats" then
    newDay()
    local parts = {}
    for _, x in ipairs(RLB.BUFFS) do parts[#parts + 1] = ("%s %d"):format(x.name, db.done[x.key] or 0) end
    say("today: " .. table.concat(parts, ", "))
  elseif cmd == "test" then
    RLB.Remind(RLB.BUFFS[1])
  elseif cmd == "sound" then
    db.sound = not db.sound; say("sound " .. (db.sound and "on" or "off"))
  else
    local c = RLB.CMD
    say("v" .. RLB.VERSION .. ": " .. c .. " stats | toggle | off <buff> | on <buff> | every <buff> <min> | test | sound")
    say(c .. " off | on  pause on this character · " .. c .. " hide | show  the bar · " .. c .. " popup off | on  reminder popups")
    say("buffs: water (45), posture (30), eyes (20), stretch (60)")
  end
end
