# Respecwise: what does your next respec cost, and when does it get cheaper?

**A price clock for unlearning talents. Respecwise reads the price the trainer asks, keeps the step-down clock for each character, and shows beside the confirmation what waiting would save. It also covers the dual-spec and legacy-talent catches, plans several respecs, keeps receipts and lists your alts.**

On WoW: Forever, unlearning talents costs 1g, then 5g, then 10g, and 5g more each time up to 50g. The price falls back one step for every week without a respec, counted from your last respec and not from the Tuesday reset. The game shows the price only once the trainer asks for it. The forum is full of the same questions (December 2026): "is it 7 days from now till it decays? How much does it decay?", "Respec costs not resetting weekly?", "Do respec costs drop weekly?", and "Maybe it should be explained clearly in game." With classes retuned every few days, many players respec far more often than they planned. Respecwise answers those questions for your own characters.

## What it does
- **The price clock:** the price now, the date of each step down, and the date it is back at the bottom, for each character. It starts the first time you see the price at your trainer (Cancel is fine). For a respec you made before installing it, type `/rsp paid 15 3` (15g, three days ago).
- **Beside the trainer's confirmation:** a small panel under the popup shows this respec's price and the next one, and what waiting saves ("10g in 2d 5h, saves 5g"). After you pay it turns into a receipt.
- **Dual spec:** both specs share one price, so unlearning one raises the other. The panel says so before you click.
- **Legacy talents:** they have their own price. With the Talented perk the trainer first wants your class talents unlearned (both specs). The panel adds that up for you.
- **Plans:** `/rsp when 5` gives the date it costs 5g or less. `/rsp plan 3` compares three respecs now, one a week, and three from the bottom.
- **Receipts:** every respec with the price, the date, the spec and your old build (for example 31/20/0). Free resets by the game (hotfix refunds) are listed too, and they do not raise the price.
- **All your characters:** `/rsp alts` shows each character's price and next step down.
- **It learns the rule:** each price you see checks the clock. A price the ladder does not have is added to it. Respecwise also narrows down how long a step really is, so if a hotfix changes the rule, it adapts and tells you.
- **A trainer hint:** opening a trainer that offers a respec gives one chat line with the price and the next drop. You can turn it off.

## Commands
`/rsp` window · `/rsp status` · `/rsp when <gold> [legacy|pet]` · `/rsp plan <n> [legacy|pet]` · `/rsp seen <gold> [legacy|pet]` · `/rsp paid <gold> [days ago] [legacy|pet]` · `/rsp history` · `/rsp alts` · `/rsp model` · `/rsp test` · `/rsp auto on|off` · `/rsp hint on|off` · `/rsp sound on|off` · `/rsp forget yes` · `/rsp off` / `/rsp on` · `/rsp help` (`/respecwise` always works; `/rsp` only when no other addon uses it)

## Good to know
- Respecwise never clicks Accept or Cancel for you and touches nothing protected. You pay with the game's own button, as always.
- Dates for a character whose last respec it never saw are the latest the step can come, marked "by". One `/rsp paid` makes them exact.
- The weekly step and the ladder are what players and the trainers show as of December 2026. Respecwise checks them against every price you see and corrects itself.
- Quiet: nothing in chat at login. Nothing opens in combat. Every window has a close X and closes with Esc. `/rsp auto off` swaps the panel for a chat line, `/rsp hint off` stops the trainer line, sound is off unless you turn it on, and `/rsp off` pauses it on this character.
- Everything stays on your computer. It sends nothing and reads no combat data, so it works under Forever's addon limits.
- Tested with 180+ automated checks. Free and open source (MIT).
