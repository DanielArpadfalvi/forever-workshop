-- Questscribe: write down a quest chain while you play it.
-- Forever reworked many zones, so old quest guides are often wrong. Questscribe records every quest you accept and
-- turn in: the NPC, the zone, the coordinates and your level. Name a chain ("Onyxia attunement"), play it, then copy a
-- clean step list out of the game for your notes, your guild or a guide site. Nothing is sent anywhere.
Questscribe = {}
local Q = Questscribe
Q.VERSION = "0.2.0"
Q.MIN_SECS = 30     -- shorter accept-to-turn-in times are not used for XP per minute
Q.MAX_LOG = 400

local defaults = { log = {}, chains = {}, active = nil, quests = {} }
local acceptedAt = {}  -- quest id -> GetTime() of accepting, this session only

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc9a0ffQuestscribe|r " .. msg) end
Q.print = print_

local function title(id)
  if C_QuestLog and C_QuestLog.GetTitleForQuestID then
    local t = C_QuestLog.GetTitleForQuestID(id)
    if t and t ~= "" then return t end
  end
  return Q.lastTitle or ("Quest " .. tostring(id))
end

local function where()
  local zone = GetZoneText and GetZoneText() or "?"
  local sub = GetSubZoneText and GetSubZoneText() or ""
  local x, y
  if C_Map and C_Map.GetBestMapForUnit then
    local map = C_Map.GetBestMapForUnit("player")
    local pos = map and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
    if pos then
      if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
    end
  end
  return zone, (sub ~= "" and sub ~= zone) and sub or nil, x and math.floor(x * 1000 + 0.5) / 10, y and math.floor(y * 1000 + 0.5) / 10
end

-- The NPC (or object) you are talking to, remembered when the quest window opens.
function Q.RememberNPC()
  local n = UnitName("npc")
  Q.npc = n
  if GetTitleText then Q.lastTitle = GetTitleText() end
end

function Q.Add(kind, id, extra)
  local zone, sub, x, y = where()
  local e = { kind = kind, id = id, title = title(id), npc = Q.npc, zone = zone, sub = sub, x = x, y = y,
    level = UnitLevel("player") or 0, t = time() }
  if extra then for k, v in pairs(extra) do e[k] = v end end
  table.insert(Q.db.log, e)
  while #Q.db.log > Q.MAX_LOG do table.remove(Q.db.log, 1) end
  if Q.db.active then
    local ch = Q.db.chains[Q.db.active]
    if ch then table.insert(ch.steps, e) end
  end
  if Q.Refresh then Q.Refresh() end
  return e
end

function Q.OnAccepted(a, b)
  -- retail: QUEST_ACCEPTED(questID); classic: QUEST_ACCEPTED(logIndex, questID)
  local id = b or a
  if not id then return end
  acceptedAt[id] = GetTime()
  Q.Add("accept", id)
end

-- Time from accepting to turning in (same session only, so logged-out time never counts) and the XP it gave.
function Q.RecordRun(id, xp)
  local t0 = acceptedAt[id]
  acceptedAt[id] = nil
  if not t0 then return nil end
  local secs = GetTime() - t0
  local q = Q.db.quests[id] or { runs = {} }
  Q.db.quests[id] = q
  q.title = title(id)
  table.insert(q.runs, { secs = secs, xp = xp or 0, level = UnitLevel("player") or 0 })
  while #q.runs > 3 do table.remove(q.runs, 1) end
  return secs
end

