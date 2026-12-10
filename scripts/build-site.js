// Builds the Forever Workshop site (site/*.html) from the addon data below,
// and copies the logos into site/assets/logos.
// Usage: node scripts/build-site.js
const fs = require("fs");
const path = require("path");
const ROOT = path.join(__dirname, "..");
const SITE = path.join(ROOT, "site");

const ADDONS = [
  {
    slug: "escortcheck", name: "EscortCheck", color: "#f0b040", tag: "For groups",
    short: "A ready check for escort quests: see who has the quest before anyone starts it.",
    title: "EscortCheck – ready check for escort quests in WoW: Forever",
    lead: "Someone accepts the escort before half the group has the quest. Again. EscortCheck shows who has it, who needs it and who is too far away, before anyone clicks accept.",
    need: { text: "Nothing more annoying than getting to the same point in RFD to have some chud with an addon auto accept an escort quest. I've now run this dungeon 4 times just to have it happen EVERY time.", src: "WoW: Forever forums, “Something needs to be done for escort quests”, December 2026" },
    features: [
      ["Party status before you accept", "Open an escort quest in a group and see each member: has it, needs it, or too far away."],
      ["One-click “Ask party”", "Posts a short party note naming who still needs the quest. EscortCheck users get a Ready / Wait prompt and their answers show live."],
      ["Loud alert when it starts", "Someone else started the escort? A big warning and a sound, so you don't miss the accept popup."],
      ["Learns your quests", "Mark quests as escort, or tell it “Not an escort” once and it never asks again."],
    ],
    commands: [["/ec show", "Party status for the last quest you opened"], ["/ec mark · /ec unmark", "Flag the last quest as escort / never flag it"], ["/ec toggle", "Checks on/off"], ["/ec sound", "Alert sound on/off"], ["/ec test", "Show the window and the alert"]],
    faq: [["Do my party members need the addon?", "No. Everyone sees the party chat note. Members with EscortCheck also get the Ready / Wait prompt."], ["How does it know a quest is an escort?", "From the quest text (escort, protect, accompany, keep him alive…). You can correct it with one click."]],
  },
  {
    slug: "goodcompany", name: "Good Company", color: "#7fd0a0", tag: "For everyone",
    short: "Thank your group after a dungeon in one click, and keep the kudos you receive.",
    title: "Good Company – thank your dungeon group in one click | WoW: Forever",
    lead: "Healers and tanks carry dungeons, and too few people say thanks. Good Company puts a small card on screen after each run: one click sends a kind word, and the kudos you receive are kept.",
    need: { text: "No one wants to heal anymore.", src: "WoW: Forever forums, December 2026; see also “Is Anyone Really Surprised There's a Healer Shortage?” (191 replies)" },
    features: [
      ["A card after every run", "Spent 8 minutes or more in a dungeon together? A card lists your group when you leave."],
      ["Four kinds of thanks", "Heals, Tanking, Fun or Helpful. Each click whispers a short, friendly line."],
      ["Your kudos collection", "If they use Good Company too, the kudos land in their collection with a little toast."],
      ["Honest by design", "One kudos of a kind per person every 10 minutes. Nothing is automatic: every thanks is a click."],
    ],
    commands: [["/gc", "Your kudos received and given"], ["/gc card", "Open the card for your current group"], ["/gc whisper", "Thank-you whispers on/off"], ["/gc signature", "The “(Good Company)” tag on/off"], ["/gc sound · /gc toggle · /gc test", "Sound, the automatic card, a preview"]],
    faq: [["Does it spam anyone?", "No. It only whispers the people you click, once per click."], ["Does it work in raids?", "The card covers your party of up to four. Use /gc card any time you're grouped."]],
  },
  {
    slug: "hearthglow", name: "Hearthglow", color: "#ff9a3c", tag: "For levelling",
    short: "A cozy rest companion: campfire reminders and the rested XP you earned while away.",
    title: "Hearthglow – campfire and rested XP companion for WoW: Forever",
    lead: "Campfires are worth it, if you remember them. Hearthglow reminds you to rest before you step away, warns before your fire fades, and welcomes you back with the rested XP you gathered.",
    need: { text: "Just drop a fire right before you need to go afk and it's not even using up active game time.", src: "WoW: Forever forums, “Anyone completely ignore campfires?”, December 2026" },
    features: [
      ["Before you step away", "Going AFK out in the wild without a fire? A gentle reminder to light one or rest in an inn."],
      ["Fading fire warning", "A heads-up two minutes before a campfire, tent or other cozy buff runs out."],
      ["Welcome back", "When you return or log in: how much rested XP you gathered, in bubbles and as a share of a level."],
      ["Small widget", "Rested bubbles, resting status and campfire time in one movable box."],
    ],
    commands: [["/hg stats", "Rested XP gathered and campfires enjoyed"], ["/hg afk · fade · welcome · widget", "Switch each feature on/off"], ["/hg keyword <word>", "Also watch buffs containing this word"], ["/hg sound · /hg toggle", "Sound, everything on/off"]],
    faq: [["Does it work in combat?", "Buffs are read only out of combat, as Forever's addon rules require. Nothing it does needs combat."], ["What about max level?", "At max level the XP features step aside; the fire warnings still work."]],
  },
  {
    slug: "postcards", name: "Postcards", color: "#e06a5a", tag: "For the moments",
    short: "Turn any moment into a framed, captioned postcard screenshot, with an album.",
    title: "Postcards – framed, captioned screenshots of your journey | WoW: Forever",
    lead: "Some places deserve more than a plain screenshot. Postcards hides your UI for a split second, frames the view like a real postcard with the place, date, caption and stamp, and gives your UI back.",
    need: { text: "I much more enjoy questing in zones that have active Storms (Sand/snow/rain etc...) It feels more immersive.", src: "WoW: Forever forums, “Request for a Weather Tracker in game”, November 2026" },
    features: [
      ["One command", "/postcard A quiet sunset: framed, captioned, saved to your Screenshots folder."],
      ["New place, new postcard", "The first time you reach a zone, a small card asks if you'd like one. Type a caption or just click."],
      ["Three styles", "Parchment, dusk and snow."],
      ["Album", "Every postcard with date, place and caption, so you can find it later."],
    ],
    commands: [["/postcard [caption]", "Take a postcard"], ["/postcard album", "Your postcards and places visited"], ["/postcard style <parchment|dusk|snow>", "Frame style"], ["/postcard prompt", "New-zone suggestion on/off"], ["/postcard sound · help", "Sound, help"]],
    faq: [["Where are the pictures?", "The game saves them in World of Warcraft\\_forever_\\Screenshots, named by date and time."], ["What if I get attacked?", "Combat cancels the postcard and brings your UI back at once."]],
  },
  {
    slug: "wanderlust", name: "Wanderlust", color: "#8fc8ff", tag: "For fun",
    short: "Three small adventures a day, the same for everyone, ticked off automatically.",
    title: "Wanderlust – three small adventures a day in WoW: Forever",
    lead: "Not another min-max tool. Wave at strangers, catch a fish, read a forgotten book, bow to someone from the other faction. Three tiny adventures a day, the same for everyone, ticked off by themselves.",
    need: { text: "Is anyone really actually enjoying this", src: "WoW: Forever forums, thread title, November 2026 (219 replies); see also “Forever is kinda mid”" },
    features: [
      ["The same three for everyone", "Compare with friends and guildmates, or see today's set right here on the site."],
      ["Automatic", "Emotes, fishing, reading, zones, flights and resting are detected for you."],
      ["Tiny tracker", "Your three adventures on screen, with a toast when you finish one."],
      ["Day streak", "Finish all three on consecutive days. /wl tomorrow gives a sneak peek."],
    ],
    commands: [["/wl", "Today's adventures"], ["/wl tracker", "Tracker on/off"], ["/wl stats", "Adventures done and day streak"], ["/wl tomorrow", "Sneak peek of tomorrow"], ["/wl sound", "Sound on/off"]],
    faq: [["Who counts as a stranger?", "Any player outside your party. Each one counts once a day."], ["Is the daily set random?", "It is picked from the date, so everyone in the world gets the same three."]],
    extra: `<section class="today" id="today"><h2 style="margin-top:0">Today's small adventures</h2><p class="mut" id="today-date"></p><ol id="today-list"></ol><p class="mut">Tomorrow: <span id="tomorrow"></span></p></section>
<script src="assets/wanderlust.js"></script>
<script>{const d=new Date();const t=Wanderlust.pick(Wanderlust.dateKey(d));document.getElementById("today-date").textContent=d.toLocaleDateString("en-GB",{weekday:"long",day:"numeric",month:"long"});document.getElementById("today-list").innerHTML="";for(const a of t){const li=document.createElement("li");li.textContent=a.text;document.getElementById("today-list").appendChild(li);}const n=new Date(d.getTime()+864e5);document.getElementById("tomorrow").textContent=Wanderlust.pick(Wanderlust.dateKey(n)).map(a=>a.text).join(" · ");}</script>`,
  },
  {
    slug: "epitaph", name: "Epitaph", color: "#b0b0c0", tag: "For fun",
    short: "Every death gets a tombstone and a fitting epitaph you can share.",
    title: "Epitaph – a tombstone and epitaph for every death | WoW: Forever",
    lead: "Dying is part of the journey, so it might as well be memorable. When you die, a little tombstone appears with your name, level, the place and an epitaph written for what got you.",
    why: "Deaths in Forever are frequent, and the stories people tell about them (the pull that went wrong, the cliff that looked shorter) are half the fun. Epitaph turns each one into a small, shareable moment instead of a grey screen.",
    features: [
      ["A tombstone for every death", "Name, level, class, date, place and your death number."],
      ["Epitaphs that fit", "Killed by a mob, fell, drowned or just unlucky: each has its own lines. “Hogger sends their regards.”"],
      ["Another / Share", "Reroll the line until it's perfect, then share it with your party in one click."],
      ["Your graveyard", "Your last graves, your favourite place to die and your nemesis."],
    ],
    commands: [["/rip last", "Show your last tombstone"], ["/rip list", "Graveyard stats and your last ten graves"], ["/rip test", "A preview tombstone"], ["/rip toggle · /rip sound", "Tombstones and sound on/off"]],
    faq: [["Does it work with Forever's combat rules?", "Yes. It only reads what is on screen when you die: zone, level, your target, falling or swimming."], ["Does it post my deaths?", "Only when you click Share."]],
  },
  {
    slug: "clownsuit", name: "Clown Suit", color: "#ff7ad9", tag: "For levelling",
    short: "Rates your levelling outfit from runway ready to full clown, and tells you what to swap.",
    title: "Clown Suit – how ridiculous is your levelling outfit? | WoW: Forever",
    lead: "Level 34 warrior in a cloth hat, a belt “of the Monkey” and boots from level 12? Clown Suit scores your outfit from 0 to 100, roasts you a little and tells you exactly what to change.",
    why: "Gear tools for Forever are built for min-maxing. Most levellers just want to know if they are wearing something silly, like the wrong armor type or a pile of clashing suffixes, and Clown Suit answers that with a laugh.",
    features: [
      ["The clown score", "Armor below your class's best type, clashing “of the …” suffixes, ancient items, empty slots and gear about to break."],
      ["A rank and a roast", "From Runway Ready through Hobo Chic to Full Clown."],
      ["What to fix", "Every issue comes with a one-line tip."],
      ["Nudge after a bad swap", "If an equipment change makes your score jump, a quiet chat line lets you know."],
    ],
    commands: [["/clown", "Your score and what to fix"], ["/clown share", "Tell your party your score"], ["/clown auto", "Nudge after bad swaps on/off"], ["/clown help", "Help"]],
    faq: [["Is it a gear optimiser?", "No. It spots obvious mistakes and makes fun of them. For stat weights, use a dedicated upgrade addon."], ["Does it work in combat?", "No, and it says so. Fashion can wait."]],
  },
  {
    slug: "rollcall", name: "RollCall", color: "#9be36b", tag: "For groups",
    short: "A /roll referee: first roll counts, rerolls flagged, winner announced in one click.",
    title: "RollCall – a fair /roll referee for WoW: Forever groups",
    lead: "“Wait, who won? Did he roll twice?” RollCall lists every roll highest first, counts only the first one, flags rerolls and wrong ranges, spots ties and announces the winner in one click.",
    why: "Group loot in Forever is often settled with /roll, and the system lines scroll away in a busy chat. RollCall keeps the rolls in one window so nobody has to scroll back and argue.",
    features: [
      ["Roll window", "/rc start [item] opens a 30-second window that lists rolls, highest first."],
      ["Fair by default", "Only the first 1-100 roll of each player counts. Rerolls and /roll 1000 are shown and flagged."],
      ["Ties and winner", "Ties are spotted. One click posts the winner to raid, party or say."],
      ["Luck stats", "Your number of rolls, your average, your 100s and your 1s."],
    ],
    commands: [["/rc start [item]", "Start a roll"], ["/rc announce", "Post the winner"], ["/rc luck", "Your luck statistics"], ["/rc log", "The last ten rolls seen"], ["/rc window <sec> · /rc quiet", "Roll window length, commentary on/off"]],
    faq: [["Does it work in other languages?", "Yes. It reads the game's own roll message, whatever the client language."], ["Does it spam chat?", "Only the Announce button sends anything."]],
  },
  {
    slug: "accents", name: "Accents", color: "#7ee0d4", tag: "For fun",
    short: "Talk like a pirate, a dwarf, a goblin, a murloc, a bard or a gnome.",
    title: "Accents – talk like a pirate, dwarf, goblin or murloc | WoW: Forever",
    lead: "/pirate Hello friend, is this your gold? becomes “Ahoy matey, be this yer doubloons? Arr!”. Six silly voices for roleplay, guild chat and making your group laugh.",
    why: "Social play is a big part of why people return to Forever. Accents is a tiny toy for it: quick to use, always under your control, and good for a laugh in guild chat.",
    features: [
      ["Six voices", "/pirate, /dwarf, /goblin, /murloc, /bard and /gnome."],
      ["Any channel", "Goes to the channel your chat box is on, or name one: /pirate p Hi all."],
      ["Preview first", "/accents pirate Hello! shows the result only to you."],
      ["Predictable", "The same sentence always comes out the same way."],
    ],
    commands: [["/pirate /dwarf /goblin /murloc /bard /gnome <text>", "Say it in that voice"], ["/pirate p <text>", "Choose the channel: s, y, p, g, r, i, e"], ["/accents <voice> <text>", "Preview without sending"]],
    faq: [["Does it ever speak for me?", "Never. A message is sent only when you type the command."], ["Other languages?", "English only for now."]],
  },
  {
    slug: "reallifebuffs", name: "Real-Life Buffs", color: "#8ad1ff", tag: "For you",
    short: "Buffs for the player: reminders to drink water, sit up, rest your eyes and stretch.",
    title: "Real-Life Buffs – water, posture and stretch reminders | WoW: Forever",
    lead: "Your character is fully buffed. Are you? Four small buff icons count down, and when one fades a gentle reminder asks you to drink some water, sit up straight, rest your eyes or stretch.",
    why: "Forever sessions run long: levelling, dungeon queues, “one more quest”. Real-Life Buffs dresses up healthy breaks as something every player already understands, a buff running out.",
    features: [
      ["Four buffs", "Hydrated (45 min), Proper Posture (30 min), Eagle Eye (20 min, the 20-20-20 rule) and Limber (60 min)."],
      ["Never in combat", "Reminders wait until the fight is over."],
      ["Done or Snooze", "Click Done to refresh the buff, or snooze it for 10 minutes."],
      ["Daily stats", "Glasses of water, posture checks and stretches done today."],
    ],
    commands: [["/rlb stats", "Today's buffs"], ["/rlb every <buff> <min>", "Change an interval"], ["/rlb off <buff> · /rlb on <buff>", "Turn one buff off or on"], ["/rlb toggle · test · sound", "All on/off, a preview, sound"]],
    faq: [["Which buffs are there?", "water, posture, eyes and stretch."], ["Is it medical advice?", "No, just a friendly reminder."]],
  },
  {
    slug: "voicebox", name: "Voicebox", color: "#c9a7ff", tag: "For fun",
    short: "Chat gets real WoW voice lines: hi, ty, lol, gg, oom, help, in the speaker's race and gender.",
    title: "Voicebox – WoW voice lines for chat, in race and gender voices | WoW: Forever",
    lead: "Someone types \"hi\" and you hear a dwarf woman's hello. \"lol\" gets a tauren's laugh, \"oom\" a gnome's \"I'm out of mana!\". The game's own voice lines, in the speaker's race and gender.",
    why: "The game already has voice emotes for every race, but only for /hello, /thank and friends. Voicebox plays them for ordinary chat too, so a party that types \"ty\" and \"gg\" sounds like a party.",
    features: [
      ["Real WoW voices", "The game's own voice emotes, for all twelve races, male and female. No computer voices."],
      ["About 35 lines", "Hello, bye, thanks, laugh, cheer, congrats, yes, no, sorry, oops, heal me, out of mana, help, incoming, charge, run, wait, follow, for the Horde / Alliance and more."],
      ["Understands chat", "hi, ty, lol, hahaha, gg, grats, oom, brb, <3, o/... The first one in a message wins; messages with none stay silent."],
      ["Never a flood", "One line per player every 1.5 seconds, only the latest three kept, off in combat by default. Your own lines always play."],
    ],
    commands: [["/vb test [race] [male|female] [line]", "Hear a line, e.g. /vb test dwarf female laugh"], ["/vb try <text>", "Which line a message gets"], ["/vb words", "Every trigger word"], ["/vb channel <name>", "Say, yell, party, emote are on; raid, guild, whisper, instance off"], ["/vb me · mute <name> · combat · sound master", "Your own messages, mute a player, combat, volume slider"]],
    faq: [["Can it read any sentence aloud?", "No: the game's voice lines are fixed phrases, so Voicebox picks the one that fits the message. Most chat (\"hi\", \"ty\", \"lol\", \"gg\") has one."], ["Does it work in combat?", "It is off in combat by default (/vb combat), and it skips anything Forever hides from addons."]],
  },
  {
    slug: "podium", name: "Podium", color: "#ffc94d", tag: "For PvP",
    short: "An MVP screen after every battleground: awards for both teams, your match history, record per battleground and personal bests.",
    title: "Podium – battleground MVP and awards for both teams | WoW: Forever",
    lead: "The match ends and a podium appears: MVP, second and third, plus awards like Executioner, Field Medic, Objective Hunter and Graveyard Regular, for players on both teams.",
    why: "Battleground recaps on Forever show you your own numbers. Podium looks at everyone: a healer or a flag runner can be MVP too, because each stat counts as a share of the match, not raw damage.",
    features: [
      ["Fair MVP", "Killing blows, damage, healing, objectives and honorable kills each count as a share of the match total, so every role can win."],
      ["Seven awards", "Executioner, Field Medic, Wrecking Ball, Objective Hunter, Everywhere at Once, Iron Skin and the Graveyard Regular."],
      ["Your record", "The last 100 matches, win and loss per battleground, honor per hour and your personal bests, one click away in the window."],
      ["Trophy shelf", "Your battlegrounds, wins, MVPs and every award you collected, with /podium shelf."],
      ["Forever-safe", "Reads only the final scoreboard after the match, never the combat log. Hidden values count as zero instead of causing errors."],
    ],
    commands: [["/podium", "Show the last match again"], ["/podium now", "Read the scoreboard that is open right now"], ["/podium record", "Your record: last matches, maps, bests"], ["/podium history · maps · best", "The same in chat"], ["/podium shelf", "Your trophy shelf"], ["/podium share · auto", "Post the podium to your group's chat, open it after every match on/off"]],
    faq: [["Does it work in world PvP?", "No, it needs a battleground scoreboard."], ["Why is a healer MVP?", "Because healing counts as much as damage. That is the point."], ["Does sharing post names to strangers?", "No. It only posts to the battleground or group chat; outside a group nothing is sent."]],
  },
  {
    slug: "recipepocket", name: "Recipe Pocket", color: "#7ad1ff", tag: "For crafters",
    short: "Recipe tooltips say which of your characters knows it, can learn it now, or needs more skill. Leaves the profession window alone.",
    title: "Recipe Pocket – which of your alts can learn this recipe? | WoW: Forever",
    lead: "Hover a recipe on the auction house or in a vendor's list: \"Known by: Bob. Can learn now: Ann. Can learn later: Me (140/150).\" Hover a crafted item: \"You can craft this: Bob (Blacksmithing).\"",
    why: "Players on the Forever forum asked for a simple recipe list, because most recipe addons \"try to change everything about your profession window\". Recipe Pocket changes nothing: it only adds a line or two to tooltips.",
    features: [
      ["Every character", "Open each character's profession window once; from then on every tooltip knows all of them."],
      ["Learn now or later", "Shows who can learn a recipe right now, and how many skill points the others still need."],
      ["Crafted items", "Items your characters can make get a \"You can craft this\" line."],
      ["Search", "/rp iron lists every known recipe with \"iron\" in it, across all your characters."],
    ],
    commands: [["/rp <text>", "Search known recipes on all your characters"], ["/rp chars", "Characters, professions and recipe counts"], ["/rp forget <name>", "Remove a deleted character"]],
    faq: [["Does it change the profession window?", "No. It reads the window when you open it and never touches it."], ["Does it share data with others?", "No, everything stays on your computer."]],
  },
  {
    slug: "mailroom", name: "Mailroom", color: "#c9a66b", tag: "For everyone",
    short: "Empty the mailbox in one click, ride out \"Internal mail error\", and get a receipt of what came in.",
    title: "Mailroom – open all mail with a receipt | WoW: Forever",
    lead: "One click on Collect all takes every gold and item from your mailbox, one at a time. Then a receipt: 12 auctions sold for 84g, 3 expired, 20g from Bob.",
    why: "The game's own Open All button stops at \"Internal mail error\", and Postal has no Forever version. Mailroom waits between steps, tries the same mail again after an error, and tells you what you actually got.",
    features: [
      ["One click", "Takes gold first, then items, oldest mail last, so nothing shifts under it."],
      ["Shrugs off errors", "\"Internal mail error\" means wait and retry, not stop. A mail that keeps failing is skipped."],
      ["A real receipt", "Auction sales with item names, expired and cancelled auctions, refunds, and gold per player."],
      ["Leaves the risky ones", "Never pays cash on delivery, never touches Blizzard mail, never deletes a letter."],
    ],
    commands: [["Collect all", "The button on your inbox (replaces the game's Open All)"], ["/mr", "The last receipt"], ["/mr go", "Start from the chat line"]],
    faq: [["What if my bags are full?", "It stops and tells you; click again after making room."], ["Is gold counted twice after an error?", "No, gold is only counted once the server hands it over."]],
  },
  {
    slug: "haul", name: "Haul", color: "#8fd18f", tag: "For gatherers",
    short: "What your gathering run is worth, live: nodes per hour and gold per hour, priced by Auctionator if you have it.",
    title: "Haul – gathering gold per hour and nodes per hour | WoW: Forever",
    lead: "Start picking herbs or mining and a small readout appears: 34 nodes, 41g, 96 nodes per hour, 115g per hour. When you stop, Haul saves the run and remembers your best zone.",
    why: "The minimap node finders stopped working on Forever when addons lost access to the minimap. Haul does not need it: it counts what actually lands in your bags.",
    features: [
      ["Live readout", "Nodes, gold, nodes per hour and gold per hour, updated as you loot."],
      ["Real prices", "Auctionator prices when it is installed, vendor prices otherwise."],
      ["Best zones", "Every run is saved; /haul best shows your best gold per hour in each zone."],
      ["Nothing to set up", "A run starts with the first herb, ore, skin or cloth and ends after ten quiet minutes."],
    ],
    commands: [["/haul", "This run, item by item"], ["/haul end", "End the run now"], ["/haul best", "Best gold per hour per zone"], ["/haul show · hide", "The readout"]],
    faq: [["Does it show where nodes are?", "No. Use GatherMate2 for that; Haul tells you whether the route was worth it."], ["Which items count?", "Trade goods: herbs, ore and stone, leather, cloth, meat and fish, elemental and enchanting materials."]],
  },
  {
    slug: "talkkeys", name: "Talk Keys", color: "#d0a0ff", tag: "For questing",
    short: "Talk to NPCs with the keyboard: Space accepts and continues, 1-9 pick, and rewards need a second press.",
    title: "Talk Keys – quest and gossip keys with a safe reward pick | WoW: Forever",
    lead: "Space accepts, continues and completes. 1 to 9 pick a line or a quest, and a small card next to the dialog shows which number does what. On the reward screen, the first press only picks: Space or the same number takes it.",
    why: "Keyboard quest addons on Forever take a reward the moment you press a number, with no way back. Talk Keys always asks twice, and the number card means you never have to guess.",
    features: [
      ["Space does the obvious", "Accept, Continue, Complete quest, or the only option an NPC has."],
      ["A number card", "Every quest and gossip line gets a number, shown right next to the window."],
      ["Safe rewards", "First press picks, second press takes. No more wrong rewards."],
      ["Stays out of the way", "Off in combat and while you type; Space still jumps when there is nothing to do."],
    ],
    commands: [["Space · 1-9", "In any NPC dialog"], ["/tk toggle", "Turn the keys on or off"], ["/tk card", "Hide the number card (keys keep working)"]],
    faq: [["Does it replace the quest window?", "No, the normal window stays; the card sits beside it."], ["Will Space stop jumping?", "Only while a dialog with something to accept is open."]],
  },
  {
    slug: "muster", name: "Muster", color: "#f2c14e", tag: "For raid leaders",
    short: "Pick-up raid builder: whisper-to-invite by role, a waitlist that fills freed spots, a live LFM line and an Onyxia amulet check.",
    title: "Muster – pick-up raid builder for Barrow Deeps, Hyjal and Onyxia | WoW: Forever",
    lead: "Players whisper you \"inv heal\" and Muster invites them into the right slot, answers with the live count, and puts everyone past the cap on a waitlist per role. When someone declines or leaves, the next in line gets the spot. Your LFM line always shows exactly what you still need.",
    why: "Forever's raids open with three sizes at once: 10, 20 and 40 players. Building a pick-up raid by hand means counting healers in chat, answering the same whisper fifty times and losing track of who already asked. Loot and readiness addons start once the raid exists; Muster is for the part before that.",
    features: [
      ["Whisper-to-invite by role", "\"inv heal\", \"+ resto\", \"prot warr lf raid\": it reads the role, invites when there is room and replies with the count. No role? It asks."],
      ["A waitlist that works", "Full roles go to a per-role waitlist with a place number. Declines, leavers and expired invites free the spot for the next in line automatically."],
      ["Live LFM line", "\"LFM Hyjal Summit 14/20, need 1 tank, 2 heal, 3 dps.\" Updated as people join; one click posts it to the channel you pick."],
      ["Forever templates", "The Barrow Deeps 10 (2/3/5), Hyjal Summit 20 (3/5/12), Onyxia's Lair 40 (4/10/26), plus your own custom comp."],
      ["Onyxia amulet check", "Asks every Muster user's bags for the Drakefire Amulet, whispers the rest once, and lists who has not confirmed."],
      ["Raid tools", "Arrange groups (one tank per group, healers spread), announce the comp, a block list, and a note when you have raided with someone before."],
    ],
    commands: [["/muster", "Open the window"], ["/muster start hyjal", "Start recruiting (barrow, hyjal, onyxia, custom)"], ["/muster comp 2 4 14", "Your own comp for the custom raid"], ["/muster ad SR 1", "Extra text at the end of the LFM line"], ["/muster channel World", "Where Post LFM goes"], ["/muster auto off", "Hold spots and invite by hand"], ["/muster block Name", "Ignore someone's whispers"]],
    faq: [["Does it post in channels by itself?", "No. The game only lets addons post in public channels on a click, so Post LFM is a button. Whisper replies and invites are automatic, and you can turn either off."], ["Do raiders need Muster?", "No. Only the leader needs it. Raiders with Muster answer the amulet check silently; everyone else gets one short whisper."], ["What if I am not the leader?", "An assistant can invite and arrange too. Without either, Muster holds spots and you invite with one click."]],
  },
  {
    slug: "watchers-ledger", name: "Watchers Ledger", color: "#7fb2e6", tag: "For Barrow Deeps groups",
    short: "The Barrow Deeps door: Watchers reputation with an honest ETA, the five Brooch shards, lockouts and a group board.",
    title: "Watchers Ledger – Barrow Deeps brooch shards and Watchers reputation | WoW: Forever",
    lead: "The last three bosses of The Barrow Deeps sit behind a sealed door. You need all five shards of the Brooch of the Wardens and enough reputation with The Watchers to reforge it. Watchers Ledger tracks both, for you, your alts and your whole group.",
    why: "Blizzard has not said which standing the brooch needs, how fast the reputation comes, or whether every raider needs it. So the addon does not guess: it measures your own gains, gives you an ETA you can trust, and shows the group exactly what is still missing.",
    features: [
      ["Reputation with an honest ETA", "Watchers standing, gains over the last 7 days and per Barrow Deeps run, and how many runs or weeks until the next standing and the door target."],
      ["Brooch shards", "Chillhowl, Dreadspinner, Tangleclaw, Sorrowful and Amethrax, in bags or bank, with the boss each one comes from. Matched by name too, so it keeps working if an ID changes."],
      ["Group board", "Which shards the group holds and who holds them, who is behind on reputation and by how much, and who is saved to a different lockout than the leader."],
      ["Owl Statuettes", "Counts your Unsullied Owl Statuettes, learns how much one turn-in gives, and tells you what your stack is worth."],
      ["Alts", "Standing, shards and Barrow Deeps lockout for every character in one list."],
      ["Tooltips", "Shards show \"you have 3/5, group 5/5\"; Watcher's Rings show how much reputation you still need."],
    ],
    commands: [["/ledger", "Open the window"], ["/ledger group", "The group board"], ["/ledger alts", "All your characters"], ["/ledger target revered", "Door target standing"], ["/ledger role tank", "Which Watcher's Ring to show"], ["/ledger report", "Post the group summary to party or raid"], ["/ledger sync", "Ask the group for fresh data"]],
    faq: [["Which standing opens the door?", "Nobody knows yet. The target starts at Honored and changes with one click; when a reforged brooch first shows up in your bags, the addon notes the standing you had."], ["Does everyone need the addon?", "No, but the group board only knows about players who have it. The others are listed so you can ask them."], ["Does it post in chat?", "Only when you use /ledger report or the Report button. Group data travels as hidden addon messages and waits until combat ends."]],
  },
  {
    slug: "slotwatch", name: "Slotwatch", color: "#e0b45c", tag: "For dungeon farmers",
    short: "The instance cap for you, your alts and your group: slots left this hour, when the next one frees up, and a safe reset button.",
    title: "Slotwatch – instance cap tracker: instances per hour and next free slot | WoW: Forever",
    lead: "\"You have entered too many instances recently.\" Slotwatch counts every new dungeon and raid instance, shows how many you have left this hour and exactly when the next slot frees up, and shows the same for everyone in your group before the leader resets.",
    why: "Players who farm dungeons or reset a lot hit the cap at the worst moment: at the door, with the whole group waiting. Other trackers only count your own instances. Slotwatch counts like the server does, shares the count with the group, and warns the leader before a reset strands someone.",
    features: [
      ["Your count, live", "Ten pips for the hourly cap, how many are used, and the clock time the next slot frees up. A warning when only a few are left."],
      ["Counts like the server", "Only a new instance counts. Loading screens, zoning back in and returning within 30 minutes do not; a reset, a new group leader or an expired instance do."],
      ["Account-wide", "Your alts share one count, just like the real cap."],
      ["Learns from the server", "When the game says \"too many instances\", you are marked as capped. If the addon counted fewer, it tells you honestly."],
      ["Group board", "Everyone with Slotwatch shares their count: the leader sees who is capped, for how long, and who has no addon."],
      ["Safe reset", "The Reset button warns first if someone could not enter a fresh instance, and resets only on a second click."],
    ],
    commands: [["/sw", "Open the window"], ["/sw status", "Your count and the next free slot"], ["/sw check", "Ask the group"], ["/sw post", "Post the group board to party or raid"], ["/sw reset", "Reset instances (leader, warns first)"], ["/sw cap 10", "Hourly cap"], ["/sw daycap 30", "Optional daily cap (0 = off)"], ["/sw add", "Count an instance by hand"]],
    faq: [["What is the cap on Forever?", "Most players and addons report 10 instances per hour per account, so that is the default. If it turns out different, change it with /sw cap."], ["Does the whole group need it?", "No. Your own count works alone. The group board only knows about players who have it; the rest are listed as \"no Slotwatch\"."], ["Does it post in chat?", "Only with /sw post or the Post button. Group data travels as hidden addon messages."]],
  },
  {
    slug: "pacekeeper", name: "Pacekeeper", color: "#8fd0ff", tag: "For raid leaders",
    short: "Raid night pace: the projected finish against your planned end, average time per boss, wipes and a shared break timer.",
    title: "Pacekeeper – raid night pace and break timer for raid leaders | WoW: Forever",
    lead: "Raid nights end at a fixed time; bosses do not. Pacekeeper tells the raid leader, at every kill, whether the raid will finish before the planned end, and by how much it is over. It counts bosses and wipes, leaves breaks out of the maths, and gives the whole raid a shared break timer.",
    why: "Raid history addons on Forever tell you how long last week took. Pacekeeper answers the question during the night: at this pace, do we finish by 23:00, or should we call it after the next boss?",
    features: [
      ["Projected finish", "After the first kill: the average time per boss, breaks left out, times the bosses still alive. Green \"on pace for 23:00\" or red \"25m over\"."],
      ["Planned end", "Set it once with /pace end 23:30. Times after midnight work too."],
      ["Boss count", "From the game's lockout info when it has it, learned from your clears, or set by hand. Onyxia is known."],
      ["Kills and wipes", "Every boss with its kill time, fight length and wipes, from encounter events. The combat log is never read."],
      ["Shared break timer", "One click posts \"Break 5 min, back at 21:35\" and starts a countdown for everyone with Pacekeeper, with a one-minute warning. A pull ends the break early."],
      ["History", "The last raid nights with kills, wipes and length; nights start and end by themselves."],
    ],
    commands: [["/pace", "Open the window"], ["/pace end 23:30", "Planned end of the raid"], ["/pace bosses 8", "Boss count, if the game does not know it"], ["/pace break 5", "Start a shared break"], ["/pace post", "Post the pace line to raid chat"], ["/pace history", "The last raid nights"]],
    faq: [["Does everyone need it?", "No. The leader alone gets the projection. Raiders with Pacekeeper also see the break countdown."], ["How accurate is the projection?", "It assumes the remaining bosses take as long as the ones you killed, so treat it as a guide, especially after the first boss."], ["Does it post in chat?", "Only the Break button, /pace break and /pace post."]],
  },
  {
    slug: "phasebook", name: "Phasebook", color: "#c79bff", tag: "For raiders",
    short: "Boss timers you build yourself: mark a mechanic with a key during the pull, and from the third pull Phasebook shows when it comes next.",
    title: "Phasebook – learn boss timers from your own pulls | WoW: Forever",
    lead: "Forever's raids opened with brand-new bosses, and boss mods have no timers for them. Raids rebuild each fight by hand in a shared note after every wipe. Phasebook turns that note into timers: press a key when a mechanic happens, and after a few pulls it knows when it comes first and how often it repeats.",
    why: "Boss-mod timers need encounter data that Forever's new bosses do not have. Phasebook ships no boss data at all: it only times what you and your raid mark, and always says how many pulls a timer is based on.",
    features: [
      ["Mark with a key", "Up to 8 bindable mark keys and a small button bar, each with your own label per boss, like Roots or Adds. A mark stores the seconds since the pull started."],
      ["Learned timings", "For every label: when it first comes and how often it repeats, as a median with the spread and the number of pulls. Fewer than 3 pulls says not enough data yet."],
      ["Timer bars", "From the next pull, plain bars count down to each learned mechanic, with the spread shown, like Roots ~45s ±6. Marking again re-syncs that bar."],
      ["Pulls and notes", "Every pull with kill or wipe, length and date, plus a note per boss for your raid's plan."],
      ["Share with the raid", "The leader or an assistant can send a boss's timeline to the group out of combat. Nobody's data changes until they click Accept."],
      ["Text export", "Copy a boss's timeline as a text string and import it elsewhere, for a Discord post or another character."],
    ],
    commands: [["/phasebook", "Open the window (also /phase if free)"], ["/phasebook mark 1", "Mark slot 1 (for macros)"], ["/phasebook label 1 Roots", "Name a mark slot for this boss"], ["/phasebook share", "Share this boss with the group"], ["/phasebook export", "Copy this boss as text"], ["/phasebook import", "Paste a shared timeline"]],
    faq: [["Does it read the combat log?", "No. Combat values are hidden on Forever, and Phasebook never reads the combat log, health, casts or auras. It only times your own key presses from the start of the pull."], ["How accurate are the timers?", "As good as the marks. The median keeps one late press from spoiling the rest, and every bar shows its spread. Random-timed mechanics will show a wide spread."], ["Does everyone need it?", "No. One player can mark and share. Raiders without it see nothing."], ["Does it post in chat?", "Never. Shares travel as hidden addon messages."]],
  },
  {
    slug: "doorcheck", name: "Doorcheck", color: "#f0743a", tag: "For raid leaders",
    short: "Who in the group can enter tonight's raid: Drakefire Amulet in the bags for Onyxia, level 60, repairs and bag space, and a reminder when your amulet is in the bank.",
    title: "Doorcheck – Drakefire Amulet and raid entry check for your group | WoW: Forever",
    lead: "Forty people at the Onyxia portal, and one of them left the Drakefire Amulet in the bank. Onyxia's Lair only lets you in with the amulet in your bags, and every Forever raid needs level 60. Doorcheck asks the whole group before you walk there, and tells the raid leader who is ready, who has to visit the bank and who cannot come in.",
    why: "The game only tells you at the portal, one player at a time. Doorcheck asks everyone at once while you are still in town, and reminds the player whose amulet is in the bank before anyone has to wait.",
    features: [
      ["Group check", "One click asks everyone with Doorcheck where their Drakefire Amulet is and their level. Problems come first: amulet in the bank, no amulet, under level 60, offline, no addon."],
      ["Pick the raid", "Onyxia's Lair (amulet and level 60), Hyjal Summit and The Barrow Deeps (level 60). Members follow the leader's choice."],
      ["Bank reminder", "When the leader checks Onyxia and your amulet is in the bank, a warning shows on your screen. Opening the bank in a group reminds you too, once a day."],
      ["Your characters", "Every character you log in is remembered: amulet in the bags, in the bank, attuned without it, or not attuned."],
      ["Repairs and bag space", "New in 0.2: the board also flags who is under 30% durability on an item and who has fewer than 4 free bag slots, before the first pull."],
      ["Post to group", "One line for the raid, like \"Onyxia: 37/40 ready. Amulet in the bank: Bob\". Only when you click it."],
    ],
    commands: [["/dc", "Open the window"], ["/dc check", "Ask the group (or /dc check hyjal)"], ["/dc post", "Post the result to group chat"], ["/dc alts", "Your characters and their amulets"], ["/dc raid ony", "Pick the raid: ony, hyjal, barrow"], ["/dc bankwarn off", "Turn off the bank reminder"]],
    faq: [["Does everyone need it?", "The leader sees levels for everyone. The amulet is only known for players who have Doorcheck."], ["Does it post in chat?", "Only /dc post and the Post button. Checks travel as hidden addon messages."], ["What if Forever changes the amulet?", "Doorcheck looks for item 16309 and the final attunement quests from the original game. If Forever changes them, tell us and we will update it."]],
  },
  {
    slug: "trainwise", name: "Trainwise", color: "#9fd36b", tag: "For levelers",
    short: "Learns your class trainer's list from the game and tells you at every level up what is new at your trainer and what it costs.",
    title: "Trainwise – what to train at every level up, with cost | WoW: Forever",
    lead: "You hit a new level in the middle of a zone. Is there anything worth the trip back, and can you afford it? Forever reworked spell ranks, so lists from the original game are no longer reliable. Trainwise reads your own class trainer's list from the game and tells you at every level up what is new and what it costs.",
    why: "Trainer-reminder addons ship a spell list from the original game. On Forever, with reworked ranks and levels, that list is wrong. Trainwise ships no list: it reads yours from the trainer, so it is right for Forever as it is today and after every patch.",
    features: [
      ["Learns from the game", "The first trainer visit reads the whole list, spells for later levels included, with level and cost."],
      ["Level-up message", "\"Level 12: new at your trainer: Conjure Water (Rank 3), Fireball (Rank 5) (33s).\" Plus what is still waiting in total."],
      ["Train now", "What you can learn and the total cost, red when you are short of gold."],
      ["Coming up", "The next levels with something new, and how much to save to train everything through a level."],
      ["Your characters", "Which of your characters have training waiting, and the cost."],
      ["Keeps itself correct", "Learned spells are crossed off; every trainer visit refreshes the list."],
    ],
    commands: [["/tw", "Open the window"], ["/tw list", "What you can train now"], ["/tw next", "The next levels with new spells"], ["/tw save 30", "Cost of everything through level 30"], ["/tw alts", "Training waiting on your characters"], ["/tw notify off", "Turn off level-up messages"]],
    faq: [["Why do I need to visit a trainer first?", "Trainwise has no built-in spell list. One visit is enough; after that it knows what comes at every level."], ["Does it touch my trainer filters?", "It turns on the unavailable and used filters for a moment to read the full list, then puts yours back."], ["Professions?", "Not yet: this is for class spells."]],
  },
  {
    slug: "secondwind", name: "Second Wind", folder: "SecondWind", color: "#8fe3d0", tag: "For levelers",
    short: "Spirit healer or corpse run? Which items would break, how long the sickness lasts at your level, and how far your corpse is.",
    title: "Second Wind – spirit healer or corpse run, with your gear in mind | WoW: Forever",
    lead: "You are a ghost at the graveyard. Is the run back worth it, or do you take the spirit healer? The spirit healer costs durability on every item and gives resurrection sickness, but the game does not tell you what that means for your gear. Second Wind shows it, the moment you release.",
    why: "Graveyard addons show where you will end up and how far the run is. Second Wind adds the other side of the choice: exactly which of your items would break or turn red, and how long the sickness would last at your level.",
    features: [
      ["Your gear, item by item", "Which equipped items would break or turn red from the durability loss, and your durability before and after."],
      ["Sickness at your level", "None up to level 10, one minute per level above 10, ten minutes from level 20."],
      ["Corpse distance", "Yards to your body and a rough run time."],
      ["Plain advice", "\"Run back\" when something would break or the run is short; \"The spirit healer is faster\" when it is very long and nothing breaks."],
      ["Card at the spirit healer", "Shows next to the dialog. Second Wind never clicks anything for you."],
      ["Statistics", "Deaths, corpse runs and spirit healer uses."],
    ],
    commands: [["/wind", "Show the card"], ["/wind check", "The comparison in chat"], ["/wind stats", "Deaths, runs and spirit healers"], ["/wind announce off", "No message on release"]],
    faq: [["Does it accept the spirit healer for me?", "No. It only shows the numbers; you click."], ["Are the rules right for Forever?", "It uses the original game's rules: 25% durability and up to 10 minutes of sickness. If Forever changes them, tell us."]],
  },
  {
    slug: "dingdiary", name: "Ding Diary", folder: "DingDiary", color: "#ffc857", tag: "For levelers",
    short: "A short story of every level: time, quest and kill XP, deaths, gold, zones and dungeons, as a card at every level up.",
    title: "Ding Diary – a card with the story of every level | WoW: Forever",
    lead: "Ding! But what was that level like? Ding Diary keeps a page for the level you are on: how long it took, how much XP came from quests and how much from everything else, deaths, gold, zones and dungeons. At every level up you get the page as a card, and your fastest and slowest levels are marked.",
    why: "Level timers tell you how long a level took. Ding Diary tells you what the level was: where you spent it, how you earned the XP, how often you died, and whether it was your fastest yet.",
    features: [
      ["A card at every level up", "Time, quest vs kill XP, quests turned in, deaths, gold, zones and dungeons."],
      ["Records", "After a few levels the card tells you when this was your fastest or slowest level so far."],
      ["Your levels at a glance", "Every recorded level with a time bar, quests and deaths."],
      ["Level so far", "/diary now shows the page you are writing."],
      ["Share on click", "One line to your group, or your guild when you are not in a group."],
      ["Honest", "Levels gained while the addon was off are marked as partly recorded."],
    ],
    commands: [["/diary", "Open the diary"], ["/diary now", "The level you are on so far"], ["/diary last", "The card of your last level"], ["/diary share", "Post one line to group or guild"], ["/diary card off", "No card at level up"]],
    faq: [["Does it post when I level?", "No. The card is only for you; /diary share posts when you ask."], ["What counts as played time?", "Time logged in with Ding Diary on, counted every 30 seconds."]],
  },
  {
    slug: "questscribe", name: "Questscribe", color: "#c9a0ff", tag: "For guide writers",
    short: "Write down a quest chain while you play it: NPC, zone, coordinates and level for every quest, exported as a clean step list.",
    title: "Questscribe – record quest chains and export a step list | WoW: Forever",
    lead: "Forever reworked many zones, and old quest guides are often wrong about who gives what and where. Questscribe records every quest you accept and turn in: the NPC, the zone, the coordinates and your level. Name a chain, play it, and copy a clean step list out of the game.",
    why: "Attunement chains on Forever, like Onyxia's, are not confirmed yet. Questscribe turns one playthrough into a step list anyone can check, instead of guesses copied from the original game.",
    features: [
      ["Records as you play", "Quest ID, title, NPC, zone and subzone, coordinates and your level, for every accept and turn-in."],
      ["Named chains", "/scribe start Onyxia attunement, play it across sessions, /scribe stop."],
      ["Clean export", "One step per quest, start and turn-in merged, as a Markdown list in a copy box."],
      ["Recent quests", "The last 400 quests are kept even without a chain."],
      ["Experience per minute", "Each quest is timed from accepting to turning in; /scribe fast ranks quests near your level by experience per minute."],
    ],
    commands: [["/scribe", "Open the window"], ["/scribe start <name>", "Start recording a chain"], ["/scribe stop", "Stop recording"], ["/scribe export [name]", "Copy box with the step list"], ["/scribe chains", "Your recorded chains"], ["/scribe fast", "Quests by experience per minute"]],
    faq: [["Does it send my data anywhere?", "No. The export is text you copy yourself."], ["Can I help the Forever Almanac?", "Yes: record an attunement chain and send the export; it helps confirm the steps."]],
  },
  {
    slug: "questmates", name: "Questmates", color: "#7fd4ff", tag: "For groups",
    short: "Who in the group has which quest, who finished it and who is missing it, with one-click sharing. No quest database.",
    title: "Questmates – compare quest logs in your group and share what is missing | WoW: Forever",
    lead: "\"Does everyone have the Deadmines quests?\" Five people open their quest logs and read them out. Questmates compares the group's quest logs for you: every quest with who has it, who has finished it and who is missing it, and one click shares your quests with the members who lack them.",
    why: "Dungeon quest addons on Forever check a built-in list of dungeon quests. Questmates compares the logs themselves, so it works for every quest, including Forever's reworked ones, and needs no updates when quests change.",
    features: [
      ["Group quest board", "Every quest in the group with who has it, who finished it and who is missing it."],
      ["One-click sharing", "Share every quest you can share with the members who are missing it."],
      ["No quest database", "Dungeon, world, class or reworked quests: it compares the logs, so it never goes out of date."],
      ["Stays current", "Your log is sent again when it changes, at most every 5 seconds, never in combat."],
      ["Honest about gaps", "Members without Questmates are listed."],
    ],
    commands: [["/qm", "Open the board"], ["/qm check", "Ask the group"], ["/qm share", "Share what others are missing"], ["/qm auto off", "Do not send your log on changes"]],
    faq: [["Does everyone need it?", "Everyone whose quests you want to see. Members without it are listed."], ["Does it post in chat?", "No. Logs travel as hidden addon messages to your party or raid."]],
  },
  {
    slug: "vendorwise", name: "Vendorwise", color: "#9be37a", tag: "For everyone",
    short: "Where can I buy this? Remembers every merchant you visit, with prices, limited stock and location, and shows who sells an item in its tooltip.",
    title: "Vendorwise – which merchant sells this item, learned from the game | WoW: Forever",
    lead: "You need Mild Spices, a stack of arrows or a recipe you saw once. Which merchant had it? Vendorwise remembers every merchant you open, with prices, limited stock and where they stand, and shows who sells an item right in its tooltip.",
    why: "Vendor databases come from the original game, and on Forever's reworked zones they are often wrong. Vendorwise ships no list: it shows only what you actually saw, account-wide, and keeps it current every time you visit.",
    features: [
      ["Learns as you shop", "Price, stack size, limited stock, special currency, and the merchant's place and coordinates."],
      ["Tooltip", "\"Sold by:\" with up to three merchants, cheapest per item first."],
      ["Search", "/vw spices lists matching items with the cheapest merchant and two more."],
      ["Up to date", "Revisiting a merchant replaces their list; old items disappear and prices update."],
      ["Account-wide", "What one character saw, all your characters know."],
    ],
    commands: [["/vw <item>", "Who sells it"], ["/vw stats", "How many merchants are known"], ["/vw tooltip off", "Hide tooltip lines"], ["/vw forget", "Clear everything"]],
    faq: [["Why does it not know a merchant?", "It only knows merchants you have opened since installing it."], ["Does it share data?", "No. Everything stays in your own saved variables."]],
  },
  {
    slug: "lootlore", name: "Lootlore", color: "#e0a060", tag: "For everyone",
    short: "Your own drop rates: which creatures dropped an item for you and how often, in the tooltip, and which ones are worth farming.",
    title: "Lootlore – your own drop rates, learned from your loot | WoW: Forever",
    lead: "Which mob drops the Red Linen Bandana, and how often? Lootlore counts every corpse you loot and every item it held, and shows it in the tooltip: \"Defias Thug 33% (2/6)\".",
    why: "Drop rate databases come from the original game, and Forever reworked items, zones and loot tables. Lootlore ships no data: the numbers are yours, from Forever as it is, and they get better the more you play.",
    features: [
      ["Counts honestly", "Each corpse once, each item once per corpse, also with area loot. Fishing and chests are left out."],
      ["Tooltip", "\"Dropped for you by:\" with up to three creatures, best drop rate first, with the counts behind it."],
      ["Look up a creature", "/ll defias thug lists everything it dropped for you, by rate."],
      ["Look up an item", "/ll bandana shows who dropped it and how often."],
      ["Worth farming", "Coins and the vendor value of the items, per corpse; /ll best ranks the creatures you looted most."],
      ["Account-wide", "Every character adds to the same numbers."],
    ],
    commands: [["/ll <creature>", "What it dropped for you"], ["/ll <item>", "Who dropped it"], ["/ll best [zone]", "What is worth farming"], ["/ll stats", "How much is recorded"], ["/ll tooltip off", "Hide tooltip lines"], ["/ll forget", "Clear the counts"]],
    faq: [["Why only a few kills?", "It only knows what you looted since installing it. Small numbers are shown with the counts so you can judge them."], ["Does it share data?", "No. Everything stays in your own saved variables."]],
  },
  {
    slug: "rarelore", name: "Rarelore", color: "#c080ff", tag: "For everyone",
    short: "Rare creatures learned from the game: an alert when one shows up, where and when you saw it, and respawn times measured from kills.",
    title: "Rarelore – rare spawn alerts and respawn times, learned from the game | WoW: Forever",
    lead: "A silver dragon on a nameplate, and you almost missed it. Rarelore notices every rare and rare elite you see, alerts you, remembers where and when, and measures how long it takes to come back.",
    why: "Rare scanners use a list of rares from the original game, and Forever reworked its zones. Rarelore ships no list: it learns the rares you meet on Forever, and seeing one dead and then alive again gives a real respawn time.",
    features: [
      ["Alert", "A chat line and a sound when a rare appears on a nameplate, as a target or under the mouse. Only you see it."],
      ["Where and when", "Zone and coordinates of the last ten sightings, account-wide; /rare <name> pins the last spot on the map."],
      ["Respawn times", "Killed, then seen alive again: Rarelore measures it and says when to expect the next one."],
      ["Tooltip", "Rare units show how often you saw them and when they are due."],
      ["Zone list", "/rare zone lists the rares known where you stand."],
    ],
    commands: [["/rare", "Rares you have seen, latest first"], ["/rare <name>", "Details and last sightings"], ["/rare zone", "Rares in this zone"], ["/rare alert off", "No alerts"], ["/rare sound off", "Alerts without sound"], ["/rare pin off", "No map pins"], ["/rare forget <name|all>", "Forget"]],
    faq: [["Does it scan for rares I cannot see?", "No. It only notices what the game shows you: nameplates, your target and your mouseover."], ["Does it tell others?", "No. Alerts are only for you; nothing is sent anywhere."]],
  },
  {
    slug: "townlore", name: "Townlore", color: "#8fd0ff", tag: "For everyone",
    short: "Where is the nearest repair, bank, flight master or mailbox? Learned from the services you use, with a direction and a map pin.",
    title: "Townlore – nearest repair, bank, flight master and mailbox, learned from the game | WoW: Forever",
    lead: "Your gear is red and the town is new to you. /town repair names the nearest repair merchant you have used in this zone, says which way to go and pins it on the map.",
    why: "Townsfolk markers in other addons come from the original game's data, and Forever reworked its towns and zones. Townlore ships no data: it remembers the services you actually used, where you stood when you used them.",
    features: [
      ["Ten services", "Repair, merchant, bank, flight master, mailbox, auction house, stable master, class and profession trainer, innkeeper."],
      ["Nearest first", "/town repair: the closest one in your zone, with a compass direction and a second choice."],
      ["Map pin", "Sets the game's own map waypoint on it, where the game allows."],
      ["Zone overview", "/town lists the nearest of each known service around you."],
      ["Account-wide", "What one character found, all your characters know."],
    ],
    commands: [["/town", "What is known nearby"], ["/town repair", "Nearest repair (also bank, flight, mail, ah, inn, stable, trainer, prof, vendor)"], ["/town pin off", "No map pins"], ["/town forget", "Clear everything"]],
    faq: [["Why does it not know my town?", "It learns a service when you use it, so the first visit is up to you."], ["Does it share data?", "No. Everything stays in your own saved variables."]],
  },
  {
    slug: "repwise", name: "Repwise", color: "#7fe0a0", tag: "For everyone",
    short: "What gives reputation and how many more kills or quests to Honored? Learned from your own reputation gains.",
    title: "Repwise – kills and quests left to the next reputation standing | WoW: Forever",
    lead: "400 to Honored. Is that 80 more Defias Pillagers, or two quests? Repwise remembers what gave you reputation and how much, and works out the rest.",
    why: "The reputation bar says how far you are, not what gets you there, and old reputation guides list values from the original game. Repwise learns the real gains on Forever from your own kills and turn-ins.",
    features: [
      ["Credits the source", "Each gain goes to the quest you just turned in or the creature you just killed."],
      ["How many more", "/rep stormwind: every source with its average gain and how many are left to the next standing."],
      ["Overview", "/rep lists the factions you gained with, with the best source for each."],
      ["Any language", "Reads the game's own reputation message, so it works in every client language."],
      ["Account-wide", "What one character learned, all your characters know."],
    ],
    commands: [["/rep", "Factions and the best source"], ["/rep <faction>", "Sources and how many are left"], ["/rep forget", "Clear everything"]],
    faq: [["Why is a gain listed as Other?", "Nothing was turned in or killed just before it, for example a reputation item or a group kill without a target."], ["Does it share data?", "No. Everything stays in your own saved variables."]],
  },
  {
    slug: "craftlore", name: "Craftlore", color: "#d9a066", tag: "For everyone",
    short: "Chance of a skill point per recipe at your skill, measured from your own crafting. /craft ranks your recipes.",
    title: "Craftlore – profession skill-up chance per recipe, learned from your crafting | WoW: Forever",
    lead: "Yellow recipe, green recipe: how many crafts per point, really? Craftlore records every craft with your skill at that moment and every point it gave, and ranks your recipes by their chance near your skill.",
    why: "Recipe colors and leveling guides are estimates from the original game, and Forever reworked recipes. Craftlore measures the real chance from your own crafts, so you spend materials where the points are.",
    features: [
      ["Measures each craft", "Recipe, your skill at that moment, and whether a point followed."],
      ["Ranking", "/craft: your recipes by chance of a point within five levels of your skill, with crafts per point."],
      ["Recipe history", "/craft linen bandage: crafts and points by skill level, and where the last point came."],
      ["Any language", "Reads the game's own skill-up message, so it works in every client language."],
      ["Account-wide", "All your crafters add to the same numbers."],
    ],
    commands: [["/craft", "Best recipes near your skill"], ["/craft <recipe>", "Its history by skill level"], ["/craft forget", "Clear everything"]],
    faq: [["Does it count using a bandage?", "No. Only casts while a profession window is open count as crafts."], ["Enchanting?", "Yes, from 0.2: the enchanting window is tracked too."]],
  },
  {
    slug: "grindwise", name: "Grindwise", color: "#b0e05a", tag: "For everyone",
    short: "Which creature gives the most experience per minute at your level? Measured from your own kills, with kills left to level.",
    title: "Grindwise – best experience per minute, measured from your kills | WoW: Forever",
    lead: "The gnolls die fast, the champions give more. Which is better? Grindwise measures experience per kill and how long each fight takes, and ranks the creatures by experience per minute at your level.",
    why: "Kills-to-level counters only use your last kill and ignore how long fights take. Grindwise keeps real numbers per creature and per level, so you can pick the camp that levels you fastest.",
    features: [
      ["Per kill and per minute", "Experience from the game's own kill message, fight time from targeting to death."],
      ["Ranking", "/grind: creatures by experience per minute at your level, with kills left to level."],
      ["Per level", "Numbers are kept for each of your levels; right after a ding the previous level is used."],
      ["Any language", "Reads the game's own message, so it works in every client language."],
      ["Account-wide", "All your characters add to the same numbers."],
    ],
    commands: [["/grind", "Best creatures at your level"], ["/grind <creature>", "Its numbers"], ["/grind forget", "Clear everything"]],
    faq: [["Why no per minute for some?", "Creatures you killed without targeting them (area damage) have experience but no fight time."], ["Does it post anything?", "No. It only reads and prints to your own chat frame when you ask."]],
  },
  {
    slug: "dustbag", name: "Dustbag", color: "#c8b48a", tag: "For everyone",
    short: "What has been sitting in your bags untouched for days, with its vendor value. Sells only dusty grays, only when you ask.",
    title: "Dustbag – find what has been sitting in your bags for days | WoW: Forever",
    lead: "Your bags are full again. Of what? Dustbag knows when you last touched each item, and /dusty lists what has been sitting there for a week, with what a vendor would pay for it.",
    why: "Junk sellers decide by quality or by rules you write. Dustbag looks at something they do not: time. What you have not used in a week is usually what you can let go, and you decide.",
    features: [
      ["Knows the age", "An item counts as touched whenever its count in your bags changes."],
      ["Dusty list", "/dusty: items untouched for 7 days (or /dusty 3), oldest first, with vendor value."],
      ["Careful selling", "/dusty sell at a merchant sells only dusty gray items, only when you type it, never in combat."],
      ["Keep list", "/dusty keep hearthstone: never list it again."],
      ["Per character", "Each character's bags are tracked on their own."],
    ],
    commands: [["/dusty", "Untouched items"], ["/dusty 3", "Untouched for 3+ days"], ["/dusty sell", "Sell dusty grays at a merchant"], ["/dusty keep <item>", "Never list it"], ["/dusty days <n>", "Default age"]],
    faq: [["Why is nothing listed?", "Ages start when you install it, so the first items show up after a week (or use /dusty 1)."], ["Will it sell my good items?", "No. Only poor (gray) items are sold, and only when you type /dusty sell."]],
  },
  {
    slug: "burnbook", name: "Burnbook", color: "#ff8a4c", tag: "For raiders",
    short: "What your raid nights really cost in flasks, elixirs, food, potions and ammo: per night, per boss and per week, with the buffs lost to deaths and the farming hours the next raid takes.",
    title: "Burnbook – the consumables bill of your raid nights | WoW: Forever",
    lead: "Forever's new raids eat consumables, and every death takes your elixirs with it. Raiders guess whether a night cost 150 or 500 gold. Burnbook counts what you actually use, prices it, and tells you how many hours of your own farming the next raid takes.",
    why: "Auction house addons price what you sell or craft, not what you burn. Burnbook watches your own bags during raids and dungeons, keeps a night-by-night bill, and is honest when it has no price: unknown is never counted as zero.",
    features: [
      ["Counts what you use", "Flasks, elixirs, food, potions, runes, oils, stones and ammo. A drop in your bags counts only when nothing else explains it: no vendor, mail, bank, trade or auction window, no split or delete."],
      ["Raid nights", "Each night with its instance and, during a boss fight, the boss. A /reload or reconnect carries on."],
      ["Death tax", "Elixir and food buffs that fell off when you died, priced as lost to deaths. If your buffs could not be read, that death says unknown."],
      ["Prices with source and age", "Auctionator if installed, then the prices you saw yourself at the auction house, then your own. Every total says how many uses had no price."],
      ["Night, week and boss", "Tonight, this raid week and your last nights: total, lost to deaths, top items and a per-boss split."],
      ["Plan line", "You carry 6 of your usual 9; the shortfall costs about 13g; at your own gold per hour that is about 12 minutes of farming."],
    ],
    commands: [["/burnbook", "Open the window (also /burn if free)"], ["/burn report", "Tonight's bill in your own chat window"], ["/burn price <item> <gold>", "Set your own price"], ["/burn add <item>", "Track another item"], ["/burn end", "End tonight's night now"], ["/burn outside on", "Also count use outside instances"]],
    faq: [["Does it scan the auction house?", "No. It only reads results the auction house is already showing you. It never searches, bids, buys or posts."], ["Does it read the combat log?", "No. It watches your own bags and your own buffs, nothing else."], ["Does it post in chat?", "Never, and it never compares raiders."], ["How exact is it?", "When it is unsure whether a drop was use, it does not count it, so it may undercount slightly. Nights are priced at today's prices."]],
  },
  {
    slug: "supplywise", name: "Supplywise", color: "#e0c070", tag: "For everyone",
    short: "How long will your arrows, food, water and reagents last? Learns your rate per hour of play and warns you out of combat.",
    title: "Supplywise – how many hours your arrows, water and reagents last | WoW: Forever",
    lead: "250 arrows sounds like a lot until they run out halfway through the camp. Supplywise learns how fast you use each supply and tells you how many hours of play your stock lasts.",
    why: "Ammo and reagent counters show how many you have, not how long that is. Supplywise measures your own rate per hour of play, so you know before you leave town whether to buy more.",
    features: [
      ["Learns your rate", "A count going down counts as use, unless a merchant, mailbox, bank, trade or auction window is open."],
      ["Hours left", "/supply: every supply you use, with your rate per hour and how long it lasts."],
      ["Warning", "Out of combat, once per session, when something will run out within the hour."],
      ["Real play time", "Long pauses do not count, so the rate is per hour of actually playing."],
      ["Per character", "A hunter and a mage use different things; each character has its own numbers."],
    ],
    commands: [["/supply", "How long your supplies last"], ["/supply warn off", "No warnings"], ["/supply forget <item|all>", "Stop tracking"]],
    faq: [["Why is my item not listed?", "It is listed after a couple of uses and 15 minutes of play since the first one."], ["Does it buy anything?", "No. It only tells you; buying is up to you."]],
  },
  {
    slug: "pathwise", name: "Pathwise", color: "#80c0e0", tag: "For everyone",
    short: "How long does it take to get there? Learns travel times between places on foot and mounted, and finds the quickest known route.",
    title: "Pathwise – travel times and quickest routes, learned from your travel | WoW: Forever",
    lead: "Is Sentinel Hill five minutes away or fifteen? Pathwise remembers how long each stretch between places took you, on foot and mounted, and adds up the quickest known route from where you stand.",
    why: "Flight timers measure flights; nobody tells you how long a walk is. Forever reworked its zones, so Pathwise learns travel times from your own journeys instead of shipping a map.",
    features: [
      ["Learns every stretch", "Time from entering one place to entering the next, on foot or mounted."],
      ["Quickest route", "/path sentinel hill: the fastest known way from here, with the places on the way and an estimate."],
      ["Honest numbers", "Hearthstones, portals, flights, ghost runs and loading screens are left out."],
      ["Both modes", "Only walked a stretch? Mounted time is estimated from it, and the other way round."],
      ["Account-wide", "Every character's travels add to the same map of times."],
    ],
    commands: [["/path <place>", "Quickest known route from here"], ["/path places", "Known places in this zone"], ["/path forget", "Clear everything"]],
    faq: [["Why no route?", "A route needs stretches you have travelled; the more you explore, the more it knows."], ["Does it draw on the map?", "No, it prints the route and the time in your chat frame."]],
  },
  {
    slug: "pugbook", name: "Pugbook", color: "#9fd0a0", tag: "For everyone",
    short: "Have I grouped with this player before? Remembers groups and instances per player, with your own notes; tells only you when someone you met joins.",
    title: "Pugbook – remember the players you grouped with | WoW: Forever",
    lead: "That name looks familiar. Was it the great tank from Deadmines or the one who left after the first wipe? Pugbook remembers everyone you group with, where you went together and the note you wrote.",
    why: "Forever runs on pick-up groups. Player-note addons only know what you type in; Pugbook records the groups and instances by itself, so the history is there even if you never wrote a word.",
    features: [
      ["Automatic history", "Every group you are in is counted for each member, with the dungeons and raids you entered together."],
      ["Your notes", "/pugbook note tankadin great tank: your own words, shown with the history."],
      ["Met before", "When someone you know joins, one line in your chat, only for you, never in combat."],
      ["Tooltip", "Player tooltips show how often you grouped and where you went last."],
      ["Account-wide", "Every character shares the same book."],
    ],
    commands: [["/pugbook", "Recent players"], ["/pugbook <name>", "History"], ["/pugbook note <name> <text>", "Your note"], ["/pugbook greet off", "No join messages"], ["/pugbook forget <name>", "Remove a player"]],
    faq: [["Does anyone see my notes?", "No. Notes and history stay in your own saved variables; nothing is sent."], ["Does it count world groups?", "Yes, every group counts; only dungeons and raids are listed as places."]],
  },
  {
    slug: "rollbook", name: "Rollbook", color: "#d0a0ff", tag: "For everyone",
    short: "Who won what in this run? Keeps the group's loot rolls per run and per player, from the game's own messages.",
    title: "Rollbook – who won what in your group, run by run | WoW: Forever",
    lead: "Third blue for the same rogue, or does it just feel that way? Rollbook writes down every item won by roll in your group, run by run, so you can check instead of guess.",
    why: "This client keeps no loot history, and in pick-up groups memories differ. Rollbook reads the game's own roll messages, so it works in every client language and needs nobody else to install it.",
    features: [
      ["Live roll panel", "New in 0.2: one card per item being rolled on, with who picked Need, Greed or Pass, their rolls, who is still choosing, a countdown and the winner. Shown in dungeons and raids; it never rolls or posts."],
      ["Every roll win", "Uncommon and better items won by roll, with the winner, kept per run."],
      ["This run", "/won lists the current run by player, most items first."],
      ["Player history", "/won healz: everything that player won while you were in the group."],
      ["Share on request", "/won share posts a one-line count to your group, only when you type it."],
      ["Runs", "A run is an instance visit, or a group outdoors; a long break starts a new one."],
    ],
    commands: [["/won", "This run by player"], ["/won <name>", "What they won with you"], ["/won runs", "Recent runs"], ["/won share", "Post this run's counts"], ["/won clear", "Clear everything"]],
    faq: [["Does everyone need it?", "No. It reads the loot messages your own game shows."], ["Does it post by itself?", "Never. Only /won share sends a line, to your party or raid."]],
  },
  {
    slug: "packwise", name: "Packwise", color: "#e08080", tag: "For levelers",
    short: "How many come along when you pull this one? Learns pull sizes from your own fights and shows them on tooltips.",
    title: "Packwise – how many enemies come with each pull | WoW: Forever",
    lead: "One thug, or three? Packwise remembers how many enemies joined each time you pulled a creature, and puts the answer on its tooltip before you pull again.",
    why: "Most leveling deaths are an extra add or two, and Forever's reworked camps don't always pull the way you remember. Packwise learns each creature's pull size from your own fights, so the tooltip tells you before you find out the hard way.",
    features: [
      ["Learns from your fights", "When combat starts it counts, for four seconds, the enemies on nameplates fighting you, your pet or your party."],
      ["Tooltip", "\"Pulls usually 2 (1-3)\" on the enemy tooltip; three or more in red."],
      ["This zone", "/pack lists the creatures with the biggest pulls in your zone."],
      ["Lookup", "/pack thug shows the pulls of a creature by name."],
      ["Keeps up", "The last 12 pulls of each creature count, so changed camps update themselves."],
    ],
    commands: [["/pack", "Biggest pulls in this zone"], ["/pack <creature>", "Its pulls"], ["/pack tooltip off", "No tooltip line"], ["/pack forget", "Forget everything"]],
    faq: [["Why do I need nameplates?", "Adds are counted from enemy nameplates; turn them on with V."], ["Does it print in combat?", "No. It only counts during the fight; text appears only when you type /pack."]],
  },
  {
    slug: "breather", name: "Breather", color: "#80d0c0", tag: "For levelers",
    short: "How much of your play time goes to resting between fights? Fighting, recovering and other time per session.",
    title: "Breather – fighting vs resting time while you level | WoW: Forever",
    lead: "Fighting, or sitting and drinking? Breather sorts every second of play into fighting, recovering and everything else, so you can see where your leveling time really goes.",
    why: "Downtime is the hidden cost of leveling: eating and drinking can take a quarter of your evening without you noticing. Breather measures it, session by session, so you can see whether better food, bandages, a new talent or smaller pulls actually helped.",
    features: [
      ["Three kinds of time", "Fighting, recovering (standing still below full health or mana) and everything else."],
      ["This session", "/breather shows the split, your fights and the average rest after each fight."],
      ["History", "Your last 10 sessions with their level, to compare before and after a change."],
      ["One session per level", "A level up saves the session and starts a new one; /breather reset does it by hand."],
      ["A hint, on request", "If a quarter of your time goes to resting, /breather says so."],
    ],
    commands: [["/breather", "This session"], ["/breather history", "Last sessions"], ["/breather reset", "Start a new session"]],
    faq: [["Does AFK count as resting?", "No. AFK, loading screens and time as a ghost are left out."], ["Does it print anything by itself?", "No. Text appears only when you type a command."]],
  },
  {
    slug: "catchbook", name: "Catchbook", color: "#60b0f0", tag: "For fishers",
    short: "What bites where? Your fishing catches per zone, with percentages and the best zone on item tooltips.",
    title: "Catchbook – fishing catch tables per zone | WoW: Forever",
    lead: "Which lake actually gives the fish you need? Catchbook writes down every catch you loot while fishing, zone by zone, and turns it into a catch table.",
    why: "Fishing tables online are for the original zones, and Forever changed a lot of them. Catchbook learns from your own catches, so the percentages match the game you play.",
    features: [
      ["Every catch", "Each fishing loot is counted for your zone, with everything that came up."],
      ["This zone", "/catch shows the zone's catch table, most common first."],
      ["Where to fish", "/catch mackerel lists the zones where you caught it, best rate first."],
      ["Tooltip", "Item tooltips show the best zone you know for that catch."],
      ["Zones", "/catch zones lists every zone you fished in."],
    ],
    commands: [["/catch", "This zone's catches"], ["/catch <item>", "Where it bites best"], ["/catch zones", "Zones you fished"], ["/catch tooltip off", "No tooltip line"], ["/catch forget", "Forget everything"]],
    faq: [["Does it count normal loot?", "No. Only loot the game marks as fishing loot."], ["Is it shared between characters?", "Yes, all characters add to the same book."]],
  },
  {
    slug: "roomwise", name: "Roomwise", color: "#c0a060", tag: "For levelers",
    short: "Bags full? Warns out of combat when space runs low and lists the stacks worth the least, so you know what to drop.",
    title: "Roomwise – full bags: what to drop first | WoW: Forever",
    lead: "Two free slots and a pile of loot on the ground? Roomwise warns you before your bags fill up and lists the stacks worth the least, so you can decide in seconds.",
    why: "Small bags are part of leveling, and the choice of what to drop always comes at the worst moment. Roomwise works out the vendor value of every stack for you and only speaks out of combat.",
    features: [
      ["Low-space warning", "One line when you reach 3 free slots or fewer, with your cheapest stack; never in combat."],
      ["Cheapest stacks", "/room lists the stacks worth the least at a vendor, price times stack size."],
      ["Left out", "Quest items, items without a vendor price and special bags like quivers."],
      ["Keep list", "/room keep <item> hides an item from the list for good."],
      ["Only advice", "Roomwise never deletes or sells anything."],
    ],
    commands: [["/room", "Free slots and cheapest stacks"], ["/room warn <n|off>", "When to warn"], ["/room keep <item>", "Never list it"], ["/room unkeep <item>", "List it again"]],
    faq: [["Does it delete items?", "No. It only tells you what is worth the least."], ["Does it warn during a fight?", "No. The warning waits until combat ends."]],
  },
  {
    slug: "logkeeper", name: "Logkeeper", color: "#d0c080", tag: "For levelers",
    short: "Keep the quest log tidy: which quests turned gray at your level up, which are ready to turn in, and how full the log is.",
    title: "Logkeeper – gray quests and a tidy quest log | WoW: Forever",
    lead: "Twenty quests and half of them gray? Logkeeper tells you which quests stopped being worth your time when you level up, and gives you a quick overview of your log.",
    why: "The quest log is small, and while you level it fills up with quests you outgrew. The game only shows it as a color in a long list. Logkeeper says it once, right when it happens, out of combat.",
    features: [
      ["Turned gray", "After each level up, one line lists the quests that just went gray."],
      ["Overview", "/qlog shows the log size, gray quests, quests ready to turn in and group quests, with zones."],
      ["Nearly full", "One line when the log is two quests from full."],
      ["Your call", "Logkeeper never abandons a quest; it only tells you."],
    ],
    commands: [["/qlog", "Log overview"], ["/qlog notify off", "No messages"]],
    faq: [["How does it decide what is gray?", "It uses the game's usual rule for quests far enough below your level."], ["Does it abandon quests?", "No, never. That stays your decision."]],
  },
  {
    slug: "selfcheck", name: "Selfcheck", color: "#a0c0ff", tag: "For everyone",
    short: "Did you forget your own buffs? One line out of combat when a self-buff you know is missing. Never casts for you.",
    title: "Selfcheck – reminder for missing self-buffs | WoW: Forever",
    lead: "Pulled with no armor up again? Selfcheck reminds you, out of combat, when a self-buff you know is missing, in one short line.",
    why: "After a death, a long flight or a break, it is easy to forget Arcane Intellect, Inner Fire or an aspect. Big buff addons are made for raid leaders; Selfcheck only looks at you and stays quiet the rest of the time.",
    features: [
      ["Your class, your spells", "Only buffs your class can cast and you have learned: armors, Intellect, Fortitude, Inner Fire, Mark, aspects, blessings and more."],
      ["Any source counts", "Fortitude from another priest is fine."],
      ["Never in the way", "Nothing in combat, when dead, mounted or flying; each buff at most every five minutes."],
      ["Skip what you don't use", "/selfcheck skip thorns."],
      ["Every language", "Buff names come from your own game."],
    ],
    commands: [["/selfcheck", "Check now"], ["/selfcheck off", "No reminders"], ["/selfcheck skip <buff>", "Ignore a buff"], ["/selfcheck unskip <buff>", "Remind again"]],
    faq: [["Does it cast the buff?", "No. It only tells you what is missing."], ["Which classes?", "Mage, priest, druid, warlock, shaman, hunter and paladin. Warriors and rogues have no lasting self-buffs to check."]],
  },
  {
    slug: "edgewise", name: "Edgewise", color: "#d0d0e0", tag: "For levelers",
    short: "Is your weapon skill behind? One line out of combat when the weapon you hold is 15+ points behind, and /edge for all skills.",
    title: "Edgewise – low weapon skill warning | WoW: Forever",
    lead: "New bow, and suddenly you miss everything? A weapon type you rarely used starts far below its maximum skill. Edgewise tells you when that is the case.",
    why: "A low weapon skill quietly costs you hits, and the game only shows it deep in the skill panel. Edgewise says it once, right after the fight, and shows your progress while you train the weapon up.",
    features: [
      ["One warning", "When a weapon you hold is 15+ points behind, one line out of combat; again only after your next level."],
      ["All weapon skills", "/edge lists them, furthest behind first, with the ones you hold marked."],
      ["Progress", "Points gained this session and per hour."],
      ["Every language", "Skill names come from the game itself."],
    ],
    commands: [["/edge", "Your weapon skills"], ["/edge warn off", "No warnings"]],
    faq: [["Does it work on the Forever client?", "Yes. Since 0.1.2 it reads the skill list through C_SkillInfo, the way the Forever client gives it to addons (0.1.1 wrongly said it could not)."], ["Why does it show nothing?", "Keep the Weapon Skills section of the skill panel expanded."], ["Does it print in combat?", "No, only after the fight."]],
  },
  {
    slug: "cooldowner", name: "Cooldowner", color: "#b0e0a0", tag: "For crafters",
    short: "Which crafting cooldowns are ready, on all your characters? Mooncloth, transmutes and more, with a note at login.",
    title: "Cooldowner – crafting cooldowns on all your characters | WoW: Forever",
    lead: "Was the Mooncloth on your alt ready yesterday, or today? Cooldowner remembers the crafting cooldowns of all your characters and tells you when you log in which ones are ready.",
    why: "Daily crafting cooldowns are steady gold, but only if you remember them on every character. Cooldowner learns them from your profession windows, with no setup.",
    features: [
      ["Learns by itself", "Opening a profession window stores every recipe with a cooldown and when it is ready."],
      ["At login", "One line with the cooldowns ready on any character; never in combat."],
      ["Everything at once", "/cds lists all cooldowns, ready ones first, with time left and character."],
      ["Tidy up", "/cds forget <character|recipe> removes old entries."],
    ],
    commands: [["/cds", "All cooldowns"], ["/cds login off", "No login line"], ["/cds forget <name>", "Remove a character or recipe"]],
    faq: [["Why is my alt missing?", "Open that character's profession window once."], ["Which recipes?", "Any recipe that showed a cooldown in its profession window."]],
  },
  {
    slug: "backlog", name: "Backlog", color: "#ff80ff", tag: "For everyone",
    short: "Whispers you missed while AFK or in combat: one line when you are back, and /backlog to read them.",
    title: "Backlog – whispers you missed while AFK or in combat | WoW: Forever",
    lead: "Someone asked you something while you were making tea, and the chat moved on? Backlog keeps the whispers that arrive while you are AFK or in combat and tells you about them when you are back.",
    why: "Whispers scroll away fast, and the person who asked for a group or a trade never gets an answer. Backlog makes sure you see them, without changing your chat.",
    features: [
      ["Put aside", "Whispers that arrive while you are AFK or in combat are saved."],
      ["When you are back", "One line with how many whispers came in and from whom."],
      ["Read them", "/backlog shows the unread ones with the time; /backlog all the last 20."],
      ["Private", "Nothing is answered or sent; whispers stay on your computer."],
    ],
    commands: [["/backlog", "Unread whispers"], ["/backlog all", "The last 20"], ["/backlog clear", "Delete all"], ["/backlog notify off", "No back message"]],
    faq: [["Does it auto-reply?", "No. It never sends anything."], ["Does it change my chat?", "No. Whispers still show in chat as usual."]],
  },
  {
    slug: "hearthbook", name: "Hearthbook", color: "#ffc070", tag: "For alt players",
    short: "Where is each of your characters bound, and when is their hearthstone ready? /hs lists them all.",
    title: "Hearthbook – hearthstone binds and cooldowns on all characters | WoW: Forever",
    lead: "Is your alchemist still bound to Booty Bay? Hearthbook remembers every character's bind location and hearthstone cooldown, so you can plan before you log over.",
    why: "With a few alts it is easy to forget who is bound where, and an hour-long hearthstone cooldown in the wrong place costs a long run. Hearthbook keeps it in one short list.",
    features: [
      ["Every character", "Bind location and hearthstone readiness, updated as you play."],
      ["One list", "/hs shows all characters, the current one first."],
      ["Tooltip", "The Hearthstone tooltip shows when it is ready."],
      ["At the innkeeper", "One line if you are already bound to that inn."],
    ],
    commands: [["/hs", "All characters"], ["/hs forget <character>", "Remove a character"]],
    faq: [["Why is my alt missing?", "Log in once with that character while Hearthbook is enabled."], ["Is anything shared?", "No. It stays in your own saved variables."]],
  },
  {
    slug: "goldflow", name: "Goldflow", color: "#ffd700", tag: "For everyone",
    short: "Where does your money come from, and where does it go? Loot, quests, vendors, repairs, training and flights per session and per day.",
    title: "Goldflow – income and spending by source | WoW: Forever",
    lead: "Two hours of questing, and somehow poorer? Goldflow sorts every change of your money by what you were doing, so you can see what pays and what costs.",
    why: "Repairs, training and flights add up quietly while leveling. Goldflow shows the split per session and per day, with gold per hour, without any setup.",
    features: [
      ["By source", "Loot, quests, vendor, repairs, training, flights, mail, auction house and trades."],
      ["This session", "/gf shows income, spending, net and gold per hour, with a line per source."],
      ["Today", "/gf today shows the whole day on this character."],
      ["Quiet", "Nothing is printed unless you ask."],
    ],
    commands: [["/gf", "This session"], ["/gf today", "Today"], ["/gf reset", "New session"]],
    faq: [["How does it know the source?", "From the window you have open when the money changes: vendor, trainer, flight map, mailbox, auction house, trade, loot or quest reward."], ["Is it shared between characters?", "No, each character has its own day."]],
  },
  {
    slug: "flightbook", name: "Flightbook", color: "#90c0ff", tag: "For everyone",
    short: "How long is this flight? Flight times learned from your own flights, on the flight map and at take-off.",
    title: "Flightbook – flight times on the flight map | WoW: Forever",
    lead: "Enough time to make tea, or not? Flightbook times every flight you take and shows the time on the flight map and when you take off.",
    why: "The flight map never says how long a route takes. Flightbook learns it from your own flights, so the times fit Forever's map exactly.",
    features: [
      ["Learns from your flights", "Each flight timed from take-off to landing; the last three of a route are averaged."],
      ["Flight map", "Hovering a destination you flew to shows the flight time."],
      ["At take-off", "One line with the flight time and when you land."],
      ["From here", "/fly lists known flights from your flight master, shortest first."],
    ],
    commands: [["/fly", "Known flights from here"], ["/fly announce off", "No take-off line"], ["/fly forget", "Forget all flights"]],
    faq: [["Why no time on a route?", "Fly it once; times are learned from your own flights."], ["Does a loading screen break it?", "Flights with a loading screen in between are not stored."]],
  },
  {
    slug: "restock", name: "Restock", color: "#80e0c0", tag: "For everyone",
    short: "A shopping list for vendors: set how many arrows, reagents or food you want, see what is missing at a vendor, buy it with /restock buy.",
    title: "Restock – a vendor shopping list for arrows, reagents and food | WoW: Forever",
    lead: "Out of arrows in the middle of Stranglethorn? Restock keeps a shopping list per character and tells you at the vendor what you are short of.",
    why: "Restocking is easy to forget and tedious to click. Restock remembers your targets and buys exactly what is missing, but only when you ask.",
    features: [
      ["Your list", "/restock add Rough Arrow 400: arrows, reagents, food, water, anything a vendor sells."],
      ["At the vendor", "One line with what this vendor has that you are short of, and the cost."],
      ["Buy on request", "/restock buy buys exactly what is missing, never more than you can afford."],
      ["Check", "/restock list shows what you carry against your targets."],
    ],
    commands: [["/restock add <item> <count>", "Add a target"], ["/restock remove <item>", "Remove it"], ["/restock list", "Your list"], ["/restock buy", "Buy what is missing"]],
    faq: [["Does it buy by itself?", "No. Only when you type /restock buy with a vendor open."], ["Is the list shared?", "No, each character has its own."]],
  },
  {
    slug: "wearwise", name: "Wearwise", color: "#d09060", tag: "For everyone",
    short: "How long until your gear breaks? Durability warnings out of combat, the repair cost, and play time left at your wear rate.",
    title: "Wearwise – durability, repair cost and time left | WoW: Forever",
    lead: "The little armor figure turned red again? Wearwise tells you which item is wearing out, what the repair will cost, and roughly how much play time you have left.",
    why: "Broken gear in the middle of a dungeon is avoidable. The game only shows a colored figure; Wearwise gives you numbers and two timely warnings, out of combat.",
    features: [
      ["Two warnings", "One line out of combat below 30%, again below 10%; reset after a repair."],
      ["Worn items", "/wear lists worn items with their repair cost and the total."],
      ["Time left", "From your wear rate, roughly how much play time is left before something breaks."],
    ],
    commands: [["/wear", "Worn items, cost and time left"], ["/wear warn off", "No warnings"]],
    faq: [["How does it estimate time left?", "It measures how fast your most worn item loses durability during play; repairs and breaks are left out."], ["Does it warn in combat?", "No, only after the fight."]],
  },
  {
    slug: "petwise", name: "Petwise", color: "#c0a070", tag: "For hunters",
    short: "Is my pet happy, and what does it eat? Happiness warnings out of combat, and the foods each pet accepts.",
    title: "Petwise – hunter pet happiness and foods | WoW: Forever",
    lead: "Your pet's happiness slips and you only notice when it deals less damage. Petwise tells you when it drops, out of combat, and remembers which foods each pet accepts.",
    why: "An unhappy pet hits softer and can run away. The happiness icon is easy to miss, and every pet has its own diet; Petwise watches both for you.",
    features: [
      ["Happiness warnings", "One line out of combat when your pet drops to content, again when it becomes unhappy."],
      ["Learns foods", "When happiness rises after you feed it, the food is remembered for that pet."],
      ["What's in your bags", "/petwise lists the accepted foods you carry, with counts."],
    ],
    commands: [["/petwise", "Happiness and foods in your bags"], ["/petwise warn off", "No warnings"], ["/petwise forget", "Forget learned foods"]],
    faq: [["Does it feed my pet?", "No. You feed it as usual; Petwise only remembers what worked."], ["Does it warn in combat?", "No, only after the fight."]],
  },
  {
    slug: "altwise", name: "Altwise", color: "#9fd0ff", tag: "For everyone",
    short: "How rested are my alts? All your characters with level, money, where you left them, and the rested XP they have built up.",
    title: "Altwise – your alts and their rested XP | WoW: Forever",
    lead: "Which alt should you play tonight? Altwise lists all your characters with their level, money, where you left them, and the rested XP each one has built up since you last played it.",
    why: "Rested XP doubles your kill XP, but the game only shows it for the character you are on. Altwise remembers every character and works out how rested each one is now, so you pick the one with a full bar.",
    features: [
      ["All characters", "/alts lists everyone, highest level first, in class colors, with money and zone."],
      ["Rested XP now", "Estimated from time logged out: 5% of a level per 8 hours in an inn, a quarter outside, up to 150%."],
      ["When it's full", "How long until the bar is full, and a note if a character was left outside an inn."],
    ],
    commands: [["/alts", "All characters and their rested XP"], ["/alts forget Name-Realm", "Remove a character"]],
    faq: [["Why is a character missing?", "It appears after you log in with it once while Altwise is installed."], ["How exact is the estimate?", "It uses the game's rest rules from the moment you logged out; it is usually within a few percent."]],
  },
  {
    slug: "coatwise", name: "Coatwise", color: "#80ff80", tag: "For rogues and melee",
    short: "Is my poison, oil or sharpening stone about to wear off? A small on-screen tracker per weapon, a note out of combat before it runs out, and what's in your bags.",
    title: "Coatwise – poison, oil and sharpening stone timers | WoW: Forever",
    lead: "Your poison wore off halfway through the pull? Coatwise watches the temporary enchants on your weapons, shows them in a small on-screen tracker, and tells you, out of combat, before they run out.",
    why: "Poisons, oils and stones last 30 minutes and the only sign they are gone is a tiny buff icon on the weapon. Coatwise gives you a heads-up between fights, when you can still reapply.",
    features: [
      ["On-screen tracker", "One bar per coated weapon: icon, time left and charges; yellow when it runs low, red once it wore off. Clicks pass through it."],
      ["Before it wears off", "One line out of combat under 3 minutes left, or at 5 charges."],
      ["When it's gone", "One line when a coating wore off; after the fight if it happened in combat."],
      ["What you carry", "Every warning and /coat list the poisons, oils and stones in your bags."],
    ],
    commands: [["/coat", "Both hands and coatings in your bags"], ["/coat unlock", "Drag the tracker, then /coat lock"], ["/coat show always", "Tracker even without a coating (auto, off)"], ["/coat warn off", "No warnings"]],
    faq: [["Does it apply poisons for me?", "No. It only reads the enchant timers and tells you."], ["Doesn't the built-in Cooldown Manager do this?", "It does not track weapon coatings such as poisons; Coatwise does."], ["Is it only for rogues?", "No: wizard and mana oils, sharpening stones and weightstones work too."]],
  },
  {
    slug: "stashbook", name: "Stashbook", color: "#e0b060", tag: "For everyone",
    short: "Which of my characters has this item? Item tooltips show the counts in every character's bags and bank; /stash searches them.",
    title: "Stashbook – item counts across your alts and bank | WoW: Forever",
    lead: "Is the Wool Cloth on your bank alt, or did you sell it? Stashbook remembers the bags and bank of every character and shows the counts right on the item tooltip.",
    why: "With a few alts and a bank each, finding where you put something means logging in and out. Stashbook keeps track for you, so the answer is on the tooltip.",
    features: [
      ["Tooltip counts", "How many each character on this realm holds, with the bank part and the total."],
      ["Search", "/stash <item name> or a shift-clicked link lists who holds it."],
      ["Bank remembered", "Counted each time you open it, known on every other character."],
    ],
    commands: [["/stash Linen", "Who holds items matching \"Linen\""], ["/stash tooltip off", "No tooltip line"], ["/stash forget Name", "Remove a character"]],
    faq: [["Why is my alt missing?", "Log in with it once; open its bank once so the bank is known too."], ["Does it count the mailbox?", "No, only bags and bank."]],
  },
  {
    slug: "mailclock", name: "Mailclock", color: "#a0c8ff", tag: "For everyone",
    short: "Is mail about to expire on one of my characters? A note at login when items or gold are about to be lost, and every mailbox at a glance.",
    title: "Mailclock – expiring mail on your alts | WoW: Forever",
    lead: "Auction gold or crafted items sitting in an alt's mailbox? Mail lasts 30 days, and you only see it on that character. Mailclock remembers every mailbox and warns you at login.",
    why: "Mail with items or gold is lost or sent back when it expires, and an alt you rarely play never tells you. Mailclock keeps an eye on every character's mailbox for you.",
    features: [
      ["Login note", "One line when any character has items or gold expiring within 3 days."],
      ["Every mailbox", "/mailclock lists each character's letters, attachments and first expiry."],
      ["Private", "Only expiry times and attachments are stored; no senders or subjects."],
    ],
    commands: [["/mailclock", "Every character's mailbox"], ["/mailclock login off", "No login note"]],
    faq: [["Why is a character missing?", "Open a mailbox with it once."], ["Does it take the mail for me?", "No. It only tells you; take the mail yourself, or use Mailroom."]],
  },
  {
    slug: "runlog", name: "Runlog", color: "#d08060", tag: "For dungeon runners",
    short: "How long did that dungeon take, and was it worth it? Every run timed with XP per hour, money and deaths.",
    title: "Runlog – dungeon run times and XP per hour | WoW: Forever",
    lead: "Deadmines again, or Wailing Caverns? Runlog times every dungeon run with the experience, money and deaths, so you can see which one pays off at your level.",
    why: "Dungeons are the best and the slowest XP in the game. Knowing how long a run really takes and what it gives turns a guess into a choice.",
    features: [
      ["Every run timed", "From zoning in; a corpse run or repair within 30 minutes continues the run."],
      ["One line when you leave", "Time, XP and XP per hour, money, deaths."],
      ["Compare dungeons", "/runs stats: average time, XP per hour and money per run, per dungeon."],
    ],
    commands: [["/runs", "Current and recent runs"], ["/runs stats", "Per dungeon averages"], ["/runs announce off", "No line when leaving"]],
    faq: [["Does dying split the run?", "No. Leave and come back within 30 minutes and it is the same run."], ["Does it count raids?", "Yes, raids are timed the same way."]],
  },
  {
    slug: "skillcap", name: "Skillcap", color: "#e0c080", tag: "For crafters",
    short: "Is my profession about to hit its cap? A note before 75, 150 and 225, with the rank to learn next and the level it needs.",
    title: "Skillcap – profession cap reminders | WoW: Forever",
    lead: "Crafted ten more bolts and got no skill-up? Professions stop at 75, 150 and 225 until you learn the next rank. Skillcap tells you before you get there.",
    why: "Materials crafted at the cap are wasted points, and the next rank often needs a trip, a level or a book. A short heads-up saves both.",
    features: [
      ["Before the cap", "One line out of combat 5 points before 75, 150 or 225."],
      ["At the cap", "One line when you reach it: no more points until you train."],
      ["What to learn", "The next rank and its level; for Cooking, First Aid and Fishing the book or quest."],
    ],
    commands: [["/skillcap", "All professions and their caps"], ["/skillcap warn off", "No warnings"]],
    faq: [["Does it work for secondary skills?", "Yes: Cooking, First Aid and Fishing, with the book or quest they need."], ["Will it nag me at login?", "No, only changes while you play are announced."]],
  },
  {
    slug: "rewardwise", name: "Rewardwise", color: "#ffd060", tag: "For levelers",
    short: "Which quest reward is worth the most? The vendor price of each choice on its button, the best one marked.",
    title: "Rewardwise – quest reward vendor prices | WoW: Forever",
    lead: "None of the three rewards is for your class? Take the one that sells for the most. Rewardwise shows the vendor price of each choice and marks the most valuable one.",
    why: "While leveling, many quest rewards are not upgrades, and the difference in sell price adds up over hundreds of quests. The game does not show it; Rewardwise does.",
    features: [
      ["Prices on the buttons", "Each choice shows its vendor price, times the stack size."],
      ["Best value marked", "The most valuable choice gets a gold $ mark."],
      ["One line in chat", "All choices with prices; not printed in combat."],
    ],
    commands: [["/reward line off", "No chat line"], ["/reward tags off", "No prices on the buttons"]],
    faq: [["Does it pick the reward?", "No, you still choose. It only shows prices."], ["What about upgrades?", "It shows sell value only; if a reward is an upgrade for you, take that one."]],
  },
  {
    slug: "boonwise", name: "Boonwise", color: "#f0f0a0", tag: "For buffers",
    short: "Who in my group is missing my buff? For priests, druids, mages and paladins: one command lists who needs it.",
    title: "Boonwise – who is missing your class buff | WoW: Forever",
    lead: "Who did you forget to buff after that wipe? For priests, druids, mages and paladins: /boon lists who in your group is missing your class buff, and whose buff runs out soon.",
    why: "Checking five or forty buff bars by hand is slow, and the one person you missed is usually the tank. One command gives you the list.",
    features: [
      ["Missing", "Group members in range without your Fortitude, Mark of the Wild, Arcane Intellect or blessing."],
      ["Running out", "Those whose buff ends within 3 minutes."],
      ["Smart about it", "Intellect only for mana users; group versions count; dead and out of range listed apart."],
    ],
    commands: [["/boon", "Who needs your buff"]],
    faq: [["Does it cast the buff?", "No. It only tells you who needs it."], ["Paladin blessings?", "Any blessing from you counts; blessings from other paladins do not."]],
  },
  {
    slug: "pointwise", name: "Pointwise", color: "#60d0a0", tag: "For levelers",
    short: "Unspent talent points? A reminder out of combat, and saved builds that tell you what to fill after a respec.",
    title: "Pointwise – unspent talent points and saved builds | WoW: Forever",
    lead: "Leveled three times and forgot your talents? Pointwise reminds you, out of combat. And when you respec, it tells you which talents to fill to get your saved build back.",
    why: "An unspent point is lost power until you notice it, and rebuilding a spec from memory after a respec is fiddly. Both take seconds with Pointwise.",
    features: [
      ["Reminder", "One line out of combat after a level up and at login when points are unspent."],
      ["Trees at a glance", "/points: points per tree and unspent."],
      ["Saved builds", "/points save, then /points next lists the missing talents, top tier first."],
    ],
    commands: [["/points", "Points per tree"], ["/points save pve", "Save the current build"], ["/points next pve", "What to fill to match it"]],
    faq: [["Do saved builds work on Forever?", "Yes, since 0.2.0: Pointwise reads your talents through C_Traits, the talent system the Forever client uses. If it finds nothing, open the talent window (N) once and try again."], ["Does it spend points for me?", "No. It only reminds you and lists what to fill."], ["Can I plan a build I don't have yet?", "Save it on a character that has it; builds are stored per character for now."]],
  },
  {
    slug: "rankwise", name: "Rankwise", color: "#b0a0ff", tag: "For levelers",
    short: "Still casting an old spell rank? Rankwise finds the buttons that use a lower rank than you know, and fixes them on command.",
    title: "Rankwise – update old spell ranks on your action bars | WoW: Forever",
    lead: "Trained Fireball rank 4, still casting rank 3? When you learn a new rank, the buttons on your bars keep the old one. Rankwise tells you, and fixes them when you ask.",
    why: "It is easy to train a new rank and keep pressing the old one for days. Rankwise checks every button after each visit to the trainer.",
    features: [
      ["One line after training", "Out of combat: which buttons use a lower rank than you know."],
      ["Fix on command", "/ranks fix puts the highest rank in the same slots; never in combat."],
      ["Keep low ranks", "/ranks keep <spell> leaves a down-ranked spell alone."],
    ],
    commands: [["/ranks", "Buttons with old ranks"], ["/ranks fix", "Update them"], ["/ranks keep Heal", "Leave a spell at its rank"]],
    faq: [["Does it change my bars by itself?", "No. Only /ranks fix changes buttons, and only out of combat."], ["What about macros?", "Macros and items are not touched; only spell buttons."]],
  },
  {
    slug: "friendwise", name: "Friendwise", color: "#80d0ff", tag: "For everyone",
    short: "When did I last see my friends online? Last seen, level and zone for every friend, and a note when one levels up.",
    title: "Friendwise – friends last seen online and level-ups | WoW: Forever",
    lead: "Is your old dungeon buddy still playing? The friend list only shows who is online right now. Friendwise remembers when you last saw each friend, at what level and where.",
    why: "Friend lists fill up with names you never see again. Knowing who was on yesterday and who has not logged in for a month helps you find a group and tidy the list.",
    features: [
      ["Last seen", "/fw: offline friends with when you last saw them, level and zone."],
      ["Level-ups", "One line out of combat when a friend gains a level."],
      ["Who's on", "Online friends listed first."],
    ],
    commands: [["/fw", "Friends and last seen"], ["/fw levels off", "No level-up lines"]],
    faq: [["How does it know when someone was online?", "From your friend list while you are online; it cannot see times when you were not playing."], ["Does it message my friends?", "No. Nothing is sent."]],
  },
  {
    slug: "spotwise", name: "Spotwise", color: "#70e0b0", tag: "For everyone",
    short: "Where am I, and where was that spot? Coordinates under the minimap and saved spots with distance and direction.",
    title: "Spotwise – coordinates and saved map spots | WoW: Forever",
    lead: "Found a rich herb node, a rare spawn or a quest item? Save the spot and find your way back. Spotwise shows your coordinates and remembers the places you mark.",
    why: "The game shows no coordinates, and guides and players talk in them all the time. Saving a spot with a note beats trying to remember which hill it was.",
    features: [
      ["Coordinates", "Your map coordinates under the minimap."],
      ["Saved spots", "/spot add <note>; /spot lists spots in your zone with yards and compass direction."],
      ["Share on command", "/spot party <n> posts a spot to your group, only when you type it."],
    ],
    commands: [["/spot add Peacebloom", "Save where you stand"], ["/spot", "Spots in this zone"], ["/spot party 2", "Post spot #2 to your group"]],
    faq: [["Does it work in dungeons?", "No, instances have no coordinates."], ["Does it post anything by itself?", "No, only /spot party or /spot say send a message."]],
  },
  {
    slug: "savewise", name: "Savewise", color: "#ffe080", tag: "For everyone",
    short: "How far am I from my mount money? A gold goal with progress, hours of play left at your earning rate, and a note when you get there.",
    title: "Savewise – gold goal for your mount | WoW: Forever",
    lead: "Saving up for your mount or that expensive recipe? Set a goal and Savewise shows how far you are and roughly how many hours of play are left.",
    why: "Saving for the level 40 mount is a long haul. Seeing the percentage and an honest time estimate keeps you going and stops you from spending the gold on the way.",
    features: [
      ["A goal", "/goal 90g Riding and mount sets the amount and a name."],
      ["Progress", "Money, percent, what is left, and hours of play at your earning rate."],
      ["Reached", "One line out of combat when you get there."],
    ],
    commands: [["/goal 90g Mount", "Set a goal"], ["/goal", "Progress"], ["/goal clear", "Remove the goal"]],
    faq: [["How is the time estimated?", "From how much your money grew per hour of play, after half an hour of tracking."], ["Does spending count?", "Yes, spending lowers the rate, so the estimate stays honest."]],
  },
  {
    slug: "openwise", name: "Openwise", color: "#d0a0ff", tag: "For everyone",
    short: "What is still unopened in my bags? A note when a clam, satchel or bag of loot arrives, and /open opens them one by one.",
    title: "Openwise – open clams, satchels and loot bags | WoW: Forever",
    lead: "That clam from Westfall is still in your bag? Clams, satchels and bags of loot from quests sit around for weeks. Openwise reminds you and opens them when you ask.",
    why: "Unopened containers take bag space and hide loot you could sell or use. A reminder and a one-key opener fix both.",
    features: [
      ["New to open", "One line out of combat when an openable item lands in your bags."],
      ["Open on command", "/open opens the next one; put it in a macro on a key."],
      ["Safe", "Locked boxes are skipped; refuses while a vendor, bank, trade, mail or auction window is open."],
    ],
    commands: [["/open", "Open the next item"], ["/open list", "What is unopened"], ["/open notify off", "No notes"]],
    faq: [["Does it open things by itself?", "No, only when you type /open (or press your macro)."], ["Lockboxes?", "Locked boxes are skipped; open them once a rogue has unlocked them."]],
  },
  {
    slug: "zonewise", name: "Zonewise", color: "#a0e070", tag: "For levelers",
    short: "Is this zone right for my level? A note when a zone is too dangerous or too low, and the zones that fit.",
    title: "Zonewise – zone level ranges and where to level | WoW: Forever",
    lead: "Wandered into Stranglethorn at level 22? Zonewise tells you when a zone is too dangerous or gives little experience at your level, and lists the zones that fit.",
    why: "New players often quest in a zone that is far too hard or long past its use. Knowing the ranges saves deaths and wasted hours.",
    features: [
      ["Zone note", "One line out of combat when a zone is far above or below your level."],
      ["Where to go", "/zones lists outdoor zones for your level, without the other faction's home zones."],
      ["Plan ahead", "/zones 35 shows the zones for any level."],
    ],
    commands: [["/zones", "Zones for your level"], ["/zones 35", "Zones for level 35"], ["/zones notify off", "No zone notes"]],
    faq: [["Where do the ranges come from?", "The classic outdoor zone ranges; if Forever changed a zone, treat them as a guide."], ["Does it nag at level 60?", "No, low-zone notes are off at max level."]],
  },
  {
    slug: "ilvlwise", name: "Ilvlwise", color: "#a0c0e0", tag: "For everyone",
    short: "What item level is this, and is it better than what I wear? Item level on tooltips with a comparison, and your average.",
    title: "Ilvlwise – item level on tooltips | WoW: Forever",
    lead: "Two green helmets, which one is better? The classic client shows no item level. Ilvlwise adds it to item tooltips and compares it with what you wear.",
    why: "Item level is the quickest rough measure of how strong an item is, and the game hides it. One extra tooltip line makes loot and quest reward choices faster.",
    features: [
      ["On the tooltip", "Item level 34 (+6 vs equipped), in green or red."],
      ["Fair comparisons", "Rings and trinkets against the weaker of your two; empty slots shown."],
      ["Your gear", "/ilvl: average item level and your three weakest slots."],
    ],
    commands: [["/ilvl", "Average item level and weakest slots"], ["/ilvl tooltip off", "No tooltip line"]],
    faq: [["Is higher item level always better?", "No, it is a rough guide; stats that suit your class matter more."], ["Does it work for weapons?", "Yes; one-hand and two-hand weapons are compared with your main hand."]],
  },
  {
    slug: "shardwise", name: "Shardwise", color: "#b070ff", tag: "For warlocks",
    short: "How many soul shards do I have? A note out of combat when they run low or there is no room for new ones.",
    title: "Shardwise – soul shard reminders for warlocks | WoW: Forever",
    lead: "Out of shards right when you need a summon or a healthstone? For warlocks: Shardwise tells you, out of combat, when your soul shards run low or when there is no room for new ones.",
    why: "Shards are farmed one Drain Soul at a time, and both running out and losing new ones to full bags hurt. A short note between fights prevents both.",
    features: [
      ["Running low", "One line out of combat below your minimum (3 by default)."],
      ["No room", "One line when soul bag and bags are full."],
      ["Too many", "Optional maximum, to free space."],
    ],
    commands: [["/shards", "Count and room"], ["/shards min 5", "Set the minimum"], ["/shards max 20", "Set a maximum (0 = off)"]],
    faq: [["Does it work on other classes?", "No, it stays inactive unless you play a warlock."], ["Does it delete shards?", "No, it only tells you."]],
  },
  {
    slug: "duelwise", name: "Duelwise", color: "#ff9040", tag: "Duels",
    short: "Your duel record per opponent: wins, losses, flights and last duel, with one line after each duel.",
    title: "Duelwise – your duel record per opponent | WoW: Forever",
    lead: "Dueling outside Orgrimmar or Ironforge and lost count? Duelwise keeps your duel record per opponent: wins, losses, the times you fled, and when you last met.",
    why: "The game says who won and forgets it at once. A rival you meet every evening deserves a running score.",
    features: [
      ["Per opponent", "Wins, losses, flights, class and level, last duel."],
      ["After each duel", "One line out of combat with the running score."],
      ["Only yours", "Other people's duels nearby are ignored."],
    ],
    commands: [["/duels", "Total and top five opponents"], ["/duels Thrall", "Record against one player"], ["/duels reset", "Clear the record"]],
    faq: [["Does it tell the other player?", "No, nothing is sent; the record stays on your computer."], ["Does it work in other languages?", "It builds its patterns from the game's own duel strings, so it should."]],
  },
  {
    slug: "stonewise", name: "Stonewise", color: "#c080ff", tag: "Groups and raids",
    short: "Who in the group has a soulstone, from whom and for how long. Warlocks get a note when their stone is gone.",
    title: "Stonewise – soulstone tracker for groups and raids | WoW: Forever",
    lead: "Wipe on a boss, and nobody knows whether the healer still had a soulstone? Stonewise shows who in your group or raid holds one, who placed it and how many minutes are left.",
    why: "A soulstone lasts thirty minutes and the buff is easy to miss among twenty others. One command answers the question everybody asks after a wipe.",
    features: [
      ["Who has one", "Every soulstone in party or raid, with the warlock and minutes left."],
      ["For warlocks", "One line out of combat when your stone ran out or was used."],
      ["Any language", "Found by spell id, not by name."],
    ],
    commands: [["/stones", "List soulstones in your group"], ["/stones notify off", "No notes when your stone is gone"]],
    faq: [["Do I need to be a warlock?", "No, anyone can list the soulstones; only the gone-notes are for warlocks."], ["Does it announce anything?", "No, nothing is sent to the group."]],
  },
  {
    slug: "tradebook", name: "Tradebook", color: "#60d0b0", tag: "Trading",
    short: "A log of your trades: with whom, what you gave and what you got, items and money.",
    title: "Tradebook – a log of your trades | WoW: Forever",
    lead: "\"Did I already pay you for the enchant?\" Tradebook writes down every completed trade: with whom, when, and the items and money that went each way.",
    why: "Trades for enchants, crafts and shared farming runs pile up, and the game forgets them the moment the window closes.",
    features: [
      ["Every trade", "Partner, time, items and money both ways."],
      ["After a trade", "One line out of combat with the summary."],
      ["History", "Last five, or every trade with one player."],
    ],
    commands: [["/trades", "Your last five trades"], ["/trades Thrall", "Trades with one player"], ["/trades clear", "Clear the log"]],
    faq: [["Are cancelled trades kept?", "No, only completed ones."], ["Does the other player see anything?", "No, nothing is sent; the log stays on your computer."]],
  },
  {
    slug: "guildwise", name: "Guildwise", color: "#40d060", tag: "Guilds",
    short: "What happened in the guild while you were away: who joined, left, was promoted or levelled up.",
    title: "Guildwise – guild news since your last login | WoW: Forever",
    lead: "Back after a few days and the roster looks different? At each login Guildwise compares the guild roster with the one it saw last time: who joined, who left, who was promoted or demoted, and who levelled up.",
    why: "Guild chat scrolls away and the roster only shows the present. A short summary at login tells you whom to welcome and whom to congratulate.",
    features: [
      ["Login summary", "One line out of combat with joins, departures, promotions and level-ups."],
      ["Details", "Names, new ranks and levels with /gnews."],
      ["Read only", "Nothing is sent or changed."],
    ],
    commands: [["/gnews", "What changed since your previous visit"], ["/gnews notify off", "No line at login"]],
    faq: [["Does it work on alts?", "Yes, each character remembers its own guild roster."], ["Why no news on the first login?", "Guildwise needs one roster to compare with; from the second login on it reports."]],
  },
  {
    slug: "honorwise", name: "Honorwise", color: "#e0c040", tag: "PvP",
    short: "Is this player still worth honor today? Kills per player on enemy tooltips, the next kill's value, and your daily honor.",
    title: "Honorwise – diminishing honor per player | WoW: Forever",
    lead: "Killing the same rogue for the fifth time and wondering why the honor stopped? Honorable kills of the same player lose value on the same day: 100%, 75%, 50%, 25%, then nothing. Honorwise shows you where each enemy stands.",
    why: "In world PvP the same few enemies come back again and again. Knowing who is still worth honor tells you whom to chase and whom to leave.",
    features: [
      ["Enemy tooltips", "Kills today and the next kill's value, red when spent."],
      ["Spent targets", "One line out of combat at the fourth kill."],
      ["Today", "Kills, estimated honor and most-killed players."],
    ],
    commands: [["/honor", "Today's kills and honor"], ["/honor tooltip off", "Hide the tooltip line"], ["/honor notify off", "No notes"]],
    faq: [["When does the count reset?", "With the game's daily reset."], ["Is the honor exact?", "It adds up the game's own estimates."]],
  },
  {
    slug: "alarmwise", name: "Alarmwise", color: "#70b0ff", tag: "Everyday",
    short: "Personal timers and alarms: /timer 7m rare respawn, /timer at 20:30 raid. Chat line, screen message and sound, only for you.",
    title: "Alarmwise – personal timers and alarms | WoW: Forever",
    lead: "Rare respawn, auction ending, raid invites at half past eight? Alarmwise gives you personal timers and alarms: one command, and you get a chat line, a message in the middle of your screen and a sound when it is time.",
    why: "The game has no kitchen timer. Camping a rare, waiting for a respawn or keeping a promise to a raid is easier when something rings.",
    features: [
      ["Timers", "Minutes, hours, seconds or mm:ss, with your own text."],
      ["Alarms", "At a clock time, today or tomorrow."],
      ["Only for you", "Screen message and sound on your side; waits until combat ends."],
    ],
    commands: [["/timer 7m rare respawn", "Timer with a text"], ["/timer at 20:30 raid", "Alarm at a clock time"], ["/timer", "List running timers"], ["/timer cancel 2", "Cancel one"]],
    faq: [["Do timers survive a logout?", "Yes, they are kept with real time; one that ran out while you were away rings at login."], ["Does anyone else see the alarm?", "No, it is only on your screen."]],
  },
  {
    slug: "campwise", name: "Campwise", color: "#d0a060", tag: "Leveling",
    short: "When you log out, one line: are you in an inn or city, and how long until your rested experience is full.",
    title: "Campwise – log out in the right place | WoW: Forever",
    lead: "Logged out in the middle of a field again? Outside an inn or a city, rested experience builds four times slower. When you start to log out or quit, Campwise tells you in one line where you stand and how long until your rested experience is full.",
    why: "Rested experience doubles your kill experience. Logging out in the right place costs a short walk and saves days of slow resting.",
    features: [
      ["At logout", "Inn or not, rested percent, time to full here and in an inn."],
      ["Any time", "/rested shows the same."],
      ["Quiet", "Silent at max level; nothing is cancelled for you."],
    ],
    commands: [["/rested", "Rested experience and time to full"], ["/rested notify off", "No line at logout"]],
    faq: [["Does it stop my logout?", "No, it only tells you; cancel it yourself if you want to move."], ["Which rates does it use?", "The classic ones: 5% of a level per 8 hours in an inn, a quarter outside, up to 150%."]],
  },
  {
    slug: "gearwise", name: "Gearwise", color: "#a0d0ff", tag: "Gear",
    short: "Gear sets for the classic client: /gear save tank, then /gear tank puts it back on from your bags.",
    title: "Gearwise – gear sets for the classic client | WoW: Forever",
    lead: "Swapping into tank gear piece by piece, again? The classic client has no equipment manager. Gearwise adds the simple version: save what you wear under a name, and put it back on with one command.",
    why: "Tank and damage gear, fishing and riding pieces, fire resistance for one raid: switching by hand takes a dozen drags and is easy to get wrong.",
    features: [
      ["Save", "Remembers the item in every slot under a name."],
      ["Put on", "From your bags, slot by slot; rings and trinkets swap sides."],
      ["List", "Your sets and how many slots differ now."],
    ],
    commands: [["/gear save tank", "Save what you wear"], ["/gear tank", "Put the set on"], ["/gear list", "Your sets"], ["/gear delete tank", "Delete a set"]],
    faq: [["Does it work in combat?", "No, the game does not allow it; Gearwise tells you to wait."], ["What if an item is in the bank?", "Gearwise puts on the rest and names what is missing."]],
  },
  {
    slug: "rezwise", name: "Rezwise", color: "#80e0ff", tag: "For healers",
    short: "After a fight, one line for healers: who in the group is dead and can be resurrected, and who released.",
    title: "Rezwise – who to resurrect after a wipe | WoW: Forever",
    lead: "Wipe on the last boss, and you are the healer with the resurrection spell? Rezwise tells you after the fight who in your group or raid is dead: the ones still lying there first, the ones who already released after.",
    why: "After a wipe the raid frames are a sea of grey. A short list saves the healer from hunting for names and from casting on someone who already ran back.",
    features: [
      ["After a fight", "One line for resurrecting classes: who is lying and who released."],
      ["Any time", "/rez for every class."],
      ["Quiet", "No repeats, offline players skipped, nothing cast for you."],
    ],
    commands: [["/rez", "Who is dead"], ["/rez notify off", "No line after fights"]],
    faq: [["Does it resurrect for me?", "No, it only tells you who to target."], ["Which classes get the line?", "Priests, paladins, shamans and druids; anyone can use /rez."]],
  },
  {
    slug: "halftier", name: "Halftier", color: "#f5d27a", tag: "Tier 0.5 chain",
    short: "Planner for the 29-step Tier 0.5 chain: your step from the quest log, a shopping list from bags and bank, gold left, keys and reputation, and which dungeon helps your group.",
    title: "Halftier – Tier 0.5 (Dungeon Set 2) planner | WoW: Forever",
    lead: "The Tier 0.5 chain is 29 quests, about 220 gold, a long auction house list and two class bosses you summon yourself. Halftier keeps the whole chain in the game: it reads your quest log and your Tier 0.5 pieces to know where you are, and tells you what is left.",
    why: "Most players do the Dungeon Set 2 chain with a guide open in a browser and still lose track of materials, keys and which relic their class needs. Halftier counts what you have across bags and bank and shows the game's own quest objectives while a step is active.",
    features: [
      ["Knows your step", "Reads the quest log, learns quest IDs, notices turn-ins and Tier 0.5 pieces in bags, bank and gear."],
      ["Shopping list", "Every remaining material, merged and counted across bags and bank, plus the gold you still need for fees."],
      ["Checks", "Level, Tier 0 pieces, Argent Dawn Honored, Crescent Key, Seal of Ascension, Ghost Revealer and gold."],
      ["Class bosses", "Your two relics and summons: Jarien and Sothos, Kormok, Mor Grayhoof or Isalien."],
      ["Group planning", "Group members with Halftier share their step; the Party tab sorts dungeons by how many people they help."],
      ["Tooltips and alts", "Materials show how many the chain still needs; every character's step in one list."],
    ],
    commands: [["/half", "Open the window"], ["/half status", "Where you are"], ["/half list", "What is left to collect"], ["/half check", "Keys, reputation, pieces, gold"], ["/half party", "Dungeons for your group"], ["/half done 8", "Mark earlier steps done"]],
    faq: [["Does it buy or click anything?", "No. It reads your quest log, bags and bank, and only sends silent addon messages to your group (turn off with /half sync)."], ["What if the guide data is wrong?", "While a step is in your quest log Halftier shows the game's own objectives. Steps where guides disagree carry a Check note. Please report anything that differs."], ["I did part of the chain before installing.", "Halftier usually works it out from your quest log and pieces. If not, use /half done with the last step you finished."]],
  },
  {
    slug: "keyward", name: "Keyward", color: "#7fc8f8", tag: "Keys & attunements",
    short: "Dungeon keys and attunements for every character and your group: who carries the Skeleton Key, chain progress, one line when you zone in.",
    title: "Keyward – dungeon keys and attunements | WoW: Forever",
    lead: "Standing at the Scholomance gate and nobody has the key? In Forever every key and attunement is per character. Keyward tracks them on all your characters and tells your group who carries what, before you get to the door.",
    why: "Keys are easy to forget in the bank or on an alt, a new Dalaran sewer key vanishes if you abandon its quest, and pick-up groups only find out at the door. Keyward reads bags, keyring, bank and quests, and shares the answer with the group silently.",
    features: [
      ["Every key", "Crescent Key, Skeleton Key, Seal of Ascension, Shadowforge and Prison Cell keys, Scarlet Key, Dalaran Sewer Key, Drakefire Amulet and more, in bags, keyring or bank."],
      ["Chain progress", "Your step in the Seal of Ascension, Skeleton Key, Shadowforge Key, Scepter of Celebras, Dalaran and Drakefire Amulet chains."],
      ["Group check", "Who carries the key, whether one is enough, who still needs their own, and when a Rogue or an Engineer can open the door instead."],
      ["Zone-in line", "One line when you enter a locked dungeon: is the group covered?"],
      ["Abandon warning", "Warns before you abandon Heart of Disruption (it holds the Dalaran key) or a step of a key chain."],
      ["Alts, tooltips, new keys", "All characters in one list, tooltips that say what a key opens, and unknown keyring items listed."],
    ],
    commands: [["/kw", "Open the window"], ["/kw status", "Your keys"], ["/kw group", "Your group's keys"], ["/kw scholo", "One dungeon in detail"], ["/kw tell scholo", "Post the group line in party chat"], ["/kw alts", "Every character"]],
    faq: [["Does it post in chat?", "Only when you type /kw tell. Group sharing uses silent addon messages; /kw sync turns it off."], ["Does a key in the bank count?", "It is listed, marked as in the bank, but not counted for the group: it does not open a door from there."], ["What if Forever changes a key?", "Keyward matches items by name and lists any keyring item it does not know. Unsure entries carry a Check note."]],
  },
  {
    slug: "cratewise", name: "Cratewise", color: "#c8a060", tag: "Waylaid crates",
    short: "Fill Waylaid Supply Crates: the bundle you can fill now from bags, bank or alts, new-crate notices, material tooltips and a Merchant's Favor goal.",
    title: "Cratewise – fill your Waylaid Supply Crates | WoW: Forever",
    lead: "Every Waylaid Crate takes one of several bundles, there are 30 kinds, and your materials are spread over bags, bank and alts. Cratewise tells you the moment a crate drops which bundle you can fill, and where the rest is.",
    why: "Merchant's Favor buys the Pack Kodo, profession certifications and recipes, and it comes from crates. Looking up each crate and checking three places for materials is the slow part; Cratewise does it for you and keeps your Favor goal in view.",
    features: [
      ["Best bundle", "Every crate you hold, its bundles ranked: fill now, needs the bank, needs an alt, or how many short."],
      ["New crate notice", "One line when a crate drops: what to put in it."],
      ["Bank and alts", "Materials on your bank and same-faction alts are counted and named, so you know whom to mail."],
      ["Tooltips", "Materials say which crate they fill; crates show their best bundle; sealed crates their Favor and turn-in NPC."],
      ["Favor goal", "Pack Kodo, Packmule Treat, certification or any number: what is left, how many crates, and how long at this week's pace."],
      ["All 30 crates", "Browse every crate and bundle, even the ones you do not have yet."],
    ],
    commands: [["/crate", "Open the window"], ["/crate list", "Your crates"], ["/crate apprentice herbs", "One crate's bundles"], ["/crate find thorium bar", "Which crates take an item"], ["/crate goal kodo", "Set a Favor goal"], ["/crate alts", "Every character"]],
    faq: [["Does it mail or buy anything?", "No. It only reads bags, bank and currency."], ["Does it replace WaylaidMaster?", "No, they fit together: WaylaidMaster plans Craftsman's Writs, Cratewise fills crates."], ["What if a crate differs in game?", "The crate's own label wins. The data comes from public guides; please report differences."]],
  },
  {
    slug: "fairroll", name: "Fairroll", color: "#e0b050", tag: "Loot rules",
    short: "Fair loot rolls: a shared group loot rule, a hint on every roll window, a private note when someone Needs against the rule, and a log of who won what.",
    title: "Fairroll – fair Need and Greed rolls for your group | WoW: Forever",
    lead: "Agree on a loot rule before the first boss, see on every roll window whether Need is fair for you, and get a private note when someone Needs against the rule.",
    why: "Need-roll arguments are the oldest fight in group play, and they start because nobody said the rule out loud. Fairroll shares the leader's rule with the group and checks every Need against class proficiencies, armor type, stats and BoE, from the game's own roll messages.",
    features: [
      ["One group rule", "Need what you can use, Need for your main gear, Greed on BoE, or free for all. The leader's rule is shared with everyone running Fairroll; /fr tell posts it in chat."],
      ["Roll window hint", "\"Need fits you\" or \"Greed: Warrior wears plate, this is leather\", plus who in the group could fairly Need it."],
      ["Every Need checked", "Weapon and armor proficiencies, armor type by level, caster stats on melee and melee stats on casters, BoE. Hybrids are never flagged on stats."],
      ["Private notes", "Only you see who Needed against the rule. Fairroll never posts a name."],
      ["Run log", "Every roll of every run: Need, Greed, Pass, roll numbers, the winner and a who-got-what summary."],
      ["Players you rolled with", "Needs seen and how many broke the rule, also on the unit tooltip. /fr forget deletes a record."],
    ],
    commands: [["/fr", "Open the window"], ["/fr rule main", "Set the rule (use, main, boe, ffa)"], ["/fr tell", "Post the rule in group chat"], ["/fr last", "Last rolls of this run"], ["/fr player Bob", "What you saw from a player"], ["/fr forget Bob", "Delete a record"]],
    faq: [["Does it roll or block rolls?", "No. It only reads the game's roll messages and tells you."], ["Does it shame people in chat?", "No. Notes about players are private; /fr tell posts only the rule."], ["What if Forever changes a class?", "The game's own Need button wins. Open an issue and the class table gets updated."]],
  },
  {
    slug: "feastwise", name: "Feastwise", color: "#e8524a", tag: "Holiday chores",
    short: "Feast of Winter Veil checklist for every character: quests, presents, a shopping list and a countdown to the end, learned from the game instead of guessed.",
    title: "Feastwise – Winter Veil checklist for all your characters | WoW: Forever",
    lead: "Winter Veil gives every character its own one-time quests and presents, and anything not handed in by the end is gone. Feastwise keeps one board for all your characters: what each one has done, what is still open, what it needs to buy, and how many days are left.",
    why: "Holiday guides list the quests, but not which of your alts still has them open. Feastwise checks each character as you log in, trusts a quest only once the game has shown it, and says unknown instead of guessing.",
    features: [
      ["Event countdown", "Starts in, ends in and a warning in the final days, in realm time. The guides' dates are labelled expected until the game confirms the event."],
      ["Every character", "Each quest is done, in your log, open, level too low or unknown, saved account-wide per event year."],
      ["Never a guess", "A quest ID counts only after the game shows it with the right title. If Forever uses a different ID, Feastwise learns it when you hand the quest in."],
      ["Shopping list", "What this character's open quests still need, like Gingerbread Cookies and Ice Cold Milk, with what is already in your bags."],
      ["Presents", "Counted when they appear in your bags during the event. Whether one can be opened is what the game says."],
      ["One quiet reminder", "During the event, one line after login if this character still has open steps, once a day."],
    ],
    commands: [["/feastwise", "Open the board (also /feast if free)"], ["/feast shop", "This character's shopping list"], ["/feast remind", "Turn the login reminder on or off"]],
    faq: [["Are the dates and quests confirmed for Forever?", "Not until the event opens. Feastwise ships the classic quest data and the guides' dates, marks them as expected, and switches to what the game shows."], ["Does it accept or hand in quests?", "Never. It also never opens presents, buys anything or posts in chat."], ["Does it do anything outside the holiday?", "No. It stays quiet and does no work until the event is near."]],
  },
  {
    slug: "weekwise", name: "Weekwise", color: "#8fd0a0", tag: "Weekly chores",
    short: "Weekly and daily chores of every character on one board: In Demand and this week's dungeons, the one-time writ quests, raid lockouts, timed events and a warning before the reset.",
    title: "Weekwise – weekly chores for all your characters | WoW: Forever",
    lead: "Which character still owes this week's In Demand, which dungeons does it need, who still has Special Deliveries to do, and who is still free for Onyxia? One board for all of them.",
    why: "In Demand pays up to 100 gold a week per character, and it disappears with its items at the reset. With Field of Honor, the one-time writ quests and weekly raid lockouts on top, keeping track across alts is the hard part. Weekwise does it from the quest log and the game's own reset clock.",
    features: [
      ["One board", "Every character: done, open, in the log with progress, or level too low, for every chore."],
      ["In Demand this week", "Which variant is up and its dungeons and keys, shown on every character once one has picked it up."],
      ["Before the reset", "In the last 12 hours, a warning that In Demand and its items will be gone, with the objectives still missing."],
      ["Raid lockouts", "Who is saved where with boss progress, and who is still free for Barrow Deeps, Hyjal Summit and Onyxia's Lair."],
      ["Craftsman's Writs", "One-time quests since the December 8, 2026 hotfix, so no longer a daily: You're Hired! and Special Deliveries are tracked once per character, and the board counts the writs each character turns in."],
      ["Learns new chores", "Any quest the game marks daily or weekly is tracked on every character after one turn-in."],
      ["Timed events", "Fishing Extravaganza and the Gurubashi Arena chest, with time until they start in realm time."],
    ],
    commands: [["/week", "Open the board"], ["/week status", "What is still open"], ["/week this", "This week's dungeons, raids and events"], ["/week skip honor", "Skip a chore on this character"], ["/week hide Bankalt", "Hide a character"], ["/week remove <chore>", "Stop tracking a chore"]],
    faq: [["Does it accept or turn in quests?", "No. It only reads the quest log and saved instances."], ["How does it know the reset time?", "From the game itself, so it works in every region."], ["What about profession cooldowns?", "Cooldowner covers Mooncloth and transmutes."]],
  },
  {
    slug: "reservewise", name: "Reservewise", color: "#c070f0", tag: "Raid loot",
    short: "Soft reserves for Forever raids, run in game: raiders whisper 'sr [item]', softres.it import, reserves on tooltips and loot rolls, and a roll referee that only counts the reservers.",
    title: "Reservewise – soft reserves in game for Onyxia, Hyjal and Barrow Deeps | WoW: Forever",
    lead: "Who reserved the Head of Onyxia, who still has no reserve, and who actually rolled for it? Reservewise keeps the soft reserve list inside the game.",
    why: "Forever's raids open on December 9. Soft reserves usually live on a website, a spreadsheet and the leader's memory, and the roll at the end is checked by eye. Reservewise collects reserves by whisper, shares the list with the raid and referees the roll among the reservers only.",
    features: [
      ["Reserve by whisper", "Raiders whisper the leader 'sr [item]' and get an answer, with or without the addon. 'sr list' and 'sr clear' too."],
      ["Shared list", "Everyone running Reservewise gets the leader's list: tooltips name the reservers, and loot rolls show them next to the roll window."],
      ["Roll referee", "/sr roll counts only the reservers' first 1-100 roll, rerolls ties, names who did not roll and announces the winner."],
      ["softres.it import", "Paste the CSV export. Names are matched to the raid, also by first name when a surname is missing."],
      ["Lock and missing", "Lock the list at the pull, and see who in the raid has not reserved yet."],
      ["Export", "Reserves and awarded items as plain text to copy."],
    ],
    commands: [["/sr", "Open the window"], ["/sr start ony 1", "Open a session: raid and reserves per player"], ["/sr announce", "Tell the raid how to reserve"], ["/sr lock", "Stop new reserves"], ["/sr roll [item]", "Roll among the reservers"], ["/sr import", "Paste a softres.it CSV"], ["/sr export", "Copy the list"]],
    faq: [["Do raiders need the addon?", "No. Whispering 'sr [item]' works for everyone; the addon adds tooltips and loot-roll notes."], ["Does it hand out loot?", "No. It works with any loot method and only names the winner."], ["Can a random player push a fake list?", "No. Other addons accept the list only from the raid leader or an assistant."]],
  },
  {
    slug: "prepwise", name: "Prepwise", color: "#70c0a0", tag: "Raid prep",
    short: "Raid consumable check: who lacks a flask, elixir or food buff, whose buffs run out soon, what fell off since the last check, and your own reminder after a resurrection.",
    title: "Prepwise – raid consumable check for Onyxia, Hyjal and Barrow Deeps | WoW: Forever",
    lead: "Who came without food, whose elixir runs out in four minutes, and who never drank a new one after the last wipe? Prepwise checks the whole raid, and the others do not need the addon.",
    why: "In Forever, world buffs end when you enter a raid, so flasks, elixirs and food carry the night. Elixirs and food also end on death, and after a wipe nobody remembers to take them again. Prepwise reads everyone's buffs and tells the leader, and each raider, what is missing.",
    features: [
      ["Raid check", "Everyone's flask, elixirs and food buff against the raid's profile, problems first, also for raiders without the addon."],
      ["Ending soon", "Buffs that run out within 10 minutes (or your own limit) are flagged before the pull."],
      ["Lost since last check", "After a wipe, whose elixirs and food fell off and were not taken again."],
      ["Your reminder", "At the ready check and after a resurrection: what you are missing and how many you carry."],
      ["Bag stock", "Raiders with the addon report their flasks, elixirs and raid food, so the leader sees who has none left."],
      ["No public names", "Post sends counts only; whispers go out only when the leader clicks."],
    ],
    commands: [["/prep", "Open the window"], ["/prep check", "Check the raid"], ["/prep me", "Check yourself"], ["/prep profile full", "Flask, food and two elixirs"], ["/prep post", "Counts to raid chat"], ["/prep whisper", "Tell raiders what they miss"], ["/prep add elixir <buff>", "Teach a new consumable"]],
    faq: [["Do other raiders need it?", "No. Buffs are read from everyone; the addon adds bag stock and the personal reminders."], ["Why no world buffs?", "Forever removes them when you enter a raid."], ["Does it name people in raid chat?", "No. Only counts. Whispers go to each raider privately, only on your click."]],
  },
  {
    slug: "attendwise", name: "Attendwise", color: "#b0a0f0", tag: "Guild raids",
    short: "Raid attendance for Forever guilds: the roster through the night and at every boss kill, the bench, late arrivals and early leavers, attendance % over the weeks, CSV export.",
    title: "Attendwise – raid attendance tracker for Forever guilds | WoW: Forever",
    lead: "Who came to every raid night this month, who arrived late, who left after the first boss, and who sat on the bench? Attendwise records it while you raid.",
    why: "Guild raids on Forever start on December 9. Loot priority, DKP and raid spots usually depend on attendance, and keeping it from screenshots is a chore. Attendwise records the roster by itself and turns the nights into numbers per player.",
    features: [
      ["Records by itself", "Starts when you enter a raid instance in a raid group; a snapshot every 5 minutes, at every boss kill and when someone joins."],
      ["Attended or not", "Online for half the night (your choice) counts as attended; late arrivals and early leavers are flagged."],
      ["Boss kills", "Who was online for each kill, bench included."],
      ["The bench", "Add raiders with /attend bench; turn on /attend whisper on and they can whisper you 'bench' themselves. The bench counts as attended unless you turn it off."],
      ["Over the weeks", "Nights attended, %, bench, late and left-early counts per player, filtered by raid if you like."],
      ["CSV export", "One row per player and night for a spreadsheet or DKP tool."],
    ],
    commands: [["/attend", "Open the window"], ["/attend stats", "Attendance per player"], ["/attend bench Name", "Put someone on the bench"], ["/attend start [name]", "Record a night by hand"], ["/attend end", "Stop recording"], ["/attend export", "CSV to copy"], ["/attend credit 75", "Share of the night that counts"]],
    faq: [["Does every raider need it?", "No. Only the person who records."], ["What if I disconnect?", "Back in the raid, the same night goes on."], ["Does it post anything?", "Only replies to 'bench' whispers while it records, and only if you turn that on with /attend whisper on."]],
  },
  {
    slug: "cuewise", name: "Cuewise", color: "#ffe81a", tag: "Accessibility",
    short: "Big, loud cues for players who see the screen poorly: large markers on quest mobs, a cue with sound and optional speech for quest items, herbs, ores and fishing pools, and spoken quest progress.",
    title: "Cuewise – accessibility cues for quest targets and gathering | WoW: Forever",
    lead: "For players who see the screen poorly: the things you need are marked in large text, announced with a sound, and can be read aloud.",
    why: "A Forever forum thread asked for a toggleable highlight of quest items and gathering nodes for players with low vision. Addons cannot draw on world objects, but they can make every quest target and node you touch impossible to miss.",
    features: [
      ["Quest mobs marked", "A large '! 4/10' above the nameplate of every mob your quests still need; it goes away when the mob dies or the objective is done."],
      ["Cursor cues", "Quest items and objects you need, and herbs, ores and fishing pools you can gather: big text in the middle of the screen and a sound."],
      ["Read aloud", "Optional: the game's text-to-speech says what you touched and your quest progress."],
      ["Quest progress", "'Wool Cloth, 3 of 4' in big text, and a clear cue when a quest is ready to turn in."],
      ["Watch anything", "Add a rare, a herb or any name; it is marked and cued like a quest target."],
      ["Made to be seen", "Text and marker sizes 20 to 80; yellow, cyan or white on a thick outline; large buttons in the settings."],
    ],
    commands: [["/cue", "Settings window"], ["/cue speech", "Read cues aloud"], ["/cue size 60", "Bigger text"], ["/cue marker 60", "Bigger nameplate marker"], ["/cue color cyan", "Change the color"], ["/cue watch Black Lotus", "Cue anything by name"], ["/cue test", "Try a cue"]],
    faq: [["Can it highlight herbs in the world?", "No addon can draw on world objects. Cuewise cues the moment your cursor touches one, and marks mobs on their nameplates."], ["What if my client has no speech?", "Then it uses big text and sound only."], ["Does it need Questie?", "No. It reads your own quest log."]],
  },
  {
    slug: "assignwise", name: "Assignwise", color: "#7fb2ff", tag: "Raids",
    short: "Raid assignments written as plain lines, checked against your raid, sent once, and shown to every raider as their own job.",
    title: "Assignwise – raid assignments for WoW: Forever",
    lead: "Write the jobs as plain lines, check them against your raid, send them once. Every raider with the addon gets their own job on screen.",
    why: "Forever's raids open on December 9, and every night starts with who tanks skull, who heals whom, who decurses and who kicks. Pasted into raid chat it scrolls away in seconds. Assignwise keeps the plan, checks it and shows each player the part that is theirs.",
    features: [
      ["Plain lines", "'{skull}: Tankone', 'Heal tanks: Priestone, Druidone', 'Decurse: mages', 'Dispel: g1, g2', 'Everyone: ...'. Raid icons show as icons."],
      ["Checked against the raid", "Names not in the group, offline players, open slots, jobs nobody can do, and who has no job, by class."],
      ["Your job on screen", "Each raider gets a small frame with their own lines, a chat line and a sound; it comes back at every ready check."],
      ["Who has it", "The sender sees who received the plan and who has no addon; late joiners get it automatically."],
      ["Chat and whispers", "Post the plan line by line in raid chat, or whisper their lines to raiders without the addon. Only on click."],
      ["Templates", "Trash, Boss and Onyxia to start from; plans are saved for next week."],
    ],
    commands: [["/assign", "Open the window"], ["/assign new Ony onyxia", "A plan from a template"], ["/assign send", "Send to the raid"], ["/assign post", "Post in raid chat"], ["/assign whisper", "Whisper raiders without the addon"], ["/assign me", "Your own lines"]],
    faq: [["Does every raider need it?", "No. Raiders with it see their job on screen; the others can get a whisper or read the chat post."], ["Who can send?", "Only the raid leader and assistants. Plans from anyone else are ignored."], ["Does it post anything by itself?", "No. Chat posts and whispers happen only when you click."]],
  },
  {
    slug: "fieldbook", name: "Fieldbook", color: "#5b8def", tag: "For PvP",
    short: "Every battleground you finish: win or loss, honor, and the full end-of-match scoreboard with every column, sortable, plus win rates per map.",
    title: "Fieldbook – battleground history with full scoreboards | WoW: Forever",
    lead: "W WSG 18:42 +412 honor · KB 5 HK 31 D 2 · Flag Captures 2. One line per match, and one click brings back the whole scoreboard from the end of the game, for both teams.",
    why: "The scoreboard disappears the moment you leave a battleground. Fieldbook keeps it: every result, the honor you really earned, and every stat the game shows, so you can see how your games actually go over weeks, not just tonight.",
    features: [
      ["Short history", "One line per match: result, map, length, honor, killing blows, honorable kills, deaths, damage, healing and the map's own stats."],
      ["Full scoreboards", "Click a match to see the end-of-match table again, both teams, sorted by any column, with your row marked."],
      ["Honest numbers", "Honor as your currency really went up, including the end bonus. Games you left early count, so the win rate is real."],
      ["Stats per battleground", "Win rate, average length, honor per hour, average and best kills, and your current streak, for one character or all."],
      ["Forever-safe", "Reads only the scoreboard, never the combat log. Hidden values never cause errors, and /reload keeps the match going."],
    ],
    commands: [["/fb", "Open the book: history, scoreboards, stats"], ["/fb last [n]", "The last games in chat"], ["/fb stats", "Win rate and honor per hour per battleground"], ["/fb summary", "The line in chat after each match on/off"], ["/fb forget last", "Remove the newest entry"]],
    faq: [["Does it post anything?", "No. The after-match line goes only to your own chat window."], ["Does it work with Podium?", "Yes. Podium shows the MVP and awards right after the match; Fieldbook is the long-term record."], ["How much does it keep?", "The newest 300 matches with the whole scoreboard, and up to 2000 matches with your own row."]],
  },
  // Class addons (2026-12-09).
  {"slug": "stancewise", "name": "Stancewise", "color": "#c79c6e", "tag": "For warriors", "short": "Every warrior stance has its own main bar, and the game never tells you what is missing from it.", "title": "Stancewise – are your warrior abilities on the right stance bars? | WoW: Forever", "lead": "Learned Defensive Stance and your action bar went blank? Every warrior stance has its own main bar, and the game never tells you what is missing from it. Stancewise checks your Battle, Defensive and Berserker bars for the role you play (tank, arms or fury), out of combat, and shows what to fix.", "why": "Every warrior stance has its own main bar, and the game never tells you what is missing from it. Stancewise checks your Battle, Defensive and Berserker bars for the role you play (tank, arms or fury), out of combat, and shows what to fix.", "features": [["Per-stance check", "One column per stance with the abilities your role needs there. Red: not reachable in that stance. Yellow: on a bar but no key bound. Green: ready, with its key."], ["Wrong stance", "Flags abilities placed on a stance page where they cannot be used, like Overpower on the Defensive bar or Taunt on the Berserker bar. Stance-switching macros are left alone."], ["Knows what goes where", "Overpower for fury lives in Battle, Execute in Berserker, Sunder and shouts in your home stance; bars that do not swap with stance count for every stance."], ["New abilities", "After a trainer visit, a talent point or a new stance, one line out of combat if something new is not on its bar yet, or the window opens once when you close the trainer."], ["Learns Forever's rules", "If an ability works in a stance the classic rules say it should not, cast it there once and Stancewise remembers."], ["Shield note", "Tells a tank when the shield abilities have no shield to work with (none equipped, or only in the bags)."], ["Pick up and drop", "Click an ability in the window to put it on your cursor, then drop it on the bar yourself. Right-click ignores one you do not want."]], "commands": [["/stance", "Open the stance bar check"], ["/stance check", "Short summary in chat"], ["/stance role tank|arms|fury|auto", "Set the role to check for"], ["/stance ignore <ability>", "Stop asking about one ability"], ["/stance warn|auto|sound on|off", "Chat line, window opening and sound"], ["/stance off|on", "Pause or resume on this character"]], "faq": [["Good to know", "Only active on warriors. The role follows your current stance unless you set one. Never places, casts or changes anything for you, and does nothing in combat. Esc or the X closes the window, and it does not reopen on its own for the same problems. Quiet at login. Sound is off unless you turn it on. Spell names come from the game, so any client language works."]]},
  {"slug": "aurawise", "name": "Aurawise", "color": "#f58cba", "tag": "For paladins", "short": "Aurawise is the paladin duty sheet for your party or raid: auras per subgroup, one paladin per Judgement, and who saves Divine Intervention and Lay on Hands for whom.", "title": "Aurawise – which paladin runs which aura, and who judges what? | WoW: Forever", "lead": "Three paladins in group 1, all on Devotion Aura, and nobody on Judgement of Wisdom? Aurawise is the paladin duty sheet for your party or raid: auras per subgroup, one paladin per Judgement, and who saves Divine Intervention and Lay on Hands for whom. Fill it with one click, share it with the other paladins, post it to raid chat.", "why": "Aurawise is the paladin duty sheet for your party or raid: auras per subgroup, one paladin per Judgement, and who saves Divine Intervention and Lay on Hands for whom. Fill it with one click, share it with the other paladins, post it to raid chat.", "features": [["Auras per subgroup", "A paladin aura only reaches its own party, and the same aura twice in one group does not stack. Aurawise reads the real raid groups and gives each paladin in a group a different aura, in the order of the profile you pick (melee raid, caster heavy, fire, frost or shadow fight). Sanctity Aura only goes to a paladin who has the talent; whoever already runs a wanted aura keeps it, so fewer people have to switch."], ["Judgements", "One paladin each on Judgement of Wisdom, of the Crusader and of Light (only to paladins who know the seal), so two of you do not overwrite each other on the boss."], ["Divine Intervention", "Picks a paladin who has a Symbol of Divinity and the spell off cooldown, and a priest (or another resurrecter) to save it for. It warns when the caster has no Symbol or the spell is on cooldown."], ["Lay on Hands", "Spreads the paladins' Lay on Hands over the main tanks, with the cooldowns shown."], ["Checks", "Duplicate auras in a group, duplicate judgements, someone running a different aura than planned, groups without a paladin, targets who left, paladins without the addon."], ["Sharing", "\"Send to group\" passes the plan to everyone's Aurawise (leader, assistant or a paladin can send). Paladins with the addon also share which auras and seals they know, their Symbols of Divinity and their cooldowns. \"Post to chat\" writes the plan to party/raid chat, \"Whisper the rest\" tells paladins without Aurawise their part."], ["Your part", "When a plan arrives you get one line with your duty, and out of combat a short note if you run a different aura than planned (not while mounted, at most every 10 minutes)."]], "commands": [["/aw", "Open the duty sheet"], ["/aw fill", "Fill auras, judgements, DI and LoH in one go"], ["/aw profile raid|caster|fire|frost|shadow", "Aura order for the fight"], ["/aw send", "Share the plan with the other paladins"], ["/aw post · /aw whisper", "Post the plan to chat, or whisper paladins without the addon"], ["/aw off|on", "Pause or resume on this character"]], "faq": [["Good to know", "Blessings are not part of it: use your blessing addon for those. Nothing is cast for you and nothing happens in combat: notes wait until the fight is over, and the sheet never opens by itself in combat. A new plan opens the sheet only out of combat, not again for 15 minutes after you closed it, and never after /aw auto off. Chat posts and whispers only go out when you click or type the command. Quiet at login, sound off by default, /aw off pauses it on one character."]]},
  {"slug": "heelwise", "name": "Heelwise", "color": "#abd473", "tag": "For hunters", "short": "Heelwise keeps a solo setup and a group setup for your hunter pet.", "title": "Heelwise – is my pet set up right for where I am? | WoW: Forever", "lead": "Growl still on when the warrior pulls, or still off when you're back out questing alone? Heelwise keeps a solo setup and a group setup for your hunter pet. Out of combat, it tells you in one line when the pet doesn't match where you are.", "why": "Heelwise keeps a solo setup and a group setup for your hunter pet. Out of combat, it tells you in one line when the pet doesn't match where you are.", "features": [["Growl next to a tank", "In a dungeon or raid with a tank (a member marked as tank, or a warrior), it tells you when Growl autocast is on. Your pet would pull threat off the tank."], ["Growl left off", "After the group breaks up, it tells you when Growl is still off while you play alone."], ["Stance", "Aggressive in a dungeon (your pet pulls packs on its own) and Passive while solo (it won't help you) get one line each."], ["Daze aspects", "Aspect of the Pack or Aspect of the Cheetah while you're in a group in a dungeon. Everyone gets dazed when hit."], ["Ready check", "No pet out, or a dead one, when the ready check pops or you enter the instance."], ["Your own setups", "Set the pet up the way you like it (stance plus every autocast ability, e.g. Dash or Bite) and /heel save. That becomes the setup for the place you're in, solo or group."], ["Checklist window", "Where you are, the pet, its stance, each autocast and your aspect, green or red. It opens by itself when something new is wrong. It won't open again where you closed it, and it steps aside when a fight starts."]], "commands": [["/heel", "Open the pet checklist"], ["/heel check", "What is wrong here, in chat"], ["/heel save [solo|group]", "Keep the pet's current setup for this place"], ["/heel groups instance|everywhere", "Where group rules apply"], ["/heel warn|auto|sound|aspect|pet on|off", "Switch single checks and the window"], ["/heel off|on", "Pause or resume on this character"]], "faq": [["Good to know", "Hunters only. On other characters it does nothing. Nothing is clicked, cast or changed for you. Right-click an ability on the pet bar to switch its autocast. Each problem is said once per place, and again only if it was fixed and came back. The ready check repeats everything."]]},
  {"slug": "ravenbook", "name": "Ravenbook", "color": "#fff569", "tag": "For rogues", "short": "Ravenbook turns your Syndicate Emblems and Heavy Junkboxes into a plan: what you can turn in now, where that takes you, how many more boxes Exalted needs, and which boxes are spare.", "title": "Ravenbook – how far am I from Exalted with Ravenholdt? | WoW: Forever", "lead": "Picking pockets for Ravenholdt? Ravenbook turns your Syndicate Emblems and Heavy Junkboxes into a plan: what you can turn in now, where that takes you, how many more boxes Exalted needs, and which boxes are spare. It also logs your Pick Pocket casts, so you can see which mobs actually drop Heavy Junkboxes.", "why": "Ravenbook turns your Syndicate Emblems and Heavy Junkboxes into a plan: what you can turn in now, where that takes you, how many more boxes Exalted needs, and which boxes are spare. It also logs your Pick Pocket casts, so you can see which mobs actually drop Heavy Junkboxes.", "features": [["The plan", "Reads your Ravenholdt standing and counts the emblems and Heavy Junkboxes in your bags and bank. It shows what you can turn in now (emblems first, then boxes five at a time) and the standing that gets you. Then it shows how many more Heavy Junkboxes Exalted needs and how many of your boxes are spare, ready to open or sell."], ["Learns the real numbers", "After each turn-in it checks how much reputation you actually got, racial bonuses included. If a turn-in gives no reputation, Ravenbook notes that this turn-in stops at your current standing. Until then the starting numbers carry a \"?\"."], ["Where junkboxes drop", "Each Pick Pocket cast is logged by mob level and by mob name, along with the junkboxes it brings. You get drop rates per 100 picks, a list of the best mobs for Heavy Junkboxes, and the number of Heavy Junkboxes per hour of picking. That rate gives an estimated time to Exalted."], ["One line per Heavy Junkbox", "\"Heavy Junkbox: 23 held = 4 turn-ins; 310 more to Exalted.\" Never shown in combat, and you can turn it off."], ["Tooltips", "Heavy Junkboxes and Syndicate Emblems show what they are worth to you. Other junkboxes show that Ravenholdt takes Heavy ones only."], ["Your characters", "A list of your rogues and of any character holding emblems or Heavy Junkboxes, with their standing."]], "commands": [["/raven", "Open the book: Plan, Picks, Alts"], ["/raven status", "Standing and next turn-ins in chat"], ["/raven picks", "Best mobs for Heavy Junkboxes"], ["/raven alts", "Your rogues and who holds emblems or boxes"], ["/raven alert|tip|sound on|off", "Junkbox line, tooltips and sound"], ["/raven off|on", "Pause or resume on this character"]], "faq": [["Good to know", "Ravenbook does not read the combat log. It reads your reputation, your bags, your own Pick Pocket casts and your own loot lines. The starting turn-in values (1 emblem = 100, 5 Heavy Junkboxes = 50) come from Wowhead. The standing where emblems stop counting is a guess (Revered) until your first turn-in confirms it. You can set both by hand. Login is quiet, the window opens only when you ask, and Esc closes it. Nothing is sent to anyone. Free and open source (MIT)."]]},
  {"slug": "prayerwise", "name": "Prayerwise", "color": "#e6e6e6", "tag": "For priests", "short": "Prayerwise is for priests: out of combat it shows who in your group or raid is missing Power Word: Fortitude, Divine Spirit or Shadow Protection, who has a weaker rank than you can give, and whose buff runs out soon.", "title": "Prayerwise – which of my groups still need Fortitude, Spirit or Shadow Protection? | WoW: Forever", "lead": "Three priests, eight groups, and somebody still has no Fortitude after the wipe? Prayerwise is for priests: out of combat it shows who in your group or raid is missing Power Word: Fortitude, Divine Spirit or Shadow Protection, who has a weaker rank than you can give, and whose buff runs out soon. The priests split the groups between themselves without anyone setting it up, and each priest sees only their own groups.", "why": "Prayerwise is for priests: out of combat it shows who in your group or raid is missing Power Word: Fortitude, Divine Spirit or Shadow Protection, who has a weaker rank than you can give, and whose buff runs out soon. The priests split the groups between themselves without anyone setting it up, and each priest sees only their own groups.", "features": [["Coverage from any priest", "It reads the buffs themselves, so a Fortitude from a priest without the addon counts too. Fortitude for everyone, Divine Spirit only for players with mana, Shadow Protection when you switch it on for a fight."], ["Weaker ranks", "A rank 4 Fortitude from a leveling priest, or a rank 1 Prayer, is marked \"weak rank\" when you know a better one."], ["Split with no leader", "Priests running Prayerwise send a short, quiet addon message; everyone works out the same split (groups 1-4 and 5-8 for two priests). Claim groups yourself with /prayer take, and the rest is shared among the others."], ["Prayer or single casts", "When 3 or more in one of your groups need a buff, the row suggests the group Prayer; otherwise one row per player."], ["Click to target", "Each row is a standard targeting button. On a Prayer row it targets a member of that group in range. You cast the spell yourself."], ["Candles", "Holy and Sacred Candles in your bags against what your groups take per round and for the whole raid evening (3 hours by default; Prayer of Shadow Protection lasts only 20 minutes). One line at a ready check when you cannot cover a round, and one line at a vendor that sells them, with how many more you need."], ["At the ready check", "The window opens if your groups have gaps. After a fight, one line only if a buff is actually gone (deaths, dispels), not for timers running down."]], "commands": [["/prayer", "Open the coverage window"], ["/prayer split", "Which groups are yours"], ["/prayer take fort|spirit|shadow|all 1-4", "Claim groups yourself"], ["/prayer tell", "Post the split to party or raid"], ["/prayer fort|spirit|shadow on|off", "Which buffs to watch"], ["/prayer hours 1-8", "Raid length for the candle count"], ["/prayer off|on", "Pause or resume on this character"]], "faq": [["Good to know", "Nothing happens in combat: the window closes when a fight starts and never opens during one. Nothing is cast or bought for you. Buffs are found by spell id (any client language); the English name is the fallback. Buffs the game hides are shown as hidden, not as missing. The split is only posted to party/raid chat when you press \"Tell split\" or type /prayer tell. The addon message carries your known buffs, candle counts and claimed groups, nothing else."]]},
  {"slug": "ankhwise", "name": "Ankhwise", "color": "#2a8fd6", "tag": "For shamans", "short": "Ankhwise is a small kit keeper for shamans: Reincarnation, Ankhs and the four totem tools, plus who in your group can self-res.", "title": "Ankhwise – can you Reincarnate, and is your totem kit in your bags? | WoW: Forever", "lead": "The raid wipes, you click Reincarnation, and you have no Ankh. Or you reach the boss and your Water Totem is still in the bank. Ankhwise is a small kit keeper for shamans: Reincarnation, Ankhs and the four totem tools, plus who in your group can self-res.", "why": "Ankhwise is a small kit keeper for shamans: Reincarnation, Ankhs and the four totem tools, plus who in your group can self-res.", "features": [["Reincarnation", "Ready, or how many minutes are left. The cooldown is kept across logouts and learns the shorter one from Improved Reincarnation. One line when it is ready again (never in combat)."], ["Ankhs", "How many you carry against the stock you want (3 by default). At a vendor that sells Ankhs, a button on the card buys exactly the ones you are missing. You click it; nothing is bought on its own."], ["Totem tools", "Earth, Fire, Water and Air Totem have to be in your bags to drop that element's totems. Ankhwise reads your spellbook to see which elements you use, shows each tool as in your bags, in your bank, missing or not needed yet (with the class quest and its level), and warns once if one leaves your bags."], ["Before a dungeon or a ready check", "If something is wrong, the card opens out of combat. Close it, and the same problems will not open it again."], ["Group", "Shamans with Ankhwise share their Reincarnation state through addon messages. Anyone in the group with the addon, any class, sees who is ready, who is on cooldown and who has no Ankh. Tell group posts that list to party or raid chat when you click it."]], "commands": [["/ankh", "Open the kit card"], ["/ankh group", "Who in the group can Reincarnate"], ["/ankh tell", "Post that list to party or raid"], ["/ankh ankhs <0-20>", "How many Ankhs you want to carry"], ["/ankh auto|vendor|warn|tools|sound on|off", "Switch single parts"], ["/ankh off|on", "Pause or resume on this character"]], "faq": [["Good to know", "Everything is read out of combat. Nothing is cast, used or posted for you. Login is quiet, and sound is off by default. The card closes with its X or Esc. The group list only covers shamans who run Ankhwise. Addon messages stay inside your party or raid."]]},
  {"slug": "sheepwise", "name": "Sheepwise", "color": "#69ccf0", "tag": "For mages", "short": "Sheepwise is a mage's Polymorph sheet.", "title": "Sheepwise – can I sheep that one? | WoW: Forever", "lead": "Pulling a pack in a dungeon you barely remember, and not sure which mob Polymorph will even take? Sheepwise is a mage's Polymorph sheet. Out of combat it tells you on the tooltip whether a mob can be sheeped, learns every dungeon's mobs as you meet them, and puts your moon on the target with one click.", "why": "Sheepwise is a mage's Polymorph sheet. Out of combat it tells you on the tooltip whether a mob can be sheeped, learns every dungeon's mobs as you meet them, and puts your moon on the target with one click.", "features": [["Tooltip line (mages only, out of combat)", "\"Polymorph: yes (Humanoid)\", \"no (Undead)\", \"probably not (boss)\" or \"no (you marked it immune)\", plus the base chance to land from the level gap (\"lands ~83%\" on a mob three levels above you) and how often you have sheeped it."], ["A sheet per dungeon", "Every hostile mob you mouse over or target inside a dungeon, with its creature type, level range and elite tag. Sheep targets come first (elites on top), then bosses, then the ones Polymorph can't take."], ["Your own notes", "Some humanoids are immune anyway. Right-click a row (or /sheep immune on your target) to note it; /sheep ok and /sheep clear change it back."], ["Before the pull, on a click", "\"Mark target\" puts your raid icon (moon by default) on the target, but only if it can be sheeped. \"Tell group\" says \"Sheeping {moon} Defias Pirate - please don't hit it.\" in party or raid."], ["Share sheet", "Sends the sheet for that dungeon to group members who also use Sheepwise. It fills in what they haven't seen and never changes their own notes."], ["Opens when it helps", "Entering a dungeon you have notes for opens its sheet, out of combat only. Close it and it stays closed for that dungeon; /sheep auto off turns this off."], ["Counts your sheeps", "Your own Polymorph casts (any rank, Pig or Turtle) are counted per mob."]], "commands": [["/sheep", "Open or close the dungeon sheet"], ["/sheep mark", "Put your icon on the target if it can be sheeped"], ["/sheep tell", "Tell the group which mob you sheep"], ["/sheep share", "Share the sheet with group members who have Sheepwise"], ["/sheep immune · ok · clear", "Note a mob as immune, sheepable or automatic"], ["/sheep tooltip|auto|world on|off", "Tooltip line, auto-open, outdoor mobs"], ["/sheep off|on", "Pause or resume on this character"]], "faq": [["Good to know", "Reads a mob's name, level, classification and creature type, only out of combat. In combat it does nothing but count your own Polymorph casts. Polymorph works on Humanoids, Beasts and Critters. The hit chance is the classic spell hit table before gear and talents (Arcane Focus helps). Nothing is posted unless you press a button or type a command. No sounds, nothing in chat at login. Player names are never stored. Free and open source (MIT)."]]},
  {"slug": "pactbook", "name": "Pactbook", "color": "#9482c9", "tag": "For warlocks", "short": "Pactbook follows the Dreadsteed of Xoroth chain step by step, keeps the shopping list for you and checks the Dire Maul ritual before you pull.", "title": "Pactbook – how far are you from the Dreadsteed? | WoW: Forever", "lead": "Twelve quests, five zones, two dungeons, a pile of materials and 400 gold: the warlock epic mount chain is long, and the game never shows you the whole of it. Pactbook follows the Dreadsteed of Xoroth chain step by step, keeps the shopping list for you and checks the Dire Maul ritual before you pull.", "why": "Pactbook follows the Dreadsteed of Xoroth chain step by step, keeps the shopping list for you and checks the Dire Maul ritual before you pull.", "features": [["The chain", "All 12 steps, from Mor'zul Bloodbringer to the ritual in Dire Maul West. Your quest log and completed quests show which steps are done, which are in your log and which you can pick up now, with what to do and where."], ["Materials", "Raging Beast's Blood, Elixirs of Shadow Power, Large Brilliant Shards, Dark Iron Ore, Black Dragonscales and Arcanite Bars, counted in your bags and bank, plus what your alts hold. When a step is in your quest log, Pactbook uses the counts the game shows, so changes on Forever are picked up by themselves. Item tooltips show how many the chain still needs."], ["Gold", "What is still to buy (Shadowy Potions, Xorothian Stardust, J'eevee's Jar, Black Lodestone, Xorothian Glyphs) next to the gold you have."], ["The ritual kit is not used up", "Warlocks in your group who run Pactbook tell each other, by a silent addon message, who already has the Jar, Lodestone and Glyphs. If someone does, you can join their ritual and skip 250 gold."], ["Ritual check", "Level, Imp Delivery done, kit, 15 Soul Shards, a Crescent Key or a rogue for the door, and a full group. One button posts a short plan to party or raid (counts only, no names)."], ["Class spells from quests", "Voidwalker, Succubus, Felhunter, Felsteed, Inferno, Ritual of Doom and Dreadsteed are listed as known or waiting. When you level into one you do not have yet, you get one line, out of combat, once."]], "commands": [["/pact", "Open the chain book"], ["/pact list", "Materials and gold still needed"], ["/pact ritual", "Check the Dire Maul ritual"], ["/pact post", "Post the ritual plan to the group"], ["/pact alts", "What your alts hold for the chain"], ["/pact done <n> · undo <n>", "Fix a step by hand"], ["/pact off|on", "Pause or resume on this character"]], "faq": [["Good to know", "Warlocks only; on other characters it stays silent and /pact alts lists your warlocks. Quiet at login. Nothing happens in combat. It never buys, clicks or casts anything, and it posts to the group only when you press the button. The step data is from the classic chain; Forever may have changed details. Counts in your quest log always win, and /pact done fixes a step by hand."]]},
  {"slug": "formwise", "name": "Formwise", "color": "#ff7d0a", "tag": "For druids", "short": "A druid has a separate action bar for Cat Form, for prowling, for Bear Form and for Moonkin Form, and the game never puts a new ability on any of them.", "title": "Formwise – are my druid form bars set up? | WoW: Forever", "lead": "Learned Pounce at 36 and never put it on your stealth bar? A druid has a separate action bar for Cat Form, for prowling, for Bear Form and for Moonkin Form, and the game never puts a new ability on any of them. Formwise checks each form bar against the abilities you know and fills the empty slots when you ask.", "why": "A druid has a separate action bar for Cat Form, for prowling, for Bear Form and for Moonkin Form, and the game never puts a new ability on any of them. Formwise checks each form bar against the abilities you know and fills the empty slots when you ask.", "features": [["Form bar check", "For every form you have, what you know but never placed on that form's bar (Rip on the cat bar, Ravage and Pounce on the prowl bar, Bash on the bear bar, Insect Swarm on the moonkin bar)."], ["Wrong buttons", "Buttons that can't be used in that form, like Healing Touch on the bear bar or Claw on the moonkin bar. Macros are never called wrong, so powershift macros are fine."], ["Fill on request", "/forms place or the window's button puts the missing abilities, highest rank, into the empty slots of that bar. It never overwrites a button and never works in combat."], ["One line after training", "Out of combat, when a new ability is not on its form bar yet, or a new form's bar is empty. Only about what is new, never at login."], ["Follows your client", "The first time you shift or prowl out of combat it notes which bar the form really uses, so a client that keeps you on the cat bar while stealthed is handled too."]], "commands": [["/forms", "Open the form bar check"], ["/forms list", "What is missing, in chat"], ["/forms place [cat|prowl|bear|moonkin|all]", "Fill empty slots with missing abilities"], ["/forms ignore <form> <spell>", "Stop asking about one ability"], ["/forms notes on|off", "The line after training"], ["/forms off|on", "Pause or resume on this character"]], "faq": [["Good to know", "For druids only; on other characters it stays silent. Spells are matched by spell id, so it works in any client language. Old ranks count as placed (Rankwise handles ranks). Don't want Cower on your cat bar? /forms ignore cat Cower and it stops asking."]]},
  {"slug": "patchbook", "name": "Patchbook", "color": "#d9a441", "tag": "For gold and crafting", "short": "Remembers the prices your client showed you and tells you when a hotfix quietly changed a vendor price, merchant or trainer cost, or recipe.", "title": "Patchbook – what changed without a patch note? | WoW: Forever", "lead": "Golem Hearts went from 2g 50s to 50s at the vendor, and nobody told you until you had already bought a stack. Patchbook keeps a dated log of every price, item level and recipe change your own client has seen, and tells you when one touches your bags.", "why": "Forever changes prices in hotfixes, often without notes, and players only find out after the gold is gone. Patchbook gives you your own record: what changed, when you noticed, and what it cost you.", "features": [["Sell prices of your items", "Bags, bank, equipped and hovered items: a changed vendor price, item level or required level is logged with the day it was noticed."], ["What it cost you", "\"Golem Heart: sells for 50s, was 2g 50s (-80%). You hold 35: -70g.\""], ["Merchants and trainers", "Prices remembered per NPC; changes are shown per item with old price, new price and percentage."], ["Recipes", "Opening a profession window remembers every recipe's materials and logs any change."], ["No false alarms", "A value is believed only when read twice, and a whole merchant moving by a reputation discount step stays quiet."], ["Forum report", "A Markdown table of changes to copy for the forums or a bug report, without player names."]], "commands": [["/pb", "Open the change log"], ["/pb recent [n]", "Newest changes in chat"], ["/pb item <name>", "History of one item"], ["/pb watch <item>", "Get a line when this item changes"], ["/pb report", "Copyable Markdown report"], ["/pb alerts|auto|tooltip|sound on|off", "Chat lines, auto-open, tooltips, sound"], ["/pb off|on", "Pause or resume on this character"]], "faq": [["Does it know old prices?", "No. It learns from the moment you install it, and nothing is shipped with it."], ["When does it tell me?", "Never at login or in combat: the next time you open a merchant, bank, auction house, mailbox, trainer or profession window."]]},
  {"slug": "lootward", "name": "Lootward", "color": "#4f8fd9", "tag": "For groups and raids", "short": "Notices when the leader switches to Master Loot or Free for All mid-fight or right after a kill, keeps who received what, and gives you a report.", "title": "Lootward – who changed the loot, and when? | WoW: Forever", "lead": "A leader can switch to Master Loot mid-fight, take the mount and switch back before anyone looks at the menu. Lootward watches the loot setting for the whole run, tells you after the fight when it changed at a suspicious moment, and keeps who received what.", "why": "With 20- and 40-player raids, many runs are led by strangers. The game hides the loot setting in a right-click menu and never says it changed. Lootward gives the members a clear record instead of an argument.", "features": [["Watches the loot setting", "Loot method, master looter and threshold from the moment you join until you leave."], ["Flags what matters", "A switch to Master Loot or Free for All in combat, during a named boss fight, within two minutes of a kill, or switched back after items were handed out."], ["After the fight, never during it", "A small card with what changed and which items were handed out since."], ["Who received what", "Won the roll, given by the master looter, or free for all, and what the looter kept."], ["Tell group on a click", "One party or raid line without names."], ["Leader's pledge", "A leader can pledge the loot setup; any change that breaks it is flagged for members with Lootward."]], "commands": [["/lw", "Open the run log"], ["/lw status", "Current loot setup"], ["/lw report", "Copyable report with times and names"], ["/lw tell", "Post the no-names line to the group"], ["/lw pledge", "Pledge the loot setup (leader)"], ["/lw auto|sound|join on|off", "Card or chat line, sound, join line"], ["/lw off|on", "Pause or resume on this character"]], "faq": [["Does it change or post anything?", "No. It never touches the loot setting or rolls, and posts to the group only when you click."], ["Is a flag proof of ninja looting?", "No. It is a fact with a time; the leader may have had a reason. Talk to the group first."]]},
  {"slug": "gapwise", "name": "Gapwise", "color": "#6fbf73", "tag": "For groups and leveling", "short": "Shows before the first pull what your group's level spread does to everyone's kill XP under Forever's 12-level dungeon rule.", "title": "Gapwise – does this group cost us XP? | WoW: Forever", "lead": "Since the November hotfixes, a dungeon kill gives nobody experience when a group member is more than 12 levels above the enemy, and kill XP is shared by level. Gapwise shows it per member, per dungeon and on every enemy's tooltip, before you pull.", "why": "Helping a friend through a dungeon can quietly wipe out their XP, and nothing in the game shows it until the run is over. Gapwise makes the rule visible, so you can plan who comes along.", "features": [["Group window", "Every member's share of kill XP compared to playing solo, with the reason when it is cut. The others do not need the addon."], ["Dungeon verdict", "For the dungeon you are in or plan: which enemy levels still give XP, and the highest level that keeps full XP."], ["Learns Forever's dungeons", "Starts from the classic enemy levels and replaces them with the levels it sees inside each dungeon."], ["One quiet warning", "When someone joins or you enter a dungeon and the spread costs XP: one line, out of combat, once per situation."], ["Tooltip line", "\"no XP in this group (level 38, 12-level rule)\" on enemies, out of combat."], ["Measured, not just predicted", "/gap stats compares what your kills really gave with the model."]], "commands": [["/gap", "Open the group window"], ["/gap check", "Verdict for this group in chat"], ["/gap plan <dungeon>", "Verdict for a dungeon you plan"], ["/gap <level>", "What a helper of that level does to every dungeon"], ["/gap lfg", "Write an LFG line into your chat box"], ["/gap tell", "Post the verdict to party, without names"], ["/gap stats", "Real kill XP against the model"], ["/gap off|on", "Pause or resume on this character"]], "faq": [["Does quest XP change?", "No. Grouping only changes kill XP, and that is all Gapwise talks about."], ["Are the numbers exact?", "Forever's multipliers are not published, so shares are percentages of your solo XP, and /gap stats checks them against your real kills."]]},
  {"slug": "rewindbook", "name": "Rewindbook", "color": "#8f7bd6", "tag": "For every character", "short": "Notices when a server rollback undid your progress, lists exactly what is missing, and gives you text to paste into a support ticket.", "title": "Rewindbook – what did the rollback take? | WoW: Forever", "lead": "A disconnect undoes a few minutes, profession points vanish, a flight puts the old gear back on. Rewindbook keeps a short journal of your character, notices when the server rolled you back, and lists what is missing: items with IDs, gold, experience, skill points, spells and quests.", "why": "Support asks what you lost, and the item recovery tool often does not show it. Rewindbook gives you the list, with times, so your ticket says exactly what to restore.", "features": [["A short journal", "Bags, worn items, gold, experience, levels, skill points, spells, quests, mail, trades and flights, with the time and where it happened."], ["Notices a rollback at login", "Your played time is saved with the character; if it went back, the server rolled you back."], ["While you play too", "After a loading screen or a flight it checks again, so an online rollback is not mistaken for things you used."], ["What is missing now", "Items with item IDs, gold, experience, skill points, and spells and quests from the lost minutes."], ["Your bank too", "The bank is compared with your last visit when you open it."], ["Copy ticket text", "The whole report as plain text for a support ticket."]], "commands": [["/rewind", "Open the journal and reports"], ["/rewind report", "Copyable ticket text"], ["/rewind last [n]", "Newest journal lines in chat"], ["/rewind status", "What is being watched"], ["/rewind test", "Show a sample card (nothing stored)"], ["/rewind names on|off", "Keep or leave out mail and trade names"], ["/rewind off|on", "Pause or resume on this character"]], "faq": [["Does it restore anything?", "No. It only tells you what is missing, so your support ticket can say exactly what to restore."], ["Will it spam my chat?", "No. Login is quiet unless a rollback was found, and its own played-time checks do not print in chat."]]},
  {"slug": "claimward", "name": "Claimward", "color": "#c9a227", "tag": "For questing", "short": "Guards quest turn-ins: when the reward window shows fewer choices than the quest promised, it stops you before Complete and keeps a receipt for support.", "title": "Claimward – is this quest reward window complete? | WoW: Forever", "lead": "On Forever the turn-in window sometimes shows one reward instead of three, and clicking Complete makes the loss permanent. Claimward remembers each quest's reward choices, warns you when the turn-in window is missing some, and checks that what you chose actually arrived.", "why": "Players keep losing quest rewards to this bug, and once you click Complete it cannot be undone. Claimward gives you a moment to close and talk again, and a receipt for your ticket if something still goes wrong.", "features": [["Remembers the rewards", "Choices and always-given items with item IDs, from the accept window and your quest log; same-class alts share what they saw."], ["Stops a bad turn-in", "When the window lacks a reward, a panel names what is missing and covers Complete until you decide."], ["Close and talk again", "Reopening the window brought the choices back for many players."], ["Complete anyway", "Needs a second click within five seconds, so it is always your choice."], ["Checks what arrived", "The chosen item, the fixed items and the promised gold."], ["Ticket text", "Quest ID, quest giver, zone, the choices seen before and shown now, and what is missing."]], "commands": [["/claim", "Quests in your log and receipts"], ["/claim check", "Check the open quest window"], ["/claim last [n]", "Newest receipts in chat"], ["/claim ticket [n]", "Copyable ticket text"], ["/claim test", "Show a sample panel"], ["/claim block on|off", "Cover Complete when rewards are missing"], ["/claim off|on", "Pause or resume on this character"]], "faq": [["Does it pick or complete for me?", "No. It never chooses a reward or clicks Complete; it only warns and waits for you."], ["What if a reward is just loading?", "It waits up to ten seconds before calling it missing, and only covers Complete for the first two."]]},
  {"slug": "tunebook", "name": "Tunebook", "color": "#5fb3a1", "tag": "For every class", "short": "Remembers what your own client says about your spells, talents and pet abilities, and tells you when a silent hotfix changed one.", "title": "Tunebook – which of my spells did a hotfix change? | WoW: Forever", "lead": "Touch of the Grave went from 5% to 4%, Mend Pet heals for more, and nobody wrote it down. Tunebook remembers your spells' tooltip numbers, cost, cast time, range and cooldown, and tells you when one changed for no reason on your side.", "why": "Forever tunes spells in hotfixes without notes, and players find out by playing. Tunebook keeps your own dated record, so you know what changed and when.", "features": [["Your whole spellbook", "Spells, racials, talents (also ones you have not taken) and pet abilities: tooltip numbers, cost, cast time, range and base cooldown."], ["Only unexplained changes", "Level-ups, respecs, trainers, pet changes, gear, forms and buffs move the baseline quietly instead of making entries."], ["Read twice", "A new value counts only when it reads the same 30 seconds later or in the next session."], ["Patch or hotfix", "A new client build is noted, so a patch and a hotfix are told apart."], ["Shared across characters", "The log is account-wide, and the same change seen by an alt stays one entry."], ["Report and ask", "A Markdown report without names, and Ask group / Ask guild buttons that only send on your click."]], "commands": [["/tune", "Open the change log"], ["/tune recent [n]", "Newest changes in chat"], ["/tune spell <name>", "History of one spell"], ["/tune check", "Look now"], ["/tune report", "Copyable Markdown report"], ["/tune ignore <spell>", "Stop tracking one spell"], ["/tune off|on", "Pause or resume on this character"]], "faq": [["Does it know about changes before I installed it?", "No. It learns from your own client from the moment you install it."], ["Will gear or buffs cause false alarms?", "It learns which numbers follow your gear and buffs, and only reports changes nothing on your side explains."]]},
  {"slug": "levelward", "name": "Levelward", "color": "#8fae4a", "tag": "For twinks", "short": "An XP budget for a level you want to keep: warns before a quest would push you past your cap and covers Complete until you decide.", "title": "Levelward – stay at level 19, 29 or 39 | WoW: Forever", "lead": "Forever has no way to turn XP off, and a level can't be undone. Levelward keeps an XP budget for the level you choose, reads each quest's XP before you turn it in, and stops you when it would take you past your cap.", "why": "Twinks and players waiting for a friend lose their level to one careless turn-in. Levelward makes that a deliberate choice instead of an accident.", "features": [["Room to the cap", "How much XP you can still take, also counted in kills of your last mob."], ["Quest guard", "A quest that would pass your cap or eat into your safety margin covers Complete; 'Turn in anyway' needs a second click."], ["Quest log check", "Every quest in your log marked safe, into the margin or past the cap, plus the largest set you can still hand in."], ["Learns your XP sources", "Kills, discoveries, quests and battlegrounds."], ["Quiet warnings", "Once each, out of combat: three kills left, 25% and 10% of the level, battleground or dungeon entry with little room."], ["Every character", "Each character's cap and room in one list."]], "commands": [["/lvw", "Open the window"], ["/lvw cap <level>|here|off", "Set or clear your cap"], ["/lvw margin <XP>|<n>%", "Safety margin before the cap"], ["/lvw quests", "Which log quests are safe"], ["/lvw alts", "Every character's cap and room"], ["/lvw off|on", "Pause or resume on this character"]], "faq": [["Can it stop kill or battleground XP?", "No. It can only warn for those; it guards quest turn-ins, where you choose."], ["Does it turn in quests for me?", "No. It never clicks Complete; it only covers it until you decide."]]},
  {"slug": "respecwise", "name": "Respecwise", "color": "#9b6fd1", "tag": "For every class", "short": "A respec price clock: what your next talent reset costs, when the price drops a step, and what waiting would save.", "title": "Respecwise – when does my respec get cheaper? | WoW: Forever", "lead": "On Forever the respec price drops one step a week after your last reset, and both specs share it. Respecwise keeps that clock for each character, shows the price and the savings right under the trainer's popup, and keeps receipts.", "why": "Weekly class tuning makes people respec often, and the price rule is confusing. Respecwise tells you the price now, the next step and its date, before you click Accept.", "features": [["Price clock", "Price now, each step down with its date, and when it is back at the bottom."], ["Advisor under the popup", "This price, the next one, and 'saves 5g in 2d 5h'."], ["Dual spec and legacy", "Warns that both specs share the price and adds up the full legacy-with-Talented cost."], ["Learns the rule", "Every price it sees narrows the step length; a hotfixed rule is noticed."], ["Plans and receipts", "When can I afford n resets; what did I pay and what build did I leave."], ["Every character", "Prices and dates for all your alts."]], "commands": [["/rsp", "Open the window"], ["/rsp status", "Price now and the next step"], ["/rsp when <gold>", "When the price falls to this"], ["/rsp plan <n>", "Cost of n resets over time"], ["/rsp history", "Receipts"], ["/rsp alts", "Every character's price"], ["/rsp off|on", "Pause or resume on this character"]], "faq": [["Does it click Accept for me?", "No. It only shows the price and the savings; the choice stays yours."], ["Is the weekly step certain?", "It is what players report. Respecwise checks it against every price it sees and corrects itself."]]},
  {"slug": "coinward", "name": "Coinward", "color": "#d4a017", "tag": "For your account's safety", "short": "Stops gold from strangers at the mailbox and the trade window until you decide to return, trust or take it, and keeps a record for an appeal.", "title": "Coinward – who just sent you that gold? | WoW: Forever", "lead": "On Forever, gold from a flagged seller can get you suspended, and Open All sweeps it in without asking. Coinward covers Open All and the coin button when a stranger mails you gold, covers Trade when a stranger gives gold for nothing, and keeps a record you can copy into an appeal.", "why": "Players have been suspended over troll gold taken by Open All and over tips from gold farmers. Coinward turns that gold into a choice you make on purpose, and gives you a record if you ever have to explain it.", "features": [["Mailbox guard", "Gold from someone who is not you, your alt, a friend, a guild mate or a trusted name covers Open All and the coin button."], ["Return, Trust or Take", "Return and Take need a second click and re-read the mail first; auction, system, COD and returned mail pass straight through."], ["Trade guard", "A stranger giving gold at or above your limit (1g by default) for nothing covers Trade until you accept on purpose."], ["Record for an appeal", "Arrivals, returns, takes (also by Open All or other addons), trades with gold and gold you sent, as copyable text."], ["COD heads-up", "Warns when you have sent many COD mails in a day."], ["Never acts alone", "It only covers buttons; every return, take or accept is your click."]], "commands": [["/cw", "Open the window"], ["/cw report [days]", "Copyable record"], ["/cw trust <name>", "Let this name's gold through"], ["/cw trade <gold>", "Trade guard limit"], ["/cw cod <n>|off", "COD heads-up"], ["/cw off|on", "Pause or resume on this character"]], "faq": [["Will this stop a suspension?", "It cannot promise that. It makes stranger gold a deliberate choice and keeps a record for an appeal."], ["Does it return mail by itself?", "No. Return and Take are your clicks, each confirmed twice."]]},
  {"slug": "setward", "name": "Setward", "color": "#4fa36b", "tag": "For your gear", "short": "Tooltips say which set bonus an item would break or complete, and a swap-back card appears when an upgrade quietly cost you a bonus.", "title": "Setward – will this item break my set bonus? | WoW: Forever", "lead": "The epic PvP boots don't count toward the blue PvP set, and players have traded 40 attack power for six agility without noticing. Setward reads your sets from the game itself and tells you, on the tooltip, which bonus an item would break or complete.", "why": "Set bonuses on Forever were reworked and old lists are wrong. Setward reads them from your own client, warns before you lose one, and offers to swap back if you already did.", "features": [["Tooltip warning", "'Breaks Lieutenant Commander's Battlegear (2): +20 Stamina', or which bonus it completes."], ["Per slot", "Rings, trinkets and one-handers get a line per slot, and the safe slot is named."], ["Swap-back card", "After a swap that cost a bonus: Swap back (it re-checks the exact old copy, enchant included) or Keep."], ["Every set you own", "Worn, bagged or banked pieces, bonuses on or off, the next bonus and what is missing."], ["No set data shipped", "Reads the game's own tooltips, so it follows Forever's changes and works in any locale."], ["Quiet", "No chat at all, sound off by default, nothing moves without your click."]], "commands": [["/setward", "Your sets"], ["/setward check", "Check what you wear now"], ["/setward back", "Swap back the last lost piece"], ["/setward ignore <set>", "No alerts for this set"], ["/setward tooltip on|off", "Tooltip lines"], ["/setward off|on", "Pause or resume on this character"]], "faq": [["Does it change my gear by itself?", "No. Gear moves only when you click Swap back or Wear best piece, and never in combat."], ["Does it know Forever's new tier bonuses?", "It reads them from your client's own tooltips, so yes, as the game shows them."]]},
  {"slug": "benchwise", "name": "Benchwise", "color": "#c06c3e", "tag": "For raid leaders", "short": "Who sits tonight? A fair, explained bench rotation for Forever's fixed-size raids, with role minimums, lockout checks and a confirmable ledger.", "title": "Benchwise – who sits tonight? | WoW: Forever", "lead": "Forever's raids have fixed sizes: Barrow Deeps 10, Hyjal 20, Onyxia 40. When 11 people show up, someone sits, and that is where the drama starts. Benchwise picks fairly, gives every call a reason, and remembers it for next time.", "why": "Being the eleventh person is a sore point on Forever. A rule everyone can see, with tank and healer minimums and a short note for each player, takes the guesswork and the arguments out of the bench.", "features": [["Fair order", "Tank and healer minimums first, then who sat last time, then who sat most of their nights, then attendance; a daily tie-break settles the rest."], ["A reason for each call", "Everyone can see why they play or sit tonight."], ["Leader overrides", "Core players, volunteers to sit, absent tonight, and the leader's own call."], ["Lockout check", "One click asks other Benchwise users for their save, so nobody saved elsewhere is invited."], ["No-shows and big nights", "Swap a no-show for the next player up, or split a large pool into two groups."], ["On your click only", "Whispers, a raid or guild announcement and invites; a night counts only after a two-click Confirm, with Undo."]], "commands": [["/bench", "Open the planner"], ["/bench new barrow|hyjal|onyxia", "Start tonight's raid"], ["/bench guild", "Add online level-60 guild members"], ["/bench plan", "Who plays and who sits"], ["/bench lockouts", "Ask for saves"], ["/bench confirm", "Record the night (twice)"], ["/bench off|on", "Pause or resume"]], "faq": [["Does it invite or whisper by itself?", "No. Whispers, announcements and invites happen only on your click, out of combat."], ["Do the others need the addon?", "Only for the lockout check. The plan and the ledger work for the leader alone."]]},
  {"slug": "mogward", "name": "Mogward", "color": "#8e5bc7", "tag": "For collectors", "short": "Guards transmog looks you have not really collected: tooltips say why a look isn't saved yet, warnings before you sell or delete one, and a record for a ticket.", "title": "Mogward – is this transmog look really collected? | WoW: Forever", "lead": "On Forever a look can be announced but never saved, because you hadn't trained the weapon skill, can't wear the armor type yet, or the set piece slipped out of your collection. Mogward checks with the game's collection data and stops you before you sell or delete a look you would lose.", "why": "Players keep finding looks missing that they thought were collected, and a vendored tabard can't be brought back. Mogward tells you what's really saved and why, and keeps a record you can paste into a ticket.", "features": [["Tooltip truth", "Collected, new, 'not saved until you learn Two-Handed Swords', collectable at level 40, or for an alt."], ["Checks the announcement", "Every 'added to your collection' message is re-checked; a look that didn't stick is recorded."], ["Sell and delete guard", "A buy-back card after selling an uncollected look, and a warning beside the delete box."], ["Looks to keep", "Your bags and bank as last seen, with Wear to collect (a second click for items that bind)."], ["Skill and level notes", "One line when a new skill or level makes items you kept collectable."], ["Ticket report", "Item IDs and appearance source IDs as plain text."]], "commands": [["/mw", "Looks to keep"], ["/mw report", "Copyable record"], ["/mw tooltip on|off", "Tooltip lines"], ["/mw off|on", "Pause or resume on this character"]], "faq": [["Does it sell, buy or equip by itself?", "No. Buy back and Wear happen only on your click, out of combat."], ["Does it send anything?", "No chat and no addon messages at all."]]},
  {"slug": "stackwise", "name": "Stackwise", "color": "#3f8fbf", "tag": "For raid night", "short": "Will this elixir, flask, scroll, juju or food actually do anything right now? A tooltip verdict under Forever's stacking rules, checked against your own character sheet.", "title": "Stackwise – will this elixir stack? | WoW: Forever", "lead": "Forever changed how consumables stack: one flask, only the highest buff per stat (class buffs included), one Well Fed, one alcohol. The guides disagree, and raid consumables cost real gold. Stackwise tells you on the tooltip whether an item adds anything, and checks your character sheet after each use.", "why": "Raid nights cost 100+ gold in consumables, and a wasted elixir is gold thrown away. Stackwise answers the stacking question before you drink, and learns how this client really stacks.", "features": [["Tooltip verdict", "'Adds +40 Attack Power', 'wasted: Elixir of the Mongoose already counts', 'partly wasted', 'replaces Well Fed (12m left)'."], ["Shared cooldowns", "Potions, runes and healthstones show their shared cooldown."], ["Checks your sheet", "After each use, out of combat, it compares your character sheet and learns how stacking really works here."], ["Your buffs and bags", "Which buff counts and which is wasted, and a verdict for every consumable in your bags."], ["Use selected", "A secure button that works only on your click, out of combat, and re-checks the exact item."], ["Reads the client", "Amounts come from your own tooltips; nothing is hard-coded."]], "commands": [["/stk", "Open the window"], ["/stk check", "Your buffs now"], ["/stk bags", "Verdicts for your bags"], ["/stk log", "Recent receipts"], ["/stk rules", "The stacking rules it uses"], ["/stk off|on", "Pause or resume on this character"]], "faq": [["Does it drink anything by itself?", "No. Use selected works only on your click, out of combat."], ["What if the rules change?", "Its sheet check after each use learns what this client really does."]]},
  {"slug": "batchwise", "name": "Batchwise", "color": "#b8860b", "tag": "For crafters", "short": "Watches 'Create All' batches: how many you can make and how long it takes, why a batch stopped early, and a check that every finished craft gave its item.", "title": "Batchwise – did my Create All batch finish? | WoW: Forever", "lead": "Crafts on Forever can take a minute each and need a station, so players press Create All and walk away, then come back to a batch that stopped after three. Batchwise plans the batch, tells you when and why it stopped, and checks that every finished craft actually gave its item.", "why": "Twenty crafts can take twenty minutes. Batchwise tells you before you start whether the bags and materials will last, and keeps a receipt with ticket text if a craft eats the materials without giving the item.", "features": [["Plan line", "Materials for how many, how many results fit in your bags, the time for the whole batch and whether the station is there."], ["Progress", "Time left, from craft times measured per recipe."], ["Why it stopped", "Bags full, out of materials, moved, away from the station, combat, window closed or interrupted."], ["Done alert", "One chat line, an optional sound and taskbar flash, after combat if needed."], ["Per-craft check", "Each finished craft gave its item and no materials vanished; problems get a receipt."], ["Ticket text", "Copyable text for a support ticket."]], "commands": [["/bw", "Receipts window"], ["/bw plan", "Plan for the selected recipe"], ["/bw log [n]", "Recent batches"], ["/bw ticket [n]", "Copyable ticket text"], ["/bw sound|flash on|off", "Done alerts"], ["/bw off|on", "Pause or resume on this character"]], "faq": [["Does it craft for me?", "No. It never crafts, clicks or stops anything; it only watches and reports."], ["Will it blame the game for a loot or mail change?", "No. It skips the check if loot, mail, a vendor, trade or the bank touched your bags during the batch."]]},
  {"slug": "deedbook", "name": "Deedbook", "color": "#8b1e3f", "tag": "For everyone", "short": "Shows which of your addons whispered, invited, traded or posted in your name, to whom, and whether you clicked first. Flags the chat-scanning bot pattern.", "title": "Deedbook – which addon is whispering and inviting people? | WoW: Forever", "lead": "Players on Forever get silenced for automated whispers and invites and cannot tell which addon did it. Deedbook keeps a record of every outgoing action your addons take in your name, names the addon, and says whether you clicked first.", "why": "The game's own 'an AddOn was blocked' message often names the wrong addon, and forum threads like 'I'm auto inviting people' end without an answer. Deedbook sends nothing and blocks nothing; it only writes down who called what.", "features": [["Per-addon record", "Whispers, invites, kicks, trades, channel posts, mail, deleted items and more, each with the addon that made the call."], ["How it started", "After your click, typed, queued, or on its own."], ["Who the target is", "Your alt, group, friend, guild or stranger; unknown while lists load."], ["Bot-pattern flag", "An automatic whisper, invite or trade to a stranger right after they spoke in public chat."], ["Blocked-action log", "The game's own blame messages, collected."], ["Turn off", "A two-click switch for an addon on this character, refused in combat."]], "commands": [["/deeds", "The window"], ["/deeds log [n]", "Recent actions"], ["/deeds addon <name>", "One addon's actions"], ["/deeds report", "Copyable report, names left out"], ["/deeds trust <addon>", "Stop flagging an addon"], ["/deeds off|on", "Pause or resume"]], "faq": [["Does it block anything?", "No. It only records after the fact; it never stops, sends or clicks anything."], ["Does it record what I type myself?", "Only if you turn on /deeds mine on. The game's own windows count as you."]]},
  {"slug": "passwise", "name": "Passwise", "color": "#6a3fa0", "tag": "For groups", "short": "Keeps your 2-hour BoP loot trade window in view: time left, who rolled, who it was promised to, a warning before it closes and a one-click put-in.", "title": "Passwise – who is this item for, and how long can you still trade it? | WoW: Forever", "lead": "A Bind on Pickup item looted in a group can still be traded to eligible players for a limited time. Passwise lists those items with the time left, remembers who rolled and who it was promised to, and warns you before the window closes.", "why": "PUGs expect the winner of an unneeded item to trade it on, but the game forgets who it was for and never warns. Once the window closes, the item is yours for good.", "features": [["Tradeable loot", "Every bag item with the trade line, with time left."], ["The drop", "Boss, zone, rolls and who was in the group."], ["Promise or offer", "To a name or your target, or offered to the group."], ["One-click put-in", "Next to the trade window, after re-checking it is the same item."], ["Warnings", "20 and 5 minutes before a promised item's window ends, never in combat."], ["Proof", "'Handed to' only when the item was in a completed trade."]], "commands": [["/pw", "The window"], ["/pw list", "Tradeable items"], ["/pw promise <n> <name|target>", "Promise an item"], ["/pw offer <n>", "Offer it to the group"], ["/pw warn <min>", "Warning time"], ["/pw off|on", "Pause or resume"]], "faq": [["Does it decide who can receive the item?", "No. The game decides eligibility; Passwise only remembers who was there."], ["Does it post anything by itself?", "No. Whispers and offer posts go out only on your click."]]},
  {"slug": "tallywise", "name": "Tallywise", "color": "#3f8f5a", "tag": "For levelling", "short": "Adds up what all your quests need per item. Two quests at 10/10 with one stack of 10 is '10 short', and the quest window warns before a turn-in takes what another quest needs.", "title": "Tallywise – do you really have enough for every quest? | WoW: Forever", "lead": "Two quests that both ask for 10 Linen Cloth both show 10/10 with only 10 in your bags. Turn one in and the other drops back to 0/10. Tallywise adds up what every quest in your log needs and tells you before the turn-in.", "why": "Forever quest logs sit at 40/40, so more quests share the same items, and a turn-in can even take a quest item another quest gave you. Your quest tracker never warns you.", "features": [["Shared items", "Total needed, what you have and how many you are short, per item."], ["Turn-in warning", "A note beside the quest window names the quest that will lose progress or its quest item."], ["Tooltips", "Every quest that needs the item, with the shortfall."], ["Plan ahead", "/tally if <quest> shows what a turn-in would take."], ["Quiet alerts", "One line out of combat when an item looks done but is short, and when you have enough."], ["Read-only", "It never clicks, blocks or sends anything."]], "commands": [["/tally", "The window"], ["/tally list", "Shared items in chat"], ["/tally if <quest>", "What a turn-in would take"], ["/tally mute <item>", "Ignore an item"], ["/tally tooltip|panel|alert on|off", "Turn parts off"], ["/tally off|on", "Pause or resume"]], "faq": [["Does it stop me turning in?", "No. It only warns; you decide."], ["What about items the quest log cannot see?", "An item a quest gave you that is neither an objective nor a usable quest item is invisible to addons, so it cannot be warned about."]]},
  {"slug": "queuewise", "name": "Queuewise", "color": "#2f7f9a", "tag": "For PvP", "short": "Learns how long your own battleground queues take and tells you how long you most likely have before the pop, so you can leave the battlemaster room.", "title": "Queuewise – can I leave the battlemaster room? | WoW: Forever", "lead": "Battleground queues on Forever can take a long time, and players sit in the battlemaster room staring at the wall or go AFK and miss the pop. Queuewise learns from your own queues and tells you how long you most likely have.", "why": "The game's estimate is not trusted, and waits differ by battleground, bracket, faction and time of day. Queuewise keeps your own history and says honestly when there is not enough of it yet.", "features": [["Your own history", "Every queue: battleground, bracket, faction, alone or group, hour, the game's estimate and the real wait."], ["Honest estimate", "Uses the time you have already waited; says 'not enough history' instead of guessing."], ["Queue card", "Usual wait and 'you most likely have at least N min', never in combat, closes on Esc."], ["Missed invites", "Counted only when the invite really ran out; optional sound and flash before it expires."], ["Planning", "/qw plan <min> gives the chance of a pop within that time."], ["Guild sharing", "Opt-in, pop times only, no names."]], "commands": [["/qw", "The window"], ["/qw status", "Current queues and Deserter time"], ["/qw plan <min>", "Chance of a pop within N minutes"], ["/qw history", "Per-battleground history"], ["/qw auto|nag|share on|off", "Card, reminders, guild sharing"], ["/qw off|on", "Pause or resume"]], "faq": [["Does it accept or leave queues?", "No. It only reads the queue status; it never accepts, declines or leaves."], ["Does it send anything?", "Only if you turn on guild sharing, and then just the battleground, bracket, faction and wait, with no names."]]},
  {"slug": "oddsbook", "name": "Oddsbook", "color": "#a0782c", "tag": "For farmers", "short": "Bad luck, or did the drop rate change? Counts your loot and gathers and compares then vs now, first hour vs later, or a guide's rate, with exact statistics.", "title": "Oddsbook – bad luck, or did the drop rate change? | WoW: Forever", "lead": "Since the hotfixes, Forever players keep asking whether a dry farm is a quiet nerf or just luck. Oddsbook counts every corpse, skinning, pick pocket, gather and fishing catch once, and answers with exact statistics and the counts behind every number.", "why": "Changes land without patch notes, so players cannot trust their memory of old rates. Oddsbook keeps the record and tells you plainly when there is not enough data yet.", "features": [["Then vs now", "The rate before a day you pick against the rate since, corrected when many items are compared."], ["First hour vs later", "Tests the 'drops stop after an hour' theory on your own sessions."], ["A guide's rate", "/odds expect <item> <percent> checks your numbers against it."], ["Dry streaks", "How rare your current dry spell is."], ["Gather yield", "How often a node gives a single herb or ore."], ["Copy report", "Plain text with the counts, for a forum post or a ticket."]], "commands": [["/odds", "The window"], ["/odds <creature, node or item>", "One source or item"], ["/odds since today|3d|7d|12-08", "Pick the split day"], ["/odds expect <item> <percent|off>", "Compare with a guide's rate"], ["/odds report [name]", "Copyable report"], ["/odds off|on", "Pause or resume"]], "faq": [["Can it prove a nerf?", "No. It says how often luck alone would give a gap that big, and shows the counts, so you can judge."], ["Does it count quest items fairly?", "Only corpses looted while a quest still needed the item count, because the game hides it otherwise."]]},
  {"slug": "resistwise", "name": "Resistwise", "color": "#c0452a", "tag": "For raiders", "short": "Fire resistance for Onyxia and more: your total per school, the most you can reach with items you already own, and the swaps that get you there.", "title": "Resistwise – how much fire resistance can I reach for Onyxia? | WoW: Forever", "lead": "Blizzard's raid overview says to build fire resistance before Onyxia, but nobody gives a number and the character panel only shows your current total. Resistwise plans it from the items you already own.", "why": "Resistance gear is scattered across bags and bank, rings and trinkets come in pairs, and weapons come as sets. Resistwise works out the best combination per school and tells you which item each swap replaces.", "features": [["Total per school", "Fire, Frost, Nature, Shadow and Arcane, split into gear and other sources."], ["Best you can reach", "From equipped items, bags and your bank as of your last visit."], ["Swaps", "Biggest gain first, each naming the item it replaces and where the new one is."], ["Targets", "/resist target fire 100: how many swaps reach it, or the most you can get."], ["Group check", "The leader asks; players who turned sharing on reply with their numbers."], ["Tooltips", "A resistance line on items, compared with what you wear now."]], "commands": [["/resist", "The window"], ["/resist fire|frost|nature|shadow|arcane", "The plan in chat"], ["/resist target <school> <n|off>", "Set a target"], ["/resist ask", "Group check"], ["/resist share on|off", "Answer group checks"], ["/resist off|on", "Pause or resume"]], "faq": [["Does it equip anything?", "No. It only plans; you make the swaps."], ["How much fire resistance does Onyxia need?", "Forever has not published a number. Resistwise shows your options and lets your raid set its own target."]]},
  {"slug": "holdline", "name": "Holdline", "color": "#5a7fb0", "tag": "For tanks", "short": "How far are you from 440 defense? Your defense now, the cheapest swaps from your bags and bank to reach the target, and what each swap costs.", "title": "Holdline – how do I reach 440 defense as a tank? | WoW: Forever", "lead": "Since the raids opened, guilds ask their tanks for 440 defense, the classic number at which a level-63 boss can no longer crit you. The character panel shows your defense, but not how far you are, which items you already own would close the gap, or what you give up for them. Holdline shows all three.", "why": "Defense gear is scattered across bags and bank, rings and trinkets come in pairs, and every swap costs stamina or threat stats. Holdline finds the set of swaps that reaches your target for the fewest lost points, and explains the Shield Block debate instead of judging you.", "features": [["Now", "Your defense out of combat, base and gear, against 440 or a target you choose (enemy level 60-63 or your own number)."], ["Cheapest route", "The swaps from bags and bank that reach the target with the fewest lost points, each with the stamina, hit and avoidance it costs or adds."], ["Best per slot", "The most defense each slot can get from what you own, and the most you can reach in total."], ["Deflection enchants", "Bracer and necklace Deflection give +5 Defense each since the December 9 hotfix; Holdline suggests them where missing."], ["Attack table", "An estimated miss, dodge, parry, block, crit and crushing table against the chosen enemy, with Shield Block for warriors."], ["Tooltips", "Items with defense show the value and the gain over what you wear in that slot."]], "commands": [["/holdline", "The window (also /hold if free)"], ["/holdline plan", "The plan in chat"], ["/holdline table", "The attack table in chat"], ["/holdline target <n|off>", "Set your own target"], ["/holdline level <60-63>", "Enemy level"]], "faq": [["Does it equip anything?", "No. It only plans; you make the swaps."], ["Is 440 really needed?", "Guilds disagree, because Shield Block can push crits off the table. Holdline shows both views and leaves the choice to you."], ["Can it check other tanks?", "No. Another player's base defense and talents cannot be read, so any number would be a guess."]]},
  {"slug": "realwise", "name": "Realwise", "color": "#8a6d2a", "tag": "For alts", "short": "Tarnished Undermine Reals: which level 55+ bosses still pay you today, per character, how many you would lose over the cap, and how many days until your goal.", "title": "Realwise – which bosses still drop a Real for me today? | WoW: Forever", "lead": "Tarnished Undermine Reals drop once per boss per day, there is a cap, and every character earns them separately. Realwise keeps track of which bosses have paid you today and how long until you can afford what you are saving for.", "why": "Players on the forum count Reals by hand across five kinds of currency and several alts. Realwise learns the bosses from your own loot and keeps the paid state across reloads and the daily reset.", "features": [["Today", "Bosses that paid you today and those still open, per dungeon, with the time to reset."], ["Cap check", "Your balance, the cap and how many open Reals would be lost over it."], ["Characters", "Each character's balance, open Reals and goals."], ["Vendor", "Prices from the vendor's own list; set goals from the window."], ["Pace", "Days to each goal at your pace, once there are 3 finished days."], ["Tooltips", "Price and who can afford it on vendor items; paid today or not on known bosses."]], "commands": [["/reals", "The window"], ["/reals today", "Open bosses in chat"], ["/reals alts", "Your characters"], ["/reals goal <item>", "Save for an item"], ["/reals notify|tooltip on|off", "Chat notes and tooltips"], ["/reals off|on", "Pause or resume"]], "faq": [["Does it loot or buy for me?", "No. It only reads loot, your balance and the vendor list."], ["Why is a boss missing?", "A boss is learned the first time its loot offers you a Real."]]},
  {"slug": "hailwise", "name": "Hailwise", "color": "#3a7bbf", "tag": "For questing", "short": "Should you take that invite? A card under the group invite says, for each of your quests here, whether a group helps, plus polite one-click replies.", "title": "Hailwise – should I take that group invite? | WoW: Forever", "lead": "Forever shares kill credit in a group, hands out quest drops round-robin so everyone still needs their own, and never shares things you click or gather. The game never explains this, so people invite and decline in silence. Hailwise explains it at the moment of the invite.", "why": "Forum threads describe silent invites, silent declines and players who kill their mobs and leave without a word. Hailwise gives both sides the facts and a polite word, without ever acting for you.", "features": [["Invite card", "Under the game's invite popup: the inviter, and for each of your quests in this zone whether a group helps."], ["Polite replies", "Three editable replies (Almost done / Just farming / Half AFK) whispered on a click; you still decline with the game's button."], ["Ask first", "/hw ask whispers your target before you invite; an Invite button appears when they answer."], ["Quest view", "Your quests here with a verdict each and a short explanation of the sharing rules."], ["Tooltip", "'Fighting your quest mob' on players."], ["Thank-you nudge", "One quiet line when the quests you grouped for are done."]], "commands": [["/hw", "The window"], ["/hw ask [name]", "Whisper before inviting"], ["/hw replies", "Your reply texts"], ["/hw reply <1-3> <text>", "Edit a reply"], ["/hw card|tooltip|nudge on|off", "Turn parts off"], ["/hw off|on", "Pause or resume"]], "faq": [["Does it accept or decline for me?", "No. Accepting and declining stay the game's own buttons; Hailwise only whispers on your click."], ["Does it invite anyone by itself?", "No. It invites only when you click its Invite button."]]},
  {"slug": "stowwise", "name": "Stowwise", "color": "#6b8e3a", "tag": "For everyone", "short": "Where is my bag space going? Shows in slots how much room you can make right now: merges, special bags, grays, quest items you no longer need and trade goods only your alts use.", "title": "Stowwise – where is my bag space going? | WoW: Forever", "lead": "Quest items fill whole rows, gatherers who don't craft carry stacks of herbs and ore, and the reagent bag confuses people. Stowwise tells you, in slots, how much room you can make right now and how.", "why": "Bag replacements sort and show items, but none tells you which stacks are dead weight. Stowwise checks quest items against your own log and trade goods against your and your alts' professions, and never moves anything itself.", "features": [["Merges", "Partial stacks you can combine, never across soulbound and unbound copies."], ["Special bags", "Items that fit an emptier reagent bag, herb pouch or soul bag."], ["Quest items", "Still needed, collected for the turn-in, starts a quest, or not named by any quest in your log."], ["Alt goods", "Trade goods none of your professions uses, and which alt does."], ["Mail and bank", "Whether the inbox fits your bags; deposits that need no new bank slot."], ["Fill warning", "One quiet line when your bags will be full within about 10 minutes."]], "commands": [["/stow", "The window"], ["/stow list", "Room you can make, in chat"], ["/stow mail", "Will the inbox fit?"], ["/stow bank", "Bank space and deposits"], ["/stow warn on|off|<n>", "Fill warning"], ["/stow off|on", "Pause or resume"]], "faq": [["Does it move or sell anything?", "No. It only reads your bags, mail and bank and tells you what you could do."], ["Why is a quest item 'unknown'?", "Until your quest log has loaded, Stowwise never claims an item is unused."]]},
  {"slug": "trainward", "name": "Trainward", "color": "#9a4a2a", "tag": "For levelling", "short": "See mob trains coming before they turn on you: a card when creatures chasing another player head your way, and a log of fights that started right after one.", "title": "Trainward – see mob trains coming before they turn on you | WoW: Forever", "lead": "On Forever, creatures chasing another player can turn on you when they pass, when the runner feigns or vanishes, or when they leash back. Players call it drive-by or social aggro. Trainward reads enemy nameplates out of combat and warns you in time.", "why": "Threat and aggro-range addons only look at your own pulls. Trainward watches the trains of others, keeps a neutral log with the evidence, and says plainly when a fight right after a train may be a coincidence.", "features": [["Train card", "When 4 or more creatures in combat chase a player outside your group: how many, who they chase, whether they are close."], ["Tagged or loose", "Says if the mobs are tagged by someone else, lost their runner, or already target you."], ["Incident log", "A fight that starts right after a nearby train is logged with time, place and evidence."], ["Ticket text", "/trains report gives copyable plain text for a ticket."], ["Tooltips", "How often a player was chased by trains near you, with 'may be a coincidence'."], ["Quiet", "Out of combat only; off in battlegrounds, arenas and (by default) dungeons."]], "commands": [["/trains", "The window"], ["/trains status", "What is being watched"], ["/trains log", "Incidents"], ["/trains report [n]", "Copyable ticket text"], ["/trains size <2-8>", "Train size (default 4)"], ["/trains off|on", "Pause or resume"]], "faq": [["Does it send or report anything by itself?", "No. The report is local text you can copy; nothing is ever sent."], ["Can it prove someone trained me on purpose?", "No. It cannot tell who pulled the creatures or why, and it says so."]]},
  {"slug": "pitchwise", "name": "Pitchwise", "color": "#b5822f", "tag": "For endgame", "short": "A readiness card and one honest application line for raid and endgame pick-up groups, built from what your own character really has.", "title": "Pitchwise – a readiness card and an honest LFG line | WoW: Forever", "lead": "Pick-up leaders ask the same questions: set pieces, flasks, attunement, lockout. Forever has no armory, so the applicant has to answer them. Pitchwise reads your own character and builds one line from confirmed facts only.", "why": "Gear-check addons serve the raid leader and inspect others. Pitchwise serves the applicant: it tells you what blocks you, what to sort first, and writes the line for you, leaving out anything it cannot confirm.", "features": [["Readiness card", "For Onyxia, Barrow Deeps, Hyjal, UBRS, Scholomance, Stratholme, Dire Maul, BRD and LBRS: blockers, things to fix first, things that help."], ["Honest line", "Role, class, item level, set pieces, attunement, lockout, consumables, fire resistance: unknown parts are left out."], ["One click", "Puts the line in the chat box as a whisper, a reply or plain text; you press Enter. It never overwrites what you typed."], ["Alts", "Every character's readiness for a place, as of its last login."], ["Parts", "Turn any part of the line on or off, add a short note."], ["Quiet", "Reads only your own character, out of combat."]], "commands": [["/pitch", "The window"], ["/pitch <ony|barrow|hyjal|ubrs|…>", "Choose a place"], ["/pitch line", "Print the line"], ["/pitch t | r | w <name>", "Whisper your target, reply, or whisper a name"], ["/pitch role tank|heal|dps|auto", "Your role"], ["/pitch alts", "Readiness of all characters"]], "faq": [["Does it send anything by itself?", "No. It only puts the line in the chat box; you decide whether to send it."], ["Why is something missing from my line?", "Pitchwise leaves out anything it cannot confirm, such as an item still loading."]]},
  {"slug": "rulewise", "name": "Rulewise", "color": "#7a4fa0", "tag": "For new players", "short": "What does Forever do differently here? A dated rulebook of the ways Forever differs from Classic, each note shown once, when the rule starts to matter to you.", "title": "Rulewise – what does Forever do differently here? | WoW: Forever", "lead": "New and returning players keep asking whether something is a bug or intended: no XP in a dungeon, no XP from marks, a respec that got cheaper. Rulewise explains the Forever rule at the moment it starts to affect you, with how sure the information is and where it comes from.", "why": "Other Forever addons mark changed quests, items and spells. Rulewise explains the rules in context, says honestly when a note rests only on player reports, and adds a line about your own situation where the game can tell.", "features": [["16 notes", "Dungeon XP rule, trade window, Need on BoE, keys, Reals, world buffs, raid lockouts, respec prices, writs, crates, hotfixes, reagent bag and more."], ["At the right moment", "Entering a dungeon or raid, a BoE roll, the talent-reset popup, full bags, levels 40, 55 and 60. Never at login or /reload."], ["Honest sources", "Each note says whether it is confirmed, from guides or only from player reports, cites its thread and says when it may be outdated."], ["Your situation", "The level gap in your group, your saved raids, the respec price you saw last time, your reagent bag."], ["Rulebook", "All notes by topic; /rules soon shows what is coming in the next 10 levels."], ["Once only", "Each note shows once per account, out of combat."]], "commands": [["/rules", "The rulebook"], ["/rules soon", "Rules for the next 10 levels"], ["/rules find <words>", "Search the notes"], ["/rules copy <id>", "Copyable text"], ["/rules auto on|off", "Notes on their own"], ["/rules off|on", "Pause or resume"]], "faq": [["Can a note be wrong?", "Forever changes weekly. Each note shows its date, source and confidence, and warns after 60 days that it may be outdated."], ["Does it change anything in the game?", "No. It only shows its own card."]]},
  {"slug": "scrollwise", "name": "Scrollwise", "color": "#4a6fb5", "tag": "For mages", "short": "What is worth doing with my scroll pile? Comprehension scrolls by tier and slot, which imbue fits your weapon, your best familiar, and a note when a familiar is lost at a loading screen.", "title": "Scrollwise – a companion for mage Comprehension scrolls | WoW: Forever", "lead": "Every class loots enciphered scrolls, but only a mage can decipher them, each takes its own bag slot, and what comes out is an imbue for one weapon type, a familiar or a rare upgrade. Scrollwise sorts the pile for you.", "why": "Mages on the forum say the scroll system feels like inventory management. Scrollwise shows what you can decipher now, which results are worth keeping for your weapon, and your own decipher log, without guessing odds.", "features": [["By tier", "Enciphered scrolls by tier (Comprehension 1/15/50/175): count, bag slots, and decipher now or how much skill is missing."], ["Verdicts", "Whether an imbue fits your main-hand staff, dagger or sword, smaller imbues next to bigger ones, your best familiar."], ["Upgrades", "Whether you hold the base weapon for Saber, Blade or Wit."], ["Decipher log", "Your own casts, the scroll used and skill gained; unclear casts stay unresolved."], ["Familiar note", "One line when a familiar is lost at a loading screen, with the time it had left."], ["Alts", "Your mages, and non-mages carrying scrolls only a mage can use."]], "commands": [["/scroll", "The window"], ["/scroll status", "A short summary"], ["/scroll alts", "Your characters"], ["/scroll log", "Decipher log"], ["/scroll tips on|off", "Tooltip lines"], ["/scroll off|on", "Pause or resume"]], "faq": [["Does it decipher or use scrolls for me?", "No. It only reads your bags and buffs and never uses, moves or deletes items."], ["Does it work on non-mages?", "Yes. It shows the scrolls you carry and which of your mages can use them."]]},
  {"slug": "oomwise", "name": "Oomwise", "color": "#2f6fb0", "tag": "For hunters and ferals", "short": "Will my mana last this fight? A mana planner for hunters and feral druids (and any mana user): how long full mana lasts, the smallest change that makes it last, and druid form round-trip costs.", "title": "Oomwise – will my mana last this fight? | WoW: Forever", "lead": "On Forever, hunters run dry halfway through long boss fights and feral druids pay mana for every shift plus Shifting Power. Oomwise reads your own spells' costs, cooldowns and your regen and plans against your fight length.", "why": "Mana bars show what you have now. Oomwise tells you before the pull whether your plan lasts, and the smallest change that makes it last, re-checked with the same calculation. Your own fight log shows what you really spend.", "features": [["Plan", "How long full mana lasts against your fight length (2:00 by default), from your own spell costs, cast times, cooldowns and regen."], ["Smallest fix", "Drop the lowest spells on your list or use one less often, e.g. “Arcane Shot every 13 s”."], ["Druid forms", "Round-trip costs: Bear and back to Cat, with or without Shifting Power, heals, Remove Curse, Travel Form; how many fit in your mana."], ["Fight log", "Mana at the start and end of each fight; the median net mana per second after 3 usable fights."], ["Tooltip", "“N casts from full mana” on your spells."], ["Honest", "Unknown costs are never counted as free; fights with a loading screen or a death are left out."]], "commands": [["/oom", "The window"], ["/oom preset", "Starting plan for your class"], ["/oom add <spell> [every N]", "Add a spell"], ["/oom fight <m:ss>", "Fight length"], ["/oom forms", "Druid round trips"], ["/oom off|on", "Pause or resume"]], "faq": [["Does it change my spells or bars?", "No. It only reads your own spells and mana and shows a plan."], ["Why is a spell 'left out'?", "Its cost could not be read, so Oomwise won't count it as free."]]},
  {"slug": "relicwise", "name": "Relicwise", "color": "#a8862f", "tag": "For paladins, shamans and druids", "short": "Does my relic do anything for me? Checks your libram, totem or idol against your spellbook, and lists all 46 Forever relics with where they come from.", "title": "Relicwise – does my relic do anything for me? | WoW: Forever", "lead": "Forever has 46 librams, totems and idols, and several old ones now act on new Forever spells like Riptide, Swiftmend, Lacerate or Shifting Power. Players can't find relics on Wowhead and report relics 'not working' that only act on a spell they lack.", "why": "No other addon covers Forever relics. Relicwise checks your equipped relic against your own spellbook and lists every relic for your class with its source, labelling guide-only sources honestly.", "features": [["Relic check", "Whether your relic acts on a spell you have, one you lack, one only in your other spec, or a passive it can't check."], ["All 46 relics", "Librams, totems and idols for your class with effect, level, binding and source."], ["Sources", "Boss and Wowhead drop %, the Undermine vendor, Enchanting or a class quest, marked 'per guides' where Wowhead is silent."], ["What you own", "Equipped, bags and the bank as of your last visit."], ["Tooltips", "Relic lines in item tooltips; BoE relics for another class name the alts they fit."], ["One line", "When you equip a relic or respec and it acts on nothing you have. Never at login."]], "commands": [["/relic", "The window"], ["/relic all", "Every relic for your class"], ["/relic class paladin|shaman|druid", "Another class's relics"], ["/relic chars", "Your characters' relics"], ["/relic check", "Check your relic now"], ["/relic off|on", "Pause or resume"]], "faq": [["Does it equip relics for me?", "No. It only reads your relic slot, bags and spellbook."], ["Why 'not checked'?", "Some relics act on a passive talent the game doesn't list as a spell, so Relicwise says so instead of guessing."]]},
  {"slug": "craftward", "name": "Craftward", "color": "#8a5a2b", "tag": "For crafters", "short": "What do I lose if I drop this profession? A card under the unlearn popup lists recipe items you paid for, recipes no alt knows, gear that needs it and materials only it uses.", "title": "Craftward – what do I lose if I drop this profession? | WoW: Forever", "lead": "At level 60 many Forever players regret a profession and drop it, and the game's unlearn popup only asks 'are you sure?'. Craftward shows, right under that popup, what goes with it.", "why": "Recipe-list addons show what is missing; none warns before you unlearn. Craftward keeps track of where your recipes came from and shows the keep-or-drop facts without ever touching the game's popup.", "features": [["Card under the popup", "Recipes from recipe items (with the price where seen), recipes a trainer teaches again, recipes no other character of yours knows, cooldowns."], ["Gear and tools", "Worn or carried gear that needs the profession or specialisation, and tools only it uses."], ["Materials", "Materials in bags and bank only this profession uses, with vendor value; alts' professions are taken into account."], ["What it makes", "Items the profession makes that your class can wear or wield, and how many bind on pickup."], ["Snapshot", "After you unlearn, the recipe list is kept so you can find the recipes again."], ["Hands off", "It never clicks, hides or answers the popup."]], "commands": [["/cward", "The window"], ["/cward <profession>", "The audit in chat"], ["/cward alts", "Your characters' professions"], ["/cward dropped", "Snapshots of unlearned professions"], ["/cward card on|off", "The popup card"], ["/cward off|on", "Pause or resume"]], "faq": [["Does it stop me from unlearning?", "No. Accepting or cancelling stays the game's own buttons; Craftward only shows a card."], ["Why does a recipe say 'not seen at a trainer yet'?", "Craftward only records a source when it saw you learn the recipe there."]]},
  {"slug": "markward", "name": "Markward", "color": "#7a2f2f", "tag": "For PvP", "short": "Did that battleground pay you what it usually does? Marks, reputation and honor before and after each match, compared with your own history, plus a 30-mark cap warning.", "title": "Markward – did that battleground pay what it usually does? | WoW: Forever", "lead": "Players report Alterac Valley and Darkspear Islands wins that paid no marks or less reputation than usual. Markward reads your marks, reputation and honor before and after each battleground and tells you, calmly, when a match paid less than your own usual.", "why": "Battleground trackers record honor and the scoreboard. Markward checks what actually landed in your bags and reputation, stays quiet for full bags, mail, caps, late joins and draws, and labels the player-reported 3/1 rule as such.", "features": [["Before and after", "Marks of Honor, battleground reputation and honor read in the world, outside the match."], ["Your usual", "Compared with your own last matches for the same battleground and result; until you have 3, with the player-reported 3 for a win, 1 for a loss."], ["One quiet line", "Only when a match paid less than usual, in your own chat frame. Never for full bags, mail, caps, late joins or draws."], ["Ticket note", "Plain text about your own character you can copy into a ticket."], ["Cap warning", "When you queue, a note if your marks would go over the Unique (30) limit."], ["Tooltips and alts", "Your count, room left and what is usual on the four mark items; all your characters in the window."]], "commands": [["/mkw", "The window"], ["/mkw last [n]", "Last matches"], ["/mkw usual", "What is usual for you"], ["/mkw ticket [n]", "Copyable note"], ["/mkw line short|all|off", "The chat line"], ["/mkw off|on", "Pause or resume"]], "faq": [["Does it post anything?", "No. It writes only to your own chat frame and never sends chat or addon messages."], ["Why no verdict for a match?", "If the winner, a reading or the timing could not be confirmed, Markward makes no claim."]]},
  {"slug": "pagewise", "name": "Pagewise", "color": "#5f7d3a", "tag": "For levelling", "short": "Which Green Hills of Stranglethorn pages do you still need? Every page counted across bags, bank and mail, a chapter board, spares, and an opt-in swap finder.", "title": "Pagewise – which Stranglethorn pages do you still need? | WoW: Forever", "lead": "Barnil Stonepot's book needs 15 pages in four chapters. Players finish Stranglethorn with a pile of pages, can't tell which are still missing, and their spares sit in banks. Pagewise sorts it out.", "why": "No other Forever addon tracks the pages. Pagewise counts by item ID across bags, bank, warband bank and mail, reads which chapters you already handed in, and only ever shows or suggests: it never sends chat for you.", "features": [["Chapter board", "Each chapter: ready to hand in, complete but a page is in the bank or mail, missing specific pages, or handed in."], ["Everywhere", "Pages in bags, bank, warband bank and the mailbox as of your last visit."], ["Spares", "Extra copies and pages of handed-in chapters, with vendor value; which character holds them."], ["Drop line", "One line when a page drops; quiet at the mailbox, bank, trade and vendor windows."], ["LF line", "Puts an 'LF pages' line in your chat box; you press Enter. It never overwrites what you typed."], ["Swap finder", "Opt-in on both sides: asks guild and group members running Pagewise who has your missing pages as spares."]], "commands": [["/pages", "The window"], ["/pages list", "Missing pages in chat"], ["/pages alts", "Your characters' pages"], ["/pages lf", "Put an LF line in the chat box"], ["/pages share on|off", "Swap finder"], ["/pages off|on", "Pause or resume"]], "faq": [["Does it send chat for me?", "No. The LF line only goes into your chat box. Addon messages are sent only if you turn sharing on."], ["Why is a banked page missing?", "If the client does not count the bank while it is closed, open the bank once."]]},
  {"slug": "depthwise", "name": "Depthwise", "color": "#3c5a8a", "tag": "For guild leaders", "short": "Can your guild field its raids? From the guild roster alone: active 60s by role, how many 10, 20 and 40 player teams fit now, and roughly when the next one will.", "title": "Depthwise – can your guild field its raids? | WoW: Forever", "lead": "Forever's raids have fixed sizes of 10, 20 and 40, and most guilds are still levelling. Organisers ask how many tanks and healers they really have at 60, and when the next team fills. Depthwise answers from the guild roster.", "why": "Roster and team-builder addons plan who goes. Depthwise tells you how many teams the roster can fill, checking every seat goes to a different player, and forecasts the next one as a range from each member's own pace.", "features": [["Active 60s", "Counted as players (alts linked to their main) and as characters."], ["Roles", "From note words or /depth role; druids, paladins and shamans without a declared role count as 'could tank or heal'."], ["Teams now", "How many 10, 20 and 40 player teams fit, with adjustable tank and healer minimums."], ["Next team", "Roughly when one more team fits, from each member's levelling pace over the last 14 days, as a date range."], ["Recruiting", "What is missing for a goal such as 40 or 10x2, now and counting members close to 60; a line to copy."], ["Read only", "Sends nothing, changes no notes or ranks; members don't need it."]], "commands": [["/depth", "The window"], ["/depth teams", "Teams now, in chat"], ["/depth soon", "When the next team fits"], ["/depth role <name> tank|heal|dps", "Set a role"], ["/depth need <10|20|40> <tanks> <healers>", "Minimums"], ["/depth recruit", "Recruitment line to copy"]], "faq": [["Does it post the recruitment line?", "No. It only puts it in a copy box."], ["Why are some members 'unknown activity'?", "Their last-online time could not be read; Depthwise counts them and says how many."]]},
  {"slug": "grantwise", "name": "Grantwise", "color": "#4f7a9a", "tag": "For levelling", "short": "Did that quest really teach you what it promised? Checks the reward panel's 'You will learn' spells against your spellbook after the turn-in, with ticket text and hints for alts.", "title": "Grantwise – did that quest really teach you the spell? | WoW: Forever", "lead": "Many Forever abilities come from quests: hunter pet spells, druid forms, warlock demons, class mounts, some recipes. Players keep reporting quests that did not teach what they promised, and the game says nothing. Grantwise checks for you.", "why": "Spell lists exist, but none checks the moment of the turn-in. Grantwise reads what the reward panel promised, checks your spellbook a few times afterwards, and only says 'missing' when it is sure.", "features": [["Reward check", "Reads the reward panel's 'You will learn' spells at the turn-in."], ["Spellbook check", "Checks after 3, 15 and 61 seconds and whenever the spellbook changes; recipes in the open profession list."], ["One line", "Out of combat, only if a promised spell is still missing a minute later; one more line if it arrives late."], ["Ticket text", "Quest ID, spell IDs, times and logins since the turn-in, ready to copy."], ["Alt hints", "Remembers which quests' reward panels listed which spells, for your alts of the same class and faction."], ["Honest", "An unreadable spellbook or closed profession window is 'unknown', never 'missing'."]], "commands": [["/grant", "The window"], ["/grant check", "Check again now"], ["/grant last [n]", "Last turn-ins"], ["/grant ticket [n]", "Copyable ticket text"], ["/grant alert|late|ding off", "Turn lines off"], ["/grant off|on", "Pause or resume"]], "faq": [["Does it fix missing spells?", "No. It only tells you and gives text for a ticket."], ["Why 'unknown'?", "If the spellbook or profession list could not be read, Grantwise makes no claim."]]},
  {"slug": "skinwise", "name": "Skinwise", "color": "#8a6a3a", "tag": "For skinners", "short": "Can you skin Onyxia? Your Skinning with gear, the most you can reach with +Skinning items in your bags and bank, a verdict for levels 60–63, and an opt-in raid check.", "title": "Skinwise – can you skin Onyxia? | WoW: Forever", "lead": "Onyxia is level 63, which by the classic rule needs Skinning 315, but trainers stop at 300. The rest must come from worn gear, and players don't know which items get them there. Skinwise plans it from your own bags and bank.", "why": "Skinning tooltip addons print a required skill. Skinwise works out the best swap from what you own, checks which raid members can skin a boss, and labels the classic rule and Forever player reports for what they are.", "features": [["Your Skinning", "Base rank plus the bonus the game reports, and which worn item gives how much."], ["Swap plan", "The most you can reach with +Skinning items in bags and bank, swap by swap; unique and class-restricted items handled."], ["Verdict", "For levels 60–63 by the classic rule; hidden-level bosses count as 63 (adjustable)."], ["Tooltips", "A line on skinnable corpses and, out of combat, on living elite beasts and dragonkin."], ["Raid check", "Opt-in: who can skin now, who could with a swap, who is short."], ["Alts and ticket", "Your characters with data age; text to copy into a ticket."]], "commands": [["/skin", "The window"], ["/skin check", "Your plan in chat"], ["/skin <level>", "Verdict for a level"], ["/skin ask", "Ask your raid (opt-in)"], ["/skin bosslevel <n>", "Level used for ?? bosses"], ["/skin off|on", "Pause or resume"]], "faq": [["Does it equip items for me?", "No. It only reads your gear, bags and bank and suggests swaps."], ["Is 315 for level 63 certain on Forever?", "It is the classic rule players quote; Skinwise labels it as such."]]},
  {"slug": "creditward", "name": "Creditward", "color": "#9a7a3a", "tag": "For questing", "short": "Did that quest step count? One cautious line when an accepted quest never reached your log, a turn-in didn't go through, or a completed quest came back, with ticket text.", "title": "Creditward – did that quest step count? | WoW: Forever", "lead": "Forever players report quests that silently didn't count: an accepted quest missing from the log, a turn-in that did nothing, a completed quest back in the log after a layer change. Creditward notices and tells you, once and cautiously.", "why": "Quest helpers track objectives. Creditward checks that the game actually recorded what you did, looks twice before saying anything, and stays silent when the game itself refused the step (log full, bags full).", "features": [["Accept", "An accepted or shared quest that isn't in your log 20 seconds later."], ["Turn-in", "A Complete click that didn't go through, or a turn-in that wasn't saved as completed."], ["Came back", "A quest you turned in that is back in your log."], ["Stuck", "Every objective done but the quest not complete for 5 minutes."], ["Rollback", "At login: quests or progress gone since your last logout."], ["Ticket text", "Quest ID, times and what happened, ready to copy; a 'what to try' hint."]], "commands": [["/credit", "The window"], ["/credit check", "Check now"], ["/credit last", "Recent notes"], ["/credit ticket", "Ticket text"], ["/credit back on", "Opt-in: progress went backwards"], ["/credit off|on", "Pause or resume"]], "faq": [["Does it fix quests?", "No. It only tells you and gives ticket text."], ["Will it nag me?", "One line per issue, out of combat, after a second look; and nothing when the game itself showed an error."]]},
  {"slug": "carrybook", "name": "Carrybook", "color": "#6a8a3a", "tag": "For level 60s selling runs", "short": "A ledger for selling dungeon runs: price per customer, payments booked from completed trades, who still owes, crew split by share. Nothing is sent unless you click.", "title": "Carrybook – a ledger for selling dungeon runs | WoW: Forever", "lead": "Level 60s on Forever sell quest runs to levelers, and tanks and healers charge for spots. The game gives no way to keep track of who paid. Carrybook does it from your trades.", "why": "Gold trackers log income by source. Carrybook keeps a price and a balance per customer, books payments only from completed trades, remembers what is still owed, and splits the pot with your crew exactly.", "features": [["Runs", "Open a run with a price, add your target, the whole group or a name."], ["From trades", "A completed trade is booked as a payment, refund or crew payout; nothing without a confirmed trade."], ["Balances", "Price, paid and still open per customer, and who left the group with money open."], ["Owed", "Money still owed is remembered; one private line when that player groups with you again."], ["Crew split", "Splits what customers paid by share, exact to the copper."], ["Private", "Reminder whisper and price post go only when you click; the post names no customers."]], "commands": [["/cb", "The window"], ["/cb start <service> [price]", "Open a run"], ["/cb add [name] [price]", "Add a customer"], ["/cb group [price]", "Add the whole group"], ["/cb paid <name> <amount>", "Book gold sent by mail, or correct"], ["/cb split", "Crew split"]], "faq": [["Does it trade or invite for me?", "No. It only reads completed trades and your group."], ["Does it post names?", "No. Reminders are a private whisper you click; the price post names no one."]]},
  {"slug": "loadward", "name": "Loadward", "color": "#5a6a8a", "tag": "For anyone with addons", "short": "Which of your addons changed since you last played this character? Turned on, new, updated, no longer loading, and a reminder at the auction house, vendor and mailbox.", "title": "Loadward – which addons changed since last time? | WoW: Forever", "lead": "After an update an addon can turn itself back on. One player found out only after spending about 400 gold he did not mean to. Loadward compares your addon list with the last one you confirmed, and tells you before you trade.", "why": "Addon managers update; they don't tell you what changed for this character. Loadward lists what was turned on, added, updated or stopped loading, and reminds you where gold can move.", "features": [["At login", "What was turned on, is new, was updated, no longer loads (with the reason), was turned off or removed; client patches."], ["Reminder", "At the auction house, vendor or mailbox: loaded addons turned on, added or updated in the last 7 days."], ["Hint", "Addons whose own name or notes mention auctions, selling or mail come first, marked as a hint."], ["Got it", "Makes the current list your new starting point."], ["Copy", "Plain text for bug reports: what changed and when."], ["Read only", "Never enables, disables or loads anything; hooks nothing; sends nothing."]], "commands": [["/ldw", "The window"], ["/ldw list", "Changes in chat"], ["/ldw seen", "Got it"], ["/ldw copy", "Text for a bug report"], ["/ldw ignore <addon>", "Ignore an addon"], ["/ldw auto on|off", "The reminder panel"]], "faq": [["Does it turn addons off?", "No. It only tells you; you decide in the addon list."], ["Will it flood me the first time?", "No. The first login only records the starting point."]]},
  {"slug": "closewise", "name": "Closewise", "color": "#8a3a4a", "tag": "For everyone", "short": "A countdown for server shutdown and restart notices, with what still fits: your usual time for this dungeon, your Hearthstone, a battleground queue. Plus a log of notices.", "title": "Closewise – how long until the server restarts? | WoW: Forever", "lead": "When Forever's servers restart at short notice, the yellow line scrolls away and dungeon groups that took an hour to form are lost. Closewise keeps the countdown in view and tells you what still fits.", "why": "Timers count down. Closewise reads the server's own notice, follows later and cancelled notices, and compares the time left with your own past runs of the dungeon you are in.", "features": [["Countdown", "A movable bar from the server's notice; survives /reload and follows moved or cancelled notices."], ["What still fits", "Your median time for this dungeon or raid from your own runs, your Hearthstone cooldown, a battleground queue, a rested area."], ["Warnings", "Optional sounds at 10, 5, 2 and 1 minute, and a reminder to log out yourself."], ["Tell group", "A button that tells your group the time left, only when you click."], ["Log", "Every notice with its warning time, moved or cancelled; copy as text for feedback."], ["Set by hand", "/closing set <min> if the notice was missed."]], "commands": [["/closing", "The window"], ["/closing set <min>", "Set a countdown by hand"], ["/closing clear", "Clear it"], ["/closing tell", "Tell your group"], ["/closing history", "Past notices"], ["/closing copy", "Text for feedback"]], "faq": [["Does it work if the notice is missed?", "Use /closing set <minutes>; the rest works the same."], ["Does it post anything by itself?", "No. Only the Tell group button or /closing tell sends, to your group."]]},
  {"slug": "everwise", "name": "Everwise", "color": "#2f7a7a", "tag": "All-in-one companion", "short": "One window for a day on Forever: XP per hour and level log, quest items, durability, bag space, gold by source, expiring mail, crafting cooldowns, group XP, the server countdown and all your characters.", "title": "Everwise – one window for a day on WoW: Forever", "lead": "Each Forever Workshop addon does one thing. Everwise brings seventeen of them together in nine modules: a Home tab that says what matters today, one quiet notice list, one settings page. It only reads; it never buys, sends or posts anything.", "why": "Seventeen small addons mean many slash commands, windows and login lines. Everwise is the same reviewed logic in one place, with one chat rule: nothing in combat, nothing right after a loading screen, at most one line every 3 seconds. Already have a standalone one? Its module stays off on its own.", "features": [["Home", "A Today card with one line per module, and the last 50 notices of every module."], ["Levelling", "XP per hour, time to level, a page per level, rested XP, and quest items several quests need (bank counted)."], ["Gear", "Durability with notices at 30% and 10%, repair cost, free bag slots and room you can make."], ["Money", "Gold by source for the session, today and 7 days, a gold goal with an ETA, and a trade log."], ["Mail & professions", "Expiring mail on every character, a restock list checked at vendors, crafting cooldowns and skill-cap notes."], ["Group & alts", "What your group's level spread costs in kill XP, the server shutdown countdown, and one grid of all your characters."]], "commands": [["/ew", "The window"], ["/ew goal 90g Mount", "Set a gold goal"], ["/ew restart <min>", "Set a server countdown by hand"], ["/ew module <id> on|off|auto", "Turn a module on or off"], ["/ew forget <char>", "Forget a character (asks first)"], ["/ew off|on", "Pause or resume"]], "faq": [["I already use some of the standalone addons. Is that a problem?", "No. A module whose standalone addon is loaded stays off and its tab says which addon handles it. /ew module <id> on turns it on anyway."], ["Does it change anything in the game?", "No. It only reads; it never buys, moves items, sends mail or posts in chat."]]},
  {"slug": "heraldwise", "name": "Heraldwise", "color": "#b8862b", "tag": "World buffs", "short": "World buffs now land only in capital cities. See announced head turn-ins with a countdown, your world buffs and what ends them, and where the head in your bags goes.", "title": "Heraldwise – world buff turn-ins for WoW: Forever", "lead": "Since the December 9 hotfix, Rallying Cry, Warchief's Blessing and Might of Stormwind reach only players standing in one of the six capitals. Heraldwise shows the turn-ins your guild and group announced, with a countdown, and reminds you to be in a capital in time.", "why": "Whoever is in Durotar or Elwynn when the call goes out now gets nothing, and Onyxia opened the same night. Heraldwise turns a head in someone's bags into a time everyone in the guild can see. Nothing goes to chat unless you click.", "features": [["Announced turn-ins", "A head holder clicks \"In 10 min\"; Heraldwise users in the guild and group see a countdown bar and get reminders 5 and 1 minutes before."], ["Heads in your bags", "Who takes the Head of Onyxia or Rend, in which city, and which buff follows."], ["Your world buffs", "Time left on each, and a note when one is lost to death or a raid."], ["Drops seen", "Logged from the real buff landing on you; never a prediction."], ["Leaving too early", "A short note if you hearth or fly out of a capital just before a turn-in."]], "commands": [["/herald", "The window"], ["/herald announce <min>", "Announce your turn-in"], ["/herald cancel", "Withdraw it"], ["/herald status", "Next turn-in and your buffs in chat"], ["/herald share on|off", "Share seen drops (off by default)"]], "faq": [["Does it post in chat by itself?", "No. Tell guild and Tell group post one line only when you click them. Announcements travel as hidden addon messages between Heraldwise users."], ["Can someone spam fake times?", "Only guild and group members are heard, each is rate-limited, absurd times are ignored, and only the announcer can cancel."]]},
  {"slug": "fixbook", "name": "Fixbook", "color": "#4a6fa5", "tag": "Hotfix notes", "short": "Which of this week's Forever hotfixes concern your character: why each one does, what to do about it, tooltip lines on changed items and spells, and a note when you enter a changed zone.", "title": "Fixbook – the Forever hotfixes that concern you", "lead": "WoW: Forever changes almost every day, and the hotfix notes live only on the forum. Fixbook brings Blizzard's notes into the game and picks out the ones that concern your class, race, professions, items, quests and zone.", "why": "Players keep missing changes that only appear in a forum thread: a healing item that heals more but still shows the old tooltip, a riding fix, a quest with a new hand-in place. Every entry links to its source, and player reports are marked as not confirmed.", "features": [["For you", "Dated entries that concern this character, each saying why: class, race, profession rank, an item you carry, a quest in your log, or your zone."], ["To do", "Live checks such as Apprentice Riding, Mooncloth Boots and lost quest items, with the NPC who replaces them."], ["Tooltip lines", "A short line on changed items and spells; \"tooltip not updated yet\" only where Blizzard said so."], ["Here", "One quiet line when you enter a zone or dungeon a recent hotfix touched."], ["Alts", "What each character still has to check, with the age of the data."]], "commands": [["/fixes", "The window"], ["/fixes todo", "What to do"], ["/fixes find <words>", "Search the notes"], ["/fixes notify on|off", "Zone lines"], ["/fixes tooltip on|off", "Tooltip lines"]], "faq": [["Where do the notes come from?", "From Blizzard's WoW: Forever hotfix thread; each entry links to its post. Player reports are marked as not confirmed."], ["What happens when new hotfixes come out?", "Fixbook needs an update for each new set of notes. After 14 days without one, the window says newer hotfixes may be missing."]]},
  {"slug": "aimward", "name": "Aimward", "color": "#3f8f6b", "tag": "Targeting settings", "short": "Why did my buff land on that NPC? Checks the soft-target, interact and mouseover settings, shows who changed them and when, logs real misfires and puts your own values back on a click.", "title": "Aimward – why your buff landed on an NPC in WoW: Forever", "lead": "Since launch the Forever forums have the same complaint: buffs and heals with no target go to the nearest friendly NPC. A few hidden settings decide this. Aimward checks them, names what changed them, and fixes one on a click.", "why": "The fix passed around, /console cvar_default, also resets your graphics. Players report that the Interact Key option turns itself back on. Aimward shows the cause instead of guessing, and never changes anything unless you click.", "features": [["Check", "One answer: can a buff go to an NPC when you have no target? With the causes listed; unreadable settings show as cannot tell, never fine."], ["Fix buttons", "Change one setting on a click, never in combat, and read it back."], ["Who changed it", "About 30 watched settings, with the addon, game option, macro or typed /console that changed them."], ["Since you last played", "What changed since this character logged out."], ["Misfires", "Buffs and heals that really landed on an NPC or your own totem, out of combat."], ["Your own values", "Save as mine, Put mine back, and an opt-in put-back after login."]], "commands": [["/aim", "The window"], ["/aim keep on|off", "Put your values back after login (off by default)"], ["/aim notes off", "No chat lines about misfires"], ["/aim off|on", "Pause or resume"]], "faq": [["Will it change my settings by itself?", "Only if you turn on /aim keep. Otherwise it writes a setting only when you click, never in combat."], ["Does it blame other addons?", "It names an addon only when the call stack shows that addon made the change. Anything else is unknown."]]},
  {"slug": "snagwise", "name": "Snagwise", "color": "#a0522d", "tag": "Known bugs", "short": "Which known WoW: Forever bugs are waiting for you: a dated, sourced list matched to your character, with one quiet line before you walk into one.", "title": "Snagwise – the known WoW: Forever bugs that concern you", "lead": "Blizzard's Known Issues list for WoW: Forever was last updated on November 5. Players keep walking into the same traps. Snagwise collects them from the forum, with sources and dates, and tells you quietly before you hit one.", "why": "Players ask for a current list of known issues. Each snag says what happens, what players say helps (marked not confirmed), its threads and when it was last reported, and whether Blizzard listed it or only players report it.", "features": [["For you", "Snags that concern your class, quests, zone and gear, each with the reason."], ["Heads-up", "One quiet chat line when you enter an affected zone or dungeon, take an affected quest, or open a class trainer or mount vendor. Once per snag, never in combat or right after login."], ["Labels", "Blizzard known issue, confirmed by support as players quote it, still reported after a hotfix, or player reports only."], ["Live checks", "Home server latency far above world latency, and a warrior logging in to Battle Stance."], ["Your marks", "Hit it, workaround worked, or not affected, on every character."], ["Bug report notes", "Level, zone, position, quests and latency as text to copy, without your name."]], "commands": [["/snag", "The window"], ["/snag here", "Snags for where you are"], ["/snag copy <id>", "Copy a snag with its links"], ["/snag notify on|off", "Heads-up lines"], ["/snag report", "Bug report notes"]], "faq": [["Where does the list come from?", "From Blizzard's Known Issues thread, the hotfix notes and player threads on the official forum. Every snag links to them."], ["Is a workaround guaranteed?", "No. Workarounds from players are marked not confirmed."]]},
  {"slug": "pullwise", "name": "Pullwise", "color": "#8b3a3a", "tag": "Pull or rest?", "short": "Can you take this pull, or should you rest first? Learns from your own solo fights what each creature costs you in health and mana, and gives a verdict before the next pull.", "title": "Pullwise – pull or rest first, learned from your own fights", "lead": "Since the December 1 update, outdoor world creatures deal 20% more damage and a typical leveling character has about 25% more health. Pullwise learns what each creature really costs your character, and tells you out of combat whether you have enough for the next one.", "why": "Forum threads from casters, hunters and levelers say the old feel for a pull no longer fits. Pullwise does not guess from formulas: it uses only clean solo fights you actually had, and says not enough data until it has three.", "features": [["Fight cost", "Health and mana each clean solo fight cost you, read just before and just after the fight, never during it."], ["Verdict", "Ready, Usually fine or Rest first for your target, from the median and worst cost of similar fights plus a margin; it says whether health or mana is short."], ["Careful", "A creature that has killed you is never plain Ready; fights with adds, in groups or without a confirmed kill are not used."], ["Similar creatures", "A labelled estimate from creatures of the same type and rank at the same level difference."], ["Target card and tooltip", "Out of combat only; Esc or X closes the card."]], "commands": [["/pull", "The window (/pullwise always works)"], ["/pull check", "Your target in chat"], ["/pull margin <0-50>", "Spare health and mana on top of the cost"], ["/pull card on|off", "The target card"], ["/pull off|on", "Pause or resume"]], "faq": [["Does it clash with a boss mod's /pull?", "Pullwise only takes /pull if no other addon has it. /pullwise always works."], ["How many fights does it need?", "Three similar fights for a verdict. Before that it says not enough data."]]},
  {"slug": "fitwise", "name": "Fitwise", "color": "#6b5b95", "tag": "Conditional gear", "short": "Does your conditional gear fit this fight? Finds items that work only against a creature type, a race or in one place, shows what fits your target, and says what to bank and what to carry.", "title": "Fitwise – conditional gear that fits the fight", "lead": "Players say the new conditional gear, which works only against Undead, Demons, one race or in one zone, is useless most of the time and ends up vendored for lack of space. Fitwise reads that gear in your bags, bank and slots, and tells you when it fits.", "why": "Swapping by memory does not work when half your bags are situational pieces. Fitwise logs what you actually fight, then says which pieces earn their bag space. It never equips or moves anything.", "features": [["Finds the condition", "Green Equip, Chance on hit, enchant and set-bonus lines that name a creature type, a race or a place; seasons and other conditions are shown as not checked."], ["Before the pull", "Out of combat, a small notice lists the bag pieces that fit your target and the worn pieces that do nothing against it."], ["Tooltip lines", "\"vs Undead - fits right now\", and how often a piece fitted your recent fights."], ["Bank it or fetch it", "After 14 days: bag pieces that fitted none of your fights, bank pieces worth carrying, worn pieces that rarely fit."], ["Read only", "Never equips, moves or sells; nothing in combat; quiet at login."]], "commands": [["/fitwise", "The window (/fit if free)"], ["/fitwise check", "The notice in chat"], ["/fitwise audit", "The verdicts in chat"], ["/fitwise ignore <item>", "Leave a piece out"], ["/fitwise off|on", "Pause or resume"]], "faq": [["Does it work on non-English clients?", "Zone and dungeon conditions do. Creature and race conditions need English wording for now."], ["Will it swap my gear?", "No. It only reads and suggests."]]},
  // Hungarian addons: pages in Hungarian (lang "hu").
  {
    slug: "ekezetfix", name: "Ékezetfix", folder: "Ekezetfix", lang: "hu", color: "#ffd36b", tag: "Magyar játékosoknak",
    short: "Rendes ő és ű a chatben, a tooltipeken és a névtáblákon, szabad licencű betűtípussal.",
    title: "Ékezetfix – rendes ő és ű a WoW: Forever chatben",
    lead: "A játék betűtípusából hiányzik az ő és az ű, ezért kockák vagy rossz betűk jelennek meg helyettük. Az Ékezetfix olyan betűtípusra cseréli a chatet, a tooltipeket és a neveket, amelyben minden magyar betű megvan.",
    why: "Magyarul chatelni ő és ű nélkül fárasztó, és a rossz betűk miatt sokan inkább ékezet nélkül írnak. Ez egy kis, egyszer beállítható javítás, ami mindenhol működik.",
    features: [
      ["Chat, tooltip, nevek", "Csoportonként kapcsolható: a chat, a tooltipek és a névtáblák külön is."],
      ["A méreted marad", "A chatablakok betűmérete nem változik; a betűtípus mérete 80 és 140% között állítható."],
      ["Próbakártya", "A /ekezet megmutatja egymás mellett a régi és az új betűtípust, így rögtön látod a különbséget."],
      ["Szabad betűtípusok", "Carlito és Fira Sans, SIL Open Font License alatt, a licenc a csomagban van."],
    ],
    commands: [["/ekezet", "Próbakártya és állapot"], ["/ekezet chat · tooltip · nevek", "Az adott rész ki/be"], ["/ekezet minden", "Az egész felület betűtípusa (kísérleti)"], ["/ekezet meret 110", "Betűméret 80-140%"]],
    faq: [["Más is látja az ő-t?", "Te helyesen látod, akár neked írják, akár te írod. Akinek nincs fent, annál a saját betűtípusa dönt."], ["Működik a többi magyar addonnal?", "Igen: ha fent van, a Magyar LFG, a Pug-szótár, a Gyorsmondat és a Magyar Óra is ő-vel és ű-vel ír."]],
  },
  {
    slug: "magyarlfg", name: "Magyar LFG", folder: "MagyarLFG", lang: "hu", color: "#ce2939", tag: "Magyar játékosoknak",
    short: "Csoportkereső a magyar játékosoknak: rendezett lista egy közös csatornából, egy kattintásos jelentkezés.",
    title: "Magyar LFG – csoportkereső magyar játékosoknak | WoW: Forever",
    lead: "A magyar csoportkeresés eddig szétszórt chatüzenetekből állt. A Magyar LFG egy közös csatornából rendezett listát készít: ki melyik dungeonba keres, milyen szerepet, hány szinten, és egy kattintással írhatsz neki.",
    why: "Magyar játékosból kevés van egy-egy szerveren, és a hirdetések elvesznek az angol chatben. Egy közös csatorna és egy olvasható lista sokkal hamarabb összehoz egy csoportot.",
    features: [
      ["Rendezett lista", "Csoportok és egyedül keresők, cél, szerep, szint és létszám szerint; 30 perc után eltűnnek."],
      ["Szólunk, ha téged keresnek", "Add meg a szerepedet (/mlfg szerepem heal), és hanggal jelez, ha ilyet keresnek."],
      ["Egy kattintás", "A Jelentkezem gomb kitölti a suttogást; te küldöd el, az addon magától nem ír senkinek."],
      ["Addon nélkül is olvasható", "A hirdetés sima chatüzenet, így aki nem használja, az is látja a csatornában."],
    ],
    commands: [["/mlfg", "A lista ablaka"], ["/mlfg csoport Deadmines tank heal - megj", "Csoport hirdetése"], ["/mlfg keresek Deadmines heal", "Egyedül keresel csoportot"], ["/mlfg betelt", "A hirdetésed lezárása"], ["/mlfg szerepem heal dps", "A szereped, értesítéshez"], ["/mlfg csend · nyers · join", "Értesítés, nyers chatsorok, belépés a csatornába"]],
    faq: [["Kell hozzá a többieknek is az addon?", "Nem, de akinek fent van, az rendezett listában látja a hirdetéseket."], ["Milyen gyakran hirdethetek?", "30 másodpercenként egyszer, hogy a csatorna ne teljen meg ismétlésekkel."]],
  },
  {
    slug: "pugszotar", name: "Pug-szótár", folder: "PugSzotar", lang: "hu", color: "#8fd18f", tag: "Magyar játékosoknak",
    short: "A chat angol rövidítései és szlengje (LF1M, OOM, BRB, CC, kite...) magyar magyarázattal, ott helyben.",
    title: "Pug-szótár – WoW rövidítések magyarul a chatben | WoW: Forever",
    lead: "LF1M heal SFK, OOM, need on BoE, pls no AoE? A Pug-szótár a chatsor végére írja a rövidítések magyar jelentését, szürkén, hogy ne kelljen menet közben keresgélni.",
    why: "Az angol pug-nyelv tele van rövidítéssel, és az új játékosok sokszor csak bólogatnak. Egy beépített szótár segít, és amit már tudsz, azt egy paranccsal kikapcsolod.",
    features: [
      ["181 kifejezés", "Csoportkeresés, harc, zsákmány, kereskedés és chatszleng magyarul."],
      ["Nem zavar", "Soronként legfeljebb két magyarázat, ugyanazt a szót 10 percig nem magyarázza újra."],
      ["Amit tudsz, kikapcsolod", "/szotar ismerem oom, és többet nem írja ki."],
      ["Kereső", "/szotar kite megmutatja a jelentést, /szotar lista az összeset."],
    ],
    commands: [["/szotar <szó>", "Keresés a szótárban"], ["/szotar ismerem <szó> · felejt <szó>", "Magyarázat ki/vissza egy szóra"], ["/szotar mindig", "Minden előfordulásnál magyarázzon"], ["/szotar lista · ki · be", "Lista, kikapcsolás, bekapcsolás"]],
    faq: [["Mások látják a magyarázatot?", "Nem, csak a te chatablakodban jelenik meg, a csatornába nem megy ki semmi."], ["A saját soraimat is magyarázza?", "Nem, csak mások üzeneteit."]],
  },
  {
    slug: "gyorsmondat", name: "Gyorsmondat", folder: "Gyorsmondat", lang: "hu", color: "#5fc7b5", tag: "Magyar játékosoknak",
    short: "Magyarul választod ki, angolul megy ki: kész mondatok pugokhoz, köszönéstől a zsákmányig.",
    title: "Gyorsmondat – kész angol mondatok pugokhoz | WoW: Forever",
    lead: "Egy panel magyar feliratokkal: Sziasztok!, Várjatok, iszom, Köszi a csoportot! Kattintasz, és a mondat angolul megy ki a csoportnak. Jobb gombbal előbb a chatsorba teszi, hogy átírhasd.",
    why: "Nem mindenki ír szívesen angolul egy idegen csoportban, főleg harc közben. A Gyorsmondat a leggyakoribb helyzetekre ad rendes, udvarias angol mondatot.",
    features: [
      ["Hat téma, 50 mondat", "Köszönés, csoport, harc, zsákmány, távozás és kereskedés, plusz egy Saját fül."],
      ["A célpont neve", "Ahol kell, a célpontod neve kerül a mondatba."],
      ["Jó csatornába megy", "Instance, raid, party vagy say, ahol épp vagy."],
      ["Saját mondatok", "/gy add Felirat = English sentence, és ott van a Saját fülön."],
    ],
    commands: [["/gy", "A panel"], ["/gy iszom", "Felirat alapján küld, panel nélkül"], ["/gy add Felirat = English", "Saját mondat"], ["/gy del Felirat", "Saját mondat törlése"]],
    faq: [["Küld magától üzenetet?", "Nem, csak kattintásra vagy parancsra."], ["Mi lesz, ha nem vagyok csoportban?", "Akkor a mondat say-be megy."]],
  },
  {
    slug: "magyarora", name: "Magyar Óra", folder: "MagyarOra", lang: "hu", color: "#7fa8e0", tag: "Magyar játékosoknak",
    short: "Resetek és lockoutok magyar időben, átváltás a külföldről játszóknak (/ora 20:30).",
    title: "Magyar Óra – resetek és időpontok magyar időben | WoW: Forever",
    lead: "Mikor van a raid reset magyar időben? És ha Londonból játszol, hánykor van nálad a 20:30-as raid? A Magyar Óra megmondja, és a chatben elhangzó időpontok mellé is odaírja a helyi időt.",
    why: "A szerveridő ritkán egyezik a magyar idővel, a külföldön élő magyar játékosoknak pedig egy harmadik időzóna is van. Egy parancs, és minden időpont érthető.",
    features: [
      ["Resetek és lockoutok", "A napi és heti reset, meg a saját instance-lockoutjaid, magyar időben."],
      ["Átváltás", "/ora 20:30: magyar idő, helyi idő és szerveridő egy sorban, nyári időszámítással."],
      ["Jelölés a chatben", "Ha más időzónában vagy, a chatben látott időpontok mellé odaírja: (nálad 19:00)."],
      ["Riasztás", "15 perccel a reset előtt szól, hogy ne maradj le a heti dolgokról."],
    ],
    commands: [["/ora", "Resetek és lockoutok"], ["/ora 20:30", "Magyar idő átváltása"], ["/ora helyi 19:30 · szerver 20:00", "Helyi vagy szerveridő átváltása"], ["/ora jelol · riaszt", "Jelölés a chatben, riasztás ki/be"]],
    faq: [["Honnan tudja a helyi időmet?", "A számítógéped órájából. A magyar időt maga számolja, a nyári időszámítással együtt."], ["Mi a szerveridő?", "Amit a játék mutat. A Magyar Óra a játék órájából számolja ki, félórára kerekítve."]],
  },
];

