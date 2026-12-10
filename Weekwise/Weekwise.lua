-- Weekwise: the weekly and daily chores of every character on one board.
-- In Demand and its dungeons this week, Field of Honor, the one-time writ quests (You're Hired!, Special
-- Deliveries) and a Craftsman's Writ count, raid lockouts, timed events, and a warning before the reset
-- takes an unfinished In Demand away. Reads the quest log and saved instances; never posts, never accepts
-- or turns in anything.

-- The Forever client hides some values from addons during combat ("secret" values): they cannot be
-- compared, joined or used in arithmetic. Events carrying one are skipped instead of raising errors.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local W = _G.Weekwise
W.VERSION = "0.1.8"
W.CMD = "/week"   -- the command shown in help; /weekwise when another addon already owns /week

-- Is a slash command free (not used by the game or another addon)?
function W.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.WEEKWISE then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "WEEKWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /weekwise always; the short /week only when nothing else uses it
function W.RegisterSlash()
  SLASH_WEEKWISE1 = "/weekwise"
  if W.SlashFree("/week") then SLASH_WEEKWISE2 = "/week"; W.CMD = "/week" else SLASH_WEEKWISE2 = nil; W.CMD = "/weekwise" end
end
W.WARN_BEFORE = 12 * 3600   -- warn about losing In Demand this long before the weekly reset
W.WARN_EVERY = 3 * 3600
W.DAY, W.WEEK = 86400, 7 * 86400

local db, me
local session = { titles = {}, warned = {}, logChores = {} }
W.session = session

local function stamp() return time and time() or 0 end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8fd0a0Weekwise:|r " .. msg) end
W.say = say
-- Paused on this character: no chat lines on its own; quests and lockouts are still read quietly.
function W.Paused() return me ~= nil and me.paused == true end
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function InCombat() return InCombatLockdown and InCombatLockdown() or false end

