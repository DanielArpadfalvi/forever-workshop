-- Breather: how much of my play time goes to sitting and drinking?
-- Every second is sorted into fighting, recovering (out of combat, standing still, health or mana below full) or
-- everything else. /breather shows the split for this session, the average breather after each fight, and your last
-- sessions for comparison. Nothing is printed unless you ask. Per character.
Breather = {}
local B = Breather
B.VERSION = "0.1.3"
B.FULL = 0.95          -- above this share of health and mana counts as full
B.MAX_STEP = 5         -- longer gaps between ticks (loading, lag) are not counted
B.MAX_HISTORY = 10
B.MIN_SAVE = 300       -- sessions shorter than this are not kept
B.RESUME = 600         -- a /reload or a relog within 10 minutes goes on with the same session

local session          -- { fight, recover, other, fights, recovers, level, start }
local afterFight       -- recovery seconds since the last fight ended, or nil

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff80d0c0Breather|r " .. msg) end
B.print = print_

local function newSession(level)
  return { fight = 0, recover = 0, other = 0, fights = 0, recovers = 0, recoverAfter = 0, level = level or UnitLevel("player"), start = time() }
end
-- The running session lives in the saved variables, so a /reload does not cut it in two.
B.NewSession = function(level)
  session = newSession(level); afterFight = nil
  if B.char then B.char.current = session; session.seen = time() end
  return session
end
B.Session = function() return session end

local function below(cur, max) return max and max > 0 and cur < max * B.FULL end

-- In instances the 12.x engine can hide unit values ("secret"); comparing them errors. Such a value makes the
-- second unknown: B.State then returns nil and the second is not counted.
local Unknown = {}
local function known(v)
  if issecretvalue and issecretvalue(v) then error(Unknown, 0) end
  return v
end

local function state()
  if UnitIsDeadOrGhost and known(UnitIsDeadOrGhost("player")) then return "other" end
  if InCombatLockdown and InCombatLockdown() then return "fight" end
  if UnitAffectingCombat and known(UnitAffectingCombat("player")) then return "fight" end
  local still = not GetUnitSpeed or known(GetUnitSpeed("player")) == 0
  if not still then return "other" end
  local hurt = below(known(UnitHealth("player")), known(UnitHealthMax("player")))
  local power = UnitPowerType and known(UnitPowerType("player")) or 0
  local thirsty = power == 0 and below(known(UnitPower("player", 0)), known(UnitPowerMax("player", 0)))
  if hurt or thirsty then return "recover" end
  return "other"
end

function B.State()
  local ok, s = pcall(state)
  if ok then return s end
  return nil
end

function B.Tick(dt)
  if not session or dt <= 0 or dt > B.MAX_STEP then return nil end
  local okAfk, afk = pcall(function() return UnitIsAFK and UnitIsAFK("player") end)
  if not okAfk or (issecretvalue and issecretvalue(afk)) or afk then return nil end
  local s = B.State()
  if not s then return nil end
  session[s] = session[s] + dt
  session.seen = time()
  if s == "recover" and afterFight then afterFight = afterFight + dt end
  return s
end

function B.FightStart()
  if not session then return end
  -- every fight-to-fight gap counts, also one with no rest at all: the average is per fight
  if afterFight then
    session.recovers = session.recovers + 1
    session.recoverAfter = session.recoverAfter + afterFight
  end
  afterFight = nil
  session.fights = session.fights + 1
end

function B.FightEnd() if session then afterFight = 0 end end

function B.Total(s) return s.fight + s.recover + s.other end

-- One line summary: "52 min: fighting 38%, recovering 21%, other 41%".
function B.Split(s)
  local total = B.Total(s)
  if total < 1 then return nil end
  local function pct(v) return math.floor(v / total * 100 + 0.5) end
  return string.format("%d min: fighting %d%%, recovering %d%%, other %d%%", math.floor(total / 60 + 0.5), pct(s.fight), pct(s.recover), pct(s.other)), pct(s.recover)
end

function B.AvgBreather(s)
  if s.recovers == 0 then return nil end
  return math.floor(s.recoverAfter / s.recovers + 0.5)
end

function B.Save()
  if not session or B.Total(session) < B.MIN_SAVE then return false end
  if session.saved then return false end
  session.saved = true
  local h = B.char.history
  table.insert(h, { fight = session.fight, recover = session.recover, other = session.other, fights = session.fights,
    recovers = session.recovers, recoverAfter = session.recoverAfter, level = session.level, start = session.start })
  while #h > B.MAX_HISTORY do table.remove(h, 1) end
  return true
end

local function help() print_("/breather  this session  ·  /breather history  your last sessions  ·  /breather reset  start a new session  (also /rest if free)") end

