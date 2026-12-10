# Pullwise: can you take this pull, or should you rest first?

**Since the December 1 update, outdoor world creatures deal 20% more damage, and a typical leveling character has about 25% more health. Rather than guess what that means for your character, Pullwise learns from your own solo fights what each creature costs you, and tells you before the next pull whether you have enough.**

## What it does

Since that update, players on the forums report that solo fights feel different: casters say soloing got harder, and a hunter says their pet can no longer take on more than one green creature. What a creature costs depends on your class, your gear and your level, so Pullwise does not guess from a table. It learns from your own fights, on this character only.

- **Fight cost.** For every creature you fight alone, Pullwise notes how much of your health and mana the fight took, how long it lasted, and whether it killed you. It reads your health and mana just before the fight and just after it, never during it.
- **Ready check.** Out of combat, a small card shows your current target with your fights against it: the median cost, the worst cost, how often you died, and your health and mana now. The verdict is **Ready** (you have enough for the worst fight so far), **Usually fine** (enough for a typical fight) or **Rest first**, and it says whether health or mana is the problem. You choose how many points to keep spare (default 10).
- **Two at once.** The card also shows a rough sum of two of your single fights, so you can see before a double pull that it will not fit.
- **Adds.** When Pullwise sees that a pull brought more than one creature (a second kill message, or another hostile creature targeted during the fight), that fight is not used for the cost, but it is counted for the creature: "3 pulls brought more than one creature". An add you never target or kill cannot be seen.
- **Tooltip line.** Hostile creatures you have data for (your own fights, or the similar-creature estimate below) get a line in their tooltip out of combat, for example "Pullwise: Usually fine. 38% health (worst 61%), 22% mana; 7 fights".
- **Similar creatures.** When you have not fought this exact creature 3 times yet, Pullwise uses your fights with creatures of the same type and rank at the same level difference, and says so: "4 fights with Beast at +1".
- **Window.** `/pull` lists every creature you have fought near your current level, latest first or most costly first, with the fights it did not use and why.

## Commands

- `/pull` (or `/pullwise`): the window. `/pull status`
- `/pull check`: your current target in chat
- `/pull who <creature>`, `/pull forget <creature>`
- `/pull margin <0-50>`: health and mana points to keep spare on top of the cost (default 10)
- `/pull card | tooltip on|off`: the target card and the tooltip line
- `/pull hint on|off`: a line after a fight when you are left short for that creature (off by default)
- `/pull test`: a sample card
- `/pull clear`: forget every fight on this character (type it twice to confirm)
- `/pull off | on`: pause or resume on this character
- `/pull help`

If another addon (for example a boss mod's pull timer) already uses `/pull`, Pullwise leaves it alone and answers to `/pullwise` only.

## Good to know

- Only clean fights count: solo, one creature, a known start, and a confirmed kill (the experience message, or the creature dead afterwards) or your death. Fights in a group, in a battleground, on a flight, with adds, fights where the creature got away, and fights shorter than a second or longer than five minutes are counted apart and never guessed.
- A fight is compared with your fights at nearly the same level difference (within 1 level) and within 4 of your own levels, so your old fights at level 12 do not decide a fight at level 30.
- With fewer than 3 comparable fights it says "not enough data" instead of a number.
- A creature that has killed you is never shown as plain "Ready", at any level.
- Your pet's health is not tracked, so fights where your pet tanks, or where a passer-by heals you, look cheaper than they are. A Feign Death that ends the fight is not counted as a death. Buffs, potions and gear changes also change the next fight: these are your past fights, not a promise.
- Nothing opens, redraws or scans in combat. The card and the window close when a fight starts and close on Esc. If you close the card by hand, it stays closed until `/pull card on`.
- Read-only: it never moves items, targets anything or sends messages. The data is per character, capped at 300 creatures and 20 fights each.
