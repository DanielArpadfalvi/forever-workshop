-- Prayerwise: Fortitude, Divine Spirit and Shadow Protection coverage for priests, split between the priests.
-- Out of combat it reads the group's buffs (from any priest), finds who is missing one, who has a weaker rank than
-- you could give, and whose buff runs out soon. Priests running Prayerwise split the groups between themselves
-- with no leader (everyone computes the same split from quiet addon messages), and each sees only their own
-- groups. It counts Holy and Sacred Candles against what your groups need for the evening, and says so at a vendor
-- that sells them. Nothing is cast for you, nothing happens in combat, nothing is posted without a command.
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local function plain(v) if v == nil or secret(v) then return nil end return v end

Prayerwise = {}
local P = Prayerwise
P.VERSION = "0.1.1"
P.PREFIX = "PRAYERWISE"
P.HOLY_CANDLE, P.SACRED_CANDLE = 17028, 17029
P.CANDLE_NAME = { [17028] = "Holy Candle", [17029] = "Sacred Candle" }

-- Spell id -> rank strength. The group version counts as the single rank it equals, so a Prayer of Fortitude (rank 1)
-- is as strong as Power Word: Fortitude rank 5. English names are only a fallback (strength unknown then).
P.FAMILIES = {
  { key = "fort", letter = "F", short = "Fort", label = "Fortitude", who = "all", minutes = 60,
    single = { [1243] = 1, [1244] = 2, [1245] = 3, [2791] = 4, [10937] = 5, [10938] = 6 },
    group = { [21562] = 5, [21564] = 6 },
    candle = { [21562] = 17028, [21564] = 17029 },
    names = { ["Power Word: Fortitude"] = true, ["Prayer of Fortitude"] = true },
    prayer = "Prayer of Fortitude" },
  { key = "spirit", letter = "S", short = "Spirit", label = "Divine Spirit", who = "mana", minutes = 60,
    single = { [14752] = 1, [14818] = 2, [14819] = 3, [27841] = 4 },
    group = { [27681] = 4 },
    candle = { [27681] = 17029 },
    names = { ["Divine Spirit"] = true, ["Prayer of Spirit"] = true },
    prayer = "Prayer of Spirit" },
  { key = "shadow", letter = "P", short = "Shadow", label = "Shadow Protection", who = "all", minutes = 20,
    single = { [976] = 1, [10957] = 2, [10958] = 3 },
    group = { [27683] = 3 },
    candle = { [27683] = 17029 },
    names = { ["Shadow Protection"] = true, ["Prayer of Shadow Protection"] = true },
    prayer = "Prayer of Shadow Protection" },
}
P.BY_KEY, P.BY_LETTER = {}, {}
for _, f in ipairs(P.FAMILIES) do
  P.BY_KEY[f.key] = f; P.BY_LETTER[f.letter] = f
  f.tier = {}
  for id, t in pairs(f.single) do f.tier[id] = t end
  for id, t in pairs(f.group) do f.tier[id] = t end
end
P.NO_MANA = { WARRIOR = true, ROGUE = true, DEATHKNIGHT = true }

local DEFAULTS = {
  track = { fort = true, spirit = true, shadow = false },
  soon = 300,       -- seconds: "runs out soon"
  prayAt = 3,       -- members missing in one group before the group Prayer is suggested
  hours = 3,        -- raid evening length for the candle budget
  warn = true,      -- one chat line at ready check / after a fight when your groups have gaps
  auto = true,      -- open the window at a ready check when your groups have gaps
  sound = false,
  scope = "mine",   -- window: "mine" (your groups) or "all"
}

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd8c8ffPrayerwise|r " .. msg) end
P.say = say

-- API wrappers (the Forever client moved several of these into C_ namespaces) ------------------------------------
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function now() return GetTime and GetTime() or 0 end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end
P.InCombat = inCombat

-- Unit state that may be hidden in instances: a hidden or failing answer gives the default.
local function flag(fn, u, default)
  if not fn then return default end
  local ok, v = pcall(fn, u)
  if not ok or secret(v) or v == nil then return default end
  return v and true or false
end
P.Flag = flag

function P.Known(id)
  local fns = { C_SpellBook and C_SpellBook.IsSpellKnown or false, IsSpellKnown or false, IsPlayerSpell or false }
  for _, fn in ipairs(fns) do
    if fn then
      local ok, v = pcall(fn, id)
      if ok and v == true then return true end
    end
  end
  return false
end

function P.ItemCount(id)
  local f = api(C_Item, "GetItemCount")
  if not f then return 0 end
  local ok, n = pcall(f, id)
  if not ok or secret(n) or type(n) ~= "number" then return 0 end
  return n
end

local function aura(unit, i)
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HELPFUL")
    if not ok then return false end
    if not a then return nil end
    return true, a.name, a.expirationTime, a.spellId, a.sourceUnit
  end
  if UnitBuff then
    local ok, name, _, _, _, _, expires, source, _, _, id = pcall(UnitBuff, unit, i)
    if not ok then return false end
    if name == nil then return nil end
    return true, name, expires, id, source
  end
  return nil
end

local function isPriest()
  local ok, _, class = pcall(UnitClass, "player")
  return ok and not secret(class) and class == "PRIEST"
