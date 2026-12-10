-- Pitchwise: am I ready for this raid or dungeon, and one honest line that says so.
-- Pick-up raids on Forever ask the same things in every whisper: role and spec, item level, the Tier 0.5 pieces,
-- the attunement or key, whether you are already saved, and whether you bring flasks and elixirs. Pitchwise reads
-- your own character (out of combat) and answers all of it:
-- * A readiness card per destination: what blocks you (level, the Drakefire Amulet left in the bank), what to fix
--   (repairs, bag space, no consumables in the bags), and what helps (keys, set pieces, resistances).
-- * One line for the raid leader, built only from what the game confirms. Unknown values are left out, never guessed.
--   Pitchwise never sends it: a click puts it in your chat box (or a whisper to your target / last whisper) and you
--   press Enter yourself.
-- * The same card for every character you have logged in, as of that character's last login.
-- Read-only: bags, equipment, durability, saved instances, talents, professions, resistances. No chat sends, no
-- addon messages, no protected calls, no combat data.
Pitchwise = {}
local P = Pitchwise
P.VERSION = "0.1.1"
P.MAX_LINE = 255          -- the server's chat limit, in bytes
P.MAX_NOTE = 80
P.MAX_CHARS = 60
P.MAX_IDS = 60
P.LOW_DURABILITY = 30     -- percent: below this an item needs a repair before the pull
P.MIN_FREE = 4            -- general bag slots
P.RENDER_DELAY = 0.3

-- Destinations. Level 60 for every Forever raid is confirmed (Blizzard raid overview, Dec 2026); dungeon levels are the
-- usual guide ranges and only produce a note. Access items are matched by name (IDs are hints for the bank count only).
-- need: "each" = every player needs their own in the bags; "one" = one per group opens the way; "nice" = optional.
P.DEST = {
  { key = "barrow", name = "The Barrow Deeps", short = "Barrow", raid = true, size = 10, level = 60,
    names = { "The Barrow Deeps", "Barrow Deeps", "Vord'anaar Prison" },
    items = { { name = "Brooch of the Wardens", need = "nice", what = "opens the last three bosses" } } },
  { key = "hyjal", name = "Hyjal Summit", short = "Hyjal", raid = true, size = 20, level = 60, names = { "Hyjal Summit" } },
  { key = "ony", name = "Onyxia's Lair", short = "Ony", raid = true, size = 40, level = 60, names = { "Onyxia's Lair" },
    items = { { name = "Drakefire Amulet", id = 16309, need = "each", what = "lets you into the raid" } },
    resist = 2 },
  { key = "ubrs", name = "Upper Blackrock Spire", short = "UBRS", raid = true, size = 10, rec = 58,
    names = { "Upper Blackrock Spire", "Blackrock Spire" },
    items = { { name = "Seal of Ascension", id = 12344, need = "one", what = "opens the door (one per group)" } } },
  { key = "scholo", name = "Scholomance", short = "Scholo", size = 5, rec = 58, names = { "Scholomance" },
    items = { { name = "Skeleton Key", id = 13704, need = "one", what = "opens the gate (one per group)" } } },
  { key = "strat", name = "Stratholme", short = "Strat", size = 5, rec = 58, names = { "Stratholme" },
    items = { { name = "Key to the City", id = 12382, need = "nice", what = "the service entrance" } } },
  { key = "dm", name = "Dire Maul", short = "DM", size = 5, rec = 56, names = { "Dire Maul" },
    items = { { name = "Crescent Key", id = 18249, need = "one", what = "opens West and North (one per group)" } } },
  { key = "brd", name = "Blackrock Depths", short = "BRD", size = 5, rec = 52, names = { "Blackrock Depths" },
    items = { { name = "Shadowforge Key", id = 11000, need = "nice", what = "the Shadowforge doors" },
      { name = "Prison Cell Key", id = 11140, need = "nice", what = "the Detention Block cells" } } },
  { key = "lbrs", name = "Lower Blackrock Spire", short = "LBRS", size = 5, rec = 55, names = { "Lower Blackrock Spire" } },
}
P.BY_KEY = {}
for i, d in ipairs(P.DEST) do d.index = i; P.BY_KEY[d.key] = d end
P.ALIAS = { onyxia = "ony", ["onyxia's lair"] = "ony", barrows = "barrow", ["barrow deeps"] = "barrow", bd = "barrow",
  ["hyjal summit"] = "hyjal", mh = "hyjal", scholomance = "scholo", stratholme = "strat", ["dire maul"] = "dm",
  ["blackrock depths"] = "brd", ["upper blackrock spire"] = "ubrs", ["lower blackrock spire"] = "lbrs" }

P.SCHOOLS = { [1] = "holy", [2] = "fire", [3] = "nature", [4] = "frost", [5] = "shadow", [6] = "arcane" }
P.PROFS = { alchemy = true, blacksmithing = true, enchanting = true, engineering = true, herbalism = true,
  leatherworking = true, mining = true, skinning = true, tailoring = true }
P.PARTS = { "build", "ilvl", "set", "access", "saved", "cons", "resist", "prof" }
P.PART_HELP = { build = "talent points", ilvl = "item level", set = "set pieces", access = "keys and attunement items",
  saved = "lockout", cons = "flasks, elixirs, potions", resist = "resistance the raid asks for", prof = "professions" }
P.DEFAULT_PARTS = { build = true, ilvl = true, set = true, access = true, saved = true, cons = true, resist = true, prof = false }
P.ROLES = { tank = "Tank", heal = "Healer", dps = "DPS" }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
P.isSecret, P.str, P.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
P.call = call
local function api(ns, name)
  local t = rawget(_G, ns)
  return (type(t) == "table" and type(t[name]) == "function" and t[name]) or nil
end
local function global(name) local f = rawget(_G, name); if type(f) == "function" then return f end end

local db, me
local session = { combat = false, key = nil, snap = nil, bags = nil, instKnown = false, dirty = true, token = 0 }
P.session = session

local function wallNow() return (time and num(time())) or 0 end
P.WallNow = wallNow
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff8fc0e8Pitchwise:|r " .. msg) end end
P.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
P.after = after
function P.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and InCombatLockdown()) and true or false
end
P.InCombat = inCombat

local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
P.plural = plural
local function lower(s) s = str(s); return s and s:lower() or nil end
local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end

-- Cut a string to at most n bytes without splitting a UTF-8 character.
function P.Utf8Cut(s, n)
  if type(s) ~= "string" then return "" end
  if #s <= n then return s end
  local cut = n
  -- step back over continuation bytes, then drop a lead byte whose character would not fit
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  return s:sub(1, cut)
end

-- Free text the player typed (a note): no escape codes, no line breaks, limited length.
function P.CleanText(s, n)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|", "/"):gsub("[%c]", " "):gsub("%s+", " ")
  s = trim(s)
  if s == "" then return nil end
  return P.Utf8Cut(s, n or P.MAX_NOTE)
end

function P.Duration(sec)
  sec = num(sec)
  if not sec or sec < 0 then return "?" end
  sec = math.floor(sec)
  local d, h, m = math.floor(sec / 86400), math.floor(sec % 86400 / 3600), math.floor(sec % 3600 / 60)
  if d > 0 then return d .. "d " .. h .. "h" end
  if h > 0 then return h .. "h " .. m .. "m" end
  return math.max(m, 1) .. "m"
end

