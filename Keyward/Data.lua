-- Keyward data: dungeon and raid access in WoW: Forever.
-- Compiled 2026-12-08 from Conquest Capped ("Instance Access: Attunements & Dungeon Keys", updated 2 Dec 2026)
-- and TK Gaming (raids guide, 3 Dec 2026). Items are matched by name, so a changed item ID does not break
-- anything. Where sources are unsure, the entry carries a "check" note shown in game.

local K = {}
_G.Keyward = K

-- need: "one"  = one player with it opens the way for the whole group
--       "each" = every player needs their own
--       "nice" = not required; saves time or opens an optional part
-- pick: a Rogue with enough Lockpicking can open it instead. bomb: an Engineer's Seaforium Charge can.
K.INSTANCES = {
  { key = "gnomer", name = "Gnomeregan", short = "Gnomer", zone = { "Gnomeregan" }, level = "29-38",
    items = { "Workshop Key" }, need = "nice",
    what = "the back door to the Engineering Labs",
    src = "Drops from Electrocutioner 6000 in the Launch Bay. Keep it." },
  { key = "sm", name = "Scarlet Monastery", short = "SM", zone = { "Scarlet Monastery" }, level = "28-45",
    items = { "Scarlet Key" }, need = "one", pick = true,
    what = "the Armory and Cathedral doors",
    src = "Doan's Strongbox at the end of the Library. Everyone in the group can loot one." },
  { key = "dalaran", name = "City of Dalaran", short = "Dalaran", zone = { "City of Dalaran", "Dalaran" }, level = "24-35",
    items = { "Dalaran Sewer Key" }, need = "one", chain = "dalaran",
    what = "the sewer gate",
    src = "Added to your keyring when you accept Heart of Disruption. Abandoning that quest removes it.",
    check = "New in Forever. The key's name comes from datamining; Keyward also counts the quest itself." },
  { key = "zf", name = "Zul'Farrak", short = "ZF", zone = { "Zul'Farrak" }, level = "44-54",
    items = { "Mallet of Zul'Farrak" }, need = "nice",
    what = "summons Gahz'rilla",
    src = "Get the Sacred Mallet from Qiaga the Keeper (Altar of Zul, The Hinterlands) and use it on the altar atop Jintha'Alor." },
  { key = "mara", name = "Maraudon", short = "Mara", zone = { "Maraudon" }, level = "46-55",
    items = { "Scepter of Celebras" }, need = "nice", chain = "mara",
    what = "a portal from the entrance to Earth Song Falls",
    src = "Legends of Maraudon, then The Scepter of Celebras: free Celebras the Redeemed and he forges it." },
  { key = "brd", name = "Blackrock Depths", short = "BRD", zone = { "Blackrock Depths" }, level = "52-60",
    items = { "Shadowforge Key", "Prison Cell Key" }, need = "nice", pick = true, chain = "brd",
    what = "the Shadowforge doors (Shadowforge Key) and the Detention Block cells (Prison Cell Key)",
    src = "Shadowforge Key: Dark Iron Legacy (Franclorn Forgewright on the Molten Span). Prison Cell Key: High Interrogator Gerstahn, about half the time." },
  { key = "ubrs", name = "Upper Blackrock Spire", short = "UBRS", zone = { "Blackrock Spire" }, level = "58-60",
    items = { "Seal of Ascension" }, need = "one", chain = "ubrs",
    what = "the door to Upper Blackrock Spire",
    src = "Vaelan near the Lower Blackrock Spire entrance: three gemstones (Omokk, Voone, Wyrmthalak), then Emberstrife in the Wyrmbog.",
    check = "Sources disagree on whether Forever's door still asks for the Seal. Bring one to be safe." },
  { key = "dm", name = "Dire Maul (West and North)", short = "DM", zone = { "Dire Maul" }, level = "58-60",
    items = { "Crescent Key" }, need = "one", pick = true,
    what = "the West and North wings",
    src = "Drops from Pusillin, the imp in Dire Maul East who runs when you talk to him." },
  { key = "scholo", name = "Scholomance", short = "Scholo", zone = { "Scholomance" }, level = "58-60",
    items = { "Skeleton Key" }, need = "one", pick = true, bomb = true, chain = "scholo",
    what = "the front gate",
    src = "The Key to Scholomance chain at Chillwind Camp (Alliance) or the Bulwark (Horde), Western Plaguelands. The last quest needs level 55." },
  { key = "strat", name = "Stratholme (service entrance)", short = "Strat", zone = { "Stratholme" }, level = "58-60",
    items = { "Key to the City" }, need = "nice",
    what = "the service entrance to the Undead side",
    src = "Drops from Magistrate Barthilas on the Live side." },
  { key = "ony", name = "Onyxia's Lair", short = "Ony", zone = { "Onyxia's Lair" }, level = "60",
    items = { "Drakefire Amulet" }, need = "each", chain = "ony", raid = true,
    what = "the raid itself (in your bags is enough)",
    src = "The Drakefire Amulet chain: Helendis Riverhorn in the Burning Steppes (Alliance) or Warlord Goretooth in Kargath (Horde).",
    check = "Per character, not account-wide at launch." },
  { key = "barrow", name = "The Barrow Deeps (Vord'anaar Prison)", short = "Barrow", zone = { "The Barrow Deeps", "Barrow Deeps" }, level = "60",
    items = { "Brooch of the Wardens" }, need = "one", raid = true,
    what = "the last three bosses",
    src = "Reforged from fragments the first five bosses drop; needs reputation with The Watchers.",
    check = "The Watchers standing and whether one brooch opens the door for everyone are not confirmed." },
}

