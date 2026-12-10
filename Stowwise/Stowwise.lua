-- Stowwise: where is my bag space going, and where should this go?
-- Forever has a bag zoo: general bags, the reagent bag (crafting reagents only), herb, enchanting, mining and soul bags,
-- quivers, the key ring, quest items that squat in the general bags, and a bank and mailbox you only see when you stand
-- at them. Stowwise reads all of it and says, in slots:
-- * how much room you can make right now: partial stacks to merge, items that fit an emptier special bag, gray items,
--   quest items no quest in your log names, trade goods none of your professions uses (and which alt does);
-- * at the mailbox: whether the inbox fits your bags, and how many stacks will stay behind;
-- * at the bank (and from your last visit): what goes into bank stacks without taking a bank slot, and the free slots;
-- * while you gather or quest: how fast your bags fill, and about when they are full;
-- * on item tooltips: room for how many more, which bag takes it, and what the quest item is for.
-- Read-only: nothing is moved, sold, deleted, mailed or clicked. No cursor, no protected calls, no chat sends, no addon
-- messages, no combat log. Nothing opens or scans in combat.
Stowwise = {}
local S = Stowwise
S.VERSION = "0.1.1"
S.MAX_CHARS = 60          -- characters kept in saved variables
S.MAX_BANK_ITEMS = 400    -- distinct items kept from a bank visit
S.MAX_NAME = 60
S.MAX_SLOTS = 200         -- slots read per container (a sanity bound)
S.SCAN_DELAY = 0.3        -- bags are read this long after the last change
S.PACE_WINDOW = 1200      -- seconds of bag filling the pace looks at
S.PACE_MIN_EVENTS = 3     -- fewer fill events than this: not enough data
S.PACE_MIN_SPAN = 120     -- and at least this many seconds between the first and now
S.WARN_FREE = 5           -- default: warn at this many free general slots or fewer
S.WARN_MINUTES = 10       -- ... when the bags are full in about this many minutes or sooner
S.ATTACH_MAX = 16         -- attachments read per mail
S.MAIL_MAX = 100          -- mails read
S.ALT_STALE = 7 * 86400   -- alt profession data older than this is shown with its age

