-- Catchbook: what bites where?
-- Every time you loot a catch while fishing, Catchbook notes the zone and what came up. /catch shows this zone's
-- catch table with percentages; /catch <item> lists the zones where you caught it most often. Item tooltips show
-- the best zone you know for that catch. Learned from your own fishing, account-wide.
Catchbook = {}
local C = Catchbook
C.VERSION = "0.1.3"
C.MIN_CATCHES = 5      -- catches in a zone before its percentages are shown on tooltips

local defaults = { tooltip = true, zones = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff60b0f0Catchbook|r " .. msg) end
C.print = print_
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local function zoneName()
  local z = GetZoneText and GetZoneText() or "?"
  if secret(z) or z == "" then z = "?" end
  local sub = GetSubZoneText and GetSubZoneText() or ""
  return z, sub
end

local function itemId(link) return type(link) == "string" and not secret(link) and tonumber(link:match("item:(%d+)")) or nil end
local function linkName(link) return link and link:match("%[(.-)%]") or link end

-- Fishing loot? The old IsFishingLoot where it exists; otherwise a loot window right after a fishing channel.
C.FISHING = { [7620] = true, [7731] = true, [7732] = true, [18248] = true, [33095] = true, [51294] = true, [88868] = true, [131474] = true }
function C.IsFishing()
  if IsFishingLoot then
    local ok, yes = pcall(IsFishingLoot)
    return ok and yes == true
  end
  return C.fishedAt ~= nil and GetTime() - C.fishedAt <= 35
end

-- Record one fishing loot window. Returns the zone record, or nil if it was not fishing loot.
function C.OnLoot()
  if not C.IsFishing() then return nil end
  local zone = zoneName()
  local z = C.db.zones[zone] or { catches = 0, items = {} }
  C.db.zones[zone] = z
  z.catches = z.catches + 1
  C.fishedAt = nil
  for slot = 1, (GetNumLootItems and GetNumLootItems() or 0) do
    local link = GetLootSlotLink and GetLootSlotLink(slot)
    local id = itemId(link)
    if id then
      local _, _, qty = GetLootSlotInfo(slot)
      if secret(qty) or type(qty) ~= "number" then qty = 1 end
      local it = z.items[id] or { n = 0, count = 0 }
      z.items[id] = it
      it.n, it.count = it.n + 1, it.count + (qty or 1)
      it.name = linkName(link)
      it.link = link
    end
  end
  return z
end

-- Items of a zone, most frequent first: { id, name, link, pct }.
function C.Table(zone)
  local z = C.db.zones[zone]
  if not z or z.catches == 0 then return nil end
  local list = {}
  for id, it in pairs(z.items) do list[#list + 1] = { id = id, name = it.name, link = it.link, pct = it.n / z.catches * 100 } end
  table.sort(list, function(a, b) if a.pct ~= b.pct then return a.pct > b.pct end return (a.name or "") < (b.name or "") end)
  return list, z.catches
end

-- Zones where an item was caught, best rate first.
function C.Where(id, minCatches)
  local out = {}
  for zone, z in pairs(C.db.zones) do
    local it = z.items[id]
    if it and z.catches >= (minCatches or 1) then out[#out + 1] = { zone = zone, pct = it.n / z.catches * 100, catches = z.catches } end
  end
  table.sort(out, function(a, b) if a.pct ~= b.pct then return a.pct > b.pct end return a.zone < b.zone end)
  return out
end

function C.FindItem(text)
  -- a shift-clicked item link: match by item ID, else by the name in brackets
  local linkID = tonumber(text:match("item:(%d+)"))
  if linkID then
    for _, z in pairs(C.db.zones) do
      local it = z.items[linkID]
      if it then return linkID, it.name or linkName(text) end
    end
  end
  text = (text:match("%[(.-)%]") or text):lower()
  for _, z in pairs(C.db.zones) do
    for id, it in pairs(z.items) do if it.name and it.name:lower() == text then return id, it.name end end
  end
  for _, z in pairs(C.db.zones) do
    for id, it in pairs(z.items) do if it.name and it.name:lower():find(text, 1, true) then return id, it.name end end
  end
end

local function pct(p) if p >= 10 then return string.format("%d%%", math.floor(p + 0.5)) end return string.format("%.1f%%", p) end
C.Pct = pct

function C.TooltipItem(tt)
  if not C.db or not C.db.tooltip or C.IsPaused() or not tt.GetItem then return end
  local _, link = tt:GetItem()
  local id = itemId(link)
  if not id then return end
  local where = C.Where(id, C.MIN_CATCHES)
  if #where == 0 then return end
  local best = where[1]
  local more = #where > 1 and string.format(" (+%d zone%s)", #where - 1, #where == 2 and "" or "s") or ""
  tt:AddLine(string.format("Catchbook: %s of catches in %s%s", pct(best.pct), best.zone, more), 0.38, 0.69, 0.94)
end

local function help()
  print_("/catch  this zone's catches  ·  /catch <item>  where it bites best  ·  /catch zones  ·  /catch tooltip on|off  ·  /catch forget")
  print_("/catch off|on  pause or resume on this character (no tooltip lines while paused; catches are still noted quietly)")
end

-- Paused per character: nothing is shown on tooltips; catches are still recorded (silent, cheap).
function C.IsPaused() return CatchbookCharDB and CatchbookCharDB.paused == true end

function C.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then
    CatchbookCharDB = CatchbookCharDB or {}; CatchbookCharDB.paused = true; print_("paused on this character; /catch on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    CatchbookCharDB = CatchbookCharDB or {}; CatchbookCharDB.paused = nil; print_("on: tooltip lines are back.")
  elseif cmd == "" and C.IsPaused() then print_("paused – /catch on to resume")
  elseif cmd == "tooltip" then C.db.tooltip = arg ~= "off"; print_("Tooltip lines " .. (C.db.tooltip and "on" or "off"))
  elseif cmd == "forget" then C.db.zones = {}; print_("Forgot all catches.")
  elseif cmd == "zones" then
    local list = {}
    for zone, z in pairs(C.db.zones) do list[#list + 1] = { zone = zone, n = z.catches } end
    if #list == 0 then print_("No catches yet."); return end
    table.sort(list, function(a, b) return a.n > b.n end)
    for i, e in ipairs(list) do if i > 15 then break end; print_(string.format("   %s: %d catch%s", e.zone, e.n, e.n == 1 and "" or "es")) end
  elseif cmd == "" then
    local zone = zoneName()
    local list, n = C.Table(zone)
    if not list then print_("No catches in " .. tostring(zone) .. " yet."); return end
    print_(string.format("%s, %d catch%s:", zone, n, n == 1 and "" or "es"))
    for i, e in ipairs(list) do
      if i > 12 then break end
      print_(string.format("   %s %s", pct(e.pct), e.link or e.name))
    end
  else
    local id, name = C.FindItem(text)
    if not id then print_("Never caught \"" .. text .. "\"."); return end
    print_(name .. " bites best in:")
    for i, w in ipairs(C.Where(id)) do
      if i > 8 then break end
      print_(string.format("   %s: %s of %d catches", w.zone, pct(w.pct), w.catches))
    end
  end
end

function C.OnEvent(_, e, ...)
  if e == "PLAYER_LOGIN" then C.Init()
  elseif e == "LOOT_OPENED" then C.OnLoot()
  elseif e == "UNIT_SPELLCAST_CHANNEL_START" then
    local unit, _, spell = ...
    if unit == "player" and not secret(spell) and C.FISHING[spell] then C.fishedAt = GetTime() end
  end
end

function C.Init()
  CatchbookDB = CatchbookDB or {}
  for k, v in pairs(defaults) do if CatchbookDB[k] == nil then CatchbookDB[k] = (type(v) == "table") and {} or v end end
  C.db = CatchbookDB
  -- the Forever client (12.x) has no OnTooltipSetItem; it uses TooltipDataProcessor
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) if tt == GameTooltip then pcall(C.TooltipItem, tt) end end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", C.TooltipItem)
  end
  SLASH_CATCHBOOK1 = "/catch"; SLASH_CATCHBOOK2 = "/catchbook"
  SlashCmdList.CATCHBOOK = C.Slash
end

C.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "LOOT_OPENED" }) do C.frame:RegisterEvent(e) end
if not IsFishingLoot then C.frame:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START") end
C.frame:SetScript("OnEvent", C.OnEvent)
