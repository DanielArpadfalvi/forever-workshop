-- Ravenbook: the rogue's road to Exalted with Ravenholdt.
-- Reads your Ravenholdt standing, counts Syndicate Emblems and Heavy Junkboxes in bags and bank, and turns them into
-- a plan: how many turn-ins you hold, where they take you, how many more boxes Exalted needs and which boxes are
-- spare. It learns what each turn-in really gives you (racial bonuses included) and where a turn-in stops giving
-- reputation. Pick Pocket casts are logged per mob level and per mob, so you see where junkboxes actually drop and
-- how many Heavy Junkboxes an hour of picking brings. Never uses the combat log; nothing shows in combat.
Ravenbook = {}
local R = Ravenbook
R.VERSION = "0.1.1"

R.FACTION_ID = 349
R.FACTION_NAME = "Ravenholdt"
R.PICK_POCKET = 921
R.EMBLEM = 17124
R.HEAVY = 16885
R.QUEST_EMBLEM, R.QUEST_JUNK = 6701, 8249
R.BOXES_PER_TURNIN = 5
-- Junkboxes from Pick Pocket. Lockpicking needed is the usual classic value (shown as a hint only).
R.BOXES = {
  { id = 16882, key = "battered", name = "Battered Junkbox", lock = 1 },
  { id = 16883, key = "worn", name = "Worn Junkbox", lock = 70 },
  { id = 16884, key = "sturdy", name = "Sturdy Junkbox", lock = 175 },
  { id = 16885, key = "heavy", name = "Heavy Junkbox", lock = 250 },
}
R.BOX_BY_ID, R.BOX_BY_NAME = {}, {}
for _, b in ipairs(R.BOXES) do R.BOX_BY_ID[b.id] = b; R.BOX_BY_NAME[b.name] = b end

-- Standings with the absolute reputation values the client uses (Neutral starts at 0).
R.STANDING = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }
R.MIN = { -42000, -6000, -3000, 0, 3000, 9000, 21000, 42000 }
R.EXALTED = 42000
-- Starting guesses until the game shows the real numbers (Wowhead: 1 emblem 100 rep, 5 boxes 50 rep).
R.DEFAULT_GAIN = { emblem = 100, junk = 50 }
-- Where a turn-in stops giving reputation (standing index). Emblems: unconfirmed guess; boxes go to Exalted.
R.DEFAULT_CAP = { emblem = 7, junk = 8 }
R.PICK_WINDOW = 10     -- seconds from a Pick Pocket cast to its loot line
R.ACTIVE_GAP = 120     -- picks closer than this count as continuous picking time
R.FIRST_PICK = 20      -- picking time credited to a pick after a break
R.MAX_MOBS = 150

local defaults = { alert = true, sound = false, tip = true, cap = {}, chars = {}, bands = {}, mobs = {} }
local cdb                 -- RavenbookCharDB
local session = { start = nil, picks = 0, boxes = {}, active = 0, last = nil, rep = 0 }
local pending             -- last Pick Pocket cast waiting for its loot
local turnin              -- quest turn-in waiting for its reputation
local lastValue           -- last Ravenholdt value read
local queue = {}
R.session = session

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffb48cffRavenbook|r " .. msg) end
R.say = say

local function secret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
R.IsSecret = secret

local function num(v) if type(v) == "number" and not secret(v) then return v end end
local function str(v) if type(v) == "string" and not secret(v) and v ~= "" then return v end end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end
local function plural(n, one, many) return n .. " " .. (n == 1 and one or many) end
R.Plural = plural

function R.IsPaused() return cdb and cdb.paused == true or false end

-- Formatting ------------------------------------------------------------------------------------------
local function commas(n)
  local s = tostring(math.floor(n + 0.5))
  local neg = s:sub(1, 1) == "-"
  if neg then s = s:sub(2) end
  s = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return (neg and "-" or "") .. s
end
R.Commas = commas

function R.Hours(h)
  if not h then return "?" end
  if h < 1 then return math.max(1, math.floor(h * 60 + 0.5)) .. " min" end
  if h < 10 then return string.format("%.1f h", h) end
  return math.floor(h + 0.5) .. " h"
end

-- Reputation ------------------------------------------------------------------------------------------
function R.StandingOf(value)
  local idx = 1
  for i = 1, #R.MIN do if value >= R.MIN[i] then idx = i end end
  return idx
end

