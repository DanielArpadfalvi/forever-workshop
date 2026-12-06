-- Real-Life Buffs: buffs for the player, not the character.
-- Small buff icons count down; when one fades (out of combat) you get a gentle,
-- silly reminder: drink water, fix your posture, rest your eyes, stretch.
-- Click "Done" to refresh the buff, or snooze it for 10 minutes.

local RLB = {}
_G.RealLifeBuffs = RLB
RLB.VERSION = "0.1.0"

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
local expires = {}   -- [key] = GetTime() when the buff fades
local queued = {}    -- faded during combat, shown afterwards

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8ad1ffReal-Life Buffs:|r " .. msg) end
local function duration(b) return (db.minutes[b.key] or b.minutes) * 60 end

function RLB.Apply(key, seconds)
  for _, b in ipairs(RLB.BUFFS) do
    if b.key == key then expires[key] = GetTime() + (seconds or duration(b)) end
  end
end

function RLB.Done(key)
  local today = date("%Y-%m-%d")
  if db.day ~= today then db.day = today; db.done = {} end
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
  done:SetScript("OnClick", function() RLB.Done(popup.key); popup:Hide(); RLB.Next() end)
  local snooze = CreateFrame("Button", nil, popup, "UIPanelButtonTemplate")
  snooze:SetSize(150, 24); snooze:SetPoint("BOTTOMRIGHT", -16, 12); snooze:SetText("Snooze 10 min")
  snooze:SetScript("OnClick", function() RLB.Apply(popup.key, 600); popup:Hide(); RLB.Next() end)
end

function RLB.Remind(b)
  if not popup then buildPopup() end
  popup.key = b.key
  popup.icon:SetTexture(b.icon)
  popup.title:SetText(b.name .. " has faded")
  popup.text:SetText(b.fade)
  popup:Show()
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_QUEST_LOG_OPEN or 875, "Master") end
end

function RLB.Next()
  if popup and popup:IsShown() then return end
  if InCombatLockdown and InCombatLockdown() then return end
  local key = table.remove(queued, 1)
  if not key then return end
  for _, b in ipairs(RLB.BUFFS) do if b.key == key then RLB.Remind(b) end end
end

function RLB.Check()
  if not db.enabled then return end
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
  bar:SetSize(4 * 34, 44)
  bar:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -230, -80)
  bar:SetMovable(true); bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", bar.StartMoving)
  bar:SetScript("OnDragStop", bar.StopMovingOrSizing)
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
      GameTooltip:AddLine(b.name)
      GameTooltip:AddLine(("Every %d min. Done today: %d. Click if you just did it."):format(db.minutes[b.key] or b.minutes, db.done[b.key] or 0), 1, 1, 1, true)
      GameTooltip:Show()
    end)
    s:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    s:SetScript("OnClick", function() RLB.Done(b.key) end)
    bar.slots[i] = s
  end
  bar:SetScript("OnUpdate", function(self, e)
    self.t = (self.t or 0) + e
    if self.t >= 1 then self.t = 0; RLB.Check(); RLB.UpdateBar() end
  end)
end

function RLB.UpdateBar()
  if not bar then return end
  if not db.enabled then bar:Hide(); return end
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

-- Events ----------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "RealLifeBuffs" then return end
    RealLifeBuffsDB = RealLifeBuffsDB or {}
    db = RealLifeBuffsDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = (type(v) == "table") and {} or v end end
  elseif event == "PLAYER_LOGIN" and db then
    for _, b in ipairs(RLB.BUFFS) do RLB.Apply(b.key) end -- a fresh session starts fully buffed
    buildBar()
    RLB.UpdateBar()
  elseif event == "PLAYER_REGEN_ENABLED" and db then
    RLB.Next()
  end
end)

SLASH_REALLIFEBUFFS1 = "/rlb"
SLASH_REALLIFEBUFFS2 = "/reallifebuffs"
SlashCmdList.REALLIFEBUFFS = function(input)
  local cmd, a, b = (input or ""):lower():match("^%s*(%S*)%s*(%S*)%s*(%S*)")
  local valid = {}
  for _, x in ipairs(RLB.BUFFS) do valid[x.key] = x end
  if cmd == "toggle" then
    db.enabled = not db.enabled; say("buffs " .. (db.enabled and "on" or "off")); RLB.UpdateBar()
  elseif cmd == "off" or cmd == "on" then
    if valid[a] then db.off[a] = (cmd == "off") or nil; say(valid[a].name .. " " .. cmd); RLB.UpdateBar()
    else say("buffs: water, posture, eyes, stretch") end
  elseif cmd == "every" and valid[a] and tonumber(b) then
    db.minutes[a] = math.max(5, tonumber(b)); RLB.Apply(a); say(("%s every %d min"):format(valid[a].name, db.minutes[a]))
  elseif cmd == "stats" then
    local parts = {}
    for _, x in ipairs(RLB.BUFFS) do parts[#parts + 1] = ("%s %d"):format(x.name, db.done[x.key] or 0) end
    say("today: " .. table.concat(parts, ", "))
  elseif cmd == "test" then
    RLB.Remind(RLB.BUFFS[1])
  elseif cmd == "sound" then
    db.sound = not db.sound; say("sound " .. (db.sound and "on" or "off"))
  else
    say("v" .. RLB.VERSION .. ": /rlb stats | toggle | off <buff> | on <buff> | every <buff> <min> | test | sound")
    say("buffs: water (45), posture (30), eyes (20), stretch (60)")
  end
end
