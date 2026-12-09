-- Reservewise: soft reserves for Forever raids, run from inside the game.
-- The raid leader opens a session; players reserve by whisper ("sr [item]") or with the addon; reserves
-- can be imported from a softres.it CSV. When an item drops, everyone running Reservewise sees who
-- reserved it, and the leader can start a roll that only counts the reservers' /rolls.
-- Posts to raid chat and answers whispers only while you run a session you started.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

-- The Forever client hides some values from addons during combat ("secret" values): they cannot be
-- compared, joined or used in arithmetic. Events carrying one are skipped instead of raising errors.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local R = _G.Reservewise
R.VERSION = "0.1.5"
R.PREFIX = "RESERVEWISE"
R.PROTO = 1
R.MAX_LOG = 200
R.SEND_BATCH, R.SEND_GAP = 6, 0.6
R.SYNC_DELAY = 3
R.STALE_AFTER = 12 * 3600

local db
local session = { view = nil, queue = {}, sending = false, roll = nil, lastReply = {}, incoming = nil }
R.session = session

local function now() return GetTime() end
local function stamp() return time and time() or 0 end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd08040Reservewise:|r " .. msg) end
R.say = say
local function api(ns, name) return (ns and ns[name]) or _G[name] end

local function shortName(name)
  if not name then return nil end
  if Ambiguate then return Ambiguate(name, "none") end
  return (name:gsub("%-.*$", ""))
end
R.shortName = shortName

