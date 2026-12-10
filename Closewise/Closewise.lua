-- Closewise: the server is shutting down. How long is left, and what still fits?
-- On Dec 9 a "scheduled" restart came with 15 minutes' notice, hours before the raids opened. Players lost dungeon runs
-- they had spent an hour putting together ("almost on 2nd boss when the notice started"), one's Hearthstone had 25 minutes
-- left, and the yellow line scrolled away. Closewise reads the server's own shutdown and restart notices and:
-- * keeps a countdown on screen (it survives /reload and character switches, because the deadline is saved);
-- * says what still fits: your usual time for the dungeon or raid you are in (from your own past visits, only with 3 or
--   more), a queued battleground, your Hearthstone cooldown, and whether you are in a rested area;
-- * optionally plays a sound at 10, 5, 2 and 1 minute(s) and reminds you at 2 minutes to log out yourself;
-- * keeps a log of every notice (how much warning, moved, cancelled, still online after the deadline) to copy as text.
-- Read-only: no hooks, no chat filters, no addon messages, no combat log, no cursor, no protected calls. The only chat it
-- ever sends is the "Tell group" button, on your click. Nothing opens in combat; a quiet login.
Closewise = {}
local C = Closewise
C.VERSION = "0.1.1"
C.MAX_EPISODES = 100        -- notice log rows kept (account-wide)
C.MAX_SAMPLES = 20          -- visit lengths kept per instance
C.MAX_INSTANCES = 80        -- instances kept
C.MIN_RUN = 300             -- shorter visits (zoned in and out) are not samples
C.MAX_RUN = 4 * 3600        -- longer ones (left the client open) are not samples
C.MAX_LEFT = 24 * 3600      -- a notice further out than this is not believed
C.MARKS = { 600, 300, 120, 60 }
C.REMIND = 120              -- the chat reminder to log out yourself
C.QUIET = 10                -- seconds after login or /reload before anything shows on its own
C.MOVED = 90                -- a later notice this far from the current deadline moves it
C.SAME = 120                -- two log rows this close together are one notice
C.CONTINUE = 1800           -- coming back into the same instance this soon continues the visit
C.GAP = 120                 -- ... but a gap longer than this (a relog) makes it no sample
C.AFTER_END = 90            -- still online this long after the deadline: the shutdown did not reach you
C.UNKNOWN_TTL = 1800        -- a notice without a time is forgotten after this
C.HEARTH = 6948
C.LEVEL_CAP = 60            -- Forever's cap, even when the client says 80
C.MAX_TEXT = 160
C.STATS_DAYS = 30

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
C.isSecret, C.str, C.num, C.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
C.call = call
-- Modern namespace first, the classic global as a fallback.
local function api(ns, name)
  local t = rawget(_G, ns)
  if type(t) == "table" and not isSecret(t) and type(t[name]) == "function" then return t[name], true end
  local g = rawget(_G, name)
  if type(g) == "function" then return g, false end
end
C.api = api

local db, me
local session = { combat = false, token = 0, quietUntil = 0, key = nil }
C.session = session

