-- Roomwise: my bags are full, what do I throw away?
-- Out of combat, Roomwise tells you once when your free bag slots drop to a few, and /room lists the stacks that are
-- worth the least at a vendor, so you know what to drop or sell first. Quest items and items without a vendor price
-- are left out. Nothing is deleted or sold for you.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Roomwise = {}
local R = Roomwise
R.VERSION = "0.1.4"
R.SHOW = 6

local defaults = { warnAt = 3, keep = {} }
local warned = false
local pending = false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc0a060Roomwise|r " .. msg) end
R.print = print_

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end
local function freeSlots(bag)
  if C_Container and C_Container.GetContainerNumFreeSlots then return C_Container.GetContainerNumFreeSlots(bag) end
  if GetContainerNumFreeSlots then return GetContainerNumFreeSlots(bag) end
  return 0, 0
end
local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then return info.itemID, info.stackCount, info.hyperlink end
    return nil
  end
  if not GetContainerItemInfo then return nil end
  local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count, link
end

-- Free and total slots in normal bags (special bags like quivers and soul bags are left out).
function R.Space()
  local free, total = 0, 0
  for bag = 0, 4 do
    local f, kind = freeSlots(bag)
    if (kind or 0) == 0 then
      free = free + (f or 0)
      total = total + (numSlots(bag) or 0)
    end
  end
  return free, total
end

-- Stacks by vendor value, cheapest first: { link, count, value, bag, slot }.
function R.Cheapest()
  local out = {}
  for bag = 0, 4 do
    local _, kind = freeSlots(bag)
    if (kind or 0) == 0 then
      for slot = 1, numSlots(bag) or 0 do
        local id, count, link = slotItem(bag, slot)
        if id and not R.db.keep[id] then
          local _, _, quality, _, _, _, _, _, _, _, price, classID = GetItemInfo(link or id)
          if price and price > 0 and classID ~= 12 then
            out[#out + 1] = { id = id, link = link, count = count or 1, value = price * (count or 1), quality = quality or 1 }
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) if a.value ~= b.value then return a.value < b.value end return a.id < b.id end)
  return out
end

function R.Money(c)
  c = math.floor(c)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %ds", g, s) elseif s > 0 then return string.format("%ds %dc", s, cp) end
  return cp .. "c"
end

-- Warn once when space is low, out of combat; reset when there is room again.
function R.Check()
  if not R.db then return false end   -- bag events can come before PLAYER_LOGIN
  if R.Paused() then pending = false; return false end
  local free = R.Space()
  if free > R.db.warnAt then warned = false; return false end
  if warned or R.db.warnAt <= 0 then return false end
  if InCombatLockdown and InCombatLockdown() then pending = true; return false end
  pending = false
  warned = true
  local list = R.Cheapest()
  local tip = list[1] and (", cheapest stack: " .. (list[1].link or "?") .. " (" .. R.Money(list[1].value) .. ")") or ""
  print_(string.format("|cffff8040%d free bag slot%s|r%s. /room for more.", free, free == 1 and "" or "s", tip))
  return true
end

-- Paused on this character (/room off): no warnings at all.
function R.Paused() return R.char ~= nil and R.char.paused == true end

local function help()
  print_("/room  free slots and cheapest stacks  ·  /room warn <n|off>  ·  /room keep <item>  never list it  ·  /room unkeep <item>")
  print_("/room off  pause on this character  ·  /room on  resume")
end

local function findBagItem(text)
  local linked = tonumber(text:match("item:(%d+)"))
  if linked then
    for bag = 0, 4 do
      for slot = 1, numSlots(bag) or 0 do
        local id, _, link = slotItem(bag, slot)
        if id == linked then return id, link and link:match("%[(.-)%]") or ("Item " .. id) end
      end
    end
    return linked, text:match("%[(.-)%]") or ("Item " .. linked)
  end
  text = text:lower()
  for bag = 0, 4 do
    for slot = 1, numSlots(bag) or 0 do
      local id, _, link = slotItem(bag, slot)
      local name = link and link:match("%[(.-)%]")
      if id and name and name:lower():find(text, 1, true) then return id, name end
    end
  end
