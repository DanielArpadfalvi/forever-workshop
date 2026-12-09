# Heraldwise: when is the next world buff, and are you in a capital?

**Since the December 9 hotfix, Warchief's Blessing, Might of Stormwind and Rallying Cry of the Dragonslayer reach only players who are standing in one of the six capital cities when the heralds call them. Heraldwise shows the turn-ins your guild and group announced, with a countdown, and reminds you to be in a capital in time. It shows your world buffs and what will take them away, and when a head lands in your bags it tells you where it goes. It only reads; nothing goes to chat unless you click.**

Onyxia's Lair opened on the same night as the hotfix, so the first Heads of Onyxia are going in now. In Forever a world buff is lost when you die and does nothing inside a raid, so timing matters: whoever is in Durotar or Elwynn when the call goes out gets nothing.

## What it does
- **Announced turn-ins:** you hold a head, so you click "In 10 min". Every Heraldwise user in your guild and group then sees a small countdown bar: "Rallying Cry - Orgrimmar 9:42". They get a reminder 5 minutes and 1 minute before. The reminder says whether you are already in a capital or need to get to one. "Tell guild" or "Tell group" posts one line in chat for everyone else, and only when you click it.
- **Heads in your bags:** when a Head of Onyxia or Head of Rend Blackhand lands in your bags, one line tells you who takes it, in which city, and which buff follows. The window then offers the announce buttons.
- **Your world buffs:** time left on each one: Rallying Cry, Warchief's Blessing, Might of Stormwind, the Dire Maul tributes, Songflower and Sayge's fortunes. You are reminded that dying or entering a raid ends them. If one is taken that way, you get one line about it, and the window keeps a note.
- **Drops seen:** when a city buff lands on you, Heraldwise logs it with the city and the time. This is the real buff on you, not a guess from chat text. With fewer than 3 drops of a buff in 24 hours it says "not enough data". With 3 or more it shows only the shortest and longest gaps actually seen. It never predicts the next drop.
- **Leaving at the wrong moment:** if a turn-in is due within 5 minutes, casting your Hearthstone or opening a flight map in a capital gets one short note.
- **Heralds:** when a herald yells in the capital you are in, you get a short note to stay in the city (English clients; for now only the Alliance heralds and turn-in NPCs named in the hotfix notes and guides).

## Commands
- `/herald`: open or close the window (`/heraldwise` always works, and `/herald` is claimed only if no other addon uses it)
- `/herald status`: the next turn-in, your world buffs and the last drops, in chat
- `/herald announce <minutes> [rally|warchief|stormwind]`: announce your turn-in to your guild and group; without a buff name it uses the head in your bags
- `/herald cancel`: withdraw your announcement
- `/herald share on|off`: share the drops you see with Heraldwise users in your guild and group (off by default, per character)
- `/herald alerts on|off`, `/herald sound on|off`, `/herald bar on|off`, `/herald yell on|off`, `/herald leave on|off`, `/herald notes on|off`
- `/herald forget confirm`: clear the drop log
- `/herald off|on`: pause or resume on this character
- `/herald help`

## Good to know
- Heraldwise never turns in anything, clicks nothing for you, and does not read the combat log. It does nothing automatic in combat: a reminder that falls in a fight waits until the fight ends.
- Your login stays quiet: nothing shows in the first seconds after login or `/reload`, and every window closes with Esc or its X.
- Announcements come only from guild and group members, and are checked against the roster. Each sender is limited to one message every few seconds. Times that make no sense are ignored. When a player leaves your guild or group, their announcement goes away.
- An announced time is what a player said they would do, not a promise. The turn-in can be late, and layers on the megaserver may matter too.
- The buff and item IDs come from Forever world buff guides from December 2026 (the hotfix notes name the buffs, not their IDs). Buff names are also matched in your client's language. Head items with another ID are found by name on English clients.
- Saved data is checked and trimmed on every login.
