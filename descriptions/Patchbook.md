# Patchbook: what changed without a patch note?

**Golem Hearts went from 2g 50s to 50s at the vendor, Iron Grenades from 5s to 1s 25c, and nobody told you until you had already bought or crafted a stack.** Patchbook remembers what your own client showed you (vendor sell prices, merchant and trainer prices, item levels, required levels and recipe materials) and tells you when something is different. You get a dated log, a warning when the change costs what you hold, and a report you can paste on the forums.

## What it does
- **Sell prices of your items:** everything in your bags, bank and on your character, plus every item you hover. A changed vendor price, item level or required level is written down with the day it was noticed.
- **"You hold 35: -70g":** when an item you carry sells for less now, the line says how much your stack lost at the vendor.
- **Merchants and trainers:** every merchant and trainer you open is remembered per NPC. When a price changes, you see the old and new price per item, with the percentage.
- **Recipes:** opening your profession window remembers the materials of every recipe. When a recipe needs more or fewer materials, or different ones, it is logged.
- **Discounts are not changes:** when your reputation (or PvP rank) makes a whole merchant 5-20% cheaper, Patchbook recognises the shift and stays quiet. A single item moving by exactly a discount step is marked "maybe only your reputation discount".
- **Read twice:** a new value is believed only when it is read again a few seconds later (or after a relog), so a half-loaded item never makes a false entry.
- **Watch list:** `/pb watch [item]` for things you speculate on but do not carry; any change to them gets a line.
- **Tooltips:** a changed item shows "Patchbook: Vendor price 2g 50s -> 50s (-80%), 2026-12-08" and merchant price changes.
- **Report:** a Markdown table (date, kind, item, where, was, now, change) to copy for the forums, a guild post or a bug report. No player names in it.

## Commands
`/pb` (the log) · `/pb recent [n]` · `/pb item <name|link>` · `/pb watch|unwatch <link|name>` · `/pb watches` · `/pb ignore|unignore <link|name>` · `/pb report` · `/pb stats` · `/pb alerts on|off` · `/pb auto on|off` · `/pb tooltip on|off` · `/pb sound on|off` · `/pb forget confirm` · `/pb off|on` · `/pb help` (`/patchbook` works too; `/pb` is only taken if no other addon uses it)

## Good to know
- It learns from the moment you install it; nothing is shipped. It cannot know what a price was before it first saw it, and "noticed" is the first time your client showed the new value, not the hour Blizzard changed it.
- Quiet login. Alerts come out of combat, the next time you open a merchant, bank, auction house, mailbox, trainer or profession window. Changes to items you do not own are only logged.
- The log opens by itself only for changes that concern you; close it and it will not open by itself again that session. `/pb auto off` stops that for good, `/pb off` pauses everything on one character.
- Nothing is sent anywhere, no personal data is collected. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Vendorwise · Goldflow · Cratewise · Weekwise · Craftlore · Skillcap · Stashbook · Restock · Rewardwise · Lootlore · Mailroom · Haul
