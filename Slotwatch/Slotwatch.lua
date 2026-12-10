-- Slotwatch: the instance cap, for you, your alts and your group.
-- Counts every new dungeon or raid instance you enter (account-wide, so alts share the count),
-- shows how many you have left this hour and when the next slot frees up, learns from the
-- server's own "too many instances" message, and lets the group see everybody's count before
-- the leader resets. Nothing is posted to any chat without a command or a click.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local S = {}
_G.Slotwatch = S
S.VERSION = "0.1.5"
S.PREFIX = "SLOTW"
S.HOUR = 3600
S.DAY = 24 * 3600
S.SAME_INSTANCE = 30 * 60  -- re-entering the same dungeon within this time (no reset) is the same instance
S.CAPPED_FOR = 10 * 60     -- how long a server "too many instances" message keeps you marked as capped
S.BROADCAST_GAP = 5

local DEFAULTS = {
  hourCap = 10,       -- WoW's account-wide hourly cap; change with /sw cap
  dayCap = 0,         -- 0 = off; some game versions also have a daily cap (e.g. 30)
  warnLeft = 2,       -- warn when this many slots (or fewer) are left after an entry
  entries = {},       -- { t, name, key, char }
  last = {},          -- [key] = { t, seen, seq, sig } for same-instance detection
  resetSeq = 0,
  capped = nil,       -- { t, used } when the server said "too many instances"
  window = {},
  quiet = false,      -- true: no chat lines after entering an instance or at the server's cap message
}

local db, me
local group = {}        -- [name] = { used, cap, nextIn, dayUsed, dayCap, at }
local lastBroadcast = -100
local pendingBroadcast = false
local inside = nil      -- key of the instance we are in right now

local function now() return GetTime() end
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function say(msg)
  -- without the short command (taken by something else), point to the long one
  if SLASH_SLOTWATCH1 and SLASH_SLOTWATCH2 ~= "/sw" then msg = msg:gsub("/sw%f[%W]", "/slotwatch") end
  DEFAULT_CHAT_FRAME:AddMessage("|cffd9b45aSlotwatch:|r " .. msg)
end
S.say = say

-- Paused on this character (/sw off): instances are still counted quietly (alts share the count), but nothing is
-- shown or said, and nothing is sent to the group unless you ask with /sw check.
function S.Paused() return S.char ~= nil and S.char.paused == true end
-- Lines Slotwatch says by itself (not in answer to a command).
local function notify(msg) if not S.Paused() and not db.quiet then say(msg) end end

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

local function clock(t) return date("%H:%M", t) end
S.clock = clock

local function span(sec)
  sec = math.max(0, math.floor(sec + 0.5))
  if sec >= 3600 then return string.format("%dh %02dm", math.floor(sec / 3600), math.floor(sec % 3600 / 60)) end
  if sec >= 60 then return string.format("%dm", math.ceil(sec / 60)) end
  return sec .. "s"
end
S.span = span

