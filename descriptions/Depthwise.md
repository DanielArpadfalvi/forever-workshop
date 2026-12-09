# Depthwise: can your guild field its raids?

**Counts your guild's active level 60s by role, tells you how many 10, 20 and 40 player teams you can fill now, roughly when you can fill the next one at the pace your members are levelling, and which roles to recruit. It reads the guild roster only.**

On WoW: Forever the raids have fixed sizes: 10 (Barrow Deeps), 20 (Hyjal) and 40 (Onyxia). Most guilds are still levelling. Guild leaders ask the same questions every week. Do we have enough tanks and healers at 60? Can we run a second Barrow Deeps group? When can we try Onyxia? Should we recruit, and for which role? The roster shows levels one by one and answers none of these. Depthwise adds them up.

## What it does
- **Raid teams now:** how many 10, 20 and 40 player teams your active 60s can fill, with the tank and healer minimums you set. It runs an exact check that every seat can be filled by a different player, not a guess from totals.
- **Players, not characters:** alts are linked to their main, so one person counts once. It also shows how many teams you could run on different nights with alts.
- **Declared roles first:** it reads role words in public and officer notes ("tank", "MT", "healer", "resto", "dps"...) and roles you set with `/depth role`. Druids, paladins and shamans who declared nothing are counted as "could tank or heal" by class. Both numbers are shown, so you can see how much depends on guesses.
- **The next team:** for each member close to 60 it measures their levelling pace over the last 14 days, as you saw it. It shows a date range for reaching 60, and when that gives your guild one more 10, 20 or 40 player team. It also shows the date if everyone levels at the slow end.
- **What to recruit:** set a goal (for example `/depth goal 40` or `/depth goal 10x2`). Depthwise shows what is missing now, and what is still missing once the members close to 60 get there, as tanks, healers and players. One click puts a recruitment line in a copy box, for example: `<Iron Wake> is recruiting for 40-player raids: 1 tank, 2 healers and 3 more players. Whisper me for details.`
- **Window (`/depth`):** teams, active 60s by class, how the numbers are counted, and everyone between 40 and 59 with their forecast.

## Commands
`/depth` window · `/depth teams` · `/depth soon` · `/depth who <name>` · `/depth role <name> tank|heal|dps|clear` · `/depth alt <alt> <main>` (or `main` / `clear`) · `/depth need <10|20|40> <tanks> <healers>` · `/depth goal 40` or `10x2` · `/depth recruit` · `/depth active <days>` · `/depth notes on|off` · `/depth rank exclude|include <rank>` · `/depth ranks` · `/depth test` · `/depth clear` · `/depth off` / `/depth on` · `/depth help` (`/depthwise` works too; `/depth` is only taken if no other addon uses it)

## Good to know
- Read-only: it reads the guild roster. It never sends anything, posts in no channel, sends no addon messages and changes no notes or ranks. Your guild members do not need the addon. The recruitment line goes into a copy box, and you post it yourself.
- Forecasts are ranges, not promises. They come only from levels you saw while you were online, need 3 readings over at least 2 days, and are left out for members who were not online lately or gained no level for 3 days. Levels are weighted with the classic experience curve, and each of your own characters corrects that curve for the levels it plays.
- Unknown is not zero. A roster that did not load fully is not read at all. A member missing from one read is not marked as gone until a second full read 10 minutes later. Members whose last-online time is unknown are counted and the window says how many.
- The minimums (by default 10: 2 tanks and 3 healers, 20: 3 and 5, 40: 4 and 10) are a rule of thumb. Set your own with `/depth need`. Leave out social or bank ranks with `/depth rank exclude`.
- Quiet: nothing in chat at login. No roster reads and no windows in combat. The windows have a close X and close with Esc. `/depth off` pauses it on this character.
- The notes themselves are not stored, only the role or alt link read from them. Everything stays on your computer. Tested with 200+ automated checks. Free and open source (MIT).
