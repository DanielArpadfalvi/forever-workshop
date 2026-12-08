-- Rezwise: who is dead, and who still waits for a resurrection?
-- After a fight, if you can resurrect (priest, paladin, shaman, druid) and someone in your group or raid is dead, one
-- line tells you who: the ones still lying there first (you can resurrect them), the ones who released (they are
-- running back) after. /rez lists it any time. Nothing is cast or sent for you.
Rezwise = {}
local R = Rezwise
R.VERSION = "0.1.0"
R.CLASSES = { PRIEST = true, PALADIN = true, SHAMAN = true, DRUID = true }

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

-- lying (resurrectable), released, both sorted
function R.Dead()
  local lying, released, me = {}, {}, UnitName("player")
  for _, u in ipairs(R.Units()) do
    if UnitExists(u) then
      local name = UnitName(u)
      if name and name ~= me and UnitIsDeadOrGhost(u) and UnitIsConnected(u) ~= false then
        if UnitIsGhost(u) then released[#released + 1] = name else lying[#lying + 1] = name end
      end
    end
  end
  table.sort(lying); table.sort(released)
  return lying, released
end

function R.Text()
  local lying, released = R.Dead()
  if #lying + #released == 0 then return nil end
  local parts = {}
  if #lying > 0 then parts[#parts + 1] = string.format("|cffffd060%d to resurrect|r: %s", #lying, table.concat(lying, ", ")) end
  if #released > 0 then parts[#parts + 1] = string.format("released: %s", table.concat(released, ", ")) end
  return table.concat(parts, "; "), lying, released
end

function R.AfterFight()
  if not R.db.notify or not R.healer or UnitIsDeadOrGhost("player") then return nil end
  local text, lying = R.Text()
  if not text or #lying == 0 then lastKey = nil; return nil end
  local key = table.concat(lying, ",")
  if key == lastKey then return nil end
  lastKey = key
  print_(text)
  return text
end

local function help() print_("/rez  who is dead  ·  /rez notify on|off") end

function R.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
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
  local _, class = UnitClass("player")
  R.healer = R.CLASSES[class] or false
  R.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  SLASH_REZWISE1 = "/rez"; SLASH_REZWISE2 = "/rezwise"
  SlashCmdList.REZWISE = R.Slash
end

R.frame = CreateFrame("Frame")
R.frame:RegisterEvent("PLAYER_LOGIN")
R.frame:SetScript("OnEvent", R.OnEvent)