-- Ravenholdt reputation value, or nil when the client gives nothing readable. Second result: faction known.
function R.ReadRep()
  local okk, value = pcall(function()
    if C_Reputation and C_Reputation.GetFactionDataByID then
      local d = C_Reputation.GetFactionDataByID(R.FACTION_ID)
      if type(d) == "table" then return d.currentStanding end
    end
    if GetFactionInfoByID then
      local _, _, _, _, _, v = GetFactionInfoByID(R.FACTION_ID)
      if v ~= nil then return v end
    end
    local count = (C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetNumFactions()) or (GetNumFactions and GetNumFactions()) or 0
    if secret(count) then return nil end
    for i = 1, count do
      if C_Reputation and C_Reputation.GetFactionDataByIndex then
        local d = C_Reputation.GetFactionDataByIndex(i)
        if type(d) == "table" and (d.factionID == R.FACTION_ID or (str(d.name) and d.name == R.FACTION_NAME)) then return d.currentStanding end
      elseif GetFactionInfo then
        local name, _, _, _, _, v, _, _, _, _, _, _, _, id = GetFactionInfo(i)
        if id == R.FACTION_ID or (str(name) and name == R.FACTION_NAME) then return v end
      end
    end
    return nil
  end)
  if okk then return num(value) end
  return nil
end

-- What one turn-in gives is learned per character: racial bonuses (Diplomacy) differ between your characters.
local function gains() return (cdb and type(cdb.gain) == "table") and cdb.gain or {} end
function R.Gain(kind) return num(gains()[kind]) or R.DEFAULT_GAIN[kind] end
function R.GainLearned(kind) return num(gains()[kind]) ~= nil end
function R.CapIndex(kind) return (R.db and num(R.db.cap[kind])) or R.DEFAULT_CAP[kind] end
function R.CapLearned(kind) return R.db and num(R.db.cap[kind]) ~= nil end
function R.CapValue(kind)
  local i = R.CapIndex(kind)
  if i >= 8 then return R.EXALTED end
  return R.MIN[i]
end

-- The plan: emblems first (until they stop giving rep), then Heavy Junkboxes five at a time, up to Exalted.
-- o = { gainE, gainJ, capE, capJ } (cap values in absolute reputation). Pure; tested directly.
function R.Plan(value, emblems, heavy, o)
  o = o or {}
  local gainE, gainJ = o.gainE or R.Gain("emblem"), o.gainJ or R.Gain("junk")
  local capE, capJ = o.capE or R.CapValue("emblem"), o.capJ or R.CapValue("junk")
  local per = R.BOXES_PER_TURNIN
  local p = { start = value, emblems = emblems, heavy = heavy, useE = 0, useJ = 0 }
  local v = value
  if gainE > 0 and v < capE then
    local need = math.ceil((capE - v) / gainE)
    p.useE = math.min(emblems, need)
    v = v + p.useE * gainE
    p.emblemMore = math.max(0, need - emblems)
  else
    p.emblemMore = 0
  end
  local turns = math.floor(heavy / per)
  if gainJ > 0 and v < capJ then
    local need = math.ceil((capJ - v) / gainJ)
    p.useJ = math.min(turns, need)
    v = v + p.useJ * gainJ
  end
  v = math.min(v, R.EXALTED + 999)
  p.after = v
  p.standing, p.standingAfter = R.StandingOf(value), R.StandingOf(v)
  p.boxesUsed = p.useJ * per
  p.leftover = heavy - p.boxesUsed
  if v < R.EXALTED and gainJ > 0 and v < capJ then
    local turnsMore = math.ceil((math.min(capJ, R.EXALTED) - v) / gainJ)
    p.boxesMore = math.max(0, turnsMore * per - p.leftover)
  else
    p.boxesMore = 0
  end
  p.spare = (v >= capJ or v >= R.EXALTED) and p.leftover or 0
  p.exalted = v >= R.EXALTED
  p.repGain = v - value
  return p
end

-- Items -----------------------------------------------------------------------------------------------
local function itemCount(id, bank)
  local f = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not f then return 0 end
  local okk, n = pcall(f, id, bank and true or false)
  return okk and num(n) or 0
end

function R.Counts()
  local c = { emblems = itemCount(R.EMBLEM), heavy = itemCount(R.HEAVY), boxes = {} }
  c.emblemsBank = math.max(0, itemCount(R.EMBLEM, true) - c.emblems)
  c.heavyBank = math.max(0, itemCount(R.HEAVY, true) - c.heavy)
  for _, b in ipairs(R.BOXES) do c.boxes[b.key] = itemCount(b.id) end
  return c
end

local function charKey()
  local okk, name = pcall(UnitName, "player")
  local realm = GetRealmName and select(2, pcall(GetRealmName))
  name = okk and str(name) or "?"
  realm = str(realm) or ""
  return realm ~= "" and (name .. "-" .. realm) or name
end
R.CharKey = charKey

