# Everwise: one window for a day on WoW: Forever

**XP per hour and time to the next level, quest items several quests need, durability, bag space, gold by source, expiring mail, crafting cooldowns, what your group's levels cost in kill XP, the server's shutdown countdown, and every character you have, in one window with one quiet notice list. Everwise bundles seventeen Forever Workshop addons into nine modules you can turn on or off one by one. It only reads; it never buys, sends or posts anything.**

Each Forever Workshop addon does one thing. After a while that is a lot of slash commands, a lot of small windows and a lot of chat lines at login. Everwise is the same tools in one place: a Home tab that says what matters today, one notice list for all of them, one chat rule (nothing in combat, nothing in the first seconds after a loading screen, at most one line every 3 seconds), and one settings page.

## Home
- **Today:** one line per module, for example "Bags: 6 of 80 free", "Gold today: +12g 40s, -3g 10s (net 9g 30s)", "Cooldowns ready: Mooncloth (Ann)".
- **Notices:** the last 50 notices of every module, newest first. A notice with the same text is not repeated within 10 minutes, and notices from a module whose chat you switched off still land here.
- A minimap button (drag it around the edge) and `/ew` open the window. Esc, the X and Alt+Z close it. It never opens in combat on its own.

## Levelling tab
- **Levelling** (from DingDiary, Breather and Campwise): XP per hour, the time to the next level, how your play splits into fighting, resting and everything else, rested XP with the time until it is full in an inn and outside, and a page for every level (time played, zones, quests vs kills). When you log out or camp it says how much rested XP you will have when you come back.
- **Quest items** (from Tallywise): items several quests in your log need at the same time, so turning in one quest does not quietly take what another needs. `/ew tally if <quest>` says what a turn-in takes from your other quests, and it counts your bank too.

## Gear tab
- **Durability** (from Wearwise): your most worn item, a notice at 30% and at 10%, the repair cost (the exact total at a repair vendor), and how fast your gear wears per hour of play.
- **Bags** (from Stowwise): free slots, the room you can make by merging stacks, moving items into special bags or selling greys, and a notice when only a few general slots are left (never while a vendor, mailbox or bank is open).

## Money tab
- **Gold by source** (from Goldflow): loot, quests, vendor, repairs, trainer, flight, mail, auction sales and trades, for this session, today and the last 7 days. A change is only put on a source when a window or event says where it came from; anything else is "other", never a guess.
- **A goal** (from Savewise): `/ew goal 90g Mount` shows how far you are, your rate per hour of play (time away from the keyboard does not count) and when you get there at that rate. One line when you reach it.
- **Trades** (from Tradebook): every finished trade, what you gave and what you got, and `/ew money trades <name>` for the ones with one player.

## Mail tab
- **Mailboxes** (from Mailclock): what is in each character's mailbox and when the first item or gold expires. At login one line says when a mailbox on any character has something expiring within 3 days.
- **Restock** (from Restock): a list of what you want to carry (arrows, reagents, food). At a vendor that sells them, one line says what you are short of and what it costs there. Everwise never buys anything for you.

## Professions tab
- **Crafting cooldowns** (from Cooldowner): Mooncloth, transmutes and the other cooldown recipes on all your characters, with one line at login when some are ready. All transmutes share one timer and show as one line.
- **Profession caps** (from Skillcap): one line when a profession is 5 points from its cap (75, 150, 225) and again when it reaches it, with the rank to learn next, where to learn it for Cooking, First Aid and Fishing, and the level it needs.

## Group tab
- **Kill XP and the 12-level rule** (from Gapwise): on WoW: Forever nobody gets kill XP in a dungeon while a member is more than 12 levels above the enemy, and outside that kill XP is shared by level. Everwise says what the group's levels cost in the dungeon you are in, or one you plan with `/ew group plan <dungeon>`, and warns once, out of combat, when the spread costs kill XP.
- **Server shutdowns and restarts** (from Closewise): the server's own notice becomes a countdown that survives `/reload`, with notices at 10, 5, 2 and 1 minute, and what still fits: your Hearthstone, a rested area. `/ew restart <minutes>` sets one by hand if you saw the notice before you logged in. Every notice is logged.

## Alts tab
- **All your characters** (from Altwise and Hearthbook, with the Professions and Mail data): one grid with level, gold, rested XP, where the Hearthstone is bound and when it is ready, ready crafting cooldowns, expiring mail, worn gear, free bag slots and when you last played each one. Rested XP of the others is marked as an estimate since they logged out. At an innkeeper it says when you are already bound there.
- `/ew forget <character>` asks first, and the Forget button asks Yes or No.

## Commands
`/ew` window · `/ew help` · `/ew status` · `/ew modules` · `/ew module <id> on|off|auto` · `/ew chat <id> on|off` · `/ew notices` · `/ew clear` · `/ew minimap on|off` · `/ew off` / `/ew on` (pause on this character)

`/ew level` · `/ew level last` · `/ew tally` · `/ew tally if <quest>` · `/ew tally mute <item>` · `/ew gear` · `/ew bags` · `/ew bags warn <n>|off`

`/ew money` · `/ew money today|week|reset` · `/ew money trades [name]` · `/ew goal <amount> [name]` · `/ew goal clear`

`/ew mail` · `/ew mail add <item> <count>` · `/ew mail remove <item>` · `/ew prof` · `/ew prof forget <recipe>`

`/ew group` · `/ew group plan <dungeon>` · `/ew group <level>` · `/ew group dungeons` · `/ew group history` · `/ew restart <minutes>` · `/ew restart clear`

`/ew alts` · `/ew forget <character>`

`/everwise` always works. Everwise only takes `/ew` if no other addon is using it. Module ids: level, tally, gear, bags, money, mail, prof, group, alts.

## Works with the standalone addons
Everwise bundles these Forever Workshop addons. Installing both is safe: when the standalone addon is loaded, the matching Everwise module turns itself off ("handled by ...") so you never get the same notice twice. `/ew module <id> on` overrides that if you want.

| Module | Standalone addons |
|---|---|
| level | DingDiary, Breather, Campwise |
| tally | Tallywise |
| gear | Wearwise |
| bags | Stowwise |
| money | Goldflow, Savewise, Tradebook |
| mail | Mailclock, Restock |
| prof | Cooldowner, Skillcap |
| group | Gapwise, Closewise |
| alts | Altwise, Hearthbook |

Some parts of the standalone addons stay there: Everwise keeps the core of each and leaves out extra windows, tooltips, sounds, chat posting and auto-buying.

## Good to know
- Read-only: it buys, sells, sends and posts nothing, uses no protected function and reads no combat log, so it works under Forever's addon limits.
- Unknown is never zero: a value the game hides or has not loaded yet is shown as unknown, and the notice that depends on it waits.
- Quiet: nothing in chat in combat or in the first seconds after login or a loading screen; things you already had at login are not news. Every module's chat lines can be switched off and still land in the notice list.
- Nothing runs while you are idle: no timers tick in the background.
- Tested with 950+ automated checks, including every event fired with hidden values. Free and open source (MIT).
