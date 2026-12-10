-- Questscribe: write down a quest chain while you play it.
-- Forever reworked many zones, so old quest guides are often wrong. Questscribe records every quest you accept and
-- turn in: the NPC, the zone, the coordinates and your level. Name a chain ("Onyxia attunement"), play it, then copy a
-- clean step list out of the game for your notes, your guild or a guide site. Nothing is sent anywhere.
Questscribe = {}
local Q = Questscribe
Q.VERSION = "0.2.4"
Q.MIN_SECS = 30     -- shorter accept-to-turn-in times are not used for XP per minute
Q.MAX_LOG = 400
Q.NPC_SECS = 60     -- the NPC you talked to counts for a quest accepted or turned in within this time
Q.CLOSE_GRACE = 3   -- ...but only this long after its window closed (accepting closes it a moment before the event)
Q.MAX_TIMERS = 60
Q.MAX_STEPS = 400   -- entries kept per chain
Q.MAX_CHAINS = 100

local defaults = { log = {}, chains = {}, active = nil, quests = {}, timers = {} }
local acceptedAt = {}  -- quest id -> GetTime() of accepting; saved as played seconds at logout, so /reload keeps it
Q.acceptedAt = acceptedAt

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function str(v) if type(v) == "string" and not secret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not secret(v) then return v end end

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc9a0ffQuestscribe|r " .. msg) end
Q.print = print_

-- Paused on this character (/scribe off): nothing is recorded and nothing is said at login.
function Q.Paused() return QuestscribeCharDB and QuestscribeCharDB.paused and true or false end

local function title(id)
  if C_QuestLog and C_QuestLog.GetTitleForQuestID then
    local ok, t = pcall(C_QuestLog.GetTitleForQuestID, id)
    t = ok and str(t)
    if t then return t end
  end
  return Q.FreshNPC() and Q.lastTitle or ("Quest " .. tostring(id))
end

local function where()
  local zone = GetZoneText and str(GetZoneText()) or "?"
  local sub = GetSubZoneText and str(GetSubZoneText()) or ""
  local x, y
  if C_Map and C_Map.GetBestMapForUnit then
    pcall(function()
      local map = C_Map.GetBestMapForUnit("player")
      local pos = map and not secret(map) and C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
      if pos then
        if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
      end
    end)
    x, y = num(x), num(y)
    if not (x and y) or (x == 0 and y == 0) then x, y = nil, nil end
  end
  return zone, (sub ~= "" and sub ~= zone) and sub or nil, x and math.floor(x * 1000 + 0.5) / 10, y and math.floor(y * 1000 + 0.5) / 10
end

-- The NPC (or object) you are talking to, remembered when the quest window opens.
function Q.RememberNPC()
  Q.npc = str(UnitName("npc"))
  -- a quest a party member shares opens the quest window with that player as "npc"
  local isPlayer = UnitIsPlayer and UnitIsPlayer("npc")
  if isPlayer and not (issecretvalue and issecretvalue(isPlayer)) then Q.npc = nil end
  Q.closedAt = nil
  Q.lastTitle = GetTitleText and str(GetTitleText()) or nil
  Q.npcAt = GetTime()
end

-- A quest from an item, a shared quest or an escort has no NPC window: an old NPC must not be written down for it.
function Q.FreshNPC()
  if Q.npcAt == nil or GetTime() - Q.npcAt > Q.NPC_SECS then return false end
  if Q.closedAt and GetTime() - Q.closedAt > Q.CLOSE_GRACE then return false end
  return true
end

function Q.Add(kind, id, extra)
  local zone, sub, x, y = where()
  local e = { kind = kind, id = id, title = title(id), npc = Q.FreshNPC() and Q.npc or nil, zone = zone, sub = sub, x = x, y = y,
    level = UnitLevel("player") or 0, t = time() }
  if extra then for k, v in pairs(extra) do e[k] = v end end
  table.insert(Q.db.log, e)
  while #Q.db.log > Q.MAX_LOG do table.remove(Q.db.log, 1) end
  if Q.db.active then
    local ch = Q.db.chains[Q.db.active]
    if ch then
      table.insert(ch.steps, e)
      while #ch.steps > Q.MAX_STEPS do table.remove(ch.steps, 1) end
    end
  end
  if Q.Refresh then Q.Refresh() end
  return e
