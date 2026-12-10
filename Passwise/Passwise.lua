-- Passwise: keeps your loot trade window.
-- A Bind on Pickup item looted in a group can still be traded to the players who were eligible for it, for a while
-- (the game shows "You may trade this item with players that were also eligible to loot this item for the next ..."
-- in the tooltip). Passwise finds those items in your bags and keeps them in view until the window ends:
-- * time left, the boss and zone, who rolled on it, who was in your group when it dropped;
-- * promise an item to a player, offer it to the group, see who asked for it;
-- * when you open a trade, the items for that player are one click away ("Put in trade");
-- * a quiet warning (never in combat) before a promised item's window runs out;
-- * a history that says what happened: handed to whom (seen in a completed trade), equipped, bound, ran out.
-- Out-of-combat APIs only: bag tooltips, loot and roll lines, trade window, group roster. No combat log.
Passwise = {}
local P = Passwise
P.VERSION = "0.1.1"
P.PREFIX = "PASSWISE"
P.PROTO = "1"
P.MAX_HISTORY = 100
P.MAX_ITEMS = 200          -- saved records (a full set of bags is far fewer)
P.MAX_RECENT = 20          -- remembered own loot lines (context for new records)
P.MAX_ROLL_ITEMS = 20      -- items with remembered roll lines
P.MAX_ROLLS = 40           -- roll lines per item
P.MAX_OFFER_ITEMS = 12     -- items in one offer message (theirs or ours)
P.MAX_HOLDERS = 40
P.MAX_REQUESTS = 10
P.MAX_MSG = 255
P.CONTEXT_WINDOW = 30 * 60 -- a loot line this recent explains a new tradeable item
P.BOSS_WINDOW = 15 * 60
P.MATCH_SLACK = 10 * 60    -- a scan and a record with the same link but more apart than this are different items
P.MAX_WINDOW = 2 * 3600   -- the longest loot trade window
P.HANDOFF_WINDOW = 120     -- a completed trade this recent can explain an item that left the bags
P.TRADE_LINGER = 10        -- a closed trade waits this long for its "Trade complete" line (any order)
P.SEND_GAP = 5
P.QUERY_GAP = 30
P.ASK_GAP = 30
P.TICK = 30
P.SCAN_DELAY = 0.5

-- Secret values (12.x client) are treated as unknown, never compared.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
P.isSecret = isSecret
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) then return v end end
local function safeCall(f, ...)
  if type(f) ~= "function" then return false end
  return pcall(f, ...)
end
P.safeCall = safeCall

local db, me
local session = { combat = false, notices = {}, recent = {}, rolls = {}, rollOrder = {}, wonAt = {}, roster = {},
  rosterComplete = false, offers = {}, asked = {}, handoffs = {}, lastSend = -1000, lastQuery = -1000, lastOffer = -1000,
  slotCache = {}, listKeys = {}, waitingItems = {} }
P.session = session

local function stamp() return (time and time()) or 0 end
local function clockNow() return (GetTime and GetTime()) or stamp() end
-- The short /pw is only claimed when no other addon uses it; texts then name the long /passwise instead.
P.CMD = "/pw"
function P.CmdText(s)
  if P.CMD == "/pw" or type(s) ~= "string" then return s end
  return (s:gsub("/pw%f[%A]", P.CMD))
end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0b060Passwise:|r " .. P.CmdText(msg)) end
P.say = say
function P.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
P.InCombat = inCombat