function R.Norm(s)
  if type(s) ~= "string" then return "" end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", ""):gsub("|H[^|]*|h", ""):gsub("|h", "")
  s = s:lower():gsub("[%[%]]", ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  return s
end

-- Items ------------------------------------------------------------------------------------------------------
-- "sr [Link]" / "[Name]" / "plain name" -> { key, name, link }.
function R.ParseItem(text)
  if type(text) ~= "string" then return nil end
  local link = text:match("|c%x+|Hitem:[^|]+|h%[[^%]]+%]|h|r") or text:match("|Hitem:[^|]+|h%[[^%]]+%]|h")
  if link then
    local id = tonumber(link:match("item:(%d+)"))
    local name = link:match("%[(.-)%]")
    return { key = id and tostring(id) or R.Norm(name), id = id, name = name, link = link }
  end
  local name = text:match("%[(.-)%]") or text
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" then return nil end
  -- A name seen on loot before gets its link back.
  local seen = R.SeenLink(name)
  if seen then return R.ParseItem(seen) end
  return { key = R.Norm(name), name = name }
end

function R.SameItem(a, b)
  if not a or not b then return false end
  if a.id and b.id then return a.id == b.id end
  return R.Norm(a.name) == R.Norm(b.name)
end

function R.SeenLink(name)
  local n = R.Norm(name)
  for _, list in pairs(db.seen) do
    for key, link in pairs(list) do if key == n then return link end end
  end
end

function R.RememberLoot(link)
  local it = R.ParseItem(link)
  if not it or not it.link then return end
  local raid = (db.session and db.session.raid) or "?"
  db.seen[raid] = db.seen[raid] or {}
  db.seen[raid][R.Norm(it.name)] = it.link
end

-- Session ---------------------------------------------------------------------------------------------------------
local function me() return UnitName("player") or "?" end

function R.Active()
  -- The session shown: your own, or the one the leader shares.
  return db.session or session.view
end
function R.IsOwner() return db.session ~= nil and db.session.owner == me() end

local function log(text)
  local s = db.session
  if not s then return end
  s.log[#s.log + 1] = { t = stamp(), text = text }
  while #s.log > R.MAX_LOG do table.remove(s.log, 1) end
end
R.Log = log

function R.FindRaid(text)
  local t = R.Norm(text)
  if t == "" then return nil end
  for _, r in ipairs(R.RAIDS) do
    if r.key == t or R.Norm(r.name) == t or R.Norm(r.name):find(t, 1, true) then return r end
  end
end

function R.Start(raidName, limit)
  db.session = { owner = me(), raid = raidName, limit = limit or db.opts.limit, locked = false, open = true,
    started = stamp(), reserves = {}, won = {}, log = {} }
  log("Session started: " .. raidName .. ", " .. db.session.limit .. " per player")
  R.QueueSync()
  R.Changed("session")
  return db.session
end

function R.End()
  local s = db.session
  if not s then return nil end
  log("Session ended")
  db.last = s
  db.session = nil
  R.SendAddon("X")
  R.Changed("session")
  return s
end

-- Raid members right now: name -> true.
function R.Roster()
  local list = { [me()] = true }
  local kind = R.GroupKind()
  if kind then
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    for i = 1, n do
      local unit = (kind == "RAID") and ("raid" .. i) or ("party" .. i)
      local name = UnitName(unit)
      if name and not isSecret(name) then list[shortName(name)] = true end
    end
  end
  return list
end

-- A name from a whisper, a CSV or a command, matched to the raid: exact, then case-insensitive, then the
-- first name alone (Forever characters can carry a surname that softres.it lists without).
function R.MatchPlayer(name)
  name = shortName(name)
  if not name or name == "" then return nil end
  local roster = R.Roster()
  if roster[name] then return name end
  local low = name:lower()
  for n in pairs(roster) do if n:lower() == low then return n end end
  local first = low:match("^(%S+)")
  for n in pairs(roster) do
    local nf = n:lower():match("^(%S+)")
    if nf == first then return n end
  end
  return name
end

-- Reserves imported or typed before a player joined are keyed by the name as written ("jaina").
-- Once that player is in the group, move them to the real name, merging with any list already there.
function R.Rekey(s)
  s = s or db.session
  if not s or not s.reserves then return 0 end
  local roster, moved = R.Roster(), 0
  local keys = {}
  for name in pairs(s.reserves) do if not roster[name] then keys[#keys + 1] = name end end
  table.sort(keys)
  for _, name in ipairs(keys) do
    local real = R.MatchPlayer(name)
    if real ~= name and roster[real] then
      local into = s.reserves[real] or {}
      s.reserves[real] = into
      for _, it in ipairs(s.reserves[name]) do
        local dupe = false
        for _, have in ipairs(into) do if R.SameItem(have, it) then dupe = true end end
        if not dupe then into[#into + 1] = it end
      end
      s.reserves[name] = nil
      moved = moved + 1
    end
  end
  if moved > 0 then R.Changed("reserves") end
  return moved
end

-- Add a reserve. Returns status, item: added | changed | dupe | limit | locked | closed | noitem | nosession.
function R.AddReserve(player, text, force)
  local s = db.session
  if not s then return "nosession" end
  if not s.open then return "closed" end
  if s.locked and not force then return "locked" end
  local item = R.ParseItem(text)
  if not item then return "noitem" end
  player = R.MatchPlayer(player)
  local list = s.reserves[player] or {}
  s.reserves[player] = list
  for _, it in ipairs(list) do if R.SameItem(it, item) then return "dupe", it end end
  if #list >= s.limit and not force then
    if s.limit == 1 then
      local old = list[1]
      list[1] = item
      log(string.format("%s changed %s to %s", player, old.name, item.name))
      R.QueueSync(); R.Changed("reserves")
      return "changed", item, old
    end
    return "limit"
  end
  list[#list + 1] = item
  log(string.format("%s reserved %s", player, item.name))
  R.QueueSync(); R.Changed("reserves")
  return "added", item
end

function R.RemoveReserve(player, text)
  local s = db.session
  if not s then return 0 end
  player = R.MatchPlayer(player)
  local list = s.reserves[player]
  if not list then return 0 end
  local removed = 0
  if not text or text == "" then
    removed = #list
    s.reserves[player] = nil
  else
    local item = R.ParseItem(text)
    for i = #list, 1, -1 do
      if R.SameItem(list[i], item) then table.remove(list, i); removed = removed + 1 end
    end
    if #list == 0 then s.reserves[player] = nil end
  end
  if removed > 0 then log(string.format("%s removed %d reserve%s", player, removed, removed == 1 and "" or "s")); R.QueueSync(); R.Changed("reserves") end
  return removed
end

-- Who reserved this item, in the session shown.
function R.Holders(itemText, sess)
  sess = sess or R.Active()
  local item = type(itemText) == "table" and itemText or R.ParseItem(itemText)
  local out = {}
  if not sess or not item then return out end
  for player, list in pairs(sess.reserves) do
    for _, it in ipairs(list) do if R.SameItem(it, item) then out[#out + 1] = player; break end end
  end
  table.sort(out)
  return out
end

-- Reserves grouped by item: { { item, players = {...} } } sorted by most reserved.
function R.ByItem(sess)
  sess = sess or R.Active()
  local groups = {}
  if not sess then return groups end
  for player, list in pairs(sess.reserves) do
    for _, it in ipairs(list) do
      local g
      for _, x in ipairs(groups) do if R.SameItem(x.item, it) then g = x end end
      if not g then g = { item = it, players = {} }; groups[#groups + 1] = g end
      g.players[#g.players + 1] = player
    end
  end
  for _, g in ipairs(groups) do table.sort(g.players) end
  table.sort(groups, function(a, b)
    if #a.players ~= #b.players then return #a.players > #b.players end
    return R.Norm(a.item.name) < R.Norm(b.item.name)
  end)
  return groups
end

-- Raid members who have not reserved yet.
function R.Missing(sess)
  sess = sess or R.Active()
  local out = {}
  if not sess then return out end
  for name in pairs(R.Roster()) do if not sess.reserves[name] then out[#out + 1] = name end end
  table.sort(out)
  return out
end

function R.ItemText(it) return it.link or ("[" .. it.name .. "]") end

-- Whispers ---------------------------------------------------------------------------------------------------------------
local function reply(to, text)
  SendChatMessage("[SR] " .. text, "WHISPER", nil, to)
end

function R.OnWhisper(msg, sender)
  if not R.IsOwner() or not db.opts.whisper or type(msg) ~= "string" then return false end
  if msg:find("^%[SR%]") or msg:find("^Reservewise") then return false end
  local rest = msg:match("^%s*[!]?[Ss][Rr]%s+(.*)$") or (msg:match("^%s*[!]?[Ss][Rr]%s*$") and "")
  if not rest then return false end
  local who = shortName(sender)
  local s = db.session
  local cmd = R.Norm(rest)
  local player = R.MatchPlayer(who)
  if cmd == "" or cmd == "help" or cmd == "?" then
    reply(who, string.format("%s, %d per player. Whisper 'sr [item]', 'sr list' or 'sr clear'.", s.raid, s.limit))
  elseif cmd == "list" then
    local list = s.reserves[player]
    local names = {}
    for _, it in ipairs(list or {}) do names[#names + 1] = it.name end
    reply(who, #names > 0 and ("Your reserves: " .. table.concat(names, ", ") .. ".") or "You have no reserves yet.")
  elseif cmd == "clear" then
    if s.locked then reply(who, "Reserves are locked.") return true end
    local n = R.RemoveReserve(player)
    reply(who, n > 0 and "Your reserves are cleared." or "You had no reserves.")
  else
    local status, item, old = R.AddReserve(who, rest)
    local name = item and item.name or rest
    if status == "added" then reply(who, string.format("Reserved: %s (%d of %d).", name, #s.reserves[player], s.limit))
    elseif status == "changed" then reply(who, string.format("Changed: %s instead of %s.", name, old.name))
    elseif status == "dupe" then reply(who, "You already reserved " .. name .. ".")
    elseif status == "limit" then reply(who, string.format("You already have %d reserves. Whisper 'sr clear' first.", s.limit))
    elseif status == "locked" then reply(who, "Reserves are locked.")
    elseif status == "closed" then reply(who, "Reserves are closed.")
    else reply(who, "Which item? Shift-click it into the whisper.") end
  end
  return true
end

-- softres.it CSV ------------------------------------------------------------------------------------------------------------
local function splitCSV(line)
  local out, field, quoted, i = {}, "", false, 1
  while i <= #line do
    local c = line:sub(i, i)
    if quoted then
      if c == '"' then
        if line:sub(i + 1, i + 1) == '"' then field = field .. '"'; i = i + 1 else quoted = false end
      else field = field .. c end
    elseif c == '"' then quoted = true
    elseif c == "," then out[#out + 1] = field; field = ""
    else field = field .. c end
    i = i + 1
  end
  out[#out + 1] = field
  return out
end
R.SplitCSV = splitCSV

-- Returns added, skipped (list of "line: reason").
function R.ImportCSV(text)
  local s = db.session
  if not s then return 0, { "no session" } end
  local lines = {}
  for line in (text or ""):gmatch("[^\r\n]+") do if line:find("%S") then lines[#lines + 1] = line end end
  if #lines == 0 then return 0, { "empty" } end
  local head = splitCSV(lines[1])
  local col = {}
  for i, h in ipairs(head) do col[R.Norm(h)] = i end
  local first = 2
  if not col.name and col.player then col.name = col.player end
  if not col.name then
    -- No header: "Player,Item" per line.
    col = { name = 1, item = 2 }
    first = 1
  end
  local added, skipped = 0, {}
  for i = first, #lines do
    local f = splitCSV(lines[i])
    local player = f[col.name]
    local itemName = col.item and f[col.item]
    local id = col.itemid and tonumber(f[col.itemid])
    if not player or player == "" or (not itemName and not id) then
      skipped[#skipped + 1] = lines[i] .. ": missing player or item"
    else
      local text = itemName or ("item " .. id)
      local seen = itemName and R.SeenLink(itemName)
      local item
      if seen then item = seen
      elseif id then item = "|cffa335ee|Hitem:" .. id .. "::::::::60:::::|h[" .. (itemName or ("Item " .. id)) .. "]|h|r"
      else item = text end
      local status = R.AddReserve(player, item, true)
      if status == "added" then added = added + 1 else skipped[#skipped + 1] = player .. " " .. text .. ": " .. status end
    end
  end
  log(string.format("Imported %d reserves from CSV", added))
  return added, skipped
end

function R.ExportText(sess)
  sess = sess or R.Active() or db.last
  if not sess then return "" end
  local out = { string.format("%s soft reserves (%d per player)", sess.raid, sess.limit) }
  for _, g in ipairs(R.ByItem(sess)) do
    out[#out + 1] = string.format("%s: %s", g.item.name, table.concat(g.players, ", "))
  end
  local wins = {}
  for _, w in ipairs(sess.won or {}) do wins[#wins + 1] = string.format("%s -> %s%s", w.item, w.player, w.roll and (" (" .. w.roll .. ")") or "") end
  if #wins > 0 then out[#out + 1] = "Awarded:"; for _, w in ipairs(wins) do out[#out + 1] = "  " .. w end end
  return table.concat(out, "\n")
end

-- Group sync ----------------------------------------------------------------------------------------------------------------
function R.GroupKind()
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end

function R.SendAddon(msg)
  local kind = R.GroupKind()
  local f = api(C_ChatInfo, "SendAddonMessage")
  if kind and f then f(R.PREFIX, msg, kind) end
end

local function pump()
  local q = session.queue
  for _ = 1, R.SEND_BATCH do
    local m = table.remove(q, 1)
    if not m then break end
    R.SendAddon(m)
  end
  if #q > 0 and C_Timer and C_Timer.After then
    C_Timer.After(R.SEND_GAP, pump)
  else
    session.sending = false
  end
end

function R.Encode(sess)
  local msgs = {}
  local entries = {}
  for player, list in pairs(sess.reserves) do
    for _, it in ipairs(list) do entries[#entries + 1] = { player, it } end
  end
  table.sort(entries, function(a, b) return a[1] < b[1] end)
  msgs[1] = string.format("S:%d:%d:%d:%d:%d:%s", R.PROTO, sess.limit, sess.locked and 1 or 0, sess.open and 1 or 0, #entries, (sess.raid or "?"):gsub(":", " "))
  for _, e in ipairs(entries) do
    msgs[#msgs + 1] = string.format("E:%s:%d:%s", e[1], e[2].id or 0, (e[2].name or "?"):sub(1, 180))
  end
  return msgs
end

function R.Sync()
  session.syncPending = false
  if not R.IsOwner() or not R.GroupKind() then return false end
  session.queue = R.Encode(db.session)
  if not session.sending then session.sending = true; pump() end
  return true
end

function R.QueueSync()
  -- One send per burst of changes; a pending flag older than a few seconds is stale (a lost timer).
  if session.syncPending and now() - (session.syncAt or 0) < R.SYNC_DELAY + 5 then return end
  session.syncPending, session.syncAt = true, now()
  if C_Timer and C_Timer.After then C_Timer.After(R.SYNC_DELAY, R.Sync) else R.Sync() end
end

local function trusted(name)
  if not R.GroupKind() then return false end
  local kind = R.GroupKind()
  local n = GetNumGroupMembers and GetNumGroupMembers() or 0
  for i = 1, n do
    local unit = (kind == "RAID") and ("raid" .. i) or ("party" .. i)
    local un = UnitName(unit)
    if un and not isSecret(un) and shortName(un) == name then
      return (UnitIsGroupLeader and UnitIsGroupLeader(unit)) or (UnitIsGroupAssistant and UnitIsGroupAssistant(unit)) or false
    end
  end
  return false
end
R.Trusted = trusted

function R.OnAddonMessage(prefix, msg, _, sender)
  if prefix ~= R.PREFIX or type(msg) ~= "string" then return end
  local who = shortName(sender)
  if not who or who == me() then return end
  if msg == "Q" then if R.IsOwner() then R.QueueSync() end return end
  if not trusted(who) then return end
  if msg == "X" then
    if session.view and session.view.owner == who then session.view = nil; R.Changed("view") end
    return
  end
  local proto, limit, locked, open, count, raid = msg:match("^S:(%d+):(%d+):(%d):(%d):(%d+):(.*)$")
  if proto then
    session.incoming = { owner = who, raid = raid, limit = tonumber(limit), locked = locked == "1", open = open == "1",
      reserves = {}, won = {}, expect = tonumber(count), got = 0 }
    if session.incoming.expect == 0 then session.view = session.incoming; session.incoming = nil; R.Changed("view") end
    return
  end
  local player, id, name = msg:match("^E:([^:]+):(%d+):(.*)$")
  local inc = session.incoming
  if player and inc and inc.owner == who then
    id = tonumber(id)
    local it = { key = id ~= 0 and tostring(id) or R.Norm(name), id = id ~= 0 and id or nil, name = name }
    if it.id then it.link = R.SeenLink(name) end
    inc.reserves[player] = inc.reserves[player] or {}
    table.insert(inc.reserves[player], it)
    inc.got = inc.got + 1
    if inc.got >= inc.expect then
      session.view = inc
      session.incoming = nil
      R.Changed("view")
    end
  end
end

-- Announcements -----------------------------------------------------------------------------------------------------------
-- Chat lines are capped at 255 characters: long lists go out in several lines, split at spaces.
function R.Chunks(text, max)
  max = max or 245
  local out, cur = {}, ""
  for word in text:gmatch("%S+") do
    if #word > max then word = word:sub(1, max) end
    if cur == "" then cur = word
    elseif #cur + 1 + #word <= max then cur = cur .. " " .. word
    else out[#out + 1] = cur; cur = word end
  end
  if cur ~= "" then out[#out + 1] = cur end
  return out
end

function R.Announce(text)
  local kind = R.GroupKind()
  if not kind then say(text) return end
  for _, part in ipairs(R.Chunks(text, 245)) do SendChatMessage("[SR] " .. part, kind) end
end

-- Rolls -------------------------------------------------------------------------------------------------------------------
local rollPattern, rollFormat
function R.RollPattern()
  local fmt = RANDOM_ROLL_RESULT or R.ROLL_FORMAT
  if rollPattern and rollFormat == fmt then return rollPattern end
  rollFormat = fmt
  fmt = fmt:gsub("%%%d%$", "%%")
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  rollPattern = "^" .. p .. "$"
  return rollPattern
end

-- Start a roll for an item among its reservers. Returns the roll, or a status string.
function R.StartRoll(itemText)
  if not R.IsOwner() then return "notowner" end
  if session.roll then return "busy" end
  local item = R.ParseItem(itemText)
  if not item then return "noitem" end
  R.Rekey()
  local holders = R.Holders(item, db.session)
  local open = {}
  for _, p in ipairs(holders) do if not R.HasWon(p, item) then open[#open + 1] = p end end
  local text = R.ItemText(item)
  if #open == 0 then
    R.Announce(text .. ": no reserves. Roll as usual.")
    return "none"
  elseif #open == 1 then
    R.Award(open[1], item, nil)
    R.Announce(string.format("%s goes to %s (the only reserve).", text, open[1]))
    return "single"
  end
  local roll = { item = item, eligible = {}, rolls = {}, order = open, started = now(), id = (db.rollSeq or 0) + 1 }
  db.rollSeq = roll.id
  for _, p in ipairs(open) do roll.eligible[p] = true end
  session.roll = roll
  R.Announce(string.format("Roll for %s: %s. /roll now, %d seconds.", text, table.concat(open, ", "), db.opts.rollTime))
  if C_Timer and C_Timer.After then
    local id = roll.id
    C_Timer.After(db.opts.rollTime, function() if session.roll and session.roll.id == id then R.FinishRoll() end end)
  end
  R.Changed("roll")
  return roll
end

function R.OnSystem(msg)
  local roll = session.roll
  if not roll or type(msg) ~= "string" then return end
  local who, value, low, high = msg:match(R.RollPattern())
  if not who then return end
  who = shortName(who)
  value, low, high = tonumber(value), tonumber(low), tonumber(high)
  if not roll.eligible[who] then
    local low_ = who:lower()
    for p in pairs(roll.eligible) do if p:lower() == low_ then who = p end end
  end
  if not roll.eligible[who] then return "ignored" end
  if low ~= 1 or high ~= 100 then
    roll.bad = roll.bad or {}
    roll.bad[who] = true
    say(string.format("%s rolled %d-%d, not 1-100: ignored.", who, low, high))
    return "range"
  end
  if roll.rolls[who] then return "again" end
  roll.rolls[who] = value
  R.Changed("roll")
  local all = true
  for p in pairs(roll.eligible) do if not roll.rolls[p] then all = false end end
  if all then R.FinishRoll() end
  return "counted"
end

function R.FinishRoll()
  local roll = session.roll
  if not roll then return nil end
  session.roll = nil
  local best, top, missing = -1, {}, {}
  for _, p in ipairs(roll.order) do
    local v = roll.rolls[p]
    if v == nil then missing[#missing + 1] = p
    elseif v > best then best, top = v, { p }
    elseif v == best then top[#top + 1] = p end
  end
  local text = R.ItemText(roll.item)
  local note = #missing > 0 and (" (no roll: " .. table.concat(missing, ", ") .. ")") or ""
  if #top == 0 then
    R.Announce(text .. ": nobody rolled." .. note)
    R.Changed("roll")
    return "nobody"
  end
  if #top > 1 then
    R.Announce(string.format("%s: tie at %d between %s. Roll again.%s", text, best, table.concat(top, ", "), note))
    local again = { item = roll.item, eligible = {}, rolls = {}, order = top, started = now(), id = (db.rollSeq or 0) + 1 }
    db.rollSeq = again.id
    for _, p in ipairs(top) do again.eligible[p] = true end
    session.roll = again
    if C_Timer and C_Timer.After then
      local id = again.id
      C_Timer.After(db.opts.rollTime, function() if session.roll and session.roll.id == id then R.FinishRoll() end end)
    end
    R.Changed("roll")
    return "tie"
  end
  R.Award(top[1], roll.item, best)
  R.Announce(string.format("%s wins %s with %d.%s", top[1], text, best, note))
  return top[1]
end

function R.CancelRoll()
  if not session.roll then return false end
  R.Announce(R.ItemText(session.roll.item) .. ": roll cancelled.")
  session.roll = nil
  R.Changed("roll")
  return true
end

function R.Award(player, item, value)
  local s = db.session
  if not s then return end
  s.won[#s.won + 1] = { player = player, item = item.name, id = item.id, roll = value, t = stamp() }
  log(string.format("%s won %s%s", player, item.name, value and (" (" .. value .. ")") or ""))
  R.Changed("won")
end

function R.HasWon(player, item)
  local s = db.session
  if not s then return false end
  for _, w in ipairs(s.won) do
    if w.player == player and ((item.id and w.id == item.id) or R.Norm(w.item) == R.Norm(item.name)) then return true end
  end
  return false
end

-- Loot ----------------------------------------------------------------------------------------------------------------------
function R.LootLine(link)
  local holders = R.Holders(link)
  if #holders == 0 then return nil end
  return string.format("%s reserved by %s", link, table.concat(holders, ", "))
end

function R.OnLootOpened()
  if not R.Active() then return {} end
  local lines = {}
  local n = GetNumLootItems and GetNumLootItems() or 0
  for i = 1, n do
    local link = GetLootSlotLink and GetLootSlotLink(i)
    if link then
      R.RememberLoot(link)
      local line = R.LootLine(link)
      if line then lines[#lines + 1] = line; say(line .. (R.IsOwner() and " - /sr roll to start the roll" or "")) end
    end
  end
  return lines
end

function R.OnStartRoll(rollID)
  local link = GetLootRollItemLink and GetLootRollItemLink(rollID)
  if not link then return end
  R.RememberLoot(link)
  local holders = R.Holders(link)
  if #holders == 0 then return end
  for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
    local frame = _G["GroupLootFrame" .. i]
    if frame and frame.rollID == rollID then
      if not frame.reservewiseText then
        frame.reservewiseText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        frame.reservewiseText:SetPoint("RIGHT", frame, "LEFT", -6, 0)
        frame.reservewiseText:SetWidth(170)
        frame.reservewiseText:SetJustifyH("RIGHT")
      end
      frame.reservewiseText:SetText("|cffd08040SR:|r " .. table.concat(holders, ", "))
      frame.reservewiseText:Show()
    end
  end
  say(R.LootLine(link))
end

-- Tooltip lines for an item name.
function R.TooltipLines(name, link)
  if not db or not db.opts.tooltip or R.Paused() then return {} end
  local holders = R.Holders(link or name)
  if #holders == 0 then return {} end
  return { "Reserved by " .. table.concat(holders, ", ") }
end

-- Init and changes ----------------------------------------------------------------------------------------------------------
local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
function R.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

-- Paused on this character (/sr off): no whisper replies, loot lines, roll notes, tooltip lines or raid chat.
function R.Paused() return R.char and R.char.paused and true or false end

function R.SetPaused(p)
  R.char.paused = p or nil
  if p then
    session.roll = nil   -- a running roll stops quietly
    if R.HideUI then R.HideUI() end
    for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
      local frame = _G["GroupLootFrame" .. i]
      if frame and frame.reservewiseText then frame.reservewiseText:Hide() end
    end
    R.Changed("roll")
  end
  say(p and "paused on this character. /sr on to resume." or "on again for this character.")
end

function R.Init()
  if type(ReservewiseCharDB) ~= "table" then ReservewiseCharDB = {} end
  R.char = ReservewiseCharDB
  ReservewiseDB = ReservewiseDB or {}
  db = ReservewiseDB
  db.seen = db.seen or {}
  db.opts = db.opts or {}
  for k, v in pairs(R.DEFAULTS) do if db.opts[k] == nil then db.opts[k] = v end end
  -- A session survives a reload, but only for the character that started it.
  if db.session and db.session.owner ~= me() then db.session = nil end
  -- A session left open for more than 12 hours is last week's raid: keep it as the last session only.
  if db.session and stamp() - (db.session.started or 0) > R.STALE_AFTER then
    db.session.open = false
    db.last = db.session
    db.session = nil
    session.staleNote = true
  end
  R.db = db
end

-- Slash ----------------------------------------------------------------------------------------------------------------------
local HELP = {
  "/sr - open the window",
  "/sr start <raid> [reserves per player] - open a session (ony, hyjal, barrow or any name)",
  "/sr announce - tell the raid how to reserve",
  "/sr lock | unlock - stop or allow new reserves",
  "/sr add <player> <item> | /sr remove <player> [item] - edit reserves",
  "/sr list - reserves by item; /sr missing - who has not reserved",
  "/sr roll <item> - roll among the reservers; /sr cancel - stop it",
  "/sr import - paste a softres.it CSV; /sr export - copy the list",
  "/sr end - close the session (kept as the last session)",
  "/sr whisper | tooltip - toggle whisper replies and tooltip lines",
  "/sr off | on - pause Reservewise on this character (nothing shown or sent) / resume",
}

function R.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  local s = db.session
  if session.staleNote and not R.Paused() and cmd ~= "off" and cmd ~= "pause" then
    session.staleNote = nil
    say("Your reserve session was more than 12 hours old and has been closed. /sr list still shows it.")
  end
  if cmd == "off" or cmd == "pause" then R.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then R.SetPaused(false)
  elseif cmd == "" and R.Paused() then say("paused – /sr on to resume")
  elseif cmd == "" or cmd == "show" then
    if R.Toggle then R.Toggle() else R.Slash("list") end
  elseif cmd == "start" then
    local limit = tonumber(rest:match("(%d+)%s*$"))
    local name = rest:gsub("%s*%d+%s*$", "")
    if name == "" then say("Which raid? /sr start ony 1") return end
    if s then say("A session is already open. /sr end first.") return end
    local raid = R.FindRaid(name)
    R.Start(raid and raid.name or name, math.max(1, math.min(limit or db.opts.limit, 5)))
    say(string.format("Session open: %s, %d per player. /sr announce tells the raid.", db.session.raid, db.session.limit))
  elseif not s and (cmd == "announce" or cmd == "lock" or cmd == "unlock" or cmd == "add" or cmd == "remove" or cmd == "roll" or cmd == "end" or cmd == "import" or cmd == "cancel") then
    say("No session. /sr start <raid> first.")
  elseif cmd == "announce" then
    R.Announce(string.format("Soft reserve is open for %s: %d per player. Whisper me 'sr [item]' (shift-click the item), 'sr list' or 'sr clear'.", s.raid, s.limit))
  elseif cmd == "lock" or cmd == "unlock" then
    s.locked = cmd == "lock"
    log(s.locked and "Reserves locked" or "Reserves unlocked")
    say(s.locked and "Reserves locked." or "Reserves unlocked.")
    R.QueueSync(); R.Changed("session")
  elseif cmd == "add" then
    local player, item = rest:match("^(%S+)%s+(.+)$")
    if not player then say("/sr add <player> <item>") return end
    local status = R.AddReserve(player, item, true)
    say(string.format("%s: %s", R.MatchPlayer(player), status))
  elseif cmd == "remove" then
    local player, item = rest:match("^(%S+)%s*(.*)$")
    if not player then say("/sr remove <player> [item]") return end
    local n = R.RemoveReserve(player, item)
    say(string.format("Removed %d reserve%s from %s.", n, n == 1 and "" or "s", R.MatchPlayer(player)))
  elseif cmd == "list" then
    local sess = R.Active()
    if not sess then say("No session.") return end
    say(string.format("%s, %d per player%s:", sess.raid, sess.limit, sess.locked and ", locked" or ""))
    local groups = R.ByItem(sess)
    if #groups == 0 then say("  no reserves yet") end
    for _, g in ipairs(groups) do say(string.format("  %s: %s", R.ItemText(g.item), table.concat(g.players, ", "))) end
  elseif cmd == "missing" then
    local m = R.Missing()
    say(#m > 0 and ("No reserve yet: " .. table.concat(m, ", ")) or "Everyone has reserved.")
  elseif cmd == "roll" then
    local res = R.StartRoll(rest)
    if res == "busy" then say("A roll is running. /sr cancel stops it.")
    elseif res == "noitem" then say("Which item? /sr roll [item]")
    elseif res == "notowner" then say("Only the session owner starts rolls.") end
  elseif cmd == "cancel" then
    if not R.CancelRoll() then say("No roll is running.") end
  elseif cmd == "import" then
    if R.ShowImport then R.ShowImport() end
  elseif cmd == "export" then
    if R.ShowExport then R.ShowExport() else say(R.ExportText()) end
  elseif cmd == "end" then
    R.End()
    say("Session closed. /sr export still has its list.")
  elseif cmd == "whisper" or cmd == "tooltip" then
    db.opts[cmd] = not db.opts[cmd]
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  else
    for _, l in ipairs(HELP) do say(l) end
  end
end

-- Events ------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
R.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "CHAT_MSG_WHISPER", "CHAT_MSG_ADDON", "CHAT_MSG_SYSTEM",
  "LOOT_OPENED", "START_LOOT_ROLL", "GROUP_ROSTER_UPDATE" }) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Reservewise" then
      R.Init()
      if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(R.PREFIX) end
      SLASH_RESERVEWISE1 = "/sr"; SLASH_RESERVEWISE2 = "/reservewise"
      SlashCmdList.RESERVEWISE = R.Slash
      if R.HookTooltip then R.HookTooltip() end
    end
  elseif not db or R.Paused() then
    return
  elseif event == "CHAT_MSG_WHISPER" then
    R.OnWhisper(...)
  elseif event == "CHAT_MSG_ADDON" then
    R.OnAddonMessage(...)
  elseif event == "CHAT_MSG_SYSTEM" then
    R.OnSystem(...)
  elseif event == "LOOT_OPENED" then
    R.OnLootOpened()
  elseif event == "START_LOOT_ROLL" then
    R.OnStartRoll(...)
  elseif event == "GROUP_ROSTER_UPDATE" or event == "PLAYER_LOGIN" then
    if R.IsOwner() then R.Rekey(); R.QueueSync()
    elseif R.GroupKind() and not session.view then
      if not session.lastQuery or now() - session.lastQuery > 30 then session.lastQuery = now(); R.SendAddon("Q") end
    end
    if not R.GroupKind() and session.view then session.view = nil; R.Changed("view") end
  end
end)
