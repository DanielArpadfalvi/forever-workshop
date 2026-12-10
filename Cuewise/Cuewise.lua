-- Cuewise: big, loud cues for quest targets and gathering nodes, for players who see the screen poorly.
-- Marks the mobs your quests still need above their nameplates, cues (large text, sound, optional speech) when your
-- cursor touches a quest item or object, a herb, ore or fishing pool you can gather, or anything you add yourself,
-- and reads quest progress aloud. It only shows and plays things on your own screen.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetNumSkillLines = GetNumSkillLines or (C_SkillInfo and C_SkillInfo.GetNumSkillLines)
local GetSkillLineInfo = GetSkillLineInfo or (C_SkillInfo and C_SkillInfo.GetSkillLineInfo and function(i)
  local d = C_SkillInfo.GetSkillLineInfo(i)
  if not d then return nil end
  return d.name, d.isHeader, not d.isCollapsed, d.rank, d.tempPoints, d.modifier, d.maxRank, d.isAbandonable,
    d.stepCost, d.rankCost, d.minLevel, d.costType, d.description
end)

-- The Forever client hides some values from addons during combat ("secret" values): they cannot be
-- compared, joined or used in arithmetic. Events carrying one are skipped instead of raising errors.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local C = _G.Cuewise
C.VERSION = "0.1.6"

local db
local state = { targets = {}, lastCue = {}, done = {}, marked = {}, skills = {} }
C.state = state

local function now() return GetTime() end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffe020Cuewise:|r " .. msg) end
C.say = say

