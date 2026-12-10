-- Gapwise: does this group cost us XP?
-- Forever changed group XP in two ways players only notice afterwards:
--   * in dungeons, a kill gives NOBODY experience when a group member is more than 12 levels above the enemy
--     (hotfix of November 14; the November 13 version used 5 levels);
--   * kill XP is shared by level, so one high-level member takes most of it, and enemies grey to the highest
--     member give the rest of the group only half (classic group rule).
-- Gapwise computes this from the party's levels (no addon needed on the others), learns the enemy levels of every
-- dungeon you visit (Forever reworked many of them), warns once out of combat when the group's spread costs XP,
-- adds a line to enemy tooltips, and measures what your kills actually gave solo and grouped.
-- Nothing is sent unless you click a button; nothing runs in combat except quiet bookkeeping.
Gapwise = {}
local C = Gapwise
C.VERSION = "0.1.3"
C.GAP = 12                 -- Forever: kill XP is nullified when a member is MORE than this many levels above the enemy
C.MIN_SEEN = 8             -- learned enemy levels needed before a dungeon's own range replaces the guide range
C.MAX_MOBS = 3000          -- remembered enemy names (oldest dropped first)
C.MAX_INST_NAMES = 200     -- distinct enemy names remembered per dungeon (enough to count C.MIN_SEEN)
C.QUIET = 10               -- seconds after login or /reload in which the group warning stays silent

-- Classic dungeon enemy level ranges (trash to last boss) as a starting point. Forever reworked some dungeons;
-- the range Gapwise sees inside a dungeon replaces these once it has enough enemies.
C.DUNGEONS = {
  { key = "rfc", name = "Ragefire Chasm", id = 389, lo = 13, hi = 16 },
  { key = "dm", name = "The Deadmines", id = 36, lo = 15, hi = 21 },
  { key = "wc", name = "Wailing Caverns", id = 43, lo = 17, hi = 22 },
  { key = "sfk", name = "Shadowfang Keep", id = 33, lo = 18, hi = 26 },
  { key = "bfd", name = "Blackfathom Deeps", id = 48, lo = 20, hi = 28 },
  { key = "stocks", name = "The Stockade", id = 34, lo = 22, hi = 27 },
  { key = "gnomer", name = "Gnomeregan", id = 90, lo = 24, hi = 34 },
  { key = "rfk", name = "Razorfen Kraul", id = 47, lo = 25, hi = 33 },
  { key = "sm", name = "Scarlet Monastery", id = 189, lo = 26, hi = 42 },
  { key = "rfd", name = "Razorfen Downs", id = 129, lo = 33, hi = 41 },
  { key = "ulda", name = "Uldaman", id = 70, lo = 37, hi = 47 },
  { key = "zf", name = "Zul'Farrak", id = 209, lo = 42, hi = 48 },
  { key = "mara", name = "Maraudon", id = 349, lo = 40, hi = 51 },
  { key = "st", name = "Sunken Temple", id = 109, lo = 44, hi = 55 },
  { key = "brd", name = "Blackrock Depths", id = 230, lo = 48, hi = 59 },
  { key = "brs", name = "Blackrock Spire", id = 229, lo = 53, hi = 62 },
  { key = "dire", name = "Dire Maul", id = 429, lo = 54, hi = 62 },
  { key = "strat", name = "Stratholme", id = 329, lo = 55, hi = 62 },
  { key = "scholo", name = "Scholomance", id = 289, lo = 56, hi = 61 },
}
local BY_ID = {}
for _, d in ipairs(C.DUNGEONS) do BY_ID[d.id] = d end

local defaults = { notify = true, tooltip = "group" }
local queue, alerted = {}, {}

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7fd3ffGapwise|r " .. msg) end
C.say = say

local function secret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
C.secret = secret

