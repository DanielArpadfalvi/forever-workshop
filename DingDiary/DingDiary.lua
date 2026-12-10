-- Ding Diary: a short story of every level.
-- While you level, Ding Diary keeps a page for the current level: time played, XP from quests and from everything
-- else, quests, deaths, gold earned, zones and dungeons. At every level up you get the page as a card, with records.
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
DingDiary = {}
local D = DingDiary
D.VERSION = "0.1.8"

local defaults = { card = true, chars = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffc857Ding Diary|r " .. msg) end
D.print = print_

function D.Money(c)
  c = math.floor(c or 0)
  local g, s, k = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "c" end
  return table.concat(out, " ")
end

function D.Span(sec)
  sec = math.floor(sec or 0)
  local h, m = math.floor(sec / 3600), math.floor(sec % 3600 / 60)
  if h > 0 then return string.format("%dh %02dm", h, m) end
  if m > 0 then return m .. "m" end
  return sec .. "s"
end

local function newPage(level)
  return { level = level, started = time(), played = 0, xp = 0, questXP = 0, quests = 0, deaths = 0, gold = 0, zones = {}, zoneOrder = {}, dungeons = {} }
end

-- "Name-Realm". Early after login the realm can be missing from UnitFullName; then the realm name is used,
-- so one character never ends up with two diaries.
function D.Key()
  local n, r = UnitFullName("player")
  if not n or hasSecret(n) then n = UnitName("player") end
  if not r or r == "" or hasSecret(r) then
    r = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName() or ""):gsub("%s", "")
  end
  return (n or "?") .. "-" .. (r or "")
end

function D.Char(atLogin)
  local key = D.Key()
  local c = D.db.chars[key]
  -- a diary saved by 0.1.2 under "Name-" (realm missing) is moved to the full key
  local short = (key:match("^(.-%-)") or key)
  if short ~= key and D.db.chars[short] then
    local old = D.db.chars[short]
    D.db.chars[short] = nil
    if not c then c = old; D.db.chars[key] = c
    else
      for _, h in ipairs(old.history or {}) do table.insert(c.history, h) end
      table.sort(c.history, function(a, b) return (a.level or 0) < (b.level or 0) end)
    end
  end
  local level = UnitLevel("player") or 1
  -- while PLAYER_LEVEL_UP is handled UnitLevel can still give the old level: trust the event's level
  if D.knownLevel and D.knownLevel > level then level = D.knownLevel end
  if not c then
    c = { history = {}, page = newPage(level) }
    D.db.chars[key] = c
  end
  -- At login no level up can be in progress: a page for an earlier level means you levelled while the diary was off.
  -- That page is closed (partly recorded) instead of being merged with the new level.
  if atLogin and c.page and c.page.level and c.page.level < level then
    local old = c.page
    if (old.played or 0) > 0 or (old.xp or 0) > 0 or (old.quests or 0) > 0 then
      old.partial = true
      old.finished = old.finished or time()
      if old.level ~= level - 1 then old.skipped = level - 1 - old.level end
      table.insert(c.history, old)
    end
    c.page = newPage(level); c.page.partial = true
  end
  -- page.level == level - 1 means a level up is being processed right now; keep that page
  if not c.page or (c.page.level ~= level and c.page.level ~= level - 1) then
    -- levelled elsewhere or data from an older level: start a fresh page, partial
    c.page = newPage(level); c.page.partial = true
  end
  return c
end

local lastXP, lastMax, lastMoney, lastTick
function D.Snapshot()
  lastXP, lastMax = UnitXP("player") or 0, UnitXPMax("player") or 1
  lastMoney = GetMoney and GetMoney() or 0
end

-- Count played time in small steps, so a crash loses little.
function D.Tick()
  local now = GetTime()
  if lastTick then
    local dt = now - lastTick
    if dt > 0 and dt < 600 then D.Char().page.played = D.Char().page.played + dt end
  end
  lastTick = now
end

