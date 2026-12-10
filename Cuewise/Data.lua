-- Cuewise data: gathering node names and defaults. Built for players who see the screen poorly:
-- everything Cuewise shows is large and high-contrast, and everything it shows it can also say and sound.
Cuewise = {}
local C = Cuewise

-- Herb nodes carry the herb's name.
C.HERBS = { "Peacebloom", "Silverleaf", "Earthroot", "Mageroyal", "Briarthorn", "Stranglekelp", "Bruiseweed",
  "Wild Steelbloom", "Grave Moss", "Kingsblood", "Liferoot", "Fadeleaf", "Goldthorn", "Khadgar's Whisker",
  "Wintersbite", "Firebloom", "Purple Lotus", "Arthas' Tears", "Sungrass", "Blindweed", "Ghost Mushroom",
  "Gromsblood", "Golden Sansam", "Dreamfoil", "Mountain Silversage", "Plaguebloom", "Icecap", "Black Lotus" }

-- Mining nodes.
C.ORES = { "Copper Vein", "Tin Vein", "Silver Vein", "Iron Deposit", "Gold Vein", "Mithril Deposit",
  "Truesilver Deposit", "Small Thorium Vein", "Rich Thorium Vein", "Dark Iron Deposit", "Incendicite Mineral Vein",
  "Lesser Bloodstone Deposit", "Indurium Mineral Vein", "Ooze Covered Silver Vein", "Ooze Covered Gold Vein",
  "Ooze Covered Mithril Deposit", "Ooze Covered Truesilver Deposit", "Ooze Covered Thorium Vein",
  "Ooze Covered Rich Thorium Vein" }

-- Fishing pools: names that start or end like these.
C.POOL_PATTERNS = { "^School of ", "^Floating Wreckage", "^Oily Blackmouth School", "^Firefin Snapper School",
  "^Greater Sagefish School", "^Sagefish School", "^Waterlogged Wreckage", "^Floating Debris", " Pool$",
  "^Stonescale Eel Swarm", "^Bloodsail Wreckage", "^Patch of Elemental Water" }

C.SKILLS = { herb = "Herbalism", ore = "Mining", pool = "Fishing" }

C.DEFAULTS = {
  sound = true,        -- a sound with every cue
  speech = false,      -- read cues aloud (text to speech, when the client has it)
  textSize = 36,       -- big center text
  markerSize = 40,     -- the marker above quest mob nameplates
  plates = true,       -- mark quest mobs on nameplates
  mouseover = true,    -- cue when the cursor touches something you need
  progress = true,     -- cue quest progress ("Linen Cloth 3 of 6") and quests ready to turn in
  gather = true,       -- herbs, ores and fishing pools you can gather
  colors = "yellow",   -- yellow | cyan | white (text on a black outline)
  cooldown = 4,        -- seconds before the same thing cues again
}

C.COLORS = {
  yellow = { 1, 0.92, 0.1 },
  cyan = { 0.2, 0.95, 1 },
  white = { 1, 1, 1 },
}

C.SOUNDS = { cue = 8959, done = 878, progress = 3175 }  -- raid warning, quest complete, map ping
