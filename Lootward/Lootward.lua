-- Lootward: a witness for your group's loot settings.
-- * Watches the loot method, the master looter and the threshold for the whole run, and marks every change:
--   in combat, during a boss fight, right after a kill, switched back soon after, or against the leader's pledge.
-- * Keeps who received what (rolls vs. master looter, and what the looter kept) from the game's loot lines.
-- * After the fight (never in combat) a small card tells you what happened, with "Tell group" and "Copy report"
--   buttons. Nothing is posted unless you click; the group line carries no names.
-- * A leader can pledge the loot setup; members with Lootward see the pledge and are told if it is broken.
-- Built only on group, loot-method, encounter and chat events: no combat log.
Lootward = {}
local L = Lootward
L.VERSION = "0.1.2"
L.PREFIX = "LOOTWARD"
L.PROTO = 1
L.MAX_RUNS = 30
L.MAX_CHANGES = 100
L.MAX_ITEMS = 200
L.RUN_IDLE = 2 * 3600       -- a run untouched this long is over (also after a /reload)
L.KILL_WINDOW = 120         -- a change this soon after a boss died counts as "right after the kill"
L.FLIP_WINDOW = 300         -- a change undone within this time counts as "switched back"
L.WIN_WINDOW = 30           -- a "won" line and the matching "receives loot" line belong together
L.SEND_GAP = 5
L.QUERY_GAP = 30

-- The 12.x client hides some values from addons during combat ("secret" values). Anything secret is unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
L.isSecret = isSecret
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) then return v end end

-- Group chat on 12.x can refuse a message (chat lockdown, "PARTY" in an instance-only group): never raise, report false.
local function sendChat(msg, channel)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if type(f) ~= "function" then return false end
  return (pcall(f, msg, channel)) == true
end
L.SendChat = sendChat

-- True while the client blocks addon chat (12.x C_ChatInfo.InChatMessagingLockdown).
function L.ChatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if type(f) ~= "function" then return false end
  local ok, locked = pcall(f)
  return ok and not isSecret(locked) and locked == true
end

local db, me
local session = { combat = false, alerts = {}, lastSend = -1000, lastQuery = -1000, roster = {} }
L.session = session

local function stamp() return (time and time()) or 0 end
local function clock(t) return (date and date("%H:%M:%S", t)) or "" end
local function clockShort(t) return (date and date("%H:%M", t)) or "" end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7fc8ffLootward:|r " .. msg) end
L.say = say
function L.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
L.InCombat = inCombat

local function shortName(name)
  name = str(name)
  if not name then return nil end
  if Ambiguate then
    local ok, s = pcall(Ambiguate, name, "none")
    if ok and str(s) then return s end
  end
  return (name:gsub("%-.*$", ""))
end
L.shortName = shortName

-- pcall that also accepts a missing function (returns false). On failure the 2nd value is the error: callers check ok.
local function safeCall(f, ...)
  if type(f) ~= "function" then return false end
  return pcall(f, ...)
end

-- Loot methods ------------------------------------------------------------------------------------------------
L.METHOD_NAMES = { group = "Group Loot", master = "Master Loot", freeforall = "Free for All", roundrobin = "Round Robin",
  needbeforegreed = "Need before Greed", personal = "Personal Loot" }
-- Methods where one person decides (master looter) or anyone can grab (free for all).
L.CONTROL = { master = true, freeforall = true }
-- Retail-style enum values (Enum.LootMethod) when the client gives numbers.
L.METHOD_BY_NUMBER = { [0] = "freeforall", [1] = "roundrobin", [2] = "master", [3] = "group", [4] = "needbeforegreed", [5] = "personal" }
L.QUALITY_NAMES = { [0] = "Poor", [1] = "Common", [2] = "Uncommon", [3] = "Rare", [4] = "Epic", [5] = "Legendary" }

function L.MethodKey(raw)
  if isSecret(raw) then return nil end
  if type(raw) == "number" then
    if Enum and Enum.LootMethod then
      for k, v in pairs(Enum.LootMethod) do
        if v == raw then
          local key = tostring(k):lower()
          if key == "masterlooter" then key = "master" end
          if L.METHOD_NAMES[key] then return key end
        end
      end
    end
    return L.METHOD_BY_NUMBER[raw]
  end
  if type(raw) ~= "string" then return nil end
  local key = raw:lower():gsub("[%s_]", "")
  if key == "masterlooter" then key = "master" end
  if key == "personalloot" then key = "personal" end
  if L.METHOD_NAMES[key] then return key end
end

function L.MethodName(key) return L.METHOD_NAMES[key or ""] or "unknown loot" end

-- Group -------------------------------------------------------------------------------------------------------
local function groupKind()
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end
L.groupKind = groupKind

-- The chat channel for the group line: the instance group (dungeon finder, battleground) has its own channel.
function L.ChatChannel()
  if IsInGroup then
    local ok, inst = pcall(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2)
    if ok and not isSecret(inst) and inst == true then return "INSTANCE_CHAT" end
  end
  return groupKind()
end

-- "Tell group" only speaks about the run in progress: an older run's heads-up would mislead the current group.
function L.CanTell(run)
  local cur = session.run
  return cur ~= nil and (run == nil or run == cur)
end

local function unitName(unit)
  local ok, n = safeCall(UnitName, unit)
  if ok then return shortName(n) end
end

function L.ScanRoster()
  local roster, leader = {}, nil
  local myName = unitName("player")
  local kind = groupKind()
  if myName then roster[myName] = "player" end
  if kind then
    local n = num(GetNumGroupMembers and GetNumGroupMembers()) or 0
    for i = 1, n do
      local unit = (kind == "RAID") and ("raid" .. i) or ("party" .. i)
      local name = unitName(unit)
      if name and name ~= myName then roster[name] = unit end
    end
    for name, unit in pairs(roster) do
      local ok, is = safeCall(UnitIsGroupLeader, unit)
      if ok and is == true then leader = name end
    end
  end
  session.roster, session.leader = roster, leader
  return roster, leader
