-- Lootlore: your own drop rates.
-- Every corpse you loot is counted once per creature type, with every item it dropped. Item tooltips then show
-- which creatures dropped it for you and how often ("Defias Thug 38% (21/55)"). Learned from Forever as it is,
-- account-wide. Fishing and chests are left out. Coins and the vendor value of the items are added up per creature,
-- so /ll best can rank what is worth farming.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Lootlore = {}
local L = Lootlore
L.VERSION = "0.2.1"
L.BEST_MIN = 5   -- corpses needed before a creature is ranked by /ll best
L.TOOLTIP_MAX = 3

local defaults = { tooltip = true, mobs = {}, drops = {}, names = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0a060Lootlore|r " .. msg) end
L.print = print_

local function itemId(link) return link and tonumber(link:match("item:(%d+)")) end
L.ItemId = itemId

-- Creature-0-serverID-instanceID-zoneUID-npcID-spawnUID
function L.NpcId(guid)
  if not guid then return nil end
  local kind, _, _, _, _, id = strsplit("-", guid)
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return tonumber(id)
end

-- Remember creature names when you target or mouse over them.
function L.LearnUnit(unit)
  local guid = UnitGUID and UnitGUID(unit)
  local id = L.NpcId(guid)
  if id then
    local n = UnitName(unit)
    if n then L.db.names[id] = n end
  end
end

local seen = {}  -- corpse GUIDs counted this session
L.seen = seen

function L.OnLoot()
  if IsFishingLoot and IsFishingLoot() then return 0 end
  if UnitExists and UnitExists("target") and UnitIsDead and UnitIsDead("target") then L.LearnUnit("target") end
  local counted = 0
  local items = {}
  for slot = 1, GetNumLootItems() do
    local link = GetLootSlotLink(slot)
    local id = itemId(link)
    local isMoney = GetLootSlotType and LOOT_SLOT_MONEY and GetLootSlotType(slot) == LOOT_SLOT_MONEY
    local each = 0
    if id and GetItemInfo then each = select(11, GetItemInfo(link)) or 0 end
    local sources = { GetLootSourceInfo(slot) }
    for i = 1, #sources, 2 do
      local guid, qty = sources[i], sources[i + 1] or 0
      local npc = L.NpcId(guid)
      if npc then
        if not seen[guid] then
          seen[guid] = true
          local m = L.db.mobs[npc] or { loots = 0 }
          m.loots = m.loots + 1
          m.zone = GetZoneText and GetZoneText() or m.zone
          L.db.mobs[npc] = m
          counted = counted + 1
          items[guid] = {}
        end
        local m = L.db.mobs[npc]
        if isMoney and items[guid] and not items[guid].money then
          items[guid].money = true
          m.copper = (m.copper or 0) + qty
        end
        if id and items[guid] and each > 0 then m.value = (m.value or 0) + each * math.max(qty, 1) end
        if id and items[guid] and not items[guid][id] then
          items[guid][id] = true
          L.db.drops[id] = L.db.drops[id] or {}
          L.db.drops[id][npc] = (L.db.drops[id][npc] or 0) + 1
          L.db.itemNames = L.db.itemNames or {}
          L.db.itemNames[id] = link:match("%[(.-)%]") or L.db.itemNames[id]
        end
      end
    end
  end
  return counted
end

function L.Money(c)
  c = math.floor(c + 0.5)
  local g, si, co = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %ds", g, si) end
  if si > 0 then return string.format("%ds %dc", si, co) end
  return co .. "c"
end

-- Average coins and item vendor value per corpse.
function L.PerCorpse(m)
  if not m or m.loots == 0 then return 0, 0 end
  return (m.copper or 0) / m.loots, (m.value or 0) / m.loots
end

-- Creatures ranked by coins + vendor value per corpse (zone optional).
function L.Best(zone)
  local out = {}
  for npc, m in pairs(L.db.mobs) do
    if m.loots >= L.BEST_MIN and (not zone or m.zone == zone) then
      local c, v = L.PerCorpse(m)
      out[#out + 1] = { npc = npc, name = L.Name(npc), coins = c, value = v, total = c + v, loots = m.loots, zone = m.zone }
    end
  end
  table.sort(out, function(a, b) return a.total > b.total end)
  return out
end

function L.Name(npc) return L.db.names[npc] or ("Creature " .. npc) end

-- Creatures that dropped an item, by drop rate.
function L.Droppers(id)
  local out = {}
  for npc, n in pairs(L.db.drops[id] or {}) do
    local m = L.db.mobs[npc]
    if m and m.loots > 0 then out[#out + 1] = { npc = npc, name = L.Name(npc), drops = n, loots = m.loots, rate = n / m.loots } end
  end
  table.sort(out, function(a, b)
    if a.rate ~= b.rate then return a.rate > b.rate end
    return a.loots > b.loots
  end)
  return out
end

function L.Line(d)
  return string.format("%s %d%% (%d/%d)", d.name, math.floor(d.rate * 100 + 0.5), d.drops, d.loots)
end

function L.TooltipLines(id)
  if not L.db.tooltip or not id then return {} end
  local list = L.Droppers(id)
  local out = {}
  for i, d in ipairs(list) do
    if i > L.TOOLTIP_MAX then out[#out + 1] = string.format("+%d more", #list - L.TOOLTIP_MAX); break end
    out[#out + 1] = L.Line(d)
  end
  return out
end

function L.AddToTooltip(tt, id)
  local lines = L.TooltipLines(id)
  if #lines == 0 then return end
  tt:AddLine("Dropped for you by:", 0.88, 0.63, 0.38)
  for _, l in ipairs(lines) do tt:AddLine("  " .. l, 0.85, 0.85, 0.85) end
  if tt.Show then tt:Show() end
end

-- What a creature dropped for you.
function L.MobTable(npc)
  local m = L.db.mobs[npc]
  if not m then return nil end
  local out = {}
  for id, by in pairs(L.db.drops) do
    if by[npc] then out[#out + 1] = { id = id, name = (L.db.itemNames or {})[id] or ("Item " .. id), drops = by[npc], rate = by[npc] / m.loots } end
  end
  table.sort(out, function(a, b) return a.rate > b.rate end)
  return out, m
end

local function findMob(text)
  text = text:lower()
  for npc, n in pairs(L.db.names) do
    if n:lower() == text and L.db.mobs[npc] then return npc end
  end
  for npc, n in pairs(L.db.names) do
    if n:lower():find(text, 1, true) and L.db.mobs[npc] then return npc end
  end
end

local function findItem(text)
  text = text:lower()
  for id, n in pairs(L.db.itemNames or {}) do
    if n:lower():find(text, 1, true) then return id end
  end
end

local function help()
  print_("/ll <creature>  what it dropped for you  ·  /ll <item>  who dropped it  ·  /ll best [zone]  worth farming  ·  /ll stats  ·  /ll tooltip on|off  ·  /ll forget")
end

function L.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  if text == "" or cmd == "help" then help()
  elseif cmd == "stats" then
    local nm, nl = 0, 0
    for _, m in pairs(L.db.mobs) do nm = nm + 1; nl = nl + m.loots end
    print_(string.format("%d creature types, %d corpses looted.", nm, nl))
  elseif cmd == "best" then
    local zone = arg == "zone" and GetZoneText() or nil
    local list = L.Best(zone)
    if #list == 0 then print_(string.format("Nothing to rank yet: a creature needs %d looted corpses%s.", L.BEST_MIN, zone and (" in " .. zone) or "")); return end
    print_("Worth farming, per corpse (coins + vendor value of items):")
    for i, b in ipairs(list) do
      if i > 8 then break end
      print_(string.format("   %s, %s: |cffffffff%s|r (coins %s, items %s) over %d", b.name, b.zone or "?", L.Money(b.total), L.Money(b.coins), L.Money(b.value), b.loots))
    end
  elseif cmd == "tooltip" then L.db.tooltip = arg ~= "off"; print_("Tooltip lines " .. (L.db.tooltip and "on" or "off"))
  elseif cmd == "forget" then L.db.mobs, L.db.drops, L.db.itemNames = {}, {}, {}; print_("Forgot all drops.")
  else
    local npc = findMob(text)
    if npc then
      local list, m = L.MobTable(npc)
      local c, v = L.PerCorpse(m)
      print_(string.format("|cffffffff%s|r: %d looted, %s per corpse (coins %s, items %s)", L.Name(npc), m.loots, L.Money(c + v), L.Money(c), L.Money(v)))
      for i, d in ipairs(list) do
        if i > 8 then print_(string.format("   +%d more", #list - 8)); break end
        print_(string.format("   %s %d%% (%d)", d.name, math.floor(d.rate * 100 + 0.5), d.drops))
      end
      return
    end
    local id = findItem(text)
    if id then
      print_(string.format("|cffffffff%s|r dropped for you by:", L.db.itemNames[id]))
      for i, d in ipairs(L.Droppers(id)) do
        if i > 5 then break end
        print_("   " .. L.Line(d))
      end
      return
    end
    print_("Nothing known about \"" .. text .. "\" yet.")
  end
end

local function hookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      if tt == GameTooltip or tt == ItemRefTooltip then L.AddToTooltip(tt, data and data.id) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
      local _, link = tt:GetItem()
      L.AddToTooltip(tt, itemId(link))
    end)
  end
end

function L.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then L.Init()
  elseif e == "LOOT_OPENED" or e == "LOOT_READY" then L.OnLoot()
  elseif e == "PLAYER_TARGET_CHANGED" then L.LearnUnit("target")
  elseif e == "UPDATE_MOUSEOVER_UNIT" then L.LearnUnit("mouseover")
  end
end

function L.Init()
  LootloreDB = LootloreDB or {}
  for k, v in pairs(defaults) do if LootloreDB[k] == nil then LootloreDB[k] = (type(v) == "table") and {} or v end end
  L.db = LootloreDB
  L.db.itemNames = L.db.itemNames or {}
  hookTooltips()
  SLASH_LOOTLORE1 = "/ll"; SLASH_LOOTLORE2 = "/lootlore"
  SlashCmdList.LOOTLORE = L.Slash
end

L.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "LOOT_OPENED", "LOOT_READY", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT" }) do L.frame:RegisterEvent(e) end
L.frame:SetScript("OnEvent", L.OnEvent)
