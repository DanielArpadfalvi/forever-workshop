# Trainwise: is it worth going back to the trainer?

**You hit a new level in the middle of a zone. Is there anything worth the trip back, and can you afford it?** Forever reworked spell ranks, so lists from the original game are no longer reliable. Trainwise reads your own class trainer's list from the game, including spells for later levels, and tells you at every level up what is new and what it costs.

## What it does
- **Learns from the game:** the first time you open your class trainer, Trainwise reads the whole list, including spells you cannot learn yet, with their level and cost. No spell data is shipped, so it matches Forever as it is.
- **Level-up message:** "Level 12: new at your trainer: Conjure Water (Rank 3), Fireball (Rank 5) (33s). Waiting in total: 4 spells, 52s."
- **Train now:** what you can learn, the total cost, red when you are short of gold.
- **Coming up:** the next levels with something new, and how much to save to train everything through a level.
- **Your characters:** which of your characters have training waiting, and how much it costs.
- **Keeps itself correct:** spells you learn are crossed off, and every trainer visit refreshes the list.

## Commands
`/tw` window · `/tw list` · `/tw next` · `/tw save 30` (cost of everything through level 30) · `/tw alts` · `/tw notify on|off` · `/tw help` (also `/trainwise`)

## Notes
- Profession trainers are ignored; this is for class spells.
- Trainwise briefly turns on the trainer's "unavailable" and "used" filters to read the full list, then puts your filters back.
- It only writes to your own chat window. No personal data is collected. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Muster · Watchers Ledger · Slotwatch · Pacekeeper · Doorcheck · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
