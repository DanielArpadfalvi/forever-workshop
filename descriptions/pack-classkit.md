# Forever Workshop Class Kit

**A helper for every class in one download: warrior stance bars, paladin auras, hunter pets, rogue Ravenholdt and poisons, priest buffs, shaman Ankhs, mage Polymorph, warlock shards and Dreadsteed, druid form bars.**

Every module is its own addon folder inside this one download, so you choose what runs: switch any of them on or off in the AddOns list on the character screen. Each one also has its own `off` command to pause it on a character, and none of them posts anything to chat on its own.

## In this pack

- **Coatwise**
- **Petwise**
- **Shardwise**
- **Stonewise**
- **Selfcheck**
- **Stancewise**
- **Aurawise**
- **Heelwise**
- **Ravenbook**
- **Prayerwise**
- **Ankhwise**
- **Sheepwise**
- **Pactbook**
- **Formwise**
- **Tunebook**
- **Respecwise**
- **Setward**
- **Mogward**
- **Resistwise**
- **Scrollwise**
- **Oomwise**
- **Relicwise**
- **Aimward**
- **Fitwise**
- **Holdline**

## Coatwise: is my poison, oil or sharpening stone about to wear off?

**Your poison wore off halfway through the pull?** Coatwise watches the temporary enchants on your weapons, shows them in a small on-screen tracker, and tells you, out of combat, before they run out. The built-in Cooldown Manager does not track weapon coatings; Coatwise does.

Commands: `/coat` · `/coat warn on|off` · `/coat show auto|always|off` · `/coat unlock` (drag it) and `/coat lock` · `/coat scale 0.5-2` · `/coat reset` · `/coat help` (also `/coatwise`)

## Petwise: is my pet happy, and what does it eat?

**For hunters.** Your pet's happiness slips and you only notice when it deals less damage. Petwise tells you when it drops, out of combat, and remembers which foods each pet accepts.

Commands: `/petwise` · `/petwise warn on|off` · `/petwise forget` · `/petwise help`

## Shardwise: how many soul shards do I have?

**Out of shards right when you need a summon or a healthstone?** For warlocks: Shardwise tells you, out of combat, when your soul shards run low or when there is no room for new ones.

Commands: `/shards` · `/shards min <n>` · `/shards max <n>` (0 = off) · `/shards warn on|off` (also `/shardwise`)

## Stonewise: who in the group has a soulstone?

**Wipe on a boss, and nobody knows whether the healer still had a soulstone?** Stonewise shows who in your group or raid holds a soulstone, who placed it and how many minutes are left. Warlocks get a note when their stone is gone.

Commands: `/stones` · `/stones notify on|off` (also `/stonewise`)

## Selfcheck: did you forget your own buffs?

**Pulled with no armor up again?** Selfcheck reminds you, out of combat, when a self-buff you know is missing, in one short line.

Commands: `/selfcheck` · `/selfcheck on|off` · `/selfcheck skip <buff>` · `/selfcheck unskip <buff>` · `/selfcheck help` (also `/scheck`)

## Stancewise: are your warrior abilities on the right stance bars?

**Learned Defensive Stance and your action bar went blank?** Every warrior stance has its own main bar, and the game never tells you what is missing from it. Stancewise checks your Battle, Defensive and Berserker bars for the role you play (tank, arms or fury), out of combat, and shows what to fix.

Commands: `/stance` (window) · `/stance check` (summary in chat) · `/stance role tank|arms|fury|auto` · `/stance ignore <ability>` and `/stance unignore <ability>|all` · `/stance warn on|off` · `/stance auto on|off` · `/stance sound on|off` · `/stance forget` · `/stance off|on` (pause on this character) · `/stance help` (also `/stancewise`)

## Aurawise: which paladin runs which aura, and who judges what?

