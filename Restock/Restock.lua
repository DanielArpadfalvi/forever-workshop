-- Restock: a shopping list for vendors.
-- Set how many of an item you want to carry (/restock add Rough Arrow 400). When you open a vendor that sells something
-- you are short of, one line says what is missing and what it costs. /restock buy buys exactly that, only when you type
-- it. Per character.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetMerchantItemInfo = GetMerchantItemInfo or function(i)
  local m = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(i)
  if not m then return nil end
  return m.name, m.texture, m.price, m.stackCount, m.numAvailable, m.isPurchasable, m.isUsable, m.hasExtendedCost
end
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Restock = {}
local R = Restock
R.VERSION = "0.1.5"
R.MAX_CALLS = 60       -- purchases per /restock buy
R.MAX_COUNT = 10000    -- the largest target count

local defaults = { chars = {} }
local merchantOpen = false
-- Bought but not in the bags yet: id -> { n, t }. A second /restock buy right away does not buy the same things again.
local pending = {}
R.pending = pending
R.PENDING_FOR = 5

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff80e0c0Restock|r " .. msg) end
R.print = print_

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots(bag)
end
local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then return info.itemID, info.stackCount end
    return nil
  end
  local _, count, _, _, _, _, _, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count
end

-- Your bags, the reagent bag included (12.x layout from Enum.BagIndex; 0-4 on older clients).
function R.Bags()
  local B = Enum and Enum.BagIndex
  if B and B.Backpack then
    local out = { B.Backpack }
    for i = 1, 4 do if B["Bag_" .. i] then out[#out + 1] = B["Bag_" .. i] end end
    if B.ReagentBag then out[#out + 1] = B.ReagentBag end
    return out
  end
  return { 0, 1, 2, 3, 4 }
end

function R.Have(id)
  local n = 0
  local p = pending[id]
  if p then
    if GetTime() - p.t <= R.PENDING_FOR then n = n + p.n else pending[id] = nil end
  end
  for _, bag in ipairs(R.Bags()) do
    for slot = 1, numSlots(bag) or 0 do
      local iid, count = slotItem(bag, slot)
      if iid == id then n = n + (count or 1) end
    end
  end
  return n
end

local function itemId(link) return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil end

function R.Money(c)
  c = math.floor(c)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %02ds", g, s) elseif s > 0 then return string.format("%ds %02dc", s, cp) end
  return cp .. "c"
end

-- What this vendor sells that you are short of: { index, id, name, need, cost, batch }. Items that cost tokens, honor or
-- other items (extended cost) are not bought for you: they come back in the second list.
function R.Shopping()
  local out, tokens = {}, {}
  for i = 1, (GetMerchantNumItems and GetMerchantNumItems() or 0) do
    local id = itemId(GetMerchantItemLink(i))
    local want = id and R.char.list[id]
    if want then
      local need = want.count - R.Have(id)
      if need > 0 then
        local name, _, price, batch, available, _, _, extended = GetMerchantItemInfo(i)
        batch = (batch and batch > 0) and batch or 1
        local buys = math.ceil(need / batch)
        if type(available) == "number" and available >= 0 then buys = math.min(buys, available) end
        if extended then tokens[#tokens + 1] = name or want.name
        elseif buys > 0 then
          out[#out + 1] = { index = i, id = id, name = name or want.name, need = need, buys = buys, batch = batch, cost = buys * (price or 0) }
        end
      end
    end
  end
  return out, tokens
end

function R.OnMerchant()
  if R.char and R.char.paused then return 0 end   -- /restock off: no vendor note on this character
  local list, tokens = R.Shopping()
  if #tokens > 0 then print_("Short of " .. table.concat(tokens, ", ") .. ": sold for tokens or items here, buy by hand.") end
  if #list == 0 then return 0 end
  local parts, total = {}, 0
  for _, e in ipairs(list) do parts[#parts + 1] = string.format("%s x%d", e.name, e.need); total = total + e.cost end
  print_(string.format("Short of: |cffffffff%s|r (%s). Type /restock buy to buy.", table.concat(parts, ", "), R.Money(total)))
  return #list
end

function R.Buy()
  if not merchantOpen then print_("Open a vendor first."); return 0 end
  if InCombatLockdown and InCombatLockdown() then print_("Not in combat."); return 0 end
  local money, bought, spent, calls, capped = GetMoney(), 0, 0, 0, false
  for _, e in ipairs(R.Shopping()) do
    local each = e.cost / e.buys
    local can = each > 0 and math.min(e.buys, math.floor((money - spent) / each)) or e.buys
    local maxStack = e.batch > 1 and 1 or math.max(1, (GetMerchantItemMaxStack and GetMerchantItemMaxStack(e.index)) or 1)
    -- at most MAX_CALLS purchases per /restock buy, so a typo in a count can never empty the purse in one go
    local room = (R.MAX_CALLS - calls) * maxStack
    if can > room then can = math.max(0, room); capped = true end
    calls = calls + math.ceil(can / maxStack)
    if e.batch > 1 then
      for _ = 1, can do BuyMerchantItem(e.index) end          -- one sold batch per call
    else
      local left = can
      while left > 0 do
        local n = math.min(left, math.max(1, maxStack))
        BuyMerchantItem(e.index, n)
        left = left - n
      end
    end
    if can > 0 then
      bought = bought + 1; spent = spent + can * each
      local p = pending[e.id]
      local n = (p and GetTime() - p.t <= R.PENDING_FOR) and p.n or 0
      pending[e.id] = { n = n + can * e.batch, t = GetTime() }
    end
    if can < e.buys and not capped then print_("Not enough money for all of " .. e.name .. ".") end
  end
  if capped then print_(string.format("Stopped after %d purchases. Type /restock buy again for the rest.", calls)) end
  print_(bought > 0 and string.format("Bought %d item%s for %s.", bought, bought == 1 and "" or "s", R.Money(spent)) or "Nothing to buy here.")
  return bought
end

-- An item on the list: by link, exact name, then part of a name; several partial matches are returned as a list.
local function findName(text)
  local linked = itemId(text)
  if linked then return R.char.list[linked] and linked, R.char.list[linked] and R.char.list[linked].name end
  text = text:lower()
  for id, w in pairs(R.char.list) do if w.name and w.name:lower() == text then return id, w.name end end
  local found = {}
  for id, w in pairs(R.char.list) do if w.name and w.name:lower():find(text, 1, true) then found[#found + 1] = { id, w.name } end end
  if #found == 1 then return found[1][1], found[1][2] end
  if #found > 1 then
    local names = {}
    for _, f in ipairs(found) do names[#names + 1] = f[2] end
    table.sort(names)
    return nil, nil, names
  end
end

local function lookup(text)
  local id = itemId(text)
  if id then return id, text:match("%[(.-)%]") or ("Item " .. id) end
  local name, link = GetItemInfo(text)
  if link then return itemId(link), name end
  if merchantOpen then
    for i = 1, GetMerchantNumItems() do
      local n = GetMerchantItemInfo(i)
      if n and n:lower() == text:lower() then return itemId(GetMerchantItemLink(i)), n end
    end
  end
end

local function help()
  print_("/restock add <item> <count>  ·  /restock remove <item>  ·  /restock list  ·  /restock buy  (at a vendor)")
  print_("/restock off  no vendor note on this character (/restock buy still works)  ·  /restock on  note again")
end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "off" or cmd == "pause" or cmd == "quiet" then R.char.paused = true; print_("paused on this character: no vendor note. /restock on to resume.")
  elseif cmd == "on" or cmd == "resume" then R.char.paused = nil; print_("on again for this character.")
  elseif cmd == "" and R.char.paused then print_("paused – /restock on to resume")
  elseif cmd == "add" then
    local item, count = rest:match("^(.-)%s+(%d+)$")
    if not item then print_("Usage: /restock add <item> <count>"); return end
    local id, name = lookup(item)
    if not id then print_("Unknown item \"" .. item .. "\". Shift-click it, or open a vendor that sells it."); return end
    count = tonumber(count)
    if count > R.MAX_COUNT then print_(string.format("At most %d of one item.", R.MAX_COUNT)); return end
    R.char.list[id] = { name = name, count = count }
    print_(string.format("Keep %d %s.", count, name))
  elseif cmd == "remove" then
    if rest == "" then print_("Usage: /restock remove <item>"); return end
    local id, name, several = findName(rest)
    if several then print_("Which one? " .. table.concat(several, ", ")); return end
    if not id then print_("Not on your list: " .. rest); return end
    R.char.list[id] = nil; print_("Removed " .. name .. ".")
  elseif cmd == "buy" then R.Buy()
  elseif cmd == "list" or cmd == "" then
    local any = false
    for id, w in pairs(R.char.list) do any = true; print_(string.format("   %s: %d of %d", w.name, R.Have(id), w.count)) end
    if not any then help() end
  else help() end
end

function R.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then R.Init()
  elseif e == "MERCHANT_SHOW" then merchantOpen = true; R.OnMerchant()
  elseif e == "MERCHANT_CLOSED" then merchantOpen = false
  elseif e == "BAG_UPDATE_DELAYED" then for k in pairs(pending) do pending[k] = nil end   -- the bought items arrived
  end
end

-- A saved list entry, checked: a broken one would break every vendor visit. Returns the clean entry or nil.
local function cleanEntry(id, w)
  if type(id) ~= "number" or id <= 0 or id ~= math.floor(id) or type(w) ~= "table" then return nil end
  local count = tonumber(w.count)
  if not count or count ~= count then return nil end
  count = math.min(R.MAX_COUNT, math.max(0, math.floor(count)))
  return { name = type(w.name) == "string" and w.name ~= "" and w.name or ("Item " .. id), count = count }
end

function R.Init()
  if type(RestockDB) ~= "table" then RestockDB = {} end
  for k, v in pairs(defaults) do if type(RestockDB[k]) ~= type(v) then RestockDB[k] = (type(v) == "table") and {} or v end end
  R.db = RestockDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  if type(R.db.chars[key]) ~= "table" then R.db.chars[key] = {} end
  local list = {}
  if type(R.db.chars[key].list) == "table" then
    for id, w in pairs(R.db.chars[key].list) do list[id] = cleanEntry(id, w) end
  end
  R.db.chars[key].list = list
  R.char = R.db.chars[key]
  SLASH_RESTOCK1 = "/restock"
  SlashCmdList.RESTOCK = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "MERCHANT_SHOW", "MERCHANT_CLOSED", "BAG_UPDATE_DELAYED" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
