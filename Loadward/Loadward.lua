-- Loadward: which of my addons changed since I last played this character?
-- Addon managers update addons in the background, and an update (or a fresh install) can turn an addon on for every
-- character. A player on the WoW forums (Dec 9) found an auction addon he had turned off running again after an update,
-- with its buyout confirmation off, and spent about 400 gold on four bags. Loadward keeps, per character, the addon list you
-- last confirmed (name, version, on or off for this character, whether it loaded) and compares it with the list the
-- client reports at login:
-- * turned on for this character, new, updated, no longer loading (with the client's reason), turned off, removed;
-- * a client patch since then;
-- * a small reminder next to the auction house, vendor and mailbox window when a loaded addon changed recently;
-- * the list as plain text to copy into a bug report, and a history.
-- Read-only: it never turns an addon on or off and never loads one. No hooks, no chat sends, no addon messages, no
-- combat log, no cursor, no protected calls. Nothing opens in combat; nothing is said in chat at login unless you ask.
Loadward = {}
local L = Loadward
L.VERSION = "0.1.1"
L.MAX_ADDONS = 1000       -- addons read per scan (a sanity bound; more than this and the scan counts as unreadable)
L.MAX_KEEP = L.MAX_ADDONS -- addons kept per character baseline (all a scan may read, or the rest reads as "new")
L.MAX_CHARS = 60          -- characters kept
L.MAX_HISTORY = 300       -- history rows kept (account-wide)
L.MAX_SEEN = 600          -- "first noticed" stamps kept per character
L.MAX_IGNORE = 100
L.FRESH = 7 * 86400       -- the reminder panel shows changes first noticed this recently
L.QUIET = 10              -- seconds after login before the optional chat note
L.MAX_NAME, L.MAX_TITLE, L.MAX_VER, L.MAX_REASON = 64, 80, 40, 40
L.PANEL_ROWS = 6

-- Kinds, most important first. "risk" kinds can act in your name when they are loaded.
L.KINDS = { "on", "new", "fails", "updated", "newoff", "off", "removed" }
L.KIND_ORDER = {}
for i, k in ipairs(L.KINDS) do L.KIND_ORDER[k] = i end
L.KIND_LABEL = { on = "Turned on", new = "New", fails = "No longer loads", updated = "Updated", newoff = "New, turned off",
  off = "Turned off", removed = "Removed" }
L.RISK = { on = true, new = true, updated = true }

-- Words in an addon's name, title or notes that suggest it may buy, sell, post or send. Only a hint, and worded as one.
L.MONEY_WORDS = { "auction", "auctions", "auctioneer", "auctionator", "tradeskillmaster", "tsm", "aux", "sell", "seller",
  "selling", "vendor", "junk", "repair", "mail", "mailbox", "postal", "buy", "buyout", "bid", "snipe", "sniper", "posting",
  "merchant", "gold" }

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
local function api(ns, name)
  local t = rawget(_G, ns)
  if type(t) == "table" and not isSecret(t) and type(t[name]) == "function" then return t[name], true end
  local g = rawget(_G, name)
  if type(g) == "function" then return g, false end
end
L.api = api

local db, me
local session = { combat = false, scan = nil, scanWhy = nil, rows = nil, base = nil, firstRun = false, pending = false,
  noteToken = 0, panelClosed = false, open = {}, key = nil }
L.session = session

local function wallNow() return (time and num(time())) or 0 end
L.WallNow = wallNow
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd8b060Loadward:|r " .. msg) end end
L.say = say
function L.Paused() return me ~= nil and me.paused == true end
-- The combat flag is updated by the events first; InCombatLockdown covers a login in combat.
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and InCombatLockdown()) and true or false
end
L.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
L.plural = plural

-- Text ------------------------------------------------------------------------------------------------------------------
-- Display text from the client or saved data: color codes and textures removed, a leftover "|" escaped, cut to n bytes
-- without splitting a UTF-8 character.
function L.Utf8Cut(s, n)
  if #s <= n then return s end
  local cut = n
  -- step back over continuation bytes (10xxxxxx) so the cut lands before a whole character
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  return s:sub(1, cut)
end
function L.Clean(s, n)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  s = s:gsub("[%c]", " "):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s%s+", " ")
  s = s:gsub("|", "")
  if s == "" then return nil end
  return L.Utf8Cut(s, n or L.MAX_TITLE)
