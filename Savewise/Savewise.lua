-- Savewise: how far am I from my mount money?
-- Set a gold goal (/goal 90 Riding and mount). /goal shows how far you are, and, from how much your money grows while you
-- play, roughly how many hours of play are left. One line when you reach it, out of combat. Per character.
Savewise = {}
local S = Savewise
S.VERSION = "0.1.4"
S.MIN_TRACK = 1800     -- seconds of play before an estimate
S.MAX_GAP = 600        -- longer gaps between money changes are not counted as play
S.MAX_GOAL = 99999999999   -- copper: 9,999,999g 99s 99c, the most a character can hold
S.cmd = "/savewise"    -- the short /goal only when nothing else uses it

-- Your money, or nil while it cannot be read (a hidden or missing value is unknown, not zero).
function S.ReadMoney()
  local ok, m = pcall(GetMoney)
  if not ok or type(m) ~= "number" or (issecretvalue and issecretvalue(m)) or m ~= m or m < 0 then return nil end
  return m
end


local function print_(msg)
  if S.cmd ~= "/goal" then msg = msg:gsub("/goal%f[%W]", S.cmd) end
  DEFAULT_CHAT_FRAME:AddMessage("|cffffe080Savewise|r " .. msg)
end
S.print = print_

function S.Money(c)
  local neg = c < 0
  c = math.abs(math.floor(c))
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out
  if g > 0 then out = string.format("%dg %02ds", g, s) elseif s > 0 then out = string.format("%ds %02dc", s, cp) else out = cp .. "c" end
  return (neg and "-" or "") .. out
end

