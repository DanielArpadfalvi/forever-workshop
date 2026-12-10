# Cuewise: big, loud cues for quest targets and gathering

**For players who see the screen poorly: the things you need are marked in large text, announced with a sound, and can be read aloud.**

A Forever forum thread asked for a toggleable way to highlight quest items and gathering nodes, because small sparkles and tooltips are hard to see with low vision. Cuewise does what an addon can: it makes every quest target and gathering node you touch impossible to miss.

## What it does
- **Quest mobs marked:** a large "! 4/10" above the nameplate of every mob your quests still need to kill. The marker disappears when the mob dies or the objective is done. Turn enemy nameplates on in the game's options.
- **Cursor cues:** when your cursor touches a quest item or object you still need, or a herb, ore or fishing pool your professions can gather, Cuewise shows the name in big text in the middle of the screen and plays a sound. Hovering items in your bags does not cue.
- **Read aloud (optional):** with `/cue speech` the client's own text-to-speech says what you touched ("Herb: Peacebloom") and your quest progress.
- **Quest progress:** "Wool Cloth, 3 of 4" in big text, with a sound and speech, and a clear cue when a quest is ready to turn in.
- **Watch anything:** `/cue watch Black Lotus` or a rare's name: it is marked and cued like a quest target.
- **Made to be seen:** text size 20 to 80, nameplate marker size 20 to 80, yellow, cyan or white on a thick black outline. The settings window has large buttons.

## Commands
`/cue` settings window · `/cue list` · `/cue watch <name>` · `/cue unwatch <name>` · `/cue speech` · `/cue sound` · `/cue plates` · `/cue mouseover` · `/cue progress` · `/cue gather` · `/cue size <20-80>` · `/cue marker <20-80>` · `/cue color yellow|cyan|white` · `/cue test`

`/cuewise` always works and takes the same options; the short `/cue` is used only when no other addon already has it.

## Notes
- Addons cannot draw on objects in the world, so herbs, ores and quest objects are cued when your cursor touches them; mobs get a nameplate marker.
- Speech uses the game's text-to-speech voice. If your client has none, Cuewise uses text and sound only.
- Everything happens on your own screen; Cuewise sends nothing to anyone.
- Tested with 174 automated checks. Free and open source (MIT). Feedback from players who use it daily is very welcome.

## More from Forever Workshop
Free addons for Forever: Questscribe · Logkeeper · Catchbook (fishing) · Spotwise (mark spots) and many more at forever-workshop.pages.dev
