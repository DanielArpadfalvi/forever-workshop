-- Mailclock: is mail about to expire on one of my characters?
-- Each time you open a mailbox, the letters of that character are remembered: when each one expires, and whether it
-- holds items or gold. At login, one line tells you if any of your characters has mail with items or gold expiring
-- within 3 days. /mailclock lists every character's mailbox. Account-wide, nothing is sent.
Mailclock = {}
local M = Mailclock
M.VERSION = "0.1.3"
M.SOON = 3 * 86400

local defaults = { chars = {}, login = true }
local key

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffa0c8ffMailclock|r " .. msg) end
M.print = print_
-- /mailclock off pauses the login note on this character (kept in its own record); mailboxes are still remembered.
local function paused() return M.char and M.char.paused and true or false end
M.IsPaused = paused

local function num(v) if type(v) == "number" and not (issecretvalue and issecretvalue(v)) then return v end end

function M.Scan(now)
  if not M.char then return {} end
  now = now or time()
  local n, total = 0, 0
  if GetInboxNumItems then n, total = GetInboxNumItems() end
  n = num(n) or 0
  total = num(total) or n
  local mail = {}
  for i = 1, n do
    local ok, _, _, _, _, money, cod, daysLeft, hasItem = pcall(GetInboxHeaderInfo, i)
    daysLeft = ok and num(daysLeft)
    if daysLeft then
      local items = 0
      if hasItem and not (issecretvalue and issecretvalue(hasItem)) then items = tonumber(hasItem) or 1 end
      mail[#mail + 1] = { exp = now + math.floor(daysLeft * 86400), items = items, money = num(money) or 0, cod = num(cod) or 0 }
    end
  end
  table.sort(mail, function(a, b) return a.exp < b.exp end)
  -- the mailbox shows at most 50 letters; the rest wait on the server and their expiry is not known yet
  M.char.mail, M.char.checked, M.char.more = mail, now, math.max(0, total - n)
  return mail
end

local function valuable(m) return m.items > 0 or m.money > 0 end

-- Summary of a character's remembered mailbox: count, valuable count, items, gold, earliest valuable expiry.
-- With limit, only letters expiring before that time count.
function M.Summary(c, now, limit)
  now = now or time()
  local s = { count = 0, valuable = 0, items = 0, money = 0, first = nil, gone = 0 }
  for _, m in ipairs(c.mail or {}) do
    if m.exp <= now then s.gone = s.gone + 1
    elseif not limit or m.exp <= limit then
      s.count = s.count + 1
      if valuable(m) then
        s.valuable = s.valuable + 1; s.items = s.items + m.items; s.money = s.money + m.money
        if not s.first or m.exp < s.first then s.first = m.exp end
      end
    end
  end
  return s
end

local function span(s)
  if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min" end
  if s < 86400 then return math.floor(s / 3600) .. " h" end
  return string.format("%.1f days", s / 86400)
end
M.Span = span

function M.Money(c)
  c = math.floor(c or 0)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %02ds", g, s) elseif s > 0 then return string.format("%ds %02dc", s, cp) end
  return cp .. "c"
end

local function what(s)
  local parts = {}
  if s.items > 0 then parts[#parts + 1] = s.items .. " item" .. (s.items == 1 and "" or "s") end
  if s.money > 0 then parts[#parts + 1] = M.Money(s.money) end
  return table.concat(parts, " and ")
end

-- Characters with valuable mail expiring soon: list of { key, summary }, soonest first.
function M.Soon(now)
  now = now or time()
  local out = {}
  for k, c in pairs(M.db.chars) do
    local s = M.Summary(c, now, now + M.SOON)
    if s.first then out[#out + 1] = { key = k, s = s } end
  end
  table.sort(out, function(a, b) return a.s.first < b.s.first end)
  return out
end

function M.LoginNote(now)
  now = now or time()
  if not M.db.login or paused() then return 0 end
  local soon = M.Soon(now)
  for _, e in ipairs(soon) do
    print_(string.format("|cffffd060%s|r has mail with %s expiring in %s.", e.key == key and "You" or e.key, what(e.s), span(e.s.first - now)))
  end
  return #soon
end

local function help()
  print_("/mailclock  every character's mailbox  ·  /mailclock login on|off  ·  /mailclock forget <Name-Realm>")
  print_("/mailclock off | on  pause or resume the login note on this character")
end

function M.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "off" or cmd == "pause" then
    M.char.paused = true; print_("paused on this character. /mailclock on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    M.char.paused = nil; print_("on again.")
  elseif cmd == "" and paused() then print_("paused – /mailclock on to resume")
  elseif cmd == "help" then help()
  elseif cmd == "login" then M.db.login = rest:lower() ~= "off"; print_("Login note " .. (M.db.login and "on" or "off"))
  elseif cmd == "forget" then
    local found
    for k in pairs(M.db.chars) do if k:lower() == rest:lower() then found = k end end
    if not found or found == key then print_("No other character called " .. rest .. "."); return end
    M.db.chars[found] = nil; print_("Forgot " .. found .. ".")
  elseif cmd == "" then
    local now = time()
    local list = {}
    for k, c in pairs(M.db.chars) do if c.checked then list[#list + 1] = { key = k, s = M.Summary(c, now), checked = c.checked } end end
    table.sort(list, function(a, b)
      if (a.s.first ~= nil) ~= (b.s.first ~= nil) then return a.s.first ~= nil end
      if a.s.first and b.s.first and a.s.first ~= b.s.first then return a.s.first < b.s.first end
      return a.key < b.key
    end)
    if #list == 0 then print_("No mailbox seen yet: open one on each character."); return end
    for _, e in ipairs(list) do
      local s = e.s
      local line
      if s.count == 0 then line = "empty"
      elseif s.valuable == 0 then line = string.format("%d letter%s, nothing attached", s.count, s.count == 1 and "" or "s")
      else line = string.format("%d letter%s, %s, first expires in %s", s.count, s.count == 1 and "" or "s", what(s), span(s.first - now)) end
      if s.gone > 0 then line = line .. string.format(" (%d expired since)", s.gone) end
      local more = M.db.chars[e.key].more or 0
      if more > 0 then line = line .. string.format("; %d more waiting on the server (take some letters to see them)", more) end
      local d = math.floor((now - e.checked) / 86400)
      print_(string.format("   %s: %s  |cff888888checked %s|r", e.key, line, d == 0 and "today" or (d .. "d ago")))
    end
  else help() end
end

function M.OnEvent(_, e, initial, reloading)
  if e == "PLAYER_LOGIN" then M.Init()
  elseif e == "MAIL_SHOW" then M.open = true
  elseif e == "MAIL_CLOSED" then M.open = false
  elseif e == "MAIL_INBOX_UPDATE" then
    -- an update with no mailbox open (another addon checking the inbox, a late event) can read empty:
    -- an empty read only counts while the mailbox is open
    local shown = M.open or (MailFrame and MailFrame.IsShown and MailFrame:IsShown())
    local okN, n = pcall(function() return GetInboxNumItems and GetInboxNumItems() end)
    if not okN or type(n) ~= "number" or (issecretvalue and issecretvalue(n)) then n = 0 end
    if shown or n > 0 then M.Scan() end
  elseif e == "PLAYER_ENTERING_WORLD" then
    -- the note is for logging in, not for every /reload or loading screen
    if M.noted or reloading == true or initial == false then return end
    M.noted = true
    if C_Timer and C_Timer.After then C_Timer.After(5, function() M.LoginNote() end) else M.LoginNote() end
  end
end

function M.Init()
  MailclockDB = MailclockDB or {}
  for k, v in pairs(defaults) do if MailclockDB[k] == nil then MailclockDB[k] = (type(v) == "table") and {} or v end end
  M.db = MailclockDB
  key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  M.db.chars[key] = M.db.chars[key] or { mail = {} }
  M.char = M.db.chars[key]
  SLASH_MAILCLOCK1 = "/mailclock"; SLASH_MAILCLOCK2 = "/mclock"
  SlashCmdList.MAILCLOCK = M.Slash
end

M.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "MAIL_SHOW", "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "PLAYER_ENTERING_WORLD" }) do M.frame:RegisterEvent(e) end
M.frame:SetScript("OnEvent", M.OnEvent)