end

function L.Size()
  local n = 0
  for _ in pairs(session.roster) do n = n + 1 end
  return n
end

-- Reads the loot setup: { method, ml, threshold, leader } or nil plus "secret" when the client hides it.
function L.ReadState()
  if not groupKind() then return nil, "solo" end
  local method, partyIdx, raidIdx
  local ok
  if C_PartyInfo and C_PartyInfo.GetLootMethod then
    ok, method, partyIdx, raidIdx = safeCall(C_PartyInfo.GetLootMethod)
  else
    ok, method, partyIdx, raidIdx = safeCall(_G.GetLootMethod)
  end
  if not ok then return nil, "none" end
  if hasSecret(method, partyIdx, raidIdx) then return nil, "secret" end
  local key = L.MethodKey(method)
  if not key then return nil, "none" end
  local ml
  if key == "master" then
    raidIdx, partyIdx = num(raidIdx), num(partyIdx)
    if raidIdx and IsInRaid and IsInRaid() then ml = unitName("raid" .. raidIdx)
    elseif partyIdx then ml = unitName(partyIdx == 0 and "player" or ("party" .. partyIdx)) end
    if not ml and raidIdx then ml = unitName("raid" .. raidIdx) end
  end
  local thFn = (C_PartyInfo and C_PartyInfo.GetLootThreshold) or _G.GetLootThreshold
  local okT, th = safeCall(thFn)
  if okT and isSecret(th) then return nil, "secret" end
  return { method = key, ml = ml, threshold = num(th), leader = session.leader }
end

-- Same loot setup? A threshold the client did not report on one side is not a difference.
function L.SameState(a, b)
  if not a or not b then return a == b end
  if a.method ~= b.method or a.ml ~= b.ml then return false end
  if a.threshold and b.threshold and a.threshold ~= b.threshold then return false end
  return true
end

function L.Describe(s, withLeader)
  if not s then return "unknown" end
  local out = L.MethodName(s.method)
  if s.method == "master" then out = out .. " (looter " .. (s.ml or "?") .. ")" end
  if s.threshold and L.QUALITY_NAMES[s.threshold] then out = out .. ", threshold " .. L.QUALITY_NAMES[s.threshold] end
  if withLeader and s.leader then out = out .. ", leader " .. s.leader end
  return out
end

local function copyState(s)
  if not s then return nil end
  return { method = s.method, ml = s.ml, threshold = s.threshold, leader = s.leader }
end

