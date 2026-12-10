-- Townlore: where is the nearest repair, bank, flight master, mailbox...?
-- Learned from the services you use: opening a repair merchant, the bank, a flight master, a mailbox, the auction
-- house, a stable master or a trainer, or setting your hearthstone, stores what it is and where you stood.
-- /town repair then names the nearest one in your zone with a direction, and pins it on the map if the game allows.
Townlore = {}
local T_ = Townlore
T_.VERSION = "0.1.3"
T_.MAX_PLACES = 1000   -- 0.1.3: stored places are capped; the least recently used go first
T_.SAME_SPOT = 1.5   -- map percent: two objects closer than this are the same mailbox

T_.KINDS = {
  repair = "Repair", vendor = "Merchant", bank = "Bank", flight = "Flight master", mail = "Mailbox",
  auction = "Auction house", stable = "Stable master", trainer = "Class trainer", profession = "Profession trainer",
  inn = "Innkeeper",
}
T_.ALIASES = {
  repair = "repair", rep = "repair", vendor = "vendor", merchant = "vendor", shop = "vendor", bank = "bank",
  flight = "flight", fly = "flight", fm = "flight", taxi = "flight", mail = "mail", mailbox = "mail", post = "mail",
  ah = "auction", auction = "auction", stable = "stable", trainer = "trainer", class = "trainer",
  profession = "profession", prof = "profession", inn = "inn", innkeeper = "inn", hearth = "inn",
}

