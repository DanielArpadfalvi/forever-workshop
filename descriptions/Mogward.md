# Mogward: is that look really in your collection?

**Asks the appearance collection itself, item by item, and stands between you and losing a look you never really collected. It tells you which loot will not be saved until you train a weapon skill, checks every "added to your appearance collection" message a few seconds later, and puts a Buy back button beside the merchant when you sell an item whose look you lack.**

WoW: Forever players are losing appearances without being told. Quest and loot rewards picked up before the matching weapon skill is trained are announced, then missing. A mage's mace reward was never added because a mage can't use maces. Set pieces disappear from the collection after being unequipped. And plenty of items were vendored or deleted because nothing said their look was still uncollected. Mogward makes the collection speak up before the item is gone.

## What it does
- **A tooltip line that tells the truth.** Look collected · Look known (from another item) · New look: wear it once to collect it · **New look, not saved until you learn Two-Handed Swords (Weapon Master): keep it** · collectable at level 40 (plate and mail) · your class can't collect it, another character can. While item data is still loading it says "checking...", never "uncollected".
- **A note when you loot a look that would be lost silently** (one line per item, after combat if you are fighting), and **one line when a skill or level you gain makes kept items collectable**.
- **Checks the game's word.** After every "added to your appearance collection" message, Mogward asks the collection again over the next half minute. If the look is still not there, you get one line and an entry in the record. Looks that leave your collection are recorded too (a brief flicker after a reload is ignored), and a quiet audit after login checks the looks Mogward saw collected earlier.
- **Buy back card.** Sell an item whose look you lack and a small card opens beside the merchant with a **Buy back** button. Mogward first waits a moment, because some items teach their look when sold. Before buying, it finds the exact item in the buyback list again. Closing the card means "keep them sold".
- **A warning beside the delete box** when the item you are about to delete has an uncollected look. Deletes that go ahead are recorded.
- **Notes when you trade or mail** such an item away (once per item and trade or mailbox visit).
- **Looks to keep window.** It lists your bags and your bank as last seen: what to collect now, what waits for a skill or a level, and what is for an alt. **Wear to collect** equips a new look for you (two clicks if that binds the item; a two-hander also needs room for your off-hand). **Put back** puts your old items on again.
- **Copy report** turns the record into plain text with item IDs and appearance source IDs, ready for a ticket or a bug report thread.

## Commands
`/mw` window · `/mw bags` · `/mw log` · `/mw check <item link>` · `/mw buyback` · `/mw back` · `/mw report [days]` · `/mw last [n]` · `/mw audit` · `/mw quality <0-5>` · `/mw tooltip on|off` · `/mw notes on|off` · `/mw sell on|off` · `/mw delete on|off` · `/mw give on|off` · `/mw auto on|off` · `/mw sound on|off` · `/mw test` · `/mw status` · `/mw off` / `/mw on` · `/mw clear` · `/mw help` (`/mogward` always works; `/mw` only when no other addon uses it)

## Good to know
- Mogward never sells, deletes, buys back or equips anything on its own. Every action needs your click, it never acts in combat, and before acting it checks that the item is still the one you picked.
- It guards uncommon (green) items and better by default. `/mw quality 1` adds white items, `/mw quality 0` adds grey ones.
- The weapon-skill and level hints follow classic class rules. The verdict itself always comes from the game's own collection answers. When the game says no and Mogward can't see why, it says so, and shows the game's own reason if there is one.
- Quiet: nothing in chat at login, and the audit only writes to the record. In a fight no card opens and notes wait until it ends. Every window has a close X and closes with Esc. `/mw auto off` swaps the Buy back card for a chat line, `/mw sound off` mutes it, and `/mw off` pauses it on this character.
- Everything stays on your computer. It reads no combat data and sends no chat or addon messages.
- Tested with 280+ automated checks. Free and open source (MIT).
