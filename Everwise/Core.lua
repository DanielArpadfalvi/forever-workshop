-- Everwise core: the namespace, saved variables, module registry with the duplicate guard, event bus, scheduler,
-- notice centre and slash commands. Modules live in Modules\<id>.lua and only talk to the game through this core.
-- Nothing here is global except the saved variables, the slash command and the frame names Esc needs.
local ADDON, EW = ...
if type(EW) ~= "table" then
  -- loaded outside the WoW client (a test runner that passes no addon table): one shared table for every file
  EW = rawget(_G, "EverwiseDevNS") or {}
  EverwiseDevNS = EW
end
ADDON = (type(ADDON) == "string" and ADDON ~= "") and ADDON or "Everwise"
EW.ADDON = ADDON
EW.VERSION = "0.1.0"
EW.MAX_LEVEL = 60          -- this realm's cap, whatever GetMaxPlayerLevel says
EW.QUIET = 10              -- seconds after login and every loading screen with no chat output
EW.CHAT_GAP = 3            -- at most one chat line per this many seconds
EW.MAX_NOTICES = 50        -- notices kept on the Home tab
EW.MAX_TEXT = 300          -- longest notice text kept
EW.DEDUPE = 600            -- the same notice text under the same key is not repeated within this many seconds
EW.MAX_CHARS = 60          -- characters kept in the account data
EW.GRACE = 3               -- seconds after a trade, bank, mail, merchant or auction window closes
EW.ACTIVE_GAP = 300        -- longer silences between events do not count as active play time

-- Safe readers ----------------------------------------------------------------------------------------------------------
-- The 12.x client hides some values from addons ("secret" values): they error on comparison and arithmetic.
-- Everything read from the game goes through these: a secret is unknown, never zero.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v)
  if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end
end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if isSecret((select(i, ...))) then return true end end
  return false
end
local function rest(ok, ...) if ok then return ... end end
-- pcall wrapper: the function's results, or nothing when it is missing or fails
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
-- Modern API first: C_Namespace.Name, then the classic global of the same name.
local function api(ns, name)
  local t = ns and rawget(_G, ns)
  if type(t) == "table" and type(t[name]) == "function" then return t[name] end
  local g = rawget(_G, name)
  if type(g) == "function" then return g end
end
EW.isSecret, EW.str, EW.num, EW.bool, EW.hasSecret, EW.call, EW.api = isSecret, str, num, bool, hasSecret, call, api

function EW.Now() return (GetTime and num(call(GetTime))) or 0 end
function EW.Wall() return (time and num(call(time))) or 0 end
local Now, Wall = EW.Now, EW.Wall

-- Text helpers ----------------------------------------------------------------------------------------------------------
function EW.Plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end

