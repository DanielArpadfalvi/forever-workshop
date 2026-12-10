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
  return hide(a.name) or "", a.icon, hide(a.applications), a.dispelName, hide(a.duration), hide(a.expirationTime), a.sourceUnit, nil, nil, hide(a.spellId) -- a hidden caster stays secret: B.Left tells it apart from none
end
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
Boonwise = {}
local B = Boonwise
B.VERSION = "0.1.4"
B.SOON = 180

-- class -> { buff names that count (single and group versions), who needs it ("all" or "mana") }
-- Spell ids (every rank) are checked first, so the buffs are found in any client language; the English names are a fallback.
B.BUFFS = {
  PRIEST = { names = { "Power Word: Fortitude", "Prayer of Fortitude" }, who = "all", label = "Fortitude",
    ids = { 1243, 1244, 1245, 2791, 10937, 10938, 21562, 21564 } },
  DRUID = { names = { "Mark of the Wild", "Gift of the Wild" }, who = "all", label = "Mark of the Wild",
    ids = { 1126, 5232, 6756, 5234, 8907, 9884, 9885, 21849, 21850 } },
  MAGE = { names = { "Arcane Intellect", "Arcane Brilliance" }, who = "mana", label = "Arcane Intellect",
    ids = { 1459, 1460, 1461, 10156, 10157, 23028 } },
  PALADIN = { prefix = { "Blessing of ", "Greater Blessing of " }, who = "all", mine = true, label = "a blessing",
    ids = { 19740, 19834, 19835, 19836, 19837, 19838, 25291, 19742, 19850, 19852, 19853, 19854, 25290, 20217, 1038,
      19977, 19978, 19979, 20911, 20912, 20913, 20914, 25782, 25916, 25894, 25918, 25898, 25895, 25890, 25899 },
    -- short emergency blessings are not the long buff
    skip = { "Blessing of Protection", "Blessing of Freedom", "Blessing of Sacrifice" } },
}
for _, def in pairs(B.BUFFS) do
  def.idset = {}
  for _, id in ipairs(def.ids) do def.idset[id] = true end
end
-- classes without mana never need Arcane Intellect (a druid in bear form still does)
B.NO_MANA = { WARRIOR = true, ROGUE = true, DEATHKNIGHT = true }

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

local function matches(def, name, source, id)
  if def.mine and source ~= "player" then return false end
  if id and def.idset[id] then return true end
  if def.skip then for _, n in ipairs(def.skip) do if name:sub(1, #n) == n then return false end end end
  if def.names then
    for _, n in ipairs(def.names) do if name == n then return true end end
    return false
  end
  for _, p in ipairs(def.prefix) do if name:sub(1, #p) == p then return true end end
  return false
end

-- Seconds left of the buff on a unit (math.huge if it does not expire), or nil when missing.
-- The second result is true when some buffs could not be read (hidden), so "missing" is not certain.
function B.Left(unit, def, now)
  now = now or GetTime()
  local hidden = false
  for i = 1, 40 do
    local name, _, _, _, _, expires, source, _, _, id = UnitBuff(unit, i)
    if not name then break end
    if secret(name) then name = "" end
    local sourceHidden = secret(source)
    if sourceHidden then source = nil end
    if secret(id) then id = nil end
    if name == "" and not id then hidden = true
    elseif matches(def, name, source, id) then
      if secret(expires) or type(expires) ~= "number" or expires == 0 then return math.huge end
      return expires - now
    elseif def.mine and sourceHidden and matches(def, name, "player", id) then
      hidden = true -- your kind of blessing, but whose cannot be read: not certainly missing
    end
  end
  return nil, hidden
end

local function needs(def, unit)
  if def.who ~= "mana" then return true end
  local _, class = UnitClass(unit)
  if type(class) == "string" and not secret(class) then return not B.NO_MANA[class] end
  local pt, pm = UnitPowerType(unit), UnitPowerMax(unit, 0)
  if secret(pt) or secret(pm) then return true end
  return (pt or 0) == 0 and (pm or 0) > 0
end

-- Unit state that may be hidden in instances: a hidden or failing answer gives the default.
local function flag(fn, u, default)
  if not fn then return default end
  local ok, v = pcall(fn, u)
  if not ok or secret(v) or v == nil then return default end
  return v and true or false
end
B.Flag = flag

local function isMe(u)
  if u == "player" then return true end
  local ok, same = pcall(UnitIsUnit, u, "player")
  return ok and same == true
end

-- { missing = {names}, soon = {names}, out = {names}, total }
function B.Scan(now)
  local _, class = UnitClass("player")
  local def = B.BUFFS[class]
  if not def then return nil end
  local r = { missing = {}, soon = {}, out = {}, unknown = {}, total = 0, label = def.label }
  for _, u in ipairs(B.Units()) do
    if UnitExists(u) and needs(def, u) then
      local name = UnitName(u)
      if (issecretvalue and issecretvalue(name)) or not name then name = u end
      if flag(UnitIsDeadOrGhost, u, false) or not flag(UnitIsConnected, u, true) then
        -- skip
      elseif isMe(u) or flag(UnitInRange, u, true) then
        r.total = r.total + 1
        local left, hidden = B.Left(u, def, now)
        if not left and hidden then r.unknown[#r.unknown + 1] = name
        elseif not left then r.missing[#r.missing + 1] = name
        elseif left < B.SOON then
          r.soon[#r.soon + 1] = left < 60 and (name .. " (<1 min)") or string.format("%s (%d min)", name, math.floor(left / 60))
        end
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
  if cmd == "help" then print_("/boonwise (or /boon)  who in your group is missing your class buff"); return end
  if InCombatLockdown and InCombatLockdown() then print_("After the fight."); return end
  local r = B.Scan()
  if not r then print_("Your class has no group buff to track (priest, druid, mage and paladin do)."); return end
  if r.total == 0 and #r.unknown == 0 then
    -- nobody alive, online and in range was checked: no verdict
    print_("No one in range to check (dead, offline or out of range).")
  elseif #r.missing == 0 and #r.soon == 0 and #r.unknown == 0 then
    print_(string.format("Everyone in range has %s (%d).", r.label, r.total))
  else
    if #r.missing > 0 then print_(string.format("|cffffd060Missing %s|r: %s", r.label, table.concat(r.missing, ", "))) end
    if #r.soon > 0 then print_("Running out: " .. table.concat(r.soon, ", ")) end
  end
  if #r.unknown > 0 then print_("|cff888888Buffs hidden by the game, check by hand: " .. table.concat(r.unknown, ", ") .. "|r") end
  if #r.out > 0 then print_("|cff888888Out of range: " .. table.concat(r.out, ", ") .. "|r") end
end

-- Is a slash command already used by the game or another addon?
function B.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "BOONWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function B.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then
    -- "/boonwise" always; the short "/boon" only if nothing else uses it
    SLASH_BOONWISE1 = "/boonwise"
    if not B.SlashTaken("/boon") then SLASH_BOONWISE2 = "/boon" end
    SlashCmdList.BOONWISE = B.Slash
  end
end

B.frame = CreateFrame("Frame")
B.frame:RegisterEvent("PLAYER_LOGIN")
B.frame:SetScript("OnEvent", B.OnEvent)
