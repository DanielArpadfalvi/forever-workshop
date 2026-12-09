# Skinwise: can you skin Onyxia, and who in the raid can?

**Shows your Skinning with the gear bonus, the most you can reach with the +Skinning items in your bags and bank, and what a corpse or boss needs. A raid leader can also see who in the group can skin it, if those players opt in.**

Onyxia's Lair opened on December 9. Onyxia is a level 63 boss. By the classic rule, which the Forever guides quote, skinning her needs 315, but a trainer only takes you to 300. The other 15 must come from gear, such as Pip's Skinner or a glove enchant. Forever players report that the bonus only counts while the item is worn. For weeks the forum asked whether a level 61 or 62 corpse could be skinned at all. The game shows a red or orange "Skinnable" line and nothing else. It does not tell you whether you are short, by how much, or which item in your bags would fix it. Skinwise does.

## What it does
- **Your Skinning:** the base rank, the bonus the game reports, and which worn item gives how much. If the game's bonus and your worn items disagree, Skinwise says so.
- **What you could reach:** the +Skinning items you own, from your bags and from your bank as of your last visit. It plans the swaps slot by slot: rings in pairs, and weapons as a set (a dual wielder can move a skinning knife to the off hand). Swaps are sorted biggest gain first. Items your class or level cannot use are not suggested.
- **By level:** for 60, 61, 62 and 63, whether you can skin now, which swaps you need, or how many points you are short even after every swap.
- **Tooltips:** on a corpse with the game's "Skinnable" line, Skinwise adds what it needs, what you have and the swap. Out of combat, it does the same for a living elite beast or dragonkin, marked "if skinnable". Hidden-level (??) bosses count as level 63, and you can change that.
- **One reminder:** in a raid or dungeon, out of combat, if you target a boss-type beast or dragonkin above level 60 that you cannot skin yet, you get one line. You get it once per creature.
- **Group check (opt-in):** the raid leader clicks "Ask group". Players who turned sharing on answer with three numbers: base, now and possible. The table shows who can skin now, who could with a swap, who is short and who did not answer.
- **Alts:** which of your characters can skin a raid boss, with the age of the data.
- **Seen corpses:** every skinnable corpse you hovered, with its level and requirement. This is useful for Forever's new creatures.
- **Ticket text:** your skill, your worn bonus items and the last skinnable corpse, ready to copy into a support ticket.

## Commands
`/skin` window · `/skin check` · `/skin <level>` · `/skin ask [level]` · `/skin share on|off` · `/skin bosslevel <number>` · `/skin alts` · `/skin seen` · `/skin ticket` · `/skin tooltip on|off` · `/skin remind on|off` · `/skin status` · `/skin test` · `/skin off` / `/skin on` · `/skin help` (`/skinwise` always works. `/skin` is used only if no other addon has it.)

## Good to know
- **Read-only:** Skinwise reads your professions, equipped items, bags, your bank while it is open, and a unit's level and type. It never equips, moves or clicks anything, and it never posts to chat.
- **The rule:** level 1-10 needs 1, level 11-20 needs (level - 10) x 10, and level 21 and up needs level x 5 (61 = 305, 62 = 310, 63 = 315). Forever has not published its own formula, so a boss whose level the game hides counts as 63 unless you set another level.
- **No guessing:** an item still loading, or a profession list that is not ready, counts as unknown, never as zero or "no Skinning". A failed read never replaces stored data.
- **Forever players report** that each corpse can be skinned only once, and only after its loot is taken. With master loot, hand out or take every item first. Skinwise passes this on but does not check it.
- **Sharing is off by default.** When it is on, Skinwise answers only your own group, and only when someone asks. Whispers and players outside your group are ignored.
- **Quiet:** nothing appears in chat at login. The window opens only when you ask, has a close X, closes with Esc and does not open in combat. `/skin off` pauses Skinwise on this character.
- It reads no combat data, so it works under Forever's addon limits.
- Tested with 180+ automated checks. Free and open source (MIT).
