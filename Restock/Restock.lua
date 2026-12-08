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
R.VERSION = "0.1.2"

local defaults = { chars = {} }
local merchantOpen = false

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

function R.Have(id)
  local n = 0
  for bag = 0, 4 do
    for slot = 1, numSlots(bag) or 0 do
      local iid, count = slotItem(bag, slot)
      if iid == id then n = n + (count or 1) end
    end
  end
  return n
end

local function itemId(link) return link and tonumber(link:match("item:(%d+)")) end

function R.Money(c)
  c = math.floor(c)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %02ds", g, s) elseif s > 0 then return string.format("%ds %02dc", s, cp) end
  return cp .. "c"
end

-- What this vendor sells that you are short of: { index, id, name, need, cost, batch }.
function R.Shopping()
  local out = {}
  for i = 1, (GetMerchantNumItems and GetMerchantNumItems() or 0) do
    local id = itemId(GetMerchantItemLink(i))
    local want = id and R.char.list[id]
    if want then
      local need = want.count - R.Have(id)
      if need > 0 then
        local name, _, price, batch = GetMerchantItemInfo(i)
        batch = (batch and batch > 0) and batch or 1
        local buys = math.ceil(need / batch)
        out[#out + 1] = { index = i, id = id, name = name or want.name, need = need, buys = buys, batch = batch, cost = buys * (price or 0) }
      end
    end
  end
  return out
end

function R.OnMerchant()
  local list = R.Shopping()
  if #list == 0 then return 0 end
  local parts, total = {}, 0
  for _, e in ipairs(list) do parts[#parts + 1] = string.format("%s x%d", e.name, e.need); total = total + e.cost end
  print_(string.format("Short of: |cffffffff%s|r (%s). Type /restock buy to buy.", table.concat(parts, ", "), R.Money(total)))
  return #list
end

function R.Buy()
  if not merchantOpen then print_("Open a vendor first."); return 0 end
  if InCombatLockdown and InCombatLockdown() then print_("Not in combat."); return 0 end
  local money, bought, spent = GetMoney(), 0, 0
  for _, e in ipairs(R.Shopping()) do
    local each = e.cost / e.buys
    local can = each > 0 and math.min(e.buys, math.floor((money - spent) / each)) or e.buys
    if e.batch > 1 then
      for _ = 1, can do BuyMerchantItem(e.index) end          -- one sold batch per call
    else
      local maxStack = (GetMerchantItemMaxStack and GetMerchantItemMaxStack(e.index)) or 1
      local left = can
      while left > 0 do
        local n = math.min(left, math.max(1, maxStack))
        BuyMerchantItem(e.index, n)
        left = left - n
      end
    end
    if can > 0 then bought = bought + 1; spent = spent + can * each end
    if can < e.buys then print_("Not enough money for all of " .. e.name .. ".") end
  end
  print_(bought > 0 and string.format("Bought %d item%s for %s.", bought, bought == 1 and "" or "s", R.Money(spent)) or "Nothing to buy here.")
  return bought
end

local function findName(text)
  text = text:lower()
  for id, w in pairs(R.char.list) do if w.name and w.name:lower():find(text, 1, true) then return id, w.name end end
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

local function help() print_("/restock add <item> <count>  ·  /restock remove <item>  ·  /restock list  ·  /restock buy  (at a vendor)") end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "add" then
    local item, count = rest:match("^(.-)%s+(%d+)$")
    if not item then print_("Usage: /restock add <item> <count>"); return end
    local id, name = lookup(item)
    if not id then print_("Unknown item \"" .. item .. "\". Shift-click it, or open a vendor that sells it."); return end
    R.char.list[id] = { name = name, count = tonumber(count) }
    print_(string.format("Keep %d %s.", tonumber(count), name))
  elseif cmd == "remove" then
    local id, name = findName(rest)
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
  end
end

function R.Init()
  RestockDB = RestockDB or {}
  for k, v in pairs(defaults) do if RestockDB[k] == nil then RestockDB[k] = (type(v) == "table") and {} or v end end
  R.db = RestockDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  R.db.chars[key] = R.db.chars[key] or { list = {} }
  R.char = R.db.chars[key]
  SLASH_RESTOCK1 = "/restock"
  SlashCmdList.RESTOCK = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
