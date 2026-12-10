-- Oomwise: how long does my mana last, and what do I drop so it lasts the fight?
-- WoW: Forever changed the mana side of several hybrid and ranged classes: hunters run dry on long boss fights
-- ("Hunters - The Mana Issue"), and feral druids pay mana for every shift plus Shifting Power ("Feral Druid -
-- Shapeshifting Costs and Utility"). Oomwise answers, out of combat, from your own client's numbers:
-- * Plan: the mana spells you use and how often. It reads each spell's cost, cast time and cooldown, your regen
--   while casting and outside the five-second rule, and says how long full mana lasts, whether it lasts your fight,
--   and the smallest change that would make it last (drop the last spell, or use it less often). Every suggestion
--   is checked with the same calculation before it is shown.
-- * Druid forms: what a round trip costs (Bear and back to Cat, a heal and back, Travel and back, Shifting Power)
--   and how many you can afford from full and from now.
-- * Fight log: the mana you actually had when each fight started and ended (both read outside combat), so the
--   plan can be compared with what really happened. Fewer than 3 fights give "not enough data".
-- Read-only: it casts nothing, sends no chat or addon messages, makes no protected calls and reads nothing that
-- the client hides in combat. In combat it reads only your own mana when a fight starts and, right after you cast
-- a plan spell, that spell's cooldown (a hidden value is simply skipped).
Oomwise = {}
local O = Oomwise
O.VERSION = "0.1.1"
O.CAP = 60                  -- Forever's level cap, even when the client says more
O.GCD = 1.5                 -- global cooldown when the client does not say
O.FIVE = 5                  -- the five-second rule: no spirit regen for 5 s after a mana spell
O.MIN_FIGHT = 15            -- shorter fights are not logged
O.MAX_FIGHTS = 40
O.MAX_PLAN = 8
O.MAX_CD = 60
O.DRY = 0.02                -- a fight that ends at or below 2% mana "ran dry" (the real burn rate is unknown)
O.NOTE_GAP = 600            -- at most one after-fight note per 10 minutes
O.LOGIN_QUIET = 10
O.CACHE_AGE = 3             -- an out-of-combat mana reading this fresh can stand in for the start of a fight
O.DEFAULT_FIGHT = 120
O.MIN_EVERY, O.MAX_EVERY = 1, 3600
O.MIN_LEN, O.MAX_LEN = 10, 1800
O.MANA = 0                  -- Enum.PowerType.Mana

-- Starting plans. Spells you do not know are skipped; the list order is the priority (top = keep longest).
O.PRESETS = {
  HUNTER = { { name = "Aimed Shot" }, { name = "Multi-Shot" }, { name = "Arcane Shot" }, { name = "Serpent Sting", every = 15 } },
  DRUID = { { name = "Shifting Power" }, { name = "Cat Form", every = 60 } },
}

-- Druid round trips: each is a list of alternatives per step; the first known spell of a step is used.
O.TRIPS = {
  { key = "bear", text = "Bear and back to Cat", steps = { { "Dire Bear Form", "Bear Form" }, { "Cat Form" } } },
  { key = "bearsp", text = "Bear, back to Cat, then Shifting Power", steps = { { "Dire Bear Form", "Bear Form" }, { "Cat Form" }, { "Shifting Power" } } },
  { key = "heal", text = "Regrowth and back to Cat", steps = { { "Regrowth" }, { "Cat Form" } } },
  { key = "touch", text = "Healing Touch and back to Cat", steps = { { "Healing Touch" }, { "Cat Form" } } },
  { key = "curse", text = "Remove Curse and back to Cat", steps = { { "Remove Curse" }, { "Cat Form" } } },
  { key = "travel", text = "Travel Form and back to Cat", steps = { { "Travel Form" }, { "Cat Form" } } },
  { key = "sp", text = "Shifting Power alone", steps = { { "Shifting Power" } } },
}
O.FORM_SPELLS = { "Cat Form", "Bear Form", "Dire Bear Form", "Travel Form", "Aquatic Form", "Moonkin Form", "Shifting Power",
  "Regrowth", "Healing Touch", "Rejuvenation", "Remove Curse", "Abolish Poison", "Innervate" }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v)
  if isSecret(v) then return nil end
  if v == true or v == 1 then return true end
  if v == false or v == 0 or v == nil then return false end
  return nil
end
O.isSecret, O.str, O.num, O.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
local function api(space, name)
  local t = rawget(_G, space)
  local f = type(t) == "table" and t[name] or nil
  if type(f) == "function" then return f end
end
-- the modern C_ function first, the classic global as a fallback
local function pick(space, name, global)
  return api(space, name) or (type(rawget(_G, global or name)) == "function" and rawget(_G, global or name)) or nil
end
O.call, O.api, O.pick = call, api, pick

local db, me
local session = { combat = false, fight = nil, encounter = nil, quietUntil = 0, lastMana = nil, lastManaAt = nil,
  clearAsk = nil, resetAsk = nil, snap = nil, cdToken = 0 }
O.session = session

local function clockNow() return num(call(rawget(_G, "GetTime"))) or 0 end
local function now() return num(call(rawget(_G, "time"))) or 0 end
O.clockNow, O.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff4fa8ffOomwise:|r " .. msg) end end
O.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
O.plural = plural
O.GREY, O.GOOD, O.BAD, O.WARN = "|cff9d9d9d", "|cff40ff40", "|cffff5050", "|cffffd040"

function O.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return call(rawget(_G, "InCombatLockdown")) == true
end
O.InCombat = inCombat
local function quiet() return clockNow() < (session.quietUntil or 0) end
O.Quiet = quiet
function O.StartLoginQuiet() session.quietUntil = clockNow() + O.LOGIN_QUIET end

local listeners = {}
function O.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end
O.Changed = changed

-- Text -------------------------------------------------------------------------------------------------------------------------
-- Cuts a string to at most n bytes without splitting a UTF-8 character.
function O.Cut(s, n)
  s = tostring(s or "")
  n = math.max(0, math.floor(n or 0))
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end
-- Text shown in chat: a lone "|" would start an escape code.
function O.Plain(s) return (tostring(s or ""):gsub("|", "||")) end
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
O.trim = trim

-- 125 -> "2:05"; an hour or more -> "1 h 5 min"
function O.Clock(sec)
  sec = num(sec)
  if not sec or sec < 0 then return nil end
  sec = math.floor(sec + 0.5)
  if sec >= 3600 then
    local h, m = math.floor(sec / 3600), math.floor((sec % 3600) / 60)
    return h .. " h " .. m .. " min"
  end
  return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end
