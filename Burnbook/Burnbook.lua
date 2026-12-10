-- Burnbook: what do raid nights really cost you in consumables?
-- It watches the bag counts of known consumables and counts a drop as used only when nothing else explains it
-- (no merchant, mail, bank, guild bank, trade, auction or crafting window, no item on the cursor, no delete).
-- A night starts with the first use inside a raid or dungeon, ends after two hours without use or at logout, and
-- tags each use with the instance and, during an encounter, the boss. At your death it notes which of your own
-- elixir and food buffs fell off. Prices come from Auctionator if it is loaded, else from auction house results
-- you looked at yourself, else from a price you typed. A use with no price is "price unknown", never zero.
-- Burnbook reads only your own bags, buffs and money. It never searches, buys or posts at the auction house,
-- never reads the combat log or other players, and never writes to chat channels.
local B = Burnbook
B.VERSION = "0.1.2"
B.CMD = "/burnbook"

local MAX_NIGHTS, MAX_DEATHS, MAX_ITEMS, MAX_BOSSES, MAX_INSTS = 40, 60, 120, 30, 8
local MAX_PRICES, MAX_REALMS, MAX_EXTRA, MAX_SEGS = 400, 20, 100, 40
local FARM_GAP = 300          -- seconds without activity that are not play time
local FARM_SPLIT = 1800       -- a longer pause starts a new farming stretch
local FARM_DAYS = 14          -- gold per hour looks back this many days
local FARM_MIN_HOURS, FARM_MIN_SEGS = 1, 3
local USUAL_NIGHTS = 5        -- "your usual" looks at this many recent nights
local WEEK = 7 * 86400
-- Tuesday 1970-01-06 15:00 UTC: the fallback raid reset when the client cannot say
local RESET_ANCHOR = 5 * 86400 + 15 * 3600
-- A hunter's Feed Pet takes one food from the bags: that food is not your use.
B.FEED_PET = { [6991] = true }   -- Feed Pet
local FEED_WINDOW = 3           -- seconds after the Feed Pet cast in which the next food drop is the pet's
-- Auction pages of one browse: a later page with a dearer listing must not overwrite a cheaper one seen on an
-- earlier page. A browse longer ago than this is a new look and replaces the old price either way.
local BROWSE_WINDOW = 60

local secret = function(v) return issecretvalue ~= nil and issecretvalue(v) == true end
B.isSecret = secret
local function num(v) return type(v) == "number" and not secret(v) and v == v and v ~= math.huge and v ~= -math.huge end
local function str(v) if type(v) == "string" and not secret(v) then return v end end
B.num, B.str = num, str

local COLOR = "|cffe0703c"
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(COLOR .. "Burnbook|r " .. msg) end
B.say = say

-- Session state (not saved) ------------------------------------------------------------------------------------------------
B.session = { open = {}, last = nil, graceUntil = 0, quietUntil = 0, cursorBusy = false, deleteAt = nil,
  boss = nil, snapshot = nil, blind = false, death = nil, deathToken = 0, combat = false, money = nil }
local S = B.session

local listeners = {}
function B.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end
B.Changed = changed

function B.Now() return GetTime() end
function B.Clock() return time() end
function B.InCombat()
  local ok, v = pcall(function() return InCombatLockdown and InCombatLockdown() end)
  if ok and v == true then return true end
  return S.combat == true
end
function B.Paused() return B.char ~= nil and B.char.paused == true end

-- Money -------------------------------------------------------------------------------------------------------------------
function B.Money(c)
  if not num(c) then return "?" end
  c = math.floor(c + 0.5)
  local neg = c < 0
  c = math.abs(c)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out
  if g > 0 then out = string.format("%dg %02ds", g, s)
  elseif s > 0 then out = string.format("%ds %02dc", s, cp)
  else out = string.format("%dc", cp) end
  return (neg and "-" or "") .. out
end

-- "12.5", "12g", "12g 50s", "75s", "3g20s5c" -> copper; nil when it does not read as money
function B.ParseMoney(text)
  text = str(text)
  if not text then return nil end
  text = text:lower():gsub("%s+", "")
  if text == "" then return nil end
  local plain = text:match("^(%d+%.?%d*)$") or text:match("^(%d*%.%d+)$")
  if plain then
    local g = tonumber(plain)
    if not g then return nil end
    return math.floor(g * 10000 + 0.5)
  end
  local total, rest, any = 0, text, false
  for _, unit in ipairs({ { "g", 10000 }, { "s", 100 }, { "c", 1 } }) do
    local n, tail = rest:match("^(%d+%.?%d*)" .. unit[1] .. "(.*)$")
    if n then total = total + tonumber(n) * unit[2]; rest = tail; any = true end
  end
  if not any or rest ~= "" then return nil end
  return math.floor(total + 0.5)
end

function B.Plural(n, word, many) return string.format("%d %s", n, n == 1 and word or (many or word .. "s")) end

function B.Age(secs)
  if not num(secs) or secs < 0 then return "age unknown" end
  if secs < 90 then return "just now" end
  if secs < 5400 then return string.format("%d min ago", math.floor(secs / 60 + 0.5)) end
  if secs < 36 * 3600 then return string.format("%d h ago", math.floor(secs / 3600 + 0.5)) end
  return B.Plural(math.floor(secs / 86400 + 0.5), "day") .. " ago"
end

-- Items ---------------------------------------------------------------------------------------------------------------------
function B.IdFrom(text)
  if type(text) == "number" then return (num(text) and text > 0 and text < 1e7) and math.floor(text) or nil end
  text = str(text)
  if not text then return nil end
  local id = tonumber(text:match("|Hitem:(%d+)") or text:match("^%s*item:(%d+)") or text:match("^%s*(%d+)%f[%D]") or "")
  if id and id > 0 and id < 1e7 then return id end
end

