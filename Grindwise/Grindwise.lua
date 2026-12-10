-- Grindwise: which creature gives the most experience per minute at my level?
-- Each kill's experience is read from the game's own "X dies, you gain N experience" message, and the fight time is
-- measured from when you targeted it alive to its death. Stored per creature and per your level, account-wide.
-- /grind ranks creatures by experience per minute of fighting and says how many kills are left to your next level.
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
-- 12.x moved this to GameRulesUtil; the global is the classic path. Forever's cap is 60 even where the engine says 80.
local LEVEL_CAP = 60
local function AtMaxLevel()
  local okl, lvl = pcall(UnitLevel, "player")
  if okl and type(lvl) == "number" and not (issecretvalue and issecretvalue(lvl)) and lvl >= LEVEL_CAP then return true end
  local f = (GameRulesUtil and GameRulesUtil.IsPlayerAtEffectiveMaxLevel) or IsPlayerAtEffectiveMaxLevel
  if not f then return false end
  local ok, r = pcall(f)
  if not ok or (issecretvalue and issecretvalue(r)) then return false end
  return r and true or false
end

local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Grindwise = {}
local G = Grindwise
G.VERSION = "0.1.5"
G.MAX_FIGHT = 300     -- longer "fights" (you wandered off) are not timed

local defaults = { mobs = {} }
local engaged = {}    -- target name -> time you first targeted it alive

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffb0e05aGrindwise|r " .. msg) end
G.print = print_

-- Pattern from the localized format, up to the experience number: "%s dies, you gain %d experience."
function G.Pattern()
  local fmt = COMBATLOG_XPGAIN_FIRSTPERSON or "%s dies, you gain %d experience."
  local cut = fmt:find("%d", 1, true)
  local head = cut and fmt:sub(1, cut + 1) or fmt
  head = head:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  head = head:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
  return "^" .. head
end

-- The number in the message includes rested and group bonuses ("(+60 exp Rested bonus)", "+12 group bonus") and has raid
-- penalties taken off: the creature's own base experience is stored, so rested time does not make a creature look better.
function G.Parse(msg)
  local name, xp = msg:match(G.Pattern())
  xp = tonumber(xp)
  if not name or not xp then return nil end
  local rest = msg:match("%((.*)%)") or ""
  local bonus = 0
  local rested = rest:match("^%+?(%d+)")              -- first number in the brackets: the rested bonus
  if rested then bonus = bonus + tonumber(rested) end
  for n in rest:gmatch(",%s*%+(%d+)") do bonus = bonus + tonumber(n) end   -- ", +12 group bonus"
  for n in rest:gmatch("%-(%d+)") do bonus = bonus - tonumber(n) end       -- "-5 raid penalty"
  local base = xp - bonus
  if base <= 0 or base > xp * 3 then base = xp end
  return name, base, xp
end

function G.OnTarget()
  local ok, live = pcall(function()
    return UnitExists("target") and not UnitIsDead("target") and not UnitIsPlayer("target") and UnitCanAttack("player", "target")
  end)
  if not ok or hasSecret(live) or not live then return end
  -- the fight clock starts when combat does: targeting a mob and waiting for a patrol is not fight time
  if not G.inCombat then return end
  local name = UnitName("target")
  if type(name) == "string" and not hasSecret(name) and not engaged[name] then engaged[name] = GetTime() end
end

local function grouped()
  local ok, v = pcall(function() return IsInGroup and IsInGroup() end)
  return ok and not hasSecret(v) and v == true
end

-- The kill that levels you up is reported after the level changed: it is filed under the level you had when you fought it.
G.levelUp = nil
function G.OnLevelUp(newLevel)
  local old = tonumber(newLevel) and tonumber(newLevel) - 1 or ((UnitLevel("player") or 1) - 1)
  G.levelUp = { t = GetTime(), old = old }
end

