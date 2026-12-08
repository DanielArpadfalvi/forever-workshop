-- Repwise: what gives reputation, and how much more you need.
-- Every "Reputation with X increased by N" is credited to its source: the quest you just turned in, or the creature
-- you just killed. From that it estimates how many kills or quests are left to the next standing. Learned from the
-- game, account-wide; nothing is sent anywhere.
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetNumFactions = GetNumFactions or (C_Reputation and C_Reputation.GetNumFactions)
local GetFactionInfo = GetFactionInfo or function(i)
  local d = C_Reputation and C_Reputation.GetFactionDataByIndex and C_Reputation.GetFactionDataByIndex(i)
  if not d then return nil end
  return d.name, d.description, d.reaction, d.currentReactionThreshold, d.nextReactionThreshold, d.currentStanding,
    d.atWarWith, d.canToggleAtWar, d.isHeader, d.isCollapsed, d.isHeaderWithRep, d.isWatched, d.isChild, d.factionID
end
Repwise = {}
local R = Repwise
R.VERSION = "0.1.3"
R.QUEST_WINDOW = 3    -- seconds after a turn-in that a gain counts as from the quest
R.KILL_WINDOW = 10    -- seconds after a kill that a gain counts as from that creature

local defaults = { factions = {} }
local lastQuest, lastKill  -- { name, t }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7fe0a0Repwise|r " .. msg) end
R.print = print_

local function pattern(fmt)
  fmt = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  fmt = fmt:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
  return "^" .. fmt .. "$"
end
R.Pattern = pattern

-- The plain message, and the ones with a bonus note after it (racial bonus, reputation buffs on the 12.x client).
function R.Parse(msg)
  local fmts = { FACTION_STANDING_INCREASED or "Reputation with %s increased by %d.", FACTION_STANDING_INCREASED_BONUS,
    FACTION_STANDING_INCREASED_ACH_BONUS, FACTION_STANDING_INCREASED_DOUBLE_BONUS }
  for _, fmt in ipairs(fmts) do
    if type(fmt) == "string" then
      local faction, amount = msg:match(pattern(fmt))
      if faction and tonumber(amount) then return faction, tonumber(amount) end
    end
  end
  -- unknown extra text after the sentence: match its start only
  local base = pattern(FACTION_STANDING_INCREASED or "Reputation with %s increased by %d.")
  local faction, amount = msg:match((base:gsub("%$$", "")))
  if faction and tonumber(amount) then return faction, tonumber(amount) end
end

-- Who gave it: the quest just turned in, else the creature just killed.
function R.Source(now)
  if lastQuest and now - lastQuest.t <= R.QUEST_WINDOW then return "quest", lastQuest.name end
  if lastKill and now - lastKill.t <= R.KILL_WINDOW then return "kill", lastKill.name end
  return "other", "Other"
end

function R.Gain(faction, amount, now)
  now = now or GetTime()
  local kind, name = R.Source(now)
  local f = R.db.factions[faction] or { sources = {}, total = 0 }
  R.db.factions[faction] = f
  local key = kind .. ":" .. name
  local s = f.sources[key] or { kind = kind, name = name, count = 0, total = 0 }
  f.sources[key] = s
  s.count, s.total, s.last = s.count + 1, s.total + amount, amount
  f.total = f.total + amount
  return s
end

local function plain(v) return type(v) == "string" and not (issecretvalue and issecretvalue(v)) and v or nil end
function R.NoteQuest(name) lastQuest = { name = plain(name) or "a quest", t = GetTime() } end
-- in dungeons the target's name can be hidden (secret value): it is skipped, the gain then counts as "Other"
function R.NoteKill(name) name = plain(name); if name then lastKill = { name = name, t = GetTime() } end end

-- Standing from the reputation panel: name -> { standing, left, label }
function R.Standings()
  local out = {}
  if not GetNumFactions then return out end
  for i = 1, GetNumFactions() do
    local name, _, standing, barMin, barMax, value, _, _, isHeader = GetFactionInfo(i)
    if name and not isHeader then
      local nextLabel = _G["FACTION_STANDING_LABEL" .. (standing + 1)]
      out[name] = { standing = standing, left = barMax - value, next = standing < 8 and nextLabel or nil }
    end
  end
  return out
end

