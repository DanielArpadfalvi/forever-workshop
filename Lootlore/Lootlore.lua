-- Lootlore: your own drop rates.
-- Every corpse you loot is counted once per creature type, with every item it dropped. Item tooltips then show
-- which creatures dropped it for you and how often ("Defias Thug 38% (21/55)"). Learned from Forever as it is,
-- account-wide. Fishing and chests are left out. Coins and the vendor value of the items are added up per creature,
-- so /ll best can rank what is worth farming.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Lootlore = {}
local L = Lootlore
L.VERSION = "0.2.5"
L.CMD = "/lootlore"
L.BEST_MIN = 5   -- corpses needed before a creature is ranked by /ll best
L.TOOLTIP_MAX = 3

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0a060Lootlore|r " .. msg) end
L.print = print_
-- /ll off pauses the tooltip lines on this character; loot is still counted quietly.
local function paused() return LootloreCharDB and LootloreCharDB.paused and true or false end
L.IsPaused = paused

local function secret(v) return issecretvalue and issecretvalue(v) end
local function plain(v) return type(v) == "string" and not secret(v) and v or nil end
L.SEEN_FOR = 600   -- a corpse is remembered this long (seconds), also across /reload
L.GATHER_FOR = 3   -- loot opened this soon after skinning or pick pocket is not a corpse drop
-- Skinning, Pick Pocket and other gathering casts on creatures (all ranks), by spell ID, with English names as fallback.
L.GATHER_IDS = { [921] = true, [8613] = true, [8617] = true, [8618] = true, [10768] = true, [32678] = true, [50305] = true,
  [2575] = true, [2576] = true, [3564] = true, [10248] = true, [2366] = true, [2368] = true, [3570] = true, [11993] = true }
L.GATHER_NAMES = { ["pick pocket"] = true, ["skinning"] = true, ["mining"] = true, ["herb gathering"] = true, ["herbalism"] = true }

local function itemId(link) return type(link) == "string" and not secret(link) and tonumber(link:match("item:(%d+)")) or nil end
L.ItemId = itemId

-- Creature-0-serverID-instanceID-zoneUID-npcID-spawnUID
function L.NpcId(guid)
  guid = plain(guid)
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
    local n = plain(UnitName(unit))
    if n then L.db.names[id] = n end
  end
end

-- Corpse GUIDs already counted -> time(); kept in the saved variables so a /reload next to a corpse does not count it again.
local seen = {}
L.seen = seen
function L.PruneSeen()
  local now = time()
  for g, t in pairs(seen) do
    if type(t) ~= "number" or now - t > L.SEEN_FOR then seen[g] = nil end
  end
end

-- The last gathering cast (skinning, pick pocket): its loot window is not a corpse drop.
L.lastGather = nil
function L.OnCast(unit, _, spellID)
  if unit ~= "player" or secret(spellID) then return end
  local gather = spellID and L.GATHER_IDS[spellID]
  if not gather and spellID then
    local f = (C_Spell and C_Spell.GetSpellName) or GetSpellInfo
    local ok, name = pcall(f or function() end, spellID)
    if ok and type(name) == "table" then name = name.name end
    name = plain(name)
    gather = name and L.GATHER_NAMES[name:lower()]
  end
  if gather then L.lastGather = GetTime() end
end

-- The money slot type: Enum.LootSlotType.Money on the 12.x client, the old LOOT_SLOT_MONEY global, else 2.
function L.MoneySlot()
  local e = Enum and Enum.LootSlotType
  if type(e) == "table" and type(e.Money) == "number" then return e.Money end
  if type(LOOT_SLOT_MONEY) == "number" then return LOOT_SLOT_MONEY end
  return 2
end

function L.OnLoot()
  if IsFishingLoot and IsFishingLoot() then return 0 end
  if L.lastGather and GetTime() - L.lastGather <= L.GATHER_FOR then return 0 end
  -- pick pocket with the cast missed: the looted creature is your living target
  local tguid = UnitExists and UnitExists("target") and plain(UnitGUID and UnitGUID("target"))
  -- tdead: true / false, or nil when unknown (hidden in instances): only a target known to be alive is a pick pocket
  local okd, tdead = pcall(function()
    local d = UnitIsDead and UnitIsDead("target")
    if secret(d) then return nil end
    return d and true or false
  end)
  if not okd then tdead = nil end
  if tguid and tdead then L.LearnUnit("target") end
  L.PruneSeen()
  local counted = 0
  local items = {}
  for slot = 1, GetNumLootItems() do
    local link = GetLootSlotLink(slot)
    local id = itemId(link)
    local isMoney = GetLootSlotType and GetLootSlotType(slot) == L.MoneySlot()
    local each = 0
    if id and GetItemInfo then each = select(11, GetItemInfo(link)) or 0 end
    local sources = { GetLootSourceInfo(slot) }
    for i = 1, #sources, 2 do
      local guid, qty = plain(sources[i]), sources[i + 1] or 0
      if secret(qty) or type(qty) ~= "number" then qty = 0 end
      local npc = L.NpcId(guid)
      if npc and guid == tguid and tdead == false then npc = nil end  -- alive: pick pocket
      if npc then
        if not seen[guid] then
          seen[guid] = time()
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
  if paused() or type(id) ~= "number" or secret(id) then return end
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

