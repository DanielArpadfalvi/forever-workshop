-- Snagwise: the known snags of WoW: Forever, before they bite.
-- Blizzard's "Known Issues - WoW Forever" thread was last updated on November 5 and lists a handful of problems; since
-- then players have been walking into the same traps again and again (a Stratholme gate that stays shut, an escort
-- that fails, a quest item you must never destroy, gold paid for a spec that stays locked) and asking on the forum for
-- a list they could check first. Snagwise carries such a list, dated December 9, 2026, and says how sure each entry is:
-- Blizzard's own known issue, confirmed by Customer Support, still reported after a hotfix, or player reports only.
-- * A quiet line in chat when a snag concerns what you are doing now: the dungeon or zone you enter, a quest you are
--   offered or take, a trainer, a mount vendor or the bank you open. Once per snag per character, never in combat
--   (kept for later), never right after login or right after closing a trade, bank, mail or vendor window.
-- * For you: the snags of this character (class, level, quests in your log, items, professions) with the reason.
-- * Live checks: a home latency far above your world latency (characters stuck on a far-away home server), the stance
--   a warrior logs in with, a gamepad in use.
-- * Your own marks per snag (hit it / the workaround worked / not affected), shown for all your characters.
-- * A bug report helper: your level, class, zone, instance, map position, quests and latency as text to copy.
-- Read-only: no chat or addon messages, no item or cursor use, no protected calls, no chat hooks. Unknown stays unknown.
Snagwise = Snagwise or {}
local F = Snagwise
F.VERSION = "0.1.1"
F.CAP = 60                   -- Forever's level cap, even when the client says more
F.STALE_DAYS = 14            -- after this many days the list says newer snags and fixes are missing
F.SETTLE = 3                 -- seconds after a loading screen before the zone is read
F.LOGIN_QUIET = 10           -- seconds after login or /reload without lines
F.GRACE = 3                  -- seconds after a trade, bank, mail or vendor window closes without lines
F.REDRAW = 0.5
F.MAX_ALTS = 60
F.MAX_STR = 80
F.MAX_QUESTS = 25            -- quests listed in a bug report
F.LAT_HIGH = 150             -- home latency (ms) that counts as high ...
F.LAT_GAP = 100              -- ... when it is also this much above the world latency
F.FORM_BATTLE = 2457

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v)
  if isSecret(v) then return nil end
  if v == true or v == 1 then return true end
  if v == false or v == 0 or v == nil then return false end
  return nil
end
F.isSecret, F.str, F.num, F.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
-- a yes/no read: nil when the call failed or the answer is hidden (unknown is never "no")
local function ask(f, ...)
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, ...)
  if not ok then return nil end
  return bool(v)
end
F.call, F.ask = call, ask
local function G(name) return rawget(_G, name) end
local function NS(ns, fn) local t = rawget(_G, ns); return type(t) == "table" and t[fn] or nil end

local db, me
local session = { combat = false, zoneToken = 0, drawToken = 0, quietUntil = nil, graceUntil = nil, ctx = nil,
  dirty = true, queue = {}, flushPending = false, recent = {}, clearAsk = nil, prevStance = nil, stanceResult = nil }
F.session = session

local function clockNow() return num(call(G("GetTime"))) or 0 end
local function now() return num(call(G("GetServerTime"))) or num(call(G("time"))) or 0 end
F.clockNow, F.now = clockNow, now
-- The command this character answers to: /snag only when Snagwise claimed it.
F.cmd = "/snagwise"
function F.CmdText(s)
  s = tostring(s or "")
  if F.cmd ~= "/snag" then s = s:gsub("/snag%f[%W]", F.cmd) end
  return s
end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff70c0a0Snagwise:|r " .. F.CmdText(msg)) end end
F.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn); return true end return false end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
F.plural = plural

function F.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return ask(G("InCombatLockdown")) == true
end
F.InCombat = inCombat

-- Text ---------------------------------------------------------------------------------------------------------------
function F.Cut(s, n)
  s = tostring(s or "")
  n = math.max(0, math.floor(n or 0))
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
F.trim = trim

-- A name for comparing: lower case, curly apostrophes made straight, spaces squeezed.
function F.Norm(s)
  s = str(s)
  if not s then return nil end
  s = s:gsub("\226\128\153", "'"):gsub("\226\128\152", "'")
  s = trim(s):lower()
  if s == "" then return nil end
  return s
end
local norm = F.Norm

-- Text from the game shown in our own lines: "|" doubled so it cannot start a colour or link code.
function F.Esc(s) return (tostring(s or ""):gsub("|", "||")) end

-- Plain text for the copy box: no colour codes, links or textures, and no "|" left at all.
function F.Plain(s)
  s = tostring(s or "")
  s = s:gsub("||", "\1")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", "")
  s = s:gsub("|n", "\n"):gsub("|", "/"):gsub("\1", "/")
  return s
end

function F.Ago(sec)
  sec = num(sec)
  if not sec or sec < 0 then return "at an unknown time" end
  if sec < 60 then return "just now" end
  if sec < 3600 then return plural(math.floor(sec / 60), "minute") .. " ago" end
  if sec < 86400 then return plural(math.floor(sec / 3600), "hour") .. " ago" end
  return plural(math.floor(sec / 86400), "day") .. " ago"
end

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
function F.ShortDate(d)
  local y, m, day = tostring(d or ""):match("^(%d+)%-(%d+)%-(%d+)$")
  m, day = tonumber(m), tonumber(day)
  if not y or not MONTHS[m or 0] then return tostring(d or "?") end
  return MONTHS[m] .. " " .. day
end

-- Indexes --------------------------------------------------------------------------------------------------------------
F.BY_ID, F.TIP_ITEMS, F.TIP_SPELLS, F.TRACKED = {}, {}, {}, {}
F.PROF_IDS = { [171] = "alchemy", [164] = "blacksmithing", [333] = "enchanting", [202] = "engineering",
  [165] = "leatherworking", [197] = "tailoring", [185] = "cooking", [129] = "first aid", [356] = "fishing",
  [186] = "mining", [182] = "herbalism", [393] = "skinning" }
F.PROF_NAMES = {}
for _, n in pairs(F.PROF_IDS) do F.PROF_NAMES[n] = true end

