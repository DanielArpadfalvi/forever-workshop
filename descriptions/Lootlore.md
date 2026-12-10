# Lootlore: your own drop rates

**Which mob drops the Red Linen Bandana, and how often?** Lootlore counts every corpse you loot and every item it held, and shows the answer in the item tooltip: "Defias Thug 33% (2/6)".

## What it does
- **Learns as you loot:** each corpse is counted once per creature type, and each item once per corpse. Area loot is handled; fishing and chests are left out.
- **Tooltip:** item tooltips show "Dropped for you by:" with up to three creatures, best drop rate first, with the counts behind the percentage.
- **Look up a creature:** `/ll defias thug` lists everything it dropped for you, by rate.
- **Look up an item:** `/ll bandana` shows who dropped it and how often.
- **Worth farming:** coins and the vendor value of the items are averaged per corpse; `/ll best` ranks the creatures with at least five looted corpses (`/ll best zone` for this zone only).
- **Account-wide:** every character adds to the same numbers.
- **No shipped database:** drop rate sites come from the original game; Forever reworked items and loot. Lootlore only shows what you saw.

## Commands
`/ll <creature or item>` · `/ll best [zone]` · `/ll stats` · `/ll tooltip on|off` · `/ll forget` · `/ll off|on` · `/ll help` (`/lootlore` always works; `/ll` is used only when no other addon has it)

## Notes
- Creature names are learned when you target or mouse over them.
- Small numbers are shown with their counts so you can judge them.
- No personal data is collected and nothing is sent anywhere. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Vendorwise · Muster · Watchers Ledger · Slotwatch · Pacekeeper · Doorcheck · Trainwise · Second Wind · Ding Diary · Questscribe · Questmates · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
