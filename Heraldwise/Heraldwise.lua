-- Heraldwise: world buffs now land only in capital cities. When is the next one, and do you have yours?
-- The December 9, 2026 hotfix moved Warchief's Blessing, Might of Stormwind and Rallying Cry of the Dragonslayer to all six
-- capital cities and took them out of Durotar, the Barrens, Elwynn, Westfall and Redridge. Onyxia's Lair opened the same
-- night, so the first Heads of Onyxia are being turned in now. A buff reaches only the players who stand in a capital when
-- the heralds call it, and in Forever every world buff is lost on death and does nothing inside a raid.
-- Heraldwise:
-- * shows the world buffs you have, with the time left and what will take them away (death, a raid);
-- * notices when a head lands in your bags and tells you where it goes; one click tells your guild when you will hand it in;
-- * shows the turn-ins your guild and group announced, with a countdown, and reminds you to be in a capital in time;
-- * remembers every drop you saw yourself (from the buff on you, not from chat text) and, if you opt in, shares them;
-- * notes when a world buff was lost on death or by entering a raid.
-- Read-only: no hooks, no chat filters, no cursor, no protected calls, no combat log. Chat lines go out only on a click.
-- Incoming addon messages are checked against your guild or group roster, throttled per sender and bounded.
Heraldwise = {}
local H = Heraldwise
H.VERSION = "0.1.1"
H.PREFIX = "HERALDW"
H.QUIET = 10              -- seconds after login or /reload before anything is said on its own
H.FRESH = 120             -- a city buff with at most this much of its duration gone is a drop you were there for
H.MAX_DROPS = 200         -- drop log rows kept (account-wide)
H.MAX_ANN = 30            -- announced turn-ins kept
H.MAX_LOSSES = 40         -- lost-buff notes per character
H.MAX_CHARS = 60
H.ANN_AHEAD = 3600        -- an announcement further out than this is not believed
H.ANN_LATE = 60           -- ... or further in the past than this
H.CLOCK_SLACK = 60        -- server clocks seen by two clients can differ by a second or two
H.ANN_KEEP = 900          -- an announcement is shown this long after its time (the turn-in can run late)
H.SAME_ANN = 120          -- announcements for the same buff and city this close together are one
H.SAME_DROP = 300         -- drops of the same buff in the same city this close together are one
H.HEARD_GAP = 5           -- one message per sender per this many seconds
H.SHARE_GAP = 600         -- your own drop is shared at most once per buff per this many seconds
H.ALERTS = { 300, 60 }    -- reminders before an announced turn-in
H.LEAVE_WINDOW = 300      -- leaving a capital this close to an announced turn-in gets a note
H.YELL_GAP = 60
H.MAX_MSG = 120
H.MAX_TEXT = 60
H.LEVEL_CAP = 60          -- Forever's cap, even when the client says 80

-- World buffs (sources: Blizzard hotfix notes Dec 3 and Dec 9, 2026; ConquestCapped and Method.gg Forever world buff
-- guides). Spell IDs as linked by those guides; the client's own spell names for them are learned at login, so other
-- languages match too. "city" buffs come from a head turn-in and are what the drop features are about.
H.BUFFS = {
  rally = { name = "Rallying Cry of the Dragonslayer", short = "Rallying Cry", ids = { 22888 }, kind = "city", dur = 7200, order = 1 },
  warchief = { name = "Warchief's Blessing", short = "Warchief's Blessing", ids = { 16609, 355366 }, kind = "city", dur = 3600,
    faction = "Horde", order = 2 },
  stormwind = { name = "Might of Stormwind", short = "Might of Stormwind", ids = { 1304678, 460940 }, kind = "city", dur = 3600,
    faction = "Alliance", order = 3 },
  fengus = { name = "Fengus' Ferocity", short = "Fengus' Ferocity", ids = { 22817 }, kind = "place", dur = 7200, where = "Dire Maul tribute", order = 4 },
  moldar = { name = "Mol'dar's Moxie", short = "Mol'dar's Moxie", ids = { 22818 }, kind = "place", dur = 7200, where = "Dire Maul tribute", order = 5 },
  slipkik = { name = "Slip'kik's Savvy", short = "Slip'kik's Savvy", ids = { 22820 }, kind = "place", dur = 7200, where = "Dire Maul tribute", order = 6 },
  songflower = { name = "Songflower Serenade", short = "Songflower", ids = { 15366 }, kind = "place", dur = 3600, where = "Felwood", order = 7 },
  sayge = { name = "Sayge's Dark Fortune", short = "Sayge's Fortune", ids = { 23768, 23737, 23767, 23735, 23736, 23766, 23738, 23769 },
    kind = "place", dur = 7200, where = "Darkmoon Faire", prefix = true, order = 8 },
}
H.CITY_BUFFS = { "rally", "warchief", "stormwind" }

-- Heads: who takes them and which buff follows (same sources). Item IDs as linked; the name is a fallback for a head
-- with another ID, matched on your own faction only.
H.HEADS = {
  { key = "ony_h", ids = { 18422 }, name = "Head of Onyxia", buff = "rally", faction = "Horde", npc = "Thrall", city = "orgrimmar",
    quest = "Victory for the Horde" },
  { key = "ony_a", ids = { 18423 }, name = "Head of Onyxia", buff = "rally", faction = "Alliance", npc = "Highlord Bolvar Fordragon",
    city = "stormwind", quest = "Victory for the Alliance" },
  { key = "rend_h", ids = { 12630 }, name = "Head of Rend Blackhand", buff = "warchief", faction = "Horde", npc = "Thrall",
    city = "orgrimmar", quest = "For The Horde!" },
  { key = "rend_a", ids = { 227911 }, name = "Head of Rend Blackhand", buff = "stormwind", faction = "Alliance",
    npc = "Master Mathias Shaw", city = "stormwind", quest = "End of the Dark Horde" },
}

-- The six capitals (Dec 9 hotfix). Map IDs: the classic-era uiMapIDs first, the modern ones after; the English zone name
-- is the last fallback.
H.CITIES = {
  orgrimmar = { name = "Orgrimmar", faction = "Horde", maps = { 1454, 85 } },
  undercity = { name = "Undercity", faction = "Horde", maps = { 1458, 90, 998 } },
  thunderbluff = { name = "Thunder Bluff", faction = "Horde", maps = { 1456, 88 } },
  stormwind = { name = "Stormwind City", faction = "Alliance", maps = { 1453, 84 } },
  ironforge = { name = "Ironforge", faction = "Alliance", maps = { 1455, 87 } },
  darnassus = { name = "Darnassus", faction = "Alliance", maps = { 1457, 89 } },
}
H.CITY_ORDER = { "orgrimmar", "undercity", "thunderbluff", "stormwind", "ironforge", "darnassus" }

-- NPCs that call a head turn-in: the Stormwind Crier and Major Mattingly (Dec 3 hotfix) and the Alliance turn-in NPCs
-- named by the guides. No sourced Horde herald name, so none is listed. English names only: on other clients this hint
-- simply never fires.
H.HERALDS = { ["Stormwind Crier"] = true, ["Major Mattingly"] = true, ["Highlord Bolvar Fordragon"] = true,
  ["Master Mathias Shaw"] = true }

H.HEARTH_SPELLS = { [8690] = true }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
H.isSecret, H.str, H.num, H.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
H.call = call
local function global(name) local g = rawget(_G, name); if type(g) == "function" then return g end end
-- Modern namespace first, the classic global as a fallback.
local function api(ns, name)
  local t = rawget(_G, ns)
  if type(t) == "table" and not isSecret(t) and type(t[name]) == "function" then return t[name], true end
  return global(name), false
end
H.api, H.global = api, global

local db, me
local session = { combat = false, quietUntil = 0, key = nil, token = 0, heard = {}, heardN = 0, buffs = nil, scanned = false,
  wake = 0, alerted = {}, lastYell = 0, lastLeave = 0, lastShare = {}, heads = nil, headsKnown = false,
  dead = false, listeners = {}, names = {} }
H.session = session

local function wallNow() return num(call(global("GetServerTime"))) or num(call(rawget(_G, "time"))) or 0 end
H.Now = wallNow
local function clock() return num(call(global("GetTime"))) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd8b060Heraldwise:|r " .. msg) end end
H.say = say
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
H.plural = plural
function H.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return call(global("InCombatLockdown")) == true
end
H.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(math.max(0, sec), fn) end end

