# Loadward: which of my addons changed since I last played?

**An addon update turned something back on, and you only find out after the gold is gone. Loadward remembers your addon list per character and tells you what changed since you last checked: turned on, new, updated, no longer loading, turned off or removed. A small reminder appears next to the auction house, vendor and mailbox when a loaded addon changed this week. It only reads the list; it never turns an addon on or off.**

Addon managers update addons in the background. Sometimes an update or a reinstall leaves an addon turned on again, and its default settings may not be the ones you had. On December 9 a player on the WoW forums spent about 400 gold at the auction house that he did not mean to. An auction addon he had turned off was running again after an update, its buyout confirmation was off, and four bags went through at about 99 gold each. The same list helps with a different question: something broke since yesterday, so which addon changed?

## What it does
- **Per character, since your last check:** every addon that was **turned on** for this character (it was off), is **new**, was **updated** (old and new version), **no longer loads** (with the game's reason, for example "Out of date" or "Dependency missing"), is new but **turned off**, was **turned off**, or was **removed**. A game client patch since your last check is mentioned too.
- **A reminder where it matters:** when you open the auction house, a vendor or the mailbox, and a *loaded* addon was turned on, added or updated in the last 7 days, a small panel next to that window lists them. Addons whose name or notes mention auctions, selling, vendors or mail come first, marked "may buy, sell or send". This is a hint from their own description, not a verdict.
- **"Got it"** makes the current list your new starting point. Until then, the changes stay listed with the date Loadward first noticed each one.
- **Copy as text:** the change list in plain text, with the client build, for a bug report or a support ticket.
- **History:** recent changes on all your characters, with dates.
- **Ignore an addon's updates:** for addons that update every few days. Turning on, new and the rest are still reported.

## Commands
`/ldw` window · `/ldw list` · `/ldw seen` (confirm the list) · `/ldw history` · `/ldw copy` · `/ldw auto on|off` (the reminder) · `/ldw note on|off` (one line in chat a little after login, off by default) · `/ldw ignore <addon>` · `/ldw forget <character>` (asks to confirm) · `/ldw status` · `/ldw test` · `/ldw off` / `/ldw on` · `/ldw help`

`/loadward` always works. Loadward only takes `/ldw` if no other addon is using it.

## Good to know
- Read-only: Loadward never turns an addon on or off, never loads one and never changes another addon's settings. It hooks nothing, sends nothing to chat or to other players, and uses no protected function.
- The first time you log in on a character, the current list becomes the starting point and nothing is reported. Changes made before you installed Loadward cannot be known.
- It never guesses. If the game does not say whether an addon is on for this character, or has no version for it, Loadward claims no change. If any entry of the addon list cannot be read, the whole read is set aside, and nothing is concluded or stored from it.
- Quiet: nothing appears in chat at login unless you turn on `/ldw note`. The window opens only when you ask. The reminder appears only at the auction house, a vendor or a mailbox, and stays closed for the rest of the session once you close it. Every window has a close X and closes with Esc. Nothing opens in combat, and the reminder steps aside during a fight. `/ldw off` pauses it on this character.
- It reads no combat data, so it works under Forever's addon limits.
- Tested with 190+ automated checks. Free and open source (MIT).
