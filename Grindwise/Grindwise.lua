-- Grindwise: which creature gives the most experience per minute at my level?
-- Each kill's experience is read from the game's own "X dies, you gain N experience" message, and the fight time is
-- measured from when you targeted it alive to its death. Stored per creature and per your level, account-wide.
-- /grind ranks creatures by experience per minute of fighting and says how many kills are left to your next level.
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Grindwise = {}
local G = Grindwise
G.VERSION = "0.1.1"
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

function G.Parse(msg)
  local name, xp = msg:match(G.Pattern())
  if name then return name, tonumber(xp) end
end

function G.OnTarget()
  if UnitExists("target") and not UnitIsDead("target") and not UnitIsPlayer("target") and UnitCanAttack("player", "target") then
    local name = UnitName("target")
    if name and not engaged[name] then engaged[name] = GetTime() end
  end
end

function G.OnKill(name, xp)
  local plevel = UnitLevel("player")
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

function G.Left()
  if not UnitXP then return nil end
  return UnitXPMax("player") - UnitXP("player")
end

function G.Line(s, left)
  local kills = left and string.format(", %d kills to level", math.ceil(left / s.xp)) or ""
  local pm = s.perMin and string.format(", %d xp/min (%ds fights)", math.floor(s.perMin + 0.5), math.floor(s.fight + 0.5)) or ""
  return string.format("%s: %d xp%s%s", s.name, math.floor(s.xp + 0.5), pm, kills)
end

local function help() print_("/grind  best creatures at your level  ·  /grind <creature>  its numbers  ·  /grind forget") end

function G.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd = text:lower()
  local plevel = UnitLevel("player")
  if cmd == "help" then help()
  elseif cmd == "forget" then G.db.mobs = {}; print_("Forgot all kills.")
  elseif cmd == "" then
    local list = G.Ranking(plevel)
    if #list == 0 then print_(string.format("No kills recorded at level %d yet.", plevel)); return end
    local left = G.Left()
    print_(string.format("Level %d%s, best per minute of fighting:", plevel, left and string.format(", %d xp to go", left) or ""))
    for i, s in ipairs(list) do
      if i > 8 then break end
      print_("   " .. G.Line(s, left) .. (s.zone and (" · " .. s.zone) or ""))
    end
  else
    local found
    for name in pairs(G.db.mobs) do if name:lower():find(cmd, 1, true) then found = name; break end end
    if not found then print_("No kills of \"" .. text .. "\" recorded."); return end
    local s = G.At(found, plevel)
    if s then print_(G.Line(s, G.Left()) .. string.format(" (%d kills at level %d)", s.kills, s.level))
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
  elseif e == "CHAT_MSG_COMBAT_XP_GAIN" then
    local name, xp = G.Parse(a1 or "")
    if name then G.OnKill(name, xp) end
  elseif e == "PLAYER_REGEN_ENABLED" then
    -- Out of combat: forget fights that did not end in a kill.
    for k in pairs(engaged) do engaged[k] = nil end
    G.OnTarget()
  end
end

function G.Init()
  GrindwiseDB = GrindwiseDB or {}
  for k, v in pairs(defaults) do if GrindwiseDB[k] == nil then GrindwiseDB[k] = (type(v) == "table") and {} or v end end
  G.db = GrindwiseDB
  SLASH_GRINDWISE1 = "/grind"; SLASH_GRINDWISE2 = "/grindwise"
  SlashCmdList.GRINDWISE = G.Slash
end

G.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_TARGET_CHANGED", "CHAT_MSG_COMBAT_XP_GAIN", "PLAYER_REGEN_ENABLED" }) do G.frame:RegisterEvent(e) end
G.frame:SetScript("OnEvent", G.OnEvent)
