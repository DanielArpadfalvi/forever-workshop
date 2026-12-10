-- Pactbook: the warlock's class-quest book for WoW: Forever.
-- Tracks the Dreadsteed of Xoroth chain step by step from your quest log and completed-quest flags,
-- counts the materials in bags and bank (and on your alts), adds up the gold still to spend, checks
-- the Dire Maul ritual (kit, Soul Shards, door, group) and tells the other warlocks in your group,
-- quietly by addon message, who has the reusable ritual kit. It also notes the warlock spells that
-- come from class quests (Voidwalker, Succubus, Felhunter, Inferno, Ritual of Doom...) when you reach
-- their level. It never clicks, buys or posts anything by itself; the party post is a button.
local P = Pactbook
P.VERSION = "0.1.2"
P.PREFIX = "PACTBOOK"
P.PROTO = 1
P.SEND_GAP = 5         -- seconds between our group broadcasts
P.STALE = 900          -- group entries older than this are dropped
P.REPLY_GAP = 1        -- seconds between two answers to "Q" (a spammed query cannot make us flood)
P.CMD = "/pact"

local db, me, char     -- PactbookDB (account), this character's record, PactbookCharDB
local session = { log = {}, party = {}, lastSend = -1000, queue = {}, dismissed = {} }
P.session = session

-- The Forever client hides some values from addons ("secret" values): they cannot be compared,
-- joined or used in arithmetic. Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
P.isSecret = isSecret

local function say(msg)
  -- when another addon owns /pact, every hint names /pactbook instead
  if P.CMD ~= "/pact" then msg = msg:gsub("/pact([%s%)%.,])", P.CMD .. "%1"):gsub("/pact$", P.CMD) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff9482c9Pactbook:|r " .. msg)
end
P.say = say
local function api(ns, name) return (ns and ns[name]) or _G[name] end
P.api = api
local function clock() return (GetTime and GetTime()) or 0 end
local function inCombat() return InCombatLockdown ~= nil and InCombatLockdown() == true end

function P.Money(copper)
  copper = math.floor(copper or 0)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  if g > 0 then return g .. "g" .. (s > 0 and (" " .. s .. "s") or "") end
  return s .. "s"
end

-- Index ---------------------------------------------------------------------------------------------
P.BY_ID, P.BY_NAME, P.STEP_NO = {}, {}, {}
for i, st in ipairs(P.STEPS) do
  P.BY_ID[st.id] = st; P.BY_NAME[st.name:lower()] = st; P.STEP_NO[st.id] = i
end
P.ITEM_BY_ID = {}
for key, it in pairs(P.ITEM) do it.key = key; P.ITEM_BY_ID[it.id] = it end

-- Game reads (all guarded) ---------------------------------------------------------------------------
function P.Count(key)
  local it = P.ITEM[key]
  local f = api(C_Item, "GetItemCount")
  if not it or not f then return 0 end
  local okk, n = pcall(f, it.id, true)
  if not okk or isSecret(n) or type(n) ~= "number" then return 0 end
  return n
end

function P.Known(spell)
  for _, f in ipairs({ api(C_SpellBook, "IsSpellKnown"), rawget(_G, "IsSpellKnown"), rawget(_G, "IsPlayerSpell") }) do
    if f then
      local okk, v = pcall(f, spell)
      if okk and not isSecret(v) and v then return true end
    end
  end
  return false
end

function P.Flagged(qid)
  local f = api(C_QuestLog, "IsQuestFlaggedCompleted")
  if not f then return false end
  local okk, v = pcall(f, qid)
  return okk and not isSecret(v) and v == true
end