function D.AddZone(zone)
  if not zone or zone == "" then return end
  local p = D.Char().page
  if not p.zones[zone] then p.zones[zone] = true; table.insert(p.zoneOrder, zone) end
end

local pendingNew = 0
function D.OnXP()
  local xp = UnitXP("player") or 0
  local p = D.Char().page
  if lastXP and xp > lastXP then
    p.xp = p.xp + (xp - lastXP)
  elseif lastXP and xp < lastXP then
    -- the bar wrapped: the level up event has not been handled yet
    p.xp = p.xp + math.max(0, (lastMax or 0) - lastXP)
    pendingNew = xp
    lastXP = lastMax
    return
  end
  lastXP, lastMax = xp, UnitXPMax("player") or lastMax
end

function D.OnMoney()
  local m = GetMoney() or 0
  if lastMoney and m > lastMoney then D.Char().page.gold = D.Char().page.gold + (m - lastMoney) end
  lastMoney = m
end

function D.OnQuest(xpReward)
  local p = D.Char().page
  p.quests = p.quests + 1
  p.questXP = p.questXP + (tonumber(xpReward) or 0)
end

-- Records among full pages.
function D.Records(c)
  local fastest, slowest
  for _, h in ipairs(c.history) do
    if not h.partial and h.played and h.played > 0 then
      if not fastest or h.played < fastest.played then fastest = h end
      if not slowest or h.played > slowest.played then slowest = h end
    end
  end
  return fastest, slowest
end

-- Quest XP shown never exceeds the XP of the page (a quest that levels you up gives part of its XP to the next level).
local function questShare(p)
  if not p.xp or p.xp <= 0 then return 0 end
  return math.min(p.questXP or 0, p.xp) / p.xp
end
D.QuestShare = questShare

