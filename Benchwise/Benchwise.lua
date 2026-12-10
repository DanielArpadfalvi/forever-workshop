-- Benchwise: who sits tonight? A fair, explained bench rotation for Forever's fixed-size raids
-- (Barrow Deeps 10, Hyjal Summit 20, Onyxia's Lair 40).
-- The raid leader collects tonight's pool (the group, online level-60 guild members, typed names),
-- Benchwise picks who plays and who sits from the history of earlier nights: whoever sat last time
-- plays first, sitting is shared evenly, tank and healer spots are filled first, and every decision
-- comes with a reason. Nothing is recorded until the leader confirms the night, and nothing is sent
-- without a click (whispers to the sitters, a group or guild announcement, invites).

local B = {}
_G.Benchwise = B
B.VERSION = "0.1.2"
B.PREFIX = "BENCHWISE"
B.MAX_LEVEL = 60          -- Forever's level cap (GetMaxPlayerLevel reports the engine's 80)
B.KEEP_NIGHTS = 60        -- nights kept per ledger
B.QUERY_TIME = 30         -- seconds a lockout check waits for answers
B.ARM_TIME = 8            -- seconds a two-click button stays armed
B.WHISPER_BATCH = 15      -- whispers per click
B.REPLY_GAP = 10          -- seconds between two lockout answers to the same asker

B.RAIDS = {
  barrow = { key = "barrow", name = "The Barrow Deeps", short = "Barrow Deeps", size = 10, comp = { tank = 2, heal = 3 }, match = "barrow deeps" },
  hyjal  = { key = "hyjal",  name = "Hyjal Summit",     short = "Hyjal",        size = 20, comp = { tank = 3, heal = 5 }, match = "hyjal summit" },
  onyxia = { key = "onyxia", name = "Onyxia's Lair",    short = "Onyxia",       size = 40, comp = { tank = 4, heal = 10 }, match = "onyxia" },
  custom = { key = "custom", name = "Custom raid",      short = "Raid",         size = 20, comp = { tank = 3, heal = 5 } },
}
B.RAID_ORDER = { "barrow", "hyjal", "onyxia", "custom" }
B.ROLES = { "tank", "heal", "dps" }
-- A class that can only deal damage needs no confirmation; the others are a guess until the leader sets them.
B.CLASS_ROLE = { HUNTER = "dps", ROGUE = "dps", MAGE = "dps", WARLOCK = "dps",
  PRIEST = "heal", DRUID = "heal", PALADIN = "heal", SHAMAN = "heal", WARRIOR = "dps" }
B.PURE_DPS = { HUNTER = true, ROGUE = true, MAGE = true, WARLOCK = true }
local ASSIGNED = { TANK = "tank", HEALER = "heal", DAMAGER = "dps" }

local DEFAULTS = {
  raid = "hyjal",
  custom = { size = 20, tank = 3, heal = 5, name = "Custom raid" },
  ledgers = {},          -- [key] = { players = { [name] = { role, class } }, nights = { night... }, seq = n }
  remind = true,         -- one line when you enter the raid with a plan that is not confirmed
  window = {},
}

local db
local session            -- see B.NewSession
local pending = {}       -- armed two-click actions and the running lockout check: { confirm = t, undo = t, query = {...} }
local lastAnswer = {}    -- [asker] = GetTime() of our last lockout answer
local statsCache         -- [ledgerKey] = { [name] = stats }
local queue = {}         -- lines held back during combat

-- Small helpers ------------------------------------------------------------------------------
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local function plain(v) if v == nil or isSecret(v) then return nil end return v end
B.plain = plain
local function now() return GetTime() end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

local function say(msg)
  if inCombat() then queue[#queue + 1] = msg; return end
  DEFAULT_CHAT_FRAME:AddMessage("|cff9fc5e8Benchwise:|r " .. msg)
end
B.say = say

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

-- /bench off pauses Benchwise on this character: no events, no lines, no answers, the window closes.
local function paused() return BenchwiseCharDB and BenchwiseCharDB.paused and true or false end
B.IsPaused = paused

-- API that moved between client generations (modern first) -----------------------------------
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function InGroup() return IsInGroup and IsInGroup() and true or false end
local function InRaid() return IsInRaid and IsInRaid() and true or false end
local function InInstanceGroup()
  return IsInGroup and IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) and true or false
end
local function ChatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local okk, locked = pcall(f)
  return okk and locked == true
end
local function CanInvite()
  if not InGroup() then return true end
  local lead = UnitIsGroupLeader and UnitIsGroupLeader("player")
  local assist = InRaid() and UnitIsGroupAssistant and UnitIsGroupAssistant("player")
  return (lead or assist) and true or false
end
B.CanInvite = CanInvite

-- Sends one chat line. Only ever called from a click. Returns true when it went out.
function B.Send(text, kind, target)
  if inCombat() then
    say("not in combat; nothing was sent. Click again after the fight.")
    return false, "combat"
  end
  if ChatLocked() then
    say("chat is locked right now (boss encounter); nothing was sent. Try again after the fight.")
    return false, "lockdown"
  end
  if (kind == "RAID" or kind == "PARTY") and InInstanceGroup() then kind = "INSTANCE_CHAT" end
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not f then return false, "noapi" end
  local okk = pcall(f, text, kind, nil, target)
  if not okk then return false, "error" end
  return true
end

local function SendAddon(msg, kind, target)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f then return false end
  -- 12.x returns Enum.SendAddonMessageResult (0 = success; throttle, lockdown, not in guild... are not);
  -- older clients return a boolean or nothing
  local okk, r = pcall(f, B.PREFIX, msg, kind, target)
  return okk and (r == nil or r == true or r == 0)
end

-- Names ------------------------------------------------------------------------------------------
function B.Norm(name)
  name = plain(name)
  if type(name) ~= "string" or name == "" then return nil end
  if Ambiguate then
    local okk, short = pcall(Ambiguate, name, "none")
    if okk and type(short) == "string" and short ~= "" then return short end
  end
  return name
end

-- string.upper/lower only know ASCII; names may use accented letters (a typed lower-case a-acute must
-- become the capital A-acute the game writes).
-- Latin-1 (U+00C0-U+00FE) and the even/odd pairs of Latin Extended-A (U+0100-U+012F, U+014A-U+0177).
local function cp2(a, b) return (a - 192) * 64 + (b - 128) end
local function enc2(cp) return string.char(192 + math.floor(cp / 64), 128 + cp % 64) end
local function caseShift(cp, up)
  if cp >= 0xC0 and cp <= 0xFE and cp ~= 0xD7 and cp ~= 0xF7 and cp ~= 0xDF then
    if up and cp >= 0xE0 then return cp - 32 end
    if not up and cp < 0xE0 then return cp + 32 end
  elseif (cp >= 0x100 and cp <= 0x12F) or (cp >= 0x14A and cp <= 0x177) then
    if up and cp % 2 == 1 then return cp - 1 end
    if not up and cp % 2 == 0 then return cp + 1 end
  end
  return cp
end
local function utf8Case(s, up)
  s = up and s:upper() or s:lower()
  return (s:gsub("([\195-\197])([\128-\191])", function(a, b) return enc2(caseShift(cp2(a:byte(), b:byte()), up)) end))
