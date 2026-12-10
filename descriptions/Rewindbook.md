# Rewindbook: what did the rollback take?

**A witness for server rollbacks: it notices when the server undid your progress, lists exactly what is missing (items, gold, experience, skill points, spells, quests), and gives you a report to paste into a support ticket.**

WoW: Forever players keep reporting rollbacks: a disconnect that undoes a few minutes, profession points lost while crafting, a flight that put the old gear back on and took the tier piece you had just mailed over. Support asks what you lost, and the item recovery tool often does not list it. Rewindbook keeps the receipt.

## What it does
- **A short journal of your character:** every change to your bags and worn items, gold, experience, levels, skill points, spells learned, quests turned in, mail sent, trades and flights, with the time, your played time and where it happened (loot, vendor, mailbox, crafting, bank...). Bag-to-bank moves are one line.
- **Notices a rollback at login:** at logout it notes your bags, gold, experience and skills. At the next login it quietly asks the server for your played time. The played time is saved with the character, so if it went back, the server rolled you back, and Rewindbook says by how much ("about 4 min 40 s").
- **Notices it while you play too:** after a loading screen or a flight it asks again, so a rollback that happens while you stay online is caught as well, and is not mistaken for things you used.
- **Lists what is missing now:** items with their item IDs, gold, experience, levels, skill points, and spells and quests from the lost minutes that the server no longer counts. What came back (the cloth you had used, the gold you had spent) is listed separately.
- **The lost minutes:** the journal lines that fell into the undone stretch, with times and played time: what you looted, crafted, bought, mailed.
- **Your bank too:** the bank is compared with your last visit when you open it, and missing items are flagged.
- **Copy ticket text:** the whole report as plain text, ready to paste into a support ticket.
- **Even without a played-time answer:** missing gold, items or skill points since your last logout are still reported.

## Commands
`/rewind` window (journal and reports) · `/rewind report` · `/rewind last [n]` · `/rewind status` · `/rewind test` · `/rewind auto on|off` · `/rewind sound on|off` · `/rewind names on|off` · `/rewind off` / `/rewind on` · `/rewind clear` · `/rewind help`

`/rewindbook` always works; the short `/rewind` is used only when no other addon has it.

## Good to know
- Rewindbook restores nothing and contacts no one: the report is for you and your ticket. It sends nothing and posts nothing.
- Quiet: nothing in chat at login unless a rollback was found. Its own played-time requests do not print "Total time played" in chat. The card never opens in combat, closes with its X or Esc, `/rewind auto off` swaps it for one chat line, and `/rewind off` pauses it on this character (the journal still runs quietly).
- Conjured food, water and healthstones vanish by themselves offline and are never counted as lost. Daily quests and recipes are listed in the lost minutes but not claimed as lost on their own.
- If the game crashes, the addon cannot save, so that session cannot be checked; Rewindbook says so instead of guessing.
- Mail and trade partner names stay on your computer; `/rewind names off` leaves them out of the journal and reports.
- No combat log: it reads bags, gold, experience, skills, quests and the played time, so it works under Forever's addon limits.
- Tested with 170+ automated checks. Free and open source (MIT).
