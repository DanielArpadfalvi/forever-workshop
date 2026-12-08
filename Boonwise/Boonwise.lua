-- Boonwise: who in my group is missing my buff?
-- For priests, druids, mages and paladins. /boon lists the group members who do not have your class buff (Fortitude,
-- Mark of the Wild, Arcane Intellect, or a blessing from you), and those whose buff runs out within 3 minutes.
-- Arcane Intellect is only asked for players with mana. Out of combat only; nothing is cast for you, nothing is sent.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local UnitBuff = UnitBuff or function(unit, i)
  local a = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
  if not a then return nil end
  local function hide(v) if issecretvalue and issecretvalue(v) then return nil end return v end
  -- a hidden name stays a (blank) string so aura loops go on to the next aura
  return hide(a.name) or "", a.icon, hide(a.applications), a.dispelName, hide(a.duration), hide(a.expirationTime), hide(a.sourceUnit), nil, nil, hide(a.spellId)
end
Boonwise = {}
local B = Boonwise
B.VERSION = "0.1.1"
B.SOON = 180

-- class -> { buff names that count (single and group versions), who needs it ("all" or "mana") }
B.BUFFS = {
  PRIEST = { names = { "Power Word: Fortitude", "Prayer of Fortitude" }, who = "all", label = "Fortitude" },
  DRUID = { names = { "Mark of the Wild", "Gift of the Wild" }, who = "all", label = "Mark of the Wild" },
  MAGE = { names = { "Arcane Intellect", "Arcane Brilliance" }, who = "mana", label = "Arcane Intellect" },
  PALADIN = { prefix = { "Blessing of ", "Greater Blessing of " }, who = "all", mine = true, label = "a blessing" },
}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cfff0f0a0Boonwise|r " .. msg) end
B.print = print_

function B.Units()
  local out = {}
  if IsInRaid and IsInRaid() then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do out[#out + 1] = "raid" .. i end
  else
    out[1] = "player"
    for i = 1, 4 do if UnitExists("party" .. i) then out[#out + 1] = "party" .. i end end
  end
  return out
end

local function matches(def, name, source)
  if def.names then
    for _, n in ipairs(def.names) do if name == n then return true end end
    return false
  end
  if def.mine and source ~= "player" then return false end
  for _, p in ipairs(def.prefix) do if name:sub(1, #p) == p then return true end end
  return false
end

-- Seconds left of the buff on a unit (math.huge if it does not expire), or nil when missing.
function B.Left(unit, def, now)
  now = now or GetTime()
  for i = 1, 40 do
    local name, _, _, _, _, expires, source = UnitBuff(unit, i)
    if not name then break end
    if matches(def, name, source) then
      if not expires or expires == 0 then return math.huge end
      return expires - now
    end
  end
  return nil
end

local function needs(def, unit)
  if def.who == "mana" then return (UnitPowerType(unit) or 0) == 0 and (UnitPowerMax(unit, 0) or 0) > 0 end
  return true
end

-- { missing = {names}, soon = {names}, out = {names}, total }
function B.Scan(now)
  local _, class = UnitClass("player")
  local def = B.BUFFS[class]
  if not def then return nil end
  local r = { missing = {}, soon = {}, out = {}, total = 0, label = def.label }
  for _, u in ipairs(B.Units()) do
    if UnitExists(u) and needs(def, u) then
      local name = UnitName(u)
      if (issecretvalue and issecretvalue(name)) or not name then name = u end
      if UnitIsDeadOrGhost(u) or not UnitIsConnected(u) then
        -- skip
      elseif not UnitInRange or UnitInRange(u) or u == "player" then
        r.total = r.total + 1
        local left = B.Left(u, def, now)
        if not left then r.missing[#r.missing + 1] = name
        elseif left < B.SOON then r.soon[#r.soon + 1] = string.format("%s (%d min)", name, math.floor(left / 60)) end
      else
        r.out[#r.out + 1] = name
      end
    end
  end
  table.sort(r.missing)
  return r
end

function B.Slash(msg)
  local cmd = ((msg or ""):match("^%s*(.-)%s*$")):lower()
  if cmd == "help" then print_("/boon  who in your group is missing your class buff"); return end
  if InCombatLockdown and InCombatLockdown() then print_("After the fight."); return end
  local r = B.Scan()
  if not r then print_("Your class has no group buff to track (priest, druid, mage and paladin do)."); return end
  if #r.missing == 0 and #r.soon == 0 then
    print_(string.format("Everyone in range has %s (%d).", r.label, r.total))
  else
    if #r.missing > 0 then print_(string.format("|cffffd060Missing %s|r: %s", r.label, table.concat(r.missing, ", "))) end
    if #r.soon > 0 then print_("Running out: " .. table.concat(r.soon, ", ")) end
  end
  if #r.out > 0 then print_("|cff888888Out of range: " .. table.concat(r.out, ", ") .. "|r") end
end

function B.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then
    SLASH_BOONWISE1 = "/boon"; SLASH_BOONWISE2 = "/boonwise"
    SlashCmdList.BOONWISE = B.Slash
  end
end

B.frame = CreateFrame("Frame")
B.frame:RegisterEvent("PLAYER_LOGIN")
B.frame:SetScript("OnEvent", B.OnEvent)