local function playerClass()
  if not UnitClass then return nil end
  local okk, _, class = pcall(UnitClass, "player")
  return okk and str(class) or nil
end

-- Remember this character's standing and stock for the alt overview (own characters only).
function R.Snapshot()
  if not R.db then return end
  local value = R.ReadRep()
  local c = R.Counts()
  local key = charKey()
  local e = R.db.chars[key] or {}
  e.class = playerClass() or e.class
  if value then e.value = value end
  e.emblems, e.heavy = c.emblems + c.emblemsBank, c.heavy + c.heavyBank
  e.t = time and time() or 0
  R.db.chars[key] = e
  return e
end

-- Pick Pocket log ---------------------------------------------------------------------------------------
function R.Band(level)
  if not level or level < 1 then return "??" end
  local lo = math.floor(level / 5) * 5
  return lo .. "-" .. (lo + 4)
end

local function targetInfo()
  local info = {}
  local okk, isPlayer = pcall(function() return UnitIsPlayer and UnitIsPlayer("target") end)
  if okk and isPlayer == true then return nil end
  local ok1, name = pcall(function() return UnitName and UnitName("target") end)
  local ok2, level = pcall(function() return UnitLevel and UnitLevel("target") end)
  local ok3, ctype = pcall(function() return UnitCreatureType and UnitCreatureType("target") end)
  info.name = ok1 and str(name) or nil
  info.level = ok2 and num(level) or nil
  info.ctype = ok3 and str(ctype) or nil
  return info
end

local function bucket(t, key)
  local b = t[key]
  if not b then b = { tries = 0, boxes = {}, money = 0 }; t[key] = b end
  return b
end

local function pruneMobs()
  local n, low, lowKey = 0, nil, nil
  for k, m in pairs(R.db.mobs) do
    n = n + 1
    if not low or m.tries < low then low, lowKey = m.tries, k end
  end
  if n > R.MAX_MOBS and lowKey then R.db.mobs[lowKey] = nil end
end

-- A Pick Pocket cast went off on the target.
function R.OnPick(now, info)
  if not R.db or R.IsPaused() then return end
  info = info or {}
  pending = { t = now, band = R.Band(info.level), mob = info.name, ctype = info.ctype }
  bucket(R.db.bands, pending.band).tries = bucket(R.db.bands, pending.band).tries + 1
  if pending.mob then
    local m = bucket(R.db.mobs, pending.mob)
    m.tries = m.tries + 1
    m.level = info.level or m.level
    m.ctype = info.ctype or m.ctype
    pruneMobs()
  end
  local gap = session.last and now - session.last
  local added = (gap and gap >= 0 and gap <= R.ACTIVE_GAP) and gap or R.FIRST_PICK
  session.active = session.active + added
  session.start = session.start or now
  session.last = now
  session.picks = session.picks + 1
  cdb.picks = (cdb.picks or 0) + 1
  cdb.active = (cdb.active or 0) + added
end

local function toPattern(fmt)
  return "^" .. fmt:gsub("([%(%)%.%-%+%[%]%^%$%*%?])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
end
-- "You receive loot: [Heavy Junkbox]." -> link, count (own loot only).
function R.ParseLoot(msg)
  if not str(msg) then return nil end
  local multi = LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d."
  local single = LOOT_ITEM_SELF or "You receive loot: %s."
  local link, n = msg:match(toPattern(multi))
  if link then return link, tonumber(n) end
  link = msg:match(toPattern(single))
  if link then return link, 1 end
  return nil
end

function R.BoxOf(link)
  if not link then return nil end
  local id = tonumber(link:match("item:(%d+)") or "")
  if id and R.BOX_BY_ID[id] then return R.BOX_BY_ID[id] end
  local name = link:match("%[(.-)%]")
  return name and R.BOX_BY_NAME[name] or nil
end

local function queueMsg(m)
  queue[#queue + 1] = m
  R.Flush()
end

function R.Flush()
  if #queue == 0 or inCombat() then return 0 end
  local n = #queue
  for _, m in ipairs(queue) do say(m) end
  queue = {}
  if R.db and R.db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.IG_BACKPACK_COIN_SELECT) or 864, "Master") end
  return n
end

-- Short line after a Heavy Junkbox: turn-ins held and what is left to Exalted.
function R.HeavyLine()
  local value = R.ReadRep() or lastValue or 0
  local c = R.Counts()
  local p = R.Plan(value, c.emblems + c.emblemsBank, c.heavy + c.heavyBank)
  local turns = math.floor((c.heavy + c.heavyBank) / R.BOXES_PER_TURNIN)
  local s = string.format("Heavy Junkbox: %d held = %d turn-in%s", c.heavy + c.heavyBank, turns, turns == 1 and "" or "s")
  if p.exalted then
    s = s .. string.format(", enough for Exalted (%d spare).", p.spare)
  else
    s = s .. string.format("; %s more to Exalted.", commas(p.boxesMore))
  end
  return s
