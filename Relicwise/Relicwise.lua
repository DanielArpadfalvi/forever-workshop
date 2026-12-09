-- Relicwise: which relic should a paladin, shaman or druid wear, and does the one you wear do anything?
-- WoW: Forever has 46 relics (librams, totems, idols): the classic drops, new Undermine vendor relics, new Enchanting
-- relics and two class-quest relics. Several old ones now act on new spells (Riptide, Swiftmend, Lacerate). The item
-- sites disagree on sources and players ask on the forum where relics come from. Relicwise, out of combat:
-- * reads your relic slot and spellbook and says whether your relic acts on a spell you have (or only on a talent or
--   spell you have not learned, or one from your other spec);
-- * lists every relic for your class with its effect, the level it needs, where it comes from (the source named, and
--   how sure that is), and whether you already own one (equipped, bags, bank at the last visit);
-- * adds the same verdict and source to relic tooltips, and on any character names your alts a tradeable relic fits;
-- * says one line (optional) when you equip a relic, or change spells, and the relic acts on nothing you have.
-- Read-only: it never equips, moves or uses an item, sends no chat or addon messages and makes no protected calls.
Relicwise = {}
local R = Relicwise
R.VERSION = "0.1.0"
R.DATA_DATE = "2026-12-09"     -- when the relic data was checked (Wowhead WoW: Forever tooltips)
R.CAP = 60                     -- Forever's level cap, even when the client says more
R.SETTLE = 2                   -- seconds after login before the first read
R.LOGIN_QUIET = 10             -- seconds after login or /reload with no notes
R.SPELL_WAIT = 1               -- seconds to gather SPELLS_CHANGED bursts before one spellbook read
R.EQUIP_WAIT = 0.5             -- seconds after an equipment change before the relic slot is read
R.BANK_WAIT = 0.5              -- seconds after the bank opens before it is counted
R.MAX_CHARS = 60
R.SLOT = 18                    -- the relic slot (the ranged slot on classic-style characters)
R.BAGS = { 0, 1, 2, 3, 4 }     -- backpack and the four general bags; the reagent bag (5) holds no relics
R.RELIC_SUB = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }   -- armor (class 4) subclasses: Libram, Idol, Totem
R.CLASSES = { PALADIN = "Paladin", SHAMAN = "Shaman", DRUID = "Druid" }
R.KIND = { PALADIN = "libram", SHAMAN = "totem", DRUID = "idol" }

-- Source texts. "Wowhead" = the item's own WoW: Forever tooltip; "per guides" = guide sites only (they disagree in places).
local PIX = "Pix Xizzix, Booty Bay: 50 Tarnished Undermine Reals (per guides)"
local SCHOLO = "Scholomance bosses (per guides)"
local ENCH = "Enchanting (per guides; skill levels differ between guides)"
local function drop(boss, place, pct) return { kind = "drop", text = boss .. ", " .. place .. " (Wowhead: " .. pct .. "% drop)" } end

