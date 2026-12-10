-- Rarelore: rare creatures, learned from the game.
-- Ships no rare list. Any rare or rare elite you see on a nameplate, as a target or under the mouse is remembered:
-- where, when, its level. Seeing it dead and then alive again gives a respawn time, so the next one can be estimated.
-- Alerts are only for you (chat line and sound), never sent to anyone.
Rarelore = {}
local R = Rarelore
R.VERSION = "0.2.4"
R.ALERT_GAP = 120        -- seconds before the same rare alerts again
R.NEW_SIGHTING = 300     -- a sighting this long after the last one counts as new
R.MAX_SIGHTINGS = 10
R.MAX_RESPAWNS = 6

local defaults = { alert = true, sound = true, pin = true, rares = {} }
local lastAlert = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc080ffRarelore|r " .. msg) end
R.print = print_

local RARE = { rare = true, rareelite = true }

function R.NpcId(guid)
  if not guid then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" then return nil end
  return tonumber(id)
end

-- The server, instance and zone part of a creature GUID ("Creature-0-server-instance-zoneUID-npc-spawn"). Layers
-- (and the world after a server restart) have their own zone UID, so a corpse on one layer and the same rare alive
-- on another say nothing about its respawn time.
function R.SpawnWorld(guid)
  if type(guid) ~= "string" then return nil end
  local kind, _, server, instance, zone = strsplit("-", guid)
  if kind ~= "Creature" or not zone then return nil end
  return server .. "-" .. instance .. "-" .. zone
end

-- "1 time", "2 times"
local function times(n) return n == 1 and "1 time" or (tostring(n) .. " times") end
R.Times = times

local function where()
  local x, y, map
  if C_Map and C_Map.GetBestMapForUnit then
    map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition(map, "player")
    if pos then x, y = math.floor(pos.x * 1000 + 0.5) / 10, math.floor(pos.y * 1000 + 0.5) / 10 end
  end
  return GetZoneText() or "?", GetSubZoneText and GetSubZoneText() or nil, x, y, map
end

-- Put the game's own map waypoint on a rare's last known spot.
function R.Pin(r)
  if not R.db.pin or not (r.map and r.x) then return false end
  if not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
  if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(r.map) then return false end
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(r.map, r.x / 100, r.y / 100))
  if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  return true
end

function R.Ago(sec)
  if sec < 90 then return "just now" end
  if sec < 3600 then return string.format("%d min ago", math.floor(sec / 60 + 0.5)) end
  if sec < 86400 * 2 then return string.format("%.1f h ago", sec / 3600) end
  return string.format("%d days ago", math.floor(sec / 86400))
end

function R.Dur(sec)
  if sec < 3600 then return string.format("%d min", math.max(1, math.floor(sec / 60 + 0.5))) end
  return string.format("%.1f h", sec / 3600)
end

local function addRespawn(r, sec)
  r.respawns = r.respawns or {}
  table.insert(r.respawns, sec)
  while #r.respawns > R.MAX_RESPAWNS do table.remove(r.respawns, 1) end
end

-- Shortest and longest respawn seen. The shortest is the best guess: we only notice spawns when we are there.
function R.RespawnRange(r)
  if not r.respawns or #r.respawns == 0 then return nil end
  local lo, hi = math.huge, 0
  for _, s in ipairs(r.respawns) do lo = math.min(lo, s); hi = math.max(hi, s) end
  return lo, hi
end

-- Paused on this character (/rare off): sightings are still noted silently, nothing is shown.
function R.Paused() return R.char and R.char.paused and true or false end

function R.Alert(npc, r)
  if not R.db.alert or R.Paused() then return end
  local now = time()
  if lastAlert[npc] and now - lastAlert[npc] < R.ALERT_GAP then return end
  lastAlert[npc] = now
  local place = r.x and string.format(" at %s (%d, %d)", r.zone, math.floor(r.x + 0.5), math.floor(r.y + 0.5)) or (" in " .. r.zone)
  print_(string.format("|cffffd200Rare: %s|r (level %s)%s. Seen %s.", r.name, r.level or "?", place, times(r.seen)))
  if R.db.sound and PlaySound then PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master") end
end

local function secret(v) return issecretvalue and issecretvalue(v) end

-- What the game lets us read about a unit. In instances and in combat the 12.x engine can hide ("secret") a
-- unit's GUID, name, level or state; a rare whose GUID, kind or dead state is hidden is skipped this time.
function R.ReadUnit(unit)
  if not unit or secret(unit) then return nil end
  local ok, info = pcall(function()
    local exists = UnitExists(unit)
    if secret(exists) or not exists then return nil end
    local guid = UnitGUID(unit)
    if type(guid) ~= "string" or secret(guid) then return nil end
    local class = UnitClassification(unit)
    if secret(class) or not RARE[class or ""] then return nil end
    local dead = UnitIsDead(unit)
    if secret(dead) then return nil end
    local name, level = UnitName(unit), UnitLevel(unit)
    if type(name) ~= "string" or secret(name) or name == "" then name = nil end
    if type(level) ~= "number" or secret(level) then level = nil end
    return { guid = guid, class = class, dead = dead and true or false, name = name, level = level }
  end)
  return ok and info or nil
