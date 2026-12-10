-- Phasebook: turns the raid's "ability, roughly when" wipe notes into working timers.
-- During a boss encounter (ENCOUNTER_START to ENCOUNTER_END) you mark a mechanic with a key binding or a button.
-- Across pulls Phasebook learns, per boss and per label, when it first comes and how often it repeats (median,
-- spread, number of pulls), and from the next pull it runs plain timer bars from the encounter start.
-- Everything is measured by you: no boss timings are shipped, and nothing reads the combat log, unit health,
-- casts or auras. Timelines can be shared with the group (leader or assistant, hidden addon messages, accepted by
-- each receiver with a click) or copied as a text string.
local P = {}
_G.Phasebook = P
P.VERSION = "0.1.3"
P.PREFIX = "PHASEBOOK"

-- Caps and rules
P.MAX_BOSSES = 60
P.MAX_PULLS = 30       -- pulls kept per boss (newest)
P.MAX_MARKS = 400      -- marks per pull
P.MAX_LABELS = 8       -- labels (mark slots) per boss
P.MAX_NOTE = 2000      -- bytes
P.MAX_LABEL = 24       -- bytes per label
P.MAX_NAME = 60        -- bytes per boss name
P.MIN_PULL = 10        -- a pull shorter than this is a false start
P.MIN_PULLS = 3        -- pulls needed before a number is shown (with 3 the median outvotes one bad pull)
P.DEDUP = 2            -- the same label pressed again within this many seconds is one mark
P.MAX_LEN = 1800       -- marks after 30 minutes are not taken
P.MAX_OUTSIDE = 600    -- a pull left behind (released and ran out, hearthed) longer than this closes at the next check
P.MAX_INTERVAL = 600
P.GRACE = 2            -- a timer stays on "now" this long after it is due
P.SOUND_AT = 5
P.DEFAULT_BUTTONS = 4
-- Sharing
P.MAX_EXPORT = 2000    -- longest text string accepted (import) or made (export)
P.CHUNK = 230          -- payload bytes per addon message
P.MAX_CHUNKS = 9       -- 9 * 230 > MAX_EXPORT
P.BURST = 8            -- addon messages sent at once, then one per GAP seconds
P.GAP = 1
P.MAX_QUEUE = 40
P.ASSEMBLY_TTL = 30
P.OFFER_TTL = 600
P.MAX_OFFERS = 5
P.FLOOD_N, P.FLOOD_WINDOW = 30, 30
P.NOTICE_GAP = 30     -- at most one "shared timings" chat line per sender in this many seconds

-- Safe reads -------------------------------------------------------------------------------------------------------------
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v)
  if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end
end
local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
local function global(name) local g = rawget(_G, name); if type(g) == "function" then return g end end
-- Modern namespace first, the classic global as a fallback.
local function api(ns, name)
  local t = rawget(_G, ns)
  if type(t) == "table" and not isSecret(t) and type(t[name]) == "function" then return t[name] end
  return global(name)
end
P.isSecret, P.str, P.num, P.call, P.api = isSecret, str, num, call, api

local db
local session = {
  combat = false, queue = {}, pumping = false, allow = 0, lastSendAt = -1000, sendFails = 0, sendTotal = 0,
  incoming = {}, heard = {}, noticed = {}, lastPrune = -1000, offers = {}, lastIdle = -1000, resetAsk = nil, counter = 0, sounded = {},
}
P.session = session

local function now() return num(call(global("GetTime"))) or 0 end
local function wall() return num(call(global("time"))) or 0 end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc8a0ffPhasebook:|r " .. msg) end
P.say = say

function P.Paused() return type(PhasebookCharDB) == "table" and PhasebookCharDB.paused == true end
function P.InCombat()
  if session.combat then return true end
  return call(global("InCombatLockdown")) == true
end

local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
P.plural = plural

local function round1(x) return math.floor(x * 10 + 0.5) / 10 end
P.round1 = round1

-- "45s", "1:05", "12:30"
function P.Dur(s)
  s = math.max(0, math.floor((num(s) or 0) + 0.5))
  if s < 60 then return s .. "s" end
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

-- Cuts a string to at most n bytes without splitting a UTF-8 character.
function P.Cut(s, n)
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local c = s:byte(i + 1)
    if not c or c < 128 or c >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end

