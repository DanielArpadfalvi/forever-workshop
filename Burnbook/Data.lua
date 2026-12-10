-- Burnbook data: the consumables it counts (by item ID) and the buffs it watches for the death tax (by spell ID).
-- The same classic raid consumables Prepwise checks for, plus potions, runes, weapon oils and stones, and ammo.
-- Anything else can be added in the game with /burnbook add <item link>; any listed item can be removed.
-- Spell IDs are the classic ones. Elixirs, flasks and other items added in the game also get their buff from the item's own Use:
-- spell when the client knows it. A buff Burnbook does not know is never counted as lost.
Burnbook = {}
local B = Burnbook

B.CATS = { "flask", "elixir", "food", "potion", "rune", "weapon", "ammo", "other" }
B.CAT_NAMES = { flask = "flasks", elixir = "elixirs", food = "food", potion = "potions", rune = "runes",
  weapon = "weapon oils and stones", ammo = "ammo", other = "other" }

-- [itemID] = { category, name (shown while the client has not loaded the item) }
B.ITEMS = {
  -- flasks
  [13510] = { "flask", "Flask of the Titans" },
  [13511] = { "flask", "Flask of Distilled Wisdom" },
  [13512] = { "flask", "Flask of Supreme Power" },
  [13513] = { "flask", "Flask of Chromatic Resistance" },
  -- elixirs
  [13452] = { "elixir", "Elixir of the Mongoose" },
  [9206] = { "elixir", "Elixir of Giants" },
  [9187] = { "elixir", "Elixir of Greater Agility" },
  [13453] = { "elixir", "Elixir of Brute Force" },
  [13454] = { "elixir", "Greater Arcane Elixir" },
  [9155] = { "elixir", "Arcane Elixir" },
  [21546] = { "elixir", "Elixir of Greater Firepower" },
  [6373] = { "elixir", "Elixir of Firepower" },
  [9264] = { "elixir", "Elixir of Shadow Power" },
  [17708] = { "elixir", "Elixir of Frost Power" },
  [9179] = { "elixir", "Elixir of Greater Intellect" },
  [13447] = { "elixir", "Elixir of the Sages" },
  [3825] = { "elixir", "Elixir of Fortitude" },
  [13445] = { "elixir", "Elixir of Superior Defense" },
  [8951] = { "elixir", "Elixir of Greater Defense" },
  [20007] = { "elixir", "Mageblood Potion" },
  [20004] = { "elixir", "Major Troll's Blood Potion" },
  [13455] = { "elixir", "Greater Stoneshield Potion" },
  -- food
  [13928] = { "food", "Grilled Squid" },
  [13931] = { "food", "Nightfin Soup" },
  [20452] = { "food", "Smoked Desert Dumplings" },
  [18254] = { "food", "Runn Tum Tuber Surprise" },
  [21023] = { "food", "Dirge's Kickin' Chimaerok Chops" },
  [18045] = { "food", "Tender Wolf Steak" },
  [12218] = { "food", "Monster Omelet" },
  [12216] = { "food", "Spiced Chili Crab" },
  [21217] = { "food", "Sagefish Delight" },
  [13810] = { "food", "Blessed Sunfruit" },
  [13813] = { "food", "Blessed Sunfruit Juice" },
  -- potions
  [13446] = { "potion", "Major Healing Potion" },
  [3928] = { "potion", "Superior Healing Potion" },
  [13444] = { "potion", "Major Mana Potion" },
  [13443] = { "potion", "Superior Mana Potion" },
  [3387] = { "potion", "Limited Invulnerability Potion" },
  [5634] = { "potion", "Free Action Potion" },
  [9030] = { "potion", "Restorative Potion" },
  [13442] = { "potion", "Mighty Rage Potion" },
  [5633] = { "potion", "Great Rage Potion" },
  [13457] = { "potion", "Greater Fire Protection Potion" },
  [13459] = { "potion", "Greater Shadow Protection Potion" },
  [13458] = { "potion", "Greater Nature Protection Potion" },
  [13456] = { "potion", "Greater Frost Protection Potion" },
  [13461] = { "potion", "Greater Arcane Protection Potion" },
  [9036] = { "potion", "Magic Resistance Potion" },
  [13462] = { "potion", "Purification Potion" },
  [11951] = { "potion", "Whipper Root Tuber" },
  [11952] = { "potion", "Night Dragon's Breath" },
  -- runes
  [12662] = { "rune", "Demonic Rune" },
  [20520] = { "rune", "Dark Rune" },
  -- weapon oils and stones
  [20749] = { "weapon", "Brilliant Wizard Oil" },
  [20748] = { "weapon", "Brilliant Mana Oil" },
  [20750] = { "weapon", "Wizard Oil" },
  [20747] = { "weapon", "Lesser Mana Oil" },
  [23123] = { "weapon", "Blessed Wizard Oil" },
  [12404] = { "weapon", "Dense Sharpening Stone" },
  [12643] = { "weapon", "Dense Weightstone" },
  [18262] = { "weapon", "Elemental Sharpening Stone" },
  [23122] = { "weapon", "Consecrated Sharpening Stone" },
  -- ammo
  [3030] = { "ammo", "Razor Arrow" },
  [11285] = { "ammo", "Jagged Arrow" },
  [18042] = { "ammo", "Thorium Headed Arrow" },
  [19316] = { "ammo", "Ice Threaded Arrow" },
  [3033] = { "ammo", "Solid Shot" },
  [11284] = { "ammo", "Accurate Slugs" },
  [15997] = { "ammo", "Thorium Shells" },
  [19317] = { "ammo", "Ice Threaded Bullet" },
  [12654] = { "ammo", "Doomshot" },
  -- other buffs
  [20079] = { "other", "Spirit of Zanza" },
  [20081] = { "other", "Swiftness of Zanza" },
  [20080] = { "other", "Sheen of Zanza" },
  [12451] = { "other", "Juju Power" },
  [12460] = { "other", "Juju Might" },
  [12820] = { "other", "Winterfall Firewater" },
  [21151] = { "other", "Rumsey Rum Black Label" },
  [8410] = { "other", "R.O.I.D.S." },
  [8412] = { "other", "Ground Scorpok Assay" },
  [8411] = { "other", "Lung Juice Cocktail" },
  [8423] = { "other", "Cerebral Cortex Compound" },
  [8424] = { "other", "Gizzard Gum" },
}

