# Pitchwise: are you ready for this raid, and can you say so in one line?

**Before you whisper a raid leader, Pitchwise checks your own character for that raid or dungeon. It flags an amulet left in the bank, an existing lockout, broken gear, full bags or no flasks, and it builds one honest line from what the game confirms: role, spec, item level, set pieces, key, lockout and consumables. You send it yourself.**

Pick-up raids for Onyxia, Hyjal Summit, the Barrow Deeps and UBRS all ask the same things: "spec? gear? attuned? saved? consumes?" Players type it from memory, forget that the Drakefire Amulet is in the bank, or find out at the portal that they are already saved. Pitchwise reads all of it from your character and puts it on one card.

## What it does
- **A readiness card for each place:** The Barrow Deeps, Hyjal Summit, Onyxia's Lair, Upper and Lower Blackrock Spire, Scholomance, Stratholme, Dire Maul and Blackrock Depths. Problems that stop you come first, such as being under level 60 for a raid or having the Drakefire Amulet in your bank instead of your bags (wearing it counts as carrying it). Next come things to sort before the pull: an existing lockout (with its boss progress and ID), broken or low-durability gear, fewer than 4 free bag slots, and no flask, elixir or potion in your bags. Last comes what helps, such as keys, set pieces and Onyxia's fire resistance.
- **One line for the leader**, for example `Ony: Healer, Holy Priest 60 - 11/40/0 - ilvl 58 - 5pc Vestments of the Devout - have Drakefire Amulet - not saved - 1 flask, 6 elixirs, 10 potions - fire res 85`. It is built only from what the game confirms. Anything unknown is left out, never guessed, and an amulet in the bank is shown as being in the bank.
- **You send it:** one click puts the line into your chat box, either as a whisper to your target or to the last person who whispered you, or ready for any channel. You press Enter. Pitchwise never sends anything.
- **Your choice of parts:** turn talent points, item level, set pieces, keys, lockout, consumables, resistance or professions on or off. Add a short note, such as "Discord ok". Set your role once per character. If the line gets too long, the parts leaders ask about least are dropped first.
- **All your characters:** every character you have logged in, with its readiness for the chosen place as of its last login. For example, "Alt 60 Warrior - Ony: not ready: Drakefire Amulet is in your bank".
- **Inside one of these places**, the card and the line are for that place. Elsewhere they use the last place you picked.

## Commands
`/pitch` window · `/pitch <ony|barrow|hyjal|ubrs|scholo|strat|dm|brd|lbrs>` card in chat · `/pitch line [place]` · `/pitch w <name> [place]` · `/pitch t [place]` (target) · `/pitch r [place]` (last whisper) · `/pitch role tank|heal|dps|auto` · `/pitch note <text>|clear` · `/pitch part <name> on|off` · `/pitch parts` · `/pitch alts [place]` · `/pitch forget <character>` · `/pitch status` · `/pitch test` · `/pitch off` / `/pitch on` · `/pitch help`

`/pitchwise` always works. Pitchwise only takes `/pitch` if no other addon uses it.

## Good to know
- Read-only: it reads your bags, equipment, durability, lockouts, talents, professions and resistances. It never sends chat or addon messages, never moves an item and uses no protected function.
- It never guesses. If an item is still loading, a stack is being moved or a slot can't be read, the last full read is kept. Item level, lockouts and consumables show as "not read yet" rather than zero, and they are left out of the line.
- Keys and attunement items are recognised by name, so a changed item ID does not break the check. Lockouts come from the game's own list, which arrives a moment after login.
- Quiet: nothing appears in chat at login. The window opens only when you ask, has a close X and closes with Esc. It doesn't open in combat, and it is not redrawn while closed or during combat. `/pitch off` pauses it on this character.
- It reads no combat data, so it works under Forever's addon limits.
- Tested with 170+ automated checks. Free and open source (MIT).
