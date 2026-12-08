-- Tradebook: what did I give, and what did I get?
-- Every completed trade is written down: with whom, when, the items and money that went each way. After the trade,
-- one line (out of combat) sums it up. /trades shows your last trades, /trades <name> the ones with one player.
-- Useful when someone asks "did I already pay you?". Nothing is sent to anyone.
Tradebook = {}
local B = Tradebook
B.VERSION = "0.1.0"
B.KEEP = 200

local defaults = { notify = true, log = {} }
local snap            -- current trade snapshot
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

local function items(info, linkf)
  local out = {}
  for i = 1, 6 do
    local name, _, count = info(i)
    if name then out[#out + 1] = { name = (linkf and linkf(i)) or name, count = count or 1 } end
  end
  return out
end

function B.Snapshot()
  local who = UnitName("NPC")
  if not who or (snap and snap.locked) then return snap end
  snap = {
    who = who, t = time(),
    gave = items(GetTradePlayerItemInfo, GetTradePlayerItemLink), got = items(GetTradeTargetItemInfo, GetTradeTargetItemLink),
    gaveMoney = GetPlayerTradeMoney and GetPlayerTradeMoney() or 0, gotMoney = GetTargetTradeMoney and GetTargetTradeMoney() or 0,
  }
  return snap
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
  if not snap then return nil end
  local e = snap
  snap = nil
  e.locked = nil
  table.insert(B.db.log, 1, e)
  while #B.db.log > B.KEEP do table.remove(B.db.log) end
  if B.db.notify then queue[#queue + 1] = "Trade with " .. B.Text(e) .. "." end
  B.Flush()
  return e
end

function B.Flush()
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  return k
end

local function when(t)
  local d = math.floor((time() - (t or 0)) / 86400)
  if d <= 0 then return date("%H:%M", t) end
  return d == 1 and "yesterday" or (d .. " days ago")
end

local function help() print_("/trades  last trades  ·  /trades <name>  ·  /trades notify on|off  ·  /trades clear") end

function B.Slash(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "notify" then B.db.notify = arg ~= "off"; print_("Trade notes " .. (B.db.notify and "on" or "off"))
  elseif cmd == "clear" then B.db.log = {}; print_("Trade log cleared.")
  else
    local shown = 0
    for _, e in ipairs(B.db.log) do
      if cmd == "" or e.who:lower() == cmd then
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
  elseif e == "TRADE_SHOW" then snap = nil; B.Snapshot()
  elseif e == "TRADE_ACCEPT_UPDATE" then
    -- once both sides accepted, keep that picture: the slots may empty before "Trade complete" arrives
    if snap then snap.locked = nil end
    B.Snapshot()
    if snap and a == 1 and b == 1 then snap.locked = true end
  elseif e == "TRADE_PLAYER_ITEM_CHANGED" or e == "TRADE_TARGET_ITEM_CHANGED" or e == "TRADE_MONEY_CHANGED" then B.Snapshot()
  elseif e == "UI_INFO_MESSAGE" then
    local done = ERR_TRADE_COMPLETE or "Trade complete."
    if a == done or b == done then B.Complete() end
  elseif e == "PLAYER_REGEN_ENABLED" then B.Flush()
  end
end

function B.Init()
  TradebookDB = TradebookDB or {}
  for k, v in pairs(defaults) do if TradebookDB[k] == nil then TradebookDB[k] = (type(v) == "table") and {} or v end end
  B.db = TradebookDB
  for _, ev in ipairs({ "TRADE_SHOW", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_MONEY_CHANGED",
                        "TRADE_ACCEPT_UPDATE", "UI_INFO_MESSAGE", "PLAYER_REGEN_ENABLED" }) do B.frame:RegisterEvent(ev) end
  SLASH_TRADEBOOK1 = "/trades"; SLASH_TRADEBOOK2 = "/tradebook"
  SlashCmdList.TRADEBOOK = B.Slash
end

B.frame = CreateFrame("Frame")
B.frame:RegisterEvent("PLAYER_LOGIN")
B.frame:SetScript("OnEvent", B.OnEvent)
