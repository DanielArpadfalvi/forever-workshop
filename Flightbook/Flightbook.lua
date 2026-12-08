-- Flightbook: how long is this flight?
-- Every flight you take is timed, from take-off to landing, per route. On the flight map, hovering a destination you
-- flew to before shows the time; at take-off one line says when you will land. /fly lists the known flights from
-- where you are. Learned from your own flights, account-wide.
Flightbook = {}
local F = Flightbook
F.VERSION = "0.1.0"
F.MAX_TIMES = 3

local defaults = { announce = true, routes = {} }
local origin           -- node name at the open flight map
local pending          -- { from, to } chosen, waiting for take-off
local flight           -- { from, to, t }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff90c0ffFlightbook|r " .. msg) end
F.print = print_

local function mmss(s)
  s = math.floor(s + 0.5)
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end
F.Time = mmss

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
    if TaxiNodeGetType(i) == "CURRENT" then origin = TaxiNodeName(i); F.db.last = origin end
  end
  return origin
end

function F.Chosen(index)
  if not origin then return end
  pending = { from = origin, to = TaxiNodeName(index), at = GetTime() }
end

function F.TakeOff(now)
  now = now or GetTime()
  if not pending or now - pending.at > 10 then pending = nil; return nil end
  flight = { from = pending.from, to = pending.to, t = now }
  pending = nil
  local known = F.Known(flight.from, flight.to)
  if known and F.db.announce then
    print_(string.format("To %s: about %s, landing at %s.", flight.to, mmss(known), date("%H:%M", time() + math.floor(known + 0.5))))
  end
  return flight
end

function F.Land(now)
  if not flight then return nil end
  now = now or GetTime()
  local secs = now - flight.t
  local f = flight
  flight = nil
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
  local to = TaxiNodeName(button:GetID())
  local known, n = F.Known(origin, to)
  if known and GameTooltip then
    GameTooltip:AddLine(string.format("Flight time: %s%s", mmss(known), n > 1 and string.format(" (%d flights)", n) or ""), 0.56, 0.75, 1)
    GameTooltip:Show()
  end
end

local function help() print_("/fly  known flights from here  ·  /fly announce on|off  ·  /fly forget") end

function F.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "announce" then F.db.announce = arg ~= "off"; print_("Take-off line " .. (F.db.announce and "on" or "off"))
  elseif cmd == "forget" then F.db.routes = {}; print_("Forgot all flights.")
  elseif cmd == "" then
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

function F.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then F.Init()
  elseif e == "TAXIMAP_OPENED" then F.MapOpened()
  elseif e == "PLAYER_CONTROL_LOST" then
    if C_Timer and C_Timer.After then C_Timer.After(0.5, function() if onTaxi() then F.TakeOff() end end) elseif onTaxi() then F.TakeOff() end
  elseif e == "PLAYER_CONTROL_GAINED" then if flight and not onTaxi() then F.Land() end
  elseif e == "PLAYER_ENTERING_WORLD" then flight = nil
  end
end

function F.Init()
  FlightbookDB = FlightbookDB or {}
  for k, v in pairs(defaults) do if FlightbookDB[k] == nil then FlightbookDB[k] = (type(v) == "table") and {} or v end end
  F.db = FlightbookDB
  if hooksecurefunc then
    if TakeTaxiNode then hooksecurefunc("TakeTaxiNode", F.Chosen) end
    if TaxiNodeOnButtonEnter then hooksecurefunc("TaxiNodeOnButtonEnter", F.NodeEnter) end
  end
  SLASH_FLIGHTBOOK1 = "/fly"; SLASH_FLIGHTBOOK2 = "/flightbook"
  SlashCmdList.FLIGHTBOOK = F.Slash
end

F.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TAXIMAP_OPENED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED", "PLAYER_ENTERING_WORLD" }) do F.frame:RegisterEvent(e) end
F.frame:SetScript("OnEvent", F.OnEvent)
