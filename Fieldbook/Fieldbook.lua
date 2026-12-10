-- Fieldbook: a history of every battleground (and arena) you finish: result, honor and the full
-- end-of-match scoreboard, with every column the game shows. Nothing is ever sent to chat channels.
local ADDON = ...
local unpack = unpack or table.unpack
local F = {}
_G.Fieldbook = F
F.VERSION = "0.1.2"
F.MAX_MATCHES = 2000        -- summaries kept
F.MAX_BOARDS = 300          -- newest matches keep the whole scoreboard; older ones keep your own row
F.RESUME_WINDOW = 3 * 3600
F.MIN_RATE = 3              -- games needed before a win rate is shown  -- a saved match in progress is resumed after /reload if it is this recent

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd9a441Fieldbook|r " .. msg) end
F.print = print_

-- Secret-safe reads ---------------------------------------------------------------------------
-- The 12.x engine can hand out "secret" values that error on compare or arithmetic. Every value from the
-- game goes through clean(): a secret becomes nil, and the caller is told so it can try again later.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function clean(v)
  local ok, secret = pcall(isSecret, v)
  if not ok or secret then return nil, true end
  return v, false
end
local function num(v)
  local c, s = clean(v)
  if type(c) == "number" then return c, s end
  if type(c) == "string" then return tonumber(c), s end
  return nil, s
end
local function str(v)
  local c, s = clean(v)
  if type(c) == "string" and c ~= "" then return c, s end
  return nil, s
end
F.clean, F.num, F.str = clean, num, str

local function call(f, ...)
  if type(f) ~= "function" then return nil end
  local r = { pcall(f, ...) }
  if not r[1] then return nil end
  return select(2, unpack(r))
end
F.call = call

-- Saved data ----------------------------------------------------------------------------------
local db
function F.Init()
  FieldbookDB = type(FieldbookDB) == "table" and FieldbookDB or {}
  db = FieldbookDB
  db.v = 1
  db.matches = F.SanitizeMatches(db.matches)
  db.cur = F.SanitizeCur(db.cur)
  db.opts = type(db.opts) == "table" and db.opts or {}
  if db.opts.summary ~= false then db.opts.summary = true end
  FieldbookCharDB = type(FieldbookCharDB) == "table" and FieldbookCharDB or {}
  if FieldbookCharDB.paused ~= true then FieldbookCharDB.paused = nil end
  F.char = FieldbookCharDB
  F.db = db
  F.Trim()
  return db
end

-- Saved data is untrusted: every match is rebuilt from checked fields, so a damaged file cannot break the
-- statistics or the window. Built as fresh tables.
local function n_(v) v = tonumber(v); if v and v == v and v > -1e12 and v < 1e12 then return v end end
local function s_(v, max) if type(v) == "string" and v ~= "" then return v:sub(1, max or 80) end end
local function f_(v) if v == 0 or v == 1 then return v end end
local function cleanRow(r)
  if type(r) ~= "table" then return nil end
  local out = { n = s_(r.n), c = s_(r.c, 20), f = f_(r.f), kb = n_(r.kb), hk = n_(r.hk), d = n_(r.d), h = n_(r.h),
    dmg = n_(r.dmg), heal = n_(r.heal), s = {} }
  if type(r.s) == "table" then for j = 1, 12 do out.s[j] = n_(r.s[j]) end end
  return out
end
local function cleanCols(c)
  local out = {}
  if type(c) == "table" then for j = 1, 12 do if c[j] == nil then break end out[j] = s_(c[j], 40) or "?" end end
  return out
