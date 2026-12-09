-- Aimward: why did my buff land on that NPC?
-- On the WoW: Forever client (12.x engine) a group of console settings (CVars) decides where a spell goes when you have
-- no target: soft targeting, the Interact Key, mouseover casting and auto self cast. Since launch the forums have threads
-- like "Heals/Buffs Targeting Closest Friendly NPCs w/ no target", "Auto Self Cast on NPCs" and "Interact key turns
-- itself back on" (a priest "just buffed a npc for 80% of their mana"). Players found that some addons turn these
-- settings on and do not turn them back off, and the usual cure, /console cvar_default, also resets the graphics.
-- Aimward:
-- * watches about 30 targeting, nameplate and loot settings and says what each value means;
-- * names who changed one (the addon on the call stack, the game's options, a macro, or typed /console), with the time;
-- * shows what changed since you last played this character (and whether it happened before Aimward could watch);
-- * checks the known causes of "my buff went to an NPC" and offers a one-click fix for each;
-- * records the buffs and heals that actually went to an NPC (soft target, interact target or mouseover) out of combat;
-- * remembers your own values and puts them back when you click (or once after login, if you turn that on).
-- It changes a setting only when you click (or with /aim keep on). It never sends chat or addon messages, reads no combat
-- log, touches no item, cursor or protected function, and is quiet at login.
Aimward = {}
local L = Aimward
L.VERSION = "0.1.0"
L.MAX_LOG = 300          -- change records kept (account-wide)
L.MAX_MISFIRES = 100     -- misfire records kept
L.MAX_VALUE = 40         -- characters of a value kept
L.MAX_NAME = 48          -- characters of an addon, spell or NPC name kept
L.QUIET = 5              -- seconds after login before the "since last time" check (other addons finish loading)
L.QUIET_NOTE = 10        -- no chat line this soon after login or /reload
L.COALESCE = 10          -- repeated changes of one setting by one source within this many seconds share a record
L.SAME_FRAME = 0.5       -- a CVAR_UPDATE event and a hooked call this close together are the same change
L.STACK_BUDGET = 30      -- call-stack reads per window (an addon that flips a setting every frame costs nothing more)
L.STACK_WINDOW = 10
L.NOTE_GAP = 600         -- one misfire line per route per ten minutes

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
L.isSecret, L.str, L.num, L.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
L.call = call
-- Modern namespace first, the classic global as a fallback.
local function api(ns, name, global)
  local t = rawget(_G, ns)
  if type(t) == "table" and not isSecret(t) and type(t[name]) == "function" then return t[name], true end
  local g = rawget(_G, global or name)
  if type(g) == "function" then return g, false end
end
L.api = api

local db, me
local session = { combat = false, log = {}, values = {}, prev = {}, loginRows = nil, baseToken = 0, noteAt = {} }
L.session = session

local function clock() return (GetTime and num(call(GetTime))) or 0 end
local function wallNow() return (time and num(call(time))) or 0 end
L.Clock, L.WallNow = clock, wallNow
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff80c0ffAimward:|r " .. msg) end end
L.say = say
function L.Paused() return me ~= nil and me.paused == true end
-- The combat flag is updated by the events first; InCombatLockdown covers a login in combat.
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and call(InCombatLockdown)) and true or false
end
L.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
L.plural = plural

-- Text ------------------------------------------------------------------------------------------------------------------
function L.Utf8Cut(s, n)
  if #s <= n then return s end
  local cut = n
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  return s:sub(1, cut)
end
-- Display text from the client or saved data: color codes and textures removed, "|" dropped, cut without splitting a
-- UTF-8 character.
function L.Clean(s, n)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  s = s:gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s%s+", " "):gsub("|", "")
  if s == "" then return nil end
  return L.Utf8Cut(s, n or L.MAX_NAME)
end

local function dateText(t, withTime)
  t = num(t)
  if not t or t <= 0 then return "?" end
  local d = rawget(_G, "date") or (os and os.date)
  local s = d and call(d, withTime and "%Y-%m-%d %H:%M" or "%Y-%m-%d", math.floor(t))
  return str(s) or "?"
end
L.DateText = dateText

function L.Times(n) if n == 1 then return "once" elseif n == 2 then return "twice" end return n .. " times" end

function L.Ago(t, now)
  t, now = num(t), num(now or wallNow())
  if not t or not now or t <= 0 then return "?" end
  local d = math.max(0, now - t)
  if d < 60 then return "just now" end
  if d < 3600 then return plural(math.floor(d / 60), "minute") .. " ago" end
  if d < 86400 then return plural(math.floor(d / 3600), "hour") .. " ago" end
  local days = math.floor(d / 86400)
  if days == 1 then return "yesterday" end
  return plural(days, "day") .. " ago"
end

-- The settings ----------------------------------------------------------------------------------------------------------
-- g: group; kind: how a value reads. Defaults are never assumed: they come from the client (GetCVarDefault).
L.GROUPS = { { id = "aim", label = "Where your spells go" }, { id = "move", label = "Clicking and moving" },
  { id = "plate", label = "Nameplates and icons" }, { id = "loot", label = "Looting" } }
L.CATALOG = {
  { c = "SoftTargetFriend", g = "aim", kind = "soft", label = "Friendly soft target" },
  { c = "SoftTargetInteract", g = "aim", kind = "soft", label = "Interact Key" },
  { c = "SoftTargetEnemy", g = "aim", kind = "soft", label = "Enemy soft target, action targeting" },
  { c = "autoSelfCast", g = "aim", kind = "bool", label = "Auto self cast" },
  { c = "enableMouseoverCast", g = "aim", kind = "bool", label = "Mouseover cast" },
  { c = "SoftTargetForce", g = "aim", kind = "force", label = "Soft target becomes your target" },
  { c = "SoftTargetMatchLocked", g = "aim", kind = "num", label = "Soft target follows your locked target" },
  { c = "SoftTargetWithLocked", g = "aim", kind = "num", label = "Soft targeting while you have a target" },
  { c = "SoftTargetFriendArc", g = "aim", kind = "arc", label = "Friendly soft target arc" },
  { c = "SoftTargetFriendRange", g = "aim", kind = "range", label = "Friendly soft target range" },
  { c = "SoftTargetEnemyArc", g = "aim", kind = "arc", label = "Enemy soft target arc" },
  { c = "SoftTargetEnemyRange", g = "aim", kind = "range", label = "Enemy soft target range" },
  { c = "SoftTargetInteractArc", g = "aim", kind = "arc", label = "Interact arc" },
  { c = "SoftTargetInteractRange", g = "aim", kind = "range", label = "Interact range" },
  { c = "GamePadEnable", g = "aim", kind = "bool", label = "Gamepad" },
  { c = "deselectOnClick", g = "move", kind = "bool", label = "Clicking the ground clears your target" },
  { c = "autoInteract", g = "move", kind = "bool", label = "Click-to-move" },
  { c = "interactOnLeftClick", g = "move", kind = "bool", label = "Interact on left click" },
  { c = "nameplateShowEnemies", g = "plate", kind = "bool", label = "Enemy nameplates" },
  { c = "nameplateShowFriends", g = "plate", kind = "bool", label = "Friendly nameplates" },
  { c = "nameplateShowAll", g = "plate", kind = "bool", label = "Always show nameplates" },
  { c = "nameplateMaxDistance", g = "plate", kind = "range", label = "Nameplate distance" },
  { c = "SoftTargetNameplateEnemy", g = "plate", kind = "bool", label = "Nameplate on the enemy soft target" },
  { c = "SoftTargetNameplateFriend", g = "plate", kind = "bool", label = "Nameplate on the friendly soft target" },
  { c = "SoftTargetNameplateInteract", g = "plate", kind = "bool", label = "Nameplate on the interact target" },
  { c = "SoftTargetIconInteract", g = "plate", kind = "bool", label = "Interact icon" },
  { c = "SoftTargetIconGameObject", g = "plate", kind = "bool", label = "Interact icon on objects" },
  { c = "autoLootDefault", g = "loot", kind = "bool", label = "Auto loot" },
  { c = "lootUnderMouse", g = "loot", kind = "bool", label = "Loot window at the mouse" },
}
L.WATCH = {}     -- lower-case name -> catalog entry (CVar names are not case-sensitive)
L.BY_NAME = {}
for i, e in ipairs(L.CATALOG) do e.order = i; L.WATCH[e.c:lower()] = e; L.BY_NAME[e.c] = e end
function L.Entry(name)
  name = str(name)
  if not name then return nil end
  return L.WATCH[name:lower()]