end
local function utf8Upper(s) return utf8Case(s, true) end
local function utf8Lower(s) return utf8Case(s, false) end

-- A typed name ("bob", "BOB-Realm") written the way the game writes it ("Bob").
function B.TypedName(name)
  if type(name) ~= "string" then return nil end
  name = name:match("^%s*(.-)%s*$")
  if name == "" then return nil end
  local base, realm = name:match("^([^%-]+)(%-%S+)$")
  base = base or name
  -- character names have no spaces, digits or punctuation (a realm after "-" may)
  if base:find("[%s%d%p]") then return nil end
  local first, rest = base:match("^([%z\1-\127\194-\244][\128-\191]*)(.*)$")
  if not first then return nil end
  return B.Norm(utf8Upper(first) .. utf8Lower(rest) .. (realm or ""))
end

-- Raids --------------------------------------------------------------------------------------------
function B.RaidDef(key)
  key = key or (session and session.raid) or (db and db.raid) or "hyjal"
  if key == "custom" and db then
    local c = db.custom
    return { key = "custom", name = c.name or "Custom raid", short = c.name or "Raid", size = c.size, comp = { tank = c.tank, heal = c.heal } }
  end
  return B.RAIDS[key] or B.RAIDS.hyjal
end

function B.RaidKey(word)
  word = (word or ""):lower():gsub("[%s'%-]", "")
  if word == "" then return nil end
  if word == "bd" or word:find("^barrow") then return "barrow" end
  if word:find("^hyj") then return "hyjal" end
  if word == "ony" or word:find("^onyx") then return "onyxia" end
  if word == "custom" then return "custom" end
  return nil
end

-- Ledgers: one per guild (or a name you choose), shared by your characters ------------------------
function B.LedgerKey()
  local chosen = BenchwiseCharDB and BenchwiseCharDB.ledger
  if chosen and chosen ~= "" then return chosen end
  local g = GetGuildInfo and plain((GetGuildInfo("player")))
  if type(g) == "string" and g ~= "" then return g end
  return "Default"
end

function B.Ledger(key)
  key = key or B.LedgerKey()
  local l = db.ledgers[key]
  if not l then
    l = { players = {}, nights = {}, seq = 0 }
    db.ledgers[key] = l
  end
  l.players = l.players or {}
  l.nights = l.nights or {}
  l.seq = l.seq or 0
  return l, key
end

local function invalidate() statsCache = nil end
B.Invalidate = invalidate