-- Professions: skill line IDs, English names (for clients that only give names) and the trade goods each one uses.
S.PROF = {
  [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [182] = "Herbalism",
  [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring", [185] = "Cooking",
  [129] = "First Aid", [356] = "Fishing",
}
S.PROF_BY_NAME = {}
for id, name in pairs(S.PROF) do S.PROF_BY_NAME[name:lower()] = id end
-- Trade goods (item class 7) by subclass: which professions use them. Subclasses not listed (elemental, "other",
-- generic trade goods) are used by too many professions to call.
S.TRADE_CLASS = 7
S.TRADE_USERS = {
  [1] = { 202 },                 -- Parts: Engineering
  [5] = { 197, 129, 202 },       -- Cloth: Tailoring, First Aid, Engineering (Linen Cloth in Rough Dynamite)
  [6] = { 165, 202, 197 },       -- Leather: Leatherworking, Engineering (Flying Tiger Goggles), Tailoring (Small Silk Pack)
  [7] = { 164, 202, 186 },       -- Metal & Stone: Blacksmithing, Engineering, Mining (smelting)
  [8] = { 185 },                 -- Meat: Cooking
  [9] = { 171 },                 -- Herb: Alchemy
  [12] = { 333 },                -- Enchanting
}
S.TRADE_NAMES = { [1] = "parts", [5] = "cloth", [6] = "leather", [7] = "ore, bars and stone", [8] = "meat", [9] = "herbs", [12] = "enchanting materials" }
S.QUEST_CLASS = 12
S.CONTAINER_CLASS = { [1] = true, [11] = true }   -- bags and quivers never go into a special bag
S.KEY_FAMILY = 256

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v) if type(v) == "boolean" and not isSecret(v) then return v end end
S.isSecret, S.str, S.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
S.call = call
local function api(ns, name)
  local t = rawget(_G, ns)
  if type(t) == "table" and type(t[name]) == "function" then return t[name] end
  local g = rawget(_G, name)
  if type(g) == "function" then return g end
end
S.api = api

local db, me
local session = { combat = false, dirty = true, scanToken = 0, scanPending = false, quests = nil, questsDirty = true,
  questLogSeen = false, report = nil, bags = nil, open = {}, fills = {}, lastFree = nil, warned = false, info = {},
  inboxDirty = true, mailOpen = false, bankOpen = false }
S.session = session

local function clockNow() return (GetTime and num(GetTime())) or 0 end
local function wallNow() return (time and num(time())) or 0 end
S.ClockNow, S.WallNow = clockNow, wallNow
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff8fc0a0Stowwise:|r " .. msg) end end
S.say = say
function S.Paused() return me ~= nil and me.paused == true end
-- The combat flag is updated by the events first; InCombatLockdown covers a login in combat.
local function inCombat()
  if session.combat then return true end
  return (InCombatLockdown and InCombatLockdown()) and true or false
end
S.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
S.plural = plural
local function clip(s, n) s = str(s); if not s then return nil end; if #s > n then s = s:sub(1, n) end; return s end

-- Bit test without relying on a bit library: is any bit of a also set in b?
function S.Band(a, b)
  a, b = num(a), num(b)
  if not a or not b or a <= 0 or b <= 0 then return 0 end
  local lib = rawget(_G, "bit")
  if type(lib) == "table" and type(lib.band) == "function" then
    local r = call(lib.band, a, b)
    if num(r) then return r end
  end
  local r, p = 0, 1
  a, b = math.floor(a), math.floor(b)
  while a > 0 and b > 0 do
    if a % 2 == 1 and b % 2 == 1 then r = r + p end
    a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
  end
  return r
end

function S.Money(c)
  c = num(c)
  if not c or c < 0 then return "?" end
  c = math.floor(c)
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if k > 0 or #parts == 0 then parts[#parts + 1] = k .. "c" end
  return table.concat(parts, " ")
end

function S.Minutes(m)
  m = num(m)
  if not m or m < 0 then return "?" end
  if m < 1 then return "under a minute" end
  if m < 90 then return "about " .. plural(math.floor(m + 0.5), "minute") end
  local h = m / 60
  return "about " .. string.format("%.1f", h):gsub("%.0$", "") .. " hours"
end

-- Items ---------------------------------------------------------------------------------------------------------------
function S.IdFromLink(link)
  local s = str(link)
  if not s then return nil end
  local id = tonumber(s:match("item:(%d+)"))
  if id and id > 0 then return id end
end

function S.NameFromLink(link)
  local s = str(link)
  if not s then return nil end
  local n = s:match("|h%[(.-)%]|h")
  if n and n ~= "" then return n end
end

local function isLoadingName(s)
  s = str(s)
  if not s then return true end
  local r = rawget(_G, "RETRIEVING_ITEM_INFO")
  if type(r) == "string" and not isSecret(r) and r ~= "" and s:find(r, 1, true) then return true end
  return false
end

-- Item facts, cached for the session once loaded. info.loaded=false means "unknown, ask again later".
-- info = { id, name, maxStack, classID, subClassID, price, quality, reagent (true/false/nil), family (number/nil),
--          spell (has a Use: effect), loaded }
function S.ItemInfo(id)
  id = num(id)
  if not id or id <= 0 then return nil end
  local c = session.info[id]
  if c and c.loaded then return c end
  local info = { id = id, loaded = false }
  local f = api("C_Item", "GetItemInfo")
  local name, _, quality, _, _, _, _, maxStack, _, _, price, classID, subClassID, _, _, _, reagent
  if f then name, _, quality, _, _, _, _, maxStack, _, _, price, classID, subClassID, _, _, _, reagent = call(f, id) end
  local inst = api("C_Item", "GetItemInfoInstant")
  if inst then
    local _, _, _, _, _, cid, scid = call(inst, id)
    classID, subClassID = num(classID) or num(cid), num(subClassID) or num(scid)
  end
  info.classID, info.subClassID = num(classID), num(subClassID)
  name = str(name)
  if name and not isLoadingName(name) and num(maxStack) and maxStack >= 1 then
    info.name = name
    info.maxStack = math.floor(maxStack)
    info.quality = num(quality)
    info.price = num(price)
    info.reagent = bool(reagent)
    local fam = api("C_Item", "GetItemFamily")
    info.family = fam and num(call(fam, id)) or nil
    local spell = api("C_Item", "GetItemSpell")
    info.spell = spell and str((call(spell, id))) ~= nil or false
    info.loaded = true
  else
    session.infoWaiting = true   -- GET_ITEM_INFO_RECEIVED reads again
    local req = api("C_Item", "RequestLoadItemDataByID")
    if req then call(req, id) end
  end
  session.info[id] = info
  return info
end

-- Containers -------------------------------------------------------------------------------------------------------------
local function numSlots(bag)
  local f = api("C_Container", "GetContainerNumSlots")
  local n = f and num(call(f, bag))
  if not n or n < 0 then return 0 end
  return math.min(math.floor(n), S.MAX_SLOTS)
end

-- free slots and the bag's family (0 = general). family nil when it cannot be read.
local function freeSlots(bag)
  local f = api("C_Container", "GetContainerNumFreeSlots")
  if not f then return nil, nil end
  local free, fam = call(f, bag)
  return num(free), num(fam)
end

-- One slot: ok=false when the slot holds something that cannot be read (secret or not loaded yet).
local function slotItem(bag, slot)
  local C = rawget(_G, "C_Container")
  local f = type(C) == "table" and C.GetContainerItemInfo
  if type(f) == "function" then
    local okk, r = pcall(f, bag, slot)
    if not okk then return false end
    if r == nil then return true, nil end
    if isSecret(r) or type(r) ~= "table" then return false end
    local id = num(r.itemID) or S.IdFromLink(r.hyperlink)
    local count = num(r.stackCount)
    if not id then return false end
    -- locked: mid-move, in a trade or on a mail being sent (cannot be picked up); bound copies never stack with unbound
    return true, { id = id, count = math.max(1, math.floor(count or 1)), link = str(r.hyperlink), quality = num(r.quality),
      noValue = bool(r.hasNoValue), locked = bool(r.isLocked) == true, bound = bool(r.isBound) == true }
  end
  local g = rawget(_G, "GetContainerItemInfo")
  if type(g) == "function" then
    local okk, icon, count, locked, quality, _, _, link, _, noValue, id, bound = pcall(g, bag, slot)
    if not okk then return false end
    if icon == nil and link == nil and id == nil then return true, nil end
    id = num(id) or S.IdFromLink(link)
    if not id then return false end
    return true, { id = id, count = math.max(1, math.floor(num(count) or 1)), link = str(link), quality = num(quality), noValue = bool(noValue),
      locked = bool(locked) == true or num(locked) == 1, bound = bool(bound) == true or num(bound) == 1 }
  end
  return false
end

local function questInfo(bag, slot)
  local f = api("C_Container", "GetContainerItemQuestInfo")
  if not f then return nil end
  local a, b, c = call(f, bag, slot)
  if type(a) == "table" and not isSecret(a) then
    return { isQuest = bool(a.isQuestItem) == true, questID = num(a.questID), active = bool(a.isActive) == true }
  end
  if a == nil and b == nil then return nil end
  return { isQuest = bool(a) == true, questID = num(b), active = bool(c) == true }
end

function S.BagName(bag)
  if bag == 0 then return "Backpack" end
  local f = api("C_Container", "GetBagName")
  local n = f and str(call(f, bag))
  return n or ("bag " .. tostring(bag))
end

function S.ReagentBagID()
  local e = rawget(_G, "Enum")
  local id = type(e) == "table" and type(e.BagIndex) == "table" and num(e.BagIndex.ReagentBag)
  if id then return id end
  local total, base = num(rawget(_G, "NUM_TOTAL_EQUIPPED_BAG_SLOTS")), num(rawget(_G, "NUM_BAG_SLOTS"))
  if total and base and total > base then return base + 1 end
  return nil
end

function S.KeyringID()
  local e = rawget(_G, "Enum")
  local id = type(e) == "table" and type(e.BagIndex) == "table" and num(e.BagIndex.Keyring)
  return id or num(rawget(_G, "KEYRING_CONTAINER"))
end

-- Your own bags: backpack, bags 1-4, the reagent bag and the key ring. On 12.x bag 5 is the reagent bag, not a bank bag.
function S.BagIDs()
  local base = num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local out = {}
  for b = 0, math.max(0, math.min(base, 4)) do out[#out + 1] = b end
  local r = S.ReagentBagID()
  if r and r > base then out[#out + 1] = r end
  local k = S.KeyringID()
  if k then out[#out + 1] = k end
  return out
end

-- Bank: the bank itself (-1), the bank bags or the 12.x character bank tabs. Your own bags are never bank.
function S.BankIDs()
  local out, seen = {}, {}
  for _, b in ipairs(S.BagIDs()) do seen[b] = true end
  local function add(b) b = num(b); if b and not seen[b] then seen[b] = true; out[#out + 1] = b end end
  local e = rawget(_G, "Enum")
  local bi = type(e) == "table" and type(e.BagIndex) == "table" and e.BagIndex or nil
  add(bi and bi.Bank or -1)
  local named = false
  if bi then
    for i = 1, 8 do if num(bi["BankBag_" .. i]) then add(bi["BankBag_" .. i]); named = true end end
    for i = 1, 8 do if num(bi["CharacterBankTab_" .. i]) then add(bi["CharacterBankTab_" .. i]); named = true end end
  end
  local fetch = api("C_Bank", "FetchPurchasedBankTabIDs")
  if fetch then
    local kind = (type(e) == "table" and type(e.BankType) == "table" and num(e.BankType.Character)) or 0
    local ids = call(fetch, kind)
    if type(ids) == "table" and not isSecret(ids) then
      for i = 1, math.min(#ids, 12) do add(ids[i]) end
      -- an empty list (no tabs bought, or a client with classic bank bags) does not rule out the classic numbering
      if #ids > 0 then named = true end
    end
  end
  if not named then
    -- classic numbering: bank bags follow your own bags (and the reagent bag where there is one)
    local first = (num(rawget(_G, "NUM_TOTAL_EQUIPPED_BAG_SLOTS")) or num(rawget(_G, "NUM_BAG_SLOTS")) or 4) + 1
    local n = num(rawget(_G, "NUM_BANKBAGSLOTS")) or 7
    for b = first, first + math.min(n, 8) - 1 do add(b) end
  end
  return out
end

-- Reads containers. Returns { bags = { {bag, slots, free, family, kind, name} }, items = { {bag, slot, id, count, ...} },
-- ok = every occupied slot was readable }. kind: general, reagent, special, keyring.
function S.ReadContainers(ids, isBank)
  local model = { bags = {}, items = {}, ok = true, slots = 0 }
  local reagent, keyring = S.ReagentBagID(), S.KeyringID()
  for _, bag in ipairs(ids) do
    local n = numSlots(bag)
    if n > 0 then
      local free, fam = freeSlots(bag)
      local kind = "general"
      if not isBank and keyring and bag == keyring then kind = "keyring"
      elseif not isBank and reagent and bag == reagent then
        -- the reagent bag slot: a warlock's soul bag (or an ammo bag) there reports its own family; anything else is
        -- the reagent bag, whatever family number the client gives it
        kind = (fam and S.Band(fam, 7) ~= 0) and "special" or "reagent"
      elseif fam and fam > 0 then kind = "special" end
      local entry = { bag = bag, slots = n, free = 0, family = fam or 0, kind = kind, name = S.BagName(bag) }
      if kind == "keyring" then entry.family = S.KEY_FAMILY end
      local used = 0
      for slot = 1, n do
        local good, it = slotItem(bag, slot)
        if not good then model.ok = false; used = used + 1
        elseif it then
          it.bag, it.slot, it.kind = bag, slot, kind
          if not isBank and (kind == "general") then it.quest = questInfo(bag, slot) end
          model.items[#model.items + 1] = it
          used = used + 1
        end
      end
      -- the client's own free count wins when it can be read; it agrees with an exact slot read
      entry.free = (free and free >= 0 and free <= n) and math.floor(free) or (n - used)
      model.slots = model.slots + n
      model.bags[#model.bags + 1] = entry
    end
  end
  return model
end

function S.ReadBags() return S.ReadContainers(S.BagIDs(), false) end

-- Which of your bags take an item (by kind). Returns nil when the item is not known yet.
function S.Fits(info, entry)
  if not info or not info.loaded then return nil end
  if entry.kind == "general" then return true end
  if info.classID and S.CONTAINER_CLASS[info.classID] then return false end
  if entry.kind == "reagent" then
    if info.reagent == nil then return nil end
    return info.reagent
  end
  if info.family == nil then return nil end
  return S.Band(info.family, entry.family) ~= 0
end

-- Quests -------------------------------------------------------------------------------------------------------------------
local function objectiveName(text)
  text = str(text)
  if not text then return nil end
  local n = text:match("^(.-):%s*%d+%s*/%s*%d+%s*$") or text:match("^%d+%s*/%s*%d+%s+(.-)%s*$")
  n = n or text:gsub("%s*%(.-%)%s*$", "")
  n = n and n:match("^%s*(.-)%s*$")
  if n and n ~= "" then return n end
end
S.ObjectiveName = objectiveName

-- Reads the quest log: names of item objectives -> { title, done }. loaded=false while the log has not answered yet.
function S.ReadQuests()
  local out = { loaded = false, items = {}, titles = {}, count = 0 }
  local Q = rawget(_G, "C_QuestLog")
  local modern = type(Q) == "table" and type(Q.GetNumQuestLogEntries) == "function" and type(Q.GetInfo) == "function"
  local n
  if modern then n = num(call(Q.GetNumQuestLogEntries)) else n = num(call(rawget(_G, "GetNumQuestLogEntries"))) end
  if not n then return out end
  n = math.min(math.floor(n), 200)
  local unreadable = false
  local function addObj(title, text, kind, done)
    if kind ~= nil and kind ~= "item" then return end
    local name = objectiveName(text)
    -- an item objective whose text has not loaded yet (empty, or " : 0/6"): the log is not complete this time
    if not name then unreadable = true; return end
    local k = name:lower()
    local e = out.items[k]
    if not e then out.items[k] = { title = title, done = done == true, name = name }
    elseif not done and e.done then e.done = false; e.title = title end   -- still being collected, for this quest
  end
  for i = 1, n do
    if modern then
      local info = call(Q.GetInfo, i)
      if type(info) == "table" and not isSecret(info) and bool(info.isHeader) ~= true then
        local id, title = num(info.questID), str(info.title)
        if title then out.titles[#out.titles + 1] = title; out.count = out.count + 1 end
        local objs = id and type(Q.GetQuestObjectives) == "function" and call(Q.GetQuestObjectives, id)
        if type(objs) == "table" and not isSecret(objs) then
          for _, o in ipairs(objs) do
            if type(o) == "table" then
              if isSecret(o.text) then unreadable = true end
              addObj(title, o.text, str(o.type), bool(o.finished))
            end
          end
        elseif id then unreadable = true end
      elseif info == nil or isSecret(info) then unreadable = true end
    else
      local title, _, _, isHeader = call(rawget(_G, "GetQuestLogTitle"), i)
      title = str(title)
      if title and not isHeader then
        out.titles[#out.titles + 1] = title
        out.count = out.count + 1
        local nb = num(call(rawget(_G, "GetNumQuestLeaderBoards"), i)) or 0
        for j = 1, math.min(nb, 20) do
          local text, kind, done = call(rawget(_G, "GetQuestLogLeaderBoard"), j, i)
          if isSecret(text) then unreadable = true end
          addObj(title, text, str(kind), bool(done) or done == 1)
        end
      elseif title == nil and not isHeader then unreadable = true end
    end
  end
  -- an empty log counts as read only once the client has sent its quest log at least once
  out.loaded = not unreadable and (n > 0 or session.questLogSeen)
  return out
end

function S.Quests()
  if session.questsDirty or not session.quests then
    session.quests = S.ReadQuests()
    session.questsDirty = false
  end
  return session.quests
end

-- What a quest item is for. kinds: needed, done (objective complete, keep for turn-in), starts, tool, unnamed, unknown
function S.QuestKind(it, info, quests)
  local q = it.quest
  if q and q.questID and not q.active then return "starts" end
  local name = info and info.name
  if name and quests and quests.loaded then
    local e = quests.items[name:lower()]
    if e then return e.done and "done" or "needed", e.title end
  end
  if info and info.spell then return "tool" end
  if not quests or not quests.loaded or not name then return "unknown" end
  return "unnamed"
end

function S.IsQuestItem(it, info)
  if it.quest and (it.quest.isQuest or it.quest.questID) then return true end
  return info ~= nil and info.classID == S.QUEST_CLASS
end

-- Professions ----------------------------------------------------------------------------------------------------------------
-- Returns a set { [skillLineID] = true } or nil when the client did not answer.
function S.ReadProfessions()
  local profs
  local get = rawget(_G, "GetProfessions")
  local info = rawget(_G, "GetProfessionInfo")
  if type(get) == "function" and type(info) == "function" then
    local okk, a, b, c, d, e, f6 = pcall(get)
    if okk then
      local out, unreadable = {}, false
      for _, x in ipairs({ { a }, { b }, { c }, { d }, { e }, { f6 } }) do
        local v = x[1]
        if isSecret(v) then unreadable = true
        elseif num(v) then
          local name, _, _, _, _, _, line = call(info, v)
          line = num(line) or (str(name) and S.PROF_BY_NAME[name:lower()])
          if line then out[line] = true elseif name == nil then unreadable = true end
        end
      end
      if not unreadable then profs = out end
    end
  end
  -- the skill-line list: a global on older clients, C_SkillInfo (table rows) on 12.x. Classic professions live here
  -- even where GetProfessions answers with nothing; both lists are combined.
  local n = num(call(api("C_SkillInfo", "GetNumSkillLines")))
  local lineInfo = api("C_SkillInfo", "GetSkillLineInfo")
  if n and lineInfo then
    local out = {}
    for i = 1, math.min(n, 80) do
      local name, isHeader = call(lineInfo, i)
      if type(name) == "table" and not isSecret(name) then name, isHeader = name.name or name.skillName, name.isHeader end
      name = str(name)
      if name and not (bool(isHeader) == true or num(isHeader) == 1) and S.PROF_BY_NAME[name:lower()] then out[S.PROF_BY_NAME[name:lower()]] = true end
    end
    for id in pairs(profs or {}) do out[id] = true end
    return out
  end
  return profs
end

function S.ProfList(set)
  local out = {}
  for id in pairs(set or {}) do if S.PROF[id] then out[#out + 1] = id end end
  table.sort(out)
  return out
end

-- Is this item a trade good that none of the given professions uses? Returns subclass and true, or nil.
function S.TradeUsers(info)
  if not info or info.classID ~= S.TRADE_CLASS or not info.subClassID then return nil end
  return S.TRADE_USERS[info.subClassID]
end

function S.UsesTrade(set, users)
  for _, p in ipairs(users or {}) do if set and set[p] then return true end end
  return false
end

-- Your other characters (same realm and faction) whose professions use it: { "Ann (Alchemy)" }
function S.AltUsers(users)
  local out = {}
  if not db or not users then return out end
  local mine = session.key and db.chars[session.key]
  for key, c in pairs(db.chars) do
    if key ~= session.key and type(c.profs) == "table" and (not mine or not mine.faction or not c.faction or c.faction == mine.faction)
      and S.SameRealm(key) then
      for _, p in ipairs(users) do
        local has = false
        for _, q in ipairs(c.profs) do if q == p then has = true end end
        if has then
          -- an alt not logged in for a while may have dropped the profession: say how old the data is
          local at = num(c.at)
          local age = (not at or wallNow() - at > S.ALT_STALE) and (", seen " .. S.AgeText(at)) or ""
          out[#out + 1] = S.ShortName(key) .. " (" .. S.PROF[p] .. age .. ")"
          break
        end
      end
    end
  end
  table.sort(out)
  return out
end

-- Characters ------------------------------------------------------------------------------------------------------------------
local function myRealm()
  local r = str(call(rawget(_G, "GetNormalizedRealmName"))) or str(call(rawget(_G, "GetRealmName")))
  return r and r:gsub("%s", "") or nil
end

function S.CharKey()
  local name, realm = call(rawget(_G, "UnitFullName"), "player")
  name = str(name) or str(call(rawget(_G, "UnitName"), "player"))
  realm = str(realm) or myRealm()
  if not name or not realm then return nil end
  return name .. "-" .. realm:gsub("%s", "")
end

function S.ShortName(key)
  local name, realm = tostring(key):match("^(.-)%-(.+)$")
  if name and realm == myRealm() then return name end
  return tostring(key)
end

function S.SameRealm(key)
  local _, realm = tostring(key):match("^(.-)%-(.+)$")
  local mine = myRealm()
  return realm ~= nil and (mine == nil or realm == mine)
end

function S.UpdateChar()
  session.key = session.key or S.CharKey()
  if not session.key or not db then return end
  local c = db.chars[session.key] or {}
  db.chars[session.key] = c
  c.at = wallNow()
  local faction = str(call(rawget(_G, "UnitFactionGroup"), "player"))
  if faction == "Alliance" or faction == "Horde" then c.faction = faction end
  if not session.skillsSeen and session.loginAt and clockNow() - session.loginAt > 30 then session.skillsSeen = true end
  local profs = S.ReadProfessions()
  -- "no professions" right at login may just be data not sent yet: believed once the skill lines have been sent
  if profs and (next(profs) ~= nil or session.skillsSeen) then
    c.profs = S.ProfList(profs)
    session.profs = profs
  else
    session.profs = nil
  end
end

-- Analysis ------------------------------------------------------------------------------------------------------------------
-- Turns a bag model into a report of where the space goes and how much room can be made.
-- report = { general = {slots, free, used}, specials = { {name, kind, free, slots} }, merges, moves, gray, quest,
--   unused, bankFit, room (slots you can free here and now), loading (items not known yet) }
function S.Analyze(model, ctx)
  ctx = ctx or {}
  local quests = ctx.quests
  local profs = ctx.profs
  local r = { general = { slots = 0, free = 0, used = 0 }, specials = {}, merges = {}, moves = {}, gray = { slots = 0, value = 0, list = {} },
    quest = { needed = {}, done = {}, starts = {}, tool = {}, unnamed = {}, unknown = {} }, unused = {}, bankFit = {}, loading = 0,
    ok = model.ok, room = 0 }
  for _, b in ipairs(model.bags) do
    if b.kind == "general" then
      r.general.slots, r.general.free = r.general.slots + b.slots, r.general.free + b.free
    else
      r.specials[#r.specials + 1] = { name = b.name, kind = b.kind, free = b.free, slots = b.slots, family = b.family, bag = b.bag }
    end
  end
  r.general.used = r.general.slots - r.general.free
  -- group the general items by item ID, and note the stack room the same item has in special bags
  local byId, order = {}, {}
  local specialRoom = {}
  -- Only stacks that can stack together are grouped: same item ID and the same binding (a soulbound copy never stacks
  -- with an unbound one). A locked stack (being moved, traded or mailed) cannot be picked up: it is its own group and
  -- is never merged or moved.
  local function stackKey(it)
    if it.locked then return "locked:" .. tostring(it.bag) .. ":" .. tostring(it.slot) end
    return it.bound and (it.id .. ":bound") or it.id
  end
  for _, it in ipairs(model.items) do
    local info = S.ItemInfo(it.id)
    local key = stackKey(it)
    if it.kind == "general" then
      local g = byId[key]
      if not g then g = { id = it.id, stacks = {}, total = 0, info = info, link = it.link, quest = it.quest, locked = it.locked }; byId[key] = g; order[#order + 1] = key end
      g.stacks[#g.stacks + 1] = it.count
      g.total = g.total + it.count
      if it.quality ~= nil then g.quality = it.quality end
      if it.noValue then g.noValue = true end
      if it.quest and (it.quest.isQuest or it.quest.questID) then g.quest = it.quest end
    elseif info and info.loaded and info.maxStack > 1 and not it.locked then
      specialRoom[key] = (specialRoom[key] or 0) + math.max(0, info.maxStack - it.count)
    end
  end
  -- free special slots, shared by every item that fits them
  local specialFree = {}
  for i, s in ipairs(r.specials) do specialFree[i] = s.free end
  local candidates = {}
  for _, key in ipairs(order) do
    local g = byId[key]
    local id = g.id
    local info = g.info
    local nStacks = #g.stacks
    if not info or not info.loaded then
      r.loading = r.loading + 1
    else
      g.name = info.name
      -- merging: what does not fit the same item's room in special bags needs ceil(rest/max) general stacks
      local after = nStacks
      if info.maxStack > 1 then
        local remaining = math.max(0, g.total - (specialRoom[key] or 0))
        after = math.ceil(remaining / info.maxStack)
        if after > nStacks then after = nStacks end
        if after < nStacks then
          r.merges[#r.merges + 1] = { id = id, name = info.name, stacks = nStacks, saves = nStacks - after, intoSpecial = (specialRoom[key] or 0) > 0 }
        end
      end
      g.after = after
      if after > 0 and not g.locked then candidates[#candidates + 1] = g end
      -- gray items with a vendor price
      if (g.quality == 0 or info.quality == 0) and not g.noValue and (info.price or 0) > 0 then
        r.gray.slots = r.gray.slots + after
        r.gray.value = r.gray.value + info.price * g.total
        r.gray.list[#r.gray.list + 1] = { id = id, name = info.name, slots = after, value = info.price * g.total }
      end
      -- quest items
      if S.IsQuestItem({ quest = g.quest }, info) then
        local kind, title = S.QuestKind({ quest = g.quest }, info, quests)
        local list = r.quest[kind]
        list[#list + 1] = { id = id, name = info.name, slots = nStacks, title = title, questID = g.quest and g.quest.questID }
      end
      -- trade goods none of this character's professions uses
      local users = S.TradeUsers(info)
      if users and profs and not S.UsesTrade(profs, users) then
        r.unused[#r.unused + 1] = { id = id, name = info.name, slots = after, count = g.total, sub = info.subClassID, users = users }
      end
    end
  end
  -- moves into special bags: biggest first, each special slot used once
  table.sort(candidates, function(a, b) if a.after ~= b.after then return a.after > b.after end return (a.name or "") < (b.name or "") end)
  for _, g in ipairs(candidates) do
    local info = g.info
    if not S.IsQuestItem({ quest = g.quest }, info) then
      local left = g.after
      for i, s in ipairs(r.specials) do
        if left <= 0 then break end
        if specialFree[i] > 0 and S.Fits(info, s) == true then
          local take = math.min(left, specialFree[i])
          specialFree[i] = specialFree[i] - take
          left = left - take
          r.moves[#r.moves + 1] = { id = g.id, name = info.name, slots = take, to = s.name, kind = s.kind }
        end
      end
    end
  end
  -- bank stacks that take whole bag stacks (no new bank slot), from the bank list you saw last
  local bank = ctx.bank
  if type(bank) == "table" and type(bank.items) == "table" then
    for _, key in ipairs(order) do
      local g = byId[key]
      local id = g.id
      local b = bank.items[id]
      local room = b and num(b.room) or 0
      -- only plain stacks (not locked, not bound): each bank stack's room is counted once
      if room > 0 and key == id then
        local sorted = {}
        for i, c in ipairs(g.stacks) do sorted[i] = c end
        table.sort(sorted)
        local stacks, moved = 0, 0
        for _, c in ipairs(sorted) do
          if moved + c <= room then moved = moved + c; stacks = stacks + 1 else break end
        end
        if stacks > 0 then r.bankFit[#r.bankFit + 1] = { id = id, name = g.info and g.info.name or ("item " .. id), slots = stacks, count = moved } end
      end
    end
  end
  local function bySlots(list) table.sort(list, function(a, b) if a.slots ~= b.slots then return a.slots > b.slots end return (a.name or "") < (b.name or "") end) end
  bySlots(r.merges); bySlots(r.moves); bySlots(r.gray.list); bySlots(r.unused); bySlots(r.bankFit)
  for _, l in pairs(r.quest) do bySlots(l) end
  -- room you can make here and now: merge, move, sell grays. Merges and moves never count the same slot twice:
  -- a move starts from the stacks left after merging.
  local room = 0
  for _, m in ipairs(r.merges) do room = room + m.saves end
  for _, m in ipairs(r.moves) do room = room + m.slots end
  r.mergeSlots = 0
  for _, m in ipairs(r.merges) do r.mergeSlots = r.mergeSlots + m.saves end
  r.moveSlots = room - r.mergeSlots
  r.room = room
  r.questSlots = 0
  for _, l in pairs(r.quest) do for _, q in ipairs(l) do r.questSlots = r.questSlots + q.slots end end
  r.unusedSlots = 0
  for _, u in ipairs(r.unused) do r.unusedSlots = r.unusedSlots + u.slots end
  return r
end

-- Capacity for more of one item in your bags: room in its stacks plus free slots of bags that take it.
-- Returns count, or nil when the item is not known yet.
function S.RoomFor(id, model)
  local info = S.ItemInfo(id)
  if not info or not info.loaded or not model then return nil end
  local n = 0
  for _, it in ipairs(model.items) do
    if it.id == id and info.maxStack > it.count then n = n + (info.maxStack - it.count) end
  end
  for _, b in ipairs(model.bags) do
    if b.free > 0 and S.Fits(info, b) == true then n = n + b.free * info.maxStack end
  end
  return n
end

-- Places stacks of items (as { [id] = count }) into the bags: first into room in existing stacks, then special bags
-- that take them, then general bags. Returns { general = slots needed in general bags, special = slots in special
-- bags, left = stacks that do not fit, unknown = items not known yet }.
function S.Place(want, model)
  local res = { general = 0, special = 0, left = 0, unknown = 0, stacks = 0 }
  local freeGeneral, specials = 0, {}
  for _, b in ipairs(model.bags) do
    if b.kind == "general" then freeGeneral = freeGeneral + b.free
    else specials[#specials + 1] = { entry = b, free = b.free } end
  end
  local room = {}
  for _, it in ipairs(model.items) do
    local info = S.ItemInfo(it.id)
    -- mail attachments are never soulbound: they only stack onto plain, unlocked stacks
    if info and info.loaded and not it.bound and not it.locked and info.maxStack > it.count then room[it.id] = (room[it.id] or 0) + info.maxStack - it.count end
  end
  local ids = {}
  for id in pairs(want) do ids[#ids + 1] = id end
  table.sort(ids)
  -- special-bag items first, so they do not take general slots another item needs
  local list = {}
  for _, id in ipairs(ids) do
    local info = S.ItemInfo(id)
    if not info or not info.loaded then
      res.unknown = res.unknown + 1
    else
      local rest1 = math.max(0, want[id] - (room[id] or 0))
      local stacks = math.ceil(rest1 / info.maxStack)
      res.stacks = res.stacks + stacks
      local special = false
      for _, s in ipairs(specials) do if S.Fits(info, s.entry) == true then special = true end end
      list[#list + 1] = { info = info, stacks = stacks, special = special }
    end
  end
  table.sort(list, function(a, b) if a.special ~= b.special then return a.special end return a.info.id < b.info.id end)
  for _, e in ipairs(list) do
    local left = e.stacks
    for _, s in ipairs(specials) do
      if left <= 0 then break end
      if s.free > 0 and S.Fits(e.info, s.entry) == true then
        local take = math.min(left, s.free)
        s.free, left = s.free - take, left - take
        res.special = res.special + take
      end
    end
    if left > 0 then
      local take = math.min(left, freeGeneral)
      freeGeneral, left = freeGeneral - take, left - take
      res.general = res.general + take
      res.left = res.left + left
    end
  end
  res.freeGeneral = freeGeneral
  return res
end

-- Mailbox -----------------------------------------------------------------------------------------------------------------
-- Reads the inbox: { mails, shown, total, items = { [id] = count }, attachments, cod, unknown, money }
function S.ReadInbox()
  local out = { mails = 0, total = 0, items = {}, attachments = 0, cod = 0, unknown = 0, money = 0, ok = true }
  local n, total = call(rawget(_G, "GetInboxNumItems"))
  n, total = num(n), num(total)
  if not n then out.ok = false; return out end
  out.mails = math.min(math.floor(n), S.MAIL_MAX)
  out.total = (total and total >= n) and math.floor(total) or out.mails
  local maxAttach = num(rawget(_G, "ATTACHMENTS_MAX_RECEIVE")) or S.ATTACH_MAX
  maxAttach = math.min(maxAttach, S.ATTACH_MAX)
  for i = 1, out.mails do
    local _, _, _, _, money, cod, _, itemCount = call(rawget(_G, "GetInboxHeaderInfo"), i)
    money, cod, itemCount = num(money), num(cod), num(itemCount)
    if cod and cod > 0 then
      out.cod = out.cod + 1
    else
      if money and money > 0 then out.money = out.money + money end
      if itemCount == nil or itemCount > 0 then
        for j = 1, maxAttach do
          local name, id, _, count = call(rawget(_G, "GetInboxItem"), i, j)
          if isSecret(name) or isSecret(id) then out.unknown = out.unknown + 1
          elseif str(name) then
            id = num(id) or S.IdFromLink(call(rawget(_G, "GetInboxItemLink"), i, j))
            count = num(count) or 1
            if id then
              out.items[id] = (out.items[id] or 0) + math.max(1, math.floor(count))
              out.attachments = out.attachments + 1
            else
              out.unknown = out.unknown + 1
            end
          end
        end
      end
    end
  end
  return out
end

-- The inbox, read again only after it changed (MAIL_INBOX_UPDATE, an attachment that finished loading).
function S.Inbox()
  if session.inboxDirty or not session.inbox then
    session.inbox = S.ReadInbox()
    session.inboxDirty = false
  end
  return session.inbox
end

-- MAIL_INBOX_UPDATE fires for every mail and attachment taken: redraw at once, then at most once per SCAN_DELAY.
function S.InboxChanged()
  session.inboxDirty = true
  if session.inboxPending then return end
  local now = clockNow()
  if not session.inboxAt or now - session.inboxAt >= S.SCAN_DELAY then
    session.inboxAt = now
    S.Changed("inbox")
    return
  end
  session.inboxPending = true
  after(S.SCAN_DELAY, function()
    session.inboxPending = nil
    session.inboxAt = clockNow()
    if session.mailOpen then S.Changed("inbox") end
  end)
end

-- Inbox fit: { attachments, place = S.Place(...), fits, left, cod, unknown, money, more }
function S.InboxPlan(model, inbox)
  inbox = inbox or S.ReadInbox()
  local plan = { inbox = inbox, place = S.Place(inbox.items, model) }
  plan.fits = plan.place.left == 0
  plan.more = math.max(0, inbox.total - inbox.mails)
  return plan
end

function S.InboxText(plan)
  local ib, p = plan.inbox, plan.place
  local out = {}
  if not ib.ok then return { "Inbox not readable yet." } end
  if ib.attachments == 0 and ib.unknown == 0 then
    out[#out + 1] = (ib.mails == 0) and "Inbox: empty." or "Inbox: no item attachments to take."
  else
    local need = p.general + p.left
    local where = plural(need, "general slot")
    if p.special > 0 then where = where .. " + " .. plural(p.special, "slot") .. " in special bags" end
    out[#out + 1] = "Inbox: " .. plural(ib.attachments, "attachment") .. (ib.attachments == 1 and " needs " or " need ") .. where .. ", after filling your stacks."
    if p.left > 0 then
      out[#out + 1] = "You have " .. plural(p.general + p.freeGeneral, "free general slot") .. ": " .. plural(p.left, "stack")
        .. " will stay in the mail. Make room first (/stow)."
    else
      out[#out + 1] = "Everything fits: " .. plural(p.freeGeneral, "general slot") .. " to spare."
    end
  end
  if p.unknown > 0 or ib.unknown > 0 then out[#out + 1] = plural(p.unknown + ib.unknown, "attachment") .. " not loaded yet: counted when they load." end
  if ib.cod > 0 then out[#out + 1] = plural(ib.cod, "COD mail") .. " not counted." end
  if plan.more > 0 then out[#out + 1] = plural(plan.more, "more mail") .. " waiting beyond what the mailbox shows now." end
  if ib.money > 0 then out[#out + 1] = "Gold attached: " .. S.Money(ib.money) .. "." end
  return out
end

-- Bank --------------------------------------------------------------------------------------------------------------------
-- Reads the open bank. Returns a snapshot { at, free, slots, specials = { {name, free} }, items = { [id] = {n, room} } } or
-- nil when anything could not be read (the old snapshot stays).
function S.ReadBank()
  local model = S.ReadContainers(S.BankIDs(), true)
  if not model.ok or model.slots == 0 then return nil end
  local snap = { at = wallNow(), free = 0, slots = 0, specials = {}, items = {}, distinct = 0 }
  for _, b in ipairs(model.bags) do
    if b.kind == "general" then snap.free, snap.slots = snap.free + b.free, snap.slots + b.slots
    else snap.specials[#snap.specials + 1] = { name = clip(b.name, S.MAX_NAME) or "bag", free = b.free, slots = b.slots } end
  end
  for _, it in ipairs(model.items) do
    local info = S.ItemInfo(it.id)
    if not info or not info.loaded then return nil end
    local e = snap.items[it.id]
    if not e then
      if snap.distinct >= S.MAX_BANK_ITEMS then e = nil
      else e = { n = 0, room = 0 }; snap.items[it.id] = e; snap.distinct = snap.distinct + 1 end
    end
    if e then
      e.n = e.n + it.count
      if info.maxStack > it.count then e.room = e.room + (info.maxStack - it.count) end
    end
  end
  snap.distinct = nil
  return snap
end

function S.ScanBank()
  if not session.bankOpen or not session.key or not db then return false end
  local snap = S.ReadBank()
  if not snap then session.bankRetry = true; return false end
  session.bankRetry = nil
  local c = db.chars[session.key]
  if c then c.bank = snap end
  session.dirty = true
  return true
end

function S.MyBank()
  local c = db and session.key and db.chars[session.key]
  return c and c.bank or nil
end

function S.AgeText(at)
  at = num(at)
  local now = wallNow()
  if not at or at <= 0 or at > now + 60 then return "at an earlier visit" end
  local d = now - at
  if d < 120 then return "just now" end
  if d < 7200 then return plural(math.floor(d / 60), "minute") .. " ago" end
  if d < 172800 then return plural(math.floor(d / 3600), "hour") .. " ago" end
  return plural(math.floor(d / 86400), "day") .. " ago"
end

-- Bank lines: free slots and whole bag stacks that go into bank stacks without a new slot.
function S.BankText(report, bank, open)
  local out = {}
  if not bank then return { "Bank: not seen yet on this character. Open it once at a banker." } end
  local head = "Bank: " .. plural(bank.free, "free slot") .. " of " .. bank.slots
  for _, s in ipairs(bank.specials or {}) do head = head .. ", " .. s.name .. " " .. s.free .. " free" end
  out[#out + 1] = head .. (open and "." or (" (as of your visit " .. S.AgeText(bank.at) .. ")."))
  local total = 0
  for _, b in ipairs(report and report.bankFit or {}) do total = total + b.slots end
  if total > 0 then
    local names = {}
    for i, b in ipairs(report.bankFit) do if i <= 5 then names[#names + 1] = b.name .. " x" .. b.count end end
    out[#out + 1] = "Deposits that need no bank slot (they fill bank stacks): " .. plural(total, "bag slot") .. " freed - "
      .. table.concat(names, ", ") .. (#report.bankFit > 5 and ", ..." or "") .. "."
  end
  if report and report.unusedSlots > 0 then
    local fits = report.unusedSlots <= bank.free
    out[#out + 1] = "Trade goods you do not use on this character: " .. plural(report.unusedSlots, "slot")
      .. (fits and " - the bank has room for them." or (" - the bank has only " .. plural(bank.free, "free slot") .. "."))
  end
  return out
end

-- Fill pace --------------------------------------------------------------------------------------------------------------
-- A fill event is a drop in free general slots while no vendor, bank, mailbox, trade or auction window is open (those
-- move items on purpose). Free slots going up are not negative filling; they just give more time.
function S.ServiceOpen()
  for _, v in pairs(session.open) do if v then return true end end
  return false
end

function S.RecordFree(free, now, slots, total)
  free, now, total = num(free), num(now) or clockNow(), num(total)
  if not free then return end
  local last, lastSlots, lastTotal = session.lastFree, session.lastSlots, session.lastTotal
  session.lastFree, session.lastSlots, session.lastTotal = free, num(slots) or lastSlots, total
  -- a bag taken off or swapped changes the slot count: a new baseline, not filling
  local swapped = num(slots) and lastSlots and slots ~= lastSlots
  if last == nil or session.paceBlocked or swapped then session.paceBlocked = nil; return end
  -- fewer free slots without more items is a split stack or a move out of a special bag: deliberate, not filling
  if total and lastTotal and total <= lastTotal then return end
  if free < last then
    session.fills[#session.fills + 1] = { t = now, d = last - free }
    while #session.fills > 200 do table.remove(session.fills, 1) end
  end
end

-- Slots per minute over the window, or nil (with the event count) when there is not enough data.
function S.Pace(now)
  now = num(now) or clockNow()
  local keep = {}
  for _, e in ipairs(session.fills) do if now - e.t <= S.PACE_WINDOW then keep[#keep + 1] = e end end
  session.fills = keep
  if #keep < S.PACE_MIN_EVENTS then return nil, #keep end
  local span = now - keep[1].t
  if span < S.PACE_MIN_SPAN then return nil, #keep end
  -- the span starts at the first event, so that event's own slots lie before it: count only the ones after it
  local used = 0
  for i = 2, #keep do used = used + keep[i].d end
  local rate = used / (span / 60)
  if not (rate > 0) then return nil, #keep end
  return rate, #keep, used, span
end

-- Minutes until the general bags are full at this pace: 0 when full, nil when unknown.
function S.Eta(free, now)
  free = num(free)
  if not free then return nil end
  if free <= 0 then return 0 end
  local rate = S.Pace(now)
  if not rate then return nil end
  return free / rate
end

function S.PaceText(free, now)
  local rate, n, used, span = S.Pace(now)
  if free and free <= 0 then return "Your general bags are full." end
  if not rate then
    return "Fill pace: not enough data yet (" .. plural(n or 0, "bag slot change") .. " in the last " .. math.floor(S.PACE_WINDOW / 60) .. " minutes, "
      .. S.PACE_MIN_EVENTS .. " needed)."
  end
  return string.format("Fill pace: %s in %s; full in %s at this pace.", plural(used, "slot"), plural(math.max(1, math.floor(span / 60 + 0.5)), "minute"),
    S.Minutes(free / rate))
end

-- Scanning ------------------------------------------------------------------------------------------------------------------
local listeners = {}
function S.OnChange(fn) listeners[#listeners + 1] = fn end
function S.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

-- Reads the bags and rebuilds the report. Never in combat; a read with an unreadable slot keeps the pace baseline.
function S.Scan()
  if not db or inCombat() then session.dirty = true; return false end
  if not session.profs then S.UpdateChar() end
  local model = S.ReadBags()
  session.bags = model
  session.dirty = false
  session.report = S.Analyze(model, { quests = S.Quests(), profs = session.profs, bank = S.MyBank() })
  local g = session.report.general
  if model.ok then
    local total = 0
    for _, it in ipairs(model.items) do total = total + it.count end
    if S.ServiceOpen() then session.paceBlocked = true; session.lastFree, session.lastSlots, session.lastTotal = g.free, g.slots, total
    else S.RecordFree(g.free, clockNow(), g.slots, total) end
  end
  S.CheckWarn()
  S.Changed("scan")
  return true
end

-- One scan shortly after the last bag change; a token makes older pending scans do nothing.
function S.RequestScan()
  session.dirty = true
  if inCombat() or S.Paused() then return end
  session.scanToken = session.scanToken + 1
  local token = session.scanToken
  after(S.SCAN_DELAY, function()
    if token ~= session.scanToken then return end
    S.Scan()
  end)
end

function S.Report()
  if (session.dirty or not session.report) and not inCombat() then S.Scan() end
  return session.report, session.bags
end

-- Warning ---------------------------------------------------------------------------------------------------------------------
-- One line, out of combat, when free general slots are low and the pace says they fill soon. Once until there is
-- room again.
function S.CheckWarn()
  local r = session.report
  if not r or not db or S.Paused() or not db.opts.warn or inCombat() or S.ServiceOpen() then return false end
  local free = r.general.free
  if free > (db.opts.warnAt or S.WARN_FREE) + 2 then session.warned = false; return false end
  if session.warned or free > (db.opts.warnAt or S.WARN_FREE) then return false end
  if session.loginAt and clockNow() - session.loginAt < 10 then return false end
  local eta = S.Eta(free)
  if not eta or eta > S.WARN_MINUTES then return false end
  session.warned = true
  local msg = (free == 0) and "your general bags are full." or (plural(free, "free slot") .. " left, full in " .. S.Minutes(eta) .. " at this pace.")
  if r.room > 0 then msg = msg .. " You can make " .. plural(r.room, "slot") .. " now: /stow" end
  say(msg)
  return true
end

-- Text -----------------------------------------------------------------------------------------------------------------------
local function names(list, max, field)
  local out = {}
  for i, e in ipairs(list) do
    if i > max then out[#out + 1] = "..."; break end
    out[#out + 1] = e.name .. ((field and e[field] and e[field] > 1) and (" (" .. e[field] .. ")") or "")
  end
  return table.concat(out, ", ")
end
S.Names = names

-- The summary as lines, for chat and the window header.
function S.SummaryLines(r)
  if not r then return { "Bags not read yet." } end
  local out = {}
  local g = r.general
  out[#out + 1] = string.format("General bags: %d of %d free.", g.free, g.slots)
  for _, s in ipairs(r.specials) do
    out[#out + 1] = string.format("%s (%s): %d of %d free.", s.name, s.kind == "reagent" and "crafting reagents" or (s.kind == "keyring" and "keys" or "special"), s.free, s.slots)
  end
  if r.room > 0 then
    local parts = {}
    if r.mergeSlots > 0 then parts[#parts + 1] = plural(r.mergeSlots, "slot") .. " by merging stacks" end
    if r.moveSlots > 0 then parts[#parts + 1] = plural(r.moveSlots, "slot") .. " by moving items into special bags" end
    out[#out + 1] = "You can make " .. plural(r.room, "slot") .. " now: " .. table.concat(parts, ", ") .. "."
  else
    out[#out + 1] = "No room to make by merging or moving."
  end
  if r.gray.slots > 0 then out[#out + 1] = "Gray items: " .. plural(r.gray.slots, "slot") .. ", worth " .. S.Money(r.gray.value) .. " at a vendor." end
  if r.questSlots > 0 then out[#out + 1] = "Quest items: " .. plural(r.questSlots, "slot") .. "." end
  if r.unusedSlots > 0 then out[#out + 1] = "Trade goods none of your professions uses: " .. plural(r.unusedSlots, "slot") .. "." end
  if r.loading > 0 then out[#out + 1] = plural(r.loading, "item") .. " still loading; counted once the game knows them." end
  if not r.ok then out[#out + 1] = "Some slots could not be read; the numbers may be low." end
  return out
end

-- Detail sections: { { title, lines } }
function S.DetailSections(r)
  local out = {}
  if not r then return out end
  local function sec(title, lines) if #lines > 0 then out[#out + 1] = { title = title, lines = lines } end end
  local l = {}
  for _, m in ipairs(r.merges) do
    l[#l + 1] = string.format("%s: %d stacks -> frees %s%s", m.name, m.stacks, plural(m.saves, "slot"), m.intoSpecial and " (some into its stack in a special bag)" or "")
  end
  sec("Merge partial stacks", l)
  l = {}
  for _, m in ipairs(r.moves) do l[#l + 1] = string.format("%s -> %s: %s", m.name, m.to, plural(m.slots, "slot")) end
  sec("Move into a special bag with room", l)
  l = {}
  for _, e in ipairs(r.gray.list) do l[#l + 1] = string.format("%s: %s, %s", e.name, plural(e.slots, "slot"), S.Money(e.value)) end
  sec("Gray items (sell at any vendor)", l)
  l = {}
  local q = r.quest
  for _, e in ipairs(q.needed) do l[#l + 1] = e.name .. ": still needed for " .. (e.title or "a quest") end
  for _, e in ipairs(q.done) do l[#l + 1] = e.name .. ": collected for " .. (e.title or "a quest") .. ", keep it until you turn in" end
  for _, e in ipairs(q.starts) do l[#l + 1] = e.name .. ": starts a quest you have not taken" end
  for _, e in ipairs(q.tool) do l[#l + 1] = e.name .. ": a quest item you use (Use: effect)" end
  for _, e in ipairs(q.unnamed) do l[#l + 1] = e.name .. ": no quest objective in your log names it (it may be a delivery for a quest you have, or for one you have not taken yet)" end
  for _, e in ipairs(q.unknown) do l[#l + 1] = e.name .. ": quest log not read yet" end
  sec("Quest items", l)
  l = {}
  for _, u in ipairs(r.unused) do
    local alts = S.AltUsers(u.users)
    l[#l + 1] = string.format("%s x%d (%s)%s", u.name, u.count, plural(u.slots, "slot"), #alts > 0 and (" - used by " .. table.concat(alts, ", ")) or " - bank, mail or sell")
  end
  sec("Trade goods none of your professions uses", l)
  return out
end

-- Tooltip lines for an item, from the live bags (re-read when they changed). None in combat.
function S.ItemTooltipLines(id)
  id = num(id)
  if not id or not db or not db.opts.tooltip or S.Paused() or inCombat() then return nil end
  local info = S.ItemInfo(id)
  if not info or not info.loaded then return nil end
  local _, model = S.Report()
  if not model then return nil end
  local out = {}
  local room = S.RoomFor(id, model)
  local fits = {}
  local anySpecial = false
  for _, b in ipairs(model.bags) do
    if b.kind ~= "general" then
      anySpecial = true
      if S.Fits(info, b) == true then fits[#fits + 1] = b.name .. " (" .. b.free .. " free)" end
    end
  end
  local head = "Stowwise: room for " .. (room or "?") .. " more"
  if #fits > 0 then head = head .. "; goes in " .. table.concat(fits, ", ")
  elseif anySpecial and not (info.classID and S.CONTAINER_CLASS[info.classID]) then head = head .. "; general bags only" end
  out[#out + 1] = head
  if info.reagent == true and not S.ReagentBagID() then
    -- nothing: no reagent bag slot on this client
  elseif info.reagent == true then
    local hasReagentBag = false
    for _, b in ipairs(model.bags) do if b.kind == "reagent" then hasReagentBag = true end end
    if not hasReagentBag then out[#out + 1] = "Crafting reagent: a reagent bag would take it." end
  end
  local inBags = false
  local qitem
  for _, it in ipairs(model.items) do if it.id == id then inBags = true; if it.quest then qitem = it end end end
  if S.IsQuestItem({ quest = qitem and qitem.quest }, info) then
    local kind, title = S.QuestKind({ quest = qitem and qitem.quest }, info, S.Quests())
    local text = ({ needed = "quest item: still needed for " .. (title or "a quest"), done = "quest item: collected for " .. (title or "a quest") .. ", keep until you turn in",
      starts = "starts a quest you have not taken", tool = "quest item you use (Use: effect)",
      unnamed = inBags and "quest item: no quest objective in your log names it" or nil })[kind]
    if text then out[#out + 1] = text end
  end
  local users = S.TradeUsers(info)
  if users and session.profs and not S.UsesTrade(session.profs, users) then
    local alts = S.AltUsers(users)
    out[#out + 1] = "None of your professions uses " .. (S.TRADE_NAMES[info.subClassID] or "this") .. (#alts > 0 and ("; " .. table.concat(alts, ", ") .. " does") or "")
  end
  return out
end

-- Status, sample ----------------------------------------------------------------------------------------------------------------
function S.StatusLine()
  local r = session.report
  local parts = { "v" .. S.VERSION, S.Paused() and "paused on this character" or "on" }
  parts[#parts + 1] = "tooltip " .. (db.opts.tooltip and "on" or "off")
  parts[#parts + 1] = "warning " .. (db.opts.warn and ("at " .. db.opts.warnAt .. " free") or "off")
  parts[#parts + 1] = "mail/bank panel " .. (db.opts.auto and "on" or "off")
  if r then parts[#parts + 1] = r.general.free .. "/" .. r.general.slots .. " general slots free" end
  local n = 0
  for _ in pairs(db.chars) do n = n + 1 end
  parts[#parts + 1] = plural(n, "character") .. " known"
  return table.concat(parts, ", ")
end

function S.SampleLines()
  return {
    "General bags: 3 of 64 free. Herb Pouch (special): 5 of 12 free. Reagent bag (crafting reagents): 9 of 16 free.",
    "You can make 7 slots now: 3 slots by merging stacks, 4 slots by moving items into special bags.",
    "Merge: Linen Cloth 3 stacks -> frees 2 slots. Move: Peacebloom -> Herb Pouch: 2 slots.",
    "Quest items: 5 slots (Crocolisk Meat still needed for Crocolisk Hunting; Torn Note: no quest objective in your log names it).",
    "Trade goods none of your professions uses: Copper Ore x40 (2 slots) - used by Smithy (Blacksmithing).",
    "Inbox: 14 attachments need 9 general slots, after filling your stacks. You have 3 free: 6 stacks will stay in the mail.",
    "Fill pace: 11 slots in 15 minutes; full in about 4 minutes at this pace.",
  }
end

-- Settings, saved variables ------------------------------------------------------------------------------------------------
S.DEFAULTS = { tooltip = true, warn = true, auto = true }
local function posInt(v, max) return type(v) == "number" and v == v and v >= 0 and v <= (max or 1e12) and math.floor(v) or nil end
local function goodTime(v) return type(v) == "number" and v == v and v > 0 and v < 4e9 and v or nil end

local function cleanBank(b)
  if type(b) ~= "table" then return nil end
  local out = { at = goodTime(b.at), free = posInt(b.free, 5000), slots = posInt(b.slots, 5000), specials = {}, items = {} }
  if not out.free or not out.slots or out.free > out.slots then return nil end
  for i, s in ipairs(type(b.specials) == "table" and b.specials or {}) do
    if i > 12 then break end
    if type(s) == "table" and posInt(s.free, 500) and posInt(s.slots, 500) then
      out.specials[#out.specials + 1] = { name = clip(s.name, S.MAX_NAME) or "bag", free = posInt(s.free, 500), slots = posInt(s.slots, 500) }
    end
  end
  local n = 0
  for id, e in pairs(type(b.items) == "table" and b.items or {}) do
    if n >= S.MAX_BANK_ITEMS then break end
    if type(id) == "number" and id == math.floor(id) and id > 0 and type(e) == "table" and posInt(e.n, 1e6) then
      out.items[id] = { n = posInt(e.n, 1e6), room = posInt(e.room, 1e6) or 0 }
      n = n + 1
    end
  end
  return out
end

function S.Init()
  StowwiseDB = type(StowwiseDB) == "table" and StowwiseDB or {}
  db = StowwiseDB
  local o = type(db.opts) == "table" and db.opts or {}
  db.opts = {}
  for k, v in pairs(S.DEFAULTS) do
    if type(o[k]) == "boolean" then db.opts[k] = o[k] else db.opts[k] = v end
  end
  local w = posInt(o.warnAt, 40)
  db.opts.warnAt = (w and w >= 0) and w or S.WARN_FREE
  local chars = type(db.chars) == "table" and db.chars or {}
  db.chars = {}
  local order = {}
  for k, v in pairs(chars) do
    if type(k) == "string" and #k <= 100 and k:find("-", 1, true) and type(v) == "table" then order[#order + 1] = k end
  end
  local function seen(k) return goodTime(chars[k].at) or 0 end
  table.sort(order, function(a, b) if seen(a) ~= seen(b) then return seen(a) > seen(b) end return a < b end)
  for i, k in ipairs(order) do
    if i > S.MAX_CHARS then break end
    local v = chars[k]
    local c = { at = goodTime(v.at), faction = (v.faction == "Alliance" or v.faction == "Horde") and v.faction or nil, profs = nil }
    if type(v.profs) == "table" then
      c.profs = {}
      for _, p in ipairs(v.profs) do if type(p) == "number" and S.PROF[p] and #c.profs < 12 then c.profs[#c.profs + 1] = p end end
    end
    c.bank = cleanBank(v.bank)
    db.chars[k] = c
  end
  for k in pairs(db) do if k ~= "opts" and k ~= "chars" then db[k] = nil end end
  StowwiseCharDB = type(StowwiseCharDB) == "table" and StowwiseCharDB or {}
  me = StowwiseCharDB
  for k in pairs(me) do if k ~= "paused" then me[k] = nil end end
  if me.paused ~= true then me.paused = nil end
  S.db, S.me = db, me
end

function S.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if S.HideAll then S.HideAll() end
    say("paused on this character: no window, panels, tooltip lines or warnings. /stow on to resume.")
  else
    say("on.")
    S.RequestScan()
  end
  S.Changed("paused")
end

function S.OnCombat(on)
  session.combat = on
  if on then
    if S.HideAll then S.HideAll(true) end
  elseif session.dirty then
    S.RequestScan()
  end
  S.Changed("combat")
end

-- Service windows ------------------------------------------------------------------------------------------------------------
function S.SetOpen(what, isOpen)
  local was = session.open[what] == true
  session.open[what] = isOpen and true or nil
  if was ~= (isOpen and true or false) then session.paceBlocked = true end
end

function S.OnMail(isOpen)
  S.SetOpen("mail", isOpen)
  session.mailOpen = isOpen and true or false
  session.inboxDirty = true
  if not isOpen then session.inbox = nil end
  if isOpen then S.RequestScan() end
  S.Changed(isOpen and "mailOpen" or "mailClosed")
end

function S.OnBank(isOpen)
  S.SetOpen("bank", isOpen)
  session.bankOpen = isOpen and true or false
  if isOpen then
    S.ScanBank()
    S.RequestScan()
  else
    session.bankRetry = nil   -- the bank can only be read while open
  end
  S.Changed(isOpen and "bankOpen" or "bankClosed")
end

function S.InboxPlanNow()
  local _, model = S.Report()
  if not model then return nil end
  return S.InboxPlan(model)
end

-- Slash -------------------------------------------------------------------------------------------------------------------------
S.HELP = {
  "/stow - the window: free slots, room you can make, quest items, mail and bank",
  "/stow list - the same summary in chat   /stow mail - does the inbox fit?   /stow bank - bank room",
  "/stow pace - how fast your bags fill   /stow warn on|off|<free slots>   /stow tooltip on|off",
  "/stow auto on|off - the small panel at the mailbox and bank",
  "/stow forget <character>   /stow status   /stow test - a sample",
  "/stow off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function S.ChatSummary()
  local r = S.Report()
  if not r then say("bags not read yet (after combat).") return end
  for _, l in ipairs(S.SummaryLines(r)) do say(l) end
  for _, s in ipairs(S.DetailSections(r)) do
    say(s.title .. ": " .. table.concat(s.lines, "; ", 1, math.min(#s.lines, 4)) .. (#s.lines > 4 and "; ..." or ""))
  end
end

function S.Slash(input)
  if not me or not db then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then S.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then S.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(S.HELP) do say(l) end
  elseif cmd == "status" then say(S.StatusLine())
  elseif cmd == "test" then
    say("sample (nothing is read or stored):")
    for _, l in ipairs(S.SampleLines()) do say(l) end
  elseif S.Paused() then say("paused - /stow on to resume")
  elseif cmd == "" or cmd == "show" then
    if S.Toggle then S.Toggle() else S.ChatSummary() end
  elseif cmd == "list" then
    if inCombat() then say("after combat."); return end
    S.ChatSummary()
  elseif cmd == "mail" then
    if inCombat() then say("after combat."); return end
    if not session.mailOpen then say("open a mailbox first; Stowwise reads the inbox only while it is open."); return end
    local plan = S.InboxPlanNow()
    if not plan then say("bags not read yet."); return end
    for _, l in ipairs(S.InboxText(plan)) do say(l) end
  elseif cmd == "bank" then
    if inCombat() then say("after combat."); return end
    local r = S.Report()
    for _, l in ipairs(S.BankText(r, S.MyBank(), session.bankOpen)) do say(l) end
  elseif cmd == "pace" then
    local r = session.report
    say(S.PaceText(r and r.general.free, clockNow()))
  elseif cmd == "warn" then
    local n = larg:match("^%d+$") and tonumber(larg)
    if n then
      if n > 40 then say("usage: /stow warn on|off|<0-40 free slots>"); return end
      db.opts.warnAt, db.opts.warn = n, true
      session.warned = false
      say("warning on, at " .. plural(n, "free slot") .. " or fewer when the bags fill within " .. S.WARN_MINUTES .. " minutes.")
    else
      db.opts.warn = onOff(larg, db.opts.warn)
      session.warned = false
      say("warning " .. (db.opts.warn and "on" or "off") .. ".")
    end
    S.Changed("opts")
  elseif cmd == "tooltip" or cmd == "auto" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say((cmd == "auto" and "mail/bank panel" or "tooltip") .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    S.Changed("opts")
  elseif cmd == "forget" then
    if arg == "" then say("usage: /stow forget <character>"); return end
    local target
    for key in pairs(db.chars) do
      if key:lower() == larg or S.ShortName(key):lower() == larg then target = key end
    end
    if not target then say("no character called " .. arg .. ".")
    elseif target == session.key then say("that is the character you are playing.")
    else db.chars[target] = nil; say(target .. " forgotten."); S.Changed("data") end
  else
    for _, l in ipairs(S.HELP) do say(l) end
  end
end

-- "/stow" only if no other addon uses it; "/stowwise" always.
function S.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "STOWWISE" then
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
  SLASH_STOWWISE1 = "/stowwise"
  if claim and SLASH_STOWWISE2 == nil and not S.SlashTaken("/stow") then SLASH_STOWWISE2 = "/stow" end
  SlashCmdList.STOWWISE = S.Slash
end

-- Event frame ---------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
S.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "BAG_UPDATE_DELAYED",
  "BAG_CONTAINER_UPDATE", "QUEST_LOG_UPDATE", "SKILL_LINES_CHANGED", "MAIL_SHOW", "MAIL_INBOX_UPDATE", "MAIL_CLOSED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "MERCHANT_SHOW", "MERCHANT_CLOSED", "TRADE_SHOW",
  "TRADE_CLOSED", "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "GET_ITEM_INFO_RECEIVED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local SERVICE = { MERCHANT_SHOW = "merchant", MERCHANT_CLOSED = "merchant", TRADE_SHOW = "trade", TRADE_CLOSED = "trade",
  AUCTION_HOUSE_SHOW = "auction", AUCTION_HOUSE_CLOSED = "auction" }

function S.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Stowwise" then return end
    S.Init()
    S.RegisterSlash()
    if S.InitUI then S.InitUI() end
    return
  end
  if not me then return end
  -- the combat flag first, so nothing below runs as if out of combat
  if event == "PLAYER_REGEN_DISABLED" then S.OnCombat(true); return end
  if event == "PLAYER_REGEN_ENABLED" then S.OnCombat(false); return end
  if event == "PLAYER_LOGIN" then
    session.combat = (InCombatLockdown and InCombatLockdown()) and true or false
    session.loginAt = clockNow()
    session.key = S.CharKey()
    S.RegisterSlash(true)   -- every addon is loaded now: claim /stow if it is still free
    S.UpdateChar()
    session.dirty = true    -- the first read waits for the first bag event or a request: a quiet login
    return
  end
  if event == "BAG_UPDATE_DELAYED" or event == "BAG_CONTAINER_UPDATE" then
    if session.bankOpen then S.ScanBank() end
    S.RequestScan()
    if session.mailOpen then session.inboxDirty = true end
    return
  end
  if event == "PLAYERBANKSLOTS_CHANGED" then if session.bankOpen then S.ScanBank(); S.Changed("bank") end; return end
  if event == "QUEST_LOG_UPDATE" then
    session.questLogSeen = true
    session.questsDirty = true
    session.dirty = true
    -- the report is rebuilt only when someone looks (window, tooltip, panel): the quest log updates often, so an
    -- open window or panel is redrawn through the same short delay as a bag change, not on every update
    if (S.IsShown and S.IsShown()) or (S.PanelShown and S.PanelShown()) then S.RequestScan() end
    return
  end
  if event == "SKILL_LINES_CHANGED" then session.skillsSeen = true; S.UpdateChar(); session.dirty = true; return end
  if event == "MAIL_SHOW" then S.OnMail(true); return end
  if event == "MAIL_CLOSED" then if session.mailOpen then S.OnMail(false) end; return end
  if event == "MAIL_INBOX_UPDATE" then
    if session.mailOpen then S.InboxChanged() end
    return
  end
  if event == "BANKFRAME_OPENED" then S.OnBank(true); return end
  if event == "BANKFRAME_CLOSED" then if session.bankOpen then S.OnBank(false) end; return end
  if SERVICE[event] then
    S.SetOpen(SERVICE[event], event:find("SHOW", 1, true) ~= nil)
    return
  end
  if event == "GET_ITEM_INFO_RECEIVED" then
    -- an item finished loading: read again once, shortly, if anything was waiting for it
    -- (an item in a special bag or a mail attachment counts too, not only general-bag items)
    local r = session.report
    if (r and r.loading > 0) or session.bankRetry or session.infoWaiting then
      session.infoWaiting = nil
      if session.bankOpen and session.bankRetry then S.ScanBank() end
      if session.mailOpen then session.inboxDirty = true end
      S.RequestScan()
    end
    return
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(S.OnEvent, ...)
  if not ok and S.debug then say("error: " .. tostring(err)) end
end)
