# RollCall: a /roll referee

**"Wait, who won? Did he roll twice?"** RollCall keeps track of every `/roll` in a loot roll: the first roll of each player counts, rerolls and wrong ranges are flagged, ties are spotted, and the winner is announced in one click.

## What it does
- **Roll window:** `/rc start [item]` opens a 30-second window that lists rolls highest first.
- **Fair by default:** only the first 1-100 roll counts. Rerolls and `/roll 1000` are shown and flagged.
- **Ties:** detected and announced as "roll again".
- **Announce winner:** one click posts the result to your group (raid, party or instance chat). Solo, nothing is sent.
- **Luck stats:** `/rc luck` shows how many rolls you made, your average, your 100s and your 1s.
- **Commentary:** a little cheer for a perfect 100 and sympathy for a 1 (in your own chat only).

## Commands
`/rc start [item]` · `/rc announce` · `/rc luck` · `/rc log` · `/rc window <seconds>` · `/rc quiet` · `/rc off|on`

`/rollcall` always works; `/rc` is used only when no other addon (such as RCLootCouncil) has it.

## Notes
- Reads the game's own roll message in your client's language.
- During a boss fight the game may hide chat from addons: RollCall then warns that a roll may be missing and does not announce on its own (`/rollcall announce anyway` after you checked), and it never posts while chat is locked.
- Only Announce (the button or `/rc announce`) sends a chat message, and only to your group.
- Free and open source (MIT).

## More from Forever Workshop
Small, free addons for the fun side of Forever: EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox
