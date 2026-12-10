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
R.VERSION = "0.1.6"
R.MAX_SOURCES = 200   -- per faction in the saved data; the least seen go first
R.cmd = "/rep"
R.CLOSE_GRACE = 2     -- seconds after the reward window closes that a gain still counts as from it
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
-- The server usually sends the reputation lines before QUEST_TURNED_IN: while a quest's reward window is open
-- (and for a moment after it closes) a gain is that quest's.
function R.Source(now)
  if R.pendingAt and (not R.closedAt or now - R.closedAt <= R.CLOSE_GRACE) then
    return "quest", (type(R.pendingTitle) == "string" and not (issecretvalue and issecretvalue(R.pendingTitle)) and R.pendingTitle) or "a quest"
  end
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

local function standingOf(standing, barMax, value)
  if type(standing) ~= "number" or type(barMax) ~= "number" or type(value) ~= "number" then return nil end
  local nextLabel = _G["FACTION_STANDING_LABEL" .. (standing + 1)]
  return { standing = standing, left = barMax - value, next = standing < 8 and nextLabel or nil }
end

-- One faction by its ID, also when its header is collapsed in the reputation panel.
function R.ByID(id)
  if not id then return nil end
  if C_Reputation and C_Reputation.GetFactionDataByID then
    local ok, d = pcall(C_Reputation.GetFactionDataByID, id)
    if ok and type(d) == "table" and d.name then
      return d.name, standingOf(d.reaction, d.nextReactionThreshold, d.currentStanding)
    end
  end
  if GetFactionInfoByID then
    local ok, name, _, standing, _, barMax, value = pcall(GetFactionInfoByID, id)
    if ok and name then return name, standingOf(standing, barMax, value) end
  end
end

-- Standing from the reputation panel: name -> { standing, left, label }. Faction IDs seen there are remembered, so
-- factions under a collapsed header are still found by ID.
function R.Standings()
  local out = {}
  if GetNumFactions then
    for i = 1, GetNumFactions() do
      local name, _, standing, barMin, barMax, value, _, _, isHeader, _, hasRep, _, _, id = GetFactionInfo(i)
      if name and (not isHeader or hasRep) then
        out[name] = standingOf(standing, barMax, value)
        if id and R.db then R.db.ids = R.db.ids or {}; R.db.ids[name] = id end
      end
    end
  end
  for name, id in pairs(R.db and R.db.ids or {}) do
    if not out[name] then
      local _, st = R.ByID(id)
      out[name] = st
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

-- An exact name first; several partial matches come back as a list instead of one picked at random.
local function findFaction(text)
  text = text:lower()
  for name in pairs(R.db.factions) do if name:lower() == text then return name end end
  local found = {}
  for name in pairs(R.db.factions) do if name:lower():find(text, 1, true) then found[#found + 1] = name end end
  table.sort(found)
  if #found == 1 then return found[1] end
  return nil, found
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

local function help()
  local c = R.cmd
  print_(c .. "  factions you gained with  ·  " .. c .. " <faction>  what gives it and how many more  ·  " .. c .. " forget")
end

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
    local f, several = findFaction(text)
    if f then R.Show(f)
    elseif several and #several > 1 then print_("Which one? " .. table.concat(several, ", "))
    else print_("No gains seen with \"" .. text .. "\" yet.") end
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
    R.pendingAt, R.closedAt, R.pendingTitle = nil, nil, nil
  elseif e == "QUEST_COMPLETE" then
    R.pendingTitle = GetTitleText and GetTitleText() or nil
    R.pendingAt, R.closedAt = GetTime(), nil
  elseif e == "QUEST_FINISHED" then
    if R.pendingAt and not R.closedAt then R.closedAt = GetTime() end
  elseif e == "UNIT_HEALTH" and a1 == "target" then
    -- the moment the target dies (not retargeting an old corpse later)
    local ok, kill = pcall(function()
      local dead = UnitExists("target") and UnitIsDead("target")
      if issecretvalue and issecretvalue(dead) then return false end
      if not dead then return false end
      local isPlayer = UnitIsPlayer("target")
      if issecretvalue and issecretvalue(isPlayer) then return false end
      return not isPlayer
    end)
    if ok and kill then R.NoteKill(UnitName("target")) end
  end
end

local function finite(v) return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge end
local KINDS = { quest = true, kill = true, other = true }

-- Saved data from an older or damaged file: a fresh table with only valid entries, each faction capped.
function R.Sanitize(db)
  local out = { factions = {}, ids = {} }
  if type(db) ~= "table" then return out end
  if type(db.factions) == "table" then
    for fname, f in pairs(db.factions) do
      if type(fname) == "string" and fname ~= "" and type(f) == "table" and type(f.sources) == "table" then
        local list = {}
        for _, src in pairs(f.sources) do
          if type(src) == "table" and KINDS[src.kind] and type(src.name) == "string" and finite(src.count) and src.count >= 1
            and finite(src.total) and src.total > 0 then
            list[#list + 1] = { kind = src.kind, name = src.name, count = math.floor(src.count), total = src.total,
              last = finite(src.last) and src.last or nil }
          end
        end
        if #list > 0 then
          table.sort(list, function(a, b) if a.count ~= b.count then return a.count > b.count end return a.name < b.name end)
          local nf = { sources = {}, total = 0 }
          for i, src in ipairs(list) do
            if i > R.MAX_SOURCES then break end
            nf.sources[src.kind .. ":" .. src.name] = src
          end
          nf.total = (finite(f.total) and f.total > 0) and f.total or 0
          if nf.total == 0 then for _, src in ipairs(list) do nf.total = nf.total + src.total end end
          out.factions[fname] = nf
        end
      end
    end
  end
  if type(db.ids) == "table" then
    for name, id in pairs(db.ids) do
      if type(name) == "string" and finite(id) and id > 0 then out.ids[name] = math.floor(id) end
    end
  end
  return out
end

-- Is a slash command already used by the game or another addon?
function R.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "REPWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function R.Init()
  RepwiseDB = R.Sanitize(RepwiseDB)
  R.db = RepwiseDB
  -- the long form always; the short /rep only if nothing else has it
  SLASH_REPWISE1 = "/repwise"
  if SLASH_REPWISE2 == "/rep" or not R.SlashTaken("/rep") then SLASH_REPWISE2 = "/rep" end
  R.cmd = SLASH_REPWISE2 == "/rep" and "/rep" or "/repwise"
  SlashCmdList.REPWISE = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_COMBAT_FACTION_CHANGE", "QUEST_TURNED_IN", "QUEST_COMPLETE", "QUEST_FINISHED", "UNIT_HEALTH" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