end

function R.OnLoot(msg, now)
  if not R.db or R.IsPaused() then return end
  local link, n = R.ParseLoot(msg)
  local box = R.BoxOf(link)
  if not box then return end
  local fromPick = pending and now - pending.t <= R.PICK_WINDOW
  if fromPick then
    local b = bucket(R.db.bands, pending.band)
    b.boxes[box.key] = (b.boxes[box.key] or 0) + n
    if pending.mob and R.db.mobs[pending.mob] then
      local m = R.db.mobs[pending.mob]
      m.boxes[box.key] = (m.boxes[box.key] or 0) + n
    end
  end
  session.boxes[box.key] = (session.boxes[box.key] or 0) + n
  cdb.boxes = cdb.boxes or {}
  cdb.boxes[box.key] = (cdb.boxes[box.key] or 0) + n
  if box.key == "heavy" and R.db.alert then queueMsg(R.HeavyLine()) end
end

-- Turn-ins: learn what they give ------------------------------------------------------------------------
-- The quest reward panel is open: remember standing and stock before the turn-in.
function R.BeforeTurnin()
  if not R.db or R.IsPaused() then return end
  local c = R.Counts()
  turnin = { value = R.ReadRep(), emblems = c.emblems, heavy = c.heavy, t = GetTime and num(GetTime()) or 0 }
end

-- Which turn-in was it? Quest id first, then what left the bags.
function R.TurninKind(questID, before, after)
  if questID == R.QUEST_EMBLEM then return "emblem" end
  if questID == R.QUEST_JUNK then return "junk" end
  if before and after then
    if before.heavy - after.heavy >= R.BOXES_PER_TURNIN then return "junk" end
    if before.emblems - after.emblems >= 1 then return "emblem" end
  end
  return nil
end

function R.OnTurnedIn(questID)
  if not R.db or R.IsPaused() or not turnin then return end
  local c = R.Counts()
  local kind = R.TurninKind(num(questID), turnin, c)
  if not kind then turnin = nil; return end
  turnin.kind = kind
  turnin.units = kind == "emblem" and math.max(1, turnin.emblems - c.emblems) or 1
  if C_Timer and C_Timer.After then C_Timer.After(2, R.SettleTurnin) else R.SettleTurnin() end
end

-- A couple of seconds later: the reputation the turn-in gave, or none (that method has stopped).
function R.SettleTurnin()
  local t = turnin
  turnin = nil
  if not t or not t.kind or not t.value or not R.db then return end
  local now = R.ReadRep()
  if not now then return end
  local delta = now - t.value
  local label = t.kind == "emblem" and "Syndicate Emblem" or "Heavy Junkbox"
  cdb.turnins = cdb.turnins or {}
  cdb.turnins[t.kind] = (cdb.turnins[t.kind] or 0) + 1
  if delta > 0 then
    local per = math.floor(delta / (t.kind == "emblem" and t.units or 1) + 0.5)
    cdb.gain = type(cdb.gain) == "table" and cdb.gain or {}
    if per > 0 and per <= 5000 and per ~= num(cdb.gain[t.kind]) then cdb.gain[t.kind] = per end
    lastValue = now
  else
    local idx = R.StandingOf(now)
    if R.db.cap[t.kind] ~= idx then
      R.db.cap[t.kind] = idx
      queueMsg(string.format("that %s turn-in gave no reputation: it stops at %s for you.", label, R.STANDING[idx]))
    end
  end
end

-- Reputation changed outside a turn-in (Syndicate kills, other quests): counted for the session pace.
function R.OnFactionUpdate()
  if not R.db or R.IsPaused() then return end
  local v = R.ReadRep()
  if not v then return end
  -- a reward panel left open (or closed without turning in) stops blocking after a minute
  if turnin and not turnin.kind and (GetTime and num(GetTime()) or 0) - (turnin.t or 0) > 60 then turnin = nil end
  if lastValue and v > lastValue and not turnin then session.rep = session.rep + (v - lastValue) end
  if not turnin then lastValue = v end
end

-- Pace ----------------------------------------------------------------------------------------------------
-- Heavy Junkboxes per hour of picking: this session when it has enough picking, else all-time on this character.
function R.HeavyRate()
  local s = session
  if s.active >= 600 then return (s.boxes.heavy or 0) / (s.active / 3600), "session" end
  local all = cdb and num(cdb.active) or 0
  if all >= 1800 then return ((cdb.boxes and cdb.boxes.heavy) or 0) / (all / 3600), "all" end
  return nil
