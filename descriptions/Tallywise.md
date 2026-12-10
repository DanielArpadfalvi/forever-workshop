# Tallywise: do you really have enough for every quest that needs it?

**Adds up what all the quests in your log need per item and compares it with your bags. "10/10" on two quests with only 10 Linen Cloth is "10 short", and the quest window tells you before a turn-in takes items, or a quest item, that another quest still needs.**

Two quests that both ask for 10 of the same item both show 10/10 with only 10 in your bags. Turn one in and the other drops back to 0/10, usually after you have left the zone. The same happens with cloth turn-ins, meat for two cooking quests, and drops that two quest givers want. A turn-in can also take an item another quest gave you. On the WoW: Forever forum a player reported that the explosive for "See ya, Scallywags" (Riverglades) vanished when they turned in another quest at the same NPC, and abandoning and retaking the quest did not give it back. Your quest tracker never warns you. Tallywise does.

## What it does
- **Adds up shared items:** for every item that more than one quest in your log needs, it shows the total needed, what you have and how many you are short. Two quests that "look done" but share one stack are flagged in red.
- **Warns in the quest window:** when you hand in a quest, a note beside the window says which other quest loses progress ("Bandages for the Front drops to 5/10 Linen Cloth, no longer complete") or loses its quest item. Nothing is blocked: you decide.
- **Tooltips:** hover an item to see every quest that needs it, with the total and the shortfall.
- **One-line alerts (out of combat):** when an item starts to look done but is short (say, right after you pick up a second quest for it), and when you have finally collected enough for all of them.
- **`/tally if <quest>`:** plan ahead. What would turning in this quest take from the others?
- **`/tally mute <item>`:** silence an item you collect on purpose.

## Commands
`/tally` window · `/tally list` · `/tally status` · `/tally if <quest name or ID>` · `/tally mute <item>` · `/tally unmute <item>` · `/tally mutes` · `/tally alert on|off` · `/tally panel on|off` · `/tally tooltip on|off` · `/tally all on|off` · `/tally sound on|off` · `/tally test` · `/tally off` / `/tally on` · `/tally help` (also `/tallywise`)

## Good to know
- Read-only: Tallywise reads your quest log, the quest window and your bag counts. It never clicks, moves, deletes or sends anything, and it touches no protected function.
- It never guesses. An item the game is still loading ("Retrieving item information") counts as unknown, not as zero. When every quest already shows an item as full and the game cannot count your bags, it says "check" or "may" instead of "enough".
- Quiet: nothing in chat at login. In combat no window opens (a turn-in gets one chat line instead). The note has a close X, closes with Esc, and stays closed until you open the quest window again. Sound is off by default. `/tally off` pauses it on this character.
- What it can see: item objectives ("Linen Cloth: 3/10"), the items the hand-in page asks for, and the usable item button a quest puts in your log. An item a quest gave you that is neither an objective nor a usable quest item is invisible to addons, so it cannot be warned about.
- Works with both the classic and the 12.x quest log formats ("Linen Cloth: 3/10" and "3/10 Linen Cloth").
- Everything stays on your computer. It reads no combat data, so it works under Forever's addon limits.
- Tested with 190+ automated checks. Free and open source (MIT).
