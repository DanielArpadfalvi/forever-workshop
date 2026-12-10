-- Stancewise: are my warrior abilities on the right stance bars?
-- A warrior's main action bar swaps page with each stance (Battle, Defensive, Berserker), so a newly learned stance
-- starts with an empty bar and an ability placed on the wrong page can never be pressed. Stancewise reads your
-- action bars out of combat and tells you, per stance and per role (tank, arms, fury), which abilities are missing,
-- which have no key, and which sit on a stance where they cannot be used. It learns from your own successful casts
-- when Forever lets an ability work in more stances than the classic rules. Nothing is placed or cast for you:
-- clicking a missing ability in the window (out of combat) only puts it on your cursor to drop on the bar.
Stancewise = {}
local S = Stancewise
S.VERSION = "0.1.2"
S.MAX_LINES = 3          -- chat lines per notice burst

-- The three stances, their spell IDs (names come from the client, so any language works) and their action pages.
S.STANCES = { "battle", "defensive", "berserker" }
S.STANCE = {
  battle = { id = 2457, offset = 1, first = 73, label = "Battle" },
  defensive = { id = 71, offset = 2, first = 85, label = "Defensive" },
  berserker = { id = 2458, offset = 3, first = 97, label = "Berserker" },
}
S.ROLES = { "tank", "arms", "fury" }
S.ROLE_HOME = { tank = "defensive", arms = "battle", fury = "berserker" }
S.ROLE_LABEL = { tank = "Tank", arms = "Arms", fury = "Fury" }

-- Warrior abilities: rank-1 spell ID, stances it works in (nil = any), needs a shield, importance per role
-- (2 = core, 1 = useful, nil = not needed). Classic rules; casts in other stances are learned on top (S.Learn).
local B, D, Z = "battle", "defensive", "berserker"
S.ABILITIES = {
  { key = "charge", id = 100, st = { B }, tank = 1, arms = 2, fury = 2 },
  { key = "overpower", id = 7384, st = { B }, arms = 2, fury = 1 },
  { key = "mockingblow", id = 694, st = { B }, tank = 1 },
  { key = "thunderclap", id = 6343, st = { B }, tank = 1, arms = 1 },
  { key = "sweeping", id = 12292, st = { B }, arms = 2 },
  { key = "retaliation", id = 20230, st = { B }, arms = 1, fury = 1 },
  { key = "rend", id = 772, st = { B, D }, arms = 1 },
  { key = "shieldbash", id = 72, st = { B, D }, shield = true, tank = 2 },
  { key = "execute", id = 5308, st = { B, Z }, arms = 2, fury = 2 },
  { key = "hamstring", id = 1715, st = { B, Z }, arms = 1, fury = 1 },
  { key = "taunt", id = 355, st = { D }, tank = 2 },
  { key = "revenge", id = 6572, st = { D }, tank = 2 },
  { key = "shieldblock", id = 2565, st = { D }, shield = true, tank = 2 },
  { key = "shieldwall", id = 871, st = { D }, shield = true, tank = 2 },
  { key = "disarm", id = 676, st = { D }, tank = 1 },
  { key = "intercept", id = 20252, st = { Z }, arms = 1, fury = 2 },
  { key = "whirlwind", id = 1680, st = { Z }, arms = 1, fury = 2 },
  { key = "pummel", id = 6552, st = { Z }, arms = 1, fury = 2 },
  { key = "berserkerrage", id = 18499, st = { Z }, tank = 1, arms = 1, fury = 2 },
  { key = "recklessness", id = 1719, st = { Z }, arms = 1, fury = 1 },
  { key = "heroicstrike", id = 78, tank = 2, arms = 2, fury = 2 },
  { key = "sunder", id = 7386, tank = 2, arms = 1, fury = 1 },
  { key = "battleshout", id = 6673, tank = 2, arms = 2, fury = 2 },
  { key = "bloodrage", id = 2687, tank = 2, arms = 2, fury = 2 },
  { key = "demoshout", id = 1160, tank = 2, arms = 1, fury = 1 },
  { key = "cleave", id = 845, tank = 1, arms = 1, fury = 1 },
  { key = "challengingshout", id = 1161, tank = 2 },
  { key = "intimidatingshout", id = 5246, tank = 1, arms = 1, fury = 1 },
  { key = "shieldslam", id = 23922, shield = true, tank = 2 },
  { key = "laststand", id = 12975, tank = 1 },
  { key = "concussion", id = 12809, tank = 1 },
  { key = "mortalstrike", id = 12294, arms = 2 },
  { key = "slam", id = 1464, arms = 1 },
  { key = "deathwish", id = 12328, arms = 1, fury = 1 },
  { key = "bloodthirst", id = 23881, fury = 2 },
  { key = "piercinghowl", id = 12323, fury = 1 },
}
S.BY_KEY = {}
for i, a in ipairs(S.ABILITIES) do a.order = i; S.BY_KEY[a.key] = a end

