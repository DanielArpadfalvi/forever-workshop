# Aimward: why did my buff land on that NPC?

**Your buff went to the guard next to you, not to you. Aimward checks the targeting and casting settings that decide where your spells go, names the addon or option that changed them and when, writes down each buff or heal that went to an NPC, and puts your own values back when you click.**

Since launch the WoW: Forever forums have had the same complaint again and again: "Heals/Buffs Targeting Closest Friendly NPCs w/ no target", "Auto Self Cast on NPCs", "Interact key turns itself back on". One priest wrote that they "just buffed a npc for 80% of their mana". The cause hides in console settings (soft targeting, the Interact Key, mouseover casting, auto self cast). Players found that some addons turn these on and do not turn them back off when you remove the addon. The fix that gets passed around, `/console cvar_default`, also resets your graphics. Aimward shows which setting it is, who changed it, and changes back only that one.

## What it does
- **Check:** one plain answer to "can my buffs go to an NPC when I have no target?", with each known cause: friendly soft targeting, the Interact Key (marked as *reported by players*, because Blizzard has not confirmed it), and mouseover casting. It also notes enemy soft targeting (action targeting), auto self cast being off, a soft target that becomes your real target, and click-to-move. If a setting cannot be read on this client, it says "cannot tell", never "fine".
- **A fix button for each cause.** It changes that one setting, only when you click, and never in combat. Where the game's own default does not cause the problem, it uses that default. If the game refuses the new value, Aimward says "not changed", never "done".
- **Who changed it:** about 30 targeting, nameplate and loot settings are watched. Each change is written down with its old and new value, the time, and the source. The source can be the addon on the call stack, the game's options, a macro or `/run` script, something you typed with `/console`, or `/console cvar_default`. An addon that flips a setting back and forth gets one record with a count, not hundreds.
- **Since you last played:** shortly after login, what changed since this character last logged out. A change an addon made while loading is named. A change made before Aimward could watch (by the game itself, a patch, or an addon that loads earlier) is labelled as such. If another of your characters had that value last, Aimward says so.
- **Misfires:** out of combat, each buff or heal that went to an NPC is written down when you had no friendly target and the NPC was your friendly soft target, your interact target, or under your mouse with mouseover casting on. The record has the spell, the NPC, the zone and the settings at that moment. You get one short line in chat; it is not repeated for 10 minutes, and `/aim notes off` turns it off.
- **Your values:** "Save as mine" remembers your current settings. "Put mine back" restores the ones that changed. `/aim keep on` (off by default) puts them back once after each login, quietly, and waits until the fight ends if you log in during one.
- **Settings view:** every watched setting with its meaning ("3 (always)", "1 (gamepad only)"), the game default, your saved value, and who changed it last. **Copy report:** plain text for a bug report or a forum post.

## Commands
`/aim` window · `/aim check` · `/aim list` · `/aim changes` · `/aim misfires` · `/aim fix friend|interact|mouse|enemy|selfcast|clickmove` · `/aim mine` · `/aim putback` · `/aim keep on|off` · `/aim notes on|off` · `/aim copy` · `/aim clear` (asks to confirm) · `/aim status` · `/aim test` · `/aim off` / `/aim on` · `/aim help`

`/aimward` always works. Aimward only takes `/aim` if no other addon is using it.

## Good to know
- Aimward changes a setting only when you click a button or type a command, or, if you turn on `/aim keep`, once after login. It never changes a setting in combat. It sends nothing to chat channels or other players, and it uses no protected function.
- It watches changes with secure post-hooks on `SetCVar`, `C_CVar.SetCVar` and `ConsoleExec`, which run after the call and cannot alter it. For a setting it does not watch, the hook only checks the name. When a setting is changed many times in a row, the call stack is read only a limited number of times.
- The source comes from the call stack, so it is a strong hint, not proof. A change made before Aimward loaded cannot be named. A shared library is marked "not sure".
- The Interact Key cause comes from player reports on the forums. Aimward says so and does not claim more.
- Misfires are recorded only out of combat, and only when the NPC can be matched to your soft target, interact target or mouseover unit. Your own casts are the only ones recorded, and players are never recorded.
- Quiet login: nothing in chat at login or after a reload. The window opens only when you ask. It has a close button, closes with Esc, does not open in combat, and closes when a fight starts. `/aim off` pauses misfire records, notes and the login put-back on this character. Setting changes are still written down while paused.
- Free and open source (MIT). Tested with 200+ automated checks.