-- pcall + secret check around one API call; returns nothing when the value is not usable.
local function safe(f, ...)
  if type(f) ~= "function" then return nil end
  local res = { pcall(f, ...) }
  if not res[1] then return nil end
  for i = 2, #res do if secret(res[i]) then return nil end end
  return unpack(res, 2, #res)
end
C.safe = safe

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

function C.IsPaused() return GapwiseCharDB and GapwiseCharDB.paused == true end

-- Forever's level cap is 60. The 12.x engine's GetMaxPlayerLevel can report the expansion cap (80) instead, which
-- would treat level-60 members as still levelling.
C.LEVEL_CAP = 60
function C.MaxLevel()
  local n = safe(GetMaxPlayerLevel)
  if type(n) == "number" and n > 0 then return math.min(n, C.LEVEL_CAP) end
  return C.LEVEL_CAP
end

---------------------------------------------------------------------------------------------------------------
-- The XP model (classic formulas, which Forever keeps for the open world; plus Forever's 12-level dungeon rule)
---------------------------------------------------------------------------------------------------------------
-- Highest enemy level that is grey (gives no XP) to a player of level L.
function C.GrayLevel(L)
  if L <= 5 then return 0 end
  if L <= 39 then return L - 5 - math.floor(L / 10) end
  if L <= 59 then return L - 1 - math.floor(L / 5) end
  return L - 9
end

function C.ZeroDiff(L)
  if L < 8 then return 5 elseif L < 10 then return 6 elseif L < 12 then return 7 elseif L < 16 then return 8
  elseif L < 20 then return 9 elseif L < 30 then return 11 elseif L < 40 then return 12 elseif L < 45 then return 13
  elseif L < 50 then return 14 elseif L < 55 then return 15 elseif L < 60 then return 16 end
  return 17
end

-- Classic kill XP of one enemy for a player of level L, before rested bonus and group split.
function C.BaseXP(L, mob)
  if type(L) ~= "number" or type(mob) ~= "number" or L < 1 or mob < 1 then return 0 end
  if mob >= L then
    local d = math.min(mob - L, 4)
    return math.floor(((L * 5 + 45) * (20 + d) / 10 + 1) / 2)
  end
  if mob > C.GrayLevel(L) then
    local zd = C.ZeroDiff(L)
    return math.floor((L * 5 + 45) * (zd + mob - L) / zd)
  end
  return 0
end

function C.MobXP(L, mob, elite) return C.BaseXP(L, mob) * (elite and 2 or 1) end

-- Group bonus of the classic party split (raids get none).
function C.GroupRate(n, raid)
  if raid then return 1 end
  if n <= 2 then return 1 elseif n == 3 then return 1.166 elseif n == 4 then return 1.3 end
  return 1.4
end

local function highest(members)
  local top
  for _, m in ipairs(members) do if not top or m.level > top.level then top = m end end
  return top
end
C.Highest = highest

-- XP one member gets for one enemy in this group.
-- members: { {name, level}, ... } (connected members only); who: the member; ctx: { instance = bool, raid = bool }
-- Returns { xp, solo, reason, by }; reason: ok | gap (12-level rule) | grey (grey to this member) |
-- greyhigh (grey to a higher member: half) | max (member at max level) | none (no members).
function C.Share(members, who, mob, elite, ctx)
  ctx = ctx or {}
  if not who or not members or #members == 0 or type(mob) ~= "number" then return { xp = 0, solo = 0, reason = "none" } end
  local solo = C.MobXP(who.level, mob, elite)
  if who.level >= C.MaxLevel() then return { xp = 0, solo = 0, reason = "max" } end
  local top = highest(members)
  if ctx.instance and top.level - mob > C.GAP then return { xp = 0, solo = solo, reason = "gap", by = top } end
  if mob <= C.GrayLevel(who.level) then return { xp = 0, solo = 0, reason = "grey" } end
  local notGrey, sum = nil, 0
  for _, m in ipairs(members) do
    sum = sum + m.level
    if mob > C.GrayLevel(m.level) and (not notGrey or m.level > notGrey.level) then notGrey = m end
  end
  local xp = C.MobXP(notGrey.level, mob, elite)
  local rate = C.GroupRate(#members, ctx.raid) * who.level / sum
  if top ~= notGrey and top.level > notGrey.level then
    return { xp = math.floor(xp * rate / 2) + 1, solo = solo, reason = "greyhigh", by = top }
  end
  return { xp = math.floor(xp * rate), solo = solo, reason = "ok" }
end

-- Enemy levels at or below this give nobody kill XP in a dungeon with this highest level.
function C.ZeroUpTo(topLevel) return topLevel - C.GAP - 1 end

-- What a group gets from a dungeon's enemy range { lo, hi }.
-- Returns { state = full|some|most|none, zeroUpTo, zeroShare (0..1), maxHelper, top, over = {members}, greyFor = {members} }
function C.Verdict(members, range)
  local out = { over = {}, greyFor = {} }
  if not members or #members == 0 or not range then out.state = "unknown"; return out end
  local top = highest(members)
  out.top = top
  out.zeroUpTo = C.ZeroUpTo(top.level)
  out.maxHelper = range.lo + C.GAP
  local total = range.hi - range.lo + 1
  local zero = 0
  if out.zeroUpTo >= range.lo then zero = math.min(out.zeroUpTo, range.hi) - range.lo + 1 end
  out.zeroShare = total > 0 and zero / total or 0
  for _, m in ipairs(members) do
    if m.level > out.maxHelper then out.over[#out.over + 1] = m end
    if m.level < C.MaxLevel() and range.hi <= C.GrayLevel(m.level) then out.greyFor[#out.greyFor + 1] = m end
  end
  if zero == 0 then out.state = "full" elseif zero >= total then out.state = "none"
  elseif out.zeroShare < 0.5 then out.state = "some" else out.state = "most" end
  return out
end

-- Reference enemy level for the per-member shares: the middle of the dungeon, or the lowest member's level.
function C.RefLevel(members, range)
  if range then return math.floor((range.lo + range.hi) / 2) end
  local low
  for _, m in ipairs(members or {}) do if m.level < C.MaxLevel() and (not low or m.level < low) then low = m.level end end
  return low
end

---------------------------------------------------------------------------------------------------------------
-- Reading the game
---------------------------------------------------------------------------------------------------------------
local function unitName(unit)
  local name, realm = safe(UnitName, unit)
  if type(name) ~= "string" or name == "" then return nil end
  if type(realm) == "string" and realm ~= "" then return name .. "-" .. realm end
  return name
end

local function groupSize()
  local n = safe(GetNumGroupMembers)
  if type(n) == "number" then return n end
  local raid = safe(GetNumRaidMembers)
  if type(raid) == "number" and raid > 0 then return raid end
  local party = safe(GetNumPartyMembers)
  if type(party) == "number" and party > 0 then return party + 1 end
  return 0
end

local function inRaid()
  local r = safe(IsInRaid)
  if r ~= nil then return r and true or false end
  local n = safe(GetNumRaidMembers)
  return type(n) == "number" and n > 0
end
C.InRaid = inRaid

-- Connected group members with readable levels (you included). Hidden or unreadable members are left out.
function C.Roster()
  local out, units = {}, {}
  local n = groupSize()
  if n > 1 and inRaid() then
    for i = 1, n do units[#units + 1] = "raid" .. i end
  else
    units[1] = "player"
    for i = 1, math.max(0, n - 1) do units[#units + 1] = "party" .. i end
  end
  local me = unitName("player")
  for _, u in ipairs(units) do
    local name = unitName(u)
    local level = safe(UnitLevel, u)
    local online = u == "player" or safe(UnitIsConnected, u) ~= false
    if name and type(level) == "number" and level > 0 and online then
      local _, class = safe(UnitClass, u)
      out[#out + 1] = { name = name, level = level, unit = u, class = class, me = name == me }
    end
  end
  return out
end

function C.Me(members)
  for _, m in ipairs(members) do if m.me then return m end end
  return nil
end

-- Where you are: { instance = bool, raid = bool, id, name, kind }
function C.Context()
  local ctx = { raid = inRaid() }
  local isIn, kind = safe(IsInInstance)
  if isIn and (kind == "party" or kind == "raid") then
    ctx.instance, ctx.kind = true, kind
    local name, _, _, _, _, _, _, id = safe(GetInstanceInfo)
    ctx.name, ctx.id = name, id
  end
  return ctx
end

-- Enemy level range of a dungeon: learned (seen in the dungeon) beats the guide range.
-- d: a C.DUNGEONS entry or { id, name } of the current instance.
function C.Range(d)
  if not d then return nil end
  local seen = C.db and d.id and C.db.inst[d.id]
  local guide = d.id and BY_ID[d.id] or (d.lo and d)
  if seen and seen.n >= C.MIN_SEEN then
    -- the enemies seen so far are often only the first rooms: the guide's last boss level stays the top until a
    -- stronger enemy is seen (otherwise a few early trash mobs could turn "some kills give XP" into "none do")
    local hi = seen.hi
    if guide and guide.hi and guide.hi > hi then hi = guide.hi end
    return { lo = seen.lo, hi = hi, src = "seen", n = seen.n }
  end
  if guide and guide.lo then return { lo = guide.lo, hi = guide.hi, src = "guide" } end
  if seen and seen.n > 0 then return { lo = seen.lo, hi = seen.hi, src = "few", n = seen.n } end
  return nil
end

-- The dungeon the window and warnings talk about: the one you are in, else the planned one.
function C.Target()
  local ctx = C.Context()
  if ctx.instance and ctx.kind == "party" then
    local d = ctx.id and BY_ID[ctx.id]
    return { id = ctx.id, name = ctx.name or (d and d.name) or "this dungeon", here = true }
  end
  if C.plan then return C.plan end
  return nil
end

-- Finds a dungeon by key, id or part of its name (also dungeons only learned in the game).
function C.FindDungeon(text)
  text = (text or ""):lower():match("^%s*(.-)%s*$")
  if text == "" then return nil end
  for _, d in ipairs(C.DUNGEONS) do if d.key == text then return d end end
  for _, d in ipairs(C.DUNGEONS) do if d.name:lower():find(text, 1, true) then return d end end
  for id, s in pairs(C.db and C.db.inst or {}) do
    if s.name and s.name:lower():find(text, 1, true) then return { id = id, name = s.name } end
  end
  return nil
end

-- Every dungeon Gapwise knows (guide list plus dungeons learned in the game), by level.
function C.AllDungeons()
  local list = {}
  for _, d in ipairs(C.DUNGEONS) do list[#list + 1] = d end
  for id, s in pairs(C.db and C.db.inst or {}) do
    if not BY_ID[id] and s.name and s.n > 0 and s.kind ~= "raid" then list[#list + 1] = { id = id, name = s.name } end
  end
  table.sort(list, function(a, b)
    local ra, rb = C.Range(a), C.Range(b)
    if ra.lo ~= rb.lo then return ra.lo < rb.lo end
    return a.name < b.name
  end)
  return list
end

---------------------------------------------------------------------------------------------------------------
-- Learning enemy levels (any unit you see: target, mouseover, nameplates)
---------------------------------------------------------------------------------------------------------------
local ELITE = { elite = true, rareelite = true, worldboss = true }
local SKIP_CLASS = { trivial = true, minus = true }

function C.SeeUnit(unit)
  if C.IsPaused() or not C.db then return false end
  if not safe(UnitExists, unit) then return false end
  if safe(UnitIsPlayer, unit) ~= false then return false end
  if safe(UnitCanAttack, "player", unit) ~= true then return false end
  local level = safe(UnitLevel, unit)
  if type(level) ~= "number" or level <= 0 then return false end   -- -1: skull, level unknown
  local ctype = safe(UnitCreatureType, unit)
  if ctype == "Critter" or ctype == "Non-combat Pet" then return false end
  local class = safe(UnitClassification, unit)
  local name = unitName(unit)
  if not name then return false end
  local db = C.db
  local m = db.mobs[name]
  if not m then
    m = { lo = level, hi = level }
    db.mobs[name] = m
    db.mobCount = (db.mobCount or 0) + 1
    if db.mobCount > C.MAX_MOBS then C.PruneMobs() end
  else
    if level < m.lo then m.lo = level end
    if level > m.hi then m.hi = level end
  end
  m.e = ELITE[class or ""] and 1 or nil
  m.t = time and time() or 0
  if SKIP_CLASS[class or ""] then return true end
  local ctx = C.Context()
  if ctx.instance and ctx.id then
    local s = db.inst[ctx.id]
    if not s then s = { lo = level, hi = level, n = 0, names = {} }; db.inst[ctx.id] = s end
    s.names = s.names or {}
    s.name, s.kind = ctx.name or s.name, ctx.kind
    if level < s.lo then s.lo = level end
    if level > s.hi then s.hi = level end
    -- n counts different enemies: hovering or re-targeting the same one does not make the range "seen"
    if not s.names[name] and s.n < C.MAX_INST_NAMES then s.names[name] = true; s.n = s.n + 1 end
  end
  return true
end

function C.PruneMobs()
  local list = {}
  for name, m in pairs(C.db.mobs) do list[#list + 1] = { name, m.t or 0 } end
  table.sort(list, function(a, b) return a[2] < b[2] end)
  local drop = #list - math.floor(C.MAX_MOBS * 0.9)
  for i = 1, drop do C.db.mobs[list[i][1]] = nil end
  C.db.mobCount = #list - math.max(0, drop)
end

---------------------------------------------------------------------------------------------------------------
-- Measuring what kills really gave (CHAT_MSG_COMBAT_XP_GAIN; your own XP only)
---------------------------------------------------------------------------------------------------------------
-- Turns a game format string ("%s dies, you gain %d experience.") into an anchored Lua pattern.
function C.FormatToPattern(fmt)
  if type(fmt) ~= "string" or fmt:find("%$") then return nil end
  local p = fmt:gsub("[%(%)%.%+%-%*%?%[%]%^%$%%]", "%%%0")
  p = p:gsub("%%%%s", "(.-)"):gsub("%%%%d", "(%%d+)")
  return "^" .. p .. "$"
end

-- Most specific first. rested = the message carries "(+N exp Rested bonus)".
local XP_FORMATS = {
  { "COMBATLOG_XPGAIN_EXHAUSTION1_GROUP", "%s dies, you gain %d experience. (%s exp %s bonus, +%d group bonus)", true },
  { "COMBATLOG_XPGAIN_EXHAUSTION1_RAID", "%s dies, you gain %d experience. (%s exp %s bonus, -%d raid penalty)", true },
  { "COMBATLOG_XPGAIN_EXHAUSTION1", "%s dies, you gain %d experience. (%s exp %s bonus)", true },
  { "COMBATLOG_XPGAIN_FIRSTPERSON_GROUP", "%s dies, you gain %d experience. (+%d group bonus)", false },
  { "COMBATLOG_XPGAIN_FIRSTPERSON_RAID", "%s dies, you gain %d experience. (-%d raid penalty)", false },
  { "COMBATLOG_XPGAIN_FIRSTPERSON", "%s dies, you gain %d experience.", false },
}
local patterns
local function buildPatterns()
  patterns = {}
  for _, f in ipairs(XP_FORMATS) do
    local fmt = rawget(_G, f[1])
    if type(fmt) ~= "string" then fmt = f[2] end
    local p = C.FormatToPattern(fmt)
    if p then patterns[#patterns + 1] = { p = p, rested = f[3] } end
  end
end

-- Returns mob name, XP without the rested bonus, or nil when the line is not a kill XP line.
function C.ParseXP(msg)
  if type(msg) ~= "string" or secret(msg) then return nil end
  if not patterns then buildPatterns() end
  for _, f in ipairs(patterns) do
    local name, total, bonus = msg:match(f.p)
    if name and tonumber(total) then
      local gained = tonumber(total)
      if f.rested and type(bonus) == "string" and bonus:find("^%+") then
        gained = gained - (tonumber(bonus:match("%d+")) or 0)
      end
      return name, math.max(0, gained)
    end
  end
  return nil
end

function C.Bucket(ctx, grouped)
  return (ctx.instance and "dungeon" or "world") .. "_" .. (grouped and "group" or "solo")
end

-- Records one kill: what you got, what the model says, and what the same kill gives solo.
function C.OnXP(msg)
  if C.IsPaused() or not C.db then return nil end
  local name, gained = C.ParseXP(msg)
  if not name then return nil end
  local members = C.Roster()
  local me = C.Me(members)
  local mob = C.db.mobs[name]
  if not me or not mob or mob.lo ~= mob.hi then
    C.db.unmatched = (C.db.unmatched or 0) + 1
    return false
  end
  local ctx = C.Context()
  local share = C.Share(members, me, mob.lo, mob.e, ctx)
  if share.solo <= 0 then C.db.unmatched = (C.db.unmatched or 0) + 1; return false end
  local key = C.Bucket(ctx, #members > 1)
  local b = C.db.stats[key] or { n = 0, got = 0, solo = 0, model = 0 }
  C.db.stats[key] = b
  b.n, b.got, b.solo, b.model = b.n + 1, b.got + gained, b.solo + share.solo, b.model + share.xp
  return true
end

local BUCKET_TEXT = { world_solo = "Solo, outdoors", world_group = "Grouped, outdoors",
  dungeon_solo = "Solo, in dungeons", dungeon_group = "Grouped, in dungeons" }
local BUCKET_ORDER = { "world_solo", "world_group", "dungeon_solo", "dungeon_group" }

function C.StatsLines()
  local out = {}
  for _, key in ipairs(BUCKET_ORDER) do
    local b = C.db.stats[key]
    if b and b.n > 0 and b.solo > 0 then
      local line = string.format("%s: %d kill%s, %d XP, |cffffd060%d%%|r of the classic solo value", BUCKET_TEXT[key], b.n,
        b.n == 1 and "" or "s", b.got, math.floor(b.got / b.solo * 100 + 0.5))
      if key:find("group") and b.model > 0 then
        line = line .. string.format(" (the group model expected %d%%)", math.floor(b.model / b.solo * 100 + 0.5))
      end
      out[#out + 1] = line
    end
  end
  return out
end

---------------------------------------------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------------------------------------------
local function rangeText(r)
  if not r then return "enemy levels unknown" end
  local src = r.src == "seen" and "seen" or (r.src == "few" and "seen, few so far" or "classic guide")
  return string.format("enemies %d-%d (%s)", r.lo, r.hi, src)
end
C.RangeText = rangeText

local REASON = { gap = "no XP: 12-level rule", grey = "no XP: grey to them", greyhigh = "half: grey to the highest",
  max = "max level", ok = "", none = "" }
C.REASON = REASON

-- Everything the window and /gap check show. Returns { members, target, range, verdict, rows, lines }.
function C.Summary()
  local members = C.Roster()
  local target = C.Target()
  local range = target and C.Range(target) or nil
  local ctx = { instance = target ~= nil, raid = inRaid() }
  local s = { members = members, target = target, range = range, rows = {}, lines = {} }
  local ref = C.RefLevel(members, range)
  s.ref = ref
  for _, m in ipairs(members) do
    local sh = ref and C.Share(members, m, ref, range ~= nil, ctx) or { xp = 0, solo = 0, reason = "none" }
    local pct = sh.solo > 0 and math.floor(sh.xp / sh.solo * 100 + 0.5) or nil
    s.rows[#s.rows + 1] = { member = m, share = sh, pct = pct }
  end
  local lines = s.lines
  if #members < 2 then
    lines[1] = "Solo: every kill gives you the full amount."
    if target and range then lines[2] = string.format("%s: %s. Anyone above level %d in your group would cost kill XP.", target.name, rangeText(range), range.lo + C.GAP) end
    return s
  end
  local top = highest(members)
  local anyLeveling = false
  for _, m in ipairs(members) do if m.level < C.MaxLevel() then anyLeveling = true end end
  if not anyLeveling then lines[1] = "Everyone is at max level: no kill XP to lose."; return s end
  if target and range then
    local v = C.Verdict(members, range)
    s.verdict = v
    lines[1] = string.format("%s: %s.", target.name, rangeText(range))
    if v.state == "full" then
      lines[2] = string.format("|cff60ff60Every kill can give XP|r: the highest member (%d) is within 12 levels of the weakest enemies.", top.level)
    elseif v.state == "none" then
      lines[2] = string.format("|cffff6040No kill gives anyone XP|r while a level %d is in the group (12-level rule). Quest turn-ins still count.", top.level)
    else
      lines[2] = string.format("|cffffd060Enemies of level %d and below give nobody XP|r (%d%% of the range) because a level %d is in the group.",
        v.zeroUpTo, math.floor(v.zeroShare * 100 + 0.5), top.level)
    end
    if v.state ~= "full" then lines[#lines + 1] = string.format("For full XP everyone should be level %d or lower.", v.maxHelper) end
    if #v.greyFor > 0 then
      local names = {}
      for _, m in ipairs(v.greyFor) do names[#names + 1] = m.name .. " (" .. m.level .. ")" end
      lines[#lines + 1] = "The whole dungeon is grey to " .. table.concat(names, ", ") .. "."
    end
  else
    local low = C.RefLevel(members, nil)
    if low and top.level - low > C.GAP then
      lines[1] = string.format("|cffffd060In a dungeon, enemies of level %d and below would give nobody XP|r (a level %d is in the group; the lowest member is %d).",
        C.ZeroUpTo(top.level), top.level, low)
    else
      lines[1] = string.format("Level spread %d-%d: the 12-level rule does not hit enemies at the lowest member's level.", low or top.level, top.level)
    end
    lines[#lines + 1] = "Outdoors kill XP is shared by level; the highest member takes the biggest part."
  end
  return s
end

-- Party chat text for the Tell button (no names).
function C.PartyLine(s)
  s = s or C.Summary()
  local top = s.members and highest(s.members)
  if not top or #s.members < 2 then return nil end
  if s.verdict and s.target then
    local v = s.verdict
    if v.state == "full" then return string.format("[Gapwise] %s: every kill gives XP with this group (highest level %d).", s.target.name, top.level) end
    if v.state == "none" then return string.format("[Gapwise] %s: no kill gives anyone XP with a level %d in the group (12-level rule). Quests still count.", s.target.name, top.level) end
    return string.format("[Gapwise] %s: enemies of level %d and below give nobody XP with a level %d in the group (12-level rule). Full XP up to level %d.",
      s.target.name, v.zeroUpTo, top.level, v.maxHelper)
  end
  return string.format("[Gapwise] With a level %d in the group, dungeon enemies of level %d and below give nobody kill XP (12-level rule).", top.level, C.ZeroUpTo(top.level))
end

-- A recruiting line for the chat box (you press Enter yourself).
function C.LfgLine(d)
  d = d or C.Target()
  local r = d and C.Range(d)
  if not r then return nil end
  return string.format("LFM %s, up to level %d so every kill still gives XP", d.name, r.lo + C.GAP)
end

-- /gap <level>: what a member of that level does to each dungeon.
function C.LevelReport(level)
  local full, part, none = {}, {}, {}
  for _, d in ipairs(C.AllDungeons()) do
    local r = C.Range(d)
    local v = C.Verdict({ { name = "x", level = level } }, r)
    local bucket = v.state == "full" and full or (v.state == "none" and none or part)
    bucket[#bucket + 1] = d.name
  end
  local out = { string.format("With a level %d in the group, dungeon enemies of level %d and below give nobody kill XP.", level, C.ZeroUpTo(level)) }
  if #full > 0 then out[#out + 1] = "|cff60ff60Full XP|r: " .. table.concat(full, ", ") end
  if #part > 0 then out[#out + 1] = "|cffffd060Partly|r: " .. table.concat(part, ", ") end
  if #none > 0 then out[#out + 1] = "|cffff6040No kill XP|r: " .. table.concat(none, ", ") end
  return out
end

---------------------------------------------------------------------------------------------------------------
-- The once-per-situation warning (out of combat, only for you)
---------------------------------------------------------------------------------------------------------------
function C.Flush()
  if #queue == 0 or inCombat() then return 0 end
  local n = #queue
  for _, m in ipairs(queue) do say(m) end
  queue = {}
  return n
end

-- Called when the group, levels or zone change. Returns the queued text or nil.
-- silent: remember the situation without saying anything (login and /reload stay quiet).
function C.CheckGroup(silent)
  if C.IsPaused() or not C.db or not C.db.notify then return nil end
  -- quiet window after login and /reload: the roster and levels arrive in pieces, events come in any order
  local t = GetTime and GetTime()
  if type(t) == "number" and C.quietUntil and t < C.quietUntil then silent = true end
  local members = C.Roster()
  if #members < 2 then alerted = {}; return nil end
  local top = highest(members)
  local low = C.RefLevel(members, nil)
  if not low then return nil end   -- everyone at max level
  local target = C.Target()
  local range = target and C.Range(target)
  local key, text
  if target and range then
    local v = C.Verdict(members, range)
    if v.state == "full" then return nil end
    key = string.format("%s:%s:%d", tostring(target.id or target.name), top.name, top.level)
    local who = top.me and "you are" or (top.name .. " is")
    if v.state == "none" then
      text = string.format("%s: no kill gives anyone XP while %s in the group (level %d, 12-level rule). Quests still count. /gap",
        target.name, who, top.level)
    else
      text = string.format("%s: enemies of level %d and below give nobody XP while %s in the group (level %d). /gap",
        target.name, v.zeroUpTo, who, top.level)
    end
  else
    if top.level - low <= C.GAP then return nil end
    key = string.format("world:%s:%d:%d", top.name, top.level, low)
    text = string.format("%s level %d: in a dungeon, enemies of level %d and below would give nobody XP (the lowest member is %d). /gap",
      top.me and "You are" or (top.name .. " is"), top.level, C.ZeroUpTo(top.level), low)
  end
  if alerted[key] then return nil end
  alerted[key] = true
  if silent then return nil end
  queue[#queue + 1] = text
  C.Flush()
  return text
end

function C.ResetAlerts() alerted = {}; queue = {} end

---------------------------------------------------------------------------------------------------------------
-- Pause, chat helpers, slash
---------------------------------------------------------------------------------------------------------------
function C.SetPaused(p)
  GapwiseCharDB = GapwiseCharDB or {}
  GapwiseCharDB.paused = p and true or nil
  queue = {}
  if p and C.HideWindow then C.HideWindow() end
  say(p and "paused on this character; /gap on to resume." or "on again.")
end

-- Group chat on 12.x can refuse a message (chat lockdown, "PARTY" in an instance-only group): never raise, report false.
local function send(text, kind)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if type(f) ~= "function" then return false end
  return (pcall(f, text, kind)) == true
end
C.Send = send

-- True while the client blocks addon chat (12.x C_ChatInfo.InChatMessagingLockdown).
function C.ChatLocked()
  return safe(C_ChatInfo and C_ChatInfo.InChatMessagingLockdown) == true
end

-- The group's chat channel: a dungeon-finder or battleground group talks in INSTANCE_CHAT.
function C.ChatChannel()
  if safe(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2) == true then return "INSTANCE_CHAT" end
  return inRaid() and "RAID" or "PARTY"
end

-- Puts text into the chat box for you to send (nothing is posted automatically).
function C.OpenChat(text)
  if not text then return false end
  local f = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
  if f then f(text); return true end
  say(text)
  return false
end

-- Party/raid message, only on your click or command.
function C.Tell()
  local s = C.Summary()
  local line = C.PartyLine(s)
  if not line then say("You are not in a group."); return nil end
  if C.ChatLocked() then say("chat is locked by the game right now; nothing was posted. Try again in a moment."); return nil end
  if not send(line, C.ChatChannel()) then say("the game did not accept the message; nothing was posted."); return nil end
  return line
end

local function help()
  say("/gap  window: your group's levels and what they cost in kill XP  ·  /gap check  the same in chat")
  say("/gap plan <dungeon>  plan a dungeon (e.g. /gap plan wc)  ·  /gap plan  clear  ·  /gap dungeons  list with enemy levels")
  say("/gap <level>  what a member of that level does to each dungeon  ·  /gap lfg  recruiting line into your chat box  ·  /gap tell  post the verdict to party")
  say("/gap stats  what your kills really gave, solo vs grouped  ·  /gap stats reset  ·  /gap forget  forget learned enemy levels")
  say("/gap notify on|off  the one-line warning  ·  /gap tooltip group|always|off  ·  /gap off|on  pause or resume on this character  ·  /gap reset  window position")
end

function C.PrintSummary()
  local s = C.Summary()
  for _, l in ipairs(s.lines) do say(l) end
  if #s.members > 1 and s.ref then
    local parts = {}
    for _, r in ipairs(s.rows) do
      local m = r.member
      local txt = r.share.reason == "max" and "max level" or (r.pct and (r.pct .. "%") or "-")
      if REASON[r.share.reason] ~= "" and r.share.reason ~= "max" then txt = txt .. " (" .. REASON[r.share.reason] .. ")" end
      parts[#parts + 1] = string.format("%s %d: %s", m.name, m.level, txt)
    end
    say(string.format("Kill XP vs solo at enemy level %d: %s", s.ref, table.concat(parts, ", ")))
  end
  return s
end

function C.Slash(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "help" or cmd == "?" then help(); return end
  if cmd == "off" or cmd == "pause" then C.SetPaused(true); return end
  if cmd == "on" or cmd == "resume" then C.SetPaused(false); return end
  if C.IsPaused() then say("paused on this character; /gap on to resume."); return end
  local n = tonumber(cmd)
  if cmd == "level" then n = tonumber(arg) end
  if cmd == "level" or n then
    if not n or n < 1 or n > C.MaxLevel() then say("Give a level from 1 to " .. C.MaxLevel() .. ", e.g. /gap 38"); return end
    for _, l in ipairs(C.LevelReport(math.floor(n))) do say(l) end
  elseif cmd == "" then
    if C.ToggleWindow then C.ToggleWindow() else C.PrintSummary() end
  elseif cmd == "check" then C.PrintSummary()
  elseif cmd == "plan" then
    if arg == "" then C.plan = nil; say("Plan cleared.")
    else
      local d = C.FindDungeon(arg)
      if not d then say("No dungeon matches \"" .. arg .. "\". /gap dungeons lists them."); return end
      C.plan = d
      C.ResetAlerts()
      say(string.format("Planning %s (%s).", d.name, rangeText(C.Range(d))))
    end
    if C.RefreshWindow then C.RefreshWindow() end
  elseif cmd == "dungeons" then
    for _, d in ipairs(C.AllDungeons()) do
      local r = C.Range(d)
      say(string.format("%s: %s, full XP up to level %d", d.name, rangeText(r), r.lo + C.GAP))
    end
  elseif cmd == "lfg" then
    local line = C.LfgLine()
    if not line then say("Plan a dungeon first: /gap plan <dungeon>"); return end
    C.OpenChat(line)
  elseif cmd == "tell" then C.Tell()
  elseif cmd == "stats" then
    if arg == "reset" then C.db.stats = {}; C.db.unmatched = 0; say("Kill statistics cleared."); return end
    local lines = C.StatsLines()
    if #lines == 0 then say("No kills measured yet. Kill something whose level Gapwise has seen (target or mouseover).") end
    for _, l in ipairs(lines) do say(l) end
    if (C.db.unmatched or 0) > 0 then say(string.format("%d kill%s skipped (enemy level not seen or ambiguous). Grouped kills that gave 0 XP send no message and are not counted.", C.db.unmatched, C.db.unmatched == 1 and "" or "s")) end
  elseif cmd == "forget" then
    C.db.mobs, C.db.inst, C.db.mobCount = {}, {}, 0
    say("Learned enemy levels forgotten; dungeon ranges are back to the classic guide.")
  elseif cmd == "notify" then
    C.db.notify = arg ~= "off"
    say("Group warning " .. (C.db.notify and "on." or "off."))
  elseif cmd == "tooltip" then
    if arg == "group" or arg == "always" or arg == "off" then C.db.tooltip = arg end
    say("Tooltip line: " .. C.db.tooltip .. "  (/gap tooltip group|always|off)")
  elseif cmd == "reset" then
    C.db.pos = nil
    if C.ApplyPosition then C.ApplyPosition() end
    say("Window moved back to the middle.")
  else help() end
end

---------------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------------
local function isNum(v) return type(v) == "number" and v == v and v > -1e9 and v < 1e12 end

-- SavedVariables are checked on load: wrong types are dropped, sizes capped (a fresh table is built).
function C.Sanitize(db)
  if type(db) ~= "table" then db = {} end
  local out = {}
  out.notify = db.notify ~= false
  out.tooltip = (db.tooltip == "group" or db.tooltip == "always" or db.tooltip == "off") and db.tooltip or defaults.tooltip
  out.mobs, out.mobCount = {}, 0
  for name, m in pairs(type(db.mobs) == "table" and db.mobs or {}) do
    if type(name) == "string" and name ~= "" and #name <= 80 and type(m) == "table" and isNum(m.lo) and isNum(m.hi)
      and m.lo > 0 and m.hi >= m.lo then
      out.mobs[name] = { lo = math.floor(m.lo), hi = math.floor(m.hi), e = m.e and 1 or nil, t = isNum(m.t) and m.t or 0 }
      out.mobCount = out.mobCount + 1
    end
  end
  out.inst = {}
  for id, s in pairs(type(db.inst) == "table" and db.inst or {}) do
    if isNum(id) and type(s) == "table" and isNum(s.lo) and isNum(s.hi) and isNum(s.n) and s.lo > 0 and s.hi >= s.lo and s.n > 0 then
      local e = { lo = math.floor(s.lo), hi = math.floor(s.hi), names = {}, n = 0,
        name = type(s.name) == "string" and s.name:sub(1, 80) or nil, kind = (s.kind == "raid" or s.kind == "party") and s.kind or nil }
      if type(s.names) == "table" then
        for n in pairs(s.names) do
          if type(n) == "string" and e.n < C.MAX_INST_NAMES then e.names[n] = true; e.n = e.n + 1 end
        end
      else
        e.n = 1   -- older versions counted sightings, not enemies: count again from here
      end
      if e.n > 0 then out.inst[id] = e end
    end
  end
  out.stats = {}
  for key, b in pairs(type(db.stats) == "table" and db.stats or {}) do
    if BUCKET_TEXT[key] and type(b) == "table" and isNum(b.n) and isNum(b.got) and isNum(b.solo) and isNum(b.model)
      and b.n > 0 and b.got >= 0 and b.solo >= 0 and b.model >= 0 then
      out.stats[key] = { n = b.n, got = b.got, solo = b.solo, model = b.model }
    end
  end
  out.unmatched = isNum(db.unmatched) and db.unmatched >= 0 and math.floor(db.unmatched) or 0
  local p = db.pos
  if type(p) == "table" and type(p[1]) == "string" and (p[2] == nil or type(p[2]) == "string") and isNum(p[3] or 0) and isNum(p[4] or 0) then
    out.pos = { p[1], p[2], p[3], p[4] }
  end
  return out
end

function C.Init()
  GapwiseDB = C.Sanitize(GapwiseDB)
  C.db = GapwiseDB
  if C.db.mobCount > C.MAX_MOBS then C.PruneMobs() end
  if type(GapwiseCharDB) ~= "table" then GapwiseCharDB = {} end
  -- /gapwise always; the short /gap only when nothing else uses it
  SLASH_GAPWISE1 = "/gapwise"
  if C.SlashFree("/gap") then SLASH_GAPWISE2 = "/gap"; C.CMD = "/gap" else SLASH_GAPWISE2 = nil; C.CMD = "/gapwise" end
  SlashCmdList.GAPWISE = C.Slash
  if C.InitUI then C.InitUI() end
end

-- Is a slash command free (not used by the game or another addon)?
function C.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= C.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "GAPWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function C.OnEvent(_, e, a1, a2)
  if e == "PLAYER_LOGIN" then C.Init(); return end
  if e == "PLAYER_ENTERING_WORLD" and (a1 or a2) and not secret(a1, a2) then
    local t = GetTime and GetTime()
    if type(t) == "number" then C.quietUntil = t + C.QUIET end
  end
  if not C.db then return end
  if e == "PLAYER_REGEN_ENABLED" then C.Flush()
  elseif e == "CHAT_MSG_COMBAT_XP_GAIN" then C.OnXP(a1)
  elseif e == "UPDATE_MOUSEOVER_UNIT" then C.SeeUnit("mouseover")
  elseif e == "PLAYER_TARGET_CHANGED" then C.SeeUnit("target")
  elseif e == "NAME_PLATE_UNIT_ADDED" then
    if type(a1) == "string" and not secret(a1) then C.SeeUnit(a1) end
  elseif e == "GROUP_ROSTER_UPDATE" or e == "PLAYER_ENTERING_WORLD" or e == "ZONE_CHANGED_NEW_AREA" or e == "UNIT_LEVEL" or e == "PLAYER_LEVEL_UP" then
    if e == "UNIT_LEVEL" and (type(a1) ~= "string" or secret(a1) or not (a1:find("^party") or a1:find("^raid") or a1 == "player")) then return end
    C.CheckGroup(e == "PLAYER_ENTERING_WORLD" and (a1 or a2) and true or false)
    if C.RefreshWindow then C.RefreshWindow() end
  end
end

C.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "CHAT_MSG_COMBAT_XP_GAIN", "UPDATE_MOUSEOVER_UNIT",
  "PLAYER_TARGET_CHANGED", "NAME_PLATE_UNIT_ADDED", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
  "UNIT_LEVEL", "PLAYER_LEVEL_UP" }) do C.frame:RegisterEvent(e) end
C.frame:SetScript("OnEvent", C.OnEvent)