-- For "mana lasts X": rounded down, so 119.6 s never reads as a 2:00 that "does not last your 2:00 fight".
function O.ClockDown(sec)
  sec = num(sec)
  if not sec or sec < 0 then return nil end
  return O.Clock(math.floor(sec + 1e-6))
end

-- "1:30" / "90" / "2m" -> seconds, or nil
function O.ParseTime(s)
  s = trim(str(s) or ""):lower()
  local m, sec = s:match("^(%d+):(%d%d)$")
  if m then return tonumber(m) * 60 + tonumber(sec) end
  local n = s:match("^(%d+)s?$")
  if n then return tonumber(n) end
  local mm = s:match("^(%d+)m$") or s:match("^(%d+) ?min$")
  if mm then return tonumber(mm) * 60 end
  return nil
end

-- one decimal, no "-0.0"
function O.Rate(x)
  x = num(x)
  if not x then return "?" end
  local r = math.floor(x * 10 + 0.5) / 10
  if r == 0 then r = 0 end
  if r == math.floor(r) then return string.format("%d", r) end
  return string.format("%.1f", r)
end

function O.Pct(x, max)
  x, max = num(x), num(max)
  if not x or not max or max <= 0 then return "?" end
  return math.floor(x / max * 100 + 0.5) .. "%"
end

-- Reading the game ---------------------------------------------------------------------------------------------------------------
function O.Class()
  local _, token = call(rawget(_G, "UnitClass"), "player")
  return str(token)
end

function O.Mana()
  local v = num(call(rawget(_G, "UnitPower"), "player", O.MANA))
  if v and v >= 0 then return v end
end
function O.ManaMax()
  local v = num(call(rawget(_G, "UnitPowerMax"), "player", O.MANA))
  if v and v >= 0 then return v end
end

-- mana per second: outside the five-second rule, and while casting (either may be nil = unknown)
function O.Regen()
  local base, casting = call(rawget(_G, "GetManaRegen"))
  base, casting = num(base), num(casting)
  if base and base < 0 then base = nil end
  if casting and casting < 0 then casting = nil end
  return base, casting
end

local function spellName(id)
  local n = str(call(api("C_Spell", "GetSpellName"), id))
  if n then return n end
  return str((call(rawget(_G, "GetSpellInfo"), id)))
end
O.SpellName = spellName