local defaults = { pin = true, places = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8fd0ffTownlore|r " .. msg) end
T_.print = print_

function T_.Here()
  if not (C_Map and C_Map.GetBestMapForUnit) then return nil end
  local map = C_Map.GetBestMapForUnit("player")
  local pos = map and C_Map.GetPlayerMapPosition(map, "player")
  if not pos then return nil end
  return map, math.floor(pos.x * 1000 + 0.5) / 10, math.floor(pos.y * 1000 + 0.5) / 10
end

-- Store a service at the player's position. name is the NPC's name, or nil for objects (mailbox).
function T_.Learn(kind, name)
  local map, x, y = T_.Here()
  if not map then return nil end
  local zone = GetZoneText() or "?"
  local list = T_.db.places
  if not name then
    for _, p in ipairs(list) do
      if p.kind == kind and p.map == map and math.abs(p.x - x) < T_.SAME_SPOT and math.abs(p.y - y) < T_.SAME_SPOT then
        p.used = time(); return p
      end
    end
  else
    for _, p in ipairs(list) do
      if p.kind == kind and p.name == name and p.map == map then
        p.x, p.y, p.sub, p.used = x, y, GetSubZoneText and GetSubZoneText() or p.sub, time(); return p
      end
    end
  end
  local p = { kind = kind, name = name, map = map, zone = zone, sub = GetSubZoneText and GetSubZoneText() or nil, x = x, y = y, used = time() }
  list[#list + 1] = p
  T_.Trim(list)
  return p
end

local DIRS = { "east", "northeast", "north", "northwest", "west", "southwest", "south", "southeast" }
-- World position (yards) of a map point given in percent, or nil when the client cannot tell.
local function world(map, x, y)
  if not (map and C_Map and C_Map.GetWorldPosFromMapPos and CreateVector2D) then return nil end
  local okW, _, w = pcall(C_Map.GetWorldPosFromMapPos, map, CreateVector2D(x / 100, y / 100))
  if not okW or not w then return nil end
  if w.GetXY then return w:GetXY() end
  return w.x, w.y
end

-- Map y grows southward. With a map, the direction comes from world positions, so a wide zone map
-- does not skew it (world x points north, world y points west).
function T_.Direction(fx, fy, tx, ty, map)
  local dx, dy = tx - fx, fy - ty
  if math.abs(dx) < 0.8 and math.abs(dy) < 0.8 then return "here" end
  local ax, ay = world(map, fx, fy)
  local bx, by = world(map, tx, ty)
  if ax and bx and (bx ~= ax or by ~= ay) then dx, dy = -(by - ay), bx - ax end
  local a = math.atan2 and math.atan2(dy, dx) or math.atan(dy, dx)
  local i = math.floor((a / (math.pi / 4)) + 0.5) % 8
  return DIRS[i + 1]
end

-- Known places of a kind, nearest first; places on the current map come first.
function T_.Nearest(kind)
  local map, x, y = T_.Here()
  local here, other = {}, {}
  for _, p in ipairs(T_.db.places) do
    if p.kind == kind then
      if map and p.map == map then
        p._d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
        here[#here + 1] = p
      else other[#other + 1] = p end
    end
  end
  table.sort(here, function(a, b) return a._d < b._d end)
  table.sort(other, function(a, b) return (a.used or 0) > (b.used or 0) end)
  return here, other, map, x, y
end

local function label(p)
  local who = p.name and (p.name .. ", ") or ""
  local sub = (p.sub and p.sub ~= "" and p.sub ~= p.zone) and (p.sub .. ", ") or ""
  return string.format("%s%s%s (%d, %d)", who, sub, p.zone, math.floor(p.x + 0.5), math.floor(p.y + 0.5))
end
T_.Label = label

function T_.Pin(p)
  if not T_.db.pin or not (C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
  if C_Map.CanSetUserWaypointOnMap and not C_Map.CanSetUserWaypointOnMap(p.map) then return false end
  C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(p.map, p.x / 100, p.y / 100))
  if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then C_SuperTrack.SetSuperTrackedUserWaypoint(true) end
  return true
end

function T_.Find(kind)
  local here, other, map, x, y = T_.Nearest(kind)
  local name = T_.KINDS[kind]
  if #here > 0 then
    local p = here[1]
    local dir = T_.Direction(x, y, p.x, p.y, map)
    local pinned = T_.Pin(p)
    print_(string.format("%s: |cffffffff%s|r, %s%s", name, label(p), dir == "here" and "right here" or ("to the " .. dir), pinned and " (pinned on the map)" or ""))
    if here[2] then print_(string.format("   also %s, %s", label(here[2]), T_.Direction(x, y, here[2].x, here[2].y, map))) end
    return p
  elseif #other > 0 then
    print_(string.format("No %s known in this zone. Last used: %s", name:lower(), label(other[1])))
    return nil
  end
  print_(string.format("No %s known yet. Townlore learns them when you use one.", name:lower()))
end

function T_.Summary()
  local map, x, y = T_.Here()
  local best = {}
  for _, p in ipairs(T_.db.places) do
    if map and p.map == map then
      local d = math.sqrt((p.x - x) ^ 2 + (p.y - y) ^ 2)
      if not best[p.kind] or d < best[p.kind].d then best[p.kind] = { p = p, d = d } end
    end
  end
  local out = {}
  for kind, name in pairs(T_.KINDS) do
    local b = best[kind]
    if b then out[#out + 1] = { kind = kind, text = string.format("%s: %s, %s", name, label(b.p), T_.Direction(x, y, b.p.x, b.p.y, map)), d = b.d } end
  end
  table.sort(out, function(a, b) return a.d < b.d end)
  return out
end

local function help()
  print_("/town  what is known nearby  ·  /town repair | bank | flight | mail | ah | inn | stable | trainer | prof | vendor  ·  /town pin on|off  ·  /town forget  ·  /townlore works too")
end

function T_.Slash(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "help" then help()
  elseif cmd == "" then
    local s = T_.Summary()
    if #s == 0 then print_("Nothing known in this zone yet. Use a repair merchant, mailbox, bank or flight master and Townlore remembers it.") help() return end
    for _, l in ipairs(s) do print_(l.text) end
  elseif cmd == "pin" then T_.db.pin = arg ~= "off"; print_("Map pins " .. (T_.db.pin and "on" or "off"))
  elseif cmd == "forget" then T_.db.places = {}; print_("Forgot all places.")
  elseif T_.ALIASES[cmd] then T_.Find(T_.ALIASES[cmd])
  else help() end
end

local function npcName() return UnitName("npc") end

function T_.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then T_.Init(); return end
  if e == "MERCHANT_SHOW" then
    T_.Learn("vendor", npcName())
    if CanMerchantRepair and CanMerchantRepair() then T_.Learn("repair", npcName()) end
  elseif e == "BANKFRAME_OPENED" then T_.Learn("bank", npcName())
  elseif e == "TAXIMAP_OPENED" then T_.Learn("flight", npcName())
  elseif e == "MAIL_SHOW" then T_.Learn("mail", nil)
  elseif e == "AUCTION_HOUSE_SHOW" then T_.Learn("auction", npcName())
  elseif e == "PET_STABLE_SHOW" then T_.Learn("stable", npcName())
  elseif e == "TRAINER_SHOW" then T_.Learn((IsTradeskillTrainer and IsTradeskillTrainer()) and "profession" or "trainer", npcName())
  elseif e == "CONFIRM_BINDER" then T_.Learn("inn", npcName())
  end
end

-- 0.1.3: drop the least recently used places beyond the cap.
function T_.Trim(list)
  if #list <= T_.MAX_PLACES then return end
  local oldest, at = nil, nil
  while #list > T_.MAX_PLACES do
    oldest, at = nil, nil
    for i, p in ipairs(list) do if not oldest or (p.used or 0) < oldest then oldest, at = p.used or 0, i end end
    table.remove(list, at)
  end
end

-- 0.1.3: saved places are rebuilt from checked fields; a malformed one is dropped instead of breaking /town.
local function cleanPlace(p)
  if type(p) ~= "table" or not T_.KINDS[p.kind] then return nil end
  local map, x, y = tonumber(p.map), tonumber(p.x), tonumber(p.y)
  if not map or not x or not y or x ~= x or y ~= y or x < 0 or x > 100 or y < 0 or y > 100 then return nil end
  local function s(v) if type(v) == "string" and v ~= "" then return v:sub(1, 100) end end
  return { kind = p.kind, name = s(p.name), map = map, zone = s(p.zone) or "?", sub = s(p.sub), x = x, y = y, used = tonumber(p.used) or 0 }
end
T_.CleanPlace = cleanPlace

-- 0.1.3: /townlore always; /town only if no other addon already uses it.
function T_.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= T_.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "TOWNLORE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function T_.Init()
  if type(TownloreDB) ~= "table" then TownloreDB = {} end
  local places = {}
  if type(TownloreDB.places) == "table" then
    for _, p in ipairs(TownloreDB.places) do
      local c = cleanPlace(p)
      if c then places[#places + 1] = c end
    end
  end
  T_.Trim(places)
  TownloreDB.places = places
  if type(TownloreDB.pin) ~= "boolean" then TownloreDB.pin = defaults.pin end
  T_.db = TownloreDB
  SLASH_TOWNLORE1 = "/townlore"
  if SLASH_TOWNLORE2 == nil and not T_.SlashTaken("/town") then SLASH_TOWNLORE2 = "/town" end
  SlashCmdList.TOWNLORE = T_.Slash
end

T_.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "MERCHANT_SHOW", "BANKFRAME_OPENED", "TAXIMAP_OPENED", "MAIL_SHOW", "AUCTION_HOUSE_SHOW",
  "PET_STABLE_SHOW", "TRAINER_SHOW", "CONFIRM_BINDER" }) do pcall(T_.frame.RegisterEvent, T_.frame, e) end
T_.frame:SetScript("OnEvent", T_.OnEvent)
