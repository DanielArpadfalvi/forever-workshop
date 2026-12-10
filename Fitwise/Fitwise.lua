-- Fitwise: which of your conditional gear fits this fight, and which is dead weight.
-- WoW: Forever, Dec 10: "Can we stop with the conditional gear please" - players say the new raids drop gear whose bonus
-- only works against one creature type, in one place or (one shield) in one season, and that it gets vendored because
-- nobody can keep track of it or spare the bag space.
-- * Reads the item's own tooltip: a green effect line that names a creature type or a race (names from the game's own
--   C_CreatureInfo, so it works in any locale), or a zone / dungeon (names from C_Map), is a condition.
-- * Out of combat, when you target something: which bag pieces fit it now, and which worn piece's bonus does nothing here.
-- * Remembers what you actually fight (target type, race and place at the start of each fight) and tells you which
--   conditional piece has not fitted a single fight in 14 days (bank it) and which bank piece you keep needing.
-- Read-only: it never equips, moves or sells anything, sends nothing, and does nothing in combat.
Fitwise = {}
local F = Fitwise
F.VERSION = "0.1.1"
F.WINDOW_DAYS = 14         -- history window for verdicts
F.KEEP_DAYS = 28           -- fights older than this are dropped
F.MAX_FIGHTS = 1500        -- cap of the fight log
F.MIN_FIGHTS = 3           -- fewer fights than this: "not enough data"
F.BANK_MIN_FIGHTS = 10     -- "bank it" needs at least this many fights with nothing matching
F.RARE_SHARE = 0.25        -- a worn piece that fits fewer fights than this share is "rarely useful"
F.QUIET = 10               -- seconds of silence after login / reload
F.DEBOUNCE = 0.25          -- target changes come in bursts (tab targeting)
F.DISMISS = 1800           -- a dismissed notice stays away this long (same notice)
F.CHAT_GAP = 60            -- seconds between two chat lines about the same notice
F.MAX_IGNORE = 200
F.MAX_BANK = 300
F.SCAN_BUDGET = 25         -- new item tooltips read in one go; the rest follow a moment later (no hitch at the bank)

-- Secret values (12.x) are treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v then return v end end
F.isSecret, F.str, F.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
F.call = call

local db, me
local session = { combat = false, cache = {}, token = 0, loginAt = nil, notice = nil, dismissed = {}, chatAt = {},
  bankOpen = false, bagsDirty = true, owned = nil }
F.session = session

local function now() return num(time and time()) or 0 end
local function clock() return num(GetTime and GetTime()) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff8fc96aFitwise:|r " .. msg) end end
F.say = say
function F.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() == true or false
end
F.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
F.plural = plural
local function render() if F.Render then pcall(F.Render) end end
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- Items ------------------------------------------------------------------------------------------------------------------
F.LOC = { INVTYPE_HEAD = true, INVTYPE_NECK = true, INVTYPE_SHOULDER = true, INVTYPE_CHEST = true, INVTYPE_ROBE = true,
  INVTYPE_WAIST = true, INVTYPE_LEGS = true, INVTYPE_FEET = true, INVTYPE_WRIST = true, INVTYPE_HAND = true,
  INVTYPE_FINGER = true, INVTYPE_TRINKET = true, INVTYPE_CLOAK = true, INVTYPE_WEAPON = true, INVTYPE_2HWEAPON = true,
  INVTYPE_WEAPONMAINHAND = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true,
  INVTYPE_RANGED = true, INVTYPE_RANGEDRIGHT = true, INVTYPE_THROWN = true, INVTYPE_RELIC = true }
F.SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }

local function idOf(link)
  if type(link) == "number" then return num(link) end
  link = str(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end
F.IdOf = idOf
function F.NameOf(link) link = str(link); return link and link:match("%[(.-)%]") or nil end

-- One copy of an item: the item string without the link level and specialization fields (they follow you, not the item).
-- The enchant stays in: an enchant can be the condition ("+6 Beastslaying").
function F.CopyKey(link)
  link = str(link)
  local s = link and link:match("item:([%-%d:]+)")
  if not s then return nil end
  local f, i = {}, 0
  for part in (s .. ":"):gmatch("([^:]*):") do
    i = i + 1
    f[i] = (i == 9 or i == 10) and "" or part
  end
  return table.concat(f, ":")
end

-- The item's equip slot type ("" for an item you can't wear), or nil while unknown.
local function locStr(v) if type(v) == "string" and not isSecret(v) then return v end end
function F.EquipLoc(item)
  local GIII = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  local _, _, _, loc = call(GIII, item)
  loc = locStr(loc)
  if loc then return loc end
  local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local _, _, _, _, _, _, _, _, loc2 = call(GII, item)
  return locStr(loc2)
end
function F.IsGear(item) local loc = F.EquipLoc(item); return loc ~= nil and F.LOC[loc] == true end

function F.RequestItem(id)
  id = num(id)
  if id and C_Item and C_Item.RequestLoadItemDataByID then call(C_Item.RequestLoadItemDataByID, id) end
end

-- Tooltip lines ----------------------------------------------------------------------------------------------------------
-- A line: { text, r, g, b }. From 12.x tooltip data (C_TooltipInfo), or a hidden tooltip on older clients.
local function colorOf(c)
  if type(c) ~= "table" then return nil end
  local r, g, b = c.r, c.g, c.b
  if r == nil and c.GetRGB then r, g, b = call(c.GetRGB, c) end
  return num(r), num(g), num(b)
end

