-- Trainward: see mob trains coming before they turn on you.
-- On Forever, creatures chasing another player can turn on you when they pass, lose their runner (Feign Death,
-- Vanish, a bubble) or leash back ("drive-by aggro", "social aggro"). You can see a train coming on the nameplates,
-- if you look. Trainward looks for you, out of combat only:
-- * Train alert: a small card when hostile creatures in combat chase a player outside your group: how many, who
--   they chase, whether they are close, tagged by someone else (no XP or loot for you), or lost their runner.
-- * Incident log: when a fight starts within a few seconds of a train passing, Trainward writes down when, where,
--   who was chased, which creatures, whether any of them targeted you first (evidence) or it may be a coincidence,
--   and whether you died. /trains report gives copyable text for a ticket.
-- * Player tooltips: "chased by 3 trains near you (2 just before a fight of yours; may be a coincidence)".
-- Read-only: nameplates and units out of combat. No chat or addon messages, no combat log, nothing in combat.
Trainward = {}
local W = Trainward
W.VERSION = "0.1.0"
W.MAX_LOG = 200          -- incidents kept
W.MAX_RUNNERS = 300      -- players remembered
W.MAX_TRAINS = 3         -- trains kept per incident
W.MAX_MOBNAMES = 6       -- creature names kept per train
W.MAX_GUIDS = 40         -- creatures remembered per live train
W.MAX_PLATES = 40        -- nameplates read per scan
W.MAX_STR = 80           -- longest saved string (bytes)
W.GRACE = 3              -- seconds a train stays "in view" after its last sighting (a nameplate can flicker)
W.LINK = 10              -- seconds after a train during which a new fight is linked to it
W.TICK = 0.5             -- re-read interval while a train is around
W.SETTLE = 0.2           -- delay after a nameplate event before reading
W.DEATH_WINDOW = 5       -- seconds after a fight in which a death still belongs to its incident
W.SOUND_GAP = 4          -- seconds between two alert sounds
W.DEDUPE = 300           -- seconds in which one runner counts once (sightings and fights apart)
W.DEFAULT_SIZE = 4       -- creatures after one player that make a train (3 is often just a pull)
W.SIZE_MIN, W.SIZE_MAX = 2, 8

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
-- true / false, or nil when unknown (secret, error or an odd value)
local function bool(v)
  if isSecret(v) then return nil end
  if v == true or v == 1 then return true end
  if v == false or v == 0 or v == nil then return false end
  return nil
end
W.isSecret, W.str, W.num, W.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
-- a call that also says whether it worked: ok, first result
local function try(f, ...)
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f, ...)
  return ok, v
end
W.call = call
-- a yes/no read: nil when the call failed or the answer is hidden (unknown is never "no")
local function ask(f, ...)
  local ok, v = try(f, ...)
  if not ok then return nil end
  return bool(v)
end
W.ask = ask

local db, me
local session = { combat = false, trains = {}, plates = {}, token = 0, pending = false, incident = nil, last = nil,
  dismissed = {}, lastSound = -100, alertShown = false, zoneOK = true, partial = false, scans = 0 }
W.session = session

local function clockNow() return (GetTime and num(call(GetTime))) or 0 end
local function now() return (time and num(call(time))) or 0 end
W.clockNow, W.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd08040Trainward:|r " .. msg) end end
W.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
W.plural = plural

function W.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and call(InCombatLockdown) == true or false
end
W.InCombat = inCombat

