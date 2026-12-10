-- Duelwise: how do my duels go, and against whom?
-- Reads the game's own "X has defeated Y in a duel" and "Y has fled from X in a duel" lines (only the ones that
-- name you) and keeps a record per opponent: wins, losses, flights, last duel, class and level when known.
-- After each duel one line out of combat: "You beat Thrall (3-1 against him overall)." /duels lists your record.
-- Nothing is sent to anyone.
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Duelwise = {}
local D = Duelwise
D.VERSION = "0.1.4"

local queue = {}

local function print_(msg)
  if SLASH_DUELWISE2 ~= "/duels" then msg = msg:gsub("/duels", "/duelwise") end  -- /duels belongs to another addon
  DEFAULT_CHAT_FRAME:AddMessage("|cffff9040Duelwise|r " .. msg)
end
D.print = print_

-- Turns a global string like "%1$s has defeated %2$s in a duel" into a pattern and the order of the captures.
function D.Pattern(fmt)
  local order = {}
  local mark = string.char(1)
  local p = fmt:gsub("%%(%d)%$s", function(i) order[#order + 1] = tonumber(i); return mark end)
  p = p:gsub("%%s", function() order[#order + 1] = #order + 1; return mark end)
  p = p:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub(mark, "(.+)")
  return "^" .. p .. "$", order
end

-- winner, loser, fled for a system message, or nil.
function D.Parse(msg)
  for _, e in ipairs(D.rules) do
    local caps = { msg:match(e.pat) }
    if #caps >= 2 then
      local v = {}
      for i, idx in ipairs(e.order) do v[idx] = caps[i] end
      return v[1], v[2], e.fled
    end
  end
  return nil
end

function D.Build()
  local knock = DUEL_WINNER_KNOCKOUT or "%1$s has defeated %2$s in a duel"
  local retreat = DUEL_WINNER_RETREAT or "%2$s has fled from %1$s in a duel"
  D.rules = {}
  for _, x in ipairs({ { knock, false }, { retreat, true } }) do
    local pat, order = D.Pattern(x[1])
    D.rules[#D.rules + 1] = { pat = pat, order = order, fled = x[2] }
  end
end

local function strip(name) return name and (name:match("^([^%-]+)") or name) end

function D.Record(winner, loser, fled)
  local me = UnitName("player")
  winner, loser = strip(winner), strip(loser)
  local won
  if winner == me then won = true elseif loser == me then won = false else return nil end
  local foe = won and loser or winner
  local f = D.db.foes[foe] or { w = 0, l = 0, fled = 0 }
  D.db.foes[foe] = f
  if won then f.w = f.w + 1 else f.l = f.l + 1 end
  if fled and not won then f.fled = f.fled + 1 end
  f.last = time()
  local tn = UnitName("target")
  if tn and not hasSecret(tn) and tn == foe then
    local _, class = UnitClass("target")
    local lvl = UnitLevel("target")
    if hasSecret(class) then class = nil end
    -- A skull-level target reads -1: keep the level only when it is real.
    if hasSecret(lvl) or not lvl or lvl <= 0 then lvl = nil end
    f.class, f.level = class or f.class, lvl or f.level
  end
  if D.db.notify and not D.Paused() then
    local how = won and (fled and "%s fled from you" or "You beat %s") or (fled and "You fled from %s" or "%s beat you")
    queue[#queue + 1] = string.format(how .. " (%d-%d overall).", foe, f.w, f.l)
  end
  D.Flush()
  return won, foe
end

-- Paused on this character (/duels off): duels are still counted, but no lines are printed.
function D.Paused() return type(DuelwiseCharDB) == "table" and DuelwiseCharDB.paused == true end

function D.Flush()
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  return k
end

function D.Totals()
  local w, l, n = 0, 0, 0
  for _, f in pairs(D.db.foes) do w, l, n = w + f.w, l + f.l, n + 1 end
  return w, l, n
end

-- Opponents, most duels first.
function D.List()
  local out = {}
  for name, f in pairs(D.db.foes) do out[#out + 1] = { name = name, w = f.w, l = f.l, fled = f.fled, class = f.class, level = f.level, last = f.last } end
  table.sort(out, function(a, b)
    if a.w + a.l ~= b.w + b.l then return a.w + a.l > b.w + b.l end
    return a.name < b.name
  end)
  return out
end

local function ago(t)
  if not t then return "?" end
  local d = math.floor((time() - t) / 86400)
  return d == 0 and "today" or (d == 1 and "yesterday" or (d .. " days ago"))
end

local function line(e)
  local who = e.name
  if e.class or e.level then who = string.format("%s (%s%s)", who, e.level and (e.level .. " ") or "", e.class and (e.class:sub(1, 1) .. e.class:sub(2):lower()) or "") end
  return string.format("%s: %d-%d%s, last %s", who, e.w, e.l, e.fled > 0 and string.format(", you fled %d", e.fled) or "", ago(e.last))
end
D.Line = line

local function help()
  print_("/duels  your record  ·  /duels <name>  ·  /duels notify on|off  ·  /duels reset")
  print_("/duels off | on  pause or resume the after-duel lines on this character (duels are still counted)")
end

function D.Slash(msg)
  local raw = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "notify" then D.db.notify = arg ~= "off"; print_("Duel notes " .. (D.db.notify and "on" or "off"))
  elseif cmd == "reset" then D.db.foes = {}; print_("Duel record cleared.")
  elseif cmd == "off" or cmd == "pause" then
    DuelwiseCharDB.paused = true; queue = {}
    print_("paused on this character. /duels on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    DuelwiseCharDB.paused = nil
    print_("on.")
  elseif cmd == "" and D.Paused() then print_("paused – /duels on to resume (/duels list shows your record)")
  elseif cmd == "" or cmd == "list" then
    local w, l, n = D.Totals()
    if n == 0 then print_("No duels recorded yet."); return end
    print_(string.format("%d duels against %d players: %d won, %d lost.", w + l, n, w, l))
    local list = D.List()
    for i = 1, math.min(5, #list) do print_("   " .. line(list[i])) end
  else
    for name, _ in pairs(D.db.foes) do
      if name:lower() == cmd then
        for _, e in ipairs(D.List()) do if e.name == name then print_(line(e)) end end
        return
      end
    end
    print_("No duels with " .. raw .. ".")
  end
end

function D.OnEvent(_, e, msg)
  if hasSecret(msg) then return end
  if e == "PLAYER_LOGIN" then D.Init()
  elseif e == "CHAT_MSG_SYSTEM" then
    local w, l, fled = D.Parse(msg or "")
    if w then D.Record(w, l, fled) end
  elseif e == "PLAYER_REGEN_ENABLED" then D.Flush()
  end
end

-- Saved data is rebuilt into a fresh table: bad or hand-edited entries are dropped, counts are whole numbers,
-- and the record keeps at most MAX_FOES opponents (the most recently met).
D.MAX_FOES = 500
local function count(v) v = tonumber(v); if not v or v ~= v or v < 0 or v == math.huge then return 0 end return math.floor(v) end
function D.Sanitize(src)
  local out = { notify = true, foes = {} }
  if type(src) ~= "table" then return out end
  if src.notify == false then out.notify = false end
  local list = {}
  if type(src.foes) == "table" then
    for name, f in pairs(src.foes) do
      if type(name) == "string" and name ~= "" and #name <= 64 and type(f) == "table" then
        local e = { w = count(f.w), l = count(f.l), fled = count(f.fled) }
        if e.fled > e.l then e.fled = e.l end
        local last = tonumber(f.last)
        if last and last == last and last > 0 and last < 4e9 then e.last = math.floor(last) end
        if type(f.class) == "string" and #f.class <= 20 then e.class = f.class end
        local lvl = tonumber(f.level)
        if lvl and lvl >= 1 and lvl <= 100 then e.level = math.floor(lvl) end
        if e.w + e.l > 0 then list[#list + 1] = { name = name, e = e } end
      end
    end
  end
  table.sort(list, function(a, b)
    if (a.e.last or 0) ~= (b.e.last or 0) then return (a.e.last or 0) > (b.e.last or 0) end
    return a.name < b.name
  end)
  for i = 1, math.min(#list, D.MAX_FOES) do out.foes[list[i].name] = list[i].e end
  return out
end

-- "/duels" only if no other addon uses it; "/duelwise" always.
function D.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "DUELWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function D.Init()
  DuelwiseDB = D.Sanitize(DuelwiseDB)
  D.db = DuelwiseDB
  if type(DuelwiseCharDB) ~= "table" then DuelwiseCharDB = {} end
  if DuelwiseCharDB.paused ~= true then DuelwiseCharDB.paused = nil end
  D.Build()
  D.frame:RegisterEvent("CHAT_MSG_SYSTEM"); D.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  SLASH_DUELWISE1 = "/duelwise"
  if SLASH_DUELWISE2 == nil and not D.SlashTaken("/duels") then SLASH_DUELWISE2 = "/duels" end
  SlashCmdList.DUELWISE = D.Slash
end

D.frame = CreateFrame("Frame")
D.frame:RegisterEvent("PLAYER_LOGIN")
D.frame:SetScript("OnEvent", D.OnEvent)
