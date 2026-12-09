-- Spotwise: where am I, and where was that spot?
-- Shows your map coordinates under the minimap. /spot add <note> saves the place you stand on (a herb node, a rare
-- spawn, a quest item); /spot lists the saved spots in your zone with distance and direction from you. /spot party <n>
-- posts one spot to your group, only when you type it. Account-wide.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end
Spotwise = {}
local S = Spotwise
S.VERSION = "0.1.4"
S.DIRS = { "N", "NE", "E", "SE", "S", "SW", "W", "NW" }

local defaults = { spots = {}, coords = true }
local label, close

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff70e0b0Spotwise|r " .. msg) end
S.print = print_

-- mapID, x, y (0-1) of the player, or nil.
function S.Where()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local map = C_Map.GetBestMapForUnit("player")
  if not map then return nil end
  local pos = C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return nil end
  local x, y
  if pos.GetXY then x, y = pos:GetXY() else x, y = pos.x, pos.y end
  if not x or (x == 0 and y == 0) then return nil end
  return map, x, y
end

function S.MapName(map)
  local info = C_Map.GetMapInfo and C_Map.GetMapInfo(map)
  return info and info.name or ("Map " .. map)
end

local function world(map, x, y)
  if not (C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local _, w = C_Map.GetWorldPosFromMapPos(map, CreateVector2D(x, y))
  if not w then return nil end
  if w.GetXY then return w:GetXY() end
  return w.x, w.y
end

-- Distance text and compass direction from (x1,y1) to (x2,y2) on map.
function S.Bearing(map, x1, y1, x2, y2)
  local ax, ay = world(map, x1, y1)
  local bx, by = world(map, x2, y2)
  local dist
  if ax and bx then dist = string.format("%d yd", math.floor(math.sqrt((bx - ax) ^ 2 + (by - ay) ^ 2) + 0.5))
  else dist = string.format("%.1f map units", math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) * 100) end
  local dx, dy = x2 - x1, y2 - y1          -- map y grows southwards
  if math.abs(dx) < 1e-4 and math.abs(dy) < 1e-4 then return "here", "" end
  local atan2 = math.atan2 or math.atan                 -- Lua 5.1 (WoW) has atan2
  local east, north = dx, -dy
  -- World positions do not depend on the map's shape (world x points north, world y points west).
  if ax and bx and (bx ~= ax or by ~= ay) then east, north = -(by - ay), bx - ax end
  local angle = math.deg(atan2(east, north)) % 360      -- 0 = north, clockwise
  local dir = S.DIRS[math.floor((angle + 22.5) / 45) % 8 + 1]
  return dist, dir
end

function S.Format(x, y) return string.format("%.1f, %.1f", x * 100, y * 100) end