const HU = {
  free: "ingyenes addon a WoW: Foreverhez", cf: "Letöltés a CurseForge-ról", soon: "Hamarosan a CurseForge-on.", how: "Telepítés",
  what: "Mit tud", why: "Miért készült", cmds: "Parancsok", cmd: "Parancs", does: "Mit csinál", install: "Telepítés", questions: "Kérdések",
  inst: (a) => [`Telepítsd a CurseForge alkalmazással, <em>vagy</em> töltsd le a zipet.`, `A zipből másold a <code>${a.folder}</code> mappát ide: <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>.`, `Indítsd újra a játékot, és pipáld be a(z) ${esc(a.name)} addont az AddOns képernyőn.`],
};
const EN = {
  free: "free addon for WoW: Forever", cf: "Download on CurseForge", soon: "Coming to CurseForge soon.", how: "How to install",
  what: "What it does", why: "Why we made it", cmds: "Commands", cmd: "Command", does: "What it does", install: "Install", questions: "Questions",
  inst: (a) => [`Install it with the CurseForge app, <em>or</em> download the zip.`, `From the zip, copy the <code>${a.folder || a.name.replace(/\s/g, "")}</code> folder into <code>World of Warcraft\\_forever_\\Interface\\AddOns</code>.`, `Restart the game and tick ${esc(a.name)} on the AddOns screen.`],
};

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

