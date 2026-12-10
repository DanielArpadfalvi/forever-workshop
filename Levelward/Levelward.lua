-- Levelward: stay at the level you chose.
-- WoW: Forever has no Experience Eliminator: a twink at 19, 29 or 39, or a player waiting for a friend, cannot turn
-- experience off. One quest turn-in too many and the level is gone for good. Levelward keeps an XP budget:
-- * you set a level cap (/lvw cap 19 = stay at 19); it shows how much XP you can still take ("room");
-- * at the quest turn-in it reads the quest's XP and covers the Complete button when the quest would take you past the
--   cap ("Keep the quest" closes the window, "Turn in anyway" needs a second click);
-- * it lists the quests in your log that are safe, and the largest set of finished quests you can still hand in;
-- * it learns what your kills, battlegrounds and discoveries give and says (out of combat, once) when the room is
--   down to a few kills;
-- * if a level comes anyway, it notes what gave the XP.
-- Out-of-combat quest and XP APIs only: no combat log, nothing sent, nothing automated.
Levelward = {}
local L = Levelward
L.VERSION = "0.1.2"
L.MAX_LOG = 40            -- XP gains kept per character
L.MATCH_WAIT = 2          -- seconds an XP change waits for the message that explains it
L.CONFIRM_WINDOW = 5      -- seconds the "click again" of Turn in anyway stays armed
L.KILL_BANDS = 3          -- warn when the room is down to this many kills
L.FRACTIONS = { 0.25, 0.10 }   -- and at these shares of the level's XP

-- Experience needed for each level (level -> XP to the next). The original game's table; the Forever client may
-- differ, so every value read from the game (UnitXPMax) replaces it and is marked exact.
L.XP_TABLE = {
  400, 900, 1400, 2100, 2800, 3600, 4500, 5400, 6500, 7600, 8800, 10100, 11400, 12900, 14400, 16000, 17700, 19400, 21300,
  23200, 25200, 27300, 29400, 31700, 34000, 36400, 38900, 41400, 44300, 47400, 50800, 54500, 58600, 62800, 67100, 71600,
  76100, 80800, 85700, 90700, 95800, 101000, 106300, 111800, 117500, 123200, 129100, 135100, 141200, 147500, 153900,
  160400, 167100, 173900, 180800, 187900, 195000, 202300, 209800,
}

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
L.isSecret, L.str, L.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
L.call = call

local db, me
local session = { combat = false, pending = {}, tags = {}, cur = nil, toldEntry = nil, bgXP = 0 }
L.session = session

local function now() return (time and time()) or 0 end
local function clockNow() return (GetTime and num(GetTime())) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff7fb0e0Levelward:|r " .. msg) end end
L.say = say
function L.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
L.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
L.after = after
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
L.plural = plural

-- 12345 -> "12,345"
function L.Num(n)
  n = num(n)
  if not n then return "?" end
  local neg = n < 0
  local s = tostring(math.floor(math.abs(n) + 0.5))
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return (neg and "-" or "") .. out
end

-- The player -------------------------------------------------------------------------------------------------------------
function L.Level() return num(call(UnitLevel, "player")) end
function L.XP() return num(call(UnitXP, "player")) end
function L.XPMax() return num(call(UnitXPMax, "player")) end
function L.Rested() return num(call(GetXPExhaustion)) or 0 end

function L.XPDisabled()
  return call(IsXPUserDisabled) == true
end

function L.AtMaxLevel()
  local G = GameRulesUtil
  if G and G.IsPlayerAtEffectiveMaxLevel then
    local r = call(G.IsPlayerAtEffectiveMaxLevel)
    if r ~= nil and not isSecret(r) then return r == true end
  end
  if IsPlayerAtEffectiveMaxLevel then
    local r = call(IsPlayerAtEffectiveMaxLevel)
    if r ~= nil and not isSecret(r) then return r == true end
  end
  local lvl, max = L.Level(), num(call(GetMaxPlayerLevel))
  return lvl ~= nil and max ~= nil and lvl >= max
end

function L.CharKey()
  local name = str(call(UnitName, "player")) or "?"
  local realm = str(call(GetRealmName)) or ""
  return name .. "-" .. realm, name
end

-- XP to the next level from a level: the value seen in the game, else the table.
function L.LevelXP(level)
  level = num(level)
  if not level then return nil, false end
  local seen = db and db.xpTable and num(db.xpTable[level])
  if seen and seen > 0 then return seen, true end
  local t = L.XP_TABLE[level]
  if t then return t, false end
  return nil, false
end

-- Remembers the current level's XP (the table is account-wide: every character teaches it).
function L.LearnLevelXP()
  local lvl, max = L.Level(), L.XPMax()
  if db and lvl and max and max > 0 then db.xpTable[lvl] = max end
end

