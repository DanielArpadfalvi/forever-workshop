-- Wanderlust: three small adventures a day, ticked off automatically.
-- Everything is detected from emotes, zones, loot, reading and resting:
-- no combat data, no quests, nothing to min-max.

local WL = _G.Wanderlust
WL.VERSION = "0.1.5"

local DEFAULTS = { tracker = true, sound = true, day = nil, progress = {}, seen = {}, subzones = {},
  streak = 0, lastFullDay = nil, totalDone = 0 }
local db
local cdb   -- per character: { paused = true }
local today -- list of 3 adventures
local lastTick

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8fc8ffWanderlust:|r " .. msg) end
-- Values the 12.x client hides ("secret") are treated as unknown.
local function secret(v) return issecretvalue and issecretvalue(v) end
local function known(v) if v ~= nil and not secret(v) then return v end end
local function dateKey(t) return date("%Y-%m-%d", t) end
-- The date `days` days from today. Counted from today's local noon, so a 23- or 25-hour day
-- (daylight saving switch) never skips or repeats a date.
local function shiftedKey(days)
  local now = time()
  local t = date("*t", now)
  local noon = now + (12 - t.hour) * 3600 - t.min * 60 - t.sec
  return dateKey(noon + days * 86400)
end
WL.ShiftedKey = shiftedKey

-- Paused on this character: no tracker, toasts or sounds; adventures are still ticked off quietly.
function WL.Paused() return cdb ~= nil and cdb.paused == true end

-- Saved data: damaged or foreign values fall back to the defaults (a fresh table is built for each list).
local KNOWN = {}
for _, a in ipairs(WL.ADVENTURES) do KNOWN[a.id] = a end
local function isDay(v) return type(v) == "string" and v:match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil end
function WL.Sanitize(d)
  for _, k in ipairs({ "tracker", "sound" }) do if type(d[k]) ~= "boolean" then d[k] = DEFAULTS[k] end end
  if not isDay(d.day) then d.day = nil end
  if not isDay(d.lastFullDay) then d.lastFullDay = nil end
  for _, k in ipairs({ "streak", "totalDone" }) do
    local v = d[k]
    d[k] = (type(v) == "number" and v >= 0 and v < 1e9 and v == math.floor(v)) and v or 0
  end
  local progress = {}
  if type(d.progress) == "table" then
    for id, v in pairs(d.progress) do
      if KNOWN[id] and type(v) == "number" and v >= 0 then progress[id] = math.min(v, KNOWN[id].goal) end
    end
  end
  d.progress = progress
  local seen = {}
  if type(d.seen) == "table" then
    for id, keys in pairs(d.seen) do
      if KNOWN[id] and type(keys) == "table" then
        local t, n = {}, 0
        for key, v in pairs(keys) do
          if type(key) == "string" and v == true and n < 200 then t[key] = true; n = n + 1 end
        end
        seen[id] = t
      end
    end
  end
  d.seen = seen
  local sub, n = {}, 0
  if type(d.subzones) == "table" then
    for key, v in pairs(d.subzones) do
      if type(key) == "string" and v == true and n < 5000 then sub[key] = true; n = n + 1 end
    end
  end
  d.subzones = sub
  return d
end

-- Day handling ------------------------------------------------------------------------------
function WL.EnsureDay()
  local key = dateKey()
  if db.day ~= key then
    db.day = key
    db.progress = {}
    db.seen = {}
    today = WL.Pick(key, 3)
    WL.UpdateTracker()   -- a new day: the tracker shows the new set at once (db.day is already set: no loop)
  end
  if not today then today = WL.Pick(key, 3) end
  return today
end

function WL.IsToday(id)
  for _, a in ipairs(WL.EnsureDay()) do if a.id == id then return a end end
  return nil
end

local function allDone()
  for _, a in ipairs(today) do
    if (db.progress[a.id] or 0) < a.goal then return false end
  end
  return true
end

-- The streak still running today: 0 once a full day was missed.
function WL.Streak()
  local last = db.lastFullDay
  if last and (last == dateKey() or last == shiftedKey(-1)) then return db.streak or 0 end
  return 0
end

