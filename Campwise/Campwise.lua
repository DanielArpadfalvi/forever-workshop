-- Campwise: am I logging out in the right place?
-- When you start to log out or quit, Campwise tells you in one line whether you are in an inn or a city (resting) and
-- how long until your rested experience is full: 5% of a level per 8 hours in an inn, four times slower outside.
-- If you are outside, there is still time to cancel and walk to the inn. Nothing is cancelled or sent for you.
Campwise = {}
-- 12.x moved this to GameRulesUtil; the global is the classic path.
local function AtMaxLevel()
  local f = (GameRulesUtil and GameRulesUtil.IsPlayerAtEffectiveMaxLevel) or IsPlayerAtEffectiveMaxLevel
  if not f then return false end
  local ok, r = pcall(f)
  if not ok or (issecretvalue and issecretvalue(r)) then return false end
  return r and true or false
end

local C = Campwise
C.VERSION = "0.1.5"
C.RATE = 0.05 / (8 * 3600)    -- share of a level per second while resting
C.CAP = 1.5                   -- rested experience caps at one and a half levels

local defaults = { notify = true }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd0a060Campwise|r " .. msg) end
C.print = print_

local function span(s)
  s = math.max(0, s)
  if s >= 86400 then
    local d = s / 86400
    return d >= 10 and string.format("%d days", math.floor(d + 0.5)) or string.format("%.1f days", d)
  end
  local h = math.max(1, math.floor(s / 3600 + 0.5))
  return h == 1 and "1 hour" or string.format("%d hours", h)
end
C.Span = span

-- percent of the cap now, seconds to full when resting, seconds to full outside.
-- nil plus a reason when there is nothing to show: "max" (max level), "disabled" (XP turned off), "unknown" (unreadable).
function C.Rested()
  local max = UnitXPMax("player") or 0
  local level = UnitLevel("player") or 0
  -- the 12.x client can report the expansion's level cap, not the 60 of this realm: ask whether XP still counts
  if AtMaxLevel() then return nil, "max" end
  if IsXPUserDisabled and IsXPUserDisabled() then return nil, "disabled" end
  -- this realm's cap is 60 even when the client reports a higher one
  local maxLevel = math.min((GetMaxPlayerLevel and GetMaxPlayerLevel()) or 60, 60)
  if type(level) ~= "number" or (issecretvalue and issecretvalue(level)) then return nil, "unknown" end
  if level >= maxLevel then return nil, "max" end
  if type(max) ~= "number" or (issecretvalue and issecretvalue(max)) or max <= 0 then return nil, "unknown" end
  local rested = GetXPExhaustion and GetXPExhaustion() or 0
  if type(rested) ~= "number" or (issecretvalue and issecretvalue(rested)) then return nil, "unknown" end
  local cap = max * C.CAP
  local missing = math.max(0, cap - rested)
  local inside = missing / (max * C.RATE)
  -- rounded down: 99.9% is not "already full"
  return math.min(100, math.floor(rested / cap * 100)), inside, inside * 4
end

function C.Text()
  local pct, inside, outside = C.Rested()
  if not pct then return nil, inside end
  if pct >= 100 then return "Rested experience is already full." end
  if IsResting and IsResting() then
    return string.format("Resting here (inn or city): rested %d%% of full, full in about %s.", pct, span(inside))
  end
  return string.format("|cffff9040Not in an inn or city|r: rested %d%%, full in about %s here, %s in an inn. Cancel the logout to walk there.", pct, span(outside), span(inside))
end

function C.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then C.Init()
  elseif e == "PLAYER_CAMPING" or e == "PLAYER_QUITING" then
    if C.db.notify and not C.IsPaused() then local t = C.Text(); if t then print_(t) end end
  end
end

-- /rested is claimed only when no other addon has it; /campwise always works.
C.CMD = "/campwise"
local function help() local c = C.CMD; print_(c .. "  rested experience and where you stand  ·  " .. c .. " notify on|off  ·  " .. c .. " off|on  pause or resume on this character") end

C.WHY = {
  max = "At max level rested experience does not matter.",
  disabled = "Experience gain is turned off on this character.",
  unknown = "Rested experience cannot be read right now. Try again in a moment.",
}

-- Paused per character: no logout note at all.
function C.IsPaused() return CampwiseCharDB and CampwiseCharDB.paused == true end

function C.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then
    CampwiseCharDB = CampwiseCharDB or {}; CampwiseCharDB.paused = true; print_("paused on this character; " .. C.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    CampwiseCharDB = CampwiseCharDB or {}; CampwiseCharDB.paused = nil; print_("on: the logout note is back.")
  elseif cmd == "" and C.IsPaused() then print_("paused – " .. C.CMD .. " on to resume")
  elseif cmd == "notify" then C.db.notify = arg ~= "off"; print_("Logout note " .. (C.db.notify and "on" or "off"))
  elseif cmd == "" then local t, why = C.Text(); print_(t or C.WHY[why] or C.WHY.unknown)
  else help() end
end

-- Is a slash command free (not used by the game or another addon)?
function C.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= C.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "CAMPWISE" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function C.Init()
  if type(CampwiseDB) ~= "table" then CampwiseDB = {} end
  for k, v in pairs(defaults) do if type(CampwiseDB[k]) ~= type(v) then CampwiseDB[k] = v end end
  if CampwiseCharDB ~= nil and type(CampwiseCharDB) ~= "table" then CampwiseCharDB = nil end
  C.db = CampwiseDB
  C.frame:RegisterEvent("PLAYER_CAMPING"); C.frame:RegisterEvent("PLAYER_QUITING")
  SLASH_CAMPWISE1 = "/campwise"
  if SLASH_CAMPWISE2 == "/rested" or C.SlashFree("/rested") then SLASH_CAMPWISE2 = "/rested"; C.CMD = "/rested" end
  SlashCmdList.CAMPWISE = C.Slash
end

C.frame = CreateFrame("Frame")
C.frame:RegisterEvent("PLAYER_LOGIN")
C.frame:SetScript("OnEvent", C.OnEvent)
