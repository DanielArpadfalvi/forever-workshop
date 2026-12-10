# Carrybook: who paid for the run?

**A ledger for level 60s who sell their time: quest runs for levelers, a paid tank or healer spot, a dungeon clear. Add the customers with the agreed price, and every completed trade with one of them counts by itself. You see who paid, who still owes what, who left the group with money open, and old debts the moment that player groups with you again.**

Since the dungeon XP change, level 60s on WoW: Forever sell "quest runs" through Shadowfang Keep, Scarlet Monastery and the rest, and tanks and healers charge for spots in pre-raid dungeons. The game has no way to keep track of those deals: five customers, two of them paid half up front, one paid by mail, one left after the last boss, and the warrior who helped you wants his share. Carrybook keeps that sheet for you.

## What it does

- **A run per service:** `/cb start SFK quest run 15g` opens a run with a price. Save prices once with `/cb setprice` and they fill in by themselves.
- **Customers:** add your target, your whole group at once, or a name, each with the run price or their own.
- **Trades count by themselves:** when a trade with a customer completes, the gold is booked as a payment (or a refund when you give gold back). Only completed trades count: a cancelled trade, or one the game did not confirm, writes nothing. Items in a trade are left alone.
- **Who still owes:** the window shows each customer's price, what they paid and what is open. Paid in part, paid in full, or paid above the price, each at a glance.
- **Left with money open:** when a customer has been out of your group for 20 seconds with money still open, you get one line. Zoning, a reload or you leaving the group yourself never counts as them leaving.
- **Old debts:** money still open after a run ends is remembered. When that player joins your group again, one line tells you how much and for what. A later trade from them pays what is open in the current run first, then their oldest debt.
- **Crew split:** add the players who carry with you and their share; Carrybook shows what each one is due from what the customers paid, and gold you hand them is booked as their payout.
- **Polite reminders, only on your click:** the Remind button whispers one customer what is open ("15g as agreed, 7g 50s received, 7g 50s still open"). Post price puts your price line in party or instance chat. Nothing is ever sent by itself.
- **History and averages:** what each service brought in, per run and per hour, once you have at least three runs of it.

## Commands

- `/cb`: the window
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

## Good to know

- Carrybook never trades, invites, kicks or posts on its own. Whispers and the price line go out only when you press the button or type the command.
- A trade with someone who is not on any list is ignored. Gold from an old customer who owes nothing is some other deal and is not booked.
- If the game hides the trade partner's name or the gold amount, nothing is guessed: Carrybook tells you and you can add it with `/cb paid`.
- Nothing opens in combat; lines that come during a fight wait until it is over. Login is silent. The window closes with Esc.
- `/cb` is only claimed if no other addon uses it. `/carrybook` always works.
- The ledger stays on your computer. Each character has its own runs; `/cb owed all` lists open money on all of them, with how old it is.
- Free and open source (MIT). No personal data is collected.