function head(title, desc, icon, lang = "en") {
  return `<!DOCTYPE html>
<html lang="${lang}">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>${esc(title)}</title>
  <meta name="description" content="${esc(desc)}">
  <link rel="icon" href="assets/logos/${icon}.svg" type="image/svg+xml">
  <link rel="icon" href="assets/logos/${icon}-32.png" sizes="32x32">
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link href="https://fonts.googleapis.com/css2?family=Cinzel:wght@700&family=Inter:wght@400;600;700&display=swap" rel="stylesheet">
  <link rel="stylesheet" href="assets/style.css?v=${Date.now()}">
</head>`;
}

function header(current) {
  const links = ADDONS.map((a) => `<a href="${a.slug}.html"${a.slug === current ? ' aria-current="page"' : ""}>${esc(a.name)}</a>`).join("\n        ");
  return `<header class="site-header">
    <div class="wrap">
      <a class="brand" href="index.html"><span class="brand-mark" aria-hidden="true"></span>Forever Workshop</a>
      <nav class="nav">
        <a href="index.html#addons">Addons</a>
        <a href="wanderlust.html#today">Today's adventures</a>
        <details class="nav-all">
          <summary>All ${ADDONS.length} addons</summary>
          <div class="nav-menu">
        ${links}
          </div>
        </details>
      </nav>
    </div>
  </header>`;
}