-- Quests by experience per minute, best first.
function Q.Fastest(minLevel, maxLevel)
  local out = {}
  for id, q in pairs(Q.db.quests) do
    local secs, xp, n, level = 0, 0, 0, 0
    for _, r in ipairs(q.runs) do
      if r.secs >= Q.MIN_SECS and r.xp > 0 and (not minLevel or (r.level >= minLevel and r.level <= maxLevel)) then
        secs, xp, n, level = secs + r.secs, xp + r.xp, n + 1, r.level
      end
    end
    if n > 0 then out[#out + 1] = { id = id, title = q.title, perMin = xp / secs * 60, mins = secs / n / 60, xp = xp / n, level = level } end
  end
  table.sort(out, function(a, b) return a.perMin > b.perMin end)
  return out
end

function Q.OnTurnedIn(id, xp, money)
  if not id then return end
  local secs = Q.RecordRun(id, xp)
  Q.Add("turnin", id, { xp = xp, money = money, secs = secs })
end

-- Chains
function Q.Start(name)
  name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then print_("Name the chain: /scribe start Onyxia attunement"); return end
  Q.db.chains[name] = Q.db.chains[name] or { name = name, steps = {}, started = time() }
  Q.db.active = name
  print_("Recording \"" .. name .. "\". Every quest you accept or turn in is added. /scribe stop when done.")
  if Q.Refresh then Q.Refresh() end
end

function Q.Stop()
  if not Q.db.active then print_("Nothing is being recorded."); return end
  local ch = Q.db.chains[Q.db.active]
  print_(string.format("Stopped \"%s\" with %d entries. /scribe export to copy it.", Q.db.active, ch and #ch.steps or 0))
  Q.db.active = nil
  if Q.Refresh then Q.Refresh() end
end

local function coord(e)
  if e.x and e.y then return string.format(" (%.1f, %.1f)", e.x, e.y) end
  return ""
end

local function place(e)
  local p = e.zone or "?"
  if e.sub then p = e.sub .. ", " .. p end
  return p .. coord(e)
end

-- Merge accept and turn-in into one step per quest, in the order quests were first seen.
function Q.Steps(entries)
  local steps, byId = {}, {}
  for _, e in ipairs(entries) do
    local s = byId[e.id]
    if not s then
      s = { id = e.id, title = e.title }
      byId[e.id] = s
      steps[#steps + 1] = s
    end
    if e.kind == "accept" then s.accept = e else s.turnin = e end
    if e.title and not e.title:match("^Quest %d+$") then s.title = e.title end
  end
  return steps
end

function Q.Export(name)
  local ch = name and Q.db.chains[name]
  local entries = ch and ch.steps or Q.db.log
  local steps = Q.Steps(entries)
  local out = {}
  out[#out + 1] = "## " .. (ch and ch.name or "Recent quests")
  out[#out + 1] = string.format("Recorded with Questscribe %s on WoW: Forever, %s.", Q.VERSION, date("%Y-%m-%d"))
  out[#out + 1] = ""
  for i, s in ipairs(steps) do
    out[#out + 1] = string.format("%d. **%s** (quest %s)", i, s.title or "?", tostring(s.id))
    if s.accept then
      out[#out + 1] = string.format("   - Start: %s, %s, level %d", s.accept.npc or "?", place(s.accept), s.accept.level or 0)
    end
    if s.turnin then
      out[#out + 1] = string.format("   - Turn in: %s, %s, level %d", s.turnin.npc or "?", place(s.turnin), s.turnin.level or 0)
    end
  end
  return table.concat(out, "\n"), #steps
end

function Q.ChainNames()
  local n = {}
  for k in pairs(Q.db.chains) do n[#n + 1] = k end
  table.sort(n)
  return n
end

local function help()
  print_("/scribe  window  ·  /scribe start <name>  ·  /scribe stop  ·  /scribe export [name]  ·  /scribe chains  ·  /scribe fast [all]  ·  /scribe delete <name>  ·  /scribe clear")
end

function Q.Slash(msg)
  local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "" then if Q.Toggle then Q.Toggle() end
  elseif cmd == "start" then Q.Start(arg)
  elseif cmd == "stop" then Q.Stop()
  elseif cmd == "export" then
    local name = arg ~= "" and arg or Q.db.active
    if name and not Q.db.chains[name] then print_("No chain called \"" .. name .. "\"."); return end
    local text, n = Q.Export(name)
    if Q.ShowExport then Q.ShowExport(text) end
    print_(string.format("%d quests ready to copy (Ctrl+A, Ctrl+C).", n))
  elseif cmd == "chains" then
    local names = Q.ChainNames()
    if #names == 0 then print_("No chains yet. /scribe start <name>") end
    for _, n in ipairs(names) do
      print_(string.format("%s: %d entries%s", n, #Q.db.chains[n].steps, Q.db.active == n and " (recording)" or ""))
    end
  elseif cmd == "fast" then
    local lvl = UnitLevel("player") or 0
    local list = arg == "all" and Q.Fastest() or Q.Fastest(lvl - 3, lvl + 3)
    if #list == 0 then print_("No timed quests yet" .. (arg == "all" and "" or " near your level") .. ". Times count from accepting to turning in, in one session."); return end
    print_("Quests by experience per minute" .. (arg == "all" and "" or string.format(" (levels %d-%d)", lvl - 3, lvl + 3)) .. ":")
    for i, q in ipairs(list) do
      if i > 10 then break end
      print_(string.format("   %s: |cffffffff%d xp/min|r (%d xp in %.0f min, level %d)", q.title, math.floor(q.perMin + 0.5), math.floor(q.xp + 0.5), math.max(1, q.mins), q.level))
    end
  elseif cmd == "delete" then
    if Q.db.chains[arg] then
      Q.db.chains[arg] = nil
      if Q.db.active == arg then Q.db.active = nil end
      print_("Deleted \"" .. arg .. "\".")
    else print_("No chain called \"" .. arg .. "\".") end
  elseif cmd == "clear" then
    Q.db.log = {}; print_("Recent quest log cleared. Chains are kept.")
  else help() end
  if Q.Refresh then Q.Refresh() end
end

function Q.OnEvent(_, e, ...)
  if e == "PLAYER_LOGIN" then Q.Init()
  elseif e == "QUEST_DETAIL" or e == "QUEST_PROGRESS" or e == "QUEST_COMPLETE" or e == "GOSSIP_SHOW" then Q.RememberNPC()
  elseif e == "QUEST_ACCEPTED" then Q.OnAccepted(...)
  elseif e == "QUEST_TURNED_IN" then Q.OnTurnedIn(...)
  end
end

function Q.Init()
  QuestscribeDB = QuestscribeDB or {}
  for k, v in pairs(defaults) do if QuestscribeDB[k] == nil and v ~= nil then QuestscribeDB[k] = (type(v) == "table") and {} or v end end
  Q.db = QuestscribeDB
  if Q.db.active and not Q.db.chains[Q.db.active] then Q.db.active = nil end
  if Q.db.active then print_("Still recording \"" .. Q.db.active .. "\". /scribe stop when done.") end
  SLASH_QUESTSCRIBE1 = "/scribe"; SLASH_QUESTSCRIBE2 = "/questscribe"
  SlashCmdList.QUESTSCRIBE = Q.Slash
end

Q.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "GOSSIP_SHOW", "QUEST_ACCEPTED", "QUEST_TURNED_IN" }) do
  Q.frame:RegisterEvent(e)
end
Q.frame:SetScript("OnEvent", Q.OnEvent)
