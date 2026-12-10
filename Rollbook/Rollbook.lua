-- Rollbook: who won what in this run?
-- Reads the game's own "X won: [item]" loot messages (any client language) and keeps a list per run: one run per
-- instance visit, or per group outdoors. /won shows the current run by player; /won <name> shows everything a player
-- won while you were there. Nothing is posted; /won share prints a summary only when you ask, to your group.
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
-- The live roll panel (RollbookLive.lua) shows rolls as they happen; it does not change what is recorded here.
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
R.VERSION = "0.2.0"
R.MAX_RUNS = 30
R.MIN_QUALITY = 2   -- uncommon and better


local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd0a0ffRollbook|r " .. msg) end
R.print = print_

local function pattern(fmt)
  fmt = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  fmt = fmt:gsub("%%%%s", "(.+)")
  return "^" .. fmt .. "$"
end

-- The "no spam" loot strings use positions ("%1$s won: %3$s (Need - %2$d)"): any %s, %d or %n$s/%n$d
-- becomes a capture, and the link and the name are told apart afterwards.
local function anyPattern(fmt)
  fmt = fmt:gsub("%%%d%$([sd])", "%%%1")                      -- "%1$s" -> "%s"
  fmt = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  fmt = fmt:gsub("%%s", ""):gsub("%%d", "")
  fmt = fmt:gsub("", "(.+)"):gsub("", "(%%d+)")
  return "^" .. fmt .. "$"
end
R.AnyPattern = anyPattern

local function pick(...)
  local link, who
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if type(v) == "string" then
      if v:find("|H", 1, true) then link = link or v
      elseif not v:match("^%d+$") then who = who or v end
    end
  end
  return link, who
end

-- Returns winner, item link for a won roll, or nil.
function R.Parse(msg)
  local you = LOOT_ROLL_YOU_WON or "You won: %s"
  local link = msg:match(pattern(you))
  if link then return UnitName("player"), link end
  -- A client whose strings use positions ("%2$s ... %1$s") is not read by the plain patterns: the captures are
  -- told apart afterwards instead (the link has |H, the name does not). Plain "%s" strings never take this path.
  if type(LOOT_ROLL_YOU_WON) == "string" and LOOT_ROLL_YOU_WON:find("%%%d+%$") then
    local l = pick(msg:match(anyPattern(LOOT_ROLL_YOU_WON)))
    if l then return UnitName("player"), l end
  end
  local who, item = msg:match(pattern(LOOT_ROLL_WON or "%s won: %s"))
  if who then return who, item end
  if type(LOOT_ROLL_WON) == "string" and LOOT_ROLL_WON:find("%%%d+%$") then
    local l, w = pick(msg:match(anyPattern(LOOT_ROLL_WON)))
    if l and w then return w, l end
  end
  for _, key in ipairs({ "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", "LOOT_ROLL_YOU_WON_NO_SPAM_DE" }) do
    local fmt = _G[key]
    if type(fmt) == "string" then
      local l = pick(msg:match(anyPattern(fmt)))
      if l then return UnitName("player"), l end
    end
  end
  for _, key in ipairs({ "LOOT_ROLL_WON_NO_SPAM_NEED", "LOOT_ROLL_WON_NO_SPAM_GREED", "LOOT_ROLL_WON_NO_SPAM_DE" }) do
    local fmt = _G[key]
    if type(fmt) == "string" then
      local l, w = pick(msg:match(anyPattern(fmt)))
      if l and w then return w, l end
    end
  end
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

function R.Zone()
  local inInstance = IsInInstance()
  return (inInstance and (GetRealZoneText and GetRealZoneText() or GetZoneText())) or (IsInGroup() and "Group" or nil)
end

