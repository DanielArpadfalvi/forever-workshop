# Grantwise: did the quest really teach you the spell?

**Checks the spells a quest promises: it reads "You will learn" from the turn-in window, looks in your spellbook after the turn-in, tells you once if a promised spell is missing (or turns up late), and keeps ticket-ready text. Your alts also see which quests taught your other characters their spells.**

Many WoW: Forever abilities come from quests, not from the trainer: the hunter's pet spells at level 10, druid forms, warlock demons, class mounts, some profession recipes. Players keep reporting quests that did not teach what they promised. One hunter finished "Training the Beast" without Feed Pet and Revive Pet, so the pet kept running away. The spells showed up eventually, and nobody knew why. Others report Smelt Dark Iron missing after the Blackrock Depths quest, and paladins missing Apprentice Riding after the level 40 mount quest. The game says nothing either way. Grantwise tells you while you are still standing at the quest giver.

## What it does
- **Reads the promise:** at the turn-in window it reads the spells and recipes the quest's reward panel says you will learn, from the game's own data. Spells you already know are left out, and buffs that are only cast on you are not checked.
- **Checks your spellbook:** after the turn-in it looks at 3, 15 and 61 seconds, and again whenever your spellbook changes. It also counts a different rank, an override, or a spell with the same name.
- **One line if something is missing:** a minute after the turn-in, out of combat, for example: *"Training the Beast" promised Feed Pet, but it is not in your spellbook (1 min after the turn-in).* It is said once and never repeated.
- **Late arrivals:** it keeps checking. If the spell shows up later (after a relog, or hours later), you get one line saying when.
- **Recipes:** a recipe is checked against your profession list the next time you open that profession.
- **Ticket text:** one click gives plain text for a support ticket: quest ID, spell IDs, turn-in time and level, when each spell was found missing or arrived late, and how many logins have passed since.
- **For your alts:** it remembers account-wide which quests promised which spells. Your next character of the same class and faction sees which quest it still needs, at the level your other character did it.
- **Known reports:** if you are a paladin who knows your class mount but has no Apprentice Riding spell, the window shows the matching player reports. This is the case paladins reported on December 9.

## Commands
`/grant` window · `/grant check` · `/grant last [n]` · `/grant ticket [n]` · `/grant test` · `/grant status` · `/grant alert on|off` · `/grant late on|off` · `/grant ding on|off` · `/grant sound on|off` · `/grant forget <questID>` · `/grant clear` (type it twice) · `/grant off` / `/grant on` · `/grant help` (also `/grantwise`)

## Good to know
- Read-only: Grantwise never accepts, completes or abandons a quest, never learns anything for you, and never touches the quest window. It only reads it.
- "Unknown" is never "missing". Before your spellbook has loaded, if a read fails, or when the reward panel gives only a name or no details, Grantwise waits or says nothing.
- Quiet: nothing in chat at login or after a loading screen. Nothing is said in combat; lines wait until combat ends. An old problem found at login appears only in the window. Nothing opens by itself. The window and the ticket box have a close X and close with Esc.
- `/grant off` pauses it on this character, and the options turn each line off. The sound is off by default.
- A quest's spells can differ by race, so the hints for your alts say where the data came from and how old it is.
- Everything stays on your computer. It sends nothing, posts nothing and reads no combat data, so it works under Forever's addon limits.
- Tested with over 200 automated checks in each of four API modes. Free and open source (MIT).
