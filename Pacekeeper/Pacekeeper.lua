-- Pacekeeper: raid night pace for raid leaders.
-- Set when the raid should end; Pacekeeper counts bosses and wipes from encounter events (not the
-- combat log), works out the average time per boss without breaks, and projects when you will
-- finish: on pace, or how far over. A shared break timer reaches everyone with the addon.
-- Nothing is posted to any chat without a command or a click.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local P = {}
_G.Pacekeeper = P
P.VERSION = "0.1.6"
P.CMD = "/pace"   -- the command shown in help; /pacekeeper when another addon already owns /pace

-- Is a slash command free (not used by the game or another addon)?
function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.PACEKEEPER then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "PACEKEEPER" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /pacekeeper always; the short /pace only when nothing else uses it
function P.RegisterSlash()
  SLASH_PACEKEEPER1 = "/pacekeeper"
  if P.SlashFree("/pace") then SLASH_PACEKEEPER2 = "/pace"; P.CMD = "/pace" else SLASH_PACEKEEPER2 = nil; P.CMD = "/pacekeeper" end
end
P.PREFIX = "PACEK"
P.IDLE_END = 20 * 60        -- a night ends after this long outside the raid
P.HISTORY_MAX = 20
P.KNOWN_BOSSES = { ["Onyxia's Lair"] = 1 } -- fallback when the game does not tell us

local DEFAULTS = {
  endAt = "23:00",     -- planned end, local time
  breakLen = 5,        -- minutes
  bosses = {},         -- [raid name] = learned or set boss count
  night = nil,         -- the running night, see P.Start
  history = {},
  window = {},
}

local db, me
local outsideSince

local function now() return time() end
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function hasSecret(...)
  for i = 1, select("#", ...) do if secret((select(i, ...))) then return true end end
  return false
end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8fd0ffPacekeeper:|r " .. msg) end
P.say = say
-- automatic lines (raid entry, boss kills, night started/ended by itself): silenced by /pace quiet
local function note(msg) if not (db and db.quiet) then say(msg) end end

-- Paused on this character (/pace off): no tracking, no lines, window hidden.
function P.Paused() return PacekeeperCharDB and PacekeeperCharDB.paused and true or false end

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

local function clock(t) return date("%H:%M", t) end
P.clock = clock

local function span(sec)
  sec = math.max(0, math.floor(sec + 0.5))
  local h, m = math.floor(sec / 3600), math.floor(sec % 3600 / 60)
  if h > 0 then return string.format("%dh %02dm", h, m) end
  if m > 0 then return m .. "m" end
  return sec .. "s"
end
P.span = span

-- "1 wipe", "2 wipes"
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
P.plural = plural

-- "23:00" -> the next time this clock time happens at or after `from`.
function P.EndTime(from, text)
  local h, m = (text or db.endAt):match("^(%d%d?):(%d%d)$")
  h, m = tonumber(h), tonumber(m)
  if not h or h > 23 or m > 59 then return nil end
  local d = date("*t", from)
  d.hour, d.min, d.sec = h, m, 0
  local t = time(d)
  if t < from - 3600 then t = t + 24 * 3600 end -- an end time earlier than the start means after midnight
  return t
end

-- Boss count for a raid: the game's own lockout info, then what we learned, then known values.
function P.BossCount(raid)
  if GetNumSavedInstances and GetSavedInstanceInfo then
    local okn, count = pcall(GetNumSavedInstances)
    count = okn and not secret(count) and tonumber(count) or 0
    for i = 1, count do
      local ok, name, _, _, _, locked, _, _, isRaid, _, _, numEncounters = pcall(GetSavedInstanceInfo, i)
      if ok and not hasSecret(name, isRaid, numEncounters) and name == raid and isRaid
        and type(numEncounters) == "number" and numEncounters > 0 then return numEncounters, "game" end
    end
  end
  if db.bosses[raid] then return db.bosses[raid], "set" end
  if P.KNOWN_BOSSES[raid] then return P.KNOWN_BOSSES[raid], "known" end
  return nil
end

-- The instance name, or nil while the game hides it.
function P.InstanceName()
  local name = GetInstanceInfo and GetInstanceInfo()
  if name == nil or secret(name) then return nil end
  return name
end

-- Night ------------------------------------------------------------------------------------------
function P.Start(raid, auto)
  if db.night then P.Stop(true) end
  local t = now()
  db.night = { raid = raid or "Raid", start = t, endAt = P.EndTime(t), kills = {}, wipes = 0, bossWipes = {},
               pull = nil, breaks = 0, breakUntil = nil }
  local line = string.format("Night started: %s at %s, planned end %s.", db.night.raid, clock(t), db.night.endAt and clock(db.night.endAt) or "?")
  if auto then note(line) else say(line) end
  if P.Refresh then P.Refresh() end
  return db.night
