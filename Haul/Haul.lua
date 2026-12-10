-- Haul: what your gathering run is worth, live.
-- Counts herbs, ore, skins, fish and cloth as they land in your bags (from the loot
-- messages, not the minimap, so Forever's minimap restrictions do not matter), and
-- shows nodes per hour and gold per hour, priced from Auctionator when it is installed.

local HL = {}
_G.Haul = HL
HL.VERSION = "0.1.4"
local DEFAULTS = { shown = true, best = {}, history = {} }
local IDLE_END = 600    -- a session pauses after 10 minutes without loot
local BEST_MIN = 5      -- a run must last 5 minutes to count as a zone best
local db
local session

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8fd18fHaul:|r " .. msg) end

-- Paused on this character (/haul off): no readout and no chat lines; loot is still counted quietly.
function HL.IsPaused() return type(HaulCharDB) == "table" and HaulCharDB.paused == true end
-- Lines Haul prints on its own (run ended, new best): off with /haul quiet or while paused.
local function note(msg) if not HL.IsPaused() and not (db and db.quiet) then say(msg) end end

-- "1 node", "3 nodes"
function HL.Nodes(n) return ("%d %s"):format(n, n == 1 and "node" or "nodes") end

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
  return name, sellPrice, classID, subclassID -- sellPrice is nil while the item is not cached
end

function HL.Price(link)
  if Auctionator and Auctionator.API and Auctionator.API.v1 and Auctionator.API.v1.GetAuctionPriceByItemLink then
    local ok, p = pcall(Auctionator.API.v1.GetAuctionPriceByItemLink, "Haul", link)
    if ok and type(p) == "number" and p > 0 then return p, "ah" end
  end
  local _, sell = info(link)
  return sell, "vendor" -- nil when the client does not know the item yet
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

local function zoneNow()
  local z = GetRealZoneText and GetRealZoneText()
  if z == nil or z == "" or (issecretvalue and issecretvalue(z)) then return nil end
  return z
end

local function newSession()
  local s = { start = GetTime(), last = GetTime(), wall = time(), nodes = 0, value = 0, items = {}, zone = zoneNow() or "?" }
  if db then db.session = s end -- kept across /reload and disconnects
  return s
end

-- Items looted before the client knew their price are priced as soon as it does.
function HL.Reprice(s)
  s = s or session
  if not s then return end
  for _, it in pairs(s.items) do
    if (it.unpriced or 0) > 0 and it.link then
      local price = HL.Price(it.link)
      if price and price > 0 then
        it.value = it.value + price * it.unpriced
        s.value = s.value + price * it.unpriced
        it.unpriced = 0
      end
    end
  end
end

function HL.Add(link, count)
  local name, _, classID, subclassID = info(link)
  if classID ~= 7 or not HL.SUBCLASS[subclassID] then return false end
  local now = GetTime()
  if session and now - session.last > IDLE_END then HL.End() end
  session = session or newSession()
  session.last = now; session.wall = time()
  local price, source = HL.Price(link)
  local it = session.items[name]
  if not it then it = { n = 0, value = 0, source = source }; session.items[name] = it end
  it.n = it.n + count
  if price == nil then
    it.unpriced = (it.unpriced or 0) + count; it.link = link; price = 0
  end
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

-- silent: end the run without any chat line (a stale run ended at login or /reload)
function HL.End(silent)
  if not session then return end
  local s = session
  session = nil
  if db then db.session = nil end
  HL.Reprice(s)
  local nph, gph, mins = HL.Rates(s)
  if s.nodes >= 3 then
    db.history[#db.history + 1] = { at = time(), zone = s.zone, nodes = s.nodes, value = s.value, mins = mins }
    while #db.history > 30 do table.remove(db.history, 1) end
    local best = db.best[s.zone]
    if mins >= BEST_MIN and (not best or gph > best.gph) then
      db.best[s.zone] = { gph = gph, nph = nph }
      if best and not silent then note(("new best in %s: %s per hour!"):format(s.zone, HL.Money(gph))) end
    end
  end
  HL.Refresh()
  return s
end

-- Small movable readout -----------------------------------------------------------------------
local frame
function HL.Refresh()
  if not frame then
    if not db or not db.shown or HL.IsPaused() then return end
    frame = CreateFrame("Frame", "HaulFrame", UIParent, "BackdropTemplate")
    frame:SetSize(190, 52); frame:SetPoint("TOP", 0, -120)
    frame:SetMovable(true); frame:EnableMouse(true); frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving); frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    if frame.SetBackdrop then frame:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } }); frame:SetBackdropColor(0, 0, 0, 0.6) end
    frame.text = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.text:SetPoint("TOPLEFT", 8, -7); frame.text:SetJustifyH("LEFT")
    -- the x hides the readout until /haul show (remembered)
    local close = CreateFrame("Button", nil, frame)
    close:SetSize(14, 14); close:SetPoint("TOPRIGHT", -3, -3)
    close:SetNormalFontObject("GameFontNormalSmall")
    close:SetText("x")
    close:SetScript("OnClick", function() db.shown = false; HL.Refresh() end)
    frame.close = close
  end
  if not session or not db.shown or HL.IsPaused() then frame:Hide(); return end
  local nph, gph, mins = HL.Rates()
  frame.text:SetText(("|cff8fd18fHaul|r  %s, %s\n%.0f nodes/h   %s/h   (%d min)"):format(HL.Nodes(session.nodes), HL.Money(session.value), nph, HL.Money(gph), math.floor(mins)))
  frame:Show()