-- Buffs that end on death and the items that give them: [spellID] = { itemID, ... }.
-- Flasks are listed too: classic flasks stay through death, and if Forever's do as well, they simply never show
-- up as lost. Several foods give the same Well Fed buff; the death tax then prices the one you ate last.
B.BUFFS = {
  [17626] = { 13510 }, [17627] = { 13511 }, [17628] = { 13512 }, [17629] = { 13513 },
  [17538] = { 13452 }, [11405] = { 9206 }, [11334] = { 9187 }, [17537] = { 13453 }, [17539] = { 13454 },
  [11390] = { 9155 }, [26276] = { 21546 }, [7844] = { 6373 }, [11474] = { 9264 }, [21920] = { 17708 },
  [11396] = { 9179 }, [17535] = { 13447 }, [3593] = { 3825 }, [11348] = { 13445 }, [11349] = { 8951 },
  [24363] = { 20007 }, [24361] = { 20004 }, [17540] = { 13455 },
  [18192] = { 13928 }, [18194] = { 13931 }, [24799] = { 20452 }, [22730] = { 18254 }, [25661] = { 21023 },
  [19710] = { 18045, 12218, 12216 }, [25941] = { 21217 }, [18125] = { 13810 }, [18141] = { 13813 },
  [24382] = { 20079 }, [24383] = { 20081 }, [24417] = { 20080 }, [16323] = { 12451 }, [16329] = { 12460 },
  [17038] = { 12820 }, [25804] = { 21151 }, [10667] = { 8410 }, [10669] = { 8412 }, [10668] = { 8411 },
  [10692] = { 8423 }, [10693] = { 8424 },
}

B.DEFAULTS = {
  idle = 2 * 3600,   -- a night ends after this long without use
  resume = 600,      -- a /reload or reconnect within this long carries the night on
  grace = 3,         -- seconds after a window closes in which bag changes still belong to it
  quiet = 5,         -- seconds after a loading screen in which bag changes are not use
}
