# Questscribe: write down a quest chain while you play it

**Forever reworked many zones, and old quest guides are often wrong about who gives what and where.** Questscribe records every quest you accept and turn in: the NPC, the zone, the coordinates and your level. Name a chain, play it, and copy a clean step list out of the game for your notes, your guild or a guide site.

## What it does
- **Records as you play:** every accepted and turned-in quest with the quest ID, title, NPC, zone and subzone, map coordinates and your level.
- **Named chains:** `/scribe start Onyxia attunement`, play the chain (across sessions, it keeps recording after a reload), `/scribe stop`.
- **Clean export:** one step per quest, start and turn-in merged, as a Markdown list in a copy box (Ctrl+A, Ctrl+C):
  `1. **The True Masters** (quest 4183) – Turn in: Highlord Bolvar Fordragon, Stormwind Keep, Stormwind City (78.0, 18.0), level 58`
- **Experience per minute:** every quest is timed from accepting to turning in (within one session); `/scribe fast` ranks quests near your level by experience per minute (`/scribe fast all` for every level).
- **Recent quests:** the last 400 quests are kept even without a chain, so you can export what you already did.

## Commands
`/scribe` window · `/scribe start <name>` · `/scribe stop` · `/scribe export [name]` · `/scribe chains` · `/scribe fast [all]` · `/scribe delete <name>` · `/scribe clear` · `/scribe help` (also `/questscribe`)

## Notes
- Nothing is sent anywhere: the export is text you copy yourself.
- The Forever Almanac uses chains like these to confirm attunement steps. If you record one, you are welcome to send it in.
- No personal data is collected. Free and open source (MIT).

## More from Forever Workshop
Small, free addons for Forever: Muster · Watchers Ledger · Slotwatch · Pacekeeper · Doorcheck · Trainwise · Second Wind · Ding Diary · EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox · Podium · Recipe Pocket · Mailroom · Haul · Talk Keys
