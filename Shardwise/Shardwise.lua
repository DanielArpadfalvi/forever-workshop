-- Shardwise: how many soul shards do I have, and is there room for more?
-- For warlocks. Out of combat, one line when your soul shards drop below your minimum (3 by default), and one when there
-- is no room left for new shards (your soul bag and your other bags are full). /shards shows the count and the room.
-- Optional: a maximum, to remind you to drop shards that only take space.
Shardwise = {}
local S = Shardwise
S.VERSION = "0.1.4"
S.SHARD = 6265
S.SOUL_BAG = 4       -- bag family bit for soul shard bags
S.AGAIN = 2 * 3600   -- a warning that still holds is repeated after this long, not at every /reload
S.QUIET = 10         -- seconds after login or /reload with no notes: the bags may still be loading
S.CMD = "/shardwise"

local defaults = { min = 3, max = 0, warn = true }
local state = {}     -- low, full, over: time told (saved per character)
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffb070ffShardwise|r " .. msg) end
S.print = print_

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end
local function freeSlots(bag)
  if C_Container and C_Container.GetContainerNumFreeSlots then return C_Container.GetContainerNumFreeSlots(bag) end
  if GetContainerNumFreeSlots then return GetContainerNumFreeSlots(bag) end
  return 0, 0
end
local function itemAt(bag, slot)
  if C_Container and C_Container.GetContainerItemID then return C_Container.GetContainerItemID(bag, slot) end
  return GetContainerItemID and GetContainerItemID(bag, slot)
end
local function num(v) if type(v) == "number" and not (issecretvalue and issecretvalue(v)) then return v end end

-- count, room in soul bags, room in other bags, slots seen (0 = the bags are not loaded yet)
function S.Count()
  local n, soulRoom, room, slots = 0, 0, 0, 0
  for bag = 0, 4 do
    local ns = num(numSlots(bag)) or 0
    slots = slots + ns
    for slot = 1, ns do
      if itemAt(bag, slot) == S.SHARD then n = n + 1 end
    end
    local free, family = freeSlots(bag)
    free, family = num(free) or 0, num(family) or 0
    if family == 0 then room = room + free
    elseif bit and bit.band and bit.band(family, S.SOUL_BAG) ~= 0 or family == S.SOUL_BAG then soulRoom = soulRoom + free end
  end
  return n, soulRoom, room, slots
end

local function told(k) return state[k] and time() - state[k] < S.AGAIN end

-- Paused on this character (/shards off): no notes at all.
function S.Paused() return S.char ~= nil and S.char.paused == true end

function S.Check()
  if not S.db then return 0 end
  if S.Paused() then queue = {}; return 0 end
  if GetTime and GetTime() < (S.quietUntil or 0) then return 0 end   -- quiet login; a timer checks after it
  local n, soulRoom, room, slots = S.Count()
  if slots == 0 then return 0 end   -- right after login the bags can read empty
  if n >= S.db.min then state.low = nil end
  if soulRoom + room > 0 then state.full = nil end
  if S.db.max == 0 or n <= S.db.max then state.over = nil end
  if n < S.db.min and not told("low") and (UnitLevel("player") or 0) >= 10 then   -- Drain Soul comes at 10
    state.low = time()
    queue.low = true
  end
  if soulRoom + room == 0 and not told("full") then
    state.full = time()
    queue.full = true
  end
  if S.db.max > 0 and n > S.db.max and not told("over") then
    state.over = time()
    queue.over = true
  end
  return S.Flush()
end

