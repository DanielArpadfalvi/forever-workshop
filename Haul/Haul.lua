-- Haul: what your gathering run is worth, live.
-- Counts herbs, ore, skins, fish and cloth as they land in your bags (from the loot
-- messages, not the minimap, so Forever's minimap restrictions do not matter), and
-- shows nodes per hour and gold per hour, priced from Auctionator when it is installed.

local HL = {}
_G.Haul = HL
HL.VERSION = "0.1.1"
local DEFAULTS = { shown = true, best = {}, history = {} }
local IDLE_END = 600    -- a session pauses after 10 minutes without loot
local BEST_MIN = 5      -- a run must last 5 minutes to count as a zone best
local db
local session

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8fd18fHaul:|r " .. msg) end

function HL.Money(c)
  c = math.floor(c or 0)
  local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
  if g > 0 then return ("%dg %02ds"):format(g, s) end
  return ("%ds"):format(s)
end

-- Trade goods worth tracking: herbs (7/9), metal & stone (7/7), leather (7/6), cloth (7/5),
-- elemental (7/10), meat/fish (7/8), enchanting (7/12), parts (7/1), jewelcrafting (7/4).
HL.SUBCLASS = { [1] = true, [4] = true, [5] = true, [6] = true, [7] = true, [8] = true, [9] = true, [10] = true, [12] = true }

-- Name, vendor price, class and subclass. The class comes from GetItemInfoInstant, which works
-- even for an item the client has not seen yet (the first herb of a new kind used to be missed).
local function info(link)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name, _, _, _, _, _, _, _, _, _, sellPrice, classID, subclassID = getInfo(link)
  if not classID then
    local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if instant then
      local _, _, _, _, _, c, sc = instant(link)
      classID, subclassID = c, sc
    end
  end
  name = name or (type(link) == "string" and link:match("%[(.-)%]")) or "?"
  return name, sellPrice or 0, classID, subclassID
end

function HL.Price(link)
  if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemLink then
    local ok, p = pcall(Auctionator.API.v1.GetAuctionPriceByItemLink, "Haul", link)
    if ok and type(p) == "number" and p > 0 then return p, "ah" end
  end
  local _, sell = info(link)
  return sell, "vendor"
end

-- "You receive loot: [Peacebloom]x3." using the client's own strings.
local function toPattern(fmt)
  return "^" .. fmt:gsub("([%(%)%.%-%+%[%]%^%$%*%?])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)") .. "$"
end
function HL.ParseLoot(msg)
  local multi = LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d."
  local single = LOOT_ITEM_SELF or "You receive loot: %s."
  local link, n = msg:match(toPattern(multi))
  if link then return link, tonumber(n) end
  link = msg:match(toPattern(single))
  if link then return link, 1 end
  return nil
end

local function newSession()
  return { start = GetTime(), last = GetTime(), nodes = 0, value = 0, items = {}, zone = GetRealZoneText and GetRealZoneText() or "?" }
end

function HL.Add(link, count)
  local name, _, classID, subclassID = info(link)
  if classID ~= 7 or not HL.SUBCLASS[subclassID] then return false end
  local now = GetTime()
  if session and now - session.last > IDLE_END then HL.End() end
  session = session or newSession()
  session.last = now
  local price, source = HL.Price(link)
  local it = session.items[name]
  if not it then it = { n = 0, value = 0, source = source }; session.items[name] = it end
  it.n = it.n + count
  it.value = it.value + price * count
  session.value = session.value + price * count
  if now - (session.lastNode or -99) > 3 then session.nodes = session.nodes + 1; session.lastNode = now end
  HL.Refresh()
  return true
end

function HL.Rates(s)
  s = s or session
  if not s then return 0, 0, 0 end
  local mins = math.max(1, (s.last - s.start) / 60)
  local hours = mins / 60
  return s.nodes / hours, s.value / hours, mins
end

function HL.End()
  if not session then return end
  local s = session
  session = nil
  local nph, gph, mins = HL.Rates(s)
  if s.nodes >= 3 then
    db.history[#db.history + 1] = { at = time(), zone = s.zone, nodes = s.nodes, value = s.value, mins = mins }
    while #db.history > 30 do table.remove(db.history, 1) end
    local best = db.best[s.zone]
    if mins >= BEST_MIN and (not best or gph > best.gph) then
      db.best[s.zone] = { gph = gph, nph = nph }
      if best then say(("new best in %s: %s per hour!"):format(s.zone, HL.Money(gph))) end
    end
  end
  HL.Refresh()
  return s
end

-- Small movable readout -----------------------------------------------------------------------
local frame
function HL.Refresh()
  if not frame then
    if not db or not db.shown then return end
    frame = CreateFrame("Frame", "HaulFrame", UIParent, "BackdropTemplate")
    frame:SetSize(190, 52); frame:SetPoint("TOP", 0, -120)
    frame:SetMovable(true); frame:EnableMouse(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving); frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetBackdrop then frame:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } }); frame:SetBackdropColor(0, 0, 0, 0.6) end
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.text:SetPoint("TOPLEFT", 8, -7); frame.text:SetJustifyH("LEFT")
  end
  if not session or not db.shown then frame:Hide(); return end
  local nph, gph, mins = HL.Rates()
  frame.text:SetText(("|cff8fd18fHaul|r  %d nodes, %s\n%.0f nodes/h   %s/h   (%d min)"):format(session.nodes, HL.Money(session.value), nph, HL.Money(gph), math.floor(mins)))
  frame:Show()
