# Claimward: did the turn-in window show all your rewards?

**Guards your quest reward choice: it remembers each quest's rewards, covers the Complete button when the turn-in window is missing some (or is still "Retrieving item information"), checks that the item and gold really arrived, and keeps a receipt for a support ticket.**

WoW: Forever players keep losing quest rewards to a dialog bug. "For the Horde!" offered only Mark of Tyranny, not Eye of the Beast. "Earthen Echo" showed only the cape, not Heavehammer. "The Defias Brotherhood" gave the Chausses with no choice at all. The shaman weapon quest left out the two-hander. Once you click Complete, the choice is gone for good, and item restoration cannot return a reward you were never given. For some players, closing the window and talking to the quest giver again brought the missing choices back. Claimward stops you in time to try.

## What it does
- **Remembers every quest's rewards:** the choices shown when you accept the quest and the ones your quest log lists, with item IDs. Account-wide, your other characters of the same class add what they saw.
- **Checks the turn-in window:** if a choice (or an always-given reward) you saw before is not in the window, a panel beside the quest window names what is missing, and the Complete button is covered until the rewards are back.
- **"Close and talk again"** closes the window in one click. Open it again at the quest giver and Claimward checks again. **"Complete anyway"** is always there too, after a second confirming click.
- **"Retrieving item information":** while a reward is still loading, Complete is covered for a moment. If it never loads (some players who completed such quests got no item), you are told before you click.
- **Checks what arrived:** after the turn-in it checks that the chosen item, the always-given items (for example the blade from Nostro's Compendium) and the promised gold really reached your bags.
- **Receipts and ticket text:** every quest with a choice and every problem gets a receipt: quest ID, quest giver, zone, choices seen earlier, choices shown, what is missing, what you received. One click copies it as plain text for a support ticket.
- **`/claim check`:** quests in your log that offer a choice, those ready to turn in, and those whose rewards are still loading.

## Commands
`/claim` window (quests in your log and receipts) · `/claim check` · `/claim last [n]` · `/claim ticket [n]` · `/claim test` · `/claim status` · `/claim block on|off` · `/claim auto on|off` · `/claim sound on|off` · `/claim learn on|off` · `/claim forget <questID>` · `/claim off` / `/claim on` · `/claim clear` · `/claim help` (also `/claimward`)

## Good to know
- Claimward never picks a reward and never clicks Complete for you. It only covers the button with its own frame; nothing protected is touched.
- Quiet: nothing in chat at login. In combat no panel opens and nothing new is covered: you get one chat line instead. The panel has a close X, closes with Esc, and stays closed until something changes. `/claim auto off` swaps it for one chat line, `/claim block off` warns without covering the button, `/claim sound off` mutes it, and `/claim off` pauses it on this character.
- Rewards can differ by class, so a list seen only by a character of another class is a yellow note, never a block.
- If Blizzard changes a quest's rewards on purpose, `/claim forget <questID>` (or Complete anyway) gets you past it.
- Auto-turn-in addons can complete a quest before anyone sees the window. Claimward notes that in the receipt, but it cannot stop them.
- Everything stays on your computer. It sends nothing, posts nothing and reads no combat data, so it works under Forever's addon limits.
- Tested with 230+ automated checks. Free and open source (MIT).
