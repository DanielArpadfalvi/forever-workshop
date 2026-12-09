-- Scrollwise: what is in my scroll pile, and what is worth doing with it?
-- WoW: Forever gives mages Comprehension: enciphered scrolls drop from mobs for every class, only a mage can decipher
-- them, each one takes its own bag slot, and the deciphered scrolls are imbues for one weapon type, familiars, attack
-- scrolls and three rare weapon upgrades. Scrollwise reads your bags and skill and tells you, out of combat:
-- * Enciphered scrolls by tier: how many you can decipher now, how many slots they take, and whether your own recent
--   deciphers of that tier still gave skill (learned from your casts, never guessed).
-- * Deciphered scrolls: which fit the weapon in your hand and your level, which familiar or imbue is your best, and
--   whether you hold the base weapon for Saber, Blade or Wit.
-- * Study (once an hour at a library) and your Light Feathers; your other characters' scrolls, including the
--   non-mages who carry scrolls only a mage can use.
-- * A one-line note when a familiar is gone after a loading screen (players report this), with the scrolls left.
-- Read-only: it never uses, moves or deletes an item, sends no chat or addon messages and makes no protected calls.
Scrollwise = {}
local S = Scrollwise
S.VERSION = "0.1.0"
S.DATA_DATE = "2026-12-09"     -- when the item data was checked (Wowhead WoW: Forever tooltips)
S.CAP = 60                     -- Forever's level cap, even when the client says more
S.SETTLE = 3                   -- seconds after a loading screen before the familiar is checked
S.LOGIN_QUIET = 10             -- seconds after login or /reload with no notes
S.DECIPHER_WAIT = 4            -- seconds a Comprehend Scroll cast waits for the bags to show its result
S.ITEM_WAIT = 1                -- seconds to gather item-info answers before one rescan
S.AURA_WAIT = 0.5              -- seconds to gather aura changes before one read
S.MAX_CHARS = 60
S.MAX_RECENT = 20
S.MAX_RESULTS = 40
S.FAMILIAR_MIN_LEFT = 60       -- a familiar with less than this left is not reported as lost
S.SKILL_NAME = "Comprehension"
S.COMPREHEND = 1296017         -- Comprehend Scroll (Wowhead, WoW: Forever)
S.FEATHER = 17056              -- Light Feather
S.BUNDLE = 277651              -- Bundle of Scrolls
S.STUDY_NAME = "Study"
S.STUDY_HOUR = 3600            -- guides: Study can be used once an hour
S.BAGS = { 0, 1, 2, 3, 4 }     -- backpack and the four general bags; the reagent bag (5) holds no scrolls

-- Enciphered scrolls (item id = tier). Required Comprehension per tier, from the items' own tooltips on Wowhead.
S.TIER_REQ = { 1, 15, 50, 175 }
S.CIPHER = {
  [211786] = 1, [211785] = 1, [211780] = 1, [211787] = 1,                         -- CHAP BALK WELLES, CWAL, KWYJIBO, LOWER PING WHOMEVER
  [211854] = 2, [211855] = 2, [211853] = 2, [211784] = 2,                         -- OMIT KESA, STHENIC LUNATE, VOCE WELL, WUBBA WUBBA
  [213543] = 3, [213544] = 3, [213545] = 3, [213546] = 3, [213547] = 3,           -- UPDOG, TOPAZ YORAK, PEATCHY ATTAX, SHOOBEEDOOP, THAW WORDS
  [281015] = 4, [281016] = 4, [281017] = 4, [281018] = 4,                         -- DOST OREM, FORGOT HOOF THUD, KEEP CLEF FOCI, RARE SERVICHI RADAR
}

-- Deciphered scrolls. kind: imbue, familiar, attack, foe, utility, upgrade. weapon: what an imbue needs.
-- line/power: imbues of one kind that only differ in size (a bigger one makes the smaller one spare).
S.SCROLLS = {
  { id = 274947, name = "Scroll of Imbue Lesser Flame", kind = "imbue", weapon = "staff", level = 5, line = "fire", power = 4, what = "+4 Fire spell damage" },
  { id = 275067, name = "Scroll of Imbue Chillknife", kind = "imbue", weapon = "dagger", level = 5, what = "chance to chill on hit" },
  { id = 275069, name = "Scroll of Rat Familiar", kind = "familiar", level = 5, int = 2 },
  { id = 213564, name = "Scroll of Minor Evocation", kind = "utility", what = "300 mana over 4 sec" },
  { id = 215257, name = "Scroll of Comprehension", kind = "utility", what = "+15 Comprehension for 1 hour" },
  { id = 277483, name = "Scroll of Frog Familiar", kind = "familiar", level = 16, int = 6 },
  { id = 277484, name = "Scroll of Confuse Beast", kind = "foe", level = 16, what = "a Beast does 15% less Physical damage to you" },
  { id = 277485, name = "Scroll of Imbue Frost", kind = "imbue", weapon = "staff", level = 16, line = "frost", power = 8, what = "+8 Frost spell damage" },
  { id = 277486, name = "Scroll of Imbue Striking", kind = "imbue", weapon = "staff", level = 16, what = "chance of an Arcane Missile" },
  { id = 277487, name = "Scroll of Imbue Baleflame", kind = "imbue", weapon = "staff", level = 16, what = "-2 Fire resistance on targets" },
  { id = 277488, name = "Scroll of Imbue Iceknife", kind = "imbue", weapon = "dagger", level = 16, what = "chance to freeze on hit" },
  { id = 277489, name = "Scroll of Imbue Spark", kind = "imbue", weapon = "sword", level = 16, what = "Fire Blast cooldown can reset when you are struck in melee" },
  { id = 217495, name = "Scroll of Cryoblast", kind = "attack", level = 16, what = "Frost damage in 5 yards" },
  { id = 213550, name = "Scroll of Polymorph: Odd Melon", kind = "utility", level = 16, what = "polymorphs a target into an Odd Melon" },
  { id = 213548, name = "Scroll of Liminal Passage", kind = "utility", what = "teleport to a party member; you both must be resting at an inn or city" },
  { id = 277491, name = "Scroll of Rebuke Elemental", kind = "foe", level = 25, what = "an Elemental (level 50 or lower) takes 15% more spell damage" },
  { id = 277492, name = "Scroll of Khadgar's Unlocking", kind = "utility", level = 25, what = "opens a lock of difficulty 125 or lower" },
  { id = 277493, name = "Scroll of Cat Familiar", kind = "familiar", level = 25, int = 12 },
  { id = 277494, name = "Scroll of Imbue Accuracy", kind = "imbue", weapon = "staff", level = 25, what = "+0.5% spell hit" },
  { id = 277495, name = "Scroll of Imbue Quickening", kind = "imbue", weapon = "staff", level = 25, what = "faster wand attacks" },
  { id = 277496, name = "Scroll of Imbue Balefrost", kind = "imbue", weapon = "staff", level = 25, what = "-3 Frost resistance on targets" },
  { id = 277497, name = "Scroll of Imbue Flame", kind = "imbue", weapon = "staff", level = 25, line = "fire", power = 12, what = "+12 Fire spell damage" },
  { id = 277498, name = "Scroll of Imbue Manablade", kind = "imbue", weapon = "dagger", level = 25, what = "chance to restore mana on hit" },
  { id = 277499, name = "Scroll of Greater Cryoblast", kind = "attack", level = 46, what = "Frost damage in 5 yards" },
  { id = 277500, name = "Scroll of Imbue Greater Flame", kind = "imbue", weapon = "staff", level = 46, line = "fire", power = 20, what = "+20 Fire spell damage" },
  { id = 277501, name = "Scroll of Imbue Greater Frost", kind = "imbue", weapon = "staff", level = 46, line = "frost", power = 20, what = "+20 Frost spell damage" },
  { id = 277502, name = "Scroll of Imbue Precision", kind = "imbue", weapon = "staff", level = 46, what = "+1% critical hit chance" },
  { id = 277503, name = "Scroll of Imbue Spellbreak", kind = "imbue", weapon = "staff", level = 46, what = "see the scroll" },
  { id = 277490, name = "Scroll of the Saber", kind = "upgrade", base = 273637, baseName = "Blade of Silverlaine", makes = "Coldflame Saber",
    from = "Baron Silverlaine, Shadowfang Keep" },
  { id = 217496, name = "Scroll of the Blade", kind = "upgrade", base = 7714, baseName = "Hypnotic Blade", makes = "Narpas Sword",
    from = "Arcanist Doan, Scarlet Monastery Library" },
  { id = 277504, name = "Scroll of Wit", kind = "upgrade", base = 13964, baseName = "Witchblade", makes = "Wit's Edge",
    from = "Darkmaster Gandling, Scholomance" },
}
S.BY_ID, S.BY_NAME, S.BASES = {}, {}, {}
for _, e in ipairs(S.SCROLLS) do
  S.BY_ID[e.id] = e
  S.BY_NAME[e.name:lower()] = e
  if e.base then S.BASES[e.base] = e end