-- 1234567 -> "1,234,567"
function EW.Thousands(n)
  n = num(n)
  if not n then return "?" end
  local neg = n < 0
  local s = tostring(math.floor(math.abs(n) + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return (neg and "-" or "") .. out
end

-- Copper -> "12g 3s 4c" (zero parts left out). Unknown -> "?".
function EW.Money(c)
  c = num(c)
  if not c then return "?" end
  if c < 0 then return "-" .. EW.Money(-c) end
  c = math.floor(c + 0.5)
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = EW.Thousands(g) .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if k > 0 or #parts == 0 then parts[#parts + 1] = k .. "c" end
  return table.concat(parts, " ")
end

-- Seconds -> "2d 3h", "1h 02m", "12m", "40s". Unknown -> "?".
function EW.Span(sec)
  sec = num(sec)
  if not sec or sec < 0 then return "?" end
  sec = math.floor(sec + 0.5)
  if sec >= 86400 then return string.format("%dd %dh", math.floor(sec / 86400), math.floor(sec % 86400 / 3600)) end
  local h, m = math.floor(sec / 3600), math.floor(sec % 3600 / 60)
  if h > 0 then return string.format("%dh %02dm", h, m) end
  if m > 0 then return m .. "m" end
  return sec .. "s"
end

-- Cuts a string to at most n bytes without splitting a UTF-8 character.
function EW.Cut(s, n)
  s = str(s)
  if not s then return nil end
  n = math.max(0, math.floor(num(n) or 0))
  if #s <= n then return s end
  local j = n + 1
  -- byte j is the first one cut off: if it continues a character, the whole character goes
  while j > 1 do
    local b = s:byte(j)
    if b < 0x80 or b >= 0xC0 then break end
    j = j - 1
  end
  return s:sub(1, j - 1)
end

-- Colour codes, links and textures out: "|cff..|Hitem:..|h[Linen Cloth]|h|r" -> "[Linen Cloth]".
function EW.Plain(s)
  s = tostring(s or "")
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", ""):gsub("|A.-|a", ""))
end

-- Names -------------------------------------------------------------------------------------------------------------------
function EW.MyRealm()
  local r = str(call(api(nil, "GetNormalizedRealmName")))
  if not r then r = str(call(api(nil, "GetRealmName"))) end
  return r and (r:gsub("[%s%-]", "")) or nil
end

-- "Name", "Name-Realm", "Name-Some Realm" -> "Name-SomeRealm"; the realm defaults to yours. nil when unusable.
function EW.NormName(name, realm)
  name = str(name)
  if not name then return nil end
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  local n, r = name:match("^([^%-]+)%-(.+)$")
  if not n then n, r = name, str(realm) end
  n = n and n:gsub("%s", "")
  if not n or n == "" then return nil end
  r = (r and r:gsub("[%s%-]", "")) or EW.MyRealm()
  if not r or r == "" then return nil end
  return EW.Cut(n, 48) .. "-" .. EW.Cut(r, 64)
end

-- A unit token ("party1", "target") -> "Name-Realm"; nil when the name is hidden or not loaded.
function EW.UnitKey(unit)
  local f = api(nil, "UnitFullName")
  local n, r
  if f then n, r = call(f, unit) end
  if not str(n) then n, r = call(api(nil, "UnitName"), unit) end
  n = str(n)
  if not n or n == (rawget(_G, "UNKNOWNOBJECT") or "Unknown") then return nil end
  return EW.NormName(n, str(r))
end

-- This character's key, "Name-Realm".
function EW.CharKey()
  return EW.UnitKey("player") or ((str(call(api(nil, "UnitName"), "player")) or "?") .. "-" .. (EW.MyRealm() or "?"))
end

-- Errors (handlers never break each other) -----------------------------------------------------------------------------
EW.errors = {}
function EW:Error(where, err)
  local list = self.errors
  list[#list + 1] = tostring(where) .. ": " .. tostring(err)
  while #list > 20 do table.remove(list, 1) end
  if self.debug and DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffff6060Everwise error|r " .. list[#list]) end
end

-- Module registry ---------------------------------------------------------------------------------------------------------
EW.modules, EW.list = {}, {}

-- def: { id, name, tab, order, standalone = { "Addon", ... }, OnInit, OnEnable, OnDisable, Summary, Render, Sanitize,
-- Slash, commands = { verb = fn }, defaultOff, stub }. The same id registers once; the first wins.
function EW:RegisterModule(def)
  if type(def) ~= "table" or not str(def.id) or def.id == "core" then return nil end
  if self.modules[def.id] then return self.modules[def.id] end
  def.name = str(def.name) or def.id
  def.tab = str(def.tab) or "home"
  def.order = num(def.order) or 100
  local sa = {}
  for _, n in ipairs(type(def.standalone) == "table" and def.standalone or {}) do if str(n) then sa[#sa + 1] = n end end
  def.standalone = sa
  def.enabled = false
  self.modules[def.id] = def
  self.list[#self.list + 1] = def
  table.sort(self.list, function(a, b) if a.order ~= b.order then return a.order < b.order end return a.id < b.id end)
  return def
end

-- Is a standalone addon loaded? (12.x C_AddOns, the classic global as fallback; 12.x returns loadedOrLoading, loaded)
function EW.AddonLoaded(name)
  local f = api("C_AddOns", "IsAddOnLoaded")
  if not f or not str(name) then return false end
  local ok, a, b = pcall(f, name)
  if not ok or isSecret(a) then return false end
  return a == true or a == 1 or (bool(b) == true)
end

-- Duplicate guard: a module whose standalone addon is loaded is "handled by" it and stays off unless forced on.
function EW:CheckDuplicates()
  for _, m in ipairs(self.list) do
    m.handledBy = nil
    for _, n in ipairs(m.standalone) do
      if EW.AddonLoaded(n) then m.handledBy = n; break end
    end
  end
end

function EW:ModuleState(id) return self.db and self.db.opts.modules[id] or nil end   -- "on", "off" or nil (auto)

function EW:WantEnabled(m)
  local s = self:ModuleState(m.id)
  if s == "on" then return true end
  if s == "off" then return false end
  if m.handledBy then return false end
  return m.defaultOff ~= true
end

function EW:IsEnabled(id) local m = self.modules[id]; return m ~= nil and m.enabled == true end

-- Turns modules on or off to match the settings (after login only). OnEnable / OnDisable run on changes.
function EW:ApplyModules()
  if not self.loggedIn then return end
  for _, m in ipairs(self.list) do
    local want = self:WantEnabled(m)
    if want and not m.enabled then
      m.enabled = true
      if m.OnEnable then local ok, err = pcall(m.OnEnable, m); if not ok then self:Error(m.id .. " OnEnable", err) end end
    elseif not want and m.enabled then
      m.enabled = false
      if m.OnDisable then local ok, err = pcall(m.OnDisable, m); if not ok then self:Error(m.id .. " OnDisable", err) end end
      self:CancelPrefix(m.id .. ":")
      self:DropQueued(m.id)
    end
  end
  self:Changed()
end

function EW:SetModuleState(id, state)
  local m = self.modules[id]
  if not m or not self.db then return false end
  if state == "auto" then state = nil end
  if state ~= nil and state ~= "on" and state ~= "off" then return false end
  self.db.opts.modules[id] = state
  self:ApplyModules()
  return true
end

function EW:ChatOn(id) return not (self.db and self.db.opts.chat[id] == false) end
function EW:SetChat(id, on)
  if not (self.db and self.modules[id]) then return false end
  if on then self.db.opts.chat[id] = nil else self.db.opts.chat[id] = false end
  return true
end

-- Event bus ---------------------------------------------------------------------------------------------------------------
-- Each WoW event is registered once on the core frame. Handlers run in pcall, only while their module is enabled, and
-- by default never see an event that carries a secret argument (keepSecret = true lets one through).
local frame = CreateFrame("Frame")
EW.frame = frame
local subs = {}
EW.subs = subs

function EW:On(event, mod, fn, keepSecret)
  local id = type(mod) == "table" and mod.id or mod
  if not str(event) or not str(id) or type(fn) ~= "function" then return false end
  local list = subs[event]
  if not list then
    list = {}
    subs[event] = list
    if not event:find("^EW_") then pcall(frame.RegisterEvent, frame, event) end   -- unknown events are skipped
  end
  for _, s in ipairs(list) do
    if s.id == id then s.fn, s.secret = fn, keepSecret == true; return true end
  end
  list[#list + 1] = { id = id, fn = fn, secret = keepSecret == true }
  return true
end

function EW:Off(event, mod)
  local id = type(mod) == "table" and mod.id or mod
  local list = subs[event]
  if not list then return end
  for i = #list, 1, -1 do if list[i].id == id then table.remove(list, i) end end
end

local function dispatch(event, ...)
  local list = subs[event]
  if not list then return end
  local secret = hasSecret(...)
  for i = 1, #list do
    local s = list[i]
    if s then
      local m = EW.modules[s.id]
      if (m and m.enabled) and (s.secret or not secret) then
        local ok, err = pcall(s.fn, m, event, ...)
        if not ok then EW:Error(s.id .. " " .. event, err) end
      end
    end
  end
end
-- Internal messages ("EW_..."): the same bus, never registered with the game.
function EW:Fire(event, ...) if self.loggedIn then dispatch(event, ...) end end

-- Scheduler ---------------------------------------------------------------------------------------------------------------
-- One-shot timers only (no tickers): nothing runs while idle. Each key holds one token; scheduling the key again or
-- cancelling it makes the older timer do nothing.
local timers, lastRun, seq = {}, {}, 0
EW.timers = timers

function EW:After(key, sec, fn)
  if not str(key) or type(fn) ~= "function" then return false end
  local A = C_Timer and C_Timer.After
  if type(A) ~= "function" then return false end
  seq = seq + 1
  local token = seq
  timers[key] = token
  local ok = pcall(A, math.max(0, num(sec) or 0), function()
    if timers[key] ~= token then return end
    timers[key] = nil
    lastRun[key] = Now()
    local okk, err = pcall(fn)
    if not okk then EW:Error("timer " .. key, err) end
  end)
  if not ok then timers[key] = nil end
  return ok
end

function EW:Cancel(key) timers[key] = nil end
function EW:Pending(key) return timers[key] ~= nil end
function EW:CancelPrefix(prefix)
  for k in pairs(timers) do if k:sub(1, #prefix) == prefix then timers[k] = nil end end
end

-- Runs fn at most once per gap seconds; calls in between fold into one trailing run.
function EW:Throttle(key, gap, fn)
  if timers[key] then return false end
  local last = lastRun[key]
  local wait = last and math.max(0, (num(gap) or 0) - (Now() - last)) or 0
  return self:After(key, wait, fn)
end

-- Active play time: seconds between events, gaps longer than ACTIVE_GAP left out (AFK, loading, idle).
EW.active = 0
function EW:Touch()
  local now = Now()
  local last = self.lastTouch
  if last then
    local dt = now - last
    if dt > 0 and dt <= self.ACTIVE_GAP then self.active = self.active + dt end
  end
  self.lastTouch = now
  return self.active
end
function EW:ActiveTime() return self:Touch() end

-- Combat, quiet window, service windows ----------------------------------------------------------------------------------
EW.combat = false
function EW:InCombat()
  if self.combat then return true end
  return (InCombatLockdown and call(InCombatLockdown)) == true
end

function EW:StartQuiet(sec)
  sec = sec or self.QUIET
  self.quietUntil = Now() + sec
  self:After("core:quiet", sec, function() EW:Drain() end)
end
function EW:InQuiet() return Now() < (self.quietUntil or 0) end

local SERVICE = { MERCHANT_SHOW = "merchant", MERCHANT_CLOSED = "merchant", MAIL_SHOW = "mail", MAIL_CLOSED = "mail",
  BANKFRAME_OPENED = "bank", BANKFRAME_CLOSED = "bank", TRADE_SHOW = "trade", TRADE_CLOSED = "trade",
  AUCTION_HOUSE_SHOW = "auction", AUCTION_HOUSE_CLOSED = "auction" }
EW.SERVICE = SERVICE
EW.service, EW.serviceClosed = {}, {}
-- Is a trade, bank, mail, merchant or auction window open (what = one of them, or any)?
function EW:ServiceOpen(what)
  if what then return self.service[what] == true end
  for _, v in pairs(self.service) do if v then return true end end
  return false
end
-- Open, or closed less than GRACE seconds ago: money and bag changes may still be settling.
function EW:InServiceGrace(what)
  if self:ServiceOpen(what) then return true end
  local now = Now()
  for k, t in pairs(self.serviceClosed) do
    if (not what or k == what) and now - t < self.GRACE then return true end
  end
  return false
end

function EW:Paused() return self.cdb ~= nil and self.cdb.paused == true end

-- Notice centre -----------------------------------------------------------------------------------------------------------
-- Modules never print: they post here. Notices are de-duplicated by key, held in combat and in the quiet window,
-- rate-limited in chat, and the last MAX_NOTICES are listed on the Home tab. priority: "high" (first in line),
-- "normal", "low" (list only, never chat).
EW.queue, EW.seen = {}, {}

function EW:Say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff7fd3c8Everwise:|r " .. tostring(msg)) end end

function EW:Notify(modId, key, text, priority)
  text = EW.Cut(str(text), self.MAX_TEXT)
  local m = self.modules[modId]
  if not text or not (m and m.enabled) or not self.cdb then return false end
  key = str(key) or text
  local full = modId .. ":" .. key
  local now = Wall()
  local prev = self.seen[full]
  if prev and prev.text == text and now - prev.t < self.DEDUPE then return false end
  self.seen[full] = { text = text, t = now }
  -- the list: one entry per key, newest first
  local list = self.cdb.notices
  for i = #list, 1, -1 do if list[i].key == full then table.remove(list, i) end end
  table.insert(list, 1, { t = now, mod = modId, key = full, text = text })
  while #list > self.MAX_NOTICES do table.remove(list) end
  -- chat: one queued line per key, the newest text. A line still waiting for this key is replaced, or dropped when
  -- the new text is list-only (a "low" update must not let an older, now stale text reach chat later).
  local q, at = self.queue, nil
  for i = #q, 1, -1 do if q[i].key == full then at = i; table.remove(q, i) end end
  if priority ~= "low" and self:ChatOn(modId) and not self:Paused() then
    local e = { key = full, mod = modId, text = text, high = priority == "high" }
    if e.high or not at then
      at = #q + 1
      if e.high then for i, x in ipairs(q) do if not x.high then at = i; break end end end
    end
    table.insert(q, math.min(at, #q + 1), e)
    self:Drain()
  end
  self:Changed("home")
  return true
end

function EW:DropQueued(modId)
  for i = #self.queue, 1, -1 do if self.queue[i].mod == modId then table.remove(self.queue, i) end end
end

-- Sends queued notices to chat, one per CHAT_GAP seconds, never in combat or in the quiet window.
function EW:Drain()
  self:Cancel("core:drain")
  local q = self.queue
  if #q == 0 or self:InCombat() then return end
  -- quiet window not quite over (a timer can fire a hair early): try again when it is
  if self:InQuiet() then self:After("core:drain", math.max(0.1, (self.quietUntil or 0) - Now()), function() EW:Drain() end); return end
  local now = Now()
  local wait = self.lastChat and (self.CHAT_GAP - (now - self.lastChat)) or 0
  if wait > 0 then self:After("core:drain", wait, function() EW:Drain() end); return end
  while #q > 0 do
    local e = table.remove(q, 1)
    if self:ChatOn(e.mod) and not self:Paused() and self:IsEnabled(e.mod) then
      self.lastChat = now
      self:Say(e.text)
      break
    end
  end
  if #q > 0 then self:After("core:drain", self.CHAT_GAP, function() EW:Drain() end) end
end

function EW:Notices() return self.cdb and self.cdb.notices or {} end
function EW:ClearNotices() if self.cdb then self.cdb.notices = {} end; self.queue = {}; self:Changed("home") end

-- Re-render request: the UI redraws the visible tab, throttled; nothing happens while the window is closed.
function EW:Changed(id) if self.UI and self.UI.Changed then self.UI.Changed(id) end end

-- Saved variables ---------------------------------------------------------------------------------------------------------
-- EverwiseDB (account): opts, global[id] (module data for the account), chars[key] = { name, realm, class, level,
-- faction, money, seen, m = { [id] = module data of that character that other characters may show } }.
-- EverwiseCharDB (character): paused, notices, m = { [id] = private module data }.
-- Everything is rebuilt into fresh tables on load; each module sanitises its own subtrees.
local S = {}
EW.S = S
function S.int(v, lo, hi) v = num(v); if v and v >= (lo or -1e15) and v <= (hi or 1e15) then return math.floor(v) end end
function S.num(v, lo, hi) v = num(v); if v and v >= (lo or -1e15) and v <= (hi or 1e15) then return v end end
function S.str(v, max) v = str(v); return v and EW.Cut(v, max or 200) or nil end
function S.bool(v) if v == true then return true end end
function S.time(v) v = num(v); if v and v > 0 and v < 4e9 then return math.floor(v) end end
-- a list of at most max entries, each cleaned by fn (nil drops it)
function S.list(t, max, fn)
  local out = {}
  if type(t) ~= "table" then return out end
  for _, v in ipairs(t) do
    if #out >= max then break end
    local c = fn(v)
    if c ~= nil then out[#out + 1] = c end
  end
  return out
end

local function subtree(m, kind, old)
  if type(old) ~= "table" then old = nil end
  if m.Sanitize then
    local ok, r = pcall(m.Sanitize, m, kind, old)
    if ok and type(r) == "table" then return r end
    if not ok then EW:Error(m.id .. " Sanitize " .. kind, r) end
  end
  return {}
end

local function cleanOpts(o)
  o = type(o) == "table" and o or {}
  local mm = type(o.minimap) == "table" and o.minimap or {}
  local out = { minimap = { show = mm.show ~= false, angle = S.num(mm.angle, 0, 360) or 200 }, modules = {}, chat = {} }
  for id in pairs(EW.modules) do
    local st = type(o.modules) == "table" and o.modules[id]
    if st == "on" or st == "off" then out.modules[id] = st end
    if type(o.chat) == "table" and o.chat[id] == false then out.chat[id] = false end
  end
  return out
end

function EW:CleanChar(v)
  local c = {
    name = S.str(v.name, 48), realm = S.str(v.realm, 64), class = S.str(v.class, 20), level = S.int(v.level, 1, 100),
    faction = (v.faction == "Alliance" or v.faction == "Horde") and v.faction or nil, money = S.int(v.money, 0, 1e13),
    seen = S.time(v.seen), m = {},
  }
  local old = type(v.m) == "table" and v.m or {}
  for id, m in pairs(self.modules) do c.m[id] = subtree(m, "char", old[id]) end
  return c
end

function EW:LoadSaved()
  local old = type(EverwiseDB) == "table" and EverwiseDB or {}
  local db = { version = 1, opts = cleanOpts(old.opts), global = {}, chars = {} }
  local og = type(old.global) == "table" and old.global or {}
  for id, m in pairs(self.modules) do db.global[id] = subtree(m, "global", og[id]) end
  local chars = type(old.chars) == "table" and old.chars or {}
  local keys = {}
  for k, v in pairs(chars) do
    if type(k) == "string" and not isSecret(k) and #k <= 120 and k:find("-", 1, true) and type(v) == "table" then keys[#keys + 1] = k end
  end
  local function seen(k) return S.time(chars[k].seen) or 0 end
  table.sort(keys, function(a, b) if seen(a) ~= seen(b) then return seen(a) > seen(b) end return a < b end)
  for i, k in ipairs(keys) do
    if i > self.MAX_CHARS then break end
    db.chars[k] = self:CleanChar(chars[k])
  end
  EverwiseDB = db
  local oc = type(EverwiseCharDB) == "table" and EverwiseCharDB or {}
  local cdb = { paused = S.bool(oc.paused), m = {} }
  cdb.notices = S.list(oc.notices, self.MAX_NOTICES, function(n)
    if type(n) ~= "table" then return nil end
    local mod, key, text, t = S.str(n.mod, 40), S.str(n.key, 200), S.str(n.text, self.MAX_TEXT), S.time(n.t)
    if mod and key and text and t then return { mod = mod, key = key, text = text, t = t } end
  end)
  local om = type(oc.m) == "table" and oc.m or {}
  for id, m in pairs(self.modules) do cdb.m[id] = subtree(m, "private", om[id]) end
  EverwiseCharDB = cdb
  self.db, self.cdb = db, cdb
  -- a reload does not repeat what is already in the list
  self.seen, self.queue = {}, {}
  for _, n in ipairs(cdb.notices) do if not self.seen[n.key] then self.seen[n.key] = { text = n.text, t = n.t } end end
  self:BindChar()
end

-- The current character's record, created when missing; binds each module's m.g, m.c and m.p.
function EW:BindChar()
  local key = EW.CharKey()
  local db = self.db
  if self.key and self.key ~= key and db.chars[self.key] and not db.chars[key] then
    db.chars[key] = db.chars[self.key]   -- the realm became readable after load: same character
    db.chars[self.key] = nil
  end
  self.key = key
  local rec = db.chars[key]
  if not rec then
    rec = self:CleanChar({})
    db.chars[key] = rec
  end
  rec.name, rec.realm = key:match("^(.-)%-(.*)$")
  for id, m in pairs(self.modules) do
    m.g, m.c, m.p = db.global[id], rec.m[id], self.cdb.m[id]
  end
  return rec
end

function EW:Char(key) return self.db and self.db.chars[key or self.key] or nil end
function EW:Chars() return self.db and self.db.chars or {} end

-- Keeps the core fields of this character's record current.
function EW:UpdateChar(level)
  local rec = self:Char()
  if not rec then return end
  local _, class = call(api(nil, "UnitClass"), "player")
  rec.class = str(class) or rec.class
  rec.level = S.int(level, 1, 100) or S.int(call(api(nil, "UnitLevel"), "player"), 1, 100) or rec.level
  local fac = str(call(api(nil, "UnitFactionGroup"), "player"))
  if fac == "Alliance" or fac == "Horde" then rec.faction = fac end
  local money = S.int(call(api(nil, "GetMoney")), 0, 1e13)
  if money then rec.money = money end
  rec.seen = Wall()
end

-- Forgets a stored character (never the one you play). Returns true when it was removed.
function EW:ForgetChar(key)
  if not self.db or not key or key == self.key or not self.db.chars[key] then return false end
  self.db.chars[key] = nil
  self:Changed()
  return true
end

-- Load and login ------------------------------------------------------------------------------------------------------
function EW:Load()
  self:LoadSaved()
  for _, m in ipairs(self.list) do
    if m.OnInit then local ok, err = pcall(m.OnInit, m); if not ok then self:Error(m.id .. " OnInit", err) end end
  end
  self:RegisterSlash(false)
  self.loaded = true
end

function EW:Login()
  if self.loggedIn then return end
  self.combat = (InCombatLockdown and call(InCombatLockdown)) == true
  self:StartQuiet(self.QUIET)
  self.loginAt = Now()
  self:BindChar()
  self:UpdateChar()
  self:RegisterSlash(true)   -- every addon is loaded now: claim /ew if it is still free
  self:CheckDuplicates()
  self.loggedIn = true
  self:ApplyModules()
  if self.UI and self.UI.Init then local ok, err = pcall(self.UI.Init); if not ok then self:Error("UI Init", err) end end
end

-- A /reload as the tests see it: saved variables re-read, modules re-initialised, login again.
function EW:Reload()
  for _, m in ipairs(self.list) do m.enabled = false end
  self.loggedIn, self.loaded = false, false
  for k in pairs(timers) do timers[k] = nil end
  self.lastChat, self.active, self.lastTouch = nil, 0, nil
  self.service, self.serviceClosed = {}, {}
  self:Load()
  self:Login()
end

local CORE_EVENTS = { "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "PLAYER_LEVEL_UP", "PLAYER_MONEY", "PLAYER_LOGOUT", "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "TRADE_SHOW", "TRADE_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }
for _, e in ipairs(CORE_EVENTS) do pcall(frame.RegisterEvent, frame, e) end

function EW:OnEvent(event, ...)
  if event == "ADDON_LOADED" then
    local n = ...
    if str(n) == ADDON and not self.loaded then self:Load() end
    return
  end
  if not self.loaded then return end
  if event == "PLAYER_LOGIN" then self:Login(); return end
  if not self.loggedIn then return end
  self:Touch()
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then
    self.combat = true
    if self.UI and self.UI.HideForCombat then self.UI.HideForCombat() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    self.combat = false
    self:Drain()
    if self.UI and self.UI.AfterCombat then self.UI.AfterCombat() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    self:StartQuiet(self.QUIET)   -- a loading screen: quiet again for a moment
  elseif event == "PLAYER_LEVEL_UP" then
    local lvl = ...
    self:UpdateChar(num(lvl))
  elseif event == "PLAYER_MONEY" or event == "PLAYER_LOGOUT" then
    self:UpdateChar()
  elseif SERVICE[event] then
    local what = SERVICE[event]
    local open = not (event:find("CLOSED", 1, true))
    if not open and self.service[what] then self.serviceClosed[what] = Now() end
    self.service[what] = open or nil
  end
  dispatch(event, ...)
end

frame:SetScript("OnEvent", function(_, event, ...)
  local ok, err = pcall(EW.OnEvent, EW, event, ...)
  if not ok then EW:Error("core " .. tostring(event), err) end
end)

-- Slash commands ------------------------------------------------------------------------------------------------------
EW.HELP = {
  "/ew - open or close the window (also /everwise; /ew is only claimed when no other addon uses it)",
  "/ew help | status | modules - this list, a status line, every module and its state",
  "/ew module <id> on|off|auto - force a module on, turn it off, or back to automatic (off while its standalone addon runs)",
  "/ew chat <id> on|off - a module's notices in chat (they always stay in the window)",
  "/ew notices | clear - the last notices in chat, or clear the list",
  "/ew minimap on|off - the minimap button   /ew off | on - pause or resume on this character",
  "/ew <module id> ... - module commands: /ew level, tally, gear, bags, money, mail, prof, group, alts (each with help)",
  "/ew goal <gold> | restart <min> | forget <character> - savings goal, a server countdown by hand, forget an alt (asks)",
}

function EW:SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "EVERWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function EW:RegisterSlash(claim)
  SLASH_EVERWISE1 = "/everwise"
  if claim and SLASH_EVERWISE2 == nil and not self:SlashTaken("/ew") then SLASH_EVERWISE2 = "/ew" end
  SlashCmdList.EVERWISE = function(msg) EW:Slash(msg) end
end

local function onOff(arg)
  if arg == "on" or arg == "enable" then return true elseif arg == "off" or arg == "disable" then return false end
end

function EW:StateText(m)
  local s = self:ModuleState(m.id)
  if m.enabled then return s == "on" and m.handledBy and ("on (forced; " .. m.handledBy .. " is also loaded)") or "on" end
  if s == "off" then return "off" end
  if m.handledBy then return "handled by " .. m.handledBy end
  return "off"
end

function EW:StatusLine()
  local on = 0
  for _, m in ipairs(self.list) do if m.enabled then on = on + 1 end end
  local parts = { EW.Plural(on, "module") .. " on of " .. #self.list, EW.Plural(#self:Notices(), "notice") }
  if #self.queue > 0 then parts[#parts + 1] = #self.queue .. " waiting for chat" end
  if self:Paused() then parts[#parts + 1] = "paused on this character" end
  return "Everwise " .. self.VERSION .. ": " .. table.concat(parts, ", ") .. "."
end

function EW:Slash(input)
  if not self.loaded then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd, arg = (cmd or ""):lower(), arg or ""
  local larg = arg:lower()
  if cmd == "" or cmd == "show" then
    if self.UI and self.UI.Toggle then self.UI.Toggle() end
  elseif cmd == "help" or cmd == "?" then
    for _, l in ipairs(self.HELP) do self:Say(l) end
  elseif cmd == "off" or cmd == "pause" then
    self.cdb.paused = true
    self.queue = {}
    if self.UI and self.UI.SetMinimapShown then self.UI.SetMinimapShown() end
    self:Say("paused on this character: notices only go to the window, nothing in chat. /ew on to resume.")
    self:Changed()
  elseif cmd == "on" or cmd == "resume" then
    self.cdb.paused = nil
    if self.UI and self.UI.SetMinimapShown then self.UI.SetMinimapShown() end
    self:Say("on.")
    self:Changed()
  elseif cmd == "status" then
    self:Say(self:StatusLine())
  elseif cmd == "modules" then
    for _, m in ipairs(self.list) do self:Say(string.format("%s (%s): %s%s", m.id, m.name, self:StateText(m), self:ChatOn(m.id) and "" or ", chat off")) end
  elseif cmd == "module" then
    local id, st = larg:match("^(%S+)%s*(%S*)$")
    local m = id and self.modules[id]
    if not m or (st ~= "on" and st ~= "off" and st ~= "auto") then self:Say("usage: /ew module <id> on|off|auto (/ew modules lists the ids)"); return end
    self:SetModuleState(id, st)
    self:Say(m.name .. ": " .. self:StateText(m) .. (st == "auto" and " (automatic)" or "") .. ".")
  elseif cmd == "chat" then
    local id, st = larg:match("^(%S+)%s*(%S*)$")
    local on = onOff(st)
    if not (id and self.modules[id]) or on == nil then self:Say("usage: /ew chat <id> on|off"); return end
    self:SetChat(id, on)
    if not on then self:DropQueued(id) end
    self:Say(self.modules[id].name .. ": chat notices " .. (on and "on" or "off") .. ".")
    self:Changed("settings")
  elseif cmd == "minimap" then
    local on = onOff(larg)
    if on == nil then on = not self.db.opts.minimap.show end
    self.db.opts.minimap.show = on
    if self.UI and self.UI.SetMinimapShown then self.UI.SetMinimapShown() end
    self:Say("minimap button " .. (on and "on" or "off") .. ".")
    self:Changed("settings")
  elseif cmd == "notices" then
    local list = self:Notices()
    if #list == 0 then self:Say("no notices yet."); return end
    for i = math.min(5, #list), 1, -1 do self:Say(list[i].text) end
  elseif cmd == "clear" then
    self:ClearNotices()
    self:Say("notices cleared.")
  elseif self.modules[cmd] then
    local m = self.modules[cmd]
    if not m.enabled then self:Say(m.name .. " is " .. self:StateText(m) .. ". /ew module " .. m.id .. " on to use it."); return end
    if m.Slash then
      local ok, err = pcall(m.Slash, m, arg)
      if not ok then self:Error(m.id .. " Slash", err) end
    else
      self:Say(m.name .. ": " .. (m.stub and "coming soon." or "no commands."))
    end
  else
    -- a top-level verb a module owns (/ew restart, /ew forget)
    for _, m in ipairs(self.list) do
      local f = type(m.commands) == "table" and m.commands[cmd]
      if type(f) == "function" then
        if not m.enabled then self:Say(m.name .. " is " .. self:StateText(m) .. "."); return end
        local ok, err = pcall(f, m, arg)
        if not ok then self:Error(m.id .. " " .. cmd, err) end
        return
      end
    end
    for _, l in ipairs(self.HELP) do self:Say(l) end
  end
end
