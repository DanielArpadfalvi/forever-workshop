-- Gear (from Wearwise): durability of every equipped item, one notice out of combat when the most worn item drops
-- below 30% and again below 10%, the repair cost when the game lets it be read, and from how fast your gear wears
-- roughly how much play is left before something breaks. A cost that cannot be read is unknown, never free.
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, call, api = EW.str, EW.num, EW.call, EW.api

local M = EW:RegisterModule({ id = "gear", name = "Durability", tab = "gear", order = 30, standalone = { "Wearwise" } })
if not M then return end
M.LEVELS = { 30, 10 }
M.MIN_TRACK = 1800      -- seconds of play before a time estimate is shown
M.SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }
M.SLOT_NAMES = { [1] = "Head", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist",
  [10] = "Hands", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }

local S = EW.S
local session = {}
M.session = session

-- Durability of each equipped item: slot -> { id, pct }, the lowest percentage (nil when nothing is readable).
function M.Slots()
  local out, lowest = {}, nil
  local f = api(nil, "GetInventoryItemDurability")
  for _, slot in ipairs(M.SLOTS) do
    local cur, max = call(f, slot)
    cur, max = num(cur), num(max)
    if cur and max and max > 0 then
      local pct = math.max(0, math.min(100, cur * 100 / max))
      lowest = lowest and math.min(lowest, pct) or pct
      out[slot] = { id = num(call(api(nil, "GetInventoryItemID"), "player", slot)), pct = pct }
    end
  end
  return out, lowest
end

-- Repair cost of one slot: a number, or nil when the game does not say (unknown, not free).
local scanTip
function M.SlotCost(slot)
  local f = api("C_TooltipInfo", "GetInventoryItem")
  if f then
    local data = call(f, "player", slot)
    if type(data) == "table" and not EW.isSecret(data) then return num(data.repairCost) end
    return nil
  end
  if not scanTip then
    scanTip = CreateFrame("GameTooltip", "EverwiseScanTooltip", nil, "GameTooltipTemplate")
    if scanTip.SetOwner then scanTip:SetOwner(UIParent, "ANCHOR_NONE") end
  end
  if not scanTip.SetInventoryItem then return nil end
  local _, _, cost = call(scanTip.SetInventoryItem, scanTip, "player", slot)
  return num(cost)
end