const rxp = `<section class="wrap rxp is-hidden" id="rxp" data-rxp-slot>
    <div class="rxp-text">
      <div class="kicker">Levelling in Forever?</div>
      <h2>Skip the route planning</h2>
      <p class="mut">RestedXP's step-by-step levelling guides keep you in the right zone at the right level, with an in-game arrow. We use them ourselves.</p>
      <a class="btn btn-primary" data-rxp-link rel="sponsored noopener" target="_blank">See RestedXP guides</a>
      <p class="mut disclosure">Affiliate link: we earn a commission if you buy, at no extra cost to you. It keeps these addons free.</p>
    </div>
    <div class="rxp-banner" data-rxp-banner></div>
  </section>`;

// Second RestedXP placement: text link only, so it stays light.
const rxpMini = `<aside class="rxp-mini is-hidden" data-rxp-slot>
    <p><strong>Levelling this in Forever?</strong> <span class="mut">RestedXP's step-by-step guides show the route.</span></p>
    <a class="btn" data-rxp-link rel="sponsored noopener" target="_blank">See the guides</a>
    <div data-rxp-banner></div>
  </aside>`;

// Reserved ad space. Until a network approves the site it holds a house ad for another Forever Workshop addon;
// the network code replaces the house ad once it is approved.
const adSlot = (h, variant = "inline") => ""; // ad slots switched off for now; RestedXP stays