-- Action slots that are not stance pages: slot range, binding command, the default UI frame that shows them.
S.GLOBAL_BARS = {
  { first = 25, cmd = "MULTIACTIONBAR3BUTTON", frame = "MultiBarRight" },
  { first = 37, cmd = "MULTIACTIONBAR4BUTTON", frame = "MultiBarLeft" },
  { first = 49, cmd = "MULTIACTIONBAR2BUTTON", frame = "MultiBarBottomRight" },
  { first = 61, cmd = "MULTIACTIONBAR1BUTTON", frame = "MultiBarBottomLeft" },
  { first = 145, cmd = "MULTIACTIONBAR5BUTTON", frame = "MultiBar5" },
  { first = 157, cmd = "MULTIACTIONBAR6BUTTON", frame = "MultiBar6" },
  { first = 169, cmd = "MULTIACTIONBAR7BUTTON", frame = "MultiBar7" },
}
S.BAR_ADDONS = { "Bartender4", "Dominos", "ElvUI", "ButtonForge" }

local defaults = { warn = true, auto = true, sound = false }
local cdefaults = { role = "auto" }
local queue, queued = {}, {}
local atTrainer, trainerNew = false, false

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc69b6dStancewise|r " .. msg) end
S.say = say

local function secret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
S.secret = secret

local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end
S.InCombat = inCombat

-- ---------------------------------------------------------------- API wrappers (old globals and C_ namespaces)
function S.SpellName(id)
  if type(id) ~= "number" then return nil end
  local okk, name
  if C_Spell and C_Spell.GetSpellName then okk, name = pcall(C_Spell.GetSpellName, id)
  elseif GetSpellInfo then okk, name = pcall(GetSpellInfo, id)
  else return nil end
  if not okk or secret(name) or type(name) ~= "string" or name == "" then return nil end
  return name
end

function S.SpellIcon(id)
  local okk, a, b, c
  if C_Spell and C_Spell.GetSpellInfo then
    okk, a = pcall(C_Spell.GetSpellInfo, id)
    if okk and type(a) == "table" and not secret(a.iconID) then return a.iconID end
  elseif GetSpellInfo then
    okk, a, b, c = pcall(GetSpellInfo, id)
    if okk and not secret(c) then return c end
  end
  return nil
end

-- Spellbook: localized name -> highest spell ID seen (the book lists ranks in order).
function S.SpellBook()
  local out = {}
  local function add(name, id)
    if type(name) == "string" and not secret(name, id) then out[name] = (type(id) == "number" and id) or out[name] or true end
  end
  local okk = pcall(function()
    if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then
      local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
      for t = 1, C_SpellBook.GetNumSpellBookSkillLines() or 0 do
        local info = C_SpellBook.GetSpellBookSkillLineInfo(t)
        if info and not secret(info.itemIndexOffset, info.numSpellBookItems) then
          for i = (info.itemIndexOffset or 0) + 1, (info.itemIndexOffset or 0) + (info.numSpellBookItems or 0) do
            local name = C_SpellBook.GetSpellBookItemName(i, bank)
            local item = C_SpellBook.GetSpellBookItemInfo and C_SpellBook.GetSpellBookItemInfo(i, bank)
            local id = type(item) == "table" and (item.spellID or item.actionID) or nil
            add(name, id)
          end
        end
      end
    elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName then
      for t = 1, GetNumSpellTabs() or 0 do
        local _, _, offset, num = GetSpellTabInfo(t)
        if not secret(offset, num) then
          for i = (offset or 0) + 1, (offset or 0) + (num or 0) do
            local name = GetSpellBookItemName(i, "spell")
            local id
            if GetSpellBookItemInfo then local _, sid = GetSpellBookItemInfo(i, "spell"); id = sid end
            add(name, id)
          end
        end
      end
    end
  end)
  if not okk then return {} end
  return out