-- Quest chains in order. Names are matched in the quest log; an id, where given, is a Classic or Forever quest ID
-- that is checked with IsQuestFlaggedCompleted. Completing the last step (or owning the item) means done.
K.CHAINS = {
  dalaran = {
    name = "Dalaran sewer key",
    Alliance = { { "An Alarming Request", 92432 }, { "Heart of Disruption", 92458 } },
    Horde = { { "Key to the City", 93680 }, { "Heart of Disruption", 96984 } },
    holds = "Heart of Disruption", -- the key exists only while this quest is in your log
    check = "Horde steps before Heart of Disruption come from Magus Wordeen Voidglare in Tarren Mill; the guide lists them unclearly.",
  },
  mara = { name = "Scepter of Celebras", both = { { "Legends of Maraudon", 7044 }, { "The Scepter of Celebras", 7046 } } },
  brd = { name = "Shadowforge Key", both = { { "Dark Iron Legacy", 3802 } } },
  ubrs = {
    name = "Seal of Ascension",
    both = { { "Seal of Ascension", 4742 }, { "Seal of Ascension", 4743 } },
  },
  scholo = {
    name = "Skeleton Key",
    Alliance = { { "The Key to Scholomance", 5505 } },
    Horde = { { "The Key to Scholomance", 5511 } },
  },
  ony = {
    name = "Drakefire Amulet",
    -- Quest IDs checked against Wowhead Classic (December 2026). The six "The True Masters" steps share a
    -- title, so only their IDs tell them apart.
    Alliance = {
      { "Dragonkin Menace", 4182 }, { "The True Masters", 4183 }, { "The True Masters", 4184 }, { "The True Masters", 4185 },
      { "The True Masters", 4186 }, { "The True Masters", 4223 }, { "The True Masters", 4224 },
      { "Marshal Windsor", 4241 }, { "Abandoned Hope", 4242 }, { "A Crumpled Up Note", 4264 }, { "A Shred of Hope", 4282 },
      { "Jail Break!", 4322 }, { "Stormwind Rendezvous", 6402 }, { "The Great Masquerade", 6403 },
      { "The Dragon's Eye", 6501 }, { "Drakefire Amulet", 6502 },
    },
    -- 0.1.6: the chain starts with Warlord's Command and Eitrigg's Wisdom ("Blood and Thunder" is not part of it).
    Horde = {
      { "Warlord's Command", 4903 }, { "Eitrigg's Wisdom", 4941 }, { "For The Horde!", 4974 }, { "What the Wind Carries", 6566 },
      { "The Champion of the Horde", 6567 }, { "The Testament of Rexxar", 6568 }, { "Oculus Illusions", 6569 },
      { "Emberstrife", 6570 }, { "The Test of Skulls, Scryer", 6582 }, { "The Test of Skulls, Somnus", 6583 },
      { "The Test of Skulls, Chronalis", 6584 }, { "The Test of Skulls, Axtroz", 6585 }, { "Ascension...", 6601 },
      { "Blood of the Black Dragon Champion", 6602 },
    },
    check = "Guides disagree on whether the Alliance amulet comes straight from the last quest or from Haleh in Winterspring.",
  },
}

-- Item names Keyward treats as access items even when they are not in an instance row.
K.EXTRA_KEYS = { "Krol'dok Compound Key", "Krol'dok Ogre Key", "Azsharan Key" }
