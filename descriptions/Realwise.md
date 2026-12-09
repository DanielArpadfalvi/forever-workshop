# Realwise: which bosses still pay you a Real today?

**Tracks Tarnished Undermine Reals across all your characters. It shows which dungeon bosses still drop one for you before the daily reset, how close you are to the cap, and how many days until you can afford the item you are saving for. It learns all of this from your own loot and from the vendor's price list.**

Every level 55+ dungeon boss drops Reals once per day per character, and resetting the instance does not bring them back. The game does not show which bosses have already paid out today, how many Reals each of your alts has, or how long you still need to farm for a 100 Real belt. Players end up keeping track in their heads or in a browser tab. Realwise tracks it in-game, without you entering anything.

## What it does
- **Today:** a list for each dungeon of the bosses that have paid you today and those still open, with how many Reals each one drops. It also shows your balance, the time until the daily reset, and how many Reals you have gained today. Dungeons with the most open Reals are listed first.
- **The cap:** if the open Reals would take you over the cap, Realwise tells you how many you would lose, so you know to spend some first.
- **On entering a dungeon:** one line in chat, such as "Scholomance: 2 of 3 bosses you know still pay you today (4 Reals)". It does not repeat inside the same dungeon. It stays silent in combat, after a /reload, and while you are logging in.
- **A Real left behind:** if you close a boss's loot window without taking the Real, you get one line telling you, and why if you are at the cap.
- **Characters:** every character's balance, open Reals and goals, as of that character's last login. Characters below the lowest level that has looted a Real are marked.
- **Goals:** open Pix Xizzix in Booty Bay once and Realwise reads the vendor's own prices. You can then pick items as goals from the window or with `/reals goal <name>`. It shows how many Reals you still need and how many days that takes at your own pace. It also warns when a goal costs more than the cap, so you would have to buy in steps.
- **Tooltips:** vendor items show the price, your balance and which alts already have enough. A boss you know shows whether it has paid you today. The Reals currency tooltip lists every character's balance.

## Commands
`/reals` window · `/reals today` · `/reals alts` · `/reals goal <link, ID or name>` · `/reals goal clear [item]` · `/reals goals` · `/reals shop` · `/reals notify on|off` · `/reals tooltip on|off` · `/reals cap <number|auto>` · `/reals id <currency ID|auto>` · `/reals forget <character>` · `/reals forgetboss <npc ID>` · `/reals status` · `/reals test` · `/reals off` / `/reals on` · `/reals help`

`/realwise` always works. Realwise only takes `/reals` if no other addon is using it.

## Good to know
- Read-only: Realwise reads your currency, the loot window, your instance and the vendor's list. It never loots, buys, moves or clicks anything, and it uses no protected function.
- It learns as you play. A boss is learned the first time its loot gives you a Real, and is marked as paid only when you actually take the Real. Until a boss has dropped a Real for you, it is not listed. The full-clear totals that players report are shown as reports, not as facts.
- Paid bosses free up again at the game's daily reset. The paid state survives /reload and logout. If the client does not report the reset time, Realwise assumes the next midnight UTC and says it is an assumption.
- It never guesses. If your balance can't be read, it shows as unknown, not as zero. Your pace needs at least 3 finished days with Reals; until then it says "not enough data".
- Quiet: nothing appears in chat at login. The window opens only when you ask, has a close X, and closes with Esc. It does not open in combat and is not redrawn during combat. `/reals off` pauses it on this character.
- It reads no combat data, so it works under Forever's addon limits.
- Tested with 290+ automated checks. Free and open source (MIT).