// Fills config links, the RestedXP block, and counts outbound clicks (site, page and link only; no personal data).
const siteScript = `<script>{const c=window.FW_CONFIG||{};for(const a of document.querySelectorAll("[data-link]")){const u=c[a.dataset.link];if(u){a.href=u;a.classList.remove("is-hidden");}}for(const a of document.querySelectorAll("[data-cf]")){const u=c.curseforge&&c.curseforge[a.dataset.cf];if(u){a.href=u;a.classList.remove("is-hidden");const s=document.getElementById("soon-"+a.dataset.cf);if(s)s.classList.add("is-hidden");}}
if(c.adsEnabled)for(const s of document.querySelectorAll("[data-ad]"))s.classList.remove("is-hidden");const r=c.restedxp,bs=c.restedxpBanners||[];if(r)for(const box of document.querySelectorAll("[data-rxp-slot]")){box.classList.remove("is-hidden");for(const a of box.querySelectorAll("[data-rxp-link]"))a.href=r;const b=bs[Math.floor(Math.random()*bs.length)];if(b){const a=document.createElement("a");a.href=r+"?creative="+b.id;a.rel="sponsored noopener";a.target="_blank";a.dataset.track="restedxp-banner-"+b.id;const i=document.createElement("img");i.src=b.img;i.alt="RestedXP levelling guides";i.width=320;i.height=365;i.loading="lazy";a.appendChild(i);box.querySelector("[data-rxp-banner]")?.appendChild(a);}}
document.addEventListener("click",(e)=>{const a=e.target.closest&&e.target.closest("a[href]");if(!a||!c.supabaseUrl)return;let t=a.dataset.track;if(!t&&a.dataset.cf)t="curseforge:"+a.dataset.cf;if(!t&&a.href.includes("restedxp.com/ref/"))t="restedxp-button";if(!t)return;try{fetch(c.supabaseUrl+"/rest/v1/rpc/track_click",{method:"POST",keepalive:true,headers:{"Content-Type":"application/json",apikey:c.supabaseKey,Authorization:"Bearer "+c.supabaseKey},body:JSON.stringify({p_site:"forever-workshop",p_page:location.pathname.slice(0,120),p_target:t.slice(0,40)})}).catch(()=>{});}catch(_){}},true);}</script>`;

