-- Prepwise data: raid consumables by buff name, the item each buff comes from, and check profiles.
-- Buff names follow the classic consumables Forever kept (December 2026 guides). Anything else can be added
-- with /prep add <flask|elixir|food|other> <buff name>, and every buff that says Flask, Elixir or Well Fed counts anyway.
Prepwise = {}
local P = Prepwise

P.CATS = { "flask", "elixir", "food", "other" }
P.CAT_NAMES = { flask = "flask", elixir = "elixir", food = "food buff", other = "other consumable" }

-- [buff name] = { cat, item that gives it (for bag counts) }
P.BUFFS = {
  ["Flask of the Titans"] = { "flask", "Flask of the Titans" },
  ["Distilled Wisdom"] = { "flask", "Flask of Distilled Wisdom" },
  ["Supreme Power"] = { "flask", "Flask of Supreme Power" },
  ["Chromatic Resistance"] = { "flask", "Flask of Chromatic Resistance" },

  ["Elixir of the Mongoose"] = { "elixir", "Elixir of the Mongoose" },
  ["Elixir of the Giants"] = { "elixir", "Elixir of the Giants" },
  ["Elixir of the Grizzly"] = { "elixir", "Elixir of the Grizzly" },
  ["Greater Agility"] = { "elixir", "Elixir of Greater Agility" },
  ["Greater Arcane Elixir"] = { "elixir", "Greater Arcane Elixir" },
  ["Arcane Elixir"] = { "elixir", "Arcane Elixir" },
  ["Greater Cleric's Elixir"] = { "elixir", "Greater Cleric's Elixir" },
  ["Greater Firepower"] = { "elixir", "Elixir of Greater Firepower" },
  ["Fire Power"] = { "elixir", "Elixir of Firepower" },
  ["Shadow Power"] = { "elixir", "Elixir of Shadow Power" },
  ["Frost Power"] = { "elixir", "Elixir of Frost Power" },
  ["Greater Intellect"] = { "elixir", "Elixir of Greater Intellect" },
  ["Health II"] = { "elixir", "Elixir of Fortitude" },
  ["Greater Armor"] = { "elixir", "Elixir of Superior Defense" },
  ["Mana Regeneration"] = { "elixir", "Mageblood Potion" },

  ["Well Fed"] = { "food" },
  ["Rumsey Rum Black Label"] = { "other", "Rumsey Rum Black Label" },
  ["Juju Power"] = { "other", "Juju Power" },
  ["Juju Might"] = { "other", "Juju Might" },
  ["Spirit of Zanza"] = { "other", "Spirit of Zanza" },
  ["Swiftness of Zanza"] = { "other", "Swiftness of Zanza" },
  ["Sheen of Zanza"] = { "other", "Sheen of Zanza" },
  ["Winterfall Firewater"] = { "other", "Winterfall Firewater" },
}

-- Raid food items counted for the bag stock (the buff is always "Well Fed").
P.FOODS = { "Dirge's Kickin' Chimaerok Chops", "Grilled Squid", "Nightfin Soup", "Smoked Desert Dumplings",
  "Runn Tum Tuber Surprise", "Tender Wolf Steak", "Monster Omelet", "Sagefish Delight", "Spiced Chili Crab" }

-- What each profile asks of every raider.
P.PROFILES = {
  light = { food = 1 },
  standard = { food = 1, elixir = 1 },
  full = { flask = 1, food = 1, elixir = 2 },
}
P.PROFILE_ORDER = { "light", "standard", "full" }
P.PROFILE_NOTES = {
  light = "a food buff",
  standard = "a food buff and an elixir",
  full = "a flask, a food buff and two elixirs",
}

P.DEFAULTS = {
  profile = "standard",
  soon = 10,         -- minutes: a buff ending sooner than this is flagged
  selfCheck = true,  -- your own reminder at ready checks
  afterDeath = true, -- your own reminder after you are resurrected
  autoReport = true, -- leader: check the raid when a ready check ends
}