end

local function dateText(t)
  t = num(t)
  if not t or t <= 0 then return "?" end
  local d = rawget(_G, "date") or (os and os.date)
  local s = d and call(d, "%Y-%m-%d", math.floor(t))
  return str(s) or "?"
end
L.DateText = dateText

function L.Age(t, now)
  t, now = num(t), num(now or wallNow())
  if not t or not now or t <= 0 then return "?" end
  local d = now - t
  if d < 0 then d = 0 end
  if d < 86400 then return "today" end
  local days = math.floor(d / 86400)
  if days == 1 then return "yesterday" end
  return plural(days, "day") .. " ago"
end

function L.HasMoneyWord(...)
  for i = 1, select("#", ...) do
    local s = str((select(i, ...)))
    if s then
      s = s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      for _, w in ipairs(L.MONEY_WORDS) do
        if s:find("%f[%w]" .. w .. "%f[%W]") then return true end
      end
    end
  end
  return false
end

-- Character ---------------------------------------------------------------------------------------------------------------
function L.CharKey()
  local name, realm
  if UnitFullName then name, realm = call(UnitFullName, "player") end
  name = str(name) or (UnitName and str(call(UnitName, "player")))
  realm = str(realm) or (GetNormalizedRealmName and str(call(GetNormalizedRealmName))) or (GetRealmName and str(call(GetRealmName)))
  if not name then return nil end
  if realm then realm = realm:gsub("%s", "") end
  return realm and realm ~= "" and (name .. "-" .. realm) or name
end
function L.ShortName(key) return (str(key) or "?"):match("^([^%-]+)") or key end

-- Reading the client's addon list -----------------------------------------------------------------------------------------
-- Enabled for this character? true / false, or nil when the client does not say.
function L.EnabledFor(name, who)
  local A = rawget(_G, "C_AddOns")
  local st
  if type(A) == "table" and not isSecret(A) and type(A.GetAddOnEnableState) == "function" then
    st = call(A.GetAddOnEnableState, name, who)          -- 10.2+: (name, character)
  elseif type(rawget(_G, "GetAddOnEnableState")) == "function" then
    st = call(rawget(_G, "GetAddOnEnableState"), who, name)  -- classic: (character, name)
  end
  if bool(st) ~= nil then return st end
  st = num(st)
  if not st then return nil end
  if st <= 0 then return false end
  if st >= 2 then return true end
  -- 1 = "on for some characters": only meaningful when no character was given
  if who then return true end
  return nil
end

function L.LoadedNow(name)
  local f = api("C_AddOns", "IsAddOnLoaded")
  if not f then return nil end
  local a, b = call(f, name)
  if bool(b) ~= nil then return b end
  return bool(a)
end

function L.BuildText()
  if not GetBuildInfo then return nil, nil end
  local v, b, _, toc = call(GetBuildInfo)
  v = str(v)
  local bs = str(b) or (num(b) and tostring(num(b)))
  local s = v and (bs and (v .. "." .. bs) or v) or nil
  return L.Clean(s, 40), num(toc)
end

-- A full read or nothing: if any entry cannot be read, the whole scan counts as unreadable (and nothing is concluded).
function L.ReadAddons()
  local count = api("C_AddOns", "GetNumAddOns")
  local info = api("C_AddOns", "GetAddOnInfo")
  if not count or not info then return nil, "no addon API" end
  local n = num(call(count))
  if not n or n < 1 then return nil, "no addon count" end
  if n > L.MAX_ADDONS then return nil, "too many addons" end
  local meta = api("C_AddOns", "GetAddOnMetadata")
  local lodF = api("C_AddOns", "IsAddOnLoadOnDemand")
  local who = UnitName and str(call(UnitName, "player"))
  local list, total, foundSelf = {}, 0, false
  for i = 1, n do
    local ok, name, title, notes, _, reason, security = pcall(info, i)
    if not ok then return nil, "read error" end
    name = str(name)
    if not name or #name > 200 then return nil, "unreadable entry" end
    if name == "Loadward" then foundSelf = true end
    local sec = str(security)
    local blizzard = (sec and sec:find("^SECURE")) or name:find("^Blizzard_")
    if not blizzard then
      local short = L.Utf8Cut(name, L.MAX_NAME)
      local e = {
        t = L.Clean(title, L.MAX_TITLE),
        v = L.Clean(meta and call(meta, name, "Version"), L.MAX_VER),
        on = L.EnabledFor(name, who),
        lod = bool(lodF and call(lodF, name)),
        loaded = L.LoadedNow(name),
        reason = L.Clean(reason, L.MAX_REASON),
        m = L.HasMoneyWord(name, str(title), str(notes)),
      }
      if e.t == short then e.t = nil end
      if not list[short] then total = total + 1 end
      list[short] = e
    end
  end
  if not foundSelf then return nil, "own entry missing" end
  local build, iface = L.BuildText()
  return { at = wallNow(), list = list, count = total, build = build, iface = iface }
