-- Supplywise: how long will my arrows, food, water and reagents last?
-- Any item whose count in your bags goes down while no merchant, mailbox, bank, trade or auction window is open is
-- counted as used. With your play time that gives a rate per hour, and /supply says how many hours your stock lasts.
-- Out of combat it warns you once per session when something will run out within the hour. Per character.
Supplywise = {}
local S = Supplywise
S.VERSION = "0.1.4"
S.CMD = "/supplywise"
S.MIN_USES = 2        -- uses before an item is tracked
S.GAP = 600           -- longer pauses between ticks are not play time
S.WARN_HOURS = 1
S.GRACE = 3           -- seconds after a window closes in which bag changes still belong to it
S.REWARN = 6 * 3600   -- a warning for the same item comes back after this long (also across /reload)

local defaults = { warn = true, chars = {} }
local busy = {}       -- open windows where count changes are not use
local last = {}       -- id -> count at last scan
local graceUntil = 0

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

-- Gear moved from the bags onto you is not used up; ammo and throwing weapons are.
function S.IsGear(id)
  local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if not info then return false end
  local ok, _, _, _, equipLoc = pcall(info, id)
  if not ok or type(equipLoc) ~= "string" or secret(equipLoc) then return false end
  return equipLoc ~= "" and equipLoc ~= "INVTYPE_AMMO" and equipLoc ~= "INVTYPE_THROWN" and equipLoc ~= "INVTYPE_NON_EQUIP_IGNORE"
end

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0c070Supplywise|r " .. msg) end
S.print = print_

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end
local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if not info then return nil end
    if secret(info.itemID) or secret(info.stackCount) then return false end   -- unreadable, not empty
    local link = info.hyperlink
    if secret(link) then link = nil end
    return info.itemID, info.stackCount, link
  end
  if not GetContainerItemInfo then return nil end
  local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count, link
end

-- id -> count in the bags, id -> link, and true when some slot could not be read
function S.Counts()
  local out, links, failed = {}, {}, false
  for bag = 0, 4 do
    local n = numSlots(bag) or 0
    if secret(n) then n = 0; failed = true end
    for slot = 1, n do
      local id, count, link = slotItem(bag, slot)
      if id == false then failed = true
      elseif id then out[id] = (out[id] or 0) + (count or 1); links[id] = links[id] or link end
    end
  end
  return out, links, failed
end

function S.Busy() return next(busy) ~= nil or GetTime() < graceUntil end

-- Play time: add the time since the last tick unless it was a long pause.
function S.Tick(now)
  now = now or GetTime()
  if not S.char then return end
  if S.lastTick and not (UnitIsAFK and UnitIsAFK("player")) then   -- away time is not play time
    local d = now - S.lastTick
    if d > 0 and d <= S.GAP then S.char.played = S.char.played + d end
  end
  S.lastTick = now
end

-- A drop of a whole stack or more at once is a deleted or moved stack, not use (eating takes one at a time).
local function stackSize(id)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not getInfo then return nil end
  local ok, size = pcall(function() return select(8, getInfo(id)) end)
  if ok and type(size) == "number" and size > 1 then return size end
end
local function used(id, drop)
  local size = stackSize(id)
  return not (size and drop >= size)
end
S.CountsAsUse = used

function S.Scan()
  if not S.char then return {} end
  S.Tick()
  -- an item on the cursor (a split stack, an item being moved) is missing from the bags for a moment: wait until it is put down
  if CursorHasItem and CursorHasItem() then return last end
  local counts, links, failed = S.Counts()
  -- a slot that could not be read is not a used-up item: skip the whole scan
  if failed then return last end
  local first = next(last) == nil and not S.scanned
  S.scanned = true
  for id, n in pairs(counts) do
    local before = last[id]
    if not first and before and n < before and not S.Busy() and not S.IsGear(id) and used(id, before - n) then
      local it = S.char.items[id] or { used = 0, uses = 0, since = S.char.played, first = before - n }
      S.char.items[id] = it
      it.used, it.uses = it.used + (before - n), it.uses + 1
      it.name = links[id] and links[id]:match("%[(.-)%]") or it.name
    end
  end
  for id, before in pairs(last) do
    if not counts[id] and not first and not S.Busy() and not S.IsGear(id) and used(id, before) then
      local it = S.char.items[id] or { used = 0, uses = 0, since = S.char.played, first = before }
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
  -- the clock starts at the first use, so that use is not part of the rate (else 2 uses 15 min apart read as double)
  local first = it.first or (it.used / it.uses)
  local rate = math.max(0, it.used - first) / hours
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
  if not S.db.warn or S.Paused() or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local n = 0
  S.char.warned = S.char.warned or {}
  local now = time()
  for id, t in pairs(S.char.warned) do if now - t >= S.REWARN then S.char.warned[id] = nil end end
  for _, r in ipairs(S.Report()) do
    if r.have > 0 and r.left < S.WARN_HOURS and not S.char.warned[r.id] then
      S.char.warned[r.id] = now
      n = n + 1
      print_(string.format("|cffff8040%s|r: %d left, about %s of play at your rate.", r.name, r.have, hoursText(r.left)))
    end
  end
  return n