-- The budget ------------------------------------------------------------------------------------------------------------
-- reason: "nocap", "xpoff", "maxlevel", "above" (already past the cap), "at" (at the cap), "below" (levels to go),
--         "unknown" (XP unreadable).
-- room: XP you can still gain and remain at (or below) the cap. safe: room minus your margin.
function L.State()
  local s = { cap = me and me.cap, margin = me and me.margin or 0 }
  s.level, s.xp, s.max, s.rested = L.Level(), L.XP(), L.XPMax(), L.Rested()
  if not s.cap then s.reason = "nocap"; return s end
  if L.XPDisabled() then s.reason = "xpoff"; return s end
  if not s.level then s.reason = "unknown"; return s end
  if s.level > s.cap then s.reason = "above"; return s end
  if L.AtMaxLevel() then s.reason = "maxlevel"; return s end
  if not (s.xp and s.max and s.max > 0) then s.reason = "unknown"; return s end
  local room = s.max - s.xp - 1
  s.exact = true
  if s.level < s.cap then
    s.reason = "below"
    for l = s.level + 1, s.cap do
      local need, exact = L.LevelXP(l)
      if not need then s.reason = "unknown"; s.room = nil; return s end
      room = room + need
      if not exact then s.exact = false end
    end
  else
    s.reason = "at"
  end
  s.room = math.max(0, room)
  s.safe = math.max(0, s.room - (num(s.margin) or 0))
  s.active = true
  return s
end

-- What would a gain of xp do? "ok", "margin" (stays at the cap but eats into your margin), "ding" (past the cap),
-- "unknown" (no XP value), "free" (no active guard).
function L.Judge(xp, s)
  s = s or L.State()
  if not s.active then return "free" end
  xp = num(xp)
  if not xp then return "unknown" end
  if xp <= 0 then return "ok" end
  if xp > s.room then return "ding" end
  if xp > s.safe then return "margin" end
  return "ok"
end

function L.Blocks(verdict) return verdict == "ding" or verdict == "margin" end

-- Kills, quests and battlegrounds in terms of the room ----------------------------------------------------------------------
-- The last mob you killed: { name, xp } (per character, cleared when your level changes).
function L.LastKill()
  local k = me and me.lastKill
  if k and num(k.xp) and k.xp > 0 and k.lvl == L.Level() then return k end
  return nil
end

function L.KillsLeft(s)
  s = s or L.State()
  local k = L.LastKill()
  if not (s.active and k) then return nil end
  return math.floor(s.room / k.xp)
end

-- Text -------------------------------------------------------------------------------------------------------------------
function L.RoomText(s)
  s = s or L.State()
  if s.reason == "nocap" then return "no level cap set (/lvw cap <level>)" end
  if s.reason == "xpoff" then return "experience is turned off for this character: nothing to guard" end
  if s.reason == "maxlevel" then return "you are at the maximum level: nothing to guard" end
  if s.reason == "above" then return string.format("you are level %d, above your cap of %d (/lvw cap %d to keep this level)", s.level, s.cap, s.level) end
  if s.reason == "unknown" then return "experience cannot be read right now" end
  local about = s.exact and "" or "about "
  local where = s.reason == "at" and string.format("at %d", s.cap) or string.format("before you pass %d", s.cap)
  local line = string.format("%s%s XP of room %s", about, L.Num(s.room), where)
  if (num(s.margin) or 0) > 0 then line = line .. string.format(" (%s after your %s margin)", L.Num(s.safe), L.Num(s.margin)) end
  local kills = L.KillsLeft(s)
  local k = L.LastKill()
  if kills and k then line = line .. string.format(", about %s of %s", plural(kills, "kill"), k.name or "your last mob") end
  return line
end

