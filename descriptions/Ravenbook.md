# Ravenbook: how far am I from Exalted with Ravenholdt?

**Picking pockets for Ravenholdt?** Ravenbook turns your Syndicate Emblems and Heavy Junkboxes into a plan: what you can turn in now, where that takes you, how many more boxes Exalted needs, and which boxes are spare. It also logs your Pick Pocket casts, so you can see which mobs actually drop Heavy Junkboxes.

## What it does
- **The plan:** reads your Ravenholdt standing and counts the emblems and Heavy Junkboxes in your bags and bank. It shows what you can turn in now (emblems first, then boxes five at a time) and the standing that gets you. Then it shows how many more Heavy Junkboxes Exalted needs and how many of your boxes are spare, ready to open or sell.
- **Learns the real numbers:** after each turn-in it checks how much reputation you actually got, racial bonuses included, separately for each character. If a turn-in gives no reputation, Ravenbook notes that this turn-in stops at your current standing. Until then the starting numbers carry a "?".
- **Where junkboxes drop:** each Pick Pocket cast is logged by mob level and by mob name, along with the junkboxes it brings. You get drop rates per 100 picks, a list of the best mobs for Heavy Junkboxes, and the number of Heavy Junkboxes per hour of picking. That rate gives an estimated time to Exalted.
- **One line per Heavy Junkbox:** "Heavy Junkbox: 23 held = 4 turn-ins; 310 more to Exalted." Never shown in combat, and you can turn it off.
- **Tooltips:** Heavy Junkboxes and Syndicate Emblems show what they are worth to you. Other junkboxes show that Ravenholdt takes Heavy ones only.
- **Your characters:** a list of your rogues and of any character holding emblems or Heavy Junkboxes, with their standing.

## Commands
`/raven` (window: Plan, Picks, Alts) · `/raven status` · `/raven picks` · `/raven alts` · `/raven alert on|off` · `/raven sound on|off` · `/raven tip on|off` · `/raven gain emblem|box <rep>` · `/raven cap emblem|box <standing>|auto` · `/raven reset picks` · `/raven off|on` (pause on this character) · `/raven help` (`/ravenbook` always works; `/raven` only when no other addon uses it)

## Good to know
- Ravenbook does not read the combat log. It reads your reputation, your bags, your own Pick Pocket casts and your own loot lines.
- The starting turn-in values (1 emblem = 100, 5 Heavy Junkboxes = 50) come from Wowhead. The standing where emblems stop counting is a guess (Revered) until your first turn-in confirms it. You can set both by hand.
- Login is quiet, the window opens only when you ask, and Esc closes it. Nothing is sent to anyone. Free and open source (MIT).
