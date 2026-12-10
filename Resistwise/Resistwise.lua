-- Resistwise: how much fire resistance do you have for Onyxia, and how much could you have with what you already own?
-- Blizzard's raid overview tells Onyxia raiders to build fire resistance first; the guides name no number. The
-- character panel shows today's total, nothing more.
-- * Per school (Fire, Frost, Nature, Shadow, Arcane): your total now, how much of it comes from the gear you wear, and the
--   most you could reach with the items in your bags and bank, slot by slot (rings and trinkets in pairs, weapons as a
--   set), with the swaps sorted by gain and where each item is.
-- * A personal target per school ("/resist target fire 100") and how many swaps get you there.
-- * Opt-in group check: a raid leader asks, players who switched sharing on answer with their numbers only.
-- Read-only: equipped items, bags, the bank while it is open, UnitResistance out of combat. Nothing is equipped, moved,
-- clicked or automated, and no combat data is read.
Resistwise = {}
local R = Resistwise
R.VERSION = "0.1.1"
R.PREFIX = "RESISTWISE"
R.MAX_BANK = 300         -- bank items kept in saved variables
R.MAX_LINK = 300         -- longest item link kept
R.MAX_IGNORE = 100       -- ignored items kept
R.MAX_RES = 999          -- resistance values above this are not believed
R.MAX_MSG = 120          -- longest addon message read
R.QUERY_TIME = 60        -- seconds a group check collects answers
R.REPLY_GAP = 15         -- seconds between two answers to the same asker
R.REPLY_ANY_GAP = 3      -- seconds between any two answers
R.DEBOUNCE = 0.4         -- changes are read this long after the last one
R.DEFAULT_LEVEL = 63     -- a raid boss ("??") for the estimate
R.LOGIN_DELAY = 3

-- Schools: resistance index as UnitResistance and the item stat keys use it.
R.SCHOOLS = {
  { key = "fire", idx = 2, name = "Fire" },
  { key = "frost", idx = 4, name = "Frost" },
  { key = "nature", idx = 3, name = "Nature" },
  { key = "shadow", idx = 5, name = "Shadow" },
  { key = "arcane", idx = 6, name = "Arcane" },
}
R.BY_KEY, R.BY_IDX = {}, {}
for _, s in ipairs(R.SCHOOLS) do R.BY_KEY[s.key] = s; R.BY_IDX[s.idx] = s end

-- Protection potions and Juju per school (classic item IDs; a missing one simply counts 0).
R.CONSUMABLES = {
  fire = { 13457, 6049, 12455 },     -- Greater Fire Protection Potion, Fire Protection Potion, Juju Ember
  frost = { 13456, 6050, 12457 },    -- Greater Frost Protection Potion, Frost Protection Potion, Juju Chill
  nature = { 13458, 6052 },          -- Greater Nature Protection Potion, Nature Protection Potion
  shadow = { 13459, 6048 },          -- Greater Shadow Protection Potion, Shadow Protection Potion
  arcane = { 13461 },                -- Greater Arcane Protection Potion
}

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
R.isSecret, R.str, R.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
R.call = call
local function api(ns, name) return (type(ns) == "table" and ns[name]) or rawget(_G, name) end

local db, me
local session = { combat = false, dirty = true, pending = false, inv = nil, plans = {}, bankOpen = false, cache = {},
  query = nil, answers = {}, lastAnswer = {}, lastAny = nil, replyAfterCombat = nil, listening = false, token = 0 }
R.session = session

local function clockNow() return (GetTime and num(GetTime())) or 0 end
local function wallNow() return (time and num(time())) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffff9f60Resistwise:|r " .. msg) end end
R.say = say
function R.Paused() return me ~= nil and me.paused == true end
-- The combat flag is updated by the events first; InCombatLockdown covers a login in combat.
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and InCombatLockdown()) and true or false
end
R.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
R.plural = plural

-- Items ---------------------------------------------------------------------------------------------------------------
function R.IdFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("item:(%-?%d+)"))
end

