-- Depthwise: can your guild field its raids?
-- On WoW: Forever the raids are fixed at 10 (Barrow Deeps), 20 (Hyjal) and 40 (Onyxia) players, and most guilds are
-- still levelling. A guild leader wants to know three things: how many raid teams can we fill now, when can we fill the
-- next one, and which roles should we recruit. Depthwise answers them from the guild roster alone:
-- * Counts the members at 60 who were online recently, as players (alts linked to their main) and as characters.
-- * Roles come from what members declared (public or officer note words like "tank" or "healer", or /depth role);
--   undeclared hybrids are counted as "could" by class, and both counts are shown.
-- * How many 10, 20 and 40 player teams fit, with the tank and healer minimums you set (exact assignment check).
-- * When the next team fits, at the pace each member has levelled while you watched (a range, never a promise).
-- * What is missing for your goal (for example 1 x 40) now and counting members close to 60, and a recruitment line
--   you can copy.
-- Read-only: it reads the guild roster. It sends nothing, posts nothing, changes no notes or ranks, has no combat code.
Depthwise = {}
local M = Depthwise
M.VERSION = "0.1.1"
M.CAP = 60                  -- the Forever level cap, whatever GetMaxPlayerLevel says
M.SIZES = { 10, 20, 40 }
M.RAIDS = { [10] = "Barrow Deeps", [20] = "Hyjal", [40] = "Onyxia" }
-- Rule-of-thumb minimums; every guild sets its own with /depth need.
M.NEED = { [10] = { t = 2, h = 3 }, [20] = { t = 3, h = 5 }, [40] = { t = 4, h = 10 } }
M.DAY = 86400
M.SAMPLE_EVERY = 6 * 3600   -- a level sample per member at most this often (and on every level change)
M.WINDOW = 14 * 86400       -- pace is measured over this many days
M.MIN_SAMPLES = 3
M.MIN_SPAN = 2 * 86400
M.STALL = 3 * 86400         -- no level for this long while active: "no level in N days", no forecast
M.HORIZON = 120             -- days; later than this is "not within 4 months"
M.SOON = 14                 -- days; "counting members close to 60"
M.KEEP_SAMPLES = 30
M.KEEP_DAYS = 30
M.FORGET_GONE = 60 * 86400  -- members not in the roster for this long are forgotten
M.GONE_GRACE = 600          -- seconds between the two complete reads that must both miss a member
M.MAX_GUILDS = 10
M.MAX_MEMBERS = 1200
M.SCAN_GAP = 30             -- seconds between roster reads while the window is open
M.IDLE_GAP = 300            -- seconds between roster reads otherwise
M.REQUEST_GAP = 30          -- seconds between roster requests
M.LOGIN_REQUEST = 15        -- seconds after login before the first roster request
M.T, M.H, M.D = 1, 2, 4

-- Classic experience needed for each level (level L to L+1). Forever has not published its own table; the curve is only
-- used as a weight (how much a level near 60 counts against one at 30), and your own characters correct it per level.
M.XP = { 400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000, 17700,
  19400, 21300, 23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600,
  62800, 67100, 71600, 76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100,
  141200, 147500, 153900, 160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800 }

-- What each class can do in a raid. A declared role outside this list is ignored; an unknown class may do anything.
M.CLASS_ROLES = { WARRIOR = 5, PALADIN = 7, DRUID = 7, SHAMAN = 6, PRIEST = 6, MAGE = 4, WARLOCK = 4, ROGUE = 4, HUNTER = 4 }
M.CLASS_NAMES = { WARRIOR = "Warrior", PALADIN = "Paladin", DRUID = "Druid", SHAMAN = "Shaman", PRIEST = "Priest",
  MAGE = "Mage", WARLOCK = "Warlock", ROGUE = "Rogue", HUNTER = "Hunter" }
M.CLASS_ORDER = { "WARRIOR", "PALADIN", "DRUID", "SHAMAN", "PRIEST", "MAGE", "WARLOCK", "ROGUE", "HUNTER" }
-- Note words. "feral" is left out on purpose: it is a tank or a cat.
M.ROLE_WORDS = {
  tank = 1, tanks = 1, tanking = 1, mt = 1, ot = 1, offtank = 1, prot = 1, protection = 1, bear = 1,
  heal = 2, heals = 2, healer = 2, healing = 2, holy = 2, resto = 2, restoration = 2, disc = 2, discipline = 2,
  dps = 4, rdps = 4, mdps = 4, ret = 4, retribution = 4, arms = 4, fury = 4, cat = 4, shadow = 4, spriest = 4,
  boomkin = 4, moonkin = 4, balance = 4, enh = 4, enhance = 4, enhancement = 4, ele = 4, elemental = 4,
  caster = 4, melee = 4, ranged = 4,
}
M.ROLE_NAMES = { t = 1, tank = 1, h = 2, heal = 2, healer = 2, d = 4, dps = 4 }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v)
  if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end
end
M.isSecret, M.str, M.num = isSecret, str, num
local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
M.call = call
local function has(mask, bit) return math.floor((mask or 0) / bit) % 2 == 1 end
M.has = has
local function bor(a, b)
  local out = 0
  for _, bit in ipairs({ 1, 2, 4 }) do if has(a, bit) or has(b, bit) then out = out + bit end end
  return out
end
local function band(a, b)
  local out = 0
  for _, bit in ipairs({ 1, 2, 4 }) do if has(a, bit) and has(b, bit) then out = out + bit end end
  return out
end
M.bor, M.band = bor, band

local db, me
local session = { combat = false, lastScan = nil, lastRequest = nil, scanToken = 0, pending = false, clearAsked = nil,
  listeners = {}, cache = {} }
M.session = session

local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
M.esc = esc
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff70b0e0Depthwise:|r " .. msg) end end
M.say = say
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
M.plural = plural
function M.Now() return num(call(time)) or 0 end
function M.Paused() return me ~= nil and me.paused == true end
function M.InCombat()
  if session.combat then return true end
  return call(InCombatLockdown) == true
end