function L.StatusLine()
  local s = L.State()
  local parts = { L.RoomText(s) }
  if s.active and s.rested > 0 then parts[#parts + 1] = "rested bonus " .. L.Num(s.rested) .. " (kills give more)" end
  if me.broken then parts[#parts + 1] = "|cffff7060cap passed on " .. L.stamp(me.broken.t) .. "|r" end
  if not db.opts.block then parts[#parts + 1] = "block off" end
  if L.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, "; ") .. "."
end

local function stamp(t) return (date and t and date("%Y-%m-%d %H:%M", t)) or "" end
L.stamp = stamp

local SRC = { quest = "quest", kill = "kill", explore = "discovery", bg = "battleground", other = "other" }
function L.SourceName(src) return SRC[src] or tostring(src or "other") end

-- The quest turn-in guard ----------------------------------------------------------------------------------------------------
function L.RewardXP() return num(call(GetRewardXP)) end

function L.OnQuestComplete()
  if not me then return end
  local qid = num(call(GetQuestID))
  if qid and qid <= 0 then qid = nil end
  local open = session.cur
  if open and not open.turned and not open.closed and open.qid == qid then
    L.Recheck(open)
    return open
  end
  local cur = { qid = qid, title = str(call(GetTitleText)), opened = clockNow(), t = now() }
  cur.xp = L.RewardXP()
  if qid and cur.xp then me.questXP[qid] = cur.xp end
  session.cur = cur
  L.Evaluate(cur)
  L.Decide(cur, true)
  return cur
end

function L.Evaluate(cur)
  cur.s = L.State()
  cur.verdict = L.Judge(cur.xp, cur.s)
  -- no XP value while the room is small: worth a note, never a block
  if cur.verdict == "unknown" and cur.s.active and cur.s.room < (cur.s.max or 0) * 0.25 then cur.note = true end
  return cur.verdict
end

function L.Recheck(cur)
  cur = cur or session.cur
  if not cur or cur.turned or cur.closed then return end
  cur.xp = L.RewardXP() or cur.xp
  local before = cur.verdict
  L.Evaluate(cur)
  if cur.verdict ~= before then L.Decide(cur, false) end
end

-- Show, block or just note. first: the window just opened (sound only then).
function L.Decide(cur, first)
  if not cur then return end
  local problem = L.Blocks(cur.verdict)
  if L.Paused() then cur.blocked = false; return end
  if inCombat() then
    cur.blocked = false
    if first and problem then say(L.GuardLine(cur)) end
    return
  end
  cur.blocked = problem and db.opts.block and not cur.override or false
  if problem then
    if cur.told ~= cur.verdict then
      cur.told = cur.verdict
      if db.opts.auto and L.ShowGuard then L.ShowGuard(cur) else say(L.GuardLine(cur)) end
      if first and db.opts.sound and PlaySound then call(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
    end
  else
    cur.told = nil
    if L.HideGuard then L.HideGuard() end
    if cur.note and first and db.opts.warn then say(L.GuardLine(cur)) end
  end
  L.Changed("guard")
end

function L.GuardLine(cur)
  local q = cur.title or (cur.qid and ("quest " .. cur.qid)) or "this quest"
  local s = cur.s or L.State()
  if cur.verdict == "ding" then
    return string.format("%s gives %s XP, but you have %s of room: turning it in takes you past level %d.", q, L.Num(cur.xp), L.Num(s.room), s.cap)
  elseif cur.verdict == "margin" then
    return string.format("%s gives %s XP: you stay at %d, but only %s XP would be left (your margin is %s).",
      q, L.Num(cur.xp), s.cap, L.Num(s.room - cur.xp), L.Num(s.margin))
  elseif cur.verdict == "unknown" then
    return string.format("%s: the game does not say how much XP it gives, and you have %s of room. Check before you complete.", q, L.Num(s.room))
  end
  return string.format("%s gives %s XP: safe (%s left).", q, L.Num(cur.xp or 0), L.Num((s.room or 0) - (cur.xp or 0)))
end

-- "Turn in anyway": the first click arms, a second click within a few seconds unblocks.
function L.Override(cur)
  cur = cur or session.cur
  if not cur then return false end
  local t = clockNow()
  if cur.armed and t - cur.armed <= L.CONFIRM_WINDOW then
    cur.override, cur.blocked, cur.armed = true, false, nil
    L.Changed("guard")
    return true
  end
  cur.armed = t
  L.Changed("guard")
  return false
end

-- "Keep the quest": closes the window; the quest stays in the log.
function L.KeepQuest()
  local cur = session.cur
  if cur then cur.kept = true; me.saves = (me.saves or 0) + 1 end
  if CloseQuest then call(CloseQuest) end
end

function L.OnQuestFinished()
  local cur = session.cur
  if L.HideGuard then L.HideGuard() end
  if cur and not cur.turned then
    cur.closed = true
    session.cur = nil
  end
  L.Changed("guard")
end

-- QUEST_TURNED_IN: questID, xpReward, moneyReward.
function L.OnTurnedIn(qid, xp)
  qid, xp = num(qid), num(xp)
  local cur = session.cur
  if cur and qid and cur.qid == qid then
    cur.turned = true
    if cur.blocked and not cur.override then cur.whileBlocked = true end
    session.cur = nil
    if L.HideGuard then L.HideGuard() end
  end
  if qid then me.questXP[qid] = nil end
  if xp and xp > 0 then
    local title = cur and cur.qid == qid and cur.title or nil
    if not title and qid and C_QuestLog and C_QuestLog.GetTitleForQuestID then title = str(call(C_QuestLog.GetTitleForQuestID, qid)) end
    L.Tag("quest", xp, title or (qid and ("quest " .. qid)))
  end
  L.Changed("guard")
end

-- XP bookkeeping ------------------------------------------------------------------------------------------------------------
-- Every XP change is matched with the message that explains it (quest, kill, discovery); unmatched gains count as
-- "battleground" inside one and "other" elsewhere.
function L.Snapshot()
  session.lvl, session.xp, session.max = L.Level(), L.XP(), L.XPMax()
end

function L.OnXPUpdate()
  if not me then return end
  local lvl, xp, max = L.Level(), L.XP(), L.XPMax()
  if not (lvl and xp and max) then return end
  local gain
  if session.lvl and session.xp then
    if lvl == session.lvl then gain = xp - session.xp
    elseif lvl == session.lvl + 1 and session.max then gain = (session.max - session.xp) + xp end
  end
  session.lvl, session.xp, session.max = lvl, xp, max
  L.LearnLevelXP()
  if gain and gain > 0 then
    -- a message that already arrived?
    for i, tag in ipairs(session.tags) do
      if (tag.xp == gain or tag.alt == gain) and clockNow() - tag.at <= L.MATCH_WAIT then
        table.remove(session.tags, i)
        L.Record(tag.src, gain, tag.what)
        L.AfterGain()
        return
      end
    end
    local p = { xp = gain, at = clockNow(), bg = L.InBattleground() }   -- where it happened, not where it settles
    session.pending[#session.pending + 1] = p
    after(L.MATCH_WAIT + 0.1, function() L.Settle(p) end)
  end
  L.AfterGain()
end

-- An explaining message: matches a pending XP change, else waits for it.
-- alt: a second amount that also explains it (the kill XP plus a rested bonus the message lists separately).
function L.Tag(src, xp, what, alt)
  xp, alt = num(xp), num(alt)
  if not xp or xp <= 0 then return end
  for i, p in ipairs(session.pending) do
    if p.xp == xp or (alt and p.xp == alt) then
      table.remove(session.pending, i)
      p.done = true
      L.Record(src, p.xp, what)
      return
    end
  end
  session.tags[#session.tags + 1] = { src = src, xp = xp, alt = alt, what = what, at = clockNow() }
  -- tags that never meet an XP change are dropped after a while
  for i = #session.tags, 1, -1 do if clockNow() - session.tags[i].at > 10 then table.remove(session.tags, i) end end
end

function L.Settle(p)
  if p.done then return end
  for i, x in ipairs(session.pending) do if x == p then table.remove(session.pending, i) break end end
  p.done = true
  L.Record(p.bg and "bg" or "other", p.xp)
end

function L.Record(src, xp, what)
  if not me then return end
  local e = { t = now(), src = src, xp = xp, what = what, lvl = L.Level() }
  table.insert(me.log, 1, e)
  while #me.log > L.MAX_LOG do table.remove(me.log) end
  if src == "kill" and what then
    me.lastKill = { name = what, xp = xp, lvl = e.lvl }
  elseif src == "bg" then
    session.bgXP = (session.bgXP or 0) + xp
  end
  L.Changed("xp")
end

-- After any change: room warnings (out of combat; in combat they wait).
function L.AfterGain()
  if inCombat() then session.warnPending = true; return end
  L.CheckWarnings()
  L.SaveAlt()
  L.Changed("xp")
end

-- Warnings: once per band and level. Bands: a few kills left, 25% and 10% of the level.
function L.Bands(s)
  local out = {}
  if not s.active then return out end
  local k = L.LastKill()
  if k and s.room <= k.xp * L.KILL_BANDS then out[#out + 1] = "kills" end
  for _, f in ipairs(L.FRACTIONS) do
    if s.max and s.reason == "at" and s.room <= s.max * f then out[#out + 1] = "f" .. math.floor(f * 100) end
  end
  return out
end

function L.CheckWarnings()
  if not me or L.Paused() then return end
  local s = L.State()
  me.told = me.told or {}
  if not s.active then return end
  local key = s.cap .. ":" .. (s.level or 0)
  if me.told.key ~= key then me.told = { key = key } end
  local bands = L.Bands(s)
  local new
  for _, b in ipairs(bands) do
    if not me.told[b] then me.told[b] = true; new = b end
  end
  -- the room grew again (a new cap, a margin change): bands that no longer apply can warn again
  local active = {}
  for _, b in ipairs(bands) do active[b] = true end
  for b in pairs(me.told) do if b ~= "key" and not active[b] then me.told[b] = nil end end
  if new and db.opts.warn then
    local line = "only " .. L.RoomText(s) .. "."
    if s.rested > 0 then line = line .. " You are rested: kills give extra XP." end
    say(line)
    if db.opts.sound and PlaySound then call(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
  end
  return new
end

-- A level came: if it passed the cap, say what gave the XP (once).
function L.OnLevelUp(newLevel)
  newLevel = num(newLevel)
  if not me then return end
  local levelAt = now()
  -- an XP change no message explains is only recorded after MATCH_WAIT (as battleground or other): wait for it, so the
  -- line names the gain that gave the level and not an older one
  after(L.MATCH_WAIT + 0.5, function()
    L.LearnLevelXP()
    L.SaveAlt()
    local cap = me.cap
    if cap and newLevel and newLevel > cap and not L.XPDisabled() then
      local last = me.log[1]
      if last and (num(last.t) or 0) < levelAt - 5 then last = nil end   -- from before this level: not the cause
      me.broken = { t = now(), level = newLevel, cap = cap, src = last and last.src, what = last and last.what, xp = last and last.xp }
      local line = string.format("you reached level %d (cap %d).", newLevel, cap)
      if last then line = line .. string.format(" Last XP: %s %s(%s).", L.SourceName(last.src), last.what and ("'" .. last.what .. "' ") or "", L.Num(last.xp)) end
      line = line .. " /lvw cap " .. newLevel .. " keeps this level."
      if L.Paused() then return end
      if inCombat() then session.pendingSay = line else say(line) end
    end
    L.Changed("level")
  end)
end

-- Chat messages that explain XP ------------------------------------------------------------------------------------------------
-- A WoW format string ("%s dies, you gain %d experience.") as a Lua pattern with captures.
function L.Pattern(fmt)
  fmt = str(fmt)
  if not fmt then return nil end
  local p = fmt:gsub("%%%d?%$?([sd])", "\001%1")
  p = p:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("\001s", "(.+)"):gsub("\001d", "(%%d+)")
  return "^" .. p
end

L.KILL_FORMATS = { "COMBATLOG_XPGAIN_EXHAUSTION1", "COMBATLOG_XPGAIN_EXHAUSTION2", "COMBATLOG_XPGAIN_FIRSTPERSON" }
L.KILL_FALLBACK = { "^(.+) dies, you gain (%d+) experience" }
L.EXPLORE_FALLBACK = { "^Discovered (.+): (%d+) experience gained" }

function L.KillPatterns()
  if session.killPats then return session.killPats end
  local out = {}
  for _, g in ipairs(L.KILL_FORMATS) do
    local p = L.Pattern(rawget(_G, g))
    if p then out[#out + 1] = p end
  end
  for _, p in ipairs(L.KILL_FALLBACK) do out[#out + 1] = p end
  session.killPats = out
  return out
end

function L.ExplorePatterns()
  if session.explorePats then return session.explorePats end
  local out = {}
  local p = L.Pattern(rawget(_G, "ERR_ZONE_EXPLORED_XP"))
  if p then out[#out + 1] = p end
  for _, x in ipairs(L.EXPLORE_FALLBACK) do out[#out + 1] = x end
  session.explorePats = out
  return out
end

-- "Kobold Vermin dies, you gain 45 experience." -> "Kobold Vermin", 45
-- "... you gain 90 experience. (+45 exp Rested bonus)" -> name, 90, 45 (the bonus, in case the bar adds it on top)
function L.ParseKill(msg)
  msg = str(msg)
  if not msg then return nil end
  for _, p in ipairs(L.KillPatterns()) do
    local name, xp, extra = msg:match(p)
    if name and tonumber(xp) then
      local bonus = extra and tonumber(tostring(extra):match("(%d+)"))
      return name, tonumber(xp), bonus
    end
  end
  return nil
end

function L.ParseExplore(msg)
  msg = str(msg)
  if not msg then return nil end
  for _, p in ipairs(L.ExplorePatterns()) do
    local name, xp = msg:match(p)
    if name and tonumber(xp) then return name, tonumber(xp) end
  end
  return nil
end

function L.OnKillMessage(msg)
  local name, xp, bonus = L.ParseKill(msg)
  if name then L.Tag("kill", xp, name, bonus and (xp + bonus)) end
end

function L.OnSystemMessage(msg)
  local name, xp = L.ParseExplore(msg)
  if name then L.Tag("explore", xp, name) end
end

-- Instances -------------------------------------------------------------------------------------------------------------------
function L.InstanceType()
  local inside, kind = call(IsInInstance)
  if isSecret(inside) or isSecret(kind) then return nil end
  if inside then return str(kind) end
  return nil
end
function L.InBattleground() return L.InstanceType() == "pvp" end

-- Entering a battleground or dungeon with little room: one line (the battleground with what the last one gave).
function L.OnEnterWorld()
  if not me then return end
  local kind = L.InstanceType()
  local was = session.instance
  session.instance = kind
  -- the first loading screen after login is only noted: quiet login
  if not session.seenWorld then session.seenWorld = true; return end
  if was == "pvp" and kind ~= "pvp" then
    if (session.bgXP or 0) > 0 then me.bgXP = session.bgXP end
    session.bgXP = 0
  elseif kind == "pvp" and was ~= "pvp" then
    session.bgXP = 0     -- a new match counts from zero
  end
  if kind == was or L.Paused() or not db.opts.warn then return end
  local s = L.State()
  if not s.active then return end
  local line
  if kind == "pvp" and num(me.bgXP) and me.bgXP > s.safe then
    line = string.format("your last battleground gave %s XP; you have %s of room.", L.Num(me.bgXP), L.Num(s.room))
  elseif kind == "party" or kind == "raid" then
    local k = L.LastKill()
    if s.max and s.room < s.max * 0.25 then
      line = "dungeon kills give XP too: " .. L.RoomText(s) .. "."
    elseif k and s.room <= k.xp * 10 then
      line = "dungeon kills give XP too: " .. L.RoomText(s) .. "."
    end
  end
  if line then
    if inCombat() then session.pendingSay = line else say(line) end
  end
end

-- The quest log ------------------------------------------------------------------------------------------------------------------
-- Every quest in the log: { id, title, index }.
function L.LogQuests()
  local out = {}
  local Q = C_QuestLog
  if Q and Q.GetNumQuestLogEntries and Q.GetInfo then
    local n = num((call(Q.GetNumQuestLogEntries))) or 0
    for i = 1, math.min(n, 200) do
      local info = call(Q.GetInfo, i)
      if type(info) == "table" and not info.isHeader then
        local id = num(info.questID)
        if id and id > 0 then out[#out + 1] = { id = id, title = str(info.title), index = i } end
      end
    end
    return out
  end
  if GetNumQuestLogEntries and GetQuestLogTitle then
    local n = num((call(GetNumQuestLogEntries))) or 0
    for i = 1, math.min(n, 200) do
      local title, _, _, isHeader, _, _, _, id = call(GetQuestLogTitle, i)
      id = num(id)
      if not isHeader and id and id > 0 then out[#out + 1] = { id = id, title = str(title), index = i } end
    end
  end
  return out
end

function L.IsComplete(qid, index)
  if C_QuestLog and C_QuestLog.IsComplete then return call(C_QuestLog.IsComplete, qid) == true end
  if index and GetQuestLogTitle then
    local _, _, _, _, _, done = call(GetQuestLogTitle, index)
    return done == 1 or done == true
  end
  return false
end

-- XP a log quest gives: GetQuestLogRewardXP(questID) on the 12.x client; the classic one reads the selected quest.
function L.LogXP(q)
  local xp
  if SelectQuestLogEntry and GetQuestLogSelection and q.index then
    -- older clients read the selected quest whatever the argument: select it first, then put the selection back
    local prev = num(call(GetQuestLogSelection))
    call(SelectQuestLogEntry, q.index)
    xp = num(call(GetQuestLogRewardXP, q.id))
    if prev and prev ~= q.index then call(SelectQuestLogEntry, prev) end
  else
    xp = num(call(GetQuestLogRewardXP, q.id))
  end
  if xp then return xp end
  return num(me.questXP[q.id])
end

-- The quest giver's offer: its XP is remembered for the log list (in case the log cannot tell).
function L.OnQuestDetail()
  if not me then return end
  local qid = num(call(GetQuestID))
  local xp = L.RewardXP()
  if qid and qid > 0 and xp then me.questXP[qid] = xp end
end

-- Rows: { id, title, xp, complete, verdict }. Finished quests first, then by XP.
function L.QuestRows(s)
  s = s or L.State()
  local rows = {}
  for _, q in ipairs(L.LogQuests()) do
    local xp = L.LogXP(q)
    rows[#rows + 1] = { id = q.id, title = q.title, xp = xp, complete = L.IsComplete(q.id, q.index), verdict = L.Judge(xp, s) }
  end
  table.sort(rows, function(a, b)
    if (a.complete and 1 or 0) ~= (b.complete and 1 or 0) then return a.complete and true or false end
    local ax, bx = a.xp or math.huge, b.xp or math.huge
    if ax ~= bx then return ax < bx end
    return (a.title or "") < (b.title or "")
  end)
  return rows
end

-- The most finished quests you can hand in without passing the cap: smallest XP first (that gives the largest count).
-- Quests without a known XP value are never picked.
function L.BestSet(rows, budget)
  budget = num(budget) or 0
  local pick, total = {}, 0
  local list = {}
  for _, r in ipairs(rows or {}) do if r.complete and num(r.xp) then list[#list + 1] = r end end
  table.sort(list, function(a, b) if a.xp ~= b.xp then return a.xp < b.xp end return (a.title or "") < (b.title or "") end)
  for _, r in ipairs(list) do
    if total + r.xp <= budget then pick[#pick + 1] = r; total = total + r.xp end
  end
  return pick, total
end

-- Characters (account-wide overview) ----------------------------------------------------------------------------------------------
function L.SaveAlt()
  if not (db and me) then return end
  local key, name = L.CharKey()
  local s = L.State()
  local _, cls = call(UnitClass, "player")
  db.chars[key] = { name = name, realm = str(call(GetRealmName)), class = str(cls), level = s.level, cap = me.cap,
    room = s.active and s.room or nil, reason = s.reason, t = now(), broken = me.broken and true or nil }
end

function L.AltRows()
  local rows = {}
  for key, c in pairs(db.chars) do if type(c) == "table" then rows[#rows + 1] = { key = key, c = c } end end
  table.sort(rows, function(a, b) return (a.c.t or 0) > (b.c.t or 0) end)
  return rows
end

function L.AltLine(c)
  local line = (c.name or "?") .. " " .. (c.level and ("(" .. c.level .. ")") or "")
  if not c.cap then return line .. ": no cap" end
  line = line .. ": cap " .. c.cap
  if c.room then line = line .. ", " .. L.Num(c.room) .. " XP of room" elseif c.reason == "above" then line = line .. ", above the cap" end
  if c.broken then line = line .. ", |cffff7060passed once|r" end
  return line
end

-- Settings ---------------------------------------------------------------------------------------------------------------------------
function L.SetCap(arg)
  arg = str(arg) and arg:lower() or ""
  local lvl = L.Level()
  if arg == "off" or arg == "none" then
    me.cap = nil
    say("no level cap: nothing is guarded on this character.")
  elseif arg == "" then
    say(me.cap and ("cap " .. me.cap .. ": " .. L.RoomText() .. ".") or "usage: /lvw cap <level> | here | off")
    return
  else
    local n = (arg == "here" or arg == "now") and lvl or tonumber(arg:match("^%+?(%d+)$") or "")
    if arg:match("^%+%d+$") and lvl then n = lvl + tonumber(arg:sub(2)) end
    -- Forever's cap is 60; the 12.x engine's GetMaxPlayerLevel can report the expansion cap (80) instead
    local maxL = math.min(num(call(GetMaxPlayerLevel)) or 60, 60)
    if not n or n < 1 or n >= maxL then say("usage: /lvw cap <level below " .. maxL .. "> | here | +N | off"); return end
    me.cap = math.floor(n)
    me.broken = nil
    if lvl and lvl > me.cap then
      say(string.format("cap %d, but you are already level %d: levels cannot be undone. /lvw cap %d keeps this one.", me.cap, lvl, lvl))
    else
      say("cap " .. me.cap .. ": " .. L.RoomText() .. ".")
    end
  end
  me.told = {}
  L.SaveAlt()
  if session.cur and not session.cur.turned then L.Evaluate(session.cur); L.Decide(session.cur, false) end
  L.Changed("cap")
end

-- "/lvw margin 500" or "/lvw margin 5%" (of the level's XP) or "off".
function L.SetMargin(arg)
  arg = str(arg) and arg:lower() or ""
  if arg == "off" or arg == "0" then me.margin = 0
  elseif arg:match("^%d+%%$") then
    local pct = tonumber(arg:sub(1, -2))
    local max = L.XPMax()
    if not max or pct > 90 then say("usage: /lvw margin <XP> | <percent>% (up to 90%) | off"); return end
    me.margin = math.floor(max * pct / 100)
  elseif tonumber(arg) then me.margin = math.max(0, math.floor(tonumber(arg)))
  else say("margin " .. L.Num(me.margin or 0) .. " XP. Usage: /lvw margin <XP> | <percent>% | off"); return end
  say("margin " .. L.Num(me.margin) .. " XP: quests that would leave less are covered too.")
  me.told = {}
  if session.cur and not session.cur.turned then L.Evaluate(session.cur); L.Decide(session.cur, false) end
  L.Changed("cap")
end

-- Sample (for /lvw test) --------------------------------------------------------------------------------------------------------------
function L.Sample()
  local s = { active = true, reason = "at", cap = 19, level = 19, room = 900, safe = 900, margin = 0, max = 21300, rested = 0, exact = true }
  local cur = { sample = true, qid = 1, title = "The Defias Brotherhood", xp = 1450, s = s, opened = clockNow() }
  cur.verdict = "ding"
  return cur
end

-- Changes and init -------------------------------------------------------------------------------------------------------------------
local listeners = {}
function L.OnChange(fn) listeners[#listeners + 1] = fn end
function L.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

L.DEFAULTS = { auto = true, block = true, sound = true, warn = true }

function L.Init()
  LevelwardDB = type(LevelwardDB) == "table" and LevelwardDB or {}
  db = LevelwardDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(L.DEFAULTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  db.xpTable = type(db.xpTable) == "table" and db.xpTable or {}
  for k, v in pairs(db.xpTable) do if type(k) ~= "number" or type(v) ~= "number" or v <= 0 then db.xpTable[k] = nil end end
  db.chars = type(db.chars) == "table" and db.chars or {}
  for k, v in pairs(db.chars) do
    if type(k) ~= "string" or type(v) ~= "table" then db.chars[k] = nil
    else
      db.chars[k] = { name = str(v.name), realm = str(v.realm), class = str(v.class), level = num(v.level), cap = num(v.cap),
        room = num(v.room), reason = str(v.reason), t = num(v.t), broken = v.broken == true or nil }
    end
  end
  LevelwardCharDB = type(LevelwardCharDB) == "table" and LevelwardCharDB or {}
  me = LevelwardCharDB
  if type(me.cap) ~= "number" or me.cap < 1 then me.cap = nil else me.cap = math.floor(me.cap) end
  me.margin = type(me.margin) == "number" and me.margin >= 0 and math.floor(me.margin) or 0
  me.log = type(me.log) == "table" and me.log or {}
  for i = #me.log, 1, -1 do
    local e = me.log[i]
    if type(e) ~= "table" or not num(e.xp) then table.remove(me.log, i)
    else
      me.log[i] = { t = num(e.t), src = SRC[e.src] and e.src or "other", xp = e.xp, what = str(e.what), lvl = num(e.lvl) }
    end
  end
  while #me.log > L.MAX_LOG do table.remove(me.log) end
  me.questXP = type(me.questXP) == "table" and me.questXP or {}
  local nq = 0
  for k, v in pairs(me.questXP) do
    if type(k) ~= "number" or type(v) ~= "number" then me.questXP[k] = nil else nq = nq + 1 end
  end
  if nq > 300 then me.questXP = {} end   -- abandoned quests pile up; the log reads them again
  me.told = type(me.told) == "table" and me.told or {}
  if type(me.lastKill) ~= "table" or not num(me.lastKill.xp) then me.lastKill = nil
  else me.lastKill = { name = str(me.lastKill.name), xp = me.lastKill.xp, lvl = num(me.lastKill.lvl) } end
  if type(me.broken) ~= "table" then me.broken = nil
  else
    local b = me.broken
    me.broken = { t = num(b.t), level = num(b.level), cap = num(b.cap), src = SRC[b.src] and b.src or nil, what = str(b.what), xp = num(b.xp) }
  end
  if type(me.bgXP) ~= "number" then me.bgXP = nil end
  if type(me.saves) ~= "number" then me.saves = 0 end
  L.db, L.me = db, me
end

function L.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if L.HideAll then L.HideAll() end
    say("paused on this character: quest turn-ins are not guarded and nothing shows by itself. /lvw on to resume.")
  else
    say("on: " .. L.RoomText() .. ".")
  end
  L.Changed("paused")
end

function L.OnCombat(on)
  session.combat = on
  if on then
    if L.HideForCombat then L.HideForCombat() end
  else
    if session.warnPending then session.warnPending = nil; L.CheckWarnings(); L.SaveAlt() end
    if session.pendingSay then local m = session.pendingSay; session.pendingSay = nil; if not L.Paused() then say(m) end end
  end
end

-- Slash ----------------------------------------------------------------------------------------------------------------------------------
L.HELP = {
  "/lvw - open the window (room, quest log, recent XP, characters)",
  "/lvw cap <level> | here | +N | off - the level to stay at (19 = never reach 20)",
  "/lvw margin <XP> | <n>% | off - keep this much XP spare as well",
  "/lvw quests - quests in your log: safe or not, and the finished ones you can still hand in",
  "/lvw log - recent XP gains with their source   /lvw alts - your characters and their caps",
  "/lvw status   /lvw test - show a sample guard (nothing is stored)",
  "/lvw block on|off - cover the Complete button (off: warning only)   /lvw auto on|off - the panel (off: chat line)",
  "/lvw warn on|off - room warnings and instance lines   /lvw sound on|off",
  "/lvw off | on - pause or resume on this character   /lvw forget - clear this character's XP log and learned kills",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function L.QuestsCommand()
  if inCombat() then say("after combat."); return end
  local s = L.State()
  local rows = L.QuestRows(s)
  if #rows == 0 then say("your quest log is empty."); return end
  say(L.RoomText(s) .. ".")
  for _, r in ipairs(rows) do
    local mark = ({ ok = "|cff40c040safe|r", margin = "|cffffd060margin|r", ding = "|cffff7060past the cap|r", unknown = "|cff909090XP unknown|r", free = "" })[r.verdict] or ""
    say(string.format("  %s%s: %s XP %s", r.title or ("quest " .. r.id), r.complete and " (finished)" or "", r.xp and L.Num(r.xp) or "?", mark))
  end
  if s.active then
    local pick, total = L.BestSet(rows, s.safe)
    if #pick > 0 then
      local names = {}
      for _, r in ipairs(pick) do names[#names + 1] = r.title or ("quest " .. r.id) end
      say(string.format("you can hand in %s now (%s XP): %s.", plural(#pick, "finished quest"), L.Num(total), table.concat(names, ", ")))
    end
  end
end

function L.LogCommand(n)
  if #me.log == 0 then say("no XP gains recorded yet."); return end
  for i = 1, math.min(n or 10, #me.log) do
    local e = me.log[i]
    say(string.format("%s %s %s XP%s", stamp(e.t), L.SourceName(e.src), L.Num(e.xp), e.what and (" - " .. e.what) or ""))
  end
end

function L.Slash(input)
  if not me then return end
  local cmd, arg = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd, arg = (cmd or ""):lower(), (arg or "")
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then L.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then L.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(L.HELP) do say(l) end
  elseif cmd == "" and L.Paused() then say("paused - /lvw on to resume")
  elseif cmd == "" or cmd == "show" then
    if L.Toggle then L.Toggle() else say(L.StatusLine()) end
  elseif cmd == "status" then say(L.StatusLine())
  elseif cmd == "cap" then L.SetCap(larg)
  elseif cmd == "margin" then L.SetMargin(larg)
  elseif cmd == "quests" or cmd == "check" then L.QuestsCommand()
  elseif cmd == "log" then L.LogCommand(math.max(1, math.min(40, tonumber(larg) or 10)))
  elseif cmd == "alts" or cmd == "chars" then
    L.SaveAlt()
    for _, r in ipairs(L.AltRows()) do say(L.AltLine(r.c)) end
  elseif cmd == "test" then
    if L.Paused() then say("paused - /lvw on to resume"); return end
    if inCombat() then say("after combat."); return end
    local cur = L.Sample()
    if not (L.ShowGuard and db.opts.auto and L.ShowGuard(cur)) then say("sample: " .. L.GuardLine(cur)) end
  elseif cmd == "block" or cmd == "auto" or cmd == "sound" or cmd == "warn" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if session.cur and not session.cur.turned then L.Decide(session.cur, false) end
    L.Changed("opts")
  elseif cmd == "forget" then
    for i = #me.log, 1, -1 do me.log[i] = nil end
    me.lastKill, me.bgXP, me.broken = nil, nil, nil
    say("cleared this character's XP log and learned kills.")
    L.Changed("forget")
  else
    for _, l in ipairs(L.HELP) do say(l) end
  end
end

-- "/lvw" only if no other addon uses it; "/levelward" always.
function L.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "LEVELWARD" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function L.RegisterSlash(claim)
  SLASH_LEVELWARD1 = "/levelward"
  if claim and SLASH_LEVELWARD2 == nil and not L.SlashTaken("/lvw") then SLASH_LEVELWARD2 = "/lvw" end
  SlashCmdList.LEVELWARD = L.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
L.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP", "UPDATE_EXHAUSTION", "QUEST_DETAIL", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_TURNED_IN",
  "QUEST_LOG_UPDATE", "CHAT_MSG_COMBAT_XP_GAIN", "CHAT_MSG_SYSTEM", "ZONE_CHANGED_NEW_AREA", "ENABLE_XP_GAIN", "DISABLE_XP_GAIN",
  "PLAYER_LOGOUT" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function L.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Levelward" then return end
    L.Init()
    L.RegisterSlash()
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    L.RegisterSlash(true)   -- every addon is loaded now: claim /lvw if it is still free
    L.Snapshot()
    L.LearnLevelXP()
    L.SaveAlt()
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then L.OnEnterWorld()
  elseif event == "PLAYER_REGEN_DISABLED" then L.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then L.OnCombat(false)
  elseif event == "PLAYER_XP_UPDATE" then L.OnXPUpdate()
  elseif event == "PLAYER_LEVEL_UP" then L.OnLevelUp((...))
  elseif event == "UPDATE_EXHAUSTION" or event == "ENABLE_XP_GAIN" or event == "DISABLE_XP_GAIN" then
    L.Changed("xp")
  elseif event == "QUEST_LOG_UPDATE" then
    -- the classic log read selects quests, which sends this event again: at most one refresh every 2 seconds
    if clockNow() - (session.logChangedAt or -10) >= 2 then session.logChangedAt = clockNow(); L.Changed("log") end
  elseif event == "QUEST_DETAIL" then L.OnQuestDetail()
  elseif event == "QUEST_COMPLETE" then L.OnQuestComplete()
  elseif event == "QUEST_FINISHED" then L.OnQuestFinished()
  elseif event == "QUEST_TURNED_IN" then L.OnTurnedIn(...)
  elseif event == "CHAT_MSG_COMBAT_XP_GAIN" then L.OnKillMessage((...))
  elseif event == "CHAT_MSG_SYSTEM" then L.OnSystemMessage((...))
  elseif event == "PLAYER_LOGOUT" then L.SaveAlt()
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(L.OnEvent, ...)
  if not ok and L.debug then say("error: " .. tostring(err)) end
end)