-- Counting ----------------------------------------------------------------------------------
local function prune()
  local keep, cut = {}, time() - S.DAY
  for _, e in ipairs(db.entries) do if e.t > cut then keep[#keep + 1] = e end end
  db.entries = keep
  -- same-instance memory older than a day can never match again (SAME_INSTANCE is 30 minutes): drop it
  for k, l in pairs(db.last) do
    if type(l) ~= "table" or type(l.seen or l.t) ~= "number" or (l.seen or l.t) <= cut then db.last[k] = nil end
  end
end
S.Prune = prune

-- Returns used this hour, seconds until the next slot frees (0 if one is free now), used today.
function S.Status(at)
  at = at or time()
  local hour, day, oldest = 0, 0, nil
  for _, e in ipairs(db.entries) do
    local age = at - e.t
    if age < S.DAY then day = day + 1 end
    if age < S.HOUR then
      hour = hour + 1
      if not oldest or e.t < oldest then oldest = e.t end
    end
  end
  local wait = 0
  if hour >= db.hourCap and oldest then
    -- the slot that frees first is the (used - cap + 1)-th oldest entry of the last hour
    local times = {}
    for _, e in ipairs(db.entries) do if at - e.t < S.HOUR then times[#times + 1] = e.t end end
    table.sort(times)
    wait = times[hour - db.hourCap + 1] + S.HOUR - at
  end
  if db.dayCap > 0 and day >= db.dayCap then
    local times = {}
    for _, e in ipairs(db.entries) do if at - e.t < S.DAY then times[#times + 1] = e.t end end
    table.sort(times)
    wait = math.max(wait, times[day - db.dayCap + 1] + S.DAY - at)
  end
  local capped = db.capped and (at - db.capped.t) < S.CAPPED_FOR
  return hour, wait, day, capped
end

local function groupSig()
  if not IsInGroup() then return "solo" end
  local prefix = IsInRaid() and "raid" or "party"
  local n = IsInRaid() and GetNumGroupMembers() or GetNumSubgroupMembers()
  if UnitIsGroupLeader("player") then return "lead:" .. (me or "?") end
  for i = 1, n do
    local u = prefix .. i
    if UnitIsGroupLeader(u) then
      local ln = UnitName(u)
      if not ln or secret(ln) then ln = "?" end
      return "lead:" .. ln
    end
  end
  return "group"
end

-- Called when we arrive somewhere. Returns true if this counted as a new instance.
function S.OnArrive()
  local inInstance, kind = IsInInstance()
  if not inInstance or (kind ~= "party" and kind ~= "raid") then
    local lk = inside and ((me or "?") .. "|" .. inside)
    if lk and db.last[lk] then db.last[lk].seen = time() end
    inside = nil
    return false
  end
  local name, _, difficulty, _, _, _, _, mapID = GetInstanceInfo()
  if secret(name) then name = nil end
  if secret(difficulty) then difficulty = nil end
  if secret(mapID) then mapID = nil end
  local key = tostring(mapID or name) .. ":" .. tostring(difficulty or 0)
  if inside == key then return false end -- loading screen inside the same instance
  inside = key
  local t, sig = time(), groupSig()
  -- Remembered per character: an alt entering the same dungeon is a new instance.
  local lastKey = (me or "?") .. "|" .. key
  local last = db.last[lastKey]
  if last and last.seq == db.resetSeq and last.sig == sig and (t - (last.seen or last.t)) < S.SAME_INSTANCE then
    last.seen = t
    return false
  end
  db.last[lastKey] = { t = t, seen = t, seq = db.resetSeq, sig = sig }
  db.entries[#db.entries + 1] = { t = t, name = name or "?", key = key, char = me }
  prune()
  local used, wait, day = S.Status(t)
  local left = db.hourCap - used
  if left <= 0 then
    notify(string.format("|cffff6060%s was instance %d of %d this hour.|r Next free slot at %s (in %s).", name or "This", used, db.hourCap, clock(t + wait), span(wait)))
  elseif left <= db.warnLeft then
    notify(string.format("%s: instance %d of %d this hour, |cffffd060%d left|r.", name or "Entered", used, db.hourCap, left))
  end
  if db.dayCap > 0 and day >= db.dayCap - 1 then
    notify(string.format("Daily count: %d of %d.", day, db.dayCap))
  end
  S.Broadcast()
  if S.Refresh then S.Refresh() end
  return true
end

-- Leaving an instance keeps it "the same" for a while; leaving the group or a reset starts a new one.
function S.OnReset()
  db.resetSeq = db.resetSeq + 1
  if S.Refresh then S.Refresh() end
end

local function globalText(name, fallback)
  local v = _G[name]
  if type(v) == "string" and v ~= "" then return v end
  return fallback
end

local function toPattern(fmt)
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", ".+"):gsub("%%d", "%%d+")
  return "^" .. p .. "$"
end

local resetPattern, capTexts
local function buildPatterns()
  resetPattern = toPattern(globalText("INSTANCE_RESET_SUCCESS", "%s has been reset."))
  capTexts = {
    globalText("TRANSFER_ABORT_TOO_MANY_INSTANCES", "You have entered too many instances recently."),
    globalText("ERR_TOO_MANY_INSTANCES", "You have entered too many instances recently."),
  }
end

function S.OnSystemText(msg)
  if type(msg) ~= "string" or secret(msg) then return end
  if msg:match(resetPattern) then S.OnReset(); return end
  local low = msg:lower()
  local hit = low:find("too many instances", 1, true)
  for _, c in ipairs(capTexts) do if msg == c then hit = true end end
  if hit then
    local used = S.Status()
    db.capped = { t = time(), used = used }
    if used < db.hourCap then
      notify(string.format("The server says you are at the instance cap, but Slotwatch counted only %d of %d this hour. Instances entered without Slotwatch (or on another PC) are not counted. Try again in a few minutes.", used, db.hourCap))
    else
      local _, wait = S.Status()
      notify(string.format("At the cap: next free slot at %s (in %s).", clock(time() + wait), span(wait)))
    end
    S.Broadcast()
    if S.Refresh then S.Refresh() end
  end
end

-- Group board (addon messages) -------------------------------------------------------------------
-- Instance groups (battlegrounds, finder groups) talk on INSTANCE_CHAT; PARTY and RAID fail there.
local function channel()
  if IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) then return "INSTANCE_CHAT" end
  if IsInRaid() then return "RAID" end
  if IsInGroup() then return "PARTY" end
end
S.Channel = channel

local function chatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, locked = pcall(f)
  return ok and not secret(locked) and locked == true
end
S.ChatLocked = chatLocked

local function sendAddon(msg, ch)
  if not C_ChatInfo or not C_ChatInfo.SendAddonMessage or chatLocked() then return false end
  return (pcall(C_ChatInfo.SendAddonMessage, S.PREFIX, msg, ch))
end

-- Is this sender (as CHAT_MSG_ADDON names them) in our group right now?
local function isMember(sender)
  if not IsInGroup() then return false end
  local prefix = IsInRaid() and "raid" or "party"
  local n = IsInRaid() and GetNumGroupMembers() or GetNumSubgroupMembers()
  local short = sender:match("^([^%-]+)") or sender
  for i = 1, n do
    local nm, realm = UnitName(prefix .. i)
    if nm and not secret(nm) then
      if secret(realm) then realm = nil end
      if realm and realm ~= "" then
        if nm .. "-" .. realm == sender then return true end
      elseif nm == sender or nm == short then
        return true
      end
    end
  end
  return false
end
S.IsMember = isMember

function S.Encode()
  local used, wait, day, capped = S.Status()
  return string.format("S:%d:%d:%d:%d:%d:%d:%s", used, db.hourCap, math.floor(wait), day, db.dayCap, capped and 1 or 0, S.VERSION)
end

function S.Decode(msg)
  local used, cap, wait, day, dcap, capped, ver = msg:match("^S:(%d+):(%d+):(%d+):(%d+):(%d+):([01]):([%w%.]+)$")
  if not used then return nil end
  return { used = tonumber(used), cap = tonumber(cap), wait = tonumber(wait), day = tonumber(day),
           dayCap = tonumber(dcap), capped = capped == "1", version = ver }
end

function S.Broadcast(force, asked)
  local ch = channel()
  if not ch or not C_ChatInfo or not C_ChatInfo.SendAddonMessage then return end
  if S.Paused() and not asked then pendingBroadcast = false; return end
  if not force and now() - lastBroadcast < S.BROADCAST_GAP then pendingBroadcast = true; return end
  if chatLocked() then pendingBroadcast = true; return end -- sent once the lockdown ends
  lastBroadcast = now()
  pendingBroadcast = false
  sendAddon(S.Encode(), ch)
end

function S.Query()
  local ch = channel()
  if not ch then return false end
  sendAddon("Q", ch)
  S.Broadcast(true, true)
  return true
end

local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
local lastAnswer = -100
function S.OnAddonMessage(prefix, msg, dist, sender)
  if secret(prefix) or secret(msg) or secret(sender) or secret(dist) then return end
  if prefix ~= S.PREFIX or type(msg) ~= "string" or type(sender) ~= "string" then return end
  -- group channels only (no whispers), short messages, and only from someone in the group right now
  if not GROUP_CHANNELS[dist] or #msg > 64 then return end
  local name = Ambiguate(sender, "none")
  if name == me then return end
  if not isMember(sender) and not isMember(name) then return end
  if msg == "Q" then
    -- answer at once, but at most once per BROADCAST_GAP; further questions get the throttled answer
    if now() - lastAnswer >= S.BROADCAST_GAP then lastAnswer = now(); S.Broadcast(true) else S.Broadcast() end
    return
  end
  local d = S.Decode(msg)
  if d then
    d.at = time()
    group[name] = d
    if S.Refresh then S.Refresh() end
  end
end

-- Members of the current group in roster order; each { name, data or nil, self }.
function S.Roster()
  local list = {}
  local used, wait, day, capped = S.Status()
  list[1] = { name = me, self = true, data = { used = used, cap = db.hourCap, wait = wait, day = day, dayCap = db.dayCap, capped = capped, at = time() } }
  if not IsInGroup() then return list end
  local prefix = IsInRaid() and "raid" or "party"
  local n = IsInRaid() and GetNumGroupMembers() or GetNumSubgroupMembers()
  for i = 1, n do
    local u = prefix .. i
    local nm, realm = UnitName(u)
    if nm and not secret(nm) and not UnitIsUnit(u, "player") then
      if secret(realm) then realm = nil end
      local full = (realm and realm ~= "") and (nm .. "-" .. realm) or nm
      local d = group[full] or group[nm]
      if d then
        -- the counts were measured when the message arrived; age them
        d = copy(d)
        local age = time() - d.at
        if age >= S.HOUR then d.used, d.capped = 0, nil
        elseif d.wait > 0 and age >= d.wait and d.used >= d.cap then d.used, d.capped = d.cap - 1, nil end
        if age >= S.DAY then d.day = 0 end
        d.wait = math.max(0, d.wait - age)
      end
      list[#list + 1] = { name = nm, data = d }
    end
  end
  return list
end

-- Who would be stuck if the group entered a fresh instance right now.
function S.Blocked()
  local out = {}
  for _, r in ipairs(S.Roster()) do
    local d = r.data
    if d and (d.capped or d.used >= d.cap or (d.dayCap > 0 and d.day >= d.dayCap)) then
      out[#out + 1] = { name = r.name, wait = d.wait }
    end
  end
  return out
end

function S.Summary()
  local parts, missing = {}, 0
  for _, r in ipairs(S.Roster()) do
    local d = r.data
    if d then
      local s = string.format("%s %d/%d", r.name, d.used, d.cap)
      if d.capped or d.used >= d.cap then s = s .. " (free in " .. span(d.wait) .. ")" end
      parts[#parts + 1] = s
    else
      missing = missing + 1
    end
  end
  local text = "Instances this hour: " .. table.concat(parts, ", ")
  if missing > 0 then text = text .. string.format(" (+%d without Slotwatch)", missing) end
  return text
end

-- Reset helper: first call warns, second call within 10 s resets.
local armedAt
function S.ResetRequest()
  if not IsInGroup() or UnitIsGroupLeader("player") then
    local blocked = S.Blocked()
    if #blocked > 0 and not (armedAt and now() - armedAt < 10) then
      local names = {}
      for _, b in ipairs(blocked) do names[#names + 1] = b.name .. " (" .. span(b.wait) .. ")" end
      say("|cffffd060After a reset these players cannot enter:|r " .. table.concat(names, ", ") .. ". Click again within 10 s to reset anyway.")
      armedAt = now()
      return false
    end
    armedAt = nil
    if InCombatLockdown() then say("Not in combat."); return false end
    if IsInInstance() then say("Leave the instance first."); return false end
    ResetInstances()
    return true
  end
  say("Only the group leader can reset instances.")
  return false
end

-- Slash commands ------------------------------------------------------------------------------
local HELP = {
  "/sw - show or hide the window",
  "/sw off | on - pause Slotwatch on this character (instances are still counted quietly) | resume",
  "/sw quiet on|off - no chat lines when you enter an instance",
  "/sw status - your count this hour and the next free slot",
  "/sw check - ask the group (members with Slotwatch answer) and print the board",
  "/sw post - post the group board to party or raid chat",
  "/sw reset - reset instances (leader; warns first if someone would be stuck)",
  "/sw cap <n> - hourly cap (default 10)",
  "/sw daycap <n> - daily cap, 0 = off (default off)",
  "/sw warn <n> - warn when n or fewer slots are left (default 2)",
  "/sw add - count one instance by hand (entered on another PC)",
  "/sw undo - remove the last counted instance",
  "/sw clear - forget all counted instances",
}

function S.Slash(input)
  local cmd, rest = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "off" or cmd == "pause" then
    S.char.paused = true
    if S.Hide then S.Hide() end
    say("Paused on this character. /sw on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    S.char.paused = nil
    say("On again.")
    S.Broadcast(true)
  elseif cmd == "quiet" then
    db.quiet = rest ~= "off"
    say(db.quiet and "Quiet: no chat lines when you enter an instance. /sw quiet off to bring them back." or "Chat lines on entering an instance are on.")
  elseif cmd == "" and S.Paused() then
    say("Paused – /sw on to resume.")
  elseif cmd == "" then
    if S.Toggle then S.Toggle() else S.Slash("status") end
  elseif cmd == "status" then
    local used, wait, day = S.Status()
    local text = string.format("%d of %d this hour", used, db.hourCap)
    if wait > 0 then text = text .. string.format(", next free slot at %s (in %s)", clock(time() + wait), span(wait))
    else text = text .. string.format(", %d left", db.hourCap - used) end
    if db.dayCap > 0 then text = text .. string.format("; %d of %d today", day, db.dayCap) end
    say(text .. ".")
  elseif cmd == "check" then
    if not S.Query() then say("You are not in a group.") return end
    C_Timer.After(2, function() say(S.Summary()) end)
  elseif cmd == "post" then
    local ch = channel()
    if not ch then say("You are not in a group.") return end
    local text = "[Slotwatch] " .. S.Summary()
    if chatLocked() then say("Chat is locked right now (boss encounter); nothing was posted. Try again after the fight.") return end
    if #text > 255 then
      local s = text:sub(1, 252)
      local lead = s:find("[\192-\255][\128-\191]*$")
      if lead then
        local b = s:byte(lead)
        local need = b >= 240 and 4 or b >= 224 and 3 or 2
        if #s - lead + 1 < need then s = s:sub(1, lead - 1) end
      end
      text = s .. "..."
    end
    if not pcall(SendChatMessage, text, ch) then say("The post could not be sent.") end
  elseif cmd == "reset" then
    S.ResetRequest()
  elseif cmd == "cap" or cmd == "daycap" or cmd == "warn" then
    local n = tonumber(rest)
    local field = ({ cap = "hourCap", daycap = "dayCap", warn = "warnLeft" })[cmd]
    if n and n >= 0 and n <= 100 and (cmd ~= "cap" or n >= 1) then
      db[field] = math.floor(n)
      say(cmd .. " set to " .. db[field] .. ".")
      S.Broadcast(true)
      if S.Refresh then S.Refresh() end
    else
      say("Usage: /sw " .. cmd .. " <number>")
    end
  elseif cmd == "add" then
    db.entries[#db.entries + 1] = { t = time(), name = "added by hand", key = "manual", char = me }
    S.Slash("status"); S.Broadcast(true)
    if S.Refresh then S.Refresh() end
  elseif cmd == "undo" then
    local e = table.remove(db.entries)
    say(e and ("Removed " .. e.name .. " (" .. clock(e.t) .. ").") or "Nothing to remove.")
    S.Broadcast(true)
    if S.Refresh then S.Refresh() end
  elseif cmd == "clear" then
    db.entries, db.last, db.capped = {}, {}, nil
    say("Forgot all counted instances.")
    S.Broadcast(true)
    if S.Refresh then S.Refresh() end
  else
    for _, line in ipairs(HELP) do say(line) end
  end
end

-- Boot ---------------------------------------------------------------------------------------------
-- Builds a fresh, clean saved table: wrong types fall back to the defaults, bad records are dropped.
function S.Sanitize(src)
  src = type(src) == "table" and src or {}
  local out = {}
  local function n(v, lo, hi, def)
    if type(v) ~= "number" or v ~= v or v < lo or v > hi then return def end
    return math.floor(v)
  end
  out.hourCap = n(src.hourCap, 1, 100, DEFAULTS.hourCap)
  out.dayCap = n(src.dayCap, 0, 100, DEFAULTS.dayCap)
  out.warnLeft = n(src.warnLeft, 0, 100, DEFAULTS.warnLeft)
  out.resetSeq = n(src.resetSeq, 0, 2 ^ 31, 0)
  out.quiet = src.quiet == true
  out.window = type(src.window) == "table" and src.window or {}
  out.entries = {}
  if type(src.entries) == "table" then
    for _, e in ipairs(src.entries) do
      if type(e) == "table" and type(e.t) == "number" and #out.entries < 500 then
        out.entries[#out.entries + 1] = { t = e.t, name = type(e.name) == "string" and e.name or "?",
          key = type(e.key) == "string" and e.key or "?", char = type(e.char) == "string" and e.char or nil }
      end
    end
  end
  out.last = {}
  if type(src.last) == "table" then
    for k, l in pairs(src.last) do
      if type(k) == "string" and type(l) == "table" and type(l.t) == "number" then
        out.last[k] = { t = l.t, seen = type(l.seen) == "number" and l.seen or l.t,
          seq = type(l.seq) == "number" and l.seq or 0, sig = type(l.sig) == "string" and l.sig or nil }
      end
    end
  end
  if type(src.capped) == "table" and type(src.capped.t) == "number" then
    out.capped = { t = src.capped.t, used = type(src.capped.used) == "number" and src.capped.used or 0 }
  end
  return out
end

-- Is a slash command already used by the game or another addon? ("/sw" is the game's stopwatch.)
function S.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  local keys = { STOPWATCH = true } -- the stopwatch's strings exist even before its addon has loaded
  for key in pairs(SlashCmdList or {}) do keys[key] = true end
  for key in pairs(keys) do
    if key ~= "SLOTWATCH" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function S.Init()
  SlotwatchDB = S.Sanitize(SlotwatchDB)
  db = SlotwatchDB
  S.db = db
  SlotwatchCharDB = SlotwatchCharDB or {}
  S.char = SlotwatchCharDB
  local n = UnitFullName and UnitFullName("player")
  if not n or (issecretvalue and issecretvalue(n)) then n = UnitName("player") end
  me = n
  S.me = me
  buildPatterns()
  prune()
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(S.PREFIX) end
  -- "/slotwatch" always; the short "/sw" only when nothing else (such as the game's stopwatch) uses it
  SLASH_SLOTWATCH1 = "/slotwatch"
  if SLASH_SLOTWATCH2 == nil and not S.SlashTaken("/sw") then SLASH_SLOTWATCH2 = "/sw" end
  SlashCmdList.SLOTWATCH = S.Slash
end

local f = CreateFrame("Frame")
S.frame = f
f:RegisterEvent("PLAYER_LOGIN")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:RegisterEvent("ZONE_CHANGED_NEW_AREA")
f:RegisterEvent("CHAT_MSG_SYSTEM")
f:RegisterEvent("UI_ERROR_MESSAGE")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
local elapsed = 0
f:SetScript("OnEvent", function(_, event, a, b, c, d)
  if event == "PLAYER_LOGIN" then
    S.Init()
  elseif not db then
    return
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    S.OnArrive()
  elseif event == "CHAT_MSG_SYSTEM" then
    S.OnSystemText(a)
  elseif event == "UI_ERROR_MESSAGE" then
    S.OnSystemText(b or a)
  elseif event == "CHAT_MSG_ADDON" then
    S.OnAddonMessage(a, b, c, d)
  elseif event == "GROUP_ROSTER_UPDATE" then
    if not IsInGroup() then group = {} end -- data from a group you left is not kept
    S.Broadcast()
    if S.Refresh then S.Refresh() end
  end
end)
f:SetScript("OnUpdate", function(_, dt)
  elapsed = elapsed + dt
  if elapsed < 1 then return end
  elapsed = 0
  if pendingBroadcast and now() - lastBroadcast >= S.BROADCAST_GAP then S.Broadcast() end
  local lk = inside and ((me or "?") .. "|" .. inside)
  if db and lk and db.last[lk] then db.last[lk].seen = time() end
  if S.Tick then S.Tick() end
end)
