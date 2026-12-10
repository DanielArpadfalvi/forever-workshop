# Reservewise: soft reserves for Forever raids, inside the game

**Onyxia's Lair, Hyjal Summit and Barrow Deeps open on December 9. Who reserved the Head, who is still missing a reserve, and who actually rolled for it?**

Soft reserves usually live on a website, in a spreadsheet and in the raid leader's memory. Reservewise keeps them in the game. Raiders reserve by whispering the leader, everyone running the addon sees the reserves on item tooltips and loot rolls, and the leader can start a roll that only counts the reservers.

## For raiders
- **No addon needed to reserve:** whisper the leader `sr [item]` (shift-click the item or just type its name). You get an answer: reserved, changed, already reserved, over the limit or locked.
- `sr list` shows your reserves, `sr clear` removes them.
- **With the addon:** the leader's list comes to you automatically. Item tooltips say who reserved the item, and a loot roll shows the reservers next to the roll window.

## For raid leaders
- **Open a session:** `/sr start ony 1` (raid and reserves per player; any raid name works). `/sr announce` tells the raid how to reserve.
- **Lock** the list when the pull starts; you can still add or remove reserves by hand.
- **Missing list:** who in the raid has not reserved yet.
- **Import from softres.it:** paste its CSV export. Names are matched to the raid, also by first name when a Forever surname is missing.
- **Roll referee:** `/sr roll [item]` announces the roll to the reservers, counts only their first 1-100 roll, ignores everyone else, rerolls ties, names who did not roll and announces the winner. A single reserver gets the item without a roll, and someone who already won an item is left out when its second copy drops.
- **Loot window:** when you open loot, reserved items are listed with their reservers.
- **Export:** the reserves and the awarded items as plain text to copy.

## Commands
`/sr` window · `/sr start <raid> [n]` · `/sr announce` · `/sr lock` · `/sr unlock` · `/sr add <player> <item>` · `/sr remove <player> [item]` · `/sr list` · `/sr missing` · `/sr roll <item>` · `/sr cancel` · `/sr import` · `/sr export` · `/sr end` · `/sr whisper` · `/sr tooltip` · `/sr off|on` (`/reservewise` always works; `/sr` is used only if no other addon has it)

## Notes
- Reservewise only talks while you run a session: it answers whispers that start with `sr`, and posts to raid chat when you announce or roll. Raiders without a session never post in chat. Nothing is posted while the game locks chat during an encounter; you see the line yourself instead. In instance groups it uses instance chat.
- Only the raid leader's or an assistant's list is accepted by other players' addons.
- Works with any loot method; Reservewise does not hand out loot itself.
- Tested with 384 automated checks. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Fairroll (loot rules) · Rollbook (loot history) · Muster (raid builder) · Weekwise (raid lockouts) and many more at forever-workshop.pages.dev
