# Oddsbook: bad luck, or did the drop rate change?

**Counts what your corpses, skinnings, herbs, veins and fishing catches hold, then tells you honestly whether a dry farm is plain bad luck or a real change: the rate before a day you pick against the rate since, the first hour of farming against later, and the rate a guide promises against what you got.**

After a hotfix the Forever forums fill up with the same question: "Drop rates are ridiculous now", "Why are you shadow nerfing Ironweb Spider Silk?", "Was Herbalism changed?", "they just stopped dropping after an hour". Some of it is a real change and most of it is luck, and nobody can tell which from memory. Oddsbook keeps the receipts and does the sums for you, with the counts shown next to every number.

## What it does
- **Counts every loot once:** each corpse, skinning, pick pocket, herb or mining gather and fishing catch, with the items it held. Area loot is split per corpse. A corpse opened twice counts once; a vein mined three times counts three gathers on one node.
- **Then vs now:** the rate before a day you choose (Today, 3 days, 7 days, or `/odds since 12-08`) against the rate since, with an exact test: "lower now; luck alone would make a gap this big about 1 in 125 times". When many items are compared at once the verdicts are corrected for that, so a few unlucky items are not called a nerf.
- **First hour vs later:** tests the "drops stop after an hour of farming" theory on your own farming sessions.
- **The rate a guide gives:** `/odds expect felcloth 6` and Oddsbook says whether your numbers fit 6% or not. Useful from the first day, before you have any history of your own.
- **Dry streaks:** how rare your current dry spell is at your own usual rate, and how many more kills a 90% chance of one takes. For watched items (and items your quests need) one line after combat when the streak gets rarer than 1 in 20.
- **Yield:** how often a node gives a single herb or ore, before and since.
- **Quest items done right:** they count only corpses looted while one of your quests still needed them, because the game hides them otherwise.
- **Copy report:** a plain text summary for a forum post or a ticket.

## Commands
`/odds` window · `/odds <creature, node or item>` · `/odds since today|3d|7d|12-08` · `/odds expect <item> <percent>` · `/odds watch <item>` · `/odds unwatch <item>` · `/odds report [name]` · `/odds alerts on|off` · `/odds status` · `/odds forget <name>|all` · `/odds off` / `/odds on` · `/odds help` (`/oddsbook` works too; `/odds` is only taken if no other addon uses it)

## Good to know
- It never guesses. With fewer than 20 loots on either side or fewer than 3 drops it says "not enough data yet" and what is missing, never a confident 0% or 100%. It says "1 in 125", not "proof": luck can still do it.
- A loot window the game has not finished loading, or that holds a hidden value, is skipped as a whole instead of half counted. `/odds status` shows how many were skipped.
- Honest limits: a corpse with nothing to loot cannot be counted, and group loot rules can hide items (Oddsbook warns when one period was mostly in a group and the other was not). Different mob levels can change rates too.
- Read-only: it reads the loot window and never loots, moves or deletes anything, touches no protected function and never posts in chat.
- Quiet: nothing in chat at login, nothing opens by itself, the window has a close X and closes with Esc. `/odds off` pauses this character (loot is still counted quietly).
- Account-wide records, kept for 90 days per day and in one "older" bucket after that. Everything stays on your computer. It reads no combat data, so it works under Forever's addon limits.
- Tested with 180+ automated checks. Free and open source (MIT).
