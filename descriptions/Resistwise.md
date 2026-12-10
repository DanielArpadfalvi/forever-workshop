# Resistwise: enough fire resistance for Onyxia?

**Shows your resistance for each school now, how much of it comes from your gear, and the most you could reach with the items already in your bags and bank, with the swaps sorted by gain. Set a target, and let your raid leader check the group, but only if you opt in.**

Onyxia's Lair opened on December 9. Blizzard's raid overview tells players to build fire resistance before going in, and the guides recommend resistance pieces for tanks and protection potions for everyone, but nobody gives a number. The character panel shows your current total and nothing else. It does not tell you which cloak in your bank or ring in your bags would add the most, or whether you can reach the number your guild asked for. Resistwise does.

## What it does
- **Your numbers:** for Fire, Frost, Nature, Shadow and Arcane, your total now, split into gear and other sources (buffs, auras, totems, enchants, talents, race).
- **What you could reach:** the best item you own for every slot, from your bags and from your bank (seen at your last bank visit). Rings and trinkets are planned as pairs, and weapons as a set: a two-hander against main hand plus shield, and dual wield only if you already dual wield. Each swap shows the gain, the item it replaces and where the item is. Swaps are sorted biggest gain first.
- **A target per school:** `/resist target fire 100` shows how far you are and how many swaps get you there, or the most you can reach with what you own.
- **A rough estimate:** the average share of fire damage the classic formula would resist, now and after the swaps. It is labelled as an estimate, because Forever has not published its formula.
- **Your consumables:** protection potions and Juju for the school in your bags.
- **Tooltips:** items with resistance show the value and the gain over what you wear in that slot.
- **Group check (opt-in):** the raid leader clicks "Ask group". Players who turned sharing on (`/resist share on`) answer with their numbers only: now and possible, per school. The table shows the lowest first, who is below the target, who could reach it with gear they own, and who did not answer.

## Commands
`/resist` window · `/resist fire|frost|nature|shadow|arcane` plan in chat · `/resist target <school> <number|off>` · `/resist ask` · `/resist share on|off` · `/resist ignore <item>` · `/resist unignore <item>` · `/resist ignores` · `/resist weapons on|off` · `/resist tooltip on|off` · `/resist level <number>` · `/resist status` · `/resist test` · `/resist off` / `/resist on` · `/resist help`

## Good to know
- Read-only: Resistwise reads your equipped items, your bags, your bank while it is open, and your resistance totals out of combat. It never equips, moves or clicks anything, and it uses no protected function.
- It never guesses. An item the game is still loading counts as unknown, not as zero, and the window says so. If an item in the bank cannot be read, the bank list from your last visit stays until it can.
- Enchants on items you would take off are not counted in the gain. The swap list names an enchanted item that comes off.
- Unique items: if you own two copies of a ring marked Unique, check before wearing both.
- Sharing is off by default. When it is on, the only thing sent is ten numbers to your own group, and only when someone in that group asks. Answers from players outside your group, and whispers, are ignored. Nothing is posted to chat.
- Quiet: nothing in chat at login. The window opens only when you ask, has a close X and closes with Esc. It is not opened in combat and not redrawn there. `/resist off` pauses it on this character.
- It reads no combat data, so it works under Forever's addon limits.
- `/resist` is only claimed if no other addon uses it. `/resistwise` always works.
- Tested with 260+ automated checks. Free and open source (MIT).
