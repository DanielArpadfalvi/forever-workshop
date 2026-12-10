# Creditward: did that quest step count?

**Watches your own quest steps and tells you once, out of combat, when one did not count: an accepted quest that never reached your log, a turn-in that did not go through or did not stick, a quest you already completed still sitting in your log, finished objectives on a quest that is not complete, quest items in your bags that the quest does not count, and quests or progress lost since your last logout. Keeps ticket-ready text.**

WoW: Forever players keep running into quest steps that silently did not count. In one report the egg for "The God Hakkar" was used and the objective showed 1/1, but the quest did not complete. After a forced layer change, a finished chain quest came back into the log next to the next quest in the chain, and the player did not know whether dropping it was safe. An accepted quest never showed up in the log. A shared escort quest was not added for one party member, and the escort then failed only for them. After a disconnect, one player had to redo a quest and also lost a flight path. The game says nothing in any of these cases, so you find out much later, when the next step does not work. Creditward tells you while you are still nearby.

## What it does
- **Accepted, not in the log:** after you click Accept (or accept a quest a group member shares), it checks the log 8 seconds later and again at 20 seconds. If the quest is still not there, you get one line. If the quest turns up later, you get a line saying so.
- **Turn-in did not go through:** you clicked Complete, but 20 seconds later the quest is still in your log and the game reported no turn-in.
- **Turned in, did not stick:** a minute after a turn-in, the game still does not list the quest as completed. It looks again after five minutes. Only quests that were in your quest log are judged; turn-in-only quests (Runecloth and the like) never are.
- **Already completed, still in the log:** a quest you turned in (as Creditward saw it on this character) is back in your quest log, and the game lists it as completed. Creditward reads this twice, 30 seconds apart, before saying anything.
- **Objectives done, quest not complete:** every objective shows done, but after five minutes and two reads the quest is still not marked complete. Quests without listed objectives are never judged.
- **Bags hold more than the quest counts:** for example, *Your bags hold 5 Fine Moonstalker Pelt, but "A Lost Master" counts 2/5.* This must hold for a minute. It is never checked while a trade, bank, mail, merchant or loot window is open.
- **Progress lost:** at login Creditward compares your quest log with your last logout and notes quests and progress that are gone, a common sign of a rollback after a disconnect. Optionally (`/credit back on`, off by default) it also notes kill, object and event counts that go down while you play; some quests reset their counters by design, so this is off unless you want it.
- **What to try:** for each issue, the window gives cautious advice taken from what players reported, plus a **Ticket text** button: quest ID, character, zone, level, time, the objectives at that moment, and how many logins have passed since.

## Commands
`/credit` window · `/credit check` · `/credit status` · `/credit last [n]` · `/credit ticket [n]` · `/credit test` · `/credit alert on|off` · `/credit fixed on|off` · `/credit login on|off` · `/credit sound on|off` · `/credit back on|off` · `/credit ignore <questID>` · `/credit forget <questID>` · `/credit clear` (type it twice) · `/credit off` / `/credit on` · `/credit help` (also `/creditward`)

## Good to know
- Read-only: Creditward never accepts, completes, shares or abandons a quest, and never moves an item. Its hooks on the quest window buttons only take notes after the game has done its own work.
- "Unknown" is never "missing". If the log has not loaded or a read fails, Creditward says nothing. The same goes when a collapsed header hides quests, and when the log is empty right after login. Daily and repeatable quests are never judged as completed. When the game itself refused a step (for example "Your quest log is full" or "Inventory is full"), Creditward does not report it.
- Every verdict waits out a grace period and needs a second read, so short glitches are not reported.
- Quiet: nothing appears in chat at login or after a loading screen. Nothing is said in combat; lines wait until combat ends. Several issues at once become a single summary line. Nothing opens by itself. The window and the ticket box have a close X and close with Esc.
- `/credit off` pauses it on this character, and the options turn each kind of line off. The sound is off by default.
- Creditward cannot see what the server will do. It reports what your quest log shows and leaves the decision to you.
- Everything stays on your computer. It sends nothing, posts nothing and reads no combat data, so it works under Forever's addon limits.
- Tested with 237 automated checks in each of four API modes. Free and open source (MIT).
