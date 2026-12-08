-- Halftier data: the WoW: Forever Tier 0.5 (Dungeon Set 2) questline.
-- Compiled 2026-12-08 from five Forever guides (Warcraft Tavern, Conquest Capped, LFCarry, guided.news,
-- Method). Where guides disagree the step carries a "check" note. While a step's quest is in your
-- quest log, Halftier shows the game's own objectives instead of this data, so the game always wins.

local H = {}
_G.Halftier = H

H.FEE_TOTAL = 220 -- 20 + 40 + 40 + 120 (Hallowed Brazier)

-- Tier 0 keyword (Dungeon Set 1) and Tier 0.5 keyword (Dungeon Set 2) per class.
H.SETS = {
  DRUID   = { t0 = "Wildheart",   t05 = "Feralheart",    name = "Feralheart Raiment" },
  HUNTER  = { t0 = "Beaststalker", t05 = "Beastmaster",  name = "Beastmaster Armor" },
  MAGE    = { t0 = "Magister",    t05 = "Sorcerer",      name = "Sorcerer's Regalia" },
  PALADIN = { t0 = "Lightforge",  t05 = "Soulforge",     name = "Soulforge Armor" },
  PRIEST  = { t0 = "Devout",      t05 = "Virtuous",      name = "Vestments of the Virtuous" },
  ROGUE   = { t0 = "Shadowcraft", t05 = "Darkmantle",    name = "Darkmantle Armor" },
  SHAMAN  = { t0 = "Elements",    t05 = "Five Thunders", name = "The Five Thunders" },
  WARLOCK = { t0 = "Dreadmist",   t05 = "Deathmist",     name = "Deathmist Raiment" },
  WARRIOR = { t0 = "Valor",       t05 = "Heroism",       name = "Battlegear of Heroism" },
}

-- Armor slots: equip locations (GetItemInfoInstant) and character slot ids.
H.SLOTS = {
  wrist    = { label = "bracers",   loc = { INVTYPE_WRIST = true },                       id = 9 },
  waist    = { label = "belt",      loc = { INVTYPE_WAIST = true },                       id = 6 },
  hands    = { label = "gloves",    loc = { INVTYPE_HAND = true },                        id = 10 },
  feet     = { label = "boots",     loc = { INVTYPE_FEET = true },                        id = 8 },
  legs     = { label = "legs",      loc = { INVTYPE_LEGS = true },                        id = 7 },
  shoulder = { label = "shoulders", loc = { INVTYPE_SHOULDER = true },                    id = 3 },
  head     = { label = "helm",      loc = { INVTYPE_HEAD = true },                        id = 1 },
  chest    = { label = "chest",     loc = { INVTYPE_CHEST = true, INVTYPE_ROBE = true },  id = 5 },
}
H.SLOT_ORDER = { "wrist", "waist", "hands", "feet", "legs", "shoulder", "head", "chest" }

-- The four stages: which Tier 0 pieces go in, and the step that turns them in.
H.STAGES = {
  { n = 1, slots = { "wrist" },                     turnIn = 1,  label = "Bracers" },
  { n = 2, slots = { "waist", "hands" },            turnIn = 8,  label = "Belt and gloves" },
  { n = 3, slots = { "feet", "legs", "shoulder" },  turnIn = 17, label = "Boots, legs and shoulders" },
  { n = 4, slots = { "head", "chest" },             turnIn = 29, label = "Helm and chest" },
}

