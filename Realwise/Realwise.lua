-- Realwise: which dungeon bosses still pay you a Tarnished Undermine Real today, on every character?
-- On Forever, level 55+ dungeon bosses drop the Real once per boss per day for each character (an instance reset does
-- not refresh it), the Reals sit in the currency tab with a carry cap, and Pix Xizzix in Booty Bay sells pre-raid belts,
-- rings, cloaks, trinkets and relics for them. The game shows none of the daily state.
-- * Learns from your own loot which bosses pay Reals and how many (nothing is shipped as fact).
-- * Today: per dungeon, which known bosses have paid you and which still will, sorted by Reals left; the daily reset.
-- * Cap: how many Reals a dungeon would waste at your balance.
-- * Characters: balance, cap, Reals taken today and still open, goal progress for every character.
-- * Goals: items read from the vendor's own price list; how many Reals you still need and, with enough history, days.
-- Read-only: loot window slot info, the currency balance, the merchant's price list. Nothing is looted, bought, clicked,
-- sent or automated, and no combat data is read.
Realwise = {}
local R = Realwise
R.VERSION = "0.1.0"
R.REAL_NAME = "Tarnished Undermine Real"
R.REAL_ITEM_ID = 226404        -- Wowhead's item for the Real; used only to ask the client for the localized name
R.MAX_BOSSES = 200
R.MAX_SHOP = 200
R.MAX_CHARS = 60
R.MAX_DAYS = 30                -- daily totals kept per character
R.MAX_GOALS = 10
R.MAX_PAID = 150
R.MAX_NAME = 80
R.MAX_AMOUNT = 50              -- one boss paying more than this is not believed
R.MAX_BALANCE = 1000000
R.PACE_DAYS = 14               -- finished days used for the pace
R.MIN_SAMPLES = 3              -- fewer days than this: "not enough data"
R.ENTER_DELAY = 2              -- seconds after zoning into a dungeon before its line
R.MERCHANT_DELAY = 0.3
R.SCAN_GAP = 10                -- seconds between two searches of the currency list

-- Guide estimates of a full clear (player reports, ConquestCapped, Dec 2026), keyed by the classic instance ID.
-- Shown only as "players report about N"; what Realwise has seen itself always comes first.
R.GUIDE = { [230] = 10, [229] = 12, [429] = 11, [289] = 13, [329] = 14 }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
R.isSecret, R.str, R.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
R.call = call
local function api(ns, name) return (type(ns) == "table" and ns[name]) or rawget(_G, name) end

local db, me
local session = { combat = false, loot = nil, merchantOpen = false, baseline = false, lastScan = nil, token = 0,
  lastInst = nil, loginAt = nil, surprise = 0 }
R.session = session

local function clockNow() return (GetTime and num(GetTime())) or 0 end
local function wallNow() return (time and num(time())) or 0 end
R.WallNow = wallNow
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd8b040Realwise:|r " .. msg) end end
R.say = say
function R.Paused() return me ~= nil and me.paused == true end
-- The combat flag is updated by the events first; InCombatLockdown covers a login in combat.
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and InCombatLockdown()) and true or false
end
R.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
R.plural = plural
local function reals(n) return plural(n, "Real") end
R.Reals = reals
local function clip(s, n) s = str(s); if not s then return nil end; if #s > n then s = s:sub(1, n) end; return s end

function R.Duration(sec)
  sec = num(sec)
  if not sec or sec < 0 then return "?" end
  sec = math.floor(sec)
  local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
  if d > 0 then return d .. "d " .. h .. "h" end
  if h > 0 then return h .. "h " .. m .. "m" end
  return math.max(m, 1) .. "m"
end

function R.Clock(t)
  t = num(t)
  if not t or not date then return "?" end
  local ok, s = pcall(date, "%H:%M", t)
  return (ok and str(s)) or "?"
end

-- Daily reset ------------------------------------------------------------------------------------------------------
-- When the next daily reset happens, as a wall-clock time, and whether the client said so (exact) or it is assumed.
function R.ResetAt(now)
  now = now or wallNow()
  local s = num(call(api(C_DateAndTime, "GetSecondsUntilDailyReset")))
  -- 0 at the reset second itself means the reset is happening now: the next one is a day away
  if s and s >= 0 and s < 1 then s = 86400 end
  if not s or s <= 0 or s > 2 * 86400 then s = num(call(rawget(_G, "GetQuestResetTime"))) end
  if s and s >= 0 and s < 1 then s = 86400 end
  if s and s > 0 and s <= 2 * 86400 then return now + math.floor(s), true end
  -- no client data: the next UTC midnight (said as an assumption wherever it matters)
  return (math.floor(now / 86400) + 1) * 86400, false
end

-- A day is named by its reset time, rounded so that the same day always gets the same key.
function R.DayKey(resetAt) resetAt = num(resetAt); if not resetAt then return nil end; return math.floor(resetAt / 600 + 0.5) * 600 end

function R.IsPaidNow(entry, now)
  if type(entry) ~= "table" then return false end
  local r = num(entry.reset)
  return r ~= nil and (now or wallNow()) < r
end

-- Names, characters -------------------------------------------------------------------------------------------------
local function myRealm()
  local r = str(call(rawget(_G, "GetNormalizedRealmName"))) or str(call(rawget(_G, "GetRealmName"))) or "?"
  return (r:gsub("%s", ""))
end
function R.CharKey()
  local n, r = call(rawget(_G, "UnitFullName"), "player")
  n = str(n) or str(call(rawget(_G, "UnitName"), "player"))
  if not n then return nil end
  r = str(r) or myRealm()
  return n .. "-" .. (r:gsub("%s", ""))
