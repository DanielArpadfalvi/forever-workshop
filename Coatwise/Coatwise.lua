-- Coatwise: is my poison, oil or sharpening stone about to wear off?
-- Watches the temporary enchants on your weapons (rogue poisons, wizard and mana oils, sharpening stones, weightstones).
-- Out of combat, one line tells you when one has under 3 minutes left, when it runs low on charges, or when it wore
-- off. /coat shows both hands and the coatings in your bags. A small movable tracker shows each coated weapon with
-- its time and charges (Tracker.lua). Nothing is applied for you; quiet until you use a coating.
Coatwise = {}
local C = Coatwise
C.VERSION = "0.2.2"
C.SOON = 180             -- seconds
C.LOW_CHARGES = 5
-- Anchored at the end, so "Elixir of Poison Resistance" is not a coating; poisons may carry a rank (II, III...).
C.ITEMS = { " Poison$", " Poison [IVX]+$", "Sharpening Stone$", "Weightstone$", "Wizard Oil$", "Mana Oil$", "Shadow Oil$", "Frost Oil$" }

local defaults = { warn = true, show = "auto", locked = true, scale = 1 }
local state = { main = {}, off = {} }   -- per hand: had, warnedSoon, warnedLow
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff80ff80Coatwise|r " .. msg) end
C.print = print_

local HAND = { main = "Main hand", off = "Off hand" }

local function secret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end

-- Both hands' coatings, or nil when the client gives nothing readable right now (no API, an error, hidden values).
function C.Read()
  local f = GetWeaponEnchantInfo or (C_Item and C_Item.GetWeaponEnchantInfo)
  if not f then return nil end
  local okk, hasMain, mainMs, mainCharges, _, hasOff, offMs, offCharges = pcall(f)
  if not okk or secret(hasMain, mainMs, mainCharges, hasOff, offMs, offCharges) then return nil end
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

-- Paused per character (/coat off): no warnings, no tracker, no ticking work.
function C.IsPaused() return CoatwiseCharDB and CoatwiseCharDB.paused == true end

-- Remember what is coated now without warning about it (at login, after a reload, after /coat on).
function C.Seed(now)
  for _, hand in ipairs({ "main", "off" }) do
    if now then
      local h = now[hand]
      -- After a /reload a coating already in its last minutes was warned about before: do not warn twice.
      state[hand] = { had = h.has, left = h.left, charges = h.charges,
        warnedSoon = h.has and (h.left or 0) > 0 and (h.left or 0) < C.SOON or false,
        warnedLow = h.has and (h.charges or 0) > 0 and (h.charges or 0) <= C.LOW_CHARGES or false }
    end
  end
end

function C.SetPaused(p)
  CoatwiseCharDB = CoatwiseCharDB or {}
  CoatwiseCharDB.paused = p and true or nil
  queue = {}
  if not p then C.Seed(C.Read()) end
  if C.SetTicking then C.SetTicking(not p) end
  if C.Refresh then C.Refresh() end
  print_(p and "paused on this character; /coat on to resume." or "on: warnings and tracker are back.")
end

function C.Check()
  if C.IsPaused() then queue = {}; return 0 end
  local now = C.Read()
  if C.Refresh then C.Refresh(now) end
  if not now then return C.Flush() end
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
  for _, p in ipairs(C.ITEMS) do if name:find(p) then return true end end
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

local function help()
  print_("/coat  weapon coatings and what's in your bags  ·  /coat warn on|off  ·  /coat off|on  pause or resume on this character")
  print_("/coat show auto|always|off  (or /coat hide)  the on-screen tracker  ·  /coat unlock|lock  move it  ·  /coat scale 0.5-2  ·  /coat reset")
end
local SHOW = { auto = "only while a weapon is coated (or just lost it)", always = "always", off = "off" }

function C.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then C.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then C.SetPaused(false)
  elseif cmd == "hide" then C.db.show = "off"; print_("Tracker: off.  (/coat show brings it back)"); if C.Refresh then C.Refresh() end
  elseif cmd == "" and C.IsPaused() then print_("paused – /coat on to resume")
  elseif cmd == "warn" then C.db.warn = arg ~= "off"; print_("Warnings " .. (C.db.warn and "on" or "off"))
  elseif cmd == "show" then
    if SHOW[arg] then C.db.show = arg
    elseif arg == "" and C.db.show == "off" then C.db.show = "auto" end
    print_("Tracker: " .. SHOW[C.db.show] .. ".  (/coat show auto|always|off)")
    if C.Refresh then C.Refresh() end
  elseif cmd == "lock" or cmd == "unlock" then
    C.db.locked = cmd == "lock"
    print_(C.db.locked and "Tracker locked." or "Tracker unlocked: drag it where you want it, then /coat lock.")
    if C.Refresh then C.Refresh() end
  elseif cmd == "scale" then
    local n = tonumber(arg)
    if n and n >= 0.5 and n <= 2 then C.db.scale = n; if C.ApplyLayout then C.ApplyLayout() end; print_("Tracker scale " .. n .. ".")
    else print_("Scale is a number from 0.5 to 2, e.g. /coat scale 1.2") end
  elseif cmd == "reset" then
    C.db.pos, C.db.scale = nil, 1
    if C.ApplyLayout then C.ApplyLayout() end
    print_("Tracker moved back to its starting place.")
  elseif cmd == "" then
    local now = C.Read()
    if not now then print_("The client gives no weapon coating info right now; try again out of combat."); return end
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
  C.Seed(now)
  if C.CreateTracker then C.CreateTracker(); C.Refresh(now) end
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(5, function() C.Check() end) end
  SLASH_COATWISE1 = "/coat"; SLASH_COATWISE2 = "/coatwise"
  SlashCmdList.COATWISE = C.Slash
end

C.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "UNIT_INVENTORY_CHANGED", "PLAYER_REGEN_ENABLED" }) do C.frame:RegisterEvent(e) end
C.frame:SetScript("OnEvent", C.OnEvent)
