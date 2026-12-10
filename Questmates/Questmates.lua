-- Questmates: who in the group has which quest?
-- Every group member with Questmates sends their quest log (IDs, titles, done or not) as hidden addon messages.
-- The board shows each quest with who has it, who has finished it and who is missing it, and one click shares
-- your shareable quests with the members who lack them. No quest database: it works for any quest, Forever's
-- reworked ones included. Nothing happens in combat; nothing is written to chat.
Questmates = {}
local M = Questmates
M.VERSION = "0.1.3"
M.PREFIX = "QMATE"

local defaults = { autoSend = true }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7fd4ffQuestmates|r " .. msg) end
M.print = print_

-- name -> { quests = { [id] = { title, done } }, complete = bool, t = time }
M.logs = {}

local function myName() return (UnitName("player")) end

-- Read my own quest log, retail or classic API.
function M.MyQuests()
  local out = {}
  if C_QuestLog and C_QuestLog.GetNumQuestLogEntries and C_QuestLog.GetInfo then
    for i = 1, C_QuestLog.GetNumQuestLogEntries() do
      local info = C_QuestLog.GetInfo(i)
      if info and not info.isHeader and info.questID and info.questID > 0 then
        local done = C_QuestLog.IsComplete and C_QuestLog.IsComplete(info.questID) or false
        out[info.questID] = { title = info.title, done = done and true or false }
      end
    end
  elseif GetNumQuestLogEntries and GetQuestLogTitle then
    for i = 1, GetNumQuestLogEntries() do
      local title, _, _, isHeader, _, isComplete, _, id = GetQuestLogTitle(i)
      if title and not isHeader and id and id > 0 then out[id] = { title = title, done = isComplete == 1 or isComplete == true } end
    end
  end
  return out
end

-- The group's own channel: INSTANCE_CHAT in an instance-only group (dungeon finder, battleground), else RAID or PARTY.
local function channel()
  local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
  if inst and home and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return IsInRaid() and "RAID" or "PARTY"
end
M.Channel = channel

-- Chat (addon messages included) is locked during some encounters on the 12.x client.
local function lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end
M.Lockdown = lockdown

-- One addon message. "retry" when the client throttled it, "fail" when it can never go out (not in a group, bad
-- channel, lockdown...), "ok" otherwise.
local function sendOne(msg)
  if not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return "fail" end
  local ok, r = pcall(C_ChatInfo.SendAddonMessage, M.PREFIX, msg, channel())
  if not ok then return "fail" end
  if r == nil or r == true or r == 0 then return "ok" end
  if r == false then return "retry" end
  local E = Enum and Enum.SendAddonMessageResult
  local throttle = (E and E.AddonMessageThrottle) or 3
  local chanThrottle = (E and E.ChannelThrottle) or 8
  if r == throttle or r == chanThrottle then return "retry" end
  return "fail"
end
M.MAX_TRIES = 5

-- Send my log: B (begin), one I line per quest, E (end).
-- The client lets a short burst of addon messages through and then about one a second; a message it refuses is
-- tried again a moment later instead of being lost (a log without its end line shows quests as missing).
local queue, sending, sent, tries = {}, false, 0, 0
M.BURST = 8
local function pump()
  if #queue == 0 then sending = false; sent = 0; tries = 0; return end
  -- left the group, or chat got locked: stop; a locked send is made again after the fight
  if not IsInGroup() or lockdown() then
    if IsInGroup() then M.pendingSend = true end
    queue = {}; sending = false; sent = 0; tries = 0
    return
  end
  local msg = table.remove(queue, 1)
  local res = sendOne(msg)
  local refused = res == "retry"
  if refused then
    tries = tries + 1
    if tries > M.MAX_TRIES then queue = {}; sending = false; sent = 0; tries = 0; return end
    table.insert(queue, 1, msg)
  elseif res == "fail" then
    -- a log with a hole would show quests as missing: drop the rest (the receiver keeps it as "no answer yet")
    queue = {}; sending = false; sent = 0; tries = 0
    return
  else
    tries = 0
  end
  sent = sent + 1
  local wait = (refused or sent > M.BURST) and 1.1 or 0.15
  if C_Timer and C_Timer.After then C_Timer.After(wait, pump) elseif not refused then pump() else sending = false end
end

