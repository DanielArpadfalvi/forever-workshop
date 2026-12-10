# Fitwise: does your conditional gear fit this fight?

**Before a pull, Fitwise tells you which piece in your bags works against your target (creature type, player race or zone, read from the item itself) and which worn piece's bonus does nothing here. It also logs what you actually fight and shows which conditional pieces never fit, so they can go to the bank, and which bank pieces you keep needing.**

Players say the new WoW: Forever raids are full of conditional gear: bonuses that only work against one creature type, in one place, or (one shield) in one season. On December 10 a forum thread asked Blizzard to stop. The complaint was that these pieces are useless most of the time, nobody can keep track of them, and they get vendored for lack of bag space. Fitwise does the bookkeeping for you.

## What it does
- **Finds the condition on the item.** A green effect line (Equip, Chance on hit, an enchant or an active set bonus) that names a creature type (Undead, Demon, Beast, Dragonkin...), a race ("against Dwarf players") or a zone or dungeon ("while in Mount Hyjal") is a condition. Creature types and races come from the game's own lists. A creature or race name counts only next to a targeting word such as "against", "when fighting" or "damage done to", so spell names like Shackle Undead are not mistaken for conditions; those targeting words are English, so on other clients creature and race conditions are not read yet. Zone and dungeon names come from the map and work in any language. "Use:" lines are skipped because they summon or teleport ("Summons a Mechanical Dragonling" is not an anti-Mechanical item). A line that names both a creature and a place ("Undead in Eastern Plaguelands") fits only when both hold. A condition Fitwise can't check, such as a season, is listed as "not checked", never as fitting.
- **A small notice before the pull.** When you target something you can attack, out of combat, it lists the bag pieces that fit this target here and the worn pieces whose bonus does nothing against it (the piece's other stats still count). Pieces you can't use yet (red text on the tooltip) are left out. Close the notice and it stays away for that target for 30 minutes.
- **Item tooltips.** "Fitwise: vs Undead - fits right now", plus how often the piece fitted your recent fights.
- **A fight log.** When a fight starts, Fitwise notes your target's type and race and where you are. That is all it records: no combat data. If the target can't be read, or you pulled with no target or a friendly one, the fight counts as "type unknown" and doesn't count for or against creature-type and race pieces. Zone pieces still count it, because where you were is known.
- **Verdicts over 14 days (`/fitwise`).** "Bank it": a bag piece that fitted none of at least 10 fights. "Fetch it": a bank piece that fitted a quarter or more of your fights. "Rarely": a worn piece that seldom fits. Under 3 fights you see "not enough data yet". The bank is read when you open it, and the window shows that it is the list from your last visit.

## Commands
`/fitwise` window · `/fitwise check` (the notice in chat) · `/fitwise audit` (the verdicts in chat) · `/fitwise ignore <item link>` · `/fitwise unignore <item link>` · `/fitwise ignore clear` · `/fitwise notice on|off` · `/fitwise bar on|off` · `/fitwise chat on|off` · `/fitwise tooltip on|off` · `/fitwise scan` · `/fitwise forget` (asks first) · `/fitwise status` · `/fitwise off` / `/fitwise on` · `/fitwise help` (also `/fit` when no other addon uses it)

## Good to know
- Fitwise only reads. It never equips, moves, sells or deletes anything. Use your gear-set addon for the swap.
- Nothing happens in combat: the notice and the window step aside, and the notice comes back after the fight if it still applies. It stays quiet for 10 seconds after login and loading screens. Every window has a close X and closes with Esc. `/fitwise off` pauses it on this character (no notices, no tooltip lines, no fight log).
- An item that is still loading counts as "unknown", never as "no condition". A bag or bank read that fails keeps the last good list.
- It uses no combat log and no combat stats, and it sends and posts nothing. The fight log stays on your computer (the last 28 days, at most 1500 fights).
- Tested with 270+ automated checks. Free and open source (MIT).
