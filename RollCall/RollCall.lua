-- RollCall: a /roll referee.
-- Reads the game's own "X rolls N (1-100)" system messages, keeps the first roll of
-- each player, flags rerolls and wrong ranges, and announces the winner on a click.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local RC = {}
_G.RollCall = RC
RC.VERSION = "0.1.6"
local DEFAULTS = { window = 30, commentary = true, me = { n = 0, sum = 0, hundreds = 0, ones = 0 }, log = {} }
local MAX_LOG = 100
local MIN_WINDOW, MAX_WINDOW = 5, 600
local db
local session -- { item, started, rolls = { [name] = { first, extra = {}, range } }, order = {} }

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff9be36bRollCall:|r " .. msg) end
-- Paused on this character (/rc off): no commentary; rolls are still noted quietly for /rc luck and /rc log.
local function paused() return type(RollCallCharDB) == "table" and RollCallCharDB.paused and true or false end
RC.Paused = paused

-- Build a pattern from the client's own string, so it works in every language.
function RC.MakePattern(fmt)
  fmt = fmt or "%s rolls %d (%d-%d)"
  local p = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end
RC.PATTERN = RC.MakePattern(RANDOM_ROLL_RESULT)

function RC.Parse(msg)
  local name, roll, low, high = msg:match(RC.PATTERN)
  if not name then return nil end
  return name, tonumber(roll), tonumber(low), tonumber(high)
end

-- Is this roller in your group? Solo, or when the game will not say, the roll counts.
function RC.InGroup(name)
  if not (IsInGroup and IsInGroup()) then return true end
  if name == UnitName("player") then return true end
  local answered = false
  for _, fn in ipairs({ UnitInRaid, UnitInParty }) do
    if fn then
      local ok, v = pcall(fn, name)
      if ok and not (issecretvalue and issecretvalue(v)) then
        if v then return true end
        answered = true
      end
    end
  end
  return not answered
end

-- Saved data from disk is checked and capped (0.1.6): a fresh table, only known fields of the right type.
local function num(v, d)
  if type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then return v end
  return d