end
P.IsPriest = isPriest

function P.Norm(name)
  name = plain(name)
  if type(name) ~= "string" or name == "" then return nil end
  if Ambiguate then
    local ok, n = pcall(Ambiguate, name, "none")
    if ok and type(n) == "string" and not secret(n) then return n end
  end
  return (name:gsub("%-.*$", ""))
end

function P.Me() return P.Norm(UnitName and UnitName("player")) or "?" end

-- Paused per character (/prayer off): nothing shows, nothing is sent.
function P.IsPaused() return PrayerwiseCharDB and PrayerwiseCharDB.paused == true end

-- What I can cast ---------------------------------------------------------------------------------------------------
-- best single/group tier known, the best group spell id and its candle.
function P.Caps(fam)
  local best, groupId, groupTier = 0, nil, 0
  for id, t in pairs(fam.tier) do
    if P.Known(id) then
      if t > best then best = t end
      if fam.group[id] and t > groupTier then groupId, groupTier = id, t end
    end
  end
  return { tier = best, group = groupId, candle = groupId and fam.candle[groupId] or nil }
end

function P.RefreshCaps()
  P.caps = {}
  for _, fam in ipairs(P.FAMILIES) do P.caps[fam.key] = P.Caps(fam) end
  return P.caps
end

local function myCaps() return P.caps or P.RefreshCaps() end

function P.CapString()
  local s = ""
  for _, fam in ipairs(P.FAMILIES) do if myCaps()[fam.key].tier > 0 then s = s .. fam.letter end end
  return s
end