-- category for an item you add: from the item's class (consumable subclasses, projectiles), else "other"
local SUBCLASS = { [1] = "potion", [2] = "elixir", [3] = "flask", [5] = "food", [6] = "weapon" }
function B.GuessCat(id)
  local f = (C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant")
  if not f then return "other" end
  local ok, _, _, _, _, _, class, sub = pcall(f, id)
  if not ok or not num(class) then return "other" end
  if class == 6 then return "ammo" end
  if class == 0 and num(sub) and SUBCLASS[sub] then return SUBCLASS[sub] end
  return "other"
end

-- category of a counted item, or nil
function B.Tracked(id)
  if not num(id) or not B.db then return nil end
  if B.db.removed[id] then return nil end
  local e = B.ITEMS[id]
  if e then return e[1] end
  if B.db.extra[id] then return B.db.extra[id] end
  return nil
end

-- The sorted list of counted item IDs. Built once and kept until the list changes (add, remove, login): every bag
-- update reads it. Callers must not change the returned table.
local trackedCache, trackedDb
function B.InvalidateTracked() trackedCache, trackedDb = nil, nil end
function B.TrackedList()
  if trackedCache and trackedDb == B.db then return trackedCache end
  local out = {}
  for id in pairs(B.ITEMS) do if B.Tracked(id) then out[#out + 1] = id end end
  for id in pairs(B.db and B.db.extra or {}) do if not B.ITEMS[id] and B.Tracked(id) then out[#out + 1] = id end end
  table.sort(out)
  trackedCache, trackedDb = out, B.db
  return out
end

local function itemInfo(id)
  local f = (C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo")
  if not f then return nil end
  local ok, name, _, _, _, _, _, _, stack = pcall(f, id)
  if not ok then return nil end
  return str(name), num(stack) and stack or nil
end

function B.ItemName(id)
  local name = itemInfo(id)
  if name and name ~= "" and name ~= rawget(_G, "RETRIEVING_ITEM_INFO") then return name end
  local fixed = B.ITEMS[id]
  if fixed then return fixed[2] end
  local extraName = B.db and B.db.names[id]
  if extraName then return extraName end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return "item " .. tostring(id)
end

-- bag count (bags only, not the bank); nil when it cannot be read
function B.Count(id)
  local f = (C_Item and C_Item.GetItemCount) or rawget(_G, "GetItemCount")
  if not f then return nil end
  local ok, n = pcall(f, id, false)
  if not ok or not num(n) or n < 0 then return nil end
  return n
end

-- Where you are ----------------------------------------------------------------------------------------------------------------
-- true / false from the game; nil when it cannot say
function B.EncounterRunning()
  local api = rawget(_G, "C_InstanceEncounter")
  local f = type(api) == "table" and not secret(api) and api.IsEncounterInProgress or nil
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f)
  if not ok or secret(v) or type(v) ~= "boolean" then return nil end
  return v
end

function B.Where()
  local okI, inInst, kind = pcall(function() if IsInInstance then return IsInInstance() end end)
  if not okI or secret(inInst) or secret(kind) then return nil end
  local name
  if GetInstanceInfo then
    local ok, n = pcall(GetInstanceInfo)
    if ok then name = str(n) end
  end
  kind = str(kind)
  local inside = inInst == true and (kind == "raid" or kind == "party")
  return { inside = inside, kind = kind or "none", name = name or (inside and "an instance" or "outside") }
end

-- Is this a place where uses are counted? (raids and dungeons; outside only when switched on)
function B.Counting(where)
  where = where or B.Where()
  if not where then return false end
  if where.inside then return true end
  return B.char ~= nil and B.char.outside == true
end

-- Nights --------------------------------------------------------------------------------------------------------------------------
local function newNight(now, where)
  return { start = now, last = now, insts = { where.name }, items = {}, bosses = {}, deaths = {} }
end

function B.OpenNight()
  local nights = B.char and B.char.nights
  local n = nights and nights[#nights]
  if n and not n.ended then return n end
end

function B.EndNight(at)
  local n = B.OpenNight()
  if not n then return nil end
  n.ended = at or n.last
  n.logout = nil
  changed("night")
  return n
end

-- the night a use or death at `now` belongs to; starts one when `start` is true
function B.NightFor(now, where, start)
  local n = B.OpenNight()
  if n and now - n.last > B.DEFAULTS.idle then B.EndNight(n.last); n = nil end
  -- the weekly reset ends a night: what comes after it belongs to the new raid week, not the old one
  if n and n.start < B.WeekStart(now) then B.EndNight(n.last); n = nil end
  if not n then
    if not start then return nil end
    n = newNight(now, where)
    local nights = B.char.nights
    nights[#nights + 1] = n
    while #nights > MAX_NIGHTS do table.remove(nights, 1) end
    changed("night")
  end
  local name = where and where.name
  if name and n.insts[#n.insts] ~= name and #n.insts < MAX_INSTS then
    local seen = false
    for _, x in ipairs(n.insts) do if x == name then seen = true end end
    if not seen then n.insts[#n.insts + 1] = name end
  end
  return n
end

local function bump(t, id, k, limit)
  if t[id] == nil then
    local c = 0
    for _ in pairs(t) do c = c + 1 end
    if c >= limit then return end
  end
  t[id] = (t[id] or 0) + k
end

-- Record `n` uses of item `id`. Returns the night or nil (not counted here).
function B.CountUse(id, n, now, where)
  now = now or B.Clock()
  where = where or B.Where()
  if not B.char or B.Paused() or not B.Counting(where) then return nil end
  local night = B.NightFor(now, where, true)
  night.last = now
  bump(night.items, id, n, MAX_ITEMS)
  local boss = S.boss or "Between bosses"
  if not night.bosses[boss] then
    local c = 0
    for _ in pairs(night.bosses) do c = c + 1 end
    if c < MAX_BOSSES then night.bosses[boss] = {} end
  end
  if night.bosses[boss] then bump(night.bosses[boss], id, n, MAX_ITEMS) end
  B.char.lastUsed[id] = now
  changed("use")
  return night
end

-- Counting bag drops ------------------------------------------------------------------------------------------------------------
-- Windows during which a bag change is not use: a sale, a letter, the bank, a trade, a bid, a craft.
B.OPEN = { MERCHANT_SHOW = "merchant", MAIL_SHOW = "mail", BANKFRAME_OPENED = "bank", GUILDBANKFRAME_OPENED = "guildbank",
  TRADE_SHOW = "trade", AUCTION_HOUSE_SHOW = "auction", TRADE_SKILL_SHOW = "craft", QUEST_PROGRESS = "quest", QUEST_COMPLETE = "quest" }
B.CLOSE = { MERCHANT_CLOSED = "merchant", MAIL_CLOSED = "mail", BANKFRAME_CLOSED = "bank", GUILDBANKFRAME_CLOSED = "guildbank",
  TRADE_CLOSED = "trade", AUCTION_HOUSE_CLOSED = "auction", TRADE_SKILL_CLOSE = "craft", QUEST_FINISHED = "quest" }

function B.Busy(now)
  now = now or B.Now()
  return next(S.open) ~= nil or now < S.graceUntil or now < S.quietUntil
end

local function cursorHasItem()
  local ok, v = pcall(function() return CursorHasItem and CursorHasItem() end)
  if not ok or secret(v) then return true end   -- unknown: treat as busy
  return v == true or (v ~= nil and v ~= false)
end

function B.ReadCounts()
  local out = {}
  for _, id in ipairs(B.TrackedList()) do
    local n = B.Count(id)
    if n == nil then return nil end
    out[id] = n
  end
  return out
end

-- Is a drop of `drop` from `before` plausibly use? Ammo goes many at a time; anything else one (a few at most).
function B.PlausibleUse(id, drop, before)
  local cat = B.Tracked(id)
  if not cat or drop <= 0 then return false end
  local _, stack = itemInfo(id)
  if cat == "ammo" then
    if stack and drop >= stack then return false end   -- a whole stack at once: moved or deleted
    return drop < 1000
  end
  if drop > 3 then return false end
  if stack and stack > 1 and drop >= stack then return false end
  return true
end

-- Read the bags; count drops that nothing else explains. Returns the list of { id, n } counted.
function B.Scan(now)
  local counted = {}
  if not B.char or not B.db then return counted end
  now = now or B.Now()
  if cursorHasItem() then S.cursorBusy = true; return counted end   -- a split or moved stack is not use
  local counts = B.ReadCounts()
  if not counts then return counted end   -- a count could not be read: keep the old ones, count nothing
  local before = S.last
  S.last = counts
  if not before then return counted end
  local wall = B.Clock()
  local ambiguous = B.Busy(now) or S.cursorBusy or (S.deleteAt and now - S.deleteAt < 15) or B.Paused()
  S.cursorBusy = false
  if S.deleteAt and now - S.deleteAt >= 15 then S.deleteAt = nil end
  local drops = {}
  for id, n in pairs(counts) do
    local b = before[id]
    if b and n < b then drops[#drops + 1] = { id = id, n = b - n, before = b } end
  end
  -- right after your own Feed Pet cast, one food that leaves the bags went to the pet
  if S.feedAt and now - S.feedAt > FEED_WINDOW then S.feedAt = nil end
  if S.feedAt then
    table.sort(drops, function(a, c) return a.id < c.id end)
    for i, d in ipairs(drops) do
      if B.Tracked(d.id) == "food" then
        S.feedAt = nil
        d.n = d.n - 1
        if d.n <= 0 then table.remove(drops, i) end
        break
      end
    end
  end
  if #drops == 0 then return counted end
  if S.deleteAt then S.deleteAt = nil end   -- the delete this marker was for has happened
  if ambiguous then return counted end
  -- several kinds gone at once is a bag swap, a deleted stack or a misread, not use
  if #drops >= 3 then return counted end
  local where = B.Where()
  if not B.Counting(where) then return counted end
  for _, d in ipairs(drops) do
    if B.PlausibleUse(d.id, d.n, d.before) then
      if B.CountUse(d.id, d.n, wall, where) then counted[#counted + 1] = { id = d.id, n = d.n } end
    end
  end
  return counted
end

-- Take the bags as they are now without counting the difference (after a window, at login).
function B.Resync()
  if cursorHasItem() then S.cursorBusy = true; return end
  local c = B.ReadCounts()
  if c then S.last = c end
end

-- Death tax -----------------------------------------------------------------------------------------------------------------------
-- spellID -> list of item IDs (the fixed list, plus the Use: spell of items you added)
function B.BuffItems(spell)
  local fixed = B.BUFFS[spell]
  if fixed then
    local out = {}
    for _, id in ipairs(fixed) do if B.Tracked(id) then out[#out + 1] = id end end
    return out
  end
  return B.learned and B.learned[spell] or nil
end

-- Item Use: spells of added items (potions, elixirs): the buff they give has the same spell ID.
function B.LearnSpells()
  B.learned = {}
  local f = (C_Item and C_Item.GetItemSpell) or rawget(_G, "GetItemSpell")
  if not f or not B.db then return end
  for id in pairs(B.db.extra) do
    local cat = B.Tracked(id)
    if cat == "elixir" or cat == "flask" or cat == "other" then
      local ok, _, spell = pcall(f, id)
      if ok and num(spell) and not B.BUFFS[spell] then
        B.learned[spell] = B.learned[spell] or {}
        table.insert(B.learned[spell], id)
      end
    end
  end
end

local function auraAt(i)
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    local ok, a = pcall(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
    if not ok then return false end
    if a == nil then return nil end
    if type(a) ~= "table" or secret(a) then return false end
    local okS, sid, exp = pcall(function() return a.spellId, a.expirationTime end)
    if not okS then return false end
    return sid, exp
  end
  local f = rawget(_G, "UnitBuff")
  if not f then return false end
  local ok, name, _, _, _, _, exp, _, _, _, sid = pcall(f, "player", i)
  if not ok then return false end
  if name == nil and sid == nil then return nil end
  return sid, exp
end

-- Your own watched buffs now: { [spellID] = expiry (GetTime) or 0 (no end) or false (end unreadable) }; nil when any
-- buff could not be read (then nothing is known about the watched ones).
function B.ReadBuffs()
  local out = {}
  for i = 1, 40 do
    local sid, exp = auraAt(i)
    if sid == nil then return out end
    if sid == false or not num(sid) then return nil end
    if B.BUFFS[sid] or (B.learned and B.learned[sid]) then
      out[sid] = num(exp) and exp or false
    end
  end
  return out
end

local function deadNow()
  local ok, v = pcall(function() return UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") end)
  if not ok or secret(v) then return nil end
  return v == true or (v ~= nil and v ~= false)
end

-- UNIT_AURA on yourself while alive: keep the last readable picture of your watched buffs.
function B.OnAura()
  if not B.char or B.Paused() then return end
  local dead = deadNow()
  if dead ~= false then return end   -- dead, or unknown: the picture before death must not be overwritten
  -- in combat the buffs change often: one read a second is enough (elixirs and food go on before the pull)
  local now = B.Now()
  if B.InCombat() and S.auraAt and now - S.auraAt < 1 then return end
  S.auraAt = now
  local buffs = B.ReadBuffs()
  if buffs then S.snapshot = { buffs = buffs, at = B.Now() }; S.blind = false
  else S.blind = true end   -- unreadable now: keep the last picture, but it may be out of date
end

function B.OnDead()
  if not B.char or B.Paused() then return end
  local where = B.Where()
  if not B.Counting(where) then S.death = nil; return end
  S.deathToken = S.deathToken + 1
  S.death = { at = B.Now(), wall = B.Clock(), boss = S.boss, before = S.snapshot, blind = S.blind, where = where, token = S.deathToken }
  local token = S.deathToken
  -- the buffs come off around the death event; read what is left a moment later
  if C_Timer and C_Timer.After then C_Timer.After(1, function() B.SettleDeath(token) end) else B.SettleDeath(token) end
end

-- item to price a lost buff with: the one you used last, else the only one; nil when that cannot be told
function B.LostItem(spell)
  local items = B.BuffItems(spell)
  if not items or #items == 0 then return nil end
  if #items == 1 then return items[1] end
  local best, bt
  for _, id in ipairs(items) do
    local t = B.char.lastUsed[id]
    if t and (not bt or t > bt) then best, bt = id, t end
  end
  return best
end

function B.SettleDeath(token)
  local d = S.death
  if not d or (token and d.token ~= token) then return nil end
  S.death = nil
  local rec = { t = d.wall, boss = d.boss, lost = {}, unknown = 0 }
  local after = B.ReadBuffs()
  -- what is left after death is the new picture: a rez without any aura change must not make the next death
  -- count the same lost buffs again (unreadable now: no picture, so the next death says unknown)
  if after then S.snapshot = { buffs = after, at = B.Now() }; S.blind = false else S.snapshot = nil; S.blind = true end
  local before = d.before and d.before.buffs
  if not before or not after then
    rec.blind = true   -- buffs could not be read: unknown, not "nothing lost"
  else
    for sid, exp in pairs(before) do
      local expired = exp ~= false and exp ~= 0 and exp <= d.at
      if not expired and after[sid] == nil then
        if exp == false and d.blind then
          rec.unknown = rec.unknown + 1   -- end time unreadable and buffs unreadable since: it may have ended anyway
        else
          local id = B.LostItem(sid)
          if id then rec.lost[id] = (rec.lost[id] or 0) + 1 else rec.unknown = rec.unknown + 1 end
        end
      end
    end
  end
  local night = B.NightFor(d.wall, d.where, true)
  night.last = math.max(night.last, d.wall)
  night.deaths[#night.deaths + 1] = rec
  while #night.deaths > MAX_DEATHS do table.remove(night.deaths, 1) end
  changed("death")
  return rec
end

-- Prices ------------------------------------------------------------------------------------------------------------------------
function B.RealmKey()
  local realm = (GetRealmName and str(GetRealmName())) or "?"
  local faction = (UnitFactionGroup and str((UnitFactionGroup("player")))) or "?"
  return realm .. "-" .. faction
end

local function priceTable(kind, create)
  local key = B.RealmKey()
  local t = B.db[kind][key]
  if not t and create then
    local c = 0
    for _ in pairs(B.db[kind]) do c = c + 1 end
    if c >= MAX_REALMS then return nil end
    t = {}
    B.db[kind][key] = t
  end
  return t
end

local function capPut(t, id, rec)
  if not t then return end
  if t[id] == nil then
    local c, oldId, oldT = 0, nil, nil
    for k, v in pairs(t) do
      c = c + 1
      if not oldT or v.t < oldT then oldId, oldT = k, v.t end
    end
    if c >= MAX_PRICES and oldId then t[oldId] = nil end
  end
  t[id] = rec
end

local function sanePrice(c) return num(c) and c > 0 and c < 1e10 end

-- A price you saw at the auction house (lowest unit price of what the game showed you).
function B.RecordSeen(id, copper, at)
  if not B.db or not B.Tracked(id) or not sanePrice(copper) then return false end
  capPut(priceTable("seen", true), id, { c = math.floor(copper + 0.5), t = at or B.Clock() })
  if not S.priceBatch then changed("price") end
  return true
end

-- A page of auction results records many prices: one redraw for the page, not one per item.
local function priceBatch(fn)
  S.priceBatch = true
  local ok, n = pcall(fn)
  S.priceBatch = nil
  n = ok and n or 0
  if n > 0 then changed("price") end
  return n
end

function B.SetTyped(id, copper)
  if copper == nil then
    local t = priceTable("typed", false)
    if t then t[id] = nil end
    changed("price")
    return true
  end
  if not sanePrice(copper) then return false end
  capPut(priceTable("typed", true), id, { c = math.floor(copper + 0.5), t = B.Clock() })
  changed("price")
  return true
end

function B.AuctionatorPrice(id)
  local A = rawget(_G, "Auctionator")
  local ok, api = pcall(function() return A and A.API and A.API.v1 end)
  if not ok or type(api) ~= "table" or type(api.GetAuctionPriceByItemID) ~= "function" then return nil end
  local okP, p = pcall(api.GetAuctionPriceByItemID, "Burnbook", id)
  if not okP or not sanePrice(p) then return nil end
  local days
  if type(api.GetAuctionAgeByItemID) == "function" then
    local okA, a = pcall(api.GetAuctionAgeByItemID, "Burnbook", id)
    if okA and num(a) and a >= 0 then days = a end
  end
  return p, days
end

-- price, source ("auctionator" | "seen" | "typed"), age in seconds (nil = unknown); nil when there is no price
function B.Price(id)
  local p, days = B.AuctionatorPrice(id)
  if p then return p, "auctionator", days and days * 86400 or nil end
  local now = B.Clock()
  local seen = priceTable("seen", false)
  local e = seen and seen[id]
  if e then return e.c, "seen", now - e.t end
  local typed = priceTable("typed", false)
  e = typed and typed[id]
  if e then return e.c, "typed", now - e.t end
  return nil
end

B.SOURCE_NAMES = { auctionator = "Auctionator", seen = "seen at the auction house", typed = "your price" }
function B.PriceText(id)
  local p, src, age = B.Price(id)
  if not p then return "price unknown" end
  return string.format("%s (%s, %s)", B.Money(p), B.SOURCE_NAMES[src], B.Age(age))
end

-- Auction house results you are looking at (never requested by Burnbook) ---------------------------------------------------------------
local AH = C_AuctionHouse
local function ahCall(fn, ...)
  local api = rawget(_G, "C_AuctionHouse") or AH
  if type(api) ~= "table" or type(api[fn]) ~= "function" then return nil end
  local ok, a = pcall(api[fn], ...)
  if ok then return a end
end

function B.OnCommodityResults(id)
  if not num(id) or not B.Tracked(id) then return false end
  local n = ahCall("GetNumCommoditySearchResults", id)
  if not num(n) or n < 1 then return false end
  local best
  for i = 1, math.min(n, 20) do
    local r = ahCall("GetCommoditySearchResultInfo", id, i)
    if type(r) == "table" and not secret(r) then
      local ok, unit, qty = pcall(function() return r.unitPrice, r.quantity end)
      if ok and sanePrice(unit) and (not num(qty) or qty > 0) and (not best or unit < best) then best = unit end
    end
  end
  return best and B.RecordSeen(id, best) or false
end

function B.OnItemResults(key)
  if type(key) ~= "table" or secret(key) then return false end
  local okK, id = pcall(function() return key.itemID end)
  if not okK or not num(id) or not B.Tracked(id) then return false end
  local n = ahCall("GetNumItemSearchResults", key)
  if not num(n) or n < 1 then return false end
  local best
  for i = 1, math.min(n, 20) do
    local r = ahCall("GetItemSearchResultInfo", key, i)
    if type(r) == "table" and not secret(r) then
      local ok, buyout, qty = pcall(function() return r.buyoutAmount, r.quantity end)
      if ok and sanePrice(buyout) then
        local q = (num(qty) and qty >= 1) and qty or 1
        local unit = buyout / q
        if not best or unit < best then best = unit end
      end
    end
  end
  return best and B.RecordSeen(id, best) or false
end

function B.OnBrowseResults() return priceBatch(B.BrowseResults) end
function B.BrowseResults()
  local list = ahCall("GetBrowseResults")
  if type(list) ~= "table" or secret(list) then return 0 end
  local n = 0
  for i = 1, math.min(#list, 500) do
    local r = list[i]
    if type(r) == "table" and not secret(r) then
      local ok, id, price = pcall(function() return r.itemKey and r.itemKey.itemID, r.minPrice end)
      if ok and num(id) and B.Tracked(id) and B.RecordSeen(id, price) then n = n + 1 end
    end
  end
  return n
end

-- the classic auction list (if this client still has it): buyout of each listing divided by its stack size
function B.OnClassicList() return priceBatch(B.ClassicList) end
function B.ClassicList()
  local numItems, info = rawget(_G, "GetNumAuctionItems"), rawget(_G, "GetAuctionItemInfo")
  if not numItems or not info then return 0 end
  local ok, n = pcall(numItems, "list")
  if not ok or not num(n) then return 0 end
  local best = {}
  for i = 1, math.min(n, 100) do
    local okI, _, _, count, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = pcall(info, "list", i)
    if okI and num(id) and B.Tracked(id) and sanePrice(buyout) and num(count) and count >= 1 then
      local unit = buyout / count
      if not best[id] or unit < best[id] then best[id] = unit end
    end
  end
  -- each page of a browse comes as its own list: keep the lowest price of this browse, let a later browse replace it
  local now = B.Now()
  S.ahLow = S.ahLow or {}
  for id, e in pairs(S.ahLow) do if now - e.at > BROWSE_WINDOW then S.ahLow[id] = nil end end
  local k = 0
  for id, c in pairs(best) do
    local prev = S.ahLow[id]
    if not (prev and prev.c <= c) and B.RecordSeen(id, c) then
      k = k + 1
      S.ahLow[id] = { c = c, at = prev and prev.at or now }
    end
  end
  return k
end

-- Totals -----------------------------------------------------------------------------------------------------------------------
-- Sum a list of nights: uses priced now, with how many uses had no price, the part lost to deaths, items, bosses.
function B.Sum(nights)
  local r = { total = 0, uses = 0, unpriced = 0, items = {}, bosses = {}, deaths = 0, lost = 0, lostUnpriced = 0,
    lostUnknown = 0, blindDeaths = 0, nights = #nights }
  local priceCache = {}
  local function price(id)
    if priceCache[id] == nil then priceCache[id] = B.Price(id) or false end
    return priceCache[id] or nil
  end
  for _, night in ipairs(nights) do
    for id, n in pairs(night.items) do
      r.uses = r.uses + n
      local it = r.items[id] or { id = id, n = 0, value = 0, unpriced = 0 }
      r.items[id] = it
      it.n = it.n + n
      local p = price(id)
      if p then it.value = it.value + p * n; r.total = r.total + p * n
      else it.unpriced = it.unpriced + n; r.unpriced = r.unpriced + n end
    end
    for boss, items in pairs(night.bosses) do
      local b = r.bosses[boss] or { name = boss, value = 0, uses = 0, unpriced = 0 }
      r.bosses[boss] = b
      for id, n in pairs(items) do
        b.uses = b.uses + n
        local p = price(id)
        if p then b.value = b.value + p * n else b.unpriced = b.unpriced + n end
      end
    end
    for _, d in ipairs(night.deaths) do
      r.deaths = r.deaths + 1
      if d.blind then r.blindDeaths = r.blindDeaths + 1 end
      r.lostUnknown = r.lostUnknown + (d.unknown or 0)
      for id, n in pairs(d.lost) do
        local p = price(id)
        if p then r.lost = r.lost + p * n else r.lostUnpriced = r.lostUnpriced + n end
      end
    end
  end
  local list = {}
  for _, it in pairs(r.items) do list[#list + 1] = it end
  table.sort(list, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    if a.n ~= b.n then return a.n > b.n end
    return a.id < b.id
  end)
  r.list = list
  local bl = {}
  for _, b in pairs(r.bosses) do bl[#bl + 1] = b end
  table.sort(bl, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.name < b.name
  end)
  r.bossList = bl
  return r
end

-- Start of this raid week. The client's weekly reset when it tells, else Tuesday 15:00 UTC.
function B.WeekStart(now)
  now = now or B.Clock()
  local f = C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset
  if f then
    local ok, secs = pcall(f)
    if ok and num(secs) and secs > 0 and secs <= WEEK then return now + math.floor(secs) - WEEK end
  end
  return now - ((now - RESET_ANCHOR) % WEEK)
end

function B.NightsSince(t)
  local out = {}
  for _, n in ipairs(B.char.nights) do if n.start >= t then out[#out + 1] = n end end
  return out
end

-- The night shown as "tonight": the open one (if it has not gone idle).
function B.Tonight(now)
  local n = B.OpenNight()
  if n and (now or B.Clock()) - n.last <= B.DEFAULTS.idle then return n end
end

-- The plan: your usual use per item and what you carry ------------------------------------------------------------------------------
local function median(list)
  table.sort(list)
  local k = #list
  if k == 0 then return 0 end
  if k % 2 == 1 then return list[(k + 1) / 2] end
  return math.ceil((list[k / 2] + list[k / 2 + 1]) / 2)
end

-- usual[id] over the last nights (unused nights count as 0); nil and the night count when fewer than 3 nights
function B.Usual()
  local nights = {}
  for i = #B.char.nights, 1, -1 do
    local n = B.char.nights[i]
    if next(n.items) ~= nil then nights[#nights + 1] = n end
    if #nights >= USUAL_NIGHTS then break end
  end
  if #nights < 3 then return nil, #nights end
  local ids = {}
  for _, n in ipairs(nights) do for id in pairs(n.items) do ids[id] = true end end
  local usual = {}
  for id in pairs(ids) do
    if B.Tracked(id) then
      local l = {}
      for _, n in ipairs(nights) do l[#l + 1] = n.items[id] or 0 end
      local m = median(l)
      if m > 0 then usual[id] = m end
    end
  end
  return usual, #nights
end

function B.Plan()
  local usual, count = B.Usual()
  local p = { nights = count }
  if not usual then p.enough = false; return p end
  p.enough = true
  p.have, p.want, p.cost, p.unpriced, p.unreadable, p.short = 0, 0, 0, 0, 0, {}
  for id, want in pairs(usual) do
    local have = B.Count(id)
    p.want = p.want + want
    if have == nil then
      p.unreadable = p.unreadable + 1
    else
      p.have = p.have + math.min(have, want)
      if have < want then
        local miss = want - have
        local price = B.Price(id)
        p.short[#p.short + 1] = { id = id, n = miss, value = price and price * miss or nil }
        if price then p.cost = p.cost + price * miss else p.unpriced = p.unpriced + miss end
      end
    end
  end
  table.sort(p.short, function(a, b)
    if (a.value or -1) ~= (b.value or -1) then return (a.value or -1) > (b.value or -1) end
    return a.id < b.id
  end)
  p.gph, p.hours, p.segs = B.GoldPerHour()
  return p
end

function B.PlanText(p)
  p = p or B.Plan()
  if not p.enough then
    return string.format("Next raid: not enough data yet (%d of 3 nights with use) to know your usual.", p.nights)
  end
  if p.want == 0 then return "Next raid: no usual consumables yet." end
  local out = string.format("Next raid: you carry %d of your usual %d", p.have, p.want)
  if p.unreadable > 0 then out = out .. string.format(" (%s could not be read)", B.Plural(p.unreadable, "item")) end
  if #p.short == 0 then
    if p.unreadable > 0 then return out .. "." end
    return out .. ". Nothing to buy."
  end
  if p.cost > 0 then
    out = out .. string.format("; the shortfall costs about %s", B.Money(p.cost))
    if p.unpriced > 0 then out = out .. string.format(" plus %s with no price", B.Plural(p.unpriced, "item")) end
  else
    return out .. string.format("; the shortfall (%s) has no price yet.", B.Plural(p.unpriced, "item"))
  end
  if p.gph then
    local h = p.cost / p.gph
    local ht = h < 1 and string.format("%d min", math.max(1, math.floor(h * 60 + 0.5))) or string.format("%.1f hours", h)
    out = out .. string.format("; at your own gold per hour (%s/h over %.1f h) that is about %s.", B.Money(p.gph), p.hours, ht)
  else
    out = out .. string.format("; your gold per hour: not enough data (%.1f h of play outside raids so far).", p.hours or 0)
  end
  return out
end

-- Gold per hour from your own play outside raids ------------------------------------------------------------------------------
-- Play time is the time between your own activity (money and bag changes), leaving out pauses over 5 minutes.
-- Income is money gained; mail, trades, the guild bank and the auction house are left out (they can be transfers).
local TRANSFER = { mail = true, trade = true, guildbank = true, auction = true }
local function transferOpen(now)
  for k in pairs(S.open) do if TRANSFER[k] then return true end end
  return S.transferUntil ~= nil and now < S.transferUntil
end

function B.FarmClose()
  local f = B.char and B.char.farm
  if not f or not f.cur then return end
  local cur = f.cur
  f.cur = nil
  if cur.secs >= 60 then
    f.segs[#f.segs + 1] = { at = cur.start, secs = cur.secs, copper = cur.copper }
    while #f.segs > MAX_SEGS do table.remove(f.segs, 1) end
  end
end

-- activity at wall time `now`; returns the current stretch or nil (inside a raid)
function B.FarmTick(now, where)
  if not B.char or B.Paused() then return nil end
  now = now or B.Clock()
  where = where or B.Where()
  local f = B.char.farm
  if not where or (where.inside and where.kind == "raid") then B.FarmClose(); return nil end
  local cur = f.cur
  if cur and now - cur.lastAct > FARM_SPLIT then B.FarmClose(); cur = nil end
  if not cur then
    cur = { start = now, lastAct = now, secs = 0, copper = 0 }
    f.cur = cur
    return cur
  end
  local d = now - cur.lastAct
  if d > 0 and d <= FARM_GAP then cur.secs = cur.secs + d end
  if d > 0 then cur.lastAct = now end
  return cur
end

function B.OnMoney(money)
  if not B.char then return end
  if money == nil and GetMoney then
    local ok, m = pcall(GetMoney)
    money = ok and m or nil
  end
  if not num(money) then return end
  local prev = S.money
  S.money = money
  if not prev then return end
  local delta = money - prev
  local cur = B.FarmTick()
  if cur and delta > 0 and not transferOpen(B.Now()) then cur.copper = cur.copper + delta end
end

-- copper per hour, hours behind it, stretches behind it; gph nil when not enough data
function B.GoldPerHour(now)
  now = now or B.Clock()
  local f = B.char.farm
  local secs, copper, k = 0, 0, 0
  local list = {}
  for _, s in ipairs(f.segs) do list[#list + 1] = s end
  if f.cur and f.cur.secs >= 60 then list[#list + 1] = { at = f.cur.start, secs = f.cur.secs, copper = f.cur.copper } end
  for _, s in ipairs(list) do
    if now - s.at <= FARM_DAYS * 86400 then secs, copper, k = secs + s.secs, copper + s.copper, k + 1 end
  end
  local hours = secs / 3600
  if k < FARM_MIN_SEGS or hours < FARM_MIN_HOURS or copper <= 0 then return nil, hours, k end
  return copper / hours, hours, k
end

-- Text ---------------------------------------------------------------------------------------------------------------------------
function B.TotalText(r)
  local out = B.Money(r.total)
  if r.uses == 0 then return "nothing used" end
  if r.unpriced > 0 then
    if r.total == 0 then out = "price unknown" end
    out = out .. string.format(" (%s with no price)", B.Plural(r.unpriced, "use"))
  end
  return out
end

-- "12g 50s", "price unknown", "12g 50s + 3 unpriced"
function B.ValueText(value, unpriced)
  if unpriced == 0 then return B.Money(value) end
  if value == 0 then return "price unknown" end
  return B.Money(value) .. string.format(" + %d unpriced", unpriced)
end

function B.DeathText(r)
  if r.deaths == 0 then return "no deaths" end
  local lost
  if r.lost > 0 then lost = B.Money(r.lost) .. " lost to deaths"
  elseif r.lostUnpriced > 0 then lost = "lost to deaths: price unknown"
  elseif r.lostUnknown > 0 or r.blindDeaths > 0 then lost = "lost to deaths: unknown"
  else lost = "no buffs lost" end
  local out = string.format("%s, %s", B.Plural(r.deaths, "death"), lost)
  local extra = {}
  if r.lostUnpriced > 0 then extra[#extra + 1] = B.Plural(r.lostUnpriced, "buff") .. " with no price" end
  if r.lostUnknown > 0 then extra[#extra + 1] = B.Plural(r.lostUnknown, "buff") .. " unknown" end
  if r.blindDeaths > 0 then extra[#extra + 1] = (r.blindDeaths == 1 and "1 death" or (r.blindDeaths .. " deaths")) .. " with buffs unreadable: unknown" end
  if #extra > 0 then out = out .. " (" .. table.concat(extra, "; ") .. ")" end
  return out
end

-- Lines for one period: total, deaths, top items, per boss.
function B.PeriodLines(title, nights, opts)
  opts = opts or {}
  local pre = opts.indent or ""
  local out = {}
  if #nights == 0 then out[1] = pre .. title .. ": no raid nights."; return out end
  local r = B.Sum(nights)
  out[#out + 1] = string.format("%s%s: %s; %s.", pre, title, B.TotalText(r), B.DeathText(r))
  local top = opts.top or 5
  for i, it in ipairs(r.list) do
    if i > top then out[#out + 1] = string.format("%s   and %d more", pre, #r.list - top); break end
    local val = it.unpriced > 0 and (it.value > 0 and (B.Money(it.value) .. " + ") or "") .. "price unknown" or B.Money(it.value)
    out[#out + 1] = string.format("%s   %dx %s: %s", pre, it.n, B.ItemName(it.id), val)
  end
  if opts.bosses ~= false and #r.bossList > 0 and not (#r.bossList == 1 and r.bossList[1].name == "Between bosses") then
    local parts = {}
    for _, b in ipairs(r.bossList) do
      parts[#parts + 1] = b.name .. " " .. B.ValueText(b.value, b.unpriced)
    end
    out[#out + 1] = pre .. "   By boss: " .. table.concat(parts, ", ")
  end
  return out, r
end

function B.NightTitle(n)
  local when = date("%a %d %b", n.start)
  local inst = table.concat(n.insts, ", ")
  return string.format("%s, %s", when, inst)
end

function B.ReportLines(now)
  now = now or B.Clock()
  local out = {}
  local tonight = B.Tonight(now)
  if tonight then
    for _, l in ipairs(B.PeriodLines("Tonight (" .. table.concat(tonight.insts, ", ") .. ")", { tonight })) do out[#out + 1] = l end
  else
    out[#out + 1] = "Tonight: no raid night going. It starts with your first consumable inside a raid or dungeon."
  end
  out[#out + 1] = ""
  for _, l in ipairs(B.PeriodLines("This raid week", B.NightsSince(B.WeekStart(now)), { top = 6 })) do out[#out + 1] = l end
  out[#out + 1] = ""
  out[#out + 1] = "Last nights:"
  local shown = 0
  for i = #B.char.nights, 1, -1 do
    local n = B.char.nights[i]
    if n ~= tonight then
      for _, l in ipairs(B.PeriodLines(B.NightTitle(n), { n }, { top = 3, indent = "   " })) do out[#out + 1] = l end
      shown = shown + 1
      if shown >= 6 then break end
    end
  end
  if shown == 0 then out[#out + 1] = "   none yet" end
  out[#out + 1] = ""
  local plan = B.Plan()
  out[#out + 1] = B.PlanText(plan)
  if plan.enough and plan.short and #plan.short > 0 then
    local parts = {}
    for i, s in ipairs(plan.short) do
      if i > 6 then break end
      parts[#parts + 1] = string.format("%dx %s", s.n, B.ItemName(s.id))
    end
    out[#out + 1] = "   To buy: " .. table.concat(parts, ", ")
  end
  return out
end

function B.PriceLines()
  local out = {}
  local used = {}
  for _, n in ipairs(B.char.nights) do for id in pairs(n.items) do used[id] = true end end
  local ids = {}
  for id in pairs(used) do ids[#ids + 1] = id end
  table.sort(ids, function(a, b) return B.ItemName(a) < B.ItemName(b) end)
  for _, id in ipairs(ids) do out[#out + 1] = string.format("   %s: %s", B.ItemName(id), B.PriceText(id)) end
  return out
end

-- Slash ----------------------------------------------------------------------------------------------------------------------------
local function help()
  local c = B.CMD
  say("v" .. B.VERSION .. "  " .. c .. "  the report window  ·  " .. c .. " report  the same in your chat window (only you see it)")
  say(c .. " price <item link> <gold>  your own price (used only when no auction price is known)  ·  " .. c .. " price <item link> clear")
  say(c .. " prices  ·  " .. c .. " add <item link>  ·  " .. c .. " remove <item link>  ·  " .. c .. " list")
  say(c .. " outside on|off  also count outside raids and dungeons (off)  ·  " .. c .. " end  end tonight's night now")
  say(c .. " status  ·  " .. c .. " forget  (type it twice: this character's nights)  ·  " .. c .. " off|on  pause on this character")
end
B.Help = help

function B.Status()
  local tracked = #B.TrackedList()
  local src = B.AuctionatorPrice(13446) and "Auctionator loaded" or ((rawget(_G, "Auctionator") and "Auctionator loaded (no price for a sample item)") or "Auctionator not loaded")
  say(string.format("%s; %s counted; %s kept; %s.", B.Paused() and "paused on this character" or "on",
    B.Plural(tracked, "consumable"), B.Plural(#B.char.nights, "night"), src))
  say("Outside raids and dungeons: " .. (B.char.outside and "counted" or "not counted") .. ".")
  local gph, hours, k = B.GoldPerHour()
  if gph then say(string.format("Your gold per hour outside raids: %s (%.1f h over %s).", B.Money(gph), hours, B.Plural(k, "stretch", "stretches")))
  else say(string.format("Your gold per hour outside raids: not enough data (%.1f h, %s).", hours or 0, B.Plural(k or 0, "stretch", "stretches"))) end
end

function B.Slash(msg)
  if not B.char then return end
  local raw = str(msg) or ""
  raw = raw:match("^%s*(.-)%s*$")
  local cmd, rest = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd ~= "forget" then S.forgetAt = nil end
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then
    B.char.paused = true; S.death = nil
    if B.HideWindow then B.HideWindow() end
    say("paused on this character: nothing is counted. " .. B.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    B.char.paused = nil; S.last = nil; B.Resync(); say("on again for this character.")
  elseif cmd == "status" then B.Status()
  elseif cmd == "report" then
    if B.Paused() then say("paused – " .. B.CMD .. " on to resume") end
    for _, l in ipairs(B.ReportLines()) do if l ~= "" then say(l) end end
  elseif cmd == "prices" then
    local lines = B.PriceLines()
    if #lines == 0 then say("no consumables used yet.") end
    for _, l in ipairs(lines) do say(l) end
  elseif cmd == "price" then
    local id = B.IdFrom(rest)
    if not id then say("which item? " .. B.CMD .. " price <item link> <gold>, for example 2.5 or 2g 50s"); return end
    local after = rest:match("|h|r%s*(.*)$") or rest:match("^%s*item:%d+%s*(.*)$") or rest:match("^%s*%d+%s+(.*)$") or ""
    if after:lower() == "clear" then B.SetTyped(id, nil); say("your price for " .. B.ItemName(id) .. " cleared."); return end
    local c = B.ParseMoney(after)
    if not c or c <= 0 then say("how much? for example " .. B.CMD .. " price <item link> 2.5 (gold) or 2g 50s"); return end
    if not B.Tracked(id) then say(B.ItemName(id) .. " is not counted; " .. B.CMD .. " add <item link> first."); return end
    if not B.SetTyped(id, c) then say("that price could not be kept (too large, or too many realms with prices)."); return end
    local p, src = B.Price(id)
    local note = (src ~= "typed" and p) and (" Burnbook uses " .. B.PriceText(id) .. " while that is known.") or ""
    say("your price for " .. B.ItemName(id) .. ": " .. B.Money(c) .. "." .. note)
  elseif cmd == "add" or cmd == "remove" then
    local id = B.IdFrom(rest)
    if not id then say("which item? " .. B.CMD .. " " .. cmd .. " <item link>"); return end
    if cmd == "add" then
      B.db.removed[id] = nil
      if not B.ITEMS[id] then
        local c = 0
        for _ in pairs(B.db.extra) do c = c + 1 end
        if not B.db.extra[id] and c >= MAX_EXTRA then say("the list of added items is full."); return end
        B.db.extra[id] = B.db.extra[id] or B.GuessCat(id)
        local name = rest:match("|h%[(.-)%]|h")
        if name then B.db.names[id] = name:sub(1, 80) end
      end
      B.InvalidateTracked()
      B.LearnSpells()
      say(B.ItemName(id) .. " is counted from now on.")
    else
      if B.ITEMS[id] then B.db.removed[id] = true else B.db.extra[id] = nil end
      B.InvalidateTracked()
      B.LearnSpells()
      say(B.ItemName(id) .. " is no longer counted (nights already recorded keep it).")
    end
    S.last = nil; B.Resync()
    changed("list")
  elseif cmd == "list" then
    local by = {}
    for _, id in ipairs(B.TrackedList()) do
      local cat = B.Tracked(id)
      by[cat] = by[cat] or {}
      table.insert(by[cat], B.ItemName(id))
    end
    for _, cat in ipairs(B.CATS) do
      if by[cat] then table.sort(by[cat]); say((B.CAT_NAMES[cat] or cat) .. ": " .. table.concat(by[cat], ", ")) end
    end
  elseif cmd == "outside" then
    local a = rest:lower()
    if a == "on" then B.char.outside = true elseif a == "off" then B.char.outside = nil end
    say("uses outside raids and dungeons are " .. (B.char.outside and "counted" or "not counted") .. ".")
  elseif cmd == "end" then
    local n = B.EndNight(B.Clock())
    say(n and "tonight's night is ended; the next use starts a new one." or "no night going.")
  elseif cmd == "forget" then
    local now = B.Now()
    if S.forgetAt and now - S.forgetAt <= 15 then
      S.forgetAt = nil
      B.char.nights = {}
      changed("night")
      say("this character's nights are forgotten.")
    else
      S.forgetAt = now
      say("type " .. B.CMD .. " forget again within 15 seconds to forget this character's " .. B.Plural(#B.char.nights, "night") .. ".")
    end
  elseif cmd == "" or cmd == "show" then
    if B.Paused() then say("paused – " .. B.CMD .. " on to resume"); return end
    if B.ToggleWindow then B.ToggleWindow() end
  else help() end
end

-- Is a slash command free (not used by the game or another addon)?
function B.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= B.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "BURNBOOK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Saved data -------------------------------------------------------------------------------------------------------------------------
local function cleanCounts(t, limit)
  local out, c = {}, 0
  if type(t) ~= "table" then return out end
  for id, n in pairs(t) do
    if c >= limit then break end
    if num(id) and id > 0 and id < 1e7 and id == math.floor(id) and num(n) and n > 0 and n < 1e6 then
      out[id] = math.floor(n); c = c + 1
    end
  end
  return out
end

local POINTS = { CENTER = true, TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, TOPLEFT = true, TOPRIGHT = true,
  BOTTOMLEFT = true, BOTTOMRIGHT = true }

function B.CleanDB(db)
  local out = { seen = {}, typed = {}, extra = {}, removed = {}, names = {} }
  if type(db) ~= "table" then return out end
  for _, kind in ipairs({ "seen", "typed" }) do
    local realms = 0
    if type(db[kind]) == "table" then
      for realm, t in pairs(db[kind]) do
        if realms >= MAX_REALMS then break end
        if type(realm) == "string" and #realm <= 100 and type(t) == "table" then
          local nt, c = {}, 0
          for id, e in pairs(t) do
            if c >= MAX_PRICES then break end
            if num(id) and id > 0 and id < 1e7 and type(e) == "table" and sanePrice(e.c) and num(e.t) and e.t >= 0 and e.t < 1e11 then
              nt[id] = { c = math.floor(e.c), t = e.t }; c = c + 1
            end
          end
          out[kind][realm] = nt; realms = realms + 1
        end
      end
    end
  end
  local c = 0
  if type(db.extra) == "table" then
    for id, cat in pairs(db.extra) do
      if c >= MAX_EXTRA then break end
      if num(id) and id > 0 and id < 1e7 and not B.ITEMS[id] then
        local ok = false
        for _, k in ipairs(B.CATS) do if cat == k then ok = true end end
        out.extra[id] = ok and cat or "other"; c = c + 1
      end
    end
  end
  if type(db.removed) == "table" then
    for id, v in pairs(db.removed) do if num(id) and B.ITEMS[id] and v == true then out.removed[id] = true end end
  end
  if type(db.names) == "table" then
    for id, v in pairs(db.names) do if out.extra[id] and type(v) == "string" then out.names[id] = v:sub(1, 80) end end
  end
  local p = db.pos
  if type(p) == "table" and type(p.point) == "string" and POINTS[p.point] and num(p.x) and num(p.y)
      and math.abs(p.x) < 5000 and math.abs(p.y) < 5000 then
    out.pos = { point = p.point, rel = (type(p.rel) == "string" and POINTS[p.rel]) and p.rel or p.point, x = p.x, y = p.y }
  end
  return out
end

local function cleanNight(n)
  if type(n) ~= "table" or not num(n.start) or not num(n.last) or n.start < 0 or n.last < n.start or n.last > 1e11 then return nil end
  local out = { start = n.start, last = n.last, insts = {}, items = cleanCounts(n.items, MAX_ITEMS), bosses = {}, deaths = {} }
  if num(n.ended) and n.ended >= n.start and n.ended < 1e11 then out.ended = n.ended end
  if num(n.logout) and n.logout >= n.start and n.logout < 1e11 then out.logout = n.logout end
  if type(n.insts) == "table" then
    for _, name in ipairs(n.insts) do
      if type(name) == "string" and #out.insts < MAX_INSTS then out.insts[#out.insts + 1] = name:sub(1, 80) end
    end
  end
  if #out.insts == 0 then out.insts[1] = "?" end
  if type(n.bosses) == "table" then
    local c = 0
    for boss, items in pairs(n.bosses) do
      if c >= MAX_BOSSES then break end
      if type(boss) == "string" and #boss <= 80 then out.bosses[boss] = cleanCounts(items, MAX_ITEMS); c = c + 1 end
    end
  end
  if type(n.deaths) == "table" then
    for _, d in ipairs(n.deaths) do
      if #out.deaths >= MAX_DEATHS then break end
      if type(d) == "table" and num(d.t) then
        out.deaths[#out.deaths + 1] = { t = d.t, boss = (type(d.boss) == "string") and d.boss:sub(1, 80) or nil,
          lost = cleanCounts(d.lost, 40), unknown = (num(d.unknown) and d.unknown >= 0 and d.unknown < 100) and math.floor(d.unknown) or 0,
          blind = d.blind == true or nil }
      end
    end
  end
  return out
end

function B.CleanChar(c)
  local out = { nights = {}, lastUsed = {}, farm = { segs = {} } }
  if type(c) ~= "table" then return out end
  out.paused = c.paused == true or nil
  out.outside = c.outside == true or nil
  local bo = c.boss
  if type(bo) == "table" and type(bo.name) == "string" and bo.name ~= "" and #bo.name <= 60 and num(bo.at) and bo.at >= 0 and bo.at < 1e11 then
    out.boss = { name = bo.name, at = bo.at }
  end
  if type(c.nights) == "table" then
    local list = {}
    for _, n in ipairs(c.nights) do
      local cn = cleanNight(n)
      if cn then list[#list + 1] = cn end
    end
    table.sort(list, function(a, b) return a.start < b.start end)
    -- only the newest night may still be open
    for i = 1, #list - 1 do if not list[i].ended then list[i].ended = list[i].last end end
    while #list > MAX_NIGHTS do table.remove(list, 1) end
    out.nights = list
  end
  if type(c.lastUsed) == "table" then
    local k = 0
    for id, t in pairs(c.lastUsed) do
      if k >= 400 then break end
      if num(id) and id > 0 and id < 1e7 and num(t) and t >= 0 and t < 1e11 then out.lastUsed[id] = t; k = k + 1 end
    end
  end
  local f = c.farm
  if type(f) == "table" then
    if type(f.segs) == "table" then
      for _, s in ipairs(f.segs) do
        if type(s) == "table" and num(s.at) and num(s.secs) and num(s.copper) and s.secs >= 0 and s.secs < 1e7
            and s.copper >= 0 and s.copper < 1e11 then
          out.farm.segs[#out.farm.segs + 1] = { at = s.at, secs = s.secs, copper = s.copper }
        end
      end
      while #out.farm.segs > MAX_SEGS do table.remove(out.farm.segs, 1) end
    end
    local cur = f.cur
    if type(cur) == "table" and num(cur.start) and num(cur.lastAct) and num(cur.secs) and num(cur.copper)
        and cur.secs >= 0 and cur.secs < 1e7 and cur.copper >= 0 and cur.copper < 1e11 and cur.lastAct >= cur.start then
      out.farm.cur = { start = cur.start, lastAct = cur.lastAct, secs = cur.secs, copper = cur.copper }
    end
  end
  return out
end

-- Login: an open night carries on after a /reload or a short disconnect; otherwise it ended when you logged out.
function B.RestoreNight(now)
  local n = B.OpenNight()
  if not n then return end
  if n.logout then
    if now - n.logout > B.DEFAULTS.resume or now < n.logout then B.EndNight(n.logout); return end
    n.logout = nil
  end
  if now - n.last > B.DEFAULTS.idle then B.EndNight(n.last) end
end

function B.Init()
  BurnbookDB = B.CleanDB(rawget(_G, "BurnbookDB"))
  B.db = BurnbookDB
  B.InvalidateTracked()
  BurnbookCharDB = B.CleanChar(rawget(_G, "BurnbookCharDB"))
  B.char = BurnbookCharDB
  B.RestoreNight(B.Clock())
  B.LearnSpells()
  S.quietUntil = B.Now() + B.DEFAULTS.quiet
  S.last = nil
  if GetMoney then local ok, m = pcall(GetMoney); S.money = (ok and num(m)) and m or nil end
  SLASH_BURNBOOK1 = "/burnbook"
  if B.SlashFree("/burn") then SLASH_BURNBOOK2 = "/burn"; B.CMD = "/burn" else SLASH_BURNBOOK2 = nil; B.CMD = "/burnbook" end
  SlashCmdList.BURNBOOK = B.Slash
  if B.InitUI then B.InitUI() end
end

-- Events --------------------------------------------------------------------------------------------------------------------------------
function B.OnEvent(_, e, a1, a2, a3)
  if e == "PLAYER_LOGIN" then B.Init(); return end
  if not B.char then return end
  local now = B.Now()
  if B.OPEN[e] then S.open[B.OPEN[e]] = true; return end
  if B.CLOSE[e] then
    local k = B.CLOSE[e]
    S.open[k] = nil
    S.graceUntil = now + B.DEFAULTS.grace   -- the bag change of a sale or a letter can land just after the window closes
    if TRANSFER[k] then S.transferUntil = now + B.DEFAULTS.grace end
    B.Resync()   -- take the bags as they are now
    return
  end
  if e == "BAG_UPDATE_DELAYED" then
    if S.last == nil then B.Resync() else B.Scan(now) end
    B.FarmTick()
  elseif e == "ITEM_LOCK_CHANGED" then
    if cursorHasItem() then S.cursorBusy = true end
  elseif e == "DELETE_ITEM_CONFIRM" then
    S.deleteAt = now
  elseif e == "PLAYER_MONEY" then B.OnMoney()
  elseif e == "UNIT_AURA" then
    if not secret(a1) and a1 == "player" then B.OnAura() end
  elseif e == "UNIT_SPELLCAST_SUCCEEDED" then
    -- your own Feed Pet (unit, cast GUID, spell ID): the next food drop is the pet's
    if not secret(a1) and a1 == "player" and not secret(a3) and num(a3) and B.FEED_PET[a3] then S.feedAt = now end
  elseif e == "PLAYER_DEAD" then B.OnDead()
  elseif e == "ENCOUNTER_START" then
    local name = str(a2)
    if not name or name == "" then name = num(a1) and ("Boss " .. a1) or "A boss" end
    S.boss = name:sub(1, 60)
    B.char.boss = { name = S.boss, at = B.Clock() }   -- kept through a /reload during the fight
  elseif e == "ENCOUNTER_END" then S.boss = nil; B.char.boss = nil
  elseif e == "PLAYER_ENTERING_WORLD" then
    -- after a /reload, or a release and run back, while the fight goes on, uses still belong to that boss
    if B.EncounterRunning() == true then
      local saved = B.char.boss
      if not S.boss and saved and B.Clock() - saved.at >= 0 and B.Clock() - saved.at <= 3600 then S.boss = saved.name end
    else
      S.boss = nil; B.char.boss = nil
    end
    S.open = {}   -- a loading screen closes every vendor, mail, bank or trade window; a missed close event must not pause counting
    S.cursorBusy = nil
    S.quietUntil = now + B.DEFAULTS.quiet
    B.Resync()
    local where = B.Where()
    if where and where.inside and where.kind == "raid" then B.FarmClose() end
    B.OnAura()
  elseif e == "PLAYER_REGEN_DISABLED" then S.combat = true; changed("combat")
  elseif e == "PLAYER_REGEN_ENABLED" then S.combat = false; changed("combat")
  elseif e == "PLAYER_LOGOUT" then
    local n = B.OpenNight()
    if n then n.logout = B.Clock() end
    B.FarmClose()
  elseif e == "COMMODITY_SEARCH_RESULTS_UPDATED" then B.OnCommodityResults(a1)
  elseif e == "ITEM_SEARCH_RESULTS_UPDATED" then B.OnItemResults(a1)
  elseif e == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" then B.OnBrowseResults()
  elseif e == "AUCTION_ITEM_LIST_UPDATE" then B.OnClassicList()
  end
end

B.EVENTS = { "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED",
  "DELETE_ITEM_CONFIRM", "PLAYER_MONEY", "PLAYER_DEAD", "ENCOUNTER_START", "ENCOUNTER_END", "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED", "COMMODITY_SEARCH_RESULTS_UPDATED", "ITEM_SEARCH_RESULTS_UPDATED", "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" }

B.frame = CreateFrame("Frame")
for _, e in ipairs(B.EVENTS) do B.frame:RegisterEvent(e) end
for e in pairs(B.OPEN) do B.frame:RegisterEvent(e) end
for e in pairs(B.CLOSE) do B.frame:RegisterEvent(e) end
-- only your own buffs
if B.frame.RegisterUnitEvent then B.frame:RegisterUnitEvent("UNIT_AURA", "player") else B.frame:RegisterEvent("UNIT_AURA") end
if B.frame.RegisterUnitEvent then B.frame:RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED", "player")
else B.frame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED") end
-- the classic auction list, if this client still sends it (registering an unknown event is an error on 12.x)
pcall(B.frame.RegisterEvent, B.frame, "AUCTION_ITEM_LIST_UPDATE")
B.frame:SetScript("OnEvent", B.OnEvent)
