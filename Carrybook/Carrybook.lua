-- Carrybook: who paid for the run?
-- A ledger for level 60s who sell their time: quest runs for lowbies, a paid tank or healer spot, a dungeon clear.
-- You open a run, add the customers (target, whole group or by name) with the agreed price, and every completed
-- trade with one of them is written down as a payment, a refund or a crew payout. The window shows who paid, who still
-- owes what and who left the group with money open; older debts are remembered and named when that player groups with
-- you again. Nothing is traded, invited or sent on its own: whispers and the price line go out only from a button.
Carrybook = {}
local C = Carrybook
C.VERSION = "0.1.1"
C.MAX_RUNS = 150          -- kept per character (oldest closed runs drop first)
C.MAX_CUSTOMERS = 40
C.MAX_CREW = 8
C.MAX_PAYS = 300          -- payment lines per run
C.MAX_COPPER = 1000000000 -- 100,000 gold: anything above is a typo
C.LABEL_MAX = 40          -- bytes
C.NAME_MAX = 64
C.MAX_SEND = 255
C.QUIET = 10              -- seconds after login or /reload in which nothing is said
C.LEFT_GRACE = 20         -- a customer missing from the roster this long has left (zoning and reloads are shorter)
C.STALE_OPEN = 12 * 3600  -- an open run with no activity for this long is closed at the next login

-- Small safe helpers ---------------------------------------------------------------------------------------------------
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v then return v end end
C.isSecret, C.str, C.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
C.call = call

local db, chardb, me, mine
local session = { combat = false, quietUntil = 0, token = 0, rosterToken = 0, known = {}, said = {}, queue = {},
  roster = nil }
C.session = session

local function clockNow() return (GetTime and num(call(GetTime))) or 0 end
local function now() return (time and num(call(time))) or 0 end
C.clockNow, C.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff70c0e0Carrybook:|r " .. msg) end end
C.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
C.plural = plural
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
C.trim = trim

function C.Paused() return chardb ~= nil and chardb.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown ~= nil and call(InCombatLockdown) == true
end
C.InCombat = inCombat
local function quiet() return clockNow() < session.quietUntil end

-- Text ------------------------------------------------------------------------------------------------------------------
function C.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  return s
end

-- Cuts to at most n bytes without splitting a UTF-8 character.
function C.Cut(s, n)
  s = tostring(s or "")
  n = math.max(0, math.floor(n or 0))
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end

-- Chat needs "|" doubled; a lone pipe would start an escape code and the server rejects the line.
function C.Escape(s) return (tostring(s or ""):gsub("|", "||")) end

function C.CleanLabel(s)
  s = trim(C.Plain(str(s) or ""))
  s = s:gsub("[%c]", "")
  s = C.Cut(s, C.LABEL_MAX)
  s = trim(s)
  if s == "" then return nil end
  return s
end

