-- Levelling (from Ding Diary, Breather and Campwise): XP per hour and time to the next level, a page per level that
-- becomes a card at every level up (time, quest and other XP, deaths, gold, zones, fastest and slowest levels), the
-- share of play spent fighting and recovering, and the rested state with time to full rested at logout.
-- Level-60 aware: no XP lines at the realm's cap, whatever the client's own cap is.
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, call, api = EW.str, EW.num, EW.call, EW.api

local M = EW:RegisterModule({ id = "level", name = "Levelling", tab = "level", order = 10,
  standalone = { "DingDiary", "Breather", "Campwise" } })
if not M then return end
M.RATE = 0.05 / (8 * 3600)    -- rested: share of a level per second in an inn or city
M.CAP = 1.5                   -- rested experience caps at one and a half levels
M.OUTSIDE = 4                 -- four times slower outside an inn or city
M.FULL = 0.95                 -- health and mana above this share count as full
M.XP_WINDOW = 3600            -- XP gains looked at for the rate
M.MIN_SAMPLES = 3             -- fewer XP gains than this: not enough data
M.MIN_SPAN = 60               -- and at least this many seconds between the first gain and now
M.MAX_HISTORY = 60            -- finished level pages kept
M.MAX_ZONES = 6
M.RESUME = 600                -- a /reload or relog within 10 minutes continues the same session
M.MIN_SHARE = 300             -- seconds of play before the fight / rest split is shown
M.FIGHT_MAX = 900             -- one fight counts at most this long
M.BREATHER_MAX = 180          -- one recovery counts at most this long
M.CHECK = 2                   -- seconds between checks while recovering (only then)

local S = EW.S
local session = {}
M.session = session

local function unitNum(f, ...)
  local v = call(api(nil, f), ...)
  return num(v)
end

-- Level and cap ------------------------------------------------------------------------------------------------------
function M.MaxLevel()
  local m = num(call(api(nil, "GetMaxPlayerLevel")))
  return math.min(m or EW.MAX_LEVEL, EW.MAX_LEVEL)
end

function M.Level() return session.knownLevel or unitNum("UnitLevel", "player") or 1 end

function M.AtCap(level)
  level = level or M.Level()
  if level >= M.MaxLevel() then return true end
  local f = api("GameRulesUtil", "IsPlayerAtEffectiveMaxLevel")
  if f then local r = call(f); if r == true then return true end end
  return call(api(nil, "IsXPUserDisabled")) == true
end

-- Pages (Ding Diary) -------------------------------------------------------------------------------------------------
local function newPage(level)
  return { level = level, started = EW.Wall(), played = 0, xp = 0, questXP = 0, quests = 0, deaths = 0, gold = 0, zones = {} }
end

-- The current page. At login a page for an earlier level is closed as partly recorded (you levelled while the
-- module was off); page.level == level - 1 means a level up is being handled right now and is kept.
function M.Page(atLogin)
  local p = M.p
  local level = unitNum("UnitLevel", "player") or 1
  if session.knownLevel and session.knownLevel > level then level = session.knownLevel end
  if not p.page then p.page = newPage(level) end
  if atLogin and p.page.level < level then
    local old = p.page
    if old.played > 0 or old.xp > 0 or old.quests > 0 then
      old.partial = true
      old.finished = old.finished or EW.Wall()
      M.AddHistory(old)
    end
    p.page = newPage(level); p.page.partial = true
  end
  if p.page.level ~= level and p.page.level ~= level - 1 then
    p.page = newPage(level); p.page.partial = true
  end
  return p.page
end