-- Roster ------------------------------------------------------------------------------------------------------------
-- { {unit, name, group, class, online, dead} }; solo = just you in group 1.
function P.Roster()
  local out = {}
  local inRaid = IsInRaid and IsInRaid()
  if inRaid then
    local n = plain(GetNumGroupMembers and GetNumGroupMembers()) or 0
    for i = 1, n do
      local unit = "raid" .. i
      local name, sub, class, online, dead
      if GetRaidRosterInfo then
        local ok, rn, _, rsub, _, _, rclass, _, ronline, rdead = pcall(GetRaidRosterInfo, i)
        if ok then name, sub, class, online, dead = plain(rn), plain(rsub), plain(rclass), plain(ronline), plain(rdead) end
      end
      if not class then local _, c = UnitClass(unit); class = plain(c) end
      name = P.Norm(name) or P.Norm(UnitName(unit)) or unit
      out[#out + 1] = { unit = unit, name = name, group = tonumber(sub) or (math.floor((i - 1) / 5) + 1), class = class,
        online = online ~= false and flag(UnitIsConnected, unit, true), dead = dead == true or flag(UnitIsDeadOrGhost, unit, false) }
    end
  else
    local units = { "player" }
    for i = 1, 4 do if UnitExists("party" .. i) then units[#units + 1] = "party" .. i end end
    for _, unit in ipairs(units) do
      local _, c = UnitClass(unit)
      out[#out + 1] = { unit = unit, name = P.Norm(UnitName(unit)) or unit, group = 1, class = plain(c),
        online = flag(UnitIsConnected, unit, true), dead = flag(UnitIsDeadOrGhost, unit, false) }
    end
  end
  return out
end

-- Buff reading ------------------------------------------------------------------------------------------------------
-- One unit, one family: state ("ok", "soon", "weak", "missing", "unknown"), seconds left, tier found.
function P.ScanUnit(unit, fam, t, myTier)
  t = t or now()
  local hidden, found, foundTier, foundLeft = false, false, nil, nil
  for i = 1, 40 do
    local ok, name, expires, id = aura(unit, i)
    if ok == false then hidden = true; break end
    if not ok then break end
    if secret(name) then name = nil end
    if secret(id) then id = nil end
    if secret(expires) then expires = nil end
    local tier = id and fam.tier[id]
    if tier or (name and fam.names[name]) then
      local left = (type(expires) == "number" and expires > 0) and (expires - t) or math.huge
      -- several of the same family (two priests): keep the strongest, then the longest
      local rank = tier or 0
      if not found or rank > (foundTier or 0) or (rank == (foundTier or 0) and left > foundLeft) then
        found, foundTier, foundLeft = true, tier, left
      end
    elseif name == nil and id == nil then
      hidden = true
    end
  end
  if not found then return hidden and "unknown" or "missing" end
  if foundTier and myTier and myTier > foundTier then return "weak", foundLeft, foundTier end
  if foundLeft < (P.db and P.db.soon or DEFAULTS.soon) then return "soon", foundLeft, foundTier end
  return "ok", foundLeft, foundTier
end

function P.Needs(fam, member)
  if fam.who ~= "mana" then return true end
  if member.class then return not P.NO_MANA[member.class] end
  local okp, pt = pcall(UnitPowerType, member.unit)
  if not okp or secret(pt) then return true end
  return (pt or 0) == 0
end

-- Families shown: tracked, and someone (you or a priest you heard from) can cast it.
function P.ActiveFamilies()
  local out = {}
  local db = P.db or DEFAULTS
  for _, fam in ipairs(P.FAMILIES) do
    if db.track[fam.key] then
      local can = myCaps()[fam.key].tier > 0
      if not can then for _, peer in pairs(P.peers) do if peer.caps:find(fam.letter, 1, true) then can = true; break end end end
      if can then out[#out + 1] = fam end
    end
  end
  return out
end

-- The whole picture: members with their state per family, coverage counts and non-empty groups.
function P.Scan(t)
  t = t or now()
  local roster = P.Roster()
  local fams = P.ActiveFamilies()
  local r = { members = roster, fams = fams, cover = {}, groups = {}, groupList = {}, priests = {} }
  for _, fam in ipairs(fams) do r.cover[fam.key] = { have = 0, need = 0 } end
  local me = P.Me()
  for _, m in ipairs(roster) do
    if not r.groups[m.group] then r.groups[m.group] = true; r.groupList[#r.groupList + 1] = m.group end
    if m.class == "PRIEST" and m.name ~= me then r.priests[#r.priests + 1] = m.name end
    m.isMe = m.unit == "player" or m.name == me
    m.far = not m.isMe and not flag(UnitInRange, m.unit, true)
    m.state = {}
    if m.online and not m.dead then
      for _, fam in ipairs(fams) do
        if P.Needs(fam, m) then
          local st, left, tier = P.ScanUnit(m.unit, fam, t, myCaps()[fam.key].tier)
          m.state[fam.key] = { state = st, left = left, tier = tier }
          local c = r.cover[fam.key]
          -- a hidden buff is unknown: it counts neither as covered nor as missing
          if st ~= "unknown" then c.need = c.need + 1 end
          if st ~= "missing" and st ~= "unknown" then c.have = c.have + 1 end
        end
      end
    end
  end
  table.sort(r.groupList)
  table.sort(r.priests)
  return r
end

-- Splitting the groups ----------------------------------------------------------------------------------------------
P.peers = {}   -- [name] = { caps = "FS", holy = n, sacred = n, claims = { fort = {1,2} }, ver }

-- Priests who can cast this family: you plus peers in the roster, sorted by name (everyone gets the same order).
function P.Casters(fam, rosterNames)
  local list = {}
  if not P.IsPaused() and myCaps()[fam.key].tier > 0 then list[#list + 1] = P.Me() end
  for name, peer in pairs(P.peers) do
    if (not rosterNames or rosterNames[name]) and name ~= P.Me() and peer.caps:find(fam.letter, 1, true) then list[#list + 1] = name end
  end
  table.sort(list)
  return list
end

local function claimsOf(name, famKey)
  if name == P.Me() then return PrayerwiseCharDB and PrayerwiseCharDB.claims[famKey] end
  local peer = P.peers[name]
  return peer and peer.claims and peer.claims[famKey]
end

-- groupList sorted; casters sorted; claimsFn(name) -> list of groups or nil (auto).
-- Claims first (in caster order), the rest in contiguous runs among the auto casters (first ones get the extra).
function P.SplitGroups(groupList, casters, claimsFn)
  local assign, autos, left = {}, {}, {}
  local present = {}
  for _, g in ipairs(groupList) do present[g] = true end
  for _, name in ipairs(casters) do
    local cl = claimsFn(name)
    if cl and #cl > 0 then
      for _, g in ipairs(cl) do if present[g] and not assign[g] then assign[g] = name end end
    else
      autos[#autos + 1] = name
    end
  end
  for _, g in ipairs(groupList) do if not assign[g] then left[#left + 1] = g end end
  local n, k = #left, #autos
  if k == 0 then return assign end
  local base, extra, idx = math.floor(n / k), n % k, 1
  for i, name in ipairs(autos) do
    local size = base + (i <= extra and 1 or 0)
    for _ = 1, size do assign[left[idx]] = name; idx = idx + 1 end
  end
  return assign
end

-- assign[famKey][group] = priest name (nil = nobody with Prayerwise).
function P.Assignments(scan)
  scan = scan or P.Scan()
  local names = {}
  for _, m in ipairs(scan.members) do names[m.name] = true end
  local out = {}
  for _, fam in ipairs(scan.fams) do
    out[fam.key] = P.SplitGroups(scan.groupList, P.Casters(fam, names), function(n) return claimsOf(n, fam.key) end)
  end
  return out
end

function P.MyGroups(assign, famKey)
  local me, list = P.Me(), {}
  for g, name in pairs(assign[famKey] or {}) do if name == me then list[#list + 1] = g end end
  table.sort(list)
  return list
end

-- "1-4", "1-3, 6", "none"
function P.GroupText(list)
  if not list or #list == 0 then return "none" end
  local parts, i = {}, 1
  while i <= #list do
    local j = i
    while j < #list and list[j + 1] == list[j] + 1 do j = j + 1 end
    parts[#parts + 1] = (j > i) and (list[i] .. "-" .. list[j]) or tostring(list[i])
    i = j + 1
  end
  return table.concat(parts, ", ")
end

function P.ParseGroups(s)
  local set, list = {}, {}
  s = (s or ""):gsub("%s*%-%s*", "-")
  for token in s:gmatch("[^,%s]+") do
    local a, b = token:match("^(%d+)%-(%d+)$")
    a = tonumber(a or token:match("^(%d+)$")); b = tonumber(b) or a
    if a and b and a >= 1 and b <= 8 and a <= b then for g = a, b do set[g] = true end end
  end
  for g = 1, 8 do if set[g] then list[#list + 1] = g end end
  return list
end

-- What to do: rows for the window and the warning line --------------------------------------------------------------
-- { kind = "group", fam, group, count, unit } suggests the group Prayer (target any member of that group);
-- { kind = "unit", unit, name, group, far, problems = { {fam, state, left} } } for single casts.
function P.Todo(scan, assign, scope)
  scope = scope or (P.db and P.db.scope) or "mine"
  local me = P.Me()
  local rows, byUnit = {}, {}
  local prayAt = (P.db and P.db.prayAt) or DEFAULTS.prayAt
  for _, fam in ipairs(scan.fams) do
    local caps = myCaps()[fam.key]
    local perGroup = {}
    if caps.tier == 0 then perGroup = nil end   -- a buff you cannot cast is not on your list
    for _, m in ipairs(perGroup and scan.members or {}) do
      local s = m.state[fam.key]
      local owner = assign[fam.key] and assign[fam.key][m.group]
      local mine = owner == me or (owner == nil and scope == "all")
      if s and (s.state == "missing" or s.state == "weak" or s.state == "soon") and (scope == "all" or mine) then
        local pg = perGroup[m.group] or { list = {} }
        perGroup[m.group] = pg
        pg.list[#pg.list + 1] = m
      end
    end
    for g, pg in pairs(perGroup or {}) do
      if caps.group and #pg.list >= prayAt then
        local target
        for _, m in ipairs(pg.list) do if not m.far then target = m; break end end
        target = target or pg.list[1]
        local missing = 0
        for _, m in ipairs(pg.list) do if m.state[fam.key].state == "missing" then missing = missing + 1 end end
        rows[#rows + 1] = { kind = "group", fam = fam, group = g, count = #pg.list, missing = missing, unit = target.unit, name = target.name,
          owner = assign[fam.key] and assign[fam.key][g] }
      else
        for _, m in ipairs(pg.list) do
          local row = byUnit[m.unit]
          if not row then
            row = { kind = "unit", unit = m.unit, name = m.name, group = m.group, far = m.far, class = m.class, problems = {} }
            byUnit[m.unit] = row; rows[#rows + 1] = row
          end
          local s = m.state[fam.key]
          row.problems[#row.problems + 1] = { fam = fam, state = s.state, left = s.left }
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.kind ~= b.kind then return a.kind == "group" end
    if a.group ~= b.group then return a.group < b.group end
    if a.kind == "group" then return a.fam.key < b.fam.key end
    return a.name < b.name
  end)
  return rows
end

local STATE_WORD = { missing = "missing", weak = "weak rank", unknown = "hidden" }
function P.ProblemText(p)
  if p.state == "soon" then
    local left = p.left or 0
    return p.fam.short .. " " .. (left < 60 and "<1m" or (math.floor(left / 60) .. "m"))
  end
  return p.fam.short .. " " .. (STATE_WORD[p.state] or p.state)
end

-- Candles: how many your groups take per round and for the evening ---------------------------------------------------
-- { [candleId] = { have, round, evening } } for the families where you know the group spell.
function P.CandleNeed(assign, fams, hours)
  hours = hours or (P.db and P.db.hours) or DEFAULTS.hours
  local out = {}
  for _, fam in ipairs(fams) do
    local caps = myCaps()[fam.key]
    if caps.candle then
      local groups = #P.MyGroups(assign, fam.key)
      local rounds = math.ceil(hours * 60 / fam.minutes)
      local c = out[caps.candle] or { have = P.ItemCount(caps.candle), round = 0, evening = 0 }
      out[caps.candle] = c
      c.round = c.round + groups
      c.evening = c.evening + groups * rounds
    end
  end
  return out
end

function P.CandleText(need)
  local parts = {}
  for _, id in ipairs({ P.SACRED_CANDLE, P.HOLY_CANDLE }) do
    local c = need[id]
    if c then
      local color = c.have < c.round and "|cffff6040" or (c.have < c.evening and "|cffffd060" or "|cff80ff80")
      parts[#parts + 1] = string.format("%s%s %d|r (round %d, %gh %d)", color, P.CANDLE_NAME[id], c.have, c.round, P.db and P.db.hours or DEFAULTS.hours, c.evening)
    end
  end
  return table.concat(parts, " · ")
end

-- Addon messages ----------------------------------------------------------------------------------------------------
-- H;version;caps;holy;sacred;fortClaims;spiritClaims;shadowClaims   (claims "1.2.3" or "-" for auto)
-- Q  asks everyone for an H.   B  "I paused": drop me from the split.
-- INSTANCE_CHAT in an instance-only group (battleground, dungeon finder), else RAID or PARTY.
local function channel()
  local kind
  if IsInRaid and IsInRaid() then kind = "RAID" elseif IsInGroup and IsInGroup() then kind = "PARTY" else return nil end
  local inst, home = LE_PARTY_CATEGORY_INSTANCE or 2, LE_PARTY_CATEGORY_HOME or 1
  local okI, i = pcall(IsInGroup, inst)
  local okH, h = pcall(IsInGroup, home)
  if okI and okH and i == true and h == false then return "INSTANCE_CHAT" end
  return kind
end
P.Channel = channel
P.GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
function P.Lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end

function P.SendAddon(msg)
  local ch = channel()
  if not ch then return false end
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f then return false end
  local ok = pcall(f, P.PREFIX, msg, ch)
  return ok
end

function P.HelloText()
  local cl = {}
  for _, fam in ipairs(P.FAMILIES) do
    local list = PrayerwiseCharDB and PrayerwiseCharDB.claims[fam.key]
    cl[#cl + 1] = (list and #list > 0) and table.concat(list, ".") or "-"
  end
  return string.format("H;%s;%s;%d;%d;%s", P.VERSION, P.CapString(), P.ItemCount(P.HOLY_CANDLE), P.ItemCount(P.SACRED_CANDLE), table.concat(cl, ";"))
end

local lastHello = -1000
function P.SendHello(force)
  if P.IsPaused() or not isPriest() then return false end
  if not force and now() - lastHello < 5 then P.helloPending = true; return false end
  lastHello = now()
  P.helloPending = false
  return P.SendAddon(P.HelloText())
end

local function split(s, sep)
  local out = {}
  for part in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = part end
  return out
end

function P.ParseHello(msg)
  local f = split(msg, ";")
  if f[1] ~= "H" or #f < 8 then return nil end
  local claims = {}
  for i, fam in ipairs(P.FAMILIES) do
    local s = f[5 + i]
    if s and s ~= "-" then
      local list = {}
      for g in s:gmatch("%d+") do g = tonumber(g); if g >= 1 and g <= 8 then list[#list + 1] = g end end
      claims[fam.key] = list
    end
  end
  return { ver = f[2], caps = (f[3] or ""):gsub("[^FSP]", ""), holy = tonumber(f[4]) or 0, sacred = tonumber(f[5]) or 0, claims = claims }
end

function P.OnAddonMessage(prefix, msg, ch, sender)
  if prefix ~= P.PREFIX or type(msg) ~= "string" or #msg > 255 then return end
  if not P.GROUP_CHANNELS[ch] then return end   -- no whispers: only the group's own channel
  local name = P.Norm(sender)
  if not name or name == P.Me() then return end
  local member = false
  for _, m in ipairs(P.Roster()) do if m.name == name then member = true; break end end
  if not member then return end
  if msg == "Q" then P.SendHello(); return end
  if msg == "B" then P.peers[name] = nil; P.Changed(); return end
  local h = P.ParseHello(msg)
  if not h then return end
  local known = P.peers[name] ~= nil
  P.peers[name] = h
  if not known and not P.IsPaused() then P.SendHello() end
  P.Changed()
end

-- Drops peers who left the group.
function P.Prune()
  local names = {}
  for _, m in ipairs(P.Roster()) do names[m.name] = true end
  for name in pairs(P.peers) do if not names[name] then P.peers[name] = nil end end
end

-- Warnings ----------------------------------------------------------------------------------------------------------
local lastWarn, lastWarnSig = -1000, nil
function P.Summary(rows)
  local parts = {}
  for _, row in ipairs(rows) do
    if row.kind == "group" then
      parts[#parts + 1] = string.format("%s g%d (%d)", row.fam.short, row.group, row.count)
    else
      local ps = {}
      for _, p in ipairs(row.problems) do ps[#ps + 1] = P.ProblemText(p) end
      parts[#parts + 1] = row.name .. ": " .. table.concat(ps, ", ")
    end
    if #parts >= 6 then break end
  end
  local more = #rows - #parts
  return table.concat(parts, "; ") .. (more > 0 and string.format(" and %d more", more) or "")
end

-- reason: "ready" (ready check, may open the window) or "after" (end of a fight). Returns the number of to-do rows.
function P.Check(reason)
  if P.IsPaused() or not isPriest() or inCombat() or not P.db then return 0 end
  if not (IsInGroup and IsInGroup()) then return 0 end
  local scan = P.Scan()
  local assign = P.Assignments(scan)
  P.RememberRound(assign, scan.fams)
  local rows = P.Todo(scan, assign, "mine")
  if #rows == 0 then lastWarnSig = nil; return 0 end
  local sig = P.Summary(rows)
  if reason == "ready" and P.db.auto and P.Show then
    P.Show()
    if P.db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
  end
  -- after a fight only for buffs that are gone (deaths, dispels), not for timers running down; at most every 2 minutes
  local gone = false
  for _, row in ipairs(rows) do
    if row.kind == "group" then gone = gone or row.missing > 0
    else for _, p in ipairs(row.problems) do if p.state == "missing" then gone = true end end end
  end
  if reason == "after" and (not gone or now() - lastWarn < 120) then return #rows end
  if P.db.warn and (sig ~= lastWarnSig or now() - lastWarn > 120) and not (P.IsShown and P.IsShown()) then
    lastWarn, lastWarnSig = now(), sig
    say("your groups: " .. sig .. ". |cff999999/prayer to open.|r")
  end
  return #rows
end

-- Remember how many candles an hour of your group buffs takes, for the vendor reminder outside the raid.
function P.PerHour(assign, fams)
  local out = {}
  for _, fam in ipairs(fams) do
    local caps = myCaps()[fam.key]
    if caps.candle then
      local groups = #P.MyGroups(assign, fam.key)
      if groups > 0 then out[caps.candle] = (out[caps.candle] or 0) + groups * 60 / fam.minutes end
    end
  end
  return out
end

function P.RememberRound(assign, fams)
  if not (IsInRaid and IsInRaid()) or not PrayerwiseCharDB then return end
  local per = P.PerHour(assign, fams)
  if next(per) then PrayerwiseCharDB.lastRound = per end
end

local candleWarned = false
function P.CandleCheck()
  if candleWarned or P.IsPaused() or not isPriest() or inCombat() or not P.db or not P.db.warn then return false end
  if not (IsInRaid and IsInRaid()) then return false end
  local scan = P.Scan()
  local need = P.CandleNeed(P.Assignments(scan), scan.fams)
  for _, id in ipairs({ P.SACRED_CANDLE, P.HOLY_CANDLE }) do
    local c = need[id]
    if c and c.round > 0 and c.have < c.round then
      candleWarned = true
      say(string.format("|cffffd060%d %s%s left|r; one round of your group buffs takes %d.", c.have, P.CANDLE_NAME[id], c.have == 1 and "" or "s", c.round))
      return true
    end
  end
  return false
end

-- At a vendor: which candles it sells (by item id from the link, or the English name).
function P.VendorCandles()
  local out = {}
  local n = plain(GetMerchantNumItems and GetMerchantNumItems()) or 0
  for i = 1, n do
    local id
    if GetMerchantItemLink then
      local ok, link = pcall(GetMerchantItemLink, i)
      if ok and type(link) == "string" and not secret(link) then id = tonumber(link:match("item:(%d+)")) end
    end
    if not id then
      local name
      if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
        local ok, info = pcall(C_MerchantFrame.GetItemInfo, i)
        name = ok and info and plain(info.name)
      elseif GetMerchantItemInfo then
        local ok, nm = pcall(GetMerchantItemInfo, i)
        name = ok and plain(nm)
      end
      for cid, cname in pairs(P.CANDLE_NAME) do if name == cname then id = cid end end
    end
    if id and P.CANDLE_NAME[id] then out[id] = true end
  end
  return out
end

function P.OnMerchant()
  if P.IsPaused() or not isPriest() or not P.db or not P.db.warn then return nil end
  local sells = P.VendorCandles()
  local perHour = PrayerwiseCharDB and PrayerwiseCharDB.lastRound or {}
  local lines = {}
  for _, id in ipairs({ P.SACRED_CANDLE, P.HOLY_CANDLE }) do
    if sells[id] then
      local per = perHour[id]
      -- no raid remembered yet: one group of each tracked group buff you know
      if not per then
        per = 0
        for _, f in ipairs(P.FAMILIES) do
          if P.db.track[f.key] and myCaps()[f.key].candle == id then per = per + 60 / f.minutes end
        end
      end
      local want = math.ceil(per * P.db.hours - 0.001)
      local have = P.ItemCount(id)
      if per > 0 and have < want then
        lines[#lines + 1] = string.format("this vendor sells %s: you have %d, %gh of your groups takes about %d (|cffffd060%d more|r).",
          P.CANDLE_NAME[id], have, P.db.hours, want, want - have)
      end
    end
  end
  for _, l in ipairs(lines) do say(l) end
  return lines
end

-- Telling the split (only on /prayer tell or the window's button) ---------------------------------------------------
function P.SplitLines(scan, assign)
  scan = scan or P.Scan()
  assign = assign or P.Assignments(scan)
  local lines = {}
  for _, fam in ipairs(scan.fams) do
    local byName, order = {}, {}
    local open = {}
    for _, g in ipairs(scan.groupList) do
      local who = assign[fam.key][g]
      if who then
        if not byName[who] then byName[who] = {}; order[#order + 1] = who end
        table.insert(byName[who], g)
      else
        open[#open + 1] = g
      end
    end
    local parts = {}
    for _, who in ipairs(order) do parts[#parts + 1] = who .. " g" .. P.GroupText(byName[who]) end
    if #open > 0 then parts[#parts + 1] = "open g" .. P.GroupText(open) end
    lines[#lines + 1] = fam.label .. ": " .. (#parts > 0 and table.concat(parts, ", ") or "nobody")
  end
  return lines
end

function P.Tell()
  local ch = channel()
  if not ch then say("not in a group."); return 0 end
  if P.Lockdown() then say("chat is locked right now (boss fight); try again after it."); return -1 end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not send then return 0 end
  local lines = P.SplitLines()
  local sent = 0
  for _, l in ipairs(lines) do if pcall(send, "Buffs - " .. l, ch) then sent = sent + 1 end end
  return sent
end

-- Slash -------------------------------------------------------------------------------------------------------------
local function help()
  say("/prayer  open or close the window  ·  /prayer status  the same in chat  ·  /prayer split  who buffs which groups")
  say("/prayer take fort|spirit|shadow|all 1-4  claim groups  ·  /prayer take auto  back to the automatic split  ·  /prayer tell  post the split to party/raid")
  say("/prayer fort|spirit|shadow on|off  what to track  ·  /prayer mine|all  window scope  ·  /prayer hours 1-8  raid length for candles")
  say("/prayer soon 1-30  minutes for 'runs out soon'  ·  /prayer prayat 2-5  missing in a group before suggesting the Prayer")
  say("/prayer warn on|off  chat lines  ·  /prayer auto on|off  open at a ready check  ·  /prayer sound on|off  ·  /prayer off|on  pause on this character")
end

function P.SetPaused(p)
  PrayerwiseCharDB.paused = p and true or nil
  if p then
    P.SendAddon("B")
    if P.Hide then P.Hide() end
  else
    P.SendHello(true)
  end
  P.Changed()
  say(p and "paused on this character; /prayer on to resume." or "on.")
end

function P.Status()
  local scan = P.Scan()
  local assign = P.Assignments(scan)
  if #scan.fams == 0 then say("nothing to track: no tracked buff that you know. (/prayer fort on)"); return end
  local cov = {}
  for _, fam in ipairs(scan.fams) do
    local c = scan.cover[fam.key]
    cov[#cov + 1] = string.format("%s %d/%d (yours: g%s)", fam.short, c.have, c.need, P.GroupText(P.MyGroups(assign, fam.key)))
  end
  say(table.concat(cov, " · "))
  local rows = P.Todo(scan, assign, "mine")
  say(#rows == 0 and "|cff80ff80your groups are covered.|r" or ("to do: " .. P.Summary(rows)))
  local ct = P.CandleText(P.CandleNeed(assign, scan.fams))
  if ct ~= "" then say(ct) end
end

local FAMWORD = { fort = "fort", fortitude = "fort", spirit = "spirit", ds = "spirit", shadow = "shadow", sp = "shadow" }

function P.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  local db = P.db
  if not db then return end
  if cmd == "help" then help(); return end
  if cmd == "off" or cmd == "pause" then P.SetPaused(true); return end
  if cmd == "on" or cmd == "resume" then P.SetPaused(false); return end
  if not isPriest() then say("is for priests; this character is not one. (/prayer help)"); return end
  if P.IsPaused() and (cmd == "" or cmd == "status" or cmd == "show") then say("paused – /prayer on to resume"); return end
  if cmd == "" or cmd == "show" then
    if inCombat() then say("after the fight."); return end
    if P.Toggle then P.Toggle() else P.Status() end
  elseif cmd == "status" then
    if inCombat() then say("after the fight."); return end
    P.Status()
  elseif cmd == "split" then
    for _, l in ipairs(P.SplitLines()) do say(l) end
  elseif cmd == "tell" then
    if P.Tell() == 0 then say("nothing to tell.") end
  elseif cmd == "take" then
    local which, rest = arg:match("^(%S*)%s*(.-)$")
    if which == "auto" or which == "" then
      PrayerwiseCharDB.claims = {}
      say("back to the automatic split.")
    else
      local keys = which == "all" and { "fort", "spirit", "shadow" } or { FAMWORD[which] }
      if not keys[1] then say("which buff? fort, spirit, shadow or all."); return end
      local list = P.ParseGroups(rest)
      for _, k in ipairs(keys) do PrayerwiseCharDB.claims[k] = (#list > 0 and rest ~= "auto") and list or nil end
      if #list > 0 then say(string.format("you take group%s %s for %s.", #list == 1 and "" or "s", P.GroupText(list), which))
      else say(which .. ": automatic split.") end
    end
    P.SendHello(true)
    P.Changed()
  elseif FAMWORD[cmd] and (arg == "on" or arg == "off") then
    db.track[FAMWORD[cmd]] = arg == "on"
    say(P.BY_KEY[FAMWORD[cmd]].label .. (arg == "on" and " tracked." or " not tracked."))
    P.Changed()
  elseif cmd == "mine" or cmd == "all" then
    db.scope = cmd
    say(cmd == "mine" and "window: your groups." or "window: everyone.")
    P.Changed()
  elseif cmd == "hours" or cmd == "soon" or cmd == "prayat" then
    local n = tonumber(arg)
    local lim = { hours = { 1, 8 }, soon = { 1, 30 }, prayat = { 2, 5 } }
    local lo, hi = lim[cmd][1], lim[cmd][2]
    if not n or n < lo or n > hi then say(string.format("%s is a number from %d to %d.", cmd, lo, hi)); return end
    if cmd == "hours" then db.hours = n; say(string.format("raid evening: %g hours.", n))
    elseif cmd == "soon" then db.soon = math.floor(n * 60); say(string.format("'runs out soon' under %d min.", math.floor(n)))
    else db.prayAt = math.floor(n); say(string.format("Prayer suggested from %d missing in a group.", db.prayAt)) end
    P.Changed()
  elseif cmd == "warn" or cmd == "auto" or cmd == "sound" then
    if arg ~= "on" and arg ~= "off" then say("/prayer " .. cmd .. " on|off"); return end
    db[cmd] = arg == "on"
    local word = { warn = "Chat lines", auto = "Opening at a ready check", sound = "Sound" }
    say(word[cmd] .. (db[cmd] and " on." or " off."))
  else
    help()
  end
end

-- Refresh hooks (the UI file fills P.Refresh / P.Show / P.Hide / P.Toggle / P.IsShown) ------------------------------
function P.Changed()
  P.dirty = true
  if P.Refresh then P.Refresh() end
end

-- Events ------------------------------------------------------------------------------------------------------------
-- Is a slash command free (not used by the game or another addon)?
function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= P.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "PRAYERWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Saved settings are checked on load: wrong types and out-of-range numbers go back to the defaults.
local function groupList(v)
  if type(v) ~= "table" then return nil end
  local seen, out = {}, {}
  for _, g in ipairs(v) do
    if type(g) == "number" and g >= 1 and g <= 8 and g == math.floor(g) and not seen[g] then seen[g] = true; out[#out + 1] = g end
  end
  table.sort(out)
  return #out > 0 and out or nil
end
function P.Sanitize(db, cdb)
  local d = {}
  local function n(k, lo, hi)
    local v = db[k]
    if type(v) == "number" and v == v and v >= lo and v <= hi then d[k] = v else d[k] = DEFAULTS[k] end
  end
  n("soon", 60, 1800); n("prayAt", 2, 5); n("hours", 1, 8)
  for _, k in ipairs({ "warn", "auto", "sound" }) do
    if type(db[k]) == "boolean" then d[k] = db[k] else d[k] = DEFAULTS[k] end
  end
  d.scope = (db.scope == "all") and "all" or "mine"
  d.track = {}
  for k, v in pairs(DEFAULTS.track) do
    local t = nil
    if type(db.track) == "table" then t = db.track[k] end
    if type(t) == "boolean" then d.track[k] = t else d.track[k] = v end
  end
  local c = { claims = {}, lastRound = {} }
  if cdb.paused == true then c.paused = true end
  if type(cdb.claims) == "table" then
    for _, fam in ipairs(P.FAMILIES) do c.claims[fam.key] = groupList(cdb.claims[fam.key]) end
  end
  if type(cdb.lastRound) == "table" then
    for _, id in ipairs({ P.HOLY_CANDLE, P.SACRED_CANDLE }) do
      local v = cdb.lastRound[id]
      if type(v) == "number" and v == v and v > 0 and v <= 100 then c.lastRound[id] = v end
    end
  end
  return d, c
end

function P.Init()
  PrayerwiseDB, PrayerwiseCharDB = P.Sanitize(type(PrayerwiseDB) == "table" and PrayerwiseDB or {},
    type(PrayerwiseCharDB) == "table" and PrayerwiseCharDB or {})
  P.db = PrayerwiseDB
  local reg = api(C_ChatInfo, "RegisterAddonMessagePrefix")
  if reg then pcall(reg, P.PREFIX) end
  -- /prayerwise always; the short /prayer only when nothing else uses it.
  SLASH_PRAYERWISE1 = "/prayerwise"
  if P.SlashFree("/prayer") then SLASH_PRAYERWISE2 = "/prayer" end
  SlashCmdList.PRAYERWISE = P.Slash
  if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(1, function()
      if inCombat() then return end
      if P.helloPending then P.SendHello() end
      if P.dirty and P.IsShown and P.IsShown() then P.dirty = false; if P.Refresh then P.Refresh() end end
    end)
  end
end

local rosterSize = 0
function P.OnEvent(_, e, a1, a2, a3, a4)
  if e == "ADDON_LOADED" then
    if a1 == "Prayerwise" then P.Init() end
    return
  end
  if not P.db then return end
  if e == "CHAT_MSG_ADDON" then
    if hasSecret(a1, a2, a3, a4) then return end
    P.OnAddonMessage(a1, a2, a3, a4)
    return
  end
  if e == "PLAYER_REGEN_DISABLED" then
    if P.Hide then P.Hide() end   -- before the lockdown starts: the window has targeting buttons
    return
  end
  if not isPriest() then return end
  if e == "PLAYER_LOGIN" or e == "SPELLS_CHANGED" then
    P.RefreshCaps()
    if e == "PLAYER_LOGIN" and IsInGroup and IsInGroup() and not P.IsPaused() then P.SendAddon("Q"); P.SendHello(true) end
    P.Changed()
  elseif e == "GROUP_ROSTER_UPDATE" then
    P.Prune()
    local n = plain(GetNumGroupMembers and GetNumGroupMembers()) or 0
    if n ~= rosterSize then
      if rosterSize == 0 and n > 0 and not P.IsPaused() then P.SendAddon("Q") end
      rosterSize = n
      P.SendHello()
    end
    if n == 0 then P.peers = {} end
    P.Changed()
  elseif e == "UNIT_AURA" then
    P.dirty = true
  elseif e == "BAG_UPDATE_DELAYED" then
    P.dirty = true
  elseif e == "READY_CHECK" then
    P.CandleCheck()
    P.Check("ready")
  elseif e == "PLAYER_REGEN_ENABLED" then
    if P.helloPending then P.SendHello() end
    P.Check("after")
  elseif e == "MERCHANT_SHOW" then
    P.OnMerchant()
  end
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "SPELLS_CHANGED", "GROUP_ROSTER_UPDATE", "UNIT_AURA", "BAG_UPDATE_DELAYED",
  "READY_CHECK", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "CHAT_MSG_ADDON", "MERCHANT_SHOW" }) do
  P.frame:RegisterEvent(e)
end
P.frame:SetScript("OnEvent", P.OnEvent)
