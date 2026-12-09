# Deedbook: which of your addons is whispering and inviting people?

**Keeps a record of what your addons do in your name: every whisper, invite, trade, chat-channel post, mail and deleted item. Each entry says which addon did it, to whom, and whether you clicked first or the addon acted on its own. When an addon follows the pattern of chat-scanning bots, Deedbook puts a quiet note in chat.**

WoW: Forever players are getting silenced and suspended for automated whispers and invites. Players ask on the forums "I'm auto-inviting people, which addon is it?" and nobody can answer. Fishing, summoning and profession-request addons all make people ask "can this get me banned?". The game's own "an AddOn was blocked" message often names the wrong addon. Deedbook sends nothing and blocks nothing. It watches the outgoing actions and writes down who called them.

> **Beta:** this first version has passed automated tests and an independent code review, but has not yet been tried in the live game. If something looks wrong, please tell us on GitHub.

## What it does
- **Records each action your addons take in your name:** whispers (including Battle.net), /say, /yell, emotes, channel posts (by channel name, for example Trade), group invites and invite requests, kicks, leader and loot changes, group accepts, trades, gold put in a trade, mail, mail deletions and returns, destroyed items, guild invites, friend, ignore and /who, duels, summons, resurrections, auction bids, instance resets and logouts.
- **Names the addon from the call stack.** Code from a shared library (Ace, ChatThrottleLib and others) is skipped, so the record names the addon that used it. Messages that ChatThrottleLib queues are recorded under the addon that queued them. When only a library is on the stack, the record names the addon that holds the library and marks it as unsure.
- **Says how each action started:** after your mouse click, typed in the chat box, a few seconds after you clicked the same addon (queued), or **on its own**. Actions made through the game's own windows count as yours and are not recorded, unless you turn on `/deeds mine on`.
- **Says who the other player is to you:** one of your own characters, someone in your group, a friend, a Battle.net friend, a guild member or a stranger. While the guild list is still loading, the relation shows as "unknown", never as "stranger".
- **Flags the risky pattern.** An addon gets flagged when, on its own, it whispers, invites or opens a trade with a stranger a few seconds after that stranger spoke in public chat. It also gets flagged for posting in /say, /yell or a channel on its own, pressing Trade, putting gold in a trade or destroying an item. You get one quiet note per addon and action, never in combat.
- **Checks the game's answer.** "You have invited X" or your own echoed whisper confirms an action. "No player named X" marks it as failed. A failed action is never shown as done.
- **Counts addon messages** (the hidden addon-to-addon chat) per addon: prefixes, channels, how many different strangers were whispered, and the busiest minute.
- **Collects the game's blames.** It lists each "blocked" or "forbidden" message with the addon and function the game named.
- **A window** with three tabs: Addons (most flags first), Log (with "on their own" and "flagged" filters) and Blocked. Click an addon to see its records. From there you can **Trust** it (no more notes, still recorded) or **Turn it off** on this character with two clicks; it is off after a reload.
- **Copy report:** plain text for a support ticket or a bug report to an addon's author. Player names are left out unless you ask for them.

## Commands
`/deeds` window · `/deeds log [n]` · `/deeds addon <name>` · `/deeds report [names]` · `/deeds trust <addon>` · `/deeds untrust <addon>` · `/deeds trusted` · `/deeds disable <addon>` (twice) · `/deeds enable <addon>` · `/deeds reload` · `/deeds alert on|off` · `/deeds sound on|off` · `/deeds amsg on|off` · `/deeds names on|off` · `/deeds text on|off` · `/deeds mine on|off` · `/deeds test` · `/deeds status` · `/deeds off` / `/deeds on` · `/deeds clear` · `/deeds help` (also `/deedbook`)

## Good to know
- Deedbook only watches. It hooks functions after they have run, so it cannot stop or change a call, and it sends nothing to anyone.
- "On its own" is a best guess. A key binding or a click Deedbook did not see (for example on a secure button) can look automatic. Read flagged records as "worth a look", not as proof.
- Deedbook does not know what Blizzard's automation detection looks at. It shows what your addons did, not whether you will be actioned.
- It records only on your computer. The log keeps the last 400 records per character. `/deeds names off` and `/deeds text off` keep less.
- No window opens by itself. Login is quiet. `/deeds off` pauses everything on this character.