local lastSend = -100
function M.Send(force)
  if not IsInGroup() or not C_ChatInfo then return false end
  if lockdown() then M.pendingSend = true; return false end   -- sent after the fight
  if not force and GetTime() - lastSend < 5 then
    -- held back by the 5-second limit: send once the limit is over (it used to wait for the end of a fight)
    if not M.pendingSend and C_Timer and C_Timer.After then
      C_Timer.After(5 - (GetTime() - lastSend) + 0.1, function()
        if M.pendingSend and IsInGroup() and not InCombatLockdown() then M.Send(true) end
      end)
    end
    M.pendingSend = true
    return false
  end
  lastSend = GetTime()
  M.pendingSend = false
  local mine = M.MyQuests()
  queue = { "B" }
  local ids = {}
  for id in pairs(mine) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local q = mine[id]
    local title = M.Cut(((q.title or ""):gsub(":", " ")), 200)
    queue[#queue + 1] = string.format("I:%d:%d:%s", id, q.done and 1 or 0, title)
  end
  queue[#queue + 1] = "E"
  M.logs[myName()] = { quests = mine, complete = true, t = time() }
  if not sending then sending = true; pump() end
  if M.Refresh then M.Refresh() end
  return true
end

-- Cut a string to at most n bytes without splitting a UTF-8 character.
function M.Cut(s, n)
  if #s <= n then return s end
  s = s:sub(1, n)
  local i = #s
  while i > 0 do
    local b = s:byte(i)
    if b < 0x80 then break end
    if b >= 0xC0 then
      local need = (b >= 0xF0 and 4) or (b >= 0xE0 and 3) or 2
      if #s - i + 1 < need then s = s:sub(1, i - 1) end
      break
    end
    i = i - 1
  end
  return s
end

function M.Ask()
  if not IsInGroup() then print_("Join a group first."); return end
  if lockdown() then print_("Chat is locked during this encounter. Try again after the fight."); return end
  M.logs = {}
  if sendOne("Q") == "fail" then print_("Could not ask the group right now.") end
  M.Send(true)
end

-- A name the game hides (secret value inside instances) is left out.
local function plainName(n) return type(n) == "string" and not (issecretvalue and issecretvalue(n)) end
M.PlainName = plainName

-- "Name" for my realm, "Name-Realm" for another (the way Ambiguate(sender, "none") gives it).
local function unitName(unit)
  local n, r = UnitName(unit)
  if not plainName(n) then return nil end
  if type(r) == "string" and r ~= "" and not (issecretvalue and issecretvalue(r)) then n = n .. "-" .. r end
  return n
end

local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
M.MAX_QUESTS = 60        -- quests kept per member (the log holds far fewer)
M.ASK_GAP = 10           -- one answer per asker per this many seconds
local answered = {}

-- Addon messages are untrusted: group channels only, from current group members only, bounded.
function M.OnAddon(prefix, msg, kind, sender)
  if issecretvalue and (issecretvalue(prefix) or issecretvalue(msg) or issecretvalue(sender) or issecretvalue(kind)) then return end
  if prefix ~= M.PREFIX or type(msg) ~= "string" or type(sender) ~= "string" or #msg > 255 then return end
  if not GROUP_CHANNELS[kind] then return end
  local who = Ambiguate(sender, "none")
  if type(who) ~= "string" or who == "" or who == myName() then return end
  if not M.IsMember(who) then return end
  if msg == "Q" then
    local t = answered[who]
    if t and GetTime() - t < M.ASK_GAP and GetTime() >= t then return end
    answered[who] = GetTime()
    if InCombatLockdown() or lockdown() then M.pendingSend = true else M.Send(true) end
  elseif msg == "B" then
    M.logs[who] = { quests = {}, complete = false, t = time(), n = 0 }
  elseif msg == "E" then
    if M.logs[who] then M.logs[who].complete = true end
    if M.Refresh then M.Refresh() end
  else
    local id, done, title = msg:match("^I:(%d+):([01]):(.*)$")
    id = id and #id <= 9 and tonumber(id)
    if id and id > 0 then
      local log = M.logs[who]
      if not log or log.complete then return end          -- a line outside a B ... E log
      if not log.quests[id] then
        if (log.n or 0) >= M.MAX_QUESTS then return end
        log.n = (log.n or 0) + 1
      end
      title = M.Cut(title, 200):gsub("|", "||")
      log.quests[id] = { title = title, done = done == "1" }
    end
  end
end

-- Group members by name, me first.
function M.Members()
  local out = {}
  if IsInRaid() then
    for i = 1, GetNumGroupMembers() do local n = unitName("raid" .. i); if n then out[#out + 1] = n end end
  else
    out[1] = myName()
    for i = 1, GetNumSubgroupMembers() do local n = unitName("party" .. i); if n then out[#out + 1] = n end end
  end
  return out
end

function M.IsMember(name)
  if not IsInGroup() then return false end
  for _, n in ipairs(M.Members()) do if n == name then return true end end
  return false
end

-- Board: one row per quest anyone has.
function M.Board()
  local members = M.Members()
  local known, unknown = {}, {}
  for _, n in ipairs(members) do
    -- a log still on its way (no end line yet) is unknown: its quests are not "missing"
    if M.logs[n] and M.logs[n].complete then known[#known + 1] = n else unknown[#unknown + 1] = n end
  end
  local rows, byId = {}, {}
  for _, n in ipairs(known) do
    for id, q in pairs(M.logs[n].quests) do
      local r = byId[id]
      if not r then
        r = { id = id, title = q.title, has = {}, done = {}, missing = {} }
        byId[id] = r; rows[#rows + 1] = r
      end
      if (not r.title or r.title == "") and q.title then r.title = q.title end
      table.insert(r.has, n)
      if q.done then table.insert(r.done, n) end
    end
  end
  for _, r in ipairs(rows) do
    local has = {}
    for _, n in ipairs(r.has) do has[n] = true end
    for _, n in ipairs(known) do if not has[n] then table.insert(r.missing, n) end end
    table.sort(r.has); table.sort(r.done); table.sort(r.missing)
  end
  table.sort(rows, function(a, b)
    if #a.has ~= #b.has then return #a.has > #b.has end
    return (a.title or "") < (b.title or "")
  end)
  return { rows = rows, known = known, unknown = unknown }
end

-- My quests that someone else lacks, and whether I can share them.
function M.Shareable()
  local b = M.Board()
  local me = myName()
  local out = {}
  for _, r in ipairs(b.rows) do
    local mine = false
    for _, n in ipairs(r.has) do if n == me then mine = true end end
    if mine and #r.missing > 0 then
      local pushable = C_QuestLog and C_QuestLog.IsPushableQuest and C_QuestLog.IsPushableQuest(r.id)
      if pushable then out[#out + 1] = r end
    end
  end
  return out
end

-- Share them one by one (the game shares the selected quest).
function M.ShareMissing()
  if InCombatLockdown() then print_("Not in combat."); return 0 end
  if not IsInGroup() then print_("Join a group first."); return 0 end
  local list = M.Shareable()
  if #list == 0 then print_("Nothing to share: no one is missing a quest you can share."); return 0 end
  local i = 0
  local function nextOne()
    i = i + 1
    local r = list[i]
    if not r then return end
    -- select the quest first; without a way to select it, nothing is pushed (it would share the wrong quest)
    local selected = false
    if C_QuestLog and C_QuestLog.SetSelectedQuest then C_QuestLog.SetSelectedQuest(r.id); selected = true
    elseif SelectQuestLogEntry and GetQuestLogIndexByID then
      local idx = GetQuestLogIndexByID(r.id)
      if idx and idx > 0 then SelectQuestLogEntry(idx); selected = true end
    end
    if selected and QuestLogPushQuest then QuestLogPushQuest() end
    if C_Timer and C_Timer.After then C_Timer.After(0.6, nextOne) else nextOne() end
  end
  nextOne()
  local names = {}
  for _, r in ipairs(list) do names[#names + 1] = r.title end
  print_(string.format("Sharing %d %s: %s", #list, #list == 1 and "quest" or "quests", table.concat(names, ", ")))
  return #list
end

local function help()
  local c = M.CMD or "/questmates"
  print_(string.format("%s  window  ·  %s check (ask the group)  ·  %s share (share what others miss)  ·  %s auto on|off", c, c, c, c))
end

function M.Slash(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "" then if M.Toggle then M.Toggle() end
  elseif cmd == "check" then M.Ask(); if M.Show then M.Show() end
  elseif cmd == "share" then M.ShareMissing()
  elseif cmd == "auto" then M.db.autoSend = arg ~= "off"; print_("Send my log when it changes: " .. (M.db.autoSend and "on" or "off"))
  else help() end
end

function M.OnEvent(_, e, ...)
  if e == "PLAYER_LOGIN" then M.Init()
  elseif e == "CHAT_MSG_ADDON" then M.OnAddon(...)
  elseif e == "QUEST_ACCEPTED" or e == "QUEST_REMOVED" or e == "QUEST_TURNED_IN" or e == "QUEST_WATCH_UPDATE" then
    if M.db and M.db.autoSend and IsInGroup() then
      if InCombatLockdown() then M.pendingSend = true else M.Send(false) end   -- sent after the fight
    end
  elseif e == "GROUP_ROSTER_UPDATE" then
    if not IsInGroup() then M.logs = {}; answered = {}
    else
      -- drop the logs of players who left
      local here = {}
      for _, n in ipairs(M.Members()) do here[n] = true end
      for n in pairs(M.logs) do if not here[n] and n ~= myName() then M.logs[n] = nil end end
    end
    if M.Refresh then M.Refresh() end
  elseif e == "PLAYER_REGEN_ENABLED" then
    if M.pendingSend and IsInGroup() then M.Send(true) end
  end
end

function M.Init()
  if type(QuestmatesDB) ~= "table" then QuestmatesDB = {} end
  for k, v in pairs(defaults) do if QuestmatesDB[k] == nil then QuestmatesDB[k] = v end end
  M.db = QuestmatesDB
  if type(QuestmatesDB.autoSend) ~= "boolean" then QuestmatesDB.autoSend = true end
  if C_ChatInfo then pcall(C_ChatInfo.RegisterAddonMessagePrefix, M.PREFIX) end
  -- /questmates always; the short /qm only when nothing else uses it
  SLASH_QUESTMATES1 = "/questmates"
  if M.SlashFree("/qm") then SLASH_QUESTMATES2 = "/qm"; M.CMD = "/qm" else SLASH_QUESTMATES2 = nil; M.CMD = "/questmates" end
  SlashCmdList.QUESTMATES = M.Slash
end

-- Is a slash command free (not used by the game or another addon)?
function M.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= M.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "QUESTMATES" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

M.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_ADDON", "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "QUEST_WATCH_UPDATE", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED" }) do
  M.frame:RegisterEvent(e)
end
M.frame:SetScript("OnEvent", M.OnEvent)
