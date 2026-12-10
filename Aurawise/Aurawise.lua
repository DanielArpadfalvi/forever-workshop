-- Aurawise: the paladin duty sheet for a party or raid.
-- Which paladin runs which aura in each subgroup (auras only reach your own party, and the same aura twice
-- in one group is wasted), who keeps which Judgement up on the boss, who saves Divine Intervention for whom
-- (with Symbol of Divinity and cooldown readiness) and whose Lay on Hands goes to which tank.
-- Plans travel by addon message; a button posts them to party/raid chat or whispers paladins without the addon.
-- Blessings are not handled here (see Boonwise / a blessing planner). Nothing is cast for you, nothing runs in combat.

-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local function plain(v) if v == nil or (issecretvalue and issecretvalue(v)) then return nil end return v end

Aurawise = {}
local A = Aurawise
A.VERSION = "0.1.1"
A.PREFIX = "Aurawise"
A.SYMBOL_OF_DIVINITY = 17033
A.DI_IDS = { 19752 }
A.LOH_IDS = { 10310, 2800, 633 }
A.STALE_PLAN = 6 * 3600     -- a saved plan older than this is from an earlier raid night
A.REMIND_GAP = 600          -- the same "you run the wrong aura" note at most every 10 minutes
A.STATUS_GAP = 10           -- status broadcasts at most this often
A.REOPEN_GAP = 900          -- a window you closed is not opened again by a new plan for 15 minutes
A.QUIET = 10                -- seconds after login / reload / a loading screen: no aura notes
A.QUERY_GAP = 3             -- answers to "who has Aurawise?" at most this often
A.BURST = 8                 -- addon messages sent at once; the rest follow one a second (client throttle)

A.AURAS = {
  { key = "dev",    name = "Devotion Aura",          short = "Devotion",      ids = { 465, 10290, 643, 10291, 1032, 10292, 10293 } },
  { key = "ret",    name = "Retribution Aura",       short = "Retribution",   ids = { 7294, 10298, 10299, 10300, 10301 } },
  { key = "conc",   name = "Concentration Aura",     short = "Concentration", ids = { 19746 } },
  { key = "sanc",   name = "Sanctity Aura",          short = "Sanctity",      ids = { 20218 }, talent = true },
  { key = "shadow", name = "Shadow Resistance Aura", short = "Shadow res",    ids = { 19876, 19895, 19896 } },
  { key = "frost",  name = "Frost Resistance Aura",  short = "Frost res",     ids = { 19888, 19897, 19898 } },
  { key = "fire",   name = "Fire Resistance Aura",   short = "Fire res",      ids = { 19891, 19899, 19900 } },
}
A.JUDGES = {
  { key = "wis",   name = "Judgement of Wisdom",       short = "Wisdom",   seal = "Seal of Wisdom",       ids = { 20166, 20356, 20357 } },
  { key = "crus",  name = "Judgement of the Crusader", short = "Crusader", seal = "Seal of the Crusader", ids = { 21082, 20162, 20305, 20306, 20307, 20308 } },
  { key = "light", name = "Judgement of Light",        short = "Light",    seal = "Seal of Light",        ids = { 20165, 20347, 20348, 20349 } },
  { key = "just",  name = "Judgement of Justice",      short = "Justice",  seal = "Seal of Justice",      ids = { 20164 } },
}
A.AURA, A.JUDGE = {}, {}
for _, a in ipairs(A.AURAS) do A.AURA[a.key] = a end
for _, j in ipairs(A.JUDGES) do A.JUDGE[j.key] = j end

-- Aura priority per encounter type; judgements are raid-wide, one paladin per judgement.
A.PROFILES = {
  raid   = { key = "raid",   label = "Melee raid",  auras = { "dev", "ret", "conc", "sanc", "shadow", "frost", "fire" }, judges = { "wis", "crus", "light" } },
  caster = { key = "caster", label = "Caster heavy", auras = { "conc", "dev", "ret", "sanc", "shadow", "frost", "fire" }, judges = { "wis", "light", "crus" } },
  fire   = { key = "fire",   label = "Fire fight",  auras = { "fire", "dev", "conc", "ret", "sanc", "shadow", "frost" }, judges = { "wis", "crus", "light" } },
  frost  = { key = "frost",  label = "Frost fight", auras = { "frost", "dev", "conc", "ret", "sanc", "shadow", "fire" }, judges = { "wis", "crus", "light" } },
  shadow = { key = "shadow", label = "Shadow fight", auras = { "shadow", "dev", "conc", "ret", "sanc", "frost", "fire" }, judges = { "wis", "crus", "light" } },
}
A.PROFILE_ORDER = { "raid", "caster", "fire", "frost", "shadow" }
-- Classes that can bring the raid back after a wipe, best first: the Divine Intervention target.
A.REZ_ORDER = { PRIEST = 1, PALADIN = 2, SHAMAN = 3, DRUID = 4 }

local DEFAULTS = { profile = "raid", remind = true, autoOpen = true, sound = false, diCount = 1 }

A.info = {}        -- [name] = status from that paladin's Aurawise (addon message)
local incoming = {} -- [sender] = plan being received
local queue = {}
local lastRemind = {}
local lastStatus, lastAuraCheck, lastQuery = -100, -100, -100
local quietUntil = 0
A.closedAt = nil

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cfff4d27aAurawise|r " .. msg) end
A.say = say
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function now() return GetTime() end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end
function A.Paused() return A.char ~= nil and A.char.paused == true end

function A.Norm(name)
  name = plain(name)
  if type(name) ~= "string" or name == "" then return nil end
  if Ambiguate then local ok, n = pcall(Ambiguate, name, "none"); n = ok and plain(n); if type(n) == "string" and n ~= "" then return n end end
  return name
end

-- Spells, items, cooldowns ------------------------------------------------------------------
local function SpellName(id)
  local f = C_Spell and C_Spell.GetSpellName
  if f then local ok, n = pcall(f, id); n = ok and plain(n); if type(n) == "string" then return n end end
  if GetSpellInfo then local ok, n = pcall(GetSpellInfo, id); n = ok and plain(n); if type(n) == "string" then return n end end
