-- Feastwise data: one table per holiday. Add another holiday (Lunar Festival, Hallow's End ...) by adding an
-- entry to Feastwise.HOLIDAYS and its key to Feastwise.ORDER; the logic and the board read only this shape.
--
-- Everything here comes from classic-era guides (December 2026) and is UNVERIFIED on WoW: Forever:
--   * dates are "expected" until the game's calendar or the game itself (an event quest or NPC) confirms them;
--   * quest IDs are candidates: Feastwise only trusts an ID after the game shows that ID with the expected title,
--     and learns a new ID when a quest with the expected title is handed in under a different one;
--   * level gates are approximate (guides disagree), and the quest giver in game always wins.
Feastwise = {}
local F = Feastwise

-- Step fields:
--   key, name, short (board column), titles (every spelling the game may use; matched exactly, case and
--   punctuation ignored), ids = { Alliance = {..}, Horde = {..} } (candidates), level (guide gate),
--   kind = "quest" | "present", optional = true (shown only once the game shows that it exists),
--   after = step key it follows, needs = { { id, name, n, where } } (guide numbers), giver, note.
F.HOLIDAYS = {
  winterveil = {
    key = "winterveil",
    name = "Feast of Winter Veil",
    -- Expected window in realm time (guides; dates come from client data, not from Blizzard).
    start = { month = 12, day = 15, hour = 6, minute = 0 },
    finish = { month = 1, day = 2, hour = 6, minute = 0 },
    finalDays = 3,                       -- the last days get a "quests not handed in are lost" warning
    -- How the game's calendar may name it (lower case, part of the title) and the holiday ID used by
    -- later clients (unverified on Forever).
    calendarTitles = { "winter veil" },
    calendarIDs = { [141] = true },
    -- NPCs that only appear during the event: talking to one confirms it is on.
    npcs = { "Greatfather Winter", "Great-father Winter" },
    datesNote = "Dates from guides (Dec 15, 06:00 to Jan 2, realm time), not from Blizzard.",
    steps = {
      { key = "here", short = "Here!", name = "Greatfather Winter is Here!",
        titles = { "Greatfather Winter is Here!", "Great-father Winter is Here!" },
        ids = { Alliance = { 7022 }, Horde = { 6961 } }, level = 10, kind = "quest",
        giver = "Smokywood Pastures vendors in Ironforge, Stormwind, Orgrimmar, Thunder Bluff, Undercity" },
      { key = "treats", short = "Treats", name = "Treats for Greatfather Winter", after = "here",
        titles = { "Treats for Greatfather Winter", "Treats for Great-father Winter" },
        ids = { Alliance = { 7025 }, Horde = { 6962 } }, level = 10, kind = "quest",
        giver = "Greatfather Winter (Ironforge) / Great-father Winter (Orgrimmar)",
        needs = {
          { id = 17197, name = "Gingerbread Cookie", n = 5, where = "Cooking with Recipe: Gingerbread Cookie" },
          { id = 1179, name = "Ice Cold Milk", n = 1, where = "innkeepers" },
        },
        note = "Needs Cooking for the cookies (Recipe: Gingerbread Cookie; Holiday Spices from Smokywood Pastures vendors)." },
      { key = "reason", short = "Reason", name = "The Reason for the Season",
        titles = { "The Reason for the Season" },
        ids = { Alliance = { 7062 }, Horde = { 6964 } }, level = 10, kind = "quest",
        giver = "Goli Krumn (Ironforge) / Furmund (Orgrimmar)" },
      { key = "feast", short = "Feast", name = "The Feast of Winter Veil", after = "reason",
        titles = { "The Feast of Winter Veil" },
        ids = { Alliance = { 7063 }, Horde = { 7061 } }, level = 10, kind = "quest",
        giver = "Historian Karnik (Ironforge) / Sagorne Creststrider (Thunder Bluff)" },
      { key = "stolen", short = "Stolen", name = "Stolen Winter Veil Treats",
        titles = { "Stolen Winter Veil Treats" },
        ids = { Alliance = { 7042 }, Horde = { 6963 } }, level = 30, kind = "quest",
        giver = "Wulmort Jinglepocket (Ironforge) / Kaymard Copperpinch (Orgrimmar)",
        note = "The Greench chain. Guides disagree on the level (30 to 60)." },
      { key = "meanone", short = "Greench", name = "You're a Mean One...", after = "stolen",
        titles = { "You're a Mean One...", "You're a Mean One" },
        ids = { Alliance = { 7043 }, Horde = { 6983 } }, level = 30, kind = "quest",
        giver = "Sacks, the Strange Snowman (Growless Cave, Alterac Mountains)",
        note = "Kill The Abominable Greench; group kills count." },
      { key = "thanks", short = "Thanks", name = "A Smokywood Pastures' Thank You!", after = "meanone",
        titles = { "A Smokywood Pastures' Thank You!", "A Smokywood Pastures Thank You!" },
        ids = { Alliance = { 7045 }, Horde = { 6984 } }, level = 30, kind = "quest",
        giver = "Sacks, then Greatfather Winter" },
      { key = "metzen", short = "Metzen", name = "Metzen the Reindeer",
        titles = { "Metzen the Reindeer" },
        ids = { Alliance = { 8762 }, Horde = { 8746 } }, level = 40, kind = "quest",
        giver = "Wulmort Jinglepocket (Ironforge) / Kaymard Copperpinch (Orgrimmar)",
        note = "Metzen is held in Searing Gorge or off the Tanaris coast; sprinkle the Pouch of Reindeer Dust on him." },
      { key = "hero", short = "Hero", name = "The Hero of the Day", after = "metzen", optional = true,
        titles = { "The Hero of the Day" },
        ids = { Alliance = { 8763 }, Horde = { 8799 } }, level = 40, kind = "quest",
        giver = "Wulmort Jinglepocket / Kaymard Copperpinch",
        needs = { { id = 8150, name = "Deeprock Salt", n = 1, where = "guides; the quest text in game wins" } },
        note = "May not exist on Forever: shown only once the game shows it." },
      -- Presents: Feastwise never assumes when they can be opened. A present counts as collected once the game
      -- shows it (in your bags, or its quest handed in); whether it can be opened is what the game says.
      { key = "gaily", short = "Gaily", name = "Gaily Wrapped Present", kind = "present",
        titles = { "A Gaily Wrapped Present", "Gaily Wrapped Present" }, item = { id = 21310, name = "Gaily Wrapped Present" } },
      { key = "shaken", short = "Shaken", name = "Gently Shaken Gift", kind = "present",
        titles = { "A Gently Shaken Gift", "Gently Shaken Gift" }, item = { id = 21271, name = "Gently Shaken Gift" } },
      { key = "careful", short = "Careful", name = "Carefully Wrapped Present", kind = "present",
        titles = { "A Carefully Wrapped Present", "Carefully Wrapped Present" }, item = { id = 21191, name = "Carefully Wrapped Present" } },
      { key = "ticking", short = "Ticking", name = "Ticking Present", kind = "present",
        titles = { "A Ticking Present", "Ticking Present" }, item = { name = "Ticking Present" } },
      { key = "festive", short = "Festive", name = "Festive Gift", kind = "present",
        titles = { "A Festive Gift", "Festive Gift" }, item = { name = "Festive Gift" } },
    },
    presentsNote = "Presents appear under the tree in the capitals. Guides mention one that needs level 20; the tree in game decides.",
    -- Bought or carried for the event; shown with bag counts (no quest needs them).
    extras = {
      { id = 17202, name = "Snowball", where = "Smokywood Pastures vendors" },
    },
  },
}
F.ORDER = { "winterveil" }