end

function HL.Report(s)
  s = s or session
  if not s then say("no gathering run going. Loot a herb, ore or skin to start one."); return end
  local nph, gph, mins = HL.Rates(s)
  say(("%s, %d min: %d nodes, %s (%s per hour)."):format(s.zone, math.floor(mins), s.nodes, HL.Money(s.value), HL.Money(gph)))
  local list = {}
  for name, it in pairs(s.items) do list[#list + 1] = { name = name, it = it } end
  table.sort(list, function(a, b) return a.it.value > b.it.value end)
  for i = 1, math.min(6, #list) do
    local e = list[i]
    say(("  %dx %s: %s%s"):format(e.it.n, e.name, HL.Money(e.it.value), e.it.source == "vendor" and " (vendor price)" or ""))
  end
end

local ev = CreateFrame("Frame")
HL.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("CHAT_MSG_LOOT")
ev:SetScript("OnEvent", function(_, event, a1)
  if event == "ADDON_LOADED" then
    if a1 ~= "Haul" then return end
    HaulDB = HaulDB or {}
    db = HaulDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = type(v) == "table" and {} or v end end
  elseif event == "CHAT_MSG_LOOT" and db then
    if issecretvalue and issecretvalue(a1) then return end
    local link, n = HL.ParseLoot(a1 or "")
    if link then HL.Add(link, n) end
  end
end)
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(15, function()
  if session and GetTime() - session.last > IDLE_END then HL.End() else HL.Refresh() end
end) end

SLASH_HAUL1 = "/haul"
SlashCmdList.HAUL = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if cmd == "end" or cmd == "stop" then
    local s = HL.End()
    if s then HL.Report(s) else say("no run to end.") end
  elseif cmd == "best" then
    local zones = {}
    for zone in pairs(db.best) do zones[#zones + 1] = zone end
    table.sort(zones, function(a, b) return db.best[a].gph > db.best[b].gph end)
    for _, zone in ipairs(zones) do
      local b = db.best[zone]
      say(("%s: %s per hour, %.0f nodes per hour"):format(zone, HL.Money(b.gph), b.nph))
    end
    if #zones == 0 then say("no finished runs of 5 minutes or more yet.") end
  elseif cmd == "hide" or cmd == "show" then
    db.shown = cmd == "show"; HL.Refresh(); say("readout " .. (db.shown and "shown" or "hidden"))
  elseif cmd == "help" then say("v" .. HL.VERSION .. ": /haul (this run) | end | best | show | hide")
  else HL.Report() end
end