function F.LinesFromData(data)
  if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  local out = {}
  for _, line in ipairs(data.lines) do
    if type(line) == "table" then
      local text = line.leftText
      if text == nil and type(line.args) == "table" then
        for _, a in ipairs(line.args) do if type(a) == "table" and a.field == "leftText" then text = a.stringVal end end
      end
      local r, g, b = colorOf(line.leftColor)
      out[#out + 1] = { text = str(text) or "", r = r, g = g, b = b, secret = isSecret(text) or nil }
    end
  end
  return out
end

local scanTip
local function scanWith(setter, ...)
  if not CreateFrame then return nil end
  if not scanTip then
    scanTip = CreateFrame("GameTooltip", "FitwiseScanTip", nil, "GameTooltipTemplate")
    if not scanTip then return nil end
  end
  call(scanTip.SetOwner, scanTip, WorldFrame or UIParent, "ANCHOR_NONE")
  call(scanTip.ClearLines, scanTip)
  if type(scanTip[setter]) ~= "function" then return nil end
  call(scanTip[setter], scanTip, ...)
  local n = num(call(scanTip.NumLines, scanTip)) or 0
  local out = {}
  for i = 1, math.min(n, 60) do
    local fs = _G["FitwiseScanTipTextLeft" .. i]
    local raw = fs and call(fs.GetText, fs)
    local r, g, b
    if fs and fs.GetTextColor then r, g, b = call(fs.GetTextColor, fs) end
    out[#out + 1] = { text = str(raw) or "", r = num(r), g = num(g), b = num(b), secret = isSecret(raw) or nil }
  end
  call(scanTip.Hide, scanTip)
  if n == 0 then return nil end
  return out
end

function F.LinesForLink(link)
  link = str(link)
  if not link then return nil end
  local TI = C_TooltipInfo
  if TI and TI.GetHyperlink then return F.LinesFromData(call(TI.GetHyperlink, link)) end
  return scanWith("SetHyperlink", link)
end
function F.LinesForSlot(slot)
  local TI = C_TooltipInfo
  if TI and TI.GetInventoryItem then return F.LinesFromData(call(TI.GetInventoryItem, "player", slot)) end
  return scanWith("SetInventoryItem", "player", slot)
end
function F.LinesForBag(bag, slot)
  local TI = C_TooltipInfo
  if TI and TI.GetBagItem then return F.LinesFromData(call(TI.GetBagItem, bag, slot)) end
  return scanWith("SetBagItem", bag, slot)
end

local function isGreen(l)
  local r, g, b = l.r, l.g, l.b
  return r ~= nil and g ~= nil and g > 0.8 and r < 0.6 and (b or 0) < 0.6
end
local function isRed(l)
  local r, g, b = l.r, l.g, l.b
  return r ~= nil and g ~= nil and r > 0.9 and g < 0.3 and (b or 0) < 0.3
end
F.isGreen, F.isRed = isGreen, isRed

local function startsWith(text, prefix)
  prefix = str(prefix)
  return prefix ~= nil and text:sub(1, #prefix) == prefix
end
-- "Use:" effects are left out: they summon, teleport or banish ("Summons a Mechanical Dragonling", "Teleports you to
-- Ironforge"), so a creature or place name there is not a condition.
function F.IsUseLine(text) return startsWith(text, ITEM_SPELL_TRIGGER_ONUSE or "Use:") end
function F.IsEffectLine(l)
  if not l or l.text == "" then return false end
  if F.IsUseLine(l.text) then return false end
  if isGreen(l) then return true end
  return startsWith(l.text, ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:") or startsWith(l.text, ITEM_SPELL_TRIGGER_ONPROC or "Chance on hit:")
end

-- Condition terms ---------------------------------------------------------------------------------------------------------
-- Creature types that can be fought (Critter, Not specified, Totem, pets and gas clouds are left out).
F.TYPE_IDS = { 1, 2, 3, 4, 5, 6, 7, 9, 15 }
F.TYPE_FALLBACK = { [1] = "Beast", [2] = "Dragonkin", [3] = "Demon", [4] = "Elemental", [5] = "Giant", [6] = "Undead",
  [7] = "Humanoid", [9] = "Mechanical", [15] = "Aberration" }
-- English names some items use besides the game's race name.
F.RACE_ALIAS = { Scourge = { "Forsaken" } }
F.OTHER_CUES = { "when fighting", "while fighting", "while in ", "while you are in", "season", "winter", "summer",
  "spring", "autumn", "outdoors", "indoors" }
-- Conditions Fitwise can't check that can also sit in a line next to a creature or place name ("against Undead during
-- the Winter season"): such a line is never shown as fitting. Whole words only (Winterspring is a place, not a season).
F.TIME_CUES = { "season", "winter", "summer", "spring", "autumn", "outdoors", "indoors" }

local function typeName(id)
  local CI = C_CreatureInfo
  if CI and CI.GetCreatureTypeInfo then
    local info = call(CI.GetCreatureTypeInfo, id)
    if type(info) == "table" then return str(info.name) end
    if str(info) then return info end
  end
  return nil
end

-- Creature type names (cheap: safe to build at the start of a fight).
function F.BuildTypes()
  local list, typeByName = {}, {}
  for _, id in ipairs(F.TYPE_IDS) do
    local name = typeName(id) or F.TYPE_FALLBACK[id]
    if name and not typeByName[name:lower()] then
      local key = "type:" .. id
      list[#list + 1] = { kind = "type", key = key, label = name, pat = name:lower() }
      typeByName[name:lower()] = key
    end
  end
  session.typeList, session.typeByName = list, typeByName
  return list
end

function F.BuildTerms()
  local terms = {}
  local seenType = {}
  for _, t in ipairs(session.typeList or F.BuildTypes()) do
    terms[#terms + 1] = t
    seenType[t.pat] = true
  end
  -- races (for player targets): the race key is the client file name, which does not depend on the locale
  local CI = C_CreatureInfo
  if CI and CI.GetRaceInfo then
    for id = 1, 90 do
      local info = call(CI.GetRaceInfo, id)
      local name = type(info) == "table" and str(info.raceName)
      local file = type(info) == "table" and str(info.clientFileString)
      if name and file then
        local key = "race:" .. file
        if not seenType[name:lower()] then
          terms[#terms + 1] = { kind = "race", key = key, label = name, pat = name:lower() }
        end
        for _, alias in ipairs(F.RACE_ALIAS[file] or {}) do
          terms[#terms + 1] = { kind = "race", key = key, label = name, pat = alias:lower() }
        end
      end
    end
  end
  -- places: zones and dungeons the map knows, plus where you are now
  for name in pairs(F.PlaceNames()) do
    local key = "place:" .. name:lower()
    terms[#terms + 1] = { kind = "place", key = key, label = name, pat = name:lower(), cap = true }
    local short = name:match("^The (.+)$")
    if short and #short >= 5 then terms[#terms + 1] = { kind = "place", key = key, label = name, pat = short:lower(), cap = true } end
  end
  table.sort(terms, function(a, b) if #a.pat ~= #b.pat then return #a.pat > #b.pat end return a.key < b.key end)
  session.terms = terms
  return terms
end
function F.Terms() return session.terms or F.BuildTerms() end
function F.TypeKey(name)
  name = str(name)
  if not name then return nil end
  if not session.typeByName then F.BuildTypes() end
  return session.typeByName[name:lower()]
end

-- Zone and dungeon names from the map (built once), plus names learned where you have been.
function F.PlaceNames()
  if session.places then return session.places end
  local out = {}
  local M = C_Map
  local T = Enum and Enum.UIMapType
  local zone, dungeon = (T and num(T.Zone)) or 3, (T and num(T.Dungeon)) or 4
  if M and M.GetMapInfo then
    for id = 1, 2600 do
      local info = call(M.GetMapInfo, id)
      if type(info) == "table" then
        local name, kind = str(info.name), num(info.mapType)
        if name and #name >= 5 and (kind == zone or kind == dungeon) then out[name] = true end
      end
    end
  end
  for name in pairs((me and me.places) or {}) do if #name >= 5 then out[name] = true end end
  session.places = out
  return out
end

-- A place seen in the game that the map list missed (an instance or a sub-zone): learn it and read items again.
function F.LearnPlace(name)
  name = str(name)
  if not name or #name < 5 or not me then return end
  local places = F.PlaceNames()
  if places[name] then return end
  local n = 0
  for _ in pairs(me.places) do n = n + 1 end
  if n >= 200 then return end
  me.places[name] = true
  places[name] = true
  session.terms, session.cache = nil, {}
  session.bagsDirty = true   -- the worn and bag lists were read with the old names
end

local function isLetter(c) return c ~= nil and c ~= "" and (c:match("%a") ~= nil or c:byte() >= 128) end

-- A lower-case word in lower-case text, not part of a longer word (a plural "s" is fine).
function F.HasWord(lower, word)
  local init = 1
  while true do
    local a, b = lower:find(word, init, true)
    if not a then return false end
    local before = a > 1 and lower:sub(a - 1, a - 1) or ""
    local after = lower:sub(b + 1, b + 1)
    if after == "s" then after = lower:sub(b + 2, b + 2) end
    if not isLetter(before) and not isLetter(after) then return true end
    init = a + 1
  end
end

-- Conditions named in one line of text: { { kind, key, label } }. Longer names win over the names inside them
-- ("Demon Fall Canyon" is a place, not a demon condition).
function F.FindConds(text)
  text = str(text)
  if not text then return {} end
  local lower = text:lower()
  local used, out, seen = {}, {}, {}
  local function free(a, b) for i = a, b do if used[i] then return false end end return true end
  for _, t in ipairs(F.Terms()) do
    local init = 1
    while true do
      local a, b = lower:find(t.pat, init, true)
      if not a then break end
      init = a + 1
      local before = a > 1 and lower:sub(a - 1, a - 1) or ""
      local okEnd = false
      local rest = lower:sub(b + 1)
      if not isLetter(rest:sub(1, 1)) then okEnd = true
      elseif rest:match("^s[^%a\128-\255]") or rest == "s" or rest:match("^es[^%a\128-\255]") or rest == "es" then okEnd = true
      elseif t.kind == "type" and rest:sub(1, 4) == "slay" then okEnd = true end
      local okCap = not t.cap or not text:sub(a, a):match("%l")
      if not isLetter(before) and okEnd and okCap and free(a, b) then
        for i = a, b do used[i] = true end
        if not seen[t.key] then
          seen[t.key] = true
          out[#out + 1] = { kind = t.kind, key = t.key, label = t.label }
        end
      end
    end
  end
  return out
end

-- Spell names that contain a creature word ("Shackle Undead" is a priest spell, not a condition). Lower case.
F.SPELL_NAMES = { "shackle undead", "turn undead", "detect undead", "sense undead", "sense demons", "detect demon",
  "demon armor", "demon skin", "summon demon", "beast mastery", "beast lore", "beast training", "scare beast",
  "tame beast", "elemental mastery", "elemental focus", "elemental fury", "elemental warding", "elemental precision",
  "elemental devastation", "exorcism", "holy wrath", "banish" }
-- A creature or race name only counts as a condition next to a targeting word.
F.TARGET_CUES = { "against", "versus", "when fighting", "while fighting", "dealt to", "damage to", "done to", "slaying",
  "slayer", "enemy", "enemies" }
F.TARGET_WORDS = { "vs", "foe" }

local function hasTargetCue(low)
  for _, c in ipairs(F.TARGET_CUES) do if low:find(c, 1, true) then return true end end
  for _, w in ipairs(F.TARGET_WORDS) do if F.HasWord(low, w) then return true end end
  return false
end

-- Conditions in one effect line: spell names are blanked out first; creature and race names need a targeting word.
function F.LineConds(text)
  local low = text:lower()
  for _, name in ipairs(F.SPELL_NAMES) do
    local init = 1
    while true do
      local a, b = low:find(name, init, true)
      if not a then break end
      local blank = string.rep(" ", b - a + 1)
      text = text:sub(1, a - 1) .. blank .. text:sub(b + 1)
      low = low:sub(1, a - 1) .. blank .. low:sub(b + 1)
      init = b + 1
    end
  end
  local found = F.FindConds(text)
  if hasTargetCue(low) then return found end
  local out = {}
  for _, c in ipairs(found) do if c.kind == "place" then out[#out + 1] = c end end
  return out
end

-- An Equip / Chance on hit line with no text yet, or a "Retrieving item information" line: the item is still loading.
function F.IsLoadingLine(text)
  if text == "" then return false end
  if RETRIEVING_ITEM_INFO and str(RETRIEVING_ITEM_INFO) and text:find(RETRIEVING_ITEM_INFO, 1, true) then return true end
  for _, prefix in ipairs({ ITEM_SPELL_TRIGGER_ONEQUIP or "Equip:", ITEM_SPELL_TRIGGER_ONPROC or "Chance on hit:" }) do
    prefix = str(prefix)
    if prefix and trim(text) == trim(prefix) then return true end
  end
  return false
end

-- Reads one item's tooltip lines: { conds, other, unusable, lines = { texts } } or nil when the lines are not there.
function F.ParseLines(lines)
  if type(lines) ~= "table" or #lines == 0 then return nil end
  -- groups: one per effect line; inside a line a creature/race and a place must both hold ("Undead in Eastern
  -- Plaguelands"), two names of the same kind are either/or ("Undead and Demons").
  local res = { conds = {}, other = {}, texts = {}, groups = {}, unusable = false }
  local seen = {}
  for i, l in ipairs(lines) do
    if l.secret then return nil end   -- a hidden line: unknown, not "no condition"
    local text = trim(l.text or "")
    if i == 1 and (text == "" or (RETRIEVING_ITEM_INFO and text == RETRIEVING_ITEM_INFO)) then return nil end
    if i > 1 and isRed(l) then res.unusable = true end
    if i > 1 and F.IsLoadingLine(text) then return nil end   -- effect text not there yet: unknown
    if i > 1 and F.IsEffectLine(l) and not seen[text] then
      seen[text] = true
      local found = F.LineConds(text)
      if #found > 0 then
        res.texts[#res.texts + 1] = text
        local group = { conds = found }
        local low = text:lower()
        for _, cue in ipairs(F.TIME_CUES) do
          if F.HasWord(low, cue) then group.other = true; res.other[#res.other + 1] = text; break end
        end
        res.groups[#res.groups + 1] = group
        for _, c in ipairs(found) do
          local dup = false
          for _, x in ipairs(res.conds) do if x.key == c.key then dup = true end end
          if not dup then res.conds[#res.conds + 1] = c end
        end
      else
        local low = text:lower()
        for _, cue in ipairs(F.OTHER_CUES) do
          if low:find(cue, 1, true) then res.other[#res.other + 1] = text; break end
        end
      end
    end
  end
  return res
end

-- Cached by item copy. Unknown (not loaded, hidden line) is never cached as "no condition".
function F.Parse(link, lines)
  local key = F.CopyKey(link)
  if key and session.cache[key] ~= nil then return session.cache[key] end
  if not lines then
    if inCombat() then return nil end
    lines = F.LinesForLink(link)
  end
  local res = F.ParseLines(lines)
  if not res then F.RequestItem(idOf(link)); return nil end
  local value = (#res.conds > 0 or #res.other > 0) and res or false
  if key then session.cache[key] = value end
  return value
end
function F.IsConditional(p) return type(p) == "table" and (#p.conds > 0 or #p.other > 0) end

-- Bags and bank -------------------------------------------------------------------------------------------------------
function F.BagLists()
  local B = Enum and Enum.BagIndex
  if type(B) == "table" and B.Backpack then
    local where = {}
    for name, v in pairs(B) do
      if type(v) == "number" and type(name) == "string" then
        if name == "Backpack" or name:match("^Bag_%d+$") then where[v] = "bags"
        elseif (name == "Bank" or name:match("^BankBag_%d+$") or name:match("^CharacterBankTab_%d+$")) and where[v] ~= "bags" then
          where[v] = "bank" end
      end
    end
    local bags, bank = {}, {}
    for v, w in pairs(where) do if w == "bags" then bags[#bags + 1] = v else bank[#bank + 1] = v end end
    table.sort(bags); table.sort(bank)
    return bags, bank
  end
  -- classic numbering: 0-4 carried; -1 and the bank bags after them (no reagent bag on such a client)
  local bags = {}
  for i = 0, (NUM_BAG_SLOTS or 4) do bags[#bags + 1] = i end
  local bank = { -1 }
  for i = 1, (NUM_BANKBAGSLOTS or 6) do bank[#bank + 1] = (NUM_BAG_SLOTS or 4) + i end
  return bags, bank
end

local function numSlots(bag)
  local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  return num(call(f, bag)) or 0
end

-- { id, link } in a bag slot, or false when the slot can't be read (a hidden value).
function F.ItemAt(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = call(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) ~= "table" then return nil end
    if isSecret(info.itemID) or isSecret(info.hyperlink) then return false end
    local id = num(info.itemID)
    if not id then return nil end
    return { id = id, link = str(info.hyperlink) }
  end
  local _, _, _, _, _, _, link, _, _, id = call(GetContainerItemInfo, bag, slot)
  if isSecret(link) or isSecret(id) then return false end
  id = num(id) or idOf(link)
  if not id then return nil end
  return { id = id, link = str(link) }
end

-- Reading item tooltips is spread out: a pass reads at most SCAN_BUDGET new items, the rest a moment later.
function F.TakeBudget()
  local b = session.budget
  if b == nil then return true end
  if b <= 0 then session.short = true; return false end
  session.budget = b - 1
  return true
end
local function startPass() session.budget, session.short = F.SCAN_BUDGET, false end
local function endPass() local short = session.short; session.budget, session.short = nil, false; return short end

function F.ContinueScan()
  if session.moreTimer then return end
  session.moreTimer = true
  after(0.2, function()
    session.moreTimer = nil
    if not me or inCombat() then return end
    if session.bagsDirty and session.ownedShort then pcall(F.Owned) end
    if session.bankOpen and session.bankPending then pcall(F.ScanBank) end
    if not session.moreTimer then F.Schedule(); render() end
  end)
end

-- Conditional gear in the given bags: list of { id, link, parse, where, bag, slot }, and ok = false when any item could
-- not be read (the caller then keeps what it had).
function F.ScanBags(bags, where)
  local out, ok = {}, true
  for _, bag in ipairs(bags) do
    for slot = 1, math.min(numSlots(bag), 200) do
      local it = F.ItemAt(bag, slot)
      if it == false then ok = false
      elseif it and it.link then
        local loc = F.EquipLoc(it.link)
        if loc == nil then ok = false; F.RequestItem(it.id)
        elseif F.LOC[loc] then
          local key = F.CopyKey(it.link)
          local p = key and session.cache[key]
          if p == nil and F.TakeBudget() then p = F.Parse(it.link, F.LinesForBag(bag, slot)) end
          if p == nil then ok = false
          elseif p then out[#out + 1] = { id = it.id, link = it.link, parse = p, where = where, bag = bag, slot = slot } end
        end
      end
    end
  end
  return out, ok
end

function F.ScanWorn()
  local out, ok = {}, true
  for _, s in ipairs(F.SLOTS) do
    local raw = call(GetInventoryItemLink, "player", s)
    if isSecret(raw) then ok = false
    else
      local link = str(raw)
      if link then
        local key = F.CopyKey(link)
        local p = key and session.cache[key]
        if p == nil and F.TakeBudget() then p = F.Parse(link, F.LinesForSlot(s)) end
        if p == nil then ok = false
        elseif p then out[#out + 1] = { id = idOf(link), link = link, parse = p, where = "worn", slot = s } end
      end
    end
  end
  return out, ok
end

-- Worn and bag pieces (read again only after the bags or the gear changed). Never in combat.
function F.Owned()
  if session.owned and not session.bagsDirty then return session.owned end
  if inCombat() then return session.owned or { worn = {}, bags = {} } end
  startPass()
  local worn, okW = F.ScanWorn()
  local bags = F.BagLists()
  local inBags, okB = F.ScanBags(bags, "bags")
  local short = endPass()
  local old = session.owned
  -- a partial read keeps the old list for the part that failed: missing is not gone
  session.owned = { worn = (okW or not old) and worn or old.worn, bags = (okB or not old) and inBags or old.bags }
  session.bagsDirty = not (okW and okB)
  session.ownedShort = short
  if short then F.ContinueScan() end
  return session.owned
end

function F.ScanBank()
  if not session.bankOpen or not me or inCombat() then return end
  local _, bank = F.BagLists()
  startPass()
  local list, ok = F.ScanBags(bank, "bank")
  local short = endPass()
  -- an item still loading: keep the last good list and read again when the game has it (GET_ITEM_INFO_RECEIVED)
  session.bankPending = not ok
  if short then F.ContinueScan() end
  if not ok then return end
  local out = {}
  for i, p in ipairs(list) do
    if i > F.MAX_BANK then break end
    out[#out + 1] = { link = p.link }
  end
  me.bank, me.bankAt = out, now()
  render()
end

function F.BankPieces()
  local out = {}
  for _, b in ipairs((me and me.bank) or {}) do
    local p = F.Parse(b.link)
    if p then out[#out + 1] = { id = idOf(b.link), link = b.link, parse = p, where = "bank" } end
  end
  return out
end

-- Where you are and what you target --------------------------------------------------------------------------------
local function addPlace(set, name)
  name = str(name)
  if not name then return end
  set[name:lower()] = true
  local short = name:match("^The (.+)$")
  if short then set[short:lower()] = true end
end

-- The instance you are in (outside instances the game answers with the continent, which is not a place condition).
function F.InstanceName()
  local name, kind = call(GetInstanceInfo)
  if isSecret(kind) or kind == nil or kind == "none" then return nil end
  return str(name)
end

-- { places = { lower names }, placeLabel, target = { exists, attackable, type = key|nil, typeLabel, race = file|nil,
--   unknown = true when the target could not be read } }
function F.Context()
  local ctx = { places = {}, target = nil }
  local zone = str(call(GetRealZoneText)) or str(call(GetZoneText))
  local sub = str(call(GetSubZoneText))
  local inst = F.InstanceName()
  addPlace(ctx.places, zone); addPlace(ctx.places, sub); addPlace(ctx.places, inst)
  local M = C_Map
  if M and M.GetBestMapForUnit and M.GetMapInfo then
    local id = num(call(M.GetBestMapForUnit, "player"))
    local guard = 0
    while id and id > 0 and guard < 8 do
      guard = guard + 1
      local info = call(M.GetMapInfo, id)
      if type(info) ~= "table" then break end
      addPlace(ctx.places, info.name)
      id = num(info.parentMapID)
    end
  end
  ctx.placeLabel = inst or zone or sub
  ctx.zone, ctx.sub, ctx.inst = zone, sub, inst
  local exists = call(UnitExists, "target")
  if exists == true then
    local t = { exists = true }
    local can = call(UnitCanAttack, "player", "target")
    local dead = call(UnitIsDead, "target")
    if isSecret(can) or isSecret(dead) then t.unknown = true
    else t.attackable = can == true and dead ~= true end
    local tname = call(UnitCreatureType, "target")
    if isSecret(tname) then t.unknown = true
    else
      t.typeLabel = str(tname)
      -- a type no item names (Critter, Totem...) is still a known type: nothing fits it
      t.type = F.TypeKey(tname) or (t.typeLabel and ("other:" .. t.typeLabel:sub(1, 30))) or nil
    end
    local isPlayer = call(UnitIsPlayer, "target")
    if isSecret(isPlayer) then t.unknown, t.raceUnknown = true, true
    elseif isPlayer == true then
      local _, file = call(UnitRace, "target")
      if isSecret(file) then t.unknown, t.raceUnknown = true, true else t.race = str(file) and ("race:" .. file) or nil end
    end
    ctx.target = t
  elseif isSecret(exists) then
    ctx.target = { exists = true, unknown = true }
  end
  return ctx
end

-- Does a condition hold in this context? true / false / nil (can't tell).
function F.CondHolds(c, ctx)
  if c.kind == "place" then return ctx.places[c.key:sub(7)] == true end
  local t = ctx.target
  if not t or not t.attackable then return false end
  if c.kind == "type" then
    if t.type then return t.type == c.key end
    return nil
  end
  if c.kind == "race" then
    if t.race then return t.race == c.key end
    if t.unknown then return nil end
    return false
  end
  return nil
end

-- "fits" / "no" / "unknown" (a condition Fitwise can't check, or a target it can't read) / "idle" (needs a target).
-- One effect line: true / false / nil. Either/or inside the target names and inside the place names; both parts must
-- hold when the line names both; a season (or other unchecked) word in the line means "can't tell" at best.
function F.GroupHolds(g, ctx)
  local part = {}   -- kind ("target" / "place") -> "yes" | "no" | "?"
  for _, c in ipairs(g.conds) do
    local k = c.kind == "place" and "place" or "target"
    local h = F.CondHolds(c, ctx)
    if h == true then part[k] = "yes"
    elseif h == nil then if part[k] ~= "yes" then part[k] = "?" end
    elseif part[k] == nil then part[k] = "no" end
  end
  local r = true
  for _, v in pairs(part) do
    if v == "no" then return false end
    if v == "?" then r = nil end
  end
  if g.other and r == true then r = nil end
  return r
end

function F.Fits(p, ctx)
  if not F.IsConditional(p) then return "no" end
  local unknown, needsTarget = #p.other > 0, false
  local groups = p.groups
  if not groups then   -- a parse without line groups: every name on its own
    groups = {}
    for _, c in ipairs(p.conds) do groups[#groups + 1] = { conds = { c } } end
  end
  for _, g in ipairs(groups) do
    local h = F.GroupHolds(g, ctx)
    if h == true then return "fits" end
    if h == nil then unknown = true end
  end
  for _, c in ipairs(p.conds) do if c.kind ~= "place" then needsTarget = true end end
  if unknown and (ctx.target and ctx.target.attackable or #p.other > 0) then return "unknown" end
  if needsTarget and not (ctx.target and ctx.target.attackable) then return "idle" end
  return "no"
end

function F.CondText(p)
  local parts = {}
  for _, c in ipairs(p.conds) do
    if c.kind == "type" then parts[#parts + 1] = "vs " .. c.label
    elseif c.kind == "race" then parts[#parts + 1] = "vs " .. c.label .. " players"
    else parts[#parts + 1] = "in " .. c.label end
  end
  if #p.other > 0 then parts[#parts + 1] = "other condition (not checked)" end
  return table.concat(parts, ", ")
end

-- The fight log -----------------------------------------------------------------------------------------------------------
-- One entry per fight: { t, ty = type key | false (unreadable) | nil (no target), race, pl = "a|b" lower place names }.
function F.RecordFight(ctx)
  if not me then return end
  ctx = ctx or F.Context()
  local t = ctx.target
  -- the type is unknown (false) when you pulled without a target, with a friendly target, or it could not be read
  local e = { t = now(), ty = (t and t.attackable and t.type) or false, race = (t and t.attackable and t.race) or nil }
  -- a player whose race could not be read: race unknown (false), not "no race"
  if t and t.attackable and not t.race and t.raceUnknown then e.race = false end
  local pl = {}
  for name in pairs(ctx.places) do pl[#pl + 1] = name end
  table.sort(pl)
  e.pl = table.concat(pl, "|")
  local log = me.fights
  log[#log + 1] = e
  F.Prune()
end

function F.Prune()
  local log = me.fights
  local cut = now() - F.KEEP_DAYS * 86400
  local keep = {}
  for _, e in ipairs(log) do if (e.t or 0) >= cut then keep[#keep + 1] = e end end
  while #keep > F.MAX_FIGHTS do table.remove(keep, 1) end
  me.fights = keep
end

local function fightCtx(e)
  local ctx = { places = {}, target = nil }
  for name in (e.pl or ""):gmatch("[^|]+") do ctx.places[name] = true end
  ctx.target = { exists = true, attackable = true, type = e.ty or nil, race = e.race or nil,
    unknown = ((not e.ty) or e.race == false) or nil }
  return ctx
end

-- The fights in the window, grouped by what was fought where (most fights repeat): { { ctx, ty, n } }. Built once per
-- window refresh instead of once per piece.
function F.FightGroups(days)
  local cut = now() - (days or F.WINDOW_DAYS) * 86400
  local by, list = {}, {}
  for _, e in ipairs((me and me.fights) or {}) do
    if (e.t or 0) >= cut then
      local k = tostring(e.ty) .. "\1" .. tostring(e.race) .. "\1" .. (e.pl or "")
      local g = by[k]
      if not g then g = { ctx = fightCtx(e), ty = e.ty, n = 0 }; by[k] = g; list[#list + 1] = g end
      g.n = g.n + 1
    end
  end
  return list
end

-- How often a piece fitted your fights in the window: { fights, known, met } (known: fights whose target could be read).
function F.History(p, days, groups)
  groups = groups or F.FightGroups(days)
  local fights, known, met = 0, 0, 0
  local typeOnly = true
  for _, c in ipairs(p.conds) do if c.kind == "place" then typeOnly = false end end
  for _, g in ipairs(groups) do
    fights = fights + g.n
    local r = F.Fits(p, g.ctx)
    if r == "fits" then met = met + g.n; known = known + g.n
    elseif r ~= "unknown" and not (typeOnly and g.ty == false) then known = known + g.n end
  end
  return { fights = fights, known = known, met = met }
end

function F.FightCount(days)
  local cut = now() - (days or F.WINDOW_DAYS) * 86400
  local n = 0
  for _, e in ipairs((me and me.fights) or {}) do if (e.t or 0) >= cut then n = n + 1 end end
  return n
end

function F.HistoryText(h)
  if h.known < F.MIN_FIGHTS then return "not enough data yet (" .. plural(h.known, "fight") .. ")" end
  return "fitted " .. h.met .. " of your last " .. plural(h.known, "fight") .. " (" .. F.WINDOW_DAYS .. " days)"
end

-- Verdict for one piece: { code, text }.
--   keep (worn and useful), rare (worn, seldom fits), bank (in bags, never fits), fetch (in the bank, often fits),
--   info (nothing to do), nodata, unknown (a condition Fitwise can't check)
function F.Verdict(piece, groups)
  local p = piece.parse
  if #p.conds == 0 then return { code = "unknown", text = "its condition is not one Fitwise can check" } end
  local h = F.History(p, nil, groups)
  piece.history = h
  if h.known < F.MIN_FIGHTS then return { code = "nodata", text = F.HistoryText(h) } end
  local share = h.met / h.known
  if piece.where == "worn" then
    if share < F.RARE_SHARE then
      return { code = "rare", text = "worn, but " .. F.HistoryText(h) }
    end
    return { code = "keep", text = F.HistoryText(h) }
  elseif piece.where == "bags" then
    if h.met == 0 and h.known >= F.BANK_MIN_FIGHTS then
      return { code = "bank", text = "no fight matched it in " .. F.WINDOW_DAYS .. " days (" .. plural(h.known, "fight") .. "): a bank candidate" }
    end
    return { code = "info", text = F.HistoryText(h) }
  else
    if h.met >= F.MIN_FIGHTS and share >= F.RARE_SHARE then
      return { code = "fetch", text = "in the bank, but " .. F.HistoryText(h) }
    end
    return { code = "info", text = F.HistoryText(h) }
  end
end

-- Everything for the window: list of pieces with { link, where, parse, fits, verdict, ignored }.
function F.Collection(ctx)
  ctx = ctx or F.Context()
  local owned = F.Owned()
  local all = {}
  for _, p in ipairs(owned.worn) do all[#all + 1] = p end
  for _, p in ipairs(owned.bags) do all[#all + 1] = p end
  for _, p in ipairs(F.BankPieces()) do all[#all + 1] = p end
  local out = {}
  local groups = F.FightGroups()
  for _, p in ipairs(all) do
    local piece = { id = p.id, link = p.link, where = p.where, parse = p.parse, slot = p.slot, bag = p.bag }
    piece.fits = F.Fits(p.parse, ctx)
    piece.verdict = F.Verdict(piece, groups)
    piece.ignored = p.id ~= nil and me.ignore[p.id] == true
    out[#out + 1] = piece
  end
  local order = { fits = 1, fetch = 2, bank = 3, rare = 4 }
  table.sort(out, function(a, b)
    local oa = a.fits == "fits" and 1 or (order[a.verdict.code] or 9)
    local ob = b.fits == "fits" and 1 or (order[b.verdict.code] or 9)
    if oa ~= ob then return oa < ob end
    local na, nb = F.NameOf(a.link) or "", F.NameOf(b.link) or ""
    if na ~= nb then return na < nb end
    return (a.where or "") < (b.where or "")
  end)
  return out
end

-- The pre-pull notice ------------------------------------------------------------------------------------------------
-- { key, title, fits = { pieces in bags that fit }, wasted = { worn pieces whose bonus does nothing against this target } } or nil.
function F.Notice(ctx)
  ctx = ctx or F.Context()
  local t = ctx.target
  if not (t and t.attackable) then return nil end
  local owned = F.Owned()
  local fits, wasted = {}, {}
  local wornIds = {}
  for _, p in ipairs(owned.worn) do if p.id then wornIds[p.id] = true end end
  for _, p in ipairs(owned.bags) do
    if not (p.id and (me.ignore[p.id] or wornIds[p.id])) and not p.parse.unusable and F.Fits(p.parse, ctx) == "fits" then
      fits[#fits + 1] = p
    end
  end
  for _, p in ipairs(owned.worn) do
    if not (p.id and me.ignore[p.id]) and #p.parse.conds > 0 and #p.parse.other == 0 and F.Fits(p.parse, ctx) == "no" then
      wasted[#wasted + 1] = p
    end
  end
  if #fits == 0 and #wasted == 0 then return nil end
  local who = t.typeLabel or "this target"
  local keys = {}
  for _, p in ipairs(fits) do keys[#keys + 1] = "+" .. (F.CopyKey(p.link) or "?") end
  for _, p in ipairs(wasted) do keys[#keys + 1] = "-" .. (F.CopyKey(p.link) or "?") end
  table.sort(keys)
  return { key = (t.type or t.race or "?") .. "@" .. (ctx.placeLabel or "") .. "#" .. table.concat(keys, ","),
    title = who .. " target" .. (ctx.placeLabel and (" in " .. ctx.placeLabel) or ""), fits = fits, wasted = wasted }
end

local function names(list)
  local out = {}
  for _, p in ipairs(list) do out[#out + 1] = p.link or F.NameOf(p.link) or "?" end
  return table.concat(out, ", ")
end

function F.NoticeLine(n)
  local parts = {}
  if #n.fits > 0 then parts[#parts + 1] = "in your bags and fits now: " .. names(n.fits) end
  if #n.wasted > 0 then
    parts[#parts + 1] = "worn, its bonus does nothing here: " .. names(n.wasted)
  end
  return n.title .. " - " .. table.concat(parts, "; ") .. "."
end

function F.Quiet() return session.loginAt == nil or clock() - session.loginAt < F.QUIET end

function F.Update()
  if not me then return end
  if F.Paused() or inCombat() or F.Quiet() then return end
  local n = db.opts.notice and F.Notice() or nil
  local old = session.notice
  session.notice = n
  if not n then
    if F.HideNotice then F.HideNotice() end
    return
  end
  local d = session.dismissed[n.key]
  if d and clock() - d < F.DISMISS then
    if F.HideNotice then F.HideNotice() end
    return
  end
  if db.opts.bar and F.ShowNotice then F.ShowNotice(n) end
  if db.opts.chat and not (old and old.key == n.key) then
    local last = session.chatAt[n.key]
    if not last or clock() - last >= F.CHAT_GAP then
      session.chatAt[n.key] = clock()
      say(F.NoticeLine(n))
    end
  end
end

function F.Dismiss()
  local n = session.notice
  if n then session.dismissed[n.key] = clock() end
end

function F.Schedule()
  session.token = session.token + 1
  local t = session.token
  after(F.DEBOUNCE, function() if t == session.token then pcall(F.Update) end end)
end

-- Tooltip -----------------------------------------------------------------------------------------------------------------
function F.TooltipLines(link, lines)
  if not db or not db.opts.tooltip or F.Paused() then return {} end
  local p = F.Parse(link, lines)
  if not p then return {} end
  local out = {}
  local ctx = F.Context()
  local fits = F.Fits(p, ctx)
  local cond = F.CondText(p)
  if fits == "fits" then out[#out + 1] = { text = "Fitwise: " .. cond .. " - fits right now", r = 0.4, g = 1, b = 0.4 }
  elseif fits == "unknown" then out[#out + 1] = { text = "Fitwise: " .. cond .. " - can't tell here", r = 1, g = 0.8, b = 0.3 }
  elseif fits == "idle" then out[#out + 1] = { text = "Fitwise: " .. cond .. " - target something to check", r = 0.7, g = 0.7, b = 0.7 }
  else out[#out + 1] = { text = "Fitwise: " .. cond .. " - not here", r = 0.7, g = 0.7, b = 0.7 } end
  if #p.conds > 0 then
    out[#out + 1] = { text = "Fitwise: " .. F.HistoryText(F.History(p)), r = 0.7, g = 0.7, b = 0.7 }
  end
  return out
end

function F.OnTooltip(tip, data)
  if not db or not db.opts.tooltip or F.Paused() or not tip then return end
  local link
  if tip.GetItem then local _, l = call(tip.GetItem, tip); link = str(l) end
  if not link and type(data) == "table" then link = str(data.hyperlink) end
  if not link or not F.IsGear(link) then return end
  local lines = F.LinesFromData(data)
  if lines and #lines == 0 then lines = nil end
  for _, l in ipairs(F.TooltipLines(link, lines)) do call(tip.AddLine, tip, l.text, l.r, l.g, l.b, true) end
end

function F.InstallTooltip()
  if session.tipHooked then return end
  session.tipHooked = true
  local function want(tip) return tip == GameTooltip or tip == ItemRefTooltip end
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tip, data)
      if want(tip) then pcall(F.OnTooltip, tip, data) end
    end)
  else
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
      if tip and tip.HookScript then pcall(tip.HookScript, tip, "OnTooltipSetItem", function(t) pcall(F.OnTooltip, t) end) end
    end
  end
end

-- Init ---------------------------------------------------------------------------------------------------------------------
F.DEFAULTS = { tooltip = true, notice = true, bar = true, chat = false }
F.POINTS = { TOP = true, BOTTOM = true, LEFT = true, RIGHT = true, CENTER = true, TOPLEFT = true, TOPRIGHT = true,
  BOTTOMLEFT = true, BOTTOMRIGHT = true }

local function sanitizeFights(list)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, e in ipairs(list) do
    if type(e) == "table" and type(e.t) == "number" then
      local ty = e.ty
      if not (ty == nil or ty == false or (type(ty) == "string" and #ty <= 40)) then ty = false end
      local race
      if e.race == false then race = false elseif type(e.race) == "string" and #e.race <= 40 then race = e.race end
      local pl = type(e.pl) == "string" and e.pl:sub(1, 400) or ""
      out[#out + 1] = { t = e.t, ty = ty, race = race, pl = pl }
    end
  end
  while #out > F.MAX_FIGHTS do table.remove(out, 1) end
  return out
end

function F.Init()
  FitwiseDB = type(FitwiseDB) == "table" and FitwiseDB or {}
  db = FitwiseDB
  local opts = {}
  for k, v in pairs(F.DEFAULTS) do
    local cur
    if type(db.opts) == "table" then cur = db.opts[k] end
    if type(cur) == type(v) then opts[k] = cur else opts[k] = v end
  end
  db.opts = opts
  -- the notice position: a bad anchor would make SetPoint fail and the notice would never show again
  local pos = db.pos
  if type(pos) == "table" and F.POINTS[pos.point] and F.POINTS[pos.rel] and num(pos.x) and num(pos.y)
    and math.abs(pos.x) < 10000 and math.abs(pos.y) < 10000 then
    db.pos = { point = pos.point, rel = pos.rel, x = pos.x, y = pos.y }
  else
    db.pos = nil
  end
  FitwiseCharDB = type(FitwiseCharDB) == "table" and FitwiseCharDB or {}
  me = FitwiseCharDB
  me.paused = me.paused == true or nil
  local ignore, n = {}, 0
  for k, v in pairs(type(me.ignore) == "table" and me.ignore or {}) do
    if type(k) == "number" and v == true and n < F.MAX_IGNORE then ignore[k] = true; n = n + 1 end
  end
  me.ignore = ignore
  local bank = {}
  for _, b in ipairs(type(me.bank) == "table" and me.bank or {}) do
    if type(b) == "table" and type(b.link) == "string" and #b.link <= 1024 and b.link:find("item:%d") and #bank < F.MAX_BANK then
      bank[#bank + 1] = { link = b.link }
    end
  end
  me.bank = bank
  me.bankAt = type(me.bankAt) == "number" and me.bankAt or nil
  local places, pn = {}, 0
  for k, v in pairs(type(me.places) == "table" and me.places or {}) do
    if type(k) == "string" and #k >= 5 and #k <= 60 and v == true and pn < 200 then places[k] = true; pn = pn + 1 end
  end
  me.places = places
  me.fights = sanitizeFights(me.fights)
  F.db, F.me = db, me
end

function F.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.notice = nil
    if F.HideAll then F.HideAll() end
    say("paused on this character: no notices and no tooltip lines; fights are not logged. /fitwise on to resume.")
  else
    say("on: your conditional gear is watched again.")
    F.Schedule()
  end
  render()
end

function F.OnCombat(on)
  session.combat = on
  if on then
    if F.HideForCombat then F.HideForCombat() end
    if not F.Paused() then pcall(F.RecordFight) end
    return
  end
  F.Schedule()
end

-- Slash --------------------------------------------------------------------------------------------------------------------
F.HELP = {
  "/fitwise - your conditional gear: what fits now, what never fits your fights (bank it), what you keep needing from the bank",
  "/fitwise check - the notice for your current target in chat   /fitwise audit - the verdicts in chat",
  "/fitwise ignore <item link> | unignore <item link> | ignore clear - leave a piece out of notices",
  "/fitwise notice on|off - the pre-pull notice   /fitwise bar on|off - its small window (off: only chat if on)",
  "/fitwise chat on|off - one chat line per new notice   /fitwise tooltip on|off - the lines on item tooltips",
  "/fitwise scan - read your gear again   /fitwise forget - clear the fight log (asks first)",
  "/fitwise status   /fitwise off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function F.StatusLine()
  local parts = { F.Paused() and "paused" or "on" }
  parts[#parts + 1] = plural(F.FightCount(), "fight") .. " logged in " .. F.WINDOW_DAYS .. " days"
  if me.bankAt then
    local age = math.max(0, now() - me.bankAt)
    local days = math.floor(age / 86400)
    parts[#parts + 1] = "bank read " .. (days < 1 and "today" or (plural(days, "day") .. " ago"))
  else
    parts[#parts + 1] = "bank not read yet (open it once)"
  end
  if not db.opts.notice then parts[#parts + 1] = "notice off" elseif not db.opts.bar then parts[#parts + 1] = "bar off" end
  if db.opts.chat then parts[#parts + 1] = "chat lines on" end
  if not db.opts.tooltip then parts[#parts + 1] = "tooltip off" end
  local n = 0
  for _ in pairs(me.ignore) do n = n + 1 end
  if n > 0 then parts[#parts + 1] = plural(n, "piece") .. " ignored" end
  return table.concat(parts, " - ")
end

-- Leave a piece out of notices (or include it again); the list stays within MAX_IGNORE. false when it is full.
function F.SetIgnored(id, on)
  if not me or not num(id) then return false end
  if not on then me.ignore[id] = nil; return true end
  if me.ignore[id] then return true end
  local n = 0
  for _ in pairs(me.ignore) do n = n + 1 end
  if n >= F.MAX_IGNORE then say("the ignore list is full (" .. F.MAX_IGNORE .. ")."); return false end
  me.ignore[id] = true
  return true
end

function F.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then F.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then F.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(F.HELP) do say(l) end
  elseif cmd == "status" then say(F.StatusLine())
  elseif F.Paused() then say("paused - /fitwise on to resume")
  elseif cmd == "" or cmd == "show" then
    if F.Toggle then F.Toggle() else F.Slash("audit") end
  elseif cmd == "check" then
    if inCombat() then say("after combat."); return end
    local n = F.Notice()
    if n then say(F.NoticeLine(n))
    else
      local ctx = F.Context()
      if ctx.target and ctx.target.attackable then say("nothing to change for " .. (ctx.target.typeLabel or "this target") .. ".")
      else say("target something you can attack (out of combat) to check your gear against it.") end
    end
  elseif cmd == "audit" or cmd == "list" then
    if inCombat() then say("after combat."); return end
    local list = F.Collection()
    if #list == 0 then say("no conditional gear found on you (the bank counts once you open it).") return end
    for _, p in ipairs(list) do
      say((p.link or "?") .. " (" .. p.where .. "): " .. F.CondText(p.parse) .. " - " .. p.verdict.text .. (p.ignored and " - ignored" or ""))
    end
  elseif cmd == "ignore" or cmd == "unignore" then
    if cmd == "ignore" and larg == "clear" then
      me.ignore = {}
      say("no piece is ignored now.")
      F.Schedule(); render()
      return
    end
    local id = idOf(arg)
    if not id then say("usage: /fitwise " .. cmd .. " <shift-click an item>"); return end
    if cmd == "ignore" then
      if not F.SetIgnored(id, true) then return end
      say((str(arg) or "that item") .. " is left out of notices on this character.")
    else
      F.SetIgnored(id, false)
      say((str(arg) or "that item") .. " is back in the notices.")
    end
    F.Schedule(); render()
  elseif cmd == "notice" or cmd == "bar" or cmd == "chat" or cmd == "tooltip" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if not db.opts.notice or not db.opts.bar then if F.HideNotice then F.HideNotice() end end
    F.Schedule(); render()
  elseif cmd == "scan" then
    if inCombat() then say("after combat."); return end
    session.cache, session.terms, session.typeList, session.typeByName, session.places = {}, nil, nil, nil, nil
    session.owned, session.bagsDirty = nil, true
    local owned = F.Owned()
    say("read again: " .. plural(#owned.worn + #owned.bags, "conditional piece") .. " worn or in your bags"
      .. (session.bagsDirty and " (some items are still loading; they are read when the game has them)" or "") .. ".")
    render()
  elseif cmd == "forget" then
    if larg ~= "confirm" then
      say("this clears the fight log of this character (" .. plural(#me.fights, "fight") .. "). Type /fitwise forget confirm to do it.")
      return
    end
    me.fights = {}
    say("fight log cleared.")
    render()
  else
    for _, l in ipairs(F.HELP) do say(l) end
  end
end

-- Events -------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
F.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "PLAYER_TARGET_CHANGED", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "PLAYERBANKSLOTS_CHANGED", "GET_ITEM_INFO_RECEIVED", "ZONE_CHANGED_NEW_AREA", "ZONE_CHANGED", "ZONE_CHANGED_INDOORS",
  "PLAYER_LEVEL_UP" }) do
  pcall(f.RegisterEvent, f, e)
end

-- A slash command is claimed only when nobody else has it. Checked at PLAYER_LOGIN, when every addon has loaded.
local function slashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= F.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "FITWISE" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end
F.SlashFree = slashFree

function F.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Fitwise" then return end
    F.Init()
    SLASH_FITWISE1 = "/fitwise"
    SlashCmdList.FITWISE = F.Slash
    F.InstallTooltip()
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" and SLASH_FITWISE2 == nil and slashFree("/fit") then SLASH_FITWISE2 = "/fit" end
  if event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
    session.combat = InCombatLockdown and InCombatLockdown() == true or false
    session.loginAt = clock()
    session.bagsDirty = true
    -- the name lists (one pass over the map) are built out of combat, not at the first pull
    after(2, function() if not inCombat() and not session.terms then pcall(F.BuildTerms) end end)
    after(F.QUIET + 0.5, function() F.Schedule() end)
  elseif event == "PLAYER_REGEN_DISABLED" then F.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then F.OnCombat(false)
  elseif event == "PLAYER_TARGET_CHANGED" then
    if not inCombat() then F.Schedule() end
  elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "BAG_UPDATE_DELAYED" then
    session.bagsDirty = true
    if session.bankOpen and event == "BAG_UPDATE_DELAYED" then F.ScanBank() end
    if not inCombat() then F.Schedule(); render() end
  elseif event == "BANKFRAME_OPENED" then session.bankOpen = true; F.ScanBank()
  elseif event == "BANKFRAME_CLOSED" then session.bankOpen = false
  elseif event == "PLAYERBANKSLOTS_CHANGED" then F.ScanBank()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if session.bankOpen and session.bankPending and not inCombat() then F.ContinueScan() end
    if session.bagsDirty and not inCombat() then F.Schedule(); render() end
  elseif event == "PLAYER_LEVEL_UP" then
    -- "Requires Level" lines turn white: read the items again
    session.cache, session.bagsDirty = {}, true
    if not inCombat() then F.Schedule(); render() end
  elseif event == "ZONE_CHANGED_NEW_AREA" or event == "ZONE_CHANGED" or event == "ZONE_CHANGED_INDOORS" then
    if not inCombat() then
      local inst = F.InstanceName()
      if inst then F.LearnPlace(inst) end
      F.Schedule(); render()
    end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(F.OnEvent, ...)
  if not ok and F.debug then say("error: " .. tostring(err)) end
end)
