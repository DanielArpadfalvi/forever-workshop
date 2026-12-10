# Trainwise: is it worth going back to the trainer?

**You hit a new level in the middle of a zone. Is there anything worth the trip back, and can you afford it?** Forever reworked spell ranks, so lists from the original game are no longer reliable. Trainwise reads your own class trainer's list from the game, including spells for later levels, and tells you at every level up what is new and what it costs.

## What it does
- **Learns from the game:** the first time you open your class trainer, Trainwise reads the whole list, including spells you cannot learn yet, with their level and cost. No spell data is shipped, so it matches Forever as it is.
- **Level-up message:** "Level 12: new at your trainer: Conjure Water (Rank 3), Fireball (Rank 5) (33s). Waiting in total: 4 spells, 52s."
- **Train now:** what you can learn, the total cost, red when you are short of gold.
- **Coming up:** the next levels with something new, and how much to save to train everything through a level.
- **Your characters:** which of your characters have training waiting, and how much it costs.
- **Keeps itself correct:** spells you learn are crossed off, and every trainer visit refreshes the list.

## Purchase check (new in 0.2.0)
Some players have reported on the Forever forums that a class trainer took their gold but the spell never reached the spellbook, and that trained ranks were missing from the spellbook later. Trainwise cannot fix that, but it can tell you when it happens to you, so you can act on it right away.
- **After you train:** Trainwise notes the spell, rank, cost, trainer and zone. About 10 seconds later, if the price left your gold and the spell is not in your spellbook at all, you get one quiet line: what you paid, and that the spell is not there. Relog first; if it is still missing, `/tw ticket` gives you the details as text you can copy into a ticket (spell, rank, cost, time, trainer, zone, no character name).
- **Careful by design:** no line if the gold was not taken, if the spell shows up in any way, or if the game hides or cannot read a value. Only a ranked spell ("Rank N") that is completely absent from your spellbook is reported. If an earlier rank of it still shows, nothing is said, and the same goes for passives, armor and riding skills and other unranked services, which may never appear in the spellbook. If two spells have the same price and only one payment is seen, neither is reported. Nothing in combat, nothing in the first 10 seconds after login, and each problem is mentioned once.
- **Spellbook watch (optional, off by default):** `/tw watch on` compares your trained class spells at their highest rank with your last logout and names any that went missing. A talent reset, a dual spec switch or a talent-tied rank never counts as missing. It is off by default because the game does not always say clearly when talents changed.

## Commands
`/tw` window · `/tw list` · `/tw next` · `/tw save 30` (cost of everything through level 30) · `/tw alts` · `/tw notify on|off` · `/tw check on|off` (purchase check on this character) · `/tw watch on|off` (spellbook watch) · `/tw ticket` (text for a ticket) · `/tw off|on` (pause on this character) · `/tw help` (`/trainwise` always works; `/tw` is used only when no other addon has it)

## Notes
- Profession trainers are ignored; this is for class spells.
- Trainwise briefly turns on the trainer's "unavailable" and "used" filters to read the full list, then puts your filters back.
- It only writes to your own chat window. No personal data is collected. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Muster · Watchers Ledger · Slotwatch · Pacekeeper · Doorcheck · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