const footer = `${rxp}
  <footer class="site-footer">
    <div class="wrap">
      <span>Forever Workshop is a fan project, not affiliated with or endorsed by Blizzard Entertainment. All addons are free and open source.</span>
      <span><a href="index.html">All addons</a> · <a href="privacy.html">Privacy</a> · <a href="https://forever-almanac.pages.dev">Forever Almanac (WoW: Forever news &amp; guides)</a> · <a class="is-hidden" data-link="discord">Discord</a> · <a class="is-hidden" data-link="support">Support us (Ko-fi)</a> · <a class="is-hidden" data-link="source">Source code</a></span>
    </div>
  </footer>
  <script src="assets/config.js"></script>
  ${siteScript}
  <!-- Cloudflare Web Analytics --><script type='module' src='https://static.cloudflareinsights.com/beacon.min.js' data-cf-beacon='{"token": "b49d01870ec141489d58416c5267976c"}'></script><!-- End Cloudflare Web Analytics -->`;

function addonPage(a) {
  const features = a.features.map(([t, d]) => `<li><strong>${esc(t)}</strong>${esc(d)}</li>`).join("\n        ");
  const cmds = a.commands.map(([c, d]) => `<tr><td><code>${esc(c)}</code></td><td>${esc(d)}</td></tr>`).join("\n        ");
  const faq = a.faq.map(([q, r]) => `<h3>${esc(q)}</h3><p class="mut">${esc(r)}</p>`).join("\n      ");
  const T = a.lang === "hu" ? HU : EN;
  return `${head(a.title, a.short, a.slug, a.lang || "en")}
<body style="--accent:${a.color}">
  ${header(a.slug)}
  <main class="wrap">
    <section class="hero">
      <div>
        <div class="kicker">${esc(a.tag)} · ${T.free}</div>
        <h1>${esc(a.name)}</h1>
        <p class="lead">${esc(a.lead)}</p>
        <div class="actions">
          <a class="btn btn-primary is-hidden" data-cf="${a.slug}" rel="noopener" target="_blank">${T.cf}</a>
          <span class="mut" id="soon-${a.slug}">${T.soon}</span>
          <a class="btn" href="#install">${T.how}</a>
        </div>
      </div>
      <img class="hero-logo" src="assets/logos/${a.slug}.svg" alt="${esc(a.name)} logo" width="320" height="320">
    </section>

    ${a.extra || ""}

    <h2>${T.what}</h2>
    <ul class="feature-list">
        ${features}
    </ul>

    ${adSlot(ADDONS[(ADDONS.indexOf(a) + 7) % ADDONS.length])}

    <h2>${T.why}</h2>
    ${a.need ? `<div class="need">
      <strong>Players asked for it.</strong>
      <blockquote>“${esc(a.need.text)}”</blockquote>
      <p class="mut" style="margin:6px 0 0;font-size:14px">${esc(a.need.src)}</p>
    </div>` : `<div class="need"><p style="margin:0">${esc(a.why)}</p></div>`}

    <h2>${T.cmds}</h2>
    <table>
        <tr><th>${T.cmd}</th><th>${T.does}</th></tr>
        ${cmds}
    </table>

    ${rxpMini}

    <h2 id="install">${T.install}</h2>
    <ol>
      ${T.inst(a).map((x) => `<li>${x}</li>`).join("\n      ")}
    </ol>

    <h2>${T.questions}</h2>
      ${faq}
  </main>
  ${footer}
</body>
</html>
`;
}

