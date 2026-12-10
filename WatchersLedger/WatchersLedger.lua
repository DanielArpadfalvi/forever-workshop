-- Watchers Ledger: The Barrow Deeps door and Watchers reputation, for you, your alts and your group.
-- Tracks Watchers standing with an honest ETA, the five Brooch of the Wardens shards, Owl Statuettes,
-- Barrow Deeps lockouts on every character, and a group board (via addon messages) that shows
-- which shards the group holds, who is behind on reputation and who is saved to a different lockout.
-- Nothing is posted to any chat without a command or a click.

local L = {}
_G.WatchersLedger = L
L.VERSION = "0.1.4"
L.PREFIX = "WLEDGER"

-- Data from pre-release game data (December 2026). Names are matched too, so a changed ID still works.
L.FACTION_ID = 2819
L.FACTION_NAME = "The Watchers"
L.BROOCH_ID = 277136
L.BROOCH_NAME = "Brooch of the Wardens"
L.OWL_ID = 275985
L.OWL_NAME = "Unsullied Owl Statuette"
L.QUARTERMASTER = "Nelanna Keeneye, Winterspring 52.8 40.4"
L.RAID_MATCH = "barrow"           -- lower-case part of the raid's name
L.SHARDS = {                      -- order is the group-message bit order
  { key = "chillhowl",    id = 277172, boss = "Chillhowl (Deepscar Matriarch)" },
  { key = "dreadspinner", id = 277174, boss = "Khalith the Dreadspinner" },
  { key = "tangleclaw",   id = 277175, boss = "Elder Tangleclaw" },
  { key = "sorrowful",    id = 277178, boss = "Well of Sorrow" },
  { key = "amethrax",     id = 277179, boss = "Amethrax" },
}
-- Standing bands, cumulative values from Neutral 0 (3,000 / 6,000 / 12,000 / 21,000 per band).
L.BANDS = {
  [4] = { name = "Neutral",  min = 0,     max = 3000 },
  [5] = { name = "Friendly", min = 3000,  max = 9000 },
  [6] = { name = "Honored",  min = 9000,  max = 21000 },
  [7] = { name = "Revered",  min = 21000, max = 42000 },
  [8] = { name = "Exalted",  min = 42000, max = 42999 },
}
L.STANDING_KEYS = { neutral = 4, friendly = 5, honored = 6, revered = 7, exalted = 8 }
-- Watcher's Ring rewards per standing: Ferocity (melee, hunter), Brilliance (caster), Resolve (healer), Vigilance (tank).
L.RINGS = {
  [5] = { melee = 275968, caster = 275969, healer = 275970, tank = 275971 },
  [6] = { melee = 275972, caster = 275973, healer = 275974, tank = 275975 },
  [7] = { melee = 275976, caster = 275977, healer = 275979, tank = 275980 },
  [8] = { melee = 275981, caster = 275982, healer = 275983, tank = 275984 },
}
L.ROLES = { "melee", "caster", "healer", "tank" }
L.WEEK = 7 * 24 * 3600
L.LOG_MAX = 400
L.BROADCAST_GAP = 5
L.RUN_GAP = 3 * 3600   -- raid gains further apart than this belong to different runs

local DEFAULTS = {
  target = 6,        -- standing the door is assumed to need until the game tells us otherwise
  role = nil,        -- ring type to show; guessed from class when nil
  tooltip = true,
  chars = {},        -- ["Name-Realm"] = see newChar()
  owlValue = nil,    -- learned reputation per Owl Statuette
  reforgedAt = nil,  -- { reaction, value } seen when a Brooch first appeared in bags
  window = {},
}

local db, me, char
local group = {}         -- [name] = { data..., at = time() }
local lastBroadcast = -100
local pendingBroadcast = false
local pendingOwl          -- { n, at } owls that just left the bags
local lastOwls

local function now() return GetTime() end
-- Values the game may hide (secret values): treated as unknown.
local function secret(v) return issecretvalue and issecretvalue(v) end
-- Cut a chat line to max bytes without splitting a multi-byte character.
local function cutText(text, max)
  if #text <= max then return text end
  local s = text:sub(1, max - 3)
  -- drop a trailing lead byte with too few continuation bytes
  local lead = s:find("[\192-\255][\128-\191]*$")
  if lead then
    local b = s:byte(lead)
    local need = b >= 240 and 4 or b >= 224 and 3 or 2
    if #s - lead + 1 < need then s = s:sub(1, lead - 1) end
  end
  return s .. "..."
end

local function num(v) if v == nil or secret(v) or type(v) ~= "number" then return nil end return v end
local function str(v) if v == nil or secret(v) or type(v) ~= "string" then return nil end return v end
L.num, L.str = num, str
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7fb2e6Watchers Ledger:|r " .. msg) end
L.say = say

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

-- API that moved between client generations -----------------------------------------------
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function ItemCount(id, bank)
  local f = (C_Item and C_Item.GetItemCount) or GetItemCount
  return f and (f(id, bank) or 0) or 0
end
local function ItemName(id)
  local f = (C_Item and C_Item.GetItemNameByID) or nil
  local n = f and f(id)
  if not n and GetItemInfo then n = GetItemInfo(id) end
  return n
end
-- Paused on this character: no tooltip lines, chat lines or group messages; your own data is still read quietly.
function L.Paused() return char ~= nil and char.paused == true end