end

local function realm()
  local r = GetRealmName and GetRealmName()
  if type(r) ~= "string" or secret(r) then return nil end
  return r
end
R.Realm = realm

-- A kill seen on another realm says nothing about this one (the saved data is shared by the whole account).
local function deathHere(r) return r.lastDeath and (r.deathRealm == nil or r.deathRealm == realm()) end
R.DeathHere = deathHere

-- Look at a unit; returns the record if it is a rare.
function R.Seen(unit)
  if not R.db then return nil end
  local u = R.ReadUnit(unit)
  if not u then return nil end
  local guid = u.guid
  local npc = R.NpcId(guid)
  if not npc then return nil end
  local now = time()
  local r = R.db.rares[npc]
  if not r then r = { seen = 0, sightings = {} }; R.db.rares[npc] = r end
  r.name = u.name or r.name or "?"
  r.level = u.level or r.level
  if type(r.level) == "number" and r.level < 0 then r.level = "??" end
  r.elite = u.class == "rareelite"
  if u.dead then
    if r.deathGuid ~= guid then r.deathGuid = guid; r.lastDeath = now; r.deathRealm = realm() end
    r.lastGuid = guid
    if not r.zone then r.zone, r.sub, r.x, r.y, r.map = where() end
    return r
  end
  local fresh = guid ~= r.lastGuid or not r.lastSeen or now - r.lastSeen > R.NEW_SIGHTING
  -- Alive again with a new GUID after a death we saw on this realm: one respawn measurement per death.
  if r.lastDeath and r.deathGuid ~= guid and r.respawnFrom ~= r.deathGuid then
    -- only when the corpse and the new spawn are in the same world copy (same layer, no restart in between)
    -- (another layer's copy is skipped without using up this death: the next spawn on the kill's layer still counts)
    local w = R.SpawnWorld(guid)
    if w and w == R.SpawnWorld(r.deathGuid) then
      if deathHere(r) then addRespawn(r, now - r.lastDeath) end
      r.respawnFrom = r.deathGuid
    end
  end
  r.lastSeen, r.lastGuid = now, guid
  if fresh then
    r.seen = r.seen + 1
    r.zone, r.sub, r.x, r.y, r.map = where()
    table.insert(r.sightings, { t = now, zone = r.zone, x = r.x, y = r.y })
    while #r.sightings > R.MAX_SIGHTINGS do table.remove(r.sightings, 1) end
    R.Alert(npc, r)
  end
  return r
end

