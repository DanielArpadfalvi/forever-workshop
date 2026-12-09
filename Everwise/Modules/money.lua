-- Money (from Goldflow, Savewise and Tradebook): every change of your money sorted by what you were doing (loot, quests,
-- vendor, repairs, training, flights, mail, auction house, trade), per session, today and the last 7 days; a gold goal
-- with a play-time estimate; and a log of completed trades. A change is only given a source when a window or event
-- that explains it is open or just closed (Goldflow's rules); anything else is "Other", never a guess.
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, call, api = EW.str, EW.num, EW.call, EW.api

local M = EW:RegisterModule({ id = "money", name = "Money", tab = "money", order = 50,
  standalone = { "Goldflow", "Savewise", "Tradebook" } })
if not M then return end
M.LABELS = { loot = "Loot", quest = "Quests", vendor = "Vendor", repair = "Repairs", trainer = "Training", flight = "Flights",
  mail = "Mail", auction = "Auction house", trade = "Trade", other = "Other" }
M.GRACE = 2              -- seconds after a window closes in which a money change still belongs to it (Goldflow)
M.LOOT_GRACE = 1         -- ... after the loot window or a party coin share
M.RESUME = 600           -- a /reload or relog within 10 minutes goes on with the same session
M.DAYS = 7               -- day buckets kept per character ("the last 7 days")
M.MIN_TRACK = 1800       -- seconds of play before the goal shows a time estimate (Savewise)
M.KEEP_TRADES = 100      -- trades kept in the log (account-wide)
M.SLOTS = 6              -- trade slots that are traded (the 7th is "will not be traded")

local S = EW.S
local Now, Wall = EW.Now, EW.Wall
local session = { open = {}, recent = {}, trade = {} }
M.session = session

-- Attribution (Goldflow) -----------------------------------------------------------------------------------------------------
-- What the player was doing at time t: the window that is open, or the one that closed less than GRACE seconds ago.
function M.Context(t)
  t = t or Now()
  local open, recent = session.open, session.recent
  if recent.repair and t - recent.repair < M.GRACE then return "repair" end
  -- a single item repaired with the anvil cursor at a vendor
  if open.vendor and call(api(nil, "InRepairMode")) == true then return "repair" end
  -- money taken from an auction house letter (a sale) is auction-house money, not mail
  if recent.ahMail and t - recent.ahMail < M.GRACE then return "auction" end
  if open.quest or (recent.quest and t - recent.quest < M.GRACE and not open.vendor) then return "quest" end
  if open.loot or (recent.loot and t - recent.loot < M.LOOT_GRACE) then return "loot" end
  for _, k in ipairs({ "trade", "auction", "mail", "flight", "trainer", "vendor" }) do if open[k] then return k end end
  -- the window just closed: taking a flight closes the map before the fare is paid, a trade closes before the gold moves
  local best, bt
  for _, k in ipairs({ "trade", "flight", "auction", "mail", "trainer", "vendor" }) do
    local at = recent[k]
    if at and t - at < M.GRACE and (not bt or at > bt) then best, bt = k, at end
  end
  return best or "other"
end

local function add(t, src, delta)
  local e = t[src] or { inc = 0, out = 0 }
  t[src] = e
  if delta > 0 then e.inc = e.inc + delta else e.out = e.out - delta end
end

function M.Totals(t)
  local inc, out = 0, 0
  for _, e in pairs(t or {}) do inc, out = inc + e.inc, out + e.out end
  return inc, out
end

-- Day key: the local date when the client gives one, else the UTC day number.
function M.DayKey(t)
  local d = str(call(rawget(_G, "date"), "%Y-%m-%d", t or Wall()))
  if d and d:match("^%d+%-%d+%-%d+$") then return d end
  return "d" .. math.floor((t or Wall()) / 86400)
end

-- Today's bucket for this character (a new day starts a new one; at most DAYS are kept).
function M.Today()
  local days = M.c.days
  local key = M.DayKey()
  if days[1] and days[1].day == key then return days[1] end
  local b = { day = key, at = Wall(), src = {} }
  table.insert(days, 1, b)
  while #days > M.DAYS do table.remove(days) end
  return b
end

-- The last 7 days (today and the 6 days before it, by calendar day), summed by source. A bucket counts by its day,
-- not by when its first change came, so a day 7 days back never slips in.
function M.Week(c)
  local out = {}
  local now = Wall()
  local first, today = M.DayKey(now - (M.DAYS - 1) * 86400), M.DayKey(now)
  for _, b in ipairs((c or M.c).days or {}) do
    if type(b.day) == "string" and b.day >= first and b.day <= today then
      for src, e in pairs(b.src) do
        local o = out[src] or { inc = 0, out = 0 }
        out[src] = o
        o.inc, o.out = o.inc + e.inc, o.out + e.out
      end
    end
  end
  return out
end

function M.NewSession()
  M.p.session = { start = Wall(), seen = Wall(), src = {} }
  return M.p.session
end

-- Gold goal (Savewise) -----------------------------------------------------------------------------------------------------
-- "90 strider" -> "90", "strider"; "12g 50s Mount" -> "12g 50s", "Mount". A unit letter only counts when it ends the word,
-- so a name starting with s, g or c stays whole.
function M.Split(text)
  local amount, rest = {}, text or ""
  while true do
    local word, after = rest:match("^(%S+)%s*(.-)$")
    if not word then break end
    local n = word:lower():match("^(%d+)[gsc]?$")
    if not n and word:lower():match("^%d+[gsc]%d") and word:lower():match("^[%dgsc]+$") then n = word end   -- "12g50s"
    if not n then break end
    amount[#amount + 1] = word
    rest = after
  end
  return table.concat(amount, " "), rest
end

-- "90", "90g", "12g 50s", "75s" -> copper (nil when there is no number)
function M.Parse(text)
  text = (text or ""):lower()
  local total, found = 0, false
  for n, unit in text:gmatch("(%d+)%s*([gsc]?)") do
    found = true
    n = tonumber(n)
    if unit == "s" then total = total + n * 100 elseif unit == "c" then total = total + n else total = total + n * 10000 end
  end
  return found and total or nil
end

function M.Rate()
  local p = M.p
  if p.played < M.MIN_TRACK or p.gained <= 0 then return nil end
  return p.gained / (p.played / 3600)
end

-- Play time for the goal estimate. Time away from the keyboard is not play: the AFK flag is checked when it changes
-- (PLAYER_FLAGS_CHANGED, so a stretch spent AFK between two money changes is left out) and at every money change.
-- flagChange: the stretch before a flag change belongs to the state before it.
function M.TrackTime(flagChange)
  local p = M.p
  if not p then return end
  local active = EW:ActiveTime()
  local afk = call(api(nil, "UnitIsAFK"), "player") == true
  if session.lastActive then
    local dt = active - session.lastActive
    if dt > 0 and not session.afk and (flagChange or not afk) then p.played = p.played + dt end
  end
  session.lastActive, session.afk = active, afk
end

-- Play time and earnings for the goal estimate.
function M.TrackGoal(money, last)
  local p = M.p
  M.TrackTime(false)
  if last then p.gained = p.gained + (money - last) end
  if p.goal and not p.reached and money >= p.goal.amount then
    p.reached = true
    p.pending = true   -- saved: a /reload in combat does not lose the line
  end
  M.Flush()
end

-- The "goal reached" line, out of combat.
function M.Flush()
  local p = M.p
  if not p or not p.pending or EW:InCombat() then return false end
  p.pending = nil
  local g = p.goal
  if not g then return false end
  EW:Notify("money", "goal", string.format("Goal reached: you have %s for %s.", EW.Money(g.amount), g.name), "high")
  return true
end

local function myMoney() return num(call(api(nil, "GetMoney"))) end

function M.GoalText(money)
  local g = M.p.goal
  if not g then return nil end
  money = money or myMoney()
  if not money then return g.name .. ": your money cannot be read right now." end
  local pct = math.min(100, math.floor(money * 100 / g.amount))
  local left = g.amount - money
  if left <= 0 then return string.format("%s: %s of %s, done.", g.name, EW.Money(money), EW.Money(g.amount)) end
  local rate = M.Rate()
  local eta = rate and string.format(", about %.1f h of play at %s/h", left / rate, EW.Money(rate)) or "; time estimate: not enough data yet"
  return string.format("%s: %s of %s (%d%%), %s to go%s.", g.name, EW.Money(money), EW.Money(g.amount), pct, EW.Money(left), eta)
end

function M.SetGoal(text)
  local amountText, name = M.Split(text)
  local amount = amountText ~= "" and M.Parse(amountText) or nil
  if not amount or amount <= 0 or amount > 1e11 then return false end
  local p = M.p
  -- after a reached goal (usually bought: a big one-off spend) the earnings rate starts over; a goal you are still
  -- saving for keeps it
  if p.reached then p.played, p.gained = 0, 0 end
  p.goal = { amount = math.floor(amount), name = EW.Cut(name ~= "" and name or "Goal", 60) }
  local money = myMoney()
  p.reached = money ~= nil and money >= amount or nil
  p.pending = nil
  EW:Changed("money")
  return true
end

-- Money changes ----------------------------------------------------------------------------------------------------------
-- Returns the source and the change, or nil. An unreadable read makes the next readable one a fresh start, so a change
-- that happened while the money could not be read is never given to whatever window is open later.
function M.OnMoney()
  local money = myMoney()
  if not money then session.lastMoney = nil; return nil end
  local last = session.lastMoney
  session.lastMoney = money
  M.TrackGoal(money, last)
  if not last then return nil end
  local delta = money - last
  if delta == 0 then return nil end
  local src = M.Context()
  local s = M.p.session
  add(s.src, src, delta)
  s.seen = Wall()
  add(M.Today().src, src, delta)
  EW:Changed("money")
  return src, delta
end

function M.MarkRepair() session.recent.repair = Now() end
-- Taking money from a letter: an auction sale comes with a "seller" invoice.
function M.MailMoney(index)
  if str(call(api(nil, "GetInboxInvoiceInfo"), index)) == "seller" then session.recent.ahMail = Now() end
end

-- Trades (Tradebook) ---------------------------------------------------------------------------------------------------------
-- What was on the table when someone pressed Trade is what gets traded: the game takes every accept back when items
-- or money change, so the offer stays valid until an accept update without that accept arrives.
local function tradeItems(info, linkf)
  local out = {}
  if not info then return out end
  for i = 1, M.SLOTS do
    local ok, name, _, count = pcall(info, i)
    name = ok and str(name)
    if name then
      local link = linkf and str(call(linkf, i))
      out[#out + 1] = { name = EW.Cut(link or name, 200), count = math.max(1, math.floor(num(count) or 1)) }
    end
  end
  return out
end

local function tradeMoney(name)
  local f = api(nil, name)
  if not f then return 0 end
  local ok, v = pcall(f)
  if not ok then return 0 end
  v = num(v)
  if v then return math.max(0, math.floor(v)) end
  return nil   -- hidden: unknown, not zero
end

function M.Empty(x)
  return #x.gave == 0 and #x.got == 0 and (x.gaveMoney or 0) <= 0 and (x.gotMoney or 0) <= 0 and x.gaveMoney ~= nil and x.gotMoney ~= nil
end

function M.Snapshot()
  local tr = session.trade
  local raw = call(api(nil, "UnitName"), "NPC")
  local who = str(raw)
  if not who then
    -- the game can hide the name; keep the one already known for this trade
    if tr.snap then who = tr.snap.who elseif type(raw) ~= "nil" then who = "?" else return tr.snap end
  end
  tr.snap = {
    who = EW.Cut(who, 60), t = Wall(),
    gave = tradeItems(api(nil, "GetTradePlayerItemInfo"), api(nil, "GetTradePlayerItemLink")),
    got = tradeItems(api(nil, "GetTradeTargetItemInfo"), api(nil, "GetTradeTargetItemLink")),
    gaveMoney = tradeMoney("GetPlayerTradeMoney"), gotMoney = tradeMoney("GetTargetTradeMoney"),
  }
  return tr.snap
end

function M.TradeChanged()
  if session.trade.closed then return end
  M.Snapshot()
end

function M.AcceptUpdate(mine, theirs)
  local tr = session.trade
  local m, t = num(mine) == 1, num(theirs) == 1
  if not (m or t) then tr.stale = true; return end
  if tr.accepted and not tr.stale then return end   -- already frozen: later updates are the trade going through
  M.Snapshot()
  if tr.snap and not M.Empty(tr.snap) then tr.accepted, tr.stale = tr.snap, false end
end

local function side(list, money)
  local parts = {}
  for _, it in ipairs(list) do parts[#parts + 1] = (it.count > 1 and (it.count .. "x ") or "") .. it.name end
  if money == nil then parts[#parts + 1] = "an unknown amount of money"
  elseif money > 0 then parts[#parts + 1] = EW.Money(money) end
  return #parts > 0 and table.concat(parts, ", ") or "nothing"
end
M.Side = side

function M.TradeText(e) return string.format("%s: gave %s; got %s", e.who, side(e.gave, e.gaveMoney), side(e.got, e.gotMoney)) end

function M.CompleteTrade()
  local tr = session.trade
  local e = tr.accepted or tr.snap
  if not e then return nil end
  tr.snap, tr.accepted = nil, nil
  e.t = Wall()
  local log = M.g.trades
  table.insert(log, 1, e)
  while #log > M.KEEP_TRADES do table.remove(log) end
  session.tradeN = (session.tradeN or 0) + 1
  EW:Notify("money", "trade" .. e.t .. ":" .. session.tradeN, "Trade with " .. M.TradeText(e) .. ".")
  EW:Changed("money")
  return e
end

-- "14:05" today, "yesterday 23:00", "3 days ago", else the date
function M.When(t)
  t = num(t) or 0
  local now = Wall()
  local function hm() return str(call(rawget(_G, "date"), "%H:%M", t)) or "?" end
  if M.DayKey(t) == M.DayKey(now) then return hm() end
  if M.DayKey(t) == M.DayKey(now - 86400) then return "yesterday " .. hm() end
  local d = math.floor((now - t) / 86400)
  return d < 7 and (math.max(d, 2) .. " days ago") or M.DayKey(t)
end

function M.TradesWith(name)
  local out = {}
  name = (name or ""):lower()
  for _, e in ipairs(M.g.trades) do
    local who = e.who:lower()
    if name == "" or who == name or who:match("^([^%-]+)") == name then out[#out + 1] = e end
  end
  return out
end

-- Saved data ---------------------------------------------------------------------------------------------------------------
local function cleanSrc(t)
  local out = {}
  if type(t) ~= "table" then return out end
  for k in pairs(M.LABELS) do
    local e = t[k]
    if type(e) == "table" then
      local inc, o = S.int(e.inc, 0, 1e13) or 0, S.int(e.out, 0, 1e13) or 0
      if inc > 0 or o > 0 then out[k] = { inc = inc, out = o } end
    end
  end
  return out
end

local function cleanItems(list)
  return S.list(list, M.SLOTS, function(it)
    if type(it) ~= "table" then return nil end
    local name = S.str(it.name, 200)
    if name then return { name = name, count = S.int(it.count, 1, 10000) or 1 } end
  end)
end

function M:Sanitize(kind, old)
  old = old or {}
  if kind == "private" then
    local s = type(old.session) == "table" and old.session or nil
    local g = type(old.goal) == "table" and old.goal or nil
    local amount = g and S.int(g.amount, 1, 1e11)
    return {
      session = (s and S.time(s.start)) and { start = S.time(s.start), seen = S.time(s.seen) or S.time(s.start), src = cleanSrc(s.src) } or nil,
      goal = amount and { amount = amount, name = S.str(g.name, 60) or "Goal" } or nil,
      reached = S.bool(old.reached), pending = S.bool(old.pending),
      played = S.num(old.played, 0, 1e9) or 0, gained = S.num(old.gained, -1e13, 1e13) or 0,
    }
  elseif kind == "char" then
    return { days = S.list(old.days, M.DAYS, function(b)
      if type(b) ~= "table" then return nil end
      local day, at = S.str(b.day, 20), S.time(b.at)
      if day and at then return { day = day, at = at, src = cleanSrc(b.src) } end
    end) }
  elseif kind == "global" then
    return { trades = S.list(old.trades, M.KEEP_TRADES, function(e)
      if type(e) ~= "table" then return nil end
      local who, t = S.str(e.who, 60), S.time(e.t)
      if not who or not t then return nil end
      return { who = who, t = t, gave = cleanItems(e.gave), got = cleanItems(e.got),
        gaveMoney = S.int(e.gaveMoney, 0, 1e13), gotMoney = S.int(e.gotMoney, 0, 1e13) }
    end) }
  end
  return {}
end

-- Events ------------------------------------------------------------------------------------------------------------------
local OPEN = { MERCHANT_SHOW = "vendor", TRAINER_SHOW = "trainer", TAXIMAP_OPENED = "flight", MAIL_SHOW = "mail",
  AUCTION_HOUSE_SHOW = "auction", TRADE_SHOW = "trade", LOOT_OPENED = "loot" }
local CLOSE = { MERCHANT_CLOSED = "vendor", TRAINER_CLOSED = "trainer", TAXIMAP_CLOSED = "flight", MAIL_CLOSED = "mail",
  AUCTION_HOUSE_CLOSED = "auction", TRADE_CLOSED = "trade", LOOT_CLOSED = "loot" }
M.OPEN, M.CLOSE = OPEN, CLOSE

local function hookOnce()
  if M.hooked then return end
  local hook = rawget(_G, "hooksecurefunc")
  if type(hook) ~= "function" then return end
  M.hooked = true
  local list = { RepairAllItems = function() M.MarkRepair() end, TakeInboxMoney = function(i) M.MailMoney(i) end,
    AutoLootMailItem = function(i) M.MailMoney(i) end }
  for name, fn in pairs(list) do
    if type(rawget(_G, name)) == "function" then
      pcall(hook, name, function(...) if M.enabled then pcall(fn, ...) end end)
    end
  end
end

function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  session.open, session.recent, session.trade = {}, {}, {}
  hookOnce()
  EW:On("PLAYER_MONEY", M, function() M.OnMoney() end)
  for e, k in pairs(OPEN) do
    EW:On(e, M, function()
      session.open[k] = true
      if e == "TRADE_SHOW" then session.trade = {}; M.Snapshot() end
    end)
  end
  for e, k in pairs(CLOSE) do
    EW:On(e, M, function()
      session.open[k] = nil
      session.recent[k] = Now()
      if e == "TRADE_CLOSED" then session.trade.closed = true end
    end)
  end
  EW:On("QUEST_COMPLETE", M, function() session.open.quest = true end)
  -- any quest or gossip greeting closing fires this: only a reward window counts
  EW:On("QUEST_FINISHED", M, function() if session.open.quest then session.recent.quest = Now() end; session.open.quest = nil end)
  EW:On("QUEST_TURNED_IN", M, function() session.recent.quest = Now() end)
  EW:On("CHAT_MSG_MONEY", M, function() session.recent.loot = Now() end, true)   -- your share of a group's coin loot
  EW:On("PLAYER_REGEN_ENABLED", M, function() M.Flush() end)
  -- going AFK or coming back: close the stretch of play time so far (the unit argument is not needed)
  EW:On("PLAYER_FLAGS_CHANGED", M, function() M.TrackTime(true) end, true)
  EW:On("PLAYER_LOGOUT", M, function() if M.p.session then M.p.session.seen = Wall() end end)
  EW:On("TRADE_ACCEPT_UPDATE", M, function(_, _, a, b) M.AcceptUpdate(a, b) end, true)
  for _, e in ipairs({ "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED" }) do
    EW:On(e, M, function() M.TradeChanged() end)
  end
  EW:On("UI_INFO_MESSAGE", M, function(_, _, a, b)
    local done = str(rawget(_G, "ERR_TRADE_COMPLETE")) or "Trade complete."
    if str(a) == done or str(b) == done then M.CompleteTrade() end
  end, true)
end

function M:OnEnable()
  local s = M.p.session
  if not s or Wall() - (s.seen or 0) > M.RESUME then M.NewSession() end
  session.lastMoney = myMoney()      -- money changes while logged out or switched off are not counted
  session.lastActive = EW:ActiveTime()
  session.afk = call(api(nil, "UnitIsAFK"), "player") == true
  M.Flush()
end

-- Summary, window, slash -------------------------------------------------------------------------------------------------
local function net(t)
  local inc, out = M.Totals(t)
  return inc, out, inc - out
end

function M:Summary()
  local out = {}
  local b = M.c.days[1]
  if b and b.day == M.DayKey() then
    local inc, o, n = net(b.src)
    if inc > 0 or o > 0 then out[#out + 1] = string.format("Gold today: +%s, -%s (net %s).", EW.Money(inc), EW.Money(o), EW.Money(n)) end
  end
  local g = M.p.goal
  if g then
    local money = myMoney()
    if money and money >= g.amount then out[#out + 1] = "Gold goal " .. g.name .. ": done."
    elseif money then out[#out + 1] = string.format("Gold goal %s: %d%%, %s to go.", g.name, math.min(100, math.floor(money * 100 / g.amount)), EW.Money(g.amount - money)) end
  end
  return #out > 0 and out or nil
end

-- Lines for one set of buckets: totals, then each source biggest first.
function M.Lines(t, minutes)
  local inc, o, n = net(t)
  if inc == 0 and o == 0 then return { "No money changes yet." } end
  local rate = minutes and minutes >= 5 and (", " .. EW.Money(n / minutes * 60) .. " per hour") or ""
  local out = { string.format("+%s, -%s, net %s%s", EW.Money(inc), EW.Money(o), EW.Money(n), rate) }
  local list = {}
  for src, e in pairs(t) do list[#list + 1] = { src = src, inc = e.inc, out = e.out } end
  table.sort(list, function(a, b) if a.inc + a.out ~= b.inc + b.out then return a.inc + a.out > b.inc + b.out end return a.src < b.src end)
  for _, e in ipairs(list) do
    local parts = {}
    if e.inc > 0 then parts[#parts + 1] = "+" .. EW.Money(e.inc) end
    if e.out > 0 then parts[#parts + 1] = "-" .. EW.Money(e.out) end
    out[#out + 1] = "   " .. (M.LABELS[e.src] or e.src) .. ": " .. table.concat(parts, "  ")
  end
  return out
end

function M.SessionMinutes() return (Wall() - (M.p.session.start or Wall())) / 60 end

function M:Render(v)
  v:Line("This session", { { "New session", function() M.NewSession() end } })
  for _, l in ipairs(M.Lines(M.p.session.src, M.SessionMinutes())) do v:Line(l) end
  local b = M.c.days[1]
  v:Line("Today")
  for _, l in ipairs(M.Lines((b and b.day == M.DayKey()) and b.src or {})) do v:Line(l) end
  v:Line("Last 7 days")
  for _, l in ipairs(M.Lines(M.Week())) do v:Line(l) end
  v:Blank()
  if M.p.goal then
    v:Line("Goal " .. M.GoalText(), { { "Clear goal", function() M.p.goal, M.p.reached, M.p.pending = nil, nil, nil end } })
  else
    v:Muted("No gold goal. /ew goal 90g Mount sets one.")
  end
  v:Blank()
  local trades = M.g.trades
  if #trades == 0 then v:Muted("No trades recorded yet.") end
  for i, e in ipairs(trades) do
    if i > 5 then v:Muted(EW.Plural(#trades - 5, "older trade") .. ": /ew money trades"); break end
    v:Line(M.When(e.t) .. "  " .. M.TradeText(e))
  end
end

M.HELP = {
  "/ew money - this session by source   /ew money today | week   /ew money reset - start a new session",
  "/ew goal <amount> [name] - a gold goal (e.g. /ew goal 90g Mount)   /ew goal - progress   /ew goal clear",
  "/ew money trades [name] - the last trades, or the ones with one player   /ew money trades clear",
}

local function sayLines(title, lines) EW:Say(title .. ": " .. lines[1]); for i = 2, #lines do EW:Say(lines[i]) end end

function M.GoalCommand(arg)
  local lc = (arg or ""):lower():match("^%s*(.-)%s*$")
  if lc == "" then
    EW:Say(M.GoalText() or "no gold goal set. /ew goal 90g Mount sets one.")
  elseif lc == "clear" then
    M.p.goal, M.p.reached, M.p.pending = nil, nil, nil
    EW:Say("gold goal cleared.")
    EW:Changed("money")
  elseif M.SetGoal(arg:match("^%s*(.-)%s*$")) then
    EW:Say(M.GoalText())
  else
    EW:Say("usage: /ew goal <amount> [name], for example /ew goal 90g Mount or /ew goal 12g 50s Recipe")
  end
end

function M:Slash(input)
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" or cmd == "session" then sayLines("this session", M.Lines(M.p.session.src, M.SessionMinutes()))
  elseif cmd == "today" then
    local b = M.c.days[1]
    sayLines("today", M.Lines((b and b.day == M.DayKey()) and b.src or {}))
  elseif cmd == "week" then sayLines("the last 7 days", M.Lines(M.Week()))
  elseif cmd == "reset" then M.NewSession(); EW:Say("new money session started."); EW:Changed("money")
  elseif cmd == "goal" then M.GoalCommand(arg)
  elseif cmd == "trades" then
    if arg:lower() == "clear" then M.g.trades = {}; EW:Say("trade log cleared."); EW:Changed("money"); return end
    local list = M.TradesWith(arg)
    if #list == 0 then EW:Say(arg == "" and "no trades recorded yet." or ("no trades with " .. arg .. ".")); return end
    for i, e in ipairs(list) do
      if i > (arg == "" and 5 or 10) then break end
      EW:Say(M.When(e.t) .. "  " .. M.TradeText(e))
    end
  else for _, l in ipairs(M.HELP) do EW:Say(l) end end
end

M.commands = { goal = function(_, arg) M.GoalCommand(arg) end }
