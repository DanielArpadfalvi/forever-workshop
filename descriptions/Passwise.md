# Passwise: who is this item for, and how long can you still trade it?

**Won the wrong item, or promised the drop to the healer? Passwise keeps your loot trade window in view: time left, who rolled, who was there. The trade is one click, and you get a quiet warning before the window closes.**

On WoW: Forever, a Bind on Pickup item you loot in a group can still be traded to the players who were eligible for it, but only for a limited time. Pick-up groups rely on it all the time: whoever wins an item they don't need is expected to trade it on, and the raids that opened on December 9 add more of it. The game only shows the time in the item's tooltip. It doesn't remember who it was for, and nothing warns you before the window closes. Once it closes, the item is yours for good, and the person you promised it to is out of luck.

> **Beta:** this first version has passed automated tests and an independent code review, but has not yet been tried in the live game. If something looks wrong, please tell us on GitHub.

## What it does
- **Finds your tradeable loot:** every item in your bags with the "You may trade this item…" line, with the time left. It reads the game's own tooltip line rather than guessing.
- **Remembers the drop:** the boss and zone, whether you won it by roll, every Need and Greed roll on it, and who was in your group when it dropped.
- **Promise it:** to a name or your target (`/pw promise 1 Ann`). A wrong name never replaces an existing promise.
- **One-click trade:** when you open a trade, a small panel next to it lists your tradeable items for that player. Items promised to that player come first, then items they asked for, then items they were in your group for. **Put in** places that exact item, after checking it is still the same one. The game still decides who is eligible.
- **Warns you in time:** a card (or a chat line) 20 minutes before a promised item's window ends, and again at 5 minutes. Never during a fight; warnings wait until it ends.
- **Offer it to the group:** mark an item as up for trade. Group members with Passwise see it under the Group tab and can **Ask for it**, and you see who asked. **Post offers** writes one line to party, raid or instance chat on your click.
- **Whisper on a click:** "I have [item] for you, tradeable for about 1h 10m more."
- **Says what happened:** handed to whom (only when it showed up in a completed trade), equipped, kept until the window closed (early, if it was enchanted), or ran out. If you promised it to someone else, the history says so too. Copy everything as plain text with **Copy report**.

## Commands
`/pw` window · `/pw list` · `/pw status` · `/pw promise <n> <name|target>` · `/pw unpromise <n>` · `/pw offer <n> [off]` · `/pw remind <n>` · `/pw announce` · `/pw report` · `/pw scan` · `/pw warn <minutes>` · `/pw auto on|off` · `/pw sound on|off` · `/pw trade on|off` · `/pw share on|off` · `/pw off` / `/pw on` · `/pw clear` · `/pw help`

## Good to know
- Passwise never trades, rolls, or posts by itself. Whispers and chat posts happen only when you click. Group sharing uses hidden addon messages to your party or raid only, never by whisper, and only from players in your group.
- Nothing opens or plays in combat. Every window closes with its X or Esc. `/pw auto off` replaces the card with chat lines, `/pw off` pauses Passwise on this character (items are still tracked quietly), and login is silent.
- It works from bag tooltips, loot and roll lines, and the trade window. It doesn't use the combat log, so it works under Forever's addon limits.
- If something can't be proven, Passwise says it doesn't know. An item that leaves your bags without a completed trade (for example, moved to the bank) is listed as "not in your bags", not as handed over.
- Tested with 190+ automated checks. Free and open source (MIT).