end

-- Comparing -----------------------------------------------------------------------------------------------------------------
local function reasonText(r)
  r = str(r)
  if not r then return nil end
  local g = rawget(_G, "ADDON_" .. r)
  return L.Clean(type(g) == "string" and g or r, 60)
end
L.ReasonText = reasonText

-- An addon that should be loading (on for this character, not load-on-demand) but is not, with a reason from the client.
local function failing(e)
  return e.on == true and e.lod ~= true and e.loaded == false and e.reason ~= nil and e.reason ~= "DEMAND_LOADED"
end

-- base: { list = { [name] = { v, on, lod, loaded, t } } }; cur: a scan. Unknown values never make a change.
function L.Diff(base, cur, ignore)
  local rows = {}
  if type(base) ~= "table" or type(cur) ~= "table" or type(base.list) ~= "table" or type(cur.list) ~= "table" then return rows end
  ignore = type(ignore) == "table" and ignore or {}
  for name, e in pairs(cur.list) do
    local b = base.list[name]
    local row
    local verChanged = b and b.v ~= nil and e.v ~= nil and b.v ~= e.v
    if not b then
      if e.on == false then row = { kind = "newoff" }
      else row = { kind = "new" }   -- on, or not known: shown as new (it is new either way)
        if failing(e) then row.note = "does not load: " .. (reasonText(e.reason) or "?") end
      end
    elseif b.on == false and e.on == true then
      row = { kind = "on" }
      if failing(e) then row.note = "does not load: " .. (reasonText(e.reason) or "?") end
    elseif failing(e) and b.loaded == true and b.on == true then
      row = { kind = "fails", note = reasonText(e.reason) }
    elseif b.on == true and e.on == false then
      row = { kind = "off" }
    elseif verChanged and not ignore[name:lower()] then
      row = { kind = "updated" }
    end
    if row then
      row.name, row.title, row.to, row.loaded, row.money = name, e.t or name, e.v, e.loaded, e.m == true
      if b and verChanged then row.from = b.v end
      rows[#rows + 1] = row
    end
  end
  for name, b in pairs(base.list) do
    if not cur.list[name] then
      rows[#rows + 1] = { kind = "removed", name = name, title = b.t or name, from = b.v }
    end
  end
  table.sort(rows, function(a, b)
    if a.kind ~= b.kind then return L.KIND_ORDER[a.kind] < L.KIND_ORDER[b.kind] end
    if a.money ~= b.money then return a.money == true end
    local ta, tb = a.title:lower(), b.title:lower()
    if ta ~= tb then return ta < tb end
    return a.name < b.name
  end)
  return rows
end

function L.ChangeKey(row) return row.kind .. ":" .. row.name .. ":" .. (row.to or "") end

-- A baseline is what you last confirmed: the scan without the per-session fields.
function L.BaselineFrom(scan)
  local list = {}
  for name, e in pairs(scan.list) do
    list[name] = { v = e.v, on = e.on, lod = e.lod or nil, loaded = e.loaded, t = e.t }
  end
  return { at = scan.at, list = list, build = scan.build, iface = scan.iface, seen = {} }
end

-- One line per row, plain text (for chat, the copy box and history).
function L.RowText(row, plain)
  local s = L.KIND_LABEL[row.kind] .. ": " .. row.title
  if row.title ~= row.name then s = s .. " (" .. row.name .. ")" end
  if row.kind == "updated" or (row.from and row.to and row.from ~= row.to) then
    s = s .. " " .. (row.from or "?") .. " -> " .. (row.to or "?")
  elseif row.kind == "removed" then
    if row.from then s = s .. " " .. row.from end
  elseif row.to then
    s = s .. " " .. row.to
  end
  if row.kind == "on" then s = s .. ", was off on this character" end
  if row.note then s = s .. " (" .. row.note .. ")" end
  if not plain and row.money and L.RISK[row.kind] then s = s .. " [may buy, sell or send]" end
  return s
end

-- After a scan ----------------------------------------------------------------------------------------------------------------
local function addHistory(at, key, row)
  local h = db.history
  h[#h + 1] = { at = at, c = key, k = row.kind, n = row.name, t = row.title ~= row.name and row.title or nil, f = row.from, to = row.to }
  while #h > L.MAX_HISTORY do table.remove(h, 1) end
end

function L.ClientChanged(base, scan)
  if type(base) ~= "table" or type(scan) ~= "table" then return nil end
  if base.build and scan.build and base.build ~= scan.build then return base.build, scan.build end
  if not base.build and not scan.build and base.iface and scan.iface and base.iface ~= scan.iface then
    return tostring(base.iface), tostring(scan.iface)
  end
end

-- Reads the list and compares it with this character's baseline. Never changes the baseline from a failed read.
function L.Scan()
  if not db or not session.key then return false end
  if inCombat() then session.pending = true; return false end
  session.pending = false
  local scan, why = L.ReadAddons()
  session.scanWhy = why
  if not scan then session.scan, session.rows = nil, nil; L.Changed("scan"); return false end
  session.scan = scan
  local base = db.chars[session.key]
  if not base then
    -- the first time on this character: this list becomes the baseline, nothing is reported
    db.chars[session.key] = L.BaselineFrom(scan)
    session.firstRun = true
    session.rows = {}
    L.TrimChars()
  else
    session.firstRun = false
    session.rows = L.Diff(base, scan, db.ignore)
    base.seen = type(base.seen) == "table" and base.seen or {}
    local n = 0
    for _ in pairs(base.seen) do n = n + 1 end
    for _, row in ipairs(session.rows) do
      local k = L.ChangeKey(row)
      if not base.seen[k] then
        -- recorded once it is stamped: with a full stamp list it would be recorded again at every login
        if n < L.MAX_SEEN then base.seen[k] = scan.at; n = n + 1; addHistory(scan.at, session.key, row) end
      elseif base.seen[k] > scan.at then
        base.seen[k] = scan.at   -- a stamp from the future (clock skew) would keep the 7-day reminder going
      end
      row.first = base.seen[k] or scan.at
    end
    base.last = scan.at
  end
  session.base = db.chars[session.key]
  L.Changed("scan")
  return true
end

-- Confirms the current list: it becomes the new baseline and the reminders stop.
function L.MarkSeen()
  if not db or not session.key then return false, "not ready" end
  local scan = session.scan
  if not scan then return false, "the addon list could not be read this session, so nothing was changed" end
  db.chars[session.key] = L.BaselineFrom(scan)
  db.chars[session.key].at = wallNow()
  session.base = db.chars[session.key]
  session.rows = {}
  session.firstRun = false
  L.Changed("seen")
  return true
end

function L.Rows() return session.rows end

-- Rows for the reminder next to the auction house, vendor and mailbox: loaded addons that are on, new or updated and
-- were first noticed recently. Addons whose name or notes suggest money come first.
function L.PanelRows(now)
  now = num(now) or wallNow()
  local out = {}
  for _, row in ipairs(session.rows or {}) do
    if L.RISK[row.kind] and row.loaded == true and (now - (num(row.first) or now)) <= L.FRESH then out[#out + 1] = row end
  end
  table.sort(out, function(a, b)
    if a.money ~= b.money then return a.money == true end
    if a.kind ~= b.kind then return L.KIND_ORDER[a.kind] < L.KIND_ORDER[b.kind] end
    return a.title:lower() < b.title:lower()
  end)
  return out
end

function L.CountByKind(rows)
  local c = {}
  for _, r in ipairs(rows or {}) do c[r.kind] = (c[r.kind] or 0) + 1 end
  return c
end

function L.SummaryLine(rows)
  rows = rows or session.rows
  if not session.scan then
    return "the addon list could not be read this session" .. (session.scanWhy and (" (" .. session.scanWhy .. ")") or "") .. "."
  end
  if session.firstRun then
    return "watching from now on: this list is the starting point for " .. (L.ShortName(session.key)) .. "."
  end
  local base = session.base
  local since = base and (dateText(base.at) .. ", " .. L.Age(base.at)) or "?"
  if not rows or #rows == 0 then return "no addon changes since " .. since .. " on this character." end
  local c = L.CountByKind(rows)
  local parts = {}
  for _, k in ipairs(L.KINDS) do
    if c[k] then
      -- "2 no longer load", not "2 no longer loads"
      local label = (k == "fails" and c[k] ~= 1) and "no longer load" or L.KIND_LABEL[k]:lower()
      parts[#parts + 1] = c[k] .. " " .. label
    end
  end
  return plural(#rows, "addon") .. " changed since " .. since .. " on this character: " .. table.concat(parts, ", ") .. "."
end

-- Plain text for a bug report or a ticket.
function L.CopyText()
  local out = { "Addon changes (Loadward " .. L.VERSION .. ")" }
  out[#out + 1] = L.SummaryLine()
  local base, scan = session.base, session.scan
  local from, to = L.ClientChanged(base, scan)
  if from then out[#out + 1] = "Game client: " .. from .. " -> " .. to end
  for _, row in ipairs(session.rows or {}) do
    out[#out + 1] = "- " .. L.RowText(row, true) .. (row.first and (", noticed " .. dateText(row.first)) or "")
  end
  if scan then out[#out + 1] = plural(scan.count, "addon") .. " installed" .. (scan.build and (", client " .. scan.build) or "") .. "." end
  -- folder names are not cleaned (and saved names come back as they were): a "|" left anywhere is escaped
  return (table.concat(out, "\n"):gsub("|", "||"))
end

function L.HistoryLines(max)
  local out = {}
  local h = db and db.history or {}
  for i = #h, 1, -1 do
    local e = h[i]
    local row = { kind = e.k, name = e.n, title = e.t or e.n, from = e.f, to = e.to }
    out[#out + 1] = dateText(e.at) .. "  " .. L.ShortName(e.c) .. "  " .. L.RowText(row, true)
    if max and #out >= max then break end
  end
  return out
end

-- Changes -------------------------------------------------------------------------------------------------------------------
local listeners = {}
function L.OnChange(fn) listeners[#listeners + 1] = fn end
function L.Changed(what)
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn, what)
    if not ok and L.debug then say("error: " .. tostring(err)) end
  end
end

-- Saved variables -------------------------------------------------------------------------------------------------------------
L.DEFAULTS = { auto = true, note = false }

local function goodTime(t)
  t = num(t)
  if t and t > 1000000000 and t < 4000000000 then return math.floor(t) end
end
local function cleanEntry(e)
  if type(e) ~= "table" then return nil end
  local on, loaded = bool(e.on), bool(e.loaded)
  return { v = L.Clean(e.v, L.MAX_VER), on = on, lod = e.lod == true or nil, loaded = loaded, t = L.Clean(e.t, L.MAX_TITLE) }
end
local function cleanChar(v)
  if type(v) ~= "table" or type(v.list) ~= "table" then return nil end
  local c = { at = goodTime(v.at), last = goodTime(v.last), build = L.Clean(v.build, 40), iface = num(v.iface), list = {}, seen = {} }
  if not c.at then return nil end
  local n = 0
  local names = {}
  for name in pairs(v.list) do if type(name) == "string" and name ~= "" and #name <= L.MAX_NAME then names[#names + 1] = name end end
  table.sort(names)
  for _, name in ipairs(names) do
    if n >= L.MAX_KEEP then break end
    local e = cleanEntry(v.list[name])
    if e then c.list[name] = e; n = n + 1 end
  end
  if type(v.seen) == "table" then
    local m = 0
    for k, t in pairs(v.seen) do
      if m >= L.MAX_SEEN then break end
      if type(k) == "string" and #k <= 200 and goodTime(t) then c.seen[k] = goodTime(t); m = m + 1 end
    end
  end
  return c
end

function L.TrimChars()
  local keys = {}
  for k, v in pairs(db.chars) do keys[#keys + 1] = { k = k, t = v.last or v.at or 0 } end
  if #keys <= L.MAX_CHARS then return end
  table.sort(keys, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.k < b.k end)
  for i = L.MAX_CHARS + 1, #keys do
    if keys[i].k ~= session.key then db.chars[keys[i].k] = nil end
  end
end

-- Builds fresh tables from whatever was saved: unknown fields are dropped, sizes are capped.
function L.Init()
  local token = (num(session.noteToken) or 0) + 1   -- a timer from before stays stale
  for k in pairs(session) do session[k] = nil end
  session.combat, session.firstRun, session.pending, session.noteToken = false, false, false, token
  session.panelClosed, session.open = false, {}
  local old = type(LoadwardDB) == "table" and LoadwardDB or {}
  local fresh = { opts = {}, chars = {}, history = {}, ignore = {} }
  local o = type(old.opts) == "table" and old.opts or {}
  for k, v in pairs(L.DEFAULTS) do
    if type(o[k]) == "boolean" then fresh.opts[k] = o[k] else fresh.opts[k] = v end
  end
  if type(old.chars) == "table" then
    for k, v in pairs(old.chars) do
      if type(k) == "string" and k ~= "" and #k <= 80 then
        local c = cleanChar(v)
        if c then fresh.chars[k] = c end
      end
    end
  end
  if type(old.history) == "table" then
    local start = math.max(1, #old.history - L.MAX_HISTORY + 1)
    for i = start, #old.history do
      local e = old.history[i]
      if type(e) == "table" and L.KIND_ORDER[e.k] and goodTime(e.at) and type(e.n) == "string" and type(e.c) == "string" then
        fresh.history[#fresh.history + 1] = { at = goodTime(e.at), c = L.Utf8Cut(e.c, 80), k = e.k, n = L.Utf8Cut(e.n, L.MAX_NAME),
          t = L.Clean(e.t, L.MAX_TITLE), f = L.Clean(e.f, L.MAX_VER), to = L.Clean(e.to, L.MAX_VER) }
      end
    end
  end
  if type(old.ignore) == "table" then
    local n = 0
    for k, v in pairs(old.ignore) do
      if n >= L.MAX_IGNORE then break end
      if type(k) == "string" and v == true and #k <= L.MAX_NAME then fresh.ignore[k:lower()] = true; n = n + 1 end
    end
  end
  LoadwardDB = fresh
  db = fresh
  local oldMe = type(LoadwardCharDB) == "table" and LoadwardCharDB or {}
  LoadwardCharDB = { paused = oldMe.paused == true or nil }
  me = LoadwardCharDB
  L.db, L.me = db, me
  -- the character list is trimmed at login, once the current character is known (it is always kept)
end

function L.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.noteToken = session.noteToken + 1
    say("paused on this character: no reminders and no notes. /ldw on to resume.")
  else
    say("on.")
  end
  L.Changed("paused")
end

function L.OnCombat(on)
  session.combat = on
  if not on and session.pending then L.Scan() end
  L.Changed("combat")
end

-- The optional note in chat, a little after login (off by default: a quiet login).
function L.ScheduleNote()
  session.noteToken = session.noteToken + 1
  local token = session.noteToken
  if not db.opts.note then return false end
  after(L.QUIET, function()
    if token ~= session.noteToken then return end
    L.SayNote()
  end)
  return true
end

function L.SayNote()
  if not db or not db.opts.note or L.Paused() or inCombat() then return false end
  local rows = session.rows
  if not session.scan or not rows or #rows == 0 then return false end
  local c = L.CountByKind(rows)
  local extra = c.on and (" (" .. c.on .. " turned on)") or ""
  say(plural(#rows, "addon") .. " changed since your last check on this character" .. extra .. ". /ldw to see.")
  return true
end

-- Service windows --------------------------------------------------------------------------------------------------------------
L.SERVICE = { AUCTION_HOUSE_SHOW = "auction", AUCTION_HOUSE_CLOSED = "auction", MERCHANT_SHOW = "merchant",
  MERCHANT_CLOSED = "merchant", MAIL_SHOW = "mail", MAIL_CLOSED = "mail" }

function L.OpenService()
  for _, w in ipairs({ "auction", "merchant", "mail" }) do if session.open[w] then return w end end
end

function L.OnService(what, isOpen)
  local was = session.open[what] == true
  session.open[what] = isOpen and true or nil
  if was == (isOpen and true or false) then return end
  L.Changed(isOpen and "serviceOpen" or "serviceClosed")
end

-- Ignore list: version updates of these addons are not reported (turning on, new and the rest still are).
function L.FindName(arg)
  arg = (str(arg) or ""):lower()
  if arg == "" then return nil end
  local lists = { session.scan and session.scan.list, session.base and session.base.list }
  for _, list in ipairs(lists) do
    if list then
      for name, e in pairs(list) do if name:lower() == arg then return name end end
      for name, e in pairs(list) do if e.t and e.t:lower() == arg then return name end end
    end
  end
  for _, list in ipairs(lists) do
    if list then
      local hit
      for name in pairs(list) do if name:lower():sub(1, #arg) == arg then if hit then return nil, "ambiguous" end; hit = name end end
      if hit then return hit end
    end
  end
end

function L.ToggleIgnore(arg)
  local name, why = L.FindName(arg)
  if not name then
    local key = (str(arg) or ""):lower()
    if key ~= "" and db.ignore[key] then db.ignore[key] = nil; return key, false end
    return nil, why or "unknown"
  end
  local key = name:lower()
  if db.ignore[key] then db.ignore[key] = nil; return name, false end
  local n = 0
  for _ in pairs(db.ignore) do n = n + 1 end
  if n >= L.MAX_IGNORE then return nil, "full" end
  db.ignore[key] = true
  return name, true
end

-- Slash ------------------------------------------------------------------------------------------------------------------------
L.HELP = {
  "/ldw - the window: addons changed since your last check on this character",
  "/ldw list - the same in chat   /ldw seen - confirm the current list (reminders stop)",
  "/ldw history - recent changes on all characters   /ldw copy - the list as text for a bug report",
  "/ldw auto on|off - the reminder at the auction house, vendor and mailbox",
  "/ldw note on|off - one line in chat a little after login when something changed (off by default)",
  "/ldw ignore <addon> - stop reporting version updates of an addon (again to undo)",
  "/ldw forget <character> (asks to confirm)   /ldw status   /ldw test - a sample",
  "/ldw off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function L.StatusLine()
  local parts = { "v" .. L.VERSION, L.Paused() and "paused on this character" or "on" }
  local scan = session.scan
  parts[#parts + 1] = scan and (plural(scan.count, "addon") .. " read") or "addon list not read"
  if session.base then parts[#parts + 1] = "checked " .. dateText(session.base.at) end
  parts[#parts + 1] = "reminder " .. (db.opts.auto and "on" or "off")
  parts[#parts + 1] = "login note " .. (db.opts.note and "on" or "off")
  local n = 0
  for _ in pairs(db.ignore) do n = n + 1 end
  if n > 0 then parts[#parts + 1] = plural(n, "ignored addon") end
  return table.concat(parts, ", ")
end

function L.SampleLines()
  local rows = {
    { kind = "on", name = "TradeSkillMaster", title = "TradeSkillMaster", to = "4.14.5", money = true },
    { kind = "updated", name = "Questie", title = "Questie", from = "11.2.0", to = "11.3.1" },
    { kind = "fails", name = "OldBars", title = "Old Bars", note = "Out of date" },
  }
  local out = { "3 addons changed since 2026-12-01, 8 days ago on this character: 1 turned on, 1 no longer loads, 1 updated." }
  for _, r in ipairs(rows) do out[#out + 1] = "  " .. L.RowText(r) end
  return out
end

function L.ChatList()
  say(L.SummaryLine())
  local from, to = L.ClientChanged(session.base, session.scan)
  if from then say("  game client: " .. from .. " -> " .. to) end
  for i, row in ipairs(session.rows or {}) do
    if i > 15 then say("  ... and " .. (#session.rows - 15) .. " more: /ldw"); break end
    say("  " .. L.RowText(row))
  end
  if L.AnyHint and L.AnyHint(session.rows) then say("  " .. L.HINT_NOTE) end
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
    say("sample (nothing is read or stored):")
    for _, l in ipairs(L.SampleLines()) do say(l) end
  elseif L.Paused() then say("paused - /ldw on to resume")
  elseif cmd == "" or cmd == "show" then
    if L.Toggle then L.Toggle() else L.ChatList() end
  elseif cmd == "list" then L.ChatList()
  elseif cmd == "seen" then
    local ok, why = L.MarkSeen()
    say(ok and "done: this list is the new starting point for this character." or ("not done: " .. tostring(why) .. "."))
  elseif cmd == "copy" then
    if L.ShowCopy and not inCombat() then L.ShowCopy() else say("after combat.") end
  elseif cmd == "history" then
    local lines = L.HistoryLines(10)
    if #lines == 0 then say("no changes recorded yet.") end
    for _, l in ipairs(lines) do say("  " .. l) end
  elseif cmd == "auto" or cmd == "note" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say((cmd == "auto" and "reminder at the auction house, vendor and mailbox" or "login note") .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "note" and not db.opts.note then session.noteToken = session.noteToken + 1 end
    L.Changed("opts")
  elseif cmd == "ignore" then
    if arg == "" then
      local names = {}
      for k in pairs(db.ignore) do names[#names + 1] = k end
      table.sort(names)
      say(#names == 0 and "usage: /ldw ignore <addon>" or ("updates not reported for: " .. table.concat(names, ", ")))
      return
    end
    local name, state = L.ToggleIgnore(arg)
    if not name then
      say(state == "ambiguous" and ("more than one addon starts with " .. arg .. ": type more of the name.")
        or state == "full" and "the ignore list is full." or ("no addon called " .. arg .. "."))
    else
      say(state and ("version updates of " .. name .. " are no longer reported (turning on and the rest still are).")
        or ("version updates of " .. name .. " are reported again."))
      if session.base and session.scan then session.rows = L.Diff(session.base, session.scan, db.ignore); L.RestampRows() end
      L.Changed("data")
    end
  elseif cmd == "forget" then
    if arg == "" then say("usage: /ldw forget <character>"); return end
    local target
    local confirm = larg:match("^(.-)%s+confirm$")
    local who = confirm or larg
    for key in pairs(db.chars) do
      if key:lower() == who or L.ShortName(key):lower() == who then target = key end
    end
    local now = wallNow()
    if not target then say("no character called " .. who .. ".")
    elseif target == session.key then say("that is the character you are playing; /ldw seen starts it over.")
    elseif not confirm then
      session.forgetKey, session.forgetAt = target, now
      say("this deletes the addon list kept for " .. target .. ". Type /ldw forget " .. who .. " confirm within a minute to do it.")
    elseif session.forgetKey == target and now >= (session.forgetAt or 0) and now - (session.forgetAt or 0) <= 60 then
      session.forgetKey, session.forgetAt = nil, nil
      db.chars[target] = nil; say(target .. " forgotten."); L.Changed("data")
    else say("type /ldw forget " .. who .. " first.") end
  else
    for _, l in ipairs(L.HELP) do say(l) end
  end
end

-- After the rows were rebuilt (ignore list changed): first-noticed times come from the stamps.
function L.RestampRows()
  local seen = session.base and session.base.seen or {}
  for _, row in ipairs(session.rows or {}) do row.first = seen[L.ChangeKey(row)] or (session.scan and session.scan.at) end
end

-- "/ldw" only if no other addon uses it; "/loadward" always.
function L.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "LOADWARD" then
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
  SLASH_LOADWARD1 = "/loadward"
  if claim and SLASH_LOADWARD2 == nil and not L.SlashTaken("/ldw") then SLASH_LOADWARD2 = "/ldw" end
  SlashCmdList.LOADWARD = L.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
L.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "AUCTION_HOUSE_SHOW",
  "AUCTION_HOUSE_CLOSED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function L.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or type(name) ~= "string" then return end
    if name == "Loadward" then
      L.Init()
      L.RegisterSlash()
      if L.InitUI then L.InitUI() end
      return
    end
    -- a load-on-demand addon loaded later this session: it is loaded now
    local scan = session.scan
    local e = scan and scan.list[name]
    if e and e.loaded ~= true then
      e.loaded = true
      for _, row in ipairs(session.rows or {}) do if row.name == name then row.loaded = true end end
      L.Changed("loaded")
    end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true; L.Changed("combat"); return end
  if event == "PLAYER_REGEN_ENABLED" then L.OnCombat(false); return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and InCombatLockdown()) and true or false
    session.key = L.CharKey()
    L.RegisterSlash(true)   -- every addon is loaded now: claim /ldw if it is still free
    L.Scan()                -- reading the list says nothing in chat: a quiet login
    if session.key then L.TrimChars() end
    L.ScheduleNote()
    return
  end
  local what = L.SERVICE[event]
  if what then L.OnService(what, event:find("SHOW", 1, true) ~= nil) end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(L.OnEvent, ...)
  if not ok and L.debug then say("error: " .. tostring(err)) end
end)
