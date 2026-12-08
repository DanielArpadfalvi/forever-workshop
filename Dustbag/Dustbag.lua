-- Dustbag: what has been sitting in your bags, untouched, for days?
-- Every bag change is compared with the last one: an item whose count changes is "touched". /dusty lists items untouched
-- for a number of days with their vendor value. At a merchant, /dusty sell sells only the dusty poor (gray) items,
-- and only when you type it. Per character.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Dustbag = {}
local D = Dustbag
D.VERSION = "0.1.2"
D.DAYS = 7

local defaults = { days = 7, chars = {}, keep = {} }
local merchantOpen = false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc8b48aDustbag|r " .. msg) end
D.print = print_

function D.CharKey() return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local function slotInfo(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info and not secret(info.itemID) then
      local count, link, q = info.stackCount, info.hyperlink, info.quality
      if secret(count) then count = 1 end
      if secret(link) then link = nil end
      if secret(q) then q = nil end
      return info.itemID, count, link, q
    end
    return nil
  end
  if not GetContainerItemInfo then return nil end
  local _, count, _, quality, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count, link, quality
end

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end

-- Current bag contents: id -> { count, link, quality, slots = { {bag, slot}, ... } }, and the number of bag slots read.
function D.Contents()
  local out, total = {}, 0
  for bag = 0, 4 do
    local n = numSlots(bag) or 0
    if secret(n) then n = 0 end
    total = total + n
    for slot = 1, n do
      local id, count, link, quality = slotInfo(bag, slot)
      if id then
        local e = out[id] or { count = 0, link = link, quality = quality, slots = {} }
        out[id] = e
        e.count = e.count + (count or 1)
        e.slots[#e.slots + 1] = { bag, slot }
      end
    end
  end
  return out, total
end

function D.Scan()
  local now = time()
  local items = D.char.items
  local seen, slots = D.Contents()
  -- Right after login the bags may not be read in full yet (fewer slots than last time): forgetting items then
  -- would make every old item "fresh" again. Only forget when the bags were read as large as before.
  local complete = slots >= (D.char.slots or 0) and slots > 0
  for id, e in pairs(seen) do
    local rec = items[id]
    if not rec then items[id] = { count = e.count, touched = now, first = now }
    elseif rec.count ~= e.count and complete then rec.count, rec.touched = e.count, now end
  end
  if complete then
    for id in pairs(items) do if not seen[id] then items[id] = nil end end
  end
  if slots > 0 then D.char.slots = slots end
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
  -- after a /reload at the vendor the open event was missed
  if not merchantOpen and MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown() then merchantOpen = true end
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
  text = (text or ""):lower()
  if text == "" then return nil end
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
    if arg == "" then print_("Which item? /dusty keep <item name or link>"); return end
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