**Three paladins in group 1, all on Devotion Aura, and nobody on Judgement of Wisdom?** Aurawise is the paladin duty sheet for your party or raid: auras per subgroup, one paladin per Judgement, and who saves Divine Intervention and Lay on Hands for whom. Fill it with one click, share it with the other paladins, post it to raid chat.

Commands: `/aw` (the sheet) · `/aw fill` · `/aw clear` · `/aw set <paladin> <aura>` · `/aw judge <paladin> <wisdom|crusader|light|justice|none>` · `/aw di <paladin> <target>` · `/aw loh <paladin> <target>` · `/aw profile raid|caster|fire|frost|shadow` · `/aw dicount 1|2` · `/aw check` · `/aw me` · `/aw send` · `/aw post` · `/aw whisper` · `/aw remind on|off` · `/aw sound on|off` · `/aw auto on|off` · `/aw off|on` · `/aw help` (also `/aurawise`)

## Heelwise: is my pet set up right for where I am?

**Growl still on when the warrior pulls, or still off when you're back out questing alone?** Heelwise keeps a solo setup and a group setup for your hunter pet. Out of combat, it tells you in one line when the pet doesn't match where you are.

Commands: `/heel` (window) · `/heel check` · `/heel save [solo|group]` · `/heel setups` · `/heel reset [solo|group]` · `/heel groups instance|everywhere` · `/heel warn|auto|sound|aspect|pet on|off` · `/heel off|on` (pause on this character) · `/heel help` (also `/heelwise`)

## Ravenbook: how far am I from Exalted with Ravenholdt?

**Picking pockets for Ravenholdt?** Ravenbook turns your Syndicate Emblems and Heavy Junkboxes into a plan: what you can turn in now, where that takes you, how many more boxes Exalted needs, and which boxes are spare. It also logs your Pick Pocket casts, so you can see which mobs actually drop Heavy Junkboxes.

Commands: `/raven` (window: Plan, Picks, Alts) · `/raven status` · `/raven picks` · `/raven alts` · `/raven alert on|off` · `/raven sound on|off` · `/raven tip on|off` · `/raven gain emblem|box <rep>` · `/raven cap emblem|box <standing>|auto` · `/raven reset picks` · `/raven off|on` (pause on this character) · `/raven help` (also `/ravenbook`)

## Prayerwise: which of my groups still need Fortitude, Spirit or Shadow Protection?

**Three priests, eight groups, and somebody still has no Fortitude after the wipe?** Prayerwise is for priests: out of combat it shows who in your group or raid is missing Power Word: Fortitude, Divine Spirit or Shadow Protection, who has a weaker rank than you can give, and whose buff runs out soon. The priests split the groups between themselves without anyone setting it up, and each priest sees only their own groups.

Commands: `/prayer` (window) · `/prayer status` · `/prayer split` · `/prayer take fort|spirit|shadow|all 1-4` · `/prayer take auto` · `/prayer tell` (posts the split to party/raid) · `/prayer fort|spirit|shadow on|off` · `/prayer mine|all` · `/prayer hours 1-8` · `/prayer soon 1-30` · `/prayer prayat 2-5` · `/prayer warn on|off` · `/prayer auto on|off` · `/prayer sound on|off` · `/prayer off|on` · `/prayer help` (also `/prayerwise`)

## Ankhwise: can you Reincarnate, and is your totem kit in your bags?

**The raid wipes, you click Reincarnation, and you have no Ankh. Or you reach the boss and your Water Totem is still in the bank.** Ankhwise is a small kit keeper for shamans: Reincarnation, Ankhs and the four totem tools, plus who in your group can self-res.

Commands: `/ankh` (the card) · `/ankh group` · `/ankh ask` · `/ankh tell` · `/ankh ankhs <0-20>` · `/ankh auto on|off` · `/ankh vendor on|off` · `/ankh warn on|off` · `/ankh tools on|off` · `/ankh share on|off` · `/ankh sound on|off` · `/ankh off|on` (pause on this character) · `/ankh reset` · `/ankh help` (also `/ankhwise`)

