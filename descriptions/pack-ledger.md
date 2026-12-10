# Forever Workshop Ledger Pack

**Gold, bag and loot helpers in one download: income by source, merchant memory, trade log, expiring mail, bag space, supplies and drop rates.**

Every module is its own addon folder inside this one download, so you choose what runs: switch any of them on or off in the AddOns list on the character screen. Each one also has its own `off` command to pause it on a character, and none of them posts anything to chat on its own.

## In this pack

- **Goldflow**
- **Vendorwise**
- **Tradebook**
- **Mailclock**
- **Roomwise**
- **Dustbag**
- **Supplywise**
- **Lootlore**
- **Patchbook**
- **Coinward**
- **Oddsbook**
- **Realwise**
- **Carrybook**
- **Loadward**
- **Burnbook**

## Goldflow: where does your money go?

**Two hours of questing, and somehow poorer?** Goldflow sorts every change of your money by what you were doing, so you can see what pays and what costs.

Commands: `/gf` · `/gf today` · `/gf reset` · `/gf help` (also `/goldflow`)

## Vendorwise: where can I buy this?

**You need Mild Spices, a stack of arrows or a recipe you saw once. Which merchant had it?** Vendorwise remembers every merchant you open, with prices, limited stock and where they stand, and shows who sells an item right in its tooltip.

Commands: `/vw <item name or ID>` · `/vw stats` · `/vw tooltip on|off` · `/vw forget` · `/vw help` (also `/vendorwise`)

## Tradebook: what did I give, and what did I get?

**"Did I already pay you for the enchant?"** Tradebook writes down every completed trade: with whom, when, and the items and money that went each way.

Commands: `/trades` · `/trades <name>` · `/trades notify on|off` · `/trades clear` (also `/tradebook`)

## Mailclock: is mail about to expire on one of my characters?

**Auction gold or crafted items sitting in an alt's mailbox?** Mail lasts 30 days, and you only see it on that character. Mailclock remembers every mailbox and warns you at login.

Commands: `/mailclock` · `/mailclock login on|off` · `/mailclock forget <Name-Realm>` (also `/mclock`)

## Roomwise: bags full, what do I drop?

**Two free slots and a pile of loot on the ground?** Roomwise warns you before your bags fill up and lists the stacks worth the least, so you can decide in seconds.

Commands: `/room` · `/room warn <n|off>` · `/room keep <item>` · `/room unkeep <item>` · `/room help` (also `/roomwise`)

## Dustbag: what has been sitting in your bags for days?

**Your bags are full again. Of what?** Dustbag knows when you last touched each item, and `/dusty` lists what has been sitting there for a week, with what a vendor would pay for it.

Commands: `/dusty [days]` · `/dusty sell` · `/dusty keep <item>` · `/dusty unkeep <item>` · `/dusty days <n>` · `/dusty help` (also `/dustbag`)

## Supplywise: how long will my supplies last?

**250 arrows sounds like a lot until they run out halfway through the camp.** Supplywise learns how fast you use each supply and tells you how many hours of play your stock lasts.

Commands: `/supply` · `/supply warn on|off` · `/supply forget <item|all>` · `/supply help` (also `/supplywise`)

## Lootlore: your own drop rates

**Which mob drops the Red Linen Bandana, and how often?** Lootlore counts every corpse you loot and every item it held, and shows the answer in the item tooltip: "Defias Thug 33% (2/6)".

Commands: `/ll <creature or item>` · `/ll best [zone]` · `/ll stats` · `/ll tooltip on|off` · `/ll forget` · `/ll help` (also `/lootlore`)

## Patchbook: what changed without a patch note?

**Golem Hearts went from 2g 50s to 50s at the vendor, Iron Grenades from 5s to 1s 25c, and nobody told you until you had already bought or crafted a stack.** Patchbook remembers what your own client showed you (vendor sell prices, merchant and trainer prices, item levels, required levels and recipe materials) and tells you when something is different. You get a dated log, a warning when the change costs what you hold, and a report you can paste on the forums.

Commands: `/pb` (the log) · `/pb recent [n]` · `/pb item <name|link>` · `/pb watch|unwatch <link|name>` · `/pb watches` · `/pb ignore|unignore <link|name>` · `/pb report` · `/pb stats` · `/pb alerts on|off` · `/pb auto on|off` · `/pb tooltip on|off` · `/pb sound on|off` · `/pb forget confirm` · `/pb off|on` · `/pb help` (also `/patchbook`)

## Coinward: who just sent you that gold?

**Keeps gold from strangers out of your bags until you decide. When someone you don't know mails you gold, Coinward covers Open All and the letter's coin button and lets you send the gold back in two clicks. It also covers the Trade button when a stranger hands you gold for nothing, and it keeps a dated record you can paste into an appeal.**

