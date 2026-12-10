-- Gearwise: gear sets for the classic client.
-- "/gear save tank" remembers what you wear; "/gear tank" puts it back on from your bags, slot by slot, out of combat.
-- Useful for tank and damage gear, fishing or riding gear, fire resistance for a raid. Sets are kept per character.
-- Only items you named are moved; empty slots in a set are left as they are. Nothing happens in combat.
Gearwise = {}
local G = Gearwise
G.VERSION = "0.1.3"
G.SLOTS = { 1, 2, 3, 15, 5, 4, 19, 9, 10, 6, 7, 8, 11, 12, 13, 14, 16, 17, 18 }
G.MAX = 20

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffa0d0ffGearwise|r " .. msg) end
G.print = print_

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end
local function bagItem(bag, slot)
  if C_Container and C_Container.GetContainerItemID then return C_Container.GetContainerItemID(bag, slot) end
  return GetContainerItemID and GetContainerItemID(bag, slot)
end
local function cursorFull() return CursorHasItem and CursorHasItem() end
local function pickup(bag, slot)
  if C_Container and C_Container.PickupContainerItem then return C_Container.PickupContainerItem(bag, slot) end
  return PickupContainerItem(bag, slot)
end

local function idOf(link)
  if type(link) ~= "string" or (issecretvalue and issecretvalue(link)) then return nil end
  return tonumber(link:match("item:(%d+)"))
end

function G.Capture()
  local set = {}
  for _, s in ipairs(G.SLOTS) do
    local link = GetInventoryItemLink("player", s)
    set[s] = link and { id = idOf(link), link = link } or false
  end
  return set
end

-- bag, slot holding item id (skipping the ones already taken this pass). A slot we took from now holds the item
-- that was swapped out; that item may be wanted elsewhere (main hand to off hand), so only the taken id is skipped.
local function find(id, used)
  if type(id) ~= "number" then return nil end -- an empty bag slot has no id either: never match it
  for bag = 0, 4 do
    for slot = 1, numSlots(bag) or 0 do
      if bagItem(bag, slot) == id and used[bag * 100 + slot] ~= id then return bag, slot end
    end
  end
end

