-- Vendorwise: where can I buy this?
-- Every time you open a merchant, Vendorwise remembers what it sells, the price, limited stock and where the
-- merchant stands. Item tooltips then show who sells the item, cheapest first, and /vw finds items by name.
-- No shipped vendor list: it is learned from Forever as it is, on all your characters.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetMerchantItemInfo = GetMerchantItemInfo or function(i)
  local m = C_MerchantFrame and C_MerchantFrame.GetItemInfo and C_MerchantFrame.GetItemInfo(i)
  if not m then return nil end
  return m.name, m.texture, m.price, m.stackCount, m.numAvailable, m.isPurchasable, m.isUsable, m.hasExtendedCost
end
Vendorwise = {}
local V = Vendorwise
V.VERSION = "0.1.1"
V.TOOLTIP_MAX = 3

local defaults = { tooltip = true, vendors = {}, items = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff9be37aVendorwise|r " .. msg) end
V.print = print_

function V.Money(c)
  c = math.floor(c or 0)
  local g, s, k = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "c" end
  return table.concat(out, " ")
end

local function itemIdFromLink(link)
  if not link then return nil end
  return tonumber(link:match("item:(%d+)"))
end
V.ItemId = itemIdFromLink

local function where()
  local zone = GetZoneText and GetZoneText() or "?"
  local sub = GetSubZoneText and GetSubZoneText() or ""
  local x, y
  if C_Map and C_Map.GetBestMapForUnit then
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if pos then
      if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
    end
  end
  return zone, (sub ~= "" and sub ~= zone) and sub or nil, x and math.floor(x * 1000 + 0.5) / 10, y and math.floor(y * 1000 + 0.5) / 10
end

-- Read the open merchant window.
function V.Scan()
  local npc = UnitName("npc")
  if not npc or not GetMerchantNumItems then return false end
  local zone, sub, x, y = where()
  local key = npc .. "|" .. (zone or "?")
  local old = V.db.vendors[key]
  -- forget this vendor's old items before reading the current list
  if old then
    for id in pairs(old.items) do
      local set = V.db.items[id]
      if set then set[key] = nil; if next(set) == nil then V.db.items[id] = nil end end
    end
  end
  local v = { name = npc, zone = zone, sub = sub, x = x, y = y, seen = time(), items = {} }
  local n = 0
  for i = 1, GetMerchantNumItems() do
    local name, _, price, qty, numAvailable, _, _, extended = GetMerchantItemInfo(i)
    local id = itemIdFromLink(GetMerchantItemLink and GetMerchantItemLink(i))
    if id and name then
      v.items[id] = { name = name, price = price or 0, qty = qty or 1, limited = (numAvailable or -1) >= 0, token = extended and true or nil }
      V.db.items[id] = V.db.items[id] or {}
      V.db.items[id][key] = true
      n = n + 1
    end
  end
  V.db.vendors[key] = v
  V.lastScan = { key = key, count = n }
  if V.Refresh then V.Refresh() end
  return n
end

-- Vendors selling an item, cheapest first (price per single item).
function V.Sellers(id)
  local set = V.db.items[id]
  local out = {}
  if not set then return out end
  for key in pairs(set) do
    local v = V.db.vendors[key]
    local it = v and v.items[id]
    if it then out[#out + 1] = { vendor = v, item = it, each = (it.price or 0) / math.max(1, it.qty or 1) } end
  end
  table.sort(out, function(a, b)
    if a.each ~= b.each then return a.each < b.each end
    return a.vendor.name < b.vendor.name
  end)
  return out
end

local function placeOf(v)
  local p = v.sub and (v.sub .. ", " .. v.zone) or v.zone or "?"
  if v.x and v.y then p = p .. string.format(" (%.0f, %.0f)", v.x, v.y) end
  return p
end
V.Place = placeOf

function V.SellerLine(s)
  local it = s.item
  local price = it.token and "special currency" or V.Money(it.price)
  if (it.qty or 1) > 1 then price = price .. " for " .. it.qty end
  return string.format("%s, %s: %s%s", s.vendor.name, placeOf(s.vendor), price, it.limited and " (limited)" or "")
end

-- Tooltip lines for an item ID.
function V.TooltipLines(id)
  if not V.db.tooltip or not id then return {} end
  local list = V.Sellers(id)
  local out = {}
  for i, s in ipairs(list) do
    if i > V.TOOLTIP_MAX then out[#out + 1] = string.format("+%d more (/vw %d)", #list - V.TOOLTIP_MAX, id); break end
    out[#out + 1] = V.SellerLine(s)
  end
  return out
end

function V.AddToTooltip(tt, id)
  local lines = V.TooltipLines(id)
  if #lines == 0 then return end
  tt:AddLine("Sold by:", 0.6, 0.89, 0.48)
  for _, l in ipairs(lines) do tt:AddLine("  " .. l, 0.85, 0.85, 0.85) end
  if tt.Show then tt:Show() end
end

-- Search known items by name (or an item ID).
function V.Search(text)
  text = (text or ""):lower()
  local found = {}
  local wantId = tonumber(text)
  for id in pairs(V.db.items) do
    local any
    for key in pairs(V.db.items[id]) do
      local v = V.db.vendors[key]
      if v and v.items[id] then any = v.items[id]; break end
    end
    if any and ((wantId and id == wantId) or (not wantId and text ~= "" and any.name:lower():find(text, 1, true))) then
      found[#found + 1] = { id = id, name = any.name }
    end
  end
  table.sort(found, function(a, b) return a.name < b.name end)
  return found
end

function V.Stats()
  local nv, ni = 0, 0
  for _ in pairs(V.db.vendors) do nv = nv + 1 end
  for _ in pairs(V.db.items) do ni = ni + 1 end
  return nv, ni
end

local function help()
  print_("/vw <item name>  find who sells it  ·  /vw stats  ·  /vw tooltip on|off  ·  /vw forget (clear everything)")
end

function V.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  if text == "" or cmd == "help" then help()
  elseif cmd == "stats" then
    local nv, ni = V.Stats()
    print_(string.format("%d merchants and %d items remembered.", nv, ni))
  elseif cmd == "tooltip" then
    V.db.tooltip = arg ~= "off"; print_("Tooltip lines " .. (V.db.tooltip and "on" or "off"))
  elseif cmd == "forget" then
    V.db.vendors, V.db.items = {}, {}; print_("Forgot all merchants.")
  else
    local found = V.Search(text)
    if #found == 0 then print_("No merchant you visited sells \"" .. text .. "\".") return end
    for i, f in ipairs(found) do
      if i > 5 then print_(string.format("... and %d more. Try a longer name.", #found - 5)); break end
      local sellers = V.Sellers(f.id)
      print_(string.format("|cffffffff%s|r: %s", f.name, V.SellerLine(sellers[1])))
      for j = 2, math.min(3, #sellers) do print_("   also " .. V.SellerLine(sellers[j])) end
    end
  end
end

local function hookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      if tt == GameTooltip or tt == ItemRefTooltip then V.AddToTooltip(tt, data and data.id) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
      local _, link = tt:GetItem()
      V.AddToTooltip(tt, itemIdFromLink(link))
    end)
  end
end

function V.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then V.Init()
  elseif e == "MERCHANT_SHOW" or e == "MERCHANT_UPDATE" then V.Scan()
  end
end

function V.Init()
  VendorwiseDB = VendorwiseDB or {}
  for k, v in pairs(defaults) do if VendorwiseDB[k] == nil then VendorwiseDB[k] = (type(v) == "table") and {} or v end end
  V.db = VendorwiseDB
  hookTooltips()
  SLASH_VENDORWISE1 = "/vw"; SLASH_VENDORWISE2 = "/vendorwise"
  SlashCmdList.VENDORWISE = V.Slash
end

V.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "MERCHANT_SHOW", "MERCHANT_UPDATE" }) do V.frame:RegisterEvent(e) end
V.frame:SetScript("OnEvent", V.OnEvent)