-- Change listeners (the UI subscribes)
function H.OnChange(fn) session.listeners[#session.listeners + 1] = fn end
function H.Changed(what)
  for _, fn in ipairs(session.listeners) do
    local ok, err = pcall(fn, what)
    if not ok and H.debug then say("error: " .. tostring(err)) end
  end
end

-- Text ------------------------------------------------------------------------------------------------------------------------
function H.Utf8Cut(s, n)
  if #s <= n then return s end
  local cut = n
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  return s:sub(1, cut)
end
-- Display text from the server, other players or saved data: codes removed, "|" dropped, cut without splitting UTF-8.
function H.Clean(s, n)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  s = s:gsub("[%c]", " "):gsub("|", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s%s+", " ")
  if s == "" then return nil end
  return H.Utf8Cut(s, n or H.MAX_TEXT)
end
-- "12 min", "1 h 05 min", "under a minute": rounded down, so the time left is never overstated
function H.Mins(secs)
  secs = num(secs)
  if not secs then return "?" end
  if secs < 60 then return "under a minute" end
  local m = math.floor(secs / 60)
  if m < 60 then return m .. " min" end
  return string.format("%d h %02d min", math.floor(m / 60), m % 60)
end
function H.Clock(secs)
  secs = num(secs)
  if not secs then return "?" end
  if secs < 0 then secs = 0 end
  secs = math.floor(secs)
  local h, m, s = math.floor(secs / 3600), math.floor(secs % 3600 / 60), secs % 60
  if h > 0 then return string.format("%d:%02d:%02d", h, m, s) end
  return string.format("%d:%02d", m, s)
end
-- "5 min ago", "2 h 10 min ago", "just now"
function H.Ago(secs)
  secs = num(secs)
  if not secs or secs < 0 then return "?" end
  if secs < 60 then return "just now" end
  return H.Mins(secs) .. " ago"
end

-- Names --------------------------------------------------------------------------------------------------------------------------
-- "Name-Realm" with the realm's spaces removed; nil when unreadable. A missing realm is your own.
function H.Norm(name, realm)
  name = str(name)
  if not name then return nil end
  if name:find("-", 1, true) then
    local n, r = name:match("^([^%-]+)%-(.+)$")
    if not n then return nil end
    name, realm = n, r
  end
  realm = str(realm) or str(call(global("GetNormalizedRealmName"))) or str(call(global("GetRealmName")))
  realm = realm and realm:gsub("%s", "") or nil
  if not realm or realm == "" then return name end
  return name .. "-" .. realm
end
function H.Same(a, b) return type(a) == "string" and type(b) == "string" and a:lower() == b:lower() end
function H.Short(full) return (str(full) or "?"):match("^([^%-]+)") or "?" end
function H.CharKey() return session.key end

-- Catalog lookups ----------------------------------------------------------------------------------------------------------------
local idToBuff, nameToBuff = {}, {}
function H.BuildCatalog()
  idToBuff, nameToBuff = {}, {}
  for key, b in pairs(H.BUFFS) do
    for _, id in ipairs(b.ids) do idToBuff[id] = key end
    nameToBuff[b.name:lower()] = key
  end
  -- the client's own names for the known IDs (other languages), and IDs learned on earlier sessions
  local getName = api("C_Spell", "GetSpellName")
  local legacy = global("GetSpellInfo")
  for key, b in pairs(H.BUFFS) do
    for _, id in ipairs(b.ids) do
      local n = str(getName and call(getName, id)) or str(legacy and call(legacy, id))
      if n and not b.prefix then nameToBuff[n:lower()] = key end
    end
  end
  if db and type(db.learned) == "table" then
    for id, key in pairs(db.learned) do if H.BUFFS[key] then idToBuff[id] = key end end
  end
end
-- Which world buff is this aura? nil when it is none (or unreadable).
function H.BuffKey(spellId, name)
  local id = num(spellId)
  if id and idToBuff[id] then return idToBuff[id] end
  name = str(name)
  if not name then return nil end
  local low = name:lower()
  if nameToBuff[low] then return nameToBuff[low] end
  if low:find("^sayge's dark fortune") then return "sayge" end
  return nil
end
function H.BuffName(key) local b = H.BUFFS[key]; return b and b.name or "?" end
function H.BuffShort(key) local b = H.BUFFS[key]; return b and b.short or "?" end
function H.CityName(key) local c = H.CITIES[key]; return c and c.name or "a capital city" end
function H.IsCityBuff(key) local b = H.BUFFS[key]; return b ~= nil and b.kind == "city" end

-- Faction and place -------------------------------------------------------------------------------------------------------------
function H.Faction()
  local f = str(call(global("UnitFactionGroup"), "player"))
  if f == "Horde" or f == "Alliance" then return f end
  return nil
end
-- Is this city buff one your faction can get? true / false / nil (faction unknown).
function H.ForMyFaction(key)
  local b = H.BUFFS[key]
  if not b then return false end
  if not b.faction then return true end
  local f = H.Faction()
  if not f then return nil end
  return b.faction == f
end
-- Which capital are you in? key, or false (somewhere else), or nil (could not tell).
function H.CurrentCity()
  local getMap = api("C_Map", "GetBestMapForUnit")
  local map = num(getMap and call(getMap, "player"))
  if map then
    for _, key in ipairs(H.CITY_ORDER) do
      for _, id in ipairs(H.CITIES[key].maps) do if id == map then return key end end
    end
  end
  local zone = str(call(global("GetRealZoneText"))) or str(call(global("GetZoneText")))
  if zone then
    for _, key in ipairs(H.CITY_ORDER) do if H.CITIES[key].name == zone then return key end end
    -- an English-named zone that is not a capital; on other clients the name proves nothing, and a map ID that is not
    -- on the list proves nothing either (a city sub-map such as Orgrimmar's Cleft of Shadow, or another client's IDs)
    if session.englishZones then return false end
    return nil
  end
  return nil
end
function H.ZoneText() return H.Clean(call(global("GetRealZoneText")) or call(global("GetZoneText")), 40) end

-- Saved variables -------------------------------------------------------------------------------------------------------------
H.DEFAULTS = { alerts = true, sound = false, bar = true, yell = true, notes = true, leave = true }
local function cleanKey(k, set) if type(k) == "string" and set[k] then return k end end
-- One drop or announcement row from saved data, or nil.
local function cleanDrop(d)
  if type(d) ~= "table" then return nil end
  local buff = cleanKey(d.buff, H.BUFFS)
  local at = num(d.at)
  if not buff or not H.IsCityBuff(buff) or not at or at <= 0 then return nil end
  local out = { buff = buff, at = math.floor(at), city = cleanKey(d.city, H.CITIES), src = (d.src == "guild" or d.src == "group") and d.src or "you",
    faction = (d.faction == "Horde" or d.faction == "Alliance") and d.faction or nil, n = math.max(1, math.min(40, math.floor(num(d.n) or 1))) }
  return out
end
local function cleanAnn(a)
  if type(a) ~= "table" then return nil end
  local buff = cleanKey(a.buff, H.BUFFS)
  local at = num(a.at)
  if not buff or not H.IsCityBuff(buff) or not at or at <= 0 then return nil end
  local out = { buff = buff, at = math.floor(at), city = cleanKey(a.city, H.CITIES), mine = a.mine == true, from = {},
    dropped = a.dropped == true, faction = (a.faction == "Horde" or a.faction == "Alliance") and a.faction or nil }
  if type(a.from) == "table" then
    local n = 0
    for full, ch in pairs(a.from) do
      if n >= 40 then break end
      local key = H.Clean(full, 60)
      if key and (ch == "GUILD" or ch == "GROUP") then out.from[key] = ch; n = n + 1 end
    end
  end
  if not out.mine and next(out.from) == nil then return nil end
  return out
end
local function cleanLoss(l)
  if type(l) ~= "table" then return nil end
  local buff = cleanKey(l.buff, H.BUFFS)
  local at = num(l.at)
  if not buff or not at or at <= 0 then return nil end
  local why = (l.why == "death" or l.why == "raid") and l.why or nil
  if not why then return nil end
  return { buff = buff, at = math.floor(at), why = why, left = num(l.left) and math.max(0, math.floor(l.left)) or nil,
    place = H.Clean(l.place, 40) }
end
local POINTS = { TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, CENTER = true, TOPLEFT = true, TOPRIGHT = true,
  BOTTOMLEFT = true, BOTTOMRIGHT = true }
-- Builds fresh tables from whatever was saved; anything malformed is dropped; lists are capped (newest kept).
function H.Sanitize(raw, rawChar)
  local out = { opts = {}, drops = {}, ann = {}, learned = {}, chars = {} }
  raw = type(raw) == "table" and raw or {}
  local opts = type(raw.opts) == "table" and raw.opts or {}
  for k, v in pairs(H.DEFAULTS) do
    if type(opts[k]) == "boolean" then out.opts[k] = opts[k] else out.opts[k] = v end
  end
  if type(raw.drops) == "table" then
    for _, d in ipairs(raw.drops) do local c = cleanDrop(d); if c then out.drops[#out.drops + 1] = c end end
  end
  table.sort(out.drops, function(a, b) return a.at < b.at end)
  while #out.drops > H.MAX_DROPS do table.remove(out.drops, 1) end
  if type(raw.ann) == "table" then
    -- a saved turn-in further ahead than any announcement can be would never be pruned (only past rows are)
    local t = wallNow()
    local limit = t > 0 and (t + H.ANN_AHEAD + H.CLOCK_SLACK) or math.huge
    for _, a in ipairs(raw.ann) do
      local c = cleanAnn(a)
      if c and c.at <= limit then out.ann[#out.ann + 1] = c end
    end
  end
  table.sort(out.ann, function(a, b) return a.at < b.at end)
  while #out.ann > H.MAX_ANN do table.remove(out.ann, 1) end
  if type(raw.learned) == "table" then
    local n = 0
    for id, key in pairs(raw.learned) do
      if n >= 50 then break end
      if num(id) and cleanKey(key, H.BUFFS) then out.learned[math.floor(id)] = key; n = n + 1 end
    end
  end
  -- an anchor name SetPoint does not know would make it throw and leave the bar half built
  if type(raw.pos) == "table" and POINTS[raw.pos.point] and num(raw.pos.x) and num(raw.pos.y) then
    out.pos = { point = raw.pos.point, rel = POINTS[raw.pos.rel] and raw.pos.rel or raw.pos.point,
      x = math.max(-4000, math.min(4000, raw.pos.x)), y = math.max(-4000, math.min(4000, raw.pos.y)) }
  end
  -- characters seen (for the faction of shared rows only): name -> faction, last seen
  if type(raw.chars) == "table" then
    local list = {}
    for k, c in pairs(raw.chars) do
      if type(k) == "string" and type(c) == "table" and num(c.seen) then
        list[#list + 1] = { k = H.Clean(k, 60), f = (c.faction == "Horde" or c.faction == "Alliance") and c.faction or nil, seen = c.seen }
      end
    end
    table.sort(list, function(a, b) return a.seen > b.seen end)
    for i = 1, math.min(#list, H.MAX_CHARS) do
      if list[i].k then out.chars[list[i].k] = { faction = list[i].f, seen = math.floor(list[i].seen) } end
    end
  end
  local char = { paused = false, share = false, losses = {}, heads = {} }
  rawChar = type(rawChar) == "table" and rawChar or {}
  char.paused = rawChar.paused == true
  char.share = rawChar.share == true
  if type(rawChar.losses) == "table" then
    for _, l in ipairs(rawChar.losses) do local c = cleanLoss(l); if c then char.losses[#char.losses + 1] = c end end
  end
  table.sort(char.losses, function(a, b) return a.at < b.at end)
  while #char.losses > H.MAX_LOSSES do table.remove(char.losses, 1) end
  if type(rawChar.heads) == "table" then
    for _, h in ipairs(H.HEADS) do if rawChar.heads[h.key] == true then char.heads[h.key] = true end end
  end
  return out, char
end

function H.Init()
  -- a new session (login or /reload): nothing read yet, old timers void
  session.token = session.token + 1
  session.scanned, session.buffs, session.heads, session.headsKnown = false, nil, nil, false
  session.heard, session.heardN, session.alerted, session.lastShare = {}, 0, {}, {}
  session.closedFor, session.pendingNotes, session.scanAfterCombat, session.headsAfterCombat = nil, nil, nil, nil
  session.dead, session.scanRaid, session.quietTimer, session.barAfterCombat = false, nil, nil, nil
  session.leaversAfterCombat, session.rosterAfterCombat, session.rosterAt = nil, nil, nil
  db, me = H.Sanitize(rawget(_G, "HeraldwiseDB"), rawget(_G, "HeraldwiseCharDB"))
  HeraldwiseDB, HeraldwiseCharDB = db, me
  H.db, H.me = db, me
  H.BuildCatalog()
end

-- Your world buffs ----------------------------------------------------------------------------------------------------------------
-- Reads your buffs. Returns a table key -> { left, dur, id, name } or nil when any read failed (then nothing is concluded).
function H.ReadBuffs()
  local byIndex = api("C_UnitAuras", "GetAuraDataByIndex")
  local legacy = global("UnitBuff")
  if not byIndex and not legacy then return nil end
  local out = {}
  local t = clock()
  for i = 1, 80 do
    local name, id, expires, dur
    if byIndex then
      local ok, a = pcall(byIndex, "player", i, "HELPFUL")
      if not ok then return nil end
      if a == nil then break end
      if type(a) ~= "table" or isSecret(a) then return nil end
      name, id, expires, dur = a.name, a.spellId, a.expirationTime, a.duration
    else
      local ok, n, _, _, _, d, e, _, _, _, sid = pcall(legacy, "player", i)
      if not ok then return nil end
      if n == nil then break end
      name, id, expires, dur = n, sid, e, d
    end
    if isSecret(name) or isSecret(id) then return nil end
    local key = H.BuffKey(id, name)
    if key then
      local e, d = num(expires), num(dur)
      local left = (e and e > 0) and math.max(0, e - t) or nil
      local prev = out[key]
      if not prev or (left or 0) > (prev.left or 0) then
        out[key] = { left = left, exp = (e and e > 0) and e or nil, dur = (d and d > 0) and d or H.BUFFS[key].dur, id = num(id),
          name = H.Clean(name, 60) }
      end
      -- a known name with a new spell ID: remember the ID (other clients, a reworked spell)
      local sid = num(id)
      if sid and db and not idToBuff[sid] and H.BUFFS[key] and not H.BUFFS[key].prefix then
        local n = 0
        for _ in pairs(db.learned) do n = n + 1 end
        if n < 50 then db.learned[sid] = key; idToBuff[sid] = key end
      end
    end
  end
  return out
end

-- Compares a fresh read with the last one: new city buffs are drops you saw; buffs gone while dead or after a raid entry
-- are losses. A failed read changes nothing.
function H.Scan(reason)
  if not me or H.Paused() then return false end
  if inCombat() then session.scanAfterCombat = true; return false end
  local now = wallNow()
  local cur = H.ReadBuffs()
  if not cur then return false end
  if call(global("UnitIsDeadOrGhost"), "player") == true then session.dead = true end
  local _, kind = call(global("IsInInstance"))
  kind = str(kind)
  local raidNow = kind == "raid"
  local enteredRaid = raidNow and session.scanRaid == false
  if kind then session.scanRaid = raidNow end
  local prev, prevAt = session.buffs, session.scanAt or now
  local first = not session.scanned
  session.buffs, session.scanned, session.scanAt = cur, true, now
  if first then H.Changed("buffs"); return true end
  for key, b in pairs(cur) do
    if H.IsCityBuff(key) and b.left and b.dur then
      local p = prev[key]
      -- new, or refreshed: more time left than the old read can explain
      local renewed = not p or (p.left and b.left > p.left - (now - prevAt) + 60)
      local gone = b.dur - b.left
      if renewed and gone >= 0 and gone <= H.FRESH then H.RecordDrop(key, now - math.floor(gone + 0.5), H.CurrentCity()) end
    end
  end
  local why
  if session.dead then why = "death" elseif enteredRaid or reason == "raid" then why = "raid" end
  if why then
    local lost = {}
    local t = clock()
    for key, b in pairs(prev) do
      -- time left now, not at the last read: a buff that ran out on its own (say during a fight, when reads wait) is not
      -- claimed as lost on death or by the raid
      local leftNow = b.exp and (b.exp - t) or nil
      if not cur[key] and leftNow and leftNow > 5 then lost[#lost + 1] = key; H.RecordLoss(key, why, leftNow) end
    end
    if #lost > 0 and db.opts.notes then H.NoteLosses(lost, why) end
  end
  -- alive again (also after a pause that missed PLAYER_ALIVE / PLAYER_UNGHOST): later losses are not "on death"
  if call(global("UnitIsDeadOrGhost"), "player") == false then session.dead = false end
  H.Changed("buffs")
  return true
end

function H.RecordLoss(key, why, left)
  local l = { buff = key, at = wallNow(), why = why, left = left and math.floor(left) or nil, place = H.ZoneText() }
  me.losses[#me.losses + 1] = l
  while #me.losses > H.MAX_LOSSES do table.remove(me.losses, 1) end
end
function H.NoteLosses(keys, why)
  table.sort(keys, function(a, b) return H.BUFFS[a].order < H.BUFFS[b].order end)
  local names = {}
  for _, k in ipairs(keys) do names[#names + 1] = H.BuffShort(k) end
  local list = H.JoinList(names)
  if why == "death" then
    H.Note(list .. (#keys == 1 and " was" or " were") .. " lost on death (in Forever every world buff ends when you die).")
  else
    H.Note(list .. (#keys == 1 and " was" or " were") .. " removed when you entered the raid (world buffs do nothing inside raids).")
  end
end
function H.JoinList(t)
  if #t == 0 then return "" end
  if #t == 1 then return t[1] end
  return table.concat(t, ", ", 1, #t - 1) .. " and " .. t[#t]
end
-- One line in chat, never in the quiet seconds after login, never in combat (it waits), never while paused.
function H.Note(line)
  if not me or H.Paused() then return false end
  if wallNow() < session.quietUntil then return false end
  if inCombat() then
    session.pendingNotes = session.pendingNotes or {}
    if #session.pendingNotes < 5 then session.pendingNotes[#session.pendingNotes + 1] = line end
    return false
  end
  say(line)
  return true
end

-- Your current world buffs, sorted, for the window.
function H.MyBuffs()
  local out = {}
  local t = clock()
  for key, b in pairs(session.buffs or {}) do
    local left = b.exp and math.max(0, b.exp - t) or nil
    out[#out + 1] = { key = key, left = left, dur = b.dur }
  end
  table.sort(out, function(a, b) return H.BUFFS[a.key].order < H.BUFFS[b.key].order end)
  return out
end

-- Drops ---------------------------------------------------------------------------------------------------------------------------
-- A drop of a city buff at server time `at` in city `city` (nil = not known). src: "you", "guild", "group".
function H.RecordDrop(key, at, city, src, n)
  if not H.IsCityBuff(key) or not num(at) then return nil end
  src = src or "you"
  if city == false then city = nil end
  local fac = H.BUFFS[key].faction or H.Faction()
  for i = #db.drops, 1, -1 do
    local d = db.drops[i]
    -- one turn-in lands in every capital at once: the city is only where the buff found the player, so a guild mate in
    -- Undercity and you in Orgrimmar saw the same drop. The faction tells two turn-ins of the same buff apart.
    if d.buff == key and math.abs(d.at - at) <= H.SAME_DROP and (d.faction == fac or not d.faction or not fac) then
      -- the same drop seen again: your own sighting wins, the city is filled in, the count grows
      if src == "you" then d.src = "you"; d.at = math.floor(at) end
      d.city = d.city or city
      d.n = math.min(40, (d.n or 1) + (n or 1))
      -- the time may have moved: keep the log in time order (the gaps are computed from neighbours)
      table.sort(db.drops, function(x, y) return x.at < y.at end)
      H.MarkAnnDropped(key, d.at, d.faction or fac)
      H.Changed("drops")
      return d, false
    end
  end
  local d = { buff = key, at = math.floor(at), city = city, src = src, n = 1, faction = fac }
  db.drops[#db.drops + 1] = d
  table.sort(db.drops, function(a, b) return a.at < b.at end)
  while #db.drops > H.MAX_DROPS do table.remove(db.drops, 1) end
  H.MarkAnnDropped(key, d.at, fac)
  if src == "you" then H.ShareDrop(d) end
  H.Changed("drops")
  return d, true
end
-- An announcement's city is where the head is handed in; the buff then lands in every capital, so the city the drop was
-- seen in says nothing about which turn-in it was. Only the buff, the time and the faction do.
function H.MarkAnnDropped(key, at, faction)
  for _, a in ipairs(db.ann) do
    if a.buff == key and not a.dropped and math.abs(a.at - at) <= H.ANN_KEEP and (not faction or not a.faction or a.faction == faction) then
      a.dropped = true
    end
  end
end
-- The newest drops (your faction's, or with no faction known), newest first.
function H.RecentDrops(n)
  local out = {}
  local fac = H.Faction()
  for i = #db.drops, 1, -1 do
    local d = db.drops[i]
    if not fac or not d.faction or d.faction == fac then out[#out + 1] = d end
    if #out >= (n or 10) then break end
  end
  return out
end
-- The last drop you know of for each city buff your faction gets.
function H.LastDrops()
  local out = {}
  local fac = H.Faction()
  for _, key in ipairs(H.CITY_BUFFS) do
    if H.ForMyFaction(key) ~= false then
      local last
      for i = #db.drops, 1, -1 do
        local d = db.drops[i]
        if d.buff == key and (not fac or not d.faction or d.faction == fac) then last = d; break end
      end
      out[#out + 1] = { key = key, last = last }
    end
  end
  return out
end

-- "Dec 9 23:40" in local time; "?" when unknown
function H.DateText(at)
  at = num(at)
  if not at then return "?" end
  local d = rawget(_G, "date")
  local ok, txt = pcall(d, "%b %d %H:%M", at)
  return (ok and type(txt) == "string") and txt or "?"
end
-- How often drops came lately. Only a count and the gaps actually seen: there is no known cooldown to predict from, and
-- with fewer than 3 drops of one buff there is not enough data to say anything.
function H.Cadence(key, now)
  now = now or wallNow()
  local fac = H.Faction()
  local times = {}
  for _, d in ipairs(db.drops) do
    if d.buff == key and now - d.at <= 86400 and d.at <= now and (not fac or not d.faction or d.faction == fac) then times[#times + 1] = d.at end
  end
  if #times < 3 then return { n = #times } end
  local gaps = {}
  for i = 2, #times do gaps[#gaps + 1] = times[i] - times[i - 1] end
  table.sort(gaps)
  return { n = #times, shortest = gaps[1], longest = gaps[#gaps], median = gaps[math.floor((#gaps + 1) / 2)] }
end
function H.CadenceLine(now)
  local parts = {}
  for _, key in ipairs(H.CITY_BUFFS) do
    if H.ForMyFaction(key) ~= false then
      local c = H.Cadence(key, now)
      if c.median then
        parts[#parts + 1] = H.BuffShort(key) .. ": " .. plural(c.n, "drop") .. " in 24 h, gaps " .. H.Mins(c.shortest) .. " to " .. H.Mins(c.longest)
      else
        parts[#parts + 1] = H.BuffShort(key) .. ": not enough data (" .. plural(c.n, "drop") .. " in 24 h)"
      end
    end
  end
  return table.concat(parts, "; ") .. ". Past gaps do not predict the next drop."
end

-- Heads in your bags ---------------------------------------------------------------------------------------------------------------
local function itemCount(id)
  local f = api("C_Item", "GetItemCount")
  return num(f and call(f, id))
end
-- Reads which heads you carry. Returns a set of head keys, or nil when a read failed.
function H.ReadHeads()
  local fac = H.Faction()
  local out, known = {}, true
  local counter = api("C_Item", "GetItemCount")
  for _, h in ipairs(H.HEADS) do
    for _, id in ipairs(h.ids) do
      local c = counter and itemCount(id)
      if counter and c == nil then known = false
      elseif c and c > 0 then
        -- the guides give 18422 as "the" Head of Onyxia for both factions: an ID of the other faction's head is never
        -- a turn-in in the other faction's city; it counts as your faction's head of the same name
        if not fac or h.faction == fac then out[h.key] = true
        else
          for _, o in ipairs(H.HEADS) do if o.faction == fac and o.name == h.name then out[o.key] = true end end
        end
      end
    end
  end
  -- a head with another item ID: matched by name in your bags, on your own faction only
  local slots = api("C_Container", "GetContainerNumSlots")
  local info = api("C_Container", "GetContainerItemInfo")
  local getName = api("C_Item", "GetItemNameByID")
  if not getName then getName = api("C_Item", "GetItemInfo") end
  if slots and info and fac then
    for bag = 0, 4 do
      local n = num(call(slots, bag)) or 0
      for slot = 1, math.min(n, 40) do
        local ok, a, _, _, _, _, _, link, _, _, cid = pcall(info, bag, slot)
        if not ok then known = false
        else
          local id
          if type(a) == "table" then id = num(a.itemID); link = a.hyperlink else id = num(cid) end
          if id == nil and type(link) == "string" and not isSecret(link) then id = tonumber(link:match("item:(%d+)")) end
          if id then
            local nm = str(getName and call(getName, id))
            if nm then
              for _, h in ipairs(H.HEADS) do
                if h.faction == fac and nm == h.name then out[h.key] = true end
              end
            end
          end
        end
      end
    end
  end
  if not known then return nil end
  return out
end
-- Bag change: a head that is new (not there at the last read) gets one line, never at login.
function H.CheckHeads(silent)
  if not me or H.Paused() then return false end
  if inCombat() then session.headsAfterCombat = true; return false end
  local cur = H.ReadHeads()
  if not cur then return false end
  local before = session.heads
  session.heads = cur
  local fresh = {}
  for _, h in ipairs(H.HEADS) do
    if cur[h.key] and not (before and before[h.key]) and not me.heads[h.key] then fresh[#fresh + 1] = h end
  end
  me.heads = {}
  for k in pairs(cur) do me.heads[k] = true end
  if before and not silent then
    for _, h in ipairs(fresh) do H.Note(H.HeadLine(h)) end
  end
  H.Changed("heads")
  return true, #fresh
end
function H.HeadByKey(key) for _, h in ipairs(H.HEADS) do if h.key == key then return h end end end
function H.HeadLine(h)
  return "you have the " .. h.name .. ". Hand it to " .. h.npc .. " in " .. H.CityName(h.city) .. " (\"" .. h.quest ..
    "\"): " .. H.BuffName(h.buff) .. " then reaches your faction in every capital city. /herald opens the turn-in card; " ..
    "\"Tell guild\" lets them get there first."
end
-- The heads you carry, in catalog order.
function H.MyHeads()
  local out = {}
  for _, h in ipairs(H.HEADS) do if session.heads and session.heads[h.key] then out[#out + 1] = h end end
  return out
end

-- Announcements -----------------------------------------------------------------------------------------------------------------
-- Adds or merges an announcement. from: full name (nil for your own). Returns the row and whether it is new.
function H.AddAnn(key, city, at, from, channel)
  if not H.IsCityBuff(key) or not num(at) then return nil end
  at = math.floor(at)
  local ch = (channel == "GUILD") and "GUILD" or "GROUP"
  for _, a in ipairs(db.ann) do
    if a.buff == key and math.abs(a.at - at) <= H.SAME_ANN and (a.city == city or not a.city or not city) then
      a.city = a.city or city
      if from then a.from[from] = ch else a.mine = true; a.at = at end
      H.Changed("ann")
      return a, false
    end
  end
  local a = { buff = key, city = city, at = at, from = {}, mine = from == nil, dropped = false,
    faction = H.BUFFS[key].faction or H.Faction() }
  if from then a.from[from] = ch end
  db.ann[#db.ann + 1] = a
  table.sort(db.ann, function(x, y) return x.at < y.at end)
  while #db.ann > H.MAX_ANN do table.remove(db.ann, 1) end
  H.Changed("ann")
  H.Schedule()
  return a, true
end
function H.RemoveAnn(a)
  for i, x in ipairs(db.ann) do if x == a then table.remove(db.ann, i); H.Changed("ann"); return true end end
  return false
end
-- Announcements still to come (or just past), your faction only, soonest first.
function H.Upcoming(now)
  now = now or wallNow()
  local out = {}
  local fac = H.Faction()
  for _, a in ipairs(db.ann) do
    if now - a.at <= H.ANN_KEEP and (not fac or not a.faction or a.faction == fac) then out[#out + 1] = a end
  end
  return out
end
function H.Prune(now)
  now = now or wallNow()
  local removed = 0
  for i = #db.ann, 1, -1 do
    local a = db.ann[i]
    if now - a.at > H.ANN_KEEP then table.remove(db.ann, i); removed = removed + 1 end
  end
  if removed > 0 then H.Changed("ann") end
  return removed
end
function H.AnnouncerCount(a) local n = 0; for _ in pairs(a.from) do n = n + 1 end; return n end
-- "announced by you", "announced in your guild", "announced by 2 players in your guild and group"
function H.AnnSource(a)
  local n, guild, group = 0, false, false
  for _, ch in pairs(a.from) do n = n + 1; if ch == "GUILD" then guild = true else group = true end end
  local where = (guild and group) and "your guild and group" or (guild and "your guild" or "your group")
  if a.mine and n == 0 then return "announced by you" end
  if a.mine then return "announced by you and " .. plural(n, "other player") end
  if n == 1 then return "announced in " .. where end
  return "announced by " .. plural(n, "player") .. " in " .. where
end
-- "Rallying Cry in Orgrimmar in 7 min" / "... now" / "... 3 min late"
function H.AnnLine(a, now)
  now = now or wallNow()
  local left = a.at - now
  local where = a.city and (" in " .. H.CityName(a.city)) or ""
  local when
  if a.dropped then when = "dropped"
  elseif left > 0 then when = "in " .. H.Mins(left)
  elseif left > -60 then when = "due now"
  else when = "due " .. H.Mins(-left) .. " ago, not seen yet" end
  return H.BuffShort(a.buff) .. where .. ": " .. when
end
-- The soonest announcement not yet dropped and not long past.
function H.Next(now)
  now = now or wallNow()
  local best
  for _, a in ipairs(H.Upcoming(now)) do
    if not a.dropped and a.at - now > -300 and (not best or a.at < best.at) then best = a end
  end
  return best
end

-- Reminders: one timer for the next reminder moment, only while an announcement is pending. Each timer carries a token,
-- so a timer from before a change (or a /reload) does nothing.
function H.Schedule()
  session.token = session.token + 1
  local tok = session.token
  if not me or H.Paused() then return nil end
  local now = wallNow()
  local soonest
  for _, a in ipairs(H.Upcoming(now)) do
    if not a.dropped then
      for _, before in ipairs(H.ALERTS) do
        local t = a.at - before
        local id = H.AlertId(a, before)
        if t > now and not session.alerted[id] and (not soonest or t < soonest) then soonest = t end
      end
      if a.at + H.ANN_KEEP > now and (not soonest or a.at + H.ANN_KEEP < soonest) then soonest = a.at + H.ANN_KEEP end
    end
  end
  if not soonest then session.wake = 0; return nil end
  session.wake = soonest
  after(soonest - now + 0.5, function() if session.token == tok then H.Tick() end end)
  return soonest
end
function H.AlertId(a, before) return a.buff .. ":" .. (a.city or "?") .. ":" .. a.at .. ":" .. before end
-- The reminder moment came: say what is due, prune old rows, plan the next one.
function H.Tick()
  if not me then return end
  local now = wallNow()
  H.Prune(now)
  if not H.Paused() then
    for _, a in ipairs(H.Upcoming(now)) do
      if not a.dropped then
        for _, before in ipairs(H.ALERTS) do
          local id = H.AlertId(a, before)
          local left = a.at - now
          if not session.alerted[id] and left <= before and left > before - 50 then
            session.alerted[id] = true
            H.Remind(a, left)
          elseif not session.alerted[id] and left <= before - 50 then
            session.alerted[id] = true   -- missed (a /reload or a fight): no late reminder
          end
        end
      end
    end
  end
  H.Changed("tick")
  H.Schedule()
end
function H.Remind(a, left)
  if not db.opts.alerts then return false end
  local city = H.CurrentCity()
  local where
  if city then where = "you are in " .. H.CityName(city) .. ", stay there."
  elseif city == false then where = "you are in " .. (H.ZoneText() or "another zone") .. ": get to a capital city of your faction in time."
  else where = "be in a capital city when it lands." end
  local ok = H.Note(H.BuffName(a.buff) .. (a.city and (" (" .. H.CityName(a.city) .. ")") or "") .. " is announced in " ..
    H.Mins(left) .. " (" .. H.AnnSource(a) .. "); " .. where)
  if ok and db.opts.sound and PlaySound then call(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master") end
  if ok then H.Changed("remind") end
  return ok
end

-- Your own announcement (you hold the head) ---------------------------------------------------------------------------------------
-- minutes from now; key and city default to the head you carry. Sends the addon message to your guild and group.
function H.Announce(minutes, key, city)
  if H.Paused() then say("paused - /herald on to resume"); return false end
  minutes = math.floor(num(tonumber(minutes)) or 0)
  if minutes < 1 or minutes > 60 then say("give the minutes until your turn-in, 1 to 60 (e.g. /herald announce 10)."); return false end
  local head = H.MyHeads()[1]
  key = key or (head and head.buff)
  if head and key == head.buff then city = city or head.city end
  if not city then city = H.CurrentCity() or nil end
  if not key then say("you carry no head. To pass on someone else's turn-in: /herald announce 10 rally (or warchief, stormwind)."); return false end
  if not H.IsCityBuff(key) then say("unknown buff; use rally, warchief or stormwind."); return false end
  if H.ForMyFaction(key) == false then say(H.BuffName(key) .. " is the other faction's buff."); return false end
  if inCombat() then say("after combat."); return false end
  local at = wallNow() + minutes * 60
  local a = H.AddAnn(key, city, at, nil)
  local sent = H.Broadcast("A", key, city, a.at)
  say("noted: " .. H.AnnLine(a) .. ". " .. (sent > 0 and ("Heraldwise users in your " .. H.ChannelWords() .. " see a countdown. ") or "") ..
    "\"Tell guild\" in /herald posts it in chat for everyone else.")
  return true, a
end
function H.CancelMine()
  -- the withdrawal could not reach anyone now: keep the announcement rather than leave others counting down to it
  local running = false
  for _, a in ipairs(db.ann) do if a.mine then running = true; break end end
  if running and (inCombat() or H.ChatLocked()) then
    say(inCombat() and "after combat: a withdrawal cannot be sent in a fight." or
      "chat is locked by the game right now, so a withdrawal cannot be sent; try again in a moment.")
    return 0
  end
  local removed = 0
  for i = #db.ann, 1, -1 do
    local a = db.ann[i]
    if a.mine then
      if next(a.from) then a.mine = false else table.remove(db.ann, i) end
      H.Broadcast("X", a.buff, a.city, a.at)
      removed = removed + 1
    end
  end
  H.Changed("ann")
  H.Schedule()
  say(removed > 0 and "your announcement is withdrawn; Heraldwise users who saw it are told." or "you have no announcement running.")
  return removed
end
function H.MyAnn()
  for _, a in ipairs(db.ann) do if a.mine and not a.dropped and wallNow() - a.at <= H.ANN_KEEP then return a end end
end

-- Addon messages --------------------------------------------------------------------------------------------------------------------
function H.Encode(kind, key, city, at) return kind .. "1|" .. key .. "|" .. (city or "-") .. "|" .. math.floor(at) end
-- kind, key, city, at; nil for anything malformed. Bounded: short, fixed fields, known keys only.
function H.Decode(msg)
  msg = str(msg)
  if not msg or #msg > H.MAX_MSG then return nil end
  local kind, key, city, at = msg:match("^([ADX])1|(%l+)|([%l%-]+)|(%d+)$")
  if not kind or not H.IsCityBuff(key) then return nil end
  if city == "-" then city = nil end
  if city and not H.CITIES[city] then return nil end
  at = tonumber(at)
  if not at or #tostring(at) > 12 then return nil end
  return kind, key, city, at
end

local function groupChannel()
  if call(global("IsInGroup"), 2) == true then return "INSTANCE_CHAT" end
  if call(global("IsInRaid")) == true then return "RAID" end
  if call(global("IsInGroup")) == true then return "PARTY" end
end
H.GroupChannel = groupChannel
function H.Channels()
  local out = {}
  if call(global("IsInGuild")) == true then out[#out + 1] = "GUILD" end
  local g = groupChannel()
  if g then out[#out + 1] = g end
  return out
end
function H.ChannelWords()
  local c = H.Channels()
  local guild, group = false, false
  for _, x in ipairs(c) do if x == "GUILD" then guild = true else group = true end end
  if guild and group then return "guild and group" elseif guild then return "guild" elseif group then return "group" end
  return "guild"
end
function H.ChatLocked() return call(api("C_ChatInfo", "InChatMessagingLockdown")) == true end
-- One addon message. true when the client says it went out, nil when it did not say, false when refused.
function H.SendAddon(msg, channel)
  local f = api("C_ChatInfo", "SendAddonMessage")
  if not f then return false end
  local ok, res = pcall(f, H.PREFIX, msg, channel)
  if not ok then return false end
  local E = rawget(_G, "Enum") and Enum.SendAddonMessageResult
  if res == true or res == 0 or (E and E.Success ~= nil and res == E.Success) then return true end
  if res == nil then return nil end
  return false
end
-- Sends to every channel you are in; returns how many took it. Nothing in combat or during a chat lockdown.
function H.Broadcast(kind, key, city, at)
  if inCombat() or H.ChatLocked() then return 0 end
  local msg = H.Encode(kind, key, city, at)
  local n = 0
  for _, ch in ipairs(H.Channels()) do
    if H.SendAddon(msg, ch) ~= false then n = n + 1 end
  end
  return n
end
-- A drop you saw is shared only with sharing on (opt-in, per character), once per buff per SHARE_GAP.
function H.ShareDrop(d)
  if not me.share or H.Paused() then return false end
  local now = wallNow()
  if session.lastShare[d.buff] and now - session.lastShare[d.buff] < H.SHARE_GAP then return false end
  local n = H.Broadcast("D", d.buff, d.city, d.at)
  if n > 0 then session.lastShare[d.buff] = now end
  return n > 0
end

-- Is this full name in your group right now? true / false, nil when some names could not be read.
function H.InGroup(full)
  if not full then return nil end
  local raid = call(global("IsInRaid")) == true
  local n = num(call(global("GetNumGroupMembers"))) or 0
  local unsure = false
  local units = {}
  if raid then for i = 1, math.min(n, 40) do units[#units + 1] = "raid" .. i end
  else for i = 1, 4 do units[#units + 1] = "party" .. i end end
  for _, u in ipairs(units) do
    local exists = call(global("UnitExists"), u)
    if exists == true then
      local nm, rl = call(global("UnitName"), u)
      if isSecret(nm) or isSecret(rl) then unsure = true
      else
        local key = H.Norm(nm, rl)
        if not key then unsure = true elseif H.Same(key, full) then return true end
      end
    elseif isSecret(exists) then unsure = true end
  end
  if unsure then return nil end
  return false
end
-- Is this full name in your guild? nil while the roster is not loaded or a name is unreadable.
function H.InGuild(full)
  if not full or call(global("IsInGuild")) ~= true then return full and false or nil end
  local n = num(call(global("GetNumGuildMembers")))
  if not n or n <= 0 then return nil end
  local unsure = false
  for i = 1, math.min(n, 1000) do
    local nm = call(global("GetGuildRosterInfo"), i)
    if isSecret(nm) then unsure = true
    else
      local key = H.Norm(nm)
      if key and H.Same(key, full) then return true end
      if not key then unsure = true end
    end
  end
  if unsure then return nil end
  return false
end
-- Asks the server for the guild roster (not loaded = nobody in the guild is trusted). Never in combat, at most once a minute.
H.ROSTER_GAP = 60
function H.RequestRoster()
  if inCombat() then session.rosterAfterCombat = true; return false end
  if call(global("IsInGuild")) ~= true then return false end
  local now = wallNow()
  if session.rosterAt and now - session.rosterAt < H.ROSTER_GAP then return false end
  local f = api("C_GuildInfo", "GuildRoster")
  if not f then return false end
  session.rosterAt = now
  pcall(f)
  return true
end
function H.Trusted(full, channel)
  if channel == "GUILD" then return H.InGuild(full) == true end
  if channel == "PARTY" or channel == "RAID" or channel == "INSTANCE_CHAT" then return H.InGroup(full) == true end
  return false
end

-- Returns a short reason word (for tests): what happened to the message.
function H.OnAddonMessage(prefix, msg, channel, sender)
  if isSecret(prefix) or prefix ~= H.PREFIX then return "prefix" end
  if not me or H.Paused() then return "off" end
  channel = str(channel)
  if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "INSTANCE_CHAT" then return "channel" end
  local full = H.Norm(sender)
  if not full then return "sender" end
  if H.Same(full, H.CharKey()) then return "self" end
  -- cheap checks before the roster scan: shape, time window, then the per-sender flood gate
  local kind, key, city, at = H.Decode(msg)
  if not kind then return "bad" end
  local now = wallNow()
  -- CLOCK_SLACK: the sender's "60 min" is exactly ANN_AHEAD on its own clock; a receiver a second behind must still take it
  if kind == "A" and (at > now + H.ANN_AHEAD + H.CLOCK_SLACK or at < now - H.ANN_LATE) then return "time" end
  if kind == "X" and (at > now + H.ANN_AHEAD + H.CLOCK_SLACK or at < now - H.ANN_KEEP) then return "time" end
  if kind == "D" and (at > now + 60 or at < now - 6 * 3600) then return "time" end
  if H.ForMyFaction(key) == false then return "faction" end
  -- the flood gate is per sender, kind and buff: a withdrawal right after an announcement is not swallowed by it
  local lk = full:lower() .. ":" .. kind .. ":" .. key
  local last = session.heard[lk]
  if last and now - last < H.HEARD_GAP then return "flood" end
  if not last then
    if session.heardN >= 200 then session.heard, session.heardN = {}, 0 end
    session.heardN = session.heardN + 1
  end
  session.heard[lk] = now
  if not H.Trusted(full, channel) then
    if channel == "GUILD" then H.RequestRoster() end   -- maybe the roster is not loaded yet
    return "untrusted"
  end
  local ch = channel == "GUILD" and "GUILD" or "GROUP"
  if kind == "A" then
    local a, new = H.AddAnn(key, city, at, full, ch)
    if a and new and not a.dropped and db.opts.alerts and a.at - now > 0 then
      H.Note(H.BuffName(key) .. (city and (" in " .. H.CityName(city)) or "") .. " is announced in " .. H.Mins(a.at - now) ..
        " (" .. H.AnnSource(a) .. "). /herald shows the countdown.")
    end
    H.Changed("ann")
    return new and "announced" or "merged"
  elseif kind == "X" then
    -- a withdrawal takes back every announcement of this buff by this sender (only theirs; others' stay)
    local hit = false
    for i = #db.ann, 1, -1 do
      local a = db.ann[i]
      if a.buff == key and a.from[full] then
        a.from[full] = nil
        hit = true
        if not a.mine and next(a.from) == nil then table.remove(db.ann, i) end
      end
    end
    if not hit then return "nothing" end
    H.Schedule()
    H.Changed("ann")
    return "cancelled"
  else
    local _, new = H.RecordDrop(key, at, city, ch == "GUILD" and "guild" or "group")
    return new and "drop" or "merged"
  end
end

-- Data from players who left: their announcements go (only theirs; rows others also announced stay).
function H.DropLeavers()
  local removed = 0
  -- in a fight the roster is checked afterwards (a GROUP_ROSTER_UPDATE in combat may be the only one)
  if inCombat() then session.leaversAfterCombat = true; return 0 end
  session.leaversAfterCombat = nil
  local any = false
  for _, a in ipairs(db.ann) do if next(a.from) then any = true; break end end
  if not any then return 0 end
  for i = #db.ann, 1, -1 do
    local a = db.ann[i]
    for full, ch in pairs(a.from) do
      local still
      if ch == "GUILD" then still = H.InGuild(full) else still = H.InGroup(full) end
      if still == false then a.from[full] = nil; removed = removed + 1 end
    end
    if not a.mine and next(a.from) == nil then table.remove(db.ann, i) end
  end
  if removed > 0 then H.Changed("ann"); H.Schedule() end
  return removed
end

-- Chat lines on a click --------------------------------------------------------------------------------------------------------------
function H.Escape(s) return (s:gsub("|", "||")) end
function H.AnnText(a, now)
  now = now or wallNow()
  local head
  for _, h in ipairs(H.HEADS) do if h.buff == a.buff then head = h; break end end
  local left = a.at - now
  local when = left > 60 and ("in about " .. H.Mins(left)) or "now"
  local where = a.city and (" in " .. H.CityName(a.city)) or ""
  local text = (head and (head.name .. " turn-in") or "World buff") .. where .. " " .. when .. ": " .. H.BuffName(a.buff) ..
    " for everyone in a capital city."
  return H.Utf8Cut(H.Escape(text), 240)
end
-- Posts your announcement in guild (or group) chat. Only from a button click.
function H.Post(where)
  if H.Paused() then say("paused - /herald on to resume"); return false end
  local a = H.MyAnn() or H.Next()
  if not a then say("nothing announced to post."); return false end
  if inCombat() then say("after combat."); return false end
  local chan
  if where == "group" then chan = groupChannel() else chan = call(global("IsInGuild")) == true and "GUILD" or nil end
  if not chan then say(where == "group" and "you are not in a group." or "you are not in a guild."); return false end
  if H.ChatLocked() then say("chat is locked by the game right now (an encounter or similar); try again in a moment."); return false end
  local send = api("C_ChatInfo", "SendChatMessage")
  if not send then say("this client cannot send chat."); return false end
  local ok = pcall(send, H.AnnText(a), chan)
  if not ok then say("the client refused the chat line."); return false end
  return true
end

-- Leaving a capital close to a turn-in ---------------------------------------------------------------------------------------------
function H.LeaveCheck(how)
  if not me or H.Paused() or not db.opts.leave or inCombat() then return false end
  local now = wallNow()
  if now - session.lastLeave < 60 then return false end
  local city = H.CurrentCity()
  if not city then return false end
  local a = H.Next(now)
  if not a or a.at - now > H.LEAVE_WINDOW or a.at - now < -60 then return false end
  if H.ForMyFaction(a.buff) == false then return false end
  session.lastLeave = now
  return H.Note(H.BuffShort(a.buff) .. " is announced in " .. H.Mins(math.max(0, a.at - now)) .. "; " .. how ..
    " now takes you out of the capital before it lands.")
end

-- Heralds calling --------------------------------------------------------------------------------------------------------------------
function H.OnYell(text, sender)
  if not me or H.Paused() or not db.opts.yell then return false end
  sender = str(sender)
  if not sender or not H.HERALDS[sender] then return false end
  local city = H.CurrentCity()
  if not city then return false end
  local now = wallNow()
  if now - session.lastYell < H.YELL_GAP then return false end
  if inCombat() then return false end
  session.lastYell = now
  return H.Note("a herald is calling in " .. H.CityName(city) .. ": a head was just turned in. Stay in the city for the buff.")
end

-- Status line for /herald status ------------------------------------------------------------------------------------------------------
function H.StatusLines(now)
  now = now or wallNow()
  local out = {}
  local nxt = H.Next(now)
  out[#out + 1] = nxt and ("next: " .. H.AnnLine(nxt, now) .. " (" .. H.AnnSource(nxt) .. ")") or "no turn-in announced."
  local mine = H.MyBuffs()
  if #mine == 0 then out[#out + 1] = session.scanned and "you have no world buff." or "your buffs are not read yet."
  else
    local parts = {}
    for _, b in ipairs(mine) do parts[#parts + 1] = H.BuffShort(b.key) .. " " .. (b.left and H.Mins(b.left) or "?") end
    out[#out + 1] = "your world buffs: " .. table.concat(parts, ", ") .. "."
  end
  for _, l in ipairs(H.LastDrops()) do
    out[#out + 1] = H.BuffShort(l.key) .. ": " .. (l.last and ("last seen " .. H.Ago(now - l.last.at) ..
      (l.last.city and (" in " .. H.CityName(l.last.city)) or "") .. " (" .. (l.last.src == "you" and "by you" or ("from your " .. l.last.src)) .. ")") or "no drop seen yet") .. "."
  end
  local heads = H.MyHeads()
  if #heads > 0 then out[#out + 1] = "in your bags: " .. heads[1].name .. " -> " .. heads[1].npc .. ", " .. H.CityName(heads[1].city) .. "." end
  return out
end

-- Slash commands ------------------------------------------------------------------------------------------------------------------------
H.HELP = {
  "/herald - the window: announced turn-ins, your world buffs, heads in your bags, drops seen",
  "/herald status - the same in chat   /herald announce <minutes> [rally|warchief|stormwind] - tell your guild and group when you turn in",
  "/herald cancel - withdraw your announcement   /herald share on|off - share the drops you see with guild and group (this character)",
  "/herald alerts on|off - reminders 5 and 1 min before   /herald sound on|off   /herald bar on|off - the countdown bar shows itself",
  "/herald yell on|off - note when a herald calls   /herald leave on|off - note when you leave a capital just before a drop",
  "/herald notes on|off - lines about buffs lost on death or by entering a raid   /herald forget confirm - clear the drop log",
  "/herald off|on - pause or resume on this character   /herald help",
}
local OPT_WORDS = { alerts = "alerts", sound = "sound", bar = "bar", yell = "yell", notes = "notes", leave = "leave" }
function H.Slash(msg)
  msg = (str(msg) or ""):gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, arg = msg:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = (arg or ""):lower()
  if not me then return end
  if cmd == "off" or cmd == "pause" then
    me.paused = true
    session.token = session.token + 1
    H.Changed("paused")
    say("paused on this character: no reminders, notes or bar, and nothing is read or answered. /herald on resumes.")
    return
  elseif cmd == "on" or cmd == "resume" then
    me.paused = false
    H.Changed("paused")
    H.Scan(); H.CheckHeads(true); H.Schedule()
    say("on.")
    return
  end
  if cmd == "help" then for _, l in ipairs(H.HELP) do say(l) end return end
  if H.Paused() then say("paused - /herald on to resume"); return end
  if cmd == "" then
    if H.Toggle then H.Toggle() end
  elseif cmd == "status" then
    for _, l in ipairs(H.StatusLines()) do say(l) end
  elseif cmd == "announce" then
    local m, k = arg:match("^(%d+)%s*(%a*)$")
    if not m then say("usage: /herald announce <minutes> [rally|warchief|stormwind]"); return end
    if k == "" then k = nil end
    if k and not H.IsCityBuff(k) then say("unknown buff; use rally, warchief or stormwind."); return end
    H.Announce(tonumber(m), k)
  elseif cmd == "cancel" then
    H.CancelMine()
  elseif cmd == "share" then
    if arg == "on" then me.share = true; say("sharing on for this character: drops you see go to your guild and group (only to Heraldwise users).")
    elseif arg == "off" then me.share = false; say("sharing off for this character.")
    else say("sharing is " .. (me.share and "on" or "off") .. " on this character. /herald share on|off") end
  elseif OPT_WORDS[cmd] then
    if arg == "on" then db.opts[cmd] = true elseif arg == "off" then db.opts[cmd] = false end
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    H.Changed("opts")
  elseif cmd == "forget" then
    if arg == "confirm" then db.drops = {}; H.Changed("drops"); say("drop log cleared.")
    else say("this clears the drop log (" .. plural(#db.drops, "row") .. "). Type /herald forget confirm.") end
  else
    for _, l in ipairs(H.HELP) do say(l) end
  end
end

function H.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "HERALDWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end
function H.RegisterSlash(claim)
  SLASH_HERALDWISE1 = "/heraldwise"
  if claim and SLASH_HERALDWISE2 == nil and not H.SlashTaken("/herald") then SLASH_HERALDWISE2 = "/herald" end
  SlashCmdList.HERALDWISE = H.Slash
end

-- Events --------------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
H.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "UNIT_AURA", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "BAG_UPDATE_DELAYED", "CHAT_MSG_ADDON", "CHAT_MSG_MONSTER_YELL",
  "GUILD_ROSTER_UPDATE", "GROUP_ROSTER_UPDATE", "ZONE_CHANGED_NEW_AREA", "UNIT_SPELLCAST_START", "TAXIMAP_OPENED" }) do
  pcall(f.RegisterEvent, f, e)
end

function H.OnLogin()
  session.combat = call(global("InCombatLockdown")) == true
  local name, realm = call(global("UnitFullName"), "player")
  name = str(name) or str(call(global("UnitName"), "player"))
  realm = str(realm) or str(call(global("GetNormalizedRealmName"))) or str(call(global("GetRealmName")))
  session.key = name and (realm and (name .. "-" .. realm:gsub("%s", "")) or name) or nil
  session.quietUntil = wallNow() + H.QUIET
  local locale = str(call(global("GetLocale")))
  session.englishZones = locale == nil or locale:sub(1, 2) == "en"
  if session.key then
    db.chars[session.key] = { faction = H.Faction(), seen = wallNow() }
  end
  local reg = api("C_ChatInfo", "RegisterAddonMessagePrefix")
  if reg then call(reg, H.PREFIX) end
  H.RegisterSlash(true)
  H.RequestRoster()
  H.BuildCatalog()
  H.Prune()
  session.alerted = {}
  -- reminders already past at login are not said late
  local now = wallNow()
  for _, a in ipairs(db.ann) do
    for _, before in ipairs(H.ALERTS) do if a.at - before <= now then session.alerted[H.AlertId(a, before)] = true end end
  end
  H.Schedule()
  if H.Next(now) then H.Changed("resume") end   -- the bar asks for the end of the quiet seconds
end

function H.OnCombat(on)
  session.combat = on
  if on then H.Changed("combat"); return end
  if session.scanAfterCombat then session.scanAfterCombat = nil; H.Scan() end
  if session.headsAfterCombat then session.headsAfterCombat = nil; H.CheckHeads() end
  if session.leaversAfterCombat then H.DropLeavers() end
  if session.rosterAfterCombat then session.rosterAfterCombat = nil; H.RequestRoster() end
  if session.pendingNotes then
    local list = session.pendingNotes
    session.pendingNotes = nil
    for _, l in ipairs(list) do H.Note(l) end
  end
  H.Changed("combat")
end

function H.OnEvent(_, event, a1, a2, a3, a4)
  if event == "ADDON_LOADED" then
    if isSecret(a1) or a1 ~= "Heraldwise" then return end
    H.Init()
    H.RegisterSlash()
    if H.InitUI then H.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then H.OnCombat(true); return end
  if event == "PLAYER_REGEN_ENABLED" then H.OnCombat(false); return end
  if event == "PLAYER_LOGIN" then H.OnLogin(); return end
  if event == "CHAT_MSG_ADDON" then H.OnAddonMessage(a1, a2, a3, a4); return end
  if H.Paused() then return end
  if event == "UNIT_AURA" then
    if a1 == "player" then H.Scan() end
  elseif event == "PLAYER_DEAD" then
    session.dead = true
    H.Scan()
  elseif event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
    -- PLAYER_ALIVE also fires on release to a ghost; only a living player clears the flag
    if call(global("UnitIsDeadOrGhost"), "player") ~= true then session.dead = false end
    H.Scan()
  elseif event == "PLAYER_ENTERING_WORLD" then
    if not session.headsKnown then session.headsKnown = true; H.CheckHeads(true) end
    H.Scan()
  elseif event == "BAG_UPDATE_DELAYED" then
    H.CheckHeads()
  elseif event == "CHAT_MSG_MONSTER_YELL" then
    H.OnYell(a1, a2)
  elseif event == "GUILD_ROSTER_UPDATE" or event == "GROUP_ROSTER_UPDATE" then
    H.DropLeavers()
  elseif event == "ZONE_CHANGED_NEW_AREA" then
    H.Changed("zone")
  elseif event == "UNIT_SPELLCAST_START" then
    if a1 == "player" and not isSecret(a3) and H.HEARTH_SPELLS[num(a3) or 0] then H.LeaveCheck("your Hearthstone") end
  elseif event == "TAXIMAP_OPENED" then
    H.LeaveCheck("a flight")
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(H.OnEvent, ...)
  if not ok and H.debug then say("error: " .. tostring(err)) end
end)
