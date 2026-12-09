-- Alarmwise: remind me in 7 minutes.
-- Personal timers and alarms: "/timer 7m rare respawn", "/timer 1h30m auction ends", "/timer at 20:30 raid invites".
-- When one is due you get a line in chat, a message in the middle of your screen and a sound, only on your own
-- screen. In combat the alarm waits until the fight is over. Timers survive a reload or logout.
Alarmwise = {}
local A = Alarmwise
A.VERSION = "0.1.3"
A.MAX = 10

-- due: alarms waiting for the fight to end; saved, so a /reload or logout in combat does not lose them
local defaults = { timers = {}, sound = true, due = {}, screen = true }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff70b0ffAlarmwise|r " .. msg) end
A.print = print_

-- "7m", "90s", "1h30m", "2:30" (minutes:seconds), "15" (minutes) -> seconds, or nil.
function A.Duration(s)
  if not s or s == "" then return nil end
  local m, sec = s:match("^(%d+):(%d%d)$")
  if m then
    local total = tonumber(m) * 60 + tonumber(sec)
    return total > 0 and total or nil
  end
  if s:match("^%d+$") then return tonumber(s) > 0 and tonumber(s) * 60 or nil end
  local total, rest = 0, s
  while rest ~= "" do
    local n, u, r = rest:match("^(%d+)([hms])(.*)$")
    if not n then return nil end
    total = total + tonumber(n) * (u == "h" and 3600 or (u == "m" and 60 or 1))
    rest = r
  end
  return total > 0 and total or nil
end

-- "20:30" -> seconds from now until that local clock time (tomorrow if already past).
function A.Until(hhmm, now)
  local h, m = (hhmm or ""):match("^(%d%d?):(%d%d)$")
  h, m = tonumber(h), tonumber(m)
  if not h or h > 23 or m > 59 then return nil end
  local t = date("*t", now)
  local secs = (h * 3600 + m * 60) - (t.hour * 3600 + t.min * 60 + t.sec)
  if secs <= 0 then secs = secs + 86400 end
  return secs
end

local function left(s)
  s = math.max(0, math.floor(s))
  if s >= 3600 then return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s / 60) % 60) end
  if s >= 60 then return string.format("%dm %02ds", math.floor(s / 60), s % 60) end
  return s .. "s"
end
A.Left = left

