-- Runlog: how long did that dungeon take, and was it worth it?
-- Every dungeon or raid run is timed from the moment you zone in, with the experience, money and deaths along the way.
-- Leaving and coming back within 30 minutes (a corpse run, a repair) continues the same run. When you leave, one line
-- sums it up. /runs lists your recent runs and, per dungeon, the average time and experience per hour. Per character.
Runlog = {}
local R = Runlog
R.VERSION = "0.1.5"
R.RESUME = 30 * 60
R.MAX_RUNS = 60

local lastXP, lastMax, lastLevel, lastMoney
local inside = false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd08060Runlog|r " .. msg) end
R.print = print_

-- Paused on this character (/runs off): runs are still timed quietly, but nothing is said.
function R.Paused() return R.char ~= nil and R.char.paused == true end
local function announce() return R.db.announce and not R.Paused() end

local function dur(s)
  s = math.floor(s)
  if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min" end
  return string.format("%dh %02dm", math.floor(s / 3600), math.floor(s / 60) % 60)
end
R.Dur = dur

function R.Money(c)
  local neg = c < 0
  c = math.abs(math.floor(c))
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out
  if g > 0 then out = string.format("%dg %02ds", g, s) elseif s > 0 then out = string.format("%ds %02dc", s, cp) else out = cp .. "c" end
  return (neg and "-" or "+") .. out
end

local function num(n)
  local s = tostring(math.floor(n))
  while true do
    local k
    s, k = s:gsub("^(%d+)(%d%d%d)", "%1,%2")
    if k == 0 then break end
  end
  return s
end
R.Num = num