end

-- true / false, or nil when the client cannot tell
function A.KnowsAny(ids)
  local f = (C_SpellBook and C_SpellBook.IsSpellKnown) or IsPlayerSpell or IsSpellKnown
  if not f then return nil end
  for _, id in ipairs(ids) do
    local ok, v = pcall(f, id)
    if ok and plain(v) then return true end
  end
  return false
end

-- seconds left on a cooldown (0 = ready), nil when unknown
function A.CooldownLeft(ids)
  for _, id in ipairs(ids) do
    local s, d
    if C_Spell and C_Spell.GetSpellCooldown then
      local ok, t = pcall(C_Spell.GetSpellCooldown, id)
      if ok and type(t) == "table" then s, d = plain(t.startTime), plain(t.duration) end
    elseif GetSpellCooldown then
      local ok, a, b = pcall(GetSpellCooldown, id)
      if ok then s, d = plain(a), plain(b) end
    end
    if type(s) == "number" and type(d) == "number" then
      if d > 1.5 and s > 0 then return math.max(0, s + d - now()) end
      if A.KnowsAny({ id }) ~= false then return 0 end
    end
  end
  return nil
end

function A.ItemCount(id)
  local f = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not f then return nil end
  local ok, n = pcall(f, id)
  n = ok and plain(n)
  return type(n) == "number" and n or nil
end

-- Aura buffs ---------------------------------------------------------------------------------
local nameToAura
local function auraNames()
  if nameToAura then return nameToAura end
  nameToAura = {}
  for _, a in ipairs(A.AURAS) do
    nameToAura[a.name] = a.key
    local n = SpellName(a.ids[1])
    if n then nameToAura[n] = a.key end
  end
  return nameToAura
end
local idToAura = {}
for _, a in ipairs(A.AURAS) do for _, id in ipairs(a.ids) do idToAura[id] = a.key end end

function A.AuraKeyOf(name, id)
  id = plain(id); name = plain(name)
  if id and idToAura[id] then return idToAura[id] end
  if type(name) == "string" and name ~= "" then return auraNames()[name] end
end

-- name ("" when hidden), source unit, spell id of buff i; nil at the end of the list
local function Buff(unit, i)
  if UnitBuff then
    local ok, name, _, _, _, _, _, source, _, _, id = pcall(UnitBuff, unit, i)
    if not ok or name == nil then return nil end
    return plain(name) or "", plain(source), plain(id)
  end
  local f = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex
  if not f then return nil end
  local ok, a = pcall(f, unit, i, "HELPFUL")
  if not ok or type(a) ~= "table" then return nil end
  return plain(a.name) or "", plain(a.sourceUnit), plain(a.spellId)
end

local function sameUnit(a, b)
  if a == b then return true end
  if UnitIsUnit then local ok, v = pcall(UnitIsUnit, a, b); return ok and plain(v) and true or false end
  return false
end

-- The aura this paladin unit runs: its own aura shows on itself with itself as the source.
function A.RunningAura(unit)
  local loose
  for i = 1, 40 do
    local name, source, id = Buff(unit, i)
    if not name then break end
    local key = A.AuraKeyOf(name, id)
    if key then
      if source and sameUnit(source, unit) then return key end
      if not source then loose = loose == nil and key or false end
    end
  end
  return loose or nil
end

-- Group --------------------------------------------------------------------------------------
local function flag(fn, u)
  if not fn then return true end
  local ok, v = pcall(fn, u)
  if not ok or v == nil or (issecretvalue and issecretvalue(v)) then return true end
  return v and true or false
end

function A.InGroup() return (IsInGroup and IsInGroup()) or (IsInRaid and IsInRaid()) or false end

-- { name, unit, class, group, rank (2 leader, 1 assist), tank, online }
function A.Roster()
  local out, seen = {}, {}
  local function add(name, unit, class, group, rank, tank, online)
    name = A.Norm(name)
    if not name or seen[name] then return end
    seen[name] = true
    out[#out + 1] = { name = name, unit = unit, class = plain(class), group = tonumber(plain(group)) or 1,
      rank = tonumber(plain(rank)) or 0, tank = tank and true or false, online = online ~= false }
  end
  local function roleTank(u)
    if not UnitGroupRolesAssigned then return false end
    local ok, r = pcall(UnitGroupRolesAssigned, u)
    return ok and plain(r) == "TANK"
  end
  if IsInRaid and IsInRaid() and GetRaidRosterInfo then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
      local ok, name, rank, sub, _, _, class, _, online, _, role = pcall(GetRaidRosterInfo, i)
      if ok then
        local u = "raid" .. i
        local on = online
        if issecretvalue and issecretvalue(on) then on = true end   -- hidden: assume online
        add(name, u, class, sub, rank, plain(role) == "MAINTANK" or roleTank(u), on and true or false)
      end
    end
  else
    local units = { "player", "party1", "party2", "party3", "party4" }
    for _, u in ipairs(units) do
      if u == "player" or (UnitExists and UnitExists(u)) then
        local okc, _, class = pcall(UnitClass, u)
        local lead = UnitIsGroupLeader and select(2, pcall(UnitIsGroupLeader, u))
        add(UnitName(u), u, okc and class or nil, 1, plain(lead) and 2 or 0, roleTank(u), flag(UnitIsConnected, u))
      end
    end
  end
  return out
end

function A.Me() return A.Norm(UnitName("player")) end

function A.Find(roster, name)
  name = A.Norm(name)
  if not name then return nil end
  for _, m in ipairs(roster) do if m.name == name then return m end end
end

