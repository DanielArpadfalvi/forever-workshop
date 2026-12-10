-- Patchbook: what changed without a patch note?
-- Forever changes vendor sell prices, merchant prices and recipes in hotfixes, often without a note (Golem Hearts
-- 2g 50s -> 50s, Iron Grenades 5s -> 1s 25c, crafted armor). Patchbook remembers what your own client showed:
-- the vendor sell price, item level and required level of every item you carry or look at, the prices of every
-- merchant and trainer you open, and the materials of every recipe in your profession window. When a value is
-- different later, and stays different on a second read, it goes into a dated log. Changes that cost you (an item
-- you hold now sells for less, a merchant or trainer you use, your own recipes) get one line in chat the next time
-- you open a merchant, bank, auction house or mailbox, never at login and never in combat. /pb shows the log, and
-- the report is a Markdown table you can paste on the forums. Nothing is shipped: it learns from the moment you
-- install it. Reputation and rank discounts (the whole merchant moving by 5-20%) are recognised and not reported.
Patchbook = {}
local P = Patchbook
P.VERSION = "0.1.2"
P.CONFIRM_SECS = 2        -- a new value must be read again at least this much later (or in a later session)
P.PRICED = 20             -- copper: cheaper merchant items are left out of the discount test (rounding)
P.JOURNAL_MAX = 500
P.ITEMS_MAX = 20000
P.CHAT_MAX = 3            -- chat lines per delivery, the rest is "+N more"

local defaults = { alerts = true, auto = true, tooltip = true, sound = false }

P.CMD = "/pb"
-- Messages say "/pb"; when another addon owns /pb, they say "/patchbook" instead.
local function print_(msg)
  if P.CMD ~= "/pb" then msg = msg:gsub("/pb", P.CMD) end
  DEFAULT_CHAT_FRAME:AddMessage("|cffe0b060Patchbook|r " .. msg)
end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
P.plural = plural
P.print = print_

local function secret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
P.Secret = secret
local function num(v) if type(v) == "number" and not secret(v) and v == v then return v end end
local function str(v) if type(v) == "string" and not secret(v) and v ~= "" then return v end end
local function now() return (GetTime and GetTime()) or 0 end
local function stamp() return (time and time()) or 0 end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end

-- ---------------------------------------------------------------------------------------------------------------
-- API wrappers: the Forever client (12.x engine) moved many of these into C_ namespaces.
function P.ItemInfo(id)
  local f = GetItemInfo or (C_Item and C_Item.GetItemInfo)
  if not f or not id then return nil end
  local okk, name, _, _, ilvl, minLevel, _, _, _, _, _, sell = pcall(f, id)
  if not okk then return nil end
  name = str(name)
  if not name then return nil end
  return name, num(ilvl), num(minLevel), num(sell)
end

function P.ItemCount(id)
  local f = GetItemCount or (C_Item and C_Item.GetItemCount)
  if not f then return 0 end
  local okk, n = pcall(f, id, true)
  return okk and num(n) or 0
end

local function requestItem(id)
  local f = C_Item and C_Item.RequestLoadItemDataByID
  if f then pcall(f, id) end
end

