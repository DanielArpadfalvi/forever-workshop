-- Openwise: what is still unopened in my bags?
-- Clams, satchels, bags of loot from quests: items you can open with a right click often sit in your bags for weeks.
-- When a new one arrives, one line tells you, out of combat. /open opens one of them each time you type it (bind the
-- macro "/open" to a key to empty them quickly). Locked boxes are left alone. Nothing is opened by itself.
Openwise = {}
local O = Openwise
O.VERSION = "0.1.4"
O.SKIP = { "Lockbox", "Junkbox", "Footlocker", "Locked" }   -- only used when the item's tooltip cannot be read
O.RETRY = 15          -- seconds: an item that did not open on the last /open is skipped for this long

local defaults = { notify = true }
local known = {}        -- item id -> true, openables already seen
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd0a0ffOpenwise|r " .. msg) end
O.print = print_

-- Paused on this character (/open off): no notes in chat; /open list still works.
function O.Paused() return OpenwiseCharDB and OpenwiseCharDB.paused and true or false end

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end
local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info and not (issecretvalue and (issecretvalue(info.itemID) or issecretvalue(info.hasLoot))) then
      local link = info.hyperlink
      if issecretvalue and issecretvalue(link) then link = nil end
      return info.itemID, info.stackCount, link, info.hasLoot
    end
    return nil
  end
  if not GetContainerItemInfo then return nil end
  local _, count, _, _, _, lootable, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count, link, lootable
end

function O.Skip(name)
  if not name then return true end
  for _, w in ipairs(O.SKIP) do if name:find(w, 1, true) then return true end end
  return false
end