## Sheepwise: can I sheep that one?

**Pulling a pack in a dungeon you barely remember, and not sure which mob Polymorph will even take?** Sheepwise is a mage's Polymorph sheet. Out of combat it tells you on the tooltip whether a mob can be sheeped, learns every dungeon's mobs as you meet them, and puts your moon on the target with one click.

Commands: `/sheep` (open or close the sheet) · `/sheep status` · `/sheep check` · `/sheep mark` · `/sheep tell` · `/sheep share` · `/sheep immune | ok | clear` · `/sheep icon <1-8 or name>` · `/sheep tooltip on|off` · `/sheep auto on|off` · `/sheep world on|off` (also note outdoor mobs) · `/sheep forget here | forget all confirm` · `/sheep off | on` (pause on this character) · `/sheep help` (also `/sheepwise`)

## Pactbook: how far are you from the Dreadsteed?

**Twelve quests, five zones, two dungeons, a pile of materials and 400 gold: the warlock epic mount chain is long, and the game never shows you the whole of it.** Pactbook follows the Dreadsteed of Xoroth chain step by step, keeps the shopping list for you and checks the Dire Maul ritual before you pull.

Commands: `/pact` window · `/pact status` · `/pact list` materials and gold · `/pact ritual` · `/pact post` · `/pact alts` · `/pact done <step>` / `/pact undo <step>` · `/pact tooltip|remind|auto|sync on|off` · `/pact off|on` · `/pact reset yes` · `/pact help` (also `/pactbook`)

## Formwise: are my druid form bars set up?

**Learned Pounce at 36 and never put it on your stealth bar?** A druid has a separate action bar for Cat Form, for prowling, for Bear Form and for Moonkin Form, and the game never puts a new ability on any of them. Formwise checks each form bar against the abilities you know and fills the empty slots when you ask.

Commands: `/forms` (window) · `/forms list` · `/forms place [cat|prowl|bear|moonkin|all]` · `/forms ignore <form> <spell>` · `/forms unignore <form> <spell>` · `/forms ignored` · `/forms notes on|off` · `/forms bars` · `/forms bars reset` · `/forms off|on` · `/forms help` (also `/formwise`)

## Tunebook: what changed in your spells since last login?

**Touch of the Grave went from 5% to 4%, Mend Pet from 245 to 306 per tick, and players found out on the forums, days before (or without) a patch note.** Tunebook remembers what your own client says about your spells, racials, talents and pet abilities, and tells you when something is different the next time you log in, with nothing changed on your side.

Commands: `/tune` (the log) · `/tune recent [n]` · `/tune spell <name>` · `/tune check` · `/tune report` · `/tune share party|guild` · `/tune ignore|unignore <spell>` · `/tune stats` · `/tune alerts on|off` · `/tune auto on|off` · `/tune tooltip on|off` · `/tune sound on|off` · `/tune forget confirm` · `/tune forget all confirm` · `/tune off|on` · `/tune help` (also `/tunebook`)

## Respecwise: what does your next respec cost, and when does it get cheaper?

**A price clock for unlearning talents. Respecwise reads the price the trainer asks, keeps the step-down clock for each character, and shows beside the confirmation what waiting would save. It also covers the dual-spec and legacy-talent catches, plans several respecs, keeps receipts and lists your alts.**

Commands: `/rsp` window · `/rsp status` · `/rsp when <gold> [legacy|pet]` · `/rsp plan <n> [legacy|pet]` · `/rsp seen <gold> [legacy|pet]` · `/rsp paid <gold> [days ago] [legacy|pet]` · `/rsp history` · `/rsp alts` · `/rsp model` · `/rsp test` · `/rsp auto on|off` · `/rsp hint on|off` · `/rsp sound on|off` · `/rsp forget yes` · `/rsp off` / `/rsp on` · `/rsp help` (also `/respecwise`)

