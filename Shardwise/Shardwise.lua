-- Shardwise: how many soul shards do I have, and is there room for more?
-- For warlocks. Out of combat, one line when your soul shards drop below your minimum (3 by default), and one when there
-- is no room left for new shards (your soul bag and your other bags are full). /shards shows the count and the room.
-- Optional: a maximum, to remind you to drop shards that only take space.
Shardwise = {}
local S = Shardwise
S.VERSION = "0.1.3"
S.SHARD = 6265
S.SOUL_BAG = 4       -- bag family bit for soul shard bags
S.AGAIN = 2 * 3600   -- a warning that still holds is repeated after this long, not at every /reload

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
  print_("/shards  count and room  ·  /shards min <n>  ·  /shards max <n> (0 = off)  ·  /shards warn on|off")
  print_("/shards off  pause on this character  ·  /shards on  resume")
end

function S.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then S.char.paused = true; queue = {}; print_("Paused on this character. /shards on to resume.")
  elseif cmd == "on" or cmd == "resume" then S.char.paused = nil; print_("On again: a note when your shards run low.")
  elseif cmd == "" and S.Paused() then print_("Paused – /shards on to resume.")
  elseif cmd == "min" and tonumber(arg) then S.db.min = tonumber(arg); state.low = nil; print_("Minimum " .. S.db.min .. " shards."); S.Check()
  elseif cmd == "max" and tonumber(arg) then S.db.max = tonumber(arg); state.over = nil; print_(S.db.max > 0 and ("Maximum " .. S.db.max .. " shards.") or "No maximum."); S.Check()
  elseif cmd == "warn" then S.db.warn = arg ~= "off"; print_("Warnings " .. (S.db.warn and "on" or "off"))
  elseif cmd == "" then
    local n, soulRoom, room = S.Count()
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
  ShardwiseDB = ShardwiseDB or {}
  for k, v in pairs(defaults) do if ShardwiseDB[k] == nil then ShardwiseDB[k] = v end end
  S.db = ShardwiseDB
  ShardwiseCharDB = ShardwiseCharDB or {}
  S.char = ShardwiseCharDB
  if type(S.db.state) ~= "table" then S.db.state = {} end
  local key = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  S.db.state[key] = S.db.state[key] or {}
  state = S.db.state[key]
  for k, v in pairs(state) do if type(v) ~= "number" then state[k] = nil end end
  S.frame:RegisterEvent("BAG_UPDATE_DELAYED"); S.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  SLASH_SHARDWISE1 = "/shards"; SLASH_SHARDWISE2 = "/shardwise"
  SlashCmdList.SHARDWISE = S.Slash
  S.Check()
end

S.frame = CreateFrame("Frame")
S.frame:RegisterEvent("PLAYER_LOGIN")
S.frame:SetScript("OnEvent", S.OnEvent)
