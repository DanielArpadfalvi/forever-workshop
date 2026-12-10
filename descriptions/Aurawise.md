# Aurawise: which paladin runs which aura, and who judges what?

**Three paladins in group 1, all on Devotion Aura, and nobody on Judgement of Wisdom?** Aurawise is the paladin duty sheet for your party or raid: auras per subgroup, one paladin per Judgement, and who saves Divine Intervention and Lay on Hands for whom. Fill it with one click, share it with the other paladins, post it to raid chat.

## What it does
- **Auras per subgroup:** a paladin aura only reaches its own party, and the same aura twice in one group does not stack. Aurawise reads the real raid groups and gives each paladin in a group a different aura, in the order of the profile you pick (melee raid, caster heavy, fire, frost or shadow fight). Sanctity Aura only goes to a paladin who has the talent; whoever already runs a wanted aura keeps it, so fewer people have to switch.
- **Judgements:** one paladin each on Judgement of Wisdom, of the Crusader and of Light (only to paladins who know the seal), so two of you do not overwrite each other on the boss.
- **Divine Intervention:** picks a paladin who has a Symbol of Divinity and the spell off cooldown, and a priest (or another resurrecter) to save it for. It warns when the caster has no Symbol or the spell is on cooldown.
- **Lay on Hands:** spreads the paladins' Lay on Hands over the main tanks, with the cooldowns shown.
- **Checks:** duplicate auras in a group, duplicate judgements, someone running a different aura than planned, groups without a paladin, targets who left, paladins without the addon.
- **Sharing:** "Send to group" passes the plan to everyone's Aurawise (leader, assistant or a paladin can send). Paladins with the addon also share which auras and seals they know, their Symbols of Divinity and their cooldowns. "Post to chat" writes the plan to party/raid chat, "Whisper the rest" tells paladins without Aurawise their part.
- **Your part:** when a plan arrives you get one line with your duty, and out of combat a short note if you run a different aura than planned (not while mounted, at most every 10 minutes).

## Commands
`/aw` (the sheet) · `/aw fill` · `/aw clear` · `/aw set <paladin> <aura>` · `/aw judge <paladin> <wisdom|crusader|light|justice|none>` · `/aw di <paladin> <target>` · `/aw loh <paladin> <target>` · `/aw profile raid|caster|fire|frost|shadow` · `/aw dicount 1|2` · `/aw check` · `/aw me` · `/aw send` · `/aw post` · `/aw whisper` · `/aw remind on|off` · `/aw sound on|off` · `/aw auto on|off` · `/aw off|on` · `/aw help` (`/aurawise` always works; `/aw` only when no other addon uses it)

## Good to know
- Blessings are not part of it: use your blessing addon for those.
- Nothing is cast for you and nothing happens in combat: notes wait until the fight is over, and the sheet never opens by itself in combat. A new plan opens the sheet only out of combat, not again for 15 minutes after you closed it, and never after `/aw auto off`.
- Chat posts and whispers only go out when you click or type the command. Quiet at login, sound off by default, `/aw off` pauses it on one character.
- Auras and seals are recognised by spell id and the game's own spell names, so the language of the client does not matter. Free and open source (MIT).
