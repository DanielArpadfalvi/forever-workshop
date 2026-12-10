-- Zonewise: is this zone right for my level, and where should I go next?
-- Uses the classic level ranges of the outdoor zones. When you enter a zone that is far above your level, or one that
-- gives you little experience any more, one line tells you, out of combat, once per zone and session. /zones lists the
-- zones for your level, without the other faction's home zones. If Forever changed a range, /zones still gives a guide.
Zonewise = {}
local Z = Zonewise
Z.VERSION = "0.1.4"
Z.CMD = "/zones"   -- the command shown in help; /zonewise when another addon already owns /zones

-- Is a slash command free (not used by the game or another addon)?
function Z.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.ZONEWISE then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "ZONEWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /zonewise always; the short /zones only when nothing else uses it
function Z.RegisterSlash()
  SLASH_ZONEWISE1 = "/zonewise"
  if Z.SlashFree("/zones") then SLASH_ZONEWISE2 = "/zones"; Z.CMD = "/zones" else SLASH_ZONEWISE2 = nil; Z.CMD = "/zonewise" end
end
Z.MARGIN = 3
Z.AGAIN = 2 * 3600   -- the same zone is mentioned again after this long (also across /reload and relog)

-- name = { min, max, home faction ("Alliance"/"Horde"/nil for contested) }
Z.ZONES = {
  ["Elwynn Forest"] = { 1, 10, "Alliance" }, ["Dun Morogh"] = { 1, 10, "Alliance" }, ["Teldrassil"] = { 1, 10, "Alliance" },
  ["Durotar"] = { 1, 10, "Horde" }, ["Mulgore"] = { 1, 10, "Horde" }, ["Tirisfal Glades"] = { 1, 10, "Horde" },
  ["Westfall"] = { 10, 20, "Alliance" }, ["Loch Modan"] = { 10, 20, "Alliance" }, ["Darkshore"] = { 10, 20, "Alliance" },
  ["The Barrens"] = { 10, 25, "Horde" }, ["Silverpine Forest"] = { 10, 20, "Horde" },
  ["Redridge Mountains"] = { 15, 25, "Alliance" }, ["Stonetalon Mountains"] = { 15, 27 },
  ["Ashenvale"] = { 18, 30 }, ["Duskwood"] = { 18, 30, "Alliance" }, ["Wetlands"] = { 20, 30, "Alliance" },
  ["Hillsbrad Foothills"] = { 20, 30 }, ["Thousand Needles"] = { 25, 35 },
  ["Alterac Mountains"] = { 30, 40 }, ["Arathi Highlands"] = { 30, 40 }, ["Desolace"] = { 30, 40 },
  ["Stranglethorn Vale"] = { 30, 45 }, ["Dustwallow Marsh"] = { 35, 45 }, ["Badlands"] = { 35, 45 },
  ["Swamp of Sorrows"] = { 35, 45 }, ["Feralas"] = { 40, 50 }, ["The Hinterlands"] = { 40, 50 }, ["Tanaris"] = { 40, 50 },
  ["Searing Gorge"] = { 43, 50 }, ["Azshara"] = { 45, 55 }, ["Blasted Lands"] = { 45, 55 }, ["Un'Goro Crater"] = { 48, 55 },
  ["Felwood"] = { 48, 55 }, ["Burning Steppes"] = { 50, 58 }, ["Western Plaguelands"] = { 51, 58 },
  ["Eastern Plaguelands"] = { 53, 60 }, ["Winterspring"] = { 55, 60 }, ["Silithus"] = { 55, 60 }, ["Deadwind Pass"] = { 55, 60 },
}

local defaults = { notify = true, told = {} }
local told = {}      -- zone -> time told, for this character (saved)
local pending

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffa0e070Zonewise|r " .. msg) end
Z.print = print_

local function range(z) return string.format("%d-%d", z[1], z[2]) end

-- "high", "low" or nil for a zone at a level.
function Z.Fit(name, level)
  local z = Z.ZONES[name]
  if not z then return nil end
  if z[1] > level + Z.MARGIN then return "high" end
  if z[2] < level - Z.MARGIN then return "low" end
  return "ok"
end

-- Paused per character: no zone notes.
function Z.Paused() return Z.char ~= nil and Z.char.paused == true end

function Z.Enter()
  pending = nil
  if not Z.db.notify or Z.Paused() then return nil end
  local name, level = GetRealZoneText(), UnitLevel("player")
  if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) or type(level) ~= "number" then return nil end
  if told[name] and time() - told[name] < Z.AGAIN then return nil end
  local fit = Z.Fit(name, level)
  if fit ~= "high" and fit ~= "low" then return fit end
  if fit == "low" and level >= 60 then return fit end          -- at max level every zone is "low"; no news
  if InCombatLockdown and InCombatLockdown() then pending = true; return nil end
  told[name] = time()
  local z = Z.ZONES[name]
  if fit == "high" then print_(string.format("|cffff8040%s (%s)|r is dangerous at level %d. " .. Z.CMD .. " lists better places.", name, range(z), level))
  else print_(string.format("%s (%s) gives little experience at level %d. " .. Z.CMD .. " lists better places.", name, range(z), level)) end
  return fit
