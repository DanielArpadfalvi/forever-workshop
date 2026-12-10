# Benchwise: who sits tonight?

**Eleven people showed up for a ten-player Barrow Deeps. Who sits?** Benchwise decides it fairly and explains why. Whoever sat last time plays first, sitting is shared evenly over the weeks, and tank and healer spots are filled first. Before you invite anyone, it also finds out who is already saved to another lockout.

Forever's raids have fixed sizes: The Barrow Deeps takes 10, Hyjal Summit 20 and Onyxia's Lair 40, with no flex raiding. Guilds therefore end up with more raiders than spots, and the forum is full of it: "Say 11 people show up for Barrow Deeps. Who sits?", and players quitting after being cut from a raid team. Attendance and roster addons record who sat, but none of them decide it or say why. Benchwise does.

## What it does
- **Tonight's pool:** your party or raid joins automatically. One click adds the online level-60 guild members, and you can type in anyone else. Remove a player with a right-click.
- **A fair rotation:** players who sat last time play first. After that, whoever sat the larger share of their nights plays, then whoever came more often. A tie-break that changes every day settles the rest, so the same name is not always last. With steady attendance, nobody sits more than one night more than anyone else over the weeks.
- **Roles first:** the planned tanks and healers (Barrow Deeps 2/3, Hyjal 3/5, Onyxia 4/10, or your own) are filled before anyone else. Extra tanks and healers sit while there are enough damage dealers, and fill the open spots when there are not. It also tells you what you are short of.
- **Reasons for every call:** "sat last time", "needed as healer", "played 3 of 4, others are owed", "offered to sit", "tank spots full (2/2)", "saved to another Onyxia ID".
- **Your calls win:** mark a player as core (always plays), let someone offer to sit, mark someone as not here tonight, or decide who plays or sits yourself.
- **Save check:** one click asks every Benchwise user in the group and guild whether they are saved to the raid. Players saved to a different ID than yours are left out of the plan before you invite them.
- **No-shows:** `/bench swap <name>` marks the player away and gives the spot to the next one up, with the right role.
- **Two groups?** When enough people are there, it splits them into two full raids with tanks and healers dealt evenly.
- **On a click only:** whisper the sitters a friendly note ("you are first in next time"; anyone who gets a spot later hears the good news), announce the bench in raid or guild chat, and invite everyone who plays.
- **The ledger:** a night counts only after you confirm it (two clicks), and you can undo the last one. The ledger lists who played and who sat, and who is owed a spot. There is one ledger per guild, shared by your characters, and you can keep separate ledgers for separate teams.

## Commands
`/bench` window · `/bench new barrow|hyjal|onyxia|custom` · `/bench guild` · `/bench add <name> [tank|heal|dps]` · `/bench role <name> <role>` · `/bench core|offer|away <name>` · `/bench play|sit|auto <name>` · `/bench swap <name>` · `/bench plan` · `/bench split` · `/bench lockouts` · `/bench whisper` · `/bench announce [guild]` · `/bench invite` · `/bench confirm` · `/bench undo` · `/bench stats` · `/bench ledger [name]` · `/bench comp <tank> <heal> [size]` · `/bench remind on|off` · `/bench off|on` · `/bench help` (also `/benchwise`; `/bench` only when no other addon uses it)

In the window: click a name to set the role, Shift-click for core, Ctrl-click to choose plays, sits or automatic, Alt-click for offers to sit, right-click for not here tonight, Shift-right-click to remove.

## Good to know
- Only the raid leader needs Benchwise. The save check can only hear from players who have it; everyone else simply is not checked.
- Nothing is recorded until you confirm the night, and nothing is ever guessed from who happened to be in the group.
- It never posts to public channels. Whispers, announcements and invites go out only when you click, never in combat. During a boss encounter, when the game locks chat, it tells you instead of sending.
- Quiet login. The only automatic line is one reminder when you walk into the raid with a plan you have not confirmed (`/bench remind off`). `/bench off` pauses it on a character.
- Tested with over 200 automated checks. Not yet tried in the game. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Muster (raid builder) · Attendwise (attendance) · Assignwise · Reservewise · Prepwise · Doorcheck · and many more at forever-workshop.pages.dev
