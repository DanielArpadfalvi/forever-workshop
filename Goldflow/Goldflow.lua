-- Goldflow: where does my money come from, and where does it go?
-- Every change of your money is sorted by what you were doing: looting, quests, a vendor, repairs, a trainer, a flight
-- master, the mailbox, the auction house or a trade. /gf shows this session and today by source, with gold per hour.
-- Per character; nothing is sent.
Goldflow = {}
local G = Goldflow
G.VERSION = "0.1.3"
G.LABELS = { loot = "Loot", quest = "Quests", vendor = "Vendor", repair = "Repairs", trainer = "Training", flight = "Flights",
  mail = "Mail", auction = "Auction house", trade = "Trade", other = "Other" }

G.GRACE = 2              -- seconds after a window closes in which a money change still belongs to it
G.RESUME = 600           -- a /reload or relog within 10 minutes goes on with the same session

local open = {}           -- context -> true while a window is open
local recent = {}         -- context -> GetTime() of a short-lived cause (quest, loot, repair)
local session, lastMoney     -- session: { start = time(), seen = time(), src = { ... } } (saved per character)

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd700Goldflow|r " .. msg) end
G.print = print_

function G.Context(now)
  now = now or GetTime()
  if recent.repair and now - recent.repair < G.GRACE then return "repair" end
  -- a single item repaired with the anvil cursor at a vendor
  if open.vendor and InRepairMode and InRepairMode() then return "repair" end
  -- money taken from an auction house letter (a sale) is auction-house money, not mail
  if recent.ahMail and now - recent.ahMail < G.GRACE then return "auction" end
  if open.quest or (recent.quest and now - recent.quest < G.GRACE and not open.vendor) then return "quest" end
  if open.loot or (recent.loot and now - recent.loot < 1) then return "loot" end
  for _, k in ipairs({ "trade", "auction", "mail", "flight", "trainer", "vendor" }) do if open[k] then return k end end
  -- the window just closed: taking a flight closes the map before the fare is paid, a trade closes before the gold moves
  local best, bt
  for _, k in ipairs({ "trade", "flight", "auction", "mail", "trainer", "vendor" }) do
    local t = recent[k]
    if t and now - t < G.GRACE and (not bt or t > bt) then best, bt = k, t end
  end
  return best or "other"
end

local function add(t, src, delta)
  local e = t[src] or { inc = 0, out = 0 }
  t[src] = e
  if delta > 0 then e.inc = e.inc + delta else e.out = e.out - delta end
end

local function money_()
  local m = GetMoney and GetMoney()
  if type(m) ~= "number" or (issecretvalue and issecretvalue(m)) then return nil end
  return m
end

function G.OnMoney(money, now)
  if not G.char then return nil end
  money = money or money_()
  if not money then return nil end
  if not lastMoney then lastMoney = money; return nil end
  local delta = money - lastMoney
  lastMoney = money
  if delta == 0 then return nil end
  local src = G.Context(now)
  add(session.src, src, delta)
  session.seen = time()
  local day = date("%Y-%m-%d")
  if G.char.day ~= day then G.char.day = day; G.char.today = {} end
  add(G.char.today, src, delta)
  return src, delta
end

function G.Money(c)
  local neg = c < 0
  c = math.abs(math.floor(c))
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out
  if g > 0 then out = string.format("%dg %02ds", g, s) elseif s > 0 then out = string.format("%ds %02dc", s, cp) else out = cp .. "c" end
  return (neg and "-" or "") .. out
end

function G.Totals(t)
  local inc, out = 0, 0
  for _, e in pairs(t) do inc, out = inc + e.inc, out + e.out end
  return inc, out
end

