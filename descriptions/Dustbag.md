# Dustbag: what has been sitting in your bags for days?

**Your bags are full again. Of what?** Dustbag knows when you last touched each item, and `/dusty` lists what has been sitting there for a week, with what a vendor would pay for it.

## What it does
- **Knows the age:** an item counts as touched whenever its count in your bags changes.
- **Dusty list:** `/dusty` lists items untouched for 7 days (or `/dusty 3` for three), oldest first, with vendor value and a total.
- **Careful selling:** `/dusty sell` at an open merchant sells only dusty poor (gray) items, at most 12 stacks at a time so all of them can still be bought back, only when you type it, never in combat.
- **Keep list:** `/dusty keep hearthstone` and it is never listed again (`/dusty unkeep` to undo).
- **Per character:** each character's bags are tracked on their own.

## Commands
`/dusty [days]` · `/dusty sell` · `/dusty keep <item>` · `/dusty unkeep <item>` · `/dusty days <n>` · `/dusty help` (`/dustbag` always works; `/dusty` is used only when no other addon has it)

## Notes
- Ages start when you install it, so the first items show up after a week (or try `/dusty 1`).
- Nothing is sold or deleted unless you type `/dusty sell`, and then only gray items.
- No personal data is collected and nothing is sent anywhere. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Grindwise · Craftlore · Repwise · Townlore · Rarelore · Lootlore · Vendorwise · Muster · Watchers Ledger · Slotwatch · Pacekeeper · Doorcheck · Trainwise · Second Wind · Ding Diary · Questscribe · Questmates · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
