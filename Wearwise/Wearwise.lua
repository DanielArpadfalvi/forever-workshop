-- Wearwise: how long until my gear breaks, and what will the repair cost?
-- Reads the durability of your equipped items. Out of combat it tells you once when your most worn item drops below
-- 30% and again below 10%. /wear lists the worn items, the repair cost, and, from how fast your gear wears while you
-- play, roughly how much play time is left before something breaks. Per character; nothing is sent.
Wearwise = {}
local W = Wearwise
W.VERSION = "0.1.4"
W.LEVELS = { 30, 10 }
W.MIN_TRACK = 1800      -- seconds of play before a time estimate is shown

local defaults = { warn = true, chars = {} }
local warned = {}       -- level -> true, saved per character so a /reload does not repeat a warning
local lastSlots, lastTick

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd09060Wearwise|r " .. msg) end
W.print = print_

local SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }
local scanTip

local function num(v) if type(v) == "number" and not (issecretvalue and issecretvalue(v)) then return v end end

function W.RepairCost(slot)
  if C_TooltipInfo and C_TooltipInfo.GetInventoryItem then
    local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", slot)
    -- nil = unknown (no data yet, or an error): never shown as a free repair
    if ok and type(data) == "table" then return num(data.repairCost) end
    return nil
  end
  if not scanTip then
    if not CreateFrame then return nil end
    scanTip = CreateFrame("GameTooltip", "WearwiseScanTooltip", nil, "GameTooltipTemplate")
    if scanTip.SetOwner then scanTip:SetOwner(UIParent, "ANCHOR_NONE") end
  end
  if not scanTip.SetInventoryItem then return nil end
  local ok, _, _, cost = pcall(scanTip.SetInventoryItem, scanTip, "player", slot)
  return ok and num(cost) or nil
end

-- Durability of each equipped item: slot -> { id, pct }, the lowest percentage, and how many slots could not be
-- read (hidden values). No tooltips: cheap.
function W.Slots()
  local out, lowest, unknown = {}, 100, 0
  for _, slot in ipairs(SLOTS) do
    local cur, max = GetInventoryItemDurability(slot)
    if (cur ~= nil and not num(cur)) or (max ~= nil and not num(max)) then unknown = unknown + 1 end
    cur, max = num(cur), num(max)
    if cur and max and max > 0 then
      local pct = cur * 100 / max
      lowest = math.min(lowest, pct)
      out[slot] = { id = GetInventoryItemID and GetInventoryItemID("player", slot), pct = pct }
    end
  end
  return out, lowest, unknown
end

