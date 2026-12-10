-- Catchbook: what bites where?
-- Every time you loot a catch while fishing, Catchbook notes the zone and what came up. /catch shows this zone's
-- catch table with percentages; /catch <item> lists the zones where you caught it most often. Item tooltips show
-- the best zone you know for that catch. Learned from your own fishing, account-wide.
Catchbook = {}
local C = Catchbook
C.VERSION = "0.1.4"
C.MIN_CATCHES = 5      -- catches in a zone before its percentages are shown on tooltips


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
  if zone == "?" then C.fishedAt = nil; return nil end   -- zone unknown (loading): not filed under a made-up zone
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
  -- part of a name: one item is the answer; several are returned as a sorted list of names instead of a random pick
  local hits, names = {}, {}
  for _, z in pairs(C.db.zones) do
    for id, it in pairs(z.items) do
      if it.name and not hits[id] and it.name:lower():find(text, 1, true) then hits[id] = it.name; names[#names + 1] = it.name end
    end
  end
  if #names == 1 then for id, name in pairs(hits) do return id, name end end
  if #names > 1 then table.sort(names); return nil, nil, names end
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

C.cmd = "/catch"
local function help()
  local c = C.cmd
  print_(c .. "  this zone's catches  ·  " .. c .. " <item>  where it bites best  ·  " .. c .. " zones  ·  " .. c .. " tooltip on|off  ·  " .. c .. " forget")
  print_(c .. " off|on  pause or resume on this character (no tooltip lines while paused; catches are still noted quietly)")
end

-- Paused per character: nothing is shown on tooltips; catches are still recorded (silent, cheap).
function C.IsPaused() return CatchbookCharDB and CatchbookCharDB.paused == true end

function C.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then
    CatchbookCharDB = CatchbookCharDB or {}; CatchbookCharDB.paused = true; print_("paused on this character; " .. C.cmd .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    CatchbookCharDB = CatchbookCharDB or {}; CatchbookCharDB.paused = nil; print_("on: tooltip lines are back.")
  elseif cmd == "" and C.IsPaused() then print_("paused – " .. C.cmd .. " on to resume")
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
    local id, name, several = C.FindItem(text)
    if several then
      print_(("\"%s\" matches %d catches: %s. Type more of the name."):format(text, #several, table.concat(several, ", ", 1, math.min(8, #several))))
      return
    end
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

local function count(v) return type(v) == "number" and v == v and v >= 0 and v < 1e9 and math.floor(v) or nil end
-- Saved data is rebuilt from scratch: zone -> { catches, items = { [itemID] = { n, count, name, link } } }.
function C.Sanitize(src)
  local out = { tooltip = true, zones = {} }
  if type(src) ~= "table" then return out end
  if src.tooltip == false then out.tooltip = false end
  if type(src.zones) == "table" then
    for zone, z in pairs(src.zones) do
      local catches = type(z) == "table" and count(z.catches)
      if type(zone) == "string" and zone ~= "" and zone ~= "?" and catches and catches > 0 and type(z.items) == "table" then
        local items = {}
        for id, it in pairs(z.items) do
          local n = type(it) == "table" and count(it.n)
          if type(id) == "number" and id > 0 and id == math.floor(id) and n and n > 0 then
            items[id] = { n = math.min(n, catches), count = count(it.count) or n,
              name = type(it.name) == "string" and it.name or nil, link = type(it.link) == "string" and it.link or nil }
          end
        end
        out.zones[zone] = { catches = catches, items = items }
      end
    end
  end
  return out
end

-- Is a slash command already used by the game or another addon?
function C.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "CATCHBOOK" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function C.Init()
  CatchbookDB = C.Sanitize(CatchbookDB)
  C.db = CatchbookDB
  -- the Forever client (12.x) has no OnTooltipSetItem; it uses TooltipDataProcessor
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) if tt == GameTooltip then pcall(C.TooltipItem, tt) end end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", C.TooltipItem)
  end
  -- the long form always; the short /catch only if nothing else uses it
  SLASH_CATCHBOOK1 = "/catchbook"; SLASH_CATCHBOOK2 = nil
  if not C.SlashTaken("/catch") then SLASH_CATCHBOOK2 = "/catch"; C.cmd = "/catch" else C.cmd = "/catchbook" end
  SlashCmdList.CATCHBOOK = C.Slash
end

C.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "LOOT_OPENED" }) do C.frame:RegisterEvent(e) end
if not IsFishingLoot then C.frame:RegisterEvent("UNIT_SPELLCAST_CHANNEL_START") end
C.frame:SetScript("OnEvent", C.OnEvent)