function G.OnKill(name, xp)
  -- group kills give split experience: they would drag the solo numbers down
  if grouped() then engaged[name] = nil; return nil end
  local plevel = UnitLevel("player")
  if G.levelUp and GetTime() - G.levelUp.t <= 2 then plevel = G.levelUp.old; G.levelUp = nil end
  local m = G.db.mobs[name] or { at = {} }
  G.db.mobs[name] = m
  local b = m.at[plevel] or { kills = 0, xp = 0, fights = 0, secs = 0 }
  m.at[plevel] = b
  b.kills, b.xp = b.kills + 1, b.xp + xp
  local t0 = engaged[name]
  if t0 then
    local d = GetTime() - t0
    if d > 0 and d <= G.MAX_FIGHT then b.fights, b.secs = b.fights + 1, b.secs + d end
    engaged[name] = nil
  end
  m.zone = GetZoneText and GetZoneText() or m.zone
  return b
end

-- Stats for a creature at a player level (falls back to one level below).
function G.At(name, plevel)
  local m = G.db.mobs[name]
  if not m then return nil end
  local b, used = m.at[plevel], plevel
  if not b then b, used = m.at[plevel - 1], plevel - 1 end
  if not b or b.kills == 0 then return nil end
  local per = b.xp / b.kills
  local perMin = b.fights > 0 and per / (b.secs / b.fights) * 60 or nil
  return { name = name, xp = per, perMin = perMin, kills = b.kills, fight = b.fights > 0 and b.secs / b.fights or nil, level = used, zone = m.zone }
end