-- Text ---------------------------------------------------------------------------------------------------------------------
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
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
W.trim = trim
local function clean(s, n)
  s = str(s)
  if not s then return nil end
  s = trim(s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", ""))
  if s == "" then return nil end
  return W.Cut(s, n or W.MAX_STR)
end
W.Clean = clean

function W.MyRealm()
  local r = str(call(rawget(_G, "GetNormalizedRealmName")))
  if not r then
    r = str(call(rawget(_G, "GetRealmName")))
    if r then r = r:gsub("[%s%-]", "") end
  end
  return r
end

-- "Ann-Grimspire" on your own realm is "Ann"; another realm keeps its suffix. Returns display name and lower-case key.
function W.NameKey(name, realm)
  name = str(name)
  if not name then return nil end
  name = trim(name)
  local base, r = name:match("^([^%-]*)%-(.*)$")
  if not base then base = name; r = str(realm) end
  base = trim(base)
  if base == "" then return nil end
  local mine = W.MyRealm()
  r = r and trim(r):gsub("[%s%-]", "") or nil
  if r == "" then r = nil end
  local display = base
  if r and not (mine and r:lower() == mine:lower()) then display = base .. "-" .. r end
  display = W.Cut(display, W.MAX_STR)
  return display, display:lower()
end

function W.Ago(sec)
  sec = num(sec)
  if not sec or sec < 0 then return "just now" end
  if sec < 60 then return "just now" end
  if sec < 3600 then return plural(math.floor(sec / 60), "min") .. " ago" end
  if sec < 86400 then return plural(math.floor(sec / 3600), "hour") .. " ago" end
  return plural(math.floor(sec / 86400), "day") .. " ago"
end

function W.Date(at)
  at = num(at)
  if not at or at <= 0 then return "unknown time" end
  local d = rawget(_G, "date")
  local s = d and str(call(d, "%Y-%m-%d %H:%M", at))
  return s or ("time " .. math.floor(at))
end

-- Where am I --------------------------------------------------------------------------------------------------------------
function W.InstanceKind()
  local ok, inside, kind = pcall(rawget(_G, "IsInInstance") or function() return false, "none" end)
  if not ok or isSecret(inside) then return nil end
  if inside ~= true and inside ~= 1 then return "none" end
  return str(kind) or "party"
end

-- Is the watch allowed here? Battlegrounds and arenas never; dungeons and raids only with /trains instance on.
function W.ZoneAllowed()
  local kind = W.InstanceKind()
  if kind == nil then return true end
  if kind == "pvp" or kind == "arena" then return false end
  if kind == "none" then return true end
  return db ~= nil and db.opts.instance == true
end

function W.Active()
  return me ~= nil and not W.Paused() and not inCombat() and session.zoneOK
end

function W.NameplatesOn()
  local C = rawget(_G, "C_CVar")
  local v
  if C and C.GetCVarBool then v = call(C.GetCVarBool, "nameplateShowEnemies")
  elseif rawget(_G, "GetCVarBool") then v = call(rawget(_G, "GetCVarBool"), "nameplateShowEnemies") end
  return bool(v)   -- nil: unknown
end

function W.Position()
  local M = rawget(_G, "C_Map")
  if M and M.GetBestMapForUnit and M.GetPlayerMapPosition then
    local map = num(call(M.GetBestMapForUnit, "player"))
    if map then
      local pos = call(M.GetPlayerMapPosition, map, "player")
      if type(pos) == "table" and type(pos.GetXY) == "function" then
        local ok, x, y = pcall(pos.GetXY, pos)
        x, y = ok and num(x), ok and num(y)
        if x and y and (x > 0 or y > 0) then return math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10 end
      end
    end
  end
  local g = rawget(_G, "GetPlayerMapPosition")
  if g then
    local ok, x, y = pcall(g, "player")
    x, y = ok and num(x), ok and num(y)
    if x and y and (x > 0 or y > 0) then return math.floor(x * 1000 + 0.5) / 10, math.floor(y * 1000 + 0.5) / 10 end
  end
end

function W.Place()
  local zone = clean(call(rawget(_G, "GetRealZoneText"))) or clean(call(rawget(_G, "GetZoneText")))
  local sub = clean(call(rawget(_G, "GetSubZoneText")))
  if sub == zone then sub = nil end
  local x, y = W.Position()
  return zone, sub, x, y
end

-- Reading one nameplate ---------------------------------------------------------------------------------------------------
local SOME = "a creature"
W.SOME = SOME

-- Is this pet, totem or guardian yours or a group member's? true / false, nil when unknown. Read once per scan per
-- creature: only units that are player-controlled but not players get here.
function W.OwnedByGroup(t)
  local own = rawget(_G, "UnitIsOwnerOrControllerOfUnit")
  if type(own) ~= "function" then return false end
  local guid = str(call(UnitGUID, t))
  local cache = session.ownCache
  if guid and cache and cache[guid] ~= nil then return cache[guid] end
  local units = { "player" }
  if ask(rawget(_G, "IsInRaid")) == true then
    for i = 1, 40 do units[#units + 1] = "raid" .. i end
  else
    for i = 1, 4 do units[#units + 1] = "party" .. i end
  end
  local res = false
  for _, g in ipairs(units) do
    if g == "player" or ask(UnitExists, g) ~= false then
      local v = ask(own, g, t)
      if v == nil then res = nil; break end
      if v then res = true; break end
    end
  end
  if guid and cache and res ~= nil then cache[guid] = res end
  return res
end

-- The player (or pet) a creature chases: info table, "ours" (you, your pet, your group), "npc", or nil when unreadable.
function W.ReadRunner(t)
  local ok, isMe = try(UnitIsUnit, t, "player")
  if not ok or isSecret(isMe) then return nil end
  if isMe then return "me" end
  local okp, isPet = try(UnitIsUnit, t, "pet")
  if okp and not isSecret(isPet) and isPet then return "ours" end
  for i = 1, 4 do
    local okq, pp = try(UnitIsUnit, t, "partypet" .. i)
    if okq and not isSecret(pp) and pp then return "ours" end
  end
  local partyFn = rawget(_G, "UnitInParty")
  local inParty = partyFn and ask(partyFn, t)
  if partyFn and inParty == nil then return nil end   -- unknown: maybe one of yours
  local inRaid = call(rawget(_G, "UnitInRaid"), t)
  if inParty == true or (num(inRaid) ~= nil) then return "ours" end
  local player = ask(UnitIsPlayer, t)
  if player == nil then return nil end
  local pet = false
  if not player then
    local ctl = ask(rawget(_G, "UnitPlayerControlled"), t)
    if ctl == nil then return nil end
    if not ctl then return "npc" end      -- an escort, a guard or another creature: not a train
    local owned = W.OwnedByGroup(t)       -- your totem or guardian, a raid member's pet: not a train
    if owned == nil then return nil end
    if owned then return "ours" end
    pet = true
  end
  local name, realm = call(UnitName, t)
  local guid = str(call(UnitGUID, t))
  local display, key = W.NameKey(name, realm)
  if not key and not guid then return nil end
  local info = { pet = pet, name = display, guid = guid }
  info.key = guid and ("g:" .. guid) or ("n:" .. key)
  if not pet then
    local cls = clean((call(rawget(_G, "UnitClass"), t)), 24)
    info.class = cls
    local lvl = num(call(rawget(_G, "UnitLevel"), t))
    if lvl and lvl > 0 then info.level = math.floor(lvl) end
    info.faction = clean((call(rawget(_G, "UnitFactionGroup"), t)), 24)
  end
  return info
end

-- One nameplate unit -> record, "skip", or nil when a read failed (the scan is then partial).
-- record: { kind = "train"|"loose"|"me", guid, name, tapped, close, runner }
function W.ReadMob(u)
  if type(u) ~= "string" then return "skip" end
  local exists = ask(UnitExists, u)
  if exists == nil then return nil end
  if not exists then return "skip" end
  local player = ask(UnitIsPlayer, u)
  if player == nil then return nil end
  if player then return "skip" end
  local ctl = ask(rawget(_G, "UnitPlayerControlled"), u)
  if ctl == nil then return nil end
  if ctl then return "skip" end                     -- someone's pet or totem
  local attack = ask(UnitCanAttack, "player", u)
  if attack == nil then return nil end
  if not attack then return "skip" end
  local dead = ask(rawget(_G, "UnitIsDeadOrGhost") or rawget(_G, "UnitIsDead"), u)
  if dead == nil then return nil end
  if dead then return "skip" end
  local fighting = ask(rawget(_G, "UnitAffectingCombat"), u)
  if fighting == nil then return nil end
  if not fighting then return "skip" end
  local rec = { guid = str(call(UnitGUID, u)), name = clean((call(UnitName, u)), 48) or SOME }
  rec.tapped = bool(call(rawget(_G, "UnitIsTapDenied"), u)) == true
  local close = rawget(_G, "CheckInteractDistance") and bool(call(CheckInteractDistance, u, 4))
  rec.close = close == true
  local t = u .. "target"
  local has = ask(UnitExists, t)
  if has == nil then return nil end
  if not has then rec.kind = "loose"; return rec end
  local runner = W.ReadRunner(t)
  if runner == nil then return nil end
  if runner == "me" then rec.kind = "me"; return rec end
  if runner == "ours" or runner == "npc" then return "skip" end
  rec.kind = "train"; rec.runner = runner
  return rec
end

function W.PlateUnits()
  local out, seen = {}, {}
  local N = rawget(_G, "C_NamePlate")
  if N and N.GetNamePlates then
    local list = call(N.GetNamePlates)
    if type(list) == "table" then
      for _, p in ipairs(list) do
        local tok = type(p) == "table" and (str(p.namePlateUnitToken) or (type(p.UnitFrame) == "table" and str(p.UnitFrame.unit)))
        if tok and not seen[tok] then seen[tok] = true; out[#out + 1] = tok end
        if #out >= W.MAX_PLATES then break end
      end
      return out
    end
  end
  for tok in pairs(session.plates) do
    if #out >= W.MAX_PLATES then break end
    out[#out + 1] = tok
  end
  table.sort(out)
  return out
end

-- Trains ----------------------------------------------------------------------------------------------------------------
-- session.trains[key] = { key, info, first, last, cur, size, guids = { [guid] = name }, names = { name = count },
--   tapped, close, dropped, onMe = { [guid] = true }, qualified, counted, sounded, soundedDrop }
local function trainFor(info, t)
  local tr = session.trains[info.key]
  if not tr then
    tr = { key = info.key, info = info, first = t, last = t, cur = 0, size = 0, guids = {}, nguids = 0, names = {},
      onMe = {}, tapped = false, close = false, dropped = false }
    session.trains[info.key] = tr
  else
    -- a name read later fills in what was unknown
    for k, v in pairs(info) do if v ~= nil then tr.info[k] = v end end
  end
  return tr
end

function W.MinSize() return (db and db.opts.size) or W.DEFAULT_SIZE end

-- Applies one scan's records. complete = every read worked; only then may trains that were not seen fade out.
function W.Apply(records, complete, t)
  t = t or clockNow()
  local seen = {}
  local byGuid = {}
  for _, tr in pairs(session.trains) do for g in pairs(tr.guids) do byGuid[g] = tr end end
  local loose, onMe = {}, {}
  for _, r in ipairs(records) do
    if r.kind == "train" then
      local tr = trainFor(r.runner, t)
      if not seen[tr.key] then
        seen[tr.key] = true
        tr.cur = 0; tr.closeNow = false; tr.tappedNow = false; tr.namesNow = {}
      end
      tr.cur = tr.cur + 1
      tr.last = t
      if r.close then tr.closeNow = true end
      if r.tapped then tr.tappedNow = true end
      tr.namesNow[r.name] = (tr.namesNow[r.name] or 0) + 1
      if r.guid and not tr.guids[r.guid] and tr.nguids < W.MAX_GUIDS then tr.guids[r.guid] = r.name; tr.nguids = tr.nguids + 1 end
      if tr.dropped then tr.dropped = false end   -- it has its runner again
    elseif r.kind == "loose" then loose[#loose + 1] = r
    elseif r.kind == "me" then onMe[#onMe + 1] = r end
  end
  for key, tr in pairs(session.trains) do
    if seen[key] then
      if tr.cur > tr.size then tr.size = tr.cur; tr.names = tr.namesNow end
      tr.close = tr.closeNow
      if tr.closeNow then tr.near = true end   -- it came within reach of you at least once
      tr.tapped = tr.tapped or tr.tappedNow
      if tr.cur >= W.MinSize() and not tr.qualified then tr.qualified = true end
    end
  end
  -- creatures of a train with no target any more: the train lost its runner
  local looseBy = {}
  for _, r in ipairs(loose) do
    local tr = r.guid and byGuid[r.guid]
    if tr and not seen[tr.key] then
      local e = looseBy[tr.key] or { tr = tr, n = 0, close = false }
      looseBy[tr.key] = e
      e.n = e.n + 1
      if r.close then e.close = true end
    end
  end
  for key, e in pairs(looseBy) do
    local tr = e.tr
    tr.dropped = true; tr.loose = e.n; tr.close = e.close; tr.last = t; tr.cur = 0
    if e.close then tr.near = true end
    seen[key] = "loose"
  end
  -- creatures of a train that now target you: evidence that the train turned on you
  for _, r in ipairs(onMe) do
    local tr = r.guid and byGuid[r.guid]
    if tr and t - tr.last <= W.LINK then tr.onMe[r.guid] = true; tr.near = true; tr.last = math.max(tr.last, t - W.GRACE) end
  end
  -- a train counts for its runner only once it came near you (a pull fought far away is not "past you");
  -- CountRunner also folds sightings of the same runner within W.DEDUPE into one
  for _, tr in pairs(session.trains) do
    if tr.qualified and tr.near and not tr.counted then tr.counted = true; W.CountRunner(tr.info, "seen") end
  end
  if complete then
    for key, tr in pairs(session.trains) do
      if not seen[key] then
        tr.cur = 0
        if t - tr.last > W.LINK then session.trains[key] = nil end
      end
    end
  end
  for key in pairs(session.dismissed) do if not session.trains[key] then session.dismissed[key] = nil end end
end

function W.InView(tr, t) return t - tr.last <= W.GRACE end

-- Trains worth an alert now, most urgent first.
function W.Alerts(t)
  t = t or clockNow()
  local out = {}
  for _, tr in pairs(session.trains) do
    if tr.qualified and W.InView(tr, t) and not session.dismissed[tr.key] then out[#out + 1] = tr end
  end
  local function rank(tr)
    local n = 0
    if next(tr.onMe) then n = n + 8 end
    if tr.dropped then n = n + 4 end
    if tr.close then n = n + 2 end
    return n
  end
  table.sort(out, function(a, b)
    local ra, rb = rank(a), rank(b)
    if ra ~= rb then return ra > rb end
    if a.size ~= b.size then return a.size > b.size end
    return a.key < b.key
  end)
  return out
end

local function count(set) local n = 0; for _ in pairs(set) do n = n + 1 end; return n end
W.Count = count

function W.Who(info)
  if not info then return "someone" end
  if info.pet then return (info.name and (info.name .. " (a pet)")) or "a pet" end
  return info.name or "someone"
end

function W.WhoLong(info)
  local who = W.Who(info)
  if info and not info.pet then
    local bits = {}
    if info.class then bits[#bits + 1] = info.class end
    if info.level then bits[#bits + 1] = "level " .. info.level end
    if info.faction then bits[#bits + 1] = info.faction end
    if #bits > 0 then who = who .. " (" .. table.concat(bits, ", ") .. ")" end
  end
  return who
end

-- The alert card's text: one block per train (at most 3).
function W.AlertText(list)
  local out = {}
  for i, tr in ipairs(list) do
    if i > 3 then out[#out + 1] = "+" .. plural(#list - 3, "more train"); break end
    local n = math.max(tr.cur, tr.dropped and (tr.loose or 0) or 0)
    if n == 0 then n = tr.size end
    local head
    if tr.dropped then
      head = plural(n, "creature") .. " lost " .. W.Who(tr.info) .. " and " .. (n == 1 and "is" or "are") .. " looking for someone"
    else
      head = plural(n, "creature") .. " after " .. W.WhoLong(tr.info)
    end
    head = head .. (tr.close and " - close!" or " - in view")
    out[#out + 1] = head
    local hits = count(tr.onMe)
    if hits > 0 then out[#out + 1] = "   " .. plural(hits, "of them targets", "of them target") .. " you." end
    if tr.tapped then out[#out + 1] = "   Tagged by another player: no XP or loot for you." end
  end
  return table.concat(out, "\n")
end

-- Called after every scan out of combat: the alert card and its sound.
function W.UpdateAlert(t)
  t = t or clockNow()
  if not db.opts.alert or W.Paused() or inCombat() then
    if W.HideAlert then W.HideAlert() end
    return
  end
  local list = W.Alerts(t)
  if #list == 0 then
    if W.HideAlert then W.HideAlert() end
    return
  end
  -- the sound only rings for a train that is close, lost its runner or targets you; a far one is shown quietly
  local ring = false
  for _, tr in ipairs(list) do
    tr.shown = true
    if tr.close and not tr.sounded then tr.sounded = true; ring = true end
    if tr.dropped and not tr.soundedDrop then tr.soundedDrop = true; ring = true end
    if next(tr.onMe) and not tr.soundedMe then tr.soundedMe = true; ring = true end
  end
  if ring and db.opts.sound and t - session.lastSound >= W.SOUND_GAP then
    session.lastSound = t
    local kit = rawget(_G, "SOUNDKIT")
    local id = (type(kit) == "table" and num(kit.RAID_WARNING)) or 8959
    call(rawget(_G, "PlaySound"), id, "Master")
  end
  if W.ShowAlert then W.ShowAlert(list) end
end

-- Scanning --------------------------------------------------------------------------------------------------------------
function W.Scan()
  if not W.Active() then return false end
  local t = clockNow()
  local records, complete = {}, true
  session.ownCache = {}
  for _, u in ipairs(W.PlateUnits()) do
    local r = W.ReadMob(u)
    if r == nil then complete = false
    elseif r ~= "skip" then records[#records + 1] = r end
  end
  session.partial = not complete
  session.scans = session.scans + 1
  session.lastScan = t
  W.Apply(records, complete, t)
  W.UpdateAlert(t)
  return true
end

-- One read soon. While a train is around the read repeats; with nothing in combat around no timer runs.
function W.Request(delay)
  if not W.Active() or session.pending then return end
  session.pending = true
  session.token = session.token + 1
  local tok = session.token
  -- never more than one read per TICK, however many nameplate events arrive
  local d = delay or W.SETTLE
  local gap = (session.lastScan or -100) + W.TICK - clockNow()
  if gap > d then d = gap end
  after(d, function()
    if tok ~= session.token then return end
    session.pending = false
    if not W.Scan() then return end
    if next(session.trains) then W.Request(W.TICK) end
  end)
end

function W.Stop()
  session.token = session.token + 1   -- a timer still waiting does nothing
  session.pending = false
end

function W.ResetTrains()
  W.Stop()
  session.trains = {}
  session.dismissed = {}
  if W.HideAlert then W.HideAlert() end
end

-- Evidence: a creature of a train that targets you. Read on UNIT_TARGET, also in combat, but only while a train is
-- remembered; one unit, guarded.
-- Out of combat only: in a fight a creature may target you because you hit it, which is no evidence of a train.
function W.CheckTarget(u)
  if not next(session.trains) or W.Paused() or inCombat() then return end
  if type(u) ~= "string" or isSecret(u) or u:sub(1, 9) ~= "nameplate" then return end
  local guid = str(call(UnitGUID, u))
  if not guid then return end
  local t = clockNow()
  for _, tr in pairs(session.trains) do
    if tr.guids[guid] and t - tr.last <= W.LINK then
      local ok, onMe = try(UnitIsUnit, u .. "target", "player")
      if ok and not isSecret(onMe) and onMe then
        tr.onMe[guid] = true
        tr.near = true
      end
      return
    end
  end
end

-- Runners ----------------------------------------------------------------------------------------------------------------
function W.RunnerKey(info)
  if not info then return nil end
  if info.pet then return nil end                -- a pet's owner is unknown: pets are not kept
  local _, key = W.NameKey(info.name)
  return key
end

function W.CountRunner(info, what)
  local key = W.RunnerKey(info)
  if not key then return end
  local r = db.runners[key]
  if not r then
    r = { name = info.name, seen = 0, fights = 0, first = now() }
    db.runners[key] = r
  end
  if info.class then r.class = info.class end
  if info.faction then r.faction = info.faction end
  local at = now()
  r.last = at
  -- the same runner within W.DEDUPE seconds is the same train (a re-sighting, a second train key, a reload)
  local field = what == "seen" and "seenAt" or "fightAt"
  local prev = num(r[field])
  if prev and at - prev >= 0 and at - prev < W.DEDUPE then return end
  r[field] = at
  if what == "seen" then r.seen = (r.seen or 0) + 1 else r.fights = (r.fights or 0) + 1 end
  W.PruneRunners()
end

function W.PruneRunners()
  local n, oldest, oldKey = 0, math.huge, nil
  for k, r in pairs(db.runners) do
    n = n + 1
    local l = num(r.last) or 0
    if l < oldest then oldest, oldKey = l, k end
  end
  if n > W.MAX_RUNNERS and oldKey then db.runners[oldKey] = nil; return W.PruneRunners() end
end

function W.RunnerLine(key)
  local r = key and db.runners[key]
  if not r or (r.seen or 0) == 0 and (r.fights or 0) == 0 then return nil end
  -- a small train that turned on you is logged without having been counted as seen
  -- Neutral: what the nameplates showed, not who caused it.
  local s = "chased by " .. plural(math.max(r.seen or 0, r.fights or 0), "train") .. " near you"
  if (r.fights or 0) > 0 then s = s .. " (" .. r.fights .. " just before a fight of yours; may be a coincidence)" end
  return s .. ", last " .. W.Ago(now() - (r.last or 0))
end

-- Incidents --------------------------------------------------------------------------------------------------------------
-- A fight that starts while a train is in view or a few seconds after: snapshot it (the trains were read out of combat).
function W.OnFightStart()
  if W.Paused() or not db then return end
  local t = clockNow()
  local list = {}
  for _, tr in pairs(session.trains) do
    local hits = count(tr.onMe)
    -- a train that made the size and came near you, or any creature of one that targeted you; small fights of
    -- others and big pulls fought out of your reach are not logged
    if t - tr.last <= W.LINK and (hits > 0 or (tr.qualified and tr.near)) then list[#list + 1] = tr end
  end
  if #list == 0 then return end
  table.sort(list, function(a, b)
    local ha, hb = count(a.onMe), count(b.onMe)
    if ha ~= hb then return ha > hb end
    if a.last ~= b.last then return a.last > b.last end
    return a.key < b.key
  end)
  local zone, sub, x, y = W.Place()
  local inc = { at = now(), start = t, zone = zone, sub = sub, x = x, y = y, trains = {}, alerted = false }
  for i, tr in ipairs(list) do
    if i > W.MAX_TRAINS then break end
    local names = {}
    for n, c in pairs(tr.names) do names[#names + 1] = { n = n, c = c } end
    table.sort(names, function(a, b) if a.c ~= b.c then return a.c > b.c end return a.n < b.n end)
    local keep = {}
    for j, v in ipairs(names) do if j > W.MAX_MOBNAMES then break end keep[#keep + 1] = { n = v.n, c = v.c } end
    inc.trains[#inc.trains + 1] = { key = tr.key, name = tr.info.name, pet = tr.info.pet or nil, class = tr.info.class,
      level = tr.info.level, faction = tr.info.faction, size = tr.size, mobs = keep, tapped = tr.tapped or nil,
      dropped = tr.dropped or nil, hits = count(tr.onMe), ago = math.max(0, math.floor(t - tr.last + 0.5)),
      runnerKey = W.RunnerKey(tr.info) }
    if tr.shown then inc.alerted = true end
  end
  session.incident = inc
end

function W.OnFightEnd()
  local inc = session.incident
  session.incident = nil
  if not inc or not db then return end
  inc.secs = math.max(0, math.floor(clockNow() - (inc.start or clockNow()) + 0.5))
  inc.start = nil
  for _, e in ipairs(inc.trains) do
    e.key = nil
    if e.runnerKey then W.CountRunner({ name = e.name, class = e.class, faction = e.faction }, "fight") end
  end
  table.insert(db.log, 1, inc)
  while #db.log > W.MAX_LOG do table.remove(db.log) end
  session.last = { entry = inc, until_ = clockNow() + W.DEATH_WINDOW }
  if db.opts.note and not W.Paused() then say(W.NoteLine(inc)) end
  if W.Changed then W.Changed() end
end

-- A death during the fight, or within a few seconds of its end (the order of the two events is not relied on).
function W.OnDeath()
  if session.incident then session.incident.died = true; return end
  local l = session.last
  if l and clockNow() <= l.until_ and not l.entry.died then
    l.entry.died = true
    if W.Changed then W.Changed() end
  end
end

function W.Evidence(e)
  if (e.hits or 0) > 0 then return plural(e.hits, "of its creatures", "of its creatures") .. " targeted you before the fight" end
  return nil
end

function W.NoteLine(inc)
  local e = inc.trains[1]
  if not e then return "a fight was logged. /trains" end
  local whose = (e.pet and W.Who({ pet = true, name = e.name })) or (e.name or "someone")
  local s = "a fight started"
  if (e.ago or 0) <= W.GRACE then s = s .. " while " .. whose .. "'s train of " .. (e.size or 0) .. " was in view"
  else s = s .. " " .. e.ago .. " s after " .. whose .. "'s train of " .. (e.size or 0) .. " passed you" end
  if inc.zone then s = s .. " (" .. inc.zone .. ")" end
  local ev = W.Evidence(e)
  if ev then s = s .. "; " .. ev .. "." else s = s .. "; it may be unrelated." end
  return s .. " Logged: /trains report"
end

function W.MobsText(e)
  local parts = {}
  for _, m in ipairs(e.mobs or {}) do parts[#parts + 1] = (m.c and m.c > 1) and (m.n .. " x" .. m.c) or m.n end
  if #parts == 0 then return "not readable" end
  return table.concat(parts, ", ")
end

function W.PlaceText(inc)
  local s = inc.zone or "unknown zone"
  if inc.sub then s = s .. " - " .. inc.sub end
  if inc.x and inc.y then s = s .. string.format(" (%.1f, %.1f)", inc.x, inc.y) end
  return s
end

-- Plain text for a ticket. Says what nameplates showed, never why it happened.
function W.ReportText(i)
  local inc = db.log[i]
  if not inc then return nil end
  local out = {}
  out[#out + 1] = "Trainward report (incident " .. i .. " of " .. #db.log .. ")"
  out[#out + 1] = "When: " .. W.Date(inc.at)
  out[#out + 1] = "Where: " .. W.PlaceText(inc)
  for j, e in ipairs(inc.trains) do
    local who = e.pet and W.Who({ pet = true, name = e.name }) or W.WhoLong(e)
    local when = (e.ago or 0) <= W.GRACE and "while it was in view" or (e.ago .. " s after it passed")
    out[#out + 1] = (j == 1 and "What: " or "Also: ") .. "a fight started " .. when .. ": " .. plural(e.size or 0, "hostile creature")
      .. " in combat with " .. who .. "."
    out[#out + 1] = "  Creatures: " .. W.MobsText(e) .. (e.tapped and " (tagged by another player)" or "")
    if e.dropped then out[#out + 1] = "  Just before, the creatures had lost their runner (in combat, no target)." end
    local ev = W.Evidence(e)
    out[#out + 1] = "  Evidence: " .. (ev and (ev .. ".") or "none of them was seen targeting you first; this may be a coincidence.")
    local r = e.runnerKey and db.runners[e.runnerKey]
    if r and ((r.seen or 0) > 1 or (r.fights or 0) > 1) then
      out[#out + 1] = "  Seen before: " .. (r.name or e.name or "this player") .. " was " .. W.RunnerLine(e.runnerKey)
        .. (r.first and (" (since " .. W.Date(r.first) .. ")") or "") .. "."
    end
  end
  out[#out + 1] = "Outcome: " .. (inc.died and "you died." or ("you survived; the fight lasted " .. plural(inc.secs or 0, "second") .. "."))
  out[#out + 1] = "Note: Trainward only records what the nameplates showed. It cannot tell who pulled the creatures or why."
  return table.concat(out, "\n")
end

function W.LogLine(i)
  local inc = db.log[i]
  if not inc then return nil end
  local e = inc.trains[1] or {}
  local who = e.pet and W.Who({ pet = true, name = e.name }) or (e.name or "someone")
  local s = i .. ". " .. W.Ago(now() - (inc.at or 0)) .. ", " .. (inc.zone or "?") .. ": " .. who .. ", " .. plural(e.size or 0, "creature")
  if (e.hits or 0) > 0 then s = s .. ", " .. e.hits .. " targeted you" else s = s .. ", maybe unrelated" end
  if inc.died then s = s .. ", you died" end
  return s
end

-- Saved variables -------------------------------------------------------------------------------------------------------
W.DEFAULTS = { alert = true, sound = true, note = true, tooltip = true, instance = false }

local function cleanTrain(e)
  if type(e) ~= "table" then return nil end
  local x = { name = clean(e.name), class = clean(e.class, 24), faction = clean(e.faction, 24), pet = e.pet == true or nil,
    tapped = e.tapped == true or nil, dropped = e.dropped == true or nil }
  local lvl = num(e.level); if lvl and lvl >= 1 and lvl <= 100 then x.level = math.floor(lvl) end
  local size = num(e.size); x.size = size and math.max(0, math.min(99, math.floor(size))) or 0
  local hits = num(e.hits); x.hits = hits and math.max(0, math.min(99, math.floor(hits))) or 0
  local ago = num(e.ago); x.ago = ago and math.max(0, math.min(3600, math.floor(ago))) or 0
  local rk = clean(e.runnerKey); if rk then x.runnerKey = rk:lower() end
  x.mobs = {}
  if type(e.mobs) == "table" then
    for _, m in ipairs(e.mobs) do
      if #x.mobs >= W.MAX_MOBNAMES then break end
      local n = type(m) == "table" and clean(m.n, 48)
      local c = type(m) == "table" and num(m.c)
      if n then x.mobs[#x.mobs + 1] = { n = n, c = c and math.max(1, math.min(99, math.floor(c))) or 1 } end
    end
  end
  return x
end

local function cleanIncident(inc)
  if type(inc) ~= "table" or type(inc.trains) ~= "table" then return nil end
  local at = num(inc.at)
  if not at or at <= 0 then return nil end
  local x = { at = math.floor(at), zone = clean(inc.zone), sub = clean(inc.sub), died = inc.died == true or nil,
    alerted = inc.alerted == true or nil, trains = {} }
  local px, py = num(inc.x), num(inc.y)
  if px and py and px >= 0 and px <= 100 and py >= 0 and py <= 100 then x.x, x.y = px, py end
  local secs = num(inc.secs); x.secs = secs and math.max(0, math.min(86400, math.floor(secs))) or 0
  for _, e in ipairs(inc.trains) do
    if #x.trains >= W.MAX_TRAINS then break end
    local c = cleanTrain(e)
    if c then x.trains[#x.trains + 1] = c end
  end
  if #x.trains == 0 then return nil end
  return x
end
W.CleanIncident = cleanIncident

function W.Sanitize(raw)
  local d = type(raw) == "table" and raw or {}
  local out = { v = 1, opts = {}, log = {}, runners = {} }
  local o = type(d.opts) == "table" and d.opts or {}
  for k, v in pairs(W.DEFAULTS) do
    if type(o[k]) == "boolean" then out.opts[k] = o[k] else out.opts[k] = v end
  end
  local size = num(o.size)
  out.opts.size = size and math.max(W.SIZE_MIN, math.min(W.SIZE_MAX, math.floor(size))) or W.DEFAULT_SIZE
  if type(d.log) == "table" then
    for _, inc in ipairs(d.log) do
      if #out.log >= W.MAX_LOG then break end
      local c = cleanIncident(inc)
      if c then out.log[#out.log + 1] = c end
    end
  end
  if type(d.runners) == "table" then
    local list = {}
    for k, r in pairs(d.runners) do
      local key = type(k) == "string" and clean(k)
      if key and type(r) == "table" then
        local seen, fights = num(r.seen), num(r.fights)
        local x = { name = clean(r.name) or key, class = clean(r.class, 24), faction = clean(r.faction, 24),
          seen = seen and math.max(0, math.min(1e6, math.floor(seen))) or 0,
          fights = fights and math.max(0, math.min(1e6, math.floor(fights))) or 0,
          first = num(r.first), last = num(r.last) or 0, seenAt = num(r.seenAt), fightAt = num(r.fightAt) }
        list[#list + 1] = { k = key:lower(), r = x }
      end
    end
    table.sort(list, function(a, b) if a.r.last ~= b.r.last then return a.r.last > b.r.last end return a.k < b.k end)
    for i, e in ipairs(list) do if i > W.MAX_RUNNERS then break end out.runners[e.k] = e.r end
  end
  return out
end

function W.Init()
  TrainwardDB = W.Sanitize(TrainwardDB)
  db = TrainwardDB
  if type(TrainwardCharDB) ~= "table" then TrainwardCharDB = {} end
  me = TrainwardCharDB
  me.paused = me.paused == true or nil
  for k in pairs(me) do if k ~= "paused" then me[k] = nil end end
  W.db, W.me = db, me
end

-- Tooltip ----------------------------------------------------------------------------------------------------------------
function W.TooltipUnit(tt)
  if not db or not db.opts.tooltip or W.Paused() or inCombat() then return end
  if type(tt) ~= "table" or type(tt.GetUnit) ~= "function" then return end
  local ok, _, unit = pcall(tt.GetUnit, tt)
  unit = ok and str(unit)
  if not unit then return end
  if bool(call(UnitIsPlayer, unit)) ~= true then return end
  local okm, isMe = try(UnitIsUnit, unit, "player")
  if not okm or isSecret(isMe) or isMe then return end
  local name, realm = call(UnitName, unit)
  local _, key = W.NameKey(name, realm)
  local line = W.RunnerLine(key)
  if line and tt.AddLine then tt:AddLine("Trainward: " .. line, 0.95, 0.6, 0.35) end
end

function W.HookTooltip()
  local P = rawget(_G, "TooltipDataProcessor")
  if P and P.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    pcall(P.AddTooltipPostCall, Enum.TooltipDataType.Unit, function(tt)
      if tt == GameTooltip then pcall(W.TooltipUnit, tt) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(tt) pcall(W.TooltipUnit, tt) end)
  end
end

-- State changes ----------------------------------------------------------------------------------------------------------
function W.SetPaused(p)
  me.paused = p and true or nil
  if p then
    W.ResetTrains()
    session.incident = nil
    if W.HideAll then W.HideAll() end
    say("paused on this character: no alerts, log or tooltip lines. /trains on to resume.")
  else
    say("on: watching for trains out of combat.")
    W.Request()
  end
end

function W.OnCombat(on)
  session.combat = on
  if on then
    W.Stop()
    if W.HideAlert then W.HideAlert() end
    if W.HideForCombat then W.HideForCombat() end
    W.OnFightStart()
  else
    W.OnFightEnd()
    W.Request()
  end
end

function W.OnZone()
  session.plates = {}
  W.ResetTrains()
  session.zoneOK = W.ZoneAllowed()
  W.Request()
end

function W.StatusLine()
  local parts = {}
  if W.Paused() then parts[#parts + 1] = "paused on this character" end
  if not session.zoneOK then
    local kind = W.InstanceKind()
    parts[#parts + 1] = (kind == "pvp" or kind == "arena") and "off in battlegrounds and arenas" or "off in dungeons (/trains instance on)"
  end
  local np = W.NameplatesOn()
  if np == false then parts[#parts + 1] = "enemy nameplates are off (press V): Trainward sees trains only on nameplates" end
  local live = 0
  for _, tr in pairs(session.trains) do if tr.qualified and W.InView(tr, clockNow()) then live = live + 1 end end
  parts[#parts + 1] = plural(live, "train") .. " in view"
  if session.partial then parts[#parts + 1] = "some nameplates were not readable" end
  parts[#parts + 1] = plural(#db.log, "incident") .. " logged"
  parts[#parts + 1] = "a train is " .. W.MinSize() .. "+ creatures"
  return table.concat(parts, "; ")
end

-- Slash ------------------------------------------------------------------------------------------------------------------
W.HELP = {
  "/trains - the window: status and logged incidents   /trains status",
  "/trains log - the last 10 incidents in chat   /trains report [n] - copyable text of incident n (1 = latest)",
  "/trains who <name> - how often a train chasing that player came near you   /trains forget <name>",
  "/trains size <2-8> - creatures chasing one player that make a train (now %d)",
  "/trains alert | sound | note | tooltip on|off - the card, its sound, the line after a fight, player tooltips",
  "/trains instance on|off - also watch in dungeons and raids (off: your own pulls are not trains)",
  "/trains test - a sample card   /trains clear - forget the log   /trains off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function W.Sample()
  local info = { key = "sample", name = "Runsalot", class = "Hunter", level = 24, faction = "Horde" }
  local tr = { key = "sample", info = info, cur = 5, size = 5, close = true, tapped = true, dropped = false,
    onMe = {}, names = { ["Defias Trapper"] = 3, ["Defias Smuggler"] = 2 } }
  return { tr }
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
  elseif cmd == "help" or cmd == "?" then
    for _, l in ipairs(W.HELP) do say(l:find("%%d") and l:format(W.MinSize()) or l) end
  elseif cmd == "status" then say(W.StatusLine() .. ".")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    if W.Toggle then W.Toggle() else say(W.StatusLine() .. ".") end
  elseif cmd == "log" then
    if #db.log == 0 then say("no incidents logged."); return end
    for i = 1, math.min(10, #db.log) do say(W.LogLine(i)) end
    if #db.log > 10 then say("...and " .. plural(#db.log - 10, "older incident") .. ". /trains report <n>") end
  elseif cmd == "report" then
    if inCombat() then say("after combat."); return end
    local i = tonumber(arg) or 1
    i = math.floor(i)
    if #db.log == 0 then say("no incidents logged."); return end
    if i < 1 or i > #db.log then say("there " .. (#db.log == 1 and "is 1 incident" or ("are " .. #db.log .. " incidents")) .. ": /trains report 1-" .. #db.log); return end
    local text = W.ReportText(i)
    if W.ShowReport then W.ShowReport(text) else for line in text:gmatch("[^\n]+") do say(line) end end
  elseif cmd == "who" then
    local display, key = W.NameKey(arg)
    if not display then say("usage: /trains who <name>"); return end
    local line = W.RunnerLine(key)
    say(line and (display .. ": " .. line .. ".") or ("nothing remembered about " .. display .. "."))
  elseif cmd == "forget" then
    local display, key = W.NameKey(arg)
    if not display then say("usage: /trains forget <name>"); return end
    say(db.runners[key] and ("forgot " .. display .. ".") or ("nothing remembered about " .. display .. "."))
    db.runners[key] = nil
  elseif cmd == "clear" then
    if larg == "confirm" or session.clearAsk and clockNow() - session.clearAsk <= 10 then
      session.clearAsk = nil
      db.log, db.runners = {}, {}
      say("log and players forgotten.")
      if W.Changed then W.Changed() end
    else
      session.clearAsk = clockNow()
      say("this forgets " .. plural(#db.log, "incident") .. " and every player. Type /trains clear again within 10 s to confirm.")
    end
  elseif cmd == "size" then
    local n = tonumber(arg)
    if not n then say("a train is " .. W.MinSize() .. "+ creatures chasing one player. /trains size <2-8>"); return end
    db.opts.size = math.max(W.SIZE_MIN, math.min(W.SIZE_MAX, math.floor(n)))
    say("a train is now " .. db.opts.size .. "+ creatures chasing one player.")
  elseif cmd == "test" then
    if inCombat() then say("after combat."); return end
    if W.ShowAlert then W.ShowAlert(W.Sample(), true) else say(W.AlertText(W.Sample())) end
  elseif W.DEFAULTS[cmd] ~= nil then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "alert" and not db.opts.alert and W.HideAlert then W.HideAlert() end
    if cmd == "instance" then W.OnZone() end
  else
    for _, l in ipairs(W.HELP) do say(l:find("%%d") and l:format(W.MinSize()) or l) end
  end
end

-- /trains is claimed only at login and only if no other addon uses it; /trainward always.
function W.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "TRAINWARD" then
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
  SLASH_TRAINWARD1 = "/trainward"
  if claim and SLASH_TRAINWARD2 == nil and not W.SlashTaken("/trains") then SLASH_TRAINWARD2 = "/trains" end
  SlashCmdList.TRAINWARD = W.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
W.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD", "NAME_PLATE_UNIT_ADDED", "NAME_PLATE_UNIT_REMOVED",
  "UNIT_FLAGS", "UNIT_TARGET" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local function plateToken(u)
  return type(u) == "string" and not isSecret(u) and u:sub(1, 9) == "nameplate" and #u <= 12
end

function W.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Trainward" then return end
    W.Init()
    W.RegisterSlash(false)
    W.HookTooltip()
    if W.InitUI then W.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and call(InCombatLockdown) == true or false
    W.RegisterSlash(true)
    session.zoneOK = W.ZoneAllowed()
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then W.OnZone()
  elseif event == "PLAYER_REGEN_DISABLED" then W.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then W.OnCombat(false)
  elseif event == "PLAYER_DEAD" then if not W.Paused() then W.OnDeath() end
  elseif event == "NAME_PLATE_UNIT_ADDED" then
    local u = ...
    if plateToken(u) then session.plates[u] = true; W.Request() end
  elseif event == "NAME_PLATE_UNIT_REMOVED" then
    local u = ...
    if plateToken(u) then session.plates[u] = nil; if next(session.trains) then W.Request() end end
  elseif event == "UNIT_TARGET" then
    local u = ...
    if plateToken(u) then
      W.CheckTarget(u)
      W.Request()
    end
  elseif event == "UNIT_FLAGS" then
    local u = ...
    if plateToken(u) then W.Request() end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(W.OnEvent, ...)
  if not ok and W.debug then say("error: " .. tostring(err)) end
end)
