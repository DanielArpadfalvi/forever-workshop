# Keyward: dungeon keys and attunements for Forever

**Who in your group has the Skeleton Key? Which of your characters still needs the Seal of Ascension? Keyward knows, and tells you before you are standing at a locked door.**

In Forever every key and attunement is per character, a new Dalaran sewer key joined the list, and the Barrow Deeps hides its last bosses behind a brooch. Keyward keeps track of all of it, for every character on your account and for the group you are in.

## What it does
- **Your keys, everywhere:** reads your bags, keyring and bank: Workshop Key, Scarlet Key, Dalaran Sewer Key, Mallet of Zul'Farrak, Scepter of Celebras, Shadowforge Key, Prison Cell Key, Seal of Ascension, Crescent Key, Skeleton Key, Key to the City, Drakefire Amulet and Brooch of the Wardens. Keys stored in the bank are marked, because they do not open doors from there.
- **Chain progress:** where you are in the Seal of Ascension, Skeleton Key, Shadowforge Key, Scepter of Celebras, Dalaran and Drakefire Amulet chains, from your quest log and completed quests.
- **Group check:** group members with Keyward share which keys they carry, silently. For each dungeon you see whether one key covers the group, who still needs their own (Onyxia), and when a Rogue could pick the lock or an Engineer could blast the Scholomance gate.
- **One line when you zone in:** entering Scholomance, Dire Maul, Blackrock Spire or Onyxia's Lair tells you once whether the group is covered.
- **Abandon warning:** abandoning Heart of Disruption removes the Dalaran sewer key. Keyward warns you, and also tells you which step of a key chain you are about to drop.
- **New keys:** anything on your keyring Keyward does not recognise yet (Krol'dok and Azsharan keys) is listed, so nothing gets lost.
- **Alts and tooltips:** every character's keys in one list; key tooltips say what they open and which of your other characters has one.

## Commands
`/kw` window · `/kw status` · `/kw group` · `/kw scholo` (or ubrs, dm, brd, mara, sm, dalaran, ony...) · `/kw tell scholo` (posts the group line in party chat) · `/kw alts` · `/kw tooltip` · `/kw enter` · `/kw sync` · `/kw abandon` · `/kw help`

`/keyward` always works. The short `/kw` is used only if no other addon has it.

## Notes
- It never posts to chat unless you type `/kw tell`. Group sharing uses silent addon messages and can be turned off with `/kw sync`.
- Scanning pauses in combat.
- Data compiled from public Forever guides (December 2026). Where they disagree (the UBRS Seal, the Brooch of the Wardens, the Alliance amulet), Keyward shows a "Check" note instead of guessing. Please open an issue if something differs in game.
- Tested with 722 automated checks. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Halftier (Tier 0.5 planner) · Doorcheck (raid entry) · Muster · Slotwatch · Pacekeeper · Questmates · Pugbook and many more at forever-workshop.pages.dev
