# Fieldbook: battleground history

**Every battleground you finish, in one book.** Win or loss, how long it took, the honor you earned, and the whole end-of-match scoreboard with every column the game shows: killing blows, honorable kills, deaths, honor, damage, healing and the map's own stats like flag captures, bases assaulted or totems captured.

## What it does
- **One short line per match:** `W WSG 18:42 +412 honor · KB 5 HK 31 D 2 · Dmg 85k Heal 3.1k · Flag Captures 2`.
- **The full scoreboard, kept:** click a match to see the table from the end of the game again, for both teams, sorted by any column. Your row is marked.
- **Real honor:** what your honor actually went up by, including the end-of-match bonus, with the scoreboard value as a fallback.
- **Every result counts:** wins, losses, draws and games you left early, so your win rate is honest.
- **Stats per battleground:** games, wins and losses, win rate, average length, honor per hour, average and best killing blows and honorable kills, and your current streak.
- **Filters:** this character or all characters, wins or losses, one battleground or all.
- **A line in your chat after each match** with your place on the honorable kill board (only you see it; turn it off with `/fb summary`).
- **Built for Forever:** Warsong Gulch, Arathi Basin, Alterac Valley and Darkspear Islands, plus any battleground or arena the game adds. It reads the scoreboard only, never the combat log, and values the game hides do not cause errors.
- **Survives /reload and disconnects:** a match in progress is picked up again.

## Commands
`/fb` (open the book) · `/fb last [n]` · `/fb stats` · `/fb summary` · `/fb forget last` · `/fb off|on`

`/fieldbook` always works; the short `/fb` is used only when no other addon has it.

## Notes
- A win rate appears after three games on a map; until then it shows "-".
- The newest 300 matches keep the whole scoreboard; older ones keep your own row, up to 2000 matches.
- Works well next to Podium (MVP and awards after each match): Fieldbook is the long-term record.
- Everything stays on your own computer. Nothing is posted to any chat channel.
- Free and open source (MIT).
