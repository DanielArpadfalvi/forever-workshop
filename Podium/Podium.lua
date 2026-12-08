-- Podium: an MVP screen after every battleground.
-- Reads only the final scoreboard once the match is over (no combat log), names an
-- MVP and hands out awards to players on both teams, and keeps your own trophy shelf.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local PD = {}
_G.Podium = PD
PD.VERSION = "0.1.1"
local DEFAULTS = { auto = true, shelf = {}, matches = 0, wins = 0, mvps = 0 }
local db

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffc94dPodium:|r " .. msg) end

local function num(v)
  if issecretvalue and issecretvalue(v) then return 0 end
  return type(v) == "number" and v or 0
end

-- One row per player: name, team (0 Horde, 1 Alliance), kb, hk, deaths, dmg, heal, obj, class
function PD.ReadScoreboard()
  local rows = {}
  local n = GetNumBattlefieldScores and GetNumBattlefieldScores() or 0
  for i = 1, n do
    local r
    if C_PvP and C_PvP.GetScoreInfo then
      local ok, s = pcall(C_PvP.GetScoreInfo, i)
      if ok and type(s) == "table" and type(s.name) == "string" then
        local obj = 0
        for _, st in ipairs(s.stats or {}) do obj = obj + num(st.pvpStatValue) end
        r = { name = s.name, team = s.faction, kb = num(s.killingBlows), hk = num(s.honorableKills),
          deaths = num(s.deaths), dmg = num(s.damageDone), heal = num(s.healingDone), obj = obj, class = s.classToken }
      end
    end
    if not r and GetBattlefieldScore then
      local ok, name, kb, hk, deaths, _, faction, _, _, _, classToken, dmg, heal = pcall(GetBattlefieldScore, i)
      if ok and type(name) == "string" then
        local obj = 0
        local cols = GetNumBattlefieldStats and GetNumBattlefieldStats() or 0
        for c = 1, cols do obj = obj + num(GetBattlefieldStatData(i, c)) end
        r = { name = name, team = faction, kb = num(kb), hk = num(hk), deaths = num(deaths),
          dmg = num(dmg), heal = num(heal), obj = obj, class = classToken }
      end
    end
    if r then rows[#rows + 1] = r end
  end
  return rows
end

-- MVP score: share of each column's total, so a healer and a flag runner can win too.
function PD.Score(rows)
  local tot = { kb = 0, hk = 0, dmg = 0, heal = 0, obj = 0 }
  for _, r in ipairs(rows) do for k in pairs(tot) do tot[k] = tot[k] + r[k] end end
  local W = { kb = 3, hk = 1, dmg = 2, heal = 2, obj = 3 }
  for _, r in ipairs(rows) do
    local s = 0
    for k, w in pairs(W) do if tot[k] > 0 then s = s + w * r[k] / tot[k] end end
    r.score = s * 100 - r.deaths * 0.5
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
  local out = {}
  for _, a in ipairs(PD.AWARDS) do
    local r = best(rows, a.key, a.minimum)
    if r then out[#out + 1] = { award = a, row = r } end
  end
  -- Iron Skin: fewest deaths among players who were really in the fight
  local fighters = {}
  for _, r in ipairs(rows) do if r.hk >= 5 then fighters[#fighters + 1] = r end end
  local iron = best(fighters, "deaths", 0, true)
  if iron then out[#out + 1] = { award = { id = "iron", title = "Iron Skin", what = "fewest deaths in the thick of it" }, row = iron } end
  return rows[1], out
end

local function fmt(v)
  if v >= 1000000 then return ("%.1fM"):format(v / 1000000) end
  if v >= 1000 then return ("%.0fk"):format(v / 1000) end
  return tostring(v)
end
PD.Fmt = fmt

-- Window -----------------------------------------------------------------------------------
local frame, last
function PD.Show(rows, winner)
  rows = rows or (last and last.rows)
  if not rows or #rows == 0 then say("no scoreboard yet. Finish a battleground first."); return end
  local mvp, awards = PD.Awards(rows)
  if not frame then
    frame = CreateFrame("Frame", "PodiumFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(440, 380); frame:SetPoint("CENTER", 0, 60)
    frame:SetMovable(true); frame:EnableMouse(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving); frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    tinsert(UISpecialFrames, "PodiumFrame")
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); frame.title:SetPoint("TOP", 0, -5)
    frame.title:SetText("Podium")
    frame.top = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge"); frame.top:SetPoint("TOP", 0, -36)
    frame.sub = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); frame.sub:SetPoint("TOP", 0, -66)
    frame.body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.body:SetPoint("TOPLEFT", 20, -96); frame.body:SetWidth(400); frame.body:SetJustifyH("LEFT"); frame.body:SetSpacing(4)
    local share = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    share:SetSize(150, 24); share:SetPoint("BOTTOM", 0, 14); share:SetText("Share the podium")
    share:SetScript("OnClick", function() PD.Share() end)
  end
  frame.top:SetText("|cffffc94dMVP:|r " .. mvp.name)
  local podium = {}
  for i = 2, math.min(3, #rows) do podium[#podium + 1] = ("%d. %s"):format(i, rows[i].name) end
  frame.sub:SetText(table.concat(podium, "   "))
  local me = UnitName("player")
  local lines = {}
  for _, a in ipairs(awards) do
    local who = a.row.name == me and ("|cff66ff66" .. a.row.name .. " (you)|r") or a.row.name
    local val = a.award.key and (" (" .. fmt(a.row[a.award.key]) .. ")") or ""
    lines[#lines + 1] = ("|cffffd100%s|r: %s%s\n   %s"):format(a.award.title, who, val, a.award.what)
  end
  for i, r in ipairs(rows) do
    if r.name == me then lines[#lines + 1] = ("\nYou finished |cffffd100#%d of %d|r."):format(i, #rows) end
  end
  frame.body:SetText(table.concat(lines, "\n"))
  frame:Show()
end

function PD.ShareText()
  if not last then return nil end
  local mvp, awards = PD.Awards(last.rows)
  local parts = {}
  for i = 1, math.min(4, #awards) do parts[#parts + 1] = awards[i].award.title .. ": " .. awards[i].row.name end
  return ("[Podium] MVP: %s. %s."):format(mvp.name, table.concat(parts, ", "))
end

function PD.Share()
  local text = PD.ShareText()
  if not text then return end
  local channel = (IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE)) and "INSTANCE_CHAT"
    or (IsInGroup and IsInGroup()) and "PARTY" or "SAY"
  SendChatMessage(text, channel)
end

-- Match end ----------------------------------------------------------------------------------
local done = false
function PD.MatchOver()
  if done then return end
  local rows = PD.ReadScoreboard()
  if #rows < 2 then return end
  done = true
  local winner = GetBattlefieldWinner and GetBattlefieldWinner()
  last = { rows = rows, winner = winner }
  local mvp, awards = PD.Awards(rows)
  local me = UnitName("player")
  db.matches = db.matches + 1
  local myTeam
  for _, r in ipairs(rows) do if r.name == me then myTeam = r.team end end
  if winner and myTeam and winner == myTeam then db.wins = db.wins + 1 end
  if mvp.name == me then db.mvps = db.mvps + 1 end
  for _, a in ipairs(awards) do
    if a.row.name == me then db.shelf[a.award.title] = (db.shelf[a.award.title] or 0) + 1 end
  end
  if db.auto then PD.Show(rows, winner) end
end

local ev = CreateFrame("Frame")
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
  elseif event == "PLAYER_ENTERING_WORLD" then
    done = false
  elseif db then
    local winner = GetBattlefieldWinner and GetBattlefieldWinner()
    if event == "PVP_MATCH_COMPLETE" or winner then
      if RequestBattlefieldScoreData then RequestBattlefieldScoreData() end
      C_Timer.After(1, PD.MatchOver)
    end
  end
end)

SLASH_PODIUM1 = "/podium"
SlashCmdList.PODIUM = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if cmd == "shelf" then
    local list = {}
    for title, n in pairs(db.shelf) do list[#list + 1] = ("%s x%d"):format(title, n) end
    table.sort(list)
    say(("%d battlegrounds, %d won, %d times MVP. Trophies: %s"):format(db.matches, db.wins, db.mvps,
      #list > 0 and table.concat(list, ", ") or "none yet"))
  elseif cmd == "share" then PD.Share()
  elseif cmd == "auto" then db.auto = not db.auto; say("open after every match " .. (db.auto and "on" or "off"))
  elseif cmd == "now" then
    local rows = PD.ReadScoreboard()
    if #rows > 0 then last = { rows = rows }; PD.Show(rows) else say("no scoreboard to read here.") end
  elseif cmd == "help" then say("v" .. PD.VERSION .. ": /podium (last match) | now | shelf | share | auto")
  else PD.Show() end
end
