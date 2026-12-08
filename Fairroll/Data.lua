-- Fairroll data: what each class can use, the loot rules a group can pick, and the game's loot messages.
-- Proficiencies follow the classic rules Forever is built on. The game's own Need button always wins:
-- if Forever changes a class, Fairroll only reports, it never blocks a roll.
Fairroll = {}
local F = Fairroll

-- Item class IDs (GetItemInfo returns them as the 12th and 13th values).
F.WEAPON, F.ARMOR = 2, 4

F.ARMOR_NAMES = { [0] = "misc", [1] = "cloth", [2] = "leather", [3] = "mail", [4] = "plate", [6] = "shields",
  [7] = "librams", [8] = "idols", [9] = "totems" }
F.WEAPON_NAMES = { [0] = "one-handed axes", [1] = "two-handed axes", [2] = "bows", [3] = "guns", [4] = "one-handed maces",
  [5] = "two-handed maces", [6] = "polearms", [7] = "one-handed swords", [8] = "two-handed swords", [10] = "staves",
  [13] = "fist weapons", [14] = "misc weapons", [15] = "daggers", [16] = "thrown weapons", [18] = "crossbows",
  [19] = "wands", [20] = "fishing poles" }

-- Weapons anyone may roll Need on (misc weapons, fishing poles).
F.ANY_WEAPON = { [14] = true, [20] = true }

local function set(list) local s = {} for _, v in ipairs(list) do s[v] = true end return s end

-- armor: subclasses the class can wear. best/bestAt: the armor type it should wear (mail until 40, then plate).
-- role: "caster" or "melee" for the pure classes; hybrids have none, so stats never flag them.
F.CLASSES = {
  WARRIOR = { name = "Warrior", armor = set({ 0, 1, 2, 3, 4, 6 }), best = 3, bestAt = { 40, 4 },
    weapons = set({ 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }), role = "melee" },
  PALADIN = { name = "Paladin", armor = set({ 0, 1, 2, 3, 4, 6, 7 }), best = 3, bestAt = { 40, 4 },
    weapons = set({ 0, 1, 4, 5, 6, 7, 8 }) },
  HUNTER = { name = "Hunter", armor = set({ 0, 1, 2, 3 }), best = 2, bestAt = { 40, 3 },
    weapons = set({ 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }) },
  ROGUE = { name = "Rogue", armor = set({ 0, 1, 2 }), best = 2,
    weapons = set({ 2, 3, 4, 7, 13, 15, 16, 18 }), role = "melee" },
  PRIEST = { name = "Priest", armor = set({ 0, 1 }), best = 1,
    weapons = set({ 4, 10, 15, 19 }), role = "caster" },
  SHAMAN = { name = "Shaman", armor = set({ 0, 1, 2, 3, 6, 9 }), best = 2, bestAt = { 40, 3 },
    weapons = set({ 0, 1, 4, 5, 10, 13, 15 }) },
  MAGE = { name = "Mage", armor = set({ 0, 1 }), best = 1,
    weapons = set({ 7, 10, 15, 19 }), role = "caster" },
  WARLOCK = { name = "Warlock", armor = set({ 0, 1 }), best = 1,
    weapons = set({ 7, 10, 15, 19 }), role = "caster" },
  DRUID = { name = "Druid", armor = set({ 0, 1, 2, 8 }), best = 2,
    weapons = set({ 4, 5, 10, 13, 15 }) },
}

-- Slots where the armor type does not matter (everyone wears a cloth cloak; rings, necks and trinkets are misc).
F.ANY_TYPE_SLOT = set({ "INVTYPE_CLOAK", "INVTYPE_NECK", "INVTYPE_FINGER", "INVTYPE_TRINKET", "INVTYPE_HOLDABLE",
  "INVTYPE_BODY", "INVTYPE_TABARD", "INVTYPE_RELIC" })

-- Loot rules. flags: which kinds of Need count as breaking the rule.
F.RULE_ORDER = { "use", "main", "boe", "ffa" }
F.RULES = {
  use = { name = "Need what you can use",
    text = "Need only on items your class can use.",
    flags = { cannot = true } },
  main = { name = "Need for your main gear",
    text = "Need only on items your class can use, in your own armor type, with stats for your class. Otherwise Greed.",
    flags = { cannot = true, armor = true, stats = true } },
  boe = { name = "Main gear, Greed on BoE",
    text = "Need only on items your class can use, in your own armor type, with stats for your class. Bind on Equip items: everyone Greeds.",
    flags = { cannot = true, armor = true, stats = true, boe = true } },
  ffa = { name = "Free for all",
    text = "Roll Need or Greed as you like.",
    flags = {} },
}
F.DEFAULT_RULE = "main"

-- English fallbacks for the loot roll messages; the client's own GlobalStrings win when present.
F.MESSAGES = {
  LOOT_ROLL_NEED_SELF = "You have selected Need for: %s",
  LOOT_ROLL_GREED_SELF = "You have selected Greed for: %s",
  LOOT_ROLL_PASSED_SELF = "You passed on: %s",
  LOOT_ROLL_PASSED_SELF_AUTO = "You automatically passed on: %s because you cannot loot that item.",
  LOOT_ROLL_YOU_WON = "You won: %s",
  LOOT_ROLL_PASSED_AUTO = "%s automatically passed on: %s because he cannot loot that item.",
  LOOT_ROLL_PASSED_AUTO_FEMALE = "%s automatically passed on: %s because she cannot loot that item.",
  LOOT_ROLL_ALL_PASSED = "Everyone passed on: %s",
  LOOT_ROLL_ROLLED_NEED = "Need Roll - %d for %s by %s",
  LOOT_ROLL_ROLLED_GREED = "Greed Roll - %d for %s by %s",
  LOOT_ROLL_NEED = "%s has selected Need for: %s",
  LOOT_ROLL_GREED = "%s has selected Greed for: %s",
  LOOT_ROLL_PASSED = "%s passed on: %s",
  LOOT_ROLL_WON = "%s won: %s",
}
-- Checked in this order: the "You ..." and specific forms before the general ones.
F.MESSAGE_ORDER = {
  { "LOOT_ROLL_NEED_SELF", "need", "self" },
  { "LOOT_ROLL_GREED_SELF", "greed", "self" },
  { "LOOT_ROLL_PASSED_SELF_AUTO", "auto", "self" },
  { "LOOT_ROLL_PASSED_SELF", "pass", "self" },
  { "LOOT_ROLL_YOU_WON", "won", "self" },
  { "LOOT_ROLL_PASSED_AUTO", "auto", "who,item" },
  { "LOOT_ROLL_PASSED_AUTO_FEMALE", "auto", "who,item" },
  { "LOOT_ROLL_ALL_PASSED", "allpass", "item" },
  { "LOOT_ROLL_ROLLED_NEED", "roll", "num,item,who" },
  { "LOOT_ROLL_ROLLED_GREED", "roll", "num,item,who" },
  { "LOOT_ROLL_NEED", "need", "who,item" },
  { "LOOT_ROLL_GREED", "greed", "who,item" },
  { "LOOT_ROLL_PASSED", "pass", "who,item" },
  { "LOOT_ROLL_WON", "won", "who,item" },
}