## Setward: will this piece break your set bonus?

**Shows on every item tooltip which set bonus wearing it would break or complete, and in which ring, trinket or weapon slot it is safe. If a swap still costs you a bonus, a small card offers Swap back. `/setward` lists every set you own: what is active, what comes next, and which piece in your bags gets it.**

Commands: `/setward` window · `/setward check` (the same in chat) · `/setward back` · `/setward keep` · `/setward ignore <set>` · `/setward watch <set>` · `/setward tooltip on|off` · `/setward alert on|off` · `/setward auto on|off` · `/setward empty on|off` · `/setward sound on|off` · `/setward learn` · `/setward forget` · `/setward test` · `/setward status` · `/setward off` / `/setward on` · `/setward help` (also `/sward`)

## Mogward: is that look really in your collection?

**Asks the appearance collection itself, item by item, and stands between you and losing a look you never really collected. It tells you which loot will not be saved until you train a weapon skill, checks every "added to your appearance collection" message a few seconds later, and puts a Buy back button beside the merchant when you sell an item whose look you lack.**

Commands: `/mw` window · `/mw bags` · `/mw log` · `/mw check <item link>` · `/mw buyback` · `/mw back` · `/mw report [days]` · `/mw last [n]` · `/mw audit` · `/mw quality <0-5>` · `/mw tooltip on|off` · `/mw notes on|off` · `/mw sell on|off` · `/mw delete on|off` · `/mw give on|off` · `/mw auto on|off` · `/mw sound on|off` · `/mw test` · `/mw status` · `/mw off` / `/mw on` · `/mw clear` · `/mw help` (also `/mogward`)

## Resistwise: enough fire resistance for Onyxia?

**Shows your resistance for each school now, how much of it comes from your gear, and the most you could reach with the items already in your bags and bank, with the swaps sorted by gain. Set a target, and let your raid leader check the group, but only if you opt in.**

Commands: `/resist` window · `/resist fire|frost|nature|shadow|arcane` plan in chat · `/resist target <school> <number|off>` · `/resist ask` · `/resist share on|off` · `/resist ignore <item>` · `/resist unignore <item>` · `/resist ignores` · `/resist weapons on|off` · `/resist tooltip on|off` · `/resist level <number>` · `/resist status` · `/resist test` · `/resist off` / `/resist on` · `/resist help`

## Scrollwise: what is worth doing with my scroll pile?

**On WoW: Forever every class loots enciphered scrolls, each one takes its own bag slot, only a mage can decipher them, and what comes out is an imbue for one weapon type, a familiar, or a rare weapon upgrade. Scrollwise sorts the pile for you: what you can decipher now, whether it still gives skill, what fits the weapon in your hand, and who on your account can use the rest.**

Commands: - `/scroll` (or `/scrollwise`): the window, with Overview, Characters and Log
- `/scroll status`: one line in chat
- `/scroll alts`, `/scroll log`: open the window on that tab
- `/scroll tips on|off`: tooltip lines (on by default)
- `/scroll auto on|off`: the note about a familiar gone after a loading screen (on by default)
- `/scroll reset`: clear this character's decipher log (type it twice to confirm)
- `/scroll off | on`: pause or resume on this character
- `/scroll help`

## Oomwise: will my mana last this fight?

**On WoW: Forever, hunters run dry halfway through long boss fights, and feral druids pay mana for every shift plus Shifting Power. Oomwise reads your own spells, costs and regen, works out how long your mana lasts for the fight length you choose, and tells you the smallest change that makes it last: which spell to drop, or how much less often to use it.**