end

L.MEANING = {
  soft = { ["0"] = "off", ["1"] = "gamepad only", ["2"] = "keyboard and mouse", ["3"] = "always" },
  bool = { ["0"] = "off", ["1"] = "on" },
  arc = { ["0"] = "straight ahead only", ["1"] = "in front", ["2"] = "anywhere in range" },
  force = { ["0"] = "off", ["1"] = "enemies", ["2"] = "friends" },
}

-- One form for every value: booleans become 1/0, numbers lose trailing zeros ("45.000000" and "45" are equal).
function L.Norm(v)
  if isSecret(v) then return nil end
  if type(v) == "boolean" then return v and "1" or "0" end
  if type(v) == "number" then
    if not num(v) then return nil end
    if v == math.floor(v) and math.abs(v) < 1e15 then return string.format("%d", v) end
    return (string.format("%.4f", v):gsub("0+$", ""):gsub("%.$", ""))
  end
  local s = str(v)
  if not s then return nil end
  s = s:gsub("^%s+", ""):gsub("%s+$", "")
  if s == "" then return nil end
  local n = tonumber(s)
  if n and s:match("^%-?[%d%.]+$") then return L.Norm(n) end
  if s:find("|", 1, true) then return nil end
  return L.Utf8Cut(s, L.MAX_VALUE)
end

function L.Meaning(name, v)
  local e = L.Entry(name)
  v = L.Norm(v)
  if not v then return "unknown" end
  if not e then return v end
  if e.kind == "range" then return v .. " yd" end
  local m = L.MEANING[e.kind]
  if m and m[v] then return v .. " (" .. m[v] .. ")" end
  if e.kind == "bool" then return v end
  return v
end

-- Reading and writing settings --------------------------------------------------------------------------------------------
-- nil = unknown: the setting does not exist on this client, or the read failed. Never treated as off.
function L.Get(name)
  local f = api("C_CVar", "GetCVar")
  if not f then return nil end
  local ok, v = pcall(f, name)
  if not ok then return nil end
  return L.Norm(v)
end
function L.Default(name)
  local f = api("C_CVar", "GetCVarDefault")
  if not f then return nil end
  local ok, v = pcall(f, name)
  if not ok then return nil end
  return L.Norm(v)
end

-- All watched values; a failed read leaves that entry out (unknown), it never clears what was stored before.
function L.ReadAll()
  local out, n = {}, 0
  for _, e in ipairs(L.CATALOG) do
    local v = L.Get(e.c)
    if v then out[e.c] = v; n = n + 1 end
  end
  return out, n
end

-- Who made the call: the call stack ---------------------------------------------------------------------------------------
L.LIBS = { "libstub", "callbackhandler", "acecore", "aceaddon", "aceevent", "acetimer", "aceconsole", "acedb", "aceconfig",
  "libsharedmedia", "libdatabroker", "libdbicon" }
L.CHAT_INPUT = { "ChatFrameEditBox", "ChatEdit_", "ExecuteChatLine", "SlashCmdList", "RunMacro", "MacroText", "SecureCmd" }

function L.ParseFrame(line)
  local l = (str(line) or ""):gsub("\\", "/")
  local folder, path = l:match("[Ii][Nn][Tt][Ee][Rr][Ff][Aa][Cc][Ee]/[Aa][Dd][Dd][Oo][Nn][Ss]/([^/%]\"<>:]+)/([^:%]\">]*)")
  if folder then
    if folder:lower() == "aimward" then return "self", folder end
    if folder:match("^Blizzard_") then return "blizzard", folder, path end
    local low = (path or ""):lower()
    local isLib = low:find("^libs?/") ~= nil or low:find("/libs?/") ~= nil
    if not isLib then for _, n in ipairs(L.LIBS) do if low:find(n, 1, true) then isLib = true; break end end end
    return isLib and "lib" or "addon", folder, path
  end
  if l:find("[Ii]nterface/[Ff]rame[Xx][Mm][Ll]/") or l:find("[Ii]nterface/[Ss]hared[Xx][Mm][Ll]/") then return "blizzard", "FrameXML", l end
  if l:find('%[string "%*:') then return "other" end
  if l:find('%[string "') then return "script" end
  if l:find("%[C%]") then return "c" end
  return "other"
end

-- -> { kind, src, sure }. kind: addon, lib, typed, game, script, unknown.
function L.Attribute(stack)
  local actor, libHost, blizz, script, typed
  for line in (str(stack) or ""):gmatch("[^\n]+") do
    local kind, folder = L.ParseFrame(line)
    if kind == "addon" then
      if not actor then actor = folder end
    elseif kind == "lib" then
      if not libHost then libHost = folder end
    elseif kind == "blizzard" then
      blizz = true
      for _, n in ipairs(L.CHAT_INPUT) do if line:find(n, 1, true) then typed = true; break end end
    elseif kind == "script" then
      script = true
    end
  end
  if actor then return { kind = "addon", src = L.Clean(actor), sure = true } end
  if libHost then return { kind = "lib", src = L.Clean(libHost), sure = false } end
  -- a /run line or macro also passes through the chat code: the script frame decides, not the chat frames
  if script then return { kind = "script", sure = false } end
  if typed then return { kind = "typed", sure = true } end
  if blizz then return { kind = "game", sure = true } end
  return { kind = "unknown", sure = false }
end

local function readStack()
  if type(debugstack) ~= "function" then return "" end
  return str(call(debugstack, 2, 30, 10)) or ""
