-- Holdline: a tank-prep planner for WoW: Forever.
-- Guilds ask raid tanks for 440 defense: at 440 a level-63 boss can no longer land a critical strike on you (classic
-- formula). The character panel shows your defense, but not how far you are from that number, nor which items you
-- already own would close the gap, nor what each swap costs in stamina, hit or threat stats.
-- * Now: your defense (out of combat), the target (440 against a level-63 boss, or your own), what is missing, and an
--   estimated attack table against that boss (miss, dodge, parry, block, crit, crushing), labelled as an estimate.
-- * Plan: per slot, items in your bags and bank (cached at your last bank visit) that add defense, the defense each
--   adds and the other stats you lose, side by side; the cheapest set of swaps that reaches the target, and the most
--   you could reach. Deflection enchants (bracer and necklace, +5 since the Dec 9 hotfix) are suggested separately.
-- Read-only: equipped items, bags, the bank while it is open, UnitDefense and the avoidance chances out of combat.
-- Nothing is equipped, moved, clicked, posted or automated, no protected function is called and no combat data is read.
Holdline = {}
local H = Holdline
H.VERSION = "0.1.1"
H.MAX_BANK = 300         -- bank items kept in saved variables
H.MAX_LINK = 300         -- longest item link kept
H.MAX_IGNORE = 100       -- ignored items kept
H.MAX_DEF = 999          -- defense values above this are not believed
H.MAX_STAT = 9999        -- item stat values above this are not believed
H.DEBOUNCE = 0.4         -- changes are read this long after the last one
H.DEFAULT_LEVEL = 63     -- a raid boss ("??")
H.MIN_LEVEL, H.MAX_LEVEL = 60, 63
H.LEVEL_CAP = 60         -- Forever's level cap, whatever GetMaxPlayerLevel says

-- How much one point of each stat counts when a swap takes it away ("lost points"). Defense itself is the gain.
-- Hit, dodge, parry and block are percent on items of this era, so one percent weighs as much as ten stamina.
H.WEIGHTS = { sta = 1, str = 1, agi = 1, hit = 10, dodge = 10, parry = 10, block = 10, bv = 0.2, armor = 0.1 }
H.STAT_ORDER = { "sta", "str", "agi", "hit", "dodge", "parry", "block", "bv", "armor" }
H.STAT_NAMES = { def = "Defense", sta = "Sta", str = "Str", agi = "Agi", hit = "Hit", dodge = "Dodge", parry = "Parry",
  block = "Block", bv = "Block value", armor = "Armor" }
H.PCT_STATS = { hit = true, dodge = true, parry = true, block = true }

-- Item stat keys: newer names first, classic after. Defense is read as skill points (classic items: "+7 Defense").
H.STAT_KEYS = {
  def = { "ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", "ITEM_MOD_DEFENSE_SKILL_RATING", "ITEM_MOD_DEFENSE_SKILL_SHORT" },
  sta = { "ITEM_MOD_STAMINA_SHORT", "ITEM_MOD_STAMINA" },
  str = { "ITEM_MOD_STRENGTH_SHORT", "ITEM_MOD_STRENGTH" },
  agi = { "ITEM_MOD_AGILITY_SHORT", "ITEM_MOD_AGILITY" },
  hit = { "ITEM_MOD_HIT_RATING_SHORT", "ITEM_MOD_HIT_MELEE_RATING_SHORT", "ITEM_MOD_HIT_RATING" },
  dodge = { "ITEM_MOD_DODGE_RATING_SHORT", "ITEM_MOD_DODGE_RATING" },
  parry = { "ITEM_MOD_PARRY_RATING_SHORT", "ITEM_MOD_PARRY_RATING" },
  block = { "ITEM_MOD_BLOCK_RATING_SHORT", "ITEM_MOD_BLOCK_RATING" },
  bv = { "ITEM_MOD_BLOCK_VALUE_SHORT", "ITEM_MOD_BLOCK_VALUE" },
  armor = { "RESISTANCE0_NAME", "ITEM_MOD_ARMOR_SHORT" },
}

-- Tooltip lines, used for a stat only when the item stats have no key for it. Classic items carry defense, hit and
-- avoidance as "Equip:" lines. The prefix "Equip: " / "Enchanted: " is removed first. English client wording.
H.LINE_PATTERNS = {
  def = { "^Increased Defense %+(%d+)%.?$", "^%+(%d+) Defense%.?$", "^%+(%d+) Defense Skill%.?$", "^Defense %+(%d+)%.?$",
    "^Defense Skill %+(%d+)%.?$" },
  hit = { "^Improves your chance to hit by (%d+)%%%.?$" },
  dodge = { "^Increases your chance to dodge an attack by (%d+)%%%.?$" },
  parry = { "^Increases your chance to parry an attack by (%d+)%%%.?$" },
  block = { "^Increases your chance to block attacks with a shield by (%d+)%%%.?$" },
  bv = { "^Increases the block value of your shield by (%d+)%.?$", "^(%d+) Block$" },
}

-- Defense enchants (named in the Dec 9, 2026 hotfix notes: "now grant their stated +5 Defense (was incorrectly +2)").
H.ENCHANTS = {
  { slot = 9, name = "Enchant Bracer - Lesser Deflection", def = 5, where = "bracers" },
  { slot = 2, name = "Enchant Necklace - Deflection", def = 5, where = "necklace" },
}

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
H.isSecret, H.str, H.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
H.call = call
local function api(ns, name) return (type(ns) == "table" and ns[name]) or rawget(_G, name) end

local db, me
local session = { combat = false, dirty = true, pending = false, inv = nil, plan = nil, bankOpen = false, cache = {},
  enchCache = {}, setCache = {}, lastDef = nil, lastAv = nil }
H.session = session

local function wallNow() return (time and num(time())) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff7fb2ffHoldline:|r " .. msg) end end
H.say = say
function H.Paused() return me ~= nil and me.paused == true end
-- The combat flag is updated by the events first; InCombatLockdown covers a login in combat.
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and InCombatLockdown()) and true or false
end
H.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
H.plural = plural

-- Items ---------------------------------------------------------------------------------------------------------------
function H.IdFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("item:(%-?%d+)"))
end

