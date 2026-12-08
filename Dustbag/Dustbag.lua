-- Dustbag: what has been sitting in your bags, untouched, for days?
-- Every bag change is compared with the last one: an item whose count changes is "touched". /dusty lists items untouched
-- for a number of days with their vendor value. At a merchant, /dusty sell sells only the dusty poor (gray) items,
-- and only when you type it. Per character.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Dustbag = {}
local D = Dustbag
D.VERSION = "0.1.1"
D.DAYS = 7

local defaults = { days = 7, chars = {}, keep = {} }
local merchantOpen = false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc8b48aDustbag|r " .. msg) end
D.print = print_

function D.CharKey() return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") end

local function slotInfo(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then return info.itemID, info.stackCount, info.hyperlink, info.quality end
    return nil
  end
  local _, count, _, quality, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count, link, quality
end

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots(bag)
end

-- Current bag contents: id -> { count, link, quality, slots = { {bag, slot}, ... } }
function D.Contents()
  local out = {}
  for bag = 0, 4 do
    for slot = 1, numSlots(bag) or 0 do
      local id, count, link, quality = slotInfo(bag, slot)
      if id then
        local e = out[id] or { count = 0, link = link, quality = quality, slots = {} }
        out[id] = e
        e.count = e.count + (count or 1)
        e.slots[#e.slots + 1] = { bag, slot }
      end
    end
  end
  return out
end

function D.Scan()
  local now = time()
  local items = D.char.items
  local seen = D.Contents()
  for id, e in pairs(seen) do
    local rec = items[id]
    if not rec then items[id] = { count = e.count, touched = now, first = now }
    elseif rec.count ~= e.count then rec.count, rec.touched = e.count, now end
  end
  for id in pairs(items) do if not seen[id] then items[id] = nil end end
  return seen
end

-- Items untouched for at least `days`, oldest first.
function D.Dusty(days)
  days = days or D.db.days
  local now = time()
  local seen = D.Contents()
  local out = {}
  for id, rec in pairs(D.char.items) do
    local e = seen[id]
    if e and not D.db.keep[id] and now - rec.touched >= days * 86400 then
      local name, _, quality, _, _, _, _, _, _, _, price = GetItemInfo(e.link or id)
      out[#out + 1] = { id = id, name = name or ("Item " .. id), link = e.link, count = e.count, quality = e.quality or quality or 1,
        value = (price or 0) * e.count, age = now - rec.touched, slots = e.slots }
    end
  end
  table.sort(out, function(a, b) return a.age > b.age end)
  return out
end

function D.Money(c)
  local g, s, co = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %ds", g, s) end
  if s > 0 then return string.format("%ds %dc", s, co) end
  return co .. "c"
end

local function days(sec) return math.floor(sec / 86400) end

function D.Sell()
  if not merchantOpen then print_("Open a merchant first."); return 0 end
  if InCombatLockdown and InCombatLockdown() then print_("Not in combat."); return 0 end
  local sold, value = 0, 0
  for _, d in ipairs(D.Dusty()) do
    if d.quality == 0 and d.value > 0 then
      for _, bs in ipairs(d.slots) do
        if C_Container and C_Container.UseContainerItem then C_Container.UseContainerItem(bs[1], bs[2]) else UseContainerItem(bs[1], bs[2]) end
      end
      sold, value = sold + 1, value + d.value
    end
  end
  print_(sold > 0 and string.format("Sold %d dusty gray item%s for %s.", sold, sold == 1 and "" or "s", D.Money(value)) or "No dusty gray items to sell.")
  return sold, value
end

local function findInBags(text)
  text = text:lower()
  local id = tonumber(text:match("item:(%d+)") or text)
  for cid, e in pairs(D.Contents()) do
    local name = GetItemInfo(e.link or cid)
    if cid == id or (name and name:lower():find(text, 1, true)) then return cid, name end
  end
end

local function help() print_("/dusty [days]  untouched items  ·  /dusty sell  sell dusty grays at a merchant  ·  /dusty keep <item>  never list it  ·  /dusty days <n>  default age") end

function D.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  D.Scan()
  if cmd == "help" then help()
  elseif cmd == "sell" then D.Sell()
  elseif cmd == "days" and tonumber(arg) then D.db.days = math.max(1, tonumber(arg)); print_("Dusty after " .. D.db.days .. " days.")
  elseif cmd == "keep" or cmd == "unkeep" then
    local id, name = findInBags(arg)
    if not id then print_("Not in your bags: " .. arg); return end
    D.db.keep[id] = cmd == "keep" or nil
    print_((name or ("Item " .. id)) .. (cmd == "keep" and " will not be listed." or " can be listed again."))
  elseif cmd == "" or tonumber(cmd) then
    local n = tonumber(cmd) or D.db.days
    local list = D.Dusty(n)
    if #list == 0 then print_(string.format("Nothing untouched for %d days. Tidy bags!", n)); return end
    local total, gray = 0, 0
    for _, d in ipairs(list) do total = total + d.value; if d.quality == 0 then gray = gray + d.value end end
    print_(string.format("%d item%s untouched for %d+ days, worth %s at a vendor (grays %s):", #list, #list == 1 and "" or "s", n, D.Money(total), D.Money(gray)))
    for i, d in ipairs(list) do
      if i > 10 then print_(string.format("   +%d more", #list - 10)); break end
      print_(string.format("   %s x%d, %d days%s", d.link or d.name, d.count, days(d.age), d.value > 0 and (", " .. D.Money(d.value)) or ", no vendor value"))
    end
  else help() end
end

function D.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then D.Init()
  elseif e == "BAG_UPDATE_DELAYED" then D.Scan()
  elseif e == "MERCHANT_SHOW" then merchantOpen = true
  elseif e == "MERCHANT_CLOSED" then merchantOpen = false
  end
end

function D.Init()
  DustbagDB = DustbagDB or {}
  for k, v in pairs(defaults) do if DustbagDB[k] == nil then DustbagDB[k] = (type(v) == "table") and {} or v end end
  D.db = DustbagDB
  local key = D.CharKey()
  D.db.chars[key] = D.db.chars[key] or { items = {} }
  D.char = D.db.chars[key]
  D.Scan()
  SLASH_DUSTBAG1 = "/dusty"; SLASH_DUSTBAG2 = "/dustbag"
  SlashCmdList.DUSTBAG = D.Slash
end

D.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do D.frame:RegisterEvent(e) end
D.frame:SetScript("OnEvent", D.OnEvent)