function S.Add(note)
  local map, x, y = S.Where()
  if not map then print_("No coordinates here (instances have none)."); return nil end
  local spot = { map = map, x = x, y = y, note = (note ~= "" and note) or "Spot", t = time() }
  S.db.spots[#S.db.spots + 1] = spot
  print_(string.format("Saved #%d \"%s\" at %s %s.", #S.db.spots, spot.note, S.MapName(map), S.Format(x, y)))
  return #S.db.spots
end

-- Spots on the current map: { n, spot, dist, dir }, nearest first.
function S.Here()
  local map, x, y = S.Where()
  if not map then return nil end
  local out = {}
  for n, s in ipairs(S.db.spots) do
    if s.map == map then
      local dist, dir = S.Bearing(map, x, y, s.x, s.y)
      out[#out + 1] = { n = n, spot = s, dist = dist, dir = dir, d2 = (s.x - x) ^ 2 + (s.y - y) ^ 2 }
    end
  end
  table.sort(out, function(a, b) return a.d2 < b.d2 end)
  return out, map
end

-- Paused on this character (/spot off): no coordinates under the minimap.
function S.Paused() return S.char ~= nil and S.char.paused == true end
local function shown() return S.db.coords and not S.Paused() end

function S.Tick()
  if not label then return end
  if not shown() then label:Hide(); if close then close:Hide() end; return end
  local map, x, y = S.Where()
  label:SetText(map and S.Format(x, y) or "")
  label:Show()
  if close then close:SetShown(map ~= nil) end
end

-- The coordinates are read four times a second only while they are shown.
function S.Update()
  S.Tick()
  if shown() then
    if not S.ticker and C_Timer and C_Timer.NewTicker then S.ticker = C_Timer.NewTicker(0.25, S.Tick) end
  elseif S.ticker then
    S.ticker:Cancel(); S.ticker = nil
  end
end

function S.SetCoords(on)
  S.db.coords = on
  S.Update()
  print_(on and "Coordinates on." or "Coordinates hidden. /spot show brings them back.")
end

local function help()
  print_("/spot  spots here  ·  /spot add <note>  ·  /spot del <n>  ·  /spot all  ·  /spot party <n>  ·  /spot hide|show  coordinates")
  print_("/spot off  pause on this character  ·  /spot on  resume")
end

function S.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then S.char.paused = true; S.Update(); print_("Paused on this character. /spot on to resume.")
  elseif cmd == "on" or cmd == "resume" then S.char.paused = nil; S.Update(); print_("On again.")
  elseif cmd == "" and S.Paused() then print_("Paused – /spot on to resume.")
  elseif cmd == "add" then S.Add(rest)
  elseif cmd == "coords" then S.SetCoords(rest:lower() ~= "off")
  elseif cmd == "hide" or cmd == "show" then S.SetCoords(cmd == "show")
  elseif cmd == "del" then
    local n = tonumber(rest)
    if not n or not S.db.spots[n] then print_("No spot #" .. rest .. "."); return end
    local s = table.remove(S.db.spots, n); print_("Deleted \"" .. s.note .. "\". Numbers after it moved up by one.")
  elseif cmd == "party" then
    local n = tonumber(rest)
    local s = n and S.db.spots[n]
    if not s then print_("No spot #" .. rest .. "."); return end
    -- group chat only (a note may hold someone's name); the line is kept within the 255-character chat limit
    local channel = (IsInRaid and IsInRaid()) and "RAID" or "PARTY"
    if not (IsInGroup and IsInGroup()) then print_("You are not in a group."); return end
    local tail = string.format(": %s %s", S.MapName(s.map), S.Format(s.x, s.y))
    local note = s.note
    if #note + #tail > 255 then note = note:sub(1, math.max(0, 252 - #tail)) .. "..." end
    SendChatMessage(note .. tail, channel)
  elseif cmd == "all" then
    if #S.db.spots == 0 then print_("No spots saved. /spot add <note> saves where you stand."); return end
    for n, s in ipairs(S.db.spots) do print_(string.format("   #%d %s: %s %s", n, s.note, S.MapName(s.map), S.Format(s.x, s.y))) end
  elseif cmd == "" then
    local list, map = S.Here()
    if not list then print_("No coordinates here."); return end
    if #list == 0 then print_("No spots saved in " .. S.MapName(map) .. ". /spot add <note> saves where you stand."); return end
    for _, e in ipairs(list) do
      print_(string.format("   #%d %s: %s %s  |cffffffff%s|r", e.n, e.spot.note, e.dist, e.dir, S.Format(e.spot.x, e.spot.y)))
    end
  else help() end
end

function S.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then S.Init() end
end

function S.Init()
  SpotwiseDB = SpotwiseDB or {}
  for k, v in pairs(defaults) do if SpotwiseDB[k] == nil then SpotwiseDB[k] = (type(v) == "table") and {} or v end end
  S.db = SpotwiseDB
  SpotwiseCharDB = SpotwiseCharDB or {}
  S.char = SpotwiseCharDB
  if Minimap and Minimap.CreateFontString then
    label = Minimap:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("TOP", Minimap, "BOTTOM", 0, -2)
    -- a small, faint "x" next to the coordinates hides them (remembered; /spot show brings them back)
    close = CreateFrame("Button", "SpotwiseCoordsClose", Minimap)
    close:SetSize(12, 12)
    close:SetPoint("LEFT", label, "RIGHT", 2, 0)
    close:SetNormalFontObject("GameFontNormalSmall")
    close:SetText("x")
    close:SetAlpha(0.4)
    close:SetScript("OnEnter", function(self)
      self:SetAlpha(1)
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      GameTooltip:AddLine("Hide the coordinates (/spot show brings them back)")
      GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function(self) self:SetAlpha(0.4); GameTooltip:Hide() end)
    close:SetScript("OnClick", function() S.SetCoords(false) end)
    S.close = close
  end
  S.Update()
  SLASH_SPOTWISE1 = "/spot"; SLASH_SPOTWISE2 = "/spotwise"
  SlashCmdList.SPOTWISE = S.Slash
end

S.frame = CreateFrame("Frame")
S.frame:RegisterEvent("PLAYER_LOGIN")
S.frame:SetScript("OnEvent", S.OnEvent)
