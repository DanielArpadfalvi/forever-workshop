-- Feastwise: holiday checklists for every character on the account (Feast of Winter Veil for now).
-- Reads the game's calendar if it answers, the quest log, quest completion flags and your bags; shows the
-- event window ("expected" until the game confirms it), each character's one-time quests and presents, and a
-- short shopping list. Never accepts, hands in, opens, buys or posts anything.

local F = _G.Feastwise
F.VERSION = "0.1.1"
F.CHAR_MAX = 60          -- characters kept per account
F.SEASON_MAX = 3         -- seasons kept per holiday
F.ID_MAX = 6             -- learned quest IDs per step
F.MAP_MAX = 300          -- verified / rejected quest IDs, learned item IDs
F.NEAR_DAYS = 2          -- start reading quests and bags this many days before the expected start
F.CAL_DAYS = 30          -- ask the calendar this many days before the expected start
F.LOGIN_DELAY = 8
F.BAG_GRACE = 3          -- seconds after a bank, mail, trade or guild bank window closes: bag gains are moves

local db, char, me, key
local session = { titles = {}, requested = {}, dirty = {}, lastTitle = nil, calAsked = false, windows = {}, bagGraceUntil = 0 }
F.session = session

-- Values the client may hide ("secret" values) are treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local function str(v) if type(v) ~= "string" or isSecret(v) then return nil end return v end
local function num(v) if type(v) ~= "number" or isSecret(v) or v ~= v then return nil end return v end
F.str, F.num = str, num

local function stamp() return time and time() or 0 end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe07050Feastwise:|r " .. msg) end
F.say = say
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function InCombat() return InCombatLockdown and InCombatLockdown() and true or false end
F.InCombat = InCombat
function F.Paused() return char ~= nil and char.paused == true end

function F.Norm(s)
  s = str(s)
  if not s then return "" end
  s = s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  s = s:gsub("[^%w%s]", ""):gsub("%s+", " ")
  return (s:gsub("^ ", ""):gsub(" $", ""))
end

local function plural(n, one, many) return n .. " " .. (n == 1 and one or (many or one .. "s")) end
F.Plural = plural

function F.Duration(sec)
  sec = math.max(0, math.floor(sec or 0))
  local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
  if d > 0 then return string.format("%dd %dh", d, h) end
  if h > 0 then return string.format("%dh %dm", h, m) end
  return string.format("%dm", m)
end