end

local function help()
  local c = S.CMD
  print_(c .. "  how long your supplies last  ·  " .. c .. " warn on|off  ·  " .. c .. " forget <item|all>")
  print_(c .. " off  pauses warnings on this character (usage is still counted quietly)  ·  " .. c .. " on  resumes")
end

-- Paused per character: no warnings; usage is still counted silently.
function S.Paused() return S.char ~= nil and S.char.paused == true end

function S.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  S.Scan()
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then S.char.paused = true; print_("Paused on this character. " .. S.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then S.char.paused = nil; print_("Resumed.")
  elseif cmd == "warn" then S.db.warn = arg ~= "off"; print_("Warnings " .. (S.db.warn and "on" or "off"))
  elseif cmd == "forget" then
    if arg == "" then print_("Which item? " .. S.CMD .. " forget <item> or " .. S.CMD .. " forget all"); return end
    if arg == "all" then S.char.items = {}; print_("Forgot all supplies."); return end
    -- an exact name first, else the only partial match; several partial matches ask which one
    local partial = {}
    for id, it in pairs(S.char.items) do
      local low = it.name and it.name:lower()
      if low == arg then S.char.items[id] = nil; print_("Forgot " .. it.name .. "."); return end
      if low and low:find(arg, 1, true) then partial[#partial + 1] = id end
    end
    if #partial == 1 then
      local name = S.char.items[partial[1]].name
      S.char.items[partial[1]] = nil; print_("Forgot " .. name .. "."); return
    end
    if #partial > 1 then
      local names = {}
      for _, id in ipairs(partial) do names[#names + 1] = S.char.items[id].name end
      table.sort(names)
      print_("Which one? " .. table.concat(names, ", ", 1, math.min(#names, 8))); return
    end
    print_("Not tracked: " .. arg)
  elseif cmd == "" then
    if S.Paused() then print_("paused – " .. S.CMD .. " on to resume") end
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

local CLOSE = { MERCHANT_CLOSED = "MERCHANT_SHOW", MAIL_CLOSED = "MAIL_SHOW", BANKFRAME_CLOSED = "BANKFRAME_OPENED",
  TRADE_CLOSED = "TRADE_SHOW", AUCTION_HOUSE_CLOSED = "AUCTION_HOUSE_SHOW", QUEST_FINISHED = "QUEST" }

function S.OnEvent(_, e)
  if e ~= "PLAYER_LOGIN" and not S.char then return end
  if CLOSE[e] then
    busy[CLOSE[e]] = nil
    graceUntil = GetTime() + S.GRACE   -- the bag change of a sale, a turn-in or a mail can land just after the window closes
    S.Resync()
    return
  end
  if e == "QUEST_PROGRESS" or e == "QUEST_COMPLETE" then busy.QUEST = true; return end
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
function S.Resync() if not next(busy) then last = S.Counts() end end

local function num(v, lo, hi) return type(v) == "number" and v == v and v >= lo and v <= hi end

-- Sanitize the saved variables into fresh tables.
function S.Clean(db)
  local out = { warn = true, chars = {} }
  if type(db) ~= "table" then return out end
  if db.warn == false then out.warn = false end
  if type(db.chars) ~= "table" then return out end
  for key, c in pairs(db.chars) do
    if type(key) == "string" and type(c) == "table" then
      local nc = { items = {}, played = num(c.played, 0, 1e10) and c.played or 0, paused = c.paused == true or nil, warned = {} }
      if type(c.warned) == "table" then
        for id, t in pairs(c.warned) do if num(id, 1, 1e9) and num(t, 0, 1e11) then nc.warned[id] = t end end
      end
      if type(c.items) == "table" then
        for id, it in pairs(c.items) do
          if num(id, 1, 1e9) and type(it) == "table" and num(it.used, 0, 1e9) and num(it.uses, 0, 1e9) then
            nc.items[id] = { used = it.used, uses = it.uses, since = num(it.since, 0, nc.played) and it.since or nc.played,
              first = num(it.first, 0, 1e9) and it.first or nil, name = type(it.name) == "string" and it.name:sub(1, 100) or nil }
          end
        end
      end
      out.chars[key] = nc
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function S.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= S.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "SUPPLYWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function S.Init()
  SupplywiseDB = S.Clean(SupplywiseDB)
  S.db = SupplywiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  S.db.chars[key] = S.db.chars[key] or { items = {}, played = 0 }
  S.char = S.db.chars[key]
  S.lastTick = GetTime()
  S.Scan()
  if C_Timer and C_Timer.NewTicker and not S.ticker then S.ticker = C_Timer.NewTicker(60, function() S.Tick() end) end
  -- /supplywise always; the short /supply only when nothing else uses it
  SLASH_SUPPLYWISE1 = "/supplywise"
  if S.SlashFree("/supply") then SLASH_SUPPLYWISE2 = "/supply"; S.CMD = "/supply" else SLASH_SUPPLYWISE2 = nil; S.CMD = "/supplywise" end
  SlashCmdList.SUPPLYWISE = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "TRADE_SHOW", "TRADE_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED",
  "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