-- Best sources for a faction, by average gain, with how many are needed for `left`.
function R.Plan(faction, left)
  local f = R.db.factions[faction]
  if not f then return {} end
  local out = {}
  for _, s in pairs(f.sources) do
    if s.kind ~= "other" then
      local avg = s.total / s.count
      out[#out + 1] = { name = s.name, kind = s.kind, avg = avg, count = s.count, need = left and math.ceil(left / avg) or nil }
    end
  end
  table.sort(out, function(a, b) return a.avg > b.avg end)
  return out
end

local function fmtAvg(a) return (a == math.floor(a)) and string.format("%d", a) or string.format("%.1f", a) end

function R.PlanLine(p)
  local what = p.kind == "quest" and ("quest " .. p.name) or p.name
  local need = p.need and string.format(": %d more", p.need) or ""
  return string.format("%s +%s each (seen %d)%s", what, fmtAvg(p.avg), p.count, need)
end

local function findFaction(text)
  text = text:lower()
  for name in pairs(R.db.factions) do if name:lower() == text then return name end end
  for name in pairs(R.db.factions) do if name:lower():find(text, 1, true) then return name end end
end

function R.Show(faction)
  local st = R.Standings()[faction]
  local left = st and st.next and st.left or nil
  local head = st and st.next and string.format("%d to %s", st.left, st.next) or "standing unknown"
  print_(string.format("|cffffffff%s|r: %s (%d gained so far)", faction, head, R.db.factions[faction].total))
  for i, p in ipairs(R.Plan(faction, left)) do
    if i > 5 then break end
    print_("   " .. R.PlanLine(p))
  end
end

local function help() print_("/rep  factions you gained with  ·  /rep <faction>  what gives it and how many more  ·  /rep forget") end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd = text:lower()
  if cmd == "help" then help()
  elseif cmd == "forget" then R.db.factions = {}; print_("Forgot all reputation sources.")
  elseif cmd == "" then
    local names = {}
    for name, f in pairs(R.db.factions) do names[#names + 1] = name end
    if #names == 0 then print_("No reputation gains seen yet."); help(); return end
    table.sort(names, function(a, b) return R.db.factions[a].total > R.db.factions[b].total end)
    local st = R.Standings()
    for i, name in ipairs(names) do
      if i > 10 then break end
      local s = st[name]
      local best = R.Plan(name, s and s.next and s.left)[1]
      local tail = best and (", best: " .. R.PlanLine(best)) or ""
      print_(string.format("|cffffffff%s|r%s%s", name, s and s.next and string.format(" (%d to %s)", s.left, s.next) or "", tail))
    end
  else
    local f = findFaction(text)
    if f then R.Show(f) else print_("No gains seen with \"" .. text .. "\" yet.") end
  end
end

function R.OnEvent(_, e, a1)
  if hasSecret(a1) then return end
  if e == "PLAYER_LOGIN" then R.Init()
  elseif e == "CHAT_MSG_COMBAT_FACTION_CHANGE" then
    local faction, amount = R.Parse(a1 or "")
    if faction then R.Gain(faction, amount) end
  elseif e == "QUEST_TURNED_IN" then
    local title = C_QuestLog and C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(a1) or R.pendingTitle
    R.NoteQuest(title)
  elseif e == "QUEST_COMPLETE" then R.pendingTitle = GetTitleText and GetTitleText() or nil
  elseif e == "PLAYER_TARGET_CHANGED" or e == "UNIT_HEALTH" then
    local dead = UnitExists("target") and UnitIsDead("target")
    if issecretvalue and issecretvalue(dead) then dead = false end
    if (e == "PLAYER_TARGET_CHANGED" or a1 == "target") and dead and not UnitIsPlayer("target") then
      R.NoteKill(UnitName("target"))
    end
  end
end

function R.Init()
  RepwiseDB = RepwiseDB or {}
  for k, v in pairs(defaults) do if RepwiseDB[k] == nil then RepwiseDB[k] = (type(v) == "table") and {} or v end end
  R.db = RepwiseDB
  SLASH_REPWISE1 = "/rep"; SLASH_REPWISE2 = "/repwise"
  SlashCmdList.REPWISE = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_COMBAT_FACTION_CHANGE", "QUEST_TURNED_IN", "QUEST_COMPLETE", "PLAYER_TARGET_CHANGED", "UNIT_HEALTH" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
