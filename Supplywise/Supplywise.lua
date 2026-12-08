-- Supplywise: how long will my arrows, food, water and reagents last?
-- Any item whose count in your bags goes down while no merchant, mailbox, bank, trade or auction window is open is
-- counted as used. With your play time that gives a rate per hour, and /supply says how many hours your stock lasts.
-- Out of combat it warns you once per session when something will run out within the hour. Per character.
Supplywise = {}
local S = Supplywise
S.VERSION = "0.1.0"
S.MIN_USES = 2        -- uses before an item is tracked
S.GAP = 600           -- longer pauses between ticks are not play time
S.WARN_HOURS = 1

local defaults = { warn = true, chars = {} }
local busy = {}       -- open windows where count changes are not use
local last = {}       -- id -> count at last scan
local warned = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0c070Supplywise|r " .. msg) end
S.print = print_

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots(bag)
end
local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then return info.itemID, info.stackCount, info.hyperlink end
    return nil
  end
  local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count, link
end

function S.Counts()
  local out, links = {}, {}
  for bag = 0, 4 do
    for slot = 1, numSlots(bag) or 0 do
      local id, count, link = slotItem(bag, slot)
      if id then out[id] = (out[id] or 0) + (count or 1); links[id] = links[id] or link end
    end
  end
  return out, links
end

function S.Busy() return next(busy) ~= nil end

-- Play time: add the time since the last tick unless it was a long pause.
function S.Tick(now)
  now = now or GetTime()
  if S.lastTick then
    local d = now - S.lastTick
    if d > 0 and d <= S.GAP then S.char.played = S.char.played + d end
  end
  S.lastTick = now
end

function S.Scan()
  S.Tick()
  local counts, links = S.Counts()
  local first = next(last) == nil and not S.scanned
  S.scanned = true
  for id, n in pairs(counts) do
    local before = last[id]
    if not first and before and n < before and not S.Busy() then
      local it = S.char.items[id] or { used = 0, uses = 0, since = S.char.played }
      S.char.items[id] = it
      it.used, it.uses = it.used + (before - n), it.uses + 1
      it.name = links[id] and links[id]:match("%[(.-)%]") or it.name
    end
  end
  for id, before in pairs(last) do
    if not counts[id] and not first and not S.Busy() then
      local it = S.char.items[id] or { used = 0, uses = 0, since = S.char.played }
      S.char.items[id] = it
      it.used, it.uses = it.used + before, it.uses + 1
    end
  end
  last = counts
  return counts
end

-- Rate per hour of play and hours left for an item.
function S.Rate(id, have)
  local it = S.char.items[id]
  if not it or it.uses < S.MIN_USES then return nil end
  local hours = (S.char.played - it.since) / 3600
  if hours < 0.25 then return nil end   -- at least 15 minutes of play
  local rate = it.used / hours
  return rate, rate > 0 and (have or 0) / rate or math.huge
end

function S.Report()
  local counts = S.Counts()
  local out = {}
  for id, it in pairs(S.char.items) do
    local rate, left = S.Rate(id, counts[id] or 0)
    if rate then out[#out + 1] = { id = id, name = it.name or ("Item " .. id), have = counts[id] or 0, rate = rate, left = left } end
  end
  table.sort(out, function(a, b) return a.left < b.left end)
  return out
end

local function hoursText(h)
  if h == math.huge then return "a long time" end
  if h < 1 then return string.format("%d min", math.floor(h * 60 + 0.5)) end
  return string.format("%.1f h", h)
end
S.HoursText = hoursText

function S.Warn()
  if not S.db.warn or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local n = 0
  for _, r in ipairs(S.Report()) do
    if r.have > 0 and r.left < S.WARN_HOURS and not warned[r.id] then
      warned[r.id] = true
      n = n + 1
      print_(string.format("|cffff8040%s|r: %d left, about %s of play at your rate.", r.name, r.have, hoursText(r.left)))
    end
  end
  return n
end

local function help() print_("/supply  how long your supplies last  ·  /supply warn on|off  ·  /supply forget <item|all>") end

function S.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  S.Scan()
  if cmd == "help" then help()
  elseif cmd == "warn" then S.db.warn = arg ~= "off"; print_("Warnings " .. (S.db.warn and "on" or "off"))
  elseif cmd == "forget" then
    if arg == "all" then S.char.items = {}; print_("Forgot all supplies."); return end
    for id, it in pairs(S.char.items) do
      if it.name and it.name:lower():find(arg, 1, true) then S.char.items[id] = nil; print_("Forgot " .. it.name .. "."); return end
    end
    print_("Not tracked: " .. arg)
  elseif cmd == "" then
    local list = S.Report()
    if #list == 0 then print_("Nothing tracked yet. Supplies show up after you have used them a couple of times."); return end
    print_(string.format("Supplies at your rate (%.1f h played since tracking):", S.char.played / 3600))
    for i, r in ipairs(list) do
      if i > 10 then break end
      local col = r.left < S.WARN_HOURS and "|cffff8040" or "|cffffffff"
      print_(string.format("   %s: %d, %.1f/h, lasts %s%s|r", r.name, r.have, r.rate, col, hoursText(r.left)))
    end
  else help() end
end

function S.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "BAG_UPDATE_DELAYED" then S.Scan()
  elseif e == "PLAYER_REGEN_ENABLED" then S.Scan(); S.Warn()
  elseif e == "MERCHANT_SHOW" or e == "MAIL_SHOW" or e == "BANKFRAME_OPENED" or e == "TRADE_SHOW" or e == "AUCTION_HOUSE_SHOW" then busy[e] = true
  elseif e == "MERCHANT_CLOSED" then busy.MERCHANT_SHOW = nil; S.Resync()
  elseif e == "MAIL_CLOSED" then busy.MAIL_SHOW = nil; S.Resync()
  elseif e == "BANKFRAME_CLOSED" then busy.BANKFRAME_OPENED = nil; S.Resync()
  elseif e == "TRADE_CLOSED" then busy.TRADE_SHOW = nil; S.Resync()
  elseif e == "AUCTION_HOUSE_CLOSED" then busy.AUCTION_HOUSE_SHOW = nil; S.Resync()
  end
end

-- After a window closes, take the bags as they are without counting the difference as use.
function S.Resync() if not S.Busy() then last = S.Counts() end end

function S.Init()
  SupplywiseDB = SupplywiseDB or {}
  for k, v in pairs(defaults) do if SupplywiseDB[k] == nil then SupplywiseDB[k] = (type(v) == "table") and {} or v end end
  S.db = SupplywiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  S.db.chars[key] = S.db.chars[key] or { items = {}, played = 0 }
  S.char = S.db.chars[key]
  S.lastTick = GetTime()
  S.Scan()
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(60, function() S.Tick() end) end
  SLASH_SUPPLYWISE1 = "/supply"; SLASH_SUPPLYWISE2 = "/supplywise"
  SlashCmdList.SUPPLYWISE = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "TRADE_SHOW", "TRADE_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
