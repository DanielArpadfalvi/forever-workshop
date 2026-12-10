-- Rollbook live roll panel: one small card per item being rolled on, filled from the game's own roll messages.
-- Read-only: it never rolls for you, never posts anything, never reads combat values. The patterns are built from the
-- client's own LOOT_ROLL_* format strings, so any client language works. Anything hidden or not understood shows as "?".
-- It does not touch what Rollbook records: recording stays in Rollbook.lua on its own event frame.
local R = Rollbook
local L = {}
R.Live = L
L.LINGER = 6          -- seconds a finished card stays up to show the result
L.GRACE = 5           -- seconds after the countdown before a card with no result line gives up ("Winner: ?")
L.SELF_SLACK = 2      -- seconds after your own roll window closed before a missing line about you counts as "lines off"
L.TICK = 0.25
L.MAX_CARDS = 4
L.MAX_ROWS = 8
L.NAMES_UP_TO = 5
L.FALLBACK_TIME = 180 -- the longest roll the client uses; only to retire a card whose duration was unreadable
L.cards = {}
L.seq = 0

local GREY, WHITE, GREEN, YELLOW = "|cff909090", "|cffffffff", "|cff50d050", "|cffffd060"

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end
local function num(v)
  if secret(v) or type(v) ~= "number" or v ~= v or v <= -1e12 or v >= 1e12 then return nil end
  return v
end
local function str(v) if not secret(v) and type(v) == "string" then return v end end
local function now_()
  local ok, t = pcall(GetTime)
  return ok and num(t) or 0
end
L.Now = now_
L.num = num