-- Worn items: { slot, link, pct, cost (nil = unknown) }, most worn first; the lowest percentage; unreadable slots.
function W.Items()
  local slots, lowest, unknown = W.Slots()
  local out = {}
  for slot, e in pairs(slots) do
    if e.pct < 100 then out[#out + 1] = { slot = slot, link = GetInventoryItemLink("player", slot), pct = e.pct, cost = W.RepairCost(slot) } end
  end
  table.sort(out, function(a, b) return a.pct < b.pct end)
  return out, lowest, unknown
end

-- Track wear per play time. Only the same item losing durability counts: repairs and gear swaps do not.
function W.Track(now)
  if not W.char then return 100 end
  now = now or GetTime()
  local slots, lowest = W.Slots()
  if lastSlots and lastTick then
    local dt = now - lastTick
    if dt > 0 and dt <= 600 then
      W.char.played = W.char.played + dt
      local loss = 0
      for slot, e in pairs(slots) do
        local b = lastSlots[slot]
        if b and b.id == e.id and e.pct < b.pct then loss = math.max(loss, b.pct - e.pct) end
      end
      W.char.worn = W.char.worn + loss
    end
  end
  lastSlots, lastTick = slots, now
  return lowest
end

function W.HoursLeft(lowest)
  if W.char.played < W.MIN_TRACK or W.char.worn <= 0 then return nil end
  local perHour = W.char.worn / (W.char.played / 3600)
  return lowest / perHour
end

-- Paused per character: no warnings; wear is still tracked silently.
function W.Paused() return W.char ~= nil and W.char.paused == true end

function W.Check()
  if not W.db or not W.db.warn or W.Paused() or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local _, lowest = W.Slots()
  -- warnings come back only after a repair (at a vendor), not when a worn item is swapped off and back on
  if W.atVendor then
    for _, lvl in ipairs(W.LEVELS) do
      if lowest >= lvl then warned[lvl] = nil end
    end
  end
  for i = #W.LEVELS, 1, -1 do
    local lvl = W.LEVELS[i]
    if lowest < lvl and not warned[lvl] then
      for _, l in ipairs(W.LEVELS) do if l >= lvl then warned[l] = true end end
      local first = W.Items()[1]
      print_(string.format("|cffff8040%s is at %d%%|r. Time to visit a repair vendor.", first and first.link or "Your gear", math.floor(lowest)))
      return lvl
    end
  end
  return 0
end

function W.Money(c)
  c = math.floor(c)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %02ds", g, s) elseif s > 0 then return string.format("%ds %02dc", s, cp) end
  return cp .. "c"
end

local function help()
  local c = W.CMD or "/wearwise"
  print_(c .. "  worn items, repair cost and time left  ·  " .. c .. " warn on|off")
  print_(c .. " off  pauses warnings on this character (wear is still tracked quietly)  ·  " .. c .. " on  resumes")
end

function W.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then W.char.paused = true; print_("Paused on this character. " .. (W.CMD or "/wearwise") .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then W.char.paused = nil; print_("Resumed.")
  elseif cmd == "warn" then W.db.warn = arg ~= "off"; print_("Warnings " .. (W.db.warn and "on" or "off"))
  elseif cmd == "" then
    if W.Paused() then print_("paused – " .. (W.CMD or "/wearwise") .. " on to resume") end
    local items, lowest, unknown = W.Items()
    if #items == 0 then
      if unknown > 0 then print_("Can't read your durability right now; try again out of combat.")
      else print_("All your gear is at full durability.") end
      return
    end
    local cost, costUnknown = 0, false
    for _, e in ipairs(items) do if e.cost then cost = cost + e.cost else costUnknown = true end end
    local repair
    if costUnknown then repair = cost > 0 and ("at least " .. W.Money(cost)) or "cost unknown" else repair = "about " .. W.Money(cost) end
    local est = ""
    if lowest <= 0 then est = ", something is already broken"
    else
      local hours = W.HoursLeft(lowest)
      est = hours and string.format(", about %s of play until something breaks", hours >= 1 and string.format("%.1f h", hours) or (math.max(1, math.floor(hours * 60)) .. " min")) or ""
    end
    print_(string.format("Lowest %d%%, repair %s%s.", math.floor(lowest), repair, est))
    if unknown > 0 then print_(string.format("   %d item%s could not be read right now.", unknown, unknown == 1 and "" or "s")) end
    for i, e in ipairs(items) do
      if i > 6 then break end
      print_(string.format("   %d%%  %s%s", math.floor(e.pct), e.link or ("slot " .. e.slot), (e.cost or 0) > 0 and ("  " .. W.Money(e.cost)) or ""))
    end
  else help() end
end

function W.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then W.Init()
  elseif not W.char then return
  elseif e == "UPDATE_INVENTORY_DURABILITY" then W.Track(); W.Check()
  elseif e == "PLAYER_REGEN_ENABLED" then W.Check()
  elseif e == "MERCHANT_SHOW" then W.atVendor = true
  elseif e == "MERCHANT_CLOSED" then W.Check(); W.atVendor = false
  end
end

-- Is a slash command free (not used by the game or another addon)?
function W.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= W.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "WEARWISE" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

local function goodNum(v) return type(v) == "number" and v == v and v >= 0 and v < math.huge end

function W.Init()
  if type(WearwiseDB) ~= "table" then WearwiseDB = {} end
  for k, v in pairs(defaults) do if type(WearwiseDB[k]) ~= type(v) then WearwiseDB[k] = (type(v) == "table") and {} or v end end
  W.db = WearwiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  if type(W.db.chars[key]) ~= "table" then W.db.chars[key] = { played = 0, worn = 0 } end
  W.char = W.db.chars[key]
  W.char.played = goodNum(tonumber(W.char.played)) and tonumber(W.char.played) or 0
  W.char.worn = goodNum(tonumber(W.char.worn)) and tonumber(W.char.worn) or 0
  if W.char.paused ~= true then W.char.paused = nil end
  -- a fresh warned table: only the two warning levels, as true
  local w = {}
  if type(W.char.warned) == "table" then for _, lvl in ipairs(W.LEVELS) do if W.char.warned[lvl] == true then w[lvl] = true end end end
  W.char.warned = w
  warned = W.char.warned
  W.Track()
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(60, function() W.Track() end) end
  -- /wearwise always; the short /wear only when nothing else uses it
  SLASH_WEARWISE1 = "/wearwise"
  if W.SlashFree("/wear") then SLASH_WEARWISE2 = "/wear"; W.CMD = "/wear" else SLASH_WEARWISE2 = nil; W.CMD = "/wearwise" end
  SlashCmdList.WEARWISE = W.Slash
end

W.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "UPDATE_INVENTORY_DURABILITY", "PLAYER_REGEN_ENABLED", "MERCHANT_SHOW", "MERCHANT_CLOSED" }) do W.frame:RegisterEvent(e) end
W.frame:SetScript("OnEvent", W.OnEvent)
