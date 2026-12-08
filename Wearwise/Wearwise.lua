-- Wearwise: how long until my gear breaks, and what will the repair cost?
-- Reads the durability of your equipped items. Out of combat it tells you once when your most worn item drops below
-- 30% and again below 10%. /wear lists the worn items, the repair cost, and, from how fast your gear wears while you
-- play, roughly how much play time is left before something breaks. Per character; nothing is sent.
Wearwise = {}
local W = Wearwise
W.VERSION = "0.1.0"
W.LEVELS = { 30, 10 }
W.MIN_TRACK = 1800      -- seconds of play before a time estimate is shown

local defaults = { warn = true, chars = {} }
local warned = {}
local lastLowest, lastTick

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd09060Wearwise|r " .. msg) end
W.print = print_

local SLOTS = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }
local scanTip

function W.RepairCost(slot)
  if not scanTip then
    if not CreateFrame then return 0 end
    scanTip = CreateFrame("GameTooltip", "WearwiseScanTooltip", nil, "GameTooltipTemplate")
    if scanTip.SetOwner then scanTip:SetOwner(UIParent, "ANCHOR_NONE") end
  end
  if not scanTip.SetInventoryItem then return 0 end
  local _, _, cost = scanTip:SetInventoryItem("player", slot)
  return cost or 0
end

-- Worn items: { slot, link, pct, cost }, most worn first; and the lowest percentage.
function W.Items()
  local out, lowest = {}, 100
  for _, slot in ipairs(SLOTS) do
    local cur, max = GetInventoryItemDurability(slot)
    if cur and max and max > 0 then
      local pct = cur * 100 / max
      lowest = math.min(lowest, pct)
      if cur < max then out[#out + 1] = { slot = slot, link = GetInventoryItemLink("player", slot), pct = pct, cost = W.RepairCost(slot) } end
    end
  end
  table.sort(out, function(a, b) return a.pct < b.pct end)
  return out, lowest
end

-- Track wear per play time (repairs are not counted).
function W.Track(now)
  now = now or GetTime()
  local _, lowest = W.Items()
  if lastLowest and lastTick then
    local dt = now - lastTick
    if dt > 0 and dt <= 600 then
      W.char.played = W.char.played + dt
      if lowest < lastLowest then W.char.worn = W.char.worn + (lastLowest - lowest) end
    end
  end
  lastLowest, lastTick = lowest, now
  return lowest
end

function W.HoursLeft(lowest)
  if W.char.played < W.MIN_TRACK or W.char.worn <= 0 then return nil end
  local perHour = W.char.worn / (W.char.played / 3600)
  return lowest / perHour
end

function W.Check()
  if not W.db.warn or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local items, lowest = W.Items()
  for _, lvl in ipairs(W.LEVELS) do
    if lowest >= lvl then warned[lvl] = nil end
  end
  for i = #W.LEVELS, 1, -1 do
    local lvl = W.LEVELS[i]
    if lowest < lvl and not warned[lvl] then
      for _, l in ipairs(W.LEVELS) do if l >= lvl then warned[l] = true end end
      local first = items[1]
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

local function help() print_("/wear  worn items, repair cost and time left  ·  /wear warn on|off") end

function W.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "warn" then W.db.warn = arg ~= "off"; print_("Warnings " .. (W.db.warn and "on" or "off"))
  elseif cmd == "" then
    local items, lowest = W.Items()
    if #items == 0 then print_("All your gear is at full durability."); return end
    local cost = 0
    for _, e in ipairs(items) do cost = cost + e.cost end
    local hours = W.HoursLeft(lowest)
    local est = hours and string.format(", about %s of play until something breaks", hours >= 1 and string.format("%.1f h", hours) or (math.floor(hours * 60) .. " min")) or ""
    print_(string.format("Lowest %d%%, repair about %s%s.", math.floor(lowest), W.Money(cost), est))
    for i, e in ipairs(items) do
      if i > 6 then break end
      print_(string.format("   %d%%  %s%s", math.floor(e.pct), e.link or ("slot " .. e.slot), e.cost > 0 and ("  " .. W.Money(e.cost)) or ""))
    end
  else help() end
end

function W.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then W.Init()
  elseif e == "UPDATE_INVENTORY_DURABILITY" then W.Track(); W.Check()
  elseif e == "PLAYER_REGEN_ENABLED" then W.Check()
  end
end

function W.Init()
  WearwiseDB = WearwiseDB or {}
  for k, v in pairs(defaults) do if WearwiseDB[k] == nil then WearwiseDB[k] = (type(v) == "table") and {} or v end end
  W.db = WearwiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  W.db.chars[key] = W.db.chars[key] or { played = 0, worn = 0 }
  W.char = W.db.chars[key]
  W.Track()
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(60, function() W.Track() end) end
  SLASH_WEARWISE1 = "/wear"; SLASH_WEARWISE2 = "/wearwise"
  SlashCmdList.WEARWISE = W.Slash
end

W.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "UPDATE_INVENTORY_DURABILITY", "PLAYER_REGEN_ENABLED" }) do W.frame:RegisterEvent(e) end
W.frame:SetScript("OnEvent", W.OnEvent)