-- Progress ---------------------------------------------------------------------------------------
function WL.Add(id, amount, uniqueKey)
  local a = WL.IsToday(id)
  if not a then return false end
  local cur = db.progress[id] or 0
  if cur >= a.goal then return false end
  if uniqueKey then
    db.seen[id] = db.seen[id] or {}
    if db.seen[id][uniqueKey] then return false end
    db.seen[id][uniqueKey] = true
  end
  cur = math.min(a.goal, cur + (amount or 1))
  db.progress[id] = cur
  if cur >= a.goal then
    db.totalDone = (db.totalDone or 0) + 1
    WL.Toast("|cff8fc8ffAdventure complete:|r " .. a.text)
    if allDone() then
      local yesterday = shiftedKey(-1)
      if db.lastFullDay == yesterday then db.streak = (db.streak or 0) + 1
      elseif db.lastFullDay ~= db.day then db.streak = 1 end
      db.lastFullDay = db.day
      C_Timer.After(3, function()
        WL.Toast(("All three done! Day streak: |cff8fc8ff%d|r. See you tomorrow, wanderer."):format(db.streak))
      end)
    end
  end
  WL.UpdateTracker()
  return true
end

-- Toast and tracker -------------------------------------------------------------------------------
local toast
function WL.Toast(text)
  if WL.Paused() then return end
  if not toast then
    toast = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    toast:SetSize(420, 54)
    toast:SetPoint("TOP", UIParent, "TOP", 0, -170)
    if toast.SetBackdrop then
      toast:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
      toast:SetBackdropColor(0.05, 0.08, 0.16, 0.92)
      toast:SetBackdropBorderColor(0.56, 0.78, 1, 1)
    end
    toast.text = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    toast.text:SetPoint("CENTER")
    toast.text:SetWidth(390)
    toast:EnableMouse(true)
    toast:SetScript("OnMouseUp", function(self) self:Hide() end)   -- click to dismiss early
    toast:SetScript("OnUpdate", function(self, e)
      self.left = self.left - e
      if self.left < 1 then self:SetAlpha(math.max(self.left, 0)) end
      if self.left <= 0 then self:Hide() end
    end)
  end
  toast.text:SetText(text)
  toast.left = 6
  toast:SetAlpha(1)
  toast:Show()
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_QUEST_LIST_COMPLETE or 618, "Master") end
end