-- Puts a set on; returns moved count, the list of missing links and the list of links that could not be put on
-- (level too low, wrong class...: the game refuses and leaves the item on the cursor, which goes back to the bag).
function G.Equip(set)
  local moved, missing, used, failed, later = 0, {}, {}, {}, {}
  -- items worn when we start: if one is not found, it is in flight (swapped out, the server has not answered yet)
  local worn = {}
  for _, s in ipairs(G.SLOTS) do local id = idOf(GetInventoryItemLink("player", s)); if id then worn[id] = true end end
  for _, s in ipairs(G.SLOTS) do
    local want = set[s]
    if type(want) == "table" and type(want.id) == "number" then
      local cur = idOf(GetInventoryItemLink("player", s))
      if cur ~= want.id then
        local bag, slot = find(want.id, used)
        if bag then
          used[bag * 100 + slot] = want.id
          pickup(bag, slot)
          PickupInventoryItem(s)
          if cursorFull() then ClearCursor(); failed[#failed + 1] = want.link else moved = moved + 1 end
        else
          -- a ring or trinket may sit in the twin slot: swap the two
          local twin = ({ [11] = 12, [12] = 11, [13] = 14, [14] = 13, [16] = 17, [17] = 16 })[s]
          if twin and idOf(GetInventoryItemLink("player", twin)) == want.id then
            -- picking up the twin and dropping it here leaves this slot's item on the cursor: it goes into the twin slot
            PickupInventoryItem(twin); PickupInventoryItem(s)
            if cursorFull() then PickupInventoryItem(twin) end
            if cursorFull() then ClearCursor(); failed[#failed + 1] = want.link else moved = moved + 1 end
          elseif worn[want.id] then later[#later + 1] = want.link
          else missing[#missing + 1] = want.link end
        end
      end
    end
  end
  return moved, missing, failed, later
end

function G.Diff(set)
  local n = 0
  for _, s in ipairs(G.SLOTS) do
    local want = set[s]
    if type(want) == "table" and type(want.id) == "number" and idOf(GetInventoryItemLink("player", s)) ~= want.id then n = n + 1 end
  end
  return n
end

local function count(set) local n = 0; for _, v in pairs(set) do if v then n = n + 1 end end; return n end
local function items(n) return n .. (n == 1 and " item" or " items") end

G.CMD = "/gearwise"
local function help() local c = G.CMD; print_(c .. " <name>  put a set on  ·  " .. c .. " save <name>  ·  " .. c .. " delete <name>  ·  " .. c .. " list") end

-- Saved sets from an older or damaged file: only string names, slot entries false or { id = number, link = string }, at most MAX.
function G.Sanitize(sets)
  local out, names = {}, {}
  if type(sets) ~= "table" then return out end
  for k, v in pairs(sets) do if type(k) == "string" and k ~= "" and type(v) == "table" then names[#names + 1] = k end end
  table.sort(names)
  for i = 1, math.min(#names, G.MAX) do
    local clean = {}
    for _, s in ipairs(G.SLOTS) do
      local e = names[i] and sets[names[i]][s]
      if type(e) == "table" and type(e.id) == "number" then
        clean[s] = { id = e.id, link = type(e.link) == "string" and e.link or ("item:" .. e.id) }
      else clean[s] = false end
    end
    out[names[i]:lower()] = clean
  end
  return out
end

-- A short slash command is claimed only when nothing else uses it.
function G.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= G.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "GEARWISE" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Bumped by every put-on command: a delayed retry from an older command does nothing.
G.token = 0

function G.Slash(msg)
  if not G.db then return end
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  local lc, name = cmd:lower(), arg:lower()
  if lc == "help" then help()
  elseif lc == "" or lc == "list" then
    local names = {}
    for k, set in pairs(G.db.sets) do names[#names + 1] = string.format("%s (%s, %d to change)", k, items(count(set)), G.Diff(set)) end
    table.sort(names)
    print_(#names == 0 and ("No sets yet. Put your gear on and type " .. G.CMD .. " save <name>.") or ("Sets: " .. table.concat(names, ", ")))
  elseif lc == "save" then
    if name == "" then print_("Name the set: " .. G.CMD .. " save tank"); return end
    if name == "list" or name == "help" or name == "save" or name == "delete" then print_("\"" .. name .. "\" is a command; pick another name."); return end
    if not G.db.sets[name] and #(function() local t = {}; for k in pairs(G.db.sets) do t[#t + 1] = k end; return t end)() >= G.MAX then print_("Twenty sets already; delete one first."); return end
    G.db.sets[name] = G.Capture()
    print_(string.format("Saved \"%s\" (%s).", name, items(count(G.db.sets[name]))))
  elseif lc == "delete" then
    if G.db.sets[name] then G.db.sets[name] = nil; print_("Deleted \"" .. name .. "\".") else print_("No set \"" .. name .. "\".") end
  else
    local set = G.db.sets[raw:lower()]
    if not set then print_("No set \"" .. raw .. "\". " .. G.CMD .. " list shows your sets."); return end
    if InCombatLockdown and InCombatLockdown() then print_("Not in combat."); return end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then print_("Not while dead."); return end
    if cursorFull() then print_("Put down the item on your cursor first."); return end
    G.token = G.token + 1
    local token = G.token
    local moved, missing, failed, later = G.Equip(set)
    if #later > 0 then
      -- a worn item has to move to another slot once the first swap is done: try again in a moment
      local m2
      if C_Timer and C_Timer.After then
        C_Timer.After(0.6, function()
          -- a newer /gear command, combat, death or an item on the cursor: leave everything alone
          if token ~= G.token or (InCombatLockdown and InCombatLockdown()) or cursorFull() then return end
          if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
          local mv, miss, fl = G.Equip(set)
          if mv > 0 or #miss > 0 or #fl > 0 then
            local o = string.format("\"%s\": %d more put on.", raw:lower(), mv)
            if #miss > 0 then o = o .. " Not found: " .. table.concat(miss, ", ") end
            if #fl > 0 then o = o .. " Could not put on: " .. table.concat(fl, ", ") end
            print_(o)
          end
        end)
      else m2 = later end
      if m2 then for _, l in ipairs(m2) do missing[#missing + 1] = l end end
    end
    local out = moved == 0 and #missing == 0 and #failed == 0 and #later == 0 and ("Already wearing \"" .. raw:lower() .. "\".") or string.format("\"%s\": %s put on.", raw:lower(), items(moved))
    if #missing > 0 then out = out .. " Not in your bags: " .. table.concat(missing, ", ") end
    if #failed > 0 then out = out .. " Could not put on: " .. table.concat(failed, ", ") end
    print_(out)
  end
end

function G.Init()
  if type(GearwiseDB) ~= "table" then GearwiseDB = {} end
  GearwiseDB.sets = G.Sanitize(GearwiseDB.sets)
  G.db = GearwiseDB
  -- /gearwise always; the short /gear only when no other addon or the game uses it
  SLASH_GEARWISE1 = "/gearwise"; G.CMD = "/gearwise"
  SlashCmdList.GEARWISE = G.Slash
  if SLASH_GEARWISE2 == "/gear" or G.SlashFree("/gear") then SLASH_GEARWISE2 = "/gear"; G.CMD = "/gear" end
end

G.frame = CreateFrame("Frame")
G.frame:RegisterEvent("PLAYER_LOGIN")
G.frame:SetScript("OnEvent", function(_, e) if e == "PLAYER_LOGIN" then G.Init() end end)