-- Characters ------------------------------------------------------------------------------------------------------------
local function myRealm()
  local r = str(call(global("GetNormalizedRealmName"))) or str(call(global("GetRealmName"))) or "?"
  return (r:gsub("%s", ""))
end
function P.CharKey()
  local n, r = call(global("UnitFullName"), "player")
  n = str(n) or str(call(global("UnitName"), "player"))
  if not n then return nil end
  r = str(r) or myRealm()
  return n .. "-" .. (r:gsub("%s", ""))
end
function P.ShortName(key)
  key = str(key)
  if not key then return "?" end
  local mine = "-" .. myRealm()
  if key:sub(-#mine) == mine then return key:sub(1, #key - #mine) end
  return key
end

-- A player name for a whisper: "Name" or "Name-Realm", no spaces or escape codes. nil if it cannot be one.
function P.CleanName(s)
  s = str(s)
  if not s then return nil end
  s = trim(s)
  if s == "" or #s > 64 or s:find("[%s|,;:%[%]%%/\\\"]") then return nil end
  if s:sub(1, 1) == "-" or s:sub(-1) == "-" then return nil end
  return s
end

-- Destinations ----------------------------------------------------------------------------------------------------------
function P.FindDest(arg)
  local a = lower(arg)
  if not a then return nil end
  a = trim(a)
  if P.BY_KEY[a] then return P.BY_KEY[a] end
  if P.ALIAS[a] then return P.BY_KEY[P.ALIAS[a]] end
  for _, d in ipairs(P.DEST) do
    if d.short:lower() == a or d.name:lower() == a then return d end
  end
  return nil
end

-- The destination whose instance you are standing in, if any.
function P.DestHere()
  local name, itype = call(global("GetInstanceInfo"))
  name, itype = str(name), str(itype)
  if not name or not itype or itype == "none" then return nil end
  local n = name:lower()
  for _, d in ipairs(P.DEST) do
    for _, x in ipairs(d.names) do if x:lower() == n then return d end end
  end
  return nil
end

-- Reading the character ---------------------------------------------------------------------------------------------------
-- Talent points per tree with the name of the biggest tree (classic talent API), or the specialization (12.x API).
function P.ReadSpec()
  local out = {}
  local n = num(call(global("GetNumTalentTabs")))
  if n and n >= 1 then
    local pts, best, bestName, tie = {}, -1, nil, false
    for t = 1, math.min(n, 5) do
      local a, b, c, _, e = call(global("GetTalentTabInfo"), t)
      -- classic: name, icon, pointsSpent, ...; later builds: id, name, description, icon, pointsSpent
      local name, spent
      if type(a) == "number" then name, spent = str(b), num(e) else name, spent = str(a), num(c) end
      if spent == nil or spent < 0 then pts = nil; break end
      spent = math.floor(spent)
      pts[#pts + 1] = spent
      if spent > best then best, bestName, tie = spent, name, false elseif spent == best then tie = true end
    end
    if pts and #pts > 0 then
      local total = 0
      for _, v in ipairs(pts) do total = total + v end
      if total > 0 then
        out.build = table.concat(pts, "/")
        if not tie then out.spec = bestName end
      end
    end
  end
  if not out.spec then
    local idx = num(call(api("C_SpecializationInfo", "GetSpecialization"))) or num(call(global("GetSpecialization")))
    if idx and idx >= 1 then
      local info = api("C_SpecializationInfo", "GetSpecializationInfo") or global("GetSpecializationInfo")
      local _, name, _, _, role = call(info, idx)
      out.spec = str(name)
      role = str(role)
      if role == "TANK" then out.role = "tank" elseif role == "HEALER" then out.role = "heal" elseif role == "DAMAGER" then out.role = "dps" end
    end
  end
  return out
end

local function itemInfo(link)
  local f = api("C_Item", "GetItemInfo") or global("GetItemInfo")
  return call(f, link)
end

-- Equipped gear: item level, the biggest item set, durability. Unknown stays nil.
P.GEAR_SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
function P.ReadGear()
  local out = {}
  -- item level: the client's own average first
  local _, equipped = call(global("GetAverageItemLevel"))
  equipped = num(equipped)
  if equipped and equipped > 0 and equipped < 1000 then out.ilvl = math.floor(equipped) end
  local sum, n, unknown = 0, 0, false
  local sets, setNames, setUnknown, setSeen = {}, {}, false, {}
  local minDur, broken, durSeen = nil, 0, false
  local detailed = api("C_Item", "GetDetailedItemLevelInfo") or global("GetDetailedItemLevelInfo")
  local setInfo = api("C_Item", "GetItemSetInfo") or global("GetItemSetInfo")
  local offHand = str(call(global("GetInventoryItemLink"), "player", 17))
  for _, slot in ipairs(P.GEAR_SLOTS) do
    local link = str(call(global("GetInventoryItemLink"), "player", slot))
    if link then
      local lvl = num(call(detailed, link))
      local iname, _, _, ilvl2, _, _, _, _, equipLoc, _, _, _, _, _, _, setID = itemInfo(link)
      if not lvl then lvl = num(ilvl2) end
      if lvl and lvl > 0 then
        sum, n = sum + lvl, n + 1
        -- a two-hander with the off hand empty fills both hands (as the client's own average counts it)
        if slot == 16 and not offHand then
          equipLoc = str(equipLoc)
          if equipLoc == "INVTYPE_2HWEAPON" then sum, n = sum + lvl, n + 1
          elseif not equipLoc then unknown = true end
        end
      else unknown = true end
      if str(iname) == nil then setUnknown = true end
      setID = num(setID)
      if setID and setID > 0 then
        -- each piece counts once (the same item worn twice is still one piece of the set)
        local itemID = tonumber(link:match("item:(%d+)") or "") or link
        if not setSeen[setID .. ":" .. itemID] then
          setSeen[setID .. ":" .. itemID] = true
          sets[setID] = (sets[setID] or 0) + 1
        end
        if not setNames[setID] then setNames[setID] = str(call(setInfo, setID)) end
      end
    end
    local cur, max = call(global("GetInventoryItemDurability"), slot)
    cur, max = num(cur), num(max)
    if cur and max and max > 0 and cur >= 0 then
      durSeen = true
      local pct = math.floor(cur / max * 100)
      if not minDur or pct < minDur then minDur = pct end
      if cur == 0 then broken = broken + 1 end
    end
  end
  if not out.ilvl and n > 0 and not unknown then out.ilvl = math.floor(sum / n); out.ilvlItems = n end
  local bestID, bestN = nil, 1
  for id, c in pairs(sets) do
    if c > bestN or (c == bestN and bestID and id < bestID) then bestID, bestN = id, c end
  end
  -- an item still loading could be one more piece: then the count is not known and is left out
  if setUnknown then out.setUnknown = true
  elseif bestID and bestN >= 2 and setNames[bestID] then out.set = { name = setNames[bestID], n = bestN } end
  if durSeen then out.dur, out.broken = minDur, broken end
  return out
end

-- Consumable kinds. The item class (consumable = 0) and subclass decide where the client says so; older item data
-- puts everything under subclass 0, so the English name decides there.
P.SUBCLASS = { [1] = "potion", [2] = "elixir", [3] = "flask", [4] = "scroll", [5] = "food", [6] = "weapon", [7] = "bandage" }
P.CONS_KINDS = { juju = true }
for _, k in pairs(P.SUBCLASS) do P.CONS_KINDS[k] = true end
function P.ConsumableKind(name, classID, subClassID)
  classID, subClassID = num(classID), num(subClassID)
  if classID and classID ~= 0 then return nil end
  if subClassID and P.SUBCLASS[subClassID] then return P.SUBCLASS[subClassID] end
  local n = lower(name)
  if not n then return nil end
  if n:find("^flask of ") then return "flask" end
  if n:find("juju ", 1, true) == 1 then return "juju" end
  if n:find("elixir", 1, true) then return "elixir" end
  if n:find("potion", 1, true) then return "potion" end
  if n:find("sharpening stone", 1, true) or n:find("weightstone", 1, true) or n:find("wizard oil", 1, true)
    or n:find("mana oil", 1, true) then return "weapon" end
  if n:find("^scroll of ") then return "scroll" end
  if n:find("bandage", 1, true) then return "bandage" end
  return nil
end

local function nameFromLink(link)
  local s = str(link)
  if not s then return nil end
  local n = s:match("|h%[(.-)%]|h")
  if n and n ~= "" then return n end
end
P.NameFromLink = nameFromLink

local function idFromLink(link)
  local s = str(link)
  local id = s and tonumber(s:match("item:(%d+)") or "")
  return id and id > 0 and math.floor(id) or nil
end

local function bagSlots(bag) return num(call(api("C_Container", "GetContainerNumSlots") or global("GetContainerNumSlots"), bag)) end
local function slotInfo(bag, slot)
  local f = api("C_Container", "GetContainerItemInfo")
  if f then
    local ok, info = pcall(f, bag, slot)
    if not ok then return false end
    if info == nil then return nil end
    if type(info) ~= "table" or isSecret(info) then return false end
    return { id = num(info.itemID), link = str(info.hyperlink), count = num(info.stackCount), locked = bool(info.isLocked) }
  end
  f = global("GetContainerItemInfo")
  if not f then return false end
  local ok, icon, count, locked, _, _, _, link, _, _, id = pcall(f, bag, slot)
  if not ok then return false end
  if icon == nil and link == nil and id == nil then return nil end
  return { id = num(id) or idFromLink(link), link = str(link), count = num(count), locked = bool(locked) }
end

-- The bags (and the keyring where the client has one): item counts by name and consumable kinds.
-- A slot that cannot be read, an item still loading or a stack being moved makes the whole read fail (nil), so the
-- last complete read is kept instead of a partial one.
function P.ScanBags()
  local last = num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local bags = {}
  for b = 0, last do bags[#bags + 1] = b end
  local keyring = num(rawget(_G, "KEYRING_CONTAINER")) or -2
  local kn = bagSlots(keyring)
  if kn and kn > 0 then bags[#bags + 1] = keyring end
  local instant = api("C_Item", "GetItemInfoInstant") or global("GetItemInfoInstant")
  local out = { names = {}, ids = {}, cons = {} }
  for _, b in ipairs(bags) do
    local n = bagSlots(b)
    if n == nil and b >= 0 and b <= last then return nil end
    for s = 1, math.min(n or 0, 64) do
      local it = slotInfo(b, s)
      if it == false then return nil end
      if it then
        if it.locked then return nil end
        local name = nameFromLink(it.link)
        if not name and it.id then name = str(call(api("C_Item", "GetItemNameByID"), it.id)) end
        if not name then return nil end
        local count = (it.count and it.count >= 1) and math.floor(it.count) or 1
        local key = name:lower()
        out.names[key] = (out.names[key] or 0) + count
        if it.id then out.ids[key] = it.id end
        local _, _, _, _, _, classID, subClassID = call(instant, it.id or it.link)
        local kind = P.ConsumableKind(name, classID, subClassID)
        if kind then out.cons[kind] = (out.cons[kind] or 0) + count end
      end
    end
  end
  return out
end

-- Free general-purpose bag slots (bags 1-4 and the backpack; the reagent bag and special bags do not count).
function P.FreeSlots()
  local last = num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local f = api("C_Container", "GetContainerNumFreeSlots") or global("GetContainerNumFreeSlots")
  if not f then return nil end
  local free = 0
  for b = 0, last do
    local ok, n, family = pcall(f, b)
    if not ok then return nil end
    n, family = num(n), num(family)
    if n == nil then return nil end
    if (family or 0) == 0 then free = free + n end
  end
  return free
end

-- How many of an item are in the bank: everything you own minus your bags. nil when the client cannot say.
function P.BankCount(id)
  if not id then return nil end
  local f = api("C_Item", "GetItemCount") or global("GetItemCount")
  local all, bags = num(call(f, id, true)), num(call(f, id, false))
  if not all or not bags then return nil end
  return math.max(0, all - bags)
end

-- Equipped items by lower-case name and by item ID. unknown = an equipped item whose name is not loaded yet.
function P.ReadWorn()
  local names, ids, unknown = {}, {}, false
  local link = global("GetInventoryItemLink")
  if not link then return names, ids, true end
  for slot = 1, 19 do
    local l = str(call(link, "player", slot))
    if l then
      local id = idFromLink(l)
      if id then ids[id] = true end
      local n = nameFromLink(l)
      if n then names[n:lower()] = true else unknown = true end
    end
  end
  return names, ids, unknown
end

-- Access items: "bags", "worn", "bank", "none" or nil (unknown). A worn Drakefire Amulet counts like one in the bags.
function P.ReadAccess(bagScan)
  local out = {}
  local wornNames, wornIDs, wornUnknown = P.ReadWorn()
  for _, d in ipairs(P.DEST) do
    for _, it in ipairs(d.items or {}) do
      local key = it.name:lower()
      if out[key] == nil then
        local inBags = bagScan and bagScan.names[key]
        if inBags and inBags > 0 then
          out[key] = "bags"
          if bagScan.ids[key] and db then P.LearnID(key, bagScan.ids[key]) end
        else
          -- (a list without holes: a learned ID may be missing, the known ID must still be asked)
          local ids = {}
          if db and db.ids[key] then ids[#ids + 1] = db.ids[key] end
          if it.id and it.id ~= ids[1] then ids[#ids + 1] = it.id end
          local worn = wornNames[key] == true
          for _, id in ipairs(ids) do if wornIDs[id] then worn = true end end
          local bank, unknown = false, wornUnknown
          for _, id in ipairs(ids) do
            local c = P.BankCount(id)
            if c == nil then unknown = true elseif c > 0 then bank = true end
          end
          if worn then out[key] = "worn"
          elseif bank then out[key] = "bank" elseif bagScan and not unknown then out[key] = "none" end
        end
      end
    end
  end
  return out
end

function P.LearnID(key, id)
  if not db or not key or not num(id) then return end
  if db.ids[key] == id then return end
  local n = 0
  for _ in pairs(db.ids) do n = n + 1 end
  if not db.ids[key] and n >= P.MAX_IDS then return end
  db.ids[key] = id
end

-- Raid lockouts for the destinations. nil until the client has sent the instance list once this session.
function P.ReadSaved(now)
  if not session.instKnown then return nil end
  local n = num(call(global("GetNumSavedInstances")))
  if not n then return nil end
  local out = {}
  local info = global("GetSavedInstanceInfo")
  if not info then return nil end
  for i = 1, math.min(n, 100) do
    local ok, name, id, reset, _, locked, extended, _, isRaid, _, _, total, prog = pcall(info, i)
    if not ok then return nil end
    -- an entry that cannot be read could be the very raid asked about: then nothing is known
    if isSecret(name) or isSecret(reset) or isSecret(locked) or isSecret(extended) or isSecret(isRaid) then return nil end
    name, reset = str(name), num(reset)
    -- an extended lockout still binds you (the client's Raid Info shows "extended or locked" as running);
    -- a dungeon entry with the same name is not the raid's lockout
    if name and (locked == true or extended == true) and isRaid ~= false and reset and reset > 0 then
      local n2 = name:lower()
      for _, d in ipairs(P.DEST) do
        if d.raid then
          for _, x in ipairs(d.names) do
            if x:lower() == n2 then
              out[d.key] = { till = now + math.floor(reset), prog = num(prog) and math.floor(prog) or nil,
                total = num(total) and math.floor(total) or nil, id = num(id) and math.floor(id) or nil }
            end
          end
        end
      end
    end
  end
  return out
end

function P.ReadResist()
  local out = {}
  local f = global("UnitResistance")
  if not f then return out end
  for school in pairs(P.SCHOOLS) do
    -- the total (with buffs and gear); the base alone would be a smaller, wrong number
    local ok, _, total = pcall(f, "player", school)
    local v = ok and num(total) or nil
    if v and v >= 0 and v < 2000 then out[school] = math.floor(v) end
  end
  return out
end

-- Primary professions with their skill. GetProfessions and the skill-line list are combined: on 12.x the classic
-- professions live in C_SkillInfo even where GetProfessions answers with nothing.
function P.ReadProfs()
  local found = {}
  local get, info = global("GetProfessions"), global("GetProfessionInfo")
  if get and info then
    local ok, a, b = pcall(get)
    if ok then
      for _, idx in ipairs({ num(a) or false, num(b) or false }) do
        if idx then
          local name, _, rank = call(info, idx)
          name, rank = str(name), num(rank)
          if name and P.PROFS[name:lower()] then found[name] = rank or found[name] or false end
        end
      end
    end
  end
  local n = num(call(api("C_SkillInfo", "GetNumSkillLines") or global("GetNumSkillLines")))
  local lineInfo = api("C_SkillInfo", "GetSkillLineInfo") or global("GetSkillLineInfo")
  if n and lineInfo then
    for i = 1, math.min(n, 80) do
      local name, isHeader, _, rank = call(lineInfo, i)
      if type(name) == "table" and not isSecret(name) then
        local t = name
        name, isHeader, rank = t.name or t.skillName, t.isHeader, t.skillRank or t.skillLevel or t.rank
      end
      name, rank = str(name), num(rank)
      if name and not (bool(isHeader) == true or num(isHeader) == 1) and P.PROFS[name:lower()] then
        if rank or found[name] == nil then found[name] = rank or false end
      end
    end
  end
  local out = {}
  for name, rank in pairs(found) do out[#out + 1] = { name = name, rank = rank or nil } end
  table.sort(out, function(x, y) return x.name < y.name end)
  return out
end

-- The whole snapshot of this character. Never in combat (the last one is used there).
function P.Snapshot(now)
  if inCombat() then return session.snap end
  now = now or wallNow()
  local s = { at = now }
  local lvl = num(call(global("UnitLevel"), "player"))
  if lvl and lvl >= 1 and lvl <= 100 then s.level = math.floor(lvl) end
  local cname, class = call(global("UnitClass"), "player")
  s.className, s.class = str(cname), (str(class) and class:match("^%u+$")) and class or nil
  local spec = P.ReadSpec()
  s.spec, s.build = spec.spec, spec.build
  s.role = (me and me.role) or spec.role
  local gear = P.ReadGear()
  s.ilvl, s.ilvlItems, s.set, s.setUnknown, s.dur, s.broken = gear.ilvl, gear.ilvlItems, gear.set, gear.setUnknown, gear.dur, gear.broken
  s.free = P.FreeSlots()
  local bagScan = P.ScanBags()
  if bagScan then session.bags = bagScan; session.bagsAt = now; session.bagsStale = nil
  elseif session.bags then session.bagsStale = true end
  bagScan = bagScan or session.bags
  if bagScan then s.cons = bagScan.cons end
  s.access = P.ReadAccess(bagScan)
  s.saved = P.ReadSaved(now)
  if not s.saved then
    -- the list has not arrived yet this session: what was known at the last read still holds while it runs
    local old = db and session.key and db.chars[session.key]
    if old and old.saved then
      s.saved = {}
      for k, v in pairs(old.saved) do if v.till and v.till > now then s.saved[k] = v end end
      s.savedOld = old.savedOld
    end
  end
  s.resist = P.ReadResist()
  s.profs = P.ReadProfs()
  s.note = me and me.note
  session.snap = s
  session.dirty = false
  P.Store(s)
  return s
end

-- Keep a copy for the Characters view (other characters are shown as of their last login).
function P.Store(s)
  if not db or not session.key or not s then return end
  local old = db.chars[session.key]
  local c = {
    at = s.at, level = s.level, class = s.class, className = s.className, spec = s.spec, build = s.build, role = s.role,
    ilvl = s.ilvl, set = s.set and { name = s.set.name, n = s.set.n } or nil, dur = s.dur, broken = s.broken, free = s.free,
    cons = s.cons and P.CopyCounts(s.cons) or (old and old.cons), access = {}, resist = {}, profs = {},
  }
  for k, v in pairs(s.access or {}) do c.access[k] = v end
  if old and old.access then for k, v in pairs(old.access) do if c.access[k] == nil then c.access[k] = v end end end
  -- lockouts: a fresh or still-valid list ("known"); nothing read at all stays "not read"
  c.saved = {}
  for k, v in pairs(s.saved or {}) do c.saved[k] = { till = v.till, prog = v.prog, total = v.total, id = v.id } end
  c.savedOld = (s.saved == nil or s.savedOld) and true or nil
  c.savedRead = not c.savedOld or nil
  for k, v in pairs(s.resist or {}) do c.resist[k] = v end
  for _, p in ipairs(s.profs or {}) do c.profs[#c.profs + 1] = { name = p.name, rank = p.rank } end
  db.chars[session.key] = c
end

function P.CopyCounts(t)
  local out = {}
  for k, v in pairs(t or {}) do out[k] = v end
  return out
end

-- The card: checks for one destination -----------------------------------------------------------------------------------
-- Each check: { kind = "block" | "fix" | "ok" | "info", text = "..." }. Works on any snapshot (also another character's).
local function consText(cons, raidOnly)
  if not cons then return nil end
  local parts = {}
  local order = { { "flask", "flask" }, { "elixir", "elixir" }, { "juju", "juju" }, { "potion", "potion" },
    { "weapon", "oil or stone", "oils and stones" }, { "scroll", "scroll" } }
  if not raidOnly then order[#order + 1] = { "food", "food or drink", "food and drink" }; order[#order + 1] = { "bandage", "bandage" } end
  for _, o in ipairs(order) do
    local n = cons[o[1]]
    if n and n > 0 then parts[#parts + 1] = plural(n, o[2], o[3]) end
  end
  if #parts == 0 then return nil end
  return table.concat(parts, ", ")
end
P.ConsText = consText

function P.SavedText(sv, now)
  if not sv then return nil end
  local t = "saved"
  if sv.prog and sv.total and sv.total > 0 then t = t .. string.format(" %d/%d", sv.prog, sv.total) end
  if sv.id then t = t .. ", ID " .. sv.id end
  return t, (sv.till and (sv.till - now)) or nil
end

function P.Checks(s, d, now)
  now = now or wallNow()
  local out = {}
  local function add(kind, text) out[#out + 1] = { kind = kind, text = text } end
  if not s then add("info", "Nothing read yet."); return out end
  -- level
  if s.level then
    if d.level and s.level < d.level then add("block", string.format("Level %d: %s needs level %d.", s.level, d.name, d.level))
    elseif d.rec and s.level < d.rec then add("fix", string.format("Level %d: groups usually go at %d or higher.", s.level, d.rec))
    else add("ok", "Level " .. s.level .. ".") end
  else add("info", "Level unknown.") end
  -- access items
  for _, it in ipairs(d.items or {}) do
    local st = s.access and s.access[it.name:lower()]
    if st == "bags" then add("ok", it.name .. " in your bags (" .. it.what .. ").")
    elseif st == "worn" then add("ok", it.name .. " worn (" .. it.what .. ").")
    elseif st == "bank" then
      add(it.need == "each" and "block" or "fix", it.name .. " is in your bank: it has to be in your bags (" .. it.what .. ").")
    elseif st == "none" then
      if it.need == "each" then add("block", "No " .. it.name .. " in your bags or bank. Everyone needs their own.")
      elseif it.need == "one" then add("info", "No " .. it.name .. ": someone in the group needs one (" .. it.what .. ").")
      else add("info", "No " .. it.name .. " (optional: " .. it.what .. ").") end
    else add("info", it.name .. ": not read yet (open your bags once).") end
  end
  -- lockout
  if d.raid then
    local sv = s.saved and s.saved[d.key]
    if sv and sv.till and sv.till > now then
      local t, left = P.SavedText(sv, now)
      add("fix", string.format("Already %s (resets in %s): you can only join that lockout. Tell the leader.", t, P.Duration(left)))
    elseif s.saved and not s.savedOld then add("ok", "Not saved to " .. d.name .. ".")
    else add("info", "Lockouts not read yet (they arrive a moment after login).") end
  end
  -- repairs and bags
  if s.dur then
    if s.broken and s.broken > 0 then add("fix", plural(s.broken, "item is", "items are") .. " broken: repair first.")
    elseif s.dur < P.LOW_DURABILITY then add("fix", string.format("Lowest durability %d%%: repair first.", s.dur))
    else add("ok", string.format("Durability fine (lowest %d%%).", s.dur)) end
  end
  if s.free then
    if s.free < P.MIN_FREE then add("fix", plural(s.free, "free bag slot") .. ": no room for loot.")
    else add("ok", plural(s.free, "free bag slot") .. ".") end
  end
  -- consumables (raids)
  if d.raid then
    if s.cons then
      local t = consText(s.cons, true)
      if t then add("ok", "In your bags: " .. t .. ".")
      else add("fix", "No flask, elixir or potion found in your bags.") end
    else add("info", "Bags not read yet.") end
  end
  -- resistance the raid asks for
  if d.resist then
    local v = s.resist and s.resist[d.resist]
    if v then add("info", string.format("%s resistance %d.", (P.SCHOOLS[d.resist]:gsub("^%l", string.upper)), v)) end
  end
  -- who you are
  if s.ilvl then add("info", "Item level " .. s.ilvl .. (s.ilvlItems and (" (average of " .. plural(s.ilvlItems, "item") .. ")") or "") .. ".") end
  if s.set then add("info", string.format("%d pieces of %s.", s.set.n, s.set.name)) end
  if not s.role then add("info", "Role not set: /pitch role tank|heal|dps.") end
  return out
end

-- block > fix > ready
function P.Verdict(checks)
  local blocks, fixes = {}, {}
  for _, c in ipairs(checks) do
    if c.kind == "block" then blocks[#blocks + 1] = c.text elseif c.kind == "fix" then fixes[#fixes + 1] = c.text end
  end
  if #blocks > 0 then return "block", blocks end
  if #fixes > 0 then return "fix", fixes end
  return "ready", {}
end

-- The pitch line ------------------------------------------------------------------------------------------------------------
-- Built only from confirmed facts. Parts that would be unknown are left out; when the line is too long, the parts
-- least often asked for go first.
function P.Who(s)
  local words = {}
  local roleWord = s.role and P.ROLES[s.role]
  local body = {}
  if s.spec and s.className then body[#body + 1] = s.spec .. " " .. s.className
  elseif s.className then body[#body + 1] = s.className end
  if s.level then body[#body + 1] = tostring(s.level) end
  local who = table.concat(body, " ")
  if roleWord then words[#words + 1] = roleWord end
  if who ~= "" then words[#words + 1] = who end
  return table.concat(words, ", ")
end

function P.PartTexts(s, d, now, parts)
  parts = parts or (db and db.opts.parts) or P.DEFAULT_PARTS
  local out = {}
  local function put(key, text) if text and parts[key] then out[#out + 1] = { key = key, text = text } end end
  if s.build then put("build", s.build) end
  if s.ilvl then put("ilvl", "ilvl " .. s.ilvl) end
  if s.set then put("set", s.set.n .. "pc " .. s.set.name) end
  for _, it in ipairs(d.items or {}) do
    local st = s.access and s.access[it.name:lower()]
    if st == "bags" or st == "worn" then put("access", "have " .. it.name)
    elseif st == "bank" then put("access", it.name .. " in bank")
    elseif st == "none" and it.need == "each" then put("access", "no " .. it.name .. " yet") end
  end
  if d.raid then
    local sv = s.saved and s.saved[d.key]
    if sv and sv.till and sv.till > now then put("saved", (P.SavedText(sv, now)))
    elseif s.saved and not s.savedOld then put("saved", "not saved") end
    put("cons", consText(s.cons, true))
  end
  if d.resist and s.resist and s.resist[d.resist] then put("resist", P.SCHOOLS[d.resist] .. " res " .. s.resist[d.resist]) end
  if s.profs and #s.profs > 0 then
    local p = {}
    for _, x in ipairs(s.profs) do p[#p + 1] = x.name .. (x.rank and (" " .. x.rank) or "") end
    put("prof", table.concat(p, ", "))
  end
  return out
end

P.SEP = " - "
P.DROP_ORDER = { "prof", "resist", "set", "build", "cons", "ilvl", "saved", "access" }
function P.Line(s, d, now, limit)
  now = now or wallNow()
  limit = limit or P.MAX_LINE
  if not s or not d then return nil end
  local head = d.short .. ": " .. P.Who(s)
  local parts = P.PartTexts(s, d, now)
  local note = s.note
  local function build()
    local seg = { head }
    for _, p in ipairs(parts) do seg[#seg + 1] = p.text end
    if note then seg[#seg + 1] = note end
    -- never "|" between parts: in a chat message it starts an escape code and the message is refused
    return (table.concat(seg, P.SEP):gsub("|", "/"))
  end
  local line = build()
  for _, key in ipairs(P.DROP_ORDER) do
    if #line <= limit then break end
    for i = #parts, 1, -1 do if parts[i].key == key then table.remove(parts, i) end end
    line = build()
  end
  return P.Utf8Cut(line, limit)
end

-- Sending: never by the addon. The line goes into the chat box; you press Enter. --------------------------------------
function P.ChatLocked()
  return call(api("C_ChatInfo", "InChatMessagingLockdown")) == true
end

-- The chat box is open with something the player typed: OpenChat and SendTellWithMessage would replace it (and the
-- chat type), so the line is not put there.
-- Both the focused box and the box OpenChat writes into are checked: with IM-style chat that box keeps unsent text
-- without focus.
function P.ChatBusy()
  local boxes = { call(api("ChatFrameUtil", "GetActiveWindow") or global("ChatEdit_GetActiveWindow")),
    call(api("ChatFrameUtil", "ChooseBoxForSend") or global("ChatEdit_ChooseBoxForSend")) }
  for i = 1, 2 do
    local box = boxes[i]
    if type(box) == "table" and not isSecret(box) and type(box.GetText) == "function" then
      local ok, t = pcall(box.GetText, box)
      if ok and (isSecret(t) or (type(t) == "string" and t:find("%S") ~= nil)) then return true end
    end
  end
  return false
end

function P.OpenChat(text)
  local f = api("ChatFrameUtil", "OpenChat") or global("ChatFrame_OpenChat")
  if not f then return false end
  return (pcall(f, text))
end

-- Put a whisper to name into the chat box, ready to send.
function P.PrepareWhisper(name, line)
  name = P.CleanName(name)
  if not name or not line then return false end
  local f = api("ChatFrameUtil", "SendTellWithMessage") or global("ChatFrame_SendTellWithMessage")
  if f and pcall(f, name, line) then return true end
  local prefix = "/w " .. name .. " "
  return P.OpenChat(prefix .. P.Utf8Cut(line, P.MAX_LINE))
end

function P.TargetName()
  local isPlayer = call(global("UnitIsPlayer"), "target")
  if isSecret(isPlayer) or isPlayer ~= true then return nil end
  local self = call(global("UnitIsUnit"), "target", "player")
  if isSecret(self) or self == true then return nil end
  local n, r = call(global("UnitName"), "target")
  n, r = str(n), str(r)
  if not n then return nil end
  if r then return P.CleanName(n .. "-" .. r:gsub("%s", "")) end
  return P.CleanName(n)
end

function P.LastTellName()
  local f = api("ChatFrameUtil", "GetLastTellTarget") or global("ChatEdit_GetLastTellTarget")
  return P.CleanName(call(f))
end

-- What to do with the line: "chat" (chat box), "target", "reply" or a name.
function P.Offer(how, dest)
  if P.Paused() then say("paused - /pitch on to resume"); return false end
  local d = dest or P.CurrentDest()
  local s = P.Current()
  if not s then say("after combat."); return false end
  local line = P.Line(s, d, wallNow())
  local name
  if how == "target" then
    name = P.TargetName()
    if not name then say("target a player first (or use /pitch w <name>)."); return false end
  elseif how == "reply" then
    name = P.LastTellName()
    if not name then say("nobody has whispered you yet this session."); return false end
  elseif how ~= "chat" then
    name = P.CleanName(how)
    if not name then say("that is not a character name."); return false end
  end
  if P.ChatBusy() then
    say("your chat box already has text in it; send or clear it first. Here is the line:"); say(line); return false
  end
  local ok
  if name then ok = P.PrepareWhisper(name, line) else ok = P.OpenChat(line) end
  if not ok then say("the chat box could not be opened; here is the line:"); say(line); return false end
  if P.ChatLocked() then say("the game is blocking chat right now; the line is in your chat box, send it once chat opens again.") end
  return true
end

-- Current state -------------------------------------------------------------------------------------------------------------
function P.Current()
  if inCombat() then return session.snap end
  if session.dirty or not session.snap then return P.Snapshot() end
  return session.snap
end

function P.CurrentDest()
  local d = P.DestHere()
  if d then return d end
  return (me and me.dest and P.BY_KEY[me.dest]) or P.BY_KEY.ony
end

function P.SetDest(d)
  if not d or not me then return end
  me.dest = d.key
  P.Changed("dest")
end

-- Card text for chat or the window.
P.MARK = { block = "NO", fix = "FIX", ok = "ok", info = "--" }
function P.CardLines(s, d, now)
  now = now or wallNow()
  local checks = P.Checks(s, d, now)
  local v, why = P.Verdict(checks)
  local out = {}
  local head = d.name .. (d.size and (" (" .. d.size .. (d.raid and "-player raid)" or "-player dungeon)")) or "") .. ": "
  if v == "block" then head = head .. "not ready - " .. why[1]
  elseif v == "fix" then head = head .. "can go, " .. plural(#why, "thing") .. " to sort first"
  else head = head .. "ready" end
  out[1] = head
  for _, c in ipairs(checks) do out[#out + 1] = P.MARK[c.kind] .. "  " .. c.text end
  return out, checks, v
end

-- Characters ------------------------------------------------------------------------------------------------------------
function P.CharRows(dest, now)
  now = now or wallNow()
  local rows = {}
  for key, c in pairs(db and db.chars or {}) do
    local v, why = P.Verdict(P.Checks(c, dest, now))
    rows[#rows + 1] = { key = key, name = P.ShortName(key), level = c.level, class = c.class, className = c.className, spec = c.spec,
      ilvl = c.ilvl, at = c.at, verdict = v, why = why, me = key == session.key }
  end
  table.sort(rows, function(a, b)
    if (a.level or 0) ~= (b.level or 0) then return (a.level or 0) > (b.level or 0) end
    return a.name < b.name
  end)
  return rows
end

function P.CharLine(r, dest, now)
  local who = r.name .. (r.level and (" " .. r.level) or "") .. (r.className and (" " .. (r.spec and (r.spec .. " ") or "") .. r.className) or "")
  if r.ilvl then who = who .. ", ilvl " .. r.ilvl end
  local v
  if r.verdict == "block" then v = "not ready: " .. (r.why[1] or "?")
  elseif r.verdict == "fix" then v = "can go; " .. (r.why[1] or "")
  else v = "ready" end
  local age = (not r.me and r.at) and (" (as of " .. P.Duration(now - r.at) .. " ago)") or ""
  return who .. " - " .. dest.short .. ": " .. v .. age
end

-- Settings, saved variables -----------------------------------------------------------------------------------------------
local listeners = {}
function P.OnChange(fn) listeners[#listeners + 1] = fn end
function P.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

local function posInt(v, max) return type(v) == "number" and v == v and v >= 0 and v <= (max or 1e12) and math.floor(v) or nil end
local function goodTime(v) return type(v) == "number" and v == v and v > 0 and v < 4e9 and v or nil end
local function cleanStr(v, n) if type(v) == "string" and v ~= "" then return P.Utf8Cut(v:gsub("|", "/"), n or 80) end end

function P.CleanChar(v, now)
  if type(v) ~= "table" then return nil end
  local c = { at = goodTime(v.at), level = posInt(v.level, 100), class = type(v.class) == "string" and v.class:match("^%u+$") and v.class or nil,
    className = cleanStr(v.className, 30), spec = cleanStr(v.spec, 30), build = type(v.build) == "string" and v.build:match("^[%d/]+$") and #v.build <= 20 and v.build or nil,
    role = P.ROLES[v.role] and v.role or nil, ilvl = posInt(v.ilvl, 999), dur = posInt(v.dur, 100), broken = posInt(v.broken, 20),
    free = posInt(v.free, 500), access = {}, saved = {}, resist = {}, profs = {} }
  c.savedRead = v.savedRead == true or nil
  c.savedOld = not c.savedRead or nil
  if c.at == nil then return nil end
  if type(v.set) == "table" and posInt(v.set.n, 20) and cleanStr(v.set.name, 60) then c.set = { name = cleanStr(v.set.name, 60), n = posInt(v.set.n, 20) } end
  if type(v.cons) == "table" then
    c.cons = {}
    for k, x in pairs(v.cons) do if P.CONS_KINDS[k] and posInt(x, 100000) then c.cons[k] = posInt(x, 100000) end end
  end
  local known = {}
  for _, d in ipairs(P.DEST) do for _, it in ipairs(d.items or {}) do known[it.name:lower()] = true end end
  for k, x in pairs(type(v.access) == "table" and v.access or {}) do
    if known[k] and (x == "bags" or x == "worn" or x == "bank" or x == "none") then c.access[k] = x end
  end
  for k, x in pairs(type(v.saved) == "table" and v.saved or {}) do
    if P.BY_KEY[k] and P.BY_KEY[k].raid and type(x) == "table" and goodTime(x.till) and x.till > now then
      c.saved[k] = { till = x.till, prog = posInt(x.prog, 50), total = posInt(x.total, 50), id = posInt(x.id) }
    end
  end
  for k, x in pairs(type(v.resist) == "table" and v.resist or {}) do if P.SCHOOLS[k] and posInt(x, 2000) then c.resist[k] = posInt(x, 2000) end end
  for i, p in ipairs(type(v.profs) == "table" and v.profs or {}) do
    if i > 6 then break end
    if type(p) == "table" and cleanStr(p.name, 30) then c.profs[#c.profs + 1] = { name = cleanStr(p.name, 30), rank = posInt(p.rank, 1000) } end
  end
  return c
end

function P.Init()
  PitchwiseDB = type(PitchwiseDB) == "table" and PitchwiseDB or {}
  db = PitchwiseDB
  local o = type(db.opts) == "table" and db.opts or {}
  db.opts = { parts = {} }
  local parts = type(o.parts) == "table" and o.parts or {}
  for k, v in pairs(P.DEFAULT_PARTS) do
    if type(parts[k]) == "boolean" then db.opts.parts[k] = parts[k] else db.opts.parts[k] = v end
  end
  local ids = type(db.ids) == "table" and db.ids or {}
  db.ids = {}
  local n = 0
  for k, v in pairs(ids) do
    if n >= P.MAX_IDS then break end
    if type(k) == "string" and #k <= 60 and posInt(v) and v > 0 then db.ids[k] = math.floor(v); n = n + 1 end
  end
  local chars = type(db.chars) == "table" and db.chars or {}
  db.chars = {}
  local now = wallNow()
  local order = {}
  for k, v in pairs(chars) do
    if type(k) == "string" and #k <= 100 and k:find("-", 1, true) and type(v) == "table" then order[#order + 1] = k end
  end
  local function seen(k) return goodTime(chars[k].at) or 0 end
  table.sort(order, function(a, b) if seen(a) ~= seen(b) then return seen(a) > seen(b) end return a < b end)
  n = 0
  for _, k in ipairs(order) do
    if n >= P.MAX_CHARS then break end
    local c = P.CleanChar(chars[k], now)
    if c then db.chars[k] = c; n = n + 1 end
  end
  for k in pairs(db) do if k ~= "opts" and k ~= "ids" and k ~= "chars" then db[k] = nil end end
  PitchwiseCharDB = type(PitchwiseCharDB) == "table" and PitchwiseCharDB or {}
  me = PitchwiseCharDB
  local role, note, dest, paused = me.role, me.note, me.dest, me.paused
  for k in pairs(me) do me[k] = nil end
  me.paused = paused == true or nil
  me.role = P.ROLES[role] and role or nil
  me.note = P.CleanText(note, P.MAX_NOTE)
  me.dest = (type(dest) == "string" and P.BY_KEY[dest]) and dest or nil
  P.db, P.me = db, me
end

function P.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if P.HideAll then P.HideAll() end
    say("paused on this character: no window or card until /pitch on.")
  else
    say("on.")
  end
  P.Changed("paused")
end

function P.OnCombat(on)
  session.combat = on
  if not on then P.Changed("combat") end
end

-- Something the card shows may have changed: read again when it is next needed; redraw only an open window.
function P.MarkDirty()
  session.dirty = true
  -- one read per short window however many events arrive (item info can come in bursts)
  if P.IsShown and P.IsShown() and not inCombat() and not session.pending then
    session.pending = true
    session.token = session.token + 1
    local token = session.token
    after(P.RENDER_DELAY, function()
      if token ~= session.token then return end
      session.pending = nil
      if not P.IsShown() or inCombat() then return end
      P.Snapshot()
      P.Changed("data")
    end)
  end
end

-- Sample ------------------------------------------------------------------------------------------------------------------
function P.SampleSnapshot(now)
  now = now or wallNow()
  return { at = now, level = 60, class = "PRIEST", className = "Priest", spec = "Holy", build = "11/40/0", role = "heal",
    ilvl = 58, set = { name = "Vestments of the Devout", n = 5 }, dur = 84, broken = 0, free = 9,
    cons = { flask = 1, elixir = 6, potion = 10 }, access = { ["drakefire amulet"] = "bank", ["seal of ascension"] = "bags" },
    saved = { barrow = { till = now + 2 * 86400, prog = 3, total = 8, id = 41234 } }, resist = { [2] = 85 }, profs = {},
    note = "Discord ok" }
end

-- Slash -------------------------------------------------------------------------------------------------------------------
P.HELP = {
  "/pitch - the window: your readiness card and pitch line per raid or dungeon",
  "/pitch <ony|barrow|hyjal|ubrs|scholo|strat|dm|brd|lbrs> - the card in chat (and remembers the choice)",
  "/pitch line [place] - put the pitch line in your chat box (you press Enter)",
  "/pitch w <name> [place] | /pitch t [place] (your target) | /pitch r [place] (your last whisper) - a whisper, ready to send",
  "/pitch role tank|heal|dps|auto   /pitch note <text>|clear - a short note at the end of the line",
  "/pitch part <build|ilvl|set|access|saved|cons|resist|prof> on|off   /pitch parts",
  "/pitch alts [place] - every character you have logged in   /pitch forget <character>",
  "/pitch status   /pitch test - a sample   /pitch off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

local function splitDest(arg)
  -- "w Name ony" / "line hyjal": the last word may be a destination
  local a = trim(arg or "")
  local d = P.FindDest(a)
  if d then return "", d end
  local first, last = a:match("^(.-)%s+(%S+)$")
  if last then
    d = P.FindDest(last)
    if d then return first, d end
  end
  return a, nil
end

function P.ChatCard(d)
  local s = P.Current()
  if not s then say("after combat."); return end
  local lines, checks = P.CardLines(s, d, wallNow())
  say(lines[1])
  for _, c in ipairs(checks) do
    if c.kind ~= "ok" then say("  " .. P.MARK[c.kind] .. "  " .. c.text) end
  end
  say("Line: " .. P.Line(s, d, wallNow()))
end

function P.Slash(input)
  if not me or not db then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then P.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then P.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(P.HELP) do say(l) end
  elseif cmd == "status" then say(P.StatusLine())
  elseif P.Paused() then say("paused - /pitch on to resume")
  elseif cmd == "" or cmd == "show" then
    if P.Toggle then P.Toggle() else P.ChatCard(P.CurrentDest()) end
  elseif P.FindDest(raw) then
    local d = P.FindDest(raw)
    P.SetDest(d)
    P.ChatCard(d)
  elseif cmd == "line" or cmd == "chat" then
    local _, d = splitDest(arg)
    P.Offer("chat", d)
  elseif cmd == "w" or cmd == "whisper" or cmd == "tell" then
    local name, d = splitDest(arg)
    -- a lone word is the name, even if it happens to be a place ("/pitch w Ony" whispers a player called Ony)
    if name == "" and trim(arg) ~= "" then name, d = trim(arg), nil end
    if name == "" then say("usage: /pitch w <name> [place]"); return end
    P.Offer(name, d)
  elseif cmd == "t" or cmd == "target" then
    local _, d = splitDest(arg)
    P.Offer("target", d)
  elseif cmd == "r" or cmd == "reply" then
    local _, d = splitDest(arg)
    P.Offer("reply", d)
  elseif cmd == "role" then
    if larg == "auto" or larg == "clear" then me.role = nil; say("role: from your specialization where the game says, otherwise left out.")
    elseif larg == "healer" or larg == "heals" or larg == "healing" then me.role = "heal"; say("role: Healer.")
    elseif P.ROLES[larg] then me.role = larg; say("role: " .. P.ROLES[larg] .. ".")
    else say("usage: /pitch role tank|heal|dps|auto"); return end
    session.dirty = true
    P.Changed("data")
  elseif cmd == "note" then
    if larg == "" then say(me.note and ("note: " .. me.note) or "no note. /pitch note <text> adds one."); return end
    if larg == "clear" or larg == "off" then me.note = nil; say("note cleared.")
    else
      me.note = P.CleanText(arg, P.MAX_NOTE)
      say(me.note and ("note: " .. me.note) or "that note is empty.")
    end
    session.dirty = true
    P.Changed("data")
  elseif cmd == "part" then
    local key, val = larg:match("^(%S+)%s*(%S*)$")
    if not key or P.DEFAULT_PARTS[key] == nil then say("usage: /pitch part <" .. table.concat(P.PARTS, "|") .. "> on|off"); return end
    db.opts.parts[key] = onOff(val, db.opts.parts[key])
    say(key .. " (" .. P.PART_HELP[key] .. ") " .. (db.opts.parts[key] and "shown" or "left out") .. " in the line.")
    P.Changed("data")
  elseif cmd == "parts" then
    local on, off = {}, {}
    for _, k in ipairs(P.PARTS) do if db.opts.parts[k] then on[#on + 1] = k else off[#off + 1] = k end end
    say("in the line: " .. (#on > 0 and table.concat(on, ", ") or "nothing") .. "; left out: " .. (#off > 0 and table.concat(off, ", ") or "nothing") .. ".")
  elseif cmd == "alts" or cmd == "chars" then
    local d = P.FindDest(arg) or P.CurrentDest()
    if not inCombat() then P.Snapshot() end
    local rows = P.CharRows(d, wallNow())
    if #rows == 0 then say("no character seen yet.") end
    for _, r in ipairs(rows) do say(P.CharLine(r, d, wallNow())) end
  elseif cmd == "forget" then
    if arg == "" then say("usage: /pitch forget <character>"); return end
    local target
    for key in pairs(db.chars) do if key:lower() == larg or P.ShortName(key):lower() == larg then target = key end end
    if not target then say("no character called " .. arg .. ".")
    elseif target == session.key then say("that is the character you are playing.")
    else db.chars[target] = nil; say(target .. " forgotten."); P.Changed("data") end
  elseif cmd == "test" then
    local d = P.BY_KEY.ony
    local s = P.SampleSnapshot()
    say("sample (nothing is stored):")
    local lines, checks = P.CardLines(s, d, wallNow())
    say(lines[1])
    for _, c in ipairs(checks) do if c.kind ~= "ok" then say("  " .. P.MARK[c.kind] .. "  " .. c.text) end end
    say("Line: " .. P.Line(s, d, wallNow()))
  else
    for _, l in ipairs(P.HELP) do say(l) end
  end
end

function P.StatusLine()
  local n = 0
  for _ in pairs(db.chars) do n = n + 1 end
  local on = {}
  for _, k in ipairs(P.PARTS) do if db.opts.parts[k] then on[#on + 1] = k end end
  return table.concat({
    P.Paused() and "paused on this character" or "on",
    "place: " .. P.CurrentDest().name,
    "role: " .. ((me.role and P.ROLES[me.role]) or "from the game or left out"),
    "note: " .. (me.note or "none"),
    "line parts: " .. table.concat(on, ", "),
    plural(n, "character") .. " remembered",
    "lockouts " .. (session.instKnown and "read" or "not read yet"),
  }, "; ") .. "."
end

-- "/pitch" only if no other addon uses it; "/pitchwise" always.
function P.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "PITCHWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function P.RegisterSlash(claim)
  SLASH_PITCHWISE1 = "/pitchwise"
  if claim and SLASH_PITCHWISE2 == nil and not P.SlashTaken("/pitch") then SLASH_PITCHWISE2 = "/pitch" end
  SlashCmdList.PITCHWISE = P.Slash
end

-- Event frame -------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
P.eventFrame = f
P.DIRTY_EVENTS = { BAG_UPDATE_DELAYED = true, PLAYER_EQUIPMENT_CHANGED = true, UPDATE_INVENTORY_DURABILITY = true,
  PLAYER_LEVEL_UP = true, CHARACTER_POINTS_CHANGED = true, PLAYER_TALENT_UPDATE = true, ACTIVE_TALENT_GROUP_CHANGED = true,
  PLAYER_SPECIALIZATION_CHANGED = true, TRAIT_CONFIG_UPDATED = true, SKILL_LINES_CHANGED = true, GET_ITEM_INFO_RECEIVED = true,
  UNIT_RESISTANCES = true }
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "UPDATE_INSTANCE_INFO", "PLAYER_LOGOUT", "PLAYER_TARGET_CHANGED", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED",
  "UPDATE_INVENTORY_DURABILITY", "PLAYER_LEVEL_UP", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE",
  "ACTIVE_TALENT_GROUP_CHANGED", "PLAYER_SPECIALIZATION_CHANGED", "TRAIT_CONFIG_UPDATED", "SKILL_LINES_CHANGED",
  "GET_ITEM_INFO_RECEIVED", "UNIT_RESISTANCES" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function P.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Pitchwise" then return end
    P.Init()
    P.RegisterSlash()
    if P.InitUI then P.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then P.OnCombat(true); return end
  if event == "PLAYER_REGEN_ENABLED" then P.OnCombat(false); if session.dirty then P.MarkDirty() end; return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and InCombatLockdown()) and true or false
    session.key = P.CharKey()
    P.RegisterSlash(true)
    -- ask the server for the lockout list (silent; the answer is UPDATE_INSTANCE_INFO)
    call(global("RequestRaidInfo"))
    return
  end
  if event == "PLAYER_ENTERING_WORLD" then session.dirty = true; return end
  if event == "UPDATE_INSTANCE_INFO" then
    session.instKnown = true
    P.MarkDirty()
    return
  end
  if event == "PLAYER_LOGOUT" then
    -- keep this character's card for the Characters view
    if not inCombat() and session.key then pcall(P.Snapshot) end
    return
  end
  if event == "PLAYER_TARGET_CHANGED" then P.Changed("target"); return end
  if event == "UNIT_RESISTANCES" then
    local unit = ...
    if isSecret(unit) or unit ~= "player" then return end
  end
  if P.DIRTY_EVENTS[event] then P.MarkDirty() end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(P.OnEvent, ...)
  if not ok and P.debug then say("error: " .. tostring(err)) end
end)