Commands: `/cw` window (your record and trusted names) · `/cw mail` · `/cw report [days]` · `/cw last [n]` · `/cw trust <name>` · `/cw untrust <name>` · `/cw trusted` · `/cw note <text>` · `/cw trade <gold>` · `/cw cod <n>|off` · `/cw guild on|off` · `/cw friends on|off` · `/cw block on|off` · `/cw auto on|off` · `/cw sound on|off` · `/cw test` · `/cw status` · `/cw off` / `/cw on` · `/cw clear` · `/cw help` (also `/coinward`)

## Oddsbook: bad luck, or did the drop rate change?

**Counts what your corpses, skinnings, herbs, veins and fishing catches hold, then tells you honestly whether a dry farm is plain bad luck or a real change: the rate before a day you pick against the rate since, the first hour of farming against later, and the rate a guide promises against what you got.**

Commands: `/odds` window · `/odds <creature, node or item>` · `/odds since today|3d|7d|12-08` · `/odds expect <item> <percent>` · `/odds watch <item>` · `/odds unwatch <item>` · `/odds report [name]` · `/odds alerts on|off` · `/odds status` · `/odds forget <name>|all` · `/odds off` / `/odds on` · `/odds help` (`/oddsbook` works too; `/odds` is only taken if no other addon uses it)

## Realwise: which bosses still pay you a Real today?

**Tracks Tarnished Undermine Reals across all your characters. It shows which dungeon bosses still drop one for you before the daily reset, how close you are to the cap, and how many days until you can afford the item you are saving for. It learns all of this from your own loot and from the vendor's price list.**

Commands: `/reals` window · `/reals today` · `/reals alts` · `/reals goal <link, ID or name>` · `/reals goal clear [item]` · `/reals goals` · `/reals shop` · `/reals notify on|off` · `/reals tooltip on|off` · `/reals cap <number|auto>` · `/reals id <currency ID|auto>` · `/reals forget <character>` · `/reals forgetboss <npc ID>` · `/reals status` · `/reals test` · `/reals off` / `/reals on` · `/reals help`

`/realwise` always works. Realwise only takes `/reals` if no other addon is using it.

## Carrybook: who paid for the run?

**A ledger for level 60s who sell their time: quest runs for levelers, a paid tank or healer spot, a dungeon clear. Add the customers with the agreed price, and every completed trade with one of them counts by itself. You see who paid, who still owes what, who left the group with money open, and old debts the moment that player groups with you again.**

Commands: - `/cb`: the window
- `/cb start <service> [price]`, `/cb end`
- `/cb add [name] [price]` (no name: your target), `/cb group [price]`, `/cb remove <name>`
- `/cb price <name> <amount>`, `/cb setprice <service> <amount|clear>`, `/cb prices`
- `/cb paid <name> <amount>`: gold that came by mail, or a correction with a minus
- `/cb forgive <name>`: waive what is open
- `/cb remind <name>`, `/cb post`
- `/cb crew add <name> [share]`, `/cb crew remove <name>`, `/cb myshare <n>`, `/cb split`
- `/cb list`, `/cb owed [all]`, `/cb history`, `/cb stats`
- `/cb alerts on|off` (left-with-money and old-debt lines), `/cb notes on|off` (payment lines)
- `/cb off | on`: pause or resume on this character
- `/cb help`

## Loadward: which of my addons changed since I last played?

**An addon update turned something back on, and you only find out after the gold is gone. Loadward remembers your addon list per character and tells you what changed since you last checked: turned on, new, updated, no longer loading, turned off or removed. A small reminder appears next to the auction house, vendor and mailbox when a loaded addon changed this week. It only reads the list; it never turns an addon on or off.**

Commands: `/ldw` window · `/ldw list` · `/ldw seen` (confirm the list) · `/ldw history` · `/ldw copy` · `/ldw auto on|off` (the reminder) · `/ldw note on|off` (one line in chat a little after login, off by default) · `/ldw ignore <addon>` · `/ldw forget <character>` (asks to confirm) · `/ldw status` · `/ldw test` · `/ldw off` / `/ldw on` · `/ldw help`

`/loadward` always works. Loadward only takes `/ldw` if no other addon is using it.

## Burnbook: what did tonight's raid cost in consumables?

**Forever's new raids eat flasks, elixirs and potions, and every death takes your elixirs with it.** Burnbook counts what you actually use in raids and dungeons, prices it (Auctionator, the auction house prices you saw yourself, or your own), and shows the bill per night, per boss and per raid week, with the buffs lost to deaths and how many hours of your own farming the next raid takes. Unknown prices are never counted as zero. It never touches the auction house on its own and never posts in chat.

Commands: `/burnbook` window · `/burn report` · `/burn price <item link> <gold>` · `/burn add <item link>` · `/burn end` · `/burn outside on|off` (`/burn` is only taken if no other addon uses it)

## Good to know
- Built for WoW: Forever. Everything stays on your own computer.
- Free and open source (MIT). Every module is also documented on https://forever-workshop.pages.dev