-- exact name, else the only partial match; several partial matches: nil plus their names (sorted)
local function find(names, text, valid)
  text = text:lower()
  local partial, seenName = {}, {}
  for key, n in pairs(names) do
    if valid(key) then
      local low = n:lower()
      if low == text then return key, nil, true end
      if low:find(text, 1, true) and not seenName[n] then seenName[n] = true; partial[#partial + 1] = { key = key, name = n } end
    end
  end
  if #partial == 1 then return partial[1].key end
  if #partial == 0 then return nil end
  local list = {}
  for _, p in ipairs(partial) do list[#list + 1] = p.name end
  table.sort(list)
  return nil, list
end
local function findMob(text) return find(L.db.names, text, function(npc) return L.db.mobs[npc] ~= nil end) end
local function findItem(text) return find(L.db.itemNames or {}, text, function() return true end) end
L.FindMob, L.FindItem = findMob, findItem

-- /ll forget all wipes everything; /ll forget <creature> only that creature; nothing else is guessed.
function L.Forget(arg)
  if arg == "all" then
    L.db.mobs, L.db.drops, L.db.itemNames = {}, {}, {}
    print_("Forgot all drops.")
    return
  end
  if arg == "" then print_("Forget what? " .. L.CMD .. " forget <creature>, or " .. L.CMD .. " forget all for everything."); return end
  local exact = {}
  for npc, n in pairs(L.db.names) do
    if L.db.mobs[npc] and n:lower() == arg then exact[#exact + 1] = npc end
  end
  if #exact == 0 then
    for npc, n in pairs(L.db.names) do
      if L.db.mobs[npc] and n:lower():find(arg, 1, true) then exact[#exact + 1] = npc end
    end
    if #exact > 1 then
      local names = {}
      for _, npc in ipairs(exact) do names[#names + 1] = L.Name(npc) end
      table.sort(names)
      print_("Which one? " .. table.concat(names, ", "))
      return
    end
  end
  if #exact == 0 then print_("Nothing known about \"" .. arg .. "\"."); return end
  for _, npc in ipairs(exact) do
    L.db.mobs[npc] = nil
    for id, by in pairs(L.db.drops) do
      by[npc] = nil
      if next(by) == nil then L.db.drops[id] = nil end
    end
  end
  print_("Forgot " .. L.Name(exact[1]) .. ".")
end

local function help()
  local c = L.CMD
  print_(c .. " <creature>  what it dropped for you  ·  " .. c .. " <item>  who dropped it  ·  " .. c .. " best [zone]  worth farming  ·  " .. c .. " stats  ·  " .. c .. " tooltip on|off  ·  " .. c .. " forget <creature>|all")
  print_(c .. " off | on  pause or resume the tooltip lines on this character (loot is still counted quietly)")
end

function L.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  if text == "" and paused() then print_("paused – " .. L.CMD .. " on to resume")
  elseif cmd == "off" or cmd == "pause" then
    LootloreCharDB.paused = true; print_("paused on this character. " .. L.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    LootloreCharDB.paused = nil; print_("on again.")
  elseif text == "" or cmd == "help" then help()
  elseif cmd == "stats" then
    local nm, nl = 0, 0
    for _, m in pairs(L.db.mobs) do nm = nm + 1; nl = nl + m.loots end
    print_(string.format("%d creature type%s, %d corpse%s looted.", nm, nm == 1 and "" or "s", nl, nl == 1 and "" or "s"))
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
  elseif cmd == "forget" then L.Forget(arg)
  else
    local npc, mobs, mobExact = findMob(text)
    local id, items, itemExact = findItem(text)
    if itemExact and not mobExact then npc = nil end   -- an exact item name beats a partial creature name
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
    if id then
      print_(string.format("|cffffffff%s|r dropped for you by:", L.db.itemNames[id]))
      for i, d in ipairs(L.Droppers(id)) do
        if i > 5 then break end
        print_("   " .. L.Line(d))
      end
      return
    end
    local all = {}
    for _, n in ipairs(mobs or {}) do all[#all + 1] = n end
    for _, n in ipairs(items or {}) do all[#all + 1] = n end
    if #all > 0 then
      local shown = {}
      for i = 1, math.min(#all, 8) do shown[i] = all[i] end
      print_("Which one? " .. table.concat(shown, ", ") .. (#all > 8 and (", +" .. (#all - 8) .. " more") or ""))
      return
    end
    print_("Nothing known about \"" .. text .. "\" yet.")
  end
end

local function hookTooltips()
  if L.hooked then return end
  L.hooked = true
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

function L.OnEvent(_, e, ...)
  if e == "PLAYER_LOGIN" then L.Init()
  elseif e == "UNIT_SPELLCAST_SUCCEEDED" then L.OnCast(...)
  elseif e == "LOOT_OPENED" or e == "LOOT_READY" then L.OnLoot()
  elseif e == "PLAYER_TARGET_CHANGED" then L.LearnUnit("target")
  elseif e == "UPDATE_MOUSEOVER_UNIT" then L.LearnUnit("mouseover")
  end
end

local function num(v, lo, hi) return type(v) == "number" and v == v and v >= lo and v <= hi end
local function str(v) return type(v) == "string" and v ~= "" and v:sub(1, 120) or nil end

-- Sanitize the saved variables into fresh tables.
function L.Clean(db)
  local out = { tooltip = true, mobs = {}, drops = {}, names = {}, itemNames = {}, seen = {} }
  if type(db) ~= "table" then return out end
  if db.tooltip == false then out.tooltip = false end
  if type(db.mobs) == "table" then
    for npc, m in pairs(db.mobs) do
      if num(npc, 1, 1e9) and type(m) == "table" and num(m.loots, 0, 1e9) then
        out.mobs[npc] = { loots = math.floor(m.loots), copper = num(m.copper, 0, 1e13) and m.copper or nil,
          value = num(m.value, 0, 1e13) and m.value or nil, zone = str(m.zone) }
      end
    end
  end
  if type(db.drops) == "table" then
    for id, by in pairs(db.drops) do
      if num(id, 1, 1e9) and type(by) == "table" then
        local nb
        for npc, n in pairs(by) do
          -- a drop count never exceeds the corpses counted for that creature
          local m = out.mobs[npc]
          if m and num(n, 1, 1e9) then nb = nb or {}; nb[npc] = math.min(math.floor(n), m.loots) end
        end
        out.drops[id] = nb
      end
    end
  end
  if type(db.names) == "table" then
    for npc, n in pairs(db.names) do if num(npc, 1, 1e9) and str(n) then out.names[npc] = str(n) end end
  end
  if type(db.itemNames) == "table" then
    for id, n in pairs(db.itemNames) do if num(id, 1, 1e9) and str(n) then out.itemNames[id] = str(n) end end
  end
  if type(db.seen) == "table" then
    for g, t in pairs(db.seen) do if type(g) == "string" and num(t, 0, 1e11) then out.seen[g] = t end end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function L.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= L.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "LOOTLORE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function L.Init()
  LootloreDB = L.Clean(LootloreDB)
  L.db = LootloreDB
  if type(LootloreCharDB) ~= "table" then LootloreCharDB = {} end
  LootloreCharDB.paused = LootloreCharDB.paused == true or nil
  for g, t in pairs(seen) do L.db.seen[g] = t end
  seen = L.db.seen
  L.seen = seen
  L.PruneSeen()
  hookTooltips()
  -- /lootlore always; the short /ll only when nothing else uses it
  SLASH_LOOTLORE1 = "/lootlore"
  if L.SlashFree("/ll") then SLASH_LOOTLORE2 = "/ll"; L.CMD = "/ll" else SLASH_LOOTLORE2 = nil; L.CMD = "/lootlore" end
  SlashCmdList.LOOTLORE = L.Slash
end

L.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "LOOT_OPENED", "LOOT_READY", "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT" }) do L.frame:RegisterEvent(e) end
pcall(L.frame.RegisterUnitEvent or L.frame.RegisterEvent, L.frame, "UNIT_SPELLCAST_SUCCEEDED", "player")
L.frame:SetScript("OnEvent", L.OnEvent)
