-- Ilvlwise: what item level is this, and is it better than what I wear?
-- The classic client shows no item level. Ilvlwise adds it to item tooltips, compared with what you wear in that slot
-- ("Item level 34  (+6 vs equipped)"); for rings and trinkets it compares with the weaker of the
-- two. /ilvl shows the average item level of your gear and your three weakest slots. Item level is a rough guide.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetDetailedItemLevelInfo = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Ilvlwise = {}
local I = Ilvlwise
I.VERSION = "0.1.5"

local defaults = { tooltip = true }
I.CMD = "/ilvlwise"

I.SLOTS = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPON = { 16 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
  INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
I.AVG_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
I.SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
  [9] = "Wrist", [10] = "Hands", [11] = "Ring", [12] = "Ring", [13] = "Trinket", [14] = "Trinket", [15] = "Back",
  [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffa0c0e0Ilvlwise|r " .. msg) end
I.print = print_
-- /ilvl off pauses the tooltip line on this character.
local function paused() return IlvlwiseCharDB and IlvlwiseCharDB.paused and true or false end
I.IsPaused = paused

-- Item level and equip location of a link.
function I.Info(link)
  if not link then return nil end
  local _, _, _, level, _, _, _, _, equipLoc = GetItemInfo(link)
  if GetDetailedItemLevelInfo then
    local d = GetDetailedItemLevelInfo(link)
    if d and d > 0 then level = d end
  end
  return level, equipLoc
end

-- Item level in a slot: 0 when the slot is empty, nil when an item is worn but the game has not loaded its data yet.
local function equippedLevel(slot)
  local link = GetInventoryItemLink("player", slot)
  if not link then return 0, false end
  local level = I.Info(link)
  if type(level) ~= "number" or level <= 0 then return nil, true end
  return level, true
end
I.EquippedLevel = equippedLevel

-- Tooltip text for an item link, or nil.
function I.Text(link)
  local level, loc = I.Info(link)
  if not level or level <= 0 or not loc or loc == "" then return nil end
  local slots = I.SLOTS[loc]
  if not slots then return string.format("Item level %d", level) end
  local cmp, cmpSlot
  local unknown = false
  for _, s in ipairs(slots) do
    local l = equippedLevel(s)
    if l == nil then unknown = true elseif not cmp or l < cmp then cmp, cmpSlot = l, s end
  end
  -- Two-handers: an off-hand item replaces the two-hander you wield, and a two-hander replaces both hands.
  local mhLink = GetInventoryItemLink("player", 16)
  local _, mhLoc = I.Info(mhLink)
  if (slots[1] == 17 or loc == "INVTYPE_2HWEAPON") and mhLink and not mhLoc then
    unknown = true -- the main hand is not loaded: cannot tell whether it is a two-hander
  elseif slots[1] == 17 and mhLoc == "INVTYPE_2HWEAPON" then
    cmp, cmpSlot = equippedLevel(16), 16
    unknown = cmp == nil
  elseif loc == "INVTYPE_2HWEAPON" and mhLoc ~= "INVTYPE_2HWEAPON" and GetInventoryItemLink("player", 17) then
    local a, b = equippedLevel(16), equippedLevel(17)
    if a == nil or b == nil then unknown = true else cmp = math.floor((a + b) / 2 + 0.5) end
  end
  -- Hovering the very item you wear: no comparison.
  for _, s in ipairs(slots) do
    local worn = GetInventoryItemLink("player", s)
    if worn and worn == link then return string.format("Item level %d", level) end
  end
  -- What you wear is not loaded yet: no verdict (it is not an empty slot).
  if unknown or cmp == nil then return string.format("Item level %d", level) end
  local d = level - cmp
  local diff
  if cmp == 0 then diff = "|cff40ff40(slot empty)|r"
  elseif d > 0 then diff = string.format("|cff40ff40(+%d vs equipped)|r", d)
  elseif d < 0 then diff = string.format("|cffff6060(%d vs equipped)|r", d)
  else diff = "|cffaaaaaa(same as equipped)|r" end
  return string.format("Item level %d  %s", level, diff)
end

function I.OnTooltip(tip, data)
  if not I.db or not I.db.tooltip or paused() then return end
  local link
  if tip.GetItem then local _, l = tip:GetItem(); link = l end
  if not link and data and data.id then local _, l = GetItemInfo(data.id); link = l end
  local text = link and I.Text(link)
  if text then tip:AddLine(text, 0.63, 0.75, 0.88) end
end

-- Average item level of your gear (empty slots count as 0; a two-hander counts for both hands).
-- Worn items the game has not loaded yet are not counted as 0: they are left out and counted in the third return.
function I.Average()
  local sum, n, list, loading = 0, 0, {}, 0
  local twoHand, mhUnknown = false, false
  local mh = GetInventoryItemLink("player", 16)
  if mh then local _, loc = I.Info(mh); twoHand = loc == "INVTYPE_2HWEAPON"; mhUnknown = not loc end
  for _, s in ipairs(I.AVG_SLOTS) do
    local l = equippedLevel(s)
    if s == 17 and twoHand then l = equippedLevel(16) end
    -- an empty off hand next to an unloaded main hand: it may be a two-hander, so the off hand is unknown too
    if s == 17 and mhUnknown and l == 0 then l = nil end
    if l == nil then loading = loading + 1
    else
      sum, n = sum + l, n + 1
      if not (s == 17 and twoHand) then list[#list + 1] = { slot = s, level = l } end
    end
  end
  table.sort(list, function(a, b) if a.level ~= b.level then return a.level < b.level end return a.slot < b.slot end)
  return n > 0 and sum / n or nil, list, loading
end

local function help()
  local c = I.CMD
  print_(c .. "  average item level and weakest slots  ·  " .. c .. " tooltip on|off")
  print_(c .. " off | on  pause or resume Ilvlwise on this character")
end

function I.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    IlvlwiseCharDB.paused = true; print_("paused on this character. " .. I.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    IlvlwiseCharDB.paused = nil; print_("on again.")
  elseif cmd == "" and paused() then print_("paused – " .. I.CMD .. " on to resume")
  elseif cmd == "help" then help()
  elseif cmd == "tooltip" then I.db.tooltip = arg ~= "off"; print_("Tooltip line " .. (I.db.tooltip and "on" or "off"))
  elseif cmd == "" then
    local avg, list, loading = I.Average()
    if loading > 0 then
      print_(string.format("%d of your items %s not loaded yet; try %s again in a moment.", loading, loading == 1 and "is" or "are", I.CMD))
      return
    end
    local weak = {}
    for i = 1, math.min(3, #list) do
      local e = list[i]
      weak[#weak + 1] = string.format("%s %s", I.SLOT_NAMES[e.slot], e.level > 0 and tostring(e.level) or "empty")
    end
    print_(string.format("Average item level %.1f. Weakest: %s.", avg, table.concat(weak, ", ")))
  else help() end
end

-- A short slash command is claimed only when nothing else uses it.
function I.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= I.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "ILVLWISE" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function I.Init()
  if type(IlvlwiseDB) ~= "table" then IlvlwiseDB = {} end
  if type(IlvlwiseDB.tooltip) ~= "boolean" then IlvlwiseDB.tooltip = nil end
  for k, v in pairs(defaults) do if IlvlwiseDB[k] == nil then IlvlwiseDB[k] = v end end
  I.db = IlvlwiseDB
  if type(IlvlwiseCharDB) ~= "table" then IlvlwiseCharDB = {} end
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
      -- Only the game's own item tooltips, not comparison copies inside other addons.
      if tip == GameTooltip or tip == ItemRefTooltip or tip == ShoppingTooltip1 or tip == ShoppingTooltip2 then
        I.OnTooltip(tip, data)
      end
    end)
  else
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2 }) do
      if tip and tip.HookScript then tip:HookScript("OnTooltipSetItem", I.OnTooltip) end
    end
  end
  -- /ilvlwise always; the short /ilvl only when no other addon or the game uses it
  SLASH_ILVLWISE1 = "/ilvlwise"; I.CMD = "/ilvlwise"
  SlashCmdList.ILVLWISE = I.Slash
  if SLASH_ILVLWISE2 == "/ilvl" or I.SlashFree("/ilvl") then SLASH_ILVLWISE2 = "/ilvl"; I.CMD = "/ilvl" end
end

I.frame = CreateFrame("Frame")
I.frame:RegisterEvent("PLAYER_LOGIN")
I.frame:SetScript("OnEvent", function(_, e) if e == "PLAYER_LOGIN" then I.Init() end end)
