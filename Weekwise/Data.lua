-- Weekwise data: the repeatable chores of WoW: Forever, a few one-time quests, the In Demand variants,
-- Craftsman's Writs, raids and timed events.
-- From public Forever guides (December 2026). Quests the game marks daily or weekly are learned on their own,
-- so a chore missing here still shows up after you turn it in once.
Weekwise = {}
local W = Weekwise

-- match: Lua pattern tried against quest titles (lower case).
-- period: "daily", "weekly" or "once" (a one-time quest: done for good once turned in).
W.CHORES = {
  { key = "indemand", name = "In Demand", match = "^in demand", period = "weekly", level = 60,
    npc = "Pix Xizzix", where = "Booty Bay (28.4, 75.8)", reward = "Undermine Satchel worth 10 to 100 gold",
    note = "Once per character. The quest and its items leave your log at the weekly reset.", lost = true },
  { key = "honor", name = "Field of Honor", match = "^field of honor", period = "weekly", level = 60,
    npc = "Wizzik Dustfizz", where = "Gadgetzan", reward = "Honor and Rank Points" },
  -- Added by the December 8, 2026 hotfix. Givers per the notes: Dokimi and Marcy Baker.
  { key = "hired", name = "You're Hired!", match = "^you're hired", period = "once", level = 1,
    npc = "Dokimi or Marcy Baker", reward = "3000 reputation, 25 Merchant's Favor, a Sealed Journeyman Writ",
    note = "After Shipping Label: turn in 3 more stocked Waylaid Crates." },
  { key = "deliveries", name = "Special Deliveries", match = "^special deliveries", period = "once", level = 1,
    npc = "Dokimi or Marcy Baker", reward = "4000 reputation, 30 Merchant's Favor, a Sealed Writ of your choice",
    note = "After You're Hired!: fulfil 3 Craftsman's Writs. Writs fulfilled since the hotfix count, even before you take it." },
}

-- Craftsman's Writs: one-time quests since the December 8, 2026 hotfix (were daily). Each writ is its own
-- quest, so there is no daily limit any more; Weekwise only counts the writs it sees you turn in.
W.WRIT = {
  match = "^craftsman's writ",
  note = "Craftsman's Writs are one-time quests since the December 8, 2026 hotfix (were daily): no daily limit. " ..
    "Special Deliveries counts writs fulfilled since the hotfix; the game's own count wins over Weekwise's.",
}

-- In Demand rotates between these. words: found in the quest title or objectives (lower case).
W.VARIANTS = {
  { key = "elven", name = "Ancient Elven Curiosities", words = { "elven", "curiosit" },
    dungeons = { "Dire Maul East", "Dire Maul West", "Dire Maul North" },
    keys = "Dire Maul West and North need the Crescent Key (from Pusillin in Dire Maul East) or a Rogue." },
  { key = "blackrock", name = "Blackrock Legal Records", words = { "blackrock", "legal record" },
    dungeons = { "Lower Blackrock Spire", "Upper Blackrock Spire", "Blackrock Depths" },
    keys = "Upper Blackrock Spire needs the Seal of Ascension; Blackrock Depths' inner doors need the Shadowforge Key." },
  { key = "plague", name = "Plague Records", words = { "plague record" },
    dungeons = { "Scholomance", "Stratholme" },
    keys = "Scholomance needs the Skeleton Key; Stratholme's back gate needs the Key to the City." },
  { key = "titan", name = "Titan Relics", words = { "titan" },
    dungeons = { "Sunken Temple", "Blackmaw Hold", "Shaper's Terrace" } },
}

-- Raids with a weekly lockout on Forever (from December 9, 2026).
W.RAIDS = {
  { name = "Barrow Deeps", size = 10 },
  { name = "Hyjal Summit", size = 20 },
  { name = "Onyxia's Lair", size = 40 },
}

-- Timed events in realm time. weekday: 1 = Sunday. every: minutes between occurrences from midnight.
W.EVENTS = {
  { key = "fishing", name = "Stranglethorn Fishing Extravaganza", weekday = 1, hour = 14, length = 120,
    where = "Riggle Bassbait, Booty Bay" },
  { key = "arena", name = "Gurubashi Arena chest", every = 180, length = 15,
    where = "Gurubashi Arena, Stranglethorn Vale (Short John Mithril)" },
}

W.CHECK = "From public Forever guides (December 2026). The quest giver in game always wins."
