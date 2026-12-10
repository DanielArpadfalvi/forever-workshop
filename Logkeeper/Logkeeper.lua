-- Logkeeper: keep the quest log tidy.
-- The quest log is small and fills up with quests that turned gray while you leveled. After each level up Logkeeper
-- tells you, out of combat, which quests just went gray. /qlog shows how full the log is, the gray quests, the ones
-- ready to turn in and the group quests. It warns once when the log is nearly full. It never abandons anything.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
-- Returns the shown entries and the game's own quest count (the second value also counts quests under collapsed headers).
local GetNumQuestLogEntries = GetNumQuestLogEntries or function()
  if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries) then return 0 end
  return C_QuestLog.GetNumQuestLogEntries()
end
local GetQuestLogTitle = GetQuestLogTitle or function(i)
  local q = C_QuestLog and C_QuestLog.GetInfo and C_QuestLog.GetInfo(i)
  if not q then return nil end
  local done = q.questID and C_QuestLog.IsComplete and C_QuestLog.IsComplete(q.questID) and 1 or nil
  return q.title, q.level, q.suggestedGroup, q.isHeader, q.isCollapsed, done, q.frequency, q.questID
end
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Logkeeper = {}
local L = Logkeeper
L.VERSION = "0.1.5"

local defaults = { notify = true }
local known = {}        -- quests already gray when last checked
L.cmd = "/qlog"
local pending = false
local fullWarned = false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd0c080Logkeeper|r " .. msg) end
L.print = print_
-- /qlog off pauses the messages on this character; gray quests are still noted quietly.
local function paused() return LogkeeperCharDB and LogkeeperCharDB.paused and true or false end
L.IsPaused = paused

-- Highest quest level that gives (almost) no experience for a player of this level.
function L.GrayLevel(level)
  if level <= 5 then return 0 end
  if level <= 39 then return level - 5 - math.floor(level / 10) end
  if level <= 59 then return level - 1 - math.floor(level / 5) end
  return level - 9   -- 60 and up: 51 at level 60

end

function L.MaxQuests()
  -- The 12.x engine can report the modern limit (35); the Classic-era log holds 20.
  local cap = MAX_QUESTLOG_QUESTS or 20
  if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then
    local ok, n = pcall(C_QuestLog.GetMaxNumQuestsCanAccept)
    if ok and type(n) == "number" and not (issecretvalue and issecretvalue(n)) and n > 0 then return math.min(n, cap) end
  end
  return cap
end

-- Read the quest log: list of { title, level, zone, complete, group, id }, then the number of quests in the log.
-- The count is the game's own (as in the quest log frame): quests under a collapsed header are not listed
-- but still count.
function L.Quests()
  local out, zone = {}, nil
  local n, numQuests = GetNumQuestLogEntries()
  n = tonumber(n) or 0
  for i = 1, n do
    local title, level, suggestedGroup, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
    if isHeader then zone = title
    elseif title then
      out[#out + 1] = { title = title, level = level or 0, zone = zone, complete = isComplete == 1 or isComplete == true,
        group = (tonumber(suggestedGroup) or 0) > 1, id = questID or title }
    end
  end
  local count = #out
  if type(numQuests) == "number" and not (issecretvalue and issecretvalue(numQuests)) and numQuests >= 0 then count = numQuests end
  return out, count
end

