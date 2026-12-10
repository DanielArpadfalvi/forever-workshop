# Oomwise: will my mana last this fight?

**On WoW: Forever, hunters run dry halfway through long boss fights, and feral druids pay mana for every shift plus Shifting Power. Oomwise reads your own spells, costs and regen, works out how long your mana lasts for the fight length you choose, and tells you the smallest change that makes it last: which spell to drop, or how much less often to use it.**

## What it does

- **Your mana plan.** List the mana spells you use, in priority order, either "on cooldown" or "every N seconds". `/oom preset` gives hunters (Aimed Shot, Multi-Shot, Arcane Shot, Serpent Sting) and druids (Shifting Power, a Cat Form shift a minute) a starting plan. Any other mana user adds spells with `/oom add <spell>`.
- **How long it lasts.** For each spell, Oomwise reads the cost, cast time and cooldown from your client, with your talents and gear included. Cooldowns you were seen to get replace the base ones. It also reads your regen while casting and outside the five-second rule. You get spend, regen and net mana per second, how long full mana lasts, how long your current mana lasts, and whether that covers your fight length (2:00 by default; set it with `/oom fight 3:30`). Casts beyond what the global cooldown allows are scaled down, and Oomwise tells you when it does that.
- **What to change.** When the plan does not last, Oomwise shows one or both fixes. You can drop the lowest spells on your list, or use the last one less often ("use Arcane Shot every 13 s instead of every 6 s"). Every suggestion is checked with the same calculation before it is shown.
- **Druid round trips.** `/oom forms` lists your form costs and how many round trips you can afford from full mana and from now: Bear and back to Cat (with and without Shifting Power), Regrowth or Healing Touch and back, Remove Curse and back, Travel Form and back, and Shifting Power alone.
- **Your real fights.** Oomwise notes your mana when each fight starts and ends, both read outside combat. It shows the median net mana per second over your fights and over boss fights, and how long full mana lasts at that rate. A fight that ends at 2% mana or less "ran dry": it shows that mana ran out, not how fast, so it is not counted as a rate. With fewer than three usable fights it says "not enough data yet".
- **One optional note.** After a fight that ended at 2% mana or less, one line in chat (at most once per 10 minutes, never at login). Turn it off with `/oom auto off`.
- **Spell tooltips.** Mana spells show "N casts from full mana".

## Commands

- `/oom` (or `/oomwise`): the window, with Plan, Fights and Forms
- `/oom status`: one line in chat
- `/oom preset`: starting plan for hunters and druids
- `/oom add <spell> [every <seconds>]`, `/oom remove <n>`: edit the plan (a spell link works too)
- `/oom up <n>`, `/oom down <n>`: change the priority
- `/oom every <n> <seconds|cd>`: how often line n is used
- `/oom fight <m:ss>`: your fight length
- `/oom fights`, `/oom forms`: open the window on that tab
- `/oom clear`: empty the plan; `/oom reset`: clear the fight log (each typed twice to confirm)
- `/oom tips on|off`: the tooltip line (on by default)
- `/oom auto on|off`: the note after a fight that ran dry (on by default)
- `/oom off | on`: pause or resume on this character
- `/oom help`

## Good to know

- Oomwise is read-only. It casts nothing, sends no chat or addon messages, and makes no protected calls.
- It does not use the combat log, nameplates or any value the client hides in combat. Costs, cooldowns and regen are read outside combat. During a fight it reads only your own mana at the moment the fight starts and, right after you cast a spell from your plan, that spell's own cooldown (so talents that shorten it are learned). If that value is hidden, it uses a reading from the last 3 seconds before the fight, or the fight is counted as "could not be read".
- The plan does not count potions, Innervate, procs or talents that give mana back, or mana spells you left out. The window says so. The fight log is net: whatever you drank or got back is already in it.
- When a cost, a cooldown or your regen cannot be read, Oomwise says so and tells you whether the result is too long or too short, and it does not show a plain "lasts" or "does not last" verdict that the missing value could change. A cost given as a percent of base mana is treated as unknown, not as free.
- Nothing opens in combat, and the window hides when a fight starts. Esc closes it. Login and `/reload` are silent.
- Spells are found by name in your spellbook (highest rank). The starting plans use English spell names, so on other client languages add your spells with `/oom add`.
- `/oom` is only claimed if no other addon uses it. `/oomwise` always works.
