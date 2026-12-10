-- Oddsbook: bad luck, or did the drop rate change?
-- Forever players keep asking whether a farm went dry because of a quiet hotfix or plain bad luck ("Drop rates are
-- ridiculous now", "Why are you shadow nerfing Ironweb Spider Silk", "Was Herbalism changed?"). Oddsbook keeps the
-- receipts and does the arithmetic honestly:
-- * every corpse, skinning, pick pocket, node and fishing catch you loot is counted once, with what it held, per day and
--   per "minute of the farming session";
-- * then vs now: the rate before a date you pick against the rate since, with an exact test (how often luck alone would
--   make a gap this big), corrected for checking many items at once;
-- * first hour vs later: tests the "drops stop after an hour of farming" theory on your own sessions;
-- * expected rate: type the rate a guide gives and see whether your numbers fit it;
-- * dry streaks: how rare your current streak is at your own usual rate (optional out-of-combat line for watched items);
-- * yield: how often a node gives a single item, before and since.
-- Quest items count only corpses looted while one of your quests still needed them, because the game hides them otherwise.
-- With too few corpses or drops it says "not enough data" instead of a number.
-- Read-only: loot window reads, no item moving, no protected calls, no chat posts, nothing sent anywhere.
Oddsbook = {}
local O = Oddsbook
O.VERSION = "0.1.1"
O.MIN_N = 20            -- corpses needed on each side of a comparison
O.MIN_K = 3             -- drops needed (both sides together) before anything is judged
O.SESSION_GAP = 900     -- 15 quiet minutes on a source end its farming session
O.GATHER_FOR = 4        -- loot opened this soon after a gathering cast belongs to that cast
O.SEEN_FOR = 900        -- a looted corpse or node is remembered this long (also across /reload)
O.KEEP_DAYS = 90        -- older days are folded into one "older" bucket
O.MAX_SOURCES = 400
O.MAX_ITEMS = 80        -- items tracked per source
O.MAX_NAMES = 3000
O.MAX_ITEMMETA = 4000
O.MAX_PEND = 20         -- quest item names waiting for their first drop, per source
O.MAX_SLOTS = 60
O.MAX_WATCH = 50
O.ALERT_AT = 0.05       -- a dry streak this rare (1 in 20) is worth one line
O.ALERT_GAP = 120       -- seconds between two dry-streak lines
O.AGE_EDGES = { 30, 60, 90, 120 }   -- session minutes: buckets 1..5; 1-2 = first hour, 3-5 = later
O.AGE_LABELS = { "0-30 min", "30-60 min", "60-90 min", "90-120 min", "2 h+" }
O.SINCE = { today = 0, ["3d"] = 2, ["7d"] = 6 }
O.MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
-- Gathering casts by spell ID (all ranks), English names as a fallback for reworked IDs.
O.GATHER_IDS = {
  [8613] = "skin", [8617] = "skin", [8618] = "skin", [10768] = "skin", [32678] = "skin", [50305] = "skin",
  [921] = "pick",
  [2366] = "herb", [2368] = "herb", [3570] = "herb", [11993] = "herb",
  [2575] = "mine", [2576] = "mine", [3564] = "mine", [10248] = "mine",
  [3365] = "open", [6247] = "open", [6477] = "open", [21651] = "open", [22810] = "open",
}
O.GATHER_NAMES = { ["skinning"] = "skin", ["pick pocket"] = "pick", ["herb gathering"] = "herb", ["herbalism"] = "herb",
  ["mining"] = "mine", ["opening"] = "open" }
O.NOUN = { m = { "corpse", "corpses" }, s = { "skinned corpse", "skinned corpses" }, p = { "pick pocket", "pick pockets" },
  o = { "gather", "gathers" }, f = { "catch", "catches" } }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v)
  if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end
end
O.isSecret, O.str, O.num = isSecret, str, num
local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
O.call = call
local function pack(...) return { n = select("#", ...), ... } end
local function api(name) return rawget(_G, name) end
local function cnum(v) v = num(v); if v and v >= 0 then return math.floor(v) end return 0 end

local db, me
local session = { combat = false, lastAlert = nil, queued = nil, gather = nil, win = { tries = 0 }, listeners = {} }
O.session = session

local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd9a54fOddsbook:|r " .. msg) end end
O.say = say
-- "1 corpse", "2 corpses"; word may be a { singular, plural } pair
local function plural(n, word, many)
  if type(word) == "table" then word, many = word[1], word[2] end
  return math.floor(n) .. " " .. (n == 1 and word or (many or (word .. "s")))
end
O.plural = plural
function O.Now() return num(call(time)) or 0 end
local function clock() return num(call(GetTime)) or 0 end
function O.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  local v = call(InCombatLockdown)
  if isSecret(v) then return session.combat end
  return v == true or session.combat
end
O.InCombat = inCombat

