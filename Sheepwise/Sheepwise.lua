-- Sheepwise: a mage's Polymorph sheet for dungeons.
-- * Out of combat, mousing over or targeting a mob tells you whether Polymorph can take it
--   (Humanoid, Beast, Critter), the base spell hit chance from the level gap, and what you noted about it.
-- * Learns, per dungeon, which mobs you met and which of them can be sheeped; you add "immune" notes.
-- * Before the pull: the sheet for this dungeon, a button to put the moon on your target and one to tell the party.
-- Reads only unit name, level, classification and creature type, and only out of combat. Nothing in combat
-- except counting your own Polymorph casts. Nothing is posted unless you press a button.

local S = {}
_G.Sheepwise = S
S.VERSION = "0.1.1"
S.PREFIX = "Sheepwise"

local DEFAULTS = { tooltip = true, auto = true, world = false, icon = 5, zones = {} }
local CHAR_DEFAULTS = { paused = nil }
S.MAX_ZONE_MOBS = 300

local db, cdb
S.closedFor = {}   -- zones whose auto-opened sheet you closed this session

-- Values the 12.x client hides ("secret") are treated as unknown.
local function secret(v) return issecretvalue and issecretvalue(v) or false end
local function str(v) if not secret(v) and type(v) == "string" and v ~= "" then return v end end
local function num(v) if not secret(v) and type(v) == "number" then return v end end
S.str, S.num = str, num

function S.say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd9a8ffSheepwise:|r " .. msg) end
local say = S.say
local function paused() return cdb and cdb.paused and true or false end
S.IsPaused = paused
local function inCombat()
  if InCombatLockdown and InCombatLockdown() then return true end
  if UnitAffectingCombat then
    local ok, c = pcall(UnitAffectingCombat, "player")
    if ok and (secret(c) or c) then return true end
  end
  return false
end
S.InCombat = inCombat

-- API wrappers -------------------------------------------------------------------------------------------
local function call(fn, ...)
  if not fn then return nil end
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
end

local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then return str(call(C_Spell.GetSpellName, id)) end
  if GetSpellInfo then return str((call(GetSpellInfo, id))) end
end

local function knowsSpell(id)
  if IsPlayerSpell then local k = call(IsPlayerSpell, id); if k == true then return true end end
  if C_SpellBook and C_SpellBook.IsSpellKnown then local k = call(C_SpellBook.IsSpellKnown, id); if k == true then return true end end
  if IsSpellKnown then local k = call(IsSpellKnown, id); if k == true then return true end end
  return false
end

local function sendChat(msg, kind)
  if C_ChatInfo and C_ChatInfo.SendChatMessage then return C_ChatInfo.SendChatMessage(msg, kind) end
  if SendChatMessage then return SendChatMessage(msg, kind) end
end

local function sendAddon(msg, kind)
  if C_ChatInfo and C_ChatInfo.SendAddonMessage then return C_ChatInfo.SendAddonMessage(S.PREFIX, msg, kind) end
  if SendAddonMessage then return SendAddonMessage(S.PREFIX, msg, kind) end
end

function S.PlayerClass()
  local _, class = call(UnitClass, "player")
  return str(class)
end
function S.IsMage() return S.PlayerClass() == "MAGE" end

-- Where you are: the instance name inside a dungeon, the zone name outside.
function S.Where()
  local inInst, kind = call(IsInInstance)
  local name
  if inInst and GetInstanceInfo then name = str((call(GetInstanceInfo))) end
  name = name or str(call(GetRealZoneText)) or str(call(GetZoneText))
  local instanced = inInst == true and (kind == "party" or kind == "raid")
  return name, instanced
end

-- Polymorph -------------------------------------------------------------------------------------------------
-- Classic spell IDs and durations against mobs.
S.POLY = {
  { id = 118, rank = 1, dur = 20 },
  { id = 12824, rank = 2, dur = 30 },
  { id = 12825, rank = 3, dur = 40 },
  { id = 12826, rank = 4, dur = 50 },
  { id = 28272, rank = 4, dur = 50, variant = "Pig" },
  { id = 28271, rank = 4, dur = 50, variant = "Turtle" },
}
S.POLY_IDS = {}
for _, p in ipairs(S.POLY) do S.POLY_IDS[p.id] = p end