function H.LinkFields(link)
  local s = str(link)
  if not s then return nil end
  local body = s:match("item:([%-%d:]+)")
  if not body then return nil end
  local f = {}
  for part in (body .. ":"):gmatch("([^:]*):") do f[#f + 1] = tonumber(part) or 0 end
  return f
end

-- Which item it is: the ID and the random suffix ("of Defense" lives there). The player's level and spec fields of the
-- link change with the player, so they are not part of the key; the enchant is read separately.
function H.ItemKey(link)
  local f = H.LinkFields(link)
  if not f or not f[1] or f[1] <= 0 then return nil end
  return f[1] .. ":" .. (f[7] or 0)
end

function H.EnchantOf(link)
  local f = H.LinkFields(link)
  return f and f[2] and f[2] > 0 and f[2] or nil
end

-- The same link without its enchant: the item's own stats.
function H.BaseLink(link)
  local s = str(link)
  if not s then return nil end
  return (s:gsub("(item:%-?%d+):%-?%d*", "%1:", 1))
end

function H.NameFromLink(link)
  local s = str(link)
  if not s then return nil end
  local n = s:match("|h%[(.-)%]|h")
  if n and n ~= "" then return n end
  return nil
end

local function isLoadingText(s)
  s = str(s)
  if not s then return false end
  local r = rawget(_G, "RETRIEVING_ITEM_INFO")
  if type(r) == "string" and not isSecret(r) and r ~= "" and s:find(r, 1, true) then return true end
  return s:lower():find("retrieving item information", 1, true) ~= nil
end
H.IsLoadingText = isLoadingText

function H.EquipLoc(link)
  local f = api(C_Item, "GetItemInfoInstant")
  local loc
  if f then loc = select(4, call(f, link)) end
  if not str(loc) then
    local g = api(C_Item, "GetItemInfo")
    if g then loc = select(9, call(g, link)) end
  end
  return str(loc)
end

-- false: the client has not loaded the item yet (unknown, never "no defense").
function H.IsCached(id)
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

function H.RequestItem(id)
  if not id then return end
  local f = api(C_Item, "RequestLoadItemDataByID")
  if f then call(f, id) else local g = api(C_Item, "GetItemInfo"); if g then call(g, id) end end
end

-- Item set ID (16th return of GetItemInfo): a worn set piece that comes off may take a set bonus with it.
function H.SetOf(link)
  local g = api(C_Item, "GetItemInfo")
  if not g then return nil end
  local v = num(select(16, call(g, link)))
  if v and v > 0 then return v end
  return nil
end

local function clampStat(v)
  v = num(v)
  if not v then return nil end
  if math.abs(v) > H.MAX_STAT then return nil end
  return v
end

-- Stats table -> { def = n, sta = n, ... } with only the keys the table has.
function H.StatsFromTable(stats)
  local out = {}
  if type(stats) ~= "table" then return out end
  for stat, keys in pairs(H.STAT_KEYS) do
    for _, k in ipairs(keys) do
      local v = clampStat(stats[k])
      if v then out[stat] = v; break end
    end
  end
  return out
end

local function cleanLine(t)
  t = str(t)
  if not t then return nil end
  t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):match("^%s*(.-)%s*$")
  local equip = str(rawget(_G, "ITEM_SPELL_TRIGGER_ONEQUIP")) or "Equip:"
  if t:sub(1, #equip) == equip then t = t:sub(#equip + 1):match("^%s*(.-)$") end
  local ench = t:match("^Enchanted: (.-)$")
  if ench then t = ench end
  return t
end
H.CleanLine = cleanLine

-- Tooltip lines -> stats found, loading. Lines such as "(2) Set: Increased Defense +3." are set bonuses, not the item's
-- own stats, and are not counted (the anchored patterns do not match them).
function H.StatsFromLines(lines)
  local out = {}
  for _, text in ipairs(lines or {}) do
    if isSecret(text) then return nil, true end
    if isLoadingText(text) then return nil, true end
    local t = cleanLine(text)
    if t then
      for stat, pats in pairs(H.LINE_PATTERNS) do
        for _, p in ipairs(pats) do
          local n = t:match(p)
          if n then
            n = tonumber(n)
            if n and n <= H.MAX_STAT then out[stat] = (out[stat] or 0) + n end
            break
          end
        end
      end
    end
  end
  return out, false
end

function H.TooltipLines(link)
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

-- The item's own stats, without its enchant: { def, sta, str, agi, hit, dodge, parry, block, bv, armor, costKnown }.
-- nil while the client is still loading the item (unknown, never zero).
function H.ItemData(link)
  local key = H.ItemKey(link)
  if not key then return nil end
  local hit = session.cache[key]
  if hit then return hit end
  local base = H.BaseLink(link)
  local id = H.IdFromLink(base)
  if not H.IsCached(id) then H.RequestItem(id); return nil end
  local statsFn = api(C_Item, "GetItemStats")
  local stats = statsFn and call(statsFn, base)
  local fromStats = H.StatsFromTable(stats)
  local lines = H.TooltipLines(base)
  local fromTip
  if lines then
    local loading
    fromTip, loading = H.StatsFromLines(lines)
    if loading then H.RequestItem(id); return nil end
  end
  if type(stats) ~= "table" and not lines then return nil end   -- neither source answered: unknown
  local d = { costKnown = type(stats) == "table", tipless = lines == nil }
  for stat in pairs(H.STAT_KEYS) do
    d[stat] = math.floor(fromStats[stat] or (fromTip and fromTip[stat]) or 0)
  end
  if not lines then session.noTooltip = true end
  session.cache[key] = d
  return d
end

-- Defense of the link's enchant: the tooltip with the enchant minus the tooltip without it (no table of enchant IDs).
-- 0 without an enchant; nil while loading. Without tooltip data on this client: 0 and guessed=true (the enchant is there,
-- what it gives cannot be read).
function H.EnchantDef(link)
  local ench = H.EnchantOf(link)
  if not ench then return 0 end
  local hit = session.enchCache[ench]
  if hit then return hit end
  if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then session.noTooltip = true; return 0, true end
  local full, base = H.TooltipLines(link), H.TooltipLines(H.BaseLink(link))
  if not full or not base then return nil end
  local a, l1 = H.StatsFromLines(full)
  local b, l2 = H.StatsFromLines(base)
  if l1 or l2 or not a or not b then return nil end
  local d = math.max(0, (a.def or 0) - (b.def or 0))
  session.enchCache[ench] = d
  return d
end

-- Can this class at this level wear the item? Unknown class, level or item type: allowed.
local LEATHER = { WARRIOR = 1, PALADIN = 1, HUNTER = 1, ROGUE = 1, SHAMAN = 1, DRUID = 1 }
H.ARMOR_OK = {   -- armor subclass -> class -> level the proficiency comes at
  [2] = LEATHER,
  [3] = { WARRIOR = 1, PALADIN = 1, HUNTER = 40, SHAMAN = 40 },
  [4] = { WARRIOR = 40, PALADIN = 40 },
  [6] = { WARRIOR = 1, PALADIN = 1, SHAMAN = 1 },
  [7] = { PALADIN = 1 }, [8] = { DRUID = 1 }, [9] = { SHAMAN = 1 },
}
local function set(...) local t = {}; for _, k in ipairs({ ... }) do t[k] = 1 end; return t end
H.WEAPON_OK = {  -- weapon subclass -> classes that can learn it (classic)
  [0] = set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"), [1] = set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"),
  [2] = set("WARRIOR", "HUNTER", "ROGUE"), [3] = set("WARRIOR", "HUNTER", "ROGUE"),
  [4] = set("WARRIOR", "PALADIN", "ROGUE", "PRIEST", "SHAMAN", "DRUID"), [5] = set("WARRIOR", "PALADIN", "SHAMAN", "DRUID"),
  [6] = set("WARRIOR", "PALADIN", "HUNTER"),
  [7] = set("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "MAGE", "WARLOCK"), [8] = set("WARRIOR", "PALADIN", "HUNTER"),
  [10] = set("WARRIOR", "HUNTER", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"),
  [13] = set("WARRIOR", "HUNTER", "ROGUE", "SHAMAN", "DRUID"),
  [15] = set("WARRIOR", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"),
  [16] = set("WARRIOR", "HUNTER", "ROGUE"), [18] = set("WARRIOR", "HUNTER", "ROGUE"), [19] = set("PRIEST", "MAGE", "WARLOCK"),
}
function H.PlayerClass() return str(select(2, call(rawget(_G, "UnitClass"), "player"))) end
function H.PlayerLevel()
  local l = num(call(rawget(_G, "UnitLevel"), "player"))
  if l and l >= 1 then return math.min(math.floor(l), H.LEVEL_CAP) end
  return nil
end

function H.CanWear(link)
  local class = H.PlayerClass()
  local level = H.PlayerLevel()
  local instant = api(C_Item, "GetItemInfoInstant")
  local classID, subID
  if instant then classID, subID = select(6, call(instant, link)) end
  classID, subID = num(classID), num(subID)
  if class and classID and subID then
    local need
    if classID == 4 then
      local t = H.ARMOR_OK[subID]
      if t then need = t[class] or false end
    elseif classID == 2 then
      local t = H.WEAPON_OK[subID]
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
H.SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulders", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
  [9] = "Wrists", [10] = "Hands", [11] = "Ring 1", [12] = "Ring 2", [13] = "Trinket 1", [14] = "Trinket 2", [15] = "Back",
  [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }
H.EQUIP_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }   -- no shirt, no tabard

-- Equip locations an item can have to be planned at all.
H.WEARABLE = {
  INVTYPE_HEAD = true, INVTYPE_NECK = true, INVTYPE_SHOULDER = true, INVTYPE_CLOAK = true, INVTYPE_CHEST = true,
  INVTYPE_ROBE = true, INVTYPE_WRIST = true, INVTYPE_HAND = true, INVTYPE_WAIST = true, INVTYPE_LEGS = true,
  INVTYPE_FEET = true, INVTYPE_FINGER = true, INVTYPE_TRINKET = true, INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true,
  INVTYPE_2HWEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true,
  INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true, INVTYPE_RELIC = true,
}
local FIXED = { [1] = { INVTYPE_HEAD = true }, [2] = { INVTYPE_NECK = true }, [3] = { INVTYPE_SHOULDER = true },
  [5] = { INVTYPE_CHEST = true, INVTYPE_ROBE = true }, [6] = { INVTYPE_WAIST = true }, [7] = { INVTYPE_LEGS = true },
  [8] = { INVTYPE_FEET = true }, [9] = { INVTYPE_WRIST = true }, [10] = { INVTYPE_HAND = true },
  [11] = { INVTYPE_FINGER = true }, [12] = { INVTYPE_FINGER = true }, [13] = { INVTYPE_TRINKET = true },
  [14] = { INVTYPE_TRINKET = true }, [15] = { INVTYPE_CLOAK = true } }
local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local RELIC = { INVTYPE_RELIC = true }
local RANGED = { INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true }

-- Which equip locations may go into a slot, given what you wear now. A tank keeps the shape of the weapon set: a
-- two-hander is only swapped for a two-hander, a one-hander for a one-hander, a shield for a shield; dual wield only
-- when you already wear a weapon in the off hand. The ranged slot keeps its kind (relic or ranged weapon).
function H.SlotLocs(slot, equipped)
  if FIXED[slot] then return FIXED[slot] end
  local mh, oh = equipped[16], equipped[17]
  if slot == 16 then
    if mh and mh.loc == "INVTYPE_2HWEAPON" then return { INVTYPE_2HWEAPON = true } end
    return ONE_HAND
  elseif slot == 17 then
    if mh and mh.loc == "INVTYPE_2HWEAPON" then return {} end
    if oh and (oh.loc == "INVTYPE_WEAPON" or oh.loc == "INVTYPE_WEAPONOFFHAND") then
      return { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true }
    end
    if oh and oh.loc == "INVTYPE_HOLDABLE" then return { INVTYPE_HOLDABLE = true, INVTYPE_SHIELD = true } end
    return { INVTYPE_SHIELD = true }
  elseif slot == 18 then
    local r = equipped[18]
    if r and RELIC[r.loc] then return RELIC end
    if r and RANGED[r.loc] then return RANGED end
    local class = H.PlayerClass()
    if class == "PALADIN" or class == "DRUID" or class == "SHAMAN" then return RELIC end
    return RANGED
  end
  return {}
end

-- Containers ------------------------------------------------------------------------------------------------------------
local function numSlots(bag)
  local f = api(C_Container, "GetContainerNumSlots")
  return num(f and call(f, bag)) or 0
end

-- One container slot: ok, link, id, count. ok=false when the slot holds an item whose link cannot be read yet.
local function slotItem(bag, slot)
  local C = C_Container
  if C and C.GetContainerItemInfo then
    local info = call(C.GetContainerItemInfo, bag, slot)
    if type(info) == "table" then
      local link, id = str(info.hyperlink), num(info.itemID)
      if not link and C.GetContainerItemLink then link = str(call(C.GetContainerItemLink, bag, slot)) end
      if not link then return id == nil, nil end
      return true, link, id or H.IdFromLink(link), num(info.stackCount) or 1
    end
    if info ~= nil then return false end
    local link = C.GetContainerItemLink and str(call(C.GetContainerItemLink, bag, slot))
    if link then return true, link, H.IdFromLink(link), 1 end
    return true, nil
  end
  local info = rawget(_G, "GetContainerItemInfo")
  if info then
    local icon, count, _, _, _, _, link, _, _, id = call(info, bag, slot)
    if isSecret(link) or isSecret(id) then return false end
    link, id = str(link), num(id)
    if link then return true, link, id or H.IdFromLink(link), num(count) or 1 end
    if icon ~= nil or id ~= nil then return false end
    return true, nil
  end
  local g = rawget(_G, "GetContainerItemLink")
  if g then
    local link = str(call(g, bag, slot))
    if link then return true, link, H.IdFromLink(link), 1 end
    return true, nil
  end
  return true, nil
end

-- Your own bags: backpack and the four bag slots. Bag 5 on 12.x is the reagent bag: gear cannot go there, and it is
-- never treated as a bank bag.
function H.BagIDs()
  local last = num(rawget(_G, "NUM_TOTAL_EQUIPPED_BAG_SLOTS")) or num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local out = {}
  for b = 0, math.max(0, math.min(last, 6)) do out[#out + 1] = b end
  return out
end

-- Bank: the classic bank (-1) and bank bags, and on 12.x the purchased character bank tabs. Duplicates are skipped.
function H.BankIDs()
  local out, seen = {}, {}
  for _, b in ipairs(H.BagIDs()) do seen[b] = true end
  local function add(b) if b and not seen[b] then seen[b] = true; out[#out + 1] = b end end
  local BI = Enum and Enum.BagIndex
  add(num(type(BI) == "table" and BI.Bank) or -1)
  local B = C_Bank
  if B and B.FetchPurchasedBankTabIDs then
    local kind = (Enum and Enum.BankType and Enum.BankType.Character) or 0
    local ids = call(B.FetchPurchasedBankTabIDs, kind)
    if type(ids) == "table" then for i = 1, math.min(#ids, 12) do add(num(ids[i])) end end
  end
  -- Bank bags by their enum names when the client has them (12.x: bag 5 is the reagent bag, so the seven bank bags
  -- are 6-12, not 5-11). Without names: the bag slot after your last own bag.
  local named = false
  if type(BI) == "table" then
    for i = 1, 8 do
      local a, c = num(BI["BankBag_" .. i]), num(BI["CharacterBankTab_" .. i])
      if a then add(a); named = true end
      if c then add(c); named = true end
    end
  end
  if not named then
    local first = (num(rawget(_G, "NUM_TOTAL_EQUIPPED_BAG_SLOTS")) or num(rawget(_G, "NUM_BAG_SLOTS")) or 4) + 1
    local n = num(rawget(_G, "NUM_BANKBAGSLOTS")) or 7
    for b = first, first + math.min(n, 8) - 1 do add(b) end
  end
  return out
end

function H.ReadContainers(ids, where)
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

function H.ReadEquipped()
  local out, ok = {}, true
  for _, slot in ipairs(H.EQUIP_SLOTS) do
    local raw = call(GetInventoryItemLink, "player", slot)
    if isSecret(raw) then ok = false end
    local link = str(raw)
    if link then
      out[slot] = { link = link, id = H.IdFromLink(link), where = "equipped", slot = slot }
    elseif GetInventoryItemID and num(call(GetInventoryItemID, "player", slot)) then
      ok = false
    end
  end
  return out, ok
end

-- Bank cache: read while the bank is open. A read with an unreadable item keeps the old cache; a bank that reports no
-- slots at all is not loaded yet. A partial read never deletes what was stored.
function H.ScanBank()
  if not me or not session.bankOpen then return false end
  local items, ok, empty = H.ReadContainers(H.BankIDs(), "bank")
  if not ok or empty then session.bankRetry = true; return false end
  local keep = {}
  for _, it in ipairs(items) do
    local loc = H.EquipLoc(it.link)
    if not loc and not H.IsCached(it.id) then
      H.RequestItem(it.id)
      session.bankRetry = true
      return false
    end
    if loc and H.WEARABLE[loc] and #keep < H.MAX_BANK then
      keep[#keep + 1] = { link = it.link:sub(1, H.MAX_LINK), count = math.max(1, math.floor(it.count or 1)) }
    end
  end
  session.bankRetry = nil
  me.bank = { at = wallNow(), items = keep }
  session.dirty = true
  return true
end

-- Inventory ---------------------------------------------------------------------------------------------------------------
-- inst = { uid, key, link, id, name, loc, where ("equipped"/"bags"/"bank"), slot, data (or nil), ench (or nil), def }
local function makeInst(it, uid)
  local id = it.id or H.IdFromLink(it.link)
  local loc = H.EquipLoc(it.link)
  if not loc then
    if not H.IsCached(id) then H.RequestItem(id); return nil, true end
    return nil
  end
  if not H.WEARABLE[loc] then return nil end
  if id and me and me.ignore and me.ignore[id] and it.where ~= "equipped" then return nil end
  if it.where ~= "equipped" and not H.CanWear(it.link) then return nil end
  local data = H.ItemData(it.link)
  local ench, guessed = H.EnchantDef(it.link)
  local inst = { enchGuess = guessed, uid = uid, key = H.ItemKey(it.link), link = it.link, id = id,
    name = H.NameFromLink(it.link) or ("item " .. tostring(id)), loc = loc, where = it.where, slot = it.slot, data = data,
    ench = ench, enchant = H.EnchantOf(it.link) }
  if it.where == "equipped" then inst.setID = H.SetOf(it.link) end
  if data and ench then inst.def = data.def + ench end
  return inst, (data == nil or ench == nil)
end

function H.Collect()
  local inv = { equipped = {}, list = {}, loading = 0, bagsOk = true, equipOk = true, bankAt = me and me.bank and me.bank.at }
  local seenLoading = {}
  local function add(inst, loading, slot)
    if loading then
      local k = inst and inst.key or "?"
      if not seenLoading[k] or k == "?" then inv.loading = inv.loading + 1; seenLoading[k] = true end
    end
    if not inst then return end
    if slot then inv.equipped[slot] = inst end
    inv.list[#inv.list + 1] = inst
  end
  local eq, eqOk = H.ReadEquipped()
  inv.equipOk = eqOk
  for _, slot in ipairs(H.EQUIP_SLOTS) do
    local it = eq[slot]
    if it then local inst, loading = makeInst(it, string.format("e%02d", slot)); add(inst, loading, slot) end
  end
  local bags, bagsOk = H.ReadContainers(H.BagIDs(), "bags")
  inv.bagsOk = bagsOk
  for _, it in ipairs(bags) do
    local inst, loading = makeInst(it, string.format("b%02d:%03d", it.bag, it.slot))
    add(inst, loading)
  end
  if me and me.bank and type(me.bank.items) == "table" then
    for i, it in ipairs(me.bank.items) do
      for c = 1, math.min(it.count or 1, 2) do   -- two copies at most matter (two rings, two trinkets)
        local inst, loading = makeInst({ link = it.link, where = "bank" }, string.format("k%03d:%d", i, c))
        add(inst, loading and c == 1)
      end
    end
  end
  return inv
end

-- Character numbers ----------------------------------------------------------------------------------------------------------
-- Defense: UnitDefense("player") returns base (skill plus talents such as Anticipation) and the part from your gear.
-- The 12.x list also names UnitDefenseSkill; it is read the same way. nil when hidden, missing or out of range.
function H.ReadDefense()
  for _, name in ipairs({ "UnitDefense", "UnitDefenseSkill" }) do
    local f = rawget(_G, name)
    if type(f) == "function" then
      local ok, a, b = pcall(f, "player")
      if ok then
        if isSecret(a) or isSecret(b) then return nil end
        local na, nb = num(a), num(b)
        if na and (b == nil or nb) then
          local total = na + (nb or 0)
          if na >= 0 and total >= 1 and total <= H.MAX_DEF then
            return { base = nb and math.floor(na) or nil, gear = nb and math.floor(nb) or nil, total = math.floor(total), api = name }
          end
        end
        if a ~= nil then return nil end   -- an answer that does not make sense is unknown; do not mix two sources
      end
    end
  end
  return nil
end

local function chance(fname)
  local f = rawget(_G, fname)
  if type(f) ~= "function" then return nil end
  local v = num(call(f))
  if v and v >= 0 and v <= 100 then return v end
  return nil
end

-- Dodge, parry and block as the character panel shows them (against an enemy of your own level). nil when unknown.
function H.ReadAvoidance()
  local d, p, b = chance("GetDodgeChance"), chance("GetParryChance"), chance("GetBlockChance")
  if not d or not p or not b then return nil end
  return { dodge = d, parry = p, block = b }
end

-- Read out of combat only; in combat the last reading stays (and the window says it is from before the fight).
function H.ReadCharacter()
  if inCombat() then return session.lastDef, session.lastAv, true end
  session.lastDef = H.ReadDefense()
  session.lastAv = H.ReadAvoidance()
  return session.lastDef, session.lastAv, false
end

-- Targets -------------------------------------------------------------------------------------------------------------------
-- Classic formula: an enemy of level L attacks with skill 5*L; its crit chance on you is 5% + 0.04% per point of its
-- skill above your defense. No crit from a level-63 boss: 315 + 125 = 440.
function H.CapFor(level)
  level = num(level) or H.DEFAULT_LEVEL
  return 5 * math.floor(level) + 125
end
function H.EnemyLevel() return (me and me.level) or H.DEFAULT_LEVEL end
function H.Target()
  if me and me.target then return me.target, true end
  return H.CapFor(H.EnemyLevel()), false
end

-- Attack table (estimate) -------------------------------------------------------------------------------------------------
-- One roll, in this order: miss, dodge, parry, block, crit, crushing, normal hit. Each entry gets what is left of 100%.
-- def: your defense; av: panel chances; level: enemy level; plevel: your level; extraBlock: e.g. Shield Block's +75%.
local function r1(v) return math.floor(v * 10 + 0.5) / 10 end
function H.AttackTable(def, av, level, plevel, extraBlock, hasShield)
  def, level, plevel = num(def), num(level) or H.DEFAULT_LEVEL, num(plevel) or H.LEVEL_CAP
  if not def or type(av) ~= "table" then return nil end
  local skill = 5 * level
  local maxDef = 5 * plevel
  -- the panel's chances are against an enemy of your level: a higher enemy's extra skill lowers each by 0.04% a point
  local gap = math.max(0, skill - maxDef) * 4 / 100
  -- whole hundredths of a percent first, so 440 against 315 gives exactly 0 crit
  local raw = {
    miss = math.max(0, 500 + (def - skill) * 4) / 100,
    dodge = math.max(0, (num(av.dodge) or 0) - gap),
    parry = math.max(0, (num(av.parry) or 0) - gap),
    block = hasShield and math.max(0, (num(av.block) or 0) - gap + (num(extraBlock) or 0)) or 0,
    crit = math.max(0, 500 + (skill - def) * 4) / 100,
    crush = math.max(0, (skill - maxDef) * 2 - 15),
  }
  local order = { "miss", "dodge", "parry", "block", "crit", "crush" }
  local left = 100
  local rows = {}
  for _, k in ipairs(order) do
    local share = math.max(0, math.min(raw[k], left))
    left = left - share
    rows[#rows + 1] = { key = k, raw = r1(raw[k]), share = r1(share) }
  end
  rows[#rows + 1] = { key = "hit", raw = r1(math.max(0, left)), share = r1(math.max(0, left)) }
  local t = { rows = rows, raw = raw, avoid = r1(raw.miss + raw.dodge + raw.parry + raw.block) }
  for _, row in ipairs(rows) do t[row.key] = row.share end
  t.critFree = raw.crit <= 0
  t.crushPossible = raw.crush > 0
  t.uncrushable = raw.crush > 0 and t.crush <= 0
  return t
end

-- Planning ------------------------------------------------------------------------------------------------------------------
local function defOf(inst) return inst and inst.def or 0 end

-- Other stats you lose (positive) or gain (negative) when cand replaces worn. cost nil when either side is unknown.
function H.Loss(worn, cand)
  local loss, cost = {}, 0
  local wd, cd = worn and worn.data, cand and cand.data
  if (worn and not (wd and wd.costKnown)) or not (cd and cd.costKnown) then return loss, nil end
  for _, k in ipairs(H.STAT_ORDER) do
    local d = (wd and wd[k] or 0) - (cd[k] or 0)
    if d ~= 0 then loss[k] = d; cost = cost + d * H.WEIGHTS[k] end
  end
  return loss, cost
end

-- Every swap that adds defense: { slot, item, from, gain, loss, cost, bank }. Unknown items are skipped and counted.
function H.Options(inv)
  local opts, blocked = {}, 0
  for _, slot in ipairs(H.EQUIP_SLOTS) do
    local worn = inv.equipped[slot]
    if worn and worn.def == nil then
      blocked = blocked + 1   -- what you wear there is not known yet: no gain can be computed
    else
      local locs = H.SlotLocs(slot, inv.equipped)
      for _, it in ipairs(inv.list) do
        if it.where ~= "equipped" and it.def and locs[it.loc] then
          local gain = it.def - defOf(worn)
          if gain > 0 then
            local loss, cost = H.Loss(worn, it)
            opts[#opts + 1] = { slot = slot, item = it, from = worn, gain = gain, loss = loss, cost = cost,
              bank = it.where == "bank", setLoss = worn and worn.setID ~= nil or false }
          end
        end
      end
    end
  end
  return opts, blocked
end

local function pickFrom(sorted, need)
  local usedSlot, usedItem, picked, acc = {}, {}, {}, 0
  for _, o in ipairs(sorted) do
    if need and acc >= need then break end
    if not usedSlot[o.slot] and not usedItem[o.item] then
      usedSlot[o.slot], usedItem[o.item] = true, true
      picked[#picked + 1] = o
      acc = acc + o.gain
    end
  end
  return picked, acc
end

local function byGain(a, b)
  if a.gain ~= b.gain then return a.gain > b.gain end
  local ca, cb = a.cost or math.huge, b.cost or math.huge
  if ca ~= cb then return ca < cb end
  if a.bank ~= b.bank then return not a.bank end
  if a.slot ~= b.slot then return a.slot < b.slot end
  return a.item.uid < b.item.uid
end
local function byPrice(a, b)
  -- known costs first, lowest lost points per point of defense; unknown costs after, biggest gain first
  local ka, kb = a.cost ~= nil, b.cost ~= nil
  if ka ~= kb then return ka end
  if ka then
    local ra, rb = a.cost / a.gain, b.cost / b.gain
    if ra ~= rb then return ra < rb end
  end
  return byGain(a, b)
end

-- The cheapest set of swaps that adds at least need: an exact search (knapsack over slot groups), not a greedy pick,
-- so one moderately priced swap beats a free small one plus a costly big one. Rings, trinkets and the two hands are
-- each planned as a pair, so one item is never used twice. Lost points below zero count as zero (a swap is not added
-- just for its other stats), an unknown cost counts as very high, and each swap adds a tiny amount, so the fewest
-- swaps win a tie. nil when need cannot be reached.
local PAIR = { [11] = 12, [13] = 14, [16] = 17 }
local PAIRED = { [12] = true, [14] = true, [17] = true }
H.PER_SLOT = 12
local function price(o) return (o.cost == nil and 100000 or math.max(o.cost, 0)) + 0.001 end
function H.Cheapest(options, need)
  need = math.floor(need)
  if need <= 0 then return {} end
  local bySlot = {}
  for _, o in ipairs(options) do
    local l = bySlot[o.slot] or {}
    bySlot[o.slot] = l
    l[#l + 1] = o
  end
  -- per slot: the cheapest and the biggest few are enough
  local function keep(list)
    if not list then return {} end
    local out, seen = {}, {}
    local a, b = {}, {}
    for i, o in ipairs(list) do a[i], b[i] = o, o end
    table.sort(a, byPrice); table.sort(b, byGain)
    for _, src in ipairs({ a, b }) do
      for i = 1, math.min(#src, H.PER_SLOT) do
        if not seen[src[i]] then seen[src[i]] = true; out[#out + 1] = src[i] end
      end
    end
    return out
  end
  local groups = {}
  for _, slot in ipairs(H.EQUIP_SLOTS) do
    if not PAIRED[slot] then
      local choices = {}
      local A = keep(bySlot[slot])
      for _, o in ipairs(A) do choices[#choices + 1] = { gain = o.gain, w = price(o), picks = { o } } end
      local other = PAIR[slot]
      if other then
        local B = keep(bySlot[other])
        for _, o in ipairs(B) do choices[#choices + 1] = { gain = o.gain, w = price(o), picks = { o } } end
        for _, x in ipairs(A) do
          for _, y in ipairs(B) do
            if x.item ~= y.item then
              choices[#choices + 1] = { gain = x.gain + y.gain, w = price(x) + price(y), picks = { x, y } }
            end
          end
        end
      end
      if #choices > 0 then groups[#groups + 1] = choices end
    end
  end
  local dp = { [0] = { w = 0 } }
  for _, choices in ipairs(groups) do
    local nx = {}
    for g = 0, need do nx[g] = dp[g] end
    for g = 0, need do
      local s = dp[g]
      if s then
        for _, c in ipairs(choices) do
          local ng = math.min(need, g + c.gain)
          local nw = s.w + c.w
          if not nx[ng] or nw < nx[ng].w - 1e-9 then nx[ng] = { w = nw, prev = s, c = c } end
        end
      end
    end
    dp = nx
  end
  local s = dp[need]
  if not s then return nil end
  local out = {}
  while s and s.c do
    for _, o in ipairs(s.c.picks) do out[#out + 1] = o end
    s = s.prev
  end
  return out
end

-- The full plan. opts.current overrides the reading (tests, sample).
-- plan = { current, estimated, base, gearApi, gear, target, custom, level, need, possible, best = {...}, steps = {...},
--          reach, short, enchants = {...}, withEnchants, loading, incomplete, blocked, bankAt }
function H.Plan(inv, target, opts)
  if not inv then return nil end
  opts = opts or {}
  local plan = { loading = inv.loading, incomplete = not (inv.bagsOk and inv.equipOk), bankAt = inv.bankAt, steps = {}, best = {},
    enchants = {} }
  local gear, gearKnown = 0, true
  for _, inst in pairs(inv.equipped) do
    if inst.def then gear = gear + inst.def else gearKnown = false end
  end
  plan.gear, plan.gearKnown = gear, gearKnown
  local reading = opts.reading
  if reading == nil and not opts.noRead then reading = H.ReadDefense() end
  local lvlNow = H.PlayerLevel()
  if reading and reading.base == nil and gearKnown and gear > 0 and lvlNow and reading.total == 5 * lvlNow then
    -- one number equal to the bare skill for your level while your gear shows defense: the game gave the base
    -- only, so add the gear and label it an estimate rather than show a total that is too low
    plan.current, plan.estimated, plan.baseOnly, plan.api = reading.total + gear, true, true, reading.api
  elseif reading then
    plan.current, plan.base, plan.gearApi, plan.api = reading.total, reading.base, reading.gear, reading.api
  else
    -- estimate: the highest base skill for your level plus the defense your gear shows; talents are not in it
    local lvl = H.PlayerLevel() or H.LEVEL_CAP
    plan.current, plan.estimated = 5 * lvl + gear, true
  end
  plan.level = opts.level or H.EnemyLevel()
  plan.target = num(target) or H.CapFor(plan.level)
  plan.need = math.max(0, plan.target - plan.current)
  local options, blocked = H.Options(inv)
  plan.blocked = blocked
  plan.options = options
  -- most you can reach: the biggest gain per slot
  table.sort(options, byGain)
  local best, sum = pickFrom(options, nil)
  plan.best, plan.possible = best, plan.current + sum
  -- cheapest way to the target: the fewest lost points (exact search); out of reach: the most you can reach
  if plan.need > 0 then
    local picked, acc = H.Cheapest(options, plan.need), 0
    if picked then
      for _, o in ipairs(picked) do acc = acc + o.gain end
    else
      picked, acc = best, sum
    end
    table.sort(picked, byGain)
    plan.steps, plan.reach, plan.stepsGain = picked, acc >= plan.need, acc
  else
    plan.reach, plan.stepsGain = true, 0
  end
  -- enchant suggestions: on what you wear now in that slot
  local enchSum, bestEnch = 0, 0
  local bestSlot = {}
  for _, o in ipairs(best) do bestSlot[o.slot] = o.item end
  for _, e in ipairs(H.ENCHANTS) do
    local worn = inv.equipped[e.slot]
    local have = worn and worn.ench
    if worn and (have == nil or worn.enchGuess) then
      plan.enchants[#plan.enchants + 1] = { e = e, unknown = true }
    elseif not worn or have < e.def then
      local gain = e.def - (have or 0)
      plan.enchants[#plan.enchants + 1] = { e = e, gain = gain, worn = worn, replaces = worn and worn.enchant ~= nil and have == 0 }
      enchSum = enchSum + gain
    end
    -- "the most with enchants" counts the enchant on the item the best plan leaves in that slot: a bag item that
    -- already has it adds nothing more, and an empty slot with nothing to put there adds nothing
    local holder = bestSlot[e.slot] or worn
    local h = holder and holder.ench
    if holder and h ~= nil and not holder.enchGuess and h < e.def then bestEnch = bestEnch + (e.def - h) end
  end
  plan.enchantGain = enchSum
  plan.withEnchants = plan.possible + bestEnch
  if plan.need > 0 and not plan.reach then plan.short = plan.target - plan.possible end
  return plan
end

-- Compute (lazy) ---------------------------------------------------------------------------------------------------------
function H.Compute(force)
  if not me then return nil end
  if inCombat() and session.inv and not force then return session.inv end
  if not session.dirty and session.inv and not force then return session.inv end
  session.inv = H.Collect()
  session.plan = nil
  session.dirty = false
  return session.inv
end

function H.GetPlan()
  if inCombat() then return session.plan end
  local inv = H.Compute()
  if not inv then return nil end
  if session.plan then return session.plan end
  local reading, av = H.ReadCharacter()
  session.plan = H.Plan(inv, me.target, { reading = reading or false, noRead = true })
  session.plan.av = av
  return session.plan
end

function H.MarkDirty()
  session.dirty = true
  session.plan = nil
  if H.IsShown and H.IsShown() then H.Schedule() end
end

-- A change to the character's numbers only (no item moved): the plan is read again, the item scan stays.
function H.MarkStats()
  session.plan = nil
  if H.IsShown and H.IsShown() then H.Schedule() end
end

function H.Schedule()
  if session.pending then return end
  session.pending = true
  after(H.DEBOUNCE, function()
    session.pending = false
    if inCombat() then return end
    if H.IsShown and H.IsShown() then H.Compute(); H.Changed("data") end
  end)
end

-- Text ----------------------------------------------------------------------------------------------------------------------
function H.WhereText(inst)
  if not inst then return "" end
  if inst.where == "bank" then return " (bank)" end
  if inst.where == "bags" then return " (bags)" end
  return ""
end

local function fmtNum(v)
  if v == math.floor(v) then return tostring(math.floor(v)) end
  return string.format("%.1f", v)
end

-- "Sta -12, Hit -1%, Str +3": what the swap changes besides defense. Lost stats are negative.
function H.LossText(o)
  if o.cost == nil then return "other stats unknown" end
  local parts = {}
  for _, k in ipairs(H.STAT_ORDER) do
    local d = o.loss[k]
    if d and d ~= 0 then
      local v = -d
      parts[#parts + 1] = string.format("%s %s%s%s", H.STAT_NAMES[k], v > 0 and "+" or "-", fmtNum(math.abs(v)), H.PCT_STATS[k] and "%" or "")
    end
  end
  if #parts == 0 then return "no other stat changes" end
  return table.concat(parts, ", ")
end

function H.CostText(o)
  if o.cost == nil then return "" end
  local c = o.cost
  if c <= 0 then return "no points lost" end
  local r = math.floor(c + 0.5)
  if r < 1 then return "under 1 point lost" end
  return plural(r, "point") .. " lost"
end

function H.StepLine(o)
  local line = string.format("+%d Def  %s: %s%s", o.gain, H.SLOT_NAMES[o.slot] or "Slot", o.item.name, H.WhereText(o.item))
  if o.from then line = line .. " instead of " .. o.from.name end
  line = line .. "  |  " .. H.LossText(o)
  local c = H.CostText(o)
  if c ~= "" then line = line .. " (" .. c .. ")" end
  local notes = {}
  if o.from and o.from.enchant then notes[#notes + 1] = "its enchant comes off with it" end
  if o.setLoss then notes[#notes + 1] = "a set piece: a set bonus may be lost" end
  if #notes > 0 then line = line .. "; " .. table.concat(notes, "; ") end
  return line
end

function H.EnchantLine(en)
  local e = en.e
  if en.unknown then return string.format("%s: the enchant on your %s is not readable yet.", e.name, e.where) end
  local line = string.format("+%d Def  %s", en.gain, e.name)
  if not en.worn then line = line .. " (once you wear " .. e.where .. ")"
  elseif en.replaces then line = line .. " (replaces the enchant on your " .. e.where .. ")" end
  return line
end

function H.HeadLine(plan)
  local head
  if plan.estimated then
    head = string.format("Defense about %d (estimate: your defense was not readable)", plan.current)
  else
    head = string.format("Defense %d", plan.current)
  end
  head = head .. string.format(", target %d", plan.target)
  if plan.need <= 0 then return head .. ": reached." end
  return head .. string.format(": %d to go.", plan.need)
end

function H.TargetLine(plan)
  if plan.need <= 0 then return nil end
  if plan.reach then
    local n = #plan.steps
    return string.format("%s from your bags and bank %s you there (+%d).", plural(n, "swap"), n == 1 and "gets" or "get", plan.stepsGain)
  end
  local line = string.format("What you own reaches %d at most (%d short).", plan.possible, plan.target - plan.possible)
  if plan.withEnchants > plan.possible then
    if plan.withEnchants >= plan.target then line = line .. string.format(" With the Deflection enchants: %d, enough.", plan.withEnchants)
    else line = line .. string.format(" With the Deflection enchants: %d.", plan.withEnchants) end
  end
  return line
end

function H.Notes(plan)
  local out = {}
  if plan.loading and plan.loading > 0 then out[#out + 1] = plural(plan.loading, "item") .. " still loading: the plan may still change." end
  if plan.incomplete then out[#out + 1] = "Some items could not be read yet; open the window again in a moment." end
  if plan.blocked and plan.blocked > 0 then out[#out + 1] = plural(plan.blocked, "worn slot") .. " not readable yet: no swaps planned there." end
  if plan.estimated then
    out[#out + 1] = "Estimate: the highest base skill for your level plus your gear; talents such as Anticipation are not in it, so the real number may be higher."
  end
  if plan.base and plan.base < 5 * (H.PlayerLevel() or H.LEVEL_CAP) then
    out[#out + 1] = string.format("Your base defense is %d, below the %d your level allows: it rises as enemies hit you.",
      plan.base, 5 * (H.PlayerLevel() or H.LEVEL_CAP))
  end
  if plan.gearApi and plan.gearKnown and plan.gearApi ~= plan.gear then
    out[#out + 1] = string.format("The game counts %d defense from your gear; Holdline reads %d from the items themselves (set bonuses are not in the item lines).",
      plan.gearApi, plan.gear)
  end
  if session.noTooltip then out[#out + 1] = "Item tooltip data was not available for some items: defense from their Equip lines may be missed." end
  if not plan.bankAt then out[#out + 1] = "Bank not seen yet on this character: visit a banker once to include it."
  elseif not session.bankOpen then
    local age = plan.bankAt > 0 and (wallNow() - plan.bankAt) or nil
    if not age or age < 0 then out[#out + 1] = "Bank items as of an earlier visit (time unknown)."
    elseif age >= 86400 then out[#out + 1] = "Bank items as of your visit " .. plural(math.floor(age / 86400), "day") .. " ago."
    elseif age >= 3600 then out[#out + 1] = "Bank items as of your visit " .. plural(math.floor(age / 3600), "hour") .. " ago." end
  end
  return out
end

function H.PlanToChat(plan)
  if not plan then say("nothing to show yet."); return end
  say(H.HeadLine(plan))
  local t = H.TargetLine(plan)
  if t then say(t) end
  local list = (plan.need > 0 and plan.reach) and plan.steps or plan.best
  for i, o in ipairs(list) do
    if i > 8 then say("  and " .. (#list - 8) .. " more in the window (/holdline)."); break end
    say("  " .. H.StepLine(o))
  end
  for _, en in ipairs(plan.enchants) do say("  " .. H.EnchantLine(en)) end
  for _, n in ipairs(H.Notes(plan)) do say(n) end
end

local LABELS = { miss = "Miss", dodge = "Dodge", parry = "Parry", block = "Block", crit = "Crit", crush = "Crushing", hit = "Hit" }
H.TABLE_LABELS = LABELS
function H.TableLine(t)
  local parts = {}
  for _, row in ipairs(t.rows) do parts[#parts + 1] = string.format("%s %.1f%%", LABELS[row.key], row.share) end
  return table.concat(parts, ", ")
end

-- The shield you wear, if any (block counts only with one).
function H.HasShield(inv)
  local oh = inv and inv.equipped[17]
  if oh then return oh.loc == "INVTYPE_SHIELD" end
  local loc = H.EquipLoc(str(call(GetInventoryItemLink, "player", 17)))
  return loc == "INVTYPE_SHIELD"
end

function H.TableToChat()
  local reading, av, stale = H.ReadCharacter()
  local plan = H.GetPlan()
  local def = reading and reading.total or (plan and plan.current)
  if not av or not def then say("your avoidance numbers are not readable right now; try again out of combat."); return end
  local lvl = H.EnemyLevel()
  local t = H.AttackTable(def, av, lvl, H.PlayerLevel(), 0, H.HasShield(session.inv))
  say(string.format("Estimated attack table against a level %d enemy (classic formulas)%s:", lvl, stale and ", from before the fight" or ""))
  say("  " .. H.TableLine(t))
  if H.PlayerClass() == "WARRIOR" and H.HasShield(session.inv) then
    local sb = H.AttackTable(def, av, lvl, H.PlayerLevel(), 75, true)
    say("  with Shield Block up: " .. H.TableLine(sb))
  end
end

-- Tooltip line --------------------------------------------------------------------------------------------------------------
-- "Holdline: +7 Defense (Wrists now +3: +4)". Reads the worn slot live, not the window's last scan. nil: nothing to say.
function H.TooltipText(link)
  if not db or not db.opts.tooltip or H.Paused() or inCombat() then return nil end
  link = str(link)
  if not link then return nil end
  local loc = H.EquipLoc(link)
  if not loc or not H.WEARABLE[loc] then return nil end
  local data = H.ItemData(link)
  local ench = H.EnchantDef(link)
  if not data or not ench then return nil end
  local def = data.def + ench
  if def <= 0 then return nil end
  local text = string.format("Holdline: +%d Defense", def)
  -- what you wear where this item would go: the weaker of two rings or trinkets
  local slots
  if loc == "INVTYPE_FINGER" then slots = { 11, 12 } elseif loc == "INVTYPE_TRINKET" then slots = { 13, 14 }
  else
    for s, locs in pairs(FIXED) do if locs[loc] then slots = { s } end end
    if not slots then
      if loc == "INVTYPE_SHIELD" or loc == "INVTYPE_WEAPONOFFHAND" or loc == "INVTYPE_HOLDABLE" then slots = { 17 }
      elseif loc == "INVTYPE_RANGED" or loc == "INVTYPE_RANGEDRIGHT" or loc == "INVTYPE_THROWN" or loc == "INVTYPE_RELIC" then slots = { 18 }
      else slots = { 16 } end
    end
  end
  local low
  for _, s in ipairs(slots) do
    local l = call(GetInventoryItemLink, "player", s)
    if isSecret(l) then return text end
    l = str(l)
    local v = 0
    if l then
      if l == link then return text .. " (worn)" end
      local d, e = H.ItemData(l), H.EnchantDef(l)
      if not d or not e then return text end
      v = d.def + e
    end
    if low == nil or v < low then low = v end
  end
  if low and def > low then
    text = text .. string.format(" (%s now +%d: +%d)", (#slots == 2) and ((loc == "INVTYPE_FINGER") and "Ring" or "Trinket") or (H.SLOT_NAMES[slots[1]] or "slot"), low, def - low)
  end
  return text
end

-- Status, sample ------------------------------------------------------------------------------------------------------------
function H.StatusLine()
  local parts = {}
  local t, custom = H.Target()
  parts[#parts + 1] = string.format("target %d (%s)", t, custom and "your own" or ("level " .. H.EnemyLevel() .. " enemy"))
  if me.bank and me.bank.at then parts[#parts + 1] = "bank: " .. plural(#me.bank.items, "wearable item")
  else parts[#parts + 1] = "bank not seen yet" end
  local n = 0
  for _ in pairs(me.ignore) do n = n + 1 end
  if n > 0 then parts[#parts + 1] = n .. " ignored" end
  parts[#parts + 1] = "tooltip lines " .. (db.opts.tooltip and "on" or "off")
  if H.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, ", ") .. "."
end

function H.Sample()
  local brace = { uid = "s1", name = "Bracers of the Sentinel", where = "bags", def = 7 }
  local oldB = { uid = "s2", name = "Bracers of Might", where = "equipped", def = 0 }
  local ring = { uid = "s3", name = "Band of the Guardian", where = "bank", def = 10 }
  local plan = { current = 423, target = 440, need = 17, level = 63, gear = 68, possible = 440, withEnchants = 445,
    enchantGain = 5, reach = true, stepsGain = 17, loading = 0, bankAt = 1, enchants = {}, best = {} }
  plan.steps = {
    { slot = 11, item = ring, gain = 10, loss = { sta = 9, str = 6 }, cost = 15 },
    { slot = 9, item = brace, from = oldB, gain = 7, loss = { sta = 3, hit = 1 }, cost = 13 },
  }
  plan.best = plan.steps
  plan.enchants = { { e = H.ENCHANTS[2], gain = 5, worn = { name = "Neck" } } }
  return plan
end

-- Changes, settings, init -----------------------------------------------------------------------------------------------------
local listeners = {}
function H.OnChange(fn) listeners[#listeners + 1] = fn end
function H.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

H.DEFAULTS = { tooltip = true }

-- Saved variables are rebuilt into fresh tables: unknown keys and bad values are dropped, sizes are capped.
function H.Init()
  local raw = type(HoldlineDB) == "table" and HoldlineDB or {}
  local opts = type(raw.opts) == "table" and raw.opts or {}
  db = { opts = {} }
  for k, v in pairs(H.DEFAULTS) do
    if type(opts[k]) == "boolean" then db.opts[k] = opts[k] else db.opts[k] = v end
  end
  HoldlineDB = db
  local c = type(HoldlineCharDB) == "table" and HoldlineCharDB or {}
  me = {}
  if c.paused == true then me.paused = true end
  local t = c.target
  if type(t) == "number" and t == t and t >= 1 and t <= H.MAX_DEF then me.target = math.floor(t) end
  local l = c.level
  if type(l) == "number" and l == l and l >= H.MIN_LEVEL and l <= H.MAX_LEVEL then me.level = math.floor(l) end
  me.ignore = {}
  local n = 0
  if type(c.ignore) == "table" then
    for k, v in pairs(c.ignore) do
      if n >= H.MAX_IGNORE then break end
      if type(k) == "number" and k == math.floor(k) and k > 0 and k < 10000000 and v == true then me.ignore[k] = true; n = n + 1 end
    end
  end
  local b = type(c.bank) == "table" and c.bank or nil
  if b and type(b.items) == "table" then
    local items = {}
    for _, it in ipairs(b.items) do
      if #items >= H.MAX_BANK then break end
      if type(it) == "table" and type(it.link) == "string" and #it.link <= H.MAX_LINK and H.ItemKey(it.link) then
        local cnt = (type(it.count) == "number" and it.count == it.count) and math.max(1, math.min(1000, math.floor(it.count))) or 1
        items[#items + 1] = { link = it.link, count = cnt }
      end
    end
    local at = (type(b.at) == "number" and b.at == b.at and b.at >= 0) and b.at or 0
    me.bank = { at = at, items = items }
  end
  HoldlineCharDB = me
  H.db, H.me = db, me
  session.dirty = true
end

function H.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if H.HideAll then H.HideAll() end
    say("paused on this character: no window or tooltip lines. /holdline on to resume.")
  else
    say("on.")
    H.MarkDirty()
  end
  H.Changed("paused")
end

function H.OnCombat(on)
  session.combat = on
  if on then return end
  if (session.dirty or not session.plan) and H.IsShown and H.IsShown() then H.Schedule() end
end

-- Slash ------------------------------------------------------------------------------------------------------------------
H.HELP = {
  "/holdline - open the window (defense now, target, the cheapest swaps from your bags and bank, attack table)",
  "/holdline plan - the plan in chat   /holdline table - the estimated attack table in chat",
  "/holdline level <60-63> - enemy level the target is for (63 = raid boss: 440)",
  "/holdline target <number|off> - your own defense target instead (e.g. what your guild asks for)",
  "/holdline ignore <item link or ID> | unignore <...> | ignores - leave an item out of the plan",
  "/holdline tooltip on|off - defense lines on item tooltips   /holdline status   /holdline test - a sample",
  "/holdline off | on - pause or resume on this character   (/hold works too when no other addon uses it)",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function H.ParseItemArg(arg)
  arg = str(arg)
  if not arg then return nil end
  return H.IdFromLink(arg) or tonumber(arg:match("^%s*(%d+)%s*$"))
end

function H.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then H.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then H.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(H.HELP) do say(l) end
  elseif H.Paused() and cmd ~= "status" then say("paused - /holdline on to resume")
  elseif cmd == "" or cmd == "show" then
    if H.Toggle then H.Toggle() else H.PlanToChat(H.GetPlan()) end
  elseif cmd == "plan" then
    if inCombat() then say("after combat."); return end
    H.MarkDirty()
    H.PlanToChat(H.GetPlan())
  elseif cmd == "table" then
    if inCombat() then say("after combat."); return end
    H.TableToChat()
  elseif cmd == "level" then
    local v = larg:match("^%d+$") and tonumber(larg)
    if not v or v < H.MIN_LEVEL or v > H.MAX_LEVEL then say("usage: /holdline level <60-63> (63 = raid boss)"); return end
    me.level = (v ~= H.DEFAULT_LEVEL) and v or nil
    say(string.format("enemy level %d: no crits at %d defense%s.", v, H.CapFor(v),
      me.target and (" (your own target " .. me.target .. " still applies; /holdline target off to use this)") or ""))
    session.plan = nil
    H.Changed("opts")
  elseif cmd == "target" then
    if larg == "off" or larg == "0" or larg == "" then
      me.target = nil
      say("own target cleared: " .. H.CapFor(H.EnemyLevel()) .. " (no crits from a level " .. H.EnemyLevel() .. " enemy).")
    else
      local v = larg:match("^%d+$") and tonumber(larg)
      if not v or v < 1 or v > H.MAX_DEF then say("the target must be a whole number from 1 to " .. H.MAX_DEF .. "."); return end
      me.target = v
      say("defense target: " .. v .. ".")
    end
    session.plan = nil
    H.Changed("opts")
  elseif cmd == "tooltip" then
    db.opts.tooltip = onOff(larg, db.opts.tooltip)
    say("tooltip lines " .. (db.opts.tooltip and "on" or "off") .. ".")
  elseif cmd == "ignore" or cmd == "unignore" then
    local id = H.ParseItemArg(arg)
    if not id or id <= 0 or id >= 10000000 then say("usage: /holdline " .. cmd .. " <item link or ID>"); return end
    if cmd == "ignore" then
      local n = 0
      for _ in pairs(me.ignore) do n = n + 1 end
      if not me.ignore[id] and n >= H.MAX_IGNORE then say("you already ignore " .. H.MAX_IGNORE .. " items: unignore one first."); return end
      me.ignore[id] = true
      say("item " .. id .. " is left out of the plan (unless you wear it).")
    else
      say(me.ignore[id] and ("item " .. id .. " counts again.") or ("item " .. id .. " was not ignored."))
      me.ignore[id] = nil
    end
    H.MarkDirty()
    H.Changed("opts")
  elseif cmd == "ignores" then
    local ids = {}
    for k in pairs(me.ignore) do ids[#ids + 1] = k end
    table.sort(ids)
    say(#ids > 0 and ("ignored item IDs: " .. table.concat(ids, ", ")) or "nothing ignored.")
  elseif cmd == "status" then say(H.StatusLine())
  elseif cmd == "test" then
    say("sample (nothing is stored):")
    H.PlanToChat(H.Sample())
  else
    for _, l in ipairs(H.HELP) do say(l) end
  end
end

-- /hold is claimed only at login and only if no other addon uses it; /holdline always.
function H.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= H.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "HOLDLINE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function H.RegisterSlash(claim)
  SLASH_HOLDLINE1 = "/holdline"
  if claim and SLASH_HOLDLINE2 == nil and not H.SlashTaken("/hold") then SLASH_HOLDLINE2 = "/hold" end
  SlashCmdList.HOLDLINE = H.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
H.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED",
  "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "GET_ITEM_INFO_RECEIVED",
  "UNIT_DEFENSE", "UNIT_STATS", "COMBAT_RATING_UPDATE", "SKILL_LINES_CHANGED", "UPDATE_SHAPESHIFT_FORM", "PLAYER_LEVEL_UP" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local STAT_EVENTS = { UNIT_DEFENSE = true, UNIT_STATS = true, COMBAT_RATING_UPDATE = true, SKILL_LINES_CHANGED = true,
  UPDATE_SHAPESHIFT_FORM = true }

function H.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Holdline" then return end
    H.Init()
    H.RegisterSlash(false)
    if H.InitUI then H.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then H.OnCombat(true); return end
  if event == "PLAYER_REGEN_ENABLED" then H.OnCombat(false); return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and InCombatLockdown()) and true or false
    H.RegisterSlash(true)
    return
  end
  if event == "BANKFRAME_OPENED" then
    session.bankOpen = true
    after(0.3, function() if session.bankOpen then H.ScanBank(); H.MarkDirty() end end)
    return
  end
  if event == "BANKFRAME_CLOSED" then session.bankOpen = false; return end
  if event == "PLAYERBANKSLOTS_CHANGED" then
    if session.bankOpen then H.ScanBank() end
    H.MarkDirty()
    return
  end
  if STAT_EVENTS[event] then
    local unit = ...
    if (event == "UNIT_DEFENSE" or event == "UNIT_STATS") and (isSecret(unit) or unit ~= "player") then return end
    H.MarkStats()
    return
  end
  if event == "PLAYER_LEVEL_UP" then H.MarkDirty(); return end
  if event == "GET_ITEM_INFO_RECEIVED" then
    if session.inv and (session.inv.loading or 0) > 0 then H.MarkDirty() end
    if session.bankOpen and session.bankRetry then H.ScanBank() end
    return
  end
  if event == "BAG_UPDATE_DELAYED" then
    if session.bankOpen then H.ScanBank() end
    H.MarkDirty()
    return
  end
  if event == "PLAYER_EQUIPMENT_CHANGED" then H.MarkDirty() end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(H.OnEvent, ...)
  if not ok and H.debug then say("error: " .. tostring(err)) end
end)