local function wallNow() return (time and num(call(time))) or 0 end
C.WallNow = wallNow
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffe0a050Closewise:|r " .. msg) end end
C.say = say
function C.Paused() return me ~= nil and me.paused == true end
-- The combat flag is set by the events first; InCombatLockdown covers a login in combat.
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and call(InCombatLockdown)) and true or false
end
C.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(math.max(0, sec), fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
C.plural = plural

-- Text ----------------------------------------------------------------------------------------------------------------------
function C.Utf8Cut(s, n)
  if #s <= n then return s end
  local cut = n
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  return s:sub(1, cut)
end
-- Display text from the server or saved data: color codes, links and textures removed, a leftover "|" dropped,
-- cut to n bytes without splitting a UTF-8 character.
function C.Clean(s, n)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  s = s:gsub("[%c]", " "):gsub("|", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s%s+", " ")
  if s == "" then return nil end
  return C.Utf8Cut(s, n or C.MAX_TEXT)
end

-- 12:34, or 1:02:03
function C.Clock(secs)
  secs = num(secs)
  if not secs then return "?" end
  if secs < 0 then secs = 0 end
  secs = math.floor(secs)
  local h, m, s = math.floor(secs / 3600), math.floor(secs % 3600 / 60), secs % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end
-- "12 min", "1 h 05 min", "under a minute": rounded down, so the time left is never overstated
function C.Mins(secs)
  secs = num(secs)
  if not secs then return "?" end
  if secs < 60 then return "under a minute" end
  local m = math.floor(secs / 60)
  if m < 60 then return m .. " min" end
  return string.format("%d h %02d min", math.floor(m / 60), m % 60)
end
-- run lengths, rounded to the nearest minute
function C.Dur(secs)
  secs = num(secs)
  if not secs or secs < 0 then return "?" end
  local m = math.floor(secs / 60 + 0.5)
  if m < 60 then return m .. " min" end
  return string.format("%d h %02d min", math.floor(m / 60), m % 60)
end

local function dateText(t, fmt)
  t = num(t)
  if not t or t <= 0 then return "?" end
  local d = rawget(_G, "date") or (os and os.date)
  return str(d and call(d, fmt or "%Y-%m-%d %H:%M", math.floor(t))) or "?"
end
C.DateText = dateText

-- Reading a notice ----------------------------------------------------------------------------------------------------------
local function unitSecs(u)
  u = u:lower()
  if u == "h" or u == "hr" or u == "hrs" or u == "hour" or u == "hours" then return 3600 end
  if u == "m" or u == "min" or u == "mins" or u == "minute" or u == "minutes" then return 60 end
  if u == "s" or u == "sec" or u == "secs" or u == "second" or u == "seconds" then return 1 end
end

-- What follows "12:30" when it is a time of day, not a countdown: "12:30 PM", "12:30 PST", "12:30 server time".
C.ZONES = { "pst", "pdt", "est", "edt", "cst", "cdt", "mst", "mdt", "utc", "gmt", "bst", "cet", "cest", "eet", "eest",
  "aest", "aedt", "server time", "realm time" }
local function clockAfter(rest)
  rest = rest:lower()
  if rest:find("^%s*[ap]%.?m%f[%A]") or rest:find("^%s*[ap]%.?m%.?$") then return true end
  for _, z in ipairs(C.ZONES) do
    if rest:find("^%s*" .. z .. "%f[%A]") or rest:find("^%s*" .. z .. "$") then return true end
  end
  return false
end

-- A duration at the start of s: "15:00" (minutes:seconds), "1:00:00", "15 minutes", "1 hour 30 minutes",
-- "14 Minute(s) 59 Second(s)", "2 min, 30 sec". Words after the duration end it: "15 minutes for 2 hours" is 15 minutes.
-- "11:30 PM" or "12:30 PST" is a time of day, never a duration.
function C.ParseDuration(s)
  s = str(s)
  if not s then return nil end
  s = s:gsub("^%s+", "")
  local h, m, x, e = s:match("^(%d+):(%d%d):(%d%d)()%f[%D]")
  if h then
    if clockAfter(s:sub(e)) then return nil end
    h, m, x = tonumber(h), tonumber(m), tonumber(x)
    if m < 60 and x < 60 then return h * 3600 + m * 60 + x end
    return nil
  end
  local mm, ss, e2 = s:match("^(%d+):(%d%d)()%f[%D]")
  if mm then
    if clockAfter(s:sub(e2)) then return nil end
    mm, ss = tonumber(mm), tonumber(ss)
    if ss < 60 then return mm * 60 + ss end
    return nil
  end
  local total, n, pos, seen = 0, 0, 1, {}
  while n < 3 do
    local a, e, digits, unit = s:find("^(%d+)%s*(%a+)", pos)
    if not a then break end
    local per = unitSecs(unit)
    if not per or seen[per] then break end
    seen[per] = true
    total = total + tonumber(digits) * per
    n = n + 1
    pos = e + 1
    local _, e2 = s:find("^%(s%)", pos)
    if e2 then pos = e2 + 1 end
    local _, e3 = s:find("^%s*,?%s*and%s+", pos)
    if not e3 then _, e3 = s:find("^%s*,%s*", pos) end
    if not e3 then _, e3 = s:find("^%s+", pos) end
    if not e3 then break end
    pos = e3 + 1
  end
  if n > 0 then return total end
end

C.FILLERS = { "approximately", "approx%.?", "about", "around", "roughly", "~" }
-- The first duration that follows the word "in" ("Shutdown in 15:00", "restart in approximately 15 minutes"). A clock time
-- ("at 12:30 PST") is never read as a duration.
function C.FindDuration(low)
  local pos = 1
  while true do
    local a, e = low:find("%f[%a]in%s+", pos)
    if not a then return nil end
    local rest = low:sub(e + 1)
    local changed = true
    while changed do
      changed = false
      for _, w in ipairs(C.FILLERS) do
        local _, fe = rest:find("^" .. w .. "%s*")
        if fe then rest = rest:sub(fe + 1); changed = true end
      end
    end
    local secs = C.ParseDuration(rest)
    if secs then return secs end
    pos = e + 1
  end
end

C.EXCLUDE = { "instance", "battleground", "arena", "dungeon", "raid group", "your group", "party" }

-- A system line -> nil (not a server notice), or { kind = "shutdown"|"restart", secs = n } / { cancel = true } /
-- { unknown = true } (announced, no time given). Only lines from the client's system channels come here.
function C.ParseNotice(text)
  local clean = C.Clean(text, 400)
  if not clean then return nil end
  local low = clean:lower()
  local kind
  if low:find("restart") then kind = "restart"
  elseif low:find("shut%s*down") or low:find("shutting%s+down") or low:find("maintenance") then kind = "shutdown" end
  if not kind then return nil end
  -- "This instance will shut down in 1 min" is not the server. A server or realm line that only mentions dungeons after
  -- its shutdown words ("the server will restart in 15 minutes; please finish your dungeon") still is.
  local key = math.min(low:find("restart") or 9999, low:find("shut") or 9999, low:find("maintenance") or 9999)
  local official = low:find("server", 1, true) or low:find("realm", 1, true)
  for _, w in ipairs(C.EXCLUDE) do
    local at = low:find(w, 1, true)
    if at and not (official and at > key) then return nil end
  end
  local text160 = C.Utf8Cut(clean, C.MAX_TEXT)
  if low:find("cancel") then return { kind = kind, cancel = true, text = text160 } end
  local secs = C.FindDuration(low)
  if secs then
    if secs < 1 or secs > C.MAX_LEFT then return nil end
    return { kind = kind, secs = secs, text = text160 }
  end
  -- no time: only a line that names the server counts (the yellow "urgent issue" broadcast)
  if low:find("server") or low:find("realm") then return { kind = kind, unknown = true, text = text160 } end
  return nil
end

-- The notice now running ----------------------------------------------------------------------------------------------------
function C.Active() return db and db.active or nil end
function C.Left(now)
  local a = C.Active()
  if not a or not a.deadline then return nil end
  return a.deadline - (num(now) or wallNow())
end

local listeners = {}
function C.OnChange(fn) listeners[#listeners + 1] = fn end
function C.Changed(what)
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn, what)
    if not ok and C.debug then say("error: " .. tostring(err)) end
  end
end

-- Timers: one token for everything that belongs to the running notice; a new notice, a move or a reload makes the old
-- timers do nothing.
local function schedule()
  session.token = session.token + 1
  local token = session.token
  local a = C.Active()
  if not a then return end
  local now = wallNow()
  if a.deadline then
    local left = a.deadline - now
    a.fired = type(a.fired) == "table" and a.fired or {}
    for _, mark in ipairs(C.MARKS) do
      -- a repeat that nudges the deadline by a second must not warn twice. The server repeats its line exactly on the
      -- minute ("Shutdown in 10:00"): a repeat that lands right on a mark (or a second past it) still gets that mark.
      -- A notice (or a countdown set by hand) that starts at the mark does not repeat itself with it.
      local edge = (num(a.len) and a.len > mark) and 2 or 0
      if left > mark - edge and not a.fired[mark] then after(left - mark, function() if token == session.token then C.OnMark(mark) end end) end
    end
    after(left + C.AFTER_END, function() if token == session.token then C.Finish("online") end end)
  else
    after((a.first + C.UNKNOWN_TTL) - now, function() if token == session.token then C.Finish("unknown") end end)
  end
end
C.Schedule = schedule

local function sameEpisode(e, deadline, kind)
  return e and e.deadline and deadline and e.kind == kind and math.abs(e.deadline - deadline) <= C.SAME
end

-- Moves the running notice into the log. how: online (still here after the deadline), ended (the deadline passed while
-- this client was away), cancelled, unknown (no time was ever given), dismissed (cleared by hand).
function C.Finish(how, now)
  local a = C.Active()
  if not a then return false end
  now = num(now) or wallNow()
  db.active = nil
  session.token = session.token + 1
  if me and type(me.visit) == "table" and how == "ended" then me.visit.cut = true end
  if not a.manual then
    local h = db.history
    local last = h[#h]
    local row = { kind = a.kind, first = a.first, deadline = a.deadline, len = a.len, text = a.text, moved = a.moved,
      how = how, off = a.lastOnline, back = (how == "ended") and now or nil }
    if how == "cancelled" then row.cancelled = now end
    if sameEpisode(last, row.deadline, row.kind) then
      last.first = math.min(last.first or row.first, row.first)
      last.len = math.max(last.len or 0, row.len or 0)
      last.how, last.off, last.back = row.how, row.off or last.off, row.back or last.back
    else
      h[#h + 1] = row
      while #h > C.MAX_EPISODES do table.remove(h, 1) end
    end
  end
  C.Changed("finish")
  return true
end

function C.OnNotice(n, now)
  if not db or type(n) ~= "table" then return false end
  now = num(now) or wallNow()
  local a = C.Active()
  if n.cancel then
    -- one notice can be worded both ways ("will shut down in approximately 15 minutes", then "Restart in 15:00"):
    -- a cancel of any wording this notice was given ends it
    local seen = a and type(a.seen) == "table" and a.seen[n.kind]
    if a and not a.manual and (a.kind == n.kind or seen) then C.Finish("cancelled", now); return true end
    if a and not a.manual and not a.deadline then C.Finish("cancelled", now); return true end
    return false
  end
  if a and not a.manual then
    a.seen = type(a.seen) == "table" and a.seen or {}
    a.seen[a.kind] = true
    a.seen[n.kind] = true
  end
  if n.unknown then
    if a then return false end   -- a running countdown is not replaced by a line without a time
    db.active = { kind = n.kind, first = now, text = n.text }
    schedule()
    C.Changed("notice")
    return true
  end
  local deadline = now + n.secs
  if a and not a.manual and a.deadline then
    if math.abs(deadline - a.deadline) <= C.MOVED then
      a.repeats = (a.repeats or 0) + 1
      a.last = now
      if n.kind == "restart" then a.kind = "restart" end   -- as when it moves: "restart" is the more exact word
      -- the later notices are more precise (15:00, then 10:00 ...): follow them within the tolerance
      a.deadline = deadline
      schedule()
      C.Changed("repeat")
      return true
    end
    a.moved = (a.moved or 0) + 1
    a.movedTo = deadline > a.deadline and "later" or "earlier"
    a.fired = nil   -- a new deadline: its warnings come again
    a.deadline, a.last = deadline, now
    if n.kind == "restart" then a.kind = "restart" end
    schedule()
    C.Changed("moved")
    return true
  end
  if a and not a.manual and not a.deadline then
    a.deadline, a.len, a.last = deadline, n.secs, now
    a.kind = n.kind
    a.text = n.text or a.text
    schedule()
    C.Changed("notice")
    return true
  end
  -- new (a countdown set by hand is replaced by the server's)
  db.active = { kind = n.kind, first = now, deadline = deadline, len = n.secs, text = n.text, by = session.key }
  session.closedFor = nil
  schedule()
  C.Changed("notice")
  return true
end

-- A system line from the client. Cheap rejection first: most system lines never get past the first find.
function C.OnSystemText(text)
  local s = str(text)
  if not s or #s > 600 then return false end
  local low = s:lower()
  if not (low:find("shut", 1, true) or low:find("restart", 1, true) or low:find("maintenance", 1, true)) then return false end
  local n = C.ParseNotice(s)
  if not n then return false end
  return C.OnNotice(n)
end

function C.OnMark(mark)
  if not db or not C.Active() then return end
  if C.Paused() then return end
  local left = C.Left()
  -- a mark held back (combat, the quiet seconds) whose deadline has since moved later, or that belonged to an earlier
  -- notice, is not this notice's mark yet: its own timer brings it on time
  if not left or left <= 0 or left > mark + 5 then
    if session.pendingMark == mark then session.pendingMark = nil end
    return
  end
  if inCombat() then session.pendingMark = mark; return end
  session.pendingMark = nil
  -- no sound and no chat line in the quiet seconds after login or /reload: the mark waits for them to end
  local quiet = (num(session.quietUntil) or 0) - wallNow()
  if quiet > 0 then after(quiet + 0.5, function() C.OnMark(mark) end); return end
  local a = C.Active()
  a.fired = type(a.fired) == "table" and a.fired or {}
  if a.fired[mark] then return end
  a.fired[mark] = true
  if db.opts.sound then C.PlayAlert() end
  if mark == C.REMIND and db.opts.remind then
    -- the clock has whole seconds: a mark on time can read a second short ("in 1 min" at the 2-minute mark)
    local shown = (left >= mark - 5) and math.max(left, mark) or left
    say((C.Active().kind == "restart" and "server restart" or "server shutdown") .. " in " .. C.Mins(shown) ..
      ". Logging out yourself now is the safe choice.")
  end
  C.Changed("mark")
end

function C.PlayAlert()
  local play = rawget(_G, "PlaySound")
  if type(play) ~= "function" then return false end
  local kit = rawget(_G, "SOUNDKIT")
  local id = type(kit) == "table" and not isSecret(kit) and num(kit.RAID_WARNING) or 8959
  return pcall(play, id, "Master") and true or false
end

-- A countdown you set yourself (when you saw the notice before installing, or for a planned maintenance).
function C.SetManual(minutes, now)
  minutes = num(tonumber(minutes))
  if not minutes or minutes < 1 or minutes > 240 then return false, "give the minutes left, 1 to 240" end
  local a = C.Active()
  if a and not a.manual then return false, "a server notice is already running" end
  now = num(now) or wallNow()
  minutes = math.floor(minutes)
  db.active = { kind = "shutdown", first = now, deadline = now + minutes * 60, len = minutes * 60, manual = true,
    text = "set by you" }
  session.closedFor = nil
  schedule()
  C.Changed("notice")
  return true
end

function C.Clear(now)
  local a = C.Active()
  if not a then return false end
  if a.manual then db.active = nil; session.token = session.token + 1; C.Changed("finish"); return true end
  return C.Finish("dismissed", now)
end

-- Instance visits -------------------------------------------------------------------------------------------------------------
-- Where the player is: { inside = true|false, kind = "party"|"raid"|"pvp"|..., id, name }, or nil when it cannot be read
-- (then nothing about a visit is concluded).
function C.Where()
  local isIn = rawget(_G, "IsInInstance")
  local info = rawget(_G, "GetInstanceInfo")
  if type(isIn) ~= "function" then return nil end
  local inside, itype = call(isIn)
  inside, itype = bool(inside), str(itype)
  if inside == nil and itype == nil then return nil end
  if itype == "none" or inside == false then return { inside = false } end
  if inside == nil and itype ~= "party" and itype ~= "raid" and itype ~= "pvp" and itype ~= "arena" then return nil end
  local name, itype2, _, _, _, _, _, id = call(info)
  name, id = C.Clean(name, 60), num(id)
  itype = itype or str(itype2)
  if not itype or not name then return nil end
  return { inside = true, kind = itype, id = id, name = name, key = id and tostring(id) or ("n:" .. name:lower()) }
end

local function addSample(key, name, dur)
  local r = db.runs[key]
  if not r then
    local n = 0
    for _ in pairs(db.runs) do n = n + 1 end
    if n >= C.MAX_INSTANCES then
      -- drop the instance used longest ago
      local oldK, oldT
      for k, v in pairs(db.runs) do if not oldT or (v.at or 0) < oldT then oldK, oldT = k, v.at or 0 end end
      if oldK then db.runs[oldK] = nil end
    end
    r = { n = name, s = {} }
    db.runs[key] = r
  end
  r.n = name or r.n
  r.s[#r.s + 1] = math.floor(dur)
  r.at = wallNow()
  while #r.s > C.MAX_SAMPLES do table.remove(r.s, 1) end
end

-- A visit a shutdown ended: the logged shutdown came while you were last seen inside, or within half an hour after you
-- logged out there. This also catches the shutdown that another character logged first (it logs it at its own login).
local function cutByShutdown(v, endAt)
  for _, e in ipairs(db and db.history or {}) do
    local d = num(e.deadline)
    if e.how == "ended" and d and d >= (num(v.start) or 0) and d >= endAt - C.AFTER_END and d <= endAt + C.CONTINUE then return true end
  end
  return false
end
C.CutByShutdown = cutByShutdown

local function closeVisit(v, endAt)
  if type(v) ~= "table" then return end
  endAt = num(endAt) or 0
  local dur = endAt - (num(v.start) or 0)
  if not v.cut and dur >= C.MIN_RUN and not cutByShutdown(v, endAt) and dur <= C.MAX_RUN and (v.kind == "party" or v.kind == "raid") then
    addSample(v.key, v.name, dur)
  end
end
C.CloseVisit = closeVisit

-- After every loading screen. A visit continues when you come back into the same instance soon; a relog in between makes
-- it no sample (the time away would count).
function C.OnEnterWorld(now)
  if not me then return end
  now = num(now) or wallNow()
  local w = C.Where()
  if not w then return end   -- unreadable: the visit is neither started nor ended
  local v = me.visit
  -- where a visit ends: when you left the instance (a corpse run that never came back), else now or your last sighting
  local function endOf(x) return x.out or (session.visitLive and now or x.lastSeen) end
  if w.inside and (w.kind == "party" or w.kind == "raid") then
    if type(v) == "table" and v.key == w.key and now - (v.lastSeen or v.start) <= C.CONTINUE then
      if not session.visitLive and now - (v.lastSeen or v.start) > C.GAP then v.cut = true end
      v.lastSeen, v.out = now, nil
    else
      if type(v) == "table" then closeVisit(v, endOf(v)) end
      me.visit = { key = w.key, name = w.name, kind = w.kind, start = now, lastSeen = now }
    end
    session.visitLive = true
  else
    -- released after a wipe: the graveyard is outside, but the run goes on when you run back in
    local ghost = bool(call(rawget(_G, "UnitIsDeadOrGhost"), "player"))
    if type(v) == "table" and ghost and session.visitLive and not v.out then
      v.out, v.lastSeen = now, now
    else
      if type(v) == "table" then closeVisit(v, endOf(v)) end
      me.visit = nil
      session.visitLive = false
    end
  end
  C.Changed("where")
end

-- Exact median; nil with fewer than 3 samples ("not enough data").
function C.Median(list)
  if type(list) ~= "table" then return nil, 0 end
  local s = {}
  for _, v in ipairs(list) do if num(v) and v > 0 then s[#s + 1] = v end end
  if #s < 3 then return nil, #s end
  table.sort(s)
  local m = #s
  if m % 2 == 1 then return s[(m + 1) / 2], m end
  return (s[m / 2] + s[m / 2 + 1]) / 2, m
end

function C.RunInfo(key)
  local r = db and key and db.runs[key]
  if not r then return nil, 0 end
  return C.Median(r.s)
end

-- What still fits -------------------------------------------------------------------------------------------------------------
-- Hearthstone cooldown left in seconds: 0 = ready, nil = unknown or not carried.
function C.HearthLeft()
  local count = num(call((api("C_Item", "GetItemCount")), C.HEARTH))
  if not count then return nil, "unknown" end
  if count < 1 then return nil, "none" end
  local f = api("C_Container", "GetItemCooldown") or api("C_Item", "GetItemCooldown")
  if not f then return nil, "unknown" end
  local start, dur = call(f, C.HEARTH)
  if type(start) == "table" and not isSecret(start) then start, dur = start.startTime, start.duration end
  start, dur = num(start), num(dur)
  if not start or not dur then return nil, "unknown" end
  -- a duration of 1.5 s or less is the global cooldown of a spell just cast, not the Hearthstone's own
  if start <= 0 or dur <= 1.5 then return 0 end
  local now = num(call(GetTime))
  if not now then return nil, "unknown" end
  local left = start + dur - now
  if left <= 0 then return 0 end
  return left
end

function C.Queues()
  local out = {}
  local maxF = rawget(_G, "GetMaxBattlefieldID")
  local statusF = rawget(_G, "GetBattlefieldStatus")
  if type(statusF) ~= "function" then return out end
  local n = num(call(maxF)) or 3
  if n > 10 then n = 10 end
  for i = 1, n do
    local status, map = call(statusF, i)
    status, map = str(status), C.Clean(map, 40)
    if status == "queued" or status == "confirm" then out[#out + 1] = { map = map or "a battleground", status = status } end
  end
  return out
end

function C.GroupChannel()
  local inGroup = rawget(_G, "IsInGroup")
  if type(inGroup) ~= "function" then return nil end
  local instCat = num(rawget(_G, "LE_PARTY_CATEGORY_INSTANCE")) or 2
  if bool(call(inGroup, instCat)) then return "INSTANCE_CHAT" end
  if not bool(call(inGroup)) then return nil end
  if bool(call(rawget(_G, "IsInRaid"))) then return "RAID" end
  return "PARTY"
end

local GOOD, WARN, BAD, INFO = "good", "warn", "bad", "info"
C.TONES = { GOOD, WARN, BAD, INFO }

-- Lines for the running notice, most important first: { text, tone }.
function C.Advice(now)
  now = num(now) or wallNow()
  local a = C.Active()
  local out = {}
  if not a then return out end
  local left = a.deadline and (a.deadline - now) or nil
  local leftText = left and C.Mins(left) or "an unknown time"
  -- 1. the instance you are in
  local v = me and me.visit
  local w = C.Where()
  if w and w.inside and (w.kind == "party" or w.kind == "raid") and type(v) == "table" and v.key == w.key then
    local spent = now - (v.start or now)
    local med, n = C.RunInfo(v.key)
    if med then
      local need = med - spent
      local usual = " (your usual " .. C.Dur(med) .. ", median of " .. plural(n, "visit") .. ")"
      if need <= 0 then
        out[#out + 1] = { "In " .. v.name .. " for " .. C.Dur(spent) .. ", longer than usual" .. usual .. ".", WARN }
      elseif not left then
        out[#out + 1] = { "At your usual pace " .. v.name .. " needs about " .. C.Dur(need) .. " more" .. usual .. ".", INFO }
      else
        local tone = (need > left) and BAD or (need + 120 > left) and WARN or GOOD
        out[#out + 1] = { "At your usual pace " .. v.name .. " needs about " .. C.Dur(need) .. " more; the " .. a.kind ..
          " is in " .. leftText .. usual .. ".", tone }
      end
    else
      out[#out + 1] = { "In " .. v.name .. " for " .. C.Dur(spent) .. ". Not enough data for your usual time yet (" ..
        plural(n, "past visit") .. ").", INFO }
    end
  elseif w and w.inside and (w.kind == "pvp" or w.kind == "arena") then
    out[#out + 1] = { "A battleground match ends with the " .. a.kind .. " at the latest, in " .. leftText .. ".", WARN }
  end
  -- 2. queues
  for _, q in ipairs(C.Queues()) do
    local t = (q.status == "confirm" and "Your " .. q.map .. " match is ready" or "Queued for " .. q.map)
    if left then t = t .. ": a match that starts now has at most " .. leftText .. "." else t = t .. "." end
    out[#out + 1] = { t, WARN }
  end
  -- 3. Hearthstone
  local hs = C.HearthLeft()
  if hs then
    if hs <= 0 then out[#out + 1] = { "Hearthstone: ready.", GOOD }
    elseif left and hs > left then out[#out + 1] = { "Hearthstone: ready in " .. C.Mins(hs) .. ", after the " .. a.kind .. ".", BAD }
    else out[#out + 1] = { "Hearthstone: ready in " .. C.Mins(hs) .. (left and (", before the " .. a.kind) or "") .. ".", WARN } end
  end
  -- 4. rested XP (below the level cap only)
  local level = num(call(rawget(_G, "UnitLevel"), "player"))
  local resting = bool(call(rawget(_G, "IsResting")))
  if level and level < C.LEVEL_CAP and resting ~= nil then
    if resting then out[#out + 1] = { "You are in a rested area: a good place to log out.", GOOD }
    else out[#out + 1] = { "Not in a rested area: rested XP builds faster after logging out in an inn or a city.", INFO } end
  end
  -- 5. logging out
  out[#out + 1] = { "Some players report lost progress after shutdowns: logging out yourself a minute early is the safe choice.", INFO }
  return out
end

-- The one line the bar shows: the first bad line, else the first warning, else the first line.
function C.TopAdvice(now)
  local lines = C.Advice(now)
  for _, tone in ipairs({ BAD, WARN }) do
    for _, l in ipairs(lines) do if l[2] == tone then return l end end
  end
  return lines[1]
end

function C.Headline(now)
  local a = C.Active()
  if not a then return nil end
  local what = (a.kind == "restart") and "Server restart" or "Server shutdown"
  if a.manual then what = "Shutdown (set by you)" end
  if not a.deadline then return what .. " announced, no time given" end
  local left = a.deadline - (num(now) or wallNow())
  if left <= 0 then return what .. ": the time is up" end
  return what .. " in " .. C.Clock(left)
end

-- The text the "Tell group" button sends. Plain words only: no "|", no names.
function C.GroupText(now)
  local a = C.Active()
  if not a then return nil end
  local what = (a.kind == "restart") and "Server restart" or "Server shutdown"
  if not a.deadline then return what .. " announced (no time given)." end
  local left = a.deadline - (num(now) or wallNow())
  if left <= 0 then return nil end
  return what .. " in " .. C.Mins(left) .. "."
end

-- Sends only when called from a click. Returns true when the client took the message.
function C.TellGroup(now)
  local text = C.GroupText(now)
  if not text then say("no shutdown is running."); return false end
  local a = C.Active()
  if a.manual then say("this countdown was set by you, so it is not sent as a server notice."); return false end
  local chan = C.GroupChannel()
  if not chan then say("you are not in a group."); return false end
  local ci = rawget(_G, "C_ChatInfo")
  if type(ci) == "table" and not isSecret(ci) and type(ci.InChatMessagingLockdown) == "function" and bool(call(ci.InChatMessagingLockdown)) then
    say("chat is locked during this encounter; try again after it.")
    return false
  end
  local send = api("C_ChatInfo", "SendChatMessage")
  if not send then say("this client cannot send chat from addons."); return false end
  local ok = pcall(send, text:gsub("|", ""), chan)
  if not ok then say("the message could not be sent."); return false end
  return true
end

-- Log --------------------------------------------------------------------------------------------------------------------
C.HOW_TEXT = { online = "still online after the deadline", ended = "the deadline passed while you were away",
  cancelled = "cancelled", unknown = "no time was given", dismissed = "cleared by you" }

function C.EpisodeLine(e)
  local s = dateText(e.first) .. "  " .. (e.kind == "restart" and "restart" or "shutdown")
  if e.len then s = s .. ", " .. C.Mins(e.len) .. " notice" else s = s .. ", no time given" end
  if (num(e.moved) or 0) > 0 then s = s .. ", moved " .. plural(e.moved, "time") end
  s = s .. ", " .. (C.HOW_TEXT[e.how] or "?")
  if e.how == "ended" and e.off and e.deadline then
    local d = e.deadline - e.off
    if d > 30 then s = s .. "; you logged out " .. C.Mins(d) .. " before it"
    elseif d >= -30 then s = s .. "; you were online until it" end
  end
  if e.how == "ended" and e.back and e.deadline and e.back > e.deadline then
    s = s .. "; back " .. C.Mins(e.back - e.deadline) .. " later"
  end
  return s
end

function C.Stats(now)
  now = num(now) or wallNow()
  local since = now - C.STATS_DAYS * 86400
  local lens, count, short = {}, 0, 0
  for _, e in ipairs(db and db.history or {}) do
    if (e.first or 0) >= since then
      count = count + 1
      if e.len then
        lens[#lens + 1] = e.len
        if e.len < 1800 then short = short + 1 end
      end
    end
  end
  local med, n = C.Median(lens)
  return { count = count, median = med, timed = n, short = short }
end

function C.StatsLine(now)
  local s = C.Stats(now)
  if s.count == 0 then return "No shutdown notices logged in the last " .. C.STATS_DAYS .. " days." end
  local line = plural(s.count, "notice") .. " in the last " .. C.STATS_DAYS .. " days"
  if s.median then
    line = line .. ", median warning " .. C.Mins(s.median) .. ", " .. s.short .. " of " .. s.timed .. " with under 30 min"
  else
    line = line .. " (not enough data for a typical warning)"
  end
  return line .. "."
end

function C.HistoryLines(max)
  local out = {}
  local h = db and db.history or {}
  for i = #h, 1, -1 do
    out[#out + 1] = C.EpisodeLine(h[i])
    if max and #out >= max then break end
  end
  return out
end

-- Plain text for a forum post or a ticket.
function C.CopyText(now)
  local out = { "Server shutdown notices seen by Closewise " .. C.VERSION .. " (times are local)" }
  out[#out + 1] = C.StatsLine(now)
  local a = C.Active()
  if a and not a.manual then out[#out + 1] = "Running now: " .. (C.Headline(now) or "?") .. ", first seen " .. dateText(a.first) end
  for _, l in ipairs(C.HistoryLines(C.MAX_EPISODES)) do out[#out + 1] = "- " .. l end
  return (table.concat(out, "\n"):gsub("|", "||"))
end

-- Saved variables --------------------------------------------------------------------------------------------------------------
C.DEFAULTS = { auto = true, sound = true, remind = true }

local function goodTime(t)
  t = num(t)
  if t and t > 1000000000 and t < 4000000000 then return math.floor(t) end
end
C.GoodTime = goodTime
local KINDS = { shutdown = true, restart = true }

local function cleanFired(t)
  if type(t) ~= "table" then return nil end
  local out
  for _, mark in ipairs(C.MARKS) do if t[mark] == true then out = out or {}; out[mark] = true end end
  return out
end
local function cleanActive(a)
  if type(a) ~= "table" or not KINDS[a.kind] or not goodTime(a.first) then return nil end
  local deadline = goodTime(a.deadline)
  if a.deadline ~= nil and not deadline then return nil end
  if deadline and deadline - a.first > C.MAX_LEFT + 600 then return nil end
  local len = num(a.len)
  if len and (len < 1 or len > C.MAX_LEFT) then len = nil end
  local seen
  if type(a.seen) == "table" then
    for k in pairs(KINDS) do if a.seen[k] == true then seen = seen or {}; seen[k] = true end end
  end
  return { kind = a.kind, first = goodTime(a.first), deadline = deadline, len = len and math.floor(len) or nil, seen = seen,
    text = C.Clean(a.text), manual = a.manual == true or nil, moved = num(a.moved) and math.floor(a.moved) or nil,
    movedTo = (a.movedTo == "later" or a.movedTo == "earlier") and a.movedTo or nil, repeats = num(a.repeats) and math.floor(a.repeats) or nil,
    lastOnline = goodTime(a.lastOnline), last = goodTime(a.last), by = C.Clean(a.by, 80), fired = cleanFired(a.fired) }
end
local function cleanEpisode(e)
  if type(e) ~= "table" or not KINDS[e.kind] or not goodTime(e.first) or not C.HOW_TEXT[e.how] then return nil end
  local len = num(e.len)
  if len and (len < 1 or len > C.MAX_LEFT) then len = nil end
  return { kind = e.kind, first = goodTime(e.first), deadline = goodTime(e.deadline), len = len and math.floor(len) or nil,
    text = C.Clean(e.text), moved = num(e.moved) and math.max(0, math.floor(e.moved)) or nil, how = e.how,
    off = goodTime(e.off), back = goodTime(e.back), cancelled = goodTime(e.cancelled) }
end
local function cleanRuns(r)
  if type(r) ~= "table" or type(r.s) ~= "table" then return nil end
  local out = { n = C.Clean(r.n, 60), s = {}, at = goodTime(r.at) }
  local start = math.max(1, #r.s - C.MAX_SAMPLES + 1)
  for i = start, #r.s do
    local d = num(r.s[i])
    if d and d >= C.MIN_RUN and d <= C.MAX_RUN then out.s[#out.s + 1] = math.floor(d) end
  end
  if not out.n or #out.s == 0 then return nil end
  return out
end
local function cleanVisit(v)
  if type(v) ~= "table" or type(v.key) ~= "string" or #v.key > 80 or not goodTime(v.start) then return nil end
  local name = C.Clean(v.name, 60)
  if not name or (v.kind ~= "party" and v.kind ~= "raid") then return nil end
  return { key = v.key, name = name, kind = v.kind, start = goodTime(v.start), lastSeen = goodTime(v.lastSeen) or goodTime(v.start),
    cut = v.cut == true or nil, out = goodTime(v.out) }
end

-- SetPoint throws on any other anchor name, and the bar would then never be placed
local POINTS = { TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, CENTER = true, TOPLEFT = true, TOPRIGHT = true,
  BOTTOMLEFT = true, BOTTOMRIGHT = true }
C.POINTS = POINTS

-- Builds fresh tables from whatever was saved: unknown fields are dropped, sizes are capped.
function C.Init()
  local token = (num(session.token) or 0) + 1   -- timers from before stay stale
  for k in pairs(session) do session[k] = nil end
  session.combat, session.token, session.quietUntil = false, token, 0
  local old = type(ClosewiseDB) == "table" and ClosewiseDB or {}
  local fresh = { opts = {}, history = {}, runs = {} }
  local o = type(old.opts) == "table" and old.opts or {}
  for k, v in pairs(C.DEFAULTS) do
    if type(o[k]) == "boolean" then fresh.opts[k] = o[k] else fresh.opts[k] = v end
  end
  fresh.active = cleanActive(old.active)
  if type(old.history) == "table" then
    local start = math.max(1, #old.history - C.MAX_EPISODES + 1)
    for i = start, #old.history do
      local e = cleanEpisode(old.history[i])
      if e then fresh.history[#fresh.history + 1] = e end
    end
  end
  if type(old.runs) == "table" then
    local keys = {}
    for k, r in pairs(old.runs) do if type(k) == "string" and #k <= 80 then keys[#keys + 1] = k end end
    table.sort(keys, function(x, y)
      local ax = type(old.runs[x]) == "table" and num(old.runs[x].at) or 0
      local ay = type(old.runs[y]) == "table" and num(old.runs[y].at) or 0
      if ax ~= ay then return ax > ay end
      return x < y
    end)
    local n = 0
    for _, k in ipairs(keys) do
      if n >= C.MAX_INSTANCES then break end
      local r = cleanRuns(old.runs[k])
      if r then fresh.runs[k] = r; n = n + 1 end
    end
  end
  if type(old.pos) == "table" and POINTS[old.pos.point] and num(old.pos.x) and num(old.pos.y)
    and math.abs(old.pos.x) < 5000 and math.abs(old.pos.y) < 5000 then
    local rel = POINTS[old.pos.rel] and old.pos.rel or old.pos.point
    fresh.pos = { point = old.pos.point, rel = rel, x = old.pos.x, y = old.pos.y }
  end
  ClosewiseDB = fresh
  db = fresh
  local oldMe = type(ClosewiseCharDB) == "table" and ClosewiseCharDB or {}
  ClosewiseCharDB = { paused = oldMe.paused == true or nil, visit = cleanVisit(oldMe.visit) }
  me = ClosewiseCharDB
  C.db, C.me = db, me
end

-- At login: a notice that ran out while this client was away goes into the log; one still running is picked up again.
function C.Resume(now)
  now = num(now) or wallNow()
  local a = C.Active()
  if not a then return end
  if a.deadline and a.deadline <= now then
    C.Finish(a.manual and "dismissed" or "ended", now)
  elseif not a.deadline and now - a.first >= C.UNKNOWN_TTL then
    C.Finish("unknown", now)
  else
    schedule()
    C.Changed("resume")
  end
end

function C.SetPaused(p)
  me.paused = p and true or nil
  if p then say("paused on this character: nothing shows on its own. /closing on to resume.")
  else say("on.") end
  C.Changed("paused")
end

function C.OnCombat(on)
  session.combat = on
  if not on and session.pendingMark then
    local mark = session.pendingMark
    session.pendingMark = nil
    C.OnMark(mark)
  end
  C.Changed("combat")
end

-- Slash ------------------------------------------------------------------------------------------------------------------------
C.HELP = {
  "/closing - the window: the running shutdown notice, what still fits, and the log",
  "/closing set <minutes> - start a countdown yourself   /closing clear - drop the running countdown",
  "/closing tell - tell your group how long is left (party, raid or instance chat)",
  "/closing history - the last notices   /closing copy - the log as text for a forum post or a ticket",
  "/closing auto on|off - show the countdown bar on its own when a notice comes",
  "/closing sound on|off - a sound at 10, 5, 2 and 1 minute   /closing remind on|off - the 2-minute reminder",
  "/closing reset - move the bar back   /closing forget - clear the log (asks to confirm)",
  "/closing status   /closing test - a sample   /closing off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function C.StatusLine(now)
  local parts = { "v" .. C.VERSION, C.Paused() and "paused on this character" or "on" }
  parts[#parts + 1] = C.Active() and (C.Headline(now) or "?") or "no notice running"
  parts[#parts + 1] = "bar " .. (db.opts.auto and "on" or "off")
  parts[#parts + 1] = "sound " .. (db.opts.sound and "on" or "off")
  parts[#parts + 1] = "reminder " .. (db.opts.remind and "on" or "off")
  parts[#parts + 1] = plural(#db.history, "notice") .. " logged"
  local n = 0
  for _ in pairs(db.runs) do n = n + 1 end
  parts[#parts + 1] = plural(n, "instance") .. " timed"
  return table.concat(parts, ", ")
end

function C.SampleLines()
  return {
    "Server shutdown in 12:34",
    "  At your usual pace Sunken Temple needs about 33 min more; the shutdown is in 12 min (your usual 55 min, median of 5 visits).",
    "  Hearthstone: ready in 25 min, after the shutdown.",
    "  You are in a rested area: a good place to log out.",
  }
end

function C.Slash(input)
  if not me or not db then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then C.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then C.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(C.HELP) do say(l) end
  elseif cmd == "status" then say(C.StatusLine())
  elseif cmd == "test" then
    say("sample (nothing is read or stored):")
    for _, l in ipairs(C.SampleLines()) do say(l) end
  elseif C.Paused() then say("paused - /closing on to resume")
  elseif cmd == "" or cmd == "show" then
    if C.Toggle then C.Toggle() else say(C.Headline() or "no shutdown notice is running.") end
  elseif cmd == "set" then
    local ok, why = C.SetManual(arg)
    say(ok and ("countdown set: " .. C.Headline() .. ".") or ("not set: " .. why .. "."))
  elseif cmd == "clear" or cmd == "cancel" then
    say(C.Clear() and "countdown cleared." or "no countdown is running.")
  elseif cmd == "tell" then C.TellGroup()
  elseif cmd == "history" then
    local lines = C.HistoryLines(10)
    say(C.StatsLine())
    for _, l in ipairs(lines) do say("  " .. l) end
  elseif cmd == "copy" then
    if C.ShowCopy and not inCombat() then C.ShowCopy() else say("after combat.") end
  elseif cmd == "auto" or cmd == "sound" or cmd == "remind" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    local label = cmd == "auto" and "countdown bar on its own" or cmd == "sound" and "sound" or "2-minute reminder"
    say(label .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    C.Changed("opts")
  elseif cmd == "reset" then
    db.pos = nil
    C.Changed("pos")
    say("bar position reset.")
  elseif cmd == "forget" then
    local now = wallNow()
    if larg == "confirm" and session.forgetAt and now - session.forgetAt <= 60 and now >= session.forgetAt then
      session.forgetAt = nil
      db.history = {}
      say("log cleared.")
      C.Changed("data")
    else
      session.forgetAt = now
      say("this clears the log of " .. plural(#db.history, "notice") .. " (your instance times stay). Type /closing forget confirm within a minute.")
    end
  else
    for _, l in ipairs(C.HELP) do say(l) end
  end
end

-- "/closing" only if no other addon uses it; "/closewise" always.
function C.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "CLOSEWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function C.RegisterSlash(claim)
  SLASH_CLOSEWISE1 = "/closewise"
  if claim and SLASH_CLOSEWISE2 == nil and not C.SlashTaken("/closing") then SLASH_CLOSEWISE2 = "/closing" end
  SlashCmdList.CLOSEWISE = C.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
C.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED", "CHAT_MSG_SYSTEM", "SYSMSG", "UPDATE_BATTLEFIELD_STATUS", "BAG_UPDATE_COOLDOWN",
  "PLAYER_UPDATE_RESTING", "GROUP_ROSTER_UPDATE" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

C.STATE_EVENTS = { UPDATE_BATTLEFIELD_STATUS = true, BAG_UPDATE_COOLDOWN = true, PLAYER_UPDATE_RESTING = true,
  GROUP_ROSTER_UPDATE = true }

function C.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Closewise" then return end
    C.Init()
    C.RegisterSlash()
    if C.InitUI then C.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true; C.Changed("combat"); return end
  if event == "PLAYER_REGEN_ENABLED" then C.OnCombat(false); return end
  if event == "CHAT_MSG_SYSTEM" or event == "SYSMSG" then C.OnSystemText((...)); return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and call(InCombatLockdown)) and true or false
    local name = str(call(rawget(_G, "UnitName"), "player"))
    local realm = str(call(rawget(_G, "GetNormalizedRealmName"))) or str(call(rawget(_G, "GetRealmName")))
    session.key = name and (realm and (name .. "-" .. realm:gsub("%s", "")) or name) or nil
    session.quietUntil = wallNow() + C.QUIET
    C.RegisterSlash(true)   -- every addon is loaded now: claim /closing if it is still free
    C.Resume()   -- a running notice shows its bar once the quiet seconds are over (the UI asks for that timer)
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then C.OnEnterWorld(); return end
  if event == "PLAYER_LOGOUT" then
    local now = wallNow()
    local a = C.Active()
    if a then a.lastOnline = now end
    if type(me.visit) == "table" then me.visit.lastSeen = now end
    return
  end
  if C.STATE_EVENTS[event] then C.Changed("state") end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(C.OnEvent, ...)
  if not ok and C.debug then say("error: " .. tostring(err)) end
end)