-- The card for a finished page, as lines.
function D.Card(p, c)
  local lines = {}
  lines[#lines + 1] = string.format("|cffffc857Level %d|r in %s%s", p.level + 1, D.Span(p.played), p.partial and " |cff808080(partly recorded)|r" or "")
  if p.xp > 0 then
    local q = math.floor(questShare(p) * 100 + 0.5)
    lines[#lines + 1] = string.format("XP: %d%% quests (%d turned in), %d%% kills and other", q, p.quests, 100 - q)
  else
    lines[#lines + 1] = string.format("Quests turned in: %d", p.quests)
  end
  local extra = {}
  extra[#extra + 1] = p.deaths == 0 and "no deaths" or (p.deaths == 1 and "1 death" or (p.deaths .. " deaths"))
  if p.gold > 0 then extra[#extra + 1] = "+" .. D.Money(p.gold) end
  lines[#lines + 1] = table.concat(extra, ", ")
  if #p.zoneOrder > 0 then lines[#lines + 1] = "Zones: " .. table.concat(p.zoneOrder, ", ", 1, math.min(4, #p.zoneOrder)) end
  local dn = {}
  for name in pairs(p.dungeons) do dn[#dn + 1] = name end
  table.sort(dn)
  if #dn > 0 then lines[#lines + 1] = "Dungeons: " .. table.concat(dn, ", ") end
  if c and not p.partial then
    local fastest, slowest = D.Records(c)
    local full = 0
    for _, h in ipairs(c.history) do if not h.partial then full = full + 1 end end
    if full >= 3 and fastest == p then lines[#lines + 1] = "|cff60ff80Your fastest level so far!|r"
    elseif full >= 3 and slowest == p then lines[#lines + 1] = "|cffff9060Your slowest level so far.|r" end
  end
  return lines
end

-- One line to share.
function D.ShareLine(p)
  local parts = { string.format("[Ding Diary] Level %d in %s", p.level + 1, D.Span(p.played)) }
  if p.xp > 0 then parts[#parts + 1] = string.format("%d%% from quests", math.floor(questShare(p) * 100 + 0.5)) end
  parts[#parts + 1] = p.deaths == 0 and "no deaths" or (p.deaths == 1 and "1 death" or (p.deaths .. " deaths"))
  if #p.zoneOrder > 0 then parts[#parts + 1] = p.zoneOrder[1] end
  return table.concat(parts, ", ")
end

function D.OnLevelUp(newLevel)
  D.knownLevel = newLevel
  D.Tick()
  local c = D.Char()
  local p = c.page
  if p.level ~= newLevel - 1 then p.level = newLevel - 1; p.partial = true end
  -- the rest of the bar belongs to the level just finished
  if lastXP and lastMax and lastXP < lastMax then p.xp = p.xp + (lastMax - lastXP) end
  p.finished = time()
  table.insert(c.history, p)
  c.page = newPage(newLevel)
  c.page.xp = pendingNew
  -- quest XP past the end of the bar went into the new level
  if (p.questXP or 0) > (p.xp or 0) then
    c.page.questXP = math.min(p.questXP - p.xp, c.page.xp)
    p.questXP = p.xp
  end
  lastXP, lastMax = pendingNew, UnitXPMax("player") or lastMax
  pendingNew = 0
  D.AddZone(GetZoneText and GetZoneText())
  D.lastPage = p
  if D.db.card and not c.paused then
    for _, l in ipairs(D.Card(p, c)) do print_(l) end
    if D.ShowCard then D.ShowCard(p, c) end
  end
  lastMoney = GetMoney and GetMoney() or lastMoney
end

-- The group's own channel: INSTANCE_CHAT in an instance-only group (dungeon finder, battleground), else RAID or PARTY.
function D.GroupChannel()
  if not IsInGroup() then return nil end
  local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
  if inst and home and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return IsInRaid() and "RAID" or "PARTY"
end

-- Chat is locked during some encounters on the 12.x client.
local function lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end

function D.Post(kind)
  local c = D.Char()
  local p = c.history[#c.history]
  if not p then print_("No level finished yet."); return end
  if kind == "PARTY" or kind == "RAID" then kind = D.GroupChannel() or kind end
  kind = kind or D.GroupChannel() or (IsInGuild and IsInGuild() and "GUILD")
  if not kind then print_("Join a group or a guild to share."); return end
  if lockdown() then print_("Chat is locked during this encounter. Try again after the fight."); return end
  local ok = pcall(SendChatMessage, D.ShareLine(p), kind)
  if not ok then print_("Could not post to chat right now.") end
end

local function help()
  local c = D.CMD or "/dingdiary"
  print_((("/diary  window  ·  /diary last  ·  /diary now  ·  /diary share [guild|party]  ·  /diary card on|off"):gsub("/diary", c)))
  print_((("/diary off | on  pause or resume the level-up card on this character (the diary keeps writing quietly)"):gsub("/diary", c)))
end

function D.Slash(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "off" or cmd == "pause" then
    D.Char().paused = true
    if D.HideAll then D.HideAll() end
    print_("paused on this character. /diary on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    D.Char().paused = nil
    print_("on.")
  elseif cmd == "" and D.Char().paused then print_("paused – /diary on to resume")
  elseif cmd == "" or cmd == "show" then if D.Toggle then D.Toggle() end
  elseif cmd == "last" then
    local c = D.Char(); local p = c.history[#c.history]
    if not p then print_("No level finished yet.") else for _, l in ipairs(D.Card(p, c)) do print_(l) end end
  elseif cmd == "now" then
    D.Tick()
    local p = D.Char().page
    print_(string.format("Level %d so far: %s, %d quests, %d deaths, +%s.", p.level, D.Span(p.played), p.quests, p.deaths, D.Money(p.gold)))
  elseif cmd == "share" then
    local k = (arg == "guild" and "GUILD") or (arg == "party" and "PARTY") or (arg == "raid" and "RAID") or nil
    D.Post(k)
  elseif cmd == "card" then
    D.db.card = arg ~= "off"; print_("Level-up card " .. (D.db.card and "on" or "off"))
  else help() end
end

function D.OnEvent(_, e, ...)
  -- a level up is never skipped: if the new level is hidden, ask the game for it
  if e == "PLAYER_LEVEL_UP" then
    local level = ...
    if hasSecret(level) or type(level) ~= "number" then level = UnitLevel("player") end
    if type(level) == "number" and not hasSecret(level) then D.OnLevelUp(level) end
    return
  end
  if hasSecret(...) then return end
  if e == "PLAYER_LOGIN" then D.Init()
  elseif e == "PLAYER_XP_UPDATE" then D.OnXP()
  elseif e == "PLAYER_MONEY" then D.OnMoney()
  elseif e == "QUEST_TURNED_IN" then local _, xp = ...; D.OnQuest(xp)
  elseif e == "PLAYER_DEAD" then D.Char().page.deaths = D.Char().page.deaths + 1
  elseif e == "PLAYER_LEVEL_UP" then D.OnLevelUp(...)
  elseif e == "ZONE_CHANGED_NEW_AREA" or e == "PLAYER_ENTERING_WORLD" then
    D.AddZone(GetZoneText and GetZoneText())
    local inside, kind = IsInInstance()
    if inside and kind == "party" then
      local name = GetInstanceInfo()
      if name then D.Char().page.dungeons[name] = true end
    end
  end
end

-- Saved pages are checked on load: a damaged or edited file must not break the card, the window or a level up.
local function n0(v) if type(v) == "number" and v == v and v >= 0 and v < 1e12 then return v end return 0 end
function D.CleanPage(p)
  if type(p) ~= "table" or type(p.level) ~= "number" or p.level ~= p.level or p.level < 1 or p.level > 200 then return nil end
  local out = newPage(math.floor(p.level))
  for _, k in ipairs({ "played", "xp", "questXP", "quests", "deaths", "gold" }) do out[k] = n0(p[k]) end
  out.started = type(p.started) == "number" and p.started or out.started
  out.finished = type(p.finished) == "number" and p.finished or nil
  out.partial = p.partial and true or nil
  out.skipped = type(p.skipped) == "number" and p.skipped or nil
  if type(p.zoneOrder) == "table" then
    for _, z in ipairs(p.zoneOrder) do
      if type(z) == "string" and z ~= "" and not out.zones[z] and #out.zoneOrder < 30 then out.zones[z] = true; table.insert(out.zoneOrder, z) end
    end
  end
  if type(p.dungeons) == "table" then
    local nd = 0
    for name in pairs(p.dungeons) do if type(name) == "string" and nd < 30 then out.dungeons[name] = true; nd = nd + 1 end end
  end
  return out
end

function D.Sanitize(db)
  local out = { card = db.card ~= false, chars = {} }
  if type(db.chars) == "table" then
    for key, c in pairs(db.chars) do
      if type(key) == "string" and type(c) == "table" then
        local h = {}
        if type(c.history) == "table" then
          for _, p in ipairs(c.history) do local cp = D.CleanPage(p); if cp then h[#h + 1] = cp end end
        end
        while #h > 200 do table.remove(h, 1) end
        out.chars[key] = { history = h, page = D.CleanPage(c.page), paused = c.paused and true or nil }
      end
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function D.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= D.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "DINGDIARY" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function D.Init()
  if type(DingDiaryDB) ~= "table" then DingDiaryDB = {} end
  DingDiaryDB = D.Sanitize(DingDiaryDB)
  D.db = DingDiaryDB
  D.Char(true)
  D.Snapshot()
  lastTick = GetTime()
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(30, D.Tick) end
  -- /dingdiary always; the short /diary only when nothing else uses it
  SLASH_DINGDIARY1 = "/dingdiary"
  if D.SlashFree("/diary") then SLASH_DINGDIARY2 = "/diary"; D.CMD = "/diary" else SLASH_DINGDIARY2 = nil; D.CMD = "/dingdiary" end
  SlashCmdList.DINGDIARY = D.Slash
end

D.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_XP_UPDATE", "PLAYER_MONEY", "QUEST_TURNED_IN", "PLAYER_DEAD", "PLAYER_LEVEL_UP" }) do
  D.frame:RegisterEvent(e)
end
D.frame:SetScript("OnEvent", D.OnEvent)