end
function R.ShortName(key)
  key = str(key)
  if not key then return "?" end
  local mine = "-" .. myRealm()
  if key:sub(-#mine) == mine then return key:sub(1, #key - #mine) end
  return key
end

function R.Char(key, create)
  if not db then return nil end
  key = key or session.key
  if not key then return nil end
  local c = db.chars[key]
  if not c and create then
    c = { paid = {}, days = {}, goals = {} }
    db.chars[key] = c
  end
  return c
end

-- The Real: currency (the guides say so) or item (supported in case Forever keeps it in the bags) ---------------------
local function lower(s) s = str(s); return s and s:lower() or nil end
function R.RealNames()
  local out = { lower(R.REAL_NAME) }
  local loc = lower(call(api(C_Item, "GetItemNameByID"), R.REAL_ITEM_ID))
  if loc and loc ~= out[1] then out[#out + 1] = loc end
  local learned = db and db.cur and lower(db.cur.name)
  if learned and learned ~= out[1] and learned ~= out[2] then out[#out + 1] = learned end
  return out
end

-- Exact names first; the English "undermine real" part only as a last resort.
-- "exact", "loose" (only the English part matches) or nil.
function R.NameMatch(name)
  local n = lower(name)
  if not n then return nil end
  n = n:gsub("^%s+", ""):gsub("%s+$", "")
  for _, x in ipairs(R.RealNames()) do if n == x then return "exact" end end
  if n:find("undermine real", 1, true) ~= nil then return "loose" end
  return nil
end
function R.IsRealName(name) return R.NameMatch(name) ~= nil end

function R.ParseLink(link)
  local s = str(link)
  if not s then return nil end
  local cid = tonumber(s:match("currency:(%d+)") or "")
  if cid then return "currency", cid end
  local iid = tonumber(s:match("item:(%d+)") or "")
  if iid then return "item", iid end
  return nil
end
function R.NameFromLink(link)
  local s = str(link)
  if not s then return nil end
  local n = s:match("|h%[(.-)%]|h")
  if n and n ~= "" then return n end
end

-- Remember what the Real is. A manual ID ("/reals id 123") is never replaced by a guess.
function R.Learn(kind, id, name)
  if not db or not id or id <= 0 then return false end
  local cur = db.cur
  if cur.manual and (cur.kind ~= kind or cur.id ~= id) then return false end
  if cur.kind == kind and cur.id == id then
    if name and not cur.name then cur.name = clip(name, R.MAX_NAME) end
    return false
  end
  -- a looted token item can turn into the currency: an item guess never replaces a known currency
  if kind == "item" and cur.kind == "currency" and cur.id then return false end
  cur.kind, cur.id = kind, id
  cur.name = clip(name, R.MAX_NAME) or cur.name
  session.baseline = false   -- a new currency: the next balance read is a new starting point
  return true
end

-- Is this loot slot / cost the Real? Known ID first; a matching name teaches the ID.
function R.IsReal(link, name, currencyID)
  if not db then return false end
  local cur = db.cur
  local kind, id = R.ParseLink(link)
  local cid = num(currencyID)
  if cid and cid > 0 and not kind then kind, id = "currency", cid end
  if kind and cur.kind == kind and cur.id == id then return true end
  local nm = str(name) or R.NameFromLink(link)
  local m = nm and R.NameMatch(nm)
  if m == "exact" then
    if kind then R.Learn(kind, id, nm) end
    return true
  elseif m == "loose" then
    -- a name that only contains "Undermine Real" never overrides a known ID, and teaches one only when none is known
    if kind and cur.id then return false end
    if kind then R.Learn(kind, id, nm) end
    return true
  end
  if kind == "item" and id == R.REAL_ITEM_ID then R.Learn("item", id, nm); return true end
  return false
end

-- Look the currency up by name in the currency list (only what the list shows; best effort, never in combat).
function R.FindCurrency(force)
  if not db or (db.cur.id and not force) or inCombat() then return false end
  local now = clockNow()
  if not force and session.lastScan and now - session.lastScan < R.SCAN_GAP then return false end
  local size = num(call(api(C_CurrencyInfo, "GetCurrencyListSize")))
  if not size or size <= 0 then return false end   -- the list is not ready: try again on the next update
  session.lastScan = now
  -- the list only shows what is under open headers: open the closed ones for the search, close them again after
  local expand = api(C_CurrencyInfo, "ExpandCurrencyList")
  local opened, found = {}, { exact = nil, loose = nil }
  local i = 1
  while i <= math.min(size, 500) do
    local info = call(api(C_CurrencyInfo, "GetCurrencyListInfo"), i)
    if type(info) == "table" then
      if info.isHeader then
        if info.isHeaderExpanded == false and expand and #opened < 50 then
          call(expand, i, true)
          opened[#opened + 1] = i
          size = num(call(api(C_CurrencyInfo, "GetCurrencyListSize"))) or size
        end
      else
        local m = R.NameMatch(info.name)
        if m and not found[m] then
          local link = call(api(C_CurrencyInfo, "GetCurrencyListLink"), i)
          local kind, id = R.ParseLink(link)
          id = (kind == "currency" and id) or num(info.currencyID)
          if id then found[m] = { id = id, name = str(info.name) } end
        end
      end
    end
    i = i + 1
  end
  for k = #opened, 1, -1 do call(expand, opened[k], false) end
  local hit = found.exact or found.loose   -- an exact name wins wherever it is in the list
  if hit then return R.Learn("currency", hit.id, hit.name) end
  return false
end

function R.CurKey() return db and db.cur.id and (db.cur.kind .. ":" .. db.cur.id) or nil end

-- Balance and cap. nil = unknown (never 0).
function R.Balance()
  if not db then return nil end
  local cur = db.cur
  if cur.kind == "currency" and cur.id then
    local info = call(api(C_CurrencyInfo, "GetCurrencyInfo"), cur.id)
    if type(info) ~= "table" then return nil end
    local q = num(info.quantity)
    if not q or q < 0 or q > R.MAX_BALANCE then return nil end
    local cap = num(info.maxQuantity)
    if cap and cap <= 0 then cap = nil end
    local byEarned = info.useTotalEarnedForMaxQty
    if isSecret(byEarned) then cap = nil
    elseif cap and byEarned == true then
      -- the limit counts everything ever earned, not what you carry: the room left is limit - earned
      local earned = num(info.totalEarned)
      cap = (earned and earned >= 0) and (q + math.max(0, cap - earned)) or nil
    end
    if db.opts.cap then cap = db.opts.cap end
    if not cur.name then cur.name = clip(str(info.name), R.MAX_NAME) end
    return math.floor(q), cap and math.floor(cap) or nil
  elseif cur.kind == "item" and cur.id then
    local f = api(C_Item, "GetItemCount")
    local q = num(call(f, cur.id, true))
    if not q or q < 0 or q > R.MAX_BALANCE then return nil end
    return math.floor(q), db.opts.cap
  end
  return nil
end

-- Read the balance; once a starting point exists, a rise is counted as today's gain.
function R.ReadBalance()
  local c = R.Char(nil, true)
  if not c then return end
  local q, cap = R.Balance()
  if not q then return end
  local now = wallNow()
  if session.baseline and c.bal and q > c.bal then
    local day = R.DayKey((R.ResetAt(now)))
    c.days[day] = (c.days[day] or 0) + (q - c.bal)
  end
  c.bal, c.cap, c.at = q, cap, now
  session.baseline = true
  R.Changed("data")
end

-- Bosses ----------------------------------------------------------------------------------------------------------------
function R.NpcFromGUID(guid)
  local g = str(guid)
  if not g then return nil end
  local kind, rest1 = g:match("^(%a+)%-(.+)$")
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  local parts = {}
  for p in (rest1 .. "-"):gmatch("([^%-]*)%-") do parts[#parts + 1] = p end
  -- Creature-0-serverID-instanceID-zoneUID-npcID-spawnUID: npcID is the 5th field after the type
  local id = tonumber(parts[5] or "")
  if id and id > 0 then return math.floor(id) end
end

local UNITS = { "target", "mouseover", "focus", "boss1", "boss2", "boss3", "boss4", "boss5" }
function R.NameForGUID(guid)
  local g = str(guid)
  if not g then return nil end
  local n = str(call(rawget(_G, "UnitNameFromGUID"), g))
  if n then return n end
  for _, u in ipairs(UNITS) do
    local ug = call(rawget(_G, "UnitGUID"), u)
    if str(ug) and ug == g then
      n = str(call(rawget(_G, "UnitName"), u))
      if n then return n end
    end
  end
end

function R.InstanceHere()
  local name, itype, _, _, _, _, _, iid = call(rawget(_G, "GetInstanceInfo"))
  name, itype, iid = str(name), str(itype), num(iid)
  if not itype or itype == "none" then return nil end
  local key = iid and tostring(math.floor(iid)) or (name and ("n:" .. name))
  if not key then return nil end
  return key, name, iid and math.floor(iid) or nil
end

local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

-- A boss whose loot offered you a Real pays Reals: remember it account-wide.
function R.LearnBoss(npc, name, amount, instKey, instName, instID)
  if not db or not npc then return end
  local b = db.bosses[npc]
  if not b then
    if count(db.bosses) >= R.MAX_BOSSES then return end
    b = { amt = 0, seen = 0 }
    db.bosses[npc] = b
  end
  amount = num(amount)
  if amount and amount >= 1 and amount <= R.MAX_AMOUNT then b.amt = math.max(b.amt or 0, math.floor(amount)) end
  if (b.amt or 0) < 1 then b.amt = 1 end
  b.name = clip(name, R.MAX_NAME) or b.name
  b.seen = (b.seen or 0) + 1
  b.last = wallNow()
  if instKey then
    b.inst = instKey
    local i = db.insts[instKey] or {}
    i.name = clip(instName, R.MAX_NAME) or i.name
    i.id = instID or i.id
    db.insts[instKey] = i
  end
  local lvl = num(call(rawget(_G, "UnitLevel"), "player"))
  if lvl and lvl > 0 and (not db.minLevel or lvl < db.minLevel) then db.minLevel = math.floor(lvl) end
end

function R.MarkPaid(npc, amount, now)
  local c = R.Char(nil, true)
  if not c or not npc then return end
  now = now or wallNow()
  if R.IsPaidNow(c.paid[npc], now) then session.surprise = session.surprise + 1 end
  local reset, exact = R.ResetAt(now)
  c.paid[npc] = { at = now, reset = reset, amt = math.max(1, math.floor(num(amount) or 1)), exact = exact or nil }
end

-- Loot -------------------------------------------------------------------------------------------------------------------
-- Read every slot of the open loot window once. A Real slot remembers which boss(es) it came from.
function R.SnapshotLoot()
  local n = num(call(rawget(_G, "GetNumLootItems")))
  if not n or n <= 0 then return end
  local loot = session.loot or { slots = {} }
  session.loot = loot
  local instKey, instName, instID = R.InstanceHere()
  for slot = 1, math.min(n, 50) do
    if not loot.slots[slot] then
      local link = call(rawget(_G, "GetLootSlotLink"), slot)
      local _, name, qty, cid = call(rawget(_G, "GetLootSlotInfo"), slot)
      if R.IsReal(link, name, cid) then
        -- the balance before anything is taken: a later rise proves the Real went to you
        if loot.base == nil then loot.base = R.Balance() or false; loot.used = 0; loot.cur = R.CurKey() end
        local rec = { amount = math.max(1, math.floor(num(qty) or 1)), sources = {} }
        local src = { call(rawget(_G, "GetLootSourceInfo"), slot) }
        for k = 1, #src - 1, 2 do
          local npc = R.NpcFromGUID(src[k])
          local q = num(src[k + 1])
          if npc then
            rec.sources[#rec.sources + 1] = { npc = npc, guid = src[k], amount = (q and q >= 1) and math.floor(q) or rec.amount }
            R.LearnBoss(npc, R.NameForGUID(src[k]), (q and q >= 1) and q or rec.amount, instKey, instName, instID)
          end
        end
        loot.slots[slot] = rec
      end
    end
  end
  R.Changed("data")
end

R.CONFIRM_WINDOW = 10   -- seconds a cleared Real slot waits for the balance to rise

local function payRec(rec, now)
  rec.paid = true
  for _, s in ipairs(rec.sources) do R.MarkPaid(s.npc, s.amount, now) end
end

-- Cleared slots are paid only once your own balance has risen (in a group, another player taking the slot also
-- clears it). With the balance unknown, the cleared slot alone is trusted.
function R.ConfirmTaken()
  local loot = session.pending
  if not loot then return end
  if clockNow() > (loot.deadline or 0) then session.pending = nil; return end
  local q = R.Balance()
  if not q or not loot.base then return end
  -- the Real turned out to be something else meanwhile (item -> currency): the old balance says nothing, trust the slot
  local rise = (R.CurKey() ~= loot.cur) and math.huge or (q - loot.base - loot.used)
  local now, left, any = wallNow(), false, false
  for _, rec in ipairs(loot.order) do
    if not rec.paid then
      if rise > 0 then
        payRec(rec, now)
        local used = math.min(rise, rec.amount)
        loot.used, rise, any = loot.used + used, rise - used, true
      else
        left = true
      end
    end
  end
  if not left then session.pending = nil end
  if any then R.Changed("data") end
end

-- The slot is gone from your loot window. Only now (and with your balance up) is the boss marked as paid.
function R.OnSlotCleared(slot)
  local loot = session.loot
  slot = num(slot)
  if not loot or not slot then return end
  local rec = loot.slots[slot]
  if not rec or rec.taken then return end
  rec.taken = true
  if not loot.base then payRec(rec, wallNow()); R.Changed("data"); return end
  loot.order = loot.order or {}
  loot.order[#loot.order + 1] = rec
  loot.deadline = clockNow() + R.CONFIRM_WINDOW
  session.pending = loot
  R.ConfirmTaken()
end

-- Loot window closed: a Real still in a slot was left behind (often: at the cap). One line per corpse, if notes are on,
-- and only out of combat (said when the fight ends).
function R.OnLootClosed()
  local loot = session.loot
  session.loot = nil
  if not loot or not db then return end
  local left, names, guids = 0, {}, {}
  session.told = session.told or {}
  for _, rec in pairs(loot.slots) do
    if not rec.taken then
      local fresh = #rec.sources == 0
      for _, s in ipairs(rec.sources) do if not (s.guid and session.told[s.guid]) then fresh = true end end
      if fresh then
        left = left + rec.amount
        for _, s in ipairs(rec.sources) do
          local b = db.bosses[s.npc]
          names[#names + 1] = (b and b.name) or ("boss #" .. s.npc)
          if s.guid then guids[#guids + 1] = s.guid end
        end
      end
    end
  end
  if left == 0 or not db.opts.notify or R.Paused() then return end
  for _, g in ipairs(guids) do session.told[g] = true end
  local q, cap = R.Balance()
  local msg = "you left " .. reals(left) .. " in the loot" .. (#names > 0 and (" of " .. table.concat(names, ", ")) or "") .. "."
  if q and cap and q >= cap then msg = msg .. string.format(" You are at the cap (%d/%d): spend some at the vendor first.", q, cap) end
  if inCombat() then session.later = msg else say(msg) end
end

-- Vendor -----------------------------------------------------------------------------------------------------------------
function R.MerchantItem(i)
  local f = api(C_MerchantFrame, "GetItemInfo")
  local name
  if f then
    local info = call(f, i)
    if type(info) == "table" then name = str(info.name) end
  else
    name = str((call(rawget(_G, "GetMerchantItemInfo"), i)))
  end
  local link = call(rawget(_G, "GetMerchantItemLink"), i)
  local id = num(call(rawget(_G, "GetMerchantItemID"), i))
  if not id then local k, x = R.ParseLink(link); if k == "item" then id = x end end
  return id and math.floor(id) or nil, name or R.NameFromLink(link)
end

-- Read the vendor's price list. Items priced in Reals are remembered with their price; nothing is ever bought.
function R.ScanMerchant()
  if not db or not session.merchantOpen then return 0 end
  local n = num(call(rawget(_G, "GetMerchantNumItems")))
  if not n or n <= 0 then return 0 end
  local found = 0
  for i = 1, math.min(n, 300) do
    local costs = num(call(rawget(_G, "GetMerchantItemCostInfo"), i))
    if costs and costs > 0 then
      for c = 1, math.min(costs, 5) do
        local _, value, link, cname = call(rawget(_G, "GetMerchantItemCostItem"), i, c)
        value = num(value)
        if value and value >= 1 and value <= 100000 and R.IsReal(link, cname) then
          local id, name = R.MerchantItem(i)
          if id and name then
            local s = db.shop[id]
            if s or count(db.shop) < R.MAX_SHOP then
              s = s or {}
              if s.cost and s.cost ~= math.floor(value) then s.prev = s.cost end
              s.cost, s.name, s.at = math.floor(value), clip(name, R.MAX_NAME), wallNow()
              db.shop[id] = s
              found = found + 1
            end
          end
        end
      end
    end
  end
  if found > 0 then R.Changed("data") end
  return found
end

-- Views (pure: data in, rows out; the sample uses the same code) ------------------------------------------------------
-- Today for one character: per dungeon the known bosses, which paid, how many Reals are still open.
function R.TodayRows(data, key, now)
  local c = data.chars[key] or { paid = {} }
  local byInst, order = {}, {}
  for npc, b in pairs(data.bosses) do
    local ik = b.inst or "?"
    local row = byInst[ik]
    if not row then
      local inst = data.insts[ik] or {}
      row = { key = ik, name = inst.name or "Unknown place", id = inst.id, bosses = {}, open = 0, paid = 0, total = 0 }
      byInst[ik] = row
      order[#order + 1] = row
    end
    local p = c.paid and c.paid[npc]
    local paidNow = R.IsPaidNow(p, now)
    row.bosses[#row.bosses + 1] = { npc = npc, name = b.name or ("boss #" .. npc), amt = b.amt or 1, paidAt = paidNow and p.at or nil }
    row.total = row.total + (b.amt or 1)
    if paidNow then row.paid = row.paid + (b.amt or 1) else row.open = row.open + (b.amt or 1) end
  end
  for _, row in ipairs(order) do
    table.sort(row.bosses, function(a, b)
      if (a.paidAt ~= nil) ~= (b.paidAt ~= nil) then return a.paidAt == nil end
      if a.name ~= b.name then return a.name < b.name end
      return a.npc < b.npc
    end)
  end
  table.sort(order, function(a, b)
    if a.open ~= b.open then return a.open > b.open end
    return a.name < b.name
  end)
  return order
end

function R.KnownDailyMax(data)
  local n = 0
  for _, b in pairs(data.bosses) do n = n + (b.amt or 1) end
  return n
end

-- How many of these Reals would not fit under the cap. nil when the cap or the balance is unknown.
function R.Overflow(open, bal, cap)
  open, bal, cap = num(open), num(bal), num(cap)
  if not open or not bal or not cap then return nil end
  return math.max(0, open - math.max(0, cap - bal))
end

-- Reals gained today that no known boss explains (quests, crates, or loot taken while the addon could not see it).
function R.TodayGain(c, now)
  if not c or not c.days then return 0 end
  return c.days[R.DayKey((R.ResetAt(now)))] or 0
end

-- Average Reals per day over finished days with a gain. Fewer than R.MIN_SAMPLES days: nil.
function R.Pace(c, now)
  if not c or type(c.days) ~= "table" then return nil, 0 end
  local today = R.DayKey((R.ResetAt(now)))
  local keys = {}
  for k, v in pairs(c.days) do if k ~= today and k < today and v > 0 then keys[#keys + 1] = k end end
  table.sort(keys, function(a, b) return a > b end)
  local sum, n = 0, 0
  for i = 1, math.min(#keys, R.PACE_DAYS) do sum = sum + c.days[keys[i]]; n = n + 1 end
  if n < R.MIN_SAMPLES or sum <= 0 then return nil, n end
  return sum / n, n
end

-- Do you own this item (bags, bank or worn)? Only for the character you are playing.
function R.HaveItem(id)
  local n = num(call(api(C_Item, "GetItemCount"), id, true))
  if n and n > 0 then return true end
  return call(api(C_Item, "IsEquippedItem"), id) == true
end

-- Goals in order, each with the running total it needs. have(id) = true: already bought, it needs nothing.
function R.GoalRows(data, c, bal, have)
  local out, cum = {}, 0
  for _, id in ipairs(c and c.goals or {}) do
    local s = data.shop[id]
    local row = { id = id, name = (s and s.name) or ("item " .. id), cost = s and s.cost }
    if have and have(id) then row.have = true end
    if row.cost and not row.have then
      cum = cum + row.cost
      row.cum = cum
      if bal then row.need = math.max(0, cum - bal) end
    end
    out[#out + 1] = row
  end
  return out
end

function R.GoalLine(row, pace, cap)
  if row.have then return row.name .. ": you have it (/reals goal clear " .. row.name .. " drops the goal)." end
  if not row.cost then return row.name .. ": price unknown - visit the Undermine vendor once." end
  local line
  if row.need == nil then line = string.format("%s: %s (your balance is unknown)", row.name, reals(row.cost))
  elseif row.need == 0 then line = string.format("%s: %s - you can buy it now", row.name, reals(row.cost))
  else
    line = string.format("%s: %s - %d to go", row.name, reals(row.cost), row.need)
    if pace and pace > 0 then
      local d = math.ceil(row.need / pace)
      line = line .. string.format(" (about %s at your pace)", plural(d, "day"))
    end
  end
  -- an item you can never hold enough for comes first: buying in steps does not help there
  if cap and row.cost > cap then
    line = line .. string.format(" - costs more than the cap (%d)", cap)
  elseif cap and row.cum and row.cum > cap and row.cum ~= row.cost then
    line = line .. string.format(" - together with the goals above it is more than the cap (%d): buy in steps", cap)
  end
  return line
end

-- Every character: balance, today, open Reals among the bosses this account knows.
function R.CharRows(data, now)
  local rows = {}
  local max = R.KnownDailyMax(data)
  for key, c in pairs(data.chars) do
    local openKnown = 0
    for npc, b in pairs(data.bosses) do
      if not R.IsPaidNow(c.paid and c.paid[npc], now) then openKnown = openKnown + (b.amt or 1) end
    end
    local tooLow = data.minLevel and c.level and c.level < data.minLevel
    rows[#rows + 1] = { key = key, name = R.ShortName(key), class = c.class, level = c.level, bal = c.bal, cap = c.cap, at = c.at,
      today = R.TodayGain(c, now), open = max > 0 and openKnown or nil, tooLow = tooLow,
      goals = R.GoalRows(data, c, c.bal, key == session.key and data == db and R.HaveItem or nil),
      pace = (R.Pace(c, now)) }
  end
  table.sort(rows, function(a, b)
    if (a.key == session.key) ~= (b.key == session.key) then return a.key == session.key end
    if (a.open or -1) ~= (b.open or -1) then return (a.open or -1) > (b.open or -1) end
    return a.name < b.name
  end)
  return rows
end

-- Text -------------------------------------------------------------------------------------------------------------------
function R.BalanceText(bal, cap)
  if not bal then return "balance unknown" end
  if cap then return string.format("%d/%d", bal, cap) end
  return tostring(bal) .. " (cap unknown)"
end

function R.InstanceLine(row, bal, cap, now)
  local n = #row.bosses
  local openBosses = 0
  for _, b in ipairs(row.bosses) do if not b.paidAt then openBosses = openBosses + 1 end end
  if openBosses == 0 then
    if n == 1 then return row.name .. ": the one boss you know here has paid you today." end
    return string.format("%s: all %d bosses you know here have paid you today.", row.name, n)
  end
  local line = string.format("%s: %d of %s you know still %s you today (%s).", row.name, openBosses,
    plural(n, "boss", "bosses"), openBosses == 1 and "pays" or "pay", reals(row.open))
  local over = R.Overflow(row.open, bal, cap)
  if over and over > 0 then
    line = line .. string.format(" You have %d/%d: %d would be lost - spend some first.", bal, cap, over)
  end
  return line
end

function R.ResetText(now)
  now = now or wallNow()
  local r, exact = R.ResetAt(now)
  return "Daily reset in " .. R.Duration(r - now) .. (exact and "" or " (assumed: the client gave no reset time)")
end

-- The first lines of the day: balance, reset, open total, today's gain. Returns the lines and the dungeon rows.
function R.TodayHeader(data, key, now, bal, cap)
  local out = {}
  local rows = R.TodayRows(data, key, now)
  local c = data.chars[key]
  out[#out + 1] = string.format("Reals: %s. %s.", R.BalanceText(bal, cap), R.ResetText(now))
  if #rows == 0 then
    out[#out + 1] = "No boss has paid a Real yet while Realwise was on. Kill a level 55+ dungeon boss and loot it: Realwise learns it from then on."
    return out, rows
  end
  local open, max = 0, R.KnownDailyMax(data)
  for _, r in ipairs(rows) do open = open + r.open end
  out[#out + 1] = string.format("Still open today: %d of the %s the known bosses pay a day.", open, reals(max))
  local gained = R.TodayGain(c, now)
  if gained > 0 then out[#out + 1] = "Gained today: " .. reals(gained) .. "." end
  return out, rows
end

function R.TodayText(data, key, now, bal, cap)
  local out, rows = R.TodayHeader(data, key, now, bal, cap)
  for _, r in ipairs(rows) do
    local line = R.InstanceLine(r, bal, cap, now)
    if r.id and R.GUIDE[r.id] and r.total < R.GUIDE[r.id] then
      line = line .. string.format(" Players report about %d for a full clear; Realwise has seen %d.", R.GUIDE[r.id], r.total)
    end
    out[#out + 1] = line
  end
  return out
end

-- Settings, saved variables --------------------------------------------------------------------------------------------
local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
function R.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

R.DEFAULTS = { notify = true, tooltip = true }
local function posInt(v, max) return type(v) == "number" and v == v and v >= 1 and v <= (max or 1e12) and math.floor(v) or nil end
local function goodTime(v) return type(v) == "number" and v == v and v > 0 and v < 4e9 and v or nil end

function R.Init()
  RealwiseDB = type(RealwiseDB) == "table" and RealwiseDB or {}
  db = RealwiseDB
  -- options
  local o = type(db.opts) == "table" and db.opts or {}
  db.opts = {}
  for k, v in pairs(R.DEFAULTS) do
    if type(o[k]) == "boolean" then db.opts[k] = o[k] else db.opts[k] = v end
  end
  db.opts.cap = posInt(o.cap, R.MAX_BALANCE)
  -- what the Real is
  local cur = type(db.cur) == "table" and db.cur or {}
  db.cur = {}
  if (cur.kind == "currency" or cur.kind == "item") and posInt(cur.id) then
    db.cur.kind, db.cur.id = cur.kind, posInt(cur.id)
    db.cur.manual = cur.manual == true or nil
  end
  db.cur.name = type(cur.name) == "string" and clip(cur.name, R.MAX_NAME) or nil
  -- instances
  local insts = type(db.insts) == "table" and db.insts or {}
  db.insts = {}
  for k, v in pairs(insts) do
    if type(k) == "string" and #k <= 100 and type(v) == "table" then
      db.insts[k] = { name = type(v.name) == "string" and clip(v.name, R.MAX_NAME) or nil, id = posInt(v.id) }
    end
  end
  -- bosses
  local bosses = type(db.bosses) == "table" and db.bosses or {}
  db.bosses = {}
  local n = 0
  for k, v in pairs(bosses) do
    if n >= R.MAX_BOSSES then break end
    if posInt(k) == k and type(v) == "table" then
      db.bosses[k] = { name = type(v.name) == "string" and clip(v.name, R.MAX_NAME) or nil, amt = posInt(v.amt, R.MAX_AMOUNT) or 1,
        seen = posInt(v.seen) or 1, last = goodTime(v.last), inst = (type(v.inst) == "string" and db.insts[v.inst]) and v.inst or nil }
      n = n + 1
    end
  end
  -- vendor
  local shop = type(db.shop) == "table" and db.shop or {}
  db.shop = {}
  n = 0
  for k, v in pairs(shop) do
    if n >= R.MAX_SHOP then break end
    if posInt(k) == k and type(v) == "table" and posInt(v.cost, 100000) and type(v.name) == "string" then
      db.shop[k] = { name = clip(v.name, R.MAX_NAME), cost = posInt(v.cost, 100000), prev = posInt(v.prev, 100000), at = goodTime(v.at) }
      n = n + 1
    end
  end
  db.minLevel = posInt(db.minLevel, 100)
  -- characters
  local chars = type(db.chars) == "table" and db.chars or {}
  db.chars = {}
  n = 0
  local now = wallNow()
  -- over the limit, the characters seen longest ago go first (not whichever pairs() happens to list last)
  local order = {}
  for k, v in pairs(chars) do
    if type(k) == "string" and #k <= 100 and k:find("-", 1, true) and type(v) == "table" then order[#order + 1] = k end
  end
  local function seen(k) return goodTime(chars[k].at) or 0 end
  table.sort(order, function(a, b) if seen(a) ~= seen(b) then return seen(a) > seen(b) end return a < b end)
  for _, k in ipairs(order) do
    local v = chars[k]
    if n >= R.MAX_CHARS then break end
    do
      local c = { class = type(v.class) == "string" and v.class:match("^%u+$") and v.class or nil, level = posInt(v.level, 100),
        bal = (type(v.bal) == "number" and v.bal == v.bal and v.bal >= 0 and v.bal <= R.MAX_BALANCE) and math.floor(v.bal) or nil,
        cap = posInt(v.cap, R.MAX_BALANCE), at = goodTime(v.at), paid = {}, days = {}, goals = {} }
      local pn = 0
      for npc, p in pairs(type(v.paid) == "table" and v.paid or {}) do
        -- only entries still running (an old lockout says nothing any more)
        if pn < R.MAX_PAID and posInt(npc) == npc and type(p) == "table" and goodTime(p.reset) and p.reset > now then
          c.paid[npc] = { at = goodTime(p.at) or now, reset = p.reset, amt = posInt(p.amt, R.MAX_AMOUNT) or 1, exact = p.exact == true or nil }
          pn = pn + 1
        end
      end
      local dk = {}
      for d, x in pairs(type(v.days) == "table" and v.days or {}) do
        if goodTime(d) and type(x) == "number" and x == x and x > 0 and x <= R.MAX_BALANCE then dk[#dk + 1] = d end
      end
      table.sort(dk, function(a, b) return a > b end)
      for i = 1, math.min(#dk, R.MAX_DAYS) do c.days[dk[i]] = math.floor(v.days[dk[i]]) end
      local seenGoal = {}
      for _, id in ipairs(type(v.goals) == "table" and v.goals or {}) do
        if #c.goals >= R.MAX_GOALS then break end
        if posInt(id) == id and not seenGoal[id] then c.goals[#c.goals + 1] = id; seenGoal[id] = true end
      end
      db.chars[k] = c
      n = n + 1
    end
  end
  for k in pairs(db) do
    if k ~= "opts" and k ~= "cur" and k ~= "insts" and k ~= "bosses" and k ~= "shop" and k ~= "chars" and k ~= "minLevel" then db[k] = nil end
  end
  RealwiseCharDB = type(RealwiseCharDB) == "table" and RealwiseCharDB or {}
  me = RealwiseCharDB
  for k in pairs(me) do if k ~= "paused" then me[k] = nil end end
  if me.paused ~= true then me.paused = nil end
  R.db, R.me = db, me
end

function R.UpdateChar()
  session.key = session.key or R.CharKey()
  local c = R.Char(nil, true)
  if not c then return end
  local _, class = call(rawget(_G, "UnitClass"), "player")
  c.class = (str(class) and class:match("^%u+$")) and class or c.class
  local lvl = num(call(rawget(_G, "UnitLevel"), "player"))
  if lvl and lvl >= 1 and lvl <= 100 then c.level = math.floor(lvl) end
end

function R.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if R.HideAll then R.HideAll() end
    say("paused on this character: no window, tooltip lines or dungeon notes (Reals are still counted). /reals on to resume.")
  else
    say("on.")
  end
  R.Changed("paused")
end

function R.OnCombat(on)
  session.combat = on
  if not on then
    -- a loot note held back during the fight
    local msg = session.later
    session.later = nil
    if msg and db and db.opts.notify and not R.Paused() then say(msg) end
    R.Changed("combat")
  end
end

-- Entering a dungeon: one line about what is still open there. Never at login or reload, never in combat.
function R.OnZone(isLogin, isReload)
  if isLogin == true or isReload == true then session.lastInst = R.InstanceHere() or false; return end
  session.token = session.token + 1
  local token = session.token
  after(R.ENTER_DELAY, function()
    if token ~= session.token then return end
    R.EnterNote()
  end)
end

function R.EnterNote()
  local key = R.InstanceHere()
  local was = session.lastInst
  session.lastInst = key or false
  if not key or key == was or not db or R.Paused() or not db.opts.notify or inCombat() then return false end
  if session.loginAt and clockNow() - session.loginAt < 5 then return false end
  local rows = R.TodayRows(db, session.key, wallNow())
  for _, row in ipairs(rows) do
    if row.key == key then
      local bal, cap = R.Balance()
      say(R.InstanceLine(row, bal, cap, wallNow()))
      return true
    end
  end
  return false
end

-- Goals ------------------------------------------------------------------------------------------------------------------
-- An item from a link, an ID or a name in the vendor list. Exact names first, then the start of a name, then a part.
function R.ResolveItem(arg)
  arg = str(arg)
  if not arg then return nil end
  local kind, id = R.ParseLink(arg)
  if kind == "item" then return id end
  local n = tonumber(arg:match("^%s*(%d+)%s*$") or "")
  if n then return math.floor(n) end
  local q = arg:lower():gsub("^%s+", ""):gsub("%s+$", "")
  local exact, prefix, part = {}, {}, {}
  for sid, s in pairs(db.shop) do
    local nm = s.name:lower()
    if nm == q then exact[#exact + 1] = sid
    elseif nm:sub(1, #q) == q then prefix[#prefix + 1] = sid
    elseif nm:find(q, 1, true) then part[#part + 1] = sid end
  end
  for _, list in ipairs({ exact, prefix, part }) do
    if #list == 1 then return list[1] end
    if #list > 1 then
      table.sort(list)
      local names = {}
      for i = 1, math.min(#list, 5) do names[#names + 1] = db.shop[list[i]].name end
      return nil, "more than one match: " .. table.concat(names, ", ")
    end
  end
  return nil, "no item called \"" .. arg .. "\" in the vendor list yet (open the Undermine vendor once, or use a link or an ID)"
end

function R.AddGoal(id)
  local c = R.Char(nil, true)
  if not c or not id then return false end
  for _, g in ipairs(c.goals) do if g == id then return false, "already a goal" end end
  if #c.goals >= R.MAX_GOALS then return false, "you already have " .. R.MAX_GOALS .. " goals" end
  c.goals[#c.goals + 1] = id
  R.Changed("goals")
  return true
end

function R.RemoveGoal(id)
  local c = R.Char(nil, true)
  if not c then return false end
  for i, g in ipairs(c.goals) do
    if g == id then table.remove(c.goals, i); R.Changed("goals"); return true end
  end
  return false
end

function R.IsGoal(id)
  local c = R.Char()
  for _, g in ipairs(c and c.goals or {}) do if g == id then return true end end
  return false
end

-- Tooltip text ----------------------------------------------------------------------------------------------------------
-- Another character's balance is as of its last login: say how old it is (an hour or more).
function R.AgeText(at, pre, post)
  at = num(at)
  local age = at and (wallNow() - at)
  if not age or age < 3600 then return "" end
  return (pre or ", ") .. R.Duration(age) .. " ago" .. (post or "")
end
-- A vendor item: its price, what you have now (read live), which other characters could buy it.
function R.ItemTooltipLines(id)
  if not db or not id or R.Paused() or not db.opts.tooltip then return nil end
  local s = db.shop[id]
  if not s then return nil end
  local out = {}
  local bal = R.Balance()
  local head = "Realwise: " .. reals(s.cost) .. " at the Undermine vendor"
  if bal == nil then head = head .. " - you: unknown"
  elseif bal >= s.cost then head = head .. string.format(" - you have %d: enough", bal)
  else head = head .. string.format(" - you have %d (%d short)", bal, s.cost - bal) end
  out[1] = head
  local others = {}
  for key, c in pairs(db.chars) do
    if key ~= session.key and c.bal and c.bal >= s.cost then others[#others + 1] = { R.ShortName(key), c.bal, c.at } end
  end
  table.sort(others, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
  if #others > 0 then
    local parts = {}
    for i = 1, math.min(#others, 3) do parts[#parts + 1] = others[i][1] .. " (" .. others[i][2] .. R.AgeText(others[i][3]) .. ")" end
    out[#out + 1] = "Enough on: " .. table.concat(parts, ", ") .. (#others > 3 and (" and " .. (#others - 3) .. " more") or "")
  end
  if R.IsGoal(id) then out[#out + 1] = "One of your goals." end
  return out
end

-- A boss you hover: does it still pay you today? Never in combat.
function R.UnitTooltipLine(guid)
  if not db or R.Paused() or not db.opts.tooltip or inCombat() then return nil end
  local npc = R.NpcFromGUID(guid)
  local b = npc and db.bosses[npc]
  if not b then return nil end
  local c = R.Char()
  local p = c and c.paid[npc]
  local now = wallNow()
  if R.IsPaidNow(p, now) then
    return string.format("Realwise: %s - paid you today at %s", reals(b.amt), R.Clock(p.at))
  end
  return string.format("Realwise: %s - not paid you yet today", reals(b.amt))
end

-- The Real in the currency tab: every character's balance.
function R.CurrencyTooltipLines()
  if not db or R.Paused() or not db.opts.tooltip then return nil end
  local rows = {}
  for key, c in pairs(db.chars) do if c.bal then rows[#rows + 1] = { R.ShortName(key), c.bal, key == session.key, c.at } end end
  if #rows < 2 then return nil end
  table.sort(rows, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
  local out = { "Realwise - your characters:" }
  local total = 0
  for i, r in ipairs(rows) do
    total = total + r[2]
    if i <= 8 then out[#out + 1] = "  " .. r[1] .. (r[3] and " (this one)" or "") .. ": " .. r[2] .. (r[3] and "" or R.AgeText(r[4], " (", ")")) end
  end
  out[#out + 1] = "  Together: " .. total .. " (each character spends its own)"
  return out
end

-- Status, sample --------------------------------------------------------------------------------------------------------
function R.StatusLine()
  local cur = db.cur
  local what = cur.id and (cur.kind .. " " .. cur.id .. (cur.manual and " (set by hand)" or "")) or "not seen yet"
  local bal, cap = R.Balance()
  local parts = {
    R.Paused() and "paused on this character" or "on",
    "Real: " .. what,
    "balance " .. R.BalanceText(bal, cap),
    plural(count(db.bosses), "boss", "bosses") .. " known",
    plural(count(db.shop), "vendor item") .. " known",
    plural(count(db.chars), "character"),
    "dungeon notes " .. (db.opts.notify and "on" or "off"),
    "tooltips " .. (db.opts.tooltip and "on" or "off"),
  }
  if db.minLevel then parts[#parts + 1] = "lowest level that looted a Real: " .. db.minLevel end
  if session.surprise > 0 then parts[#parts + 1] = plural(session.surprise, "boss", "bosses") .. " paid again before the expected reset this session" end
  return table.concat(parts, "; ") .. "."
end

-- A made-up account, shown by /reals test. Nothing is stored.
function R.SampleData(now)
  local reset = R.ResetAt(now)
  local data = {
    insts = { ["289"] = { name = "Scholomance", id = 289 }, ["329"] = { name = "Stratholme", id = 329 } },
    bosses = {
      [10508] = { name = "Ras Frostwhisper", amt = 1, inst = "289" }, [1853] = { name = "Darkmaster Gandling", amt = 3, inst = "289" },
      [10506] = { name = "Kirtonos the Herald", amt = 1, inst = "289" }, [10440] = { name = "Baron Rivendare", amt = 3, inst = "329" },
      [10436] = { name = "Baroness Anastari", amt = 1, inst = "329" },
    },
    shop = { [900001] = { name = "Magician's Cord", cost = 100 } },
    chars = {
      ["Sample-Forever"] = { level = 60, bal = 140, cap = 165, paid = { [10508] = { at = now - 3600, reset = reset } }, days = {},
        goals = { 900001 } },
    },
  }
  return data, "Sample-Forever"
end

function R.SampleText(now)
  now = now or wallNow()
  local data, key = R.SampleData(now)
  return R.TodayText(data, key, now, 140, 165)
end

-- Slash ------------------------------------------------------------------------------------------------------------------
R.HELP = {
  "/reals - open the window (today, characters, vendor)",
  "/reals today - this character's open bosses in chat   /reals alts - every character in chat",
  "/reals goal <item link, ID or name> - save towards a vendor item   /reals goal clear [item]   /reals goals",
  "/reals shop - the vendor items Realwise has seen, with prices",
  "/reals notify on|off - one line when you enter a dungeon, and when a Real is left in the loot",
  "/reals tooltip on|off - lines on vendor items, bosses and the currency",
  "/reals cap <number|auto> - the carry cap when the client does not say   /reals id <currency ID|auto>",
  "/reals forget <character> | forgetboss <npc ID>   /reals status   /reals test - a sample",
  "/reals off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function R.ChatToday()
  local bal, cap = R.Balance()
  for _, l in ipairs(R.TodayText(db, session.key, wallNow(), bal, cap)) do say(l) end
  local c = R.Char()
  local pace = R.Pace(c, wallNow())
  for _, g in ipairs(R.GoalRows(db, c, bal, R.HaveItem)) do say("Goal - " .. R.GoalLine(g, pace, cap)) end
end

function R.AltLine(r)
  local parts = { r.name .. (r.level and (" " .. r.level) or "") .. ": " .. R.BalanceText(r.bal, r.cap) }
  if r.today > 0 then parts[#parts + 1] = "+" .. r.today .. " today" end
  if r.tooLow then parts[#parts + 1] = "below level " .. db.minLevel
  elseif r.open then parts[#parts + 1] = reals(r.open) .. " still open" end
  local over = r.open and R.Overflow(r.open, r.bal, r.cap)
  if over and over > 0 then parts[#parts + 1] = over .. " over the cap" end
  if r.goals[1] then
    local g = r.goals[1]
    parts[#parts + 1] = "goal " .. g.name .. (g.need and (g.need == 0 and " ready" or (" " .. g.need .. " to go")) or "")
  end
  if r.at and r.key ~= session.key then parts[#parts + 1] = "seen " .. R.Duration(wallNow() - r.at) .. " ago" end
  return table.concat(parts, ", ")
end

function R.Slash(input)
  if not me or not db then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then R.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then R.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(R.HELP) do say(l) end
  elseif cmd == "status" then say(R.StatusLine())
  elseif R.Paused() then say("paused - /reals on to resume")
  elseif cmd == "" or cmd == "show" then
    if R.Toggle then R.Toggle() else R.ChatToday() end
  elseif cmd == "today" then R.ReadBalance(); R.ChatToday()
  elseif cmd == "alts" or cmd == "chars" then
    local rows = R.CharRows(db, wallNow())
    if #rows == 0 then say("no character seen yet.") end
    for _, r in ipairs(rows) do say(R.AltLine(r)) end
  elseif cmd == "goal" then
    if larg == "" then say("usage: /reals goal <item link, ID or name> | /reals goal clear [item]"); return end
    local sub, rest1 = larg:match("^(%S+)%s*(.-)$")
    if sub == "clear" or sub == "remove" then
      local c = R.Char(nil, true)
      if rest1 == "" then c.goals = {}; R.Changed("goals"); say("goals cleared."); return end
      local id, err = R.ResolveItem(arg:match("^%S+%s*(.-)$"))
      if not id then say(err or "no such item."); return end
      say(R.RemoveGoal(id) and "goal removed." or "that item was not a goal.")
      return
    end
    local id, err = R.ResolveItem(arg)
    if not id then say(err or "no such item."); return end
    local ok, why = R.AddGoal(id)
    if not ok then say(why or "not added."); return end
    local s = db.shop[id]
    say("goal added: " .. ((s and s.name) or ("item " .. id)) .. (s and (" (" .. reals(s.cost) .. ")") or " (price unknown until you visit the vendor)") .. ".")
  elseif cmd == "goals" then
    local c = R.Char()
    local bal, cap = R.Balance()
    local rows = R.GoalRows(db, c, bal, R.HaveItem)
    if #rows == 0 then say("no goals. /reals goal <item> adds one.") end
    local pace, days = R.Pace(c, wallNow())
    for _, g in ipairs(rows) do say(R.GoalLine(g, pace, cap)) end
    if #rows > 0 and not pace then say("Pace: not enough data yet (" .. plural(days, "day") .. " with Reals; " .. R.MIN_SAMPLES .. " needed).") end
  elseif cmd == "shop" then
    local list = {}
    for id, s in pairs(db.shop) do list[#list + 1] = { id = id, s = s } end
    table.sort(list, function(a, b) if a.s.cost ~= b.s.cost then return a.s.cost > b.s.cost end return a.s.name < b.s.name end)
    if #list == 0 then say("no vendor items yet: open the Undermine vendor (Pix Xizzix, Booty Bay) once.") end
    for _, e in ipairs(list) do
      say(string.format("%s: %s%s%s", e.s.name, reals(e.s.cost), e.s.prev and (" (was " .. e.s.prev .. ")") or "",
        R.IsGoal(e.id) and " - goal" or ""))
    end
  elseif cmd == "notify" or cmd == "tooltip" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    R.Changed("opts")
  elseif cmd == "cap" then
    if larg == "auto" or larg == "off" then db.opts.cap = nil; say("cap: from the client.")
    else
      local v = larg:match("^%d+$") and tonumber(larg)
      if not v or v < 1 or v > R.MAX_BALANCE then say("usage: /reals cap <number|auto>"); return end
      db.opts.cap = v
      say("cap set to " .. v .. ".")
    end
    R.ReadBalance()
  elseif cmd == "id" then
    if larg == "auto" then
      db.cur = { name = db.cur.name }
      session.baseline = false
      R.FindCurrency(true)
      say("the Real will be found again from loot, the currency list or the vendor.")
    else
      local v = larg:match("^%d+$") and tonumber(larg)
      if not v or v < 1 then say("usage: /reals id <currency ID|auto>"); return end
      db.cur = { kind = "currency", id = v, manual = true, name = db.cur.name }
      session.baseline = false
      say("the Real is currency " .. v .. " (set by hand).")
      R.ReadBalance()
    end
  elseif cmd == "forget" then
    if arg == "" then say("usage: /reals forget <character>"); return end
    local target
    for key in pairs(db.chars) do
      if key:lower() == larg or R.ShortName(key):lower() == larg then target = key end
    end
    if not target then say("no character called " .. arg .. ".")
    elseif target == session.key then say("that is the character you are playing.")
    else db.chars[target] = nil; say(target .. " forgotten."); R.Changed("data") end
  elseif cmd == "forgetboss" then
    local v = larg:match("^%d+$") and tonumber(larg)
    if not v or not db.bosses[v] then say("usage: /reals forgetboss <npc ID> (see the window)"); return end
    db.bosses[v] = nil
    say("boss " .. v .. " forgotten.")
    R.Changed("data")
  elseif cmd == "test" then
    say("sample (nothing is stored):")
    for _, l in ipairs(R.SampleText()) do say(l) end
  else
    for _, l in ipairs(R.HELP) do say(l) end
  end
end

-- "/reals" only if no other addon uses it; "/realwise" always.
function R.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "REALWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

-- /reals is claimed only at login (claim = true), when every addon has registered its commands.
function R.RegisterSlash(claim)
  SLASH_REALWISE1 = "/realwise"
  if claim and SLASH_REALWISE2 == nil and not R.SlashTaken("/reals") then SLASH_REALWISE2 = "/reals" end
  SlashCmdList.REALWISE = R.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
R.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP", "CURRENCY_DISPLAY_UPDATE", "BAG_UPDATE_DELAYED", "LOOT_READY", "LOOT_OPENED",
  "LOOT_SLOT_CLEARED", "LOOT_CLOSED", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "GET_ITEM_INFO_RECEIVED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function R.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Realwise" then return end
    R.Init()
    R.RegisterSlash()
    if R.InitUI then R.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then R.OnCombat(true); return end
  if event == "PLAYER_REGEN_ENABLED" then R.OnCombat(false); return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and InCombatLockdown()) and true or false
    session.loginAt = clockNow()
    session.key = R.CharKey()
    R.RegisterSlash(true) -- every addon is loaded now: claim /reals if it is still free
    R.UpdateChar()
    R.FindCurrency()
    R.ReadBalance()
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then
    local isLogin, isReload = ...
    if isSecret(isLogin) then isLogin = nil end
    if isSecret(isReload) then isReload = nil end
    R.OnZone(isLogin, isReload)
    return
  end
  if event == "ZONE_CHANGED_NEW_AREA" then R.OnZone(false, false); return end
  if event == "PLAYER_LEVEL_UP" then
    local c = R.Char()
    local lvl = num((...))
    if c and lvl and lvl >= 1 and lvl <= 100 then c.level = math.floor(lvl); R.Changed("data") end
    return
  end
  if event == "CURRENCY_DISPLAY_UPDATE" then
    if not db.cur.id then R.FindCurrency() end
    R.ReadBalance()
    R.ConfirmTaken()
    return
  end
  if event == "BAG_UPDATE_DELAYED" then
    if db.cur.kind == "item" then R.ReadBalance(); R.ConfirmTaken() end
    return
  end
  if event == "LOOT_READY" or event == "LOOT_OPENED" then R.SnapshotLoot(); return end
  if event == "LOOT_SLOT_CLEARED" then R.OnSlotCleared((...)); return end
  if event == "LOOT_CLOSED" then
    R.OnLootClosed()
    -- the Real was seen as an item: if the currency tab has it, the currency wins
    if db.cur.kind == "item" and not db.cur.manual then R.FindCurrency(true) end
    R.ReadBalance()
    R.ConfirmTaken()
    return
  end
  if event == "MERCHANT_SHOW" then
    session.merchantOpen = true
    after(R.MERCHANT_DELAY, function() if session.merchantOpen then R.ScanMerchant() end end)
    return
  end
  if event == "MERCHANT_UPDATE" then if session.merchantOpen then R.ScanMerchant() end; return end
  if event == "MERCHANT_CLOSED" then session.merchantOpen = false; return end
  if event == "GET_ITEM_INFO_RECEIVED" then
    -- an item of the open vendor finished loading (MERCHANT_UPDATE does not fire for that): read the list once more
    if session.merchantOpen and not session.merchantRescan then
      session.merchantRescan = true
      after(R.MERCHANT_DELAY, function() session.merchantRescan = nil; if session.merchantOpen then R.ScanMerchant() end end)
    end
    return
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(R.OnEvent, ...)
  if not ok and R.debug then say("error: " .. tostring(err)) end
end)
