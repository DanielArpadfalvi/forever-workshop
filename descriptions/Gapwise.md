# Gapwise: does this group cost us XP?

**See, before the first pull, what your group's levels do to everyone's kill XP: Forever's 12-level dungeon rule, the level-weighted XP share, per member, per dungeon and on every enemy's tooltip.**

Since the November hotfixes, a dungeon kill gives nobody experience when a group member is more than 12 levels above the enemy. On top of that, kill XP is shared by level, so one high-level friend takes most of it. Nothing in the game shows this until the run is over and the bar barely moved. Players on the forums call it "punishing friends" and "a single player game"; Gapwise at least makes the cost visible, so you can pick the right dungeon, the right helper, or decide that quests are the better plan tonight.

## What it does
- **Group window (`/gap`):** every member with their level and their share of kill XP compared to playing solo, with the reason when it is cut ("no XP: 12-level rule", "half: grey to the highest member"). Works with any group; the others do not need the addon.
- **Dungeon verdict:** for the dungeon you are in or plan (`<` `>` to browse), the enemy levels and a plain answer: every kill gives XP, enemies of level N and below give nobody XP (and what share of the dungeon that is), or no kill gives XP at all. Plus the highest level that still keeps full XP.
- **Learns Forever's dungeons:** starts from the classic enemy levels and replaces them with the levels it sees inside each dungeon once it has seen enough different enemies (reworked and new dungeons included). The classic top level stays until it sees a stronger enemy, so a few early rooms never make the whole dungeon look grey.
- **One quiet warning:** when someone joins or you enter a dungeon and the level spread costs kill XP, one line in your own chat, out of combat, once per situation. Login stays quiet.
- **Tooltip line on enemies:** "about 28% of your solo XP in this group" or "no XP in this group (level 38, 12-level rule)". Out of combat, by default only while grouped.
- **Measured, not just predicted:** `/gap stats` compares what your kills really gave, solo and grouped, outdoors and in dungeons, with the classic solo value and the group model.
- **Plan and recruit:** `/gap 38` shows what a level 38 helper does to every dungeon. The LFG line button writes "LFM Wailing Caverns, up to level 29 so every kill still gives XP" into your chat box; you press Enter. Tell group posts the verdict to party, without names.

## Commands
`/gap` window · `/gap check` · `/gap plan <dungeon>` / `/gap plan` · `/gap dungeons` · `/gap <level>` · `/gap lfg` · `/gap tell` · `/gap stats` / `/gap stats reset` · `/gap forget` · `/gap notify on|off` · `/gap tooltip group|always|off` · `/gap off` / `/gap on` · `/gap reset` · `/gap help` (also `/gapwise`; `/gap` only when no other addon uses it)

## Good to know
- The model uses the classic group XP formulas plus Blizzard's 12-level rule for dungeons (hotfix of November 14). Forever's exact multipliers are not published, so shares are shown as percentages of your solo XP, and `/gap stats` checks them against your real kills.
- Quest turn-in XP is not affected by grouping; Gapwise only talks about kill XP.
- No combat log, no damage data: it reads levels, the dungeon you are in and your own "you gain N experience" lines, so it fits Forever's addon limits. Values the game hides are skipped.
- Nothing opens by itself and nothing is sent without your click. The window closes with its X or Esc; `/gap off` pauses it on this character.
- Tested with 190+ automated checks. Free and open source (MIT).
