-- Pathwise: how long does it take to get there?
-- Every time you move from one place (subzone) to the next, the travel time is stored, on foot or mounted. Hearthstones,
-- portals, flights, ghost runs and long breaks are left out. /path <place> then finds the quickest known route from
-- where you are and estimates the time. Learned from your own travel, account-wide.
Pathwise = {}
local P = Pathwise
P.VERSION = "0.1.3"
P.MIN_SECS, P.MAX_SECS = 3, 900
P.MAX_SPEED = 40        -- yards per second; faster than this was a teleport
P.MOUNT_FACTOR = 1.6    -- mounted is this much faster when only the other mode is known
P.MIN_SPEED = 1.5       -- yards per second; slower than this in a straight line was not just travel
-- travel/cat/ghost wolf/aquatic forms and speed aspects: faster than on foot, not stored
P.FAST_FORMS = { [1] = true, [3] = true, [4] = true, [16] = true, [27] = true, [29] = true }
P.FAST_AURAS = { 5118, 13159 }   -- Aspect of the Cheetah, Aspect of the Pack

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

local function fast()
  local ok, form = pcall(function() return GetShapeshiftFormID and GetShapeshiftFormID() end)
  if ok and type(form) == "number" and not secret(form) and P.FAST_FORMS[form] then return true end
  local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
  if get then
    for _, id in ipairs(P.FAST_AURAS) do
      local ok2, aura = pcall(get, id)
      if ok2 and aura ~= nil and not secret(aura) then return true end
    end
  end
  return false
end

-- "mount", "foot", or "fast" (a speed form or aspect: such legs are not stored)
function P.Mode()
  local ok, m = pcall(function() return IsMounted and IsMounted() end)
  if ok and m == true then return "mount" end
  if fast() then return "fast" end
  return "foot"
end

-- Fighting, looting, talking to someone or reading a quest in a place: that leg is not travel time.
function P.Busy() if cur then cur.busy = true end end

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
  if prev.mixed or (prev.mode and prev.mode ~= mode) or mode == "fast" or prev.busy then return false end
  local secs = now - prev.t
  if secs < P.MIN_SECS or secs > P.MAX_SECS then return false end
  if prev.x and x then
    if prev.inst ~= inst then return false end
    local d = math.sqrt((x - prev.x) ^ 2 + (y - prev.y) ^ 2)
    if d / secs > P.MAX_SPEED then return false end
    if d / secs < P.MIN_SPEED then return false end   -- stood around or went in and back out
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
  -- the mean, but one slow trip (a detour, a chat) must not make a leg look far longer than it usually takes
  local function typical(s) local avg = s.sum / s.n; if s.best then avg = math.min(avg, s.best * 1.5) end; return avg end
  if m and m.n > 0 then return typical(m) end
  local o = e[mode == "mount" and "foot" or "mount"]
  if not o or o.n == 0 then return nil end
  local avg = typical(o)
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