-- The catalogue. spells: what the relic acts on; any = one of them is enough (otherwise all are needed);
-- talent = a passive talent that may never show in the spellbook (missing = unknown, not "not learned").
-- Spell names are the English client names. "Seal of *" / "* Totem" / "* Form" match any spell of that shape.
R.RELICS = {
  -- Paladin (librams)
  { id = 249397, cls = "PALADIN", name = "Tenets of the Silver Hand", q = 3, req = 20, bind = "BoP", effect = "1% more damage against Undead",
    src = { kind = "craft", text = "Enchanting, skill 130 (per guides)" } },
  { id = 249442, cls = "PALADIN", name = "Libram of Invocation", q = 3, req = 40, bind = "BoP", effect = "Seal spells cost 5% less mana",
    spells = { "Seal of *" }, src = { kind = "craft", text = ENCH } },
  { id = 228175, cls = "PALADIN", name = "Libram of Holy Alacrity", q = 3, req = 55, bind = "BoP",
    effect = "Holy Shock makes your next Holy Light within 10 sec 0.2 sec faster", spells = { "Holy Shock", "Holy Light" },
    src = { kind = "vendor", text = "Enchanting, or Pix Xizzix in Booty Bay for 15 Reals (per guides)" } },
  { id = 22400, cls = "PALADIN", name = "Libram of Truth", q = 3, req = 52, bind = "BoP", effect = "Purify and Cleanse cost 10% less mana",
    spells = { "Purify", "Cleanse" }, any = true, src = drop("Magmus", "Blackrock Depths", 17.75) },
  { id = 22401, cls = "PALADIN", name = "Libram of Hope", q = 3, req = 57, bind = "BoP", effect = "Seal spells last 4 sec longer",
    spells = { "Seal of *" }, src = drop("Isalien", "Dire Maul", 12.83) },
  { id = 272434, cls = "PALADIN", name = "Sentinel's Libram", q = 3, req = 60, bind = "BoP", effect = "Swift Judgement talent: 10 sec shorter cooldown",
    spells = { "Swift Judgement" }, talent = { ["Swift Judgement"] = true }, src = { kind = "vendor", text = PIX } },
  { id = 272435, cls = "PALADIN", name = "Libram of Law", q = 3, req = 60, bind = "BoP", effect = "Judgement deals 4% more damage",
    spells = { "Judgement" }, src = { kind = "vendor", text = PIX } },
  { id = 272436, cls = "PALADIN", name = "Libram of Economy", q = 3, req = 60, bind = "BoP", effect = "Holy Light costs 5% less mana",
    spells = { "Holy Light" }, src = { kind = "vendor", text = PIX } },
  { id = 279247, cls = "PALADIN", name = "Steadfast Libram", q = 4, req = 60, bind = "BoE", effect = "30% more shield Block Value while Holy Shield is active",
    spells = { "Holy Shield" }, src = { kind = "craft", text = ENCH } },
  { id = 279248, cls = "PALADIN", name = "Libram of Infusion", q = 4, req = 60, bind = "BoE", effect = "Holy Shock: 6% more critical strike chance",
    spells = { "Holy Shock" }, src = { kind = "craft", text = ENCH } },
  { id = 23201, cls = "PALADIN", name = "Libram of Divinity", q = 3, req = 60, bind = "BoP", effect = "Judgement heals nearby party members for 23 to 28",
    spells = { "Judgement" }, src = { kind = "drop", text = SCHOLO } },
  { id = 23203, cls = "PALADIN", name = "Libram of Fervor", q = 3, req = 60, bind = "BoE",
    effect = "Seal of the Crusader: 48 more attack power; Judgement of the Crusader: 33 more Holy damage", spells = { "Seal of the Crusader" },
    src = { kind = "unknown", text = "no confirmed Forever source" } },
  { id = 22402, cls = "PALADIN", name = "Libram of Grace", q = 4, req = 60, bind = "BoP", effect = "Cleanse costs 25 less mana",
    spells = { "Cleanse" }, src = drop("Fankriss the Unyielding", "Temple of Ahn'Qiraj", 9.02) },
  { id = 23006, cls = "PALADIN", name = "Libram of Light", q = 4, req = 60, bind = "BoP", effect = "Flash of Light heals up to 83 more",
    spells = { "Flash of Light" }, src = drop("Noth the Plaguebringer", "Naxxramas", 9.96) },
  -- Shaman (totems)
  { id = 263412, cls = "SHAMAN", name = "Totem of Charged Flames", q = 2, bind = "BoP", effect = "Flame Shock and Lightning Bolt cost 5 less mana",
    spells = { "Flame Shock", "Lightning Bolt" }, any = true, src = { kind = "quest", text = "the Call of Fire quest (per guides)" } },
  { id = 263436, cls = "SHAMAN", name = "Firestorm Totem", q = 2, bind = "BoP", effect = "Totems cost 5% less mana",
    spells = { "* Totem" }, src = { kind = "unknown", text = "no confirmed source" } },
  { id = 249398, cls = "SHAMAN", name = "Polished Driftwood Icon", q = 3, req = 20, bind = "BoP", effect = "8% of your mana regeneration continues while casting",
    src = { kind = "craft", text = "Enchanting, skill 130 (per guides)" } },
  { id = 249443, cls = "SHAMAN", name = "Totem of Ancestral Protection", q = 3, req = 40, bind = "BoP", effect = "Grounding Totem: 1 sec shorter cooldown",
    spells = { "Grounding Totem" }, src = { kind = "craft", text = ENCH } },
  { id = 22395, cls = "SHAMAN", name = "Totem of Rage", q = 3, req = 52, bind = "BoP", effect = "Shock spells deal 2% more damage",
    spells = { "Earth Shock", "Flame Shock", "Frost Shock" }, any = true, src = drop("Magmus", "Blackrock Depths", 18.05) },
  { id = 22345, cls = "SHAMAN", name = "Totem of Tides", q = 3, req = 57, bind = "BoP", effect = "Riptide costs 5% less mana",
    spells = { "Riptide" }, src = drop("Isalien", "Dire Maul", 14.58) },
  { id = 228176, cls = "SHAMAN", name = "Totem of Thunder", q = 3, req = 60, bind = "BoP", effect = "Lightning Bolt: 1% more critical strike chance",
    spells = { "Lightning Bolt" }, src = { kind = "vendor", text = "Enchanting, or Pix Xizzix in Booty Bay for 15 Reals (per guides)" } },
  { id = 272431, cls = "SHAMAN", name = "Tidal Totem", q = 3, req = 60, bind = "BoP", effect = "Healing Wave costs 5% less mana",
    spells = { "Healing Wave" }, src = { kind = "vendor", text = PIX } },
  { id = 272432, cls = "SHAMAN", name = "Totem of the Maelstrom", q = 3, req = 60, bind = "BoP",
    effect = "Lightning Bolt can also trigger the Maelstrom Weapon talent (half the chance)", spells = { "Lightning Bolt", "Maelstrom Weapon" },
    talent = { ["Maelstrom Weapon"] = true }, src = { kind = "vendor", text = PIX } },
  { id = 272433, cls = "SHAMAN", name = "Burning Totem", q = 3, req = 60, bind = "BoP", effect = "Flame Shock lasts 3 sec longer",
    spells = { "Flame Shock" }, src = { kind = "vendor", text = PIX } },
  { id = 279249, cls = "SHAMAN", name = "Totem of Urgency", q = 4, req = 60, bind = "BoE", effect = "Lesser Healing Wave: 4% more critical strike chance",
    spells = { "Lesser Healing Wave" }, src = { kind = "craft", text = ENCH } },
  { id = 23200, cls = "SHAMAN", name = "Totem of Sustaining", q = 3, req = 60, bind = "BoP", effect = "Water Shield holds 1 more charge",
    spells = { "Water Shield" }, src = { kind = "drop", text = SCHOLO } },
  { id = 23199, cls = "SHAMAN", name = "Totem of the Storm", q = 3, req = 60, bind = "BoE", effect = "Chain Lightning and Lightning Bolt deal up to 33 more damage",
    spells = { "Chain Lightning", "Lightning Bolt" }, any = true, src = { kind = "unknown", text = "no confirmed Forever source" } },
  { id = 22396, cls = "SHAMAN", name = "Totem of Life", q = 4, req = 60, bind = "BoP", effect = "Lesser Healing Wave heals up to 80 more",
    spells = { "Lesser Healing Wave" }, src = drop("Fankriss the Unyielding", "Temple of Ahn'Qiraj", 7.13) },
  { id = 23005, cls = "SHAMAN", name = "Totem of Flowing Water", q = 4, req = 60, bind = "BoP", effect = "Regain up to 10 mana each time you cast Lesser Healing Wave",
    spells = { "Lesser Healing Wave" }, src = drop("Noth the Plaguebringer", "Naxxramas", 6.36) },
  -- Druid (idols)
  { id = 263435, cls = "DRUID", name = "Mark of Urs'endris", q = 2, bind = "BoP", effect = "4% more Armor from items",
    src = { kind = "unknown", text = "no confirmed source" } },
  { id = 263411, cls = "DRUID", name = "Idol of Shifting Tides", q = 2, bind = "BoP", effect = "Shapeshifting spells cost 40 less mana",
    spells = { "* Form" }, src = { kind = "quest", text = "the Aquatic Form quest, level 16 (per players)" } },
  { id = 249396, cls = "DRUID", name = "Mystic Mushroom", q = 3, req = 20, bind = "BoP", effect = "5% more Spirit",
    src = { kind = "craft", text = "Enchanting, skill 130 (per guides)" } },
  { id = 249441, cls = "DRUID", name = "Talons of Wrath", q = 3, req = 40, bind = "BoP", effect = "Wrath has a 50% chance to restore 35 mana",
    spells = { "Wrath" }, src = { kind = "craft", text = ENCH } },
  { id = 22397, cls = "DRUID", name = "Idol of Ferocity", q = 3, req = 52, bind = "BoP", effect = "Claw and Rake cost 2 less energy",
    spells = { "Claw", "Rake" }, any = true, src = drop("Lord Roccor", "Blackrock Depths", 21.96) },
  { id = 220606, cls = "DRUID", name = "Idol of the Dream", q = 3, req = 55, bind = "BoP", effect = "Rip lasts 2 sec longer",
    spells = { "Rip" }, src = { kind = "craft", text = ENCH } },
  { id = 22398, cls = "DRUID", name = "Idol of Rejuvenation", q = 3, req = 57, bind = "BoP",
    effect = "Regrowth heals 5% more at first on a target with your Rejuvenation", spells = { "Regrowth", "Rejuvenation" },
    src = drop("Mor Grayhoof", "Blackrock Spire", 20.51) },
  { id = 272427, cls = "DRUID", name = "Howling Idol", q = 3, req = 60, bind = "BoP", effect = "Shifting Power: 0.5 sec shorter cooldown",
    spells = { "Shifting Power" }, src = { kind = "vendor", text = PIX } },
  { id = 272428, cls = "DRUID", name = "Enraged Idol", q = 3, req = 60, bind = "BoP", effect = "Enrage gives 10 more Rage",
    spells = { "Enrage" }, src = { kind = "vendor", text = PIX } },
  { id = 272429, cls = "DRUID", name = "Idol of Synthesis", q = 3, req = 60, bind = "BoP",
    effect = "each of your heal-over-time effects on the target takes 1 sec off Swiftmend's cooldown when you cast it", spells = { "Swiftmend" },
    src = { kind = "vendor", text = PIX } },
  { id = 272430, cls = "DRUID", name = "Swarming Idol", q = 3, req = 60, bind = "BoP", effect = "Insect Swarm lasts 2 sec longer",
    spells = { "Insect Swarm" }, src = { kind = "vendor", text = PIX } },
  { id = 279250, cls = "DRUID", name = "Idol of Swiftness", q = 4, req = 60, bind = "BoE", effect = "Swiftmend: 3 sec shorter cooldown",
    spells = { "Swiftmend" }, src = { kind = "craft", text = ENCH } },
  { id = 279251, cls = "DRUID", name = "Idol of the Ursine Twins", q = 4, req = 60, bind = "BoE",
    effect = "Lacerate hits have a 10% chance to reset Primal Bite's cooldown", spells = { "Lacerate", "Primal Bite" },
    src = { kind = "craft", text = ENCH } },
  { id = 23197, cls = "DRUID", name = "Idol of the Moon", q = 3, req = 60, bind = "BoE", effect = "Moonfire deals up to 33 more damage",
    spells = { "Moonfire" }, src = { kind = "unknown", text = "no confirmed Forever source" } },
  { id = 23198, cls = "DRUID", name = "Idol of Brutality", q = 3, req = 60, bind = "BoP", effect = "Maul and Swipe cost 2 less Rage",
    spells = { "Maul", "Swipe" }, any = true, src = drop("Magistrate Barthilas", "Stratholme", 14.34) },
  { id = 22399, cls = "DRUID", name = "Idol of Health", q = 4, req = 60, bind = "BoP", effect = "Healing Touch casts 0.15 sec faster",
    spells = { "Healing Touch" }, src = drop("Viscidus", "Temple of Ahn'Qiraj", 14.52) },
  { id = 23004, cls = "DRUID", name = "Idol of Longevity", q = 4, req = 60, bind = "BoP", effect = "Regain up to 25 mana each time you cast Healing Touch",
    spells = { "Healing Touch" }, src = drop("Instructor Razuvious", "Naxxramas", 16.01) },
}
R.BY_ID = {}
for i, e in ipairs(R.RELICS) do e.order = i; R.BY_ID[e.id] = e end
-- druid forms that "* Form" stands for (the spellbook names them this way)
R.FORMS = { "Bear Form", "Dire Bear Form", "Cat Form", "Aquatic Form", "Travel Form", "Moonkin Form" }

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
R.isSecret, R.str, R.num, R.bool = isSecret, str, num, bool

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
R.call, R.api, R.pick = call, api, pick

