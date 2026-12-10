# Sheepwise: can I sheep that one?

**Pulling a pack in a dungeon you barely remember, and not sure which mob Polymorph will even take?** Sheepwise is a mage's Polymorph sheet. Out of combat it tells you on the tooltip whether a mob can be sheeped, learns every dungeon's mobs as you meet them, and puts your moon on the target with one click.

## What it does
- **Tooltip line (mages only, out of combat):** "Polymorph: yes (Humanoid)", "no (Undead)", "probably not (boss)" or "no (you marked it immune)", plus the base chance to land from the level gap ("lands ~83%" on a mob three levels above you) and how often you have sheeped it.
- **A sheet per dungeon:** every hostile mob you mouse over or target inside a dungeon, with its creature type, level range and elite tag. Sheep targets come first (elites on top), then bosses, then the ones Polymorph can't take.
- **Your own notes:** some humanoids are immune anyway. Right-click a row (or `/sheep immune` on your target) to note it; `/sheep ok` and `/sheep clear` change it back.
- **Before the pull, on a click:** "Mark target" puts your raid icon (moon by default) on the target, but only if it can be sheeped. "Tell group" says "Sheeping {moon} Defias Pirate - please don't hit it." in party or raid.
- **Share sheet:** sends the sheet for that dungeon to group members who also use Sheepwise. It fills in what they haven't seen and never changes their own notes.
- **Opens when it helps:** entering a dungeon you have notes for opens its sheet, out of combat only. Close it and it stays closed for that dungeon; `/sheep auto off` turns this off.
- **Counts your sheeps:** your own Polymorph casts (any rank, Pig or Turtle) are counted per mob.

## Commands
`/sheep` (open or close the sheet) · `/sheep status` · `/sheep check` · `/sheep mark` · `/sheep tell` · `/sheep share` · `/sheep immune | ok | clear` · `/sheep icon <1-8 or name>` · `/sheep tooltip on|off` · `/sheep auto on|off` · `/sheep world on|off` (also note outdoor mobs) · `/sheep forget here | forget all confirm` · `/sheep off | on` (pause on this character) · `/sheep help`

`/sheepwise` always works and takes the same options; the short `/sheep` is used only when no other addon already has it.

## Good to know
- Reads a mob's name, level, classification and creature type, only out of combat. In combat it does nothing but count your own Polymorph casts.
- Polymorph works on Humanoids, Beasts and Critters. The hit chance is the classic spell hit table before gear and talents (Arcane Focus helps).
- Nothing is posted unless you press a button or type a command. No sounds, nothing in chat at login. Player names are never stored. Free and open source (MIT).
- On a non-mage character the sheets are still there, but the tooltip line stays off.

## More from Forever Workshop
Small, free addons for Forever: Altwise · Petwise · Wearwise · Restock · Flightbook · Goldflow · Hearthbook · Backlog · Cooldowner · Edgewise · Selfcheck · Logkeeper · Roomwise · Catchbook · Breather · Packwise · Rollbook · Pugbook · Pathwise · Supplywise · Dustbag · Grindwise · Craftlore · Repwise · Townlore · Rarelore · Lootlore · Vendorwise · Muster · Watchers Ledger · Slotwatch · Pacekeeper · Doorcheck · Trainwise · Second Wind · Ding Diary · Questscribe · Questmates · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
