-- Magyar Óra: minden időpont magyar idő szerint, és átváltás, ha külföldről játszol.
-- /ora: magyar idő, a te helyi időd és a szerveridő; napi és heti reset magyar időben;
-- a mentett kazamaták/raidek lejárata. "/ora 20:30" átváltja a magyar raididőt a te idődre.
-- Ha nem Magyarországról játszol, a guild/party chatben az időpontok mellé kiírja: (nálad 19:30).

-- The 12.x client moved ChatFrame_AddMessageEventFilter to ChatFrameUtil; the old name is only a
-- deprecation fallback (loadDeprecationFallbacks), so ChatFrameUtil is tried first.
local function AddChatFilter(event, fn)
  local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if add then add(event, fn) return true end
  return false
end

local MI = {}
_G.MagyarOra = MI
MI.VERSION = "0.1.5"
local DEFAULTS = { mark = true, alert = true, sound = true, ekezet = false, alerted = {} }
local db

local function S(s)
  if (Ekezetfix and Ekezetfix.active) or (db and db.ekezet) then return s end
  return (s:gsub("ő", "ö"):gsub("ű", "ü"):gsub("Ő", "Ö"):gsub("Ű", "Ü"))
end
-- A number the game gave us, or nil if it is hidden (secret) or not a number.
local function num(v)
  if v == nil or (issecretvalue and issecretvalue(v)) or type(v) ~= "number" then return nil end
  return v
end
local function str(v)
  if v == nil or (issecretvalue and issecretvalue(v)) or type(v) ~= "string" then return nil end
  return v
end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(S("|cffd94f4fMagyar Óra:|r " .. msg)) end
-- /ora off: szünetel ezen a karakteren (nincs chatjelölés, reset-figyelmeztetés, óra-tooltip sor).
local function paused() return MagyarOraCharDB and MagyarOraCharDB.paused and true or false end
MI.IsPaused = paused

