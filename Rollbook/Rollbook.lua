-- Rollbook: who won what in this run?
-- Reads the game's own "X won: [item]" loot messages (any client language) and keeps a list per run: one run per
-- instance visit, or per group outdoors. /won shows the current run by player; /won <name> shows everything a player
-- won while you were there. Nothing is posted; /won share prints a summary only when you ask, to your group.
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
Rollbook = {}
local R = Rollbook
R.VERSION = "0.1.3"
R.MAX_RUNS = 30
R.MIN_QUALITY = 2   -- uncommon and better

local defaults = { runs = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd0a0ffRollbook|r " .. msg) end
R.print = print_

local function pattern(fmt)
  fmt = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  fmt = fmt:gsub("%%%%s", "(.+)")
  return "^" .. fmt .. "$"
end

-- Returns winner, item link for a won roll, or nil.
function R.Parse(msg)
  local you = LOOT_ROLL_YOU_WON or "You won: %s"
  local link = msg:match(pattern(you))
  if link then return UnitName("player"), link end
  local who, item = msg:match(pattern(LOOT_ROLL_WON or "%s won: %s"))
  if who then return who, item end
end

local function quality(link)
  local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local q = info and select(3, info(link))
  if type(q) == "number" then return q end
  -- the 12.x client colours links by quality code ("|cnIQ4:"); older ones by hex colour
  local iq = link:match("|cnIQ(%d):")
  if iq then return tonumber(iq) end
  local color = link:match("|c(%x%x%x%x%x%x%x%x)")
  local map = { ff9d9d9d = 0, ffffffff = 1, ff1eff00 = 2, ff0070dd = 3, ffa335ee = 4, ffff8000 = 5 }
  return color and map[color:lower()] or 1
end

function R.Current()
  local inInstance, kind = IsInInstance()
  local zone = (inInstance and (GetRealZoneText and GetRealZoneText() or GetZoneText())) or (IsInGroup() and "Group" or nil)
  if not zone then return nil end
  local run = R.db.runs[#R.db.runs]
  local now = time()
  if not run or run.zone ~= zone or now - run.last > 2 * 3600 then
    run = { zone = zone, start = now, last = now, wins = {} }
    table.insert(R.db.runs, run)
    while #R.db.runs > R.MAX_RUNS do table.remove(R.db.runs, 1) end
  end
  return run
end

function R.OnLoot(msg)
  local who, link = R.Parse(msg)
  if not who or quality(link) < R.MIN_QUALITY then return nil end
  local run = R.Current()
  if not run then return nil end
  run.last = time()
  table.insert(run.wins, { who = who, link = link, t = run.last })
  return run
end

-- Wins in a run by player, most first.
function R.ByPlayer(run)
  local by, order = {}, {}
  for _, w in ipairs(run.wins) do
    if not by[w.who] then by[w.who] = {}; order[#order + 1] = w.who end
    table.insert(by[w.who], w.link)
  end
  table.sort(order, function(a, b) if #by[a] ~= #by[b] then return #by[a] > #by[b] end return a < b end)
  return order, by
end

-- Wins of one player. An exact name wins; otherwise the start of a name, but only when it fits one player
-- (returns nil and the candidates when it fits several).
function R.PlayerHistory(name)
  name = name:lower()
  local exact, starts = nil, {}
  for _, run in ipairs(R.db.runs) do
    for _, w in ipairs(run.wins) do
      local l = w.who:lower()
      if l == name or l:match("^([^%-]+)") == name then exact = exact or w.who
      elseif l:find(name, 1, true) == 1 then starts[w.who] = true end
    end
  end
  local who = exact
  if not who then
    local list = {}
    for k in pairs(starts) do list[#list + 1] = k end
    table.sort(list)
    if #list > 1 then return {}, nil, list end
    who = list[1]
  end
  local out = {}
  if not who then return out, nil end
  for _, run in ipairs(R.db.runs) do
    for _, w in ipairs(run.wins) do
      if w.who == who then out[#out + 1] = { link = w.link, zone = run.zone, t = w.t } end
    end
  end
  return out, who
end

local function linkName(link) return link:match("%[(.-)%]") or link end

local function help() print_("/won  this run by player  ·  /won <name>  what they won with you  ·  /won runs  ·  /won share  post this run to your group  ·  /won clear") end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd = text:lower()
  local last = R.db.runs[#R.db.runs]
  if cmd == "help" then help()
  elseif cmd == "clear" then R.db.runs = {}; print_("Cleared all runs.")
  elseif cmd == "runs" then
    if #R.db.runs == 0 then print_("No runs yet."); return end
    for i = #R.db.runs, math.max(1, #R.db.runs - 9), -1 do
      local r = R.db.runs[i]
      print_(string.format("   %s, %s: %d item%s", r.zone, date("%m-%d %H:%M", r.start), #r.wins, #r.wins == 1 and "" or "s"))
    end
  elseif cmd == "share" then
    if not last or #last.wins == 0 then print_("Nothing won in this run yet."); return end
    if not IsInGroup() then print_("You are not in a group."); return end
    local order, by = R.ByPlayer(last)
    local parts = {}
    for _, who in ipairs(order) do parts[#parts + 1] = string.format("%s %d", who, #by[who]) end
    local channel = (IsInRaid and IsInRaid()) and "RAID" or "PARTY"
    SendChatMessage(string.format("Loot this run (%s): %s", last.zone, table.concat(parts, ", ")), channel)
  elseif cmd == "" then
    if not last or #last.wins == 0 then print_("Nothing won by roll in this run yet (uncommon and better)."); return end
    local order, by = R.ByPlayer(last)
    print_(string.format("%s, %d items:", last.zone, #last.wins))
    for _, who in ipairs(order) do
      local names = {}
      for _, l in ipairs(by[who]) do names[#names + 1] = l end
      print_(string.format("   |cffffffff%s|r (%d): %s", who, #names, table.concat(names, ", ")))
    end
  else
    local list, who, several = R.PlayerHistory(text)
    if several then print_("Which one? " .. table.concat(several, ", ")); return end
    if #list == 0 then print_("No wins recorded for \"" .. text .. "\"."); return end
    print_(string.format("|cffffffff%s|r won %d item%s with you:", who, #list, #list == 1 and "" or "s"))
    for i = #list, math.max(1, #list - 9), -1 do
      print_(string.format("   %s, %s %s", list[i].link, list[i].zone, date("%m-%d", list[i].t)))
    end
  end
end

function R.OnEvent(_, e, msg)
  if hasSecret(msg) then return end
  if e == "PLAYER_LOGIN" then R.Init()
  elseif e == "CHAT_MSG_LOOT" and R.db then R.OnLoot(msg or "")
  end
end

function R.Init()
  RollbookDB = RollbookDB or {}
  for k, v in pairs(defaults) do if RollbookDB[k] == nil then RollbookDB[k] = (type(v) == "table") and {} or v end end
  R.db = RollbookDB
  SLASH_ROLLBOOK1 = "/won"; SLASH_ROLLBOOK2 = "/rollbook"
  SlashCmdList.ROLLBOOK = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_LOOT" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
