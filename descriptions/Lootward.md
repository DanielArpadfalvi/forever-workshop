# Lootward: who changed the loot, and when?

**A quiet witness for your group's loot settings: it notices when the leader switches to Master Loot or Free for All in the middle of a fight or right after a kill, keeps who received what, and hands you a report you can copy.**

On WoW: Forever a leader can switch the group to Master Loot mid-fight, take the mount or the tier piece, and switch back before anyone looks at the menu. The game only shows the loot setting deep in a right-click menu, and nothing tells you it changed. Lootward watches it for the whole run, so pick-up groups and raids (Onyxia, Hyjal, Barrow Deeps) have a clear record instead of an argument.

## What it does
- **Watches the loot setting all run:** loot method, master looter and threshold, from the moment you join until you leave. A line when you join a group that already uses Master Loot or Free for All ("this group uses Master Loot (looter Bob), threshold Rare").
- **Flags the changes that matter:** a switch to Master Loot or Free for All, a new looter, or a threshold that lets more items skip the roll, when it happens in combat, during a boss fight (named), within two minutes of a kill, or switched back soon after items were handed out. Your own changes as leader are never flagged.
- **Tells you after the fight, never during it:** a small card with what changed and which items were handed out since, with a sound you can turn off. If the game hides the setting during combat, Lootward reads it again when the fight ends.
- **Who received what:** every Uncommon-or-better item (or the group's threshold) with how it was given: won the roll, given by the master looter, or free for all, and what the looter kept for themselves. "Master looter Bob handed out 3 items and kept 2."
- **Tell group on a click:** one line in party or raid chat, without names: "Heads-up: loot was switched to Master Loot during the Onyxia fight (21:16). 3 items were handed out since."
- **Copy report:** the whole run as plain text with times, names, the kill and every item, ready for a GM ticket or your guild's officers.
- **Leader's pledge:** a leader with Lootward can pledge the loot setup. Members with Lootward see the pledge, and any change that breaks it is flagged.
- **Run history:** the last 30 runs per character in a log window, with flagged changes in red.

## Commands
`/lw` log window · `/lw status` · `/lw report` · `/lw tell` · `/lw pledge` / `/lw pledge off` · `/lw auto on|off` · `/lw sound on|off` · `/lw join on|off` · `/lw off` / `/lw on` · `/lw clear` · `/lw help`. `/lootward` always works; `/lw` is used only if no other addon has it.

## Good to know
- Lootward never changes the loot setting, never rolls and never posts by itself. Group chat only on your click, and that line carries no names.
- Nothing opens or plays in combat. Every window closes with its X or Esc; `/lw auto off` swaps the card for one chat line, and `/lw off` pauses it on this character (changes are still noted quietly).
- It reads the game's loot setting and loot lines only. No combat log, so it works under Forever's addon limits. Lines the game hides in combat are counted in the report rather than guessed.
- A flagged change is a fact, not a verdict: the leader may have had a good reason. Talk to the group first.
- Tested with 160+ automated checks. Free and open source (MIT).
