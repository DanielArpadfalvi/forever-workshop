-- Packwise: how many come along when I pull this one?
-- When you enter combat, Packwise notes your target and, for the first few seconds, counts the enemies on nameplates
-- that are fighting you or your group. At the end of the fight that count is stored for the creature you pulled.
-- Tooltips then say "Pulls usually 2 (1-3)". Learned from your own fights, account-wide. Turn on enemy nameplates.
Packwise = {}
local P = Packwise
P.VERSION = "0.1.4"
P.WINDOW = 4          -- seconds after the pull that count
P.MAX_SIZES = 12

local pull            -- { name, t, seen = { guid = true } }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe08080Packwise|r " .. msg) end
P.print = print_

-- Paused on this character (/pack off): no tooltip lines and no pull counting.
function P.Paused() return PackwiseCharDB and PackwiseCharDB.paused and true or false end

local function secret(v) return issecretvalue and issecretvalue(v) end

-- Unit tests in instances can give hidden ("secret") booleans; testing one errors. Callers run this under pcall.
local function yes(v)
  if secret(v) then error("secret", 0) end
  return v
end

local function onUs(unit)
  local t = unit .. "target"
  if not yes(UnitExists(t)) then return false end
  if yes(UnitIsUnit(t, "player")) or yes(UnitIsUnit(t, "pet")) then return true end
  if IsInRaid and IsInRaid() then
    for i = 1, GetNumGroupMembers() do if yes(UnitIsUnit(t, "raid" .. i)) then return true end end
  elseif IsInGroup() then
    for i = 1, GetNumSubgroupMembers() do if yes(UnitIsUnit(t, "party" .. i)) then return true end end
  end
  return false
end

local function fightingUs(u)
  return yes(UnitExists(u)) and yes(UnitCanAttack("player", u)) and not yes(UnitIsPlayer(u)) and not yes(UnitIsDead(u))
    and yes(UnitAffectingCombat(u)) and onUs(u)
end
P.FightingUs = fightingUs