end

-- What the player knows: ability keys (with their localized name and best spell ID) and stances.
function S.Known()
  local book = S.SpellBook()
  local res = { abilities = {}, stances = {}, names = {} }
  for _, a in ipairs(S.ABILITIES) do
    local name = S.SpellName(a.id)
    if name then
      res.names[name] = a.key
      if book[name] then res.abilities[a.key] = { name = name, id = type(book[name]) == "number" and book[name] or a.id } end
    end
  end
  for _, st in ipairs(S.STANCES) do
    local name = S.SpellName(S.STANCE[st].id)
    if name and book[name] then res.stances[st] = true end
  end
  return res
end

-- The stance you are in now (nil when unknown or in none).
-- The 12.x engine moved GetBonusBarOffset / HasAction into C_ActionBar (the globals are gone since 12.0.0).
local function bonusBarOffsetFn() return (C_ActionBar and C_ActionBar.GetBonusBarOffset) or GetBonusBarOffset end
local function hasActionFn() return (C_ActionBar and C_ActionBar.HasAction) or HasAction end

function S.CurrentStance()
  local f = bonusBarOffsetFn()
  if not f then return nil end
  local okk, off = pcall(f)
  if not okk or secret(off) or type(off) ~= "number" then return nil end
  for _, st in ipairs(S.STANCES) do if S.STANCE[st].offset == off then return st end end
  return nil
end

local function isLoaded(name)
  local f = (C_AddOns and C_AddOns.IsAddOnLoaded) or IsAddOnLoaded
  if not f then return false end
  local okk, r = pcall(f, name)
  return okk and r == true or (okk and r == 1)
end

function S.CustomBars()
  for _, n in ipairs(S.BAR_ADDONS) do if isLoaded(n) then return n end end
  return nil
end

-- Where a slot can be pressed from: a stance key, "all" (a bar that does not swap), or nil (not reachable).
-- Second value: the binding command for the slot's button.
function S.SlotPlace(slot, custom)
  for _, st in ipairs(S.STANCES) do
    local first = S.STANCE[st].first
    if slot >= first and slot < first + 12 then return st, "ACTIONBUTTON" .. (slot - first + 1) end
  end
  for _, bar in ipairs(S.GLOBAL_BARS) do
    if slot >= bar.first and slot < bar.first + 12 then
      local cmd = bar.cmd .. (slot - bar.first + 1)
      if custom then return "all", cmd end
      local f = _G[bar.frame]
      if type(f) == "table" and f.IsShown then
        local okk, shown = pcall(f.IsShown, f)
        if okk and not secret(shown) and not shown then return nil, cmd end
      end
      return "all", cmd
    end
  end
  if slot >= 1 and slot <= 12 then return "none", "ACTIONBUTTON" .. slot end
  return nil
end

-- Spell name behind an action slot: a spell, or the spell a macro shows (counts as a deliberate stance macro).
function S.SlotSpell(slot)
  if not GetActionInfo then return nil end
  local okk, kind, id = pcall(GetActionInfo, slot)
  if not okk or secret(kind, id) then return nil end
  if kind == "spell" then return S.SpellName(id), "spell" end
  if kind == "macro" and GetMacroSpell then
    local ok2, a = pcall(GetMacroSpell, id)
    if not ok2 or secret(a) then return nil end
    if type(a) == "number" then return S.SpellName(a), "macro" end
    if type(a) == "string" then return a, "macro" end
  end
  return nil
end

function S.SlotKey(slot)
  if not GetBindingKey then return nil end
  local _, cmd = S.SlotPlace(slot, true)
  if not cmd then return nil end
  local okk, key = pcall(GetBindingKey, cmd)
  if okk and type(key) == "string" and not secret(key) and key ~= "" then return key end
  return nil
end

