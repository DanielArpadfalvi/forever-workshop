-- Creditward: did that quest step count?
-- WoW: Forever players keep reporting quest steps that the game did not count: an accepted quest that never shows up in
-- the log (Dec 5), a shared escort quest that was not added for one party member (Dec 5, Razorfen Kraul), a quest item
-- that sits in the bags while the quest is not complete (Dec 9, the God Hakkar egg), a duplicate chain quest left in the
-- log after a forced layer change (Dec 9), and progress and a flight path gone after a disconnect (Dec 6). The game says
-- nothing in these cases; players find out much later, when the next step does not work.
-- Creditward watches your own quest steps and tells you once, out of combat, when one did not count:
-- * accepted (or a shared quest confirmed) but not in the log a few seconds later;
-- * Complete clicked but no turn-in, or turned in but the game does not list the quest as completed;
-- * a quest in the log that the game already lists as completed;
-- * all objectives done, quest not complete; bags hold more of a quest item than the quest counts;
-- * quests or progress lost since your last logout (and, opt-in, kill or event progress that went backwards).
-- Every verdict has a grace period and is checked twice; the game's own refusals ("Your quest log is full") are not
-- reported. It keeps ticket-ready text. Read-only: the quest log, the quest window and your bags. Nothing is sent,
-- clicked or automated; the hooks are post-hooks on the quest window buttons and only take notes.
Creditward = {}
local M = Creditward
M.VERSION = "0.1.1"
M.ACCEPT_GRACE = 8        -- seconds after Accept for the first look
M.ACCEPT_SECOND = 20      -- a quest still not in the log at this second look is called missing
M.ACCEPT_LATE = { 30, 90, 300 } -- later looks for a quest that arrives late (seconds after the accept)
M.TURNIN_GRACE = 10       -- seconds after Complete before "no turn-in" is said
M.SAVE_GRACE = 60         -- seconds after a turn-in before "not listed as completed" is said
M.SAVE_LATE = 300         -- one more look for a late completion flag
M.STALE_AFTER = 30        -- "in the log but completed" must last this long (and two reads)
M.STUCK_AFTER = 300       -- "objectives done, quest not complete" must last this long
M.COUNT_AFTER = 60        -- "bags hold more than the quest counts" must last this long
M.CONFIRM_GAP = 3         -- a backwards step must still show this many seconds later
M.LOST_GAP = 5            -- the "since your last logout" comparison is made twice, this far apart
M.LOST_TRIES = 30         -- reads to wait for a loaded quest log after login before giving up
M.RECENT_TURN = 120       -- a quest turned in this recently may still be listed in the log
M.QUIET = 15              -- seconds after a loading screen with nothing said in chat
M.LOAD_GRACE = 10         -- checks due this soon after a loading screen wait
M.PANEL_GRACE = 3         -- seconds after a trade, bank, mail, merchant or loot window closes before bags are compared
M.SCAN_GAP = 2            -- seconds between quest log reads
M.RETRY = 5               -- seconds between tries of a check that could not read
M.MAX_TRIES = 12
M.MAX_ISSUES = 40
M.MAX_QUESTS = 60
M.MAX_OBJ = 10
M.MAX_TEXT = 120
M.MAX_IGNORE = 200
M.MAX_GONE = 80
M.MAX_TURNED = 200        -- quests this character was seen turning in (for the "stale" check)
M.MAX_PENDING = 12
M.MAX_ERRORS = 10
M.ERR_KEEP = 60
M.RECENT = 900            -- issues older than this are not said in chat after a login (window only)
M.SUMMARY_AT = 3          -- this many new issues in one pass are said as one summary line

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v)
  if type(v) == "string" and not isSecret(v) and v ~= "" then
    if #v > M.MAX_TEXT then v = v:sub(1, M.MAX_TEXT) end
    return v
  end
end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
M.isSecret, M.str, M.num, M.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
M.call = call
local function api(ns, fn)
  local t = rawget(_G, ns)
  if type(t) == "table" then
    local f = t[fn]
    if type(f) == "function" then return f end
  end
end
local function global(name) local f = rawget(_G, name); if type(f) == "function" then return f end end
M.api, M.global = api, global

local db, me
local session = { combat = false, pewAt = nil, loginDone = false, queue = {}, seq = 0, lastScan = -100, scanQueued = false,
  dirty = false, logSeen = false, seen = {}, turned = {}, accepted = {}, abandoned = {}, abandonAt = nil, errors = {}, panels = {},
  panelClosedAt = -100, obs = {}, cur = nil, confirm = nil, prevSnap = nil, prevGone = nil, lostState = nil,
  lostFirst = nil, lostTries = 0, wantAt = nil, readFail = nil }
M.session = session

function M.Now() return num(call(global("time"))) or 0 end
local function clockNow() return num(call(global("GetTime"))) or 0 end
-- "|" starts an escape sequence in chat and font strings: text from the game is shown as it is.
function M.esc(s) return (tostring(s or ""):gsub("|", "||")) end
local esc = M.esc
-- When another addon owns /credit, every line names /creditward instead.
function M.Cmds(s)
  if M.longSlash and type(s) == "string" then s = s:gsub("/credit%f[^%w]", "/creditward") end
  return s
end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd0b060Creditward:|r " .. M.Cmds(msg)) end end
M.say = say
function M.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() == true or false
end
M.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
M.after = after
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
M.plural = plural

function M.Dur(sec)
  sec = math.max(0, math.floor(num(sec) or 0))
  if sec < 60 then return sec .. " s" end
  if sec < 3600 then return math.floor(sec / 60) .. " min" end
  if sec < 86400 then
    local h, m = math.floor(sec / 3600), math.floor(sec / 60) % 60
    return h .. " h" .. (m > 0 and (" " .. m .. " min") or "")
  end
  return plural(math.floor(sec / 86400), "day")
end

local function stamp(t)
  local d = global("date")
  return (d and num(t) and str(call(d, "%Y-%m-%d %H:%M", t))) or "?"
end
M.stamp = stamp

-- Player ------------------------------------------------------------------------------------------------------------------
function M.MyClass() return str((select(2, call(global("UnitClass"), "player")))) end
function M.MyClassName() return str((call(global("UnitClass"), "player"))) end
function M.MyRace() return str((call(global("UnitRace"), "player"))) end
function M.MyLevel() return num(call(global("UnitLevel"), "player")) end
function M.Zone()
  local z = str(call(global("GetRealZoneText"))) or str(call(global("GetZoneText")))
  local sub = str(call(global("GetSubZoneText")))
  if z and sub and sub ~= z then return z .. ", " .. sub end
  return z
