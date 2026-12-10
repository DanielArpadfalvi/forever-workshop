# Recapwise: what killed you, without a combat log

**Forever has no combat log, so a death usually leaves one question: what happened? Recapwise keeps the last seconds and answers it.**

When you die, a window opens with a short recap of the last 10 seconds: how much damage you took and of which school, the biggest hit, crits and crushing blows, the heals that landed, how fast your health fell, who was attacking you, and the debuffs you had. When a party member dies, you get one line in chat, and the full recap is one command away.

## What it shows
- **The damage:** total in the last 10 seconds, split by school (Physical, Fire, Shadow...), the biggest hit, crits, crushing and glancing blows, and what you dodged, parried or resisted.
- **The heals:** how much healing landed in those seconds.
- **The speed:** "Health: 100% to 0 in 3.5 s", from the highest point to the end.
- **Who:** the enemies that were targeting you, with their count, level and elite status (read from enemy nameplates, so turn those on).
- **Debuffs:** what you had on you when you died, with stacks.
- **A timeline:** every hit, heal and avoid of the last seconds with your health after it.
- **Careful hints:** only when the numbers say so, for example "3 enemies were on you at once", "Shadow Priest was level 25, far above you, so it could hit with crushing blows", "75% of the damage was Shadow", or "No heals landed on them" for a party member.
- **History:** your last 30 deaths with zone and level, and your most frequent killer.

## Commands
`/recap` window with your last death · `/recap list` · `/recap <n>` · `/recap share` · `/recap popup` · `/recap party` · `/recap clear`

## Notes
- Built on what the client gives without a combat log: the damage and heal events on you and your party, health, and enemy nameplates. Damage from enemies you cannot see on a nameplate still counts; only the attacker's name is missing then.
- When the game hides combat numbers from addons, the recap says so instead of guessing, and gives no hints built on incomplete numbers.
- Nothing is posted by itself. **Share** sends one line about a death to party, raid or instance chat, only when you click it, and not while the game locks chat during a fight.
- `/recapwise` always works; the short `/recap` is used only when no other addon has it.
- Tested with 167 automated checks. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Packwise (pull sizes) · Epitaph (tombstones) · Prepwise (raid consumables) · Cuewise (accessibility cues) and many more at forever-workshop.pages.dev