-- Is the item in this bag slot locked (a footlocker or lockbox that needs a key or lockpicking)?
-- Read from its tooltip, so it works in any language and an already picked box opens. nil when it cannot be read.
local scanTip
function O.Locked(bag, slot)
  local word = LOCKED or "Locked"
  if C_TooltipInfo and C_TooltipInfo.GetBagItem then
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    for _, line in ipairs(data.lines) do
      local t = line.leftText
      if type(t) == "string" and not (issecretvalue and issecretvalue(t)) and t == word then return true end
    end
    return false
  end
  if not (CreateFrame and UIParent) then return nil end
  if not scanTip then
    local ok, tip = pcall(CreateFrame, "GameTooltip", "OpenwiseScanTip", nil, "GameTooltipTemplate")
    if not ok or not tip or not tip.SetBagItem then return nil end
    scanTip = tip
  end
  scanTip:SetOwner(UIParent, "ANCHOR_NONE")
  scanTip:ClearLines()
  scanTip:SetBagItem(bag, slot)
  local n = scanTip.NumLines and scanTip:NumLines() or 0
  if n == 0 then return nil end
  for i = 1, n do
    local fs = _G["OpenwiseScanTipTextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if t == word then return true end
  end
  return false
end

-- Openable items: { bag, slot, id, link, name, count }
function O.Find()
  local out = {}
  for bag = 0, 4 do
    for slot = 1, numSlots(bag) or 0 do
      local id, count, link, loot = slotItem(bag, slot)
      local name = link and link:match("%[(.-)%]")
      if id and loot then
        local locked = O.Locked(bag, slot)
        if locked == nil then locked = O.Skip(name) end
        if not locked then out[#out + 1] = { bag = bag, slot = slot, id = id, link = link, name = name, count = count or 1 } end
      end
    end
  end
  return out
end

function O.Scan(first)
  if not O.db then return 0 end   -- bag updates can come before PLAYER_LOGIN
  -- an item on the cursor is missing from the bags for a moment: wait until it is put down
  if not first and CursorHasItem and CursorHasItem() then return 0 end
  if O.Paused() then first = true end   -- keep track silently while paused, announce nothing
  local list = O.Find()
  -- rebuilt each time: a kind you opened all of counts as new again when another one arrives
  local now = {}
  for _, e in ipairs(list) do
    if not known[e.id] and not now[e.id] and not first and O.db.notify then queue[#queue + 1] = e.link or e.name end
    now[e.id] = true
  end
  known = now
  return O.Flush(#list)
end

function O.Flush(total)
  if O.Paused() then queue = {}; return 0 end
  if not O.db or #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local n = #queue
  total = total or #O.Find()
  print_(string.format("New to open: %s. You have %d unopened; type /open.", table.concat(queue, ", "), total))
  queue = {}
  return n
end

function O.Open()
  if InCombatLockdown and InCombatLockdown() then print_("Not in combat."); return false end
  for _, f in ipairs({ "MerchantFrame", "BankFrame", "TradeFrame", "SendMailFrame", "AuctionFrame", "AuctionHouseFrame", "GuildBankFrame" }) do
    local fr = _G[f]
    if fr and fr.IsShown and fr:IsShown() then print_("Close the vendor, bank, trade, mail or auction window first."); return false end
  end
  local list = O.Find()
  if #list == 0 then print_("Nothing to open."); return false end
  -- the item tried last time is still there, unchanged: it did not open (needs a key, too high level...); try the next
  local last = O.lastTry
  if last and GetTime() - last.t <= O.RETRY then
    local keep = {}
    for _, x in ipairs(list) do
      if not (x.bag == last.bag and x.slot == last.slot and x.id == last.id and x.count == last.count) then keep[#keep + 1] = x end
    end
    if #keep == 0 then print_("That one does not open; nothing else to open."); return false end
    list = keep
  end
  local e = list[1]
  O.lastTry = { bag = e.bag, slot = e.slot, id = e.id, count = e.count, t = GetTime() }
  if C_Container and C_Container.UseContainerItem then C_Container.UseContainerItem(e.bag, e.slot) else UseContainerItem(e.bag, e.slot) end
  if #list > 1 then print_(string.format("Opening %s; %d more after it.", e.link or e.name, #list - 1)) end
  return true
end

local function help()
  print_("/open (or /openwise)  open the next item  ·  /open list  ·  /open notify on|off")
  print_("/open off  pause Openwise on this character (no notes)  ·  /open on  resume")
end

function O.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    OpenwiseCharDB.paused = true; queue = {}
    print_("Paused on this character. /open on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    OpenwiseCharDB.paused = false; O.Scan(true)
    print_("Resumed.")
  elseif cmd == "help" then help()
  elseif cmd == "notify" then O.db.notify = arg ~= "off"; print_("Notes " .. (O.db.notify and "on" or "off"))
  elseif cmd == "list" then
    local list = O.Find()
    if #list == 0 then print_("Nothing unopened in your bags."); return end
    local parts = {}
    for _, e in ipairs(list) do parts[#parts + 1] = (e.link or e.name) .. (e.count > 1 and (" x" .. e.count) or "") end
    print_("Unopened: " .. table.concat(parts, ", "))
  elseif cmd == "" then
    if O.Paused() then print_("paused – /open on to resume"); return end
    O.Open()
  else help() end
end

function O.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then O.Init()
  elseif e == "BAG_UPDATE_DELAYED" then O.Scan()
  elseif e == "PLAYER_REGEN_ENABLED" then O.Flush()
  end
end

-- Is a slash command already used by the game or another addon?
function O.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "OPENWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function O.Init()
  if type(OpenwiseDB) ~= "table" then OpenwiseDB = {} end
  for k, v in pairs(defaults) do if type(OpenwiseDB[k]) ~= type(v) then OpenwiseDB[k] = v end end
  O.db = OpenwiseDB
  if type(OpenwiseCharDB) ~= "table" then OpenwiseCharDB = {} end
  if OpenwiseCharDB.paused ~= nil and type(OpenwiseCharDB.paused) ~= "boolean" then OpenwiseCharDB.paused = nil end
  O.Scan(true)
  -- "/openwise" always; the short "/open" only if no other addon uses it
  SLASH_OPENWISE1 = "/openwise"
  if not O.SlashTaken("/open") then SLASH_OPENWISE2 = "/open" end
  SlashCmdList.OPENWISE = O.Slash
end

O.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED" }) do O.frame:RegisterEvent(e) end
O.frame:SetScript("OnEvent", O.OnEvent)