function M.OnChange(fn) session.listeners[#session.listeners + 1] = fn end
function M.Changed(what)
  session.cache = {}
  for _, fn in ipairs(session.listeners) do pcall(fn, what) end
end

-- Experience curve -----------------------------------------------------------------------------------------------------
function M.Req(level)
  level = math.floor(level)
  if level < 1 or level >= M.CAP then return 0 end
  local own = db and db.xp and num(db.xp[level])
  if own and own > 0 then return own end
  return M.XP[level] or 0
end
-- Experience from level 1 to the start of level x; a fraction means part of the way through that level.
function M.W(x)
  if not x or x <= 1 then return 0 end
  if x >= M.CAP then x = M.CAP end
  local whole = math.floor(x)
  local total = 0
  for l = 1, whole - 1 do total = total + M.Req(l) end
  if x > whole then total = total + (x - whole) * M.Req(whole) end
  return total
end

-- Your own characters tell what a level really costs on this realm (UnitXPMax at that level).
function M.Calibrate()
  local level = num(call(UnitLevel, "player"))
  local need = num(call(UnitXPMax, "player"))
  if not level or not need or level < 1 or level >= M.CAP or need <= 0 then return false end
  level = math.floor(level)
  if db.xp[level] == need then return false end
  db.xp[level] = need
  M.Changed("data")
  return true
end
function M.CalibratedLevels()
  local n = 0
  for l, v in pairs(db.xp) do if M.XP[l] and v ~= M.XP[l] then n = n + 1 end end
  return n
end

-- Notes: roles and alts ------------------------------------------------------------------------------------------------
-- A role word right after one of these (or after "not a") is not a role: "can't tank", "no heals", "not a healer".
M.NOT_WORDS = { no = true, ["not"] = true, non = true, never = true, cant = true, cannot = true, wont = true, dont = true,
  doesnt = true, t = true, ex = true }
-- skip: lower-case words that are names here (the main named in an alt note, "Fury's alt"), not roles.
function M.ParseRoles(text, skip)
  text = str(text)
  if not text then return nil end
  local mask, neg = 0, false
  for word in text:lower():gmatch("%a+") do
    local r = M.ROLE_WORDS[word]
    if r and not neg and not (skip and skip[word]) then mask = bor(mask, r) end
    if M.NOT_WORDS[word] then neg = true
    elseif not (neg and (word == "a" or word == "an")) then neg = false end
  end
  if mask == 0 then return nil end
  return mask
end

local function isAltWord(text)
  text = str(text)
  if not text then return false end
  for word in text:lower():gmatch("%a+") do
    if word == "alt" or word == "alts" or word == "altchar" then return true end
  end
  return false
end
M.IsAltWord = isAltWord
M.NOT_NAMES = { alt = true, alts = true, altchar = true, of = true, main = true, my = true, the = true, is = true, s = true }

-- "Alt of Bob", "Bob alt", "Bob's alt" -> the member key of Bob, "?" when the note says alt but names nobody we know.
function M.ParseAlt(text, index, selfKey)
  if not isAltWord(text) then return nil end
  for word in text:gmatch("[^%s%p%d]+") do
    local w = word:lower()
    local key = not M.NOT_NAMES[w] and (index[w] or index[(w:gsub("s$", ""))])
    if key and key ~= selfKey and key ~= false then return key end
  end
  return "?"
end

function M.ShortName(full)
  full = str(full)
  if not full then return nil end
  return full:match("^([^%-]+)") or full
end

-- Short name (lower case) -> member key, false when two members share it.
function M.NameIndex(members)
  local idx = {}
  for key in pairs(members) do
    local s = M.ShortName(key)
    if s then
      s = s:lower()
      if idx[s] == nil then idx[s] = key elseif idx[s] ~= key then idx[s] = false end
    end
  end
  return idx
end

-- Exact full name first (any case), then a unique short name.
function M.FindMember(g, name)
  name = str(name)
  if not g or not name then return nil, "no name" end
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  if g.m[name] then return name end
  local low = name:lower()
  for key in pairs(g.m) do if key:lower() == low then return key end end
  if not name:find("-", 1, true) then
    local found
    for key in pairs(g.m) do
      local s = M.ShortName(key)
      if s and s:lower() == low then
        if found then return nil, "more than one member is called " .. name .. "; use Name-Realm" end
        found = key
      end
    end
    if found then return found end
  end
  return nil, "no guild member called " .. name
end

-- Roster -----------------------------------------------------------------------------------------------------------------
function M.GuildKey()
  local name, _, _, realm = call(GetGuildInfo, "player")
  name = str(name)
  if not name then return nil end
  local faction = str(call(UnitFactionGroup, "player")) or "?"
  realm = str(realm)
  return name .. (realm and ("-" .. realm) or "") .. "@" .. faction, name
end

local function lastOnline(i, online, now)
  if online then return now end
  local y, mo, d, h = call(GetGuildRosterLastOnline, i)
  -- a part that is there but unreadable (hidden) makes the whole answer unknown, never 0
  for _, v in pairs({ y, mo, d, h }) do
    if not num(v) then return nil end
  end
  y, mo, d, h = num(y), num(mo), num(d), num(h)
  if not (y or mo or d or h) then return nil end
  local hours = (((y or 0) * 365 + (mo or 0) * 30 + (d or 0)) * 24) + (h or 0)
  if hours < 0 then return nil end
  return now - hours * 3600
end

-- One read of the whole roster. nil when the roster is not there or any row could not be read: a scan is all or nothing.
function M.ReadRoster(now)
  if call(IsInGuild) ~= true then return nil, "not in a guild" end
  local total = num(call(GetNumGuildMembers))
  if not total or total <= 0 then return nil, "roster not loaded" end
  total = math.floor(total)
  if total > M.MAX_MEMBERS then return nil, "roster too large" end
  local showOffline = call(GetGuildRosterShowOffline)
  local complete = showOffline ~= false
  -- false only when the game says officer notes are not readable for this character
  local canView = C_GuildInfo and call(C_GuildInfo.CanViewOfficerNote)
  local officer = not isSecret(canView) and canView ~= false
  local rows = {}
  for i = 1, total do
    local ok, name, rank, ri, level, _, _, note, onote, online, _, class = pcall(GetGuildRosterInfo, i)
    if not ok then return nil, "read error" end
    -- with offline members hidden the client lists only the online ones (Blizzard's own guild frame stops at the online
    -- count) while GetNumGuildMembers still says the full size: an empty row there is the end of the list, not a bad read
    if not complete and name == nil and level == nil then break end
    name, level = str(name), num(level)
    if not name or not level or level < 1 then return nil, "row " .. i .. " unreadable" end
    local on = (not isSecret(online)) and online == true
    rows[#rows + 1] = { key = name, l = math.floor(level), c = str(class), r = str(rank), ri = num(ri),
      note = str(note), onote = str(onote), online = on, on = lastOnline(i, on, now) }
  end
  return { rows = rows, complete = complete, total = total, officer = officer }
end

local function newGuild(name)
  return { name = name, seen = nil, m = {}, roles = {}, alts = {} }
end

function M.Guild(create)
  local key, name = M.GuildKey()
  if not key then return nil end
  local g = db.guilds[key]
  if not g and create then
    local n = 0
    for _ in pairs(db.guilds) do n = n + 1 end
    if n >= M.MAX_GUILDS then
      -- forget the guild seen longest ago
      local oldK, oldT
      for k, v in pairs(db.guilds) do
        local t = v.lastRead or v.seen or 0   -- a guild read only with offline members hidden has no "seen"
        if not oldT or t < oldT then oldK, oldT = k, t end
      end
      if oldK then db.guilds[oldK] = nil end
    end
    g = newGuild(name)
    db.guilds[key] = g
  end
  return g, key
end

local function addSample(m, now, level)
  local s = m.s
  -- samples ahead of now were taken while the clock was ahead: drop them, or they would hide every new level
  while #s > 0 and s[#s].t > now do table.remove(s) end
  local last = s[#s]
  if last and last.l == level and now - last.t < M.SAMPLE_EVERY then return false end
  if last and level < last.l then m.s = {}; s = m.s end   -- a new character under an old name
  s[#s + 1] = { t = now, l = level }
  -- keep the newest samples within KEEP_DAYS, but never fewer than the last one
  while #s > M.KEEP_SAMPLES or (#s > 1 and now - s[1].t > M.KEEP_DAYS * M.DAY) do table.remove(s, 1) end
  return true
end
M.AddSample = addSample

-- Folds a roster read into the guild record. Missing members are only marked gone after a complete read.
function M.Ingest(g, scan, now)
  local index = {}
  for _, r in ipairs(scan.rows) do index[r.key] = true end
  -- names an alt note may point at: everyone in this read and every current member (a partial read, offline members
  -- hidden, must not turn "Bob's alt" into "main unknown" because Bob is offline)
  local known = {}
  for key, m in pairs(g.m) do if m.cur then known[key] = true end end
  for key in pairs(index) do known[key] = true end
  local idx = M.NameIndex(known)
  local officer = scan.officer ~= false
  for _, r in ipairs(scan.rows) do
    local m = g.m[r.key]
    if m and m.c and r.c and m.c ~= r.c then   -- a different character took the name
      m = nil; g.roles[r.key], g.alts[r.key] = nil, nil
    end
    if not m then m = { s = {}, first = now }; g.m[r.key] = m end
    m.c = r.c or m.c
    m.l, m.r, m.ri = r.l, r.r, r.ri
    -- a time ahead of now came from a clock that was ahead: the new reading replaces it
    if r.on and (not m.on or r.on > m.on or m.on > now) then m.on = r.on end
    if m.seenOn and m.seenOn > now then m.seenOn = nil end
    if r.online then m.seenOn = now end
    m.cur, m.gone, m.miss = true, nil, nil   -- anyone in a read is a member now; only a complete read can say who is gone
    if db.opts.notes then
      -- officer notes come back empty to a character that may not read them: keep what a character that could read
      -- them found (only the role mask and alt link, never the text)
      local pa = M.ParseAlt(r.note, idx, r.key)
      if officer then m.ona = M.ParseAlt(r.onote, idx, r.key) end
      local alt = pa or m.ona
      local skip
      if alt and alt ~= "?" then skip = { [(M.ShortName(alt) or ""):lower()] = true } end
      if officer then m.onr = M.ParseRoles(r.onote, skip) end
      local mask = bor(M.ParseRoles(r.note, skip) or 0, m.onr or 0)
      m.nr = mask > 0 and mask or nil
      if not alt and isAltWord(r.r) then alt = "?" end
      m.na = alt
    else
      m.nr, m.onr, m.ona, m.na = nil, nil, nil, (isAltWord(r.r) and "?" or nil)
    end
    addSample(m, now, r.l)
  end
  if scan.complete then
    for key, m in pairs(g.m) do
      if index[key] then m.miss = nil
      elseif m.cur then
        -- missing once is not gone: it takes two complete reads at least GONE_GRACE apart
        if not m.miss then m.miss = now
        elseif now - m.miss >= M.GONE_GRACE then m.cur, m.miss = nil, nil; m.gone = now end
      end
      if not index[key] and m.gone and now - m.gone > M.FORGET_GONE then g.m[key] = nil end
    end
    g.seen = now
  end
  g.lastRead = now
  return true
end

-- Reads the roster now, if allowed. Out of combat only, at most every SCAN_GAP seconds.
function M.Scan(force)
  if not db or M.Paused() then return false, "paused" end
  local now = M.Now()
  -- every 5 minutes is plenty for levels and activity; while the window is open, every 30 seconds
  local gap = (M.WindowShown and M.WindowShown()) and M.SCAN_GAP or M.IDLE_GAP
  local since = session.lastScan and now - session.lastScan
  -- a negative gap means the clock went back: not a reason to wait
  if not force and since and since >= 0 and since < gap then
    M.ScheduleScan(gap - since)
    return false, "throttled"
  end
  -- no roster work in combat: one read once it is over
  if M.InCombat() then session.pending = true; return false, "combat" end
  local scan, why = M.ReadRoster(now)
  if not scan then return false, why end
  local g = M.Guild(true)
  if not g then return false, "no guild name" end
  session.lastScan = now
  M.Ingest(g, scan, now)
  M.Changed("data")
  return true
end

function M.ScheduleScan(delay, force)
  if session.scanWaiting or not (C_Timer and C_Timer.After) then return end
  session.scanWaiting = true
  session.scanToken = session.scanToken + 1
  local token = session.scanToken
  C_Timer.After(math.max(1, delay or M.SCAN_GAP), function()
    if token ~= session.scanToken then return end
    session.scanWaiting = nil
    M.Scan(force)
  end)
end

function M.RequestRoster()
  local now = M.Now()
  if session.lastRequest and now >= session.lastRequest and now - session.lastRequest < M.REQUEST_GAP then return false end
  if call(IsInGuild) ~= true then return false end
  session.lastRequest = now
  if C_GuildInfo and C_GuildInfo.GuildRoster then call(C_GuildInfo.GuildRoster)
  elseif GuildRoster then call(GuildRoster) end
  return true
end

-- Members, roles, activity -----------------------------------------------------------------------------------------------
function M.ClassMask(class) return (class and M.CLASS_ROLES[class]) or 7 end

-- Declared roles (manual beats notes), limited to what the class can do. nil = nothing declared.
function M.Declared(g, key, m)
  local mask = g.roles[key] or m.nr
  if not mask or mask <= 0 then return nil, nil end
  local src = g.roles[key] and "set" or "note"
  local fit = band(mask, M.ClassMask(m.c))
  if fit == 0 then return nil, nil end
  return fit, src
end

-- nil = this character is a main; a key = linked to that member; "?" = an alt whose main is unknown.
function M.MainOf(g, key, m)
  local manual = g.alts[key]
  if manual == "" then return nil end
  if manual and g.m[manual] and g.m[manual].cur and manual ~= key then return manual end
  local na = m.na
  if na and na ~= "?" and g.m[na] and g.m[na].cur and na ~= key then return na end
  if na == "?" or manual then return "?" end
  return nil
end

-- Follows "alt of an alt" notes to the first character that is not itself an alt (a few steps at most).
function M.RootMain(g, key, m)
  local main = M.MainOf(g, key, m)
  if not main or main == "?" then return main end
  local chain, pos = { key }, { [key] = 1 }
  local cur = main
  for _ = 1, 8 do
    if pos[cur] then
      -- characters naming each other in a loop: every one of them counts under the name that sorts first
      local low
      for i = pos[cur], #chain do if not low or chain[i] < low then low = chain[i] end end
      if low == key then return nil end
      return low
    end
    chain[#chain + 1] = cur; pos[cur] = #chain
    local up = M.MainOf(g, cur, g.m[cur])
    if not up or up == "?" then return cur end
    cur = up
  end
  return cur
end

function M.Excluded(m) return m.r ~= nil and db.opts.ranks[m.r:lower()] == true end

-- Active: seen online within opts.active days. Unknown activity counts, and is reported.
function M.Activity(m, now)
  local t = m.on
  if m.seenOn and (not t or m.seenOn > t) then t = m.seenOn end
  if not t then return "unknown" end
  if now - t <= db.opts.active * M.DAY then return "active" end
  return "away"
end

-- Forecast for one member: when 60, at the pace seen in the last WINDOW days.
function M.Forecast(m, now)
  local level = m.l or 0
  if level >= M.CAP then return { state = "done" } end
  if M.Activity(m, now) == "away" then return { state = "away" } end
  local s = m.s or {}
  local win = {}
  -- samples ahead of now (a clock that was ahead) are not part of the pace
  for _, p in ipairs(s) do if p.t <= now and now - p.t <= M.WINDOW then win[#win + 1] = p end end
  local last = win[#win]
  if #win < M.MIN_SAMPLES or not last then return { state = "nodata", n = #win } end
  local first = win[1]
  local span = last.t - first.t
  if span < M.MIN_SPAN then return { state = "nodata", n = #win } end
  local L0, L1 = first.l, last.l
  if L1 <= L0 then
    if span >= M.STALL then return { state = "stalled", days = math.floor(span / M.DAY) } end
    return { state = "nodata", n = #win }
  end
  local days = span / M.DAY
  local mid = (M.W(L1 + 0.5) - M.W(L0 + 0.5)) / days
  local lo = math.max(0, M.W(L1) - M.W(L0 + 1)) / days
  local hi = (M.W(L1 + 1) - M.W(L0)) / days
  if not (mid > 0) then return { state = "nodata", n = #win } end
  local full = M.W(M.CAP)
  local function at(rem, pace)
    if not pace or pace <= 0 then return nil end
    return math.max(now, last.t + rem / pace * M.DAY)
  end
  local f = { state = "ok", gained = L1 - L0, days = days, pace = mid,
    eta = at(full - M.W(L1 + 0.5), mid), early = at(full - M.W(L1 + 1), hi), late = at(full - M.W(L1), lo) }
  if f.eta - now > M.HORIZON * M.DAY then f.state = "far" end
  return f
end

-- Everyone in the roster with what Depthwise makes of them.
function M.Members(g, now)
  local out = {}
  if not g then return out end
  for key, m in pairs(g.m) do
    if m.cur then
      local e = { key = key, m = m, name = M.ShortName(key) or key, class = m.c, level = m.l or 0 }
      e.excluded = M.Excluded(m)
      e.activity = M.Activity(m, now)
      e.declared, e.src = M.Declared(g, key, m)
      e.could = M.ClassMask(m.c)
      e.main = M.RootMain(g, key, m)
      e.forecast = M.Forecast(m, now)
      out[#out + 1] = e
    end
  end
  table.sort(out, function(a, b) if a.level ~= b.level then return a.level > b.level end return a.key < b.key end)
  return out
end

-- Roles a member counts for. "confirmed": declared only (undeclared = DPS); "possible": undeclared hybrids by class.
function M.RoleMask(e, mode)
  if e.declared then return e.declared end
  if mode == "confirmed" then return M.D end
  return e.could
end

-- Raid units (players or characters) and their role masks at time t (nil = now).
-- by = "player": one unit per main with its linked alts (any of their 60s may come); "char": every character.
function M.Units(members, mode, by, t, field)
  field = field or "eta"
  local groups, order = {}, {}
  for _, e in ipairs(members) do
    if not e.excluded and e.activity ~= "away" then
      local at60 = e.level >= M.CAP
      local when = t and e.forecast.state == "ok" and e.forecast[field]
      if not at60 and when and when <= t then at60 = true end
      if at60 then
        local gk = e.key
        if by == "player" and e.main and e.main ~= "?" then gk = e.main end
        if not groups[gk] then groups[gk] = 0; order[#order + 1] = gk end
        groups[gk] = bor(groups[gk], M.RoleMask(e, mode))
      end
    end
  end
  local counts = { 0, 0, 0, 0, 0, 0, 0 }
  local n = 0
  for _, gk in ipairs(order) do
    local mask = groups[gk]
    if mask > 0 then counts[mask] = counts[mask] + 1; n = n + 1 end
  end
  return counts, n
end

-- Exact check (Hall's condition for a role assignment). dT tank seats need a tank, dH heal seats a healer; the other dD
-- seats are open to anyone (the tank and healer numbers are minimums: a spare tank can fill an open seat). For every
-- set of seat kinds, the members who can fill at least one of them must cover those seats; a set with open seats in
-- it is covered by everyone, so it only needs enough members in total.
function M.Feasible(counts, dT, dH, dD)
  local t, h, th, all = 0, 0, 0, 0
  for mask = 1, 7 do
    local n = counts[mask] or 0
    if has(mask, 1) then t = t + n end
    if has(mask, 2) then h = h + n end
    if has(mask, 1) or has(mask, 2) then th = th + n end
    all = all + n
  end
  return dT <= t and dH <= h and dT + dH <= th and dT + dH + dD <= all
end

function M.Need(size)
  local n = db and db.opts.need[size] or M.NEED[size]
  return n.t, n.h
end

function M.FitsTeams(counts, size, k)
  local t, h = M.Need(size)
  return M.Feasible(counts, t * k, h * k, (size - t - h) * k)
end

function M.MaxTeams(counts, size)
  local total = 0
  for mask = 1, 7 do total = total + (counts[mask] or 0) end
  for k = math.floor(total / size), 1, -1 do
    if M.FitsTeams(counts, size, k) then return k end
  end
  return 0
end

-- The fewest extra players to fit k teams: extra tanks, extra healers, extra players of any role.
function M.Deficit(counts, size, k)
  local t, h = M.Need(size)
  local dT, dH, dD = t * k, h * k, (size - t - h) * k
  if M.Feasible(counts, dT, dH, dD) then return { t = 0, h = 0, d = 0, total = 0 } end
  local c = {}
  for total = 1, size * k do
    for at = 0, math.min(total, dT) do
      for ah = 0, math.min(total - at, dH) do
        local ad = total - at - ah
        for i = 1, 7 do c[i] = counts[i] or 0 end
        c[1], c[2], c[4] = c[1] + at, c[2] + ah, c[4] + ad
        if M.Feasible(c, dT, dH, dD) then return { t = at, h = ah, d = ad, total = total } end
      end
    end
  end
  return { t = dT, h = dH, d = dD, total = size * k }
end

-- First time (from a sorted list) when a size fits more teams than now; field = "eta" (central) or "late" (slow end).
local function firstMore(members, times, field, now_, sizes)
  local found, left = {}, 0
  for _, size in ipairs(sizes) do left = left + 1 end
  for _, t in ipairs(times) do
    local c = M.Units(members, "possible", "player", t, field)
    for _, size in ipairs(sizes) do
      if not found[size] and M.MaxTeams(c, size) > now_[size] then found[size] = t; left = left - 1 end
    end
    if left == 0 then break end
  end
  return found
end

-- The guild timeline: for each raid size, teams now and the date of the next team at the central and the slow pace.
function M.Outlook(members, now)
  local res, now_ = {}, {}
  local horizon = now + M.HORIZON * M.DAY
  local mid, late = {}, {}
  for _, e in ipairs(members) do
    local f = e.forecast
    if not e.excluded and f.state == "ok" then
      if f.eta and f.eta <= horizon then mid[#mid + 1] = f.eta end
      if f.late and f.late <= horizon then late[#late + 1] = f.late end
    end
  end
  table.sort(mid); table.sort(late)
  local possible = M.Units(members, "possible", "player")
  local confirmed = M.Units(members, "confirmed", "player")
  local chars = M.Units(members, "possible", "char")
  for _, size in ipairs(M.SIZES) do
    now_[size] = M.MaxTeams(possible, size)
    res[size] = { size = size, now = now_[size], confirmed = M.MaxTeams(confirmed, size), chars = M.MaxTeams(chars, size) }
  end
  local a = firstMore(members, mid, "eta", now_, M.SIZES)
  local b = firstMore(members, late, "late", now_, M.SIZES)
  for _, size in ipairs(M.SIZES) do res[size].next, res[size].nextLate = a[size], b[size] end
  return res
end

-- What the goal still needs, now and counting members forecast to reach 60 within SOON days.
function M.Gap(members, now)
  local goal = db.opts.goal
  local counts = M.Units(members, "possible", "player")
  local soon = M.Units(members, "possible", "player", now + M.SOON * M.DAY)
  return { size = goal.s, k = goal.k, now = M.Deficit(counts, goal.s, goal.k), soon = M.Deficit(soon, goal.s, goal.k) }
end

function M.DeficitText(d)
  if d.total == 0 then return "nothing missing" end
  local parts = {}
  if d.t > 0 then parts[#parts + 1] = plural(d.t, "tank") end
  if d.h > 0 then parts[#parts + 1] = plural(d.h, "healer") end
  if d.d > 0 then parts[#parts + 1] = plural(d.d, #parts > 0 and "more player" or "player", #parts > 0 and "more players" or "players") end
  if #parts == 1 then return parts[1] end
  return table.concat(parts, ", ", 1, #parts - 1) .. " and " .. parts[#parts]
end

-- UTF-8 safe cut to at most n bytes.
function M.Cut(s, n)
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end

function M.RecruitText(gname, gap)
  -- what is still missing once the members close to 60 get there: recruiting for less would overshoot
  local d = gap.soon
  if d.total == 0 then return nil end
  local what = (gap.k > 1 and (gap.k .. " x ") or "") .. gap.size .. "-player raids"
  local s = string.format("<%s> is recruiting for %s: %s. Whisper me for details.", gname or "Our guild", what, M.DeficitText(d))
  s = s:gsub("|", "/")
  return M.Cut(s, 255)
end

-- Text helpers -----------------------------------------------------------------------------------------------------------
function M.Date(t)
  if not t then return "?" end
  return call(date, "%b %d", t) or "?"
end

function M.Ago(t, now)
  if not t then return "never" end
  local s = math.max(0, now - t)
  if s < 120 then return "just now" end
  if s < 7200 then return math.floor(s / 60) .. " minutes ago" end
  if s < 2 * 86400 then return math.floor(s / 3600) .. " hours ago" end
  return math.floor(s / 86400) .. " days ago"
end

function M.RoleText(mask)
  if not mask or mask == 0 then return "-" end
  local p = {}
  if has(mask, 1) then p[#p + 1] = "tank" end
  if has(mask, 2) then p[#p + 1] = "heal" end
  if has(mask, 4) then p[#p + 1] = "dps" end
  return table.concat(p, "/")
end

function M.ForecastText(f, now)
  if f.state == "done" then return "at 60" end
  if f.state == "away" then return "not online lately, no forecast" end
  if f.state == "stalled" then return "no level in " .. plural(f.days, "day") end
  if f.state == "nodata" then return "not enough data yet" end
  local range
  if f.late then range = M.Date(f.early) .. " - " .. M.Date(f.late) else range = "from " .. M.Date(f.early) end
  if f.state == "far" then return "not within 4 months at this pace" end
  local soon = (f.eta - now) < M.DAY and "any day now" or ("around " .. M.Date(f.eta))
  return string.format("60 %s (%s), %s in %s", soon, range, plural(f.gained, "level"), plural(math.max(1, math.floor(f.days + 0.5)), "day"))
end

function M.NextText(r, now)
  local what = r.now == 0 and "the first team" or "one more team"
  if not r.next then return what .. " not within 4 months at the pace seen so far" end
  local s = what .. " around " .. M.Date(r.next)
  if r.nextLate and r.nextLate ~= r.next then s = s .. " (" .. M.Date(r.nextLate) .. " if everyone levels at the slow end)"
  elseif not r.nextLate then s = s .. " (later, or never, if everyone levels at the slow end)" end
  return s
end

-- Summary numbers for the window and /depth teams.
function M.Summary(g, now)
  local members = M.Members(g, now)
  local s = { members = members, n = #members, at60 = 0, active60 = 0, unknown = 0, excluded = 0, away = 0,
    declared = 0, undeclaredHybrids = 0, altsUnknown = 0, classes = {} }
  for _, e in ipairs(members) do
    if e.excluded then s.excluded = s.excluded + 1
    elseif e.level >= M.CAP then
      s.at60 = s.at60 + 1
      if e.activity == "away" then s.away = s.away + 1
      else
        s.active60 = s.active60 + 1
        if e.activity == "unknown" then s.unknown = s.unknown + 1 end
        if e.declared then s.declared = s.declared + 1
        elseif band(e.could, 3) > 0 then s.undeclaredHybrids = s.undeclaredHybrids + 1 end
        if e.main == "?" then s.altsUnknown = s.altsUnknown + 1 end
        local c = e.class or "?"
        s.classes[c] = (s.classes[c] or 0) + 1
      end
    end
  end
  local pc, pn = M.Units(members, "possible", "player")
  local _, cn = M.Units(members, "possible", "char")
  s.players, s.chars = pn, cn
  s.roleCan = { t = 0, h = 0 }
  local cc = M.Units(members, "confirmed", "player")
  s.roleSet = { t = 0, h = 0 }
  for mask = 1, 7 do
    if has(mask, 1) then s.roleCan.t = s.roleCan.t + pc[mask]; s.roleSet.t = s.roleSet.t + cc[mask] end
    if has(mask, 2) then s.roleCan.h = s.roleCan.h + pc[mask]; s.roleSet.h = s.roleSet.h + cc[mask] end
  end
  s.outlook = M.Outlook(members, now)
  s.gap = M.Gap(members, now)
  return s
end

-- The summary is worked out once per roster read or settings change (M.Changed clears it), and once a minute at most.
function M.CachedSummary(g, now)
  local c = session.cache
  if c.g == g and c.at and now >= c.at and now - c.at < 60 and c.s then return c.s end
  local s = M.Summary(g, now)
  session.cache = { g = g, at = now, s = s }
  return s
end

function M.TeamLine(r)
  local raid = M.RAIDS[r.size]
  local s = string.format("%d (%s): %s", r.size, raid, r.now == 0 and "no full team yet" or plural(r.now, "team"))
  if r.confirmed < r.now then s = s .. string.format(" (%d with declared roles only)", r.confirmed) end
  if r.chars > r.now then s = s .. string.format(", %d with alts on other nights", r.chars) end
  return s
end

function M.SummaryLines(s, now)
  local out = {}
  out[#out + 1] = string.format("%s at 60 and active in the last %s (%s if alts count on their own)%s.",
    plural(s.players, "player"), plural(db.opts.active, "day"), plural(s.chars, "character"),
    s.unknown > 0 and string.format("; %s with unknown activity counted as active", plural(s.unknown, "character")) or "")
  out[#out + 1] = string.format("Can tank: %d (%d declared). Can heal: %d (%d declared).", s.roleCan.t, s.roleSet.t, s.roleCan.h, s.roleSet.h)
  for _, size in ipairs(M.SIZES) do
    local r = s.outlook[size]
    out[#out + 1] = M.TeamLine(r) .. "; " .. M.NextText(r, now) .. "."
  end
  local gap = s.gap
  local goal = (gap.k > 1 and (gap.k .. " x ") or "") .. gap.size
  if gap.now.total == 0 then out[#out + 1] = "Goal " .. goal .. ": you can field it now."
  else
    out[#out + 1] = string.format("Goal %s: missing %s now; %s counting members forecast to reach 60 within %d days.",
      goal, M.DeficitText(gap.now), gap.soon.total == 0 and "nothing" or M.DeficitText(gap.soon), M.SOON)
  end
  return out
end

-- Sample guild for /depth test: invented members, nothing stored.
function M.SampleGuild(now)
  local g = newGuild("Sample Guild")
  local list = {
    { "Ironhide", "WARRIOR", 60, "Main tank" }, { "Barkskin", "DRUID", 60, "bear OT" }, { "Lumen", "PRIEST", 60, "healer" },
    { "Brightpaw", "PALADIN", 60, "holy" }, { "Tidecall", "SHAMAN", 60, "resto" }, { "Frostbit", "MAGE", 60 },
    { "Hexa", "WARLOCK", 60 }, { "Quickstep", "ROGUE", 60 }, { "Longshot", "HUNTER", 60 }, { "Emberly", "MAGE", 60 },
    { "Gravel", "WARRIOR", 60, "dps" }, { "Shade", "ROGUE", 58 }, { "Verdant", "DRUID", 57 }, { "Psalm", "PRIEST", 55 },
  }
  for i, r in ipairs(list) do
    local m = { c = r[2], l = r[3], cur = true, on = now - i * 3600, s = {}, first = now - 10 * M.DAY, nr = M.ParseRoles(r[4]) }
    if r[3] < M.CAP then
      m.s = { { t = now - 9 * M.DAY, l = r[3] - 3 }, { t = now - 5 * M.DAY, l = r[3] - 2 }, { t = now - M.DAY, l = r[3] } }
    end
    g.m[r[1] .. "-Forever"] = m
  end
  return g
end

-- Saved variables --------------------------------------------------------------------------------------------------------
M.DEFAULTS = { active = 7, notes = true }

local function cleanSamples(list)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, p in ipairs(list) do
    if type(p) == "table" and num(p.t) and num(p.l) and p.l >= 1 and p.l <= M.CAP then
      if #out == 0 or (p.t >= out[#out].t) then out[#out + 1] = { t = p.t, l = math.floor(p.l) } end
    end
  end
  while #out > M.KEEP_SAMPLES do table.remove(out, 1) end
  return out
end

local function cleanMask(v) v = num(v); if v and v >= 1 and v <= 7 then return math.floor(v) end end

function M.Sanitize(src, now)
  local out = { opts = {}, guilds = {}, xp = {} }
  src = type(src) == "table" and src or {}
  local o = type(src.opts) == "table" and src.opts or {}
  local a = num(o.active)
  out.opts.active = (a and a >= 1 and a <= 60) and math.floor(a) or M.DEFAULTS.active
  out.opts.notes = o.notes ~= false
  out.opts.need = {}
  for _, size in ipairs(M.SIZES) do
    local n = type(o.need) == "table" and o.need[size]
    local t, h = type(n) == "table" and num(n.t), type(n) == "table" and num(n.h)
    if t and h and t >= 0 and h >= 0 and t + h <= size then out.opts.need[size] = { t = math.floor(t), h = math.floor(h) }
    else out.opts.need[size] = { t = M.NEED[size].t, h = M.NEED[size].h } end
  end
  local goal = type(o.goal) == "table" and o.goal or {}
  local gs, gk = num(goal.s), num(goal.k)
  if gs and M.RAIDS[gs] and gk and gk >= 1 and gk * gs <= 80 then out.opts.goal = { s = gs, k = math.floor(gk) }
  else out.opts.goal = { s = 40, k = 1 } end
  out.opts.ranks = {}
  if type(o.ranks) == "table" then
    local n = 0
    for k, v in pairs(o.ranks) do
      if str(k) and v == true and n < 20 then out.opts.ranks[k:lower()] = true; n = n + 1 end
    end
  end
  if type(src.xp) == "table" then
    for l = 1, M.CAP - 1 do
      local v = num(src.xp[l])
      if v and v > 0 and v < 10000000 then out.xp[l] = math.floor(v) end
    end
  end
  local n = 0
  if type(src.guilds) == "table" then
    for key, g in pairs(src.guilds) do
      if str(key) and type(g) == "table" and type(g.m) == "table" and n < M.MAX_GUILDS then
        n = n + 1
        local ng = newGuild(str(g.name) or key)
        ng.seen, ng.lastRead = num(g.seen), num(g.lastRead)
        local count = 0
        for mk, m in pairs(g.m) do
          if str(mk) and type(m) == "table" and num(m.l) and count < M.MAX_MEMBERS then
            local gone = num(m.gone)
            if not (gone and now and now - gone > M.FORGET_GONE) then
              count = count + 1
              ng.m[mk] = { c = str(m.c), l = math.max(1, math.min(M.CAP, math.floor(m.l))), r = str(m.r), ri = num(m.ri),
                on = num(m.on), seenOn = num(m.seenOn), first = num(m.first), cur = m.cur == true or nil, gone = gone,
                nr = cleanMask(m.nr), na = str(m.na), onr = cleanMask(m.onr), ona = str(m.ona), s = cleanSamples(m.s) }
            end
          end
        end
        if type(g.roles) == "table" then
          for k, v in pairs(g.roles) do if str(k) and ng.m[k] and cleanMask(v) then ng.roles[k] = cleanMask(v) end end
        end
        if type(g.alts) == "table" then
          for k, v in pairs(g.alts) do
            if str(k) and ng.m[k] and type(v) == "string" and not isSecret(v) and (v == "" or ng.m[v]) and v ~= k then ng.alts[k] = v end
          end
        end
        out.guilds[key] = ng
      end
    end
  end
  return out
end

function M.SanitizeChar(src)
  local out = {}
  if type(src) == "table" and src.paused == true then out.paused = true end
  return out
end

function M.Init()
  DepthwiseDB = M.Sanitize(DepthwiseDB, M.Now())
  db = DepthwiseDB
  DepthwiseCharDB = M.SanitizeChar(DepthwiseCharDB)
  me = DepthwiseCharDB
  M.db, M.me = db, me
end

function M.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if M.HideAll then M.HideAll() end
    session.scanToken = session.scanToken + 1
    session.scanWaiting, session.pending, session.pendingRequest = nil, false, nil
    say("paused on this character: the roster is not read. /depth on to resume.")
  else
    say("on: the roster is read again.")
    M.RequestRoster()
  end
  M.Changed("paused")
end

-- Slash ------------------------------------------------------------------------------------------------------------------
M.HELP = {
  "/depth - the window: raid teams now, when the next fits, who is close to 60, what to recruit",
  "/depth teams - the summary in chat   /depth soon - members close to 60 with their forecast",
  "/depth who <name> - one member: level, roles, alt link, activity and forecast",
  "/depth role <name> tank|heal|dps[,..]|clear - set a member's raid roles (beats note words)",
  "/depth alt <alt> <main> | /depth alt <name> main | /depth alt <name> clear - link an alt to its main",
  "/depth need <10|20|40> <tanks> <healers> | /depth need reset - minimum tanks and healers per team",
  "/depth goal <10|20|40>[x<teams>] - what to recruit for (now: see the window)   /depth recruit - a line to copy",
  "/depth active <days> - who counts as active (default 7)   /depth notes on|off - read note words",
  "/depth rank exclude|include <rank name> - leave a rank out (for example a social rank)   /depth ranks",
  "/depth test - a sample guild (nothing stored)   /depth clear - forget this guild's data   /depth off | on",
}

local function argWords(raw)
  local w = {}
  for x in raw:gmatch("%S+") do w[#w + 1] = x end
  return w
end

function M.ParseRoleArg(s)
  s = str(s)
  if not s then return nil end
  s = s:lower()
  if s == "clear" or s == "none" then return 0 end
  local mask = 0
  for part in s:gmatch("[^,/%s]+") do
    local r = M.ROLE_NAMES[part]
    if not r then return nil end
    mask = bor(mask, r)
  end
  if mask == 0 then return nil end
  return mask
end

function M.WhoLines(g, key, now)
  local m = g.m[key]
  local members = M.Members(g, now)
  local e
  for _, x in ipairs(members) do if x.key == key then e = x end end
  if not e then return { esc(key) .. ": not in the roster now." } end
  local out = {}
  out[#out + 1] = string.format("%s: level %d %s, rank %s%s.", esc(key), e.level, M.CLASS_NAMES[e.class or ""] or "class unknown",
    esc(m.r or "?"), e.excluded and " (rank left out)" or "")
  local roles = e.declared and (M.RoleText(e.declared) .. " (" .. (e.src == "set" and "set with /depth role" or "from a note") .. ")")
    or ("not declared; class can " .. M.RoleText(e.could))
  out[#out + 1] = "Roles: " .. roles .. "."
  if e.main == "?" then out[#out + 1] = "Marked as an alt, main unknown (counted as a separate player)."
  elseif e.main then out[#out + 1] = "Alt of " .. esc(e.main) .. "." end
  local act = e.activity == "unknown" and "unknown (counted)" or (e.activity == "active" and "active" or "not online in the last " .. plural(db.opts.active, "day"))
  out[#out + 1] = "Activity: " .. act .. ". " .. M.ForecastText(e.forecast, now) .. "."
  return out
end

function M.SoonLines(g, now)
  local list = {}
  for _, e in ipairs(M.Members(g, now)) do
    if not e.excluded and e.level < M.CAP and e.level >= 40 and e.activity ~= "away" then list[#list + 1] = e end
  end
  table.sort(list, function(a, b)
    local ta = a.forecast.state == "ok" and a.forecast.eta or math.huge
    local tb = b.forecast.state == "ok" and b.forecast.eta or math.huge
    if ta ~= tb then return ta < tb end
    if a.level ~= b.level then return a.level > b.level end
    return a.key < b.key
  end)
  local out = {}
  for i, e in ipairs(list) do
    if i > 25 then out[#out + 1] = "... and " .. plural(#list - 25, "more member"); break end
    out[#out + 1] = string.format("%s (%s %d, %s): %s", esc(e.name), M.CLASS_NAMES[e.class or ""] or "?", e.level,
      M.RoleText(M.RoleMask(e, "possible")), M.ForecastText(e.forecast, now))
  end
  return out
end

function M.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, rest_ = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  rest_ = rest_ or ""
  local now = M.Now()
  if cmd == "off" or cmd == "pause" then M.SetPaused(true); return
  elseif cmd == "on" or cmd == "resume" then M.SetPaused(false); return
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(M.HELP) do say(l) end; return
  elseif M.Paused() then say("paused - /depth on to resume"); return end
  if cmd == "test" then
    local s = M.Summary(M.SampleGuild(now), now)
    say("sample guild (invented, nothing stored):")
    for _, l in ipairs(M.SummaryLines(s, now)) do say(l) end
    return
  end
  if cmd == "need" then
    local w = argWords(rest_)
    if w[1] == "reset" then
      for _, size in ipairs(M.SIZES) do db.opts.need[size] = { t = M.NEED[size].t, h = M.NEED[size].h } end
      say("minimums reset."); M.Changed("opts"); return
    end
    local size, t, h = tonumber(w[1]), tonumber(w[2]), tonumber(w[3])
    if size and M.RAIDS[size] and t and h and t >= 0 and h >= 0 and t == math.floor(t) and h == math.floor(h) and t + h <= size then
      db.opts.need[size] = { t = t, h = h }
      say(string.format("%d-player teams: at least %s and %s.", size, plural(t, "tank"), plural(h, "healer")))
      M.Changed("opts")
    else
      local parts = {}
      for _, sz in ipairs(M.SIZES) do local a, b = M.Need(sz); parts[#parts + 1] = string.format("%d: %dT %dH", sz, a, b) end
      say("usage: /depth need <10|20|40> <tanks> <healers>  (now " .. table.concat(parts, ", ") .. ")")
    end
    return
  elseif cmd == "goal" then
    local size, k = rest_:lower():match("^(%d+)%s*x?%s*(%d*)$")
    size, k = tonumber(size), tonumber(k) or 1
    if size and M.RAIDS[size] and k >= 1 and k * size <= 80 then
      db.opts.goal = { s = size, k = k }
      say(string.format("goal: %s%d-player %s.", k > 1 and (k .. " x ") or "", size, k > 1 and "teams" or "team"))
      M.Changed("opts")
    else say("usage: /depth goal 40  or  /depth goal 10x2  (at most 80 players)") end
    return
  elseif cmd == "active" then
    local d = tonumber(rest_)
    if d and d >= 1 and d <= 60 and d == math.floor(d) then db.opts.active = d; say("active means online in the last " .. plural(d, "day") .. "."); M.Changed("opts")
    else say("usage: /depth active <1-60>  (now " .. db.opts.active .. ")") end
    return
  elseif cmd == "notes" then
    local a = rest_:lower()
    if a == "on" or a == "off" then
      db.opts.notes = a == "on"
      say("note words " .. (db.opts.notes and "are read" or "are ignored") .. " from the next roster read.")
      M.Changed("opts"); M.Scan(true)
    else say("usage: /depth notes on|off  (now " .. (db.opts.notes and "on" or "off") .. ")") end
    return
  elseif cmd == "rank" then
    local how, name = rest_:match("^(%S+)%s+(.+)$")
    how = how and how:lower()
    if (how == "exclude" or how == "include") and str(name) then
      db.opts.ranks[name:lower()] = how == "exclude" or nil
      say("rank \"" .. esc(name) .. "\" " .. (how == "exclude" and "is left out." or "counts again."))
      M.Changed("opts")
    else say("usage: /depth rank exclude|include <rank name>") end
    return
  elseif cmd == "ranks" then
    local g = M.Guild(false)
    local seen = {}
    if g then for _, m in pairs(g.m) do if m.cur and m.r then seen[m.r] = (seen[m.r] or 0) + 1 end end end
    local list = {}
    for r, n in pairs(seen) do list[#list + 1] = esc(r) .. " (" .. n .. ")" .. (db.opts.ranks[r:lower()] and " - left out" or "") end
    table.sort(list)
    say(#list > 0 and ("ranks: " .. table.concat(list, ", ")) or "no roster read yet.")
    return
  end
  -- everything below needs this guild's data
  local g = M.Guild(false)
  if not g then
    if call(IsInGuild) == true then say("the roster has not been read yet; try again in a moment."); M.RequestRoster()
    else say("you are not in a guild.") end
    return
  end
  if cmd == "" or cmd == "show" then
    if M.InCombat() then say("after combat."); return end
    M.RequestRoster()
    if M.Toggle then M.Toggle() else for _, l in ipairs(M.SummaryLines(M.Summary(g, now), now)) do say(l) end end
  elseif cmd == "teams" then
    if M.InCombat() then say("after combat."); return end
    -- the data may be from an earlier session or another character: say how old it is
    say("roster read " .. M.Ago(g.lastRead, now) .. ":")
    for _, l in ipairs(M.SummaryLines(M.Summary(g, now), now)) do say(l) end
  elseif cmd == "soon" then
    if M.InCombat() then say("after combat."); return end
    local lines = M.SoonLines(g, now)
    if #lines == 0 then say("nobody between 40 and 59 is active.") end
    for _, l in ipairs(lines) do say(l) end
  elseif cmd == "who" then
    local key, why = M.FindMember(g, rest_)
    if not key then say(why); return end
    for _, l in ipairs(M.WhoLines(g, key, now)) do say(l) end
  elseif cmd == "role" then
    local name, roles = rest_:match("^(.-)%s+(%S+)$")
    local mask = M.ParseRoleArg(roles)
    local key, why = M.FindMember(g, name)
    if not mask or not str(name) then say("usage: /depth role <name> tank|heal|dps[,..]|clear"); return end
    if not key then say(why); return end
    if mask == 0 then g.roles[key] = nil; say(esc(key) .. ": role set by hand cleared.")
    else
      local fit = band(mask, M.ClassMask(g.m[key].c))
      if fit == 0 then say(esc(key) .. "'s class cannot play " .. M.RoleText(mask) .. "."); return end
      g.roles[key] = mask
      say(esc(key) .. ": " .. M.RoleText(fit) .. (fit ~= mask and " (the rest does not fit the class)" or "") .. ".")
    end
    M.Changed("data")
  elseif cmd == "alt" then
    local a, b = rest_:match("^(%S+)%s+(%S+)$")
    if not a then say("usage: /depth alt <alt> <main> | /depth alt <name> main | /depth alt <name> clear"); return end
    local key, why = M.FindMember(g, a)
    if not key then say(why); return end
    local bl = b:lower()
    if bl == "clear" then g.alts[key] = nil; say(esc(key) .. ": alt link set by hand cleared.")
    elseif bl == "main" or bl == "none" then g.alts[key] = ""; say(esc(key) .. " counts as a main.")
    else
      local mk, why2 = M.FindMember(g, b)
      if not mk then say(why2); return end
      if mk == key then say("a character cannot be its own alt."); return end
      if g.alts[mk] and g.alts[mk] ~= "" then say(esc(mk) .. " is itself linked as an alt; link to its main instead."); return end
      g.alts[key] = mk
      say(esc(key) .. " is an alt of " .. esc(mk) .. ".")
    end
    M.Changed("data")
  elseif cmd == "recruit" then
    if M.InCombat() then say("after combat."); return end
    local s = M.Summary(g, now)
    local text = M.RecruitText(g.name, s.gap)
    if not text then say("nothing is missing for the goal, counting members forecast to reach 60 within " .. M.SOON .. " days; no recruitment line needed."); return end
    if not (M.ShowCopy and M.ShowCopy(text)) then say(esc(text)) end
  elseif cmd == "clear" then
    if rest_:lower() == "confirm" then
      if session.clearAsked and now - session.clearAsked <= 60 then
        local _, key = M.Guild(false)
        db.guilds[key] = nil; session.clearAsked = nil
        say("this guild's data is forgotten."); M.Changed("data")
      else say("type /depth clear first.") end
    else
      session.clearAsked = now
      say("this forgets the levels, roles and alt links Depthwise kept for this guild. Type /depth clear confirm within a minute to do it.")
    end
  else
    for _, l in ipairs(M.HELP) do say(l) end
  end
end

-- True when another addon already registered this command (SLASH_<KEY>1..9 globals).
function M.SlashTaken(cmd)
  for key in pairs(SlashCmdList) do
    if key ~= "DEPTHWISE" and type(key) == "string" then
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
M.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE",
  "PLAYER_LEVEL_UP", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function M.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Depthwise" then return end
    M.Init()
    SLASH_DEPTHWISE1 = "/depthwise"
    if not M.SlashTaken("/depth") then SLASH_DEPTHWISE2 = "/depth" end
    SlashCmdList.DEPTHWISE = M.Slash
    if M.InitUI then M.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag is kept up to date even while paused
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true; return end
  if event == "PLAYER_REGEN_ENABLED" then
    session.combat = false
    if M.Paused() then return end
    if session.pendingRequest then session.pendingRequest = nil; M.RequestRoster() end
    if session.pending then session.pending = false; M.ScheduleScan(2, true) end
    if M.RenderLater then M.RenderLater() end
    return
  end
  if event == "PLAYER_LOGIN" then session.combat = call(InCombatLockdown) == true; return end
  if M.Paused() then return end
  if event == "PLAYER_ENTERING_WORLD" then
    local isLogin, isReload = ...
    if not isSecret(isLogin) and not isSecret(isReload) and (isLogin == true or isReload == true) then
      -- a /reload can happen in combat: nothing of ours runs then, the request waits for the end of combat
      if not M.InCombat() then M.Calibrate() end
      if C_Timer and C_Timer.After then
        session.loginToken = (session.loginToken or 0) + 1
        local token = session.loginToken
        C_Timer.After(M.LOGIN_REQUEST, function()
          if token ~= session.loginToken or M.Paused() then return end
          if M.InCombat() then session.pendingRequest = true; return end
          M.RequestRoster()
        end)
      end
    end
  elseif event == "GUILD_ROSTER_UPDATE" then
    M.Scan()
  elseif event == "PLAYER_GUILD_UPDATE" then
    -- joined, left or changed guild: an open window shows the new state even when there is nothing to read
    if not M.Scan() then M.Changed("guild") end
  elseif event == "PLAYER_LEVEL_UP" then
    -- level and experience bar settle a moment after the event; read both together later
    if C_Timer and C_Timer.After then
      session.levelToken = (session.levelToken or 0) + 1
      local token = session.levelToken
      C_Timer.After(3, function()
        if token ~= session.levelToken or M.Paused() or M.InCombat() then return end
        M.Calibrate()
      end)
    end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(M.OnEvent, ...)
  if not ok and M.debug then say("error: " .. tostring(err)) end
end)