local function InCombat() return InCombatLockdown and InCombatLockdown() end
local function InGroup() return IsInGroup and IsInGroup() end
local function InRaid() return IsInRaid and IsInRaid() end
-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
local function Lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end
L.Lockdown = Lockdown
-- The group's own channel: INSTANCE_CHAT in an instance group (battleground, finder), else RAID or PARTY.
local function GroupChannel()
  local pc = Enum and Enum.PartyCategory
  local inst = LE_PARTY_CATEGORY_INSTANCE or (pc and pc.Instance)
  local home = LE_PARTY_CATEGORY_HOME or (pc and pc.Home)
  if inst and home and IsInGroup and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return InRaid() and "RAID" or "PARTY"
end
L.GroupChannel = GroupChannel
-- true when the message went out
local function SendAddon(msg, kind, target)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f or Lockdown() then return false end
  local ok = pcall(f, L.PREFIX, msg, kind, target)
  return ok
end
local function SendChat(text, kind)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not f or Lockdown() then return false end
  local ok = pcall(f, text, kind)
  return ok
end

function L.StandingName(reaction)
  local g = _G["FACTION_STANDING_LABEL" .. tostring(reaction)]
  if type(g) == "string" and g ~= "" then return g end
  local b = L.BANDS[reaction]
  return b and b.name or "Unknown"
end

-- Reaction index for an absolute value (only for bands Neutral..Exalted).
function L.ReactionFor(value)
  for r = 8, 4, -1 do if value >= L.BANDS[r].min then return r end end
  return 4
end

-- Reputation -------------------------------------------------------------------------------
-- Returns { name, reaction, value, min, max } or nil.
local function readFaction()
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local d = C_Reputation.GetFactionDataByID(L.FACTION_ID)
    if d and d.name then
      return { name = d.name, reaction = d.reaction, value = d.currentStanding or 0,
               min = d.currentReactionThreshold, max = d.nextReactionThreshold }
    end
  end
  if GetFactionInfoByID then
    local name, _, standing, barMin, barMax, barValue = GetFactionInfoByID(L.FACTION_ID)
    if name then return { name = name, reaction = standing, value = barValue or 0, min = barMin, max = barMax } end
  end
  -- Fall back to the faction list by name (the ID may differ on live servers).
  local n = (C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetNumFactions()) or (GetNumFactions and GetNumFactions()) or 0
  for i = 1, n do
    if C_Reputation and C_Reputation.GetFactionDataByIndex then
      local d = C_Reputation.GetFactionDataByIndex(i)
      if d and d.name == L.FACTION_NAME then
        return { name = d.name, reaction = d.reaction, value = d.currentStanding or 0,
                 min = d.currentReactionThreshold, max = d.nextReactionThreshold }
      end
    elseif GetFactionInfo then
      local name, _, standing, barMin, barMax, barValue = GetFactionInfo(i)
      if name == L.FACTION_NAME then return { name = name, reaction = standing, value = barValue or 0, min = barMin, max = barMax } end
    end
  end
end

function L.ReadFaction()
  local ok, f = pcall(readFaction)
  if not ok or type(f) ~= "table" then return nil end
  local value = num(f.value)
  if not value or not str(f.name) then return nil end
  local reaction = num(f.reaction)
  if reaction and (reaction < 1 or reaction > 8) then reaction = nil end
  return { name = f.name, reaction = reaction, value = value, min = num(f.min), max = num(f.max) }
end

-- Sum of gains in the window (seconds) ending at t.
function L.GainSince(log, t, window)
  local sum = 0
  for i = #log, 1, -1 do
    local e = log[i]
    if e.t < t - window then break end
    sum = sum + e.d
  end
  return sum
end

-- Average gain per Barrow Deeps run: gains made inside the raid; a gap of 3+ hours starts a new run
-- (so a run that goes past midnight still counts once).
function L.PerRun(log)
  local n, sum, lastT = 0, 0, nil
  for _, e in ipairs(log) do
    if e.raid then
      if not lastT or e.t - lastT > L.RUN_GAP then n = n + 1 end
      lastT = e.t
      sum = sum + e.d
    end
  end
  if n == 0 then return nil end
  return sum / n, n
end

-- Weekly rate: gains of the last 7 days; if the log is younger than 3 days, nil (not enough data).
function L.WeeklyRate(log, t)
  if #log == 0 then return nil end
  local first = log[1].t
  local span = t - first
  local gained = L.GainSince(log, t, L.WEEK)
  if span < 3 * 86400 then return nil, gained end
  return gained, gained
end

-- Reputation still missing to reach the target standing.
function L.Remaining(value, target)
  local b = L.BANDS[target]
  if not b then return 0 end
  return math.max(0, b.min - (value or 0))
end