end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then
    R.char.paused = true; pending = false
    print_("Paused on this character. /room on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    R.char.paused = nil
    warned = R.Space() <= R.db.warnAt   -- bags already low while paused are not news
    print_("On again: warns when your bags run low.")
  elseif cmd == "" and R.Paused() then print_("Paused – /room on to resume.")
  elseif cmd == "warn" then
    local n = tonumber(arg)
    R.db.warnAt = (arg:lower() == "off") and 0 or (n and math.max(0, math.floor(n)) or R.db.warnAt)
    print_(R.db.warnAt > 0 and ("Warning at " .. R.db.warnAt .. " free slots or fewer.") or "Warning off.")
  elseif (cmd == "keep" or cmd == "unkeep") and arg == "" then
    local names = {}
    for _, kname in pairs(R.db.keep) do names[#names + 1] = tostring(kname) end
    table.sort(names)
    if #names == 0 then print_("Nothing kept. /room keep <item> keeps an item off the list.")
    else print_("Never listed: " .. table.concat(names, ", ") .. ". /room unkeep <item> to list one again.") end
  elseif cmd == "keep" or cmd == "unkeep" then
    local id, name
    if cmd == "unkeep" then
      for kid, kname in pairs(R.db.keep) do if type(kname) == "string" and kname:lower() == arg:lower() then id, name = kid, kname end end
    end
    if not id then id, name = findBagItem(arg) end
    if not id then
      for kid, kname in pairs(R.db.keep) do if type(kname) == "string" and kname:lower():find(arg:lower(), 1, true) then id, name = kid, kname end end
    end
    if not id then print_("No item \"" .. arg .. "\" in your bags."); return end
    R.db.keep[id] = (cmd == "keep") and name or nil
    print_((cmd == "keep") and (name .. " will not be listed.") or (name .. " can be listed again."))
  elseif cmd == "" then
    local free, total = R.Space()
    print_(string.format("%d of %d bag slots free.", free, total))
    local list = R.Cheapest()
    if #list == 0 then return end
    print_("Worth the least at a vendor:")
    for i, e in ipairs(list) do
      if i > R.SHOW then break end
      print_(string.format("   %s%s: %s", e.link or ("Item " .. e.id), e.count > 1 and (" x" .. e.count) or "", R.Money(e.value)))
    end
  else help() end
end

function R.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then R.Init()
  elseif e == "BAG_UPDATE_DELAYED" then R.Check()
  elseif e == "PLAYER_REGEN_ENABLED" then if pending then R.Check() end
  end
end

-- Saved settings are rebuilt from known fields only: a damaged value falls back to the default instead of
-- breaking every bag update.
function R.Sanitize(db)
  local out = { warnAt = defaults.warnAt, keep = {} }
  if type(db) ~= "table" then return out end
  local w = tonumber(db.warnAt)
  if w and w == w and w >= 0 and w <= 200 then out.warnAt = math.floor(w) end
  if type(db.keep) == "table" then
    local n = 0
    for id, name in pairs(db.keep) do
      if n >= 500 then break end
      id = tonumber(id)
      if id and id > 0 and id == math.floor(id) and name then
        out.keep[id] = (type(name) == "string" and name ~= "") and name or ("Item " .. id); n = n + 1
      end
    end
  end
  return out
end

-- Is a slash command already used by the game or another addon?
function R.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return true end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "ROOMWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function R.Init()
  RoomwiseDB = R.Sanitize(RoomwiseDB)
  R.db = RoomwiseDB
  if type(RoomwiseCharDB) ~= "table" then RoomwiseCharDB = {} end
  R.char = RoomwiseCharDB
  warned = R.Space() <= R.db.warnAt   -- no warning right at login for bags that were already full
  -- the long form always; the short /room only if nothing else uses it
  SLASH_ROOMWISE1 = "/roomwise"
  if not R.SlashTaken("/room") then SLASH_ROOMWISE2 = "/room" end
  SlashCmdList.ROOMWISE = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