end
S.KIND_TEXT = { imbue = "imbue", familiar = "familiar", attack = "attack scroll", foe = "scroll against one kind of foe",
  utility = "utility scroll", upgrade = "weapon upgrade" }
S.WEAPON_SUB = { [10] = "staff", [15] = "dagger", [7] = "sword", [8] = "sword" }   -- Enum.ItemWeaponSubclass

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v)
  if isSecret(v) then return nil end
  if v == true or v == 1 then return true end
  if v == false or v == 0 or v == nil then return false end
  return nil
end
S.isSecret, S.str, S.num, S.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
local function api(space, name)
  local t = rawget(_G, space)
  local f = type(t) == "table" and t[name] or nil
  if type(f) == "function" then return f end
end
-- the modern C_ function first, the classic global as a fallback
local function pick(space, name, global) return api(space, name) or (type(rawget(_G, global or name)) == "function" and rawget(_G, global or name)) or nil end
S.call, S.api, S.pick = call, api, pick

local db, me
local session = { combat = false, scan = nil, pending = nil, token = 0, itemToken = 0, auraToken = 0, loadToken = 0,
  quietUntil = 0, familiar = nil, beforeLoading = nil, loading = false, waitNote = nil, skillUps = 0, imbue = nil,
  clearAsk = nil, spells = nil }
S.session = session

local function clockNow() return num(call(rawget(_G, "GetTime"))) or 0 end
local function now() return num(call(rawget(_G, "time"))) or 0 end
S.clockNow, S.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffb08cf0Scrollwise:|r " .. msg) end end
S.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
S.plural = plural
S.GREY = "|cff9d9d9d"

function S.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return call(rawget(_G, "InCombatLockdown")) == true
end
S.InCombat = inCombat
local function quiet() return clockNow() < (session.quietUntil or 0) end
S.Quiet = quiet
function S.StartLoginQuiet() session.quietUntil = clockNow() + S.LOGIN_QUIET end

local listeners = {}
function S.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end
S.Changed = changed

-- Text -------------------------------------------------------------------------------------------------------------------------
-- Cuts a string to at most n bytes without splitting a UTF-8 character.
function S.Cut(s, n)
  s = tostring(s or "")
  n = math.max(0, math.floor(n or 0))
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end
-- Text from the game shown in chat: a lone "|" would start an escape code.
function S.Plain(s) return (tostring(s or ""):gsub("|", "||")) end
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
S.trim = trim

-- "Scroll of Cat Familiar" -> "Cat Familiar"
function S.Short(name) return (tostring(name or ""):gsub("^Scroll of the ", ""):gsub("^Scroll of ", "")) end

function S.Span(sec)
  sec = num(sec)
  if not sec or sec < 0 then return nil end
  if sec < 60 then return "under a minute" end
  if sec < 3600 then return plural(math.floor(sec / 60), "minute") end
  local h, m = math.floor(sec / 3600), math.floor((sec % 3600) / 60)
  if m > 0 then return plural(h, "hour") .. " " .. plural(m, "minute") end
  return plural(h, "hour")
end

function S.Ago(sec)
  sec = num(sec)
  if not sec or sec < 60 then return "just now" end
  if sec < 3600 then return plural(math.floor(sec / 60), "minute") .. " ago" end
  if sec < 86400 then return plural(math.floor(sec / 3600), "hour") .. " ago" end
  return plural(math.floor(sec / 86400), "day") .. " ago"
end

-- Reading the game ---------------------------------------------------------------------------------------------------------------
function S.Level()
  local l = num(call(rawget(_G, "UnitLevel"), "player"))
  if not l or l <= 0 then return nil end
  return math.min(math.floor(l), S.CAP)
end

-- "MAGE", another class token, or nil when unreadable
function S.Class()
  local _, token = call(rawget(_G, "UnitClass"), "player")
  return str(token)
end
function S.IsMage() local c = S.Class(); if c == nil then return nil end return c == "MAGE" end

function S.CharKey()
  local name = str(call(rawget(_G, "UnitName"), "player"))
  local realm = str(call(rawget(_G, "GetRealmName")))
  if not name then return nil end
  return realm and (name .. "-" .. realm) or name
end

-- Item name, or nil while the client is still loading it (unknown, not "no name").
function S.ItemName(id)
  if not num(id) then return nil end
  local e = S.BY_ID[id]
  if e then return e.name end
  local f = pick("C_Item", "GetItemInfo", "GetItemInfo")
  local name = str(call(f, id))
  if name then return name end
  local byId = api("C_Item", "GetItemNameByID")
  return str(call(byId, id))
end

function S.RequestItem(id)
  local f = api("C_Item", "RequestLoadItemDataByID")
  if f and num(id) then pcall(f, id) end
end

-- classID, subClassID of an item, or nil
function S.ItemClass(id)
  local f = pick("C_Item", "GetItemInfoInstant", "GetItemInfoInstant")
  if not f or not num(id) then return nil end
  local ok, _, _, _, _, _, classID, subID = pcall(f, id)
  if not ok then return nil end
  return num(classID), num(subID)
end

-- Count of an item in your bags (equipped included, bank not); nil when unreadable.
function S.Count(id)
  local f = pick("C_Item", "GetItemCount", "GetItemCount")
  return num(call(f, id, false))
end

-- What the main hand holds: "staff", "dagger", "sword", "other", "none", or nil when unreadable.
function S.MainHand()
  local f = rawget(_G, "GetInventoryItemID")
  if type(f) ~= "function" then return nil end
  local ok, id = pcall(f, "player", 16)
  if not ok or isSecret(id) then return nil end
  if id == nil then return "none" end
  id = num(id)
  if not id then return nil end
  local classID, subID = S.ItemClass(id)
  if classID == nil or subID == nil then return nil end
  if classID ~= 2 then return "other" end
  return S.WEAPON_SUB[subID] or "other"
end

local function minSkillPattern()
  local fmt = str(rawget(_G, "ITEM_MIN_SKILL")) or "Requires %s (%d)"
  local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
  return "^" .. p .. "$"
end
S.MinSkillPattern = minSkillPattern