local function charKey()
  local name = UnitName("player")
  if isSecret(name) or not name then name = "?" end
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  if isSecret(realm) then realm = "" end
  realm = realm:gsub("[%s%-]", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end
P.charKey = charKey

function P.IsWarlock()
  local _, class = UnitClass("player")
  return not isSecret(class) and class == "WARLOCK"
end

-- The level-up event carries the new level before UnitLevel catches up.
function P.Level()
  local l = UnitLevel("player")
  if isSecret(l) or type(l) ~= "number" then l = 0 end
  return math.max(l, session.levelHint or 0)
end

-- Saved data -----------------------------------------------------------------------------------------
local OPTS = { tooltip = true, remind = true, auto = true, sync = true }

-- Saved data is rebuilt into fresh tables on load: only known steps, items and options, numbers in range.
local function count(v, max) if type(v) == "number" and v == v and v >= 0 and v <= max then return math.floor(v) end end
function P.Sanitize(raw)
  local out = { chars = {}, counts = {}, opts = {} }
  raw = type(raw) == "table" and raw or {}
  local i = 0
  for key, rec in pairs(type(raw.chars) == "table" and raw.chars or {}) do
    if type(key) == "string" and #key <= 80 and type(rec) == "table" and i < 50 then
      i = i + 1
      local r = { done = {}, items = {} }
      for qid, v in pairs(type(rec.done) == "table" and rec.done or {}) do if P.BY_ID[qid] and v == true then r.done[qid] = true end end
      for k, n in pairs(type(rec.items) == "table" and rec.items or {}) do
        if P.ITEM[k] and k ~= "soulshard" then r.items[k] = count(n, 100000) end
      end
      r.level = count(rec.level, 200)
      r.steps = count(rec.steps, #P.STEPS)
      r.dread = rec.dread == true or nil
      out.chars[key] = r
    end
  end
  for qid, list in pairs(type(raw.counts) == "table" and raw.counts or {}) do
    local st = P.BY_ID[qid]
    if st and type(list) == "table" then
      for _, need in ipairs(st.need or {}) do
        local n = count(list[need[1]], 1000)
        if n and n > 0 then out.counts[qid] = out.counts[qid] or {}; out.counts[qid][need[1]] = n end
      end
    end
  end
  local opts = type(raw.opts) == "table" and raw.opts or {}
  for k, v in pairs(OPTS) do if type(opts[k]) == "boolean" then out.opts[k] = opts[k] else out.opts[k] = v end end
  return out
end

function P.Init()
  PactbookDB = P.Sanitize(PactbookDB)
  db = PactbookDB
  if type(PactbookCharDB) ~= "table" then PactbookCharDB = {} end
  char = PactbookCharDB
  local reminded = {}
  for _, m in ipairs(P.MILESTONES) do if type(char.reminded) == "table" and char.reminded[m.key] == true then reminded[m.key] = true end end
  char.reminded = reminded
  if char.paused ~= true then char.paused = nil end
  P.active = P.IsWarlock()
  if P.active then
    local key = charKey()
    db.chars[key] = db.chars[key] or { done = {}, items = {} }
    me = db.chars[key]
    me.done = me.done or {}; me.items = me.items or {}
  else
    me = nil
  end
  P.db, P.me, P.char = db, me, char
  -- spells already known never get a reminder later (an old character installing the addon)
  if P.active then
    local lvl = P.Level()
    for _, m in ipairs(P.MILESTONES) do if lvl >= m.level and P.Known(m.spell) then char.reminded[m.key] = true end end
  end
end

function P.IsPaused() return char ~= nil and char.paused == true end

function P.SetPaused(p)
  PactbookCharDB = PactbookCharDB or {}
  char = PactbookCharDB; P.char = char
  char.paused = p and true or nil
  session.queue = {}
  if p and P.Hide then P.Hide() end
  say(p and "paused on this character: no reminders, no window by itself, no group sync. /pact on to resume."
        or "on again.")
end

-- Quest log ------------------------------------------------------------------------------------------
local function logEntries()
  local out = {}
  local numF = api(C_QuestLog, "GetNumQuestLogEntries")
  local okn, n = pcall(numF or function() return 0 end)
  if not okn or isSecret(n) or type(n) ~= "number" then return out end
  for i = 1, n do
    local title, qid, header, complete
    if C_QuestLog and C_QuestLog.GetInfo then
      local okk, info = pcall(C_QuestLog.GetInfo, i)
      if okk and type(info) == "table" then
        title, qid, header, complete = info.title, info.questID, info.isHeader, info.isComplete
        -- the retail QuestInfo table has no isComplete: ask C_QuestLog.IsComplete
        if complete == nil and C_QuestLog.IsComplete and type(qid) == "number" and not isSecret(qid) then
          local okc, c = pcall(C_QuestLog.IsComplete, qid)
          if okc then complete = c end
        end
      end
    elseif GetQuestLogTitle then
      local okk, t, _, _, isHeader, _, isComplete, _, id = pcall(GetQuestLogTitle, i)
      if okk then title, qid, header, complete = t, id, isHeader, isComplete end
    end
    if not hasSecret(title, qid, header, complete) and title and not header then
      out[#out + 1] = { index = i, title = title, id = qid, complete = complete == true or complete == 1 }
    end
  end
  return out
end

function P.Objectives(entry)
  local list = {}
  if entry.id and C_QuestLog and C_QuestLog.GetQuestObjectives then
    local okk, objs = pcall(C_QuestLog.GetQuestObjectives, entry.id)
    if okk and type(objs) == "table" then
      for _, o in ipairs(objs) do
        if not isSecret(o.text) and type(o.text) == "string" then list[#list + 1] = { text = o.text, done = o.finished and true or false } end
      end
    end
  elseif GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
    local okn, n = pcall(GetNumQuestLeaderBoards, entry.index)
    if okn and type(n) == "number" then
      for j = 1, n do
        local okk, text, _, finished = pcall(GetQuestLogLeaderBoard, j, entry.index)
        if okk and type(text) == "string" and not isSecret(text) then list[#list + 1] = { text = text, done = finished and true or false } end
      end
    end
  end
  return list
end

-- "Elixir of Shadow Power: 3/10" -> name, have, total
function P.ParseObjective(text)
  if type(text) ~= "string" then return nil end
  local name, have, total = text:match("^%s*(.-)%s*:%s*(%d+)%s*/%s*(%d+)")
  if not name then
    have, total, name = text:match("^%s*(%d+)%s*/%s*(%d+)%s+(.-)%s*$")   -- some locales put the count first
  end
  if not name or name == "" then return nil end
  return name, tonumber(have), tonumber(total)
end

-- Reads the chain quests in the log, remembers their live counts, returns the active quest IDs.
function P.ScanLog()
  session.log = {}
  for _, e in ipairs(logEntries()) do
    local st = (e.id and P.BY_ID[e.id]) or P.BY_NAME[e.title:lower()]
    if st then
      e.id = (type(e.id) == "number" and e.id > 0) and e.id or st.id
      e.objectives = P.Objectives(e)
      session.log[st.id] = e
      for _, o in ipairs(e.objectives) do
        local name, _, total = P.ParseObjective(o.text)
        for _, need in ipairs(st.need or {}) do
          if name and total and name:lower() == P.ITEM[need[1]].name:lower() and total > 0 then
            db.counts[st.id] = db.counts[st.id] or {}
            db.counts[st.id][need[1]] = total
          end
        end
      end
    end
  end
  return session.log
end

-- How many of an item a step wants: the live quest-log number when seen, else the classic number.
function P.NeedCount(st, key, default)
  local c = db and db.counts[st.id]
  return (c and c[key]) or default
end

-- Progress -------------------------------------------------------------------------------------------
-- Status per quest ID: "done", "active" (in the log), "ready" (everything before it done) or "locked".
function P.Status()
  local st = {}
  local done = {}
  local dread = P.Known(P.DREAD_SPELL)
  for _, s in ipairs(P.STEPS) do
    if dread or (me and me.done[s.id]) or P.Flagged(s.id) then done[s.id] = true end
  end
  -- a quest in the log or done means everything it needs was done (some clients lack the flag API)
  local function mark(id)
    for _, before in ipairs(P.BY_ID[id].after) do
      if not done[before] then done[before] = true; mark(before) end
    end
  end
  local seeds = {}
  for id in pairs(done) do seeds[#seeds + 1] = id end
  for id in pairs(session.log) do seeds[#seeds + 1] = id end
  for _, id in ipairs(seeds) do mark(id) end
  for _, s in ipairs(P.STEPS) do
    if done[s.id] then st[s.id] = "done"
    elseif session.log[s.id] then st[s.id] = "active"
    else
      local ready = true
      for _, before in ipairs(s.after) do if not done[before] then ready = false end end
      st[s.id] = ready and "ready" or "locked"
    end
  end
  return st, dread
end

function P.DoneCount(status)
  local n = 0
  for _, s in ipairs(P.STEPS) do if status[s.id] == "done" then n = n + 1 end end
  return n
end

-- Steps you can work on now, in chain order: quests in the log first, then ones you can pick up.
function P.NextSteps(status)
  local out = {}
  for _, kind in ipairs({ "active", "ready" }) do
    for _, s in ipairs(P.STEPS) do if status[s.id] == kind then out[#out + 1] = s end end
  end
  return out
end

-- Remember what is done when a chain quest is handed in (works without the flag API).
function P.OnTurnedIn(qid)
  if me and type(qid) == "number" and P.BY_ID[qid] then
    me.done[qid] = true
    return true
  end
  return false
end

-- Materials and gold ---------------------------------------------------------------------------------
-- Items still to collect for steps that are not done: { key, name, need, have, alts, step }.
function P.Shopping(status)
  local out = {}
  for _, s in ipairs(P.STEPS) do
    if status[s.id] ~= "done" then
      for _, n in ipairs(s.need or {}) do
        local key = n[1]
        local need = P.NeedCount(s, key, n[2])
        out[#out + 1] = { key = key, name = P.ITEM[key].name, need = need, have = P.Count(key), alts = P.AltCount(key), step = s }
      end
    end
  end
  return out
end

-- Things still to buy: { key, label, copper, have, shared }. shared = someone in the group has the kit.
function P.Purchases(status)
  local out = {}
  local kitHolder = P.KitHolder()
  for _, s in ipairs(P.STEPS) do
    if status[s.id] ~= "done" then
      for _, b in ipairs(s.buy or {}) do
        local key = b[1]
        local have = P.Count(key) > 0
        -- potions are only needed until Banehollow has been reached; the stardust until it is handed in
        if not have then
          out[#out + 1] = { key = key, label = b[3], copper = b[2], shared = P.ITEM[key].kit and kitHolder ~= nil }
        end
      end
    end
  end
  return out
end

function P.GoldLeft(status)
  local total, saved = 0, 0
  for _, p in ipairs(P.Purchases(status)) do
    if p.shared then saved = saved + p.copper else total = total + p.copper end
  end
  return total, saved
end

function P.HasKit()
  for _, key in ipairs(P.KIT) do if P.Count(key) < 1 then return false end end
  return true
end

-- Alts -----------------------------------------------------------------------------------------------
function P.SaveMe()
  if not me then return end
  local items = {}
  for key, it in pairs(P.ITEM) do
    local n = P.Count(key)
    if n > 0 and key ~= "soulshard" then items[key] = n end
  end
  me.items = items
  me.level = P.Level()
  local status, dread = P.Status()
  me.steps = P.DoneCount(status)
  me.dread = dread or nil
end

function P.AltCount(key)
  if not db then return 0 end
  local mine, n = charKey(), 0
  for k, rec in pairs(db.chars) do
    if k ~= mine and rec.items and rec.items[key] then n = n + rec.items[key] end
  end
  return n
end

function P.Alts()
  local out = {}
  local mine = charKey()
  for k, rec in pairs(db.chars) do
    if k ~= mine then out[#out + 1] = { name = k, rec = rec } end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Milestones -----------------------------------------------------------------------------------------
function P.Milestones()
  local lvl = P.Level()
  local out = {}
  for _, m in ipairs(P.MILESTONES) do
    out[#out + 1] = { m = m, known = P.Known(m.spell), due = lvl >= m.level }
  end
  return out
end

-- Called on level-up: one line per class spell that is now due and unknown, once per character.
function P.Remind()
  if not P.active or P.IsPaused() or not db.opts.remind then return 0 end
  local n = 0
  for _, row in ipairs(P.Milestones()) do
    local m = row.m
    if row.due and not row.known and not char.reminded[m.key] then
      char.reminded[m.key] = true
      session.queue[#session.queue + 1] = ("level %d: |cffffd060%s|r is waiting (%s)."):format(m.level, m.name, m.how)
      n = n + 1
    end
  end
  P.Flush()
  return n
end

function P.Flush()
  if #session.queue == 0 or inCombat() then return 0 end
  local n = #session.queue
  for _, line in ipairs(session.queue) do say(line) end
  session.queue = {}
  return n
end

-- Group sync (addon messages only, never chat) -------------------------------------------------------
local function inRaid() return IsInRaid ~= nil and IsInRaid() == true end
-- The group's own channel: INSTANCE_CHAT in an instance-only group (battleground, dungeon finder), else RAID or PARTY.
local function groupKind()
  local inst, home = rawget(_G, "LE_PARTY_CATEGORY_INSTANCE"), rawget(_G, "LE_PARTY_CATEGORY_HOME")
  if inst and home and IsInGroup and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  if inRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
  return nil
end
P.groupKind = groupKind
local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

-- Names (short, as UnitName gives them) of everyone in your group now.
local function rosterNames()
  local names = {}
  local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
  if isSecret(n) or type(n) ~= "number" then n = 0 end
  local prefix = inRaid() and "raid" or "party"
  for i = 1, math.min(n, 40) do
    local nm = UnitName(prefix .. i)
    if type(nm) == "string" and not isSecret(nm) then names[nm] = true end
  end
  return names
end
P.rosterNames = rosterNames

local function sendAddon(msg, kind)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if f then pcall(f, P.PREFIX, msg, kind) end
end

-- "S:1:<done mask>:<kit>:<shards>:<dread>"  mask = one 0/1 per chain step, in order
function P.Encode()
  local status, dread = P.Status()
  local mask = {}
  for i, s in ipairs(P.STEPS) do mask[i] = status[s.id] == "done" and "1" or "0" end
  return ("S:%d:%s:%d:%d:%d"):format(P.PROTO, table.concat(mask), P.HasKit() and 1 or 0, math.min(99, P.Count("soulshard")), dread and 1 or 0)
end

function P.Decode(msg)
  if type(msg) ~= "string" then return nil end
  local proto, mask, kit, shards, dread = msg:match("^S:(%d%d?):([01]+):([01]):(%d%d?):([01])$")
  if not proto then return nil end
  local done = 0
  for c in mask:gmatch("1") do done = done + 1 end
  return { mask = mask, done = done, kit = kit == "1", shards = tonumber(shards), dread = dread == "1" }
end

function P.CanSync() return P.active and not P.IsPaused() and db.opts.sync and groupKind() ~= nil end

function P.Broadcast(force)
  if not P.CanSync() or inCombat() then return false end
  local t = clock()
  if not force and t - session.lastSend < P.SEND_GAP then return false end
  session.lastSend = t
  sendAddon(P.Encode(), groupKind())
  return true
end

function P.Query()
  if not P.CanSync() or inCombat() then return false end
  sendAddon("Q", groupKind())
  return true
end

local function shortName(n)
  if type(n) ~= "string" then return nil end
  if Ambiguate then return Ambiguate(n, "short") end
  return (n:gsub("%-.*$", ""))
end

function P.OnAddonMessage(prefix, msg, kind, sender)
  if prefix ~= P.PREFIX or hasSecret(msg, sender) or type(sender) ~= "string" then return end
  local name = shortName(sender)
  local mine = UnitName("player")
  if not name or (not isSecret(mine) and name == mine) then return end
  if not P.active or P.IsPaused() or not db.opts.sync then return end
  -- only group channels, only people in your group now
  if not GROUP_CHANNELS[kind] or not groupKind() or not rosterNames()[name] then return end
  if #msg > 64 then return end
  if msg == "Q" then
    local t = clock()
    if session.lastReply and t - session.lastReply < P.REPLY_GAP then return end
    session.lastReply = t
    P.Broadcast(true)
    return
  end
  local rec = P.Decode(msg)
  if rec and #rec.mask == #P.STEPS then
    rec.t = clock()
    session.party[name] = rec
    if P.Refresh then P.Refresh() end
  end
end

-- Drops people who left the group or went quiet.
function P.PruneParty()
  local kind = groupKind()
  local inGroup = rosterNames()
  local t = clock()
  for name, rec in pairs(session.party) do
    if not kind or not inGroup[name] or t - (rec.t or 0) > P.STALE then session.party[name] = nil end
  end
end

-- Another warlock in the group with the whole kit (sorted, so the answer is stable).
function P.KitHolder()
  local names = {}
  for name, rec in pairs(session.party) do if rec.kit then names[#names + 1] = name end end
  table.sort(names)
  return names[1]
end

-- Warlocks in the group who are at the ritual (Imp Delivery done, no Dreadsteed yet), counting you.
function P.Binders()
  local n = 0
  for _, rec in pairs(session.party) do
    if not rec.dread and rec.mask:sub(11, 11) == "1" then n = n + 1 end
  end
  local status, dread = P.Status()
  if not dread and status[7629] == "done" then n = n + 1 end
  return n
end

-- Ritual check ---------------------------------------------------------------------------------------
local function groupHasClass(classFile)
  local n = (GetNumGroupMembers and GetNumGroupMembers()) or 0
  if isSecret(n) or type(n) ~= "number" then return false end
  for i = 1, n do
    local unit = inRaid() and ("raid" .. i) or ("party" .. i)
    local _, cls = UnitClass(unit)
    if not isSecret(cls) and cls == classFile then return true end
  end
  return false
end

function P.GroupSize()
  if not groupKind() then return 1 end
  local n = GetNumGroupMembers and GetNumGroupMembers() or 1
  if isSecret(n) or type(n) ~= "number" then return 1 end
  return math.max(1, n)
end

-- { { ok = bool, text = "..." } ... } for the Dire Maul ritual, from your own point of view.
function P.RitualCheck()
  local status, dread = P.Status()
  local out = {}
  local function add(okk, text) out[#out + 1] = { ok = okk and true or false, text = text } end
  if dread then add(true, "You already have the Dreadsteed. You can still run the ritual for others with your kit.") end
  add(P.Level() >= 60, "Level 60 (" .. P.Level() .. ")")
  if not dread then add(status[7629] == "done", "Imp Delivery done (Scholomance)") end
  local holder = P.KitHolder()
  if P.HasKit() then add(true, "Ritual kit in your bags (Jar, Lodestone, Glyphs)")
  else
    local missing = {}
    for _, key in ipairs(P.KIT) do if P.Count(key) < 1 then missing[#missing + 1] = P.ITEM[key].name end end
    add(holder ~= nil, holder and ("Ritual kit: " .. holder .. " has one (you can skip buying " .. table.concat(missing, ", ") .. ")")
      or ("Ritual kit: missing " .. table.concat(missing, ", ") .. " (Gorzeeki)"))
  end
  local shards = P.Count("soulshard")
  add(shards >= P.RITUAL_SHARDS, ("Soul Shards %d/%d (the Lodestone fixes a broken relic for one shard)"):format(shards, P.RITUAL_SHARDS))
  local key = P.Count("crescent") > 0
  add(key or groupHasClass("ROGUE"), key and "Crescent Key in your bags" or (groupHasClass("ROGUE") and "No Crescent Key, but a rogue is in the group (lockpicking 300)" or "Door: no Crescent Key and no rogue in the group"))
  local size = P.GroupSize()
  add(size >= 5, ("Group %d/5"):format(size))
  return out
end

-- The one line the "Post to party" button sends. Counts only, no names.
function P.PlanText()
  local shards = P.Count("soulshard")
  local kit = P.HasKit() and "kit ready" or (P.KitHolder() and "kit in the group" or "kit missing")
  local door = P.Count("crescent") > 0 and "I have a Crescent Key" or "need a Crescent Key or a rogue"
  return ("[Pactbook] Dreadsteed ritual in Dire Maul West: %s, %d Soul Shards, %s, warlocks binding: %d. Kill Immol'thar first, then guard the Bell, Wheel and Candle."):format(kit, shards, door, P.Binders())
end

local function chatLockdown()
  local f = api(C_ChatInfo, "InChatMessagingLockdown")
  if not f then return false end
  local okk, v = pcall(f)
  return okk and not isSecret(v) and v == true
end
P.chatLockdown = chatLockdown

-- Only from a button or /pact post. Never in chat lockdown; a failed send is not reported as posted.
function P.PostPlan()
  local kind = groupKind()
  if not kind then say("You are not in a group; nothing was posted.") return false end
  if chatLockdown() then say("Chat is locked right now (encounter in progress); nothing was posted.") return false end
  local f = api(C_ChatInfo, "SendChatMessage")
  if not f then return false end
  local okk = pcall(f, (P.PlanText():gsub("|", "/")), kind)
  if not okk then say("The plan could not be posted.") return false end
  return true
end

-- Text ------------------------------------------------------------------------------------------------
local COLOR = { done = "|cff60c060", active = "|cffffd060", ready = "|cffffffff", locked = "|cff808080" }
local MARK = { done = "done", active = "in log", ready = "ready", locked = "later" }

function P.StatusLine()
  local status, dread = P.Status()
  if dread then return "Dreadsteed: learned." end
  local nextSteps = P.NextSteps(status)
  local missing = 0
  for _, it in ipairs(P.Shopping(status)) do if it.have < it.need then missing = missing + 1 end end
  local gold = P.GoldLeft(status)
  local parts = { ("Dreadsteed: %d/%d steps"):format(P.DoneCount(status), #P.STEPS) }
  if nextSteps[1] then parts[#parts + 1] = "next: " .. nextSteps[1].name end
  if missing > 0 then parts[#parts + 1] = missing .. " material" .. (missing == 1 and "" or "s") .. " short" end
  if gold > 0 then parts[#parts + 1] = P.Money(gold) .. " to buy" end
  return table.concat(parts, " · ")
end

-- All lines of the window (also used by /pact status in chat).
function P.Lines()
  local status, dread = P.Status()
  local L = {}
  local function add(s) L[#L + 1] = s end
  add("|cffd0b0ffClass spells from quests|r")
  for _, row in ipairs(P.Milestones()) do
    local m = row.m
    local c = row.known and "|cff60c060" or (row.due and "|cffffd060" or "|cff808080")
    add(("%s%s|r  |cff999999lvl %d · %s|r"):format(c, m.name, m.level, row.known and "known" or m.how))
  end
  add(" ")
  add("|cffd0b0ffDreadsteed of Xoroth|r  " .. P.StatusLine())
  if P.Level() < P.MIN_LEVEL and not dread then add("|cff999999The chain starts at level " .. P.MIN_LEVEL .. ".|r") end
  for i, s in ipairs(P.STEPS) do
    local k = status[s.id]
    add(("%s%2d. %s|r  |cff999999%s%s|r"):format(COLOR[k], i, s.name, MARK[k], s.group and " · group" or ""))
    if k == "active" or k == "ready" then
      add("     |cffcccccc" .. s.todo .. "|r")
      local e = session.log[s.id]
      for _, o in ipairs(e and e.objectives or {}) do add("     " .. (o.done and "|cff60c060" or "|cffffd060") .. o.text .. "|r") end
    end
  end
  if not dread then
    local shop = P.Shopping(status)
    if #shop > 0 then
      add(" ")
      add("|cffd0b0ffMaterials (bags + bank)|r")
      for _, it in ipairs(shop) do
        local c = it.have >= it.need and "|cff60c060" or "|cffffffff"
        local alts = it.alts > 0 and ("  |cff999999+%d on alts|r"):format(it.alts) or ""
        add(("%s%s %d/%d|r%s  |cff999999%s|r"):format(c, it.name, math.min(it.have, it.need), it.need, alts, it.step.name))
      end
    end
    local buys = P.Purchases(status)
    if #buys > 0 then
      local gold, saved = P.GoldLeft(status)
      add(" ")
      local money = GetMoney and GetMoney() or 0
      if isSecret(money) or type(money) ~= "number" then money = 0 end
      add(("|cffd0b0ffTo buy|r  %s (you have %s)"):format(P.Money(gold), P.Money(money)))
      for _, b in ipairs(buys) do
        add(("%s%s  %s|r"):format(b.shared and "|cff808080" or "|cffffffff", b.label, P.Money(b.copper)) .. (b.shared and "  |cff60c060a groupmate has the kit|r" or ""))
      end
      if saved > 0 then add(("|cff60c060Joining the groupmate's ritual saves %s.|r"):format(P.Money(saved))) end
    end
  end
  local names = {}
  for name in pairs(session.party) do names[#names + 1] = name end
  table.sort(names)
  if #names > 0 then
    add(" ")
    add("|cffd0b0ffWarlocks in your group (Pactbook)|r")
    for _, name in ipairs(names) do
      local r = session.party[name]
      add(("%s  %s  %s  %d shards"):format(name, r.dread and "has Dreadsteed" or (r.done .. "/" .. #P.STEPS .. " steps"), r.kit and "|cff60c060kit|r" or "no kit", r.shards or 0))
    end
  end
  return L
end

-- Tooltip lines for an item ID (nil when nothing to say).
function P.TooltipLines(itemID)
  if not P.active or P.IsPaused() or not db.opts.tooltip then return nil end
  if type(itemID) ~= "number" or isSecret(itemID) then return nil end
  local it = P.ITEM_BY_ID[itemID]
  if not it or it.key == "soulshard" then return nil end
  local status, dread = P.Status()
  if dread then return nil end
  if it.kit then return { "Pactbook: Dreadsteed ritual kit, not used up; one per group is enough." } end
  for _, s in ipairs(P.STEPS) do
    for _, n in ipairs(s.need or {}) do
      if n[1] == it.key and status[s.id] ~= "done" then
        local need = P.NeedCount(s, n[1], n[2])
        local alts = P.AltCount(n[1])
        return { ("Pactbook: %s needs %d (you have %d%s)"):format(s.name, need, P.Count(n[1]), alts > 0 and (", alts " .. alts) or "") }
      end
    end
  end
  return nil
end

-- Slash ----------------------------------------------------------------------------------------------
local HELP = {
  "/pact  open or close the window  ·  /pact status  one line in chat  ·  /pact list  materials and gold",
  "/pact ritual  Dire Maul ritual check  ·  /pact post  post the ritual plan to party/raid (no names)",
  "/pact alts  your other warlocks  ·  /pact done <step> / undo <step>  correct a step by hand",
  "/pact tooltip||remind||auto||sync on||off  ·  /pact off|on  pause or resume on this character  ·  /pact reset yes",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function P.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then for _, l in ipairs(HELP) do say(l) end return end
  if not db then P.Init() end
  if cmd == "alts" then
    local list = P.Alts()
    if #list == 0 then say("No other warlocks seen yet; log in on them once.") return end
    for _, a in ipairs(list) do
      local r = a.rec
      local items = {}
      for key, n in pairs(r.items or {}) do if P.ITEM[key] then items[#items + 1] = P.ITEM[key].name .. " " .. n end end
      table.sort(items)
      say(("%s (%s): %s%s"):format(a.name, r.level or "?", r.dread and "Dreadsteed" or ((r.steps or 0) .. "/" .. #P.STEPS .. " steps"),
        #items > 0 and (" · " .. table.concat(items, ", ")) or ""))
    end
    return
  end
  if not P.active then say("Pactbook is for warlocks; this character is not one. /pact alts lists your warlocks.") return end
  if cmd == "off" or cmd == "pause" then P.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then P.SetPaused(false)
  elseif cmd == "" or cmd == "show" then
    if P.IsPaused() and cmd == "" then say("paused on this character; /pact on to resume.") return end
    P.ScanLog()
    if P.Toggle then P.Toggle() end
  elseif cmd == "status" then P.ScanLog(); say(P.StatusLine())
  elseif cmd == "list" then
    P.ScanLog()
    local status, dread = P.Status()
    if dread then say("Dreadsteed learned; nothing left to gather.") return end
    local shop = P.Shopping(status)
    for _, it in ipairs(shop) do
      say(("%s %d/%d%s (%s)"):format(it.name, math.min(it.have, it.need), it.need, it.alts > 0 and (", +" .. it.alts .. " on alts") or "", it.step.name))
    end
    local gold, saved = P.GoldLeft(status)
    say(("Gold still to spend: %s%s."):format(P.Money(gold), saved > 0 and (" (" .. P.Money(saved) .. " less with the groupmate's kit)") or ""))
  elseif cmd == "ritual" then
    P.ScanLog()
    for _, r in ipairs(P.RitualCheck()) do say((r.ok and "|cff60c060ok|r  " or "|cffff6060no|r  ") .. r.text) end
  elseif cmd == "post" then P.PostPlan()
  elseif cmd == "done" or cmd == "undo" then
    local n = tonumber(arg)
    local st = n and P.STEPS[n]
    if not st then say("Give a step number 1-" .. #P.STEPS .. ", e.g. /pact " .. cmd .. " 3") return end
    me.done[st.id] = (cmd == "done") or nil
    say(("Step %d (%s) %s."):format(n, st.name, cmd == "done" and "marked done" or "no longer marked done"))
    if P.Refresh then P.Refresh() end
  elseif cmd == "reset" then
    if arg ~= "yes" then say("This forgets this character's hand-marked steps and the learned counts. Type /pact reset yes") return end
    me.done = {}; db.counts = {}
    say("Reset.")
  elseif OPTS[cmd] ~= nil then
    db.opts[cmd] = onOff(arg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  else
    for _, l in ipairs(HELP) do say(l) end
  end
end

function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= P.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "PACTBOOK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- NPC auto-open --------------------------------------------------------------------------------------
-- Opens the window when you talk to a chain NPC, out of combat, unless you closed it at that NPC.
function P.OnNpc()
  if not P.active or P.IsPaused() or not db.opts.auto or inCombat() then return false end
  local name = UnitName("npc")
  if not name or isSecret(name) or not P.NPCS[name] or session.dismissed[name] then return false end
  local _, dread = P.Status()
  if dread then return false end
  P.ScanLog()
  session.npc = name
  if P.Show then P.Show(true) end
  return true
end

-- Events ---------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
P.eventFrame = f
local EVENTS = { "ADDON_LOADED", "PLAYER_LOGIN", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED",
  "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE",
  "CHAT_MSG_ADDON", "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DETAIL", "MERCHANT_SHOW",
  -- a newly learned spell: LEARNED_SPELL_IN_SKILL_LINE on the 12.x engine, LEARNED_SPELL_IN_TAB on classic clients
  -- (12.0.0 removed the latter). The client skips the one it does not know.
  "LEARNED_SPELL_IN_SKILL_LINE", "LEARNED_SPELL_IN_TAB" }
P.EVENTS = EVENTS
for _, e in ipairs(EVENTS) do pcall(f.RegisterEvent, f, e) end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Pactbook" then
      P.Init()
      if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, P.PREFIX) end
      -- /pactbook always; the short /pact only when no other addon or the game uses it
      SLASH_PACTBOOK1 = "/pactbook"
      if P.SlashFree("/pact") then SLASH_PACTBOOK2 = "/pact"; P.CMD = "/pact" else SLASH_PACTBOOK2 = nil; P.CMD = "/pactbook" end
      SlashCmdList.PACTBOOK = P.Slash
      if P.HookTooltip then P.HookTooltip() end
    end
    return
  end
  if not db or not P.active then return end
  if event == "PLAYER_LOGIN" then
    -- quiet: just read the state, say nothing
    P.ScanLog(); P.SaveMe()
  elseif event == "QUEST_LOG_UPDATE" then
    if not inCombat() then P.ScanLog(); if P.Refresh then P.Refresh() end end
  elseif event == "QUEST_TURNED_IN" then
    if P.OnTurnedIn(...) then P.SaveMe(); P.Broadcast(true) end
  elseif event == "BAG_UPDATE_DELAYED" or event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
    if not inCombat() then P.SaveMe(); if P.Refresh then P.Refresh() end end
  elseif event == "PLAYER_LEVEL_UP" then
    -- the new level comes as the first argument; UnitLevel may lag a moment
    local lvl = ...
    if type(lvl) == "number" then session.levelHint = lvl end
    P.Remind()
  elseif event == "LEARNED_SPELL_IN_SKILL_LINE" or event == "LEARNED_SPELL_IN_TAB" then
    P.SaveMe()
  elseif event == "PLAYER_REGEN_ENABLED" then
    P.Flush()
  elseif event == "GROUP_ROSTER_UPDATE" then
    P.PruneParty()
    if groupKind() then P.Broadcast(); P.Query() end
    if P.Refresh then P.Refresh() end
  elseif event == "CHAT_MSG_ADDON" then
    P.OnAddonMessage(...)
  elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" or event == "QUEST_DETAIL" or event == "MERCHANT_SHOW" then
    P.OnNpc()
  end
end)