end
local function cleanBoard(b)
  if type(b) ~= "table" or type(b.rows) ~= "table" then return nil end
  local out = { cols = cleanCols(b.cols), rows = {}, kind = s_(b.kind, 10) }
  local sec = n_(b.secret); if sec and sec > 0 then out.secret = sec end
  local me = n_(b.me)
  for i = 1, 80 do
    local r = b.rows[i]
    if r == nil then break end
    local c = cleanRow(r)
    if c then out.rows[#out.rows + 1] = c; if me == i then out.me = #out.rows end end
  end
  if #out.rows == 0 then return nil end
  return out
end
local RESULTS = { win = true, loss = true, draw = true, left = true, ["?"] = true }
local KINDS = { pvp = true, arena = true }
function F.SanitizeMatches(list)
  local out = {}
  if type(list) ~= "table" then return out end
  for i = 1, #list do
    local m = list[i]
    if type(m) == "table" then
      local c = { t = n_(m.t) or 0, map = s_(m.map) or "?", mapID = n_(m.mapID), kind = KINDS[m.kind] and m.kind or nil,
        size = n_(m.size), char = s_(m.char), level = n_(m.level), winner = n_(m.winner), faction = f_(m.faction),
        result = RESULTS[m.result] and m.result or "?", honor = n_(m.honor), honorBoard = n_(m.honorBoard),
        board = cleanBoard(m.board) }
      local d = n_(m.dur); if d and d >= 0 then c.dur = d end
      if m.cols ~= nil then c.cols = cleanCols(m.cols) end
      c.me = cleanRow(m.me) or (c.board and c.board.me and c.board.rows[c.board.me]) or nil
      out[#out + 1] = c
      if #out >= F.MAX_MATCHES then break end
    end
  end
  return out
end
function F.SanitizeCur(cur)
  if type(cur) ~= "table" or not n_(cur.t) then return nil end
  local d = n_(cur.dur)
  return { t = n_(cur.t), map = s_(cur.map) or "?", mapID = n_(cur.mapID), kind = KINDS[cur.kind] and cur.kind or nil,
    size = n_(cur.size), char = s_(cur.char), level = n_(cur.level), honor0 = n_(cur.honor0), honorEnd = n_(cur.honorEnd),
    winner = n_(cur.winner), done = cur.done == true or nil, dur = (d and d >= 0) and d or nil, last = n_(cur.last),
    board = cleanBoard(cur.board) }
end

-- Paused on this character: matches are still recorded quietly, but nothing is printed.
function F.IsPaused() return F.char ~= nil and F.char.paused == true end

function F.CharKey()
  local name, realm = call(UnitFullName, "player")
  name = str(name) or str(call(UnitName, "player")) or "?"
  realm = str(realm) or str(call(GetNormalizedRealmName)) or str(call(GetRealmName)) or ""
  realm = realm:gsub("[%s%-]", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end

-- Map names -----------------------------------------------------------------------------------
F.SHORT = {
  ["Warsong Gulch"] = "WSG", ["Arathi Basin"] = "AB", ["Alterac Valley"] = "AV", ["Darkspear Islands"] = "DI",
  ["Battle for Gilneas"] = "BfG", ["Eye of the Storm"] = "EotS", ["Strand of the Ancients"] = "SotA",
  ["Isle of Conquest"] = "IoC", ["Twin Peaks"] = "TP", ["Silvershard Mines"] = "SSM", ["Temple of Kotmogu"] = "ToK",
}
function F.Short(map)
  map = map or "?"
  if F.SHORT[map] then return F.SHORT[map] end
  local s = map:gsub("^The ", ""):gsub("(%a)[%a']*%s*", "%1")
  if #s >= 2 and #s <= 5 then return s:upper() end
  return map
end

-- Honor ---------------------------------------------------------------------------------------
-- Forever's honor is a currency. Different clients expose it differently: try them in turn.
local HONOR_IDS = { 1792, 1901, 392 }
function F.HonorNow()
  local v = num(call(GetHonorCurrency))
  if v then return v end
  local C = C_CurrencyInfo
  if C and C.GetCurrencyInfo then
    local ids = {}
    local K = Constants and Constants.CurrencyConsts
    if K then ids[#ids + 1] = K.CLASSIC_HONOR_CURRENCY_ID; ids[#ids + 1] = K.HONOR_CURRENCY_ID end
    for _, id in ipairs(HONOR_IDS) do ids[#ids + 1] = id end
    for _, id in ipairs(ids) do
      local info = call(C.GetCurrencyInfo, id)
      if type(info) == "table" then
        local q = num(info.quantity)
        local name = str(info.name)
        if q and (not name or name:lower():find("honor")) then return q end
      end
    end
  end
  return nil
end

-- Scoreboard ----------------------------------------------------------------------------------
-- The base columns every battleground shows; map columns (flags, bases, graveyards...) come from the game.
F.BASE = {
  { key = "kb", label = "Killing Blows", short = "KB" },
  { key = "hk", label = "Honorable Kills", short = "HK" },
  { key = "d", label = "Deaths", short = "D" },
  { key = "h", label = "Honor", short = "Honor" },
  { key = "dmg", label = "Damage Done", short = "Dmg" },
  { key = "heal", label = "Healing Done", short = "Heal" },
}

local function shortName(n) return n and (n:gsub("%-.*$", "")) end

-- Column names of the map-specific stats, in display order.
local function statColumns()
  local cols = {}
  local P = C_PvP
  if P and P.GetMatchPVPStatColumns then
    local list = call(P.GetMatchPVPStatColumns)
    if type(list) == "table" and #list > 0 then
      local copy = {}
      for _, c in ipairs(list) do if type(c) == "table" then copy[#copy + 1] = c end end
      table.sort(copy, function(a, b) return (num(a.orderIndex) or 0) < (num(b.orderIndex) or 0) end)
      for _, c in ipairs(copy) do
        cols[#cols + 1] = { id = num(c.pvpStatID), name = str(c.name) or "?" }
      end
      return cols, "modern"
    end
  end
  local n = num(call(GetNumBattlefieldStats)) or 0
  for i = 1, math.min(n, 12) do
    local text = call(GetBattlefieldStatInfo, i)
    cols[#cols + 1] = { index = i, name = str(text) or ("Stat " .. i) }
  end
  return cols, "classic"
end

local function myIdentity()
  local guid = str(call(UnitGUID, "player"))
  local name = str(call(UnitName, "player"))
  return guid, name
end

-- Reads the whole scoreboard. Returns board = { cols = {names}, rows = {...}, me = index, secret = n }
-- or nil when the game has no scores yet.
function F.ReadBoard()
  local count = num(call(GetNumBattlefieldScores)) or 0
  if count <= 0 then return nil end
  local cols, kind = statColumns()
  local board = { cols = {}, rows = {}, secret = 0 }
  for i, c in ipairs(cols) do board.cols[i] = c.name end
  local myGuid, myName = myIdentity()
  local useModern = C_PvP and C_PvP.GetScoreInfo
  for i = 1, math.min(count, 80) do
    local r, s = { s = {} }, 0
    local function put(key, v, conv)
      local val, sec = (conv or num)(v)
      if sec then s = s + 1 end
      r[key] = val
    end
    local guid
    if useModern then
      local info = call(C_PvP.GetScoreInfo, i)
      if type(info) == "table" then
        put("n", info.name, str); put("c", info.classToken, str); put("f", info.faction)
        put("kb", info.killingBlows); put("hk", info.honorableKills); put("d", info.deaths)
        put("h", info.honorGained); put("dmg", info.damageDone); put("heal", info.healingDone)
        guid = str(info.guid)
        local byId = {}
        if type(info.stats) == "table" then
          for j, st in ipairs(info.stats) do
            if type(st) == "table" then
              local id = num(st.pvpStatID)
              local v, sec = num(st.pvpStatValue)
              if sec then s = s + 1 end
              if id then byId[id] = v else byId[-j] = v end
            end
          end
        end
        for j, c in ipairs(cols) do
          local v = c.id and byId[c.id]
          if v == nil and byId[-j] ~= nil then v = byId[-j] end
          r.s[j] = v
        end
      end
    else
      local name, kb, hk, deaths, honor, faction, _, _, _, classToken, dmg, heal = call(GetBattlefieldScore, i)
      put("n", name, str); put("c", classToken, str); put("f", faction)
      put("kb", kb); put("hk", hk); put("d", deaths); put("h", honor); put("dmg", dmg); put("heal", heal)
      for j, c in ipairs(cols) do
        local v, sec = num(call(GetBattlefieldStatData, i, c.index))
        if sec then s = s + 1 end
        r.s[j] = v
      end
    end
    if r.n or r.kb or r.hk then
      board.rows[#board.rows + 1] = r
      board.secret = board.secret + s
      local idx = #board.rows
      if (guid and myGuid and guid == myGuid) or (r.n and myName and shortName(r.n) == myName) then board.me = idx end
    end
  end
  if #board.rows == 0 then return nil end
  board.kind = kind
  return board
end

-- Winner: 0 Horde, 1 Alliance, 255 draw (the game's own encoding).
function F.Winner()
  local P = C_PvP
  local w = P and P.GetActiveMatchWinner and num(call(P.GetActiveMatchWinner))
  if w == nil then w = num(call(GetBattlefieldWinner)) end
  return w
end

function F.IsComplete()
  local P = C_PvP
  if P and P.IsMatchComplete then
    -- the 12.x client answers this directly; GetActiveMatchWinner may hold a number before the match is over
    local c = clean(call(P.IsMatchComplete))
    if type(c) == "boolean" then return c end
  end
  return num(call(GetBattlefieldWinner)) ~= nil
end

function F.Duration(cur)
  local P = C_PvP
  local d = P and P.GetActiveMatchDuration and num(call(P.GetActiveMatchDuration))
  if d and d > 0 then return math.floor(d) end
  local ms = num(call(GetBattlefieldInstanceRunTime))
  if ms and ms > 0 then return math.floor(ms / 1000) end
  return cur and cur.t and (time() - cur.t) or nil
end

-- Which faction am I fighting for: my scoreboard row first (mercenaries), then the unit.
function F.MyFaction(board)
  local row = board and board.me and board.rows[board.me]
  if row and (row.f == 0 or row.f == 1) then return row.f end
  local f = str(call(UnitFactionGroup, "player"))
  if f == "Horde" then return 0 elseif f == "Alliance" then return 1 end
  return nil
end

function F.Result(winner, myFaction)
  if winner == 255 then return "draw" end
  if winner == nil or myFaction == nil then return nil end
  return winner == myFaction and "win" or "loss"
end

-- Match lifecycle -----------------------------------------------------------------------------
-- db.cur holds the match in progress (it survives /reload). It is moved into db.matches when you leave.
local function instanceNow()
  local inside, kind = call(IsInInstance)
  kind = str(kind)
  if not (clean(inside)) or (kind ~= "pvp" and kind ~= "arena") then return nil end
  local name, _, _, _, maxPlayers, _, _, instanceID = call(GetInstanceInfo)
  return { kind = kind, map = str(name) or str(call(GetZoneText)) or "?", mapID = num(instanceID), size = num(maxPlayers) }
end
F.InstanceNow = instanceNow

function F.Start(inst, now)
  local cur = { t = now or time(), map = inst.map, mapID = inst.mapID, kind = inst.kind, size = inst.size,
    char = F.CharKey(), level = num(call(UnitLevel, "player")), honor0 = F.HonorNow(), last = now or time() }
  db.cur = cur
  return cur
end

-- Keep the best scoreboard seen: the most rows with the fewest hidden values.
function F.Better(new, old)
  if not old then return true end
  if not new then return false end
  if new.secret ~= old.secret then return new.secret < old.secret end
  return #new.rows >= #old.rows
end

function F.Capture()
  local cur = db and db.cur
  if not cur then return end
  cur.last = time()
  local board = F.ReadBoard()
  if board and F.Better(board, cur.board) then cur.board = board end
  if F.IsComplete() then
    cur.winner = F.Winner() or cur.winner
    cur.dur = cur.dur or F.Duration(cur)
    cur.done = true
    if not cur.honorEnd then cur.honorEnd = F.HonorNow() end
  end
end

local function myRow(m) return m.board and m.board.me and m.board.rows[m.board.me] or nil end
F.MyRow = myRow

-- Turns the match in progress into a history entry.
-- stale: the match is closed later than you left it (after a relog, or hours later); the honor you have now and
-- the time now say nothing about that match then.
function F.Finish(now, stale)
  local cur = db and db.cur
  if not cur then return nil end
  db.cur = nil
  now = now or time()
  local m = { t = cur.t, map = cur.map, mapID = cur.mapID, kind = cur.kind, size = cur.size, char = cur.char,
    level = cur.level, board = cur.board, winner = cur.winner }
  m.faction = F.MyFaction(cur.board)
  if cur.done then
    m.result = F.Result(cur.winner, m.faction) or "?"
    m.dur = cur.dur
  else
    m.result = "left"
    if stale then
      local last = cur.last or cur.t or 0
      m.dur = (cur.t and last > cur.t) and (last - cur.t) or nil   -- unknown, not zero and not "until now"
    else
      m.dur = math.max(0, now - (cur.t or now))
    end
  end
  local me = myRow(m)
  m.me = me
  -- honor: what the honor currency went up by (includes the end-of-match bonus), else the scoreboard value
  local h1 = not stale and F.HonorNow() or nil
  local h0 = cur.honor0
  local gain = (h0 and h1 and h1 >= h0) and (h1 - h0) or nil
  if gain == nil and h0 and cur.honorEnd and cur.honorEnd >= h0 then gain = cur.honorEnd - h0 end
  m.honor = gain or (me and me.h) or nil
  m.honorBoard = me and me.h or nil
  if m.board and m.board.secret == 0 then m.board.secret = nil end
  table.insert(db.matches, 1, m)
  F.Trim()
  return m
end

-- Old matches keep only your own row; very old ones are dropped.
function F.Trim()
  local list = db.matches
  for i = #list, F.MAX_MATCHES + 1, -1 do list[i] = nil end
  for i = F.MAX_BOARDS + 1, #list do
    local m = list[i]
    if m.board then
      local me = myRow(m)
      m.cols = m.board.cols
      m.me = me
      m.board = nil
    end
  end
end

-- Formatting ----------------------------------------------------------------------------------
function F.Num(v)
  if v == nil then return "?" end
  if v >= 1000000 then return string.format("%.1fM", v / 1000000) end
  if v >= 10000 then return string.format("%.0fk", v / 1000) end
  if v >= 1000 then return string.format("%.1fk", v / 1000) end
  return tostring(math.floor(v + 0.5))
end

function F.Clock(sec)
  if not sec then return "?" end
  sec = math.floor(sec)
  local fl = math.floor
  if sec >= 3600 then return string.format("%d:%02d:%02d", fl(sec / 3600), fl((sec % 3600) / 60), sec % 60) end
  return string.format("%d:%02d", fl(sec / 60), sec % 60)
end

F.RESULT = {
  win = { "W", "|cff40ff40", "Win" }, loss = { "L", "|cffff5050", "Loss" }, draw = { "D", "|cffffd060", "Draw" },
  left = { "-", "|cff9aa0b4", "Left early" }, ["?"] = { "?", "|cff9aa0b4", "Unknown" },
}
function F.ResultTag(r, long)
  local t = F.RESULT[r] or F.RESULT["?"]
  return t[2] .. (long and t[3] or t[1]) .. "|r"
end

-- The cols list for a match, whether its full board is still kept or not.
function F.Cols(m) return (m.board and m.board.cols) or m.cols or {} end
function F.Me(m) return m.me or myRow(m) end

-- One short line: "W WSG 18:42 +412 honor · KB 5 HK 31 D 2 · Dmg 85k Heal 3.1k · Flag Captures 1"
function F.Line(m, opts)
  local me = F.Me(m)
  local parts = { F.ResultTag(m.result), F.Short(m.map), F.Clock(m.dur) }
  parts[#parts + 1] = m.honor and ("+" .. F.Num(m.honor) .. " honor") or "honor ?"
  local line = table.concat(parts, " ")
  if me then
    line = line .. string.format(" · KB %s HK %s D %s · Dmg %s Heal %s", F.Num(me.kb), F.Num(me.hk), F.Num(me.d),
      F.Num(me.dmg), F.Num(me.heal))
    local cols = F.Cols(m)
    local extra = {}
    for i, name in ipairs(cols) do
      local v = me.s and me.s[i]
      if v and v ~= 0 then extra[#extra + 1] = name .. " " .. F.Num(v) end
    end
    if #extra > 0 then line = line .. " · " .. table.concat(extra, ", ") end
  elseif m.result == "left" then
    line = line .. " · left before the end"
  end
  if opts and opts.char then line = line .. " · " .. shortName(m.char or "?") end
  return line
end

-- Filters and statistics ----------------------------------------------------------------------
-- filter = { char = key or nil (all), map = name or nil, result = "win"/"loss"/nil, kind = "pvp"/"arena"/nil }
function F.Matches(filter)
  filter = filter or {}
  local out = {}
  for _, m in ipairs(db.matches) do
    if (not filter.char or m.char == filter.char) and (not filter.map or m.map == filter.map)
      and (not filter.kind or m.kind == filter.kind)
      and (not filter.result or m.result == filter.result
        or (filter.result == "loss" and m.result == "left" and filter.countLeft)) then
      out[#out + 1] = m
    end
  end
  return out
end

function F.Maps(filter)
  local seen, list = {}, {}
  for _, m in ipairs(F.Matches({ char = filter and filter.char })) do
    if not seen[m.map] then seen[m.map] = true; list[#list + 1] = m.map end
  end
  table.sort(list)
  return list
end

-- Totals per map and overall: games, wins, losses, left, win rate, time, honor, best and average of your stats.
function F.Stats(filter)
  local by, order = {}, {}
  local function bucket(k)
    if not by[k] then
      by[k] = { map = k, games = 0, win = 0, loss = 0, draw = 0, left = 0, time = 0, honor = 0, honorGames = 0,
        kb = 0, hk = 0, d = 0, dmg = 0, heal = 0, rows = 0, bestKB = 0, bestHK = 0, bestHonor = 0,
        n = { kb = 0, hk = 0, d = 0, dmg = 0, heal = 0 } }
      order[#order + 1] = k
    end
    return by[k]
  end
  local all = { map = "All" }
  for _, m in ipairs(F.Matches(filter)) do
    for _, b in ipairs({ bucket(m.map), bucket("\0all") }) do
      b.games = b.games + 1
      b[m.result] = (b[m.result] or 0) + 1
      b.time = b.time + (m.dur or 0)
      if m.honor then
        b.honor = b.honor + m.honor; b.honorGames = b.honorGames + 1
        if m.honor > b.bestHonor then b.bestHonor = m.honor end
      end
      local me = F.Me(m)
      if me then
        b.rows = b.rows + 1
        -- a hidden or missing value is unknown: it is left out of the average, not counted as zero
        for _, k in ipairs({ "kb", "hk", "d", "dmg", "heal" }) do
          if type(me[k]) == "number" then b[k] = b[k] + me[k]; b.n[k] = b.n[k] + 1 end
        end
        if (me.kb or 0) > b.bestKB then b.bestKB = me.kb end
        if (me.hk or 0) > b.bestHK then b.bestHK = me.hk end
      end
    end
  end
  local list = {}
  for _, k in ipairs(order) do
    local b = by[k]
    local decided = b.win + b.loss + b.draw + b.left
    b.rate = decided >= F.MIN_RATE and (b.win / decided) or nil   -- one or two games say nothing yet
    b.honorHour = b.time > 0 and (b.honor / (b.time / 3600)) or nil
    if k == "\0all" then b.map = "All battlegrounds"; all = b else list[#list + 1] = b end
  end
  table.sort(list, function(a, b) if a.games ~= b.games then return a.games > b.games end return a.map < b.map end)
  all.games = all.games or 0
  return list, all
end

-- Current streak over the filtered list: "W3", "L2" (draws and early exits break it).
function F.Streak(filter)
  local list = F.Matches(filter)
  local first = list[1] and list[1].result
  if first ~= "win" and first ~= "loss" then return nil end
  local n = 0
  for _, m in ipairs(list) do if m.result == first then n = n + 1 else break end end
  return (first == "win" and "W" or "L") .. n
end

-- After the match: one line to your own chat window, with your place on the board.
function F.Rank(m, key)
  local me = F.Me(m)
  if not (m.board and me and me[key]) then return nil end
  local better = 0
  for _, r in ipairs(m.board.rows) do if (r[key] or -1) > me[key] then better = better + 1 end end
  return better + 1, #m.board.rows
end

function F.Summary(m)
  local line = F.Line(m)
  local rank, of = F.Rank(m, "hk")
  if rank and of > 1 then line = line .. string.format(" · #%d of %d on HK", rank, of) end
  return line
end

-- Events --------------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
F.frame = frame
local pending = 0

local function later(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end

-- Called when you arrive anywhere: start, resume or finish a match.
-- fresh: a loading screen that is not a login or /reload (PLAYER_ENTERING_WORLD with both flags false).
-- quiet: a login or /reload, when nothing is printed.
function F.OnWorld(now, fresh, quiet)
  now = now or time()
  local inst = instanceNow()
  local cur = db.cur
  if inst then
    local recent = cur and (now - (cur.t or 0)) < F.RESUME_WINDOW
    -- /reload or a disconnect inside the same match resumes it; a finished match followed by a loading screen
    -- into the same map is the next game (queued again from the scoreboard), not the old one.
    if cur and cur.map == inst.map and recent and not (cur.done and fresh) then
      cur.last = now
      return cur
    end
    if cur then F.Finish(now, quiet or not recent) end
    local c = F.Start(inst, now)
    call(RequestBattlefieldScoreData)
    return c
  elseif cur then
    local m = F.Finish(now, quiet or (now - (cur.last or cur.t or 0)) >= F.RESUME_WINDOW)
    if m and db.opts.summary and not F.IsPaused() and not quiet then print_(F.Summary(m)) end
    if F.UI and F.UI.Refresh then F.UI.Refresh() end
    return m
  end
end

local function captureSoon()
  -- the scoreboard fills in over a few seconds after the match ends; read it a few times
  pending = pending + 1
  local mine = pending
  for _, s in ipairs({ 0.5, 2, 5 }) do
    later(s, function()
      if db.cur then call(RequestBattlefieldScoreData); F.Capture() end
    end)
  end
  return mine
end

frame:SetScript("OnEvent", function(_, event, a1, a2)
  if event == "ADDON_LOADED" then
    if a1 == ADDON then F.Init() end
    return
  end
  if not db then F.Init() end
  if event == "PLAYER_LOGIN" then
    F.ClaimSlash()
  elseif event == "PLAYER_ENTERING_WORLD" then
    local login, reload = clean(a1), clean(a2)
    F.OnWorld(nil, login ~= true and reload ~= true, login == true or reload == true)
  elseif event == "ZONE_CHANGED_NEW_AREA" then
    F.OnWorld()
  elseif event == "UPDATE_BATTLEFIELD_SCORE" then
    if db.cur then F.Capture() end
  elseif event == "PVP_MATCH_COMPLETE" then
    if db.cur then
      local w, d = num(a1), num(a2)
      if w ~= nil then db.cur.winner = w end
      if d and d > 0 then db.cur.dur = math.floor(d) end
      db.cur.done = true
      db.cur.honorEnd = F.HonorNow()
      captureSoon()
      F.Capture()
    end
  elseif event == "UPDATE_BATTLEFIELD_STATUS" then
    if db.cur and F.IsComplete() then F.Capture(); captureSoon() end
  elseif event == "PLAYER_LOGOUT" then
    if db.cur then F.Capture() end
  end
end)
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "UPDATE_BATTLEFIELD_SCORE",
  "UPDATE_BATTLEFIELD_STATUS", "PVP_MATCH_COMPLETE", "PLAYER_LOGOUT" }) do
  pcall(frame.RegisterEvent, frame, e)
end

-- Slash command -------------------------------------------------------------------------------
function F.Slash(msg)
  if not db then F.Init() end
  msg = (str(msg) or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    F.char.paused = true
    if F.UI and F.UI.Hide then F.UI.Hide() end
    print_("paused on this character (matches are still recorded quietly). " .. F.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    F.char.paused = nil
    print_("on again for this character.")
  elseif cmd == "" and F.IsPaused() then
    print_("paused – " .. F.CMD .. " on to resume")
  elseif cmd == "" or cmd == "show" then
    if F.UI and F.UI.Toggle then F.UI.Toggle() else F.Slash("last") end
  elseif cmd == "last" then
    local n = math.max(1, math.min(tonumber(rest) or 5, 20))
    local list = F.Matches()
    if #list == 0 then print_("No battlegrounds recorded yet. Finish one and it shows up here."); return end
    for i = 1, math.min(n, #list) do print_(F.Line(list[i], { char = true })) end
  elseif cmd == "stats" then
    local list, all = F.Stats()
    if all.games == 0 then print_("No battlegrounds recorded yet."); return end
    for _, b in ipairs({ all, unpack(list) }) do
      print_(string.format("%s: %d games, %d-%d%s, %s honor/hour", b.map, b.games, b.win, b.loss + b.left,
        b.rate and string.format(" (%d%%)", math.floor(b.rate * 100 + 0.5)) or "",
        b.honorHour and F.Num(b.honorHour) or "?"))
    end
  elseif cmd == "summary" then
    db.opts.summary = not db.opts.summary
    print_("Line in chat after each match: " .. (db.opts.summary and "on" or "off") .. ".")
  elseif cmd == "forget" and rest == "last" then
    local m = table.remove(db.matches, 1)
    print_(m and ("Removed: " .. F.Line(m)) or "Nothing to remove.")
    if F.UI and F.UI.Refresh then F.UI.Refresh() end
  else
    local c = F.CMD
    print_(c .. " off pauses Fieldbook on this character (matches are still recorded quietly), " .. c .. " on resumes it.")
    print_(c .. " opens the history. " .. c .. " last [n] lists the last games in chat, " .. c .. " stats shows win rates per map, " ..
      c .. " summary turns the after-match line on or off, " .. c .. " forget last removes the newest entry.")
  end
end
-- /fieldbook always; the short /fb only when nothing else (the game or another addon) uses it.
function F.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= F.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "FIELDBOOK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end
function F.ClaimSlash()
  SLASH_FIELDBOOK1 = "/fieldbook"
  if F.SlashFree("/fb") then SLASH_FIELDBOOK2 = "/fb"; F.CMD = "/fb" else SLASH_FIELDBOOK2 = nil; F.CMD = "/fieldbook" end
  SlashCmdList.FIELDBOOK = F.Slash
end
F.CMD = "/fieldbook"
SLASH_FIELDBOOK1 = "/fieldbook"
SlashCmdList.FIELDBOOK = F.Slash