-- History per player, derived from the confirmed nights so it can never drift:
-- played, sat, streak (sits in a row on the nights they were there), lastSat, lastPlayed, nights.
-- skip: a night id left out (tonight's own recorded night, see B.RotationStats).
function B.AllStats(key, skip)
  local l, k = B.Ledger(key)
  statsCache = statsCache or {}
  if skip then k = k .. "\0" .. tostring(skip) end
  if statsCache[k] then return statsCache[k] end
  local out = {}
  local nights = {}
  for _, n in ipairs(l.nights) do if skip == nil or n.id ~= skip then nights[#nights + 1] = n end end
  table.sort(nights, function(a, b)
    if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) < (b.at or 0) end
    return (a.n or 0) < (b.n or 0)
  end)
  local function rec(name)
    local s = out[name]
    if not s then s = { played = 0, sat = 0, streak = 0, nights = 0 }; out[name] = s end
    return s
  end
  for _, n in ipairs(nights) do
    for _, name in ipairs(n.played or {}) do
      local s = rec(name); s.played = s.played + 1; s.nights = s.nights + 1; s.streak = 0; s.lastPlayed = n.at
    end
    for _, name in ipairs(n.sat or {}) do
      local s = rec(name); s.sat = s.sat + 1; s.nights = s.nights + 1; s.streak = s.streak + 1; s.lastSat = n.at
    end
  end
  statsCache[k] = out
  return out
end

local EMPTY_STATS = { played = 0, sat = 0, streak = 0, nights = 0 }
function B.Stats(name, key)
  return B.AllStats(key)[name] or EMPTY_STATS
end

-- The history tonight's plan is built from: the ledger without tonight's own recorded night, so confirming
-- (or re-recording) does not make tonight's sitters "owed" and flip the plan that was just recorded.
function B.RotationStats(name)
  return B.AllStats(nil, session and session.confirmed)[name] or EMPTY_STATS
end

-- Roles -------------------------------------------------------------------------------------------
-- Saved by the leader > the group role the player set > a class guess (marked as a guess).
function B.ResolveRole(name, class, assigned)
  local l = B.Ledger()
  local p = l.players[name]
  if p and p.role then return p.role, false end
  local a = ASSIGNED[assigned or ""]
  if a then return a, false end
  local r = class and B.CLASS_ROLE[class]
  if r then return r, not B.PURE_DPS[class] end
  return "dps", true
end

function B.SetRole(name, role)
  if not session or not session.pool[name] then return false end
  if role ~= "tank" and role ~= "heal" and role ~= "dps" then return false end
  local e = session.pool[name]
  e.role, e.guess = role, false
  local l = B.Ledger()
  l.players[name] = l.players[name] or {}
  l.players[name].role = role
  l.players[name].class = l.players[name].class or e.class
  B.Changed()
  return true
end

function B.CycleRole(name)
  local e = session and session.pool[name]
  if not e then return false end
  local nxt = { tank = "heal", heal = "dps", dps = "tank" }
  return B.SetRole(name, e.guess and e.role or nxt[e.role] or "dps")
end

-- Tonight's pool ------------------------------------------------------------------------------------
function B.Session() return session end

function B.NewSession(raidKey)
  raidKey = raidKey or db.raid
  if not B.RAIDS[raidKey] then raidKey = "hyjal" end
  db.raid = raidKey
  B.CancelPending()
  session = { raid = raidKey, pool = {}, order = {}, started = time(), whispered = {}, seed = (date and date("%Y-%m-%d") or "") }
  B.ScanGroup()
  B.Changed()
  return session
end

function B.SetRaid(raidKey)
  if not B.RAIDS[raidKey] then return false end
  db.raid = raidKey
  if not session then B.NewSession(raidKey) return true end
  if session.raid ~= raidKey then
    session.raid = raidKey
    for _, e in pairs(session.pool) do e.lock = nil end   -- lockouts belong to the old raid
    pending.query = nil
    session.confirmed = nil
  end
  B.Changed()
  return true
end

local function addEntry(name, class, src, assigned)
  name = B.Norm(name)
  if not name then return nil end
  local e = session.pool[name]
  if not e then
    local role, guess = B.ResolveRole(name, class, assigned)
    e = { name = name, class = class, role = role, guess = guess, src = src, added = #session.order + 1 }
    session.pool[name] = e
    session.order[#session.order + 1] = name
    local l = B.Ledger()
    if class and l.players[name] then l.players[name].class = class end
  else
    if class and not e.class then e.class = class end
    if e.guess then
      local role, guess = B.ResolveRole(name, e.class, assigned)
      e.role, e.guess = role, guess
    end
    if src == "group" then e.src = "group" end
  end
  return e
end

-- Everybody in your party or raid joins the pool (nobody is removed when they leave the group).
function B.ScanGroup()
  if not session then return 0 end
  local n = 0
  local me = B.Norm(UnitName and UnitName("player"))
  if me then
    local _, class = UnitClass("player")
    if addEntry(me, plain(class), "group", plain(UnitGroupRolesAssigned and UnitGroupRolesAssigned("player"))) then n = n + 1 end
  end
  if InRaid() then
    for i = 1, (GetNumGroupMembers() or 0) do
      local name, _, _, _, _, class = GetRaidRosterInfo(i)
      name, class = plain(name), plain(class)
      local unit = "raid" .. i
      if name and addEntry(name, class, "group", plain(UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit))) then n = n + 1 end
    end
  elseif InGroup() then
    for i = 1, (GetNumSubgroupMembers and GetNumSubgroupMembers() or 0) do
      local unit = "party" .. i
      local name = plain(UnitName(unit))
      local _, class = UnitClass(unit)
      if name and addEntry(name, plain(class), "group", plain(UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit))) then n = n + 1 end
    end
  end
  return n
end

-- Online guild members at the level cap join the pool. Returns how many were added now.
function B.ScanGuild()
  if not session then return 0 end
  local num = GetNumGuildMembers and GetNumGuildMembers() or 0
  num = plain(num) or 0
  local added = 0
  for i = 1, num do
    local name, _, _, level, _, _, _, _, online, _, class = GetGuildRosterInfo(i)
    name, level, class = plain(name), plain(level), plain(class)
    if name and online == true and type(level) == "number" and level >= B.MAX_LEVEL then
      local short = B.Norm(name)
      if short and not session.pool[short] then
        if addEntry(short, class, "guild") then added = added + 1 end
      end
    end
  end
  B.Changed()
  return added
end

function B.RequestGuild()
  local f = api(C_GuildInfo, "GuildRoster")
  if f then pcall(f) end
end

function B.Add(name, role)
  if not session then B.NewSession() end
  local typed = B.TypedName(name)
  if not typed then return nil end
  local l = B.Ledger()
  local class = l.players[typed] and l.players[typed].class
  local e = addEntry(typed, class, "manual")
  if e and role then B.SetRole(typed, role) end
  B.Changed()
  return e
end

function B.Remove(name)
  if not session or not session.pool[name] then return false end
  session.pool[name] = nil
  for i = #session.order, 1, -1 do if session.order[i] == name then table.remove(session.order, i) end end
  B.Changed()
  return true
end

-- Flags for tonight: core (always plays), offer (volunteers to sit), away (not here tonight),
-- force = "play" | "sit" (the leader's call).
function B.Toggle(name, flag)
  local e = session and session.pool[name]
  if not e then return nil end
  if flag == "core" or flag == "offer" or flag == "away" then
    e[flag] = not e[flag] or nil
    if flag == "core" and e.core then e.offer = nil end
    if flag == "offer" and e.offer then e.core = nil end
    B.Changed()
    return e[flag] and true or false
  end
  return nil
end

function B.Force(name, how)
  local e = session and session.pool[name]
  if not e then return false end
  if how ~= "play" and how ~= "sit" then how = nil end
  e.force = how
  B.Changed()
  return true
end

-- Cycles the leader's call: automatic -> plays -> sits -> automatic.
function B.CycleForce(name)
  local e = session and session.pool[name]
  if not e then return nil end
  local nxt = { [""] = "play", play = "sit", sit = "" }
  local v = nxt[e.force or ""]
  B.Force(name, v ~= "" and v or nil)
  return e.force
end

-- The rotation ----------------------------------------------------------------------------------------
local function hash(s)
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
  return h
end
B.Hash = hash

-- True when a plays before b. Owed players (sat last time they came) first, then whoever sat the larger
-- share of their nights, then whoever came more often, then a tie-break that changes every day.
function B.Before(a, b, seed)
  if (a.core and 1 or 0) ~= (b.core and 1 or 0) then return a.core and true or false end
  if (a.offer and 1 or 0) ~= (b.offer and 1 or 0) then return b.offer and true or false end
  local sa, sb = B.RotationStats(a.name), B.RotationStats(b.name)
  if sa.streak ~= sb.streak then return sa.streak > sb.streak end
  -- sat share: sa.sat / sa.nights vs sb.sat / sb.nights, without dividing
  local lhs, rhs = sa.sat * sb.nights, sb.sat * sa.nights
  if lhs ~= rhs then return lhs > rhs end
  if sa.nights ~= sb.nights then return sa.nights > sb.nights end
  local ha, hb = hash((seed or "") .. a.name), hash((seed or "") .. b.name)
  if ha ~= hb then return ha < hb end
  return a.name < b.name
end

local ROLE_WORD = { tank = "tank", heal = "healer", dps = "dps" }
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
B.Plural = plural

local function lockBlocks(e, raid)
  local l = e.lock
  return l and l.raid == raid.key and l.blocked == true
end

-- Builds tonight's plan. Returns { play = {names}, sit = {names}, out = {names}, reason = {[name] = text},
-- counts = {tank, heal, dps}, short = {tank = n, heal = n, total = n}, nextUp = {names}, size }.
function B.Plan()
  if not session then return nil end
  local raid = B.RaidDef()
  local size, comp = raid.size, raid.comp
  local seed = (session.seed or "") .. raid.key
  local plan = { play = {}, sit = {}, out = {}, reason = {}, counts = { tank = 0, heal = 0, dps = 0 }, short = {}, nextUp = {}, size = size, raid = raid.key }
  local cands, chosen = {}, {}
  for _, name in ipairs(session.order) do
    local e = session.pool[name]
    if e then
      if e.away then
        plan.out[#plan.out + 1] = name; plan.reason[name] = "not here tonight"
      elseif lockBlocks(e, raid) then
        plan.out[#plan.out + 1] = name; plan.reason[name] = "saved to another " .. raid.short .. " ID"
      else
        cands[#cands + 1] = e
      end
    end
  end
  table.sort(cands, function(a, b) return B.Before(a, b, seed) end)

  local function take(e, why)
    if chosen[e.name] or #plan.play >= size then return false end
    chosen[e.name] = true
    plan.play[#plan.play + 1] = e.name
    plan.counts[e.role] = (plan.counts[e.role] or 0) + 1
    plan.reason[e.name] = why
    return true
  end
  local function why(e)
    local s = B.RotationStats(e.name)
    if s.streak > 0 then return "sat last time" end
    if e.offer then return "needed (offered to sit)" end
    if s.nights == 0 then return "first night in the rotation" end
    return ("rotation: sat %d of %d"):format(s.sat, s.nights)
  end
  -- a planned number of tanks or healers is also the most that play while others wait; 0 means no plan
  local function full(role)
    if role ~= "tank" and role ~= "heal" then return false end
    local want = comp[role] or 0
    return want > 0 and plan.counts[role] >= want
  end
  -- 1. the leader's calls, then the core
  for _, e in ipairs(cands) do if e.force == "play" then take(e, "leader's call") end end
  for _, e in ipairs(cands) do if e.core and e.force ~= "sit" then take(e, "core") end end
  -- 2. tank and healer minimums, in rotation order
  for _, role in ipairs({ "tank", "heal" }) do
    for _, e in ipairs(cands) do
      if plan.counts[role] >= (comp[role] or 0) then break end
      if e.role == role and e.force ~= "sit" and not chosen[e.name] then
        local s = B.RotationStats(e.name)
        take(e, s.streak > 0 and "sat last time" or ("needed as " .. ROLE_WORD[role]))
      end
    end
  end
  -- 3. the rest in rotation order; tank and healer spots stay at the planned number
  local skipped = {}
  for _, e in ipairs(cands) do
    if not chosen[e.name] and e.force ~= "sit" then
      if full(e.role) then
        skipped[#skipped + 1] = e
      else
        take(e, why(e))
      end
    end
  end
  -- 4. not enough damage dealers: extra tanks and healers fill the open spots
  for _, e in ipairs(skipped) do
    if #plan.play >= size then break end
    take(e, why(e) .. ", fills an open spot")
  end
  -- everyone else sits, with the reason
  for _, e in ipairs(cands) do
    if not chosen[e.name] then
      plan.sit[#plan.sit + 1] = e.name
      local s = B.RotationStats(e.name)
      local r
      if e.force == "sit" then r = "leader's call"
      elseif e.offer then r = "offered to sit"
      elseif full(e.role) then
        r = ("%s spots full (%d/%d)"):format(ROLE_WORD[e.role], plan.counts[e.role], comp[e.role])
      elseif s.nights == 0 then r = "new to the rotation"
      else r = ("played %d of %d, others are owed"):format(s.played, s.nights) end
      plan.reason[e.name] = r
      if e.force ~= "sit" then plan.nextUp[#plan.nextUp + 1] = e.name end
    end
  end
  for _, role in ipairs({ "tank", "heal" }) do
    local miss = (comp[role] or 0) - plan.counts[role]
    if miss > 0 then plan.short[role] = miss end
  end
  if #plan.play < size then plan.short.total = size - #plan.play end
  return plan
end

-- Two full groups when the pool is big enough ("enough for two Barrow Deeps"). Tanks and healers are dealt
-- alternately, then everyone else in rotation order. Returns { {names}, {names}, sit = {names} } or nil.
function B.Split()
  if not session then return nil end
  local raid = B.RaidDef()
  local seed = (session.seed or "") .. raid.key
  local cands = {}
  for _, name in ipairs(session.order) do
    local e = session.pool[name]
    if e and not e.away and not lockBlocks(e, raid) and e.force ~= "sit" then cands[#cands + 1] = e end
  end
  if #cands < raid.size * 2 then return nil end
  table.sort(cands, function(a, b) return B.Before(a, b, seed) end)
  local teams = { {}, {}, sit = {} }
  local counts = { { tank = 0, heal = 0, dps = 0 }, { tank = 0, heal = 0, dps = 0 } }
  local used = {}
  local function put(t, e) teams[t][#teams[t] + 1] = e.name; counts[t][e.role] = counts[t][e.role] + 1; used[e.name] = true end
  for _, role in ipairs({ "tank", "heal" }) do
    local turn = 1
    for _, e in ipairs(cands) do
      if e.role == role and not used[e.name] then
        local t = (counts[turn][role] < raid.comp[role]) and turn or (turn == 1 and 2 or 1)
        if counts[t][role] < raid.comp[role] then put(t, e); turn = (t == 1) and 2 or 1 end
      end
    end
  end
  for _, e in ipairs(cands) do
    if not used[e.name] then
      local t = (#teams[1] <= #teams[2]) and 1 or 2
      if #teams[t] < raid.size then put(t, e)
      elseif #teams[3 - t] < raid.size then put(3 - t, e)
      else teams.sit[#teams.sit + 1] = e.name end
    end
  end
  teams.counts = counts
  return teams
end

-- A player who did not show up or had to leave: marks them away and returns who takes the spot.
function B.Swap(name)
  local e = session and session.pool[name]
  if not e then return nil, "unknown" end
  local before = B.Plan()
  local wasIn = false
  for _, n in ipairs(before.play) do if n == name then wasIn = true end end
  e.away = true
  local after = B.Plan()
  B.Changed()
  if not wasIn then return nil, "notplaying" end
  local had = {}
  for _, n in ipairs(before.play) do had[n] = true end
  for _, n in ipairs(after.play) do if not had[n] then return n end end
  return nil, "nobody"
end

-- Lockouts ------------------------------------------------------------------------------------------------
-- Your own save for a raid: id (0 when not saved), bosses killed, bosses total.
function B.MyLockout(raidKey)
  local raid = B.RAIDS[raidKey]
  if not raid or not raid.match then return 0, 0, 0 end
  local num = GetNumSavedInstances and plain(GetNumSavedInstances()) or 0
  for i = 1, num do
    local name, id, reset, _, locked, extended, _, isRaid, _, _, total, killed = GetSavedInstanceInfo(i)
    name, id, reset, locked, extended, total, killed = plain(name), plain(id), plain(reset), plain(locked), plain(extended), plain(total), plain(killed)
    -- an extended lockout binds you just like a locked one
    if type(name) == "string" and name:lower():find(raid.match, 1, true) and (locked or extended) and (type(reset) ~= "number" or reset > 0) then
      return tonumber(id) or 0, tonumber(killed) or 0, tonumber(total) or 0
    end
  end
  return 0, 0, 0
end

-- Asks every Benchwise user in the group and the guild for their save (only on a click).
function B.AskLockouts()
  if not session then return 0, "nosession" end
  local raid = B.RaidDef()
  if not raid.match then return 0, "custom" end
  if RequestRaidInfo then pcall(RequestRaidInfo) end
  local sent = 0
  local msg = "Q;" .. raid.key
  if InGroup() then
    if SendAddon(msg, InInstanceGroup() and "INSTANCE_CHAT" or (InRaid() and "RAID" or "PARTY")) then sent = sent + 1 end
  end
  if IsInGuild and IsInGuild() then
    if SendAddon(msg, "GUILD") then sent = sent + 1 end
  end
  pending.query = { raid = raid.key, at = now(), answers = 0 }
  local myId, myKilled, myTotal = B.MyLockout(raid.key)
  session.myLock = { id = myId, killed = myKilled, total = myTotal, raid = raid.key }
  B.Changed()
  return sent
end

B.NO_ASK_TEXT = "the save question could not go out (no group or guild, or addon messages are blocked right now); only your own save is known."
function B.QueryPending() return pending.query end

-- A number field of an answer from another player: digits only, short; anything else reads as 0.
local function answerNumber(s)
  if type(s) ~= "string" or #s > 20 or not s:match("^%d+$") then return 0 end
  return tonumber(s) or 0
end
B.AnswerNumber = answerNumber
-- Questions only count when they come over the group or the guild (never a whisper from a stranger).
local ASK_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true, GUILD = true }

-- True when someone saved to this raid cannot join our run.
function B.LockBlocks(theirId, theirKilled, myId)
  if not theirId or theirId == 0 or (theirKilled or 0) == 0 then return false end
  return theirId ~= (myId or 0)
end

function B.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= B.PREFIX or hasSecret(prefix, msg, channel, sender) or type(msg) ~= "string" then return end
  local who = B.Norm(sender)
  if not who then return end
  local me = B.Norm(UnitName and UnitName("player"))
  local kind, raidKey, a, b, c = strsplit(";", msg)
  if kind == "Q" and B.RAIDS[raidKey or ""] then
    if who == me or not ASK_CHANNELS[channel] then return end
    local t = now()
    if lastAnswer[who] and t - lastAnswer[who] < B.REPLY_GAP then return end
    lastAnswer[who] = t
    local id, killed, total = B.MyLockout(raidKey)
    SendAddon(("L;%s;%d;%d;%d"):format(raidKey, id, killed, total), "WHISPER", sender)
  elseif kind == "L" then
    local q = pending.query
    if not session or not q or q.raid ~= raidKey then return end
    local e = session.pool[who]
    if not e then return end
    local id, killed, total = answerNumber(a), answerNumber(b), answerNumber(c)
    local mine = session.myLock and session.myLock.id or 0
    e.lock = { raid = raidKey, id = id, killed = killed, total = total, blocked = B.LockBlocks(id, killed, mine) }
    -- a player who answers again replaces their answer but is counted once
    q.from = q.from or {}
    if not q.from[who] then q.from[who] = true; q.answers = q.answers + 1 end
    B.Changed()
  end
end

-- Ends a lockout check that ran out of time and says how many answered.
function B.Tick()
  local q = pending.query
  if q and now() - q.at >= B.QUERY_TIME then
    pending.query = nil
    if not paused() then
      local blocked = 0
      if session then for _, e in pairs(session.pool) do if lockBlocks(e, B.RaidDef()) then blocked = blocked + 1 end end end
      say(("lockout check done: %s answered, %s saved to another ID. Players without Benchwise could not answer.")
        :format(plural(q.answers, "player"), plural(blocked, "player")))
    end
    B.Changed()
  end
  for k, t in pairs({ confirm = pending.confirm, undo = pending.undo }) do
    if now() - t >= B.ARM_TIME then pending[k] = nil; B.Changed() end
  end
end

-- Clears every armed button and the running lockout check (closing the window, Esc, /bench cancel).
function B.CancelPending()
  local had = pending.confirm or pending.undo or pending.query
  pending.confirm, pending.undo, pending.query = nil, nil, nil
  if had and B.Refresh then B.Refresh() end
  return had and true or false
end

function B.Armed(what) return pending[what] ~= nil end

-- Click actions -------------------------------------------------------------------------------------------
local function groupChannel()
  if InRaid() then return "RAID" end
  if InGroup() then return "PARTY" end
  return nil
end

function B.SitWhisperText(name, plan)
  local raid = B.RaidDef()
  local r = plan.reason[name] or ""
  if r == "offered to sit" then
    return ("Thanks for offering to sit out %s tonight, %s. You are first in next time."):format(raid.name, name)
  end
  return ("Hi %s, you are sitting out %s tonight (%s). You are first in next time; stay close in case a spot opens."):format(name, raid.name, r)
end

function B.InWhisperText(name)
  return ("Good news, %s: a spot opened in %s tonight. You are in!"):format(name, B.RaidDef().name)
end

-- Whispers the sitters (and anyone who got a spot after being told they sit). Only on a click.
function B.WhisperSitters()
  if not session then return 0, "nosession" end
  local plan = B.Plan()
  local sent, left = 0, 0
  local me = B.Norm(UnitName and UnitName("player"))
  local todo = {}
  for _, name in ipairs(plan.sit) do if name ~= me and session.whispered[name] ~= "sit" then todo[#todo + 1] = { name, "sit" } end end
  for _, name in ipairs(plan.play) do if session.whispered[name] == "sit" then todo[#todo + 1] = { name, "in" } end end
  for _, t in ipairs(todo) do
    if sent >= B.WHISPER_BATCH then left = left + 1
    else
      local text = t[2] == "sit" and B.SitWhisperText(t[1], plan) or B.InWhisperText(t[1])
      local okk, why = B.Send(text, "WHISPER", t[1])
      if not okk then if why == "lockdown" or why == "combat" then return sent, why end
      else sent = sent + 1; session.whispered[t[1]] = t[2] end
    end
  end
  return sent, left > 0 and left or nil
end

-- The announcement lines: count, who sits and why it is fair. Names go only to the group or guild.
function B.AnnounceLines(plan)
  local raid = B.RaidDef()
  local lines = {}
  local avail = #plan.play + #plan.sit
  local head = ("Benchwise %s (%d): %d here, %d play"):format(raid.name, raid.size, avail, #plan.play)
  if #plan.sit == 0 then
    lines[1] = head .. ", nobody sits tonight."
    return lines
  end
  lines[1] = head .. (", %d sit tonight. Whoever sits is first in next time."):format(#plan.sit)
  local cur = "Sitting:"
  for _, name in ipairs(plan.sit) do
    local r = plan.reason[name]
    local piece = " " .. name .. ((r == "offered to sit" or r == "leader's call") and (" (" .. r .. ")") or "")
    if #cur + #piece + 1 > 240 then lines[#lines + 1] = cur; cur = "Sitting (cont.):" end
    cur = cur .. piece .. ","
  end
  lines[#lines + 1] = cur:gsub(",$", ".")
  return lines
end

-- kind: nil = the group (raid/party), "GUILD" = guild chat. Only on a click.
function B.Announce(kind)
  if not session then return 0, "nosession" end
  kind = kind or groupChannel()
  if not kind then
    if IsInGuild and IsInGuild() then kind = "GUILD" else return 0, "nochannel" end
  end
  local sent = 0
  for _, line in ipairs(B.AnnounceLines(B.Plan())) do
    local okk, why = B.Send(line, kind)
    if not okk then return sent, why end
    sent = sent + 1
  end
  return sent
end

-- Invites everyone who plays and is not in the group yet. Only on a click, out of combat, as leader or assist.
function B.InviteIn()
  if not session then return 0, "nosession" end
  if inCombat() then return 0, "combat" end
  if not CanInvite() then return 0, "notlead" end
  local f = api(C_PartyInfo, "InviteUnit")
  if not f then return 0, "noapi" end
  local inGroup = {}
  local me = B.Norm(UnitName("player"))
  if me then inGroup[me] = true end
  if InRaid() then
    for i = 1, (GetNumGroupMembers() or 0) do local n = B.Norm((GetRaidRosterInfo(i))); if n then inGroup[n] = true end end
  elseif InGroup() then
    for i = 1, (GetNumSubgroupMembers and GetNumSubgroupMembers() or 0) do local n = B.Norm(UnitName("party" .. i)); if n then inGroup[n] = true end end
  end
  local todo = {}
  for _, name in ipairs(B.Plan().play) do if not inGroup[name] then todo[#todo + 1] = name end end
  -- a party holds 5: a party that would overflow becomes a raid first; alone, only 4 can be invited
  -- until someone joins (a group of one cannot be converted)
  local members = plain(GetNumGroupMembers and GetNumGroupMembers()) or 0
  local room
  if InRaid() then room = 40 - members
  elseif InGroup() then
    room = 5 - members
    if members + #todo > 5 then
      local conv = api(C_PartyInfo, "ConvertToRaid")
      if conv and pcall(conv) then room = 40 - members end
    end
  else room = 4 end
  local n, left = 0, 0
  for _, name in ipairs(todo) do
    if n >= room then left = left + 1
    elseif pcall(f, name) then n = n + 1 end
  end
  return n, nil, left > 0 and left or nil
end

function B.InviteText(n, why, left)
  local msgs = { combat = "not in combat.", notlead = "only the leader or an assistant can invite.", nosession = "no pool yet.", noapi = "inviting is not available." }
  if msgs[why] then return msgs[why] end
  return ("invited %s.%s"):format(plural(n, "player"), left and (" " .. left .. " more once someone has joined: click again (the party becomes a raid).") or "")
end

-- Confirming records the night: who played and who sat. Two clicks. Confirming again the same session
-- replaces that night instead of adding a second one.
function B.ArmConfirm()
  if not session then return false end
  pending.confirm = now()
  B.Changed()
  return true
end

function B.Confirm(force)
  if not session then return nil, "nosession" end
  if not force and not pending.confirm then return nil, "notarmed" end
  pending.confirm = nil
  local plan = B.Plan()
  if #plan.play == 0 then B.Changed(); return nil, "empty" end
  local l = B.Ledger()
  local night
  if session.confirmed then
    for _, n in ipairs(l.nights) do if n.id == session.confirmed then night = n end end
  end
  if not night then
    l.seq = l.seq + 1
    local at = time()
    night = { id = at .. "-" .. l.seq, n = l.seq, at = at }
    l.nights[#l.nights + 1] = night
  end
  night.raid = plan.raid
  night.size = plan.size
  night.played, night.sat = {}, {}
  for _, name in ipairs(plan.play) do night.played[#night.played + 1] = name end
  for _, name in ipairs(plan.sit) do night.sat[#night.sat + 1] = name end
  for _, name in ipairs(plan.play) do
    local e = session.pool[name]
    l.players[name] = l.players[name] or {}
    if e and e.class then l.players[name].class = e.class end
  end
  for _, name in ipairs(plan.sit) do
    local e = session.pool[name]
    l.players[name] = l.players[name] or {}
    if e and e.class then l.players[name].class = e.class end
  end
  session.confirmed = night.id
  while #l.nights > B.KEEP_NIGHTS do table.remove(l.nights, 1) end
  invalidate()
  B.Changed()
  return night
end

function B.ArmUndo()
  local l = B.Ledger()
  if #l.nights == 0 then return false end
  pending.undo = now()
  B.Changed()
  return true
end

function B.Undo(force)
  if not force and not pending.undo then return nil, "notarmed" end
  pending.undo = nil
  local l = B.Ledger()
  local latest, idx
  for i, n in ipairs(l.nights) do
    if not latest or (n.at or 0) > (latest.at or 0) or ((n.at or 0) == (latest.at or 0) and (n.n or 0) > (latest.n or 0)) then latest, idx = n, i end
  end
  if not latest then B.Changed(); return nil, "none" end
  table.remove(l.nights, idx)
  if session and session.confirmed == latest.id then session.confirmed = nil end
  invalidate()
  B.Changed()
  return latest
end

-- Forget one player in the ledger (their history and saved role).
-- The ledger's spelling of a typed name (any case).
function B.LedgerName(word)
  if type(word) ~= "string" or word == "" then return nil end
  local l = B.Ledger()
  local low = word:lower()
  if l.players[word] or B.AllStats()[word] then return word end
  for name in pairs(l.players) do if name:lower() == low then return name end end
  for name in pairs(B.AllStats()) do if name:lower() == low then return name end end
  return nil
end

function B.Forget(name)
  local l = B.Ledger()
  local typed = B.LedgerName(name)
  if not typed then return false end
  local found = l.players[typed] ~= nil
  l.players[typed] = nil
  for _, n in ipairs(l.nights) do
    for _, list in ipairs({ n.played or {}, n.sat or {} }) do
      for i = #list, 1, -1 do if list[i] == typed then table.remove(list, i); found = true end end
    end
  end
  invalidate()
  B.Changed()
  return found
end

-- Ledger rows for the window and /bench stats: { name, class, role, played, sat, streak, nights, lastSat }
function B.LedgerRows()
  local l = B.Ledger()
  local stats = B.AllStats()
  local seen, rows = {}, {}
  local function add(name)
    if seen[name] then return end
    seen[name] = true
    local s = stats[name] or EMPTY_STATS
    local p = l.players[name] or {}
    rows[#rows + 1] = { name = name, class = p.class, role = p.role, played = s.played, sat = s.sat, streak = s.streak, nights = s.nights, lastSat = s.lastSat }
  end
  for name in pairs(stats) do add(name) end
  for name in pairs(l.players) do add(name) end
  table.sort(rows, function(a, b)
    if a.streak ~= b.streak then return a.streak > b.streak end
    if a.sat ~= b.sat then return a.sat > b.sat end
    return a.name < b.name
  end)
  return rows
end

-- Change notification -----------------------------------------------------------------------------------
function B.Changed()
  if B.Refresh then B.Refresh() end
end

-- Events -----------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
B.eventFrame = f
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("GUILD_ROSTER_UPDATE")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("PLAYER_REGEN_ENABLED")

local wantGuild = false
function B.WantGuild() wantGuild = true; B.RequestGuild() end

-- One line when the leader walks into the raid with a plan nobody confirmed yet.
function B.MaybeRemind()
  if paused() or not db.remind or not session or session.confirmed or session.reminded then return end
  local inside, kind = false, nil
  if IsInInstance then inside, kind = IsInInstance() end
  if not inside or kind ~= "raid" then return end
  local zone = GetRealZoneText and plain(GetRealZoneText()) or nil
  local raid = B.RaidDef()
  if raid.match and type(zone) == "string" and not zone:lower():find(raid.match, 1, true) then return end
  session.reminded = true
  say(("tonight's bench for %s is not recorded yet. /bench to review, then Confirm."):format(raid.name))
end

-- SavedVariables are checked on load: a fresh table with the right types, nights capped per ledger.
local function isNum(v) return type(v) == "number" and v == v and v > -1e12 and v < 1e12 end
local function nameList(t)
  local out = {}
  if type(t) == "table" then
    for _, n in ipairs(t) do if type(n) == "string" and n ~= "" and #n <= 64 and #out < 80 then out[#out + 1] = n end end
  end
  return out
end
function B.Sanitize(src)
  if type(src) ~= "table" then src = {} end
  local out = { raid = B.RAIDS[src.raid] and src.raid or DEFAULTS.raid, remind = src.remind ~= false,
    window = type(src.window) == "table" and src.window or {}, ledgers = {} }
  local c = type(src.custom) == "table" and src.custom or {}
  local size = isNum(c.size) and math.floor(c.size) or 20
  if size < 1 or size > 40 then size = 20 end
  local tank = isNum(c.tank) and math.floor(c.tank) or 3
  local heal = isNum(c.heal) and math.floor(c.heal) or 5
  if tank < 0 or heal < 0 or tank + heal > size then tank, heal = math.min(3, size), 0 end
  if tank + heal > size then tank, heal = 0, 0 end
  out.custom = { size = size, tank = tank, heal = heal, name = type(c.name) == "string" and c.name:sub(1, 40) or "Custom raid" }
  for key, l in pairs(type(src.ledgers) == "table" and src.ledgers or {}) do
    if type(key) == "string" and key ~= "" and type(l) == "table" then
      local nl = { players = {}, nights = {}, seq = 0 }
      for name, p in pairs(type(l.players) == "table" and l.players or {}) do
        if type(name) == "string" and name ~= "" and #name <= 64 and type(p) == "table" then
          nl.players[name] = { role = (p.role == "tank" or p.role == "heal" or p.role == "dps") and p.role or nil,
            class = type(p.class) == "string" and p.class or nil }
        end
      end
      for _, n in ipairs(type(l.nights) == "table" and l.nights or {}) do
        if type(n) == "table" and isNum(n.at) then
          local nn = { at = n.at, n = isNum(n.n) and n.n or 0, raid = B.RAIDS[n.raid] and n.raid or nil,
            size = isNum(n.size) and n.size or nil, played = nameList(n.played), sat = nameList(n.sat) }
          nn.id = (type(n.id) == "string" and n.id ~= "") and n.id or (n.at .. "-" .. nn.n)
          nl.nights[#nl.nights + 1] = nn
          if nn.n > nl.seq then nl.seq = nn.n end
        end
      end
      table.sort(nl.nights, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.n < b.n end)
      while #nl.nights > B.KEEP_NIGHTS do table.remove(nl.nights, 1) end
      if isNum(l.seq) and l.seq > nl.seq then nl.seq = math.floor(l.seq) end
      out.ledgers[key] = nl
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function B.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.BENCHWISE then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "BENCHWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

f:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
  if event == "ADDON_LOADED" then
    if hasSecret(a1) or a1 ~= "Benchwise" then return end
    BenchwiseDB = B.Sanitize(BenchwiseDB)
    db = BenchwiseDB
    B.db = db
    if type(BenchwiseCharDB) ~= "table" then BenchwiseCharDB = {} end
    if BenchwiseCharDB.ledger ~= nil and (type(BenchwiseCharDB.ledger) ~= "string" or BenchwiseCharDB.ledger == "") then BenchwiseCharDB.ledger = nil end
    -- /benchwise always; the short /bench only when nothing else uses it
    SLASH_BENCHWISE1 = "/benchwise"
    if B.SlashFree("/bench") then SLASH_BENCHWISE2 = "/bench" else SLASH_BENCHWISE2 = nil end
    local reg = api(C_ChatInfo, "RegisterAddonMessagePrefix")
    if reg then pcall(reg, B.PREFIX) end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(1, B.Tick) end
    if B.BuildUI then B.BuildUI() end
    return
  end
  if not db or paused() then return end
  if hasSecret(a1, a2, a3, a4) then return end
  if event == "CHAT_MSG_ADDON" then
    B.OnAddonMessage(a1, a2, a3, a4)
  elseif event == "GROUP_ROSTER_UPDATE" then
    if session then B.ScanGroup(); B.Changed() end
  elseif event == "GUILD_ROSTER_UPDATE" then
    if session and wantGuild then
      wantGuild = false
      local n = B.ScanGuild()
      say(("%s from the guild joined tonight's pool."):format(plural(n, "online level-60 member")))
    end
  elseif event == "PLAYER_ENTERING_WORLD" then
    if session then B.ScanGroup(); B.Changed() end
    B.MaybeRemind()
  elseif event == "PLAYER_REGEN_ENABLED" then
    local held = queue
    queue = {}
    for _, m in ipairs(held) do say(m) end
    B.MaybeRemind()
  end
end)

-- Slash command ----------------------------------------------------------------------------------------------
local HELP = {
  "/bench - open the window   /bench new [barrow|hyjal|onyxia|custom] - start tonight's pool",
  "/bench raid <raid> - change the raid   /bench comp <tank> <heal> [size] - the custom raid",
  "/bench add <name> [tank|heal|dps]   /bench remove <name>   /bench guild - add online level-60 guild members",
  "/bench role <name> <tank|heal|dps>   /bench core <name>   /bench offer <name>   /bench away <name>",
  "/bench play <name> | sit <name> | auto <name> - your call for one player   /bench swap <name> - no-show, next one in",
  "/bench plan - print the plan   /bench split - two full groups?   /bench lockouts - ask who is saved elsewhere",
  "/bench whisper - tell the sitters   /bench announce [guild] - post to the group or guild   /bench invite",
  "/bench confirm - record tonight (twice)   /bench undo - remove the last night (twice)   /bench cancel",
  "/bench stats - the ledger   /bench forget <name>   /bench ledger [name|default] - which ledger to use",
  "/bench remind on|off - the line when you enter the raid unconfirmed   /bench off | on - pause on this character",
}
function B.Help() for _, l in ipairs(HELP) do say(l) end end

local function roleWord(w)
  w = (w or ""):lower()
  if w == "tank" or w == "t" then return "tank" end
  if w == "heal" or w == "healer" or w == "h" then return "heal" end
  if w == "dps" or w == "d" or w == "damage" then return "dps" end
  return nil
end

local function poolName(word)
  if not session then return nil end
  local typed = B.TypedName(word)
  if typed and session.pool[typed] then return typed end
  local low = (word or ""):lower()
  for name in pairs(session.pool) do if name:lower() == low then return name end end
  return nil
end
B.PoolName = poolName

function B.PrintPlan()
  local plan = B.Plan()
  if not plan then say("no pool yet: /bench new <raid>."); return end
  local raid = B.RaidDef()
  say(("%s (%d): %d play, %d sit, %d out."):format(raid.name, raid.size, #plan.play, #plan.sit, #plan.out))
  local short = {}
  if plan.short.tank then short[#short + 1] = plural(plan.short.tank, "tank") end
  if plan.short.heal then short[#short + 1] = plural(plan.short.heal, "healer") end
  if plan.short.total then short[#short + 1] = plural(plan.short.total, "player") end
  if #short > 0 then say("short: " .. table.concat(short, ", ") .. ".") end
  for i, name in ipairs(plan.sit) do say(("sits %d. %s - %s"):format(i, name, plan.reason[name])) end
end

local function notStarted() say("no pool yet. /bench new <barrow|hyjal|onyxia|custom> starts one.") end

SlashCmdList.BENCHWISE = function(input)
  if not db then return end
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    BenchwiseCharDB.paused = true
    B.CancelPending()
    if B.Hide then B.Hide() end
    say("paused on this character: nothing is shown, answered or sent. /bench on to resume.")
    return
  elseif cmd == "on" or cmd == "resume" then
    BenchwiseCharDB.paused = nil
    say("on again.")
    return
  elseif cmd == "help" or cmd == "?" then
    B.Help(); return
  end
  if paused() then say("paused on this character. /bench on to resume."); return end
  if cmd == "" or cmd == "show" then
    if B.ToggleWindow then B.ToggleWindow() end
  elseif cmd == "new" or cmd == "start" then
    local key = rest ~= "" and B.RaidKey(rest) or db.raid
    if not key then say("unknown raid. Use barrow, hyjal, onyxia or custom."); return end
    B.NewSession(key)
    say(("new pool for %s: %s from your group. Add more with /bench guild or /bench add <name>.")
      :format(B.RaidDef().name, plural(#session.order, "player")))
    if B.Show then B.Show() end
  elseif cmd == "raid" then
    local key = B.RaidKey(rest)
    if not key then say("unknown raid. Use barrow, hyjal, onyxia or custom."); return end
    B.SetRaid(key); say("raid: " .. B.RaidDef().name .. ".")
  elseif cmd == "comp" then
    local t, h, s = rest:match("^(%d+)%s+(%d+)%s*(%d*)")
    if not t then say("usage: /bench comp <tank> <heal> [size]"); return end
    t, h, s = tonumber(t), tonumber(h), tonumber(s) or db.custom.size
    if s < 1 or s > 40 or t + h > s then say("a raid has 1 to 40 players, and tanks plus healers must fit."); return end
    db.custom.tank, db.custom.heal, db.custom.size = t, h, s
    say(("custom raid: %d players, %d tank, %d heal."):format(s, t, h))
    B.Changed()
  elseif cmd == "add" then
    local name, role = rest:match("^(%S+)%s*(%a*)")
    if not name then say("usage: /bench add <name> [tank|heal|dps]"); return end
    local e = B.Add(name, roleWord(role))
    if e then say(("%s is in tonight's pool (%s%s)."):format(e.name, e.role, e.guess and ", guessed" or ""))
    else say("that is not a character name.") end
  elseif cmd == "remove" then
    local n = poolName(rest)
    if n and B.Remove(n) then say(n .. " removed from tonight's pool.") else say("not in tonight's pool: " .. rest) end
  elseif cmd == "guild" then
    if not session then notStarted(); return end
    if not (IsInGuild and IsInGuild()) then say("you are not in a guild."); return end
    local n = B.ScanGuild()
    if n > 0 then say(("%s from the guild joined tonight's pool."):format(plural(n, "online level-60 member")))
    else B.WantGuild(); say("asking the server for the guild list...") end
  elseif cmd == "role" then
    local name, role = rest:match("^(%S+)%s+(%a+)")
    local n = poolName(name)
    if not n or not roleWord(role) then say("usage: /bench role <name> <tank|heal|dps> (the player must be in the pool)"); return end
    B.SetRole(n, roleWord(role)); say(("%s: %s (remembered)."):format(n, roleWord(role)))
  elseif cmd == "core" or cmd == "offer" or cmd == "away" then
    local n = poolName(rest)
    if not n then say("not in tonight's pool: " .. rest); return end
    local on = B.Toggle(n, cmd)
    local words = { core = "core (always plays)", offer = "offers to sit", away = "not here tonight" }
    say(("%s %s %s."):format(n, on and "now" or "no longer", words[cmd]))
  elseif cmd == "play" or cmd == "sit" or cmd == "auto" then
    local n = poolName(rest)
    if not n then say("not in tonight's pool: " .. rest); return end
    B.Force(n, cmd ~= "auto" and cmd or nil)
    say(("%s: %s."):format(n, cmd == "auto" and "back to the rotation" or (cmd == "play" and "plays (your call)" or "sits (your call)")))
  elseif cmd == "swap" then
    local n = poolName(rest)
    if not n then say("not in tonight's pool: " .. rest); return end
    local who, why = B.Swap(n)
    if who then say(("%s is out; %s takes the spot."):format(n, who))
    elseif why == "notplaying" then say(n .. " is marked away (was not playing).")
    else say(n .. " is out; nobody is left to take the spot.") end
  elseif cmd == "plan" then
    B.PrintPlan()
  elseif cmd == "split" then
    if not session then notStarted(); return end
    local t = B.Split()
    if not t then say(("not enough for two groups (need %d)."):format(B.RaidDef().size * 2)); return end
    say("group 1: " .. table.concat(t[1], ", "))
    say("group 2: " .. table.concat(t[2], ", "))
    if #t.sit > 0 then say("still sitting: " .. table.concat(t.sit, ", ")) end
  elseif cmd == "lockouts" or cmd == "lockout" then
    local n, why = B.AskLockouts()
    if why == "nosession" then notStarted()
    elseif why == "custom" then say("lockout checks work for Barrow Deeps, Hyjal and Onyxia.")
    elseif n == 0 then say(B.NO_ASK_TEXT)
    else say(("asked Benchwise users about their %s save; answers arrive within %d seconds."):format(B.RaidDef().short, B.QUERY_TIME)) end
  elseif cmd == "whisper" then
    local n, extra = B.WhisperSitters()
    if extra == "nosession" then notStarted()
    elseif extra ~= "lockdown" and extra ~= "combat" then
      say(("whispered %s.%s"):format(plural(n, "player"), type(extra) == "number" and (" " .. extra .. " left: whisper again.") or ""))
    end
  elseif cmd == "announce" then
    local n, why = B.Announce(rest:lower() == "guild" and "GUILD" or nil)
    if why == "nosession" then notStarted() elseif why == "nochannel" then say("not in a group or guild: nothing to post to.") end
  elseif cmd == "invite" then
    say(B.InviteText(B.InviteIn()))
  elseif cmd == "confirm" then
    if not session then notStarted(); return end
    if B.Armed("confirm") then
      local night, why = B.Confirm()
      if night then say(("recorded: %d played, %d sat."):format(#night.played, #night.sat))
      elseif why == "empty" then say("nobody plays in this plan; nothing recorded.") end
    else B.ArmConfirm(); say("type /bench confirm again to record tonight.") end
  elseif cmd == "undo" then
    if B.Armed("undo") then
      local night = B.Undo()
      if night then say(("removed the night of %s (%s)."):format(date and date("%b %d", night.at) or "?", B.RAIDS[night.raid] and B.RAIDS[night.raid].short or "raid")) end
    elseif B.ArmUndo() then say("type /bench undo again to remove the last recorded night.")
    else say("no recorded nights.") end
  elseif cmd == "cancel" then
    say(B.CancelPending() and "cancelled." or "nothing to cancel.")
  elseif cmd == "stats" then
    local rows = B.LedgerRows()
    local _, key = B.Ledger()
    say(("ledger '%s': %s, %s."):format(key, plural(#B.Ledger().nights, "night"), plural(#rows, "player")))
    for i, r in ipairs(rows) do
      if i > 15 then say(("...and %d more in the window."):format(#rows - 15)); break end
      say(("%s: played %d, sat %d%s"):format(r.name, r.played, r.sat, r.streak > 0 and (" (owed, sat " .. r.streak .. " in a row)") or ""))
    end
  elseif cmd == "forget" then
    if rest == "" then say("usage: /bench forget <name>"); return end
    local who = B.LedgerName(rest)
    say(B.Forget(rest) and ("forgot " .. who .. ".") or "no such player in the ledger.")
  elseif cmd == "ledger" then
    if rest == "" then local _, key = B.Ledger(); say("ledger: " .. key .. "."); return end
    BenchwiseCharDB.ledger = (rest:lower() ~= "default") and rest or nil
    invalidate()
    if session then
      -- roles saved in the newly chosen ledger win over what the pool had
      local players = B.Ledger().players
      for _, e in pairs(session.pool) do
        local p = players[e.name]
        if p and p.role then e.role, e.guess = p.role, false end
      end
    end
    local _, key = B.Ledger()
    say("ledger: " .. key .. ".")
    B.Changed()
  elseif cmd == "remind" then
    db.remind = rest:lower() ~= "off"
    say("raid-entry reminder " .. (db.remind and "on" or "off") .. ".")
  else
    B.Help()
  end
end
