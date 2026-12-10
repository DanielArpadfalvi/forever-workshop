-- Group (from Gapwise and Closewise, the core of each).
-- Levels: Forever gives NOBODY kill XP in a dungeon when a group member is more than 12 levels above the enemy, and
-- kill XP is shared by level (enemies grey to the highest member give the others half). From the group's levels this
-- says what a dungeon (the one you are in, or one you plan) costs, and warns once, out of combat, when the spread
-- costs kill XP. Server notices: the server's own shutdown and restart lines become a countdown that survives /reload,
-- with notices at 10, 5, 2 and 1 minute and what still fits (Hearthstone, rested area); /ew restart <min> sets one by
-- hand. The server's own lines are not repeated in chat (they go to the notice list); the marks are. Read only: it
-- never posts to chat channels.
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, bool, call, api, isSecret = EW.str, EW.num, EW.bool, EW.call, EW.api, EW.isSecret

local M = EW:RegisterModule({ id = "group", name = "Group", tab = "group", order = 80, standalone = { "Gapwise", "Closewise" } })
if not M then return end
M.GAP = 12                  -- Forever: kill XP is nullified when a member is MORE than this many levels above the enemy
M.MAX_EPISODES = 20         -- server notices kept in the log
M.MAX_LEFT = 24 * 3600      -- a notice further out than this is not believed
M.MARKS = { 600, 300, 120, 60 }
M.REMIND = 120              -- the mark that also says to log out yourself
M.MOVED = 90                -- a later notice this far from the current deadline moves it
M.SAME = 120                -- two log rows this close together are one notice
M.AFTER_END = 90            -- still online this long after the deadline: the shutdown did not reach you
M.UNKNOWN_TTL = 1800        -- a notice without a time is forgotten after this
M.HEARTH = 6948
M.MAX_TEXT = 160