function S.PolyName() return spellName(118) or "Polymorph" end

-- Is this spell (by ID or by name) one of the Polymorphs?
function S.IsPoly(spellID, name)
  local id = num(spellID)
  if id and S.POLY_IDS[id] then return true end
  name = str(name) or (id and spellName(id))
  if not name then return false end
  local base = S.PolyName()
  return name == base or name:sub(1, #base + 1) == base .. ":"
end

-- Known ranks and variants, best duration.
function S.Known()
  local out, best = {}, 0
  for _, p in ipairs(S.POLY) do
    if knowsSpell(p.id) then
      out[#out + 1] = p
      if p.dur > best then best = p.dur end
    end
  end
  return out, best
end

-- Creature types Polymorph takes, in the client languages we know.
S.SHEEPABLE = {
  Humanoid = true, Beast = true, Critter = true,
  Wildtier = true, Kleintier = true,                   -- deDE (Humanoid is the same)
  ["Humanoïde"] = true, ["Bête"] = true, Bestiole = true, -- frFR
  Humanoide = true, Bestia = true, ["Alimaña"] = true,  -- esES / itIT / ptBR
  ["Гуманоид"] = true, ["Животное"] = true, ["Существо"] = true, -- ruRU
}
-- Verdict from a creature type alone: "Y" can be sheeped, "N" cannot, "?" type unknown.
function S.TypeVerdict(ctype)
  ctype = str(ctype)
  if not ctype then return "?" end
  if S.SHEEPABLE[ctype] then return "Y" end
  return "N"
end

-- Base chance for a spell to land on a mob, from the level gap (classic spell hit table, before gear and
-- talents such as Arcane Focus). Bosses (level -1 / ??) are treated as you + 3.
function S.HitChance(myLevel, mobLevel)
  myLevel, mobLevel = num(myLevel), num(mobLevel)
  if not myLevel or not mobLevel then return nil end
  if mobLevel < 0 then mobLevel = myLevel + 3 end
  local d = mobLevel - myLevel
  if d <= 0 then return math.min(99, 96 - d) end
  if d <= 2 then return 96 - d end
  return math.max(1, 94 - 11 * (d - 2))
end

-- Mob records ---------------------------------------------------------------------------------------------
function S.Zone(name, create)
  if not db or not name then return nil end
  local z = db.zones[name]
  if not z and create then z = {}; db.zones[name] = z end
  return z
end

local function countMobs(z) local n = 0; for _ in pairs(z) do n = n + 1 end; return n end
S.CountMobs = countMobs

-- The verdict for a record: your note wins, then bosses, then the creature type.
-- Returns code ("Y", "N", "?", "IMMUNE", "BOSS") and a short reason.
function S.Verdict(m)
  if not m then return "?", "not seen yet" end
  if m.ov == "immune" then return "IMMUNE", m.shared and "marked immune (shared)" or "you marked it immune" end
  local v = m.v or S.TypeVerdict(m.t)
  if m.ov == "ok" then return "Y", "you marked it sheepable" end
  if v == "Y" and m.boss then return "BOSS", "boss: usually immune" end
  if v == "Y" then return "Y", m.t or "sheepable" end
  if v == "N" then return "N", m.t or "wrong type" end
  return "?", "creature type unknown"
end

-- Reads a unit (target / mouseover / nameplate). Returns a plain table or nil: never in combat, never players,
-- never friendly units, and nothing that the client hides.
function S.ReadUnit(unit)
  if inCombat() then return nil end
  if not call(UnitExists, unit) then return nil end
  local isPlayer = call(UnitIsPlayer, unit)
  if isPlayer ~= false and isPlayer ~= nil then return nil end
  if UnitCanAttack then
    local can = call(UnitCanAttack, "player", unit)
    if can ~= true then return nil end
  end
  if UnitPlayerControlled then
    local pc = call(UnitPlayerControlled, unit)
    if pc ~= false and pc ~= nil then return nil end -- pets and totems of players
  end
  local name = str((call(UnitName, unit)))
  if not name then return nil end
  local ctype = str(call(UnitCreatureType, unit))
  local level = num(call(UnitLevel, unit))
  local class = str(call(UnitClassification, unit))
  return { name = name, t = ctype, level = level, class = class }
end

-- Learns one mob into the zone's sheet. Returns the record (or nil when not recorded).
function S.Learn(info, zone)
  if not info or not zone or not db then return nil end
  local z = S.Zone(zone, true)
  local m = z[info.name]
  if not m then
    if countMobs(z) >= S.MAX_ZONE_MOBS then return nil end
    m = { seen = 0, poly = 0 }
    z[info.name] = m
  end
  m.seen = (m.seen or 0) + 1
  if info.t then m.t = info.t; m.v = S.TypeVerdict(info.t) elseif not m.v then m.v = "?" end
  local lvl = info.level
  if lvl and lvl < 0 then m.boss = true
  elseif lvl then
    if not m.lo or lvl < m.lo then m.lo = lvl end
    if not m.hi or lvl > m.hi then m.hi = lvl end
  end
  if info.class == "worldboss" then m.boss = true end
  if info.class == "elite" or info.class == "rareelite" then m.elite = true end
  m.last = num(call(time))
  return m
end

-- One look per unit and name per minute is enough; mouseover fires constantly.
local lastSeen = {}
function S.Observe(unit, now)
  if not db or paused() then return nil end
  local info = S.ReadUnit(unit)
  if not info then return nil end
  local zone, instanced = S.Where()
  if not zone then return nil end
  if not instanced and not db.world then return info, nil, zone end
  now = now or GetTime()
  local key = zone .. "\001" .. info.name
  if lastSeen[key] and now - lastSeen[key] < 60 then
    return info, S.Zone(zone)[info.name], zone
  end
  lastSeen[key] = now
  return info, S.Learn(info, zone), zone
end
function S.ResetThrottle() lastSeen = {} end

-- Your notes: "immune", "ok" or nil (clear).
function S.SetOverride(zone, name, ov)
  local z = S.Zone(zone, true)
  if not z then return nil end
  local m = z[name]
  if not m then m = { seen = 0, poly = 0, v = "?" }; z[name] = m end
  m.ov = ov
  m.shared = nil
  m.noted = true -- your own call: shared sheets never change it
  return m
end

-- Right-click on a sheet row: auto -> immune -> ok -> auto.
function S.CycleOverride(zone, name)
  local z = S.Zone(zone)
  local m = z and z[name]
  local nextOv = (not m or not m.ov) and "immune" or (m.ov == "immune" and "ok" or nil)
  return S.SetOverride(zone, name, nextOv)
end

-- The sheet: rows sorted with the best sheep targets first.
local ORDER = { Y = 1, BOSS = 3, ["?"] = 4, IMMUNE = 5, N = 6 }
function S.Rows(zone)
  local out = {}
  local z = S.Zone(zone)
  if not z then return out end
  for name, m in pairs(z) do
    local code, why = S.Verdict(m)
    out[#out + 1] = { name = name, m = m, code = code, why = why, rank = ORDER[code] + ((code == "Y" and not m.elite) and 1 or 0) }
  end
  table.sort(out, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.name < b.name
  end)
  return out
end

function S.ZoneSummary(zone)
  local yes, total = 0, 0
  for _, r in ipairs(S.Rows(zone)) do
    total = total + 1
    if r.code == "Y" then yes = yes + 1 end
  end
  return yes, total
end

-- Known zones, sorted, current first.
function S.ZoneList(current)
  local list = {}
  if not db then return list end
  for name in pairs(db.zones) do if name ~= current then list[#list + 1] = name end end
  table.sort(list)
  if current and db.zones[current] then table.insert(list, 1, current) end
  return list
end

-- Tooltip text for a unit: text and colour, or nil when there is nothing to say.
local COLORS = { Y = { 0.5, 1, 0.5 }, N = { 1, 0.45, 0.45 }, IMMUNE = { 1, 0.45, 0.45 }, BOSS = { 1, 0.8, 0.3 }, ["?"] = { 0.8, 0.8, 0.8 } }
S.COLORS = COLORS
function S.TooltipText(unit)
  if not db or paused() or not db.tooltip or not S.IsMage() then return nil end
  local info, m = S.Observe(unit)
  if not info then return nil end
  local rec = m or { t = info.t, v = S.TypeVerdict(info.t), boss = (info.level and info.level < 0) or info.class == "worldboss" or nil }
  if not m then
    local zone = S.Where()
    local z = zone and S.Zone(zone)
    if z and z[info.name] then rec = z[info.name] end
  end
  local code, why = S.Verdict(rec)
  local HEAD = { Y = "Polymorph: yes", ["?"] = "Polymorph: ?", BOSS = "Polymorph: probably not", N = "Polymorph: no", IMMUNE = "Polymorph: no" }
  local head = HEAD[code]
  local text = head .. " (" .. why .. ")"
  if code == "Y" or code == "BOSS" then
    local hit = S.HitChance(num(call(UnitLevel, "player")), info.level)
    if hit and hit < 96 then text = text .. (" \194\183 lands ~%d%%"):format(hit) end
  end
  if m and (m.poly or 0) > 0 then text = text .. (" \194\183 sheeped %dx"):format(m.poly) end
  local c = COLORS[code]
  return text, c[1], c[2], c[3]
end

-- Counting your Polymorph casts (also in combat: just a number, nothing shown) ------------------------------------
local pending = {}
function S.OnCastSent(unit, target, castGUID, spellID)
  if unit ~= "player" or not db then return end
  if not S.IsPoly(spellID) then return end
  local name = str(target)
  local guid = str(castGUID)
  if name and guid then pending[guid] = name end
end

function S.OnCastSucceeded(unit, castGUID, spellID)
  if unit ~= "player" or not db then return end
  local guid = str(castGUID)
  if not guid then return end
  local name = pending[guid]
  pending[guid] = nil
  if not name or not S.IsPoly(spellID) then return end
  local zone = S.Where()
  local z = zone and S.Zone(zone)
  local m = z and z[name]
  if m then m.poly = (m.poly or 0) + 1 end
  return m
end

-- Buttons (only ever on a click or a typed command) ---------------------------------------------------------------
S.ICONS = { "star", "circle", "diamond", "triangle", "moon", "square", "cross", "skull" }

-- The 12.x engine made SetRaidTarget protected (patch 12.0.0, https://warcraft.wiki.gg/wiki/API_SetRaidTarget):
-- an addon may then only mark through a secure button of type "raidtarget". issecretvalue exists only on that engine.
function S.MarkProtected() return type(issecretvalue) == "function" end

-- Puts your raid icon on the target when Polymorph can take it. viaButton: called by the secure Mark button,
-- which sets the icon itself on the 12.x engine. quiet: no chat line (the button's key-down half of a click).
function S.MarkTarget(viaButton, quiet)
  if not db then return false end
  local function tell(msg) if not quiet then say(msg) end end
  if not call(UnitExists, "target") then tell("no target."); return false end
  local info = S.ReadUnit("target")
  if not info then tell("pick a hostile mob out of combat."); return false end
  local zone = S.Where()
  local z = zone and S.Zone(zone)
  local rec = (z and z[info.name]) or { t = info.t, v = S.TypeVerdict(info.t), boss = info.level and info.level < 0 or nil }
  local code, why = S.Verdict(rec)
  if code ~= "Y" then tell(info.name .. ": not a sheep target (" .. why .. ")."); return false end
  if S.MarkProtected() then
    if viaButton then return true end
    tell(("%s can be sheeped. The game lets addons mark only from a button: click Mark target on the sheet, or type /tm %d.")
      :format(info.name, db.icon))
    return false
  end
  if SetRaidTarget then SetRaidTarget("target", db.icon) end
  return true
end

-- PreClick of the secure Mark button (12.x engine): arms it with the icon when the target can be sheeped, disarms it
-- otherwise, so the click itself does the marking. Attributes can only change out of combat.
function S.ArmMark(btn, down)
  if not btn or not db or (InCombatLockdown and InCombatLockdown()) then return false end
  local okm = S.MarkTarget(true, down)
  if okm then
    btn:SetAttribute("unit", "target"); btn:SetAttribute("action", "set"); btn:SetAttribute("marker", db.icon)
    btn:SetAttribute("type", "raidtarget")
  else
    btn:SetAttribute("type", nil)
  end
  return okm
end

local function groupChannel()
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end
S.GroupChannel = groupChannel

-- "Sheeping {moon}: <mob>" to the party or raid.
function S.TellLine()
  if not db then return nil end
  local info = S.ReadUnit("target")
  local icon = "{" .. (S.ICONS[db.icon] or "moon") .. "}"
  if info then return ("Sheeping %s %s - please don't hit it."):format(icon, info.name) end
  return ("I'll sheep %s - please don't hit it."):format(icon)
end
function S.Tell()
  local ch = groupChannel()
  if not ch then say("you're not in a group."); return false end
  sendChat(S.TellLine(), ch)
  return true
end

-- Sharing the sheet with Sheepwise users in the group (addon messages, one per mob) ------------------------------
local function clean(s) return (tostring(s):gsub("[|\001\n]", "")) end
function S.EncodeMob(zone, name, m)
  return table.concat({ "M", clean(zone), clean(name), m.v or "?", clean(m.t or ""), m.ov or "", m.boss and "1" or "", m.elite and "1" or "" }, "|")
end
function S.DecodeMob(msg)
  msg = str(msg)
  if not msg or msg:sub(1, 2) ~= "M|" then return nil end
  local parts = {}
  for p in (msg .. "|"):gmatch("([^|]*)|") do parts[#parts + 1] = p end
  local zone, name, v, t, ov = parts[2], parts[3], parts[4], parts[5], parts[6]
  if not zone or zone == "" or not name or name == "" then return nil end
  if #zone > 80 or #name > 80 then return nil end
  if v ~= "Y" and v ~= "N" and v ~= "?" then return nil end
  if ov ~= "" and ov ~= "immune" and ov ~= "ok" then return nil end
  return { zone = zone, name = name, v = v, t = (t ~= "" and t or nil), ov = (ov ~= "" and ov or nil),
    boss = parts[7] == "1" or nil, elite = parts[8] == "1" or nil }
end

S.SHARE_MAX = 40
function S.Share(zone)
  if not db then return 0 end
  local ch = groupChannel()
  if not ch then say("you're not in a group."); return 0 end
  zone = zone or S.Where()
  local z = zone and S.Zone(zone)
  if not z then say("nothing noted for " .. tostring(zone) .. " yet."); return 0 end
  local n = 0
  for _, r in ipairs(S.Rows(zone)) do
    if n >= S.SHARE_MAX then break end
    sendAddon(S.EncodeMob(zone, r.name, r.m), ch)
    n = n + 1
  end
  say(("shared %d mobs of %s with the group's Sheepwise users."):format(n, zone))
  return n
end

-- Is this sender in my group (and not me)?
local function inMyGroup(sender)
  sender = str(sender)
  if not sender then return false end
  local short = sender:gsub("%-.*$", "")
  local me = str((call(UnitName, "player")))
  if short == me then return false end
  if UnitInParty and call(UnitInParty, short) == true then return true end
  if UnitInRaid and num(call(UnitInRaid, short)) then return true end
  return false
end
S.InMyGroup = inMyGroup

-- Merges a shared mob: fills what you don't know; never overrides your own notes or sightings.
function S.OnAddonMessage(prefix, msg, channel, sender)
  if not db or paused() then return nil end
  if str(prefix) ~= S.PREFIX then return nil end
  if not inMyGroup(sender) then return nil end
  local d = S.DecodeMob(msg)
  if not d then return nil end
  local z = S.Zone(d.zone, true)
  local m = z[d.name]
  if not m then
    if countMobs(z) >= S.MAX_ZONE_MOBS then return nil end
    m = { seen = 0, poly = 0, v = d.v, t = d.t, ov = d.ov, boss = d.boss, elite = d.elite, shared = true }
    z[d.name] = m
    return m
  end
  if (m.v == nil or m.v == "?") and d.v ~= "?" then m.v = d.v; m.t = m.t or d.t end
  if not m.noted and m.ov == nil and d.ov then m.ov = d.ov; m.shared = true end
  if d.boss then m.boss = true end
  if d.elite then m.elite = true end
  return m
end

-- Auto-open on entering a dungeon you have notes for ------------------------------------------------------------------
-- Returns the zone to open, or nil.
function S.AutoOpenZone()
  if not db or paused() or not db.auto or not S.IsMage() or inCombat() then return nil end
  local zone, instanced = S.Where()
  if not zone or not instanced or S.closedFor[zone] then return nil end
  local yes = S.ZoneSummary(zone)
  if yes == 0 then return nil end
  return zone
end

-- Status ---------------------------------------------------------------------------------------------------------------
function S.StatusLines()
  local lines = {}
  local known, best = S.Known()
  if #known == 0 then
    lines[1] = S.IsMage() and "you don't know Polymorph yet (mage trainers teach it from level 8)." or "Polymorph is a mage spell: on this character Sheepwise only keeps the sheets."
  else
    local names = {}
    for _, p in ipairs(known) do names[#names + 1] = p.variant or ("rank " .. p.rank) end
    lines[1] = ("Polymorph: %s, up to %d s on a mob."):format(table.concat(names, ", "), best)
  end
  local zone = S.Where()
  if zone then
    local yes, total = S.ZoneSummary(zone)
    lines[#lines + 1] = ("%s: %d mobs noted, %d can be sheeped."):format(zone, total, yes)
  end
  local zones = 0
  for _ in pairs(db.zones) do zones = zones + 1 end
  lines[#lines + 1] = ("%d places on your sheets. Tooltip %s, auto-open %s, outdoor zones %s, icon {%s}."):format(zones,
    db.tooltip and "on" or "off", db.auto and "on" or "off", db.world and "on" or "off", S.ICONS[db.icon] or "moon")
  if paused() then lines[#lines + 1] = "paused on this character: /sheep on to resume." end
  return lines
end

-- Events ---------------------------------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
S.frame = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:RegisterEvent("PLAYER_TARGET_CHANGED")
ev:RegisterEvent("UNIT_SPELLCAST_SENT")
ev:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")

function S.Init()
  SheepwiseDB = type(SheepwiseDB) == "table" and SheepwiseDB or {}
  SheepwiseCharDB = type(SheepwiseCharDB) == "table" and SheepwiseCharDB or {}
  db, cdb = SheepwiseDB, SheepwiseCharDB
  for k, v in pairs(DEFAULTS) do
    if db[k] == nil then db[k] = (type(v) == "table") and {} or v end
  end
  if type(db.zones) ~= "table" then db.zones = {} end
  if type(db.icon) ~= "number" or db.icon < 1 or db.icon > 8 then db.icon = 5 end
  for k, v in pairs(CHAR_DEFAULTS) do if cdb[k] == nil then cdb[k] = v end end
  S.db, S.cdb = db, cdb
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then call(C_ChatInfo.RegisterAddonMessagePrefix, S.PREFIX)
  elseif RegisterAddonMessagePrefix then call(RegisterAddonMessagePrefix, S.PREFIX) end
end

function S.OnZone()
  local zone = S.AutoOpenZone()
  if zone and S.OpenSheet then S.OpenSheet(zone, true) end
end

ev:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
  if event == "ADDON_LOADED" then
    if a1 == "Sheepwise" then S.Init() end
    return
  end
  if not db then return end
  -- the secure Mark button leaves the sheet as a fight starts (still allowed then) and comes back after it
  if event == "PLAYER_REGEN_DISABLED" then if S.ReleaseMark then S.ReleaseMark() end return end
  if event == "PLAYER_REGEN_ENABLED" then if S.PlaceMark then S.PlaceMark() end return end
  if event == "UNIT_SPELLCAST_SENT" then S.OnCastSent(a1, a2, a3, a4); return end
  if event == "UNIT_SPELLCAST_SUCCEEDED" then S.OnCastSucceeded(a1, a2, a3); return end
  if paused() then return end
  if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    S.OnZone()
  elseif event == "PLAYER_TARGET_CHANGED" then
    S.Observe("target")
    if S.RefreshSheet then S.RefreshSheet() end
  elseif event == "CHAT_MSG_ADDON" then
    if S.OnAddonMessage(a1, a2, a3, a4) and S.RefreshSheet then S.RefreshSheet() end
  end
end)

-- Slash commands -----------------------------------------------------------------------------------------------------------
local ICON_BY_NAME = {}
for i, n in ipairs(S.ICONS) do ICON_BY_NAME[n] = i end

local function targetName()
  local info = S.ReadUnit("target")
  return info and info.name, info
end

SLASH_SHEEPWISE1 = "/sheep"
SLASH_SHEEPWISE2 = "/sheepwise"
SlashCmdList.SHEEPWISE = function(input)
  if not db then return end
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  rest = rest or ""
  local arg = rest:lower()
  if cmd == "off" or cmd == "pause" then
    cdb.paused = true
    if S.CloseSheet then S.CloseSheet() end
    say("paused on this character: no tooltip line, no sheet on its own. /sheep on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    cdb.paused = nil
    say("on again.")
  elseif cmd == "help" or cmd == "?" then
    say("v" .. S.VERSION .. " commands:")
    say("/sheep: open or close the sheet for this place. /sheep status: what you know and the settings")
    say("/sheep check: verdict for your target. /sheep mark: your raid icon on the target if it can be sheeped")
    say("/sheep immune | ok | clear: your note on the target (immune, sheepable, back to automatic)")
    say("/sheep tell: \"Sheeping {moon} <mob>\" to the group. /sheep share: send this place's sheet to the group's Sheepwise users")
    say("/sheep icon <1-8 or star, circle, diamond, triangle, moon, square, cross, skull>")
    say("/sheep tooltip on|off. /sheep auto on|off: open the sheet on entering a dungeon you have notes for")
    say("/sheep world on|off: also note mobs outside dungeons. /sheep forget here | forget all confirm")
    say("/sheep off | on (also pause | resume): pause or resume on this character")
  elseif cmd == "" then
    if paused() then say("paused \226\128\147 /sheep on to resume"); return end
    if S.ToggleSheet then S.ToggleSheet() end
  elseif cmd == "status" then
    for _, l in ipairs(S.StatusLines()) do say(l) end
  elseif cmd == "check" then
    local name, info = targetName()
    if not name then say("target a hostile mob out of combat first."); return end
    local zone = S.Where()
    local z = zone and S.Zone(zone)
    local rec = (z and z[name]) or { t = info.t, v = S.TypeVerdict(info.t), boss = info.level and info.level < 0 or nil }
    local code, why = S.Verdict(rec)
    local hit = S.HitChance(num(call(UnitLevel, "player")), info.level)
    say(("%s: %s (%s)%s"):format(name, code == "Y" and "can be sheeped" or (code == "?" and "unknown" or "not a sheep target"), why,
      hit and (", base hit ~%d%%"):format(hit) or ""))
  elseif cmd == "immune" or cmd == "ok" or cmd == "clear" then
    local name = targetName()
    if not name then say("target the mob first (out of combat)."); return end
    local zone = S.Where()
    if not zone then return end
    S.SetOverride(zone, name, cmd ~= "clear" and cmd or nil)
    say(("%s in %s: %s."):format(name, zone, cmd == "immune" and "marked immune" or (cmd == "ok" and "marked sheepable" or "back to automatic")))
    if S.RefreshSheet then S.RefreshSheet() end
  elseif cmd == "mark" then
    S.MarkTarget()
  elseif cmd == "tell" then
    S.Tell()
  elseif cmd == "share" then
    S.Share()
  elseif cmd == "icon" then
    local i = tonumber(arg) or ICON_BY_NAME[arg]
    if not i or i < 1 or i > 8 then say("icon: 1-8 or star, circle, diamond, triangle, moon, square, cross, skull."); return end
    db.icon = math.floor(i)
    say("raid icon: {" .. S.ICONS[db.icon] .. "}.")
  elseif cmd == "tooltip" or cmd == "auto" or cmd == "world" then
    if arg ~= "on" and arg ~= "off" then say(("/sheep %s on|off (now %s)"):format(cmd, db[cmd] and "on" or "off")); return end
    db[cmd] = (arg == "on")
    say(cmd .. " " .. arg .. ".")
  elseif cmd == "forget" then
    if arg == "here" then
      local zone = S.Where()
      if zone and db.zones[zone] then db.zones[zone] = nil; say("forgot " .. zone .. ".") else say("nothing noted here.") end
    elseif arg == "all confirm" then
      db.zones = {}
      say("all sheets cleared.")
    elseif arg == "all" then
      say("this clears every sheet: type /sheep forget all confirm")
    elseif rest ~= "" and db.zones[rest] then
      db.zones[rest] = nil
      say("forgot " .. rest .. ".")
    else
      say("/sheep forget here | forget <place name> | forget all confirm")
    end
    if S.RefreshSheet then S.RefreshSheet() end
  else
    say("unknown command \"" .. cmd .. "\". /sheep help lists them.")
  end
end
