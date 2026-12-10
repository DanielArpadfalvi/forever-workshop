-- Attendwise: raid attendance for Forever guilds.
-- Records the raid roster every few minutes and at every boss kill while you are in a raid instance, keeps the
-- bench, and turns the nights into attendance per player: attended, late, left early, bosses seen, % over weeks.
-- Sends nothing to chat except answers to "bench" whispers while you record.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

-- The Forever client hides some values from addons during combat ("secret" values): they cannot be
-- compared, joined or used in arithmetic. Events carrying one are skipped instead of raising errors.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local A = _G.Attendwise
A.VERSION = "0.1.6"

local db
local state = { current = nil, outsideSince = nil, gen = 0, lastBoss = {} }
A.state = state

local function stamp() return time() end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffb0a0f0Attendwise:|r " .. msg) end
A.say = say
-- Paused on this character (/attend off): no automatic start, no chat lines of its own, no whisper answers.
-- A recording you start by hand (or one already running) goes on quietly.
function A.IsPaused() return AttendwiseCharDB and AttendwiseCharDB.paused == true end
-- Lines Attendwise prints on its own (not answers to a command): off while paused or with /attend quiet.
local function note(msg) if not A.IsPaused() and not (db and db.opts.quiet) then say(msg) end end
local function shortName(n) if not n then return nil end if Ambiguate then return Ambiguate(n, "none") end return (n:gsub("%-.*$", "")) end
A.shortName = shortName

-- Where we are ------------------------------------------------------------------------------------------------------
function A.InRaidGroup() return IsInRaid and IsInRaid() or false end

function A.RaidZone()
  local inInstance, kind = IsInInstance()
  if not inInstance or kind ~= "raid" then return nil end
  local name = GetInstanceInfo()
  return name
end

function A.ShortRaid(zone) return A.RAIDS[zone or ""] or zone end