end

function R.Rate(b, key)
  if not b or b.tries == 0 then return 0 end
  return (b.boxes[key] or 0) / b.tries
end

local function bandStart(k) return tonumber(k:match("^(%d+)")) or -1 end

-- Report lines (chat and window) -------------------------------------------------------------------------
function R.PlanLines()
  local out = {}
  local value = R.ReadRep()
  local known = value ~= nil
  value = value or lastValue or 0
  local c = R.Counts()
  local emblems, heavy = c.emblems + c.emblemsBank, c.heavy + c.heavyBank
  local p = R.Plan(value, emblems, heavy)
  local idx = p.standing
  local nextMin = R.MIN[idx + 1]
  local head = string.format("Ravenholdt: |cffffd100%s|r", R.STANDING[idx])
  if nextMin then head = head .. string.format(" %s/%s", commas(value - R.MIN[idx]), commas(nextMin - R.MIN[idx])) end
  if not known then head = head .. " |cff999999(not in your reputation list yet, Neutral assumed)|r" end
  out[#out + 1] = head
  if idx < 8 then out[#out + 1] = string.format("To Exalted: %s reputation.", commas(R.EXALTED - value)) end
  out[#out + 1] = string.format("Held: %d Syndicate Emblem%s%s, %d Heavy Junkbox%s%s.",
    emblems, emblems == 1 and "" or "s", c.emblemsBank > 0 and (" (" .. c.emblemsBank .. " in bank)") or "",
    heavy, heavy == 1 and "" or "es", c.heavyBank > 0 and (" (" .. c.heavyBank .. " in bank)") or "")
  local gE = R.Gain("emblem") .. (R.GainLearned("emblem") and "" or "?")
  local gJ = R.Gain("junk") .. (R.GainLearned("junk") and "" or "?")
  out[#out + 1] = string.format("Turn-ins: 1 emblem = %s rep (until %s%s), 5 boxes = %s rep (until %s%s).",
    gE, R.STANDING[R.CapIndex("emblem")], R.CapLearned("emblem") and "" or "?", gJ,
    R.STANDING[R.CapIndex("junk")], R.CapLearned("junk") and "" or "?")
  if p.useE + p.useJ > 0 then
    out[#out + 1] = string.format("Turn in now: %d emblem%s + %d box turn-in%s = |cff80ff80+%s|r -> %s.",
      p.useE, p.useE == 1 and "" or "s", p.useJ, p.useJ == 1 and "" or "s", commas(p.repGain), R.STANDING[p.standingAfter])
  else
    out[#out + 1] = "Nothing to turn in yet."
  end
  if p.exalted then
    out[#out + 1] = string.format("|cff80ff80Enough for Exalted.|r Spare Heavy Junkboxes: %d (open or sell them).", p.spare)
  else
    if p.emblemMore > 0 then out[#out + 1] = string.format("Emblems still useful: %s more before they stop.", commas(p.emblemMore)) end
    out[#out + 1] = string.format("Heavy Junkboxes still needed for Exalted: |cffffd100%s|r.", commas(p.boxesMore))
    local rate, src = R.HeavyRate()
    if rate and rate > 0 then
      out[#out + 1] = string.format("At %.1f Heavy Junkboxes per hour of picking (%s): about %s.", rate,
        src == "session" and "this session" or "all time", R.Hours(p.boxesMore / rate))
    end
  end
  local other = {}
  for _, b in ipairs(R.BOXES) do
    if b.key ~= "heavy" and (c.boxes[b.key] or 0) > 0 then other[#other + 1] = c.boxes[b.key] .. " " .. b.name end
  end
  if #other > 0 then out[#out + 1] = "Other junkboxes in bags (no Ravenholdt value): " .. table.concat(other, ", ") .. "." end
  return out, p
end

function R.PickLines()
  local out = {}
  local s = session
  if s.picks > 0 then
    local parts = {}
    for _, b in ipairs(R.BOXES) do if (s.boxes[b.key] or 0) > 0 then parts[#parts + 1] = s.boxes[b.key] .. " " .. b.key end end
    out[#out + 1] = string.format("This session: %s in %s of picking; boxes: %s.", plural(s.picks, "pick", "picks"), R.Hours(s.active / 3600),
      #parts > 0 and table.concat(parts, ", ") or "none")
  else
    out[#out + 1] = "No Pick Pocket this session yet."
  end
  local keys = {}
  for k in pairs(R.db.bands) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return bandStart(a) < bandStart(b) end)
  if #keys > 0 then out[#out + 1] = "Junkbox per 100 picks, by mob level:" end
  for _, k in ipairs(keys) do
    local b = R.db.bands[k]
    local parts = {}
    for _, bx in ipairs(R.BOXES) do
      local r = R.Rate(b, bx.key)
      if r > 0 then parts[#parts + 1] = string.format("%s %.0f", bx.key, r * 100) end
    end
    out[#out + 1] = string.format("  level %s: %s, %s", k, plural(b.tries, "pick", "picks"), #parts > 0 and table.concat(parts, ", ") or "no boxes")
  end
  local best = R.BestMobs(5)
  if #best > 0 then
    out[#out + 1] = "Best mobs for Heavy Junkboxes (10+ picks):"
    for _, m in ipairs(best) do
      out[#out + 1] = string.format("  %s%s: %.0f per 100 picks (%d picks)", m.name, m.level and (" (" .. m.level .. ")") or "", m.rate * 100, m.tries)
    end
  end
  return out
end

function R.BestMobs(n)
  local list = {}
  for name, m in pairs(R.db.mobs) do
    if m.tries >= 10 then
      local r = R.Rate(m, "heavy")
      if r > 0 then list[#list + 1] = { name = name, rate = r, tries = m.tries, level = m.level } end
    end
  end
  table.sort(list, function(a, b) if a.rate ~= b.rate then return a.rate > b.rate end return a.name < b.name end)
  while #list > n do table.remove(list) end
  return list
end

function R.AltLines()
  local out = {}
  local keys = {}
  for k, e in pairs(R.db.chars) do
    if e.class == "ROGUE" or (e.emblems or 0) > 0 or (e.heavy or 0) > 0 then keys[#keys + 1] = k end
  end
  table.sort(keys)
  if #keys == 0 then return { "No characters recorded yet." } end
  for _, k in ipairs(keys) do
    local e = R.db.chars[k]
    local st = e.value and R.STANDING[R.StandingOf(e.value)] or "?"
    out[#out + 1] = string.format("%s: %s, %s, %s", k, st, plural(e.emblems or 0, "emblem", "emblems"),
      plural(e.heavy or 0, "Heavy Junkbox", "Heavy Junkboxes"))
  end
  return out
end

-- Tooltip ---------------------------------------------------------------------------------------------------
function R.TooltipLines(id)
  if not R.db or R.IsPaused() or not R.db.tip then return {} end
  local out = {}
  if id == R.HEAVY then
    local c = R.Counts()
    local held = c.heavy + c.heavyBank
    local _, p = R.PlanLines()
    local turns = math.floor(held / 5)
    out[#out + 1] = string.format("Ravenholdt: 5 = +%s%s rep. You hold %d (%s).", R.Gain("junk"), R.GainLearned("junk") and "" or "?", held,
      plural(turns, "turn-in", "turn-ins"))
    out[#out + 1] = p.exalted and string.format("Enough for Exalted; %d spare.", p.spare) or string.format("%s more needed for Exalted.", commas(p.boxesMore))
  elseif id == R.EMBLEM then
    local c = R.Counts()
    out[#out + 1] = string.format("Ravenholdt: 1 = +%s%s rep until %s%s. You hold %d.", R.Gain("emblem"), R.GainLearned("emblem") and "" or "?",
      R.STANDING[R.CapIndex("emblem")], R.CapLearned("emblem") and "" or "?", c.emblems + c.emblemsBank)
  elseif R.BOX_BY_ID[id] then
    out[#out + 1] = "Ravenholdt takes Heavy Junkboxes only. Lockpicking " .. R.BOX_BY_ID[id].lock .. "."
  end
  return out
end

local function onTooltip(tip, data)
  if not R.db or R.IsPaused() or not R.db.tip then return end
  local okk = pcall(function()
    local id = data and num(data.id)
    if not id and tip and tip.GetItem then
      local _, link = tip:GetItem()
      if str(link) then id = tonumber(link:match("item:(%d+)") or "") end
    end
    if not id then return end
    local lines = R.TooltipLines(id)
    for _, l in ipairs(lines) do tip:AddLine(l, 0.7, 0.55, 1) end
    if #lines > 0 and tip.Show then tip:Show() end
  end)
  return okk
end
R.OnTooltip = onTooltip

-- Slash -------------------------------------------------------------------------------------------------------
local function help()
  say("/raven  open the window  ·  /raven status  plan in chat  ·  /raven picks  junkbox drop rates  ·  /raven alts  your characters")
  say("/raven alert on|off  line after a Heavy Junkbox  ·  /raven sound on|off  ·  /raven tip on|off  tooltip lines")
  say("/raven gain emblem|box <rep>  ·  /raven cap emblem|box <standing>|auto  correct what one turn-in gives or where it stops")
  say("/raven reset picks  ·  /raven off|on  pause or resume on this character")
end

local function onOff(arg, cur) if arg == "on" then return true elseif arg == "off" then return false end return not cur end

local KIND = { emblem = "emblem", emblems = "emblem", box = "junk", boxes = "junk", junk = "junk", junkbox = "junk" }

function R.SetPaused(p)
  cdb.paused = p and true or nil
  queue, pending, turnin = {}, nil, nil
  if p and R.Hide then R.Hide() end
  say(p and "paused on this character; /raven on to resume." or "on: tracking and tooltip lines are back.")
end

function R.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if not R.db then return end
  if cmd == "help" or cmd == "?" then help()
  elseif cmd == "off" or cmd == "pause" then R.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then R.SetPaused(false)
  elseif cmd == "" then
    if R.Toggle then R.Toggle() else for _, l in ipairs(R.PlanLines()) do say(l) end end
  elseif cmd == "status" then
    if R.IsPaused() then say("paused - /raven on to resume") end
    R.Snapshot(); for _, l in ipairs(R.PlanLines()) do say(l) end
  elseif cmd == "picks" then for _, l in ipairs(R.PickLines()) do say(l) end
  elseif cmd == "alts" then R.Snapshot(); for _, l in ipairs(R.AltLines()) do say(l) end
  elseif cmd == "alert" then R.db.alert = onOff(arg, R.db.alert); say("Heavy Junkbox line " .. (R.db.alert and "on." or "off."))
  elseif cmd == "sound" then R.db.sound = onOff(arg, R.db.sound); say("Sound " .. (R.db.sound and "on." or "off."))
  elseif cmd == "tip" or cmd == "tooltip" then R.db.tip = onOff(arg, R.db.tip); say("Tooltip lines " .. (R.db.tip and "on." or "off."))
  elseif cmd == "gain" then
    local k, n = arg:match("^(%S+)%s+(%d+)$")
    if KIND[k] and tonumber(n) and tonumber(n) > 0 then
      cdb.gain = type(cdb.gain) == "table" and cdb.gain or {}
      cdb.gain[KIND[k]] = tonumber(n); say(string.format("%s turn-in: %d reputation.", KIND[k] == "emblem" and "Emblem" or "Junkbox", tonumber(n)))
    else say("Use /raven gain emblem 100  or  /raven gain box 50") end
  elseif cmd == "cap" then
    local k, s = arg:match("^(%S+)%s+(%S+)$")
    local idx
    for i, n in ipairs(R.STANDING) do if s and n:lower() == s then idx = i end end
    if KIND[k] and s == "auto" then R.db.cap[KIND[k]] = nil; say("Back to the default; the next turn-in will tell.")
    elseif KIND[k] and idx then R.db.cap[KIND[k]] = idx; say(string.format("%s turn-ins stop at %s.", KIND[k] == "emblem" and "Emblem" or "Junkbox", R.STANDING[idx]))
    else say("Use /raven cap emblem revered  or  /raven cap box exalted  or  /raven cap emblem auto") end
  elseif cmd == "reset" and arg == "picks" then
    R.db.bands, R.db.mobs = {}, {}
    session.picks, session.boxes, session.active, session.last, session.start = 0, {}, 0, nil, nil
    if cdb then cdb.picks, cdb.boxes, cdb.active = 0, {}, 0 end
    say("Pick Pocket log cleared.")
  else help() end
  if R.Refresh then R.Refresh() end
end

-- Events --------------------------------------------------------------------------------------------------------
local function count(v, hi) v = num(v); if v and v == v and v >= 0 then return math.min(v, hi) end end

local function cleanBucket(b)
  if type(b) ~= "table" then return nil end
  local out = { tries = math.floor(count(b.tries, 1e7) or 0), boxes = {}, money = count(b.money, 1e9) or 0,
    level = count(b.level, 100), ctype = str(b.ctype) }
  if type(b.boxes) == "table" then
    for _, bx in ipairs(R.BOXES) do out.boxes[bx.key] = count(b.boxes[bx.key], 1e7) end
  end
  return out
end

-- Saved data from disk: known keys, plain values, bounded sizes (always fresh tables).
function R.Sanitize()
  local db = type(RavenbookDB) == "table" and RavenbookDB or {}
  for k, v in pairs(defaults) do
    if type(db[k]) ~= type(v) then db[k] = type(v) == "table" and {} or v end
  end
  local cap = {}
  for _, kind in ipairs({ "emblem", "junk" }) do
    local i = num(db.cap[kind])
    if i and i >= 1 and i <= 8 and i == math.floor(i) then cap[kind] = i end
  end
  db.cap = cap
  local chars = {}
  for k, e in pairs(db.chars) do
    if type(k) == "string" and #k <= 80 and type(e) == "table" then
      local v = num(e.value)
      if v and not (v >= -42000 and v <= 42999) then v = nil end
      chars[k] = { class = str(e.class), value = v,
        emblems = count(e.emblems, 1e6) or 0, heavy = count(e.heavy, 1e6) or 0, t = num(e.t) or 0 }
    end
  end
  db.chars = chars
  local bands = {}
  for k, b in pairs(db.bands) do
    if type(k) == "string" and (k == "??" or k:match("^%d+%-%d+$")) then bands[k] = cleanBucket(b) end
  end
  db.bands = bands
  local mobs, n = {}, 0
  for k, m in pairs(db.mobs) do
    if type(k) == "string" and #k <= 80 and n < R.MAX_MOBS then mobs[k] = cleanBucket(m); n = n + 1 end
  end
  db.mobs = mobs
  db.gain = nil        -- 0.1.0 kept gains account-wide; they are per character now and relearned on the next turn-in
  RavenbookDB = db
  local c = type(RavenbookCharDB) == "table" and RavenbookCharDB or {}
  if c.paused ~= true then c.paused = nil end
  local g = {}
  if type(c.gain) == "table" then
    for _, kind in ipairs({ "emblem", "junk" }) do local v = count(c.gain[kind], 5000); if v and v > 0 then g[kind] = v end end
  end
  c.gain = g
  c.picks, c.active = count(c.picks, 1e7) or 0, count(c.active, 1e9) or 0
  local bx = {}
  if type(c.boxes) == "table" then for _, b in ipairs(R.BOXES) do bx[b.key] = count(c.boxes[b.key], 1e7) end end
  c.boxes = bx
  local ti = {}
  if type(c.turnins) == "table" then for _, kind in ipairs({ "emblem", "junk" }) do ti[kind] = count(c.turnins[kind], 1e6) end end
  c.turnins = ti
  RavenbookCharDB = c
end

-- Is a slash command free (not used by the game or another addon)?
function R.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "RAVENBOOK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function R.Init()
  R.Sanitize()
  R.db = RavenbookDB
  cdb = RavenbookCharDB
  lastValue = R.ReadRep()
  -- /ravenbook always; the short /raven only when nothing else uses it.
  SLASH_RAVENBOOK1 = "/ravenbook"
  if R.SlashFree("/raven") then SLASH_RAVENBOOK2 = "/raven" else SLASH_RAVENBOOK2 = nil end
  SlashCmdList.RAVENBOOK = R.Slash
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
      if tip == GameTooltip or tip == ItemRefTooltip then onTooltip(tip, data) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", onTooltip)
    if ItemRefTooltip and ItemRefTooltip.HookScript then ItemRefTooltip:HookScript("OnTooltipSetItem", onTooltip) end
  end
  if R.CreateUI then R.CreateUI() end
end

local function now() return GetTime and num(GetTime()) or 0 end

function R.OnEvent(_, e, a1, a2, a3)
  if e == "PLAYER_LOGIN" then R.Init(); return end
  if not R.db then return end
  if e == "PLAYER_ENTERING_WORLD" or e == "PLAYER_LOGOUT" then
    pcall(R.Snapshot)
  elseif R.IsPaused() then return
  elseif e == "UNIT_SPELLCAST_SUCCEEDED" then
    if str(a1) == "player" and num(a3) == R.PICK_POCKET then R.OnPick(now(), targetInfo()) else return end
  elseif e == "CHAT_MSG_LOOT" then
    if str(a1) then R.OnLoot(a1, now()) end
  elseif e == "QUEST_COMPLETE" then R.BeforeTurnin()
  elseif e == "QUEST_TURNED_IN" then R.OnTurnedIn(a1)
  elseif e == "UPDATE_FACTION" then R.OnFactionUpdate()
  elseif e == "BANKFRAME_CLOSED" then pcall(R.Snapshot)
  elseif e == "PLAYER_REGEN_ENABLED" then R.Flush()
  end
  if R.Refresh and e ~= "PLAYER_REGEN_ENABLED" then R.Refresh() end
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "UNIT_SPELLCAST_SUCCEEDED", "CHAT_MSG_LOOT",
  "QUEST_COMPLETE", "QUEST_TURNED_IN", "UPDATE_FACTION", "BANKFRAME_CLOSED", "PLAYER_REGEN_ENABLED" }) do
  R.frame:RegisterEvent(e)
end
R.frame:SetScript("OnEvent", R.OnEvent)