-- The spellbook: { {id, name} } in book order (ranks ascending), or nil when it could not be read.
local SPELL_TYPES = { SPELL = true, spell = true }
function O.Book()
  local out = {}
  local B = rawget(_G, "C_SpellBook")
  if type(B) == "table" and B.GetNumSpellBookSkillLines and B.GetSpellBookSkillLineInfo and B.GetSpellBookItemInfo then
    local tabs = num(call(B.GetNumSpellBookSkillLines))
    if not tabs then return nil end
    local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
    local TY = Enum and Enum.SpellBookItemType
    for t = 1, tabs do
      local info = call(B.GetSpellBookSkillLineInfo, t)
      if type(info) == "table" and not info.shouldHide then
        local off, n = num(info.itemIndexOffset) or 0, num(info.numSpellBookItems) or 0
        for i = off + 1, off + n do
          local it = call(B.GetSpellBookItemInfo, i, bank)
          if type(it) == "table" then
            local kind = it.itemType
            local okType = SPELL_TYPES[kind] or (TY and kind == TY.Spell) or (not TY and kind == 1)
            local id = num(it.spellID) or num(it.actionID)
            local name = str(it.name) or (id and spellName(id)) or str(call(B.GetSpellBookItemName, i, bank))
            if okType and id and name and not it.isPassive then out[#out + 1] = { id = id, name = name } end
          end
        end
      end
    end
    return out
  end
  local numTabs, tabInfo, info = rawget(_G, "GetNumSpellTabs"), rawget(_G, "GetSpellTabInfo"), rawget(_G, "GetSpellBookItemInfo")
  if type(numTabs) ~= "function" or type(tabInfo) ~= "function" or type(info) ~= "function" then return nil end
  local tabs = num(call(numTabs))
  if not tabs then return nil end
  for t = 1, tabs do
    local _, _, off, n = call(tabInfo, t)
    off, n = num(off) or 0, num(n) or 0
    for i = off + 1, off + n do
      local kind, id = call(info, i, "spell")
      id = num(id)
      local name = id and spellName(id)
      if SPELL_TYPES[kind] and id and name then out[#out + 1] = { id = id, name = name } end
    end
  end
  return out
end

-- The highest known rank of a spell by name (or id): id, name. nil when you do not know it (or the book is unreadable).
function O.FindSpell(what, book)
  local wantId = num(what) or (type(what) == "string" and tonumber(what:match("^%d+$") or ""))
  local want = str(what)
  if wantId then want = spellName(wantId) end
  if not want then return nil end
  local lw = want:lower()
  book = book or O.Book()
  if book then
    local found
    for _, e in ipairs(book) do
      if e.name:lower() == lw then found = e end   -- later entries are higher ranks
    end
    if found then return found.id, found.name end
    return nil
  end
  return nil
end

-- Mana cost of a spell: a number (0 = costs no mana), or nil when unknown (unreadable, secret, or a percent of base mana).
function O.Cost(id)
  local f = pick("C_Spell", "GetSpellPowerCost", "GetSpellPowerCost")
  if not f or not num(id) then return nil end
  local okk, list = pcall(f, id)
  if not okk or type(list) ~= "table" then return nil end
  for _, p in ipairs(list) do
    if type(p) ~= "table" then return nil end
    local ty = p.type
    if isSecret(ty) then return nil end
    if ty == nil and str(p.name) == nil then return nil end   -- a power entry we cannot place is unknown, not free
    local isMana = ty == O.MANA or str(p.name) == "MANA"
    if isMana then
      local cost, pct, perSec = num(p.cost), num(p.costPercent), num(p.costPerSec)
      if isSecret(p.cost) then return nil end
      if cost and cost > 0 then return cost end
      if pct and pct > 0 then return nil end
      if perSec and perSec > 0 then return nil end   -- mana per second of channel: not modelled, so unknown
      if cost == 0 then return 0 end
      return nil
    end
  end
  return 0
end

-- Cast time in seconds (0 = instant), or nil
function O.CastTime(id)
  local info = call(api("C_Spell", "GetSpellInfo"), id)
  if type(info) == "table" then
    local ms = num(info.castTime)
    if ms and ms >= 0 then return ms / 1000 end
  end
  local g = rawget(_G, "GetSpellInfo")
  if type(g) == "function" then
    local _, _, _, ms = call(g, id)
    ms = num(ms)
    if ms and ms >= 0 then return ms / 1000 end
  end
  return nil
end

-- base cooldown and global cooldown in seconds (nil when unknown)
function O.BaseCooldown(id)
  local cd, gcd = call(rawget(_G, "GetSpellBaseCooldown"), id)
  cd, gcd = num(cd), num(gcd)
  return (cd and cd >= 0) and cd / 1000 or nil, (gcd and gcd > 0) and gcd / 1000 or nil
end

-- The cooldown to plan with: the one you were seen to get (talents included), else the base one. Second value: "seen"/"base".
function O.Cooldown(id)
  local seen = me and me.cd and num(me.cd[id])
  if seen and seen > 0 then return seen, "seen" end
  local base = O.BaseCooldown(id)
  if base then return base, "base" end
  return nil, nil
end

-- Snapshot of what the plan needs, read out of combat. nil in combat.
function O.Snapshot()
  if inCombat() then return session.snap end
  local base, casting = O.Regen()
  local snap = { max = O.ManaMax(), cur = O.Mana(), base = base, casting = casting, class = O.Class(), at = clockNow() }
  session.snap = snap
  return snap
end

-- The plan ---------------------------------------------------------------------------------------------------------------------------
-- A plan row read from the client: { name, id, cost, cast, cd, gcd, every, interval, mode, known, cdFrom }
function O.Resolve(entry, book)
  local row = { name = entry.name, every = entry.every }
  local id, name = O.FindSpell(entry.name, book)
  if not id then row.known = false; return row end
  row.known, row.id, row.name = true, id, name
  row.cost = O.Cost(id)
  row.cast = O.CastTime(id)
  local cd, from = O.Cooldown(id)
  local _, gcd = O.BaseCooldown(id)
  row.cd, row.cdFrom, row.gcd = cd, from, gcd or O.GCD
  return O.Interval(row)
end

-- How often a row is cast. mode: "every" (your number), "cd" (on cooldown), "spam" (no cooldown: back to back).
function O.Interval(row)
  local busy = math.max(row.gcd or O.GCD, row.cast or 0)
  row.busy = busy
  if num(row.every) and row.every > 0 then
    -- "every 5" on a 10 s cooldown is still only once per cooldown
    local floor = (num(row.cd) and row.cd > 0) and (row.cd + (row.cast or 0)) or 0
    row.mode, row.interval = "every", math.max(row.every, busy, floor)
  elseif num(row.cd) and row.cd > 0 then
    row.mode, row.interval = "cd", math.max(row.cd + (row.cast or 0), busy)
  elseif num(row.cd) then
    row.mode, row.interval = "spam", busy
  else
    row.mode, row.interval = "unknown", nil
  end
  return row
end

-- The calculation. rows: resolved rows in priority order. ctx: { max, cur, base, casting, fight }.
-- Returns { spend, regen, net, lasts, lastsNow, fits, sustain, scale, unknown = {names}, missing = {names}, used = n }.
function O.Compute(rows, ctx)
  local r = { unknown = {}, missing = {}, used = 0, spend = 0, casts = 0, busy = 0 }
  local max = num(ctx.max)
  if not max or max <= 0 then r.noMana = true; return r end
  local live = {}
  for _, row in ipairs(rows) do
    if not row.known then r.missing[#r.missing + 1] = row.name
    elseif row.cost == nil or row.interval == nil then r.unknown[#r.unknown + 1] = row.name
    else live[#live + 1] = row end
  end
  for _, row in ipairs(live) do r.busy = r.busy + row.busy / row.interval end
  r.scale = r.busy > 1 and (1 / r.busy) or 1   -- the global cooldown cannot be used more than all the time
  for _, row in ipairs(live) do
    local rate = r.scale / row.interval
    r.spend = r.spend + row.cost * rate
    if row.cost > 0 then r.casts = r.casts + rate end
    r.used = r.used + 1
  end
  local base, casting = num(ctx.base), num(ctx.casting)
  if casting then
    local frac = r.casts > 0 and math.max(0, 1 - O.FIVE * r.casts) or 1   -- share of time outside the five-second rule
    r.frac = frac
    r.regen = casting + (math.max(base or casting, casting) - casting) * frac
  elseif base and r.casts == 0 then
    r.regen = base
  else
    r.regen = nil   -- unknown: the net below then ignores regen (pessimistic) and says so
  end
  r.net = r.spend - (r.regen or 0)
  if r.net <= 1e-6 then
    r.sustain = true
  else
    r.lasts = max / r.net
    local cur = num(ctx.cur)
    if cur then r.lastsNow = math.max(0, cur) / r.net end
  end
  local fight = num(ctx.fight) or O.DEFAULT_FIGHT
  r.fight = fight
  r.fits = r.sustain == true or (r.lasts ~= nil and r.lasts >= fight)
  -- spells in the plan, but none of them could be calculated: regen alone is no verdict on the plan
  r.none = r.used == 0 and (#r.unknown > 0 or #r.missing > 0)
  return r
end

local function copyRows(rows)
  local out = {}
  for i, row in ipairs(rows) do
    local c = {}
    for k, v in pairs(row) do c[k] = v end
    out[i] = c
  end
  return out
end

-- The smallest change that makes the plan last the fight, verified with Compute. nil when it already fits or nothing helps.
-- { drop = {names}, dropLasts } and/or { slow = name, slowEvery, slowWas, slowLasts }
function O.Suggest(rows, ctx)
  local base = O.Compute(rows, ctx)
  if base.fits or base.noMana then return nil end
  local out = {}
  -- 1) drop spells from the bottom of the list (only the ones that cost mana)
  local work = copyRows(rows)
  local dropped = {}
  local costing = 0
  for _, row in ipairs(work) do if row.known and num(row.cost) and row.cost > 0 and row.interval then costing = costing + 1 end end
  for i = #work, 1, -1 do
    local row = work[i]
    if costing <= 1 then break end   -- the top mana spell is always kept: "drop everything" is no advice
    if row.known and num(row.cost) and row.cost > 0 and row.interval then
      costing = costing - 1
      table.remove(work, i)
      dropped[#dropped + 1] = row.name
      local c = O.Compute(work, ctx)
      if c.fits then
        out.drop, out.dropLasts, out.dropSustain = dropped, c.lasts, c.sustain
        break
      end
    end
  end
  -- 2) use the lowest-priority mana spell less often
  for i = #rows, 1, -1 do
    local row = rows[i]
    if row.known and num(row.cost) and row.cost > 0 and row.interval then
      local function with(every)
        local w = copyRows(rows)
        w[i].every = every
        O.Interval(w[i])
        return O.Compute(w, ctx)
      end
      if with(O.MAX_EVERY).fits then
        local lo, hi = row.interval, O.MAX_EVERY
        for _ = 1, 40 do
          local mid = (lo + hi) / 2
          if with(mid).fits then hi = mid else lo = mid end
        end
        local every = math.ceil(hi)
        -- the search ends just above an exact threshold: 10.0000001 must not become 11 when 10 already lasts
        if every - 1 > row.interval and with(every - 1).fits then every = every - 1 end
        local c = with(every)
        if c.fits then
          out.slow, out.slowEvery, out.slowWas, out.slowLasts, out.slowSustain = row.name, every, row.interval, c.lasts, c.sustain
        end
      end
      break
    end
  end
  if not out.drop and not out.slow then return nil end
  return out
end

function O.Plan() return (me and me.plan) or {} end
function O.Rows()
  local book = O.Book()
  local rows = {}
  for _, e in ipairs(O.Plan()) do rows[#rows + 1] = O.Resolve(e, book) end
  return rows, book
end

function O.Context(snap)
  snap = snap or O.Snapshot() or {}
  return { max = snap.max, cur = snap.cur, base = snap.base, casting = snap.casting, fight = me and me.fight or O.DEFAULT_FIGHT }
end

-- Plan editing ----------------------------------------------------------------------------------------------------------------------
-- "Arcane Shot", "[Arcane Shot]", a spell link, or a spell id -> the name to look up
function O.ParseSpell(s)
  s = str(s)
  if not s then return nil end
  local id = s:match("|Hspell:(%d+)")
  if id then return spellName(tonumber(id)) or s:match("%[(.-)%]") end
  local br = s:match("^%[(.-)%]$")
  if br then return trim(br) end
  if s:match("^%d+$") then return spellName(tonumber(s)) end
  return trim(s)
end

function O.Add(text)
  if inCombat() then return false, "after combat." end
  text = str(text)
  if not text then return false, "name a spell: /oom add Arcane Shot" end
  local every
  local spell, tail = text:match("^(.-)%s+every%s+(%S+)%s*$")
  if spell then
    every = O.ParseTime(tail)
    if not every or every < O.MIN_EVERY or every > O.MAX_EVERY then return false, "every: give seconds from 1 to 3600, or m:ss." end
    text = spell
  end
  local name = O.ParseSpell(text)
  if not name then return false, "name a spell: /oom add Arcane Shot" end
  local book = O.Book()
  if not book then return false, "your spellbook could not be read. Try again in a moment." end
  local id, proper = O.FindSpell(name, book)
  if not id then return false, O.Plain(name) .. " is not in your spellbook." end
  local plan = me.plan
  for _, e in ipairs(plan) do
    if e.name:lower() == proper:lower() then
      e.every = every
      changed("plan")
      return true, O.Plain(proper) .. " is already in the plan; " .. (every and ("now every " .. every .. " s.") or "now on cooldown.")
    end
  end
  if #plan >= O.MAX_PLAN then return false, "the plan holds " .. O.MAX_PLAN .. " spells. Remove one first." end
  plan[#plan + 1] = { name = O.Cut(proper, 60), every = every }
  changed("plan")
  return true, "added " .. O.Plain(proper) .. (every and (", every " .. every .. " s.") or ", on cooldown.")
end

local function findIndex(arg)
  local plan = O.Plan()
  local n = tonumber(arg or "")
  if n and plan[n] then return n end
  local name = O.ParseSpell(arg)
  if not name then return nil end
  for i, e in ipairs(plan) do if e.name:lower() == name:lower() then return i end end
  return nil
end
O.FindIndex = findIndex

function O.Remove(arg)
  local i = findIndex(arg)
  if not i then return false, "no such plan line. /oom lists them with numbers." end
  local e = table.remove(me.plan, i)
  changed("plan")
  return true, "removed " .. O.Plain(e.name) .. "."
end

function O.Move(arg, delta)
  local i = findIndex(arg)
  if not i then return false, "no such plan line. /oom lists them with numbers." end
  local j = i + delta
  if j < 1 or j > #me.plan then return false, O.Plain(me.plan[i].name) .. " is already " .. (delta < 0 and "first." or "last.") end
  me.plan[i], me.plan[j] = me.plan[j], me.plan[i]
  changed("plan")
  return true, O.Plain(me.plan[j].name) .. " is now line " .. j .. "."
end

function O.SetEvery(arg, value)
  local i = findIndex(arg)
  if not i then return false, "no such plan line. /oom lists them with numbers." end
  local e = me.plan[i]
  local v = trim(value or ""):lower()
  if v == "cd" or v == "cooldown" or v == "" then
    e.every = nil
    changed("plan")
    return true, O.Plain(e.name) .. ": on cooldown."
  end
  local sec = O.ParseTime(v)
  if not sec or sec < O.MIN_EVERY or sec > O.MAX_EVERY then return false, "every: give seconds from 1 to 3600, m:ss, or cd." end
  e.every = sec
  changed("plan")
  return true, O.Plain(e.name) .. ": every " .. sec .. " s."
end

function O.SetFight(value)
  local sec = O.ParseTime(value)
  if not sec or sec < O.MIN_LEN or sec > O.MAX_LEN then return false, "fight length: 10 s to 30 min, as seconds or m:ss." end
  me.fight = sec
  changed("plan")
  return true, "fight length " .. O.Clock(sec) .. "."
end

function O.Preset()
  if inCombat() then return false, "after combat." end
  local cls = O.Class()
  if cls == nil then return false, "your class could not be read." end
  local list = O.PRESETS[cls]
  if not list then return false, "no starting plan for your class. Add your spells with /oom add <spell>." end
  local book = O.Book()
  if not book then return false, "your spellbook could not be read. Try again in a moment." end
  local plan, skipped = {}, {}
  for _, p in ipairs(list) do
    local id, proper = O.FindSpell(p.name, book)
    if id then plan[#plan + 1] = { name = proper, every = p.every } else skipped[#skipped + 1] = p.name end
  end
  if #plan == 0 then return false, "you know none of the starting spells yet (" .. table.concat(skipped, ", ") .. ")." end
  me.plan = plan
  changed("plan")
  local s = "starting plan set: " .. plural(#plan, "spell") .. "."
  if #skipped > 0 then s = s .. " Not known yet: " .. table.concat(skipped, ", ") .. "." end
  return true, s
end

-- Druid round trips ----------------------------------------------------------------------------------------------------------------
-- { {text, cost|nil, parts = {names}, missing = name|nil, fromFull, fromNow} }
function O.Trips(snap, book)
  book = book or O.Book()
  local out = {}
  if not book then return nil end
  snap = snap or {}
  for _, trip in ipairs(O.TRIPS) do
    local t = { key = trip.key, text = trip.text, parts = {}, cost = 0 }
    for _, step in ipairs(trip.steps) do
      local id, name
      for _, alt in ipairs(step) do
        id, name = O.FindSpell(alt, book)
        if id then break end
      end
      if not id then t.missing = step[1]; break end
      local c = O.Cost(id)
      t.parts[#t.parts + 1] = name
      if c == nil then t.cost = nil end
      if t.cost then t.cost = t.cost + c end
    end
    if not t.missing then
      local max, cur = num(snap.max), num(snap.cur)
      if t.cost and t.cost > 0 then
        if max then t.fromFull = math.floor(max / t.cost) end
        if cur then t.fromNow = math.floor(cur / t.cost) end
      end
      out[#out + 1] = t
    end
  end
  return out
end

-- Fight log ---------------------------------------------------------------------------------------------------------------------------
-- The mana at the start of a fight: read now, or the out-of-combat reading from just before.
function O.StartMana()
  local v = O.Mana()
  if v then return v end
  if session.lastMana and session.lastManaAt and clockNow() - session.lastManaAt <= O.CACHE_AGE then return session.lastMana end
  return nil
end

function O.FightStart()
  if O.Paused() then session.fight = nil; return end
  local max = O.ManaMax()
  if max ~= nil and max <= 0 then session.fight = nil; return end   -- no mana pool (form or class): nothing to log
  session.fight = { start = clockNow(), mana = O.StartMana(), max = max, boss = session.encounter, died = false }
end

-- Ends the fight; returns the record, "short", "died", "unread" or nil.
function O.FightEnd()
  local f = session.fight
  session.fight = nil
  if not f or not me then return nil end
  local dur = clockNow() - (f.start or 0)
  if dur < O.MIN_FIGHT then return "short" end
  -- PLAYER_DEAD may come after the combat end; a dead player reads 0 mana, which is not "ran dry"
  if f.died or call(rawget(_G, "UnitIsDeadOrGhost"), "player") == true then return "died" end
  -- a loading screen inside the fight: its length is not fight time, so the rate would be wrong
  if f.zoned then return "zoned" end
  local e, m = O.Mana(), O.ManaMax()
  if f.mana == nil or e == nil or m == nil or m <= 0 then
    me.unread = (me.unread or 0) + 1
    return "unread"
  end
  local rec = { d = math.floor(dur * 10 + 0.5) / 10, s = f.mana, e = e, m = m, t = now() }
  if f.boss then rec.b = O.Cut(f.boss, 40) end
  if e <= m * O.DRY then rec.dry = true end
  local list = me.fights
  list[#list + 1] = rec
  while #list > O.MAX_FIGHTS do table.remove(list, 1) end
  changed("fights")
  return rec
end

local function median(list)
  local n = #list
  if n == 0 then return nil end
  table.sort(list)
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end
O.Median = median

-- Stats over logged fights (bossOnly: only boss encounters). n < 3 -> enough = false.
function O.FightStats(bossOnly, list)
  list = list or (me and me.fights) or {}
  local rates, dry, n, maxes = {}, 0, 0, {}
  for _, f in ipairs(list) do
    if (not bossOnly or f.b) and num(f.d) and f.d > 0 then
      n = n + 1
      if f.dry then dry = dry + 1
      else rates[#rates + 1] = (f.s - f.e) / f.d end
      maxes[#maxes + 1] = f.m
    end
  end
  local st = { n = n, dry = dry, rated = #rates }
  st.enough = #rates >= 3
  if st.enough then
    st.median = median(rates)
    st.max = median(maxes)
    if st.median > 0 and st.max and st.max > 0 then st.lasts = st.max / st.median end
  end
  return st
end

-- The one after-fight note (opt-out with /oom auto off). Returns true when it spoke.
function O.AfterFightNote(rec)
  if type(rec) ~= "table" or not rec.dry then return false end
  if not db.opts.auto or O.Paused() or quiet() or inCombat() then return false end
  local t = now()
  if me.lastNote and t - me.lastNote < O.NOTE_GAP and t >= me.lastNote then return false end
  me.lastNote = t
  say("you ended that " .. O.Clock(rec.d) .. " fight with " .. O.Pct(rec.e, rec.m) .. " mana. /oom shows how long your mana lasts and what to drop.")
  return true
end

-- Learned cooldowns: one read shortly after your own cast of a plan spell, kept only when readable and longer than a GCD.
function O.OnCast(spellID)
  if not me or O.Paused() then return end
  local inPlan = false
  local name = spellName(spellID)
  if not name then return end
  for _, e in ipairs(O.Plan()) do if e.name:lower() == name:lower() then inPlan = true end end
  if not inPlan then return end
  session.cdToken = session.cdToken + 1
  local token = session.cdToken
  after(0.3, function()
    if token ~= session.cdToken or not me then return end
    O.ReadCooldown(spellID)
  end)
end

function O.ReadCooldown(spellID)
  local dur
  local f = api("C_Spell", "GetSpellCooldown")
  if f then
    local info = call(f, spellID)
    if type(info) == "table" then dur = num(info.duration) end
  else
    local _, d = call(rawget(_G, "GetSpellCooldown"), spellID)
    dur = num(d)
  end
  if not dur then return false end
  local _, gcd = O.BaseCooldown(spellID)
  if dur <= (gcd or O.GCD) + 0.05 or dur > 600 then return false end
  local count = 0
  for _ in pairs(me.cd) do count = count + 1 end
  if me.cd[spellID] == nil and count >= O.MAX_CD then return false end
  me.cd[spellID] = math.floor(dur * 10 + 0.5) / 10
  return true
end

-- Texts ------------------------------------------------------------------------------------------------------------------------------
local function lastsText(r)
  if r.sustain then return O.GOOD .. "your regen keeps up|r" end
  return O.ClockDown(r.lasts) or "?"
end

function O.StatusLine()
  if O.Paused() then return "paused on this character" end
  local snap = O.Snapshot() or {}
  if num(snap.max) == 0 then return "this character has no mana" end
  local plan = O.Plan()
  if #plan == 0 then return "no plan yet. /oom preset or /oom add <spell>" end
  if inCombat() then return "after combat" end
  local rows = O.Rows()
  local r = O.Compute(rows, O.Context(snap))
  if r.noMana then return "mana could not be read" end
  if r.none then return "none of your plan's spells could be calculated (see /oom)" end
  local s = "full mana lasts " .. (r.sustain and "the whole fight (regen keeps up)" or (O.ClockDown(r.lasts) or "?"))
  s = s .. " for a " .. O.Clock(r.fight) .. " fight: " .. (r.fits and "fits" or "does not fit")
  if #r.unknown > 0 or #r.missing > 0 or r.regen == nil then s = s .. " (incomplete, see /oom)" end
  return s
end

function O.PlanText()
  local L = {}
  local function add(s) L[#L + 1] = s or "" end
  if O.Paused() then return "Paused on this character. /oom on to resume." end
  local snap = O.Snapshot() or {}
  local plan = O.Plan()
  if num(snap.max) == 0 then return "This character has no mana pool." end
  add("Mana " .. (num(snap.cur) and math.floor(snap.cur) or "?") .. " / " .. (num(snap.max) and math.floor(snap.max) or "?")
    .. ".  Regen: " .. (snap.casting and (O.Rate(snap.casting) .. "/s while casting") or "while casting unknown")
    .. ", " .. (snap.base and (O.Rate(snap.base) .. "/s outside the five-second rule") or "outside the five-second rule unknown") .. ".")
  add("Fight length: " .. O.Clock(me.fight) .. "  (/oom fight m:ss)")
  add("")
  if #plan == 0 then
    add("No plan yet. " .. (O.PRESETS[O.Class() or ""] and "/oom preset gives a starting plan for your class, or " or "")
      .. "/oom add <spell> adds a mana spell (with \"every 20\" for seconds between casts).")
    return table.concat(L, "\n")
  end
  local rows = O.Rows()
  add("Your plan (top = most important):")
  for i, row in ipairs(rows) do
    local s = i .. ". " .. O.Plain(row.name)
    if not row.known then s = s .. O.BAD .. "  not in your spellbook|r"
    else
      s = s .. "  " .. (row.cost == nil and (O.WARN .. "cost unknown|r") or (math.floor(row.cost) .. " mana"))
      if row.mode == "every" then s = s .. ", every " .. O.Rate(row.interval) .. " s"
      elseif row.mode == "cd" then s = s .. ", on cooldown (" .. O.Rate(row.interval) .. " s" .. (row.cdFrom == "base" and ", base" or "") .. ")"
      elseif row.mode == "spam" then s = s .. ", back to back (" .. O.Rate(row.interval) .. " s)"
      else s = s .. ", " .. O.WARN .. "cooldown unknown|r" end
    end
    add(s)
  end
  add("")
  local ctx = O.Context(snap)
  local r = O.Compute(rows, ctx)
  if r.noMana then add("Your mana could not be read. Try again out of combat."); return table.concat(L, "\n") end
  if r.scale < 1 then add(O.WARN .. "More casts than the global cooldown allows: all rates scaled to " .. math.floor(r.scale * 100) .. "%.|r") end
  add("Spend " .. O.Rate(r.spend) .. "/s, regen " .. (r.regen and (O.Rate(r.regen) .. "/s") or "unknown") .. ", net " .. O.Rate(r.net) .. "/s.")
  local partial = #r.unknown > 0   -- spells left out: a "lasts" verdict may be too kind
  if r.none then
    add(O.WARN .. "None of your plan's spells could be calculated, so there is no verdict yet.|r")
  elseif r.sustain then
    if partial then add(O.WARN .. "Regen keeps up with the spells that could be read; the ones left out are not counted.|r")
    else add(O.GOOD .. "Your regen keeps up: this plan does not run you dry.|r") end
  else
    add("Full mana lasts " .. lastsText(r) .. (r.lastsNow and (", your mana now " .. O.ClockDown(r.lastsNow)) or "") .. ".")
    if r.fits and partial then add(O.WARN .. "It would last your " .. O.Clock(r.fight) .. " fight, but the spells left out are not counted.|r")
    elseif r.fits then add(O.GOOD .. "It lasts your " .. O.Clock(r.fight) .. " fight.|r")
    elseif r.regen == nil then add(O.WARN .. "Without regen it does not last your " .. O.Clock(r.fight) .. " fight; your regen could not be read.|r")
    else add(O.BAD .. "It does not last your " .. O.Clock(r.fight) .. " fight.|r") end
  end
  if #r.missing > 0 then add(O.WARN .. "Left out (not in your spellbook): " .. O.Plain(table.concat(r.missing, ", ")) .. ".|r") end
  if #r.unknown > 0 then add(O.WARN .. "Left out (cost or cooldown could not be read): " .. O.Plain(table.concat(r.unknown, ", ")) .. ". The times above are too long.|r") end
  if r.regen == nil then add(O.WARN .. "Regen could not be read, so it is not counted. The times above are too short.|r") end
  if not r.fits and not r.none then
    local sug = O.Suggest(rows, ctx)
    if sug then
      add("")
      add("To make it last:")
      if sug.drop then
        add("- drop " .. O.Plain(table.concat(sug.drop, " and ")) .. ": " .. (sug.dropSustain and "regen then keeps up" or ("lasts " .. O.ClockDown(sug.dropLasts))) .. ".")
      end
      if sug.slow then
        add("- or use " .. O.Plain(sug.slow) .. " every " .. sug.slowEvery .. " s instead of every " .. O.Rate(sug.slowWas) .. " s: "
          .. (sug.slowSustain and "regen then keeps up" or ("lasts " .. O.ClockDown(sug.slowLasts))) .. ".")
      end
    else
      add("")
      add("Neither dropping lower spells nor using the last one less often makes it last; your top spell alone is too expensive for this fight length.")
    end
  end
  add("")
  add(O.GREY .. "Not counted: potions, Innervate, procs and talents that give mana back, and mana spells outside the plan. Costs, cast times and regen are what your client reports now.|r")
  local st = O.FightStats(false)
  if st.enough then
    add(O.GREY .. "Your logged fights: median net " .. O.Rate(st.median) .. "/s (this plan: " .. O.Rate(r.net) .. "/s). /oom fights|r")
  end
  return table.concat(L, "\n")
end

function O.FightsText()
  if O.Paused() then return "Paused on this character. /oom on to resume." end
  local L = {}
  local function add(s) L[#L + 1] = s or "" end
  local list = me.fights
  add("Your mana when each fight started and ended (fights of " .. O.MIN_FIGHT .. " s or more; deaths are left out).")
  add("")
  for _, label in ipairs({ { false, "All fights" }, { true, "Boss fights" } }) do
    local st = O.FightStats(label[1])
    local s = label[2] .. ": " .. plural(st.n, "fight")
    if st.dry > 0 then s = s .. ", " .. st.dry .. " ended at " .. math.floor(O.DRY * 100) .. "% mana or less" end
    if st.enough then
      if st.median > 0 then
        s = s .. ". Median net " .. O.Rate(st.median) .. " mana/s" .. (st.lasts and (": full mana lasts about " .. O.Clock(st.lasts)) or "") .. "."
      else
        s = s .. ". Median: you kept or gained mana."
      end
    elseif st.n > 0 then
      s = s .. ". Not enough data yet (3 fights that did not run dry are needed)."
    else
      s = s .. "."
    end
    add(s)
  end
  if (me.unread or 0) > 0 then add(O.GREY .. plural(me.unread, "fight") .. " could not be read (mana unknown at the start or end) and " .. (me.unread == 1 and "is" or "are") .. " not counted.|r") end
  add("")
  if #list == 0 then add("No fights logged yet.") return table.concat(L, "\n") end
  add("Last fights (newest first):")
  for i = #list, math.max(1, #list - 14), -1 do
    local f = list[i]
    local rate = f.dry and "ran dry" or (O.Rate((f.s - f.e) / f.d) .. "/s")
    add(O.Clock(f.d) .. "  " .. O.Pct(f.s, f.m) .. " -> " .. O.Pct(f.e, f.m) .. "  " .. rate .. (f.b and ("  " .. O.Plain(f.b)) or ""))
  end
  add("")
  add(O.GREY .. "Net means potions, Innervate and regen are already in it. A fight that ran dry only shows that mana ran out, not how fast.|r")
  return table.concat(L, "\n")
end

function O.FormsText()
  if O.Paused() then return "Paused on this character. /oom on to resume." end
  if O.Class() ~= "DRUID" then return "Round trips are for druids. Your plan is on the Plan tab." end
  local L = {}
  local function add(s) L[#L + 1] = s or "" end
  local snap = O.Snapshot() or {}
  local book = O.Book()
  if not book then return "Your spellbook could not be read. Try again in a moment." end
  add("Mana " .. (num(snap.cur) and math.floor(snap.cur) or "?") .. " / " .. (num(snap.max) and math.floor(snap.max) or "?") .. ".")
  add("")
  add("Costs (your talents and gear included, as the client reports them):")
  local parts = {}
  for _, n in ipairs(O.FORM_SPELLS) do
    local id, name = O.FindSpell(n, book)
    if id then
      local c = O.Cost(id)
      parts[#parts + 1] = O.Plain(name) .. " " .. (c == nil and "?" or math.floor(c))
    end
  end
  add(#parts > 0 and table.concat(parts, ",  ") or "none of the forms are known yet.")
  add("")
  add("Round trips you can afford (from full / from now):")
  local trips = O.Trips(snap, book) or {}
  local shown = 0
  for _, t in ipairs(trips) do
    shown = shown + 1
    if t.cost == nil then add("- " .. t.text .. ": cost unknown")
    elseif t.cost == 0 then add("- " .. t.text .. ": costs no mana")
    else
      add("- " .. t.text .. " (" .. math.floor(t.cost) .. "): " .. (t.fromFull or "?") .. " / " .. (t.fromNow or "?"))
    end
  end
  if shown == 0 then add("none yet: you need Cat Form and one more of these spells.") end
  add("")
  add(O.GREY .. "One forum post says a shift cost more than the tooltip showed. The Fights tab measures what you really spent.|r")
  return table.concat(L, "\n")
end

-- Tooltip line for a spell: "Oomwise: 38 casts from full mana". nil when it does not apply.
function O.SpellTipLine(spellID)
  if not me or not db.opts.tips or O.Paused() or inCombat() then return nil end
  spellID = num(spellID)
  if not spellID then return nil end
  local c = O.Cost(spellID)
  local max = O.ManaMax()
  if not c or c <= 0 or not max or max <= 0 then return nil end
  local n = math.floor(max / c)
  return "Oomwise: " .. plural(n, "cast") .. " from full mana"
end

-- Saved variables ------------------------------------------------------------------------------------------------------------------
local DEFAULT_OPTS = { tips = true, auto = true }
local function sanitizePlan(plan)
  local out = {}
  if type(plan) ~= "table" then return out end
  for _, e in ipairs(plan) do
    if #out >= O.MAX_PLAN then break end
    if type(e) == "table" and str(e.name) then
      local every = num(e.every)
      if every and (every < O.MIN_EVERY or every > O.MAX_EVERY) then every = nil end
      out[#out + 1] = { name = O.Cut(e.name, 60), every = every }
    end
  end
  return out
end
local function sanitizeFights(list)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, f in ipairs(list) do
    if type(f) == "table" then
      local d, s, e, m = num(f.d), num(f.s), num(f.e), num(f.m)
      if d and s and e and m and d > 0 and d < 86400 and m > 0 and s >= 0 and e >= 0 then
        out[#out + 1] = { d = d, s = s, e = e, m = m, t = num(f.t), b = str(f.b) and O.Cut(f.b, 40) or nil, dry = f.dry == true or nil }
      end
    end
  end
  while #out > O.MAX_FIGHTS do table.remove(out, 1) end
  return out
end

function O.Init()
  if type(OomwiseDB) ~= "table" then OomwiseDB = {} end
  if type(OomwiseCharDB) ~= "table" then OomwiseCharDB = {} end
  db, me = OomwiseDB, OomwiseCharDB
  if type(db.opts) ~= "table" then db.opts = {} end
  for k, v in pairs(DEFAULT_OPTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  me.paused = me.paused == true
  me.plan = sanitizePlan(me.plan)
  local fight = num(me.fight)
  if not fight or fight < O.MIN_LEN or fight > O.MAX_LEN then fight = O.DEFAULT_FIGHT end
  me.fight = math.floor(fight)
  me.fights = sanitizeFights(me.fights)
  local cd, n = {}, 0
  if type(me.cd) == "table" then
    for k, v in pairs(me.cd) do
      if num(k) and num(v) and v > 0 and v <= 600 and n < O.MAX_CD then cd[k] = v; n = n + 1 end
    end
  end
  me.cd = cd
  me.unread = (num(me.unread) and me.unread >= 0) and math.floor(me.unread) or 0
  me.lastNote = num(me.lastNote)
  O.db, O.me = db, me
end

function O.SetPaused(p)
  me.paused = p
  if p then session.fight = nil end
  say(p and "paused on this character. /oom on to resume." or "on.")
  changed("paused")
end

-- Slash ------------------------------------------------------------------------------------------------------------------------------
O.HELP = {
  "/oom - your mana plan: how long it lasts and what to drop   /oom status - one line",
  "/oom preset - starting plan for hunters and druids   /oom add <spell> [every <sec>]   /oom remove <n>",
  "/oom up <n> | down <n> - priority   /oom every <n> <sec|cd>   /oom fight <m:ss> - fight length",
  "/oom fights - your logged fights   /oom forms - druid round trips   /oom clear - empty the plan",
  "/oom tips on|off - spell tooltip line   /oom auto on|off - the note after a fight that ran dry",
  "/oom reset - clear the fight log   /oom off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

local function report(okk, msg) if msg then say(msg) end return okk end

function O.Slash(input)
  if not me then return end
  local raw = trim(str(input) or "")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then O.SetPaused(true); return end
  if cmd == "on" or cmd == "resume" then O.SetPaused(false); return end
  if cmd == "help" or cmd == "?" then for _, l in ipairs(O.HELP) do say(l) end return end
  if cmd == "tips" or cmd == "auto" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    return
  end
  if O.Paused() then say("paused on this character. /oom on to resume."); return end
  if cmd == "status" then say(O.StatusLine() .. ".")
  elseif cmd == "" or cmd == "show" or cmd == "plan" or cmd == "fights" or cmd == "forms" then
    if inCombat() then say("after combat."); return end
    local tab = (cmd == "fights" or cmd == "forms") and cmd or "plan"
    if O.Toggle then O.Toggle(tab) else say(O.StatusLine() .. ".") end
  elseif cmd == "add" then report(O.Add(arg))
  elseif cmd == "remove" or cmd == "rm" or cmd == "del" then report(O.Remove(arg))
  elseif cmd == "up" then report(O.Move(arg, -1))
  elseif cmd == "down" then report(O.Move(arg, 1))
  elseif cmd == "every" then
    local which, value = arg:match("^(.-)%s+(%S+)$")
    if not which then say("usage: /oom every <line number> <seconds|cd>"); return end
    report(O.SetEvery(which, value))
  elseif cmd == "fight" then report(O.SetFight(arg))
  elseif cmd == "preset" then report(O.Preset())
  elseif cmd == "clear" then
    if session.clearAsk and clockNow() - session.clearAsk <= 10 then
      session.clearAsk = nil
      me.plan = {}
      say("plan cleared.")
      changed("plan")
    else
      session.clearAsk = clockNow()
      say("this empties your plan. Type /oom clear again within 10 s to confirm.")
    end
  elseif cmd == "reset" then
    if session.resetAsk and clockNow() - session.resetAsk <= 10 then
      session.resetAsk = nil
      me.fights, me.unread = {}, 0
      say("fight log cleared.")
      changed("fights")
    else
      session.resetAsk = clockNow()
      say("this clears this character's fight log. Type /oom reset again within 10 s to confirm.")
    end
  else
    for _, l in ipairs(O.HELP) do say(l) end
  end
end

-- /oom is claimed only at login and only if no other addon uses it; /oomwise always.
function O.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= O.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "OOMWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function O.RegisterSlash(claim)
  SLASH_OOMWISE1 = "/oomwise"
  if claim and SLASH_OOMWISE2 == nil and not O.SlashTaken("/oom") then SLASH_OOMWISE2 = "/oom" end
  SlashCmdList.OOMWISE = O.Slash
end

-- Events -------------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
O.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "PLAYER_DEAD", "ENCOUNTER_START", "ENCOUNTER_END", "SPELLS_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP",
  "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "UPDATE_SHAPESHIFT_FORM" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end
-- the player's own casts and mana only
for _, e in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "UNIT_POWER_UPDATE", "UNIT_MAXPOWER" }) do
  if f.RegisterUnitEvent then pcall(f.RegisterUnitEvent, f, e, "player") else pcall(f.RegisterEvent, f, e) end
end

function O.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Oomwise" then return end
    O.Init()
    O.StartLoginQuiet()
    O.RegisterSlash(false)
    if O.InitUI then O.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = call(rawget(_G, "InCombatLockdown")) == true
    O.StartLoginQuiet()
    O.RegisterSlash(true)
  elseif event == "PLAYER_ENTERING_WORLD" then
    local login, reload = ...
    if bool(login) == true or bool(reload) == true then O.StartLoginQuiet() end
    session.encounter = nil
    if session.fight then session.fight.zoned = true end
  elseif event == "PLAYER_REGEN_DISABLED" then
    if O.HideForCombat then O.HideForCombat() end
    O.FightStart()
  elseif event == "PLAYER_REGEN_ENABLED" then
    local rec = O.FightEnd()
    O.Snapshot()
    if type(rec) == "table" then O.AfterFightNote(rec) end
    changed("data")
  elseif event == "PLAYER_DEAD" then
    if session.fight then session.fight.died = true end
  elseif event == "ENCOUNTER_START" then
    local _, name = ...
    session.encounter = str(name) or "a boss"
    if session.fight and not session.fight.boss then session.fight.boss = session.encounter end
  elseif event == "ENCOUNTER_END" then
    session.encounter = nil
  elseif event == "UNIT_POWER_UPDATE" then
    local unit, kind = ...
    if isSecret(unit) or unit ~= "player" or inCombat() then return end
    if kind ~= nil and (isSecret(kind) or kind ~= "MANA") then return end
    local v = O.Mana()
    if v then session.lastMana, session.lastManaAt = v, clockNow() end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if isSecret(unit) or unit ~= "player" then return end
    spellID = num(spellID)
    if spellID then O.OnCast(spellID) end
  elseif event == "UNIT_MAXPOWER" then
    local unit = ...
    if isSecret(unit) or unit ~= "player" or inCombat() then return end
    changed("data")
  else
    -- spells, talents, gear, level, form: what the window shows may have changed
    if not inCombat() then changed("data") end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(O.OnEvent, ...)
  if not ok and O.debug then say("error: " .. tostring(err)) end
end)
