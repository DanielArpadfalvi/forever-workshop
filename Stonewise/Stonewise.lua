-- Stonewise: who in the group has a soulstone, and for how long?
-- Watches the Soulstone Resurrection buff on you and your group (by spell id, so it works in any language).
-- /stones lists who holds one, who placed it and the minutes left; useful for raid leaders and healers too.
-- For warlocks: one line out of combat when a stone you placed is gone, saying whether it ran out or was used.
Stonewise = {}
local S = Stonewise
S.VERSION = "0.1.0"
S.IDS = { [20707] = true, [20762] = true, [20763] = true, [20764] = true, [20765] = true }

local defaults = { notify = true }
local stones = {}      -- holder name -> { by, expires }
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc080ffStonewise|r " .. msg) end
S.print = print_

function S.Units()
  local out = { "player" }
  if IsInRaid and IsInRaid() then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do out[#out + 1] = "raid" .. i end
  else
    for i = 1, 4 do out[#out + 1] = "party" .. i end
  end
  return out
end

-- Soulstone on a unit: caster name, expiration time (GetTime based), or nil.
function S.Stone(unit)
  for i = 1, 40 do
    local name, _, _, _, _, expires, source, _, _, id = UnitBuff(unit, i)
    if not name then return nil end
    if S.IDS[id] then return source and UnitName(source) or "?", expires or 0 end
  end
  return nil
end

function S.Scan()
  local seen, me, now = {}, UnitName("player"), GetTime()
  for _, u in ipairs(S.Units()) do
    local name = UnitExists(u) and UnitName(u)
    if name and not seen[name] then
      local by, expires = S.Stone(u)
      if by then seen[name] = { by = by, expires = expires } end
    end
  end
  for name, old in pairs(stones) do
    if not seen[name] and old.by == me and S.warlock and S.db.notify then
      local left = (old.expires or 0) - now
      if old.expires and old.expires > 0 and left <= 15 then
        queue[#queue + 1] = string.format("Your soulstone on %s ran out.", name)
      else
        queue[#queue + 1] = string.format("Your soulstone on %s is gone (used, cancelled or out of range).", name)
      end
    end
  end
  stones = seen
  return S.Flush()
end

function S.Flush()
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  return k
end

function S.List()
  local out, now = {}, GetTime()
  for name, s in pairs(stones) do
    local mins = (s.expires and s.expires > 0) and math.max(0, math.floor((s.expires - now) / 60 + 0.5)) or nil
    out[#out + 1] = { name = name, by = s.by, mins = mins }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

local function help() print_("/stones  who has a soulstone  ·  /stones notify on|off") end

function S.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "notify" then S.db.notify = arg ~= "off"; print_("Soulstone notes " .. (S.db.notify and "on" or "off"))
  elseif cmd == "" then
    S.Scan()
    local list = S.List()
    if #list == 0 then print_("Nobody in your group has a soulstone."); return end
    local parts = {}
    for _, e in ipairs(list) do
      parts[#parts + 1] = string.format("%s (from %s%s)", e.name, e.by, e.mins and (", " .. e.mins .. " min") or "")
    end
    print_("Soulstones: " .. table.concat(parts, ", "))
  else help() end
end

function S.OnEvent(_, e, unit)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "UNIT_AURA" then
    if unit == "player" or (unit and (unit:find("^party") or unit:find("^raid"))) then S.Scan() end
  elseif e == "GROUP_ROSTER_UPDATE" then S.Scan()
  elseif e == "PLAYER_REGEN_ENABLED" then S.Flush()
  end
end

function S.Init()
  StonewiseDB = StonewiseDB or {}
  for k, v in pairs(defaults) do if StonewiseDB[k] == nil then StonewiseDB[k] = v end end
  S.db = StonewiseDB
  local _, class = UnitClass("player")
  S.warlock = class == "WARLOCK"
  for _, ev in ipairs({ "UNIT_AURA", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED" }) do S.frame:RegisterEvent(ev) end
  SLASH_STONEWISE1 = "/stones"; SLASH_STONEWISE2 = "/stonewise"
  SlashCmdList.STONEWISE = S.Slash
  S.Scan()
end

S.frame = CreateFrame("Frame")
S.frame:RegisterEvent("PLAYER_LOGIN")
S.frame:SetScript("OnEvent", S.OnEvent)