-- Worn items { slot, link, pct, cost }, most worn first, and the lowest percentage.
function M.Items()
  local slots, lowest = M.Slots()
  local out = {}
  for slot, e in pairs(slots) do
    if e.pct < 100 then
      out[#out + 1] = { slot = slot, link = str(call(api(nil, "GetInventoryItemLink"), "player", slot)), pct = e.pct, cost = M.SlotCost(slot) }
    end
  end
  table.sort(out, function(a, b) if a.pct ~= b.pct then return a.pct < b.pct end return a.slot < b.slot end)
  return out, lowest
end

-- Repair cost: exact at a repair vendor, else the sum of the slots; partial when some slot was unreadable.
-- Returns cost (nil = unknown), exact, partial.
function M.Cost(items)
  if session.exact and EW:ServiceOpen("merchant") then return session.exact, true, false end
  local total, known, unknown = 0, 0, 0
  for _, e in ipairs(items) do
    if e.cost then total = total + e.cost; known = known + 1 else unknown = unknown + 1 end
  end
  if #items == 0 then return 0, true, false end
  if known == 0 then return nil, false, true end
  return total, false, unknown > 0
end

function M.CostText(items)
  local cost, exact, partial = M.Cost(items)
  if not cost then return "repair cost not readable" end
  if exact then return "repair " .. EW.Money(cost) end
  return "repair " .. (partial and "at least " or "about ") .. EW.Money(cost)
end

-- Wear per play time. Only the same item losing durability counts: repairs and swaps do not.
function M.Track()
  local p = M.p
  local slots, lowest = M.Slots()
  local active = EW:ActiveTime()
  if session.lastSlots and session.lastActive then
    local dt = active - session.lastActive
    if dt > 0 then
      p.played = p.played + dt
      local loss = 0
      for slot, e in pairs(slots) do
        local b = session.lastSlots[slot]
        if b and b.id == e.id and e.pct < b.pct then loss = math.max(loss, b.pct - e.pct) end
      end
      p.worn = p.worn + loss
    end
  end
  session.lastSlots, session.lastActive = slots, active
  if M.c then M.c.lowest, M.c.at = lowest and math.floor(lowest) or nil, EW.Wall() end
  return lowest
end

function M.HoursLeft(lowest)
  local p = M.p
  if not lowest or p.played < M.MIN_TRACK or p.worn <= 0 then return nil end
  return lowest / (p.worn / (p.played / 3600))
end

-- One notice per threshold, out of combat; warnings come back only after a repair at a vendor.
function M.Check()
  if EW:InCombat() then session.pending = true; return 0 end
  session.pending = nil
  local _, lowest = M.Slots()
  if not lowest then return 0 end
  local warned = M.p.warned
  if session.atVendor then
    for _, lvl in ipairs(M.LEVELS) do if lowest >= lvl then warned[lvl] = nil end end
  end
  for i = #M.LEVELS, 1, -1 do
    local lvl = M.LEVELS[i]
    if lowest < lvl and not warned[lvl] then
      for _, l in ipairs(M.LEVELS) do if l >= lvl then warned[l] = true end end
      local first = M.Items()[1]
      local what = first and (first.link or M.SLOT_NAMES[first.slot]) or "Your gear"
      EW:Notify("gear", "low" .. lvl, string.format("%s is at %d%%. Time to visit a repair vendor.", what, math.floor(lowest)))
      return lvl
    end
  end
  return 0
end

function M.OnMerchant(open)
  session.exact = nil
  if not open then
    -- checked while still "at the vendor", so a repair made there re-arms the warnings
    M.Track(); M.Check()
    session.atVendor = false
    EW:Changed("gear")
    return
  end
  session.atVendor = true
  M.ReadExact()
  EW:Changed("gear")
end

-- The exact total from a repair vendor; read again after each durability change there (a single-item repair).
function M.ReadExact()
  session.exact = nil
  if call(api(nil, "CanMerchantRepair")) == true then
    local cost, can = call(api(nil, "GetRepairAllCost"))
    cost = num(cost)
    if cost and (can ~= false) then session.exact = cost end
  end
end

-- Saved data --------------------------------------------------------------------------------------------------------------
function M:Sanitize(kind, old)
  old = old or {}
  if kind == "private" then
    local w = {}
    for _, l in ipairs(M.LEVELS) do if type(old.warned) == "table" and old.warned[l] == true then w[l] = true end end
    return { played = S.num(old.played, 0, 1e9) or 0, worn = S.num(old.worn, 0, 1e7) or 0, warned = w }
  elseif kind == "char" then
    return { lowest = S.int(old.lowest, 0, 100), at = S.time(old.at) }
  end
  return {}
end

function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  EW:On("UPDATE_INVENTORY_DURABILITY", M, function()
    if session.atVendor and EW:ServiceOpen("merchant") then M.ReadExact() end
    M.Track(); M.Check(); EW:Changed("gear")
  end)
  EW:On("PLAYER_EQUIPMENT_CHANGED", M, function() EW:Changed("gear") end)
  EW:On("PLAYER_REGEN_ENABLED", M, function() if session.pending then M.Check() end end)
  EW:On("MERCHANT_SHOW", M, function() M.OnMerchant(true) end)
  EW:On("MERCHANT_CLOSED", M, function() M.OnMerchant(false) end)
  EW:On("UPDATE_INVENTORY_ALERTS", M, function() EW:Changed("gear") end)
end

function M:OnEnable() M.Track() end

-- Summary, window, slash ---------------------------------------------------------------------------------------------
function M:Summary()
  local items, lowest = M.Items()
  if not lowest then return nil end
  if #items == 0 then return "Durability: all gear at 100%." end
  return string.format("Durability: lowest %d%%, %s.", math.floor(lowest), M.CostText(items))
end

function M:Render(v)
  local items, lowest = M.Items()
  if not lowest then v:Muted("No durability to read (nothing equipped, or not readable right now).") return end
  if #items == 0 then v:Line("All your gear is at full durability.") return end
  local hours = M.HoursLeft(lowest)
  v:Line(string.format("Lowest %d%%, %s.", math.floor(lowest), M.CostText(items)))
  v:Line(hours and string.format("At your pace, about %s of play until something breaks.", EW.Span(hours * 3600))
    or "Play-time estimate: not enough data yet.")
  for i, e in ipairs(items) do
    if i > 11 then break end
    v:Line(string.format("%d%%  %s%s", math.floor(e.pct), e.link or M.SLOT_NAMES[e.slot] or ("slot " .. e.slot),
      e.cost and e.cost > 0 and ("  " .. EW.Money(e.cost)) or (e.cost == nil and "  cost ?" or "")))
  end
end

function M:Slash()
  local items, lowest = M.Items()
  if not lowest then EW:Say("no durability to read.") return end
  if #items == 0 then EW:Say("all your gear is at full durability.") return end
  EW:Say(string.format("lowest %d%%, %s.", math.floor(lowest), M.CostText(items)))
  for i, e in ipairs(items) do
    if i > 6 then break end
    EW:Say(string.format("   %d%%  %s", math.floor(e.pct), e.link or M.SLOT_NAMES[e.slot] or ("slot " .. e.slot)))
  end
end