-- Match a typed name against the roster: exact, case-insensitive, then a unique prefix.
function A.Resolve(roster, typed)
  if type(typed) ~= "string" or typed == "" then return nil end
  local low = typed:lower()
  local hit
  for _, m in ipairs(roster) do if m.name:lower() == low then return m.name end end
  for _, m in ipairs(roster) do
    if m.name:lower():sub(1, #low) == low then
      if hit then return nil end
      hit = m.name
    end
  end
  return hit
end

-- What a paladin can do: from its own client for you, from its Aurawise message for others (nil = unknown).
function A.SelfInfo()
  local auras, judges = {}, {}
  local unknown = false
  for _, a in ipairs(A.AURAS) do
    local k = A.KnowsAny(a.ids)
    if k == nil then unknown = true end
    auras[a.key] = k ~= false
  end
  for _, j in ipairs(A.JUDGES) do judges[j.key] = A.KnowsAny(j.ids) ~= false end
  local di, loh = A.KnowsAny(A.DI_IDS), A.KnowsAny(A.LOH_IDS)
  return {
    addon = A.VERSION, auras = (not unknown) and auras or nil, judges = (not unknown) and judges or nil,
    di = di ~= false, loh = loh ~= false,
    symbols = A.ItemCount(A.SYMBOL_OF_DIVINITY),
    diLeft = di ~= false and A.CooldownLeft(A.DI_IDS) or nil,
    lohLeft = loh ~= false and A.CooldownLeft(A.LOH_IDS) or nil,
    current = A.RunningAura("player"), at = now(),
  }
end

function A.Info(name)
  if name and name == A.Me() then return A.SelfInfo() end
  return A.info[name]
end

function A.CanRun(name, key)
  local i = A.Info(name)
  if i and i.auras then return i.auras[key] and true or false end
  return not (A.AURA[key] and A.AURA[key].talent)
end
function A.CanJudge(name, key)
  local i = A.Info(name)
  if i and i.judges then return i.judges[key] and true or false end
  return true
end

-- Planning -----------------------------------------------------------------------------------
local function contains(list, v) for _, x in ipairs(list) do if x == v then return true end end return false end

function A.Paladins(roster)
  local pals = {}
  for _, m in ipairs(roster) do if m.class == "PALADIN" then pals[#pals + 1] = m end end
  table.sort(pals, function(a, b) if a.group ~= b.group then return a.group < b.group end return a.name < b.name end)
  return pals
end

function A.NewPlan(profile) return { aura = {}, judge = {}, di = {}, loh = {}, profile = profile or "raid" } end

-- Fill a plan: keeps what is already set and still makes sense, fills the gaps in priority order.
-- current(name) gives the aura a paladin runs now (kept when it is wanted, so fewer people have to switch).
function A.AutoPlan(roster, old, profileKey, current, diCount)
  local prof = A.PROFILES[profileKey or ""] or A.PROFILES.raid
  old = old or A.NewPlan(prof.key)
  local plan = A.NewPlan(prof.key)
  local pals = A.Paladins(roster)
  current = current or function() return nil end

  -- Auras: per subgroup, the top auras for the number of paladins in it.
  local groups, gorder = {}, {}
  for _, p in ipairs(pals) do
    if not groups[p.group] then groups[p.group] = {}; gorder[#gorder + 1] = p.group end
    table.insert(groups[p.group], p)
  end
  for _, g in ipairs(gorder) do
    local list = groups[g]
    local wanted, taken = {}, {}
    for _, key in ipairs(prof.auras) do
      if #wanted >= #list then break end
      for _, p in ipairs(list) do if A.CanRun(p.name, key) then wanted[#wanted + 1] = key; break end end
    end
    local function try(p, key)
      if key and not taken[key] and contains(wanted, key) and A.CanRun(p.name, key) then
        plan.aura[p.name] = key; taken[key] = true; return true
      end
    end
    for _, p in ipairs(list) do try(p, old.aura and old.aura[p.name]) end
    for _, p in ipairs(list) do if not plan.aura[p.name] then try(p, current(p.name)) end end
    -- the rest: each wanted aura goes to the paladin with the fewest other options (Sanctity to whoever has the talent)
    local function options(p)
      local n = 0
      for _, key in ipairs(wanted) do if not taken[key] and A.CanRun(p.name, key) then n = n + 1 end end
      return n
    end
    for _, key in ipairs(wanted) do
      if not taken[key] then
        local best, bestN
        for _, p in ipairs(list) do
          if not plan.aura[p.name] and A.CanRun(p.name, key) then
            local n = options(p)
            if not best or n < bestN then best, bestN = p, n end
          end
        end
        if best then try(best, key) end
      end
    end
    -- someone who cannot run any wanted aura still gets the best one left that does not clash
    for _, p in ipairs(list) do
      if not plan.aura[p.name] then
        for _, key in ipairs(prof.auras) do
          if not taken[key] and A.CanRun(p.name, key) then plan.aura[p.name] = key; taken[key] = true; break end
        end
      end
    end
  end

  -- Judgements: raid-wide, one paladin each.
  local jtaken = {}
  local function tryJ(p, key)
    if key and not jtaken[key] and contains(prof.judges, key) and A.CanJudge(p.name, key) then
      plan.judge[p.name] = key; jtaken[key] = true; return true
    end
  end
  for _, p in ipairs(pals) do tryJ(p, old.judge and old.judge[p.name]) end
  for _, key in ipairs(prof.judges) do
    if not jtaken[key] then
      for _, p in ipairs(pals) do if not plan.judge[p.name] and tryJ(p, key) then break end end
    end
  end

  -- Divine Intervention: a paladin with a Symbol of Divinity and the spell ready, on someone who can resurrect.
  local isPal = {}
  for _, p in ipairs(pals) do isPal[p.name] = true end
  local targeted = {}
  local count = 0
  for caster, target in pairs(old.di or {}) do
    if isPal[caster] and A.Find(roster, target) and caster ~= target and not targeted[target] then
      plan.di[caster] = target; targeted[target] = true; count = count + 1
    end
  end
  local function diScore(p)
    local i = A.Info(p.name)
    if i and i.di == false then return nil end
    local s = 0
    if i and (i.symbols or 0) > 0 then s = s + 2 end
    if i and i.diLeft == 0 then s = s + 1 end
    if i and i.symbols == 0 then s = s - 3 end
    return s
  end
  local casters = {}
  for _, p in ipairs(pals) do
    local sc = diScore(p)
    if sc and not plan.di[p.name] then casters[#casters + 1] = { p = p, s = sc } end
  end
  table.sort(casters, function(a, b) if a.s ~= b.s then return a.s > b.s end return a.p.name < b.p.name end)
  for _, c in ipairs(casters) do
    if count >= (diCount or 1) then break end
    local best
    for _, m in ipairs(roster) do
      local r = A.REZ_ORDER[m.class or ""]
      if r and not targeted[c.p.name] and m.name ~= c.p.name and not targeted[m.name] and not plan.di[m.name] and m.online then
        if not best or r < best.r or (r == best.r and m.name < best.m.name) then best = { m = m, r = r } end
      end
    end
    if best then plan.di[c.p.name] = best.m.name; targeted[best.m.name] = true; count = count + 1 end
  end

  -- Lay on Hands: each paladin who has it saves it for a tank, spread over the tanks.
  local tanks = {}
  for _, m in ipairs(roster) do if m.tank then tanks[#tanks + 1] = m.name end end
  table.sort(tanks)
  local n = 0
  for _, p in ipairs(pals) do
    local i = A.Info(p.name)
    if not (i and i.loh == false) then
      local keep = old.loh and old.loh[p.name]
      if keep and A.Find(roster, keep) and keep ~= p.name then plan.loh[p.name] = keep
      elseif #tanks > 0 then
        local t = tanks[(n % #tanks) + 1]
        if t == p.name and #tanks > 1 then n = n + 1; t = tanks[(n % #tanks) + 1] end
        if t ~= p.name then plan.loh[p.name] = t end
        n = n + 1
      end
    end
  end
  return plan
end

-- Issues in a plan against the group: { level = "warn"|"note", text }.
function A.Check(plan, roster, current)
  local out = {}
  local function add(level, text) out[#out + 1] = { level = level, text = text } end
  plan = plan or A.NewPlan()
  current = current or function() return nil end
  local pals = A.Paladins(roster)
  if #pals == 0 then add("note", "No paladins in your group."); return out end
  local seenAura = {}
  local groupsWithMembers, groupsWithPal = {}, {}
  for _, m in ipairs(roster) do groupsWithMembers[m.group] = true end
  for _, p in ipairs(pals) do
    groupsWithPal[p.group] = true
    local k = plan.aura[p.name]
    if not k then add("note", p.name .. " has no aura in the plan.")
    else
      local key = p.group .. ":" .. k
      if seenAura[key] then
        add("warn", ("Group %d: %s and %s both run %s; the same aura twice does not stack."):format(p.group, seenAura[key], p.name, A.AURA[k].name))
      else seenAura[key] = p.name end
      if not A.CanRun(p.name, k) then add("warn", ("%s does not know %s."):format(p.name, A.AURA[k].name)) end
      local cur = current(p.name)
      if cur and cur ~= k then
        add("warn", ("%s runs %s, the plan says %s."):format(p.name, A.AURA[cur].name, A.AURA[k].name))
      end
    end
  end
  local judged = {}
  for _, p in ipairs(pals) do
    local j = plan.judge[p.name]
    if j then
      if judged[j] then add("warn", ("%s and %s both judge %s; one of them is wasted."):format(judged[j], p.name, A.JUDGE[j].short))
      else judged[j] = p.name end
      if not A.CanJudge(p.name, j) then add("warn", ("%s does not know %s."):format(p.name, A.JUDGE[j].seal)) end
    end
  end
  for caster, target in pairs(plan.di) do
    if not A.Find(roster, caster) then add("note", ("Divine Intervention: %s is not in the group."):format(caster))
    else
      if not A.Find(roster, target) then add("warn", ("%s's Divine Intervention target %s is not in the group."):format(caster, target)) end
      local i = A.Info(caster)
      if i and i.di == false then add("warn", ("%s does not know Divine Intervention."):format(caster))
      elseif i then
        if i.symbols == 0 then add("warn", ("%s has no Symbol of Divinity for Divine Intervention."):format(caster)) end
        if i.diLeft and i.diLeft > 0 then add("warn", ("%s's Divine Intervention is on cooldown (%d min)."):format(caster, math.ceil(i.diLeft / 60))) end
      end
    end
  end
  for caster, target in pairs(plan.loh) do
    if A.Find(roster, caster) then
      if not A.Find(roster, target) then add("warn", ("%s's Lay on Hands target %s is not in the group."):format(caster, target)) end
      local i = A.Info(caster)
      if i and i.lohLeft and i.lohLeft > 0 then add("note", ("%s's Lay on Hands is on cooldown (%d min)."):format(caster, math.ceil(i.lohLeft / 60))) end
    end
  end
  if IsInRaid and IsInRaid() then
    local missing = {}
    for g in pairs(groupsWithMembers) do if not groupsWithPal[g] then missing[#missing + 1] = g end end
    table.sort(missing)
    if #missing > 0 then
      local s = {}
      for _, g in ipairs(missing) do s[#s + 1] = tostring(g) end
      add("note", "No paladin aura in group " .. table.concat(s, ", ") .. " (auras only reach the paladin's own group).")
    end
  end
  local noAddon = {}
  for _, p in ipairs(pals) do if p.name ~= A.Me() and not A.info[p.name] then noAddon[#noAddon + 1] = p.name end end
  if #noAddon > 0 then add("note", "Without Aurawise (whisper them their duty): " .. table.concat(noAddon, ", ") .. ".") end
  table.sort(out, function(a, b) if a.level ~= b.level then return a.level == "warn" end return a.text < b.text end)
  return out
end

-- Text ---------------------------------------------------------------------------------------
function A.Duty(plan, name)
  if not plan or not name then return nil end
  local parts = {}
  if plan.aura[name] then parts[#parts + 1] = A.AURA[plan.aura[name]].name end
  if plan.judge[name] then parts[#parts + 1] = A.JUDGE[plan.judge[name]].name end
  if plan.di[name] then parts[#parts + 1] = "Divine Intervention on " .. plan.di[name] end
  if plan.loh[name] then parts[#parts + 1] = "Lay on Hands on " .. plan.loh[name] end
  if #parts == 0 then return nil end
  return table.concat(parts, ", ")
end

local function chunk(prefix, items, out)
  if #items == 0 then return end
  local line = prefix
  for i, it in ipairs(items) do
    local add = (i == 1 and "" or ", ") .. it
    if #line + #add > 240 then out[#out + 1] = line; line = prefix .. it else line = line .. add end
  end
  out[#out + 1] = line
end

-- Lines for party/raid chat.
function A.PostLines(plan, roster)
  local out = {}
  local pals = A.Paladins(roster)
  local raid = IsInRaid and IsInRaid()
  local auras, judges, dis, lohs = {}, {}, {}, {}
  for _, p in ipairs(pals) do
    local k = plan.aura[p.name]
    if k then auras[#auras + 1] = (raid and ("G" .. p.group .. " ") or "") .. p.name .. " " .. A.AURA[k].short end
    local j = plan.judge[p.name]
    if j then judges[#judges + 1] = p.name .. " " .. A.JUDGE[j].short end
    if plan.di[p.name] then dis[#dis + 1] = p.name .. " > " .. plan.di[p.name] end
    if plan.loh[p.name] then lohs[#lohs + 1] = p.name .. " > " .. plan.loh[p.name] end
  end
  chunk("Auras: ", auras, out)
  chunk("Judgements: ", judges, out)
  chunk("Divine Intervention: ", dis, out)
  chunk("Lay on Hands: ", lohs, out)
  return out
end

-- Plan storage -------------------------------------------------------------------------------
function A.Plan()
  if not A.char then return A.NewPlan() end
  local p = A.char.plan
  if not p or (p.at and time() - p.at > A.STALE_PLAN) then
    p = A.NewPlan(A.db and A.db.profile); p.at = time(); A.char.plan = p
  end
  return p
end
function A.SetPlan(p, by)
  p.at = time(); p.by = by
  A.char.plan = p
  A.Changed()
end
function A.Changed() if A.Refresh then A.Refresh() end end

function A.CurrentFn()
  local roster = A.Roster()
  local cache = {}
  return function(name)
    if cache[name] ~= nil then return cache[name] or nil end
    local v
    local m = A.Find(roster, name)
    if inCombat() then v = nil
    elseif name == A.Me() then v = A.RunningAura("player")
    elseif m and m.unit and flag(UnitIsVisible, m.unit) and flag(UnitIsConnected, m.unit) then v = A.RunningAura(m.unit) end
    if not v and A.info[name] and A.info[name].current then v = A.info[name].current end
    cache[name] = v or false
    return v
  end
end

function A.Fill()
  local p = A.AutoPlan(A.Roster(), A.Plan(), A.db.profile, A.CurrentFn(), A.db.diCount)
  A.SetPlan(p, A.Me())
  return p
end

-- Addon messages -----------------------------------------------------------------------------
-- INSTANCE_CHAT in an instance-only group (battleground), else RAID or PARTY.
local function groupChannel()
  local kind
  if IsInRaid and IsInRaid() then kind = "RAID" elseif IsInGroup and IsInGroup() then kind = "PARTY" else return nil end
  local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
  if inst and home and IsInGroup then
    local ok1, i = pcall(IsInGroup, inst)
    local ok2, h = pcall(IsInGroup, home)
    if ok1 and ok2 and i == true and h == false then return "INSTANCE_CHAT" end
  end
  return kind
end
A.GroupChannel = groupChannel
A.GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

-- Chat is locked during some encounters on the 12.x client.
function A.Lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end
local function SendAddon(msg, kind, target)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if f and kind then pcall(f, A.PREFIX, msg, kind, target) end
end
-- true when the line went out (never during chat lockdown, never an error)
local function SendChat(text, kind, target)
  if A.Lockdown() then return false end
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not f then return false end
  return (pcall(f, text, kind, nil, target))
end
local function keys(set)
  local t = {}
  for k, v in pairs(set or {}) do if v then t[#t + 1] = k end end
  table.sort(t)
  return table.concat(t, ",")
end
local function set(s)
  local t = {}
  for k in (s or ""):gmatch("[^,]+") do t[k] = true end
  return t
end

function A.StatusMessage()
  local i = A.SelfInfo()
  local flags = (i.di and "d" or "") .. (i.loh and "l" or "")
  return table.concat({ "H", A.VERSION, i.auras and keys(i.auras) or "?", i.judges and keys(i.judges) or "?", flags ~= "" and flags or "-",
    i.symbols and tostring(i.symbols) or "?", i.diLeft and tostring(math.floor(i.diLeft)) or "?",
    i.lohLeft and tostring(math.floor(i.lohLeft)) or "?", i.current or "-" }, ";")
end

function A.IsPaladin() local ok, _, c = pcall(UnitClass, "player"); return ok and plain(c) == "PALADIN" end

-- Tell the group what this paladin can do (at most every STATUS_GAP seconds).
function A.Broadcast(force)
  if A.Paused() or not A.IsPaladin() then return false end
  local ch = groupChannel()
  if not ch then return false end
  if not force and now() - lastStatus < A.STATUS_GAP then return false end
  lastStatus = now()
  SendAddon(A.StatusMessage(), ch)
  return true
end

function A.PlanMessages(plan, roster)
  local id = tostring(math.floor(time() % 100000))
  local rows = {}
  for _, p in ipairs(A.Paladins(roster)) do
    rows[#rows + 1] = table.concat({ "PA", id, p.name, plan.aura[p.name] or "-", plan.judge[p.name] or "-",
      plan.di[p.name] or "-", plan.loh[p.name] or "-" }, ";")
  end
  local msgs = { "PB;" .. id .. ";" .. (plan.profile or "raid") }
  for _, r in ipairs(rows) do msgs[#msgs + 1] = r end
  msgs[#msgs + 1] = "PE;" .. id .. ";" .. #rows
  return msgs
end

function A.CanSend(roster)
  local me = A.Find(roster, A.Me())
  return me ~= nil and (me.rank >= 1 or me.class == "PALADIN")
end

function A.SendPlan(target)
  local roster = A.Roster()
  local ch = groupChannel()
  if not ch then say("You are not in a group."); return 0 end
  if not A.CanSend(roster) then say("Only the leader, an assistant or a paladin can send the plan."); return 0 end
  local msgs = A.PlanMessages(A.Plan(), roster)
  -- the client drops addon messages past a short burst: the rest go out one a second
  for i, m in ipairs(msgs) do
    if i <= A.BURST or not (C_Timer and C_Timer.After) then SendAddon(m, target and "WHISPER" or ch, target)
    else C_Timer.After((i - A.BURST) * 1.1, function() SendAddon(m, target and "WHISPER" or ch, target) end) end
  end
  return #msgs
end

-- Paladins without Aurawise get their duty by whisper (on a click).
function A.WhisperDuties()
  if A.Lockdown() then say("chat is locked right now; try again after the fight."); return 0 end
  local roster, plan, n = A.Roster(), A.Plan(), 0
  for _, p in ipairs(A.Paladins(roster)) do
    if p.name ~= A.Me() and not A.info[p.name] and p.online then
      local d = A.Duty(plan, p.name)
      if d and SendChat("Paladin plan for you: " .. d .. ".", "WHISPER", p.name) then n = n + 1 end
    end
  end
  return n
end

function A.Post()
  local ch = groupChannel()
  if not ch then say("You are not in a group."); return 0 end
  if A.Lockdown() then say("chat is locked right now; try again after the fight."); return -1 end
  local lines = A.PostLines(A.Plan(), A.Roster())
  local n = 0
  for _, l in ipairs(lines) do if SendChat(l, ch) then n = n + 1 end end
  return n
end

local function trusted(roster, name)
  local m = A.Find(roster, name)
  return m ~= nil and (m.rank >= 1 or m.class == "PALADIN")
end

function A.Notify(text)
  if A.Paused() then return end
  queue[#queue + 1] = text
  A.Flush()
end
function A.Flush()
  if A.Paused() then queue = {}; return 0 end
  if #queue == 0 or inCombat() then return 0 end
  local n = #queue
  for _, m in ipairs(queue) do say(m) end
  queue = {}
  if A.db and A.db.sound and PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.RAID_WARNING or 8959, "Master") end
  return n
end

function A.ApplyIncoming(sender, rec)
  local p = A.NewPlan(A.PROFILES[rec.profile] and rec.profile or "raid")
  for _, r in ipairs(rec.rows) do
    if A.AURA[r.aura] then p.aura[r.name] = r.aura end
    if A.JUDGE[r.judge] then p.judge[r.name] = r.judge end
    if r.di then p.di[r.name] = r.di end
    if r.loh then p.loh[r.name] = r.loh end
  end
  local me = A.Me()
  local before = A.Duty(A.Plan(), me)
  A.SetPlan(p, sender)
  local after = A.Duty(p, me)
  if after and after ~= before then
    A.Notify(("new paladin plan from %s. Your part: %s."):format(sender, after))
    if A.AutoOpen then A.AutoOpen() end
  end
  A.CheckSelf(true)
end

function A.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= A.PREFIX or type(msg) ~= "string" or #msg > 255 then return end
  if not A.GROUP_CHANNELS[channel] then return end   -- group channels only, never whispers
  local name = A.Norm(sender)
  if not name then return end
  local me = A.Me()
  if name == me then return end
  local roster = A.Roster()
  if not A.Find(roster, name) then return end         -- only members of your group
  local f = {}
  for part in (msg .. ";"):gmatch("([^;]*);") do f[#f + 1] = part; if #f > 12 then break end end
  local kind = f[1]
  if kind == "Q" then
    if now() - lastQuery >= A.QUERY_GAP then lastQuery = now(); A.Broadcast(true) end
    return
  end
  if kind == "H" then
    local function num(v, hi) v = tonumber(v); if v and v == v and v >= 0 then return math.min(v, hi) end end
    A.info[name] = {
      addon = f[2], auras = f[3] ~= "?" and set(f[3]) or nil, judges = f[4] ~= "?" and set(f[4]) or nil,
      di = (f[5] or ""):find("d") ~= nil, loh = (f[5] or ""):find("l") ~= nil,
      symbols = num(f[6], 999), diLeft = num(f[7], 7200), lohLeft = num(f[8], 7200),
      current = A.AURA[f[9] or ""] and f[9] or nil, at = now(),
    }
    A.Changed()
    return
  end
  if A.Paused() then return end
  if kind == "PB" then
    if not trusted(roster, name) then return end
    incoming[name] = { id = f[2], profile = f[3], rows = {} }
  elseif kind == "PA" then
    local rec = incoming[name]
    if not rec or rec.id ~= f[2] or #rec.rows >= 40 then return end
    local function v(x) if x == nil or x == "" or x == "-" then return nil end return x end
    if v(f[3]) then rec.rows[#rec.rows + 1] = { name = f[3], aura = v(f[4]), judge = v(f[5]), di = v(f[6]), loh = v(f[7]) } end
  elseif kind == "PE" then
    local rec = incoming[name]
    incoming[name] = nil
    if rec and rec.id == f[2] and tonumber(f[3]) == #rec.rows then A.ApplyIncoming(name, rec) end
  end
end

-- Your own aura against the plan, out of combat, not while mounted or travelling alone.
function A.CheckSelf(force)
  if A.Paused() or not A.db or not A.db.remind or not A.IsPaladin() then return nil end
  if inCombat() or not A.InGroup() then return nil end
  if IsMounted and plain(IsMounted()) then return nil end
  if now() < quietUntil then return nil end
  if UnitIsDeadOrGhost then local ok, d = pcall(UnitIsDeadOrGhost, "player"); if ok and plain(d) then return nil end end
  if not force and now() - lastAuraCheck < 2 then return nil end
  lastAuraCheck = now()
  local me = A.Me()
  local want = A.Plan().aura[me]
  if not want or not A.CanRun(me, want) then return nil end
  local cur = A.RunningAura("player")
  if cur == want then return nil end
  local key = (cur or "none") .. ">" .. want
  if lastRemind[key] and now() - lastRemind[key] < A.REMIND_GAP then return nil end
  lastRemind[key] = now()
  local text = cur and ("You run %s; the plan says %s."):format(A.AURA[cur].name, A.AURA[want].name)
    or ("No aura on; the plan says %s."):format(A.AURA[want].name)
  A.Notify(text)
  return text
end

-- Commands -----------------------------------------------------------------------------------
function A.ParseAura(s)
  s = (s or ""):lower()
  if s == "none" or s == "-" then return false end
  if s == "" then return nil end
  for _, a in ipairs(A.AURAS) do
    if a.key == s or a.name:lower():sub(1, #s) == s or a.short:lower():sub(1, #s) == s then return a.key end
  end
end
function A.ParseJudge(s)
  s = (s or ""):lower()
  if s == "none" or s == "-" then return false end
  if s == "" then return nil end
  for _, j in ipairs(A.JUDGES) do
    if j.key == s or j.short:lower():sub(1, #s) == s then return j.key end
  end
end

function A.Status()
  local i = A.SelfInfo()
  local parts = {}
  parts[#parts + 1] = "aura now: " .. (i.current and A.AURA[i.current].name or "none")
  if i.di then
    local sym = i.symbols and (i.symbols .. " Symbol of Divinity") or "Symbol of Divinity: ?"
    local cd = i.diLeft == nil and "" or (i.diLeft > 0 and (", DI in " .. math.ceil(i.diLeft / 60) .. " min") or ", DI ready")
    parts[#parts + 1] = sym .. cd
  end
  if i.loh then
    parts[#parts + 1] = i.lohLeft == nil and "Lay on Hands: ?" or (i.lohLeft > 0 and ("Lay on Hands in " .. math.ceil(i.lohLeft / 60) .. " min") or "Lay on Hands ready")
  end
  local d = A.Duty(A.Plan(), A.Me())
  parts[#parts + 1] = "plan: " .. (d or "nothing for you")
  return table.concat(parts, " · ")
end

local function help()
  say("/aw - open the duty sheet   /aw fill - plan the empty slots   /aw clear - empty plan")
  say("/aw set <paladin> <devotion|retribution|concentration|sanctity|shadow|frost|fire|none>")
  say("/aw judge <paladin> <wisdom|crusader|light|justice|none>   /aw di <paladin> <target|none>   /aw loh <paladin> <target|none>")
  say("/aw profile raid|caster|fire|frost|shadow   /aw dicount 1|2   /aw check - list problems   /aw me - your readiness")
  say("/aw send - share with the group's Aurawise   /aw post - post to party/raid chat   /aw whisper - whisper paladins without Aurawise")
  say("/aw remind on|off - note when you run the wrong aura   /aw sound on|off   /aw auto on|off - open the sheet when a plan arrives")
  say("/aw off | on - pause or resume on this character")
end
A.Help = help

local function onoff(v) return v and "on" or "off" end

function A.Slash(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local a1, a2 = rest:match("^(%S*)%s*(.-)$")
  if cmd == "help" or cmd == "?" then help(); return end
  if cmd == "off" or cmd == "pause" then
    A.char.paused = true; queue = {}; if A.Hide then A.Hide() end
    say("paused on this character. /aw on to resume."); return
  elseif cmd == "on" or cmd == "resume" then
    A.char.paused = nil; say("on again."); A.Broadcast(true); return
  end
  if A.Paused() then say("paused \226\128\147 /aw on to resume."); return end
  local roster = A.Roster()
  local plan = A.Plan()
  local function who(typed)
    local n = A.Resolve(roster, typed)
    if not n then say(("No group member called '%s'."):format(typed or "")) end
    return n
  end
  if cmd == "" then
    if A.Toggle then A.Toggle() else say(A.Status()) end
  elseif cmd == "fill" or cmd == "plan" then
    local p = A.Fill()
    local d = A.Duty(p, A.Me())
    say(("plan filled for %d paladin%s."):format(#A.Paladins(roster), #A.Paladins(roster) == 1 and "" or "s") .. (d and (" You: " .. d .. ".") or ""))
  elseif cmd == "clear" then
    A.SetPlan(A.NewPlan(A.db.profile), A.Me()); say("plan cleared.")
  elseif cmd == "set" or cmd == "aura" then
    local n = who(a1); if not n then return end
    local k = A.ParseAura(a2)
    if k == nil then say("Unknown aura '" .. (a2 or "") .. "'."); return end
    plan.aura[n] = k or nil; A.SetPlan(plan, A.Me())
    say(n .. ": " .. (k and A.AURA[k].name or "no aura") .. ".")
  elseif cmd == "judge" then
    local n = who(a1); if not n then return end
    local k = A.ParseJudge(a2)
    if k == nil then say("Unknown judgement '" .. (a2 or "") .. "'."); return end
    plan.judge[n] = k or nil; A.SetPlan(plan, A.Me())
    say(n .. ": " .. (k and A.JUDGE[k].name or "no judgement") .. ".")
  elseif cmd == "di" or cmd == "loh" then
    local n = who(a1); if not n then return end
    local field = cmd == "di" and plan.di or plan.loh
    if a2 == "" or a2:lower() == "none" then field[n] = nil
    else
      local t = who(a2); if not t then return end
      if t == n then say("A paladin cannot target itself with that."); return end
      field[n] = t
    end
    A.SetPlan(plan, A.Me())
    say(("%s: %s %s."):format(n, cmd == "di" and "Divine Intervention" or "Lay on Hands", field[n] and ("on " .. field[n]) or "not planned"))
  elseif cmd == "profile" then
    local p = A.PROFILES[(a1 or ""):lower()]
    if not p then say("Profiles: raid, caster, fire, frost, shadow (now " .. A.db.profile .. ")."); return end
    A.db.profile = p.key; plan.profile = p.key; A.SetPlan(plan, A.Me())
    say("profile: " .. p.label .. ". /aw fill to replan.")
  elseif cmd == "dicount" then
    local n = tonumber(a1)
    if n ~= 1 and n ~= 2 then say("/aw dicount 1|2"); return end
    A.db.diCount = n; say("Divine Intervention plans: " .. n .. ".")
  elseif cmd == "check" then
    local issues = A.Check(plan, roster, A.CurrentFn())
    if #issues == 0 then say("the plan looks fine.") end
    for _, i in ipairs(issues) do say((i.level == "warn" and "|cffff8040!|r " or "- ") .. i.text) end
  elseif cmd == "me" or cmd == "status" then
    say(A.Status())
  elseif cmd == "send" then
    local n = A.SendPlan()
    if n > 0 then say("plan sent to the group's Aurawise.") end
  elseif cmd == "post" then
    local n = A.Post()
    if n == 0 and A.InGroup() then say("the plan is empty: /aw fill first.") end
  elseif cmd == "whisper" then
    local n = A.WhisperDuties()
    say(("whispered %d paladin%s without Aurawise."):format(n, n == 1 and "" or "s"))
  elseif cmd == "remind" or cmd == "sound" then
    local key = cmd
    A.db[key] = a1:lower() ~= "off"
    say(cmd .. " " .. onoff(A.db[key]) .. ".")
  elseif cmd == "auto" then
    A.db.autoOpen = a1:lower() ~= "off"
    say("open the sheet when a plan arrives: " .. onoff(A.db.autoOpen) .. ".")
  else help() end
end

-- Events -------------------------------------------------------------------------------------
local wasInGroup = false
function A.OnRoster()
  local ing = A.InGroup()
  if ing and not wasInGroup and not A.Paused() then SendAddon("Q", groupChannel()) end
  wasInGroup = ing
  if ing then
    if C_Timer and C_Timer.After then C_Timer.After(2, function() A.Broadcast() end) else A.Broadcast() end
  end
  A.Changed()
end

-- Saved plan from disk: only known keys and plain names survive (a damaged file never breaks the sheet).
function A.SanitizePlan(p)
  if type(p) ~= "table" then return nil end
  local out = A.NewPlan(A.PROFILES[p.profile] and p.profile or "raid")
  out.at = type(p.at) == "number" and p.at or nil
  out.by = type(p.by) == "string" and p.by:sub(1, 64) or nil
  local function names(src, dst, valid)
    if type(src) ~= "table" then return end
    local n = 0
    for k, v in pairs(src) do
      if type(k) == "string" and #k <= 64 and type(v) == "string" and n < 60 and (not valid or valid[v]) and (valid or #v <= 64) then
        dst[k] = v; n = n + 1
      end
    end
  end
  names(p.aura, out.aura, A.AURA); names(p.judge, out.judge, A.JUDGE)
  names(p.di, out.di); names(p.loh, out.loh)
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function A.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= A.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "AURAWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function A.Init()
  AurawiseDB = type(AurawiseDB) == "table" and AurawiseDB or {}
  for k, v in pairs(DEFAULTS) do if type(AurawiseDB[k]) ~= type(v) then AurawiseDB[k] = v end end
  if not A.PROFILES[AurawiseDB.profile] then AurawiseDB.profile = "raid" end
  if AurawiseDB.diCount ~= 1 and AurawiseDB.diCount ~= 2 then AurawiseDB.diCount = 1 end
  A.db = AurawiseDB
  AurawiseCharDB = type(AurawiseCharDB) == "table" and AurawiseCharDB or {}
  A.char = AurawiseCharDB
  if A.char.paused ~= true then A.char.paused = nil end
  A.char.plan = A.SanitizePlan(A.char.plan)
  if A.char.plan and A.char.plan.at and time() - A.char.plan.at > A.STALE_PLAN then A.char.plan = nil end
  quietUntil = now() + A.QUIET
  local reg = api(C_ChatInfo, "RegisterAddonMessagePrefix")
  if reg then pcall(reg, A.PREFIX) end
  for _, ev in ipairs({ "GROUP_ROSTER_UPDATE", "CHAT_MSG_ADDON", "UNIT_AURA", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do
    A.frame:RegisterEvent(ev)
  end
  -- /aurawise always; the short /aw only when nothing else uses it.
  SLASH_AURAWISE1 = "/aurawise"
  if A.SlashFree("/aw") then SLASH_AURAWISE2 = "/aw" else SLASH_AURAWISE2 = nil end
  SlashCmdList.AURAWISE = A.Slash
  wasInGroup = A.InGroup()
end

function A.OnEvent(_, e, a1, a2, a3, a4)
  if hasSecret(a1, a2, a3, a4) then return end
  if e == "PLAYER_LOGIN" then A.Init()
  elseif not A.db then return
  elseif e == "CHAT_MSG_ADDON" then A.OnAddonMessage(a1, a2, a3, a4)
  elseif e == "GROUP_ROSTER_UPDATE" then A.OnRoster()
  elseif e == "PLAYER_ENTERING_WORLD" then quietUntil = now() + A.QUIET; A.OnRoster()
  elseif e == "UNIT_AURA" then
    if a1 == "player" then A.CheckSelf() end
  elseif e == "PLAYER_REGEN_ENABLED" then
    A.Flush(); A.CheckSelf(true)
  end
end

A.frame = CreateFrame("Frame")
A.frame:RegisterEvent("PLAYER_LOGIN")
A.frame:SetScript("OnEvent", A.OnEvent)