local db, me
local session = { combat = false, quietUntil = 0, spellToken = 0, equipToken = 0, bankToken = 0, itemToken = 0,
  book = nil, bags = nil, equipped = nil, bankOpen = false, noted = {}, pendingCheck = false, viewClass = nil, dirty = false }
R.session = session

local function clockNow() return num(call(rawget(_G, "GetTime"))) or 0 end
local function now() return num(call(rawget(_G, "time"))) or 0 end
R.clockNow, R.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffc9a227Relicwise:|r " .. msg) end end
R.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
R.plural = plural

function R.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return call(rawget(_G, "InCombatLockdown")) == true
end
R.InCombat = inCombat
local function quiet() return clockNow() < (session.quietUntil or 0) end
R.Quiet = quiet
function R.StartLoginQuiet() session.quietUntil = clockNow() + R.LOGIN_QUIET end

local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end
R.Changed = changed

-- Text ------------------------------------------------------------------------------------------------------------------------------
-- Cuts a string to at most n bytes without splitting a UTF-8 character.
function R.Cut(s, n)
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
function R.Plain(s) return (tostring(s or ""):gsub("|", "||")) end
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
R.trim = trim

-- "a", "a and b", "a, b and c" (or "or")
function R.Join(list, word)
  word = word or "and"
  local n = #list
  if n == 0 then return "" end
  if n == 1 then return list[1] end
  return table.concat(list, ", ", 1, n - 1) .. " " .. word .. " " .. list[n]
end

function R.SpellLabel(name)
  if name == "Seal of *" then return "your Seal spells" end
  if name == "* Totem" then return "your totems" end
  if name == "* Form" then return "your shapeshift forms" end
  return name
end

