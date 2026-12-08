-- Recapwise data: damage schools, defaults.
Recapwise = {}
local R = Recapwise

-- UNIT_COMBAT school bits.
R.SCHOOLS = { [1] = "Physical", [2] = "Holy", [4] = "Fire", [8] = "Nature", [16] = "Frost", [32] = "Shadow", [64] = "Arcane" }

R.WINDOW = 10        -- seconds before death shown in the recap
R.KEEP = 20          -- seconds of events kept while alive
R.MAX_DEATHS = 30
R.UNITS = { "player", "party1", "party2", "party3", "party4" }

R.DEFAULTS = {
  popup = true,      -- open the recap when you die
  party = true,      -- also recap party members' deaths (shown in chat, one line)
}
