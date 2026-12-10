-- Grantwise: did the quest really teach you the spell?
-- WoW: Forever players report class and profession quests that promise a spell ("You will learn: Feed Pet") and then
-- do not teach it: Feed Pet and Revive Pet after the hunter taming quests, Smelt Dark Iron after the Blackrock Depths
-- quest, Apprentice Riding after the level 40 paladin mount quest. Some of those spells showed up hours later, some
-- never did, and the game says nothing either way.
-- * At the turn-in window Grantwise reads the spells the quest's reward panel promises (the game's own data).
-- * After the turn-in it checks your spellbook (and, for recipes, your profession list) and tells you once, out of
--   combat, if a promised spell is still missing a minute later. It keeps checking, and tells you if it arrives late.
-- * It keeps ticket-ready text, and remembers account-wide which quests taught your characters which spells, so an
--   alt of the same class sees "your other hunter learned Feed Pet from this quest at level 10".
-- Read-only: quest window, spellbook and profession APIs out of combat. Nothing is sent, clicked or automated.
Grantwise = {}
local M = Grantwise
M.VERSION = "0.1.1"
M.GRACE = 60              -- seconds after the turn-in before a missing spell is called missing
M.CHECK_AT = { 3, 15, 61 } -- checks after the turn-in (seconds); later ones come from spellbook events
M.LATE_AFTER = 300        -- a spell that arrives later than this (or after being missing) "arrived late"
M.OFFER_TTL = 600         -- a reward panel read is used for a turn-in within this many seconds
M.QUIET = 15              -- seconds after a loading screen with nothing said in chat
M.RECENT = 600            -- verdicts about turn-ins older than this are not said in chat at login (window only)
M.MAX_CHECKS = 40         -- checks kept per character
M.MAX_SEEN = 300          -- quests remembered account-wide
M.MAX_SPELLS = 8          -- spells read per quest
M.MAX_TEXT = 120          -- longest stored name or title
M.SCAN_GAP = 1            -- seconds between spellbook rescans
M.MAX_BOOK = 1500         -- spellbook entries read at most

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v)
  if type(v) == "string" and not isSecret(v) and v ~= "" then
    if #v > M.MAX_TEXT then v = v:sub(1, M.MAX_TEXT) end
    return v
  end
end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
M.isSecret, M.str, M.num, M.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
M.call = call
-- A function from a namespace (C_SpellBook.IsSpellKnown) or a global, nil when this client has none.
local function api(ns, fn)
  local t = rawget(_G, ns)
  if type(t) == "table" then
    local f = t[fn]
    if type(f) == "function" then return f end
  end
end
local function global(name) local f = rawget(_G, name); if type(f) == "function" then return f end end
M.api, M.global = api, global

local db, me
local session = { combat = false, offers = {}, turned = {}, bookSeen = false, pewAt = nil, loginDone = false,
  queue = {}, seq = 0, dirty = false, lastScan = -100, scanQueued = false, tradeOpen = false, book = nil }
M.session = session

function M.Now() return num(call(global("time"))) or 0 end
local function clockNow() return num(call(global("GetTime"))) or 0 end
-- "|" starts an escape sequence in chat and font strings: text from the game is shown as it is.
function M.esc(s) return (tostring(s or ""):gsub("|", "||")) end
local esc = M.esc
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff70c0e0Grantwise:|r " .. msg) end end
M.say = say
function M.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() == true or false
end
M.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
M.after = after
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
M.plural = plural

-- "A", "A and B", "A, B and C"
function M.Join(list)
  local n = #list
  if n == 0 then return "" end
  if n == 1 then return list[1] end
  return table.concat(list, ", ", 1, n - 1) .. " and " .. list[n]
end

function M.Dur(sec)
  sec = math.max(0, math.floor(num(sec) or 0))
  if sec < 60 then return sec .. " s" end
  if sec < 3600 then return math.floor(sec / 60) .. " min" end
  if sec < 86400 then
    local h, m = math.floor(sec / 3600), math.floor(sec / 60) % 60
    return h .. " h" .. (m > 0 and (" " .. m .. " min") or "")
  end
  return plural(math.floor(sec / 86400), "day")
end

local function stamp(t)
  local d = global("date")
  return (d and num(t) and call(d, "%Y-%m-%d %H:%M", t)) or "?"
end
M.stamp = stamp