-- "Holy Shock and Holy Light" / "Purify or Cleanse"
function R.SpellsText(e)
  local out = {}
  for _, s in ipairs(e.spells or {}) do out[#out + 1] = R.SpellLabel(s) end
  return R.Join(out, e.any and "or" or "and")
end

function R.Ago(sec)
  sec = num(sec)
  if not sec or sec < 0 then return nil end
  if sec < 3600 then return "within the hour" end
  if sec < 86400 then return plural(math.floor(sec / 3600), "hour") .. " ago" end
  return plural(math.floor(sec / 86400), "day") .. " ago"
end

-- Reading the game -------------------------------------------------------------------------------------------------------------------
function R.Level()
  local l = num(call(rawget(_G, "UnitLevel"), "player"))
  if not l or l <= 0 then return nil end
  return math.min(math.floor(l), R.CAP)
end

-- "PALADIN", another class token, or nil when unreadable
function R.Class()
  local _, token = call(rawget(_G, "UnitClass"), "player")
  return str(token)
end
-- true for paladins, shamans and druids; nil when the class is unreadable
function R.HasRelicSlot()
  local c = R.Class()
  if c == nil then return nil end
  return R.CLASSES[c] ~= nil
end

function R.CharKey()
  local name = str(call(rawget(_G, "UnitName"), "player"))
  local realm = str(call(rawget(_G, "GetRealmName")))
  if not name then return nil end
  return realm and (name .. "-" .. realm) or name
end

-- Spell checks use English names: true on English clients, false on others, nil when unreadable.
function R.EnglishClient()
  local loc = str(call(rawget(_G, "GetLocale")))
  if not loc then return nil end
  return loc == "enUS" or loc == "enGB"
end

function R.ItemName(id)
  if not num(id) then return nil end
  local e = R.BY_ID[id]
  if e then return e.name end
  local name = str(call(pick("C_Item", "GetItemInfo", "GetItemInfo"), id))
  if name then return name end
  return str(call(api("C_Item", "GetItemNameByID"), id))
end

function R.RequestItem(id)
  local f = api("C_Item", "RequestLoadItemDataByID")
  if f and num(id) then pcall(f, id) end
end

-- The class a relic item is for: from the catalogue, else from its armor subclass (Libram/Idol/Totem); nil otherwise.
function R.RelicClass(id)
  id = num(id)
  if not id then return nil end
  local e = R.BY_ID[id]
  if e then return e.cls end
  local f = pick("C_Item", "GetItemInfoInstant", "GetItemInfoInstant")
  if not f then return nil end
  local ok, _, _, _, _, _, classID, subID = pcall(f, id)
  if not ok or num(classID) ~= 4 then return nil end
  return R.RELIC_SUB[num(subID) or -1]
end

-- The relic slot: item id, false when empty, nil when unreadable.
function R.Equipped()
  local f = rawget(_G, "GetInventoryItemID")
  if type(f) ~= "function" then return nil end
  local slot = num(rawget(_G, "INVSLOT_RANGED")) or R.SLOT
  local ok, id = pcall(f, "player", slot)
  if not ok or isSecret(id) then return nil end
  if id == nil then return false end
  return num(id)
end

-- One bag slot: item id and count, false for an empty slot, nil when unreadable.
function R.ReadSlot(bag, slot)
  local f = api("C_Container", "GetContainerItemInfo")
  if f then
    local ok, info = pcall(f, bag, slot)
    if not ok or isSecret(info) then return nil end
    if info == nil then return false end
    if type(info) ~= "table" then return nil end
    local id = num(info.itemID)
    if not id then return nil end
    return id, num(info.stackCount) or 1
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

function R.NumSlots(bag) return num(call(pick("C_Container", "GetContainerNumSlots", "GetContainerNumSlots"), bag)) end

-- Relics in the general bags: { [id] = count }, or nil when any slot could not be read (missing is not gone).
function R.ScanBags()
  local out = {}
  for _, bag in ipairs(R.BAGS) do
    local n = R.NumSlots(bag)
    if n == nil then return nil end
    for slot = 1, math.min(n, 64) do
      local id, count = R.ReadSlot(bag, slot)
      if id == nil then return nil end
      if id and R.RelicClass(id) then out[id] = (out[id] or 0) + (count or 1) end
    end
  end
  return out
end

-- Item count through the client: with or without the bank. nil when unreadable.
function R.Count(id, bank)
  return num(call(pick("C_Item", "GetItemCount", "GetItemCount"), id, bank and true or false))
end

-- The bank, counted while it is open: { [id] = n } of catalogue relics, or nil when any read failed.
function R.ScanBank()
  local out = {}
  for _, e in ipairs(R.RELICS) do
    local all, carried = R.Count(e.id, true), R.Count(e.id, false)
    if all == nil or carried == nil then return nil end
    if all - carried > 0 then out[e.id] = all - carried end
  end
  return out
end

-- Spellbook -----------------------------------------------------------------------------------------------------------------------------
-- { known = { [name] = true }, other = { [name] = true } (other spec), n = count } or nil when unreadable.
-- Spells you will learn later ("future spells") are not known. Out of combat only.
function R.ReadSpellbook()
  local known, other, n = {}, {}, 0
  local B = rawget(_G, "C_SpellBook")
  if type(B) == "table" and type(B.GetNumSpellBookSkillLines) == "function" and type(B.GetSpellBookSkillLineInfo) == "function" then
    local bank = (Enum and Enum.SpellBookSpellBank and num(Enum.SpellBookSpellBank.Player)) or 0
    local future = (Enum and Enum.SpellBookItemType and num(Enum.SpellBookItemType.FutureSpell)) or 2
    local lines = num(call(B.GetNumSpellBookSkillLines))
    if not lines then return nil end
    for t = 1, math.min(lines, 12) do
      local info = call(B.GetSpellBookSkillLineInfo, t)
      if type(info) ~= "table" then return nil end
      local off, count = num(info.itemIndexOffset), num(info.numSpellBookItems)
      if not off or not count then return nil end
      for i = off + 1, off + math.min(count, 300) do
        local item = type(B.GetSpellBookItemInfo) == "function" and call(B.GetSpellBookItemInfo, i, bank) or nil
        local name = (type(item) == "table" and str(item.name)) or str(call(B.GetSpellBookItemName, i, bank))
        if not name then return nil end
        local kind = type(item) == "table" and item.itemType or nil
        if isSecret(kind) then return nil end
        if kind ~= future then
          if type(item) == "table" and bool(item.isOffSpec) == true then other[name] = true
          else known[name] = true; n = n + 1 end
        end
      end
    end
    return { known = known, other = other, n = n }
  end
  local tabs, tab, getName, getInfo = rawget(_G, "GetNumSpellTabs"), rawget(_G, "GetSpellTabInfo"), rawget(_G, "GetSpellBookItemName"), rawget(_G, "GetSpellBookItemInfo")
  if type(tabs) ~= "function" or type(tab) ~= "function" or type(getName) ~= "function" then return nil end
  local lines = num(call(tabs))
  if not lines then return nil end
  for t = 1, math.min(lines, 12) do
    local _, _, off, count = call(tab, t)
    off, count = num(off), num(count)
    if not off or not count then return nil end
    for i = off + 1, off + math.min(count, 300) do
      local name = str(call(getName, i, "spell"))
      if not name then return nil end
      local kind = getInfo and call(getInfo, i, "spell") or nil
      if isSecret(kind) then return nil end
      if kind ~= "FUTURESPELL" then known[name] = true; n = n + 1 end
    end
  end
  return { known = known, other = other, n = n }
end

-- Does a spellbook set hold this spell name (or pattern)? true / false
local function holds(set, name)
  if not set then return false end
  local function has(n)
    if set[n] then return true end
    for k in pairs(set) do if k:sub(1, #n + 2) == n .. " (" then return true end end   -- "Swipe (Bear)"
    return false
  end
  if name == "Seal of *" then for k in pairs(set) do if k:find("^Seal of ") then return true end end return false end
  if name == "* Totem" then for k in pairs(set) do if k:find(" Totem$") then return true end end return false end
  if name == "* Form" then for _, f in ipairs(R.FORMS) do if has(f) then return true end end return false end
  return has(name)
end
R.Holds = holds

-- The verdict of a relic for this character.
-- code: "always" (no spell needed), "works", "partly" (an "all" relic with a spell in the other spec), "other" (only in the
-- other spec), "missing" (a needed spell is not in the spellbook), "unknown" (cannot be checked), "class" (another class).
-- missing: the spells not found. Unknown never counts as missing.
function R.Verdict(e, book, cls)
  if not e then return "unknown" end
  cls = cls or R.Class()
  if cls and cls ~= e.cls then return "class" end
  if not e.spells or #e.spells == 0 then return "always" end
  if not cls then return "unknown" end
  if book == nil then book = session.book end
  if not book or R.EnglishClient() ~= true then return "unknown" end
  local yes, other, no, maybe = {}, {}, {}, {}
  for _, s in ipairs(e.spells) do
    if holds(book.known, s) then yes[#yes + 1] = s
    elseif holds(book.other, s) then other[#other + 1] = s
    elseif e.talent and e.talent[s] then maybe[#maybe + 1] = s
    else no[#no + 1] = s end
  end
  if e.any then
    if #yes > 0 then return "works", yes end
    if #other > 0 then return "other", other end
    if #maybe > 0 then return "unknown", maybe end
    return "missing", no
  end
  if #no > 0 then return "missing", no end
  if #maybe > 0 then return "unknown", maybe end
  if #other > 0 then return "other", other end
  return "works"
end

function R.VerdictText(code, list, e)
  local function names(l) local out = {}; for _, s in ipairs(l or {}) do out[#out + 1] = R.SpellLabel(s) end; return out end
  if code == "always" then return "works for any " .. (e and R.CLASSES[e.cls] or "character") .. " (no spell needed)" end
  local total = e and e.spells and #e.spells or 0
  local function verb(l) return (#l == 1 and not l[1]:find("^your ")) and "is" or "are" end
  if code == "works" then
    local l = names(list)
    if e and e.any and #l > 0 and #l < total then return "acts on " .. R.SpellsText(e) .. "; you have " .. R.Join(l) end
    return "acts on " .. R.SpellsText(e) .. ", which you have"
  end
  if code == "other" then
    local l = names(list)
    return "acts on " .. R.SpellsText(e) .. "; " .. R.Join(l) .. " " .. verb(l) .. " only in your other spec"
  end
  if code == "missing" then
    local l = names(list)
    if #l == total then
      if total == 1 then return "acts on " .. R.SpellsText(e) .. ", which " .. verb(l) .. " not in your spellbook" end
      return "acts on " .. R.SpellsText(e) .. "; " .. (total == 2 and "neither is" or "none of them is") .. " in your spellbook"
    end
    return "acts on " .. R.SpellsText(e) .. "; " .. R.Join(l) .. " " .. verb(l) .. " not in your spellbook"
  end
  if code == "class" then return R.CLASSES[e.cls] .. " relic" end
  -- unknown
  if list and #list > 0 then
    local l = names(list)
    return "acts on " .. R.SpellsText(e) .. "; " .. R.Join(l) .. (#l == 1 and " is a talent that may" or " are talents that may") ..
      " not show in the spellbook (not checked)"
  end
  if R.EnglishClient() == false then return "acts on " .. R.SpellsText(e) .. " (spell checks need an English client)" end
  return "acts on " .. R.SpellsText(e) .. " (your spellbook could not be read)"
end

R.SHORT = { always = "works", works = "works", other = "other spec", missing = "not in spellbook", unknown = "not checked", class = "other class" }

-- Ownership --------------------------------------------------------------------------------------------------------------------------
-- How many of a relic this character has: equipped, bags, bank (bank as seen at the last visit). nil parts are unknown.
function R.Owned(id)
  local eq = session.equipped
  local bags = session.bags
  local bank = me and me.bank and me.bank.n or nil
  local equipped = nil   -- unknown when the slot was never read
  if eq ~= nil then equipped = (eq == id) end
  return {
    equipped = equipped,
    bags = bags and (bags[id] or 0) or nil,
    bank = bank and (bank[id] or 0) or nil,
    bankAt = me and me.bank and me.bank.at or nil,
  }
end

function R.OwnedText(id)
  local o = R.Owned(id)
  local parts = {}
  if o.equipped then parts[#parts + 1] = "equipped" end
  if o.bags and o.bags > 0 then parts[#parts + 1] = o.bags .. " in your bags" end
  if o.bank and o.bank > 0 then parts[#parts + 1] = o.bank .. " in your bank (" .. (R.Ago(now() - (o.bankAt or 0)) or "earlier") .. ")" end
  if #parts > 0 then return "You have it: " .. R.Join(parts) .. "." end
  if o.bags == nil or o.equipped == nil then return nil end   -- could not be read: say nothing
  if o.bank == nil then return "Not equipped or in your bags (open your bank once to include it)." end
  return nil
end

local function ownedAny(id)
  local o = R.Owned(id)
  return o.equipped == true or (o.bags or 0) > 0 or (o.bank or 0) > 0
end
R.OwnedAny = ownedAny

-- Characters -------------------------------------------------------------------------------------------------------------------------
function R.SaveChar()
  local key = R.CharKey()
  local cls = R.Class()
  if not key or not cls or not db then return end
  local rec = db.chars[key] or {}
  rec.class = cls
  rec.level = R.Level() or rec.level
  local prev = rec.relic
  if session.equipped ~= nil then rec.relic = session.equipped or false end
  if session.equipped and R.BY_ID[session.equipped] then
    local code = R.Verdict(R.BY_ID[session.equipped])
    -- an unchecked verdict keeps the last one only for the same relic, never another relic's
    if code ~= "unknown" then rec.verdict = code elseif prev ~= session.equipped then rec.verdict = nil end
  else
    rec.verdict = nil
  end
  if session.bags then
    local own = {}
    for id, n in pairs(session.bags) do if R.BY_ID[id] then own[id] = n end end
    if me.bank and me.bank.n then for id, n in pairs(me.bank.n) do own[id] = (own[id] or 0) + n end end
    if session.equipped and R.BY_ID[session.equipped] then own[session.equipped] = (own[session.equipped] or 0) + 1 end
    rec.own = own
  end
  rec.at = now()
  db.chars[key] = rec
  R.TrimChars()
end

function R.TrimChars()
  local list = {}
  for k, v in pairs(db.chars) do list[#list + 1] = { k = k, at = num(v.at) or 0 } end
  if #list <= R.MAX_CHARS then return end
  table.sort(list, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.k < b.k end)
  for i = 1, #list - R.MAX_CHARS do db.chars[list[i].k] = nil end
end

-- Your other characters of a class, as "Name (level)" sorted by name; the current character is left out.
function R.AltsOf(cls)
  local mine, out = R.CharKey(), {}
  for k, v in pairs(db and db.chars or {}) do
    if k ~= mine and v.class == cls then
      local name = k:match("^([^%-]+)") or k
      out[#out + 1] = { k = k, text = R.Plain(name) .. (num(v.level) and (" (" .. v.level .. ")") or "") }
    end
  end
  table.sort(out, function(a, b) return a.k < b.k end)
  local t = {}
  for _, x in ipairs(out) do t[#t + 1] = x.text end
  return t
end

-- Notes ------------------------------------------------------------------------------------------------------------------------------
-- Relics you carry (bags) that work for you, best first. Excludes the one in the slot.
function R.WorkingSpares()
  local out = {}
  for id in pairs(session.bags or {}) do
    local e = R.BY_ID[id]
    if e and id ~= session.equipped then
      local code = R.Verdict(e)
      if code == "works" or code == "always" then out[#out + 1] = e end
    end
  end
  table.sort(out, function(a, b)
    if (a.spells and 1 or 0) ~= (b.spells and 1 or 0) then return (a.spells and 1 or 0) > (b.spells and 1 or 0) end
    return a.order < b.order
  end)
  return out
end

-- The equipped relic in one line, or nil when nothing can be said.
function R.SlotLine()
  local eq = session.equipped
  if eq == nil then return "your relic slot could not be read" end
  if eq == false then return "your relic slot is empty" end
  local e = R.BY_ID[eq]
  if not e then
    local cls = R.RelicClass(eq)
    if cls then return "you wear " .. R.Plain(R.ItemName(eq) or ("item " .. eq)) .. ", a relic Relicwise does not know (data of " .. R.DATA_DATE .. ")" end
    return "your relic slot holds a non-relic item"
  end
  local code, list = R.Verdict(e)
  return "you wear " .. e.name .. ": " .. R.VerdictText(code, list, e)
end

-- The note after an equipment or spell change. force = the player asked (/relic check). Returns true when it spoke.
function R.Check(force)
  if not me or R.Paused() then return false end
  if not force then
    if not db.opts.auto or quiet() then return false end
    if inCombat() then session.pendingCheck = true; return false end
  end
  if R.HasRelicSlot() ~= true then
    if force then say("this character has no relic slot.") end
    return false
  end
  local eq = session.equipped
  local spares = R.WorkingSpares()
  local spare = spares[1] and (" You carry " .. spares[1].name .. " (" .. (spares[1].spells and ("acts on " .. R.SpellsText(spares[1])) or spares[1].effect) .. ").") or ""
  if eq == false then
    -- an empty slot is often a swap in progress: only /relic check reports it
    if not force then return false end
    say("your relic slot is empty." .. spare)
    return true
  end
  if not eq or not R.BY_ID[eq] then
    if force then say(R.SlotLine() .. ".") end
    return force == true
  end
  local e = R.BY_ID[eq]
  local code = R.Verdict(e)
  if code ~= "missing" and code ~= "other" then
    if force then say(R.SlotLine() .. ".") end
    return force == true
  end
  local key = eq .. ":" .. code
  if not force and session.noted[key] then return false end
  session.noted[key] = true
  say(R.SlotLine() .. "." .. spare)
  return true
end

-- Reads ------------------------------------------------------------------------------------------------------------------------------
-- Reads the slot and the bags (out of combat). Keeps the last good reads when a read fails.
function R.Refresh()
  if not me or inCombat() or R.Paused() then session.dirty = true; return false end
  local eq = R.Equipped()
  if eq ~= nil then session.equipped = eq end
  local bags = R.ScanBags()
  if bags then session.bags = bags end
  if eq and not R.BY_ID[eq] and R.RelicClass(eq) and not R.ItemName(eq) then R.RequestItem(eq) end
  session.dirty = false
  R.SaveChar()
  changed("data")
  return true
end

-- Reads the spellbook; returns true when the set of known spells changed from an earlier good read.
local function signature(book)
  if not book then return nil end
  local list = {}
  for k in pairs(book.known) do list[#list + 1] = "k" .. k end
  for k in pairs(book.other) do list[#list + 1] = "o" .. k end
  table.sort(list)
  return table.concat(list, "\1")
end
function R.ReadSpells()
  if not me or inCombat() or R.Paused() then session.dirty = true; return false end
  local book = R.ReadSpellbook()
  if not book then return false end   -- unreadable: keep the last good read
  local before = session.bookSig
  session.book = book
  session.bookSig = signature(book)
  changed("data")
  return before ~= nil and before ~= session.bookSig
end

function R.SpellsSoon()
  session.spellToken = session.spellToken + 1
  local token = session.spellToken
  after(R.SPELL_WAIT, function()
    if token ~= session.spellToken then return end
    if inCombat() then session.dirty = true; return end
    if R.ReadSpells() then R.SaveChar(); R.Check(false) end
  end)
end

function R.EquipSoon()
  session.equipToken = session.equipToken + 1
  local token = session.equipToken
  after(R.EQUIP_WAIT, function()
    if token ~= session.equipToken then return end
    if inCombat() then session.dirty = true; session.pendingCheck = true; return end
    local before = session.equipped
    R.Refresh()
    if session.equipped ~= nil and session.equipped ~= before then R.Check(false) end
  end)
end

function R.BankSoon()
  session.bankToken = session.bankToken + 1
  local token = session.bankToken
  after(R.BANK_WAIT, function()
    if token ~= session.bankToken or not session.bankOpen or not me or R.Paused() then return end
    local bank = R.ScanBank()
    if not bank then return end
    me.bank = { n = bank, at = now() }
    R.SaveChar()
    changed("data")
  end)
end

-- Plans ------------------------------------------------------------------------------------------------------------------------------
-- The relics of a class in the order shown: working and usable first, then by level needed (high first), then catalogue order.
function R.ClassList(cls)
  local level = R.Level()
  local mine = (cls == R.Class())
  local rank = { always = 1, works = 0, other = 2, unknown = 3, missing = 4, class = 5 }
  local out = {}
  for _, e in ipairs(R.RELICS) do
    if e.cls == cls then
      local code, list = "class", nil
      if mine then code, list = R.Verdict(e) end
      local usable = nil   -- unknown level: neither usable nor "above your level"
      if level then usable = (e.req or 1) <= level end
      out[#out + 1] = { e = e, code = code, list = list, usable = usable, owned = mine and ownedAny(e.id) or false }
    end
  end
  table.sort(out, function(a, b)
    local ua, ub = a.usable == false and 1 or 0, b.usable == false and 1 or 0
    if ua ~= ub then return ua < ub end
    if rank[a.code] ~= rank[b.code] then return rank[a.code] < rank[b.code] end
    if (a.e.req or 1) ~= (b.e.req or 1) then return (a.e.req or 1) > (b.e.req or 1) end
    return a.e.order < b.e.order
  end)
  return out
end

local QCOLOR = { [2] = "|cff1eff00", [3] = "|cff0070dd", [4] = "|cffa335ee" }
function R.Colored(e) return (QCOLOR[e.q] or "") .. e.name .. "|r" end

function R.EntryText(row, showVerdict)
  local e = row.e
  local tag = ""
  if showVerdict then tag = " [" .. R.SHORT[row.code] .. "]" end
  local s = R.Colored(e) .. tag .. (row.owned and " |cff40ff40(owned)|r" or "") .. "\n    " .. (e.effect:gsub("^%l", string.upper)) .. "."
  s = s .. " Level " .. (e.req or 1) .. ", " .. (e.bind == "BoE" and "binds when equipped" or "binds when picked up") .. "."
  if row.code == "missing" or row.code == "other" or (row.code == "unknown" and row.list) then
    s = s .. "\n    " .. (R.VerdictText(row.code, row.list, e):gsub("^%l", string.upper)) .. "."
  end
  s = s .. "\n    |cff9d9d9dFrom: " .. e.src.text .. "|r"
  if e.src.kind == "craft" and e.bind == "BoP" then s = s .. "\n    |cff9d9d9dBinds when picked up: only an Enchanter can make one for themselves.|r" end
  return s
end

function R.SpellbookState()
  if R.EnglishClient() == false then return "Spell checks are off: they need an English client. Effects and sources still show." end
  if not session.book then return "Your spellbook has not been read yet (it is read out of combat)." end
  return nil
end

function R.YoursText()
  local cls = R.Class()
  if not cls then return "Your class could not be read yet." end
  if not R.CLASSES[cls] then
    local t = { "Your class has no relic slot. Paladins, shamans and druids wear relics.", "" }
    local carried = {}
    for id, n in pairs(session.bags or {}) do
      local rc = R.RelicClass(id)
      if rc then carried[#carried + 1] = R.Plain(R.ItemName(id) or ("item " .. id)) .. (n > 1 and (" x" .. n) or "") .. " (" .. (R.CLASSES[rc] or rc) .. ")" end
    end
    table.sort(carried)
    if #carried > 0 then t[#t + 1] = "You carry: " .. table.concat(carried, ", ") .. "." end
    return table.concat(t, "\n")
  end
  local t = {}
  t[#t + 1] = (R.SlotLine():gsub("^%l", string.upper)) .. "."
  local st = R.SpellbookState()
  if st then t[#t + 1] = st end
  t[#t + 1] = ""
  local owned, spare = {}, {}
  for _, row in ipairs(R.ClassList(cls)) do
    if row.owned and row.e.id ~= session.equipped then owned[#owned + 1] = row end
  end
  if #owned > 0 then
    t[#t + 1] = "|cffffd100Relics you own|r"
    for _, row in ipairs(owned) do
      t[#t + 1] = R.EntryText(row, true)
      local o = R.OwnedText(row.e.id)
      if o then t[#t + 1] = "    " .. o end
    end
  else
    t[#t + 1] = "You own no other relic of the list in your bags" .. ((me and me.bank) and " or bank." or " (the bank counts after you open it once).")
  end
  for _, row in ipairs(R.ClassList(cls)) do
    if not row.owned and row.usable ~= false and (row.code == "works" or row.code == "always") then spare[#spare + 1] = row end
  end
  t[#t + 1] = ""
  if #spare > 0 then
    t[#t + 1] = "|cffffd100You could use now (level and spellbook fit)|r"
    for i = 1, math.min(#spare, 4) do t[#t + 1] = R.EntryText(spare[i], false) end
    if #spare > 4 then t[#t + 1] = "    ... and " .. (#spare - 4) .. " more on the All relics tab." end
  end
  local bank = me and me.bank
  t[#t + 1] = ""
  t[#t + 1] = "|cff9d9d9d" .. (bank and ("Bank counted " .. (R.Ago(now() - (bank.at or 0)) or "earlier") .. ".") or "The bank is counted when you open it.") ..
    " Relic data checked " .. R.DATA_DATE .. " (Wowhead WoW: Forever tooltips; sources marked \"per guides\" come from guide sites).|r"
  return table.concat(t, "\n")
end

function R.AllText(cls)
  cls = cls or session.viewClass or R.Class()
  if not cls or not R.CLASSES[cls] then cls = session.viewClass end
  if not cls or not R.CLASSES[cls] then
    return "Your class has no relic slot. /relic class paladin|shaman|druid shows that class's relics."
  end
  local mine = cls == R.Class()
  local t = { "|cffffd100" .. R.CLASSES[cls] .. " relics (" .. plural(#R.ClassList(cls), "relic") .. ")|r" .. (mine and "" or " - another class: no spell checks") }
  local st = mine and R.SpellbookState()
  if st then t[#t + 1] = st end
  local level = R.Level()
  local later = false
  for _, row in ipairs(R.ClassList(cls)) do
    if row.usable == false and not later and mine then
      later = true
      t[#t + 1] = ""
      t[#t + 1] = "|cffffd100Above your level (" .. (level or "?") .. ")|r"
    end
    t[#t + 1] = R.EntryText(row, mine)
  end
  return table.concat(t, "\n")
end

function R.CharsText()
  local list = {}
  for k, v in pairs(db.chars) do list[#list + 1] = { k = k, v = v } end
  table.sort(list, function(a, b) return a.k < b.k end)
  local t = { "|cffffd100Your characters|r" }
  local shown = 0
  for _, x in ipairs(list) do
    local v = x.v
    local own = 0
    for _ in pairs(v.own or {}) do own = own + 1 end
    if R.CLASSES[v.class] or own > 0 then
      shown = shown + 1
      local s = R.Plain(x.k) .. " (" .. (R.CLASSES[v.class] or (type(v.class) == "string" and (v.class:sub(1, 1) .. v.class:sub(2):lower())) or "?") ..
        (num(v.level) and (" " .. v.level) or "") .. "): "
      if R.CLASSES[v.class] then
        if v.relic == false then s = s .. "relic slot empty"
        elseif num(v.relic) then
          local e = R.BY_ID[v.relic]
          s = s .. (e and e.name or ("item " .. v.relic))
          if v.verdict then s = s .. " [" .. R.SHORT[v.verdict] .. "]" end
        else s = s .. "relic slot not read yet" end
      else
        s = s .. "carries relics for other classes"
      end
      local names = {}
      for id, n in pairs(v.own or {}) do
        local e = R.BY_ID[id]
        if e and id ~= v.relic then names[#names + 1] = e.name .. (n > 1 and (" x" .. n) or "") end
      end
      table.sort(names)
      if #names > 0 then s = s .. "; also owns " .. table.concat(names, ", ") end
      s = s .. ". |cff9d9d9d" .. ((num(v.at) and v.at > 0) and ("Seen " .. (R.Ago(now() - v.at) or "at an unknown time") .. ".") or "Update time unknown.") .. "|r"
      t[#t + 1] = s
    end
  end
  if shown == 0 then t[#t + 1] = "No paladin, shaman or druid seen yet. Log in on each once." end
  return table.concat(t, "\n")
end

function R.StatusLine()
  local cls = R.Class()
  if R.Paused() then return "paused on this character" end
  if not cls then return "class not read yet" end
  if not R.CLASSES[cls] then return "this character has no relic slot" end
  local n, now_ = 0, 0
  for _, row in ipairs(R.ClassList(cls)) do
    if row.owned then n = n + 1 end
    if not row.owned and row.usable ~= false and (row.code == "works" or row.code == "always") then now_ = now_ + 1 end
  end
  return R.SlotLine() .. "; " .. plural(n, "relic") .. " owned; " .. plural(now_, "relic you do not own fits", "relics you do not own fit") .. " you now"
end

-- Tooltip lines for an item id (live reads), or nil.
function R.TooltipLines(id)
  id = num(id)
  if not id or not me or R.Paused() or not db.opts.tips then return nil end
  local cls = R.RelicClass(id)
  if not cls then return nil end
  local e = R.BY_ID[id]
  if not e then return { "Relicwise: a " .. (R.CLASSES[cls] or "") .. " relic it does not know (data of " .. R.DATA_DATE .. ")." } end
  local mine = R.Class()
  local lines = {}
  if mine and mine ~= e.cls then
    lines[1] = "Relicwise: " .. R.CLASSES[e.cls] .. " relic."
    if e.bind == "BoE" then
      local alts = R.AltsOf(e.cls)
      if #alts > 0 then lines[2] = "Fits your " .. R.CLASSES[e.cls]:lower() .. (#alts == 1 and "" or "s") .. ": " .. table.concat(alts, ", ") .. "." end
    end
  else
    local code, list = R.Verdict(e, nil, mine)
    lines[1] = "Relicwise: " .. R.VerdictText(code, list, e) .. "."
  end
  lines[#lines + 1] = "From: " .. e.src.text .. "."
  if mine == e.cls then
    local o = R.OwnedText(id)
    if o then lines[#lines + 1] = o end
  end
  return lines
end

-- Saved variables ------------------------------------------------------------------------------------------------------------------
local DEFAULT_OPTS = { tips = true, auto = true }
local function sanitizeCounts(t)
  if type(t) ~= "table" then return nil end
  local out, k = {}, 0
  for id, n in pairs(t) do
    if num(id) and R.BY_ID[id] and num(n) and n > 0 and n < 1000 and k < 100 then out[id] = math.floor(n); k = k + 1 end
  end
  return out
end
R.SanitizeCounts = sanitizeCounts

function R.Init()
  if type(RelicwiseDB) ~= "table" then RelicwiseDB = {} end
  if type(RelicwiseCharDB) ~= "table" then RelicwiseCharDB = {} end
  db, me = RelicwiseDB, RelicwiseCharDB
  if type(db.opts) ~= "table" then db.opts = {} end
  for k, v in pairs(DEFAULT_OPTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  if type(db.chars) ~= "table" then db.chars = {} end
  for k, v in pairs(db.chars) do
    if type(k) ~= "string" or #k > 80 or type(v) ~= "table" or type(v.class) ~= "string" or #v.class > 20 then db.chars[k] = nil
    else
      v.own = sanitizeCounts(v.own) or {}
      if not (v.relic == false or (num(v.relic) and v.relic > 0)) then v.relic = nil end
      if not R.SHORT[v.verdict] then v.verdict = nil end
      if not num(v.level) then v.level = nil end
      if not num(v.at) then v.at = nil end
    end
  end
  R.TrimChars()
  me.paused = me.paused == true
  if type(me.bank) ~= "table" or not num(me.bank.at) then me.bank = nil
  else me.bank = { n = sanitizeCounts(me.bank.n) or {}, at = me.bank.at } end
  R.db, R.me = db, me
end

function R.SetPaused(p)
  me.paused = p
  if p then session.pendingCheck = false end
  say(p and "paused on this character. /relic on to resume." or "on.")
  changed("paused")
  -- nothing was read while paused: read again so tooltips and the window are not stale
  if not p and not inCombat() then R.Refresh(); R.ReadSpells() end
end

-- Slash ------------------------------------------------------------------------------------------------------------------------------
R.HELP = {
  "/relic - your relic slot, the relics you own and the ones that fit you   /relic status - one line",
  "/relic all - every relic for your class with its source   /relic class paladin|shaman|druid - another class's list",
  "/relic chars - your characters' relics   /relic check - is your relic acting on a spell you have?",
  "/relic tips on|off - tooltip lines   /relic auto on|off - the note when your relic acts on nothing you have",
  "/relic off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

local CLASS_ARG = { paladin = "PALADIN", pally = "PALADIN", shaman = "SHAMAN", druid = "DRUID" }

function R.Slash(input)
  if not me then return end
  local raw = trim(str(input) or "")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then R.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then R.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(R.HELP) do say(l) end
  elseif cmd == "status" then
    if not inCombat() and not R.Paused() then R.Refresh(); R.ReadSpells() end
    say(R.StatusLine() .. ".")
  elseif cmd == "check" then
    if R.Paused() then say("paused on this character. /relic on to resume."); return end
    if inCombat() then say("after combat."); return end
    R.Refresh(); R.ReadSpells()
    R.Check(true)
  elseif cmd == "" or cmd == "show" or cmd == "all" or cmd == "chars" or cmd == "alts" or cmd == "class" then
    if inCombat() then say("after combat."); return end
    if R.Paused() then say("paused on this character. /relic on to resume."); return end
    local tab = "yours"
    if cmd == "all" then tab = "all"; session.viewClass = nil
    elseif cmd == "chars" or cmd == "alts" then tab = "chars"
    elseif cmd == "class" then
      local c = CLASS_ARG[larg]
      if not c then say("/relic class paladin, shaman or druid."); return end
      session.viewClass = c
      tab = "all"
    end
    R.Refresh(); R.ReadSpells()
    if R.Toggle then R.Toggle(tab, cmd == "class") else say(R.StatusLine() .. ".") end
  elseif cmd == "tips" or cmd == "auto" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "auto" and not db.opts.auto then session.pendingCheck = false end
  else
    for _, l in ipairs(R.HELP) do say(l) end
  end
end

-- /relic is claimed only at login and only if no other addon uses it; /relicwise always.
function R.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "RELICWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function R.RegisterSlash(claim)
  SLASH_RELICWISE1 = "/relicwise"
  if claim and SLASH_RELICWISE2 == nil and not R.SlashTaken("/relic") then SLASH_RELICWISE2 = "/relic" end
  SlashCmdList.RELICWISE = R.Slash
end

-- Events -------------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
R.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "SPELLS_CHANGED", "PLAYER_LEVEL_UP", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "PLAYERBANKSLOTS_CHANGED", "GET_ITEM_INFO_RECEIVED", "ACTIVE_TALENT_GROUP_CHANGED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function R.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Relicwise" then return end
    R.Init()
    R.StartLoginQuiet()
    R.RegisterSlash(false)
    if R.InitUI then R.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = call(rawget(_G, "InCombatLockdown")) == true
    R.StartLoginQuiet()
    R.RegisterSlash(true)
  elseif event == "PLAYER_ENTERING_WORLD" then
    local login, reload = ...
    if bool(login) == true or bool(reload) == true then
      R.StartLoginQuiet()
      session.noted = {}
      -- in combat both reads mark the session dirty, so they run when combat ends
      after(R.SETTLE, function() R.ReadSpells(); R.Refresh() end)
    end
  elseif event == "PLAYER_REGEN_DISABLED" then
    if R.HideForCombat then R.HideForCombat() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if session.dirty then
      if R.ReadSpells() then session.pendingCheck = true end   -- a spell change seen only now still gets its note
      R.Refresh()
    end
    if session.pendingCheck then
      session.pendingCheck = false
      after(1, function() if not inCombat() then R.Check(false) end end)
    end
  elseif event == "BAG_UPDATE_DELAYED" or event == "PLAYER_LEVEL_UP" then
    R.Refresh()
    if session.bankOpen then R.BankSoon() end
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    local slot = ...
    slot = num(slot)
    if slot == nil or slot == (num(rawget(_G, "INVSLOT_RANGED")) or R.SLOT) then R.EquipSoon() end
  elseif event == "SPELLS_CHANGED" or event == "ACTIVE_TALENT_GROUP_CHANGED" then
    R.SpellsSoon()
  elseif event == "BANKFRAME_OPENED" then
    session.bankOpen = true
    R.BankSoon()
  elseif event == "PLAYERBANKSLOTS_CHANGED" then
    if session.bankOpen then R.BankSoon() end
  elseif event == "BANKFRAME_CLOSED" then
    session.bankOpen = false
    session.bankToken = session.bankToken + 1
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    local id = num((...))
    if id and id == session.equipped and not inCombat() then changed("data") end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(R.OnEvent, ...)
  if not ok and R.debug then say("error: " .. tostring(err)) end
end)
