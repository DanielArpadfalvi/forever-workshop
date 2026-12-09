-- Rulewise: what does Forever do differently here?
-- WoW: Forever plays like Classic but changes many rules, and the changes surprise new and returning players at the
-- worst moment: the dungeon run that gave no XP, the Need roll on a Bind on Equip ring, the world buffs gone at the
-- raid door. Rulewise keeps a short, dated rulebook of those differences and shows the right note at the moment it
-- matters, once, out of combat:
-- * Notes: what Forever does, what Classic did, how sure we are (Blizzard notes / many players / a report) and the date.
-- * Live lines: what it means for you right now (your group's level gap, your saved raids, the respec price the
--   trainer asks, the item being rolled, your reagent bag slot). Anything unreadable is said to be unknown.
-- * /rules: the whole rulebook, new notes for your level first; /rules tour walks through the ones you have not seen.
-- Read-only: no chat or addon messages, no item or cursor use, no protected calls, no tooltip or chat hooks.
Rulewise = {}
local W = Rulewise
W.VERSION = "0.1.0"
W.DATA_DATE = "2026-12-09"     -- when the notes were last checked
W.DATA_AT = 1796774400         -- the same day as a Unix time (2026-12-09 00:00 UTC)
W.STALE_DAYS = 60              -- after this many days a note says it may be outdated
W.CAP = 60                     -- Forever's level cap, even when the client says more
W.SETTLE = 3                   -- seconds after a loading screen before the instance is read
W.AFTER_COMBAT = 2             -- seconds after combat before a waiting note shows
W.ROLL_LIFE = 300              -- a loot-roll note is dropped after this many seconds
W.BAG_GAP = 60                 -- seconds between two reagent-bag checks
W.MAX_QUEUE = 8                -- notes waiting at once
W.LOGIN_QUIET = 10             -- seconds after login or /reload in which bag and raid-group events stay quiet
W.MAX_STR = 80

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
-- true / false, or nil when unknown (secret, error or an odd value)
local function bool(v)
  if isSecret(v) then return nil end
  if v == true or v == 1 then return true end
  if v == false or v == 0 or v == nil then return false end
  return nil
end
W.isSecret, W.str, W.num, W.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
local function try(f, ...)
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f, ...)
  return ok, v
end
-- a yes/no read: nil when the call failed or the answer is hidden (unknown is never "no")
local function ask(f, ...)
  local ok, v = try(f, ...)
  if not ok then return nil end
  return bool(v)
end
W.call, W.ask = call, ask

local db, me
local session = { combat = false, queue = {}, current = nil, token = 0, pumpToken = 0, lastInstance = nil,
  raidGroupDone = false, lastBagCheck = -1000, clearAsk = nil }
W.session = session

local function clockNow() return (GetTime and num(call(GetTime))) or 0 end
local function now() return (time and num(call(time))) or 0 end
W.clockNow, W.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff80c0e0Rulewise:|r " .. msg) end end
W.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
W.plural = plural

function W.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and call(InCombatLockdown) == true or false
end
W.InCombat = inCombat

-- Text ---------------------------------------------------------------------------------------------------------------------
-- Cuts a string to at most n bytes without splitting a UTF-8 character.
function W.Cut(s, n)
  s = tostring(s or "")
  n = math.max(0, math.floor(n or 0))
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
W.trim = trim
-- Strips colour codes, links and textures; nil when nothing readable is left.
local function clean(s, n)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", "")
  s = trim(s)
  if s == "" then return nil end
  return W.Cut(s, n or W.MAX_STR)
end
W.Clean = clean

-- Plain text for the copy box: no colour codes, links or textures, and no "|" left at all (a doubled "||" would be
-- copied as two characters, and a lone one starts an escape code in the edit box).
function W.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", "")
  s = s:gsub("|n", "\n"):gsub("|", "/")
  return s
end

function W.Money(c)
  c = num(c)
  if not c or c < 0 then return nil end
  c = math.floor(c + 0.5)
  local g, s, k = math.floor(c / 10000), math.floor((c % 10000) / 100), c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if k > 0 or #parts == 0 then parts[#parts + 1] = k .. "c" end
  return table.concat(parts, " ")
end

function W.Ago(sec)
  sec = num(sec)
  if not sec or sec < 60 then return "just now" end
  if sec < 3600 then return plural(math.floor(sec / 60), "minute") .. " ago" end
  if sec < 86400 then return plural(math.floor(sec / 3600), "hour") .. " ago" end
  return plural(math.floor(sec / 86400), "day") .. " ago"
end

function W.Span(sec)
  sec = num(sec)
  if not sec or sec < 0 then return nil end
  if sec < 3600 then return plural(math.max(1, math.floor(sec / 60)), "minute") end
  if sec < 86400 then return plural(math.floor(sec / 3600), "hour") end
  local d = math.floor(sec / 86400)
  local h = math.floor((sec % 86400) / 3600)
  if h > 0 then return plural(d, "day") .. " " .. plural(h, "hour") end
  return plural(d, "day")
end

-- Reading the game ---------------------------------------------------------------------------------------------------------
-- Your level, capped at Forever's 60; nil when unreadable.
function W.Level()
  local l = num(call(rawget(_G, "UnitLevel"), "player"))
  if not l or l <= 0 then return nil end
  return math.min(math.floor(l), W.CAP)
end

function W.InstanceKind()
  local ok, inside, kind = pcall(rawget(_G, "IsInInstance") or function() return false, "none" end)
  if not ok or isSecret(inside) or isSecret(kind) then return nil end
  if inside ~= true and inside ~= 1 then return "none" end
  return str(kind) or "unknown"
end

-- A key for the instance you are in, so one entry triggers once ("party:36"); nil when unreadable.
function W.InstanceKey(kind)
  local f = rawget(_G, "GetInstanceInfo")
  local name, id
  if f then
    local ok, n, _, _, _, _, _, _, i = pcall(f)
    if ok then name, id = str(n), num(i) end
  end
  if id then return kind .. ":" .. id end
  if name then return kind .. ":" .. name end
  return nil