-- The Comprehension skill a bag item's tooltip asks for, or nil.
function S.TooltipSkill(bag, slot)
  local f = api("C_TooltipInfo", "GetBagItem")
  if not f then return nil end
  local ok, data = pcall(f, bag, slot)
  if not ok or type(data) ~= "table" or isSecret(data) or type(data.lines) ~= "table" then return nil end
  local pat = minSkillPattern()
  for i = 1, math.min(#data.lines, 30) do
    local line = data.lines[i]
    local text = type(line) == "table" and str(line.leftText)
    if text then
      local skill, need = text:match(pat)
      if skill == S.SKILL_NAME then return num(tonumber(need)) end
    end
  end
  return nil
end

function S.TierFromReq(req)
  req = num(req)
  if not req then return nil end
  for t = #S.TIER_REQ, 1, -1 do if req >= S.TIER_REQ[t] then return t end end
  return 1
end

-- Comprehension: rank (with temporary bonus), base rank, max, how it was read ("skill", "seen" or nil).
-- The skill list is a global on older clients and C_SkillInfo (table rows) on 12.x; GetProfessions is tried too.
function S.ReadSkill()
  local n = num(call(pick("C_SkillInfo", "GetNumSkillLines", "GetNumSkillLines")))
  local info = pick("C_SkillInfo", "GetSkillLineInfo", "GetSkillLineInfo")
  if n and info then
    for i = 1, math.min(n, 80) do
      local a, isHeader, _, rank, temp, mod, max = call(info, i)
      if type(a) == "table" and not isSecret(a) then
        a, isHeader, rank, temp, mod, max = a.name or a.skillName, a.isHeader, a.rank or a.skillRank, a.tempPoints,
          a.modifier or a.skillModifier, a.maxRank or a.skillMaxRank
      end
      if str(a) == S.SKILL_NAME and not bool(isHeader) then
        local r = num(rank)
        if r then
          return r + (num(temp) or 0) + (num(mod) or 0), r, num(max), "skill"
        end
      end
    end
  end
  local get, pinfo = rawget(_G, "GetProfessions"), rawget(_G, "GetProfessionInfo")
  if type(get) == "function" and type(pinfo) == "function" then
    local ok, a, b, c, d, e, f6 = pcall(get)
    if ok then
      for _, v in ipairs({ a or false, b or false, c or false, d or false, e or false, f6 or false }) do
        if num(v) then
          local name, _, rank, max, _, _, _, mod = call(pinfo, v)
          if str(name) == S.SKILL_NAME and num(rank) then return num(rank) + (num(mod) or 0), num(rank), num(max), "skill" end
        end
      end
    end
  end
  if me and me.skillSeen and num(me.skillSeen.rank) then return me.skillSeen.rank, me.skillSeen.rank, nil, "seen" end
  return nil
end

-- The skill cap: the client's own max when it is known, otherwise the guides' rule (5 per level, at most 300).
function S.SkillCap(max)
  if num(max) and max > 0 then return max, "client" end
  local l = S.Level()
  if not l then return nil end
  return math.min(300, l * 5), "guide"
end

-- One bag slot: item id and stack size, or false for an empty slot, or nil when unreadable.
function S.ReadSlot(bag, slot)
  local f = api("C_Container", "GetContainerItemInfo")
  if f then
    local ok, info = pcall(f, bag, slot)
    if not ok or isSecret(info) then return nil end
    if info == nil then return false end
    if type(info) ~= "table" then return nil end
    local id, count = num(info.itemID), num(info.stackCount)
    if not id then return nil end
    return id, count or 1
  end
  local g = rawget(_G, "GetContainerItemInfo")
  if type(g) ~= "function" then return nil end
  local ok, icon, count, _, _, _, _, link, _, _, id = pcall(g, bag, slot)
  if not ok then return nil end
  if isSecret(icon) or isSecret(id) or isSecret(link) then return nil end
  if icon == nil and id == nil and link == nil then return false end
  id = num(id) or (str(link) and tonumber(link:match("item:(%d+)")))
  if not id then return nil end
  return id, num(count) or 1
end

function S.NumSlots(bag)
  return num(call(pick("C_Container", "GetContainerNumSlots", "GetContainerNumSlots"), bag))
end

-- Classifies one item id: "cipher", tier | "scroll", entry | "other", name | "bundle" | nil (anything else) | "loading".
function S.Classify(id, bag, slot)
  if S.CIPHER[id] then return "cipher", S.CIPHER[id] end
  if S.BY_ID[id] then return "scroll", S.BY_ID[id] end
  if id == S.BUNDLE then return "bundle" end
  local name = S.ItemName(id)
  if not name then return "loading" end
  -- an enciphered scroll this list does not know yet: "Scroll: WORDS IN CAPITALS"
  if name:match("^Scroll: [%u%d%p ]+$") then
    return "cipher", S.TierFromReq(bag and S.TooltipSkill(bag, slot)) or 0
  end
  local e = S.BY_NAME[name:lower()]
  if e then return "scroll", e end
  -- other scrolls a decipher can give (Classic stat scrolls): only remembered by name for the decipher log
  if name:match("^Scroll of ") then return "other", name end
  return nil
end

-- Reads the bags. Returns a scan, or nil when any slot could not be read (a missing read is not "gone").
function S.Scan()
  local scan = { enc = {}, encTotal = 0, encSlots = 0, names = {}, dec = {}, decTotal = 0, decSlots = 0, bundles = 0,
    other = {}, loading = 0, tierOf = {}, at = clockNow() }
  for t = 0, #S.TIER_REQ do scan.enc[t] = { n = 0, slots = 0 } end
  for _, bag in ipairs(S.BAGS) do
    local n = S.NumSlots(bag)
    if n == nil then return nil end
    for slot = 1, math.min(n, 64) do
      local id, count = S.ReadSlot(bag, slot)
      if id == nil then return nil end
      if id then
        local kind, x = S.Classify(id, bag, slot)
        if kind == "cipher" then
          local e = scan.enc[x] or scan.enc[0]
          e.n, e.slots = e.n + count, e.slots + 1
          scan.encTotal, scan.encSlots = scan.encTotal + count, scan.encSlots + 1
          -- keyed by item id: a name that loads between two scans must not look like one scroll gone and another come
          scan.names[id] = (scan.names[id] or 0) + count
          scan.tierOf[id] = x
        elseif kind == "scroll" then
          local d = scan.dec[x.id]
          if not d then d = { n = 0, slots = 0 }; scan.dec[x.id] = d end
          d.n, d.slots = d.n + count, d.slots + 1
          scan.decTotal, scan.decSlots = scan.decTotal + count, scan.decSlots + 1
        elseif kind == "other" then
          scan.other[x] = (scan.other[x] or 0) + count
        elseif kind == "bundle" then
          scan.bundles = scan.bundles + count
        elseif kind == "loading" then
          scan.loading = scan.loading + 1
          S.RequestItem(id)
        end
      end
    end
  end
  return scan
end

-- The tier of an enciphered scroll by name, from the last scan's knowledge (or 0 when unknown).
function S.TierOfName(name)
  for id, t in pairs(S.CIPHER) do if S.ItemName(id) == name then return t end end
  return 0
end

-- Familiars and imbues ----------------------------------------------------------------------------------------------------------
-- The spell each catalogued scroll casts, read from the client once: { [spellID] = entry }, { [spell name] = entry }
function S.ScrollSpells()
  if session.spells then return session.spells end
  local f = pick("C_Item", "GetItemSpell", "GetItemSpell")
  local byId, byName, missing = {}, {}, false
  for _, e in ipairs(S.SCROLLS) do
    if e.kind == "familiar" or e.kind == "imbue" then
      local name, id = call(f, e.id)
      name, id = str(name), num(id)
      if id then byId[id] = e end
      if name then byName[name] = e end
      if not name and not id then missing = true end
    end
  end
  local out = { byId = byId, byName = byName }
  if not missing then session.spells = out end
  return out
end

-- Your familiar buff: { entry, name, left } | false (none) | nil (could not be read). Out of combat only.
function S.ReadFamiliar()
  if inCombat() then return nil end
  local spells = S.ScrollSpells()
  local get = api("C_UnitAuras", "GetAuraDataByIndex")
  local legacy = rawget(_G, "UnitBuff")
  for i = 1, 40 do
    local name, spellId, expires
    if get then
      local ok, a = pcall(get, "player", i, "HELPFUL")
      if not ok then return nil end
      if a == nil then break end
      if type(a) == "table" and not isSecret(a) then name, spellId, expires = a.name, a.spellId, a.expirationTime end
    elseif type(legacy) == "function" then
      local ok, n, _, _, _, _, exp, _, _, _, sid = pcall(legacy, "player", i)
      if not ok then return nil end
      if n == nil then break end
      name, spellId, expires = n, sid, exp
    else
      return nil
    end
    name, spellId, expires = str(name), num(spellId), num(expires)
    local e = (spellId and spells.byId[spellId]) or (name and spells.byName[name])
    if not e and name and name:match(" Familiar$") then
      e = S.BY_NAME[("scroll of " .. name):lower()]
    end
    if e and e.kind == "familiar" then
      local endsAt = (expires and expires > 0) and expires or nil   -- GetTime() clock, so it stays right later
      return { entry = e, name = name or S.Short(e.name), left = endsAt and (endsAt - clockNow()) or nil, endsAt = endsAt }
    end
  end
  return false
end

-- Seconds left on the main-hand temporary enchant: number, false (none) or nil (unreadable).
function S.MainHandImbue()
  local f = pick("C_Item", "GetWeaponEnchantInfo", "GetWeaponEnchantInfo")
  if not f then return nil end
  local ok, has, ms = pcall(f)
  if not ok or isSecret(has) then return nil end
  if bool(has) == false then return false end
  if bool(has) ~= true then return nil end
  ms = num(ms)
  return ms and ms / 1000 or nil
end

-- Study ---------------------------------------------------------------------------------------------------------------------------
-- The Study spell id when you know it, false when you do not, nil when unreadable.
function S.StudySpell()
  local info = call(api("C_Spell", "GetSpellInfo"), S.STUDY_NAME)
  local id = type(info) == "table" and not isSecret(info) and num(info.spellID) or nil
  if not id then
    local legacy = rawget(_G, "GetSpellInfo")
    if type(legacy) == "function" then
      local ok, name, _, _, _, _, _, sid = pcall(legacy, S.STUDY_NAME)
      if ok and str(name) then id = num(sid) end
    end
  end
  if not id then return false end
  local known = api("C_SpellBook", "IsSpellKnown") or rawget(_G, "IsPlayerSpell") or rawget(_G, "IsSpellKnown")
  if type(known) == "function" then
    local ok, k = pcall(known, id)
    if not ok then return nil end
    local b = bool(k)
    if b == nil then return nil end
    if not b then return false end
  end
  return id
end

-- Reads the Study cooldown into the character record (out of combat). Returns true when it read.
function S.ReadStudy()
  if inCombat() or not me then return false end
  local id = S.StudySpell()
  if id == false then me.study = nil; return true end
  if not id then return false end
  local start, dur
  local f = api("C_Spell", "GetSpellCooldown")
  if f then
    local ok, cd = pcall(f, id)
    if not ok or type(cd) ~= "table" or isSecret(cd) then return false end
    start, dur = num(cd.startTime), num(cd.duration)
  else
    local g = rawget(_G, "GetSpellCooldown")
    if type(g) ~= "function" then return false end
    local ok, s, d = pcall(g, id)
    if not ok then return false end
    start, dur = num(s), num(d)
  end
  if not start or not dur then return false end
  local readyAt = 0
  if dur > 2 and start > 0 then
    local left = start + dur - clockNow()
    if left > 0 then readyAt = now() + math.floor(left + 0.5) end
  end
  me.study = { readyAt = readyAt, at = now() }
  return true
end

-- "ready", "in 23 minutes", or nil when unknown
function S.StudyText(rec, at)
  if not rec or not num(rec.readyAt) then return nil end
  local left = rec.readyAt - (at or now())
  if left <= 0 then return "ready" end
  return "in " .. S.Span(left)
end

-- Verdicts -----------------------------------------------------------------------------------------------------------------------
-- What you know right now: class, level, skill, weapon, the scan.
function S.Context(scan)
  local skill, base, max, how = S.ReadSkill()
  local cap = S.SkillCap(max)
  return { mage = S.IsMage(), level = S.Level(), skill = skill, base = base, max = max, cap = cap, how = how,
    weapon = S.MainHand(), scan = scan or session.scan }
end

local function owned(scan, id) local d = scan and scan.dec[id]; return d and d.n or 0 end

-- One deciphered scroll for you: code, text. Codes: ok, best, level, weapon, weaker, ready, base, mage, unknown.
function S.Verdict(e, ctx)
  if ctx.mage == false then return "mage", "mage only" end
  if e.level and ctx.level and ctx.level < e.level then return "level", "usable at level " .. e.level end
  if e.kind == "imbue" then
    local w = ctx.weapon
    if w == nil then return "unknown", "for a " .. e.weapon .. "; your weapon could not be read" end
    if w ~= e.weapon then
      local held = (w == "none") and "nothing in your main hand" or (w == "other" and "a different weapon" or ("a " .. w))
      return "weapon", "for a " .. e.weapon .. "; you hold " .. held
    end
    if e.line then
      for _, o in ipairs(S.SCROLLS) do
        if o.line == e.line and o.power > e.power and owned(ctx.scan, o.id) > 0 and not (o.level and ctx.level and ctx.level < o.level) then
          return "weaker", "your " .. S.Short(o.name) .. " is stronger"
        end
      end
    end
    return "ok", "fits your " .. e.weapon
  end
  if e.kind == "familiar" then
    for _, o in ipairs(S.SCROLLS) do
      if o.kind == "familiar" and o.int > e.int and owned(ctx.scan, o.id) > 0 and not (o.level and ctx.level and ctx.level < o.level) then
        return "weaker", "your " .. S.Short(o.name) .. " gives more Intellect"
      end
    end
    return "best", "your best familiar"
  end
  if e.kind == "upgrade" then
    local have = S.Count(e.base)
    if have == nil then return "unknown", "turns " .. e.baseName .. " into " .. e.makes end
    if have > 0 then return "ready", "you have " .. e.baseName .. ": use the scroll on it for " .. e.makes end
    return "base", "needs " .. e.baseName .. " (" .. e.from .. ", per guides) to make " .. e.makes
  end
  return "ok", e.what or S.KIND_TEXT[e.kind]
end

-- Enciphered: { [tier] = { n, slots, can = true|false|nil, need } } for the current skill.
function S.CanDecipher(tier, ctx)
  local req = S.TIER_REQ[tier]
  if not req then return nil end
  if ctx.mage == false then return false, nil end
  if not ctx.skill then return nil end
  if ctx.skill >= req then return true end
  return false, req - ctx.skill
end

-- Decipher log ------------------------------------------------------------------------------------------------------------------
local function ensureLog()
  me.log = me.log or { tiers = {}, total = 0, unresolved = 0, nouse = 0 }
  return me.log
end
S.EnsureLog = ensureLog

local function tierLog(t)
  ensureLog()
  local tl = me.log.tiers[t]
  if not tl then tl = { n = 0, gains = 0, unknown = 0, recent = {}, results = {} }; me.log.tiers[t] = tl end
  return tl
end

-- Called with the scan before and after one cast. Returns the logged entry or nil (ambiguous).
function S.Resolve(before, after, skillBefore, gained)
  if not before or not after then return nil end
  local dropId, dropTotal, rose = nil, 0, false
  local ids = {}
  for k in pairs(before.names) do ids[k] = true end
  for k in pairs(after.names) do ids[k] = true end
  for id in pairs(ids) do
    local d = (before.names[id] or 0) - (after.names[id] or 0)
    if d > 0 then dropTotal = dropTotal + d; dropId = id elseif d < 0 then rose = true end
  end
  if dropTotal ~= 1 or rose then return nil end
  local results = {}
  for id, d in pairs(after.dec) do
    local was = before.dec[id] and before.dec[id].n or 0
    if d.n > was then results[#results + 1] = { id = id, n = d.n - was } end
  end
  for id, d in pairs(before.dec) do
    if (after.dec[id] and after.dec[id].n or 0) < d.n then return nil end   -- a scroll was used or moved meanwhile
  end
  local others = {}
  for k in pairs(before.other or {}) do others[k] = true end
  for k in pairs(after.other or {}) do others[k] = true end
  for name in pairs(others) do
    local d = ((after.other or {})[name] or 0) - ((before.other or {})[name] or 0)
    if d < 0 then return nil end
    if d > 0 then results[#results + 1] = { name = name, n = d } end
  end
  local dropName = S.ItemName(dropId) or ("item " .. tostring(dropId))
  local tier = S.CIPHER[dropId] or (before.tierOf and before.tierOf[dropId]) or 0
  if tier == 0 then
    -- a name this list does not know: the tier from the scans' own grouping
    for t = 1, #S.TIER_REQ do
      if (before.enc[t].n - after.enc[t].n) == 1 then tier = t end
    end
  end
  return { name = dropName, tier = tier, results = results, skill = skillBefore, gained = gained }
end

function S.Record(entry)
  local tl = tierLog(entry.tier or 0)
  tl.n = tl.n + 1
  me.log.total = (me.log.total or 0) + 1
  if entry.gained == true then tl.gains = tl.gains + 1 elseif entry.gained == nil then tl.unknown = tl.unknown + 1 end
  table.insert(tl.recent, { s = entry.skill, g = entry.gained == true and 1 or (entry.gained == false and 0 or nil) })
  while #tl.recent > S.MAX_RECENT do table.remove(tl.recent, 1) end
  for _, r in ipairs(entry.results or {}) do
    local name = r.name or (S.BY_ID[r.id] and S.BY_ID[r.id].name) or ("item " .. tostring(r.id))
    if tl.results[name] or S.CountKeys(tl.results) < S.MAX_RESULTS then tl.results[name] = (tl.results[name] or 0) + r.n end
  end
end

function S.CountKeys(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end

-- "your last 4 deciphers of this tier gave no skill": needs 3 or more answered casts in a row.
function S.TierStale(tier)
  local tl = me and me.log and me.log.tiers[tier]
  if not tl then return nil end
  local run = 0
  for i = #tl.recent, 1, -1 do
    local r = tl.recent[i]
    if r.g == 0 then run = run + 1 elseif r.g == 1 then break end
  end
  if run >= 3 then return run end
  return nil
end

-- A cast of Comprehend Scroll: remember the bags as they were, resolve when they change.
function S.OnCast(spellID)
  if num(spellID) ~= S.COMPREHEND or not me or S.Paused() then return false end
  if inCombat() then return false end
  if session.pending then
    if session.pending.entry then S.Finalize(session.pending)
    else
      local log = ensureLog()
      log.unresolved = (log.unresolved or 0) + 1
    end
  end
  session.token = session.token + 1
  local token = session.token
  local sk, base = S.ReadSkill()
  session.pending = { token = token, before = session.scan, skill = sk, base = base, ups = session.skillUps, at = clockNow() }
  after(S.DECIPHER_WAIT, function()
    local p = session.pending
    if not p or p.token ~= token then return end
    if p.entry then S.Finalize(p); return end
    session.pending = nil
    local log = ensureLog()
    if p.ambiguous or p.blind or inCombat() then
      -- matched to nothing, or the bags changed while they could not be read (combat): not "used no scroll"
      log.unresolved = (log.unresolved or 0) + 1
    else
      -- no scroll left the bags: a backfire leaves the scroll (Warcraft Wiki) or the cast had no target
      log.nouse = (log.nouse or 0) + 1
    end
    changed("log")
  end)
  return true
end

-- The skill part is read a moment after the bags settle, so a skill-up line that comes after the bag change still counts.
S.SKILL_WAIT = 1
function S.Finalize(p)
  if session.pending == p then session.pending = nil end
  local entry = p.entry
  local gained
  if session.skillUps > p.ups then gained = true
  elseif not inCombat() then   -- never read the skill list in combat
    -- the base rank: a temporary bonus (Scroll of Comprehension) that ends or starts meanwhile is not a skill change
    local _, nowBase = S.ReadSkill()
    if p.base and nowBase then gained = nowBase > p.base end
    -- no chat line and the skill could not be compared: unknown, not "no gain"
  end
  entry.gained = gained
  S.Record(entry)
  changed("log")
  return entry
end

function S.TryResolve(scan)
  local p = session.pending
  if not p or not scan or p.entry then return false end
  if not p.before then
    session.pending = nil
    local log = ensureLog()
    log.unresolved = (log.unresolved or 0) + 1
    return false
  end
  -- nothing enciphered left the bags yet (or a backfire): wait for the next change or the timeout
  local any = false
  for id, n in pairs(p.before.names) do if (scan.names[id] or 0) < n then any = true end end
  if not any then return false end
  local entry = S.Resolve(p.before, scan, p.skill, nil)
  if not entry then
    -- the bags changed in a way that is not one decipher (looting or using scrolls at the same time)
    p.ambiguous = true
    return false
  end
  p.entry = entry
  local token = p.token
  after(S.SKILL_WAIT, function()
    local q = session.pending
    if q and q.token == token and q.entry then S.Finalize(q) end
  end)
  return true
end

-- Characters ----------------------------------------------------------------------------------------------------------------------
function S.SaveChar(scan, ctx)
  if not db or not scan then return end
  local key = S.CharKey()
  if not key then return end
  ctx = ctx or S.Context(scan)
  if ctx.mage == nil then return end
  if not ctx.mage and scan.encTotal == 0 and scan.decTotal == 0 then db.chars[key] = nil; return end
  local enc = {}
  for t = 0, #S.TIER_REQ do enc[t] = scan.enc[t].n end
  local dec = {}
  for id, d in pairs(scan.dec) do dec[id] = d.n end
  db.chars[key] = { mage = ctx.mage, level = ctx.level, skill = ctx.skill, cap = ctx.cap, enc = enc, encTotal = scan.encTotal,
    dec = dec, decTotal = scan.decTotal, feathers = S.Count(S.FEATHER), study = me and me.study and { readyAt = me.study.readyAt } or nil,
    at = now() }
  S.TrimChars()
end

function S.TrimChars()
  local list = {}
  for k, v in pairs(db.chars) do list[#list + 1] = { k = k, at = num(v.at) or 0 } end
  if #list <= S.MAX_CHARS then return end
  table.sort(list, function(a, b) return a.at > b.at end)
  for i = S.MAX_CHARS + 1, #list do db.chars[list[i].k] = nil end
end

-- Your mages (other than this character), best skill first: { { name, skill } }
function S.MageAlts()
  local out, mine = {}, S.CharKey()
  for k, v in pairs(db and db.chars or {}) do
    if v.mage and k ~= mine then out[#out + 1] = { name = (k:gsub("%-.*$", "")), skill = num(v.skill) } end
  end
  table.sort(out, function(a, b) return (a.skill or -1) > (b.skill or -1) end)
  return out
end

local function mageAltsText()
  local alts = S.MageAlts()
  if #alts == 0 then return nil end
  local parts = {}
  for i = 1, math.min(3, #alts) do
    parts[#parts + 1] = alts[i].name .. (alts[i].skill and (" (" .. alts[i].skill .. ")") or "")
  end
  return "your mages: " .. table.concat(parts, ", ")
end
S.MageAltsText = mageAltsText

-- Text --------------------------------------------------------------------------------------------------------------------------
function S.SkillText(ctx)
  if ctx.mage == false then return "not a mage" end
  if not ctx.skill then return "Comprehension: could not be read" end
  local s = "Comprehension " .. ctx.skill
  if ctx.cap then s = s .. "/" .. ctx.cap end
  if ctx.how == "seen" then s = s .. " (last seen in chat)" end
  return s
end

function S.StatusLine()
  local scan = session.scan
  if S.Paused() then return "paused on this character (/scroll on)" end
  if not scan then return "bags not read yet" end
  local ctx = S.Context(scan)
  if ctx.mage == false then
    if scan.encTotal + scan.decTotal == 0 then return "no mage scrolls in your bags" end
    local s = "you carry " .. plural(scan.encTotal, "enciphered scroll") .. " and " .. plural(scan.decTotal, "deciphered scroll") ..
      "; only a mage can use them"
    local alts = mageAltsText()
    return alts and (s .. " (" .. alts .. ")") or s
  end
  local parts = { S.SkillText(ctx) }
  if scan.encTotal > 0 then
    local can = 0
    for t = 1, #S.TIER_REQ do if S.CanDecipher(t, ctx) then can = can + scan.enc[t].n end end
    parts[#parts + 1] = plural(scan.encTotal, "enciphered scroll") .. " in " .. plural(scan.encSlots, "slot") ..
      (ctx.skill and (", " .. can .. " to decipher now") or "")
  else
    parts[#parts + 1] = "no enciphered scrolls"
  end
  if scan.decTotal > 0 then parts[#parts + 1] = plural(scan.decTotal, "deciphered scroll") .. " in " .. plural(scan.decSlots, "slot") end
  local st = me and S.StudyText(me.study)
  if st then parts[#parts + 1] = "Study " .. st end
  return table.concat(parts, ", ")
end

local TIER_NAMES = { [0] = "unknown tier", "tier 1", "tier 2", "tier 3", "tier 4" }
S.TIER_NAMES = TIER_NAMES

function S.OverviewText(ctx)
  ctx = ctx or S.Context()
  local scan = ctx.scan
  local out = {}
  local function add(s) out[#out + 1] = s end
  if not scan then add("Your bags have not been read yet."); return table.concat(out, "\n") end
  if ctx.mage == false then
    add("|cffffd100Only a mage can decipher or use these scrolls.|r")
    if scan.encTotal + scan.decTotal == 0 then add("You carry none.") end
    if scan.encTotal > 0 then add(plural(scan.encTotal, "enciphered scroll") .. " in " .. plural(scan.encSlots, "bag slot") .. ".") end
    for _, e in ipairs(S.SCROLLS) do
      local d = scan.dec[e.id]
      if d then add(d.n .. " x " .. S.Short(e.name)) end
    end
    local alts = mageAltsText()
    add(alts and ("Mail them to " .. alts:gsub("^your mages: ", "one of your mages: ") .. ", or sell them.") or "Sell them, or mail them to a mage.")
    return table.concat(out, "\n")
  end
  add("|cffffd100" .. S.SkillText(ctx) .. "|r" .. ((ctx.cap and select(2, S.SkillCap(ctx.max)) == "guide") and (S.GREY .. "  (cap: 5 per level, per guides)|r") or ""))
  if ctx.mage == nil then add(S.GREY .. "Your class could not be read.|r") end
  -- Enciphered
  add("")
  add("|cffffd100Enciphered|r  " .. (scan.encTotal > 0 and (plural(scan.encTotal, "scroll") .. ", " .. plural(scan.encSlots, "bag slot") .. " (they never stack)") or "none"))
  for t = 1, #S.TIER_REQ do
    local e = scan.enc[t]
    if e.n > 0 then
      local can, need = S.CanDecipher(t, ctx)
      local s = "  " .. TIER_NAMES[t] .. ": " .. e.n .. " (needs Comprehension " .. S.TIER_REQ[t] .. ") - "
      if can == true then s = s .. "|cff40ff40decipher now|r"
      elseif can == false then s = s .. "|cffff8040" .. need .. " more skill|r"
      else s = s .. "skill unknown" end
      local stale = S.TierStale(t)
      if stale then s = s .. S.GREY .. "; your last " .. stale .. " of this tier gave no skill|r" end
      add(s)
    end
  end
  if scan.enc[0].n > 0 then add("  " .. scan.enc[0].n .. " of a tier Scrollwise could not read") end
  if scan.bundles > 0 then add("  " .. plural(scan.bundles, "Bundle of Scrolls", "Bundles of Scrolls") .. " to open") end
  if scan.loading > 0 then add(S.GREY .. "  " .. plural(scan.loading, "item") .. " still loading; the list may be incomplete.|r") end
  -- Deciphered
  add("")
  add("|cffffd100Deciphered|r  " .. (scan.decTotal > 0 and (plural(scan.decTotal, "scroll") .. " in " .. plural(scan.decSlots, "slot")) or "none"))
  for _, e in ipairs(S.SCROLLS) do
    local d = scan.dec[e.id]
    if d then
      local code, text = S.Verdict(e, ctx)
      local color = (code == "ok" or code == "best" or code == "ready") and "|cff40ff40" or ((code == "unknown") and "|cffffffff" or "|cffff8040")
      add("  " .. d.n .. " x " .. S.Short(e.name) .. " - " .. color .. text .. "|r" .. (d.slots > math.ceil(d.n / 5) and (S.GREY .. " (" .. d.slots .. " stacks)|r") or ""))
    end
  end
  -- Now
  add("")
  local fam = session.familiar
  local famLeft = fam and fam.endsAt and (fam.endsAt - clockNow()) or nil   -- from the expiry, not from when it was read
  local famText = (fam and ("familiar: " .. fam.name .. ((famLeft and famLeft > 0) and (", " .. S.Span(famLeft) .. " left") or ""))) or (fam == false and "no familiar") or "familiar: unknown"
  local imb = S.MainHandImbue()
  local imbText = (imb and ("main-hand imbue: " .. S.Span(imb) .. " left" .. (session.imbue and (" (" .. S.Short(session.imbue) .. ")") or ""))) or (imb == false and "no imbue") or "imbue: unknown"
  add("|cffffd100Now|r  " .. famText .. "; " .. imbText)
  local st = me and S.StudyText(me.study)
  local feathers = S.Count(S.FEATHER)
  add("|cffffd100Study|r  " .. (st or "not learned or not read") .. (feathers and ("; " .. plural(feathers, "Light Feather")) or "") ..
    S.GREY .. "  (once an hour at a library, per guides)|r")
  return table.concat(out, "\n")
end

function S.LogText()
  local out = {}
  local log = me and me.log
  if not log or (log.total or 0) == 0 then
    out[1] = "No deciphers logged yet. Scrollwise logs each Comprehend Scroll cast out of combat: the tier, whether it gave skill, and what came out."
    return table.concat(out, "\n")
  end
  out[#out + 1] = "|cffffd100Your deciphers|r  " .. plural(log.total, "logged cast") ..
    ((log.unresolved or 0) > 0 and (S.GREY .. "; " .. log.unresolved .. " could not be matched to one scroll|r") or "") ..
    ((log.nouse or 0) > 0 and (S.GREY .. "; " .. plural(log.nouse, "cast") .. " used no scroll|r") or "")
  for t = 0, #S.TIER_REQ do
    local tl = log.tiers[t]
    if tl and tl.n > 0 then
      local known = tl.n - tl.unknown
      local g = known > 0 and (tl.gains .. " of " .. known .. " gave skill") or "skill gain not read"
      out[#out + 1] = ""
      out[#out + 1] = TIER_NAMES[t] .. ": " .. plural(tl.n, "decipher") .. ", " .. g
      local stale = S.TierStale(t)
      if stale then out[#out + 1] = "  your last " .. stale .. " gave no skill: this tier may no longer raise yours" end
      local list = {}
      for name, n in pairs(tl.results) do list[#list + 1] = { name = name, n = n } end
      table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
      for i, r in ipairs(list) do
        if i > 8 then out[#out + 1] = S.GREY .. "  ...and " .. plural(#list - 8, "more kind") .. "|r"; break end
        out[#out + 1] = "  " .. r.n .. " x " .. S.Short(r.name)
      end
      if tl.n < 3 then out[#out + 1] = S.GREY .. "  not enough data yet|r" end
    end
  end
  return table.concat(out, "\n")
end

function S.AltsText()
  local list = {}
  for k, v in pairs(db and db.chars or {}) do list[#list + 1] = { key = k, v = v } end
  if #list == 0 then return "No characters recorded yet. Each character is added when it logs in with scrolls (mages always)." end
  table.sort(list, function(a, b)
    if (a.v.mage and 1 or 0) ~= (b.v.mage and 1 or 0) then return a.v.mage == true end
    return a.key < b.key
  end)
  local out, at = {}, now()
  for _, x in ipairs(list) do
    local v = x.v
    local name = x.key:gsub("%-.*$", "")
    if v.mage then
      local s = name .. (num(v.level) and (" (" .. v.level .. ")") or "") .. ": " ..
        (num(v.skill) and ("Comprehension " .. v.skill .. (num(v.cap) and ("/" .. v.cap) or "")) or "skill unknown") ..
        ", " .. plural(num(v.encTotal) or 0, "enciphered scroll") .. ", " .. plural(num(v.decTotal) or 0, "deciphered scroll")
      local st = S.StudyText(v.study, at)
      if st then s = s .. ", Study " .. st end
      if num(v.feathers) then s = s .. ", " .. plural(v.feathers, "feather") end
      out[#out + 1] = s
    else
      out[#out + 1] = name .. ": carries " .. plural(num(v.encTotal) or 0, "enciphered scroll") .. " and " ..
        plural(num(v.decTotal) or 0, "deciphered scroll") .. " only a mage can use"
    end
    out[#out + 1] = S.GREY .. "   " .. (num(v.at) and ("updated " .. S.Ago(at - v.at)) or "update time unknown") .. "|r"
  end
  return table.concat(out, "\n")
end

-- Tooltip lines for an item id (live reads), or nil.
function S.TooltipLines(id)
  id = num(id)
  if not id or not me or S.Paused() or not db.opts.tips then return nil end
  local ctx = S.Context()
  local lines = {}
  local tier = S.CIPHER[id]
  if not tier then
    local name = S.ItemName(id)
    if name and name:match("^Scroll: [%u%d%p ]+$") then tier = 0 end
  end
  if tier then
    lines[1] = "Scrollwise: enciphered scroll" .. (tier > 0 and (", " .. TIER_NAMES[tier] .. " (Comprehension " .. S.TIER_REQ[tier] .. ")") or "")
    if ctx.mage == false then
      lines[2] = "Only a mage can decipher it. " .. (mageAltsText() and ("Mail it to " .. mageAltsText():gsub("^your mages: ", "") .. ".") or "Sell it, or mail it to a mage.")
    elseif tier > 0 then
      local can, need = S.CanDecipher(tier, ctx)
      if can == true then lines[2] = "You can decipher it (skill " .. ctx.skill .. ")."
      elseif can == false then lines[2] = "You need " .. need .. " more Comprehension."
      else lines[2] = "Your Comprehension could not be read." end
      local stale = S.TierStale(tier)
      if stale then lines[3] = "Your last " .. stale .. " deciphers of this tier gave no skill." end
    end
    return lines
  end
  local e = S.BY_ID[id]
  if e then
    local code, text = S.Verdict(e, ctx)
    local kind = (e.kind == "imbue" and (e.weapon:gsub("^%l", string.upper) .. " imbue")) or
      (e.kind == "familiar" and ("Familiar, +" .. e.int .. " Intellect")) or (S.KIND_TEXT[e.kind]:gsub("^%l", string.upper))
    lines[1] = "Scrollwise: " .. kind .. ". " .. text:gsub("^%l", string.upper) .. "."
    if code == "mage" and mageAltsText() then lines[2] = "Mail it to " .. mageAltsText():gsub("^your mages: ", "") .. "." end
    return lines
  end
  local up = S.BASES[id]
  if up then
    local n = owned(session.scan, up.id)
    lines[1] = "Scrollwise: a " .. S.Short(up.name) .. " scroll turns this into " .. up.makes .. "."
    if ctx.mage ~= false then lines[2] = (n > 0) and ("You have " .. n .. ".") or "You have none (a rare decipher result, per players)." end
    return lines
  end
  if id == S.FEATHER and ctx.mage ~= false then
    return { "Scrollwise: Study uses one (once an hour, at a library, per guides)." }
  end
  return nil
end

-- Familiar after a loading screen --------------------------------------------------------------------------------------------------
function S.ReadAurasSoon()
  if inCombat() or session.loading then return end
  session.auraToken = session.auraToken + 1
  local token = session.auraToken
  after(S.AURA_WAIT, function()
    if token ~= session.auraToken or inCombat() or session.loading then return end
    local f = S.ReadFamiliar()
    if f ~= nil then session.familiar = f end
  end)
end

function S.OnLoadingStart()
  -- read the buffs now: a familiar cancelled or ended just before the loading screen may not have been read yet
  if not inCombat() and not session.loading then
    local f = S.ReadFamiliar()
    if f ~= nil then session.familiar = f end
  end
  session.loading = true
  session.loadToken = session.loadToken + 1
  local fam = session.familiar
  session.beforeLoading = fam and { entry = fam.entry, name = fam.name, endsAt = fam.endsAt } or nil
end

function S.OnLoadingEnd()
  session.loading = false
  session.loadToken = session.loadToken + 1
  local token = session.loadToken
  local was = session.beforeLoading
  session.beforeLoading = nil
  if not was or quiet() then
    after(S.SETTLE, function() if token == session.loadToken and not inCombat() then local f = S.ReadFamiliar(); if f ~= nil then session.familiar = f end end end)
    return
  end
  after(S.SETTLE, function()
    if token ~= session.loadToken then return end
    if inCombat() then session.waitNote = was; return end
    S.CheckLost(was)
  end)
end

-- One line when the familiar you had before a loading screen is gone. Returns true when it said something.
function S.CheckLost(was)
  if not was or not me or S.Paused() or not db.opts.auto then return false end
  if call(rawget(_G, "UnitIsDeadOrGhost"), "player") == true then return false end   -- death removes it, not the loading screen
  local f = S.ReadFamiliar()
  if f == nil then return false end
  session.familiar = f
  if f then return false end
  local left = was.endsAt and (was.endsAt - clockNow()) or nil
  -- more than a minute left, and known: otherwise it may simply have ended
  if not left or left <= S.FAMILIAR_MIN_LEFT then return false end
  local have = S.Count(was.entry.id)
  local s = "your " .. S.Plain(was.name) .. " is gone after the loading screen" .. (left and (", with about " .. S.Span(left) .. " left") or "") .. ". "
  if have == nil then s = s .. "Players report familiars vanish at loading screens."
  elseif have > 0 then s = s .. "You have " .. plural(have, S.Short(was.entry.name) .. " scroll") .. "."
  else s = s .. "You have no " .. S.Short(was.entry.name) .. " scroll left." end
  say(s)
  return true
end

-- Rescans ----------------------------------------------------------------------------------------------------------------------------
function S.Refresh()
  if not me or inCombat() or S.Paused() then return nil end
  local scan = S.Scan()
  if not scan then return nil end   -- a slot could not be read: keep the last good scan
  session.scan = scan
  S.TryResolve(scan)
  if scan.loading > 0 then S.RescanSoon() end
  S.SaveChar(scan)
  changed("data")
  return scan
end

function S.RescanSoon()
  session.itemToken = session.itemToken + 1
  local token = session.itemToken
  after(S.ITEM_WAIT, function()
    if token ~= session.itemToken or inCombat() then return end
    S.Refresh()
  end)
end

-- Saved variables ------------------------------------------------------------------------------------------------------------------
local DEFAULT_OPTS = { tips = true, auto = true }
local function sanitizeLog(log)
  if type(log) ~= "table" then return nil end
  local out = { tiers = {}, total = num(log.total) or 0, unresolved = num(log.unresolved) or 0, nouse = num(log.nouse) or 0 }
  if type(log.tiers) == "table" then
    for t = 0, #S.TIER_REQ do
      local tl = log.tiers[t]
      if type(tl) == "table" then
        local x = { n = num(tl.n) or 0, gains = num(tl.gains) or 0, unknown = num(tl.unknown) or 0, recent = {}, results = {} }
        if type(tl.recent) == "table" then
          for i = math.max(1, #tl.recent - S.MAX_RECENT + 1), #tl.recent do
            local r = tl.recent[i]
            if type(r) == "table" then x.recent[#x.recent + 1] = { s = num(r.s), g = (r.g == 0 or r.g == 1) and r.g or nil } end
          end
        end
        if type(tl.results) == "table" then
          local k = 0
          for name, n in pairs(tl.results) do
            if type(name) == "string" and num(n) and k < S.MAX_RESULTS then x.results[S.Cut(name, 60)] = n; k = k + 1 end
          end
        end
        out.tiers[t] = x
      end
    end
  end
  return out
end

function S.Init()
  if type(ScrollwiseDB) ~= "table" then ScrollwiseDB = {} end
  if type(ScrollwiseCharDB) ~= "table" then ScrollwiseCharDB = {} end
  db, me = ScrollwiseDB, ScrollwiseCharDB
  if type(db.opts) ~= "table" then db.opts = {} end
  for k, v in pairs(DEFAULT_OPTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  if type(db.chars) ~= "table" then db.chars = {} end
  for k, v in pairs(db.chars) do
    if type(k) ~= "string" or type(v) ~= "table" or #k > 80 then db.chars[k] = nil
    else
      if type(v.enc) ~= "table" then v.enc = {} end
      if type(v.dec) ~= "table" then v.dec = {} end
      if type(v.study) ~= "table" then v.study = nil end
    end
  end
  S.TrimChars()
  me.paused = me.paused == true
  me.log = sanitizeLog(me.log)
  if type(me.study) ~= "table" or not num(me.study.readyAt) then me.study = nil end
  if type(me.skillSeen) ~= "table" or not num(me.skillSeen.rank) then me.skillSeen = nil end
  S.db, S.me = db, me
end

function S.SetPaused(p)
  me.paused = p
  if p then session.pending = nil end   -- a decipher cast before the pause is not logged while paused
  say(p and "paused on this character. /scroll on to resume." or "on.")
  changed("paused")
  -- nothing was read while paused: read the bags again so tooltips and the window are not stale
  if not p and not inCombat() then S.Refresh(); S.ReadAurasSoon() end
end

-- Chat skill-up line: "Your skill in Comprehension has increased to 52."
function S.OnSkillMessage(msg)
  msg = str(msg)
  if not msg or not me then return false end
  local fmt = str(rawget(_G, "ERR_SKILL_UP_SI")) or "Your skill in %s has increased to %d."
  local pat = "^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)") .. "$"
  local name, rank = msg:match(pat)
  if name ~= S.SKILL_NAME then return false end
  rank = num(tonumber(rank))
  if not rank then return false end
  me.skillSeen = { rank = rank, at = now() }
  session.skillUps = session.skillUps + 1
  return true
end

-- Slash ------------------------------------------------------------------------------------------------------------------------------
S.HELP = {
  "/scroll - your scrolls: what to decipher, what fits you, Study   /scroll status - one line",
  "/scroll alts - your characters' scrolls and Study   /scroll log - your deciphers by tier",
  "/scroll tips on|off - tooltip lines   /scroll auto on|off - the note when a familiar is gone after a loading screen",
  "/scroll reset - clear the decipher log   /scroll off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function S.Slash(input)
  if not me then return end
  local raw = trim(str(input) or "")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then S.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then S.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(S.HELP) do say(l) end
  elseif cmd == "status" then
    if not inCombat() then S.Refresh() end
    say(S.StatusLine() .. ".")
  elseif cmd == "" or cmd == "show" or cmd == "alts" or cmd == "log" then
    if inCombat() then say("after combat."); return end
    if S.Paused() then say("paused on this character. /scroll on to resume."); return end
    S.Refresh(); S.ReadStudy()
    local tab = (cmd == "alts" or cmd == "log") and cmd or "overview"
    if S.Toggle then S.Toggle(tab) else say(S.StatusLine() .. ".") end
  elseif cmd == "tips" or cmd == "auto" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "auto" and not db.opts.auto then session.waitNote = nil end
  elseif cmd == "reset" then
    if larg == "confirm" or (session.clearAsk and clockNow() - session.clearAsk <= 10) then
      session.clearAsk = nil
      me.log = nil
      say("decipher log cleared.")
      changed("log")
    else
      session.clearAsk = clockNow()
      say("this clears this character's decipher log. Type /scroll reset again within 10 s to confirm.")
    end
  else
    for _, l in ipairs(S.HELP) do say(l) end
  end
end

-- /scroll is claimed only at login and only if no other addon uses it; /scrollwise always.
function S.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= S.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "SCROLLWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function S.RegisterSlash(claim)
  SLASH_SCROLLWISE1 = "/scrollwise"
  if claim and SLASH_SCROLLWISE2 == nil and not S.SlashTaken("/scroll") then SLASH_SCROLLWISE2 = "/scroll" end
  SlashCmdList.SCROLLWISE = S.Slash
end

-- Events -------------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
S.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "BAG_UPDATE_DELAYED", "GET_ITEM_INFO_RECEIVED", "SKILL_LINES_CHANGED", "CHAT_MSG_SKILL", "PLAYER_EQUIPMENT_CHANGED",
  "PLAYER_LEVEL_UP", "LOADING_SCREEN_ENABLED", "LOADING_SCREEN_DISABLED", "SPELLS_CHANGED", "PLAYER_DEAD" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end
-- the player's own casts and auras only
for _, e in ipairs({ "UNIT_SPELLCAST_SUCCEEDED", "UNIT_AURA" }) do
  if f.RegisterUnitEvent then pcall(f.RegisterUnitEvent, f, e, "player") else pcall(f.RegisterEvent, f, e) end
end

function S.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Scrollwise" then return end
    S.Init()
    S.StartLoginQuiet()
    S.RegisterSlash(false)
    if S.InitUI then S.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = call(rawget(_G, "InCombatLockdown")) == true
    S.StartLoginQuiet()
    S.RegisterSlash(true)
  elseif event == "PLAYER_ENTERING_WORLD" then
    local login, reload = ...
    if bool(login) == true or bool(reload) == true then
      S.StartLoginQuiet()
      after(S.SETTLE, function() if not inCombat() then S.Refresh(); S.ReadStudy(); S.ReadAurasSoon() end end)
    end
  elseif event == "PLAYER_REGEN_DISABLED" then
    if S.HideForCombat then S.HideForCombat() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    S.Refresh()
    S.ReadAurasSoon()
    local w = session.waitNote
    session.waitNote = nil
    if w then after(1, function() if not inCombat() then S.CheckLost(w) end end) end
  elseif event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" then
    -- a bag change that could not be read while a decipher waits: its outcome is unknown
    if not S.Refresh() and event == "BAG_UPDATE_DELAYED" and session.pending then session.pending.blind = true end
  elseif event == "PLAYER_DEAD" then
    session.waitNote = nil   -- a familiar lost to death is not lost to the loading screen
  elseif event == "SKILL_LINES_CHANGED" or event == "SPELLS_CHANGED" then
    if event == "SPELLS_CHANGED" then session.studyId = nil end
    if not inCombat() then changed("data") end
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if session.scan and session.scan.loading > 0 then S.RescanSoon() end
  elseif event == "CHAT_MSG_SKILL" then
    if S.OnSkillMessage((...)) then changed("data") end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellID = ...
    if isSecret(unit) or unit ~= "player" then return end
    spellID = num(spellID)
    if not spellID then return end
    if spellID == S.COMPREHEND then S.OnCast(spellID); return end
    local spells = S.ScrollSpells()
    local e = spells.byId[spellID]
    if e and e.kind == "imbue" then session.imbue = e.name end
    if e and e.kind == "familiar" then S.ReadAurasSoon() end
    local study = session.studyId
    if study == nil and not inCombat() then study = S.StudySpell(); session.studyId = study or false end
    if study and spellID == study then after(1, function() S.ReadStudy(); changed("data") end) end
  elseif event == "UNIT_AURA" then
    local unit = ...
    if isSecret(unit) or (unit ~= nil and unit ~= "player") then return end
    S.ReadAurasSoon()
  elseif event == "LOADING_SCREEN_ENABLED" then
    S.OnLoadingStart()
  elseif event == "LOADING_SCREEN_DISABLED" then
    S.OnLoadingEnd()
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(S.OnEvent, ...)
  if not ok and S.debug then say("error: " .. tostring(err)) end
end)
