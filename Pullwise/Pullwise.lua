-- Pullwise: can I take this pull, and do I need to rest first?
-- Since the December 1 change, outdoor creatures on Forever deal 20% more damage (and player health went up about 25%),
-- so the cost of a fight is worth measuring rather than guessing. Pullwise learns it from your own solo fights:
-- * Fight cost: for each creature you fight alone, the share of your health (and mana) the fight took, how often it
--   ended in your death, and how often the pull brought more than one creature.
-- * Ready check: out of combat, for your current target, your health and mana now against what your fights with it
--   took (median and worst), as "Ready", "Usually fine" or "Rest first". A small card and a tooltip line show it.
-- * Two at once: a rough sum of two of your single fights, so you can see before a double pull that it will not fit.
-- Only clean fights count: solo, one creature, a known start, and a confirmed kill or your death. Everything else is
-- counted apart, never guessed. Health and mana are read out of combat only (the last reading before the fight and
-- the first one after it), so nothing secret is needed. Per character, because the cost depends on class and gear.
Pullwise = {}
local W = Pullwise
W.VERSION = "0.1.1"
W.MAX_MOBS = 300         -- creatures remembered per character (the most recently fought are kept)
W.MAX_FIGHTS = 20        -- fights kept per creature (the newest)
W.MAX_STR = 60           -- longest saved string (bytes)
W.MIN_N = 3              -- fewer fights than this: "not enough data"
W.MAX_FIGHT = 300        -- longer "fights" (you wandered off in combat) are not used
W.MIN_FIGHT = 1          -- shorter ones (a tap that ended at once) are not used
W.TARGET_FRESH = 30      -- a target chosen this many seconds before combat still counts as the pull
W.SETTLE = 1.5           -- seconds after combat ends before a fight is closed (late kill message or death)
W.HINT_GAP = 30          -- seconds between two after-fight hints
W.QUIET = 10             -- seconds after login or /reload with no hint
W.PLAYER_SPAN = 4        -- fights from within this many of your levels are compared
W.DIFF_SPAN = 1          -- ...and with the creature within this many levels of the same difference
W.SKULL = 99             -- level difference stored for a "??" creature
W.DEFAULT_MARGIN = 10    -- health or mana points kept spare on top of the cost
W.MARGIN_MAX = 50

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
W.isSecret, W.str, W.num, W.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
-- ok, first result: says whether the call worked at all
local function try(f, ...)
  if type(f) ~= "function" then return false end
  local ok, v = pcall(f, ...)
  return ok, v
end
-- a yes/no read: nil when the call failed or the answer is hidden (unknown is never "no")
local function ask(f, ...)
  local ok, v = try(f, ...)
  if not ok then return nil end
  return bool(v)
end
W.call, W.ask = call, ask
local function api(name) return rawget(_G, name) end

local db, me
local session = { combat = false, fight = nil, pre = nil, tgt = nil, token = 0, lastHint = -1000, loginAt = 0,
  widgetClosed = false, clearAsk = nil, last = nil }
W.session = session

