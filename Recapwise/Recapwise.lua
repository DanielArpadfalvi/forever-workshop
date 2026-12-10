-- Recapwise: what killed you, without a combat log.
-- Keeps the last seconds of damage and heals for you and your party (UNIT_COMBAT), who was attacking (enemy nameplates
-- targeting the victim), health over time and debuffs, and turns a death into a short recap with careful hints.
-- Writes to party chat only when you click Share.

local R = _G.Recapwise
R.VERSION = "0.1.3"

-- The Forever client hides combat values from addons ("secret" values): they cannot be compared, joined or used in
-- arithmetic. A hidden value is skipped and remembered as "hidden", so the recap says it is incomplete.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function num(v) if isSecret(v) or type(v) ~= "number" then return nil end return v end

local db
local state = { buf = {}, attackers = {}, dead = {}, last = nil, hiddenAt = {} }
R.state = state

local function now() return GetTime() end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe06060Recapwise:|r " .. msg) end
R.say = say

local function nameOf(unit) local n = UnitName(unit); return n end

local function buffer(unit)
  local b = state.buf[unit]
  if not b then b = {}; state.buf[unit] = b end
  return b
end

local function trim(b)
  local limit = now() - R.KEEP
  while b[1] and b[1].t < limit do table.remove(b, 1) end
end