-- Naptár-számítás (UTC), hogy a magyar nyári időszámítást a gép időzónájától függetlenül tudjuk.
local function daysFromCivil(y, m, d)
  y = m <= 2 and y - 1 or y
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local mp = (m + 9) % 12
  local doy = math.floor((153 * mp + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end
local function civilFromDays(z)
  z = z + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp < 10 and mp + 3 or mp - 9
  if m <= 2 then y = y + 1 end
  return y, m, d
end
MI.civilFromDays = civilFromDays
local function daysInMonth(y, m)
  if m == 2 then return (y % 4 == 0 and (y % 100 ~= 0 or y % 400 == 0)) and 29 or 28 end
  return ({ 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 })[m]
end
-- A hónap utolsó vasárnapja 01:00 UTC: ekkor vált az EU (és Magyarország) nyári időre és vissza.
local function lastSundayUTC(y, m)
  local days = daysFromCivil(y, m, daysInMonth(y, m))
  local wd = (days + 4) % 7          -- 1970-01-01 csütörtök volt; 0 = vasárnap
  return (days - wd) * 86400 + 3600
end
MI.lastSundayUTC = lastSundayUTC

-- Magyar idő eltolása UTC-hez képest: télen +1, nyáron +2 óra.
function MI.HuOffset(utc)
  utc = utc or time()
  local y = civilFromDays(math.floor(utc / 86400))
  return (utc >= lastSundayUTC(y, 3) and utc < lastSundayUTC(y, 10)) and 7200 or 3600
end

-- A gép helyi idejének eltolása UTC-hez képest.
function MI.LocalOffset(t)
  t = t or time()
  local ok, off = pcall(function()
    local l, u = date("*t", t), date("!*t", t)
    u.isdst = l.isdst
    return t - time(u)
  end)
  -- if the clock cannot be read, take the computer for being on Hungarian time (no conversions)
  if not ok or type(off) ~= "number" then return MI.HuOffset(t) end
  return off
end

-- A szerver ideje: GetGameTime() órája és perce, félórára kerekített eltolásként.
function MI.ServerOffset(utc)
  if not GetGameTime then return nil end
  local okc, h, m = pcall(GetGameTime)
  h, m = okc and num(h), okc and num(m)
  if not h or not m then return nil end
  utc = utc or time()
  local utcMin = math.floor(utc % 86400 / 60)
  local diff = (h * 60 + m) - utcMin
  if diff > 14 * 60 then diff = diff - 1440 elseif diff < -12 * 60 then diff = diff + 1440 end
  return math.floor(diff / 30 + 0.5) * 30 * 60
end

local function hhmm(utc, off)
  local s = math.floor((utc + off) % 86400)
  return ("%02d:%02d"):format(math.floor(s / 3600), math.floor(s % 3600 / 60))
end
MI.hhmm = hhmm

MI.DAYS = { "vasárnap", "hétfő", "kedd", "szerda", "csütörtök", "péntek", "szombat" }

-- "ma 09:00", "holnap 09:00", "szerda 09:00" magyar idő szerint.
function MI.When(utc, now)
  now = now or time()
  local off = MI.HuOffset(utc)
  local dayThen = math.floor((utc + off) / 86400)
  local dayNow = math.floor((now + MI.HuOffset(now)) / 86400)
  local d = dayThen - dayNow
  local name
  if d == 0 then name = "ma" elseif d == 1 then name = "holnap"
  else name = MI.DAYS[(dayThen + 4) % 7 + 1] end
  return name .. " " .. hhmm(utc, off)
end

function MI.Duration(sec)
  sec = math.max(0, math.floor(sec or 0))
  local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
  if d > 0 then return ("%d nap %d óra"):format(d, h) end
  if h > 0 then return ("%d óra %d perc"):format(h, m) end
  return ("%d perc"):format(m)
end

-- "+1", "-6", "+3,5" (half-hour zones such as India or Newfoundland)
function MI.HourDiff(sec)
  local h = sec / 3600
  if h == math.floor(h) then return ("%+d"):format(h) end
  return (("%+.1f"):format(h):gsub("%.", ","))
end

local function offLabel(off)
  local h = off / 3600
  local s = (h == math.floor(h)) and ("%+d"):format(h) or ("%+.1f"):format(h)
  return "UTC" .. s
end

local function call(fn)
  if not fn then return nil end
  local ok, v = pcall(fn)
  v = ok and num(v)
  if v and v > 0 then return v end
end
function MI.DailyReset()
  return call(C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset) or call(GetQuestResetTime)
end
function MI.WeeklyReset()
  return call(C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset)
end

function MI.Lockouts()
  local out = {}
  if not GetNumSavedInstances or not GetSavedInstanceInfo then return out end
  local okn, count = pcall(GetNumSavedInstances)
  count = okn and num(count)
  if not count then return out, true end   -- the list could not be read: unknown, not "none"
  for i = 1, count do
    local ok, name, _, reset, _, locked, extended, _, _, _, diffName = pcall(GetSavedInstanceInfo, i)
    if not ok then return out, true end
    name, reset = str(name), num(reset)
    if issecretvalue and (issecretvalue(locked) or issecretvalue(extended)) then return out, true end
    -- an extended lockout is a saved one too
    if name and (locked or extended) and reset and reset > 0 then
      out[#out + 1] = { name = name, reset = reset, diff = str(diffName) }
    end
  end
  table.sort(out, function(a, b) return a.reset < b.reset end)
  return out
end

function MI.Report()
  local now = time()
  local hu, loc, srv = MI.HuOffset(now), MI.LocalOffset(now), MI.ServerOffset(now)
  say(("Magyar idő: |cffffffff%s|r (%s)"):format(hhmm(now, hu), hu == 7200 and "nyári időszámítás" or "téli időszámítás"))
  if loc ~= hu then say(("Nálad: |cffffffff%s|r (%s, %s óra a magyarhoz képest)"):format(hhmm(now, loc), offLabel(loc), MI.HourDiff(loc - hu))) end
  if srv and srv ~= hu then say(("Szerveridő: |cffffffff%s|r (%s)"):format(hhmm(now, srv), offLabel(srv))) end
  local d, w = MI.DailyReset(), MI.WeeklyReset()
  if d then say(("Napi reset: %s, %s múlva"):format(MI.When(now + d, now), MI.Duration(d))) end
  if w then say(("Heti reset: %s, %s múlva"):format(MI.When(now + w, now), MI.Duration(w))) end
  local locks, partial = MI.Lockouts()
  for i = 1, math.min(8, #locks) do
    local l = locks[i]
    say(("  %s%s: lejár %s (%s múlva)"):format(l.name, l.diff and l.diff ~= "" and (" (" .. l.diff .. ")") or "", MI.When(now + l.reset, now), MI.Duration(l.reset)))
  end
  if partial then say("A mentett kazamaták listáját most nem tudom teljesen leolvasni, próbáld újra később.")
  elseif #locks == 0 and GetNumSavedInstances then say("Nincs mentett kazamata vagy raid.") end
end

-- "20:30" értelmezése egy adott eltolásban (ma), és átváltása a többibe.
function MI.Convert(text, from)
  local h, m = (text or ""):match("^(%d%d?)[:%.](%d%d)$")
  if not h then h = (text or ""):match("^(%d%d?)$"); m = h and "00" end
  h, m = tonumber(h), tonumber(m)
  if not h or h > 23 or m > 59 then return nil end
  local now = time()
  local offs = { hu = MI.HuOffset(now), loc = MI.LocalOffset(now), srv = MI.ServerOffset(now) }
  if from == "srv" and not offs.srv then return nil, "srv" end   -- the server time is not known: no silent switch to Hungarian
  local base = offs[from] or offs.hu
  -- a "from" időzóna mai napjának h:m-je UTC-ben
  local dayStart = math.floor((now + base) / 86400) * 86400 - base
  local utc = dayStart + h * 3600 + m * 60
  return { hu = hhmm(utc, offs.hu), loc = hhmm(utc, offs.loc), srv = offs.srv and hhmm(utc, offs.srv), utc = utc, offs = offs }
end

-- Chatjelölés: csak ha a helyi időd eltér a magyartól (külföldön élőknek).
function MI.Mark(msg, now)
  if not db or not db.mark or paused() or type(msg) ~= "string" then return nil end
  now = now or time()
  local hu, loc = MI.HuOffset(now), MI.LocalOffset(now)
  if hu == loc then return nil end
  local notes, n = {}, 0
  for h, sep, m, after in msg:gmatch("%f[%d](%d%d?)([:%.])(%d%d)%f[%D](.?)") do
    -- with a dot it is a time only when a space, a comma or the end follows: "1.50g" is a price, "12.08-án" and
    -- "12.08." are dates, "1.15.2" a version
    local dotted = sep == "." and not (after == "" or after:match("[%s,;!?%)]"))
    local c = not dotted and MI.Convert(h .. ":" .. m, "hu")
    if c and not notes[c.loc] then
      notes[c.loc] = true
      n = n + 1
      if n > 2 then break end
      notes[#notes + 1] = c.loc
    end
  end
  if #notes == 0 then return nil end
  return " |cff8a8a8a(nálad " .. table.concat(notes, ", ") .. ")|r"
end

local MARK_EVENTS = { "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
  "CHAT_MSG_RAID_LEADER", "CHAT_MSG_WHISPER", "CHAT_MSG_CHANNEL", "CHAT_MSG_COMMUNITIES_CHANNEL" }
local function filter(_, event, msg, author, ...)
  if not db or (issecretvalue and issecretvalue(msg)) then return false end
  local note = MI.Mark(msg)
  if note then return false, msg .. S(note), author, ... end
  return false
end
MI.Filter = filter

-- Figyelmeztetés 15 perccel a reset előtt.
function MI.Tick(now)
  if not db or not db.alert or paused() then return end
  now = now or time()
  -- One warning per reset. The weekly reset is also a daily one: then only the weekly is announced.
  local function check(kind, sec, label)
    if not sec or sec > 900 or sec <= 0 then return end
    -- resets fall on a 10-minute mark; rounding (not flooring) keeps a second of clock jitter in the same bucket
    local at = math.floor((now + sec + 300) / 600)
    if db.alerted["w" .. at] or db.alerted[kind .. at] then return end
    for k in pairs(db.alerted) do
      local t = type(k) == "string" and tonumber(k:match("%d+$"))
      if not t or t < at - 6 then db.alerted[k] = nil end
    end
    db.alerted[kind .. at] = true
    say(("%s %s múlva (%s magyar idő)."):format(label, MI.Duration(sec + 59), hhmm(now + sec, MI.HuOffset(now + sec))))
    if db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.ALARM_CLOCK_WARNING_3) or 12867) end
    return true
  end
  check("w", MI.WeeklyReset(), "Heti reset")
  check("d", MI.DailyReset(), "Napi reset")
end

local function hookClock()
  local btn = _G.TimeManagerClockButton
  if not btn or not btn.HookScript or MI.clockHooked then return end
  MI.clockHooked = true
  btn:HookScript("OnEnter", function()
    if not GameTooltip or paused() then return end
    local now = time()
    GameTooltip:AddLine(" ")
    GameTooltip:AddDoubleLine(S("Magyar idő"), hhmm(now, MI.HuOffset(now)), 0.85, 0.3, 0.3, 1, 1, 1)
    local d, w = MI.DailyReset(), MI.WeeklyReset()
    if d then GameTooltip:AddDoubleLine(S("Napi reset"), S(MI.Duration(d)), 0.8, 0.8, 0.8, 1, 1, 1) end
    if w then GameTooltip:AddDoubleLine(S("Heti reset"), S(MI.Duration(w)), 0.8, 0.8, 0.8, 1, 1, 1) end
    GameTooltip:Show()
  end)
end

local ev = CreateFrame("Frame")
MI.events = ev
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN" }) do ev:RegisterEvent(e) end

-- Is a slash command free (not used by the game or another addon)?
function MI.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.MAGYARORA then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "MAGYARORA" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 == "Blizzard_TimeManager" then hookClock() end
    if arg1 ~= "MagyarOra" then return end
    if type(MagyarOraDB) ~= "table" then MagyarOraDB = {} end
    db = MagyarOraDB
    -- damaged or foreign saved values fall back to the defaults
    for k, v in pairs(DEFAULTS) do if type(db[k]) ~= type(v) then db[k] = type(v) == "table" and {} or v end end
    local alerted, n = {}, 0
    for k, v in pairs(db.alerted) do
      if type(k) == "string" and v == true and k:match("^[dw]%d+$") and n < 50 then alerted[k] = true; n = n + 1 end
    end
    db.alerted = alerted
    MI.db = db
    if type(MagyarOraCharDB) ~= "table" then MagyarOraCharDB = {} end
    for _, e in ipairs(MARK_EVENTS) do AddChatFilter(e, filter) end
  elseif event == "PLAYER_LOGIN" then
    -- the short /ora only when the game or another addon does not use it (every addon has loaded by now)
    if SLASH_MAGYARORA2 == nil and MI.SlashFree("/ora") then SLASH_MAGYARORA2 = "/ora" end
    if MI.ticker then return end   -- PLAYER_LOGIN comes once; no second ticker
    hookClock()
    if RequestRaidInfo then RequestRaidInfo() end
    if C_Timer and C_Timer.NewTicker then MI.ticker = C_Timer.NewTicker(30, function() MI.Tick() end) end
  end
end)

SLASH_MAGYARORA1 = "/magyarora"
SlashCmdList.MAGYARORA = function(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  local function showConv(c, fromLabel, raw)
    if not c then
      if fromLabel == "Szerveridő" and MI.Convert("12:00", "srv") == nil then say("a szerveridőt most nem tudom leolvasni, próbáld később."); return end
      say("az időt így add meg: /ora 20:30 (vagy /ora helyi 19:30, /ora szerver 20:00)"); return
    end
    local parts = { ("|cffffffff%s|r magyar idő"):format(c.hu) }
    if c.offs.loc ~= c.offs.hu then parts[#parts + 1] = ("|cffffffff%s|r nálad"):format(c.loc) end
    if c.srv and c.offs.srv ~= c.offs.hu then parts[#parts + 1] = ("|cffffffff%s|r szerveridő"):format(c.srv) end
    if #parts == 1 then say(("%s %s: nálad és a szerveren is ugyanennyi."):format(fromLabel, c.hu)); return end
    say(fromLabel .. " " .. raw .. ": " .. table.concat(parts, " = "))
  end
  if cmd == "off" or cmd == "ki" or cmd == "pause" then
    MagyarOraCharDB.paused = true; say("szünetel ezen a karakteren. /ora on: újra bekapcsol.")
  elseif cmd == "on" or cmd == "be" or cmd == "resume" then
    MagyarOraCharDB.paused = nil; say("újra bekapcsolva.")
  elseif cmd == "" and paused() then say("szünetel – /ora on a folytatáshoz")
  elseif cmd == "hang" or cmd == "sound" then
    db.sound = not db.sound; say("hang a reset-figyelmeztetésnél: " .. (db.sound and "be" or "ki"))
  elseif cmd:match("^%d") then showConv(MI.Convert(cmd, "hu"), "Magyar idő", cmd)
  elseif cmd == "helyi" then showConv(MI.Convert(rest, "loc"), "Helyi idő", rest)
  elseif cmd == "szerver" then showConv(MI.Convert(rest, "srv"), "Szerveridő", rest)
  elseif cmd == "jelol" or cmd == "jelöl" then db.mark = not db.mark; say("időpontok átváltása a chatben: " .. (db.mark and "be" or "ki"))
  elseif cmd == "riaszt" then db.alert = not db.alert; say("figyelmeztetés 15 perccel a reset előtt: " .. (db.alert and "be" or "ki"))
  elseif cmd == "ekezet" then db.ekezet = not db.ekezet; say(db.ekezet and "ő és ű betűk bekapcsolva" or "ő/ű helyett ö/ü (vagy telepítsd az Ékezetfixet)")
  elseif cmd == "help" then
    if SLASH_MAGYARORA2 == nil then say("az /ora-t egy másik addon használja, itt a /magyarora működik.") end
    say("v" .. MI.VERSION .. ": /ora | /ora 20:30 | helyi 19:30 | szerver 20:00 | jelol | riaszt | hang | off / on (szünet ezen a karakteren)")
  else MI.Report() end
end
