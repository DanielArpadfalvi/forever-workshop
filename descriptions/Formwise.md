# Formwise: are my druid form bars set up?

**Learned Pounce at 36 and never put it on your stealth bar?** A druid has a separate action bar for Cat Form, for prowling, for Bear Form and for Moonkin Form, and the game never puts a new ability on any of them. Formwise checks each form bar against the abilities you know and fills the empty slots when you ask.

## What it does
- **Form bar check:** for every form you have, what you know but never placed on that form's bar (Rip on the cat bar, Ravage and Pounce on the prowl bar, Bash on the bear bar, Insect Swarm on the moonkin bar).
- **Wrong buttons:** buttons that can't be used in that form, like Healing Touch on the bear bar or Claw on the moonkin bar. Macros are never called wrong, so powershift macros are fine.
- **Fill on request:** `/forms place` or the window's button puts the missing abilities, highest rank, into the empty slots of that bar. It never overwrites a button and never works in combat.
- **One line after training:** out of combat, when a new ability is not on its form bar yet, or a new form's bar is empty. Only about what is new, never at login.
- **Follows your client:** the first time you shift or prowl out of combat it notes which bar the form really uses, so a client that keeps you on the cat bar while stealthed is handled too.

## Commands
`/forms` (window) · `/forms list` · `/forms place [cat|prowl|bear|moonkin|all]` · `/forms ignore <form> <spell>` · `/forms unignore <form> <spell>` · `/forms ignored` · `/forms notes on|off` · `/forms bars` · `/forms bars reset` · `/forms off|on` · `/forms help` (`/formwise` always works; the short `/forms` only when no other addon uses it)

## Good to know
- For druids only; on other characters it stays silent.
- Spells are matched by spell id, so it works in any client language. Old ranks count as placed (Rankwise handles ranks).
- Don't want Cower on your cat bar? `/forms ignore cat Cower` and it stops asking.
- `/forms off` pauses it on this character. The window closes with its X or Esc. Nothing is sent and nothing is printed in combat. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Rankwise · Selfcheck · Trainwise · Coatwise · Petwise · Boonwise · Stonewise · Supplywise · Muster · Assignwise · Prepwise · Rezwise
