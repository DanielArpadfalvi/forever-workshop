-- Snagwise data: known snags of WoW: Forever, as of December 9, 2026.
-- Each entry is a problem players keep walking into, with where it comes from and how sure it is:
--   src "blizzard"  Blizzard's own "Known Issues - WoW Forever" thread (updated Nov 5, 2026)
--   src "support"   players quote a Customer Support reply that confirms it
--   src "afterfix"  Blizzard's hotfix notes say it was fixed (fixed = date), players still report it afterwards
--   src "reports"   player reports on the official forum only (not confirmed by Blizzard)
-- n: posts in the forum threads, last: date of the latest report, threads: forum topic numbers (us.forums.blizzard.com).
-- wa: what players say helps; waSrc "players" means reported by players and not confirmed, "blizzard" from Blizzard.
-- who (when it concerns a character):
--   filters  class = { tokens }, faction, minLevel
--   reasons  zones = { English names }, inst = { instance IDs }, quests = { titles }, questIDs = { ids },
--            items = { English names }, prof = { name = min rank }, live = live check key
--   notify   on = { "trainer" | "bank" | "merchant" }, npcs = { vendor names } for the one line in chat
-- An entry without who concerns everyone.
Snagwise = Snagwise or {}
local F = Snagwise
F.DATA_DATE = "2026-12-09"
F.DATA_AT = 1796774400            -- 2026-12-09 00:00 UTC
F.FORUM = "https://us.forums.blizzard.com/en/wow/t/"

F.CATS = { "dungeon", "quest", "class", "item", "world", "service" }
F.CAT_TITLES = { dungeon = "Dungeons", quest = "Quests", class = "Classes", item = "Items and professions",
  world = "World and interface", service = "Account and services" }