-- A label or boss name: no control characters or the separators used by the text string, trimmed, capped.
function P.Clean(s, max)
  s = str(s)
  if not s then return nil end
  s = s:gsub("[%c]", " "):gsub("[;,|:%^~]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  s = P.Cut(s, max or P.MAX_LABEL):gsub(" $", "")
  if s == "" then return nil end
  return s
end

-- A free-text note: newlines kept, other control characters dropped.
function P.CleanNote(s)
  if type(s) ~= "string" or isSecret(s) then return "" end
  s = s:gsub("\r\n", "\n"):gsub("[%c\127]", function(c) if c == "\n" then return "\n" end return "" end)
  return P.Cut(s, P.MAX_NOTE)
end

function P.DefaultLabel(k) return "Mark " .. k end

-- Names --------------------------------------------------------------------------------------------------------------------
-- "Name-Realm" with the realm added for players of your own realm, so names from events and units compare.
-- The realm is normalized the way the game does it for chat senders: no spaces and no hyphens ("Azjol-Nerub" and
-- "Aerie Peak" become "AzjolNerub" and "AeriePeak"; apostrophes stay).
function P.Norm(name, realm)
  name = str(name)
  if not name then return nil end
  if name:find("-", 1, true) then
    local n, r = name:match("^([^%-]+)%-(.+)$")
    if not n then return nil end
    name, realm = n, r
  end
  realm = str(realm) or str(call(global("GetNormalizedRealmName"))) or str(call(global("GetRealmName")))
  realm = realm and realm:gsub("[%s%-]", "") or nil
  if not realm or realm == "" then return name end
  return name .. "-" .. realm
end
function P.Same(a, b) return type(a) == "string" and type(b) == "string" and a:lower() == b:lower() end
function P.Short(full) return (str(full) or "?"):match("^([^%-]+)") or "?" end
function P.Me() return P.Norm(call(global("UnitName"), "player")) end

-- Statistics ------------------------------------------------------------------------------------------------------------------
-- Exact median of a list of numbers (NaN and infinities are not taken).
function P.Median(list)
  local t = {}
  for _, v in ipairs(list or {}) do if num(v) then t[#t + 1] = v end end
  local n = #t
  if n == 0 then return nil end
  table.sort(t)
  if n % 2 == 1 then return t[(n + 1) / 2] end
  return (t[n / 2] + t[n / 2 + 1]) / 2
end

-- { med, min, max, n } of a list; nil for an empty list.
function P.Stat(list)
  local med = P.Median(list)
  if not med then return nil end
  local lo, hi, n = math.huge, -math.huge, 0
  for _, v in ipairs(list) do
    if num(v) then
      n = n + 1
      if v < lo then lo = v end
      if v > hi then hi = v end
    end
  end
  return { med = med, min = lo, max = hi, n = n }
end

-- The spread as one number: how far the furthest pull was from the median.
function P.Spread(st)
  if not st then return 0 end
  return math.max(st.med - st.min, st.max - st.med, 0)
end

-- Bosses ------------------------------------------------------------------------------------------------------------------------
local function validId(id)
  id = num(id)
  if id and id >= 1 and id <= 99999999 and id == math.floor(id) then return id end
end
P.ValidId = validId

local function newBoss(id, name)
  local labels = {}
  for k = 1, P.MAX_LABELS do labels[k] = P.DefaultLabel(k) end
  return { id = id, name = P.Clean(name, P.MAX_NAME) or ("Encounter " .. id), labels = labels, pulls = {}, nextN = 1,
    note = "", seen = wall() }
end

function P.CountBosses()
  local n = 0
  for _ in pairs(db.bosses) do n = n + 1 end
  return n
end

-- The boss record; created when `create` is set (the oldest boss goes when the cap is reached).
function P.Boss(id, name, create)
  id = validId(id)
  if not id or not db then return nil end
  local b = db.bosses[id]
  if b then
    local clean = P.Clean(name, P.MAX_NAME)
    if clean then b.name = clean end
    return b
  end
  if not create then return nil end
  if P.CountBosses() >= P.MAX_BOSSES then
    local oldest, oldestAt
    for bid, x in pairs(db.bosses) do
      if not (db.live and db.live.id == bid) and (not oldestAt or (x.seen or 0) < oldestAt) then oldest, oldestAt = bid, x.seen or 0 end
    end
    if oldest then db.bosses[oldest] = nil end
  end
  b = newBoss(id, name)
  db.bosses[id] = b
  return b
end

-- Bosses, most recently pulled first.
function P.BossList()
  local out = {}
  for _, b in pairs(db.bosses) do out[#out + 1] = b end
  table.sort(out, function(a, b2)
    if (a.seen or 0) ~= (b2.seen or 0) then return (a.seen or 0) > (b2.seen or 0) end
    return a.id < b2.id
  end)
  return out
end

function P.SlotOf(boss, label)
  for k, l in ipairs(boss.labels) do if l == label then return k end end
end

-- Learning ------------------------------------------------------------------------------------------------------------------------
-- Per label: the first mark of each pull, and the gaps between marks of the same label inside a pull.
-- Returns map[label] = { label, pulls, f = stat or nil, i = stat or nil, fPulls, iPulls, samples }.
function P.Learn(boss)
  local acc = {}
  for _, pull in ipairs(boss and boss.pulls or {}) do
    local marks = {}
    for _, m in ipairs(pull.marks or {}) do marks[#marks + 1] = m end
    table.sort(marks, function(a, b) return a.s < b.s end)
    local last, gapped = {}, {}
    for _, m in ipairs(marks) do
      local a = acc[m.l]
      if not a then a = { firsts = {}, ints = {}, iPulls = 0 }; acc[m.l] = a end
      if last[m.l] == nil then
        a.firsts[#a.firsts + 1] = m.s
      else
        a.ints[#a.ints + 1] = m.s - last[m.l]
        if not gapped[m.l] then gapped[m.l] = true; a.iPulls = a.iPulls + 1 end
      end
      last[m.l] = m.s
    end
  end
  local out = {}
  for label, a in pairs(acc) do
    local e = { label = label, pulls = #a.firsts, fPulls = #a.firsts, iPulls = a.iPulls, samples = #a.ints }
    if #a.firsts >= P.MIN_PULLS then e.f = P.Stat(a.firsts) end
    if a.iPulls >= P.MIN_PULLS then
      e.i = P.Stat(a.ints)
      e.i.n = a.iPulls
    end
    out[label] = e
  end
  return out
end

-- The timeline used for timers: your own numbers once a label has enough pulls, else an accepted shared one.
-- A list of { label, f, i, fsrc, isrc, slot } in mark-slot order, then the rest by name.
function P.Timeline(boss)
  if not boss then return {} end
  local own = P.Learn(boss)
  local ref = boss.ref and boss.ref.labels or {}
  local seen, out = {}, {}
  local function add(label)
    if seen[label] then return end
    seen[label] = true
    local o, r = own[label], ref[label]
    local e = { label = label, slot = P.SlotOf(boss, label) }
    if o and o.f then e.f, e.fsrc = o.f, "own" elseif r and r.f then e.f, e.fsrc = r.f, "shared" end
    if o and o.i then e.i, e.isrc = o.i, "own" elseif r and r.i then e.i, e.isrc = r.i, "shared" end
    if e.f or e.i then out[#out + 1] = e end
  end
  for _, l in ipairs(boss.labels) do add(l) end
  local restL = {}
  for l in pairs(own) do if not seen[l] then restL[#restL + 1] = l end end
  for l in pairs(ref) do if not seen[l] then restL[#restL + 1] = l end end
  table.sort(restL)
  for _, l in ipairs(restL) do add(l) end
  return out
end

-- Rows for the window: every label with marks or shared data, enough data or not.
function P.LearnedRows(boss)
  local rows = {}
  if not boss then return rows end
  local own = P.Learn(boss)
  local tl = {}
  for _, e in ipairs(P.Timeline(boss)) do tl[e.label] = e end
  local seen, labels = {}, {}
  for _, l in ipairs(boss.labels) do if (own[l] or tl[l]) and not seen[l] then seen[l] = true; labels[#labels + 1] = l end end
  local extra = {}
  for l in pairs(own) do if not seen[l] then seen[l] = true; extra[#extra + 1] = l end end
  for l in pairs(tl) do if not seen[l] then seen[l] = true; extra[#extra + 1] = l end end
  table.sort(extra)
  for _, l in ipairs(extra) do labels[#labels + 1] = l end
  for _, l in ipairs(labels) do rows[#rows + 1] = { label = l, own = own[l], tl = tl[l] } end
  return rows
end

local function statText(st, src, from)
  local s = string.format("%s-%s, %s", P.Dur(st.min), P.Dur(st.max), plural(st.n, "pull"))
  if src == "shared" then s = s .. ", shared by " .. (from or "?") end
  return s
end

-- "Fire: first ~0:45 (0:40-0:52, 5 pulls), then every ~30s (28s-33s, 4 pulls)"
function P.RowText(row, boss)
  local e = row.tl
  local from = boss and boss.ref and boss.ref.from
  if not e then
    local n = row.own and row.own.pulls or 0
    return string.format("%s: not enough data yet (%s marked)", row.label, plural(n, "pull"))
  end
  local parts = {}
  if e.f then parts[#parts + 1] = string.format("first ~%s (%s)", P.Dur(e.f.med), statText(e.f, e.fsrc, from)) end
  if e.i then parts[#parts + 1] = string.format("%severy ~%s (%s)", e.f and "then " or "", P.Dur(e.i.med), statText(e.i, e.isrc, from)) end
  if not e.i and row.own and row.own.samples > 0 then parts[#parts + 1] = "repeats: not enough data yet" end
  return row.label .. ": " .. table.concat(parts, ", ")
end

-- Timers ----------------------------------------------------------------------------------------------------------------------------
-- The next occurrence of each label at `elapsed` seconds into the pull. Marks made in this pull re-anchor the repeats.
-- The ± of a repeat grows with the number of repeats since the anchor (your last mark, or the first time), since
-- each step adds its own error: k * the repeat spread, capped at half the interval (but never below one spread).
-- Returns a list of { label, at, left, pm, k } sorted by time left (k = repeats since the anchor, 0 for the first).
function P.Schedule(timeline, elapsed, liveMarks)
  local lastMark = {}
  for _, m in ipairs(liveMarks or {}) do
    if m.s <= elapsed and (not lastMark[m.l] or m.s > lastMark[m.l]) then lastMark[m.l] = m.s end
  end
  local out = {}
  for _, e in ipairs(timeline or {}) do
    local int = e.i and e.i.med >= 1 and e.i.med or nil
    local at, pm, k
    local last = lastMark[e.label]
    if last then
      if int then
        at, k = last + int, 1
        if at < elapsed - P.GRACE then
          local steps = math.ceil((elapsed - P.GRACE - at) / int)
          at, k = at + steps * int, k + steps
        end
      end
    elseif e.f then
      if elapsed <= e.f.med + P.GRACE then
        at, pm, k = e.f.med, P.Spread(e.f), 0
      elseif int then
        k = math.ceil((elapsed - P.GRACE - e.f.med) / int)
        at = e.f.med + k * int
      end
    end
    if at and k and k >= 1 then
      local sp = P.Spread(e.i)
      pm = math.min(sp * k, math.max(sp, int / 2))
    end
    if at and at <= P.MAX_LEN then out[#out + 1] = { label = e.label, at = at, left = at - elapsed, pm = pm, k = k } end
  end
  table.sort(out, function(a, b) if a.left ~= b.left then return a.left < b.left end return a.label < b.label end)
  return out
end

-- "~45s ±6", "now"
function P.BarTime(bar)
  if bar.left <= 0.05 then return "now" end
  local s = "~" .. P.Dur(math.ceil(bar.left - 0.05))
  local pm = math.floor((bar.pm or 0) + 0.5)
  if pm >= 1 then s = s .. " \194\177" .. pm end
  return s
end

-- Bars for the running pull (empty when idle, paused or timers are off).
function P.CurrentBars()
  local live = db and db.live
  if not live or live.outAt or P.Paused() or not db.timers then return {} end
  local elapsed = now() - live.start
  if elapsed < 0 then return {} end
  -- ENCOUNTER_END never came (left the instance, hearthed, kicked from the group): close the pull once the game says
  -- no encounter is running, at the latest after MAX_LEN, so the bars and the updates stop
  if elapsed > P.MAX_LEN and P.EncounterRunning() ~= true then P.FinishLive(nil, "lost") return {} end
  return P.Schedule(live.tl or {}, elapsed, live.marks), elapsed
end

-- Called by the timer frame while a pull runs: the optional soft sound, once per occurrence.
function P.TimerTick()
  local bars = P.CurrentBars()
  if db and db.sound then
    for _, b in ipairs(bars) do
      if b.left > 0 and b.left <= P.SOUND_AT then
        local key = b.label .. "@" .. math.floor(b.at * 10)
        if not session.sounded[key] then
          session.sounded[key] = true
          call(global("PlaySound"), (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON) or 856, "Master")
        end
      end
    end
  end
  return bars
end

-- Encounters -------------------------------------------------------------------------------------------------------------------------
local function changed(what) if P.Changed then P.Changed(what) end end

function P.OnEncounterStart(id, name)
  if P.Paused() then return "paused" end
  id = validId(id)
  if not id then return "noid" end
  if db.live then P.FinishLive(nil, "restart") end
  local boss = P.Boss(id, str(name), true)
  boss.seen = wall()
  db.live = { id = id, start = now(), wall = wall(), n = boss.nextN, marks = {} }
  db.live.tl = P.Timeline(boss)
  db.lastBoss = id
  session.sounded = {}
  changed("start")
  return "started"
end

-- Stores the running pull. why: "end" (ENCOUNTER_END), "restart" (a new pull began first), "lost" (/reload or
-- disconnect, end time unknown). Pulls shorter than MIN_PULL are false starts and are not kept.
function P.FinishLive(kill, why)
  local live = db.live
  if not live then return nil end
  db.live = nil
  session.sounded = {}
  local len, approx
  if why == "end" then
    len = now() - live.start
  else
    -- the real end is unknown: the last mark is all we know, and the outcome stays unknown
    len, approx, kill = 0, true, nil
    for _, m in ipairs(live.marks) do if m.s > len then len = m.s end end
  end
  if not num(len) or len < P.MIN_PULL or len > 6 * 3600 then changed("end") return "short" end
  local boss = P.Boss(live.id, nil, true)
  local pull = { n = live.n or boss.nextN, at = live.wall, len = round1(len), kill = kill, marks = live.marks }
  if approx then pull.approx = true end
  if pull.n < boss.nextN then pull.n = boss.nextN end
  boss.pulls[#boss.pulls + 1] = pull
  boss.nextN = pull.n + 1
  boss.seen = wall()
  while #boss.pulls > P.MAX_PULLS do table.remove(boss.pulls, 1) end
  changed("end")
  return "stored", pull
end

function P.OnEncounterEnd(id, _, _, _, success)
  local live = db.live
  if not live then return "idle" end
  if isSecret(id) then id = nil end
  if id ~= nil and validId(id) ~= live.id then return "other" end
  local kill
  if isSecret(success) then kill = nil
  elseif success == 1 or success == true then kill = true
  elseif success == 0 or success == false then kill = false end
  return P.FinishLive(kill, "end")
end

-- true / false from the game, nil when it cannot say.
function P.EncounterRunning()
  local v = call(api("C_InstanceEncounter", "IsEncounterInProgress"))
  if isSecret(v) or type(v) ~= "boolean" then return nil end
  return v
end

-- true inside an instance, false outside, nil when the game cannot say.
function P.InInstance()
  local v = call(global("IsInInstance"))
  if isSecret(v) or type(v) ~= "boolean" then return nil end
  return v
end

-- A pull open at a zone change, login, a new pull or the window opening. Checked on events only, never on a timer.
-- Outside an instance the game says "no encounter" even while your raid still fights, so the pull is set aside
-- (no bars, no updates) rather than closed; back inside it resumes from the original pull start when the encounter
-- still runs, and closes with its end unknown when it does not. Set aside longer than MAX_OUTSIDE (a hearth, you
-- left), it closes at the next check. ENCOUNTER_END, even one that arrives outside, closes it as usual.
-- login: after a /reload the false-start grace does not apply. Returns "closed", "outside", "resumed" or "kept".
function P.CheckLive(login)
  local live = db and db.live
  if not live then return nil end
  local t = now()
  local elapsed = t - live.start
  local running = P.EncounterRunning()
  local function close() P.FinishLive(nil, "lost") return "closed" end
  if elapsed < 0 then return close() end                                 -- a restarted client: GetTime went back
  if live.outAt and (t - live.outAt > P.MAX_OUTSIDE or t < live.outAt) then return close() end
  if elapsed > P.MAX_LEN and running ~= true then return close() end
  local inside = P.InInstance()
  if inside == false then
    if not live.outAt then live.outAt = t end
    return "outside"
  end
  if inside == nil then return "kept" end                               -- cannot say where you are: leave it as it is
  if live.outAt then
    -- back inside: false means the fight ended while you were out; unknown is kept for its END or the MAX_LEN cap
    if running == false then return close() end
    live.outAt = nil
    live.tl = P.Timeline(P.Boss(live.id))
    return "resumed"
  end
  if running == false and (login or elapsed >= P.MIN_PULL) then return close() end
  return "kept"
end

-- After a /reload in a pull: GetTime keeps running, so the pull resumes when the game still says an encounter is on
-- (outside the instance it stays set aside, as at a zone change).
function P.RestoreLive()
  local live = db.live
  if not live then return nil end
  local r = P.CheckLive(true)
  if r == "closed" then return "closed" end
  live.tl = P.Timeline(P.Boss(live.id))
  changed("start")
  return r == "outside" and "outside" or "resumed"
end

-- Marking ------------------------------------------------------------------------------------------------------------------------------
-- From a key binding, a bar button or /phasebook mark <slot>. Works in combat: it only writes to a table.
function P.Mark(slot)
  if not db or P.Paused() then return false, "paused" end
  slot = tonumber(slot)
  if not slot or slot ~= math.floor(slot) or slot < 1 or slot > P.MAX_LABELS then return false, "slot" end
  local live = db.live
  if not live then
    local t = now()
    if t - session.lastIdle >= 10 then
      session.lastIdle = t
      say("no boss encounter is running, so nothing was marked. Marks count from the boss pull.")
    end
    return false, "idle"
  end
  if live.outAt then return false, "outside" end   -- set aside outside the instance: you cannot see the fight
  local boss = P.Boss(live.id, nil, true)
  local label = boss.labels[slot]
  local s = round1(now() - live.start)
  if s < 0 or s > P.MAX_LEN then return false, "range" end
  if #live.marks >= P.MAX_MARKS then return false, "full" end
  for i = #live.marks, 1, -1 do
    local m = live.marks[i]
    if m.l == label and math.abs(s - m.s) < P.DEDUP then return false, "dup" end
  end
  live.marks[#live.marks + 1] = { s = s, l = label }
  if P.Flash then P.Flash(slot) end
  changed("mark")
  return true, s
end

-- Editing (out of combat) -----------------------------------------------------------------------------------------------------------------
-- A change to the boss being pulled right now (accepted timings, forgotten label, deleted pull) reaches its bars at once.
local function refreshLive(boss)
  local live = db and db.live
  if boss and live and live.id == boss.id then live.tl = P.Timeline(boss) end
end

local function outOfCombat()
  if P.InCombat() then say("not in combat: try again after the fight.") return false end
  return true
end

-- Renames a mark slot; marks (and shared data) under the old name move to the new one.
function P.SetLabel(id, slot, text)
  if not outOfCombat() then return false, "combat" end
  local boss = P.Boss(id)
  slot = tonumber(slot)
  if not boss or not slot or slot < 1 or slot > P.MAX_LABELS or slot ~= math.floor(slot) then return false, "slot" end
  local new = P.Clean(text) or P.DefaultLabel(slot)
  local old = boss.labels[slot]
  if new == old then return true end
  for k, l in ipairs(boss.labels) do
    if k ~= slot and l == new then say("\"" .. new .. "\" is already slot " .. k .. ".") return false, "taken" end
  end
  boss.labels[slot] = new
  for _, pull in ipairs(boss.pulls) do
    for _, m in ipairs(pull.marks) do if m.l == old then m.l = new end end
  end
  local ref = boss.ref and boss.ref.labels
  if ref and ref[old] and not ref[new] then ref[new] = ref[old]; ref[old] = nil end
  local live = db.live
  if live and live.id == boss.id then
    for _, m in ipairs(live.marks) do if m.l == old then m.l = new end end
    live.tl = P.Timeline(boss)
  end
  changed("labels")
  return true
end

-- Forgets one label's marks (every pull) and its shared numbers. The slot keeps its name.
function P.ForgetLabel(id, label)
  if not outOfCombat() then return false end
  local boss = P.Boss(id)
  if not boss or type(label) ~= "string" then return false end
  local n = 0
  for _, pull in ipairs(boss.pulls) do
    for i = #pull.marks, 1, -1 do if pull.marks[i].l == label then table.remove(pull.marks, i); n = n + 1 end end
  end
  if boss.ref and boss.ref.labels[label] then boss.ref.labels[label] = nil; n = n + 1 end
  refreshLive(boss)
  changed("labels")
  return n > 0
end

function P.DeletePull(id, n)
  if not outOfCombat() then return false end
  local boss = P.Boss(id)
  n = tonumber(n)
  if not boss or not n then return false end
  for i, pull in ipairs(boss.pulls) do
    if pull.n == n then table.remove(boss.pulls, i); refreshLive(boss); changed("pulls") return true end
  end
  return false
end

function P.ResetBoss(id)
  if not outOfCombat() then return false end
  id = validId(id)
  if not id or not db.bosses[id] then return false end
  if db.live and db.live.id == id then say("that boss is being pulled right now.") return false end
  db.bosses[id] = nil
  if db.lastBoss == id then db.lastBoss = nil end
  changed("reset")
  return true
end

function P.SetNote(id, text)
  local boss = P.Boss(id)
  if not boss then return false end
  boss.note = P.CleanNote(text)
  return true
end

-- Text string (export / import / sharing) -------------------------------------------------------------------------------------------------
-- "PB1;<encounterID>;<boss>;<label>,<first>,<min>,<max>,<pulls>,<every>,<min>,<max>,<pulls>;..."
-- A part that is not known is "-,-,-,-". Only labels with at least MIN_PULLS pulls are written.
local function fmt(x)
  local s = string.format("%.1f", round1(x))
  return (s:gsub("%.0$", ""))
end
local function statOut(st)
  if not st then return "-,-,-,-" end
  return table.concat({ fmt(st.med), fmt(st.min), fmt(st.max), tostring(st.n) }, ",")
end

function P.Encode(boss, timeline)
  timeline = timeline or P.Timeline(boss)
  local parts = { "PB1", tostring(boss.id), P.Clean(boss.name, P.MAX_NAME) or ("Encounter " .. boss.id) }
  local n = 0
  for _, e in ipairs(timeline) do
    if n >= P.MAX_LABELS then break end
    local label = P.Clean(e.label)
    if label then
      -- an import takes repeats up to MAX_INTERVAL only: a longer one is left out, not the whole string spoiled
      local i = e.i and e.i.max <= P.MAX_INTERVAL and e.i.min >= 1 and e.i or nil
      if e.f or i then
        parts[#parts + 1] = label .. "," .. statOut(e.f) .. "," .. statOut(i)
        n = n + 1
      end
    end
  end
  if n == 0 then return nil, "empty" end
  local s = table.concat(parts, ";")
  if #s > P.MAX_EXPORT then return nil, "long" end
  return s, n
end

function P.Export(id)
  local boss = P.Boss(id)
  if not boss then return nil, "noboss" end
  return P.Encode(boss)
end

-- A plain decimal (no sign, exponent or hex) with at most one decimal place.
local function pnum(s)
  if type(s) ~= "string" then return nil end
  if not (s:match("^%d%d?%d?%d?$") or s:match("^%d%d?%d?%d?%.%d$")) then return nil end
  return tonumber(s)
end
local function statIn(med, lo, hi, n, maxV, minV)
  if med == "-" and lo == "-" and hi == "-" and n == "-" then return false end
  med, lo, hi = pnum(med), pnum(lo), pnum(hi)
  n = type(n) == "string" and n:match("^%d%d?$") and tonumber(n) or nil
  if not (med and lo and hi and n) then return nil end
  if lo < minV or hi > maxV or lo > med or med > hi then return nil end
  if n < P.MIN_PULLS or n > P.MAX_PULLS then return nil end
  return { med = med, min = lo, max = hi, n = n }
end

-- Validates a text string. Returns { id, name, labels = { {label, f, i} } } or nil and a reason. Anything wrong
-- rejects the whole string.
function P.Decode(text)
  if type(text) ~= "string" or isSecret(text) then return nil, "empty" end
  text = text:gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return nil, "empty" end
  if #text > P.MAX_EXPORT then return nil, "long" end
  if text:find("[%c|]") then return nil, "chars" end
  local fields = {}
  for field in (text .. ";"):gmatch("([^;]*);") do
    fields[#fields + 1] = field
    if #fields > 3 + P.MAX_LABELS then return nil, "labels" end
  end
  if fields[1] ~= "PB1" then return nil, "format" end
  local id = fields[2] and fields[2]:match("^%d+$") and validId(tonumber(fields[2]))
  if not id then return nil, "id" end
  local name = P.Clean(fields[3], P.MAX_NAME)
  if not name or name ~= fields[3] then return nil, "name" end
  local out = { id = id, name = name, labels = {} }
  local seen = {}
  for k = 4, #fields do
    local f = {}
    for v in (fields[k] .. ","):gmatch("([^,]*),") do f[#f + 1] = v end
    if #f ~= 9 then return nil, "fields" end
    local label = P.Clean(f[1])
    if not label or label ~= f[1] or seen[label] then return nil, "label" end
    seen[label] = true
    local first = statIn(f[2], f[3], f[4], f[5], P.MAX_LEN, 0)
    local every = statIn(f[6], f[7], f[8], f[9], P.MAX_INTERVAL, 1)
    if first == nil or every == nil then return nil, "number" end
    if not first and not every then return nil, "number" end
    out.labels[#out.labels + 1] = { label = label, f = first or nil, i = every or nil }
  end
  if #out.labels == 0 then return nil, "labels" end
  return out
end

P.DECODE_REASONS = {
  empty = "the box is empty.", long = "the text is too long.", chars = "the text has characters a Phasebook string never has.",
  labels = "too many or no timers.", format = "this is not a Phasebook string.", id = "the boss number is wrong.",
  name = "the boss name is wrong.", fields = "a timer has the wrong number of fields.", label = "a timer name is empty or repeated.",
  number = "a number is out of range (each timer needs at least " .. P.MIN_PULLS .. " pulls).",
}

-- Offers: shared or imported timelines waiting for Accept ---------------------------------------------------------------------------------
function P.Offers()
  local t = wall()
  for i = #session.offers, 1, -1 do
    if t - session.offers[i].at > P.OFFER_TTL then table.remove(session.offers, i) end
  end
  return session.offers
end

function P.AddOffer(from, fullFrom, data, kind)
  local offers = session.offers
  for i = #offers, 1, -1 do
    if (fullFrom and offers[i].full and P.Same(offers[i].full, fullFrom)) or (kind == "import" and offers[i].kind == "import") then table.remove(offers, i) end
  end
  offers[#offers + 1] = { from = from, full = fullFrom, data = data, kind = kind, at = wall() }
  while #offers > P.MAX_OFFERS do table.remove(offers, 1) end
  changed("offer")
  return offers[#offers]
end

-- Import: the string is checked, then waits for Accept like a shared one.
function P.Import(text)
  local data, why = P.Decode(text)
  if not data then return nil, why end
  return P.AddOffer("your import", nil, data, "import")
end

local function findOffer(offer)
  for i, o in ipairs(session.offers) do if o == offer then return i end end
end

-- Accept stores the timeline as the boss's shared reference (replacing an earlier one). Your own measured labels
-- keep priority; free default slots take the new label names so you can mark them too.
function P.Accept(offer)
  offer = offer or session.offers[#session.offers]
  local i = offer and findOffer(offer)
  if not i then return false, "none" end
  if not outOfCombat() then return false, "combat" end
  table.remove(session.offers, i)
  local data = offer.data
  -- a boss you already have keeps the name the game gave it
  local boss = P.Boss(data.id, (not db.bosses[data.id]) and data.name or nil, true)
  local labels = {}
  for _, e in ipairs(data.labels) do labels[e.label] = { f = e.f, i = e.i } end
  boss.ref = { from = offer.from, at = wall(), labels = labels }
  local own = P.Learn(boss)
  for _, e in ipairs(data.labels) do
    if not P.SlotOf(boss, e.label) then
      for k = 1, P.MAX_LABELS do
        local l = boss.labels[k]
        if l == P.DefaultLabel(k) and not own[l] then boss.labels[k] = e.label; break end
      end
    end
  end
  refreshLive(boss)
  say(string.format("timings for %s from %s are in. Your own marks take over for a timer once you have %d pulls of it.", boss.name, offer.from, P.MIN_PULLS))
  changed("accept")
  return true, boss
end

function P.Decline(offer)
  offer = offer or session.offers[#session.offers]
  local i = offer and findOffer(offer)
  if not i then return false end
  table.remove(session.offers, i)
  changed("offer")
  return true
end

-- Group -------------------------------------------------------------------------------------------------------------------------------------
-- Instance groups (group finder) talk in INSTANCE_CHAT; RAID/PARTY would fail there.
function P.Channel()
  if call(global("IsInGroup"), (rawget(_G, "LE_PARTY_CATEGORY_INSTANCE") or 2)) == true then return "INSTANCE_CHAT" end
  if call(global("IsInRaid")) == true then return "RAID" end
  if call(global("IsInGroup")) == true then return "PARTY" end
end

function P.IsLead()
  if not P.Channel() then return false end
  if call(global("UnitIsGroupLeader"), "player") == true then return true end
  return call(global("IsInRaid")) == true and call(global("UnitIsGroupAssistant"), "player") == true
end

-- Is this full name in your group, and leader or assistant? inGroup is nil when some names could not be read.
function P.Member(full)
  if not full then return nil, false end
  local raid = call(global("IsInRaid")) == true
  local n = num(call(global("GetNumGroupMembers"))) or 0
  local units = {}
  if raid then for i = 1, math.min(n, 40) do units[#units + 1] = "raid" .. i end
  else for i = 1, 4 do units[#units + 1] = "party" .. i end end
  local unsure = false
  for _, u in ipairs(units) do
    local nm, rl = call(global("UnitName"), u)
    if isSecret(nm) or isSecret(rl) then unsure = true
    elseif str(nm) then
      local key = P.Norm(nm, rl)
      if key and P.Same(key, full) then
        local lead = call(global("UnitIsGroupLeader"), u) == true
          or (raid and call(global("UnitIsGroupAssistant"), u) == true)
        return true, lead
      end
    end
  end
  if unsure then return nil, false end
  return false, false
end

function P.Lockdown() return call(api("C_ChatInfo", "InChatMessagingLockdown")) == true end

-- One addon message: true when the client took it, nil when it did not say, false when refused.
function P.SendAddon(msg, channel)
  local f = api("C_ChatInfo", "SendAddonMessage")
  if not f then return false end
  local ok, res = pcall(f, P.PREFIX, msg, channel)
  if not ok then return false end
  local E = rawget(_G, "Enum") and Enum.SendAddonMessageResult
  if res == true or res == 0 or (E and E.Success ~= nil and res == E.Success) then return true end
  if res == nil then return nil end
  return false
end

-- The send queue: up to BURST messages at once, then one per GAP seconds. Stops in combat, during a chat lockdown
-- or when the group channel changes; it only runs while there is something to send.
local function finishQueue(stopped)
  local fails, total = session.sendFails, session.sendTotal
  session.queue, session.pumping = {}, false
  if stopped then
    say("sharing stopped (" .. stopped .. "). Share again out of combat.")
  elseif fails > 0 then
    say(string.format("the game refused %d of %d parts; share again in a moment.", fails, total))
  end
  changed("sent")
end

function P.Pump()
  local q = session.queue
  while #q > 0 and session.allow > 0 do
    local item = q[1]
    if P.InCombat() then return finishQueue("combat") end
    if P.Lockdown() then return finishQueue("chat is locked") end
    if P.Channel() ~= item.ch then return finishQueue("the group changed") end
    table.remove(q, 1)
    session.allow = session.allow - 1
    session.sendTotal = session.sendTotal + 1
    if P.SendAddon(item.msg, item.ch) == false then session.sendFails = session.sendFails + 1 end
    session.lastSendAt = now()
  end
  if #q == 0 then return finishQueue() end
  session.allow = 1
  local after = api("C_Timer", "After")
  if after then call(after, P.GAP, P.Pump) else return finishQueue("no timer") end
end

function P.NewSid()
  session.counter = (session.counter + 1) % 1296
  return string.format("%x%02d", math.floor(now()) % 4096, session.counter % 100)
end

-- Splits a text string into addon messages "<sid>:<seq>:<total>:<chunk>".
function P.Chunks(text, sid)
  local chunks = {}
  local i = 1
  while i <= #text do chunks[#chunks + 1] = text:sub(i, i + P.CHUNK - 1); i = i + P.CHUNK end
  local msgs = {}
  for k, c in ipairs(chunks) do msgs[k] = string.format("%s:%d:%d:%s", sid, k, #chunks, c) end
  return msgs
end

-- Shares one boss's timeline with the group. Leader or assistant, out of combat, not during a chat lockdown.
function P.Share(id)
  id = id or db.lastBoss
  local boss = P.Boss(id)
  if not boss then say("pick a boss first.") return false, "noboss" end
  if P.InCombat() then say("not in combat: share between pulls.") return false, "combat" end
  local ch = P.Channel()
  if not ch then say("you are not in a group.") return false, "nogroup" end
  if not P.IsLead() then say("only the group leader or an assistant can share timings.") return false, "notlead" end
  if P.Lockdown() then say("chat is locked during this encounter: share after it.") return false, "lockdown" end
  if session.pumping then say("still sending the last share.") return false, "busy" end
  local text = P.Export(id)
  if not text then say("nothing to share for " .. boss.name .. " yet: a timer needs " .. P.MIN_PULLS .. " pulls of marks.") return false, "empty" end
  local msgs = P.Chunks(text, P.NewSid())
  if #msgs > P.MAX_CHUNKS or #msgs > P.MAX_QUEUE then return false, "long" end
  session.queue = {}
  for _, m in ipairs(msgs) do session.queue[#session.queue + 1] = { msg = m, ch = ch } end
  session.pumping, session.sendFails, session.sendTotal = true, 0, 0
  -- the client's own allowance refills over time: a full burst only when nothing was sent lately
  session.allow = (now() - session.lastSendAt >= P.BURST * P.GAP) and P.BURST or 1
  say(string.format("sharing %s with your group (%s). Each player clicks Accept to take it.", boss.name, plural(#msgs, "part")))
  P.Pump()
  return true, #msgs
end

local GROUP_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }

-- Incoming addon messages are untrusted: group channels only (never whispers), bounded, from a current group
-- leader or assistant, at most FLOOD_N per sender in FLOOD_WINDOW seconds. Returns a reason word (for tests).
function P.OnAddonMessage(prefix, msg, channel, sender)
  if isSecret(prefix) or prefix ~= P.PREFIX then return "prefix" end
  if not db or P.Paused() then return "off" end
  if isSecret(channel) or not GROUP_CHANNELS[channel] then return "channel" end
  local full = P.Norm(sender)
  if not full then return "sender" end
  if P.Same(full, P.Me()) then return "self" end
  if type(msg) ~= "string" or isSecret(msg) or #msg > 255 then return "long" end
  local sid, seq, total, chunk = msg:match("^(%w+):(%d+):(%d+):(.*)$")
  seq, total = tonumber(seq), tonumber(total)
  if not sid or #sid > 8 or not seq or not total or total < 1 or total > P.MAX_CHUNKS or seq < 1 or seq > total or #chunk > P.CHUNK then
    return "bad"
  end
  local t = now()
  -- forget flood counters and notice times that are past their window, at most once a window
  if t - session.lastPrune >= P.FLOOD_WINDOW then
    session.lastPrune = t
    for k2, h2 in pairs(session.heard) do if t - h2.since > P.FLOOD_WINDOW then session.heard[k2] = nil end end
    for k2, at2 in pairs(session.noticed) do if t - at2 >= P.NOTICE_GAP then session.noticed[k2] = nil end end
  end
  local key = full:lower()
  local h = session.heard[key]
  if not h or t - h.since > P.FLOOD_WINDOW then h = { since = t, n = 0 }; session.heard[key] = h end
  h.n = h.n + 1
  if h.n > P.FLOOD_N then return "flood" end
  local inGroup, lead = P.Member(full)
  if inGroup ~= true then return "untrusted" end
  if not lead then return "notlead" end
  local asm = session.incoming[key]
  if not asm or asm.sid ~= sid or t - asm.at > P.ASSEMBLY_TTL then
    local count, oldestK, oldestAt = 0, nil, nil
    for k, a in pairs(session.incoming) do
      count = count + 1
      if not oldestAt or a.at < oldestAt then oldestK, oldestAt = k, a.at end
    end
    if count >= 10 and oldestK then session.incoming[oldestK] = nil end
    asm = { sid = sid, total = total, parts = {}, got = 0, at = t }
    session.incoming[key] = asm
  end
  if asm.total ~= total then return "bad" end
  if asm.parts[seq] then return "dup" end
  asm.parts[seq] = chunk
  asm.got = asm.got + 1
  if asm.got < asm.total then return "part" end
  session.incoming[key] = nil
  local data, why = P.Decode(table.concat(asm.parts))
  if not data then return "invalid", why end
  local name = P.Short(full)
  P.AddOffer(name, full, data, "group")
  -- one chat line per sender per NOTICE_GAP; a newer offer still replaces the stored one silently
  local last = session.noticed[key]
  if last and t - last < P.NOTICE_GAP then return "offer", "quiet" end
  session.noticed[key] = t
  say(string.format("%s shared timings for %s (%s). Type /phasebook to look and Accept or Decline.", name, data.name, plural(#data.labels, "timer")))
  return "offer"
end

-- Offers and half-received shares from players who left the group are dropped.
function P.OnRoster()
  if not P.Channel() then
    session.incoming = {}
    for i = #session.offers, 1, -1 do if session.offers[i].kind == "group" then table.remove(session.offers, i) end end
    changed("offer")
    return
  end
  for k, _ in pairs(session.incoming) do
    if P.Member(k) == false then session.incoming[k] = nil end
  end
  for i = #session.offers, 1, -1 do
    local o = session.offers[i]
    if o.kind == "group" and P.Member(o.full) == false then table.remove(session.offers, i) end
  end
  changed("offer")
end

-- Saved variables -----------------------------------------------------------------------------------------------------------------------
P.DEFAULTS = { timers = true, sound = false, bar = "auto", buttons = P.DEFAULT_BUTTONS }
local POINTS = { CENTER = true, TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, TOPLEFT = true, TOPRIGHT = true,
  BOTTOMLEFT = true, BOTTOMRIGHT = true }

local function cleanStat(st, maxV, minV)
  if type(st) ~= "table" then return nil end
  local med, lo, hi, n = num(st.med), num(st.min), num(st.max), num(st.n)
  if not (med and lo and hi and n) then return nil end
  if lo < minV or hi > maxV or lo > med or med > hi then return nil end
  n = math.floor(n)
  if n < P.MIN_PULLS or n > P.MAX_PULLS then return nil end
  return { med = round1(med), min = round1(lo), max = round1(hi), n = n }
end

local function cleanMarks(src)
  local out = {}
  if type(src) ~= "table" then return out end
  for _, m in ipairs(src) do
    if #out >= P.MAX_MARKS then break end
    if type(m) == "table" then
      local s, l = num(m.s), P.Clean(m.l)
      if s and l and s >= 0 and s <= P.MAX_LEN then out[#out + 1] = { s = round1(s), l = l } end
    end
  end
  return out
end

function P.SanitizeBoss(id, b)
  id = validId(id)
  if not id or type(b) ~= "table" then return nil end
  local out = newBoss(id, b.name)
  out.seen = num(b.seen) or 0
  out.note = P.CleanNote(b.note)
  local used = {}
  if type(b.labels) == "table" then
    for k = 1, P.MAX_LABELS do
      local l = P.Clean(b.labels[k])
      if l and not used[l] then out.labels[k] = l end
      used[out.labels[k]] = true
    end
    -- a default name that clashed with a custom one further on is made unique again
    local seen = {}
    for k = 1, P.MAX_LABELS do
      if seen[out.labels[k]] then out.labels[k] = P.DefaultLabel(k) .. "*" end
      seen[out.labels[k]] = true
    end
  end
  local pulls, maxN = {}, 0
  if type(b.pulls) == "table" then
    for _, p in ipairs(b.pulls) do
      if type(p) == "table" then
        local n, len = num(p.n), num(p.len)
        if n and n >= 1 and n <= 1e6 and len and len >= P.MIN_PULL and len <= 6 * 3600 then
          local kill = nil
          if p.kill == true or p.kill == false then kill = p.kill end
          local pull = { n = math.floor(n), at = num(p.at) or 0, len = round1(len), kill = kill, marks = cleanMarks(p.marks) }
          if p.approx == true then pull.approx = true end
          pulls[#pulls + 1] = pull
          if pull.n > maxN then maxN = pull.n end
        end
      end
    end
  end
  table.sort(pulls, function(a, c) return a.n < c.n end)
  -- the same pull number twice: keep the first
  local dedup = {}
  for _, p in ipairs(pulls) do if not dedup[#dedup] or dedup[#dedup].n ~= p.n then dedup[#dedup + 1] = p end end
  while #dedup > P.MAX_PULLS do table.remove(dedup, 1) end
  out.pulls = dedup
  local nextN = num(b.nextN)
  out.nextN = math.max(maxN + 1, (nextN and nextN <= 1e6 and math.floor(nextN)) or 1)
  if type(b.ref) == "table" and type(b.ref.labels) == "table" then
    local labels, n = {}, 0
    for l, e in pairs(b.ref.labels) do
      local cl = P.Clean(l)
      if n < P.MAX_LABELS and cl and cl == l and type(e) == "table" then
        local f, i = cleanStat(e.f, P.MAX_LEN, 0), cleanStat(e.i, P.MAX_INTERVAL, 1)
        if f or i then labels[cl] = { f = f, i = i }; n = n + 1 end
      end
    end
    if n > 0 then out.ref = { from = P.Clean(b.ref.from, P.MAX_NAME) or "?", at = num(b.ref.at) or 0, labels = labels } end
  end
  return out
end

-- Saved data comes back as a fresh, capped table; anything broken is dropped.
function P.Sanitize(src)
  if type(src) ~= "table" then src = {} end
  local out = { bosses = {}, pos = {} }
  for k, v in pairs(P.DEFAULTS) do out[k] = v end
  if type(src.timers) == "boolean" then out.timers = src.timers end
  if type(src.sound) == "boolean" then out.sound = src.sound end
  if src.bar == "auto" or src.bar == "on" or src.bar == "off" then out.bar = src.bar end
  local nb = num(src.buttons)
  if nb and nb >= 1 and nb <= P.MAX_LABELS then out.buttons = math.floor(nb) end
  local list = {}
  if type(src.bosses) == "table" then
    for id, b in pairs(src.bosses) do
      local clean = P.SanitizeBoss(type(id) == "string" and tonumber(id) or id, b)
      if clean then list[#list + 1] = clean end
    end
  end
  table.sort(list, function(a, b) if a.seen ~= b.seen then return a.seen > b.seen end return a.id < b.id end)
  for i = 1, math.min(#list, P.MAX_BOSSES) do out.bosses[list[i].id] = list[i] end
  local lb = validId(src.lastBoss)
  if lb and out.bosses[lb] then out.lastBoss = lb end
  if type(src.pos) == "table" then
    for _, which in ipairs({ "main", "bar", "box" }) do
      local p = src.pos[which]
      if type(p) == "table" and POINTS[p.point] and num(p.x) and num(p.y) and math.abs(p.x) < 5000 and math.abs(p.y) < 5000 then
        out.pos[which] = { point = p.point, x = p.x, y = p.y }
      end
    end
  end
  local live = src.live
  if type(live) == "table" then
    local id, start = validId(live.id), num(live.start)
    if id and start and out.bosses[id] then
      out.live = { id = id, start = start, wall = num(live.wall) or 0, n = (num(live.n) and live.n >= 1 and live.n <= 1e6) and math.floor(live.n) or out.bosses[id].nextN,
        marks = cleanMarks(live.marks) }
      local outAt = num(live.outAt)
      if outAt and outAt >= start then out.live.outAt = outAt end
    end
  end
  return out
end

-- Slash ----------------------------------------------------------------------------------------------------------------------------------
P.cmd = "/phasebook"
P.HELP = {
  "%s - the window: bosses, pulls, learned timers, labels and notes",
  "%s mark <1-8> - mark a mechanic now (same as the key bindings and the bar buttons)",
  "%s label <1-8> <name> - name a mark slot for the last boss (out of combat)",
  "%s bar auto | on | off - the mark bar: in dungeons and raids only (auto), always, or never",
  "%s buttons <1-8> - how many mark buttons the bar shows",
  "%s timers on | off - the timer bars during pulls  ·  %s sound on | off - a soft sound 5 s before (off by default)",
  "%s share - share the last boss's timings with your group (leader or assistant)",
  "%s export | import - copy timings as a text string, or paste one",
  "%s accept | decline - the newest shared or imported timings",
  "%s status  ·  %s reset - forget the last boss (type it twice)",
  "%s off | on - pause or resume Phasebook on this character",
  "Key bindings: Options > Keybindings > AddOns > Phasebook.",
}

local function onoff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function P.StatusLine()
  local live = db.live
  local nb = P.CountBosses()
  local s = nb .. (nb == 1 and " boss" or " bosses") .. " in your book"
  if live then
    local b = P.Boss(live.id)
    s = s .. string.format("; pulling %s (%s, %s)", b and b.name or "?", P.Dur(now() - live.start), plural(#live.marks, "mark"))
    if live.outAt then s = s .. ", set aside while you are outside the instance" end
  end
  if P.Paused() then s = s .. "; paused on this character" end
  return s
end

function P.Slash(input)
  input = type(input) == "string" and input or ""
  local cmd, arg = input:match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  local c = P.cmd
  if cmd == "off" or cmd == "pause" then
    PhasebookCharDB.paused = true
    if db.live then db.live = nil end
    if P.HideAll then P.HideAll() end
    say("paused on this character. " .. c .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    PhasebookCharDB.paused = false
    say("on.")
    changed("settings")
  elseif cmd == "" then
    if P.Paused() then say("paused - " .. c .. " on to resume.") return end
    if P.InCombat() then say("the window opens out of combat.") return end
    if P.Toggle then P.Toggle() end
  elseif cmd == "mark" then
    local ok, why = P.Mark(tonumber(arg))
    if not ok and why == "slot" then say("usage: " .. c .. " mark 1-" .. P.MAX_LABELS) end
  elseif cmd == "label" then
    local slot, text = arg:match("^(%d+)%s*(.-)$")
    if not db.lastBoss then say("pull a boss first: labels belong to a boss.") return end
    if not slot then say("usage: " .. c .. " label 1 Fire breath") return end
    local ok, why = P.SetLabel(db.lastBoss, tonumber(slot), text)
    if why == "slot" then say("usage: " .. c .. " label 1-" .. P.MAX_LABELS .. " <name>") end
    if ok then
      say(string.format("slot %s for %s: %s.", slot, P.Boss(db.lastBoss).name, P.Boss(db.lastBoss).labels[tonumber(slot)]))
    end
  elseif cmd == "bar" then
    arg = arg:lower()
    if arg ~= "auto" and arg ~= "on" and arg ~= "off" then say("usage: " .. c .. " bar auto | on | off") return end
    db.bar = arg
    session.barClosed = false
    say("mark bar: " .. arg .. ".")
    changed("settings")
  elseif cmd == "buttons" then
    local n = tonumber(arg)
    if not n or n < 1 or n > P.MAX_LABELS or n ~= math.floor(n) then say("usage: " .. c .. " buttons 1-" .. P.MAX_LABELS) return end
    db.buttons = n
    say("the bar shows " .. plural(n, "button") .. ".")
    changed("settings")
  elseif cmd == "timers" or cmd == "sound" then
    db[cmd] = onoff(arg:lower(), db[cmd])
    say(cmd .. " " .. (db[cmd] and "on" or "off") .. ".")
    changed("settings")
  elseif cmd == "share" then
    P.Share(db.lastBoss)
  elseif cmd == "export" or cmd == "import" then
    if P.InCombat() then say("not in combat.") return end
    if cmd == "export" then
      local text = db.lastBoss and P.Export(db.lastBoss)
      if not text then say("nothing to export yet: a timer needs " .. P.MIN_PULLS .. " pulls of marks.") return end
      if P.ShowBox then P.ShowBox("export", text) end
    elseif P.ShowBox then P.ShowBox("import") end
  elseif cmd == "accept" then
    if not P.Accept() then if #session.offers == 0 then say("nothing waiting.") end end
  elseif cmd == "decline" then
    if P.Decline() then say("declined.") else say("nothing waiting.") end
  elseif cmd == "status" then
    say(P.StatusLine() .. ".")
  elseif cmd == "reset" then
    local b = db.lastBoss and P.Boss(db.lastBoss)
    if not b then say("no boss to reset.") return end
    local t = now()
    if session.resetAsk and session.resetAsk.id == b.id and t - session.resetAsk.at <= 10 then
      session.resetAsk = nil
      if P.ResetBoss(b.id) then say("forgot everything for " .. b.name .. ".") end
    else
      session.resetAsk = { id = b.id, at = t }
      say("type " .. c .. " reset again within 10 seconds to forget every pull, mark, label and note for " .. b.name .. ".")
    end
  else
    for _, l in ipairs(P.HELP) do say((l:gsub("%%s", c))) end
  end
end

-- /phase is claimed only if nothing else uses it; /phasebook always.
function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= P.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "PHASEBOOK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function P.RegisterSlash(claim)
  SLASH_PHASEBOOK1 = "/phasebook"
  if claim and SLASH_PHASEBOOK2 == nil and P.SlashFree("/phase") then SLASH_PHASEBOOK2 = "/phase" end
  P.cmd = (SLASH_PHASEBOOK2 == "/phase") and "/phase" or "/phasebook"
  SlashCmdList.PHASEBOOK = P.Slash
end

-- Key bindings (Bindings.xml calls Phasebook.Mark)
BINDING_HEADER_PHASEBOOK = "Phasebook"
for k = 1, P.MAX_LABELS do _G["BINDING_NAME_PHASEBOOK_MARK" .. k] = "Mark slot " .. k end

-- Boot -------------------------------------------------------------------------------------------------------------------------------------
function P.Init()
  PhasebookDB = P.Sanitize(PhasebookDB)
  db = PhasebookDB
  P.db = db
  if type(PhasebookCharDB) ~= "table" then PhasebookCharDB = {} end
  if PhasebookCharDB.paused ~= true then PhasebookCharDB.paused = nil end
  call(api("C_ChatInfo", "RegisterAddonMessagePrefix"), P.PREFIX)
end

local f = CreateFrame("Frame")
P.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_START",
  "ENCOUNTER_END", "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
  pcall(f.RegisterEvent, f, e)
end

function P.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Phasebook" then return end
    P.Init()
    P.RegisterSlash(false)
    return
  end
  if not db then return end
  if event == "PLAYER_LOGIN" then
    session.combat = call(global("InCombatLockdown")) == true
    P.RegisterSlash(true)
    if P.InitUI then P.InitUI() end
    if not P.Paused() then P.RestoreLive() else db.live = nil end
    changed("login")
    return
  end
  if event == "PLAYER_REGEN_DISABLED" then
    if P.HideForCombat then P.HideForCombat() end
    return
  elseif event == "PLAYER_REGEN_ENABLED" then
    changed("combat")
    return
  end
  if P.Paused() then return end
  if event == "ENCOUNTER_START" then
    P.OnEncounterStart(...)
  elseif event == "ENCOUNTER_END" then
    P.OnEncounterEnd(...)
  elseif event == "CHAT_MSG_ADDON" then
    P.OnAddonMessage(...)
  elseif event == "GROUP_ROSTER_UPDATE" then
    P.OnRoster()
  else
    if P.CheckLive() == "closed" then return end
    changed("zone")
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(P.OnEvent, ...)
  if not ok and P.debug then error(err, 0) end
end)