function W.Norm(s)
  if type(s) ~= "string" then return "" end
  s = s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
  return (s:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- A Craftsman's Writ quest (one-time since the December 8, 2026 hotfix, not a chore any more).
function W.IsWrit(title)
  local t = W.Norm(title)
  return t ~= "" and t:find(W.WRIT.match) ~= nil
end

local PERIOD_NAMES = { once = "one-time" }
function W.PeriodName(chore) return PERIOD_NAMES[chore.period] or chore.period or "?" end

function W.Duration(sec)
  sec = math.max(0, math.floor(sec or 0))
  local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
  if d > 0 then return string.format("%dd %dh", d, h) end
  if h > 0 then return string.format("%dh %dm", h, m) end
  return string.format("%dm", m)
end

-- Resets ---------------------------------------------------------------------------------------------------
-- Seconds until the next daily / weekly reset from the game, or nil when it does not say.
function W.SecondsUntil(period)
  if period == "weekly" then
    local f = api(C_DateAndTime, "GetSecondsUntilWeeklyReset")
    return f and f() or nil
  end
  local f = api(C_DateAndTime, "GetSecondsUntilDailyReset") or GetQuestResetTime
  return f and f() or nil
end

-- The next reset as a timestamp. Saved so alts and offline time still work; rolled forward when passed.
function W.ResetAt(period)
  local s = W.SecondsUntil(period)
  local now = stamp()
  if s and s > 0 then
    db.resets[period] = now + s
  else
    local at = db.resets[period]
    if at then
      local step = period == "weekly" and W.WEEK or W.DAY
      while at <= now do at = at + step end
      db.resets[period] = at
    end
  end
  return db.resets[period]
end

-- Chores ----------------------------------------------------------------------------------------------------
function W.Chores()
  local list = {}
  for _, c in ipairs(W.CHORES) do list[#list + 1] = c end
  for _, c in ipairs(db.learned) do list[#list + 1] = c end
  return list
end

function W.ChoreByKey(key)
  for _, c in ipairs(W.Chores()) do if c.key == key then return c end end
end

function W.Find(text)
  local t = W.Norm(text)
  if t == "" then return nil end
  for _, c in ipairs(W.Chores()) do if c.key == t or W.Norm(c.name) == t then return c end end
  for _, c in ipairs(W.Chores()) do if W.Norm(c.name):find(t, 1, true) then return c end end
end

-- Which chore a quest belongs to: learned quest IDs first, then the title pattern.
function W.ChoreForQuest(title, questID)
  for _, c in ipairs(W.Chores()) do
    if questID and c.ids and c.ids[questID] then return c end
  end
  local t = W.Norm(title)
  if t == "" then return nil end
  for _, c in ipairs(W.Chores()) do
    if c.match and t:find(c.match) then return c end
    if not c.match and W.Norm(c.name) == t then return c end
  end
end

local function rememberID(chore, questID)
  if not questID then return end
  chore.ids = chore.ids or {}
  chore.ids[questID] = true
  if not chore.learnedFrom then
    db.choreIDs[chore.key] = db.choreIDs[chore.key] or {}
    db.choreIDs[chore.key][questID] = true
  end
end

function W.Learn(title, questID, period)
  local c = W.ChoreForQuest(title, questID)
  if c then rememberID(c, questID); return c, false end
  if period ~= "daily" and period ~= "weekly" then return nil end
  if W.IsWrit(title) then return nil end
  c = { key = "q" .. (questID or W.Norm(title):gsub("%W", "")), name = title, period = period, level = 1,
    learnedFrom = true, ids = {} }
  if questID then c.ids[questID] = true end
  db.learned[#db.learned + 1] = c
  if not W.Paused() then say(string.format("Now tracking %s (%s) on every character.", title, period)) end
  return c, true
end

function W.Remove(text)
  local c = W.Find(text)
  if not c then return nil end
  for i, l in ipairs(db.learned) do
    if l == c then table.remove(db.learned, i); return c, "removed" end
  end
  db.hiddenChores[c.key] = not db.hiddenChores[c.key]
  return c, db.hiddenChores[c.key] and "hidden" or "shown"
end

-- Characters ---------------------------------------------------------------------------------------------------
local function charKey()
  local name = UnitName("player") or "?"
  -- GetNormalizedRealmName can still be empty right after a fresh login: fall back to the realm name.
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or ""
  if realm == "" and GetRealmName then realm = GetRealmName() or "" end
  realm = realm:gsub("[%s%-]", "")
  return realm ~= "" and (name .. "-" .. realm) or name, name
end
W.charKey = charKey

-- A record saved under the bare name (realm not known yet) joins the Name-Realm record.
local function mergeBare(key, name)
  if key == name or not db.chars[name] then return end
  local bare, rec = db.chars[name], db.chars[key] or {}
  for _, field in ipairs({ "done", "log", "skip" }) do
    rec[field] = rec[field] or {}
    for k, v in pairs(bare[field] or {}) do if rec[field][k] == nil then rec[field][k] = v end end
  end
  if (not rec.locks or #rec.locks == 0) and bare.locks then rec.locks = bare.locks end
  for k, v in pairs(bare) do if rec[k] == nil then rec[k] = v end end
  db.chars[key] = rec
  db.chars[name] = nil
  if db.hiddenChars[name] then db.hiddenChars[key] = true; db.hiddenChars[name] = nil end
end

local function fresh(rec)
  rec.done = rec.done or {}    -- [choreKey] = { t, resetAt }
  rec.log = rec.log or {}      -- [choreKey] = { title, id, have, need, complete, missing = {..} }
  rec.locks = rec.locks or {}  -- { { name, resetAt, progress, total, raid } }
  rec.skip = rec.skip or {}    -- [choreKey] = true
  return rec
end

-- Up to 0.1.4 the Craftsman's Writ was a daily chore under the key "writ". Its saved marks, log entry,
-- skip flag, hidden flag and learned quest IDs mean nothing now: drop them so they never show or count.
local function dropOldWrit()
  for _, rec in pairs(db.chars) do
    if type(rec) == "table" then
      for _, field in ipairs({ "done", "log", "skip" }) do
        if type(rec[field]) ~= "table" then rec[field] = nil end
      end
      fresh(rec)
      for _, field in ipairs({ "done", "log", "skip" }) do rec[field].writ = nil end
      if type(rec.writs) ~= "table" then rec.writs = nil end
    end
  end
  db.choreIDs.writ = nil
  db.hiddenChores.writ = nil
  -- A writ the game once marked daily could have been learned as its own chore: those go too.
  for i = #db.learned, 1, -1 do
    local l = db.learned[i]
    if type(l) ~= "table" or W.IsWrit(l.name) then table.remove(db.learned, i) end
  end
end

function W.Init()
  WeekwiseDB = WeekwiseDB or {}
  db = WeekwiseDB
  db.chars = db.chars or {}
  db.learned = db.learned or {}
  db.choreIDs = db.choreIDs or {}
  db.hiddenChores = db.hiddenChores or {}
  db.hiddenChars = db.hiddenChars or {}
  db.resets = db.resets or {}
  db.week = db.week or {}
  db.opts = db.opts or {}
  for k, v in pairs({ login = true, warn = true }) do if db.opts[k] == nil then db.opts[k] = v end end
  dropOldWrit()
  -- Built-in chores get back the quest IDs learned in earlier sessions.
  for _, c in ipairs(W.CHORES) do
    c.ids = c.ids or {}
    for id in pairs(db.choreIDs[c.key] or {}) do c.ids[id] = true end
  end
  db.warned = db.warned or {}
  for k, t in pairs(db.warned) do if stamp() - t > W.WEEK then db.warned[k] = nil end end
  local key, name = charKey()
  mergeBare(key, name)
  db.chars[key] = fresh(db.chars[key] or {})
  me = db.chars[key]
  local _, class = UnitClass("player")
  me.class = class or me.class
  me.level = UnitLevel("player") or me.level
  me.faction = (UnitFactionGroup and UnitFactionGroup("player")) or me.faction
  me.seen = stamp()
  -- Writs this character turned in while Weekwise 0.1.5 or later was running, and those in its log.
  me.writs = me.writs or { n = 0, since = stamp() }
  me.writs.n = tonumber(me.writs.n) or 0
  W.db, W.me, W.key = db, me, key
end
function W.Me() return me end

-- Done this period? A one-time quest stays done.
function W.IsDone(rec, chore)
  local d = rec.done[chore.key]
  if type(d) ~= "table" then return false end
  if chore.period == "once" then return true end
  return (d.resetAt or 0) > stamp()
end

-- One character's state for a chore: done, log (in the quest log), open, skip, low (level too low).
function W.State(rec, chore)
  if W.IsDone(rec, chore) then return "done" end
  if rec.skip[chore.key] then return "skip" end
  local l = rec.log[chore.key]
  if l then return "log", l end
  if (rec.level or 0) < (chore.level or 1) then return "low" end
  return "open"
end

function W.MarkDone(rec, chore, when)
  if chore.period == "once" then
    rec.done[chore.key] = { t = when or stamp(), once = true }
    rec.log[chore.key] = nil
    return
  end
  local at = W.ResetAt(chore.period) or ((when or stamp()) + (chore.period == "weekly" and W.WEEK or W.DAY))
  rec.done[chore.key] = { t = when or stamp(), resetAt = at }
  rec.log[chore.key] = nil
end

-- Quest log ------------------------------------------------------------------------------------------------------
local function freqName(freq)
  if not freq then return nil end
  local daily = (Enum and Enum.QuestFrequency and Enum.QuestFrequency.Daily) or LE_QUEST_FREQUENCY_DAILY or 1
  local weekly = (Enum and Enum.QuestFrequency and Enum.QuestFrequency.Weekly) or LE_QUEST_FREQUENCY_WEEKLY or 2
  if freq == daily then return "daily" elseif freq == weekly then return "weekly" end
end
W.FreqName = freqName

local function logEntries()
  local out = {}
  if C_QuestLog and C_QuestLog.GetInfo then
    local n = C_QuestLog.GetNumQuestLogEntries()
    for i = 1, n or 0 do
      local q = C_QuestLog.GetInfo(i)
      if q and not q.isHeader and q.title then
        local done = q.isComplete
        if done == nil and q.questID and C_QuestLog.IsComplete then done = C_QuestLog.IsComplete(q.questID) end
        out[#out + 1] = { title = q.title, id = q.questID, complete = done, freq = q.frequency }
      end
    end
  elseif GetNumQuestLogEntries and GetQuestLogTitle then
    for i = 1, GetNumQuestLogEntries() do
      local title, _, _, isHeader, _, isComplete, freq, id = GetQuestLogTitle(i)
      if title and not isHeader then out[#out + 1] = { title = title, id = id, complete = isComplete, freq = freq } end
    end
  end
  return out
end

local function objectives(id)
  local f = api(C_QuestLog, "GetQuestObjectives")
  return (f and id and f(id)) or {}
end

-- Which In Demand variant a title and its objectives describe.
function W.Variant(text)
  local t = W.Norm(text)
  for _, v in ipairs(W.VARIANTS) do
    for _, w in ipairs(v.words) do if t:find(w, 1, true) then return v end end
  end
end

function W.ScanQuests()
  local log, titles = {}, {}
  local writLog = { n = 0, ready = 0 }
  for _, q in ipairs(logEntries()) do
    if q.id then titles[q.id] = { title = q.title, period = freqName(q.freq) } end
    if W.IsWrit(q.title) then
      writLog.n = writLog.n + 1
      if q.complete then writLog.ready = writLog.ready + 1 end
    end
    local chore = W.ChoreForQuest(q.title, q.id)
    if chore then
      rememberID(chore, q.id)
      local have, need, missing, text = 0, 0, {}, { q.title }
      for _, o in ipairs(objectives(q.id)) do
        need = need + 1
        text[#text + 1] = o.text or ""
        if o.finished then have = have + 1 else missing[#missing + 1] = o.text or "?" end
      end
      log[chore.key] = { title = q.title, id = q.id, have = have, need = need, complete = q.complete and true or false, missing = missing }
      if chore.key == "indemand" then
        local v = W.Variant(table.concat(text, " "))
        local at = W.ResetAt("weekly")
        if v and at then db.week = { variant = v.key, resetAt = at, seenBy = W.key } end
      end
    end
  end
  session.titles = titles
  me.log = log
  me.writs.inLog, me.writs.ready = writLog.n, writLog.ready
  -- Daily and weekly completion flags from the game: they clear at reset.
  local flagged = api(C_QuestLog, "IsQuestFlaggedCompleted") or IsQuestFlaggedCompleted
  if flagged then
    for _, c in ipairs(W.Chores()) do
      if c.ids and next(c.ids) then
        local any = false
        for id in pairs(c.ids) do if flagged(id) then any = true end end
        if any and not W.IsDone(me, c) and not log[c.key] then
          W.MarkDone(me, c)
          me.done[c.key].byFlag = true
        elseif not any and c.period ~= "once" and W.IsDone(me, c) and me.done[c.key].byFlag then
          -- Only marks that came from the flag are taken back when the flag clears (one-time ones stay).
          me.done[c.key] = nil
        end
      end
    end
  end
end

function W.OnTurnIn(questID)
  local info = session.titles[questID]
  local title = info and info.title
  if W.IsWrit(title) then
    -- One-time quests now: counted, never learned as a chore.
    me.writs.n = me.writs.n + 1
    W.Changed("writs")
    return nil
  end
  local chore = W.ChoreForQuest(title, questID)
  if not chore and info then chore = W.Learn(title, questID, info.period) end
  if not chore then return nil end
  rememberID(chore, questID)
  W.MarkDone(me, chore)
  W.Changed("done")
  return chore
end

-- This week's In Demand variant, if any character has seen it since the last weekly reset.
function W.WeekVariant()
  local w = db.week
  if not w or not w.variant or (w.resetAt or 0) <= stamp() then return nil end
  for _, v in ipairs(W.VARIANTS) do if v.key == w.variant then return v end end
end

-- Lockouts ---------------------------------------------------------------------------------------------------------
function W.ScanLocks()
  local n = GetNumSavedInstances and GetNumSavedInstances() or 0
  local locks = {}
  for i = 1, n do
    local name, _, reset, _, locked, extended, _, isRaid, _, _, total, progress = GetSavedInstanceInfo(i)
    -- 0.1.7: an extended lockout is still a lockout (the game's own Raid Info shows "extended or locked").
    if name and (locked or extended) and (reset or 0) > 0 then
      locks[#locks + 1] = { name = name, resetAt = stamp() + reset, raid = isRaid and true or false, total = total, progress = progress }
    end
  end
  me.locks = locks
  W.Changed("locks")
end

function W.Locks(rec)
  local out = {}
  for _, l in ipairs(rec.locks or {}) do if (l.resetAt or 0) > stamp() then out[#out + 1] = l end end
  return out
end

function W.SameRaid(a, b)
  local function plain(n) return (W.Norm(n):gsub("^the ", "")) end
  return plain(a) == plain(b)
end

function W.LockFor(rec, raidName)
  -- "The Barrow Deeps" and "Barrow Deeps" are the same raid.
  for _, l in ipairs(W.Locks(rec)) do if W.SameRaid(l.name, raidName) then return l end end
end

-- Events --------------------------------------------------------------------------------------------------------------
function W.RealmTime()
  local f = api(C_DateAndTime, "GetCurrentCalendarTime")
  local t = f and f()
  if t and t.weekday and t.hour then return t end
end

-- Minutes until the event starts (0 while it runs) and minutes it still runs.
function W.EventIn(ev, cal)
  cal = cal or W.RealmTime()
  if not cal then return nil end
  if ev.every then
    local mins = cal.hour * 60 + cal.minute
    local since = mins % ev.every
    if since < (ev.length or 0) then return 0, (ev.length or 0) - since end
    return ev.every - since
  end
  local now = (cal.weekday - 1) * 1440 + cal.hour * 60 + cal.minute
  local start = (ev.weekday - 1) * 1440 + ev.hour * 60
  local since = (now - start) % (7 * 1440)
  if since < (ev.length or 0) then return 0, ev.length - since end
  return (start - now) % (7 * 1440)
end

function W.EventLine(ev)
  local wait, left = W.EventIn(ev)
  if not wait then return ev.name .. ": realm time unknown" end
  if wait == 0 then return string.format("%s: on now, %s left", ev.name, W.Duration(left * 60)) end
  return string.format("%s: in %s", ev.name, W.Duration(wait * 60))
end

-- Board -------------------------------------------------------------------------------------------------------------
function W.Characters()
  local list = {}
  for key, rec in pairs(db.chars) do
    if not db.hiddenChars[key] then list[#list + 1] = { key = key, rec = rec, name = key:match("^[^-]+") } end
  end
  table.sort(list, function(a, b)
    if (a.rec.level or 0) ~= (b.rec.level or 0) then return (a.rec.level or 0) > (b.rec.level or 0) end
    return a.key < b.key
  end)
  return list
end

function W.VisibleChores()
  local out = {}
  for _, c in ipairs(W.Chores()) do if not db.hiddenChores[c.key] then out[#out + 1] = c end end
  return out
end

-- Per chore: which characters still have it open, and which have it in the log.
function W.Open(chore)
  local open, inLog, done = {}, {}, 0
  for _, ch in ipairs(W.Characters()) do
    local st, l = W.State(ch.rec, chore)
    if st == "open" then open[#open + 1] = ch.name
    elseif st == "log" then inLog[#inLog + 1] = string.format("%s %d/%d", ch.name, l.have, l.need)
    elseif st == "done" then done = done + 1 end
  end
  return open, inLog, done
end

-- Done / total of this period's chores; one-time quests are left out (they never come back).
function W.CountFor(rec)
  local done, total = 0, 0
  for _, c in ipairs(W.VisibleChores()) do
    local st = c.period ~= "once" and W.State(rec, c)
    if st and st ~= "low" and st ~= "skip" then
      total = total + 1
      if st == "done" then done = done + 1 end
    end
  end
  return done, total
end

function W.SummaryLines()
  local lines = {}
  local wAt = W.ResetAt("weekly")
  for _, c in ipairs(W.VisibleChores()) do
    local open, inLog = W.Open(c)
    -- One-time quests are listed only while a character has them in the log: no standing reminder.
    if c.period == "once" then open = {} end
    if #open + #inLog > 0 then
      local parts = {}
      if #open > 0 then parts[#parts + 1] = "open on " .. table.concat(open, ", ") end
      if #inLog > 0 then parts[#parts + 1] = "in the log: " .. table.concat(inLog, ", ") end
      lines[#lines + 1] = string.format("%s (%s): %s", c.name, W.PeriodName(c), table.concat(parts, "; "))
    end
  end
  local v = W.WeekVariant()
  if v then lines[#lines + 1] = "In Demand this week: " .. v.name .. " (" .. table.concat(v.dungeons, ", ") .. ")" end
  local head = wAt and ("Weekly reset in " .. W.Duration(wAt - stamp()) .. ".") or "Weekly reset time unknown."
  table.insert(lines, 1, head)
  return lines
end

-- Warning before the reset takes an unfinished In Demand (and its items) away.
function W.ResetWarning(force)
  if not db.opts.warn or W.Paused() then return nil end
  local at = W.ResetAt("weekly")
  if not at then return nil end
  local left = at - stamp()
  if left <= 0 or left > W.WARN_BEFORE then return nil end
  local msgs = {}
  for _, c in ipairs(W.VisibleChores()) do
    local l = c.lost and me.log[c.key]
    if l and not l.complete then
      -- Saved, and keyed by the hour of the reset (the computed time can drift by a second).
      local key = W.charKey() .. ":" .. c.key .. ":" .. math.floor(at / 3600)
      if force or not db.warned[key] or stamp() - db.warned[key] > W.WARN_EVERY then
        db.warned[key] = stamp()
        local missing = #l.missing > 0 and (" Still to do: " .. table.concat(l.missing, ", ") .. ".") or ""
        msgs[#msgs + 1] = string.format("%s leaves your log at the weekly reset in %s, with its items.%s", c.name, W.Duration(left), missing)
      end
    end
  end
  for _, m in ipairs(msgs) do say(m) end
  return #msgs > 0 and msgs or nil
end

function W.LoginLine()
  if not db.opts.login or W.Paused() then return end
  local lines = W.SummaryLines()
  if #lines <= 1 and not W.WeekVariant() then return end
  for _, l in ipairs(lines) do say(l) end
end

-- Changes and flushing ---------------------------------------------------------------------------------------------
local listeners = {}
function W.OnChange(fn) listeners[#listeners + 1] = fn end
function W.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

session.dirty = {}
function W.MarkDirty(what)
  session.dirty[what] = true
  if InCombat() or session.flushPending then return end
  session.flushPending = true
  local function run() session.flushPending = false; W.Flush() end
  if C_Timer and C_Timer.After then C_Timer.After(1, run) else run() end
end

function W.Flush()
  if InCombat() then return end
  local d = session.dirty
  session.dirty = {}
  if d.quests then W.ScanQuests(); W.Changed("quests") end
end

-- Slash ---------------------------------------------------------------------------------------------------------------
local function HELP() return {   -- built on use, so it names the command that works
  W.CMD .. " - open the board",
  W.CMD .. " status - what is still open on every character",
  W.CMD .. " this - this week's In Demand dungeons, raids and events",
  W.CMD .. " skip <chore> - skip a chore on this character (again to undo)",
  W.CMD .. " remove <chore> - stop tracking a learned chore, or hide a built-in one",
  W.CMD .. " hide <character> - hide a character from the board (again to show)",
  W.CMD .. " login | warn - toggle the login summary and the reset warning",
  W.CMD .. " off | on - pause or resume Weekwise's messages on this character (it keeps reading quietly)",
} end

function W.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    me.paused = true
    local w = _G.WeekwiseFrame
    if w and w:IsShown() then w:Hide() end
    say("paused on this character. " .. W.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    me.paused = nil; say("resumed.")
  elseif cmd == "" or cmd == "show" then
    if cmd == "" and W.Paused() then say("paused – " .. W.CMD .. " on to resume") end
    if W.Toggle then W.Toggle() else W.Slash("status") end
  elseif cmd == "status" then
    for _, l in ipairs(W.SummaryLines()) do say(l) end
  elseif cmd == "this" then
    local v = W.WeekVariant()
    say(v and ("In Demand: " .. v.name .. ". Dungeons: " .. table.concat(v.dungeons, ", ") .. ".") or
      "In Demand this week: not seen yet. Pick it up from Pix Xizzix in Booty Bay.")
    if v and v.keys then say("  " .. v.keys) end
    for _, r in ipairs(W.RAIDS) do
      local l = W.LockFor(me, r.name)
      say(string.format("  %s: %s", r.name, l and ("saved, %d/%d, resets in %s"):format(l.progress or 0, l.total or 0, W.Duration(l.resetAt - stamp())) or "free"))
    end
    for _, ev in ipairs(W.EVENTS) do say("  " .. W.EventLine(ev)) end
  elseif cmd == "skip" then
    local c = W.Find(rest)
    if not c and W.Norm(rest):find("writ", 1, true) then say(W.WRIT.note) return end
    if not c then say("Which chore? e.g. " .. W.CMD .. " skip honor") return end
    me.skip[c.key] = not me.skip[c.key] or nil
    say(string.format("%s %s on this character.", c.name, me.skip[c.key] and "skipped" or "tracked again"))
    W.Changed("skip")
  elseif cmd == "remove" then
    local c, what = W.Remove(rest)
    if not c and W.Norm(rest):find("writ", 1, true) then say(W.WRIT.note) return end
    if not c then say("Which chore? " .. W.CMD .. " status lists them.") return end
    say(c.name .. " " .. what .. ".")
    W.Changed("chores")
  elseif cmd == "hide" then
    local t = W.Norm(rest)
    local hit, matches = nil, {}
    for key in pairs(db.chars) do
      if W.Norm(key) == t then hit = key end
      if W.Norm(key:match("^[^-]+")) == t then matches[#matches + 1] = key end
    end
    if not hit and #matches == 1 then hit = matches[1] end
    if not hit and #matches > 1 then
      table.sort(matches)
      say("More than one character is called " .. rest .. ": " .. table.concat(matches, ", ") .. ". Use " .. W.CMD .. " hide Name-Realm.")
      return
    end
    if not hit then say("No character called " .. rest .. ".") return end
    db.hiddenChars[hit] = not db.hiddenChars[hit] or nil
    say(hit .. (db.hiddenChars[hit] and " hidden." or " shown."))
    W.Changed("chars")
  elseif cmd == "login" or cmd == "warn" then
    db.opts[cmd] = not db.opts[cmd]
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  else
    for _, l in ipairs(HELP()) do say(l) end
  end
end

-- Events ----------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
W.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN",
  "UPDATE_INSTANCE_INFO", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "ZONE_CHANGED_NEW_AREA" }) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Weekwise" then
      W.Init()
      W.RegisterSlash()
      SlashCmdList.WEEKWISE = W.Slash
    end
  elseif not me then
    return
  elseif event == "PLAYER_LOGIN" then
    W.ResetAt("weekly"); W.ResetAt("daily")
    if RequestRaidInfo then RequestRaidInfo() end
    W.MarkDirty("quests")
    if C_Timer and C_Timer.After then
      C_Timer.After(8, function() W.LoginLine(); W.ResetWarning() end)
    end
  elseif event == "QUEST_LOG_UPDATE" then
    W.MarkDirty("quests")
  elseif event == "QUEST_TURNED_IN" then
    W.OnTurnIn(...)
    W.MarkDirty("quests")
  elseif event == "UPDATE_INSTANCE_INFO" then
    W.ScanLocks()
  elseif event == "PLAYER_LEVEL_UP" then
    me.level = ... or me.level
  elseif event == "PLAYER_REGEN_ENABLED" then
    if next(session.dirty) then W.Flush() end
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    -- 0.1.7: not at login or /reload: the login timer warns after a quiet moment, with a fresh quest scan.
    local initial, reloading = ...
    if event == "PLAYER_ENTERING_WORLD" and (initial or reloading) then return end
    W.ResetWarning()
  end
end)
