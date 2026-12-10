# Fairroll: fair loot rolls for your group

**Agree on a loot rule before the first boss, see on every roll window whether Need is fair for you, and get a private note when someone Needs against the rule.**

"Is this a Need for you?" and "Why did the rogue Need the cloth robe?" are two of the oldest arguments in group play. Fairroll settles them with a rule the whole group can see and a check of every Need against it, using the game's own roll messages and item data.

## What it does
- **One loot rule for the group:** pick *Need what you can use*, *Need for your main gear*, *Main gear, Greed on BoE* or *Free for all*. When the leader runs Fairroll, the leader's rule is shared with everyone who has it. `/fr tell` posts the rule in group chat (instance chat in battlegrounds and group finder groups), so the rest of the group knows it too.
- **A hint on every roll window:** "Need fits you" or "Greed: Warrior wears plate, this is leather", plus who in the group could fairly Need it ("Fair Need: Ann, Dee").
- **Every Need checked:** class proficiencies (a Priest cannot use two-handed swords), armor type by level (mail until 40, then plate), caster stats on a Warrior or Rogue, melee stats on a Mage, Priest or Warlock, and BoE items when the rule says Greed. Hybrids are never flagged on stats, and items Fairroll cannot judge are never flagged.
- **Private notes only:** "Bob (Rogue) rolled Need on [Robe of the Archmage]: Rogue wears leather, this is cloth." Only you see it. Fairroll never posts a name anywhere.
- **Your own heads-up:** if you click Need on something against the rule, Fairroll tells you right away.
- **Run log:** every dungeon run keeps its rolls: who chose Need, Greed or Pass, the roll numbers, the winner, and a "who got what" summary.
- **Players you rolled with:** how many Needs you have seen from someone and how many broke the rule, also on their unit tooltip. Only what you saw yourself; `/fr forget <name>` deletes a record.

## Commands
`/fr` window · `/fr rule main` (use, main, boe, ffa) · `/fr tell` · `/fr last` · `/fr player <name>` · `/fr forget <name>` · `/fr watch` · `/fr hint` · `/fr tooltip` · `/fr sync` · `/fr help`

`/fairroll` always works. The short `/fr` is used only if no other addon has it.

## Notes
- Fairroll never rolls, never blocks a roll and never posts unless you type `/fr tell` (the rule only).
- Proficiencies follow the classic rules Forever is built on; if the game lets a class use something new, open an issue and it gets fixed.
- Tested with 809 automated checks. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Rollbook (loot history) · RollCall (/roll referee) · Pugbook · Keyward · Halftier · Cratewise and many more at forever-workshop.pages.dev