Commands: - `/oom` (or `/oomwise`): the window, with Plan, Fights and Forms
- `/oom status`: one line in chat
- `/oom preset`: starting plan for hunters and druids
- `/oom add <spell> [every <seconds>]`, `/oom remove <n>`: edit the plan (a spell link works too)
- `/oom up <n>`, `/oom down <n>`: change the priority
- `/oom every <n> <seconds|cd>`: how often line n is used
- `/oom fight <m:ss>`: your fight length
- `/oom fights`, `/oom forms`: open the window on that tab
- `/oom clear`: empty the plan; `/oom reset`: clear the fight log (each typed twice to confirm)
- `/oom tips on|off`: the tooltip line (on by default)
- `/oom auto on|off`: the note after a fight that ran dry (on by default)
- `/oom off | on`: pause or resume on this character
- `/oom help`

## Relicwise: does my relic do anything, and which one should I get?

**WoW: Forever has 46 librams, totems and idols: the classic drops, new relics from the Undermine vendor, new Enchanting relics and two class-quest relics. Several old ones now act on new spells, and the item sites disagree on where they come from. Relicwise reads your relic slot and spellbook and tells you whether your relic acts on a spell you have, which relics fit you now, and where each one comes from.**

Commands: - `/relic` (or `/relicwise`): the window, with Yours, All relics and Characters
- `/relic all`: every relic for your class
- `/relic class paladin|shaman|druid`: another class's list
- `/relic chars`: your characters
- `/relic check`: is the relic you wear acting on a spell you have?
- `/relic status`: one line in chat
- `/relic tips on|off`: tooltip lines (on by default)
- `/relic auto on|off`: the note about a relic that acts on nothing you have (on by default)
- `/relic off | on`: pause or resume on this character
- `/relic help`

## Aimward: why did my buff land on that NPC?

**Your buff went to the guard next to you, not to you. Aimward checks the targeting and casting settings that decide where your spells go, names the addon or option that changed them and when, writes down each buff or heal that went to an NPC, and puts your own values back when you click.**

Commands: `/aim` window · `/aim check` · `/aim list` · `/aim changes` · `/aim misfires` · `/aim fix friend|interact|mouse|enemy|selfcast|clickmove` · `/aim mine` · `/aim putback` · `/aim keep on|off` · `/aim notes on|off` · `/aim copy` · `/aim clear` (asks to confirm) · `/aim status` · `/aim test` · `/aim off` / `/aim on` · `/aim help`

`/aimward` always works. Aimward only takes `/aim` if no other addon is using it.

## Fitwise: does your conditional gear fit this fight?

**Before a pull, Fitwise tells you which piece in your bags works against your target (creature type, player race or zone, read from the item itself) and which worn piece does nothing here. It also logs what you actually fight and shows which conditional pieces never fit, so they can go to the bank, and which bank pieces you keep needing.**

Commands: `/fitwise` window · `/fitwise check` (the notice in chat) · `/fitwise audit` (the verdicts in chat) · `/fitwise ignore <item link>` · `/fitwise unignore <item link>` · `/fitwise ignore clear` · `/fitwise notice on|off` · `/fitwise bar on|off` · `/fitwise chat on|off` · `/fitwise tooltip on|off` · `/fitwise scan` · `/fitwise forget` (asks first) · `/fitwise status` · `/fitwise off` / `/fitwise on` · `/fitwise help` (also `/fit` when no other addon uses it)

## Holdline: how far are you from 440 defense?

**For tanks.** Guilds ask for 440 defense, the classic number at which a level-63 boss can no longer crit you. Holdline shows your defense now against that target (or one you set), the cheapest swaps from your bags and bank to reach it with what each costs in stamina, hit and avoidance, the Deflection enchants (+5 each since the December 9 hotfix) and an estimated attack table. It explains the Shield Block debate instead of judging, and never equips anything.

Commands: `/holdline` window · `/holdline plan` · `/holdline table` · `/holdline target <n|off>` · `/holdline level <60-63>` (`/hold` is only taken if no other addon uses it)

## Good to know
- Built for WoW: Forever. Everything stays on your own computer.
- Free and open source (MIT). Every module is also documented on https://forever-workshop.pages.dev