-- Count enemies fighting you now (nameplates and target).
function P.Sample()
  if not pull then return 0 end
  local units = { "target" }
  for i = 1, 40 do units[#units + 1] = "nameplate" .. i end
  for _, u in ipairs(units) do
    local ok, hit = pcall(fightingUs, u)
    if ok and hit then
      local g = UnitGUID(u)
      if type(g) == "string" and not secret(g) then pull.seen[g] = true end
    end
  end
  local n = 0
  for _ in pairs(pull.seen) do n = n + 1 end
  return n
end

function P.Start()
  pull = nil
  local ok, enemy = pcall(function()
    return yes(UnitExists("target")) and yes(UnitCanAttack("player", "target")) and not yes(UnitIsPlayer("target"))
  end)
  if not (ok and enemy) then return end
  local name = UnitName("target")
  if type(name) ~= "string" or secret(name) or name == "" then return end   -- a hidden name cannot be learned
  pull = { name = name, t = GetTime(), seen = {} }
  P.Sample()
  if C_Timer and C_Timer.After then
    for i = 1, P.WINDOW do C_Timer.After(i, function() if pull and GetTime() - pull.t <= P.WINDOW + 0.5 then P.Sample() end end) end
  end
end

function P.Finish()
  if not pull then return nil end
  local n = 0
  for _ in pairs(pull.seen) do n = n + 1 end
  local name = pull.name
  pull = nil
  if n == 0 or not name then return nil end
  local m = P.db.mobs[name] or { sizes = {} }
  P.db.mobs[name] = m
  table.insert(m.sizes, n)
  while #m.sizes > P.MAX_SIZES do table.remove(m.sizes, 1) end
  m.zone = GetZoneText and GetZoneText() or m.zone
  return n
end

-- Typical (median), smallest and largest pull for a creature.
function P.Stats(name)
  local m = P.db.mobs[name]
  if not m or #m.sizes == 0 then return nil end
  local s = {}
  for i, v in ipairs(m.sizes) do s[i] = v end
  table.sort(s)
  return s[math.floor((#s + 1) / 2)], s[1], s[#s], #s
end

function P.Line(name)
  local med, lo, hi, n = P.Stats(name)
  if not med then return nil end
  local range = lo == hi and "" or string.format(" (%d-%d)", lo, hi)
  return string.format("Pulls usually %d%s, seen %d", med, range, n)
end

function P.TooltipUnit(tt)
  if not P.db.tooltip or P.Paused() then return end
  local _, unit = tt:GetUnit()
  if not unit or (issecretvalue and issecretvalue(unit)) or UnitIsPlayer(unit) or not UnitCanAttack("player", unit) then return end
  local name = UnitName(unit)
  if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return end
  local line = P.Line(name)
  if line then
    local med = P.Stats(name)
    if med >= 3 then tt:AddLine(line, 1, 0.4, 0.4) else tt:AddLine(line, 0.88, 0.75, 0.75) end
  end
end

-- The creature a typed name means: an exact name (any case) wins; otherwise the only name containing it, or a sorted
-- list when several do.
function P.Find(text)
  local want = (text or ""):lower()
  if want == "" then return nil end
  local list = {}
  for name in pairs(P.db.mobs) do
    local low = name:lower()
    if low == want then return name end
    if low:find(want, 1, true) then list[#list + 1] = name end
  end
  if #list == 0 then return nil end
  if #list == 1 then return list[1] end
  table.sort(list)
  return list
end

local function help()
  print_("/pack  worst pulls in this zone  ·  /pack <creature>  its pulls  ·  /pack tooltip on|off  ·  /pack forget")
  print_("/pack off  pause Packwise on this character (no tooltip lines, no counting)  ·  /pack on  resume")
end

function P.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    PackwiseCharDB.paused = true; pull = nil
    print_("Paused on this character. /pack on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    PackwiseCharDB.paused = false
    print_("Resumed.")
  elseif cmd == "" and P.Paused() then print_("paused – /pack on to resume")
  elseif cmd == "help" then help()
  elseif cmd == "tooltip" then P.db.tooltip = arg ~= "off"; print_("Tooltip lines " .. (P.db.tooltip and "on" or "off"))
  elseif cmd == "forget" then P.db.mobs = {}; print_("Forgot all pulls.")
  elseif cmd == "" then
    local zone = GetZoneText()
    local list = {}
    for name, m in pairs(P.db.mobs) do
      if m.zone == zone then local med, _, hi = P.Stats(name); if med then list[#list + 1] = { name = name, med = med, hi = hi } end end
    end
    if #list == 0 then print_("No pulls recorded in " .. tostring(zone) .. " yet."); return end
    table.sort(list, function(a, b) if a.med ~= b.med then return a.med > b.med end return a.hi > b.hi end)
    print_(zone .. ", biggest pulls first:")
    for i, e in ipairs(list) do
      if i > 10 then break end
      print_("   " .. e.name .. ": " .. P.Line(e.name))
    end
  else
    local want = text:match("%[(.-)%]") or text   -- a shift-clicked link or a typed name
    local found = P.Find(want)
    if type(found) == "string" then print_(found .. ": " .. P.Line(found))
    elseif found then
      print_("More than one creature fits \"" .. want .. "\":")
      for i, name in ipairs(found) do
        if i > 8 then print_("   ...and " .. (#found - 8) .. " more"); break end
        print_("   " .. name .. ": " .. P.Line(name))
      end
    else print_("No pulls of \"" .. want .. "\" recorded.") end
  end
end

function P.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then P.Init()
  elseif P.Paused() then return
  elseif e == "PLAYER_REGEN_DISABLED" then P.Start()
  elseif e == "PLAYER_REGEN_ENABLED" then P.Finish()
  end
end

-- Saved data from an older version or a hand-edited file: keep only well-formed entries (a broken entry would
-- otherwise raise an error at the end of every fight with that creature).
function P.Sanitize(db)
  local out = { tooltip = true, mobs = {} }
  if type(db) ~= "table" then return out end
  if db.tooltip == false then out.tooltip = false end
  if type(db.mobs) == "table" then
    for name, m in pairs(db.mobs) do
      if type(name) == "string" and name ~= "" and type(m) == "table" and type(m.sizes) == "table" then
        local sizes = {}
        for _, v in ipairs(m.sizes) do
          if type(v) == "number" and v == v and v >= 1 and v <= 40 then sizes[#sizes + 1] = math.floor(v) end
        end
        while #sizes > P.MAX_SIZES do table.remove(sizes, 1) end
        if #sizes > 0 then out.mobs[name] = { sizes = sizes, zone = type(m.zone) == "string" and m.zone or nil } end
      end
    end
  end
  return out
end

-- "/pack" only when no other addon uses it; "/packwise" always.
function P.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.PACKWISE then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "PACKWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function P.Init()
  PackwiseDB = P.Sanitize(PackwiseDB)
  P.db = PackwiseDB
  if type(PackwiseCharDB) ~= "table" then PackwiseCharDB = {} end
  -- the Forever client (12.x) has no OnTooltipSetUnit; it uses TooltipDataProcessor
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) if tt == GameTooltip then pcall(P.TooltipUnit, tt) end end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", P.TooltipUnit)
  end
  SlashCmdList.PACKWISE = P.Slash
  SLASH_PACKWISE1 = "/packwise"
  if not P.SlashTaken("/pack") then SLASH_PACKWISE2 = "/pack" end
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do P.frame:RegisterEvent(e) end
P.frame:SetScript("OnEvent", P.OnEvent)
