# Feastwise: which of your characters still owes Greatfather Winter?

**Winter Veil quests are once per character and a quest not handed in by the end is lost. Feastwise keeps every alt's checklist on one board, and is honest about what the game has and has not shown yet.**

The Feast of Winter Veil gives every character its own one-time quests: Greatfather Winter and his treats, The Reason for the Season, the Greench chain, Metzen the Reindeer, and presents under the tree. Some need a certain level, some need cookies and milk, and nothing on Forever tracks them across your alts. Feastwise does.

## What it does
- **The event window:** "starts in", "ends in" and a final-days warning, in realm time. Feastwise reads the game's own calendar when it answers. Otherwise it uses the guides' dates (December 15, 06:00, to January 2) and labels them "expected" until the game shows the event: an event quest during the expected dates, or a word with Greatfather Winter. A quest left over in your log from last year does not count.
- **A checklist for every character:** each quest is done, in the log (with its objectives), open, level too low, or unknown. Characters are saved account-wide, per event year. An alt's level is the one from its last login, marked `low*` on the board.
- **Never a guess:** quest IDs come from classic data. Feastwise trusts an ID only after the game shows it with the expected title. If a quest with that title is handed in under a different ID, Feastwise learns the new one. Until then the step says "unknown" and tells you why.
- **Shopping list:** what this character's open quests still need (Gingerbread Cookies, Ice Cold Milk from innkeepers), with bag counts. While a quest is in your log, its objectives come from the game.
- **Presents:** a present counts once it appears in your bags during the event, or its quest is handed in. One taken out of the bank, the mailbox or a trade does not. Whether it can be opened is what the game says. Feastwise never assumes a date.
- **The board:** one row per character and one column per quest, with a "still open" filter. Esc closes it, you can drag it anywhere, and it remembers where you put it. It never opens in combat.
- **One quiet reminder:** while the event is on, if this character has open steps, you get one line after login, once a day. Turn it off with `/feast remind`.

## Commands
`/feast` board · `/feast status` · `/feast shop` · `/feast remind` · `/feast hide <character>` · `/feast off` / `on` · `/feast help`
(`/feastwise` always works; `/feast` only if no other addon uses it.)

## Good to know
- **Not confirmed yet:** Forever's exact quest IDs, level gates and dates are unconfirmed until the event opens. They come from classic-era guides; the dates come from client data, not from Blizzard. Expect more "unknown" in the first minutes of the event. That fills in as the game shows each quest. The quest giver in game always wins.
- **English quest titles:** Feastwise matches English quest titles. On another client language, steps stay "unknown" unless the game confirms the quest IDs.
- **Read-only:** Feastwise never accepts, hands in, opens, buys or posts anything. Scans pause in combat, and it is silent outside the event.
- **Other holidays:** the data is modular. Lunar Festival and others can be added once Forever runs them.
- Tested with 291 automated checks, plus checks for hidden (secret) values. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Weekwise (weekly chores) · Altwise · Keyward · Cooldowner and many more at forever-workshop.pages.dev