-- Classic dungeon enemy level ranges (trash to last boss), as Gapwise ships them.
M.DUNGEONS = {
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
for _, d in ipairs(M.DUNGEONS) do BY_ID[d.id] = d end

local S = EW.S
local Wall = EW.Wall
local session = { alerted = {} }
M.session = session

function M.MaxLevel()
  local n = num(call(api(nil, "GetMaxPlayerLevel")))
  if n and n > 0 then return math.min(n, EW.MAX_LEVEL) end
  return EW.MAX_LEVEL
end

-- The XP model (classic formulas, plus Forever's 12-level dungeon rule) ---------------------------------------------------
function M.GrayLevel(L)
  if L <= 5 then return 0 end
  if L <= 39 then return L - 5 - math.floor(L / 10) end
  if L <= 59 then return L - 1 - math.floor(L / 5) end
  return L - 9
end

function M.ZeroDiff(L)
  if L < 8 then return 5 elseif L < 10 then return 6 elseif L < 12 then return 7 elseif L < 16 then return 8
  elseif L < 20 then return 9 elseif L < 30 then return 11 elseif L < 40 then return 12 elseif L < 45 then return 13
  elseif L < 50 then return 14 elseif L < 55 then return 15 elseif L < 60 then return 16 end
  return 17
end

-- Classic kill XP of one enemy for a player of level L, before rested bonus and group split.
function M.BaseXP(L, mob)
  if type(L) ~= "number" or type(mob) ~= "number" or L < 1 or mob < 1 then return 0 end
  if mob >= L then
    local d = math.min(mob - L, 4)
    return math.floor(((L * 5 + 45) * (20 + d) / 10 + 1) / 2)
  end
  if mob > M.GrayLevel(L) then
    local zd = M.ZeroDiff(L)
    return math.floor((L * 5 + 45) * (zd + mob - L) / zd)
  end
  return 0
end

function M.MobXP(L, mob, elite) return M.BaseXP(L, mob) * (elite and 2 or 1) end

function M.GroupRate(n, raid)
  if raid then return 1 end
  if n <= 2 then return 1 elseif n == 3 then return 1.166 elseif n == 4 then return 1.3 end
  return 1.4
end

local function highest(members)
  local top
  for _, m in ipairs(members) do if not top or m.level > top.level then top = m end end
  return top
end
M.Highest = highest

-- XP one member gets for one enemy in this group: { xp, solo, reason, by }; reason: ok | gap (12-level rule) |
-- grey (grey to this member) | greyhigh (grey to a higher member: half) | max (member at max level) | none.
function M.Share(members, who, mob, elite, ctx)
  ctx = ctx or {}
  if not who or not members or #members == 0 or type(mob) ~= "number" then return { xp = 0, solo = 0, reason = "none" } end
  local solo = M.MobXP(who.level, mob, elite)
  if who.level >= M.MaxLevel() then return { xp = 0, solo = 0, reason = "max" } end
  local top = highest(members)
  if ctx.instance and top.level - mob > M.GAP then return { xp = 0, solo = solo, reason = "gap", by = top } end
  if mob <= M.GrayLevel(who.level) then return { xp = 0, solo = 0, reason = "grey" } end
  local notGrey, sum = nil, 0
  for _, m in ipairs(members) do
    sum = sum + m.level
    if mob > M.GrayLevel(m.level) and (not notGrey or m.level > notGrey.level) then notGrey = m end
  end
  local xp = M.MobXP(notGrey.level, mob, elite)
  local rate = M.GroupRate(#members, ctx.raid) * who.level / sum
  if top ~= notGrey and top.level > notGrey.level then
    return { xp = math.floor(xp * rate / 2) + 1, solo = solo, reason = "greyhigh", by = top }
  end
  return { xp = math.floor(xp * rate), solo = solo, reason = "ok" }
end

-- Enemy levels at or below this give nobody kill XP in a dungeon with this highest level.
function M.ZeroUpTo(topLevel) return topLevel - M.GAP - 1 end

-- What a group gets from a dungeon's enemy range: { state = full|some|most|none|unknown, zeroUpTo, zeroShare,
-- maxHelper, top, over, greyFor }.
function M.Verdict(members, range)
  local out = { over = {}, greyFor = {} }
  if not members or #members == 0 or not range then out.state = "unknown"; return out end
  local top = highest(members)
  out.top = top
  out.zeroUpTo = M.ZeroUpTo(top.level)
  out.maxHelper = range.lo + M.GAP
  local total = range.hi - range.lo + 1
  local zero = 0
  if out.zeroUpTo >= range.lo then zero = math.min(out.zeroUpTo, range.hi) - range.lo + 1 end
  out.zeroShare = total > 0 and zero / total or 0
  for _, m in ipairs(members) do
    if m.level > out.maxHelper then out.over[#out.over + 1] = m end
    if m.level < M.MaxLevel() and range.hi <= M.GrayLevel(m.level) then out.greyFor[#out.greyFor + 1] = m end
  end
  if zero == 0 then out.state = "full" elseif zero >= total then out.state = "none"
  elseif out.zeroShare < 0.5 then out.state = "some" else out.state = "most" end
  return out
end

-- Reference enemy level: the middle of the dungeon, or the lowest levelling member.
function M.RefLevel(members, range)
  if range then return math.floor((range.lo + range.hi) / 2) end
  local low
  for _, m in ipairs(members or {}) do if m.level < M.MaxLevel() and (not low or m.level < low) then low = m.level end end
  return low
end

-- Reading the group -----------------------------------------------------------------------------------------------------
local function inRaid() return call(api(nil, "IsInRaid")) == true end

-- Connected members with readable names and levels (you included), and how many could not be read.
function M.Roster()
  local out, units, missing = {}, {}, 0
  local n = num(call(api(nil, "GetNumGroupMembers"))) or 0
  n = math.min(math.floor(n), 40)
  if n > 1 and inRaid() then
    for i = 1, n do units[#units + 1] = "raid" .. i end
  else
    units[1] = "player"
    for i = 1, math.max(0, math.min(n - 1, 4)) do units[#units + 1] = "party" .. i end
  end
  for _, u in ipairs(units) do
    local online = u == "player" or bool(call(api(nil, "UnitIsConnected"), u)) ~= false
    if online then
      local key = EW.UnitKey(u)
      local level = num(call(api(nil, "UnitLevel"), u))
      if key and level and level > 0 then
        out[#out + 1] = { name = key:gsub("%-.*$", ""), key = key, level = math.floor(level), unit = u, me = key == EW.key }
      else
        missing = missing + 1
      end
    end
  end
  return out, missing
end

function M.Context()
  local ctx = { raid = inRaid() }
  local isIn, kind = call(api(nil, "IsInInstance"))
  kind = str(kind)
  if bool(isIn) and (kind == "party" or kind == "raid") then
    ctx.instance, ctx.kind = true, kind
    local name, _, _, _, _, _, _, id = call(api(nil, "GetInstanceInfo"))
    ctx.name, ctx.id = str(name), num(id)
  end
  return ctx
end

function M.Range(d)
  local g = d and ((d.id and BY_ID[d.id]) or (d.lo and d))
  if g and g.lo then return { lo = g.lo, hi = g.hi } end
end

-- The dungeon in focus: the one you are in, else the planned one.
function M.Target()
  local ctx = M.Context()
  if ctx.instance and ctx.kind == "party" then
    local d = ctx.id and BY_ID[ctx.id]
    return { id = ctx.id, name = ctx.name or (d and d.name) or "this dungeon", here = true }
  end
  return session.plan
end

function M.FindDungeon(text)
  text = (text or ""):lower():match("^%s*(.-)%s*$")
  if text == "" then return nil end
  for _, d in ipairs(M.DUNGEONS) do if d.key == text then return d end end
  for _, d in ipairs(M.DUNGEONS) do if d.name:lower():find(text, 1, true) then return d end end
end

local function rangeText(r) if not r then return "enemy levels unknown" end return string.format("enemies %d-%d", r.lo, r.hi) end
M.RangeText = rangeText
M.REASON = { gap = "no XP: 12-level rule", grey = "no XP: grey to them", greyhigh = "half: grey to the highest", max = "max level" }

-- What the tab and /ew group check show: { members, missing, target, range, verdict, rows, lines }.
function M.GroupSummary()
  local members, missing = M.Roster()
  local target = M.Target()
  local range = target and M.Range(target) or nil
  local ctx = { instance = target ~= nil, raid = inRaid() }
  local s = { members = members, missing = missing, target = target, range = range, rows = {}, lines = {} }
  local ref = M.RefLevel(members, range)
  s.ref = ref
  for _, m in ipairs(members) do
    local sh = ref and M.Share(members, m, ref, range ~= nil, ctx) or { xp = 0, solo = 0, reason = "none" }
    s.rows[#s.rows + 1] = { member = m, share = sh, pct = sh.solo > 0 and math.floor(sh.xp / sh.solo * 100 + 0.5) or nil }
  end
  local lines = s.lines
  if #members < 2 and missing == 0 then
    lines[1] = "Solo: every kill gives you the full amount."
    if target and range then lines[2] = string.format("%s: %s. Anyone above level %d in your group would cost kill XP.", target.name, rangeText(range), range.lo + M.GAP) end
    return s
  end
  local top = highest(members)
  local anyLeveling = false
  for _, m in ipairs(members) do if m.level < M.MaxLevel() then anyLeveling = true end end
  if not anyLeveling then
    lines[1] = missing > 0 and "Every readable member is at max level." or "Everyone is at max level: no kill XP to lose."
  elseif target and range then
    local v = M.Verdict(members, range)
    s.verdict = v
    lines[1] = string.format("%s: %s.", target.name, rangeText(range))
    if v.state == "full" then
      lines[2] = string.format("Every kill can give XP: the highest member (%d) is within 12 levels of the weakest enemies.", top.level)
    elseif v.state == "none" then
      lines[2] = string.format("No kill gives anyone XP while a level %d is in the group (12-level rule). Quest turn-ins still count.", top.level)
    else
      lines[2] = string.format("Enemies of level %d and below give nobody XP (%d%% of the range) because a level %d is in the group.",
        v.zeroUpTo, math.floor(v.zeroShare * 100 + 0.5), top.level)
    end
    if v.state ~= "full" then lines[#lines + 1] = string.format("For full XP everyone should be level %d or lower.", v.maxHelper) end
    if #v.greyFor > 0 then
      local names = {}
      for _, m in ipairs(v.greyFor) do names[#names + 1] = m.name .. " (" .. m.level .. ")" end
      lines[#lines + 1] = "The whole dungeon is grey to " .. table.concat(names, ", ") .. "."
    end
  else
    local low = M.RefLevel(members, nil)
    if low and top.level - low > M.GAP then
      lines[1] = string.format("In a dungeon, enemies of level %d and below would give nobody XP (a level %d is in the group; the lowest member is %d).",
        M.ZeroUpTo(top.level), top.level, low)
    else
      lines[1] = string.format("Level spread %d-%d: the 12-level rule does not hit enemies at the lowest member's level.", low or top.level, top.level)
    end
    lines[#lines + 1] = "Outdoors kill XP is shared by level; the highest member takes the biggest part."
  end
  if missing > 0 then lines[#lines + 1] = EW.Plural(missing, "member") .. " not readable yet (level or name hidden): this may change." end
  return s
end

-- /ew group <level>: what a member of that level does to each dungeon.
function M.LevelReport(level)
  local full, part, none = {}, {}, {}
  for _, d in ipairs(M.DUNGEONS) do
    local v = M.Verdict({ { name = "x", level = level } }, M.Range(d))
    local bucket = v.state == "full" and full or (v.state == "none" and none or part)
    bucket[#bucket + 1] = d.name
  end
  local out = { string.format("With a level %d in the group, dungeon enemies of level %d and below give nobody kill XP.", level, M.ZeroUpTo(level)) }
  if #full > 0 then out[#out + 1] = "Full XP: " .. table.concat(full, ", ") end
  if #part > 0 then out[#out + 1] = "Partly: " .. table.concat(part, ", ") end
  if #none > 0 then out[#out + 1] = "No kill XP: " .. table.concat(none, ", ") end
  return out
end

-- The once-per-situation warning. silent: remember the situation without a notice (login and /reload stay quiet).
function M.CheckGroup(silent)
  local members = M.Roster()
  if #members < 2 then session.alerted = {}; return nil end
  local top = highest(members)
  local low = M.RefLevel(members, nil)
  if not low then return nil end   -- everyone at max level
  local target = M.Target()
  local range = target and M.Range(target)
  local key, text
  if target and range then
    local v = M.Verdict(members, range)
    if v.state == "full" then return nil end
    key = string.format("%s:%s:%d", tostring(target.id or target.name), top.key, top.level)
    local who = top.me and "you are" or (top.name .. " is")
    if v.state == "none" then
      text = string.format("%s: no kill gives anyone XP while %s in the group (level %d, 12-level rule). Quests still count.", target.name, who, top.level)
    else
      text = string.format("%s: enemies of level %d and below give nobody XP while %s in the group (level %d).", target.name, v.zeroUpTo, who, top.level)
    end
  else
    if top.level - low <= M.GAP then return nil end
    key = string.format("world:%s:%d:%d", top.key, top.level, low)
    text = string.format("%s level %d: in a dungeon, enemies of level %d and below would give nobody XP (the lowest member is %d).",
      top.me and "You are" or (top.name .. " is"), top.level, M.ZeroUpTo(top.level), low)
  end
  if session.alerted[key] then return nil end
  session.alerted[key] = true
  if silent then return nil end
  EW:Notify("group", "spread", text)
  return text
end

-- Server notices (Closewise) --------------------------------------------------------------------------------------------
-- Display text: colours, links and textures out, control characters and "|" dropped, cut without splitting a character.
function M.Clean(s, n)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  s = s:gsub("[%c]", " "):gsub("|", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s%s+", " ")
  if s == "" then return nil end
  return EW.Cut(s, n or M.MAX_TEXT)
end

-- 12:34, or 1:02:03
function M.Clock(secs)
  secs = num(secs)
  if not secs then return "?" end
  secs = math.floor(math.max(0, secs))
  local h, m, s = math.floor(secs / 3600), math.floor(secs % 3600 / 60), secs % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end
-- "12 min", "1 h 05 min", "under a minute": rounded down, so the time left is never overstated
function M.Mins(secs)
  secs = num(secs)
  if not secs then return "?" end
  if secs < 60 then return "under a minute" end
  local m = math.floor(secs / 60)
  if m < 60 then return m .. " min" end
  return string.format("%d h %02d min", math.floor(m / 60), m % 60)
end

local function unitSecs(u)
  u = u:lower()
  if u == "h" or u == "hr" or u == "hrs" or u == "hour" or u == "hours" then return 3600 end
  if u == "m" or u == "min" or u == "mins" or u == "minute" or u == "minutes" then return 60 end
  if u == "s" or u == "sec" or u == "secs" or u == "second" or u == "seconds" then return 1 end
end

-- What follows "12:30" when it is a time of day, not a countdown: "12:30 PM", "12:30 PST", "12:30 server time".
M.ZONES = { "pst", "pdt", "est", "edt", "cst", "cdt", "mst", "mdt", "utc", "gmt", "bst", "cet", "cest", "eet", "eest",
  "aest", "aedt", "server time", "realm time" }
local function clockAfter(rest)
  rest = rest:lower()
  if rest:find("^%s*[ap]%.?m%f[%A]") or rest:find("^%s*[ap]%.?m%.?$") then return true end
  for _, z in ipairs(M.ZONES) do
    if rest:find("^%s*" .. z .. "%f[%A]") or rest:find("^%s*" .. z .. "$") then return true end
  end
  return false
end

-- A duration at the start of s: "15:00", "1:00:00", "15 minutes", "1 hour 30 minutes", "14 Minute(s) 59 Second(s)",
-- "2 min, 30 sec". Words after the duration end it. "11:30 PM" or "12:30 PST" is a time of day, never a duration.
function M.ParseDuration(s)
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
    local a, e3, digits, unit = s:find("^(%d+)%s*(%a+)", pos)
    if not a then break end
    local per = unitSecs(unit)
    if not per or seen[per] then break end
    seen[per] = true
    total = total + tonumber(digits) * per
    n = n + 1
    pos = e3 + 1
    local _, ps = s:find("^%(s%)", pos)
    if ps then pos = ps + 1 end
    local _, sep = s:find("^%s*,?%s*and%s+", pos)
    if not sep then _, sep = s:find("^%s*,%s*", pos) end
    if not sep then _, sep = s:find("^%s+", pos) end
    if not sep then break end
    pos = sep + 1
  end
  if n > 0 then return total end
end

M.FILLERS = { "approximately", "approx%.?", "about", "around", "roughly", "~" }
-- The first duration after the word "in" ("Shutdown in 15:00", "restart in approximately 15 minutes").
function M.FindDuration(low)
  local pos = 1
  while true do
    local a, e = low:find("%f[%a]in%s+", pos)
    if not a then return nil end
    local rest = low:sub(e + 1)
    local changed = true
    while changed do
      changed = false
      for _, w in ipairs(M.FILLERS) do
        local _, fe = rest:find("^" .. w .. "%s*")
        if fe then rest = rest:sub(fe + 1); changed = true end
      end
    end
    local secs = M.ParseDuration(rest)
    if secs then return secs end
    pos = e + 1
  end
end

M.EXCLUDE = { "instance", "battleground", "arena", "dungeon", "raid group", "your group", "party" }

-- A system line -> nil (not a server notice), or { kind = "shutdown"|"restart", secs } / { cancel = true } /
-- { unknown = true } (announced, no time given).
function M.ParseNotice(text)
  local clean = M.Clean(text, 400)
  if not clean then return nil end
  local low = clean:lower()
  local kind
  if low:find("restart") then kind = "restart"
  elseif low:find("shut%s*down") or low:find("shutting%s+down") or low:find("maintenance") then kind = "shutdown" end
  if not kind then return nil end
  -- "This instance will shut down in 1 min" is not the server. A server or realm line that only mentions dungeons after
  -- its shutdown words still is.
  local key = math.min(low:find("restart") or 9999, low:find("shut") or 9999, low:find("maintenance") or 9999)
  local official = low:find("server", 1, true) or low:find("realm", 1, true)
  for _, w in ipairs(M.EXCLUDE) do
    local at = low:find(w, 1, true)
    if at and not (official and at > key) then return nil end
  end
  local short = EW.Cut(clean, M.MAX_TEXT)
  if low:find("cancel") then return { kind = kind, cancel = true, text = short } end
  local secs = M.FindDuration(low)
  if secs then
    if secs < 1 or secs > M.MAX_LEFT then return nil end
    return { kind = kind, secs = secs, text = short }
  end
  -- no time: only a line that names the server counts (the yellow "urgent issue" broadcast)
  if official then return { kind = kind, unknown = true, text = short } end
  return nil
end

function M.Active() return M.g and M.g.active or nil end
function M.Left(now)
  local a = M.Active()
  if not a or not a.deadline then return nil end
  return a.deadline - (num(now) or Wall())
end

-- One timer for the next mark and one for the end; rescheduling a key makes the older timer do nothing.
local function schedule()
  EW:Cancel("group:mark"); EW:Cancel("group:end")
  local a = M.Active()
  if not a then return end
  local now = Wall()
  if a.deadline then
    local left = a.deadline - now
    a.fired = type(a.fired) == "table" and a.fired or {}
    for _, mark in ipairs(M.MARKS) do
      -- the server repeats its line exactly on the minute ("Shutdown in 10:00"): a repeat that lands right on a mark (or
      -- a second past it) still gets that mark; a notice (or a countdown by hand) that starts at the mark does not repeat
      -- itself with it. A mark held for combat or the quiet seconds is not scheduled again.
      local edge = (num(a.len) and a.len > mark) and 2 or 0
      if left > mark - edge and not a.fired[mark] and mark ~= session.pendingMark and mark ~= session.quietMark then
        EW:After("group:mark", left - mark, function() M.OnMark(mark) end); break
      end
    end
    EW:After("group:end", math.max(0, left + M.AFTER_END), function() M.Finish("online") end)
  else
    EW:After("group:end", math.max(0, (a.first + M.UNKNOWN_TTL) - now), function() M.Finish("unknown") end)
  end
end
M.Schedule = schedule

local function sameEpisode(e, deadline, kind)
  return e and e.deadline and deadline and e.kind == kind and math.abs(e.deadline - deadline) <= M.SAME
end

-- Moves the running notice into the log. how: online, ended (the deadline passed while away), cancelled, unknown,
-- dismissed (cleared by hand).
M.HOW_TEXT = { online = "still online after the deadline", ended = "the deadline passed while you were away",
  cancelled = "cancelled", unknown = "no time was given", dismissed = "cleared by you" }
function M.Finish(how, now)
  local a = M.Active()
  if not a then return false end
  now = num(now) or Wall()
  M.g.active = nil
  session.pendingMark, session.quietMark = nil, nil
  EW:Cancel("group:mark"); EW:Cancel("group:end"); EW:Cancel("group:markq")
  if not a.manual then
    local h = M.g.history
    local last = h[#h]
    local row = { kind = a.kind, first = a.first, deadline = a.deadline, len = a.len, moved = a.moved, how = how, off = a.lastOnline,
      back = (how == "ended") and now or nil }
    if sameEpisode(last, row.deadline, row.kind) then
      last.first = math.min(last.first or row.first, row.first)
      last.len = math.max(last.len or 0, row.len or 0)
      last.how, last.off, last.back = row.how, row.off or last.off, row.back or last.back
    else
      h[#h + 1] = row
      while #h > M.MAX_EPISODES do table.remove(h, 1) end
    end
  end
  EW:Changed("group")
  return true
end

function M.Headline(now)
  local a = M.Active()
  if not a then return nil end
  local what = (a.kind == "restart") and "Server restart" or "Server shutdown"
  if a.manual then what = "Shutdown (set by you)" end
  if not a.deadline then return what .. " announced, no time given" end
  local left = a.deadline - (num(now) or Wall())
  if left <= 0 then return what .. ": the time is up" end
  return what .. " in " .. M.Clock(left)
end

function M.OnNotice(n, now)
  if type(n) ~= "table" then return false end
  now = num(now) or Wall()
  local a = M.Active()
  local what = n.kind == "restart" and "Server restart" or "Server shutdown"
  if n.cancel then
    -- one notice can be worded both ways ("will shut down in 15 minutes", then "Restart in 15:00"): a cancel of any
    -- wording this notice was given ends it; a wording never seen does not
    local seen = a and type(a.seen) == "table" and a.seen[n.kind]
    if a and not a.manual and (a.kind == n.kind or seen or not a.deadline) then
      local kind = a.kind
      M.Finish("cancelled", now)
      EW:Notify("group", "countdown", (kind == "restart" and "Server restart" or "Server shutdown") .. " cancelled.", "low")
      return true
    end
    return false
  end
  if a and not a.manual then
    a.seen = type(a.seen) == "table" and a.seen or {}
    a.seen[a.kind] = true
    a.seen[n.kind] = true
  end
  if n.unknown then
    if a then return false end   -- a running countdown is not replaced by a line without a time
    M.g.active = { kind = n.kind, first = now, text = n.text }
    schedule()
    EW:Notify("group", "countdown", what .. " announced, no time given yet.", "low")
    EW:Changed("group")
    return true
  end
  local deadline = now + n.secs
  if a and not a.manual and a.deadline then
    if n.kind == "restart" then a.kind = "restart" end   -- "restart" is the more exact word
    if math.abs(deadline - a.deadline) <= M.MOVED then
      -- the later notices are more precise (15:00, then 10:00 ...): follow them within the tolerance
      a.repeats = (a.repeats or 0) + 1
      a.deadline, a.last = deadline, now
      schedule()
      EW:Changed("group")
      return true
    end
    a.moved = (a.moved or 0) + 1
    a.fired = nil   -- a new deadline: its marks come again
    a.deadline, a.last = deadline, now
    schedule()
    EW:Notify("group", "countdown", string.format("%s moved: now in %s.", a.kind == "restart" and "Server restart" or "Server shutdown", M.Mins(n.secs)), "low")
    EW:Changed("group")
    return true
  end
  if a and not a.manual and not a.deadline then
    a.deadline, a.len, a.last, a.kind = deadline, n.secs, now, n.kind
    a.text = n.text or a.text
  else
    -- new (a countdown set by hand is replaced by the server's)
    M.g.active = { kind = n.kind, first = now, deadline = deadline, len = n.secs, text = n.text }
  end
  session.pendingMark, session.quietMark = nil, nil
  schedule()
  local top = M.TopAdvice(now)
  EW:Notify("group", "countdown", string.format("%s in %s.%s", what, M.Mins(n.secs), top and (" " .. top[1]) or ""), "low")
  EW:Changed("group")
  return true
end

-- A system line. Cheap rejection first: most system lines never get past the first find.
function M.OnSystemText(text)
  local s = str(text)
  if not s or #s > 600 then return false end
  local low = s:lower()
  if not (low:find("shut", 1, true) or low:find("restart", 1, true) or low:find("maintenance", 1, true)) then return false end
  local n = M.ParseNotice(s)
  if not n then return false end
  return M.OnNotice(n)
end

-- A mark (10, 5, 2, 1 minutes). Held in combat and in the quiet seconds after login; a held mark whose deadline has since
-- moved later, or that belonged to an earlier notice, is dropped: the new deadline's own timer brings it on time.
function M.OnMark(mark)
  local a = M.Active()
  if not a then session.pendingMark = nil; return end
  local left = M.Left()
  if not left or left <= 0 or left > mark + 5 then
    if session.pendingMark == mark then session.pendingMark = nil end
    return
  end
  if EW:InCombat() then session.pendingMark = mark; schedule(); return end
  session.pendingMark = nil
  if EW:InQuiet() then
    session.quietMark = mark
    EW:After("group:markq", math.max(0, (EW.quietUntil or 0) - EW.Now()) + 0.5, function() session.quietMark = nil; M.OnMark(mark) end)
    schedule()
    return
  end
  a.fired = type(a.fired) == "table" and a.fired or {}
  if a.fired[mark] then schedule(); return end
  a.fired[mark] = true
  local what = a.kind == "restart" and "Server restart" or "Server shutdown"
  if a.manual then what = "Your shutdown countdown" end
  -- the clock has whole seconds: a mark on time can read a second short ("in 9 min" at the 10-minute mark)
  local shown = (left >= mark - 5) and math.max(left, mark) or left
  local text = what .. " in " .. M.Mins(shown) .. "."
  if mark == M.REMIND then text = text .. " Logging out yourself now is the safe choice." end
  EW:Notify("group", "countdown", text, "high")
  schedule()
  EW:Changed("group")
end

-- A countdown you set yourself (a notice you saw before logging in, a planned maintenance).
function M.SetManual(minutes, now)
  minutes = num(tonumber(minutes))
  if not minutes or minutes < 1 or minutes > 240 then return false, "give the minutes left, 1 to 240" end
  local a = M.Active()
  if a and not a.manual then return false, "a server notice is already running" end
  now = num(now) or Wall()
  minutes = math.floor(minutes)
  M.g.active = { kind = "shutdown", first = now, deadline = now + minutes * 60, len = minutes * 60, manual = true, text = "set by you" }
  session.pendingMark, session.quietMark = nil, nil
  schedule()
  EW:Changed("group")
  return true
end

function M.Clear(now)
  local a = M.Active()
  if not a then return false end
  if a.manual then
    M.g.active = nil
    session.pendingMark, session.quietMark = nil, nil
    EW:Cancel("group:mark"); EW:Cancel("group:end"); EW:Cancel("group:markq")
    EW:Changed("group")
    return true
  end
  return M.Finish("dismissed", now)
end

-- At login: a notice that ran out while away goes into the log; one still running is picked up again.
function M.Resume(now)
  now = num(now) or Wall()
  local a = M.Active()
  if not a then return end
  if a.deadline and a.deadline <= now then M.Finish(a.manual and "dismissed" or "ended", now)
  elseif not a.deadline and now - a.first >= M.UNKNOWN_TTL then M.Finish("unknown", now)
  else schedule() end
end

-- Hearthstone cooldown left in seconds: 0 = ready; nil (+ "none" or "unknown") when not carried or not readable.
function M.HearthLeft()
  local count = num(call(api("C_Item", "GetItemCount"), M.HEARTH))
  if not count then return nil, "unknown" end
  if count < 1 then return nil, "none" end
  local f = api("C_Container", "GetItemCooldown") or api("C_Item", "GetItemCooldown")
  if not f then return nil, "unknown" end
  local start, dur = call(f, M.HEARTH)
  if type(start) == "table" and not isSecret(start) then start, dur = start.startTime, start.duration end
  start, dur = num(start), num(dur)
  if not start or not dur then return nil, "unknown" end
  -- a duration of 1.5 s or less is the global cooldown of a spell just cast, not the Hearthstone's own
  if start <= 0 or dur <= 1.5 then return 0 end
  local now = num(call(GetTime))
  if not now then return nil, "unknown" end
  return math.max(0, start + dur - now)
end

-- What still fits, most important first: { text, tone } with tone bad | warn | good | info.
function M.Advice(now)
  now = num(now) or Wall()
  local a = M.Active()
  local out = {}
  if not a then return out end
  local left = a.deadline and (a.deadline - now) or nil
  local hs = M.HearthLeft()
  if hs then
    if hs <= 0 then out[#out + 1] = { "Hearthstone: ready.", "good" }
    elseif left and hs > left then out[#out + 1] = { "Hearthstone: ready in " .. M.Mins(hs) .. ", after the " .. a.kind .. ".", "bad" }
    else out[#out + 1] = { "Hearthstone: ready in " .. M.Mins(hs) .. (left and (", before the " .. a.kind) or "") .. ".", "warn" } end
  end
  local level = num(call(api(nil, "UnitLevel"), "player"))
  local resting = bool(call(api(nil, "IsResting")))
  if level and level < EW.MAX_LEVEL and resting ~= nil then
    if resting then out[#out + 1] = { "You are in a rested area: a good place to log out.", "good" }
    else out[#out + 1] = { "Not in a rested area: rested XP builds faster after logging out in an inn or a city.", "info" } end
  end
  return out
end

function M.TopAdvice(now)
  local lines = M.Advice(now)
  for _, tone in ipairs({ "bad", "warn" }) do
    for _, l in ipairs(lines) do if l[2] == tone then return l end end
  end
  return lines[1]
end

function M.EpisodeLine(e)
  local d = str(call(rawget(_G, "date"), "%Y-%m-%d %H:%M", e.first)) or "?"
  local s = d .. "  " .. (e.kind == "restart" and "restart" or "shutdown")
  s = s .. (e.len and (", " .. M.Mins(e.len) .. " notice") or ", no time given")
  if (e.moved or 0) > 0 then s = s .. ", moved " .. EW.Plural(e.moved, "time") end
  return s .. ", " .. (M.HOW_TEXT[e.how] or "?")
end

-- Saved data -------------------------------------------------------------------------------------------------------------
local KINDS = { shutdown = true, restart = true }
local function goodTime(t) t = num(t); if t and t > 1000000000 and t < 4000000000 then return math.floor(t) end end
local function cleanFired(t)
  if type(t) ~= "table" then return nil end
  local out
  for _, mark in ipairs(M.MARKS) do if t[mark] == true then out = out or {}; out[mark] = true end end
  return out
end

function M:Sanitize(kind, old)
  if kind ~= "global" then return {} end
  old = old or {}
  local active
  local a = old.active
  if type(a) == "table" and KINDS[a.kind] and goodTime(a.first) then
    local deadline = goodTime(a.deadline)
    if (a.deadline == nil or deadline) and not (deadline and deadline - a.first > M.MAX_LEFT + 600) then
      local len = num(a.len)
      if len and (len < 1 or len > M.MAX_LEFT) then len = nil end
      local seen
      if type(a.seen) == "table" then for k in pairs(KINDS) do if a.seen[k] == true then seen = seen or {}; seen[k] = true end end end
      active = { kind = a.kind, first = goodTime(a.first), deadline = deadline, len = len and math.floor(len) or nil, seen = seen,
        text = M.Clean(a.text), manual = a.manual == true or nil, moved = S.int(a.moved, 0, 1000), repeats = S.int(a.repeats, 0, 100000),
        lastOnline = goodTime(a.lastOnline), last = goodTime(a.last), fired = cleanFired(a.fired) }
    end
  end
  local hist = {}
  if type(old.history) == "table" then
    for i = math.max(1, #old.history - M.MAX_EPISODES + 1), #old.history do
      local e = old.history[i]
      if type(e) == "table" and KINDS[e.kind] and goodTime(e.first) and M.HOW_TEXT[e.how] then
        local len = num(e.len)
        if len and (len < 1 or len > M.MAX_LEFT) then len = nil end
        hist[#hist + 1] = { kind = e.kind, first = goodTime(e.first), deadline = goodTime(e.deadline), len = len and math.floor(len) or nil,
          moved = S.int(e.moved, 0, 1000), how = e.how, off = goodTime(e.off), back = goodTime(e.back) }
      end
    end
  end
  return { active = active, history = hist }
end

-- Events -----------------------------------------------------------------------------------------------------------------
function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  session.alerted = {}
  EW:On("CHAT_MSG_SYSTEM", M, function(_, _, text) M.OnSystemText(text) end)
  EW:On("SYSMSG", M, function(_, _, text) M.OnSystemText(text) end)
  EW:On("PLAYER_REGEN_ENABLED", M, function()
    if session.pendingMark then M.OnMark(session.pendingMark) end
  end)
  EW:On("PLAYER_LOGOUT", M, function() local a = M.Active(); if a then a.lastOnline = Wall() end end)
  local function check(_, e, a1, a2)
    if e == "UNIT_LEVEL" then
      local u = str(a1)
      if not u or not (u:find("^party") or u:find("^raid") or u == "player") then return end
    end
    M.CheckGroup(e == "PLAYER_ENTERING_WORLD" and (a1 == true or a2 == true))
    EW:Changed("group")
  end
  for _, e in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "UNIT_LEVEL", "PLAYER_LEVEL_UP" }) do
    EW:On(e, M, check)
  end
  EW:On("BAG_UPDATE_COOLDOWN", M, function() if M.Active() then EW:Changed("group") end end)
end

function M:OnEnable()
  M.Resume()
  M.CheckGroup(true)   -- the group you log in with is not news
end

function M:OnDisable() session.pendingMark, session.quietMark = nil, nil end

-- Summary, window, slash ---------------------------------------------------------------------------------------------------
function M:Summary()
  local out = {}
  local head = M.Headline()
  if head then out[#out + 1] = head .. "." end
  local s = M.GroupSummary()
  if #s.members > 1 then
    local top, low = highest(s.members), M.RefLevel(s.members, nil)
    if low and s.target and s.verdict and s.verdict.state ~= "full" then
      out[#out + 1] = string.format("Group: %s, enemies of level %d and below give nobody XP.", s.target.name, s.verdict.zeroUpTo)
    elseif low and top.level - low > M.GAP then
      out[#out + 1] = string.format("Group: levels %d-%d; in a dungeon enemies of level %d and below give nobody XP.", low, top.level, M.ZeroUpTo(top.level))
    end
  end
  return #out > 0 and out or nil
end

function M:Render(v)
  local a = M.Active()
  if a then
    v:Line(M.Headline(), { { "Clear", function() M.Clear() end } })
    for _, l in ipairs(M.Advice()) do v:Line("   " .. l[1]) end
    v:Line("   Some players report lost progress after shutdowns: logging out yourself a minute early is the safe choice.")
  else
    v:Muted("No server shutdown or restart notice running. /ew restart <minutes> starts a countdown by hand.")
  end
  local h = M.g.history
  if #h > 0 then
    v:Line("Last notices")
    for i = #h, math.max(1, #h - 4), -1 do v:Line("   " .. M.EpisodeLine(h[i])) end
  end
  v:Blank()
  local s = M.GroupSummary()
  v:Line(s.target and ((s.target.here and "Here: " or "Planned: ") .. s.target.name) or "Group levels",
    s.target and not s.target.here and { { "Clear plan", function() session.plan = nil end } } or nil)
  for _, l in ipairs(s.lines) do v:Line("   " .. l) end
  if #s.members > 1 and s.ref then
    for _, r in ipairs(s.rows) do
      local m = r.member
      local txt = r.share.reason == "max" and "max level" or (r.pct and (r.pct .. "% of solo kill XP") or "-")
      if M.REASON[r.share.reason] and r.share.reason ~= "max" then txt = txt .. " (" .. M.REASON[r.share.reason] .. ")" end
      v:Line(string.format("   %s %d: %s", m.name, m.level, txt))
    end
    v:Muted("At enemy level " .. s.ref .. ". /ew group plan <dungeon> to check a dungeon before you go.")
  end
end

M.HELP = {
  "/ew group - your group's levels and what they cost in kill XP   /ew group plan <dungeon> | plan - clear",
  "/ew group <level> - what a member of that level does to each dungeon   /ew group dungeons",
  "/ew restart <minutes> - a server countdown by hand   /ew restart clear   /ew group history - the last notices",
}

function M.RestartCommand(arg)
  local a = (arg or ""):lower():match("^%s*(.-)%s*$")
  if a == "clear" or a == "cancel" then EW:Say(M.Clear() and "countdown cleared." or "no countdown is running."); return end
  if a == "" then EW:Say(M.Headline() or "no shutdown or restart notice is running. /ew restart <minutes> sets one."); return end
  local okSet, why = M.SetManual(a)
  EW:Say(okSet and ("countdown set: " .. M.Headline() .. ".") or ("not set: " .. why .. "."))
end

function M:Slash(input)
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local n = tonumber(cmd)
  if cmd == "level" then n = tonumber(arg) end
  if cmd == "level" or n then
    if not n or n < 1 or n > M.MaxLevel() then EW:Say("give a level from 1 to " .. M.MaxLevel() .. ", for example /ew group 38"); return end
    for _, l in ipairs(M.LevelReport(math.floor(n))) do EW:Say(l) end
  elseif cmd == "" or cmd == "check" then
    local s = M.GroupSummary()
    for _, l in ipairs(s.lines) do EW:Say(l) end
    if #s.members > 1 and s.ref then
      local parts = {}
      for _, r in ipairs(s.rows) do
        local txt = r.share.reason == "max" and "max level" or (r.pct and (r.pct .. "%") or "-")
        if M.REASON[r.share.reason] and r.share.reason ~= "max" then txt = txt .. " (" .. M.REASON[r.share.reason] .. ")" end
        parts[#parts + 1] = string.format("%s %d: %s", r.member.name, r.member.level, txt)
      end
      EW:Say(string.format("kill XP vs solo at enemy level %d: %s", s.ref, table.concat(parts, ", ")))
    end
    if M.Active() then EW:Say(M.Headline() .. ".") end
  elseif cmd == "plan" then
    if arg == "" then session.plan = nil; EW:Say("plan cleared.")
    else
      local d = M.FindDungeon(arg)
      if not d then EW:Say("no dungeon matches \"" .. arg .. "\". /ew group dungeons lists them."); return end
      session.plan = d
      session.alerted = {}
      EW:Say(string.format("planning %s (%s).", d.name, rangeText(M.Range(d))))
      M.CheckGroup()
    end
    EW:Changed("group")
  elseif cmd == "dungeons" then
    for _, d in ipairs(M.DUNGEONS) do EW:Say(string.format("%s: %s, full XP up to level %d", d.name, rangeText(d), d.lo + M.GAP)) end
  elseif cmd == "restart" then M.RestartCommand(arg)
  elseif cmd == "history" then
    local h = M.g.history
    if #h == 0 then EW:Say("no server notices logged yet.") end
    for i = #h, math.max(1, #h - 9), -1 do EW:Say(M.EpisodeLine(h[i])) end
  else for _, l in ipairs(M.HELP) do EW:Say(l) end end
end

M.commands = { restart = function(_, arg) M.RestartCommand(arg) end }
