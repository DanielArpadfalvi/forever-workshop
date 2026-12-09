-- Pactbook data: the warlock's class spells that come from quests, and the Dreadsteed of Xoroth chain.
-- Quest and item IDs are the classic ones (Wowhead classic, warcraft.wiki.gg). Forever may have changed counts:
-- whenever a chain quest is in your quest log, its live objective counts replace the numbers below.
Pactbook = {}
local P = Pactbook

-- Class spells that are learned through a quest (or the trainer) at a given level, checked by spell ID.
P.MILESTONES = {
  { key = "imp",       spell = 688,   name = "Summon Imp",        level = 1,  how = "your first warlock trainer" },
  { key = "void",      spell = 697,   name = "Summon Voidwalker", level = 10, how = "class quest: ask your warlock trainer" },
  { key = "succubus",  spell = 712,   name = "Summon Succubus",   level = 20, how = "class quest: ask your warlock trainer" },
  { key = "felhunter", spell = 691,   name = "Summon Felhunter",  level = 30, how = "class quest: ask your warlock trainer" },
  { key = "felsteed",  spell = 5784,  name = "Summon Felsteed",   level = 40, how = "your warlock trainer (riding mount)" },
  { key = "inferno",   spell = 1122,  name = "Inferno",           level = 50, how = "class quest: ask your warlock trainer" },
  { key = "doom",      spell = 18540, name = "Ritual of Doom",    level = 60, how = "class quest: ask your warlock trainer" },
  { key = "dread",     spell = 23161, name = "Summon Dreadsteed", level = 60, how = "the Dreadsteed chain below (/pact)" },
}
P.DREAD_SPELL = 23161
P.MIN_LEVEL = 58

-- Items. kit = bought from Gorzeeki for the final ritual, not used up: one set per group is enough.
P.ITEM = {
  blood     = { id = 18590, name = "Raging Beast's Blood" },
  potion    = { id = 18802, name = "Shadowy Potion" },
  heart     = { id = 18719, name = "The Traitor's Heart" },
  stardust  = { id = 18687, name = "Xorothian Stardust" },
  elixir    = { id = 9264,  name = "Elixir of Shadow Power" },
  shard     = { id = 14344, name = "Large Brilliant Shard" },
  ore       = { id = 11370, name = "Dark Iron Ore" },
  scale     = { id = 15416, name = "Black Dragonscale" },
  arcanite  = { id = 12360, name = "Arcanite Bar" },
  impjar    = { id = 18688, name = "Imp in a Jar" },
  jar       = { id = 18663, name = "J'eevee's Jar", kit = true },
  lodestone = { id = 18629, name = "Black Lodestone", kit = true },
  glyphs    = { id = 18670, name = "Xorothian Glyphs", kit = true },
  soulshard = { id = 6265,  name = "Soul Shard" },
  crescent  = { id = 18249, name = "Crescent Key" },
}
P.KIT = { "jar", "lodestone", "glyphs" }
P.RITUAL_SHARDS = 15

-- The chain. need = items handed in (farmed or crafted); buy = bought on the way (gold in copper).
-- after = quest IDs that must be done first. group = needs a 5-player group.
P.STEPS = {
  { id = 7562, name = "Mor'zul Bloodbringer", where = "Burning Steppes, by the Altar of Storms",
    todo = "Your demon trainer sends you to Mor'zul Bloodbringer in the Burning Steppes.", after = {} },
  { id = 7563, name = "Rage of Blood", where = "Winterspring (owlbeasts)",
    todo = "Collect Raging Beast's Blood from owlbeasts in Winterspring.", after = { 7562 },
    need = { { "blood", 30 } } },
  { id = 7564, name = "Wildeyes", where = "Burning Steppes, Gorzeeki Wildeyes",
    todo = "Bring the Case of Blood to Gorzeeki Wildeyes, just west of the Altar of Storms.", after = { 7563 } },
  { id = 7623, name = "Lord Banehollow", where = "Felwood, Shadow Hold in Jaedenar",
    todo = "Buy Shadowy Potions from Gorzeeki, drink one outside Shadow Hold and speak to Lord Banehollow.", after = { 7564 },
    buy = { { "potion", 60000, "3 Shadowy Potions from Gorzeeki" } } },
  { id = 7624, name = "Ulathek the Traitor", where = "Felwood, Shadow Hold",
    todo = "Kill Ulathek (four guards) in a side room of Shadow Hold and bring his heart to Banehollow.", after = { 7623 } },
  { id = 7625, name = "Xorothian Stardust", where = "Shadow Hold, then Burning Steppes",
    todo = "Buy Xorothian Stardust from Ur'dan and bring it to Gorzeeki.", after = { 7624 },
    buy = { { "stardust", 1500000, "Xorothian Stardust from Ur'dan" } } },
  { id = 7626, name = "Bell of Dethmoora", where = "Burning Steppes, Gorzeeki",
    todo = "Hand Gorzeeki the Elixirs of Shadow Power (alchemy).", after = { 7564 },
    need = { { "elixir", 10 } } },
  { id = 7627, name = "Wheel of the Black March", where = "Burning Steppes, Gorzeeki",
    todo = "Hand Gorzeeki the Large Brilliant Shards and Dark Iron Ore.", after = { 7564 },
    need = { { "shard", 6 }, { "ore", 25 } } },
  { id = 7628, name = "Doomsday Candle", where = "Burning Steppes, Gorzeeki",
    todo = "Hand Gorzeeki the Black Dragonscales (skinned from black dragonkin).", after = { 7564 },
    need = { { "scale", 35 } } },
  { id = 7630, name = "Arcanite", where = "Burning Steppes, Gorzeeki",
    todo = "Hand Gorzeeki the Arcanite Bars; he makes the Black Lodestone.", after = { 7626, 7627, 7628 },
    need = { { "arcanite", 3 } } },
  { id = 7629, name = "Imp Delivery", where = "Scholomance, Ras Frostwhisper's lab", group = true,
    todo = "Take a group to Scholomance and use the Imp in a Jar at an alchemy table in Ras Frostwhisper's lab; bring the jar back to Gorzeeki.",
    after = { 7625, 7630 } },
  { id = 7631, name = "Dreadsteed of Xoroth", where = "Dire Maul West, Pedestal of Immol'thar", group = true, final = true,
    todo = "Read Mor'zul's Instructions. In Dire Maul West kill Immol'thar, release J'eevee from the jar, keep the Bell, Wheel and Candle going, then use the Glyphs and defeat the Dreadsteed and Lord Hel'nurath.",
    after = { 7629 },
    buy = { { "jar", 1500000, "J'eevee's Jar" }, { "lodestone", 500000, "Black Lodestone" }, { "glyphs", 500000, "Xorothian Glyphs" } } },
}

-- NPCs that are part of the chain: talking to them can open the window (/pact auto off).
P.NPCS = { ["Gorzeeki Wildeyes"] = true, ["Mor'zul Bloodbringer"] = true, ["Lord Banehollow"] = true, ["Ur'dan"] = true }
