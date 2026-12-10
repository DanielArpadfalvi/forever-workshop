# Prepwise: raid consumable check for Forever

**Who came without food, whose elixir runs out in four minutes, and who never drank a new one after the last wipe?**

In Forever, world buffs end when you enter a raid, so the raid runs on flasks, elixirs and food. Elixirs and food also end when you die; flasks stay. Prepwise reads everyone's buffs, checks them against what the raid asked for, and shows who is ready. The other raiders do not need the addon.

## For the raid leader
- **One check:** `/prep check` (or automatically when your ready check ends) lists everyone who is missing something, problems first: missing flask, elixir or food buff, buffs ending within 10 minutes, offline.
- **Lost since the last check:** after a wipe you see whose elixirs and food fell off and were not taken again.
- **Profiles:** light (food), standard (food and an elixir) or full (flask, food and two elixirs). Your choice goes to every raider running Prepwise.
- **What they carry:** raiders with the addon report how many flasks, elixirs and raid food they have in their bags, so you know who has none left.
- **Post counts:** one line to raid chat, for example "Consumables (standard): 31/38 ready, 5 without elixir". Counts only, never names.
- **Whisper missing:** one click tells each raider who misses something what the raid asks for. Only when you click it.

## For every raider
- **At the ready check:** if you are missing something, Prepwise tells you what, and how many you carry.
- **After you die:** when you are back on your feet, it lists the elixirs and food that fell off, with how many you still have in your bags.
- `/prep me` checks yourself at any time; the You tab shows your bag stock.

## Commands
`/prep` window · `/prep check` · `/prep report` · `/prep me` · `/prep profile light|standard|full` · `/prep post` · `/prep whisper` · `/prep soon <minutes>` · `/prep add <flask|elixir|food|other> <buff> [= item]` · `/prep forget <buff>` · `/prep readycheck` · `/prep death` · `/prep auto`

## Notes
- Prepwise knows the classic flasks, elixirs, Juju and Zanza buffs, plus any buff whose name says Flask, Elixir or Well Fed. If Forever adds one with another name, teach it with `/prep add`.
- Class buffs and world buffs are not counted.
- Only `/prep post` writes to group chat (instance chat in dungeon-finder and battleground groups) and only `/prep whisper` sends whispers; neither sends while the game locks chat during a fight. Profile and stock travel as hidden addon messages on the group channel: the profile is accepted only from the leader or an assistant, bag counts only from players in your group.
- `/prepwise` always works; the short `/prep` is used only when no other addon has it.
- Tested with 222 automated checks. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Doorcheck (amulet, repairs, bag space) · Boonwise (class buffs) · Reservewise (soft reserves) · Rezwise and many more at forever-workshop.pages.dev