// Homepage grouping: readers browse by what they want to do; the featured list is the most-downloaded addons.
const GROUPS = [
  { id: "g-allinone", title: "All-in-one", slugs: ["everwise"] },
  { id: "g-groups", title: "Groups & raids", slugs: ["escortcheck", "rollcall", "questmates", "muster", "pacekeeper", "phasebook", "doorcheck", "keyward", "watchers-ledger", "slotwatch", "stonewise", "rezwise", "guildwise", "goodcompany", "talkkeys", "pugbook", "rollbook", "fairroll", "reservewise", "prepwise", "attendwise", "assignwise", "lootward", "gapwise", "benchwise", "stackwise", "deedbook", "passwise", "hailwise", "pitchwise", "depthwise", "closewise", "heraldwise"] },
  { id: "g-leveling", title: "Leveling & questing", slugs: ["hearthglow", "trainwise", "secondwind", "dingdiary", "packwise", "breather", "roomwise", "logkeeper", "edgewise", "rewardwise", "pointwise", "rankwise", "zonewise", "campwise", "alarmwise", "questscribe", "hearthbook", "runlog", "backlog", "altwise", "boonwise", "selfcheck", "pathwise", "weekwise", "feastwise", "cuewise", "rewindbook", "claimward", "levelward", "tallywise", "trainward", "rulewise", "pagewise", "grantwise", "creditward", "fixbook", "snagwise", "pullwise"] },
  { id: "g-gear", title: "Gear & professions", slugs: ["halftier", "clownsuit", "gearwise", "ilvlwise", "wearwise", "coatwise", "recipepocket", "cooldowner", "skillcap", "craftlore", "haul", "catchbook", "petwise", "shardwise", "setward", "mogward", "batchwise", "resistwise", "holdline", "stowwise", "scrollwise", "oomwise", "relicwise", "fitwise"] },
  { id: "g-economy", title: "Economy & inventory", slugs: ["cratewise", "vendorwise", "lootlore", "rarelore", "townlore", "repwise", "grindwise", "dustbag", "supplywise", "burnbook", "goldflow", "stashbook", "tradebook", "mailroom", "mailclock", "restock", "flightbook", "patchbook", "coinward", "oddsbook", "realwise", "craftward", "skinwise", "carrybook", "loadward"] },
  { id: "g-social", title: "Social & fun", slugs: ["wanderlust", "epitaph", "accents", "voicebox", "postcards", "reallifebuffs", "friendwise", "spotwise", "savewise", "openwise", "duelwise", "podium", "fieldbook", "honorwise", "queuewise", "markward"] },
  { id: "g-class", title: "Class helpers", slugs: ["stancewise", "aurawise", "heelwise", "ravenbook", "prayerwise", "ankhwise", "sheepwise", "pactbook", "formwise", "tunebook", "respecwise", "aimward"] },
  { id: "g-hu", title: "For Hungarian players", slugs: ["ekezetfix", "magyarlfg", "pugszotar", "gyorsmondat", "magyarora"] },
];
// Real CurseForge download counts, refreshed daily by scripts/update-downloads.mjs
// (own project plus every approved pack that contains the addon). Slugs missing from
// the list are not yet available on CurseForge, so they show "New" instead of a count.
const CF_DOWNLOADS = (() => {
  try { return JSON.parse(require("fs").readFileSync(require("path").join(__dirname, "cf-downloads.json"), "utf8")); }
  catch { return { asOf: "", counts: {} }; }
})();
const POPULAR_AT = 5; // a "Népszerű" badge needs at least this many downloads
const FEATURED = Object.entries(CF_DOWNLOADS.counts).filter(([, n]) => n >= POPULAR_AT).sort((a, b) => b[1] - a[1]).slice(0, 6).map(([sl]) => sl);
const dlLine = (a) => {
  const n = CF_DOWNLOADS.counts[a.slug];
  if (n === undefined) return `<p class="dl"><span class="badge badge-new">New</span></p>`;
  const pop = n >= POPULAR_AT ? `<span class="badge badge-pop">Popular</span> ` : "";
  return `<p class="dl">${pop}${n} download${n === 1 ? "" : "s"}</p>`;
};


