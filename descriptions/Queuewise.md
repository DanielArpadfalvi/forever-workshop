# Queuewise: can I leave the battlemaster room?

**Learns how long your own battleground queues take, per battleground, bracket, faction and time of day. When you queue, it tells you how long you most likely have before the pop ("at least 9 min in 4 out of 5 past queues"), so you can go and do something instead of staring at the wall.**

On WoW: Forever you queue for a battleground at a battlemaster, and most players then stand next to him until it pops, on their phone, because nobody knows how long it will take. The game's own estimate is often far off. But you do not have to stay: the queue keeps running while you travel, and after the match you come back to where you accepted the invite. What you are missing is a number you can trust. Queuewise builds it from your own queues.

## What it does
- **Records every queue:** battleground, level bracket (10-19 ... 50-59, 60), faction, alone or as a group, hour of day, the game's estimate, and when it popped. A queue you left before the pop still counts ("it took longer than 9 min"), so the numbers are not too optimistic.
- **The queue card:** when you queue, a small card shows how long that queue usually takes, how long you most likely have from now, and how the time already waited changes that. It updates once a second while it is open.
- **Fair comparisons:** recent queues, queues around this hour and queues made the same way (alone or as a group) are preferred whenever there are enough of them.
- **Missed invites:** an invite that runs out while you are away is counted and named in chat. An optional sound (and taskbar flash) reminds you 45 and 15 seconds before an open invite runs out.
- **History window (`/qw`):** your queues now, then every battleground you queued for: number of queues, median wait, the usual range, invites missed, queues left early, the fastest and slowest time of day, and whether the game's estimate was too short or too long for you.
- **`/qw plan 20`:** the chance that your queue pops within the next 20 minutes, given how long it has waited already.
- **Guild pop times (opt-in, `/qw share on`):** guildmates who use Queuewise share one line per pop: battleground, bracket, faction and wait. No names. The card then shows "Guild: 2 pops in the last hour".
- **Deserter:** `/qw status` shows how long Deserter has left.

## Commands
`/qw` window · `/qw status` · `/qw plan <minutes>` · `/qw history` · `/qw missed` · `/qw auto on|off` · `/qw nag on|off` · `/qw share on|off` · `/qw notes on|off` · `/qw test` · `/qw clear` · `/qw off` / `/qw on` · `/qw help` (`/queuewise` works too; `/qw` is only taken if no other addon uses it)

## Good to know
- Read-only: Queuewise reads the battleground queue status. It never accepts, declines or leaves a queue for you and touches no protected function. It never posts in chat.
- It never guesses. With fewer than 3 recorded pops it says "not enough history yet", never "0 min". A wait longer than any pop you have seen gets "no estimate". An invite counts as missed only when its timer actually ran out; a queue that disappeared during a loading screen is not counted as left.
- Quiet: nothing in chat at login. The card never opens in combat, hides when a fight starts and comes back afterwards. It has a close X, closes with Esc and stays closed for that queue. `/qw auto off` replaces it with one chat line. `/qw off` pauses everything on this character.
- Survives `/reload`: a queue that was running keeps its full wait.
- Guild sharing is off until you turn it on. Incoming reports are accepted only on the guild channel, from names in your guild roster, of your own faction, and they fade after an hour.
- Everything else stays on your computer. It reads no combat data, so it works under Forever's addon limits.
- Tested with 180+ automated checks. Free and open source (MIT).
