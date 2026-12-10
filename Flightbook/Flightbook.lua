-- Flightbook: how long is this flight?
-- Every flight you take is timed, from take-off to landing, per route. On the flight map, hovering a destination you
-- flew to before shows the time; at take-off one line says when you will land. /fly lists the known flights from
-- where you are. Learned from your own flights, account-wide.
Flightbook = {}
local F = Flightbook
F.VERSION = "0.1.4"
F.MAX_TIMES = 3

local defaults = { announce = true, routes = {} }
local origin           -- node name at the open flight map
local pending          -- { from, to } chosen, waiting for take-off
local flight           -- { from, to, t }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff90c0ffFlightbook|r " .. msg) end
F.print = print_

-- Paused on this character: flights are still timed quietly, but no tooltip line and no take-off line.
function F.IsPaused() return type(FlightbookCharDB) == "table" and FlightbookCharDB.paused == true end

local function mmss(s)
  s = math.floor(s + 0.5)
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end
F.Time = mmss

local function str(v) if type(v) == "string" and v ~= "" and not (issecretvalue and issecretvalue(v)) then return v end end
local function nodeName(i) if TaxiNodeName then local ok, n = pcall(TaxiNodeName, i); return ok and str(n) or nil end end

function F.Known(from, to)
  local r = F.db.routes[from] and F.db.routes[from][to]
  if not r or #r == 0 then return nil end
  local sum = 0
  for _, v in ipairs(r) do sum = sum + v end
  return sum / #r, #r
end

function F.MapOpened()
  origin = nil
  for i = 1, (NumTaxiNodes and NumTaxiNodes() or 0) do
    if TaxiNodeGetType(i) == "CURRENT" then origin = nodeName(i); if origin then F.db.last = origin end end
  end
  return origin
end

function F.Chosen(index)
  if not origin then return end
  local to = nodeName(index)
  if not to then return end
  pending = { from = origin, to = to, at = GetTime() }
end

function F.TakeOff(now)
  now = now or GetTime()
  if not pending or now - pending.at > 10 then pending = nil; return nil end
  flight = { from = pending.from, to = pending.to, t = now }
  F.db.flight = flight          -- a /reload in the air goes on timing the same flight
  pending = nil
  local known = F.Known(flight.from, flight.to)
  if known and F.db.announce and not F.IsPaused() then
    print_(string.format("To %s: about %s, landing at %s.", flight.to, mmss(known), date("%H:%M", time() + math.floor(known + 0.5))))
  end
  return flight
end

function F.Land(now)
  if not flight then return nil end
  now = now or GetTime()
  local secs = now - flight.t
  local f = flight
  flight, F.db.flight = nil, nil
  origin = nil
  -- an early landing (the leave button on the 12.x bar) ends somewhere else: not this route, and not its time
  if f.early then F.db.last = nil; return nil end
  F.db.last = f.to   -- /fly now lists flights from where you landed
  if secs < 10 or secs > 1800 then return nil end
  F.db.routes[f.from] = F.db.routes[f.from] or {}
  local r = F.db.routes[f.from][f.to] or {}
  F.db.routes[f.from][f.to] = r
  table.insert(r, secs)
  while #r > F.MAX_TIMES do table.remove(r, 1) end
  return secs
end

function F.NodeEnter(button)
  if not origin or not button or not button.GetID then return end
  F.ShowNode(button:GetID())
end

local lastShown
function F.ShowNode(index)
  -- the same hover can reach us through the mixin hook and the pin's own hook: one line only
  local now = GetTime()
  if lastShown and lastShown.i == index and now - lastShown.t < 0.05 then return end
  lastShown = { i = index, t = now }
  local to = index and nodeName(index)
  if not to or not origin or F.IsPaused() then return end
  local known, n = F.Known(origin, to)
  if known and GameTooltip then
    GameTooltip:AddLine(string.format("Flight time: %s%s", mmss(known), n > 1 and string.format(" (%d flights)", n) or ""), 0.56, 0.75, 1)
    GameTooltip:Show()
  end