local tracker
function WL.TrackerLines()
  local lines = { "|cff8fc8ffToday's small adventures|r" }
  for _, a in ipairs(WL.EnsureDay()) do
    local cur = db.progress[a.id] or 0
    local done = cur >= a.goal
    local count = ""
    if a.goal > 1 and not done then
      count = a.id == "linger" and (" (%d/%d min)"):format(math.floor(cur / 60), a.goal / 60) or (" (%d/%d)"):format(cur, a.goal)
    end
    lines[#lines + 1] = (done and "|cff7ee07e[x]|r |cff999999" or "|cffffffff[ ]|r ") .. a.text .. count .. (done and "|r" or "")
  end
  return lines
end

function WL.UpdateTracker()
  if not tracker then return end
  if not db.tracker or WL.Paused() then tracker:Hide(); return end
  tracker.text:SetText(table.concat(WL.TrackerLines(), "\n"))
  tracker:SetHeight(tracker.text:GetStringHeight() + 18)
  tracker:Show()
end

local function buildTracker()
  tracker = CreateFrame("Frame", "WanderlustTracker", UIParent, "BackdropTemplate")
  tracker:SetSize(270, 80)
  tracker:SetPoint("RIGHT", UIParent, "RIGHT", -40, 120)
  if tracker.SetBackdrop then
    tracker:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    tracker:SetBackdropColor(0.04, 0.06, 0.12, 0.75)
    tracker:SetBackdropBorderColor(0.45, 0.65, 0.95, 0.9)
  end
  tracker:SetMovable(true); tracker:EnableMouse(true)
  tracker:RegisterForDrag("LeftButton")
  tracker:SetScript("OnDragStart", tracker.StartMoving)
  tracker:SetScript("OnDragStop", tracker.StopMovingOrSizing)
  tracker.text = tracker:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tracker.text:SetPoint("TOPLEFT", 10, -9)
  tracker.text:SetWidth(250)
  tracker.text:SetJustifyH("LEFT")
  tracker.text:SetSpacing(3)
  -- close: hides the tracker until /wl show (remembered)
  tracker.close = CreateFrame("Button", nil, tracker)
  tracker.close:SetSize(16, 16); tracker.close:SetPoint("TOPRIGHT", -3, -3)
  tracker.close:SetNormalFontObject("GameFontNormalSmall"); tracker.close:SetHighlightFontObject("GameFontHighlightSmall")
  tracker.close:SetText("x")
  tracker.close:SetScript("OnClick", function()
    db.tracker = false; WL.UpdateTracker()
    say("tracker hidden. /wl show brings it back.")
  end)
end

-- Detection ---------------------------------------------------------------------------------------
local function stranger(unit)
  if not UnitExists(unit) or not UnitIsPlayer(unit) or UnitIsUnit(unit, "player") then return false end
  if UnitInParty and UnitInParty(unit) then return false end
  if UnitInRaid and UnitInRaid(unit) then return false end
  return true
end

local lastEmote, lastEmoteAt
function WL.OnEmote(token, unit)
  token = known(token)
  if type(token) ~= "string" then return end
  token = token:upper()
  -- the 12.x client may run both DoEmote and C_ChatInfo.PerformEmote for one emote
  local now = GetTime()
  if lastEmote == token and lastEmoteAt and now - lastEmoteAt < 0.2 then return end
  lastEmote, lastEmoteAt = token, now
  unit = known(unit)
  -- the text after the emote is a player name ("/wave Bob"), not always a unit token: use the target when it is
  -- that player, and skip the unit checks when the named player cannot be looked at
  local target = "target"
  if type(unit) == "string" and unit ~= "" then
    local okE, exists = pcall(UnitExists, unit)
    if okE and known(exists) then target = unit
    else
      local tn = known(UnitName("target"))
      local want = unit:lower():match("^([^%-]+)")
      target = (type(tn) == "string" and tn:lower():match("^([^%-]+)") == want) and "target" or "none"
    end
  end
  local guid = UnitExists(target) and known(UnitGUID(target)) or nil
  if token == "WAVE" and stranger(target) then WL.Add("wave", 1, guid)
  elseif token == "CHEER" and UnitExists(target) and UnitIsPlayer(target) and not UnitIsUnit(target, "player") then WL.Add("cheer", 1, guid)
  elseif (token == "THANK" or token == "THANKS" or token == "TY") and stranger(target) then WL.Add("thank", 1, guid)
  elseif token == "HUG" and UnitExists(target) and not UnitIsUnit(target, "player") then WL.Add("hug", 1, guid)
  elseif token == "BOW" and UnitExists(target) and UnitIsPlayer(target)
    and UnitFactionGroup(target) ~= UnitFactionGroup("player") then WL.Add("bow", 1, guid)
  elseif token == "PET" and UnitExists(target) and not UnitIsPlayer(target) then WL.Add("pet", 1, guid)
  elseif token == "DANCE" and IsResting() then WL.Add("dance", 1)
  end
end

function WL.OnZone()
  local zone = GetRealZoneText and GetRealZoneText() or ""
  if zone ~= "" then WL.Add("zones", 1, zone) end
  WL.OnSubzone()
end

function WL.OnSubzone()
  local zone = GetRealZoneText and GetRealZoneText() or ""
  local sub = GetSubZoneText and GetSubZoneText() or ""
  if sub == "" then return end
  local key = zone .. "/" .. sub
  if not db.subzones[key] then
    local firstEver = next(db.subzones) ~= nil -- the very first sample only seeds the list
    db.subzones[key] = true
    if firstEver then WL.Add("discover", 1, key) end
  end
end

function WL.Tick()
  if db then WL.EnsureDay() end   -- past midnight the tracker moves on to the new day by itself
  local now = GetTime()
  if lastTick and IsResting() then
    local d = now - lastTick
    if d > 0 and d < 30 then
      local a = WL.IsToday("linger")
      if a then
        local cur = (db.progress.linger or 0)
        if cur < a.goal then
          local before = math.floor(cur / 60)
          if cur + d >= a.goal then WL.Add("linger", d)
          else
            db.progress.linger = cur + d
            if math.floor((cur + d) / 60) ~= before then WL.UpdateTracker() end
          end
        end
      end
    end
  end
  lastTick = now
end

-- Events ------------------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
WL.events = ev
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED",
  "ZONE_CHANGED_INDOORS", "LOOT_OPENED", "PLAYER_CONTROL_LOST", "ITEM_TEXT_BEGIN", "SCREENSHOT_SUCCEEDED",
  "GROUP_JOINED", "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_LOGIN" }) do ev:RegisterEvent(e) end

