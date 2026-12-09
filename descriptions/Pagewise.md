# Pagewise: which Stranglethorn pages do you still need?

**Barnil Stonepot's book takes 15 pages in four chapters. Pagewise counts every page in your bags, bank and mail, knows which chapters you already handed in, and tells you exactly which pages are missing and which ones are spares.**

The Green Hills of Stranglethorn pages drop all over Stranglethorn. By the end of the zone most players have a pile of pages and no idea which ones they still need. The spares sit in bags and banks while other players buy the same page on the auction house. Players on the Forever forum still complain about it twenty years later. Pagewise keeps the list for you.

## What it does
- **Chapter board:** Chapter I (pages 1, 4, 6, 8), II (10, 11, 14, 16), III (18, 20, 21, 24) and IV (25, 26, 27). Each one is ready to hand in, complete but with a page still in the bank or mail, missing particular pages, or already handed in.
- **Spares:** pages you hold more than once, and every page of a chapter you already handed in. You also see what they are worth at a vendor.
- **A line when a page drops:** for example `Page 14 (Chapter II): new. Chapter II 3 of 4, still missing 16.` or `Page 10 (Chapter II): spare, you already had it.` It stays quiet while a mailbox, bank, trade window, vendor or auction house is open, so moving pages around is never reported as loot.
- **Tooltips on pages and chapters:** which chapter a page belongs to, how many you hold and where, whether you need it, and which of your other characters has a spare.
- **"LF pages" line:** `/pages lf` (or the button) puts `LF Green Hills of Stranglethorn pages 8, 16 - have spare 1 to swap` into your chat box. You choose the channel and press Enter. Pagewise never sends chat itself.
- **Swap finder (opt-in):** turn on `/pages share on`, then press Ask. Guildmates and group members who also have Pagewise with sharing on answer with their spare and missing page numbers. You see who has a page you need and who needs one of your spares. Nothing else is sent.
- **Card at Barnil Stonepot:** when you talk to him, a small card beside his dialog shows what you can hand in now. It never clicks or accepts anything for you.
- **Your characters:** pages and chapters on every character, and which alt holds a spare you need.

## Commands
`/pages` window · `/pages list` · `/pages alts` · `/pages lf` · `/pages share on|off` · `/pages ask` · `/pages alert on|off` · `/pages card on|off` · `/pages tip on|off` · `/pages forget <character>` · `/pages test` · `/pages off` / `/pages on` · `/pages help` (`/pagewise` works too; `/pages` is only taken if no other addon uses it)

## Good to know
- Pages and chapters are matched by item ID, and handed-in chapters come from the game's quest flags. The IDs come from Wowhead's Forever data.
- It never guesses. If a count or a quest flag cannot be read yet, that part shows as "not known yet". It is never listed as missing or spare, and stored data is not overwritten.
- Mail is counted as of your last mailbox visit. If your inbox holds more mail than it shows, the window says so.
- Swaps are strictly opt-in on both sides and only work within your guild and your group. Answers from anyone who is not a current member are ignored, and so are answers nobody asked for. Players who leave are dropped. No names are posted anywhere.
- Quiet: nothing in chat at login or after `/reload`, and lines wait until a fight is over. The windows have a close X, close with Esc and never open in combat. If you close the card, it stays closed until your next visit. `/pages off` pauses Pagewise on this character.
- Read-only: it never moves items and sends no chat of its own. It reads no combat data, so it works under Forever's addon limits.
- Everything stays on your computer. Tested with 240+ automated checks. Free and open source (MIT).
