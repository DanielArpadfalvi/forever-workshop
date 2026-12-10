# Pacekeeper: will we finish tonight?

**Raid nights end at a fixed time; bosses do not.** Pacekeeper tells the raid leader, at every kill, whether the raid will finish before the planned end, and by how much it is over. It counts bosses and wipes, leaves breaks out of the maths, and gives the whole raid a shared break timer.

## What it does
- **Projected finish:** after the first kill, the average time per boss (breaks left out) times the bosses still alive gives the time you will finish. Green "on pace for 23:00", or red "25m over".
- **Planned end:** set it once with `/pace end 23:30`; times after midnight work too.
- **Boss count:** taken from the game's own lockout info when it has it, learned from your clears, or set by hand (`/pace bosses 8`). Onyxia is known.
- **Kills and wipes:** every boss with its kill time, fight length and wipes before the kill, from encounter events. The combat log is never read.
- **Shared break timer:** one click posts "Break 5 min, back at 21:35" to the raid and starts a countdown for everyone with Pacekeeper, with a one-minute warning. A pull ends the break early.
- **History:** the last raid nights with kills, wipes and length.
- **Automatic:** a night starts when you enter a raid or pull a boss, and ends 20 minutes after you leave.

## Commands
`/pace` window · `/pace status` · `/pace end 23:30` · `/pace bosses 8` · `/pace break 5` · `/pace post` · `/pace start` · `/pace stop` · `/pace history` · `/pace help` (also `/pacekeeper`)

`/pacekeeper` always works. The short `/pace` is used only if no other addon has it.

## Notes
- Only the Break button, `/pace break` and `/pace post` write to raid chat. Breaks travel to other Pacekeeper users as hidden addon messages.
- The projection assumes the remaining bosses take as long as the ones you killed. Early bosses are often faster, so treat it as a guide.
- No personal data is collected. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Muster · Watchers Ledger · Slotwatch · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
