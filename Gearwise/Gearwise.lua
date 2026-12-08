-- Gearwise: gear sets for the classic client.
-- "/gear save tank" remembers what you wear; "/gear tank" puts it back on from your bags, slot by slot, out of combat.
-- Useful for tank and damage gear, fishing or riding gear, fire resistance for a raid. Sets are kept per character.
-- Only items you named are moved; empty slots in a set are left as they are. Nothing happens in combat.
Gearwise = {}
local G = Gearwise
G.VERSION = "0.1.2"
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
    if want then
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
    if want and idOf(GetInventoryItemLink("player", s)) ~= want.id then n = n + 1 end
  end
  return n
end

local function count(set) local n = 0; for _, v in pairs(set) do if v then n = n + 1 end end; return n end

local function help() print_("/gear <name>  put a set on  ·  /gear save <name>  ·  /gear delete <name>  ·  /gear list") end

function G.Slash(msg)
  if not G.db then return end
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  local lc, name = cmd:lower(), arg:lower()
  if lc == "help" then help()
  elseif lc == "" or lc == "list" then
    local names = {}
    for k, set in pairs(G.db.sets) do names[#names + 1] = string.format("%s (%d items, %d to change)", k, count(set), G.Diff(set)) end
    table.sort(names)
    print_(#names == 0 and "No sets yet. Put your gear on and type /gear save <name>." or ("Sets: " .. table.concat(names, ", ")))
  elseif lc == "save" then
    if name == "" then print_("Name the set: /gear save tank"); return end
    if name == "list" or name == "help" or name == "save" or name == "delete" then print_("\"" .. name .. "\" is a command; pick another name."); return end
    if not G.db.sets[name] and #(function() local t = {}; for k in pairs(G.db.sets) do t[#t + 1] = k end; return t end)() >= G.MAX then print_("Twenty sets already; delete one first."); return end
    G.db.sets[name] = G.Capture()
    print_(string.format("Saved \"%s\" (%d items).", name, count(G.db.sets[name])))
  elseif lc == "delete" then
    if G.db.sets[name] then G.db.sets[name] = nil; print_("Deleted \"" .. name .. "\".") else print_("No set \"" .. name .. "\".") end
  else
    local set = G.db.sets[raw:lower()]
    if not set then print_("No set \"" .. raw .. "\". /gear list shows your sets."); return end
    if InCombatLockdown and InCombatLockdown() then print_("Not in combat."); return end
    if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then print_("Not while dead."); return end
    if cursorFull() then print_("Put down the item on your cursor first."); return end
    local moved, missing, failed, later = G.Equip(set)
    if #later > 0 then
      -- a worn item has to move to another slot once the first swap is done: try again in a moment
      local m2
      if C_Timer and C_Timer.After then
        C_Timer.After(0.6, function()
          if (InCombatLockdown and InCombatLockdown()) or cursorFull() then return end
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
    local out = moved == 0 and #missing == 0 and #failed == 0 and #later == 0 and ("Already wearing \"" .. raw:lower() .. "\".") or string.format("\"%s\": %d item%s put on.", raw:lower(), moved, moved == 1 and "" or "s")
    if #missing > 0 then out = out .. " Not in your bags: " .. table.concat(missing, ", ") end
    if #failed > 0 then out = out .. " Could not put on: " .. table.concat(failed, ", ") end
    print_(out)
  end
end

function G.Init()
  GearwiseDB = GearwiseDB or {}
  GearwiseDB.sets = GearwiseDB.sets or {}
  G.db = GearwiseDB
  SLASH_GEARWISE1 = "/gear"; SLASH_GEARWISE2 = "/gearwise"
  SlashCmdList.GEARWISE = G.Slash
end

G.frame = CreateFrame("Frame")
G.frame:RegisterEvent("PLAYER_LOGIN")
G.frame:SetScript("OnEvent", function(_, e) if e == "PLAYER_LOGIN" then G.Init() end end)