-- The last saved run, but only while it is still the run you are in.
function R.LastIfCurrent()
  local run = R.db.runs[#R.db.runs]
  local zone = R.Zone()
  if not run or not zone or run.zone ~= zone or time() - run.last > 2 * 3600 then return nil, run end
  return run
end

function R.Current()
  local zone = R.Zone()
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

-- One chat line (255 at most): the players with the most items first, then "and N more".
function R.ShareText(run)
  local order, by = R.ByPlayer(run)
  local head = string.format("Loot this run (%s): ", run.zone)
  local parts, text = {}, nil
  for i, who in ipairs(order) do
    local short = who:match("^([^%-]+)") or who
    parts[#parts + 1] = string.format("%s %d", short, #by[who])
    local rest = #order - i
    local candidate = head .. table.concat(parts, ", ") .. (rest > 0 and (", and " .. rest .. " more") or "")
    if #candidate > 255 then
      parts[#parts] = nil
      local more = #order - #parts
      text = head .. table.concat(parts, ", ") .. ", and " .. more .. " more"
      break
    end
    text = candidate
  end
  if #text > 255 then text = text:sub(1, 255) end
  return text
end

local function help() print_("/won  this run by player  ·  /won <name>  what they won with you  ·  /won runs  ·  /won share  post this run to your group  ·  /won clear  ·  /won live on|off|auto  the live roll panel") end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd = text:lower()
  local last, previous = R.LastIfCurrent()
  if cmd == "help" then help()
  elseif cmd == "clear" then R.db.runs = {}; print_("Cleared all runs.")
  elseif cmd == "runs" then
    if #R.db.runs == 0 then print_("No runs yet."); return end
    for i = #R.db.runs, math.max(1, #R.db.runs - 9), -1 do
      local r = R.db.runs[i]
      print_(string.format("   %s, %s: %d item%s", r.zone, date("%m-%d %H:%M", r.start), #r.wins, #r.wins == 1 and "" or "s"))
    end
  elseif cmd == "live" or cmd:match("^live%s") then
    if R.Live then R.Live.Slash(text:sub(5)) end
  elseif cmd == "share" then
    if not IsInGroup() then print_("You are not in a group."); return end
    if not last or #last.wins == 0 then print_("Nothing won in this run yet."); return end
    if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown then
      local okL, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
      if okL and locked == true then print_("Chat is locked right now (an encounter or a match is running); nothing was sent."); return end
    end
    local channel = "PARTY"
    if IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) then channel = "INSTANCE_CHAT"
    elseif IsInRaid and IsInRaid() then channel = "RAID" end
    local okS = pcall(SendChatMessage, R.ShareText(last), channel)
    if not okS then print_("The game did not let the summary be sent.") end
  elseif cmd == "" then
    if not last or #last.wins == 0 then
      print_("Nothing won by roll in this run yet (uncommon and better).")
      if previous and #previous.wins > 0 then
        print_(("Last run: %s, %d item%s. /won runs lists them."):format(previous.zone, #previous.wins, #previous.wins == 1 and "" or "s"))
      end
      return
    end
    local order, by = R.ByPlayer(last)
    print_(string.format("%s, %d item%s:", last.zone, #last.wins, #last.wins == 1 and "" or "s"))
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

-- SavedVariables can be old or hand-edited: keep only well-formed runs and wins, in fresh tables, capped.
R.MAX_WINS = 500
function R.Clean(db)
  local out = { runs = {} }
  if type(db) ~= "table" or type(db.runs) ~= "table" then return out end
  local function n(v) if type(v) == "number" and v == v and v >= 0 and v < 1e10 then return v end end
  for _, run in ipairs(db.runs) do
    if type(run) == "table" and type(run.zone) == "string" and run.zone ~= "" then
      local start, last = n(run.start), n(run.last)
      local r = { zone = run.zone, start = start or last or 0, last = last or start or 0, wins = {} }
      if type(run.wins) == "table" then
        for _, w in ipairs(run.wins) do
          if #r.wins >= R.MAX_WINS then break end
          if type(w) == "table" and type(w.who) == "string" and w.who ~= "" and type(w.link) == "string" and w.link ~= "" then
            r.wins[#r.wins + 1] = { who = w.who, link = w.link, t = n(w.t) or r.last }
          end
        end
      end
      out.runs[#out.runs + 1] = r
    end
  end
  while #out.runs > R.MAX_RUNS do table.remove(out.runs, 1) end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function R.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "ROLLBOOK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function R.Init()
  RollbookDB = R.Clean(RollbookDB)
  R.db = RollbookDB
  -- /rollbook always; the short /won only when nothing else uses it
  SLASH_ROLLBOOK1 = "/rollbook"
  if SLASH_ROLLBOOK2 == "/won" or R.SlashFree("/won") then SLASH_ROLLBOOK2 = "/won" else SLASH_ROLLBOOK2 = nil end
  SlashCmdList.ROLLBOOK = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_LOOT" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
