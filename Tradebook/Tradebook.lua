-- Tradebook: what did I give, and what did I get?
-- Every completed trade is written down: with whom, when, the items and money that went each way. After the trade,
-- one line (out of combat) sums it up. /trades shows your last trades, /trades <name> the ones with one player.
-- Useful when someone asks "did I already pay you?". Nothing is sent to anyone.
Tradebook = {}
local B = Tradebook
B.VERSION = "0.1.4"
B.KEEP = 200

local snap            -- current trade snapshot
local accepted        -- the snapshot taken when the first side pressed Trade (dropped when the game takes the accept back)
local stale = false   -- the game took the accepts back since the offer was frozen
local closed = false  -- the trade window closed: slot updates after this are the trade going through
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff60d0b0Tradebook|r " .. msg) end
B.print = print_

function B.Money(c)
  c = math.floor(c or 0)
  if c <= 0 then return nil end
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if k > 0 then parts[#parts + 1] = k .. "c" end
  return table.concat(parts, " ")
end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function str(v) if type(v) == "string" and not secret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not secret(v) then return v end end

local function items(info, linkf)
  local out = {}
  if not info then return out end
  for i = 1, 6 do
    local ok, name, _, count = pcall(info, i)
    name = ok and str(name)
    if name then
      local okl, link = false, nil
      if linkf then okl, link = pcall(linkf, i) end
      if not okl then link = nil end
      out[#out + 1] = { name = str(link) or name, count = num(count) or 1 }
    end
  end
  return out
end

local function money(f) if f then local ok, v = pcall(f); return ok and num(v) or 0 end return 0 end

function B.Empty(x) return #x.gave == 0 and #x.got == 0 and x.gaveMoney <= 0 and x.gotMoney <= 0 end

function B.Snapshot()
  local who = str(UnitName("NPC"))
  if not who then
    -- the game can hide the name (secret value); keep the one already known for this trade
    if snap then who = snap.who elseif type(UnitName("NPC")) ~= "nil" then who = "?" else return snap end
  end
  snap = {
    who = who, t = time(),
    gave = items(GetTradePlayerItemInfo, GetTradePlayerItemLink), got = items(GetTradeTargetItemInfo, GetTradeTargetItemLink),
    gaveMoney = money(GetPlayerTradeMoney), gotMoney = money(GetTargetTradeMoney),
  }
  return snap
end

-- What was on the table when someone pressed Trade is what gets traded: the game takes back every accept when
-- items or money change, so the offer stays valid until an accept update without that accept arrives. Slots that
-- empty while the trade goes through (one side or both) therefore never change the logged trade.
function B.Changed()
  if closed then return end
  B.Snapshot()
end

-- An update without any accept marks the frozen offer stale (a real change, or the trade going through); it is
-- replaced at the next accept, which a real change always needs before the trade can complete.
function B.AcceptUpdate(mine, theirs)
  local m, t = not secret(mine) and mine == 1, not secret(theirs) and theirs == 1
  if not (m or t) then stale = true; return end
  if accepted and not stale then return end   -- already frozen: later updates are the trade going through
  B.Snapshot()
  if snap and not B.Empty(snap) then accepted, stale = snap, false end
end

local function side(list, money)
  local parts = {}
  for _, it in ipairs(list) do parts[#parts + 1] = (it.count > 1 and (it.count .. "x ") or "") .. it.name end
  local m = B.Money(money)
  if m then parts[#parts + 1] = m end
  return #parts > 0 and table.concat(parts, ", ") or "nothing"
end
B.Side = side

function B.Text(e) return string.format("%s: gave %s; got %s", e.who, side(e.gave, e.gaveMoney), side(e.got, e.gotMoney)) end

function B.Complete()
  local e = accepted or snap
  if not e then return nil end
  snap, accepted = nil, nil
  e.t = time()
  table.insert(B.db.log, 1, e)
  while #B.db.log > B.KEEP do table.remove(B.db.log) end
  if B.db.notify and not B.Paused() then queue[#queue + 1] = "Trade with " .. B.Text(e) .. "." end
  B.Flush()
  return e
end

-- Paused per character: no chat lines; trades are still written to the log quietly.
function B.Paused() return B.char ~= nil and B.char.paused == true end

function B.Flush()
  if B.Paused() then queue = {}; return 0 end
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  return k
end

-- by calendar day: a trade at 23:00 seen at 08:00 is "yesterday 23:00", not "23:00"
local function when(t)
  t = t or 0
  local now = time()
  if date("%Y%m%d", t) == date("%Y%m%d", now) then return date("%H:%M", t) end
  if date("%Y%m%d", t) == date("%Y%m%d", now - 86400) then return "yesterday " .. date("%H:%M", t) end
  local d = math.floor((now - t) / 86400)
  return d < 7 and (math.max(d, 2) .. " days ago") or date("%Y-%m-%d", t)
end
B.When = when

local function help()
  print_("/trades  last trades  ·  /trades <name>  ·  /trades notify on|off  ·  /trades clear")
  print_("/trades off  pauses the trade notes on this character (trades are still logged quietly)  ·  /trades on  resumes")
end

function B.Slash(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then B.char.paused = true; queue = {}; print_("Paused on this character. /trades on to resume.")
  elseif cmd == "on" or cmd == "resume" then B.char.paused = nil; print_("Resumed.")
  elseif cmd == "notify" then B.db.notify = arg ~= "off"; print_("Trade notes " .. (B.db.notify and "on" or "off"))
  elseif cmd == "clear" then B.db.log = {}; print_("Trade log cleared.")
  else
    if cmd == "" and B.Paused() then print_("paused – /trades on to resume") end
    local shown = 0
    for _, e in ipairs(B.db.log) do
      local who = (e.who or "?"):lower()
      if cmd == "" or who == cmd or who:match("^([^%-]+)") == cmd then
        print_(string.format("%s  %s", when(e.t), B.Text(e)))
        shown = shown + 1
        if shown >= (cmd == "" and 5 or 10) then break end
      end
    end
    if shown == 0 then print_(cmd == "" and "No trades recorded yet." or ("No trades with " .. raw .. ".")) end
  end
end

function B.OnEvent(_, e, a, b)
  if e == "PLAYER_LOGIN" then B.Init()
  elseif e == "TRADE_SHOW" then snap, accepted, stale, closed = nil, nil, false, false; B.Snapshot()
  elseif e == "TRADE_CLOSED" then closed = true
  elseif e == "TRADE_ACCEPT_UPDATE" then B.AcceptUpdate(a, b)
  elseif e == "TRADE_PLAYER_ITEM_CHANGED" or e == "TRADE_TARGET_ITEM_CHANGED" or e == "TRADE_MONEY_CHANGED" then B.Changed()
  elseif e == "UI_INFO_MESSAGE" then
    local done = ERR_TRADE_COMPLETE or "Trade complete."
    if (not secret(a) and a == done) or (not secret(b) and b == done) then B.Complete() end
  elseif e == "PLAYER_REGEN_ENABLED" then B.Flush()
  end
end

-- Saved entries are rebuilt from known fields only: a damaged entry is dropped instead of breaking /trades.
local function cleanItems(list)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, it in ipairs(list) do
    if #out >= 6 then break end
    if type(it) == "table" and type(it.name) == "string" and it.name ~= "" then
      local c = tonumber(it.count) or 1
      out[#out + 1] = { name = it.name, count = (c >= 1 and c < 1e6) and math.floor(c) or 1 }
    end
  end
  return out
end
local function cleanMoney(v) v = tonumber(v) or 0; if v ~= v or v < 0 or v > 1e12 then return 0 end return math.floor(v) end

function B.Sanitize(db)
  local out = { notify = true, log = {} }
  if type(db) ~= "table" then return out end
  if db.notify == false then out.notify = false end
  if type(db.log) == "table" then
    for _, e in ipairs(db.log) do
      if #out.log >= B.KEEP then break end
      if type(e) == "table" and type(e.who) == "string" and e.who ~= "" then
        out.log[#out.log + 1] = { who = e.who, t = tonumber(e.t) or 0, gave = cleanItems(e.gave), got = cleanItems(e.got),
          gaveMoney = cleanMoney(e.gaveMoney), gotMoney = cleanMoney(e.gotMoney) }
      end
    end
  end
  return out
end

-- Is a slash command already used by the game or another addon?
function B.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= B.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "TRADEBOOK" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function B.Init()
  TradebookDB = B.Sanitize(TradebookDB)
  B.db = TradebookDB
  if type(TradebookCharDB) ~= "table" then TradebookCharDB = {} end
  B.char = TradebookCharDB
  for _, ev in ipairs({ "TRADE_SHOW", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED",
                        "TRADE_ACCEPT_UPDATE", "TRADE_CLOSED", "UI_INFO_MESSAGE", "PLAYER_REGEN_ENABLED" }) do B.frame:RegisterEvent(ev) end
  -- the long form always; the short /trades only if nothing else uses it
  SLASH_TRADEBOOK1 = "/tradebook"
  if not B.SlashTaken("/trades") then SLASH_TRADEBOOK2 = "/trades" end
  SlashCmdList.TRADEBOOK = B.Slash
end

B.frame = CreateFrame("Frame")
B.frame:RegisterEvent("PLAYER_LOGIN")
B.frame:SetScript("OnEvent", B.OnEvent)