function F.BuildIndex()
  F.BY_ID, F.TIP_ITEMS, F.TIP_SPELLS, F.TRACKED = {}, {}, {}, {}
  for i, e in ipairs(F.ENTRIES) do
    e.order = i
    F.BY_ID[e.id] = e
    local w = e.who
    if w and w.items then for _, n in ipairs(w.items) do F.TRACKED[norm(n)] = true end end
    if e.tips then
      for kind, list in pairs(e.tips) do
        local into = kind == "spells" and F.TIP_SPELLS or F.TIP_ITEMS
        for name, text in pairs(list) do
          local k = norm(name)
          into[k] = into[k] or {}
          into[k][#into[k] + 1] = { entry = e, text = text }
          if kind == "items" then F.TRACKED[k] = true end
        end
      end
    end
  end
end

-- Reading the game ------------------------------------------------------------------------------------------------------
function F.Level()
  local l = num(call(G("UnitLevel"), "player"))
  if not l or l <= 0 then return nil end
  return math.min(math.floor(l), F.CAP)
end

function F.Class()
  local ok, _, token = pcall(G("UnitClass") or error, "player")
  if not ok then return nil end
  token = str(token)
  return token and token:upper() or nil
end

function F.Race()
  local ok, loc, file = pcall(G("UnitRace") or error, "player")
  if not ok then return nil end
  return str(file), str(loc)
end

function F.Faction()
  local ok, f = pcall(G("UnitFactionGroup") or error, "player")
  if not ok then return nil end
  f = str(f)
  if f == "Horde" or f == "Alliance" then return f end
  return nil
end

-- Professions: { [normalized name] = rank }, or nil when unreadable.
function F.Professions()
  local out = {}
  local gp, gi = G("GetProfessions"), G("GetProfessionInfo")
  if type(gp) == "function" and type(gi) == "function" then
    local res = { pcall(gp) }
    if not res[1] then return nil end
    -- prof1, prof2, archaeology, fishing, cooking: any can be nil, so no ipairs
    for i = 2, 6 do
      local idx = res[i]
      if idx ~= nil then
        idx = num(idx)
        if not idx then return nil end
        local ok2, name, _, rank, _, _, _, line = pcall(gi, idx)
        if not ok2 then return nil end
        local key = (num(line) and F.PROF_IDS[num(line)]) or norm(name)
        rank = num(rank)
        if not key or not rank then return nil end
        out[key] = math.floor(rank)
      end
    end
    return out
  end
  local cn, ci = NS("C_SkillInfo", "GetNumSkillLines"), NS("C_SkillInfo", "GetSkillLineInfo")
  local gn, gl = G("GetNumSkillLines"), G("GetSkillLineInfo")
  local n = num(call(cn or gn))
  if not n or n < 0 then return nil end
  for i = 1, math.min(math.floor(n), 200) do
    local name, header, rank
    if ci then
      local row = call(ci, i)
      if type(row) ~= "table" then return nil end
      name, header, rank = row.name, row.isHeader, row.rank
    else
      local ok, nm, hd, _, rk = pcall(gl, i)
      if not ok then return nil end
      name, header, rank = nm, hd, rk
    end
    local k = norm(name)
    if k and bool(header) ~= true and F.PROF_NAMES[k] then
      rank = num(rank)
      if not rank then return nil end
      out[k] = math.floor(rank)
    end
  end
  return out
end

-- Quests in your log: { [normalized title] = true }, a list { title, id } in log order, complete (false when a
-- collapsed header may hide some); nil when the log cannot be read.
function F.QuestLog()
  local set, list, complete = {}, {}, true
  local cn, ci = NS("C_QuestLog", "GetNumQuestLogEntries"), NS("C_QuestLog", "GetInfo")
  local function add(title, id)
    local t = norm(title)
    if not t then return false end
    set[t] = true
    list[#list + 1] = { title = str(title), id = num(id) }
    return true
  end
  if cn and ci then
    local n = num(call(cn))
    if not n or n < 0 then return nil end
    for i = 1, math.min(math.floor(n), 200) do
      local q = call(ci, i)
      if type(q) ~= "table" then return nil end
      if bool(q.isHeader) == true then
        if bool(q.isCollapsed) == true then complete = false end
      elseif not add(q.title, q.questID) then return nil end
    end
    return set, list, complete
  end
  local gn, gt = G("GetNumQuestLogEntries"), G("GetQuestLogTitle")
  if type(gn) ~= "function" or type(gt) ~= "function" then return nil end
  local n = num(call(gn))
  if not n or n < 0 then return nil end
  for i = 1, math.min(math.floor(n), 200) do
    local ok, title, _, _, header, collapsed, _, _, id = pcall(gt, i)
    if not ok then return nil end
    if bool(header) == true then
      if bool(collapsed) == true then complete = false end
    elseif not add(title, id) then return nil end
  end
  return set, list, complete
end

-- true / false, or nil when it cannot be told.
function F.QuestDone(id)
  local v = ask(NS("C_QuestLog", "IsQuestFlaggedCompleted"), id)
  if v ~= nil then return v end
  return ask(G("IsQuestFlaggedCompleted"), id)
end

-- Items --------------------------------------------------------------------------------------------------------------------
local function containerAPI()
  local C = rawget(_G, "C_Container")
  local slots = (C and C.GetContainerNumSlots) or G("GetContainerNumSlots")
  local info = (C and C.GetContainerItemInfo) or G("GetContainerItemInfo")
  local link = (C and C.GetContainerItemLink) or G("GetContainerItemLink")
  return slots, info, link
end

function F.LinkName(link)
  link = str(link)
  if not link then return nil end
  return norm(link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]"))
end
function F.LinkID(link)
  link = str(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end

function F.English()
  local l = str(call(G("GetLocale")))
  return l == nil or l == "enUS" or l == "enGB"
end

-- The tracked name of an item: by its name on an English client, by its ID otherwise (or when the name is missing).
function F.TrackedName(name, id)
  name = norm(name)
  if name and F.TRACKED[name] then return name end
  if name and F.English() then return nil end
  local known = num(id) and F.ITEM_IDS[num(id)]
  if known then return norm(known) end
  return nil
end

-- One slot: true plus the tracked name it holds (nil when empty or not tracked); false when unreadable.
local function readSlot(bag, slot)
  local _, info, linkf = containerAPI()
  local ok, a, _, _, _, _, _, l7, _, _, id10 = pcall(info, bag, slot)
  if not ok then return false end
  if a == nil then return true, nil end
  local link, id
  if type(a) == "table" then link, id = a.hyperlink, a.itemID else link, id = l7, id10 end
  link = str(link) or str(call(linkf, bag, slot))
  id = num(id) or F.LinkID(link)
  local name = F.LinkName(link)
  if not name and not id then return false end
  if not name and id and not F.ITEM_IDS[id] then
    -- the link is not loaded yet: ask for the name; nothing readable means unknown
    name = norm(call(NS("C_Item", "GetItemNameByID"), id))
    if not name then return false end
  end
  return true, F.TrackedName(name, id)
end

-- Your bags (backpack, bags 1-4 and the reagent bag): { [name] = true } for tracked names, ok.
function F.ReadBags()
  local slotsf = containerAPI()
  local out, ok = {}, true
  if type(slotsf) ~= "function" then return out, false end
  local bags = {}
  for b = 0, 4 do bags[#bags + 1] = b end
  local E = G("Enum")
  local r = E and type(E.BagIndex) == "table" and num(E.BagIndex.ReagentBag)
  if r and r > 4 then bags[#bags + 1] = r end
  for _, bag in ipairs(bags) do
    local n = num(call(slotsf, bag))
    if n == nil then ok = false
    else
      for slot = 1, math.max(0, math.min(math.floor(n), 200)) do
        local good, name = readSlot(bag, slot)
        if not good then ok = false elseif name then out[name] = true end
      end
    end
  end
  return out, ok
end

function F.ReadEquipped()
  local out, ok = {}, true
  local gl, gi = G("GetInventoryItemLink"), G("GetInventoryItemID")
  if type(gl) ~= "function" then return out, false end
  for slot = 1, 19 do
    local rawLink = call(gl, "player", slot)
    local rawID = call(gi, "player", slot)
    -- a hidden (secret) answer is unknown, not an empty slot
    if isSecret(rawLink) or isSecret(rawID) then ok = false end
    local link = str(rawLink)
    local id = F.LinkID(link) or num(rawID)
    local name = F.LinkName(link)
    if name or id then
      local t = F.TrackedName(name, id)
      if t then out[t] = true end
    end
  end
  return out, ok
end

-- Spells -------------------------------------------------------------------------------------------------------------------
function F.SpellName(id)
  local n = str(call(NS("C_Spell", "GetSpellName"), id))
  if n then return n end
  return str(call(G("GetSpellInfo"), id))
end

-- Where you are -----------------------------------------------------------------------------------------------------------
-- names: { [normalized name] = true } (empty when nothing could be read), the instance ID or nil, a label.
function F.Where()
  local names, inst, label = {}, nil, nil
  local function add(s) s = norm(s); if s then names[s] = true end end
  local ok, inside = pcall(G("IsInInstance") or error)
  if ok and bool(inside) == true then
    local ok2, name, _, _, _, _, _, _, id = pcall(G("GetInstanceInfo") or error)
    if ok2 then
      add(name)
      label = str(name)
      inst = num(id)
    end
  end
  add(call(G("GetRealZoneText")))
  add(call(G("GetZoneText")))
  label = label or str(call(G("GetRealZoneText"))) or str(call(G("GetZoneText")))
  return names, inst, label
end

-- Live readings -------------------------------------------------------------------------------------------------------------
-- Home and world latency in ms, or nil when not measured yet (both 0 right after login) or unreadable.
function F.Latency()
  local ok, _, _, home, world = pcall(G("GetNetStats") or error)
  if not ok then return nil end
  home, world = num(home), num(world)
  if not home or not world or home <= 0 or world <= 0 then return nil end
  return math.floor(home), math.floor(world)
end

function F.LatencyHigh(home, world)
  if not home or not world then return nil end
  return home >= F.LAT_HIGH and home >= world + F.LAT_GAP
end

-- The spell ID of the active stance or form, false when none is active, nil when unreadable.
function F.ActiveForm()
  local n = num(call(G("GetNumShapeshiftForms")))
  local info = G("GetShapeshiftFormInfo")
  if not n or type(info) ~= "function" then return nil end
  for i = 1, math.min(math.floor(n), 10) do
    local ok, _, active, _, id = pcall(info, i)
    if not ok then return nil end
    local a = bool(active)
    if a == nil then return nil end
    if a then return num(id) or nil end
  end
  return false
end

-- A gamepad in use: true / false, nil when unknown.
function F.Gamepad()
  local v = ask(NS("C_GamePad", "IsEnabled"))
  if v ~= nil then return v end
  local cv = str(call(NS("C_CVar", "GetCVar"), "GamePadEnable")) or str(call(G("GetCVar"), "GamePadEnable"))
  if cv == "1" then return true elseif cv == "0" then return false end
  return nil
end

-- The character, read once per change -------------------------------------------------------------------------------------
function F.MarkDirty()
  session.dirty = true
  if F.Changed then F.Changed() end
end

function F.ReadContext()
  local ctx = { at = now() }
  ctx.level = F.Level()
  ctx.class = F.Class()
  ctx.raceFile, ctx.raceName = F.Race()
  ctx.faction = F.Faction()
  ctx.profs = F.Professions()
  ctx.quests, ctx.questList, ctx.questsComplete = F.QuestLog()
  ctx.done = {}
  for _, e in ipairs(F.ENTRIES) do
    if e.who and e.who.questIDs then
      for _, id in ipairs(e.who.questIDs) do ctx.done[id] = F.QuestDone(id) end
    end
  end
  local bags, bagsOk = F.ReadBags()
  local eq, eqOk = F.ReadEquipped()
  ctx.items, ctx.itemsOk = bags, bagsOk and eqOk
  ctx.worn = eq
  for k in pairs(eq) do ctx.items[k] = true end
  ctx.where, ctx.inst, ctx.whereLabel = F.Where()
  ctx.home, ctx.world = F.Latency()
  ctx.gamepad = F.Gamepad()
  return ctx
end

function F.Context()
  if session.ctx and (not session.dirty or inCombat()) then return session.ctx end
  if inCombat() then return nil end
  session.ctx = F.ReadContext()
  session.dirty = false
  if me and session.ctx.home then
    me.lat = { home = session.ctx.home, world = session.ctx.world, at = now() }
  end
  return session.ctx
end

-- Live checks -------------------------------------------------------------------------------------------------------------
-- Each returns { state, text }: "hit" (it shows on this character now), "ok" (not now), "info" or "unknown".
F.LIVE = {}

function F.LIVE.latency(ctx)
  if not ctx.home then
    return { state = "unknown", text = "Your latency is not measured yet (it takes about half a minute after login)." }
  end
  local t = "home " .. ctx.home .. " ms, world " .. ctx.world .. " ms"
  if F.LatencyHigh(ctx.home, ctx.world) then
    return { state = "hit", text = "Now: " .. t .. ". This matches what players describe. Snagwise cannot see which "
      .. "server hosts your character, and a busy connection can show the same numbers." }
  end
  return { state = "ok", text = "Now: " .. t .. "." }
end

function F.LIVE.stance(ctx)
  if session.stanceResult then return session.stanceResult end
  return { state = "info", text = "Snagwise compares the stance you log out in with the one you log in in, "
    .. "and tells you at login when it was switched." }
end

function F.LIVE.gamepad(ctx)
  if ctx.gamepad == nil then return { state = "unknown", text = "Whether a gamepad is on could not be read." } end
  if ctx.gamepad then return { state = "hit", text = "Your gamepad is on." } end
  return { state = "ok", text = "No gamepad in use." }
end

function F.Live(e, ctx)
  local key = e.who and e.who.live
  if not key or not F.LIVE[key] or not ctx then return nil end
  local ok, r = pcall(F.LIVE[key], ctx)
  if ok and type(r) == "table" then return r end
  return { state = "unknown", text = "This check failed to read the game." }
end

-- The stance check, once after login: the stance you logged out in (saved) against the one you are in now.
function F.CheckStance()
  if not me or F.Class() ~= "WARRIOR" then return nil end
  local prev = session.prevStance
  local cur = F.ActiveForm()
  if not prev or not cur then session.stanceResult = nil; return nil end
  if cur == F.FORM_BATTLE and prev ~= cur then
    session.stanceResult = { state = "hit", form = cur, text = "You logged out in " .. (F.STANCES[prev] or "another stance")
      .. " and logged in in Battle Stance." }
  else
    session.stanceResult = { state = "ok", text = "You are in the stance you logged out in." }
  end
  return session.stanceResult
end

-- Matching ----------------------------------------------------------------------------------------------------------------
local CLASS_NAMES = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
  SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid", DEATHKNIGHT = "Death Knight" }
F.CLASS_NAMES = CLASS_NAMES

local function titleCase(s) return (tostring(s):gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end)) end

-- The filters (class, faction, level): true when passed, false when not, nil when unreadable.
function F.Filters(w, ctx)
  if not w then return true end
  if not ctx then return nil end
  local unknown = false
  if w.class then
    if not ctx.class then unknown = true
    else
      local hit = false
      for _, c in ipairs(w.class) do if c == ctx.class then hit = true end end
      if not hit then return false end
    end
  end
  if w.faction then
    if not ctx.faction then unknown = true elseif ctx.faction ~= w.faction then return false end
  end
  if w.minLevel then
    if not ctx.level then unknown = true elseif ctx.level < w.minLevel then return false end
  end
  if unknown then return nil end
  return true
end

-- Is this where the entry happens?
function F.InPlace(w, ctx)
  if not w or not (w.zones or w.inst) then return false end
  if ctx.inst and w.inst then
    for _, id in ipairs(w.inst) do if id == ctx.inst then return true end end
  end
  if w.zones and type(ctx.where) == "table" then
    for _, z in ipairs(w.zones) do if ctx.where[norm(z)] then return z end end
  end
  return false
end

-- Does an entry concern this character? state, reasons:
-- "you" (with reasons), "all" (everyone), "no", or "unknown" (a part could not be read and nothing else matched).
function F.Match(e, ctx)
  local w = e.who
  if not w then return "all", {} end
  if not ctx then return "unknown", {} end
  local pass = F.Filters(w, ctx)
  if pass == false then return "no", {} end
  local reasons, unknown = {}, false
  local hasReasonParts = w.zones or w.inst or w.quests or w.questIDs or w.items or w.prof or w.live
  if w.zones or w.inst then
    if type(ctx.where) ~= "table" or (next(ctx.where) == nil and not ctx.inst) then unknown = true
    else
      local z = F.InPlace(w, ctx)
      if z then reasons[#reasons + 1] = "you are in " .. (type(z) == "string" and z or F.Esc(ctx.whereLabel or "this instance")) end
    end
  end
  if w.quests then
    if not ctx.quests then unknown = true
    else
      for _, q in ipairs(w.quests) do
        if ctx.quests[norm(q)] then reasons[#reasons + 1] = "\"" .. q .. "\" is in your quest log" end
      end
      if not ctx.questsComplete then unknown = true end
    end
  end
  if w.questIDs then
    for _, id in ipairs(w.questIDs) do
      local d = ctx.done and ctx.done[id]
      if d == true then
        reasons[#reasons + 1] = "you completed " .. (w.quests and ("\"" .. w.quests[1] .. "\"") or ("quest " .. id))
      elseif d == nil then unknown = true end
    end
  end
  if w.items then
    for _, n in ipairs(w.items) do
      local k = norm(n)
      if ctx.worn and ctx.worn[k] then reasons[#reasons + 1] = "you wear " .. n
      elseif ctx.items and ctx.items[k] then reasons[#reasons + 1] = "you carry " .. n end
    end
    if not ctx.itemsOk then unknown = true end
  end
  if w.prof then
    if not ctx.profs then unknown = true
    else
      for p, min in pairs(w.prof) do
        local rank = ctx.profs[p]
        if rank and rank >= min then reasons[#reasons + 1] = "you have " .. titleCase(p) .. " " .. rank end
      end
    end
  end
  if w.live then
    local r = F.Live(e, ctx)
    if r and r.state == "hit" then reasons[#reasons + 1] = "it shows on this character now"
    elseif r and r.state == "unknown" then unknown = true end
  end
  -- a class entry concerns every character of that class
  if w.class and ctx.class then
    if not hasReasonParts or w.live then
      table.insert(reasons, 1, "you are a " .. (CLASS_NAMES[ctx.class] or titleCase(ctx.class:lower())))
    end
  end
  if pass == nil then return "unknown", {} end
  if #reasons > 0 then return "you", reasons end
  if not hasReasonParts and not w.class then return "all", {} end
  if unknown then return "unknown", {} end
  return "no", {}
end

function F.HereOnly(reasons)
  if #reasons == 0 then return false end
  for _, r in ipairs(reasons) do if not r:find("^you are in ") then return false end end
  return true
end

-- Marks (your own notes per snag, kept for all your characters) ----------------------------------------------------------
F.MARKS = { hit = "hit it", worked = "the workaround worked", clear = "not affected" }

function F.CharKey()
  local name = str(call(G("UnitName"), "player"))
  local realm = str(call(G("GetNormalizedRealmName"))) or (str(call(G("GetRealmName"))) or ""):gsub("[%s%-]", "")
  if not name then return nil end
  if realm == "" then return name end
  return name .. "-" .. realm
end

function F.MyMark(id)
  local key = F.CharKey()
  local m = db and key and db.marks[id] and db.marks[id][key]
  return m and m.s or nil
end

function F.SetMark(id, state)
  if not db or not F.BY_ID[id] then return false end
  local key = F.CharKey()
  if not key then return false end
  if state == nil or state == "none" then
    if db.marks[id] then
      db.marks[id][key] = nil
      if next(db.marks[id]) == nil then db.marks[id] = nil end
    end
  else
    if not F.MARKS[state] then return false end
    db.marks[id] = db.marks[id] or {}
    local n = 0
    for _ in pairs(db.marks[id]) do n = n + 1 end
    if not db.marks[id][key] and n >= F.MAX_ALTS then return false end
    db.marks[id][key] = { s = state, at = now() }
  end
  F.MarkDirty()
  return true
end

-- "Your characters: A hit it (Dec 8); B: not affected" or nil.
function F.MarksLine(id)
  local m = db and db.marks[id]
  if not m then return nil end
  local list = {}
  for k, v in pairs(m) do list[#list + 1] = { k = k, v = v } end
  table.sort(list, function(a, b) return a.k < b.k end)
  local parts = {}
  for _, x in ipairs(list) do
    local d = x.v.at and x.v.at > 0 and str(call(G("date"), "%b %d", x.v.at))
    parts[#parts + 1] = F.Esc(x.k) .. ": " .. F.MARKS[x.v.s] .. (d and (" (" .. d .. ")") or "")
  end
  if #parts == 0 then return nil end
  return "Your characters: " .. table.concat(parts, "; ")
end

-- Evaluation ----------------------------------------------------------------------------------------------------------------
-- rows: { entry, state, reasons, live, mark } for every entry; counts.
function F.Evaluate(ctx)
  local rows, counts = {}, { you = 0, here = 0, all = 0, unknown = 0, live = 0 }
  for _, e in ipairs(F.ENTRIES) do
    local state, reasons = F.Match(e, ctx)
    local row = { entry = e, state = state, reasons = reasons, mark = F.MyMark(e.id) }
    if e.who and e.who.live and state ~= "no" then row.live = F.Live(e, ctx) end
    rows[#rows + 1] = row
    if state == "you" and row.mark ~= "clear" then
      if F.HereOnly(reasons) then counts.here = counts.here + 1 else counts.you = counts.you + 1 end
      if row.live and row.live.state == "hit" then counts.live = counts.live + 1 end
    elseif state == "all" then counts.all = counts.all + 1
    elseif state == "unknown" then counts.unknown = counts.unknown + 1 end
  end
  return rows, counts
end

F.SRC_RANK = { blizzard = 1, support = 2, afterfix = 3, reports = 4 }

function F.ViewRows(view, rows)
  local out = {}
  for _, r in ipairs(rows) do
    local keep
    if view == "you" then keep = r.state == "you" and not F.HereOnly(r.reasons) and r.mark ~= "clear"
    elseif view == "here" then
      keep = false
      for _, why in ipairs(r.reasons) do if why:find("^you are in ") then keep = true end end
    elseif view == "recent" then keep = session.recent[r.entry.id] ~= nil
    elseif view == "marked" then keep = db ~= nil and db.marks[r.entry.id] ~= nil
    else keep = true end
    if keep then out[#out + 1] = r end
  end
  table.sort(out, function(a, b)
    if view == "all" and a.entry.cat ~= b.entry.cat then
      local ca, cb = 99, 99
      for i, c in ipairs(F.CATS) do if c == a.entry.cat then ca = i end if c == b.entry.cat then cb = i end end
      return ca < cb
    end
    if view == "recent" then return session.recent[a.entry.id] > session.recent[b.entry.id] end
    local la, lb = a.live and a.live.state == "hit", b.live and b.live.state == "hit"
    if la ~= lb then return la end
    return a.entry.order < b.entry.order
  end)
  return out
end

-- Lines in chat ----------------------------------------------------------------------------------------------------------------
function F.LoginQuiet() return session.quietUntil ~= nil and clockNow() < session.quietUntil end
function F.StartLoginQuiet()
  local t = clockNow()
  session.quietUntil = t > 0 and (t + F.LOGIN_QUIET) or nil
end
function F.InGrace() return session.graceUntil ~= nil and clockNow() < session.graceUntil end
function F.StartGrace()
  local t = clockNow()
  session.graceUntil = t > 0 and (t + F.GRACE) or nil
end
function F.Quiet() return F.LoginQuiet() or F.InGrace() end

local function canTell() return me ~= nil and db ~= nil and not F.Paused() and db.opts.notify end

-- Is the entry allowed a line now? again: entries that may speak at every login (the stance check).
function F.Tellable(e, again)
  if not canTell() then return false end
  if me.mute[e.id] or F.MyMark(e.id) == "clear" then return false end
  if me.told[e.id] and not (again and e.again) then return false end
  return true
end

F.SRC_SHORT = { blizzard = "Blizzard known issue", support = "confirmed by Customer Support, players say",
  afterfix = "still reported after a hotfix", reports = "player reports" }

function F.Line(list, label, hint)
  local first = list[1]
  if #list == 1 then
    return "known snag" .. (label and (" for " .. F.Esc(label)) or "") .. ": " .. first.title .. " ("
      .. F.SRC_SHORT[first.src] .. "). /snag show " .. first.id
  end
  return plural(#list, "known snag") .. (label and (" for " .. F.Esc(label)) or "") .. ": " .. first.title
    .. " and " .. plural(#list - 1, "more") .. ". " .. (hint or "/snag recent")
end

-- Says one line for the entries that may speak, or keeps them for later (combat, quiet time). Returns the count said.
function F.Tell(list, label, hint, again)
  local keep = {}
  for _, e in ipairs(list) do if F.Tellable(e, again) then keep[#keep + 1] = e end end
  if #keep == 0 then return 0 end
  if inCombat() or F.Quiet() then
    for _, e in ipairs(keep) do
      local dup = false
      for _, q in ipairs(session.queue) do if q.id == e.id then dup = true end end
      if not dup and #session.queue < 20 then session.queue[#session.queue + 1] = { id = e.id, again = again } end
    end
    F.ScheduleFlush()
    return 0
  end
  local t = clockNow()
  for i, e in ipairs(keep) do
    me.told[e.id] = true
    session.recent[e.id] = t + i / 1000
  end
  say(F.Line(keep, label, hint))
  return #keep
end

-- After quiet time, one timer to say what was kept; combat waits for PLAYER_REGEN_ENABLED instead.
function F.ScheduleFlush()
  if session.flushPending or #session.queue == 0 or inCombat() then return end
  local t = clockNow()
  local wait = math.max(session.quietUntil or 0, session.graceUntil or 0) - t
  if wait < 0 then wait = 0 end
  session.flushPending = true
  if not after(wait + 0.2, function() session.flushPending = false; F.Flush() end) then session.flushPending = false end
end

function F.Flush()
  if #session.queue == 0 then return 0 end
  if inCombat() then return 0 end
  if F.Quiet() then F.ScheduleFlush(); return 0 end
  local q = session.queue
  session.queue = {}
  local list, again = {}, false
  for _, x in ipairs(q) do
    local e = F.BY_ID[x.id]
    if e then list[#list + 1] = e; again = again or x.again end
  end
  return F.Tell(list, nil, "/snag recent", again)
end

-- Candidates per trigger ---------------------------------------------------------------------------------------------------
local function passes(e, ctx) return F.Filters(e.who, ctx) == true end

function F.ZoneSnags(ctx)
  local out = {}
  for _, e in ipairs(F.ENTRIES) do
    local w = e.who
    if w and (w.zones or w.inst) and passes(e, ctx) and F.InPlace(w, ctx) then out[#out + 1] = e end
  end
  return out
end

function F.QuestSnags(ctx, title)
  local out = {}
  local t = norm(title)
  for _, e in ipairs(F.ENTRIES) do
    local w = e.who
    if w and w.quests and passes(e, ctx) then
      for _, q in ipairs(w.quests) do
        if (t and norm(q) == t) or (not t and ctx.quests and ctx.quests[norm(q)]) then out[#out + 1] = e; break end
      end
    end
  end
  return out
end

function F.NpcSnags(ctx, kind, npc)
  local out = {}
  npc = norm(npc)
  for _, e in ipairs(F.ENTRIES) do
    local w = e.who
    if w and w.on and passes(e, ctx) then
      for _, k in ipairs(w.on) do
        if k == kind then
          local ok = true
          if w.npcs then
            ok = false
            for _, n in ipairs(w.npcs) do if npc and norm(n) == npc then ok = true end end
          end
          if ok then out[#out + 1] = e end
          break
        end
      end
    end
  end
  return out
end

function F.LiveSnags(ctx, again)
  local out = {}
  for _, e in ipairs(F.ENTRIES) do
    if e.who and e.who.live and (again or not e.again) and F.Filters(e.who, ctx) ~= false then
      local r = F.Live(e, ctx)
      if r and r.state == "hit" then out[#out + 1] = e end
    end
  end
  return out
end

-- Triggers ------------------------------------------------------------------------------------------------------------------
function F.CheckZone()
  if not canTell() then return 0 end
  -- in combat the zone is read after the fight instead
  if inCombat() then session.zonePending = true; return 0 end
  session.zonePending = false
  session.dirty = true
  local ctx = F.Context()
  if not ctx then return 0 end
  local n = F.Tell(F.ZoneSnags(ctx), ctx.whereLabel, "/snag here")
  return n + F.Tell(F.LiveSnags(ctx, false), nil, "/snag you")
end

function F.OnZone(quiet)
  session.zoneToken = session.zoneToken + 1
  local tok = session.zoneToken
  F.MarkDirty()
  if quiet or not canTell() then return end
  after(F.SETTLE, function()
    if tok ~= session.zoneToken then return end
    F.CheckZone()
  end)
end

function F.LoginChecks()
  if not me then return 0 end
  F.CheckStance()
  if not canTell() or inCombat() then
    -- the stance line waits for the end of combat like any other
    if canTell() and session.stanceResult and session.stanceResult.state == "hit" then
      F.Tell({ F.BY_ID.warrior_stance }, nil, nil, true)
    end
    -- the dungeon you logged in inside is read after the fight, like a zone change in combat
    if canTell() then session.zonePending = true end
    return 0
  end
  session.dirty = true
  local ctx = F.Context()
  if not ctx then return 0 end
  -- logging in inside a dungeon: its snags come now, after the quiet time
  local n = F.Tell(F.ZoneSnags(ctx), ctx.whereLabel, "/snag here")
  return n + F.Tell(F.LiveSnags(ctx, true), nil, "/snag you", true)
end

function F.OnQuestOffered()
  if not canTell() or inCombat() then return 0 end
  local title = str(call(G("GetTitleText")))
  if not title then return 0 end
  local ctx = F.Context()
  if not ctx then return 0 end
  return F.Tell(F.QuestSnags(ctx, title), nil, "/snag recent")
end

-- QUEST_ACCEPTED: (questID) on 12.x, (questLogIndex, questID) on older clients. The quest may not be in the log yet,
-- so its title is asked for by ID; without one the whole log is matched.
function F.OnQuestAccepted(a1, a2)
  session.dirty = true
  if not canTell() then return 0 end
  -- a quest taken in combat is looked at after the fight
  if inCombat() then
    session.questsPending = session.questsPending or {}
    if #session.questsPending < 20 then session.questsPending[#session.questsPending + 1] = { a1, a2 } end
    return 0
  end
  local ctx = F.Context()
  if not ctx then return 0 end
  local id = num(a2) or num(a1)
  local title = id and str(call(NS("C_QuestLog", "GetTitleForQuestID"), id))
  -- a known title: only that quest's snags; no title: the whole log is matched instead
  return F.Tell(F.QuestSnags(ctx, title), nil, "/snag recent")
end

function F.OnNpc(kind)
  if not canTell() or inCombat() then return 0 end
  -- class trainers only: a profession trainer, or one that cannot be told apart, gets no line
  if kind == "trainer" and ask(G("IsTradeskillTrainer")) ~= false then return 0 end
  local ctx = F.Context()
  if not ctx then return 0 end
  local npc = str(call(G("UnitName"), "npc"))
  if kind == "merchant" and not npc then return 0 end
  return F.Tell(F.NpcSnags(ctx, kind, npc), nil, "/snag recent")
end

-- Tooltips ----------------------------------------------------------------------------------------------------------------
F.YELLOW, F.GREY, F.WHITE, F.GREEN, F.RED, F.BLUE = "|cffffd060", "|cff909090", "|cffffffff", "|cff80e080", "|cffff8060", "|cff80c0e0"

function F.TipLines(kind, name)
  local k = norm(name)
  if not k then return nil end
  local list = (kind == "spell" and F.TIP_SPELLS or F.TIP_ITEMS)[k]
  if not list then return nil end
  local out = {}
  for _, t in ipairs(list) do
    out[#out + 1] = "Snagwise: " .. t.text .. " (" .. F.SRC_SHORT[t.entry.src] .. ", latest " .. F.ShortDate(t.entry.last) .. ")"
  end
  return out
end

local function tipAllowed() return db ~= nil and db.opts.tooltip and not F.Paused() end

function F.AddTip(tip, kind, name)
  if not tipAllowed() or type(tip) ~= "table" or type(tip.AddLine) ~= "function" then return 0 end
  local lines = F.TipLines(kind, name)
  if not lines then return 0 end
  for _, l in ipairs(lines) do pcall(tip.AddLine, tip, l, 0.44, 0.75, 0.63, true) end
  return #lines
end

-- The English name the data knows for an item: by name on an English client, by ID otherwise.
local function itemTipName(name, id)
  name = norm(name)
  if name and F.TIP_ITEMS[name] then return name end
  if name and F.English() then return nil end
  local known = num(id) and F.ITEM_IDS[num(id)]
  return known and norm(known) or nil
end

function F.OnItemTooltip(tip, data)
  if not tipAllowed() then return end
  local id = type(data) == "table" and num(data.id) or nil
  local name
  if type(tip) == "table" and type(tip.GetItem) == "function" then
    local ok, n, link = pcall(tip.GetItem, tip)
    if ok then
      name = str(n) or (F.LinkName(link))
      id = id or F.LinkID(link)
    end
  end
  if not name and id then name = str(call(NS("C_Item", "GetItemNameByID"), id)) end
  local k = itemTipName(name, id)
  if k then F.AddTip(tip, "item", k) end
end

function F.OnSpellTooltip(tip, data)
  if not tipAllowed() then return end
  local id = type(data) == "table" and num(data.id) or nil
  local name
  if not id and type(tip) == "table" and type(tip.GetSpell) == "function" then
    local ok, n, a, b = pcall(tip.GetSpell, tip)
    if ok then name = str(n); id = num(b) or num(a) end
  end
  if id and F.SPELL_IDS[id] then name = F.SPELL_IDS[id]
  elseif id and not name then name = F.SpellName(id) end
  if name and (F.English() or F.TIP_SPELLS[norm(name)]) then F.AddTip(tip, "spell", name) end
end

function F.InstallTooltips()
  if F.tipHooked then return end
  F.tipHooked = true
  local function want(tip) return tip == G("GameTooltip") or tip == G("ItemRefTooltip") end
  local P, E = G("TooltipDataProcessor"), G("Enum")
  if type(P) == "table" and P.AddTooltipPostCall and E and type(E.TooltipDataType) == "table" then
    if E.TooltipDataType.Item then
      pcall(P.AddTooltipPostCall, E.TooltipDataType.Item, function(tip, data)
        if want(tip) then pcall(F.OnItemTooltip, tip, data) end
      end)
    end
    if E.TooltipDataType.Spell then
      pcall(P.AddTooltipPostCall, E.TooltipDataType.Spell, function(tip, data)
        if want(tip) then pcall(F.OnSpellTooltip, tip, data) end
      end)
    end
    return
  end
  for _, tip in ipairs({ G("GameTooltip"), G("ItemRefTooltip") }) do
    if type(tip) == "table" and tip.HookScript then
      pcall(tip.HookScript, tip, "OnTooltipSetItem", function(t) pcall(F.OnItemTooltip, t) end)
      pcall(tip.HookScript, tip, "OnTooltipSetSpell", function(t) pcall(F.OnSpellTooltip, t) end)
    end
  end
end

-- Bug report text -----------------------------------------------------------------------------------------------------------
-- Map ID and position (0-100, one decimal) or nil; inside many instances the position is not given.
function F.Position()
  local id = num(call(NS("C_Map", "GetBestMapForUnit"), "player"))
  if not id then return nil end
  local pos = call(NS("C_Map", "GetPlayerMapPosition"), id, "player")
  if type(pos) ~= "table" or type(pos.GetXY) ~= "function" then return id end
  local ok, x, y = pcall(pos.GetXY, pos)
  x, y = ok and num(x), ok and num(y)
  if not x or not y or (x == 0 and y == 0) then return id end
  return id, math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10
end

function F.ReportText(e)
  if not inCombat() then session.dirty = true end
  local ctx = F.Context() or {}
  local out = { "WoW: Forever bug report" }
  local t = now()
  local d = str(call(G("date"), "!%Y-%m-%d %H:%M UTC", t))
  out[#out + 1] = "When: " .. (d or "?") .. " (fill in what you saw)"
  local who = {}
  if ctx.level then who[#who + 1] = "level " .. ctx.level end
  if ctx.raceName then who[#who + 1] = ctx.raceName end
  if ctx.class then who[#who + 1] = CLASS_NAMES[ctx.class] or ctx.class end
  if ctx.faction then who[#who + 1] = "(" .. ctx.faction .. ")" end
  out[#out + 1] = "Character: " .. (#who > 0 and table.concat(who, " ") or "could not be read")
  local where = ctx.whereLabel or "could not be read"
  local sub = str(call(G("GetSubZoneText")))
  if sub and sub ~= where then where = where .. ", " .. sub end
  if ctx.inst then where = where .. " (instance " .. ctx.inst .. ")" end
  out[#out + 1] = "Where: " .. where
  local map, x, y = F.Position()
  if map then out[#out + 1] = "Map: " .. map .. (x and (" at " .. x .. ", " .. y) or " (no position here)") end
  if ctx.home then out[#out + 1] = "Latency: home " .. ctx.home .. " ms, world " .. ctx.world .. " ms" end
  if ctx.questList then
    if #ctx.questList == 0 then out[#out + 1] = "Quests in log: none"
    else
      out[#out + 1] = "Quests in log:"
      for i, q in ipairs(ctx.questList) do
        if i > F.MAX_QUESTS then out[#out + 1] = "  ...and " .. (#ctx.questList - F.MAX_QUESTS) .. " more"; break end
        out[#out + 1] = "  " .. F.Cut(q.title or "?", F.MAX_STR) .. (q.id and (" (" .. q.id .. ")") or "")
      end
    end
  end
  if e then
    out[#out + 1] = "Looks like: " .. e.title .. " - " .. F.FORUM .. e.threads[1]
  end
  out[#out + 1] = ""
  out[#out + 1] = "What happened:"
  out[#out + 1] = "What I expected:"
  out[#out + 1] = "Steps to see it again:"
  return F.Plain(table.concat(out, "\n"))
end

-- Saved variables ------------------------------------------------------------------------------------------------------------------
F.DEFAULTS = { tooltip = true, notify = true }

function F.Sanitize(raw)
  local d = type(raw) == "table" and raw or {}
  local out = { v = 1, opts = {}, chars = {}, marks = {} }
  local o = type(d.opts) == "table" and d.opts or {}
  for k, v in pairs(F.DEFAULTS) do
    if type(o[k]) == "boolean" then out.opts[k] = o[k] else out.opts[k] = v end
  end
  local n = 0
  if type(d.chars) == "table" then
    for k, c in pairs(d.chars) do
      if n >= F.MAX_ALTS then break end
      if type(k) == "string" and not isSecret(k) and #k <= 64 and type(c) == "table" and type(c.class) == "string"
        and CLASS_NAMES[c.class] then
        local lv, you, at = num(c.level), num(c.you), num(c.at)
        if lv and you and at and lv >= 1 and lv <= F.CAP and you >= 0 and you <= 1000 and at > 0 then
          local row = { class = c.class, level = math.floor(lv), you = math.floor(you), at = math.floor(at) }
          if type(c.lat) == "table" then
            local h, w, la = num(c.lat.home), num(c.lat.world), num(c.lat.at)
            if h and w and la and h > 0 and w > 0 and h < 100000 and w < 100000 and la > 0 then
              row.lat = { home = math.floor(h), world = math.floor(w), at = math.floor(la) }
            end
          end
          out.chars[k] = row
          n = n + 1
        end
      end
    end
  end
  if type(d.marks) == "table" then
    for id, list in pairs(d.marks) do
      if type(id) == "string" and F.BY_ID[id] and type(list) == "table" then
        local m, c = {}, 0
        for k, v in pairs(list) do
          if c >= F.MAX_ALTS then break end
          if type(k) == "string" and #k <= 64 and type(v) == "table" and type(v.s) == "string" and F.MARKS[v.s] then
            local at = num(v.at)
            m[k] = { s = v.s, at = (at and at > 0) and math.floor(at) or 0 }
            c = c + 1
          end
        end
        if c > 0 then out.marks[id] = m end
      end
    end
  end
  return out
end

function F.SanitizeChar(raw)
  local d = type(raw) == "table" and raw or {}
  local out = { told = {}, mute = {} }
  if d.paused == true then out.paused = true end
  for _, key in ipairs({ "told", "mute" }) do
    if type(d[key]) == "table" then
      for id, v in pairs(d[key]) do
        if type(id) == "string" and F.BY_ID[id] and v == true then out[key][id] = true end
      end
    end
  end
  local s = num(d.stance)
  if s and F.STANCES[s] then out.stance = s end
  if type(d.lat) == "table" then
    local h, w, at = num(d.lat.home), num(d.lat.world), num(d.lat.at)
    if h and w and at and h > 0 and w > 0 and h < 100000 and w < 100000 and at > 0 then
      out.lat = { home = math.floor(h), world = math.floor(w), at = math.floor(at) }
    end
  end
  return out
end

function F.Init()
  SnagwiseDB = F.Sanitize(SnagwiseDB)
  SnagwiseCharDB = F.SanitizeChar(SnagwiseCharDB)
  db, me = SnagwiseDB, SnagwiseCharDB
  F.db, F.me = db, me
  session.ctx = nil
  session.dirty = true
  session.prevStance = me.stance
  session.stanceResult = nil
end

-- Keeps this character's summary for the alts list. Only a complete read is stored.
function F.SaveSummary(ctx, counts)
  if not db or not ctx or not counts or not ctx.class or not ctx.level then return false end
  local key = F.CharKey()
  local t = now()
  if not key or t <= 0 then return false end
  local row = { class = ctx.class, level = ctx.level, you = counts.you, at = t }
  if ctx.home then row.lat = { home = ctx.home, world = ctx.world, at = t }
  elseif me and me.lat then row.lat = me.lat end
  db.chars[key] = row
  local n, oldest, oldKey = 0, nil, nil
  for k, c in pairs(db.chars) do
    n = n + 1
    if not oldest or c.at < oldest then oldest, oldKey = c.at, k end
  end
  if n > F.MAX_ALTS and oldKey then db.chars[oldKey] = nil end
  return true
end

-- Text for the views -----------------------------------------------------------------------------------------------------------
function F.DaysOld()
  local t = now()
  if t <= 0 then return nil end
  return math.max(0, math.floor((t - F.DATA_AT) / 86400))
end
function F.Stale()
  local d = F.DaysOld()
  return d ~= nil and d > F.STALE_DAYS
end

function F.SourceText(e)
  local s
  if e.src == "blizzard" then s = "Blizzard's Known Issues thread (Nov 5)"
  elseif e.src == "support" then s = "Players quote Customer Support confirming it; not in Blizzard's known issues"
  elseif e.src == "afterfix" then s = "Blizzard's hotfix notes say fixed on " .. F.ShortDate(e.fixed) .. "; players report it after that"
  else s = "Player reports on the official forum, not confirmed by Blizzard" end
  local refs = {}
  for _, t in ipairs(e.threads) do refs[#refs + 1] = "t/" .. t end
  return s .. ". Latest " .. F.ShortDate(e.last) .. ", " .. plural(e.n, "post") .. " (" .. table.concat(refs, ", ") .. ")."
end

function F.EntryLines(row, noMarks)
  local e = row.entry
  local out = {}
  local who = ""
  if row.state == "all" then who = F.GREY .. " (everyone)|r"
  elseif row.state == "unknown" then who = F.GREY .. " (could not check whether it concerns you)|r" end
  out[#out + 1] = { F.YELLOW .. "[" .. e.id .. "]|r " .. e.title .. who, F.WHITE }
  if row.state == "you" and #row.reasons > 0 then
    out[#out + 1] = { "Why you: " .. table.concat(row.reasons, "; ") .. ".", F.BLUE }
  end
  if row.live and row.live.state ~= "ok" then
    out[#out + 1] = { row.live.text, row.live.state == "hit" and F.RED or F.GREY }
  end
  out[#out + 1] = { e.text, F.GREY }
  if e.wa then
    local tag = e.waSrc == "players" and "What players say helps (not confirmed): " or "Advice: "
    out[#out + 1] = { tag .. e.wa, F.GREEN }
  end
  out[#out + 1] = { F.SourceText(e), F.GREY }
  local m = not noMarks and F.MarksLine(e.id)
  if m then out[#out + 1] = { m, F.BLUE } end
  return out
end

F.VIEWS = { "you", "here", "recent", "all", "marked", "alts" }
F.VIEW_TITLES = { you = "For you", here = "Here", recent = "Recent", all = "All snags", marked = "Marked", alts = "Alts" }

function F.DataLine()
  local s = "snags known on " .. F.ShortDate(F.DATA_DATE) .. ", 2026"
  local d = F.DaysOld()
  if F.Stale() then s = s .. " (" .. d .. " days ago: newer snags and fixes are missing, update Snagwise)" end
  return s
end

function F.StatusLine(counts)
  local parts = {}
  parts[#parts + 1] = F.Paused() and "paused on this character" or "on"
  if counts then
    parts[#parts + 1] = plural(counts.you, "snag") .. " for you"
    if counts.here > 0 then parts[#parts + 1] = counts.here .. " here" end
    if counts.live > 0 then parts[#parts + 1] = counts.live .. " showing now" end
  else
    parts[#parts + 1] = "your character cannot be read right now"
  end
  parts[#parts + 1] = F.DataLine()
  return table.concat(parts, "; ")
end

function F.AltsText()
  local out, list = {}, {}
  for k, c in pairs(db.chars) do list[#list + 1] = { key = k, c = c } end
  table.sort(list, function(a, b) return a.key < b.key end)
  if #list == 0 then return { F.GREY .. "No character read yet. Each character is read when you open /snag on it.|r" } end
  local mine = F.CharKey()
  for _, x in ipairs(list) do
    local c = x.c
    local line = (x.key == mine and (F.GREEN .. "> |r") or "  ") .. F.WHITE .. F.Esc(x.key) .. "|r " .. F.GREY .. "("
      .. c.level .. " " .. (CLASS_NAMES[c.class] or c.class) .. ")|r: " .. plural(c.you, "snag")
    if c.lat then
      local high = F.LatencyHigh(c.lat.home, c.lat.world)
      line = line .. ", latency home " .. c.lat.home .. " / world " .. c.lat.world .. " ms"
        .. (high and (F.RED .. " (home much higher)|r") or "")
    end
    local hits = 0
    for _, m in pairs(db.marks) do if m[x.key] and m[x.key].s == "hit" then hits = hits + 1 end end
    if hits > 0 then line = line .. ", marked " .. hits .. " hit" end
    out[#out + 1] = line .. F.GREY .. " (read " .. F.Ago(now() - c.at) .. ")|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = F.GREY .. "Latency is from each character's last read and changes with your connection. A home "
    .. "latency far above the world latency on old characters only, with new ones fine, is what players with a "
    .. "far-away home server describe.|r"
  return out
end

function F.ViewText(view)
  local ctx = F.Context()
  local out = {}
  local rows, counts
  if ctx then rows, counts = F.Evaluate(ctx) end
  out[#out + 1] = F.YELLOW .. F.StatusLine(counts) .. ".|r"
  out[#out + 1] = ""
  if view == "alts" then
    for _, l in ipairs(F.AltsText()) do out[#out + 1] = l end
    return table.concat(out, "\n"), counts, rows, ctx
  end
  if not rows then
    out[#out + 1] = F.GREY .. "Snagwise reads your character out of combat. Try again in a moment.|r"
    return table.concat(out, "\n"), counts, rows, ctx
  end
  local list = F.ViewRows(view, rows)
  if #list == 0 then
    local empty = { you = "No snag concerns this character beyond the ones for everyone (All snags).",
      here = "No known snag for " .. F.Esc(ctx.whereLabel or "this zone") .. ".",
      recent = "No snag line in chat since login.", marked = "You have not marked any snag yet: /snag mark <id> hit|worked|clear",
      all = "No entries." }
    out[#out + 1] = F.GREY .. (empty[view] or "Nothing here.") .. "|r"
  end
  local cat
  for _, r in ipairs(list) do
    if view == "all" and r.entry.cat ~= cat then
      cat = r.entry.cat
      out[#out + 1] = F.YELLOW .. "== " .. (F.CAT_TITLES[cat] or cat) .. " ==|r"
    end
    for _, l in ipairs(F.EntryLines(r)) do out[#out + 1] = l[2] .. l[1] .. "|r" end
    out[#out + 1] = ""
  end
  if view == "you" and counts.unknown > 0 then
    out[#out + 1] = F.GREY .. plural(counts.unknown, "snag") .. " could not be checked (a part of your character "
      .. "could not be read); see All snags.|r"
  end
  out[#out + 1] = F.GREY .. "Snagwise lists problems players keep running into, with their source. It is not "
    .. "Blizzard's list; player reports are marked as such. Names are matched in English.|r"
  return table.concat(out, "\n"), counts, rows, ctx
end

function F.CopyText(e)
  local ctx = F.Context()
  local state, reasons = F.Match(e, ctx)
  local row = { entry = e, state = state, reasons = reasons, live = ctx and e.who and e.who.live and F.Live(e, ctx) or nil }
  local out = { "WoW: Forever known snag (Snagwise, data of " .. F.ShortDate(F.DATA_DATE) .. ", 2026)" }
  -- text to share: your marks carry character names, so they stay out
  for _, l in ipairs(F.EntryLines(row, true)) do out[#out + 1] = l[1] end
  for _, t in ipairs(e.threads) do out[#out + 1] = F.FORUM .. t end
  return F.Plain(table.concat(out, "\n"))
end

-- Search: exact id first, then every word in id, title, text or category.
function F.Find(query)
  query = trim(str(query) or ""):lower()
  if query == "" then return {} end
  local e = F.BY_ID[query]
  if e then return { e } end
  local hits, words = {}, {}
  for w in query:gmatch("%S+") do words[#words + 1] = w end
  for _, x in ipairs(F.ENTRIES) do
    local hay = (x.id .. " " .. x.title .. " " .. x.text .. " " .. (x.wa or "") .. " " .. x.cat .. " "
      .. (F.CAT_TITLES[x.cat] or "")):lower()
    local all = true
    for _, w in ipairs(words) do if not hay:find(w, 1, true) then all = false; break end end
    if all then hits[#hits + 1] = x end
  end
  return hits
end

-- Slash ---------------------------------------------------------------------------------------------------------------------------------
F.HELP = {
  "/snag - the window: known snags for this character   /snag status",
  "/snag you | here | recent | all | marked | alts - open that list",
  "/snag find <words>   /snag show <id>   /snag copy <id> - text with the forum links",
  "/snag mark <id> hit|worked|clear|none - your own note, shown on all your characters",
  "/snag mute <id> | unmute <id> - no more lines for one snag   /snag report [id] - bug report notes to copy",
  "/snag notify on|off - lines in chat   /snag tooltip on|off   /snag reset - lines again   /snag off | on",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

local function listLine(e) return e.title .. F.GREY .. " (/snag show " .. e.id .. ")|r" end

local function pick(arg)
  local hits = F.Find(arg)
  if #hits == 1 then return hits[1] end
  if #hits == 0 then say("no snag matches \"" .. F.Esc(F.Cut(arg, 40)) .. "\". /snag find <words>"); return nil end
  say(plural(#hits, "snag") .. " match:")
  for i, e in ipairs(hits) do if i > 8 then break end say(listLine(e)) end
  return nil
end

function F.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.queue = {}
    if F.HideAll then F.HideAll() end
    say("paused on this character: no lines in chat and no tooltip lines. /snag on to resume.")
  else
    say("on: lines in chat and tooltip lines are back.")
  end
end

function F.Slash(input)
  if not me then return end
  local raw = trim(str(input) or "")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then F.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then F.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(F.HELP) do say(l) end
  elseif cmd == "status" then
    if inCombat() then say(F.StatusLine(nil) .. "."); return end
    local ctx = F.Context()
    local counts
    if ctx then local _; _, counts = F.Evaluate(ctx) end
    say(F.StatusLine(counts) .. ".")
  elseif cmd == "" or F.VIEW_TITLES[cmd] then
    if inCombat() then say("after combat."); return end
    local view = cmd ~= "" and cmd or nil
    if F.Toggle then F.Toggle(view) else say(F.ViewText(view or "you")) end
  elseif cmd == "find" then
    if arg == "" then say("usage: /snag find <words>"); return end
    local hits = F.Find(larg)
    if #hits == 0 then say("no snag matches \"" .. F.Esc(F.Cut(arg, 40)) .. "\"."); return end
    for i, e in ipairs(hits) do
      if i > 8 then say("...and " .. plural(#hits - 8, "more")); break end
      say(listLine(e))
    end
  elseif cmd == "show" or cmd == "copy" then
    if arg == "" then say("usage: /snag " .. cmd .. " <id or words>"); return end
    local e = pick(larg)
    if not e then return end
    if inCombat() then say("after combat."); return end
    if cmd == "copy" and F.ShowCopy then F.ShowCopy(F.CopyText(e))
    else
      local ctx = F.Context()
      local st, rs = F.Match(e, ctx)
      local row = { entry = e, state = st, reasons = rs, live = ctx and e.who and e.who.live and F.Live(e, ctx) or nil }
      for _, l in ipairs(F.EntryLines(row)) do say(l[2] .. l[1] .. "|r") end
    end
  elseif cmd == "report" then
    if inCombat() then say("after combat."); return end
    local e
    if arg ~= "" then e = pick(larg); if not e then return end end
    local text = F.ReportText(e)
    if F.ShowCopy then F.ShowCopy(text) else say(text) end
  elseif cmd == "mark" then
    local id, state = larg:match("^(%S+)%s*(%S*)$")
    if not id or not F.BY_ID[id] then say("usage: /snag mark <id> hit|worked|clear|none (ids: /snag find)"); return end
    state = state ~= "" and state or "hit"
    if state ~= "none" and not F.MARKS[state] then say("mark with hit, worked, clear or none."); return end
    if F.SetMark(id, state) then
      say(F.BY_ID[id].title .. ": " .. (state == "none" and "mark removed" or F.MARKS[state]) .. " on this character.")
    else say("could not save the mark.") end
  elseif cmd == "mute" or cmd == "unmute" then
    local e = arg ~= "" and F.BY_ID[larg]
    if not e then say("usage: /snag " .. cmd .. " <id>"); return end
    me.mute[e.id] = cmd == "mute" or nil
    say(e.title .. ": " .. (cmd == "mute" and "no more lines on this character." or "lines again."))
  elseif cmd == "tooltip" or cmd == "notify" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  elseif cmd == "reset" then
    if larg == "confirm" or (session.clearAsk and clockNow() - session.clearAsk <= 10) then
      session.clearAsk = nil
      me.told = {}
      say("every snag can give its line again on this character.")
    else
      session.clearAsk = clockNow()
      say("this lets every snag give its line again on this character. Type /snag reset again within 10 s to confirm.")
    end
  else
    for _, l in ipairs(F.HELP) do say(l) end
  end
end

-- /snag is claimed only at login and only if no other addon uses it; /snagwise always.
function F.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = G("hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= F.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "SNAGWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function F.RegisterSlash(claim)
  SLASH_SNAGWISE1 = "/snagwise"
  if claim and SLASH_SNAGWISE2 == nil and not F.SlashTaken("/snag") then SLASH_SNAGWISE2 = "/snag" end
  F.cmd = (SLASH_SNAGWISE2 == "/snag") and "/snag" or "/snagwise"
  SlashCmdList.SNAGWISE = F.Slash
end

-- Events -----------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
F.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED",
  "QUEST_LOG_UPDATE", "QUEST_DETAIL", "QUEST_ACCEPTED", "SKILL_LINES_CHANGED", "TRAINER_SHOW", "MERCHANT_SHOW",
  "MERCHANT_CLOSED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "TRADE_CLOSED", "MAIL_CLOSED", "UPDATE_SHAPESHIFT_FORM",
  "PLAYER_LOGOUT" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local DIRTY = { BAG_UPDATE_DELAYED = true, PLAYER_EQUIPMENT_CHANGED = true, QUEST_LOG_UPDATE = true,
  SKILL_LINES_CHANGED = true, PLAYER_LEVEL_UP = true, UPDATE_SHAPESHIFT_FORM = true }
local GRACE = { MERCHANT_CLOSED = true, BANKFRAME_CLOSED = true, TRADE_CLOSED = true, MAIL_CLOSED = true }

function F.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Snagwise" then return end
    F.Init()
    F.StartLoginQuiet()
    F.RegisterSlash(false)
    F.InstallTooltips()
    if F.InitUI then F.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = ask(G("InCombatLockdown")) == true
    F.StartLoginQuiet()
    F.RegisterSlash(true)
  elseif event == "PLAYER_ENTERING_WORLD" then
    local login, reload = ...
    local quiet = bool(login) == true or bool(reload) == true
    if quiet then
      F.StartLoginQuiet()
      after(F.LOGIN_QUIET + 1, F.LoginChecks)
    end
    F.OnZone(quiet)
  elseif event == "ZONE_CHANGED_NEW_AREA" then F.OnZone(false)
  elseif event == "PLAYER_REGEN_DISABLED" then
    if F.HideForCombat then F.HideForCombat() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if session.zonePending then F.CheckZone() end
    local qp = session.questsPending
    session.questsPending = nil
    for _, q in ipairs(qp or {}) do F.OnQuestAccepted(q[1], q[2]) end
    F.Flush()
  elseif event == "QUEST_DETAIL" then F.OnQuestOffered()
  elseif event == "QUEST_ACCEPTED" then F.OnQuestAccepted(...)
  elseif DIRTY[event] then
    -- the login stance result is about login only: it clears once you change stance
    local sr = session.stanceResult
    if event == "UPDATE_SHAPESHIFT_FORM" and sr and sr.form then
      local cur = F.ActiveForm()
      if cur and cur ~= sr.form then session.stanceResult = nil end
    end
    F.MarkDirty()
  elseif event == "TRAINER_SHOW" then F.OnNpc("trainer")
  elseif event == "MERCHANT_SHOW" then F.OnNpc("merchant")
  elseif event == "BANKFRAME_OPENED" then F.OnNpc("bank")
  elseif GRACE[event] then F.StartGrace()
  elseif event == "PLAYER_LOGOUT" then
    if F.Class() == "WARRIOR" then
      local form = F.ActiveForm()
      if form and F.STANCES[form] then me.stance = form end
    end
    if not inCombat() then
      local ctx = F.ReadContext()
      local _, counts = F.Evaluate(ctx)
      F.SaveSummary(ctx, counts)
    end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(F.OnEvent, ...)
  if not ok and F.debug then say("error: " .. tostring(err)) end
end)

F.BuildIndex()