-- Is a slash command free (not used by the game or another addon)?
function WL.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.WANDERLUST then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "WANDERLUST" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

local HEARTHSTONE = { [8690] = true, [556] = true }   -- Hearthstone, Astral Recall

ev:SetScript("OnEvent", function(_, event, arg1, arg2, arg3)
  if event == "ADDON_LOADED" then
    if arg1 ~= "Wanderlust" then return end
    if type(WanderlustDB) ~= "table" then WanderlustDB = {} end
    db = WanderlustDB
    WL.Sanitize(db)
    if type(WanderlustCharDB) ~= "table" then WanderlustCharDB = {} end
    cdb = WanderlustCharDB
    buildTracker()
    if hooksecurefunc then
      local function onEmote(token, unit) pcall(WL.OnEmote, token, unit) end
      if DoEmote then hooksecurefunc("DoEmote", onEmote) end
      if C_ChatInfo and C_ChatInfo.PerformEmote then hooksecurefunc(C_ChatInfo, "PerformEmote", onEmote) end
    end
    C_Timer.NewTicker(5, WL.Tick)
    return
  end
  if event == "PLAYER_LOGIN" then
    -- the short /wl only when the game or another addon does not use it (every addon has loaded by now)
    if SLASH_WANDERLUST2 == nil and WL.SlashFree("/wl") then SLASH_WANDERLUST2 = "/wl" end
    return
  end
  if not db then return end
  WL.EnsureDay()
  if event == "PLAYER_ENTERING_WORLD" then WL.OnZone(); WL.UpdateTracker()
  elseif event == "ZONE_CHANGED_NEW_AREA" then WL.OnZone()
  elseif event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then WL.OnSubzone()
  elseif event == "LOOT_OPENED" then
    if IsFishingLoot and IsFishingLoot() then WL.Add("fish", 1) end
  elseif event == "PLAYER_CONTROL_LOST" then
    C_Timer.After(1, function() if UnitOnTaxi and UnitOnTaxi("player") then WL.Add("flight", 1) end end)
  elseif event == "ITEM_TEXT_BEGIN" then WL.Add("read", 1)
  elseif event == "SCREENSHOT_SUCCEEDED" then WL.Add("picture", 1)
  elseif event == "GROUP_JOINED" then WL.Add("group", 1)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    arg3 = known(arg3)
    if arg1 == "player" and arg3 and HEARTHSTONE[arg3] then WL.Add("hearth", 1) end
  end
end)

-- Slash commands ------------------------------------------------------------------------------------------
SLASH_WANDERLUST1 = "/wanderlust"
SlashCmdList.WANDERLUST = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if cmd == "off" or cmd == "pause" then
    cdb.paused = true
    if toast then toast:Hide() end
    WL.UpdateTracker()
    say("paused on this character. /wl on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    cdb.paused = nil; WL.UpdateTracker(); say("resumed.")
  elseif cmd == "" and WL.Paused() then
    say("paused – /wl on to resume")
  elseif cmd == "hide" or cmd == "show" then
    db.tracker = (cmd == "show"); WL.UpdateTracker()
    say("tracker " .. (db.tracker and "shown" or "hidden"))
  elseif cmd == "tracker" or cmd == "" then
    if cmd == "tracker" then db.tracker = not db.tracker end
    WL.UpdateTracker()
    if cmd == "" then for _, l in ipairs(WL.TrackerLines()) do say(l) end end
  elseif cmd == "sound" then
    db.sound = not db.sound; say("sound " .. (db.sound and "on" or "off"))
  elseif cmd == "stats" then
    say(("adventures completed: %d. Current day streak: %d."):format(db.totalDone or 0, WL.Streak()))
  elseif cmd == "tomorrow" then
    local list = WL.Pick(shiftedKey(1), 3)
    say("tomorrow: " .. list[1].text .. " / " .. list[2].text .. " / " .. list[3].text)
  else
    if SLASH_WANDERLUST2 == nil then say("/wl is used by another addon; use /wanderlust here.") end
    say("v" .. WL.VERSION .. " commands: /wl (today) | tracker | stats | tomorrow | sound")
    say("/wl off pauses Wanderlust on this character (adventures still tick off quietly), /wl on resumes. /wl hide | show for the tracker.")
  end
end
