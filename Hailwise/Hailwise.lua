-- Hailwise: should you take that invite, and how do you say no kindly?
-- A stranger invites you while you kill gnolls. Does a group help you? On Forever, kill credit is shared with the
-- group, quest drops are shared out between the members (each still needs their own), and things you click or gather
-- are never shared. Nothing in the game says so, and nobody says why they decline.
-- * Invite card (out of combat): who invited you (class, level, guild when the game shows them), whether they are
--   fighting one of your quest mobs right now, and what a group would do to each of your quests in this zone.
--   One click whispers a friendly reason; accepting and declining stay the game's own buttons.
-- * /hw: your quests here, each with a plain verdict (a group helps, half helps, makes no difference, clicks are not
--   shared, ready to turn in).
-- * /hw ask: whisper your target first ("want to group for X? I'll only invite if you say yes"); when they answer,
--   an Invite button appears. Nothing is ever sent or invited without your click.
-- * Player tooltips say when someone is fighting one of your quest mobs.
-- * When the quests you grouped for are done, one quiet line reminds you that a thank-you is nice (/hw thanks).
-- Reads the quest log and units out of combat. No addon messages, no chat filters, no automation.
Hailwise = {}
local W = Hailwise
W.VERSION = "0.1.1"
W.MAX_LOG = 200          -- quest log rows read at most
W.MAX_OBJ = 12           -- objectives per quest
W.MAX_MET = 300          -- players remembered (invites you got, asks you sent)
W.MAX_REPLY = 200        -- longest reply text kept (bytes)
W.MAX_SEND = 255         -- longest chat message (bytes)
W.MAX_HEARD = 120        -- longest answer to an ask shown (bytes)
W.REPLIES = 3            -- reply buttons on the invite card
W.KILL_MIN = 3           -- kills left from which a group clearly helps
W.SOLO_GAP = 4           -- levels above a group quest from which it is soloable
W.ASK_TTL = 180          -- seconds an ask waits for an answer
W.ASK_GAP = 120          -- seconds before the same player can be asked again
W.INVITE_TTL = 120       -- seconds an invite card can still appear after combat
W.DEBOUNCE = 0.5         -- quest log changes are read this long after the last one
W.MIN_GAP = 1            -- and never more often than this
W.FIGHT_UNITS = 40       -- nameplates scanned for the inviter
W.SOME_MOB = {}          -- the mob, when the game hides its name (shown as "one of your quest mobs")

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v) if isSecret(v) then return nil end if v == true or v == 1 then return true end if v == false or v == 0 or v == nil then return false end return nil end
W.isSecret, W.str, W.num, W.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
W.call = call

local db, me
local session = { combat = false, logSeen = false, last = nil, dirty = false, pending = false, invite = nil, ask = nil,
  grouped = nil, lastAsk = 0, token = 0 }
W.session = session
W.snap = { quests = {}, loaded = false, headers = false, collapsed = false }

local function clockNow() return (GetTime and num(call(GetTime))) or 0 end
local function now() return (time and num(call(time))) or 0 end
W.clockNow, W.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffe0b060Hailwise:|r " .. msg) end end
W.say = say
function W.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and call(InCombatLockdown) == true or false
end
W.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
W.plural = plural

-- Text helpers ----------------------------------------------------------------------------------------------------------
function W.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  return s
end
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
W.trim = trim

-- Cuts a string to at most n bytes without splitting a UTF-8 character.
function W.Cut(s, n)
  s = tostring(s or "")
  n = math.max(0, math.floor(n or 0))
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end   -- byte i+1 starts a character: cut before it
    i = i - 1
  end
  return s:sub(1, i)
end

-- Names ------------------------------------------------------------------------------------------------------------------
function W.MyRealm()
  local r = str(call(rawget(_G, "GetNormalizedRealmName")))
  if not r then
    r = str(call(rawget(_G, "GetRealmName")))
    if r then r = r:gsub("[%s%-]", "") end
  end
  return r
end

-- "Ann-Grimspire" on your own realm is "Ann"; another realm keeps its suffix. Returns display name and lower-case key.
function W.NameKey(name)
  name = str(name)
  if not name then return nil end
  name = trim(W.Plain(name))
  local base, realm = name:match("^([^%-]*)%-(.*)$")
  if not base then base = name end
  base = trim(base)
  if base == "" then return nil end
  local mine = W.MyRealm()
  realm = realm and trim(realm):gsub("[%s%-]", "") or nil
  if realm == "" then realm = nil end
  local display = base
  if realm and not (mine and realm:lower() == mine:lower()) then display = base .. "-" .. realm end
  return display, display:lower()
end

-- Quest log --------------------------------------------------------------------------------------------------------------
-- Objective text -> name, have, need, loading. Classic "Riverpaw Gnoll slain: 3/8", 12.x "3/8 Riverpaw Gnoll slain".
-- Numbers from the API win over numbers in the text.
local TAILS = { optional = true, complete = true, completed = true }
function W.ParseObjective(text, fulfilled, required)
  local have, need = num(fulfilled), num(required)
  local t = str(text)
  if not t then return nil, have, need, true end
  t = trim(W.Plain(t))
  local tail = t:match("%s*%((%a+)%)$")
  if tail and TAILS[tail:lower()] then t = trim(t:gsub("%s*%(%a+%)$", "")) end
  local name, a, b = t:match("^(.-)%s*:%s*(%d+)%s*/%s*(%d+)$")
  if not name then a, b, name = t:match("^(%d+)%s*/%s*(%d+)%s+(.+)$") end
  if not name then
    a, b = t:match("^(%d+)%s*/%s*(%d+)$")
    if a then name = "" end
  end
  if name then
    have = have or tonumber(a)
    need = need or tonumber(b)
  else
    name = t
  end
  name = trim(name or "")
  local r = rawget(_G, "RETRIEVING_ITEM_INFO")
  local loading = name == "" or name:lower():find("retrieving item information", 1, true) ~= nil
    or (type(r) == "string" and not isSecret(r) and r ~= "" and name:find(r, 1, true) ~= nil)
  if loading then return nil, have, need, true end
  return name, have, need, false
end

