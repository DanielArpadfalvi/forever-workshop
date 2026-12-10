-- Attendwise data: raids it starts on by itself, and defaults.
Attendwise = {}
local A = Attendwise

-- Forever raids from December 9, 2026. Any raid instance starts a record; these just get their short names.
A.RAIDS = {
  ["Onyxia's Lair"] = "Onyxia",
  ["Hyjal Summit"] = "Hyjal",
  ["The Barrow Deeps"] = "Barrow Deeps",
  ["Barrow Deeps"] = "Barrow Deeps",
}

A.DEFAULTS = {
  interval = 300,     -- seconds between roster snapshots
  credit = 50,        -- % of the night (snapshots) a raider must be there to count as attended
  late = 15,          -- minutes after the start: arriving later is "late"
  early = 15,         -- minutes before the end: leaving earlier is "left early"
  benchCounts = true, -- the bench counts as attended
  whisper = false,    -- answer "bench" whispers while recording (opt-in: /attend whisper on)
  auto = true,        -- start recording when you enter a raid instance in a raid group
  weeks = 8,          -- stats cover this many weeks
}

A.IDLE_END = 20 * 60  -- outside the raid instance this long: the record ends
A.MAX_RAIDS = 200