function L.Gray(quests, level)
  local gray = {}
  local cap = L.GrayLevel(level or UnitLevel("player"))
  for _, q in ipairs(quests) do if q.level > 0 and q.level <= cap and not q.complete then gray[#gray + 1] = q end end
  return gray
end

-- After a level up: report quests that turned gray since the last check.
function L.Check(level)
  if InCombatLockdown and InCombatLockdown() then pending = true; return nil end
  pending = false
  local gray = L.Gray(L.Quests(), level)
  local new = {}
  for _, q in ipairs(gray) do if not known[q.id] then new[#new + 1] = q end end
  known = {}
  for _, q in ipairs(gray) do known[q.id] = true end
  if #new > 0 and L.db.notify and not paused() then
    local names = {}
    for _, q in ipairs(new) do names[#names + 1] = string.format("[%d] %s", q.level, q.title) end
    print_(string.format("%d quest%s turned gray: %s. %s for more.", #new, #new == 1 and "" or "s", table.concat(names, ", "), L.cmd))
  end
  return new
end

-- Warn once when the log is nearly full; reset when there is room again.
function L.CheckFull()
  local _, count = L.Quests()
  local max = L.MaxQuests()
  if count < max - 2 then fullWarned = false; return false end
  if fullWarned or not L.db.notify or paused() then return false end
  if InCombatLockdown and InCombatLockdown() then return false end
  fullWarned = true
  local gray = L.Gray((L.Quests()))
  print_(string.format("Quest log %d/%d%s.", count, max, #gray > 0 and string.format(", %d gray quest%s you could drop", #gray, #gray == 1 and "" or "s") or ""))
  return true
end

local function help()
  local c = L.cmd
  print_(c .. "  log overview  ·  " .. c .. " notify on|off  gray and full-log messages")
  print_(c .. " off | on  pause or resume Logkeeper on this character")
end

function L.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    LogkeeperCharDB.paused = true; pending = false
    print_("paused on this character. " .. L.cmd .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    LogkeeperCharDB.paused = nil; print_("on again.")
  elseif cmd == "" and paused() then print_("paused – " .. L.cmd .. " on to resume")
  elseif cmd == "help" then help()
  elseif cmd == "notify" then L.db.notify = arg ~= "off"; print_("Messages " .. (L.db.notify and "on" or "off"))
  elseif cmd == "" then
    local quests, count = L.Quests()
    local hidden = count - #quests
    print_(string.format("Quest log %d/%d.%s", count, L.MaxQuests(), hidden > 0
      and string.format(" %d quest%s under collapsed headers %s not listed.", hidden, hidden == 1 and "" or "s", hidden == 1 and "is" or "are") or ""))
    local gray, done, group = L.Gray(quests), {}, {}
    for _, q in ipairs(quests) do
      if q.complete then done[#done + 1] = q end
      if q.group and not q.complete then group[#group + 1] = q end
    end
    local function list(label, t, col)
      if #t == 0 then return end
      local names = {}
      for _, q in ipairs(t) do names[#names + 1] = string.format("[%d] %s%s", q.level, q.title, q.zone and (" (" .. q.zone .. ")") or "") end
      print_(string.format("   %s%s (%d)|r: %s", col, label, #t, table.concat(names, ", ")))
    end
    list("Gray", gray, "|cff9d9d9d")
    list("Ready to turn in", done, "|cff40ff40")
    list("Group quests", group, "|cffff8040")
    if #gray == 0 and #done == 0 and #group == 0 then print_("   No gray, finished or group quests.") end
  else help() end
end

function L.OnEvent(_, e, arg1)
  if hasSecret(arg1) then return end
  if e == "PLAYER_LOGIN" then L.Init()
  elseif e == "QUEST_LOG_UPDATE" then
    -- the log can still be empty at login: note what is already gray once it fills in
    if not L.seeded then L.Seed() end
  elseif e == "PLAYER_LEVEL_UP" then L.seeded = true; L.Check(arg1)
  elseif e == "PLAYER_REGEN_ENABLED" then if pending then L.Check() end
  elseif e == "QUEST_ACCEPTED" or e == "QUEST_REMOVED" then L.CheckFull()
  end
end

-- Is a slash command already used by the game or another addon?
function L.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "LOGKEEPER" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function L.Init()
  -- saved data from an older or damaged file: keep only what is valid
  if type(LogkeeperDB) ~= "table" then LogkeeperDB = {} end
  if type(LogkeeperDB.notify) ~= "boolean" then LogkeeperDB.notify = defaults.notify end
  L.db = LogkeeperDB
  if type(LogkeeperCharDB) ~= "table" then LogkeeperCharDB = {} end
  LogkeeperCharDB.paused = LogkeeperCharDB.paused == true or nil
  L.Seed()
  -- the long form always; the short /qlog only if nothing else has it
  SLASH_LOGKEEPER1 = "/logkeeper"
  if SLASH_LOGKEEPER2 == "/qlog" or not L.SlashTaken("/qlog") then SLASH_LOGKEEPER2 = "/qlog" end
  L.cmd = SLASH_LOGKEEPER2 == "/qlog" and "/qlog" or "/logkeeper"
  SlashCmdList.LOGKEEPER = L.Slash
end

function L.Seed()
  local quests = L.Quests()
  for _, q in ipairs(L.Gray(quests)) do known[q.id] = true end
  if #quests > 0 then L.seeded = true end
end

L.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_LOG_UPDATE" }) do L.frame:RegisterEvent(e) end
L.frame:SetScript("OnEvent", L.OnEvent)
