# Coinward: who just sent you that gold?

**Keeps gold from strangers out of your bags until you decide. When someone you don't know mails you gold, Coinward covers Open All and the letter's coin button and lets you send the gold back in two clicks. It also covers the Trade button when a stranger hands you gold for nothing, and it keeps a dated record you can paste into an appeal.**

WoW: Forever players are being suspended over gold they never asked for. A guild leader was banned after a troll mailed him 20g bought from a seller, and he had taken it with Open All without looking. Mages and warlocks were suspended after a gold farmer paid them for ports. Players report flags after 20 or more COD mails in a day. Appeals can take a month and come back with a generic reply. Open All sweeps up every coin before you read a single sender, and a mail that holds only coins disappears once the gold is taken. Coinward makes you see the sender first.

## What it does
- **Reads every sender in your mailbox.** Gold from your own characters, your friends, your Battle.net friends' characters, your guild and names you trust passes through. So do auction mail, system mail, COD mail and your own returned mail. Anything else is "stranger gold".
- **Opens a mailbox panel** beside the mail window. It lists each stranger mail with the sender, the amount, the subject and when it first arrived. Each mail has three buttons: **Return** sends it back, **Trust** lets this name through from now on, and **Take** takes the gold. Return and Take need a second confirming click. Before doing anything, Coinward reads the mail again to check it is still the same one.
- **Covers Open All** (Blizzard's button, or the Open All button of Mailroom or Postal) while stranger gold is waiting. **"Open All anyway"** lifts the cover after a second click and writes your choice in the record.
- **Covers the coin button** of an open letter from a stranger. You need two clicks to take the gold.
- **Checks trades.** When a stranger offers gold above your limit (1g by default) and you give nothing back, Coinward covers the Trade button and opens a small panel. Write what the gold is for ("portal to Darnassus"), then click **Accept anyway**. If the stranger adds more gold, the cover comes back.
- **Keeps a record of what really happened.** Coinward records every mail it saw, each gold you returned or took (including gold taken by Open All or by another addon), each trade with gold, and each mail you sent with gold or COD. Each entry has a date, a name and an amount. **Copy report** turns it into plain text for a ticket or an appeal.
- **Gives a COD heads-up** when you reach your chosen number of COD mails in 24 hours (15 by default). The "20 a day" figure is what players report; Blizzard has not confirmed it.

## Commands
`/cw` window (your record and trusted names) · `/cw mail` · `/cw report [days]` · `/cw last [n]` · `/cw trust <name>` · `/cw untrust <name>` · `/cw trusted` · `/cw note <text>` · `/cw trade <gold>` · `/cw cod <n>|off` · `/cw guild on|off` · `/cw friends on|off` · `/cw block on|off` · `/cw auto on|off` · `/cw sound on|off` · `/cw test` · `/cw status` · `/cw off` / `/cw on` · `/cw clear` · `/cw help` (`/coinward` works too; `/cw` is only taken if no other addon uses it)

## Good to know
- Coinward never takes, returns or accepts anything on its own. Every action needs your click, and the risky ones need a second click. The covers are Coinward's own frames, so nothing protected is touched.
- Coinward does not judge anyone from gold going up or down. It records only what it saw in the mailbox and the trade window, and what you clicked.
- Coinward cannot tell an honest tip from a seller's delivery. It makes you look first, and the record shows when and how you looked. Whether a strike is fair is still up to Blizzard.
- Quiet: nothing in chat at login. In a fight no panel opens and no new cover appears; they come after combat. Every panel has a close X and closes with Esc, and the mailbox panel stays closed until new stranger gold arrives. `/cw auto off` swaps the panel for one chat line, `/cw block off` turns off the covers, `/cw sound off` mutes it, and `/cw off` pauses it on this character.
- Coinward sends a message only when you click **Whisper sender** in the window. It is a polite whisper to the sender, and if chat is locked down you get a local note instead.
- Everything stays on your computer. It reads no combat data and posts nothing on its own.
- Tested with 280+ automated checks. Free and open source (MIT).
