# Scrollwise: what is worth doing with my scroll pile?

**On WoW: Forever every class loots enciphered scrolls, each one takes its own bag slot, only a mage can decipher them, and what comes out is an imbue for one weapon type, a familiar, or a rare weapon upgrade. Scrollwise sorts the pile for you: what you can decipher now, whether it still gives skill, what fits the weapon in your hand, and who on your account can use the rest.**

## What it does

- **Enciphered scrolls by tier.** `/scroll` shows how many you carry of each tier, how many bag slots they take (they never stack), and whether your Comprehension is high enough for each tier, or how much you still need. Scrolls Scrollwise does not know yet are still found by name, and their tier is read from the item's own "Requires Comprehension" line.
- **Your own decipher log.** Each Comprehend Scroll cast out of combat is matched to the scroll that left your bags: the tier, whether your skill went up, and what came out. Once your last three or more deciphers of a tier gave no skill, Scrollwise says so: "your last 4 of this tier gave no skill". With fewer than three it says there is not enough data yet. Casts it cannot match to exactly one scroll are counted apart, never guessed.
- **Deciphered scrolls, judged for you.**
  - Imbues: "fits your staff", or "for a dagger; you hold a staff".
  - The smaller Flame or Frost imbue when you hold a bigger one you can already use.
  - Your best familiar, and the weaker ones.
  - Scrolls that need a higher level: "usable at level 46".
  - Scroll of the Saber, of the Blade and of Wit: whether you hold the base weapon (Blade of Silverlaine, Hypnotic Blade, Witchblade), and where guides say it drops if you don't.
  - A stack split over several slots is pointed out.
- **Study and Light Feathers.** When you know Study, Scrollwise shows when it is ready again (also after `/reload`) and how many Light Feathers you carry.
- **Your other characters.** `/scroll alts` lists your mages (skill, scrolls, Study) and the non-mages who carry scrolls only a mage can use. On a non-mage, the window and tooltips name your mages so you know who to mail them to.
- **Tooltips.** Enciphered scrolls show their tier and whether you can decipher them. Deciphered scrolls show the verdict. The three base weapons show what the upgrade scroll makes. Light Feathers show that Study uses one.
- **A familiar gone after a loading screen.** Players report that familiars vanish when you zone. If yours was there before a loading screen and is gone after it (with more than a minute left), Scrollwise prints one line with the time that was left and how many of that scroll you still have. Turn it off with `/scroll auto off`.

## Commands

- `/scroll` (or `/scrollwise`): the window, with Overview, Characters and Log
- `/scroll status`: one line in chat
- `/scroll alts`, `/scroll log`: open the window on that tab
- `/scroll tips on|off`: tooltip lines (on by default)
- `/scroll auto on|off`: the note about a familiar gone after a loading screen (on by default)
- `/scroll reset`: clear this character's decipher log (type it twice to confirm)
- `/scroll off | on`: pause or resume on this character
- `/scroll help`

## Good to know

- Scrollwise is read-only. It never uses, moves, opens or deletes an item, sends no chat or addon messages, and makes no protected calls. It only reads your bags, skills, buffs and spells.
- Nothing opens in combat, and the window hides when a fight starts. Esc closes it. Bags, buffs and the decipher log are only read out of combat.
- Login and `/reload` are silent.
- When something cannot be read (your skill, your weapon, a buff), Scrollwise says it is unknown instead of guessing.
- The scroll data (tiers, required skill, levels, weapon types) was checked against the items' own tooltips on Wowhead's WoW: Forever database on 2026-12-09. Drop places of the base weapons and the Study rules come from player guides and are marked "per guides".
- Scrollwise makes no claims about decipher odds. The log only shows what happened to you.
- `/scroll` is only claimed if no other addon uses it. `/scrollwise` always works.
