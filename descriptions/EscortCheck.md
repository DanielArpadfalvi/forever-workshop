# EscortCheck: a ready check for escort quests

**Never lose an escort to a trigger-happy party member again.**

You reach Willix in Razorfen Kraul, and someone starts the escort before half the group has the quest. Again. EscortCheck fixes that.

## What it does
- **Before you accept:** opening an escort quest in a party shows who already **has** the quest, who **needs** it and who is **too far away**.
- **Ask party:** one click posts a short note in party chat naming who still needs the quest. Party members who also run EscortCheck get a **Ready / Wait for me** prompt, and their answers show up live.
- **Loud alert:** when someone else starts an escort, you get a big on-screen warning and a sound, so you don't miss the accept popup.
- **Learns:** mark quests as escort (`/ec mark`) or never flag them again (`Not an escort` button).

## Commands
`/ec show`: party status for the last quest you opened · `/ec mark` / `/ec unmark` · `/ec toggle` · `/ec sound` · `/ec test`

`/escortcheck` always works. The short `/ec` is used only if no other addon has it.

## Notes
- Uses the standard quest and group API. Nothing opens by itself in combat: a party member's Ready prompt waits until the fight ends (the start alert still shows).
- Party members without the addon still see the party chat note.
- Free and open source (MIT). No account, no data collection.

## More from Forever Workshop
Small, free addons for the fun side of Forever: EscortCheck · Good Company · Hearthglow · Postcards · Wanderlust · Epitaph · Clown Suit · RollCall · Accents · Real-Life Buffs · Voicebox