end
L.ReadStack = readStack

L.KIND_TEXT = {
  addon = "%s", lib = "%s (through a shared library; not sure)", typed = "you, typed in chat (/console)",
  game = "the game's options or interface", script = "a macro or /run script", event = "the game (no addon on record)",
  self = "Aimward, when you clicked", keep = "Aimward, put back after login (/aim keep)",
  unknown = "unknown (no addon on the call stack)", busy = "not checked (many changes at once)",
  before = "the game, a patch or an addon that loads earlier (before Aimward could watch)",
  reset = "reset to defaults (/console cvar_default)",
}
function L.SourceText(rec)
  if type(rec) ~= "table" then return "?" end
  local t = L.KIND_TEXT[rec.kind] or "?"
  if t:find("%s", 1, true) then return (t:gsub("%%s", rec.src or "an addon")) end
  return t
end

-- Recording changes -------------------------------------------------------------------------------------------------------
local listeners = {}
function L.OnChange(fn) listeners[#listeners + 1] = fn end
function L.Changed(what)
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn, what)
    if not ok and L.debug then say("error: " .. tostring(err)) end
  end
end

local function stackAllowed()
  local now = clock()
  if not session.win or now - session.win >= L.STACK_WINDOW or now < session.win then session.win, session.winCount = now, 0 end
  if session.winCount >= L.STACK_BUDGET then return false end
  session.winCount = session.winCount + 1
  return true
end

local function atLogin()
  return session.loginAt == nil or (clock() - session.loginAt) <= L.QUIET + 1
end

-- The newest record of setting c on this character (before index `below`, if given), among the last few records.
local function lastRecord(c, below)
  local log = db and db.log
  if not log then return nil end
  local top = below and (below - 1) or #log
  for i = top, math.max(1, top - 20), -1 do
    local r = log[i]
    if r.c == c and r.ch == session.key then return r, i end
  end
end

local function trimLog()
  while #db.log > L.MAX_LOG do table.remove(db.log, 1) end
end

-- Remember the latest value of a setting: this character's "last known" and the account-wide copy.
local function remember(c, v)
  session.values[c] = v
  if not me or not v then return end
  me.last = me.last or { values = {} }
  me.last.values[c] = v
  me.last.at = wallNow()
  if db and session.key then
    db.acct.values[c] = v
    db.acct.at, db.acct.by = wallNow(), session.key
  end
end
L.Remember = remember