-- "Riverpaw Gnoll slain" -> "Riverpaw Gnoll" (the mob a kill objective is about), for matching a unit name.
function W.MobName(objName)
  objName = str(objName)
  if not objName then return nil end
  local m = objName:gsub("%s+[Ss]lain$", ""):gsub("%s+[Kk]illed$", ""):gsub("^[Kk]ill%s+", ""):gsub("^[Ss]lay%s+", "")
  m = trim(m)
  if m == "" then return nil end
  return m
end

local DUNGEON_TAGS = { [62] = true, [81] = true, [85] = true, [88] = true, [89] = true }
-- Group / dungeon flags of one quest: returns isGroup, isDungeon, suggested size (nil when unknown).
function W.QuestTags(id, suggested, elite)
  local size = num(suggested)
  local isGroup, isDungeon = (size and size >= 2) or elite == true or false, false
  local Q = C_QuestLog
  local tagID, tagName
  if Q and Q.GetQuestTagInfo then
    local info = call(Q.GetQuestTagInfo, id)
    if type(info) == "table" then
      tagID, tagName = num(info.tagID), str(info.tagName)
      if info.isElite == true then isGroup = true end
    end
  elseif GetQuestTagInfo then
    local a, b = call(GetQuestTagInfo, id)
    tagID, tagName = num(a), str(b)
  end
  if Q and Q.GetSuggestedGroupSize and not size then
    local s = num(call(Q.GetSuggestedGroupSize, id))
    if s and s >= 2 then size = s; isGroup = true end
  end
  if tagID == 1 then isGroup = true end
  if tagID and DUNGEON_TAGS[tagID] then isDungeon = true end
  local low = tagName and tagName:lower() or ""
  if low:find("dungeon", 1, true) or low:find("raid", 1, true) or low:find("heroic", 1, true) then isDungeon = true
  elseif low:find("group", 1, true) or low:find("elite", 1, true) then isGroup = true end
  if isDungeon then isGroup = false end
  return isGroup, isDungeon, size
end

-- Rows: { id, title, level, group, header, complete, collapsedHeader }.
function W.LogRows()
  local out, headers, collapsed = {}, false, false
  local header
  local Q = C_QuestLog
  if Q and Q.GetNumQuestLogEntries and Q.GetInfo then
    local n = num((call(Q.GetNumQuestLogEntries))) or 0
    for i = 1, math.min(math.floor(n), W.MAX_LOG) do
      local info = call(Q.GetInfo, i)
      if type(info) == "table" then
        if info.isHeader == true then
          header = str(info.title); headers = true
          if info.isCollapsed == true then collapsed = true end
        elseif info.isHidden ~= true then
          local id = num(info.questID)
          if id and id > 0 then
            local done = Q.IsComplete and call(Q.IsComplete, id) == true or false
            out[#out + 1] = { id = id, title = str(info.title), level = num(info.level) or num(info.difficultyLevel),
              group = num(info.suggestedGroup), elite = info.isElite == true, header = header, complete = done, index = i }
          end
        end
      end
    end
    return out, headers, collapsed, n
  end
  if GetNumQuestLogEntries and GetQuestLogTitle then
    local n = num((call(GetNumQuestLogEntries))) or 0
    for i = 1, math.min(math.floor(n), W.MAX_LOG) do
      local title, level, group, isHeader, isCollapsed, isComplete, _, id = call(GetQuestLogTitle, i)
      if isHeader == true or isHeader == 1 then
        header = str(title); headers = true
        if isCollapsed == true or isCollapsed == 1 then collapsed = true end
      else
        id = num(id)
        if id and id > 0 then
          out[#out + 1] = { id = id, title = str(title), level = num(level), group = num(group), header = header,
            complete = (isComplete == 1 or isComplete == true), index = i }
        end
      end
    end
    return out, headers, collapsed, n
  end
  return out, false, false, nil
end

