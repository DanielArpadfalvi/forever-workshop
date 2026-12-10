# Slotwatch: never get stuck at the instance cap

**"You have entered too many instances recently."** Every dungeon farmer and every group that resets a lot has seen it, usually at the door, with the whole group waiting. Slotwatch counts your instances, tells you how many you have left this hour and exactly when the next one frees up, and shows the same for everyone in your group before the leader resets.

## What it does
- **Your count, live:** ten pips for the hourly cap, how many are used, and the clock time the next slot frees up ("next free slot at 21:43, in 12m"). Warns you when only a few are left.
- **Counts like the server does:** only a *new* instance counts. Zoning in and out, a loading screen inside, or coming back to the same dungeon within 30 minutes does not. A reset, a new group leader or an expired instance does.
- **Account-wide:** your alts share the same count, just like the real cap.
- **Learns from the server:** when the game says "too many instances", Slotwatch marks you as capped. If its own count was lower (for example you played on another PC), it says so honestly instead of pretending.
- **Group board:** everyone with Slotwatch shares their count. The leader sees who is at the cap and for how long, and who does not have the addon.
- **Safe reset button:** the leader's Reset button first warns if someone could not enter a fresh instance, and resets only on a second click.
- **Optional daily cap:** if your game version also has a daily limit, set it with `/sw daycap 30`.

## Commands
`/sw` window · `/sw status` · `/sw check` (ask the group) · `/sw post` (post the board to party or raid chat) · `/sw reset` · `/sw cap 10` · `/sw daycap 0` · `/sw warn 2` · `/sw add` / `/sw undo` (fix the count by hand) · `/sw clear` · `/sw help`. `/slotwatch` always works; the short `/sw` is used only if nothing else (such as the game's stopwatch) already has it.

## Notes
- The hourly cap defaults to 10, the number most players and addons report for Forever. If the real number differs, change it with `/sw cap`.
- Instances entered while Slotwatch was not running are not counted; add them with `/sw add`.
- Only `/sw post` or the Post button writes to party, raid or instance chat (never during a boss-encounter chat lock). Group data travels as hidden addon messages and is accepted only from members of your current group. Nothing happens in combat.
- No personal data is collected. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Muster · Watchers Ledger · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