function R.Summary(run)
  local secs = math.max(60, (run.last or run.start) - run.start)
  local parts = { dur(secs) }
  if run.xp > 0 then parts[#parts + 1] = string.format("%s XP (%s/h)", num(run.xp), num(run.xp * 3600 / secs)) end
  if run.money ~= 0 then parts[#parts + 1] = R.Money(run.money) end
  if run.deaths > 0 then parts[#parts + 1] = run.deaths .. (run.deaths == 1 and " death" or " deaths") end
  return table.concat(parts, ", ")
end

function R.Finish()
  local run = R.char.run
  if not run then return nil end
  R.char.run = nil
  if (run.last or run.start) - run.start < 120 and run.xp == 0 then return nil end
  table.insert(R.char.runs, 1, { name = run.name, start = run.start, secs = (run.last or run.start) - run.start, xp = run.xp,
    money = run.money, deaths = run.deaths, level = run.level })
  while #R.char.runs > R.MAX_RUNS do table.remove(R.char.runs) end
  return R.char.runs[1]
end

function R.Zone(now)
  now = now or time()
  local isIn, kind = IsInInstance()
  local name = GetInstanceInfo and GetInstanceInfo() or GetRealZoneText()
  local run = R.char.run
  if isIn and (kind == "party" or kind == "raid") then
    if run and (run.name ~= name or now - (run.last or run.start) > R.RESUME) then R.Finish(); run = nil end
    if not run then
      run = { name = name, start = now, last = now, xp = 0, money = 0, deaths = 0, level = UnitLevel("player") }
      R.char.run = run
      R.reentry = nil
    elseif not inside then
      -- Back in the same dungeon within 30 minutes: the same run, unless the creatures turn out to be from a
      -- different copy (the leader reset it; only the leader sees "has been reset").
      R.reentry = { xp = run.xp, money = run.money, deaths = run.deaths, last = run.last, at = now }
    end
    R.cand = nil
    inside = true
    return "in", run
  end
  if inside and run then
    inside = false
    run.last = now
    -- Released as a ghost: the run goes on after the corpse run, so no summary yet.
    local ghost = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
    if issecretvalue and issecretvalue(ghost) then ghost = false end
    if announce() and not ghost and not (InCombatLockdown and InCombatLockdown()) then print_(string.format("%s: %s.", run.name, R.Summary(run))) end
    return "out", run
  end
  inside = false
  if run and now - (run.last or run.start) > R.RESUME then R.Finish() end
  return "none"
end

function R.OnXP()
  local xp, max, level = UnitXP("player"), UnitXPMax("player"), UnitLevel("player")
  local delta = 0
  if lastXP then
    if level > lastLevel then delta = (lastMax - lastXP) + xp else delta = xp - lastXP end
  end
  lastXP, lastMax, lastLevel = xp, max, level
  if inside and R.char.run and delta > 0 then R.char.run.xp = R.char.run.xp + delta; R.char.run.last = time() end
  return delta
end

function R.OnMoney()
  local m = GetMoney()
  if lastMoney and inside and R.char.run then R.char.run.money = R.char.run.money + (m - lastMoney); R.char.run.last = time() end
  lastMoney = m
end

function R.Keepalive()
  if inside and R.char and R.char.run then R.char.run.last = time() end
end

function R.OnDead() if inside and R.char and R.char.run then R.char.run.deaths = R.char.run.deaths + 1 end end

-- "The Deadmines has been reset.": the next time you go in is a new run, even within 30 minutes.
function R.Pattern()
  local fmt = INSTANCE_RESET_SUCCESS or "%s has been reset."
  local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)")
  return "^" .. p .. "$"
end
function R.OnSystem(msg)
  if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) or not R.char then return false end
  local name = msg:match(R.Pattern())
  local run = R.char.run
  if name and run and not inside and name == run.name then
    local done = R.Finish()
    if done and announce() then print_(string.format("%s reset: %s.", done.name, R.Summary({ start = 0, last = done.secs, xp = done.xp, money = done.money, deaths = done.deaths }))) end
    return true
  end
  return false
end

-- The instance copy a creature belongs to: the zone UID part of its GUID (Creature-0-server-map-zoneUID-npc-spawn).
function R.CopyOf(guid)
  if type(guid) ~= "string" or (issecretvalue and issecretvalue(guid)) then return nil end
  local kind, uid = guid:match("^(%a+)%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
  return uid
end

-- A creature seen inside: remember the run's copy; after re-entering, two creatures from another copy split the run.
function R.OnUnit(unit)
  local run = R.char and R.char.run
  if not inside or not run then return nil end
  local ok, guid = pcall(UnitGUID, unit)
  local uid = ok and R.CopyOf(guid) or nil
  if not uid then return nil end
  if not run.copy then run.copy = uid; R.reentry = nil; return "first" end
  if not R.reentry then return nil end
  if uid == run.copy then R.reentry = nil; R.cand = nil; return "same" end
  if R.cand and R.cand.uid == uid and R.cand.guid ~= guid then return R.Split(uid) end
  R.cand = { uid = uid, guid = guid }
  return "maybe"
end

function R.Split(uid)
  local snap, run = R.reentry, R.char.run
  R.reentry, R.cand = nil, nil
  local new = { name = run.name, start = snap.at, last = time(), xp = run.xp - snap.xp, money = run.money - snap.money,
    deaths = run.deaths - snap.deaths, level = UnitLevel("player"), copy = uid }
  run.xp, run.money, run.deaths, run.last = snap.xp, snap.money, snap.deaths, snap.last
  local done = R.Finish()
  R.char.run = new
  if done and announce() then
    print_(string.format("%s was reset: %s. New run started.", done.name, R.Summary({ start = 0, last = done.secs, xp = done.xp, money = done.money, deaths = done.deaths })))
  end
  return "split"
end

-- Per dungeon: runs, average seconds, average XP per hour.
function R.Stats()
  local by, order = {}, {}
  for _, r in ipairs(R.char.runs) do
    local s = by[r.name]
    if not s then s = { name = r.name, n = 0, secs = 0, xp = 0, money = 0 }; by[r.name] = s; order[#order + 1] = s end
    s.n = s.n + 1; s.secs = s.secs + math.max(60, r.secs); s.xp = s.xp + r.xp; s.money = s.money + r.money
  end
  table.sort(order, function(a, b) return a.xp / a.secs > b.xp / b.secs end)
  return order
end

local function help()
  print_("/runs  recent runs  ·  /runs stats  per dungeon  ·  /runs announce on|off  ·  /runs reset")
  print_("/runs off  pause on this character (runs are still timed, nothing is said)  ·  /runs on  resume")
end

function R.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then R.char.paused = true; print_("Paused on this character. /runs on to resume.")
  elseif cmd == "on" or cmd == "resume" then R.char.paused = nil; print_("On again: a summary when you leave a dungeon.")
  elseif cmd == "" and R.Paused() then print_("Paused – /runs on to resume.")
  elseif cmd == "announce" then R.db.announce = arg ~= "off"; print_("Summary on leaving " .. (R.db.announce and "on" or "off"))
  elseif cmd == "reset" then R.char.runs = {}; R.char.run = nil; print_("All runs forgotten.")
  elseif cmd == "stats" then
    local st = R.Stats()
    if #st == 0 then print_("No finished runs yet."); return end
    for _, s in ipairs(st) do
      print_(string.format("   %s: %d run%s, avg %s, %s XP/h, %s per run", s.name, s.n, s.n == 1 and "" or "s", dur(s.secs / s.n),
        num(s.xp * 3600 / s.secs), R.Money(s.money / s.n)))
    end
  elseif cmd == "" then
    local run = R.char.run
    if run then print_(string.format("Current: %s, %s.", run.name, R.Summary({ start = run.start, last = inside and time() or run.last, xp = run.xp, money = run.money, deaths = run.deaths }))) end
    if #R.char.runs == 0 then if not run then print_("No runs yet: they are recorded when you enter a dungeon.") end; return end
    for i, r in ipairs(R.char.runs) do
      if i > 8 then break end
      print_(string.format("   %s %s (lvl %d): %s", date("%m-%d", r.start), r.name, r.level or 0, R.Summary({ start = 0, last = r.secs, xp = r.xp, money = r.money, deaths = r.deaths })))
    end
  else help() end
end

function R.OnEvent(_, e, a1)
  if e == "PLAYER_LOGIN" then R.Init()
  elseif not R.char then return
  elseif e == "CHAT_MSG_SYSTEM" then R.OnSystem(a1)
  elseif e == "PLAYER_ENTERING_WORLD" or e == "ZONE_CHANGED_NEW_AREA" then R.Zone()
  elseif e == "PLAYER_XP_UPDATE" then R.OnXP()
  elseif e == "PLAYER_MONEY" then R.OnMoney()
  elseif e == "PLAYER_DEAD" then R.OnDead()
  elseif e == "PLAYER_TARGET_CHANGED" then if inside then R.OnUnit("target") end
  elseif e == "UPDATE_MOUSEOVER_UNIT" then if inside then R.OnUnit("mouseover") end
  elseif e == "NAME_PLATE_UNIT_ADDED" then if inside and type(a1) == "string" and not (issecretvalue and issecretvalue(a1)) then R.OnUnit(a1) end
  end
end

-- Saved data from older versions or a damaged file: keep only well-formed runs (a fresh table, capped).
local function n0(v) if type(v) == "number" and v == v and v > -1e12 and v < 1e12 then return v end end
local function cleanRun(r)
  if type(r) ~= "table" or type(r.name) ~= "string" or not n0(r.start) then return nil end
  return { name = r.name:sub(1, 80), start = r.start, last = n0(r.last), secs = n0(r.secs) and math.max(0, r.secs) or nil,
    xp = math.max(0, n0(r.xp) or 0), money = n0(r.money) or 0, deaths = math.max(0, math.floor(n0(r.deaths) or 0)),
    level = n0(r.level), copy = type(r.copy) == "string" and r.copy:sub(1, 20) or nil }
end
function R.Clean(db)
  local out = { chars = {}, announce = not (type(db) == "table" and db.announce == false) }
  if type(db) ~= "table" or type(db.chars) ~= "table" then return out end
  for key, c in pairs(db.chars) do
    if type(key) == "string" and type(c) == "table" then
      local runs = {}
      if type(c.runs) == "table" then
        for _, r in ipairs(c.runs) do
          local cr = cleanRun(r)
          if cr and cr.secs then runs[#runs + 1] = cr end
          if #runs >= R.MAX_RUNS then break end
        end
      end
      out.chars[key] = { runs = runs, run = cleanRun(c.run), paused = (c.paused == true) or nil }
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function R.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "RUNLOG" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function R.Init()
  RunlogDB = R.Clean(RunlogDB)
  R.db = RunlogDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  R.db.chars[key] = R.db.chars[key] or { runs = {} }
  R.char = R.db.chars[key]
  lastXP, lastMax, lastLevel, lastMoney = UnitXP("player"), UnitXPMax("player"), UnitLevel("player"), GetMoney()
  -- /runlog always; the short /runs only when nothing else uses it
  SLASH_RUNLOG1 = "/runlog"
  if R.SlashFree("/runs") then SLASH_RUNLOG2 = "/runs" else SLASH_RUNLOG2 = nil end
  -- While inside, keep the run's "last seen" time fresh. A raid at level 60 gives no experience, so without this
  -- a /reload or disconnect after 30 quiet minutes would split one run in two.
  if C_Timer and C_Timer.NewTicker and not R.ticker then R.ticker = C_Timer.NewTicker(30, R.Keepalive) end
  SlashCmdList.RUNLOG = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_XP_UPDATE", "PLAYER_MONEY", "PLAYER_DEAD", "CHAT_MSG_SYSTEM",
  "PLAYER_TARGET_CHANGED", "UPDATE_MOUSEOVER_UNIT", "NAME_PLATE_UNIT_ADDED" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