-- c: catalog name; v: the value now; attr: { kind, src, sure }. Returns the record, or nil when nothing changed.
function L.Record(c, v, attr)
  if not db then return nil end
  local old = session.values[c]
  local now, t = wallNow(), clock()
  local last, li = lastRecord(c)
  -- an unattributed event record of this very change gets the caller's name, whichever came first; if that caller
  -- changed this setting moments before, the two records become one
  if last and last.kind == "event" and attr.kind ~= "event" and last.v == v and math.abs(t - (last.t or -99)) <= L.SAME_FRAME then
    local prev = lastRecord(c, li)
    if prev and prev.kind == attr.kind and prev.src == attr.src and t >= (prev.t or 0) and t - (prev.t or 0) <= L.COALESCE
      and prev.kind ~= "before" then
      table.remove(db.log, li)
      prev.v, prev.n, prev.at, prev.t = v, (prev.n or 1) + 1, now, t
      L.Changed("log")
      return prev
    end
    last.kind, last.src, last.sure = attr.kind, attr.src, attr.sure
    L.Changed("log")
    return last
  end
  if old == v then return nil end
  if last and last.kind == attr.kind and last.src == attr.src and t >= (last.t or 0) and t - (last.t or 0) <= L.COALESCE
    and last.kind ~= "before" then
    last.v, last.n, last.at, last.t = v, (last.n or 1) + 1, now, t
    remember(c, v)
    L.Changed("log")
    return last
  end
  local rec = { at = now, t = t, c = c, o = old, v = v, kind = attr.kind, src = attr.src, sure = attr.sure or nil,
    n = 1, login = atLogin() or nil, ch = session.key }
  db.log[#db.log + 1] = rec
  trimLog()
  remember(c, v)
  L.Changed("log")
  return rec
end

-- True when CVAR_UPDATE already wrote this very change down (as "the game") moments ago and its caller is still unknown.
function L.EventWaiting(c, v)
  local last = lastRecord(c)
  return (last and last.kind == "event" and last.v == v and math.abs(clock() - (last.t or -99)) <= L.SAME_FRAME) and true or false
end

-- Called after any SetCVar / C_CVar.SetCVar (secure post-hook): the original call has already run.
function L.OnSet(name, value)
  local e = L.Entry(name)
  if not e or not db then return end
  local v = L.Get(e.c) or L.Norm(value)
  if not v then return end
  local attr
  if session.applying then attr = { kind = session.applying, sure = true }
  elseif v == session.values[e.c] then
    -- nothing changed, unless an event record of this change is waiting for its caller
    if not L.EventWaiting(e.c, v) then return end
    attr = stackAllowed() and L.Attribute(readStack()) or { kind = "busy" }
  elseif stackAllowed() then attr = L.Attribute(readStack())
  else attr = { kind = "busy" } end
  L.Record(e.c, v, attr)
end

-- CVAR_UPDATE: a change the hooks may not see (the options window on some clients, the server, the console).
function L.OnCvarEvent(name, value)
  local e = L.Entry(name)
  if not e or not db then return end
  local v = L.Get(e.c) or L.Norm(value)
  if not v then return end
  if session.applying then L.Record(e.c, v, { kind = session.applying, sure = true }); return end
  L.Record(e.c, v, { kind = "event", sure = false })
end

-- ConsoleExec("SoftTargetInteract 0") or /console cvar_default.
function L.OnConsole(msg)
  msg = str(msg)
  if not msg or not db then return end
  local first, rest2 = msg:match("^%s*(%S+)%s*(.-)%s*$")
  if not first then return end
  local low = first:lower()
  if low == "cvar_default" or low == "cvar_reset" then
    local attr = stackAllowed() and L.Attribute(readStack()) or { kind = "busy" }
    local changed = 0
    for _, e in ipairs(L.CATALOG) do
      local v = L.Get(e.c)
      if v and session.values[e.c] and (v ~= session.values[e.c] or L.EventWaiting(e.c, v)) then
        L.Record(e.c, v, { kind = "reset", src = attr.src, sure = attr.sure })
        changed = changed + 1
      end
    end
    return changed
  end
  local e = L.Entry(first)
  if not e then return end
  local v = L.Get(e.c) or L.Norm(rest2)
  -- CVAR_UPDATE may have come first (inside the call): then that record gets this caller, as for SetCVar
  if not v or (v == session.values[e.c] and not L.EventWaiting(e.c, v)) then return end
  local attr = stackAllowed() and L.Attribute(readStack()) or { kind = "busy" }
  L.Record(e.c, v, attr)
end

-- Installed at Aimward's ADDON_LOADED, before the next addon loads, so addons that load later are seen at their own load.
function L.InstallHooks()
  if session.hooked or type(hooksecurefunc) ~= "function" then return false end
  local C = rawget(_G, "C_CVar")
  local n = 0
  local function safe(fn) return function(...) local ok, err = pcall(fn, ...); if not ok and L.debug then say("error: " .. tostring(err)) end end end
  if type(C) == "table" and not isSecret(C) and type(C.SetCVar) == "function" then
    if pcall(hooksecurefunc, C, "SetCVar", safe(L.OnSet)) then n = n + 1 end
  end
  if type(rawget(_G, "SetCVar")) == "function" then
    if pcall(hooksecurefunc, "SetCVar", safe(L.OnSet)) then n = n + 1 end
  end
  if type(rawget(_G, "ConsoleExec")) == "function" then
    if pcall(hooksecurefunc, "ConsoleExec", safe(L.OnConsole)) then n = n + 1 end
  end
  session.hooked = n > 0
  return session.hooked
end

-- Since last time -----------------------------------------------------------------------------------------------------------
-- prev: values when this character last played; now: values now. Attribution comes from this session's records.
function L.LoginDiff(prev, now)
  local rows = {}
  if type(prev) ~= "table" or type(now) ~= "table" then return rows end
  for _, e in ipairs(L.CATALOG) do
    local a, b = prev[e.c], now[e.c]
    if a and b and a ~= b then
      local row = { c = e.c, from = a, to = b }
      local log = db and db.log or {}
      for i = #log, 1, -1 do
        local r = log[i]
        -- only a record made during this load (saved records carry t = -1e9): an old login record with the same value
        -- is no evidence about this change
        if r.c == e.c and r.ch == session.key and r.login and r.v == b and r.kind ~= "before" and (r.t or -1e9) > -1e8 then
          row.rec = r; break
        end
      end
      if not row.rec then
        local acct = db and db.acct
        if acct and acct.by and acct.by ~= session.key and acct.values[e.c] == b and (acct.at or 0) > (session.prevAt or 0) then
          row.other = acct.by
        end
      end
      rows[#rows + 1] = row
    end
  end
  return rows
end

function L.Baseline()
  if not db or not me then return end
  local cur = L.ReadAll()
  -- what the hooks saw is already in session.values; what changed before they could see is in the diff
  session.loginRows = L.LoginDiff(session.prev, cur)
  for _, row in ipairs(session.loginRows) do
    if not row.rec then
      local rec = { at = wallNow(), t = clock(), c = row.c, o = row.from, v = row.to, kind = "before", n = 1, login = true,
        ch = session.key, other = row.other and L.ShortName(row.other) or nil }
      db.log[#db.log + 1] = rec
      row.rec = rec
    end
  end
  trimLog()
  for c, v in pairs(cur) do remember(c, v) end
  session.baselineDone = true
  if me.keep and not L.Paused() then
    if inCombat() then session.keepPending = true else L.PutBack("keep") end
  end
  L.Changed("baseline")
end

function L.ScheduleBaseline()
  session.baseToken = session.baseToken + 1
  local token = session.baseToken
  after(L.QUIET, function()
    if token ~= session.baseToken then return end
    L.Baseline()
  end)
end

-- Diagnosis -------------------------------------------------------------------------------------------------------------------
-- A soft-target setting is active for mouse-and-keyboard play at 2 or 3; at 1 only with a gamepad. nil = cannot tell.
function L.SoftActive(v, gamepad)
  v = tonumber(L.Norm(v) or "")
  if not v then return nil end
  if v <= 0 then return false end
  if v >= 2 then return true end
  return gamepad
end
local function gamepadOn(vals)
  local g = vals.GamePadEnable
  if g == "1" then return true elseif g == "0" then return false end
  return nil
end
local function flag(v) if v == "1" then return true elseif v == "0" then return false end return nil end

-- A safe value for a fix: the client's default when that default does not cause the problem, else the given value.
function L.FixValue(c, fallback, isActive)
  local d = L.Default(c)
  if d and isActive(d) == false then return d end
  return fallback
end

L.RULES = {
  { id = "friend", c = "SoftTargetFriend", level = "cause",
    test = function(v, vals) return L.SoftActive(v.SoftTargetFriend, gamepadOn(vals)) end,
    text = "Friendly soft targeting is on, set to %s: with no target, buffs and heals can go to the friendly unit in front of you, NPCs included.",
    fix = "0", fixLabel = "Friendly soft target off" },
  { id = "interact", c = "SoftTargetInteract", level = "reported",
    test = function(v, vals) return L.SoftActive(v.SoftTargetInteract, gamepadOn(vals)) end,
    text = "The Interact Key is on, set to %s. Players report that with it on, buffs and heals with no target can land on the NPC you face, and that turning it off fixed it (forum threads, Nov 2026). Blizzard has not confirmed this. Turning it off also turns off the Interact Key.",
    fix = "0", fixLabel = "Interact Key off" },
  { id = "mouse", c = "enableMouseoverCast", level = "info",
    test = function(v) return flag(v.enableMouseoverCast) end,
    text = "Mouseover casting is on: a spell cast while your mouse is over a unit goes to that unit, an NPC or a totem too.",
    fix = "0", fixLabel = "Mouseover cast off" },
  { id = "enemy", c = "SoftTargetEnemy", level = "info",
    test = function(v, vals) return L.SoftActive(v.SoftTargetEnemy, gamepadOn(vals)) end,
    text = "Enemy soft targeting (action targeting) is on, set to %s: with no target, an attack can go to the enemy in front of you.",
    fix = "0", fixLabel = "Enemy soft target off" },
  { id = "selfcast", c = "autoSelfCast", level = "info",
    test = function(v) local f = flag(v.autoSelfCast); if f == nil then return nil end return not f end,
    text = "Auto self cast is off: with no target, a buff or heal waits for you to pick a target instead of going to you.",
    fix = "1", fixLabel = "Auto self cast on" },
  { id = "force", c = "SoftTargetForce", level = "info",
    test = function(v, vals)
      local f = tonumber(v.SoftTargetForce or "")
      if not f then return nil end
      if f ~= 2 and f ~= 3 then return false end
      return L.SoftActive(v.SoftTargetFriend, gamepadOn(vals))
    end,
    text = "Your friendly soft target also becomes your real target (SoftTargetForce is %s)." },
  { id = "clickmove", c = "autoInteract", level = "info",
    test = function(v) return flag(v.autoInteract) end,
    text = "Click-to-move is on: a right click on the ground walks you there.", fix = "0", fixLabel = "Click-to-move off" },
}
L.RULE_BY_ID = {}
for _, r in ipairs(L.RULES) do L.RULE_BY_ID[r.id] = r end
L.NPC_CAUSES = { friend = true, interact = true, mouse = true }

-- -> list of { rule, state (true/false/nil), text, misfires }
function L.Diagnose(vals)
  vals = vals or session.values
  local out = {}
  local counts = L.MisfireCounts()
  for _, r in ipairs(L.RULES) do
    local ok, state = pcall(r.test, vals, vals)
    if not ok then state = nil end
    local f = { rule = r, state = state, misfires = counts[r.id] or 0, known = vals[r.c] ~= nil and L.BY_NAME[r.c] ~= nil and L.BY_NAME[r.c].kind == "soft" }
    f.text = r.text:find("%s", 1, true) and r.text:format(L.Meaning(r.c, vals[r.c])) or r.text
    out[#out + 1] = f
  end
  return out
end

-- One sentence for "can my buffs go to an NPC?"
function L.Verdict(findings)
  local on, unknown = {}, {}
  for _, f in ipairs(findings) do
    if L.NPC_CAUSES[f.rule.id] then
      if f.state == true then on[#on + 1] = f.rule.fixLabel and f.rule.fixLabel:gsub(" off$", "") or f.rule.id
      elseif f.state == nil then
        -- a readable value can still be undecidable: at 1 (gamepad only) it depends on GamePadEnable
        unknown[#unknown + 1] = f.rule.c .. (f.known and " (gamepad only, and GamePadEnable cannot be read)"
          or " (cannot be read on this client)")
      end
    end
  end
  if #on > 0 then
    local list = #on == 1 and on[1] or (table.concat(on, ", ", 1, #on - 1) .. " and " .. on[#on])
    return "bad", "With no target, your buffs and heals can go to an NPC: " .. list .. (#on == 1 and " is on." or " are on.")
  end
  if #unknown > 0 then return "unknown", "Cannot tell: " .. table.concat(unknown, ", ") .. "." end
  return "ok", "None of the known causes of buffs landing on NPCs is on."
end

-- Misfires: a buff or heal that went to an NPC ---------------------------------------------------------------------------------
L.ROUTES = {
  { token = "softfriend", id = "friend", text = "your friendly soft target" },
  { token = "softinteract", id = "interact", text = "your interact target" },
  { token = "mouseover", id = "mouse", text = "the unit under your mouse", need = "enableMouseoverCast" },
}

function L.SpellHelpful(id)
  local f = api("C_Spell", "IsSpellHelpful")
  if f then
    local ok, h = pcall(f, id)
    if ok and bool(h) ~= nil then return h end
    if ok and num(h) then return h == 1 end
  end
  local g = rawget(_G, "IsHelpfulSpell")
  local name = L.SpellName(id)
  if type(g) == "function" and name then
    local ok, h = pcall(g, name)
    if ok and bool(h) ~= nil then return h end
    if ok and num(h) then return h == 1 end
    if ok and h == nil then return false end
  end
  return nil
end
function L.SpellName(id)
  local f = api("C_Spell", "GetSpellName")
  if f then local n = str(call(f, id)); if n then return n end end
  local g = rawget(_G, "GetSpellInfo")
  if type(g) == "function" then return str((call(g, id))) end
end

local function unitName(u) return UnitName and str((call(UnitName, u))) end
local function unitExists(u) return UnitExists and bool(call(UnitExists, u)) == true end
local function isUnit(a, b) return UnitIsUnit and bool(call(UnitIsUnit, a, b)) == true end

-- UNIT_SPELLCAST_SENT(unit, target, castGUID, spellID). Out of combat only; anything unreadable records nothing.
-- The route is judged when the cast is sent (the soft target may move later), but the record is only written when
-- UNIT_SPELLCAST_SUCCEEDED arrives for the same cast: a cast that fails, is interrupted or cancelled never landed.
L.PENDING_MAX = 15
function L.OnSpellSent(unit, target, castGUID, spellID)
  if isSecret(unit) or unit ~= "player" then return nil end
  session.pending = nil   -- a new cast replaces any cast still waiting
  if not db or L.Paused() or inCombat() then return nil end
  local guid = str(castGUID)
  if not guid then return nil end
  local to = str(target)
  local id = num(spellID)
  if not to or not id then return nil end
  local myName = unitName("player")
  if not myName or to == myName then return nil end
  if L.SpellHelpful(id) ~= true then return nil end
  if unitExists("target") then
    local tn = unitName("target")
    if not tn or tn == to then return nil end   -- went to your target (or the target cannot be read): not a misfire
  end
  for _, r in ipairs(L.ROUTES) do
    if (not r.need or session.values[r.need] == "1" or L.Get(r.need) == "1") and unitExists(r.token) and unitName(r.token) == to then
      local isPlayer = UnitIsPlayer and bool(call(UnitIsPlayer, r.token))
      -- player-controlled: another player's pet or totem is not a misfire; one you own (your totem, not your pet) is.
      -- Anything unreadable records nothing.
      local controlled = UnitPlayerControlled and bool(call(UnitPlayerControlled, r.token))
      local mine = false
      if controlled == true then
        mine = UnitIsOwnerOrControllerOfUnit and bool(call(UnitIsOwnerOrControllerOfUnit, "player", r.token))
      end
      if isPlayer == false and (controlled == false or mine == true) and not isUnit(r.token, "player") and not isUnit(r.token, "pet") then
        session.pending = { guid = guid, id = id, to = to, route = r, t = clock() }
        return session.pending
      end
      return nil
    end
  end
  return nil
end

-- UNIT_SPELLCAST_SUCCEEDED(unit, castGUID, spellID): the waiting cast really went off.
function L.OnSpellSucceeded(unit, castGUID, spellID)
  if isSecret(unit) or unit ~= "player" then return nil end
  local p = session.pending
  local guid = str(castGUID)
  if not p or not guid or guid ~= p.guid then return nil end
  session.pending = nil
  local id, now = num(spellID), clock()
  if id and id ~= p.id then return nil end
  if not db or L.Paused() or inCombat() or now < p.t or now - p.t > L.PENDING_MAX then return nil end
  return L.AddMisfire(p.id, p.to, p.route)
end

function L.AddMisfire(id, to, route)
  local zone = (GetRealZoneText and L.Clean(call(GetRealZoneText))) or (GetZoneText and L.Clean(call(GetZoneText)))
  local rec = { at = wallNow(), sid = id, spell = L.Clean(L.SpellName(id) or ("spell " .. id)), to = L.Clean(to), route = route.id,
    zone = zone, ch = session.key, set = {} }
  for _, c in ipairs({ "SoftTargetFriend", "SoftTargetInteract", "enableMouseoverCast", "autoSelfCast" }) do
    rec.set[c] = session.values[c] or L.Get(c)
  end
  db.misfires[#db.misfires + 1] = rec
  while #db.misfires > L.MAX_MISFIRES do table.remove(db.misfires, 1) end
  L.MaybeNote(rec, route)
  L.Changed("misfire")
  return rec
end

function L.MaybeNote(rec, route)
  if not db.opts.notes or L.Paused() or inCombat() then return false end
  local now = clock()
  if session.loginAt and now - session.loginAt < L.QUIET_NOTE then return false end
  local last = session.noteAt[route.id]
  if last and now - last < L.NOTE_GAP and now >= last then return false end
  session.noteAt[route.id] = now
  say(rec.spell .. " went to " .. rec.to .. " (" .. route.text .. "). /aim shows why.")
  return true
end

function L.MisfireCounts()
  local c = {}
  for _, r in ipairs(db and db.misfires or {}) do
    if r.ch == session.key then c[r.route] = (c[r.route] or 0) + 1 end
  end
  return c
end

-- Your own values ---------------------------------------------------------------------------------------------------------
-- Writes one setting on your click. Returns true only if the client then reports the new value.
function L.Apply(c, v, how)
  if inCombat() then return false, "combat" end
  local e = L.Entry(c)
  v = L.Norm(v)
  if not e or not v then return false, "unknown" end
  local f = api("C_CVar", "SetCVar")
  if not f then return false, "no API" end
  session.applying = how or "self"
  local ok = pcall(f, e.c, v)
  session.applying = nil
  local now = L.Get(e.c)
  if now and now ~= session.values[e.c] then L.Record(e.c, now, { kind = how or "self", sure = true }) end
  if not ok then return false, "refused" end
  if now ~= v then return false, "refused" end
  return true
end

function L.RememberMine()
  local cur, n = L.ReadAll()
  if n == 0 then return 0 end
  -- a setting that cannot be read right now keeps the value saved before
  local mine = {}
  for c, v in pairs(me.mine or {}) do mine[c] = v end
  for c, v in pairs(cur) do mine[c] = v end
  me.mine = mine
  me.mineAt = wallNow()
  L.Changed("mine")
  return n
end

function L.MineDiffs()
  local out = {}
  if not me or type(me.mine) ~= "table" then return out end
  for _, e in ipairs(L.CATALOG) do
    local want = me.mine[e.c]
    local now = session.values[e.c] or L.Get(e.c)
    if want and now and want ~= now then out[#out + 1] = { c = e.c, now = now, want = want } end
  end
  return out
end

-- -> done, refused (lists of names), or nil + reason
function L.PutBack(how)
  if inCombat() then return nil, "combat" end
  local diffs = L.MineDiffs()
  local done, refused = {}, {}
  for _, d in ipairs(diffs) do
    if L.Apply(d.c, d.want, how or "self") then done[#done + 1] = d.c else refused[#refused + 1] = d.c end
  end
  session.keepPending = nil
  L.Changed("mine")
  return done, refused
end

function L.Fix(id)
  local r = L.RULE_BY_ID[id]
  if not r or not r.fix then return nil, "no fix" end
  if inCombat() then return nil, "combat" end
  local vals = { GamePadEnable = session.values.GamePadEnable }
  local v = L.FixValue(r.c, r.fix, function(x)
    vals[r.c] = x
    local okk, s = pcall(r.test, vals, vals)
    if okk then return s end
  end)
  local ok, why = L.Apply(r.c, v, "self")
  return ok, why, v
end

-- Text ------------------------------------------------------------------------------------------------------------------------
function L.ChangeText(r, short)
  local e = L.BY_NAME[r.c]
  local s = (e and e.label or r.c) .. ": " .. (r.o and L.Meaning(r.c, r.o) or "?") .. " -> " .. L.Meaning(r.c, r.v)
  if (r.n or 1) > 1 then s = s .. " (" .. L.Times(r.n) .. ")" end
  s = s .. ", by " .. L.SourceText(r)
  if r.other then s = s .. "; it matches what " .. r.other .. " last had" end
  if r.login then s = s .. ", at login" end
  if not short then s = s .. " - " .. L.Ago(r.at) end
  return s
end

function L.ChangeLines(max, onlyMe)
  local out = {}
  local log = db and db.log or {}
  for i = #log, 1, -1 do
    local r = log[i]
    if not onlyMe or r.ch == session.key then
      out[#out + 1] = L.ChangeText(r)
      if max and #out >= max then break end
    end
  end
  return out
end

function L.LoginLines()
  local out = {}
  if not session.baselineDone then return out end
  for _, row in ipairs(session.loginRows or {}) do
    local e = L.BY_NAME[row.c]
    local s = (e and e.label or row.c) .. ": " .. L.Meaning(row.c, row.from) .. " -> " .. L.Meaning(row.c, row.to)
    s = s .. ", by " .. L.SourceText(row.rec)
    if row.other then s = s .. "; " .. L.ShortName(row.other) .. " last had this value, so it may have changed there" end
    out[#out + 1] = s
  end
  return out
end

function L.MisfireText(r)
  local s = (r.spell or "?") .. " -> " .. (r.to or "?")
  local route
  for _, x in ipairs(L.ROUTES) do if x.id == r.route then route = x end end
  s = s .. " (" .. (route and route.text or "?") .. ")"
  if r.zone then s = s .. " in " .. r.zone end
  return s .. " - " .. L.Ago(r.at)
end

function L.MisfireLines(max)
  local out = {}
  local m = db and db.misfires or {}
  for i = #m, 1, -1 do
    if m[i].ch == session.key then
      out[#out + 1] = L.MisfireText(m[i])
      if max and #out >= max then break end
    end
  end
  return out
end

-- Every watched setting: label, now (with meaning), default, yours, last change.
function L.SettingRows()
  local rows = {}
  for _, e in ipairs(L.CATALOG) do
    local now = session.values[e.c] or L.Get(e.c)
    local def = L.Default(e.c)
    local r = { e = e, now = now, def = def, mine = me and me.mine and me.mine[e.c] or nil }
    r.changed = now ~= nil and def ~= nil and now ~= def
    r.missing = now == nil
    local last = lastRecord(e.c)
    if last then r.last = last end
    rows[#rows + 1] = r
  end
  return rows
end

function L.SettingText(r)
  local s = r.e.label .. " (" .. r.e.c .. "): " .. (r.missing and "not on this client" or L.Meaning(r.e.c, r.now))
  if r.def and r.changed then s = s .. ", game default " .. L.Meaning(r.e.c, r.def) end
  if r.mine and r.now and r.mine ~= r.now then s = s .. ", yours " .. L.Meaning(r.e.c, r.mine) end
  if r.last then s = s .. " - last changed by " .. L.SourceText(r.last) .. ", " .. L.Ago(r.last.at) end
  return s
end

function L.CheckLines()
  local f = L.Diagnose()
  local kind, verdict = L.Verdict(f)
  local out = { verdict }
  for _, x in ipairs(f) do
    if x.state == true then
      local s = x.text
      if x.misfires > 0 then s = s .. " Seen on this character: " .. L.Times(x.misfires) .. "." end
      out[#out + 1] = "- " .. s
    end
  end
  return out, kind, f
end

function L.CopyText()
  local out = { "Aimward " .. L.VERSION .. " - targeting settings report" }
  local lines = L.CheckLines()
  for _, l in ipairs(lines) do out[#out + 1] = l end
  out[#out + 1] = ""
  out[#out + 1] = "Settings that differ from the game default:"
  local any = false
  for _, r in ipairs(L.SettingRows()) do
    if r.changed then out[#out + 1] = "- " .. L.SettingText(r); any = true end
  end
  if not any then out[#out + 1] = "- none" end
  local ch = L.ChangeLines(15, true)
  if #ch > 0 then
    out[#out + 1] = ""
    out[#out + 1] = "Recent changes:"
    for _, l in ipairs(ch) do out[#out + 1] = "- " .. l end
  end
  local m = L.MisfireLines(10)
  if #m > 0 then
    out[#out + 1] = ""
    out[#out + 1] = "Buffs and heals that went to an NPC:"
    for _, l in ipairs(m) do out[#out + 1] = "- " .. l end
  end
  return (table.concat(out, "\n"):gsub("|", "||"))
end

-- Saved variables -------------------------------------------------------------------------------------------------------------
L.DEFAULTS = { notes = true }
local function goodTime(t)
  t = num(t)
  if t and t > 1000000000 and t < 4000000000 then return math.floor(t) end
end
local function cleanValues(v)
  local out = {}
  if type(v) ~= "table" then return out end
  for k, x in pairs(v) do
    local e = type(k) == "string" and L.BY_NAME[k]
    local nv = L.Norm(x)
    if e and nv then out[e.c] = nv end
  end
  return out
end
local KINDS_OK = { addon = true, lib = true, typed = true, game = true, script = true, event = true, self = true, keep = true,
  unknown = true, busy = true, before = true, reset = true }
local function cleanRecord(r)
  if type(r) ~= "table" or type(r.c) ~= "string" or not L.BY_NAME[r.c] or not KINDS_OK[r.kind] then return nil end
  local at = goodTime(r.at)
  local v = L.Norm(r.v)
  if not at or not v then return nil end
  local n = num(r.n)
  return { at = at, t = -1e9, c = r.c, o = L.Norm(r.o), v = v, kind = r.kind, src = L.Clean(r.src), sure = r.sure == true or nil,
    n = (n and n >= 1 and n < 1e6) and math.floor(n) or 1, login = r.login == true or nil,
    ch = type(r.ch) == "string" and #r.ch <= 80 and r.ch or nil, other = L.Clean(r.other) }
end
local ROUTE_OK = { friend = true, interact = true, mouse = true }
local function cleanMisfire(r)
  if type(r) ~= "table" or not ROUTE_OK[r.route] then return nil end
  local at = goodTime(r.at)
  if not at then return nil end
  local out = { at = at, sid = num(r.sid), spell = L.Clean(r.spell), to = L.Clean(r.to), route = r.route, zone = L.Clean(r.zone),
    ch = type(r.ch) == "string" and #r.ch <= 80 and r.ch or nil, set = {} }
  if not out.spell or not out.to then return nil end
  if type(r.set) == "table" then
    for _, c in ipairs({ "SoftTargetFriend", "SoftTargetInteract", "enableMouseoverCast", "autoSelfCast" }) do out.set[c] = L.Norm(r.set[c]) end
  end
  return out
end

-- Builds fresh tables from whatever was saved: unknown fields and settings are dropped, sizes are capped.
function L.Init()
  local token = (num(session.baseToken) or 0) + 1   -- a timer from before stays stale
  local values, hooked = session.values or {}, session.hooked
  for k in pairs(session) do session[k] = nil end
  session.combat, session.baseToken, session.noteAt, session.values, session.prev = false, token, {}, values, {}
  session.hooked = hooked
  local old = type(AimwardDB) == "table" and AimwardDB or {}
  local fresh = { opts = {}, log = {}, misfires = {}, acct = { values = {} } }
  local o = type(old.opts) == "table" and old.opts or {}
  for k, v in pairs(L.DEFAULTS) do if type(o[k]) == "boolean" then fresh.opts[k] = o[k] else fresh.opts[k] = v end end
  if type(old.log) == "table" then
    for i = math.max(1, #old.log - L.MAX_LOG + 1), #old.log do
      local r = cleanRecord(old.log[i])
      if r then fresh.log[#fresh.log + 1] = r end
    end
  end
  if type(old.misfires) == "table" then
    for i = math.max(1, #old.misfires - L.MAX_MISFIRES + 1), #old.misfires do
      local r = cleanMisfire(old.misfires[i])
      if r then fresh.misfires[#fresh.misfires + 1] = r end
    end
  end
  if type(old.acct) == "table" then
    fresh.acct.values = cleanValues(old.acct.values)
    fresh.acct.at = goodTime(old.acct.at)
    fresh.acct.by = type(old.acct.by) == "string" and #old.acct.by <= 80 and old.acct.by or nil
  end
  AimwardDB = fresh
  db = fresh
  local oldMe = type(AimwardCharDB) == "table" and AimwardCharDB or {}
  local last = type(oldMe.last) == "table" and oldMe.last or {}
  me = { paused = oldMe.paused == true or nil, keep = oldMe.keep == true or nil, mine = cleanValues(oldMe.mine),
    mineAt = goodTime(oldMe.mineAt), last = { at = goodTime(last.at), values = cleanValues(last.values) } }
  if next(me.mine) == nil then me.mine, me.mineAt = nil, nil end
  AimwardCharDB = me
  L.db, L.me = db, me
  for c, v in pairs(me.last.values) do session.prev[c] = v end
  session.prevAt = me.last.at
end

function L.CharKey()
  local name, realm
  if UnitFullName then name, realm = call(UnitFullName, "player") end
  name = str(name) or unitName("player")
  realm = str(realm) or (GetNormalizedRealmName and str(call(GetNormalizedRealmName))) or (GetRealmName and str(call(GetRealmName)))
  if not name then return nil end
  if realm then realm = realm:gsub("%s", "") end
  return realm and realm ~= "" and (name .. "-" .. realm) or name
end
function L.ShortName(key) return (str(key) or "?"):match("^([^%-]+)") or key end

function L.SetPaused(p)
  me.paused = p and true or nil
  if p then session.keepPending = nil; say("paused on this character: no misfire records, no notes, no put-back at login. Setting changes are still written down. /aim on to resume.")
  else say("on.") end
  L.Changed("paused")
end

function L.OnCombat(on)
  session.combat = on
  if not on and session.keepPending and me and me.keep and not L.Paused() then L.PutBack("keep") end
  L.Changed("combat")
end

function L.OnLogout()
  if not me then return end
  local cur = L.ReadAll()
  for c, v in pairs(cur) do remember(c, v) end
end

-- Slash ------------------------------------------------------------------------------------------------------------------------
L.HELP = {
  "/aim - the window: check, settings, changes and misfires",
  "/aim check - can your buffs go to an NPC, and why   /aim list - settings that differ from the game default",
  "/aim changes - who changed what   /aim misfires - buffs and heals that went to an NPC",
  "/aim fix friend|interact|mouse|enemy|selfcast|clickmove - change that one setting (out of combat)",
  "/aim mine - remember the current values as yours   /aim putback - put your values back",
  "/aim keep on|off - put your values back once after each login (off by default)",
  "/aim notes on|off - one line in chat when a buff or heal goes to an NPC (on by default)",
  "/aim copy - a report to copy   /aim clear - forget the change log and misfires   /aim status   /aim test",
  "/aim off | on - pause or resume on this character (setting changes are still written down)",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function L.StatusLine()
  local parts = { "v" .. L.VERSION, L.Paused() and "paused on this character" or "on" }
  parts[#parts + 1] = session.hooked and "watching setting changes" or "cannot hook setting changes on this client (events only)"
  local _, n = L.ReadAll()
  parts[#parts + 1] = plural(n, "setting") .. " readable of " .. #L.CATALOG
  parts[#parts + 1] = "notes " .. (db.opts.notes and "on" or "off")
  parts[#parts + 1] = "keep " .. (me.keep and "on" or "off")
  parts[#parts + 1] = me.mine and ("your values saved " .. dateText(me.mineAt)) or "no values of yours saved"
  return table.concat(parts, ", ")
end

function L.SampleLines()
  return {
    "With no target, your buffs and heals can go to an NPC: Interact Key is on.",
    "Interact Key: 0 (off) -> 3 (always), by SomeAddon, at login - 2 minutes ago",
    "Power Word: Fortitude -> Stormwind City Guard (your interact target) in Stormwind City - 5 minutes ago",
  }
end

function L.Slash(input)
  if not me or not db then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then L.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then L.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(L.HELP) do say(l) end
  elseif cmd == "status" then say(L.StatusLine())
  elseif cmd == "test" then
    say("sample (nothing is read, changed or stored):")
    for _, l in ipairs(L.SampleLines()) do say("  " .. l) end
  elseif cmd == "" or cmd == "show" then
    if L.Toggle then L.Toggle() else for _, l in ipairs(L.CheckLines()) do say(l) end end
  elseif cmd == "check" then for _, l in ipairs(L.CheckLines()) do say(l) end
  elseif cmd == "list" then
    local n = 0
    for _, r in ipairs(L.SettingRows()) do if r.changed then say("  " .. L.SettingText(r)); n = n + 1 end end
    if n == 0 then say("every watched setting that can be read is at the game default.") end
  elseif cmd == "changes" then
    local lines = L.ChangeLines(tonumber(arg) or 10, true)
    if #lines == 0 then say("no changes written down yet on this character.") end
    for _, l in ipairs(lines) do say("  " .. l) end
  elseif cmd == "misfires" then
    local lines = L.MisfireLines(10)
    if #lines == 0 then say("no buff or heal went to an NPC out of combat since Aimward started watching on this character.") end
    for _, l in ipairs(lines) do say("  " .. l) end
  elseif cmd == "fix" then
    local r = L.RULE_BY_ID[larg]
    if not r or not r.fix then say("usage: /aim fix friend|interact|mouse|enemy|selfcast|clickmove"); return end
    local ok, why, v = L.Fix(larg)
    if ok then say(r.c .. " is now " .. L.Meaning(r.c, v) .. ".")
    elseif why == "combat" then say("after combat.")
    else say("not changed: the game did not take the new value (" .. tostring(why) .. ").") end
  elseif cmd == "mine" then
    if inCombat() then say("after combat."); return end
    local n = L.RememberMine()
    say(n > 0 and ("remembered " .. plural(n, "setting") .. " as yours.") or "nothing could be read; your saved values were kept.")
  elseif cmd == "putback" then
    if not me.mine then say("no values of yours saved yet: /aim mine first."); return end
    local done, refused = L.PutBack("self")
    if not done then say("after combat."); return end
    if #done == 0 and #refused == 0 then say("everything already matches your values.") return end
    say("put back " .. plural(#done, "setting") .. (#refused > 0 and ("; the game refused " .. table.concat(refused, ", ")) or "") .. ".")
  elseif cmd == "keep" then
    me.keep = onOff(larg, me.keep) or nil
    say("put back your values after login: " .. (me.keep and "on" or "off") .. "." .. (me.keep and not me.mine and " Save them first with /aim mine." or ""))
    L.Changed("opts")
  elseif cmd == "notes" then
    db.opts.notes = onOff(larg, db.opts.notes)
    say("misfire notes " .. (db.opts.notes and "on" or "off") .. ".")
    L.Changed("opts")
  elseif cmd == "copy" then
    if L.ShowCopy and not inCombat() then L.ShowCopy() else say("after combat.") end
  elseif cmd == "clear" then
    if larg ~= "confirm" then say("this forgets the change log and the misfire records. Type /aim clear confirm to do it."); return end
    db.log, db.misfires = {}, {}
    session.loginRows = {}
    say("cleared.")
    L.Changed("log")
  else
    for _, l in ipairs(L.HELP) do say(l) end
  end
end

-- "/aim" only if no other addon uses it; "/aimward" always.
function L.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "AIMWARD" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function L.RegisterSlash(claim)
  SLASH_AIMWARD1 = "/aimward"
  if claim and SLASH_AIMWARD2 == nil and not L.SlashTaken("/aim") then SLASH_AIMWARD2 = "/aim" end
  SlashCmdList.AIMWARD = L.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
L.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "CVAR_UPDATE", "UNIT_SPELLCAST_SENT", "UNIT_SPELLCAST_SUCCEEDED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function L.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Aimward" then return end
    -- Values as the client has them now (the hooks need them to tell a change from a repeat), then the hooks: addons that
    -- load after Aimward are seen at their own load.
    if not session.hooked then
      for _, e in ipairs(L.CATALOG) do
        local v = L.Get(e.c)
        if v then session.values[e.c] = v end
      end
    end
    L.InstallHooks()
    L.Init()
    L.RegisterSlash()
    if L.InitUI then L.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true; L.Changed("combat"); return end
  if event == "PLAYER_REGEN_ENABLED" then L.OnCombat(false); return end
  if event == "CVAR_UPDATE" then L.OnCvarEvent(...); return end
  if event == "UNIT_SPELLCAST_SENT" then L.OnSpellSent(...); return end
  if event == "UNIT_SPELLCAST_SUCCEEDED" then L.OnSpellSucceeded(...); return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and call(InCombatLockdown)) and true or false
    session.key = L.CharKey()
    session.loginAt = clock()
    -- records made while addons loaded (this session only) belong to this character
    for _, r in ipairs(db.log) do if r.login and r.ch == nil and (r.t or -1e9) > -1e8 then r.ch = session.key end end
    L.RegisterSlash(true)   -- every addon is loaded now: claim /aim if it is still free
    -- values right now (changes seen by the hooks during loading are already recorded)
    local cur = L.ReadAll()
    for c, v in pairs(cur) do if session.values[c] == nil then session.values[c] = v end end
    L.ScheduleBaseline()   -- nothing is said in chat: a quiet login
    return
  end
  if event == "PLAYER_LOGOUT" then L.OnLogout(); return end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(L.OnEvent, ...)
  if not ok and L.debug then say("error: " .. tostring(err)) end
end)