-- Calendar maths in realm minutes ---------------------------------------------------------------------------
-- Days since 1970-01-01 for a calendar date (proleptic Gregorian): pure arithmetic, no time zone involved.
function F.Days(y, m, d)
  y = m <= 2 and y - 1 or y
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local mp = (m + 9) % 12
  local doy = math.floor((153 * mp + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return era * 146097 + doe - 719468
end
function F.Minutes(t) return F.Days(t.year, t.month, t.day) * 1440 + (t.hour or 0) * 60 + (t.minute or 0) end
function F.DaysInMonth(y, m)
  local ny, nm = y, m + 1
  if nm > 12 then ny, nm = y + 1, 1 end
  return F.Days(ny, nm, 1) - F.Days(y, m, 1)
end

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
function F.FormatDate(t)
  return string.format("%s %d, %02d:%02d", MONTHS[t.month] or "?", t.day or 0, t.hour or 0, t.minute or 0)
end

-- The realm's date and time from the game; the computer's clock only when the game does not say.
local function validCal(t)
  return type(t) == "table" and num(t.year) and num(t.month) and num(t.monthDay) and num(t.hour) and num(t.minute)
    and t.month >= 1 and t.month <= 12 and t.monthDay >= 1 and t.monthDay <= 31 and t.year > 1900
end
function F.Now()
  local f = api(C_DateAndTime, "GetCurrentCalendarTime")
  if f then
    local ok, t = pcall(f)
    if ok and validCal(t) then
      return { year = t.year, month = t.month, day = t.monthDay, hour = t.hour, minute = t.minute, realm = true }
    end
  end
  if date then
    local ok, t = pcall(date, "*t")
    if ok and type(t) == "table" and num(t.year) and num(t.month) and num(t.day) then
      return { year = t.year, month = t.month, day = t.day, hour = t.hour or 0, minute = t.min or 0, realm = false }
    end
  end
end

-- The holiday's window that matters now: the one running, or else the next one. Season = the start year.
function F.ExpectedWindow(h, now)
  local wraps = h.finish.month < h.start.month
  for y = now.year - 1, now.year + 1 do
    local s = { year = y, month = h.start.month, day = h.start.day, hour = h.start.hour, minute = h.start.minute }
    local e = { year = wraps and y + 1 or y, month = h.finish.month, day = h.finish.day, hour = h.finish.hour, minute = h.finish.minute }
    if F.Minutes(e) > F.Minutes(now) then return y, s, e end
  end
end

local function seasonKey(h, year) return h.key .. ":" .. year end
F.SeasonKey = seasonKey

-- Saved data ------------------------------------------------------------------------------------------------
local function text(v, max) v = str(v); if v and v ~= "" then return v:sub(1, max or 80) end end
local function int(v, lo, hi) v = num(v); if v and v >= lo and v <= hi then return math.floor(v) end end
local function calTime(t)
  if type(t) ~= "table" then return nil end
  local y, m, d = int(t.year, 1900, 3000), int(t.month, 1, 12), int(t.day, 1, 31)
  if not (y and m and d) then return nil end
  return { year = y, month = m, day = d, hour = int(t.hour, 0, 23) or 0, minute = int(t.minute, 0, 59) or 0 }
end
F.CalTime = calTime

local function cleanStepMap(src, fn)
  local out = {}
  if type(src) ~= "table" then return out end
  local n = 0
  for k, v in pairs(src) do
    if type(k) == "string" and #k <= 40 and n < 40 then
      local c = fn(v)
      if c ~= nil then out[k] = c; n = n + 1 end
    end
  end
  return out
end

local function cleanSeasonChar(c)
  if type(c) ~= "table" then return nil end
  return {
    done = cleanStepMap(c.done, function(v)
      if type(v) ~= "table" then return nil end
      return { t = int(v.t, 0, 1e10) or 0, id = int(v.id, 1, 1e7), how = text(v.how, 20) }
    end),
    maybe = cleanStepMap(c.maybe, function(v) return int(v, 1, 1e7) end),
    open = cleanStepMap(c.open, function(v) return v == true or nil end),
    got = cleanStepMap(c.got, function(v) return int(v, 0, 1e10) end),
    log = cleanStepMap(c.log, function(v)
      if type(v) ~= "table" then return nil end
      local missing = {}
      if type(v.missing) == "table" then
        for i = 1, math.min(#v.missing, 10) do missing[#missing + 1] = text(v.missing[i], 120) end
      end
      return { have = int(v.have, 0, 99) or 0, need = int(v.need, 0, 99) or 0, complete = v.complete == true, missing = missing }
    end),
    scanned = int(c.scanned, 0, 1e10),
  }
end

-- SavedVariables come back as a fresh, checked table: a damaged entry is dropped, never trusted.
function F.Sanitize(d)
  local out = { v = 1, opts = { remind = true, onlyOpen = false }, chars = {}, hidden = {}, seasons = {}, ids = {},
    verified = {}, bad = {}, known = {}, items = {}, reminded = {}, window = nil }
  if type(d) ~= "table" then return out end
  if type(d.opts) == "table" then
    if d.opts.remind == false then out.opts.remind = false end
    if d.opts.onlyOpen == true then out.opts.onlyOpen = true end
  end
  if type(d.window) == "table" then
    local p = text(d.window.point, 20)
    local x, y = int(d.window.x, -5000, 5000), int(d.window.y, -5000, 5000)
    if p and x and y then out.window = { point = p, x = x, y = y } end
  end
  -- Characters: the most recently seen are kept when there are too many.
  local list = {}
  if type(d.chars) == "table" then
    for k, c in pairs(d.chars) do
      if type(k) == "string" and k ~= "" and #k <= 80 and type(c) == "table" then
        list[#list + 1] = { k = k, c = {
          name = text(c.name, 40) or k:match("^[^-]+"), realm = text(c.realm, 40), class = text(c.class, 20),
          level = int(c.level, 1, 200), faction = (c.faction == "Alliance" or c.faction == "Horde") and c.faction or nil,
          seen = int(c.seen, 0, 1e10) or 0 } }
      end
    end
  end
  table.sort(list, function(a, b) if a.c.seen ~= b.c.seen then return a.c.seen > b.c.seen end return a.k < b.k end)
  for i = 1, math.min(#list, F.CHAR_MAX) do out.chars[list[i].k] = list[i].c end
  if type(d.hidden) == "table" then
    for k, v in pairs(d.hidden) do if out.chars[k] and v == true then out.hidden[k] = true end end
  end
  -- Seasons: newest few per holiday, only for holidays this version knows.
  if type(d.seasons) == "table" then
    local per = {}
    for k, s in pairs(d.seasons) do
      local hk, y
      if type(k) == "string" then hk, y = k:match("^(%w+):(%d%d%d%d)$") end
      if hk and F.HOLIDAYS[hk] and type(s) == "table" then
        per[hk] = per[hk] or {}
        per[hk][#per[hk] + 1] = { k = k, y = tonumber(y), s = s }
      end
    end
    for _, arr in pairs(per) do
      table.sort(arr, function(a, b) return a.y > b.y end)
      for i = 1, math.min(#arr, F.SEASON_MAX) do
        local s = arr[i].s
        local o = { chars = {} }
        if type(s.seen) == "table" and text(s.seen.what, 120) then
          o.seen = { what = text(s.seen.what, 120), t = int(s.seen.t, 0, 1e10) or 0 }
        end
        if type(s.cal) == "table" then
          local cs, ce = calTime(s.cal.start), calTime(s.cal.finish)
          if cs and ce and F.Minutes(ce) > F.Minutes(cs) then o.cal = { start = cs, finish = ce } end
        end
        if type(s.chars) == "table" then
          for ck, c in pairs(s.chars) do
            if out.chars[ck] then o.chars[ck] = cleanSeasonChar(c) end
          end
        end
        out.seasons[arr[i].k] = o
      end
    end
  end
  -- Learned quest IDs: ids[holiday][step][id] = faction.
  if type(d.ids) == "table" then
    for hk, steps in pairs(d.ids) do
      if F.HOLIDAYS[hk] and type(steps) == "table" then
        out.ids[hk] = {}
        for sk, ids in pairs(steps) do
          if F.StepByKey(F.HOLIDAYS[hk], sk) and type(ids) == "table" then
            local m, n = {}, 0
            for id, fac in pairs(ids) do
              id = int(id, 1, 1e7)
              if id and n < F.ID_MAX and (fac == "Alliance" or fac == "Horde" or fac == "any") then m[id] = fac; n = n + 1 end
            end
            out.ids[hk][sk] = m
          end
        end
      end
    end
  end
  local function idMap(src, dst, fn)
    if type(src) ~= "table" then return end
    local n = 0
    for k, v in pairs(src) do
      local id = int(k, 1, 1e7)
      local c = id and fn(v)
      if c ~= nil and n < F.MAP_MAX then dst[id] = c; n = n + 1 end
    end
  end
  idMap(d.verified, out.verified, function(v) return v == true or nil end)
  idMap(d.bad, out.bad, function(v) return text(v, 80) end)
  if type(d.known) == "table" then
    local n = 0
    for k, v in pairs(d.known) do
      if type(k) == "string" and #k <= 60 and v == true and n < F.MAP_MAX then out.known[k] = true; n = n + 1 end
    end
  end
  if type(d.items) == "table" then
    local n = 0
    for k, v in pairs(d.items) do
      local id = int(v, 1, 1e7)
      if type(k) == "string" and #k <= 60 and id and n < F.MAP_MAX then out.items[k] = id; n = n + 1 end
    end
  end
  if type(d.reminded) == "table" then
    for k, v in pairs(d.reminded) do
      local day = int(v, 0, 1e7)
      if out.chars[k] and day then out.reminded[k] = day end
    end
  end
  return out
end

-- Holidays and steps ----------------------------------------------------------------------------------------
function F.StepByKey(h, k) for _, s in ipairs(h.steps) do if s.key == k then return s end end end

-- Which step of a holiday a quest title belongs to: exact titles only (case and punctuation ignored).
function F.StepForTitle(h, title)
  local t = F.Norm(title)
  if t == "" then return nil end
  for _, s in ipairs(h.steps) do
    for _, x in ipairs(s.titles) do if F.Norm(x) == t then return s end end
  end
end
function F.FindTitle(title)
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    local s = F.StepForTitle(h, title)
    if s then return h, s end
  end
end

-- Candidate quest IDs for a step and a faction: shipped ones (unless the game named them as another quest)
-- plus the ones learned from the game.
function F.CandidateIDs(h, step, faction)
  local out, seen = {}, {}
  local function add(id) if not seen[id] then seen[id] = true; out[#out + 1] = id end end
  local function addList(list) for _, id in ipairs(list or {}) do if not db.bad[id] then add(id) end end end
  if step.ids then
    if faction == "Alliance" or faction == "Horde" then addList(step.ids[faction])
    else addList(step.ids.Alliance); addList(step.ids.Horde) end
  end
  local learned = db.ids[h.key] and db.ids[h.key][step.key]
  if learned then
    local ids = {}
    for id, fac in pairs(learned) do
      if fac == "any" or faction == nil or fac == faction then ids[#ids + 1] = id end
    end
    table.sort(ids)
    for _, id in ipairs(ids) do add(id) end
  end
  return out
end

-- An ID the game has shown with the step's title.
function F.IsVerified(id) return db.verified[id] == true end

local function learnID(h, step, id, faction)
  id = num(id)
  if not id or id <= 0 then return end
  db.verified[id] = true
  db.bad[id] = nil
  local shipped = false
  for _, list in pairs(step.ids or {}) do for _, x in ipairs(list) do if x == id then shipped = true end end end
  if shipped then return end
  db.ids[h.key] = db.ids[h.key] or {}
  local m = db.ids[h.key][step.key] or {}
  db.ids[h.key][step.key] = m
  if m[id] then return end
  local n = 0
  for _ in pairs(m) do n = n + 1 end
  if n >= F.ID_MAX then return end
  m[id] = (faction == "Alliance" or faction == "Horde") and faction or "any"
end
F.LearnID = learnID

-- The game told us the title of a quest ID: keep it (right title) or reject it (another quest).
function F.CheckTitle(h, step, id, title)
  title = str(title)
  if not title or title == "" then return nil end
  if F.StepForTitle(h, title) == step then
    db.verified[id] = true; db.bad[id] = nil
    if step.optional then db.known[h.key .. ":" .. step.key] = true end
    return true
  end
  if not db.verified[id] then db.bad[id] = title:sub(1, 80) end
  return false
end

local function titleFor(id)
  local f = api(C_QuestLog, "GetTitleForQuestID")
  if not f or not id then return nil end
  local ok, t = pcall(f, id)
  return ok and str(t) or nil
end

-- Ask the game for every unchecked candidate ID's title; titles not cached yet are requested once.
function F.CheckIDs()
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    for _, step in ipairs(h.steps) do
      if step.kind == "quest" then
        for _, id in ipairs(F.CandidateIDs(h, step, nil)) do
          if not db.verified[id] and not db.bad[id] then
            local t = titleFor(id)
            if t then F.CheckTitle(h, step, id, t)
            elseif not session.requested[id] then
              session.requested[id] = true
              local req = api(C_QuestLog, "RequestLoadQuestByID")
              if req then pcall(req, id) end
            end
          end
        end
      end
    end
  end
end

function F.OnQuestData(id, success)
  id = num(id)
  if not id or not session.requested[id] or not success then return end
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    for _, step in ipairs(h.steps) do
      for _, cid in ipairs(F.CandidateIDs(h, step, nil)) do
        if cid == id then F.CheckTitle(h, step, id, titleFor(id)) end
      end
    end
  end
end

-- Event window ----------------------------------------------------------------------------------------------
function F.Season(h, create, year)
  local now = F.Now()
  if not year then
    if not now then return nil end
    local w = F.Window(h, now)
    year = w and w.season
    if not year then return nil end
  end
  local k = seasonKey(h, year)
  if create and not db.seasons[k] then
    db.seasons[k] = { chars = {} }
    -- Keep only the newest seasons of this holiday.
    local years = {}
    for sk in pairs(db.seasons) do
      local hk, y = sk:match("^(%w+):(%d+)$")
      if hk == h.key then years[#years + 1] = tonumber(y) end
    end
    table.sort(years, function(a, b) return a > b end)
    for i = F.SEASON_MAX + 1, #years do db.seasons[seasonKey(h, years[i])] = nil end
  end
  return db.seasons[k], k, year
end

-- Everything known about the holiday's window right now.
-- phase: "before" | "on"; source: "calendar" (the game's calendar) or "expected" (guides);
-- confirmed: the game showed the event (calendar, an event quest or NPC) this season.
function F.Window(h, now)
  now = now or F.Now()
  if not now then return nil end
  local year, s, e = F.ExpectedWindow(h, now)
  if not year then return nil end
  -- The game's calendar may run last season past the guide's end date: that season is still the current one.
  local prev = db.seasons[seasonKey(h, year - 1)]
  if prev and prev.cal and F.Minutes(prev.cal.finish) > F.Minutes(now) then year = year - 1 end
  local season = db.seasons[seasonKey(h, year)]
  local w = { holiday = h, season = year, start = s, finish = e, source = "expected", realm = now.realm }
  if season and season.cal then
    w.start, w.finish, w.source = season.cal.start, season.cal.finish, "calendar"
  end
  local nowM, sM, eM = F.Minutes(now), F.Minutes(w.start), F.Minutes(w.finish)
  w.seen = season and season.seen or nil
  -- By the clock alone (the guide's or the calendar's window), before any sighting moves it.
  w.inWindow = nowM >= sM and nowM < eM
  if w.source == "calendar" then
    w.phase = (nowM >= sM and nowM < eM) and "on" or (nowM < sM and "before" or "over")
    w.confirmed = w.phase == "on" or w.seen ~= nil
  else
    w.phase = nowM >= sM and "on" or "before"
    w.confirmed = w.seen ~= nil
  end
  -- The game showed the event before the expected start: it is on.
  if w.phase == "before" and w.seen then w.phase = "on" end
  w.startsIn = math.max(0, (sM - nowM) * 60)
  w.endsIn = math.max(0, (eM - nowM) * 60)
  w.final = w.phase == "on" and w.endsIn <= (h.finalDays or 3) * 86400
  return w
end

-- Close to (or inside) the window: the time to read quests and bags. Quiet otherwise.
function F.Near(h, now)
  local w = F.Window(h, now)
  if not w then return false end
  if w.phase == "on" then return true end
  return w.phase == "before" and w.startsIn <= F.NEAR_DAYS * 86400
end
function F.AnyNear()
  for _, hk in ipairs(F.ORDER) do if F.Near(F.HOLIDAYS[hk]) then return true end end
  return false
end

-- The holiday to show: one that is on, else the next to start.
function F.Current()
  local best, bw
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    local w = F.Window(h)
    if w and (not bw or (w.phase == "on" and bw.phase ~= "on") or (w.phase == bw.phase and w.startsIn < bw.startsIn)) then
      best, bw = h, w
    end
  end
  return best, bw
end

-- The game showed the event (an event quest or NPC): this season is confirmed.
function F.Confirm(h, what)
  local season = F.Season(h, true)
  if not season then return end
  if not season.seen then
    season.seen = { what = tostring(what):sub(1, 120), t = stamp() }
    F.Changed("window")
  end
end

-- A quest signal (in the log, its window, a turn-in) proves the event only inside its window by the clock: a
-- quest left over from last year can sit in the log, or be handed in to a year-round NPC, before it starts.
-- Event-only NPCs and the calendar confirm at any time.
function F.ConfirmByQuest(h, what)
  local w = F.Window(h)
  if w and w.inWindow then F.Confirm(h, what) end
end

function F.WindowLines(h, w)
  if not w then return { h.name .. ": realm date unknown." } end
  local lines = {}
  local clock = w.realm and "realm time" or "your computer's clock (realm time unknown)"
  local srcTxt = w.source == "calendar" and "from the game's calendar" or "expected, from guides"
  if w.phase == "before" then
    lines[1] = string.format("%s starts in %s (%s, %s; %s).", h.name, F.Duration(w.startsIn), F.FormatDate(w.start), clock, srcTxt)
  elseif w.phase == "over" then
    lines[1] = string.format("%s is over for this season (%s).", h.name, srcTxt)
  else
    if w.confirmed then
      local by = w.source == "calendar" and "the game's calendar" or ("seen in game: " .. (w.seen and w.seen.what or "?"))
      lines[1] = string.format("%s is on (%s).", h.name, by)
    else
      lines[1] = string.format("%s is expected to be on; the game has not shown it yet.", h.name)
    end
    lines[2] = string.format("Ends in %s (%s, %s; %s).", F.Duration(w.endsIn), F.FormatDate(w.finish), clock, srcTxt)
    if w.final then
      lines[#lines + 1] = string.format("Final days: quests not handed in by %s are lost.", F.FormatDate(w.finish))
    end
  end
  if w.source ~= "calendar" then lines[#lines + 1] = h.datesNote end
  return lines
end

-- Characters ----------------------------------------------------------------------------------------------
local function charKey()
  local name = str(UnitName and UnitName("player")) or "?"
  local realm = str(GetNormalizedRealmName and GetNormalizedRealmName()) or ""
  if realm == "" and GetRealmName then realm = str(GetRealmName()) or "" end
  realm = realm:gsub("[%s%-]", "")
  return realm ~= "" and (name .. "-" .. realm) or name, name, realm
end
F.CharKey = charKey

function F.SeasonChar(season, k)
  local c = season.chars[k]
  if not c then
    c = { done = {}, maybe = {}, open = {}, got = {}, log = {} }
    season.chars[k] = c
  end
  return c
end

-- One character's state for a step: "done", "log" (in the quest log), "low" (level below the guide's gate),
-- "open" (the game says not done yet) or "unknown" (with a hint why).
function F.State(h, step, ck, sc, w)
  local c = db.chars[ck]
  sc = sc or {}
  if sc.done and sc.done[step.key] then return "done" end
  if step.kind == "present" then
    if sc.got and sc.got[step.key] then return "done" end
    return "unknown", "shows here once the game shows it (in your bags, or its quest handed in)"
  end
  local l = sc.log and sc.log[step.key]
  if l then return "log", l end
  if step.level and c and c.level and c.level < step.level then return "low" end
  if w and w.phase ~= "on" then return "unknown", "the event is not on" end
  if sc.maybe and sc.maybe[step.key] then
    return "unknown", string.format("the game marks quest %d complete, but that ID is not confirmed on Forever", sc.maybe[step.key])
  end
  if sc.open and sc.open[step.key] then return "open" end
  if w and not w.confirmed then return "unknown", "waiting for the game to show the event" end
  if ck ~= key then return "unknown", "log in on this character during the event" end
  return "unknown", "quest ID not confirmed on Forever yet: it shows once you see or hand in the quest"
end

-- Steps to list: optional ones only once the game showed them.
function F.Steps(h, kind)
  local out = {}
  for _, s in ipairs(h.steps) do
    if (not kind or s.kind == kind) and (not s.optional or db.known[h.key .. ":" .. s.key]) then out[#out + 1] = s end
  end
  return out
end

function F.Characters()
  local list = {}
  for k, c in pairs(db.chars) do
    if not db.hidden[k] then list[#list + 1] = { key = k, rec = c, name = c.name or k:match("^[^-]+") } end
  end
  table.sort(list, function(a, b)
    if a.key == b.key then return false end
    if a.key == key then return true elseif b.key == key then return false end
    if (a.rec.level or 0) ~= (b.rec.level or 0) then return (a.rec.level or 0) > (b.rec.level or 0) end
    return a.key < b.key
  end)
  return list
end

-- Open steps (open or in the log) of one character in the current season.
function F.OpenSteps(h, ck, w)
  w = w or F.Window(h)
  local season = w and db.seasons[seasonKey(h, w.season)]
  local sc = season and season.chars[ck] or {}
  local out = {}
  for _, s in ipairs(F.Steps(h, "quest")) do
    local st = F.State(h, s, ck, sc, w)
    if st == "open" or st == "log" then out[#out + 1] = s end
  end
  return out
end

-- Quest log and flags --------------------------------------------------------------------------------------------
local function logEntries()
  local out = {}
  local Q = C_QuestLog
  if Q and Q.GetInfo and Q.GetNumQuestLogEntries then
    local okn, n = pcall(Q.GetNumQuestLogEntries)
    n = okn and num(n) or nil
    if not n then return nil end
    for i = 1, n do
      local ok, q = pcall(Q.GetInfo, i)
      if not ok then return nil end
      if type(q) == "table" and not q.isHeader then
        local title, id = str(q.title), num(q.questID)
        if title then
          local done = q.isComplete
          if done == nil and id and Q.IsComplete then local okc, v = pcall(Q.IsComplete, id); done = okc and v end
          out[#out + 1] = { title = title, id = id, complete = done == true or done == 1 }
        end
      end
    end
  elseif GetNumQuestLogEntries and GetQuestLogTitle then
    for i = 1, GetNumQuestLogEntries() do
      local title, _, _, isHeader, _, isComplete, _, id = GetQuestLogTitle(i)
      title = str(title)
      if title and not isHeader then out[#out + 1] = { title = title, id = num(id), complete = isComplete == 1 or isComplete == true } end
    end
  else
    return nil
  end
  return out
end

local function objectives(id)
  local f = api(C_QuestLog, "GetQuestObjectives")
  if not f or not id then return {} end
  local ok, list = pcall(f, id)
  return (ok and type(list) == "table") and list or {}
end

local function flagged(id)
  local f = api(C_QuestLog, "IsQuestFlaggedCompleted") or rawget(_G, "IsQuestFlaggedCompleted")
  if not f then return nil end
  local ok, v = pcall(f, id)
  if not ok or isSecret(v) then return nil end
  return v == true
end
F.Flagged = flagged

-- Reads this character's quest log and completion flags into the current season's record.
function F.ScanQuests()
  if not me or InCombat() then return false end
  local entries = logEntries()
  if not entries then return false end   -- a failed read changes nothing
  local titles = {}
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    local w = F.Window(h)
    if w and F.Near(h) then
      local season = F.Season(h, true, w.season)
      local sc = F.SeasonChar(season, key)
      local log = {}
      for _, q in ipairs(entries) do
        if q.id then titles[q.id] = q.title end
        local step = F.StepForTitle(h, q.title)
        if step then
          if q.id then learnID(h, step, q.id, me.faction) end
          if step.optional then db.known[h.key .. ":" .. step.key] = true end
          F.ConfirmByQuest(h, "quest " .. q.title .. " in the quest log")
          local have, need, missing = 0, 0, {}
          for _, o in ipairs(objectives(q.id)) do
            need = need + 1
            if o.finished then have = have + 1 else missing[#missing + 1] = str(o.text) or "?" end
          end
          log[step.key] = { have = have, need = need, complete = q.complete, missing = missing }
        end
      end
      sc.log = log
      w = F.Window(h)
      -- Completion flags: trusted only for IDs the game confirmed, and only once it confirmed the event
      -- (last year's flags may still be set before it starts).
      local open, maybe = {}, {}
      if w.phase == "on" and w.confirmed then
        for _, step in ipairs(h.steps) do
          if step.kind == "quest" and not sc.done[step.key] and not log[step.key] then
            local anyVerified, anyUnknown, doneID, maybeID = false, false, nil, nil
            for _, id in ipairs(F.CandidateIDs(h, step, me.faction)) do
              local v = flagged(id)
              if v == nil then anyUnknown = true
              elseif F.IsVerified(id) then
                anyVerified = true
                if v then doneID = id end
              elseif v then maybeID = id
              else anyUnknown = true end
            end
            if doneID then
              sc.done[step.key] = { t = stamp(), id = doneID, how = "flag" }
            elseif maybeID then
              maybe[step.key] = maybeID
            elseif anyVerified and not anyUnknown then
              open[step.key] = true
            end
          end
        end
      end
      sc.open, sc.maybe = open, maybe
      sc.scanned = stamp()
    end
  end
  session.titles = titles
  return true
end

-- A quest was handed in. Its title comes from the log scan, the quest window, or the game's quest data.
function F.OnTurnIn(questID)
  questID = num(questID)
  if not questID or not me then return nil end
  local title = session.titles[questID] or titleFor(questID)
  if not title and session.lastTitle and session.lastTitle.id == questID then title = session.lastTitle.title end
  if not title and session.lastTitle and not session.lastTitle.id and stamp() - session.lastTitle.t <= 5 then title = session.lastTitle.title end
  local h, step = F.FindTitle(title)
  if not step then
    -- An expected ID handed in while its title is unknown: noted, never claimed as done.
    for _, hk in ipairs(F.ORDER) do
      local hh = F.HOLIDAYS[hk]
      for _, s in ipairs(hh.steps) do
        for _, id in ipairs(F.CandidateIDs(hh, s, me.faction)) do
          if id == questID and not title then
            local season = F.Season(hh, true)
            if season then F.SeasonChar(season, key).maybe[s.key] = questID; F.Changed("done") end
            return nil
          end
        end
      end
    end
    return nil
  end
  learnID(h, step, questID, me.faction)
  if step.optional then db.known[h.key .. ":" .. step.key] = true end
  F.ConfirmByQuest(h, "quest " .. title .. " handed in")
  local season = F.Season(h, true)
  if not season then return step end
  local sc = F.SeasonChar(season, key)
  -- Done now; the log still lists the quest for a moment, and done wins over it.
  sc.done[step.key] = { t = stamp(), id = questID, how = "turnin" }
  sc.log[step.key], sc.open[step.key], sc.maybe[step.key] = nil, nil, nil
  if step.kind == "present" then sc.got[step.key] = stamp() end
  session.lastTitle = nil
  F.Changed("done")
  return step
end

-- The quest window (offered, progress, reward): its title and giver confirm the event and teach IDs.
function F.OnQuestWindow(event)
  local title = str(GetTitleText and GetTitleText())
  local id = num(GetQuestID and GetQuestID())
  if id == 0 then id = nil end
  if title then session.lastTitle = { title = title, id = id, t = stamp() } end
  local h, step = F.FindTitle(title)
  if step then
    if id then learnID(h, step, id, me and me.faction) end
    if step.optional then db.known[h.key .. ":" .. step.key] = true end
    F.ConfirmByQuest(h, "quest " .. title .. " offered")
  end
  F.CheckNPC()
end

function F.CheckNPC()
  local n = F.Norm(UnitName and UnitName("npc"))
  if n == "" then return end
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    for _, npc in ipairs(h.npcs or {}) do
      if F.Norm(npc) == n then F.Confirm(h, "talked to " .. npc) end
    end
  end
end

-- The game's calendar ------------------------------------------------------------------------------------------
function F.AskCalendar()
  if session.calAsked or InCombat() then return end
  local C = C_Calendar
  if not C or not C.OpenCalendar then return end
  session.calAsked = true
  pcall(C.OpenCalendar)
  F.ReadCalendar()
end

local function matchesHoliday(h, e)
  if type(e) ~= "table" then return false end
  if str(e.calendarType) and e.calendarType ~= "HOLIDAY" then return false end
  local id = num(e.eventID)
  if id and h.calendarIDs and h.calendarIDs[id] then return true end
  local t = F.Norm(e.title)
  for _, part in ipairs(h.calendarTitles or {}) do if t ~= "" and t:find(part, 1, true) then return true end end
  return false
end

-- Looks for the holiday in the calendar around its expected dates; found dates replace the guide's.
function F.ReadCalendar()
  local C = C_Calendar
  if not C or not C.GetMonthInfo or not C.GetNumDayEvents or not C.GetDayEvent then return false end
  local now = F.Now()
  if not now then return false end
  local ok, info = pcall(C.GetMonthInfo, 0)
  if not ok or type(info) ~= "table" or not num(info.month) or not num(info.year) then return false end
  local base = info.year * 12 + info.month
  local found = false
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    local year, s = F.ExpectedWindow(h, now)
    -- Days from 3 before the expected start to 3 after it.
    local d0 = F.Days(s.year, s.month, s.day)
    local hit
    for d = d0 - 3, d0 + 3 do
      if hit then break end
      local y, m, dd = F.FromDays(d)
      local offset = (y * 12 + m) - base
      local okn, n = pcall(C.GetNumDayEvents, offset, dd)
      n = okn and num(n) or 0
      for i = 1, math.min(n, 30) do
        local oke, e = pcall(C.GetDayEvent, offset, dd, i)
        if oke and matchesHoliday(h, e) then
          local st = type(e.startTime) == "table" and calTime({ year = e.startTime.year, month = e.startTime.month,
            day = e.startTime.monthDay, hour = e.startTime.hour, minute = e.startTime.minute })
          local et = type(e.endTime) == "table" and calTime({ year = e.endTime.year, month = e.endTime.month,
            day = e.endTime.monthDay, hour = e.endTime.hour, minute = e.endTime.minute })
          if st and et and F.Minutes(et) > F.Minutes(st) then hit = { start = st, finish = et }; break end
        end
      end
    end
    if hit then
      -- File it under the season its start belongs to.
      local season = F.Season(h, true, hit.start.month >= h.start.month and hit.start.year or hit.start.year - 1)
      season.cal = hit
      found = true
      F.Changed("window")
    end
  end
  return found
end

-- Inverse of F.Days.
function F.FromDays(z)
  z = z + 719468
  local era = math.floor(z / 146097)
  local doe = z - era * 146097
  local yoe = math.floor((doe - math.floor(doe / 1460) + math.floor(doe / 36524) - math.floor(doe / 146096)) / 365)
  local y = yoe + era * 400
  local doy = doe - (365 * yoe + math.floor(yoe / 4) - math.floor(yoe / 100))
  local mp = math.floor((5 * doy + 2) / 153)
  local d = doy - math.floor((153 * mp + 2) / 5) + 1
  local m = mp < 10 and mp + 3 or mp - 9
  if m <= 2 then y = y + 1 end
  return y, m, d
end

-- Bags -----------------------------------------------------------------------------------------------------
-- Bank, mail, trade and guild bank windows move items into the bags: a present taken out of one is not newly
-- collected. While one is open, and for a short grace after it closes, bag gains only reset the baseline.
F.MOVE_OPEN = { BANKFRAME_OPENED = "bank", MAIL_SHOW = "mail", TRADE_SHOW = "trade", GUILDBANKFRAME_OPENED = "guildbank" }
F.MOVE_CLOSE = { BANKFRAME_CLOSED = "bank", MAIL_CLOSED = "mail", TRADE_CLOSED = "trade", GUILDBANKFRAME_CLOSED = "guildbank" }
local function clock() return GetTime and num(GetTime()) or 0 end
function F.BagsBusy() return next(session.windows) ~= nil or clock() < (session.bagGraceUntil or 0) end
function F.OnMoveWindow(event)
  if F.MOVE_OPEN[event] then session.windows[F.MOVE_OPEN[event]] = true
  elseif F.MOVE_CLOSE[event] then
    session.windows[F.MOVE_CLOSE[event]] = nil
    session.bagGraceUntil = clock() + F.BAG_GRACE
  end
end

local function itemCount(id)
  local f = api(C_Item, "GetItemCount")
  if not f or not id then return nil end
  local ok, n = pcall(f, id)
  return ok and num(n) or nil
end
F.ItemCount = itemCount

local function usable(id)
  local f = api(C_Item, "IsUsableItem")
  if not f or not id then return nil end
  local ok, v = pcall(f, id)
  if not ok or isSecret(v) or v == nil then return nil end
  return v and true or false
end

-- Present items in the bags, matched by item ID or by name (an ID found by name is learned).
-- Returns nil when a bag could not be read: nothing is changed then.
function F.ScanBags()
  if not me or InCombat() then return nil end
  local Cn = C_Container
  local numSlots = api(Cn, "GetContainerNumSlots")
  local infoF = Cn and Cn.GetContainerItemInfo
  if not numSlots then return nil end
  local found = {}
  for bag = 0, 4 do
    local ok, n = pcall(numSlots, bag)
    if not ok then return nil end
    for slot = 1, num(n) or 0 do
      local id, link
      if infoF then
        local oki, info = pcall(infoF, bag, slot)
        if not oki then return nil end
        if type(info) == "table" then id, link = num(info.itemID), str(info.hyperlink) end
      elseif GetContainerItemInfo then
        local r = { pcall(GetContainerItemInfo, bag, slot) }
        if not r[1] then return nil end
        link, id = str(r[8]), num(r[11])
      end
      if id or link then
        local name = link and link:match("%[(.-)%]")
        if link and not id then id = tonumber(link:match("item:(%d+)")) end
        found[#found + 1] = { id = id, name = name and F.Norm(name) }
      end
    end
  end
  local got = {}
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    for _, step in ipairs(h.steps) do
      local it = step.item
      if it then
        local want = db.items[F.Norm(it.name)] or it.id
        for _, x in ipairs(found) do
          if (want and x.id == want) or (x.name and x.name == F.Norm(it.name)) then
            got[step.key] = { h = h, step = step, id = x.id or want }
            if x.id and x.name == F.Norm(it.name) and x.id ~= it.id then db.items[F.Norm(it.name)] = x.id end
          end
        end
      end
    end
  end
  -- A present counts as collected this season only when it newly appears in the bags while the game has
  -- confirmed the event: one already there at login (kept from last year, say) never counts.
  local base = session.bagPresents
  local moved = F.BagsBusy() or session.bagsMoved
  session.bagsMoved = nil
  if base and not moved then
    for sk, g in pairs(got) do
      local w = F.Window(g.h)
      if not base[sk] and w and w.phase == "on" and w.confirmed then
        local season = F.Season(g.h, true, w.season)
        local sc = F.SeasonChar(season, key)
        if not sc.got[g.step.key] then sc.got[g.step.key] = stamp(); F.Changed("bags") end
      end
    end
  end
  session.bagPresents = got
  return got
end

-- Presents in the bags now, with what the game says about using them.
function F.PresentLines(h)
  local out = {}
  for _, step in ipairs(F.Steps(h, "present")) do
    local it = step.item
    local id = db.items[F.Norm(it.name)] or it.id
    local n = id and itemCount(id)
    if n and n > 0 then
      local u = usable(id)
      local what = u == true and "the game says it can be used now" or (u == false and "the game says it cannot be used yet" or "the game does not say if it can be used")
      out[#out + 1] = string.format("%s x%d in your bags: %s.", it.name, n, what)
    end
  end
  return out
end

-- Shopping: what this character's open quests still need. Quest objectives from the game win over guides.
function F.Shopping(h, w)
  w = w or F.Window(h)
  local season = w and db.seasons[seasonKey(h, w.season)]
  local sc = season and season.chars[key] or {}
  local lines, totals, order = {}, {}, {}
  for _, step in ipairs(F.Steps(h, "quest")) do
    local st, l = F.State(h, step, key, sc, w)
    if st == "log" and l and l.need > 0 then
      for _, m in ipairs(l.missing) do lines[#lines + 1] = step.name .. ": " .. m end
    elseif (st == "open" or st == "log") and step.needs then
      for _, n in ipairs(step.needs) do
        if not totals[n.id] then totals[n.id] = { need = 0, name = n.name, where = n.where, id = n.id, steps = 0 }; order[#order + 1] = n.id end
        totals[n.id].need = totals[n.id].need + n.n
        totals[n.id].steps = totals[n.id].steps + 1
      end
    end
  end
  for _, id in ipairs(order) do
    local t = totals[id]
    local have = itemCount(id)
    lines[#lines + 1] = string.format("%s: %s/%d (%s; %s, guide numbers)", t.name, have and tostring(have) or "?", t.need,
      t.where, plural(t.steps, "quest needs", "quests need") .. " it")
  end
  for _, x in ipairs(h.extras or {}) do
    local have = itemCount(x.id)
    if have and have > 0 then lines[#lines + 1] = string.format("%s: %d in your bags (%s)", x.name, have, x.where) end
  end
  return lines
end

-- Reminders --------------------------------------------------------------------------------------------------
-- One line at login, only while the event is on, only with open steps here, once per realm day per character.
function F.Reminder(force)
  if not db or not me then return nil end
  if F.Paused() or (not db.opts.remind and not force) then return nil end
  local now = F.Now()
  if not now then return nil end
  local day = F.Days(now.year, now.month, now.day)
  if not force and db.reminded[key] == day then return nil end
  for _, hk in ipairs(F.ORDER) do
    local h = F.HOLIDAYS[hk]
    local w = F.Window(h, now)
    if w and w.phase == "on" then
      local open = F.OpenSteps(h, key, w)
      if #open > 0 then
        local names = {}
        for i = 1, math.min(#open, 3) do names[i] = open[i].name end
        local more = #open > 3 and (", and " .. (#open - 3) .. " more") or ""
        local line = string.format("%s%s ends in %s. %s here: %s%s. %s for the board.",
          w.final and "Final days! " or "", h.name, F.Duration(w.endsIn),
          plural(#open, "step is", "steps are") .. " still open", table.concat(names, ", "), more, F.CMD)
        db.reminded[key] = day
        say(line)
        return line
      end
    end
  end
  return nil
end

-- Changes and flushing -------------------------------------------------------------------------------------------
local listeners = {}
function F.OnChange(fn) listeners[#listeners + 1] = fn end
function F.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

function F.MarkDirty(what)
  if not F.AnyNear() then return end   -- far from any event: no timers, nothing to read
  session.dirty[what] = true
  if InCombat() or session.flushPending then return end
  session.flushPending = true
  local token = (session.flushToken or 0) + 1
  session.flushToken = token
  local function run() if session.flushToken == token then session.flushPending = false; F.Flush() end end
  if C_Timer and C_Timer.After then C_Timer.After(1, run) else run() end
end

function F.Flush()
  session.flushPending = false
  if InCombat() then return end
  local d = session.dirty
  session.dirty = {}
  local near = F.AnyNear()
  if d.quests and near then F.CheckIDs(); F.ScanQuests(); F.Changed("quests") end
  if d.bags and near then F.ScanBags(); F.Changed("bags") end
end

-- Init ---------------------------------------------------------------------------------------------------------
function F.Init()
  FeastwiseDB = F.Sanitize(FeastwiseDB)
  db = FeastwiseDB
  if type(FeastwiseCharDB) ~= "table" then FeastwiseCharDB = {} end
  char = { paused = FeastwiseCharDB.paused == true or nil }
  FeastwiseCharDB = char
  local k, name, realm = charKey()
  key = k
  local c = db.chars[k] or {}
  db.chars[k] = c
  c.name = name
  c.realm = realm ~= "" and realm or c.realm
  local _, class = UnitClass("player")
  c.class = str(class) or c.class
  c.level = num(UnitLevel("player")) or c.level
  local fac = str(UnitFactionGroup and UnitFactionGroup("player"))
  c.faction = (fac == "Alliance" or fac == "Horde") and fac or c.faction
  c.seen = stamp()
  me = c
  -- Over the cap: the character seen longest ago goes.
  local n, oldest, ok = 0, nil, nil
  for ck, cc in pairs(db.chars) do
    n = n + 1
    if ck ~= k and (not oldest or (cc.seen or 0) < oldest) then oldest, ok = cc.seen or 0, ck end
  end
  if n > F.CHAR_MAX and ok then db.chars[ok] = nil end
  F.db, F.me, F.key, F.char = db, me, key, char
end

-- Slash ----------------------------------------------------------------------------------------------------------
function F.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= F.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "FEASTWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end
F.CMD = "/feastwise"
function F.ClaimSlash()
  SLASH_FEASTWISE1 = "/feastwise"
  if F.SlashFree("/feast") then SLASH_FEASTWISE2 = "/feast"; F.CMD = "/feast"
  else SLASH_FEASTWISE2 = nil; F.CMD = "/feastwise" end
  SlashCmdList.FEASTWISE = F.Slash
end

local function help()
  local c = F.CMD
  for _, l in ipairs({
    c .. " - open or close the board (characters x steps)",
    c .. " status - the event window and this character's steps",
    c .. " shop - what this character's open quests still need, with bag counts",
    c .. " remind - turn the once-a-day login reminder off or on",
    c .. " hide <character> - hide a character from the board (again to show)",
    c .. " off | on - pause or resume Feastwise's messages on this character",
  }) do say(l) end
  say("Feastwise never accepts, hands in, opens, buys or posts anything.")
end

local STATE_WORD = { done = "done", log = "in your quest log", low = "level too low", open = "open", unknown = "unknown" }
function F.StatusLines()
  local h, w = F.Current()
  if not h then return { "realm date unknown." } end
  local lines = F.WindowLines(h, w)
  local season = w and db.seasons[seasonKey(h, w.season)]
  local sc = season and season.chars[key] or {}
  for _, s in ipairs(F.Steps(h, "quest")) do
    local st, extra = F.State(h, s, key, sc, w)
    local tail = ""
    if st == "low" then tail = string.format(" (guide: level %d)", s.level or 0)
    elseif st == "log" and type(extra) == "table" then tail = string.format(" (%d/%d%s)", extra.have, extra.need, extra.complete and ", ready to hand in" or "")
    elseif st == "unknown" and extra then tail = " (" .. extra .. ")" end
    lines[#lines + 1] = "  " .. s.name .. ": " .. STATE_WORD[st] .. tail
  end
  for _, l in ipairs(F.PresentLines(h)) do lines[#lines + 1] = "  " .. l end
  return lines
end

function F.Slash(input)
  if not db then return end
  local cmd, rest = (str(input) or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    char.paused = true
    local fr = rawget(_G, "FeastwiseFrame")
    if fr and fr:IsShown() then fr:Hide() end
    say("paused on this character. " .. F.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    char.paused = nil; say("resumed.")
  elseif cmd == "" or cmd == "show" or cmd == "board" then
    if F.Toggle then F.Toggle() else for _, l in ipairs(F.StatusLines()) do say(l) end end
  elseif cmd == "status" then
    for _, l in ipairs(F.StatusLines()) do say(l) end
  elseif cmd == "shop" or cmd == "shopping" then
    local h, w = F.Current()
    local lines = h and F.Shopping(h, w) or {}
    if #lines == 0 then say("Nothing to buy for this character's open quests (or none are open yet).") end
    for _, l in ipairs(lines) do say(l) end
  elseif cmd == "remind" then
    db.opts.remind = not db.opts.remind
    say("login reminder " .. (db.opts.remind and "on" or "off") .. ".")
  elseif cmd == "hide" then
    -- Exact name (case ignored) first; the looser match (punctuation and accents dropped) only if none.
    local hit, matches = nil, {}
    for pass = 1, 2 do
      local fold = pass == 1 and function(v) return (str(v) or ""):lower() end or F.Norm
      local t = fold(rest)
      if t ~= "" then
        for k in pairs(db.chars) do
          if fold(k) == t then hit = k end
          if fold(k:match("^[^-]+")) == t then matches[#matches + 1] = k end
        end
      end
      if hit or #matches > 0 then break end
    end
    if not hit and #matches == 1 then hit = matches[1] end
    if not hit and #matches > 1 then
      table.sort(matches)
      say("More than one character is called " .. rest .. ": " .. table.concat(matches, ", ") .. ". Use Name-Realm.")
      return
    end
    if not hit then say("No character called " .. (rest ~= "" and rest or "that") .. ".") return end
    db.hidden[hit] = not db.hidden[hit] or nil
    say(hit .. (db.hidden[hit] and " hidden." or " shown."))
    F.Changed("chars")
  else
    help()
  end
end

-- Events ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
F.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "QUEST_ACCEPTED",
  "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE", "GOSSIP_SHOW", "QUEST_GREETING", "QUEST_DATA_LOAD_RESULT",
  "CALENDAR_UPDATE_EVENT_LIST", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "TRADE_SHOW", "TRADE_CLOSED",
  "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED", "PLAYER_ENTERING_WORLD" }) do f:RegisterEvent(e) end

function F.OnEvent(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Feastwise" then F.Init(); F.ClaimSlash() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    -- Quiet login: a short wait, then the calendar, a scan and at most one reminder line.
    local function later()
      if InCombat() then session.loginPending = true; return end
      session.loginPending = nil
      local h, w = F.Current()
      if h and w and (w.phase == "on" or w.startsIn <= F.CAL_DAYS * 86400) then F.AskCalendar() end
      if F.AnyNear() then F.CheckIDs(); F.ScanQuests(); F.ScanBags() end
      F.Changed("login")
      F.Reminder()
    end
    if C_Timer and C_Timer.After then C_Timer.After(F.LOGIN_DELAY, later) else later() end
  elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" then
    F.MarkDirty("quests")
  elseif event == "QUEST_TURNED_IN" then
    F.OnTurnIn(...)
    F.MarkDirty("quests")
  elseif event == "QUEST_DETAIL" or event == "QUEST_PROGRESS" or event == "QUEST_COMPLETE" then
    F.OnQuestWindow(event)
  elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" then
    F.CheckNPC()
  elseif event == "QUEST_DATA_LOAD_RESULT" then
    F.OnQuestData(...)
  elseif event == "CALENDAR_UPDATE_EVENT_LIST" then
    if session.calAsked and not InCombat() then F.ReadCalendar() end
  elseif event == "BAG_UPDATE_DELAYED" then
    -- A change while a bank or mail window is open is a move, even if the scan runs after the grace.
    if F.BagsBusy() then session.bagsMoved = true end
    F.MarkDirty("bags")
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- a loading screen closes every bank, mail or trade window: a missed close event must not stop counting
    if next(session.windows) ~= nil then session.windows = {}; session.bagGraceUntil = clock() + F.BAG_GRACE end
  elseif F.MOVE_OPEN[event] or F.MOVE_CLOSE[event] then
    F.OnMoveWindow(event)
  elseif event == "PLAYER_LEVEL_UP" then
    local lvl = num(...)
    if lvl and lvl >= 1 and lvl <= 200 then me.level = lvl; F.Changed("level") end
  elseif event == "PLAYER_REGEN_DISABLED" then
    if F.OnCombat then F.OnCombat(true) end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if F.OnCombat then F.OnCombat(false) end
    if session.loginPending and C_Timer and C_Timer.After then
      session.loginPending = nil
      C_Timer.After(2, function()
        if InCombat() then session.loginPending = true return end
        if F.AnyNear() then F.CheckIDs(); F.ScanQuests(); F.ScanBags() end
        F.Reminder()
      end)
    end
    if next(session.dirty) then F.Flush() end
  end
end
f:SetScript("OnEvent", F.OnEvent)
