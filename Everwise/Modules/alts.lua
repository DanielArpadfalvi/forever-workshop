-- Alts (from Altwise and Hearthbook, with the Professions and Mail data). One grid of every character Everwise has
-- seen on this account: level, gold, rested XP (for the others an estimate since they logged out: it assumes they
-- rest where they stood), where the Hearthstone is bound and when it is ready, ready crafting cooldowns, expiring mail,
-- durability, free bag slots, when last played. At an innkeeper it says when you are already bound there.
-- /ew forget <character> asks before it forgets anything.
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, call, api, isSecret = EW.str, EW.num, EW.call, EW.api, EW.isSecret

local M = EW:RegisterModule({ id = "alts", name = "Alts", tab = "alts", order = 90, standalone = { "Altwise", "Hearthbook" } })
if not M then return end
M.HEARTH = 6948
M.CONFIRM = 60      -- seconds a forget question stays open
M.MAIL_SOON = 3 * 86400

local S = EW.S
local Wall = EW.Wall
local session = {}
M.session = session

local function display(key)
  local realm = EW.MyRealm()
  if realm and key:sub(-#realm - 1) == "-" .. realm then return (key:gsub("%-.*$", "")) end
  return key
end
M.Display = display

-- Hearthstone (Hearthbook) -------------------------------------------------------------------------------------------------
-- Seconds until the Hearthstone is ready: 0 = ready; nil when it cannot be read. A duration of 1.5 s or less is the
-- global cooldown, not the Hearthstone's.
function M.HearthCooldown()
  local f = api("C_Container", "GetItemCooldown") or api("C_Item", "GetItemCooldown")
  if not f then return nil end
  local start, dur = call(f, M.HEARTH)
  if type(start) == "table" and not isSecret(start) then start, dur = start.startTime, start.duration end
  start, dur = num(start), num(dur)
  if not start or not dur then return nil end
  if start <= 0 or dur <= 1.5 then return 0 end
  local now = num(call(GetTime))
  if not now then return nil end
  return math.max(0, start + dur - now)
end

function M.Update()
  local c = M.c
  if not c then return end
  local bind = str(call(api(nil, "GetBindLocation")))
  if bind then c.bind = EW.Cut(bind, 60) end
  local count = num(call(api("C_Item", "GetItemCount"), M.HEARTH))
  if count and count < 1 then c.hearthAt, c.noStone = nil, true
  else
    local cd = M.HearthCooldown()
    if cd then c.hearthAt, c.noStone = math.floor(Wall() + cd + 0.5), nil end
  end
  local zone = str(call(api(nil, "GetRealZoneText"))) or str(call(api(nil, "GetZoneText")))
  if zone then c.zone = EW.Cut(zone, 60) end
  EW:Changed("alts")
end

-- At an innkeeper, before you confirm: say so if you are already bound here.
function M.Binder(area)
  area = str(area)
  local bind = str(call(api(nil, "GetBindLocation")))
  if area and bind and area == bind then
    EW:Notify("alts", "bind", "You are already bound to " .. bind .. ".", "high")
    return true
  end
  return false
end

-- The grid -------------------------------------------------------------------------------------------------------------------
-- Rested XP of one character: pct, estimated (true unless read live for this character), or nil at the cap / unknown.
function M.RestedOf(key, c, now)
  local L = EW.modules.level
  if not L then return nil end
  if key == EW.key and L.enabled and L.Rested then
    local pct = L.Rested()
    if pct then return pct, false end
  end
  local r = c.m and c.m.level and c.m.level.rested
  if type(r) ~= "table" or r.cap then return nil end
  local _, pct = L.EstimateRested(r, now)
  if not pct then return nil end
  -- from a saved snapshot: an estimate, also on this character (live value unreadable or the level module off)
  return pct, true, r.resting
end

local function ago(sec)
  if sec < 120 then return "just now" end
  if sec < 3600 then return math.floor(sec / 60) .. " min ago" end
  if sec < 86400 then return math.floor(sec / 3600) .. "h ago" end
  return math.floor(sec / 86400) .. "d ago"
end
M.Ago = ago

-- One row of the grid: { key, name, level, cells = { text ... }, rested, seen }.
function M.Row(key, c, now)
  now = now or Wall()
  local me = key == EW.key
  local row = { key = key, name = display(key), level = c.level, me = me, cells = {} }
  local cells = row.cells
  local head = display(key) .. (c.level and (" " .. c.level) or "") .. (str(c.class) and (" " .. c.class:sub(1, 1) .. c.class:sub(2):lower()) or "")
  row.head = head
  if c.money then cells[#cells + 1] = EW.Money(c.money) end
  local pct, est, resting = M.RestedOf(key, c, now)
  row.rested = pct
  if pct then
    local seen = c.m and c.m.level and c.m.level.rested and c.m.level.rested.at
    if est then
      cells[#cells + 1] = string.format("rested ~%d%% (estimate since %s%s)", pct, seen and ago(now - seen) or "logout",
        resting and "" or ", not in an inn")
    else
      cells[#cells + 1] = string.format("rested %d%%", pct)
    end
  end
  local a = c.m and c.m.alts or {}
  if a.bind or a.hearthAt or a.noStone then
    local h = "hearth " .. (a.bind or "?")
    if a.noStone then h = h .. " (no stone)"
    elseif a.hearthAt then h = h .. (a.hearthAt <= now and ", ready" or (", ready in " .. EW.Span(a.hearthAt - now))) end
    cells[#cells + 1] = h
  end
  local P = EW.modules.prof
  if P and P.CharList then
    local ready, next = {}, nil
    for _, e in ipairs(P.CharList(c.m and c.m.prof and c.m.prof.cds, now)) do
      if e.ready then ready[#ready + 1] = e.recipe elseif not next then next = e end
    end
    if #ready > 0 then cells[#cells + 1] = "ready: " .. table.concat(ready, ", ")
    elseif next then cells[#cells + 1] = next.recipe .. " in " .. P.Left(next.at - now) end
  end
  local Mail = EW.modules.mail
  if Mail and Mail.MailSummary and c.m and c.m.mail and c.m.mail.checked then
    local s = Mail.MailSummary(c.m.mail, now)
    if s.first and s.first - now <= M.MAIL_SOON then cells[#cells + 1] = "mail expiring in " .. Mail.Span(s.first - now)
    elseif s.valuable > 0 then cells[#cells + 1] = "mail: " .. Mail.What(s) end
  end
  local g = c.m and c.m.gear
  if g and g.lowest and g.lowest < 50 then cells[#cells + 1] = "gear " .. g.lowest .. "%" end
  local b = c.m and c.m.bags
  if b and b.free and b.slots and b.slots > 0 then cells[#cells + 1] = string.format("bags %d/%d free", b.free, b.slots) end
  if not me and c.seen then cells[#cells + 1] = "seen " .. ago(now - c.seen) end
  return row
end

-- Every character: you first, then by level (highest first), then by name.
function M.Grid(now)
  now = now or Wall()
  local rows = {}
  for key, c in pairs(EW:Chars()) do rows[#rows + 1] = M.Row(key, c, now) end
  table.sort(rows, function(a, b)
    if a.me ~= b.me then return a.me end
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
    return a.key < b.key
  end)
  return rows
end

function M.RowText(r)
  if #r.cells == 0 then return r.head end
  return r.head .. ": " .. table.concat(r.cells, " | ")
end

function M.TotalMoney()
  local sum, n = 0, 0
  for _, c in pairs(EW:Chars()) do if c.money then sum = sum + c.money; n = n + 1 end end
  return sum, n
end

-- Forget (Altwise): the exact Name-Realm, or a name that fits one character; several ask; never yourself. -----------------
function M.Find(arg)
  local want = (arg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if want == "" then return nil, "which character? /ew forget <Name> or <Name-Realm>" end
  local found, matches = nil, {}
  for k in pairs(EW:Chars()) do
    if k:lower() == want then found = k end
    if k:lower():sub(1, #want + 1) == want .. "-" then matches[#matches + 1] = k end
  end
  if not found then
    if #matches > 1 then table.sort(matches); return nil, "more than one " .. arg .. ": " .. table.concat(matches, ", ") .. ". Type the full Name-Realm." end
    found = matches[1]
  end
  if not found then return nil, "no character called " .. arg .. "." end
  if found == EW.key then return nil, "that is the character you are playing; log in another one to forget it." end
  return found
end

function M.Ask(key)
  session.confirm = { key = key, untilT = EW.Now() + M.CONFIRM }
  EW:Changed("alts")
end

function M.Pending(key)
  local p = session.confirm
  if not p or EW.Now() > p.untilT then session.confirm = nil; return nil end
  if key and p.key ~= key then return nil end
  return p.key
end

function M.DoForget(key)
  session.confirm = nil
  local done = EW:ForgetChar(key)
  EW:Changed("alts")
  return done
end

function M.ForgetCommand(arg)
  arg = (arg or ""):match("^%s*(.-)%s*$")
  local name = arg:match("^(.-)%s+[Cc][Oo][Nn][Ff][Ii][Rr][Mm]$")
  local yes = name ~= nil
  if not name then name = arg end
  if arg:lower() == "confirm" then
    local k = M.Pending()
    if not k then EW:Say("nothing to confirm. /ew forget <character> first."); return end
    name, yes = k, true
  end
  local key, why = M.Find(name)
  if not key then EW:Say(why); return end
  if yes then
    if M.Pending(key) then
      EW:Say(M.DoForget(key) and ("forgot " .. key .. ".") or ("could not forget " .. key .. "."))
    else
      EW:Say("type /ew forget " .. name .. " first; the question stays open for " .. M.CONFIRM .. " seconds.")
    end
    return
  end
  M.Ask(key)
  EW:Say(string.format("forget %s and everything Everwise keeps for it (gold, cooldowns, mail, rested)? Type /ew forget %s confirm within %d seconds.",
    key, name, M.CONFIRM))
end

-- Saved data -------------------------------------------------------------------------------------------------------------------
function M:Sanitize(kind, old)
  if kind ~= "char" then return {} end
  old = old or {}
  return { bind = S.str(old.bind, 60), hearthAt = S.time(old.hearthAt), zone = S.str(old.zone, 60), noStone = old.noStone == true or nil }
end

function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  local function upd() EW:After("alts:update", 0.5, M.Update) end
  for _, e in ipairs({ "HEARTHSTONE_BOUND", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_COOLDOWN", "ZONE_CHANGED_NEW_AREA" }) do EW:On(e, M, upd) end
  EW:On("PLAYER_LOGOUT", M, function() M.Update() end)
  EW:On("CONFIRM_BINDER", M, function(_, _, area) M.Binder(area) end)
end

function M:OnEnable() M.Update() end

-- Summary, window, slash -------------------------------------------------------------------------------------------------------
function M:Summary()
  local grid = M.Grid()
  if #grid < 2 then return nil end
  local sum = M.TotalMoney()
  local full = {}
  for _, r in ipairs(grid) do if not r.me and r.rested and r.rested >= 100 then full[#full + 1] = r.name end end
  local out = { string.format("%d characters, %s in all.", #grid, EW.Money(sum)) }
  if #full > 0 then out[#out + 1] = "Rested full: " .. table.concat(full, ", ") .. "." end
  return out
end

function M:Render(v)
  local grid = M.Grid()
  local sum = M.TotalMoney()
  v:Line(string.format("%s, %s in all", EW.Plural(#grid, "character"), EW.Money(sum)))
  local pending = M.Pending()
  for _, r in ipairs(grid) do
    local buttons
    if not r.me then
      if pending == r.key then
        v:Line(M.RowText(r))
        v:Line("   Forget " .. r.key .. " and everything Everwise keeps for it?",
          { { "Yes", function() M.DoForget(r.key) end }, { "No", function() session.confirm = nil; EW:Changed("alts") end } })
      else
        buttons = { { "Forget", function() M.Ask(r.key) end } }
        v:Line(M.RowText(r), buttons)
      end
    else
      v:Line(M.RowText(r))
    end
  end
  v:Muted("Rested XP of the others is an estimate since they logged out (~): it assumes they rest where they stood.")
end

M.HELP = { "/ew alts - all your characters   /ew forget <character> - forget one (asks first)" }

function M:Slash(input)
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" or cmd == "list" then
    local grid = M.Grid()
    EW:Say(string.format("%s, %s in all:", EW.Plural(#grid, "character"), EW.Money((M.TotalMoney()))))
    for _, r in ipairs(grid) do EW:Say("   " .. M.RowText(r)) end
  elseif cmd == "forget" then M.ForgetCommand(arg)
  else for _, l in ipairs(M.HELP) do EW:Say(l) end end
end

M.commands = { forget = function(_, arg) M.ForgetCommand(arg) end }