local function report(title, t, minutes)
  local inc, out = G.Totals(t)
  if inc == 0 and out == 0 then print_(title .. ": no money changes yet."); return end
  local rate = minutes and minutes >= 5 and string.format(", %s/hour", G.Money((inc - out) / minutes * 60)) or ""
  print_(string.format("%s: |cff40ff40+%s|r  |cffff6060-%s|r  net %s%s", title, G.Money(inc), G.Money(out), G.Money(inc - out), rate))
  local list = {}
  for src, e in pairs(t) do list[#list + 1] = { src = src, inc = e.inc, out = e.out } end
  table.sort(list, function(a, b) return (a.inc + a.out) > (b.inc + b.out) end)
  for _, e in ipairs(list) do
    local parts = {}
    if e.inc > 0 then parts[#parts + 1] = "|cff40ff40+" .. G.Money(e.inc) .. "|r" end
    if e.out > 0 then parts[#parts + 1] = "|cffff6060-" .. G.Money(e.out) .. "|r" end
    print_(string.format("   %s: %s", G.LABELS[e.src] or e.src, table.concat(parts, " ")))
  end
end

local function help() print_("/gf  this session  ·  /gf today  ·  /gf reset  start a new session") end

function G.Slash(msg)
  local cmd = ((msg or ""):match("^%s*(.-)%s*$")):lower()
  if cmd == "help" then help()
  elseif cmd == "reset" then G.NewSession(); print_("New session started.")
  elseif cmd == "today" then
    if G.char.day ~= date("%Y-%m-%d") then G.char.day = date("%Y-%m-%d"); G.char.today = {} end
    report("Today", G.char.today)
  elseif cmd == "" then report("This session", session.src, (time() - session.start) / 60)
  else help() end
end

function G.Session() return session.src end

function G.NewSession()
  session = { start = time(), seen = time(), src = {} }
  if G.char then G.char.session = session end
  return session
end

local OPEN = { MERCHANT_SHOW = "vendor", TRAINER_SHOW = "trainer", TAXIMAP_OPENED = "flight", MAIL_SHOW = "mail",
  AUCTION_HOUSE_SHOW = "auction", TRADE_SHOW = "trade", LOOT_OPENED = "loot" }
local CLOSE = { MERCHANT_CLOSED = "vendor", TRAINER_CLOSED = "trainer", TAXIMAP_CLOSED = "flight", MAIL_CLOSED = "mail",
  AUCTION_HOUSE_CLOSED = "auction", TRADE_CLOSED = "trade", LOOT_CLOSED = "loot" }

function G.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then G.Init()
  elseif not G.char then return
  elseif e == "PLAYER_LOGOUT" then if session then session.seen = time() end
  elseif e == "PLAYER_MONEY" then G.OnMoney()
  elseif OPEN[e] then open[OPEN[e]] = true
  elseif CLOSE[e] then
    open[CLOSE[e]] = nil
    recent[CLOSE[e]] = GetTime()
  elseif e == "QUEST_COMPLETE" then open.quest = true
  elseif e == "QUEST_FINISHED" then
    -- any quest or gossip greeting closing fires this: only a reward window counts
    if open.quest then recent.quest = GetTime() end
    open.quest = nil
  elseif e == "CHAT_MSG_MONEY" then recent.loot = GetTime()   -- your share of a group's coin loot
  elseif e == "QUEST_TURNED_IN" then recent.quest = GetTime()
  end
end

function G.MarkRepair() recent.repair = GetTime() end

-- Taking money from a letter: an auction sale comes with a "seller" invoice.
function G.MailMoney(index)
  local ok, kind = pcall(function() return GetInboxInvoiceInfo and GetInboxInvoiceInfo(index) end)
  if ok and kind == "seller" then recent.ahMail = GetTime() end
end

-- A saved per-source table, rebuilt: only known sources with finite, non-negative copper sums survive.
local function cleanSrc(t)
  local out = {}
  if type(t) ~= "table" then return out end
  for src, e in pairs(t) do
    if type(src) == "string" and G.LABELS[src] and type(e) == "table" then
      local inc, o = tonumber(e.inc), tonumber(e.out)
      if inc and o and inc == inc and o == o and inc >= 0 and o >= 0 and inc < 1e13 and o < 1e13 then
        out[src] = { inc = inc, out = o }
      end
    end
  end
  return out
end
G.CleanSrc = cleanSrc

function G.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "GOLDFLOW" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function G.Init()
  if type(GoldflowDB) ~= "table" then GoldflowDB = {} end
  if type(GoldflowDB.chars) ~= "table" then GoldflowDB.chars = {} end
  G.db = GoldflowDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  local c = G.db.chars[key]
  if type(c) ~= "table" then c = {} end
  local s = c.session
  local char = { day = type(c.day) == "string" and c.day or nil, today = cleanSrc(c.today) }
  if type(s) == "table" and type(s.src) == "table" and type(s.start) == "number" and type(s.seen) == "number"
      and time() - s.seen <= G.RESUME and s.start <= s.seen then
    char.session = { start = s.start, seen = s.seen, src = cleanSrc(s.src) }
  end
  G.db.chars[key] = char
  G.char = char
  s = char.session
  if s then
    session = s
  else
    G.NewSession()
  end
  lastMoney = money_()
  if hooksecurefunc and RepairAllItems then hooksecurefunc("RepairAllItems", G.MarkRepair) end
  if hooksecurefunc and TakeInboxMoney then hooksecurefunc("TakeInboxMoney", G.MailMoney) end
  if hooksecurefunc and AutoLootMailItem then hooksecurefunc("AutoLootMailItem", G.MailMoney) end
  if not SlashCmdList.GOLDFLOW then
    -- the long form always; the short /gf only when no other addon already uses it
    SLASH_GOLDFLOW1 = "/goldflow"
    if not G.SlashTaken("/gf") then SLASH_GOLDFLOW2 = "/gf" end
    SlashCmdList.GOLDFLOW = G.Slash
  end
end

G.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_MONEY", "QUEST_TURNED_IN", "QUEST_COMPLETE", "QUEST_FINISHED", "CHAT_MSG_MONEY" }) do G.frame:RegisterEvent(e) end
for e in pairs(OPEN) do G.frame:RegisterEvent(e) end
for e in pairs(CLOSE) do G.frame:RegisterEvent(e) end
G.frame:SetScript("OnEvent", G.OnEvent)