function M.AddHistory(page)
  local h = M.p.history
  h[#h + 1] = page
  while #h > M.MAX_HISTORY do table.remove(h, 1) end
end

-- Active play time since the last call goes to the page and the session.
function M.Touch()
  local active = EW:ActiveTime()
  local dt = active - (session.lastActive or active)
  session.lastActive = active
  if dt > 0 then
    M.Page().played = M.Page().played + dt
    M.p.session.played = M.p.session.played + dt
    M.p.session.seen = EW.Wall()
  end
end

function M.AddZone(zone)
  zone = str(zone)
  if not zone then return end
  local z = M.Page().zones
  for _, n in ipairs(z) do if n == zone then return end end
  if #z < M.MAX_ZONES then z[#z + 1] = EW.Cut(zone, 60) end
end

function M.Snapshot()
  session.lastXP, session.lastMax = unitNum("UnitXP", "player"), unitNum("UnitXPMax", "player")
  session.lastMoney = num(call(api(nil, "GetMoney")))
end

-- XP: the page gets every gain; the rate keeps the gains of the last hour. A bar that wraps before the level-up
-- event is handled gives the rest of the bar to this page and the overflow to the next.
function M.OnXP()
  local xp, max = unitNum("UnitXP", "player"), unitNum("UnitXPMax", "player")
  if not xp then return end
  local p = M.Page()
  local last, lastMax = session.lastXP, session.lastMax
  local gain = 0
  if last and xp > last then
    gain = xp - last
    p.xp = p.xp + gain
  elseif last and xp < last then
    local rest = math.max(0, (lastMax or last) - last)
    p.xp = p.xp + rest
    session.pendingNew = xp
    gain = rest + xp
    session.lastXP = lastMax
    M.Sample(gain)
    return
  end
  session.lastXP, session.lastMax = xp, max or lastMax
  M.Sample(gain)
end

function M.Sample(gain)
  if not gain or gain <= 0 then return end
  local xs = session.xs
  xs[#xs + 1] = { t = EW.Now(), d = gain }
  while #xs > 500 do table.remove(xs, 1) end
end

-- XP per hour over the last hour, or nil and the number of gains when there is not enough data.
function M.Rate(now)
  now = now or EW.Now()
  local keep = {}
  for _, s in ipairs(session.xs) do if now - s.t <= M.XP_WINDOW then keep[#keep + 1] = s end end
  session.xs = keep
  if #keep < M.MIN_SAMPLES then return nil, #keep end
  local span = now - keep[1].t
  if span < M.MIN_SPAN then return nil, #keep end
  -- the first gain was earned before the span starts: only the gains after it count
  local used = 0
  for i = 2, #keep do used = used + keep[i].d end
  local rate = used / span * 3600
  if not (rate > 0) then return nil, #keep end
  return rate, #keep
end

-- Seconds to the next level at the current rate, or nil.
function M.ToLevel(now)
  if M.AtCap() then return nil end
  local rate = M.Rate(now)
  local xp, max = unitNum("UnitXP", "player"), unitNum("UnitXPMax", "player")
  if not rate or not xp or not max or max <= 0 then return nil end
  return math.max(0, max - xp) / rate * 3600
end

function M.OnMoney()
  local m = num(call(api(nil, "GetMoney")))
  if not m then return end
  if session.lastMoney and m > session.lastMoney then M.Page().gold = M.Page().gold + (m - session.lastMoney) end
  session.lastMoney = m
end

function M.OnQuest(xpReward)
  local p = M.Page()
  p.quests = p.quests + 1
  local x = num(xpReward)
  if x and x > 0 then p.questXP = p.questXP + x end
end

local function questShare(p)
  if not p.xp or p.xp <= 0 then return 0 end
  return math.min(p.questXP or 0, p.xp) / p.xp
end
M.QuestShare = questShare

-- Fastest and slowest among fully recorded levels.
function M.Records()
  local fastest, slowest
  for _, h in ipairs(M.p.history) do
    if not h.partial and h.played > 0 then
      if not fastest or h.played < fastest.played then fastest = h end
      if not slowest or h.played > slowest.played then slowest = h end
    end
  end
  return fastest, slowest
end

function M.FullCount()
  local n = 0
  for _, h in ipairs(M.p.history) do if not h.partial then n = n + 1 end end
  return n
end

-- One line for a finished page.
function M.CardLine(p)
  local parts = { string.format("Level %d in %s%s", p.level + 1, EW.Span(p.played), p.partial and " (partly recorded)" or "") }
  if p.xp > 0 then
    parts[#parts + 1] = string.format("%d%% of XP from quests (%s)", math.floor(questShare(p) * 100 + 0.5), EW.Plural(p.quests, "quest"))
  else
    parts[#parts + 1] = EW.Plural(p.quests, "quest") .. " turned in"
  end
  parts[#parts + 1] = p.deaths == 0 and "no deaths" or EW.Plural(p.deaths, "death")
  if p.gold > 0 then parts[#parts + 1] = "+" .. EW.Money(p.gold) end
  local line = table.concat(parts, ", ")
  if not p.partial and M.FullCount() >= 3 then
    local fastest, slowest = M.Records()
    if fastest == p then line = line .. ". Your fastest level so far!"
    elseif slowest == p then line = line .. ". Your slowest level so far." end
  end
  return line
end

function M.OnLevelUp(newLevel)
  session.knownLevel = newLevel
  M.Touch()
  local p = M.Page()
  if p.level ~= newLevel - 1 then p.level = newLevel - 1; p.partial = true end
  -- the rest of the bar belongs to the level just finished
  local last, lastMax = session.lastXP, session.lastMax
  -- (level-up event before the XP update: that part of the gain also counts for XP per hour)
  if last and lastMax and last < lastMax then p.xp = p.xp + (lastMax - last); M.Sample(lastMax - last) end
  p.finished = EW.Wall()
  M.AddHistory(p)
  local np = newPage(newLevel)
  np.xp = session.pendingNew or 0
  -- quest XP past the end of the bar went into the new level
  if p.questXP > p.xp then
    np.questXP = math.min(p.questXP - p.xp, np.xp)
    p.questXP = p.xp
  end
  M.p.page = np
  session.lastXP, session.lastMax = session.pendingNew or 0, unitNum("UnitXPMax", "player") or lastMax
  session.pendingNew = nil
  M.AddZone(call(api(nil, "GetZoneText")))
  EW:Notify("level", "ding", M.CardLine(p))
  EW:Changed("level")
end

-- Fight and rest (Breather) --------------------------------------------------------------------------------------------
local Unknown = {}
local function known(v) if EW.isSecret(v) then error(Unknown, 0) end return v end
local function below(cur, max) return type(cur) == "number" and type(max) == "number" and max > 0 and cur < max * M.FULL end

-- true when health or mana is below full; nil when it cannot be read (a hidden value).
function M.Hurt()
  local ok, r = pcall(function()
    local hp = below(known(UnitHealth("player")), known(UnitHealthMax("player")))
    local ptype = UnitPowerType and known(UnitPowerType("player")) or 0
    local mana = ptype == 0 and below(known(UnitPower("player", 0)), known(UnitPowerMax("player", 0)))
    return (hp or mana) and true or false
  end)
  if ok then return r end
  return nil
end

function M.Moving()
  local s = num(call(api(nil, "GetUnitSpeed"), "player"))
  return s ~= nil and s > 0
end

function M.FightStart()
  M.Touch()
  if session.recoverAt then M.EndBreather() end
  session.fightAt = EW.Now()
end

function M.FightEnd()
  M.Touch()
  local s = M.p.session
  if session.fightAt then
    s.fight = s.fight + math.min(M.FIGHT_MAX, math.max(0, EW.Now() - session.fightAt))
    s.fights = s.fights + 1
  end
  session.fightAt = nil
  if M.Hurt() == true then
    session.recoverAt = EW.Now()
    EW:After("level:recover", M.CHECK, M.CheckBreather)
  end
end

-- While recovering only: ends when health and mana are full, you move, die, fight or after BREATHER_MAX.
function M.CheckBreather()
  if not session.recoverAt then return end
  if EW:InCombat() then return end
  local dead = call(api(nil, "UnitIsDeadOrGhost"), "player")
  local hurt = M.Hurt()
  if dead == true or hurt ~= true or M.Moving() or EW.Now() - session.recoverAt >= M.BREATHER_MAX then
    M.EndBreather()
    return
  end
  EW:After("level:recover", M.CHECK, M.CheckBreather)
end

function M.EndBreather()
  if not session.recoverAt then return end
  local d = math.min(M.BREATHER_MAX, math.max(0, EW.Now() - session.recoverAt))
  local s = M.p.session
  s.recover = s.recover + d
  if d > 0 then s.recovers = s.recovers + 1 end
  session.recoverAt = nil
  EW:Cancel("level:recover")
end

-- "52 min: fighting 38%, recovering 21%", or nil when under MIN_SHARE seconds of play.
function M.Split(s)
  s = s or M.p.session
  local total = math.max(s.played, s.fight + s.recover)
  if total < M.MIN_SHARE then return nil end
  local function pct(v) return math.floor(v / total * 100 + 0.5) end
  return string.format("%d min: fighting %d%%, recovering %d%%", math.floor(total / 60 + 0.5), pct(s.fight), pct(s.recover))
end

function M.AvgBreather(s)
  s = s or M.p.session
  if s.recovers < M.MIN_SAMPLES then return nil end
  return math.floor(s.recover / s.recovers + 0.5)
end

local function newSession() return { start = EW.Wall(), seen = EW.Wall(), played = 0, fight = 0, recover = 0, fights = 0, recovers = 0 } end

-- Rested (Campwise) ------------------------------------------------------------------------------------------------------
-- Percent of the cap now, seconds to full in an inn or city, seconds to full outside. nil at the cap or unreadable.
function M.Rested()
  if M.AtCap() then return nil end
  local max = unitNum("UnitXPMax", "player")
  if not max or max <= 0 then return nil end
  local raw = call(api(nil, "GetXPExhaustion"))
  if EW.isSecret(raw) then return nil end
  local rested = num(raw) or 0     -- the game gives nil when nothing is rested
  local cap = max * M.CAP
  local missing = math.max(0, cap - rested)
  local inside = missing / (max * M.RATE)
  return math.min(100, math.floor(rested / cap * 100 + 0.5)), inside, inside * M.OUTSIDE
end

local function days(s)
  s = math.max(0, s)
  if s >= 86400 then
    local d = s / 86400
    return d >= 10 and string.format("%d days", math.floor(d + 0.5)) or string.format("%.1f days", d)
  end
  return EW.Plural(math.max(1, math.floor(s / 3600 + 0.5)), "hour")
end
M.Days = days

function M.RestedText()
  local pct, inside, outside = M.Rested()
  if not pct then return nil end
  if pct >= 100 then return "Rested experience is full." end
  if call(api(nil, "IsResting")) == true then
    return string.format("Resting here (inn or city): rested %d%% of full, full in about %s.", pct, days(inside))
  end
  return string.format("Not in an inn or city: rested %d%%, full in about %s here, %s in an inn.", pct, days(outside), days(inside))
end

-- Snapshot for the Alts view: rested XP when last seen, and whether the character rests in an inn or city.
function M.SaveRested()
  if not M.c then return end
  local max = unitNum("UnitXPMax", "player")
  local raw = call(api(nil, "GetXPExhaustion"))
  if EW.isSecret(raw) or not max then return end
  M.c.rested = { at = EW.Wall(), xp = math.floor(num(raw) or 0), max = math.floor(max), level = M.Level(),
    resting = call(api(nil, "IsResting")) == true or nil, cap = M.AtCap() or nil }
end

-- Estimated rested XP of a snapshot at wall time now (for other characters): the snapshot plus what resting added.
-- Returns xp, percent of the cap; nil without a snapshot. Always an estimate.
function M.EstimateRested(r, now)
  if type(r) ~= "table" or not r.max or r.max <= 0 or r.cap then return nil end
  local dt = math.max(0, (now or EW.Wall()) - (r.at or 0))
  local gain = M.RATE * r.max * dt / (r.resting and 1 or M.OUTSIDE)
  local cap = r.max * M.CAP
  local xp = math.min(cap, (r.xp or 0) + gain)
  return xp, math.floor(xp / cap * 100 + 0.5)
end

-- Saved data ------------------------------------------------------------------------------------------------------------
local function cleanPage(v, partialOnly)
  if type(v) ~= "table" then return nil end
  local level = S.int(v.level, 1, 100)
  if not level then return nil end
  local p = newPage(level)
  p.started, p.finished = S.time(v.started) or p.started, S.time(v.finished)
  p.played, p.xp, p.questXP = S.num(v.played, 0, 1e8) or 0, S.int(v.xp, 0, 1e9) or 0, S.int(v.questXP, 0, 1e9) or 0
  p.quests, p.deaths, p.gold = S.int(v.quests, 0, 1e5) or 0, S.int(v.deaths, 0, 1e5) or 0, S.int(v.gold, 0, 1e12) or 0
  p.partial = S.bool(v.partial)
  p.zones = S.list(v.zones, M.MAX_ZONES, function(z) return S.str(z, 60) end)
  return p
end

function M:Sanitize(kind, old)
  old = old or {}
  if kind == "private" then
    local out = { page = cleanPage(old.page), history = {} }
    local h = type(old.history) == "table" and old.history or {}
    local first = math.max(1, #h - M.MAX_HISTORY + 1)
    for i = first, #h do local p = cleanPage(h[i]); if p then out.history[#out.history + 1] = p end end
    local s = type(old.session) == "table" and old.session or {}
    out.session = { start = S.time(s.start) or EW.Wall(), seen = S.time(s.seen) or 0, played = S.num(s.played, 0, 1e8) or 0,
      fight = S.num(s.fight, 0, 1e8) or 0, recover = S.num(s.recover, 0, 1e8) or 0, fights = S.int(s.fights, 0, 1e6) or 0,
      recovers = S.int(s.recovers, 0, 1e6) or 0 }
    if type(old.last) == "table" then
      local l = old.last
      out.last = { start = S.time(l.start), played = S.num(l.played, 0, 1e8) or 0, fight = S.num(l.fight, 0, 1e8) or 0,
        recover = S.num(l.recover, 0, 1e8) or 0, fights = S.int(l.fights, 0, 1e6) or 0, recovers = S.int(l.recovers, 0, 1e6) or 0 }
    end
    return out
  elseif kind == "char" then
    local r = type(old.rested) == "table" and old.rested or nil
    if r and S.time(r.at) and S.int(r.max, 1, 1e8) then
      return { rested = { at = S.time(r.at), xp = S.int(r.xp, 0, 1e9) or 0, max = S.int(r.max, 1, 1e8), level = S.int(r.level, 1, 100),
        resting = S.bool(r.resting), cap = S.bool(r.cap) } }
    end
    return {}
  end
  return {}
end

-- Lifecycle and events ------------------------------------------------------------------------------------------------
function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  session.xs = {}
  -- a session seen more than RESUME seconds ago is over: it becomes "last session"
  local s = M.p.session
  if EW.Wall() - (s.seen or 0) > M.RESUME then
    if s.played >= M.MIN_SHARE then M.p.last = s end
    M.p.session = newSession()
  end
  EW:On("PLAYER_XP_UPDATE", M, function() M.Touch(); M.OnXP(); EW:Changed("level") end)
  EW:On("PLAYER_LEVEL_UP", M, function(_, _, level)
    -- a level up is never skipped: a hidden level is asked from the game
    if EW.isSecret(level) or type(level) ~= "number" then level = unitNum("UnitLevel", "player") end
    if level then M.OnLevelUp(level) end
  end, true)
  EW:On("PLAYER_MONEY", M, function() M.Touch(); M.OnMoney() end)
  EW:On("QUEST_TURNED_IN", M, function(_, _, _, xp) M.Touch(); M.OnQuest(xp) end)
  EW:On("PLAYER_DEAD", M, function() M.Touch(); M.Page().deaths = M.Page().deaths + 1; M.EndBreather() end)
  local function zone() M.Touch(); M.AddZone(call(api(nil, "GetZoneText"))) end
  EW:On("ZONE_CHANGED_NEW_AREA", M, zone)
  EW:On("PLAYER_ENTERING_WORLD", M, zone)
  EW:On("PLAYER_REGEN_DISABLED", M, function() M.FightStart() end)
  EW:On("PLAYER_REGEN_ENABLED", M, function() M.FightEnd() end)
  local function camp() local t = M.RestedText(); if t then EW:Notify("level", "camp", t, "high") end; M.SaveRested() end
  EW:On("PLAYER_CAMPING", M, camp)
  EW:On("PLAYER_QUITING", M, camp)
  EW:On("PLAYER_LOGOUT", M, function() M.Touch(); M.SaveRested() end)
  EW:On("UPDATE_EXHAUSTION", M, function() M.SaveRested() end)
  EW:On("PLAYER_UPDATE_RESTING", M, function() M.SaveRested() end)
end

function M:OnEnable()
  M.Page(true)
  M.Snapshot()
  session.lastActive = EW:ActiveTime()
  M.SaveRested()
end

function M:OnDisable()
  M.EndBreather()
  session.fightAt = nil
end

-- Summary, window, slash ---------------------------------------------------------------------------------------------
function M.RateText()
  local rate, n = M.Rate()
  if not rate then
    return string.format("XP per hour: not enough data yet (%s, %d needed)", EW.Plural(n or 0, "XP gain"), M.MIN_SAMPLES)
  end
  local left = M.ToLevel()
  return string.format("%s XP per hour%s", EW.Thousands(rate), left and (", next level in about " .. EW.Span(left)) or "")
end

function M:Summary()
  if M.AtCap() then return nil end
  local parts = { M.RateText() }
  local pct = M.Rested()
  if pct and pct > 0 then parts[#parts + 1] = "rested " .. pct .. "%" end
  return "Levelling: " .. table.concat(parts, "; ")
end

function M:Render(v)
  M.Touch()
  local p = M.Page()
  if M.AtCap() then
    v:Line("Level " .. M.Level() .. ": the cap on this realm, no XP to track.")
  else
    v:Line(string.format("Level %d so far: %s, %s, %s, +%s", p.level, EW.Span(p.played), EW.Plural(p.quests, "quest"),
      EW.Plural(p.deaths, "death"), EW.Money(p.gold)))
    v:Line(M.RateText() .. ".")
    v:Line(M.RestedText() or "Rested: not readable right now.")
  end
  local split = M.Split()
  local s = M.p.session
  if split then
    local avg = M.AvgBreather()
    v:Line("This session, " .. split .. "; " .. EW.Plural(s.fights, "fight") .. (avg and (", about " .. avg .. "s of rest after each") or "") .. ".")
  else
    v:Muted("Fighting and resting: not enough data yet (needs " .. math.floor(M.MIN_SHARE / 60) .. " minutes of play).")
  end
  local last = M.p.last and M.Split(M.p.last)
  if last then v:Muted("Last session, " .. last .. ".") end
  local h = M.p.history
  if #h > 0 then
    v:Blank()
    v:Header("Your levels")
    local fastest, slowest = M.Records()
    local enough = M.FullCount() >= 3
    for i = #h, math.max(1, #h - 14), -1 do
      local e = h[i]
      local mark = (enough and e == fastest and "  |cff60ff80fastest|r") or (enough and e == slowest and "  |cffff9060slowest|r") or ""
      v:Line(M.CardLine(e) .. mark)
    end
  end
end

M.HELP = { "/ew level - XP per hour, time to level, rested and this session   /ew level last - the last level's card" }

function M:Slash(arg)
  arg = (arg or ""):lower()
  if arg == "last" then
    local h = M.p.history
    EW:Say(#h > 0 and M.CardLine(h[#h]) or "no level finished yet.")
  elseif arg == "" then
    M.Touch()
    if M.AtCap() then EW:Say("level " .. M.Level() .. ": the cap, no XP to track.") else
      EW:Say(M.RateText() .. ".")
      EW:Say(M.RestedText() or "rested: not readable right now.")
    end
    local split = M.Split()
    EW:Say(split and ("This session, " .. split .. ".") or "Fighting and resting: not enough data yet.")
  else
    for _, l in ipairs(M.HELP) do EW:Say(l) end
  end
end
