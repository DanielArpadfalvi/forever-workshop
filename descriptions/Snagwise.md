# Snagwise: which known WoW: Forever bugs are waiting for you?

**Blizzard's "Known Issues" list for WoW: Forever was last updated on November 5. Since then, players keep walking into the same traps: a Stratholme gate that stays shut after the Baron, a quest item you must never destroy, a Stuck service that leaves you somewhere worse, and 50 gold paid for a second spec that stays locked. Snagwise is a dated, sourced list of these snags. It tells you about one quietly, before you walk into it.**

## What it does

Snagwise carries 33 known snags as of December 9, 2026. Each snag says what happens, what players say helps, and how sure it is:

- **Blizzard known issue**: listed in Blizzard's own Known Issues thread.
- **Confirmed by Customer Support, players say**: players quote a support reply that confirms it.
- **Still reported after a hotfix**: the hotfix notes say it was fixed, but players report it after that date.
- **Player reports**: posts on the official forum only, not confirmed by Blizzard.

Every snag also names its forum threads, the number of posts and the date of the latest report.

- **One quiet line in chat** when a snag concerns what you are doing right now:
  - entering a dungeon or zone (Stratholme, Upper Blackrock Spire, City of Dalaran, Tanaris, the Deeprun Tram and more);
  - being offered or taking a quest ("Mending Communications": keep the quest item);
  - opening a class trainer (Dual Specialization), a mount vendor (paladins and warlocks) or the bank.

  You get each line once per character. Lines never come during combat; they wait until it ends. They also never come in the first seconds after login, or within 3 seconds after you close a trade, bank, mail or vendor window.
- **For you.** The snags that concern this character, each with the reason: your class and level, a quest in your log, a completed quest, an item you carry or wear, a profession rank.
- **Here.** The snags of the zone or dungeon you are in. Dungeons are matched by instance ID as well as by name.
- **Live checks:**
  - **Home latency.** Characters made at launch can be stuck on a far-away home server. Snagwise shows when your home latency is far above your world latency. The Alts list compares this across your characters.
  - **Warrior stance.** After login, it tells a warrior when the game switched them from the stance they logged out in back to Battle Stance.
  - **Gamepad.** It shows when your gamepad is on.
- **Your own marks.** Mark a snag "hit it", "the workaround worked" or "not affected". Your marks show on every character's view of that snag. "Not affected" also silences that snag on the character that marked it.
- **Bug report notes.** One button collects what a good bug report needs, as text to copy:
  - your level, race and class;
  - zone, subzone and instance ID;
  - map position;
  - your quests with their IDs;
  - your latency and the time.
  Your character name is not included.
- **Tooltip lines** on the spells and items a snag concerns: Ghost Wolf, Water Walking, Evocation, Consume Shadows and the +Fishing gear.
- **Search and copy.** Each snag can be copied as plain text with its forum links.

## Commands

- `/snag` opens or closes the window (`/snagwise` always works, `/snag` only if no other addon uses it).
- `/snag you | here | recent | all | marked | alts` opens a list.
- `/snag find <words>`, `/snag show <id>`, `/snag copy <id>`.
- `/snag mark <id> hit|worked|clear|none` sets or removes your mark.
- `/snag mute <id>` and `/snag unmute <id>` silence or restore one snag's line.
- `/snag report [id]` opens the bug report notes, optionally linked to a snag.
- `/snag notify on|off` switches the lines in chat, and `/snag tooltip on|off` the tooltip lines.
- `/snag reset` lets every line come again on this character.
- `/snag off | on` pauses or resumes Snagwise on this character.
- `/snag status`, `/snag help`.

## Good to know

- This is not Blizzard's list. Many snags are player reports. Snagwise says so on every line and never presents a workaround as confirmed when it is not.
- The list is dated December 9, 2026. Fixes and new snags after that date are not in it. After 14 days the window says so.
- Snagwise cannot see which server hosts your character. A high home latency with a normal world latency matches what players describe, but a busy connection can look the same.
- Quest, zone and item names are matched in English. Most dungeons, and the main items and spells, also match by ID on other languages.
- Read-only: Snagwise sends no chat or addon messages, uses no items, and makes no protected calls. It never opens anything during combat.