function G.Ranking(plevel)
  local out = {}
  for name in pairs(G.db.mobs) do
    local s = G.At(name, plevel)
    if s then out[#out + 1] = s end
  end
  table.sort(out, function(a, b)
    if (a.perMin ~= nil) ~= (b.perMin ~= nil) then return a.perMin ~= nil end
    if a.perMin and b.perMin and a.perMin ~= b.perMin then return a.perMin > b.perMin end
    return a.xp > b.xp
  end)
  return out
end

-- Experience to the next level; nil at the level cap or when experience is turned off.
function G.Left()
  if not UnitXP or not UnitXPMax then return nil end
  if AtMaxLevel() then return nil end
  if IsXPUserDisabled and IsXPUserDisabled() then return nil end
  local max, cur = UnitXPMax("player"), UnitXP("player")
  if hasSecret(max, cur) or type(max) ~= "number" or type(cur) ~= "number" or max <= 0 then return nil end
  return math.max(max - cur, 0)
end

-- A creature by name: an exact name first; several partial matches are listed rather than one picked at random.
function G.Find(text)
  text = text:lower()
  for name in pairs(G.db.mobs) do if name:lower() == text then return name end end
  local found = {}
  for name in pairs(G.db.mobs) do if name:lower():find(text, 1, true) then found[#found + 1] = name end end
  table.sort(found)
  if #found == 1 then return found[1] end
  return nil, found
end

local function plural(n, one, many) return string.format("%d %s", n, n == 1 and one or many) end
G.plural = plural

function G.Line(s, left)
  local kills = left and (", " .. plural(math.ceil(left / s.xp), "kill", "kills") .. " to level") or ""
  local pm = s.perMin and string.format(", %d xp/min (%ds fights)", math.floor(s.perMin + 0.5), math.floor(s.fight + 0.5)) or ""
  return string.format("%s: %d xp%s%s", s.name, math.floor(s.xp + 0.5), pm, kills)
end

local function help() print_((("/grind  best creatures at your level  ·  /grind <creature>  its numbers  ·  /grind forget <creature>|all"):gsub("/grind", G.CMD or "/grind"))) end

function G.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd = text:lower()
  local plevel = UnitLevel("player")
  if cmd == "help" then help()
  elseif cmd == "forget all" then G.db.mobs = {}; print_("Forgot all kills.")
  elseif cmd == "forget" then print_((("Forget what? /grind forget <creature>, or /grind forget all for everything."):gsub("/grind", G.CMD or "/grind")))
  elseif cmd:match("^forget ") then
    local found, several = G.Find(text:sub(8))
    if found then G.db.mobs[found] = nil; print_("Forgot " .. found .. ".")
    elseif several and #several > 1 then print_("Which one? " .. table.concat(several, ", "))
    else print_("No kills of \"" .. text:sub(8) .. "\" recorded.") end
  elseif cmd == "" then
    local list = G.Ranking(plevel)
    if #list == 0 and not G.Left() and AtMaxLevel() then
      print_("You are at the level cap: no experience to track.")
      return
    end
    if #list == 0 then print_(string.format("No kills recorded at level %d yet.", plevel)); return end
    local left = G.Left()
    print_(string.format("Level %d%s, best per minute of fighting:", plevel, left and string.format(", %d xp to go", left) or ""))
    for i, s in ipairs(list) do
      if i > 8 then break end
      print_("   " .. G.Line(s, left) .. (s.zone and (" · " .. s.zone) or ""))
    end
  else
    local found, several = G.Find(text)
    if not found and several and #several > 1 then
      if #several > 8 then several = { unpack(several, 1, 8) }; several[9] = "..." end
      print_("Which one? " .. table.concat(several, ", "))
      return
    end
    if not found then print_("No kills of \"" .. text .. "\" recorded."); return end
    local s = G.At(found, plevel)
    if s then print_(G.Line(s, G.Left()) .. string.format(" (%s at level %d)", plural(s.kills, "kill", "kills"), s.level))
    else
      local levels = {}
      for l in pairs(G.db.mobs[found].at) do levels[#levels + 1] = l end
      table.sort(levels)
      print_(string.format("%s: no kills near level %d; recorded at levels %s.", found, plevel, table.concat(levels, ", ")))
    end
  end
end

function G.OnEvent(_, e, a1)
  if hasSecret(a1) then return end
  if e == "PLAYER_LOGIN" then G.Init()
  elseif e == "PLAYER_TARGET_CHANGED" then G.OnTarget()
  elseif e == "PLAYER_LEVEL_UP" then G.OnLevelUp(a1)
  elseif e == "CHAT_MSG_COMBAT_XP_GAIN" then
    local name, xp = G.Parse(a1 or "")
    if name then G.OnKill(name, xp) end
  elseif e == "PLAYER_REGEN_ENABLED" then
    -- Out of combat: forget fights that did not end in a kill.
    for k in pairs(engaged) do engaged[k] = nil end
    G.inCombat = false
  elseif e == "PLAYER_REGEN_DISABLED" then
    G.inCombat = true
    G.OnTarget()
  end
end

-- Saved kills, cleaned into a fresh table: creature name -> level 1-60 -> whole, non-negative counts.
local function count(v) if type(v) == "number" and v == v and v >= 0 and v < 2^31 then return v end end
function G.Clean(mobs)
  local out = {}
  if type(mobs) ~= "table" then return out end
  for name, m in pairs(mobs) do
    if type(name) == "string" and name ~= "" and type(m) == "table" and type(m.at) == "table" then
      local at = {}
      for lvl, b in pairs(m.at) do
        if type(lvl) == "number" and lvl >= 1 and lvl <= LEVEL_CAP and lvl == math.floor(lvl) and type(b) == "table" then
          local kills, xp, fights, secs = count(b.kills), count(b.xp), count(b.fights), count(b.secs)
          if kills and xp and fights and secs and kills >= 1 and xp > 0 then
            kills, fights = math.floor(kills), math.floor(fights)
            if fights == 0 or secs <= 0 then fights, secs = 0, 0 end
            at[lvl] = { kills = kills, xp = xp, fights = fights, secs = secs }
          end
        end
      end
      if next(at) then out[name] = { at = at, zone = type(m.zone) == "string" and m.zone or nil } end
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function G.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= G.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "GRINDWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function G.Init()
  if type(GrindwiseDB) ~= "table" then GrindwiseDB = {} end
  for k, v in pairs(defaults) do if GrindwiseDB[k] == nil then GrindwiseDB[k] = (type(v) == "table") and {} or v end end
  GrindwiseDB.mobs = G.Clean(GrindwiseDB.mobs)
  G.db = GrindwiseDB
  -- /grindwise always; the short /grind only when nothing else uses it
  SLASH_GRINDWISE1 = "/grindwise"
  if G.SlashFree("/grind") then SLASH_GRINDWISE2 = "/grind"; G.CMD = "/grind" else SLASH_GRINDWISE2 = nil; G.CMD = "/grindwise" end
  SlashCmdList.GRINDWISE = G.Slash
end

G.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_TARGET_CHANGED", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "PLAYER_LEVEL_UP" }) do G.frame:RegisterEvent(e) end
G.frame:SetScript("OnEvent", G.OnEvent)