end
function RC.Sanitize(old)
  old = type(old) == "table" and old or {}
  local out = { window = math.min(MAX_WINDOW, math.max(MIN_WINDOW, num(old.window, DEFAULTS.window))),
    commentary = old.commentary ~= false, log = {} }
  local m = type(old.me) == "table" and old.me or {}
  out.me = { n = math.max(0, math.floor(num(m.n, 0))), sum = math.max(0, num(m.sum, 0)),
    hundreds = math.max(0, math.floor(num(m.hundreds, 0))), ones = math.max(0, math.floor(num(m.ones, 0))) }
  if type(old.log) == "table" then
    for _, l in ipairs(old.log) do
      if #out.log >= MAX_LOG then break end
      if type(l) == "table" and type(l.name) == "string" and num(l.roll) and num(l.low) and num(l.high) and num(l.ts) then
        out.log[#out.log + 1] = { name = l.name, roll = l.roll, low = l.low, high = l.high, ts = l.ts }
      end
    end
  end
  return out
end

-- Session ------------------------------------------------------------------------------
function RC.Start(item)
  session = { item = (item and item ~= "") and item or "the loot", started = GetTime(), rolls = {}, order = {} }
  RC.Refresh()
  if RC.frame then RC.frame:Show() end
end

function RC.Record(name, roll, low, high)
  local me = UnitName("player")
  if name == me and low == 1 and high == 100 then
    db.me.n = db.me.n + 1; db.me.sum = db.me.sum + roll
    if roll == 100 then db.me.hundreds = db.me.hundreds + 1 end
    if roll == 1 then db.me.ones = db.me.ones + 1 end
  end
  table.insert(db.log, 1, { name = name, roll = roll, low = low, high = high, ts = time() })
  while #db.log > MAX_LOG do table.remove(db.log) end

  if db.commentary and not paused() and low == 1 then -- not for /roll 100 100
    if roll == 1 and high >= 100 then say(name .. " rolled a 1. Pour one out.")
    elseif roll == high and high >= 100 then say(name .. " rolled a perfect " .. roll .. "! Suspiciously lucky.") end
  end

  if not session then return end
  if GetTime() - session.started > db.window then return end
  if not RC.InGroup(name) then return end -- a stranger rolling nearby is not part of your roll
  local r = session.rolls[name]
  if r then
    r.extra[#r.extra + 1] = roll
  else
    r = { first = roll, extra = {}, low = low, high = high }
    session.rolls[name] = r
    session.order[#session.order + 1] = name
  end
  RC.Refresh()
end

-- Results: valid first rolls in 1-100, highest first; ties and problems flagged.
function RC.Results()
  local list = {}
  if not session then return list end
  for _, name in ipairs(session.order) do
    local r = session.rolls[name]
    local notes = {}
    local valid = (r.low == 1 and r.high == 100)
    if not valid then notes[#notes + 1] = ("wrong range %d-%d"):format(r.low, r.high) end
    if #r.extra > 0 then notes[#notes + 1] = "rerolled (" .. table.concat(r.extra, ", ") .. "), first roll counts" end
    list[#list + 1] = { name = name, roll = r.first, valid = valid, notes = notes, at = #list + 1 }
  end
  table.sort(list, function(a, b)
    if a.valid ~= b.valid then return a.valid end
    if a.roll ~= b.roll then return a.roll > b.roll end
    return a.at < b.at -- same roll: whoever rolled first is listed first
  end)
  if list[2] and list[1].valid and list[2].valid and list[1].roll == list[2].roll then
    list.tie = { list[1].name }
    for i = 2, #list do
      if list[i].valid and list[i].roll == list[1].roll then list.tie[#list.tie + 1] = list[i].name end
    end
  end
  return list
end

-- "A, B and C", or "A, B, C and 4 more" when the full list would not fit in `room` bytes.
local function nameList(list, room, joinLast)
  local n = #list
  for shown = n, 1, -1 do
    local s
    if shown == n then
      s = n == 1 and list[1] or (table.concat(list, ", ", 1, n - 1) .. (joinLast and " and " or ", ") .. list[n])
    else
      s = table.concat(list, ", ", 1, shown) .. " and " .. (n - shown) .. " more"
    end
    if #s <= room or shown == 1 then return s end
  end
  return ""
end

-- One chat message (255 at most): long lists are shortened, and a long item link becomes its name.
function RC.AnnounceText()
  local res = RC.Results()
  if not res[1] or not res[1].valid then return nil end
  local item = session.item
  local function build(it)
    if res.tie then
      local head = ("[RollCall] Tie for %s at %d between "):format(it, res[1].roll)
      return head .. nameList(res.tie, 255 - #head - #": roll again!", true) .. ": roll again!"
    end
    local text = ("[RollCall] %s wins %s with %d"):format(res[1].name, it, res[1].roll)
    local flagged = {}
    for _, r in ipairs(res) do if #r.notes > 0 then flagged[#flagged + 1] = r.name end end
    if #flagged > 0 then text = text .. " (flagged: " .. nameList(flagged, 255 - #text - #" (flagged: ).", false) .. ")" end
    return text .. "."
  end
  local text = build(item)
  if #text > 255 then text = build(item:match("%[(.-)%]") or item) end
  if #text > 255 then text = RC.Cut(text, 252) .. "..." end
  return text
end

-- At most n bytes, never ending inside a UTF-8 character.
function RC.Cut(s, n)
  if #s <= n then return s end
  local i = n + 1
  while i > 1 and s:byte(i) >= 0x80 and s:byte(i) < 0xC0 do i = i - 1 end
  return s:sub(1, i - 1)
end

-- Only to the people rolling with you: never to /say, where strangers would read the names.
function RC.Channel()
  if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end

-- The 12.x client blocks addon chat while chat messaging is locked down (boss fights and similar).
function RC.ChatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f)
  if not ok or (issecretvalue and issecretvalue(v)) then return true end -- cannot tell: do not try to send
  return v == true
end

-- force: "/rc announce anyway", after the game hid system messages during the roll.
function RC.Announce(force)
  local text = RC.AnnounceText()
  if not text then say("no valid rolls yet."); return end
  local channel = RC.Channel()
  if not channel then say("you are not in a group, so nothing was sent. " .. text); return end
  local hidden = session and session.hidden or 0
  if hidden > 0 and force ~= true then
    say(("the game hid %d system message%s during this roll, so a roll may be missing. Nothing was sent. Check the rolls in chat, then /rollcall announce anyway, or start a new roll.")
      :format(hidden, hidden == 1 and "" or "s"))
    return
  end
  if RC.ChatLocked() then say("the game has locked chat right now (boss fight), so nothing was sent. Try again after the fight."); return end
  local ok = pcall(SendChatMessage, text, channel)
  if not ok then say("the game did not accept the message, so nothing was sent.") end
  return ok
end

-- Window ---------------------------------------------------------------------------------
function RC.Refresh()
  local f = RC.frame
  if not f or not session then return end
  local left = math.max(0, db.window - (GetTime() - session.started))
  f.title:SetText(("Rolling for %s%s"):format(session.item, left > 0 and (" · " .. math.ceil(left) .. "s") or " · closed"))
  local lines = {}
  for i, r in ipairs(RC.Results()) do
    local color = (i == 1 and r.valid) and "|cff9be36b" or (r.valid and "|cffffffff" or "|cff888888")
    lines[#lines + 1] = ("%s%3d  %s|r%s"):format(color, r.roll, r.name, #r.notes > 0 and ("  |cffff6060" .. table.concat(r.notes, "; ") .. "|r") or "")
  end
  if #lines == 0 then lines[1] = "Waiting for /roll…" end
  if (session.hidden or 0) > 0 then
    lines[#lines + 1] = ("|cffff6060The game hid %d system message%s: a roll may be missing.|r"):format(session.hidden, session.hidden == 1 and "" or "s")
  end
  f.body:SetText(table.concat(lines, "\n"))
end

local function buildFrame()
  local f = CreateFrame("Frame", "RollCallFrame", UIParent, "BasicFrameTemplateWithInset")
  f:SetSize(340, 260)
  f:SetPoint("CENTER", UIParent, "CENTER", 260, 60)
  f:SetMovable(true); f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  tinsert(UISpecialFrames, "RollCallFrame")
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.title:SetPoint("TOP", 0, -5)
  f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.body:SetPoint("TOPLEFT", 18, -34); f.body:SetWidth(304); f.body:SetJustifyH("LEFT"); f.body:SetSpacing(3)
  local a = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  a:SetSize(130, 24); a:SetPoint("BOTTOMLEFT", 16, 12); a:SetText("Announce winner"); a:SetScript("OnClick", function() RC.Announce() end)
  local r = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  r:SetSize(130, 24); r:SetPoint("BOTTOMRIGHT", -16, 12); r:SetText("New roll")
  r:SetScript("OnClick", function() RC.Start(session and session.item) end)
  f:SetScript("OnUpdate", function(self, e)
    self.t = (self.t or 0) + e
    if self.t > 0.5 then self.t = 0; RC.Refresh() end
  end)
  f:Hide()
  RC.frame = f
end

-- Events -------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
RC.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("CHAT_MSG_SYSTEM")
ev:RegisterEvent("PLAYER_LOGIN")
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "RollCall" then return end
    RollCallDB = RC.Sanitize(RollCallDB)
    db = RollCallDB
    RC.PATTERN = RC.MakePattern(RANDOM_ROLL_RESULT)
    if type(RollCallCharDB) ~= "table" then RollCallCharDB = {} end
    buildFrame()
  elseif event == "PLAYER_LOGIN" then
    -- /rc is claimed only when no other addon (RCLootCouncil uses it) has it; /rollcall always works.
    if SLASH_ROLLCALL2 == nil and RC.SlashFree("/rc") then SLASH_ROLLCALL2 = "/rc" end
  elseif event == "CHAT_MSG_SYSTEM" and db then
    if issecretvalue and issecretvalue(arg1) then
      -- 12.x hides chat text during chat lockdown. It may have been a roll, so the list may be incomplete.
      if session and GetTime() - session.started <= db.window then session.hidden = (session.hidden or 0) + 1; RC.Refresh() end
      return
    end
    if type(arg1) ~= "string" then return end
    local name, roll, low, high = RC.Parse(arg1)
    if name then RC.Record(name, roll, low, high) end
  end
end)

function RC.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.ROLLCALL then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "ROLLCALL" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

SLASH_ROLLCALL1 = "/rollcall"
SlashCmdList.ROLLCALL = function(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    if type(RollCallCharDB) ~= "table" then RollCallCharDB = {} end
    RollCallCharDB.paused = true; session = nil
    if RC.frame then RC.frame:Hide() end
    say("paused on this character. /rc on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    if type(RollCallCharDB) == "table" then RollCallCharDB.paused = nil end
    say("on again for this character.")
  elseif cmd == "" and paused() then say("paused – /rc on to resume")
  elseif cmd == "start" then RC.Start(rest)
  elseif cmd == "announce" then RC.Announce(rest:lower() == "anyway")
  elseif cmd == "window" and tonumber(rest) then
    db.window = math.min(MAX_WINDOW, math.max(MIN_WINDOW, math.floor(tonumber(rest))))
    say("rolls count for " .. db.window .. " seconds")
  elseif cmd == "luck" then
    local m = db.me
    say(m.n > 0 and ("%d roll" .. (m.n == 1 and "" or "s") .. ", average %.1f, %d hundreds, %d ones. The average should be 50.5."):format(m.n, m.sum / m.n, m.hundreds, m.ones) or "no rolls yet.")
  elseif cmd == "log" then
    for i = 1, math.min(10, #db.log) do local l = db.log[i]; say(("%s %s %d (%d-%d)"):format(date("%H:%M", l.ts), l.name, l.roll, l.low, l.high)) end
  elseif cmd == "quiet" then db.commentary = not db.commentary; say("commentary " .. (db.commentary and "on" or "off"))
  else
    say("v" .. RC.VERSION .. ": /rc start <item> | announce [anyway] | luck | log | window <sec> | quiet  (/rollcall works too)")
    say("/rc off pauses RollCall on this character (rolls still noted quietly) | /rc on resumes")
  end
end