-- Every warrior ability on the bars: { slot, key, place, kind }.
function S.ReadBars(known)
  local custom = S.CustomBars()
  local out, pages = {}, { battle = 0, defensive = 0, berserker = 0 }
  local function check(slot)
    local hasOk, has = true, true
    local hasFn = hasActionFn()
    if hasFn then hasOk, has = pcall(hasFn, slot) end
    if not hasOk or secret(has) or not has then return end
    local place = S.SlotPlace(slot, custom)
    if pages[place] then pages[place] = pages[place] + 1 end
    local name, kind = S.SlotSpell(slot)
    local key = name and known.names[name]
    if key then out[#out + 1] = { slot = slot, key = key, place = place, kind = kind } end
  end
  for slot = 1, 108 do check(slot) end
  for slot = 145, 180 do check(slot) end
  return out, pages, custom
end

-- ---------------------------------------------------------------- the audit
function S.Usable(key)
  local a = S.BY_KEY[key]
  if not a or not a.st then return nil end
  local set = {}
  for _, st in ipairs(a.st) do set[st] = true end
  local learned = S.cdb and S.cdb.learned and S.cdb.learned[key]
  if learned then for st in pairs(learned) do set[st] = true end end
  return set
end

function S.UsableIn(key, st)
  local set = S.Usable(key)
  return set == nil or set[st] == true
end

-- Stances an ability must be reachable from for a role: its home stance when it works there, otherwise every
-- stance it works in (Overpower for fury: Battle). Only stances the player knows.
function S.Needed(key, role, stances)
  local home = S.ROLE_HOME[role]
  local set = S.Usable(key)
  local out = {}
  if home and stances[home] and (set == nil or set[home]) then out[#out + 1] = home; return out end
  if set == nil then
    -- works anywhere but the home stance is not learned yet: wherever you are
    for _, st in ipairs(S.STANCES) do if stances[st] then out[#out + 1] = st; return out end end
    return out
  end
  for _, st in ipairs(S.STANCES) do if set[st] and stances[st] then out[#out + 1] = st end end
  return out
end

-- The role in use: the saved one, or for "auto" the stance you are in now (last one seen out of combat).
function S.Role()
  local r = S.cdb and S.cdb.role
  if r and S.ROLE_HOME[r] then return r end
  local cur = S.CurrentStance() or (S.cdb and S.cdb.lastStance)
  if cur == "defensive" then return "tank" elseif cur == "berserker" then return "fury" end
  return "arms"
end

-- Full picture for a role. Per stance: rows { key, name, status, slot, imp } with status
-- ok (reachable and bound), nokey (reachable, no key bound), missing, misplaced (on this page, cannot be used here).
function S.Audit(role, known, bars)
  role = role or S.Role()
  known = known or S.Known()
  local pages, custom
  if not bars then bars, pages, custom = S.ReadBars(known) end
  pages = pages or { battle = 0, defensive = 0, berserker = 0 }
  local res = { role = role, stances = {}, missing = 0, misplaced = 0, nokey = 0, unplaced = {}, custom = custom,
    pages = pages, known = known }
  local ignored = (S.cdb and S.cdb.ignore) or {}
  local reach, onAny = {}, {}
  for _, p in ipairs(bars) do
    onAny[p.key] = true
    if p.place then
      reach[p.key] = reach[p.key] or {}
      local list = p.place == "all" and S.STANCES or { p.place }
      for _, st in ipairs(list) do
        local cur = reach[p.key][st]
        -- prefer a bound slot when the ability is on more than one button
        if not cur or (not cur.bound and S.SlotKey(p.slot)) then reach[p.key][st] = { slot = p.slot, bound = S.SlotKey(p.slot) } end
      end
    end
  end
  for _, st in ipairs(S.STANCES) do res.stances[st] = { known = known.stances[st] == true, rows = {} } end
  for _, a in ipairs(S.ABILITIES) do
    local k = known.abilities[a.key]
    local imp = a[role]
    if k and imp and not ignored[a.key] then
      for _, st in ipairs(S.Needed(a.key, role, known.stances)) do
        local r = reach[a.key] and reach[a.key][st]
        local status = "missing"
        if r then status = (r.bound or custom or not GetBindingKey) and "ok" or "nokey" end
        local row = { key = a.key, name = k.name, id = k.id, status = status, slot = r and r.slot, imp = imp, bind = r and r.bound }
        table.insert(res.stances[st].rows, row)
        if status == "missing" then res.missing = res.missing + 1 elseif status == "nokey" and imp >= 2 then res.nokey = res.nokey + 1 end
      end
    end
    if k and not onAny[a.key] and not ignored[a.key] then res.unplaced[#res.unplaced + 1] = a.key end
  end
  -- plain spells on a stance page where they do not work (macros may switch stance themselves: not flagged)
  for _, p in ipairs(bars) do
    if p.kind == "spell" and S.STANCE[p.place] and known.stances[p.place] and not S.UsableIn(p.key, p.place) and not ignored[p.key] then
      local k = known.abilities[p.key]
      table.insert(res.stances[p.place].rows, { key = p.key, name = k and k.name or S.SpellName(S.BY_KEY[p.key].id) or p.key,
        id = k and k.id or S.BY_KEY[p.key].id, status = "misplaced", slot = p.slot, imp = 0 })
      res.misplaced = res.misplaced + 1
    end
  end
  local RANK = { missing = 1, misplaced = 2, nokey = 3, ok = 4 }
  for _, st in ipairs(S.STANCES) do
    table.sort(res.stances[st].rows, function(x, y)
      if RANK[x.status] ~= RANK[y.status] then return RANK[x.status] < RANK[y.status] end
      if x.imp ~= y.imp then return x.imp > y.imp end
      return S.BY_KEY[x.key].order < S.BY_KEY[y.key].order
    end)
  end
  return res
end

-- A short fingerprint of the problems, so a closed window does not reopen for the same ones.
function S.Signature(res)
  local parts = {}
  for _, st in ipairs(S.STANCES) do
    for _, r in ipairs(res.stances[st].rows) do
      if r.status == "missing" or r.status == "misplaced" then parts[#parts + 1] = st .. ":" .. r.key .. ":" .. r.status end
    end
  end
  table.sort(parts)
  return table.concat(parts, ",")
end

-- ---------------------------------------------------------------- shield loadout (for the window's footer)
local function equipLoc(link)
  if type(link) ~= "string" or secret(link) then return nil end
  local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if f then
    local okk, _, _, _, loc = pcall(f, link)
    if okk and not secret(loc) then return loc end
  end
  local g = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if g then
    local okk, _, _, _, _, _, _, _, _, loc = pcall(g, link)
    if okk and not secret(loc) then return loc end
  end
  return nil
end
S.EquipLoc = equipLoc

local function bagLinks()
  local out = {}
  pcall(function()
    for bag = 0, 4 do
      local n = (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerNumSlots(bag))
        or (GetContainerNumSlots and GetContainerNumSlots(bag)) or 0
      for slot = 1, n do
        local link
        if C_Container and C_Container.GetContainerItemLink then link = C_Container.GetContainerItemLink(bag, slot)
        elseif C_Container and C_Container.GetContainerItemInfo then
          local info = C_Container.GetContainerItemInfo(bag, slot); link = info and info.hyperlink
        elseif GetContainerItemLink then link = GetContainerItemLink(bag, slot) end
        if link then out[#out + 1] = link end
      end
    end
  end)
  return out
end

-- "equipped", "bags" or "none"
function S.Shield()
  if GetInventoryItemLink then
    local okk, link = pcall(GetInventoryItemLink, "player", 17)
    if okk and equipLoc(link) == "INVTYPE_SHIELD" then return "equipped" end
  end
  for _, link in ipairs(bagLinks()) do if equipLoc(link) == "INVTYPE_SHIELD" then return "bags" end end
  return "none"
end

-- One line about the shield, or nil when nothing to say.
function S.ShieldNote(res)
  local wants = false
  for _, a in ipairs(S.ABILITIES) do
    if a.shield and res.known.abilities[a.key] and a[res.role] then wants = true end
  end
  if not wants then return nil end
  local s = S.Shield()
  if s == "equipped" then return nil end
  if s == "bags" then return "Shield in your bags, not equipped: Shield Block, Shield Wall and Shield Bash need it on." end
  return "No shield equipped or in your bags: your shield abilities cannot be used."
end

-- ---------------------------------------------------------------- learning from your own casts
function S.Learn(spellID)
  if secret(spellID) or type(spellID) ~= "number" or not S.cdb then return false end
  local name = S.SpellName(spellID)
  if not name then return false end
  local key
  for _, a in ipairs(S.ABILITIES) do if S.SpellName(a.id) == name then key = a.key; break end end
  if not key then return false end
  local st = S.CurrentStance()
  if not st or S.UsableIn(key, st) then return false end
  S.cdb.learned = S.cdb.learned or {}
  S.cdb.learned[key] = S.cdb.learned[key] or {}
  S.cdb.learned[key][st] = true
  return true
end

-- ---------------------------------------------------------------- notices
function S.IsPaused() return S.cdb ~= nil and S.cdb.paused == true end

local function push(id, msg)
  if queued[id] then return end
  queued[id] = true
  queue[#queue + 1] = { id = id, msg = msg }
end

-- Compares what you know now with what you knew; new abilities that are not on their bar, and new stances with an
-- empty page, become one line each (shown out of combat). The first run only remembers.
function S.CheckNew(noFlush)
  if not S.cdb or S.IsPaused() then return 0 end
  local known = S.Known()
  local before = S.cdb.known
  local now = { abilities = {}, stances = {} }
  for k in pairs(known.abilities) do now.abilities[k] = true end
  for k in pairs(known.stances) do now.stances[k] = true end
  -- an empty read (spellbook not loaded yet) never overwrites what we knew
  if next(now.abilities) == nil and next(now.stances) == nil then return 0 end
  S.cdb.known = now
  if not before then return 0 end
  local res = S.Audit(nil, known)
  local added = 0
  for _, st in ipairs(S.STANCES) do
    if now.stances[st] and not (before.stances or {})[st] and (res.pages[st] or 0) == 0 then
      push("stance:" .. st, string.format("You learned %s: it has its own action bar, and it is empty. |cffffd060/stance|r shows what to put on it.",
        S.SpellName(S.STANCE[st].id) or (S.STANCE[st].label .. " Stance")))
      added = added + 1
    end
  end
  for _, a in ipairs(S.ABILITIES) do
    if now.abilities[a.key] and not (before.abilities or {})[a.key] then
      local where = {}
      for _, st in ipairs(S.STANCES) do
        for _, r in ipairs(res.stances[st].rows) do
          if r.key == a.key and r.status == "missing" and not queued["stance:" .. st] then where[#where + 1] = S.STANCE[st].label end
        end
      end
      if #where > 0 then
        push("new:" .. a.key, string.format("New ability |cffffffff%s|r is not on your %s bar yet. |cffffd060/stance|r to place it.",
          known.abilities[a.key].name, table.concat(where, " or ")))
        added = added + 1
      end
    end
  end
  if added > 0 and atTrainer then trainerNew = true end
  -- at a trainer with auto-open on, the window opens when you close the trainer instead of chat lines
  if not noFlush and not (atTrainer and S.db.auto) then S.Flush() end
  return added
end

-- Drops queued lines the player has fixed meanwhile, prints the rest (out of combat, at most S.MAX_LINES).
function S.Flush()
  if #queue == 0 or inCombat() then return 0 end
  if S.IsPaused() or not S.db.warn then queue, queued = {}, {}; return 0 end
  local res = S.Audit()
  local still = {}
  for _, q in ipairs(queue) do
    local kind, what = q.id:match("^(%a+):(.+)$")
    local open = false
    if kind == "stance" then open = (res.pages[what] or 0) == 0
    else
      for _, st in ipairs(S.STANCES) do
        for _, r in ipairs(res.stances[st].rows) do if r.key == what and r.status == "missing" then open = true end end
      end
    end
    if open then still[#still + 1] = q end
  end
  queue, queued = {}, {}
  for i, q in ipairs(still) do
    if i <= S.MAX_LINES then say(q.msg) end
  end
  if #still > S.MAX_LINES then say(string.format("...and %d more. |cffffd060/stance|r lists them.", #still - S.MAX_LINES)) end
  if #still > 0 and S.db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
  return #still
end

function S.QueueSize() return #queue end

-- After a trainer visit that taught something not yet placed: open the window once (out of combat, unless the
-- player closed it on the same problems before, or turned auto off).
function S.MaybeAutoOpen()
  if not trainerNew then return false end
  trainerNew = false
  if S.IsPaused() or not S.db.auto or inCombat() or not S.Show then return false end
  local res = S.Audit()
  local sig = S.Signature(res)
  if sig == "" or sig == S.cdb.closedSig then return false end
  S.Show(true)
  return true
end

-- ---------------------------------------------------------------- chat summary
local STATUS_WORD = { missing = "|cffff6060missing|r", misplaced = "|cffb0b0b0wrong stance|r", nokey = "|cffffd060no key|r" }

function S.Report()
  local res = S.Audit()
  say(string.format("Role: %s%s.", S.ROLE_LABEL[res.role], (S.cdb.role == "auto") and " (from your stance)" or ""))
  local any = false
  for _, st in ipairs(S.STANCES) do
    local s = res.stances[st]
    if s.known then
      local bits = {}
      for _, r in ipairs(s.rows) do
        if r.status ~= "ok" and (r.status ~= "nokey" or r.imp >= 2) then
          bits[#bits + 1] = r.name .. " " .. STATUS_WORD[r.status]
        end
      end
      if #bits > 0 then any = true; say(S.STANCE[st].label .. ": " .. table.concat(bits, ", ")) end
    end
  end
  if not any then say("All set: every ability your role needs is on the right stance bar.") end
  if #res.unplaced > 0 and not any then
    local names = {}
    for _, k in ipairs(res.unplaced) do names[#names + 1] = res.known.abilities[k].name end
    say("Known but on no bar (not needed for this role): " .. table.concat(names, ", "))
  end
  local note = S.ShieldNote(res)
  if note then say(note) end
  if res.custom then say("Bars from " .. res.custom .. ": key checks skipped, every non-stance bar counts as reachable.") end
  return res
end

-- ---------------------------------------------------------------- slash commands
function S.FindAbility(text)
  text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if text == "" then return nil end
  for _, a in ipairs(S.ABILITIES) do
    local name = S.SpellName(a.id)
    if a.key == text or (name and name:lower() == text) then return a.key, name or a.key end
  end
  return nil
end

function S.SetPaused(p)
  S.cdb.paused = p and true or nil
  queue, queued = {}, {}
  if p and S.Hide then S.Hide() end
  if not p then S.CheckNew() end
  say(p and "paused on this character; /stance on to resume." or "on: notices are back.")
end

local function help()
  say("/stance  open or close the stance-bar window  ·  /stance check  summary in chat")
  say("/stance role tank|arms|fury|auto  ·  /stance ignore <ability>  ·  /stance unignore <ability>|all")
  say("/stance warn on|off  new-ability notes  ·  /stance auto on|off  open after a trainer  ·  /stance sound on|off")
  say("/stance forget  clear the stances learned from your casts  ·  /stance off|on  pause or resume on this character")
end

function S.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if not S.active then say("is for warriors; it stays idle on this character."); return end
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then S.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then S.SetPaused(false)
  elseif cmd == "" and S.IsPaused() then say("paused \226\128\147 /stance on to resume")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("not in combat; try again after the fight."); return end
    if S.Toggle then S.Toggle() else S.Report() end
  elseif cmd == "check" or cmd == "status" then S.Report()
  elseif cmd == "role" then
    if larg == "auto" or S.ROLE_HOME[larg] then
      S.cdb.role = larg
      say("Role: " .. (larg == "auto" and ("auto (now " .. S.ROLE_LABEL[S.Role()] .. ", from your stance)") or S.ROLE_LABEL[larg]) .. ".")
      if S.Refresh then S.Refresh() end
    else say("Role is tank, arms, fury or auto, e.g. /stance role tank") end
  elseif cmd == "warn" or cmd == "auto" or cmd == "sound" then
    if larg == "on" or larg == "off" then S.db[cmd] = larg == "on" end
    local what = { warn = "New-ability notes", auto = "Open after a trainer visit", sound = "Sound with notes" }
    say(what[cmd] .. ": " .. (S.db[cmd] and "on" or "off") .. ".")
  elseif cmd == "ignore" or cmd == "unignore" then
    if cmd == "unignore" and larg == "all" then S.cdb.ignore = {}; say("No ignored abilities.")
    else
      local key, name = S.FindAbility(arg)
      if not key then say("Unknown ability \"" .. arg .. "\". Use its name as in your spellbook.")
      else
        S.cdb.ignore[key] = (cmd == "ignore") or nil
        say(name .. (cmd == "ignore" and " ignored: never reported as missing or misplaced." or " checked again."))
      end
    end
    if S.Refresh then S.Refresh() end
  elseif cmd == "forget" then
    S.cdb.learned = {}
    say("Forgot the stances learned from your casts; back to the classic rules.")
    if S.Refresh then S.Refresh() end
  else help() end
end

-- Is a slash command already used by the game or another addon?
function S.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "STANCEWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

-- "/stancewise" always; the short "/stance" only if nothing else uses it (checked at login, see S.Init)
SLASH_STANCEWISE1 = "/stancewise"
SlashCmdList.STANCEWISE = function(msg) S.Slash(msg) end

-- Saved settings are rebuilt from known fields only (a damaged file cannot break the addon).
function S.Sanitize(db, cdb)
  db = type(db) == "table" and db or {}
  cdb = type(cdb) == "table" and cdb or {}
  local out, cout = {}, {}
  for k, v in pairs(defaults) do if type(db[k]) == "boolean" then out[k] = db[k] else out[k] = v end end
  cout.role = (cdb.role == "auto" or S.ROLE_HOME[cdb.role]) and cdb.role or cdefaults.role
  cout.paused = cdb.paused == true or nil
  cout.lastStance = S.STANCE[cdb.lastStance] and cdb.lastStance or nil
  cout.closedSig = (type(cdb.closedSig) == "string" and #cdb.closedSig <= 4000) and cdb.closedSig or nil
  cout.ignore, cout.learned = {}, {}
  if type(cdb.ignore) == "table" then
    for k, v in pairs(cdb.ignore) do if S.BY_KEY[k] and v == true then cout.ignore[k] = true end end
  end
  if type(cdb.learned) == "table" then
    for k, set in pairs(cdb.learned) do
      if S.BY_KEY[k] and type(set) == "table" then
        for st, v in pairs(set) do
          if S.STANCE[st] and v == true then cout.learned[k] = cout.learned[k] or {}; cout.learned[k][st] = true end
        end
      end
    end
  end
  if type(cdb.known) == "table" then
    local kn = { abilities = {}, stances = {} }
    for k, v in pairs(type(cdb.known.abilities) == "table" and cdb.known.abilities or {}) do
      if S.BY_KEY[k] and v == true then kn.abilities[k] = true end
    end
    for k, v in pairs(type(cdb.known.stances) == "table" and cdb.known.stances or {}) do
      if S.STANCE[k] and v == true then kn.stances[k] = true end
    end
    cout.known = kn
  end
  return out, cout
end

-- ---------------------------------------------------------------- events
function S.Init()
  StancewiseDB, StancewiseCharDB = S.Sanitize(StancewiseDB, StancewiseCharDB)
  S.db, S.cdb = StancewiseDB, StancewiseCharDB
  if SLASH_STANCEWISE2 == nil and not S.SlashTaken("/stance") then SLASH_STANCEWISE2 = "/stance" end
  local class
  if UnitClass then local okk, _, c = pcall(UnitClass, "player"); if okk and not secret(c) then class = c end end
  S.active = class == "WARRIOR"
  if not S.active then return end
  for _, e in ipairs(S.EVENTS) do pcall(S.frame.RegisterEvent, S.frame, e) end
end

S.EVENTS = { "SPELLS_CHANGED", "ACTIONBAR_SLOT_CHANGED", "UPDATE_BONUS_ACTIONBAR", "PLAYER_REGEN_ENABLED",
  "PLAYER_REGEN_DISABLED", "UNIT_SPELLCAST_SUCCEEDED", "TRAINER_SHOW", "TRAINER_CLOSED" }

function S.OnEvent(_, e, a1, a2, a3)
  if e == "PLAYER_LOGIN" then S.Init(); if S.active then S.CheckNew() end; return end
  if not S.active or not S.cdb then return end
  if e == "UNIT_SPELLCAST_SUCCEEDED" then
    if not secret(a1) and a1 == "player" then S.Learn(a3) end
    return
  end
  if e == "PLAYER_REGEN_DISABLED" then
    if S.autoOpened and S.Hide then S.Hide() end
    return
  end
  if inCombat() then return end
  if e == "UPDATE_BONUS_ACTIONBAR" then
    local st = S.CurrentStance()
    if st then S.cdb.lastStance = st end
    if S.Refresh then S.Refresh() end
  elseif e == "SPELLS_CHANGED" then S.CheckNew(); if S.Refresh then S.Refresh() end
  elseif e == "ACTIONBAR_SLOT_CHANGED" then if S.Refresh then S.Refresh() end
  elseif e == "PLAYER_REGEN_ENABLED" then S.CheckNew(); S.Flush(); S.MaybeAutoOpen()
  elseif e == "TRAINER_SHOW" then atTrainer = true
  elseif e == "TRAINER_CLOSED" then
    atTrainer = false
    S.CheckNew(true)
    if S.MaybeAutoOpen() then queue, queued = {}, {} end
    S.Flush()
  end
end

S.frame = CreateFrame("Frame")
S.frame:RegisterEvent("PLAYER_LOGIN")
S.frame:SetScript("OnEvent", S.OnEvent)