-- Why a change matters. Returns severity ("own", "ok", "note", "alert") and a list of reasons.
-- ctx: { combat, encounter, sinceKill, killName, prev (the change before), pledge, self }
function L.Classify(from, to, ctx)
  ctx = ctx or {}
  local reasons = {}
  if ctx.self then return "own", reasons end
  if not to then return "note", { "the new setting was hidden by the game" } end
  local risky = false
  if to.method and from and from.method ~= to.method and L.CONTROL[to.method] then
    risky = true
    reasons[#reasons + 1] = "switched to " .. L.MethodName(to.method)
  elseif to.method and not from and L.CONTROL[to.method] then
    risky = true
    reasons[#reasons + 1] = "set to " .. L.MethodName(to.method)
  end
  if to.method == "master" and from and from.method == "master" and from.ml ~= to.ml then
    risky = true
    reasons[#reasons + 1] = "master looter changed from " .. (from.ml or "?") .. " to " .. (to.ml or "?")
  end
  if to.method == "master" and to.ml and to.leader and to.ml == to.leader and from and from.method ~= "master" then
    reasons[#reasons + 1] = "the leader made themselves the looter"
  end
  if from and to.threshold and from.threshold and to.threshold ~= from.threshold and from.method == to.method then
    local up = to.threshold > from.threshold
    if (to.method == "master" and not up) or (to.method ~= "master" and up and not L.CONTROL[to.method]) then
      risky = true
      reasons[#reasons + 1] = string.format("threshold %s from %s to %s", up and "raised" or "lowered",
        L.QUALITY_NAMES[from.threshold] or "?", L.QUALITY_NAMES[to.threshold] or "?")
    end
  end
  local timing = false
  if ctx.encounter then
    timing = true
    reasons[#reasons + 1] = "during the " .. ctx.encounter .. " fight"
  elseif ctx.combat then
    timing = true
    reasons[#reasons + 1] = "in combat"
  end
  if ctx.sinceKill and ctx.sinceKill <= L.KILL_WINDOW then
    timing = true
    reasons[#reasons + 1] = string.format("%d s after %s died", math.floor(ctx.sinceKill), ctx.killName or "a boss")
  end
  -- Switched to Master Loot (or Free for All) and back again soon: the "take it and hide it" pattern.
  -- It is an alert when items were handed out in between, otherwise just a note (a mis-click fixed).
  local flip, flipAlert = nil, false
  if ctx.prev and ctx.prev.from and ctx.prev.to and ctx.prev.t and ctx.t and ctx.t - ctx.prev.t <= L.FLIP_WINDOW
     and L.SameState(ctx.prev.from, to) and not L.SameState(ctx.prev.from, from) then
    flip = { via = ctx.prev.to.method, secs = math.floor(ctx.t - ctx.prev.t), start = ctx.prev.t, items = ctx.flipItems or 0 }
    local via = L.CONTROL[flip.via] and L.MethodName(flip.via) or "another setting"
    reasons[#reasons + 1] = string.format("switched back after %d s on %s", flip.secs, via)
    if flip.items > 0 then
      flipAlert = true
      reasons[#reasons + 1] = string.format("%d item%s handed out in between", flip.items, flip.items == 1 and " was" or "s were")
    end
  end
  local broken = false
  if ctx.pledge and not L.SameState(ctx.pledge, to) then
    broken = true
    reasons[#reasons + 1] = "breaks " .. (ctx.pledge.by or "the leader") .. "'s pledge (" .. L.Describe(ctx.pledge) .. ")"
  end
  local sev
  if broken or flipAlert or (risky and timing) then sev = "alert"
  elseif risky or flip then sev = "note"
  else sev = "ok" end
  return sev, reasons, flip
end

-- Runs ------------------------------------------------------------------------------------------------------------
local function zoneName()
  local inInst = false
  if IsInInstance then
    local ok, a = safeCall(IsInInstance)
    inInst = ok and a == true
  end
  local zone
  if inInst and GetInstanceInfo then
    local ok, n = safeCall(GetInstanceInfo)
    zone = ok and str(n) or nil
  end
  if not zone and GetRealZoneText then
    local ok, n = safeCall(GetRealZoneText)
    zone = ok and str(n) or nil
  end
  return zone or "?", inInst
end
L.ZoneName = zoneName

function L.CurrentRun() return session.run end

function L.StartRun(state)
  local zone, inside = zoneName()
  local t = stamp()
  local run = { zone = zone, inside = inside or nil, start = t, last = t, kind = groupKind(), size = L.Size(),
    leader = session.leader, baseline = copyState(state), changes = {}, items = {}, kills = {}, alerts = 0 }
  table.insert(me.runs, 1, run)
  while #me.runs > L.MAX_RUNS do table.remove(me.runs) end
  session.run = run
  session.state = copyState(state)
  me.current = true
  return run
end

function L.EndRun()
  local run = session.run
  if run then run.ended = stamp(); run.last = run.ended end
  session.run, session.state, session.pledge, session.encounter = nil, nil, nil, nil
  session.wins = {}
  me.current = nil
end

-- After a /reload or relog: carry on with the newest run when still grouped and it is recent.
function L.Resume()
  local r = me.runs[1]
  if me.current and r and not r.ended and groupKind() and stamp() - (r.last or r.start or 0) <= L.RUN_IDLE then
    session.run = r
    session.state = copyState(r.state or r.baseline)
    session.pledge = r.pledge
    return r
  end
  if r and me.current and not r.ended then r.ended = r.last or stamp() end
  me.current = nil
  return nil
end

local function touch(run) run.last = stamp() end

local function addChange(run, rec)
  run.changes[#run.changes + 1] = rec
  while #run.changes > L.MAX_CHANGES do table.remove(run.changes, 1) end
  touch(run)
end

-- Records the move from session.state to `to`. `pending`: the game hid the new value (filled in after combat).
function L.RecordChange(to, pending)
  local run = session.run
  if not run then return nil end
  local from = session.state
  if not pending and L.SameState(from, to) then return nil end
  -- several hidden changes in one fight are one entry: its final value is read after combat
  if pending then
    local last = run.changes[#run.changes]
    if last and last.kind == "loot" and last.pending then return last end
  end
  local t = stamp()
  local leader = session.leader
  if to then to.leader = to.leader or leader end
  local enc = session.encounter
  local sinceKill = session.lastKill and (t - session.lastKill.t) or nil
  local rec = { kind = "loot", t = t, from = copyState(from), to = copyState(to), by = leader,
    combat = inCombat() or nil, encounter = enc and enc.name or nil, pending = pending or nil,
    killName = (sinceKill and sinceKill <= L.KILL_WINDOW) and session.lastKill.name or nil,
    sinceKill = (sinceKill and sinceKill <= L.KILL_WINDOW) and sinceKill or nil }
  if not pending then L.Judge(rec) end
  addChange(run, rec)
  if to then session.state = copyState(to); run.state = copyState(to) end
  return rec
end

-- Items handed out by a master looter or grabbed under Free for All between two times.
function L.HandedOut(run, t1, t2)
  local n = 0
  for _, it in ipairs((run and run.items) or {}) do
    if it.t >= t1 and it.t <= t2 and (it.how == "master" or it.how == "free") then n = n + 1 end
  end
  return n
end

function L.Judge(rec)
  local run = session.run
  local me_ = unitName("player")
  local prev
  if run then
    for i = #run.changes, 1, -1 do
      local c = run.changes[i]
      if c ~= rec and c.kind == "loot" and not c.pending and not c.mismatch and c.t <= rec.t then prev = c; break end
    end
  end
  local ctx = { combat = rec.combat, encounter = rec.encounter, sinceKill = rec.sinceKill, killName = rec.killName,
    prev = prev, flipItems = prev and L.HandedOut(run, prev.t, rec.t) or 0,
    pledge = session.pledge, self = (rec.by ~= nil and rec.by == me_), t = rec.t }
  rec.severity, rec.reasons, rec.flip = L.Classify(rec.from, rec.to, ctx)
  if rec.severity == "alert" and run then
    run.alerts = (run.alerts or 0) + 1
    session.alerts[#session.alerts + 1] = rec
    L.QueueNotice()
  end
  return rec.severity
end

-- After combat: the hidden changes get their real values.
function L.ResolvePending()
  local run = session.run
  if not run then return 0 end
  local n = 0
  for _, c in ipairs(run.changes) do
    if c.pending then
      local s = L.ReadState()
      if s then
        c.to = copyState(s)
        c.to.leader = c.to.leader or c.by
        c.pending = nil
        L.Judge(c)
        session.state = copyState(s); run.state = copyState(s)
      else
        c.pending = nil
        c.severity, c.reasons = "note", { "the new setting was hidden by the game" }
      end
      n = n + 1
    end
  end
  return n
end

-- Events -------------------------------------------------------------------------------------------------------------
function L.OnLootMethodChanged()
  if not me then return end
  if not groupKind() then return end
  if not session.run then L.StartRun(L.ReadState()); return end
  local s, why = L.ReadState()
  if not s then
    if why == "secret" then return L.RecordChange(nil, true) end
    return nil
  end
  return L.RecordChange(s)
end

function L.OnRoster()
  if not me then return end
  local wasGrouped = session.grouped
  L.ScanRoster()
  local kind = groupKind()
  session.grouped = kind and true or false
  if not kind then
    if session.run then L.EndRun() end
    if wasGrouped then session.lastQuery = -1000 end
    L.Changed("group")
    return
  end
  local run = session.run
  local state = L.ReadState()
  if not run then
    run = L.StartRun(state)
    L.JoinLine(state)
    if not L.IsLeader() then L.Query() end
  else
    run.kind = kind
    local n = L.Size()
    if n > (run.size or 0) then run.size = n end
    if state and not L.SameState(session.state, state) then L.RecordChange(state) end
  end
  if session.pledge and session.pledge.by and not session.roster[session.pledge.by] then
    session.pledge = nil; run.pledge = nil
  end
  L.Changed("group")
end

function L.OnLeaderChanged()
  if not me or not session.run then return end
  local old = session.leader
  L.ScanRoster()
  local new = session.leader
  if old and new and old ~= new then
    addChange(session.run, { kind = "leader", t = stamp(), from = old, to = new, combat = inCombat() or nil,
      encounter = session.encounter and session.encounter.name or nil })
    if session.pledge and session.pledge.by ~= new then session.pledge = nil; session.run.pledge = nil end
    session.run.leader = new
  end
  -- a new leader may come with a new loot setup
  local s = L.ReadState()
  if s and not L.SameState(session.state, s) then L.RecordChange(s) end
  L.Changed("leader")
end

function L.OnCombat(start)
  session.combat = start and true or false
  if start and L.HideCard then L.HideCard() end
  if not start then
    L.ResolvePending()
    L.QueueNotice()
  end
end

function L.OnEncounterStart(id, name)
  if not session.run then return end
  name = str(name) or "boss"
  session.encounter = { id = num(id), name = name, t = stamp(), state = copyState(session.state) }
  touch(session.run)
end

function L.OnEncounterEnd(id, name, _, _, success)
  local run = session.run
  local enc = session.encounter
  name = str(name) or (enc and enc.name) or "boss"
  session.encounter = nil
  if not run then return end
  if num(success) == 1 or success == true then L.OnBossKill(id, name) end
  touch(run)
end

function L.OnBossKill(id, name)
  local run = session.run
  if not run then return end
  name = str(name) or "boss"
  local t = stamp()
  if session.lastKill and session.lastKill.name == name and t - session.lastKill.t < 30 then return end
  session.lastKill = { name = name, t = t }
  run.kills[#run.kills + 1] = { name = name, t = t, state = copyState(session.state) }
  touch(run)
end

-- Loot lines -----------------------------------------------------------------------------------------------------------
L.MESSAGES = {
  LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d.",
  LOOT_ITEM_SELF = "You receive loot: %s.",
  LOOT_ITEM_MULTIPLE = "%s receives loot: %sx%d.",
  LOOT_ITEM = "%s receives loot: %s.",
  LOOT_ROLL_YOU_WON = "You won: %s",
  LOOT_ROLL_WON = "%s won: %s",
}
L.MESSAGE_ORDER = {
  { "LOOT_ITEM_SELF_MULTIPLE", "receive", "self,num" },
  { "LOOT_ITEM_SELF", "receive", "self" },
  { "LOOT_ITEM_MULTIPLE", "receive", "who,item,num" },
  { "LOOT_ITEM", "receive", "who,item" },
  { "LOOT_ROLL_YOU_WON", "won", "self" },
  { "LOOT_ROLL_WON", "won", "who,item" },
}
local HISTORY = "^|HlootHistory:[^|]*|h.-|h:%s*"

function L.ToPattern(fmt)
  fmt = fmt:gsub(HISTORY, "")
  local order, n = {}, 0
  for pos in fmt:gmatch("%%(%d?)%$?[sd]") do n = n + 1; order[n] = tonumber(pos) or n end
  fmt = fmt:gsub("%%%d%$", "%%")
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$", order
end

local patterns
function L.BuildPatterns()
  patterns = {}
  for _, row in ipairs(L.MESSAGE_ORDER) do
    local fmt = rawget(_G, row[1])
    if type(fmt) ~= "string" or isSecret(fmt) then fmt = L.MESSAGES[row[1]] end
    local pat, order = L.ToPattern(fmt)
    patterns[#patterns + 1] = { pat = pat, order = order, kind = row[2], fields = row[3] }
  end
end

-- One CHAT_MSG_LOOT line: { kind = "receive"|"won", who, item, num } or nil.
function L.ParseLoot(msg)
  if not patterns then L.BuildPatterns() end
  if type(msg) ~= "string" or isSecret(msg) then return nil end
  msg = msg:gsub(HISTORY, "")
  for _, p in ipairs(patterns) do
    local cap = { msg:match(p.pat) }
    if cap[1] then
      local arg = {}
      for i, v in ipairs(cap) do arg[p.order[i] or i] = v end
      local out = { kind = p.kind }
      if p.fields == "self" then out.who, out.item, out.self = unitName("player"), arg[1], true
      elseif p.fields == "self,num" then out.who, out.item, out.num, out.self = unitName("player"), arg[1], tonumber(arg[2]), true
      elseif p.fields == "who,item" then out.who, out.item = shortName(arg[1]), arg[2]
      elseif p.fields == "who,item,num" then out.who, out.item, out.num = shortName(arg[1]), arg[2], tonumber(arg[3]) end
      if out.item and not out.item:find("|Hitem:") then return nil end
      return out
    end
  end
end

local QUALITY_BY_COLOR = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5 }
function L.ItemQuality(link)
  if type(link) ~= "string" then return nil end
  local getInfo = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
  if getInfo then
    local ok, name, _, quality, _, _, _, _, _, _, _, _, classID = safeCall(getInfo, link)
    if ok and str(name) and num(quality) then return quality, num(classID) end
  end
  -- the 12.x client colours links by quality code ("|cnIQ4:"); older ones by hex colour
  local iq = tonumber(link:match("|cnIQ(%d):") or "")
  if iq and L.QUALITY_NAMES[iq] then return iq end
  local color = link:match("|c%x%x(%x%x%x%x%x%x)")
  return color and QUALITY_BY_COLOR[color:lower()] or nil
end

local function itemKey(link) return tonumber((link or ""):match("item:(%d+)")) or (link or "") end
local function itemName(link) return (link or ""):match("%[(.-)%]") or link or "?" end
L.ItemName = itemName

function L.OnLoot(msg)
  if not me then return end
  if isSecret(msg) then session.hidden = (session.hidden or 0) + 1; if session.run then session.run.hidden = (session.run.hidden or 0) + 1 end; return end
  local m = L.ParseLoot(msg)
  if not m or not m.who then return m end
  local run = session.run
  if not run then return m end
  local t = stamp()
  session.wins = session.wins or {}
  if m.kind == "won" then
    session.wins[m.who .. "|" .. tostring(itemKey(m.item))] = t
    return m
  end
  local quality, classID = L.ItemQuality(m.item)
  local state = session.state
  local th = state and state.threshold or 2
  if quality == nil or quality < math.max(2, th) or classID == 12 then return m end
  local key = m.who .. "|" .. tostring(itemKey(m.item))
  local how
  local won = session.wins[key]
  if won and t - won <= L.WIN_WINDOW then how = "roll"; session.wins[key] = nil
  elseif state and state.method == "master" then how = "master"
  elseif state and state.method == "freeforall" then how = "free"
  else how = "loot" end
  local rec = { t = t, who = m.who, link = m.item, quality = quality, num = m.num, how = how,
    ml = (how == "master") and state.ml or nil }
  rec.kept = (how == "master" and state.ml ~= nil and m.who == state.ml) or nil
  run.items[#run.items + 1] = rec
  while #run.items > L.MAX_ITEMS do table.remove(run.items, 1) end
  touch(run)
  L.Changed("items")
  return m, rec
end

-- Pledge (leader) ------------------------------------------------------------------------------------------------------
function L.IsLeader()
  if not groupKind() then return false end
  local ok, is = safeCall(UnitIsGroupLeader, "player")
  return ok and is == true
end

-- `kind` only says "the group": the channel is INSTANCE_CHAT in an instance group, else PARTY or RAID.
local function sendAddon(msg, kind)
  local f = (C_ChatInfo and C_ChatInfo.SendAddonMessage) or _G.SendAddonMessage
  local channel = kind and L.ChatChannel()
  if f and channel then pcall(f, L.PREFIX, msg, channel) end
end

function L.PledgeMessage(p)
  if not p then return "P:0" end
  return string.format("P:%d:%s:%s:%s", L.PROTO, p.method or "-", p.threshold and tostring(p.threshold) or "-", p.ml or "-")
end

function L.ParsePledge(msg)
  if type(msg) ~= "string" or isSecret(msg) then return nil end
  if msg == "P:0" then return false end
  local proto, method, th, ml = msg:match("^P:(%d+):([%a]+):([%d%-]+):([^:]+)$")
  if not proto or not L.METHOD_NAMES[method] then return nil end
  return { method = method, threshold = tonumber(th), ml = (ml ~= "-") and ml or nil }
end

-- The leader pledges the current setup (on = true) or withdraws it (on = false).
function L.Pledge(on)
  local kind = groupKind()
  if not kind then return false, "You are not in a group." end
  if not L.IsLeader() then return false, "Only the group leader can pledge the loot setup." end
  if not session.run then L.StartRun(L.ReadState()) end
  if on then
    local s = L.ReadState()
    if not s then return false, "The game does not show the loot setup right now; try again out of combat." end
    local p = copyState(s)
    p.by, p.t = unitName("player"), stamp()
    session.pledge = p; session.run.pledge = p
    session.mine = true
    addChange(session.run, { kind = "pledge", t = p.t, by = p.by, to = copyState(p) })
    if not L.Paused() then sendAddon(L.PledgeMessage(p), kind) end
    L.Changed("pledge")
    return true
  else
    if not session.pledge then return false, "There is no pledge to withdraw." end
    session.pledge, session.run.pledge, session.mine = nil, nil, nil
    addChange(session.run, { kind = "unpledge", t = stamp(), by = unitName("player") })
    if not L.Paused() then sendAddon("P:0", kind) end
    L.Changed("pledge")
    return true
  end
end

function L.Query()
  local kind = groupKind()
  if not kind or L.Paused() then return false end
  local t = GetTime and GetTime() or stamp()
  if t - session.lastQuery < L.QUERY_GAP then return false end
  session.lastQuery = t
  sendAddon("Q", kind)
  return true
end

function L.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= L.PREFIX or not me then return end
  if hasSecret(prefix, msg, channel, sender) or type(msg) ~= "string" then return end
  if channel ~= "PARTY" and channel ~= "RAID" and channel ~= "INSTANCE_CHAT" then return end
  local who = shortName(sender)
  if not who or who == unitName("player") then return end
  if not session.roster[who] then L.ScanRoster() end
  if not session.roster[who] then return end
  if msg == "Q" then
    if L.Paused() or not session.pledge or not session.mine or not L.IsLeader() then return end
    local t = GetTime and GetTime() or stamp()
    if t - session.lastSend < L.SEND_GAP then return end
    session.lastSend = t
    sendAddon(L.PledgeMessage(session.pledge), groupKind())
    return
  end
  local p = L.ParsePledge(msg)
  if p == nil then return end
  if session.leader ~= who then return end
  if not session.run then L.StartRun(L.ReadState()) end
  if p == false then
    if session.pledge then
      session.pledge, session.run.pledge = nil, nil
      addChange(session.run, { kind = "unpledge", t = stamp(), by = who })
      L.Changed("pledge")
    end
    return
  end
  p.by, p.t = who, stamp()
  local old = session.pledge
  session.pledge, session.run.pledge = p, p
  if not old or not L.SameState(old, p) or old.by ~= who then
    addChange(session.run, { kind = "pledge", t = p.t, by = who, to = copyState(p) })
    if not L.Paused() and db.opts.join and not inCombat() then say(who .. " pledged the loot setup: " .. L.Describe(p) .. ".") end
    -- a pledge that differs from what the game shows right now is already broken
    local now = L.ReadState() or session.state
    if now and not L.SameState(now, p) then
      local rec = { kind = "loot", t = p.t, from = copyState(now), to = copyState(now), by = who,
        mismatch = true, severity = "alert", reasons = { "the pledge (" .. L.Describe(p) .. ") does not match the game's setting" } }
      addChange(session.run, rec)
      session.run.alerts = (session.run.alerts or 0) + 1
      session.alerts[#session.alerts + 1] = rec
      L.QueueNotice()
    end
  end
  L.Changed("pledge")
end

-- Notices ----------------------------------------------------------------------------------------------------------------
-- Shows waiting alerts, but only out of combat and never while paused.
function L.QueueNotice()
  if #session.alerts == 0 then return false end
  if L.Paused() then session.alerts = {}; return false end
  if inCombat() then return false end
  local list = session.alerts
  session.alerts = {}
  local fresh = {}
  for _, a in ipairs(list) do if not a.pending and a.severity == "alert" then fresh[#fresh + 1] = a end end
  if #fresh == 0 then return false end
  session.lastNotice = fresh
  if db.opts.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
  if db.opts.auto and L.ShowNotice then
    L.ShowNotice(fresh)
  else
    say(L.AlertLine(fresh[#fresh]) .. " |cff909090(/lw to see the log)|r")
  end
  L.Changed("alert")
  return true
end

function L.AlertLine(rec)
  if not rec then return "" end
  if rec.mismatch then return "|cffff7060" .. (rec.reasons[1] or "pledge mismatch") .. ".|r" end
  local what = rec.to and L.Describe(rec.to) or "a hidden setting"
  return string.format("|cffff7060Loot changed to %s by %s|r: %s.", what, rec.by or "the leader", table.concat(rec.reasons or {}, ", "))
end

-- Items handed out after a change (until the next loot change).
function L.ItemsAfter(run, t)
  local out = {}
  if not run then return out end
  local stop
  for _, c in ipairs(run.changes) do
    if c.kind == "loot" and c.t > t then stop = c.t; break end
  end
  for _, it in ipairs(run.items) do
    if it.t >= t and (not stop or it.t < stop) then out[#out + 1] = it end
  end
  return out
end

-- One line for group chat: what happened, no names.
function L.TellLine(run, rec)
  run = run or session.run or (me and me.runs[1])
  if not run then return nil end
  if not rec then
    for i = #run.changes, 1, -1 do local c = run.changes[i]; if c.severity == "alert" then rec = c; break end end
  end
  if not rec then return nil end
  local when = clockShort(rec.t)
  if rec.mismatch then
    return string.format("[Lootward] Heads-up: the pledged loot setup does not match the game's setting (%s).", when)
  end
  local what = rec.to and L.MethodName(rec.to.method) or "another setting"
  local why = {}
  if rec.encounter then why[#why + 1] = "during the " .. rec.encounter .. " fight"
  elseif rec.combat then why[#why + 1] = "in combat" end
  if rec.sinceKill then why[#why + 1] = string.format("%d s after %s died", math.floor(rec.sinceKill), rec.killName or "a boss") end
  for _, r in ipairs(rec.reasons or {}) do
    if r:find("^breaks") then why[#why + 1] = "against the leader's pledge" end
  end
  local line, items
  if rec.flip then
    line = string.format("[Lootward] Heads-up: loot was switched to %s and back to %s within %d s%s (%s).",
      L.MethodName(rec.flip.via), what, rec.flip.secs, #why > 0 and (", " .. table.concat(why, ", ")) or "", when)
    items = rec.flip.items or 0
    if items > 0 then line = line .. string.format(" %d item%s handed out in between.", items, items == 1 and " was" or "s were") end
  else
    line = string.format("[Lootward] Heads-up: loot was switched to %s%s (%s).", what,
      #why > 0 and (" " .. table.concat(why, ", ")) or "", when)
    items = #L.ItemsAfter(run, rec.t)
    if items > 0 then line = line .. string.format(" %d item%s handed out since.", items, items == 1 and " was" or "s were") end
  end
  if #line > 250 then
    local cut = 247
    -- never cut inside a multi-byte character (boss and zone names in other languages)
    while cut > 0 and (line:byte(cut + 1) or 0) >= 128 and (line:byte(cut + 1) or 0) < 192 do cut = cut - 1 end
    line = line:sub(1, cut) .. "..."
  end
  return line
end

function L.Tell(run, rec)
  if L.Paused() then return false, "paused - /lw on to resume" end
  if inCombat() then return false, "after combat: Lootward posts nothing during a fight." end
  local channel = L.ChatChannel()
  if not channel then return false, "You are not in a group." end
  if run ~= nil and run ~= session.run then
    return false, "That is an older run: Tell group only posts about the run in progress. Copy report works for any run."
  end
  if not session.run then return false, "Nothing to tell: no run in progress." end
  local line = L.TellLine(session.run, rec)
  if not line then return false, "Nothing to tell: no flagged loot change in this run." end
  if L.ChatLocked() then return false, "Chat is locked by the game right now; nothing was posted. Try again in a moment." end
  if not sendChat(line, channel) then return false, "The game did not accept the message; nothing was posted." end
  return true, line
end

-- Summaries and report ---------------------------------------------------------------------------------------------------
-- Per master looter: items handed out and how many they kept.
function L.LooterSummary(run)
  local by, order = {}, {}
  for _, it in ipairs((run and run.items) or {}) do
    if it.how == "master" and it.ml then
      local s = by[it.ml]
      if not s then s = { name = it.ml, given = 0, kept = 0 }; by[it.ml] = s; order[#order + 1] = s end
      s.given = s.given + 1
      if it.kept then s.kept = s.kept + 1 end
    end
  end
  table.sort(order, function(a, b) if a.given ~= b.given then return a.given > b.given end return a.name < b.name end)
  return order
end

function L.Counts(run)
  local c = { alert = 0, note = 0, changes = 0, items = #((run and run.items) or {}) }
  for _, ch in ipairs((run and run.changes) or {}) do
    if ch.kind == "loot" then
      c.changes = c.changes + 1
      if ch.severity == "alert" then c.alert = c.alert + 1 elseif ch.severity == "note" then c.note = c.note + 1 end
    end
  end
  return c
end

local HOW = { roll = "won the roll", master = "given by the master looter", free = "free for all", loot = "looted" }

function L.ChangeLine(c)
  if c.kind == "leader" then
    return string.format("%s  Leader changed from %s to %s%s.", clock(c.t), c.from or "?", c.to or "?", c.combat and " (in combat)" or "")
  elseif c.kind == "pledge" then
    return string.format("%s  %s pledged: %s.", clock(c.t), c.by or "?", L.Describe(c.to))
  elseif c.kind == "unpledge" then
    return string.format("%s  %s withdrew the pledge.", clock(c.t), c.by or "?")
  end
  if c.mismatch then return string.format("%s  %s.", clock(c.t), (c.reasons and c.reasons[1]) or "pledge mismatch") end
  local line = string.format("%s  Loot changed: %s -> %s, by %s.", clock(c.t), L.Describe(c.from), c.pending and "hidden until after combat" or L.Describe(c.to), c.by or "?")
  if c.reasons and #c.reasons > 0 then line = line .. " " .. table.concat(c.reasons, "; ") .. "." end
  return line
end

function L.ItemLine(it)
  local line = string.format("%s  %s received %s%s (%s", clock(it.t), it.who or "?", it.link or "?", (it.num and it.num > 1) and ("x" .. it.num) or "", HOW[it.how] or it.how or "?")
  if it.how == "master" then line = line .. (it.kept and ", kept by the looter" or (", looter " .. (it.ml or "?"))) end
  return line .. ")."
end

-- Plain text for a GM ticket or your guild: every change, kill and item in order.
function L.Report(run)
  run = run or session.run or me.runs[1]
  if not run then return "Lootward: no group run recorded yet." end
  local plainLink = function(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")) end
  local out = {}
  out[#out + 1] = string.format("Lootward report - %s, %s %s%s", run.zone or "?", (date and date("%Y-%m-%d", run.start)) or "", clockShort(run.start),
    run.ended and (" to " .. clockShort(run.ended)) or "")
  out[#out + 1] = string.format("Group: %s of %d, leader %s.", run.kind == "RAID" and "raid" or "party", run.size or 0, run.leader or "?")
  out[#out + 1] = "Loot at the start: " .. L.Describe(run.baseline) .. "."
  local events = {}
  for _, c in ipairs(run.changes) do events[#events + 1] = { t = c.t, o = 1, text = L.ChangeLine(c) } end
  for _, k in ipairs(run.kills) do events[#events + 1] = { t = k.t, o = 2, text = string.format("%s  %s killed (loot: %s).", clock(k.t), k.name, L.Describe(k.state)) } end
  for _, it in ipairs(run.items) do events[#events + 1] = { t = it.t, o = 3, text = L.ItemLine(it) } end
  table.sort(events, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.o < b.o end)
  for _, e in ipairs(events) do out[#out + 1] = plainLink(e.text) end
  for _, s in ipairs(L.LooterSummary(run)) do
    out[#out + 1] = string.format("Master looter %s handed out %d item%s and kept %d.", s.name, s.given, s.given == 1 and "" or "s", s.kept)
  end
  if (run.hidden or 0) > 0 then out[#out + 1] = string.format("%d loot line%s hidden by the game during combat.", run.hidden, run.hidden == 1 and " was" or "s were") end
  out[#out + 1] = "Times are your computer's clock. Recorded by Lootward from the game's own loot settings and loot lines."
  return table.concat(out, "\n")
end

-- Join line: only when the new group hands loot to one person or to anyone.
function L.JoinLine(state)
  if L.Paused() or not db.opts.join or not state or inCombat() then return nil end
  if not L.CONTROL[state.method] then return nil end
  if L.IsLeader() then return nil end
  local line = "this group uses " .. L.Describe(state) .. "."
  say(line)
  return line
end

function L.StatusLine()
  if not groupKind() then return "Not in a group." end
  local s, why = L.ReadState()
  local line = (s and L.Describe(s, true) or (why == "secret" and "hidden by the game right now" or "unknown")) .. "."
  if session.pledge then line = line .. " Pledged by " .. (session.pledge.by or "?") .. ": " .. L.Describe(session.pledge) .. "." end
  local run = session.run
  if run then
    local c = L.Counts(run)
    line = line .. string.format(" This run: %d change%s, %d flagged, %d item%s.", c.changes, c.changes == 1 and "" or "s", c.alert, c.items, c.items == 1 and "" or "s")
  end
  return line
end

-- Changes and init ----------------------------------------------------------------------------------------------------
local listeners = {}
function L.OnChange(fn) listeners[#listeners + 1] = fn end
function L.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

local function charKey()
  local name = unitName("player") or "?"
  local ok, realm = safeCall(GetNormalizedRealmName)
  realm = (ok and str(realm)) or ""
  return realm ~= "" and (name .. "-" .. realm) or name
end
L.CharKey = charKey

L.DEFAULTS = { auto = true, sound = true, join = true }

-- Saved entries need a time to be sorted and compared: keep well-formed ones (a fresh table, newest `cap`).
function L.CleanList(list, cap)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, e in ipairs(list) do
    if type(e) == "table" and type(e.t) == "number" and e.t == e.t then out[#out + 1] = e end
  end
  while #out > cap do table.remove(out, 1) end
  return out
end

function L.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= L.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "LOOTWARD" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function L.Init()
  LootwardDB = type(LootwardDB) == "table" and LootwardDB or {}
  db = LootwardDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(L.DEFAULTS) do if db.opts[k] == nil then db.opts[k] = v end end
  LootwardCharDB = type(LootwardCharDB) == "table" and LootwardCharDB or {}
  me = LootwardCharDB
  me.runs = type(me.runs) == "table" and me.runs or {}
  -- drop broken entries from older or damaged files
  for i = #me.runs, 1, -1 do
    local r = me.runs[i]
    if type(r) ~= "table" or type(r.changes) ~= "table" or type(r.items) ~= "table" then table.remove(me.runs, i)
    else
      if type(r.start) ~= "number" then r.start = 0 end
      r.changes = L.CleanList(r.changes, L.MAX_CHANGES)
      r.items = L.CleanList(r.items, L.MAX_ITEMS)
      r.kills = L.CleanList(r.kills, L.MAX_CHANGES)
    end
  end
  while #me.runs > L.MAX_RUNS do table.remove(me.runs) end
  L.db, L.me = db, me
  session.alerts, session.wins = {}, {}
  L.BuildPatterns()
end

function L.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.alerts = {}
    if L.HideAll then L.HideAll() end
    say("paused on this character: nothing shows or plays by itself (changes are still noted quietly). /lw on to resume.")
  else
    say("on.")
    if groupKind() and not L.IsLeader() and not session.pledge then L.Query() end
  end
  L.Changed("paused")
end

-- Slash ------------------------------------------------------------------------------------------------------------------
L.HELP = {
  "/lw - open the log (current loot setup, changes, items)",
  "/lw status - the loot setup right now and this run's count",
  "/lw report - the full report as text to copy (for a GM ticket or your guild)",
  "/lw tell - post a short heads-up about the last flagged change to party/raid (no names)",
  "/lw pledge [off] - leader: pledge the current loot setup to members with Lootward, or withdraw it",
  "/lw auto on|off - the card after a flagged change (off: one chat line instead)",
  "/lw sound on|off - sound with a flagged change   /lw join on|off - a line when a new group uses Master Loot or Free for All",
  "/lw off | on - pause or resume on this character   /lw clear - delete this character's saved runs",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function L.Slash(input)
  if not me then return end
  local cmd, rest = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd, rest = (cmd or ""):lower(), (rest or ""):lower()
  if cmd == "off" or cmd == "pause" then L.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then L.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(L.HELP) do say(l) end
  elseif cmd == "" and L.Paused() then say("paused - /lw on to resume")
  elseif cmd == "" or cmd == "show" or cmd == "log" then
    if L.Toggle then L.Toggle() else say(L.StatusLine()) end
  elseif cmd == "status" then say(L.StatusLine())
  elseif cmd == "report" then
    if L.ShowReport then L.ShowReport() else say(L.Report()) end
  elseif cmd == "tell" then
    if L.Paused() then say("paused - /lw on to resume"); return end
    local ok, msg = L.Tell()
    if not ok then say(msg) end
  elseif cmd == "pledge" then
    if L.Paused() then say("paused - /lw on to resume"); return end
    local ok, msg = L.Pledge(rest ~= "off")
    if ok then
      say(rest == "off" and "Pledge withdrawn." or ("Pledged: " .. L.Describe(session.pledge) .. ". Members with Lootward are told if it changes."))
    else say(msg) end
  elseif cmd == "auto" or cmd == "sound" or cmd == "join" then
    db.opts[cmd] = onOff(rest, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  elseif cmd == "clear" then
    local n = #me.runs
    for i = #me.runs, 1, -1 do if me.runs[i] ~= session.run then table.remove(me.runs, i) end end
    say(string.format("deleted %d saved run%s.", n - #me.runs, (n - #me.runs) == 1 and "" or "s"))
    L.Changed("clear")
  else
    for _, l in ipairs(L.HELP) do say(l) end
  end
end

-- Event frame -------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
L.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "PARTY_LEADER_CHANGED",
  "PARTY_LOOT_METHOD_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "ENCOUNTER_START", "ENCOUNTER_END",
  "BOSS_KILL", "CHAT_MSG_LOOT", "CHAT_MSG_ADDON" }) do
  f:RegisterEvent(e)
end

function L.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Lootward" then return end
    L.Init()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, L.PREFIX) end
    -- /lootward always; the short /lw only when nothing else uses it
    SLASH_LOOTWARD1 = "/lootward"
    if L.SlashFree("/lw") then SLASH_LOOTWARD2 = "/lw" else SLASH_LOOTWARD2 = nil end
    SlashCmdList.LOOTWARD = L.Slash
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
    L.ScanRoster()
    session.grouped = groupKind() and true or false
    if not session.run then L.Resume() end
    if session.run then
      local zone, inside = zoneName()
      if inside and not session.run.inside then session.run.zone, session.run.inside = zone, true end
      local s = L.ReadState()
      if s and not L.SameState(session.state, s) then L.RecordChange(s) end
    elseif groupKind() then
      L.StartRun(L.ReadState())
    end
    L.Changed("world")
  elseif event == "GROUP_ROSTER_UPDATE" then L.OnRoster()
  elseif event == "PARTY_LEADER_CHANGED" then L.OnLeaderChanged()
  elseif event == "PARTY_LOOT_METHOD_CHANGED" then L.OnLootMethodChanged(); L.Changed("loot")
  elseif event == "PLAYER_REGEN_DISABLED" then L.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then L.OnCombat(false); L.Changed("combat")
  elseif event == "ENCOUNTER_START" then L.OnEncounterStart(...)
  elseif event == "ENCOUNTER_END" then L.OnEncounterEnd(...)
  elseif event == "BOSS_KILL" then L.OnBossKill(...)
  elseif event == "CHAT_MSG_LOOT" then L.OnLoot((...))
  elseif event == "CHAT_MSG_ADDON" then L.OnAddonMessage(...)
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(L.OnEvent, ...)
  if not ok and L.debug then say("error: " .. tostring(err)) end
end)
