# Burnbook: what do raid nights really cost you?

**Since the Forever raids opened, every guild chat has the same argument: is it 150 gold a night or 500, and how many hours of farming is that? Burnbook stops the guessing. It counts the consumables you actually use each raid night, prices them, shows what your deaths cost in lost buffs, and tells you how many hours of your own farming the next raid takes.**

## What it does
- **Counts what you use.** Flasks, elixirs, raid food, potions, runes, weapon oils and stones, and ammo, by item ID. When one of them goes down in your bags, Burnbook counts it as used only if nothing else explains it. Drops don't count while a merchant, mailbox, bank, guild bank, trade, auction house, crafting or quest window is open, or for 3 seconds after one closes. They also don't count while an item is on your cursor (a split stack), right after a delete, for the food a hunter feeds the pet, for a whole stack at once, or for several kinds at once. When Burnbook is unsure, it doesn't count.
- **Raid nights.** A night starts with the first use inside a raid or dungeon and ends after two hours without use or when you log out. A /reload or reconnect within 10 minutes carries on. Each use is tagged with the instance and, during a boss encounter, with the boss. Uses outside instances count only if you turn that on.
- **Death tax.** When you die, Burnbook compares your own elixir and food buffs before and after, and prices what fell off as "lost to deaths". It reads only buffs on its list, by spell ID, and only on you. If your buffs could not be read (the game hides some values in combat), that death says "unknown" instead of guessing.
- **Prices, with source and age.** In this order: Auctionator if it is installed; then the lowest prices you saw yourself while browsing the auction house; then a price you typed. A use with no price is shown as "price unknown". It is never counted as zero, and every total says how many uses had no price.
- **Report window.** Tonight, this raid week (from the weekly reset) and your last nights. Each shows the total, the part lost to deaths, the top items and a per-boss split.
- **Plan line.** "Next raid: you carry 6 of your usual 9; the shortfall costs about 13g 50s; at your own gold per hour (68g 00s/h over 2.5 h) that is about 12 min." Your usual is the median of your last nights. Your gold per hour comes from your own play outside raids, with how many hours it is based on. With too little play it says "not enough data".

## Commands
`/burn` window · `/burn report` (the same in your own chat window) · `/burn price <item link> <gold>` (for example `2.5` or `2g 50s`) · `/burn price <item link> clear` · `/burn prices` · `/burn add <item link>` · `/burn remove <item link>` · `/burn list` · `/burn outside on|off` · `/burn end` (end tonight's night now) · `/burn status` · `/burn forget` (type it twice) · `/burn off|on` (pause on this character) · `/burn help`

`/burnbook` always works. Burnbook only takes `/burn` if no other addon is using it.

## Good to know
- **What it can't price:** an item with no Auctionator price, no auction house listing you have looked at, and no price of yours stays "price unknown". Nights are priced at today's prices, so an old night's total changes when prices do.
- **Death tax limits:** only buffs on Burnbook's list are watched (and the Use: buff of elixirs, flasks and other buff items you add; not of potions). If several foods give the same Well Fed buff, the one you ate last is priced. If you have eaten none of them, the buff counts as unknown. Flasks are watched too. If they last through death on Forever, they never show as lost.
- **Gold per hour** counts money you gain outside raids while you are active. Pauses over 5 minutes are not play time. Money from the mailbox, trades, the guild bank and the auction house is left out, because it may come from your alts. Spending does not lower it.
- **The auction house:** Burnbook only reads results the auction house is already showing you. It never searches, scans, bids, buys or posts.
- It never reads the combat log or other players, never posts to any chat channel, and never compares raiders. Your data stays on your computer.
- Quiet login, no timers while idle. The window opens only when you ask, never in combat. It steps aside when a fight starts and comes back after it, closes with Esc or its X, and remembers where you dragged it. `/burn off` pauses it on this character.
- Prices are kept per account (per realm and faction), nights per character (the last 40). Saved data is checked and capped on load.
- Tested with 210+ automated checks. Not yet tried in a Forever raid. Free and open source (MIT).
