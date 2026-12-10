# Tunebook: what changed in your spells since last login?

**Touch of the Grave went from 5% to 4%, Mend Pet from 245 to 306 per tick, and players found out on the forums, days before (or without) a patch note.** Tunebook remembers what your own client says about your spells, racials, talents and pet abilities, and tells you when something is different the next time you log in, with nothing changed on your side.

## What it does
- **Your whole spellbook, racials included:** the tooltip text with its numbers, the cost, cast time, range and cooldown of every spell you know, read out of combat.
- **Talents and pet abilities too:** every talent in your trees (taken or not) and your pet's abilities, kept per pet family.
- **Clear summaries:** "Mend Pet (Rank 5): your pet for 245 -> 306 (+25%)", "Volley: causing 88 -> 70 (-20%)", "cast time 3 sec -> 2.5 sec", or the words that changed when the wording itself was rewritten.
- **Spells that appear or vanish:** a spell you did not learn (Apprentice Riding granted at login), a spell that is gone from your book, or a talent added to or removed from a tree.
- **Your own changes are not hotfixes:** a level up, a respec, a trainer visit or a quest reward explains a difference, and the baseline moves quietly. Gear and buffs only explain the numbers that follow them; a value that stayed the same through earlier gear or buff changes is reported even when your buffs are not the same as last time.
- **Read twice:** a new value is believed only when it is read again half a minute later or in the next session, so a half-loaded tooltip or a short buff never makes an entry. Instant casts from Presence of Mind or free casts from Clearcasting are ignored.
- **Patch or hotfix:** a new client build is noted in the log, so you can tell a patch from a silent server-side change.
- **All your characters:** the log is shared; the same change seen by an alt is one entry, "also on 1 other character".
- **Same for you?** The Ask group and Ask guild buttons post up to three short lines asking others whether they see the same numbers. Only on a click.
- **Report:** a Markdown table (date, kind, spell, change, client build) to copy for the forums or a bug report. No character names in it.
- **Tooltips:** a recently changed spell shows "Tunebook 2026-12-09: your pet for 245 -> 306 (+25%)".

## Commands
`/tune` (the log) · `/tune recent [n]` · `/tune spell <name>` · `/tune check` · `/tune report` · `/tune share party|guild` · `/tune ignore|unignore <spell>` · `/tune stats` · `/tune alerts on|off` · `/tune auto on|off` · `/tune tooltip on|off` · `/tune sound on|off` · `/tune forget confirm` · `/tune forget all confirm` · `/tune off|on` · `/tune help` (`/tunebook` always works; the short `/tune` only when no other addon uses it)

## Good to know
- It learns from the moment you install it; nothing is shipped. The first login is the baseline, so it cannot know what changed before that. "Noticed" is the first time your client showed the new value, not the hour it was changed.
- Quiet login: nothing is said at login. One chat line comes a minute later, out of combat, and only when something changed for this character. The log never opens by itself unless you turn on `/tune auto on`, and if you close it, it stays closed for the session. `/tune off` pauses it on one character.
- Nothing is read in combat; the next look comes after the fight. It does not use the combat log.
- Vendor and trainer prices, item levels and recipes are Patchbook's job; Tunebook is only about your spells, talents and pet.
- Nothing is sent anywhere unless you press a share button, and no personal data is collected. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Patchbook · Rewindbook · Pointwise · Rankwise · Trainwise · Selfcheck · Heelwise