function indexPage() {
  const searchText = (a) => [a.name, a.tag, a.short, a.lead, ...(a.features || []).map((f) => f[0]), ...(a.commands || []).map((c) => c[0])].join(" ");
  const card = (a) => `<a class="card addon-card" style="--c:${a.color}" href="${a.slug}.html" data-q="${esc(searchText(a))}">
        <img src="assets/logos/${a.slug}.svg" alt="" width="88" height="88">
        <div><div class="tag">${esc(a.lang === "hu" ? "For Hungarian players" : a.tag)}</div><h3>${esc(a.name)}</h3><p>${esc(a.short)}</p>${dlLine(a)}</div>
      </a>`;
  const grouped = new Set(GROUPS.flatMap((g) => g.slugs));
  const missing = ADDONS.filter((a) => !grouped.has(a.slug)).map((a) => a.slug);
  if (missing.length) console.warn("ungrouped addons:", missing.join(", "));
  const featured = FEATURED.map((sl) => ADDONS.find((x) => x.slug === sl)).filter(Boolean).map(card).join("\n      ");
  const groupNav = GROUPS.map((g) => `<a class="chip" href="#${g.id}">${esc(g.title)}</a>`).join("");
  const groupsHtml = GROUPS.map((g) => {
    const list = g.slugs.map((sl) => ADDONS.find((x) => x.slug === sl)).filter(Boolean);
    return `<section class="addon-group"><h3 class="group-title" id="${g.id}">${esc(g.title)} <span class="mut">(${list.length})</span></h3>
    <div class="grid">
      ${list.map(card).join("\n      ")}
    </div></section>`;
  }).join("\n      ");
  return `${head("Forever Workshop – small, free addons for WoW: Forever", "One hundred and forty free WoW: Forever addons: an all-in-one companion, a server restart countdown, an addon change watcher, a ledger for selling dungeon runs, a quest credit checker, a Skinning 315 planner, a quest spell reward check, a guild raid capacity planner, a Stranglethorn page tracker, a battleground reward check, a profession unlearn check, a relic checker, a mana planner, a mage scroll companion, a Forever rulebook, a raid readiness card, a mob train warning, a bag-space planner, a group invite helper, an Undermine Real tracker, a resistance planner for Onyxia, a drop-rate change checker, a battleground queue time estimator, a shared quest item tally, an addon action log, a BoP trade window keeper, a Create All batch watcher, a consumable stacking check, a transmog look guard, a fair raid bench, a set bonus guard, a stranger-gold guard, a respec price clock, a twink XP guard, a spell hotfix log, a quest reward guard, a server rollback witness, a group XP rule checker, a hotfix price-change log, a loot-setting witness for groups, a helper for every class (warrior stance bars, paladin auras, hunter pet manners, the rogue Ravenholdt grind, priest buff coverage, shaman Ankhs and totems, mage Polymorph sheets, the warlock Dreadsteed chain, druid form bars), a pick-up raid builder, a Barrow Deeps brooch and Watchers reputation tracker, an instance cap tracker, a raid night pace keeper, a Drakefire Amulet raid entry check, a trainer reminder, a spirit healer advisor, a level diary, a quest chain recorder, a group quest board, a where-to-buy tooltip, a personal drop rate tooltip, rare spawn alerts with respawn times, a nearest-repair-and-mailbox finder, a kills-to-Honored reputation planner, a skill-up chance tracker, an experience-per-minute grind ranking, a dusty bag finder, a how-long-do-my-supplies-last tracker, travel times between places, a book of players you grouped with, a who-won-what loot log, a pull-size learner, a fighting-versus-resting timer, fishing catch tables, a full-bags helper, a quest log tidier, a missing self-buff reminder, a weapon skill checker, crafting cooldowns on every character, a missed-whispers keeper, hearthstone binds for all characters, income and spending by source, flight times on the flight map, a vendor shopping list, durability and repair costs, hunter pet happiness, rested XP across your alts, poison and weapon oil timers, item counts across your alts and bank, expiring mail on your alts, dungeon run times and XP per hour, profession cap reminders, quest reward vendor prices, who is missing your class buff, unspent talent points and saved builds, old spell ranks on your action bars, when your friends were last online, coordinates and saved map spots, a gold goal for your mount, unopened clams and satchels, zone level ranges, item level on tooltips, soul shard reminders, duel records, soulstone tracking, trade logs, guild news, honor per player, personal timers, logout rested checks, gear sets, resurrection lists, escort ready checks, thank-you cards, campfire reminders, postcards, daily adventures, tombstones, outfit roasts, a /roll referee, silly accents, real-life buffs, voice lines, battleground awards, battleground history with full scoreboards, recipe tooltips, a mailbox with receipts, gathering gold per hour, quest keys, and five for Hungarian players (proper ő and ű, a Hungarian group finder, a pug slang dictionary, quick English phrases and Hungarian time).", "wanderlust")}
<body>
  ${header("")}
  ${adSlot(ADDONS[ADDONS.length - 1], "side")}
  <main class="wrap">
    <section class="hero">
      <div>
        <div class="kicker">Free addons for WoW: Forever</div>
        <h1>Small addons for a bigger adventure</h1>
        <p class="lead">Not another damage meter. Small addons for the fun and the friendly side of Forever: fewer ruined escorts, more thank-yous, warmer campfires, better memories, a little wonder every day, and a few that are simply here to make you laugh.</p>
        <div class="actions"><a class="btn btn-primary" href="#addons">See the addons</a><a class="btn" href="wanderlust.html#today">Today's adventures</a></div>
      </div>
      <img class="hero-logo" src="assets/logos/wanderlust.svg" alt="" width="320" height="320">
    </section>
    <h2 id="addons">The addons</h2>
    <div class="addon-search" role="search">
      <input id="addon-q" type="search" placeholder="Search ${ADDONS.length} addons: name, feature or command (e.g. honor, mail, /fb)" aria-label="Search addons" autocomplete="off">
      <span id="addon-count" class="mut small" aria-live="polite"></span>
    </div>
    <nav class="chips">${groupNav}</nav>
    <section id="featured-block"><h3 class="group-title">Most downloaded</h3>
    <div class="grid">
      ${featured}
    </div></section>
    ${groupsHtml}
    <p id="addon-none" class="mut is-hidden">No addon matches that. Try a shorter word, or <a href="https://github.com/DanielArpadfalvi/forever-workshop/issues/new?template=addon-request.yml">ask for a new addon</a>.</p>
    <script>{const q=document.getElementById("addon-q"),cnt=document.getElementById("addon-count"),none=document.getElementById("addon-none"),feat=document.getElementById("featured-block"),chips=document.querySelector(".chips");
const norm=t=>t.toLowerCase().normalize("NFD").replace(/[\\u0300-\\u036f]/g,"");
const groups=[...document.querySelectorAll(".addon-group")].map(g=>({g,cards:[...g.querySelectorAll(".addon-card")].map(c=>({c,t:norm(c.dataset.q||c.textContent)}))}));
const run=()=>{const words=norm(q.value).trim().split(/\\s+/).filter(Boolean);const on=words.length>0;let n=0;
feat.classList.toggle("is-hidden",on);chips.classList.toggle("is-hidden",on);
for(const {g,cards} of groups){let k=0;for(const {c,t} of cards){const hit=!on||words.every(w=>t.includes(w));c.classList.toggle("is-hidden",!hit);if(hit)k++;}g.classList.toggle("is-hidden",k===0);n+=k;}
none.classList.toggle("is-hidden",!on||n>0);cnt.textContent=on?n+" found":"";
const u=new URL(location);if(on)u.searchParams.set("q",q.value);else u.searchParams.delete("q");history.replaceState(null,"",u);};
q.addEventListener("input",run);
document.addEventListener("keydown",e=>{const a=document.activeElement;if(e.key==="/"&&a!==q&&!/input|textarea/i.test(a.tagName)){e.preventDefault();q.focus();}if(e.key==="Escape"&&a===q){q.value="";run();}});
const p=new URLSearchParams(location.search).get("q");if(p){q.value=p;run();}}</script>
    <h2>Our promise</h2>
    <div class="grid">
      <div class="card"><h3>Free, always</h3><p class="mut">Every feature is free. Nothing is ever locked behind a payment.</p></div>
      <div class="card"><h3>Open source</h3><p class="mut">Readable code under the MIT licence, as Blizzard's addon policy requires.</p></div>
      <div class="card"><h3>No data collection</h3><p class="mut">The addons keep their notes on your own computer. Nothing is sent anywhere.</p></div>
    </div>
    ${rxpMini}
  </main>
  ${footer}
</body>
</html>
`;
}

function privacyPage() {
  return `${head("Privacy – Forever Workshop", "What Forever Workshop collects: aggregate page views and anonymous affiliate clicks. No cookies, no accounts.", "privacy")}
<body>
  ${header("")}
  <main class="wrap">
    <section class="hero">
      <div>
        <div class="kicker">Legal</div>
        <h1>Privacy</h1>
        <p class="lead">Forever Workshop collects very little. Here is exactly what, why, and who processes it.</p>
      </div>
    </section>
    <h2>Short version</h2>
    <p>We set no cookies and no accounts. We count page views and outbound clicks in aggregate. Nothing identifies you personally, and the addons themselves send nothing anywhere.</p>
    <h2>What we collect</h2>
    <ul class="feature-list">
      <li><strong>Page views:</strong> Cloudflare Web Analytics. It is cookie-free and does not fingerprint visitors. It shows totals such as pages viewed and countries.</li>
      <li><strong>Clicks on affiliate and addon links:</strong> when you click, your browser sends the page path, a short label for the link (for example <code>restedxp-banner-8</code> or <code>curseforge:escortcheck</code>) and the time. These go to a database run by Supabase. We do not store your IP address, a cookie ID or anything else about you in that table.</li>
    </ul>
    <h2>What we do not collect</h2>
    <p class="need"><strong>Nothing from the game.</strong> The addons keep their data on your own computer and never send it to us.</p>
    <h2>Processors</h2>
    <ul class="feature-list">
      <li><strong>Cloudflare:</strong> hosting and page-view analytics.</li>
      <li><strong>Supabase:</strong> aggregate click counts.</li>
    </ul>
    <p class="mut">Like any web server, these providers may keep short-lived technical logs, such as IP addresses for security. Their own privacy policies apply to those logs.</p>
    <h2>Affiliate and advertising</h2>
    <p>The RestedXP links are affiliate links, and we earn a commission if you buy. Once you follow one, RestedXP's site and privacy policy apply. The advertising spaces on the site currently show our own addon cards, not third-party ads. If we ever add third-party ads, we will ask for consent first and update this page.</p>
    <h2>Your rights</h2>
    <p>Under the GDPR you can ask what we hold about you. Because we store nothing that identifies you, there is usually nothing to show. To ask anything, contact us on <a href="https://discord.gg/GB6FY7TFdR" rel="noopener">Discord</a>.</p>
    <p class="mut">Last updated: 2026-12-08.</p>
  </main>
  ${footer}
</body>
</html>
`;
}

fs.mkdirSync(path.join(SITE, "assets", "logos"), { recursive: true });
for (const a of ADDONS) {
  fs.copyFileSync(path.join(ROOT, "branding", a.slug + ".svg"), path.join(SITE, "assets", "logos", a.slug + ".svg"));
  fs.copyFileSync(path.join(ROOT, "branding", a.slug + "-32.png"), path.join(SITE, "assets", "logos", a.slug + "-32.png"));
  fs.writeFileSync(path.join(SITE, a.slug + ".html"), addonPage(a));
}
fs.writeFileSync(path.join(SITE, "index.html"), indexPage());
fs.writeFileSync(path.join(SITE, "privacy.html"), privacyPage());
const cfg = path.join(SITE, "assets", "config.js");
if (!fs.existsSync(cfg)) {
  fs.writeFileSync(cfg, `// Fill in each CurseForge link once the project is live; the download button appears by itself.
window.FW_CONFIG = {
  curseforge: {
    escortcheck: "",
    goodcompany: "",
    hearthglow: "",
    postcards: "",
    wanderlust: "",
    epitaph: "",
    clownsuit: "",
    rollcall: "",
    accents: "",
    reallifebuffs: "",
  },
};
`);
}
console.log("built", ADDONS.length + 1, "pages");
