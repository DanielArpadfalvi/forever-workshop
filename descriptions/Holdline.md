# Holdline: how far are you from 440 defense?

**Shows your defense now against the 440 that keeps a level-63 boss from landing critical strikes, and the cheapest swaps from your bags and bank to get there. Each swap lists what it costs in stamina, hit and threat stats. You also get the Deflection enchants and an estimated attack table. Holdline only reads; it never equips anything.**

Since the raids opened on December 9, guilds have been asking their tanks for 440 defense. Tanks at 347 or 383 have been benched, blamed or kicked, and some asked on the forums how to get there. The character panel shows your defense, but not how far you are from the target, which items you already own would close the gap, or what you give up for them. Holdline shows all three.

## What it does
- **Now:** your defense (base skill and talents, plus the part from gear), the target and how much is missing. The default target is 440, the classic no-crit number against a level-63 boss. You can pick another enemy level (60-62: 425, 430, 435) or set your own number.
- **Cheapest way to the target:** of all the items in your bags and bank that add defense, Holdline picks the set of swaps that reaches the target and costs the fewest "lost points". Stamina, strength and agility count 1 each, 1% hit, dodge, parry or block counts 10, and 10 armor count 1. The defense gain and the stats lost or gained are shown side by side.
- **Best swap per slot:** the most defense each slot can get from what you own, and the most you can reach in total.
- **Respects what you can wear:** armor type, shields, weapon types and required level. A two-hander is only swapped for a two-hander and a shield for a shield. Rings and trinkets are planned in pairs, and a second copy of a ring is only used if you own two.
- **Deflection enchants:** Enchant Bracer - Lesser Deflection and Enchant Necklace - Deflection give +5 Defense each since the December 9 hotfix. Holdline suggests them when your bracers or necklace do not have them. It also tells you when a swap would take an enchanted item off.
- **Estimated attack table** against the chosen enemy: miss, dodge, parry, block, crit, crushing and normal hits. For warriors with a shield it also shows the table with Shield Block up. Guilds disagree about whether the 440 target matters when Shield Block pushes crits and crushing blows off the table. Holdline explains both views and leaves the choice to you.
- **Tooltips:** items with defense show the value and the gain over what you wear in that slot, read live ("Holdline: +7 Defense (Wrists now +0: +7)").

## Commands
`/holdline` window · `/holdline plan` plan in chat · `/holdline table` attack table in chat · `/holdline level <60-63>` · `/holdline target <number|off>` · `/holdline ignore <item>` · `/holdline unignore <item>` · `/holdline ignores` · `/holdline tooltip on|off` · `/holdline status` · `/holdline test` · `/holdline off` / `/holdline on` · `/holdline help`

`/hold` works as a short form when no other addon uses it.

## Good to know
- **Read-only:** Holdline reads your equipped items, your bags, your bank while it is open, your defense and your dodge, parry and block chances, all out of combat. It never equips, moves or clicks anything. It does not post to chat, send addon messages or use any protected function.
- **Estimates, labelled:** the attack table and the 440 number use classic formulas. Forever has not published its own. If the game does not report your defense, Holdline estimates it from your level and gear, says so, and leaves talents out.
- **Unknown is never zero:** an item the game is still loading counts as unknown, and the window says so. If an item in the bank cannot be read, the list from your last bank visit stays. The window shows how old that list is.
- **Set bonuses** are not counted in an item's own defense. Holdline flags a swap that takes off a set piece.
- **Unique items:** if you own two copies of a ring marked Unique, check before wearing both.
- **Armor is not defense:** Greater Stoneshield Potion and Elixir of Superior Defense add armor, which does not change the crit numbers.
- **Saving the set:** once you wear the new set, Gearwise can save it (`/gearwise save tank`).
- **Quiet:** nothing in chat at login. The window opens only when you ask, has a close X and closes with Esc. It does not open in combat and is not redrawn during a fight. `/holdline off` pauses it on this character.
- Tested with 170+ automated checks. Free and open source (MIT).
