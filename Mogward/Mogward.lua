-- Mogward: keeps the looks you have not really collected.
-- WoW: Forever players report appearances that the game announced but never saved: quest and loot items picked up before
-- the weapon skill was trained, sets whose pieces vanish when unequipped, and items vendored or deleted because the
-- collection said nothing. Mogward asks the game itself, item by item:
-- * a tooltip line: collected, known from another item, new, "not saved until you learn Two-Handed Swords", alt only;
-- * a note when you loot such an item, and again when a skill you trained makes the kept items collectable;
-- * a check a few seconds after every "added to your appearance collection" message, and a record when a look leaves
--   the collection (with a later audit of the looks it saw collected);
-- * a Buy back card after you sell an item whose look you lack, a warning beside the delete box, a note when you trade
--   or mail one away, and "Wear to collect" / "Put back" buttons for the kept items.
-- Out-of-combat APIs only: nothing is sold, deleted, bought or equipped unless you click.
Mogward = {}
local M = Mogward
M.VERSION = "0.1.2"
M.MAX_LOG = 300
M.MAX_KNOWN = 3000
M.AUDIT_MAX = 400
M.MAX_BAG_SLOTS = 300
M.MAX_BANK = 150
M.CONFIRM_WINDOW = 5      -- seconds a first click on "Wear to collect" (binds the item) stays armed
M.CLAIM_DELAYS = { 2, 8, 30 }   -- seconds after the game's "added to your collection" message
M.SALE_DELAY = 1.5        -- a sold item's look is checked again after this (some clients learn it on sale)
M.REMOVE_CONFIRM = 5      -- a look that "left" the collection is checked again after this (a reload can flicker)
M.WEAR_CHECK = 4          -- seconds after wearing before "not saved" is recorded
M.WEAR_EXPIRE = 900       -- a "Put back" offer is forgotten after this many seconds
M.QUIET_AFTER_LOGIN = 30  -- removal events in the first seconds after login are recorded, not announced
M.BUYBACK_WAIT = 3        -- after a buyback, the next one waits this long for the merchant's list update

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
M.isSecret, M.str, M.num, M.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
M.call = call

local db, me
local session = { combat = false, merchant = false, buyback = {}, sold = {}, seq = 0, claims = {}, cache = {},
  noted = {}, pendingNew = {}, kept = {}, tradeNoted = {}, mailNoted = {}, pendingSay = {}, removedBatch = {}, removing = {},
  claimsOk = 0, loginAt = 0, deleting = nil, wearing = nil, armed = nil, bagSnap = nil, mail = false }
M.session = session

local function now() return (time and time()) or 0 end
local function clockNow() return (GetTime and num(GetTime())) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffb080e0Mogward:|r " .. msg) end end
M.say = say
function M.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
M.InCombat = inCombat
local function after(sec, fn)
  if not (C_Timer and C_Timer.After) then return end
  C_Timer.After(sec, function()
    local ok, err = pcall(fn)
    if not ok and M.debug then say("error: " .. tostring(err)) end
  end)
end
M.after = after
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
M.plural = plural
local function render() if M.Render then pcall(M.Render) end end
local function stamp(t) return (date and t and date("%Y-%m-%d %H:%M", t)) or "" end
M.stamp = stamp

-- A line now, or after the fight (at most a few are kept), never while paused.
function M.Tell(msg)
  if M.Paused() then return end
  if inCombat() then
    if #session.pendingSay < 5 then session.pendingSay[#session.pendingSay + 1] = msg end
    return
  end
  say(msg)
end

-- Item data ----------------------------------------------------------------------------------------------------------------
-- Equip slots that carry a look, and the inventory slot "Wear to collect" uses.
M.SLOTS = { INVTYPE_HEAD = 1, INVTYPE_SHOULDER = 3, INVTYPE_BODY = 4, INVTYPE_CHEST = 5, INVTYPE_ROBE = 5,
  INVTYPE_WAIST = 6, INVTYPE_LEGS = 7, INVTYPE_FEET = 8, INVTYPE_WRIST = 9, INVTYPE_HAND = 10, INVTYPE_CLOAK = 15,
  INVTYPE_WEAPON = 16, INVTYPE_2HWEAPON = 16, INVTYPE_WEAPONMAINHAND = 16, INVTYPE_WEAPONOFFHAND = 17,
  INVTYPE_SHIELD = 17, INVTYPE_HOLDABLE = 17, INVTYPE_RANGED = 18, INVTYPE_RANGEDRIGHT = 18, INVTYPE_THROWN = 18,
  INVTYPE_TABARD = 19 }

-- Proficiency spells (the same IDs on classic and 12.x clients). Weapon subclass -> spell, armor subclass -> spell.
M.WEAPON, M.ARMOR = 2, 4
M.WEAPON_SKILL = { [0] = 196, [1] = 197, [2] = 264, [3] = 266, [4] = 198, [5] = 199, [6] = 200, [7] = 201, [8] = 202,
  [10] = 227, [13] = 15590, [15] = 1180, [16] = 2567, [18] = 5011, [19] = 5009 }
M.ARMOR_SKILL = { [1] = 9078, [2] = 9077, [3] = 8737, [4] = 750, [6] = 9116 }
M.WEAPON_NAMES = { [0] = "One-Handed Axes", [1] = "Two-Handed Axes", [2] = "Bows", [3] = "Guns", [4] = "One-Handed Maces",
  [5] = "Two-Handed Maces", [6] = "Polearms", [7] = "One-Handed Swords", [8] = "Two-Handed Swords", [10] = "Staves",
  [13] = "Fist Weapons", [15] = "Daggers", [16] = "Thrown", [18] = "Crossbows", [19] = "Wands" }
