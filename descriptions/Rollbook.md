# Rollbook: who won what in this run?

**Third blue for the same rogue, or does it just feel that way?** Rollbook writes down every item won by roll in your group, run by run, so you can check instead of guess.

## What it does
- **Every roll win:** uncommon and better items won by roll, with the winner, read from the game's own loot messages (matched using your client's own wording, so it is not tied to English).
- **This run:** `/won` lists the current run by player, most items first.
- **Player history:** `/won healz` lists everything that player won while you were in the group.
- **Share on request:** `/won share` posts a one-line count to your party or raid, only when you type it.
- **Runs:** a run is one instance visit, or a group outdoors; a break of two hours starts a new one. The last 30 runs are kept.
- **Live roll panel (new in 0.2.0):** while items are being rolled on, a small panel shows one card per item: the item, a countdown, who picked Need, Greed, Disenchant or Pass, their roll numbers, and how many group members have not chosen yet (with names when five or fewer). The winner is highlighted for a few seconds, then the card goes.

## Commands
`/won` · `/won <name>` · `/won runs` · `/won share` · `/won clear` · `/won help` (also `/rollbook`)

Live panel: `/won live on` (every roll) · `/won live auto` (in any group) · `/won live default` (dungeons and raids only, the default) · `/won live off` · `/won live test` (a sample card, to drag the panel into place) · `/won live reset` (position)

## Notes
- Only you need it: it reads the messages your own game shows.
- Nothing is posted unless you type `/won share`. Free and open source (MIT).
- The live panel only reads: it never rolls for you and never posts. It reads the same loot messages your chat shows, so it knows only what they say. If a message is hidden or not understood, the card shows "?" and does not guess. If the same item is rolled twice at once, the messages cannot tell the two rolls apart: Rollbook matches them in order and says so on both cards.
- "Still choosing" counts group members with no choice message yet, so it also counts anyone out of range of the loot. If your client does not show the individual roll messages, the count shows "?".
- The panel does not open in combat; a roll that starts in a fight shows when the fight ends. It stays put when you press Esc. The close button hides it until the next roll. It remembers its position per character.
- The live panel is new and has not yet been checked against every client language and loot setting. Recording wins works as before either way.

## More from Forever Workshop
Small, free addons for Forever: Pugbook · Pathwise · Supplywise · Dustbag · Grindwise · Craftlore · Repwise · Townlore · Rarelore · Lootlore · Vendorwise · Muster · Watchers Ledger · Slotwatch · Pacekeeper · Doorcheck · Trainwise · Second Wind · Ding Diary · Questscribe · Questmates · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