end

-- Highest level in your group: hi, unknown (a member could not be read), members counted.
function W.GroupLevels()
  local mine = W.Level()
  if not mine then return nil, true, 0 end
  local hi, unknown, n = mine, false, 1
  local grouped = ask(rawget(_G, "IsInGroup"))
  if grouped == nil then return mine, true, 1 end
  if not grouped then return hi, false, 1 end
  local raid = ask(rawget(_G, "IsInRaid"))
  if raid == nil then return mine, true, 1 end
  local units = {}
  if raid then for i = 1, 40 do units[#units + 1] = "raid" .. i end
  else for i = 1, 4 do units[#units + 1] = "party" .. i end end
  for _, u in ipairs(units) do
    local ex = ask(rawget(_G, "UnitExists"), u)
    if ex == nil then unknown = true
    elseif ex then
      local isMe = ask(rawget(_G, "UnitIsUnit"), u, "player")
      if isMe == nil then unknown = true
      elseif not isMe then
        n = n + 1
        local l = num(call(rawget(_G, "UnitLevel"), u))
        if not l or l <= 0 then unknown = true
        elseif l > hi then hi = math.min(math.floor(l), W.CAP) end
      end
    end
  end
  return hi, unknown, n
end

-- Raids you are saved to: list of { name, reset, extended }, or nil when any entry cannot be read.
function W.SavedRaids()
  local count = rawget(_G, "GetNumSavedInstances")
  local info = rawget(_G, "GetSavedInstanceInfo")
  if type(count) ~= "function" or type(info) ~= "function" then return nil end
  local n = num(call(count))
  if not n or n < 0 then return nil end
  local out = {}
  for i = 1, math.min(math.floor(n), 60) do
    local ok, name, _, reset, _, locked, extended, _, isRaid = pcall(info, i)
    if not ok then return nil end
    local raid, lock, ext = bool(isRaid), bool(locked), bool(extended)
    if raid == nil or lock == nil or ext == nil then return nil end
    -- an extended lockout counts as saved
    if raid and (lock or ext) then
      local nm = clean(name)
      if not nm then return nil end
      out[#out + 1] = { name = nm, reset = num(reset), extended = ext }
    end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

local function containerAPI()
  local C = rawget(_G, "C_Container")
  local slots = (C and C.GetContainerNumSlots) or rawget(_G, "GetContainerNumSlots")
  local free = (C and C.GetContainerNumFreeSlots) or rawget(_G, "GetContainerNumFreeSlots")
  return slots, free
end

-- The reagent bag slot: its size (0 = empty), or nil when this client has none or it cannot be read.
function W.ReagentSlots()
  local E = rawget(_G, "Enum")
  local idx = E and type(E.BagIndex) == "table" and num(E.BagIndex.ReagentBag)
  if not idx then return nil end
  local slots = containerAPI()
  local n = num(call(slots, idx))
  if not n or n < 0 then return nil end
  return math.floor(n)
end

-- Free slots in your general bags (backpack and bags 1-4, family 0); nil when any bag cannot be read.
function W.GeneralFree()
  local _, free = containerAPI()
  if type(free) ~= "function" then return nil end
  local total = 0
  for bag = 0, 4 do
    local ok, f, family = pcall(free, bag)
    if not ok then return nil end
    f, family = num(f), num(family)
    if not f or (family == nil and bag ~= 0) then return nil end
    if (family or 0) == 0 then total = total + math.max(0, math.floor(f)) end
  end
  return total
end

local function itemInfo(link)
  local C = rawget(_G, "C_Item")
  local f = (C and C.GetItemInfo) or rawget(_G, "GetItemInfo")
  if type(f) ~= "function" then return nil end
  local ok, name, _, _, _, _, _, _, _, _, _, _, _, _, bindType = pcall(f, link)
  if not ok then return nil end
  return str(name), num(bindType)
end

-- A loot roll: { rollID, name, boe } where boe is true / false, or nil when the item is not loaded yet.
function W.ReadRoll(rollID)
  rollID = num(rollID)
  if not rollID then return nil end
  local ok, _, name, _, _, bop = pcall(rawget(_G, "GetLootRollItemInfo") or error, rollID)
  if not ok then return nil end
  local link = str(call(rawget(_G, "GetLootRollItemLink"), rollID))
  local nm = clean(name)
  local boe
  local bp = bool(bop)
  if bp == true then boe = false
  elseif bp == false and link then
    local iname, bindType = itemInfo(link)
    nm = nm or clean(iname)
    if bindType == 2 then boe = true elseif bindType then boe = false end
  end
  return { rollID = rollID, name = nm, boe = boe }
end

-- The notes ----------------------------------------------------------------------------------------------------------------
-- status: "confirmed" (Blizzard notes or the game itself), "common" (guides and many players agree),
-- "reported" (player reports, not confirmed). on: the situations that show the note by itself.
W.STATUS = {
  confirmed = "Confirmed",
  common = "Guides and many players",
  reported = "Player reports, not confirmed",
}
W.CATS = { "Levelling", "Groups and loot", "Dungeons and raids", "Talents", "Professions and economy", "Interface", "PvP" }

W.RULES = {
  { id = "dungeonxp", rev = 1, cat = "Levelling", min = 10, on = { dungeon = true }, live = "group", related = "Gapwise",
    title = "No dungeon XP when someone is 13+ levels above the enemy",
    text = "In a dungeon, a kill gives nobody in the group experience when any member is more than 12 levels above that enemy. Kill XP is also shared by level, so a much higher friend takes most of it.",
    classic = "New in Forever. The first version (November 13) gave nobody XP when an enemy was gray to any member; on November 14 it became more than 12 levels.",
    status = "confirmed", source = "Blizzard hotfix notes, November 13 and 14 (forum t/2403040, t/2416343)" },
  { id = "marksxp", rev = 1, cat = "Levelling", min = 30, at = 40, on = { bg = true }, onMin = 36, live = "marks",
    title = "Battleground Marks: no XP from level 40",
    text = "Players report that turning in Battleground Marks stops giving experience at level 40. If you level through battlegrounds, plan quests or dungeons from 40.",
    status = "reported", source = "Blizzard forum, December 9: \"Marks stop giving EXP @ 40\" (t/2444206)" },
  { id = "socialaggro", rev = 1, cat = "Levelling", min = 1, related = "Trainward",
    title = "Creatures chasing someone else can turn on you",
    text = "Players report that creatures running after another player may attack you as they pass, or when they lose their runner. Give a train of creatures a wide berth.",
    status = "reported", source = "Blizzard forum, December 9: \"Is the new social aggro behavior of mobs an intended change?\" (t/2444083)" },
  { id = "boptrade", rev = 1, cat = "Groups and loot", min = 10, on = { dungeon = true }, related = "Passwise",
    title = "Soulbound loot can be traded for 2 hours",
    text = "A soulbound item you loot in a group can be traded for 2 hours to anyone who could also loot it; the tooltip shows the time left. A wrong Need roll can be fixed by trading the item on.",
    classic = "The original 2004 game had no such window; WoW Classic (2019) has the same 2-hour trade.",
    status = "common", source = "Players on the Blizzard forum (t/2432716, t/2434546); the loot-trade rule of the modern client" },
  { id = "needboe", rev = 1, cat = "Groups and loot", min = 10, on = { roll = true }, live = "roll", related = "Fairroll",
    title = "Need on a Bind on Equip item does not bind it",
    text = "Whoever wins a Need roll on a Bind on Equip item gets it unbound and can sell it. Many groups ask you to Need only on items you will wear: agree on the rules before the first roll.",
    classic = "The same as in Classic; many players ask Blizzard to change it.",
    status = "common", source = "Blizzard forum: \"Make Need = Bind for BoEs\" (December 8, t/2443684), \"Rolling need on BOEs should make the item soulbound\" (t/2422732)" },
  { id = "keys", rev = 1, cat = "Dungeons and raids", min = 30, related = "Keyward",
    title = "Keys and attunements belong to one character",
    text = "Dungeon keys and attunements (Crescent Key, Skeleton Key, the Dalaran Sewer Key, Drakefire Amulet) are per character, not shared by your account. Check who has the key before the group walks in.",
    classic = "The same as in Classic, unlike the account-wide unlocks of the modern game.",
    status = "common", source = "Keyward research; Conquest Capped attunement guide" },
  { id = "reals", rev = 1, cat = "Dungeons and raids", min = 55, at = 55, on = { dungeon = true }, onMin = 55, related = "Realwise",
    title = "Tarnished Undermine Reals: once per boss per day",
    text = "Most level 55+ dungeon bosses pay each character Tarnished Undermine Reals once per daily lockout; final bosses reportedly give more. Resetting the instance does not refresh them.",
    classic = "New in Forever.",
    status = "common", source = "Blizzard forum \"Tier 0 & Undermine Real\" (t/2442031); Conquest Capped guide" },
  { id = "worldbuffs", rev = 1, cat = "Dungeons and raids", min = 58, at = 60, on = { raid = true, raidgroup = true }, related = "Prepwise",
    title = "World buffs fall off when you enter a raid",
    text = "Forever removes world buffs when you enter a raid. Flasks, elixirs and food are what you bring instead; elixirs and food are lost when you die.",
    classic = "In Classic, world buffs stayed on inside raids.",
    status = "confirmed", source = "Blizzard hotfix notes, November 23 (forum t/2403040); Conquest Capped consumables guide" },
  { id = "raidlock", rev = 1, cat = "Dungeons and raids", min = 58, at = 60, on = { raid = true, raidgroup = true }, live = "saved", related = "Doorcheck",
    title = "Weekly raid lockouts, and level 60 to enter",
    text = "Since December 9, Barrow Deeps, Hyjal and Onyxia's Lair have weekly lockouts, and every Forever raid needs level 60. Onyxia's Lair still needs the Drakefire Amulet in your bags.",
    status = "confirmed", source = "Blizzard raid opening notes, December 9" },
  { id = "respec", rev = 1, cat = "Talents", min = 10, on = { respec = true }, live = "respec", related = "Respecwise",
    title = "The respec price drops a step each week",
    text = "The talent reset price goes down one step for each week you go without a respec (players saw 10g fall to 5g after a week). Players also report that both talent specs share one price.",
    classic = "In Classic the price rose up to 50g and dropped by 5g a month, never below 10g.",
    status = "common", source = "Blizzard forum: \"Respec costs not resetting weekly?\" (t/2441202), \"WTF is with respec costs\"" },
  { id = "writs", rev = 1, cat = "Professions and economy", min = 10, related = "Weekwise",
    title = "Craftsman's Writs are one-time quests",
    text = "Since the December 8 hotfix, Craftsman's Writs are one-time quests instead of dailies, with bigger rewards, and their destinations show on the map. Their reputation unlocks profession recipes.",
    classic = "New in Forever.",
    status = "confirmed", source = "Blizzard hotfix notes, December 8" },
  { id = "crates", rev = 1, cat = "Professions and economy", min = 10, related = "Cratewise",
    title = "A Waylaid Supply Crate takes one bundle",
    text = "Waylaid Supply Crates drop in the world. Each takes ONE of several material bundles; fill it, then turn the sealed crate in for Merchant's Favor: Marcy Baker in Redridge (Alliance) or Dokimi west of the Crossroads (Horde).",
    classic = "New in Forever.",
    status = "common", source = "Cratewise research; Blizzard forum \"Can someone explain writs and crates to me\" (December 9, t/2444436)" },
  { id = "hotfixes", rev = 1, cat = "Professions and economy", min = 1, related = "Patchbook",
    title = "Hotfixes often change things without a note",
    text = "Forever is tuned often, and some hotfixes change vendor prices, set bonuses or item effects without a patch note (in early December the price vendors pay for some end-game materials, such as Golem Hearts, fell 80%). Before you call something a bug, check the latest hotfix thread.",
    status = "common", source = "Blizzard forum: \"Unannounced 80% Vendor Price Nerfs\" (December 8, t/2443035), \"Dec 8 Hotfix UNLISTED patch notes\" (t/2444457)" },
  { id = "reagentbag", rev = 1, cat = "Interface", min = 5, on = { bags = true }, live = "reagent", related = "Stowwise",
    title = "The fifth bag slot is for a reagent bag",
    text = "Next to your four bags there is a reagent bag slot. A reagent bag there holds only items marked \"Crafting Reagent\", so it does not help with quest items, gear or most other loot.",
    classic = "Classic had four bag slots.",
    status = "confirmed", source = "The game client; Blizzard forum \"Will Reagent bags be fixed next week?\" (t/2433374)" },
  { id = "client", rev = 1, cat = "Interface", min = 1,
    title = "A modern client under the classic world",
    text = "Bars, minimap and frames are the modern ones: Edit Mode moves them, and quest markers and character models are game settings. Classic and retail addons do not load, so get the Forever versions. Combat data is hidden from addons, so damage meters and aura tools are limited.",
    status = "common", source = "Conquest Capped and KingBoost addon guides" },
  { id = "pvpboots", rev = 1, cat = "PvP", min = 55, related = "Setward",
    title = "Epic PvP boots leave the blue set",
    text = "Players report that upgrading the PvP boots to the epic version at Rank 9 takes them out of the blue set, so you can lose the 2-piece bonus (posters name 20 Stamina or 40 attack power).",
    status = "reported", source = "Blizzard forum PSA, December 9 (t/2444233)" },
}
W.BY_ID = {}
for i, r in ipairs(W.RULES) do r.order = i; W.BY_ID[r.id] = r end

-- Live lines: what a note means for you right now -------------------------------------------------------------------------
W.LIVE = {}

function W.LIVE.group()
  local hi, unknown, n = W.GroupLevels()
  if not hi then return "Your level is unknown right now." end
  if n <= 1 and not unknown then
    return "You are on your own: the rule matters once someone 13+ levels above an enemy joins."
  end
  local limit = hi - 13
  local lead = unknown and ("Highest known level in your group: " .. hi .. " (a member's level is unknown, so the limit may be higher). ")
    or ("Highest level in your group: " .. hi .. ". ")
  if limit < 1 then
    return lead .. "Nobody is 13+ levels above any enemy, so this rule costs no XP" .. (unknown and " as far as can be read." or ".")
  end
  return lead .. "Enemies of level " .. limit .. " and below give nobody kill XP."
end

function W.LIVE.marks()
  local l = W.Level()
  if not l then return nil end
  if l >= 40 then return "You are level " .. l .. ": by these reports, Marks give you no XP." end
  return "You are level " .. l .. ": Marks still give you XP until 40, by these reports."
end

function W.LIVE.saved()
  local list = W.SavedRaids()
  if not list then return "Your raid lockouts are unknown right now (they load after the raid info is read)." end
  if #list == 0 then return "You are not saved to any raid right now." end
  local parts = {}
  for _, s in ipairs(list) do
    local span = s.reset and s.reset > 0 and W.Span(s.reset)
    parts[#parts + 1] = s.name .. (span and (" (resets in " .. span .. ")") or "") .. (s.extended and " (extended)" or "")
  end
  return "Saved: " .. table.concat(parts, ", ") .. "."
end

function W.LIVE.respec(ctx)
  local out = {}
  local cost = ctx and num(ctx.cost)
  local money = cost and W.Money(cost)
  if money then out[#out + 1] = "The trainer asks " .. money .. "."
  elseif ctx and ctx.trigger == "respec" then out[#out + 1] = "The price shown could not be read." end
  local prev = ctx and ctx.prev
  if type(prev) == "table" and num(prev.cost) and num(prev.at) then
    local ago = now() - prev.at
    if ago >= 60 then
      out[#out + 1] = "Last time you saw " .. W.Money(prev.cost) .. ", " .. W.Ago(ago) .. "."
    end
  end
  if #out == 0 then return nil end
  return table.concat(out, " ")
end

function W.LIVE.roll(ctx)
  if not ctx or not ctx.item then return nil end
  return "Rolling now: " .. ctx.item .. " (Bind on Equip)."
end

function W.LIVE.reagent()
  local n = W.ReagentSlots()
  if n == nil then return nil end
  if n == 0 then return "Your reagent bag slot is empty." end
  return "Your reagent bag has " .. plural(n, "slot") .. "."
end

function W.LiveLine(rule, ctx)
  local f = rule.live and W.LIVE[rule.live]
  if not f then return nil end
  local ok, line = pcall(f, ctx)
  if ok and type(line) == "string" and line ~= "" then return line end
  return nil
end

-- A note's text --------------------------------------------------------------------------------------------------------------
W.GREY, W.WHITE, W.YELLOW, W.BLUE, W.GREEN = "|cff909090", "|cffffffff", "|cffffd060", "|cff80c0e0", "|cff80e080"

function W.Stale()
  local t = now()
  return t > 0 and t - W.DATA_AT > W.STALE_DAYS * 86400
end

function W.StatusText(rule)
  local s = (W.STATUS[rule.status] or "Unknown") .. ": " .. rule.source .. ". As of " .. W.DATA_DATE
  if W.Stale() then s = s .. " (may be outdated: Forever changes often)" end
  return s .. "."
end

-- The body of a note as lines: { text, colour }.
function W.NoteLines(rule, ctx)
  local lines = { { rule.text, W.WHITE } }
  if rule.classic then lines[#lines + 1] = { rule.classic, W.GREY } end
  local live = W.LiveLine(rule, ctx)
  if live then lines[#lines + 1] = { live, W.YELLOW } end
  lines[#lines + 1] = { W.StatusText(rule), W.GREY }
  if rule.related then lines[#lines + 1] = { "More help: the " .. rule.related .. " addon.", W.GREY } end
  return lines
end

function W.NoteText(rule, ctx)
  local out = {}
  for _, l in ipairs(W.NoteLines(rule, ctx)) do out[#out + 1] = l[2] .. l[1] .. "|r" end
  return table.concat(out, "\n")
end

-- Copyable text: title, body, status; no colours, pipes doubled.
function W.CopyText(rule, ctx)
  local out = { "Forever: " .. rule.title }
  for _, l in ipairs(W.NoteLines(rule, ctx)) do
    if not l[1]:find("^More help:") then out[#out + 1] = l[1] end
  end
  return W.Plain(table.concat(out, "\n"))
end

-- Which notes are seen, new or coming ---------------------------------------------------------------------------------------
function W.Seen(rule) return db ~= nil and db.seen[rule.id] == rule.rev end
function W.MarkSeen(id)
  local r = W.BY_ID[id]
  if r and db then db.seen[id] = r.rev end
end

-- "new": not seen and your level has reached it; "later": your level has not; "seen". nil level: unknown.
function W.State(rule, level)
  if W.Seen(rule) then return "seen" end
  if level == nil then return "new" end
  if level < rule.min then return "later" end
  return "new"
end

function W.NewFor(level)
  local out = {}
  for _, r in ipairs(W.RULES) do if W.State(r, level) == "new" then out[#out + 1] = r end end
  return out
end

function W.Soon(level, span)
  local out = {}
  if not level then return out end
  span = span or 10
  for _, r in ipairs(W.RULES) do
    if r.min > level and r.min <= level + span then out[#out + 1] = r end
  end
  table.sort(out, function(a, b) if a.min ~= b.min then return a.min < b.min end return a.order < b.order end)
  return out
end

-- Finds notes by id, title or text. An exact id or title wins over partial matches.
function W.Find(query)
  query = trim(str(query) or ""):lower()
  if query == "" then return {} end
  local r = W.BY_ID[query]
  if r then return { r } end
  for _, x in ipairs(W.RULES) do if x.title:lower() == query then return { x } end end
  local hits, words = {}, {}
  for w in query:gmatch("%S+") do words[#words + 1] = w end
  for _, x in ipairs(W.RULES) do
    local hay = (x.id .. " " .. x.title .. " " .. x.text .. " " .. x.cat .. " " .. (x.classic or "")):lower()
    local all = true
    for _, w in ipairs(words) do if not hay:find(w, 1, true) then all = false; break end end
    if all then hits[#hits + 1] = x end
  end
  return hits
end

-- The queue of notes waiting to show ----------------------------------------------------------------------------------------
-- Does a situation still call for this note? Level-gated notes stay quiet when the level is unknown.
function W.Fits(rule, trigger, level)
  if not rule.on or not rule.on[trigger] then return false end
  if rule.onMin then
    if not level or level < rule.onMin then return false end
  end
  if trigger == "raidgroup" and (not level or level < 58) then return false end
  if trigger == "bags" and (not level or level < rule.min) then return false end
  return true
end

function W.Enqueue(rule, ctx, manual)
  local q = session.queue
  for _, e in ipairs(q) do
    if e.id == rule.id then e.ctx = ctx; return false end
  end
  if session.current and session.current.id == rule.id then
    session.current.ctx = ctx
    if W.Refresh then W.Refresh() end
    return false
  end
  if #q >= W.MAX_QUEUE then return false end
  local e = { id = rule.id, ctx = ctx or {}, at = clockNow(), manual = manual == true }
  if ctx and ctx.trigger == "roll" then e.expires = clockNow() + W.ROLL_LIFE end
  q[#q + 1] = e
  return true
end

-- A situation happened: queue every unseen note it calls for. Returns how many were queued.
function W.Trigger(trigger, ctx)
  if not db or not me or W.Paused() or not db.opts.auto then return 0 end
  ctx = ctx or {}
  ctx.trigger = trigger
  local level = W.Level()
  local n = 0
  for _, r in ipairs(W.RULES) do
    if not W.Seen(r) and W.Fits(r, trigger, level) then
      if W.Enqueue(r, ctx) then n = n + 1 end
    end
  end
  if n > 0 then W.Pump() end
  return n
end

-- Notes whose level you just reached.
function W.OnLevel(level)
  level = num(level)
  if not level or not db or not me or W.Paused() or not db.opts.auto then return 0 end
  level = math.min(math.floor(level), W.CAP)
  local n = 0
  for _, r in ipairs(W.RULES) do
    if r.at == level and not W.Seen(r) then
      if W.Enqueue(r, { trigger = "level", level = level }) then n = n + 1 end
    end
  end
  if n > 0 then W.Pump() end
  return n
end

function W.Waiting() return #session.queue end

local function expired(e) return e.expires ~= nil and clockNow() > e.expires end

-- Shows the next waiting note if nothing is shown and you are out of combat.
function W.Pump()
  if session.current or inCombat() then return false end
  while #session.queue > 0 do
    local e = table.remove(session.queue, 1)
    local r = W.BY_ID[e.id]
    if r and not expired(e) and (e.manual or (not W.Paused() and db.opts.auto and not W.Seen(r))) then
      session.current = e
      if W.ShowNote then W.ShowNote(r, e.ctx, e.manual) end
      if not e.manual and db.opts.sound then
        local snd = SOUNDKIT and (SOUNDKIT.IG_QUEST_LOG_OPEN or SOUNDKIT.RAID_WARNING)
        if snd and PlaySound then pcall(PlaySound, snd) end
      end
      return true
    end
  end
  return false
end

-- The shown note was answered: "seen" marks it, "later" leaves it for next time.
function W.Answer(how)
  local e = session.current
  session.current = nil
  -- the sample note (/rules test) never counts as seen
  if e and how == "seen" and not (e.ctx and e.ctx.trigger == "test") then W.MarkSeen(e.id) end
  if W.Changed then W.Changed() end
  W.Pump()
end

-- Drops a waiting or shown roll note when the roll is over.
function W.DropRoll(rollID)
  rollID = num(rollID)
  if not rollID then return end
  for i = #session.queue, 1, -1 do
    local c = session.queue[i].ctx
    if c and c.rollID == rollID then table.remove(session.queue, i) end
  end
  local cur = session.current
  if cur and cur.ctx and cur.ctx.rollID == rollID then
    session.current = nil
    if W.HideNote then W.HideNote() end
    W.Pump()
  end
end

-- Combat: the shown note goes back to the front of the queue and returns after the fight.
function W.OnCombat(on)
  session.combat = on
  if on then
    if session.current then
      table.insert(session.queue, 1, session.current)
      session.current = nil
    end
    if W.HideForCombat then W.HideForCombat() end
  else
    session.pumpToken = session.pumpToken + 1
    local tok = session.pumpToken
    after(W.AFTER_COMBAT, function() if tok == session.pumpToken and not inCombat() then W.Pump() end end)
  end
end

-- Situations ----------------------------------------------------------------------------------------------------------------
-- After a loading screen: which instance are we in? One entry triggers once.
-- quiet: only remember where we are (login and /reload stay quiet, and do not count as a new entry).
function W.CheckInstance(quiet)
  if not me then return end
  local kind = W.InstanceKind()
  if kind == nil then return end   -- unreadable: try again on the next zone event
  if kind == "none" then session.lastInstance = nil; return end
  local key = W.InstanceKey(kind) or (kind .. ":?")
  if key == session.lastInstance then return end
  session.lastInstance = key
  if quiet then return end
  if kind == "party" then W.Trigger("dungeon")
  elseif kind == "raid" then W.Trigger("raid")
  elseif kind == "pvp" then W.Trigger("bg") end
end

-- A zone event right after a quiet one (login fires both) stays quiet.
function W.OnZone(quiet)
  session.token = session.token + 1
  local tok = session.token
  if quiet then session.quiet = true end
  after(W.SETTLE, function()
    if tok ~= session.token then return end
    local q = session.quiet == true
    session.quiet = nil
    W.CheckInstance(q)
  end)
end

-- Login and /reload fire GROUP_ROSTER_UPDATE and BAG_UPDATE_DELAYED too: those are not new situations.
function W.LoginQuiet() return session.quietUntil ~= nil and clockNow() < session.quietUntil end
function W.StartLoginQuiet()
  local t = clockNow()
  session.quietUntil = t > 0 and (t + W.LOGIN_QUIET) or nil   -- no clock: no window rather than a window for ever
end

-- Forming a raid group at 58+, outside an instance: the raid notes before the door, once per session.
function W.CheckRaidGroup()
  if session.raidGroupDone or not me then return end
  if ask(rawget(_G, "IsInRaid")) ~= true then return end
  -- already in the raid group at login or /reload: that is not forming one
  if W.LoginQuiet() then session.raidGroupDone = true; return end
  local kind = W.InstanceKind()
  if kind ~= "none" then return end
  local level = W.Level()
  if not level or level < 58 then return end
  session.raidGroupDone = true
  W.Trigger("raidgroup")
end

function W.OnRoll(rollID)
  if not me or W.Paused() or not db.opts.auto then return end
  local r = W.ReadRoll(rollID)
  if not r or r.boe ~= true then return end   -- not Bind on Equip, or not known yet
  W.Trigger("roll", { rollID = r.rollID, item = r.name or "an item" })
end

function W.OnRespec(cost)
  if not me then return end
  local c = num(cost)
  local prev = me.respec
  local ctx = { cost = c, prev = prev and { cost = prev.cost, at = prev.at } or nil }
  -- only a readable price with a readable clock is kept (a 0 time would read as "years ago" next time)
  local t = now()
  if c and c >= 0 and c <= 1e9 and t > 0 then me.respec = { cost = math.floor(c), at = t } end
  if W.Paused() then return end
  if W.Seen(W.BY_ID.respec) then return end
  W.Trigger("respec", ctx)
end

function W.CheckBags()
  if not me or W.Paused() or not db.opts.auto or inCombat() or W.LoginQuiet() then return end
  local r = W.BY_ID.reagentbag
  if W.Seen(r) then return end
  local t = clockNow()
  if t - session.lastBagCheck < W.BAG_GAP then return end
  session.lastBagCheck = t
  local level = W.Level()
  if not level or level < r.min then return end
  if W.ReagentSlots() ~= 0 then return end
  local free = W.GeneralFree()
  if not free or free > 2 then return end
  W.Trigger("bags")
end

-- Saved variables ------------------------------------------------------------------------------------------------------------
W.DEFAULTS = { auto = true, sound = false }

function W.Sanitize(raw)
  local d = type(raw) == "table" and raw or {}
  local out = { v = 1, opts = {}, seen = {} }
  local o = type(d.opts) == "table" and d.opts or {}
  for k, v in pairs(W.DEFAULTS) do
    if type(o[k]) == "boolean" then out.opts[k] = o[k] else out.opts[k] = v end
  end
  if type(d.seen) == "table" then
    for id, rev in pairs(d.seen) do
      local r = type(id) == "string" and W.BY_ID[id]
      rev = num(rev)
      if r and rev and rev >= 1 and rev <= 1000 then out.seen[id] = math.floor(rev) end
    end
  end
  return out
end

function W.SanitizeChar(raw)
  local d = type(raw) == "table" and raw or {}
  local out = {}
  if d.paused == true then out.paused = true end
  if type(d.respec) == "table" then
    local c, at = num(d.respec.cost), num(d.respec.at)
    if c and at and c >= 0 and c <= 1e9 and at > 0 then out.respec = { cost = math.floor(c), at = math.floor(at) } end
  end
  return out
end

function W.Init()
  RulewiseDB = W.Sanitize(RulewiseDB)
  RulewiseCharDB = W.SanitizeChar(RulewiseCharDB)
  db, me = RulewiseDB, RulewiseCharDB
  W.db, W.me = db, me
end

-- State changes ----------------------------------------------------------------------------------------------------------------
function W.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.queue = {}
    session.current = nil
    if W.HideAll then W.HideAll() end
    say("paused on this character: no notes show by themselves. /rules on to resume.")
  else
    say("on: notes show once, out of combat, when they matter.")
  end
end

function W.StatusLine()
  local parts = {}
  parts[#parts + 1] = W.Paused() and "paused on this character" or "on"
  parts[#parts + 1] = db.opts.auto and "notes show by themselves" or "notes show only when you ask (/rules auto on)"
  local seen = 0
  for _, r in ipairs(W.RULES) do if W.Seen(r) then seen = seen + 1 end end
  parts[#parts + 1] = seen .. " of " .. plural(#W.RULES, "note") .. " seen"
  local level = W.Level()
  local new = #W.NewFor(level)
  parts[#parts + 1] = plural(new, "new note") .. (level and (" for level " .. level) or "")
  if #session.queue > 0 then parts[#parts + 1] = plural(#session.queue, "note") .. " waiting" end
  parts[#parts + 1] = "notes as of " .. W.DATA_DATE .. (W.Stale() and " (may be outdated)" or "")
  return table.concat(parts, "; ")
end

-- One line per note for chat lists.
function W.ListLine(r, level)
  local st = W.State(r, level)
  local tag = st == "new" and (W.GREEN .. "new|r ") or (st == "later" and (W.GREY .. "from " .. r.min .. "|r ") or "")
  return tag .. r.title .. W.GREY .. " (/rules show " .. r.id .. ")|r"
end

-- The rulebook as text, by category; new notes for your level first in each.
function W.BookText()
  local level = W.Level()
  local out = { W.YELLOW .. W.StatusLine() .. ".|r", "" }
  for _, cat in ipairs(W.CATS) do
    local list = {}
    for _, r in ipairs(W.RULES) do if r.cat == cat then list[#list + 1] = r end end
    local rank = { new = 1, seen = 2, later = 3 }
    table.sort(list, function(a, b)
      local sa, sb = rank[W.State(a, level)], rank[W.State(b, level)]
      if sa ~= sb then return sa < sb end
      if a.min ~= b.min then return a.min < b.min end
      return a.order < b.order
    end)
    if #list > 0 then
      out[#out + 1] = W.BLUE .. cat .. "|r"
      for _, r in ipairs(list) do
        local st = W.State(r, level)
        local tag = st == "new" and (W.GREEN .. "[new] |r") or (st == "later" and (W.GREY .. "[from level " .. r.min .. "] |r") or "")
        out[#out + 1] = tag .. W.WHITE .. r.title .. "|r"
        out[#out + 1] = W.GREY .. "   " .. r.text .. "|r"
        if r.classic then out[#out + 1] = W.GREY .. "   " .. r.classic .. "|r" end
        out[#out + 1] = W.GREY .. "   " .. (W.STATUS[r.status] or "") .. ". /rules show " .. r.id .. "|r"
      end
      out[#out + 1] = ""
    end
  end
  out[#out + 1] = W.GREY .. "Notes as of " .. W.DATA_DATE .. ". Forever changes often: a note can be out of date after a hotfix.|r"
  return table.concat(out, "\n")
end

-- Opens a note on request (also seen ones). Not in combat.
function W.Open(rule, ctx)
  if inCombat() then say("after combat."); return false end
  ctx = ctx or { trigger = "manual" }
  if session.current and session.current.id == rule.id then
    session.current.ctx = ctx
    if W.Refresh then W.Refresh() end
    return true
  end
  if session.current then
    table.insert(session.queue, 1, session.current)
    session.current = nil
    if W.HideNote then W.HideNote() end
  end
  table.insert(session.queue, 1, { id = rule.id, ctx = ctx, at = clockNow(), manual = true })
  return W.Pump()
end

-- The tour: every new note for your level, one after another.
function W.Tour()
  if inCombat() then say("after combat."); return 0 end
  local list = W.NewFor(W.Level())
  if #list == 0 then say("no new notes for your level. /rules shows them all."); return 0 end
  local n = 0
  for _, r in ipairs(list) do
    local dup = false
    for _, e in ipairs(session.queue) do if e.id == r.id then e.manual = true; dup = true end end
    if session.current and session.current.id == r.id then dup = true end
    if not dup and #session.queue < #W.RULES then
      session.queue[#session.queue + 1] = { id = r.id, ctx = { trigger = "tour" }, at = clockNow(), manual = true }
      n = n + 1
    end
  end
  W.Pump()
  return n
end

-- Slash ----------------------------------------------------------------------------------------------------------------------
W.HELP = {
  "/rules - the rulebook: every note, new ones for your level first   /rules status",
  "/rules tour - walk through the new notes for your level   /rules new - list them   /rules soon - the next 10 levels",
  "/rules show <id> - one note   /rules find <words> - search   /rules copy <id> - copyable text",
  "/rules auto on|off - notes show by themselves when they matter   /rules sound on|off",
  "/rules reset - show every note again   /rules test - a sample note   /rules off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

local function pickRule(arg)
  local hits = W.Find(arg)
  if #hits == 1 then return hits[1] end
  if #hits == 0 then say("no note matches \"" .. W.Cut(arg, 40) .. "\". /rules find <words>"); return nil end
  say(plural(#hits, "note") .. " match:")
  local level = W.Level()
  for i, r in ipairs(hits) do if i > 8 then break end say(W.ListLine(r, level)) end
  return nil
end

function W.Slash(input)
  if not me then return end
  local raw = trim(str(input) or "")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then W.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then W.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(W.HELP) do say(l) end
  elseif cmd == "status" then say(W.StatusLine() .. ".")
  elseif cmd == "" or cmd == "book" or cmd == "list" then
    if inCombat() then say("after combat."); return end
    if W.ToggleBook then W.ToggleBook() else say(W.StatusLine() .. ".") end
  elseif cmd == "tour" then W.Tour()
  elseif cmd == "new" then
    local level = W.Level()
    local list = W.NewFor(level)
    if #list == 0 then say("no new notes for your level."); return end
    for _, r in ipairs(list) do say(W.ListLine(r, level)) end
  elseif cmd == "soon" then
    local level = W.Level()
    if not level then say("your level is unknown right now."); return end
    if level >= W.CAP then say("you are at the level cap: every note already applies to you."); return end
    local list = W.Soon(level, 10)
    if #list == 0 then say("nothing new between level " .. (level + 1) .. " and " .. math.min(W.CAP, level + 10) .. "."); return end
    for _, r in ipairs(list) do say("level " .. r.min .. ": " .. r.title .. W.GREY .. " (/rules show " .. r.id .. ")|r") end
  elseif cmd == "show" or cmd == "copy" then
    if arg == "" then say("usage: /rules " .. cmd .. " <id or words>"); return end
    local r = pickRule(larg)
    if not r then return end
    if cmd == "copy" then
      if inCombat() then say("after combat."); return end
      if W.ShowCopy then W.ShowCopy(W.CopyText(r)) else say(W.CopyText(r)) end
    else
      if W.ShowNote then W.Open(r) else say(r.title .. ": " .. W.NoteText(r)) end
    end
  elseif cmd == "find" then
    if arg == "" then say("usage: /rules find <words>"); return end
    local hits = W.Find(larg)
    if #hits == 0 then say("no note matches \"" .. W.Cut(arg, 40) .. "\"."); return end
    local level = W.Level()
    for i, r in ipairs(hits) do if i > 8 then say("...and " .. plural(#hits - 8, "more note")); break end say(W.ListLine(r, level)) end
  elseif cmd == "auto" or cmd == "sound" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "auto" and not db.opts.auto then
      session.queue = {}
      if session.current and not session.current.manual then
        session.current = nil
        if W.HideNote then W.HideNote() end
      end
    end
  elseif cmd == "reset" then
    if larg == "confirm" or (session.clearAsk and clockNow() - session.clearAsk <= 10) then
      session.clearAsk = nil
      db.seen = {}
      say("every note will show again when it matters.")
      if W.Changed then W.Changed() end
    else
      session.clearAsk = clockNow()
      say("this marks every note as unseen. Type /rules reset again within 10 s to confirm.")
    end
  elseif cmd == "test" then
    if inCombat() then say("after combat."); return end
    if W.ShowNote then W.Open(W.BY_ID.dungeonxp, { trigger = "test" }) else say(W.NoteText(W.BY_ID.dungeonxp)) end
  else
    local r = W.BY_ID[raw:lower()]
    if r then
      if W.ShowNote then W.Open(r) else say(r.title .. ": " .. W.NoteText(r)) end
      return
    end
    for _, l in ipairs(W.HELP) do say(l) end
  end
end

-- /rules is claimed only at login and only if no other addon uses it; /rulewise always.
function W.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= W.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "RULEWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function W.RegisterSlash(claim)
  SLASH_RULEWISE1 = "/rulewise"
  if claim and SLASH_RULEWISE2 == nil and not W.SlashTaken("/rules") then SLASH_RULEWISE2 = "/rules" end
  SlashCmdList.RULEWISE = W.Slash
end

-- Event frame -------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
W.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP", "GROUP_ROSTER_UPDATE", "START_LOOT_ROLL",
  "CANCEL_LOOT_ROLL", "CONFIRM_TALENT_WIPE", "BAG_UPDATE_DELAYED", "UPDATE_INSTANCE_INFO" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function W.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Rulewise" then return end
    W.Init()
    W.StartLoginQuiet()
    W.RegisterSlash(false)
    if W.InitUI then W.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and call(InCombatLockdown) == true or false
    W.StartLoginQuiet()
    W.RegisterSlash(true)
  elseif event == "PLAYER_ENTERING_WORLD" then
    local login, reload = ...
    local quiet = bool(login) == true or bool(reload) == true
    if quiet then W.StartLoginQuiet() end
    W.OnZone(quiet)
  elseif event == "ZONE_CHANGED_NEW_AREA" then W.OnZone()
  elseif event == "PLAYER_REGEN_DISABLED" then W.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then W.OnCombat(false)
  elseif event == "PLAYER_LEVEL_UP" then W.OnLevel((...))
  elseif event == "GROUP_ROSTER_UPDATE" then W.CheckRaidGroup()
  elseif event == "START_LOOT_ROLL" then W.OnRoll((...))
  elseif event == "CANCEL_LOOT_ROLL" then W.DropRoll((...))
  elseif event == "CONFIRM_TALENT_WIPE" then W.OnRespec((...))
  elseif event == "BAG_UPDATE_DELAYED" then W.CheckBags()
  elseif event == "UPDATE_INSTANCE_INFO" then if W.Refresh then W.Refresh() end end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(W.OnEvent, ...)
  if not ok and W.debug then say("error: " .. tostring(err)) end
end)
