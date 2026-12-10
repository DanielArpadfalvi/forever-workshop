# Phasebook: when does that ability come again?

**The new raid bosses came with no boss-mod data, and the combat log is closed, so raids are rebuilding each fight by hand in a shared note after every wipe: "ability, roughly when, what it does". Phasebook turns that note into working timers. You mark a mechanic with a key when it happens, and after three pulls Phasebook shows when it comes and how often it repeats, then runs timer bars from the next pull.**

## What it does

Boss mods load on Forever but have no timers for the new bosses, and the game no longer tells addons what a boss is casting. Phasebook does not guess and ships no boss timings. Everything it shows is measured by you, with the number of pulls behind it.

- **Marking.** During a boss encounter, press a mark key (8 bindable slots under Options > Keybindings > AddOns > Phasebook) or click a button on the small mark bar when a mechanic happens. Phasebook writes down the seconds since the pull, the slot's label and the pull number. Name the slots per boss ("Roots", "Fire breath") out of combat; the defaults are Mark 1 to Mark 8, and the bar shows 4 buttons unless you ask for more.
- **Learning.** For each label, Phasebook groups your marks across pulls and works out when it first comes and how often it repeats: the median, the fastest and slowest pull, and how many pulls that is. With fewer than 3 pulls it says "not enough data yet" instead of a number. A pull shorter than 10 seconds is a false start and is not kept. Kills and wipes come from the game's own end-of-encounter event. If you die and release mid-pull, the timer bars pause while you are outside and pick up on the same pull when you run back in during the fight. If the end never arrives (you hearth or leave mid-pull), the pull is closed and kept up to your last mark, with its end unknown.
- **Timers.** From the next pull, plain timer bars count down from the moment the boss is pulled: the first time, then the repeats. Each bar shows the spread, for example "Roots ~45s ±6"; for later repeats the ± grows with each repeat since the last sync, because small errors add up. When you mark a mechanic during the pull, its next bar re-syncs from your mark. There is no sound unless you turn on one soft sound 5 seconds before (off by default).
- **History and notes.** `/phasebook` opens a window with every boss you have pulled, each pull (kill or wipe, length, date), the learned table per label, the mark slot names, and a free-text note per boss for what timers cannot say. You can delete a pull or a label's marks, or reset a whole boss (each with a second click to confirm).
- **Sharing.** Out of combat, the group leader or an assistant can share a boss's timeline with the group as hidden addon messages. Every player sees who sent it and clicks **Accept** or **Decline**; nothing changes before Accept. Your own measurements take over for a label once you have 3 pulls of it. You can also export a timeline as a plain text string and paste it into a guild note, Discord or a friend's Phasebook.

## Commands

- `/phasebook` (or `/phase`): the window
- `/phasebook mark <1-8>`: mark now (for macros; the key bindings do the same)
- `/phasebook label <1-8> <name>`: name a slot for the last boss you pulled
- `/phasebook bar auto | on | off`: the mark bar in dungeons and raids only (default), always, or never
- `/phasebook buttons <1-8>`: how many mark buttons the bar shows
- `/phasebook timers on | off`, `/phasebook sound on | off`
- `/phasebook share`, `/phasebook export`, `/phasebook import`, `/phasebook accept | decline`
- `/phasebook status`, `/phasebook reset` (type it twice), `/phasebook off | on` (pause on this character), `/phasebook help`

If another addon already uses `/phase`, Phasebook leaves it alone and answers to `/phasebook` only.

## Good to know

- **Your timings are only as good as your marks.** A late press makes a timer late; a missed press makes one repeat look twice as long. The median keeps one bad pull from spoiling the rest, and each number says how many pulls it comes from. Bosses with phases, or abilities that depend on what the raid does, will not fit a fixed timer, and Phasebook cannot know that.
- **No boss data is shipped.** A shared or imported timeline shows who it came from and how many pulls stand behind it, and you decide whether to take it.
- Phasebook never reads the combat log, unit health, cast bars or auras. It only listens to the start and end of the encounter and to your own key presses.
- It never posts to any chat channel. Sharing uses hidden addon messages to your own group (instance, raid or party), only on a click, out of combat, and not while the game has chat locked. Shares are only taken from a current group leader or assistant, never from whispers, and every received string is checked and size-limited before you see it.
- The mark bar and timer bars are plain frames. Nothing secure or protected is touched. The window and the text box never open in combat, close when combat starts, and close on Esc.
- Quiet login, no timers running outside encounters. Data is per account, capped at 60 bosses, 30 pulls per boss and 400 marks per pull.
- Not yet tried inside a Forever raid: it relies on the game sending the encounter start and end events there.
