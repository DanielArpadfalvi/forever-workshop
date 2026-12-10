# Trainward: see mob trains coming before they turn on you

**Someone runs past with five angry creatures, loses them, and they turn on you. Trainward shows you the train before it reaches you, and keeps a record when it does.**

## What it does

On Forever, creatures that chase another player can turn on you when they pass you, when their runner drops them (Feign Death, Vanish, a bubble) or when they leash back. Players call it drive-by aggro or social aggro. You can see a train coming on the nameplates, if you happen to look. Trainward looks for you, out of combat only.

- **Train card.** When hostile creatures in combat are after a player outside your group, a small card shows:
  - how many creatures, and who they are after (class, level and faction when the game shows them);
  - whether they are close to you (with a sound) or only in view (quiet);
  - when they are tagged by another player, so you know they give you no XP or loot;
  - when the creatures lose their runner and are looking for someone, which is when they turn on bystanders;
  - when one of them is already targeting you.
- **Incident log.** When a fight starts while a train is in view, or within 10 seconds after it, Trainward writes down when and where it happened, who was chased, which creatures, and how it ended. If any of those creatures targeted you first, that is recorded as evidence. If none did, the entry says it may be a coincidence.
- **Copyable report.** `/trains report` opens the incident as plain text that you can paste into a ticket. The report also says how often the same player was chased by a train near you before, and says plainly that this may be a coincidence.
- **Player tooltips.** They show "chased by 3 trains near you (2 just before a fight of yours; may be a coincidence)".

## Commands

- `/trains` (or `/trainward`): the window, with status, incidents and players. `/trains status`
- `/trains log`: the last 10 incidents in chat. `/trains report [n]`: copyable text for incident n (1 = latest)
- `/trains who <name>`, `/trains forget <name>`
- `/trains size <2-8>`: how many creatures after one player make a train (default 4)
- `/trains alert | sound | note | tooltip on|off`
- `/trains instance on|off`: also watch in dungeons and raids (off by default)
- `/trains test`: a sample card
- `/trains clear`: forget the log and the players (type it twice to confirm)
- `/trains off | on`: pause or resume on this character
- `/trains help`

## Good to know

- Trainward sees trains only on **enemy nameplates**. If they are off (V), `/trains status` tells you.
- It only reads nameplates out of combat. When a fight starts, the card closes and nothing is read until the fight ends. A creature from a train that turns to target you is noticed only before the fight starts, never during it.
- Trainward is read-only. It sends no chat or addon messages and does not use the combat log. It never targets, marks or casts anything.
- A logged fight is not proof that anyone meant it. Trainward records what the nameplates showed, not why it happened.
- It is off in battlegrounds and arenas. In dungeons it is off unless you turn it on, because your own group's pulls are not trains.
- Creatures after you, your pet or your group never count as a train.
- A card you close stays closed for that train. A new train brings it back.
- Login is silent. `/trains` is only claimed if no other addon uses it. `/trainward` always works.