-- Player ------------------------------------------------------------------------------------------------------------------
function M.MyClass() return str((select(2, call(global("UnitClass"), "player")))) end
function M.MyClassName() return str((call(global("UnitClass"), "player"))) end
function M.MyRace() return str((call(global("UnitRace"), "player"))) end
function M.MyFaction() return str((call(global("UnitFactionGroup"), "player"))) end
function M.MyLevel() return num(call(global("UnitLevel"), "player")) end
function M.CharKey()
  local name, realm = call(global("UnitFullName"), "player")
  name = str(name) or str((call(global("UnitName"), "player"))) or "?"
  realm = str(realm) or str(call(global("GetNormalizedRealmName"))) or str(call(global("GetRealmName"))) or ""
  realm = realm:gsub("%s", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end
function M.Short(key) return (tostring(key or "?"):gsub("%-.*$", "")) end

-- Spells -------------------------------------------------------------------------------------------------------------------
function M.SpellName(id)
  id = num(id)
  if not id then return nil end
  local n = str(call(api("C_Spell", "GetSpellName"), id))
  if n then return n end
  local info = call(api("C_Spell", "GetSpellInfo"), id)
  if type(info) == "table" then n = str(info.name) end
  if n then return n end
  return str((call(global("GetSpellInfo"), id)))
end

-- false only when the client says the spell does not exist; nil when it cannot tell.
function M.SpellExists(id)
  id = num(id)
  if not id then return nil end
  local f = api("C_Spell", "DoesSpellExist")
  if f then
    local ok, r = pcall(f, id)
    if ok then r = bool(r); if r ~= nil then return r end end
  end
  if M.SpellName(id) then return true end
  return nil
end

-- Has the spellbook loaded? Before the first SPELLS_CHANGED (or with an empty book) nothing is "missing".
function M.BookReady()
  if not session.bookSeen then return false end
  local f = api("C_SpellBook", "GetNumSpellBookSkillLines") or global("GetNumSpellTabs")
  if not f then return true end
  local ok, n = pcall(f)
  n = ok and num(n) or nil
  return n ~= nil and n > 0
end

-- true / false from the client's own "is this spell known" call, nil when it cannot answer.
function M.AskKnown(id)
  id = num(id)
  if not id or id <= 0 then return nil end
  local fns = { api("C_SpellBook", "IsSpellKnown") or false, global("IsPlayerSpell") or false, global("IsSpellKnown") or false }
  local answer
  for _, f in ipairs(fns) do
    local ok, r = false, nil
    if f then ok, r = pcall(f, id) end
    if ok then r = bool(r) else r = nil end
    if r == true then return true end
    if r == false then answer = false end
  end
  return answer
end

-- Names of the learned spells in the spellbook (not "future" spells). nil when a read failed.
local function bookItemIsSpell(kind)
  if kind == nil then return nil end
  if isSecret(kind) then return nil end
  local E = Enum and Enum.SpellBookItemType
  if type(kind) == "string" then return kind == "SPELL" end
  if E and type(kind) == "number" then return kind == E.Spell end
  return nil
end
function M.BookNames()
  if session.book then return session.book end
  local names, count = {}, 0
  local B = rawget(_G, "C_SpellBook")
  local numLines = api("C_SpellBook", "GetNumSpellBookSkillLines")
  local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
  if numLines and type(B) == "table" and B.GetSpellBookSkillLineInfo and B.GetSpellBookItemName and B.GetSpellBookItemInfo then
    local n = num(call(numLines))
    if not n then return nil end
    for t = 1, math.min(n, 40) do
      local info = call(B.GetSpellBookSkillLineInfo, t)
      if type(info) ~= "table" then return nil end
      local off, cnt = num(info.itemIndexOffset), num(info.numSpellBookItems)
      if not off or not cnt then return nil end
      for i = off + 1, off + cnt do
        count = count + 1
        if count > M.MAX_BOOK then return nil end
        local it = call(B.GetSpellBookItemInfo, i, bank)
        if type(it) ~= "table" then return nil end
        if bookItemIsSpell(it.itemType) then
          local nm = str(call(B.GetSpellBookItemName, i, bank)) or str(it.name)
          if nm then names[nm] = true end
        end
      end
    end
  elseif global("GetNumSpellTabs") and global("GetSpellTabInfo") and global("GetSpellBookItemName") then
    local n = num(call(GetNumSpellTabs))
    if not n then return nil end
    local info = global("GetSpellBookItemInfo")
    for t = 1, math.min(n, 40) do
      local _, _, off, cnt = call(GetSpellTabInfo, t)
      off, cnt = num(off), num(cnt)
      if not off or not cnt then return nil end
      for i = off + 1, off + cnt do
        count = count + 1
        if count > M.MAX_BOOK then return nil end
        local kind = info and call(info, i, "spell")
        if info == nil or bookItemIsSpell(kind) then
          local nm = str(call(GetSpellBookItemName, i, "spell"))
          if nm then names[nm] = true end
        end
      end
    end
  else
    return nil
  end
  session.book = names
  return names
end

-- Is a promised spell known now? true / false / nil (cannot tell: book not loaded, API missing, name only).
function M.Known(id, name)
  if not M.BookReady() then return nil end
  id = num(id)
  local r = M.AskKnown(id)
  if r == true then return true end
  -- an override or a different rank of the same spell
  if id then
    local oid = num(call(api("C_SpellBook", "FindSpellOverrideByID"), id))
    if oid and oid ~= id and M.AskKnown(oid) == true then return true end
  end
  local nm = str(name) or M.SpellName(id)
  if nm then
    -- a name lookup resolves only spells you have; a different ID with the same name still counts
    local sid
    local info = call(api("C_Spell", "GetSpellInfo"), nm)
    if type(info) == "table" then sid = num(info.spellID) end
    if not sid then sid = num((select(7, call(global("GetSpellInfo"), nm)))) end
    if sid and sid ~= id and M.AskKnown(sid) == true then return true end
    local book = M.BookNames()
    if book and book[nm] then return true end
    -- the name check could not run (spellbook unreadable): an ID "no" alone is not "missing" (teaching spell IDs)
    if not book then return nil end
  end
  if r == false then return false end
  return nil
end

-- Recipes: known through the spellbook call, or (profession window open, list ready) through the recipe list.
function M.RecipeState(id, name)
  local k = M.Known(id, name)
  if k == true then return true end
  if not session.tradeOpen then return nil end
  local U = rawget(_G, "C_TradeSkillUI")
  id = num(id)
  if type(U) == "table" and U.GetRecipeInfo and id then
    if U.IsTradeSkillLinked and call(U.IsTradeSkillLinked) == true then return nil end
    if U.IsTradeSkillGuild and call(U.IsTradeSkillGuild) == true then return nil end
    if U.IsTradeSkillReady and call(U.IsTradeSkillReady) == false then return nil end
    local info = call(U.GetRecipeInfo, id)
    if type(info) == "table" and bool(info.learned) == true then return true end
    local ids = call(U.GetAllRecipeIDs)
    local inList = false
    if type(ids) == "table" then
      for i = 1, math.min(#ids, 3000) do if num(ids[i]) == id then inList = true; break end end
    end
    -- the open profession lists this recipe as not learned: a real "no"
    if inList and type(info) == "table" and bool(info.learned) == false then return false end
    return nil
  end
  -- classic: the list shows only learned recipes, by name; not finding it proves nothing (other profession)
  local numTS, info = global("GetNumTradeSkills"), global("GetTradeSkillInfo")
  local nm = str(name) or M.SpellName(id)
  if numTS and info and nm then
    local n = num(call(numTS)) or 0
    for i = 1, math.min(n, 1000) do
      local rn, kind = call(info, i)
      if str(rn) == nm and kind ~= "header" and kind ~= "subheader" then return true end
    end
  end
  return nil
end

-- Reward spells from the quest window ------------------------------------------------------------------------------------
-- kind: "spell" (taught), "recipe" (taught, profession), "cast" (cast on you: not checked); nil = not ours (follower, boost).
local SKIP_TYPES = { Follower = true, Companion = true, Unlock = true, QuestlineUnlock = true, QuestlineReward = true,
  QuestlineUnlockPart = true, PossibleReward = true }
local TYPE_NUM = { [1] = "Follower", [2] = "Tradeskill", [3] = "Ability", [4] = "Aura", [5] = "Spell", [6] = "Unlock",
  [7] = "Companion", [8] = "QuestlineUnlock", [9] = "QuestlineReward", [10] = "QuestlineUnlockPart", [11] = "PossibleReward" }
function M.TypeName(t)
  t = num(t)
  if not t or t == 0 then return nil end
  local E = Enum and Enum.QuestCompleteSpellType
  if type(E) == "table" then
    for k, v in pairs(E) do if v == t then return k end end
  end
  return TYPE_NUM[t]
end

function M.Classify(info)
  if type(info) ~= "table" then return "spell", true end   -- no details: treated as taught, marked unsure
  if bool(info.isBoostSpell) or num(info.garrFollowerID) then return nil end
  local tn = M.TypeName(info.type)
  if tn and SKIP_TYPES[tn] then return nil end
  -- an explicit type decides the panel's header ("cast on you" for Aura), as in the game's QuestInfo; the flags only
  -- count for the legacy type 0
  if tn then
    if tn == "Tradeskill" then return "recipe" end
    if tn == "Ability" or tn == "Spell" then return "spell" end
    return "cast"
  end
  if bool(info.isTradeskill) then return "recipe" end
  if bool(info.isSpellLearned) then return "spell" end
  if bool(info.genericUnlock) then return nil end
  return "cast"
end

-- Returns a list { { id, name, kind, unsure } } or nil, reason when the window could not be read.
function M.ReadRewardSpells(qid)
  qid = num(qid)
  local out = {}
  local list, infoF = api("C_QuestInfoSystem", "GetQuestRewardSpells"), api("C_QuestInfoSystem", "GetQuestRewardSpellInfo")
  if list and infoF then
    local ok, ids = pcall(list, qid)
    if not ok or type(ids) ~= "table" then return nil, "unreadable" end
    for i = 1, math.min(#ids, M.MAX_SPELLS) do
      local id = num(ids[i])
      if id then
        local info = call(infoF, qid, id)
        local kind, unsure = M.Classify(info)
        if kind then
          local name = type(info) == "table" and str(info.name) or nil
          out[#out + 1] = { id = id, name = name or M.SpellName(id), kind = kind, unsure = unsure or nil }
        end
      end
    end
    return out
  end
  local numF, getF = global("GetNumRewardSpells"), global("GetRewardSpell")
  -- the classic calls read the open window, whatever quest it shows: only for the asked quest
  if (numF or getF) and qid and num(call(global("GetQuestID"))) ~= qid then return nil, "other quest" end
  if numF and getF then
    local n = num(call(numF))
    if not n then return nil, "unreadable" end
    for i = 1, math.min(n, M.MAX_SPELLS) do
      local ok, _, name, isTS, learned, _, boost, follower, _, id = pcall(getF, i)
      if ok then
        id, name = num(id), str(name)
        if (id or name) and not bool(boost) and not num(follower) then
          local kind = bool(isTS) and "recipe" or (bool(learned) and "spell") or "cast"
          out[#out + 1] = { id = id, name = name or M.SpellName(id), kind = kind }
        end
      end
    end
    return out
  end
  if getF then   -- the oldest form: one spell, no index
    local ok, _, name, isTS, learned = pcall(getF)
    name = ok and str(name) or nil
    if name then out[1] = { name = name, kind = bool(isTS) and "recipe" or (bool(learned) and "spell") or "cast" } end
    return out
  end
  return nil, "no API"
end

function M.QuestTitle(qid)
  return str(call(api("C_QuestLog", "GetTitleForQuestID"), qid))
end

-- At the turn-in window: what the quest promises, and what you already know.
function M.Capture()
  local qid = num(call(global("GetQuestID")))
  if not qid or qid <= 0 then return nil end
  -- the window of a quest that was turned in a moment ago (event order differs between clients): not a new offer
  local tt = session.turned[qid]
  if tt and M.Now() - tt < 5 then return nil end
  local title = str(call(global("GetTitleText"))) or M.QuestTitle(qid)
  session.book = nil
  local spells, why = M.ReadRewardSpells(qid)
  local offer = { qid = qid, title = title, at = M.Now(), unread = spells == nil or nil, why = why }
  if spells then
    for _, s in ipairs(spells) do
      if s.kind == "spell" or s.kind == "recipe" then s.pre = M.Known(s.id, s.name) == true or nil end
    end
    offer.spells = spells
  end
  session.offers[qid] = offer
  for k, o in pairs(session.offers) do if M.Now() - (o.at or 0) > M.OFFER_TTL then session.offers[k] = nil end end
  return offer
end

-- Checks ------------------------------------------------------------------------------------------------------------------
local function verifiable(s) return s.kind == "spell" or s.kind == "recipe" end

function M.StartCheck(qid, title, spells, src)
  M.Learn(qid, title, spells)
  local rec = { qid = qid, title = title, t = M.Now(), lvl = M.MyLevel(), src = src, logins = 0, spells = {} }
  local any = false
  for _, s in ipairs(spells or {}) do
    if verifiable(s) and not s.pre then
      rec.spells[#rec.spells + 1] = { id = s.id, name = s.name, kind = s.kind, st = "wait", unsure = s.unsure }
      any = true
    elseif s.kind == "cast" then
      rec.spells[#rec.spells + 1] = { id = s.id, name = s.name, kind = "cast", st = "cast" }
    end
  end
  if not any then return nil end
  session.seq = session.seq + 1
  rec.key = qid .. ":" .. rec.t .. ":" .. session.seq   -- the same quest twice (a repeatable one) stays two records
  table.insert(me.checks, 1, rec)
  while #me.checks > M.MAX_CHECKS do table.remove(me.checks) end
  M.Schedule(rec, M.CHECK_AT)
  M.Changed("checks")
  return rec
end

function M.FindCheck(key)
  for _, r in ipairs(me.checks) do if r.key == key then return r end end
end

-- Timers carry a token: a newer schedule (or a /reload) makes the older ones do nothing.
function M.Schedule(rec, delays)
  rec.tok = (rec.tok or 0) + 1
  local key, tok = rec.key, rec.tok
  for _, d in ipairs(delays) do
    after(d, function()
      local r = me and M.FindCheck(key)
      if not r or r.tok ~= tok then return end
      M.Evaluate(r, "timer")
    end)
  end
end

function M.Settled(rec)
  for _, s in ipairs(rec.spells) do if s.st ~= "ok" and s.st ~= "cast" then return false end end
  return true
end

local function seenFor(qid) return db and db.seen[qid] end
local function bump(qid, field)
  local e = seenFor(qid)
  if e then e[field] = math.min((e[field] or 0) + 1, 9999) end
end

-- One pass over a check. Returns the spells that just became missing and those that just arrived after being missing.
function M.Evaluate(rec, why)
  local newMiss, newLate = {}, {}
  if not rec or M.Settled(rec) then return newMiss, newLate end
  if inCombat() then session.dirty = true; return newMiss, newLate end
  session.book = nil   -- the spellbook is read fresh for every check
  local t = M.Now()
  local elapsed = t - (rec.t or t)
  for _, s in ipairs(rec.spells) do
    if s.st == "wait" or s.st == "miss" or s.st == "recipe" then
      local k
      if s.kind == "recipe" then k = M.RecipeState(s.id, s.name) else k = M.Known(s.id, s.name) end
      if k == true then
        if s.st == "miss" then newLate[#newLate + 1] = s; bump(rec.qid, "late") else bump(rec.qid, "ok") end
        -- "late" only after a definite "missing": a check that could not be read for a while (logout, combat,
        -- spellbook not loaded) cannot tell when the spell arrived
        s.late = (s.st == "miss") or nil
        s.st, s.at = "ok", t
      elseif k == false then
        s.seen = t
        if elapsed >= M.GRACE and s.st ~= "miss" then
          s.st, s.missAt = "miss", t
          -- a reward the panel gave no details for may be a spell cast on you: the window shows it, chat stays quiet
          if not s.unsure then newMiss[#newMiss + 1] = s end
          bump(rec.qid, "miss")
        end
      elseif s.kind == "recipe" and s.st == "wait" and elapsed >= M.GRACE then
        s.st = "recipe"   -- the spellbook does not hold it: open the profession window to check
      end
    end
  end
  if #newMiss > 0 then M.Notify(M.MissLine(rec, newMiss), rec, why) end
  if #newLate > 0 then M.Notify(M.LateLine(rec, newLate), rec, why, "late") end
  if #newMiss > 0 or #newLate > 0 then M.Changed("checks") end
  return newMiss, newLate
end

-- Rescan every open check (throttled, never in combat, never while the loading-screen quiet runs).
function M.Open()
  local out = {}
  for _, r in ipairs(me and me.checks or {}) do if not M.Settled(r) then out[#out + 1] = r end end
  return out
end

function M.Rescan(why)
  if not me then return 0 end
  if inCombat() then session.dirty = true; return 0 end
  session.book = nil
  session.lastScan = clockNow()
  local n = 0
  for _, r in ipairs(M.Open()) do M.Evaluate(r, why); n = n + 1 end
  session.book = nil
  return n
end

function M.RequestScan(why)
  if not me or #M.Open() == 0 then return false end
  if inCombat() then session.dirty = true; return false end
  if M.InQuiet() then session.dirty = true; return false end   -- the end of the quiet window rescans
  local wait = M.SCAN_GAP - (clockNow() - session.lastScan)
  if wait <= 0 then M.Rescan(why); return true end
  if session.scanQueued then return false end
  session.scanQueued = true
  after(wait, function() session.scanQueued = false; M.Rescan(why) end)
  return true
end

-- Chat ----------------------------------------------------------------------------------------------------------------------
function M.InQuiet()
  if not session.pewAt then return true end
  return M.Now() - session.pewAt < M.QUIET
end

local function sname(s) return s.name or (s.id and ("spell " .. s.id)) or "a spell" end
M.sname = sname
local function names(list)
  local out = {}
  for _, s in ipairs(list) do out[#out + 1] = esc(sname(s)) end
  return M.Join(out)
end
function M.QuestLabel(rec)
  return "\"" .. esc(rec.title or ("quest " .. tostring(rec.qid))) .. "\""
end

function M.MissLine(rec, list)
  local recipes, spells = {}, {}
  for _, s in ipairs(list) do if s.kind == "recipe" then recipes[#recipes + 1] = s else spells[#spells + 1] = s end end
  local parts = {}
  if #spells > 0 then
    parts[#parts + 1] = names(spells) .. ", but " .. (#spells == 1 and "it is" or "they are") .. " not in your spellbook"
  end
  if #recipes > 0 then
    parts[#parts + 1] = (#recipes == 1 and "the recipe " or "the recipes ") .. names(recipes) .. ", but your open profession list does not have " .. (#recipes == 1 and "it" or "them")
  end
  return M.QuestLabel(rec) .. " promised " .. table.concat(parts, "; and ") ..
    " (" .. M.Dur(M.Now() - (rec.t or M.Now())) .. " after the turn-in). Some players report such spells appearing later, and a relog can help. /grant for details and ticket text."
end

function M.LateLine(rec, list)
  local recipe = false
  for _, s in ipairs(list) do if s.kind == "recipe" then recipe = true end end
  return names(list) .. " from " .. M.QuestLabel(rec) .. (#list == 1 and " is" or " are") ..
    (recipe and " learned now, " or " in your spellbook now, ") ..
    M.Dur(M.Now() - (rec.t or M.Now())) .. " after the turn-in."
end

-- Said now, after combat, or after the loading-screen quiet. Old news found at login stays in the window.
function M.Notify(msg, rec, why, kind)
  if not me or M.Paused() then return false end
  if kind == "late" and not db.opts.late then return false end
  if kind ~= "late" and kind ~= "ding" and not db.opts.alert then return false end
  local recent = rec == nil or (M.Now() - (rec.t or 0)) <= M.RECENT
  -- an old "missing" found at login is window-only; a spell that turned up after a relog is the news the player
  -- relogged for, so its one "late" line is said (after the quiet window)
  if why == "login" and not recent and kind ~= "late" then return false end
  if inCombat() or M.InQuiet() then
    for _, q in ipairs(session.queue) do if q == msg then return false end end
    if #session.queue < 10 then session.queue[#session.queue + 1] = msg end
    return false
  end
  say(msg)
  if kind == nil and db.opts.sound and SOUNDKIT and PlaySound then call(PlaySound, SOUNDKIT.TELL_MESSAGE or SOUNDKIT.RAID_WARNING) end
  return true
end

function M.Flush()
  if not me or M.Paused() or inCombat() or M.InQuiet() then return 0 end
  local q = session.queue
  session.queue = {}
  for _, m in ipairs(q) do say(m) end
  return #q
end

-- Account-wide: which quests taught your characters which spells ---------------------------------------------------------
function M.Learn(qid, title, spells)
  qid = num(qid)
  if not qid or not db then return end
  local list = {}
  for _, s in ipairs(spells or {}) do
    if verifiable(s) and #list < M.MAX_SPELLS then list[#list + 1] = { id = num(s.id), name = str(s.name), kind = s.kind } end
  end
  if #list == 0 then return end
  local e = db.seen[qid] or {}
  e.title = str(title) or e.title
  e.cls, e.race, e.fac = M.MyClass() or e.cls, M.MyRace() or e.race, M.MyFaction() or e.fac
  e.lvl = M.MyLevel() or e.lvl
  e.by, e.t = M.CharKey(), M.Now()
  e.spells = list
  db.seen[qid] = e
  M.PruneSeen()
end

function M.PruneSeen()
  local keys = {}
  for k, e in pairs(db.seen) do keys[#keys + 1] = { k = k, t = e.t or 0 } end
  if #keys <= M.MAX_SEEN then return end
  table.sort(keys, function(a, b) if a.t ~= b.t then return a.t > b.t end return a.k < b.k end)
  for i = M.MAX_SEEN + 1, #keys do db.seen[keys[i].k] = nil end
end

function M.QuestDone(qid)
  local f = api("C_QuestLog", "IsQuestFlaggedCompleted") or global("IsQuestFlaggedCompleted")
  if not f then return nil end
  local ok, r = pcall(f, qid)
  if not ok then return nil end
  return bool(r)
end

-- Spells another character of your class learned from a quest, that this one has not done and does not know.
-- Only definite answers count: an unreadable quest flag or spellbook gives no hint.
function M.Hints(level)
  local out = {}
  if not db or not M.BookReady() then return out end
  session.book = nil
  local cls, fac, me_ = M.MyClass(), M.MyFaction(), M.CharKey()
  level = level or M.MyLevel()
  if not cls or not level then return out end
  for qid, e in pairs(db.seen) do
    if e.cls == cls and (not e.fac or not fac or e.fac == fac) and e.by ~= me_ and (e.lvl or 99) <= level then
      if M.QuestDone(qid) == false then
        local missing = {}
        for _, s in ipairs(e.spells) do
          if s.kind == "spell" and M.Known(s.id, s.name) == false then missing[#missing + 1] = s end
        end
        if #missing > 0 then out[#out + 1] = { qid = qid, e = e, spells = missing } end
      end
    end
  end
  table.sort(out, function(a, b)
    if (a.e.lvl or 0) ~= (b.e.lvl or 0) then return (a.e.lvl or 0) < (b.e.lvl or 0) end
    return a.qid < b.qid
  end)
  return out
end

function M.HintLine(h)
  local e = h.e
  -- the record says what the reward panel listed, not that the spell arrived: neutral wording
  return names(h.spells) .. ": the reward panel of \"" .. esc(e.title or ("quest " .. h.qid)) .. "\" listed " .. (#h.spells == 1 and "it" or "them") ..
    " (seen on your " .. esc(M.ClassWord(e.cls)) .. " " .. esc(M.Short(e.by)) .. (e.race and (", " .. esc(e.race)) or "") ..
    ", level " .. tostring(e.lvl or "?") .. ", " .. M.Dur(M.Now() - (e.t or M.Now())) .. " ago). This character has not done that quest;" ..
    " it can differ by race."
end

function M.ClassWord(cls)
  local L = rawget(_G, "LOCALIZED_CLASS_NAMES_MALE")
  local n = type(L) == "table" and str(L[cls or ""]) or nil
  if n then return n:lower() end
  return (tostring(cls or "character")):lower()
end

-- At a new level: a spell your other characters learned from a quest at this level.
function M.OnLevelUp(level)
  level = num(level)
  -- paused: nothing is marked as said, so the hint is not lost for good
  if not me or not level or not db.opts.ding or M.Paused() then return 0 end
  -- a level gained in combat is looked at after it (no spellbook reads in combat)
  if inCombat() then session.pendingLevel = level; return 0 end
  session.book = nil
  local n = 0
  for _, h in ipairs(M.Hints(level)) do
    if h.e.lvl == level and not me.dinged[h.qid] then
      me.dinged[h.qid] = true
      n = n + 1
      M.Notify(M.HintLine(h), nil, "ding", "ding")
    end
  end
  return n
end

-- Known reports that do not show in the reward panel ---------------------------------------------------------------------
M.GAPS = {
  -- the forum reports (Dec 9 2026) are from paladins only; warlocks are not claimed
  { cls = { PALADIN = true }, have = { 13819, 23214, 34769, 34767 }, need = { 33388, 33391, 34090, 34091, 90265 },
    needName = "Apprentice Riding", probe = 33388,
    text = "You know your class mount but no riding skill spell (Apprentice Riding). On Dec 9 2026 paladins reported on the forums that the level 40 class mount quest did not grant it, also after the Dec 8 hotfix. If you cannot buy or use a normal mount, the ticket text has the details." },
}
function M.Gaps()
  local out = {}
  local cls = M.MyClass()
  if not cls or not M.BookReady() then return out end
  for _, g in ipairs(M.GAPS) do
    if g.cls[cls] and M.SpellExists(g.probe) == true then
      local has, needed, unknown = false, false, false
      for _, id in ipairs(g.have) do if M.AskKnown(id) == true then has = true end end
      for _, id in ipairs(g.need) do
        local k = M.AskKnown(id)
        if k == true then needed = true elseif k == nil then unknown = true end
      end
      if has and not needed and not unknown then out[#out + 1] = g end
    end
  end
  return out
end

-- Text ----------------------------------------------------------------------------------------------------------------------
function M.SpellState(s, rec)
  local t = M.Now()
  if s.st == "ok" then
    return s.late and ("arrived late, " .. M.Dur((s.at or t) - (rec.t or t)) .. " after the turn-in") or "learned"
  elseif s.st == "miss" then
    return "missing (checked " .. M.Dur(t - (s.seen or s.missAt or t)) .. " ago)" ..
      (s.unsure and "; the reward panel gave no details, so it may have been a spell cast on you" or "")
  elseif s.st == "recipe" then
    return "not in your spellbook: open the profession window to check the recipe list"
  elseif s.st == "cast" then
    return "cast on you at the turn-in (not checked)"
  end
  if M.BookReady() then return "waiting (checked again in a moment)" end
  return "waiting (the spellbook has not loaded yet)"
end

function M.CheckLine(rec)
  local miss, wait, ok = 0, 0, 0
  for _, s in ipairs(rec.spells) do
    if s.st == "miss" then miss = miss + 1 elseif s.st == "wait" or s.st == "recipe" then wait = wait + 1 elseif s.st == "ok" then ok = ok + 1 end
  end
  local state
  if miss > 0 then state = "|cffff6060" .. plural(miss, "spell") .. " missing|r"
  elseif wait > 0 then state = "|cffffe070" .. plural(wait, "spell") .. " not checked yet|r"
  else state = "|cff40c040" .. (ok == 1 and "learned" or "all learned") .. "|r" end
  return M.QuestLabel(rec) .. " " .. stamp(rec.t) .. ": " .. state
end

function M.Problem(rec)
  for _, s in ipairs(rec.spells) do if s.st == "miss" or (s.st == "ok" and s.late) then return true end end
  return false
end
function M.LatestProblem()
  for _, r in ipairs(me.checks) do if M.Problem(r) then return r end end
end

function M.TicketText(rec)
  local out = {}
  local function add(s) out[#out + 1] = s end
  add("Quest reward spell not learned (WoW: Forever)")
  local realm = M.CharKey():match("%-(.+)$") or "?"
  add("Character: " .. M.Short(M.CharKey()) .. " - " .. realm .. ", level " .. tostring(M.MyLevel() or "?") .. " " ..
    tostring(M.MyRace() or "") .. " " .. tostring(M.MyClassName() or M.MyClass() or ""))
  if rec then
    add("Quest: " .. (rec.title or "?") .. " (quest ID " .. tostring(rec.qid) .. "), turned in " .. stamp(rec.t) ..
      " at level " .. tostring(rec.lvl or "?"))
    local promised = {}
    for _, s in ipairs(rec.spells) do
      if s.kind ~= "cast" then promised[#promised + 1] = sname(s) .. (s.id and (" (spell " .. s.id .. ")") or "") .. (s.kind == "recipe" and " [recipe]" or "") end
    end
    add("Promised by the quest reward panel: " .. table.concat(promised, ", "))
    for _, s in ipairs(rec.spells) do
      if s.kind ~= "cast" then
        local line = "- " .. sname(s) .. ": "
        if s.st == "miss" then line = line .. "not learned; first found missing " .. stamp(s.missAt) .. ", last checked " .. stamp(s.seen or s.missAt)
        elseif s.st == "ok" and s.late then line = line .. "learned late, at " .. stamp(s.at) .. " (" .. M.Dur((s.at or 0) - (rec.t or 0)) .. " after the turn-in)"
        elseif s.st == "ok" then line = line .. "learned"
        else line = line .. "not checked yet" end
        add(line)
      end
    end
    -- PLAYER_LOGIN also fires on /reload
    add("Logins and reloads since the turn-in: " .. tostring(rec.logins or 0))
  end
  for _, g in ipairs(M.Gaps()) do add("Also: " .. g.needName .. " is not in the spellbook although the class mount is known.") end
  add("Recorded by the Grantwise addon from the game's quest reward panel and spellbook.")
  return table.concat(out, "\n")
end

function M.StatusLine()
  local open, miss = 0, 0
  for _, r in ipairs(me.checks) do
    if not M.Settled(r) then open = open + 1 end
    for _, s in ipairs(r.spells) do if s.st == "miss" then miss = miss + 1 end end
  end
  local o = db.opts
  return string.format("%s on this character, %s still open, %s missing. Alerts %s, late notes %s, level-up hints %s%s.",
    plural(#me.checks, "quest check"), plural(open, "check"), plural(miss, "spell"), o.alert and "on" or "off",
    o.late and "on" or "off", o.ding and "on" or "off", M.Paused() and " (paused)" or "")
end

function M.Sample()
  local t = M.Now()
  return { sample = true, qid = 6103, title = "Training the Beast", t = t - 120, lvl = 10, logins = 0, spells = {
    { id = 6991, name = "Feed Pet", kind = "spell", st = "miss", missAt = t - 60, seen = t - 5 },
    { id = 982, name = "Revive Pet", kind = "spell", st = "ok", at = t - 118 } } }
end

-- Changes and init ------------------------------------------------------------------------------------------------------
local listeners = {}
function M.OnChange(fn) listeners[#listeners + 1] = fn end
function M.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

M.DEFAULTS = { alert = true, late = true, ding = true, sound = false }
local STATES = { wait = true, ok = true, miss = true, recipe = true, cast = true }
local KINDS = { spell = true, recipe = true, cast = true }

local function cleanSpell(s)
  if type(s) ~= "table" or not KINDS[s.kind] then return nil end
  local out = { id = num(s.id), name = str(s.name), kind = s.kind, st = STATES[s.st] and s.st or (s.kind == "cast" and "cast" or "wait"),
    at = num(s.at), missAt = num(s.missAt), seen = num(s.seen), late = s.late == true or nil, unsure = s.unsure == true or nil }
  if not out.id and not out.name then return nil end
  if out.kind == "cast" then out.st = "cast" end
  return out
end
M.CleanSpell = cleanSpell

-- Saved data from disk is rebuilt into fresh tables: wrong types are dropped, lists are capped.
function M.Init()
  local raw = type(GrantwiseDB) == "table" and GrantwiseDB or {}
  local fresh = { opts = {}, seen = {} }
  local ro = type(raw.opts) == "table" and raw.opts or {}
  for k, v in pairs(M.DEFAULTS) do if type(ro[k]) == "boolean" then fresh.opts[k] = ro[k] else fresh.opts[k] = v end end
  if type(raw.seen) == "table" then
    for qid, e in pairs(raw.seen) do
      if num(qid) and qid > 0 and type(e) == "table" and type(e.spells) == "table" then
        local spells = {}
        for _, s in ipairs(e.spells) do
          local c = cleanSpell(s)
          if c and c.kind ~= "cast" and #spells < M.MAX_SPELLS then spells[#spells + 1] = { id = c.id, name = c.name, kind = c.kind } end
        end
        if #spells > 0 then
          fresh.seen[qid] = { title = str(e.title), cls = str(e.cls), race = str(e.race), fac = str(e.fac), lvl = num(e.lvl),
            by = str(e.by), t = num(e.t) or 0, spells = spells, ok = num(e.ok), miss = num(e.miss), late = num(e.late) }
        end
      end
    end
  end
  GrantwiseDB = fresh
  db = fresh
  M.PruneSeen()
  local rawMe = type(GrantwiseCharDB) == "table" and GrantwiseCharDB or {}
  local freshMe = { paused = rawMe.paused == true or nil, checks = {}, dinged = {} }
  if type(rawMe.checks) == "table" then
    for _, r in ipairs(rawMe.checks) do
      if type(r) == "table" and num(r.qid) and num(r.t) and type(r.spells) == "table" and #freshMe.checks < M.MAX_CHECKS then
        local spells = {}
        for _, s in ipairs(r.spells) do
          local c = cleanSpell(s)
          if c and #spells < M.MAX_SPELLS then spells[#spells + 1] = c end
        end
        if #spells > 0 then
          freshMe.checks[#freshMe.checks + 1] = { qid = r.qid, title = str(r.title), t = r.t, lvl = num(r.lvl), src = str(r.src),
            logins = math.min(num(r.logins) or 0, 9999), spells = spells,
            key = str(r.key) or (r.qid .. ":" .. r.t .. ":r" .. #freshMe.checks) }
        end
      end
    end
  end
  -- duplicate keys from an edited file stay distinct
  local seenKeys = {}
  for i, r in ipairs(freshMe.checks) do
    if seenKeys[r.key] then r.key = r.key .. ":d" .. i end
    seenKeys[r.key] = true
  end
  if type(rawMe.dinged) == "table" then
    local n = 0
    for k, v in pairs(rawMe.dinged) do if num(k) and v == true and n < 500 then freshMe.dinged[k] = true; n = n + 1 end end
  end
  GrantwiseCharDB = freshMe
  me = freshMe
  M.db, M.me = db, me
end

function M.SetPaused(p)
  me.paused = p and true or nil
  session.queue = {}
  if p then
    if M.HideAll then M.HideAll() end
    say("paused on this character: quest spells are still recorded, but nothing is said. /grant on to resume.")
  else
    say("on: quest spell rewards are checked again.")
  end
  M.Changed("paused")
end

-- Slash -----------------------------------------------------------------------------------------------------------------
M.HELP = {
  "/grant - open the window (quest spell checks, hints from your other characters)",
  "/grant check - check the open quests' spells again now   /grant status",
  "/grant last [n] - the last checks in chat   /grant ticket [n] - support ticket text (default: newest problem)",
  "/grant test - show a sample check (nothing is stored)",
  "/grant alert on|off - the line when a promised spell is missing   /grant late on|off - the line when it arrives later",
  "/grant ding on|off - at a new level, spells your other characters learned from a quest at that level",
  "/grant sound on|off - a sound with the missing line (off by default)",
  "/grant forget <questID> - forget a quest's checks and what it taught   /grant clear - delete this character's checks (type it twice)",
  "/grant off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function M.Slash(input)
  if not me then return end
  local cmd, arg = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd, arg = (cmd or ""):lower(), (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then M.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then M.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(M.HELP) do say(l) end
  elseif cmd == "" and M.Paused() then say("paused - /grant on to resume")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    if not (M.Toggle and M.Toggle()) then say(M.StatusLine()) end
  elseif cmd == "status" then say(M.StatusLine())
  elseif cmd == "check" then
    if inCombat() then say("after combat."); return end
    session.bookSeen = session.bookSeen or M.BookReadyHint()
    local n = M.Rescan("command")
    if n == 0 then say("no quest spell is waiting to be checked.") else say("checked " .. plural(n, "quest") .. ". " .. M.StatusLine()) end
    M.Changed("checks")
  elseif cmd == "last" then
    local n = math.max(1, math.min(20, tonumber(arg) or 5))
    if #me.checks == 0 then say("no quest has promised a spell on this character yet."); return end
    for i = 1, math.min(n, #me.checks) do say(i .. ". " .. M.CheckLine(me.checks[i])) end
  elseif cmd == "ticket" or cmd == "report" then
    local i = tonumber(arg)
    local r = i and me.checks[i] or (not i and M.LatestProblem()) or nil
    -- with no problem check, a known report (riding) alone still makes a ticket
    if not r and (i or #M.Gaps() == 0) then say("no " .. (i and ("check #" .. i) or "missing or late spell") .. " to report."); return end
    local text = M.TicketText(r)
    if not (M.ShowTicket and not inCombat() and M.ShowTicket(text)) then for line in text:gmatch("[^\n]+") do say(esc(line)) end end
  elseif cmd == "test" then
    local rec = M.Sample()
    say("sample: " .. M.CheckLine(rec))
    for _, s in ipairs(rec.spells) do say("  " .. esc(sname(s)) .. ": " .. M.SpellState(s, rec)) end
  elseif M.DEFAULTS[cmd] ~= nil then
    db.opts[cmd] = onOff(arg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    M.Changed("opts")
  elseif cmd == "forget" then
    local qid = tonumber(arg)
    if not qid then say("usage: /grant forget <questID>"); return end
    local n = 0
    for i = #me.checks, 1, -1 do if me.checks[i].qid == qid then table.remove(me.checks, i); n = n + 1 end end
    local had = db.seen[qid] ~= nil
    db.seen[qid] = nil
    say((n > 0 or had) and ("forgot quest " .. qid .. " (" .. plural(n, "check") .. ").") or ("nothing recorded for quest " .. qid .. "."))
    M.Changed("checks")
  elseif cmd == "clear" then
    -- typed twice within 15 s: the first one only asks
    local n = #me.checks
    local t = M.Now()
    if not session.clearAt or t - session.clearAt > 15 then
      session.clearAt = t
      say("type /grant clear again within 15 s to delete " .. plural(n, "check") .. " on this character.")
      return
    end
    session.clearAt = nil
    me.checks = {}
    say("deleted " .. plural(n, "check") .. ".")
    M.Changed("checks")
  else
    for _, l in ipairs(M.HELP) do say(l) end
  end
end

-- A spellbook that answers counts as loaded when the command is typed (SPELLS_CHANGED may have fired before load).
function M.BookReadyHint()
  local f = api("C_SpellBook", "GetNumSpellBookSkillLines") or global("GetNumSpellTabs")
  local n = f and num(call(f))
  return n ~= nil and n > 0
end

-- True when another addon already registered this command (SLASH_<KEY>1..9 globals).
function M.SlashTaken(cmd)
  for key in pairs(SlashCmdList) do
    if key ~= "GRANTWISE" and type(key) == "string" then
      for i = 1, 9 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if v == nil then break end
        if type(v) == "string" and v:lower() == cmd then return true end
      end
    end
  end
  return false
end

-- Events ------------------------------------------------------------------------------------------------------------------
function M.OnTurnedIn(qid)
  qid = num(qid)
  if not qid or qid <= 0 then return nil end
  -- the same turn-in reported twice within seconds is one turn-in
  local prev = session.turned[qid]
  if prev and M.Now() - prev < 5 then return nil end
  session.turned[qid] = M.Now()
  local offer = session.offers[qid]
  session.offers[qid] = nil
  if offer and offer.spells and M.Now() - (offer.at or 0) <= M.OFFER_TTL then
    return M.StartCheck(qid, offer.title, offer.spells, "panel")
  end
  -- no readable window (auto turn-in, or it was still loading): ask the quest by ID. Nothing is "already known" now.
  local spells = M.ReadRewardSpells(qid)
  if spells and #spells > 0 then
    return M.StartCheck(qid, (offer and offer.title) or M.QuestTitle(qid), spells, "after")
  end
  return nil
end

function M.OnLogin()
  session.combat = InCombatLockdown and InCombatLockdown() == true or false
  for _, r in ipairs(M.Open()) do r.logins = math.min((r.logins or 0) + 1, 9999) end
end

-- After a loading screen: once per session, restore the checks' timers from their timestamps.
function M.OnEnteringWorld()
  session.pewAt = M.Now()
  local first = not session.loginDone
  session.loginDone = true
  after(M.QUIET + 1, function()
    if not me then return end
    if first then
      for _, r in ipairs(M.Open()) do
        local left = (r.t or 0) + M.GRACE - M.Now()
        if left > 0 then M.Schedule(r, { left + 1 }) end
      end
      session.dirty = false
      M.Rescan("login")
    elseif session.dirty then
      session.dirty = false
      M.Rescan("zone")
    end
    M.Flush()
  end)
end

function M.OnRecipeLearned(id)
  id = num(id)
  if not id then return end
  for _, r in ipairs(M.Open()) do
    local late = {}
    for _, s in ipairs(r.spells) do
      if s.kind == "recipe" and s.id == id and s.st ~= "ok" then
        if s.st == "miss" then bump(r.qid, "late"); s.late = true; late[#late + 1] = s else bump(r.qid, "ok") end
        s.st, s.at = "ok", M.Now()
        if (s.at - (r.t or s.at)) > M.LATE_AFTER then s.late = true end
      end
    end
    -- a recipe that was called missing gets its one "arrived" line, like a spell
    if #late > 0 then M.Notify(M.LateLine(r, late), r, "recipe", "late") end
  end
  M.Changed("checks")
end

local f = CreateFrame("Frame")
M.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "QUEST_COMPLETE", "QUEST_TURNED_IN", "SPELLS_CHANGED", "LEARNED_SPELL_IN_SKILL_LINE", "LEARNED_SPELL_IN_TAB",
  "NEW_RECIPE_LEARNED", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "PLAYER_LEVEL_UP" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function M.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Grantwise" then return end
    M.Init()
    -- /grantwise always; /grant is claimed at PLAYER_LOGIN, once every addon has loaded, and only if it is free
    SLASH_GRANTWISE1 = "/grantwise"
    SlashCmdList.GRANTWISE = M.Slash
    if M.InitUI then M.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag is kept up to date first, even while paused
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true; return end
  if event == "PLAYER_REGEN_ENABLED" then
    session.combat = false
    if session.dirty and not M.InQuiet() then session.dirty = false; M.Rescan("combat") end
    if session.pendingLevel then local l = session.pendingLevel; session.pendingLevel = nil; M.OnLevelUp(l) end
    M.Flush()
    return
  end
  if event == "PLAYER_LOGIN" then
    if M.SlashTaken("/grant") then SLASH_GRANTWISE2 = nil else SLASH_GRANTWISE2 = "/grant" end
    M.OnLogin()
  elseif event == "PLAYER_ENTERING_WORLD" then M.OnEnteringWorld()
  elseif event == "SPELLS_CHANGED" then session.bookSeen = true; session.book = nil; M.RequestScan("spells")
  elseif event == "LEARNED_SPELL_IN_SKILL_LINE" or event == "LEARNED_SPELL_IN_TAB" then session.book = nil; M.RequestScan("learned")
  elseif event == "QUEST_COMPLETE" then M.Capture()
  elseif event == "QUEST_TURNED_IN" then M.OnTurnedIn((...))
  elseif event == "NEW_RECIPE_LEARNED" then M.OnRecipeLearned((...))
  elseif event == "TRADE_SKILL_SHOW" then session.tradeOpen = true
  elseif event == "TRADE_SKILL_CLOSE" then session.tradeOpen = false
  elseif event == "TRADE_SKILL_LIST_UPDATE" then if session.tradeOpen then M.RequestScan("trade") end
  elseif event == "PLAYER_LEVEL_UP" then M.OnLevelUp((...))
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(M.OnEvent, ...)
  if not ok and M.debug then say("error: " .. tostring(err)) end
end)