-- Objectives of one quest: list of { kind, name, have, need } plus how many could not be read.
local function readObjectives(row)
  local out, loading = {}, 0
  local function add(kind, text, ful, req, finished)
    local name, have, need, isLoading = W.ParseObjective(text, ful, req)
    kind = str(kind) or "unknown"
    if isLoading and not need then loading = loading + 1; return end
    if need and need > 0 then
      need = math.floor(need)
      have = math.max(0, math.min(need, math.floor(have or (finished == true and need or 0))))
    else
      -- objectives without counts ("Find the camp"): done or not done
      need = 1
      have = (finished == true or finished == 1) and 1 or 0
    end
    out[#out + 1] = { kind = kind, name = name, have = have, need = need, loading = isLoading or nil }
  end
  -- no objectives at all means "a letter to deliver" only when the game says it has this quest's data
  local function unloaded()
    local f = rawget(_G, "HaveQuestData")
    if type(f) ~= "function" then return false end
    local ok, r = pcall(f, row.id)
    return ok and not isSecret(r) and r == false
  end
  local Q = C_QuestLog
  if Q and Q.GetQuestObjectives then
    local list = call(Q.GetQuestObjectives, row.id)
    if type(list) == "table" then
      for j = 1, math.min(#list, W.MAX_OBJ) do
        local o = list[j]
        if type(o) == "table" then add(o.type, o.text, o.numFulfilled, o.numRequired, o.finished) end
      end
      if #list == 0 and unloaded() then loading = loading + 1 end
    else
      loading = loading + 1
    end
    return out, loading
  end
  local n = num(call(GetNumQuestLeaderBoards, row.index)) or 0
  if n == 0 and unloaded() then loading = loading + 1 end
  for j = 1, math.min(math.max(0, math.floor(n)), W.MAX_OBJ) do
    if GetQuestObjectiveInfo then
      local text, kind, finished, ful, req = call(GetQuestObjectiveInfo, row.id, j, false)
      add(kind, text, ful, req, finished)
    elseif GetQuestLogLeaderBoard then
      local text, kind, finished = call(GetQuestLogLeaderBoard, j, row.index)
      add(kind, text, nil, nil, finished)
    end
  end
  return out, loading
end

function W.ReadLog()
  local rows, headers, collapsed, total = W.LogRows()
  -- before the first QUEST_LOG_UPDATE an empty log means "not loaded yet", never "no quests"
  local snap = { quests = {}, byId = {}, headers = headers, collapsed = collapsed, loaded = total ~= nil and session.logSeen,
    t = clockNow() }
  for _, row in ipairs(rows) do
    local q = { id = row.id, title = row.title, level = row.level, header = row.header, complete = row.complete }
    q.isGroup, q.isDungeon, q.size = W.QuestTags(row.id, row.group, row.elite)
    q.objs, q.loading = readObjectives(row)
    snap.quests[#snap.quests + 1] = q
    snap.byId[q.id] = q
  end
  return snap
end

-- Verdicts ---------------------------------------------------------------------------------------------------------------
-- group:   a group or elite quest (hard alone)
-- helps:   kill objectives with several kills left: every kill counts for the whole group
-- some:    only one or two kills left
-- neutral: drops only: Forever shares quest drops out between the members, each still needs their own
-- no:      only things you click or gather: never shared
-- dungeon: needs a dungeon group anyway
-- done:    ready to turn in
-- unknown: objectives the game has not loaded, or kinds Hailwise does not know
W.ORDER = { group = 1, helps = 2, some = 3, neutral = 4, dungeon = 5, unknown = 6, no = 7, done = 8 }
W.HELPFUL = { group = true, helps = true }

function W.Classify(q, level)
  local v = { kills = 0, items = 0, objects = 0, other = 0, mobs = {} }
  if q.complete then v.verdict = "done"; return v end
  for _, o in ipairs(q.objs or {}) do
    local left = math.max(0, (o.need or 0) - (o.have or 0))
    if left > 0 then
      if o.kind == "monster" then
        v.kills = v.kills + left
        local m = W.MobName(o.name)
        if m then v.mobs[#v.mobs + 1] = m end
      elseif o.kind == "item" then v.items = v.items + left
      elseif o.kind == "object" then v.objects = v.objects + left
      else v.other = v.other + left end
    end
  end
  level = num(level)
  if q.isDungeon then v.verdict = "dungeon"; return v end
  if q.isGroup then
    if level and q.level and level >= q.level + W.SOLO_GAP then
      v.verdict = "helps"; v.soloable = level - q.level
    else
      v.verdict = "group"
    end
    return v
  end
  local known = v.kills + v.items + v.objects
  if known == 0 then
    if (q.loading or 0) == 0 and v.other == 0 and #(q.objs or {}) == 0 then
      -- no objectives at all: a letter to deliver, someone to talk to
      v.verdict, v.travel = "no", true
    else
      -- objectives the game has not loaded, or kinds (events, reputation) Hailwise cannot judge
      v.verdict = "unknown"
    end
    return v
  end
  if v.kills >= W.KILL_MIN then v.verdict = "helps"
  elseif v.kills > 0 then v.verdict = "some"
  elseif v.items > 0 then v.verdict = "neutral"
  else v.verdict = "no" end
  if (q.loading or 0) > 0 then
    v.partial = true
    -- an objective the game has not shown yet may be a kill: never call such a quest "no help" or "no faster"
    if not W.HELPFUL[v.verdict] then v.verdict = "unknown" end
  end
  return v
end

-- One short reason per verdict, with counts ("5 kills left: every kill counts for the whole group").
function W.Reason(v)
  local k = v.verdict
  if k == "done" then return "ready to turn in" end
  if k == "dungeon" then return "a dungeon quest: needs a dungeon group anyway" end
  if k == "group" then return "a group quest: hard alone, a group is the way to do it" end
  if k == "helps" and v.soloable then
    return "a group quest, but you are " .. plural(v.soloable, "level") .. " above it: a group still makes it quick"
  end
  local parts = {}
  if v.kills > 0 then parts[#parts + 1] = plural(v.kills, "kill") .. " left" end
  if v.items > 0 then parts[#parts + 1] = plural(v.items, "drop") .. " left" end
  if v.objects > 0 then parts[#parts + 1] = plural(v.objects, "thing") .. " to click or gather" end
  local head = #parts > 0 and (table.concat(parts, ", ") .. ": ") or ""
  if k == "helps" then
    return head .. "every kill counts for the whole group" .. (v.items > 0 and "; drops are shared out" or "")
  elseif k == "some" then
    return head .. "almost done, a group adds little" .. (v.items > 0 and "; drops are shared out" or "")
  elseif k == "neutral" then
    return head .. "drops are shared out in a group, each of you still needs your own"
  elseif k == "no" then
    if v.travel then return "nothing to kill or collect (someone to see or something to deliver): a group does not help" end
    return head .. "everyone clicks their own, a group does not help"
  end
  return "the game has not shown all objectives yet"
end

-- Zone ------------------------------------------------------------------------------------------------------------------
function W.ZoneNames()
  local out = {}
  for _, f in ipairs({ rawget(_G, "GetRealZoneText"), rawget(_G, "GetZoneText") }) do
    local z = str(call(f))
    if z then out[z:lower()] = z end
  end
  local M = C_Map
  if M and M.GetBestMapForUnit and M.GetMapInfo then
    local id = num(call(M.GetBestMapForUnit, "player"))
    local info = id and call(M.GetMapInfo, id)
    local z = type(info) == "table" and str(info.name) or nil
    if z then out[z:lower()] = z end
  end
  return out
end

function W.ZoneName()
  local z = str(call(rawget(_G, "GetRealZoneText"))) or str(call(rawget(_G, "GetZoneText")))
  if z then return z end
  for _, v in pairs(W.ZoneNames()) do return v end
end

-- A quest is "here" when its log header is the zone you are in. Without zone headers every quest counts as here.
function W.IsHere(q, zones, headers)
  if not headers then return true end
  if not q.header then return false end
  return zones[q.header:lower()] ~= nil
end

function W.PlayerLevel() return num(call(rawget(_G, "UnitLevel"), "player")) end

-- Summary of your quests: list (sorted), counts per verdict, how many here.
function W.Summary(snap, all)
  snap = snap or W.snap
  local zones = W.ZoneNames()
  local level = W.PlayerLevel()
  local s = { list = {}, counts = {}, here = 0, elsewhere = 0, helpful = 0, open = 0, zone = W.ZoneName(),
    loaded = snap.loaded, collapsed = snap.collapsed }
  for _, q in ipairs(snap.quests or {}) do
    local here = W.IsHere(q, zones, snap.headers)
    if here then s.here = s.here + 1 else s.elsewhere = s.elsewhere + 1 end
    if here or all then
      local v = W.Classify(q, level)
      v.q, v.here = q, here
      s.list[#s.list + 1] = v
      s.counts[v.verdict] = (s.counts[v.verdict] or 0) + 1
      if here and W.HELPFUL[v.verdict] then s.helpful = s.helpful + 1 end
      if here and v.verdict ~= "done" then s.open = s.open + 1 end
      if here and v.verdict == "unknown" then s.unsure = (s.unsure or 0) + 1 end
    end
  end
  table.sort(s.list, function(a, b)
    if a.here ~= b.here then return a.here end
    local oa, ob = W.ORDER[a.verdict] or 9, W.ORDER[b.verdict] or 9
    if oa ~= ob then return oa < ob end
    if a.kills ~= b.kills then return a.kills > b.kills end
    return (a.q.title or "") < (b.q.title or "")
  end)
  return s
end

-- "Grouping helps 2 of your 5 open quests in Westfall."
function W.SummaryLine(s)
  local where = s.zone and (" in " .. s.zone) or " here"
  if not s.loaded then return "your quest log has not loaded yet." end
  if s.open == 0 then
    if s.here > 0 then return "every quest you have" .. where .. " is ready to turn in." end
    return "you have no quests" .. where .. "."
  end
  if s.helpful == 0 and (s.unsure or 0) > 0 then
    -- objectives not shown yet (or kinds Hailwise cannot judge): not sure, never "would not speed up"
    return "not sure yet whether a group helps your " .. (s.open == 1 and "quest" or (s.open .. " open quests")) .. where
      .. " (Hailwise cannot judge " .. plural(s.unsure, "quest") .. " yet)."
  end
  if s.helpful == 0 then
    return "a group would not speed up your " .. (s.open == 1 and "quest" or (s.open .. " open quests")) .. where .. "."
  end
  if s.open == 1 then return "a group helps your quest" .. where .. "." end
  if s.helpful == s.open then return "a group helps all " .. s.open .. " of your open quests" .. where .. "." end
  return "a group helps " .. s.helpful .. " of your " .. s.open .. " open quests" .. where .. "."
end

-- Rebuild (debounced) ------------------------------------------------------------------------------------------------------
local listeners = {}
function W.OnChange(fn) listeners[#listeners + 1] = fn end
function W.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

function W.Rebuild(force)
  if not me then return end
  if inCombat() and not force then session.dirty = true; return end
  W.snap = W.ReadLog()
  session.last = clockNow()
  session.dirty = false
  W.CheckGrouped()
  W.Changed("log")
end

function W.Schedule()
  if not me then return end
  if inCombat() then session.dirty = true; return end
  if session.pending then return end
  session.pending = true
  local wait = W.DEBOUNCE
  if session.last then wait = math.max(wait, W.MIN_GAP - (clockNow() - session.last)) end
  after(wait, function()
    session.pending = false
    if inCombat() then session.dirty = true; return end
    W.Rebuild()
  end)
end

-- Units ------------------------------------------------------------------------------------------------------------------
local function unitExists(u) return bool(call(rawget(_G, "UnitExists"), u)) == true end
function W.UnitGUIDSafe(u) return str(call(rawget(_G, "UnitGUID"), u)) end

-- Finds a unit token for a GUID among your target, mouseover, focus and the nameplates around you.
function W.FindUnit(guid)
  guid = str(guid)
  if not guid then return nil end
  local list = { "target", "mouseover", "focus" }
  local NP = C_NamePlate
  if NP and NP.GetNamePlates then
    local plates = call(NP.GetNamePlates)
    if type(plates) == "table" then
      for i = 1, math.min(#plates, W.FIGHT_UNITS) do
        local p = plates[i]
        local tok = type(p) == "table" and (str(p.namePlateUnitToken) or (p.UnitFrame and str(p.UnitFrame.unit))) or nil
        if tok then list[#list + 1] = tok end
      end
    end
  else
    for i = 1, W.FIGHT_UNITS do list[#list + 1] = "nameplate" .. i end
  end
  for _, u in ipairs(list) do
    if unitExists(u) and W.UnitGUIDSafe(u) == guid then return u end
  end
  return nil
end

-- The mob a player unit is fighting, when it is one of your quest mobs: returns mob name (and quest, when known).
-- Uses the game's own quest flag when it has one, else the kill objectives in your log.
function W.QuestMobOf(unit)
  if not unit then return nil end
  local tu = unit .. "target"
  if not unitExists(tu) then return nil end
  if bool(call(rawget(_G, "UnitIsPlayer"), tu)) == true then return nil end
  -- a quest giver they talk to, or a corpse they loot, is not a fight
  if bool(call(rawget(_G, "UnitCanAttack"), "player", tu)) == false then return nil end
  if bool(call(rawget(_G, "UnitIsDead"), tu)) == true then return nil end
  local mob = str(call(rawget(_G, "UnitName"), tu))
  local q = mob and W.QuestForMob(mob) or nil
  local Q = C_QuestLog
  local related
  if Q and Q.UnitIsRelatedToActiveQuest then
    local ok, r = pcall(Q.UnitIsRelatedToActiveQuest, tu)
    if ok then related = bool(r) end   -- nil when the answer is secret: fall back to the log
  end
  if related == true then return mob or W.SOME_MOB, q end
  if related == false then return nil end
  if q then return mob, q end
  return nil
end

-- "murloc" starts "murloc raider" as a whole word; "rat" does not start "pirate" (or "ratchet").
local function wordPrefix(short, long)
  return #short < #long and long:sub(1, #short + 1) == short .. " "
end

-- The quest in your log with a kill objective (still open) for this mob name: an exact name first, else a whole-word prefix.
function W.QuestForMob(mob)
  mob = str(mob)
  if not mob then return nil end
  local low = mob:lower()
  local best
  for _, q in ipairs(W.snap.quests or {}) do
    if not q.complete then
      for _, o in ipairs(q.objs or {}) do
        local m = o.kind == "monster" and W.MobName(o.name) or nil
        if m and o.have < o.need then
          local ml = m:lower()
          if ml == low then return q end
          if not best and (wordPrefix(ml, low) or wordPrefix(low, ml)) then best = q end
        end
      end
    end
  end
  return best
end

-- Invites ------------------------------------------------------------------------------------------------------------------
-- What Hailwise remembers about a player: invites you got, asks you sent, the reply you chose.
function W.Met(key, create)
  if not key then return nil end
  local m = db.met[key]
  if not m and create then
    -- stamped now, so the cap drops the oldest record and never the one just made
    m = { n = 0, asked = 0, last = now() }
    db.met[key] = m
    W.TrimMet()
  end
  return m
end

function W.TrimMet()
  local keys = {}
  for k, v in pairs(db.met) do keys[#keys + 1] = { k, v.last or 0 } end
  if #keys <= W.MAX_MET then return end
  table.sort(keys, function(a, b) return a[2] > b[2] end)
  for i = W.MAX_MET + 1, #keys do db.met[keys[i][1]] = nil end
end

-- Live facts about the inviter, read each time the card is drawn (never a stale copy).
function W.InviterInfo(inv)
  local info = { name = inv.display }
  if inv.guid then
    local lc, ec, lr = call(rawget(_G, "GetPlayerInfoByGUID"), inv.guid)
    info.class, info.classFile, info.race = str(lc), str(ec), str(lr)
  end
  local u = W.FindUnit(inv.guid)
  info.unit = u
  if u then
    local lvl = num(call(rawget(_G, "UnitLevel"), u))
    if lvl and lvl > 0 then info.level = lvl end
    info.guild = str((call(rawget(_G, "GetGuildInfo"), u)))
    info.near = u:find("^nameplate") ~= nil or u == "target" or u == "mouseover" or u == "focus"
    local mob, q = W.QuestMobOf(u)
    info.mob, info.mobQuest = mob, q
  end
  local m = W.Met(inv.key)
  if m then
    info.before = math.max(0, (m.n or 1) - 1)
    info.askedBefore = (m.asked or 0) > 0
  end
  if session.ask and session.ask.key == inv.key then info.youAsked = true end
  return info
end

function W.OnInvite(name, guid)
  local display, key = W.NameKey(name)
  if not display then return end
  local m = W.Met(key, true)
  m.n = (m.n or 0) + 1
  m.last = now()
  m.name = display
  local inv = { display = display, key = key, guid = str(guid), at = clockNow() }
  session.invite = inv
  if W.Paused() or not db.opts.card then return end
  if inCombat() then inv.deferred = true; return end
  W.Rebuild(true)
  if W.ShowInviteCard then W.ShowInviteCard(inv) end
end

function W.ClearInvite(accepted)
  local inv = session.invite
  session.invite = nil
  if W.HideInviteCard then W.HideInviteCard() end
  if accepted and inv then W.MarkGrouped(inv.key) end
end

-- Chat: only from a button you press or a command you type. ------------------------------------------------------------
-- kind "GROUP" picks instance chat, raid or party. Returns true when the message went out.
function W.Send(msg, kind, target)
  msg = str(msg)
  if not msg then return false end
  msg = W.Cut(msg, W.MAX_SEND)
  local CI = C_ChatInfo
  if CI and CI.InChatMessagingLockdown and call(CI.InChatMessagingLockdown) == true then
    say("chat is locked right now (an encounter or a match is running); nothing was sent.")
    return false
  end
  if kind == "GROUP" then
    local inst = LE_PARTY_CATEGORY_INSTANCE or 2
    if IsInGroup and call(IsInGroup, inst) == true then kind = "INSTANCE_CHAT"
    elseif IsInRaid and call(IsInRaid) == true then kind = "RAID"
    elseif IsInGroup and call(IsInGroup) == true then kind = "PARTY"
    else say("you are not in a group."); return false end
  end
  local send = (CI and CI.SendChatMessage) or rawget(_G, "SendChatMessage")
  if type(send) ~= "function" then say("this client cannot send chat from addons."); return false end
  local ok = pcall(send, msg, kind, nil, target)
  if not ok then say("the message could not be sent.") end
  return ok
end

-- The reply buttons: whisper the reason. Declining stays the game's own button: Hailwise never calls DeclineGroup or
-- hides the game's invite popup (hiding it from addon code taints the popup, runs its OnHide decline a second time,
-- and misses the LFG-style role invite popup). After the whisper the card steps aside for this invite.
function W.Reply(i)
  local inv = session.invite
  if not inv then say("no invite is waiting."); return false end
  local text = db.replies[i]
  if not text then return false end
  local sent = W.Send(text, "WHISPER", inv.display)
  local m = W.Met(inv.key, true)
  if sent then
    m.said = i
    inv.closed = true
    if W.HideInviteCard then W.HideInviteCard() end
  end
  return sent
end

-- Asking first ----------------------------------------------------------------------------------------------------------------
function W.InMyGroup(unitOrName)
  if unitOrName == nil then return false end
  if bool(call(rawget(_G, "UnitInParty"), unitOrName)) == true then return true end
  local r = call(rawget(_G, "UnitInRaid"), unitOrName)   -- the raid index, or nil
  if num(r) or r == true then return true end
  return false
end

-- Picks the quest to ask about: the one whose mob the other player is fighting, else your best group quest here.
function W.PickQuest(mob)
  local q = mob and W.QuestForMob(mob) or nil
  if q then return q end
  local s = W.Summary()
  for _, v in ipairs(s.list) do
    if v.here and W.HELPFUL[v.verdict] then return v.q end
  end
  return nil
end

function W.AskText(q)
  local title = (q and q.title) or "this quest"
  local v = q and W.Classify(q, W.PlayerLevel()) or { verdict = "helps" }
  local why = (v.verdict == "group") and "It's a group quest." or "Kills count for both of us."
  return "Hi! Want to group for " .. title .. "? " .. why .. " I'll only invite if you say yes."
end

-- /hw ask [name]: whisper your target (or the named player) first. Returns true when the whisper went out.
function W.Ask(arg)
  if inCombat() then say("after combat."); return false end
  local name, unit = str(arg), nil
  if not name then
    if not unitExists("target") or bool(call(rawget(_G, "UnitIsPlayer"), "target")) ~= true then
      say("target a player first (or /hw ask <name>)."); return false
    end
    unit = "target"
    if bool(call(rawget(_G, "UnitIsUnit"), "target", "player")) == true then say("that is you."); return false end
    local n, r = call(rawget(_G, "UnitName"), "target")
    n, r = str(n), str(r)
    if not n then say("the game does not show that player's name right now."); return false end
    name = r and (n .. "-" .. r) or n
    local mf = str((call(rawget(_G, "UnitFactionGroup"), "player")))
    local tf = str((call(rawget(_G, "UnitFactionGroup"), "target")))
    if mf and tf and mf ~= tf then say("you cannot group with the other faction."); return false end
  end
  local display, key = W.NameKey(name)
  if not display then say("usage: /hw ask [name]"); return false end
  if W.InMyGroup(unit or display) then say(display .. " is already in your group."); return false end
  local t = clockNow()
  local a = session.ask
  if a and a.key == key and t - a.at < W.ASK_GAP then
    say("you asked " .. display .. " " .. math.floor(t - a.at) .. " s ago; give them a moment."); return false
  end
  W.Rebuild(true)
  local mob = unit and W.QuestMobOf(unit) or nil
  local q = W.PickQuest(mob)
  if not q then say("none of your quests here gains from a group, so Hailwise does not ask for you."); return false end
  if not W.Send(W.AskText(q), "WHISPER", display) then return false end
  session.token = session.token + 1
  local token = session.token
  session.ask = { key = key, display = display, qid = q.id, title = q.title, at = t, token = token }
  local m = W.Met(key, true)
  m.asked = (m.asked or 0) + 1
  m.last = now()
  m.name = display
  W.ListenWhispers(true)
  W.ArmAsk(token, 1)
  say("asked " .. display .. " about " .. (q.title or "your quest") .. ". If they answer, an Invite button appears.")
  W.Changed("ask")
  return true
end

-- An ask lives W.ASK_TTL seconds. If they answered and you have not decided yet, it gets one more round; after that
-- (or after an invite they did not take) it ends quietly. The token makes a timer from an older ask do nothing.
function W.ArmAsk(token, round)
  after(W.ASK_TTL, function()
    local cur = session.ask
    if not cur or cur.token ~= token then return end
    if cur.heard and not cur.invited and round < 2 then W.ArmAsk(token, round + 1); return end
    W.CancelAsk(not cur.heard)
  end)
end

function W.CancelAsk(timedOut)
  local a = session.ask
  session.ask = nil
  W.ListenWhispers(false)
  if W.HideAskCard then W.HideAskCard() end
  if a and timedOut and not W.Paused() then say(a.display .. " did not answer; nothing more will happen.") end
  W.Changed("ask")
end

function W.ListenWhispers(on)
  local f = W.eventFrame
  if not f then return end
  if on then pcall(f.RegisterEvent, f, "CHAT_MSG_WHISPER") else pcall(f.UnregisterEvent, f, "CHAT_MSG_WHISPER") end
end

function W.OnWhisper(text, sender)
  local a = session.ask
  if not a then W.ListenWhispers(false); return end
  local _, key = W.NameKey(sender)
  if not key or key ~= a.key then return end
  local heard = str(text)
  a.heard = heard and W.Cut(trim(W.Plain(heard)), W.MAX_HEARD) or "(the game hid the text)"
  a.heardAt = clockNow()
  if W.Paused() then return end
  if inCombat() then a.deferred = true; return end
  if W.ShowAskCard then W.ShowAskCard(a) end
end

-- The Invite button on the ask card.
function W.InviteAsked()
  local a = session.ask
  if not a then say("nobody is waiting for an invite."); return false end
  if inCombat() then say("after combat."); return false end
  local inGroup = IsInGroup and call(IsInGroup) == true
  if inGroup and bool(call(rawget(_G, "UnitIsGroupLeader"), "player")) ~= true then
    say("only your group leader can invite."); return false
  end
  local P = C_PartyInfo
  local inv = (P and P.InviteUnit) or rawget(_G, "InviteUnit")
  if type(inv) ~= "function" then say("this client cannot invite from addons."); return false end
  local ok = pcall(inv, a.display)
  if not ok then say("the invite could not be sent."); return false end
  a.invited = true
  if W.HideAskCard then W.HideAskCard() end
  return true
end

-- Grouped for quests: remember them, and say once when they are all done. -----------------------------------------------------
function W.MarkGrouped(withKey)
  local ids, titles = {}, {}
  local s = W.Summary()
  for _, v in ipairs(s.list) do
    if v.here and (W.HELPFUL[v.verdict] or v.verdict == "some") then ids[#ids + 1] = v.q.id; titles[#titles + 1] = v.q.title end
  end
  if session.ask and session.ask.qid then
    local seen = false
    for _, id in ipairs(ids) do if id == session.ask.qid then seen = true end end
    if not seen then ids[#ids + 1] = session.ask.qid; titles[#titles + 1] = session.ask.title end
  end
  if #ids == 0 then session.grouped = nil; return end
  session.grouped = { with = withKey, ids = ids, titles = titles, at = clockNow() }
end

function W.CheckGrouped()
  local g = session.grouped
  if not g or g.told then return end
  if not (IsInGroup and call(IsInGroup) == true) then session.grouped = nil; return end
  -- an empty or unloaded log (a loading screen) is "unknown", not "every quest is gone"
  if not W.snap.loaded or #(W.snap.quests or {}) == 0 then return end
  local done = {}
  for _, id in ipairs(g.ids) do
    local q = W.snap.byId and W.snap.byId[id]
    if q and not q.complete then return end   -- still open: not yet
    if q then done[#done + 1] = q.title or "?" end
  end
  g.told = true
  if W.Paused() or not db.opts.nudge or inCombat() then return end
  if #done == 0 then return end   -- every quest left the log (turned in or abandoned): nothing to say
  say("the quests you grouped for are done (" .. table.concat(done, ", ") .. "). A thank-you is nice: /hw thanks")
end

function W.OnRoster()
  local inGroup = IsInGroup and call(IsInGroup) == true
  local a = session.ask
  if a and inGroup and W.InMyGroup(a.display) then
    W.MarkGrouped(a.key)
    W.CancelAsk(false)
  elseif a and inGroup and bool(call(rawget(_G, "UnitIsGroupLeader"), "player")) == false then
    -- you joined someone else's group: you cannot invite them any more, so the ask ends quietly
    W.CancelAsk(false)
  end
  if session.invite and inGroup then W.ClearInvite(true) end
  if not inGroup then session.grouped = nil end
end

-- Tooltip ------------------------------------------------------------------------------------------------------------------
-- "Fighting your quest mob: Riverpaw Gnoll (Riverpaw Gnoll Bounty)" on another player's tooltip.
function W.TooltipLine(unit)
  if not me or W.Paused() or not db.opts.tooltip or inCombat() then return nil end
  unit = str(unit)
  if not unit then return nil end
  if bool(call(rawget(_G, "UnitIsPlayer"), unit)) ~= true then return nil end
  if bool(call(rawget(_G, "UnitIsUnit"), unit, "player")) == true then return nil end
  if W.InMyGroup(unit) then return nil end
  local mob, q = W.QuestMobOf(unit)
  if not mob then return nil end
  if mob == W.SOME_MOB then return "Fighting one of your quest mobs" end
  return "Fighting your quest mob: " .. mob .. (q and q.title and (" (" .. q.title .. ")") or "")
end

-- Status, sample, settings -----------------------------------------------------------------------------------------------------
function W.StatusLine()
  local s = W.Summary()
  local parts = { W.SummaryLine(s) }
  if s.elsewhere > 0 then parts[#parts + 1] = plural(s.elsewhere, "quest") .. " in other zones" end
  if session.ask then parts[#parts + 1] = "waiting for " .. session.ask.display .. " to answer" end
  if session.grouped and not session.grouped.told then parts[#parts + 1] = "grouped for " .. plural(#session.grouped.ids, "quest") end
  if W.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, "; ")
end

function W.Sample()
  local inv = { display = "Tankadin", key = "tankadin", sample = true, at = clockNow() }
  local info = { name = "Tankadin", class = "Paladin", classFile = "PALADIN", level = 22, guild = "Light's Hope", near = true,
    mob = "Riverpaw Gnoll", mobQuest = { title = "Riverpaw Gnoll Bounty" }, before = 1 }
  local qs = {
    { id = 1, title = "Riverpaw Gnoll Bounty", objs = { { kind = "monster", name = "Riverpaw Gnoll slain", have = 3, need = 8 } } },
    { id = 2, title = "The Killing Fields", objs = { { kind = "item", name = "Harvest Watcher Heart", have = 1, need = 3 } } },
    { id = 3, title = "Westfall Stew", objs = { { kind = "item", name = "Stringy Vulture Meat", have = 3, need = 3 } }, complete = true },
    { id = 4, title = "Red Leather Bandanas", objs = { { kind = "item", name = "Red Leather Bandana", have = 6, need = 15 } } },
  }
  local s = { list = {}, counts = {}, here = 4, elsewhere = 0, helpful = 0, open = 0, zone = "Westfall", loaded = true }
  for _, q in ipairs(qs) do
    local v = W.Classify(q, 22)
    v.q, v.here = q, true
    s.list[#s.list + 1] = v
    if W.HELPFUL[v.verdict] then s.helpful = s.helpful + 1 end
    if v.verdict ~= "done" then s.open = s.open + 1 end
  end
  return inv, info, s
end

W.DEFAULTS = { card = true, tooltip = true, nudge = true, sound = false }
W.DEFAULT_REPLIES = {
  "Thanks for the invite! I'm almost done here, good luck!",
  "Thanks! I'm just farming here, not on that quest.",
  "Thanks, but I'm half AFK and would only slow you down.",
}
W.DEFAULT_THANKS = "Thanks for the group, good luck out there!"

local function cleanText(v, fallback)
  local s = str(v)
  if s then s = trim(s:gsub("[%c]", " ")) end
  if not s or s == "" then return fallback end
  return W.Cut(s, W.MAX_REPLY)
end

function W.Init()
  HailwiseDB = type(HailwiseDB) == "table" and HailwiseDB or {}
  db = HailwiseDB
  for k in pairs(db) do
    if k ~= "opts" and k ~= "replies" and k ~= "thanks" and k ~= "met" then db[k] = nil end
  end
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(db.opts) do if W.DEFAULTS[k] == nil or type(v) ~= "boolean" then db.opts[k] = nil end end
  for k, v in pairs(W.DEFAULTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  local replies = type(db.replies) == "table" and db.replies or {}
  db.replies = {}
  for i = 1, W.REPLIES do db.replies[i] = cleanText(replies[i], W.DEFAULT_REPLIES[i]) end
  db.thanks = cleanText(db.thanks, W.DEFAULT_THANKS)
  local met = type(db.met) == "table" and db.met or {}
  db.met = {}
  for k, v in pairs(met) do
    if type(k) == "string" and k ~= "" and #k <= 64 and type(v) == "table" then
      local e = { n = math.max(0, math.floor(num(v.n) or 0)), asked = math.max(0, math.floor(num(v.asked) or 0)),
        last = num(v.last), name = type(v.name) == "string" and W.Cut(v.name, 64) or nil }
      local said = num(v.said)
      if said and said >= 1 and said <= W.REPLIES then e.said = math.floor(said) end
      db.met[k:lower()] = e
    end
  end
  W.TrimMet()
  HailwiseCharDB = type(HailwiseCharDB) == "table" and HailwiseCharDB or {}
  me = HailwiseCharDB
  if me.paused ~= true then me.paused = nil end
  for k in pairs(me) do if k ~= "paused" then me[k] = nil end end
  W.db, W.me = db, me
end

function W.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if W.HideAll then W.HideAll() end
    say("paused on this character: no invite card, tooltip lines or reminders. /hw on to resume.")
  else
    say("on: invites get the card again.")
    W.Schedule()
  end
  W.Changed("paused")
end

function W.OnCombat(on)
  session.combat = on
  if on then
    if W.HideForCombat then W.HideForCombat() end
    return
  end
  if session.dirty then W.Schedule() end
  if W.Paused() then return end
  -- an invite or an answer that came during the fight is shown now, if it is still waiting
  local inv = session.invite
  if inv and inv.deferred then
    inv.deferred = nil
    if clockNow() - inv.at <= W.INVITE_TTL and db.opts.card then
      W.Rebuild(true)
      if W.ShowInviteCard then W.ShowInviteCard(inv) end
    end
  end
  local a = session.ask
  if a and a.deferred then
    a.deferred = nil
    if W.ShowAskCard then W.ShowAskCard(a) end
  end
end

-- Slash ------------------------------------------------------------------------------------------------------------------
W.HELP = {
  "/hw - your quests here and what a group does to each   /hw status",
  "/hw ask [name] - whisper your target (or the name) first: want to group for <quest>? An Invite button appears when they answer",
  "/hw thanks - say thanks in group chat   /hw thanks <text> - set your own thank-you",
  "/hw replies - the invite card's reply buttons   /hw reply <1-3> <text> | reset - change one",
  "/hw who <name> - invites and asks with that player   /hw forget <name>",
  "/hw card on|off - the invite card (a reply only whispers; decline with the game's button)",
  "/hw tooltip on|off - 'fighting your quest mob' on player tooltips   /hw nudge on|off - the thank-you reminder",
  "/hw sound on|off   /hw test - a sample invite card (nothing is sent)   /hw off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function W.WhoLine(name)
  local display, key = W.NameKey(name)
  if not display then return "usage: /hw who <name>" end
  local m = db.met[key]
  if not m then return "nothing remembered about " .. display .. "." end
  local parts = {}
  parts[#parts + 1] = plural(m.n or 0, "invite") .. " from them"
  if (m.asked or 0) > 0 then parts[#parts + 1] = "you asked them " .. plural(m.asked, "time") end
  if m.said and db.replies[m.said] then parts[#parts + 1] = "last reply: \"" .. db.replies[m.said] .. "\"" end
  return (m.name or display) .. ": " .. table.concat(parts, ", ") .. "."
end

function W.ListToChat()
  local s = W.Summary()
  say(W.SummaryLine(s))
  for _, v in ipairs(s.list) do if v.here then say("  " .. (v.q.title or "?") .. ": " .. W.Reason(v)) end end
  if s.collapsed then say("some zones are collapsed in your quest log; their quests are not counted.") end
end

function W.Slash(input)
  if not me then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then W.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then W.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(W.HELP) do say(l) end
  elseif W.Paused() and cmd ~= "status" and cmd ~= "who" and cmd ~= "forget" and cmd ~= "replies" and cmd ~= "reply"
    and W.DEFAULTS[cmd] == nil then
    say("paused - /hw on to resume")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    W.Rebuild(true)
    if W.Toggle then W.Toggle() else W.ListToChat() end
  elseif cmd == "list" then
    if inCombat() then say("after combat."); return end
    W.Rebuild(true); W.ListToChat()
  elseif cmd == "status" then say(W.StatusLine() .. ".")
  elseif cmd == "ask" then W.Ask(arg)
  elseif cmd == "cancel" then
    if session.ask then W.CancelAsk(false); say("ask cancelled.") else say("nothing to cancel.") end
  elseif cmd == "invite" then W.InviteAsked()
  elseif cmd == "thanks" then
    if arg ~= "" then
      if larg == "reset" then db.thanks = W.DEFAULT_THANKS else db.thanks = cleanText(arg, W.DEFAULT_THANKS) end
      say("thank-you: \"" .. db.thanks .. "\"")
      return
    end
    if W.Send(db.thanks, "GROUP") and session.grouped then session.grouped.told = true end
  elseif cmd == "replies" then
    for i = 1, W.REPLIES do say(i .. ": " .. db.replies[i]) end
    say("the card whispers the reply; you decline with the game's button.")
  elseif cmd == "reply" then
    local i, text = arg:match("^(%d+)%s*(.-)$")
    i = tonumber(i)
    if not i or i < 1 or i > W.REPLIES then say("usage: /hw reply <1-" .. W.REPLIES .. "> <text> | reset"); return end
    if text == "" then say(i .. ": " .. db.replies[i]); return end
    if text:lower() == "reset" then db.replies[i] = W.DEFAULT_REPLIES[i] else db.replies[i] = cleanText(text, W.DEFAULT_REPLIES[i]) end
    say("reply " .. i .. ": \"" .. db.replies[i] .. "\"")
    W.Changed("replies")
  elseif cmd == "who" then say(W.WhoLine(arg))
  elseif cmd == "forget" then
    local display, key = W.NameKey(arg)
    if not display then say("usage: /hw forget <name>"); return end
    say(db.met[key] and ("forgot " .. display .. ".") or ("nothing remembered about " .. display .. "."))
    db.met[key] = nil
  elseif cmd == "test" then
    if inCombat() then say("after combat."); return end
    if W.ShowSample then W.ShowSample() else say("sample: " .. W.SummaryLine(select(3, W.Sample()))) end
  elseif W.DEFAULTS[cmd] ~= nil then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "card" and not db.opts.card and W.HideInviteCard then W.HideInviteCard() end
    W.Changed("opts")
  else
    for _, l in ipairs(W.HELP) do say(l) end
  end
end

-- /hw is claimed only at login and only if no other addon uses it; /hailwise always.
function W.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "HAILWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function W.RegisterSlash(claim)
  SLASH_HAILWISE1 = "/hailwise"
  if claim and SLASH_HAILWISE2 == nil and not W.SlashTaken("/hw") then SLASH_HAILWISE2 = "/hw" end
  SlashCmdList.HAILWISE = W.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
W.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "QUEST_LOG_UPDATE",
  "QUEST_ACCEPTED", "QUEST_REMOVED", "ZONE_CHANGED_NEW_AREA", "PLAYER_LEVEL_UP", "PARTY_INVITE_REQUEST",
  "PARTY_INVITE_CANCEL", "GROUP_ROSTER_UPDATE", "GROUP_JOINED", "GROUP_LEFT" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function W.OnEvent(_, event, ...)
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Hailwise" then return end
    W.Init()
    W.RegisterSlash(false)
    if W.InitUI then W.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and call(InCombatLockdown) == true or false
    W.RegisterSlash(true)
    after(3, function() W.Rebuild() end)   -- a silent first read: nothing is said at login
  elseif event == "PLAYER_REGEN_DISABLED" then W.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then W.OnCombat(false)
  elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED" then
    session.logSeen = true
    W.Schedule()
  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_LEVEL_UP" then
    if session.logSeen then W.Schedule() end
  elseif event == "PARTY_INVITE_REQUEST" then
    local name = ...
    local guid = select(7, ...)
    W.OnInvite(name, guid)
  elseif event == "PARTY_INVITE_CANCEL" then
    if session.invite then W.ClearInvite(false) end
  elseif event == "GROUP_ROSTER_UPDATE" or event == "GROUP_JOINED" or event == "GROUP_LEFT" then
    W.OnRoster()
  elseif event == "CHAT_MSG_WHISPER" then
    local text, sender = ...
    W.OnWhisper(text, sender)
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(W.OnEvent, ...)
  if not ok and W.debug then say("error: " .. tostring(err)) end
end)
