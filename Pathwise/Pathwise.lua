-- Pathwise: how long does it take to get there?
-- Every time you move from one place (subzone) to the next, the travel time is stored, on foot or mounted. Hearthstones,
-- portals, flights, ghost runs and long breaks are left out. /path <place> then finds the quickest known route from
-- where you are and estimates the time. Learned from your own travel, account-wide.
Pathwise = {}
local P = Pathwise
P.VERSION = "0.1.1"
P.MIN_SECS, P.MAX_SECS = 3, 900
P.MAX_SPEED = 40        -- yards per second; faster than this was a teleport
P.MOUNT_FACTOR = 1.6    -- mounted is this much faster when only the other mode is known

local defaults = { edges = {}, places = {} }
local cur              -- { place, t, x, y, inst, mode, mixed }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff80c0e0Pathwise|r " .. msg) end
P.print = print_

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function str(v) if type(v) == "string" and not secret(v) then return v end end

function P.Place()
  local zone = str(GetZoneText()) or "?"
  local sub = GetSubZoneText and str(GetSubZoneText()) or ""
  if sub == "" or sub == zone then return zone, zone end
  return zone .. " / " .. sub, zone
end

local function pos()
  if UnitPosition then
    local ok, y, x, _, inst = pcall(UnitPosition, "player")
    -- in instances and some areas the position is hidden (nil or a secret value)
    if ok and type(y) == "number" and type(x) == "number" and not secret(y) and not secret(x) then
      if secret(inst) then inst = nil end
      return x, y, inst
    end
  end
end

function P.Mode() return (IsMounted and IsMounted()) and "mount" or "foot" end

local function blocked()
  return (UnitOnTaxi and UnitOnTaxi("player")) or (UnitIsGhost and UnitIsGhost("player")) or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player"))
end

-- Record the leg just finished; returns true if it was stored.
-- A leg is the time from entering the previous place to entering this one. Legs that started during a flight, as a
-- ghost or right after a loading screen are not stored.
function P.Arrive(now)
  now = now or GetTime()
  local place, zone = P.Place()
  P.db.places[place] = zone
  local x, y, inst = pos()
  local prev = cur
  local skip = P.skip
  P.skip = nil
  if prev and prev.place == place and not skip then return false end
  local mode = P.Mode()
  cur = { place = place, t = now, x = x, y = y, inst = inst, tainted = skip or blocked(), mode = mode }
  if not prev or skip or prev.tainted or blocked() then return false end
  -- mounted for part of the leg only (mounted up, got off, changed form): neither time is right
  if prev.mixed or (prev.mode and prev.mode ~= mode) then return false end
  local secs = now - prev.t
  if secs < P.MIN_SECS or secs > P.MAX_SECS then return false end
  if prev.x and x then
    if prev.inst ~= inst then return false end
    local d = math.sqrt((x - prev.x) ^ 2 + (y - prev.y) ^ 2)
    if d / secs > P.MAX_SPEED then return false end
  end
  P.db.edges[prev.place] = P.db.edges[prev.place] or {}
  local e = P.db.edges[prev.place][place] or {}
  P.db.edges[prev.place][place] = e
  local m = e[mode] or { n = 0, sum = 0 }
  e[mode] = m
  m.n, m.sum = m.n + 1, m.sum + secs
  m.best = math.min(m.best or secs, secs)
  return true
end

-- Cost of a leg in the given mode, converting from the other mode if needed.
function P.Cost(e, mode)
  local m = e[mode]
  if m and m.n > 0 then return m.sum / m.n end
  local o = e[mode == "mount" and "foot" or "mount"]
  if not o or o.n == 0 then return nil end
  local avg = o.sum / o.n
  return mode == "mount" and avg / P.MOUNT_FACTOR or avg * P.MOUNT_FACTOR
end

-- Quickest known route (Dijkstra). Returns total seconds and the list of places, or nil.
function P.Route(from, to, mode)
  local dist, prev, done = { [from] = 0 }, {}, {}
  while true do
    local u, best
    for p, d in pairs(dist) do if not done[p] and (not best or d < best) then u, best = p, d end end
    if not u then return nil end
    if u == to then break end
    done[u] = true
    for v, e in pairs(P.db.edges[u] or {}) do
      local c = P.Cost(e, mode)
      if c and (not dist[v] or best + c < dist[v]) then dist[v], prev[v] = best + c, u end
    end
  end
  local path, p = {}, to
  while p do table.insert(path, 1, p); p = prev[p] end
  return dist[to], path
end

function P.Find(text)
  text = text:lower()
  local hit
  for place in pairs(P.db.places) do
    local l = place:lower()
    if l == text then return place end
    local sub = l:match(" / (.+)$")
    if sub == text then return place end
    if not hit and l:find(text, 1, true) then hit = place end
  end
  return hit
end

local function mmss(s)
  s = math.floor(s + 0.5)
  if s < 60 then return s .. "s" end
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end
P.Time = mmss

local function short(place) return place:match(" / (.+)$") or place end

local function help() print_("/path <place>  quickest known route from here  ·  /path places  known places in this zone  ·  /path forget") end

function P.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd = text:lower()
  if cmd == "" or cmd == "help" then help()
  elseif cmd == "forget" then P.db.edges, P.db.places = {}, {}; print_("Forgot all routes.")
  elseif cmd == "places" then
    local zone = str(GetZoneText()) or "?"
    local list = {}
    for place, z in pairs(P.db.places) do if z == zone then list[#list + 1] = short(place) end end
    table.sort(list)
    print_(#list > 0 and (zone .. ": " .. table.concat(list, ", ")) or ("No places known in " .. tostring(zone) .. " yet."))
  else
    local to = P.Find(text)
    if not to then print_("Unknown place \"" .. text .. "\". Places are learned when you travel through them."); return end
    local from = P.Place()
    if from == to then print_("You are there."); return end
    local mode = P.Mode()
    local total, path = P.Route(from, to, mode)
    if not total then print_(string.format("No known route from %s to %s yet.", short(from), short(to))); return end
    local names = {}
    for _, p in ipairs(path) do names[#names + 1] = short(p) end
    print_(string.format("%s: about |cffffffff%s|r %s", short(to), mmss(total), mode == "mount" and "mounted" or "on foot"))
    print_("   " .. table.concat(names, " > "))
  end
end

function P.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then P.Init()
  elseif not P.db then return
  elseif e == "PLAYER_MOUNT_DISPLAY_CHANGED" or e == "UPDATE_SHAPESHIFT_FORM" then
    if cur and cur.mode ~= P.Mode() then cur.mixed = true end
  elseif e == "ZONE_CHANGED" or e == "ZONE_CHANGED_INDOORS" or e == "ZONE_CHANGED_NEW_AREA" then P.Arrive()
  elseif e == "PLAYER_ENTERING_WORLD" then P.skip = true; P.Arrive()
  end
end

function P.Init()
  PathwiseDB = PathwiseDB or {}
  for k, v in pairs(defaults) do if PathwiseDB[k] == nil then PathwiseDB[k] = (type(v) == "table") and {} or v end end
  P.db = PathwiseDB
  SLASH_PATHWISE1 = "/path"; SLASH_PATHWISE2 = "/pathwise"
  SlashCmdList.PATHWISE = P.Slash
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do P.frame:RegisterEvent(e) end
-- not every client has these; a missing one must not stop the addon
for _, e in ipairs({ "PLAYER_MOUNT_DISPLAY_CHANGED", "UPDATE_SHAPESHIFT_FORM" }) do pcall(P.frame.RegisterEvent, P.frame, e) end
P.frame:SetScript("OnEvent", P.OnEvent)
