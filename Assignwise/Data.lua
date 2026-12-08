-- Assignwise data: raid icons, name tokens, starter templates, defaults.
Assignwise = {}
local A = Assignwise

A.PREFIX = "Assignwise"
A.LOGIN_GRACE = 10

-- {skull} style raid icons, as the chat accepts them; index = raid target icon number.
A.ICONS = { star = 1, circle = 2, diamond = 3, triangle = 4, moon = 5, square = 6, cross = 7, x = 7, skull = 8,
  rt1 = 1, rt2 = 2, rt3 = 3, rt4 = 4, rt5 = 5, rt6 = 6, rt7 = 7, rt8 = 8 }

-- Words in a names list that stand for several people.
A.CLASS_WORDS = {
  warrior = "WARRIOR", warriors = "WARRIOR", paladin = "PALADIN", paladins = "PALADIN", hunter = "HUNTER", hunters = "HUNTER",
  rogue = "ROGUE", rogues = "ROGUE", priest = "PRIEST", priests = "PRIEST", shaman = "SHAMAN", shamans = "SHAMAN",
  mage = "MAGE", mages = "MAGE", warlock = "WARLOCK", warlocks = "WARLOCK", druid = "DRUID", druids = "DRUID",
}
A.ALL_WORDS = { ["*"] = true, all = true, everyone = true, raid = true }

A.TEMPLATES = {
  { name = "Trash", text = "Kill order: {skull} > {cross} > {square}\n{skull}: \n{cross}: \n{square}: \nHeal tanks: \nHeal raid: \nInterrupts: \nCrowd control {moon}: " },
  { name = "Boss", text = "{skull} Main tank: \nOff tank: \nHeal main tank: \nHeal off tank: \nHeal raid: \nDispel: priests, paladins\nDecurse: mages, druids\nInterrupts: \nEveryone: stay out of fire, wait for sunders" },
  { name = "Onyxia", text = "Main tank: \nHeal main tank: \nWhelps left: \nWhelps right: \nHeal raid: \nPhase 2: ranged spread under her, melee stays away from the tail\nFear ward or tremor on tank: \nEveryone: move away from the breath line, no casting into fear" },
}

A.DEFAULTS = {
  showFrame = true,      -- small "your job" frame for members
  readyPopup = true,     -- show your lines again at the ready check
  sound = true,
}

A.MAX_LINE = 200         -- longest line sent or posted
A.MAX_LINES = 40