end

function P.Stop(silent)
  local n = db.night
  if not n then return end
  n.stop = now()
  if n.breakUntil and n.breakUntil > n.stop then n.breaks = n.breaks + (n.stop - (n.breakStart or n.stop)) end
  local total, src = P.BossCount(n.raid)
  if #n.kills > 0 or n.wipes > 0 then
    table.insert(db.history, 1, { raid = n.raid, start = n.start, stop = n.stop, kills = #n.kills, total = total, wipes = n.wipes })
    while #db.history > P.HISTORY_MAX do table.remove(db.history) end
  end
  -- learn the boss count from a full clear when the game did not tell us
  -- (a learned count is raised when a later night gets further)
  if #n.kills > (db.bosses[n.raid] or 0) and (not total or src == "set") then db.bosses[n.raid] = #n.kills end
  db.night = nil
  if not silent then say(string.format("Night ended: %s, %s, %s in %s.", n.raid, plural(#n.kills, "kill"), plural(n.wipes, "wipe"), span(n.stop - n.start))) end
  if P.Refresh then P.Refresh() end
end

-- Seconds of break inside [a, b].
local function breakTime(n, at)
  local b = n.breaks or 0
  if n.breakStart and n.breakUntil then
    b = b + math.max(0, math.min(at, n.breakUntil) - n.breakStart)
  end
  return b
end

-- Pace: kills, total, avg seconds per boss (without breaks), projected finish, minutes over plan.
function P.Pace(at)
  local n = db.night
  if not n then return nil end
  at = at or now()
  local total = P.BossCount(n.raid)
  local kills = #n.kills
  local out = { raid = n.raid, start = n.start, kills = kills, total = total, wipes = n.wipes, endAt = n.endAt }
  local worked = (at - n.start) - breakTime(n, at)
  out.elapsed = at - n.start
  if kills > 0 then
    out.avg = worked / kills
    if total then
      local left = math.max(0, total - kills)
      out.left = left
      local inBreak = n.breakUntil and n.breakUntil > at and (n.breakUntil - at) or 0
      out.finish = at + inBreak + left * out.avg
      if n.endAt then out.over = out.finish - n.endAt end
    end
  end
  return out
end

function P.PaceLine(p)
  p = p or P.Pace()
  if not p then return "No raid night running." end
  local s = string.format("%s: %d/%s bosses in %s", p.raid, p.kills, p.total or "?", span(p.elapsed))
  if p.wipes > 0 then s = s .. string.format(", %d wipe%s", p.wipes, p.wipes == 1 and "" or "s") end
  if p.finish then
    s = s .. string.format(". Projected finish %s", clock(p.finish))
    if p.over then
      if p.over > 60 then s = s .. string.format(" (%s over the planned %s)", span(p.over), clock(p.endAt))
      else s = s .. string.format(" (on pace for %s)", clock(p.endAt)) end
    end
  elseif p.kills == 0 then
    s = s .. ". Projection after the first kill"
  end
  return s .. "."
end

-- Encounters ---------------------------------------------------------------------------------------
function P.OnEncounterStart(id, name)
  local n = db.night
  if not n then
    local _, kind = IsInInstance()
    if kind ~= "raid" then return end
    n = P.Start(P.InstanceName(), true)
  end
  if n.breakUntil and n.breakUntil > now() then P.EndBreak(true) end
  n.pull = { id = id, name = name, t = now() }
end

function P.OnEncounterEnd(id, name, _, _, success)
  local n = db.night
  if not n then return end
  local pull = n.pull
  local dur = pull and (now() - pull.t) or nil
  n.pull = nil
  name = name or (pull and pull.name) or "Boss"
  if success == 1 or success == true then
    n.kills[#n.kills + 1] = { name = name, t = now(), dur = dur, wipes = n.bossWipes[name] or 0 }
    local p = P.Pace()
    note(string.format("%s down (%s%s). %s", name, dur and span(dur) or "?", (n.bossWipes[name] or 0) > 0 and (", after " .. plural(n.bossWipes[name], "wipe")) or "", P.PaceLine(p)))
  else
    n.wipes = n.wipes + 1
    n.bossWipes[name] = (n.bossWipes[name] or 0) + 1
  end
  if P.Refresh then P.Refresh() end
end

-- Breaks -------------------------------------------------------------------------------------------
-- Instance groups (group finder) talk in INSTANCE_CHAT; RAID/PARTY would fail there.
local function channel()
  local inst = LE_PARTY_CATEGORY_INSTANCE or 2
  local okI, inInst = pcall(IsInGroup, inst)
  if okI and inInst == true then return "INSTANCE_CHAT" end
  if IsInRaid() then return "RAID" end
  if IsInGroup() then return "PARTY" end
end
P.channel = channel

-- Addon message to the group, protected.
function P.SendAddon(msg)
  local ch = channel()
  if not ch or not (C_ChatInfo and C_ChatInfo.SendAddonMessage) then return false end
  return (pcall(C_ChatInfo.SendAddonMessage, P.PREFIX, msg, ch))
end

-- One chat line to the group, only from a command or click: protected, and nothing during a chat lockdown.
function P.SendChat(text)
  local ch = channel()
  if not ch then say("You are not in a group."); return false end
  local CI = C_ChatInfo
  if CI and CI.InChatMessagingLockdown then
    local okL, locked = pcall(CI.InChatMessagingLockdown)
    if okL and locked == true then say("Chat is locked right now (an encounter is running); nothing was posted."); return false end
  end
  if not pcall(SendChatMessage, text, ch) then say("The line could not be posted."); return false end
  return true
end

function P.BeginBreak(minutes, fromOther, sender)
  local n = db.night or P.Start((IsInInstance() and P.InstanceName()) or "Raid")
  minutes = math.max(1, math.min(30, math.floor(minutes or db.breakLen)))
  local t = now()
  if n.breakUntil and n.breakUntil > t then n.breaks = n.breaks + (t - n.breakStart) end
  n.breakStart, n.breakUntil, n.warned = t, t + minutes * 60, false
  if not fromOther then
    P.SendAddon("B:" .. minutes * 60)
  else
    say(string.format("%s started a %d-minute break: back at %s.", sender or "The leader", minutes, clock(n.breakUntil)))
  end
  if P.Refresh then P.Refresh() end
  return n.breakUntil
end

-- Called from a click: starts the break and posts one line to raid chat.
function P.AnnounceBreak(minutes)
  local back = P.BeginBreak(minutes)
  if channel() then P.SendChat(string.format("Break %d min, back at %s.", math.floor((back - now()) / 60 + 0.5), clock(back))) end
end

function P.EndBreak(silent)
  local n = db.night
  if not n or not n.breakUntil then return end
  local t = now()
  n.breaks = n.breaks + math.max(0, math.min(t, n.breakUntil) - n.breakStart)
  n.breakStart, n.breakUntil = nil, nil
  if not silent then say("Break over.") end
  if P.Refresh then P.Refresh() end
end

function P.BreakLeft()
  local n = db.night
  if not n or not n.breakUntil then return nil end
  local left = n.breakUntil - now()
  if left <= 0 then return nil end
  return left
end

-- Is this group member the leader (or a raid assistant)?
function P.CanLead(name)
  local raid = IsInRaid()
  local n = GetNumGroupMembers and GetNumGroupMembers() or 0
  for i = 1, raid and n or math.max(0, n - 1) do
    local u = raid and ("raid" .. i) or ("party" .. i)
    local un, realm = UnitName(u)
    if secret(realm) or type(realm) ~= "string" then realm = "" end
    -- Ambiguate(sender, "none") keeps the realm of players from other realms; UnitName gives it separately
    if un and not secret(un) and (un == name or (realm ~= "" and un .. "-" .. realm == name)) then
      return (UnitIsGroupLeader and UnitIsGroupLeader(u)) or (raid and UnitIsGroupAssistant and UnitIsGroupAssistant(u)) or false
    end
  end
  return false
end

local GROUP_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }

function P.OnAddonMessage(prefix, msg, channel_, sender)
  if prefix ~= P.PREFIX or type(msg) ~= "string" or type(sender) ~= "string" then return end
  if secret(channel_) or not GROUP_CHANNELS[channel_] then return end -- breaks come from the group, not whispers
  if #msg > 16 then return end
  local name = Ambiguate(sender, "none")
  if name == me then return end
  if not P.CanLead(name) then return end
  local secs = tonumber(msg:match("^B:(%d+)$"))
  if secs then P.BeginBreak(secs / 60, true, name) return end
  if msg == "E" then P.EndBreak() end
end

-- Every second: break warnings, auto-end of the night.
function P.Tick()
  local n = db.night
  if not n then return end
  local t = now()
  if n.breakUntil then
    local left = n.breakUntil - t
    if left <= 60 and left > 0 and not n.warned then n.warned = true; say("Break: one minute left.") end
    if left <= 0 then P.EndBreak(true); say("Break is over, back to it!") end
  end
  local inInstance, kind = IsInInstance()
  if inInstance and kind == "raid" then
    outsideSince = nil
  else
    outsideSince = outsideSince or t
    if t - outsideSince >= P.IDLE_END then outsideSince = nil; P.Stop(db.quiet) end
  end
end

function P.OnArrive()
  local inInstance, kind = IsInInstance()
  if inInstance and kind == "raid" then
    local raid = P.InstanceName()
    if not raid and db.night then return end -- name hidden: keep the night as it is
    if not db.night then
      note(string.format("%s: planned end %s. " .. P.CMD .. " end 23:30 to change it, " .. P.CMD .. " for the window.", raid or "Raid", db.endAt))
    elseif db.night.raid ~= raid and #db.night.kills > 0 then
      P.Stop(db.quiet)
    end
    if not db.night then P.Start(raid, true) elseif db.night.raid ~= raid then db.night.raid = raid end
  end
end

-- Slash ----------------------------------------------------------------------------------------------
local function HELP() return {   -- built on use, so it names the command that works
  P.CMD .. " - show or hide the window",
  P.CMD .. " status - kills, wipes and the projected finish",
  P.CMD .. " end 23:30 - planned end of the raid (local time)",
  P.CMD .. " bosses 8 - number of bosses, if the game does not know it",
  P.CMD .. " break 5 - start a 5-minute break for everyone with Pacekeeper",
  P.CMD .. " post - post the pace line to raid chat",
  P.CMD .. " start | stop - start or end the night by hand",
  P.CMD .. " history - the last raid nights",
  P.CMD .. " quiet - no automatic chat lines (raid entry, kills)  ·  " .. P.CMD .. " off | on - pause or resume Pacekeeper on this character",
} end

function P.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "off" or cmd == "pause" then
    PacekeeperCharDB.paused = true
    if P.Frame and P.Frame() then P.Frame():Hide() end
    say("Paused on this character. " .. P.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    PacekeeperCharDB.paused = false
    say("Resumed.")
  elseif cmd == "quiet" then
    db.quiet = not db.quiet
    say(db.quiet and "Quiet: no automatic chat lines. " .. P.CMD .. " quiet again to undo." or "Automatic chat lines on.")
  elseif cmd == "" and P.Paused() then
    say("paused – " .. P.CMD .. " on to resume")
  elseif cmd == "" then
    if P.Toggle then P.Toggle() else P.Slash("status") end
  elseif cmd == "status" then
    say(P.PaceLine())
    local left = P.BreakLeft()
    if left then say("Break: " .. span(left) .. " left.") end
  elseif cmd == "end" then
    if P.EndTime(now(), rest) then
      db.endAt = rest:match("^(%d%d?:%d%d)$")
      if db.night then db.night.endAt = P.EndTime(db.night.start) end
      say("Planned end: " .. db.endAt .. ".")
      if P.Refresh then P.Refresh() end
    else
      say("Usage: " .. P.CMD .. " end 23:30")
    end
  elseif cmd == "bosses" then
    local n = tonumber(rest)
    local raid = db.night and db.night.raid or (IsInInstance() and P.InstanceName())
    if n and n >= 1 and n <= 30 and raid then
      db.bosses[raid] = math.floor(n)
      say(string.format("%s: %d bosses.", raid, db.bosses[raid]))
      if P.Refresh then P.Refresh() end
    else
      say("Usage (in a raid or during a night): " .. P.CMD .. " bosses 8")
    end
  elseif cmd == "break" then
    if InCombatLockdown() then say("Not in combat.") return end
    local m = tonumber(rest) or db.breakLen
    if rest ~= "" and not tonumber(rest) then say("Usage: " .. P.CMD .. " break 5") return end
    P.AnnounceBreak(m)
  elseif cmd == "post" then
    P.SendChat("[Pacekeeper] " .. P.PaceLine())
  elseif cmd == "start" then
    P.Start(IsInInstance() and P.InstanceName() or (rest ~= "" and rest or "Raid"))
  elseif cmd == "stop" then
    if db.night then P.Stop() else say("No raid night running.") end
  elseif cmd == "history" then
    if #db.history == 0 then say("No raid nights yet.") end
    for i = 1, math.min(5, #db.history) do
      local h = db.history[i]
      say(string.format("%s %s: %d/%s bosses, %s, %s (%s-%s)", date("%m-%d", h.start), h.raid, h.kills, h.total or "?", plural(h.wipes, "wipe"), span(h.stop - h.start), clock(h.start), clock(h.stop)))
    end
  else
    for _, line in ipairs(HELP()) do say(line) end
  end
end

-- Boot -------------------------------------------------------------------------------------------------
local function num(v) return type(v) == "number" and v == v and v > -1e12 and v < 1e12 end

-- Saved data from disk: wrong types are dropped or reset, the history capped, a broken night discarded.
function P.Sanitize(t)
  if type(t) ~= "table" then t = {} end
  if type(t.endAt) ~= "string" or not P.EndTime(0, t.endAt) then t.endAt = DEFAULTS.endAt end
  if not num(t.breakLen) or t.breakLen < 1 or t.breakLen > 30 then t.breakLen = DEFAULTS.breakLen end
  t.breakLen = math.floor(t.breakLen)
  if type(t.window) ~= "table" then t.window = {} end
  if t.quiet ~= nil and type(t.quiet) ~= "boolean" then t.quiet = nil end
  local bosses = {}
  if type(t.bosses) == "table" then
    for k, v in pairs(t.bosses) do
      if type(k) == "string" and num(v) and v >= 1 and v <= 30 then bosses[k] = math.floor(v) end
    end
  end
  t.bosses = bosses
  local hist = {}
  if type(t.history) == "table" then
    for _, h in ipairs(t.history) do
      if #hist >= P.HISTORY_MAX then break end
      if type(h) == "table" and type(h.raid) == "string" and num(h.start) and num(h.stop) and num(h.kills) and num(h.wipes)
        and (h.total == nil or num(h.total)) then hist[#hist + 1] = h end
    end
  end
  t.history = hist
  local n = t.night
  if n ~= nil then
    local good = type(n) == "table" and type(n.raid) == "string" and num(n.start) and type(n.kills) == "table"
      and num(n.wipes) and type(n.bossWipes) == "table" and (n.breaks == nil or num(n.breaks))
      and (n.endAt == nil or num(n.endAt)) and (n.breakUntil == nil or (num(n.breakUntil) and num(n.breakStart)))
    if good then
      for i = #n.kills, 1, -1 do
        local k = n.kills[i]
        if type(k) ~= "table" or type(k.name) ~= "string" or not num(k.t) or not num(k.wipes) then table.remove(n.kills, i) end
      end
      n.breaks = n.breaks or 0
      if type(n.pull) ~= "table" or not num(n.pull.t) then n.pull = nil end
    else
      t.night = nil
    end
  end
  return t
end

function P.Init()
  PacekeeperDB = P.Sanitize(PacekeeperDB)
  db = PacekeeperDB
  for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = copy(v) end end
  P.db = db
  if type(PacekeeperCharDB) ~= "table" then PacekeeperCharDB = {} end
  me = UnitName("player")
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(P.PREFIX) end
  P.RegisterSlash()
  SlashCmdList.PACEKEEPER = P.Slash
  -- a night left running from yesterday is closed
  if db.night and now() - db.night.start > 12 * 3600 then P.Stop(true) end
end

local f = CreateFrame("Frame")
P.frame = f
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "ENCOUNTER_START", "ENCOUNTER_END", "CHAT_MSG_ADDON" }) do
  f:RegisterEvent(e)
end
local elapsed = 0
f:SetScript("OnEvent", function(_, event, a, b, c, d, e)
  -- hidden (secret) payloads: the encounter or message is skipped rather than miscounted
  if event == "ENCOUNTER_END" and secret(e) then return end
  if event == "CHAT_MSG_ADDON" and hasSecret(a, b, d) then return end
  if event == "ENCOUNTER_START" or event == "ENCOUNTER_END" then
    if secret(a) then a = nil end
    if secret(b) or type(b) ~= "string" then b = nil end
  end
  if event == "PLAYER_LOGIN" then
    P.Init()
  elseif not db or P.Paused() then
    return
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    P.OnArrive()
  elseif event == "ENCOUNTER_START" then
    P.OnEncounterStart(a, b)
  elseif event == "ENCOUNTER_END" then
    P.OnEncounterEnd(a, b, c, d, e)
  elseif event == "CHAT_MSG_ADDON" then
    P.OnAddonMessage(a, b, c, d)
  end
end)
f:SetScript("OnUpdate", function(_, dt)
  elapsed = elapsed + dt
  if elapsed < 1 then return end
  elapsed = 0
  if db and not P.Paused() then P.Tick(); if P.UITick then P.UITick() end end
end)
