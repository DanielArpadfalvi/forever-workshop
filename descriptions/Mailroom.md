# Mailroom: open all mail, with a receipt

**One click on Collect all empties your mailbox, then you get a receipt.** "Auctions sold: 12 for 84g (Copper Ore, Linen Cloth, ...). Auctions expired: 3. Gold from players: Bob 20g."

## What it does
- **One click:** takes gold first, then items, one at a time, from the newest index down so nothing shifts.
- **Shrugs off errors:** "Internal mail error" means wait and try the same mail again, not stop. A mail that keeps failing is skipped.
- **A real receipt:** auction sales with item names, expired and cancelled auctions, outbid refunds, and gold per player. `/mr` shows the last one.
- **Leaves the risky ones:** never pays cash on delivery, never touches mail from Blizzard, never deletes a letter.
- **Stops when your bags are full** and tells you.

## Commands
Collect all (button on the inbox) · `/mr` (last receipt) · `/mr go` · `/mr off` / `/mr on` (pause on this character) · `/mr help`. `/mailroom` always works; `/mr` is used only if no other addon has it.

## Notes
- Replaces the game's own Open All button while it is loaded. Do not run it together with another mail-opening addon.
- Free and open source (MIT).

## More from Forever Workshop
Small, free addons for the fun side of Forever: EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