-- Class-specific parts of stage 4 (Warcraft Tavern and Method agree).
H.RELIC1 = {
  HUNTER = "Brilliant Sword of Zealotry", ROGUE = "Brilliant Sword of Zealotry",
  PALADIN = "Soul Ashes of the Banished", PRIEST = "Soul Ashes of the Banished", SHAMAN = "Soul Ashes of the Banished",
  DRUID = "Starbreeze Village Relic", WARLOCK = "Starbreeze Village Relic",
  MAGE = "Druidical Remains", WARRIOR = "Druidical Remains",
}
H.RELIC2 = {
  WARRIOR = "Starbreeze Village Relic", ROGUE = "Starbreeze Village Relic",
  PALADIN = "Druidical Remains", DRUID = "Druidical Remains", SHAMAN = "Druidical Remains",
  PRIEST = "Brilliant Sword of Zealotry", MAGE = "Brilliant Sword of Zealotry",
  HUNTER = "Soul Ashes of the Banished", WARLOCK = "Soul Ashes of the Banished",
}
H.BOSSES = {
  jarien  = { name = "Jarien and Sothos", dungeon = "Stratholme" },
  kormok  = { name = "Kormok",            dungeon = "Scholomance" },
  mor     = { name = "Mor Grayhoof",      dungeon = "Lower Blackrock Spire" },
  isalien = { name = "Isalien",           dungeon = "Dire Maul East" },
}
H.BOSS1 = {
  HUNTER = "jarien", ROGUE = "jarien",
  PALADIN = "kormok", PRIEST = "kormok", SHAMAN = "kormok",
  MAGE = "mor", WARRIOR = "mor",
  DRUID = "isalien", WARLOCK = "isalien",
}
H.BOSS2 = {
  DRUID = "mor", PALADIN = "mor", SHAMAN = "mor",
  HUNTER = "kormok", WARLOCK = "kormok",
  MAGE = "jarien", PRIEST = "jarien",
  ROGUE = "isalien", WARRIOR = "isalien",
}

