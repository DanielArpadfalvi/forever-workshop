-- Savewise: how far am I from my mount money?
-- Set a gold goal (/goal 90 Riding and mount). /goal shows how far you are, and, from how much your money grows while you
-- play, roughly how many hours of play are left. One line when you reach it, out of combat. Per character.
Savewise = {}
local S = Savewise
S.VERSION = "0.1.0"
S.MIN_TRACK = 1800     -- seconds of play before an estimate
S.MAX_GAP = 600        -- longer gaps between money changes are not counted as play

local defaults = { chars = {} }
local pending

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffe080Savewise|r " .. msg) end
S.print = print_

function S.Money(c)
  local neg = c < 0
  c = math.abs(math.floor(c))
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out
  if g > 0 then out = string.format("%dg %02ds", g, s) elseif s > 0 then out = string.format("%ds %02dc", s, cp) else out = cp .. "c" end
  return (neg and "-" or "") .. out
end

-- "90", "90g", "12g 50s", "75s" -> copper
function S.Parse(text)
  text = (text or ""):lower()
  local total, found = 0, false
  for n, unit in text:gmatch("(%d+)%s*([gsc]?)") do
    found = true
    n = tonumber(n)
    if unit == "s" then total = total + n * 100 elseif unit == "c" then total = total + n else total = total + n * 10000 end
  end
  return found and total or nil
end

function S.Rate()
  local c = S.char
  if c.played < S.MIN_TRACK or c.gained <= 0 then return nil end
  return c.gained / (c.played / 3600)
end

function S.Track(now)
  now = now or GetTime()
  local c, money = S.char, GetMoney()
  if c.lastT and now - c.lastT <= S.MAX_GAP then c.played = c.played + (now - c.lastT) end
  c.lastT = now
  if c.lastMoney then c.gained = c.gained + (money - c.lastMoney) end
  c.lastMoney = money
  if c.goal and not c.reached and money >= c.goal.amount then
    c.reached = true
    pending = true
  end
  S.Flush()
end

function S.Flush()
  if not pending or (InCombatLockdown and InCombatLockdown()) then return false end
  pending = nil
  local g = S.char.goal
  print_(string.format("|cff40ff40Goal reached|r: you have %s for %s.", S.Money(g.amount), g.name))
  return true
end

function S.Status()
  local c, money = S.char, GetMoney()
  local g = c.goal
  if not g then return nil end
  local pct = math.min(100, math.floor(money * 100 / g.amount))
  local left = g.amount - money
  if left <= 0 then return string.format("%s: %s of %s, done.", g.name, S.Money(money), S.Money(g.amount)) end
  local rate = S.Rate()
  local eta = rate and string.format(", about %.1f h of play at %s/h", left / rate, S.Money(rate)) or ""
  return string.format("%s: %s of %s (%d%%), %s to go%s.", g.name, S.Money(money), S.Money(g.amount), pct, S.Money(left), eta)
end

local function help() print_("/goal <amount> [name]  e.g. /goal 90g Mount  ·  /goal  progress  ·  /goal clear") end

function S.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local lc = text:lower()
  if lc == "help" then help()
  elseif lc == "clear" then S.char.goal = nil; print_("Goal cleared.")
  elseif lc == "" then
    local st = S.Status()
    if not st then help(); return end
    print_(st)
  else
    local amountText, name = text:match("^([%d%sgsc]*%d+%s*[gsc]?)%s*(.*)$")
    local amount = S.Parse(amountText)
    if not amount or amount <= 0 then help(); return end
    S.char.goal = { amount = amount, name = (name ~= "" and name) or "Goal" }
    S.char.reached = GetMoney() >= amount
    print_(S.Status())
  end
end

function S.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "PLAYER_MONEY" then S.Track()
  elseif e == "PLAYER_REGEN_ENABLED" then S.Flush()
  end
end

function S.Init()
  SavewiseDB = SavewiseDB or {}
  for k, v in pairs(defaults) do if SavewiseDB[k] == nil then SavewiseDB[k] = (type(v) == "table") and {} or v end end
  S.db = SavewiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  S.db.chars[key] = S.db.chars[key] or { played = 0, gained = 0 }
  S.char = S.db.chars[key]
  S.char.lastT, S.char.lastMoney = GetTime(), GetMoney()     -- money changes while logged out are not counted
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(60, function() S.Track() end) end
  SLASH_SAVEWISE1 = "/goal"; SLASH_SAVEWISE2 = "/savewise"
  SlashCmdList.SAVEWISE = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_MONEY", "PLAYER_REGEN_ENABLED" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