local function clockNow() return num(call(api("GetTime"))) or 0 end
local function now() return num(call(api("time"))) or 0 end
W.clockNow, W.now = clockNow, now
-- The command this character answers to: /pull only when Pullwise claimed it (a boss mod's /pull is a pull timer).
W.cmd = "/pullwise"
function W.CmdText(s)
  s = tostring(s or "")
  if W.cmd ~= "/pull" then s = s:gsub("/pull%f[%W]", W.cmd) end
  return s
end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff8fc0e0Pullwise:|r " .. W.CmdText(msg)) end end
W.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
W.plural = plural

function W.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return call(api("InCombatLockdown")) == true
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
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
W.trim = trim
local function clean(s, n)
  s = str(s)
  if not s then return nil end
  s = trim(s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", ""):gsub("|", ""))
  if s == "" then return nil end
  return W.Cut(s, n or W.MAX_STR)
end
W.Clean = clean

-- Statistics (exact, no approximations) -------------------------------------------------------------------------------------
function W.Median(list)
  local v = {}
  for _, x in ipairs(list or {}) do x = num(x); if x then v[#v + 1] = x end end
  if #v == 0 then return nil end
  table.sort(v)
  local m = math.floor((#v + 1) / 2)
  if #v % 2 == 1 then return v[m] end
  return (v[m] + v[m + 1]) / 2
end
function W.Max(list)
  local best
  for _, x in ipairs(list or {}) do x = num(x); if x and (not best or x > best) then best = x end end
  return best
end
local function pct(x) return math.floor((num(x) or 0) + 0.5) .. "%" end
W.Pct = pct

-- Reading the player ----------------------------------------------------------------------------------------------------------
-- Health in percent (0-100), or nil when it cannot be read (secret, error or no maximum).
function W.HealthPct()
  local hp, max = num(call(api("UnitHealth"), "player")), num(call(api("UnitHealthMax"), "player"))
  if not hp or not max or max <= 0 or hp < 0 then return nil end
  return math.max(0, math.min(100, hp / max * 100))
end
-- Mana in percent, or nil when unknown, false when this character has no mana (warrior, rogue).
function W.ManaPct()
  local max = num(call(api("UnitPowerMax"), "player", 0))
  if max == nil then return nil end
  if max <= 0 then return false end
  local cur = num(call(api("UnitPower"), "player", 0))
  if not cur or cur < 0 then return nil end
  return math.max(0, math.min(100, cur / max * 100))
end
function W.PlayerLevel()
  local l = num(call(api("UnitLevel"), "player"))
  if l and l >= 1 and l <= 200 then return math.floor(l) end
end

function W.InstanceKind()
  local f = api("IsInInstance")
  if not f then return "none" end
  local ok, inside, kind = pcall(f)
  if not ok or isSecret(inside) then return nil end
  if inside ~= true and inside ~= 1 then return "none" end
  return str(kind)   -- inside, but the kind is unreadable: unknown (the fight is not used), never "a dungeon"
end

-- Solo: not in a party or raid. nil when it cannot be read.
function W.Solo()
  local g = ask(api("IsInGroup"))
  if g == nil then
    local r = ask(api("IsInRaid"))
    local n = num(call(api("GetNumGroupMembers")))
    if r == nil and n == nil then return nil end
    return not r and (n or 0) <= 1
  end
  return not g
end

-- Creatures ------------------------------------------------------------------------------------------------------------------
local ELITE = { elite = true, rareelite = true, worldboss = true }
-- A hostile, living creature (not a player, pet or totem) on this unit token, read out of combat; nil when it is not one
-- or when anything about it is unreadable.
function W.ReadCreature(unit)
  if ask(api("UnitExists"), unit) ~= true then return nil end
  if ask(api("UnitIsPlayer"), unit) ~= false then return nil end
  if ask(api("UnitPlayerControlled"), unit) ~= false then return nil end
  if ask(api("UnitCanAttack"), "player", unit) ~= true then return nil end
  if ask(api("UnitIsDeadOrGhost"), unit) ~= false then return nil end
  local name = clean(call(api("UnitName"), unit))
  local guid = str(call(api("UnitGUID"), unit))
  if not name or not guid then return nil end
  local level = num(call(api("UnitLevel"), unit))
  if level then level = math.floor(level) end
  local class = str(call(api("UnitClassification"), unit))
  local ctype = clean(call(api("UnitCreatureType"), unit), 30)
  return { name = name, guid = guid, level = level, elite = class ~= nil and ELITE[class] == true or nil,
    rare = (class == "rare" or class == "rareelite") or nil, ctype = ctype }
end

-- "kobold miner" or "kobold miner|elite": the same name as an elite is a different fight.
function W.Key(name, elite)
  name = clean(name)
  if not name then return nil end
  return name:lower() .. (elite and "|elite" or "")
end

-- Level difference creature - you; W.SKULL for "??" (level -1) or an unknown level.
function W.Diff(level, plevel)
  level, plevel = num(level), num(plevel)
  if not level or level < 1 or not plevel then return W.SKULL end
  return math.max(-60, math.min(60, math.floor(level - plevel)))
end
function W.DiffText(d)
  d = num(d)
  if not d or d >= W.SKULL then return "??" end
  if d == 0 then return "same level" end
  return (d > 0 and "+" or "") .. d
end

-- Kill messages: "Kobold Miner dies, you gain 120 experience." The pattern comes from the client's own format string, so it
-- works in every language. At the level cap there is no such message; the target's death is used instead.
function W.KillPattern()
  local fmt = str(rawget(_G, "COMBATLOG_XPGAIN_FIRSTPERSON")) or "%s dies, you gain %d experience."
  local cut = fmt:find("%d", 1, true)
  local head = cut and fmt:sub(1, cut - 1) or fmt
  local s = head:find("%s", 1, true)
  if not s then return nil end
  local before, rest_ = head:sub(1, s - 1), head:sub(s + 2)
  local esc = function(x) return (x:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")) end
  return "^" .. esc(before) .. "(.-)" .. esc(rest_)
end
function W.KillName(msg)
  msg = str(msg)
  if not msg then return nil end
  local pat = W.KillPattern()
  if not pat then return nil end
  local ok, name = pcall(string.match, msg, pat)
  if not ok then return nil end
  return clean(name)
end

-- Out-of-combat snapshot ------------------------------------------------------------------------------------------------------
-- The last health and mana read out of combat: a fight starts from these numbers.
function W.Snapshot()
  if inCombat() then return end
  local hp = W.HealthPct()
  if hp == nil then session.pre = nil; return end
  local mp = W.ManaPct()
  session.pre = { hp = hp, mp = mp, at = clockNow() }
end

function W.OnTarget()
  if inCombat() then
    local fight = session.fight
    if not fight then return end
    -- A new target in combat: another creature joined, or we cannot tell (then the fight is not clean).
    if ask(api("UnitExists"), "target") == false then return end
    local guid = str(call(api("UnitGUID"), "target"))
    if not guid then fight.unclear = true; return end
    if fight.pull and guid == fight.pull.guid then return end
    local hostile = ask(api("UnitCanAttack"), "player", "target")
    local isPlayer = ask(api("UnitIsPlayer"), "target")
    local controlled = ask(api("UnitPlayerControlled"), "target")
    if hostile == nil or isPlayer == nil or controlled == nil then fight.unclear = true; return end
    if hostile and not isPlayer and not controlled then fight.others[guid] = true end
    return
  end
  local c = W.ReadCreature("target")
  if c then c.at = clockNow() end
  session.tgt = c
  W.Snapshot()
  if W.Refresh then W.Refresh() end
end

-- Fights ------------------------------------------------------------------------------------------------------------------
function W.OnFightStart()
  session.token = session.token + 1
  -- the previous fight is still settling: close it now, so this fight's events are not mixed into it
  if session.closing then W.Settle(session.closing, true) end
  if W.Paused() then session.fight = nil; return end
  local t = clockNow()
  local pre, tgt = session.pre, session.tgt
  local fight = { start = t, others = {}, kills = {}, token = session.token, died = false }
  fight.hp0 = pre and pre.hp or nil
  fight.mp0 = pre and pre.mp
  fight.plevel = W.PlayerLevel()
  fight.solo = W.Solo()
  fight.where = W.InstanceKind()
  fight.taxi = ask(api("UnitOnTaxi"), "player")
  if tgt then
    -- Still targeted at the start (when that can be read): the pull, however long ago it was chosen. When it cannot be
    -- read, only a target chosen in the last W.TARGET_FRESH seconds counts.
    local guid = call(api("UnitGUID"), "target")
    if not isSecret(guid) and guid ~= nil then
      -- a corpse is not the pull (it died since it was chosen, e.g. killed by someone else)
      if guid == tgt.guid and ask(api("UnitIsDeadOrGhost"), "target") ~= true then fight.pull = tgt end
    elseif not isSecret(guid) and guid == nil and ask(api("UnitExists"), "target") == false then
      fight.pull = nil   -- no target at all: something else started this fight
    elseif t - (tgt.at or -1000) <= W.TARGET_FRESH then
      fight.pull = tgt
    end
  end
  session.fight = fight
end

function W.OnDeath()
  local fight = session.fight
  if fight then fight.died = true; return end
  -- a death just after combat ended belongs to the fight that is still being closed
  local last = session.closing
  if last and clockNow() - (last.stop or 0) <= W.SETTLE + 0.5 then last.died = true end
end

function W.OnKill(msg)
  local name = W.KillName(msg)
  if not name then return end
  local fight = session.fight or session.closing
  if not fight then return end
  if not session.fight and clockNow() - (fight.stop or 0) > W.SETTLE + 0.5 then return end
  fight.kills[#fight.kills + 1] = name
end

function W.OnFightEnd()
  local fight = session.fight
  session.fight = nil
  if not fight then W.Snapshot(); return end
  fight.stop = clockNow()
  local dead = ask(api("UnitIsDeadOrGhost"), "player")
  -- Feign Death drops combat and can read as dead: it is not a death (the fight then simply has no kill)
  if dead and ask(api("UnitIsFeignDeath"), "player") == true then dead = false end
  if dead then fight.died = true end
  if not fight.died then
    fight.hp1 = W.HealthPct()
    fight.mp1 = W.ManaPct()
    if fight.hp1 == 0 then fight.died = true end
  end
  -- Was the pull target killed? Read now, out of combat (works at the level cap, where no kill message comes).
  if fight.pull and ask(api("UnitExists"), "target") == true and str(call(api("UnitGUID"), "target")) == fight.pull.guid then
    fight.targetDead = ask(api("UnitIsDeadOrGhost"), "target")
  end
  -- The target may have changed in combat (no out-of-combat PLAYER_TARGET_CHANGED follows), or the pull is now a corpse:
  -- what you target now is the next pull candidate, chosen now.
  local c = W.ReadCreature("target")
  if c then
    if not (session.tgt and session.tgt.guid == c.guid) then c.at = clockNow(); session.tgt = c end
  else
    session.tgt = nil
  end
  session.closing = fight
  after(W.SETTLE, function() W.Settle(fight, true) end)
  W.Snapshot()
end

-- Closes a fight once: after the settle delay, or at once when the next fight starts first.
function W.Settle(fight, now_)
  if not now_ then return end
  if fight.closed then return end
  fight.closed = true
  if session.closing == fight then session.closing = nil end
  W.Close(fight)
end

-- Why a fight does not count, or nil when it is a clean single fight.
function W.Reject(f)
  if f.solo ~= true then return "group" end
  if f.where ~= "none" and f.where ~= "party" then return "where" end
  if f.taxi == true then return "where" end
  if not f.pull then return "unknown" end
  if not f.hp0 or not f.plevel then return "unknown" end
  -- an unreadable creature level is unknown, not "??": it is never stored as a skull fight
  if num(f.pull.level) == nil then return "unknown" end
  local dur = (f.stop or 0) - (f.start or 0)
  if dur < W.MIN_FIGHT or dur > W.MAX_FIGHT then return "length" end
  if next(f.others) then return "adds" end
  if #f.kills > 1 then return "adds" end
  if #f.kills == 1 and f.kills[1]:lower() ~= f.pull.name:lower() then return "adds" end
  if f.unclear then return "unknown" end
  if not f.died then
    if f.hp1 == nil then return "unknown" end
    if not (#f.kills == 1 or f.targetDead == true) then return "nokill" end
  end
  return nil
end

function W.Close(f)
  if not me or W.Paused() then return end
  local why = W.Reject(f)
  local st = me.stats
  st.fights = st.fights + 1
  if why == "adds" and f.solo == true and f.pull then
    -- the pull brought more than one creature: counted for that creature, not used for the cost
    local m = W.Mob(f.pull, true)
    if m then m.adds = math.min(1e6, (m.adds or 0) + 1); m.last = now() end
    W.Trim()   -- a creature known only from add pulls still counts against the creature cap
  end
  if why then
    st.skipped[why] = math.min(1e6, (st.skipped[why] or 0) + 1)
    session.last = { why = why, name = f.pull and f.pull.name }
    if W.Changed then W.Changed() end
    return
  end
  st.used = st.used + 1
  local m = W.Mob(f.pull, true)
  local cost = f.died and f.hp0 or math.max(0, f.hp0 - f.hp1)
  local rec = { t = now(), lvl = f.plevel, d = W.Diff(f.pull.level, f.plevel), hp = math.floor(cost * 10 + 0.5) / 10,
    dur = math.floor((f.stop - f.start) * 10 + 0.5) / 10, died = f.died or nil }
  if not f.died and type(f.mp0) == "number" and type(f.mp1) == "number" then
    rec.mp = math.floor(math.max(0, f.mp0 - f.mp1) * 10 + 0.5) / 10
  end
  table.insert(m.fights, rec)
  if f.died then m.deaths = math.min(1e6, (m.deaths or 0) + 1) end   -- kept past the fight cap
  while #m.fights > W.MAX_FIGHTS do table.remove(m.fights, 1) end
  m.last = rec.t
  W.Trim()
  session.last = { why = nil, name = f.pull.name, cost = cost, died = f.died }
  if W.Changed then W.Changed() end
  W.Hint(f)
end

-- The record for a creature (created when asked to).
function W.Mob(c, create)
  local key = W.Key(c.name, c.elite)
  if not key then return nil end
  local m = me.mobs[key]
  if not m and create then
    m = { name = clean(c.name), elite = c.elite or nil, ctype = c.ctype, fights = {}, adds = 0, last = now() }
    me.mobs[key] = m
  end
  if m and create then
    if c.ctype then m.ctype = c.ctype end
    m.name = clean(c.name) or m.name
  end
  return m, key
end

-- Keeps the most recently fought W.MAX_MOBS creatures.
function W.Trim()
  local list = {}
  for k, m in pairs(me.mobs) do list[#list + 1] = { k = k, last = m.last or 0 } end
  if #list <= W.MAX_MOBS then return end
  table.sort(list, function(a, b) if a.last ~= b.last then return a.last > b.last end return a.k < b.k end)
  for i = W.MAX_MOBS + 1, #list do me.mobs[list[i].k] = nil end
end

-- Estimates -------------------------------------------------------------------------------------------------------------------
-- Fights comparable to this creature now: near your level and near the same level difference.
local function comparable(fights, plevel, d)
  local out = {}
  for _, r in ipairs(fights or {}) do
    local okLevel = not plevel or not r.lvl or math.abs(r.lvl - plevel) <= W.PLAYER_SPAN
    local okDiff
    if d >= W.SKULL or r.d >= W.SKULL then okDiff = (d >= W.SKULL and r.d >= W.SKULL)
    else okDiff = math.abs(r.d - d) <= W.DIFF_SPAN end
    if okLevel and okDiff then out[#out + 1] = r end
  end
  return out
end

function W.Summary(list)
  local hp, mp, deaths = {}, {}, 0
  for _, r in ipairs(list) do
    hp[#hp + 1] = r.hp
    if r.mp then mp[#mp + 1] = r.mp end
    if r.died then deaths = deaths + 1 end
  end
  local s = { n = #list, deaths = deaths, hpMed = W.Median(hp), hpMax = W.Max(hp) }
  if #mp >= W.MIN_N then s.mpMed, s.mpMax, s.mpN = W.Median(mp), W.Max(mp), #mp end
  return s
end

-- What your fights say about this creature. Returns a summary with .source ("creature" or "type") or nil + reason.
function W.Estimate(c, plevel)
  if not me or not c then return nil, "none" end
  plevel = plevel or W.PlayerLevel()
  -- its level cannot be read: no difference to compare with (an unknown level is not "??")
  if num(c.level) == nil then return nil, "level", 0 end
  local d = W.Diff(c.level, plevel)
  local m = W.Mob(c, false)
  -- this creature has killed you, at any level (not only in the comparable fights)
  local killed = m ~= nil and (m.deaths or 0) > 0
  if m and not killed then for _, r in ipairs(m.fights) do if r.died then killed = true; break end end end
  local own = m and comparable(m.fights, plevel, d) or {}
  if #own >= W.MIN_N then
    local s = W.Summary(own)
    s.source, s.d, s.adds, s.total = "creature", d, m.adds or 0, #m.fights
    s.killedYou = killed or nil
    return s
  end
  -- Not enough fights with this one: creatures of the same type and rank at the same difference.
  if c.ctype and d < W.SKULL then
    local pool = {}
    for _, mob in pairs(me.mobs) do
      if mob.ctype == c.ctype and (mob.elite == true) == (c.elite == true) then
        for _, r in ipairs(comparable(mob.fights, plevel, d)) do if r.d == d then pool[#pool + 1] = r end end
      end
    end
    if #pool >= W.MIN_N then
      local s = W.Summary(pool)
      s.source, s.d, s.own = "type", d, #own
      s.killedYou = killed or nil
      return s
    end
  end
  return nil, (#own > 0 and "few" or "none"), #own
end

W.READY, W.FINE, W.REST = "ready", "fine", "rest"
-- Verdict for a fight now: compares health (and mana) now with the median and worst cost plus the margin.
function W.Verdict(s, hp, mp)
  if not s or not s.hpMax then return nil end
  hp = num(hp)
  if not hp then return nil end
  local margin = (me and me.opts.margin) or W.DEFAULT_MARGIN
  local function judge(have, med, worst)
    if have >= worst + margin then return 3 end
    if have >= med + margin then return 2 end
    return 1
  end
  local v = judge(hp, s.hpMed, s.hpMax)
  local why = "health"
  if type(mp) == "number" and s.mpMax then
    local vm = judge(mp, s.mpMed, s.mpMax)
    if vm < v then v, why = vm, "mana" end
  end
  if (s.deaths > 0 or s.killedYou) and v == 3 then v = 2 end   -- a creature that has killed you is never plain "ready"
  return (v == 3 and W.READY) or (v == 2 and W.FINE) or W.REST, why
end

local VERDICT_TEXT = { ready = "Ready", fine = "Usually fine", rest = "Rest first" }
W.VERDICT_TEXT = VERDICT_TEXT

-- One line about a creature for tooltips and the card: "38% health (worst 61%), 7 fights".
function W.CostLine(s)
  if not s then return nil end
  local parts = { pct(s.hpMed) .. " health (worst " .. pct(s.hpMax) .. ")" }
  if s.mpMed then parts[#parts + 1] = pct(s.mpMed) .. " mana" end
  local tail = plural(s.n, "fight")
  if s.source == "type" then
    tail = tail .. " with " .. (s.ctypeName or "this creature type") .. " at " .. (s.d == 0 and "the same level" or W.DiffText(s.d))
  end
  if s.deaths > 0 then tail = tail .. ", you died in " .. s.deaths
  elseif s.killedYou then tail = tail .. ", it has killed you before" end
  return table.concat(parts, ", ") .. "; " .. tail
end

-- Two at once, as a rough sum of two single fights (no fight with two of them is needed for this).
function W.TwoLine(s)
  if not s or not s.hpMed then return nil end
  local two = s.hpMed * 2
  if two >= 100 then return "two at once: about " .. pct(two) .. " of your health by your single fights (a rough sum), a full health bar or more" end
  return "two at once: about " .. pct(two) .. " of your health by your single fights (a rough sum)"
end

-- Everything the card, the tooltip and /pull check show about a creature. Live: reads your health now.
function W.Card(c)
  if not me or not c then return nil end
  local plevel = W.PlayerLevel()
  local s, why, own = W.Estimate(c, plevel)
  local out = { name = c.name, elite = c.elite, d = W.Diff(c.level, plevel), s = s }
  local hp, mp = W.HealthPct(), W.ManaPct()
  out.hp, out.mp = hp, mp
  if s then
    if s.source == "type" then s.ctypeName = c.ctype end
    out.verdict, out.why = W.Verdict(s, hp, mp)
    out.cost = W.CostLine(s)
    out.two = W.TwoLine(s)
  else
    out.reason = why
    out.own = own or 0
  end
  local m = W.Mob(c, false)
  if m then
    out.adds, out.total = m.adds or 0, #m.fights
  end
  return out
end

function W.CardText(card)
  if not card then return "" end
  local head = card.name .. (card.elite and " (elite)" or "") .. ", " .. W.DiffText(card.d)
  local lines = { head }
  if card.s then
    lines[#lines + 1] = "Your fights: " .. card.cost
    if card.verdict then
      local now_ = "you have " .. pct(card.hp) .. " health" .. (type(card.mp) == "number" and card.s.mpMed and (", " .. pct(card.mp) .. " mana") or "")
      local v = VERDICT_TEXT[card.verdict]
      if card.verdict == W.REST then v = v .. " (" .. card.why .. ")" end
      lines[#lines + 1] = v .. ": " .. now_
    end
    if card.two then lines[#lines + 1] = card.two end
  else
    local have = card.own or 0
    lines[#lines + 1] = "Not enough data: " .. (card.reason == "level" and "its level cannot be read" or have == 0 and "no clean fights with it yet" or (plural(have, "clean fight") .. " near this level, " .. W.MIN_N .. " needed"))
  end
  if (card.adds or 0) > 0 then
    lines[#lines + 1] = plural(card.adds, "pull") .. " brought more than one creature"
  end
  return table.concat(lines, "\n")
end

-- After-fight hint (off by default): when the creature you just fought would need more than you have left.
function W.Hint(f)
  if not me.opts.hint or W.Paused() or inCombat() then return end
  local t = clockNow()
  if t - session.loginAt < W.QUIET or t - session.lastHint < W.HINT_GAP then return end
  local card = W.Card(f.pull)
  if not card or card.verdict ~= W.REST then return end
  session.lastHint = t
  if card.why == "mana" and type(card.mp) == "number" and card.s.mpMax then
    say(pct(card.mp) .. " mana left; your fights with " .. card.name .. " took up to " .. pct(card.s.mpMax) .. " mana: rest first.")
  else
    say(pct(card.hp) .. " health left; your fights with " .. card.name .. " took up to " .. pct(card.s.hpMax) .. ": rest first.")
  end
end

-- Saved variables ------------------------------------------------------------------------------------------------------------
W.DEFAULTS = { widget = true, tooltip = true, hint = false }
local SKIP_KEYS = { group = true, where = true, unknown = true, length = true, adds = true, nokill = true }

local function clampNum(v, lo, hi, int)
  v = num(v)
  if not v then return nil end
  if int then v = math.floor(v) end
  return math.max(lo, math.min(hi, v))
end

function W.SanitizeFight(r)
  if type(r) ~= "table" then return nil end
  local hp = clampNum(r.hp, 0, 100)
  local d = clampNum(r.d, -60, W.SKULL, true)
  -- without your level a fight would match every level: dropped (Pullwise always stores it)
  local lvl = clampNum(r.lvl, 1, 200, true)
  if not hp or not d or not lvl then return nil end
  if d > 60 then d = W.SKULL end
  return { t = clampNum(r.t, 0, 4e9, true) or 0, lvl = lvl, d = d, hp = hp,
    mp = clampNum(r.mp, 0, 100), dur = clampNum(r.dur, 0, W.MAX_FIGHT) or 0, died = r.died == true or nil }
end

-- A fresh, capped copy of the per-character data.
function W.SanitizeChar(v)
  local out = { paused = type(v) == "table" and v.paused == true or nil, opts = {}, mobs = {},
    stats = { fights = 0, used = 0, skipped = {} } }
  if type(v) ~= "table" then
    for k, d in pairs(W.DEFAULTS) do out.opts[k] = d end
    out.opts.margin = W.DEFAULT_MARGIN
    return out
  end
  local o = type(v.opts) == "table" and v.opts or {}
  for k, d in pairs(W.DEFAULTS) do if type(o[k]) == "boolean" then out.opts[k] = o[k] else out.opts[k] = d end end
  out.opts.margin = clampNum(o.margin, 0, W.MARGIN_MAX, true) or W.DEFAULT_MARGIN
  if type(v.stats) == "table" then
    out.stats.fights = clampNum(v.stats.fights, 0, 1e9, true) or 0
    out.stats.used = clampNum(v.stats.used, 0, 1e9, true) or 0
    if type(v.stats.skipped) == "table" then
      for k, n in pairs(v.stats.skipped) do
        if SKIP_KEYS[k] then out.stats.skipped[k] = clampNum(n, 0, 1e9, true) end
      end
    end
  end
  if type(v.mobs) == "table" then
    local list = {}
    for key, m in pairs(v.mobs) do
      if type(key) == "string" and type(m) == "table" then
        local name = clean(m.name)
        local elite = m.elite == true or nil
        local k = name and W.Key(name, elite)
        if k then
          local fights = {}
          if type(m.fights) == "table" then
            for _, r in ipairs(m.fights) do
              local x = W.SanitizeFight(r)
              if x then fights[#fights + 1] = x end
            end
          end
          while #fights > W.MAX_FIGHTS do table.remove(fights, 1) end
          if #fights > 0 or (num(m.adds) or 0) > 0 then
            list[#list + 1] = { k = k, m = { name = name, elite = elite, ctype = clean(m.ctype, 30), fights = fights,
              adds = clampNum(m.adds, 0, 1e6, true) or 0, last = clampNum(m.last, 0, 4e9, true) or 0,
              deaths = clampNum(m.deaths, 0, 1e6, true) } }
          end
        end
      end
    end
    table.sort(list, function(a, b) if a.m.last ~= b.m.last then return a.m.last > b.m.last end return a.k < b.k end)
    for i, e in ipairs(list) do
      if i > W.MAX_MOBS then break end
      if not out.mobs[e.k] then out.mobs[e.k] = e.m end
    end
  end
  return out
end

-- a saved anchor that SetPoint does not know would break building the windows
local ANCHORS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true,
  BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }
function W.SanitizeAccount(v)
  local out = { version = W.VERSION, pos = {} }
  if type(v) == "table" and type(v.pos) == "table" then
    for _, which in ipairs({ "main", "card" }) do
      local p = v.pos[which]
      if type(p) == "table" then
        local x, y = clampNum(p.x, -5000, 5000), clampNum(p.y, -5000, 5000)
        local point = str(p.point)
        if x and y and point and ANCHORS[point] then out.pos[which] = { point = point, x = x, y = y } end
      end
    end
  end
  return out
end

function W.Init()
  PullwiseDB = W.SanitizeAccount(PullwiseDB)
  db = PullwiseDB
  PullwiseCharDB = W.SanitizeChar(PullwiseCharDB)
  me = PullwiseCharDB
  W.db, W.me = db, me
end

-- Tooltip ------------------------------------------------------------------------------------------------------------------
function W.TooltipUnit(tt)
  if not me or not me.opts.tooltip or W.Paused() or inCombat() then return end
  if type(tt) ~= "table" or type(tt.GetUnit) ~= "function" then return end
  local ok, _, unit = pcall(tt.GetUnit, tt)
  unit = ok and str(unit)
  if not unit then return end
  local c = W.ReadCreature(unit)
  if not c then return end
  local card = W.Card(c)
  if not card or not card.s or not tt.AddLine then return end
  local v = card.verdict and (VERDICT_TEXT[card.verdict] .. ". ") or ""
  local r, g, b = 0.56, 0.75, 0.88
  if card.verdict == W.REST then r, g, b = 1, 0.45, 0.35 elseif card.verdict == W.FINE then r, g, b = 1, 0.82, 0.35 end
  tt:AddLine("Pullwise: " .. v .. card.cost, r, g, b, true)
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

-- Status and lists ------------------------------------------------------------------------------------------------------------
local SKIP_TEXT = { group = "in a group", where = "in a battleground, raid or on a flight", unknown = "start or end not readable",
  length = "too short or too long", adds = "more than one creature", nokill = "no kill (you or it got away)" }
W.SKIP_TEXT = SKIP_TEXT

function W.StatusLine()
  local st = me.stats
  local parts = {}
  if W.Paused() then parts[#parts + 1] = "paused on this character" end
  local n, kept = 0, 0
  for _, m in pairs(me.mobs) do n = n + 1; kept = kept + #m.fights end
  parts[#parts + 1] = plural(kept, "clean fight") .. " kept for " .. plural(n, "creature")
  local skipped = 0
  for _, c in pairs(st.skipped) do skipped = skipped + c end
  if skipped > 0 then parts[#parts + 1] = plural(skipped, "fight") .. " not used" end
  parts[#parts + 1] = "margin " .. me.opts.margin .. " points"
  return table.concat(parts, "; ")
end

function W.SkipLines()
  local out = {}
  for _, k in ipairs({ "adds", "group", "nokill", "unknown", "length", "where" }) do
    local c = me.stats.skipped[k] or 0
    if c > 0 then out[#out + 1] = c .. " " .. SKIP_TEXT[k] end
  end
  return out
end

-- Creatures by last fight (or by cost), with their summary at your level.
function W.List(sortBy)
  local plevel = W.PlayerLevel()
  local list = {}
  for key, m in pairs(me.mobs) do
    -- the fights near your level, any difference (the list is an overview; the card compares the same difference)
    local near = {}
    local lo, hi
    for _, r in ipairs(m.fights) do
      if not plevel or not r.lvl or math.abs(r.lvl - plevel) <= W.PLAYER_SPAN then
        near[#near + 1] = r
        if not lo or r.d < lo then lo = r.d end
        if not hi or r.d > hi then hi = r.d end
      end
    end
    list[#list + 1] = { key = key, m = m, s = W.Summary(near), lo = lo, hi = hi }
  end
  table.sort(list, function(a, b)
    if sortBy == "cost" then
      local x, y = a.s.hpMed or -1, b.s.hpMed or -1
      if x ~= y then return x > y end
    end
    if (a.m.last or 0) ~= (b.m.last or 0) then return (a.m.last or 0) > (b.m.last or 0) end
    return a.key < b.key
  end)
  return list
end

function W.ListLine(e)
  local m, s = e.m, e.s
  local name = m.name .. (m.elite and " (elite)" or "")
  if s.n == 0 then
    return name .. ": no clean fights near your level" .. ((m.adds or 0) > 0 and ("; " .. plural(m.adds, "pull") .. " with adds") or "")
  end
  local range = ""
  if e.lo then
    range = " (" .. (e.lo == e.hi and W.DiffText(e.lo) or (W.DiffText(e.lo) .. " to " .. W.DiffText(e.hi))) .. ")"
  end
  local body
  if s.n < W.MIN_N then body = plural(s.n, "fight") .. ", not enough data"
  else
    body = pct(s.hpMed) .. " health (worst " .. pct(s.hpMax) .. ")" .. (s.mpMed and (", " .. pct(s.mpMed) .. " mana") or "") .. ", " .. plural(s.n, "fight")
  end
  if s.deaths > 0 then body = body .. ", " .. plural(s.deaths, "death") end
  if (m.adds or 0) > 0 then body = body .. ", " .. plural(m.adds, "pull") .. " with adds" end
  return name .. range .. ": " .. body
end

-- Finds a creature record by (part of) its name: exact match first, then a single prefix, then a single substring.
function W.Find(text)
  text = trim(text):lower()
  if text == "" then return nil end
  local hits = {}
  -- exact name first (a creature and its elite namesake are both exact: then it asks)
  for key, m in pairs(me.mobs) do if m.name:lower() == text then hits[#hits + 1] = key end end
  if #hits == 0 then
    for key, m in pairs(me.mobs) do if m.name:lower():sub(1, #text) == text then hits[#hits + 1] = key end end
  end
  if #hits == 0 then
    for key, m in pairs(me.mobs) do if m.name:lower():find(text, 1, true) then hits[#hits + 1] = key end end
  end
  table.sort(hits)
  if #hits == 1 then return hits[1], me.mobs[hits[1]] end
  return nil, nil, hits
end
-- "Kobold Miner, Kobold Miner (elite)": names for a "which one?" answer (keys are lower case and carry "|elite")
function W.HitNames(hits, max)
  local out = {}
  for i = 1, math.min(max, #hits) do
    local m = me.mobs[hits[i]]
    out[#out + 1] = m and (m.name .. (m.elite and " (elite)" or "")) or "?"
  end
  return table.concat(out, ", ") .. (#hits > max and ", ..." or "")
end

-- State changes ----------------------------------------------------------------------------------------------------------
function W.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.fight, session.closing = nil, nil
    if W.HideAll then W.HideAll() end
    say("paused on this character: no learning, card or tooltip lines. /pull on to resume.")
  else
    say("on: learning from your solo fights.")
    W.Snapshot()
    if W.Refresh then W.Refresh() end
  end
end

function W.OnCombat(on)
  if on then
    if W.HideForCombat then W.HideForCombat() end
    W.OnFightStart()
  else
    W.OnFightEnd()
    if W.Refresh then W.Refresh() end
  end
end

-- Slash ------------------------------------------------------------------------------------------------------------------
W.HELP = {
  "/pull - the window: your target, every creature you have fought and what it cost   /pull status",
  "/pull check - your current target in chat   /pull who <creature> - one creature   /pull forget <creature>",
  "/pull margin <0-50> - health and mana points kept spare on top of the cost (now %d)",
  "/pull card | tooltip | hint on|off - the target card, the tooltip line, the line after a fight that leaves you short",
  "/pull test - a sample card   /pull clear - forget everything on this character   /pull off | on - pause or resume",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function W.Sample()
  return { name = "Venomtail Scorpid", d = 1, hp = 55, mp = 70, verdict = W.REST, why = "health",
    s = { n = 7, deaths = 0, hpMed = 38, hpMax = 61, mpMed = 22, source = "creature" },
    cost = "38% health (worst 61%), 22% mana; 7 fights", two = "two at once: about 76% of your health by your single fights (a rough sum)",
    adds = 2, total = 9 }
end

function W.Slash(input)
  if not me then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "widget" then cmd = "card" end
  if cmd == "off" or cmd == "pause" then W.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then W.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then
    for _, l in ipairs(W.HELP) do say(l:find("%%d") and l:format(me.opts.margin) or l) end
  elseif cmd == "status" then
    say(W.StatusLine() .. ".")
    local skips = W.SkipLines()
    if #skips > 0 then say("not used: " .. table.concat(skips, ", ") .. ".") end
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    if W.Toggle then W.Toggle() else say(W.StatusLine() .. ".") end
  elseif cmd == "check" then
    if inCombat() then say("after combat."); return end
    local c = W.ReadCreature("target")
    if not c then say("target a living hostile creature first."); return end
    for line in W.CardText(W.Card(c)):gmatch("[^\n]+") do say(line) end
  elseif cmd == "who" then
    local key, m, hits = W.Find(arg)
    if not key then
      if hits and #hits > 1 then say("which one? " .. W.HitNames(hits, 8))
      else say(trim(arg) == "" and "usage: /pull who <creature>" or ("no fights with \"" .. trim(arg) .. "\" recorded.")) end
      return
    end
    local list = W.List()
    for _, e in ipairs(list) do if e.key == key then say(W.ListLine(e) .. "."); return end end
  elseif cmd == "forget" then
    local key, m, hits = W.Find(arg)
    if not key then
      if hits and #hits > 1 then say("which one? " .. W.HitNames(hits, 8))
      else say(trim(arg) == "" and "usage: /pull forget <creature>" or ("no fights with \"" .. trim(arg) .. "\" recorded.")) end
      return
    end
    me.mobs[key] = nil
    say("forgot " .. m.name .. ".")
    if W.Changed then W.Changed() end
  elseif cmd == "clear" then
    if larg == "confirm" or (session.clearAsk and clockNow() - session.clearAsk <= 10) then
      session.clearAsk = nil
      me.mobs = {}
      me.stats = { fights = 0, used = 0, skipped = {} }
      say("all fights on this character forgotten.")
      if W.Changed then W.Changed() end
    else
      session.clearAsk = clockNow()
      say("this forgets every fight on this character. Type /pull clear again within 10 s to confirm.")
    end
  elseif cmd == "margin" then
    local n = tonumber(arg)
    if not n then say("margin is " .. me.opts.margin .. " points. /pull margin <0-50>"); return end
    me.opts.margin = math.max(0, math.min(W.MARGIN_MAX, math.floor(n)))
    say("margin " .. me.opts.margin .. " points.")
    if W.Refresh then W.Refresh() end
  elseif cmd == "test" then
    if inCombat() then say("after combat."); return end
    if W.ShowCard then W.ShowCard(W.Sample(), true) else say(W.CardText(W.Sample())) end
  elseif cmd == "card" or cmd == "tooltip" or cmd == "hint" then
    local key = cmd == "card" and "widget" or cmd
    me.opts[key] = onOff(larg, me.opts[key])
    say(cmd .. " " .. (me.opts[key] and "on" or "off") .. ".")
    if key == "widget" then
      session.widgetClosed = false
      if W.Refresh then W.Refresh() end
    end
  else
    for _, l in ipairs(W.HELP) do say(l:find("%%d") and l:format(me.opts.margin) or l) end
  end
end

-- /pull is claimed only at login and only if no other addon (a boss mod's pull timer) uses it; /pullwise always.
function W.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "PULLWISE" then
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
  SLASH_PULLWISE1 = "/pullwise"
  if claim and SLASH_PULLWISE2 == nil and not W.SlashTaken("/pull") then SLASH_PULLWISE2 = "/pull" end
  W.cmd = (SLASH_PULLWISE2 == "/pull") and "/pull" or "/pullwise"
  SlashCmdList.PULLWISE = W.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
W.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_DEAD",
  "PLAYER_TARGET_CHANGED", "UNIT_HEALTH", "UNIT_MAXHEALTH", "UNIT_POWER_UPDATE", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_LEVEL_UP" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local pendingRefresh = false
local function softRefresh()
  if pendingRefresh then return end
  pendingRefresh = true
  after(0.5, function()
    pendingRefresh = false
    if not inCombat() and W.Refresh then W.Refresh() end
  end)
end

function W.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Pullwise" then return end
    W.Init()
    W.RegisterSlash(false)
    W.HookTooltip()
    if W.InitUI then W.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = call(api("InCombatLockdown")) == true
    session.fight = nil          -- a /reload in combat: the start of this fight is unknown
    session.loginAt = clockNow()
    W.RegisterSlash(true)
    W.Snapshot()
  elseif event == "PLAYER_REGEN_DISABLED" then W.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then W.OnCombat(false)
  elseif event == "PLAYER_DEAD" then W.OnDeath()
  elseif event == "PLAYER_TARGET_CHANGED" then if not W.Paused() then W.OnTarget() end
  elseif event == "UNIT_HEALTH" or event == "UNIT_MAXHEALTH" or event == "UNIT_POWER_UPDATE" then
    local unit = ...
    if isSecret(unit) or unit ~= "player" or inCombat() or W.Paused() then return end
    W.Snapshot()
    softRefresh()
  elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then
    if W.Paused() then return end
    local msg = ...
    W.OnKill(msg)
  elseif event == "PLAYER_LEVEL_UP" then
    if not inCombat() then softRefresh() end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(W.OnEvent, ...)
  if not ok and W.debug then say("error: " .. tostring(err)) end
end)
