# Stancewise: are your warrior abilities on the right stance bars?

**Learned Defensive Stance and your action bar went blank?** Every warrior stance has its own main bar, and the game never tells you what is missing from it. Stancewise checks your Battle, Defensive and Berserker bars for the role you play (tank, arms or fury), out of combat, and shows what to fix.

## What it does
- **Per-stance check:** one column per stance with the abilities your role needs there. Red: not reachable in that stance. Yellow: on a bar but no key bound. Green: ready, with its key.
- **Wrong stance:** flags abilities placed on a stance page where they cannot be used, like Overpower on the Defensive bar or Taunt on the Berserker bar. Stance-switching macros are left alone.
- **Knows what goes where:** Overpower for fury lives in Battle, Execute in Berserker, Sunder and shouts in your home stance; bars that do not swap with stance count for every stance.
- **New abilities:** after a trainer visit, a talent point or a new stance, one line out of combat if something new is not on its bar yet, or the window opens once when you close the trainer.
- **Learns Forever's rules:** if an ability works in a stance the classic rules say it should not, cast it there once and Stancewise remembers.
- **Shield note:** tells a tank when the shield abilities have no shield to work with (none equipped, or only in the bags).
- **Pick up and drop:** click an ability in the window to put it on your cursor, then drop it on the bar yourself. Right-click ignores one you do not want.

## Commands
`/stance` (window) · `/stance check` (summary in chat) · `/stance role tank|arms|fury|auto` · `/stance ignore <ability>` and `/stance unignore <ability>|all` · `/stance warn on|off` · `/stance auto on|off` · `/stance sound on|off` · `/stance forget` · `/stance off|on` (pause on this character) · `/stance help` (also `/stancewise`; `/stance` only when no other addon uses it)

## Good to know
- Only active on warriors. The role follows your current stance unless you set one.
- Never places, casts or changes anything for you, and does nothing in combat. Esc or the X closes the window, and it does not reopen on its own for the same problems.
- Quiet at login. Sound is off unless you turn it on. Spell names come from the game, so any client language works.
- With Bartender4, Dominos or ElvUI bars, the key check is skipped and every non-stance bar counts as reachable.
- Nothing is sent or collected. Free and open source (MIT).
