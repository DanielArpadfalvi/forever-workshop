-- Logkeeper: keep the quest log tidy.
-- The quest log is small and fills up with quests that turned gray while you leveled. After each level up Logkeeper
-- tells you, out of combat, which quests just went gray. /qlog shows how full the log is, the gray quests, the ones
-- ready to turn in and the group quests. It warns once when the log is nearly full. It never abandons anything.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetNumQuestLogEntries = GetNumQuestLogEntries or function()
  if not (C_QuestLog and C_QuestLog.GetNumQuestLogEntries) then return 0 end
  return (C_QuestLog.GetNumQuestLogEntries())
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
L.VERSION = "0.1.2"

local defaults = { notify = true }
local known = {}        -- quests already gray when last checked
local pending = false
local fullWarned = false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd0c080Logkeeper|r " .. msg) end
L.print = print_

-- Highest quest level that gives (almost) no experience for a player of this level.
function L.GrayLevel(level)
  if level <= 5 then return 0 end
  if level <= 39 then return level - 5 - math.floor(level / 10) end
  return level - 1 - math.floor(level / 5)
end

function L.MaxQuests()
  if C_QuestLog and C_QuestLog.GetMaxNumQuestsCanAccept then return C_QuestLog.GetMaxNumQuestsCanAccept() end
  return MAX_QUESTLOG_QUESTS or 20
end

-- Read the quest log: list of { title, level, zone, complete, group, id }.
function L.Quests()
  local out, zone = {}, nil
  local n = GetNumQuestLogEntries()
  for i = 1, n do
    local title, level, suggestedGroup, isHeader, _, isComplete, _, questID = GetQuestLogTitle(i)
    if isHeader then zone = title
    elseif title then
      out[#out + 1] = { title = title, level = level or 0, zone = zone, complete = isComplete == 1 or isComplete == true,
        group = (tonumber(suggestedGroup) or 0) > 1, id = questID or title }
    end
  end
  return out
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
  if #new > 0 and L.db.notify then
    local names = {}
    for _, q in ipairs(new) do names[#names + 1] = string.format("[%d] %s", q.level, q.title) end
    print_(string.format("%d quest%s turned gray: %s. /qlog for more.", #new, #new == 1 and "" or "s", table.concat(names, ", ")))
  end
  return new
end

-- Warn once when the log is nearly full; reset when there is room again.
function L.CheckFull()
  local count, max = #L.Quests(), L.MaxQuests()
  if count < max - 2 then fullWarned = false; return false end
  if fullWarned or not L.db.notify then return false end
  if InCombatLockdown and InCombatLockdown() then return false end
  fullWarned = true
  local gray = L.Gray(L.Quests())
  print_(string.format("Quest log %d/%d%s.", count, max, #gray > 0 and string.format(", %d gray quest%s you could drop", #gray, #gray == 1 and "" or "s") or ""))
  return true
end

local function help() print_("/qlog  log overview  ·  /qlog notify on|off  gray and full-log messages") end

function L.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "notify" then L.db.notify = arg ~= "off"; print_("Messages " .. (L.db.notify and "on" or "off"))
  elseif cmd == "" then
    local quests = L.Quests()
    print_(string.format("Quest log %d/%d.", #quests, L.MaxQuests()))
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
  elseif e == "PLAYER_LEVEL_UP" then L.Check(arg1)
  elseif e == "PLAYER_REGEN_ENABLED" then if pending then L.Check() end
  elseif e == "QUEST_ACCEPTED" or e == "QUEST_REMOVED" then L.CheckFull()
  end
end

function L.Init()
  LogkeeperDB = LogkeeperDB or {}
  for k, v in pairs(defaults) do if LogkeeperDB[k] == nil then LogkeeperDB[k] = (type(v) == "table") and {} or v end end
  L.db = LogkeeperDB
  for _, q in ipairs(L.Gray(L.Quests())) do known[q.id] = true end
  SLASH_LOGKEEPER1 = "/qlog"; SLASH_LOGKEEPER2 = "/logkeeper"
  SlashCmdList.LOGKEEPER = L.Slash
end

L.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "QUEST_ACCEPTED", "QUEST_REMOVED" }) do L.frame:RegisterEvent(e) end
L.frame:SetScript("OnEvent", L.OnEvent)