local listeners = {}
function P.OnChange(fn) listeners[#listeners + 1] = fn end
function P.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

-- Names -------------------------------------------------------------------------------------------------------------------
-- Realm names are compared the way the game sends them in addon messages: no spaces, hyphens or apostrophes.
local function cleanRealm(r)
  r = str(r)
  if not r then return nil end
  r = r:gsub("[%s%-']", "")
  if r == "" then return nil end
  return r
end
function P.MyRealm()
  local ok, r = safeCall(GetNormalizedRealmName)
  r = ok and cleanRealm(r) or nil
  if not r then
    local ok2, r2 = safeCall(GetRealmName)
    r = ok2 and cleanRealm(r2) or nil
  end
  return r or "?"
end

-- "bob", "Bob-Area 52", "Bob-Azjol-Nerub" -> "Bob-Area52", "Bob-AzjolNerub". Character names never hold a hyphen,
-- so everything after the first one is the realm.
function P.FullName(name, realm)
  name = str(name)
  if not name then return nil end
  name = name:gsub("%s+", "")
  local n, r = name:match("^([^%-]+)%-(.+)$")
  if n then name, realm = n, r end
  if name == "" then return nil end
  name = name:sub(1, 1):upper() .. name:sub(2):lower()
  return name .. "-" .. (cleanRealm(realm) or P.MyRealm())
end

function P.SameName(a, b)
  a, b = str(a), str(b)
  if not a or not b then return false end
  return a:lower() == b:lower()
end

-- Display name: the realm only when it is not yours.
function P.Short(full)
  full = str(full)
  if not full then return "?" end
  local n, r = full:match("^([^%-]+)%-(.+)$")
  if n and P.SameName(r, P.MyRealm()) then return n end
  return full
end

function P.UnitFull(unit)
  local ok, n, r = safeCall(UnitName, unit)
  if not ok or hasSecret(n, r) then return nil end
  n = str(n)
  if not n or n == rawget(_G, "UNKNOWNOBJECT") or n == "Unknown" then return nil end
  return P.FullName(n, r)
end

local UNIT_TOKENS = { target = true, focus = true, mouseover = true, npc = true, player = true }
local function utf8len(s) return #(s:gsub("[\128-\191]", "")) end

-- A name typed by the player or a unit token -> "Name-Realm", or nil and the reason.
function P.ResolveName(input)
  input = str(input)
  if not input then return nil, "Give a player name (or target)." end
  input = input:match("^%s*(.-)%s*$")
  local lower = input:lower()
  if UNIT_TOKENS[lower] or lower:match("^party%d$") or lower:match("^raid%d%d?$") then
    local okE, exists = safeCall(UnitExists, lower)
    local okP, isPlayer = safeCall(UnitIsPlayer, lower)
    if not (okE and exists == true and okP and isPlayer == true) then return nil, "No player in " .. lower .. "." end
    local full = P.UnitFull(lower)
    if not full then return nil, "The game does not show that player's name right now." end
    return full
  end
  if input:match("^[^%-]*%s") then return nil, "\"" .. input .. "\" is not a character name." end
  local n, r = input:match("^([^%-]+)%-?(.*)$")
  if not n or n:find("[%d%p]") or (r ~= "" and r:find("[%d]") and not r:find("%a")) then
    return nil, "\"" .. input .. "\" is not a character name."
  end
  local len = utf8len(n)
  if len < 2 or len > 12 then return nil, "\"" .. input .. "\" is not a character name." end
  return P.FullName(n, r ~= "" and r or nil)
end

-- Group ---------------------------------------------------------------------------------------------------------------------
local function groupKind()
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end
P.groupKind = groupKind

local function instanceGroup()
  if not IsInGroup then return false end
  local ok, inst = pcall(IsInGroup, rawget(_G, "LE_PARTY_CATEGORY_INSTANCE") or 2)
  return ok and not isSecret(inst) and inst == true
end

-- The channel for group chat and addon messages: the instance group has its own.
function P.GroupChannel()
  if instanceGroup() then return "INSTANCE_CHAT" end
  return groupKind()
end

-- Full names of everyone in the group (you included). complete = false when the game did not name every member yet:
-- an incomplete roster is never used to decide that somebody left.
function P.ScanRoster()
  local roster, complete = {}, true
  local mine = P.UnitFull("player")
  if mine then roster[mine] = "player" else complete = false end
  local kind = groupKind()
  if kind then
    local n = num(GetNumGroupMembers and GetNumGroupMembers()) or 0
    -- raid1..raidN include you; in a party you are not a partyN unit, so party1..party(N-1)
    local last = (kind == "RAID") and n or (n - 1)
    for i = 1, last do
      local unit = (kind == "RAID") and ("raid" .. i) or ("party" .. i)
      local full = P.UnitFull(unit)
      if full then roster[full] = roster[full] or unit else complete = false end
    end
  end
  session.roster, session.rosterComplete = roster, complete
  return roster, complete
end

function P.InGroup(full)
  if not full then return false end
  for name in pairs(session.roster) do if P.SameName(name, full) then return true end end
  return false
end

local function rosterList()
  local out = {}
  for name in pairs(session.roster) do out[#out + 1] = name end
  table.sort(out)
  return out
end

-- Durations and the tooltip line ------------------------------------------------------------------------------------------------
P.TRADE_FALLBACK = "You may trade this item with players that were also eligible to loot this item for the next %s."

-- "1 hour 52 min", "1 hr 5 mins", "45 min", "30 sec", "1h 20m" -> seconds; nil when no unit can be read.
function P.ParseDuration(text)
  text = str(text)
  if not text then return nil end
  local t = text:lower()
  local h = tonumber(t:match("(%d+)%s*hours?") or t:match("(%d+)%s*hrs?") or t:match("(%d+)%s*h%f[%A]"))
  local m = tonumber(t:match("(%d+)%s*minutes?") or t:match("(%d+)%s*mins?") or t:match("(%d+)%s*m%f[%A]"))
  local s = tonumber(t:match("(%d+)%s*seconds?") or t:match("(%d+)%s*secs?") or t:match("(%d+)%s*s%f[%A]"))
  local numbers = select(2, t:gsub("%d+", ""))
  local units = (h and 1 or 0) + (m and 1 or 0) + (s and 1 or 0)
  if units < numbers then
    -- another language ("1 Std. 20 Min."): two numbers are hours and minutes, anything else stays unknown.
    -- One unit that was read tells the pair apart: "5 Min. 30 Sek." is minutes and seconds, not 5 hours.
    local a, b = t:match("^%D*(%d+)%D+(%d+)%D*$")
    if not a or units > 1 then return nil end
    a, b = tonumber(a), tonumber(b)
    local first = t:find("%d")
    if m then
      local at = t:find("%d+%s*minutes?") or t:find("%d+%s*mins?") or t:find("%d+%s*m%f[%A]")
      if at == first then return a * 60 + b end
    elseif s then
      local at = t:find("%d+%s*seconds?") or t:find("%d+%s*secs?") or t:find("%d+%s*s%f[%A]")
      if at == first then return nil end
      return a * 60 + b
    end
    return a * 3600 + b * 60
  end
  if units == 0 then return nil end
  return (h or 0) * 3600 + (m or 0) * 60 + (s or 0)
end

function P.FormatLeft(sec)
  sec = num(sec)
  if not sec then return "time unknown" end
  if sec <= 0 then return "ended" end
  if sec < 60 then return "<1m" end
  local h = math.floor(sec / 3600)
  local m = math.floor((sec % 3600) / 60)
  if h > 0 then return string.format("%dh %02dm", h, m) end
  return string.format("%dm", m)
end

local tradePattern
local function escape(s) return (s:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")) end
function P.TradePattern()
  if tradePattern then return tradePattern end
  local fmt = rawget(_G, "BIND_TRADE_TIME_REMAINING")
  if type(fmt) ~= "string" or isSecret(fmt) or not fmt:find("%%s") then fmt = P.TRADE_FALLBACK end
  local p = escape(fmt):gsub("%%s", "(.+)")
  tradePattern = "^" .. p .. "$"
  return tradePattern
end

-- Tooltip lines of one item -> true, seconds (nil if the time cannot be read) when the trade line is there;
-- false when the tooltip was read and has no such line; nil when it could not be read (loading, secret, empty).
function P.ParseTradeLines(lines)
  if type(lines) ~= "table" or #lines == 0 then return nil end
  local first = lines[1]
  if not str(first) then return nil end
  -- an item whose data is not loaded yet shows only "Retrieving item information": that is not "no trade line"
  local loading = rawget(_G, "RETRIEVING_ITEM_INFO")
  if type(loading) ~= "string" or isSecret(loading) then loading = "Retrieving item information" end
  if first == loading then return nil end
  local pat = P.TradePattern()
  for i = 2, #lines do
    local t = lines[i]
    if isSecret(t) then return nil end
    if type(t) == "string" then
      local rest = t:match(pat)
      if rest then return true, P.ParseDuration(rest) end
    end
  end
  return false
end

local scanTip
local function legacyLines(bag, slot)
  if not scanTip then
    local ok, tip = pcall(CreateFrame, "GameTooltip", "PasswiseScanTip", nil, "GameTooltipTemplate")
    if not ok or not tip then return nil end
    scanTip = tip
  end
  if not scanTip.SetOwner or not scanTip.SetBagItem then return nil end
  scanTip:SetOwner(UIParent, "ANCHOR_NONE")
  scanTip:ClearLines()
  scanTip:SetBagItem(bag, slot)
  local out = {}
  local n = num(scanTip.NumLines and scanTip:NumLines()) or 0
  for i = 1, n do
    local fs = _G["PasswiseScanTipTextLeft" .. i]
    out[i] = fs and fs.GetText and fs:GetText() or ""
  end
  scanTip:Hide()
  return out
end

function P.ItemLines(bag, slot)
  if C_TooltipInfo and C_TooltipInfo.GetBagItem then
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bag, slot)
    if not ok or type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local out = {}
    for i, ln in ipairs(data.lines) do out[i] = type(ln) == "table" and ln.leftText or nil end
    return out
  end
  return legacyLines(bag, slot)
end

-- Bags ---------------------------------------------------------------------------------------------------------------------------
local function numSlots(bag)
  local f = (C_Container and C_Container.GetContainerNumSlots) or rawget(_G, "GetContainerNumSlots")
  local ok, n = safeCall(f, bag)
  return ok and num(n) or 0
end

-- link, locked, quality, present (an item is there even if its link is not loaded yet)
function P.SlotInfo(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if not ok or type(info) ~= "table" then return nil, false, nil, false end
    return str(info.hyperlink), info.isLocked == true, num(info.quality), true
  end
  local f = rawget(_G, "GetContainerItemInfo")
  local ok, icon, _, locked, quality, _, _, link, _, _, id = safeCall(f, bag, slot)
  if not ok or not (icon or link or id) then return nil, false, nil, false end
  return str(link), locked == true, num(quality), true
end

function P.Bags()
  local out = {}
  local n = num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  for b = 0, n do out[#out + 1] = b end
  if n < 5 and numSlots(5) > 0 then out[#out + 1] = 5 end -- reagent bag on newer clients
  return out
end

local function itemID(link) return tonumber((link or ""):match("item:(%d+)")) end
local function itemName(link) return (link or ""):match("%[(.-)%]") or link or "?" end
P.ItemID, P.ItemName = itemID, itemName

-- The same item, whatever the link says about the viewer: fields 10 and 11 of an item string are your level and
-- specialization, so every link in your bags changes when you level up. Those two are blanked; the rest must match.
local keyCache, keyCount = {}, 0
function P.LinkKey(link)
  if type(link) ~= "string" or isSecret(link) then return nil end
  local k = keyCache[link]
  if k then return k end
  local s = link:match("|H(item:[^|]+)|h") or link:match("^(item:[^|]+)$")
  if not s then k = link
  else
    local f, i = {}, 0
    for part in (s .. ":"):gmatch("([^:]*):") do i = i + 1; f[i] = (i == 10 or i == 11) and "" or part end
    while #f > 0 and f[#f] == "" do f[#f] = nil end
    k = table.concat(f, ":")
  end
  if keyCount >= 500 then keyCache, keyCount = {}, 0 end
  keyCache[link], keyCount = k, keyCount + 1
  return k
end
local linkKey = P.LinkKey
local function sameItem(a, b) local ka = linkKey(a); return ka ~= nil and ka == linkKey(b) end
P.SameItem = sameItem

-- Links of everything you wear (to tell "equipped" from "gone").
function P.EquippedLinks()
  local out = {}
  for s = 1, 19 do
    local ok, l = safeCall(GetInventoryItemLink, "player", s)
    local k = ok and linkKey(str(l)) or nil
    if k then out[k] = (out[k] or 0) + 1 end
  end
  return out
end

-- Records ------------------------------------------------------------------------------------------------------------------------
local OPEN = { open = true, away = true }
P.STATE_TEXT = { open = "in your bags", away = "not in your bags", handed = "handed over", bound = "trade window closed",
  ended = "trade window ran out", equipped = "equipped (trade window closed)" }

function P.Records()
  local out = {}
  for _, r in pairs(me and me.items or {}) do out[#out + 1] = r end
  table.sort(out, function(a, b)
    local ea, eb = a.expires or math.huge, b.expires or math.huge
    if ea ~= eb then return ea < eb end
    return a.key < b.key
  end)
  return out
end

function P.Get(key) return me and me.items[key] end
function P.Left(rec, now)
  if not rec or not rec.expires then return nil end
  return rec.expires - (now or stamp())
end

-- The latest a window can end: its expiry, or (time unknown) the longest window counted from when it was looted or
-- first seen. A record whose time could never be read must still end some day.
function P.Limit(rec)
  if not rec then return nil end
  if rec.expires then return rec.expires end
  local from = rec.looted or rec.first
  return from and (from + P.MAX_WINDOW) or nil
end

local function close(rec, state, extra)
  rec.state = state
  rec.closed = stamp()
  for k, v in pairs(extra or {}) do rec[k] = v end
  me.items[rec.key] = nil
  table.insert(me.history, 1, rec)
  while #me.history > P.MAX_HISTORY do table.remove(me.history) end
  if rec.offered then P.QueueOfferSend() end
  return rec
end
P.Close = close

local function lootContext(link)
  local id = itemID(link)
  local now = stamp()
  for i, c in ipairs(session.recent) do
    if not c.used and (sameItem(c.link, link) or (id and c.id == id)) and now - c.t <= P.CONTEXT_WINDOW then
      c.used = true
      table.remove(session.recent, i)
      return c
    end
  end
end

local function newRecord(f, now)
  me.seq = (me.seq or 0) + 1
  local rec = { key = "p" .. me.seq, link = f.link, id = itemID(f.link), first = now, state = "open", bag = f.bag, slot = f.slot,
    expires = f.rem and (now + f.rem) or nil, seen = now }
  local ctx = lootContext(f.link)
  if ctx then
    rec.looted, rec.zone, rec.boss, rec.how = ctx.t, ctx.zone, ctx.boss, ctx.how
    rec.eligible, rec.from = ctx.roster, "loot"
    local rolls = ctx.id and session.rolls[ctx.id]
    if rolls then rec.rolls = {}; for i, r in ipairs(rolls) do rec.rolls[i] = { who = r.who, kind = r.kind, roll = r.roll } end end
  else
    rec.zone = P.ZoneName()
    if groupKind() then rec.eligible, rec.from = rosterList(), "seen" end
  end
  me.items[rec.key] = rec
  return rec
end

-- Scanning --------------------------------------------------------------------------------------------------------------------
-- Reads every bag slot, finds the items with the trade line, and settles every record. Never in combat.
-- Returns a summary table, or nil and why.
local function readBags(full)
  local found, plain, complete = {}, {}, true
  local cache = session.slotCache
  local unreadable = 0
  for _, bag in ipairs(P.Bags()) do
    for slot = 1, numSlots(bag) do
      local link, _, quality, present = P.SlotInfo(bag, slot)
      local ck = bag .. ":" .. slot
      if present and not link then
        complete = false
      elseif link and quality ~= 0 then
        local c = cache[ck]
        local k = linkKey(link)
        if not full and c and c.link == link and c.plain then
          plain[k] = (plain[k] or 0) + 1
        else
          local has, rem = P.ParseTradeLines(P.ItemLines(bag, slot))
          if has == true then
            found[#found + 1] = { bag = bag, slot = slot, link = link, rem = rem }
            cache[ck] = { link = link }
          elseif has == false then
            plain[k] = (plain[k] or 0) + 1
            cache[ck] = { link = link, plain = true }
          else
            complete = false
            unreadable = unreadable + 1
            cache[ck] = nil
          end
        end
      else
        cache[ck] = nil
      end
    end
  end
  return found, plain, complete, unreadable
end

function P.Scan(full)
  if not me then return nil, "not loaded" end
  if inCombat() then session.dirty = true; return nil, "combat" end
  session.dirty = false
  local now = stamp()
  local found, plain, complete, unreadable = readBags(full)
  if not full then
    -- A tracked item may hide behind a slot remembered as "no trade line" (identical items swapped places):
    -- when a record's item is missing but a plain copy is in the bags, read those copies again before deciding
    -- (only those: a record that stays away must not cost a tooltip read of every bag slot on each bag update).
    local need, have, missing = {}, {}, nil
    for _, r in pairs(me.items) do local k = linkKey(r.link); if k then need[k] = (need[k] or 0) + 1 end end
    for _, x in ipairs(found) do local k = linkKey(x.link); have[k] = (have[k] or 0) + 1 end
    for k, n in pairs(need) do
      if n > (have[k] or 0) and (plain[k] or 0) > 0 then missing = missing or {}; missing[k] = true end
    end
    if missing then
      for ck, c in pairs(session.slotCache) do
        if c.plain and missing[linkKey(c.link)] then session.slotCache[ck] = nil end
      end
      found, plain, complete, unreadable = readBags(false)
    end
  end
  local result = P.Settle(found, plain, complete, now)
  result.unreadable = unreadable
  P.EnsureTicker()
  P.Changed("scan")
  return result
end

local function closeness(rec, f, now)
  if not rec.expires or not f.rem then return 0 end
  return math.abs(rec.expires - (now + f.rem))
end

-- found: items with the trade line; plain: link -> count of the same items without it.
function P.Settle(found, plain, complete, now)
  local recs = {}
  for _, r in pairs(me.items) do recs[#recs + 1] = r end
  table.sort(recs, function(a, b) return a.key < b.key end)
  local taken, usedF = {}, {}
  local function assign(r, f)
    taken[r], usedF[f] = true, true
    r.bag, r.slot, r.seen, r.link = f.bag, f.slot, now, f.link
    if r.state ~= "open" then r.state = "open"; r.awaySince = nil end
    if f.rem then
      local e = now + f.rem
      -- the tooltip shows whole minutes: keep the earlier estimate unless it is clearly off
      if not r.expires or math.abs(r.expires - e) > 90 then r.expires = e end
    end
  end
  -- 1) same slot and link
  for _, f in ipairs(found) do
    for _, r in ipairs(recs) do
      if not taken[r] and sameItem(r.link, f.link) and r.bag == f.bag and r.slot == f.slot and closeness(r, f, now) <= P.MATCH_SLACK then
        assign(r, f); break
      end
    end
  end
  -- 2) same link, closest expiry
  for _, f in ipairs(found) do
    if not usedF[f] then
      local best, bestD
      for _, r in ipairs(recs) do
        if not taken[r] and sameItem(r.link, f.link) then
          local d = closeness(r, f, now)
          if d <= P.MATCH_SLACK and (not bestD or d < bestD) then best, bestD = r, d end
        end
      end
      if best then assign(best, f) end
    end
  end
  local created = 0
  for _, f in ipairs(found) do
    if not usedF[f] then newRecord(f, now); created = created + 1 end
  end
  -- 3) records not seen as tradeable: proof first, never a guess
  local equipped = P.EquippedLinks()
  local prevPlain, prevEquip = session.plainPrev, session.equipPrev
  local unmatched, settled = 0, 0
  for _, r in ipairs(recs) do
    if not taken[r] then
      local k = linkKey(r.link) or ""
      local handoff = P.TakeHandoff(r, now)
      local limit = P.Limit(r)
      if handoff then
        local extra = { to = handoff.target }
        close(r, "handed", extra); settled = settled + 1
      elseif prevEquip and (equipped[k] or 0) > (prevEquip[k] or 0) then
        close(r, "equipped"); settled = settled + 1
      elseif prevPlain and (plain[k] or 0) > (prevPlain[k] or 0) then
        local early = r.expires and now < r.expires - 120
        close(r, "bound", { early = early or nil }); settled = settled + 1
      elseif limit and now >= limit then
        close(r, (plain[k] or 0) > 0 and "bound" or "ended"); settled = settled + 1
      elseif complete then
        if r.state ~= "away" then r.state = "away"; r.awaySince = now end
        unmatched = unmatched + 1
      end
    end
  end
  if complete then
    session.plainPrev = plain
    session.equipPrev = equipped
  end
  return { found = #found, created = created, settled = settled, unmatched = unmatched, complete = complete }
end

local pendingScan
function P.RequestScan(delay)
  if pendingScan then return end
  pendingScan = true
  local function run()
    pendingScan = nil
    if inCombat() then session.dirty = true; return end
    P.Scan()
  end
  if C_Timer and C_Timer.After then C_Timer.After(delay or P.SCAN_DELAY, run) else run() end
end

-- Loot and roll lines ------------------------------------------------------------------------------------------------------------
P.MESSAGES = {
  LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d.",
  LOOT_ITEM_SELF = "You receive loot: %s.",
  LOOT_ITEM_PUSHED_SELF = "You receive item: %s.",
  LOOT_ROLL_YOU_WON = "You won: %s",
  LOOT_ROLL_WON = "%s won: %s",
  LOOT_ROLL_ROLLED_NEED = "Need Roll - %d for %s by %s",
  LOOT_ROLL_ROLLED_GREED = "Greed Roll - %d for %s by %s",
  LOOT_ROLL_NEED_SELF = "You have selected Need for: %s",
  LOOT_ROLL_GREED_SELF = "You have selected Greed for: %s",
  LOOT_ROLL_NEED = "%s has selected Need for: %s",
  LOOT_ROLL_GREED = "%s has selected Greed for: %s",
}
P.MESSAGE_ORDER = {
  { "LOOT_ITEM_SELF_MULTIPLE", "receive", "item,n" },
  { "LOOT_ITEM_SELF", "receive", "item" },
  { "LOOT_ITEM_PUSHED_SELF", "receive", "item" },
  { "LOOT_ROLL_YOU_WON", "won", "item" },
  { "LOOT_ROLL_ROLLED_NEED", "need", "roll,item,who" },
  { "LOOT_ROLL_ROLLED_GREED", "greed", "roll,item,who" },
  { "LOOT_ROLL_NEED_SELF", "needsel", "item" },
  { "LOOT_ROLL_GREED_SELF", "greedsel", "item" },
  { "LOOT_ROLL_NEED", "needsel", "who,item" },
  { "LOOT_ROLL_GREED", "greedsel", "who,item" },
  { "LOOT_ROLL_WON", "otherwon", "who,item" },
}
local HISTORY = "^|HlootHistory:[^|]*|h.-|h:%s*"

function P.ToPattern(fmt)
  fmt = fmt:gsub(HISTORY, "")
  local order, n = {}, 0
  for pos in fmt:gmatch("%%(%d?)%$?[sd]") do n = n + 1; order[n] = tonumber(pos) or n end
  fmt = fmt:gsub("%%%d%$", "%%")
  local p = escape(fmt)
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$", order
end

local patterns
function P.BuildPatterns()
  patterns = {}
  for _, row in ipairs(P.MESSAGE_ORDER) do
    local fmt = rawget(_G, row[1])
    if type(fmt) ~= "string" or isSecret(fmt) then fmt = P.MESSAGES[row[1]] end
    local pat, order = P.ToPattern(fmt)
    local fields = {}
    for w in row[3]:gmatch("[^,]+") do fields[#fields + 1] = w end
    patterns[#patterns + 1] = { pat = pat, order = order, kind = row[2], fields = fields }
  end
end

-- One loot line -> { kind, item, who, roll } or nil. Lines longer than any real loot line are ignored.
function P.ParseLoot(msg)
  if not patterns then P.BuildPatterns() end
  if type(msg) ~= "string" or isSecret(msg) or #msg > 600 then return nil end
  msg = msg:gsub(HISTORY, "")
  for _, p in ipairs(patterns) do
    local cap = { msg:match(p.pat) }
    if cap[1] then
      local arg = {}
      for i, v in ipairs(cap) do arg[p.order[i] or i] = v end
      local out = { kind = p.kind }
      for i, field in ipairs(p.fields) do
        if field == "item" then out.item = arg[i]
        elseif field == "who" then out.who = arg[i]
        elseif field == "roll" then out.roll = tonumber(arg[i])
        elseif field == "n" then out.n = tonumber(arg[i]) end
      end
      if not out.item or not out.item:find("|Hitem:") then return nil end
      if out.who then out.who = P.FullName(out.who) end
      return out
    end
  end
end

function P.ZoneName()
  local inInst = false
  local ok, a = safeCall(IsInInstance)
  inInst = ok and a == true
  local zone
  if inInst then
    local ok2, n = safeCall(GetInstanceInfo)
    zone = ok2 and str(n) or nil
  end
  if not zone then
    local ok3, n = safeCall(GetRealZoneText)
    zone = ok3 and str(n) or nil
  end
  return zone
end

local function addRoll(id, who, kind, roll)
  local list = session.rolls[id]
  if not list then
    list = {}
    session.rolls[id] = list
    session.rollOrder[#session.rollOrder + 1] = id
    while #session.rollOrder > P.MAX_ROLL_ITEMS do
      session.rolls[table.remove(session.rollOrder, 1)] = nil
    end
  end
  for _, r in ipairs(list) do
    if P.SameName(r.who, who) then
      if roll then r.roll = roll end
      if kind == "need" or kind == "greed" then r.kind = kind end
      return r
    end
  end
  if #list >= P.MAX_ROLLS then return nil end
  local r = { who = who, kind = kind, roll = roll }
  list[#list + 1] = r
  return r
end
P.AddRoll = addRoll

function P.OnLoot(msg)
  if not me then return end
  if isSecret(msg) then session.hidden = (session.hidden or 0) + 1; return end
  local m = P.ParseLoot(msg)
  if not m then return nil end
  local id = itemID(m.item)
  local mine = P.UnitFull("player")
  local now = stamp()
  if m.kind == "receive" then
    local boss = session.lastBoss and now - session.lastBoss.t <= P.BOSS_WINDOW and session.lastBoss.name or nil
    local won = id and session.wonAt[id] and now - session.wonAt[id] <= 120
    if won then session.wonAt[id] = nil end
    local ctx = { link = m.item, id = id, t = now, zone = P.ZoneName(), boss = boss, how = won and "roll" or nil }
    if groupKind() then
      P.ScanRoster()
      ctx.roster = rosterList()
    end
    table.insert(session.recent, 1, ctx)
    while #session.recent > P.MAX_RECENT do table.remove(session.recent) end
    P.RequestScan()
  elseif m.kind == "won" then
    if id then session.wonAt[id] = now end
  elseif id and (m.kind == "need" or m.kind == "greed") then
    addRoll(id, m.who or mine, m.kind, m.roll)
  elseif id and (m.kind == "needsel" or m.kind == "greedsel") then
    addRoll(id, m.who or mine, m.kind == "needsel" and "need" or "greed", nil)
  end
  return m
end

function P.OnBossKill(name)
  name = str(name)
  if name then session.lastBoss = { name = name, t = stamp() } end
end

-- Promises, offers, requests ----------------------------------------------------------------------------------------------------
local function openRecord(key)
  local rec = P.Get(key)
  if not rec then return nil, "That item is no longer tracked." end
  if not OPEN[rec.state] then return nil, "That item's trade window is over." end
  return rec
end

-- A refused promise leaves the old one as it was.
function P.Promise(key, who)
  local rec, why = openRecord(key)
  if not rec then return false, why end
  local full, err = P.ResolveName(who)
  if not full then return false, err end
  if P.SameName(full, P.UnitFull("player")) then return false, "You cannot promise an item to yourself." end
  rec.promise = { to = full, t = stamp() }
  rec.warned = nil
  P.Changed("promise")
  return true, full
end

function P.Unpromise(key)
  local rec = P.Get(key)
  if not rec or not rec.promise then return false, "That item is not promised." end
  rec.promise, rec.warned = nil, nil
  P.Changed("promise")
  return true
end

function P.SetOffered(key, on)
  local rec, why = openRecord(key)
  if not rec then return false, why end
  rec.offered = on and true or nil
  if not on then rec.requests = nil end
  P.QueueOfferSend()
  P.Changed("offer")
  return true
end

function P.Offered()
  local out = {}
  for _, r in ipairs(P.Records()) do
    if r.offered and r.state == "open" and r.id then out[#out + 1] = r end
  end
  return out
end

-- Addon messages -------------------------------------------------------------------------------------------------------------------
-- Returns true when the game accepted the message (12.x returns an Enum.SendAddonMessageResult code).
local function sendAddon(msg, channel, target)
  local f = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or rawget(_G, "SendAddonMessage")
  if type(f) ~= "function" or not channel then return false, "no channel" end
  local ok, res = pcall(f, P.PREFIX, msg, channel, target)
  if not ok then return false, "error" end
  if res == nil or res == true then return true end
  if res == false then return false, "refused" end
  if type(res) == "number" and not isSecret(res) then
    local codes = Enum and Enum.SendAddonMessageResult
    local success = (type(codes) == "table" and num(codes.Success)) or 0
    if res == success then return true end
    return false, "code " .. res
  end
  return true
end
P.SendAddon = sendAddon

function P.OfferMessage()
  local parts, now = {}, stamp()
  for _, r in ipairs(P.Offered()) do
    if #parts >= P.MAX_OFFER_ITEMS then break end
    local left = P.Left(r, now)
    local mins = left and math.max(0, math.min(240, math.floor(left / 60))) or 0
    parts[#parts + 1] = r.id .. ":" .. mins
  end
  return "O" .. P.PROTO .. ":" .. table.concat(parts, ";")
end

local offerTimer
function P.QueueOfferSend()
  if offerTimer then return end
  offerTimer = true
  local function run()
    offerTimer = nil
    P.SendOffers()
  end
  if C_Timer and C_Timer.After then C_Timer.After(2, run) else run() end
end

function P.SendOffers(force)
  if not me or P.Paused() or not db.opts.share then return false end
  local channel = P.GroupChannel()
  if not channel then return false end
  local msg = P.OfferMessage()
  if not force and msg == session.lastOfferMsg and clockNow() - session.lastOffer < 60 then return false end
  local ok = sendAddon(msg, channel)
  if ok then session.lastOfferMsg, session.lastOffer = msg, clockNow() end
  return ok
end

function P.Query()
  if not me or P.Paused() or not db.opts.share then return false end
  local channel = P.GroupChannel()
  if not channel then return false end
  local t = clockNow()
  if t - session.lastQuery < P.QUERY_GAP then return false end
  session.lastQuery = t
  return (sendAddon("Q" .. P.PROTO, channel))
end

-- Ask a holder for an item they offered. Only on a click; the holder sees it in their list, nothing happens by itself.
function P.Ask(holder, id)
  if P.Paused() then return false, "paused - /pw on to resume" end
  if not db.opts.share then return false, "Group sharing is off (/pw share on)." end
  local channel = P.GroupChannel()
  if not channel then return false, "You are not in a group." end
  local o = session.offers[holder]
  local hit
  for _, it in ipairs(o and o.items or {}) do if it.id == id then hit = it end end
  if not hit then return false, "That offer is gone." end
  local k = holder .. "|" .. id
  local t = clockNow()
  if session.asked[k] and t - session.asked[k] < P.ASK_GAP then return false, "You asked a moment ago." end
  local ok, why = sendAddon("A" .. P.PROTO .. ":" .. holder .. ":" .. id, channel)
  if not ok then return false, "The game did not send the request (" .. tostring(why) .. ")." end
  session.asked[k] = t
  P.Changed("ask")
  return true
end

local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

-- Parses an offer list; nil when malformed. Bounded: at most MAX_OFFER_ITEMS entries, sane numbers only.
function P.ParseOffer(body)
  if type(body) ~= "string" or #body > P.MAX_MSG then return nil end
  local items = {}
  if body == "" then return items end
  for part in body:gmatch("[^;]+") do
    if #items >= P.MAX_OFFER_ITEMS then break end
    local id, mins = part:match("^(%d%d?%d?%d?%d?%d?%d?):(%d%d?%d?)$")
    id, mins = tonumber(id), tonumber(mins)
    if not id or id < 1 or not mins or mins > 240 then return nil end
    items[#items + 1] = { id = id, mins = mins }
  end
  return items
end

function P.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= P.PREFIX or not me then return end
  if hasSecret(prefix, msg, channel, sender) or type(msg) ~= "string" or #msg > P.MAX_MSG then return end
  if not GROUP_CHANNELS[channel] or P.Paused() or not db.opts.share then return end
  local who = P.FullName(sender)
  if not who or P.SameName(who, P.UnitFull("player")) then return end
  if not P.InGroup(who) then P.ScanRoster() end
  if not P.InGroup(who) then return end
  local kind, proto, body = msg:match("^(%a)(%d):?(.*)$")
  if not kind or proto ~= P.PROTO then return end
  if kind == "Q" then
    local t = clockNow()
    if t - session.lastSend < P.SEND_GAP or #P.Offered() == 0 then return end
    session.lastSend = t
    P.SendOffers(true)
  elseif kind == "O" then
    local items = P.ParseOffer(body)
    if not items then return end
    local now = stamp()
    if #items == 0 then session.offers[who] = nil
    else
      local holders = 0
      for _ in pairs(session.offers) do holders = holders + 1 end
      if not session.offers[who] and holders >= P.MAX_HOLDERS then return end
      local list = {}
      for _, it in ipairs(items) do
        list[#list + 1] = { id = it.id, expires = now + it.mins * 60 }
        P.WantItem(it.id)
      end
      session.offers[who] = { t = now, items = list }
      P.EnsureTicker()
    end
    P.Changed("offers")
  elseif kind == "A" then
    -- "A1:<holder>:<id>": the holder named must be you, the item one you offered
    local holder, id = body:match("^([^:]+):(%d+)$")
    id = tonumber(id)
    if not holder or not id or not P.SameName(P.FullName(holder), P.UnitFull("player")) then return end
    for _, r in ipairs(P.Offered()) do
      if r.id == id then
        r.requests = r.requests or {}
        local count, known = 0, false
        for name in pairs(r.requests) do count = count + 1; if P.SameName(name, who) then known = true end end
        if not known and count >= P.MAX_REQUESTS then return end
        r.requests[who] = stamp()
        if not known then P.Notice(P.Short(who) .. " asks for " .. (r.link or "an item") .. ".", r.key, "ask") end
        P.Changed("requests")
        return
      end
    end
  end
end

-- Item names for other players' offers (item IDs only travel): ask the client to load them.
function P.WantItem(id)
  local getInfo = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
  local ok, name = safeCall(getInfo, id)
  if ok and str(name) then return true end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  session.waitingItems[id] = true
  return false
end

function P.ItemLabel(id)
  local getInfo = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
  local ok, name, link = safeCall(getInfo, id)
  if ok and str(link) then return link end
  if ok and str(name) then return "[" .. name .. "]" end
  return "item #" .. tostring(id) .. " (loading)"
end

function P.OnItemInfo(id)
  id = num(id)
  if id and session.waitingItems[id] then
    session.waitingItems[id] = nil
    P.Changed("iteminfo")
  end
end

function P.PruneOffers(now)
  now = now or stamp()
  for who, o in pairs(session.offers) do
    for i = #o.items, 1, -1 do if o.items[i].expires <= now then table.remove(o.items, i) end end
    if #o.items == 0 or (session.rosterComplete and not P.InGroup(who)) then session.offers[who] = nil end
  end
end

-- Chat (only on a click) --------------------------------------------------------------------------------------------------------------
function P.ChatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if type(f) ~= "function" then return false end
  local ok, locked = pcall(f)
  return ok and not isSecret(locked) and locked == true
end

local function sendChat(msg, channel, target)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or rawget(_G, "SendChatMessage")
  if type(f) ~= "function" then return false end
  return (pcall(f, msg, channel, nil, target)) == true
end
P.SendChat = sendChat

-- Cuts to max bytes without splitting a UTF-8 letter or an item link.
function P.Cut(s, max)
  max = max or P.MAX_MSG
  if #s <= max then return s end
  local cut = max
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  local piece = s:sub(1, cut)
  local lastLink
  for pos in piece:gmatch("()|c%x%x%x%x%x%x%x%x|H") do lastLink = pos end
  if lastLink and not piece:find("|h|r", lastLink, true) then piece = piece:sub(1, lastLink - 1) end
  local lastBare
  for pos in piece:gmatch("()|H") do lastBare = pos end
  if lastBare and not piece:find("|h", lastBare + 2, true) then piece = piece:sub(1, lastBare - 1) end
  return (piece:gsub("%s+$", ""))
end

function P.RemindText(rec)
  local left = P.Left(rec)
  local timeText = left and (" for about " .. P.FormatLeft(left) .. " more") or ""
  local msg = "[Passwise] I have " .. (rec.link or "your item") .. " for you, tradeable" .. timeText .. ". Open a trade with me when you can."
  if #msg > P.MAX_MSG then msg = "[Passwise] I have " .. (rec.link or "your item") .. " for you. Open a trade with me." end
  return P.Cut(msg)
end

-- Whisper the promised player. A click only; during chat lockdown a local note instead.
function P.Remind(key)
  if P.Paused() then return false, "paused - /pw on to resume" end
  if inCombat() then return false, "after combat: Passwise sends nothing during a fight." end
  local rec, why = openRecord(key)
  if not rec then return false, why end
  if not rec.promise then return false, "Promise the item to someone first." end
  if P.ChatLocked() then return false, "Chat is locked by the game right now; nothing was sent. Try again in a moment." end
  local msg = P.RemindText(rec)
  if not sendChat(msg, "WHISPER", rec.promise.to) then return false, "The game did not accept the whisper; nothing was sent." end
  rec.reminded = stamp()
  return true, msg
end

function P.AnnounceText()
  local now = stamp()
  local pieces = {}
  for _, r in ipairs(P.Offered()) do
    local left = P.Left(r, now)
    pieces[#pieces + 1] = (r.link or "?") .. (left and (" " .. P.FormatLeft(left)) or "")
  end
  if #pieces == 0 then return nil end
  local head = "[Passwise] Up for trade, ask me: "
  local msg = head
  local n = 0
  for _, piece in ipairs(pieces) do
    local add = (n > 0 and ", " or "") .. piece
    if #msg + #add > P.MAX_MSG then break end
    msg, n = msg .. add, n + 1
  end
  if n == 0 then return nil end
  if n < #pieces then
    local more = string.format(" (+%d)", #pieces - n)
    if #msg + #more <= P.MAX_MSG then msg = msg .. more end
  end
  return msg
end

-- Post the offered items to party/raid (instance chat in an instance group). A click only.
function P.Announce()
  if P.Paused() then return false, "paused - /pw on to resume" end
  if inCombat() then return false, "after combat: Passwise posts nothing during a fight." end
  local channel = P.GroupChannel()
  if not channel then return false, "You are not in a group." end
  local msg = P.AnnounceText()
  if not msg then return false, "Nothing is offered. Mark an item with Offer first." end
  if P.ChatLocked() then return false, "Chat is locked by the game right now; nothing was posted. Try again in a moment." end
  if not sendChat(msg, channel) then return false, "The game did not accept the message; nothing was posted." end
  return true, msg
end

-- Trade window ------------------------------------------------------------------------------------------------------------------
local function tradeLinks()
  local out = {}
  for i = 1, 6 do
    local ok, l = safeCall(GetTradePlayerItemLink, i)
    out[i] = ok and str(l) or nil
  end
  return out
end

function P.OnTradeShow()
  local target = P.UnitFull("NPC")
  session.trade = { target = target, items = {}, open = true, t = stamp() }
  if not P.Paused() and not inCombat() and P.ShowTradePanel and db.opts.trade then P.ShowTradePanel() end
  P.Changed("trade")
end

function P.OnTradeItems()
  local tr = session.trade
  if not tr or not tr.open then return end
  tr.items = tradeLinks()
  P.Changed("tradeitems")
end

local function completeTrade(tr)
  if not tr or tr.done then return end
  tr.done, tr.doneT = true, stamp()
  local h = { target = tr.target, items = {}, t = tr.doneT, start = tr.t }
  for i = 1, 6 do if tr.items[i] then h.items[#h.items + 1] = tr.items[i] end end
  table.insert(session.handoffs, 1, h)
  while #session.handoffs > 5 do table.remove(session.handoffs) end
  P.RequestScan(1)
end

function P.OnTradeClosed()
  local tr = session.trade
  if tr then tr.open = false; tr.closedT = stamp() end
  session.pendingPut = nil
  if P.HideTradePanel then P.HideTradePanel() end
  P.Changed("trade")
end

local function tradeCompleteText()
  local s = rawget(_G, "ERR_TRADE_COMPLETE")
  if type(s) == "string" and not isSecret(s) then return s end
  return "Trade complete."
end

-- "Trade complete." may come before or after the trade window closes: both orders count.
function P.OnInfoMessage(...)
  local want = tradeCompleteText()
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if type(v) == "string" and not isSecret(v) and v == want then
      local tr = session.trade
      if tr and (tr.open or (tr.closedT and stamp() - tr.closedT <= P.TRADE_LINGER)) then completeTrade(tr) end
      return true
    end
  end
  return false
end

-- A completed trade that carried this record's item (each copy counts once). Only a record that was in your bags
-- when that trade opened can have left in it: one already "not in your bags" before (in the bank, say) never counts.
function P.TakeHandoff(rec, now)
  if type(rec) ~= "table" then return nil end
  for _, h in ipairs(session.handoffs) do
    local wasHere = rec.state == "open" or (rec.awaySince and h.start and rec.awaySince >= h.start)
    if now - h.t <= P.HANDOFF_WINDOW and wasHere then
      for i, l in ipairs(h.items) do
        if sameItem(l, rec.link) then table.remove(h.items, i); return h end
      end
    end
  end
end

-- Items for the trade partner: promised to them first, then the ones they were in your group for, then the rest.
function P.TradeCandidates(target)
  local inTrade = {}
  local tr = session.trade
  for i = 1, 6 do local k = tr and linkKey(tr.items[i]); if k then inTrade[k] = (inTrade[k] or 0) + 1 end end
  local out = {}
  for _, r in ipairs(P.Records()) do
    if r.state == "open" then
      local k = linkKey(r.link) or ""
      if (inTrade[k] or 0) > 0 then inTrade[k] = inTrade[k] - 1
      else
        local rank, why = 3, "may not be eligible"
        if target and r.promise and P.SameName(r.promise.to, target) then rank, why = 1, "promised"
        elseif target and r.requests and r.requests[target] then rank, why = 1, "asked for it"
        elseif target and r.eligible then
          for _, n in ipairs(r.eligible) do if P.SameName(n, target) then rank, why = 2, "was in your group"; break end end
        end
        if r.promise and target and not P.SameName(r.promise.to, target) then why = "promised to " .. P.Short(r.promise.to) end
        out[#out + 1] = { rec = r, rank = rank, why = why }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.rank ~= b.rank then return a.rank < b.rank end
    return (a.rec.expires or math.huge) < (b.rec.expires or math.huge)
  end)
  return out
end

-- Finds the record's exact item in your bags (its last slot first) and checks it is free to move. Every slot,
-- the remembered one too, must still show the trade line: an identical copy without it (bound) may sit there now.
-- Slots where another tracked copy of the same item was last seen are tried last.
function P.Locate(rec)
  local function check(bag, slot)
    local link, locked = P.SlotInfo(bag, slot)
    if not (link and sameItem(link, rec.link) and not locked) then return false end
    return (P.ParseTradeLines(P.ItemLines(bag, slot))) == true
  end
  if rec.bag and rec.slot and check(rec.bag, rec.slot) then return rec.bag, rec.slot end
  local others = {}
  for _, r in pairs(me.items) do
    if r ~= rec and r.bag and r.slot and sameItem(r.link, rec.link) then others[r.bag .. ":" .. r.slot] = true end
  end
  local later
  for _, bag in ipairs(P.Bags()) do
    for slot = 1, numSlots(bag) do
      if not (bag == rec.bag and slot == rec.slot) and check(bag, slot) then
        if not others[bag .. ":" .. slot] then return bag, slot end
        later = later or { bag, slot }
      end
    end
  end
  if later then return later[1], later[2] end
end

-- The cursor is known to be empty: CursorHasItem answered, and not "yes" (or a secret).
local function cursorEmpty()
  local ok, held = safeCall(CursorHasItem)
  return ok and not isSecret(held) and not held
end

-- A trade slot is free only when the game shows nothing in it (a link still loading is not "empty").
local function tradeSlotFree(i)
  local ok, l = safeCall(GetTradePlayerItemLink, i)
  if not ok or hasSecret(l) or (type(l) == "string" and l ~= "") then return false end
  local okI, name, tex = safeCall(GetTradePlayerItemInfo, i)
  if okI then
    if hasSecret(name, tex) then return false end
    if (type(name) == "string" and name ~= "") or (tex ~= nil and tex ~= 0 and tex ~= "") then return false end
  end
  return true
end

-- Puts one tracked item into the open trade. Only from a click, never in combat; checks the exact item first.
function P.PutInTrade(key)
  if inCombat() then return false, "Not during a fight." end
  local tr = session.trade
  if not tr or not tr.open then return false, "Open a trade first." end
  local rec, why = openRecord(key)
  if not rec or rec.state ~= "open" then return false, why or "That item is not in your bags." end
  -- the cursor must be known to be empty: picking up onto a held item would swap it into the bag slot
  if not cursorEmpty() then return false, "Your cursor is holding something." end
  local free
  for i = 1, 6 do if tradeSlotFree(i) then free = i; break end end
  if not free then return false, "The trade window is full." end
  local bag, slot = P.Locate(rec)
  if not bag then return false, "Could not find that exact item in your bags (it may be in the trade already)." end
  local pickup = (C_Container and C_Container.PickupContainerItem) or rawget(_G, "PickupContainerItem")
  -- from here on every refusal leaves the cursor empty (the item goes back to its own bag slot)
  local function fail(msg) safeCall(ClearCursor); return false, msg end
  if not (safeCall(pickup, bag, slot)) then return fail("The game did not pick the item up.") end
  local okH, held = safeCall(CursorHasItem)
  if not (okH and not isSecret(held) and held) then return fail("The game did not pick the item up.") end
  local okK, kind, _, cursorLink = safeCall(GetCursorInfo)
  if okK and not hasSecret(kind, cursorLink) and kind == "item" and type(cursorLink) == "string" and not isSecret(cursorLink) and not sameItem(cursorLink, rec.link) then
    return fail("The cursor picked up something else; nothing was put in.")
  end
  safeCall(ClickTradeButton, free)
  if not cursorEmpty() then
    return fail("The game did not accept it into the trade (the partner may not be eligible).")
  end
  rec.bag, rec.slot = bag, slot
  return true
end

-- Warnings ------------------------------------------------------------------------------------------------------------------------
-- Notices are shown out of combat and never while paused; in combat they wait.
function P.Notice(text, key, kind)
  if P.Paused() then return false end
  session.notices[#session.notices + 1] = { text = text, key = key, kind = kind, t = stamp() }
  while #session.notices > 10 do table.remove(session.notices, 1) end
  return P.FlushNotices()
end

function P.FlushNotices()
  if #session.notices == 0 then return false end
  if P.Paused() then session.notices = {}; return false end
  if inCombat() then return false end
  -- a notice about an item that left the list or its window meanwhile (handed, ran out) is dropped, not shown late
  local list = {}
  for _, n in ipairs(session.notices) do
    local r = n.key and P.Get(n.key)
    if not n.key or (r and r.state == "open") then list[#list + 1] = n end
  end
  session.notices = {}
  if #list == 0 then return false end
  if db.opts.sound and PlaySound then
    local kit = SOUNDKIT and (SOUNDKIT.UI_BNET_TOAST or SOUNDKIT.TELL_MESSAGE)
    pcall(PlaySound, kit or 3081)
  end
  if db.opts.auto and P.ShowCard then
    P.ShowCard(list)
  else
    for _, n in ipairs(list) do say(n.text) end
  end
  return true
end

-- Every half minute while items are tracked: warnings, the end of a window, other players' offers.
function P.Tick()
  if not me then return end
  local now = stamp()
  local anyOpen, rescan = false, false
  for _, r in ipairs(P.Records()) do
    local left = P.Left(r, now)
    local limit = P.Limit(r)
    if r.state == "away" and limit and now >= limit then
      close(r, "ended")
    elseif r.state == "open" then
      anyOpen = true
      if left and left <= -60 then rescan = true end
      local watched = r.promise or (r.offered and r.requests and next(r.requests))
      if watched and left and left > 0 then
        r.warned = r.warned or {}
        local warn = (db.opts.warn or 20) * 60
        local whoText = r.promise and (" promised to " .. P.Short(r.promise.to)) or " (asked for)"
        if left <= 300 and not r.warned[5] then
          r.warned[5], r.warned.main = true, true
          P.Notice(string.format("%s%s: only %s left to trade it.", r.link or "?", whoText, P.FormatLeft(left)), r.key, "warn")
        elseif left <= warn and not r.warned.main then
          r.warned.main = true
          P.Notice(string.format("%s%s: %s left to trade it.", r.link or "?", whoText, P.FormatLeft(left)), r.key, "warn")
        end
      end
    elseif r.state == "away" then
      anyOpen = true
    end
  end
  P.PruneOffers(now)
  if rescan then P.RequestScan() end
  if not anyOpen and not next(session.offers) then P.StopTicker() end
  P.Changed("tick")
end

local ticker
function P.EnsureTicker()
  if ticker or not (C_Timer and C_Timer.NewTicker) then return end
  local need = next(session.offers) ~= nil
  for _, r in pairs(me and me.items or {}) do if OPEN[r.state] then need = true; break end end
  if need then ticker = C_Timer.NewTicker(P.TICK, function() pcall(P.Tick) end) end
end
function P.StopTicker()
  if ticker and ticker.Cancel then ticker:Cancel() end
  ticker = nil
end
function P.HasTicker() return ticker ~= nil end

-- Group changes: leaving with promised items gets one line (out of combat); offers from people who left go.
function P.OnRoster()
  if not me then return end
  local was = session.grouped
  P.ScanRoster()
  local kind = groupKind()
  session.grouped = kind and true or false
  if was and not kind then
    session.offers, session.asked = {}, {}
    local promised = {}
    for _, r in ipairs(P.Records()) do if r.state == "open" and r.promise then promised[#promised + 1] = r end end
    if #promised > 0 then
      local r = promised[1]
      P.Notice(string.format("You left the group with %d promised item%s still in your bags, first %s for %s (%s left). Trading still works with eligible players.",
        #promised, #promised == 1 and "" or "s", r.link or "?", P.Short(r.promise.to), P.FormatLeft(P.Left(r))), r.key, "left")
    end
  elseif kind and not was then
    P.Query()
    if #P.Offered() > 0 then P.QueueOfferSend() end
  end
  if kind then P.PruneOffers() end
  P.Changed("group")
end

-- Equipping an item inside its trade window ends the window: say which promise that would break.
function P.OnEquipBindTradeable()
  if P.Paused() then return end
  local promised = {}
  for _, r in ipairs(P.Records()) do if r.state == "open" and r.promise then promised[#promised + 1] = r end end
  if #promised == 0 then return end
  local names = {}
  for i = 1, math.min(3, #promised) do names[#names + 1] = (promised[i].link or "?") .. " (for " .. P.Short(promised[i].promise.to) .. ")" end
  say("|cffff7060Equipping ends the trade window.|r Promised: " .. table.concat(names, ", ") .. (#promised > 3 and ", ..." or "") .. ".")
end

-- Text ------------------------------------------------------------------------------------------------------------------------------
local function when(t) return (date and t and date("%m-%d %H:%M", t)) or "" end
local function clockShort(t) return (date and t and date("%H:%M", t)) or "" end
P.When = when

function P.RecordLine(r, now)
  local parts = { r.link or "?" }
  if OPEN[r.state] then
    parts[#parts + 1] = P.FormatLeft(P.Left(r, now))
    if r.state == "away" then parts[#parts + 1] = "(not in your bags)" end
  end
  if r.promise then parts[#parts + 1] = "for " .. P.Short(r.promise.to) end
  if r.offered then parts[#parts + 1] = "offered" end
  local nreq = 0
  for _ in pairs(r.requests or {}) do nreq = nreq + 1 end
  if nreq > 0 then parts[#parts + 1] = nreq .. " asked" end
  return table.concat(parts, "  ")
end

function P.HistoryLine(r)
  local what = P.STATE_TEXT[r.state] or r.state or "?"
  if r.state == "handed" then
    what = "handed to " .. P.Short(r.to)
    if r.promise and not P.SameName(r.promise.to, r.to) then what = what .. " (was promised to " .. P.Short(r.promise.to) .. ")" end
  elseif r.state == "bound" then
    what = r.early and "trade window closed early (enchanted, socketed or kept)" or "trade window closed"
    if r.promise then what = what .. ", promised to " .. P.Short(r.promise.to) .. " but not traded" end
  elseif (r.state == "ended" or r.state == "equipped") and r.promise then
    what = what .. ", promised to " .. P.Short(r.promise.to) .. " but not traded"
  end
  local src = r.boss or r.zone
  return string.format("%s  %s: %s%s", when(r.closed), r.link or "?", what, src and (" (from " .. src .. ")") or "")
end

function P.Details(r)
  local out = {}
  if not r then return out end
  local now = stamp()
  out[#out + 1] = r.link or "?"
  if OPEN[r.state] then
    out[#out + 1] = "Trade window: " .. P.FormatLeft(P.Left(r, now)) .. " left" .. (r.expires and (", until " .. clockShort(r.expires)) or "") ..
      (r.state == "away" and " - not in your bags right now" or "")
  else
    out[#out + 1] = P.HistoryLine(r)
  end
  local src = {}
  if r.boss then src[#src + 1] = r.boss end
  if r.zone then src[#src + 1] = r.zone end
  out[#out + 1] = (r.looted and ("Looted " .. clockShort(r.looted)) or ("First seen " .. clockShort(r.first))) ..
    (#src > 0 and (" in " .. table.concat(src, ", ")) or "") .. (r.how == "roll" and ", won by roll" or "")
  if r.promise then out[#out + 1] = "Promised to " .. P.Short(r.promise.to) .. " at " .. clockShort(r.promise.t) end
  if r.rolls and #r.rolls > 0 then
    local rolls = {}
    for _, x in ipairs(r.rolls) do rolls[#rolls + 1] = P.Short(x.who) .. " " .. (x.kind or "?") .. (x.roll and (" " .. x.roll) or "") end
    out[#out + 1] = "Rolls: " .. table.concat(rolls, ", ")
  end
  local req = {}
  for name in pairs(r.requests or {}) do req[#req + 1] = P.Short(name) end
  table.sort(req)
  if #req > 0 then out[#out + 1] = "Asked for it: " .. table.concat(req, ", ") end
  if r.eligible and #r.eligible > 0 then
    local names = {}
    for _, n in ipairs(r.eligible) do
      if not P.SameName(n, P.UnitFull("player")) then names[#names + 1] = P.Short(n) end
    end
    if #names > 0 then
      out[#out + 1] = (r.from == "loot" and "In your group when it dropped: " or "In your group when first seen: ") .. table.concat(names, ", ")
    end
  end
  return out
end

function P.StatusLine()
  local open, away, promised = 0, 0, 0
  for _, r in pairs(me.items) do
    if r.state == "open" then open = open + 1 elseif r.state == "away" then away = away + 1 end
    if r.promise then promised = promised + 1 end
  end
  if open + away == 0 then return "No items in a loot trade window right now." end
  local soon
  for _, r in ipairs(P.Records()) do if r.state == "open" then soon = r; break end end
  local line = string.format("%d item%s in a trade window%s, %d promised.", open, open == 1 and "" or "s",
    away > 0 and string.format(" (+%d not in your bags)", away) or "", promised)
  if soon then line = line .. " Next to end: " .. (soon.link or "?") .. " in " .. P.FormatLeft(P.Left(soon)) .. "." end
  return line
end

-- Plain text for a dispute or your notes: open items and what happened to the rest.
function P.Report()
  local plain = function(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")) end
  local out = { "Passwise report - " .. ((date and date("%Y-%m-%d %H:%M")) or "") }
  local recs = P.Records()
  out[#out + 1] = #recs > 0 and "In a trade window now:" or "Nothing in a trade window now."
  for _, r in ipairs(recs) do out[#out + 1] = "  " .. plain(P.RecordLine(r)) end
  if #me.history > 0 then out[#out + 1] = "History (newest first):" end
  for _, r in ipairs(me.history) do out[#out + 1] = "  " .. plain(P.HistoryLine(r)) end
  out[#out + 1] = "Handed over = seen in a completed trade. Times are your computer's clock."
  return table.concat(out, "\n")
end

-- Init and slash ---------------------------------------------------------------------------------------------------------------------
P.DEFAULTS = { auto = true, sound = true, warn = 20, share = true, trade = true }

function P.Init()
  PasswiseDB = type(PasswiseDB) == "table" and PasswiseDB or {}
  db = PasswiseDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(P.DEFAULTS) do if type(db.opts[k]) ~= type(v) then db.opts[k] = v end end
  if type(db.opts.warn) ~= "number" or db.opts.warn < 5 or db.opts.warn > 110 then db.opts.warn = 20 end
  PasswiseCharDB = type(PasswiseCharDB) == "table" and PasswiseCharDB or {}
  me = PasswiseCharDB
  me.items = type(me.items) == "table" and me.items or {}
  me.history = type(me.history) == "table" and me.history or {}
  me.seq = num(me.seq) or 0
  -- drop broken entries from older or damaged files, and fields of the wrong type (a text expiry would break sorting)
  local function cleanRec(r)
    for _, f in ipairs({ "expires", "first", "looted", "seen", "closed", "awaySince", "reminded", "bag", "slot", "id" }) do
      if r[f] ~= nil and type(r[f]) ~= "number" then r[f] = nil end
    end
    if type(r.promise) ~= "table" or type(r.promise.to) ~= "string" then r.promise = nil
    elseif type(r.promise.t) ~= "number" then r.promise.t = nil end
    for _, f in ipairs({ "requests", "eligible", "rolls", "warned" }) do
      if r[f] ~= nil and type(r[f]) ~= "table" then r[f] = nil end
    end
    for _, f in ipairs({ "zone", "boss", "to", "how", "from" }) do
      if r[f] ~= nil and type(r[f]) ~= "string" then r[f] = nil end
    end
    -- list entries end up in text: wrong types out, and as many as the game ever makes
    if r.rolls then
      local clean = {}
      for _, x in ipairs(r.rolls) do
        if type(x) == "table" and type(x.who) == "string" and #clean < P.MAX_ROLLS then
          clean[#clean + 1] = { who = x.who, kind = (x.kind == "need" or x.kind == "greed") and x.kind or nil,
            roll = type(x.roll) == "number" and x.roll or nil }
        end
      end
      r.rolls = clean
    end
    if r.eligible then
      local clean = {}
      for _, n in ipairs(r.eligible) do if type(n) == "string" and #clean < P.MAX_HOLDERS then clean[#clean + 1] = n end end
      r.eligible = clean
    end
    if r.requests then
      local clean, n = {}, 0
      for name, t in pairs(r.requests) do
        if type(name) == "string" and type(t) == "number" and n < P.MAX_REQUESTS then clean[name] = t; n = n + 1 end
      end
      r.requests = next(clean) and clean or nil
    end
  end
  local kept = 0
  for k, r in pairs(me.items) do
    if type(r) ~= "table" or type(r.link) ~= "string" or r.key ~= k or not OPEN[r.state] or kept >= P.MAX_ITEMS then
      me.items[k] = nil
    else
      cleanRec(r); kept = kept + 1
    end
  end
  for i = #me.history, 1, -1 do
    local r = me.history[i]
    if type(r) ~= "table" or type(r.link) ~= "string" or type(r.state) ~= "string" then table.remove(me.history, i)
    else cleanRec(r) end
  end
  while #me.history > P.MAX_HISTORY do table.remove(me.history) end
  P.db, P.me = db, me
  session.notices, session.recent, session.handoffs = {}, {}, {}
  -- bag slots and the "before" counts are learned again from a fresh scan
  session.slotCache, session.plainPrev, session.equipPrev = {}, nil, nil
  P.BuildPatterns()
end

function P.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.notices = {}
    if P.HideAll then P.HideAll() end
    say("paused on this character: nothing shows or plays by itself and nothing is sent (items are still tracked quietly). /pw on to resume.")
  else
    say("on.")
    if groupKind() then P.Query() end
  end
  P.Changed("paused")
end

P.HELP = {
  "/pw - open the window (your tradeable items, the group's offers, history)",
  "/pw list - items in a trade window, numbered     /pw status - one line",
  "/pw promise <n> <name|target> - promise item n to a player     /pw unpromise <n>",
  "/pw offer <n> [off] - offer item n to the group (members with Passwise see it and can ask)",
  "/pw remind <n> - whisper the player item n is promised to     /pw announce - post your offered items to the group",
  "/pw report - everything as text to copy     /pw scan - look through your bags now",
  "/pw warn <minutes> - warn this long before a promised item's window ends (now " .. "%d" .. ")",
  "/pw auto on|off - the reminder card (off: chat lines)   /pw sound on|off   /pw trade on|off - the panel beside the trade window",
  "/pw share on|off - offers and requests with other Passwise users in your group",
  "/pw off | on - pause or resume on this character   /pw clear - delete this character's history",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

local function help()
  for _, l in ipairs(P.HELP) do say((l:gsub("%%d", tostring(db.opts.warn)))) end
end

-- "/pw list" numbers the items; later commands use the same numbering (the exact item, not a position that moved).
function P.List()
  session.listKeys = {}
  local recs = P.Records()
  if #recs == 0 then say("No items in a loot trade window right now."); return 0 end
  for i, r in ipairs(recs) do
    session.listKeys[i] = r.key
    say(string.format("%d. %s", i, P.RecordLine(r)))
  end
  return #recs
end

function P.KeyFor(n)
  n = tonumber(n)
  if not n then return nil, "Give the item's number from /pw list." end
  local key = session.listKeys[n]
  if not key then return nil, "No item " .. n .. " - /pw list first." end
  local rec = P.Get(key)
  if not rec or not OPEN[rec.state] then return nil, "Item " .. n .. " has changed since /pw list - list again." end
  return key
end

function P.Slash(input)
  if not me then return end
  local cmd, rest = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  rest = rest or ""
  local lrest = rest:lower()
  if cmd == "off" or cmd == "pause" then P.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then P.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then help()
  elseif cmd == "" and P.Paused() then say("paused - /pw on to resume")
  elseif cmd == "" or cmd == "show" then
    if P.Toggle then P.Toggle() else say(P.StatusLine()) end
  elseif cmd == "status" then say(P.StatusLine())
  elseif cmd == "list" then P.List()
  elseif cmd == "scan" then
    local r, why = P.Scan(true)
    if r then say(P.StatusLine()) else say(why == "combat" and "after combat." or tostring(why)) end
  elseif cmd == "report" then
    if P.ShowReport then P.ShowReport() else say(P.Report()) end
  elseif cmd == "promise" then
    local n, who = rest:match("^(%d+)%s+(.+)$")
    if not n then say("Usage: /pw promise <n> <name|target> (numbers from /pw list)."); return end
    local key, why = P.KeyFor(n)
    if not key then say(why); return end
    local ok, res = P.Promise(key, who)
    say(ok and ("Promised " .. (P.Get(key).link or "?") .. " to " .. P.Short(res) .. ".") or res)
  elseif cmd == "unpromise" then
    local key, why = P.KeyFor(rest)
    if not key then say(why); return end
    local ok, res = P.Unpromise(key)
    say(ok and "Promise removed." or res)
  elseif cmd == "offer" then
    local n, flag = rest:match("^(%d+)%s*(%a*)$")
    local key, why = P.KeyFor(n)
    if not key then say(why); return end
    local on = (flag or ""):lower() ~= "off"
    local ok, res = P.SetOffered(key, on)
    say(ok and ((on and "Offered: " or "No longer offered: ") .. (P.Get(key).link or "?") .. ".") or res)
  elseif cmd == "remind" then
    local key, why = P.KeyFor(rest)
    if not key then say(why); return end
    local ok, res = P.Remind(key)
    say(ok and "Whisper sent." or res)
  elseif cmd == "announce" then
    local ok, res = P.Announce()
    if not ok then say(res) end
  elseif cmd == "warn" then
    local m = tonumber(rest)
    if not m or m < 5 or m > 110 then say("Give minutes between 5 and 110 (now " .. db.opts.warn .. ").") return end
    db.opts.warn = math.floor(m)
    say("warning " .. db.opts.warn .. " minutes before a promised item's trade window ends.")
  elseif cmd == "auto" or cmd == "sound" or cmd == "share" or cmd == "trade" then
    db.opts[cmd] = onOff(lrest, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "share" and not db.opts.share then session.offers = {} end
    P.Changed("opts")
  elseif cmd == "clear" then
    local n = #me.history
    me.history = {}
    say(string.format("deleted %d history entr%s.", n, n == 1 and "y" or "ies"))
    P.Changed("clear")
  else
    help()
  end
end

-- Is a slash command free (not used by the game or another addon)?
function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= P.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "PASSWISE" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Events --------------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
P.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "CHAT_MSG_LOOT",
  "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ENCOUNTER_END", "BOSS_KILL", "TRADE_SHOW",
  "TRADE_CLOSED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE", "CHAT_MSG_ADDON",
  "EQUIP_BIND_TRADEABLE_CONFIRM", "GET_ITEM_INFO_RECEIVED" }) do
  f:RegisterEvent(e)
end

function P.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Passwise" then return end
    P.Init()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, P.PREFIX) end
    -- /passwise always; the short /pw only when no other addon (or the game) uses it
    SLASH_PASSWISE1 = "/passwise"
    if P.SlashFree("/pw") then SLASH_PASSWISE2 = "/pw"; P.CMD = "/pw" else SLASH_PASSWISE2 = nil; P.CMD = "/passwise" end
    SlashCmdList.PASSWISE = P.Slash
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
    P.ScanRoster()
    session.grouped = groupKind() and true or false
    P.RequestScan(3)
  elseif event == "BAG_UPDATE_DELAYED" then P.RequestScan()
  elseif event == "CHAT_MSG_LOOT" then P.OnLoot((...))
  elseif event == "GROUP_ROSTER_UPDATE" then P.OnRoster()
  elseif event == "PLAYER_REGEN_DISABLED" then
    session.combat = true
    if P.HideForCombat then P.HideForCombat() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    session.combat = false
    if session.dirty then P.RequestScan() end
    P.FlushNotices()
  elseif event == "ENCOUNTER_END" then
    local _, name, _, _, success = ...
    if num(success) == 1 or success == true then P.OnBossKill(name) end
  elseif event == "BOSS_KILL" then
    local _, name = ...
    P.OnBossKill(name)
  elseif event == "TRADE_SHOW" then P.OnTradeShow()
  elseif event == "TRADE_CLOSED" then P.OnTradeClosed()
  elseif event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_ACCEPT_UPDATE" then P.OnTradeItems()
  elseif event == "UI_INFO_MESSAGE" then P.OnInfoMessage(...)
  elseif event == "CHAT_MSG_ADDON" then P.OnAddonMessage(...)
  elseif event == "EQUIP_BIND_TRADEABLE_CONFIRM" then P.OnEquipBindTradeable()
  elseif event == "GET_ITEM_INFO_RECEIVED" then P.OnItemInfo((...))
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(P.OnEvent, ...)
  if not ok and P.debug then say("error: " .. tostring(err)) end
end)