-- Human ETA text for "remaining" given a weekly rate and a per-run average.
function L.EtaText(remaining, weekly, perRun)
  if remaining <= 0 then return "reached" end
  local parts = {}
  if perRun and perRun > 0 then
    parts[#parts + 1] = string.format("about %d Barrow run%s", math.ceil(remaining / perRun), math.ceil(remaining / perRun) == 1 and "" or "s")
  end
  if weekly and weekly > 0 then
    local weeks = remaining / weekly
    if weeks < 1 then parts[#parts + 1] = string.format("about %d day%s at this pace", math.max(1, math.ceil(weeks * 7)), math.ceil(weeks * 7) == 1 and "" or "s")
    else parts[#parts + 1] = string.format("about %.1f weeks at this pace", weeks) end
  end
  if #parts == 0 then return "not enough data yet" end
  return table.concat(parts, ", ")
end

local function fullName()
  local n, r = UnitFullName and UnitFullName("player")
  if not n then n = UnitName("player") end
  if not r or r == "" then r = GetRealmName and GetRealmName() or "" end
  return n .. (r ~= "" and ("-" .. r:gsub("%s", "")) or "")
end

local function newChar()
  return { class = nil, rep = nil, log = {}, shards = {}, brooch = 0, owls = 0, lock = nil, seen = 0 }
end

local function inBarrow()
  if not GetInstanceInfo then return false end
  local ok, name = pcall(GetInstanceInfo)
  name = ok and str(name)
  return name and name:lower():find(L.RAID_MATCH, 1, true) ~= nil or false
end
L.inBarrow = inBarrow

-- Called on UPDATE_FACTION and at login. First read only sets the baseline.
function L.UpdateRep()
  local f = L.ReadFaction()
  if not f or not char then return end
  local old = char.rep
  local value = f.value or 0
  if old and value > old.value then
    local d = value - old.value
    local e = { t = time(), d = d, raid = inBarrow() or nil }
    if pendingOwl and now() - pendingOwl.at < 10 then
      e.src = "owl"
      db.owlValue = math.floor(d / pendingOwl.n + 0.5)
      pendingOwl = nil
    end
    char.log[#char.log + 1] = e
    while #char.log > L.LOG_MAX do table.remove(char.log, 1) end
  end
  local reaction = f.reaction or L.ReactionFor(value)
  if value >= 0 and reaction < 4 then reaction = L.ReactionFor(value) end
  char.rep = { reaction = reaction, value = value }
  L.Changed()
end

-- Bags and items ---------------------------------------------------------------------------
-- Counts shards by name from bag item links: returns { [key] = n }, broochByName, owlsByName.
function L.ScanBagsByName()
  local byKey, brooch, owls = {}, 0, 0
  local C = C_Container
  local numSlots = (C and C.GetContainerNumSlots) or GetContainerNumSlots
  local info = (C and C.GetContainerItemInfo) or nil
  local last = NUM_TOTAL_EQUIPPED_BAG_SLOTS or NUM_BAG_SLOTS or 4
  if not numSlots then return byKey, brooch, owls end
  for bag = 0, last do
    for slot = 1, (numSlots(bag) or 0) do
      local link, count
      if info then
        local i = info(bag, slot)
        if i then link, count = i.hyperlink, i.stackCount end
      elseif GetContainerItemInfo then
        local _, c, _, _, _, _, l = GetContainerItemInfo(bag, slot)
        link, count = l, c
      end
      local name = link and link:match("%[(.-)%]")
      if name then
        count = count or 1
        local word = name:match("^Corrupted (%a+) Shard$")
        if word then
          word = word:lower()
          byKey[word] = (byKey[word] or 0) + count
        elseif name == L.BROOCH_NAME then brooch = brooch + count
        elseif name == L.OWL_NAME then owls = owls + count end
      end
    end
  end
  return byKey, brooch, owls
end

function L.ScanItems()
  if not char then return end
  local byKey, broochN, owlsN = L.ScanBagsByName()
  local firstScan = lastOwls == nil
  for _, s in ipairs(L.SHARDS) do
    char.shards[s.key] = math.max(ItemCount(s.id, true), byKey[s.key] or 0)
  end
  local hadBrooch = (char.brooch or 0) > 0
  char.brooch = math.max(ItemCount(L.BROOCH_ID, true), broochN)
  if char.brooch > 0 and not hadBrooch and not firstScan and char.rep and not db.reforgedAt then
    db.reforgedAt = { reaction = char.rep.reaction, value = char.rep.value }
    if not L.Paused() then say(string.format("Brooch of the Wardens in your bags. Your Watchers standing now: %s. The door's requirement is at most this.", L.StandingName(char.rep.reaction))) end
  end
  local owls = math.max(ItemCount(L.OWL_ID, true), owlsN)
  if lastOwls and owls < lastOwls and not L.busy then pendingOwl = { n = lastOwls - owls, at = now() } end
  lastOwls = owls
  char.owls = owls
  L.Changed()
end

function L.ShardMask(shards)
  local s = {}
  for i, sh in ipairs(L.SHARDS) do s[i] = ((shards[sh.key] or 0) > 0) and "1" or "0" end
  return table.concat(s)
end

function L.ShardCount(shards)
  local n = 0
  for _, sh in ipairs(L.SHARDS) do if (shards[sh.key] or 0) > 0 then n = n + 1 end end
  return n
end

-- Lockouts ---------------------------------------------------------------------------------
function L.ScanLockouts()
  if not char or not GetNumSavedInstances then return end
  local found
  local okn, count = pcall(GetNumSavedInstances)
  for i = 1, (okn and num(count) or 0) do
    local ok, name, id, reset, _, locked, extended, _, isRaid, _, _, numEnc, progress = pcall(GetSavedInstanceInfo, i)
    name, id, reset, numEnc, progress = ok and str(name), ok and num(id), ok and num(reset), ok and num(numEnc), ok and num(progress)
    -- an extended lockout is still a lockout
    local saved = ok and ((not secret(locked) and locked) or (not secret(extended) and extended))
    if name and saved and name:lower():find(L.RAID_MATCH, 1, true) then
      local bosses = {}
      for j = 1, (numEnc or 0) do
        local okb, bname, _, killed = pcall(GetSavedInstanceEncounterInfo, i, j)
        bosses[j] = { name = okb and str(bname) or nil, killed = okb and not secret(killed) and killed and true or false }
      end
      found = { id = id, resetAt = time() + (reset or 0), killed = progress or 0, total = numEnc or 0, bosses = bosses }
    end
  end
  char.lock = found
  L.Changed()
end

function L.LockOf(c, t)
  local l = c and c.lock
  if not l or (l.resetAt or 0) <= (t or time()) then return nil end
  return l
end

-- Group board ------------------------------------------------------------------------------
-- Message: S;ver;reaction;value;shardMask;brooch;owls;lockId;killed;total
function L.Encode(c)
  local rep = c.rep or { reaction = 4, value = 0 }
  local lock = L.LockOf(c)
  return table.concat({ "S", "1", rep.reaction or 4, rep.value or 0, L.ShardMask(c.shards or {}),
    (c.brooch or 0) > 0 and 1 or 0, c.owls or 0, lock and lock.id or 0, lock and lock.killed or 0, lock and lock.total or 0 }, ";")
end

function L.Decode(msg)
  local p = {}
  for v in (msg .. ";"):gmatch("([^;]*);") do p[#p + 1] = v end
  if p[1] ~= "S" or #p < 10 then return nil end
  local d = { reaction = tonumber(p[3]) or 4, value = tonumber(p[4]) or 0, mask = p[5], brooch = p[6] == "1",
              owls = tonumber(p[7]) or 0, lockId = tonumber(p[8]) or 0, killed = tonumber(p[9]) or 0, total = tonumber(p[10]) or 0 }
  if not d.mask:match("^[01]+$") then return nil end
  return d
end

local function shortName(n) return (Ambiguate and Ambiguate(n, "short")) or n:gsub("%-.*", "") end

-- Members: list of { name, reaction, value, mask, brooch, owls, lockId, killed, total, unknown }
function L.Board(members, target, leaderName)
  local b = { have = {}, missing = {}, holders = {}, brooch = {}, behind = {}, atTarget = 0, unknown = {},
              lockouts = {}, conflicts = {}, owls = 0, n = 0 }
  for i in ipairs(L.SHARDS) do b.holders[i] = {} end
  local leaderLock, leaderKnown
  for _, m in ipairs(members) do
    if m.name == leaderName and not m.unknown then leaderLock = m.lockId; leaderKnown = true end
  end
  for _, m in ipairs(members) do
    b.n = b.n + 1
    if m.unknown then
      b.unknown[#b.unknown + 1] = m.name
    else
      for i = 1, #L.SHARDS do
        if m.mask:sub(i, i) == "1" then b.have[i] = true; table.insert(b.holders[i], m.name) end
      end
      if m.brooch then b.brooch[#b.brooch + 1] = m.name end
      b.owls = b.owls + (m.owls or 0)
      if (m.value or 0) >= L.BANDS[target].min then b.atTarget = b.atTarget + 1
      else b.behind[#b.behind + 1] = { name = m.name, missing = L.Remaining(m.value, target) } end
      if (m.lockId or 0) ~= 0 then
        b.lockouts[#b.lockouts + 1] = { name = m.name, id = m.lockId, killed = m.killed, total = m.total }
        -- (a leader without the addon: unknown lockout, so nobody is flagged)
        if leaderKnown and leaderLock ~= 0 and m.lockId ~= leaderLock then b.conflicts[#b.conflicts + 1] = m.name end
        if leaderKnown and leaderLock == 0 and m.name ~= leaderName then b.conflicts[#b.conflicts + 1] = m.name end
      end
    end
  end
  for i, sh in ipairs(L.SHARDS) do if not b.have[i] then b.missing[#b.missing + 1] = sh end end
  table.sort(b.behind, function(a, c) return a.missing > c.missing end)
  b.shardCount = #L.SHARDS - #b.missing
  b.ready = (#b.brooch > 0) or (b.shardCount == #L.SHARDS and b.atTarget > 0)
  return b
end

local function groupUnits()
  local list = {}
  if InRaid() then
    for i = 1, GetNumGroupMembers() do list[#list + 1] = "raid" .. i end
  elseif InGroup() then
    list[1] = "player"
    for i = 1, GetNumSubgroupMembers() do list[#list + 1] = "party" .. i end
  else
    list[1] = "player"
  end
  return list
end

-- Builds the member list for the current group from received messages (self from live data).
function L.Members()
  local out, leader = {}, nil
  if not char then return out, UnitName("player") end
  for _, u in ipairs(groupUnits()) do
    local name = UnitName(u)
    if name and not secret(name) then
      if UnitIsGroupLeader and UnitIsGroupLeader(u) then leader = name end
      if UnitIsUnit(u, "player") then
        local d = L.Decode(L.Encode(char))
        d.name = name
        out[#out + 1] = d
      else
        local g = group[name]
        if g then
          local d = copy(g); d.name = name; out[#out + 1] = d
        else
          out[#out + 1] = { name = name, unknown = true }
        end
      end
    end
  end
  return out, leader or UnitName("player")
end

function L.Broadcast(force)
  if not InGroup() or not char or L.Paused() then return end
  if InCombat() then pendingBroadcast = true; return end
  if not force and now() - lastBroadcast < L.BROADCAST_GAP then
    if not pendingBroadcast and C_Timer and C_Timer.After then
      C_Timer.After(L.BROADCAST_GAP - (now() - lastBroadcast) + 0.1, function()
        if pendingBroadcast then L.Broadcast() end
      end)
    end
    pendingBroadcast = true
    return
  end
  if not SendAddon(L.Encode(char), GroupChannel()) then pendingBroadcast = true; return end   -- retried after combat
  lastBroadcast = now()
  pendingBroadcast = false
end

function L.Query()
  if not InGroup() or L.Paused() then return end
  SendAddon("Q", GroupChannel())
end

local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
-- Only someone in the group right now may answer or ask.
local function isMember(name)
  if not InGroup() then return false end
  for _, u in ipairs(groupUnits()) do
    local n = UnitName(u)
    if n and not secret(n) and n == name and not UnitIsUnit(u, "player") then return true end
  end
  return false
end
L.IsMember = isMember

function L.OnAddonMessage(prefix, msg, channel, sender)
  prefix, msg, channel, sender = str(prefix), str(msg), str(channel), str(sender)
  if prefix ~= L.PREFIX or not msg or not sender then return end
  if not GROUP_CHANNELS[channel] or #msg > 255 then return end   -- whispers and other channels are ignored
  local name = shortName(sender)
  if name == UnitName("player") or not isMember(name) then return end
  if msg == "Q" then L.Broadcast(); return end
  local d = L.Decode(msg)
  if d then
    d.at = time()
    group[name] = d
    L.Changed()
  end
end

function L.Group() return group end

-- Text for the windows and reports -----------------------------------------------------------
function L.RoleGuess(class)
  local map = { WARRIOR = "melee", ROGUE = "melee", HUNTER = "melee", PALADIN = "healer", PRIEST = "healer",
                DRUID = "healer", SHAMAN = "healer", MAGE = "caster", WARLOCK = "caster" }
  return map[class or ""] or "melee"
end

function L.NextRing(reaction, role)
  for r = math.max(5, (reaction or 4) + 1), 8 do
    local id = L.RINGS[r] and L.RINGS[r][role]
    if id then return r, id end
  end
end

local function bar(value, min, max, width)
  width = width or 20
  local f = (max > min) and math.min(1, math.max(0, (value - min) / (max - min))) or 1
  local n = math.floor(f * width + 0.5)
  return "|cff7fb2e6" .. string.rep("=", n) .. "|r|cff444444" .. string.rep("-", width - n) .. "|r"
end

function L.YouLines(t)
  t = t or time()
  local lines = {}
  local rep = char and char.rep
  if not rep then
    lines[1] = "The Watchers: not met yet. They are a level 60 faction (" .. L.QUARTERMASTER .. ")."
  else
    local b = L.BANDS[rep.reaction]
    if b then
      lines[#lines + 1] = string.format("|cffffd100The Watchers|r  %s  %d / %d", L.StandingName(rep.reaction), rep.value - b.min, b.max - b.min)
      lines[#lines + 1] = bar(rep.value, b.min, b.max, 30)
    else
      lines[#lines + 1] = string.format("|cffffd100The Watchers|r  %s  %d to Neutral", L.StandingName(rep.reaction), math.max(0, -rep.value))
    end
    local weekly, last7 = L.WeeklyRate(char.log, t)
    local perRun, runs = L.PerRun(char.log)
    lines[#lines + 1] = string.format("Last 7 days: +%d%s", last7 or 0, perRun and string.format("   Per Barrow run: +%d (%d run%s)", perRun, runs, runs == 1 and "" or "s") or "")
    local remaining = L.Remaining(rep.value, db.target)
    lines[#lines + 1] = string.format("Door target %s: %s", L.StandingName(db.target),
      remaining <= 0 and "|cff66dd66reached|r" or string.format("%d to go, %s", remaining, L.EtaText(remaining, weekly, perRun)))
    if b and rep.reaction < 8 then
      local nextRem = b.max - rep.value
      lines[#lines + 1] = string.format("Next standing %s: %d to go, %s", L.StandingName(rep.reaction + 1), nextRem, L.EtaText(nextRem, weekly, perRun))
    end
    local role = db.role or L.RoleGuess(char.class)
    local r, id = L.NextRing(rep.reaction, role)
    if r then
      lines[#lines + 1] = string.format("Next ring (%s) at %s: %s", role, L.StandingName(r), ItemName(id) or ("item " .. id))
    end
  end
  lines[#lines + 1] = " "
  lines[#lines + 1] = string.format("|cffffd100Brooch of the Wardens|r  %s", (char and (char.brooch or 0) > 0) and "|cff66dd66in your bags|r" or string.format("shards %d/5", char and L.ShardCount(char.shards) or 0))
  for _, s in ipairs(L.SHARDS) do
    local n = char and char.shards[s.key] or 0
    lines[#lines + 1] = string.format("  %s %s shard  |cff999999%s|r", n > 0 and "|cff66dd66+|r" or "|cff666666-|r", s.key:gsub("^%l", string.upper), s.boss)
  end
  if char and (char.owls or 0) > 0 then
    lines[#lines + 1] = string.format("Owl Statuettes: %d%s. Turn in at %s.", char.owls,
      db.owlValue and string.format(" (about +%d rep)", db.owlValue * char.owls) or "", L.QUARTERMASTER)
  end
  local lock = L.LockOf(char, t)
  lines[#lines + 1] = " "
  if lock then
    local left = lock.resetAt - t
    lines[#lines + 1] = string.format("|cffffd100Saved|r to Barrow Deeps: %d/%d bosses, resets in %dd %dh", lock.killed, lock.total, math.floor(left / 86400), math.floor(left % 86400 / 3600))
  else
    lines[#lines + 1] = "Not saved to Barrow Deeps this week."
  end
  return lines
end

function L.GroupLines()
  local members, leader = L.Members()
  local b = L.Board(members, db.target, leader)
  local lines = {}
  if b.ready then
    lines[#lines + 1] = (#b.brooch > 0) and ("|cff66dd66Brooch ready:|r " .. table.concat(b.brooch, ", "))
      or "|cff66dd66All five shards in the group and someone at the target standing.|r"
  end
  lines[#lines + 1] = string.format("|cffffd100Shards in the group:|r %d/5", b.shardCount)
  for i, s in ipairs(L.SHARDS) do
    local h = b.holders[i]
    lines[#lines + 1] = string.format("  %s %s  %s", #h > 0 and "|cff66dd66+|r" or "|cffdd6666-|r", s.key:gsub("^%l", string.upper),
      #h > 0 and table.concat(h, ", ") or ("|cff999999from " .. s.boss .. "|r"))
  end
  lines[#lines + 1] = string.format("|cffffd100At %s or higher:|r %d of %d", L.StandingName(db.target), b.atTarget, b.n - #b.unknown)
  for i, m in ipairs(b.behind) do
    if i > 6 then lines[#lines + 1] = string.format("  ...and %d more", #b.behind - 6); break end
    lines[#lines + 1] = string.format("  %s: %d to go", m.name, m.missing)
  end
  if b.owls > 0 then lines[#lines + 1] = string.format("Owl Statuettes in the group: %d", b.owls) end
  if #b.conflicts > 0 then
    lines[#lines + 1] = "|cffdd6666Saved to a different lockout than the leader:|r " .. table.concat(b.conflicts, ", ")
  end
  for _, l in ipairs(b.lockouts) do
    lines[#lines + 1] = string.format("  %s saved %d/%d", l.name, l.killed, l.total)
  end
  if #b.unknown > 0 then
    lines[#lines + 1] = "|cff999999Without Watchers Ledger:|r " .. table.concat(b.unknown, ", ")
  end
  return lines, b
end

function L.AltLines(t)
  t = t or time()
  local lines, names = {}, {}
  for name in pairs(db.chars) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local c = db.chars[name]
    local rep = c.rep
    local lock = L.LockOf(c, t)
    lines[#lines + 1] = string.format("%s%s  %s  shards %d/5%s  %s", name == me and "|cff7fb2e6" or "", name:gsub("%-.*", "") .. (name == me and "|r" or ""),
      rep and string.format("%s %d", L.StandingName(rep.reaction), rep.value - (L.BANDS[rep.reaction] or L.BANDS[4]).min) or "not met",
      L.ShardCount(c.shards or {}), (c.brooch or 0) > 0 and ", brooch" or "",
      lock and string.format("saved %d/%d", lock.killed, lock.total) or "free")
  end
  if #lines == 0 then lines[1] = "No characters yet." end
  return lines
end

-- Plain one-line summary for group chat (only on a command or click).
function L.ReportText()
  local _, b = L.GroupLines()
  local miss = {}
  for _, s in ipairs(b.missing) do miss[#miss + 1] = s.key end
  local behind = {}
  for i, m in ipairs(b.behind) do if i <= 4 then behind[#behind + 1] = m.name .. " " .. m.missing end end
  local text = string.format("[Ledger] Shards %d/5%s. %d/%d at %s%s.", b.shardCount,
    #miss > 0 and (" (missing " .. table.concat(miss, ", ") .. ")") or "",
    b.atTarget, b.n - #b.unknown, L.StandingName(db.target),
    #behind > 0 and (", behind: " .. table.concat(behind, ", ")) or "")
  if #b.brooch > 0 then text = text .. " Brooch: " .. table.concat(b.brooch, ", ") .. "." end
  if #b.conflicts > 0 then
    local list = {}
    for i = 1, math.min(4, #b.conflicts) do list[i] = b.conflicts[i] end
    text = text .. " Other lockout: " .. table.concat(list, ", ") .. (#b.conflicts > 4 and (" +" .. (#b.conflicts - 4)) or "") .. "."
  end
  text = cutText(text, 255)
  return text
end

function L.Report()
  if not InGroup() then say(L.ReportText()); return end
  if Lockdown() then say("Chat is locked right now (boss fight); try again after it."); return end
  if not SendChat(L.ReportText(), GroupChannel()) then say("The report could not be sent.") end
end

-- Tooltip -----------------------------------------------------------------------------------
function L.TooltipLine(itemID, itemName)
  if not db or not db.tooltip or not char or L.Paused() then return end
  for _, s in ipairs(L.SHARDS) do
    local word = itemName and itemName:match("^Corrupted (%a+) Shard$")
    if itemID == s.id or (word and word:lower() == s.key) then
      local _, b = L.GroupLines()
      return string.format("Brooch shard: you have %d/5, group %d/5", L.ShardCount(char.shards), b.shardCount)
    end
  end
  if itemID == L.OWL_ID or itemName == L.OWL_NAME then
    return db.owlValue and string.format("Watchers: about +%d each (learned)", db.owlValue) or "Watchers reputation turn-in: " .. L.QUARTERMASTER
  end
  for r, set in pairs(L.RINGS) do
    for role, id in pairs(set) do
      if id == itemID then
        local have = char.rep and char.rep.value or 0
        local rem = L.Remaining(have, r)
        return rem > 0 and string.format("Watchers %s (%s): %d reputation to go", L.StandingName(r), role, rem)
          or string.format("Watchers %s (%s): you can buy it", L.StandingName(r), role)
      end
    end
  end
end

local function hookTooltips()
  local function add(tt, id, name)
    local line = L.TooltipLine(id, name)
    if line then tt:AddLine("|cff7fb2e6" .. line .. "|r"); tt:Show() end
  end
  if TooltipDataProcessor and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
      local id = data and data.id
      local name = id and ItemName(id)
      add(tt, id, name)
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
      local name, link = tt:GetItem()
      local id = link and tonumber(link:match("item:(%d+)"))
      add(tt, id, name)
    end)
  end
end

-- Saved data -------------------------------------------------------------------------------
-- Comes back as a fresh, checked table: a broken entry is dropped instead of breaking the window.
local function fnum(v, lo, hi) return type(v) == "number" and v == v and v >= lo and v <= hi and v or nil end
local function cleanChar(c)
  if type(c) ~= "table" then return nil end
  local out = newChar()
  out.class = type(c.class) == "string" and c.class:sub(1, 32) or nil
  if type(c.rep) == "table" and fnum(c.rep.value, -50000, 50000) then
    local r = fnum(c.rep.reaction, 1, 8)
    out.rep = { reaction = r and math.floor(r) or L.ReactionFor(c.rep.value), value = c.rep.value }
  end
  if type(c.log) == "table" then
    local first = math.max(1, #c.log - L.LOG_MAX + 1)
    for i = first, #c.log do
      local e = c.log[i]
      if type(e) == "table" and fnum(e.t, 0, 1e10) and fnum(e.d, 0, 1e6) then
        out.log[#out.log + 1] = { t = e.t, d = e.d, raid = e.raid == true or nil, src = e.src == "owl" and "owl" or nil }
      end
    end
  end
  if type(c.shards) == "table" then
    for _, s in ipairs(L.SHARDS) do out.shards[s.key] = fnum(c.shards[s.key], 0, 1000) or 0 end
  end
  out.brooch = fnum(c.brooch, 0, 1000) or 0
  out.owls = fnum(c.owls, 0, 100000) or 0
  local l = c.lock
  if type(l) == "table" and fnum(l.resetAt, 0, 1e10) then
    out.lock = { id = fnum(l.id, 0, 1e12), resetAt = l.resetAt, killed = fnum(l.killed, 0, 100) or 0, total = fnum(l.total, 0, 100) or 0, bosses = {} }
  end
  out.seen = fnum(c.seen, 0, 1e10) or 0
  out.paused = c.paused == true or nil
  return out
end
function L.Clean(d)
  if type(d) ~= "table" then d = {} end
  local out = { target = 6, tooltip = true, chars = {}, window = {} }
  local t = fnum(d.target, 4, 8)
  if t and L.BANDS[t] then out.target = t end
  for _, r in ipairs(L.ROLES) do if d.role == r then out.role = r end end
  if d.tooltip == false then out.tooltip = false end
  out.owlValue = fnum(d.owlValue, 1, 100000)
  if type(d.reforgedAt) == "table" and fnum(d.reforgedAt.reaction, 1, 8) and fnum(d.reforgedAt.value, -50000, 50000) then
    out.reforgedAt = { reaction = d.reforgedAt.reaction, value = d.reforgedAt.value }
  end
  if type(d.window) == "table" then out.window = copy(d.window) end
  if type(d.chars) == "table" then
    for k, c in pairs(d.chars) do
      if type(k) == "string" and k ~= "" and #k <= 100 then out.chars[k] = cleanChar(c) end
    end
  end
  return out
end

-- /watchersledger always; the short /ledger and /watchers only when nothing else uses them.
function L.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= L.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "WATCHERSLEDGER" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end
L.CMD = "/watchersledger"
local function claimSlash()
  SLASH_WATCHERSLEDGER1 = "/watchersledger"
  L.CMD = "/watchersledger"
  local n = 1
  for _, short in ipairs({ "/ledger", "/watchers" }) do
    if L.SlashFree(short) then
      n = n + 1; _G["SLASH_WATCHERSLEDGER" .. n] = short
      if L.CMD == "/watchersledger" then L.CMD = short end
    end
  end
  for i = n + 1, 3 do _G["SLASH_WATCHERSLEDGER" .. i] = nil end
end

-- Events ------------------------------------------------------------------------------------
function L.Changed() if L.Refresh then L.Refresh() end end

local f = CreateFrame("Frame")
L.eventFrame = f
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("UPDATE_FACTION")
-- Owls sold, mailed or traded away are not "used": their rep value is not learned then.
for _, e in ipairs({ "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "TRADE_SHOW", "TRADE_CLOSED" }) do f:RegisterEvent(e) end
f:RegisterEvent("BAG_UPDATE_DELAYED")
f:RegisterEvent("UPDATE_INSTANCE_INFO")
f:RegisterEvent("BOSS_KILL")
f:RegisterEvent("ENCOUNTER_END")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("PLAYER_REGEN_ENABLED")
f:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= "WatchersLedger" then return end
    WatchersLedgerDB = L.Clean(WatchersLedgerDB)
    db = WatchersLedgerDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = copy(v) end end
    L.db = db
    claimSlash()
    local reg = api(C_ChatInfo, "RegisterAddonMessagePrefix")
    if reg then reg(L.PREFIX) end
    hookTooltips()
    if L.CreateUI then L.CreateUI() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    me = fullName()
    db.chars[me] = db.chars[me] or newChar()
    char = db.chars[me]
    L.char = char
    local _, class = UnitClass("player")
    char.class = class
    char.seen = time()
    L.UpdateRep()
    L.ScanItems()
    if RequestRaidInfo then RequestRaidInfo() end
    L.Broadcast(true)
    L.Query()
  elseif event == "MERCHANT_SHOW" or event == "MAIL_SHOW" or event == "TRADE_SHOW" then
    L.busy = true
  elseif event == "MERCHANT_CLOSED" or event == "MAIL_CLOSED" or event == "TRADE_CLOSED" then
    L.busy = nil
  elseif event == "UPDATE_FACTION" then
    L.UpdateRep()
    L.Broadcast()
  elseif event == "BAG_UPDATE_DELAYED" then
    L.ScanItems()
    L.Broadcast()
  elseif event == "UPDATE_INSTANCE_INFO" then
    L.ScanLockouts()
    L.Broadcast()
  elseif event == "BOSS_KILL" or event == "ENCOUNTER_END" then
    if RequestRaidInfo then RequestRaidInfo() end
  elseif event == "GROUP_ROSTER_UPDATE" then
    -- forget people who left
    local present = {}
    for _, u in ipairs(groupUnits()) do local n = UnitName(u); if n and not secret(n) then present[n] = true end end
    for n in pairs(group) do if not present[n] then group[n] = nil end end
    L.Broadcast()
    L.Changed()
  elseif event == "CHAT_MSG_ADDON" then
    L.OnAddonMessage(...)
  elseif event == "PLAYER_REGEN_ENABLED" then
    if pendingBroadcast then L.Broadcast(true) end
  end
end)

-- Slash commands ----------------------------------------------------------------------------
local function help()
  local c = L.CMD
  say(c .. " opens the window. Commands:")
  say("  " .. c .. " group | alts | you  - open a tab")
  say("  " .. c .. " target honored      - standing the door needs (neutral, friendly, honored, revered, exalted)")
  say("  " .. c .. " role tank           - ring type to show (melee, caster, healer, tank)")
  say("  " .. c .. " report              - post the group summary to party or raid chat")
  say("  " .. c .. " sync                - ask the group for fresh data")
  say("  " .. c .. " tooltip             - turn tooltip lines on or off")
  say("  " .. c .. " off | on             - pause or resume on this character (no tooltip lines or group messages)")
  say("  " .. c .. " forget Name-Realm   - remove a character from the alt list")
end

function L.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if (cmd == "off" or cmd == "pause" or cmd == "on" or cmd == "resume") and not char then say("Not ready yet, try again in a moment."); return end
  if cmd == "off" or cmd == "pause" then
    char.paused = true
    local w = L.Frame and L.Frame()
    if w and w:IsShown() then w:Hide() end
    say("Paused on this character. " .. L.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    char.paused = nil; say("Resumed."); L.Broadcast(true)
  elseif cmd == "" then
    if L.Paused() then say("paused – " .. L.CMD .. " on to resume") end
    if L.Toggle then L.Toggle() end
  elseif cmd == "you" or cmd == "group" or cmd == "alts" then if L.Show then L.Show(cmd) end
  elseif cmd == "target" then
    local r = L.STANDING_KEYS[rest:lower()]
    if not r then say("Unknown standing. Use neutral, friendly, honored, revered or exalted."); return end
    db.target = r
    say("Door target: " .. L.StandingName(r) .. ".")
    L.Changed()
  elseif cmd == "role" then
    rest = rest:lower()
    local okRole = false
    for _, r in ipairs(L.ROLES) do if r == rest then okRole = true end end
    if not okRole then say("Roles: melee, caster, healer, tank."); return end
    db.role = rest
    say("Ring type: " .. rest .. ".")
    L.Changed()
  elseif cmd == "report" then L.Report()
  elseif cmd == "sync" then L.Query(); L.Broadcast(true); say("Asked the group for fresh data.")
  elseif cmd == "tooltip" then db.tooltip = not db.tooltip; say("Tooltip lines " .. (db.tooltip and "on." or "off."))
  elseif cmd == "forget" then
    if db.chars[rest] and rest ~= me then db.chars[rest] = nil; say("Removed " .. rest .. "."); L.Changed()
    else say("No such character (use Name-Realm), or it is the one you are playing.") end
  else help() end
end

SLASH_WATCHERSLEDGER1 = "/watchersledger"
SlashCmdList.WATCHERSLEDGER = L.Slash
