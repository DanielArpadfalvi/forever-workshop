-- Dustbag: what has been sitting in your bags, untouched, for days?
-- Every bag change is compared with the last one: an item whose count changes is "touched". /dusty lists items untouched
-- for a number of days with their vendor value. At a merchant, /dusty sell sells only the dusty poor (gray) items,
-- and only when you type it. Per character.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Dustbag = {}
local D = Dustbag
D.VERSION = "0.1.3"
D.DAYS = 7
D.SELL_MAX = 12   -- stacks sold per /dusty sell: the merchant's buyback tab holds 12
D.CMD = "/dustbag"

local defaults = { days = 7, chars = {}, keep = {} }
local merchantOpen = false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc8b48aDustbag|r " .. msg) end
D.print = print_

function D.CharKey() return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

-- id, count, link, quality; or nil for an empty slot; or false when the slot could not be read (secret values).
local function slotInfo(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return nil end
    if secret(info.itemID) or secret(info.stackCount) then return false end
    local link, q = info.hyperlink, info.quality
    if secret(link) then link = nil end
    if secret(q) then q = nil end
    return info.itemID, info.stackCount, link, q
  end
  if not GetContainerItemInfo then return nil end
  local _, count, _, quality, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count, link, quality
end

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end

-- Current bag contents: id -> { count, link, quality, slots = { {bag, slot, count}, ... } }, the number of bag slots
-- read, and true when some slot could not be read.
function D.Contents()
  local out, total, failed = {}, 0, false
  for bag = 0, 4 do
    local n = numSlots(bag) or 0
    if secret(n) then n = 0; failed = true end
    total = total + n
    for slot = 1, n do
      local id, count, link, quality = slotInfo(bag, slot)
      if id == false then failed = true
      elseif id then
        local e = out[id] or { count = 0, link = link, quality = quality, slots = {} }
        out[id] = e
        e.count = e.count + (count or 1)
        e.slots[#e.slots + 1] = { bag, slot, count or 1 }
      end
    end
  end
  return out, total, failed
end

function D.Scan()
  local now = time()
  local items = D.char.items
  local seen, slots, failed = D.Contents()
  -- a slot that could not be read is not "gone": skip this scan entirely
  if failed then return seen end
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

-- Items untouched for at least `days`, oldest first. value is nil when the vendor price is not known yet.
function D.Dusty(days)
  days = days or D.db.days
  local now = time()
  local seen = D.Contents()
  local out = {}
  for id, rec in pairs(D.char.items) do
    local e = seen[id]
    if e and not D.db.keep[id] and now - rec.touched >= days * 86400 then
      local name, _, quality, _, _, _, _, _, _, _, price = GetItemInfo(e.link or id)
      local value
      if name and type(price) == "number" then value = price * e.count end
      out[#out + 1] = { id = id, name = name or ("Item " .. id), link = e.link, count = e.count, quality = e.quality or quality or 1,
        value = value, price = name and price or nil, age = now - rec.touched, slots = e.slots }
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
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
D.Plural = plural

function D.Sell()
  -- after a /reload at the vendor the open event was missed
  if not merchantOpen and MerchantFrame and MerchantFrame.IsShown and MerchantFrame:IsShown() then merchantOpen = true end
  if not merchantOpen then print_("Open a merchant first."); return 0 end
  if InCombatLockdown and InCombatLockdown() then print_("Not in combat."); return 0 end
  local sold, value, stacks, left = 0, 0, 0, 0
  for _, d in ipairs(D.Dusty()) do
    if d.quality == 0 and d.value and d.value > 0 then
      local any = false
      for _, bs in ipairs(d.slots) do
        if stacks >= D.SELL_MAX then left = left + 1
        else
          if C_Container and C_Container.UseContainerItem then C_Container.UseContainerItem(bs[1], bs[2]) else UseContainerItem(bs[1], bs[2]) end
          stacks, any = stacks + 1, true
          value = value + d.price * (bs[3] or 1)
        end
      end
      if any then sold = sold + 1 end
    end
  end
  if sold == 0 then print_("No dusty gray items to sell."); return 0, 0 end
  print_(string.format("Selling %s for %s.%s", plural(sold, "dusty gray item"), D.Money(value),
    left > 0 and string.format(" %s left: type %s sell again.", plural(left, "stack"), D.CMD) or ""))
  return sold, value
end

-- exact name first, else the only partial match; several partial matches: nil plus their names
local function findInBags(text)
  text = (text or ""):lower()
  if text == "" then return nil end
  local id = tonumber(text:match("item:(%d+)") or text)
  local partial, names = {}, {}
  for cid, e in pairs(D.Contents()) do
    local name = GetItemInfo(e.link or cid)
    if cid == id or (name and name:lower() == text) then return cid, name end
    if name and name:lower():find(text, 1, true) and not names[name] then names[name] = true; partial[#partial + 1] = { cid, name } end
  end
  if #partial == 1 then return partial[1][1], partial[1][2] end
  if #partial > 1 then
    local list = {}
    for _, p in ipairs(partial) do list[#list + 1] = p[2] end
    table.sort(list)
    return nil, nil, list
  end
end

local function help() print_(string.format("%s [days]  untouched items  ·  %s sell  sell dusty grays at a merchant  ·  %s keep <item>  never list it  ·  %s days <n>  default age", D.CMD, D.CMD, D.CMD, D.CMD)) end

function D.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  D.Scan()
  if cmd == "help" then help()
  elseif cmd == "sell" then D.Sell()
  elseif cmd == "days" and tonumber(arg) then D.db.days = math.min(3650, math.max(1, math.floor(tonumber(arg)))); print_("Dusty after " .. plural(D.db.days, "day") .. ".")
  elseif cmd == "keep" or cmd == "unkeep" then
    if arg == "" then print_("Which item? " .. D.CMD .. " keep <item name or link>"); return end
    local id, name, several = findInBags(arg)
    if several then print_("Which one? " .. table.concat(several, ", ", 1, math.min(#several, 8)) .. (#several > 8 and ", ..." or "")); return end
    if not id then print_("Not in your bags: " .. arg); return end
    D.db.keep[id] = cmd == "keep" or nil
    print_((name or ("Item " .. id)) .. (cmd == "keep" and " will not be listed." or " can be listed again."))
  elseif cmd == "" or tonumber(cmd) then
    local n = math.max(0, math.floor(tonumber(cmd) or D.db.days))
    local list = D.Dusty(n)
    if #list == 0 then print_(string.format("Nothing untouched for %s. Tidy bags!", plural(n, "day"))); return end
    local total, gray, unknown = 0, 0, 0
    for _, d in ipairs(list) do
      if d.value then total = total + d.value; if d.quality == 0 then gray = gray + d.value end else unknown = unknown + 1 end
    end
    print_(string.format("%s untouched for %d+ %s, worth %s at a vendor (grays %s)%s:", plural(#list, "item"), n, n == 1 and "day" or "days", D.Money(total), D.Money(gray),
      unknown > 0 and string.format(", %d not priced yet", unknown) or ""))
    for i, d in ipairs(list) do
      if i > 10 then print_(string.format("   +%d more", #list - 10)); break end
      local v = (d.value == nil and ", vendor value unknown") or (d.value > 0 and (", " .. D.Money(d.value))) or ", no vendor value"
      print_(string.format("   %s x%d, %s%s", d.link or d.name, d.count, plural(days(d.age), "day"), v))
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

local function num(v, lo, hi) return type(v) == "number" and v == v and v >= lo and v <= hi end

-- Sanitize the saved variables into fresh tables.
function D.Clean(db)
  local out = { days = 7, chars = {}, keep = {} }
  if type(db) ~= "table" then return out end
  if num(db.days, 1, 3650) then out.days = math.floor(db.days) end
  if type(db.keep) == "table" then
    for id, v in pairs(db.keep) do if num(id, 1, 1e9) and v == true then out.keep[id] = true end end
  end
  if type(db.chars) == "table" then
    for key, c in pairs(db.chars) do
      if type(key) == "string" and type(c) == "table" then
        local nc = { items = {} }
        if num(c.slots, 0, 1000) then nc.slots = c.slots end
        if type(c.items) == "table" then
          for id, r in pairs(c.items) do
            if num(id, 1, 1e9) and type(r) == "table" and num(r.count, 0, 1e9) and num(r.touched, 0, 1e11) then
              nc.items[id] = { count = r.count, touched = r.touched, first = num(r.first, 0, 1e11) and r.first or r.touched }
            end
          end
        end
        out.chars[key] = nc
      end
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function D.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= D.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "DUSTBAG" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function D.Init()
  DustbagDB = D.Clean(DustbagDB)
  D.db = DustbagDB
  local key = D.CharKey()
  D.db.chars[key] = D.db.chars[key] or { items = {} }
  D.char = D.db.chars[key]
  D.Scan()
  -- /dustbag always; the short /dusty only when nothing else uses it
  SLASH_DUSTBAG1 = "/dustbag"
  if D.SlashFree("/dusty") then SLASH_DUSTBAG2 = "/dusty"; D.CMD = "/dusty" else SLASH_DUSTBAG2 = nil; D.CMD = "/dustbag" end
  SlashCmdList.DUSTBAG = D.Slash
end

D.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do D.frame:RegisterEvent(e) end
D.frame:SetScript("OnEvent", D.OnEvent)