-- Money -----------------------------------------------------------------------------------------------------------------
-- "15g 50s" with the zero parts left out; 0 is "0g".
function C.Money(c)
  c = math.floor(num(c) or 0)
  local neg = c < 0
  if neg then c = -c end
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if k > 0 then parts[#parts + 1] = k .. "c" end
  if #parts == 0 then return "0g" end
  return (neg and "-" or "") .. table.concat(parts, " ")
end

-- "15", "15g", "15g 50s", "50s", "7.5g", "7,5", "1g20s5c" -> copper. A plain number is gold. With allowNeg a leading
-- minus is kept (a correction). Returns nil for anything else, for zero (unless allowZero) and above the cap.
function C.ParseMoney(s, allowNeg, allowZero)
  s = str(s)
  if not s then return nil end
  s = s:lower():gsub("%s+", "")
  local neg = false
  if s:sub(1, 1) == "-" then
    if not allowNeg then return nil end
    neg, s = true, s:sub(2)
  elseif s:sub(1, 1) == "+" then
    s = s:sub(2)
  end
  if s == "" then return nil end
  local total
  local plain = s:match("^(%d+[%.,]?%d*)$")
  if plain then
    local v = tonumber((plain:gsub(",", ".")))
    if not v then return nil end
    total = math.floor(v * 10000 + 0.5)
  else
    total = 0
    local pos, seen = 1, {}
    while pos <= #s do
      local a, b, n, unit = s:find("^(%d+[%.,]?%d*)([gsc])", pos)
      if not a or seen[unit] then return nil end
      seen[unit] = true
      local v = tonumber((n:gsub(",", ".")))
      if not v then return nil end
      local mult = unit == "g" and 10000 or (unit == "s" and 100 or 1)
      if unit == "c" and v ~= math.floor(v) then return nil end
      total = total + math.floor(v * mult + 0.5)
      pos = b + 1
    end
  end
  if total > C.MAX_COPPER then return nil end
  if total == 0 and not allowZero then return nil end
  return neg and -total or total
end

-- Names ------------------------------------------------------------------------------------------------------------------
function C.MyRealm()
  local r = str(call(rawget(_G, "GetNormalizedRealmName")))
  if not r then
    r = str(call(rawget(_G, "GetRealmName")))
    if r then r = r:gsub("[%s%-]", "") end
  end
  return r
end

-- "Ann", "Ann-Grimspire" on your own realm -> "Ann"; another realm keeps its suffix. Returns display and lower-case key.
function C.NameKey(name, realm)
  name = str(name)
  if not name then return nil end
  name = trim(C.Plain(name))
  local base, r = name:match("^([^%-]*)%-(.*)$")
  if not base then base = name end
  base = trim(base)
  if base == "" or base:find("[%s%c]") then return nil end
  r = str(realm) or r
  local own = C.MyRealm()
  r = r and trim(r):gsub("[%s%-]", "") or nil
  if r == "" then r = nil end
  local display = base
  if r and not (own and r:lower() == own:lower()) then display = base .. "-" .. r end
  display = C.Cut(display, C.NAME_MAX)
  return display, C.Lower(display)
end

-- string.lower only knows ASCII: "Élise" typed as "élise" must still be the same player (Latin-1 capitals, not ×).
function C.Lower(s)
  return (s:lower():gsub("\195([\128-\158])", function(b)
    if b == "\151" then return nil end
    return "\195" .. string.char(b:byte() + 32)
  end))
end

-- "Unknown" is the client's placeholder for a name that has not loaded yet: unreadable, never a player.
local function placeholder(n) return n == rawget(_G, "UNKNOWNOBJECT") or n == "Unknown" end
C.Placeholder = placeholder
local function unitName(unit)
  local n, r = call(rawget(_G, "UnitName"), unit)
  if isSecret(n) or isSecret(r) or placeholder(n) then return nil end
  return C.NameKey(n, r)
end
C.UnitNameKey = unitName

-- Saved data -------------------------------------------------------------------------------------------------------------
local function int(v, lo, hi, def)
  v = num(v)
  if not v then return def end
  v = math.floor(v)
  if lo and v < lo then return def end
  if hi and v > hi then return def end
  return v
end

local function cleanCustomer(c)
  if type(c) ~= "table" then return nil end
  local display, key = C.NameKey(c.name)
  if not key then return nil end
  return { name = display, key = key, price = int(c.price, 0, C.MAX_COPPER, 0), paid = int(c.paid, 0, C.MAX_COPPER * 10, 0),
    refund = int(c.refund, 0, C.MAX_COPPER * 10, 0), forgiven = int(c.forgiven, 0, C.MAX_COPPER, 0),
    added = int(c.added, 0, nil, 0), left = int(c.left, 0, nil, nil), joined = c.joined == true or nil }
end

local function cleanCrew(c)
  if type(c) ~= "table" then return nil end
  local display, key = C.NameKey(c.name)
  if not key then return nil end
  local share = num(c.share)
  if not share or share < 0.25 or share > 10 then share = 1 end
  return { name = display, key = key, share = share, out = int(c.out, 0, C.MAX_COPPER * 10, 0), into = int(c.into, 0, C.MAX_COPPER * 10, 0) }
end

local KINDS = { trade = true, manual = true, refund = true, payout = true, crew = true }
local function cleanRun(r)
  if type(r) ~= "table" then return nil end
  local start = int(r.start, 1, nil, nil)
  if not start then return nil end
  local run = { id = str(r.id) and C.Cut(r.id, 40) or ("r" .. start), label = C.CleanLabel(r.label) or "Run", start = start,
    stop = int(r.stop, start, nil, nil), last = int(r.last, start, nil, start), price = int(r.price, 0, C.MAX_COPPER, 0),
    selfShare = 1, cust = {}, crew = {}, pays = {} }
  local s = num(r.selfShare)
  if s and s >= 0 and s <= 10 then run.selfShare = s end
  local seen = {}
  for _, c in ipairs(type(r.cust) == "table" and r.cust or {}) do
    local cc = cleanCustomer(c)
    if cc and not seen[cc.key] and #run.cust < C.MAX_CUSTOMERS then seen[cc.key] = true; run.cust[#run.cust + 1] = cc end
  end
  local seenCrew = {}
  for _, c in ipairs(type(r.crew) == "table" and r.crew or {}) do
    local cc = cleanCrew(c)
    if cc and not seenCrew[cc.key] and #run.crew < C.MAX_CREW then seenCrew[cc.key] = true; run.crew[#run.crew + 1] = cc end
  end
  for _, p in ipairs(type(r.pays) == "table" and r.pays or {}) do
    if type(p) == "table" and #run.pays < C.MAX_PAYS then
      local _, key = C.NameKey(p.name)
      local amt = int(p.amt, -C.MAX_COPPER * 10, C.MAX_COPPER * 10, nil)
      if key and amt and KINDS[p.kind] then
        run.pays[#run.pays + 1] = { t = int(p.t, 0, nil, 0), name = C.NameKey(p.name), amt = amt, kind = p.kind }
      end
    end
  end
  return run
end
C.CleanRun = cleanRun

-- Builds fresh tables: whatever was in the file, only checked values come back.
function C.Sanitize(raw)
  local out = { v = 1, prices = {}, chars = {}, opts = { alerts = true, notes = true } }
  if type(raw) ~= "table" then return out end
  if type(raw.opts) == "table" then
    if raw.opts.alerts == false then out.opts.alerts = false end
    if raw.opts.notes == false then out.opts.notes = false end
  end
  local n = 0
  for k, p in pairs(type(raw.prices) == "table" and raw.prices or {}) do
    if type(p) == "table" and n < 50 then
      local label = C.CleanLabel(p.label)
      local price = int(p.price, 1, C.MAX_COPPER, nil)
      if label and price then out.prices[label:lower()] = { label = label, price = price }; n = n + 1 end
    end
  end
  for ck, ch in pairs(type(raw.chars) == "table" and raw.chars or {}) do
    if type(ck) == "string" and not isSecret(ck) and type(ch) == "table" then
      local runs, ids = {}, {}
      for _, r in ipairs(type(ch.runs) == "table" and ch.runs or {}) do
        local run = cleanRun(r)
        if run then
          while ids[run.id] do run.id = run.id .. "x" end   -- identical records keep distinct keys
          ids[run.id] = true
          runs[#runs + 1] = run
        end
      end
      table.sort(runs, function(a, b) return a.start < b.start end)
      -- only the newest run may be open
      for i = 1, #runs - 1 do if not runs[i].stop then runs[i].stop = runs[i].last end end
      while #runs > C.MAX_RUNS do table.remove(runs, 1) end
      out.chars[C.Cut(ck, 100)] = { runs = runs, seen = int(ch.seen, 0, nil, 0) }
    end
  end
  return out
end

-- Runs and customers --------------------------------------------------------------------------------------------------------
function C.Runs() return mine and mine.runs or {} end
function C.Open()
  local runs = C.Runs()
  local r = runs[#runs]
  if r and not r.stop then return r end
end

function C.Net(c) return (c.paid or 0) - (c.refund or 0) end
function C.Due(c) return math.max(0, (c.price or 0) - (c.forgiven or 0)) end
function C.Left(c) return math.max(0, C.Due(c) - C.Net(c)) end       -- still open
function C.Over(c) return math.max(0, C.Net(c) - C.Due(c)) end       -- paid above the price

local function findIn(list, key) for i, c in ipairs(list or {}) do if c.key == key then return c, i end end end
C.FindIn = findIn

local function touch(run) run.last = math.max(run.last or 0, now()) end

local function changed(what)
  if C.OnChanged then pcall(C.OnChanged, what) end
end
C.Changed = changed

function C.Collected(run)
  local s = 0
  for _, c in ipairs(run.cust) do s = s + C.Net(c) end
  return s
end
function C.OpenTotal(run)
  local s, n = 0, 0
  for _, c in ipairs(run.cust) do local l = C.Left(c); if l > 0 then s, n = s + l, n + 1 end end
  return s, n
end

function C.DefaultPrice(label)
  label = C.CleanLabel(label)
  local p = label and db and db.prices[label:lower()]
  return p and p.price or nil
end

local runCounter = 0
-- Opens a run. Refused while another run is open: the running one is never replaced.
function C.Start(label, price)
  if not mine then return nil, "not ready yet" end
  local open = C.Open()
  if open then return nil, "a run is already open (" .. open.label .. "); end it first" end
  label = C.CleanLabel(label) or "Run"
  price = price or C.DefaultPrice(label) or 0
  local t = now()
  runCounter = runCounter + 1
  local run = { id = "r" .. t .. "-" .. runCounter, label = label, start = t, last = t, price = price, selfShare = 1,
    cust = {}, crew = {}, pays = {} }
  for _, r in ipairs(mine.runs) do if r.id == run.id then run.id = run.id .. "x" end end
  mine.runs[#mine.runs + 1] = run
  while #mine.runs > C.MAX_RUNS do
    local dropped = false
    for i, r in ipairs(mine.runs) do
      if r.stop and C.OpenTotal(r) == 0 then table.remove(mine.runs, i); dropped = true; break end
    end
    if not dropped then table.remove(mine.runs, 1) end
  end
  changed("run")
  return run
end

function C.Summary(run)
  local open, n = C.OpenTotal(run)
  local mins = math.floor(((run.stop or now()) - run.start) / 60)
  local parts = { plural(#run.cust, "customer"), C.Money(C.Collected(run)) .. " collected" }
  if n > 0 then
    local names = {}
    for _, c in ipairs(run.cust) do if C.Left(c) > 0 and #names < 3 then names[#names + 1] = c.name end end
    if n > #names then names[#names + 1] = "+" .. (n - #names) end
    parts[#parts + 1] = C.Money(open) .. " open (" .. table.concat(names, ", ") .. ")"
  else
    parts[#parts + 1] = "nothing open"
  end
  parts[#parts + 1] = mins .. " min"
  return run.label .. ": " .. table.concat(parts, ", ")
end

function C.End()
  local run = C.Open()
  if not run then return nil, "no run is open" end
  run.stop = math.max(now(), run.start)
  touch(run)
  changed("run")
  return run
end

-- Finds a customer of the run by name: the exact name first, then a unique start of a name.
function C.Match(list, name)
  local _, key = C.NameKey(name)
  if not key then return nil, "no name given" end
  local c = findIn(list, key)
  if c then return c end
  local hit, n = nil, 0
  for _, x in ipairs(list) do
    if x.key:sub(1, #key) == key then hit, n = x, n + 1 end
  end
  if n == 1 then return hit end
  if n > 1 then return nil, "more than one name starts with " .. name end
  return nil, name .. " is not on the list"
end

function C.Add(name, price, realm)
  local run = C.Open()
  if not run then return nil, "open a run first (/cb start <label> [price])" end
  local display, key = C.NameKey(name, realm)
  if not key then return nil, "that is not a player name" end
  if key == me then return nil, "you cannot be your own customer" end
  if findIn(run.crew, key) then return nil, display .. " is in your crew" end
  local c = findIn(run.cust, key)
  if c then
    if price and price ~= c.price then c.price = price; touch(run); changed("cust"); return c, "price changed" end
    return c, "already on the list"
  end
  if #run.cust >= C.MAX_CUSTOMERS then return nil, "the list is full (" .. C.MAX_CUSTOMERS .. ")" end
  c = { name = display, key = key, price = price or run.price or 0, paid = 0, refund = 0, forgiven = 0, added = now() }
  run.cust[#run.cust + 1] = c
  touch(run)
  changed("cust")
  return c
end

function C.AddUnit(unit, price)
  if not (UnitIsPlayer and call(UnitIsPlayer, unit) == true) then return nil, "target a player first" end
  local display = unitName(unit)
  if not display then return nil, "the name cannot be read right now" end
  return C.Add(display, price)
end

-- A customer with payments stays (use forgive); one without is simply removed.
function C.Remove(name)
  local run = C.Open()
  if not run then return nil, "no run is open" end
  local c, err = C.Match(run.cust, name)
  if not c then return nil, err end
  if (c.paid or 0) > 0 or (c.refund or 0) > 0 then return nil, c.name .. " already traded money; use /cb forgive instead" end
  local _, i = findIn(run.cust, c.key)
  table.remove(run.cust, i)
  touch(run)
  changed("cust")
  return c
end

function C.SetCustomerPrice(name, price)
  local run = C.Open()
  if not run then return nil, "no run is open" end
  local c, err = C.Match(run.cust, name)
  if not c then return nil, err end
  c.price = price
  touch(run)
  changed("cust")
  return c
end

function C.SetDefaultPrice(label, price)
  label = C.CleanLabel(label)
  if not label then return nil, "give a name for the service" end
  if not price then db.prices[label:lower()] = nil; changed("prices"); return true end
  local n = 0
  for _ in pairs(db.prices) do n = n + 1 end
  if not db.prices[label:lower()] and n >= 50 then return nil, "the price list is full (50)" end
  db.prices[label:lower()] = { label = label, price = price }
  changed("prices")
  return true
end

-- Crew: players who carry with you and get a share of what the customers paid.
function C.CrewAdd(name, share)
  local run = C.Open()
  if not run then return nil, "open a run first" end
  local display, key = C.NameKey(name)
  if not key then return nil, "that is not a player name" end
  if key == me then return nil, "you are always in your own crew (/cb myshare to change your share)" end
  local cust = findIn(run.cust, key)
  if cust then
    if (cust.paid or 0) > 0 or (cust.refund or 0) > 0 then return nil, display .. " is a paying customer" end
    local _, i = findIn(run.cust, key)
    table.remove(run.cust, i)
  end
  share = num(share) or 1
  if share < 0.25 or share > 10 then return nil, "a share is between 0.25 and 10" end
  share = math.floor(share * 100 + 0.5) / 100
  local c = findIn(run.crew, key)
  if c then c.share = share
  else
    if #run.crew >= C.MAX_CREW then return nil, "the crew is full (" .. C.MAX_CREW .. ")" end
    c = { name = display, key = key, share = share, out = 0, into = 0 }
    run.crew[#run.crew + 1] = c
  end
  touch(run)
  changed("crew")
  return c
end

function C.CrewRemove(name)
  local run = C.Open()
  if not run then return nil, "no run is open" end
  local c, err = C.Match(run.crew, name)
  if not c then return nil, err end
  if (c.out or 0) > 0 or (c.into or 0) > 0 then return nil, c.name .. " already traded money with you in this run" end
  local _, i = findIn(run.crew, c.key)
  table.remove(run.crew, i)
  touch(run)
  changed("crew")
  return c
end

-- The run whose crew can be paid now: the open run, or with none open the run that ended last (crew are usually paid
-- after "End run"), for as long as an idle open run would stay open.
function C.CrewRun()
  local runs = C.Runs()
  local r = runs[#runs]
  if not r then return nil end
  if r.stop and now() - r.stop > C.STALE_OPEN then return nil end
  return r
end
local function crewOf(key)
  local r = C.CrewRun()
  local c = r and findIn(r.crew, key)
  if c then return r, c end
end
C.CrewOf = crewOf

-- Shares in hundredths: integer maths, so 0.3 of a pot is never a copper short (0.25 + 0.3 is not 0.55 in floats).
local function hundredths(s) return math.floor((num(s) or 0) * 100 + 0.5) end

-- Split of what the customers paid (net of refunds), by shares. Rounding leftovers stay with you.
function C.Split(run)
  run = run or C.CrewRun()
  if not run then return nil end
  local pot = math.max(0, C.Collected(run))
  local total = hundredths(run.selfShare or 1)
  for _, c in ipairs(run.crew) do total = total + hundredths(c.share) end
  local rows, given = {}, 0
  for _, c in ipairs(run.crew) do
    local due = total > 0 and math.floor(pot * hundredths(c.share) / total) or 0
    given = given + due
    local settled = (c.out or 0) - (c.into or 0)
    rows[#rows + 1] = { name = c.name, key = c.key, share = c.share, due = due, settled = settled, owe = due - settled }
  end
  return { pot = pot, total = total / 100, rows = rows, mine = pot - given, run = run }
end

-- Money coming in or going out --------------------------------------------------------------------------------------------
local function addPay(run, display, amt, kind)
  if #run.pays >= C.MAX_PAYS then table.remove(run.pays, 1) end
  run.pays[#run.pays + 1] = { t = now(), name = display, amt = amt, kind = kind }
  touch(run)
end

-- Every run of this character where the player is a customer, oldest first.
local function customerRuns(key)
  local out = {}
  for _, r in ipairs(C.Runs()) do
    local c = findIn(r.cust, key)
    if c then out[#out + 1] = { run = r, c = c } end
  end
  return out
end
C.CustomerRuns = customerRuns

-- Incoming money from a player. The open run's price is settled first, then older open debts (oldest first); anything
-- left over counts as paid above the price on the open run (or the newest run they were in). Returns the parts.
function C.Incoming(name, amount, kind, realm)
  amount = int(amount, 1, C.MAX_COPPER * 10, nil)
  if not amount then return nil, "no amount" end
  local display, key = C.NameKey(name, realm)
  if not key then return nil, "unknown player" end
  kind = kind or "trade"
  local open = C.Open()
  local list = customerRuns(key)
  -- crew of the current run who were once a customer: old debts first, the rest is crew money
  local crewRun, crew = crewOf(key)
  if #list == 0 and not crew then return nil, "not on any list" end
  local parts, left = {}, amount
  local function give(run, c, amt)
    if amt <= 0 then return end
    c.paid = (c.paid or 0) + amt
    addPay(run, c.name, amt, kind)
    parts[#parts + 1] = { run = run, c = c, amt = amt }
    left = left - amt
  end
  local openEntry
  for _, e in ipairs(list) do if e.run == open then openEntry = e end end
  if openEntry then give(open, openEntry.c, math.min(left, C.Left(openEntry.c))) end
  for _, e in ipairs(list) do
    if left <= 0 then break end
    if e.run ~= open then give(e.run, e.c, math.min(left, C.Left(e.c))) end
  end
  -- above the price only counts on the open run (a tip, or a price raised by word of mouth) or when typed by hand;
  -- money from an old customer with nothing open is some other deal and is not booked
  if left > 0 then
    if not openEntry and crew then
      crew.into = (crew.into or 0) + left
      addPay(crewRun, crew.name, left, "crew")
      parts[#parts + 1] = { run = crewRun, crew = crew, amt = left }
      left = 0
    else
      local e = openEntry or (kind == "manual" and list[#list]) or nil
      if e then give(e.run, e.c, left) end
    end
  end
  if #parts == 0 then return nil, "nothing is open for " .. display end
  changed("pay")
  return parts, nil, left
end

-- Outgoing money to a player: a crew payout in the open run, else a refund to a customer (open run first, then the
-- newest run where they paid above the price, then the newest run they were in).
function C.Outgoing(name, amount, realm)
  amount = int(amount, 1, C.MAX_COPPER * 10, nil)
  if not amount then return nil, "no amount" end
  local display, key = C.NameKey(name, realm)
  if not key then return nil, "unknown player" end
  local open = C.Open()
  local crewRun, crew = crewOf(key)
  if crew then
    crew.out = (crew.out or 0) + amount
    addPay(crewRun, crew.name, -amount, "payout")
    changed("pay")
    return { { run = crewRun, crew = crew, amt = -amount } }
  end
  local list = customerRuns(key)
  if #list == 0 then return nil, "not on any list" end
  local pick
  for _, e in ipairs(list) do if e.run == open then pick = e end end
  local ignored = 0
  if pick then
    -- giving back what they paid: first what was above the price, then the price itself is lowered by the rest, so a
    -- full refund leaves nothing open; more than they ever paid is some other deal
    local paid = math.max(0, C.Net(pick.c))
    if amount > paid then ignored, amount = amount - paid, paid end
    if amount <= 0 then return nil, "nothing to refund to " .. display end
    local fromPrice = amount - math.min(amount, C.Over(pick.c))
    if fromPrice > 0 then pick.c.forgiven = (pick.c.forgiven or 0) + fromPrice end
  else
    -- outside the open run only money they paid above the price can be a refund; the rest is some other deal
    for i = #list, 1, -1 do if C.Over(list[i].c) > 0 then pick = list[i]; break end end
    if not pick then return nil, "nothing to refund to " .. display end
    local over = C.Over(pick.c)
    if amount > over then ignored, amount = amount - over, over end
  end
  pick.c.refund = (pick.c.refund or 0) + amount
  addPay(pick.run, pick.c.name, -amount, "refund")
  changed("pay")
  return { { run = pick.run, c = pick.c, amt = -amount } }, nil, ignored
end

-- Waives what a player still owes, in every run of this character. Returns the amount waived.
function C.Forgive(name)
  local _, key = C.NameKey(name)
  if not key then return nil, "no name given" end
  local list = customerRuns(key)
  if #list == 0 then
    -- a unique start of a name in the open run
    local open = C.Open()
    local c = open and C.Match(open.cust, name)
    if c then key = c.key; list = customerRuns(key) end
  end
  if #list == 0 then return nil, name .. " is not on any list" end
  local total = 0
  for _, e in ipairs(list) do
    local l = C.Left(e.c)
    if l > 0 then e.c.forgiven = (e.c.forgiven or 0) + l; total = total + l; touch(e.run) end
  end
  changed("pay")
  return total, list[1].c.name
end

-- A manual entry for money that came by mail or another way. Negative amounts correct a mistake (counted as refund).
function C.ManualPaid(name, amount)
  local open = C.Open()
  local target = name
  if open then
    local c = C.Match(open.cust, name)
    if c then target = c.name end
  end
  if amount < 0 then return C.Correct(target, -amount) end
  return C.Incoming(target, amount, "manual")
end

-- A typed negative amount takes back a payment booked by mistake: the open run first, then the newest runs. It lowers
-- what was paid (never below zero) and is never a crew payout or a refund.
function C.Correct(name, amount)
  amount = int(amount, 1, C.MAX_COPPER * 10, nil)
  if not amount then return nil, "no amount" end
  local display, key = C.NameKey(name)
  if not key then return nil, "unknown player" end
  local list = customerRuns(key)
  if #list == 0 then return nil, display .. " is not on any list" end
  local open = C.Open()
  local order = {}
  for _, e in ipairs(list) do if e.run == open then order[1] = e end end
  for i = #list, 1, -1 do if list[i].run ~= open then order[#order + 1] = list[i] end end
  local parts, left = {}, amount
  for _, e in ipairs(order) do
    if left <= 0 then break end
    local x = math.min(left, math.max(0, C.Net(e.c)))
    if x > 0 then
      e.c.paid = (e.c.paid or 0) - x
      addPay(e.run, e.c.name, -x, "manual")
      parts[#parts + 1] = { run = e.run, c = e.c, amt = -x, fix = true }
      left = left - x
    end
  end
  if #parts == 0 then return nil, "nothing was booked from " .. display .. " to take back" end
  changed("pay")
  return parts, nil, left
end

-- What is open, over all runs of this character (or every character with all=true), oldest first.
function C.Owed(all)
  local out, total = {}, 0
  local chars = {}
  if all and db then for ck, ch in pairs(db.chars) do chars[#chars + 1] = { key = ck, runs = ch.runs } end
  else chars[1] = { key = me, runs = C.Runs() } end
  for _, ch in ipairs(chars) do
    for _, r in ipairs(ch.runs or {}) do
      for _, c in ipairs(r.cust) do
        local l = C.Left(c)
        if l > 0 then
          out[#out + 1] = { name = c.name, key = c.key, amt = l, label = r.label, t = r.start, open = not r.stop, char = ch.key }
          total = total + l
        end
      end
    end
  end
  table.sort(out, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.key < b.key end)
  return out, total
end

-- Money a player still owes you from closed runs (not the open one).
function C.OldDebt(key)
  local total, first = 0, nil
  for _, e in ipairs(customerRuns(key)) do
    if e.run.stop then
      local l = C.Left(e.c)
      if l > 0 then total = total + l; first = first or e end
    end
  end
  return total, first
end

-- Statistics per service over closed runs.
function C.Stats()
  local by, order = {}, {}
  for _, r in ipairs(C.Runs()) do
    if r.stop then
      local k = r.label:lower()
      local s = by[k]
      if not s then s = { label = r.label, runs = 0, cust = 0, got = 0, secs = 0, open = 0 }; by[k] = s; order[#order + 1] = s end
      s.runs = s.runs + 1
      s.cust = s.cust + #r.cust
      s.got = s.got + C.Collected(r)
      s.secs = s.secs + math.max(0, r.stop - r.start)
      s.open = s.open + C.OpenTotal(r)
    end
  end
  for _, s in ipairs(order) do
    if s.runs >= 3 and s.secs >= 60 then
      s.perHour = math.floor(s.got * 3600 / s.secs)
      s.perRun = math.floor(s.got / s.runs)
    end
  end
  table.sort(order, function(a, b) return a.runs > b.runs or (a.runs == b.runs and a.label < b.label) end)
  return order
end

function C.StatLine(s)
  local base = s.label .. ": " .. plural(s.runs, "run") .. ", " .. plural(s.cust, "customer") .. ", " .. C.Money(s.got) .. " collected"
  if s.open > 0 then base = base .. ", " .. C.Money(s.open) .. " still open" end
  if s.perHour then return base .. " (about " .. C.Money(s.perRun) .. " a run, " .. C.Money(s.perHour) .. " an hour)" end
  return base .. " (not enough runs yet for an average)"
end

-- How long ago, in words.
function C.Ago(t)
  local d = math.max(0, now() - (t or 0))
  if d < 90 then return "just now" end
  if d < 3600 then return math.floor(d / 60 + 0.5) .. " min ago" end
  if d < 86400 then local h = math.floor(d / 3600 + 0.5); return plural(h, "hour") .. " ago" end
  local days = math.floor(d / 86400 + 0.5)
  return plural(days, "day") .. " ago"
end

-- Messages ------------------------------------------------------------------------------------------------------------------
local function queueLine(msg)
  if C.Paused() then return end
  session.queue[#session.queue + 1] = msg
  C.Flush()
end
C.QueueLine = queueLine

function C.Flush()
  if C.Paused() then session.queue = {}; return 0 end
  if #session.queue == 0 or inCombat() then return 0 end
  local n = #session.queue
  for _, m in ipairs(session.queue) do say(m) end
  session.queue = {}
  return n
end

function C.PayNote(parts)
  local out = {}
  for _, p in ipairs(parts or {}) do
    if p.crew then
      local split = C.Split(p.run)
      local row
      for _, r in ipairs(split and split.rows or {}) do if r.key == p.crew.key then row = r end end
      if p.amt < 0 then
        local rest_ = row and row.owe or 0
        out[#out + 1] = "you paid " .. p.crew.name .. " " .. C.Money(-p.amt) .. " (crew share; "
          .. (rest_ > 0 and (C.Money(rest_) .. " still due)") or (rest_ < 0 and (C.Money(-rest_) .. " more than the share so far)") or "settled)"))
      else
        out[#out + 1] = p.crew.name .. " handed you " .. C.Money(p.amt) .. " (crew, " .. p.run.label .. ")"
      end
    elseif p.fix then
      local l = C.Left(p.c)
      out[#out + 1] = "corrected: " .. C.Money(-p.amt) .. " less paid by " .. p.c.name .. " for " .. p.run.label .. ": "
        .. (l > 0 and (C.Money(l) .. " still open") or ("paid " .. C.Money(C.Net(p.c))))
    elseif p.amt < 0 then
      out[#out + 1] = "you gave " .. p.c.name .. " " .. C.Money(-p.amt) .. " back (refund, " .. p.run.label .. ")"
    else
      local l, o = C.Left(p.c), C.Over(p.c)
      local tail
      if l > 0 then tail = C.Money(l) .. " still open"
      elseif o > 0 then tail = C.Money(o) .. " above the price"
      else tail = "paid in full" end
      out[#out + 1] = p.c.name .. " paid " .. C.Money(p.amt) .. " for " .. p.run.label .. (p.run.stop and (" (" .. C.Ago(p.run.start) .. ")") or "") .. ": " .. tail
    end
  end
  return out
end

-- Trades ---------------------------------------------------------------------------------------------------------------------
-- What was on the table when someone pressed Trade is what gets traded: the game takes every accept back when money or
-- items change, so the frozen offer stays valid until an update without any accept arrives. The payment is written only
-- when the game reports the trade complete; a cancelled or failed trade writes nothing.
local trade = { snap = nil, accepted = nil, stale = false, closed = false }
C.trade = trade

local function tradeMoney(f)
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f)
  if not ok then return nil end
  v = num(v)
  if not v or v < 0 then return nil end
  return math.floor(v)
end

function C.TradeSnapshot()
  local n, r = call(rawget(_G, "UnitName"), "NPC")
  local display, key
  if not isSecret(n) and not isSecret(r) and not placeholder(n) then display, key = C.NameKey(n, r) end
  if not key and trade.snap then display, key = trade.snap.name, trade.snap.key end
  local gave, got = tradeMoney(rawget(_G, "GetPlayerTradeMoney")), tradeMoney(rawget(_G, "GetTargetTradeMoney"))
  trade.snap = { name = display, key = key, gave = gave or 0, got = got or 0, unreadable = (gave == nil or got == nil) }
  return trade.snap
end

function C.TradeChanged()
  if trade.closed then return end
  C.TradeSnapshot()
end

function C.TradeAccept(mine_, theirs)
  local m = not isSecret(mine_) and mine_ == 1
  local t = not isSecret(theirs) and theirs == 1
  if not (m or t) then trade.stale = true; return end
  if trade.accepted and not trade.stale then return end
  C.TradeSnapshot()
  trade.accepted, trade.stale = trade.snap, false
end

function C.TradeReset()
  trade.snap, trade.accepted, trade.stale, trade.closed = nil, nil, false, false
end

-- The trade went through: book it. Returns the parts written (or nil and a reason).
function C.TradeComplete()
  local e = trade.accepted or trade.snap
  C.TradeReset()
  if not e then return nil, "no trade" end
  if not mine then return nil, "not ready" end
  if not e.key then
    if C.Open() then queueLine("a trade went through, but the other player's name could not be read; add it with /cb paid <name> <amount> if it was a payment.") end
    return nil, "no name"
  end
  local related = #customerRuns(e.key) > 0 or crewOf(e.key) ~= nil
  if not related then return nil, "not a customer" end
  if e.unreadable then
    queueLine("a trade with " .. e.name .. " went through, but the gold in it could not be read; add it with /cb paid " .. e.name .. " <amount>.")
    return nil, "unreadable"
  end
  local net = e.got - e.gave
  if net == 0 then return nil, "no money" end
  local parts, err, ignored
  if net > 0 then parts, err, ignored = C.Incoming(e.name, net, "trade") else parts, err, ignored = C.Outgoing(e.name, -net) end
  if parts and db.opts.notes then
    for _, line in ipairs(C.PayNote(parts)) do queueLine(line .. ".") end
    if ignored and ignored > 0 then queueLine(C.Money(ignored) .. " of that trade was not counted: nothing else was open with " .. e.name .. ".") end
  end
  return parts, err
end

-- True when a UI_INFO_MESSAGE says the trade is complete: by the message id name, or by the localized text (checked
-- even when an id exists, in case the client names the id differently).
function C.IsTradeComplete(a, b)
  if not isSecret(a) and type(a) == "number" then
    local id = call(rawget(_G, "GetGameMessageInfo"), a)
    if not isSecret(id) and id == "ERR_TRADE_COMPLETE" then return true end
  end
  local text = ERR_TRADE_COMPLETE
  if type(text) ~= "string" then text = "Trade complete." end
  return (not isSecret(a) and a == text) or (not isSecret(b) and b == text)
end

-- Group roster ----------------------------------------------------------------------------------------------------------------
-- Names of everyone in your group except you. ok is false when any member could not be read: then nothing is judged.
function C.Roster()
  local out, ok = {}, true
  local n = num(call(rawget(_G, "GetNumGroupMembers")))
  if not n then return out, false, false end
  if n <= 0 then return out, true, false end
  local raid = IsInRaid ~= nil and call(IsInRaid) == true
  local tokens = {}
  if raid then for i = 1, n do tokens[#tokens + 1] = "raid" .. i end
  else for i = 1, math.min(4, n - 1) do tokens[#tokens + 1] = "party" .. i end end
  for _, u in ipairs(tokens) do
    local exists = call(rawget(_G, "UnitExists"), u)
    if exists == true then
      local display, key = unitName(u)
      if not key then ok = false
      elseif key ~= me then out[key] = display end
    elseif not raid then
      ok = false   -- a party slot that should be there is not loaded yet
    end
  end
  return out, ok, true
end

function C.ScheduleRoster(delay)
  session.rosterToken = session.rosterToken + 1
  local tok = session.rosterToken
  after(delay or 1, function() if tok == session.rosterToken then C.CheckRoster() end end)
end

-- Marks customers present or gone, says once when someone leaves with money open, and names old debts of players who
-- join. Missing is not gone: a name has to be missing for LEFT_GRACE seconds first.
function C.CheckRoster()
  if not mine then return end
  local roster, ok, grouped = C.Roster()
  if not ok then
    -- a failed read never judges anyone; try a few more times, then wait for the next roster event
    session.retries = (session.retries or 0) + 1
    if session.retries <= 5 then C.ScheduleRoster(3) end
    return
  end
  session.retries = 0
  local t = clockNow()
  local first = session.roster == nil
  local prev = session.roster or {}
  session.roster = roster
  local run = C.Open()
  local pending = false
  if run and not grouped then
    -- you left the group (or it ended): nobody "left" you; presence is simply unknown until you group again
    for _, c in ipairs(run.cust) do c.missing = nil end
  elseif run then
    for _, c in ipairs(run.cust) do
      if roster[c.key] then
        c.missing = nil
        c.joined = true
        if c.left then c.left = nil; changed("cust") end
      elseif not c.left and c.joined then   -- added by name and never in the group yet: nobody left
        if not c.missing then c.missing = t; pending = true
        elseif t - c.missing >= C.LEFT_GRACE then
          c.left = now()
          changed("cust")
          local l = C.Left(c)
          if l > 0 and db.opts.alerts and not quiet() and not session.said["left:" .. run.id .. c.key] then
            session.said["left:" .. run.id .. c.key] = true
            queueLine(c.name .. " left the group with " .. C.Money(l) .. " still open for " .. run.label .. ".")
          end
        else pending = true end
      end
    end
  end
  if not first and db.opts.alerts then
    for key, display in pairs(roster) do
      if not prev[key] and not session.said["debt:" .. key] then
        local owed, e = C.OldDebt(key)
        if owed > 0 then
          session.said["debt:" .. key] = true
          if not quiet() then queueLine(display .. " has " .. C.Money(owed) .. " open from " .. e.run.label .. " (" .. C.Ago(e.run.start) .. ").") end
        end
      end
    end
  end
  if pending then C.ScheduleRoster(C.LEFT_GRACE + 1) end
end

-- Chat: only from a button you press or a command you type -------------------------------------------------------------------
function C.Send(msg, kind, target)
  msg = str(msg)
  if not msg then return false end
  msg = C.Cut(msg, C.MAX_SEND)
  if msg:sub(-1) == "|" and msg:sub(-2) ~= "||" then msg = msg:sub(1, -2) end   -- never end on half an escape
  local CI = C_ChatInfo
  if CI and CI.InChatMessagingLockdown and call(CI.InChatMessagingLockdown) == true then
    say("chat is locked right now (an encounter or a match is running); nothing was sent.")
    return false
  end
  if kind == "GROUP" then
    local inst = LE_PARTY_CATEGORY_INSTANCE or 2
    if IsInGroup and call(IsInGroup, inst) == true then kind = "INSTANCE_CHAT"
    elseif IsInRaid and call(IsInRaid) == true then kind = "RAID"
    elseif IsInGroup and call(IsInGroup) == true then kind = "PARTY"
    else say("you are not in a group."); return false end
  end
  local send = (CI and CI.SendChatMessage) or rawget(_G, "SendChatMessage")
  if type(send) ~= "function" then say("this client cannot send chat from addons."); return false end
  local ok = pcall(send, msg, kind, nil, target)
  if not ok then say("the message could not be sent.") end
  return ok
end

function C.ReminderText(run, c)
  local label = C.Escape(run.label)
  local paid = C.Net(c)
  local l = C.Left(c)
  if l <= 0 then return nil end
  if paid <= 0 then
    return "Friendly reminder for " .. label .. ": " .. C.Money(C.Due(c)) .. " as agreed, nothing received yet. Trade me when it suits you. Thanks!"
  end
  return "Friendly reminder for " .. label .. ": " .. C.Money(C.Due(c)) .. " as agreed, " .. C.Money(paid) .. " received, "
    .. C.Money(l) .. " still open. Thanks!"
end

function C.Remind(name)
  local run = C.Open()
  local c, err
  if run then c, err = C.Match(run.cust, name) end
  if c and C.Left(c) <= 0 then
    -- paid up in this run, but an older run may still be open
    local owed, e = C.OldDebt(c.key)
    if owed > 0 then run, c = e.run, e.c end
  end
  if not c then
    -- an older debt
    local _, key = C.NameKey(name)
    local owed, e = 0, nil
    if key then owed, e = C.OldDebt(key) end
    if owed > 0 then run, c = e.run, e.c else return false, err or (tostring(name) .. " owes nothing") end
  end
  local text = C.ReminderText(run, c)
  if not text then return false, c.name .. " owes nothing" end
  return C.Send(text, "WHISPER", c.name)
end

function C.PriceText(run)
  run = run or C.Open()
  if not run then return nil end
  local p = run.price or 0
  local same = true
  for _, c in ipairs(run.cust) do if c.price ~= p then same = false end end
  local label = C.Escape(run.label)
  if p > 0 and same then return label .. ": " .. C.Money(p) .. " per person, trade me when you are ready. Thanks!" end
  return label .. ": price as agreed with each of you, trade me when you are ready. Thanks!"
end

-- Slash command ---------------------------------------------------------------------------------------------------------------
C.HELP = {
  "/cb  window   ·   /cb start <service> [price]   ·   /cb end",
  "/cb add [name] [price]  (no name: your target)   ·   /cb group [price]  everyone in your group   ·   /cb remove <name>",
  "/cb price <name> <amount>  ·   /cb setprice <service> <amount|clear>  default prices   ·   /cb prices",
  "/cb paid <name> <amount>  money by mail or a mistake (negative corrects)   ·   /cb forgive <name>",
  "/cb remind <name>  whispers what is open   ·   /cb post  your price line to the group (you press it)",
  "/cb crew add <name> [share]   ·   /cb crew remove <name>   ·   /cb myshare <n>   ·   /cb split",
  "/cb list   ·   /cb owed [all]   ·   /cb history   ·   /cb stats",
  "/cb alerts on|off  left-with-money and old-debt lines   ·   /cb notes on|off  payment lines",
  "/cb off  pauses on this character (trades are still booked quietly)   ·   /cb on",
  "Trades with customers count by themselves; nothing is traded, invited or sent without your click.",
}

local function report(ok, err, okText)
  if ok then if okText then say(okText) end else say(err or "that did not work.") end
end

-- "<name> <price>" or "<price>" or "<name>".
local function nameAndPrice(arg)
  arg = trim(arg)
  if arg == "" then return nil, nil end
  local a, b = arg:match("^(%S+)%s+(.+)$")
  if a then
    local p = C.ParseMoney(b, false, true)
    if p then return a, p end
    return arg, nil, "price not understood: " .. b
  end
  local p = C.ParseMoney(arg, false, true)
  if p and arg:match("^[%d%.,]") then return nil, p end
  return arg, nil
end
C.NameAndPrice = nameAndPrice

function C.ListLines(run)
  run = run or C.Open()
  if not run then return { "No run is open. /cb start <service> [price]" } end
  local out = { C.Summary(run) }
  for _, c in ipairs(run.cust) do
    local l, o = C.Left(c), C.Over(c)
    local state = l > 0 and (C.Money(l) .. " open") or (o > 0 and (C.Money(o) .. " above the price") or "paid")
    if (c.forgiven or 0) > 0 then state = state .. ", " .. C.Money(c.forgiven) .. " forgiven" end
    out[#out + 1] = "  " .. c.name .. ": " .. C.Money(c.price) .. ", paid " .. C.Money(C.Net(c)) .. " - " .. state .. (c.left and " (left the group)" or "")
  end
  if #run.cust == 0 then out[#out + 1] = "  no customers yet (/cb add, /cb group)" end
  return out
end

function C.SplitLines(run)
  local s = C.Split(run)
  if not s then return { "No run is open or recently ended." } end
  if #s.rows == 0 then return { "No crew in this run; everything collected (" .. C.Money(s.pot) .. ") is yours." } end
  local out = { "Split of " .. C.Money(s.pot) .. " collected in " .. s.run.label .. (s.run.stop and " (ended)" or "") .. ", " .. s.total .. (s.total == 1 and " share:" or " shares:") }
  for _, r in ipairs(s.rows) do
    local tail = r.owe > 0 and ("pay " .. C.Money(r.owe)) or (r.owe < 0 and (C.Money(-r.owe) .. " more than the share already") or "settled")
    out[#out + 1] = "  " .. r.name .. " (" .. r.share .. "): " .. C.Money(r.due) .. ", " .. tail
  end
  out[#out + 1] = "  you: " .. C.Money(s.mine)
  return out
end

function C.Slash(msg)
  if not mine then say("not ready yet."); return end
  local raw = trim(msg or "")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" then
    if C.ToggleWindow then C.ToggleWindow() else for _, l in ipairs(C.ListLines()) do say(l) end end
  elseif cmd == "help" then for _, l in ipairs(C.HELP) do say(l) end
  elseif cmd == "off" or cmd == "pause" then chardb.paused = true; session.queue = {}; say("paused on this character; trades are still booked quietly. /cb on to resume.")
  elseif cmd == "on" or cmd == "resume" then chardb.paused = nil; say("resumed.")
  elseif cmd == "start" then
    local label, price = arg, nil
    local l2, p2 = arg:match("^(.-)%s+(%S+)$")
    if l2 and l2 ~= "" and C.ParseMoney(p2, false, true) then label, price = l2, C.ParseMoney(p2, false, true) end
    local run, err = C.Start(label, price)
    report(run, err, run and ("run open: " .. run.label .. (run.price > 0 and (", " .. C.Money(run.price) .. " each") or "") .. ". Add customers with /cb add or /cb group."))
  elseif cmd == "end" or cmd == "stop" then
    local run, err = C.End()
    report(run, err, run and ("closed. " .. C.Summary(run)))
  elseif cmd == "add" then
    local name, price, perr = nameAndPrice(arg)
    if perr then say(perr) return end
    local c, err
    if name then c, err = C.Add(name, price) else c, err = C.AddUnit("target", price) end
    report(c, err, c and (c.name .. ": " .. C.Money(c.price) .. (err and (" (" .. err .. ")") or "")))
  elseif cmd == "group" or cmd == "party" then
    local run = C.Open()
    if not run then say("open a run first (/cb start <service> [price])."); return end
    local p = arg ~= "" and C.ParseMoney(arg, false, true) or nil
    if arg ~= "" and not p then say("price not understood: " .. arg); return end
    local roster, ok = C.Roster()
    if not ok then say("some names in your group cannot be read yet; try again in a moment."); return end
    local n = 0
    for key, display in pairs(roster) do
      if not findIn(run.cust, key) and not findIn(run.crew, key) then
        if C.Add(display, p) then n = n + 1 end
      end
    end
    say(n > 0 and ("added " .. plural(n, "customer") .. ".") or "nobody new to add.")
  elseif cmd == "remove" then
    local c, err = C.Remove(arg)
    report(c, err, c and (c.name .. " removed."))
  elseif cmd == "price" then
    local name, price, perr = nameAndPrice(arg)
    if not name or not price then say(perr or "use /cb price <name> <amount>"); return end
    local c, err = C.SetCustomerPrice(name, price)
    report(c, err, c and (c.name .. " now " .. C.Money(c.price) .. "."))
  elseif cmd == "setprice" then
    local label, p = arg:match("^(.-)%s+(%S+)$")
    if not label or label == "" then say("use /cb setprice <service> <amount|clear>"); return end
    local price = nil
    if p:lower() ~= "clear" then
      price = C.ParseMoney(p)
      if not price then say("price not understood: " .. p); return end
    end
    report(C.SetDefaultPrice(label, price), nil, price and (C.CleanLabel(label) .. " costs " .. C.Money(price) .. " by default.") or "price removed.")
  elseif cmd == "prices" then
    local n = 0
    for _, p in pairs(db.prices) do say(p.label .. ": " .. C.Money(p.price)); n = n + 1 end
    if n == 0 then say("no default prices yet (/cb setprice <service> <amount>).") end
  elseif cmd == "paid" then
    local name, rest_ = arg:match("^(%S+)%s+(.+)$")
    local amount = rest_ and C.ParseMoney(rest_, true)
    if not name or not amount then say("use /cb paid <name> <amount>, for example /cb paid Ann 7g50s"); return end
    local parts, err = C.ManualPaid(name, amount)
    if parts then for _, l in ipairs(C.PayNote(parts)) do say(l .. ".") end else say(err or "not booked.") end
  elseif cmd == "forgive" then
    local total, who = C.Forgive(arg)
    if total then say(total > 0 and (who .. ": " .. C.Money(total) .. " forgiven.") or (who .. " owed nothing.")) else say(who or "not found.") end
  elseif cmd == "remind" then
    local ok, err = C.Remind(arg)
    if not ok and err then say(err) end
  elseif cmd == "post" then
    local text = C.PriceText()
    if not text then say("no run is open."); return end
    C.Send(text, "GROUP")
  elseif cmd == "crew" then
    local sub, rest2 = arg:match("^(%S*)%s*(.-)$")
    sub = (sub or ""):lower()
    if sub == "add" then
      local name, share = rest2:match("^(%S+)%s*(%S*)$")
      local c, err = C.CrewAdd(name or "", share ~= "" and tonumber(share) or nil)
      report(c, err, c and ("crew: " .. c.name .. " (" .. c.share .. " share)."))
    elseif sub == "remove" then
      local c, err = C.CrewRemove(rest2)
      report(c, err, c and (c.name .. " is no longer in the crew."))
    else for _, l in ipairs(C.SplitLines()) do say(l) end end
  elseif cmd == "myshare" then
    local run = C.Open()
    local v = tonumber(arg)
    if not run then say("no run is open."); return end
    if not v or v < 0 or v > 10 then say("use /cb myshare <0-10>"); return end
    v = math.floor(v * 100 + 0.5) / 100
    run.selfShare = v
    changed("crew")
    say("your share: " .. v .. ".")
  elseif cmd == "split" then for _, l in ipairs(C.SplitLines()) do say(l) end
  elseif cmd == "list" then for _, l in ipairs(C.ListLines()) do say(l) end
  elseif cmd == "owed" then
    local all = arg:lower() == "all"
    local list, total = C.Owed(all)
    if #list == 0 then say("nobody owes you anything.") return end
    say(plural(#list, "open balance") .. ", " .. C.Money(total) .. " in total:")
    for i, o in ipairs(list) do
      if i > 15 then say("  +" .. (#list - 15) .. " more") break end
      say("  " .. o.name .. ": " .. C.Money(o.amt) .. " for " .. o.label .. " (" .. C.Ago(o.t) .. (all and o.char ~= C.charKey and (", on " .. o.char) or "") .. ")")
    end
  elseif cmd == "history" then
    local runs = C.Runs()
    if #runs == 0 then say("no runs yet.") return end
    for i = #runs, math.max(1, #runs - 9), -1 do say(C.Ago(runs[i].start) .. "  " .. C.Summary(runs[i]) .. (runs[i].stop and "" or " (open)")) end
  elseif cmd == "stats" then
    local st = C.Stats()
    if #st == 0 then say("no finished runs yet.") return end
    for _, s in ipairs(st) do say(C.StatLine(s)) end
  elseif cmd == "alerts" or cmd == "notes" then
    if arg ~= "on" and arg ~= "off" then say("use /cb " .. cmd .. " on|off"); return end
    db.opts[cmd] = arg == "on"
    say(cmd .. " " .. arg .. ".")
  else
    for _, l in ipairs(C.HELP) do say(l) end
  end
end

-- /cb is claimed only at login and only if no other addon uses it; /carrybook always.
function C.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "CARRYBOOK" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function C.RegisterSlash(claim)
  SLASH_CARRYBOOK1 = "/carrybook"
  if claim and SLASH_CARRYBOOK2 == nil and not C.SlashTaken("/cb") then SLASH_CARRYBOOK2 = "/cb" end
  SlashCmdList.CARRYBOOK = C.Slash
end

-- Start-up ----------------------------------------------------------------------------------------------------------------------
function C.Init()
  CarrybookDB = C.Sanitize(CarrybookDB)
  db = CarrybookDB
  if type(CarrybookCharDB) ~= "table" then CarrybookCharDB = {} end
  local paused = CarrybookCharDB.paused == true
  CarrybookCharDB = { paused = paused or nil }
  chardb = CarrybookCharDB
  C.db, C.chardb = db, chardb
end

-- Needs the player's name, which is certain only from PLAYER_LOGIN on.
function C.Login()
  local display, key = unitName("player")
  if not key then return false end
  local realm = C.MyRealm()
  me = key
  local ck = display .. (realm and ("-" .. realm) or "")
  db.chars[ck] = db.chars[ck] or { runs = {}, seen = 0 }
  mine = db.chars[ck]
  mine.seen = now()
  C.me, C.mine, C.charKey = me, mine, ck
  -- an open run nobody touched for half a day was forgotten: close it at its last activity
  local open = C.Open()
  if open and now() - (open.last or open.start) > C.STALE_OPEN then open.stop = open.last or open.start end
  return true
end

local f = CreateFrame("Frame")
C.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "TRADE_SHOW",
  "TRADE_CLOSED", "TRADE_ACCEPT_UPDATE", "TRADE_MONEY_CHANGED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED",
  "UI_INFO_MESSAGE", "GROUP_ROSTER_UPDATE", "GROUP_LEFT" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function C.OnEvent(_, event, a, b)
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true end
  if event == "ADDON_LOADED" then
    if isSecret(a) or a ~= "Carrybook" then return end
    C.Init()
    C.RegisterSlash(false)
    if C.InitUI then C.InitUI() end
    return
  end
  if not db then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown ~= nil and call(InCombatLockdown) == true
    session.quietUntil = clockNow() + C.QUIET
    C.RegisterSlash(true)
    if not C.Login() then after(2, function() if not me then C.Login() end end) end
    C.ScheduleRoster(C.QUIET)   -- a silent first read of the group
    return
  end
  if not me then return end
  if event == "PLAYER_REGEN_DISABLED" then
    if C.OnCombat then C.OnCombat(true) end
  elseif event == "PLAYER_REGEN_ENABLED" then
    session.combat = false
    C.Flush()
    if C.OnCombat then C.OnCombat(false) end
  elseif event == "TRADE_SHOW" then C.TradeReset(); C.TradeSnapshot()
  elseif event == "TRADE_CLOSED" then trade.closed = true
  elseif event == "TRADE_ACCEPT_UPDATE" then C.TradeAccept(a, b)
  elseif event == "TRADE_MONEY_CHANGED" or event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_TARGET_ITEM_CHANGED" then C.TradeChanged()
  elseif event == "UI_INFO_MESSAGE" then
    if C.IsTradeComplete(a, b) then C.TradeComplete() end
  elseif event == "GROUP_ROSTER_UPDATE" or event == "GROUP_LEFT" then
    C.ScheduleRoster(1)
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(C.OnEvent, ...)
  if not ok and C.debug then say("error: " .. tostring(err)) end
end)