function R.SchoolName(bits)
  bits = tonumber(bits) or 1
  if R.SCHOOLS[bits] then return R.SCHOOLS[bits] end
  local parts = {}
  for _, b in ipairs({ 1, 2, 4, 8, 16, 32, 64 }) do
    if bits % (b * 2) >= b then parts[#parts + 1] = R.SCHOOLS[b] end
  end
  return #parts > 0 and table.concat(parts, "/") or "Physical"
end

-- Enemies whose target is this unit, from nameplates and your target: { name = { count, level, classification } }.
function R.AttackersOf(unit)
  local out = {}
  local function yes(v) return v ~= nil and not isSecret(v) and v and true or false end
  local function check(u)
    if UnitExists and not yes(UnitExists(u)) then return end
    local n = UnitName(u)
    if type(n) ~= "string" or isSecret(n) or n == "" then return end
    if UnitCanAttack and not yes(UnitCanAttack("player", u)) then return end
    if UnitIsDead and (function() local d = UnitIsDead(u); return isSecret(d) or d end)() then return end
    if not (UnitIsUnit and yes(UnitIsUnit(u .. "target", unit))) then return end
    local cls = UnitClassification and UnitClassification(u)
    local e = out[n] or { count = 0, level = num(UnitLevel and UnitLevel(u)) or 0, class = (type(cls) == "string" and not isSecret(cls)) and cls or "normal" }
    e.count = e.count + 1
    out[n] = e
  end
  local seen = false
  if C_NamePlate and C_NamePlate.GetNamePlates then
    for _, plate in ipairs(C_NamePlate.GetNamePlates()) do
      local u = plate.namePlateUnitToken or (plate.UnitFrame and plate.UnitFrame.unit)
      if u then check(u); seen = true end
    end
  end
  if not seen then check("target") end
  return out
end

-- Events in ----------------------------------------------------------------------------------------------------------
local TRACK = {}
for _, u in ipairs(R.UNITS) do TRACK[u] = true end

function R.OnCombat(unit, action, flags, amount, school)
  if type(unit) ~= "string" or isSecret(unit) then return end
  if not TRACK[unit] or (unit ~= "player" and not db.party) then return end
  if state.dead[unit] then return end
  if isSecret(action) or isSecret(flags) or isSecret(amount) or isSecret(school) or type(action) ~= "string" then
    state.hiddenAt[unit] = now()
    return
  end
  local b = buffer(unit)
  trim(b)
  local hp, max = num(UnitHealth(unit)), num(UnitHealthMax(unit))
  if not hp or not max then state.hiddenAt[unit] = now() end
  local e = { t = now(), action = action, flags = type(flags) == "string" and flags or "", amount = tonumber(amount) or 0, school = tonumber(school) or 1,
    hp = hp, max = max }
  if action == "WOUND" and e.amount > 0 then
    local att = R.AttackersOf(unit)
    e.attackers = att
    local a = state.attackers[unit] or {}
    for n, info in pairs(att) do
      local prev = a[n]
      if not prev or info.count >= prev.count then a[n] = { count = info.count, level = info.level, class = info.class, t = now() }
      else prev.t = now() end
    end
    state.attackers[unit] = a
  end
  b[#b + 1] = e
end

function R.OnHealth(unit)
  if type(unit) ~= "string" or isSecret(unit) or not TRACK[unit] then return end
  local dg, feign = UnitIsDeadOrGhost(unit), UnitIsFeignDeath and UnitIsFeignDeath(unit)
  if isSecret(dg) or isSecret(feign) then return end
  local dead = dg and not feign
  if not dead and not state.dead[unit] and (unit == "player" or db.party) then
    local b = buffer(unit)
    local last = b[#b]
    local hp, max = num(UnitHealth(unit)), num(UnitHealthMax(unit))
    if not hp or not max then
      state.hiddenAt[unit] = now()
    elseif not (last and last.action == "HP" and last.hp == hp and last.max == max) then
      trim(b)
      b[#b + 1] = { t = now(), action = "HP", hp = hp, max = max, amount = 0, flags = "", school = 1 }
    end
  end
  if dead and not state.dead[unit] then
    state.dead[unit] = true
    return R.OnDeath(unit)
  elseif not dead and state.dead[unit] then
    state.dead[unit] = nil
    state.buf[unit] = {}
    state.attackers[unit] = {}
    state.hiddenAt[unit] = nil
  end
end

-- Units that are already dead (after a /reload, or a new party member) are not new deaths.
function R.SeedDead(onlyParty)
  for _, u in ipairs(R.UNITS) do
    if not (onlyParty and u == "player") then
      local dg = UnitIsDeadOrGhost and UnitIsDeadOrGhost(u)
      state.dead[u] = (dg and not isSecret(dg)) and true or nil
    end
  end
end

-- Recap ------------------------------------------------------------------------------------------------------------------
function R.Build(unit)
  local b = buffer(unit)
  local tDeath = now()
  local from = tDeath - R.WINDOW
  local ev = {}
  for _, e in ipairs(b) do if e.t >= from then ev[#ev + 1] = e end end
  local who, zone = nameOf(unit), GetRealZoneText and GetRealZoneText() or ""
  if type(who) ~= "string" or isSecret(who) then who = unit end
  if type(zone) ~= "string" or isSecret(zone) then zone = "" end
  local rec = { who = who, unit = unit, t = time and time() or 0, zone = zone,
    hidden = (state.hiddenAt[unit] and state.hiddenAt[unit] >= from) and true or nil,
    level = num(UnitLevel(unit)), damage = 0, heals = 0, bySchool = {}, hits = 0, crits = 0, crushing = 0, avoided = 0,
    biggest = nil, events = {}, attackers = {}, debuffs = {}, hints = {} }
  local top
  for _, e in ipairs(ev) do
    local rel = e.t - tDeath
    -- health just before this event: a hit's amount is added back (UnitHealth may already include it)
    local before = e.hp and (e.action == "WOUND" and e.hp + e.amount or e.hp)
    if e.max and e.max > 0 and before and before > 0 then
      local pct = math.min(100, math.floor(before * 100 / e.max + 0.5))
      if not top or pct >= top.pct then top = { pct = pct, rel = rel } end
    end
    if e.action == "HP" then
      -- health sample only
    elseif e.action == "WOUND" and e.amount > 0 then
      rec.damage = rec.damage + e.amount
      rec.hits = rec.hits + 1
      local s = R.SchoolName(e.school)
      rec.bySchool[s] = (rec.bySchool[s] or 0) + e.amount
      if e.flags:find("CRITICAL") then rec.crits = rec.crits + 1 end
      if e.flags:find("CRUSHING") then rec.crushing = rec.crushing + 1 end
      if not rec.biggest or e.amount > rec.biggest.amount then rec.biggest = { amount = e.amount, school = s, rel = rel, flags = e.flags } end
    elseif e.action == "HEAL" then
      rec.heals = rec.heals + e.amount
    elseif e.action ~= "WOUND" then
      rec.avoided = rec.avoided + 1
    end
    if e.action ~= "HP" then
      rec.events[#rec.events + 1] = { rel = rel, action = e.action, amount = e.amount, school = R.SchoolName(e.school), flags = e.flags,
        pct = (e.hp and e.max and e.max > 0) and math.floor(e.hp * 100 / e.max + 0.5) or nil }
    end
  end
  if top then rec.fromPct, rec.span = top.pct, -top.rel end
  local list = {}
  for n, a in pairs(state.attackers[unit] or {}) do
    if a.t >= from then list[#list + 1] = { name = n, count = a.count, level = a.level, class = a.class } end
  end
  table.sort(list, function(x, y) if x.count ~= y.count then return x.count > y.count end return x.name < y.name end)
  rec.attackers = list
  for i = 1, 40 do
    local name, count
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
      local ok, d = pcall(C_UnitAuras.GetAuraDataByIndex, unit, i, "HARMFUL")
      if ok and type(d) == "table" then name, count = d.name, d.applications end
    elseif UnitDebuff then
      local ok, n, _, c = pcall(UnitDebuff, unit, i)
      if ok then name, count = n, c end
    end
    if name == nil then break end
    if not (issecretvalue and (issecretvalue(name) or issecretvalue(count))) and type(name) == "string" then
      count = type(count) == "number" and count or nil
      rec.debuffs[#rec.debuffs + 1] = (count and count > 1) and (name .. " x" .. count) or name
    end
  end
  R.Hints(rec)
  return rec
end

function R.TopSchool(rec)
  local best, amt = nil, 0
  for s, a in pairs(rec.bySchool) do if a > amt or (a == amt and best and s < best) then best, amt = s, a end end
  return best, amt
end

function R.Hints(rec)
  local h = rec.hints
  local you = rec.unit == "player" and "you" or rec.who
  local You = rec.unit == "player" and "You" or rec.who
  local enemies = 0
  for _, a in ipairs(rec.attackers) do enemies = enemies + a.count end
  if enemies >= 3 then h[#h + 1] = string.format("%d enemies were on %s at once. Smaller pulls, or a way out (snare, fear, run) before it starts.", enemies, you) end
  for _, a in ipairs(rec.attackers) do
    if (a.level or 0) < 0 or (rec.level and a.level and a.level - rec.level >= 3) then
      h[#h + 1] = string.format("%s was level %s, far above %s%s.", a.name, (a.level or 0) < 0 and "??" or tostring(a.level), you, rec.crushing > 0 and ", so it could hit with crushing blows" or "")
      break
    end
    if a.class == "elite" or a.class == "rareelite" or a.class == "worldboss" then
      h[#h + 1] = a.name .. " was elite: these are meant for groups."
      break
    end
  end
  -- With hidden numbers the totals are incomplete: no hints built on them.
  if rec.hidden then return h end
  local school, amt = R.TopSchool(rec)
  if school and school ~= "Physical" and rec.damage > 0 and amt * 100 / rec.damage >= 60 then
    h[#h + 1] = string.format("%d%% of the damage was %s. Resistance gear or an interrupt helps against it.", math.floor(amt * 100 / rec.damage + 0.5), school)
  end
  if rec.span and rec.fromPct and rec.fromPct >= 60 and rec.span <= 3 then
    h[#h + 1] = string.format("%s went from %d%% to 0 in %.1f seconds: too fast to react, so the danger was the start of the fight.", You, rec.fromPct, rec.span)
  end
  if rec.heals == 0 and rec.damage > 0 and rec.unit ~= "player" then
    h[#h + 1] = "No heals landed on them in the last seconds."
  end
  return h
end

function R.Line(rec)
  local parts = { string.format("%s died", rec.who) }
  if rec.attackers[1] then
    local names = {}
    for i = 1, math.min(3, #rec.attackers) do
      local a = rec.attackers[i]
      names[#names + 1] = a.count > 1 and (a.count .. "x " .. a.name) or a.name
    end
    parts[#parts + 1] = "to " .. table.concat(names, ", ")
  end
  if rec.damage == 0 then
    if rec.hidden then return table.concat(parts, " ") .. ": the game hid the combat numbers, so no hits could be recorded." end
    return table.concat(parts, " ") .. ": no hits recorded in the last " .. R.WINDOW .. " seconds."
  end
  local s = { string.format("%d damage in %ds", rec.damage, R.WINDOW) }
  if rec.biggest then s[#s + 1] = string.format("biggest hit %d %s%s", rec.biggest.amount, rec.biggest.school, rec.biggest.flags:find("CRITICAL") and " (crit)" or (rec.biggest.flags:find("CRUSHING") and " (crushing)" or "")) end
  if rec.heals > 0 then s[#s + 1] = rec.heals .. " healed" end
  if rec.hidden then s[#s + 1] = "some numbers hidden by the game" end
  return table.concat(parts, " ") .. ": " .. table.concat(s, ", ") .. "."
end

function R.Detail(rec)
  local out = { R.Line(rec) }
  if rec.fromPct and rec.span then out[#out + 1] = string.format("Health: %d%% to 0 in %.1f s.", rec.fromPct, rec.span) end
  local schools = {}
  for s, a in pairs(rec.bySchool) do schools[#schools + 1] = { s, a } end
  table.sort(schools, function(x, y) return x[2] > y[2] end)
  if #schools > 0 then
    local t = {}
    for _, x in ipairs(schools) do t[#t + 1] = string.format("%s %d", x[1], x[2]) end
    out[#out + 1] = "By school: " .. table.concat(t, ", ")
  end
  if rec.crits > 0 or rec.crushing > 0 then out[#out + 1] = string.format("Crits: %d, crushing blows: %d, of %d hits.", rec.crits, rec.crushing, rec.hits) end
  if rec.avoided > 0 then out[#out + 1] = string.format("Avoided: %d (dodge, parry, miss, block, resist).", rec.avoided) end
  if #rec.attackers > 0 then
    local t = {}
    for _, a in ipairs(rec.attackers) do
      t[#t + 1] = string.format("%s%s (level %s%s)", a.count > 1 and (a.count .. "x ") or "", a.name, (a.level or 0) < 0 and "??" or tostring(a.level), (a.class and a.class ~= "normal" and a.class ~= "minus" and a.class ~= "trivial") and (", " .. a.class) or "")
    end
    out[#out + 1] = "Attacking: " .. table.concat(t, ", ")
  else
    out[#out + 1] = "Attacking: unknown (turn on enemy nameplates to see who)."
  end
  if #rec.debuffs > 0 then out[#out + 1] = "Debuffs: " .. table.concat(rec.debuffs, ", ") end
  for _, h in ipairs(rec.hints) do out[#out + 1] = "Hint: " .. h end
  return out
end

-- The last seconds, newest last: "-3.2s  hit 450 Fire (crit)  31%".
local ACTION = { WOUND = "hit", HEAL = "heal", DODGE = "dodged", PARRY = "parried", MISS = "missed", BLOCK = "blocked",
  RESIST = "resisted", ABSORB = "absorbed", IMMUNE = "immune", EVADE = "evaded", DEFLECT = "deflected", REFLECT = "reflected" }
function R.Timeline(rec, limit)
  local out = {}
  local first = math.max(1, #rec.events - (limit or 25) + 1)
  for i = first, #rec.events do
    local e = rec.events[i]
    local what = ACTION[e.action] or e.action:lower()
    local txt = string.format("%5.1fs  %s", e.rel, what)
    if e.amount and e.amount > 0 then txt = txt .. " " .. e.amount end
    if e.action == "WOUND" then
      txt = txt .. " " .. e.school
      if e.flags:find("CRITICAL") then txt = txt .. " (crit)" elseif e.flags:find("CRUSHING") then txt = txt .. " (crushing)" elseif e.flags:find("GLANCING") then txt = txt .. " (glancing)" end
    end
    if e.pct then txt = txt .. "  " .. e.pct .. "%" end
    out[#out + 1] = txt
  end
  return out
end

function R.OnDeath(unit)
  if unit ~= "player" and not db.party then return nil end
  local rec = R.Build(unit)
  if rec.damage == 0 and #rec.events == 0 and unit ~= "player" then return nil end
  if #rec.events > R.MAX_EVENTS then
    local keep = {}
    for i = #rec.events - R.MAX_EVENTS + 1, #rec.events do keep[#keep + 1] = rec.events[i] end
    rec.events = keep
  end
  table.insert(db.deaths, 1, rec)
  while #db.deaths > R.MAX_DEATHS do table.remove(db.deaths) end
  state.last = rec
  if unit == "player" then
    if db.popup and R.ShowRecap then R.ShowRecap(rec) else for _, l in ipairs(R.Detail(rec)) do say(l) end end
  else
    say(R.Line(rec) .. " Type /recap 1 for more.")
  end
  R.Changed("death")
  return rec
end

-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
function R.Lockdown()
  local fn = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not fn then return false end
  local ok, v = pcall(fn)
  return ok and v == true
end

-- The group's own channel: INSTANCE_CHAT in an instance group (dungeon finder, battleground), else RAID or PARTY.
function R.Channel()
  local kind = (IsInRaid and IsInRaid()) and "RAID" or ((IsInGroup and IsInGroup()) and "PARTY" or nil)
  if not kind then return nil end
  local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
  if inst and home and IsInGroup and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return kind
end

-- Cut to at most n bytes without splitting a UTF-8 letter.
function R.Cut(text, n)
  if #text <= n then return text end
  local i = n
  while i > 0 and text:byte(i + 1) and text:byte(i + 1) >= 0x80 and text:byte(i + 1) < 0xC0 do i = i - 1 end
  return text:sub(1, i)
end

-- Share one line with the party. Only on the user's click or command.
function R.Share(rec)
  rec = rec or state.last or db.deaths[1]
  if not rec then return false end
  local kind = R.Channel()
  if not kind then say(R.Line(rec)) return false end
  if R.Lockdown() then say("Chat is locked during this fight; share again afterwards.") return false end
  local text = "[Recapwise] " .. R.Line(rec):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", "/")
  if #text > 255 then text = R.Cut(text, 252) .. "..." end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not send then say(R.Line(rec)) return false end
  return (pcall(send, text, kind))
end

-- Changes and init ---------------------------------------------------------------------------------------------------
local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
function R.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

-- Paused on this character (/recap off): nothing is recorded or shown until /recap on.
function R.Paused() return R.char and R.char.paused and true or false end

local function resetState()
  for _, u in ipairs(R.UNITS) do state.buf[u] = {}; state.attackers[u] = {}; state.dead[u] = nil; state.hiddenAt[u] = nil end
  if R.SeedDead then R.SeedDead() end
end

function R.SetPaused(p)
  R.char.paused = p or nil
  resetState()
  if p and R.HideUI then R.HideUI() end
  say(p and "paused on this character. /recap on to resume." or "on again for this character.")
end

function R.Init()
  if type(RecapwiseCharDB) ~= "table" then RecapwiseCharDB = {} end
  R.char = RecapwiseCharDB
  if type(RecapwiseDB) ~= "table" then RecapwiseDB = {} end
  db = RecapwiseDB
  db.deaths = R.Sanitize(db.deaths)
  for k, v in pairs(R.DEFAULTS) do if type(db[k]) ~= type(v) then db[k] = v end end
  R.db = db
end

-- Saved deaths are untrusted: a fresh list of well-formed records, capped.
R.MAX_EVENTS = 80
function R.Sanitize(list)
  local out = {}
  if type(list) ~= "table" then return out end
  local function n(v, d) return (type(v) == "number" and v == v) and v or d end
  local function s(v, d) return type(v) == "string" and v or d end
  for _, d in ipairs(list) do
    if #out >= R.MAX_DEATHS then break end
    if type(d) == "table" and type(d.who) == "string" and type(d.unit) == "string" then
      local r = { who = d.who, unit = d.unit, t = n(d.t, 0), zone = s(d.zone, ""), level = n(d.level, nil), hidden = d.hidden == true or nil,
        damage = n(d.damage, 0), heals = n(d.heals, 0), hits = n(d.hits, 0), crits = n(d.crits, 0), crushing = n(d.crushing, 0),
        avoided = n(d.avoided, 0), fromPct = n(d.fromPct, nil), span = n(d.span, nil),
        bySchool = {}, events = {}, attackers = {}, debuffs = {}, hints = {} }
      if type(d.biggest) == "table" and type(d.biggest.amount) == "number" then
        r.biggest = { amount = d.biggest.amount, school = s(d.biggest.school, "Physical"), rel = n(d.biggest.rel, 0), flags = s(d.biggest.flags, "") }
      end
      if type(d.bySchool) == "table" then for k, v in pairs(d.bySchool) do if type(k) == "string" and type(v) == "number" then r.bySchool[k] = v end end end
      if type(d.events) == "table" then
        for _, e in ipairs(d.events) do
          if #r.events >= R.MAX_EVENTS then break end
          if type(e) == "table" and type(e.action) == "string" then
            r.events[#r.events + 1] = { rel = n(e.rel, 0), action = e.action, amount = n(e.amount, 0), school = s(e.school, "Physical"), flags = s(e.flags, ""), pct = n(e.pct, nil) }
          end
        end
      end
      if type(d.attackers) == "table" then
        for _, a in ipairs(d.attackers) do
          if type(a) == "table" and type(a.name) == "string" and #r.attackers < 20 then
            r.attackers[#r.attackers + 1] = { name = a.name, count = n(a.count, 1), level = n(a.level, 0), class = s(a.class, "normal") }
          end
        end
      end
      for _, key in ipairs({ "debuffs", "hints" }) do
        if type(d[key]) == "table" then for _, v in ipairs(d[key]) do if type(v) == "string" and #r[key] < 40 then r[key][#r[key] + 1] = v end end end
      end
      out[#out + 1] = r
    end
  end
  return out
end

function R.Stats()
  local killers, zones = {}, {}
  for _, d in ipairs(db.deaths) do
    if d.unit == "player" then
      if d.attackers[1] then killers[d.attackers[1].name] = (killers[d.attackers[1].name] or 0) + 1 end
      zones[d.zone] = (zones[d.zone] or 0) + 1
    end
  end
  local function top(t) local b, n = nil, 0; for k, v in pairs(t) do if v > n or (v == n and b and k < b) then b, n = k, v end end; return b, n end
  local killer, kills = top(killers)
  local zone, zoneDeaths = top(zones)
  return killer, kills, zone, zoneDeaths
end

local HELP = {
  "/recap - your last death in detail (or the window)",
  "/recap <n> - death number n from /recap list",
  "/recap list - recent deaths (you and your party)",
  "/recap share - one line about the last death to party or raid chat",
  "/recap popup | party - open the window on death; recap party deaths",
  "/recap clear - forget all deaths",
  "/recap off | on - pause Recapwise on this character (nothing recorded or shown) / resume",
}

function R.Slash(input)
  local cmd = (input or ""):match("^%s*(.-)%s*$"):lower()
  local n = tonumber(cmd)
  if cmd == "off" or cmd == "pause" then R.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then R.SetPaused(false)
  elseif cmd == "" and R.Paused() then say("paused – /recap on to resume")
  elseif cmd == "" or n then
    local rec = db.deaths[n or 1]
    if not rec then say("No deaths recorded yet. Good.") return end
    if R.ShowRecap then R.ShowRecap(rec) return end
    for _, l in ipairs(R.Detail(rec)) do say(l) end
  elseif cmd == "list" then
    if #db.deaths == 0 then say("No deaths recorded yet.") return end
    for i = 1, math.min(10, #db.deaths) do
      local d = db.deaths[i]
      say(string.format("%d. %s %s - %s", i, date and date("%m-%d %H:%M", d.t) or "", d.zone ~= "" and d.zone or "?", R.Line(d)))
    end
    local killer, k = R.Stats()
    if killer then say(string.format("Your nemesis: %s (%d)", killer, k)) end
  elseif cmd == "share" then
    R.Share()
  elseif cmd == "popup" or cmd == "party" then
    db[cmd] = not db[cmd]
    say(cmd .. " " .. (db[cmd] and "on" or "off") .. ".")
  elseif cmd == "clear" then
    db.deaths = {}; state.last = nil
    say("Forgot all deaths.")
    R.Changed("clear")
  else
    for _, l in ipairs(HELP) do say(l) end
  end
end

-- Is a slash command free (not used by the game or another addon)?
function R.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "RECAPWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Events ------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
R.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "UNIT_COMBAT", "UNIT_HEALTH", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "GROUP_ROSTER_UPDATE" }) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... == "Recapwise" then
      R.Init()
      -- /recapwise always; the short /recap only when nothing else uses it.
      SLASH_RECAPWISE1 = "/recapwise"
      if R.SlashFree("/recap") then SLASH_RECAPWISE2 = "/recap" end
      SlashCmdList.RECAPWISE = R.Slash
    end
  elseif not db or R.Paused() then
    return
  elseif event == "PLAYER_LOGIN" then
    R.SeedDead()
  elseif event == "UNIT_COMBAT" then
    R.OnCombat(...)
  elseif event == "UNIT_HEALTH" then
    R.OnHealth(...)
  elseif event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
    R.OnHealth("player")
  elseif event == "GROUP_ROSTER_UPDATE" then
    -- party slots move when people join or leave: start their buffers fresh
    for _, u in ipairs(R.UNITS) do if u ~= "player" then state.buf[u] = {}; state.attackers[u] = {}; state.hiddenAt[u] = nil end end
    R.SeedDead(true)
  end
end)
