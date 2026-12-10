-- Queuewise: can I leave the battlemaster room?
-- On WoW: Forever you queue for a battleground at a battlemaster, and most players then stand next to him until it
-- pops, because nobody knows how long it will take. You do not have to stay: the queue keeps running while you travel,
-- and after the match you come back to where you accepted the invite.
-- * Queuewise records every queue you make (battleground, level bracket, faction, alone or as a group, hour of day) and
--   when it popped, or that you left it first. Waits you gave up on still count ("it took longer than 9 min").
-- * When you queue, a small card says how long that queue usually takes and how long you most likely have before it
--   pops ("at least 8 min in 4 out of 5 past queues"), so you can go and do something.
-- * Invites that run out while you are away are counted, and an optional reminder sound plays before one expires.
-- * Optional: guildmates with Queuewise share pop times (battleground, bracket, wait), so you see what pops right now.
-- Read-only: battleground queue status out of combat logic, no protected calls, no clicking for you, no chat posts.
Queuewise = {}
local Q = Queuewise
Q.VERSION = "0.1.1"
Q.PREFIX = "Queuewise"
Q.MAX_KEYS = 40          -- battleground/bracket/faction combinations kept
Q.MAX_REC = 150          -- queue records kept per combination (newest)
Q.MAX_WAIT = 4 * 3600    -- longer waits are not believed
Q.MIN_POPS = 3           -- pops needed before anything is predicted
Q.FILTER_MIN = 5         -- pops needed before a narrower filter (hour, recency, group) is used
Q.BAND = 2               -- hours either side of now that count as "around this hour"
Q.RECENT_DAYS = 21
Q.LIVE_TTL = 3 * 3600    -- a remembered queue older than this is dropped at login
Q.GONE_GRACE = 8         -- a queue must be missing this long (loading screens) before it counts as left
Q.REQUEUE_SLACK = 10     -- the client's wait this much shorter than ours: the queue was left and made again
Q.GUILD_TTL = 3600       -- guild pop reports shown for an hour
Q.MAX_GUILD = 30
Q.SHARE_GAP = 20         -- seconds between two accepted reports from one sender
Q.MAX_MSG = 200
Q.MAX_MAP = 40
Q.MAX_PENDING = 10       -- reports waiting for the guild roster
Q.PENDING_TTL = 60
Q.ROSTER_GAP = 30        -- seconds between two guild roster requests
Q.MAX_SLOTS = 5
Q.BRACKETS = { ["10-19"] = true, ["20-29"] = true, ["30-39"] = true, ["40-49"] = true, ["50-59"] = true, ["60"] = true }
Q.FACTIONS = { Alliance = true, Horde = true }
Q.OUTCOMES = { entered = true, expired = true, declined = true, left = true, requeued = true, unknown = true }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
Q.isSecret, Q.str, Q.num = isSecret, str, num
local function anySecret(...)
  for i = 1, select("#", ...) do if isSecret((select(i, ...))) then return true end end
  return false
end

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
Q.call = call

local db, me
Q.live = {}             -- [map] = the queue being watched
Q.guildPops = {}        -- reports from guildmates, newest last
Q.guild = { names = {}, known = false, scannedAt = nil, askedAt = nil }
local pending = {}      -- guild reports from senders not yet seen in the roster
local session = { combat = false, notes = {}, lastFrom = {}, loaded = false, pendingCard = nil }
Q.session = session

-- /qw is only claimed when no other addon uses it; texts then name /queuewise, so a command never runs another addon.
Q.CMD = "/qw"
function Q.CmdText(s)
  if Q.CMD == "/qw" or type(s) ~= "string" then return s end
  return (s:gsub("/qw%f[%A]", Q.CMD))
end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff7fb8ffQueuewise:|r " .. Q.CmdText(msg)) end end
Q.say = say
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
Q.plural = plural
function Q.Now() return num(call(time)) or 0 end
function Q.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() == true or false
end
Q.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end