end

function HL.Report(s)
  s = s or session
  if not s then say("no gathering run going. Loot a herb, ore or skin to start one."); return end
  local nph, gph, mins = HL.Rates(s)
  say(("%s, %d min: %s, %s (%s per hour)."):format(s.zone, math.floor(mins), HL.Nodes(s.nodes), HL.Money(s.value), HL.Money(gph)))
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
ev:RegisterEvent("GET_ITEM_INFO_RECEIVED")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:SetScript("OnEvent", function(_, event, a1)
  if event == "ADDON_LOADED" then
    if a1 ~= "Haul" then return end
    HaulDB = type(HaulDB) == "table" and HaulDB or {}
    db = HaulDB
    HL.Sanitize(db)
    HaulCharDB = type(HaulCharDB) == "table" and HaulCharDB or {}
    HL.Restore()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if session then HL.Reprice(); HL.Refresh() end
  elseif event == "ZONE_CHANGED_NEW_AREA" then
    -- a run belongs to one zone: flying on to the next one starts a new run there
    local z = zoneNow()
    if session and z and session.zone ~= "?" and z ~= session.zone then
      local s = HL.End()
      if s and s.nodes > 0 then note(("run in %s ended: %s, %s."):format(s.zone, HL.Nodes(s.nodes), HL.Money(s.value))) end
    elseif session and z and session.zone == "?" then session.zone = z end
  elseif event == "CHAT_MSG_LOOT" and db then
    if issecretvalue and issecretvalue(a1) then return end
    local link, n = HL.ParseLoot(a1 or "")
    if link then HL.Add(link, n) end
  end
end)
-- Saved data is checked on load: wrong types are reset, broken entries dropped, the history capped.
function HL.Sanitize(d)
  for k, v in pairs(DEFAULTS) do
    if type(v) == "table" then
      if type(d[k]) ~= "table" then d[k] = {} end
    elseif type(d[k]) ~= type(v) then d[k] = v end
  end
  local best = {}
  for zone, b in pairs(d.best) do
    if type(zone) == "string" and type(b) == "table" and type(b.gph) == "number" and type(b.nph) == "number" then
      best[zone] = { gph = b.gph, nph = b.nph }
    end
  end
  d.best = best
  local hist = {}
  for _, h in ipairs(d.history) do if type(h) == "table" then hist[#hist + 1] = h end end
  while #hist > 30 do table.remove(hist, 1) end
  d.history = hist
  if d.quiet ~= nil and d.quiet ~= true then d.quiet = nil end
end

-- After /reload the saved run comes back if loot came less than IDLE_END ago (by the wall clock,
-- since GetTime() restarts with the computer); an older one is ended into the history.
function HL.Restore()
  local s = db.session
  if type(s) ~= "table" or type(s.items) ~= "table" or not s.last or not s.start then db.session = nil; return end
  local idle = time() - (s.wall or 0)
  local shift = (GetTime() - idle) - s.last
  s.start, s.last = s.start + shift, s.last + shift
  if s.lastNode then s.lastNode = s.lastNode + shift end
  session = s
  if idle > IDLE_END then HL.End(true) else HL.Refresh() end -- quiet at login: no "new best" line
end

if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(15, function()
  if HL.IsPaused() then return end
  if session and GetTime() - session.last > IDLE_END then HL.End() else HL.Refresh() end
end) end

SLASH_HAUL1 = "/haul"
SlashCmdList.HAUL = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if type(HaulCharDB) ~= "table" then HaulCharDB = {} end
  if cmd == "off" or cmd == "pause" then
    HaulCharDB.paused = true; HL.Refresh()
    say("paused on this character (no readout, no chat lines; loot is still counted quietly). /haul on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    HaulCharDB.paused = nil; HL.Refresh(); say("on again for this character.")
  elseif cmd == "quiet" then
    db.quiet = not db.quiet; say("run-ended and new-best lines " .. (db.quiet and "off" or "on"))
  elseif cmd == "" and HL.IsPaused() then
    say("paused – /haul on to resume")
  elseif cmd == "end" or cmd == "stop" then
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
  elseif cmd == "help" then say("v" .. HL.VERSION .. ": /haul (this run) | end | best | show | hide | quiet (no run-ended lines) | off / on (pause on this character)")
  else HL.Report() end
end