end

function Q.OnAccepted(a, b)
  -- retail: QUEST_ACCEPTED(questID); classic: QUEST_ACCEPTED(logIndex, questID)
  local id = num(b) or num(a)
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
  table.insert(q.runs, { secs = secs, xp = num(xp) or 0, level = UnitLevel("player") or 0 })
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
  id, xp, money = num(id), num(xp), num(money)
  if not id then return end
  local secs = Q.RecordRun(id, xp)
  Q.Add("turnin", id, { xp = xp, money = money, secs = secs })
end

-- Chains. Names keep the case they were started with, but are found in any case ("/scribe export onyxia attunement").
function Q.Find(name)
  if not name or name == "" then return nil end
  if Q.db.chains[name] then return name end
  local low = name:lower()
  for k in pairs(Q.db.chains) do if k:lower() == low then return k end end
end

function Q.Start(name)
  name = (name or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then print_("Name the chain: /scribe start Onyxia attunement"); return end
  name = Q.Find(name) or name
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
  local c = Q.CMD or "/questscribe"
  print_((("/scribe  window  ·  /scribe start <name>  ·  /scribe stop  ·  /scribe export [name]  ·  /scribe chains  ·  /scribe fast [all]  ·  /scribe delete <name>  ·  /scribe clear"):gsub("/scribe", c)))
  print_((("/scribe off  pause Questscribe on this character (no recording)  ·  /scribe on  resume"):gsub("/scribe", c)))
end

function Q.Slash(msg)
  local cmd, arg = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "off" or cmd == "pause" then
    QuestscribeCharDB.paused = true
    if Q.Frame and Q.Frame() then Q.Frame():Hide() end
    if Q.ExportFrame and Q.ExportFrame() then Q.ExportFrame():Hide() end
    print_("Paused on this character: quests are not recorded. /scribe on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    QuestscribeCharDB.paused = false
    print_("Resumed.")
  elseif cmd == "" and Q.Paused() then print_("paused – /scribe on to resume")
  elseif cmd == "" then if Q.Toggle then Q.Toggle() end
  elseif cmd == "start" then Q.Start(arg)
  elseif cmd == "stop" then Q.Stop()
  elseif cmd == "export" then
    local name = arg ~= "" and arg or Q.db.active
    if name and not Q.Find(name) then print_("No chain called \"" .. name .. "\"."); return end
    name = name and Q.Find(name)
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
    arg = Q.Find(arg) or arg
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
  elseif e == "PLAYER_LOGOUT" then Q.SaveTimers()
  elseif Q.Paused() then return
  elseif e == "QUEST_DETAIL" or e == "QUEST_PROGRESS" or e == "QUEST_COMPLETE" or e == "GOSSIP_SHOW" then Q.RememberNPC()
  elseif e == "QUEST_FINISHED" or e == "GOSSIP_CLOSED" then Q.closedAt = GetTime()
  elseif e == "QUEST_ACCEPTED" then Q.OnAccepted(...)
  elseif e == "QUEST_TURNED_IN" then Q.OnTurnedIn(...)
  end
end

local function charKey()
  local g = UnitGUID and UnitGUID("player")
  if str(g) then return g end
  local n = str(UnitName("player")) or "?"
  local r = (GetNormalizedRealmName and str(GetNormalizedRealmName())) or (GetRealmName and str(GetRealmName())) or ""
  return n .. "-" .. r
end

-- At logout (and /reload) the open timers are saved as seconds played so far; time spent logged out never counts.
function Q.SaveTimers()
  if not Q.db then return end
  local now, list = GetTime(), {}
  for id, t0 in pairs(acceptedAt) do list[#list + 1] = { id = id, secs = now - t0 } end
  table.sort(list, function(a, b) return a.secs < b.secs end)
  local out = {}
  for i = 1, math.min(#list, Q.MAX_TIMERS) do out[list[i].id] = list[i].secs end
  Q.db.timers[charKey()] = next(out) and out or nil
end

function Q.LoadTimers()
  local key = charKey()
  local saved = Q.db.timers[key]
  if type(saved) ~= "table" then return end
  local now = GetTime()
  for id, secs in pairs(saved) do
    if type(secs) == "number" and acceptedAt[id] == nil then acceptedAt[id] = now - secs end
  end
  Q.db.timers[key] = nil
end

-- Saved entries are checked on load: a damaged or edited file must not break the window, the export or /scribe fast.
local function cleanEntry(e)
  if type(e) ~= "table" or not num(e.id) or (e.kind ~= "accept" and e.kind ~= "turnin") then return nil end
  local out = { kind = e.kind, id = e.id, title = str(e.title), npc = str(e.npc), zone = str(e.zone), sub = str(e.sub),
    x = num(e.x), y = num(e.y), level = num(e.level) or 0, t = num(e.t), xp = num(e.xp), money = num(e.money), secs = num(e.secs) }
  if not (out.x and out.y) then out.x, out.y = nil, nil end
  return out
end

local function cleanList(list, max)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, e in ipairs(list) do local c = cleanEntry(e); if c then out[#out + 1] = c end end
  while #out > max do table.remove(out, 1) end
  return out
end

function Q.Sanitize(db)
  local out = { log = cleanList(db.log, Q.MAX_LOG), chains = {}, quests = {}, timers = {} }
  local n = 0
  if type(db.chains) == "table" then
    for name, ch in pairs(db.chains) do
      if str(name) and type(ch) == "table" and n < Q.MAX_CHAINS then
        n = n + 1
        out.chains[name] = { name = name, steps = cleanList(ch.steps, Q.MAX_STEPS), started = num(ch.started) }
      end
    end
  end
  if type(db.quests) == "table" then
    for id, q in pairs(db.quests) do
      if num(id) and type(q) == "table" and type(q.runs) == "table" then
        local runs = {}
        for _, r in ipairs(q.runs) do
          if type(r) == "table" and num(r.secs) and num(r.xp) and num(r.level) then
            runs[#runs + 1] = { secs = r.secs, xp = r.xp, level = r.level }
          end
        end
        while #runs > 3 do table.remove(runs, 1) end
        if #runs > 0 then out.quests[id] = { title = str(q.title), runs = runs } end
      end
    end
  end
  if type(db.timers) == "table" then
    for key, list in pairs(db.timers) do
      if str(key) and type(list) == "table" then
        local t, c = {}, 0
        for id, secs in pairs(list) do
          if num(id) and num(secs) and secs >= 0 and c < Q.MAX_TIMERS then t[id] = secs; c = c + 1 end
        end
        if c > 0 then out.timers[key] = t end
      end
    end
  end
  if str(db.active) and out.chains[db.active] then out.active = db.active end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function Q.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= Q.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "QUESTSCRIBE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function Q.Init()
  if type(QuestscribeDB) ~= "table" then QuestscribeDB = {} end
  QuestscribeDB = Q.Sanitize(QuestscribeDB)
  Q.db = QuestscribeDB
  if type(QuestscribeCharDB) ~= "table" then QuestscribeCharDB = {} end
  Q.LoadTimers()
  -- quiet login: a chain still being recorded shows in the window, not in chat
  -- /questscribe always; the short /scribe only when nothing else uses it
  SLASH_QUESTSCRIBE1 = "/questscribe"
  if Q.SlashFree("/scribe") then SLASH_QUESTSCRIBE2 = "/scribe"; Q.CMD = "/scribe" else SLASH_QUESTSCRIBE2 = nil; Q.CMD = "/questscribe" end
  SlashCmdList.QUESTSCRIBE = Q.Slash
end

Q.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "GOSSIP_SHOW", "QUEST_ACCEPTED", "QUEST_TURNED_IN", "PLAYER_LOGOUT", "QUEST_FINISHED", "GOSSIP_CLOSED" }) do
  Q.frame:RegisterEvent(e)
end
Q.frame:SetScript("OnEvent", Q.OnEvent)