end

-- the command the player can type: /fly, or /flightbook when another addon owns /fly
local function c(text) return (text:gsub("/fly", F.CMD or "/fly")) end

local function help()
  print_(c("/fly  known flights from here  ·  /fly announce on|off  ·  /fly forget"))
  print_(c("/fly off  pauses Flightbook on this character (flights are still timed quietly)  ·  /fly on  resumes it"))
end

function F.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    FlightbookCharDB.paused = true; print_(c("Paused on this character. /fly on to resume."))
  elseif cmd == "on" or cmd == "resume" then
    FlightbookCharDB.paused = nil; print_("On again for this character.")
  elseif cmd == "" and F.IsPaused() then print_(c("paused – /fly on to resume (/fly list still lists flights)"))
  elseif cmd == "help" then help()
  elseif cmd == "announce" then F.db.announce = arg ~= "off"; print_("Take-off line " .. (F.db.announce and "on" or "off"))
  elseif cmd == "forget" then F.db.routes = {}; print_("Forgot all flights.")
  elseif cmd == "" or cmd == "list" then
    local from = origin or F.db.last
    local r = from and F.db.routes[from]
    if not r or not next(r) then print_("No known flights from " .. tostring(from or "here") .. " yet. Flights are learned when you take them."); return end
    local list = {}
    for to in pairs(r) do list[#list + 1] = { to = to, secs = F.Known(from, to) } end
    table.sort(list, function(a, b) return a.secs < b.secs end)
    print_("Flights from " .. from .. ":")
    for _, e in ipairs(list) do print_(string.format("   %s  %s", mmss(e.secs), e.to)) end
  else help() end
end

local function onTaxi() return UnitOnTaxi and UnitOnTaxi("player") end

-- The flight map code can load after us (and the 12.x client has a different map): hook whatever is there when the
-- map opens, once each.
local hooked = {}
function F.EarlyLanding() if flight then flight.early = true end end
function F.HookMap()
  if not hooksecurefunc then return end
  if not hooked.take and TakeTaxiNode then hooked.take = pcall(hooksecurefunc, "TakeTaxiNode", F.Chosen) end
  if not hooked.early and TaxiRequestEarlyLanding then hooked.early = pcall(hooksecurefunc, "TaxiRequestEarlyLanding", F.EarlyLanding) end
  if not hooked.button and TaxiNodeOnButtonEnter then hooked.button = pcall(hooksecurefunc, "TaxiNodeOnButtonEnter", F.NodeEnter) end
  local pin = FlightMap_FlightPointPinMixin
  if not hooked.pin and type(pin) == "table" and pin.OnMouseEnter then
    hooked.pin = pcall(hooksecurefunc, pin, "OnMouseEnter", F.PinEnter)
  end
end

function F.PinEnter(self)
  local d = self and self.taxiNodeData
  if d and d.slotIndex then F.ShowNode(d.slotIndex) end
end

-- The 12.x TaxiFrame has no TaxiNodeOnButtonEnter: its buttons (TaxiButton1..n, TaxiButtonMixin) are hooked one by one.
function F.HookButtons()
  local n = 0
  for i = 1, (NumTaxiNodes and NumTaxiNodes() or 0) do
    local b = rawget(_G, "TaxiButton" .. i)
    if type(b) == "table" and not b.__flightbook and b.HookScript then
      if pcall(b.HookScript, b, "OnEnter", F.NodeEnter) then b.__flightbook = true; n = n + 1 end
    end
  end
  return n
end

-- Pins made before the mixin was hooked copied the old OnMouseEnter: hook each existing pin too, once.
function F.HookPins()
  local map = FlightMapFrame
  if not hooksecurefunc or not map or not map.EnumeratePinsByTemplate then return 0 end
  local n = 0
  pcall(function()
    for p in map:EnumeratePinsByTemplate("FlightMap_FlightPointPinTemplate") do
      if not p.__flightbook and p.OnMouseEnter then hooksecurefunc(p, "OnMouseEnter", F.PinEnter); p.__flightbook = true; n = n + 1 end
    end
  end)
  return n
end

function F.OnEvent(_, e, initial, reloading)
  if e == "PLAYER_LOGIN" then F.Init()
  elseif not F.db then return
  elseif e == "TAXIMAP_OPENED" then
    F.HookMap(); F.MapOpened()
    local function hookAll() F.HookPins(); F.HookButtons() end
    if C_Timer and C_Timer.After then C_Timer.After(0, hookAll) else hookAll() end
  elseif e == "PLAYER_CONTROL_LOST" then
    -- the take-off time is now, not when the taxi flag is checked half a second later
    local t = GetTime()
    if C_Timer and C_Timer.After then C_Timer.After(0.5, function() if onTaxi() then F.TakeOff(t) end end) elseif onTaxi() then F.TakeOff(t) end
  elseif e == "PLAYER_CONTROL_GAINED" then
    if flight and not onTaxi() then F.Land()
    elseif flight and C_Timer and C_Timer.After then
      -- the taxi flag can clear a moment after control comes back
      C_Timer.After(0.5, function() if flight and not onTaxi() then F.Land(GetTime() - 0.5) end end)
    end
  elseif e == "PLAYER_ENTERING_WORLD" then
    local saved = F.db.flight
    if reloading == true and type(saved) == "table" and type(saved.t) == "number" and type(saved.from) == "string"
      and type(saved.to) == "string" and onTaxi() then flight = saved
    else flight, F.db.flight = nil, nil end
  end
end

-- Saved routes, cleaned into a fresh table: string names, 1-3 plausible times each.
function F.Clean(routes)
  local out = {}
  if type(routes) ~= "table" then return out end
  for from, dests in pairs(routes) do
    if type(from) == "string" and from ~= "" and type(dests) == "table" then
      for to, times in pairs(dests) do
        if type(to) == "string" and to ~= "" and type(times) == "table" then
          local r = {}
          for _, v in ipairs(times) do
            if type(v) == "number" and v >= 10 and v <= 1800 then r[#r + 1] = v end
          end
          while #r > F.MAX_TIMES do table.remove(r, 1) end
          if #r > 0 then out[from] = out[from] or {}; out[from][to] = r end
        end
      end
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function F.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= F.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "FLIGHTBOOK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function F.Init()
  if type(FlightbookDB) ~= "table" then FlightbookDB = {} end
  for k, v in pairs(defaults) do if FlightbookDB[k] == nil then FlightbookDB[k] = (type(v) == "table") and {} or v end end
  FlightbookDB.routes = F.Clean(FlightbookDB.routes)
  if type(FlightbookDB.announce) ~= "boolean" then FlightbookDB.announce = true end
  if type(FlightbookDB.last) ~= "string" then FlightbookDB.last = nil end
  if type(FlightbookDB.flight) ~= "table" then FlightbookDB.flight = nil end
  F.db = FlightbookDB
  FlightbookCharDB = type(FlightbookCharDB) == "table" and FlightbookCharDB or {}
  F.HookMap()
  -- /flightbook always; the short /fly only when nothing else uses it
  SLASH_FLIGHTBOOK1 = "/flightbook"
  if F.SlashFree("/fly") then SLASH_FLIGHTBOOK2 = "/fly"; F.CMD = "/fly" else SLASH_FLIGHTBOOK2 = nil; F.CMD = "/flightbook" end
  SlashCmdList.FLIGHTBOOK = F.Slash
end

F.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TAXIMAP_OPENED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_ENTERING_WORLD" }) do F.frame:RegisterEvent(e) end
F.frame:SetScript("OnEvent", F.OnEvent)
