-- Hearthbook: where is each of my characters bound, and when is their hearthstone ready?
-- Every character's bind location and hearthstone cooldown is remembered. /hs lists them all. The Hearthstone tooltip
-- shows when it is ready, and at an innkeeper it tells you if you are already bound there. Account-wide; nothing is sent.
Hearthbook = {}
local H = Hearthbook
H.VERSION = "0.1.3"
H.HEARTHSTONE = 6948

local defaults = { chars = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffc070Hearthbook|r " .. msg) end
H.print = print_

function H.Key() return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") end
local function me()
  local c = H.db.chars[H.Key()] or {}
  H.db.chars[H.Key()] = c
  return c
end

-- Paused on this character (/hs off): no tooltip line, no innkeeper line; binds and cooldowns are still noted quietly.
function H.IsPaused() return H.db ~= nil and me().paused == true end

-- Seconds until the hearthstone is ready (0 if ready).
function H.Cooldown()
  local start, duration
  if C_Container and C_Container.GetItemCooldown then start, duration = C_Container.GetItemCooldown(H.HEARTHSTONE)
  elseif GetItemCooldown then start, duration = GetItemCooldown(H.HEARTHSTONE) end
  if not start or start == 0 or not duration or duration <= 1.5 then return 0 end
  return math.max(0, start + duration - GetTime())
end

function H.Update()
  local c = me()
  local bind = GetBindLocation and GetBindLocation()
  if bind and bind ~= "" then c.bind = bind end
  c.readyAt = time() + math.floor(H.Cooldown() + 0.5)
  local _, class = UnitClass("player")
  c.class = class or c.class
  return c
end

function H.Left(sec)
  if sec <= 0 then return "ready" end
  local m = math.ceil(sec / 60)
  if m >= 60 then return string.format("%dh %dm", math.floor(m / 60), m % 60) end
  return m .. " min"
end

local function short(key) return (key:gsub("%-.*$", "")) end

function H.TooltipItem(tt)
  if not tt.GetItem or H.IsPaused() then return end
  local _, link = tt:GetItem()
  if not link or not link:find("item:" .. H.HEARTHSTONE .. ":") then return end
  local left = H.Cooldown()
  tt:AddLine(left > 0 and ("Hearthbook: ready in " .. H.Left(left)) or "Hearthbook: ready", 1, 0.75, 0.44)
end

local function help()
  print_("/hs  every character's bind and cooldown  ·  /hs forget <character>")
  print_("/hs off  pauses Hearthbook on this character (binds are still noted quietly)  ·  /hs on  resumes it")
end

function H.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "off" or cmd == "pause" then
    me().paused = true; print_("Paused on this character. /hs on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    me().paused = nil; print_("On again for this character.")
  elseif cmd == "" and H.IsPaused() then print_("paused – /hs on to resume (/hs list still lists your characters)")
  elseif cmd == "help" then help()
  elseif cmd == "forget" then
    -- "Bob-RealmA" exactly, or "bob" when only one realm has a Bob
    local want, fits = arg:lower(), {}
    for key in pairs(H.db.chars) do
      if key:lower() == want then fits = { key }; break end
      if short(key):lower() == want then fits[#fits + 1] = key end
    end
    if #fits == 1 then H.db.chars[fits[1]] = nil; print_("Forgot " .. fits[1] .. ".")
    elseif #fits > 1 then table.sort(fits); print_("More than one character is called that: " .. table.concat(fits, ", ") .. ". Use the full name.")
    else print_("No character called \"" .. arg .. "\".") end
  elseif cmd == "" or cmd == "list" then
    H.Update()
    local list, now, mine = {}, time(), H.Key()
    for key, c in pairs(H.db.chars) do list[#list + 1] = { key = key, c = c } end
    table.sort(list, function(a, b) if (a.key == mine) ~= (b.key == mine) then return a.key == mine end return a.key < b.key end)
    for _, e in ipairs(list) do
      local left = (e.c.readyAt or 0) - now
      print_(string.format("   %s%s|r: %s, %s%s|r", e.key == mine and "|cffffffff" or "", short(e.key), e.c.bind or "?", left > 0 and "|cffffd060" or "|cff40ff40", H.Left(left)))
    end
  else help() end
end

-- At an innkeeper, before you confirm: say if you are already bound here.
function H.Binder(area)
  local bind = GetBindLocation and GetBindLocation()
  if area and bind and area == bind and not H.IsPaused() then print_("You are already bound to " .. bind .. "."); return true end
  return false
end

function H.OnEvent(_, e, a1)
  if e == "PLAYER_LOGIN" then H.Init()
  elseif e == "CONFIRM_BINDER" then H.Binder(a1)
  elseif e == "HEARTHSTONE_BOUND" or e == "PLAYER_ENTERING_WORLD" or e == "PLAYER_LOGOUT" or e == "BAG_UPDATE_COOLDOWN" then
    if H.db then H.Update() end
  end
end

function H.Init()
  HearthbookDB = HearthbookDB or {}
  for k, v in pairs(defaults) do if HearthbookDB[k] == nil then HearthbookDB[k] = (type(v) == "table") and {} or v end end
  H.db = HearthbookDB
  H.Update()
  -- the Forever client (12.x) has no OnTooltipSetItem; it uses TooltipDataProcessor
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) if tt == GameTooltip then pcall(H.TooltipItem, tt) end end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", H.TooltipItem)
  end
  SLASH_HEARTHBOOK1 = "/hs"; SLASH_HEARTHBOOK2 = "/hearthbook"
  SlashCmdList.HEARTHBOOK = H.Slash
end

H.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "HEARTHSTONE_BOUND", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "BAG_UPDATE_COOLDOWN", "CONFIRM_BINDER" }) do H.frame:RegisterEvent(e) end
H.frame:SetScript("OnEvent", H.OnEvent)
