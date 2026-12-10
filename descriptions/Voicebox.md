# Voicebox: WoW voice lines for chat

**Someone types "hi" and you hear a dwarf woman's hello.** Voicebox plays the game's own voice emotes for ordinary chat, in the speaker's race and gender: "lol" gets a tauren's laugh, "oom" a gnome's "I'm out of mana!", "ty" a night elf's thank-you.

## What it does
- **Real WoW voices:** the game's own voice emotes for all twelve races, male and female. No computer voices.
- **About 35 lines:** hello, bye, thanks, you're welcome, laugh, cheer, congrats, yes, no, sorry, oops, wow, heal me, out of mana, help, incoming, charge, run, attack, wait, follow, kiss, cry, sigh, for the Horde / Alliance and more.
- **Understands chat:** hi, ty, lol, hahaha, gg, grats, oom, brb, <3, o/... The first one in a message wins; messages with none stay silent.
- **Your own words too:** hear your character answer when you type (`/vb me` to turn it off).
- **Never a flood:** one line per player every 1.5 seconds, only the latest three kept. Your own lines always play.

## Commands
`/vb test [race] [male|female] [line]` · `/vb try <text>` · `/vb words` · `/vb channel <say|yell|party|raid|guild|whisper|emote|instance>` · `/vb me` · `/vb mute <name>` · `/vb unmute <name>` · `/vb combat` · `/vb sound dialog|master|sfx` · `/vb stop` · `/vb toggle`

`/voicebox` always works. The short `/vb` is used only if no other addon has it.

## Notes
- Plays on the Dialog volume slider; `/vb sound master` if you have dialog turned down.
- Off during combat by default, and it skips anything Forever hides from addons.
- If a line will not play on your client, Voicebox falls back to the human voice; if nothing plays at all, it tells you once.
- Free and open source (MIT).

## More from Forever Workshop
Small, free addons for the fun side of Forever: EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox
