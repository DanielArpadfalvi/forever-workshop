# Levelward: how much XP can you still take before you level?

**Stay at the level you chose. Levelward keeps an XP budget for your level cap, covers the quest Complete button when the turn-in would take you past it, lists the finished quests you can still hand in, and warns when only a few kills are left.**

WoW: Forever has no Experience Eliminator. A twink at 19, 29 or 39 cannot turn experience off, so every quest turn-in, every kill and every discovered area moves the bar, and a level can never be undone. The same goes for anyone holding back to keep playing with a friend or to finish a zone. Players asked Blizzard on the forum to "Allow Players to Disable XP Gain" (December 2026). Until that happens, Levelward guards the level for you.

## What it does
- **Your cap and your room:** `/lvw cap 19` means "stay at 19". Levelward shows how much XP you can still take ("room"), in kills of your last mob too. Below the cap it adds up the levels in between.
- **Quest turn-in guard:** when the turn-in window opens, Levelward reads the quest's XP. If it would take you past your cap, a panel beside the quest window says so and the Complete button is covered. **"Keep the quest"** closes the window and the quest stays in your log. **"Turn in anyway"** needs a second click.
- **Safety margin:** `/lvw margin 500` (or `5%`) keeps some XP spare. Quests that would eat into it are covered too.
- **Your quest log, judged:** `/lvw quests` lists every quest with its XP: safe, into your margin, or past the cap. It also names the largest set of finished quests you can still hand in.
- **Room warnings:** out of combat, once, when the room is down to three kills of your last mob, and at 25% and 10% of the level. If you are rested, it says that kills give extra XP.
- **Battlegrounds and dungeons:** it remembers what your last battleground gave. Entering one with less room than that gets one line, and so does entering a dungeon with little room.
- **Where the XP came from:** recent gains are listed with their source (quest, kill, discovery, battleground). If a level comes anyway, one line says what gave it.
- **All your characters:** `/lvw alts` shows each character's cap and room.

## Commands
`/lvw` window · `/lvw cap <level> | here | +N | off` · `/lvw margin <XP> | <n>% | off` · `/lvw quests` · `/lvw log` · `/lvw alts` · `/lvw status` · `/lvw test` · `/lvw block on|off` · `/lvw auto on|off` · `/lvw warn on|off` · `/lvw sound on|off` · `/lvw forget` · `/lvw off` / `/lvw on` · `/lvw help` (also `/levelward`)

## Good to know
- Levelward never turns in, abandons or picks anything for you. It only covers the Complete button with its own frame, and nothing protected is touched.
- It cannot stop kill XP, discovery XP or the XP a battleground gives at the end. It can only tell you in time. Auto-turn-in addons can hand a quest in before the window is checked.
- Levels you have not reached on any character use the original game's XP table, so the room before them is marked "about". Every level you see in the game replaces the table value.
- Quiet: nothing in chat at login. In combat no panel opens and nothing is covered: you get one chat line instead. Every window has a close X and closes with Esc. `/lvw auto off` swaps the panel for a chat line, `/lvw block off` warns without covering, `/lvw sound off` mutes it, `/lvw warn off` stops the room warnings, and `/lvw off` pauses it on this character.
- Everything stays on your computer. It sends nothing and reads no combat data, so it works under Forever's addon limits.
- Tested with 160+ automated checks. Free and open source (MIT).
