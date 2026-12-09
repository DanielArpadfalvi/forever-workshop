# Closewise: the server is going down. What still fits?

**"Server shutdown in 15:00", in yellow text that scrolls away, an hour into a dungeon run. Closewise turns the server's notice into a countdown that stays on screen and tells you what still fits: your usual time for the dungeon you are in, your Hearthstone, a queued battleground and rested XP. It also keeps a log of every notice. It only reads; it never logs you out.**

On December 9 a restart on WoW: Forever came with 15 minutes' notice, hours before the raids opened. On the forums, players described a Sunken Temple group almost at the second boss and time already spent in UBRS when the notice came, a Hearthstone with 25 minutes of cooldown left, and a session that simply ended. Nobody can make the notice longer. Closewise helps you use the minutes you get.

## What it does
- **A countdown that stays:** when the server announces a shutdown or restart, a small bar shows the time left. The bar can be moved, and it turns orange and then red as time runs out. It survives `/reload` and switching characters, because the deadline is saved. Later notices from the server keep it exact, and a moved or cancelled shutdown is followed.
- **What still fits:**
  - **The dungeon or raid you are in:** how long you have been inside, and how long your visits here usually take. For example: "At your usual pace Sunken Temple needs about 33 min more; the shutdown is in 12 min." The usual time is the median of your own past visits and needs at least 3 of them. Until then it says there is not enough data.
  - **Battlegrounds:** a queued or ready match, and the most time a match that starts now can have.
  - **Your Hearthstone:** ready, ready before the shutdown, or ready only after it.
  - **Rested XP (below level 60):** whether you are in a rested area, a good place to log out.
- **Warnings:** an optional sound at 10, 5, 2 and 1 minute, and a reminder in chat at 2 minutes to log out yourself. Some players report losing progress after shutdowns, so logging out yourself first is the safe choice.
- **Tell group:** one click tells your party, raid or instance group how long is left, for example "Server shutdown in 12 min." It sends nothing unless you click.
- **A log of notices:** every notice with its date and time, how much warning it gave, whether it moved or was cancelled, and whether you were still online after the deadline. The log also shows how many notices came in the last 30 days and the median warning. You can copy it as plain text for a forum post or a ticket.
- **Your own countdown:** `/closing set 20`, if you saw the notice before you installed Closewise or before you switched characters.

## Commands
`/closing` window · `/closing set <minutes>` · `/closing clear` · `/closing tell` · `/closing history` · `/closing copy` · `/closing auto on|off` (the bar on its own) · `/closing sound on|off` · `/closing remind on|off` · `/closing reset` (bar position) · `/closing forget` (clears the log, asks to confirm) · `/closing status` · `/closing test` · `/closing off` / `/closing on` · `/closing help`

`/closewise` always works. Closewise only takes `/closing` if no other addon is using it.

## Good to know
- Closewise reads the shutdown and restart lines from the game's system messages. It understands "Shutdown in 15:00", "Restart in 1:00:00" and worded times such as "in approximately 15 minutes". A clock time such as "at 12:30 PST" is never read as a countdown. A notice that gives no time is shown as "announced, no time given", not as zero.
- Unknown is never "none": if your Hearthstone cooldown, your location or your level cannot be read, that line is left out rather than guessed.
- Visit times are your own, from all your characters. A corpse run after a wipe stays part of the same visit. Visits under 5 minutes or over 4 hours, visits with a relog in the middle and visits cut by a shutdown are not counted.
- Quiet: nothing appears in chat at login, and the bar never appears in the first seconds after login or in combat. If a notice comes during a fight, the bar waits until the fight ends. Once you close the bar, it stays closed for that notice. The window opens only when you ask. Every window has a close X and closes with Esc. `/closing off` pauses it on this character.
- Read-only: it hooks nothing, filters no chat, sends no addon messages and uses no protected function. It reads no combat data, so it works under Forever's addon limits.
- Tested with 190+ automated checks. Free and open source (MIT).
