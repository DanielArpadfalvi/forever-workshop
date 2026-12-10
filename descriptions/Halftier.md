# Halftier: Tier 0.5 (Dungeon Set 2) planner for Forever

**Know exactly where you are in the 29-step Tier 0.5 chain, what you still have to buy or farm, how much gold is left, and which dungeon helps your whole group.**

The Dungeon Set 2 questline is long: four stages, 29 quests, about 220 gold in fees, a shopping list of auction house materials, the Crescent Key and the Seal of Ascension, Argent Dawn Honored, and two class-specific bosses you summon yourself. Most players keep a guide open in a browser and still lose track. Halftier keeps the chain in the game.

## What it does
- **Knows your step by itself:** it reads your quest log, learns the quest IDs, notices turn-ins, and recognises Tier 0.5 pieces in your bags, bank and gear. Already halfway through? It works that out on login.
- **The game wins over the guide:** while a chain quest is in your log, Halftier shows the quest's own objectives. Where the published guides disagree, the step carries a "Check" note instead of a guess.
- **Shopping list:** every material from your step to the end, merged by name and counted across your bags and bank: auction house items, vendor purchases and quest drops in separate groups.
- **Gold left:** the remaining fees, minus the Fel Elemental Rod or Hallowed Brazier if you already bought them.
- **Readiness checks:** level, the Tier 0 piece for each turn-in, Argent Dawn standing, Crescent Key, Seal of Ascension, Ghost Revealer, Goblin Rocket Fuel and gold.
- **Your class's bosses:** which relics and which summons (Jarien and Sothos, Kormok, Mor Grayhoof or Isalien) your class needs, and where.
- **Group planning:** group members with Halftier share their step quietly. The Party tab lists the dungeons in everyone's next three steps, sorted by how many people each run helps.
- **Tooltips:** materials show "Halftier: 7/25 for step 3"; Tier 0 pieces remind you to keep them for the step that upgrades them.
- **Alts:** every character's step and pieces in one list.

## Commands
`/half` window · `/half status` · `/half step 19` · `/half list` · `/half check` · `/half party` · `/half alts` · `/half done 8` (if you finished steps before installing) · `/half undo` · `/half tooltip` · `/half greet` · `/half sync` · `/half help`

`/halftier` always works. The short `/half` is used only if no other addon has it.

## Notes
- It never clicks, buys, posts or accepts anything for you. Party sync uses silent addon messages only, and can be turned off with `/half sync`.
- Scanning pauses in combat and catches up afterwards.
- Bank items count after you open your bank once per character.
- Quest data compiled from five public guides for Forever (December 2026). If something in game differs, please open an issue and it will be fixed.
- Tested with 1,570 automated checks. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Muster · Watchers Ledger · Slotwatch · Pacekeeper · Doorcheck · Trainwise · Questmates · Pugbook · Gearwise · Rezwise and many more at forever-workshop.pages.dev
