-- Rezwise: who is dead, and who still waits for a resurrection?
-- After a fight, if you can resurrect (priest, paladin, shaman, druid) and someone in your group or raid is dead, one
-- line tells you who: the ones still lying there first (you can resurrect them), the ones who released (they are
-- running back) after. /rez lists it any time. Nothing is cast or sent for you.
Rezwise = {}
local R = Rezwise
R.VERSION = "0.1.3"
R.CLASSES = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true }
-- the level each class learns its resurrection (druids only have Rebirth)
R.MIN_LEVEL = { PRIEST = 10, PALADIN = 12, SHAMAN = 12, DRUID = 20 }

local defaults = { notify = true }
local lastKey

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff80e0ffRezwise|r " .. msg) end
R.print = print_

function R.Units()
  local out = {}
  if IsInRaid and IsInRaid() then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do out[#out + 1] = "raid" .. i end
  else
    for i = 1, 4 do out[#out + 1] = "party" .. i end
  end
  return out
end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
-- Unit-state booleans can be secret in instances: test them inside the pcall and treat secret as unknown.
local function test(f, want, ...)
  if not f then return false end
  local args = { ... }
  local ok, v = pcall(function()
    local r = f(unpack(args))
    if secret(r) then return false end
    return r == want
  end)
  return ok and v == true
end
local function yes(f, ...) return test(f, true, ...) end
local function no(f, ...) return test(f, false, ...) end

-- lying (resurrectable here), released, far away (out of sight), rez on the way; each sorted
function R.Dead()
  local lying, released, far, coming = {}, {}, {}, {}
  for _, u in ipairs(R.Units()) do
    if UnitExists(u) then
      local name = UnitName(u)
      if type(name) == "string" and not secret(name) and name ~= UnitName("player") and not yes(UnitIsUnit, u, "player")
        and yes(UnitIsDeadOrGhost, u) and not no(UnitIsConnected, u) and not yes(UnitIsFeignDeath, u) then
        if yes(UnitIsGhost, u) then released[#released + 1] = name
        elseif yes(UnitHasIncomingResurrection, u) then coming[#coming + 1] = name
        elseif no(UnitIsVisible, u) then far[#far + 1] = name
        else lying[#lying + 1] = name end
      end
    end
  end
  table.sort(lying); table.sort(released); table.sort(far); table.sort(coming)
  return lying, released, far, coming
end

function R.Text()
  local lying, released, far, coming = R.Dead()
  if #lying + #released + #far + #coming == 0 then return nil end
  local parts = {}
  if #lying > 0 then parts[#parts + 1] = string.format("|cffffd060%d to resurrect|r: %s", #lying, table.concat(lying, ", ")) end
  if #coming > 0 then parts[#parts + 1] = string.format("being resurrected: %s", table.concat(coming, ", ")) end
  if #far > 0 then parts[#parts + 1] = string.format("far away: %s", table.concat(far, ", ")) end
  if #released > 0 then parts[#parts + 1] = string.format("released: %s", table.concat(released, ", ")) end
  return table.concat(parts, "; "), lying, released
end

function R.CanRez()
  if not R.healer then return false end
  local level = UnitLevel and UnitLevel("player")
  return type(level) ~= "number" or level >= (R.MIN_LEVEL[R.class] or 1)
end

-- Paused on this character (/rez off): no after-fight line.
function R.Paused() return R.char and R.char.paused and true or false end

function R.AfterFight()
  if not R.db or not R.db.notify or R.Paused() or not R.CanRez() or yes(UnitIsDeadOrGhost, "player") then return nil end
  local text, lying = R.Text()
  if not text or #lying == 0 then lastKey = nil; return nil end
  local key = table.concat(lying, ",")
  if key == lastKey then return nil end
  lastKey = key
  print_(text)
  return text
end

local function help() print_("/rez  who is dead  ·  /rez notify on|off  ·  /rez off  pause on this character  ·  /rez on  resume") end

function R.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then R.char.paused = true; print_("paused on this character. /rez on to resume.")
  elseif cmd == "on" or cmd == "resume" then R.char.paused = nil; lastKey = nil; print_("on again for this character.")
  elseif cmd == "" and R.Paused() then print_("paused – /rez on to resume")
  elseif cmd == "notify" then R.db.notify = arg ~= "off"; print_("After-fight line " .. (R.db.notify and "on" or "off"))
  elseif cmd == "" then print_(R.Text() or "Nobody in your group is dead.")
  else help() end
end

function R.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then R.Init()
  elseif e == "PLAYER_REGEN_ENABLED" then R.AfterFight()
  end
end

function R.Init()
  RezwiseDB = RezwiseDB or {}
  for k, v in pairs(defaults) do if RezwiseDB[k] == nil then RezwiseDB[k] = v end end
  R.db = RezwiseDB
  if type(RezwiseCharDB) ~= "table" then RezwiseCharDB = {} end
  R.char = RezwiseCharDB
  local _, class = UnitClass("player")
  R.class = class
  R.healer = R.CLASSES[class] or false
  R.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  SLASH_REZWISE1 = "/rez"; SLASH_REZWISE2 = "/rezwise"
  SlashCmdList.REZWISE = R.Slash
end

R.frame = CreateFrame("Frame")
R.frame:RegisterEvent("PLAYER_LOGIN")
R.frame:SetScript("OnEvent", R.OnEvent)
