# Batchwise: did your Create All really finish?

**Watches your "Create All" crafting: it tells you up front how many you can make, whether the results fit in your bags and how long it takes, shows the progress, alerts you with a sound and a taskbar flash when the batch finishes or stops early (and says why), and checks that every craft really gave its item.**

On WoW: Forever many crafts take 30 seconds or more, and a lot of recipes need a station: a spinning wheel, a tanning rack, a moonwell, a campfire. "20 minutes to craft 20." So everyone does the same thing: press Create All, walk away, come back. Too often the batch stopped after three crafts: bags full, a reagent ran out, you bumped a key, a mob walked by, the window closed. And some players lost the materials of a craft that never finished ("Mooncloth craft failed: materials consumed, no item received"). Batchwise is the friend who keeps an eye on the crafting while you are away.

## What it does
- **Before you start:** a line under the profession window for the selected recipe: materials for how many, how many results fit in your bags (free slots plus the room left in a partly filled stack), the time for the whole batch, and whether the station is there. It warns you if the batch will stop early.
- **While it runs:** a small panel with "7 / 20 crafted" and the time left. Times are learned from your own crafts for each recipe, so they match Forever's real cast times.
- **When it ends:** one chat line, an optional sound and a taskbar flash (so you notice while alt-tabbed). If it stopped early, it says why: bags full, out of materials, you moved, away from the station, combat, window closed, or interrupted, with a tip to fix it.
- **Bag check after every batch:** did each finished craft put its item in your bags? Were materials used up by a cast that never finished? Problems get a receipt with item and spell IDs, the materials used and the amounts, ready to copy into a support ticket.
- **Batch log:** `/bw` lists your batches (finished, stopped early, problems), and today's crafting time.

## Commands
`/bw` window (batch log) · `/bw plan` · `/bw log [n]` · `/bw ticket [n]` · `/bw test` · `/bw status` · `/bw auto on|off` (progress panel) · `/bw strip on|off` (plan line) · `/bw sound on|off` · `/bw flash on|off` · `/bw done on|off` (also alert on a clean finish) · `/bw min <n>` · `/bw off` / `/bw on` · `/bw clear` · `/bw help`

`/batchwise` always works. Batchwise only takes `/bw` if no other addon is using it.

## Good to know
- Batchwise never crafts, clicks or stops anything for you. It only watches the Create button you pressed (a post-hook), your own spell casts and your bags.
- It only reports a missing item when the bags prove it: the materials of that craft are gone, the item is not there, and nothing else touched your bags (loot, mail, vendor, trade, bank, auction house, a deleted item). An item that is still loading never counts as missing, and a single quiet craft stays quiet.
- Quiet: nothing in chat at login, batches of one craft give no alert unless something went wrong (`/bw min` changes that). No panel opens in combat: the line comes after the fight. Every window has a close X and closes with Esc, and a panel you close stays closed for that batch. `/bw auto off`, `/bw strip off`, `/bw sound off` and `/bw flash off` turn the parts off, and `/bw off` pauses it on this character.
- Works with the Forever client's profession window (C_TradeSkillUI) and falls back to the classic trade skill window.
- Everything stays on your computer. It sends nothing, posts nothing and reads no combat data, so it works under Forever's addon limits.
- Tested with 250+ automated checks. Free and open source (MIT).
