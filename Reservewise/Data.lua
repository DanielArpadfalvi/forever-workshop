-- Reservewise data: raids, message formats and defaults for soft reserves on WoW: Forever.
Reservewise = {}
local R = Reservewise

-- Forever raids from December 9, 2026. Any other name works too: the session simply carries the name.
R.RAIDS = {
  { key = "barrow", name = "Barrow Deeps", size = 10 },
  { key = "hyjal", name = "Hyjal Summit", size = 20 },
  { key = "ony", name = "Onyxia's Lair", size = 40 },
}

-- English fallback for the /roll result; the client's RANDOM_ROLL_RESULT wins when present.
R.ROLL_FORMAT = "%s rolls %d (%d-%d)"

R.DEFAULTS = {
  limit = 1,        -- reserves per player
  rollTime = 30,    -- seconds a reserve roll stays open
  whisper = true,   -- answer "sr" whispers while a session is open
  tooltip = true,   -- reserve lines on item tooltips
}

R.WHISPER_HELP = "Reservewise: whisper 'sr [item]' to reserve (shift-click the item or type its name), 'sr list' to see yours, 'sr clear' to remove them."
