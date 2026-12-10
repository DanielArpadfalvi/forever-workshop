# Pactbook: how far are you from the Dreadsteed?

**Twelve quests, five zones, two dungeons, a pile of materials and 400 gold: the warlock epic mount chain is long, and the game never shows you the whole of it.** Pactbook follows the Dreadsteed of Xoroth chain step by step, keeps the shopping list for you and checks the Dire Maul ritual before you pull.

## What it does
- **The chain:** all 12 steps, from Mor'zul Bloodbringer to the ritual in Dire Maul West. Your quest log and completed quests show which steps are done, which are in your log and which you can pick up now, with what to do and where.
- **Materials:** Raging Beast's Blood, Elixirs of Shadow Power, Large Brilliant Shards, Dark Iron Ore, Black Dragonscales and Arcanite Bars, counted in your bags and bank, plus what your alts hold. When a step is in your quest log, Pactbook uses the counts the game shows, so changes on Forever are picked up by themselves. Item tooltips show how many the chain still needs.
- **Gold:** what is still to buy (Shadowy Potions, Xorothian Stardust, J'eevee's Jar, Black Lodestone, Xorothian Glyphs) next to the gold you have.
- **The ritual kit is not used up:** warlocks in your group who run Pactbook tell each other, by a silent addon message, who already has the Jar, Lodestone and Glyphs. If someone does, you can join their ritual and skip 250 gold.
- **Ritual check:** level, Imp Delivery done, kit, 15 Soul Shards, a Crescent Key or a rogue for the door, and a full group. One button posts a short plan to party or raid (counts only, no names).
- **Class spells from quests:** Voidwalker, Succubus, Felhunter, Felsteed, Inferno, Ritual of Doom and Dreadsteed are listed as known or waiting. When you level into one you do not have yet, you get one line, out of combat, once.
- Talking to Gorzeeki Wildeyes, Mor'zul, Lord Banehollow or Ur'dan opens the window (out of combat). Close it and it stays closed at that NPC.

## Commands
`/pact` window · `/pact status` · `/pact list` materials and gold · `/pact ritual` · `/pact post` · `/pact alts` · `/pact done <step>` / `/pact undo <step>` · `/pact tooltip|remind|auto|sync on|off` · `/pact off|on` · `/pact reset yes` · `/pact help` (`/pactbook` always works; the short `/pact` only when no other addon uses it)

## Good to know
- Warlocks only; on other characters it stays silent and `/pact alts` lists your warlocks.
- Quiet at login. Nothing happens in combat. It never buys, clicks or casts anything, and it posts to the group only when you press the button.
- The step data is from the classic chain; Forever may have changed details. Counts in your quest log always win, and `/pact done` fixes a step by hand.
- Free and open source (MIT). No data leaves your group, and nothing is collected.
