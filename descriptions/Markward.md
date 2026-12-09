# Markward: did that battleground pay you what it usually does?

**Reads your Marks of Honor, your battleground reputation and your honor before and after every match, and tells you when a match paid less than usual. You also get a plain-text note you can copy into a ticket, a warning when your marks would go over the Unique (30) limit, and mark counts in tooltips.**

On WoW: Forever, players keep reporting battlegrounds that paid less than expected: Alterac Valley wins without marks or reputation, and a Darkspear Islands win by flag capture that paid 90 reputation instead of 100. Nobody checks this after every match, and by the time you notice, nobody remembers which match it was. Every Mark of Honor is also Unique (30), so a win at 29 marks only adds one. Markward checks every match for you and keeps the numbers.

## What it does
- **Before and after:** it reads your marks, the battleground faction's reputation and your honor while you are queued in the world, and again after the match. The difference is what the match paid.
- **Compared with your usual:** each battleground and result (win or loss) is compared with what your own last matches paid. Until you have 3 of your own, marks are compared with the rule players report (3 for a win, 1 for a loss), and the line says so.
- **A short line only when something is off,** for example: `Alterac Valley win: +0 marks, usually 3 for a win here, +620 Frostwolf Clan, +412 honor.` Turn it to every match or off with `/mkw line`.
- **Mailbox hint:** if your bags were full at the end, it tells you to check your mailbox. Marks that turn up later outside a battleground are noted on the short match.
- **Ticket note (`/mkw ticket`):** your character, the time, the battleground, the result as the game reported it, the counts before and after, and your usual. It is plain text you can copy. No other player is named.
- **Unique (30) warning:** when you queue, it tells you if a win would not fit (for example 29 of 30 marks) and reminds you that mark turn-in quests take 3.
- **Tooltips on Mark of Honor items:** how many you hold (bags and bank), room left, what a win or loss usually gives, and your other characters' counts.
- **Window (`/mkw`):** your marks, your last matches with what they paid, what is usual for every battleground, and all your characters.
- Knows Warsong Gulch, Arathi Basin, Alterac Valley and Darkspear Islands.

## Commands
`/mkw` window · `/mkw last [n]` · `/mkw usual` · `/mkw ticket [n]` · `/mkw marks` · `/mkw line short|all|off` · `/mkw cap on|off` · `/mkw tip on|off` · `/mkw test` · `/mkw forget last` · `/mkw clear` · `/mkw off` / `/mkw on` · `/mkw help` (`/markward` works too; `/mkw` is only taken if no other addon uses it)

## Good to know
- Read-only: it reads your bags, reputation and honor. It never moves items, never clicks anything for you, never posts in chat and sends no addon messages. It reads no combat data, so it works under Forever's addon limits.
- It never guesses. A value it could not read is "unknown", never 0, and an unknown is never reported as a shortfall. If it has no reading from before the match (for example, you joined a match already running), it says nothing about that match.
- It never accuses anyone. "Less than usual" means less than your own history or the reported rule, nothing more. A match where you reached exalted or the 30-mark limit is not called short.
- One unusual match does not change "usual". If the amount really changes and stays changed for 5 matches in a row, Markward accepts the new amount.
- Quiet: nothing in chat at login or after `/reload`. Lines wait until a fight is over. The windows have a close X, close with Esc and never open in combat. `/mkw off` pauses it on this character.
- Survives `/reload`, also in the middle of a match.
- Everything stays on your computer. Tested with 200+ automated checks. Free and open source (MIT).
