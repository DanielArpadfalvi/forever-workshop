# Stowwise: where is my bag space going?

**Bags full again? Stowwise tells you in slots how much room you can make right now, which items belong in your reagent bag or herb pouch, which quest items no quest needs any more, whether your mailbox will fit in your bags, and how many minutes you have before your bags are full. It only reads your bags; it never moves anything.**

Forever's bags are a puzzle: general bags, a reagent bag that only takes items marked "Crafting Reagent", herb, enchanting and mining bags, soul bags, quivers, a key ring, and quest items that squat in your general bags for half a zone. Gatherers who do not craft carry stacks of herbs, ore and cloth their own character never uses. The mailbox's Open All stops when the bags are full, and the bank is out of sight until you stand at it. Stowwise looks at all of it at once.

## What it does
- **Room you can make:** partial stacks you can merge (including topping up the same item's stack in a special bag), and items in your general bags that fit an emptier reagent bag, herb pouch or soul bag. Each is counted in slots, and no slot is counted twice.
- **Quest items:** each one is sorted as still needed (with the quest name), collected and waiting for the turn-in, a quest starter you have not taken, a quest tool with a Use: effect, or not named by any quest objective in your log (a letter you carry for a delivery quest can be one of these, so check before you throw one away). Nothing is called a leftover until your quest log has loaded.
- **Gray items:** slots and vendor value.
- **Trade goods you do not use:** herbs, ore, cloth, leather, meat and enchanting materials that none of this character's professions uses, and which of your other characters (same realm and faction) does: "Peacebloom x40 - used by Ann (Alchemy)". Made for gatherers who do not craft.
- **At the mailbox:** a small panel says whether the inbox fits your bags after filling your stacks: "Inbox: 14 attachments need 9 general slots. You have 6 free: 3 stacks will stay in the mail." COD mail is left out, and attachments that are still loading count as unknown, not zero.
- **At the bank:** free bank slots, and deposits that need no bank slot because they top up a bank stack. Away from the bank, it shows your last visit with its age.
- **Fill pace:** how many slots your bags filled over the last 20 minutes, and about how long until they are full. Vendor, bank, mail, trade and auction visits and bag swaps do not count. With fewer than 3 changes it says "not enough data".
- **One warning:** when you are down to 5 free slots and the bags fill within about 10 minutes, one line tells you, with the room you could make. It never appears in combat and does not repeat until you have room again.
- **Tooltips:** "room for 85 more; goes in Herb Pouch (3 free)", "general bags only", what a quest item is for, and who uses a trade good. Tooltips read your bags as they are now.

## Commands
`/stow` window · `/stow list` · `/stow mail` · `/stow bank` · `/stow pace` · `/stow warn on|off|<free slots>` · `/stow tooltip on|off` · `/stow auto on|off` (the mailbox and bank panel) · `/stow forget <character>` · `/stow status` · `/stow test` · `/stow off` / `/stow on` · `/stow help`

`/stowwise` always works. Stowwise only takes `/stow` if no other addon is using it.

## Good to know
- Read-only: Stowwise never moves, merges, sells, deletes, mails or deposits anything. It does not use the cursor or any protected function, and it sends nothing to chat or to other players. Merging is done by you, by dragging one stack onto another.
- Works next to any bag addon, and next to Mailroom, Postal and other mail addons, because it replaces nothing.
- It never guesses. Items that are still loading are counted once the game knows them. A slot that cannot be read is reported. The reagent bag takes what the game marks as a crafting reagent. A warlock's soul bag in the reagent bag slot is treated as a soul bag.
- Quiet: nothing appears in chat at login. The window opens only when you ask. The panel appears only at a mailbox or banker, and stays closed for that visit once you close it. Both have a close X and close with Esc. Nothing opens or is read in combat, and the panel steps aside during a fight. `/stow off` pauses it on this character.
- It reads no combat data, so it works under Forever's addon limits.
- Tested with 270+ automated checks. Free and open source (MIT).
