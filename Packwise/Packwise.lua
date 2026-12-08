-- Packwise: how many come along when I pull this one?
-- When you enter combat, Packwise notes your target and, for the first few seconds, counts the enemies on nameplates
-- that are fighting you or your group. At the end of the fight that count is stored for the creature you pulled.
-- Tooltips then say "Pulls usually 2 (1-3)". Learned from your own fights, account-wide. Turn on enemy nameplates.
Packwise = {}
local P = Packwise
P.VERSION = "0.1.1"
P.WINDOW = 4          -- seconds after the pull that count
P.MAX_SIZES = 12

local defaults = { tooltip = true, mobs = {} }
local pull            -- { name, t, seen = { guid = true } }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe08080Packwise|r " .. msg) end
P.print = print_

local function onUs(unit)
  local t = unit .. "target"
  if not UnitExists(t) then return false end
  if UnitIsUnit(t, "player") or UnitIsUnit(t, "pet") then return true end
  if IsInGroup() then
    for i = 1, GetNumSubgroupMembers() do if UnitIsUnit(t, "party" .. i) then return true end end
  end
  return false
end

-- Count enemies fighting you now (nameplates and target).
function P.Sample()
  if not pull then return 0 end
  local units = { "target" }
  for i = 1, 40 do units[#units + 1] = "nameplate" .. i end
  for _, u in ipairs(units) do
    if UnitExists(u) and UnitCanAttack("player", u) and not UnitIsPlayer(u) and not UnitIsDead(u) and UnitAffectingCombat(u) and onUs(u) then
      local g = UnitGUID(u)
      if g then pull.seen[g] = true end
    end
  end
  local n = 0
  for _ in pairs(pull.seen) do n = n + 1 end
  return n
end

function P.Start()
  if not (UnitExists("target") and UnitCanAttack("player", "target") and not UnitIsPlayer("target")) then pull = nil; return end
  pull = { name = UnitName("target"), t = GetTime(), seen = {} }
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
  if not P.db.tooltip then return end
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

local function help() print_("/pack  worst pulls in this zone  ·  /pack <creature>  its pulls  ·  /pack tooltip on|off  ·  /pack forget") end

function P.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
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
    for name in pairs(P.db.mobs) do
      if name:lower():find(cmd, 1, true) then print_(name .. ": " .. P.Line(name)); return end
    end
    print_("No pulls of \"" .. text .. "\" recorded.")
  end
end

function P.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then P.Init()
  elseif e == "PLAYER_REGEN_DISABLED" then P.Start()
  elseif e == "PLAYER_REGEN_ENABLED" then P.Finish()
  end
end

function P.Init()
  PackwiseDB = PackwiseDB or {}
  for k, v in pairs(defaults) do if PackwiseDB[k] == nil then PackwiseDB[k] = (type(v) == "table") and {} or v end end
  P.db = PackwiseDB
  -- the Forever client (12.x) has no OnTooltipSetUnit; it uses TooltipDataProcessor
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) if tt == GameTooltip then pcall(P.TooltipUnit, tt) end end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", P.TooltipUnit)
  end
  SLASH_PACKWISE1 = "/pack"; SLASH_PACKWISE2 = "/packwise"
  SlashCmdList.PACKWISE = P.Slash
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do P.frame:RegisterEvent(e) end
P.frame:SetScript("OnEvent", P.OnEvent)