-- Format strings -> patterns ------------------------------------------------------------------------------------------
-- Each entry: global name, kind, choice, and what each argument of the enUS string is ("who", "item", "roll"). Other
-- locales may reorder with %n$s; the argument meaning stays the same, so captures are mapped back by argument number.
L.FORMATS = {
  { "LOOT_ROLL_NEED", "choice", "need", { "who", "item" } },
  { "LOOT_ROLL_NEED_SELF", "choice", "need", { "item" } },
  { "LOOT_ROLL_GREED", "choice", "greed", { "who", "item" } },
  { "LOOT_ROLL_GREED_SELF", "choice", "greed", { "item" } },
  { "LOOT_ROLL_DISENCHANT", "choice", "de", { "who", "item" } },
  { "LOOT_ROLL_DISENCHANT_SELF", "choice", "de", { "item" } },
  { "LOOT_ROLL_PASSED", "choice", "pass", { "who", "item" } },
  { "LOOT_ROLL_PASSED_SELF", "choice", "pass", { "item" } },
  { "LOOT_ROLL_PASSED_AUTO", "choice", "pass", { "who", "item" } },
  { "LOOT_ROLL_PASSED_AUTO_FEMALE", "choice", "pass", { "who", "item" } },
  { "LOOT_ROLL_PASSED_SELF_AUTO", "choice", "pass", { "item" } },
  { "LOOT_ROLL_ROLLED_NEED", "roll", "need", { "roll", "item", "who" } },
  { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "roll", "need", { "roll", "item", "who" } },
  { "LOOT_ROLL_ROLLED_GREED", "roll", "greed", { "roll", "item", "who" } },
  { "LOOT_ROLL_ROLLED_DE", "roll", "de", { "roll", "item", "who" } },
  { "LOOT_ROLL_WON", "won", nil, { "who", "item" } },
  { "LOOT_ROLL_YOU_WON", "won", nil, { "item" } },
  { "LOOT_ROLL_WON_NO_SPAM_NEED", "won", "need", { "who", "roll", "item" } },
  { "LOOT_ROLL_WON_NO_SPAM_GREED", "won", "greed", { "who", "roll", "item" } },
  { "LOOT_ROLL_WON_NO_SPAM_DE", "won", "de", { "who", "roll", "item" } },
  { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", "won", "need", { "item", "roll" } },
  { "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", "won", "greed", { "item", "roll" } },
  { "LOOT_ROLL_YOU_WON_NO_SPAM_DE", "won", "de", { "item", "roll" } },
  { "LOOT_ROLL_ALL_PASSED", "allpassed", nil, { "item" } },
}
-- Ordinary loot lines that mention the item but are not roll lines (never counted as "not understood").
L.IGNORE = { "LOOT_ITEM", "LOOT_ITEM_SELF", "LOOT_ITEM_MULTIPLE", "LOOT_ITEM_SELF_MULTIPLE", "LOOT_ITEM_PUSHED_SELF",
  "LOOT_ITEM_PUSHED_SELF_MULTIPLE", "LOOT_ITEM_BONUS_ROLL", "LOOT_ITEM_BONUS_ROLL_SELF", "LOOT_ITEM_BONUS_ROLL_MULTIPLE",
  "LOOT_ITEM_BONUS_ROLL_SELF_MULTIPLE" }

local MAGIC = "[%^%$%(%)%%%.%[%]%*%+%-%?]"
-- A client format string as an anchored Lua pattern. kinds: the meaning of each argument; nil accepts any arguments.
-- Returns pattern, map (capture i -> argument number), count of literal characters; nil when the string cannot be used.
function L.Compile(fmt, kinds)
  fmt = str(fmt)
  if not fmt or fmt == "" or #fmt > 400 then return nil end
  local out, map, seq, lit, i, n = { "^" }, {}, 0, 0, 1, #fmt
  while i <= n do
    local c = fmt:sub(i, i)
    if c == "%" then
      if fmt:sub(i + 1, i + 1) == "%" then
        out[#out + 1] = "%%"; lit = lit + 1; i = i + 2
      else
        local idx, conv, stop = fmt:match("^(%d+)%$([sd])()", i + 1)
        if idx then idx = tonumber(idx)
        else
          conv, stop = fmt:match("^([sd])()", i + 1)
          if not conv then return nil end
          seq = seq + 1; idx = seq
        end
        local kind = kinds and kinds[idx] or (conv == "d" and "roll" or "any")
        if kinds and not kinds[idx] then return nil end
        if kind == "roll" then out[#out + 1] = "(%d+)"
        elseif kind == "item" then out[#out + 1] = "(.+)"
        else out[#out + 1] = "(.-)" end
        map[#map + 1] = idx
        i = stop
      end
    else
      out[#out + 1] = c:find(MAGIC) and ("%" .. c) or c
      lit = lit + 1; i = i + 1
    end
  end
  if kinds then
    -- every argument exactly once, or the meanings cannot be trusted
    if #map ~= #kinds then return nil end
    local seen = {}
    for _, a in ipairs(map) do if seen[a] then return nil end seen[a] = true end
  end
  out[#out + 1] = "$"
  return table.concat(out), map, lit
end

-- Compiled once per session from the client's own strings; most specific (most literal text) first, so
-- "You won: %s" is tried before "%s won: %s" and the "automatically passed" line before "passed on".
function L.Patterns()
  if L.patterns then return L.patterns end
  local list = {}
  for _, f in ipairs(L.FORMATS) do
    local pat, map, lit = L.Compile(rawget(_G, f[1]), f[4])
    if pat then
      local hasWho = false
      for _, k in ipairs(f[4]) do if k == "who" then hasWho = true end end
      list[#list + 1] = { key = f[1], kind = f[2], choice = f[3], kinds = f[4], pattern = pat, map = map, lit = lit, hasWho = hasWho }
    end
  end
  table.sort(list, function(a, b) if a.lit ~= b.lit then return a.lit > b.lit end return a.key < b.key end)
  local ignore = {}
  for _, k in ipairs(L.IGNORE) do
    local pat = L.Compile(rawget(_G, k))
    if pat then ignore[#ignore + 1] = pat end
  end
  L.patterns, L.ignore = list, ignore
  return list
end
function L.Recompile() L.patterns, L.ignore = nil, nil; return L.Patterns() end

function L.Ignored(msg)
  L.Patterns()
  for _, p in ipairs(L.ignore) do if msg:match(p) then return true end end
  return false
end

local function selfName()
  local ok, n = pcall(UnitName, "player")
  n = ok and str(n) or nil
  if n and n ~= "" then return n end
  return "You"
end
L.SelfName = selfName

-- Player names in chat lines can be coloured or links; keep the plain name.
function L.CleanName(who)
  who = str(who)
  if not who then return nil end
  who = who:gsub("|Hplayer:[^|]*|h%[?([^%]|]*)%]?|h", "%1"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  who = who:match("^%s*(.-)%s*$")
  if who == "" or #who > 80 or who:find("|", 1, true) then return nil end
  return who
end

-- Item identity for matching: item ID plus random suffix (the "of the Bear" part); level and spec fields ignored.
function L.ItemKey(link)
  link = str(link)
  if not link then return nil end
  local s = link:match("|Hitem:([^|]+)")
  if not s then return nil end
  local f, k = {}, 0
  for part in (s .. ":"):gmatch("([^:]*):") do k = k + 1; f[k] = part; if k >= 7 then break end end
  local id = tonumber(f[1])
  if not id then return nil end
  local suffix = f[7]
  if not suffix or suffix == "0" then suffix = "" end
  return id .. ":" .. suffix
end
local function linkName(link) return type(link) == "string" and link:match("%[(.-)%]") or nil end

-- One CHAT_MSG_LOOT line -> { kind, choice, who, roll, link, self } or nil when it is no roll line we know.
function L.ParseLine(msg)
  msg = str(msg)
  if not msg then return nil end
  for _, p in ipairs(L.Patterns()) do
    local caps = { msg:match(p.pattern) }
    if caps[1] ~= nil then
      local args = {}
      for ci, ai in ipairs(p.map) do args[ai] = caps[ci] end
      local out, good = { kind = p.kind, choice = p.choice, key = p.key }, true
      for ai, kind in ipairs(p.kinds) do
        local v = args[ai]
        if kind == "item" then
          if type(v) == "string" and v:find("|Hitem:", 1, true) then out.link = v else good = false end
        elseif kind == "who" then
          out.who = L.CleanName(v)
          if not out.who then good = false end
        elseif kind == "roll" then
          out.roll = tonumber(v)
          if not out.roll then good = false end
        end
      end
      if good then
        if not p.hasWho and p.kind ~= "allpassed" then out.who = selfName(); out.self = true end
        return out
      end
    end
  end
  return nil
end

-- Settings -------------------------------------------------------------------------------------------------------------
local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true, BOTTOMLEFT = true,
  BOTTOM = true, BOTTOMRIGHT = true }
function L.Clean(db)
  local out = {}
  if type(db) ~= "table" then return out end
  if db.live == "on" or db.live == "off" or db.live == "auto" then out.live = db.live end
  local p = db.pos
  if type(p) == "table" and type(p.point) == "string" and POINTS[p.point] then
    local x, y = num(p.x), num(p.y)
    if x and y and math.abs(x) < 10000 and math.abs(y) < 10000 then
      out.pos = { point = p.point, rel = (type(p.rel) == "string" and POINTS[p.rel]) and p.rel or p.point, x = x, y = y }
    end
  end
  return out
end

function L.Init()
  RollbookCharDB = L.Clean(RollbookCharDB)
  L.db = RollbookCharDB
  if L.panel then L.PlacePanel() end
end

-- nil = default (dungeons and raids), "auto" = any group, "on" = every roll, "off" = never
function L.Mode()
  local m = L.db and L.db.live
  if m == "on" or m == "off" or m == "auto" then return m end
  return "default"
end
local MODE_TEXT = { on = "on for every roll", off = "off", auto = "auto: in any group", default = "on in dungeons and raids (default)" }
function L.ModeText() return "Live roll panel: " .. MODE_TEXT[L.Mode()] .. "." end

function L.Wanted()
  local m = L.Mode()
  if m == "off" then return false elseif m == "on" then return true end
  if m == "auto" then
    local ok, g = pcall(IsInGroup)
    return ok and g == true
  end
  local ok, inInstance, kind = pcall(IsInInstance)
  if not ok or inInstance ~= true then return false end
  kind = str(kind)
  return kind == "party" or kind == "raid"
end

function L.InCombat()
  if L.combat then return true end
  local ok, c = pcall(InCombatLockdown)
  return ok and c == true
end

-- Roster: group size and member names (nil names when any is unreadable). Read on roll start and roster changes only.
function L.ReadRoster()
  L.rosterSize, L.rosterNames = nil, nil
  local okN, n = pcall(GetNumGroupMembers)
  n = okN and num(n) or nil
  if not n or n < 1 then return end
  n = math.floor(n)
  L.rosterSize = n
  local okR, r = pcall(IsInRaid)
  local units = {}
  if okR and r == true then
    for i = 1, math.min(n, 40) do units[#units + 1] = "raid" .. i end
  else
    units[1] = "player"
    for i = 1, math.min(n - 1, 4) do units[#units + 1] = "party" .. i end
  end
  local names = {}
  for _, u in ipairs(units) do
    local ok, name, realm = pcall(UnitName, u)
    name = ok and str(name) or nil
    realm = ok and str(realm) or nil
    if not name or name == "" or name == rawget(_G, "UNKNOWNOBJECT") then return end
    names[#names + 1] = (realm and realm ~= "") and (name .. "-" .. realm) or name
  end
  L.rosterNames = names
end

local function short(name) return (name:match("^([^%-]+)") or name):lower() end
L.Short = short

-- How many group members have no choice line yet, and who (when the roster is readable). nil = unknown.
function L.Waiting(c, t)
  if c.hidden then return nil end
  -- your own window closed a while ago and no line about you came: roll lines are not being shown (or were lost)
  if c.closedAt and not c.selfSeen and (t or now_()) >= c.closedAt + L.SELF_SLACK then return nil end
  local size, names = L.rosterSize, L.rosterNames
  if not size then return nil end
  local chosen, count = {}, 0
  for who, pl in pairs(c.players) do
    if pl.choice and not chosen[short(who)] then chosen[short(who)] = true; count = count + 1 end
  end
  if names then
    local out = {}
    for _, nm in ipairs(names) do if not chosen[short(nm)] then out[#out + 1] = nm end end
    return #out, out
  end
  return math.max(0, size - count), nil
end

-- Cards -------------------------------------------------------------------------------------------------------------------
local function findRoll(rollID)
  for _, c in ipairs(L.cards) do if c.rollID == rollID then return c end end
end

function L.Start(rollID, rollTime)
  rollID = num(rollID)
  if not rollID then return nil end
  if not L.Wanted() then return nil end
  local t = now_()
  local dur = num(rollTime)
  if dur and dur > 600 then dur = dur / 1000 end   -- the client gives milliseconds
  if not dur or dur <= 0 then
    local ok, left = pcall(GetLootRollTimeLeft, rollID)
    left = ok and num(left) or nil
    if left and left > 0 then dur = left > 600 and left / 1000 or left else dur = nil end
  end
  local icon, name, quality
  local okI, a, b, _, d = pcall(GetLootRollItemInfo, rollID)
  if okI then icon = num(a) or str(a); name = str(b); quality = num(d) end
  local okL, link = pcall(GetLootRollItemLink, rollID)
  link = okL and str(link) or nil
  if link and not link:find("|H", 1, true) then link = nil end
  local c = findRoll(rollID)
  if not c or c.result then
    L.seq = L.seq + 1
    c = { rollID = rollID, seq = L.seq, players = {}, order = {}, unreadable = 0 }
    L.cards[#L.cards + 1] = c
  end
  c.start = t
  c.durKnown = dur ~= nil
  c.deadline = t + (dur or L.FALLBACK_TIME)
  c.icon, c.name, c.quality = icon, name or linkName(link), quality
  c.link, c.key = link, L.ItemKey(link)
  L.closed = false           -- a new roll brings a hand-closed panel back
  L.ReadRoster()
  L.Refresh()
  return c
end

function L.Cancel(rollID)
  rollID = num(rollID)
  local c = rollID and findRoll(rollID)
  if c and not c.closedAt then c.closedAt = now_() end
  if c then L.Refresh() end
end
function L.CancelAll()
  local t = now_()
  for _, c in ipairs(L.cards) do c.closedAt = c.closedAt or t end
  if #L.cards > 0 then L.Refresh() end
end

-- The card a parsed line belongs to: by item; the same item rolled twice falls back to start order (and says so).
function L.Match(p)
  local key, name = L.ItemKey(p.link), linkName(p.link)
  local list = {}
  for _, c in ipairs(L.cards) do
    if not c.result and not c.demo then
      local same
      if c.key then same = key ~= nil and c.key == key else same = name ~= nil and c.name == name end
      if same then list[#list + 1] = c end
    end
  end
  if #list == 0 then return nil end
  if #list == 1 then
    local c = list[1]
    if not c.key and key then c.key, c.link = key, p.link end
    return c
  end
  for _, c in ipairs(list) do c.ambiguous = true end
  local who = p.who
  if p.kind == "choice" and who then
    for _, c in ipairs(list) do local pl = c.players[who]; if not pl or not pl.choice then return c end end
  elseif p.kind == "roll" and who then
    for _, c in ipairs(list) do local pl = c.players[who]; if pl and pl.choice == p.choice and not pl.roll then return c end end
    for _, c in ipairs(list) do local pl = c.players[who]; if not pl or not pl.roll then return c end end
  end
  return list[1]
end

local function player(c, who)
  local pl = c.players[who]
  if not pl then
    pl = { n = #c.order + 1 }
    c.players[who] = pl
    c.order[#c.order + 1] = who
  end
  return pl
end

function L.Apply(c, p, t)
  if p.self or (p.who and p.who == selfName()) then c.selfSeen = true end
  if p.kind == "choice" then
    player(c, p.who).choice = p.choice
  elseif p.kind == "roll" then
    local pl = player(c, p.who)
    pl.roll, pl.choice = p.roll, p.choice
  elseif p.kind == "won" then
    local pl = player(c, p.who)
    if p.roll then pl.roll = p.roll end
    if p.choice then pl.choice = p.choice end
    c.result = { who = p.who, roll = pl.roll, choice = pl.choice }
    c.endAt = t + L.LINGER
  elseif p.kind == "allpassed" then
    c.result = { allPassed = true }
    c.endAt = t + L.LINGER
  end
end

function L.OnChat(msg)
  if #L.cards == 0 then return end
  local s = str(msg)
  if not s then return end
  local p = L.ParseLine(s)
  if not p then
    if L.Ignored(s) then return end
    local keys = {}
    for l in s:gmatch("|Hitem:[^|]+") do local k = L.ItemKey(l); if k then keys[k] = true end end
    local any = false
    for _, c in ipairs(L.cards) do
      if not c.result and c.key and keys[c.key] then c.unreadable = c.unreadable + 1; any = true end
    end
    if any then L.Refresh() end
    return
  end
  local c = L.Match(p)
  if not c then return end
  L.Apply(c, p, now_())
  L.Refresh()
end

-- A loot line came in hidden: it may have been a roll line, so the open cards say they may be incomplete.
function L.OnHidden()
  local any = false
  for _, c in ipairs(L.cards) do if not c.result and not c.demo then c.hidden = true; any = true end end
  if any then L.Refresh() end
end

function L.Prune(t)
  local keep = {}
  for _, c in ipairs(L.cards) do
    if c.demo and t >= c.deadline then c.endAt = c.deadline end
    if not c.result and not c.demo and t >= c.deadline + L.GRACE then
      c.result = { unknown = true }
      c.endAt = c.deadline + L.GRACE + L.LINGER
    end
    if not (c.endAt and t >= c.endAt) then keep[#keep + 1] = c end
  end
  L.cards = keep
end

-- Card text ------------------------------------------------------------------------------------------------------------
L.CHOICE = { need = "Need", greed = "Greed", de = "DE", pass = "Pass" }
local RANK = { need = 1, de = 2, greed = 3, pass = 4 }
local function clock(s) s = math.max(0, math.ceil(s)); return ("%d:%02d"):format(math.floor(s / 60), s % 60) end
local function display(who) return who:match("^([^%-]+)") or who end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end

function L.CardText(c, t)
  t = t or now_()
  local lines = {}
  local head = c.link or (c.name and ("[" .. c.name .. "]")) or "?"
  if c.result then head = head .. GREY .. "  ended|r"
  elseif c.durKnown then head = head .. "  " .. WHITE .. clock(c.deadline - t) .. "|r"
  else head = head .. "  " .. GREY .. "?|r" end
  lines[1] = head
  local rows, passes = {}, 0
  local winner = c.result and c.result.who
  for _, who in ipairs(c.order) do
    local pl = c.players[who]
    if pl.choice == "pass" and who ~= winner then passes = passes + 1 else rows[#rows + 1] = who end
  end
  table.sort(rows, function(a, b)
    local pa, pb = c.players[a], c.players[b]
    local ra, rb = RANK[pa.choice] or 5, RANK[pb.choice] or 5
    if ra ~= rb then return ra < rb end
    local na, nb = pa.roll or -1, pb.roll or -1
    if na ~= nb then return na > nb end
    return pa.n < pb.n
  end)
  for i, who in ipairs(rows) do
    if i > L.MAX_ROWS then lines[#lines + 1] = GREY .. "and " .. (#rows - L.MAX_ROWS) .. " more|r"; break end
    local pl = c.players[who]
    local txt = display(who)
    if pl.choice then txt = txt .. ": " .. L.CHOICE[pl.choice] .. (pl.roll and (" " .. pl.roll) or "") end
    if who == winner then lines[#lines + 1] = GREEN .. txt .. "  - won|r"
    else lines[#lines + 1] = WHITE .. txt .. "|r" end
  end
  if passes > 0 then lines[#lines + 1] = GREY .. "Passed: " .. passes .. "|r" end
  if c.result then
    if c.result.allPassed then lines[#lines + 1] = YELLOW .. "Everyone passed.|r"
    elseif c.result.unknown then lines[#lines + 1] = YELLOW .. "Winner: ?|r"
    else
      local r = c.result
      local how = r.choice and (" (" .. L.CHOICE[r.choice] .. (r.roll and (" " .. r.roll) or "") .. ")") or ""
      lines[#lines + 1] = GREEN .. "Won by " .. display(r.who) .. how .. "|r"
    end
  else
    local n, names = L.Waiting(c, t)
    if n == nil then lines[#lines + 1] = GREY .. "Still choosing: ?|r"
    else
      local txt = "Still choosing: " .. n
      if names and n > 0 and n <= L.NAMES_UP_TO then
        local shown = {}
        for _, nm in ipairs(names) do shown[#shown + 1] = display(nm) end
        txt = txt .. " (" .. table.concat(shown, ", ") .. ")"
      end
      lines[#lines + 1] = GREY .. txt .. "|r"
    end
  end
  if c.ambiguous then lines[#lines + 1] = YELLOW .. "Same item rolled more than once: lines matched by order.|r" end
  if c.hidden then lines[#lines + 1] = YELLOW .. "? A loot message was hidden: this card may be incomplete.|r" end
  if c.unreadable > 0 then lines[#lines + 1] = YELLOW .. "? " .. plural(c.unreadable, "line") .. " not understood.|r" end
  if c.demo then lines[#lines + 1] = GREY .. "Sample: drag the panel where you want it.|r" end
  return table.concat(lines, "\n")
end

-- Panel ---------------------------------------------------------------------------------------------------------------
-- A plain frame (no secure templates). Esc does not close it (it is a HUD, not a window); the close button hides it
-- until the next roll starts. Alt+Z hides the whole UI and with it this panel: that is not closing it, so nothing is
-- recorded on hide.
function L.PlacePanel()
  local panel = L.panel
  if not panel then return end
  panel:ClearAllPoints()
  local p = L.db and L.db.pos
  if p then panel:SetPoint(p.point, UIParent, p.rel or p.point, p.x, p.y)
  else panel:SetPoint("RIGHT", UIParent, "RIGHT", -240, 80) end
end

function L.SavePosition(point, _, rel, x, y)
  if not L.db then return false end
  point, rel, x, y = str(point), str(rel), num(x), num(y)
  if not point or not POINTS[point] or not x or not y then return false end
  L.db.pos = { point = point, rel = (rel and POINTS[rel]) and rel or point, x = x, y = y }
  return true
end

function L.Build()
  if L.panel then return L.panel end
  local panel = CreateFrame("Frame", nil, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  L.panel = panel
  panel:SetSize(280, 60)
  panel:SetFrameStrata("MEDIUM")
  panel:SetClampedToScreen(true)
  panel:SetMovable(true); panel:EnableMouse(true); panel:RegisterForDrag("LeftButton")
  panel:SetScript("OnDragStart", function(self) self:StartMoving() end)
  panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    L.SavePosition(self:GetPoint())
  end)
  if panel.SetBackdrop then
    panel:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  panel.title:SetPoint("TOPLEFT", 9, -8)
  panel.title:SetText("Rollbook: rolls")
  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  close:SetScript("OnClick", function() L.CloseByHand() end)
  panel.close = close
  panel.rows = {}
  for i = 1, L.MAX_CARDS do
    local f = CreateFrame("Frame", nil, panel)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(28, 28); f.icon:SetPoint("TOPLEFT", 0, 0)
    f.text = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.text:SetPoint("TOPLEFT", 34, 0); f.text:SetWidth(226)
    f.text:SetJustifyH("LEFT"); f.text:SetJustifyV("TOP")
    f:Hide()
    panel.rows[i] = f
  end
  panel.more = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  panel:SetScript("OnUpdate", function(self, el)
    self.acc = (self.acc or 0) + (num(el) or 0)
    if self.acc < L.TICK then return end
    self.acc = 0
    L.Tick()
  end)
  panel:Hide()
  L.PlacePanel()
  return panel
end

function L.Shown() return L.panel ~= nil and L.panel:IsShown() and true or false end

function L.Render(t)
  local panel = L.panel
  if not panel or not panel:IsShown() then return false end
  t = t or now_()
  local y = -26
  L.texts = {}
  for i, f in ipairs(panel.rows) do
    local c = L.cards[i]
    if c then
      local txt = L.CardText(c, t)
      L.texts[i] = txt
      f:ClearAllPoints(); f:SetPoint("TOPLEFT", panel, "TOPLEFT", 9, y)
      f.icon:SetTexture(c.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      f.text:SetText(txt)
      local h = math.max(28, math.min(400, num(f.text:GetStringHeight()) or 28))
      f:SetSize(262, h)
      f:Show()
      y = y - h - 8
    else
      f:Hide()
    end
  end
  local extra = #L.cards - L.MAX_CARDS
  if extra > 0 then
    panel.more:ClearAllPoints(); panel.more:SetPoint("TOPLEFT", panel, "TOPLEFT", 9, y)
    panel.more:SetText(GREY .. "and " .. plural(extra, "more roll") .. "|r"); panel.more:Show()
    L.texts[#L.texts + 1] = "and " .. plural(extra, "more roll")
    y = y - 16
  else
    panel.more:SetText(""); panel.more:Hide()
  end
  panel:SetHeight(-y + 4)
  return true
end

-- Everything the panel shows right now, as one string (for tests and /won live status).
function L.PanelText() return table.concat(L.texts or {}, "\n") end

function L.Hide()
  if L.panel then L.panel:Hide() end
end

-- Event-driven: drop finished cards, then show or hide. Never shows anything new in combat (waits for the fight to end).
function L.Refresh()
  L.Prune(now_())
  if #L.cards == 0 then L.Hide(); L.afterCombat = false; return false end
  if L.closed or L.Mode() == "off" then L.Hide(); return false end
  if not L.Shown() then
    if L.InCombat() then L.afterCombat = true; return false end
    L.Build()
    L.panel:Show()
  end
  return L.Render()
end

-- The refresh four times a second, only while the panel is up: countdowns and linger.
function L.Tick(t)
  t = t or now_()
  L.Prune(t)
  if #L.cards == 0 then L.Hide(); return end
  L.Render(t)
end

function L.CloseByHand()
  L.closed = true
  L.Hide()
end

function L.Demo()
  if L.Mode() == "off" then R.print("The live roll panel is off. /won live on (or auto) turns it on."); return false end
  if L.InCombat() then R.print("Not in combat; try again after the fight."); return false end
  local t = now_()
  for i = #L.cards, 1, -1 do if L.cards[i].demo then table.remove(L.cards, i) end end
  L.seq = L.seq + 1
  local c = { demo = true, seq = L.seq, players = {}, order = {}, unreadable = 0, start = t, durKnown = true, deadline = t + 20,
    name = "Sample item", key = "demo" }
  for _, row in ipairs({ { "Tankadin", "need", 87 }, { "Healz", "greed" }, { "Stabby", "pass" } }) do
    local pl = player(c, row[1]); pl.choice, pl.roll = row[2], row[3]
  end
  c.closedAt, c.selfSeen = nil, true
  L.cards[#L.cards + 1] = c
  L.closed = false
  L.ReadRoster()
  L.Refresh()
  return true
end

function L.Slash(arg)
  arg = (arg or ""):lower():match("^%s*(.-)%s*$")
  if not L.db then return end
  if arg == "on" or arg == "off" or arg == "auto" or arg == "default" then
    L.db.live = arg ~= "default" and arg or nil
    if arg == "off" then L.cards = {}; L.Hide() end
    R.print(L.ModeText())
    if arg ~= "off" then L.Refresh() end
  elseif arg == "test" then
    L.Demo()
  elseif arg == "reset" then
    L.db.pos = nil
    L.PlacePanel()
    R.print("Live roll panel position reset.")
  else
    R.print(L.ModeText())
    R.print("/won live on  every roll  ·  /won live auto  in any group  ·  /won live default  dungeons and raids  ·  /won live off  ·  /won live test  a sample to drag into place  ·  /won live reset  position")
  end
end

function L.OnEvent(_, e, a1, a2)
  if e == "PLAYER_LOGIN" then L.Init(); return end
  if not L.db then return end
  -- the combat flag first, before anything decides whether to show
  if e == "PLAYER_REGEN_DISABLED" then L.combat = true
  elseif e == "PLAYER_REGEN_ENABLED" then
    L.combat = false
    if L.afterCombat then L.afterCombat = false; L.Refresh() end
  elseif e == "START_LOOT_ROLL" then L.Start(a1, a2)
  elseif e == "CANCEL_LOOT_ROLL" then L.Cancel(a1)
  elseif e == "CANCEL_ALL_LOOT_ROLLS" then L.CancelAll()
  elseif e == "CHAT_MSG_LOOT" then
    if secret(a1) then L.OnHidden() else L.OnChat(a1) end
  elseif e == "GROUP_ROSTER_UPDATE" then
    if #L.cards > 0 then L.ReadRoster(); L.Refresh() end
  end
end

L.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "CANCEL_ALL_LOOT_ROLLS", "CHAT_MSG_LOOT",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GROUP_ROSTER_UPDATE" }) do L.frame:RegisterEvent(e) end
L.frame:SetScript("OnEvent", L.OnEvent)
