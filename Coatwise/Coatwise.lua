-- Coatwise: is my poison, oil or sharpening stone about to wear off?
-- Watches the temporary enchants on your weapons (rogue poisons, wizard and mana oils, sharpening stones, weightstones).
-- Out of combat, one line tells you when one has under 3 minutes left, when it runs low on charges, or when it wore
-- off. /coat shows both hands and the coatings in your bags. Nothing is applied for you; quiet until you use a coating.
Coatwise = {}
local C = Coatwise
C.VERSION = "0.1.1"
C.SOON = 180             -- seconds
C.LOW_CHARGES = 5
C.ITEMS = { " Poison", "Sharpening Stone", "Weightstone", "Wizard Oil", "Mana Oil", "Shadow Oil", "Frost Oil" }

local defaults = { warn = true }
local state = { main = {}, off = {} }   -- per hand: had, warnedSoon, warnedLow
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff80ff80Coatwise|r " .. msg) end
C.print = print_

local HAND = { main = "Main hand", off = "Off hand" }

function C.Read()
  local hasMain, mainMs, mainCharges, _, hasOff, offMs, offCharges = (GetWeaponEnchantInfo or (C_Item and C_Item.GetWeaponEnchantInfo))()
  return {
    main = { has = hasMain and true or false, left = (mainMs or 0) / 1000, charges = mainCharges or 0 },
    off = { has = hasOff and true or false, left = (offMs or 0) / 1000, charges = offCharges or 0 },
  }
end

local function mmss(s)
  s = math.floor(s)
  if s >= 60 then return math.floor(s / 60) .. " min" end
  return s .. " s"
end
C.Time = mmss

function C.Check()
  local now = C.Read()
  for _, hand in ipairs({ "main", "off" }) do
    local st, cur = state[hand], now[hand]
    if cur.has then
      if not st.had or cur.left > (st.left or 0) + 30 or cur.charges > (st.charges or 0) then st.warnedSoon, st.warnedLow = false, false end
      if cur.left > 0 and cur.left < C.SOON and not st.warnedSoon then
        st.warnedSoon = true
        queue[#queue + 1] = string.format("%s coating: |cffffd060%s left|r.", HAND[hand], mmss(cur.left))
      end
      if cur.charges > 0 and cur.charges <= C.LOW_CHARGES and not st.warnedLow then
        st.warnedLow = true
        queue[#queue + 1] = string.format("%s coating: |cffffd060%d charge%s left|r.", HAND[hand], cur.charges, cur.charges == 1 and "" or "s")
      end
      st.had, st.left, st.charges = true, cur.left, cur.charges
    else
      if st.had then queue[#queue + 1] = string.format("%s coating |cffff6040wore off|r.", HAND[hand]) end
      st.had, st.left, st.charges = false, 0, 0
    end
  end
  return C.Flush()
end

function C.Flush()
  if #queue == 0 then return 0 end
  if InCombatLockdown and InCombatLockdown() then return 0 end
  local n = #queue
  if C.db.warn then
    for _, m in ipairs(queue) do print_(m) end
    local bags = C.InBags()
    if #bags > 0 then print_("   In your bags: " .. table.concat(bags, ", ")) end
  end
  queue = {}
  return n
end

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots(bag)
end
local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then return info.hyperlink, info.stackCount end
    return nil
  end
  local _, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
  return link, count
end

function C.IsCoating(name)
  if not name then return false end
  for _, p in ipairs(C.ITEMS) do if name:find(p, 1, true) then return true end end
  return false
end

function C.InBags()
  local counts, order = {}, {}
  for bag = 0, 4 do
    for slot = 1, numSlots(bag) or 0 do
      local link, count = slotItem(bag, slot)
      local name = link and link:match("%[(.-)%]")
      if C.IsCoating(name) then
        if not counts[name] then order[#order + 1] = name end
        counts[name] = (counts[name] or 0) + (count or 1)
      end
    end
  end
  table.sort(order)
  local out = {}
  for _, n in ipairs(order) do out[#out + 1] = string.format("%s x%d", n, counts[n]) end
  return out
end

local function help() print_("/coat  weapon coatings and what's in your bags  ·  /coat warn on|off") end

function C.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "warn" then C.db.warn = arg ~= "off"; print_("Warnings " .. (C.db.warn and "on" or "off"))
  elseif cmd == "" then
    local now = C.Read()
    for _, hand in ipairs({ "main", "off" }) do
      local cur = now[hand]
      if cur.has then
        print_(string.format("%s: %s left%s.", HAND[hand], mmss(cur.left), cur.charges > 0 and string.format(", %d charges", cur.charges) or ""))
      else print_(HAND[hand] .. ": no coating.") end
    end
    local bags = C.InBags()
    print_(#bags > 0 and ("In your bags: " .. table.concat(bags, ", ")) or "No poisons, oils or stones in your bags.")
  else help() end
end

function C.OnEvent(_, e, unit)
  if e == "PLAYER_LOGIN" then C.Init()
  elseif e == "UNIT_INVENTORY_CHANGED" and unit == "player" then C.Check()
  elseif e == "PLAYER_REGEN_ENABLED" then C.Check()
  end
end

function C.Init()
  CoatwiseDB = CoatwiseDB or {}
  for k, v in pairs(defaults) do if CoatwiseDB[k] == nil then CoatwiseDB[k] = v end end
  C.db = CoatwiseDB
  local now = C.Read()
  for _, hand in ipairs({ "main", "off" }) do
    state[hand] = { had = now[hand].has, left = now[hand].left, charges = now[hand].charges }
  end
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(5, function() C.Check() end) end
  SLASH_COATWISE1 = "/coat"; SLASH_COATWISE2 = "/coatwise"
  SlashCmdList.COATWISE = C.Slash
end

C.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "UNIT_INVENTORY_CHANGED", "PLAYER_REGEN_ENABLED" }) do C.frame:RegisterEvent(e) end
C.frame:SetScript("OnEvent", C.OnEvent)
