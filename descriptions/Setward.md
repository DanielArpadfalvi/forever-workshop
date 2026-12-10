# Setward: will this piece break your set bonus?

**Shows on every item tooltip which set bonus wearing it would break or complete, and in which ring, trinket or weapon slot it is safe. If a swap still costs you a bonus, a small card offers Swap back. `/setward` lists every set you own: what is active, what comes next, and which piece in your bags gets it.**

On December 9, the day the Tier 1 sets went live, WoW: Forever players found out the hard way that the epic Rank 9 PvP boots do not count toward the blue PvP set. "Upgrading" the boots quietly removes the 2-piece bonus. Players lost 20 Stamina, and one counted 40 Attack Power lost for about 6 Agility gained. The game shows the set on the item, but never what you are about to lose. Setward shows it before you click.

## What it does
- **Tooltip lines on items you could wear.** "Setward: breaks Lieutenant Commander's Battlegear (2): +20 Stamina." in red, "completes Cenarion Raiment (3): ..." in green. When the slots give different results (rings, trinkets, a one-hander in either hand), each slot gets its own line and Setward names the slot that keeps your bonuses. Two-handers and off-hands count every piece they push out.
- **Counts like the game.** Blue and epic PvP sets are separate sets. An item worn twice counts once. The set and its bonuses come from the game's own data and tooltip, so Forever's reworked sets are read as they are today, in your client's language.
- **Learns the thresholds by itself.** Some clients show an active bonus without its piece count. Setward then works out the count from the order of the bonuses. If it is still not sure, it says "may break (2-3)" instead of guessing, and it pins the number down the next time the game shows it.
- **A card after a swap that cost a bonus.** It shows the old and new piece, the slot and the lost bonus, with **Swap back** and **Keep**. Swap back first checks that the slot still holds what you put on and that the old piece is still in your bags. If you carry two copies, it takes the exact one you wore, enchant included. The card goes away by itself when the bonus comes back. Closing it counts as Keep.
- **Your sets in one window (`/setward`).** It lists every set you have a piece of, worn, in your bags or in your bank (as of your last bank visit). For each set you see the bonuses (on, off, or not sure yet), the pieces you carry, and the pieces this character does not have. It also shows the best bag piece to wear and what it would complete or break, with a **Wear best piece** button that checks the item is still where it was.
- **Per-set alerts.** Leaving a set on purpose? Turn its alerts off (`/setward ignore <set>` or the window's Alerts button).

## Commands
`/setward` window · `/setward check` (the same in chat) · `/setward back` · `/setward keep` · `/setward ignore <set>` · `/setward watch <set>` · `/setward tooltip on|off` · `/setward alert on|off` · `/setward auto on|off` · `/setward empty on|off` · `/setward sound on|off` · `/setward learn` · `/setward forget` · `/setward test` · `/setward status` · `/setward off` / `/setward on` · `/setward help` (also `/sward`, when no other addon uses it)

## Good to know
- Setward never changes your gear by itself. Gear moves only when you click Swap back or Wear best piece, out of combat, and nothing protected is called.
- Taking a piece off is your choice, so it does not trigger the card unless you turn on `/setward empty on`. A swap of several slots at once (a gear set) gets a card without Swap back.
- Quiet: nothing in chat at login, no sound unless you turn it on (`/setward sound on`). Nothing opens in a fight. A card that was waiting comes back after the fight if the bonus is still lost. Every window has a close X and closes with Esc. `/setward auto off` turns the card into one chat line, and `/setward off` pauses Setward on this character.
- It reads only your own gear, bags, bank and item tooltips. It uses no combat data, sends nothing and posts nothing.
- Tested with 200+ automated checks. Free and open source (MIT).