end
function M.CharKey()
  local name, realm = call(global("UnitFullName"), "player")
  name = str(name) or str((call(global("UnitName"), "player"))) or "?"
  realm = str(realm) or str(call(global("GetNormalizedRealmName"))) or str(call(global("GetRealmName"))) or ""
  realm = realm:gsub("%s", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end
function M.Short(key) return (tostring(key or "?"):gsub("%-.*$", "")) end

-- Quest API ---------------------------------------------------------------------------------------------------------------
function M.QuestTitle(qid)
  return str(call(api("C_QuestLog", "GetTitleForQuestID"), num(qid)))
end

-- true / false from the game's completion flag, nil when it cannot answer.
function M.Done(qid)
  qid = num(qid)
  if not qid or qid <= 0 then return nil end
  local f = api("C_QuestLog", "IsQuestFlaggedCompleted") or global("IsQuestFlaggedCompleted")
  if not f then return nil end
  local ok, r = pcall(f, qid)
  if not ok then return nil end
  return bool(r)
end

-- Is the quest in the log? true / false, nil when the log has not loaded or cannot be asked by ID.
function M.InLog(qid)
  qid = num(qid)
  if not qid or qid <= 0 or not session.logSeen then return nil end
  local f = api("C_QuestLog", "IsOnQuest")
  if f then
    local ok, r = pcall(f, qid)
    if ok then r = bool(r); if r ~= nil then return r end end
  end
  f = api("C_QuestLog", "GetLogIndexForQuestID")
  if f then
    local ok, r = pcall(f, qid)
    if ok then
      if r == nil then return false end
      r = num(r)
      if r then return r > 0 end
    end
  end
  f = global("GetQuestLogIndexByID")
  if f then
    local ok, r = pcall(f, qid)
    if ok then
      r = num(r)
      -- the classic lookup does not see quests under a collapsed header: "not found" is unknown then
      if r and r > 0 then return true end
      if r and not (session.cur and session.cur.partial) then return false end
    end
  end
  return nil
end

-- Daily and weekly quests are never "completed" for good. true / false, nil when unknown (then nothing is claimed).
local function freqRepeats(freq)
  freq = num(freq)
  if not freq then return nil end
  local E = Enum and Enum.QuestFrequency
  local daily = (type(E) == "table" and num(E.Daily)) or num(rawget(_G, "LE_QUEST_FREQUENCY_DAILY"))
  local weekly = (type(E) == "table" and num(E.Weekly)) or num(rawget(_G, "LE_QUEST_FREQUENCY_WEEKLY"))
  if (daily and freq == daily) or (weekly and freq == weekly) then return true end
  if daily or weekly then return false end
  return nil
end
function M.Repeatable(qid, freq)
  local r = bool(call(api("C_QuestLog", "IsRepeatableQuest"), num(qid)))
  local f = freqRepeats(freq)
  if r == true or f == true then return true end
  if r == false then return false end
  return f
end

-- How many quests are in the log, and how many it holds. nil when unknown.
function M.LogFull()
  local n = api("C_QuestLog", "GetNumQuestLogEntries") or global("GetNumQuestLogEntries")
  if not n then return nil end
  local ok, _, quests = pcall(n)
  quests = ok and num(quests) or nil
  -- some clients return only the row count: the quests of the last full read stand in
  if not quests and session.cur and not session.cur.partial then quests = session.cur.n end
  local max = num(call(api("C_QuestLog", "GetMaxNumQuestsCanAccept"))) or num(call(api("C_QuestLog", "GetMaxNumQuests")))
    or num(rawget(_G, "MAX_QUESTS")) or num(rawget(_G, "MAX_QUESTLOG_QUESTS"))
  if not quests or not max then return nil end
  return quests >= max
end

-- Objectives ------------------------------------------------------------------------------------------------------------
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
function M.Counts(text)
  if type(text) ~= "string" then return nil end
  local a, b = text:match("(%d+)%s*/%s*(%d+)")
  return tonumber(a), tonumber(b)
end
-- "Moonstalker Pelt: 2/5" (classic) or "2/5 Moonstalker Pelt" (12.x): the item's name, nil when the text has no count.
function M.ItemName(text)
  if type(text) ~= "string" then return nil end
  local n = text:match("^(.-):%s*%d+%s*/%s*%d+%s*$")
  if not n or trim(n) == "" then n = text:match("^%s*%d+%s*/%s*%d+%s+(.-)%s*$") end
  if not n then return nil end
  n = trim(n)
  if n == "" then return nil end
  return n
end
-- The objective without its count, for messages.
function M.ObjLabel(o)
  if type(o) ~= "table" then return "an objective" end
  if o.item then return o.item end
  local t = o.l or o.txt
  if not t then return "an objective" end
  t = t:gsub("%s*%d+%s*/%s*%d+%s*", " "):gsub(":%s*$", "")
  t = trim(t)
  if t == "" then return "an objective" end
  return t
end

-- Kill, object and event objectives only count up while the quest is held. Items, money and reputation can drop.
M.COUNTABLE = { monster = true, object = true, event = true, log = true, player = true, spell = true }
local function countable(o) return type(o) == "table" and M.COUNTABLE[o.k] == true and num(o.n) ~= nil and num(o.r) ~= nil end
M.Countable = countable

local function objFrom(text, kind, finished, n, r)
  local o = { txt = str(text), k = str(kind), f = bool(finished) }
  n, r = num(n), num(r)
  if (not n or not r) and o.txt then
    local a, b = M.Counts(o.txt)
    n, r = n or a, r or b
  end
  o.n, o.r = n, r
  if o.k == "item" then o.item = M.ItemName(o.txt) end
  return o
end
M.ObjFrom = objFrom

-- Reads the whole quest log. Returns { quests = { [questID] = q }, order, n, t, partial } or nil, reason when a read failed
-- (then nothing is concluded from this read). q = { qid, title, freq, rep, complete, failed, objs }; objs nil = unknown.
function M.ReadLog()
  local out = { quests = {}, order = {}, n = 0, t = M.Now() }
  local function add(q)
    if out.quests[q.qid] then return end
    q.rep = M.Repeatable(q.qid, q.freq)
    out.quests[q.qid] = q
    out.order[#out.order + 1] = q.qid
    out.n = out.n + 1
  end
  local Qn, Qi = api("C_QuestLog", "GetNumQuestLogEntries"), api("C_QuestLog", "GetInfo")
  if Qn and Qi then
    local ok, total = pcall(Qn)
    total = ok and num(total) or nil
    if not total then return nil, "count" end
    local objF, compF, failF = api("C_QuestLog", "GetQuestObjectives"), api("C_QuestLog", "IsComplete"), api("C_QuestLog", "IsFailed")
    for i = 1, math.min(total, 250) do
      local info = call(Qi, i)
      if type(info) ~= "table" then return nil, "entry" end
      local hdr = info.isHeader
      if isSecret(hdr) then return nil, "entry" end
      if hdr == true and bool(info.isCollapsed) == true then out.partial = true end
      if hdr ~= true and bool(info.isHidden) ~= true then
        local qid = num(info.questID)
        if not qid then return nil, "id" end
        if qid > 0 then
          local q = { qid = qid, title = str(info.title) or M.QuestTitle(qid), freq = num(info.frequency) }
          local objs = objF and call(objF, qid)
          if type(objs) == "table" then
            q.objs = {}
            for j = 1, math.min(#objs, M.MAX_OBJ) do
              local o = objs[j]
              if type(o) ~= "table" then q.objs = nil; break end
              q.objs[#q.objs + 1] = objFrom(o.text, o.type, o.finished, o.numFulfilled, o.numRequired)
            end
          end
          q.complete = bool(call(compF, qid))
          q.failed = bool(call(failF, qid))
          add(q)
        end
      end
    end
    return out
  end
  local n, title = global("GetNumQuestLogEntries"), global("GetQuestLogTitle")
  if n and title then
    local total = num(call(n))
    if not total then return nil, "count" end
    local lb, nlb = global("GetQuestLogLeaderBoard"), global("GetNumQuestLeaderBoards")
    for i = 1, math.min(total, 250) do
      local ok, t, _, _, isHeader, collapsed, isComplete, freq, qid = pcall(title, i)
      if not ok or isSecret(isHeader) or isSecret(isComplete) then return nil, "entry" end
      if isHeader == true or isHeader == 1 then
        if collapsed == true or collapsed == 1 then out.partial = true end
      else
        qid = num(qid)
        if not qid then return nil, "id" end
        if qid > 0 then
          local q = { qid = qid, title = str(t), freq = num(freq) }
          q.complete = (isComplete == 1 or isComplete == true)
          q.failed = (isComplete == -1) or nil
          if nlb and lb then
            local c = num(call(nlb, i))
            if c then
              q.objs = {}
              for j = 1, math.min(c, M.MAX_OBJ) do
                local ok2, txt, kind, fin = pcall(lb, j, i)
                if not ok2 then q.objs = nil; break end
                q.objs[#q.objs + 1] = objFrom(txt, kind, fin)
              end
            end
          end
          add(q)
        end
      end
    end
    return out
  end
  return nil, "no API"
end

function M.TitleInLog(title, snap)
  title = str(title)
  if not title then return nil end
  snap = snap or session.cur
  if not snap then return nil end
  for _, qid in ipairs(snap.order) do if snap.quests[qid].title == title then return true, qid end end
  if snap.partial then return nil end   -- a collapsed header hides quests from the classic list
  return false
end

-- Bags ----------------------------------------------------------------------------------------------------------------------
-- Item counts by name in the backpack and the four bags (not the bank, not the reagent bag). Items whose name is still
-- loading are skipped, so a count is never higher than what is really there.
function M.BagCounts()
  local C = rawget(_G, "C_Container")
  local slotsF = (type(C) == "table" and C.GetContainerNumSlots) or global("GetContainerNumSlots")
  local infoF = type(C) == "table" and C.GetContainerItemInfo or nil
  local oldF = (not infoF) and global("GetContainerItemInfo") or nil
  if not slotsF or not (infoF or oldF) then return nil end
  local last = math.min(num(rawget(_G, "NUM_BAG_SLOTS")) or 4, 4)
  local counts = {}
  for bag = 0, last do
    local n = num(call(slotsF, bag)) or 0
    for slot = 1, math.min(n, 64) do
      local name, count
      if infoF then
        local it = call(infoF, bag, slot)
        if type(it) == "table" then
          name = str(it.itemName)
          if not name then local l = str(it.hyperlink); name = l and str(l:match("%[(.-)%]")) end
          count = num(it.stackCount) or 1
        end
      else
        local _, c, _, _, _, _, link = call(oldF, bag, slot)
        local l = str(link)
        name = l and str(l:match("%[(.-)%]"))
        count = num(c) or 1
      end
      if name and count and count > 0 then counts[name] = (counts[name] or 0) + count end
    end
  end
  return counts
end

-- A trade, bank, mail, merchant or loot window is open, or closed a moment ago: bag counts are moving.
function M.PanelBusy()
  if next(session.panels) ~= nil then return true end
  return clockNow() - (session.panelClosedAt or -100) < M.PANEL_GRACE
end

-- Errors the game showed (UI_ERROR_MESSAGE), matched exactly against its own strings ------------------------------------------
function M.Pattern(fmt)
  local p = fmt:gsub("([%%%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  p = p:gsub("%%%%%d%%%$[ds]", ".+")                     -- "%1$s"
  p = p:gsub("%%%%([ds])", function(x) return x == "d" and "%d+" or ".+" end)
  return "^" .. p .. "$"
end
M.ACCEPT_ERRORS = {
  { "ERR_QUEST_LOG_FULL", "your quest log is full" }, { "ERR_QUEST_ALREADY_ON", "you are already on this quest" },
  { "ERR_QUEST_ALREADY_DONE", "you already completed this quest" }, { "ERR_QUEST_ALREADY_DONE_DAILY", "you already did this daily quest" },
  { "ERR_QUEST_NEED_PREREQS", "a quest before it is missing" }, { "ERR_QUEST_ONLY_ONE_TIMED", "you can hold only one timed quest" },
  { "ERR_QUEST_FAILED_LOW_LEVEL", "your level is too low" }, { "ERR_QUEST_FAILED_TOO_MANY_DAILY_QUESTS", "too many daily quests" },
  { "ERR_QUEST_FAILED_WRONG_RACE", "the quest is not for your race" }, { "ERR_QUEST_FAILED_EXPANSION", "the quest is not available" },
  -- a quest that hands you an item is refused with "Inventory is full." when the bags are full
  { "ERR_INV_FULL", "your bags are full" },
}
M.TURNIN_ERRORS = {
  { "ERR_INV_FULL", "your bags are full" }, { "ERR_QUEST_FAILED_BAG_FULL_S", "your bags are full" },
  { "ERR_QUEST_FAILED_MISSING_ITEMS", "a quest item is missing" }, { "ERR_QUEST_FAILED_NOT_ENOUGH_MONEY", "not enough money" },
  { "ERR_NOT_ENOUGH_MONEY", "not enough money" }, { "ERR_ITEM_MAX_COUNT", "you cannot carry more of the reward" },
  { "ERR_QUEST_FAILED_MAX_COUNT_S", "you cannot carry more of the reward" }, { "ERR_QUEST_UNKNOWN_COMPLETE", "the quest is not complete" },
  { "ERR_QUEST_FAILED_CAIS", "play time limit" },
}
function M.Refusal(from, to, list)
  for _, e in ipairs(session.errors) do
    if e.t >= from - 1 and e.t <= to then
      for _, pair in ipairs(list) do
        local fmt = str(rawget(_G, pair[1]))
        if fmt and (e.msg == fmt or e.msg:match(M.Pattern(fmt))) then return pair[2] end
      end
    end
  end
end
function M.OnError(...)
  local t = M.Now()
  for i = 1, select("#", ...) do
    local s = str((select(i, ...)))
    if s then
      session.errors[#session.errors + 1] = { t = t, msg = s }
      break
    end
  end
  while #session.errors > M.MAX_ERRORS do table.remove(session.errors, 1) end
  for i = #session.errors, 1, -1 do if t - session.errors[i].t > M.ERR_KEEP then table.remove(session.errors, i) end end
end

-- Issues ------------------------------------------------------------------------------------------------------------------
M.KINDS = {
  accept = "accepted, not in your quest log",
  shared = "shared quest not added",
  turnin = "Complete clicked, no turn-in",
  unsaved = "turned in, not listed as completed",
  stale = "in your log, already completed",
  stuck = "objectives done, quest not complete",
  count = "bags hold more than the quest counts",
  back = "progress went backwards",
  lost = "gone since your last logout",
  lostprog = "progress lower than at your last logout",
}
-- Notes: things that happened, nothing to wait for.
M.NOTES = { back = true, lost = true, lostprog = true }
M.STATES = { open = true, fixed = true, gone = true, note = true, ignored = true }

local listeners = {}
function M.OnChange(fn) listeners[#listeners + 1] = fn end
function M.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

function M.FindIssue(kind, qid, sub, states)
  for _, r in ipairs(me.issues) do
    if r.kind == kind and r.qid == qid and r.sub == sub and (states == nil or states[r.st]) then return r end
  end
end
function M.FindKey(key)
  for _, r in ipairs(me.issues) do if r.key == key then return r end end
end
local OPEN = { open = true }
local LIVE = { open = true, note = true }

local function objLines(qid)
  local q = session.cur and session.cur.quests[qid]
  if not q or not q.objs then return nil end
  local out = {}
  for i = 1, math.min(#q.objs, 6) do
    local o = q.objs[i]
    out[#out + 1] = (o.txt or M.ObjLabel(o)) .. (o.f == true and " (done)" or "")
  end
  return out
end

-- Opens an issue (one per quest, kind and objective). Returns the record, or nil when it is already known or ignored.
function M.OpenIssue(kind, qid, title, d, sub, why)
  if not me or not M.KINDS[kind] then return nil end
  qid = num(qid)
  if qid and me.ignore[qid] then return nil end
  if M.FindIssue(kind, qid, sub, LIVE) then return nil end
  session.seq = session.seq + 1
  local t = M.Now()
  local rec = { kind = kind, qid = qid, title = str(title) or (qid and M.QuestTitle(qid)) or nil, t = t, sub = sub,
    st = M.NOTES[kind] and "note" or "open", d = d or {}, lvl = M.MyLevel(), zone = M.Zone(), logins = 0 }
  rec.d.objs = rec.d.objs or (qid and objLines(qid)) or nil
  rec.key = kind .. ":" .. tostring(qid or sub or "?") .. ":" .. t .. ":" .. session.seq
  table.insert(me.issues, 1, rec)
  M.Trim()
  session.fresh = session.fresh or {}
  session.fresh[#session.fresh + 1] = rec
  if why ~= "batch" then M.SayFresh(why) end
  M.Changed("issues")
  return rec
end

-- The list is capped; settled records go first.
function M.Trim()
  while #me.issues > M.MAX_ISSUES do
    local drop
    for i = #me.issues, 1, -1 do if me.issues[i].st ~= "open" then drop = i; break end end
    table.remove(me.issues, drop or #me.issues)
  end
end

function M.Settle(rec, st, quiet)
  if not rec or rec.st ~= "open" then return false end
  rec.st, rec.at = st, M.Now()
  if st == "fixed" and not quiet then M.Notify(M.FixedLine(rec), rec, "fix", "fixed") end
  M.Changed("issues")
  return true
end

-- Chat --------------------------------------------------------------------------------------------------------------------
function M.InQuiet()
  if not session.pewAt then return true end
  return clockNow() - session.pewAt < M.QUIET
end
local function qlabel(rec) return "\"" .. esc(rec.title or (rec.qid and ("quest " .. rec.qid)) or rec.sub or "a quest") .. "\"" end
M.QLabel = qlabel

function M.IssueLine(rec)
  local d, k = rec.d or {}, rec.kind
  local s
  if k == "accept" then
    s = qlabel(rec) .. " was accepted, but " .. M.Dur(math.max(M.ACCEPT_GRACE, (d.checked or rec.t) - (d.at or rec.t))) .. " later it is not in your quest log."
  elseif k == "shared" then
    s = "You accepted the shared quest " .. qlabel(rec) .. ", but it is not in your quest log."
  elseif k == "turnin" then
    s = "You clicked to complete " .. qlabel(rec) .. ", but it is still in your quest log and the game reported no turn-in."
  elseif k == "unsaved" then
    s = qlabel(rec) .. (d.left and " left your quest log without a turn-in from the game" or " was turned in") ..
      ", but the game does not list it as completed" .. (d.inlog and ", and it is still in your log." or ".")
  elseif k == "stale" then
    s = qlabel(rec) .. " is in your quest log, but the game already lists it as completed."
  elseif k == "stuck" then
    s = "All objectives of " .. qlabel(rec) .. " show done, but the quest is not marked complete (" .. M.Dur(d.since or M.STUCK_AFTER) .. ")."
  elseif k == "count" then
    s = "Your bags hold " .. tostring(d.have or "?") .. " " .. esc(d.item or "items") .. ", but " .. qlabel(rec) ..
      " counts " .. tostring(d.n or "?") .. "/" .. tostring(d.r or "?") .. "."
  elseif k == "back" then
    s = qlabel(rec) .. ": " .. esc(d.label or "an objective") .. " went back from " .. tostring(d.from) .. "/" .. tostring(d.r) ..
      " to " .. tostring(d.to) .. "/" .. tostring(d.r) .. "."
  elseif k == "lost" then
    s = qlabel(rec) .. " was in your quest log at your last logout (" .. stamp(d.since) .. ") and is gone now, not completed."
  elseif k == "lostprog" then
    s = qlabel(rec) .. ": " .. esc(d.label or "an objective") .. " is " .. tostring(d.to) .. "/" .. tostring(d.r) .. " now, " ..
      tostring(d.from) .. "/" .. tostring(d.r) .. " at your last logout (" .. stamp(d.since) .. ")."
  else
    s = qlabel(rec) .. ": " .. tostring(M.KINDS[k] or k)
  end
  return s
end

function M.FixedLine(rec)
  local k = rec.kind
  if k == "accept" or k == "shared" then
    return qlabel(rec) .. " is in your quest log now, " .. M.Dur(M.Now() - (rec.t or M.Now())) .. " after it was reported missing."
  elseif k == "turnin" or k == "unsaved" then
    return qlabel(rec) .. " counts as completed now."
  elseif k == "stuck" then
    return qlabel(rec) .. " is marked complete now."
  elseif k == "count" then
    return qlabel(rec) .. " counts your " .. esc(rec.d and rec.d.item or "items") .. " now."
  end
  return qlabel(rec) .. ": settled."
end

-- What players tried. Worded no stronger than the reports: Creditward cannot see what the server will do.
M.ADVICE = {
  accept = "Talk to the quest giver again: if the quest is offered again, accept it again. A player reported (Dec 5) an accepted quest that never reached the log. If it stays missing, use the ticket text.",
  shared = "Check your quest log before the escort starts and ask for the quest to be shared again. A player reported (Dec 5, Razorfen Kraul) that the shared quest was not added; taking it from the escort NPC by hand did not help them, and the escort failed for them alone. If it stays missing, use the ticket text.",
  turnin = "Check your bag space and that the quest items are still in your bags, then talk to the NPC again. If the window shows the quest as complete and it still does not go through, use the ticket text.",
  unsaved = "Relog and look again. If the quest comes back into your log, the turn-in did not stick (one player reported lost progress after a disconnect, Dec 6): note what you got and use the ticket text.",
  stale = "The game's completion flag says this quest is done. A player reported (Dec 9) a duplicate chain quest after a forced layer change and did not know whether dropping it was safe. Creditward cannot tell what the server will do: if the chain matters, ask support (ticket text) before you abandon it.",
  stuck = "Relog first. Players reported steps that did not register (Dec 9, the God Hakkar egg) and one player's step went through after logging out for about ten minutes (Dec 9, Call of Water). If it stays, use the ticket text.",
  count = "Relog and look again. If the quest still counts fewer than your bags hold, use the ticket text; do not sell or destroy the items meanwhile.",
  back = "This can follow a disconnect or a server rollback (one player reported lost progress, Dec 6). Note what was lost before you redo it; the ticket text lists it.",
  lost = "If you did not abandon it, this can be a rollback (one player reported lost progress and a lost flight path after a disconnect, Dec 6). The quest giver may offer it again; the ticket text lists what was lost.",
  lostprog = "This can be a rollback after a disconnect (one player reported redoing a quest, Dec 6). Note what was lost before you redo it; the ticket text lists it.",
}

-- Said now, after combat, or after the loading-screen quiet. Old news found at login stays in the window.
function M.Notify(msg, rec, why, kind)
  if not me or M.Paused() then return false end
  if kind == "fixed" then
    if not db.opts.fixed then return false end
  elseif not db.opts.alert then
    return false
  end
  local recent = rec == nil or (M.Now() - (rec.t or 0)) <= M.RECENT
  if why == "login" and not recent then return false end
  if inCombat() or M.InQuiet() then
    for _, q in ipairs(session.queue) do if q == msg then return false end end
    if #session.queue < 10 then session.queue[#session.queue + 1] = msg end
    return false
  end
  say(msg)
  if kind == nil and db.opts.sound and SOUNDKIT and PlaySound then call(PlaySound, SOUNDKIT.TELL_MESSAGE or SOUNDKIT.RAID_WARNING) end
  return true
end

-- New issues from one pass: one line each, or one summary line when there are many.
function M.SayFresh(why)
  local list = session.fresh or {}
  session.fresh = {}
  if #list == 0 then return 0 end
  if #list >= M.SUMMARY_AT then
    M.Notify(plural(#list, "quest step") .. " may not have counted (" .. M.KINDS[list[1].kind] .. " and more). /credit for the list.", nil, why)
    return #list
  end
  for _, rec in ipairs(list) do M.Notify(M.IssueLine(rec) .. " /credit for details.", rec, why) end
  return #list
end

function M.Flush()
  if not me or M.Paused() or inCombat() or M.InQuiet() then return 0 end
  local q = session.queue
  session.queue = {}
  for _, m in ipairs(q) do say(m) end
  return #q
end

-- Pending checks (accept, turn-in, completion flag). Saved per character so a /reload does not lose them. ----------------------
function M.FindPending(id)
  for _, p in ipairs(me.pending) do if p.id == id then return p end end
end
function M.RemovePending(p)
  for i, x in ipairs(me.pending) do if x == p then table.remove(me.pending, i); return true end end
  return false
end
-- Timers carry a token: a newer schedule (or a /reload) makes the older ones do nothing.
function M.Schedule(p, delay)
  p.tok = (p.tok or 0) + 1
  local id, tok = p.id, p.tok
  after(math.max(0.5, delay), function()
    local q = me and M.FindPending(id)
    if not q or q.tok ~= tok then return end
    M.RunPending(q)
  end)
end
function M.AddPending(p, delay)
  if not me then return nil end
  for _, x in ipairs(me.pending) do
    if x.kind == p.kind and x.qid == p.qid and x.title == p.title then return x end
  end
  session.seq = session.seq + 1
  p.id = M.Now() .. ":" .. session.seq
  p.tries = 0
  table.insert(me.pending, p)
  while #me.pending > M.MAX_PENDING do table.remove(me.pending, 1) end
  M.Schedule(p, delay)
  return p
end

function M.InLoad() return session.pewAt ~= nil and clockNow() - session.pewAt < M.LOAD_GRACE end

function M.RunPending(p)
  if not me then return end
  if inCombat() or M.InLoad() then p.waiting = true; session.dirty = true; return end
  p.waiting = nil
  p.tries = (p.tries or 0) + 1
  local fn = M.Checks[p.kind]
  local ok, done = pcall(fn, p)
  if not ok then done = true end
  if done then M.RemovePending(p)
  elseif p.tries >= M.MAX_TRIES then M.RemovePending(p)
  else M.Schedule(p, p.next or M.RETRY); p.next = nil end
end

-- Checks that had to wait (combat, a loading screen) run now.
function M.RunWaiting()
  if not me then return 0 end
  local n = 0
  local list = {}
  for _, p in ipairs(me.pending) do if p.waiting then list[#list + 1] = p end end
  for _, p in ipairs(list) do M.RunPending(p); n = n + 1 end
  return n
end

M.Checks = {}
function M.Checks.accept(p)
  local inlog, qid
  if p.qid then inlog = M.InLog(p.qid) else inlog, qid = M.TitleInLog(p.title, M.FreshLog()) end
  if inlog == nil then return false end
  local kind = p.shared and "shared" or "accept"
  local sub = (not p.qid) and p.title or nil
  if inlog then
    local rec = M.FindIssue(kind, p.qid, sub, OPEN)
    if rec then M.Settle(rec, "fixed") end
    return true
  end
  local now = M.Now()
  if p.qid then
    -- the game confirmed the accept: the quest reached the log and has left it again (abandoned, failed, turned in)
    if (session.accepted[p.qid] or 0) >= p.at - 1 then
      local rec = M.FindIssue(kind, p.qid, sub, OPEN)
      if rec then M.Settle(rec, "fixed", true) end
      return true
    end
    if (session.turned[p.qid] or 0) >= p.at - 1 then return true end   -- turned in right away
    local done = M.Done(p.qid)
    if done == true then return true end                               -- completed on the spot
  end
  if M.Refusal(p.at, p.at + M.ACCEPT_GRACE + 2, M.ACCEPT_ERRORS) then return true end -- the game said why
  if M.LogFull() == true then return true end
  -- a slow server: a second look before anything is said
  if not p.reported and now < p.at + M.ACCEPT_SECOND then p.next = math.max(1, p.at + M.ACCEPT_SECOND - now); return false end
  if not p.reported then
    p.reported = true
    M.OpenIssue(kind, p.qid, p.title, { at = p.at, checked = now, from = p.from }, sub, "check")
  end
  -- keep looking for a late arrival
  p.stage = (p.stage or 0) + 1
  local nxt = M.ACCEPT_LATE[p.stage]
  if not nxt then return true end
  p.next = math.max(1, p.at + nxt - now)
  return false
end

function M.Checks.turnin(p)
  local turned = session.turned[p.qid]
  if turned and turned >= p.at - 1 then return true end   -- the turn-in event came: its own check runs
  local inlog = M.InLog(p.qid)
  if inlog == nil then return false end
  local now = M.Now()
  if inlog then
    if M.Refusal(p.at, p.at + M.TURNIN_GRACE + 2, M.TURNIN_ERRORS) then return true end
    -- a slow server can send the turn-in later: a second look before anything is said
    local second = p.at + 2 * M.TURNIN_GRACE
    if now < second then p.next = math.max(1, second - now); return false end
    M.OpenIssue("turnin", p.qid, p.title, { at = p.at }, nil, "check")
    return true
  end
  local done = M.Done(p.qid)
  if done == nil then return false end
  if done == true then return true end
  if p.rep ~= false then return true end   -- repeatable or unknown: no claim
  -- the completion flag (and the turn-in event) can come late: the same grace as after a turn-in event
  if now < p.at + M.SAVE_GRACE then p.next = math.max(1, p.at + M.SAVE_GRACE - now); return false end
  M.OpenIssue("unsaved", p.qid, p.title, { at = p.at, left = true }, nil, "check")
  return true
end

function M.Checks.unsaved(p)
  if p.rep ~= false then return true end
  local done = M.Done(p.qid)
  if done == nil then return false end
  if done == true then
    local rec = M.FindIssue("unsaved", p.qid, nil, OPEN)
    if rec then M.Settle(rec, "fixed") end
    return true
  end
  if not p.reported then
    p.reported = true
    M.OpenIssue("unsaved", p.qid, p.title, { at = p.at, inlog = M.InLog(p.qid) == true }, nil, "check")
    p.next = math.max(1, p.at + M.SAVE_LATE - M.Now())
    return false
  end
  return true
end

-- Quest log reads -----------------------------------------------------------------------------------------------------------
-- A fresh read for a check (not throttled; never in combat). nil when unreadable.
function M.FreshLog()
  if inCombat() then return nil end
  local snap = M.ReadLog()
  if snap then session.cur = session.cur or snap end
  return snap
end

local function obsGet(key) return session.obs[key] end
-- A condition must be seen in two reads at least `wait` seconds apart before it is said.
local function observe(key, t, wait, data)
  local o = session.obs[key]
  if not o then
    o = { first = t, n = 1, data = data }
    session.obs[key] = o
    M.WantScan(wait + 1)
    return false, o
  end
  o.n = o.n + 1
  if data then o.data = data end
  if t - o.first >= wait and o.n >= 2 then return true, o end
  M.WantScan(math.max(1, o.first + wait - t + 1))
  return false, o
end
M.Observe = observe

-- One more read later (only while something is waiting for a second look).
function M.WantScan(sec)
  local at = clockNow() + sec
  if session.wantAt and session.wantAt <= at and session.wantAt > clockNow() then return end
  session.wantAt = at
  after(sec, function()
    session.wantAt = nil
    M.RequestScan("timer")
  end)
end

local function recentlyTurned(qid, t) return session.turned[qid] ~= nil and t - session.turned[qid] < M.RECENT_TURN end
local function acceptedSince(qid, t) return session.accepted[qid] ~= nil and session.accepted[qid] >= t - 1 end

function M.Scan(why)
  if not me then return nil end
  if inCombat() then session.dirty = true; return nil end
  session.lastScan = clockNow()
  local snap, err = M.ReadLog()
  if not snap then session.readFail = err or "?"; return nil end
  session.readFail = nil
  session.logSeen = true
  local t = snap.t
  local prev = session.cur
  session.cur = snap
  local seen = {}
  local bags

  for _, qid in ipairs(snap.order) do
    local q = snap.quests[qid]
    local title = q.title
    session.seen[qid] = true
    -- a quest that is in the log and already flagged completed
    local key = "stale:" .. qid
    seen[key] = true
    -- judged only for quests this character was seen turning in: the flag of a quest never seen done is not trusted
    if q.rep == false and me.turned[qid] and not recentlyTurned(qid, t) and M.Done(qid) == true then
      local due = observe(key, t, M.STALE_AFTER)
      if due then M.OpenIssue("stale", qid, title, {}, nil, "batch"); session.obs[key] = nil end
    else
      session.obs[key] = nil
      local rec = M.FindIssue("stale", qid, nil, OPEN)
      if rec and M.Done(qid) == false then M.Settle(rec, "fixed", true) end
    end

    local objs = q.objs
    if objs and #objs > 0 then
      -- all objectives done, quest not complete
      local all = true
      for _, o in ipairs(objs) do if o.f ~= true then all = false end end
      key = "stuck:" .. qid
      seen[key] = true
      if all and q.complete == false and q.failed ~= true then
        local due, o = observe(key, t, M.STUCK_AFTER)
        if due then M.OpenIssue("stuck", qid, title, { since = t - o.first }, nil, "batch"); session.obs[key] = nil end
      else
        session.obs[key] = nil
        if q.complete == true then
          local rec = M.FindIssue("stuck", qid, nil, OPEN)
          if rec then M.Settle(rec, "fixed") end
        end
      end

      for i, o in ipairs(objs) do
        -- bags hold more of a quest item than the quest counts
        -- (not for a failed quest: the server stops counting its items)
        if o.k == "item" and o.item and o.n and o.r and q.failed ~= true then
          key = "count:" .. qid .. ":" .. i
          seen[key] = true
          if o.n < o.r then
            if bags == nil then
              bags = (not M.PanelBusy()) and M.BagCounts() or false
              -- bags are moving (or unreadable): look again once the window has closed
              if bags == false and next(session.panels) == nil then M.WantScan(M.PANEL_GRACE + 1) end
            end
            local have = bags and bags[o.item]
            if have and have > o.n then
              local due = observe(key, t, M.COUNT_AFTER, { have = have })
              if due then
                M.OpenIssue("count", qid, title, { item = o.item, have = have, n = o.n, r = o.r }, tostring(i), "batch")
                session.obs[key] = nil
              end
            elseif bags then
              session.obs[key] = nil
            end
          else
            session.obs[key] = nil
          end
          if bags ~= false then
            local rec = M.FindIssue("count", qid, tostring(i), OPEN)
            if rec then
              local h = bags and bags[o.item]
              if o.n >= o.r or (h ~= nil and o.n >= h) or (bags and h == nil) then M.Settle(rec, "fixed", o.n < o.r and h == nil) end
            end
          end
        end
        -- kill / object / event progress that went backwards in this session (opt-in: counters can reset by design)
        key = "back:" .. qid .. ":" .. i
        local pq = prev and prev.quests[qid]
        local po = pq and pq.objs and #pq.objs == #objs and pq.objs[i]
        local cand = obsGet(key)
        if cand then
          seen[key] = true
          if q.failed == true or acceptedSince(qid, cand.first) or not countable(o) or o.r ~= cand.data.r or o.n >= cand.data.from then
            session.obs[key] = nil
          elseif t - cand.first >= M.CONFIRM_GAP then
            M.OpenIssue("back", qid, title, { label = M.ObjLabel(o), from = cand.data.from, to = o.n, r = o.r }, tostring(i), "batch")
            session.obs[key] = nil
          else
            M.WantScan(math.max(1, cand.first + M.CONFIRM_GAP - t + 1))
          end
        elseif db.opts.back and po and countable(o) and countable(po) and q.failed ~= true and o.r == po.r and o.n < po.n
          and not acceptedSince(qid, prev.t) then
          seen[key] = true
          observe(key, t, M.CONFIRM_GAP, { from = po.n, r = o.r })
        end
      end
    end

    -- an accept or shared quest reported missing has arrived
    for _, kind in ipairs({ "accept", "shared" }) do
      local rec = M.FindIssue(kind, qid, nil, OPEN) or M.FindIssue(kind, nil, title, OPEN)
      if rec then M.Settle(rec, "fixed") end
    end
  end

  -- observations for quests that left the log are dropped
  for key in pairs(session.obs) do if not seen[key] then session.obs[key] = nil end end

  -- open issues about quests that left the log
  for _, rec in ipairs(me.issues) do
    if rec.st == "open" and rec.qid and not snap.quests[rec.qid] then
      local k = rec.kind
      if k == "stale" or k == "stuck" or k == "count" then
        if M.InLog(rec.qid) == false then M.Settle(rec, "gone", true) end
      elseif k == "turnin" or k == "unsaved" then
        if M.Done(rec.qid) == true then M.Settle(rec, "fixed") end
      end
    end
  end

  session.cur = snap
  M.SaveSnap(snap)
  if session.lostState and not M.InQuiet() then M.LostPass(snap) end
  M.SayFresh(why == "login" and "login" or "scan")
  M.Changed("scan")
  return snap
end

function M.RequestScan(why)
  if not me then return false end
  if inCombat() then session.dirty = true; return false end
  local wait = M.SCAN_GAP - (clockNow() - session.lastScan)
  if wait <= 0 then M.Scan(why); return true end
  if session.scanQueued then return false end
  session.scanQueued = true
  after(wait, function() session.scanQueued = false; M.Scan(why) end)
  return true
end

-- Since the last logout --------------------------------------------------------------------------------------------------------
-- The log is saved after every read (capped); at the next login it is compared with the loaded log, twice.
function M.SaveSnap(snap)
  local out = { t = snap.t, quests = {}, partial = snap.partial or nil }
  local n = 0
  for _, qid in ipairs(snap.order) do
    if n >= M.MAX_QUESTS then break end
    local q = snap.quests[qid]
    local e = { title = q.title, rep = q.rep }
    if q.objs then
      e.objs = {}
      for i = 1, math.min(#q.objs, M.MAX_OBJ) do
        local o = q.objs[i]
        e.objs[i] = { k = o.k, n = o.n, r = o.r, l = str(M.ObjLabel(o)) }
      end
    end
    out.quests[qid] = e
    n = n + 1
  end
  me.snap = out
  me.gone = {}
end

function M.LostCandidates(prev, snap, gone)
  local out = {}
  for qid, pq in pairs(prev.quests) do
    local q = snap.quests[qid]
    if not q then
      -- with a collapsed header the list is not complete: a missing quest is unknown, not lost
      if not snap.partial and not gone[qid] and pq.rep == false and M.InLog(qid) == false and M.Done(qid) == false then
        out["lost:" .. qid] = { kind = "lost", qid = qid, title = pq.title, d = { since = prev.t } }
      end
    elseif q.objs and pq.objs and #q.objs == #pq.objs and q.failed ~= true and not gone[qid] then
      for i, o in ipairs(q.objs) do
        local po = pq.objs[i]
        if countable(o) and countable(po) and o.r == po.r and o.n < po.n then
          out["lostprog:" .. qid .. ":" .. i] = { kind = "lostprog", qid = qid, title = q.title or pq.title, sub = tostring(i),
            d = { since = prev.t, label = po.l or M.ObjLabel(o), from = po.n, to = o.n, r = o.r } }
          break
        end
      end
    end
  end
  return out
end

function M.LostPass(snap)
  local prev = session.prevSnap
  if not prev or not db.opts.login then session.lostState, session.prevSnap = nil, nil; return 0 end
  session.lostTries = session.lostTries + 1
  if session.lostTries > M.LOST_TRIES then session.lostState, session.prevSnap = nil, nil; return 0 end
  -- an empty log right after login may simply not be loaded yet: unknown, not "everything is gone"
  if snap.n == 0 then M.WantScan(M.LOST_GAP); return 0 end
  local cands = M.LostCandidates(prev, snap, session.prevGone or {})
  if not session.lostFirst then
    session.lostFirst = { t = snap.t, cands = cands }
    M.WantScan(M.LOST_GAP)
    return 0
  end
  if snap.t - session.lostFirst.t < M.LOST_GAP then M.WantScan(M.LOST_GAP); return 0 end
  local n = 0
  local keys = {}
  for key in pairs(cands) do if session.lostFirst.cands[key] then keys[#keys + 1] = key end end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local c = cands[key]
    if M.OpenIssue(c.kind, c.qid, c.title, c.d, c.sub, "batch") then n = n + 1 end
  end
  session.lostState, session.prevSnap, session.prevGone, session.lostFirst = nil, nil, nil, nil
  return n
end

-- Text ----------------------------------------------------------------------------------------------------------------------
function M.StateText(rec)
  if rec.st == "open" then return "|cffff6060open|r" end
  if rec.st == "fixed" then return "|cff40c040settled " .. stamp(rec.at) .. "|r" end
  if rec.st == "gone" then return "|cff909090quest left the log|r" end
  if rec.st == "ignored" then return "|cff909090ignored|r" end
  return "|cffe0b050noted|r"
end
function M.IssueRow(rec)
  return stamp(rec.t) .. " " .. M.IssueLine(rec) .. " " .. M.StateText(rec)
end

function M.LatestOpen()
  for _, r in ipairs(me.issues) do if r.st == "open" or r.st == "note" then return r end end
end

function M.TicketText(rec)
  local out = {}
  local function add(s) out[#out + 1] = s end
  add("Quest step not counted (WoW: Forever)")
  local realm = M.CharKey():match("%-(.+)$") or "?"
  add("Character: " .. M.Short(M.CharKey()) .. " - " .. realm .. ", level " .. tostring(M.MyLevel() or "?") .. " " ..
    tostring(M.MyRace() or "") .. " " .. tostring(M.MyClassName() or M.MyClass() or ""))
  add("Quest: " .. (rec.title or rec.sub or "?") .. (rec.qid and (" (quest ID " .. rec.qid .. ")") or ""))
  add("Problem: " .. tostring(M.KINDS[rec.kind] or rec.kind))
  add("Seen: " .. stamp(rec.t) .. (rec.zone and (", " .. rec.zone) or "") .. (rec.lvl and (", at level " .. rec.lvl) or ""))
  add("Details: " .. M.IssueLine(rec):gsub("||", "|"))
  if rec.d and rec.d.objs then
    add("Objectives at the time:")
    for _, l in ipairs(rec.d.objs) do add("- " .. l) end
  end
  if rec.st == "fixed" then add("Settled by itself at " .. stamp(rec.at) .. ".")
  elseif rec.st == "open" then add("Still open when this text was made (" .. stamp(M.Now()) .. ").") end
  add("Logins and reloads since: " .. tostring(rec.logins or 0))
  add("Recorded by the Creditward addon from the game's quest log, quest window and bags.")
  return table.concat(out, "\n")
end

function M.Counts3()
  local open, notes, settled = 0, 0, 0
  for _, r in ipairs(me.issues) do
    if r.st == "open" then open = open + 1 elseif r.st == "note" then notes = notes + 1 else settled = settled + 1 end
  end
  return open, notes, settled
end

function M.LogLine()
  local s = session.cur
  if session.readFail then return "The quest log could not be read on the last try; Creditward tries again on the next change." end
  if not s then return "The quest log has not been read yet." end
  local watched = 0
  for _, qid in ipairs(s.order) do if s.quests[qid].objs and #s.quests[qid].objs > 0 then watched = watched + 1 end end
  return "Quest log: " .. plural(s.n, "quest") .. ", " .. plural(watched, "quest") .. " with objectives, read " .. stamp(s.t) ..
    (s.partial and " (a collapsed header hides some quests from the list)" or "") .. "."
end

function M.StatusLine()
  local open, notes = M.Counts3()
  local o = db.opts
  return string.format("%s, %s. %s Lines %s, settled lines %s, logout check %s, backwards notes %s, sound %s%s.",
    plural(open, "open issue"), plural(notes, "note"), M.LogLine(), o.alert and "on" or "off", o.fixed and "on" or "off",
    o.login and "on" or "off", o.back and "on" or "off", o.sound and "on" or "off", M.Paused() and " (paused on this character)" or "")
end

function M.Sample()
  local t = M.Now()
  return { sample = true, kind = "count", qid = 1003, title = "A Lost Master", t = t - 90, st = "open",
    d = { item = "Fine Moonstalker Pelt", have = 5, n = 2, r = 5, objs = { "Fine Moonstalker Pelt: 2/5" } }, lvl = 20,
    zone = "Darkshore", logins = 0 }
end

-- Saved data ----------------------------------------------------------------------------------------------------------------
M.DEFAULTS = { alert = true, fixed = true, login = true, sound = false, back = false }
local PENDING_KINDS = { accept = true, turnin = true, unsaved = true }

local function cleanObj(o)
  if type(o) ~= "table" then return nil end
  return { k = str(o.k), n = num(o.n), r = num(o.r), l = str(o.l) }
end
local function cleanSnap(s)
  if type(s) ~= "table" or type(s.quests) ~= "table" then return nil end
  local out = { t = num(s.t) or 0, quests = {}, partial = s.partial == true or nil }
  local n = 0
  for qid, e in pairs(s.quests) do
    if n >= M.MAX_QUESTS then break end
    if num(qid) and qid > 0 and type(e) == "table" then
      local q = { title = str(e.title), rep = bool(e.rep) }
      if type(e.objs) == "table" then
        q.objs = {}
        for i = 1, math.min(#e.objs, M.MAX_OBJ) do
          local c = cleanObj(e.objs[i])
          if not c then q.objs = nil; break end
          q.objs[i] = c
        end
      end
      out.quests[qid] = q
      n = n + 1
    end
  end
  return out
end
M.CleanSnap = cleanSnap

local function cleanDetail(d)
  local out = {}
  if type(d) ~= "table" then return out end
  for _, k in ipairs({ "at", "checked", "have", "n", "r", "from", "to", "since" }) do out[k] = num(d[k]) end
  out.item, out.label = str(d.item), str(d.label)
  out.left, out.inlog = d.left == true or nil, d.inlog == true or nil
  if type(d.objs) == "table" then
    out.objs = {}
    for i = 1, math.min(#d.objs, 6) do local l = str(d.objs[i]); if l then out.objs[#out.objs + 1] = l end end
  end
  return out
end

-- Saved data from disk is rebuilt into fresh tables: wrong types are dropped, lists are capped.
function M.Init()
  local raw = type(CreditwardDB) == "table" and CreditwardDB or {}
  local fresh = { opts = {} }
  local ro = type(raw.opts) == "table" and raw.opts or {}
  for k, v in pairs(M.DEFAULTS) do if type(ro[k]) == "boolean" then fresh.opts[k] = ro[k] else fresh.opts[k] = v end end
  CreditwardDB = fresh
  db = fresh
  local rawMe = type(CreditwardCharDB) == "table" and CreditwardCharDB or {}
  local freshMe = { paused = rawMe.paused == true or nil, issues = {}, pending = {}, ignore = {}, gone = {}, turned = {} }
  if type(rawMe.issues) == "table" then
    for _, r in ipairs(rawMe.issues) do
      if #freshMe.issues >= M.MAX_ISSUES then break end
      if type(r) == "table" and M.KINDS[r.kind] and num(r.t) and M.STATES[r.st] and (num(r.qid) or str(r.sub)) then
        freshMe.issues[#freshMe.issues + 1] = { kind = r.kind, qid = num(r.qid), title = str(r.title), t = r.t, sub = str(r.sub),
          st = r.st, at = num(r.at), d = cleanDetail(r.d), lvl = num(r.lvl), zone = str(r.zone),
          logins = math.min(num(r.logins) or 0, 9999), key = str(r.key) or (r.kind .. ":" .. r.t .. ":r" .. #freshMe.issues) }
      end
    end
  end
  -- duplicate keys from an edited file stay distinct
  local keys = {}
  for i, r in ipairs(freshMe.issues) do
    if keys[r.key] then r.key = r.key .. ":d" .. i end
    keys[r.key] = true
  end
  if type(rawMe.pending) == "table" then
    for _, p in ipairs(rawMe.pending) do
      if #freshMe.pending >= M.MAX_PENDING then break end
      if type(p) == "table" and PENDING_KINDS[p.kind] and num(p.at) and (num(p.qid) or str(p.title)) then
        freshMe.pending[#freshMe.pending + 1] = { kind = p.kind, qid = num(p.qid), title = str(p.title), at = p.at,
          rep = bool(p.rep), shared = p.shared == true or nil, stage = num(p.stage), reported = p.reported == true or nil,
          id = str(p.id) or (p.at .. ":r" .. #freshMe.pending), tries = 0 }
      end
    end
  end
  if type(rawMe.ignore) == "table" then
    local n = 0
    for k, v in pairs(rawMe.ignore) do if num(k) and v == true and n < M.MAX_IGNORE then freshMe.ignore[k] = true; n = n + 1 end end
  end
  if type(rawMe.turned) == "table" then
    local n = 0
    for k, v in pairs(rawMe.turned) do if num(k) and k > 0 and num(v) and n < M.MAX_TURNED then freshMe.turned[k] = v; n = n + 1 end end
  end
  if type(rawMe.gone) == "table" then
    local n = 0
    for k, v in pairs(rawMe.gone) do if num(k) and num(v) and n < M.MAX_GONE then freshMe.gone[k] = v; n = n + 1 end end
  end
  freshMe.snap = cleanSnap(rawMe.snap)
  CreditwardCharDB = freshMe
  me = freshMe
  M.db, M.me = db, me
  -- what the log looked like at the last logout, for the comparison after this login
  session.prevSnap, session.prevGone, session.lostFirst, session.lostTries = nil, nil, nil, 0
  session.seen = {}
  if freshMe.snap and next(freshMe.snap.quests) ~= nil then
    session.prevSnap = freshMe.snap
    local g = {}
    for k, v in pairs(freshMe.gone) do g[k] = v end
    session.prevGone = g
    session.lostState = "wait"
  else
    session.lostState = nil
  end
end

function M.SetPaused(p)
  me.paused = p and true or nil
  session.queue = {}
  if p then
    if M.HideAll then M.HideAll() end
    say("paused on this character: quest steps are still noted, but nothing is said. /credit on to resume.")
  else
    say("on: quest steps are checked and reported again.")
  end
  M.Changed("paused")
end

-- Slash -----------------------------------------------------------------------------------------------------------------
M.HELP = {
  "/credit - open the window (quest steps that may not have counted, with what to try)",
  "/credit check - read the quest log again now   /credit status",
  "/credit last [n] - the last issues in chat   /credit ticket [n] - support ticket text (default: newest open)",
  "/credit test - show a sample issue (nothing is stored)",
  "/credit alert on|off - a line when a step did not count   /credit fixed on|off - a line when it settles",
  "/credit login on|off - compare the quest log with your last logout   /credit sound on|off (off by default)",
  "/credit back on|off - also note kill or event progress that went backwards while you play (off by default)",
  "/credit ignore <questID> - no more lines about a quest (again to undo)   /credit forget <questID>",
  "/credit clear - delete this character's issues (type it twice)   /credit off | on - pause or resume here",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function M.Slash(input)
  if not me then return end
  local cmd, arg = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd, arg = (cmd or ""):lower(), (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then M.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then M.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(M.HELP) do say(l) end
  elseif cmd == "" and M.Paused() then say("paused - /credit on to resume")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    if not (M.Toggle and M.Toggle()) then say(M.StatusLine()) end
  elseif cmd == "status" then say(M.StatusLine())
  elseif cmd == "check" then
    if inCombat() then say("after combat."); return end
    local snap = M.Scan("command")
    if snap then say("read " .. plural(snap.n, "quest") .. ". " .. M.StatusLine()) else say("the quest log could not be read right now; try again in a moment.") end
  elseif cmd == "last" then
    local n = math.max(1, math.min(20, tonumber(arg) or 5))
    if #me.issues == 0 then say("no quest step issue on this character."); return end
    for i = 1, math.min(n, #me.issues) do say(i .. ". " .. M.IssueRow(me.issues[i])) end
  elseif cmd == "ticket" or cmd == "report" then
    local i = tonumber(arg)
    local r = i and me.issues[i] or (not i and M.LatestOpen()) or nil
    if not r then say("no " .. (i and ("issue #" .. i) or "open issue") .. " to report."); return end
    local text = M.TicketText(r)
    if not (M.ShowTicket and not inCombat() and M.ShowTicket(text)) then for line in text:gmatch("[^\n]+") do say(esc(line)) end end
  elseif cmd == "test" then
    local rec = M.Sample()
    say("sample: " .. M.IssueLine(rec))
    say("  what to try: " .. M.ADVICE[rec.kind])
  elseif M.DEFAULTS[cmd] ~= nil then
    db.opts[cmd] = onOff(arg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "login" and not db.opts.login then session.lostState, session.prevSnap = nil, nil end
    M.Changed("opts")
  elseif cmd == "ignore" then
    local qid = tonumber(arg)
    if not qid or qid <= 0 or qid ~= math.floor(qid) then say("usage: /credit ignore <questID> (the ID is in /credit last and the ticket text)"); return end
    if me.ignore[qid] then
      me.ignore[qid] = nil
      say("quest " .. qid .. " is checked again.")
    else
      local n = 0
      for _ in pairs(me.ignore) do n = n + 1 end
      if n >= M.MAX_IGNORE then say("the ignore list is full (" .. M.MAX_IGNORE .. "); /credit ignore <questID> on one to remove it."); return end
      me.ignore[qid] = true
      local k = 0
      for _, r in ipairs(me.issues) do if r.qid == qid and (r.st == "open" or r.st == "note") then r.st = "ignored"; k = k + 1 end end
      say("quest " .. qid .. " ignored on this character" .. (k > 0 and (" (" .. plural(k, "issue") .. " closed)") or "") .. ".")
    end
    M.Changed("issues")
  elseif cmd == "forget" then
    local qid = tonumber(arg)
    if not qid then say("usage: /credit forget <questID>"); return end
    local n = 0
    for i = #me.issues, 1, -1 do if me.issues[i].qid == qid then table.remove(me.issues, i); n = n + 1 end end
    for i = #me.pending, 1, -1 do if me.pending[i].qid == qid then table.remove(me.pending, i) end end
    say(n > 0 and ("forgot " .. plural(n, "issue") .. " about quest " .. qid .. ".") or ("nothing recorded for quest " .. qid .. "."))
    M.Changed("issues")
  elseif cmd == "clear" then
    -- typed twice within 15 s: the first one only asks
    local n = #me.issues
    local t = M.Now()
    if not session.clearAt or t - session.clearAt > 15 then
      session.clearAt = t
      say("type /credit clear again within 15 s to delete " .. plural(n, "issue") .. " on this character.")
      return
    end
    session.clearAt = nil
    me.issues = {}
    say("deleted " .. plural(n, "issue") .. ".")
    M.Changed("issues")
  else
    for _, l in ipairs(M.HELP) do say(l) end
  end
end

-- True when another addon already registered this command (SLASH_<KEY>1..9 globals).
function M.SlashTaken(cmd)
  for key in pairs(SlashCmdList) do
    if key ~= "CREDITWARD" and type(key) == "string" then
      for i = 1, 9 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if v == nil then break end
        if type(v) == "string" and v:lower() == cmd then return true end
      end
    end
  end
  return false
end

-- Quest window hooks (post-hooks: they run after the game's own call and only take notes) ------------------------------------
function M.OnAccept()
  if not me then return end
  local qid = num(call(global("GetQuestID")))
  if not qid or qid <= 0 then return end
  local title = str(call(global("GetTitleText"))) or M.QuestTitle(qid)
  M.AddPending({ kind = "accept", qid = qid, title = title, at = M.Now() }, M.ACCEPT_GRACE)
end

-- A quest shared by a group member, or an escort started by one (QUEST_ACCEPT_CONFIRM, then the Accept button there).
function M.OnConfirmAccept()
  if not me then return end
  local c = session.confirm
  session.confirm = nil
  if not c or not c.title or M.Now() - c.t > 120 then return end
  M.AddPending({ kind = "accept", title = c.title, shared = true, at = M.Now() }, M.ACCEPT_GRACE)
end

function M.OnReward()
  if not me then return end
  local qid = num(call(global("GetQuestID")))
  if not qid or qid <= 0 then return end
  local q = session.cur and session.cur.quests[qid]
  local title = str(call(global("GetTitleText"))) or (q and q.title) or M.QuestTitle(qid)
  -- a quest never seen in the log this session (a turn-in-only quest such as Runecloth) is never judged "unsaved"
  local rep
  if session.seen[qid] then
    rep = q and q.rep
    if rep == nil then rep = M.Repeatable(qid, q and q.freq) end
  end
  M.AddPending({ kind = "turnin", qid = qid, title = title, at = M.Now(), rep = rep }, M.TURNIN_GRACE)
end

function M.OnAbandon(...)
  if not me then return end
  local t = M.Now()
  session.abandonAt = t
  local qid = num(call(api("C_QuestLog", "GetAbandonQuest")))
  if qid and qid > 0 then session.abandoned[qid] = t; M.Gone(qid, t) end
end

-- Quests this character was seen turning in (saved, capped): the only ones the "stale" check judges.
function M.Turned(qid, t)
  qid = num(qid)
  if not qid or not me then return end
  me.turned[qid] = t or M.Now()
  local n, oldest, ok = 0, nil, nil
  for k, v in pairs(me.turned) do n = n + 1; if not oldest or v < oldest then oldest, ok = v, k end end
  if n > M.MAX_TURNED and ok then me.turned[ok] = nil end
end

function M.Gone(qid, t)
  qid = num(qid)
  if not qid or not me then return end
  me.gone[qid] = t or M.Now()
  local n, oldest, ok = 0, nil, nil
  for k, v in pairs(me.gone) do n = n + 1; if not oldest or v < oldest then oldest, ok = v, k end end
  if n > M.MAX_GONE and ok then me.gone[ok] = nil end
end

function M.InstallHooks()
  if session.hooked then return end
  local hook = global("hooksecurefunc")
  if not hook then return end
  session.hooked = true
  local function safe(fn) return function(...) pcall(fn, ...) end end
  if global("AcceptQuest") then pcall(hook, "AcceptQuest", safe(M.OnAccept)) end
  if global("ConfirmAcceptQuest") then pcall(hook, "ConfirmAcceptQuest", safe(M.OnConfirmAccept)) end
  if global("GetQuestReward") then pcall(hook, "GetQuestReward", safe(M.OnReward)) end
  if api("C_QuestLog", "AbandonQuest") then pcall(hook, C_QuestLog, "AbandonQuest", safe(M.OnAbandon)) end
  if global("AbandonQuest") then pcall(hook, "AbandonQuest", safe(M.OnAbandon)) end
end

-- Events ------------------------------------------------------------------------------------------------------------------
function M.OnAccepted(a, b)
  -- 12.x passes the quest ID; classic clients pass the log index first and the quest ID second
  local qid = num(b) or num(a)
  if not qid or qid <= 0 or not me then return end
  local t = M.Now()
  session.accepted[qid] = t
  me.gone[qid] = nil
  for key in pairs(session.obs) do if key:match("^back:" .. qid .. ":") then session.obs[key] = nil end end
  M.RequestScan("accepted")
end

function M.OnTurnedIn(qid)
  qid = num(qid)
  if not qid or qid <= 0 then return end
  local t = M.Now()
  local prev = session.turned[qid]
  session.turned[qid] = t
  M.Gone(qid, t)
  M.Turned(qid, t)
  local rec = M.FindIssue("turnin", qid, nil, OPEN)
  if rec then M.Settle(rec, "fixed") end
  if prev and t - prev < 5 then return end   -- the same turn-in reported twice
  if not session.seen[qid] then return end   -- never in the log this session: no claim about its flag
  local q = session.cur and session.cur.quests[qid]
  local rep = q and q.rep
  if rep == nil then rep = M.Repeatable(qid, q and q.freq) end
  if rep == false then
    M.AddPending({ kind = "unsaved", qid = qid, title = (q and q.title) or M.QuestTitle(qid), at = t, rep = rep }, M.SAVE_GRACE)
  end
end

function M.OnRemoved(qid)
  qid = num(qid)
  if not qid or qid <= 0 then return end
  local t = M.Now()
  if session.abandonAt and t - session.abandonAt <= 3 then session.abandoned[qid] = t end
  M.Gone(qid, t)
  M.RequestScan("removed")
end

function M.OnLogin()
  session.combat = InCombatLockdown and InCombatLockdown() == true or false
  for _, r in ipairs(me.issues) do if r.st == "open" or r.st == "note" then r.logins = math.min((r.logins or 0) + 1, 9999) end end
end

-- After a loading screen: once per session, restore the pending checks' timers from their timestamps.
function M.OnEnteringWorld()
  session.pewAt = clockNow()   -- game uptime: a system clock change does not stretch the quiet
  local first = not session.loginDone
  session.loginDone = true
  if first then
    for _, p in ipairs(me.pending) do
      local due = p.at + (p.kind == "accept" and M.ACCEPT_GRACE or p.kind == "turnin" and M.TURNIN_GRACE or M.SAVE_GRACE)
      M.Schedule(p, math.max(M.QUIET + 2, due - M.Now()))   -- after the first read of the log
    end
  end
  after(M.QUIET + 1, function()
    if not me then return end
    session.dirty = false
    M.RequestScan(first and "login" or "zone")
    M.RunWaiting()
    M.Flush()
  end)
end

function M.OnPanel(event)
  local open = { MERCHANT_SHOW = "merchant", TRADE_SHOW = "trade", MAIL_SHOW = "mail", BANKFRAME_OPENED = "bank", LOOT_OPENED = "loot" }
  local close = { MERCHANT_CLOSED = "merchant", TRADE_CLOSED = "trade", MAIL_CLOSED = "mail", BANKFRAME_CLOSED = "bank", LOOT_CLOSED = "loot" }
  if open[event] then session.panels[open[event]] = true
  elseif close[event] then
    session.panels[close[event]] = nil
    session.panelClosedAt = clockNow()
  end
end

local f = CreateFrame("Frame")
M.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED", "QUEST_LOG_UPDATE", "UNIT_QUEST_LOG_CHANGED", "QUEST_WATCH_UPDATE", "QUEST_ACCEPTED", "QUEST_TURNED_IN",
  "QUEST_REMOVED", "QUEST_ACCEPT_CONFIRM", "UI_ERROR_MESSAGE", "BAG_UPDATE_DELAYED", "MERCHANT_SHOW", "MERCHANT_CLOSED",
  "TRADE_SHOW", "TRADE_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "LOOT_OPENED", "LOOT_CLOSED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function M.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Creditward" then return end
    M.Init()
    -- /creditward always; /credit is claimed at PLAYER_LOGIN, once every addon has loaded, and only if it is free
    SLASH_CREDITWARD1 = "/creditward"
    SlashCmdList.CREDITWARD = M.Slash
    M.InstallHooks()
    if M.InitUI then M.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag is kept up to date first, even while paused
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true; return end
  if event == "PLAYER_REGEN_ENABLED" then
    session.combat = false
    if session.dirty and not M.InQuiet() then session.dirty = false; M.RequestScan("combat") end
    M.RunWaiting()
    M.Flush()
    return
  end
  if event == "PLAYER_LOGIN" then
    M.longSlash = M.SlashTaken("/credit")
    if M.longSlash then SLASH_CREDITWARD2 = nil else SLASH_CREDITWARD2 = "/credit" end
    M.OnLogin()
  elseif event == "PLAYER_ENTERING_WORLD" then M.OnEnteringWorld()
  elseif event == "PLAYER_LOGOUT" then if not inCombat() then M.Scan("logout") end
  elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_WATCH_UPDATE" then
    session.logSeen = true
    if not M.InQuiet() then M.RequestScan("log") end
  elseif event == "UNIT_QUEST_LOG_CHANGED" then
    local unit = ...
    if not isSecret(unit) and unit == "player" and not M.InQuiet() then M.RequestScan("log") end
  elseif event == "QUEST_ACCEPTED" then M.OnAccepted(...)
  elseif event == "QUEST_TURNED_IN" then M.OnTurnedIn((...))
  elseif event == "QUEST_REMOVED" then M.OnRemoved((...))
  elseif event == "QUEST_ACCEPT_CONFIRM" then
    local _, title = ...
    title = str(title)
    session.confirm = title and { title = title, t = M.Now() } or nil
  elseif event == "UI_ERROR_MESSAGE" then M.OnError(...)
  elseif event == "BAG_UPDATE_DELAYED" then
    if session.cur and not M.InQuiet() then
      for _, qid in ipairs(session.cur.order) do
        local q = session.cur.quests[qid]
        local hasItem = false
        for _, o in ipairs(q.objs or {}) do if o.k == "item" then hasItem = true end end
        if hasItem then M.RequestScan("bags"); break end
      end
    end
  else
    M.OnPanel(event)
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(M.OnEvent, ...)
  if not ok and M.debug then say("error: " .. tostring(err)) end
end)
