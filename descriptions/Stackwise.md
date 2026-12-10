# Stackwise: will this elixir actually do anything right now?

**Every consumable tooltip says whether it adds, is wasted because only the highest buff per stat counts, or replaces the flask or Well Fed you already have. `/stk` lists your buffs (which one counts, which one is wasted) and every consumable in your bags with a Use button. After each use, Stackwise checks your character sheet and learns how this client really stacks.**

WoW: Forever changed the stacking rules. You get one flask. Elixirs, jujus and scrolls count only the highest buff for each stat, and that includes Fortitude, Arcane Intellect and Divine Spirit. You get one Well Fed, one alcohol buff and one Blasted Lands buff. The new Forever elixirs also bring a second 2% crit that does not count twice. The guides disagree on which rules are confirmed, and the game does not warn you. With raids open since December 9 and consumables at raid prices, drinking the wrong elixir costs gold for nothing.

## What it does
- **A verdict on the tooltip.** It names the buff that beats each stat it loses:
  - "Stackwise: adds +40 Attack Power" (green)
  - "wasted: Elixir of the Mongoose (+25 Agility) already counts" (red)
  - "partly wasted: counts +20 Intellect, the 2% crit is beaten by..." (orange)
  - "replaces Well Fed (+12 Stamina, +12 Spirit, 12m left)" or "refreshes Flask of the Titans (1h 50m left)"
  
  Potions, healthstones and runes show their shared cooldown instead.
- **Read from your client.** Amounts come from the item's and the buff's own tooltip text, so Forever's reworked values are used as they are now. An item that hasn't loaded yet gets "reading...", never "wasted".
- **Your buffs and bags in one window (`/stk`).** "On you now" lists each consumable buff with its time left. It marks the ones that don't count ("WASTED: Agility beaten by...") and those that count only partly. "In your bags" puts useful items first and wasted ones last. Click a row for the full verdict. **Use selected** drinks or eats it on your click, out of combat. Right before the click goes through, it checks that the bag slot still holds that exact item.
- **A receipt for every use.** For example: "wasted: Elixir of the Mongoose already counts; your sheet: +0 Agility; only the highest counted", or "replaced Well Fed (12m left)". A wasted or replaced use also gets one chat line, which you can turn off.
- **It learns the real rule.** After a use out of combat, Stackwise compares your character sheet before and after. If the client stacked two buffs the table says it shouldn't, Stackwise notes it and adjusts its verdicts. If something else changed at the same moment (another buff landed, gear changed), it skips the check and does not guess.
- **Share.** One click posts your consumable buffs to party, raid or instance chat, so the raid lead knows you flasked.

## Commands
`/stk` window · `/stk check` (buffs in chat) · `/stk bags` · `/stk log` · `/stk rules` · `/stk tooltip on|off` · `/stk notice on|off` · `/stk sound on|off` · `/stk forget` · `/stk test` · `/stk status` · `/stk off` / `/stk on` · `/stk help` (also `/stackwise`; `/stk` only when no other addon uses it)

## Good to know
- It never uses anything by itself. Items are used only when you click Use selected, which is a normal secure item button, out of combat.
- Quiet: nothing in chat at login and no sound unless you turn it on. Nothing shows in a fight: no tooltip lines, and the window closes. The window has a close X and closes with Esc. `/stk off` pauses Stackwise on this character.
- It reads only your own buffs, bags, item tooltips and character sheet, out of combat. It uses no combat log or combat data. Chat is sent only when you press Share.
- Class buff and food names are matched in English. On other client languages the verdicts still work for items Stackwise has seen you use.
- Tested with 210+ automated checks. Free and open source (MIT).
