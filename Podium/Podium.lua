-- Podium: an MVP screen after every battleground.
-- Reads only the final scoreboard once the match is over (no combat log), names an
-- MVP and hands out awards to players on both teams, and keeps your own trophy shelf,
-- match history, record per battleground and personal bests.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local PD = {}
_G.Podium = PD
PD.VERSION = "0.2.3"
PD.HISTORY_MAX = 100
local DEFAULTS = { auto = true, shelf = {}, matches = 0, wins = 0, mvps = 0, history = {}, maps = {}, best = {} }
local db

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffc94dPodium:|r " .. msg) end
PD.Say = say

-- Paused on this character (/podium off): matches are not read, nothing opens or prints.
function PD.Paused() return PodiumCharDB and PodiumCharDB.paused and true or false end

local function secret(v) return issecretvalue and issecretvalue(v) end
-- A hidden (secret) number is unknown, not zero: it reads as 0 so sorting never breaks, and the column is noted in
-- `sink` (the board's .hidden set) so scores, awards, records and bests leave that column out for this match.
local sink
local function num(v, key)
  if secret(v) then
    if sink and key then sink[key] = true end
    return 0
  end
  return type(v) == "number" and v or 0
end
local function plural(n, one, many) return ("%d %s"):format(n, n == 1 and one or (many or one .. "s")) end
PD.Plural = plural
local function str(v)
  if secret(v) or type(v) ~= "string" or v == "" then return nil end
  return v
end

local function short(name)
  if type(name) ~= "string" then return name end
  return (name:match("^([^%-]+)") or name)
end
PD.Short = short

-- Your own row: by GUID when the scoreboard gives one, else by name without the realm
-- (the 12.x scoreboard may write your own name as "Name-Realm").
function PD.IsMe(r)
  if not r then return false end
  if r.guid and UnitGUID then
    local g = UnitGUID("player")
    if g and not secret(g) then return r.guid == g end
  end
  local me = UnitName("player")
  if not me or secret(me) then return false end
  return short(r.name) == short(me)
end

-- The 12.x engine dropped the old "rank" column from GetBattlefieldScore, so damage and
-- healing sit one place earlier than on the classic client. Find the class token (an
-- upper-case word such as "WARRIOR") to know which layout this client uses.
local function isToken(v) return str(v) and v:match("^[A-Z]+$") ~= nil end
function PD.FromOldScore(...)
  local name, kb, hk, deaths, honor, faction = ...
  local a9, a10, a11, a12 = select(9, ...)
  local class, dmg, heal
  if isToken(a10) and not isToken(a9) then class, dmg, heal = a10, a11, a12 -- classic: rank, race, class, token
  else class, dmg, heal = a9, a10, a11 end -- modern: race, class, token
  return { name = str(name), team = num(faction, "team"), kb = num(kb, "kb"), hk = num(hk, "hk"), deaths = num(deaths, "deaths"),
    honor = num(honor, "honor"), dmg = num(dmg, "dmg"), heal = num(heal, "heal"), obj = 0, class = str(class) }
end

-- One row per player: name, team (0 Horde, 1 Alliance), kb, hk, deaths, honor, dmg, heal, obj, class
function PD.ReadScoreboard()
  local rows = {}
  local hidden = {}
  sink = hidden
  local n = GetNumBattlefieldScores and num(GetNumBattlefieldScores()) or 0
  for i = 1, n do
    local r
    if C_PvP and C_PvP.GetScoreInfo then
      local ok, s = pcall(C_PvP.GetScoreInfo, i)
      if ok and type(s) == "table" and str(s.name) then
        local obj = 0
        for _, st in ipairs(type(s.stats) == "table" and s.stats or {}) do obj = obj + num(st.pvpStatValue, "obj") end
        r = { name = s.name, team = num(s.faction, "team"), kb = num(s.killingBlows, "kb"), hk = num(s.honorableKills, "hk"),
          deaths = num(s.deaths, "deaths"), honor = num(s.honorGained, "honor"), dmg = num(s.damageDone, "dmg"),
          heal = num(s.healingDone, "heal"), obj = obj, class = str(s.classToken), guid = str(s.guid) }
      end
    end
    if not r and GetBattlefieldScore then
      local res = { pcall(GetBattlefieldScore, i) }
      if res[1] then
        r = PD.FromOldScore(unpack(res, 2, 14))
        if r.name then
          local cols = GetNumBattlefieldStats and num(GetNumBattlefieldStats()) or 0
          for c = 1, cols do
            local ok, v = pcall(GetBattlefieldStatData, i, c)
            if ok then r.obj = r.obj + num(v, "obj") end
          end
        else r = nil end
      end
    end
    if r then rows[#rows + 1] = r end
  end
  sink = nil
  if next(hidden) then rows.hidden = hidden end
  return rows
end

local SCORE_KEYS = { "kb", "hk", "dmg", "heal", "obj" }
-- Can this board name an MVP at all? Not when the game hid every scoring column.
function PD.ScoreKnown(rows)
  local hid = rows.hidden or {}
  for _, k in ipairs(SCORE_KEYS) do if not hid[k] then return true end end
  return false
end

-- MVP score: share of each column's total, so a healer and a flag runner can win too.
function PD.Score(rows)
  local hid = rows.hidden or {}
  local tot = { kb = 0, hk = 0, dmg = 0, heal = 0, obj = 0 }
  for _, r in ipairs(rows) do for k in pairs(tot) do tot[k] = tot[k] + r[k] end end
  local W = { kb = 3, hk = 1, dmg = 2, heal = 2, obj = 3 }
  for _, r in ipairs(rows) do
    local s = 0
    for k, w in pairs(W) do if tot[k] > 0 and not hid[k] then s = s + w * r[k] / tot[k] end end
    r.score = s * 100 - (hid.deaths and 0 or r.deaths * 0.5)
  end
  table.sort(rows, function(a, b) if a.score ~= b.score then return a.score > b.score end return a.name < b.name end)
  return rows
end

local function best(rows, key, minimum, lowest)
  local pick
  for _, r in ipairs(rows) do
    if r[key] >= (minimum or 1) or lowest then
      if not pick or (lowest and r[key] < pick[key]) or (not lowest and r[key] > pick[key]) then pick = r end
    end
  end
  return pick
end

PD.AWARDS = {
  { id = "kb", title = "Executioner", what = "most killing blows", key = "kb" },
  { id = "heal", title = "Field Medic", what = "most healing", key = "heal" },
  { id = "dmg", title = "Wrecking Ball", what = "most damage", key = "dmg" },
  { id = "obj", title = "Objective Hunter", what = "most objectives (flags, bases, towers)", key = "obj" },
  { id = "hk", title = "Everywhere at Once", what = "most honorable kills", key = "hk" },
  { id = "deaths", title = "Graveyard Regular", what = "most deaths, and still came back", key = "deaths", minimum = 3 },
}

-- Returns mvp row, list of { award, row }.
function PD.Awards(rows)
  if #rows == 0 then return nil, {} end
  PD.Score(rows)
  local hid = rows.hidden or {}
  local out = {}
  for _, a in ipairs(PD.AWARDS) do
    local r = not hid[a.key] and best(rows, a.key, a.minimum)
    if r then out[#out + 1] = { award = a, row = r } end
  end
  -- Iron Skin: fewest deaths among players who were really in the fight
  local fighters = {}
  if not hid.deaths and not hid.hk then
    for _, r in ipairs(rows) do if r.hk >= 5 then fighters[#fighters + 1] = r end end
  end
  local iron = best(fighters, "deaths", 0, true)
  if iron then out[#out + 1] = { award = { id = "iron", title = "Iron Skin", what = "fewest deaths in the thick of it" }, row = iron } end
  if not PD.ScoreKnown(rows) then return nil, out end
  return rows[1], out
end

-- Best player of each team, from rows already sorted by PD.Score.
function PD.TeamBest(rows, team)
  for _, r in ipairs(rows) do if r.team == team then return r end end
end

-- 95400 is "95.4k" (not "95k", the same as 95000), and 999600 is "1.0M" (not "1000k").
local function fmt(v)
  if v >= 999500 then return ("%.1fM"):format(v / 1000000) end
  if v >= 99950 then return ("%.0fk"):format(v / 1000) end
  if v >= 1000 then return (("%.1fk"):format(v / 1000):gsub("%.0k$", "k")) end
  return tostring(v)
end
PD.Fmt = fmt

local function clock(sec)
  if not sec or sec <= 0 then return "?" end
  return ("%d:%02d"):format(math.floor(sec / 60), math.floor(sec % 60))
end
PD.Clock = clock

-- Records ------------------------------------------------------------------------------------
PD.BEST_KEYS = { { "kb", "killing blows" }, { "hk", "honorable kills" }, { "dmg", "damage" }, { "heal", "healing" },
  { "obj", "objectives" }, { "honor", "honor" } }

local function matchSeconds()
  if C_PvP and C_PvP.GetActiveMatchDuration then
    local ok, s = pcall(C_PvP.GetActiveMatchDuration)
    if ok and num(s) > 0 then return num(s) end
  end
  if GetBattlefieldInstanceRunTime then
    local ok, ms = pcall(GetBattlefieldInstanceRunTime)
    if ok and num(ms) > 0 then return math.floor(num(ms) / 1000) end
  end
end

local function mapName()
  if GetInstanceInfo then
    local ok, name = pcall(GetInstanceInfo)
    if ok and str(name) then return name end
  end
  if GetRealZoneText then
    local ok, name = pcall(GetRealZoneText)
    if ok and str(name) then return name end
  end
  return "Unknown battleground"
end

local function winnerTeam()
  local w
  if GetBattlefieldWinner then
    local ok, v = pcall(GetBattlefieldWinner)
    if ok and not secret(v) and type(v) == "number" then w = v end
  end
  if w == nil and C_PvP and C_PvP.GetActiveMatchWinner then
    local ok, v = pcall(C_PvP.GetActiveMatchWinner)
    if ok and not secret(v) and type(v) == "number" then w = v end
  end
  return w
end
PD.Winner = winnerTeam

-- Stores one finished match; returns the record and a list of "new personal best" lines.
function PD.Record(rows, winner, map, dur, now)
  local hid = rows.hidden or {}
  local mine, rank
  for i, r in ipairs(rows) do if PD.IsMe(r) then mine, rank = r, i end end
  db.matches = db.matches + 1
  local won
  if winner ~= nil and mine and not hid.team then won = (winner == mine.team) end
  if won then db.wins = db.wins + 1 end
  local rec = { t = now, map = map, won = won, dur = dur, of = #rows, rank = rank, awards = {} }
  local news = {}
  if mine then
    -- hidden columns stay unknown (nil) in the record, never 0
    for _, k in ipairs(PD.BEST_KEYS) do if not hid[k[1]] then rec[k[1]] = mine[k[1]] end end
    if not hid.deaths then rec.deaths = mine.deaths end
    local known = PD.ScoreKnown(rows)
    rec.mvp = known and rows[1] == mine
    rec.teamMvp = known and not hid.team and PD.TeamBest(rows, mine.team) == mine
    if rec.mvp then db.mvps = db.mvps + 1 end
    for _, k in ipairs(PD.BEST_KEYS) do
      local key, label = k[1], k[2]
      local v, old = mine[key], db.best[key]
      if not hid[key] and v > 0 and (not old or v > old.v) then
        if old then news[#news + 1] = ("New personal best: %s %s (was %s)."):format(fmt(v), label, fmt(old.v)) end
        db.best[key] = { v = v, map = map, t = now }
      end
    end
  end
  local m = db.maps[map] or { p = 0, w = 0, l = 0 }
  db.maps[map] = m
  m.p = m.p + 1
  if won == true then m.w = m.w + 1 elseif won == false then m.l = m.l + 1 end
  table.insert(db.history, 1, rec)
  while #db.history > PD.HISTORY_MAX do table.remove(db.history) end
  return rec, news
end

-- Honor per hour over the stored matches that know both honor and length.
function PD.HonorRate()
  local honor, sec = 0, 0
  for _, h in ipairs(db.history) do
    if h.honor and h.dur and h.dur > 0 then honor, sec = honor + h.honor, sec + h.dur end
  end
  if sec < 60 then return nil end
  return honor * 3600 / sec
end

function PD.HistoryLines(limit)
  local lines = {}
  for i = 1, math.min(limit or 10, #db.history) do
    local h = db.history[i]
    local res = h.won == true and "|cff66ff66won|r" or h.won == false and "|cffff6666lost|r" or "?"
    local place = h.rank and ("#%d/%d"):format(h.rank, h.of) or "-"
    local star = h.mvp and " |cffffc94dMVP|r" or h.teamMvp and " |cffffc94dteam MVP|r" or ""
    local onBoard = h.rank or h.kb
    local stats = onBoard and ("%s KB, %s dmg, %s heal"):format(h.kb and tostring(h.kb) or "?", h.dmg and fmt(h.dmg) or "?",
      h.heal and fmt(h.heal) or "?") or "not on the board"
    lines[#lines + 1] = ("%s %s %s %s, %s%s"):format(h.map, res, clock(h.dur), place, stats, star)
  end
  return lines
end

function PD.MapLines()
  local names = {}
  for name in pairs(db.maps) do names[#names + 1] = name end
  table.sort(names, function(a, b)
    if db.maps[a].p ~= db.maps[b].p then return db.maps[a].p > db.maps[b].p end
    return a < b
  end)
  local lines = {}
  for _, name in ipairs(names) do
    local m = db.maps[name]
    local known = m.w + m.l
    local pct = known > 0 and ("%d%%"):format(math.floor(m.w * 100 / known + 0.5)) or "-"
    lines[#lines + 1] = ("%s: %d played, %d won, %d lost (%s)"):format(name, m.p, m.w, m.l, pct)
  end
  return lines
end

function PD.BestLines()
  local lines = {}
  for _, k in ipairs(PD.BEST_KEYS) do
    local b = db.best[k[1]]
    if b then lines[#lines + 1] = ("%s: %s (%s)"):format((k[2]:gsub("^%l", string.upper)), fmt(b.v), b.map or "?") end
  end
  return lines
end

-- Window -----------------------------------------------------------------------------------
local frame, last
PD.view = "match"

local function body(text)
  frame.body:SetText(text)
  frame:Show()
end

function PD.MatchText(rows)
  local mvp, awards = PD.Awards(rows)
  local hid = rows.hidden or {}
  local lines = {}
  for _, a in ipairs(awards) do
    local who = PD.IsMe(a.row) and ("|cff66ff66" .. a.row.name .. " (you)|r") or a.row.name
    local val = a.award.key and (" (" .. fmt(a.row[a.award.key]) .. ")") or ""
    lines[#lines + 1] = ("|cffffd100%s|r: %s%s\n   %s"):format(a.award.title, who, val, a.award.what)
  end
  local myTeam
  for i, r in ipairs(rows) do
    if PD.IsMe(r) then
      myTeam = r.team
      lines[#lines + 1] = ("\nYou finished |cffffd100#%d of %d|r."):format(i, #rows)
    end
  end
  if myTeam and mvp and not hid.team then
    local ours, theirs = PD.TeamBest(rows, myTeam), PD.TeamBest(rows, 1 - myTeam)
    lines[#lines + 1] = ("Best on your team: %s.  Best on theirs: %s."):format(ours and ours.name or "-", theirs and theirs.name or "-")
  end
  if last and last.news then for _, n in ipairs(last.news) do lines[#lines + 1] = "|cff66ff66" .. n .. "|r" end end
  if next(hid) then lines[#lines + 1] = "|cff909090The game hid some scoreboard columns this time: they were left out, not counted as zero.|r" end
  return mvp, table.concat(lines, "\n")
end

function PD.RecordText()
  local lines = { ("|cffffd100%s, %d won, MVP %s.|r"):format(plural(db.matches, "battleground"), db.wins, plural(db.mvps, "time")) }
  local rate = PD.HonorRate()
  if rate then lines[#lines + 1] = ("About %s honor per hour over the stored matches."):format(fmt(math.floor(rate))) end
  local h = PD.HistoryLines(8)
  if #h > 0 then lines[#lines + 1] = "\n|cffffd100Last matches|r"; for _, l in ipairs(h) do lines[#lines + 1] = l end end
  local m = PD.MapLines()
  if #m > 0 then lines[#lines + 1] = "\n|cffffd100By battleground|r"; for _, l in ipairs(m) do lines[#lines + 1] = l end end
  local b = PD.BestLines()
  if #b > 0 then lines[#lines + 1] = "\n|cffffd100Personal bests|r  " .. table.concat(b, ", ") end
  return table.concat(lines, "\n")
end

local function build()
  frame = CreateFrame("Frame", "PodiumFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(460, 440); frame:SetPoint("CENTER", 0, 60)
  frame:SetMovable(true); frame:EnableMouse(true); frame:RegisterForDrag("LeftButton")
  frame:SetClampedToScreen(true)
  frame:SetScript("OnDragStart", frame.StartMoving); frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  tinsert(UISpecialFrames, "PodiumFrame")
  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); frame.title:SetPoint("TOP", 0, -5)
  frame.title:SetText("Podium")
  frame.top = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge"); frame.top:SetPoint("TOP", 0, -36)
  frame.sub = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); frame.sub:SetPoint("TOP", 0, -66)
  frame.body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  frame.body:SetPoint("TOPLEFT", 20, -92); frame.body:SetWidth(420); frame.body:SetJustifyH("LEFT"); frame.body:SetSpacing(4)
  frame.share = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  frame.share:SetSize(140, 24); frame.share:SetPoint("BOTTOMLEFT", 70, 14); frame.share:SetText("Share the podium")
  frame.share:SetScript("OnClick", function() PD.Share() end)
  frame.toggle = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  frame.toggle:SetSize(140, 24); frame.toggle:SetPoint("BOTTOMRIGHT", -70, 14)
  frame.toggle:SetScript("OnClick", function()
    if PD.view == "match" then PD.ShowRecord() elseif last then PD.Show() else frame:Hide() end
  end)
end

function PD.Show(rows)
  rows = rows or (last and last.rows)
  if not rows or #rows == 0 then
    if db and db.matches > 0 then PD.ShowRecord(); return end
    say("no scoreboard yet. Finish a battleground first.")
    return
  end
  if not frame then build() end
  PD.view = "match"
  local mvp, text = PD.MatchText(rows)
  local res = last and last.won == true and "  |cff66ff66(won)|r" or last and last.won == false and "  |cffff6666(lost)|r" or ""
  frame.top:SetText("|cffffc94dMVP:|r " .. (mvp and mvp.name or "unknown (scores hidden by the game)"))
  local podium = {}
  for i = 2, math.min(3, #rows) do podium[#podium + 1] = ("%d. %s"):format(i, rows[i].name) end
  frame.sub:SetText(table.concat(podium, "   ") .. res)
  frame.share:Show()
  frame.toggle:SetText("Your record")
  body(text)
end

function PD.ShowRecord()
  if not frame then build() end
  PD.view = "record"
  frame.top:SetText("|cffffc94dYour record|r")
  frame.sub:SetText("All your characters on this account")
  frame.share:SetShown(last ~= nil)
  frame.toggle:SetText(last and "Last match" or "Close")
  body(PD.RecordText())
end
PD.Frame = function() return frame end

function PD.ShareText(rows)
  rows = rows or (last and last.rows)
  if not rows then return nil end
  local mvp, awards = PD.Awards(rows)
  if not mvp then return nil end -- no MVP to name when the game hid the scores
  -- names without the realm, and awards dropped from the end until the line fits in one message
  local parts = {}
  for i = 1, math.min(4, #awards) do parts[#parts + 1] = awards[i].award.title .. ": " .. short(awards[i].row.name) end
  local text
  repeat
    text = #parts > 0 and ("[Podium] MVP: %s. %s."):format(short(mvp.name), table.concat(parts, ", "))
      or ("[Podium] MVP: %s."):format(short(mvp.name))
    if #text > 255 then table.remove(parts) end
  until #text <= 255 or #parts == 0
  if #text > 255 then text = text:sub(1, 252) .. "..." end
  return text
end

-- Only to the people you played with: never to /say, where strangers would read the names.
function PD.ShareChannel()
  if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end

function PD.Share()
  local text = PD.ShareText()
  if not text then say("nothing to share yet."); return end
  local channel = PD.ShareChannel()
  if not channel then say("you are not in a group any more, so nothing was sent. " .. text); return end
  -- the 12.x client blocks addon chat at times (chat lockdown): say so instead of raising an error
  if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
    local okL, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
    if okL and locked and not secret(locked) then say("chat is locked by the game right now, so nothing was sent. Try again in a moment."); return end
  end
  if not pcall(SendChatMessage, text, channel) then say("the game blocked the message, so nothing was sent.") end
end

-- Match end ----------------------------------------------------------------------------------
local done = false
local pending, tries = false, 0
PD.MAX_TRIES = 5
PD.SAME_MATCH = 30 * 60

-- The same final scoreboard read twice (a /reload on the score screen) is one match, not two.
function PD.MatchKey(rows, map)
  local names = {}
  for _, r in ipairs(rows) do
    names[#names + 1] = ("%s:%d:%d:%d:%d"):format(tostring(r.name), r.kb or 0, r.dmg or 0, r.heal or 0, r.honor or 0)
  end
  table.sort(names)
  return map .. "|" .. #rows .. "|" .. table.concat(names, ",")
end

function PD.MatchOver()
  pending = false
  if done or not db or PD.Paused() then return end
  local rows = PD.ReadScoreboard()
  if #rows < 2 then
    tries = tries + 1
    if tries >= PD.MAX_TRIES then done = true end -- unreadable board: stop asking until the next battleground
    return
  end
  done = true
  local map = mapName()
  local key = PD.MatchKey(rows, map)
  if db.lastKey == key and db.lastAt and time() - db.lastAt < PD.SAME_MATCH then
    last = db.last or { rows = rows }
    return
  end
  local winner = winnerTeam()
  PD.Awards(rows)
  local rec, news = PD.Record(rows, winner, map, matchSeconds(), time())
  last = { rows = rows, winner = winner, won = rec.won, news = news }
  db.lastKey, db.lastAt, db.last = key, time(), last
  local _, awards = PD.Awards(rows)
  for _, a in ipairs(awards) do
    if PD.IsMe(a.row) then db.shelf[a.award.title] = (db.shelf[a.award.title] or 0) + 1 end
  end
  if db.auto then PD.Show(rows) elseif not db.quiet then for _, n in ipairs(news) do say(n) end end
end

local ev = CreateFrame("Frame")
PD.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("UPDATE_BATTLEFIELD_SCORE")
ev:RegisterEvent("PVP_MATCH_COMPLETE")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "Podium" then return end
    PodiumDB = PodiumDB or {}
    db = PodiumDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = type(v) == "table" and {} or v end end
    PD.db = db
    if type(db.last) == "table" and type(db.last.rows) == "table" then last = db.last end
    if type(PodiumCharDB) ~= "table" then PodiumCharDB = {} end
  elseif event == "PLAYER_ENTERING_WORLD" then
    done, pending, tries = false, false, 0
  elseif db and not done and not pending and not PD.Paused() then
    -- one score request and one pending read at a time: the request itself fires UPDATE_BATTLEFIELD_SCORE
    if event == "PVP_MATCH_COMPLETE" or winnerTeam() ~= nil then
      pending = true
      if RequestBattlefieldScoreData then pcall(RequestBattlefieldScoreData) end
      C_Timer.After(1, PD.MatchOver)
    end
  end
end)

local HELP = "v%s: /podium (last match) | record | history | maps | best | now | shelf | share | auto on|off | quiet | reset"
local HELP2 = "/podium off  pause Podium on this character (nothing opens after matches)  ·  /podium on  resume"
SLASH_PODIUM1 = "/podium"
SlashCmdList.PODIUM = function(input)
  local cmd, rest = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if not db then return end
  if cmd == "off" or cmd == "pause" then
    PodiumCharDB.paused = true
    if frame then frame:Hide() end
    say("paused on this character. /podium on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    PodiumCharDB.paused = false
    say("resumed.")
  elseif cmd == "quiet" then
    db.quiet = not db.quiet
    say(db.quiet and "quiet: no personal-best lines in chat when the window does not open." or "personal-best lines in chat on.")
  elseif cmd == "" and PD.Paused() then say("paused – /podium on to resume")
  elseif cmd == "shelf" then
    local list = {}
    for title, n in pairs(db.shelf) do list[#list + 1] = ("%s x%d"):format(title, n) end
    table.sort(list)
    say(("%s, %d won, MVP %s. Trophies: %s"):format(plural(db.matches, "battleground"), db.wins, plural(db.mvps, "time"),
      #list > 0 and table.concat(list, ", ") or "none yet"))
  elseif cmd == "record" then PD.ShowRecord()
  elseif cmd == "history" then
    local h = PD.HistoryLines(10)
    if #h == 0 then say("no matches stored yet.") else say("last matches:"); for _, l in ipairs(h) do say(l) end end
  elseif cmd == "maps" then
    local m = PD.MapLines()
    if #m == 0 then say("no matches stored yet.") else for _, l in ipairs(m) do say(l) end end
  elseif cmd == "best" then
    local b = PD.BestLines()
    say(#b > 0 and ("personal bests: " .. table.concat(b, ", ")) or "no personal bests yet.")
  elseif cmd == "share" then PD.Share()
  elseif cmd == "auto" then
    if rest == "on" then db.auto = true elseif rest == "off" then db.auto = false else db.auto = not db.auto end
    say("open after every match " .. (db.auto and "on" or "off"))
  elseif cmd == "reset" then
    if rest == "yes" then
      db.history, db.maps, db.best, db.shelf = {}, {}, {}, {}
      db.matches, db.wins, db.mvps = 0, 0, 0
      db.last, db.lastKey, db.lastAt = nil, nil, nil
      last = nil
      say("record, history and trophies cleared.")
    else say("this clears your record, history, bests and trophies. Type /podium reset yes to do it.") end
  elseif cmd == "now" then
    local rows = PD.ReadScoreboard()
    if #rows > 0 then last = { rows = rows }; PD.Show(rows) else say("no scoreboard to read here.") end
  elseif cmd == "help" then say(HELP:format(PD.VERSION)); say(HELP2)
  else PD.Show() end
end
