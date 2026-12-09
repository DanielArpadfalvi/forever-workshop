# Relicwise: does my relic do anything, and which one should I get?

**WoW: Forever has 46 librams, totems and idols: the classic drops, new relics from the Undermine vendor, new Enchanting relics and two class-quest relics. Several old ones now act on new spells, and the item sites disagree on where they come from. Relicwise reads your relic slot and spellbook and tells you whether your relic acts on a spell you have, which relics fit you now, and where each one comes from.**

## What it does

- **Your relic, checked.** `/relic` shows the relic you wear and what it acts on: "acts on Holy Shock, which is not in your spellbook", "acts on Purify or Cleanse; you have Purify", or "only in your other spec". Relics that need no spell (Tenets of the Silver Hand, Mystic Mushroom) simply work.
- **Every relic for your class.** The All relics tab lists all 14 librams, 15 totems or 17 idols with the effect, the level each needs, whether it binds on pickup or when equipped, and where it comes from:
  - dungeon and raid drops with the boss and the drop rate Wowhead shows;
  - the Undermine vendor (Pix Xizzix, Booty Bay, 50 Tarnished Undermine Reals per guides);
  - Enchanting, with a note when only an Enchanter can make one for themselves;
  - class quests, and "no confirmed source" where nobody knows yet.
  Relics that fit your level and spellbook come first, the ones above your level last.
- **What you own.** Equipped, in your bags, and in your bank as counted at your last visit.
- **Tooltips.** Every relic shows the verdict for you and its source. On a character of another class, a tradeable relic names your characters it fits.
- **One line when it matters.** When you equip a relic, or your spells change (a respec), and your relic now acts on nothing you have, Relicwise says so once and names a working relic you carry. Turn it off with `/relic auto off`.
- **Your characters.** `/relic chars` lists your paladins, shamans and druids, the relic each wears and the relics each owns.

## Commands

- `/relic` (or `/relicwise`): the window, with Yours, All relics and Characters
- `/relic all`: every relic for your class
- `/relic class paladin|shaman|druid`: another class's list
- `/relic chars`: your characters
- `/relic check`: is the relic you wear acting on a spell you have?
- `/relic status`: one line in chat
- `/relic tips on|off`: tooltip lines (on by default)
- `/relic auto on|off`: the note about a relic that acts on nothing you have (on by default)
- `/relic off | on`: pause or resume on this character
- `/relic help`

## Good to know

- Relicwise is read-only. It never equips, moves or uses an item, sends no chat or addon messages, and makes no protected calls.
- Nothing opens in combat, and the window hides when a fight starts. Esc closes it. Bags and the spellbook are read out of combat only.
- Login and `/reload` are silent.
- Spell checks compare English spell names, so they work on English clients. On other clients Relicwise still shows effects and sources, and says the spell check is off.
- A passive talent (Maelstrom Weapon, Swift Judgement) may not show in the spellbook. Relicwise then says "not checked" instead of "not learned". When the spellbook or a bag cannot be read, it keeps the last good read and claims nothing.
- The relic data (effects, levels, binding, drop bosses and rates) was checked against each item's own tooltip in Wowhead's WoW: Forever database on 2026-12-09. Vendor prices, Enchanting and quest sources come from guide sites and are marked "per guides" or "per players". Season of Discovery rune relics that Wowhead marks "may not be in WoW: Forever" are left out.
- `/relic` is only claimed if no other addon uses it. `/relicwise` always works.