-- Status line for a rare.
function R.Status(r, now)
  now = now or time()
  local parts = {}
  if deathHere(r) and r.lastGuid == r.deathGuid then
    parts[#parts + 1] = "killed " .. R.Ago(now - r.lastDeath)
    local lo = R.RespawnRange(r)
    if lo then
      local left = r.lastDeath + lo - now
      parts[#parts + 1] = left > 0 and ("back in about " .. R.Dur(left)) or "may be up again"
    end
  elseif r.lastSeen then
    parts[#parts + 1] = "seen alive " .. R.Ago(now - r.lastSeen)
  end
  local lo, hi = R.RespawnRange(r)
  if lo then parts[#parts + 1] = (lo == hi or hi - lo < 60) and ("respawn " .. R.Dur(lo)) or ("respawn " .. R.Dur(lo) .. "-" .. R.Dur(hi)) end
  return table.concat(parts, ", ")
end

function R.List()
  local out = {}
  for npc, r in pairs(R.db.rares) do out[#out + 1] = { npc = npc, r = r } end
  table.sort(out, function(a, b) return (a.r.lastSeen or 0) > (b.r.lastSeen or 0) end)
  return out
end

local function place(r)
  if r.x then return string.format("%s (%d, %d)", r.zone or "?", math.floor(r.x + 0.5), math.floor(r.y + 0.5)) end
  return r.zone or "?"
end

local function find(text)
  text = text:lower()
  for _, e in ipairs(R.List()) do
    if e.r.name and e.r.name:lower():find(text, 1, true) then return e end
  end
end

local function help()
  if SLASH_RARELORE2 ~= "/rare" then print_("(/rare belongs to another addon here: use /rarelore instead of /rare)") end
  print_("/rare  list  ·  /rare <name>  details  ·  /rare zone  rares in this zone  ·  /rare alert on|off  ·  /rare sound on|off  ·  /rare pin on|off  ·  /rare forget <name|all>")
  print_("/rare off  pause on this character (no alerts, sounds or tooltip lines; sightings are still noted quietly)  ·  /rare on  resume")
end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then R.char.paused = true; print_("paused on this character. /rare on to resume.")
  elseif cmd == "on" or cmd == "resume" then R.char.paused = nil; print_("on again for this character.")
  elseif text == "" and R.Paused() then print_("paused – /rare on to resume")
  elseif text == "" or cmd == "zone" then
    local zone = cmd == "zone" and GetZoneText() or nil
    local n = 0
    for _, e in ipairs(R.List()) do
      if not zone or e.r.zone == zone then
        n = n + 1
        if n <= 12 then print_(string.format("|cffffffff%s|r%s, %s: %s", e.r.name or "?", e.r.elite and " (elite)" or "", place(e.r), R.Status(e.r))) end
      end
    end
    if n == 0 then print_(zone and ("No rares known in " .. zone .. ".") or "No rares seen yet. They are remembered when you see them.") end
    if n > 12 then print_(string.format("+%d more", n - 12)) end
  elseif cmd == "alert" then R.db.alert = arg ~= "off"; print_("Alerts " .. (R.db.alert and "on" or "off"))
  elseif cmd == "pin" then R.db.pin = arg ~= "off"; print_("Map pins " .. (R.db.pin and "on" or "off"))
  elseif cmd == "sound" then R.db.sound = arg ~= "off"; print_("Sound " .. (R.db.sound and "on" or "off"))
  elseif cmd == "forget" then
    if arg == "all" then R.db.rares = {}; print_("Forgot all rares.")
    else
      local e = arg ~= "" and find(arg)
      if e then R.db.rares[e.npc] = nil; print_("Forgot " .. (e.r.name or "?") .. ".") else print_("Not found: " .. arg) end
    end
  else
    local e = find(text)
    if not e then print_("No rare called \"" .. text .. "\" seen yet."); return end
    local r = e.r
    local pinned = R.Pin(r)
    print_(string.format("|cffffffff%s|r level %s%s, seen %s. %s%s", r.name, r.level or "?", r.elite and " elite" or "", times(r.seen), R.Status(r), pinned and " (last spot pinned on the map)" or ""))
    for i = #r.sightings, math.max(1, #r.sightings - 4), -1 do
      local s = r.sightings[i]
      print_(string.format("   %s  %s", R.Ago(time() - s.t), s.x and string.format("%s (%d, %d)", s.zone, math.floor(s.x + 0.5), math.floor(s.y + 0.5)) or s.zone))
    end
  end
end

-- Extra tooltip line on rare units.
function R.TooltipUnit(tt)
  if R.Paused() then return end
  local _, unit = tt:GetUnit()
  if unit and issecretvalue and issecretvalue(unit) then return end
  local guid = unit and UnitGUID(unit)
  if issecretvalue and issecretvalue(guid) then return end
  local npc = guid and R.NpcId(guid)
  local r = npc and R.db.rares[npc]
  if r and r.seen > 0 then
    local s = R.Status(r)
    tt:AddLine(string.format("Rarelore: seen %s%s", times(r.seen), s ~= "" and (", " .. s) or ""), 0.75, 0.5, 1)
  end
end

function R.OnEvent(_, e, unit)
  if e == "PLAYER_LOGIN" then R.Init()
  elseif e == "PLAYER_TARGET_CHANGED" then R.Seen("target")
  elseif e == "UPDATE_MOUSEOVER_UNIT" then R.Seen("mouseover")
  elseif e == "NAME_PLATE_UNIT_ADDED" then R.Seen(unit)
  elseif e == "UNIT_HEALTH" and unit == "target" then
    local ok, dead = pcall(UnitIsDead, "target")
    if ok and not secret(dead) and dead then R.Seen("target") end
  end
end

-- Is a slash command already registered by another addon (or the game)?
function R.SlashTaken(cmd)
  for key in pairs(SlashCmdList or {}) do
    if key ~= "RARELORE" then
      for i = 1, 20 do
        local v = _G["SLASH_" .. key .. i]
        if v == nil then break end
        if type(v) == "string" and v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function R.Init()
  RareloreDB = RareloreDB or {}
  for k, v in pairs(defaults) do if RareloreDB[k] == nil then RareloreDB[k] = (type(v) == "table") and {} or v end end
  R.db = RareloreDB
  if type(RareloreCharDB) ~= "table" then RareloreCharDB = {} end
  R.char = RareloreCharDB
  -- the Forever client (12.x) has no OnTooltipSetUnit; it uses TooltipDataProcessor
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) if tt == GameTooltip then pcall(R.TooltipUnit, tt) end end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", R.TooltipUnit)
  end
  -- /rarelore always; the short /rare only when no other addon has claimed it
  SLASH_RARELORE1 = "/rarelore"
  SLASH_RARELORE2 = (not R.SlashTaken("/rare")) and "/rare" or nil
  SlashCmdList.RARELORE = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED", "UNIT_HEALTH" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