end

-- Zones for a level: { name, min, max }, closest fit first.
function Z.For(level, faction)
  local enemy = faction == "Alliance" and "Horde" or (faction == "Horde" and "Alliance" or nil)
  local out = {}
  for name, z in pairs(Z.ZONES) do
    if z[3] ~= enemy and z[1] <= level + 1 and z[2] >= math.min(level + 2, 60) then out[#out + 1] = { name = name, min = z[1], max = z[2] } end
  end
  table.sort(out, function(a, b)
    if a.min ~= b.min then return a.min > b.min end
    return a.name < b.name
  end)
  return out
end

local function help()
  print_(Z.CMD .. "  zones for your level  ·  " .. Z.CMD .. " <level>  ·  " .. Z.CMD .. " notify on|off")
  print_(Z.CMD .. " off  pauses zone notes on this character  ·  " .. Z.CMD .. " on  resumes")
end

function Z.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then Z.char.paused = true; pending = nil; print_("Paused on this character. " .. Z.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then Z.char.paused = nil; print_("Resumed.")
  elseif cmd == "notify" then Z.db.notify = arg ~= "off"; print_("Zone notes " .. (Z.db.notify and "on" or "off"))
  elseif cmd == "" or tonumber(cmd) then
    if cmd == "" and Z.Paused() then print_("paused – " .. Z.CMD .. " on to resume") end
    local level = tonumber(cmd) or UnitLevel("player")
    if type(level) ~= "number" or level ~= level then print_("Your level is not known yet; try " .. Z.CMD .. " <level>."); return end
    level = math.max(1, math.min(60, math.floor(level)))
    local list = Z.For(level, UnitFactionGroup and UnitFactionGroup("player"))
    if #list == 0 then print_("No outdoor zone listed for level " .. level .. "."); return end
    local parts = {}
    for _, e in ipairs(list) do parts[#parts + 1] = string.format("%s (%d-%d)", e.name, e.min, e.max) end
    print_(string.format("Level %d: %s", level, table.concat(parts, ", ")))
    local here = GetRealZoneText()
    if type(here) ~= "string" or (issecretvalue and issecretvalue(here)) then return end
    local fit = Z.Fit(here, level)
    if fit then print_(string.format("   You are in %s (%s): %s.", here, range(Z.ZONES[here]), fit == "ok" and "a good fit" or (fit == "high" and "too high" or "too low"))) end
  else help() end
end

function Z.OnEvent(_, e, isLogin, isReload)
  if e == "PLAYER_LOGIN" then Z.Init()
  elseif not Z.db then return
  elseif e == "PLAYER_ENTERING_WORLD" and (isLogin == true or isReload == true) then return -- quiet login and /reload
  elseif e == "ZONE_CHANGED_NEW_AREA" or e == "PLAYER_ENTERING_WORLD" then Z.Enter()
  elseif e == "PLAYER_REGEN_ENABLED" then if pending then Z.Enter() end
  end
end

function Z.Init()
  if type(ZonewiseDB) ~= "table" then ZonewiseDB = {} end
  if type(ZonewiseDB.notify) ~= "boolean" then ZonewiseDB.notify = defaults.notify end
  Z.db = ZonewiseDB
  if type(Z.db.told) ~= "table" then Z.db.told = {} end
  if type(ZonewiseCharDB) ~= "table" then ZonewiseCharDB = {} end
  if ZonewiseCharDB.paused ~= nil and ZonewiseCharDB.paused ~= true then ZonewiseCharDB.paused = nil end
  Z.char = ZonewiseCharDB
  local key = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  -- every character's list: only zone -> recent time; empty or broken lists are dropped
  local now = time()
  for k, list in pairs(Z.db.told) do
    if type(k) ~= "string" or type(list) ~= "table" then Z.db.told[k] = nil
    else
      for zone, t in pairs(list) do
        if type(zone) ~= "string" or type(t) ~= "number" or now - t >= Z.AGAIN or t > now then list[zone] = nil end
      end
      if next(list) == nil and k ~= key then Z.db.told[k] = nil end
    end
  end
  Z.db.told[key] = Z.db.told[key] or {}
  told = Z.db.told[key]
  Z.RegisterSlash()
  SlashCmdList.ZONEWISE = Z.Slash
end

Z.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED" }) do Z.frame:RegisterEvent(e) end
Z.frame:SetScript("OnEvent", Z.OnEvent)
