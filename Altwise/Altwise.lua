-- Altwise: how rested are my alts?
-- Each time you play a character, its level, XP, rested XP, whether it is resting, its zone and its money are saved.
-- /alts lists all your characters with the rested XP they have built up since you last played them (an estimate: in an
-- inn or city 5% of a level every 8 hours, a quarter of that outside, up to 150% of a level), and when it will be full.
-- Account-wide, nothing is sent.
Altwise = {}
local A = Altwise
A.VERSION = "0.1.3"
A.RATE_TIME = 8 * 3600   -- seconds for 5% of a level while resting
A.CAP = 1.5              -- rested XP cap, in levels
A.MAX_LEVEL = 60

local defaults = { chars = {} }
local key

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff9fd0ffAltwise|r " .. msg) end
A.print = print_

function A.Key() return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") end

function A.Save(now)
  if not key then return end
  now = now or time()
  local c = A.db.chars[key] or {}
  A.db.chars[key] = c
  local _, class = UnitClass("player")
  c.name = UnitName("player")
  c.class = class
  c.level = UnitLevel("player")
  -- UnitXPMax can read 0 for a moment during loading: keep the last good value
  local xpMax = UnitXPMax("player") or 0
  c.xp = UnitXP("player") or 0
  if xpMax > 0 or not c.xpMax then c.xpMax = xpMax end
  c.rested = GetXPExhaustion and GetXPExhaustion() or 0
  c.resting = IsResting and IsResting() and true or false
  c.zone = GetRealZoneText and GetRealZoneText() or c.zone
  c.money = GetMoney and GetMoney() or c.money
  c.t = now
  return c
end

-- Rested XP now, and seconds until it is full (0 if full, nil if max level).
function A.Rested(c, now)
  now = now or time()
  if not c.xpMax or c.xpMax <= 0 or (c.level or 0) >= A.MAX_LEVEL then return nil end
  local cap = c.xpMax * A.CAP
  local perSec = c.xpMax * 0.05 / A.RATE_TIME
  if not c.resting then perSec = perSec / 4 end
  local r = (c.rested or 0) + math.max(0, now - (c.t or now)) * perSec
  if r >= cap then return cap, 0 end
  return r, (cap - r) / perSec
end

local function span(s)
  if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min" end
  if s < 86400 then return string.format("%.1f h", s / 3600) end
  return string.format("%.1f days", s / 86400)
end
A.Span = span

local function ago(s)
  if s < 120 then return "just now" end
  if s < 3600 then return math.floor(s / 60) .. " min ago" end
  if s < 86400 then return math.floor(s / 3600) .. "h ago" end
  return math.floor(s / 86400) .. "d ago"
end

function A.Money(c)
  c = math.floor(c or 0)
  local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
  if g > 0 then return string.format("%dg %02ds", g, s) end
  return s .. "s"
end

