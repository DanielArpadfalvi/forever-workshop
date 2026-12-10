-- Skinwise: can you skin Onyxia tonight, and who in the raid can?
-- Onyxia is level 63, so the classic rule asks for Skinning 315: 15 more than the 300 a trainer teaches. The rest has to
-- come from gear (Pip's Skinner, a glove enchant, other +Skinning items), and Forever players report that the bonus only
-- counts while the item is worn. The game shows "Skinnable" in red or orange and nothing else.
-- * Your Skinning now: base rank, the bonus the game reports, and which worn item gives how much.
-- * The most you could reach with what you own (bags, and the bank as of your last visit), swap by swap.
-- * Required skill for any creature level, with raid bosses ("??", hidden level) assumed level 63 unless you say otherwise.
-- * Tooltip line on skinnable corpses (and, out of combat, on elite beasts and dragonkin): needed, yours, the swap.
-- * A one-line reminder, out of combat, when you target such a raid boss you cannot skin yet without a swap.
-- * Opt-in group check: who in the raid can skin it, who could with a swap, who cannot. Alts, seen corpses, ticket text.
-- Read-only: professions, equipped items, bags, the bank while open, unit level and type. Nothing is equipped, moved,
-- clicked or sent to chat, and no combat data is read.
Skinwise = {}
local S = Skinwise
S.VERSION = "0.1.1"
S.PREFIX = "SKINWISE"
S.SKILL_LINE = 393          -- Skinning
S.SKIN_SPELL = 8613         -- Skinning (Apprentice): its name is the profession's name in your language
S.BOSS_LEVEL = 63           -- a "??" raid boss for the estimate (Onyxia's classic level)
S.MAX_BANK = 300
S.MAX_LINK = 300
S.MAX_BONUS = 100           -- a bonus above this on one item is not believed
S.MAX_SKILL = 1000
S.MAX_MSG = 60
S.MAX_ALTS = 50
S.MAX_SEEN = 100
S.MAX_NAME = 60
S.QUERY_TIME = 60
S.REPLY_GAP = 15
S.REPLY_ANY_GAP = 3
S.DEBOUNCE = 0.4

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
S.isSecret, S.str, S.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
S.call = call
local function api(ns, name) return (type(ns) == "table" and ns[name]) or rawget(_G, name) end

local db, me
local session = { combat = false, dirty = true, pending = false, inv = nil, plan = nil, bankOpen = false, cache = {},
  query = nil, answers = {}, lastAnswer = {}, lastAny = nil, replyAfterCombat = nil, listening = false, token = 0,
  reminded = {}, lastCorpse = nil }
S.session = session

local function clockNow() return (GetTime and num(GetTime())) or 0 end
local function wallNow() return (time and num(time())) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd9a066Skinwise:|r " .. msg) end end
S.say = say
function S.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and InCombatLockdown()) and true or false
end
S.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
S.plural = plural
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
-- UTF-8-safe cut to at most n bytes
function S.Cut(s, n)
  s = str(s)
  if not s then return nil end
  if #s <= n then return s end
  local cut = s:sub(1, n)
  -- drop a broken multi-byte tail
  local i = #cut
  while i > 0 do
    local b = cut:byte(i)
    if b < 0x80 then break end
    if b >= 0xC0 then
      local need = b >= 0xF0 and 4 or (b >= 0xE0 and 3 or 2)
      if #cut - i + 1 < need then cut = cut:sub(1, i - 1) end
      break
    end
    i = i - 1
  end
  return cut
end

-- The skill rule --------------------------------------------------------------------------------------------------------
-- Classic rule (Forever guides quote the same): level 1-10 need 1, 11-20 need (level - 10) x 10, 21+ need level x 5.
function S.Required(level)
  level = num(level)
  if not level or level < 1 then return nil end
  level = math.floor(level)
  if level <= 10 then return 1 end
  if level <= 20 then return (level - 10) * 10 end
  return level * 5
end

-- Level for the rule: the unit's own, or for a hidden "??" level (-1) the boss level you set (63 by default).
-- "??" only means "10 or more levels above you": it is taken as the boss level for a world boss, or when you are
-- within 10 levels of that boss level (then nothing else can be hidden). Otherwise the level is unknown.
-- Returns level, assumed (true when the game hid it).
function S.LevelFor(rawLevel, classification)
  local l = num(rawLevel)
  if l and l >= 1 then return math.floor(l), false end
  if l and l < 1 then
    local mine = num(call(rawget(_G, "UnitLevel"), "player"))
    if classification == "worldboss" or (mine and mine + 10 >= S.BossLevel()) then return S.BossLevel(), true end
  end
  return nil, false
end

function S.BossLevel() return (db and db.opts.bosslevel) or S.BOSS_LEVEL end

-- Names -------------------------------------------------------------------------------------------------------------------
function S.SkillName()
  local n = str(call(api(C_Spell, "GetSpellName"), S.SKIN_SPELL))
  if not n then n = str((call(rawget(_G, "GetSpellInfo"), S.SKIN_SPELL))) end
  return n or (session.profName) or "Skinning"
end

local function esc(s) return (s:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1")) end

-- Reading the skill ------------------------------------------------------------------------------------------------------
-- The skill list (classic globals, or C_SkillInfo rows on 12.x). Returns row or nil, and a status:
-- "ok" (read cleanly), "collapsed" (a header is closed and the row may hide under it), "none" (no API), "error".
function S.ReadSkillLines(want)
  local n = num(call(api(C_SkillInfo, "GetNumSkillLines")))
  local info = api(C_SkillInfo, "GetSkillLineInfo")
  -- an empty list is a list that has not loaded yet, not a character without skills
  if not n or n <= 0 or not info then return nil, "none" end
  local collapsed = false
  local wantL = want and want:lower()
  for i = 1, math.min(n, 150) do
    local okr, name, isHeader, isExpanded, rank, _, modifier, max = pcall(info, i)
    if not okr then return nil, "error" end
    local line, expanded
    if type(name) == "table" and not isSecret(name) then
      local r = name
      name, isHeader, rank, modifier, max = r.name or r.skillName, r.isHeader, r.rank or r.skillRank, r.modifier or r.skillModifier,
        r.maxRank or r.skillMaxRank
      line = r.skillLineID
      if r.isCollapsed ~= nil then expanded = not r.isCollapsed else expanded = r.isExpanded ~= false end
    else
      -- classic: isExpanded is 1 for an open header and nil for a closed one
      expanded = isExpanded == 1 or isExpanded == true
    end
    if isSecret(name) or isSecret(rank) or isSecret(modifier) or isSecret(isHeader) or isSecret(expanded) then return nil, "error" end
    name = str(name)
    if name then
      if isHeader == true or isHeader == 1 then
        if not expanded then collapsed = true end
      elseif num(line) == S.SKILL_LINE or name:lower() == wantL or name:lower() == "skinning" then
        return { name = name, rank = num(rank), bonus = num(modifier), max = num(max) }, "ok"
      end
    end
  end
  return nil, collapsed and "collapsed" or "ok"
end

-- Your Skinning: { has = true, name, rank (base), bonus (from the game, nil when it did not say), max } or { has = false },
-- or nil when it could not be read cleanly (unknown: never "no skinning").
function S.ReadSkill()
  local want = S.SkillName()
  local found, profsOk, profsAny = nil, false, false
  local get, info = rawget(_G, "GetProfessions"), rawget(_G, "GetProfessionInfo")
  if get and info then
    local res = { pcall(get) }
    if res[1] then
      profsOk = true
      for i = 2, 7 do
        local idx = res[i]
        if isSecret(idx) then return nil end
        if num(idx) then
          profsAny = true
          local okp, name, _, rank, max, _, _, line, mod = pcall(info, idx)
          if not okp or isSecret(name) or isSecret(rank) or isSecret(line) or isSecret(mod) then return nil end
          local n = str(name)
          if num(line) == S.SKILL_LINE or (n and (n:lower() == want:lower() or n:lower() == "skinning")) then
            found = { name = n, rank = num(rank), max = num(max), bonus = num(mod) }
            if n then session.profName = n end
          end
        end
      end
    end
  end
  local status
  if not found or found.bonus == nil or found.rank == nil then
    local row
    row, status = S.ReadSkillLines(found and found.name or want)
    if row then
      if found then
        found.rank = found.rank or row.rank
        found.bonus = found.bonus == nil and row.bonus or found.bonus
        found.max = found.max or row.max
      else
        found = row
      end
    end
  end
  if found then
    if not found.rank or found.rank < 0 or found.rank > S.MAX_SKILL then return nil end
    if found.bonus and (found.bonus < -S.MAX_SKILL or found.bonus > S.MAX_SKILL) then found.bonus = nil end
    found.has = true
    found.name = found.name or want
    return found
  end
  -- "no Skinning" needs a clean answer: a profession list with entries, or a fully open skill list
  if profsOk and profsAny then return { has = false } end
  if status == "ok" then return { has = false } end
  return nil
end

-- Items ---------------------------------------------------------------------------------------------------------------------
function S.IdFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("item:(%-?%d+)"))
end

function S.LinkFields(link)
  local s = str(link)
  if not s then return nil end
  local body = s:match("item:([%-%d:]+)")
  if not body then return nil end
  local f = {}
  for part in (body .. ":"):gmatch("([^:]*):") do f[#f + 1] = tonumber(part) or 0 end
  return f
end

-- Item, enchant and random suffix: the enchant matters here (a glove enchant gives Skinning). The player's level and spec
-- fields are left out, so the same item does not become a new one when you level.
function S.ItemKey(link)
  local f = S.LinkFields(link)
  if not f or not f[1] or f[1] <= 0 then return nil end
  return f[1] .. ":" .. (f[2] or 0) .. ":" .. (f[7] or 0)
end

function S.EnchantOf(link)
  local f = S.LinkFields(link)
  return f and f[2] and f[2] > 0 and f[2] or nil
end

function S.NameFromLink(link)
  local s = str(link)
  if not s then return nil end
  local n = s:match("|h%[(.-)%]|h")
  if n and n ~= "" then return n end
  return nil
end

local function isLoadingText(s)
  s = str(s)
  if not s then return false end
  local r = rawget(_G, "RETRIEVING_ITEM_INFO")
  if type(r) == "string" and not isSecret(r) and r ~= "" and s:find(r, 1, true) then return true end
  return s:lower():find("retrieving item information", 1, true) ~= nil
end
S.IsLoadingText = isLoadingText

function S.EquipLoc(link)
  local f = api(C_Item, "GetItemInfoInstant")
  local loc
  if f then loc = select(4, call(f, link)) end
  if not str(loc) then
    local g = api(C_Item, "GetItemInfo")
    if g then loc = select(9, call(g, link)) end
  end
  return str(loc)
end

function S.IsCached(id)
  if not id then return false end
  local f = api(C_Item, "IsItemDataCachedByID")
  if f then
    local v = call(f, id)
    if v == false then return false end
    if v == true then return true end
  end
  local g = api(C_Item, "GetItemInfo")
  if g then return str((call(g, id))) ~= nil end
  return true
end

function S.RequestItem(id)
  if not id then return end
  local f = api(C_Item, "RequestLoadItemDataByID")
  if f then call(f, id) else local g = api(C_Item, "GetItemInfo"); if g then call(g, id) end end
end

-- Skinning bonus written on tooltip lines: "Equip: Skinning +10.", "Enchanted: Skinning +5", "+5 Skinning".
-- Built from the profession's own name in your language. Set-bonus lines ("(2) Set: ...") are not counted: they may
-- not be active. Returns the bonus (0 = none), or nil while the item is still loading.
function S.BonusFromLines(lines, skillName)
  skillName = str(skillName) or S.SkillName()
  local n = esc(skillName)
  local p1 = n .. "%s*%+%s*(%d+)"
  local p2 = "%+%s*(%d+)%s+" .. n
  local total = 0
  for i, text in ipairs(lines or {}) do
    if i > 40 then break end
    local t = str(text)
    if t and isLoadingText(t) then return nil end
    if t then
      t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
      t = trim(t)
      if not t:match("^%(%d+%)") then
        local v = tonumber(t:match(p1) or t:match(p2) or "")
        if v and v > 0 and v <= S.MAX_BONUS then total = total + v end
      end
    end
  end
  return math.min(total, S.MAX_BONUS)
end

function S.TooltipLines(link)
  local f = C_TooltipInfo and C_TooltipInfo.GetHyperlink
  if not f then return nil end
  local data = call(f, link)
  if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  local out = {}
  for i = 1, math.min(#data.lines, 40) do
    local l = data.lines[i]
    if type(l) == "table" then out[#out + 1] = l.leftText end
  end
  return out
end

-- "Unique" / "Unique-Equipped" on the tooltip: only one copy can be worn (two of them never go into a ring, trinket or
-- weapon pair). The client's own strings, with English as the fallback.
function S.UniqueFromLines(lines)
  local want = { [str(rawget(_G, "ITEM_UNIQUE")) or "Unique"] = true, [str(rawget(_G, "ITEM_UNIQUE_EQUIPPABLE")) or "Unique-Equipped"] = true,
    ["Unique"] = true, ["Unique-Equipped"] = true }
  for i, text in ipairs(lines or {}) do
    if i > 10 then break end
    local t = str(text)
    if t then
      t = trim((t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")))
      if want[t] or t:match("^Unique%-Equipped") then return true end
    end
  end
  return false
end

-- Skinning bonus of one item as linked (enchant included). 0 = none, nil = not known yet.
session.unique = {}
function S.ItemBonus(link)
  local key = S.ItemKey(link)
  if not key then return nil end
  local hit = session.cache[key]
  if hit then return hit end
  local id = S.IdFromLink(link)
  if not S.IsCached(id) then S.RequestItem(id); return nil end
  local lines = S.TooltipLines(link)
  if not lines then return nil end
  local v = S.BonusFromLines(lines)
  if v == nil then S.RequestItem(id); return nil end
  session.cache[key] = v
  if id then session.unique[id] = S.UniqueFromLines(lines) end
  return v
end

-- Can this class at this level wear the item? Armor type, weapon type, required level. Unknown: allowed.
local LEATHER = { WARRIOR = 1, PALADIN = 1, HUNTER = 1, ROGUE = 1, SHAMAN = 1, DRUID = 1 }
S.ARMOR_OK = {
  [2] = LEATHER,
  [3] = { WARRIOR = 1, PALADIN = 1, HUNTER = 40, SHAMAN = 40 },
  [4] = { WARRIOR = 40, PALADIN = 40 },
  [6] = { WARRIOR = 1, PALADIN = 1, SHAMAN = 1 },
  [7] = { PALADIN = 1 }, [8] = { DRUID = 1 }, [9] = { SHAMAN = 1 },
}
local function set(...) local t = {}; for _, k in ipairs({ ... }) do t[k] = 1 end; return t end
S.WEAPON_OK = {
  [0] = set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"), [1] = set("WARRIOR", "PALADIN", "HUNTER", "SHAMAN"),
  [2] = set("WARRIOR", "HUNTER", "ROGUE"), [3] = set("WARRIOR", "HUNTER", "ROGUE"),
  [4] = set("WARRIOR", "PALADIN", "ROGUE", "PRIEST", "SHAMAN", "DRUID"), [5] = set("WARRIOR", "PALADIN", "SHAMAN", "DRUID"),
  [6] = set("WARRIOR", "PALADIN", "HUNTER"),   -- classic druids have no polearm skill (added in a later expansion)
  [7] = set("WARRIOR", "PALADIN", "HUNTER", "ROGUE", "MAGE", "WARLOCK"), [8] = set("WARRIOR", "PALADIN", "HUNTER"),
  [10] = set("WARRIOR", "HUNTER", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"),
  [13] = set("WARRIOR", "HUNTER", "ROGUE", "SHAMAN", "DRUID"),
  [15] = set("WARRIOR", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID"),
  [16] = set("WARRIOR", "HUNTER", "ROGUE"), [18] = set("WARRIOR", "HUNTER", "ROGUE"), [19] = set("PRIEST", "MAGE", "WARLOCK"),
}
function S.CanWear(link)
  local class = str(select(2, call(rawget(_G, "UnitClass"), "player")))
  local level = num(call(rawget(_G, "UnitLevel"), "player"))
  local instant = api(C_Item, "GetItemInfoInstant")
  local classID, subID
  if instant then classID, subID = select(6, call(instant, link)) end
  classID, subID = num(classID), num(subID)
  if class and classID and subID then
    local need
    if classID == 4 then
      local t = S.ARMOR_OK[subID]
      if t then need = t[class] or false end
    elseif classID == 2 then
      local t = S.WEAPON_OK[subID]
      if t then need = t[class] or false end
    end
    if need == false then return false end
    if need and level and level < need then return false end
  end
  local info = api(C_Item, "GetItemInfo")
  local minLevel = info and num(select(5, call(info, link)))
  if minLevel and level and minLevel > level then return false end
  return true
end

-- Slots ---------------------------------------------------------------------------------------------------------------------
S.EQUIP_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
S.LOC_GROUP = {
  INVTYPE_HEAD = "head", INVTYPE_NECK = "neck", INVTYPE_SHOULDER = "shoulder", INVTYPE_CLOAK = "back",
  INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest", INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands",
  INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet", INVTYPE_FINGER = "finger",
  INVTYPE_TRINKET = "trinket", INVTYPE_WEAPON = "weapon", INVTYPE_WEAPONMAINHAND = "weapon", INVTYPE_2HWEAPON = "weapon",
  INVTYPE_WEAPONOFFHAND = "weapon", INVTYPE_SHIELD = "weapon", INVTYPE_HOLDABLE = "weapon", INVTYPE_RANGED = "ranged",
  INVTYPE_RANGEDRIGHT = "ranged", INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged",
}
S.GROUP_SLOTS = { head = { 1 }, neck = { 2 }, shoulder = { 3 }, back = { 15 }, chest = { 5 }, wrist = { 9 }, hands = { 10 },
  waist = { 6 }, legs = { 7 }, feet = { 8 }, finger = { 11, 12 }, trinket = { 13, 14 }, weapon = { 16, 17 }, ranged = { 18 } }
S.GROUP_ORDER = { "head", "neck", "shoulder", "back", "chest", "wrist", "hands", "waist", "legs", "feet", "finger", "trinket",
  "weapon", "ranged" }
S.GROUP_NAMES = { head = "Head", neck = "Neck", shoulder = "Shoulders", back = "Back", chest = "Chest", wrist = "Wrists",
  hands = "Hands", waist = "Waist", legs = "Legs", feet = "Feet", finger = "Ring", trinket = "Trinket", weapon = "Weapon",
  ranged = "Ranged" }

-- Containers -------------------------------------------------------------------------------------------------------------
local function numSlots(bag)
  local f = api(C_Container, "GetContainerNumSlots")
  return num(f and call(f, bag)) or 0
end

local function slotItem(bag, slot)
  local C = C_Container
  if C and C.GetContainerItemInfo then
    local info = call(C.GetContainerItemInfo, bag, slot)
    if type(info) == "table" then
      local link, id = str(info.hyperlink), num(info.itemID)
      if not link and C.GetContainerItemLink then link = str(call(C.GetContainerItemLink, bag, slot)) end
      if not link then return id == nil, nil end
      return true, link, id or S.IdFromLink(link)
    end
    if info ~= nil then return false end
    local link = C.GetContainerItemLink and str(call(C.GetContainerItemLink, bag, slot))
    if link then return true, link, S.IdFromLink(link) end
    return true, nil
  end
  local info = rawget(_G, "GetContainerItemInfo")
  if info then
    local icon, _, _, _, _, _, link, _, _, id = call(info, bag, slot)
    link, id = str(link), num(id)
    if link then return true, link, id or S.IdFromLink(link) end
    if icon ~= nil or id ~= nil then return false end
    return true, nil
  end
  return true, nil
end

-- Your own bags: backpack and bag slots 1-4. On 12.x bag 5 is the reagent bag (no gear there) and never a bank bag.
function S.BagIDs()
  local last = num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local out = {}
  for b = 0, math.max(0, math.min(last, 4)) do out[#out + 1] = b end
  return out
end

function S.BankIDs()
  local out, seen = {}, {}
  for b = 0, 5 do seen[b] = true end   -- your own bags and the 12.x reagent bag are never bank
  local function add(b) if b and not seen[b] then seen[b] = true; out[#out + 1] = b end end
  add(num(Enum and Enum.BagIndex and Enum.BagIndex.Bank) or -1)
  local B = C_Bank
  if B and B.FetchPurchasedBankTabIDs then
    local kind = (Enum and Enum.BankType and Enum.BankType.Character) or 0
    local ids = call(B.FetchPurchasedBankTabIDs, kind)
    if type(ids) == "table" then for i = 1, math.min(#ids, 12) do add(num(ids[i])) end end
  end
  local first = (num(rawget(_G, "NUM_BAG_SLOTS")) or 4) + 1
  local n = num(rawget(_G, "NUM_BANKBAGSLOTS")) or 7
  for b = first, first + math.min(n, 8) - 1 do add(b) end
  return out
end

function S.ReadContainers(ids, where)
  local out, ok, slotsSeen = {}, true, 0
  for _, bag in ipairs(ids) do
    local n = numSlots(bag)
    slotsSeen = slotsSeen + n
    for slot = 1, math.min(n, 200) do
      local good, link, id = slotItem(bag, slot)
      if not good then ok = false
      elseif link then out[#out + 1] = { link = link, id = id, where = where, bag = bag, slot = slot } end
    end
  end
  return out, ok, slotsSeen == 0
end

function S.ReadEquipped()
  local out, ok = {}, true
  for _, slot in ipairs(S.EQUIP_SLOTS) do
    local link = str(call(rawget(_G, "GetInventoryItemLink"), "player", slot))
    if link then
      out[slot] = { link = link, id = S.IdFromLink(link), where = "equipped", slot = slot }
    elseif num(call(rawget(_G, "GetInventoryItemID"), "player", slot)) then
      ok = false
    end
  end
  return out, ok
end

-- Bank: only items that give Skinning are kept. A read with anything unreadable keeps the old list.
function S.ScanBank()
  if not me or not session.bankOpen then return false end
  local items, ok, empty = S.ReadContainers(S.BankIDs(), "bank")
  if not ok or empty then session.bankRetry = true; return false end
  local keep = {}
  for _, it in ipairs(items) do
    local loc = S.EquipLoc(it.link)
    if not loc and not S.IsCached(it.id) then S.RequestItem(it.id); session.bankRetry = true; return false end
    if loc and S.LOC_GROUP[loc] then
      local b = S.ItemBonus(it.link)
      if b == nil then session.bankRetry = true; return false end
      if b > 0 and #keep < S.MAX_BANK then keep[#keep + 1] = { link = it.link:sub(1, S.MAX_LINK) } end
    end
  end
  session.bankRetry = nil
  me.bank = { at = wallNow(), items = keep }
  session.dirty = true
  return true
end

-- Inventory ---------------------------------------------------------------------------------------------------------------
local function makeInst(it, uid)
  local id = it.id or S.IdFromLink(it.link)
  local loc = S.EquipLoc(it.link)
  if not loc then
    if not S.IsCached(id) then S.RequestItem(id); return nil, true end
    return nil
  end
  local group = S.LOC_GROUP[loc]
  if not group then return nil end
  local bonus = S.ItemBonus(it.link)
  if bonus == nil then return nil, true end
  if it.where ~= "equipped" then
    if bonus <= 0 then return nil end   -- only items that give Skinning are candidates
    if not S.CanWear(it.link) then return nil end
  end
  return { uid = uid, link = it.link, id = id, name = S.NameFromLink(it.link) or ("item " .. tostring(id)), loc = loc,
    group = group, where = it.where, slot = it.slot, bonus = bonus, enchant = S.EnchantOf(it.link),
    unique = (id and session.unique[id]) or nil }
end

function S.Collect()
  local inv = { equipped = {}, list = {}, loading = 0, bagsOk = true, equipOk = true, bankAt = me and me.bank and me.bank.at }
  local function add(inst, loading, slot)
    if loading then inv.loading = inv.loading + 1 end
    if not inst then return end
    if slot then inv.equipped[slot] = inst end
    inv.list[#inv.list + 1] = inst
  end
  local eq, eqOk = S.ReadEquipped()
  inv.equipOk = eqOk
  for _, slot in ipairs(S.EQUIP_SLOTS) do
    local it = eq[slot]
    if it then local inst, loading = makeInst(it, string.format("e%02d", slot)); add(inst, loading, slot) end
  end
  local bags, bagsOk = S.ReadContainers(S.BagIDs(), "bags")
  inv.bagsOk = bagsOk
  for _, it in ipairs(bags) do
    local inst, loading = makeInst(it, string.format("b%02d:%03d", it.bag, it.slot))
    add(inst, loading)
  end
  if me and me.bank and type(me.bank.items) == "table" then
    for i, it in ipairs(me.bank.items) do
      local inst, loading = makeInst({ link = it.link, where = "bank" }, string.format("k%03d", i))
      add(inst, loading)
    end
  end
  return inv
end

-- Planning ------------------------------------------------------------------------------------------------------------------
local function bonusOf(inst) return inst and inst.bonus or 0 end
local ONE_HAND = { INVTYPE_WEAPON = true, INVTYPE_WEAPONMAINHAND = true }
local OFF_ONLY = { INVTYPE_SHIELD = true, INVTYPE_HOLDABLE = true, INVTYPE_WEAPONOFFHAND = true }

-- Best weapon set by Skinning: a two-hander, or main hand plus off hand. Dual wield only if you already dual wield.
function S.PlanWeapons(inv)
  local curMH, curOH = inv.equipped[16], inv.equipped[17]
  local current = bonusOf(curMH) + bonusOf(curOH)
  local best = { value = current, mh = curMH, oh = curOH, changes = 0, bank = 0 }
  local dual = curOH and (curOH.loc == "INVTYPE_WEAPON" or curOH.loc == "INVTYPE_WEAPONOFFHAND")
  -- every weapon you own, worn ones included (a worn main-hand dagger may move to the off hand when you dual wield)
  local mhs, ohs, twos = { false }, { false }, {}
  for _, it in ipairs(inv.list) do
    if it.group == "weapon" then
      if it.loc == "INVTYPE_2HWEAPON" then twos[#twos + 1] = it
      elseif ONE_HAND[it.loc] then
        mhs[#mhs + 1] = it
        if dual and it.loc == "INVTYPE_WEAPON" then ohs[#ohs + 1] = it end
      elseif OFF_ONLY[it.loc] then
        if it.loc ~= "INVTYPE_WEAPONOFFHAND" or dual then ohs[#ohs + 1] = it end
      end
    end
  end
  -- the main hand you wear may be a two-hander: then it has no off hand to pair with
  local function consider(mh, oh)
    mh, oh = mh or nil, oh or nil
    if mh and oh and (mh == oh or mh.loc == "INVTYPE_2HWEAPON") then return end
    if mh and oh and mh.id and mh.id == oh.id and (mh.unique or oh.unique) then return end   -- two copies of a unique item
    local value = bonusOf(mh) + bonusOf(oh)
    local changes = (mh ~= curMH and 1 or 0) + (oh ~= curOH and 1 or 0)
    local bank = ((mh and mh.where == "bank") and 1 or 0) + ((oh and oh.where == "bank") and 1 or 0)
    if value > best.value or (value == best.value and (changes < best.changes or (changes == best.changes and bank < best.bank))) then
      best = { value = value, mh = mh, oh = oh, changes = changes, bank = bank }
    end
  end
  for _, t in ipairs(twos) do consider(t, nil) end
  for _, m in ipairs(mhs) do for _, o in ipairs(ohs) do consider(m, o) end end
  return best, current
end

function S.PlanPair(inv, group)
  local worn = {}
  for _, s in ipairs(S.GROUP_SLOTS[group]) do worn[#worn + 1] = { slot = s, inst = inv.equipped[s] } end
  local used = {}
  for _, w in ipairs(worn) do if w.inst then used[w.inst] = true end end
  local cands = {}
  for _, it in ipairs(inv.list) do if it.group == group and not used[it] and bonusOf(it) > 0 then cands[#cands + 1] = it end end
  table.sort(cands, function(a, b)
    if bonusOf(a) ~= bonusOf(b) then return bonusOf(a) > bonusOf(b) end
    if (a.where == "bank") ~= (b.where == "bank") then return b.where == "bank" end
    return a.uid < b.uid
  end)
  local steps = {}
  for _, c in ipairs(cands) do
    table.sort(worn, function(a, b)
      if bonusOf(a.inst) ~= bonusOf(b.inst) then return bonusOf(a.inst) < bonusOf(b.inst) end
      return a.slot < b.slot
    end)
    local w = worn[1]
    local gain = bonusOf(c) - bonusOf(w.inst)
    if gain <= 0 then break end
    -- a unique item cannot go next to its own copy in the other slot
    local clash = false
    for i = 2, #worn do
      local o = worn[i].inst
      if o and c.id and o.id == c.id and (c.unique or o.unique) then clash = true end
    end
    if not clash then
      steps[#steps + 1] = { group = group, slot = w.slot, item = c, from = w.inst, gain = gain, changes = 1 }
      w.inst = c
    end
  end
  return steps
end

-- plan = { skill (S.ReadSkill result), rank, bonus, gear, other, current, possible, steps, loading, incomplete,
--          estimated (the game's bonus was not readable: worn items counted instead), unknown (skill unreadable),
--          none (no Skinning) }
function S.Plan(inv, skill)
  local plan = { steps = {}, loading = inv and inv.loading or 0, incomplete = inv and not (inv.bagsOk and inv.equipOk),
    bankAt = inv and inv.bankAt, skill = skill }
  if not skill then plan.unknown = true; return plan end
  if not skill.has then plan.none = true; return plan end
  local gear = 0
  for _, inst in pairs(inv.equipped) do gear = gear + bonusOf(inst) end
  plan.rank, plan.max, plan.gear = skill.rank, skill.max, gear
  if skill.bonus then
    plan.bonus = skill.bonus
  else
    plan.bonus, plan.estimated = gear, true
  end
  plan.current = plan.rank + plan.bonus
  plan.other = plan.bonus - gear
  for _, g in ipairs(S.GROUP_ORDER) do
    if g == "finger" or g == "trinket" then
      for _, st in ipairs(S.PlanPair(inv, g)) do plan.steps[#plan.steps + 1] = st end
    elseif g == "weapon" then
      local best, cur = S.PlanWeapons(inv)
      if best.value > cur then
        plan.steps[#plan.steps + 1] = { group = "weapon", slot = 16, item = best.mh or best.oh, mh = best.mh, oh = best.oh,
          from = inv.equipped[16], fromOH = inv.equipped[17], gain = best.value - cur, changes = math.max(1, best.changes) }
      end
    else
      local slot = S.GROUP_SLOTS[g][1]
      local worn = inv.equipped[slot]
      local bestInst, bestV = nil, bonusOf(worn)
      for _, it in ipairs(inv.list) do
        if it.group == g and it ~= worn then
          local v = bonusOf(it)
          if v > bestV or (bestInst and v == bestV and it.where == "bags" and bestInst.where == "bank") then bestInst, bestV = it, v end
        end
      end
      if bestInst then
        plan.steps[#plan.steps + 1] = { group = g, slot = slot, item = bestInst, from = worn, gain = bestV - bonusOf(worn), changes = 1 }
      end
    end
  end
  for i, st in ipairs(plan.steps) do
    st.order = i
    st.bank = ((st.mh and st.mh.where == "bank" and st.mh ~= st.from) and 1 or 0) + ((st.oh and st.oh.where == "bank" and st.oh ~= st.fromOH) and 1 or 0)
      + ((not st.mh and not st.oh and st.item and st.item.where == "bank") and 1 or 0)
  end
  table.sort(plan.steps, function(a, b)
    if a.gain ~= b.gain then return a.gain > b.gain end
    if a.bank ~= b.bank then return a.bank < b.bank end
    if a.changes ~= b.changes then return a.changes < b.changes end
    return a.order < b.order
  end)
  local sum = 0
  for _, st in ipairs(plan.steps) do sum = sum + st.gain end
  plan.possible = plan.current + sum
  return plan
end

-- Verdict for a required skill: { state = "ready"|"swap"|"short"|"unknown"|"none", need, steps (the fewest swaps,
-- biggest gain first), short (points missing even after every swap), bank (a step needs the bank) }
function S.Verdict(plan, req)
  req = num(req)
  local v = { need = req, steps = {} }
  if not plan or plan.unknown or not req then v.state = "unknown"; return v end
  if plan.none then v.state = "none"; return v end
  if plan.current >= req then v.state = "ready"; return v end
  local acc = plan.current
  for _, st in ipairs(plan.steps) do
    v.steps[#v.steps + 1] = st
    if st.bank and st.bank > 0 then v.bank = true end
    acc = acc + st.gain
    if acc >= req then v.state = "swap"; v.reach = acc; return v end
  end
  v.state = "short"
  v.short = req - plan.possible
  v.steps = {}
  -- an item still loading or unreadable may hold the missing points: the shortfall is an upper bound, not a verdict
  if (plan.loading or 0) > 0 or plan.incomplete then v.uncertain = true end
  return v
end

-- Compute (lazy) -------------------------------------------------------------------------------------------------------------
function S.Compute(force)
  if not me then return nil end
  -- no full rescan in combat: the last plan stays
  if inCombat() and session.plan and not force then return session.plan end
  if not session.dirty and session.plan and not force then return session.plan end
  local skill = S.ReadSkill()
  local inv = S.Collect()
  session.inv = inv
  session.plan = S.Plan(inv, skill)
  session.dirty = false
  session.computedAt = clockNow()
  S.SaveAlt(session.plan)
  return session.plan
end

function S.GetPlan() return S.Compute() end

function S.MarkDirty()
  session.dirty = true
  if S.IsShown and S.IsShown() then S.Schedule() end
end

function S.Schedule()
  if session.pending then return end
  session.pending = true
  after(S.DEBOUNCE, function()
    session.pending = false
    if inCombat() then return end
    if S.IsShown and S.IsShown() then S.Compute(); S.Changed("data") end
  end)
end

-- Alts: a clean read only. A failed or partial read never replaces what is stored.
function S.CharKey()
  local name, realm = call(rawget(_G, "UnitFullName") or rawget(_G, "UnitName"), "player")
  name = str(name)
  if not name then return nil end
  realm = str(realm) or str(call(rawget(_G, "GetNormalizedRealmName"))) or "?"
  return name .. "-" .. realm:gsub("[%s%-]", "")
end

function S.SaveAlt(plan)
  if not db or not plan or plan.unknown or plan.incomplete or (plan.loading or 0) > 0 then return end
  local key = S.CharKey()
  if not key then return end
  local class = str(select(2, call(rawget(_G, "UnitClass"), "player")))
  if plan.none then
    db.alts[key] = { none = true, class = class, at = wallNow() }
  else
    db.alts[key] = { rank = plan.rank, now = plan.current, possible = plan.possible, class = class, at = wallNow(),
      estimated = plan.estimated or nil }
  end
  -- cap: the oldest goes first
  local keys = {}
  for k in pairs(db.alts) do keys[#keys + 1] = k end
  if #keys > S.MAX_ALTS then
    table.sort(keys, function(a, b) return (db.alts[a].at or 0) < (db.alts[b].at or 0) end)
    for i = 1, #keys - S.MAX_ALTS do db.alts[keys[i]] = nil end
  end
end

-- Units -------------------------------------------------------------------------------------------------------------------------
-- Creature type, from the game's own names (Beast = 1, Dragonkin = 2) with English as the fallback.
function S.TypeNames()
  if session.typeNames then return session.typeNames end
  local out = { beast = { ["beast"] = true }, dragonkin = { ["dragonkin"] = true } }
  local f = api(C_CreatureInfo, "GetCreatureTypeInfo")
  for id, k in pairs({ [1] = "beast", [2] = "dragonkin" }) do
    local info = f and call(f, id)
    local n = type(info) == "table" and str(info.name)
    if n then out[k][n:lower()] = true end
  end
  session.typeNames = out
  return out
end

function S.IsSkinType(unit)
  local t = str(call(rawget(_G, "UnitCreatureType"), unit))
  if not t then return nil end
  local names = S.TypeNames()
  local low = t:lower()
  return (names.beast[low] or names.dragonkin[low]) and true or false
end

-- The tooltip says the corpse can be skinned: the client's own "Skinnable" line (UNIT_SKINNABLE_LEATHER).
function S.HasSkinnableLine(lines)
  local want = str(rawget(_G, "UNIT_SKINNABLE_LEATHER")) or "Skinnable"
  for i, l in ipairs(lines or {}) do
    if i > 30 then break end
    local t = str(l)
    if t then
      t = trim(t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
      if t == want or t == "Skinnable" then return true end
    end
  end
  return false
end

local BIG = { worldboss = true, elite = true, rareelite = true, rare = true }

-- What the tooltip line says for a unit. lines: the tooltip's left texts. Returns text, kind ("corpse"/"living") or nil.
function S.UnitLine(unit, lines)
  if not db or not db.opts.tooltip or S.Paused() then return nil end
  if call(rawget(_G, "UnitIsPlayer"), unit) == true then return nil end
  local dead = call(rawget(_G, "UnitIsDead"), unit)
  if isSecret(dead) then return nil end
  local kind, class
  if dead == true then
    if not S.HasSkinnableLine(lines) then return nil end
    kind = "corpse"
    class = str(call(rawget(_G, "UnitClassification"), unit))
  else
    -- a living elite or boss beast or dragonkin, out of combat: what you would need if it can be skinned
    if inCombat() then return nil end
    class = str(call(rawget(_G, "UnitClassification"), unit))
    if not class or not BIG[class] then return nil end
    if S.IsSkinType(unit) ~= true then return nil end
    kind = "living"
  end
  local level, assumed = S.LevelFor(call(rawget(_G, "UnitLevel"), unit), class)
  if not level then return nil end
  local req = S.Required(level)
  if kind == "corpse" then S.NoteCorpse(unit, level, req, assumed) end
  -- in combat the last plan is used as it is (no rescan); with none yet, nothing is said
  local plan
  if inCombat() then plan = session.plan else plan = S.Compute() end
  if not plan then return nil end
  local v = S.Verdict(plan, req)
  if v.state == "none" then return nil end
  return S.VerdictLine(v, plan, level, assumed, kind == "living"), kind
end

function S.SwapText(steps)
  local parts = {}
  for _, st in ipairs(steps) do
    local it = st.mh or st.oh or st.item
    if st.group == "weapon" then
      local names = {}
      if st.mh and st.mh ~= st.from then names[#names + 1] = st.mh.name .. S.WhereText(st.mh) end
      if st.oh and st.oh ~= st.fromOH then names[#names + 1] = st.oh.name .. S.WhereText(st.oh) end
      parts[#parts + 1] = table.concat(names, " + ") .. " +" .. st.gain
    else
      parts[#parts + 1] = (it and it.name or "?") .. S.WhereText(it) .. " +" .. st.gain
    end
  end
  return table.concat(parts, ", ")
end

function S.VerdictLine(v, plan, level, assumed, ifSkinnable)
  local head = string.format("Skinwise: %sneeds %d (level %d%s)", ifSkinnable and "if skinnable, " or "", v.need, level,
    assumed and ", hidden boss level taken as " .. level or "")
  if v.state == "unknown" then return head .. "; your Skinning could not be read yet." end
  local you = string.format("you have %d", plan.current)
  if v.state == "ready" then return head .. "; " .. you .. ": enough." end
  if v.state == "swap" then
    return head .. "; " .. you .. ". Equip " .. S.SwapText(v.steps) .. " for " .. v.reach .. "."
  end
  if v.uncertain then return head .. "; " .. you .. ", up to " .. v.short .. " short (some of your items could not be read yet)." end
  return head .. "; " .. you .. ", " .. v.short .. " short even with what you own."
end

function S.WhereText(inst)
  if not inst then return "" end
  if inst.where == "bank" then return " (bank)" end
  if inst.where == "bags" then return " (bags)" end
  return ""
end

-- Corpses seen with the "Skinnable" line: name, level, required, zone. Data from your own client.
function S.NoteCorpse(unit, level, req, assumed)
  local name = S.Cut(str(call(rawget(_G, "UnitName"), unit)), S.MAX_NAME)
  if not name or not db then return end
  local zone = S.Cut(str(call(rawget(_G, "GetRealZoneText"))) or str(call(rawget(_G, "GetZoneText"))), S.MAX_NAME)
  local e = db.seen[name]
  if not e then
    local n = 0
    for _ in pairs(db.seen) do n = n + 1 end
    if n >= S.MAX_SEEN then
      local oldest, at
      for k, x in pairs(db.seen) do if not at or (x.at or 0) < at then oldest, at = k, x.at or 0 end end
      if oldest then db.seen[oldest] = nil end
    end
    e = {}
    db.seen[name] = e
  end
  e.level, e.req, e.assumed, e.zone, e.at = level, req, assumed or nil, zone or e.zone, wallNow()
  session.lastCorpse = { name = name, level = level, req = req, assumed = assumed, zone = zone, at = wallNow() }
end

-- One reminder per creature per session: you target a raid or dungeon boss-type beast or dragonkin, out of combat, and
-- you cannot skin it as you stand, but could with a swap (or cannot at all).
function S.OnTarget()
  if not db or not db.opts.remind or S.Paused() or inCombat() then return end
  local inst, kind = call(rawget(_G, "IsInInstance"))
  if inst ~= true or (kind ~= "raid" and kind ~= "party") then return end
  local unit = "target"
  if call(rawget(_G, "UnitExists"), unit) ~= true then return end
  if call(rawget(_G, "UnitIsDead"), unit) ~= false then return end
  if call(rawget(_G, "UnitIsPlayer"), unit) == true then return end
  local class = str(call(rawget(_G, "UnitClassification"), unit))
  if class ~= "worldboss" and class ~= "elite" and class ~= "rareelite" then return end
  if S.IsSkinType(unit) ~= true then return end
  local rawLevel = num(call(rawget(_G, "UnitLevel"), unit))
  local level, assumed = S.LevelFor(rawLevel, class)
  -- an ordinary elite at or below 60 needs at most 300: only bosses and level 61+ are worth a line
  if not level or level <= 60 then return end
  local name = S.Cut(str(call(rawget(_G, "UnitName"), unit)), S.MAX_NAME)
  if not name or session.reminded[name] then return end
  local plan = S.Compute()
  local v = S.Verdict(plan, S.Required(level))
  if v.state ~= "swap" and v.state ~= "short" then return end
  -- not reminded on a guess: an item still loading may close the gap (the next target change tries again)
  if v.uncertain then return end
  session.reminded[name] = true
  local line = S.VerdictLine(v, plan, level, assumed, true):gsub("^Skinwise: ", "")
  say(name .. " " .. line .. (v.state == "swap" and " Forever players report the bonus counts only while worn." or "")
    .. " (/skin remind off)")
end

-- Group check (opt-in) ----------------------------------------------------------------------------------------------------------
local function myRealm()
  local r = str(call(rawget(_G, "GetNormalizedRealmName")))
  if not r then r = str(call(rawget(_G, "GetRealmName"))); if r then r = r:gsub("[%s%-]", "") end end
  return r
end

function S.FullName(name, realm)
  name = str(name)
  if not name then return nil end
  if name:find("-", 1, true) then return name end
  realm = str(realm) or myRealm()
  if realm then return name .. "-" .. realm:gsub("[%s%-]", "") end
  return name
end

function S.ShortName(full)
  full = str(full)
  if not full then return "?" end
  local base, realm = full:match("^([^%-]+)%-(.+)$")
  if base and realm == myRealm() then return base end
  return full
end

function S.InGroup() return (IsInGroup and IsInGroup()) and true or false end
function S.InRaid() return (IsInRaid and IsInRaid()) and true or false end
function S.GroupChannel()
  if not S.InGroup() then return nil end
  if call(IsInGroup, rawget(_G, "LE_PARTY_CATEGORY_INSTANCE") or 2) == true then return "INSTANCE_CHAT" end
  return S.InRaid() and "RAID" or "PARTY"
end

function S.Roster()
  if not S.InGroup() then return nil end
  local out = {}
  local n = num(call(GetNumGroupMembers)) or 0
  local units = {}
  if S.InRaid() then for i = 1, math.min(n, 40) do units[#units + 1] = "raid" .. i end
  else
    units[1] = "player"
    for i = 1, math.min(math.max(n - 1, 0), 4) do units[#units + 1] = "party" .. i end
  end
  local unknown = rawget(_G, "UNKNOWNOBJECT")
  for _, u in ipairs(units) do
    local name, realm = call(rawget(_G, "UnitFullName") or UnitName, u)
    name = str(name)
    if name and name ~= unknown and name ~= "Unknown" then out[#out + 1] = { unit = u, full = S.FullName(name, realm) } end
  end
  return out
end

function S.IsMember(full)
  local roster = S.Roster()
  if not roster or not full then return false end
  for _, r in ipairs(roster) do if r.full == full then return true end end
  return false
end

function S.MyFullName()
  local name, realm = call(rawget(_G, "UnitFullName") or UnitName, "player")
  return S.FullName(name, realm)
end

local function chatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  return call(f) == true
end

function S.SendAddon(msg, channel)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f or not channel then return false end
  local ok, r = pcall(f, S.PREFIX, msg, channel)
  if not ok then return false end
  local success = (Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success) or 0
  return r == nil or r == true or r == success
end

function S.UpdateListening()
  local f = S.eventFrame
  if not f then return end
  local want = me ~= nil and not S.Paused() and (db.opts.share or (session.query ~= nil))
  if want and not session.listening then pcall(f.RegisterEvent, f, "CHAT_MSG_ADDON"); session.listening = true
  elseif not want and session.listening then pcall(f.UnregisterEvent, f, "CHAT_MSG_ADDON"); session.listening = false end
end

-- "A1:0" (no Skinning) or "A1:1:<rank>:<now>:<possible>". nil when your skill cannot be read (no answer then).
function S.AnswerText()
  local plan = S.Compute(true)
  if not plan or plan.unknown then return nil end
  if plan.none then return "A1:0" end
  local function c(v) return math.max(0, math.min(S.MAX_SKILL, math.floor(v))) end
  return string.format("A1:1:%d:%d:%d", c(plan.rank), c(plan.current), c(math.max(plan.current, plan.possible)))
end

function S.ParseAnswer(msg)
  msg = str(msg)
  if not msg or #msg > S.MAX_MSG then return nil end
  if msg == "A1:0" then return { none = true } end
  local r, n, p = msg:match("^A1:1:(%d+):(%d+):(%d+)$")
  r, n, p = tonumber(r), tonumber(n), tonumber(p)
  if not r or not n or not p then return nil end
  if r > S.MAX_SKILL or n > S.MAX_SKILL or p > S.MAX_SKILL then return nil end
  return { rank = r, now = n, possible = math.max(n, p) }
end

function S.Ask(level)
  if S.Paused() then say("paused - /skin on to resume"); return false end
  if inCombat() then say("not in combat; nothing was sent. Ask again after the fight."); return false end
  local channel = S.GroupChannel()
  if not channel then say("you are not in a group."); return false end
  if session.query and clockNow() - session.query.at < S.QUERY_TIME then
    say("a check is still collecting answers (" .. math.ceil(S.QUERY_TIME - (clockNow() - session.query.at)) .. " s left).")
    return false
  end
  if chatLocked() then say("addon messages are locked right now (boss encounter); nothing was sent."); return false end
  local lvl = num(level) and math.floor(level) or S.BossLevel()
  session.token = session.token + 1
  local q = { at = clockNow(), token = session.token, channel = channel, level = lvl }
  local old = session.query
  session.query = q
  S.UpdateListening()
  if not S.SendAddon("Q1", channel) then
    session.query = old
    S.UpdateListening()
    say("the game did not send the check (throttled or locked); nothing was asked. Try again in a moment.")
    return false
  end
  session.answers = {}
  local mine = S.MyFullName()
  local a = S.ParseAnswer(S.AnswerText())
  if mine and a then a.at = clockNow(); a.self = true; session.answers[mine] = a end
  local token = q.token
  after(S.QUERY_TIME, function() S.EndQuery(token) end)
  say(string.format("asked your group (level %d needs %d). Players with Skinwise and sharing on answer within a minute.",
    lvl, S.Required(lvl)))
  S.Changed("group")
  return true
end

function S.EndQuery(token)
  local q = session.query
  if not q or q.token ~= token then return end
  session.query = nil
  session.lastLevel = q.level
  S.UpdateListening()
  S.Changed("group")
end

function S.Reply(asker)
  local channel = S.GroupChannel()
  if not channel or chatLocked() then return false end
  local text = S.AnswerText()
  if not text then return false end
  if S.SendAddon(text, channel) then
    session.lastAnswer[asker] = clockNow()
    session.lastAny = clockNow()
    return true
  end
  return false
end

function S.OnAddonMessage(prefix, msg, channel, sender)
  if isSecret(prefix) or prefix ~= S.PREFIX then return end
  if S.Paused() then return end
  if isSecret(msg) or isSecret(channel) or isSecret(sender) then return end
  if channel ~= "RAID" and channel ~= "PARTY" and channel ~= "INSTANCE_CHAT" then return end
  msg = str(msg)
  if not msg or #msg > S.MAX_MSG then return end
  if msg == "Q1" then
    if not db.opts.share then return end
  elseif not session.query then
    return   -- an answer nobody here asked for: dropped before any other work
  end
  local who = S.FullName(sender)
  if not who or who == S.MyFullName() then return end
  -- one answer per sender per check (the answers table is emptied when a new check starts)
  if msg ~= "Q1" and session.answers[who] then return end
  if not S.IsMember(who) then return end
  if msg == "Q1" then
    local t = clockNow()
    if session.lastAnswer[who] and t - session.lastAnswer[who] < S.REPLY_GAP then return end
    if session.lastAny and t - session.lastAny < S.REPLY_ANY_GAP then return end
    if inCombat() then session.replyAfterCombat = { who = who, at = t }; return end
    S.Reply(who)
    return
  end
  local a = S.ParseAnswer(msg)
  if not a then return end
  a.at = clockNow()
  session.answers[who] = a
  S.Changed("group")
end

-- Rows: { full, name, state ("ready"/"swap"/"short"/"none"/"noanswer"), now, possible, self }
function S.GroupRows(level)
  level = num(level) or (session.query and session.query.level) or session.lastLevel or S.BossLevel()
  local req = S.Required(level)
  local rows, seen = {}, {}
  local member = {}
  for _, r in ipairs(S.Roster() or {}) do member[r.full] = true end
  for full, a in pairs(session.answers) do
    if a.self or member[full] then
      seen[full] = true
      local state
      if a.none then state = "none"
      elseif a.now >= req then state = "ready"
      elseif a.possible >= req then state = "swap"
      else state = "short" end
      rows[#rows + 1] = { full = full, name = S.ShortName(full), state = state, now = a.now, possible = a.possible, self = a.self }
    end
  end
  for _, r in ipairs(S.Roster() or {}) do
    if not seen[r.full] then rows[#rows + 1] = { full = r.full, name = S.ShortName(r.full), state = "noanswer" } end
  end
  local order = { ready = 1, swap = 2, short = 3, none = 4, noanswer = 5 }
  table.sort(rows, function(a, b)
    if order[a.state] ~= order[b.state] then return order[a.state] < order[b.state] end
    if (a.now or -1) ~= (b.now or -1) then return (a.now or -1) > (b.now or -1) end
    return a.full < b.full
  end)
  return rows, level, req
end

function S.GroupLine(level)
  local rows, lvl, req = S.GroupRows(level)
  local c = { ready = 0, swap = 0, short = 0, none = 0, noanswer = 0 }
  for _, r in ipairs(rows) do c[r.state] = c[r.state] + 1 end
  local line = string.format("Level %d (needs %d): %d can skin now, %d with a swap, %d short", lvl, req, c.ready, c.swap, c.short)
  if c.none > 0 then line = line .. string.format(", %d without Skinning", c.none) end
  if c.noanswer > 0 then line = line .. string.format(", %d without an answer", c.noanswer) end
  return line .. "."
end

-- Text -------------------------------------------------------------------------------------------------------------------------
S.LEVELS = { 60, 61, 62, 63 }

function S.SkillLine(plan)
  if plan.unknown then return "Skinning could not be read yet (the profession list is still loading or a header is closed)." end
  if plan.none then return "This character has no Skinning." end
  local line = string.format("Skinning %d", plan.current)
  if plan.estimated then
    line = line .. string.format(" (base %d + %d from worn items; the game's own bonus was not readable)", plan.rank, plan.gear)
  else
    line = line .. string.format(" (base %d", plan.rank)
    if plan.bonus ~= 0 then line = line .. string.format(" %s %d", plan.bonus < 0 and "-" or "+", math.abs(plan.bonus)) end
    line = line .. ")"
  end
  if plan.possible > plan.current then line = line .. string.format("; up to %d with what you own", plan.possible) end
  return line .. "."
end

function S.Notes(plan)
  local out = {}
  if not plan then return out end
  if (plan.loading or 0) > 0 then out[#out + 1] = plural(plan.loading, "item") .. " still loading: the numbers may still rise." end
  if plan.incomplete then out[#out + 1] = "Some items could not be read yet; open the window again in a moment." end
  if not plan.estimated and plan.other and plan.other > 0 then
    out[#out + 1] = string.format("%d of the bonus does not come from a worn item Skinwise could read (a buff, or an item worded differently).", plan.other)
  elseif not plan.estimated and plan.other and plan.other < 0 then
    out[#out + 1] = string.format("Worn items say +%d, the game counts +%d: some bonus is not applied right now.", plan.gear, plan.bonus)
  end
  if not plan.bankAt then out[#out + 1] = "Bank not seen yet on this character: visit a banker once to include it."
  elseif not session.bankOpen then
    local age = plan.bankAt > 0 and (wallNow() - plan.bankAt) or nil
    if not age or age < 0 then out[#out + 1] = "Bank items as of an earlier visit (time unknown)."
    elseif age >= 86400 then out[#out + 1] = "Bank items as of your visit " .. plural(math.floor(age / 86400), "day") .. " ago."
    elseif age >= 3600 then out[#out + 1] = "Bank items as of your visit " .. plural(math.floor(age / 3600), "hour") .. " ago." end
  end
  return out
end

function S.LevelLine(plan, level)
  local req = S.Required(level)
  local v = S.Verdict(plan, req)
  local head = string.format("Level %d%s needs %d: ", level, level == S.BossLevel() and " (raid boss, e.g. Onyxia)" or "", req)
  if v.state == "ready" then return head .. "yes.", v end
  if v.state == "swap" then return head .. "with " .. S.SwapText(v.steps) .. ".", v end
  if v.state == "short" and v.uncertain then return head .. "up to " .. v.short .. " short (some of your items could not be read yet).", v end
  if v.state == "short" then return head .. v.short .. " short even with what you own.", v end
  return head .. "unknown.", v
end

function S.PlanToChat(plan)
  say(S.SkillLine(plan))
  if plan.unknown or plan.none then return end
  local levels = {}
  for _, l in ipairs(S.LEVELS) do levels[#levels + 1] = l end
  if S.BossLevel() ~= S.BOSS_LEVEL then levels[#levels + 1] = S.BossLevel() end
  for _, l in ipairs(levels) do say("  " .. (S.LevelLine(plan, l))) end
  for _, n in ipairs(S.Notes(plan)) do say(n) end
end

-- Worn items that give Skinning, for the window and the ticket text.
function S.WornBonusItems()
  local out = {}
  local inv = session.inv
  if not inv then return out end
  for _, slot in ipairs(S.EQUIP_SLOTS) do
    local it = inv.equipped[slot]
    if it and it.bonus and it.bonus > 0 then out[#out + 1] = it end
  end
  return out
end

-- Text for a support ticket: only what Skinwise read, labelled as such.
function S.TicketText()
  local plan = S.Compute(true)
  -- text from the game (names, zone) goes into an edit box: a "|" there would start an escape code
  local function safe(s) return (tostring(s):gsub("|", "||")) end
  local out = {}
  out[#out + 1] = "Skinning report (read by the Skinwise addon from my client, " .. (date and date("%Y-%m-%d %H:%M") or "") .. ")"
  local lvl = num(call(rawget(_G, "UnitLevel"), "player"))
  out[#out + 1] = "Character level: " .. (lvl and tostring(lvl) or "unknown")
  if not plan or plan.unknown then out[#out + 1] = "Skinning: could not be read."
  elseif plan.none then out[#out + 1] = "Skinning: not learned on this character."
  elseif plan.estimated then
    out[#out + 1] = string.format("Skinning (estimated): %d (base %d shown by the game; the game's bonus value was not readable, so +%d is counted from worn items).",
      plan.current, plan.rank, plan.gear)
  else
    out[#out + 1] = string.format("Skinning shown by the game: %d (base %d, bonus %s%d).", plan.current, plan.rank,
      plan.bonus < 0 and "-" or "+", math.abs(plan.bonus))
  end
  if plan and not plan.unknown and not plan.none then
    local worn = {}
    for _, it in ipairs(S.WornBonusItems()) do worn[#worn + 1] = string.format("%s (item %s, +%d)", safe(it.name), tostring(it.id), it.bonus) end
    out[#out + 1] = "Worn items with a Skinning bonus: " .. (#worn > 0 and table.concat(worn, "; ") or "none")
  end
  local c = session.lastCorpse
  if c then
    out[#out + 1] = string.format("Last corpse with the Skinnable line: %s, level %d%s, %s. Classic rule: needs %d.", safe(c.name), c.level,
      c.assumed and " (hidden level, taken as " .. c.level .. ")" or "", c.zone and safe(c.zone) or "zone unknown", c.req)
  end
  out[#out + 1] = "What happened: (describe it here)"
  return table.concat(out, "\n")
end

-- Hints when you are short: classic sources (names only; Forever may add more).
S.HINTS = {
  "Pip's Skinner (one-hand dagger, Skinning +10): The Beast, Upper Blackrock Spire.",
  "Enchant Gloves - Skinning (+5): an enchanter can put it on any gloves.",
}

function S.StatusLine()
  local parts = {}
  parts[#parts + 1] = "boss level " .. S.BossLevel()
  parts[#parts + 1] = "sharing " .. (db.opts.share and "on" or "off")
  parts[#parts + 1] = "tooltip " .. (db.opts.tooltip and "on" or "off")
  parts[#parts + 1] = "reminder " .. (db.opts.remind and "on" or "off")
  if me.bank and me.bank.at then parts[#parts + 1] = "bank: " .. plural(#me.bank.items, "Skinning item") else parts[#parts + 1] = "bank not seen yet" end
  if S.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, ", ") .. "."
end

function S.AltRows()
  local rows = {}
  for k, a in pairs(db.alts) do rows[#rows + 1] = { key = k, a = a } end
  -- who can skin now first, then who could with a swap
  table.sort(rows, function(x, y)
    local nx, ny = x.a.none and -1 or (x.a.now or 0), y.a.none and -1 or (y.a.now or 0)
    if nx ~= ny then return nx > ny end
    local px, py = x.a.possible or 0, y.a.possible or 0
    if px ~= py then return px > py end
    return x.key < y.key
  end)
  return rows
end

function S.AgeText(at)
  at = num(at)
  if not at or at <= 0 then return "time unknown" end
  local age = wallNow() - at
  if age < 0 then return "time unknown" end
  if age < 3600 then return "now" end
  if age < 86400 then return plural(math.floor(age / 3600), "hour") .. " ago" end
  return plural(math.floor(age / 86400), "day") .. " ago"
end

function S.AltLine(row)
  local a = row.a
  if a.none then return string.format("%s: no Skinning (%s)", S.ShortName(row.key), S.AgeText(a.at)) end
  local req = S.Required(S.BossLevel())
  local verdict = a.now >= req and "can skin a raid boss" or (a.possible >= req and "can with a swap" or "short")
  return string.format("%s: %d now, up to %d - %s (%s)", S.ShortName(row.key), a.now, a.possible, verdict, S.AgeText(a.at))
end

-- Changes, settings, init -------------------------------------------------------------------------------------------------------
local listeners = {}
function S.OnChange(fn) listeners[#listeners + 1] = fn end
function S.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

S.DEFAULTS = { tooltip = true, share = false, remind = true }

-- Saved variables are rebuilt from scratch: only known fields of the right type, capped.
function S.Init()
  local old = type(SkinwiseDB) == "table" and SkinwiseDB or {}
  local fresh = { opts = {}, alts = {}, seen = {} }
  local o = type(old.opts) == "table" and old.opts or {}
  for k, v in pairs(S.DEFAULTS) do
    if type(o[k]) == "boolean" then fresh.opts[k] = o[k] else fresh.opts[k] = v end
  end
  if type(o.bosslevel) == "number" and o.bosslevel == o.bosslevel and o.bosslevel >= 1 and o.bosslevel <= 100 then
    fresh.opts.bosslevel = math.floor(o.bosslevel)
  end
  local function skill(v) return type(v) == "number" and v == v and v >= 0 and v <= S.MAX_SKILL end
  local n = 0
  if type(old.alts) == "table" then
    for k, a in pairs(old.alts) do
      if n >= S.MAX_ALTS then break end
      if type(k) == "string" and #k <= 80 and type(a) == "table" and type(a.at) == "number" and a.at == a.at then
        local class = (type(a.class) == "string" and #a.class <= 20) and a.class or nil
        if a.none == true then fresh.alts[k] = { none = true, at = a.at, class = class }; n = n + 1
        elseif skill(a.rank) and skill(a.now) and skill(a.possible) then
          fresh.alts[k] = { rank = math.floor(a.rank), now = math.floor(a.now), possible = math.max(math.floor(a.now), math.floor(a.possible)),
            at = a.at, class = class, estimated = a.estimated == true or nil }
          n = n + 1
        end
      end
    end
  end
  n = 0
  if type(old.seen) == "table" then
    for k, e in pairs(old.seen) do
      if n >= S.MAX_SEEN then break end
      if type(k) == "string" and #k <= S.MAX_NAME and type(e) == "table" and type(e.level) == "number" and e.level == e.level
        and e.level >= 1 and e.level <= 100 then
        local lvl = math.floor(e.level)
        fresh.seen[k] = { level = lvl, req = S.Required(lvl), assumed = e.assumed == true or nil,
          zone = (type(e.zone) == "string" and #e.zone <= S.MAX_NAME) and e.zone or nil,
          at = (type(e.at) == "number" and e.at == e.at) and e.at or 0 }
        n = n + 1
      end
    end
  end
  SkinwiseDB = fresh
  db = fresh
  local oc = type(SkinwiseCharDB) == "table" and SkinwiseCharDB or {}
  local mine = { paused = oc.paused == true or nil }
  local b = type(oc.bank) == "table" and oc.bank or nil
  if b and type(b.items) == "table" then
    local items = {}
    for _, it in ipairs(b.items) do
      if #items >= S.MAX_BANK then break end
      if type(it) == "table" and type(it.link) == "string" and #it.link <= S.MAX_LINK and S.ItemKey(it.link) then
        items[#items + 1] = { link = it.link }
      end
    end
    mine.bank = { at = (type(b.at) == "number" and b.at == b.at) and b.at or 0, items = items }
  end
  SkinwiseCharDB = mine
  me = mine
  S.db, S.me = db, me
  session.dirty = true
end

function S.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.query = nil
    session.replyAfterCombat = nil
    if S.HideAll then S.HideAll() end
    say("paused on this character: no window, tooltip lines, reminders or answers to group checks. /skin on to resume.")
  else
    say("on.")
    S.MarkDirty()
  end
  S.UpdateListening()
  S.Changed("paused")
end

function S.OnCombat(on)
  session.combat = on
  if on then return end
  local pend = session.replyAfterCombat
  session.replyAfterCombat = nil
  if pend and clockNow() - pend.at <= S.QUERY_TIME and db.opts.share and not S.Paused() and S.IsMember(pend.who) then
    S.Reply(pend.who)
  end
  if session.dirty and S.IsShown and S.IsShown() then S.Schedule() end
end

-- Slash ---------------------------------------------------------------------------------------------------------------------------
S.HELP = {
  "/skin - open the window (your Skinning, what you could reach, who in the group can skin)",
  "/skin check - the same in chat   /skin <level> - what a creature of that level needs, e.g. /skin 62",
  "/skin ask [level] - ask your group who can skin it (raid boss = level 63; only players with sharing on answer)",
  "/skin share on|off - answer group checks with your Skinning numbers (off by default)",
  "/skin bosslevel <number> - the level a hidden-level (??) boss counts as (63 by default)",
  "/skin alts - your characters   /skin seen - skinnable corpses you have seen   /skin ticket - text for a support ticket",
  "/skin tooltip on|off - tooltip lines   /skin remind on|off - the one-line reminder when you target a boss you cannot skin yet",
  "/skin status   /skin test - a sample   /skin off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function S.Sample()
  local knife = { uid = "s1", name = "Pip's Skinner", group = "weapon", where = "bags", bonus = 10 }
  local gloves = { uid = "s2", name = "Gloves of the Hunt", group = "hands", where = "bank", bonus = 5 }
  return { rank = 300, bonus = 0, gear = 0, other = 0, current = 300, possible = 315, bankAt = 1, loading = 0,
    steps = { { group = "weapon", slot = 16, item = knife, mh = knife, gain = 10, changes = 1, bank = 0 },
      { group = "hands", slot = 10, item = gloves, gain = 5, changes = 1, bank = 1 } } }
end

function S.Slash(input)
  if not me then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then S.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then S.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(S.HELP) do say(l) end
  elseif S.Paused() and cmd ~= "status" then say("paused - /skin on to resume")
  elseif cmd == "" or cmd == "show" then
    if S.Toggle then S.Toggle() else S.PlanToChat(S.Compute(true)) end
  elseif cmd == "check" then
    if inCombat() then say("after combat."); return end
    S.MarkDirty()
    S.PlanToChat(S.Compute(true))
  elseif cmd:match("^%d+$") then
    local lvl = tonumber(cmd)
    if lvl < 1 or lvl > 100 then say("a level from 1 to 100, e.g. /skin 62"); return end
    if inCombat() then say("after combat."); return end
    local plan = S.Compute(true)
    say(S.SkillLine(plan))
    if not plan.unknown and not plan.none then say("  " .. (S.LevelLine(plan, lvl))) end
  elseif cmd == "ask" or cmd == "who" then
    local lvl = arg:match("^%d+$") and tonumber(arg)
    if lvl and (lvl < 1 or lvl > 100) then say("usage: /skin ask [level 1-100]"); return end
    S.Ask(lvl)
  elseif cmd == "share" or cmd == "tooltip" or cmd == "remind" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    if cmd == "share" then
      say(db.opts.share and "sharing on: when someone in your group asks, Skinwise answers with your Skinning numbers (nothing else)."
        or "sharing off: group checks get no answer from you.")
      S.UpdateListening()
    else
      say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    end
    S.Changed("opts")
  elseif cmd == "bosslevel" then
    local v = arg:match("^%d+$") and tonumber(arg)
    if not v or v < 1 or v > 100 then say("usage: /skin bosslevel <1-100> (63 by default)"); return end
    db.opts.bosslevel = (v ~= S.BOSS_LEVEL) and v or nil
    say(string.format("a hidden-level boss now counts as level %d (needs %d).", v, S.Required(v)))
    S.Changed("opts")
  elseif cmd == "alts" then
    local rows = S.AltRows()
    if #rows == 0 then say("no characters stored yet."); return end
    for _, r in ipairs(rows) do say("  " .. S.AltLine(r)) end
  elseif cmd == "seen" then
    local rows = {}
    for k, e in pairs(db.seen) do rows[#rows + 1] = { k = k, e = e } end
    table.sort(rows, function(a, b) if a.e.level ~= b.e.level then return a.e.level > b.e.level end return a.k < b.k end)
    if #rows == 0 then say("no skinnable corpses seen yet."); return end
    for i, r in ipairs(rows) do
      if i > 15 then say("  and " .. (#rows - 15) .. " more in the window."); break end
      say(string.format("  %s: level %d%s, needs %d%s", r.k, r.e.level, r.e.assumed and " (hidden)" or "", r.e.req,
        r.e.zone and (", " .. r.e.zone) or ""))
    end
  elseif cmd == "ticket" then
    if S.ShowTicket then S.ShowTicket() else for l in S.TicketText():gmatch("[^\n]+") do say(l) end end
  elseif cmd == "status" then say(S.StatusLine())
  elseif cmd == "test" then
    say("sample (nothing is stored):")
    S.PlanToChat(S.Sample())
  else
    for _, l in ipairs(S.HELP) do say(l) end
  end
end

-- Event frame -------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
S.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED",
  "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "GET_ITEM_INFO_RECEIVED",
  "GROUP_ROSTER_UPDATE", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "PLAYER_TARGET_CHANGED", "PLAYER_LEVEL_UP" }) do
  pcall(f.RegisterEvent, f, e)
end

function S.ClaimSlash()
  -- claim /skin only if no other addon has it (checked at PLAYER_LOGIN, when every addon has registered its own)
  local SLASH_TAKEN = false
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash["/SKIN"] ~= nil and hash["/SKIN"] ~= S.Slash then SLASH_TAKEN = true end
  pcall(function()
    for k, v in pairs(_G) do
      if type(k) == "string" and k:sub(1, 6) == "SLASH_" and k:sub(1, 14) ~= "SLASH_SKINWISE" and type(v) == "string"
        and not isSecret(v) and v:lower() == "/skin" then
        SLASH_TAKEN = true
      end
    end
  end)
  SLASH_SKINWISE1 = "/skinwise"
  if not SLASH_TAKEN then SLASH_SKINWISE2 = "/skin" end
  SlashCmdList.SKINWISE = S.Slash
  return not SLASH_TAKEN
end

function S.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Skinwise" then return end
    S.Init()
    SLASH_SKINWISE1 = "/skinwise"
    SlashCmdList.SKINWISE = S.Slash
    local reg = api(C_ChatInfo, "RegisterAddonMessagePrefix")
    if reg then call(reg, S.PREFIX) end
    if S.InitUI then S.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first
  if event == "PLAYER_REGEN_DISABLED" then S.OnCombat(true); return end
  if event == "PLAYER_REGEN_ENABLED" then S.OnCombat(false); return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and InCombatLockdown()) and true or false
    if SLASH_SKINWISE2 == nil then S.ClaimSlash() end
    S.UpdateListening()
    return
  end
  if event == "CHAT_MSG_ADDON" then S.OnAddonMessage(...); return end
  if event == "PLAYER_TARGET_CHANGED" then S.OnTarget(); return end
  if event == "BANKFRAME_OPENED" then
    session.bankOpen = true
    after(0.3, function() if session.bankOpen then S.ScanBank(); S.MarkDirty() end end)
    return
  end
  if event == "BANKFRAME_CLOSED" then session.bankOpen = false; return end
  if event == "PLAYERBANKSLOTS_CHANGED" then
    if session.bankOpen then S.ScanBank() end
    S.MarkDirty()
    return
  end
  if event == "GROUP_ROSTER_UPDATE" then
    if not S.InGroup() then session.query = nil; session.answers = {}; session.replyAfterCombat = nil; S.UpdateListening() end
    S.Changed("group")
    return
  end
  if event == "GET_ITEM_INFO_RECEIVED" then
    if session.plan and (session.plan.loading or 0) > 0 then S.MarkDirty() end
    if session.bankOpen and session.bankRetry then S.ScanBank() end
    return
  end
  if event == "BAG_UPDATE_DELAYED" then
    if session.bankOpen then S.ScanBank() end
    S.MarkDirty()
    return
  end
  -- PLAYER_EQUIPMENT_CHANGED, SKILL_LINES_CHANGED, CHAT_MSG_SKILL, PLAYER_LEVEL_UP
  S.MarkDirty()
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(S.OnEvent, ...)
  if not ok and S.debug then say("error: " .. tostring(err)) end
end)