function A.Add(secs, text)
  if #A.db.timers >= A.MAX then print_("Ten timers already; /timer cancel <n> first."); return nil end
  local t = { at = time() + secs, text = (text and text ~= "") and text or "Timer" }
  A.db.timers[#A.db.timers + 1] = t
  table.sort(A.db.timers, function(a, b) return a.at < b.at end)
  print_(string.format("\"%s\" in %s (at %s).", t.text, left(secs), date("%H:%M", t.at)))
  return t
end

function A.Check()
  local now = time()
  local keep = {}
  for _, t in ipairs(A.db.timers) do
    if t.at <= now then A.db.due[#A.db.due + 1] = t else keep[#keep + 1] = t end
  end
  A.db.timers = keep
  return A.Ring()
end

function A.Ring()
  local due = A.db.due
  if #due == 0 or A.IsPaused() or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #due
  for _, t in ipairs(due) do
    local late = time() - t.at
    print_(string.format("|cffffd040%s|r%s", t.text, late > 60 and string.format(" (due %s ago)", left(late)) or ""))
    if A.db.screen ~= false and RaidNotice_AddMessage and RaidWarningFrame then
      RaidNotice_AddMessage(RaidWarningFrame, t.text, ChatTypeInfo and ChatTypeInfo.RAID_WARNING or { r = 1, g = 0.8, b = 0.2 })
    end
  end
  if A.db.sound and PlaySound then PlaySound((SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
  A.db.due = {}
  return k
end

local function help()
  print_("/timer 7m text  ·  /timer 1h30m text  ·  /timer at 20:30 text  ·  /timer (list)  ·  /timer cancel <n>  ·  /timer clear")
  print_("/timer off|on pauses alarms on this character (they wait until you turn it back on)  ·  /timer sound on|off  ·  /timer screen on|off (centre-screen text)")
end

-- Paused per character: alarms are held (not lost) and ring after /timer on.
function A.IsPaused() return AlarmwiseCharDB and AlarmwiseCharDB.paused == true end

function A.SetPaused(p)
  AlarmwiseCharDB = AlarmwiseCharDB or {}
  AlarmwiseCharDB.paused = p and true or nil
  if A.frame then A.frame:SetScript("OnUpdate", (not p) and A.OnUpdate or nil) end
  if p then print_("paused on this character; alarms wait until /timer on.")
  else print_("on.") end
  if not p and A.db then A.Check() end
end

function A.Slash(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  local lc = cmd:lower()
  if lc == "help" then help()
  elseif lc == "off" or lc == "pause" then A.SetPaused(true)
  elseif lc == "on" or lc == "resume" then A.SetPaused(false)
  elseif lc == "screen" then A.db.screen = arg:lower() ~= "off"; print_("Screen message " .. (A.db.screen and "on" or "off"))
  elseif lc == "" and A.IsPaused() then print_("paused – /timer on to resume")
  elseif lc == "" or lc == "list" then
    if #A.db.timers == 0 then print_("No timers. Try /timer 7m rare respawn."); return end
    for i, t in ipairs(A.db.timers) do print_(string.format("%d. %s  in %s (at %s)", i, t.text, left(t.at - time()), date("%H:%M", t.at))) end
  elseif lc == "cancel" then
    local i = tonumber(arg)
    if i and A.db.timers[i] then local t = table.remove(A.db.timers, i); print_("Cancelled \"" .. t.text .. "\".") else print_("No timer " .. (arg or "") .. ".") end
  elseif lc == "clear" then A.db.timers = {}; A.db.due = {}; print_("All timers cancelled.")
  elseif lc == "sound" then A.db.sound = arg:lower() ~= "off"; print_("Sound " .. (A.db.sound and "on" or "off"))
  elseif lc == "at" then
    local hhmm, text = arg:match("^(%S+)%s*(.-)$")
    local secs = A.Until(hhmm, time())
    if secs then A.Add(secs, text) else print_("Use a time like 20:30.") end
  else
    local secs = A.Duration(lc)
    if not secs then help(); return end
    -- "1h 30m raid": more duration words (with h, m or s) after the first one add up; "5m 2 boars" keeps the 2
    while true do
      local word, rest = arg:match("^(%S+)%s*(.-)$")
      local more = word and word:lower():match("^[%dhms]+$") and word:match("^%d") and not word:match("^%d+$") and A.Duration(word:lower())
      if not more then break end
      secs, arg = secs + more, rest
    end
    A.Add(secs, arg)
  end
end

function A.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then A.Init()
  elseif e == "PLAYER_REGEN_ENABLED" then A.Ring()
  end
end

local acc = 0
function A.OnUpdate(_, dt)
  acc = acc + (dt or 0)
  if acc < 1 then return end
  acc = 0
  if #A.db.timers > 0 then A.Check() end
end

function A.Init()
  AlarmwiseDB = AlarmwiseDB or {}
  for k, v in pairs(defaults) do if AlarmwiseDB[k] == nil then AlarmwiseDB[k] = (type(v) == "table") and {} or v end end
  A.db = AlarmwiseDB
  A.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  AlarmwiseCharDB = AlarmwiseCharDB or {}
  if not A.IsPaused() then A.frame:SetScript("OnUpdate", A.OnUpdate) end
  SLASH_ALARMWISE1 = "/timer"; SLASH_ALARMWISE2 = "/alarm"; SLASH_ALARMWISE3 = "/alarmwise"
  SlashCmdList.ALARMWISE = A.Slash
  if #A.db.due > 0 then A.Ring() end
end

A.frame = CreateFrame("Frame")
A.frame:RegisterEvent("PLAYER_LOGIN")
A.frame:SetScript("OnEvent", A.OnEvent)