function B.Slash(msg)
  local cmd = (msg or ""):match("^%s*(.-)%s*$"):lower()
  if cmd == "help" then help()
  elseif cmd == "reset" then B.Save(); B.NewSession(); print_("New session started.")
  elseif cmd == "history" then
    local h = B.char.history
    if #h == 0 then print_("No earlier sessions yet (sessions of 5 minutes or more are kept)."); return end
    print_("Your last sessions:")
    for i = #h, 1, -1 do
      local s = h[i]
      local avg = B.AvgBreather(s)
      print_(string.format("   %s, level %s: %s%s", date("%m-%d", s.start), tostring(s.level or "?"), B.Split(s), avg and (", " .. avg .. "s after each fight") or ""))
    end
  elseif cmd == "" then
    local line, rec = B.Split(session)
    if not line then print_("Nothing measured yet."); return end
    print_("This session, " .. line)
    local avg = B.AvgBreather(session)
    print_(string.format("   %d fight%s%s", session.fights, session.fights == 1 and "" or "s", avg and (", on average " .. avg .. "s of rest after each") or ""))
    if rec >= 25 then print_("   A quarter of your time goes to resting: better food and water, bandages or smaller pulls may help.") end
  else help() end
end

function B.OnEvent(_, e, ...)
  if e == "PLAYER_LOGIN" then B.Init()
  elseif e == "PLAYER_REGEN_DISABLED" then B.FightStart()
  elseif e == "PLAYER_REGEN_ENABLED" then B.FightEnd()
  elseif e == "PLAYER_LEVEL_UP" then
    -- UnitLevel can still give the old level here; the event has the new one
    local level = ...
    if type(level) ~= "number" or (issecretvalue and issecretvalue(level)) then level = nil end
    B.Save(); B.NewSession(level)
  elseif e == "PLAYER_LOGOUT" then if session then session.seen = time() end
  end
end

local function num(v) return type(v) == "number" and v == v and v >= 0 and v < math.huge end
local FIELDS = { "fight", "recover", "other", "fights", "recovers", "recoverAfter" }
-- One session from the saved data, or nil when it is damaged.
local function cleanSession(src, keepCurrent)
  if type(src) ~= "table" or not num(src.start) then return nil end
  local out = { start = src.start, level = num(src.level) and math.floor(src.level) or nil }
  for _, k in ipairs(FIELDS) do
    if src[k] ~= nil and not num(src[k]) then return nil end
    out[k] = src[k] or 0
  end
  if keepCurrent then out.seen = num(src.seen) and src.seen or nil; out.saved = src.saved == true or nil end
  return out
end

-- Saved data from an older or damaged file: a fresh table with only valid entries, history capped.
function B.Sanitize(db)
  local out = { chars = {} }
  if type(db) ~= "table" or type(db.chars) ~= "table" then return out end
  for key, c in pairs(db.chars) do
    if type(key) == "string" and type(c) == "table" then
      local nc = { history = {} }
      if type(c.history) == "table" then
        for _, h in ipairs(c.history) do
          local cs = cleanSession(h)
          if cs then nc.history[#nc.history + 1] = cs end
        end
        while #nc.history > B.MAX_HISTORY do table.remove(nc.history, 1) end
      end
      nc.current = cleanSession(c.current, true)
      out.chars[key] = nc
    end
  end
  return out
end

-- Is a slash command already used by the game or another addon?
function B.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "BREATHER" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function B.Init()
  BreatherDB = B.Sanitize(BreatherDB)
  B.db = BreatherDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  B.db.chars[key] = B.db.chars[key] or { history = {} }
  B.char = B.db.chars[key]
  local cur = B.char.current
  if type(cur) == "table" and cur.fight and time() - (cur.seen or 0) <= B.RESUME then
    session, afterFight = cur, nil
  else
    if type(cur) == "table" and cur.fight then session = cur; B.Save() end   -- the last session ends: into the history
    B.NewSession()
  end
  if C_Timer and C_Timer.NewTicker then
    local last = GetTime()
    C_Timer.NewTicker(1, function() local now = GetTime(); B.Tick(now - last); last = now end)
  end
  -- the long form always; the short /rest only if nothing else has it
  SLASH_BREATHER1 = "/breather"
  if SLASH_BREATHER2 == "/rest" or not B.SlashTaken("/rest") then SLASH_BREATHER2 = "/rest" end
  SlashCmdList.BREATHER = B.Slash
end

B.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP", "PLAYER_LOGOUT" }) do B.frame:RegisterEvent(e) end
B.frame:SetScript("OnEvent", B.OnEvent)