M.ARMOR_NAMES = { [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate", [6] = "Shields" }

-- What each class can learn (classic rules, as Forever uses them). bestAt: { level, armor } for mail/plate at 40.
local function set(list) local s = {} for _, v in ipairs(list) do s[v] = true end return s end
M.CLASSES = {
  WARRIOR = { armor = set({ 1, 2, 3, 4, 6 }), bestAt = { 40, 4 }, weapons = set({ 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }) },
  PALADIN = { armor = set({ 1, 2, 3, 4, 6 }), bestAt = { 40, 4 }, weapons = set({ 0, 1, 4, 5, 6, 7, 8 }) },
  HUNTER = { armor = set({ 1, 2, 3 }), bestAt = { 40, 3 }, weapons = set({ 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }) },
  ROGUE = { armor = set({ 1, 2 }), weapons = set({ 2, 3, 4, 7, 13, 15, 16, 18 }) },
  PRIEST = { armor = set({ 1 }), weapons = set({ 4, 10, 15, 19 }) },
  SHAMAN = { armor = set({ 1, 2, 3, 6 }), bestAt = { 40, 3 }, weapons = set({ 0, 1, 4, 5, 10, 13, 15 }) },
  MAGE = { armor = set({ 1 }), weapons = set({ 7, 10, 15, 19 }) },
  WARLOCK = { armor = set({ 1 }), weapons = set({ 7, 10, 15, 19 }) },
  DRUID = { armor = set({ 1, 2 }), weapons = set({ 4, 5, 10, 13, 15 }) },
}

function M.ItemID(item)
  if type(item) == "number" then return num(item) end
  local s = str(item)
  if not s then return nil end
  return tonumber(s:match("item:(%d+)")) or tonumber(s:match("^%d+$"))
end

-- "[Name]" from a link (plain text, for reports).
function M.Plain(link)
  local s = str(link)
  if not s then return "?" end
  local n = s:match("%[(.-)%]")
  if n then return "[" .. n .. "]" end
  local id = M.ItemID(s)
  return id and ("item " .. id) or s
end

local function getInfo(item) return call((C_Item and C_Item.GetItemInfo) or rawget(_G, "GetItemInfo"), item) end
local function getInstant(item) return call((C_Item and C_Item.GetItemInfoInstant) or rawget(_G, "GetItemInfoInstant"), item) end

function M.Cached(id)
  if not id then return false end
  if C_Item and C_Item.IsItemDataCachedByID then
    local r = bool(call(C_Item.IsItemDataCachedByID, id))
    if r ~= nil then return r end
  end
  return getInfo(id) ~= nil
end
function M.RequestLoad(id) if id and C_Item and C_Item.RequestLoadItemDataByID then call(C_Item.RequestLoadItemDataByID, id) end end

function M.ClassToken() local _, c = call(UnitClass, "player"); return str(c) end
function M.Level() return num(call(UnitLevel, "player")) or 0 end

-- true / false / nil (no API answered).
function M.SpellKnown(id)
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local r = bool(call(C_SpellBook.IsSpellKnown, id))
    if r ~= nil then return r end
  end
  for _, f in ipairs({ rawget(_G, "IsPlayerSpell"), rawget(_G, "IsSpellKnown") }) do
    local r = call(f, id)
    if r ~= nil and not isSecret(r) then return r == true or r == 1 end
  end
  return nil
end

function M.SkillName(classID, sub)
  local f = (C_Item and C_Item.GetItemSubClassInfo) or rawget(_G, "GetItemSubClassInfo")
  local n = str(call(f, classID, sub))
  if n then return n end
  return (classID == M.WEAPON and M.WEAPON_NAMES[sub]) or (classID == M.ARMOR and M.ARMOR_NAMES[sub]) or "this skill"
end

-- Collection state of one source: sourceCollected, lookCollected (each true / false / nil = no answer).
function M.Collected(sourceID, link)
  local T = C_TransmogCollection
  if not T or not sourceID then return nil, nil end
  local src, look
  local info = call(T.GetAppearanceInfoBySource, sourceID)
  if type(info) == "table" then src, look = bool(info.sourceIsCollected), bool(info.appearanceIsCollected) end
  if src == nil then
    local si = call(T.GetSourceInfo, sourceID)
    if type(si) == "table" then src = bool(si.isCollected) end
  end
  if src == nil and link then src = bool(call(T.PlayerHasTransmogByItemInfo, link)) end
  return src, look
end

-- Why can't this character collect it? "skill", "level", "class" or nil (no reason we can see). Fills v.skill etc.
function M.Reason(v)
  local c = M.CLASSES[M.ClassToken() or ""]
  local sub = v.subclassID
  if v.classID == M.WEAPON then
    local spell = sub and M.WEAPON_SKILL[sub]
    if not spell then return nil end
    v.skill, v.trainer = M.SkillName(M.WEAPON, sub), "Weapon Master"
    if c and not c.weapons[sub] then return "class" end
    if M.SpellKnown(spell) == false then return "skill" end
  elseif v.classID == M.ARMOR then
    local spell = sub and M.ARMOR_SKILL[sub]
    if not spell or v.equipLoc == "INVTYPE_CLOAK" then return nil end
    v.skill = M.SkillName(M.ARMOR, sub)
    if c and not c.armor[sub] then return "class" end
    if M.SpellKnown(spell) == false then
      if c and c.bestAt and c.bestAt[2] == sub and M.Level() < c.bestAt[1] then v.levelAt = c.bestAt[1]; return "level" end
      v.trainer = "class trainer"
      return "skill"
    end
  end
  return nil
end

-- One item's verdict: { kind, id, link, name, quality, bind, sourceID, ... }. Kinds:
-- have (this item's look is collected), look (known from another item), new (collect it by wearing it),
-- skill / level (not saved until a skill or level), alt (your class can't, another can), blocked (the game says no,
-- reason unknown), nobody, loading (data not here yet: never a negative answer), none (no look: rings, bags...).
function M.Evaluate(item)
  local id = M.ItemID(item)
  if not id then return { kind = "none" } end
  local v = { kind = "loading", id = id, link = str(item) and str(item):find("|H", 1, true) and str(item) or nil }
  local _, _, _, eq, _, classID, sub = getInstant(item)
  local name, link, quality, _, _, _, _, _, eq2, _, _, c2, s2, bind = getInfo(item)
  v.name, v.quality, v.bind = str(name), num(quality), num(bind)
  v.link = v.link or str(link)
  v.equipLoc = str(eq) or str(eq2)
  v.classID, v.subclassID = num(classID) or num(c2), num(sub) or num(s2)
  if eq ~= nil and not isSecret(eq) and not M.SLOTS[eq] then v.kind = "none"; return v end
  local T = C_TransmogCollection
  if not (T and T.GetItemInfo) then v.kind = "none"; return v end
  local appearanceID, sourceID = call(T.GetItemInfo, v.link or id)
  v.appearanceID, v.sourceID = num(appearanceID), num(sourceID)
  if not v.sourceID then
    if not M.Cached(id) then M.RequestLoad(id); return v end
    v.kind = "none"
    return v
  end
  local src, look = M.Collected(v.sourceID, v.link)
  if src == true then v.kind = "have"; M.Remember(v.sourceID, id); return v end
  if look == true then v.kind = "look"; return v end
  if src == nil then M.RequestLoad(id); return v end
  local hasData, can = call(T.PlayerCanCollectSource, v.sourceID)
  hasData, can = bool(hasData), bool(can)
  if hasData == false then M.RequestLoad(id); return v end
  if can == true then v.kind = "new"; return v end
  local reason = M.Reason(v)
  if reason == "skill" or reason == "level" then v.kind = reason; return v end
  if can == nil and reason == nil then v.kind = "new"; v.guess = true; return v end
  local si = call(T.GetSourceInfo, v.sourceID)
  if type(si) == "table" then v.useError = str(si.useError) end
  local aData, aCan = call(T.AccountCanCollectSource, v.sourceID)
  aData, aCan = bool(aData), bool(aCan)
  if aCan == false and aData ~= false then v.kind = "nobody"; return v end
  v.kind = (reason == "class") and "alt" or "blocked"
  v.alt = aCan == true
  return v
end

-- Cached per link until the collection, your skills or your level change. Loading answers are never cached.
function M.Judge(item, fresh)
  local key = str(item) or (num(item) and tostring(item))
  if not key then return { kind = "none" } end
  if not fresh and session.cache[key] then return session.cache[key] end
  local v = M.Evaluate(item)
  if v.kind ~= "loading" then session.cache[key] = v end
  return v
end
function M.Forget() session.cache = {} end

M.GUARD = { new = true, skill = true, level = true, alt = true, blocked = true }
M.KEEP = { skill = true, level = true }   -- the looks that are lost silently

-- Should Mogward stand between you and losing this item?
function M.Guarded(v)
  if not v or not M.GUARD[v.kind] then return false end
  return v.quality == nil or v.quality >= (db and db.opts.quality or 0)
end

function M.VerdictText(v)
  local k = v and v.kind
  if k == "have" then return "Look collected", 0.3, 0.8, 0.3
  elseif k == "look" then return "Look known (from another item)", 0.3, 0.8, 0.3
  elseif k == "new" then return "New look: wear it once to collect it", 1, 0.82, 0
  elseif k == "skill" then
    return "New look, not saved until you learn " .. (v.skill or "the skill") .. (v.trainer and (" (" .. v.trainer .. ")") or "")
      .. ": keep it", 1, 0.5, 0.15
  elseif k == "level" then
    return "New look, collectable at level " .. (v.levelAt or 40) .. " (" .. (v.skill or "armor") .. "): keep it", 1, 0.5, 0.15
  elseif k == "alt" then
    return "Your class can't collect this look" .. (v.alt and ": another character can" or ""), 0.45, 0.7, 1
  elseif k == "blocked" then
    return "New look, but this character can't collect it" .. (v.useError and (" (" .. v.useError .. ")") or ""), 1, 0.5, 0.15
  elseif k == "nobody" then return "No character can collect this look", 0.6, 0.6, 0.6
  elseif k == "loading" then return "Look: checking...", 0.6, 0.6, 0.6 end
  return nil
end

-- Looks seen collected (account-wide), for the audit.
function M.Remember(sourceID, itemID)
  if not db or not sourceID then return end
  local k = db.known[sourceID]
  if k then
    if k.lost then k.lost = nil end
    return
  end
  db.known[sourceID] = { i = itemID, t = now() }
  db.knownN = (db.knownN or 0) + 1
  if db.knownN > M.MAX_KNOWN then M.PruneKnown() end
end

function M.PruneKnown()
  local list = {}
  for sid, k in pairs(db.known) do list[#list + 1] = { sid = sid, t = type(k) == "table" and num(k.t) or 0 } end
  table.sort(list, function(a, b) return a.t > b.t end)
  local keep = math.floor(M.MAX_KNOWN * 0.9)
  for i = keep + 1, #list do db.known[list[i].sid] = nil end
  db.knownN = math.min(#list, keep)
end

-- Record ---------------------------------------------------------------------------------------------------------------------
function M.LogAdd(e)
  e.t = e.t or now()
  e.who = e.who or M.Me()
  table.insert(db.log, 1, e)
  while #db.log > M.MAX_LOG do table.remove(db.log) end
  render()
  return e
end

function M.Me() return str(call(UnitName, "player")) or "?" end

-- Bags -----------------------------------------------------------------------------------------------------------------------
function M.BagIDs()
  local last = num(_G.NUM_BAG_SLOTS) or 4
  local out = {}
  for b = 0, last + 1 do out[#out + 1] = b end   -- +1: the reagent bag on 12.x clients (empty elsewhere)
  return out
end
function M.BankIDs()
  local first = (num(_G.NUM_BAG_SLOTS) or 4) + 1
  local out = { num(_G.BANK_CONTAINER) or -1 }
  for b = first, first + 12 do out[#out + 1] = b end
  return out
end

local function numSlots(bag) return num(call((C_Container and C_Container.GetContainerNumSlots) or rawget(_G, "GetContainerNumSlots"), bag)) or 0 end
local function slotLink(bag, slot) return str(call((C_Container and C_Container.GetContainerItemLink) or rawget(_G, "GetContainerItemLink"), bag, slot)) end
local function slotInfo(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local t = call(C_Container.GetContainerItemInfo, bag, slot)
    if type(t) == "table" then return num(t.stackCount) or 1, bool(t.isBound), bool(t.isLocked) == true end
  end
  local _, count, locked = call(rawget(_G, "GetContainerItemInfo"), bag, slot)
  return num(count) or 1, nil, not isSecret(locked) and (locked == true or locked == 1)
end
M.SlotLink = slotLink

function M.ScanBags(ids)
  local list, n = {}, 0
  for _, bag in ipairs(ids or M.BagIDs()) do
    for slot = 1, math.min(numSlots(bag), 98) do
      n = n + 1
      if n > M.MAX_BAG_SLOTS then return list end
      local link = slotLink(bag, slot)
      if link then
        local count, bound = slotInfo(bag, slot)
        list[#list + 1] = { bag = bag, slot = slot, link = link, count = count, bound = bound }
      end
    end
  end
  return list
end

function M.FreeSlots()
  local free = 0
  for _, bag in ipairs(M.BagIDs()) do
    local f, fam = call((C_Container and C_Container.GetContainerNumFreeSlots) or rawget(_G, "GetContainerNumFreeSlots"), bag)
    f, fam = num(f), num(fam)
    -- quivers, ammo pouches and soul bags (family ~= 0) can't take a weapon or an off-hand
    if f and bag <= (num(_G.NUM_BAG_SLOTS) or 4) and (fam == nil or fam == 0) then free = free + f end
  end
  return free
end

local ORDER = { new = 1, skill = 2, level = 2, alt = 3, blocked = 3 }
-- The looks to keep: bags (live) and the bank (as last seen). Each entry has a key of its own.
function M.KeepList()
  local out = {}
  for _, e in ipairs(M.ScanBags()) do
    local v = M.Judge(e.link)
    if M.Guarded(v) then
      e.v, e.where, e.key = v, "bags", e.link .. "@" .. e.bag .. ":" .. e.slot
      out[#out + 1] = e
    end
  end
  for i, b in ipairs(me.bank or {}) do
    local v = M.Judge(b.link)
    if M.Guarded(v) then out[#out + 1] = { link = b.link, v = v, where = "bank", key = b.link .. "@bank" .. i } end
  end
  table.sort(out, function(a, b)
    local oa, ob = ORDER[a.v.kind] or 9, ORDER[b.v.kind] or 9
    if oa ~= ob then return oa < ob end
    if a.where ~= b.where then return a.where == "bags" end
    return M.Plain(a.link) < M.Plain(b.link)
  end)
  return out
end

-- Every bag change (out of combat): quiet baseline first, then one note per newly arrived item whose look is lost
-- silently (needs a skill or a level), and one line when a kept item became collectable.
function M.OnBags()
  if not me then return end
  if inCombat() then session.dirtyBags = true; return end
  session.dirtyBags = nil
  local list = M.ScanBags()
  local map = {}
  for _, e in ipairs(list) do map[e.link] = (map[e.link] or 0) + (e.count or 1) end
  local old = session.bagSnap
  session.bagSnap = map
  M.CheckKept(list)
  render()   -- an open "Looks to keep" list must not show (and act on) items that moved or left
  if not old then return end
  for link, c in pairs(map) do
    if c > (old[link] or 0) then M.NoteNew(link) end
  end
end

function M.NoteNew(link, tries)
  local id = M.ItemID(link)
  if not id or session.noted[id] then return end
  local v = M.Judge(link, true)
  if v.kind == "loading" then
    tries = (tries or 0) + 1
    if tries <= 3 then after(2 * tries, function() M.NoteNew(link, tries) end) end
    return
  end
  if not (M.KEEP[v.kind] and M.Guarded(v)) then return end
  session.noted[id] = true
  if db.opts.notes then M.Tell(link .. ": " .. M.VerdictText(v) .. ".") end
end

-- kept: link -> kind from the last scan. A skill or level that changes them gives one line.
function M.CheckKept(list)
  local old, new, ready = session.kept, {}, {}
  for _, e in ipairs(list) do
    local v = M.Judge(e.link)
    if v.kind ~= "loading" and v.kind ~= "none" then new[e.link] = v.kind end
    if old and M.KEEP[old[e.link] or ""] and v.kind == "new" and M.Guarded(v) then ready[#ready + 1] = e.link end
  end
  session.kept = new
  if #ready > 0 and db.opts.notes then
    local shown = {}
    for i = 1, math.min(3, #ready) do shown[i] = ready[i] end
    M.Tell("you can now collect " .. plural(#ready, "look") .. " you kept: " .. table.concat(shown, ", ")
      .. (#ready > 3 and (" +" .. (#ready - 3) .. " more") or "") .. ". /mw to wear them once.")
  end
  return ready
end

-- Skills, spells or level changed: answers may differ now (throttled).
function M.OnAbilities()
  if session.abilityTimer then return end
  session.abilityTimer = true
  after(1, function()
    session.abilityTimer = nil
    M.Forget()
    if session.bagSnap then M.OnBags() end
    render()
  end)
end

-- Bank: remembered per character while it is open (only the looks to keep). An item whose data is still loading is
-- not "gone": what the last visit saw of it is kept, and the bank is read again when the data arrives.
function M.OnBank()
  if not me or not session.bank then return end
  local out, loading = {}, {}
  for _, e in ipairs(M.ScanBags(M.BankIDs())) do
    local v = M.Judge(e.link)
    if v.kind == "loading" then loading[e.link] = (loading[e.link] or 0) + 1
    elseif M.Guarded(v) and #out < M.MAX_BANK then out[#out + 1] = { link = e.link, kind = v.kind } end
  end
  for _, old in ipairs(me.bank or {}) do
    local n = loading[old.link]
    if n and n > 0 and #out < M.MAX_BANK then loading[old.link] = n - 1; out[#out + 1] = old end
  end
  me.bank = out
  session.bankPending = next(loading) ~= nil or nil
  render()
end

function M.OnBankSoon()
  if session.bankTimer then return end
  session.bankTimer = true
  after(0.5, function() session.bankTimer = nil; M.OnBank() end)
end

-- "Added to your appearance collection": checked a few seconds later --------------------------------------------------
function M.LearnPattern()
  local s = str(_G.ERR_LEARN_TRANSMOG_S) or "%s has been added to your appearance collection."
  s = s:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  s = s:gsub("%%%%s", "(.+)")
  return "^" .. s .. "$"
end

function M.OnSystem(text)
  text = str(text)
  if not text or #text > 600 then return end
  local found = text:match(session.learnPattern or M.LearnPattern())
  if not found then return end
  local link = found:match("(|c%x+|Hitem:.-|r)") or found:match("(|Hitem:.-|h.-|h)") or found
  if not M.ItemID(link) then return end   -- a bare name cannot be checked
  M.QueueClaim(link)
end

function M.QueueClaim(link)
  session.seq = session.seq + 1
  local c = { link = link, at = now(), tries = 0, key = link .. "#" .. session.seq }
  session.claims[c.key] = c
  after(M.CLAIM_DELAYS[1], function() M.CheckClaim(c.key) end)
  return c
end

function M.CheckClaim(key)
  local c = session.claims[key]
  if not c then return end
  c.tries = c.tries + 1
  local v = M.Judge(c.link, true)
  if v.kind == "have" or v.kind == "look" then
    session.claims[key] = nil
    session.claimsOk = session.claimsOk + 1
    return "ok"
  end
  if v.kind == "loading" or v.kind == "none" then
    local nextDelay = M.CLAIM_DELAYS[c.tries + 1]
    if nextDelay then after(nextDelay - (M.CLAIM_DELAYS[c.tries] or 0), function() M.CheckClaim(key) end); return "wait" end
    session.claims[key] = nil
    M.LogAdd({ kind = "unverified", link = c.link, id = v.id })
    return "unverified"
  end
  -- the collection can lag the message: a "no" is only final after the last check
  local nextDelay = M.CLAIM_DELAYS[c.tries + 1]
  if nextDelay then after(nextDelay - (M.CLAIM_DELAYS[c.tries] or 0), function() M.CheckClaim(key) end); return "wait" end
  session.claims[key] = nil
  M.LogAdd({ kind = "notsaved", link = c.link, id = v.id, src = v.sourceID, why = M.VerdictText(v) })
  M.Tell("the game said " .. c.link .. " was added to your appearances, but it is not in your collection ("
    .. M.VerdictText(v) .. "). Keep the item. /mw report")
  return "notsaved"
end

-- A look left the collection --------------------------------------------------------------------------------------------
function M.OnRemoved(sourceID)
  sourceID = num(sourceID)
  if not sourceID then return end
  -- one check per look, a few seconds after its last removal event (repeated events are one record)
  session.seq = session.seq + 1
  local token = session.seq
  session.removing[sourceID] = token
  after(M.REMOVE_CONFIRM, function()
    if session.removing[sourceID] ~= token then return end
    session.removing[sourceID] = nil
    M.ConfirmRemoved(sourceID)
  end)
end

function M.ConfirmRemoved(sourceID)
  local src = M.Collected(sourceID)
  if src ~= false then return false end   -- back again (a reload flicker) or no answer: nothing to record
  local si = C_TransmogCollection and call(C_TransmogCollection.GetSourceInfo, sourceID)
  local id = type(si) == "table" and num(si.itemID) or nil
  local name = type(si) == "table" and str(si.name) or nil
  local k = db.known[sourceID]
  if not id and type(k) == "table" then id = k.i end
  if type(k) == "table" then k.lost = now() end
  M.LogAdd({ kind = "removed", src = sourceID, id = id, name = name })
  if clockNow() - session.loginAt >= M.QUIET_AFTER_LOGIN then
    session.removedBatch[#session.removedBatch + 1] = name and ("[" .. name .. "]") or ("item " .. (id or "?"))
    if not session.removedTimer then
      session.removedTimer = true
      after(2, M.FlushRemoved)
    end
  end
  return true
end

function M.FlushRemoved()
  session.removedTimer = nil
  local b = session.removedBatch
  session.removedBatch = {}
  if #b == 0 then return end
  local shown = {}
  for i = 1, math.min(3, #b) do shown[i] = b[i] end
  M.Tell(plural(#b, "look") .. " left your collection: " .. table.concat(shown, ", ") .. (#b > 3 and (" +" .. (#b - 3) .. " more") or "")
    .. ". /mw report has the item IDs for a ticket.")
end

-- Looks seen collected earlier that are not collected now (definite answers only).
function M.Audit()
  local checked, missing = 0, {}
  local ids = {}
  for sid in pairs(db.known) do ids[#ids + 1] = sid end
  table.sort(ids)
  for _, sid in ipairs(ids) do
    if checked >= M.AUDIT_MAX then break end
    local k = db.known[sid]
    if type(k) == "table" and not k.lost then
      checked = checked + 1
      if M.Collected(sid) == false then
        k.lost = now()
        local si = C_TransmogCollection and call(C_TransmogCollection.GetSourceInfo, sid)
        local name = type(si) == "table" and str(si.name) or nil
        M.LogAdd({ kind = "missing", src = sid, id = k.i, name = name })
        missing[#missing + 1] = name and ("[" .. name .. "]") or ("item " .. (k.i or "?"))
      end
    end
  end
  session.audited = { at = now(), checked = checked, missing = #missing }
  return checked, missing
end

-- Selling: the buyback list tells exactly what was sold -----------------------------------------------------------------
function M.BuybackList()
  local out = {}
  local n = num(call(GetNumBuybackItems)) or 0
  for i = 1, math.min(n, 24) do out[i] = str(call(GetBuybackItemLink, i)) or false end
  return out
end

local function counts(list)
  local c = {}
  for _, l in ipairs(list) do if l then c[l] = (c[l] or 0) + 1 end end
  return c
end

function M.OnMerchantShow()
  session.merchant = true
  session.buybackAt = nil
  session.buyback = M.BuybackList()
  M.SyncSold()
  local open = {}
  for _, e in ipairs(session.sold) do if not e.dismissed and not e.bought then open[#open + 1] = e end end
  if #open > 0 then M.AnnounceSold() end
  render()
end

function M.OnMerchantUpdate()
  session.buybackAt = nil   -- the list now reflects any buyback in flight
  if not session.merchant then return end
  local old = counts(session.buyback)
  session.buyback = M.BuybackList()
  for l, c in pairs(counts(session.buyback)) do
    for _ = 1, c - (old[l] or 0) do M.OnSold(l) end
  end
  M.SyncSold()
  render()
end

function M.OnMerchantClosed()
  session.merchant = false
  render()
end

-- Entries whose item is no longer in the buyback list (bought back by hand, or pushed out) are dropped.
function M.SyncSold()
  local have = counts(session.buyback)
  local keep = {}
  for i = #session.sold, 1, -1 do   -- newest first: the newest copies are the ones still in the list
    local e = session.sold[i]
    if not e.bought and (have[e.link] or 0) > 0 then
      have[e.link] = have[e.link] - 1
      table.insert(keep, 1, e)
    end
  end
  session.sold = keep
end

function M.OnSold(link, tries)
  if not db.opts.sell then return end
  local v = M.Judge(link, true)
  if v.kind == "loading" then
    tries = (tries or 0) + 1
    if tries <= 3 then after(1, function() M.OnSold(link, tries) end) end
    return
  end
  if not M.Guarded(v) then return end
  after(M.SALE_DELAY, function() M.SoldChecked(link) end)
end

function M.SoldChecked(link)
  local v = M.Judge(link, true)
  if v.kind == "have" or v.kind == "look" then return nil end   -- selling taught it: nothing lost
  if not M.Guarded(v) and v.kind ~= "loading" then return nil end
  session.seq = session.seq + 1
  local e = { key = link .. "#" .. session.seq, link = link, v = v, at = now() }
  session.sold[#session.sold + 1] = e
  M.LogAdd({ kind = "sold", link = link, id = v.id, why = M.VerdictText(v) })
  M.SyncSold()
  M.AnnounceSold()
  return e
end

function M.OpenSold()
  local out = {}
  for _, e in ipairs(session.sold) do if not e.dismissed and not e.bought then out[#out + 1] = e end end
  return out
end

function M.AnnounceSold()
  if M.Paused() then return end
  local list = M.OpenSold()
  if #list == 0 then return end
  if db.opts.auto and not inCombat() and session.merchant and M.ShowSold and M.ShowSold() then
    if M.Sound then M.Sound() end
    return
  end
  local e = list[#list]
  M.Tell("you sold " .. e.link .. ": " .. M.VerdictText(e.v) .. ". /mw buyback buys it back while the merchant is open.")
end

-- The buyback index that holds exactly this link (the newest copy), or nil.
function M.FindBuyback(link)
  local n = num(call(GetNumBuybackItems)) or 0
  for i = math.min(n, 24), 1, -1 do
    if str(call(GetBuybackItemLink, i)) == link then return i end
  end
  return nil
end

function M.BuyBack(key)
  if M.Paused() then say("paused - /mw on to resume"); return false end
  if inCombat() then say("after combat."); return false end
  if not session.merchant then say("talk to a merchant first: buyback only works there."); return false end
  local e
  for _, x in ipairs(session.sold) do if x.key == key then e = x end end
  if not e or e.bought then return false end
  -- a buyback still in flight shifts the list on the server before the client sees it: an index read now could
  -- name the wrong item, so wait for the merchant's update
  if session.buybackAt and clockNow() - session.buybackAt < M.BUYBACK_WAIT then
    say("one moment: the merchant is still updating the buyback list.")
    return false
  end
  local i = M.FindBuyback(e.link)
  if not i then
    say(e.link .. " is no longer in the buyback list.")
    e.dismissed = true
    render()
    return false
  end
  local _, _, price = call(GetBuybackItemInfo, i)
  price = num(price)
  local money = num(call(GetMoney))
  if price and money and money < price then say("not enough gold to buy back " .. e.link .. "."); return false end
  e.clicked = true
  call(BuybackItem, i)   -- the hook below records it
  return true
end

-- Whatever button bought it back (ours, the merchant's buyback tab, another addon): the list before the click says what.
function M.OnBuybackCall(i)
  i = num(i)
  if not i then return end
  session.buybackAt = clockNow()
  local link = session.buyback[i] or str(call(GetBuybackItemLink, i))
  if not link then return end
  local pick
  for _, e in ipairs(session.sold) do
    if e.link == link and not e.bought and (not pick or e.clicked) then pick = e end
  end
  if not pick then return end
  pick.bought = true
  M.LogAdd({ kind = "boughtback", link = link, id = M.ItemID(link) })
  render()
end

function M.DismissSold()
  for _, e in ipairs(session.sold) do e.dismissed = true end
  render()
end

-- Deleting: a warning beside the game's delete box; the delete itself is recorded by a hook ---------------------------
function M.OnDeleteConfirm()
  session.deleting = nil
  if not db.opts.delete then return end
  local kind, _, link = call(GetCursorInfo)
  link = str(link)
  if str(kind) ~= "item" or not link then return end
  local v = M.Judge(link, true)
  if not M.Guarded(v) then return end
  session.deleting = { link = link, v = v, at = clockNow() }
  if not M.Paused() and not inCombat() and M.ShowDeleteWarn then M.ShowDeleteWarn(session.deleting) end
end

-- The cursor let go of the item without a delete: the warning goes away.
function M.OnCursorChanged()
  local d = session.deleting
  if not d then return end
  local kind, _, link = call(GetCursorInfo)
  if str(kind) == "item" and str(link) == d.link then return end
  session.deleting = nil
  if M.HideDeleteWarn then M.HideDeleteWarn() end
end

function M.OnDeleted()
  local d = session.deleting
  session.deleting = nil
  if M.HideDeleteWarn then M.HideDeleteWarn() end
  if not d or clockNow() - d.at > 120 then return end
  M.LogAdd({ kind = "deleted", link = d.link, id = d.v.id, why = M.VerdictText(d.v) })
end

-- Giving away: one note per item and trade / mailbox visit -------------------------------------------------------------
function M.NoteGive(link, seen, how)
  link = str(link)
  if not link or not db.opts.give or seen[link] then return false end
  local v = M.Judge(link)
  if not M.Guarded(v) then return false end
  seen[link] = true
  M.Tell(how .. " " .. link .. ": " .. M.VerdictText(v) .. ".")
  return true
end

function M.OnTradeItem(slot)
  slot = num(slot)
  if not slot or slot < 1 or slot > 6 then return end
  M.NoteGive(call(GetTradePlayerItemLink, slot), session.tradeNoted, "trading away")
end

function M.OnMailItems()
  if not session.mail then return end
  local max = num(_G.ATTACHMENTS_MAX_SEND) or 12
  for i = 1, math.min(max, 16) do M.NoteGive(call(GetSendMailItemLink, i), session.mailNoted, "mailing") end
end

-- Wear to collect / Put back -------------------------------------------------------------------------------------------
function M.Confirm(id)
  local a = session.armed
  local t = clockNow()
  if a and a.id == id and t - a.at <= M.CONFIRM_WINDOW then session.armed = nil; return true end
  session.armed = { id = id, at = t }
  render()
  return false
end
function M.Armed(id)
  local a = session.armed
  return a ~= nil and a.id == id and clockNow() - a.at <= M.CONFIRM_WINDOW
end

local function equip(link, slot)
  local f = (C_Item and C_Item.EquipItemByName) or rawget(_G, "EquipItemByName")
  if type(f) ~= "function" then return false end
  return pcall(f, link, slot)
end

-- entry: { bag, slot, link, v, bound } from KeepList (bags only). Click 1 arms when it would bind the item.
function M.WearToCollect(entry)
  if M.Paused() then say("paused - /mw on to resume"); return false end
  if inCombat() then say("after combat."); return false end
  if not entry or entry.where ~= "bags" or not entry.v or entry.v.kind ~= "new" then
    say("only a new look in your bags can be worn to collect it."); return false
  end
  if session.wearing and not session.wearing.done then say("put the last item back first (/mw back)."); return false end
  if slotLink(entry.bag, entry.slot) ~= entry.link then
    say("that item moved in your bags; Mogward read them again. Click once more.")
    session.armed = nil
    render()
    return false
  end
  local _, _, locked = slotInfo(entry.bag, entry.slot)
  if locked then say(entry.link .. " is busy (being moved, traded or mailed). Try again in a moment."); return false end
  if call(rawget(_G, "GetCursorInfo")) ~= nil then say("put down what is on your cursor first."); return false end
  local slot = M.SLOTS[entry.v.equipLoc or ""]
  if not slot then say(entry.link .. " cannot be worn."); return false end
  local prev = { [slot] = str(call(GetInventoryItemLink, "player", slot)) or false }
  -- an off-hand pushes a worn two-hander into the bags: "Put back" has to know the main hand too
  if slot == 17 then prev[16] = str(call(GetInventoryItemLink, "player", 16)) or false end
  if entry.v.equipLoc == "INVTYPE_2HWEAPON" then
    prev[17] = str(call(GetInventoryItemLink, "player", 17)) or false
    if prev[17] and M.FreeSlots() < 1 then say("you need a free bag slot for your off-hand first."); return false end
  end
  local binds = entry.v.bind == 2 or entry.v.bind == 3
  if binds and entry.bound ~= true and not M.Confirm("wear:" .. entry.key) then
    say("wearing " .. entry.link .. " binds it to you. Click again within " .. M.CONFIRM_WINDOW .. " seconds to wear it.")
    return false
  end
  if not equip(entry.link, slot) then say("the game did not let Mogward equip " .. entry.link .. "."); return false end
  session.wearing = { link = entry.link, slot = slot, prev = prev, at = clockNow(), v = entry.v }
  after(M.WEAR_CHECK, function() M.CheckWorn(true) end)
  render()
  return true
end

-- After wearing: collected (any time), or recorded as worn but not saved (only by the final check, a few seconds on).
function M.CheckWorn(final)
  local w = session.wearing
  if not w or w.checked then return end
  if M.ItemID(str(call(GetInventoryItemLink, "player", w.slot))) == M.ItemID(w.link) then w.seen = true end
  local v = M.Judge(w.link, true)
  if v.kind == "loading" then
    w.waits = (w.waits or 0) + 1
    if final and w.waits <= 3 then after(M.WEAR_CHECK, function() M.CheckWorn(true) end) end
    return
  end
  if v.kind ~= "have" and v.kind ~= "look" and not final then return end
  if v.kind ~= "have" and v.kind ~= "look" and not w.seen then
    -- the game never put it on (level requirement, a lock, ...): that is not a look that failed to save
    session.wearing = nil
    M.Tell("the game did not put on " .. w.link .. "; nothing was recorded.")
    render()
    return
  end
  w.checked = true
  if v.kind == "have" or v.kind == "look" then
    w.collected = true
    M.LogAdd({ kind = "collected", link = w.link, id = v.id })
    M.Tell("collected " .. w.link .. ". /mw back puts your old item on again.")
  else
    M.LogAdd({ kind = "notsaved", link = w.link, id = v.id, src = v.sourceID, why = "worn, still " .. (M.VerdictText(v) or v.kind) })
    M.Tell("you wore " .. w.link .. " but its look is still not in your collection. /mw back puts your old item on again.")
  end
  render()
end

function M.OnEquipmentChanged()
  local w = session.wearing
  if w and not w.checked and not w.done then after(1, function() M.CheckWorn(false) end) end
end

function M.PutBack()
  local w = session.wearing
  if not w or w.done then say("nothing to put back."); return false end
  if inCombat() then say("after combat."); return false end
  if clockNow() - w.at > M.WEAR_EXPIRE then session.wearing = nil; say("that was a while ago; put your item back by hand."); render(); return false end
  local back = 0
  local slots = {}
  for slot in pairs(w.prev) do slots[#slots + 1] = slot end
  table.sort(slots)
  for _, slot in ipairs(slots) do
    local link = w.prev[slot]
    if link then
      if str(call(GetInventoryItemLink, "player", slot)) ~= link and equip(link, slot) then back = back + 1 end
    end
  end
  w.done = true
  session.wearing = nil
  say(back > 0 and ("put back " .. plural(back, "item") .. ".") or "nothing needed putting back.")
  render()
  return true
end

function M.CancelWear()
  session.wearing = nil
  session.armed = nil
  render()
end

-- Tooltip ------------------------------------------------------------------------------------------------------------------
function M.TooltipLine(link)
  if not db or M.Paused() or not db.opts.tooltip then return nil end
  local v = M.Judge(link)
  if v.kind == "none" then return nil end
  local text, r, g, b = M.VerdictText(v)
  if not text then return nil end
  return "Mogward: " .. text, r, g, b
end

function M.OnTooltip(tt, data)
  if not db or M.Paused() or not db.opts.tooltip or type(tt) ~= "table" then return end
  if tt ~= _G.GameTooltip and tt ~= _G.ItemRefTooltip then return end
  local link
  if tt.GetItem then
    local _, l = call(tt.GetItem, tt)
    link = str(l)
  end
  if not link and type(data) == "table" then
    link = str(data.hyperlink)
    if not link and num(data.id) then link = tostring(num(data.id)) end
  end
  if not link then return end
  local text, r, g, b = M.TooltipLine(link)
  if text and tt.AddLine then tt:AddLine(text, r, g, b, true) end
end

function M.HookTooltips()
  if session.tooltipHooked then return end
  session.tooltipHooked = true
  local P = rawget(_G, "TooltipDataProcessor")
  local kind = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
  if P and P.AddTooltipPostCall and kind then
    pcall(P.AddTooltipPostCall, kind, function(tt, data) pcall(M.OnTooltip, tt, data) end)
    return
  end
  for _, tt in ipairs({ _G.GameTooltip, _G.ItemRefTooltip }) do
    if type(tt) == "table" and tt.HookScript then
      pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) pcall(M.OnTooltip, self) end)
    end
  end
end

-- Text -------------------------------------------------------------------------------------------------------------------
M.KIND_TEXT = { notsaved = "announced or worn but not saved", removed = "left the collection", missing = "missing on a later check",
  unverified = "announced, could not be checked", sold = "sold without the look", boughtback = "bought back",
  deleted = "deleted without the look", collected = "collected by wearing" }

function M.EntryLine(e)
  local what = e.link and e.link or (e.name and ("[" .. e.name .. "]")) or ("item " .. (e.id or "?"))
  local s = what .. ": " .. (M.KIND_TEXT[e.kind] or tostring(e.kind))
  if e.why then s = s .. " (" .. e.why .. ")" end
  return s
end

function M.PlainLine(e)
  local what = e.link and M.Plain(e.link) or (e.name and ("[" .. e.name .. "]")) or "?"
  local ids = {}
  if e.id then ids[#ids + 1] = "item " .. e.id end
  if e.src then ids[#ids + 1] = "appearance source " .. e.src end
  local s = "- " .. stamp(e.t) .. " " .. what .. (#ids > 0 and (" (" .. table.concat(ids, ", ") .. ")") or "")
    .. ": " .. (M.KIND_TEXT[e.kind] or tostring(e.kind))
  if e.why then s = s .. " - " .. e.why end
  if e.who and e.who ~= "?" then s = s .. " [" .. e.who .. "]" end
  return s
end

M.REPORT_KINDS = { notsaved = true, removed = true, missing = true, unverified = true }
function M.ReportText(days)
  days = math.max(1, math.min(365, num(days) or 30))
  local cut = now() - days * 86400
  local lines = { "Mogward appearance record (WoW: Forever), " .. stamp(cut) .. " to " .. stamp(now()) .. " (my local time)", "" }
  local bug, other = {}, {}
  for i = #db.log, 1, -1 do
    local e = db.log[i]
    if e.t >= cut then
      if M.REPORT_KINDS[e.kind] then bug[#bug + 1] = M.PlainLine(e) else other[#other + 1] = M.PlainLine(e) end
    end
  end
  lines[#lines + 1] = "Appearances the game announced but did not save, that left my collection, or went missing:"
  if #bug == 0 then lines[#lines + 1] = "- none recorded" end
  for _, l in ipairs(bug) do lines[#lines + 1] = l end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Items with uncollected looks I sold, deleted, bought back or wore:"
  if #other == 0 then lines[#lines + 1] = "- none recorded" end
  for _, l in ipairs(other) do lines[#lines + 1] = l end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Recorded by the Mogward addon on my own computer from the game's collection API; nothing was sent anywhere."
  return table.concat(lines, "\n")
end

function M.StatusLine()
  local n = { notsaved = 0, removed = 0, missing = 0, sold = 0 }
  for _, e in ipairs(db.log) do if n[e.kind] then n[e.kind] = n[e.kind] + 1 end end
  local parts = { M.Paused() and "paused" or "on" }
  parts[#parts + 1] = n.notsaved .. " not saved, " .. (n.removed + n.missing) .. " lost, " .. n.sold .. " sold"
  if session.claimsOk > 0 then parts[#parts + 1] = session.claimsOk .. " announced looks checked fine" end
  if session.audited then parts[#parts + 1] = "audit: " .. session.audited.checked .. " checked, " .. session.audited.missing .. " missing" end
  local off = {}
  for _, k in ipairs({ "tooltip", "notes", "sell", "delete", "give", "auto" }) do if not db.opts[k] then off[#off + 1] = k end end
  if #off > 0 then parts[#parts + 1] = "off: " .. table.concat(off, ", ") end
  return table.concat(parts, " - ")
end

-- A sample sold card for /mw test: nothing is stored or bought.
function M.Sample()
  return { { key = "sample1", link = "|cff1eff00|Hitem:2000::::::::20:::::|h[Sample Greatsword]|h|r", sample = true, at = now(),
    v = { kind = "skill", skill = "Two-Handed Swords", trainer = "Weapon Master", quality = 2 } },
    { key = "sample2", link = "|cff1eff00|Hitem:2001::::::::20:::::|h[Sample Chain Hauberk]|h|r", sample = true, at = now(),
      v = { kind = "new", quality = 2 } } }
end

-- Init -----------------------------------------------------------------------------------------------------------------------
M.DEFAULTS = { tooltip = true, notes = true, sell = true, delete = true, give = true, auto = true, sound = true, quality = 2 }

function M.Init()
  MogwardDB = type(MogwardDB) == "table" and MogwardDB or {}
  db = MogwardDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(M.DEFAULTS) do if type(db.opts[k]) ~= type(v) then db.opts[k] = v end end
  db.opts.quality = math.max(0, math.min(5, math.floor(db.opts.quality)))
  db.log = type(db.log) == "table" and db.log or {}
  for i = #db.log, 1, -1 do
    local e = db.log[i]
    if type(e) ~= "table" or type(e.t) ~= "number" or type(e.kind) ~= "string" then table.remove(db.log, i) end
  end
  while #db.log > M.MAX_LOG do table.remove(db.log) end
  db.known = type(db.known) == "table" and db.known or {}
  local n = 0
  for sid, k in pairs(db.known) do
    if type(sid) ~= "number" or type(k) ~= "table" then db.known[sid] = nil else n = n + 1 end
  end
  db.knownN = n
  if n > M.MAX_KNOWN then M.PruneKnown() end
  MogwardCharDB = type(MogwardCharDB) == "table" and MogwardCharDB or {}
  me = MogwardCharDB
  me.bank = type(me.bank) == "table" and me.bank or {}
  for i = #me.bank, 1, -1 do if type(me.bank[i]) ~= "table" or type(me.bank[i].link) ~= "string" then table.remove(me.bank, i) end end
  while #me.bank > M.MAX_BANK do table.remove(me.bank) end
  session.learnPattern = M.LearnPattern()
  M.db, M.me = db, me
end

function M.SetPaused(p)
  me.paused = p and true or nil
  session.armed = nil
  if p then
    if M.HideAll then M.HideAll() end
    say("paused on this character: no tooltip lines, notes or cards (losses are still recorded). /mw on to resume.")
  else
    say("on: your uncollected looks are guarded again.")
  end
  render()
end

function M.OnCombat(on)
  session.combat = on
  if on then
    session.armed = nil
    if M.HideForCombat then M.HideForCombat() end
  else
    local q = session.pendingSay
    session.pendingSay = {}
    if not M.Paused() then for _, m in ipairs(q) do say(m) end end
    if session.dirtyBags then M.OnBags() end
    render()
  end
end

-- Slash -------------------------------------------------------------------------------------------------------------------
M.HELP = {
  "/mw - the window: looks to keep (bags and bank) and your record   /mw check <item link> - the verdict in chat",
  "/mw buyback - the Buy back card at a merchant   /mw back - put your old item on after \"Wear to collect\"",
  "/mw report [days] - plain text with item IDs for a ticket or bug report   /mw last [n] - newest records in chat",
  "/mw audit - check the looks Mogward saw collected earlier   /mw quality <0-5> - lowest item quality to guard (now: %q)",
  "/mw tooltip|notes|sell|delete|give on|off - tooltip line, loot notes, sale card, delete warning, trade/mail notes",
  "/mw auto on|off - cards open by themselves   /mw sound on|off   /mw test - a sample card   /mw status",
  "/mw off | on - pause or resume on this character   /mw clear - delete the record",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function M.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then M.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then M.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(M.HELP) do say((l:gsub("%%q", tostring(db.opts.quality)))) end
  elseif cmd == "status" then say(M.StatusLine())
  elseif cmd == "" and M.Paused() then say("paused - /mw on to resume")
  elseif cmd == "" or cmd == "show" or cmd == "bags" or cmd == "log" or cmd == "record" then
    local tab = (cmd == "log" or cmd == "record") and "log" or (cmd == "bags" and "keep" or nil)
    if M.Toggle then M.Toggle(tab) else say(M.StatusLine()) end
  elseif cmd == "check" then
    if arg == "" then say("usage: /mw check <shift-click an item>"); return end
    local v = M.Judge(arg, true)
    if v.kind == "none" then say(arg .. ": no look to collect (or not an item).")
    else say(arg .. ": " .. M.VerdictText(v) .. ".") end
  elseif cmd == "buyback" then
    if M.Paused() then say("paused - /mw on to resume"); return end
    if not session.merchant then say("talk to a merchant first."); return end
    local open = M.OpenSold()
    if #open == 0 then for _, e in ipairs(session.sold) do if not e.bought then e.dismissed = nil end end; open = M.OpenSold() end
    if #open == 0 then say("nothing with an uncollected look in the buyback list."); return end
    if inCombat() or not (M.ShowSold and M.ShowSold()) then say(plural(#open, "item") .. " to buy back: " .. open[#open].link) end
  elseif cmd == "back" then M.PutBack()
  elseif cmd == "report" or cmd == "ticket" then
    local text = M.ReportText(tonumber(arg) or 30)
    if not (M.ShowReport and M.ShowReport(text)) then for line in text:gmatch("[^\n]+") do say(line) end end
  elseif cmd == "last" then
    local n = math.max(1, math.min(20, tonumber(arg) or 5))
    if #db.log == 0 then say("nothing recorded yet."); return end
    for i = 1, math.min(n, #db.log) do say(i .. ". " .. stamp(db.log[i].t) .. " " .. M.EntryLine(db.log[i])) end
  elseif cmd == "audit" then
    local checked, missing = M.Audit()
    say("checked " .. plural(checked, "look") .. " seen collected earlier: "
      .. (#missing == 0 and "all still collected." or (#missing .. " missing: " .. table.concat(missing, ", ", 1, math.min(3, #missing)) .. ". /mw report")))
    render()
  elseif cmd == "quality" then
    local q = tonumber(arg)
    if not q or q < 0 or q > 5 then say("usage: /mw quality <0-5> (0 poor, 1 common, 2 uncommon, 3 rare, 4 epic) - now " .. db.opts.quality); return end
    db.opts.quality = math.floor(q)
    M.Forget()
    say("guarding looks of quality " .. db.opts.quality .. " and up.")
    render()
  elseif cmd == "tooltip" or cmd == "notes" or cmd == "sell" or cmd == "delete" or cmd == "give" or cmd == "auto" or cmd == "sound" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    render()
  elseif cmd == "test" then
    if M.Paused() then say("paused - /mw on to resume"); return end
    if inCombat() then say("after combat."); return end
    if not (M.ShowSold and M.ShowSold(M.Sample())) then say("sample: you sold " .. M.Sample()[1].link .. ".") end
  elseif cmd == "clear" then
    local n = #db.log
    for i = n, 1, -1 do db.log[i] = nil end
    say("deleted " .. plural(n, "record") .. ".")
    render()
  else
    for _, l in ipairs(M.HELP) do say((l:gsub("%%q", tostring(db.opts.quality)))) end
  end
end

-- Events ---------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
M.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "BAG_UPDATE_DELAYED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "MERCHANT_SHOW", "MERCHANT_UPDATE", "MERCHANT_CLOSED", "DELETE_ITEM_CONFIRM", "CURSOR_CHANGED",
  "TRADE_SHOW", "TRADE_PLAYER_ITEM_CHANGED", "MAIL_SHOW", "MAIL_CLOSED", "MAIL_SEND_INFO_UPDATE", "CHAT_MSG_SYSTEM",
  "TRANSMOG_COLLECTION_SOURCE_ADDED", "TRANSMOG_COLLECTION_SOURCE_REMOVED", "TRANSMOG_COLLECTION_UPDATED",
  "SPELLS_CHANGED", "SKILL_LINES_CHANGED", "PLAYER_LEVEL_UP", "PLAYER_EQUIPMENT_CHANGED", "GET_ITEM_INFO_RECEIVED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function M.InstallHooks()
  if session.hooked or type(hooksecurefunc) ~= "function" then return end
  session.hooked = true
  local function hook(name, fn)
    if type(_G[name]) == "function" then pcall(hooksecurefunc, name, function(...) pcall(fn, ...) end) end
  end
  hook("BuybackItem", M.OnBuybackCall)
  hook("DeleteCursorItem", M.OnDeleted)
end

-- Equipped items: their collected looks are remembered for the audit.
function M.RememberEquipped()
  for slot = 1, 19 do
    local link = str(call(GetInventoryItemLink, "player", slot))
    if link then M.Judge(link) end
  end
end

function M.OnLogin()
  session.combat = InCombatLockdown and InCombatLockdown() and true or false
  session.loginAt = clockNow()
  M.HookTooltips()
  after(3, function() M.RememberEquipped(); M.OnBags() end)
  after(20, function() if not session.audited then M.Audit() end end)   -- quiet: found losses go to the record
end

-- Is a slash command free (not used by the game or another addon)?
function M.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= M.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "MOGWARD" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function M.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Mogward" then return end
    M.Init()
    -- /mogward always; the short /mw only when no other addon or the game uses it
    SLASH_MOGWARD1 = "/mogward"
    if M.SlashFree("/mw") then SLASH_MOGWARD2 = "/mw" else SLASH_MOGWARD2 = nil end
    SlashCmdList.MOGWARD = M.Slash
    M.InstallHooks()
    return
  end
  if not me then return end
  local a = ...
  if event == "PLAYER_LOGIN" then M.OnLogin()
  elseif event == "PLAYER_REGEN_DISABLED" then M.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then M.OnCombat(false)
  elseif event == "BAG_UPDATE_DELAYED" then M.OnBags(); if session.bank then M.OnBankSoon() end
  elseif event == "BANKFRAME_OPENED" then session.bank = true; M.OnBankSoon()
  elseif event == "BANKFRAME_CLOSED" then session.bank = false
  elseif event == "PLAYERBANKSLOTS_CHANGED" then if session.bank then M.OnBankSoon() end
  elseif event == "MERCHANT_SHOW" then M.OnMerchantShow()
  elseif event == "MERCHANT_UPDATE" then M.OnMerchantUpdate()
  elseif event == "MERCHANT_CLOSED" then M.OnMerchantClosed()
  elseif event == "DELETE_ITEM_CONFIRM" then M.OnDeleteConfirm()
  elseif event == "CURSOR_CHANGED" then M.OnCursorChanged()
  elseif event == "TRADE_SHOW" then session.tradeNoted = {}
  elseif event == "TRADE_PLAYER_ITEM_CHANGED" then M.OnTradeItem(a)
  elseif event == "MAIL_SHOW" then session.mail, session.mailNoted = true, {}
  elseif event == "MAIL_CLOSED" then session.mail = false
  elseif event == "MAIL_SEND_INFO_UPDATE" then M.OnMailItems()
  elseif event == "CHAT_MSG_SYSTEM" then M.OnSystem(a)
  elseif event == "TRANSMOG_COLLECTION_SOURCE_ADDED" then M.Forget(); if session.wearing then M.CheckWorn(false) end
  elseif event == "TRANSMOG_COLLECTION_SOURCE_REMOVED" then M.Forget(); M.OnRemoved(a)
  elseif event == "TRANSMOG_COLLECTION_UPDATED" then M.Forget()
  elseif event == "SPELLS_CHANGED" or event == "SKILL_LINES_CHANGED" or event == "PLAYER_LEVEL_UP" then M.OnAbilities()
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then M.OnEquipmentChanged()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if session.bank and session.bankPending then M.OnBankSoon() end
    if session.renderTimer == nil then session.renderTimer = true; after(0.5, function() session.renderTimer = nil; render() end) end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(M.OnEvent, ...)
  if not ok and M.debug then say("error: " .. tostring(err)) end
end)