-- Split "/goal" text into the amount words and the name: "90 strider" -> "90", "strider"; "12g 50s Mount" -> "12g 50s", "Mount".
-- A unit letter only counts when it ends the word, so a name starting with s, g or c stays whole.
function S.Split(text)
  local amount, rest = {}, text
  while true do
    local word, after = rest:match("^(%S+)%s*(.-)$")
    if not word then break end
    local n, u = word:lower():match("^(%d+)([gsc]?)$")
    if not n then
      -- "12g50s" written together
      if word:lower():match("^%d+[gsc]%d") and word:lower():match("^[%dgsc]+$") then n = word end
    end
    if not n then break end
    amount[#amount + 1] = word
    rest = after
  end
  return table.concat(amount, " "), rest
end

-- "90", "90g", "12g 50s", "75s" -> copper
function S.Parse(text)
  text = (text or ""):lower()
  local total, found = 0, false
  for n, unit in text:gmatch("(%d+)%s*([gsc]?)") do
    found = true
    n = tonumber(n) + 0.0   -- a float: large amounts must not wrap in 32-bit integer test interpreters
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
  local c, money = S.char, S.ReadMoney()
  if not c then return end
  -- money that cannot be read is skipped: the next readable change is counted from the last known amount
  if not money then return end
  -- time away from the keyboard is not play time
  if UnitIsAFK and UnitIsAFK("player") then c.lastT = nil end
  if c.lastT and now - c.lastT <= S.MAX_GAP then c.played = c.played + (now - c.lastT) end
  c.lastT = now
  if c.lastMoney then c.gained = c.gained + (money - c.lastMoney) end
  c.lastMoney = money
  if c.goal and not c.reached and money >= c.goal.amount then
    c.reached = true
    c.pending = true   -- saved: a /reload in combat does not lose the message
  end
  S.Flush()
end

-- Paused on this character (/goal off): money is still tracked quietly, but nothing is said.
function S.Paused() return S.char ~= nil and S.char.paused == true end

function S.Flush()
  local c = S.char
  if not c or not c.pending or S.Paused() or (InCombatLockdown and InCombatLockdown()) then return false end
  c.pending = nil
  local g = c.goal
  if not g then return false end
  print_(string.format("|cff40ff40Goal reached|r: you have %s for %s.", S.Money(g.amount), g.name))
  return true
end

function S.Status()
  local c, money = S.char, S.ReadMoney()
  local g = c.goal
  if not g then return nil end
  if not money then return string.format("%s: %s. Your money cannot be read right now; try again in a moment.", g.name, S.Money(g.amount)) end
  local pct = math.min(100, math.floor(money * 100 / g.amount))
  local left = g.amount - money
  if left <= 0 then return string.format("%s: %s of %s, done.", g.name, S.Money(money), S.Money(g.amount)) end
  local rate = S.Rate()
  local eta = rate and string.format(", about %.1f h of play at %s/h", left / rate, S.Money(rate)) or ""
  return string.format("%s: %s of %s (%d%%), %s to go%s.", g.name, S.Money(money), S.Money(g.amount), pct, S.Money(left), eta)
end

local function help()
  print_("/goal <amount> [name]  e.g. /goal 90g Mount  ·  /goal  progress  ·  /goal clear")
  print_("/goal off  pause on this character (money is still tracked, nothing is said)  ·  /goal on  resume")
end

function S.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local lc = text:lower()
  if lc == "help" then help()
  elseif lc == "off" or lc == "pause" then S.char.paused = true; print_("Paused on this character. /goal on to resume.")
  elseif lc == "on" or lc == "resume" then S.char.paused = nil; print_("On again: one line when you reach your goal.")
  elseif lc == "" and S.Paused() then print_("Paused – /goal on to resume.")
  elseif lc == "clear" then S.char.goal = nil; print_("Goal cleared.")
  elseif lc == "" then
    local st = S.Status()
    if not st then help(); return end
    print_(st)
  else
    local amountText, name = S.Split(text)
    local amount = amountText ~= "" and S.Parse(amountText) or nil
    if not amount or amount <= 0 or amount > S.MAX_GOAL then help(); return end
    -- after a reached goal (usually bought: a big one-off spend) the earnings rate starts over for the new goal;
    -- changing a goal you are still saving for keeps it
    if S.char.reached then S.char.played, S.char.gained = 0, 0 end
    S.char.goal = { amount = amount, name = (name ~= "" and name) or "Goal" }
    local money = S.ReadMoney()
    S.char.reached = money ~= nil and money >= amount
    S.char.pending = nil
    print_(S.Status())
  end
end

function S.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "PLAYER_MONEY" then S.Track()
  elseif e == "PLAYER_REGEN_ENABLED" then S.Flush()
  end
end

local function num(v, lo, hi)
  if type(v) ~= "number" or v ~= v or v < lo or v > hi then return nil end
  return v
end

-- A fresh, checked copy of the saved data: anything damaged or of the wrong type is dropped, not trusted.
function S.Sanitize(src)
  local out = { chars = {} }
  if type(src) ~= "table" or type(src.chars) ~= "table" then return out end
  for k, c in pairs(src.chars) do
    if type(k) == "string" and type(c) == "table" then
      local n = {
        played = num(c.played, 0, 1e9) or 0,
        gained = num(c.gained, -1e13, 1e13) or 0,
        reached = c.reached == true or nil,
        pending = c.pending == true or nil,
        paused = c.paused == true or nil,
      }
      local g = c.goal
      if type(g) == "table" and num(g.amount, 1, S.MAX_GOAL) then
        n.goal = { amount = math.floor(g.amount), name = (type(g.name) == "string" and g.name ~= "") and g.name:sub(1, 100) or "Goal" }
      else
        n.reached, n.pending = nil, nil
      end
      out.chars[k] = n
    end
  end
  return out
end

-- Is a slash command already used by the game or another addon?
function S.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "SAVEWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function S.Init()
  SavewiseDB = S.Sanitize(SavewiseDB)
  S.db = SavewiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  S.db.chars[key] = S.db.chars[key] or { played = 0, gained = 0 }
  S.char = S.db.chars[key]
  S.char.lastT, S.char.lastMoney = GetTime(), S.ReadMoney()     -- money changes while logged out are not counted
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(60, function() S.Track() end) end
  -- "/savewise" always; the short "/goal" only if no other addon (or the game) already uses it
  SLASH_SAVEWISE1 = "/savewise"
  if SLASH_SAVEWISE2 == nil and not S.SlashTaken("/goal") then SLASH_SAVEWISE2 = "/goal" end
  S.cmd = (SLASH_SAVEWISE2 == "/goal") and "/goal" or "/savewise"
  SlashCmdList.SAVEWISE = S.Slash
  S.Flush()
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_MONEY", "PLAYER_REGEN_ENABLED" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
