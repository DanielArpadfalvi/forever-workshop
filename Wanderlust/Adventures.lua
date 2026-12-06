-- Wanderlust adventure pool and the daily pick.
-- The website uses the same list and the same pick (see site/assets/wanderlust.js),
-- so everyone sees the same three adventures on the same day.
-- Keep the order of this list stable: the daily pick depends on it.

local WL = {}
_G.Wanderlust = WL

WL.ADVENTURES = {
  { id = "wave",     text = "Wave at 3 strangers",                    goal = 3 },
  { id = "cheer",    text = "Cheer for 3 players",                    goal = 3 },
  { id = "thank",    text = "Thank a stranger",                       goal = 1 },
  { id = "hug",      text = "Hug someone",                            goal = 1 },
  { id = "bow",      text = "Bow to a player of the other faction",   goal = 1 },
  { id = "pet",      text = "Pet a creature (/pet)",                  goal = 1 },
  { id = "dance",    text = "Dance in an inn or a city",              goal = 1 },
  { id = "zones",    text = "Visit 3 different zones",                goal = 3 },
  { id = "discover", text = "Set foot somewhere you've never been",   goal = 1 },
  { id = "fish",     text = "Catch 5 fish",                           goal = 5 },
  { id = "flight",   text = "Take a flight path",                     goal = 1 },
  { id = "read",     text = "Read a book, plaque or letter",          goal = 1 },
  { id = "picture",  text = "Take a screenshot of a view you like",   goal = 1 },
  { id = "linger",   text = "Linger 3 minutes in an inn or city",     goal = 180 },
  { id = "group",    text = "Join a group with someone",              goal = 1 },
  { id = "hearth",   text = "Use your hearthstone",                   goal = 1 },
}

-- djb2 over the date string, then Park-Miller steps. All values stay below 2^53,
-- so Lua and JavaScript get exactly the same numbers.
local M = 2147483647.0
function WL.Pick(dateString, count)
  count = count or 3
  local h = 5381.0
  for i = 1, #dateString do h = (h * 33 + dateString:byte(i)) % M end
  if h == 0 then h = 1 end
  local n = #WL.ADVENTURES
  local picked, used = {}, {}
  while #picked < count do
    h = (h * 48271) % M
    local idx = (h % n) + 1
    if not used[idx] then used[idx] = true; picked[#picked + 1] = WL.ADVENTURES[idx] end
  end
  return picked
end