-- exact place or subzone name; else partial matches: the shortest if they are all in one zone, else nil and the list
function P.Find(text)
  text = text:lower()
  local hits = {}
  for place in pairs(P.db.places) do
    local l = place:lower()
    if l == text then return place end
    local sub = l:match(" / (.+)$")
    if sub == text then return place end
    if l:find(text, 1, true) then hits[#hits + 1] = place end
  end
  if #hits == 0 then return nil end
  table.sort(hits, function(a, b) if #a ~= #b then return #a < #b end return a < b end)
  local zone = P.db.places[hits[1]]
  for _, h in ipairs(hits) do if P.db.places[h] ~= zone then return nil, hits end end
  return hits[1]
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
    local to, several = P.Find(text)
    if several then
      local names = {}
      for i = 1, math.min(#several, 8) do names[i] = several[i] end
      print_("Which one? " .. table.concat(names, ", ") .. (#several > 8 and (", +" .. (#several - 8) .. " more") or ""))
      return
    end
    if not to then print_("Unknown place \"" .. text .. "\". Places are learned when you travel through them."); return end
    local from = P.Place()
    if from == to then print_("You are there."); return end
    local mode = P.Mode() == "mount" and "mount" or "foot"
    local total, path = P.Route(from, to, mode)
    if not total then print_(string.format("No known route from %s to %s yet.", short(from), short(to))); return end
    local names = {}
    for _, p in ipairs(path) do names[#names + 1] = short(p) end
    print_(string.format("%s: about |cffffffff%s|r %s", short(to), mmss(total), mode == "mount" and "mounted" or "on foot"))
    print_("   " .. table.concat(names, " > "))
  end
end

function P.OnEvent(_, e, unit)
  if e == "PLAYER_LOGIN" then P.Init()
  elseif not P.db then return
  elseif e == "PLAYER_MOUNT_DISPLAY_CHANGED" or e == "UPDATE_SHAPESHIFT_FORM" or (e == "UNIT_AURA" and unit == "player") then
    if cur and cur.mode ~= P.Mode() then cur.mixed = true end
  elseif e == "PLAYER_REGEN_DISABLED" or e == "LOOT_OPENED" or e == "GOSSIP_SHOW" or e == "QUEST_DETAIL"
    or e == "QUEST_COMPLETE" or e == "MERCHANT_SHOW" or e == "TAXIMAP_OPENED" then P.Busy()
  elseif e == "ZONE_CHANGED" or e == "ZONE_CHANGED_INDOORS" or e == "ZONE_CHANGED_NEW_AREA" then P.Arrive()
  elseif e == "PLAYER_ENTERING_WORLD" then P.skip = true; P.Arrive()
  end
end

-- Saved data from an older version or a hand-edited file: keep only well-formed entries (a broken one would raise an
-- error on every /path and on arriving in that place).
local function leg(m)
  if type(m) ~= "table" or type(m.n) ~= "number" or type(m.sum) ~= "number" then return nil end
  if m.n < 1 or m.n ~= m.n or m.sum ~= m.sum or m.sum <= 0 or m.n > 1e6 then return nil end
  local out = { n = math.floor(m.n), sum = m.sum }
  if type(m.best) == "number" and m.best == m.best and m.best > 0 then out.best = m.best end
  return out
end
function P.Sanitize(db)
  local out = { edges = {}, places = {} }
  if type(db) ~= "table" then return out end
  if type(db.places) == "table" then
    for place, zone in pairs(db.places) do
      if type(place) == "string" and type(zone) == "string" then out.places[place] = zone end
    end
  end
  if type(db.edges) == "table" then
    for from, list in pairs(db.edges) do
      if type(from) == "string" and type(list) == "table" then
        for to, e in pairs(list) do
          if type(to) == "string" and type(e) == "table" then
            local foot, mount = leg(e.foot), leg(e.mount)
            if foot or mount then
              out.edges[from] = out.edges[from] or {}
              out.edges[from][to] = { foot = foot, mount = mount }
            end
          end
        end
      end
    end
  end
  return out
end

-- "/path" only when no other addon uses it; "/pathwise" always.
function P.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.PATHWISE then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "PATHWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function P.Init()
  PathwiseDB = P.Sanitize(PathwiseDB)
  P.db = PathwiseDB
  SlashCmdList.PATHWISE = P.Slash
  SLASH_PATHWISE1 = "/pathwise"
  if not P.SlashTaken("/path") then SLASH_PATHWISE2 = "/path" end
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" }) do P.frame:RegisterEvent(e) end
-- not every client has these; a missing one must not stop the addon
for _, e in ipairs({ "PLAYER_MOUNT_DISPLAY_CHANGED", "UPDATE_SHAPESHIFT_FORM", "UNIT_AURA", "PLAYER_REGEN_DISABLED", "LOOT_OPENED",
  "GOSSIP_SHOW", "QUEST_DETAIL", "QUEST_COMPLETE", "MERCHANT_SHOW", "TAXIMAP_OPENED" }) do pcall(P.frame.RegisterEvent, P.frame, e) end
P.frame:SetScript("OnEvent", P.OnEvent)
