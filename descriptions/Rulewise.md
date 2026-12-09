# Rulewise: what does Forever do differently here?

**Forever looks like Classic, but many rules changed, and you usually find out the hard way: the dungeon run that gave no XP, the world buffs gone at the raid door, the respec that costs less than you expected. Rulewise tells you when it matters, once.**

## What it does

Rulewise is a short, dated rulebook of the ways WoW: Forever differs from Classic, written for new and returning players. Each note says what Forever does and what Classic did. It also says how sure the information is: confirmed by Blizzard or the game, agreed by guides and many players, or only reported by players. Every note carries the date it was last checked.

- **The right note at the right moment.** Rulewise shows a small note once, out of combat, when the rule starts to affect you:
  - you enter a dungeon: the 12-level XP rule and the 2-hour trade window for soulbound loot;
  - a Need/Greed roll starts on a Bind on Equip item: Need does not bind it, so agree on the rules first;
  - you form a raid at 58+ or enter a raid: world buffs fall off at the door, and the weekly lockouts;
  - the trainer offers a talent reset: how Forever's weekly price steps work;
  - you enter a battleground from 36, or reach level 40: the reported end of XP from Marks;
  - your bags are nearly full and the reagent bag slot is empty: what that slot is for;
  - you reach 55 or 60: the notes for that level.
- **What it means for you, right now.** Notes add a live line where the game can tell:
  - "Highest level in your group: 35. Enemies of level 22 and below give nobody kill XP."
  - "Saved: Onyxia's Lair (resets in 2 days 3 hours)." Extended lockouts count as saved.
  - "The trainer asks 5g. Last time you saw 10g, 8 days ago."
  - the item being rolled, or the size of your reagent bag.
  
  When something cannot be read, the note says it is unknown instead of guessing.
- **The rulebook.** `/rules` lists every note by topic (levelling, groups and loot, dungeons and raids, talents, professions and economy, interface, PvP), with the new ones for your level first. `/rules tour` walks through the notes you have not seen yet, and `/rules soon` shows what the next 10 levels bring.
- **Copy and share.** The Copy button gives the note as plain text, ready to paste when a group mate asks. Rulewise never sends anything itself.

## Commands

- `/rules` (or `/rulewise`): the rulebook. `/rules status`
- `/rules tour`: the new notes for your level, one after another
- `/rules new`, `/rules soon`: lists in chat
- `/rules show <id or words>`, `/rules find <words>`, `/rules copy <id>`
- `/rules auto on|off`: notes show by themselves when they matter (on by default)
- `/rules sound on|off`: a sound with each automatic note (off by default)
- `/rules reset`: show every note again (type it twice to confirm)
- `/rules test`: a sample note
- `/rules off | on`: pause or resume on this character
- `/rules help`

## Good to know

- Each note shows once per account. "Got it" or the close button marks it seen. "Later" keeps it for the next time the situation comes up.
- Nothing opens in combat. A note that comes up during a fight waits, and a shown note hides when a fight starts and comes back afterwards.
- Forever changes often, and hotfixes do not always come with notes. Every note shows its source and date, and after two months it says it may be outdated. Notes marked "Player reports, not confirmed" are just that.
- Rulewise is read-only. It sends no chat or addon messages, does not touch the loot roll or talent popups, and adds nothing to tooltips or the chat frame.
- Login and `/reload` are silent, even inside a dungeon. `/rules` is only claimed if no other addon uses it. `/rulewise` always works.