function A.List(now)
  now = now or time()
  if key then A.Save(now) end
  local list = {}
  for k, c in pairs(A.db.chars) do list[#list + 1] = { key = k, c = c } end
  table.sort(list, function(a, b)
    if (a.c.level or 0) ~= (b.c.level or 0) then return (a.c.level or 0) > (b.c.level or 0) end
    return a.key < b.key
  end)
  local lines = {}
  for _, e in ipairs(list) do
    local c = e.c
    local color = RAID_CLASS_COLORS and c.class and RAID_CLASS_COLORS[c.class]
    local name = color and string.format("|cff%02x%02x%02x%s|r", math.floor(color.r * 255), math.floor(color.g * 255), math.floor(color.b * 255), e.key) or e.key
    local r, full = A.Rested(c, now)
    local rest
    if not r then rest = (c.level or 0) >= A.MAX_LEVEL and "max level" or "rested ?"
    else
      local pct = math.floor(r * 100 / c.xpMax)
      rest = string.format("rested %d%%", pct) .. (full == 0 and " (full)" or (", full in " .. span(full)))
      if not c.resting and e.key ~= key then rest = rest .. " |cffff8040not in an inn|r" end
    end
    local where = e.key == key and "here" or ((c.zone or "?") .. ", " .. ago(now - (c.t or now)))
    -- an unknown level or purse shows "?", never 0
    local level = type(c.level) == "number" and string.format("%d", c.level) or "?"
    local money = type(c.money) == "number" and A.Money(c.money) or "?"
    lines[#lines + 1] = string.format("   %s %s  %s  %s  (%s)", name, level, rest, money, where)
  end
  return lines
end

A.CMD = "/altwise"
local function help() print_(A.CMD .. "  your characters and their rested XP  ·  " .. A.CMD .. " forget <Name-Realm>") end

function A.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "help" then help()
  elseif cmd == "forget" then
    if rest == "" then print_("Which character? " .. A.CMD .. " forget <Name> or <Name-Realm>"); return end
    local want, found, matches = rest:lower(), nil, {}
    for k in pairs(A.db.chars) do
      if k:lower() == want then found = k end
      if k ~= key and k:lower():sub(1, #want + 1) == want .. "-" then matches[#matches + 1] = k end
    end
    if not found then
      if #matches > 1 then
        table.sort(matches)
        print_("More than one " .. rest .. ": " .. table.concat(matches, ", ") .. ". Type the full Name-Realm."); return
      end
      found = matches[1]
    end
    if not found or found == key then print_("No other character called " .. rest .. "."); return end
    A.db.chars[found] = nil; print_("Forgot " .. found .. ".")
  elseif cmd == "" then
    local lines = A.List()
    print_(#lines .. " character" .. (#lines == 1 and "" or "s") .. ":")
    for _, l in ipairs(lines) do print_(l) end
  else help() end
end

function A.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then A.Init()
  elseif e == "PLAYER_LOGOUT" or e == "PLAYER_UPDATE_RESTING" or e == "PLAYER_LEVEL_UP" or e == "ZONE_CHANGED_NEW_AREA" or e == "PLAYER_XP_UPDATE" then A.Save()
  end
end

-- Saved characters come back as a fresh, checked table: a broken entry or field is dropped instead of breaking /alts.
local function finite(v, lo, hi) return type(v) == "number" and v == v and v >= lo and v <= hi and v or nil end
local function text(v, max) return type(v) == "string" and v ~= "" and v:sub(1, max) or nil end
function A.Clean(chars)
  local out = {}
  if type(chars) ~= "table" then return out end
  for k, c in pairs(chars) do
    if type(k) == "string" and k ~= "" and #k <= 100 and type(c) == "table" then
      out[k] = {
        name = text(c.name, 64), class = text(c.class, 32), zone = text(c.zone, 100),
        level = finite(c.level, 1, 200), xp = finite(c.xp, 0, 1e9), xpMax = finite(c.xpMax, 0, 1e9),
        rested = finite(c.rested, 0, 1e9), resting = c.resting == true, money = finite(c.money, 0, 1e13),
        t = finite(c.t, 0, 1e10),
      }
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function A.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= A.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "ALTWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function A.Init()
  if type(AltwiseDB) ~= "table" then AltwiseDB = {} end
  for k, v in pairs(defaults) do if AltwiseDB[k] == nil then AltwiseDB[k] = (type(v) == "table") and {} or v end end
  AltwiseDB.chars = A.Clean(AltwiseDB.chars)
  A.db = AltwiseDB
  key = A.Key()
  A.Save()
  -- /altwise always; the short /alts only when nothing else uses it
  SLASH_ALTWISE1 = "/altwise"
  if A.SlashFree("/alts") then SLASH_ALTWISE2 = "/alts"; A.CMD = "/alts" else SLASH_ALTWISE2 = nil; A.CMD = "/altwise" end
  SlashCmdList.ALTWISE = A.Slash
end

A.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_UPDATE_RESTING", "PLAYER_LEVEL_UP", "ZONE_CHANGED_NEW_AREA", "PLAYER_XP_UPDATE" }) do A.frame:RegisterEvent(e) end
A.frame:SetScript("OnEvent", A.OnEvent)