function P.IdFromLink(link)
  link = str(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end

local function numSlots(bag)
  local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  if not f then return 0 end
  local okk, n = pcall(f, bag)
  return okk and num(n) or 0
end
local function slotLink(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local okk, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if okk and type(info) == "table" then
      local id = num(info.itemID)
      return id or P.IdFromLink(info.hyperlink)
    end
    return nil
  end
  if GetContainerItemLink then
    local okk, link = pcall(GetContainerItemLink, bag, slot)
    return okk and P.IdFromLink(link) or nil
  end
end

local function merchantItem(i)
  if GetMerchantItemInfo then
    local okk, name, _, price, qty, avail, _, _, ext = pcall(GetMerchantItemInfo, i)
    if okk then return str(name), num(price), num(qty), num(avail), ext end
    return nil
  end
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local okk, m = pcall(C_MerchantFrame.GetItemInfo, i)
    if okk and type(m) == "table" then return str(m.name), num(m.price), num(m.stackCount), num(m.numAvailable), m.hasExtendedCost end
  end
end

-- The NPC you are talking to: "npc:<creature id>" when the client gives it, otherwise name and zone.
function P.NpcKey()
  local name = UnitName and str(UnitName("npc"))
  if not name then return nil end
  local zone = GetZoneText and str(GetZoneText()) or "?"
  local guid = UnitGUID and str(UnitGUID("npc"))
  if guid then
    local kind, id = guid:match("^(%a+)%-[^-]*%-[^-]*%-[^-]*%-[^-]*%-(%d+)")
    if (kind == "Creature" or kind == "Vehicle") and tonumber(id) then return "npc:" .. id, name, zone end
  end
  return name .. "|" .. zone, name, zone
end

-- ---------------------------------------------------------------------------------------------------------------
-- The core rule: the first value is a baseline; a different value is only believed when it is read again later.
-- Returns "skip", "baseline", "same", "reverted", "pending" or "confirmed" (with the old value).
function P.Observe(rec, field, value)
  if value == nil then return "skip" end
  local cur = rec[field]
  if cur == nil then rec[field] = value; return "baseline" end
  local pend = type(rec.pend) == "table" and rec.pend[field] or nil
  if value == cur then
    if pend then rec.pend[field] = nil; if next(rec.pend) == nil then rec.pend = nil end; return "reverted" end
    return "same"
  end
  if pend and pend.v == value and (pend.s ~= P.session or now() - (pend.at or 0) >= P.CONFIRM_SECS) then
    rec.pend[field] = nil
    if next(rec.pend) == nil then rec.pend = nil end
    rec[field] = value
    return "confirmed", cur
  end
  if not pend or pend.v ~= value then
    if type(rec.pend) ~= "table" then rec.pend = {} end
    rec.pend[field] = { v = value, at = now(), s = P.session }
    P.ScheduleRecheck()
  end
  return "pending"
end

-- ---------------------------------------------------------------------------------------------------------------
-- The log.
local KIND = { p = "sell", il = "ilvl", rl = "req" }
P.KIND_NAME = { sell = "Sell price", ilvl = "Item level", req = "Required level", buy = "Merchant", train = "Trainer", recipe = "Recipe" }

function P.Watched(id) return id ~= nil and P.db.watch[id] ~= nil end

-- Does this change cost or concern you? Those get a chat line; the rest is only logged.
function P.Concerns(e)
  if e.maybe then return false end
  if e.k == "sell" or e.k == "ilvl" or e.k == "req" then return e.own == true or P.Watched(e.id) end
  return true
end

local function indexEntry(e)
  if e.id then
    P.byItem[e.id] = P.byItem[e.id] or {}
    table.insert(P.byItem[e.id], e)
  end
end
function P.Reindex()
  P.byItem = {}
  for _, e in ipairs(P.db.journal) do indexEntry(e) end
end

function P.AddChange(e)
  e.t = stamp()
  e.n = e.n or "?"
  P.db.nextId = (P.db.nextId or 0) + 1
  e.no = P.db.nextId
  if e.k == "sell" and e.id then
    local held = P.ItemCount(e.id)
    if held > 0 then e.h = held; e.loss = ((e.o or 0) - (e.v or 0)) * held end
  end
  table.insert(P.db.journal, e)
  while #P.db.journal > P.JOURNAL_MAX do table.remove(P.db.journal, 1) end
  if #P.db.journal == P.JOURNAL_MAX then P.Reindex() else indexEntry(e) end
  if P.Concerns(e) then e.q = true end
  if P.OnChange then P.OnChange() end
  return e
end

-- ---------------------------------------------------------------------------------------------------------------
-- Items: sell price, item level, required level.
P.want = {}          -- [itemID] = context, waiting for GET_ITEM_INFO_RECEIVED
P.pendItems = {}     -- [itemID] = true, read again by the recheck timer

function P.SeeItem(id, ctx)
  id = num(id)
  if not id or not P.db or P.db.ignore[id] then return nil end
  ctx = ctx or {}
  local name, ilvl, minLevel, sell = P.ItemInfo(id)
  if not name then
    P.want[id] = ctx
    requestItem(id)
    return nil
  end
  P.want[id] = nil
  local rec = P.db.items[id]
  if type(rec) ~= "table" then rec = { t = stamp() }; P.db.items[id] = rec; P.itemCount = (P.itemCount or 0) + 1 end
  rec.n, rec.s = name, stamp()
  if ctx.own then rec.o = true end
  local out
  for _, field in ipairs({ "p", "il", "rl" }) do
    local val = (field == "p" and sell) or (field == "il" and ilvl) or minLevel
    local res, old = P.Observe(rec, field, val)
    if res == "confirmed" then
      out = P.AddChange({ k = KIND[field], id = id, n = name, o = old, v = val, w = ctx.where, own = rec.o })
    end
  end
  if rec.pend then P.pendItems[id] = true else P.pendItems[id] = nil end
  return out
end

function P.OnItemInfo(id, success)
  id = num(id)
  if not id or not P.db or P.Paused() then return end
  local ctx = P.want[id]
  if ctx and success ~= false and not inCombat() then P.SeeItem(id, ctx) end
end

-- Bags, equipped items and (when it is open) the bank.
function P.ScanBags()
  P.scanQueued = false
  if not P.db or P.Paused() then return 0 end
  if inCombat() then P.dirty = true; return 0 end
  P.dirty = false
  local seen, n = {}, 0
  local function see(id)
    if id and not seen[id] then seen[id] = true; n = n + 1; P.SeeItem(id, { own = true, where = "bags" }) end
  end
  for bag = 0, 5 do
    for slot = 1, numSlots(bag) do see(slotLink(bag, slot)) end
  end
  if P.bankOpen then
    for _, bag in ipairs({ -1, -3, 5, 6, 7, 8, 9, 10, 11, 12 }) do
      if bag > 5 or bag < 0 then for slot = 1, numSlots(bag) do see(slotLink(bag, slot)) end end
    end
  end
  if GetInventoryItemLink then
    for slot = 1, 19 do
      local okk, link = pcall(GetInventoryItemLink, "player", slot)
      if okk then see(P.IdFromLink(link)) end
    end
  end
  return n
end

function P.RequestScan()
  if P.scanQueued then return end
  P.scanQueued = true
  if C_Timer and C_Timer.After then C_Timer.After(1, P.ScanBags) else P.ScanBags() end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Merchants and trainers: price lists with a test for reputation or rank discounts.
local function buildFactors()
  local d = { 0, 0.05, 0.10, 0.15, 0.20 }
  local out = {}
  for _, a in ipairs(d) do
    for _, b in ipairs(d) do
      if a ~= b then out[#out + 1] = (1 - a) / (1 - b) end
    end
  end
  table.sort(out, function(x, y) return math.abs(x - 1) < math.abs(y - 1) end)
  return out
end
P.FACTORS = buildFactors()

local function fits(o, v, f) return math.abs(v - o * f) <= 1.5 + 0.01 * o end

-- Given the changed prices of one list ({o=, v=}) and the number of priced entries that did not change, find a
-- discount factor that explains them. Every priced entry must have moved (a discount moves all of them); all of
-- them must fit one factor, except at most one (or a quarter) that also really changed on the same visit.
-- Returns factor, matched set, matched count.
function P.Discount(changes, unchangedPriced)
  if (unchangedPriced or 0) > 0 then return nil end
  local priced = {}
  for _, c in ipairs(changes) do if (c.o or 0) >= P.PRICED then priced[#priced + 1] = c end end
  if #priced == 0 then return nil end
  local best, bestSet, bestN = nil, nil, 0
  for _, f in ipairs(P.FACTORS) do
    local set, n = {}, 0
    for _, c in ipairs(priced) do if fits(c.o, c.v, f) then set[c] = true; n = n + 1 end end
    if n > bestN then best, bestSet, bestN = f, set, n end
  end
  if not best then return nil end
  if bestN == #priced or (bestN >= 2 and (bestN >= 0.75 * #priced or #priced - bestN <= 1)) then return best, bestSet, bestN end
  return nil
end

-- One price list read from the game: list of { key=, id=, n=, v=, q= } (v = copper per item).
-- store = the saved record of this NPC ({ n=, z=, l = { [key] = rec } }).
function P.ComparePrices(store, list, kind)
  store.l = type(store.l) == "table" and store.l or {}
  local changes, unchangedPriced = {}, 0
  for _, it in ipairs(list) do
    local rec = store.l[it.key]
    if type(rec) == "table" and rec.v ~= nil then
      if rec.v ~= it.v then changes[#changes + 1] = { o = rec.v, v = it.v, it = it, rec = rec }
      elseif rec.v >= P.PRICED then unchangedPriced = unchangedPriced + 1 end
    end
  end
  local f, set, matched = P.Discount(changes, unchangedPriced)
  local discounted = f and (matched or 0) >= 2
  local added = {}
  for _, it in ipairs(list) do
    local rec = store.l[it.key]
    if type(rec) ~= "table" then rec = {}; store.l[it.key] = rec end
    rec.n, rec.q = it.n, it.q
    local isDisc = false
    if f and rec.v ~= nil and rec.v ~= it.v then
      -- items under P.PRICED take no part in finding the factor (rounding), but when a whole-merchant discount
      -- was found, a cheap item that moved by the same factor moved with it
      for _, c in ipairs(changes) do
        if c.rec == rec and (set[c] or (discounted and c.o < P.PRICED and fits(c.o, c.v, f))) then isDisc = true end
      end
    end
    if isDisc and discounted then
      rec.v, rec.pend = it.v, nil          -- your standing moved, not the price
    else
      local res, old = P.Observe(rec, "v", it.v)
      if res == "confirmed" then
        -- the stack size is "qty": "q" on a log entry means "queued for chat", and a stack size there sent
        -- every merchant change (also the quiet "maybe a discount" ones) to chat
        added[#added + 1] = P.AddChange({ k = kind, id = it.id, n = it.n, o = old, v = it.v, qty = it.q,
          npc = store.n, w = store.z, maybe = (isDisc and not discounted) or nil })
      end
    end
  end
  if discounted then store.f = f end
  return added, discounted and f or nil
end

function P.ScanMerchant()
  if not P.db or P.Paused() or inCombat() or not GetMerchantNumItems then return nil end
  local key, name, zone = P.NpcKey()
  if not key then return nil end
  local okk, count = pcall(GetMerchantNumItems)
  count = okk and num(count) or 0
  local list = {}
  for i = 1, count do
    local iname, price, qty, _, ext = merchantItem(i)
    local id = GetMerchantItemLink and P.IdFromLink((select(2, pcall(GetMerchantItemLink, i)))) or nil
    if id and iname and price and price > 0 and not ext then
      qty = (qty and qty > 0) and qty or 1
      list[#list + 1] = { key = id, id = id, n = iname, v = math.floor(price / qty * 100 + 0.5) / 100, q = qty }
    end
    if id then P.SeeItem(id, { where = name }) end
  end
  P.db.merch[key] = type(P.db.merch[key]) == "table" and P.db.merch[key] or {}
  local store = P.db.merch[key]
  store.n, store.z, store.s = name, zone, stamp()
  P.openList = { kind = "buy", key = key }
  return P.ComparePrices(store, list, "buy")
end

function P.ScanTrainer()
  if not P.db or P.Paused() or inCombat() or not GetNumTrainerServices then return nil end
  local key, name, zone = P.NpcKey()
  if not key then return nil end
  local okk, count = pcall(GetNumTrainerServices)
  count = okk and num(count) or 0
  local list = {}
  for i = 1, count do
    local ok1, sname, rank, category = pcall(GetTrainerServiceInfo, i)
    local ok2, cost = pcall(GetTrainerServiceCost, i)
    sname, rank, cost = ok1 and str(sname), ok1 and str(rank), ok2 and num(cost)
    if sname and category ~= "header" and cost and cost > 0 then
      local label = rank and (sname .. " (" .. rank .. ")") or sname
      list[#list + 1] = { key = label, n = label, v = cost, q = 1 }
    end
  end
  P.db.train[key] = type(P.db.train[key]) == "table" and P.db.train[key] or {}
  local store = P.db.train[key]
  store.n, store.z, store.s = name, zone, stamp()
  P.openList = { kind = "train", key = key }
  return P.ComparePrices(store, list, "train")
end

-- ---------------------------------------------------------------------------------------------------------------
-- Recipes: the materials of every recipe in the open profession window, as "i<itemID>x<count>" tokens.
local function token(id, name, count)
  if id then return "i" .. id .. "x" .. count end
  return "n" .. name .. "x" .. count
end

-- Returns { {name=, sig=} ... } and the profession name, or nil when nothing is readable.
function P.ReadRecipes()
  local out, prof = {}, nil
  if GetNumTradeSkills and GetTradeSkillInfo then
    if GetTradeSkillLine then local okk, n = pcall(GetTradeSkillLine); prof = okk and str(n) end
    local okk, count = pcall(GetNumTradeSkills)
    count = okk and num(count) or 0
    for i = 1, count do
      local ok1, rname, kind = pcall(GetTradeSkillInfo, i)
      rname = ok1 and str(rname)
      if rname and kind ~= "header" and kind ~= "subheader" then
        local ok2, nr = pcall(GetTradeSkillNumReagents, i)
        nr = ok2 and num(nr) or 0
        local toks, complete = {}, nr > 0
        for j = 1, nr do
          local ok3, mname, _, cnt = pcall(GetTradeSkillReagentInfo, i, j)
          mname, cnt = ok3 and str(mname), ok3 and num(cnt)
          local id
          if GetTradeSkillReagentItemLink then id = P.IdFromLink((select(2, pcall(GetTradeSkillReagentItemLink, i, j)))) end
          if (id or mname) and cnt then
            toks[#toks + 1] = token(id, mname, cnt)
            if id and mname then P.names[id] = mname end
          else complete = false end
        end
        if complete then table.sort(toks); out[#out + 1] = { name = rname, sig = table.concat(toks, ",") } end
      end
    end
  elseif C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeSchematic then
    if C_TradeSkillUI.GetBaseProfessionInfo then
      local okk, info = pcall(C_TradeSkillUI.GetBaseProfessionInfo)
      prof = okk and type(info) == "table" and str(info.professionName) or nil
    end
    local okk, ids = pcall(C_TradeSkillUI.GetAllRecipeIDs)
    if not okk or type(ids) ~= "table" then return out, prof end
    for _, rid in ipairs(ids) do
      local ok1, info = pcall(C_TradeSkillUI.GetRecipeInfo, rid)
      local rname = ok1 and type(info) == "table" and str(info.name)
      local ok2, sch = pcall(C_TradeSkillUI.GetRecipeSchematic, rid, false)
      if rname and ok2 and type(sch) == "table" and type(sch.reagentSlotSchematics) == "table" then
        local toks, complete = {}, false
        for _, slot in ipairs(sch.reagentSlotSchematics) do
          -- optional / finishing reagent slots (required = false) are not part of the recipe's materials
          if type(slot) == "table" and slot.required ~= false then
            local r = type(slot.reagents) == "table" and slot.reagents[1]
            local id, cnt = r and num(r.itemID), num(slot.quantityRequired)
            if id and cnt then
              toks[#toks + 1] = token(id, nil, cnt)
              if complete == false then complete = true end
            else complete = nil end
          end
        end
        if complete then table.sort(toks); out[#out + 1] = { name = rname, sig = table.concat(toks, ",") } end
      end
    end
  end
  return out, prof
end

function P.ScanRecipes()
  if not P.db or P.Paused() or inCombat() then return nil end
  local list, prof = P.ReadRecipes()
  prof = prof or "?"
  local added = {}
  for _, r in ipairs(list) do
    local key = prof .. ":" .. r.name
    local rec = P.db.recipes[key]
    if type(rec) ~= "table" then rec = {}; P.db.recipes[key] = rec end
    local res, old = P.Observe(rec, "r", r.sig)
    if res == "confirmed" then
      added[#added + 1] = P.AddChange({ k = "recipe", n = r.name, prof = prof, o = old, v = r.sig })
    end
  end
  P.openList = { kind = "recipe" }
  return added
end

-- "i2589x2,i2320x1" -> "2 Linen Cloth, 1 Coarse Thread"
function P.SigText(sig)
  if type(sig) ~= "string" then return "?" end
  local parts = {}
  for tok in sig:gmatch("[^,]+") do
    local kind, rest = tok:sub(1, 1), tok:sub(2)
    local what, cnt = rest:match("^(.*)x(%d+)$")
    if what then
      local name = what
      if kind == "i" then
        local id = tonumber(what)
        name = (id and (P.names[id] or (P.db.items[id] and P.db.items[id].n) or P.ItemInfo(id))) or ("item " .. what)
      end
      parts[#parts + 1] = cnt .. " " .. name
    end
  end
  return #parts > 0 and table.concat(parts, ", ") or "nothing"
end

-- ---------------------------------------------------------------------------------------------------------------
-- Text.
function P.Money(c)
  c = num(c) or 0
  local neg = c < 0
  c = math.floor(math.abs(c) + 0.5)
  local g, s, k = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "c" end
  return (neg and "-" or "") .. table.concat(out, " ")
end

-- Each price on a merchant may have a fraction of a copper (a stack of 5 for 1s is 20c each).
local function moneyEach(v)
  v = num(v) or 0
  if v ~= math.floor(v) and v < 100 then return string.format("%.1fc", v) end
  return P.Money(v)
end

function P.Percent(o, v)
  o, v = num(o), num(v)
  if not o or not v or o == 0 then return "" end
  local p = (v - o) / o * 100
  local r = p >= 0 and math.floor(p + 0.5) or -math.floor(-p + 0.5)
  return string.format(" (%s%d%%)", r > 0 and "+" or "", r)
end

function P.Day(t) return (date and t and date("%Y-%m-%d", t)) or "?" end

function P.Line(e)
  if e.k == "sell" then
    local s = string.format("%s: sells for %s, was %s%s", e.n, P.Money(e.v), P.Money(e.o), P.Percent(e.o, e.v))
    if e.h and e.h > 0 and e.loss and e.loss ~= 0 then
      s = s .. string.format(". You hold %d: %s%s", e.h, e.loss > 0 and "-" or "+", P.Money(math.abs(e.loss)))
    end
    return s
  elseif e.k == "ilvl" then
    return string.format("%s: item level %s, was %s", e.n, tostring(e.v), tostring(e.o))
  elseif e.k == "req" then
    return string.format("%s: requires level %s, was %s", e.n, tostring(e.v), tostring(e.o))
  elseif e.k == "buy" then
    local s = string.format("%s at %s: %s each, was %s%s", e.n, e.npc or "?", moneyEach(e.v), moneyEach(e.o), P.Percent(e.o, e.v))
    if e.maybe then s = s .. ", maybe only your reputation discount" end
    return s
  elseif e.k == "train" then
    local s = string.format("%s at %s: %s, was %s%s", e.n, e.npc or "?", P.Money(e.v), P.Money(e.o), P.Percent(e.o, e.v))
    if e.maybe then s = s .. ", maybe only your reputation discount" end
    return s
  elseif e.k == "recipe" then
    return string.format("%s (%s): now %s, was %s", e.n, e.prof or "?", P.SigText(e.v), P.SigText(e.o))
  end
  return tostring(e.n)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Delivery: never at login, never in combat; at the next merchant, bank, auction house, mailbox, trainer or
-- profession window, or when you type /pb.
function P.Queued()
  local out = {}
  for _, e in ipairs(P.db.journal) do if e.q then out[#out + 1] = e end end
  return out
end

function P.Unseen()
  local n = 0
  for _, e in ipairs(P.db.journal) do if (e.no or 0) > (P.db.seenUpTo or 0) and P.Concerns(e) then n = n + 1 end end
  return n
end

function P.MarkSeen() P.db.seenUpTo = P.db.nextId or 0 end

function P.Deliver(reason)
  if not P.db or P.Paused() or inCombat() then return 0 end
  local list = P.Queued()
  if #list == 0 then return 0 end
  for _, e in ipairs(list) do e.q = nil end
  if P.db.alerts then
    for i, e in ipairs(list) do
      if i > P.CHAT_MAX then print_("+" .. plural(#list - P.CHAT_MAX, "more change", "more changes") .. ": /pb"); break end
      print_("changed: " .. P.Line(e))
    end
    if P.db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081) end
  end
  if P.db.auto and not P.autoClosed and P.Show and P.Unseen() > 0 then P.Show(true) end
  return #list
end

-- ---------------------------------------------------------------------------------------------------------------
-- Rechecks: a pending value is read again a few seconds later (items always, a merchant or trainer while open).
function P.ScheduleRecheck()
  if P.recheckQueued or not (C_Timer and C_Timer.After) then return end
  P.recheckQueued = true
  C_Timer.After(P.CONFIRM_SECS + 1, P.Recheck)
end

function P.Recheck()
  P.recheckQueued = false
  if not P.db or P.Paused() then return end
  if inCombat() then P.dirty = true; return end
  local ids = {}
  for id in pairs(P.pendItems) do ids[#ids + 1] = id end
  for _, id in ipairs(ids) do P.SeeItem(id, {}) end
  if P.openList then
    if P.openList.kind == "buy" and P.merchantOpen then P.ScanMerchant()
    elseif P.openList.kind == "train" and P.trainerOpen then P.ScanTrainer()
    elseif P.openList.kind == "recipe" and P.tradeOpen then P.ScanRecipes() end
  end
  if P.merchantOpen or P.trainerOpen or P.tradeOpen then P.Deliver("recheck") end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Lookups for tooltips, /pb item and the report.
function P.ItemChanges(id)
  return (id and P.byItem[id]) or {}
end

function P.TooltipLines(id)
  if not P.db or not P.db.tooltip or P.Paused() or not id then return {} end
  local out = {}
  local list = P.ItemChanges(id)
  for i = #list, 1, -1 do
    local e = list[i]
    if #out >= 2 then break end
    if e.k == "sell" then
      out[#out + 1] = string.format("Vendor price %s -> %s%s, %s", P.Money(e.o), P.Money(e.v), P.Percent(e.o, e.v), P.Day(e.t))
    elseif e.k == "buy" then
      out[#out + 1] = string.format("%s: %s -> %s each, %s", e.npc or "Merchant", moneyEach(e.o), moneyEach(e.v), P.Day(e.t))
    elseif e.k == "ilvl" or e.k == "req" then
      out[#out + 1] = string.format("%s %s -> %s, %s", e.k == "ilvl" and "Item level" or "Required level", tostring(e.o), tostring(e.v), P.Day(e.t))
    end
  end
  if P.Watched(id) and #out == 0 then out[#out + 1] = "Watching for changes" end
  return out
end

function P.AddToTooltip(tt, id)
  id = num(id)
  if not id or not P.db or P.Paused() then return end
  if not inCombat() then P.SeeItem(id, { where = "tooltip" }) end
  local lines = P.TooltipLines(id)
  if #lines == 0 or not tt or not tt.AddLine then return end
  for _, l in ipairs(lines) do tt:AddLine("Patchbook: " .. l, 0.88, 0.69, 0.38) end
  if tt.Show then tt:Show() end
end

-- Entries for the window and the report, newest first. filter: nil/"all", "mine", or a kind group.
local GROUP = { prices = { sell = true, ilvl = true, req = true }, merchants = { buy = true }, trainers = { train = true }, recipes = { recipe = true } }
P.GROUP = GROUP
function P.Entries(filter, days)
  local out = {}
  local since = days and (stamp() - days * 86400) or nil
  for i = #P.db.journal, 1, -1 do
    local e = P.db.journal[i]
    local okk = (not filter or filter == "all") or (filter == "mine" and P.Concerns(e)) or (GROUP[filter] and GROUP[filter][e.k])
    if okk and (not since or (e.t or 0) >= since) then out[#out + 1] = e end
  end
  return out
end

local function cell(s) return (tostring(s or ""):gsub("|", "/")) end
function P.Report(filter, days)
  local list = P.Entries(filter, days)
  local out = {
    "Patchbook: changes my WoW: Forever client noticed" .. (days and (" in the last " .. days .. " days") or ""),
    "",
    "| Noticed | Kind | What | Where | Was | Now | Change |",
    "|---|---|---|---|---|---|---|",
  }
  for _, e in ipairs(list) do
    local was, now_
    if e.k == "sell" or e.k == "train" then was, now_ = P.Money(e.o), P.Money(e.v)
    elseif e.k == "buy" then was, now_ = moneyEach(e.o), moneyEach(e.v)
    elseif e.k == "recipe" then was, now_ = P.SigText(e.o), P.SigText(e.v)
    else was, now_ = tostring(e.o), tostring(e.v) end
    local where = e.npc and (e.npc .. (e.w and (", " .. e.w) or "")) or (e.prof or "")
    local change = (e.k == "sell" or e.k == "buy" or e.k == "train") and P.Percent(e.o, e.v):gsub("^ %((.*)%)$", "%1") or ""
    if e.maybe then change = change .. " (maybe a discount)" end
    out[#out + 1] = string.format("| %s | %s | %s | %s | %s | %s | %s |", P.Day(e.t), P.KIND_NAME[e.k] or e.k,
      cell(e.n), cell(where), cell(was), cell(now_), cell(change))
  end
  if #list == 0 then out[#out + 1] = "| - | - | nothing noticed yet | | | | |" end
  out[#out + 1] = ""
  out[#out + 1] = "\"Noticed\" is the first time my client showed the new value, not the day it was changed. Merchant and trainer prices are after my own discounts."
  return table.concat(out, "\n"), #list
end

-- ---------------------------------------------------------------------------------------------------------------
-- Housekeeping.
function P.Prune()
  local n, list = 0, {}
  for id, rec in pairs(P.db.items) do
    n = n + 1
    if type(rec) ~= "table" then P.db.items[id] = nil
    elseif not rec.o and not P.Watched(id) and not P.byItem[id] then list[#list + 1] = { id = id, s = rec.s or 0 } end
  end
  if n <= P.ITEMS_MAX then P.itemCount = n; return 0 end
  table.sort(list, function(a, b) return a.s < b.s end)
  local drop = math.min(#list, n - P.ITEMS_MAX)
  for i = 1, drop do P.db.items[list[i].id] = nil end
  P.itemCount = n - drop
  return drop
end

function P.Stats()
  local it, m, t, r = 0, 0, 0, 0
  for _ in pairs(P.db.items) do it = it + 1 end
  for _ in pairs(P.db.merch) do m = m + 1 end
  for _ in pairs(P.db.train) do t = t + 1 end
  for _ in pairs(P.db.recipes) do r = r + 1 end
  return it, m, t, r, #P.db.journal
end

function P.Paused() return type(PatchbookCharDB) == "table" and PatchbookCharDB.paused == true end

function P.SetPaused(p)
  if type(PatchbookCharDB) ~= "table" then PatchbookCharDB = {} end
  PatchbookCharDB.paused = p and true or nil
  if p and P.Hide then P.Hide() end
  print_(p and "paused on this character: nothing is recorded or shown. /pb on to resume." or "on again.")
  if not p then P.RequestScan() end
end

-- Find an item by link, ID or (part of a) name among the items Patchbook knows.
function P.FindItem(text)
  text = text or ""
  local id = P.IdFromLink(text) or tonumber(text)
  if id then return id end
  local low = text:lower()
  if low == "" then return nil end
  local best
  for iid, rec in pairs(P.db.items) do
    if type(rec) == "table" and type(rec.n) == "string" then
      local n = rec.n:lower()
      if n == low then return iid end
      if n:find(low, 1, true) and (not best or #rec.n < #P.db.items[best].n) then best = iid end
    end
  end
  return best
end

local function help()
  print_("/pb  open the log  ·  /pb recent [n]  last changes in chat  ·  /pb item <name|link>  one item's history")
  print_("/pb watch <link|name>  always tell me about this item  ·  /pb unwatch <...>  ·  /pb watches  ·  /pb ignore|unignore <...>")
  print_("/pb report  a Markdown table to share  ·  /pb stats  ·  /pb forget confirm  (clears everything)")
  print_("/pb alerts on|off  chat lines  ·  /pb auto on|off  open the log by itself  ·  /pb tooltip on|off  ·  /pb sound on|off  ·  /pb off|on  pause on this character")
end
P.Help = help

local function onoff(arg, cur) if arg == "on" then return true elseif arg == "off" then return false end return not cur end

function P.Slash(msg)
  msg = type(msg) == "string" and msg or ""
  local text = msg:match("^%s*(.-)%s*$")
  local cmd, rawArg = text:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local arg = (rawArg or ""):lower()
  if not P.db then return end
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then P.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then P.SetPaused(false)
  elseif P.Paused() and cmd ~= "stats" and cmd ~= "report" then print_("paused on this character – /pb on to resume")
  elseif cmd == "" then
    if P.Toggle then P.Toggle() end
    P.Deliver("slash")
  elseif cmd == "recent" then
    local n = math.max(1, math.min(30, tonumber(arg) or 10))
    local list = P.Entries()
    if #list == 0 then print_("Nothing has changed since Patchbook started watching. It learns from what your client shows.") end
    for i = 1, math.min(n, #list) do print_(P.Day(list[i].t) .. "  " .. P.Line(list[i])) end
    for _, e in ipairs(list) do e.q = nil end
    P.MarkSeen()
  elseif cmd == "item" then
    local id = P.FindItem(rawArg)
    local rec = id and P.db.items[id]
    if not rec then print_("Patchbook has not seen \"" .. rawArg .. "\" yet. Hover it or put it in your bags."); return end
    print_(string.format("%s: sells for %s, item level %s, requires level %s. First seen %s.", rec.n or "?",
      rec.p and P.Money(rec.p) or "?", tostring(rec.il or "?"), tostring(rec.rl or "?"), P.Day(rec.t)))
    local list = P.ItemChanges(id)
    if #list == 0 then print_("   No change noticed.") end
    for _, e in ipairs(list) do print_("   " .. P.Day(e.t) .. "  " .. P.Line(e)) end
  elseif cmd == "watch" or cmd == "unwatch" or cmd == "ignore" or cmd == "unignore" then
    local id = P.FindItem(rawArg)
    if not id then print_("Which item? Shift-click it into the command, or give its ID."); return end
    local name = (P.db.items[id] and P.db.items[id].n) or P.ItemInfo(id) or ("item " .. id)
    if cmd == "watch" then P.db.watch[id] = name; P.SeeItem(id, { where = "watch" }); print_("Watching " .. name .. ": any change gets a line, even if you do not hold it.")
    elseif cmd == "unwatch" then P.db.watch[id] = nil; print_("No longer watching " .. name .. ".")
    elseif cmd == "ignore" then P.db.ignore[id] = true; P.db.items[id] = nil; P.pendItems[id] = nil; print_("Ignoring " .. name .. ".")
    else P.db.ignore[id] = nil; print_("Tracking " .. name .. " again.") end
  elseif cmd == "watches" then
    local names = {}
    for _, n in pairs(P.db.watch) do names[#names + 1] = n end
    table.sort(names)
    print_(#names > 0 and ("Watching: " .. table.concat(names, ", ")) or "Not watching any item. /pb watch <link>")
  elseif cmd == "report" then
    if P.ShowReport then P.ShowReport() end
  elseif cmd == "stats" then
    local it, m, t, r, j = P.Stats()
    print_(string.format("%s, %s, %s and %s remembered; %s in the log.", plural(it, "item"), plural(m, "merchant"),
      plural(t, "trainer"), plural(r, "recipe"), plural(j, "change")))
  elseif cmd == "alerts" or cmd == "auto" or cmd == "tooltip" or cmd == "sound" then
    P.db[cmd] = onoff(arg, P.db[cmd])
    if cmd == "auto" and P.db.auto then P.autoClosed = nil end
    local what = { alerts = "Chat lines about changes that concern you", auto = "Opening the log by itself", tooltip = "Tooltip lines", sound = "Sound with the chat lines" }
    print_(what[cmd] .. ": " .. (P.db[cmd] and "on" or "off") .. ".")
  elseif cmd == "forget" then
    if arg ~= "confirm" then print_("This clears every remembered price and the whole log. Type /pb forget confirm"); return end
    local keep = { alerts = P.db.alerts, auto = P.db.auto, tooltip = P.db.tooltip, sound = P.db.sound }
    PatchbookDB = keep
    P.Setup()
    print_("Forgot everything. Learning again from now.")
  else help() end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Events.
function P.Setup()
  if type(PatchbookDB) ~= "table" then PatchbookDB = {} end
  local db = PatchbookDB
  for k, v in pairs(defaults) do if type(db[k]) ~= "boolean" then db[k] = v end end
  for _, k in ipairs({ "items", "merch", "train", "recipes", "journal", "watch", "ignore" }) do
    if type(db[k]) ~= "table" then db[k] = {} end
  end
  local clean = {}
  for _, e in ipairs(db.journal) do
    local okv = type(e) == "table" and P.KIND_NAME[e.k] ~= nil
    if okv and e.k == "recipe" then okv = type(e.o) == "string" and type(e.v) == "string"
    elseif okv then okv = num(e.o) ~= nil and num(e.v) ~= nil end
    if okv then
      e.t = num(e.t) or 0
      if type(e.n) ~= "string" then e.n = "?" end
      for _, f in ipairs({ "npc", "w", "prof" }) do if e[f] ~= nil and type(e[f]) ~= "string" then e[f] = nil end end
      for _, f in ipairs({ "id", "h", "loss", "qty", "no" }) do if e[f] ~= nil and num(e[f]) == nil then e[f] = nil end end
      -- "q" is the chat queue flag; 0.1.1 also stored a merchant's stack size there
      if e.q ~= nil and e.q ~= true then
        if num(e.q) and e.qty == nil then e.qty = e.q end
        e.q = (not e.maybe and (e.k == "buy" or e.k == "train")) or nil
      end
      clean[#clean + 1] = e
    end
  end
  while #clean > P.JOURNAL_MAX do table.remove(clean, 1) end
  db.journal = clean
  -- saved values the comparisons read must be what they expect, or a broken file would log false changes
  for id, rec in pairs(db.items) do
    if type(id) ~= "number" or type(rec) ~= "table" then db.items[id] = nil
    else
      for _, f in ipairs({ "p", "il", "rl" }) do if rec[f] ~= nil and num(rec[f]) == nil then rec[f] = nil end end
      if rec.n ~= nil and type(rec.n) ~= "string" then rec.n = nil end
      if rec.pend ~= nil and type(rec.pend) ~= "table" then rec.pend = nil end
    end
  end
  for _, kind in ipairs({ "merch", "train" }) do
    for key, store in pairs(db[kind]) do
      if type(key) ~= "string" or type(store) ~= "table" then db[kind][key] = nil
      else
        if type(store.n) ~= "string" then store.n = "?" end
        if store.z ~= nil and type(store.z) ~= "string" then store.z = nil end
        if type(store.l) ~= "table" then store.l = {} end
        for k, rec in pairs(store.l) do
          if type(rec) ~= "table" or num(rec.v) == nil then store.l[k] = nil
          elseif rec.pend ~= nil and type(rec.pend) ~= "table" then rec.pend = nil end
        end
      end
    end
  end
  for key, rec in pairs(db.recipes) do
    if type(key) ~= "string" or type(rec) ~= "table" or (rec.r ~= nil and type(rec.r) ~= "string") then db.recipes[key] = nil
    elseif rec.pend ~= nil and type(rec.pend) ~= "table" then rec.pend = nil end
  end
  for id, v in pairs(db.watch) do
    if type(id) ~= "number" then db.watch[id] = nil elseif type(v) ~= "string" then db.watch[id] = "item " .. id end
  end
  for id in pairs(db.ignore) do if type(id) ~= "number" then db.ignore[id] = nil end end
  if type(db.nextId) ~= "number" then db.nextId = 0 end
  for _, e in ipairs(db.journal) do if type(e.no) ~= "number" then db.nextId = db.nextId + 1; e.no = db.nextId end end
  if type(db.seenUpTo) ~= "number" then db.seenUpTo = db.nextId end
  db.session = (type(db.session) == "number" and db.session or 0) + 1
  P.session = db.session
  if type(PatchbookCharDB) ~= "table" then PatchbookCharDB = {} end
  P.db = db
  P.names, P.want, P.pendItems = {}, {}, {}
  P.Reindex()
  for id, rec in pairs(db.items) do if type(rec) == "table" and rec.pend then P.pendItems[id] = true end end
  P.Prune()
end

local function hookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      if tt == GameTooltip or tt == ItemRefTooltip then
        local id = type(data) == "table" and data.id or nil
        P.AddToTooltip(tt, id)
      end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tt)
      local okk, _, link = pcall(tt.GetItem, tt)
      if okk then P.AddToTooltip(tt, P.IdFromLink(link)) end
    end)
  end
end

-- Is a slash command free (not used by the game or another addon)?
function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= P.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "PATCHBOOK" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function P.Init()
  if P.ready then return end
  P.ready = true
  P.Setup()
  hookTooltips()
  -- /patchbook always; the short /pb only when no other addon (or the game) uses it
  SLASH_PATCHBOOK1 = "/patchbook"
  if P.SlashFree("/pb") then SLASH_PATCHBOOK2 = "/pb"; P.CMD = "/pb" else SLASH_PATCHBOOK2 = nil; P.CMD = "/patchbook" end
  SlashCmdList.PATCHBOOK = P.Slash
  -- The item cache fills in after login: the first look at your bags is a few seconds later. Quiet either way.
  if C_Timer and C_Timer.After then C_Timer.After(5, function() P.RequestScan(); P.Recheck() end) end
end

local ECON = { BANKFRAME_OPENED = true, AUCTION_HOUSE_SHOW = true, MAIL_SHOW = true }

function P.OnEvent(_, e, a1, a2)
  if e == "PLAYER_LOGIN" then P.Init(); return end
  if not P.db then return end
  if e == "MERCHANT_CLOSED" then P.merchantOpen = false; return
  elseif e == "TRAINER_CLOSED" then P.trainerOpen = false; return
  elseif e == "TRADE_SKILL_CLOSE" then P.tradeOpen = false; return
  elseif e == "BANKFRAME_CLOSED" then P.bankOpen = false; return end
  if P.Paused() then return end
  if e == "BAG_UPDATE_DELAYED" or e == "PLAYER_EQUIPMENT_CHANGED" then P.RequestScan()
  elseif e == "PLAYER_REGEN_ENABLED" then
    if P.dirty then P.RequestScan(); P.ScheduleRecheck() end
  elseif e == "GET_ITEM_INFO_RECEIVED" then P.OnItemInfo(a1, a2)
  elseif e == "MERCHANT_SHOW" then P.merchantOpen = true; P.ScanMerchant(); P.Deliver(e)
  elseif e == "MERCHANT_UPDATE" then if P.merchantOpen then P.ScanMerchant() end
  elseif e == "TRAINER_SHOW" then P.trainerOpen = true; P.ScanTrainer(); P.Deliver(e)
  elseif e == "TRAINER_UPDATE" then if P.trainerOpen then P.ScanTrainer() end
  elseif e == "TRADE_SKILL_SHOW" then P.tradeOpen = true; P.ScanRecipes(); P.Deliver(e)
  elseif e == "TRADE_SKILL_LIST_UPDATE" or e == "TRADE_SKILL_UPDATE" then if P.tradeOpen then P.ScanRecipes() end
  elseif ECON[e] then
    if e == "BANKFRAME_OPENED" then P.bankOpen = true; P.ScanBags() end
    P.Deliver(e)
  end
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_REGEN_ENABLED",
  "GET_ITEM_INFO_RECEIVED", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "TRAINER_SHOW", "TRAINER_UPDATE",
  "TRAINER_CLOSED", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_UPDATE", "TRADE_SKILL_CLOSE",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "AUCTION_HOUSE_SHOW", "MAIL_SHOW" }) do
  pcall(P.frame.RegisterEvent, P.frame, e)   -- events the client does not know are skipped
end
P.frame:SetScript("OnEvent", P.OnEvent)