-- Warnings wait for the end of combat; the lines are made then from the bags as they are, and a warning
-- that no longer holds (a shard came back during the fight) is dropped.
function S.Flush()
  if not next(queue) or (InCombatLockdown and InCombatLockdown()) then return 0 end
  if S.Paused() then queue = {}; return 0 end
  local n, soulRoom, room, slots = S.Count()
  local lines = {}
  if slots > 0 then
    if queue.low and n < S.db.min then
      lines[#lines + 1] = string.format("|cffffd060Only %d soul shard%s|r (you want %d).", n, n == 1 and "" or "s", S.db.min)
    end
    if queue.full and soulRoom + room == 0 then lines[#lines + 1] = "|cffff6040No room for new soul shards|r: your bags are full." end
    if queue.over and S.db.max > 0 and n > S.db.max then
      lines[#lines + 1] = string.format("%d soul shards, more than your %d; some could go.", n, S.db.max)
    end
  end
  queue = {}
  if S.db.warn then for _, m in ipairs(lines) do print_(m) end end
  return #lines
end

local function help()
  local c = S.CMD
  print_(c .. "  count and room  ·  " .. c .. " min <n>  ·  " .. c .. " max <n> (0 = off)  ·  " .. c .. " warn on|off")
  print_(c .. " off  pause on this character  ·  " .. c .. " on  resume")
end

local function shards(n) return n .. " shard" .. (n == 1 and "" or "s") end
-- A whole number of shards from 0 to 100, or nil.
local function count(v)
  v = tonumber(v)
  if not v or v ~= v or v < 0 or v > 100 then return nil end
  return math.floor(v)
end
S.Clamp = count

-- Is a slash command free (not used by the game or another addon)?
function S.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= S.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "SHARDWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function S.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then S.char.paused = true; queue = {}; print_("Paused on this character. " .. S.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then S.char.paused = nil; print_("On again: a note when your shards run low.")
  elseif cmd == "" and S.Paused() then print_("Paused – " .. S.CMD .. " on to resume.")
  elseif cmd == "min" and count(arg) then S.db.min = count(arg); state.low = nil; print_("Minimum " .. shards(S.db.min) .. "."); S.Check()
  elseif cmd == "max" and count(arg) then S.db.max = count(arg); state.over = nil; print_(S.db.max > 0 and ("Maximum " .. shards(S.db.max) .. ".") or "No maximum."); S.Check()
  elseif cmd == "min" or cmd == "max" then print_("Give a whole number from 0 to 100, e.g. " .. S.CMD .. " " .. cmd .. " 5")
  elseif cmd == "warn" then S.db.warn = arg ~= "off"; print_("Warnings " .. (S.db.warn and "on" or "off"))
  elseif cmd == "" then
    local n, soulRoom, room, slots = S.Count()
    if slots == 0 then print_("Your bags are not readable yet; try again in a moment."); return end
    print_(string.format("%d soul shard%s. Room: %d in soul bags, %d in other bags.", n, n == 1 and "" or "s", soulRoom, room))
  else help() end
end

function S.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "BAG_UPDATE_DELAYED" then S.Check()
  elseif e == "PLAYER_REGEN_ENABLED" then S.Flush()
  end
end

function S.Init()
  local _, class = UnitClass("player")
  if class ~= "WARLOCK" then S.frame:UnregisterAllEvents(); return end
  if type(ShardwiseDB) ~= "table" then ShardwiseDB = {} end
  for k, v in pairs(defaults) do if ShardwiseDB[k] == nil then ShardwiseDB[k] = v end end
  ShardwiseDB.min = count(ShardwiseDB.min) or defaults.min
  ShardwiseDB.max = count(ShardwiseDB.max) or defaults.max
  ShardwiseDB.warn = ShardwiseDB.warn ~= false
  S.db = ShardwiseDB
  if type(ShardwiseCharDB) ~= "table" then ShardwiseCharDB = {} end
  S.char = ShardwiseCharDB
  -- per-character warning times: a fresh table, only known keys holding plain timestamps
  local clean = {}
  if type(S.db.state) == "table" then
    for k, v in pairs(S.db.state) do
      if type(k) == "string" and type(v) == "table" then
        local t = {}
        for _, w in ipairs({ "low", "full", "over" }) do
          if type(v[w]) == "number" and v[w] == v[w] and v[w] > 0 and v[w] <= time() then t[w] = v[w] end
        end
        if next(t) then clean[k] = t end
      end
    end
  end
  S.db.state = clean
  local key = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  S.db.state[key] = S.db.state[key] or {}
  state = S.db.state[key]
  S.frame:RegisterEvent("BAG_UPDATE_DELAYED"); S.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  -- /shardwise always; the short /shards only when nothing else uses it
  SLASH_SHARDWISE1 = "/shardwise"
  if S.SlashFree("/shards") then SLASH_SHARDWISE2 = "/shards"; S.CMD = "/shards" else SLASH_SHARDWISE2 = nil; S.CMD = "/shardwise" end
  SlashCmdList.SHARDWISE = S.Slash
  -- nothing in chat at login or /reload: the first check comes after a short quiet window
  S.quietUntil = (GetTime and GetTime() or 0) + S.QUIET
  if C_Timer and C_Timer.After then C_Timer.After(S.QUIET + 1, function() S.Check() end) end
end

S.frame = CreateFrame("Frame")
S.frame:RegisterEvent("PLAYER_LOGIN")
S.frame:SetScript("OnEvent", S.OnEvent)