-- The fields of an item link that say which item it is: ID and random suffix ("of Fire Resistance" lives there).
-- The player's level and spec fields change with the player, so they are not part of the key.
function R.LinkFields(link)
  local s = str(link)
  if not s then return nil end
  local body = s:match("item:([%-%d:]+)")
  if not body then return nil end
  local f = {}
  for part in (body .. ":"):gmatch("([^:]*):") do f[#f + 1] = tonumber(part) or 0 end
  return f
end

function R.ItemKey(link)
  local f = R.LinkFields(link)
  if not f or not f[1] or f[1] <= 0 then return nil end
  return f[1] .. ":" .. (f[7] or 0)
end

function R.EnchantOf(link)
  local f = R.LinkFields(link)
  return f and f[2] and f[2] > 0 and f[2] or nil
end

-- The same link without its enchant: the item's own stats (the enchant is read separately, see R.EnchantResist).
function R.BaseLink(link)
  local s = str(link)
  if not s then return nil end
  return (s:gsub("(item:%-?%d+):%-?%d*", "%1:", 1))
end

function R.NameFromLink(link)
  local s = str(link)
  if not s then return nil end
  local n = s:match("|h%[(.-)%]|h")
  if n and n ~= "" then return n end
  return nil
end

local function isLoadingText(s)
  s = str(s)
  if not s then return true end
  local r = rawget(_G, "RETRIEVING_ITEM_INFO")
  if type(r) == "string" and not isSecret(r) and r ~= "" and s:find(r, 1, true) then return true end
  return s:lower():find("retrieving item information", 1, true) ~= nil
end
R.IsLoadingText = isLoadingText

-- Equip location: modern first, classic after. Instant data, no load needed.
function R.EquipLoc(link)
  local f = api(C_Item, "GetItemInfoInstant")
  local loc
  if f then loc = select(4, call(f, link)) end
  if not str(loc) then
    local g = api(C_Item, "GetItemInfo")
    if g then loc = select(9, call(g, link)) end
  end
  return str(loc)
end

-- nil: the client has not loaded the item yet (unknown, never "no resistance").
function R.IsCached(id)
  if not id then return false end
  local f = api(C_Item, "IsItemDataCachedByID")
  if f then
    local v = call(f, id)
    if v == false then return false end
    if v == true then return true end
  end
  local g = api(C_Item, "GetItemInfo")
  if g then return str((call(g, id))) ~= nil end
  return true
end

function R.RequestItem(id)
  if not id then return end
  local f = api(C_Item, "RequestLoadItemDataByID")
  if f then call(f, id) else local g = api(C_Item, "GetItemInfo"); if g then call(g, id) end end
end

-- Stat keys: classic "RESISTANCE2_NAME", newer "ITEM_MOD_FIRE_RESISTANCE_SHORT".
function R.ResistFromStats(stats)
  if type(stats) ~= "table" then return nil end
  local out, any = {}, false
  for _, s in ipairs(R.SCHOOLS) do
    local up = s.key:upper()
    local v = num(stats["RESISTANCE" .. s.idx .. "_NAME"]) or num(stats["ITEM_MOD_" .. up .. "_RESISTANCE_SHORT"])
      or num(stats["ITEM_MOD_" .. up .. "_RESISTANCE"])
    if v and v ~= 0 then
      v = math.floor(v)
      if math.abs(v) <= R.MAX_RES then out[s.key] = v; any = true end
    end
  end
  return out, any
end

-- Tooltip fallback, built from the client's own format strings so it is not tied to the English wording:
-- ITEM_RESIST_SINGLE "%c%d %s Resistance", ITEM_RESIST_ALL "%c%d to All Resistances".
local function fmtToPattern(fmt)
  fmt = str(fmt)
  if not fmt then return nil end
  fmt = fmt:gsub("%%%d%$", "%%")
  local out, i = {}, 1
  while i <= #fmt do
    local c = fmt:sub(i, i)
    if c == "%" then
      local n = fmt:sub(i + 1, i + 1)
      if n == "c" then out[#out + 1] = "([%+%-])"
      elseif n == "d" then out[#out + 1] = "(%d+)"
      elseif n == "s" then out[#out + 1] = "(.-)"
      elseif n == "%" then out[#out + 1] = "%%"
      else out[#out + 1] = "%" .. n end
      i = i + 2
    else
      out[#out + 1] = c:match("[%^%$%(%)%.%[%]%*%+%-%?]") and ("%" .. c) or c
      i = i + 1
    end
  end
  return "^" .. table.concat(out) .. "$"
end
R.FmtToPattern = fmtToPattern

function R.SchoolByName(name)
  name = str(name)
  if not name then return nil end
  local low = name:lower()
  for _, s in ipairs(R.SCHOOLS) do
    if low == s.key then return s end
    local g = rawget(_G, "SPELL_SCHOOL" .. s.idx .. "_CAP")
    if type(g) == "string" and not isSecret(g) and g:lower() == low then return s end
    g = rawget(_G, "RESISTANCE_TYPE" .. s.idx)
    if type(g) == "string" and not isSecret(g) and g:lower() == low then return s end
  end
  return nil
end

-- Lines -> resist table. Returns out, any, loading.
function R.ResistFromLines(lines)
  local single = fmtToPattern(rawget(_G, "ITEM_RESIST_SINGLE")) or "^([%+%-])(%d+) (.-) Resistance$"
  local all = fmtToPattern(rawget(_G, "ITEM_RESIST_ALL")) or "^([%+%-])(%d+) to All Resistances$"
  -- enchant lines carry the enchant's own name ("+5 All Resistances", no "to"), on 12.x behind "Enchanted: "
  local all2 = "^([%+%-])(%d+) All Resistances$"
  local enchanted = fmtToPattern(rawget(_G, "ENCHANTED_TOOLTIP_LINE")) or "^Enchanted: (.-)$"
  local out, any = {}, false
  for _, text in ipairs(lines or {}) do
    local t = str(text)
    if t and isLoadingText(t) then return nil, false, true end
    if t then
      t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
      t = t:match(enchanted) or t
      local sign, n = t:match(all)
      if not sign then sign, n = t:match(all2) end
      if sign and n then
        for _, s in ipairs(R.SCHOOLS) do out[s.key] = (out[s.key] or 0) + (sign == "-" and -tonumber(n) or tonumber(n)) end
        any = true
      else
        local a, b, c = t:match(single)
        local signS, nS, school
        -- the order of the captures follows the format: find the sign, the number and the name among them
        for _, v in ipairs({ a, b, c }) do
          if v == "+" or v == "-" then signS = v elseif v and v:match("^%d+$") then nS = tonumber(v) elseif v then school = v end
        end
        local s = signS and nS and R.SchoolByName(school)
        if s then out[s.key] = (out[s.key] or 0) + (signS == "-" and -nS or nS); any = true end
      end
    end
  end
  for k, v in pairs(out) do if math.abs(v) > R.MAX_RES then out[k] = nil end end
  return out, any, false
end

function R.TooltipLines(link)
  local f = C_TooltipInfo and C_TooltipInfo.GetHyperlink
  if not f then return nil end
  local data = call(f, link)
  if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  local out = {}
  for i = 1, math.min(#data.lines, 40) do
    local l = data.lines[i]
    if type(l) == "table" then out[#out + 1] = l.leftText end
  end
  return out
end

-- Resistances of one item without its enchant: { fire = 16, ... } (empty: none), or nil while the item is still loading.
-- The cache key has no enchant field, so the enchant is stripped before reading: an enchanted copy and a plain copy
-- of the same item share one entry and the enchant line of a tooltip is never part of it.
function R.ItemResist(link)
  local key = R.ItemKey(link)
  if not key then return nil end
  local hit = session.cache[key]
  if hit then return hit end
  link = R.BaseLink(link)
  local id = R.IdFromLink(link)
  if not R.IsCached(id) then R.RequestItem(id); return nil end
  local statsFn = api(C_Item, "GetItemStats")
  local stats = statsFn and call(statsFn, link)
  local fromStats, anyStats = R.ResistFromStats(stats)
  local res
  if anyStats then
    res = fromStats
  else
    local lines = R.TooltipLines(link)
    if lines then
      local fromTip, _, loading = R.ResistFromLines(lines)
      if loading then R.RequestItem(id); return nil end
      res = fromTip
    elseif type(stats) == "table" then
      res = fromStats
    else
      return nil   -- neither source answered: unknown
    end
  end
  session.cache[key] = res
  return res
end

-- Resistance of the link's enchant: the tooltip with the enchant minus the tooltip without it, so the enchant needs
-- no table of enchant IDs. {} without an enchant or without tooltip data on this client; nil while loading.
function R.EnchantResist(link)
  local ench = R.EnchantOf(link)
  if not ench then return {} end
  session.enchCache = session.enchCache or {}
  local hit = session.enchCache[ench]
  if hit then return hit end
  if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return {} end
  local full, base = R.TooltipLines(link), R.TooltipLines(R.BaseLink(link))
  if not full or not base then return nil end
  local a, _, l1 = R.ResistFromLines(full)
  local b, _, l2 = R.ResistFromLines(base)
  if l1 or l2 or not a or not b then return nil end
  local out = {}
  for _, s in ipairs(R.SCHOOLS) do
    local d = (a[s.key] or 0) - (b[s.key] or 0)
    if d ~= 0 then out[s.key] = d end
  end
  session.enchCache[ench] = out
  return out
end

-- Everything the item gives as worn: its own stats plus its enchant. nil while either is unknown.
function R.LinkResist(link)
  local base = R.ItemResist(link)
  if not base then return nil end
  local ench = R.EnchantResist(link)
  if not ench then return nil end
  if next(ench) == nil then return base end
  local out = {}
  for k, v in pairs(base) do out[k] = v end
  for k, v in pairs(ench) do out[k] = (out[k] or 0) + v end
  return out
end

-- Can this class at this level wear the item? Armor type, shields, relics, weapon types and the required level.
-- Unknown class, level or item type: allowed (never hide a real option because the client did not answer).
local LEATHER = { WARRIOR = 1, PALADIN = 1, HUNTER = 1, ROGUE = 1, SHAMAN = 1, DRUID = 1 }
R.ARMOR_OK = {   -- armor subclass -> class -> level the proficiency comes at
  [2] = LEATHER,
  [3] = { WARRIOR = 1, PALADIN = 1, HUNTER = 40, SHAMAN = 40 },
  [4] = { WARRIOR = 40, PALADIN = 40 },
  [6] = { WARRIOR = 1, PALADIN = 1, SHAMAN = 1 },
  [7] = { PALADIN = 1 }, [8] = { DRUID = 1 }, [9] = { SHAMAN = 1 },
}
local function set(...) local t = {}; for _, k in ipairs({ ... }) do t[k] = 1 end; return t end
R.WEAPON_OK = {  -- weapon subclass -> classes that can learn it (classic)
  [0] = set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"), [1] = set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"),
  [2] = set("WARRIOR", "HUNTER", "ROGUE"), [3] = set("WARRIOR", "HUNTER", "ROGUE"),
  [4] = set("WARRIOR", "PALADIN", "ROGUE", "PRIEST", "SHAMAN", "DRUID"), [5] = set("WARRIOR", "PALADIN", "SHAMAN", "DRUID"),
  [6] = set("WARRIOR", "PALADIN", "HUNTER"),   -- polearms: druids only learn them in later expansions
  [7] = set("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "MAGE", "WARLOCK"), [8] = set("WARRIOR", "PALADIN", "HUNTER"),
  [10] = set("WARRIOR", "HUNTER", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"),
  [13] = set("WARRIOR", "HUNTER", "ROGUE", "SHAMAN", "DRUID"),
  [15] = set("WARRIOR", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"),
  [16] = set("WARRIOR", "HUNTER", "ROGUE"), [18] = set("WARRIOR", "HUNTER", "ROGUE"), [19] = set("PRIEST", "MAGE", "WARLOCK"),
}
function R.CanWear(link)
  local class = str(select(2, call(rawget(_G, "UnitClass"), "player")))
  local level = num(call(rawget(_G, "UnitLevel"), "player"))
  local instant = api(C_Item, "GetItemInfoInstant")
  local classID, subID
  if instant then classID, subID = select(6, call(instant, link)) end
  classID, subID = num(classID), num(subID)
  if class and classID and subID then
    local need
    if classID == 4 then
      local t = R.ARMOR_OK[subID]
      if t then need = t[class] or false end
    elseif classID == 2 then
      local t = R.WEAPON_OK[subID]
      if t then need = t[class] or false end
    end
    if need == false then return false end
    if need and level and level < need then return false end
  end
  local info = api(C_Item, "GetItemInfo")
  local minLevel = info and num(select(5, call(info, link)))
  if minLevel and level and minLevel > level then return false end
  return true
end

-- Slots -----------------------------------------------------------------------------------------------------------------
R.SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulders", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
  [9] = "Wrists", [10] = "Hands", [11] = "Ring", [12] = "Ring", [13] = "Trinket", [14] = "Trinket", [15] = "Back",
  [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }
R.EQUIP_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }   -- no shirt, no tabard

-- Equip location -> group. Weapons are planned as a set.
R.LOC_GROUP = {
  INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "back",
  INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands",
  INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "finger",
  INVTYPE_TRINKET = "trinket", INVTYPE_WEAPON = "weapon", INVTYPE_WEAPONMAINHAND = "weapon", INVTYPE_2HWEAPON = "weapon",
  INVTYPE_WEAPONOFFHAND = "weapon", INVTYPE_SHIELD = "weapon", INVTYPE_HOLDABLE = "weapon", INVTYPE_RANGED = "ranged",
  INVTYPE_RANGEDRIGHT = "ranged", INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged",
}
R.GROUP_SLOTS = { head = { 1 }, neck = { 2 }, shoulder = { 3 }, back = { 15 }, chest = { 5 }, wrist = { 9 }, hands = { 10 },
  waist = { 6 }, legs = { 7 }, feet = { 8 }, finger = { 11, 12 }, trinket = { 13, 14 }, weapon = { 16, 17 }, ranged = { 18 } }
R.GROUP_ORDER = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "finger", "trinket",
  "weapon", "ranged" }
R.GROUP_NAMES = { head = "Head", neck = "Neck", shoulder = "Shoulders", back = "Back", chest = "Chest", wrist = "Wrists",
  hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", finger = "Ring", trinket = "Trinket", weapon = "Weapon",
  ranged = "Ranged" }

-- Containers ------------------------------------------------------------------------------------------------------------
local function numSlots(bag)
  local f = api(C_Container, "GetContainerNumSlots")
  return num(f and call(f, bag)) or 0
end

-- One container slot: link, id, count. ok=false when the slot holds an item whose link cannot be read yet.
local function slotItem(bag, slot)
  local C = C_Container
  if C and C.GetContainerItemInfo then
    local info = call(C.GetContainerItemInfo, bag, slot)
    if type(info) == "table" then
      local link, id = str(info.hyperlink), num(info.itemID)
      if not link and C.GetContainerItemLink then link = str(call(C.GetContainerItemLink, bag, slot)) end
      if not link then return id == nil, nil end
      return true, link, id or R.IdFromLink(link), num(info.stackCount) or 1
    end
    if info ~= nil then return false end
    -- nil: an empty slot, unless the link says otherwise
    local link = C.GetContainerItemLink and str(call(C.GetContainerItemLink, bag, slot))
    if link then return true, link, R.IdFromLink(link), 1 end
    return true, nil
  end
  -- classic: icon, count, locked, quality, readable, lootable, link, filtered, noValue, itemID
  local info = rawget(_G, "GetContainerItemInfo")
  if info then
    local icon, count, _, _, _, _, link, _, _, id = call(info, bag, slot)
    link, id = str(link), num(id)
    if link then return true, link, id or R.IdFromLink(link), num(count) or 1 end
    if icon ~= nil or id ~= nil then return false end
    return true, nil
  end
  local g = rawget(_G, "GetContainerItemLink")
  if g then
    local link = str(call(g, bag, slot))
    if link then return true, link, R.IdFromLink(link), 1 end
    return true, nil
  end
  return true, nil
end

function R.BagIDs()
  local last = num(rawget(_G, "NUM_TOTAL_EQUIPPED_BAG_SLOTS")) or num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local out = {}
  for b = 0, math.max(0, math.min(last, 6)) do out[#out + 1] = b end
  return out
end

-- Bank: the classic bank (-1) and bank bags, and on 12.x the purchased character bank tabs. Duplicates are skipped.
function R.BankIDs()
  local out, seen = {}, {}
  -- your own bags are never bank (on 12.x bag 5 is the reagent bag, right where the classic bank bags began)
  for _, b in ipairs(R.BagIDs()) do seen[b] = true end
  local function add(b) if b and not seen[b] then seen[b] = true; out[#out + 1] = b end end
  add(num(Enum and Enum.BagIndex and Enum.BagIndex.Bank) or -1)
  local B = C_Bank
  if B and B.FetchPurchasedBankTabIDs then
    local kind = (Enum and Enum.BankType and Enum.BankType.Character) or 0
    local ids = call(B.FetchPurchasedBankTabIDs, kind)
    if type(ids) == "table" then for i = 1, math.min(#ids, 12) do add(num(ids[i])) end end
  end
  local first = (num(rawget(_G, "NUM_BAG_SLOTS")) or 4) + 1
  local n = num(rawget(_G, "NUM_BANKBAGSLOTS")) or 7
  for b = first, first + math.min(n, 8) - 1 do add(b) end
  return out
end

-- Reads containers into a list of { link, id, count, where }. ok=false when an item could not be read; empty is
-- whether every container reported zero slots.
function R.ReadContainers(ids, where)
  local out, ok, slotsSeen = {}, true, 0
  for _, bag in ipairs(ids) do
    local n = numSlots(bag)
    slotsSeen = slotsSeen + n
    for slot = 1, math.min(n, 200) do
      local good, link, id, count = slotItem(bag, slot)
      if not good then ok = false
      elseif link then out[#out + 1] = { link = link, id = id, count = count or 1, where = where, bag = bag, slot = slot } end
    end
  end
  return out, ok, slotsSeen == 0
end

-- Equipped: { [slot] = { link, id } }. ok=false when a slot has an item whose link is not readable yet.
function R.ReadEquipped()
  local out, ok = {}, true
  for _, slot in ipairs(R.EQUIP_SLOTS) do
    local link = str(call(GetInventoryItemLink, "player", slot))
    if link then
      out[slot] = { link = link, id = R.IdFromLink(link), where = "equipped", slot = slot }
    elseif GetInventoryItemID and num(call(GetInventoryItemID, "player", slot)) then
      ok = false
    end
  end
  return out, ok
end

-- Bank cache: read while the bank is open. A read with an unreadable item keeps the old cache (the bank does not
-- empty itself because a link is late); a bank that reports no slots at all is not loaded yet.
function R.ScanBank()
  if not me or not session.bankOpen then return false end
  local items, ok, empty = R.ReadContainers(R.BankIDs(), "bank")
  if not ok or empty then session.bankRetry = true; return false end
  session.bankRetry = nil
  local keep = {}
  for _, it in ipairs(items) do
    local loc = R.EquipLoc(it.link)
    if not loc and not R.IsCached(it.id) then
      -- not loaded yet: the old cache stays until the whole bank can be read
      R.RequestItem(it.id)
      session.bankRetry = true
      return false
    end
    if loc and R.LOC_GROUP[loc] and #keep < R.MAX_BANK then
      keep[#keep + 1] = { link = it.link:sub(1, R.MAX_LINK), count = math.max(1, math.floor(it.count or 1)) }
    end
  end
  me.bank = { at = wallNow(), items = keep }
  session.dirty = true
  return true
end

-- Inventory ---------------------------------------------------------------------------------------------------------------
-- inst = { key, link, id, name, loc (equip location), group, where ("equipped"/"bags"/"bank"), slot, res (or nil) }
-- Returns inst, or nil plus loading=true when the item's equip location is not known yet.
local function makeInst(it, uid)
  local id = it.id or R.IdFromLink(it.link)
  local loc = R.EquipLoc(it.link)
  if not loc then
    if not R.IsCached(id) then R.RequestItem(id); return nil, true end
    return nil
  end
  local group = R.LOC_GROUP[loc]
  if not group then return nil end
  if id and me and me.ignore and me.ignore[id] and it.where ~= "equipped" then return nil end
  -- what you cannot wear (armor type, shield, weapon type, level) is never suggested
  if it.where ~= "equipped" and not R.CanWear(it.link) then return nil end
  return { uid = uid, key = R.ItemKey(it.link), link = it.link, id = id, name = R.NameFromLink(it.link) or ("item " .. tostring(id)),
    loc = loc, group = group, where = it.where, slot = it.slot, res = R.LinkResist(it.link), enchant = R.EnchantOf(it.link) }
end

function R.Collect()
  local inv = { equipped = {}, list = {}, loading = 0, bagsOk = true, equipOk = true, bankAt = me and me.bank and me.bank.at }
  local function add(inst, loading, slot, copy)
    if loading then inv.loading = inv.loading + 1 end
    if not inst then return end
    if slot then inv.equipped[slot] = inst end
    inv.list[#inv.list + 1] = inst
    if not inst.res and not copy then inv.loading = inv.loading + 1 end   -- a second bank copy is the same item
  end
  local eq, eqOk = R.ReadEquipped()
  inv.equipOk = eqOk
  for _, slot in ipairs(R.EQUIP_SLOTS) do
    local it = eq[slot]
    if it then local inst, loading = makeInst(it, string.format("e%02d", slot)); add(inst, loading, slot) end
  end
  local bags, bagsOk = R.ReadContainers(R.BagIDs(), "bags")
  inv.bagsOk = bagsOk
  for _, it in ipairs(bags) do
    local inst, loading = makeInst(it, string.format("b%02d:%03d", it.bag, it.slot))
    add(inst, loading)
  end
  if me and me.bank and type(me.bank.items) == "table" then
    for i, it in ipairs(me.bank.items) do
      for c = 1, math.min(it.count or 1, 2) do   -- two copies at most matter (two rings, two trinkets)
        local inst, loading = makeInst({ link = it.link, where = "bank" }, string.format("k%03d:%d", i, c))
        add(inst, loading and c == 1, nil, c > 1)
      end
    end
  end
  return inv
end

-- Current total from the character: base, total. nil when hidden or missing.
function R.CurrentTotal(idx)
  local f = rawget(_G, "UnitResistance")
  if not f then return nil end
  local _, total = call(f, "player", idx)
  total = num(total)
  if total and total >= -R.MAX_RES and total <= R.MAX_RES then return math.floor(total) end
  return nil
end

-- Planning ------------------------------------------------------------------------------------------------------------------
local function resOf(inst, key) return inst and inst.res and inst.res[key] or 0 end

local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local OFF_ONLY = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_WEAPONOFFHAND = true }

-- Best weapon set: returns { value, mh, oh, changes } and the current value.
function R.PlanWeapons(inv, key, allowWeapons)
  local curMH, curOH = inv.equipped[16], inv.equipped[17]
  local current = resOf(curMH, key) + resOf(curOH, key)
  local best = { value = current, mh = curMH, oh = curOH, changes = 0 }
  if allowWeapons == false then return best, current end
  -- dual wield is only assumed when you already hold a weapon in the off hand
  local dual = curOH and (curOH.loc == "INVTYPE_WEAPON" or curOH.loc == "INVTYPE_WEAPONOFFHAND")
  local mhs, ohs, twos = {}, { false }, {}
  for _, it in ipairs(inv.list) do
    if it.group == "weapon" then
      if it.loc == "INVTYPE_2HWEAPON" then twos[#twos + 1] = it
      elseif ONE_HAND[it.loc] then
        mhs[#mhs + 1] = it
        if dual and it.loc == "INVTYPE_WEAPON" then ohs[#ohs + 1] = it end
      elseif OFF_ONLY[it.loc] then
        if it.loc ~= "INVTYPE_WEAPONOFFHAND" or dual then ohs[#ohs + 1] = it end
      end
    end
  end
  local function bankN(a, b) return ((a and a.where == "bank") and 1 or 0) + ((b and b.where == "bank") and 1 or 0) end
  best.bank = 0
  local function consider(mh, oh, value)
    local changes = ((mh or nil) ~= curMH and 1 or 0) + ((oh or nil) ~= curOH and 1 or 0)
    local bank = bankN(mh, oh)
    -- a tie goes to fewer changed items, then to fewer items from the bank
    if value > best.value or (value == best.value and (changes < best.changes or (changes == best.changes and bank < best.bank))) then
      best = { value = value, mh = mh or nil, oh = oh or nil, changes = changes, bank = bank }
    end
  end
  for _, t in ipairs(twos) do consider(t, nil, resOf(t, key)) end
  for _, m in ipairs(mhs) do
    for _, o in ipairs(ohs) do
      if o == false then consider(m, nil, resOf(m, key))
      elseif o ~= m then consider(m, o, resOf(m, key) + resOf(o, key)) end
    end
  end
  return best, current
end

-- Pair groups (rings, trinkets): swaps in order, each replacing the weakest worn one with the best unworn one.
-- The same item twice needs two copies (each copy is its own entry).
function R.PlanPair(inv, group, key)
  local slots = R.GROUP_SLOTS[group]
  local worn = {}
  for _, s in ipairs(slots) do worn[#worn + 1] = { slot = s, inst = inv.equipped[s] } end
  local used = {}
  for _, w in ipairs(worn) do if w.inst then used[w.inst] = true end end
  local cands = {}
  for _, it in ipairs(inv.list) do if it.group == group and not used[it] and resOf(it, key) > 0 then cands[#cands + 1] = it end end
  table.sort(cands, function(a, b)
    local ra, rb = resOf(a, key), resOf(b, key)
    if ra ~= rb then return ra > rb end
    return a.uid < b.uid
  end)
  local steps = {}
  for _, c in ipairs(cands) do
    table.sort(worn, function(a, b)
      local ra, rb = resOf(a.inst, key), resOf(b.inst, key)
      if ra ~= rb then return ra < rb end
      return a.slot < b.slot
    end)
    local w = worn[1]
    local gain = resOf(c, key) - resOf(w.inst, key)
    if gain <= 0 then break end
    steps[#steps + 1] = { group = group, slot = w.slot, item = c, from = w.inst, gain = gain, changes = 1 }
    w.inst = c
  end
  return steps
end

-- The full plan for one school. target: optional number.
-- plan = { school, current, gear, other, possible, steps = { { group, slot, item, from, gain, changes, mh, oh } },
--          toTarget (steps needed), reach (bool), loading, incomplete, estimated (true when the total was not readable) }
function R.Plan(inv, schoolKey, target, opts)
  local s = R.BY_KEY[schoolKey]
  if not s or not inv then return nil end
  opts = opts or {}
  local key = s.key
  local gear = 0
  for _, inst in pairs(inv.equipped) do gear = gear + resOf(inst, key) end
  local total = opts.current
  if total == nil then total = R.CurrentTotal(s.idx) end
  local plan = { school = s, gear = gear, steps = {}, loading = inv.loading, incomplete = not (inv.bagsOk and inv.equipOk),
    bankAt = inv.bankAt }
  if total then plan.current = total else plan.current, plan.estimated = gear, true end
  plan.other = plan.current - gear
  for _, g in ipairs(R.GROUP_ORDER) do
    if g == "finger" or g == "trinket" then
      for _, st in ipairs(R.PlanPair(inv, g, key)) do plan.steps[#plan.steps + 1] = st end
    elseif g == "weapon" then
      local best, cur = R.PlanWeapons(inv, key, opts.weapons)
      if best.value > cur then
        plan.steps[#plan.steps + 1] = { group = "weapon", slot = 16, item = best.mh, oh = best.oh, mh = best.mh,
          from = inv.equipped[16], fromOH = inv.equipped[17], gain = best.value - cur, changes = math.max(1, best.changes) }
      end
    else
      local slot = R.GROUP_SLOTS[g][1]
      local worn = inv.equipped[slot]
      -- the best unworn item for the slot; on a tie the one in your bags wins over the one in the bank
      local bestInst, bestRes = nil, resOf(worn, key)
      for _, it in ipairs(inv.list) do
        if it.group == g and it ~= worn then
          local r = resOf(it, key)
          if r > bestRes or (bestInst and r == bestRes and it.where == "bags" and bestInst.where == "bank") then
            bestInst, bestRes = it, r
          end
        end
      end
      if bestInst then
        plan.steps[#plan.steps + 1] = { group = g, slot = slot, item = bestInst, from = worn, gain = bestRes - resOf(worn, key), changes = 1 }
      end
    end
  end
  -- biggest gain first; a tie goes to fewer changed items, then to items in the bags (no trip to the bank)
  for i, st in ipairs(plan.steps) do
    st.order = i
    st.bank = ((st.item and st.item.where == "bank") and 1 or 0) + ((st.oh and st.oh ~= st.item and st.oh.where == "bank") and 1 or 0)
  end
  table.sort(plan.steps, function(a, b)
    if a.gain ~= b.gain then return a.gain > b.gain end
    if a.changes ~= b.changes then return a.changes < b.changes end
    if a.bank ~= b.bank then return a.bank < b.bank end
    return a.order < b.order
  end)
  local sum = 0
  for _, st in ipairs(plan.steps) do sum = sum + st.gain end
  plan.possible = plan.current + sum
  target = num(target)
  if target and target > 0 then
    plan.target = math.floor(target)
    local need, n, acc = plan.target - plan.current, 0, 0
    if need <= 0 then plan.toTarget, plan.reach = 0, true
    else
      for _, st in ipairs(plan.steps) do
        n = n + 1
        acc = acc + st.gain
        if acc >= need then break end
      end
      plan.reach = acc >= need
      plan.toTarget = plan.reach and n or #plan.steps
    end
  end
  return plan
end

-- Classic estimate of the average share of a spell's damage resisted: 0.75 * R / (5 * caster level), at most 75 %.
-- Forever has not published its formula; this is shown as an estimate only.
function R.Mitigation(res, level)
  res, level = num(res), num(level)
  if not res or res <= 0 then return 0 end
  if not level or level < 1 then level = R.DEFAULT_LEVEL end
  local v = 0.75 * res / (5 * level)
  if v ~= v or v < 0 then return 0 end
  return math.min(0.75, v)
end

function R.Pct(v) return string.format("%d%%", math.floor((v or 0) * 100 + 0.5)) end

function R.ConsumableCount(schoolKey)
  local ids = R.CONSUMABLES[schoolKey]
  if not ids then return 0, true end
  local total, known = 0, true
  local f = api(C_Item, "GetItemCount")
  for _, id in ipairs(ids) do
    local n = f and num(call(f, id))
    if n then total = total + math.max(0, math.floor(n)) else known = false end
  end
  return total, known
end

-- Compute (lazy) ---------------------------------------------------------------------------------------------------------
function R.Settings() return db and db.opts or {} end

function R.Compute(force)
  if not me then return nil end
  if inCombat() and session.inv and not force then return session.inv end
  if not session.dirty and session.inv and not force then return session.inv end
  session.inv = R.Collect()
  session.plans = {}
  session.dirty = false
  session.computedAt = clockNow()
  return session.inv
end

function R.GetPlan(schoolKey)
  local inv = R.Compute()
  if not inv then return nil end
  local p = session.plans[schoolKey]
  if p then return p end
  p = R.Plan(inv, schoolKey, me.targets[schoolKey], { weapons = db.opts.weapons })
  session.plans[schoolKey] = p
  return p
end

function R.MarkDirty()
  session.dirty = true
  session.plans = {}
  if R.IsShown and R.IsShown() then R.Schedule() end
end

function R.Schedule()
  if session.pending then return end
  session.pending = true
  after(R.DEBOUNCE, function()
    session.pending = false
    if inCombat() then return end
    if R.IsShown and R.IsShown() then R.Compute(); R.Changed("data") end
  end)
end

-- Text ----------------------------------------------------------------------------------------------------------------------
function R.WhereText(inst)
  if not inst then return "" end
  if inst.where == "bank" then return " (bank)" end
  if inst.where == "bags" then return " (bags)" end
  return ""
end

function R.StepLine(st, key)
  local name = R.GROUP_NAMES[st.group] or "Slot"
  if st.group == "weapon" then
    -- only the pieces that change are named
    local new, old = {}, {}
    if st.mh and st.mh ~= st.from then new[#new + 1] = st.mh.name .. R.WhereText(st.mh) end
    if st.oh and st.oh ~= st.fromOH then new[#new + 1] = st.oh.name .. R.WhereText(st.oh) end
    if st.from and st.from ~= st.mh then old[#old + 1] = st.from.name end
    if st.fromOH and st.fromOH ~= st.oh then old[#old + 1] = st.fromOH.name end
    local line = string.format("+%d  %s: %s", st.gain, name, #new > 0 and table.concat(new, " + ") or "empty off hand")
    if #old > 0 then line = line .. " instead of " .. table.concat(old, " + ") end
    return line
  end
  local line = string.format("+%d  %s: %s%s", st.gain, name, st.item and st.item.name or "?", R.WhereText(st.item))
  if st.from then
    line = line .. " instead of " .. st.from.name
    if st.from.enchant and st.from.where == "equipped" then line = line .. " (its enchant comes off with it)" end
  end
  return line
end

function R.TargetLine(plan)
  if not plan.target then return nil end
  if plan.current >= plan.target then return string.format("Target %d: reached (%d).", plan.target, plan.current) end
  if plan.reach then
    return string.format("Target %d: %d short; %s from what you own.", plan.target, plan.target - plan.current,
      plural(plan.toTarget, "swap") .. " get" .. (plan.toTarget == 1 and "s" or "") .. " you there")
  end
  return string.format("Target %d: %d short, and what you own reaches %d at most.", plan.target, plan.target - plan.current, plan.possible)
end

function R.SummaryLine(plan)
  local s = plan.school
  local head = string.format("%s %d%s", s.name, plan.current, plan.estimated and " (gear only; the total was not readable)" or "")
  if not plan.estimated then
    -- other can be below zero: a debuff (a curse) or worn gear that gives nothing right now
    head = head .. string.format(" (gear %d, %s %d)", plan.gear, plan.other < 0 and "debuffs" or "other", plan.other)
  end
  if #plan.steps == 0 then return head .. "; nothing you own raises it." end
  return head .. string.format("; up to %d with what you own (%s).", plan.possible, plural(#plan.steps, "swap"))
end

function R.Notes(plan)
  local out = {}
  if plan.loading and plan.loading > 0 then out[#out + 1] = plural(plan.loading, "item") .. " still loading: the numbers may still rise." end
  if plan.incomplete then out[#out + 1] = "Some items could not be read yet; open the window again in a moment." end
  if not plan.bankAt then out[#out + 1] = "Bank not seen yet on this character: visit a banker once to include it."
  elseif not session.bankOpen then
    -- the bank list is a snapshot from your last visit: say how old it is
    local age = plan.bankAt > 0 and (wallNow() - plan.bankAt) or nil
    if not age or age < 0 then out[#out + 1] = "Bank items as of an earlier visit (time unknown)."
    elseif age >= 86400 then out[#out + 1] = "Bank items as of your visit " .. plural(math.floor(age / 86400), "day") .. " ago."
    elseif age >= 3600 then out[#out + 1] = "Bank items as of your visit " .. plural(math.floor(age / 3600), "hour") .. " ago." end
  end
  return out
end

function R.PlanToChat(plan)
  say(R.SummaryLine(plan))
  local t = R.TargetLine(plan)
  if t then say(t) end
  for i, st in ipairs(plan.steps) do
    if i > 8 then say("  and " .. (#plan.steps - 8) .. " more in the window (/resist)."); break end
    say("  " .. R.StepLine(st, plan.school.key))
  end
  for _, n in ipairs(R.Notes(plan)) do say(n) end
end

-- Group check (opt-in) ------------------------------------------------------------------------------------------------------
-- Names are compared as Name-Realm.
local function myRealm()
  local r = str(call(rawget(_G, "GetNormalizedRealmName")))
  if not r then r = str(call(rawget(_G, "GetRealmName"))); if r then r = r:gsub("[%s%-]", "") end end
  return r
end

function R.FullName(name, realm)
  name = str(name)
  if not name then return nil end
  if name:find("-", 1, true) then return name end
  realm = str(realm) or myRealm()
  if realm then return name .. "-" .. realm:gsub("[%s%-]", "") end
  return name
end

function R.ShortName(full)
  full = str(full)
  if not full then return "?" end
  local base, realm = full:match("^([^%-]+)%-(.+)$")
  if base and realm == myRealm() then return base end
  return full
end

function R.InGroup() return (IsInGroup and IsInGroup()) and true or false end
function R.InRaid() return (IsInRaid and IsInRaid()) and true or false end
function R.GroupChannel()
  if not R.InGroup() then return nil end
  if call(IsInGroup, rawget(_G, "LE_PARTY_CATEGORY_INSTANCE") or 2) == true then return "INSTANCE_CHAT" end
  return R.InRaid() and "RAID" or "PARTY"
end

-- Roster: list of { unit, full }. Unloaded names are skipped (unknown, not absent). nil when out of a group.
function R.Roster()
  if not R.InGroup() then return nil end
  local out = {}
  local n = num(call(GetNumGroupMembers)) or 0
  local raid = R.InRaid()
  local units = {}
  if raid then for i = 1, math.min(n, 40) do units[#units + 1] = "raid" .. i end
  else
    units[1] = "player"
    for i = 1, math.min(math.max(n - 1, 0), 4) do units[#units + 1] = "party" .. i end
  end
  for _, u in ipairs(units) do
    local name, realm = call(rawget(_G, "UnitFullName") or UnitName, u)
    name = str(name)
    local unknown = rawget(_G, "UNKNOWNOBJECT")
    if name and name ~= unknown and name ~= "Unknown" then out[#out + 1] = { unit = u, full = R.FullName(name, realm) } end
  end
  return out
end

function R.IsMember(full)
  local roster = R.Roster()
  if not roster or not full then return false end
  for _, r in ipairs(roster) do if r.full == full then return true end end
  return false
end

function R.MyFullName()
  local name, realm = call(rawget(_G, "UnitFullName") or UnitName, "player")
  return R.FullName(name, realm)
end

local function chatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  return call(f) == true
end

-- 12.x returns Enum.SendAddonMessageResult (0 = success); older clients a boolean or nothing.
function R.SendAddon(msg, channel)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f or not channel then return false end
  local ok, r = pcall(f, R.PREFIX, msg, channel)
  if not ok then return false end
  local success = (Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success) or 0
  return r == nil or r == true or r == success
end

-- Listens to addon messages only while sharing is on or a check of yours is collecting answers.
function R.UpdateListening()
  local f = R.eventFrame
  if not f then return end
  local want = me ~= nil and not R.Paused() and (db.opts.share or (session.query ~= nil))
  if want and not session.listening then pcall(f.RegisterEvent, f, "CHAT_MSG_ADDON"); session.listening = true
  elseif not want and session.listening then pcall(f.UnregisterEvent, f, "CHAT_MSG_ADDON"); session.listening = false end
end

-- "A1:f:fr:n:s:a:pf:pfr:pn:ps:pa" - now and possible, in R.SCHOOLS order.
function R.AnswerText()
  local inv = R.Compute(true)
  if not inv then return nil end
  local now, pos = {}, {}
  for _, s in ipairs(R.SCHOOLS) do
    local p = R.Plan(inv, s.key, nil, { weapons = db.opts.weapons })
    now[#now + 1] = math.max(0, math.min(R.MAX_RES, p.current))
    pos[#pos + 1] = math.max(0, math.min(R.MAX_RES, p.possible))
  end
  return "A1:" .. table.concat(now, ":") .. ":" .. table.concat(pos, ":")
end

function R.ParseAnswer(msg)
  msg = str(msg)
  if not msg or #msg > R.MAX_MSG then return nil end
  if msg:sub(1, 3) ~= "A1:" then return nil end
  local vals = {}
  for part in msg:sub(4):gmatch("[^:]+") do
    if #vals >= 10 then return nil end
    local v = tonumber(part)
    if not v or v ~= math.floor(v) or v < 0 or v > R.MAX_RES then return nil end
    vals[#vals + 1] = v
  end
  if #vals ~= 10 then return nil end
  local now, pos = {}, {}
  for i, s in ipairs(R.SCHOOLS) do now[s.key] = vals[i]; pos[s.key] = math.max(vals[i], vals[i + 5]) end
  return now, pos
end

-- Your click: ask the group. A check that is still collecting is not restarted (its answers stay).
function R.Ask()
  if R.Paused() then say("paused - /resist on to resume"); return false end
  if inCombat() then say("not in combat; nothing was sent. Ask again after the fight."); return false end
  local channel = R.GroupChannel()
  if not channel then say("you are not in a group."); return false end
  if session.query and clockNow() - session.query.at < R.QUERY_TIME then
    say("a check is still collecting answers (" .. math.ceil(R.QUERY_TIME - (clockNow() - session.query.at)) .. " s left).")
    return false
  end
  if chatLocked() then say("addon messages are locked right now (boss encounter); nothing was sent."); return false end
  session.token = session.token + 1
  local q = { at = clockNow(), token = session.token, channel = channel }
  session.query = q
  R.UpdateListening()
  if not R.SendAddon("Q1", channel) then
    session.query = nil
    R.UpdateListening()
    say("the game did not send the check (throttled or locked); nothing was asked. Try again in a moment.")
    return false
  end
  session.answers = {}
  local mine = R.MyFullName()
  local text = R.AnswerText()
  local now, pos = R.ParseAnswer(text)
  if mine and now then session.answers[mine] = { now = now, pos = pos, at = clockNow(), self = true } end
  local token = q.token
  after(R.QUERY_TIME, function() R.EndQuery(token) end)
  say("asked your group. Players with Resistwise and sharing on answer within a minute.")
  R.Changed("group")
  return true
end

function R.EndQuery(token)
  local q = session.query
  if not q or q.token ~= token then return end   -- a stale timer from an older check does nothing
  session.query = nil
  R.UpdateListening()
  R.Changed("group")
end

function R.Reply(asker)
  local channel = R.GroupChannel()
  if not channel then return false end
  local text = R.AnswerText()
  if not text then return false end
  if R.SendAddon(text, channel) then
    session.lastAnswer[asker] = clockNow()
    session.lastAny = clockNow()
    return true
  end
  return false
end

function R.OnAddonMessage(prefix, msg, channel, sender)
  if isSecret(prefix) or prefix ~= R.PREFIX then return end
  if R.Paused() then return end
  if isSecret(msg) or isSecret(channel) or isSecret(sender) then return end
  if channel ~= "RAID" and channel ~= "PARTY" and channel ~= "INSTANCE_CHAT" then return end
  msg = str(msg)
  if not msg or #msg > R.MAX_MSG then return end
  local who = R.FullName(sender)
  if not who or who == R.MyFullName() then return end
  if not R.IsMember(who) then return end
  if msg == "Q1" then
    if not db.opts.share then return end
    local t = clockNow()
    if session.lastAnswer[who] and t - session.lastAnswer[who] < R.REPLY_GAP then return end
    if session.lastAny and t - session.lastAny < R.REPLY_ANY_GAP then return end
    if inCombat() then session.replyAfterCombat = { who = who, at = t }; return end
    R.Reply(who)
  else
    local q = session.query
    if not q then return end
    local now, pos = R.ParseAnswer(msg)
    if not now then return end
    session.answers[who] = { now = now, pos = pos, at = clockNow() }
    R.Changed("group")
  end
end

-- Group table rows for one school: { name, now, pos, below, answered }. Members without an answer are listed too.
function R.GroupRows(schoolKey)
  local rows, seen = {}, {}
  local target = me and me.targets[schoolKey]
  local roster = R.Roster() or {}
  local member = {}
  for _, r in ipairs(roster) do member[r.full] = true end
  for full, a in pairs(session.answers) do
    -- someone who left the group since answering is no longer listed or counted
    if a.self or member[full] then
      seen[full] = true
      local nowV, posV = a.now[schoolKey] or 0, a.pos[schoolKey] or 0
      rows[#rows + 1] = { full = full, name = R.ShortName(full), now = nowV, pos = posV, answered = true, self = a.self,
        below = target and nowV < target or false }
    end
  end
  for _, r in ipairs(roster) do
    if not seen[r.full] then rows[#rows + 1] = { full = r.full, name = R.ShortName(r.full), answered = false } end
  end
  table.sort(rows, function(a, b)
    if a.answered ~= b.answered then return a.answered end
    if a.answered and a.now ~= b.now then return a.now < b.now end
    return a.full < b.full
  end)
  return rows
end

function R.GroupLine(schoolKey)
  local rows = R.GroupRows(schoolKey)
  local answered, below, missing = 0, 0, 0
  for _, r in ipairs(rows) do
    if r.answered then answered = answered + 1; if r.below then below = below + 1 end else missing = missing + 1 end
  end
  local s = R.BY_KEY[schoolKey]
  local line = string.format("%s: %s answered", s.name, plural(answered, "player"))
  if me.targets[schoolKey] then line = line .. string.format(", %d below your target %d", below, me.targets[schoolKey]) end
  if missing > 0 then line = line .. string.format(", %s without an answer (no Resistwise, sharing off or offline)", plural(missing, "player")) end
  return line .. "."
end

-- Tooltip lines ------------------------------------------------------------------------------------------------------------
-- "Resistwise: +16 Fire (Back now +0: +16)". nil when there is nothing to say.
function R.TooltipText(link)
  if not db or not db.opts.tooltip or R.Paused() or inCombat() then return nil end
  local loc = R.EquipLoc(link)
  local group = loc and R.LOC_GROUP[loc]
  if not group then return nil end
  local res = R.LinkResist(link)
  if not res then return nil end
  -- what you wear now, read from the slots themselves (the window's last scan may be old); one or two cached reads
  local worn, wornOk = {}, true
  if group ~= "weapon" then
    for i, slot in ipairs(R.GROUP_SLOTS[group]) do
      local l = str(call(GetInventoryItemLink, "player", slot))
      if l then
        local r = R.LinkResist(l)
        if not r then wornOk = false end
        worn[i] = { res = r }
      else
        worn[i] = false
      end
    end
  end
  local parts = {}
  for _, s in ipairs(R.SCHOOLS) do
    local v = res[s.key]
    if v and v > 0 then
      local text = string.format("+%d %s", v, s.name)
      if wornOk and group ~= "weapon" then
        local low = nil
        for _, w in ipairs(worn) do
          local r = resOf(w or nil, s.key)
          if low == nil or r < low then low = r end
        end
        local d = v - (low or 0)
        if d > 0 then text = text .. string.format(" (%s now +%d: +%d)", R.GROUP_NAMES[group], low or 0, d) end
      end
      parts[#parts + 1] = text
    end
  end
  if #parts == 0 then return nil end
  return "Resistwise: " .. table.concat(parts, ", ")
end

-- Status, sample ------------------------------------------------------------------------------------------------------------
function R.StatusLine()
  local parts = {}
  local t = {}
  for _, s in ipairs(R.SCHOOLS) do if me.targets[s.key] then t[#t + 1] = s.name .. " " .. me.targets[s.key] end end
  parts[#parts + 1] = #t > 0 and ("targets: " .. table.concat(t, ", ")) or "no targets set"
  parts[#parts + 1] = "sharing " .. (db.opts.share and "on" or "off")
  if me.bank and me.bank.at then parts[#parts + 1] = "bank: " .. plural(#me.bank.items, "item") .. " that can be worn"
  else parts[#parts + 1] = "bank not seen yet" end
  local n = 0
  for _ in pairs(me.ignore) do n = n + 1 end
  if n > 0 then parts[#parts + 1] = n .. " ignored" end
  if R.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, ", ") .. "."
end

function R.Sample()
  local cloak = { uid = "s1", name = "Onyxia Scale Cloak", group = "back", where = "bank", res = { fire = 16 } }
  local ring = { uid = "s2", name = "Ring of Fire Resistance", group = "finger", where = "bags", res = { fire = 12 } }
  local old = { uid = "s3", name = "Cape of the Black Baron", group = "back", where = "equipped", res = {}, enchant = 1 }
  local plan = { school = R.BY_KEY.fire, current = 54, gear = 15, other = 39, possible = 82, target = 70, loading = 0,
    bankAt = 1, steps = { { group = "back", slot = 15, item = cloak, from = old, gain = 16, changes = 1 },
      { group = "finger", slot = 12, item = ring, gain = 12, changes = 1 } } }
  plan.reach, plan.toTarget = true, 1
  return plan
end

-- Changes, settings, init -----------------------------------------------------------------------------------------------------
local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
function R.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

R.DEFAULTS = { tooltip = true, share = false, weapons = true }

function R.Init()
  ResistwiseDB = type(ResistwiseDB) == "table" and ResistwiseDB or {}
  db = ResistwiseDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(db.opts) do
    if k == "level" then
      if type(v) ~= "number" or v ~= v or v < 1 or v > 100 then db.opts.level = nil else db.opts.level = math.floor(v) end
    elseif R.DEFAULTS[k] == nil or type(v) ~= "boolean" then db.opts[k] = nil end
  end
  for k, v in pairs(R.DEFAULTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  for k in pairs(db) do if k ~= "opts" then db[k] = nil end end
  ResistwiseCharDB = type(ResistwiseCharDB) == "table" and ResistwiseCharDB or {}
  me = ResistwiseCharDB
  if me.paused ~= true then me.paused = nil end
  -- targets: known schools, whole numbers 1..999
  local t = type(me.targets) == "table" and me.targets or {}
  me.targets = {}
  for k, v in pairs(t) do
    if R.BY_KEY[k] and type(v) == "number" and v == v and v >= 1 and v <= R.MAX_RES then me.targets[k] = math.floor(v) end
  end
  -- ignored item IDs
  local ig = type(me.ignore) == "table" and me.ignore or {}
  me.ignore = {}
  local n = 0
  for k, v in pairs(ig) do
    if n >= R.MAX_IGNORE then break end
    if type(k) == "number" and k == math.floor(k) and k > 0 and v == true then me.ignore[k] = true; n = n + 1 end
  end
  -- bank cache: item links only, capped
  local b = type(me.bank) == "table" and me.bank or nil
  me.bank = nil
  if b and type(b.items) == "table" then
    local items = {}
    for _, it in ipairs(b.items) do
      if #items >= R.MAX_BANK then break end
      if type(it) == "table" and type(it.link) == "string" and #it.link <= R.MAX_LINK and R.ItemKey(it.link) then
        local c = type(it.count) == "number" and it.count == it.count and math.max(1, math.min(1000, math.floor(it.count))) or 1
        items[#items + 1] = { link = it.link, count = c }
      end
    end
    me.bank = { at = (type(b.at) == "number" and b.at == b.at) and b.at or 0, items = items }
  end
  for k in pairs(me) do
    if k ~= "paused" and k ~= "targets" and k ~= "ignore" and k ~= "bank" then me[k] = nil end
  end
  R.db, R.me = db, me
  session.dirty = true
end

function R.BossLevel() return (db and db.opts.level) or R.DEFAULT_LEVEL end

function R.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.query = nil
    session.replyAfterCombat = nil
    if R.HideAll then R.HideAll() end
    say("paused on this character: no window, tooltip lines or answers to group checks. /resist on to resume.")
  else
    say("on.")
    R.MarkDirty()
  end
  R.UpdateListening()
  R.Changed("paused")
end

function R.OnCombat(on)
  session.combat = on
  if on then
    if R.HideForCombat then R.HideForCombat() end
    return
  end
  -- a request that came in during the fight is answered now, if it is still fresh
  local pend = session.replyAfterCombat
  session.replyAfterCombat = nil
  if pend and clockNow() - pend.at <= R.QUERY_TIME and db.opts.share and not R.Paused() and R.IsMember(pend.who) then
    R.Reply(pend.who)
  end
  if session.dirty and R.IsShown and R.IsShown() then R.Schedule() end
end

-- Slash ------------------------------------------------------------------------------------------------------------------
R.HELP = {
  "/resist - open the window (your resistances and what you could reach with what you own)",
  "/resist fire|frost|nature|shadow|arcane - the same plan in chat",
  "/resist target <school> <number|off> - your goal for a school, e.g. /resist target fire 100",
  "/resist ask - ask your group for their numbers (only players with sharing on answer)",
  "/resist share on|off - answer group checks with your resistance numbers (off by default)",
  "/resist ignore <item link or ID> | unignore <...> | ignores - leave an item out of the plan",
  "/resist weapons on|off - include weapon and shield swaps   /resist tooltip on|off - lines on item tooltips",
  "/resist level <number> - enemy level for the classic estimate (63 = raid boss)   /resist status   /resist test - a sample",
  "/resist off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function R.ParseItemArg(arg)
  arg = str(arg)
  if not arg then return nil end
  return R.IdFromLink(arg) or tonumber(arg:match("^%s*(%d+)%s*$"))
end

function R.Slash(input)
  if not me then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then R.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then R.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(R.HELP) do say(l) end
  elseif R.Paused() and cmd ~= "status" then say("paused - /resist on to resume")
  elseif cmd == "" or cmd == "show" then
    if R.Toggle then R.Toggle() else R.PlanToChat(R.GetPlan("fire")) end
  elseif R.BY_KEY[cmd] then
    if inCombat() then say("after combat."); return end
    R.MarkDirty()
    R.PlanToChat(R.GetPlan(cmd))
  elseif cmd == "target" then
    local sk, val = larg:match("^(%a+)%s*(%S*)$")
    local s = sk and R.BY_KEY[sk]
    if not s then say("usage: /resist target <fire|frost|nature|shadow|arcane> <number|off>"); return end
    if val == "off" or val == "0" or val == "" then
      me.targets[s.key] = nil
      say(s.name .. " target cleared.")
    else
      local v = val:match("^%d+$") and tonumber(val)
      if not v or v < 1 or v > R.MAX_RES then say("the target must be a whole number from 1 to " .. R.MAX_RES .. "."); return end
      me.targets[s.key] = v
      say(string.format("%s target: %d.", s.name, v))
    end
    session.plans = {}
    R.Changed("opts")
  elseif cmd == "ask" or cmd == "check" then R.Ask()
  elseif cmd == "share" or cmd == "tooltip" or cmd == "weapons" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    if cmd == "share" then
      say(db.opts.share and "sharing on: when someone in your group asks, Resistwise answers with your resistance numbers (nothing else)."
        or "sharing off: group checks get no answer from you.")
      R.UpdateListening()
    else
      say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    end
    session.plans = {}
    R.Changed("opts")
  elseif cmd == "level" then
    local v = arg:match("^%d+$") and tonumber(arg)
    if not v or v < 1 or v > 100 then say("usage: /resist level <1-100> (a raid boss counts as 63)"); return end
    db.opts.level = v
    say("enemy level for the estimate: " .. v .. ".")
    R.Changed("opts")
  elseif cmd == "ignore" or cmd == "unignore" then
    local id = R.ParseItemArg(arg)
    if not id or id <= 0 then say("usage: /resist " .. cmd .. " <item link or ID>"); return end
    if cmd == "ignore" then
      local n = 0
      for _ in pairs(me.ignore) do n = n + 1 end
      if not me.ignore[id] and n >= R.MAX_IGNORE then say("you already ignore " .. R.MAX_IGNORE .. " items: unignore one first."); return end
      me.ignore[id] = true
      say("item " .. id .. " is left out of the plan (unless you wear it).")
    else
      say(me.ignore[id] and ("item " .. id .. " counts again.") or ("item " .. id .. " was not ignored."))
      me.ignore[id] = nil
    end
    R.MarkDirty()
    R.Changed("opts")
  elseif cmd == "ignores" then
    local ids = {}
    for k in pairs(me.ignore) do ids[#ids + 1] = k end
    table.sort(ids)
    say(#ids > 0 and ("ignored item IDs: " .. table.concat(ids, ", ")) or "nothing ignored.")
  elseif cmd == "status" then say(R.StatusLine())
  elseif cmd == "test" then
    local p = R.Sample()
    say("sample (nothing is stored):")
    R.PlanToChat(p)
  else
    for _, l in ipairs(R.HELP) do say(l) end
  end
end

-- /resist is claimed only at login and only if no other addon uses it; /resistwise always.
function R.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "RESISTWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function R.RegisterSlash(claim)
  SLASH_RESISTWISE1 = "/resistwise"
  if claim and SLASH_RESISTWISE2 == nil and not R.SlashTaken("/resist") then SLASH_RESISTWISE2 = "/resist" end
  SlashCmdList.RESISTWISE = R.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
R.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED",
  "BAG_UPDATE_DELAYED", "UNIT_RESISTANCES", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
  "GET_ITEM_INFO_RECEIVED", "GROUP_ROSTER_UPDATE" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function R.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Resistwise" then return end
    R.Init()
    R.RegisterSlash(false)
    local reg = api(C_ChatInfo, "RegisterAddonMessagePrefix")
    if reg then call(reg, R.PREFIX) end
    if R.InitUI then R.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then R.OnCombat(true); return end
  if event == "PLAYER_REGEN_ENABLED" then R.OnCombat(false); return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and InCombatLockdown()) and true or false
    R.RegisterSlash(true)
    R.UpdateListening()
    return
  end
  if event == "CHAT_MSG_ADDON" then R.OnAddonMessage(...); return end
  if event == "BANKFRAME_OPENED" then
    session.bankOpen = true
    after(0.3, function() if session.bankOpen then R.ScanBank(); R.MarkDirty() end end)
    return
  end
  if event == "BANKFRAME_CLOSED" then session.bankOpen = false; return end
  if event == "PLAYERBANKSLOTS_CHANGED" then
    if session.bankOpen then R.ScanBank() end
    R.MarkDirty()
    return
  end
  if event == "UNIT_RESISTANCES" then
    local unit = ...
    if isSecret(unit) or unit ~= "player" then return end
    R.MarkDirty()
    return
  end
  if event == "GROUP_ROSTER_UPDATE" then
    if not R.InGroup() then session.query = nil; session.answers = {}; session.replyAfterCombat = nil; R.UpdateListening() end
    R.Changed("group")
    return
  end
  if event == "GET_ITEM_INFO_RECEIVED" then
    if session.inv and (session.inv.loading or 0) > 0 then R.MarkDirty() end
    if session.bankOpen and session.bankRetry then R.ScanBank() end
    return
  end
  if event == "BAG_UPDATE_DELAYED" then
    if session.bankOpen then R.ScanBank() end
    R.MarkDirty()
    return
  end
  if event == "PLAYER_EQUIPMENT_CHANGED" then R.MarkDirty() end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(R.OnEvent, ...)
  if not ok and R.debug then say("error: " .. tostring(err)) end
end)