function O.OnChange(fn) session.listeners[#session.listeners + 1] = fn end
function O.Changed(what) for _, fn in ipairs(session.listeners) do pcall(fn, what) end end

-- Dates ------------------------------------------------------------------------------------------------------------------
-- Local day numbers (days since 1970-01-01, local time) from a time zone offset read once from date("*t").
function O.TzOffset(t)
  local lt = call(date, "*t", t)
  if type(lt) ~= "table" or not num(lt.hour) then return 0 end
  local l = lt.hour * 3600 + (num(lt.min) or 0) * 60 + (num(lt.sec) or 0)
  local d = l - (t % 86400)
  if d > 14 * 3600 then d = d - 86400 elseif d < -12 * 3600 then d = d + 86400 end
  return d
end
function O.Day(t)
  t = num(t) or O.Now()
  if not session.tz then session.tz = O.TzOffset(t) end
  return math.floor((t + session.tz) / 86400)
end
function O.DaysFromCivil(y, m, d)
  y = (m <= 2) and (y - 1) or y
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local mp = (m + 9) % 12
  local doy = math.floor((153 * mp + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end
function O.CivilFromDays(z)
  z = z + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = (mp < 10) and (mp + 3) or (mp - 9)
  if m <= 2 then y = y + 1 end
  return y, m, d
end
function O.DayLabel(day)
  if not num(day) then return "?" end
  local _, m, d = O.CivilFromDays(day)
  return O.MONTHS[m] .. " " .. d
end
-- "today", "3d", "7d", "12-08", "2026-12-08", "dec 8" -> first local day of the "since" period, or nil
function O.ParseSince(s, today)
  s = (str(s) or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  today = today or O.Day()
  if O.SINCE[s] then return today - O.SINCE[s], s end
  local n = s:match("^(%d+)d$")
  if n then
    n = tonumber(n)
    if n > O.KEEP_DAYS + 1 then return nil, "old" end
    if n >= 1 then return today - (n - 1), s end
    return nil
  end
  local y, m, d = s:match("^(%d%d%d%d)%-(%d%d?)%-(%d%d?)$")
  if not y then
    m, d = s:match("^(%d%d?)[%-/%.](%d%d?)$")
    if not m then
      local mon, dd = s:match("^(%a%a%a)%a*%s+(%d%d?)$")
      if mon then for i, name in ipairs(O.MONTHS) do if name:lower() == mon then m, d = i, dd end end end
    end
  end
  m, d = tonumber(m), tonumber(d)
  if not m or not d or m < 1 or m > 12 or d < 1 or d > 31 then return nil end
  local cy = O.CivilFromDays(today)
  local yy = tonumber(y) or cy
  local day = O.DaysFromCivil(yy, m, d)
  local _, cm, cd = O.CivilFromDays(day)
  if cm ~= m or cd ~= d then return nil end                -- Feb 30 and friends
  if not y and day > today then day = O.DaysFromCivil(yy - 1, m, d) end
  if day > today then return nil end
  -- days older than KEEP_DAYS are folded into one undated "older" bucket, which always counts as "before":
  -- a split earlier than that would put data from after the split on the "before" side
  if day < today - O.KEEP_DAYS then return nil, "old" end
  return day, "date"
end
function O.SinceDay()
  local since = db and db.opts.since or "today"
  local today = O.Day()
  if type(since) == "number" then return math.max(today - O.KEEP_DAYS, math.min(since, today)) end
  return O.ParseSince(since, today) or today
end
function O.SinceLabel()
  local since = db and db.opts.since or "today"
  if since == "today" then return "today" end
  if since == "3d" then return "the last 3 days" end
  if since == "7d" then return "the last 7 days" end
  return O.DayLabel(O.SinceDay())
end

-- Statistics ---------------------------------------------------------------------------------------------------------------
local logf = { [0] = 0 }
for i = 1, 256 do logf[i] = logf[i - 1] + math.log(i) end
function O.LogFact(n)
  if n < 0 then return 0 end
  if n <= 256 then return logf[math.floor(n)] end
  n = n * 1.0   -- floats: n^3 must not wrap on clients with 32-bit integers
  -- Stirling series, accurate to about 1e-10 here
  return n * math.log(n) - n + 0.5 * math.log(2 * math.pi * n) + 1 / (12 * n) - 1 / (360 * n * n * n)
end
local function logChoose(n, k) return O.LogFact(n) - O.LogFact(k) - O.LogFact(n - k) end
O.LogChoose = logChoose
local function clamp01(p) if p ~= p then return 1 end return math.max(0, math.min(1, p)) end

-- Exact tails of a unimodal distribution on [a, b]: the tail on the far side of the mode is summed from k outward
-- until the terms stop mattering (they only shrink from there), the other tail is 1 minus it. No normal approximation:
-- it is badly wrong in the tails of rare drops, exactly where the verdicts are made.
local function tails(pmf, a, b, k, mode)
  local pk, s = pmf(k), 0
  local from, to, step = k, a, -1
  if k > mode then to, step = b, 1 end
  for x = from, to, step do
    local t = (x == k) and pk or pmf(x)
    s = s + t
    if t <= s * 1e-17 then break end
  end
  if k > mode then return clamp01(1 - s + pk), clamp01(s) end
  return clamp01(s), clamp01(1 - s + pk)
end

-- P(X <= k) and P(X >= k) for X ~ Binomial(n, p)
function O.BinomTails(k, n, p)
  if n <= 0 then return 1, 1 end
  if p <= 0 then return 1, (k <= 0) and 1 or 0 end
  if p >= 1 then return (k >= n) and 1 or 0, 1 end
  local lp, lq = math.log(p), math.log(1 - p)
  local function pmf(x) return math.exp(logChoose(n, x) + x * lp + (n - x) * lq) end
  return tails(pmf, 0, n, k, math.floor((n + 1) * p))
end
-- Two-sided exact binomial p-value (doubling the smaller tail).
function O.BinomTest(k, n, p)
  local lo, hi = O.BinomTails(k, n, p)
  return clamp01(2 * math.min(lo, hi)), lo, hi
end
-- Fisher's exact test on k1/n1 against k2/n2: P(X <= k1) and P(X >= k1) with the margins fixed.
function O.FisherTails(k1, n1, k2, n2)
  local N, K = (n1 + n2) * 1.0, (k1 + k2) * 1.0
  if n1 <= 0 or n2 <= 0 or K <= 0 or K >= N then return 1, 1 end
  local xmin, xmax = math.max(0, n1 - (N - K)), math.min(n1, K)
  local base = logChoose(N, n1)
  local function pmf(x) return math.exp(logChoose(K, x) + logChoose(N - K, n1 - x) - base) end
  local mode = math.max(xmin, math.min(xmax, math.floor((n1 + 1) * (K + 1) / (N + 2))))
  return tails(pmf, xmin, xmax, k1, mode)
end
function O.Fisher(k1, n1, k2, n2)
  local lo, hi = O.FisherTails(k1, n1, k2, n2)
  return clamp01(2 * math.min(lo, hi)), lo, hi
end
-- Wilson 95% interval for k of n.
function O.Wilson(k, n)
  if not n or n <= 0 then return 0, 1 end
  local z = 1.959964
  local p = k / n
  local den = 1 + z * z / n
  local c = (p + z * z / (2 * n)) / den
  local h = z * math.sqrt(p * (1 - p) / n + z * z / (4 * n * n)) / den
  return math.max(0, c - h), math.min(1, c + h)
end
-- (1 - p)^s: the chance of a dry streak at least this long.
function O.DryChance(p, s)
  if not p or p <= 0 or not s or s <= 0 then return 1 end
  if p >= 1 then return 0 end
  return (1 - p) ^ s
end
-- Corpses needed, on average, for `need` more drops, and for a 90% chance of at least one.
function O.Needed(p, need)
  if not p or p <= 0 then return nil end
  need = need or 1
  local n90 = (p >= 1) and 1 or math.ceil(math.log(0.1) / math.log(1 - p))
  return math.ceil(need / p), n90
end

function O.Pct(k, n)
  if not n or n <= 0 then return "?" end
  local p = 100 * k / n
  if k == 0 then return "0%" end
  if k == n then return "100%" end
  if p < 0.1 then return "<0.1%" end
  if p >= 99.9 then return ">99.9%" end
  return string.format(p < 10 and "%.1f%%" or "%.0f%%", p)
end
-- "1 in 125"; never "1 in 1" for a sure thing
function O.OneIn(p)
  if not p or p <= 0 then return "less than 1 in 10,000" end
  if p >= 0.995 then return "almost always" end   -- a two-sided p-value is capped at 1: never "100% of the time"
  if p >= 0.5 then return "often (" .. string.format("%.0f", 100 * p) .. "% of the time)" end
  local n = math.floor(1 / p + 0.5)
  if n > 10000 then return "less than 1 in 10,000" end
  return "about 1 in " .. n
end
-- The same as a frequency inside a sentence: "about 1 in 125 times", "often (60% of the time)", never "... times times".
function O.Times(p)
  local s = O.OneIn(p)
  if p and p >= 0.5 then return s end
  return s .. " times"
end

-- Verdict for a comparison. m = how many items were compared in the same view (Bonferroni).
function O.Judge(k1, n1, k2, n2, m)
  local r = { k1 = k1, n1 = n1, k2 = k2, n2 = n2 }
  if n1 < O.MIN_N or n2 < O.MIN_N or (k1 + k2) < O.MIN_K then
    r.enough = false
    r.verdict = "not enough data"
    return r
  end
  r.enough = true
  r.p, r.lo, r.hi = O.Fisher(k1, n1, k2, n2)
  local a, b = k1 / n1, k2 / n2
  r.dir = (a < b) and "lower" or ((a > b) and "higher" or "same")
  r.adj = clamp01(r.p * math.max(1, m or 1))
  if r.dir == "same" then r.verdict = "no change"
  elseif r.adj <= 0.01 then r.verdict = "very unlikely to be luck"
  elseif r.adj <= 0.05 then r.verdict = "unlikely to be luck"
  else r.verdict = "within normal luck" end
  return r
end
function O.JudgeExpected(k, n, p0)
  local r = { k = k, n = n, p0 = p0 }
  if not p0 or p0 <= 0 or p0 >= 1 then r.verdict = "no expected rate"; r.enough = false; return r end
  if n < O.MIN_N then r.enough = false; r.verdict = "not enough data"; return r end
  r.enough = true
  r.p = O.BinomTest(k, n, p0)
  r.dir = (k < n * p0) and "lower" or ((k > n * p0) and "higher" or "same")
  if r.p <= 0.01 then r.verdict = "very unlikely to be luck"
  elseif r.p <= 0.05 then r.verdict = "unlikely to be luck"
  else r.verdict = "fits" end
  return r
end

-- Aggregates ---------------------------------------------------------------------------------------------------------------
-- A = { n = corpses, g = of them in a group, i = { [itemID] = { k = corpses with it, q = items, h = { [1..5] = count } } },
--       qe = { [itemID] = corpses looted while a quest needed it } }
local function newAgg() return { n = 0, g = 0, i = {}, qe = {} } end
O.NewAgg = newAgg
local function addItem(A, id, qty)
  local e = A.i[id]
  if not e then e = { k = 0, q = 0, h = {} }; A.i[id] = e end
  e.k = e.k + 1
  e.q = e.q + qty
  local b = math.max(1, math.min(5, qty))
  e.h[b] = (e.h[b] or 0) + 1
end
function O.Merge(dst, src)
  dst.n = dst.n + src.n
  dst.g = dst.g + (src.g or 0)
  for id, e in pairs(src.i) do
    local d = dst.i[id]
    if not d then d = { k = 0, q = 0, h = {} }; dst.i[id] = d end
    d.k, d.q = d.k + e.k, d.q + e.q
    for b, c in pairs(e.h) do d.h[b] = (d.h[b] or 0) + c end
  end
  for id, c in pairs(src.qe) do dst.qe[id] = (dst.qe[id] or 0) + c end
  return dst
end
function O.IsQuest(id) local m = db and db.items[id]; return m ~= nil and m.quest == true end
-- k and the right denominator for an item (quest items: only corpses looted while it was needed)
function O.Count(A, id)
  if not A then return 0, 0 end
  local e = A.i[id]
  local k = e and e.k or 0
  local n = O.IsQuest(id) and (A.qe[id] or 0) or A.n
  if k > n then k = n end
  return k, n
end

local function ageBucket(mins)
  for i, edge in ipairs(O.AGE_EDGES) do if mins < edge then return i end end
  return #O.AGE_EDGES + 1
end
O.AgeBucket = ageBucket

-- Sources ------------------------------------------------------------------------------------------------------------------
function O.NewSource(kind)
  return { kind = kind, first = O.Now(), last = O.Now(), nodes = 0, days = {}, age = {}, old = newAgg(), tot = newAgg(),
    streak = {}, pend = {}, qmap = {}, qmiss = 0, over = 0 }
end
function O.Source(key) return db and db.src[key] end

-- GUID kind and ID: Creature/Vehicle -> "npc", GameObject -> "obj"
function O.GuidInfo(guid)
  guid = str(guid)
  if not guid then return nil end
  local kind, id
  if strsplit then
    local _
    kind, _, _, _, _, id = strsplit("-", guid)
  else
    local parts = {}
    for p in (guid .. "-"):gmatch("([^%-]*)%-") do parts[#parts + 1] = p end
    kind, id = parts[1], parts[6]
  end
  id = tonumber(id)
  if not id then return nil end
  if kind == "Creature" or kind == "Vehicle" then return "npc", id end
  if kind == "GameObject" then return "obj", id end
  return nil
end
local function itemId(link) link = str(link); return link and tonumber(link:match("item:(%d+)")) or nil end
O.ItemId = itemId
function O.Norm(s)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", ""):lower()
  return s ~= "" and s or nil
end
-- "Ghoul Fang: 3/10" or "3/10 Ghoul Fang" -> "ghoul fang"
function O.ObjectiveName(text)
  text = str(text)
  if not text then return nil end
  -- only the count and the colon next to it go: the rest must normalise exactly like the item's own name
  -- ("Tablet: Ancient Lore: 0/1" -> "tablet: ancient lore", the item "Tablet: Ancient Lore" -> the same)
  text = text:gsub("^%s*%d+%s*/%s*%d+%s*", ""):gsub("%s*:?%s*%d+%s*/%s*%d+%s*$", "")
  return O.Norm(text)
end

function O.Label(key)
  local kind, id = tostring(key):match("^(%a):(.+)$")
  if not kind then return tostring(key) end
  if kind == "f" then return "Fishing: " .. id end
  if kind == "o" then return (db and db.names["o:" .. id]) or ("Object " .. id) end
  local name = (db and db.names["n:" .. id]) or ("Creature " .. id)
  if kind == "s" then return name .. " (gathered)" end
  if kind == "p" then return name .. " (pick pocket)" end
  return name
end
function O.Noun(key) return O.NOUN[tostring(key):sub(1, 1)] or O.NOUN.m end

function O.ItemName(id)
  local m = db and db.items[id]
  if m and m.n then return m.n end
  local f = (C_Item and C_Item.GetItemNameByID) or nil
  local n = str(call(f, id))
  if not n then n = str(call((C_Item and C_Item.GetItemInfo) or api("GetItemInfo"), id)) end
  if n then
    if m then m.n = n end
    return n
  end
  return "Item " .. id .. " (loading)"
end

-- Learn creature names from the target, mouseover and the corpse you right-click.
-- only = a GUID set: learn only when the unit is one of those (the corpses in the loot window).
function O.LearnUnit(unit, only)
  if not db then return end
  local guid = call(UnitGUID, unit)
  if isSecret(guid) or not str(guid) then return end
  if only and not only[guid] then return end
  local kind, id = O.GuidInfo(guid)
  if kind ~= "npc" then return end
  local key = "n:" .. id
  if db.names[key] then return end
  -- only creatures you have loot records for, so the table stays small
  if not (only or db.src["m:" .. id] or db.src["s:" .. id] or db.src["p:" .. id]) then return end
  local n = str(call(UnitName, unit))
  if n then O.SetName(key, n) end
end
function O.SetName(key, n)
  if db.names[key] == nil then
    db.nameCount = (db.nameCount or 0) + 1
    if db.nameCount > O.MAX_NAMES then db.names = {}; db.nameCount = 1 end
  end
  db.names[key] = n:sub(1, 60)
  O.Changed("names")   -- the window shows labels: redraw (throttled, only while open)
end

-- Quest items you still need ---------------------------------------------------------------------------------------------
-- Returns set of normalized item names and ok (false when the quest log could not be read completely: then quest items
-- are left out of that loot window entirely).
function O.ReadWanted()
  local set = {}
  local C = C_QuestLog
  if C and C.GetNumQuestLogEntries and C.GetInfo and C.GetQuestObjectives then
    local n = num(call(C.GetNumQuestLogEntries))
    if not n then return set, false end
    for i = 1, math.min(n, 120) do
      local info = call(C.GetInfo, i)
      if type(info) ~= "table" then return set, false end
      if not info.isHeader and not info.isHidden then
        local qid = num(info.questID)
        if not qid then return set, false end
        local objs = call(C.GetQuestObjectives, qid)
        if type(objs) ~= "table" then return set, false end
        for _, o in ipairs(objs) do
          if type(o) ~= "table" or isSecret(o.text) or isSecret(o.type) or isSecret(o.finished) then return set, false end
          if o.type == "item" and not o.finished then
            local nm = O.ObjectiveName(o.text)
            if not nm then return set, false end
            set[nm] = true
          end
        end
      end
    end
    return set, true
  end
  local num_, title, boards, board = api("GetNumQuestLogEntries"), api("GetQuestLogTitle"), api("GetNumQuestLeaderBoards"),
    api("GetQuestLogLeaderBoard")
  if not (num_ and title and boards and board) then return set, false end
  local n = num(call(num_))
  if not n then return set, false end
  for i = 1, math.min(n, 120) do
    local t, _, _, isHeader = call(title, i)
    if not str(t) then return set, false end
    if not isHeader then
      for j = 1, math.min(num(call(boards, i)) or 0, 10) do
        local text, kind, finished = call(board, j, i)
        if not str(text) or isSecret(kind) or isSecret(finished) then return set, false end
        if kind == "item" and not finished then
          local nm = O.ObjectiveName(text)
          if nm then set[nm] = true end
        end
      end
    end
  end
  return set, true
end
function O.Wanted()
  if not session.wanted or session.wantDirty then
    local set, ok = O.ReadWanted()
    session.wanted, session.wantOk, session.wantDirty = set, ok, false
    if ok then O.PrunePend() end
  end
  return session.wanted, session.wantOk
end
-- This character, for the waiting counts below ("Name-Realm").
function O.Who()
  if not session.who then
    local n = str(call(UnitName, "player"))
    if not n then return nil end
    session.who = (n .. "-" .. (str(call(GetRealmName)) or "")):sub(1, 60)
  end
  return session.who
end
-- Names no quest needs any more lose their waiting counts. The records are account-wide but quest logs are not:
-- a name one of your other characters still waits for keeps its counts until that character no longer needs it.
function O.PrunePend()
  if not db or not session.wantOk then return end
  local who = O.Who()
  for _, S in pairs(db.src) do
    for nm, P in pairs(S.pend) do
      if not session.wanted[nm] then
        if type(P.w) == "table" and who then P.w[who] = nil end
        if type(P.w) ~= "table" or next(P.w) == nil then S.pend[nm] = nil end
      end
    end
  end
end

-- Loot window ----------------------------------------------------------------------------------------------------------------
local function slotConst(field, classic, fallback)
  local e = Enum and Enum.LootSlotType
  return (e and num(e[field])) or num(api(classic)) or fallback
end

-- Reads every slot. Returns { slots = {...} } or nil, reason ("empty", "secret", "loading", "source").
-- Any unreadable slot fails the whole window: a half-read corpse would bias the rates.
function O.ReadWindow(fishing)
  local n = call(GetNumLootItems)
  if isSecret(n) then return nil, "secret" end
  n = num(n)
  if not n then return nil, "count" end
  if n <= 0 then return nil, "empty" end
  -- reading only the first slots would count the later corpses without their items: skip the window instead
  if n > O.MAX_SLOTS then return nil, "size" end
  local ITEM, MONEY, CURRENCY = slotConst("Item", "LOOT_SLOT_ITEM", 1), slotConst("Money", "LOOT_SLOT_MONEY", 2),
    slotConst("Currency", "LOOT_SLOT_CURRENCY", 3)
  local slots = {}
  for s = 1, n do
    local st = call(GetLootSlotType, s)
    local r = pack(call(GetLootSlotInfo, s))
    local link = call(GetLootSlotLink, s)
    if isSecret(st) or isSecret(link) then return nil, "secret" end
    for i = 1, r.n do if isSecret(r[i]) then return nil, "secret" end end
    local name, qty, quality, isQuest, questID, isActive, isCoin = r[2], r[3], r[5], r[7], r[8], r[9], r[10]
    local id = itemId(link)
    local kind
    if st == MONEY or isCoin == true then kind = "money"
    elseif st == CURRENCY then kind = "currency"
    elseif id then
      -- the link can arrive before the name: a nameless (or placeholder) quest item cannot be matched to its
      -- objective, and its corpse would then count as eligible without its drop
      if not str(name) or name == api("RETRIEVING_ITEM_INFO") then return nil, "loading" end
      kind = "item"
    elseif st == ITEM or str(name) then return nil, "loading"
    else kind = "none" end
    local srcs = pack(call(GetLootSourceInfo, s))
    local list = {}
    for i = 1, srcs.n, 2 do
      local g, q = srcs[i], srcs[i + 1]
      if isSecret(g) or isSecret(q) then return nil, "secret" end
      g = str(g)
      if g then list[#list + 1] = { g = g, q = math.max(0, num(q) or 0) } end
    end
    if #list == 0 and not fishing and kind ~= "none" then return nil, "source" end
    -- quest starters ("This item begins a quest") are ordinary drops; objective items are quest items
    local quest = (isQuest == true or (num(questID) and num(questID) > 0 and isActive == true)) and true or false
    if num(questID) and num(questID) > 0 and isActive == false then quest = false end
    slots[#slots + 1] = { kind = kind, id = id, name = str(name), qty = math.max(1, math.floor(num(qty) or 1)),
      quality = num(quality), quest = quest, src = list }
  end
  return { slots = slots }
end

-- The last gathering cast: its loot window is a skinning / pick pocket / node, not a corpse.
function O.GatherKind(spellID)
  spellID = num(spellID)
  if not spellID then return nil end
  local k = O.GATHER_IDS[spellID]
  if k then return k end
  local f = (C_Spell and C_Spell.GetSpellName) or api("GetSpellInfo")
  local name = call(f, spellID)
  if type(name) == "table" then name = name.name end
  name = O.Norm(name)
  return name and O.GATHER_NAMES[name] or nil
end
function O.OnCast(unit, a2, a3, a4, event)
  if unit ~= "player" then return end
  -- UNIT_SPELLCAST_SUCCEEDED: unit, castGUID, spellID; UNIT_SPELLCAST_SENT: unit, target, castGUID, spellID
  if event == "UNIT_SPELLCAST_SENT" then
    local k = O.GatherKind(a4)
    if k then session.sentTarget = { name = str(a2), at = clock(), kind = k } end
    return
  end
  local k = O.GatherKind(a3)
  if k then session.gather = { kind = k, at = clock() } end
end

local function seenKey(kind, guid) return kind .. "|" .. guid end
function O.PruneSeen()
  local now = O.Now()
  local n = 0
  for g, t in pairs(db.seen) do
    if type(t) ~= "number" or now - t > O.SEEN_FOR or now < t - 60 then db.seen[g] = nil else n = n + 1 end
  end
  if n > 3000 then db.seen = {} end
end

-- Records one looted source. items = { [id] = qty } of items it held; quest = { [id] = true } for quest items.
function O.Record(key, kind, items, quest, ctx)
  local S = db.src[key]
  if not S then
    O.TrimSources()
    S = O.NewSource(kind)
    db.src[key] = S
  end
  local now = ctx.now
  S.last = now
  local sess = me.sess[key]
  if not sess or now - sess.l > O.SESSION_GAP or now < sess.s then sess = { s = now, l = now }; me.sess[key] = sess end
  sess.l = now
  local b = ageBucket((now - sess.s) / 60)
  local day = O.Day(now)
  local D = S.days[day]
  if not D then D = newAgg(); S.days[day] = D end
  local B = S.age[b]
  if not B then B = newAgg(); S.age[b] = B end
  local aggs = { D, B, S.tot }
  for _, A in ipairs(aggs) do
    A.n = A.n + 1
    if ctx.group then A.g = A.g + 1 end
  end
  -- quest items: which names do we know for this source, and which are needed right now
  local wanted, wok = ctx.wanted, ctx.wantOk
  local counted = {}
  for id, qty in pairs(items) do
    if quest[id] then
      local nm = O.Norm(db.items[id] and db.items[id].n)
      if wok and nm and wanted[nm] then
        if not S.qmap[id] then
          -- first drop of this quest item from this source: the corpses that waited for it join its counts
          S.qmap[id] = nm
          local P = S.pend[nm]
          if P then
            for d, c in pairs(P.d) do
              local A = S.days[d] or S.old   -- a day folded into "older" since: its corpses are there
              A.qe[id] = (A.qe[id] or 0) + c
            end
            for ab, c in pairs(P.a) do
              local A = S.age[ab]
              if A then A.qe[id] = (A.qe[id] or 0) + c end
            end
            S.tot.qe[id] = (S.tot.qe[id] or 0) + (P.t or 0)
            S.pend[nm] = nil
          end
        end
        counted[id] = qty
      elseif wok and nm then
        S.qmiss = (S.qmiss or 0) + 1   -- a quest item no objective names: not rated
      end
    else
      counted[id] = qty
    end
  end
  -- eligibility for needed quest items (also those not seen from this source yet)
  local eligible = {}
  if wok then
    local byName = {}
    for id, nm in pairs(S.qmap) do byName[nm] = id end
    local pendCount = 0
    for _ in pairs(S.pend) do pendCount = pendCount + 1 end
    for nm in pairs(wanted) do
      local id = byName[nm]
      if id then
        eligible[id] = true
        for _, A in ipairs(aggs) do A.qe[id] = (A.qe[id] or 0) + 1 end
      else
        local P = S.pend[nm]
        if not P and pendCount < O.MAX_PEND then P = { d = {}, a = {}, t = 0, s = 0 }; S.pend[nm] = P; pendCount = pendCount + 1 end
        if P then
          P.d[day] = (P.d[day] or 0) + 1
          P.a[b] = (P.a[b] or 0) + 1
          P.t = P.t + 1
          P.s = P.s + 1
          local who = O.Who()
          if who then P.w = P.w or {}; P.w[who] = true end   -- which characters wait for it
        end
      end
    end
  end
  local nItems = 0
  for _ in pairs(S.tot.i) do nItems = nItems + 1 end
  for id, qty in pairs(counted) do
    if not S.tot.i[id] and nItems >= O.MAX_ITEMS then
      S.over = (S.over or 0) + 1
    else
      if not S.tot.i[id] then nItems = nItems + 1 end
      for _, A in ipairs(aggs) do addItem(A, id, qty) end
    end
  end
  -- dry streaks: every item of this source that could have dropped and did not
  local alerts = {}
  for id in pairs(S.tot.i) do
    local isQ = O.IsQuest(id)
    if not isQ or eligible[id] then
      local st = S.streak[id] or { c = 0 }
      S.streak[id] = st
      if counted[id] then st.c, st.a = 0, nil
      else
        st.c = st.c + 1
        alerts[#alerts + 1] = id
      end
    end
  end
  for _, id in ipairs(alerts) do O.CheckDry(key, S, id) end
  return S
end

function O.TrimSources()
  local n, oldestKey, oldest = 0, nil, nil
  for k, S in pairs(db.src) do
    n = n + 1
    if not oldest or (S.last or 0) < oldest then oldest, oldestKey = S.last or 0, k end
  end
  if n >= O.MAX_SOURCES and oldestKey then db.src[oldestKey] = nil end
end

-- Remembers the item's name, quality and whether it is a quest item.
function O.NoteItem(id, slot)
  local m = db.items[id]
  if not m then
    db.itemCount = (db.itemCount or 0) + 1
    if db.itemCount > O.MAX_ITEMMETA then
      -- keep the ones still in use
      local keep = {}
      for _, S in pairs(db.src) do for iid in pairs(S.tot.i) do keep[iid] = db.items[iid] end end
      db.items, db.itemCount = {}, 0
      for iid, mm in pairs(keep) do db.items[iid] = mm; db.itemCount = db.itemCount + 1 end
      db.itemCount = db.itemCount + 1
    end
    m = {}
    db.items[id] = m
  end
  if slot.name then m.n = slot.name:sub(1, 80) end
  if slot.quality then m.q = slot.quality end
  if slot.quest then m.quest = true end
end

function O.OnLoot(event, autoloot, isFromItem)
  if not db then return end
  local win = session.win
  if win.done then return end
  -- LOOT_OPENED(autoLoot, isFromItem): a clam or lockbox opened from the bags is no corpse and no skipped window
  if event == "LOOT_OPENED" and not isSecret(isFromItem) and isFromItem == true then win.done, win.fail = true, nil; return end
  win.tries = win.tries + 1
  local fishing = call(IsFishingLoot)
  if isSecret(fishing) then win.fail = "secret"; return end
  fishing = fishing == true
  local data, why = O.ReadWindow(fishing)
  if not data then
    if why ~= "empty" then win.fail = why end
    -- empty pockets: the cast's window held nothing, so the cast must not carry over to the next corpse
    if why == "empty" and event == "LOOT_OPENED" then session.gather = nil end
    return
  end
  win.done, win.fail = true, nil
  local now = O.Now()
  local t = clock()
  local gather = session.gather
  if gather and (t - gather.at > O.GATHER_FOR or t < gather.at) then gather = nil end
  session.gather = nil
  local sent = session.sentTarget
  if sent and (t - sent.at > O.GATHER_FOR + 6 or t < sent.at) then sent = nil end
  session.sentTarget = nil
  local wanted, wantOk = O.Wanted()
  local ctx = { now = now, group = call(IsInGroup) == true, wanted = wanted, wantOk = wantOk }
  O.PruneSeen()
  -- the living target you just looted is a pick pocket even when the cast was missed
  local tguid = call(UnitGUID, "target")
  local tdead = call(UnitIsDead, "target")
  if isSecret(tguid) or isSecret(tdead) then tguid = nil end
  for _, s in ipairs(data.slots) do if s.kind == "item" then O.NoteItem(s.id, s) end end

  if fishing then
    local zone = str(call(GetRealZoneText)) or str(call(GetZoneText)) or "?"
    local items, quest = {}, {}
    for _, s in ipairs(data.slots) do
      if s.kind == "item" then items[s.id] = (items[s.id] or 0) + s.qty; if s.quest then quest[s.id] = true end end
    end
    O.Record("f:" .. zone:sub(1, 40), "f", items, quest, ctx)
    O.Changed("data")
    return 1
  end
  -- group the slots by source: AoE loot can hold several corpses
  local order, by = {}, {}
  for _, s in ipairs(data.slots) do
    for _, src in ipairs(s.src) do
      local c = by[src.g]
      if not c then c = { items = {}, quest = {} }; by[src.g] = c; order[#order + 1] = src.g end
      if s.kind == "item" then
        c.items[s.id] = (c.items[s.id] or 0) + math.max(1, src.q > 0 and src.q or s.qty)
        if s.quest then c.quest[s.id] = true end
      end
    end
  end
  O.LearnUnit("mouseover", by)
  O.LearnUnit("target", by)
  local counted = 0
  for _, g in ipairs(order) do
    local gk, id = O.GuidInfo(g)
    local key, kind, sk
    if gk == "npc" then
      local gkind = gather and gather.kind
      if not gkind and tguid == g and tdead == false then gkind = "pick" end
      if gkind == "pick" and tguid == g and tdead == true then gkind = nil end   -- nobody picks a corpse's pockets
      if gkind == "pick" then key, kind, sk = "p:" .. id, "p", seenKey("p", g)
      elseif gkind then key, kind, sk = "s:" .. id, "s", seenKey("s", g)
      else key, kind, sk = "m:" .. id, "m", seenKey("m", g) end
      if db.seen[sk] then key = nil end   -- the same corpse opened again
    elseif gk == "obj" then
      key, kind, sk = "o:" .. id, "o", seenKey("o", g)
      -- a mining vein gives several loots, one per cast; a reopen without a cast is not a new gather
      if db.seen[sk] and not gather then key = nil end
      if key and sent and sent.name and not db.names["o:" .. id] then O.SetName("o:" .. id, sent.name) end
    end
    if key then
      local firstTime = not db.seen[sk]
      db.seen[sk] = now
      local S = O.Record(key, kind, by[g].items, by[g].quest, ctx)
      if kind == "o" and firstTime then S.nodes = (S.nodes or 0) + 1 end
      counted = counted + 1
    end
  end
  if counted > 0 then O.Changed("data") end
  return counted
end

function O.OnLootClosed()
  local win = session.win
  if not win.done and win.fail and db then
    db.skipped = (db.skipped or 0) + 1
    db.skipWhy = win.fail
  end
  session.win = { tries = 0 }
end

-- Views -----------------------------------------------------------------------------------------------------------------------
-- Before / since aggregates for a split day.
function O.Split(S, sinceDay)
  local before, recent = newAgg(), newAgg()
  O.Merge(before, S.old)
  for d, A in pairs(S.days) do
    if d >= sinceDay then O.Merge(recent, A) else O.Merge(before, A) end
  end
  return before, recent
end
function O.AgeSplit(S)
  local first, later = newAgg(), newAgg()
  for b, A in pairs(S.age) do
    if b <= 2 then O.Merge(first, A) else O.Merge(later, A) end
  end
  return first, later
end
-- Items of a source sorted by drops (most first), quest items included.
function O.Items(S)
  local list = {}
  for id, e in pairs(S.tot.i) do list[#list + 1] = { id = id, k = e.k } end
  table.sort(list, function(a, b) if a.k ~= b.k then return a.k > b.k end return a.id < b.id end)
  return list
end
-- Compares every item between two aggregates; the Bonferroni count is the number of items with enough data.
function O.CompareAll(S, A, B)
  local out, m = {}, 0
  for _, it in ipairs(O.Items(S)) do
    local k1, n1 = O.Count(B, it.id)   -- recent
    local k2, n2 = O.Count(A, it.id)   -- before
    local r = { id = it.id, k1 = k1, n1 = n1, k2 = k2, n2 = n2 }
    r.enough = n1 >= O.MIN_N and n2 >= O.MIN_N and (k1 + k2) >= O.MIN_K
    if r.enough then m = m + 1 end
    out[#out + 1] = r
  end
  for i, r in ipairs(out) do out[i] = O.Judge(r.k1, r.n1, r.k2, r.n2, m); out[i].id = r.id end
  return out, m
end
function O.Expected(key, id) return db and db.expect[key .. "|" .. id] end
function O.SourcesWithItem(id)
  local list = {}
  for key, S in pairs(db.src) do
    if S.tot.i[id] then list[#list + 1] = { key = key, last = S.last or 0, k = S.tot.i[id].k } end
  end
  table.sort(list, function(a, b) if a.last ~= b.last then return a.last > b.last end return a.key < b.key end)
  return list
end
-- Dry streak chance at the source's own lifetime rate (needs MIN_K drops and MIN_N corpses).
function O.Dry(S, id)
  local st = S.streak[id]
  if not st or st.c <= 0 then return nil end
  local k, n = O.Count(S.tot, id)
  if k < O.MIN_K or n < O.MIN_N then return { c = st.c, enough = false } end
  local p = k / n
  return { c = st.c, p = p, chance = O.DryChance(p, st.c), enough = true }
end
function O.IsWatched(key, id)
  if db.watch[id] then return true end
  local S = db.src[key]
  if S and S.qmap[id] and session.wantOk and session.wanted and session.wanted[S.qmap[id]] then return true end
  return false
end
function O.CheckDry(key, S, id)
  if not db.opts.alerts or O.Paused() then return end
  if not O.IsWatched(key, id) then return end
  local st = S.streak[id]
  if not st or st.a then return end
  local d = O.Dry(S, id)
  if not d or not d.enough or d.chance > O.ALERT_AT then return end
  st.a = true
  local msg = string.format("%s: %s without %s. At your usual %s, a dry spell this long happens %s - " ..
    "bad luck is still possible. /odds %s shows whether the rate changed.",
    O.Label(key), plural(st.c, O.Noun(key)), O.ItemName(id), O.Pct(d.p * 1000, 1000), O.Times(d.chance),
    O.ItemName(id):lower())
  session.queued = msg
  O.FlushAlert()
end
function O.FlushAlert()
  local msg = session.queued
  if not msg or inCombat() or O.Paused() then return false end
  local t = clock()
  if session.lastAlert and t - session.lastAlert < O.ALERT_GAP and t >= session.lastAlert then return false end
  session.queued = nil
  session.lastAlert = t
  say(msg)
  return true
end

-- Text ------------------------------------------------------------------------------------------------------------------------
local GREY, WHITE, GREEN, YELLOW, RED, GOLD = "|cff909090", "|cffffffff", "|cff40c040", "|cffffd060", "|cffff6060", "|cffd9a54f"
O.C = { GREY = GREY, WHITE = WHITE, GREEN = GREEN, YELLOW = YELLOW, RED = RED, GOLD = GOLD }
local function rate(k, n) return O.Pct(k, n) .. " (" .. k .. "/" .. n .. ")" end
O.Rate = rate
local function verdictColor(r)
  if not r.enough then return GREY end
  if r.verdict == "very unlikely to be luck" then return RED end
  if r.verdict == "unlikely to be luck" then return YELLOW end
  return GREEN
end
-- One sentence for a then-vs-now result.
function O.CompareText(r)
  if not r.enough then
    local need = {}
    if r.n2 < O.MIN_N then need[#need + 1] = (O.MIN_N - r.n2) .. " more before" end
    if r.n1 < O.MIN_N then need[#need + 1] = (O.MIN_N - r.n1) .. " more since" end
    if (r.k1 + r.k2) < O.MIN_K then need[#need + 1] = plural(O.MIN_K - r.k1 - r.k2, "more drop") end
    return "not enough data yet (" .. table.concat(need, ", ") .. ")"
  end
  if r.dir == "same" then return "the same rate - no change" end
  local s = r.dir .. " now; luck alone would make a gap this big " .. O.Times(r.p)
  if r.verdict == "within normal luck" then return s .. ": within normal luck" end
  return s .. ": " .. r.verdict .. " alone"
end
function O.ExpectText(r)
  if r.verdict == "not enough data" then return "not enough data yet (" .. (O.MIN_N - r.n) .. " more needed)" end
  if r.dir == "same" then return "exactly as expected" end
  local s = r.dir .. " than expected; luck alone would do this " .. O.Times(r.p)
  if r.verdict == "fits" then return s .. ": it fits" end
  return s .. ": " .. r.verdict .. " alone"
end

function O.Ago(sec)
  sec = math.max(0, sec or 0)
  if sec < 90 then return "just now" end
  if sec < 5400 then return math.floor(sec / 60 + 0.5) .. " min ago" end
  if sec < 129600 then return math.floor(sec / 3600 + 0.5) .. " h ago" end
  return math.floor(sec / 86400 + 0.5) .. " days ago"
end

-- The detail page for one source, as lines (the window and /odds <name> use it).
function O.DetailLines(key, color)
  local S = db and db.src[key]
  local c = function(code) return color == false and "" or code end
  local r_ = color == false and "" or "|r"
  if not S then return { "No records for that." } end
  local out = {}
  local noun = O.Noun(key)
  local kindText = ({ m = "corpses you looted", s = "corpses you skinned or gathered from", p = "pick pockets",
    o = "gathers", f = "fishing catches" })[key:sub(1, 1)]
  out[#out + 1] = c(GOLD) .. O.Label(key) .. r_ .. c(GREY) .. "  - " .. plural(S.tot.n, noun) .. ", last " ..
    O.Ago(O.Now() - (S.last or 0)) .. (key:sub(1, 1) == "o" and S.nodes and S.nodes > 0 and (", " .. plural(S.nodes, "node")) or "") .. r_
  local since = O.SinceDay()
  local A, B = O.Split(S, since)
  out[#out + 1] = ""
  out[#out + 1] = c(WHITE) .. "Then vs now" .. r_ .. c(GREY) .. string.format(" (before %s: %s; since: %s)",
    O.DayLabel(since), plural(A.n, noun), plural(B.n, noun)) .. r_
  local res, m = O.CompareAll(S, A, B)
  local hidden = 0
  local shown = 0
  for _, r in ipairs(res) do
    if r.enough or (r.k1 + r.k2) > 0 then
      if shown < 25 then
        shown = shown + 1
        out[#out + 1] = "  " .. O.ItemName(r.id) .. (O.IsQuest(r.id) and " (quest)" or "") .. ": " ..
          rate(r.k2, r.n2) .. " -> " .. rate(r.k1, r.n1) .. "  " .. c(verdictColor(r)) .. O.CompareText(r) .. r_
      else hidden = hidden + 1 end
    end
  end
  if shown == 0 then out[#out + 1] = c(GREY) .. "  Nothing dropped in either period yet." .. r_ end
  if hidden > 0 then out[#out + 1] = c(GREY) .. "  " .. plural(hidden, "more item") .. " not shown." .. r_ end
  if m > 1 then
    out[#out + 1] = c(GREY) .. "  " .. m .. " items compared at once, so the verdicts are corrected for that (a few " ..
      "unlucky items are expected by chance)." .. r_
  end
  if A.n > 0 and B.n > 0 then
    local ga, gb = A.g / A.n, B.g / B.n
    if math.abs(ga - gb) >= 0.25 then
      out[#out + 1] = c(YELLOW) .. string.format("  Careful: %s of the corpses before and %s since were looted in a group;" ..
        " group loot rules can hide items from you.", O.Pct(A.g, A.n), O.Pct(B.g, B.n)) .. r_
    end
  end
  -- first hour vs later
  local F, L = O.AgeSplit(S)
  out[#out + 1] = ""
  out[#out + 1] = c(WHITE) .. "First hour vs later" .. r_ .. c(GREY) .. string.format(" (within a farming session: %s in the first hour, %s after)",
    plural(F.n, noun), plural(L.n, noun)) .. r_
  local ares = O.CompareAll(S, F, L)
  local anyAge = false
  for _, r in ipairs(ares) do
    -- CompareAll(S, before=F, recent=L): "lower now" reads as "lower after an hour"
    if r.enough then
      anyAge = true
      local txt = O.CompareText(r):gsub("^lower now", "lower after an hour"):gsub("^higher now", "higher after an hour")
      out[#out + 1] = "  " .. O.ItemName(r.id) .. ": " .. rate(r.k2, r.n2) .. " -> " .. rate(r.k1, r.n1) .. "  " ..
        c(verdictColor(r)) .. txt .. r_
    end
  end
  if not anyAge then out[#out + 1] = c(GREY) .. "  Not enough data yet: it needs " .. O.MIN_N .. "+ " .. noun[2] ..
    " both in the first hour and after it, and " .. O.MIN_K .. "+ drops." .. r_ end
  -- expected rates
  local anyExp = false
  for _, it in ipairs(O.Items(S)) do
    local p0 = O.Expected(key, it.id)
    if p0 then
      if not anyExp then out[#out + 1] = ""; out[#out + 1] = c(WHITE) .. "Against the rate you expect" .. r_ end
      anyExp = true
      local k, n = O.Count(S.tot, it.id)
      local r = O.JudgeExpected(k, n, p0)
      out[#out + 1] = "  " .. O.ItemName(it.id) .. ": expected " .. O.Pct(p0 * 100000, 100000) .. ", you got " .. rate(k, n) ..
        "  " .. c(verdictColor(r)) .. O.ExpectText(r) .. r_
    end
  end
  -- dry streaks
  local dry = {}
  for _, it in ipairs(O.Items(S)) do
    local d = O.Dry(S, it.id)
    if d and d.enough then dry[#dry + 1] = { id = it.id, d = d } end
  end
  table.sort(dry, function(a, b) return a.d.chance < b.d.chance end)
  if #dry > 0 then
    out[#out + 1] = ""
    out[#out + 1] = c(WHITE) .. "Dry streaks" .. r_
    for i = 1, math.min(#dry, 8) do
      local e = dry[i]
      local need, n90 = O.Needed(e.d.p, 1)
      out[#out + 1] = string.format("  %s: %s since the last one (at your usual %s that happens %s; " ..
        "about %d for a 90%% chance of one)%s", O.ItemName(e.id), plural(e.d.c, noun), O.Pct(e.d.p * 1000, 1000),
        O.Times(e.d.chance), n90 or 0, O.IsWatched(key, e.id) and " - watched" or "")
    end
  end
  -- yield
  local ylines, yrows, ym = {}, {}, 0
  for _, it in ipairs(O.Items(S)) do
    local e = S.tot.i[it.id]
    local multi = false
    for bkt in pairs(e.h) do if bkt > 1 then multi = true end end
    if multi and e.k >= O.MIN_K then
      local a, b = A.i[it.id], B.i[it.id]
      local y = { id = it.id, e = e }
      y.a1, y.an = a and (a.h[1] or 0) or 0, a and a.k or 0
      y.b1, y.bn = b and (b.h[1] or 0) or 0, b and b.k or 0
      if O.Judge(y.b1, y.bn, y.a1, y.an, 1).enough then ym = ym + 1 end
      yrows[#yrows + 1] = y
    end
  end
  -- several yields tested at once get the same correction as the drop rates
  for _, y in ipairs(yrows) do
    local r = O.Judge(y.b1, y.bn, y.a1, y.an, ym)
    local line = "  " .. O.ItemName(y.id) .. string.format(": %.1f each on average; single yields %s -> %s",
      y.e.q / y.e.k, rate(y.a1, y.an), rate(y.b1, y.bn))
    if r.enough then line = line .. "  " .. c(verdictColor(r)) .. O.CompareText(r) .. r_ end
    ylines[#ylines + 1] = line
  end
  if #ylines > 0 then
    out[#out + 1] = ""
    out[#out + 1] = c(WHITE) .. "Yield (how many per " .. noun[1] .. ")" .. r_
    for i = 1, math.min(#ylines, 8) do out[#out + 1] = ylines[i] end
  end
  -- notes
  out[#out + 1] = ""
  if (S.qmiss or 0) > 0 then
    out[#out + 1] = c(GREY) .. plural(S.qmiss, "quest item drop") .. " could not be matched to a quest objective and " ..
      "are not rated." .. r_
  end
  if (S.over or 0) > 0 then out[#out + 1] = c(GREY) .. "Some rare extra items were not tracked (limit " .. O.MAX_ITEMS ..
    " items per source)." .. r_ end
  out[#out + 1] = c(GREY) .. "Counts are " .. kindText .. "; a corpse with nothing to loot cannot be counted. Quest items " ..
    "count only corpses looted while a quest needed them. Different mob levels or a group can change rates too." .. r_
  return out
end

-- A plain report for a forum post or a ticket (no colours).
function O.Report(key)
  local S = db and db.src[key]
  if not S then return nil end
  local out = { "Oddsbook " .. O.VERSION .. " report: " .. O.Label(key) }
  for _, l in ipairs(O.DetailLines(key, false)) do out[#out + 1] = l end
  return table.concat(out, "\n")
end

-- Sources for the list, newest first, optionally filtered by text.
function O.ListSources(filter)
  local f = O.Norm(filter)
  local list = {}
  for key, S in pairs(db.src) do
    local label = O.Label(key)
    if not f or label:lower():find(f, 1, true) then
      list[#list + 1] = { key = key, label = label, n = S.tot.n, last = S.last or 0 }
    end
  end
  table.sort(list, function(a, b) if a.last ~= b.last then return a.last > b.last end return a.key < b.key end)
  return list
end

-- Finds a source by name: exact first, then prefix, then anywhere; then an item (its most recent source).
function O.Find(text)
  local f = O.Norm(text)
  if not f then return nil end
  local link = itemId(text)
  if link then local l = O.SourcesWithItem(link); return l[1] and l[1].key or nil, link end
  local best, bestRank, bestLast
  local function consider(key, label, rank, last)
    if not bestRank or rank < bestRank or (rank == bestRank and last > bestLast) then best, bestRank, bestLast = key, rank, last end
  end
  for key, S in pairs(db.src) do
    local l = O.Label(key):lower()
    local base = l:gsub(" %(gathered%)$", ""):gsub(" %(pick pocket%)$", "")
    if l == f or base == f then consider(key, l, 1, S.last or 0)
    elseif l:sub(1, #f) == f then consider(key, l, 2, S.last or 0)
    elseif l:find(f, 1, true) then consider(key, l, 4, S.last or 0) end
  end
  local id = O.FindItem(text)
  if id and (not bestRank or bestRank > 1) then
    local l = O.SourcesWithItem(id)
    if l[1] then
      local rank = (O.Norm(O.ItemName(id)) == f) and 1 or 3
      if not bestRank or rank < bestRank then return l[1].key, id end
    end
  end
  return best
end
function O.FindItem(text)
  local link = itemId(text)
  if link then return link end
  local f = O.Norm(text)
  if not f then return nil end
  local exact, prefix, any
  for id, m in pairs(db.items) do
    local n = O.Norm(m.n)
    if n then
      if n == f then if not exact or id < exact then exact = id end
      elseif n:sub(1, #f) == f then if not prefix or id < prefix then prefix = id end
      elseif n:find(f, 1, true) then if not any or id < any then any = id end end
    end
  end
  return exact or prefix or any
end

-- Saved variables -----------------------------------------------------------------------------------------------------------
O.DEFAULTS = { alerts = true, since = "today" }
local function cleanAgg(A)
  if type(A) ~= "table" then return newAgg() end
  local out = newAgg()
  out.n = cnum(A.n)
  out.g = math.min(cnum(A.g), out.n)
  if type(A.i) == "table" then
    for id, e in pairs(A.i) do
      if type(id) == "number" and type(e) == "table" then
        local k = math.min(cnum(e.k), out.n)
        local h = {}
        if type(e.h) == "table" then for b, c in pairs(e.h) do if type(b) == "number" and b >= 1 and b <= 5 then h[math.floor(b)] = cnum(c) end end end
        if k > 0 then out.i[id] = { k = k, q = math.max(cnum(e.q), k), h = h } end
      end
    end
  end
  if type(A.qe) == "table" then for id, c in pairs(A.qe) do if type(id) == "number" then out.qe[id] = math.min(cnum(c), out.n) end end end
  return out
end
O.CleanAgg = cleanAgg
function O.CleanSource(S, today)
  if type(S) ~= "table" then return nil end
  local out = O.NewSource(type(S.kind) == "string" and S.kind or "m")
  out.first, out.last = cnum(S.first), cnum(S.last)
  out.nodes, out.qmiss, out.over = cnum(S.nodes), cnum(S.qmiss), cnum(S.over)
  out.old = cleanAgg(S.old)
  if type(S.days) == "table" then
    for d, A in pairs(S.days) do
      if type(d) == "number" and d == math.floor(d) then
        if today and d < today - O.KEEP_DAYS then O.Merge(out.old, cleanAgg(A))
        elseif not today or d <= today + 1 then out.days[d] = cleanAgg(A) end
      end
    end
  end
  if type(S.age) == "table" then
    for b, A in pairs(S.age) do if type(b) == "number" and b >= 1 and b <= 5 then out.age[math.floor(b)] = cleanAgg(A) end end
  end
  -- lifetime totals are rebuilt from the days, so they always agree
  out.tot = O.Merge(newAgg(), out.old)
  for _, A in pairs(out.days) do O.Merge(out.tot, A) end
  if type(S.streak) == "table" then
    for id, st in pairs(S.streak) do
      if type(id) == "number" and type(st) == "table" and out.tot.i[id] then out.streak[id] = { c = cnum(st.c), a = st.a == true or nil } end
    end
  end
  if type(S.qmap) == "table" then
    for id, nm in pairs(S.qmap) do if type(id) == "number" and str(nm) then out.qmap[id] = nm:sub(1, 80) end end
  end
  if type(S.pend) == "table" then
    local n = 0
    for nm, P in pairs(S.pend) do
      if str(nm) and type(P) == "table" and n < O.MAX_PEND then
        n = n + 1
        local p = { d = {}, a = {}, t = cnum(P.t), s = cnum(P.s) }
        if type(P.d) == "table" then for d, c in pairs(P.d) do if type(d) == "number" then p.d[d] = cnum(c) end end end
        if type(P.a) == "table" then for b, c in pairs(P.a) do if type(b) == "number" and b >= 1 and b <= 5 then p.a[b] = cnum(c) end end end
        if type(P.w) == "table" then
          local nw = 0
          for w, v in pairs(P.w) do
            if nw < 50 and str(w) and #w <= 60 and v == true then p.w = p.w or {}; p.w[w] = true; nw = nw + 1 end
          end
        end
        out.pend[nm] = p
      end
    end
  end
  if out.tot.n == 0 then return nil end
  return out
end

function O.Init()
  if type(OddsbookDB) ~= "table" then OddsbookDB = {} end
  if type(OddsbookCharDB) ~= "table" then OddsbookCharDB = {} end
  db, me = OddsbookDB, OddsbookCharDB
  O.db, O.me = db, me
  if type(db.opts) ~= "table" then db.opts = {} end
  if type(db.opts.alerts) ~= "boolean" then db.opts.alerts = O.DEFAULTS.alerts end
  local s = db.opts.since
  if not ((type(s) == "number" and s == math.floor(s) and s > 0) or s == "today" or s == "3d" or s == "7d") then db.opts.since = "today" end
  local today = O.Day()
  local src, count = {}, 0
  if type(db.src) == "table" then
    for key, S in pairs(db.src) do
      if type(key) == "string" and key:match("^[msopf]:.+$") and #key <= 60 then
        local c = O.CleanSource(S, today)
        if c then src[key] = c; count = count + 1 end
      end
    end
  end
  db.src = src
  while count > O.MAX_SOURCES do O.TrimSources(); count = count - 1 end
  local function cleanMap(t, cap, valid)
    local out, n = {}, 0
    if type(t) == "table" then
      for k, v in pairs(t) do if n < cap and valid(k, v) then out[k] = v; n = n + 1 end end
    end
    return out, n
  end
  db.names, db.nameCount = cleanMap(db.names, O.MAX_NAMES, function(k, v)
    return type(k) == "string" and k:match("^[no]:%d+$") and str(v) ~= nil and #v <= 60 end)
  db.items, db.itemCount = cleanMap(db.items, O.MAX_ITEMMETA, function(k, v)
    return type(k) == "number" and type(v) == "table" and (v.n == nil or (str(v.n) ~= nil and #v.n <= 80)) end)
  for _, m in pairs(db.items) do m.quest = m.quest == true or nil; m.q = num(m.q) end
  db.watch = cleanMap(db.watch, O.MAX_WATCH, function(k, v) return type(k) == "number" and v == true end)
  db.expect = cleanMap(db.expect, 400, function(k, v)
    return type(k) == "string" and k:match("^[msopf]:.+|%d+$") ~= nil and num(v) ~= nil and v > 0 and v < 1 end)
  db.seen = cleanMap(db.seen, 3000, function(k, v) return type(k) == "string" and num(v) ~= nil end)
  db.skipped = cnum(db.skipped)
  if type(db.skipWhy) ~= "string" then db.skipWhy = nil end
  me.paused = me.paused == true or nil
  me.sess = cleanMap(me.sess, 400, function(k, v)
    return type(k) == "string" and type(v) == "table" and num(v.s) ~= nil and num(v.l) ~= nil and v.l >= v.s end)
  db.version = O.VERSION
  session.wantDirty = true
end

-- Commands ----------------------------------------------------------------------------------------------------------------------
O.HELP = {
  "/odds - open the window (bad luck or a changed drop rate?)",
  "/odds <creature, node or item> - open that source (an item opens its latest source)",
  "/odds since today | 3d | 7d | 12-08 - where 'then vs now' splits (now: since <day>)",
  "/odds expect <item> <percent> - the rate a guide gives, e.g. /odds expect felcloth 6 (/odds expect <item> off)",
  "/odds watch <item> - a line after combat when its dry streak gets rare (1 in 20); /odds unwatch <item>; /odds watch lists",
  "/odds report [name] - a plain text report to copy for a forum post or a ticket",
  "/odds alerts on|off - dry streak lines (watched items and items your quests need)",
  "/odds status - what is recorded",
  "/odds forget <name> | forget all - delete records (asks to confirm)",
  "/odds off|on (pause|resume) - pause this character: no lines, no window; loot is still counted quietly",
}
local function onOff(arg, current)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not current
end

function O.SetPaused(v)
  me.paused = v and true or nil
  if v then
    session.queued = nil
    if O.HideAll then O.HideAll() end
    say("paused on this character. Loot is still counted quietly; /odds on to resume.")
  else say("resumed.") end
  O.Changed("opts")
end

function O.Status()
  local n, corpses, items = 0, 0, 0
  for _, S in pairs(db.src) do
    n = n + 1
    corpses = corpses + S.tot.n
    for _ in pairs(S.tot.i) do items = items + 1 end
  end
  local w = 0
  for _ in pairs(db.watch) do w = w + 1 end
  local lines = {
    string.format("%s, %s counted, %s tracked.", plural(n, "source"), plural(corpses, "loot"), plural(items, "item rate")),
    "Then vs now splits at " .. O.SinceLabel() .. "; dry streak lines " .. (db.opts.alerts and "on" or "off") ..
      " (" .. plural(w, "watched item") .. ")" .. (O.Paused() and "; paused on this character" or "") .. ".",
  }
  if (db.skipped or 0) > 0 then
    lines[#lines + 1] = plural(db.skipped, "loot window") .. " skipped because the game hid or had not loaded part of it " ..
      "(last: " .. tostring(db.skipWhy) .. "). Skipping keeps the rates honest."
  end
  return lines
end

function O.SetExpect(arg)
  local itemText, pct = arg:match("^(.-)%s+(%S+)$")
  if not itemText or itemText == "" then return false, "usage: /odds expect <item> <percent>, e.g. /odds expect felcloth 6" end
  local id = O.FindItem(itemText)
  if not id then return false, "no item called '" .. itemText .. "' in your records yet." end
  local key = (O.ui and O.ui.sel and db.src[O.ui.sel] and db.src[O.ui.sel].tot.i[id]) and O.ui.sel or nil
  if not key then local l = O.SourcesWithItem(id); key = l[1] and l[1].key end
  if not key then return false, "no source has dropped " .. O.ItemName(id) .. " yet." end
  if pct == "off" or pct == "clear" then
    db.expect[key .. "|" .. id] = nil
    O.Changed("data")
    return true, "expected rate for " .. O.ItemName(id) .. " from " .. O.Label(key) .. " cleared."
  end
  local p = num(tonumber((pct:gsub("%%$", ""))))   -- num(): "nan" and "inf" can parse on some C libraries
  if not p or p <= 0 or p >= 100 then return false, "the percent must be between 0 and 100, e.g. 6 or 0.5." end
  db.expect[key .. "|" .. id] = p / 100
  O.Changed("data")
  return true, "expecting " .. O.Pct(p * 1000, 100000) .. " " .. O.ItemName(id) .. " from " .. O.Label(key) .. "."
end

function O.Forget(arg)
  local t = O.Now()
  if arg == "all confirm" or arg == "all yes" then
    if session.forgetAll and t - session.forgetAll <= 60 then
      db.src, db.expect, db.seen = {}, {}, {}
      me.sess = {}
      session.forgetAll = nil
      O.Changed("data")
      return "every record forgotten."
    end
    return "type /odds forget all first."
  end
  if arg == "all" then
    session.forgetAll = t
    return "this deletes every record on every character. Type /odds forget all confirm within a minute to do it."
  end
  local confirm = arg:match("^(.-)%s+confirm$")
  local key = O.Find(confirm or arg)
  if not key then return "nothing called '" .. (confirm or arg) .. "' in your records." end
  if confirm then
    if session.forgetKey == key and t - (session.forgetAt or 0) <= 60 then
      db.src[key] = nil
      for k in pairs(db.expect) do if k:sub(1, #key + 1) == key .. "|" then db.expect[k] = nil end end
      me.sess[key] = nil
      session.forgetKey = nil
      O.Changed("data")
      return "records for " .. O.Label(key) .. " forgotten."
    end
    return "type /odds forget " .. (confirm or arg) .. " first."
  end
  session.forgetKey, session.forgetAt = key, t
  return "this deletes " .. plural(db.src[key].tot.n, O.Noun(key)) .. " of " .. O.Label(key) ..
    ". Type /odds forget " .. arg .. " confirm within a minute to do it."
end

function O.Slash(input)
  if not db then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  local lcmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if lcmd == "off" or lcmd == "pause" then O.SetPaused(true)
  elseif lcmd == "on" or lcmd == "resume" then O.SetPaused(false)
  elseif lcmd == "help" or lcmd == "?" then for _, l in ipairs(O.HELP) do say(l) end
  elseif lcmd == "status" then for _, l in ipairs(O.Status()) do say(l) end
  elseif O.Paused() then say("paused on this character - /odds on to resume.")
  elseif lcmd == "since" then
    if larg == "" then say("then vs now splits at " .. O.SinceLabel() .. ". /odds since today | 3d | 7d | 12-08"); return end
    local day, kind = O.ParseSince(larg)
    if not day and kind == "old" then
      say("day-by-day records are kept for " .. O.KEEP_DAYS .. " days, so the split can be at most " .. O.KEEP_DAYS ..
        " days back (" .. O.DayLabel(O.Day() - O.KEEP_DAYS) .. ").")
      return
    end
    if not day then say("did not understand '" .. arg .. "'. Try today, 3d, 7d, 12-08 or 2026-12-08."); return end
    db.opts.since = (kind == "date" or (kind and not O.SINCE[kind])) and day or kind
    O.Changed("opts")
    say("then vs now now splits at " .. O.SinceLabel() .. ".")
  elseif lcmd == "expect" then
    local _, msg = O.SetExpect(arg)
    say(msg)
  elseif lcmd == "watch" or lcmd == "unwatch" then
    if arg == "" then
      local names = {}
      for id in pairs(db.watch) do names[#names + 1] = O.ItemName(id) end
      table.sort(names)
      say(#names == 0 and "no watched items. /odds watch <item>" or ("watching: " .. table.concat(names, ", ")))
      return
    end
    local id = O.FindItem(arg)
    if not id then say("no item called '" .. arg .. "' in your records yet."); return end
    if lcmd == "watch" then
      local n = 0
      for _ in pairs(db.watch) do n = n + 1 end
      if n >= O.MAX_WATCH and not db.watch[id] then say("at most " .. O.MAX_WATCH .. " watched items."); return end
      db.watch[id] = true
      say("watching " .. O.ItemName(id) .. (db.opts.alerts and "." or " (dry streak lines are off: /odds alerts on)."))
    else
      db.watch[id] = nil
      say("no longer watching " .. O.ItemName(id) .. ".")
    end
    O.Changed("opts")
  elseif lcmd == "alerts" then
    db.opts.alerts = onOff(larg, db.opts.alerts)
    if not db.opts.alerts then session.queued = nil end
    say("dry streak lines " .. (db.opts.alerts and "on" or "off") .. ".")
    O.Changed("opts")
  elseif lcmd == "forget" then
    if larg == "" then say("usage: /odds forget <name> or /odds forget all"); return end
    say(O.Forget(larg))
  elseif lcmd == "report" then
    local key = (arg ~= "" and O.Find(arg)) or (O.ui and O.ui.sel) or (O.ListSources()[1] or {}).key
    if not key or not db.src[key] then say("no records to report yet."); return end
    if inCombat() then say("after combat."); return end
    if O.ShowCopy then O.ShowCopy(O.Report(key)) else for l in O.Report(key):gmatch("[^\n]+") do say(l) end end
  elseif lcmd == "" or lcmd == "show" then
    if inCombat() then say("after combat."); return end
    if O.Toggle then O.Toggle() else for _, l in ipairs(O.Status()) do say(l) end end
  else
    local key = O.Find(raw)
    if not key then say("nothing called '" .. raw .. "' in your records. /odds help"); return end
    if inCombat() then say("after combat."); return end
    if O.Open then O.Open(key) else for _, l in ipairs(O.DetailLines(key, false)) do say(l) end end
  end
end

-- True when another addon already registered this command.
function O.SlashTaken(cmd)
  for key in pairs(SlashCmdList) do
    if key ~= "ODDSBOOK" and type(key) == "string" then
      for i = 1, 9 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if v == nil then break end
        if type(v) == "string" and v:lower() == cmd then return true end
      end
    end
  end
  return false
end

-- Events ------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
O.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED", "UNIT_SPELLCAST_SENT",
  "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "QUEST_LOG_UPDATE",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function O.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Oddsbook" then return end
    O.Init()
    SLASH_ODDSBOOK1 = "/oddsbook"
    if not O.SlashTaken("/odds") then SLASH_ODDSBOOK2 = "/odds" end
    SlashCmdList.ODDSBOOK = O.Slash
    if O.InitUI then O.InitUI() end
    return
  end
  if not db then return end
  -- the combat flag is kept up to date even while paused
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true; return end
  if event == "PLAYER_REGEN_ENABLED" then session.combat = false; O.FlushAlert(); return end
  if event == "PLAYER_LOGIN" then
    session.combat = call(InCombatLockdown) == true
    session.tz = nil
    return
  end
  if event == "LOOT_READY" or event == "LOOT_OPENED" then O.OnLoot(event, ...)
  elseif event == "LOOT_CLOSED" then O.OnLootClosed()
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" or event == "UNIT_SPELLCAST_SENT" then
    local unit, a2, a3, a4 = ...
    if isSecret(unit) or unit ~= "player" then return end
    O.OnCast(unit, a2, a3, a4, event)
  elseif event == "PLAYER_TARGET_CHANGED" then O.LearnUnit("target")
  elseif event == "UPDATE_MOUSEOVER_UNIT" then O.LearnUnit("mouseover")
  elseif event == "QUEST_LOG_UPDATE" then session.wantDirty = true
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(O.OnEvent, ...)
  if not ok and O.debug then say("error: " .. tostring(err)) end
end)