-- { {name, class, zone, online} }
function A.Roster()
  local out = {}
  if not A.InRaidGroup() then return out end
  for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
    local name, _, _, _, _, class, zone, online = GetRaidRosterInfo(i)
    if name and not isSecret(name) then out[#out + 1] = { name = shortName(name), class = class, zone = (not isSecret(zone)) and zone or nil, online = online and true or false } end
  end
  return out
end

-- Records ----------------------------------------------------------------------------------------------------------------
function A.Current() return state.current end

local function newRecord(zone, label, manual)
  db.seq = (db.seq or 0) + 1
  return { id = db.seq, zone = zone, name = label or A.ShortRaid(zone) or "Raid", started = stamp(), snaps = 0,
    members = {}, bench = {}, bosses = {}, manual = manual or false, recorder = UnitName("player") }
end

function A.Start(label, manual)
  if state.current then return nil, "running" end
  local zone = A.RaidZone()
  local rec = newRecord(zone, label, manual)
  db.raids[#db.raids + 1] = rec
  while #db.raids > A.MAX_RAIDS do table.remove(db.raids, 1) end
  state.current = rec
  state.outsideSince = nil
  A.Snapshot("start")
  A.Schedule()
  A.Changed("start")
  return rec
end

function A.End()
  local rec = state.current
  if not rec then return nil end
  if state.outsideSince then
    -- The night ended when the raid left the instance; the walk out does not count.
    rec.ended = state.outsideSince
  else
    A.Snapshot("end")
    rec.ended = stamp()
  end
  state.current = nil
  state.outsideSince = nil
  state.gen = state.gen + 1
  if rec.snaps <= 1 and next(rec.bench) == nil and #rec.bosses == 0 and not rec.manual then
    -- A wipe of the record itself: a few seconds inside and out again is not a raid night.
    for i = #db.raids, 1, -1 do if db.raids[i] == rec then table.remove(db.raids, i) end end
    A.Changed("end")
    return rec, "dropped"
  end
  A.Changed("end")
  return rec
end

function A.Snapshot(reason)
  local rec = state.current
  if not rec then return false end
  local roster = A.Roster()
  if #roster == 0 and reason ~= "end" then
    -- Solo or a party: count the snapshot only for the recorder.
    roster = { { name = shortName(UnitName("player")), class = select(2, UnitClass("player")), zone = rec.zone, online = true } }
  elseif #roster == 0 then
    return false
  end
  local t = stamp()
  rec.snaps = rec.snaps + 1
  rec.last = t
  for _, r in ipairs(roster) do
    local m = rec.members[r.name]
    if not m then
      m = { class = r.class, first = t, last = t, seen = 0, online = 0, inZone = 0 }
      rec.members[r.name] = m
    end
    m.seen = m.seen + 1
    if r.online then
      m.online = m.online + 1
      m.last = t
      if m.firstOnline == nil then m.firstOnline = t end
      if rec.zone and r.zone == rec.zone then m.inZone = m.inZone + 1 end
    end
  end
  for _, b in pairs(rec.bench) do b.snaps = b.snaps + 1 end
  return true
end

-- Boss kills: one entry per boss and night, with who was online in the raid at that moment.
function A.OnBossKill(name)
  local rec = state.current
  if not rec or not name or name == "" then return false end
  for _, b in ipairs(rec.bosses) do if b.name == name then return false end end
  A.Snapshot("boss")
  local present = {}
  for _, r in ipairs(A.Roster()) do if r.online then present[#present + 1] = r.name end end
  for bname in pairs(rec.bench) do present[#present + 1] = bname .. "*" end
  table.sort(present)
  rec.bosses[#rec.bosses + 1] = { name = name, t = stamp(), present = present }
  A.Changed("boss")
  return true
end

-- Bench -----------------------------------------------------------------------------------------------------------------------
function A.Bench(name, reason)
  local rec = state.current
  if not rec then return "norecord" end
  name = shortName(name)
  if not name or name == "" then return "noname" end
  name = name:sub(1, 1):upper() .. name:sub(2)
  if rec.bench[name] then return "already" end
  rec.bench[name] = { added = stamp(), snaps = 0, reason = reason }
  A.Changed("bench")
  return "added"
end

function A.Unbench(name)
  local rec = state.current
  if not rec then return "norecord" end
  name = shortName(name)
  for n in pairs(rec.bench) do
    if n:lower() == (name or ""):lower() then rec.bench[n] = nil; A.Changed("bench"); return "removed" end
  end
  return "notfound"
end

-- Who may put themselves on the bench by whisper: raiders now, anyone seen in an earlier night,
-- and guild members. A stranger's "bench" is ignored.
function A.MayBench(name)
  if not name then return false end
  local low = name:lower()
  for _, r in ipairs(A.Roster()) do if r.name:lower() == low then return true end end
  for _, rec in ipairs(db.raids) do
    for n in pairs(rec.members or {}) do if n:lower() == low then return true end end
    for n in pairs(rec.bench or {}) do if n:lower() == low then return true end end
  end
  if IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
    for i = 1, (GetNumGuildMembers() or 0) do
      local n = GetGuildRosterInfo(i)
      if n and not isSecret(n) and shortName(n):lower() == low then return true end
    end
  end
  return false
end

A.REPLY_GAP = 10

-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
function A.Lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end

function A.OnWhisper(msg, sender)
  local rec = state.current
  if not rec or not db.opts.whisper or A.IsPaused() or type(msg) ~= "string" then return false end
  local word = msg:lower():match("^%s*(%a+)%s*$")
  if word ~= "bench" and word ~= "standby" and word ~= "unbench" then return false end
  local who = shortName(sender)
  if word ~= "unbench" and not A.MayBench(who) then return false end
  local reply
  if word == "unbench" then
    reply = A.Unbench(who) == "removed" and "You are off the bench." or "You were not on the bench."
  else
    local st = A.Bench(who, "whisper")
    reply = st == "already" and ("You are already on the bench for " .. rec.name .. ".")
      or ("You are on the bench for " .. rec.name .. " tonight. Whisper 'unbench' to leave it.")
  end
  -- Reply to the full sender name: a raider from a connected realm needs the realm part.
  -- One reply per player every few seconds, never while chat is locked, and a failed send is not an error.
  local t = GetTime and GetTime() or stamp()
  state.replied = state.replied or {}
  local last = state.replied[who]
  if not (last and t - last < A.REPLY_GAP) and not A.Lockdown() then
    state.replied[who] = t
    local text = ("[Attendwise] " .. reply):gsub("|", "")
    pcall(SendChatMessage, text, "WHISPER", nil, sender)
  end
  return true
end

-- Results ---------------------------------------------------------------------------------------------------------------------
-- One player's night: { status = attended|bench|partial|absent, pct, late, early, minutes, bosses }
function A.Status(rec, name)
  local m, b = rec.members[name], rec.bench[name]
  local out = { pct = 0, late = false, early = false, minutes = 0, bosses = 0 }
  for _, boss in ipairs(rec.bosses) do
    for _, p in ipairs(boss.present) do if p == name or p == name .. "*" then out.bosses = out.bosses + 1; break end end
  end
  if m and rec.snaps > 0 then
    out.pct = math.floor(m.online * 100 / rec.snaps + 0.5)
    out.minutes = math.floor(m.online * db.opts.interval / 60)
    local first = m.firstOnline or m.first
    -- Late needs an arrival: someone who never came online that night is absent, not late.
    out.late = m.online > 0 and first - rec.started > db.opts.late * 60
    local ended = rec.ended or rec.last or stamp()
    out.early = m.online > 0 and ended - m.last > db.opts.early * 60
  end
  if m and out.pct >= db.opts.credit then out.status = "attended"
  elseif b then out.status = "bench"
  elseif m and m.online > 0 then out.status = "partial"
  else out.status = "absent" end
  return out
end

function A.Counts(st)
  return st.status == "attended" or (st.status == "bench" and db.opts.benchCounts)
end

function A.Names(rec)
  local names, seen = {}, {}
  for n in pairs(rec.members) do names[#names + 1] = n; seen[n] = true end
  for n in pairs(rec.bench) do if not seen[n] then names[#names + 1] = n end end
  table.sort(names)
  return names
end

function A.Duration(rec)
  local secs = (rec.ended or rec.last or stamp()) - rec.started
  return math.max(0, math.floor(secs / 60))
end

-- Raids in the stats window (optionally one raid name).
function A.RaidsIn(weeks, raidName)
  local since = stamp() - (weeks or db.opts.weeks) * 7 * 86400
  local out = {}
  for _, rec in ipairs(db.raids) do
    if rec.started >= since and (not raidName or raidName == "" or rec.name:lower():find(raidName:lower(), 1, true)) then
      out[#out + 1] = rec
    end
  end
  return out
end

-- { {name, class, attended, total, pct, late, early, bench, bosses} } sorted by % then name.
function A.Stats(weeks, raidName)
  local raids = A.RaidsIn(weeks, raidName)
  local players = {}
  for _, rec in ipairs(raids) do
    for _, name in ipairs(A.Names(rec)) do
      local p = players[name]
      if not p then p = { name = name, attended = 0, late = 0, early = 0, bench = 0, bosses = 0, nights = 0 }; players[name] = p end
      local m = rec.members[name]
      if m and m.class then p.class = m.class end
      local st = A.Status(rec, name)
      p.nights = p.nights + 1
      if A.Counts(st) then p.attended = p.attended + 1 end
      if st.status == "bench" then p.bench = p.bench + 1 end
      if st.late and st.status ~= "bench" then p.late = p.late + 1 end
      if st.early then p.early = p.early + 1 end
      p.bosses = p.bosses + st.bosses
    end
  end
  local list = {}
  for _, p in pairs(players) do
    p.total = #raids
    p.pct = #raids > 0 and math.floor(p.attended * 100 / #raids + 0.5) or 0
    list[#list + 1] = p
  end
  table.sort(list, function(a, b)
    if a.pct ~= b.pct then return a.pct > b.pct end
    return a.name < b.name
  end)
  return list, raids
end

function A.Date(t) return date and date("%Y-%m-%d", t) or tostring(t) end

function A.RaidLine(rec)
  local attended = 0
  for _, n in ipairs(A.Names(rec)) do if A.Counts(A.Status(rec, n)) then attended = attended + 1 end end
  return string.format("#%d %s %s: %d attended, %d boss%s, %d min%s", rec.id, A.Date(rec.started), rec.name, attended,
    #rec.bosses, #rec.bosses == 1 and "" or "es", A.Duration(rec), rec.ended and "" or " (recording)")
end

local function csvField(s)
  s = tostring(s or "")
  if s:find('[,"]') then s = '"' .. s:gsub('"', '""') .. '"' end
  return s
end

function A.ExportCSV(weeks, raidName)
  local out = { "date,raid,player,class,status,minutes,late,left_early,bosses" }
  for _, rec in ipairs(A.RaidsIn(weeks, raidName)) do
    for _, name in ipairs(A.Names(rec)) do
      local st = A.Status(rec, name)
      local m = rec.members[name]
      out[#out + 1] = table.concat({ A.Date(rec.started), csvField(rec.name), csvField(name), csvField(m and m.class or ""), st.status,
        st.minutes, st.late and "yes" or "no", st.early and "yes" or "no", st.bosses }, ",")
    end
  end
  return table.concat(out, "\n")
end

function A.Find(id)
  id = tonumber(id)
  for _, rec in ipairs(db.raids) do if rec.id == id then return rec end end
end

function A.Delete(id)
  local rec = A.Find(id)
  if not rec or rec == state.current then return false end
  for i = #db.raids, 1, -1 do if db.raids[i] == rec then table.remove(db.raids, i) end end
  A.Changed("delete")
  return true
end

-- Timing ---------------------------------------------------------------------------------------------------------------------
function A.Tick()
  local rec = state.current
  if not rec then return end
  local zone = A.RaidZone()
  if not rec.manual and (not zone or zone ~= rec.zone) then
    state.outsideSince = state.outsideSince or stamp()
    if stamp() - state.outsideSince >= A.IDLE_END then A.End(); note("Stopped recording " .. rec.name .. ": out of the raid for 20 minutes.") return end
    return  -- no snapshots while outside (a corpse run or the walk home)
  else
    state.outsideSince = nil
  end
  A.Snapshot("tick")
  A.Changed("tick")
end

function A.Schedule()
  state.gen = state.gen + 1
  local gen = state.gen
  local function loop()
    if gen ~= state.gen or not state.current then return end
    A.Tick()
    if gen == state.gen and state.current and C_Timer and C_Timer.After then C_Timer.After(db.opts.interval, loop) end
  end
  if C_Timer and C_Timer.After then C_Timer.After(db.opts.interval, loop) end
end

-- Zone changes: start in a raid instance, end in another raid, wait outside.
function A.OnZone()
  local zone = A.RaidZone()
  local rec = state.current
  if zone and A.InRaidGroup() then
    if rec and rec.zone ~= zone and not rec.manual then
      A.End()
      rec = nil
    end
    if not rec and db.opts.auto and not A.IsPaused() then
      local r = A.Start()
      note("Recording attendance for " .. r.name .. ". /attend end stops it.")
    elseif rec then
      state.outsideSince = nil
    end
  elseif rec and not rec.manual then
    state.outsideSince = state.outsideSince or stamp()
  end
end

-- Changes ----------------------------------------------------------------------------------------------------------------------
local listeners = {}
function A.OnChange(fn) listeners[#listeners + 1] = fn end
function A.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

-- Saved variables come back as a fresh, checked table: a broken record or option is dropped or reset
-- instead of erroring in the stats (or running the snapshot timer every frame).
local LIMITS = { interval = { 60, 1800 }, credit = { 1, 100 }, late = { 0, 120 }, early = { 0, 120 }, weeks = { 1, 52 } }
local function isNum(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end
local function cleanRecord(r)
  if type(r) ~= "table" or not isNum(r.id) or not isNum(r.started) then return nil end
  local out = { id = r.id, started = r.started, name = type(r.name) == "string" and r.name ~= "" and r.name:sub(1, 60) or "Raid",
    zone = type(r.zone) == "string" and r.zone or nil, snaps = isNum(r.snaps) and math.max(0, math.floor(r.snaps)) or 0,
    ended = isNum(r.ended) and r.ended or nil, last = isNum(r.last) and r.last or nil, manual = r.manual == true,
    recorder = type(r.recorder) == "string" and r.recorder or nil, members = {}, bench = {}, bosses = {} }
  if type(r.members) == "table" then
    for name, m in pairs(r.members) do
      if type(name) == "string" and type(m) == "table" then
        local c = { class = type(m.class) == "string" and m.class or nil,
          first = isNum(m.first) and m.first or out.started, last = isNum(m.last) and m.last or out.started,
          seen = isNum(m.seen) and math.max(0, m.seen) or 0, online = isNum(m.online) and math.max(0, m.online) or 0,
          inZone = isNum(m.inZone) and math.max(0, m.inZone) or 0, firstOnline = isNum(m.firstOnline) and m.firstOnline or nil }
        out.members[name] = c
      end
    end
  end
  if type(r.bench) == "table" then
    for name, b in pairs(r.bench) do
      if type(name) == "string" and type(b) == "table" then
        out.bench[name] = { added = isNum(b.added) and b.added or out.started, snaps = isNum(b.snaps) and math.max(0, b.snaps) or 0,
          reason = type(b.reason) == "string" and b.reason or nil }
      end
    end
  end
  if type(r.bosses) == "table" then
    for _, b in ipairs(r.bosses) do
      if type(b) == "table" and type(b.name) == "string" then
        local present = {}
        if type(b.present) == "table" then for _, n in ipairs(b.present) do if type(n) == "string" then present[#present + 1] = n end end end
        out.bosses[#out.bosses + 1] = { name = b.name, t = isNum(b.t) and b.t or out.started, present = present }
      end
    end
  end
  return out
end

function A.Sanitize(src)
  if type(src) ~= "table" then src = {} end
  local out = { raids = {}, opts = {} }
  local o = type(src.opts) == "table" and src.opts or {}
  for k, v in pairs(A.DEFAULTS) do
    local lim = LIMITS[k]
    if lim then
      out.opts[k] = (isNum(o[k]) and o[k] >= lim[1] and o[k] <= lim[2]) and math.floor(o[k]) or v
    else
      if type(o[k]) == type(v) then out.opts[k] = o[k] else out.opts[k] = v end
    end
  end
  if type(o.quiet) == "boolean" then out.opts.quiet = o.quiet end
  -- Settings revision 2: bench whisper answers became opt-in. Saved settings from before that carry the old
  -- default (on), so they are turned off once; whoever wants them turns them back on with /attend whisper on.
  out.optsRev = 2
  if not (isNum(src.optsRev) and src.optsRev >= 2) then
    if out.opts.whisper == true and type(src.opts) == "table" then A.whisperReset = true end
    out.opts.whisper = false
  end
  local seq = isNum(src.seq) and math.floor(src.seq) or 0
  if type(src.raids) == "table" then
    for _, r in ipairs(src.raids) do
      local c = cleanRecord(r)
      if c then out.raids[#out.raids + 1] = c; if c.id > seq then seq = c.id end end
    end
  end
  while #out.raids > A.MAX_RAIDS do table.remove(out.raids, 1) end
  out.seq = seq
  return out
end

function A.Init()
  AttendwiseDB = A.Sanitize(AttendwiseDB)
  db = AttendwiseDB
  if type(AttendwiseCharDB) ~= "table" then AttendwiseCharDB = {} end
  A.db = db
  -- A record left open by a disconnect or reload goes on if we are still in that raid.
  for _, rec in ipairs(db.raids) do
    if not rec.ended then
      if state.current == nil and rec.recorder == UnitName("player") and rec.last and stamp() - rec.last < A.IDLE_END then
        state.current = rec
      else
        rec.ended = rec.last or rec.started
      end
    end
  end
  if state.current then A.Schedule() end
end

-- Slash ------------------------------------------------------------------------------------------------------------------------
local HELP = {
  "/attend - open the window",
  "/attend start [name] - record now (also outside an instance); /attend end - stop",
  "/attend bench <name> | unbench <name> - the bench (raiders can whisper you 'bench')",
  "/attend raids - recorded nights; /attend show <#> - one night",
  "/attend stats [raid] - attendance per player over the last weeks",
  "/attend export [raid] - CSV to copy; /attend delete <#>",
  "/attend credit <%> | late <min> | weeks <n> | auto | whisper | benchcounts | quiet [on|off]",
  "/attend off | on - pause or resume on this character (no automatic recording, chat lines or whisper answers)",
}

function A.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" or cmd == "on" or cmd == "resume" then
    local p = cmd == "off" or cmd == "pause"
    AttendwiseCharDB = AttendwiseCharDB or {}
    AttendwiseCharDB.paused = p or nil
    say(p and "paused on this character; /attend on to resume." or "on: recording starts by itself in raids again.")
    A.Changed("opts")
    return
  end
  if cmd == "" and A.IsPaused() then say("paused – /attend on to resume") end
  if cmd == "" or cmd == "show" and rest == "" then
    if A.Toggle then A.Toggle() else A.Slash("raids") end
  elseif cmd == "start" then
    if state.current then say("Already recording " .. state.current.name .. ".") return end
    local r = A.Start(rest ~= "" and rest or nil, true)
    say("Recording " .. r.name .. ". /attend end stops it.")
  elseif cmd == "end" or cmd == "stop" then
    local rec, why = A.End()
    if not rec then say("Not recording.") return end
    if why == "dropped" then say("Stopped. Too short to keep.") else say("Saved: " .. A.RaidLine(rec)) end
  elseif cmd == "bench" or cmd == "unbench" then
    if rest == "" then say("/attend " .. cmd .. " <name>") return end
    local st = cmd == "bench" and A.Bench(rest, "leader") or A.Unbench(rest)
    local msgs = { added = "on the bench", already = "already on the bench", removed = "off the bench", notfound = "not on the bench", norecord = "not recording" }
    say(rest .. ": " .. (msgs[st] or st) .. ".")
  elseif cmd == "raids" then
    if #db.raids == 0 then say("No nights recorded yet. Recording starts when you enter a raid instance.") end
    for i = #db.raids, math.max(1, #db.raids - 14), -1 do say(A.RaidLine(db.raids[i])) end
  elseif cmd == "show" then
    local rec = A.Find(rest)
    if not rec then say("No night #" .. rest) return end
    say(A.RaidLine(rec))
    for _, n in ipairs(A.Names(rec)) do
      local st = A.Status(rec, n)
      say(string.format("  %s: %s, %d%%%s%s", n, st.status, st.pct, st.late and ", late" or "", st.early and ", left early" or ""))
    end
  elseif cmd == "stats" then
    local list, raids = A.Stats(nil, rest)
    say(string.format("%d night%s in %d weeks%s:", #raids, #raids == 1 and "" or "s", db.opts.weeks, rest ~= "" and (" (" .. rest .. ")") or ""))
    for _, p in ipairs(list) do
      say(string.format("  %s: %d/%d (%d%%)%s%s%s", p.name, p.attended, p.total, p.pct,
        p.bench > 0 and (", bench " .. p.bench) or "", p.late > 0 and (", late " .. p.late) or "", p.early > 0 and (", left early " .. p.early) or ""))
    end
  elseif cmd == "export" then
    if A.ShowExport then A.ShowExport(A.ExportCSV(nil, rest)) else say(A.ExportCSV(nil, rest)) end
  elseif cmd == "delete" then
    say(A.Delete(rest) and ("Deleted #" .. rest .. ".") or ("Cannot delete #" .. rest .. "."))
  elseif cmd == "credit" or cmd == "late" or cmd == "weeks" then
    local n = tonumber(rest)
    local lim = { credit = { 1, 100 }, late = { 0, 120 }, weeks = { 1, 52 } }
    if not n or n < lim[cmd][1] or n > lim[cmd][2] then say(string.format("/attend %s <%d-%d>. Now %d.", cmd, lim[cmd][1], lim[cmd][2], db.opts[cmd])) return end
    db.opts[cmd] = math.floor(n)
    say(cmd .. " set to " .. db.opts[cmd] .. ".")
    A.Changed("opts")
  elseif cmd == "auto" or cmd == "whisper" or cmd == "benchcounts" or cmd == "quiet" then
    local key = cmd == "benchcounts" and "benchCounts" or cmd
    local arg = rest:lower()
    if arg == "on" then db.opts[key] = true elseif arg == "off" then db.opts[key] = false else db.opts[key] = not db.opts[key] end
    say(cmd .. " " .. (db.opts[key] and "on" or "off") .. ".")
    A.Changed("opts")
  else
    for _, l in ipairs(HELP) do say(l) end
  end
end

-- Is a slash command free (not used by the game or another addon)?
function A.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= A.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "ATTENDWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Events ------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
A.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE",
  "ENCOUNTER_END", "BOSS_KILL", "CHAT_MSG_WHISPER" }) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Attendwise" then
      A.Init()
      -- /attendwise always; the short /attend only when nothing else uses it.
      SLASH_ATTENDWISE1 = "/attendwise"
      if A.SlashFree("/attend") then SLASH_ATTENDWISE2 = "/attend" end
      SlashCmdList.ATTENDWISE = A.Slash
      if A.whisperReset then
        A.whisperReset = nil
        say("answers to 'bench' whispers are now off unless you turn them on: " .. (SLASH_ATTENDWISE2 or SLASH_ATTENDWISE1) .. " whisper on")
      end
    end
  elseif not db then
    return
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    A.OnZone()
  elseif event == "GROUP_ROSTER_UPDATE" then
    if state.current and A.InRaidGroup() then
      -- Count newcomers right away (one extra snapshot per minute at most).
      if not state.lastRosterSnap or stamp() - state.lastRosterSnap >= 60 then
        state.lastRosterSnap = stamp()
        local rec = state.current
        local known = true
        for _, r in ipairs(A.Roster()) do if not rec.members[r.name] then known = false end end
        if not known then A.Snapshot("roster"); A.Changed("roster") end
      end
    else
      -- Not recording yet and the raid group just formed (or came back after a disconnect): check the zone.
      A.OnZone()
    end
  elseif event == "ENCOUNTER_END" then
    local _, name, _, _, success = ...
    if success == 1 or success == true then A.OnBossKill(name) end
  elseif event == "BOSS_KILL" then
    local _, name = ...
    A.OnBossKill(name)
  elseif event == "CHAT_MSG_WHISPER" then
    A.OnWhisper(...)
  end
end)
