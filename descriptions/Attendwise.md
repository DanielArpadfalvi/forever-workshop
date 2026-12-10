# Attendwise: raid attendance for Forever guilds

**Who came to every raid night this month, who arrived late, who left after the first boss, and who sat on the bench?**

Guild raids on Forever start on December 9 with Onyxia's Lair, Hyjal Summit and the Barrow Deeps. Loot priority, DKP and raid spots usually depend on attendance, and keeping it by hand from screenshots is a chore. Attendwise records it while you raid.

## What it does
- **Records by itself:** when you enter a raid instance in a raid group, Attendwise starts recording. It takes the roster every 5 minutes, at every boss kill, and when someone new joins. Leaving the instance for 20 minutes ends the night, and the walk home does not count.
- **Attended, partial or absent:** a raider who was online for at least half the night (you can change this) attended. Late arrivals and early leavers are flagged.
- **Boss kills:** each night lists its bosses and who was online for each kill.
- **The bench:** add raiders with `/attend bench <name>`. If you turn on `/attend whisper on`, raiders can also whisper you `bench` (or `standby`) and get an answer; this is off by default. The bench counts as attended unless you turn that off.
- **Attendance over the weeks:** per player: nights attended out of all nights, %, bench, late and left-early counts, bosses seen. Filter by raid: `/attend stats onyxia`.
- **CSV export:** one row per player and night, ready for a spreadsheet or your DKP tool.
- **Manual nights:** `/attend start Hyjal practice` records anywhere, for example a pre-raid gathering, until you end it.

## Commands
`/attend` window · `/attend start [name]` · `/attend end` · `/attend bench <name>` · `/attend unbench <name>` · `/attend raids` · `/attend show <#>` · `/attend stats [raid]` · `/attend export [raid]` · `/attend delete <#>` · `/attend credit <%>` · `/attend late <min>` · `/attend weeks <n>` · `/attend auto` · `/attend whisper` · `/attend benchcounts`

`/attendwise` always works and takes the same options; the short `/attend` is used only when no other addon already has it.

## Notes
- Only the recorder needs the addon. Everything stays in your saved variables.
- Attendwise writes to chat only to answer `bench` whispers while it records, and only after you turn that on with `/attend whisper on`.
- A night that lasted a single snapshot (zoning in and out by mistake) is not kept.
- A reload or disconnect in the middle of a raid continues the same night.
- Tested with 184 automated checks. Free and open source (MIT).

## More from Forever Workshop
Free addons for Forever: Reservewise (soft reserves) · Prepwise (consumable check) · Doorcheck · Muster (raid builder) · Rollbook and many more at forever-workshop.pages.dev