F.ENTRIES = {
  -- Dungeons ---------------------------------------------------------------------------------------------------------
  { id = "rfk_cauldron", cat = "dungeon", title = "Razorfen Kraul: the cauldron near Roogug traps you",
    src = "blizzard", last = "2026-11-05", n = 1, threads = { 2402363 },
    text = "There is a cauldron near Roogug that players can fall into and get stuck in.",
    wa = "Stay clear of it. Blizzard's note gives no way out; a hearthstone is the usual escape from a dungeon.", waSrc = "none",
    who = { zones = { "Razorfen Kraul" }, inst = { 47 } } },
  { id = "strat_gates", cat = "dungeon", title = "Stratholme: gates near Baron Rivendare stay shut after a wipe or a kill",
    src = "afterfix", fixed = "2026-12-03", last = "2026-12-09", n = 26, threads = { 2440661, 2420647 },
    text = "Hotfixes on Dec 1 and Dec 3 say the gates now open when the Baron leaves combat, dies or resets. "
      .. "Players still report being locked out after a wipe, or locked in after a kill (Dec 4-9).",
    wa = "Players do the live side first so they never need the gate after the Baron, and leave the group "
      .. "(you are moved out of the instance) when it stays shut.", waSrc = "players",
    who = { zones = { "Stratholme" }, inst = { 329 } } },
  { id = "ubrs_column", cat = "dungeon", title = "Upper Blackrock Spire: a missing column traps you in a box",
    src = "reports", last = "2026-12-04", n = 4, threads = { 2434550, 2430564 },
    text = "Past the Rend Blackhand encounter, a column is missing to the right of the ramp up to Nefarian's "
      .. "balcony. Walking into the gap traps you; one report says a whole raid got stuck there.",
    wa = "Do not walk into the gap. A hearthstone, leaving the group or a summon gets you out.", waSrc = "players",
    who = { zones = { "Blackrock Spire" }, inst = { 229 } } },
  { id = "dalaran_boss", cat = "dungeon", title = "City of Dalaran: the last boss leaves if the group is slow",
    src = "reports", last = "2026-12-06", n = 1, threads = { 2441253 },
    text = "The final boss is reported to despawn if the whole party does not enter his room and engage quickly. "
      .. "One group also saw Modera stall and never open the portal to him.",
    wa = "Players go in together and pull at once.", waSrc = "players",
    who = { zones = { "City of Dalaran" } } },
  { id = "dalaran_lever", cat = "dungeon", title = "City of Dalaran: the sewer lever does not open the grate",
    src = "afterfix", fixed = "2026-12-01", last = "2026-12-09", n = 3, threads = { 2414242 },
    text = "Blizzard fixed the lever on Dec 1; a Dec 9 report says it still moves without opening the grate.",
    wa = "Players waited for someone to open it from the other side with a key, or logged out to leave.", waSrc = "players",
    who = { zones = { "City of Dalaran" } } },
  { id = "immolthar", cat = "dungeon", title = "Dire Maul: Immol'thar may not come back after a wipe",
    src = "afterfix", fixed = "2026-12-01", last = "2026-12-08", n = 5, threads = { 2436912 },
    text = "Blizzard fixed his respawn on Dec 1; groups report on Dec 3-8 that he still did not respawn after a wipe.",
    who = { zones = { "Dire Maul" }, inst = { 429 } } },
  { id = "scholo_charger", cat = "dungeon", title = "Scholomance: the paladin mount event sends every wave at once",
    src = "reports", last = "2026-12-09", n = 8, threads = { 2432344 },
    text = "Groups report the waves of the paladin charger event spawning nearly all at once, and the room "
      .. "locking them out after a failure (one reply says the lock-out is how the event always worked).",
    who = { class = { "PALADIN" }, zones = { "Scholomance" }, inst = { 289 } } },
  { id = "rfd_escort", cat = "dungeon", title = "Razorfen Downs: the escort only counts for those who got the prompt",
    src = "reports", last = "2026-12-09", n = 8, threads = { 2443833 },
    text = "Players lose the escort when someone starts it before the others have the quest.",
    wa = "Everyone turns in the first quest, then one player accepts the escort so the others get the prompt, "
      .. "and nobody starts it until all have accepted.", waSrc = "players",
    who = { zones = { "Razorfen Downs" }, inst = { 129 }, quests = { "Extinguishing the Idol", "Scourge of the Downs" } } },

  -- Quests -------------------------------------------------------------------------------------------------------------
  { id = "call_of_water", cat = "quest", title = "Shaman \"Call of Water\": an abandoned quest may not come back",
    src = "reports", last = "2026-12-07", n = 5, threads = { 2407937 },
    text = "A shaman abandoned it after the water spirit did not appear and could not pick it up again from the trainer or the quest NPCs they tried.",
    wa = "Do not abandon it.", waSrc = "players",
    who = { class = { "SHAMAN" }, minLevel = 20, quests = { "Call of Water" } } },
  { id = "mending_comms", cat = "quest", title = "\"Mending Communications\": a destroyed quest item blocks the quest",
    src = "reports", last = "2026-12-04", n = 4, threads = { 2431809 },
    text = "Players who deleted its quest item cannot start the quest again at Sebelia in Mount Hyjal; a ticket was "
      .. "answered with item restoration.",
    wa = "Keep the quest item until the quest is done.", waSrc = "none",
    who = { quests = { "Mending Communications" } } },
  { id = "druid_aquatic", cat = "quest", title = "Druid aquatic form chain: the next step may not show up",
    src = "reports", last = "2026-12-07", n = 18, threads = { 2405352, 2406775 },
    text = "Druids report being stuck between steps of the level 16 chain, or after abandoning it by accident.",
    wa = "Do not abandon it. One player found the missing steps at the druid trainer in Darnassus; for another "
      .. "the quest came back about two days later.", waSrc = "players",
    who = { class = { "DRUID" }, minLevel = 16, quests = { "Trial of the Lake", "A Lesson to Learn", "Aquatic Form",
      "Trial of the Sea Lion" } } },
  { id = "shared_fury", cat = "quest", title = "\"Shared Fury\": hardly any Xavian Betrayers",
    src = "reports", last = "2026-12-04", n = 10, threads = { 2407393 },
    text = "Players report finding almost no Xavian Betrayers for this Forever quest in Ashenvale.",
    who = { faction = "Alliance", quests = { "Shared Fury" } } },
  { id = "sleeper", cat = "quest", title = "\"The Sleeper Has Awakened\": the escort ends on the Darkshore road",
    src = "reports", last = "2026-12-01", n = 5, threads = { 2404241 },
    text = "The escort used to fail at the Ashenvale border. Later reports say it now ends midway on the Darkshore road.",
    wa = "Stop at the marked spot on the road instead of walking on into Ashenvale.", waSrc = "players",
    who = { quests = { "The Sleeper Has Awakened" } } },
  { id = "return_king", cat = "quest", title = "\"The Return of the King?\": Jaina may stay silent",
    src = "afterfix", fixed = "2026-12-01", last = "2026-12-04", n = 11, threads = { 2420088 },
    text = "Fixed on Dec 1 according to the hotfix notes; one player still saw it on Dec 4.",
    wa = "For that player, changing layers made Jaina talk.", waSrc = "players",
    who = { quests = { "The Return of the King?" } } },
  { id = "taste_sea", cat = "quest", title = "\"A Taste of the Sea\": the stew recipe is not always taught",
    src = "reports", last = "2026-12-06", n = 4, threads = { 2428592 },
    text = "Players finished it without learning Briny Seafood Stew, its only source; one of them had the quest shared by the group.",
    who = { quests = { "A Taste of the Sea" }, questIDs = { 95121 } } },
  { id = "ravenholdt", cat = "quest", title = "Rogue \"The Manor, Ravenholdt\": most trainers do not give the letter",
    src = "reports", last = "2026-12-07", n = 69, threads = { 2408595, 2411678 },
    text = "\"May I have it, please\" at most rogue trainers gives no Elegant Letter. Blizzard's Nov 17 hotfix: Mathias "
      .. "Shaw in SI:7 now gives it; players confirm that works.",
    wa = "Alliance: Mathias Shaw in Stormwind (Blizzard). Horde: players report only Shenthul in Orgrimmar gives it.",
    waSrc = "players",
    who = { class = { "ROGUE" }, minLevel = 24, on = { "trainer" } } },
  { id = "eluviana", cat = "quest", title = "\"Eluvi'ana\": a destroyed Ancient Skyborne Blade cannot be got back",
    src = "reports", last = "2026-12-09", n = 7, threads = { 2424358 },
    text = "The Ancient Sword cannot be looted again, item restoration does not list the blade, and GMs could not help.",
    wa = "Never destroy the blade.", waSrc = "players",
    who = { quests = { "Eluvi'ana" }, items = { "Ancient Skyborne Blade" } } },
  { id = "vorsha", cat = "quest", title = "\"Vorsha the Lasher\" is listed as switched off",
    src = "blizzard", last = "2026-11-05", n = 1, threads = { 2402363 },
    text = "Blizzard's known issues (Nov 5) say this Ashenvale quest is disabled until a crash is fixed. A Nov 6 hotfix "
      .. "resolved an issue with the quest, so it may be back; the list was not updated since.",
    who = { faction = "Horde", zones = { "Ashenvale" }, quests = { "Vorsha the Lasher" } } },

  -- Classes --------------------------------------------------------------------------------------------------------------
  { id = "ghost_wolf_ww", cat = "class", title = "Shaman: Ghost Wolf cancels Water Walking",
    src = "reports", last = "2026-12-08", n = 32, threads = { 2413213, 2422688, 2412395, 2407189 },
    text = "Casting Ghost Wolf removes Water Walking, and casting Water Walking takes you out of Ghost Wolf. "
      .. "Some players say it worked this way in original classic too.",
    who = { class = { "SHAMAN" }, minLevel = 20 },
    tips = { spells = { ["Ghost Wolf"] = "players report it cancels Water Walking.",
      ["Water Walking"] = "players report Ghost Wolf cancels it." } } },
  { id = "evocation", cat = "class", title = "Mage: Evocation can fail right after conjuring",
    src = "reports", last = "2026-12-08", n = 4, threads = { 2431457 },
    text = "Evocation is reported to go on cooldown with no effect, mostly right after conjuring mana gems or food, "
      .. "or after Ice Barrier.",
    who = { class = { "MAGE" }, minLevel = 20 },
    tips = { spells = { ["Evocation"] = "players report it can fail right after conjuring or buffing." } } },
  { id = "consume_shadows", cat = "class", title = "Warlock: Consume Shadows sends the Voidwalker at your target",
    src = "reports", last = "2026-12-08", n = 18, threads = { 2405907 },
    text = "With a living enemy targeted out of combat, Consume Shadows makes the Voidwalker run in and attack.",
    wa = "Players use a macro: #showtooltip, then /cast [target=none] Consume Shadows", waSrc = "players",
    who = { class = { "WARLOCK" }, minLevel = 18 },
    tips = { spells = { ["Consume Shadows"] = "with an enemy targeted, players report the Voidwalker attacks it." } } },
  { id = "warrior_stance", cat = "class", title = "Warrior: you log in in Battle Stance",
    src = "reports", last = "2026-12-09", n = 8, threads = { 2418533, 2414127 },
    text = "Whatever stance you log out in, you are back in Battle Stance after login.",
    who = { class = { "WARRIOR" }, minLevel = 10, live = "stance" }, again = true },
  { id = "dual_spec", cat = "class", title = "Dual Specialization: paid, but it stays locked for some",
    src = "support", last = "2026-12-06", n = 40, threads = { 2406672, 2421765, 2429180 },
    text = "Some players paid 50 gold at their trainer and the second spec stayed locked. Players quote a Customer "
      .. "Support reply (Dec 4) that confirms it and says Support has no workaround or resolution yet.",
    wa = "Check that the second spec is really open before you leave the trainer, and keep the date for a ticket.",
    waSrc = "none",
    who = { minLevel = 10, on = { "trainer" } } },
  { id = "mount_vendor", cat = "class", title = "Paladin, Warlock: racial mounts need \"Learn to Ride\" done",
    src = "reports", last = "2026-12-06", n = 27, threads = { 2410381 },
    text = "Mount vendors will not sell to paladins and warlocks who learned riding through their class mount: "
      .. "the vendor wants the quest \"Learn to Ride\" finished. A Dec 8 hotfix fixed paladins and warlocks who did not "
      .. "learn Apprentice Riding from that mount; no report since says whether the vendors sell now.",
    who = { class = { "PALADIN", "WARLOCK" }, minLevel = 40, on = { "merchant" },
      npcs = { "Katie Hunter", "Veron Amberstill", "Milli Featherwhistle", "Lelanai", "Ogunaro Wolfrunner",
        "Zachariah Post", "Harb Clawhoof", "Zjolnir" } } },

  -- Items and professions --------------------------------------------------------------------------------------------------
  { id = "fishing_gear", cat = "item", title = "+Fishing gear does not add up",
    src = "reports", last = "2026-12-08", n = 19, threads = { 2423387, 2431563, 2426460 },
    text = "Players report that the +Fishing of fishing poles, Spearfisher's Waders and the gloves enchant often does "
      .. "not apply. One player says it adds up with ordinary lures but not with an Aquadynamic Fish Attractor.",
    wa = "Food and lures still add up, most players say.", waSrc = "players",
    who = { prof = { fishing = 1 }, items = { "Big Iron Fishing Pole", "Nat Pagle's Extreme Angler FC-5000",
      "Spearfisher's Waders", "Aquadynamic Fish Attractor" } },
    tips = { items = { ["Big Iron Fishing Pole"] = "players report its +Fishing often does not apply.",
      ["Nat Pagle's Extreme Angler FC-5000"] = "players report its +Fishing often does not apply.",
      ["Spearfisher's Waders"] = "players report its +Fishing often does not apply." } } },
  { id = "skinning_61", cat = "item", title = "Skinning: level 61-62 beasts may not be skinnable",
    src = "reports", last = "2026-12-09", n = 28, threads = { 2420615 },
    text = "Skinners with 300+ report that bosses like The Beast and Gyth could not be skinned. A Dec 9 report says it "
      .. "now works about two times out of three.",
    who = { prof = { skinning = 300 }, zones = { "Blackrock Spire", "Onyxia's Lair" }, inst = { 229, 249 } } },
  { id = "no_restore", cat = "item", title = "Forever-only items cannot be restored",
    src = "reports", last = "2026-12-07", n = 19, threads = { 2420800 },
    text = "Item restoration does not offer items that exist only in WoW: Forever; tickets did not get them back either.",
    wa = "Think twice before you destroy or sell a Forever-only item.", waSrc = "none" },
  { id = "bank_bag", cat = "item", title = "Bank: a bag in a bought slot will not swap",
    src = "reports", last = "2026-12-07", n = 12, threads = { 2414394 },
    text = "Players cannot replace or remove a bag in a purchased bank slot, even an empty one.",
    wa = "Empty the bank bag, turn off Combine Bags and restart the game; drag the new bag from your own bags, "
      .. "not from the bank.", waSrc = "players",
    who = { on = { "bank" } } },
  { id = "bank_pages", cat = "item", title = "Bank: the tabs show outside the window",
    src = "blizzard", last = "2026-11-05", n = 1, threads = { 2402363 },
    text = "Bank pages are displayed as pages, which puts the tabs outside the frame (known issue, Nov 5).",
    who = { on = { "bank" } } },

  -- World and interface ------------------------------------------------------------------------------------------------------
  { id = "tram", cat = "world", title = "Deeprun Tram: the loading screen can loop",
    src = "reports", last = "2026-12-08", n = 11, threads = { 2410468, 2405010 },
    text = "Entering or leaving the tram sometimes ends in a loading screen loop that needs the game to be closed "
      .. "by force, on PC and Mac.",
    wa = "Players take the flight path instead.", waSrc = "players",
    who = { zones = { "Deeprun Tram" }, inst = { 369 } } },
  { id = "tanaris_unstuck", cat = "world", title = "Southern Tanaris: the Stuck service puts you somewhere worse",
    src = "reports", last = "2026-12-09", n = 9, threads = { 2444966 },
    text = "The Stuck Character service can move you to the Caverns of Time portal, which is closed off and has no exit.",
    wa = "Use your hearthstone instead.", waSrc = "players",
    who = { zones = { "Tanaris" } } },
  { id = "sw_guards", cat = "world", title = "Stormwind: guards name the wrong transmog NPC",
    src = "blizzard", last = "2026-11-05", n = 1, threads = { 2402363 },
    text = "Guards send you to \"Fyrenz Stagazer\"; the NPC is Fyrenz Vishonar. The Stormwind Keep entrance may also "
      .. "flash (both known issues, Nov 5).",
    who = { zones = { "Stormwind City" } } },
  { id = "gamepad_delete", cat = "world", title = "Gamepad: deleting more than one rare or epic item errors",
    src = "blizzard", last = "2026-11-05", n = 1, threads = { 2402363 },
    text = "With a gamepad, deleting more than one rare or epic item may give an error (known issue, Nov 5).",
    who = { live = "gamepad" } },

  -- Account and services --------------------------------------------------------------------------------------------------------
  { id = "home_latency", cat = "service", title = "Early characters stuck on a far-away home server",
    src = "reports", last = "2026-12-09", n = 113, threads = { 2403261, 2442563, 2437695, 2441776 },
    text = "Characters made at launch or during name reservation can stay on a home server in the wrong region (high "
      .. "home latency, normal world latency), even after the account location is changed. Characters made later are "
      .. "mostly reported fine.",
    wa = "Players report Support says it cannot move them; most say new characters land in the right region.",
    waSrc = "players",
    who = { live = "latency" } },
}

-- Item and spell IDs for clients that do not show English names.
F.ITEM_IDS = { [6367] = "Big Iron Fishing Pole", [19022] = "Nat Pagle's Extreme Angler FC-5000",
  [6533] = "Aquadynamic Fish Attractor" }
F.SPELL_IDS = { [2645] = "Ghost Wolf", [546] = "Water Walking", [12051] = "Evocation", [17767] = "Consume Shadows" }
F.STANCES = { [2457] = "Battle Stance", [71] = "Defensive Stance", [2458] = "Berserker Stance" }