-- Notes for chat wait until a fight is over.
function Q.Note(msg)
  if Q.Paused() or not db or not db.opts.notes then return false end
  if inCombat() then session.notes[#session.notes + 1] = msg; return false end
  say(msg)
  return true
end
function Q.FlushNotes()
  if inCombat() then return 0 end
  local list = session.notes
  session.notes = {}
  for _, m in ipairs(list) do say(m) end
  return #list
end

-- Text ------------------------------------------------------------------------------------------------------------------
-- 45 -> "under 1 min", 600 -> "10 min", 4500 -> "1 h 15 min".
function Q.Mins(sec)
  sec = num(sec)
  if not sec then return "?" end
  if sec < 60 then return "under 1 min" end
  local m = math.floor(sec / 60 + 0.5)
  if m < 60 then return m .. " min" end
  return string.format("%d h %02d min", math.floor(m / 60), m % 60)
end
-- 75 -> "1:15", 3725 -> "1:02:05"
function Q.Clock(sec)
  sec = math.max(0, math.floor(num(sec) or 0))
  local h, m, s = math.floor(sec / 3600), math.floor(sec / 60) % 60, sec % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end
-- Whole minutes for ranges: "12-20 min".
local function minsOnly(sec) return math.max(0, math.floor((num(sec) or 0) / 60 + 0.5)) end
function Q.Range(lo, hi)
  local a, b = minsOnly(lo), minsOnly(hi)
  if a == b then return Q.Mins(lo) end
  return a .. "-" .. b .. " min"
end

-- Brackets, factions, keys -------------------------------------------------------------------------------------------------
-- Forever keeps the 10-level battleground brackets (10-19 ... 50-59) and a level-60 bracket. The level cap is 60 even
-- where GetMaxPlayerLevel says otherwise.
function Q.Bracket(level)
  level = num(level)
  if not level or level < 10 then return nil end
  if level >= 60 then return "60" end
  local lo = math.floor(level / 10) * 10
  return lo .. "-" .. (lo + 9)
end
function Q.MyBracket() return Q.Bracket(call(UnitLevel, "player")) end
function Q.MyFaction()
  local f = str(call(UnitFactionGroup, "player"))
  if f and Q.FACTIONS[f] then return f end
  return nil
end
function Q.Key(map, bracket, faction) return map .. "|" .. (bracket or "?") .. "|" .. (faction or "?") end
function Q.SplitKey(key)
  local map, bracket, faction = tostring(key or ""):match("^(.+)|([^|]+)|([^|]+)$")
  return map, bracket, faction
end

-- The local hour of an epoch time.
function Q.HourOf(epoch)
  epoch = num(epoch)
  if not epoch then return nil end
  local t = call(date, "*t", epoch)
  return type(t) == "table" and num(t.hour) or nil
end
function Q.HourDist(a, b)
  local d = math.abs(a - b) % 24
  return math.min(d, 24 - d)
end

-- Battleground names come from the client; they are shown in our own frames, so no escape codes and a sane length.
function Q.CleanMap(s)
  s = str(s)
  if not s then return nil end
  if s:find("|", 1, true) or s:find("[%c]") then return nil end
  s = s:match("^%s*(.-)%s*$")
  if s == "" or #s > Q.MAX_MAP then return nil end
  return s
end

-- Survival estimate (Kaplan-Meier) -------------------------------------------------------------------------------------------
-- Pops are events; queues you left before the pop are censored ("it took longer than this").
-- Returns steps { t = seconds, s = share of queues still waiting after t } in time order.
function Q.Survival(recs)
  local list = {}
  for _, r in ipairs(recs or {}) do
    local w = num(r.w)
    if w and w >= 0 then list[#list + 1] = { w = w, ev = r.o == "pop" } end
  end
  -- at one time, pops come before the queues left at that time (standard convention)
  table.sort(list, function(a, b) if a.w ~= b.w then return a.w < b.w end return a.ev and not b.ev end)
  local steps, atRisk, s, i = {}, #list, 1, 1
  while i <= #list do
    local t, d, c = list[i].w, 0, 0
    while i <= #list and list[i].w == t do
      if list[i].ev then d = d + 1 else c = c + 1 end
      i = i + 1
    end
    if d > 0 and atRisk > 0 then
      s = s * (1 - d / atRisk)
      steps[#steps + 1] = { t = t, s = s }
    end
    atRisk = atRisk - d - c
  end
  return steps
end

-- Share still waiting at time t.
function Q.SurvAt(steps, t)
  local s = 1
  for _, st in ipairs(steps) do
    if st.t <= t then s = st.s else break end
  end
  return s
end

-- First time after w0 at which the share still waiting (counted among queues still waiting at w0) is p or less.
-- nil when the data never gets that far.
function Q.Quantile(steps, p, w0)
  w0 = w0 or 0
  local base = Q.SurvAt(steps, w0)
  if base <= 0 then return nil end
  for _, st in ipairs(steps) do
    if st.t > w0 and st.s / base <= p + 1e-9 then return st.t end
  end
  return nil
end

local function countPops(recs)
  local n = 0
  for _, r in ipairs(recs) do if r.o == "pop" then n = n + 1 end end
  return n
end
local function filter(recs, fn)
  local out = {}
  for _, r in ipairs(recs) do if fn(r) then out[#out + 1] = r end end
  return out
end

-- Picks the records that fit this queue best: recent ones, around this hour, alone/group like now, each filter only
-- when it still leaves enough pops. Returns the records and a short label of what was used.
function Q.Pick(recs, ctx)
  ctx = ctx or {}
  local used, labels = recs or {}, {}
  local now = num(ctx.now)
  if now then
    local recent = filter(used, function(r) return (now - (num(r.s) or 0)) <= Q.RECENT_DAYS * 86400 end)
    if countPops(recent) >= Q.FILTER_MIN then used = recent end
  end
  local hour = num(ctx.hour)
  if hour then
    local near = filter(used, function(r) local h = num(r.h); return h ~= nil and Q.HourDist(h, hour) <= Q.BAND end)
    if countPops(near) >= Q.FILTER_MIN then used = near; labels[#labels + 1] = "around this hour" end
  end
  if ctx.group ~= nil then
    local same = filter(used, function(r) return (r.g == true) == (ctx.group == true) end)
    if countPops(same) >= Q.FILTER_MIN then used = same; labels[#labels + 1] = ctx.group and "as a group" or "alone" end
  end
  return used, (#labels > 0 and table.concat(labels, ", ") or "all your queues")
end

-- The estimate for one queue. w0 = seconds already waited (0 for a queue not made yet).
function Q.Estimate(recs, ctx)
  ctx = ctx or {}
  local used, label = Q.Pick(recs, ctx)
  local pops = countPops(used)
  local est = { n = #used, pops = pops, left = #used - pops, label = label }
  if pops < Q.MIN_POPS then est.few = true; return est end
  local steps = Q.Survival(used)
  local w0 = math.max(0, num(ctx.w0) or 0)
  est.median = Q.Quantile(steps, 0.5, 0)
  est.lo = Q.Quantile(steps, 0.75, 0)
  est.hi = Q.Quantile(steps, 0.25, 0)
  local last = steps[#steps] and steps[#steps].t or 0
  if w0 > 0 and w0 >= last then est.beyond = true; est.longest = last; return est end
  -- conditioned on the time already waited, only the pops after it say anything: too few is no estimate
  if w0 > 0 then
    local later = 0
    for _, r in ipairs(used) do if r.o == "pop" and (num(r.w) or -1) > w0 then later = later + 1 end end
    if later < Q.MIN_POPS then est.thin = true; est.later = later; return est end
  end
  local q50, q80 = Q.Quantile(steps, 0.5, w0), Q.Quantile(steps, 0.8, w0)
  est.remain = q50 and (q50 - w0) or nil
  est.safe = q80 and math.max(0, q80 - w0) or nil
  -- share of the past queues (still waiting now) that popped within the next ctx.within seconds
  if num(ctx.within) then
    local base = Q.SurvAt(steps, w0)
    est.within = base > 0 and (1 - Q.SurvAt(steps, w0 + ctx.within) / base) or nil
    -- past the longest wait ever watched (a queue left, not a pop) the curve is flat only for lack of data:
    -- the share is then a lower bound, and with nothing popping in the data at all it is no estimate
    local maxW = 0
    for _, r in ipairs(used) do local w = num(r.w); if w and w > maxW then maxW = w end end
    if est.within and w0 + ctx.within > maxW and Q.SurvAt(steps, maxW) > 0 then
      if est.within > 0 then est.withinMin = true else est.within = nil end
    end
  end
  return est
end

-- How far off the game's own estimate has been: median of actual / estimated over pops that had an estimate.
function Q.EstimateRatio(recs)
  local r = {}
  for _, x in ipairs(recs or {}) do
    local w, e = num(x.w), num(x.e)
    if x.o == "pop" and w and e and e > 0 then r[#r + 1] = w / e end
  end
  if #r < Q.MIN_POPS then return nil end
  table.sort(r)
  local m = #r % 2 == 1 and r[(#r + 1) / 2] or (r[#r / 2] + r[#r / 2 + 1]) / 2
  return m, #r
end

-- Saved records ---------------------------------------------------------------------------------------------------------
function Q.Records(key) return (db and db.hist[key]) or {} end

local function keyCount()
  local n = 0
  for _ in pairs(db.hist) do n = n + 1 end
  return n
end
local function newestOf(list)
  local t = 0
  for _, r in ipairs(list) do if (num(r.s) or 0) > t then t = r.s end end
  return t
end

function Q.AddRecord(key, rec)
  if not db then return false end
  local list = db.hist[key]
  if not list then
    if keyCount() >= Q.MAX_KEYS then
      -- the combination used least recently makes room
      local oldK, oldT
      for k, l in pairs(db.hist) do
        local t = newestOf(l)
        if not oldT or t < oldT then oldK, oldT = k, t end
      end
      if oldK then db.hist[oldK] = nil; db.stats[oldK] = nil end
    end
    list = {}
    db.hist[key] = list
  end
  list[#list + 1] = rec
  while #list > Q.MAX_REC do table.remove(list, 1) end
  Q.Changed("data")
  return true
end

function Q.Bump(key, outcome)
  if not db or not Q.OUTCOMES[outcome] then return end
  local st = db.stats[key]
  if not st then st = {}; db.stats[key] = st end
  st[outcome] = (st[outcome] or 0) + 1
  if outcome == "expired" then st.lastMissed = Q.Now() end
  Q.Changed("data")
end

-- Watching the queues ---------------------------------------------------------------------------------------------------
local function waitedSec(i)
  local ms = num(call(GetBattlefieldTimeWaited, i))
  if not ms or ms < 0 then return nil end
  local s = ms / 1000
  if s > Q.MAX_WAIT then return nil end
  return s
end
local function estimateSec(i)
  local ms = num(call(GetBattlefieldEstimatedWaitTime, i))
  if not ms or ms <= 0 then return nil end
  local s = ms / 1000
  if s > Q.MAX_WAIT then return nil end
  return s
end
-- Seconds the invite stays open. Classic clients answer in seconds; a value too large for that is read as milliseconds.
local function expirySec(i)
  local v = num(call(GetBattlefieldPortExpiration, i))
  if not v or v <= 0 then return nil end
  if v > 600 then v = v / 1000 end
  if v <= 0 or v > 600 then return nil end
  return v
end
local function inGroup() return IsInGroup and call(IsInGroup) == true or false end
local function inPvp()
  local _, kind = call(IsInInstance)
  return not isSecret(kind) and kind == "pvp"
end

local function persist()
  if not me then return end
  local out = {}
  for map, lq in pairs(Q.live) do
    out[map] = { start = lq.start, phase = lq.phase, popAt = lq.popAt, exp0 = lq.exp0, est = lq.est, g = lq.g,
      bracket = lq.bracket, faction = lq.faction, recorded = lq.recorded, pvpAtPop = lq.pvpAtPop }
  end
  me.live = out
end
Q.Persist = persist

-- group: the client's own "queued as a group" answer (12.x), nil when it gave none (then: are we in a group now).
function Q.NewLive(map, start, phase, group)
  local bracket, faction = Q.MyBracket(), Q.MyFaction()
  if type(group) ~= "boolean" then group = inGroup() end
  local lq = { map = map, start = start, phase = phase or "queued", bracket = bracket or "?", faction = faction or "?",
    g = group, seen = true, recorded = false }
  lq.key = Q.Key(map, lq.bracket, lq.faction)
  return lq
end

-- A queue that ended before its pop: a censored wait ("took longer than this").
local function recordLeft(lq, at)
  local w = at - (lq.start or at)
  if w >= 0 and w <= Q.MAX_WAIT then
    Q.AddRecord(lq.key, { s = lq.start, w = w, o = "left", g = lq.g or nil, h = Q.HourOf(lq.start) })
  end
  Q.Bump(lq.key, "left")
end

-- One battleground slot as the client reports it now.
function Q.OnSlot(map, status, i, group)
  local now = Q.Now()
  local lq = Q.live[map]
  if status == "queued" then
    local w = waitedSec(i)
    if lq and lq.phase == "queued" and lq.seen and w and (now - (lq.start or now)) - w > Q.REQUEUE_SLACK then
      -- the client's wait restarted: the old queue was left and the same battleground queued again
      recordLeft(lq, lq.goneAt or (now - w))
      Q.live[map] = nil
      lq = nil
    end
    if not lq then
      lq = Q.NewLive(map, now - (w or 0), "queued", group)
      lq.est = estimateSec(i)
      Q.live[map] = lq
      persist()
      -- a queue already running at login or after /reload is watched, but no card pops up for it
      if (w or 0) < 15 and session.loaded then Q.OnNewQueue(lq) end
    elseif lq.phase == "confirm" then
      -- the invite went away but the queue is still running (a group member declined): a new wait starts
      Q.CloseInvite(lq, "requeued")
      lq.phase, lq.popAt, lq.exp0, lq.recorded, lq.pvpAtPop = "queued", nil, nil, false, nil
      lq.start = now - (w or 0)
      persist()
    end
    if not lq.seen and w then lq.start = now - w end   -- after /reload the client's own count is the truth
    lq.seen, lq.goneAt = true, nil
    if not lq.est then lq.est = estimateSec(i) end
  elseif status == "confirm" then
    if not lq then
      -- an invite we did not see start (login, reload with nothing remembered): its wait is unknown, not recorded
      lq = Q.NewLive(map, now, "confirm", group)
      lq.recorded, lq.popAt, lq.exp0, lq.pvpAtPop = true, now, expirySec(i), inPvp()
      Q.live[map] = lq
      persist()
      Q.StartReminders(lq)
    elseif lq.phase == "queued" then
      lq.phase, lq.popAt, lq.exp0, lq.pvpAtPop = "confirm", now, expirySec(i), inPvp()
      Q.RecordPop(lq, now, false)
      persist()
      Q.StartReminders(lq)
    elseif not lq.seen then
      -- an invite remembered over /reload (or a pause): its reminders start again for the time it has left
      Q.StartReminders(lq)
    end
    lq.seen, lq.goneAt = true, nil
  elseif status == "active" then
    if lq then
      if lq.phase == "queued" and not lq.recorded then
        -- we never saw the invite (it was accepted between two updates): entering proves it popped, at about now
        Q.RecordPop(lq, now, true)
      end
      Q.Bump(lq.key, "entered")
      Q.live[map] = nil
      persist()
      Q.Changed("live")
    end
  end
end

-- The wait of a queue that popped, saved once.
function Q.RecordPop(lq, at, approx)
  if lq.recorded then return false end
  lq.recorded = true
  local w = at - (lq.start or at)
  if w < 0 or w > Q.MAX_WAIT then return false end
  -- the estimate shown for this pop is computed before the pop itself is added
  lq.popEstimate = Q.Estimate(Q.Records(lq.key), { w0 = 0, hour = Q.HourOf(lq.start), group = lq.g, now = at })
  Q.AddRecord(lq.key, { s = lq.start, w = w, o = "pop", g = lq.g or nil, e = lq.est, h = Q.HourOf(lq.start), a = approx or nil })
  lq.popWait = w
  Q.Share(lq, w)
  Q.Changed("live")
  return true
end

-- An invite that ended without entering the battleground.
function Q.CloseInvite(lq, why)
  if why == "requeued" then Q.Bump(lq.key, "requeued"); return "requeued" end
  local outcome = "unknown"
  local open = (lq.goneAt or Q.Now()) - (lq.popAt or Q.Now())
  if lq.exp0 then
    outcome = (open >= lq.exp0 - 3) and "expired" or "declined"
  end
  Q.Bump(lq.key, outcome)
  if outcome == "expired" then
    Q.Note(string.format("you missed the %s invite: it ran out after %s.", lq.map, Q.Clock(lq.exp0)))
  end
  return outcome
end

-- A watched queue the client no longer lists.
function Q.OnGone(map)
  local lq = Q.live[map]
  if not lq then return end
  local now = Q.Now()
  if not lq.seen then
    -- remembered from an earlier session but gone at login: when it ended is unknown, so nothing is recorded
    Q.live[map] = nil
    persist()
    return
  end
  if not lq.goneAt then
    lq.goneAt = now
    after(Q.GONE_GRACE + 0.5, function() Q.Scan() end)
    return
  end
  if now - lq.goneAt < Q.GONE_GRACE then return end
  if lq.phase == "queued" then
    recordLeft(lq, lq.goneAt)
  else
    -- the invite went away while we are now inside a battleground: it was accepted (the "active" update was missed).
    -- Not when we were already in a battleground at the pop: that invite ran out or was declined there.
    if inPvp() and not lq.pvpAtPop then Q.Bump(lq.key, "entered") else Q.CloseInvite(lq, "gone") end
  end
  Q.live[map] = nil
  persist()
  Q.Changed("live")
end

function Q.Scan()
  if not db or Q.Paused() then return 0 end
  local maxId = num(call(GetMaxBattlefieldID)) or 3
  maxId = math.max(1, math.min(Q.MAX_SLOTS, math.floor(maxId)))
  local seen, unreadable = {}, false
  for i = 1, maxId do
    -- 12.x order: status, mapName, teamSize, registeredMatch, suspendedQueue, queueType, gameType, role, asGroup, ...
    local okk, status, rawMap, _, _, _, qtype, _, _, asGroup = pcall(GetBattlefieldStatus, i)
    if okk and not anySecret(status, rawMap) then
      status = str(status)
      local map = Q.CleanMap(rawMap)
      if map and (status == "queued" or status == "confirm" or status == "active") and not seen[map] then
        seen[map] = true
        -- asGroup only where the 12.x shape is recognised (6th value the queue type string); classic differs there
        local group
        if not anySecret(qtype, asGroup) and type(qtype) == "string" and type(asGroup) == "boolean" then group = asGroup end
        Q.OnSlot(map, status, i, group)
      end
    else
      unreadable = true
    end
  end
  -- a slot we could not read may still hold a watched queue: nothing counts as gone on such a read
  local gone = {}
  if not unreadable then
    for map in pairs(Q.live) do if not seen[map] then gone[#gone + 1] = map end end
  end
  for _, map in ipairs(gone) do Q.OnGone(map) end
  local n = 0
  for _ in pairs(Q.live) do n = n + 1 end
  Q.Changed("tick")
  return n
end

-- A new queue: the card (or one chat line), never in combat.
function Q.OnNewQueue(lq)
  if Q.Paused() then return end
  Q.Changed("live")
  if inCombat() then session.pendingCard = lq.map; return end
  if db.opts.auto and Q.ShowCard then
    Q.ShowCard(lq)
  else
    Q.Note(Q.QueueLine(lq))
  end
end

function Q.AfterCombat()
  Q.FlushNotes()
  local map = session.pendingCard
  session.pendingCard = nil
  local lq = map and Q.live[map]
  if lq and lq.phase == "queued" and not Q.Paused() then
    if db.opts.auto and Q.ShowCard then Q.ShowCard(lq) else Q.Note(Q.QueueLine(lq)) end
  end
end

-- Invite reminders: a sound before the invite runs out, only while it is still open.
function Q.ReminderTimes(exp0)
  if exp0 then
    local out = {}
    for _, left in ipairs({ 45, 15 }) do if exp0 - left >= 5 then out[#out + 1] = exp0 - left end end
    return out
  end
  return { 40, 70 }
end
-- Times count from the pop; after a /reload only the ones still ahead are set. A new start replaces older timers.
function Q.StartReminders(lq)
  local popAt = lq.popAt
  local token = {}
  lq.remindToken = token
  local since = math.max(0, Q.Now() - (popAt or Q.Now()))
  for _, d in ipairs(Q.ReminderTimes(lq.exp0)) do
    if d - since > 0 then after(d - since, function() Q.Remind(lq.map, popAt, token) end) end
  end
end
function Q.Remind(map, popAt, token)
  local lq = Q.live[map]
  if not lq or lq.phase ~= "confirm" or lq.popAt ~= popAt or Q.Paused() or not db.opts.nag then return false end
  -- the invite already went away (declined, ran out, loading screen): no sound during the grace before it is closed
  if lq.goneAt or (token and lq.remindToken ~= token) then return false end
  if PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960, "Master") end
  if FlashClientIcon then pcall(FlashClientIcon) end
  return true
end

-- Estimates as text ---------------------------------------------------------------------------------------------------------
function Q.EstimateFor(lq, within)
  local now = Q.Now()
  return Q.Estimate(Q.Records(lq.key), { w0 = math.max(0, now - (lq.start or now)), hour = Q.HourOf(lq.start or now),
    group = lq.g, now = now, within = within })
end

-- "usually pops after 12-20 min (median 15 min, 9 pops, around this hour)"
function Q.UsualText(est)
  if est.few then
    return string.format("not enough history yet (%s of %d needed).", plural(est.pops, "pop"), Q.MIN_POPS)
  end
  local parts = {}
  if est.lo and est.hi then
    parts[#parts + 1] = "usually pops after " .. Q.Range(est.lo, est.hi)
  elseif est.median then
    parts[#parts + 1] = "half of your queues popped within " .. Q.Mins(est.median)
  else
    parts[#parts + 1] = "most of your queues here were left before the pop"
  end
  local extra = {}
  if est.median then extra[#extra + 1] = "median " .. Q.Mins(est.median) end
  extra[#extra + 1] = plural(est.pops, "pop")
  if est.left > 0 then extra[#extra + 1] = est.left .. " left early" end
  extra[#extra + 1] = est.label
  return parts[1] .. " (" .. table.concat(extra, ", ") .. ")."
end

-- "You most likely have at least 8 min" for a queue already waiting.
function Q.SafeText(est)
  if est.few then return nil end
  if est.beyond then
    return "this wait is already longer than any pop you have seen here (" .. Q.Mins(est.longest) .. "): no estimate."
  end
  if est.thin then
    return "only " .. plural(est.later, "past pop") .. " came after a wait this long: too few for an estimate."
  end
  if est.safe == nil then return "most of your past queues were still waiting at this point: no estimate." end
  if est.safe < 60 then return "it could pop any moment now." end
  local s = "you most likely have at least " .. Q.Mins(est.safe)
  if est.remain then s = s .. " (half popped within " .. Q.Mins(est.remain) .. " from here)" end
  return s .. "."
end

function Q.QueueLine(lq)
  local est = Q.EstimateFor(lq)
  local line = "queued for " .. lq.map .. ": " .. Q.UsualText(est)
  local safe = Q.SafeText(est)
  if safe then line = line .. " " .. safe:gsub("^%l", string.upper) end
  return line
end

-- Guild reports for this battleground/bracket in the last hour, newest first.
function Q.GuildFor(map, bracket)
  local now, out = Q.Now(), {}
  for i = #Q.guildPops, 1, -1 do
    local p = Q.guildPops[i]
    if now - p.at <= Q.GUILD_TTL and p.map == map and p.bracket == bracket then out[#out + 1] = p end
  end
  return out
end
function Q.GuildText(map, bracket)
  local list = Q.GuildFor(map, bracket)
  if #list == 0 then return nil end
  local parts = {}
  for i = 1, math.min(3, #list) do
    local p = list[i]
    parts[#parts + 1] = Q.Mins(p.w) .. " wait, " .. Q.Mins(Q.Now() - p.at) .. " ago"
  end
  return "Guild: " .. plural(#list, "pop") .. " in the last hour (" .. table.concat(parts, "; ") .. ")."
end

-- Guild sharing -------------------------------------------------------------------------------------------------------------
local function chatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local okk, locked = pcall(f)
  return okk and locked == true
end
function Q.SendAddon(msg, kind)
  local f = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or SendAddonMessage
  if type(f) ~= "function" then return false end
  -- 12.x returns Enum.SendAddonMessageResult (0 = success); older clients a boolean or nothing
  local okk, r = pcall(f, Q.PREFIX, msg, kind)
  return okk and (r == nil or r == true or r == 0)
end

function Q.Share(lq, w)
  if not db or not db.opts.share or Q.Paused() or inCombat() then return false end
  if not (IsInGuild and call(IsInGuild) == true) then return false end
  if not Q.BRACKETS[lq.bracket] or not Q.FACTIONS[lq.faction] then return false end
  if chatLocked() then return false end
  local msg = table.concat({ "P1", lq.bracket, lq.faction, tostring(math.floor(w + 0.5)), lq.map }, "|")
  if #msg > Q.MAX_MSG then return false end
  local sent = Q.SendAddon(msg, "GUILD")
  session.lastShare = sent and msg or nil
  return sent
end

function Q.NormName(name)
  name = str(name)
  if not name then return nil end
  if Ambiguate then
    local okk, short = pcall(Ambiguate, name, "none")
    if okk and str(short) then name = short end
  end
  if #name > 60 then return nil end
  return name
end

function Q.ScanGuild()
  local total = num(call(GetNumGuildMembers))
  if not total then return 0 end
  local names, n = {}, 0
  for i = 1, math.min(total, 1000) do
    local name = Q.NormName(call(GetGuildRosterInfo, i))
    if name then names[name] = true; n = n + 1 end
  end
  if n > 0 then
    Q.guild.names, Q.guild.known, Q.guild.scannedAt = names, true, Q.Now()
  end
  return n
end

local function askRoster()
  local now = Q.Now()
  if Q.guild.askedAt and now - Q.guild.askedAt < Q.ROSTER_GAP then return end
  Q.guild.askedAt = now
  local f = (C_GuildInfo and C_GuildInfo.GuildRoster) or GuildRoster
  call(f)
end

-- "P1|50-59|Horde|540|Warsong Gulch" -> report table, or nil when anything is off.
function Q.ParseReport(msg)
  msg = str(msg)
  if not msg or #msg > Q.MAX_MSG then return nil end
  local bracket, faction, w, map = msg:match("^P1|([^|]+)|([^|]+)|(%d+)|(.+)$")
  if not bracket or not Q.BRACKETS[bracket] or not Q.FACTIONS[faction] then return nil end
  w = tonumber(w)
  if not w or w < 0 or w > Q.MAX_WAIT then return nil end
  map = Q.CleanMap(map)
  if not map then return nil end
  return { bracket = bracket, faction = faction, w = w, map = map }
end

local function accept(rep, sender)
  local now = Q.Now()
  local last = session.lastFrom[sender]
  if last and now - last < Q.SHARE_GAP then return false end
  session.lastFrom[sender] = now
  rep.at = now
  Q.guildPops[#Q.guildPops + 1] = rep
  -- prune old and extra reports
  local keep = {}
  for _, p in ipairs(Q.guildPops) do if now - p.at <= Q.GUILD_TTL then keep[#keep + 1] = p end end
  while #keep > Q.MAX_GUILD do table.remove(keep, 1) end
  Q.guildPops = keep
  Q.Changed("guild")
  return true
end

-- Incoming reports are untrusted: our prefix, guild channel only, bounded parse, same faction, sender in the roster.
function Q.OnAddonMessage(prefix, msg, channel, sender)
  if anySecret(prefix, msg, channel, sender) then return false end
  if prefix ~= Q.PREFIX or channel ~= "GUILD" then return false end
  if not db or not db.opts.share or Q.Paused() then return false end
  local rep = Q.ParseReport(msg)
  if not rep or rep.faction ~= Q.MyFaction() then return false end
  local name = Q.NormName(sender)
  local mine = Q.NormName(call(UnitName, "player"))
  if not name or name == mine then return false end
  if Q.guild.known and Q.guild.names[name] then return accept(rep, name) end
  -- the roster is not loaded yet, or this member joined after it was read: check again when it arrives
  if #pending >= Q.MAX_PENDING then table.remove(pending, 1) end
  pending[#pending + 1] = { rep = rep, name = name, at = Q.Now() }
  askRoster()
  return nil
end

function Q.OnRoster()
  if #pending == 0 and Q.guild.known and Q.guild.scannedAt and Q.Now() - Q.guild.scannedAt < 300 then return 0 end
  Q.ScanGuild()
  local now, n = Q.Now(), 0
  local list = pending
  pending = {}
  for _, p in ipairs(list) do
    if now - p.at <= Q.PENDING_TTL and Q.guild.names[p.name] and accept(p.rep, p.name) then n = n + 1 end
  end
  return n
end
function Q.PendingCount() return #pending end

-- Deserter (spell 26013), read from your own buffs out of combat; nil when not there or not readable.
function Q.DeserterLeft()
  if inCombat() then return nil end
  local aura = C_UnitAuras and call(C_UnitAuras.GetPlayerAuraBySpellID, 26013)
  if type(aura) ~= "table" then return nil end
  local exp, now = num(aura.expirationTime), num(call(GetTime))
  if not exp or not now or exp <= now then return nil end
  return exp - now
end

-- Summaries ---------------------------------------------------------------------------------------------------------------
-- Keys sorted: this bracket and faction first, then by number of records.
function Q.SortedKeys()
  local mine = (Q.MyBracket() or "?") .. "|" .. (Q.MyFaction() or "?")
  local keys = {}
  for k in pairs(db and db.hist or {}) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b)
    local _, ba, fa = Q.SplitKey(a)
    local _, bb, fb = Q.SplitKey(b)
    local ma, mb = (ba .. "|" .. fa) == mine, (bb .. "|" .. fb) == mine
    if ma ~= mb then return ma end
    local na, nb = #db.hist[a], #db.hist[b]
    if na ~= nb then return na > nb end
    return a < b
  end)
  return keys
end

-- Best and worst 3-hour blocks of the day (needs 3 pops in a block).
function Q.HourBlocks(recs)
  local blocks = {}
  for b = 0, 7 do
    local sub = filter(recs, function(r) local h = num(r.h); return h ~= nil and math.floor(h / 3) == b end)
    if countPops(sub) >= Q.MIN_POPS then
      local m = Q.Quantile(Q.Survival(sub), 0.5, 0)
      if m then blocks[#blocks + 1] = { from = b * 3, to = b * 3 + 3, median = m, pops = countPops(sub) } end
    end
  end
  table.sort(blocks, function(a, b) return a.median < b.median end)
  return blocks
end

function Q.KeyLine(key)
  local map, bracket, faction = Q.SplitKey(key)
  local recs = Q.Records(key)
  local est = Q.Estimate(recs, {})
  local st = db.stats[key] or {}
  local parts = { string.format("%s %s (%s): %s", map or "?", bracket or "?", faction or "?", plural(#recs, "queue")) }
  if est.few then
    parts[#parts + 1] = "not enough pops yet"
  else
    if est.median then parts[#parts + 1] = "median " .. Q.Mins(est.median) end
    if est.lo and est.hi then parts[#parts + 1] = "usually " .. Q.Range(est.lo, est.hi) end
  end
  if (st.expired or 0) > 0 then parts[#parts + 1] = plural(st.expired, "missed invite") end
  if (st.left or 0) > 0 then parts[#parts + 1] = st.left .. " left early" end
  local ratio = Q.EstimateRatio(recs)
  if ratio and (ratio > 1.5 or ratio < 0.67) then
    parts[#parts + 1] = string.format("the game's estimate was %s", ratio > 1 and string.format("%.1fx too short", ratio)
      or string.format("%.1fx too long", 1 / ratio))
  end
  return table.concat(parts, ", ")
end

function Q.BlocksLine(key)
  local blocks = Q.HourBlocks(Q.Records(key))
  if #blocks < 2 then return nil end
  local best, worst = blocks[1], blocks[#blocks]
  return string.format("fastest %02d-%02d h (median %s), slowest %02d-%02d h (median %s)", best.from, best.to,
    Q.Mins(best.median), worst.from, worst.to, Q.Mins(worst.median))
end

-- Lines for /qw status and the window's "Now" section.
function Q.LiveLines()
  local out, maps = {}, {}
  for map in pairs(Q.live) do maps[#maps + 1] = map end
  table.sort(maps)
  local now = Q.Now()
  for _, map in ipairs(maps) do
    local lq = Q.live[map]
    if lq.phase == "confirm" then
      local left = lq.exp0 and (lq.exp0 - (now - (lq.popAt or now))) or nil
      out[#out + 1] = string.format("%s: |cff40ff40invite open|r%s.", map, left and left > 0 and (" (" .. Q.Clock(left) .. " left)") or "")
      if lq.popWait then out[#out + 1] = "   popped after " .. Q.Mins(lq.popWait) .. "." end
    else
      local est = Q.EstimateFor(lq)
      out[#out + 1] = string.format("%s (%s%s): waiting %s.", map, lq.bracket, lq.g and ", group" or "", Q.Clock(now - lq.start))
      out[#out + 1] = "   " .. Q.UsualText(est)
      local safe = Q.SafeText(est)
      if safe then out[#out + 1] = "   " .. safe:gsub("^%l", string.upper) end
      if lq.est then out[#out + 1] = "   The game's own estimate: " .. Q.Mins(lq.est) .. "." end
      local g = Q.GuildText(map, lq.bracket)
      if g then out[#out + 1] = "   " .. g end
    end
  end
  return out
end

function Q.PlanLines(minutes)
  local within = minutes * 60
  local out = {}
  local maps = {}
  for map in pairs(Q.live) do maps[#maps + 1] = map end
  table.sort(maps)
  for _, map in ipairs(maps) do
    local lq = Q.live[map]
    if lq.phase ~= "queued" then
      out[#out + 1] = map .. ": the invite is open now."
    else
      local est = Q.EstimateFor(lq, within)
      if est.few or est.beyond or est.thin or est.within == nil then
        out[#out + 1] = map .. ": no estimate yet."
      else
        out[#out + 1] = string.format("%s: %s%d%% of your past queues that had waited this long popped within the next %s.",
          map, est.withinMin and "at least " or "", math.floor(est.within * 100 + 0.5), Q.Mins(within))
      end
    end
  end
  if #out > 0 then return out end
  -- nothing queued: what a new queue would do, for this bracket and faction
  local b, f = Q.MyBracket(), Q.MyFaction()
  for _, key in ipairs(Q.SortedKeys()) do
    local map, kb, kf = Q.SplitKey(key)
    if kb == b and kf == f then
      local est = Q.Estimate(Q.Records(key), { w0 = 0, hour = Q.HourOf(Q.Now()), group = inGroup(), now = Q.Now(), within = within })
      if est.few or est.within == nil then
        out[#out + 1] = map .. ": not enough history yet."
      else
        out[#out + 1] = string.format("%s: %s%d%% of your queues popped within %s (%s).", map,
          est.withinMin and "at least " or "", math.floor(est.within * 100 + 0.5), Q.Mins(within), est.label)
      end
    end
  end
  if #out == 0 then out[1] = "no queue history for your bracket yet: queue once and Queuewise starts learning." end
  return out
end

-- Settings, saved data ----------------------------------------------------------------------------------------------------
local listeners = {}
function Q.OnChange(fn) listeners[#listeners + 1] = fn end
function Q.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

Q.DEFAULTS = { auto = true, nag = true, share = false, notes = true }   -- guild sharing is opt-in

local function cleanRecord(r)
  if type(r) ~= "table" then return nil end
  local s, w = num(r.s), num(r.w)
  if not s or not w or w < 0 or w > Q.MAX_WAIT or s < 0 then return nil end
  if r.o ~= "pop" and r.o ~= "left" then return nil end
  local h = num(r.h)
  if h and (h < 0 or h > 23 or h ~= math.floor(h)) then h = nil end
  local e = num(r.e)
  if e and (e <= 0 or e > Q.MAX_WAIT) then e = nil end
  return { s = s, w = w, o = r.o, g = r.g == true or nil, e = e, h = h, a = r.a == true or nil }
end

local function validKey(k)
  if type(k) ~= "string" or #k > Q.MAX_MAP + 20 then return false end
  local map, bracket, faction = Q.SplitKey(k)
  return map ~= nil and Q.CleanMap(map) == map and (Q.BRACKETS[bracket] or bracket == "?") and (Q.FACTIONS[faction] or faction == "?")
end

function Q.Sanitize(raw)
  local out = { opts = {}, hist = {}, stats = {} }
  raw = type(raw) == "table" and raw or {}
  local opts = type(raw.opts) == "table" and raw.opts or {}
  for k, v in pairs(Q.DEFAULTS) do
    if type(opts[k]) == "boolean" then out.opts[k] = opts[k] else out.opts[k] = v end
  end
  local keys = {}
  if type(raw.hist) == "table" then
    for k, list in pairs(raw.hist) do
      if validKey(k) and type(list) == "table" then
        local clean = {}
        for _, r in ipairs(list) do local c = cleanRecord(r); if c then clean[#clean + 1] = c end end
        table.sort(clean, function(a, b) return a.s < b.s end)
        while #clean > Q.MAX_REC do table.remove(clean, 1) end
        if #clean > 0 then keys[#keys + 1] = { k = k, list = clean, t = clean[#clean].s } end
      end
    end
  end
  table.sort(keys, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.k < b.k end)
  for i = 1, math.min(#keys, Q.MAX_KEYS) do out.hist[keys[i].k] = keys[i].list end
  if type(raw.stats) == "table" then
    local list = {}
    for k, st in pairs(raw.stats) do
      if validKey(k) and type(st) == "table" then
        local c = {}
        for o in pairs(Q.OUTCOMES) do
          local v = num(st[o])
          if v and v >= 1 and v <= 1e6 then c[o] = math.floor(v) end
        end
        local lm = num(st.lastMissed)
        if lm and lm > 0 then c.lastMissed = lm end
        if next(c) then list[#list + 1] = { k = k, c = c, h = out.hist[k] ~= nil } end
      end
    end
    -- capped like the history: combinations with history first
    table.sort(list, function(a, b) if a.h ~= b.h then return a.h end return a.k < b.k end)
    for i = 1, math.min(#list, Q.MAX_KEYS) do out.stats[list[i].k] = list[i].c end
  end
  return out
end

function Q.SanitizeChar(raw, now)
  local out = {}
  raw = type(raw) == "table" and raw or {}
  if raw.paused == true then out.paused = true end
  out.live = {}
  if type(raw.live) == "table" then
    local n = 0
    for map, lq in pairs(raw.live) do
      local start = type(lq) == "table" and num(lq.start)
      if Q.CleanMap(map) == map and start and now - start >= 0 and now - start <= Q.LIVE_TTL and n < Q.MAX_SLOTS then
        local bracket = (Q.BRACKETS[lq.bracket] and lq.bracket) or "?"
        local faction = (Q.FACTIONS[lq.faction] and lq.faction) or "?"
        local exp0, est = num(lq.exp0), num(lq.est)
        out.live[map] = { start = start, phase = (lq.phase == "confirm") and "confirm" or "queued", popAt = num(lq.popAt),
          exp0 = exp0 and exp0 > 0 and exp0 <= 600 and exp0 or nil, est = est and est > 0 and est <= Q.MAX_WAIT and est or nil,
          g = lq.g == true, bracket = bracket, faction = faction, recorded = lq.recorded == true, pvpAtPop = lq.pvpAtPop == true or nil }
        n = n + 1
      end
    end
  end
  return out
end

function Q.Init()
  QueuewiseDB = Q.Sanitize(QueuewiseDB)
  db = QueuewiseDB
  QueuewiseCharDB = Q.SanitizeChar(QueuewiseCharDB, Q.Now())
  me = QueuewiseCharDB
  Q.db, Q.me = db, me
  Q.live = {}
  for map, lq in pairs(me.live) do
    lq.map, lq.key, lq.seen = map, Q.Key(map, lq.bracket, lq.faction), false
    Q.live[map] = lq
  end
end

function Q.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if Q.HideAll then Q.HideAll() end
    session.notes, session.pendingCard = {}, nil
    say("paused on this character: no queue tracking, cards, sounds or guild reports. /qw on to resume.")
  else
    say("on: battleground queues are watched again.")
    for _, lq in pairs(Q.live) do lq.seen = false end   -- whatever happened while paused is not recorded
    Q.Scan()
  end
  Q.Changed("paused")
end

function Q.ClearHistory()
  db.hist, db.stats = {}, {}
  Q.Changed("data")
end

-- Sample card for /qw test: invented data, nothing stored.
function Q.Sample()
  local now = Q.Now()
  local recs = {}
  local waits = { 420, 540, 600, 660, 780, 840, 900, 1020, 1200, 1500 }
  for i, w in ipairs(waits) do recs[#recs + 1] = { s = now - i * 86400, w = w, o = "pop", h = Q.HourOf(now) } end
  recs[#recs + 1] = { s = now - 3 * 86400, w = 700, o = "left", h = Q.HourOf(now) }
  local lq = { map = "Warsong Gulch", bracket = Q.MyBracket() or "60", faction = Q.MyFaction() or "Horde", start = now - 150,
    phase = "queued", sample = true, g = false }
  lq.key = Q.Key(lq.map, lq.bracket, lq.faction)
  lq.sampleRecs = recs
  return lq
end
-- The records behind a queue (the sample brings its own).
function Q.RecsFor(lq) return lq.sampleRecs or Q.Records(lq.key) end

-- Slash ------------------------------------------------------------------------------------------------------------------
Q.HELP = {
  "/qw - open the window: your queues now, how long they usually take, history per battleground",
  "/qw status - the same for your current queues in chat   /qw plan <minutes> - chance it pops within that time",
  "/qw history - every battleground you queued for   /qw missed - invites that ran out",
  "/qw auto on|off - the card when you queue (off: one chat line)   /qw nag on|off - reminder sound before an invite runs out",
  "/qw share on|off - share pop times with guildmates who use Queuewise (battleground, bracket, wait only)",
  "/qw notes on|off - chat notes (missed invites)   /qw test - a sample card (nothing is stored)",
  "/qw clear - forget all queue history   /qw off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function Q.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then Q.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then Q.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(Q.HELP) do say(l) end
  elseif Q.Paused() then say("paused - /qw on to resume")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    Q.Scan()
    if Q.Toggle then Q.Toggle() else for _, l in ipairs(Q.LiveLines()) do say(l) end end
  elseif cmd == "status" then
    Q.Scan()
    local lines = Q.LiveLines()
    if #lines == 0 then say("not queued for a battleground.") end
    for _, l in ipairs(lines) do say(l) end
    local d = Q.DeserterLeft()
    if d then say("Deserter: " .. Q.Mins(d) .. " left, you cannot queue until then.") end
  elseif cmd == "plan" then
    local m = tonumber(arg)
    if not m or m < 1 or m > 240 then say("usage: /qw plan <minutes>, e.g. /qw plan 20"); return end
    Q.Scan()
    for _, l in ipairs(Q.PlanLines(math.floor(m))) do say(l) end
  elseif cmd == "history" then
    local keys = Q.SortedKeys()
    if #keys == 0 then say("no queue history yet.") end
    for _, k in ipairs(keys) do
      say(Q.KeyLine(k))
      local b = Q.BlocksLine(k)
      if b then say("   " .. b) end
    end
  elseif cmd == "missed" then
    local any = false
    for _, k in ipairs(Q.SortedKeys()) do
      local st = db.stats[k]
      if st and (st.expired or 0) > 0 then
        any = true
        local map, bracket = Q.SplitKey(k)
        say(string.format("%s %s: %s, the last %s ago.", map, bracket, plural(st.expired, "invite") .. " ran out",
          Q.Mins(Q.Now() - (st.lastMissed or Q.Now()))))
      end
    end
    if not any then say("no missed invites recorded.") end
  elseif cmd == "clear" then
    if arg == "confirm" or arg == "yes" then
      if session.clearAsked and Q.Now() - session.clearAsked <= 60 then
        Q.ClearHistory(); session.clearAsked = nil
        say("queue history forgotten.")
      else say("type /qw clear first.") end
    else
      session.clearAsked = Q.Now()
      say("this forgets every recorded queue on every character. Type /qw clear confirm within a minute to do it.")
    end
  elseif cmd == "test" then
    if inCombat() then say("after combat."); return end
    local s = Q.Sample()
    if not (Q.ShowCard and Q.ShowCard(s)) then say("sample: " .. Q.UsualText(Q.Estimate(s.sampleRecs, {}))) end
  elseif Q.DEFAULTS[cmd] ~= nil then
    db.opts[cmd] = onOff(arg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "share" and not db.opts.share then Q.guildPops = {}; pending = {} end
    if cmd == "auto" and not db.opts.auto and Q.HideCard then Q.HideCard() end
    Q.Changed("opts")
  else
    for _, l in ipairs(Q.HELP) do say(l) end
  end
end

-- True when another addon already registered this command (SLASH_<KEY>1..9 globals).
function Q.SlashTaken(cmd)
  for key in pairs(SlashCmdList) do
    if key ~= "QUEUEWISE" and type(key) == "string" then
      for i = 1, 9 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if v == nil then break end
        if type(v) == "string" and v:lower() == cmd then return true end
      end
    end
  end
  return false
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
Q.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "UPDATE_BATTLEFIELD_STATUS",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "CHAT_MSG_ADDON", "GUILD_ROSTER_UPDATE" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function Q.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Queuewise" then return end
    Q.Init()
    SLASH_QUEUEWISE1 = "/queuewise"
    -- the short alias only if no other addon owns it
    if not Q.SlashTaken("/qw") then SLASH_QUEUEWISE2 = "/qw"; Q.CMD = "/qw" else SLASH_QUEUEWISE2 = nil; Q.CMD = "/queuewise" end
    SlashCmdList.QUEUEWISE = Q.Slash
    local reg = C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix or RegisterAddonMessagePrefix
    call(reg, Q.PREFIX)
    if Q.InitUI then Q.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = inCombat()
    -- quiet: the first read only notes queues already running (no card for them)
    after(2, function() Q.Scan(); session.loaded = true end)
    return
  end
  -- the combat flag is kept up to date even while paused, or it would stay "in combat" after resuming
  if event == "PLAYER_REGEN_DISABLED" then
    session.combat = true
    if Q.HideForCombat then Q.HideForCombat() end
    return
  elseif event == "PLAYER_REGEN_ENABLED" then
    session.combat = false
    if Q.Paused() then return end
    Q.AfterCombat()
    if Q.ShowAfterCombat then Q.ShowAfterCombat() end
    return
  end
  if Q.Paused() then return end
  if event == "UPDATE_BATTLEFIELD_STATUS" or event == "PLAYER_ENTERING_WORLD" then
    Q.Scan()
  elseif event == "CHAT_MSG_ADDON" then
    Q.OnAddonMessage(...)
  elseif event == "GUILD_ROSTER_UPDATE" then
    Q.OnRoster()
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(Q.OnEvent, ...)
  if not ok and Q.debug then say("error: " .. tostring(err)) end
end)