-- Item kinds: "ah" = tradeable material (buy or farm), "quest" = quest drop or quest item,
-- "vendor" = bought from an NPC as part of the step.
-- A name may be a table { Alliance = ..., Horde = ... }; "relic1"/"relic2" resolve per class.
H.STEPS = {
  -- Stage 1: bracers
  { n = 1, stage = 1, quest = "An Earnest Proposition", npc = "faction", gold = 20, turnIn = 1,
    items = { { name = { Alliance = "Winterspring Blood Sample", Horde = "Silithus Venom Sample" }, count = 15, kind = "quest",
                src = { Alliance = "beasts in Winterspring", Horde = "mobs in Silithus" } } },
    text = "Bring your Tier 0 bracers, 20 gold and the 15 samples to the start NPC." },
  -- Stage 2: belt and gloves
  { n = 2, stage = 2, quest = "A Supernatural Device", npc = "faction",
    where = "Mux Manascrambler, Gadgetzan, Tanaris (52.4, 27.3)",
    text = "Take the sealed container from the start NPC to Mux Manascrambler in Gadgetzan." },
  { n = 3, stage = 2, quest = "The Ectoplasmic Distiller", npc = "Mux Manascrambler", gold = 40,
    items = { { name = "Delicate Arcanite Converter", count = 1, kind = "ah" },
              { name = "Greater Eternal Essence", count = 4, kind = "ah" },
              { name = "Stonescale Oil", count = 10, kind = "ah" },
              { name = "Volcanic Ash", count = 25, kind = "ah", src = "Burning Steppes" } },
    text = "Mux builds the Ectoplasmic Distiller for 40 gold and the materials." },
  { n = 4, stage = 2, quest = "Hunting for Ectoplasm", npc = "Mux Manascrambler",
    items = { { name = "Stable Ectoplasm", count = 12, kind = "quest", src = "Eastern Plaguelands" },
              { name = "Frozen Ectoplasm", count = 12, kind = "quest", src = "Winterspring" },
              { name = "Scorched Ectoplasm", count = 12, kind = "quest", src = "Silithus" } },
    needs = { "Goblin Rocket Fuel" },
    text = "Place the distiller (1 Goblin Rocket Fuel, 5 minutes) and kill the spirits within 20 yards of it.",
    check = "Guides disagree on how much fuel you are given. Carry a few spare Goblin Rocket Fuel." },
  { n = 5, stage = 2, quest = "A Portable Power Source", npc = "Mux Manascrambler",
    where = "Magma Lord Bokk, Burning Steppes (36.8, 56.8)",
    items = { { name = "Magma Core", count = 1, kind = "quest", src = "Magma Lord Bokk" } },
    text = "Kill Magma Lord Bokk in the Burning Steppes and bring Mux the Magma Core." },
  { n = 6, stage = 2, quest = "A Shifty Merchant", npc = "Mux Manascrambler", gold = 40,
    where = "Vi'el, Darkwhisper Gorge, Winterspring (58.8, 78.4)",
    items = { { name = "Fel Elemental Rod", count = 1, kind = "vendor", src = "Vi'el (40 gold)" } },
    text = "Buy the Fel Elemental Rod from the imp Vi'el in Winterspring and return to Mux.",
    check = "Check the price the vendor shows before you buy." },
  { n = 7, stage = 2, quest = { Alliance = "Return to Deliana", Horde = "Return to Mokvar" }, npc = "faction",
    text = "Report back to the start NPC.",
    check = "Guides disagree on whether you keep the Extra-Dimensional Ghost Revealer. Keep it: steps 9 and 18 use it." },
  { n = 8, stage = 2, quest = "Just Compensation", npc = "faction", turnIn = 2,
    text = "Turn in your Tier 0 belt and gloves." },
  -- Stage 3: boots, legs, shoulders
  { n = 9, stage = 3, quest = "In Search of Anthion", npc = "Anthion Harmon",
    where = "Stratholme entrance, Eastern Plaguelands (26.0, 11.6)",
    needs = { "Extra-Dimensional Ghost Revealer" },
    text = "Use the Ghost Revealer at the Stratholme entrance to see Anthion Harmon." },
  { n = 10, stage = 3, quest = "Dead Man's Plea", npc = "Ysida Harmon", dungeon = { "Stratholme" },
    text = "Kill Baron Rivendare within 45 minutes so Ysida lives (undead side of Stratholme).",
    check = "Guides disagree on which gate starts the 45-minute timer. Clear up to the gate quietly and plan the run before you open it." },
  { n = 11, stage = 3, quest = "Proof of Life", npc = "Anthion Harmon",
    items = { { name = "Ysida's Locket", count = 1, kind = "quest", src = "Ysida Harmon" } },
    text = "Give Ysida's Locket to Anthion outside Stratholme." },
  { n = 12, stage = 3, quest = "Anthion's Strange Request", npc = "Anthion Harmon",
    items = { { name = "Dark Iron Bar", count = 3, kind = "ah" },
              { name = "Enchanted Leather", count = 20, kind = "ah" },
              { name = "Mooncloth", count = 3, kind = "ah" },
              { name = "Cured Rugged Hide", count = 4, kind = "ah" } },
    text = "Bring Anthion the four materials." },
  { n = 13, stage = 3, quest = "Anthion's Old Friend", npc = "Falrin Treeshaper", dungeon = { "Dire Maul West" },
    where = "Falrin Treeshaper, Dire Maul library",
    needs = { "Crescent Key" },
    text = "Bring the Incomplete Banner of Provocation to Falrin Treeshaper in the Dire Maul library.",
    check = "You need the Crescent Key, or someone in the group who has it." },
  { n = 14, stage = 3, quest = "Falrin's Vendetta", npc = "Falrin Treeshaper", dungeon = { "Dire Maul North", "Lower Blackrock Spire" },
    items = { { name = "Ogre Warbeads", count = 25, kind = "quest", src = "Gordok ogres (Dire Maul) or Spirestone ogres (Blackrock Spire)" } },
    text = "Collect 25 Ogre Warbeads." },
  { n = 15, stage = 3, quest = "The Instigator's Enchantment", npc = "Falrin Treeshaper", dungeon = { "Dire Maul West", "Scholomance" },
    items = { { name = "Jeering Spectre's Essence", count = 1, kind = "quest", src = "ghosts in Dire Maul West" },
              { name = "Dark Rune", count = 4, kind = "ah", src = "Scholomance casters or the auction house" },
              { name = "Large Brilliant Shard", count = 8, kind = "ah" } },
    text = "Bring Falrin the essence, the runes and the shards." },
  { n = 16, stage = 3, quest = "The Challenge", npc = "Anthion Harmon", dungeon = { "Blackrock Depths" },
    items = { { name = "Top Piece of Lord Valthalak's Amulet", count = 1, kind = "quest", src = "Theldren, Ring of Law" } },
    text = "Plant the Banner of Provocation in the Ring of Law and defeat Theldren's gladiators.",
    check = "Plant the banner before High Justice Grimstone starts the normal event, or you have to reset the instance." },
  { n = 17, stage = 3, quest = "Anthion's Parting Words", npc = "faction", turnIn = 3,
    text = "Turn in your Tier 0 boots, legs and shoulders." },
  -- Stage 4: helm and chest
  { n = 18, stage = 4, quest = "Bodley's Unfortunate Fate", npc = "Bodley",
    where = "Bodley, Blackrock Mountain near the Blackrock Spire entrance",
    needs = { "Extra-Dimensional Ghost Revealer" },
    text = "Use the Ghost Revealer to see Bodley." },
  { n = 19, stage = 4, quest = { "The Three Kings of Flame", "Three Kings of Flame" }, npc = "Bodley", gold = 120,
    dungeon = { "Blackrock Depths", "Upper Blackrock Spire" },
    items = { { name = "Incendicite of Incendius", count = 1, kind = "quest", src = "Lord Incendius, Blackrock Depths" },
              { name = "Ember of Emberseer", count = 1, kind = "quest", src = "Pyroguard Emberseer, Upper Blackrock Spire" },
              { name = "Ash of Asharell", count = 1, kind = "quest", src = "Executor Asharell, Burning Steppes" },
              { name = "Hallowed Brazier", count = 1, kind = "vendor", src = "Argent Dawn quartermaster (Honored, 120 gold)" } },
    rep = { faction = "Argent Dawn", standing = 6 },
    text = "Collect the three flames and buy a Hallowed Brazier (Argent Dawn Honored).",
    check = "Executor Asharell is an elite summon in a Burning Steppes cave. Bring a group." },
  { n = 20, stage = 4, quest = "Components of Importance", npc = "Bodley",
    items = { { name = "relic1", count = 1, kind = "quest" } },
    text = "Bring Bodley your class relic." },
  { n = 21, stage = 4, quest = "The Left Piece of Lord Valthalak's Amulet", npc = "Bodley", boss = 1,
    items = { { name = "Left Piece of Lord Valthalak's Amulet", count = 1, kind = "quest" } },
    text = "Summon your class boss with the brazier and loot the left piece." },
  { n = 22, stage = 4, quest = "I See Alcaz Island In Your Future...", npc = "Bodley",
    where = "Alcaz Island, Dustwallow Marsh",
    items = { { name = "Bloodkelp", count = 20, kind = "quest", src = "Strashaz naga on Alcaz Island (elite)" } },
    text = "Collect 20 Bloodkelp on Alcaz Island. The naga are elite: bring a friend." },
  { n = 23, stage = 4, quest = "More Components of Importance", npc = "Bodley",
    items = { { name = "relic2", count = 1, kind = "quest" } },
    text = "Bring Bodley your second class relic." },
  { n = 24, stage = 4, quest = "The Right Piece of Lord Valthalak's Amulet", npc = "Bodley", boss = 2,
    items = { { name = "Right Piece of Lord Valthalak's Amulet", count = 1, kind = "quest" } },
    text = "Summon your second class boss and loot the right piece." },
  { n = 25, stage = 4, quest = "Final Preparations", npc = "Bodley", dungeon = { "Lower Blackrock Spire" },
    items = { { name = "Flask of Supreme Power", count = 1, kind = "ah" },
              { name = "Blackrock Bracer", count = 40, kind = "quest", src = "elite orcs in Blackrock Spire" } },
    text = "Bring a Flask of Supreme Power and 40 Blackrock Bracers." },
  { n = 26, stage = 4, quest = "Mea Culpa, Lord Valthalak", npc = "Spirit of Lord Valthalak", dungeon = { "Upper Blackrock Spire" },
    needs = { "Seal of Ascension" },
    text = "Summon Lord Valthalak in Upper Blackrock Spire, kill him and use his amulet on the corpse.",
    check = "Do not leave the instance before you talk to the spirit again." },
  { n = 27, stage = 4, quest = "Return to Bodley", npc = "Bodley",
    text = "Return to Bodley for the Brazier of Invocation." },
  { n = 28, stage = 4, quest = "Back to the Beginning", npc = "faction",
    text = "Report to the start NPC." },
  { n = 29, stage = 4, quest = "Saving the Best for Last", npc = "faction", turnIn = 4,
    text = "Turn in your Tier 0 helm and chest. This also completes a Legacy challenge." },
}

H.START_NPC = {
  Alliance = "Deliana, High Seat, Ironforge (43.6, 52.0)",
  Horde = "Mokvar, Grommash Hold, Orgrimmar (35.0, 37.9)",
}
H.MIN_LEVEL = 58