function C.Norm(s)
  if type(s) ~= "string" then return "" end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
  return (s:lower():gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- Quest objectives ---------------------------------------------------------------------------------------------------------
-- "Kobold Vermin slain: 3/10" -> name, have, need. "Linen Cloth: 2/6" -> name. "Find the cache" -> whole text.
function C.ParseObjective(text)
  if type(text) ~= "string" or text == "" then return nil end
  local name, have, need = text:match("^(.-):%s*(%d+)%s*/%s*(%d+)$")
  if not name then
    have, need, name = text:match("^(%d+)%s*/%s*(%d+)%s+(.+)$")  -- some clients put the count first
  end
  if not name then return { name = text } end
  name = name:gsub("%s+slain$", ""):gsub("%s+killed$", "")
  return { name = name, have = tonumber(have), need = tonumber(need) }
end

-- Every unfinished objective: { {quest, name, kind, have, need, done} }.
function C.Objectives()
  local out = {}
  local function add(questTitle, text, kind, finished, have, need)
    local o = C.ParseObjective(text)
    if not o then return end
    o.quest, o.kind, o.done = questTitle, kind or "item", finished and true or false
    o.have, o.need = have or o.have, need or o.need
    out[#out + 1] = o
  end
  if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo and C_QuestLog.GetQuestObjectives then
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
      local info = C_QuestLog.GetInfo(i)
      if info and not info.isHeader and info.questID then
        for _, ob in ipairs(C_QuestLog.GetQuestObjectives(info.questID) or {}) do
          add(info.title, ob.text, ob.type, ob.finished, ob.numFulfilled, ob.numRequired)
        end
      end
    end
  elseif GetNumQuestLogEntries and GetQuestLogTitle then
    for i = 1, (GetNumQuestLogEntries()) do
      local title, _, _, isHeader = GetQuestLogTitle(i)
      if title and not isHeader then
        for j = 1, (GetNumQuestLeaderBoards and GetNumQuestLeaderBoards(i) or 0) do
          local text, kind, finished = GetQuestLogLeaderBoard(j, i)
          add(title, text, kind, finished)
        end
      end
    end
  end
  return out
end

-- Quests whose every objective is done: { title }.
function C.ReadyQuests(objs)
  local byQuest, order = {}, {}
  for _, o in ipairs(objs) do
    if byQuest[o.quest] == nil then byQuest[o.quest] = true; order[#order + 1] = o.quest end
    if not o.done then byQuest[o.quest] = false end
  end
  local out = {}
  for _, q in ipairs(order) do if byQuest[q] then out[#out + 1] = q end end
  return out
end

-- Rebuild the target table: [normalized name] = { name, kind, quest } for everything still needed.
function C.Rebuild()
  local objs = C.Objectives()
  local t = {}
  for _, o in ipairs(objs) do
    if not o.done then t[C.Norm(o.name)] = { name = o.name, kind = o.kind == "monster" and "mob" or "quest", quest = o.quest, have = o.have, need = o.need } end
  end
  for name in pairs(db.watch) do
    local k = C.Norm(name)
    if not t[k] then t[k] = { name = name, kind = "watch" } end
  end
  state.targets = t
  state.objs = objs
  return t, objs
end

-- Gathering ------------------------------------------------------------------------------------------------------------------
function C.ScanSkills()
  local s = {}
  if GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader = GetSkillLineInfo(i)
      if name and not isHeader then s[name] = true end
    end
  end
  if GetProfessions and GetProfessionInfo then
    for _, idx in ipairs({ GetProfessions() }) do
      local name = idx and GetProfessionInfo(idx)
      if name then s[name] = true end
    end
  end
  state.skills = s
  return s
end

local HERB, ORE = {}, {}
for _, n in ipairs(C.HERBS) do HERB[C.Norm(n)] = true end
for _, n in ipairs(C.ORES) do ORE[C.Norm(n)] = true end

-- "herb" | "ore" | "pool" | nil, for a tooltip title you can gather.
function C.GatherKind(name)
  local n = C.Norm(name)
  if HERB[n] then return "herb" end
  if ORE[n] then return "ore" end
  for _, p in ipairs(C.POOL_PATTERNS) do if name:find(p) then return "pool" end end
end

-- What a name under the cursor means to you: a target entry, or nil.
function C.Match(name)
  if isSecret(name) or type(name) ~= "string" or name == "" then return nil end
  local hit = state.targets[C.Norm(name)]
  if hit then return hit end
  if db.gather then
    local g = C.GatherKind(name)
    if g and state.skills[C.SKILLS[g]] then return { name = name, kind = g } end
  end
end

-- UnitIsDead can be a secret value: then treat the unit as alive (show the cue rather than error).
local function isDead(unit)
  if not UnitIsDead then return false end
  local d = UnitIsDead(unit)
  if isSecret(d) then return false end
  return d and true or false
end
C.IsDead = isDead

-- Cues -----------------------------------------------------------------------------------------------------------------------
local function speak(text)
  if not db.speech or not text then return false end
  if C_VoiceChat and C_VoiceChat.SpeakText then
    local voice = 0
    if C_TTSSettings and C_TTSSettings.GetVoiceOptionID and Enum and Enum.TtsVoiceType then
      voice = C_TTSSettings.GetVoiceOptionID(Enum.TtsVoiceType.Standard) or 0
    end
    -- Older clients take (voice, text, destination, rate, volume); newer ones dropped the destination
    -- (and its enum) and take (voice, text, rate, volume).
    if Enum and Enum.VoiceTtsDestination then
      local dest = Enum.VoiceTtsDestination.LocalPlayback or 1
      pcall(C_VoiceChat.SpeakText, voice, text, dest, 0, 100)
    else
      pcall(C_VoiceChat.SpeakText, voice, text, 0, 100)
    end
    return true
  end
  return false
end
C.Speak = speak

local function sound(kind)
  if not db.sound or not PlaySound then return end
  pcall(PlaySound, C.SOUNDS[kind] or C.SOUNDS.cue, "Master")
end

-- Show big text, play the sound, speak. Returns true when the cue fired (not on cooldown).
function C.Cue(text, spoken, kind, key)
  if C.Paused() then return false end
  key = key or text
  local last = state.lastCue[key]
  if last and now() - last < db.cooldown then return false end
  state.lastCue[key] = now()
  if C.ShowBig then C.ShowBig(text) end
  sound(kind)
  speak(spoken or text)
  state.lastText = text
  return true
end

local KIND_TEXT = { mob = "Quest target", quest = "Quest", watch = "Watched", herb = "Herb", ore = "Ore", pool = "Fishing pool" }

function C.CueFor(hit)
  local label = KIND_TEXT[hit.kind] or "Cue"
  local count = hit.need and string.format(" (%d of %d)", hit.have or 0, hit.need) or ""
  local text = hit.name .. count
  return C.Cue(text, label .. ": " .. hit.name, "cue", "hover:" .. C.Norm(hit.name)), text
end

-- The tooltip's first line is what the cursor touches, units and world objects alike.
function C.OnTooltip(tt)
  if not db or not db.mouseover or C.Paused() then return nil end
  tt = tt or GameTooltip
  -- Item and spell tooltips (bags, action bars, links) are not things in the world.
  if tt.GetItem and tt:GetItem() then return nil end
  if tt.GetSpell and tt:GetSpell() then return nil end
  local line = _G[(tt.GetName and tt:GetName() or "GameTooltip") .. "TextLeft1"]
  local name = line and line.GetText and line:GetText()
  if not name or isSecret(name) then return nil end
  local hit = C.Match(name)
  if not hit then return nil end
  if hit.kind == "mob" and isDead("mouseover") then return nil end
  C.CueFor(hit)
  return hit
end

-- Quest progress from the game's own message: "Linen Cloth: 3/6".
function C.OnInfoMessage(msg)
  if not db.progress or type(msg) ~= "string" then return nil end
  local o = C.ParseObjective(msg)
  if not o or not o.need then return nil end
  local spoken = string.format("%s, %d of %d", o.name, o.have, o.need)
  if o.have >= o.need then spoken = o.name .. ", done" end
  C.Cue(msg, spoken, "progress", "progress:" .. msg)
  return spoken
end

-- After the quest log changes: rebuild targets, refresh nameplates, cue quests that just became ready.
local function charKey()
  local name = UnitName and UnitName("player")
  if not name or isSecret(name) then return nil end
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  if isSecret(realm) then realm = "" end
  realm = realm:gsub("[%s%-]", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end

-- Paused on this character (/cue off): no cues, sounds, speech or nameplate marks; the quest list is still read.
function C.Paused()
  local key = db and db.paused and charKey()
  return key ~= nil and db.paused[key] == true
end

function C.OnQuestLog()
  local _, objs = C.Rebuild()
  local ready = C.ReadyQuests(objs)
  local key = charKey()
  if not state.primed then
    -- Right after login the quest log can still read empty: that is not the starting point.
    if #objs == 0 then C.RefreshPlates(); return ready end
    -- Quests that were ready before a /reload or relog are not announced again.
    local saved = key and db.ready and db.ready[key]
    if saved then state.done, state.primed = saved, true end
  end
  local readySet = {}
  for _, q in ipairs(ready) do
    readySet[q] = true
    if state.primed and not state.done[q] and db.progress then
      C.Cue("Ready to turn in: " .. q, "Quest ready to turn in: " .. q, "done", "ready:" .. q)
    end
  end
  state.done = readySet
  state.primed = true
  if key then db.ready = db.ready or {}; db.ready[key] = readySet end
  C.RefreshPlates()
  return ready
end

-- Nameplates ------------------------------------------------------------------------------------------------------------------
function C.PlateFor(unit)
  if C_NamePlate and C_NamePlate.GetNamePlateForUnit then return C_NamePlate.GetNamePlateForUnit(unit) end
end

local function marker(plate)
  if plate.cuewiseMark then return plate.cuewiseMark end
  local m = plate:CreateFontString(nil, "OVERLAY")
  m:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", db.markerSize, "THICKOUTLINE")
  m:SetPoint("BOTTOM", plate, "TOP", 0, 4)
  plate.cuewiseMark = m
  return m
end

function C.MarkUnit(unit)
  local plate = C.PlateFor(unit)
  if not plate then return false end
  local name = UnitName(unit)
  if isSecret(name) then name = nil end
  local hit = db.plates and not C.Paused() and name and state.targets[C.Norm(name)]
  local show = hit and (hit.kind == "mob" or hit.kind == "watch") and not isDead(unit)
  if show then
    local m = marker(plate)
    local col = C.COLORS[db.colors] or C.COLORS.yellow
    m:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", db.markerSize, "THICKOUTLINE")
    m:SetTextColor(col[1], col[2], col[3])
    m:SetText(hit.need and string.format("! %d/%d", hit.have or 0, hit.need) or "!")
    m:Show()
    state.marked[unit] = true
    return true
  elseif plate.cuewiseMark then
    plate.cuewiseMark:Hide()
  end
  state.marked[unit] = nil
  return false
end

function C.UnmarkUnit(unit)
  local plate = C.PlateFor(unit)
  if plate and plate.cuewiseMark then plate.cuewiseMark:Hide() end
  state.marked[unit] = nil
end

function C.RefreshPlates()
  if not (C_NamePlate and C_NamePlate.GetNamePlates) then return 0 end
  local n = 0
  for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
    local unit = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
    if unit and C.MarkUnit(unit) then n = n + 1 end
  end
  return n
end

-- Changes ----------------------------------------------------------------------------------------------------------------------
local listeners = {}
function C.OnChange(fn) listeners[#listeners + 1] = fn end
function C.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

C.MAX_WATCH = 100
C.MAX_NAME = 80

-- Saved settings come back checked: a wrong type or an out-of-range size falls back to the default
-- instead of erroring in SetFont or the cooldown maths.
local function num(v, lo, hi, def)
  if type(v) ~= "number" or v ~= v or v < lo or v > hi then return def end
  return math.floor(v)
end
function C.Sanitize(src)
  if type(src) ~= "table" then src = {} end
  local out = {}
  for k, v in pairs(C.DEFAULTS) do
    if type(src[k]) == type(v) then out[k] = src[k] else out[k] = v end
  end
  out.textSize = num(src.textSize, 20, 80, C.DEFAULTS.textSize)
  out.markerSize = num(src.markerSize, 20, 80, C.DEFAULTS.markerSize)
  out.cooldown = num(src.cooldown, 1, 60, C.DEFAULTS.cooldown)
  if not C.COLORS[out.colors] then out.colors = "yellow" end
  out.watch = {}
  local n = 0
  if type(src.watch) == "table" then
    for name, on in pairs(src.watch) do
      if n >= C.MAX_WATCH then break end
      if type(name) == "string" and on == true and name ~= "" and #name <= C.MAX_NAME then out.watch[name] = true; n = n + 1 end
    end
  end
  out.paused = {}
  if type(src.paused) == "table" then
    for k, v in pairs(src.paused) do if type(k) == "string" and v == true then out.paused[k] = true end end
  end
  out.ready = {}
  if type(src.ready) == "table" then
    for k, set in pairs(src.ready) do
      if type(k) == "string" and type(set) == "table" then
        local clean = {}
        for q, v in pairs(set) do if type(q) == "string" and v == true then clean[q] = true end end
        out.ready[k] = clean
      end
    end
  end
  return out
end

function C.Init()
  CuewiseDB = C.Sanitize(CuewiseDB)
  db = CuewiseDB
  C.db = db
end

-- Is a slash command free (not used by the game or another addon)?
function C.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= C.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "CUEWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Slash -------------------------------------------------------------------------------------------------------------------------
local HELP = {
  "/cue - open the settings window",
  "/cue list - what Cuewise is looking for right now",
  "/cue watch <name> | unwatch <name> - cue anything by name (a mob, an object, a herb)",
  "/cue speech | sound | plates | mouseover | progress | gather - turn a cue on or off",
  "/cue size <20-80> - big text size; /cue marker <20-80> - nameplate marker size",
  "/cue color yellow | cyan | white",
  "/cue test - show, play and say a test cue",
  "/cue off | on - pause or resume all cues on this character",
}

local TOGGLES = { speech = true, sound = true, plates = true, mouseover = true, progress = true, gather = true }

function C.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" or cmd == "on" or cmd == "resume" then
    local key = charKey()
    if not key then say("cannot read your character name right now; try again in a moment.") return end
    db.paused = db.paused or {}
    db.paused[key] = (cmd == "off" or cmd == "pause") or nil
    C.SetWatching(not db.paused[key])
    C.RefreshPlates()
    if db.paused[key] then
      if C.HideAll then C.HideAll() end
      say("paused on this character. /cue on to resume.")
    else
      say("on.")
    end
  elseif cmd == "" and C.Paused() then
    say("paused – /cue on to resume")
  elseif cmd == "" or cmd == "show" then
    if C.Toggle then C.Toggle() else C.Slash("list") end
  elseif TOGGLES[cmd] then
    db[cmd] = not db[cmd]
    say(cmd .. " " .. (db[cmd] and "on" or "off") .. ".")
    if cmd == "speech" and db.speech and not (C_VoiceChat and C_VoiceChat.SpeakText) then
      say("This client has no text to speech; Cuewise will use text and sound only.")
    end
    if cmd == "plates" or cmd == "gather" then C.ScanSkills(); C.RefreshPlates() end
    C.Changed("opts")
  elseif cmd == "size" or cmd == "marker" then
    local n = tonumber(rest)
    if not n or n < 20 or n > 80 then say("/cue " .. cmd .. " <20-80>") return end
    db[cmd == "size" and "textSize" or "markerSize"] = math.floor(n)
    if cmd == "marker" then C.RefreshPlates() end
    C.Cue("Cuewise " .. math.floor(n), nil, "cue", "size" .. n)
    C.Changed("opts")
  elseif cmd == "color" then
    local c = rest:lower()
    if not C.COLORS[c] then say("/cue color yellow | cyan | white") return end
    db.colors = c
    C.RefreshPlates()
    C.Changed("opts")
  elseif cmd == "watch" then
    if rest == "" then say("/cue watch <name>") return end
    if #rest > C.MAX_NAME then say("That name is too long.") return end
    local count = 0
    for _ in pairs(db.watch) do count = count + 1 end
    if not db.watch[rest] and count >= C.MAX_WATCH then say("You watch " .. C.MAX_WATCH .. " names already; /cue unwatch one first.") return end
    db.watch[rest] = true
    C.Rebuild(); C.RefreshPlates()
    say("Watching for " .. rest .. ".")
    C.Changed("watch")
  elseif cmd == "unwatch" then
    local found
    for n in pairs(db.watch) do if C.Norm(n) == C.Norm(rest) then found = n end end
    if not found then say("Not watching " .. rest .. ".") return end
    db.watch[found] = nil
    C.Rebuild(); C.RefreshPlates()
    say("Stopped watching " .. found .. ".")
    C.Changed("watch")
  elseif cmd == "list" then
    C.Rebuild()
    local names = {}
    for _, t in pairs(state.targets) do names[#names + 1] = t.name .. (t.kind == "mob" and " (mob)" or (t.kind == "watch" and " (watched)" or "")) end
    table.sort(names)
    say(#names > 0 and ("Looking for: " .. table.concat(names, ", ")) or "No quest targets right now.")
    local g = {}
    for kind, skill in pairs(C.SKILLS) do if state.skills[skill] and db.gather then g[#g + 1] = skill end end
    table.sort(g)
    if #g > 0 then say("Gathering: " .. table.concat(g, ", ")) end
  elseif cmd == "test" then
    state.lastCue["test"] = nil
    C.Cue("Cuewise test", "This is a Cuewise test", "cue", "test")
  else
    for _, l in ipairs(HELP) do say(l) end
  end
end

-- The tooltip can change from one world object to the next without hiding; check its first line 5 times a second.
local watcher = CreateFrame("Frame")
C.watcher = watcher
local acc, lastLine = 0, nil
function C.WatchTooltip(elapsed)
  acc = acc + (elapsed or 0)
  if acc < 0.2 then return end
  acc = 0
  if not db or not GameTooltip or not GameTooltip:IsShown() then lastLine = nil return end
  local line = GameTooltipTextLeft1 and GameTooltipTextLeft1:GetText()
  if isSecret(line) then lastLine = nil return end
  if line ~= lastLine then
    lastLine = line
    return C.OnTooltip(GameTooltip)
  end
end
local function onUpdate(_, elapsed) C.WatchTooltip(elapsed) end
-- The watcher only runs while Cuewise is not paused.
function C.SetWatching(on) watcher:SetScript("OnUpdate", on and onUpdate or nil) end
C.SetWatching(true)

-- Events -------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
C.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "QUEST_LOG_UPDATE", "UI_INFO_MESSAGE", "NAME_PLATE_UNIT_ADDED",
  "NAME_PLATE_UNIT_REMOVED", "SKILL_LINES_CHANGED", "UNIT_HEALTH" }) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Cuewise" then
      C.Init()
      -- /cuewise always; the short /cue only when nothing else uses it.
      SLASH_CUEWISE1 = "/cuewise"
      if C.SlashFree("/cue") then SLASH_CUEWISE2 = "/cue" end
      SlashCmdList.CUEWISE = C.Slash
      if GameTooltip and GameTooltip.HookScript then GameTooltip:HookScript("OnShow", function(tt) C.OnTooltip(tt) end) end
    end
  elseif not db then
    return
  elseif event == "PLAYER_LOGIN" then
    C.SetWatching(not C.Paused())
    C.ScanSkills(); C.OnQuestLog()
  elseif event == "QUEST_LOG_UPDATE" then
    C.OnQuestLog()
  elseif event == "UI_INFO_MESSAGE" then
    -- Classic passes the message; newer clients pass (type, message).
    local a, b = ...
    C.OnInfoMessage(type(b) == "string" and b or a)
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    C.MarkUnit(...)
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    C.UnmarkUnit(...)
  elseif event == "SKILL_LINES_CHANGED" then
    C.ScanSkills()
  elseif event == "UNIT_HEALTH" then
    local unit = ...
    if state.marked[unit] and isDead(unit) then C.MarkUnit(unit) end
  end
end)
