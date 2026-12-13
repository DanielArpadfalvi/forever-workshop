# Fixbook: which of this week's hotfixes concern you?

**WoW: Forever changes almost every day, and the hotfix notes live only on the forum. Your Tea with Sugar heals 25% more but Blizzard says its tooltip will only be updated later, your paladin may still be missing Apprentice Riding, and a quest in your log can now be handed in somewhere else. Fixbook brings the notes into the game and picks out the ones that concern your character.**

## What it does

Fixbook carries Blizzard's WoW: Forever hotfix notes from December 1 to 11, 2026, as short dated entries. Each entry links to its source. It reads your own character and sorts them:

- **For you.** The entries that concern this character, newest first. Each one says why it concerns you:
  - your class or race ("you are a Paladin", "you are Undead");
  - a profession and its rank ("you have Tailoring 260");
  - an item in your bags, gear or bank ("you carry Major Healthstone"; the bank is read when you visit it, and shows its age);
  - a quest in your log ("The Man in the Iron Chains" is in your quest log).
- **To do.** Live checks where a hotfix asks you to act:
  - **Apprentice Riding** for paladins and warlocks from level 40: is it in your spellbook? Blizzard's fix is to mount your class mount, so it is a to-do when Fixbook sees your class mount, and a check for you otherwise. Fixbook also says that players report this fix did not work for everyone.
  - **Mooncloth Boots** for tailors above 240: open your Tailoring window once and Fixbook tells you whether the recipe is there. If it is missing, Meilosh teaches it again.
  - **Lost quest items:** the Moonsilver Blade for "Old Fire-Eye" (Ott in Tarren Mill sells a replacement), the Symbol of Life (Danitha Morr) and The Bloody Missive (Bartender Lillian, Theramore Inn).
  - **Quests that changed:** for example, "The Man in the Iron Chains" can now be handed in at the entrance to Alcaz Prison.
- **Tooltip lines.** Items and spells a hotfix changed get one line on their tooltip, for example "healing +25% since the Dec 8 hotfix" on Healthstones, Whipper Root Tuber and the Manna Biscuits. Where Blizzard says the game's own tooltip is not updated yet (Lesser Arcanum of Constitution, Tea with Sugar, Razorlash Root, Tessa's Tonic, Strider Kick), the line says so.
- **Here.** When you enter a zone or dungeon that a recent hotfix touched (Stratholme, Blackmaw Hold, Dire Maul and others), you get one quiet line in chat. It shows only once for those entries, and `/fixes notify off` turns it off.
- **Alts.** Each of your characters, with how many entries concern it, what is left to do, and when it was last read.
- **For everyone, and All.** The general entries (the world buffs in capital cities, Stamina giving 15 health, Bind on Pickup loot only for players at the kill) and the whole list, with search and a copy box.

## Commands

- `/fixes` (or `/fixbook`): open or close the window
- `/fixes you | todo | here | everyone | all | alts`: open that list
- `/fixes find <words>`, `/fixes show <id>`, `/fixes copy <id>`
- `/fixes tooltip on|off`: the tooltip lines (on by default)
- `/fixes notify on|off`: the one line when you enter a changed zone (on by default)
- `/fixes status`
- `/fixes reset`: mark every entry new again (type it twice to confirm)
- `/fixes off | on`: pause or resume on this character (no tooltip lines and no zone lines while paused)
- `/fixes help`

## Good to know

- The notes cover December 1 to 11, 2026. Later hotfixes need an addon update, and after two weeks the window says so.
- Player reports (for example, changes found by comparing client files) are marked "Player report, not confirmed" wherever they appear.
- When something cannot be read, Fixbook says it is unknown instead of guessing. Examples: a quest log with a collapsed header, an item that is still loading, a bank you have not opened yet, a recipe list you have not opened yet. Fixbook cannot see quests you have already completed, so a check like The Bloody Missive is a note, not a task.
- Quest, zone and most item names are matched in English. On other client languages, the Healthstones and several other items still match by item ID.
- Fixbook is read-only. It sends no chat or addon messages, never uses or moves items, and stays out of combat: the window doesn't open in a fight and hides when one starts. Login and `/reload` are silent. Esc closes every window.
- `/fixes` is only claimed if no other addon uses it. `/fixbook` always works.
