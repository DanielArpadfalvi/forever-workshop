-- Formwise: are my druid form bars set up?
-- A druid has a separate action bar for Cat Form, for prowling in Cat Form, for Bear Form and for Moonkin Form. The
-- game never puts a new ability on them, so a Pounce learned at 36 sits in the spellbook, and a Healing Touch left
-- on the bear bar does nothing but print an error. Out of combat Formwise audits each form bar against the
-- abilities you know: what is missing and what can't be used in that form. /forms place fills only empty slots
-- of a form bar, only when you type it or click the button, never in combat. Silent on other classes.
-- Forever client (12.x engine): every read goes through a wrapper with pcall and a secret-value check.
Formwise = {}
local F = Formwise
F.VERSION = "0.1.1"
F.CMD = "/forms"

local function print_(msg)
  -- when another addon owns /forms, every hint names /formwise instead
  if F.CMD ~= "/forms" then msg = msg:gsub("/forms([%s%)%.,])", F.CMD .. "%1"):gsub("/forms$", F.CMD) end
  DEFAULT_CHAT_FRAME:AddMessage("|cffff9a3cFormwise|r " .. msg)
end
F.print = print_

-- ---------------------------------------------------------------------------------------------------------------
-- Safe API access
local function anySecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
F.AnySecret = anySecret

-- Calls f(...) and returns its results, or nothing when f is missing, raises, or returns a hidden value.
local function checked(ok, ...)
  if not ok or anySecret(...) then return end
  return ...
end
local function safe(f, ...)
  if type(f) ~= "function" then return end
  return checked(pcall(f, ...))
end
F.Safe = safe

local function combat() return InCombatLockdown and safe(InCombatLockdown) == true end
F.InCombat = combat

local function spellName(id)
  if not id then return nil end
  local f = C_Spell and C_Spell.GetSpellName
  local name
  if f then name = safe(f, id) elseif GetSpellInfo then name = safe(GetSpellInfo, id) end
  if type(name) == "string" and name ~= "" then return name end
end
F.SpellName = spellName

local BANK = function() return Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0 end
local function numTabs()
  if GetNumSpellTabs then return safe(GetNumSpellTabs) or 0 end
  if C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines then return safe(C_SpellBook.GetNumSpellBookSkillLines) or 0 end
  return 0
end
local function tabInfo(t)
  if GetSpellTabInfo then
    local _, _, offset, num = safe(GetSpellTabInfo, t)
    return offset, num
  end
  if C_SpellBook and C_SpellBook.GetSpellBookSkillLineInfo then
    local l = safe(C_SpellBook.GetSpellBookSkillLineInfo, t)
    if type(l) == "table" then return l.itemIndexOffset or 0, l.numSpellBookItems or 0 end
  end
end
local function bookName(i)
  if GetSpellBookItemName then return safe(GetSpellBookItemName, i, BOOKTYPE_SPELL or "spell") end
  if C_SpellBook and C_SpellBook.GetSpellBookItemName then return safe(C_SpellBook.GetSpellBookItemName, i, BANK()) end
end
local function bookInfo(i)
  if GetSpellBookItemInfo then return safe(GetSpellBookItemInfo, i, BOOKTYPE_SPELL or "spell") end
  if C_SpellBook and C_SpellBook.GetSpellBookItemInfo then
    local info = safe(C_SpellBook.GetSpellBookItemInfo, i, BANK())
    if type(info) == "table" then return info.itemType, info.spellID or info.actionID end
  end
end
local function subtext(id)
  local f = GetSpellSubtext or (C_Spell and C_Spell.GetSpellSubtext)
  local s = safe(f, id)
  return type(s) == "string" and s or nil
end

-- Only learned spells count: the spellbook also lists spells you can learn later.
local function learned(kind, id)
  if kind == "FUTURESPELL" or kind == "PETACTION" or kind == "FLYOUT" then return false end
  if type(kind) == "number" then
    local T = Enum and Enum.SpellBookItemType
    if T and T.Spell then return kind == T.Spell end
    return kind == 1
  end
  if IsSpellKnown and id then
    local known = safe(IsSpellKnown, id)
    if known == false then return false end
  end
  return true
end
F.Learned = learned

-- ---------------------------------------------------------------------------------------------------------------
-- What belongs where. Spells are matched by name, taken from the rank 1 spell id so it works in any client
-- language (the English name is the fallback). Groups:
--   cat    usable only in Cat Form (and while prowling)      bear   usable only in Bear Form
--   feral  usable in Cat and Bear Form                         caster usable in caster and Moonkin Form only
--   heal   usable only in caster form (not in any form bar)   form   the shapeshift spells themselves
F.SPELLS = {
  { 1082, "Claw", "cat" }, { 1822, "Rake", "cat" }, { 5221, "Shred", "cat" }, { 1079, "Rip", "cat" },
  { 22568, "Ferocious Bite", "cat" }, { 6785, "Ravage", "cat" }, { 9005, "Pounce", "cat" }, { 5215, "Prowl", "cat" },
  { 1850, "Dash", "cat" }, { 5217, "Tiger's Fury", "cat" }, { 8998, "Cower", "cat" }, { 5225, "Track Humanoids", "cat" },
  { 6807, "Maul", "bear" }, { 779, "Swipe", "bear" }, { 6795, "Growl", "bear" }, { 99, "Demoralizing Roar", "bear" },
  { 5211, "Bash", "bear" }, { 5229, "Enrage", "bear" }, { 22842, "Frenzied Regeneration", "bear" },
  { 16979, "Feral Charge", "bear" }, { 5209, "Challenging Roar", "bear" },
  { 16857, "Faerie Fire (Feral)", "feral" },
  { 5176, "Wrath", "caster" }, { 8921, "Moonfire", "caster" }, { 2912, "Starfire", "caster" },
  { 5570, "Insect Swarm", "caster" }, { 16914, "Hurricane", "caster" }, { 770, "Faerie Fire", "caster" },
  { 339, "Entangling Roots", "caster" }, { 2637, "Hibernate", "caster" }, { 467, "Thorns", "caster" },
  { 29166, "Innervate", "caster" }, { 2782, "Remove Curse", "caster" }, { 2908, "Soothe Animal", "caster" },
  { 5185, "Healing Touch", "heal" }, { 8936, "Regrowth", "heal" }, { 774, "Rejuvenation", "heal" },
  { 740, "Tranquility", "heal" }, { 20484, "Rebirth", "heal" }, { 1126, "Mark of the Wild", "heal" },
  { 21849, "Gift of the Wild", "heal" }, { 8946, "Cure Poison", "heal" }, { 2893, "Abolish Poison", "heal" },
  { 768, "Cat Form", "form" }, { 5487, "Bear Form", "form" }, { 9634, "Dire Bear Form", "form" },
  { 24858, "Moonkin Form", "form" }, { 783, "Travel Form", "form" }, { 1066, "Aquatic Form", "form" },
}
F.GROUP, F.ID = {}, {}
for _, s in ipairs(F.SPELLS) do F.GROUP[s[2]] = s[3]; F.ID[s[2]] = s[1] end

-- Each form bar: its default bonus-bar offset (slots (6 + offset - 1) * 12 + 1 .. + 11), the shapeshift spells
-- that give it, and the abilities that belong on it, in the order /forms place fills them in.
F.FORMS = {
  { key = "cat", label = "Cat", offset = 1, forms = { "Cat Form" },
    core = { "Claw", "Rake", "Rip", "Ferocious Bite", "Shred", "Tiger's Fury", "Faerie Fire (Feral)", "Dash", "Cower", "Prowl" } },
  { key = "prowl", label = "Prowl", offset = 2, forms = { "Cat Form" }, needs = "Prowl",
    core = { "Ravage", "Pounce", "Shred", "Claw", "Rake", "Dash", "Prowl" } },
  { key = "bear", label = "Bear", offset = 3, forms = { "Bear Form", "Dire Bear Form" },
    core = { "Maul", "Swipe", "Growl", "Demoralizing Roar", "Bash", "Enrage", "Frenzied Regeneration", "Feral Charge",
      "Faerie Fire (Feral)", "Challenging Roar" } },
  { key = "moonkin", label = "Moonkin", offset = 4, forms = { "Moonkin Form" },
    core = { "Wrath", "Starfire", "Moonfire", "Insect Swarm", "Faerie Fire", "Entangling Roots", "Hurricane" } },
}
F.BY_KEY = {}
for _, f in ipairs(F.FORMS) do F.BY_KEY[f.key] = f end
-- When the prowl bar turns out to be the cat bar (some clients do not swap bars while stealthed), these join the cat list.
F.PROWL_EXTRA = { "Ravage", "Pounce" }
-- Shapeshift spell id -> form key, for telling which form you are in.
F.FORM_OF_SPELL = { [768] = "cat", [5487] = "bear", [9634] = "bear", [24858] = "moonkin" }
F.FORM_OF_ID = { [1] = "cat", [5] = "bear", [8] = "bear", [31] = "moonkin" }   -- GetShapeshiftFormID fallback

-- Is `key` usable from the bar of `form`? "ok", "wrong", or nil for spells Formwise does not judge.
function F.Fits(key, form)
  local g = F.GROUP[key]
  if not g or g == "form" then return nil end
  if g == "heal" then return "wrong" end
  if form == "cat" or form == "prowl" then
    return (g == "cat" or g == "feral") and "ok" or "wrong"
  elseif form == "bear" then
    return (g == "bear" or g == "feral") and "ok" or "wrong"
  elseif form == "moonkin" then
    return g == "caster" and "ok" or "wrong"
  end
end

-- Localized name -> key table, built lazily (spell names are not ready before login on every client).
local L, byName
function F.Names()
  if L then return L, byName end
  L, byName = {}, {}
  for _, s in ipairs(F.SPELLS) do
    local n = spellName(s[1]) or s[2]
    L[s[2]] = n
    byName[n] = s[2]
    byName[s[2]] = byName[s[2]] or s[2]
  end
  return L, byName
end
function F.ResetNames() L, byName = nil, nil end

-- Learned spells by name: name -> { id = highest rank id, rank = n }
function F.Known()
  local out = {}
  for t = 1, numTabs() do
    local offset, num = tabInfo(t)
    if offset and num then
      for i = offset + 1, offset + num do
        local name, sub = bookName(i)
        local kind, id = bookInfo(i)
        if type(name) == "string" and id and learned(kind, id) then
          local r = tonumber(((sub or subtext(id) or ""):match("(%d+)"))) or 0
          if not out[name] or r > out[name].rank then out[name] = { id = id, rank = r } end
        end
      end
    end
  end
  return out
end

-- Known spells as keys: key -> spell id of the highest rank.
function F.KnownKeys(known)
  known = known or F.Known()
  local names = F.Names()
  local out = {}
  for key, n in pairs(names) do
    local k = known[n] or known[key]
    if k then out[key] = k.id end
  end
  return out
end

-- ---------------------------------------------------------------------------------------------------------------
-- Bars
function F.IsDruid()
  if not UnitClass then return false end
  local _, cls = safe(UnitClass, "player")
  return cls == "DRUID"
end

function F.Offset(key)
  local o = F.char and F.char.offsets and F.char.offsets[key]
  return o or F.BY_KEY[key].offset
end

-- First and last action slot of a form bar.
function F.Slots(key)
  local first = (6 + F.Offset(key) - 1) * 12 + 1
  return first, first + 11
end

-- Is the prowl bar a bar of its own? true, false (it is the cat bar), or nil (not seen yet).
function F.ProwlSeparate()
  local o = F.char and F.char.offsets or {}
  if not o.prowl then return nil end
  return o.prowl ~= (o.cat or F.BY_KEY.cat.offset)
end

-- Forms you have: key -> true. Prowl counts when Cat Form and Prowl are known and the prowl bar is its own bar
-- (or has not been seen yet: classic-style clients swap to it while stealthed).
function F.Forms(kk)
  kk = kk or F.KnownKeys()
  local out = {}
  for _, f in ipairs(F.FORMS) do
    local has = false
    for _, s in ipairs(f.forms) do if kk[s] then has = true end end
    if f.needs and not kk[f.needs] then has = false end
    if f.key == "prowl" and F.ProwlSeparate() == false then has = false end
    out[f.key] = has or nil
  end
  return out
end

-- What is in an action slot: kind, id. A slot whose content can't be read safely counts as "unknown" (used),
-- so /forms place never writes over it; nil means really empty.
local function actionInfo(slot)
  if type(GetActionInfo) ~= "function" then
    local has = C_ActionBar and C_ActionBar.HasAction
    if type(has) ~= "function" then return "unknown" end
    local ok, v = pcall(has, slot)
    if not ok or anySecret(v) or v then return "unknown" end
    return nil
  end
  local ok, kind, id = pcall(GetActionInfo, slot)
  if not ok or anySecret(kind, id) then return "unknown" end
  if kind == nil and C_ActionBar and type(C_ActionBar.HasAction) == "function" then
    local ok2, v = pcall(C_ActionBar.HasAction, slot)
    if not ok2 or anySecret(v) or v then return "unknown" end
  end
  return kind, id
end
F.ActionInfo = actionInfo

local function macroSpell(id)
  local f = GetMacroSpell or (C_Macro and C_Macro.GetMacroSpell)
  return safe(f, id)
end

-- Core abilities of a form, in placing order.
function F.Core(key)
  local f = F.BY_KEY[key]
  local list = {}
  for _, k in ipairs(f.core) do list[#list + 1] = k end
  if key == "cat" and F.ProwlSeparate() == false then
    for _, k in ipairs(F.PROWL_EXTRA) do list[#list + 1] = k end
  end
  return list
end

local function ignored(key, spell) return F.char and F.char.ignore and F.char.ignore[key .. ":" .. spell] end

-- Audit of one form bar: { key, label, first, last, used, empty, missing = {keys}, wrong = {{slot, name}}, placed = {key=true} }
function F.Audit(key, kk)
  kk = kk or F.KnownKeys()
  local names, rev = F.Names()
  local f = F.BY_KEY[key]
  local first, last = F.Slots(key)
  local a = { key = key, label = f.label, first = first, last = last, used = 0, empty = 0, missing = {}, wrong = {}, placed = {}, ignored = 0 }
  for slot = first, last do
    local kind, id = actionInfo(slot)
    if kind == nil then a.empty = a.empty + 1
    else
      a.used = a.used + 1
      local name, macro
      if kind == "spell" then name = spellName(id)
      elseif kind == "macro" then macro = true; name = spellName(macroSpell(id)) end
      local k = name and rev[name]
      if k then
        a.placed[k] = true
        -- a macro may shift out of the form first (powershifting): never call it wrong
        if not macro and F.Fits(k, key) == "wrong" then a.wrong[#a.wrong + 1] = { slot = slot, name = name, key = k } end
      end
    end
  end
  for _, k in ipairs(F.Core(key)) do
    if kk[k] and not a.placed[k] then
      if ignored(key, k) then a.ignored = a.ignored + 1 else a.missing[#a.missing + 1] = k end
    end
  end
  a.names = names
  return a
end

-- Audits of every form you have, in bar order.
function F.AuditAll(kk)
  kk = kk or F.KnownKeys()
  local forms, out = F.Forms(kk), {}
  for _, f in ipairs(F.FORMS) do if forms[f.key] then out[#out + 1] = F.Audit(f.key, kk) end end
  return out
end

-- Which form you are in now: "cat", "prowl", "bear", "moonkin" or nil.
function F.CurrentForm()
  local idx = safe(GetShapeshiftForm)
  if type(idx) ~= "number" or idx < 1 then return nil end
  local key
  local _, _, _, spellID = safe(GetShapeshiftFormInfo, idx)
  if type(spellID) == "number" then key = F.FORM_OF_SPELL[spellID] end
  if not key then
    local fid = safe(GetShapeshiftFormID)
    if type(fid) == "number" then key = F.FORM_OF_ID[fid] end
  end
  if key == "cat" and safe(IsStealthed) == true then key = "prowl" end
  return key
end

local function bonusOffset()
  local f = GetBonusBarOffset or (C_ActionBar and C_ActionBar.GetBonusBarOffset)
  local o = safe(f)
  if type(o) == "number" and o >= 1 and o <= 9 then return o end
end

-- Out of combat: remember which bar the current form uses, so a client that differs from classic still works.
function F.Observe()
  if not F.char or F.char.paused or combat() then return nil end
  local key = F.CurrentForm()
  local o = key and bonusOffset()
  if not o then return nil end
  F.char.offsets = F.char.offsets or {}
  if F.char.offsets[key] ~= o then
    F.char.offsets[key] = o
    if F.Refresh then F.Refresh() end
  end
  return key, o
end

-- ---------------------------------------------------------------------------------------------------------------
-- Placing: only empty slots of the form bar, only out of combat, only when asked.
local function cursorBusy()
  if CursorHasItem and safe(CursorHasItem) then return true end
  if GetCursorInfo and safe(GetCursorInfo) ~= nil then return true end
  return false
end

local function pickup(id)
  local f = (C_Spell and C_Spell.PickupSpell) or PickupSpell
  if not f then return false end
  return pcall(f, id)
end
local function put(slot)
  local f = PlaceAction or (C_ActionBar and C_ActionBar.PutActionInSlot)
  if not f then return false end
  return pcall(f, slot)
end

-- Returns placed, notPlaced (no room), or nil and a reason.
function F.Place(key, kk)
  if not F.BY_KEY[key] then return nil, "unknown" end
  if combat() then return nil, "combat" end
  if cursorBusy() then return nil, "cursor" end
  kk = kk or F.KnownKeys()
  if not F.Forms(kk)[key] then return nil, "noform" end
  if key == "prowl" and F.ProwlSeparate() == nil then return nil, "unseen" end
  local a = F.Audit(key, kk)
  local placed, slot = 0, a.first
  for _, k in ipairs(a.missing) do
    while slot <= a.last and actionInfo(slot) ~= nil do slot = slot + 1 end
    if slot > a.last then break end
    if pickup(kk[k]) and put(slot) then placed = placed + 1 end
    if ClearCursor then pcall(ClearCursor) end
    slot = slot + 1
  end
  return placed, #a.missing - placed
end

local REASON = {
  combat = "Not in combat: try again when the fight is over.",
  cursor = "Your cursor is holding something; put it down first.",
  noform = "You don't have that form yet.",
  unseen = "Prowl once (out of combat) first, so Formwise can see which bar your stealth uses.",
  unknown = "Forms: cat, prowl, bear, moonkin (or all).",
}
F.REASON = REASON

function F.PlaceAndSay(key)
  local keys = {}
  if key == "all" or key == nil or key == "" then
    local forms = F.Forms()
    for _, f in ipairs(F.FORMS) do if forms[f.key] and not (f.key == "prowl" and F.ProwlSeparate() == nil) then keys[#keys + 1] = f.key end end
    if #keys == 0 then print_("No form bars to fill yet."); return 0 end
  else keys = { key } end
  local total = 0
  for _, k in ipairs(keys) do
    local placed, left = F.Place(k)
    if placed == nil then print_(REASON[left] or left); return total end
    total = total + placed
    if placed > 0 or left > 0 or #keys == 1 then
      local label = F.BY_KEY[k].label
      if placed == 0 and left == 0 then print_(label .. " bar: nothing missing.")
      else
        print_(string.format("%s bar: placed %d.%s", label, placed,
          left > 0 and string.format(" |cffffd060%d did not fit|r: no empty slot left on that bar.", left) or ""))
      end
    end
  end
  if F.Refresh then F.Refresh() end
  return total
end

-- ---------------------------------------------------------------------------------------------------------------
-- Notes when you learn something: one line, out of combat, only about what is new since the last look.
local pending

function F.Check()
  pending = nil
  if not F.db or not F.char or F.char.paused or not F.IsDruid() then return 0 end
  if combat() then pending = true; return 0 end
  local kk = F.KnownKeys()
  local first = F.char.seen == nil
  F.char.seen = F.char.seen or {}
  local new = {}
  for _, s in ipairs(F.SPELLS) do
    local k = s[2]
    if kk[k] and not F.char.seen[k] then new[#new + 1] = k; F.char.seen[k] = true end
  end
  if first or #new == 0 or not F.char.notes then return 0 end
  local names = F.Names()
  local forms = F.Forms(kk)
  local parts, newForms, audits = {}, {}, {}
  local function audit(key) audits[key] = audits[key] or F.Audit(key, kk); return audits[key] end
  local emptyNew = {}
  for _, k in ipairs(new) do
    if F.GROUP[k] == "form" then
      for _, f in ipairs(F.FORMS) do
        for _, s in ipairs(f.forms) do
          if s == k and forms[f.key] and audit(f.key).used == 0 and not emptyNew[f.key] then
            emptyNew[f.key] = true
            newForms[#newForms + 1] = f.label
          end
        end
      end
    end
  end
  for _, k in ipairs(new) do
    if F.GROUP[k] ~= "form" then
      local where = {}
      for _, f in ipairs(F.FORMS) do
        if forms[f.key] and not emptyNew[f.key] and not (f.key == "prowl" and F.ProwlSeparate() == nil) then
          for _, m in ipairs(audit(f.key).missing) do if m == k then where[#where + 1] = f.label end end
        end
      end
      if #where > 0 then parts[#parts + 1] = string.format("%s (%s)", names[k], table.concat(where, ", ")) end
    end
  end
  local n = 0
  if #newForms > 0 then
    n = n + 1
    print_(string.format("Your |cffffd060%s bar%s empty|r. /forms place fills %s with the abilities you know.",
      table.concat(newForms, " and "), #newForms == 1 and " is" or "s are", #newForms == 1 and "it" or "them"))
  end
  if #parts > 0 then
    n = n + 1
    print_("|cffffd060Not on its form bar yet|r: " .. table.concat(parts, ", ") .. ". Type /forms place or /forms to look.")
  end
  return n
end

-- ---------------------------------------------------------------------------------------------------------------
-- Text report (also used by the window)
function F.Describe(a)
  local names = a.names or F.Names()
  local lines = {}
  if a.used == 0 then lines[1] = "|cffffd060Empty bar.|r" end
  local miss = {}
  for _, k in ipairs(a.missing) do miss[#miss + 1] = names[k] or k end
  if #miss > 0 then lines[#lines + 1] = "|cffffd060Missing|r: " .. table.concat(miss, ", ") end
  if #a.wrong > 0 then
    local w = {}
    for _, e in ipairs(a.wrong) do w[#w + 1] = string.format("%s (slot %d)", e.name, e.slot - a.first + 1) end
    lines[#lines + 1] = "|cffff6040Can't be used in this form|r: " .. table.concat(w, ", ")
  end
  if #lines == 0 then lines[1] = "|cff60ff60All set.|r" end
  return lines
end

function F.Report()
  local audits = F.AuditAll()
  if #audits == 0 then print_("No form bars yet: you get Bear Form at level 10."); return 0 end
  for _, a in ipairs(audits) do
    local head = string.format("%s bar (slots %d-%d, %d/12 used%s)", a.label, a.first, a.last, a.used,
      a.ignored > 0 and string.format(", %d ignored", a.ignored) or "")
    print_(head .. ": " .. table.concat(F.Describe(a), "  ·  "))
  end
  if F.Forms().prowl and F.ProwlSeparate() == nil then
    print_("|cff888888Prowl bar not confirmed yet: prowl once out of combat and Formwise sees which bar stealth uses.|r")
  end
  return #audits
end

-- ---------------------------------------------------------------------------------------------------------------
-- Slash commands
local function help()
  print_("/forms  window  ·  /forms list  report in chat  ·  /forms place [cat|prowl|bear|moonkin|all]  fill empty slots")
  print_("/forms ignore <form> <spell>  ·  /forms unignore <form> <spell>  ·  /forms ignored  ·  /forms notes on|off")
  print_("/forms bars  which slots each form uses  ·  /forms bars reset  ·  /forms off|on  pause or resume on this character")
end
F.Help = help

-- "<form> <spell>" -> form key, spell key
local function parseFormSpell(rest)
  local fk, sp = rest:match("^(%S+)%s+(.+)$")
  if not fk then return nil end
  fk = fk:lower()
  if not F.BY_KEY[fk] then return nil end
  local names = F.Names()
  sp = sp:lower()
  for key, n in pairs(names) do
    if key:lower() == sp or n:lower() == sp then return fk, key end
  end
  return fk, nil
end

function F.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if not F.char then return end
  if cmd == "help" then help(); return end
  if cmd == "off" or cmd == "pause" then
    F.char.paused = true; pending = nil
    if F.HideWindow then F.HideWindow() end
    print_("paused on this character. /forms on to resume.")
    return
  elseif cmd == "on" or cmd == "resume" then
    F.char.paused = nil
    F.Seed()
    print_("on again for this character.")
    return
  end
  if not F.IsDruid() then print_("Formwise only has something to say on a druid."); return end
  if F.char.paused and (cmd == "" or cmd == "list") then print_("paused – /forms on to resume"); return end
  if cmd == "" or cmd == "show" then
    if F.ShowWindow then F.ShowWindow() else F.Report() end
  elseif cmd == "list" or cmd == "status" then F.Report()
  elseif cmd == "place" or cmd == "fill" then F.PlaceAndSay(rest:lower())
  elseif cmd == "notes" then
    F.char.notes = rest:lower() ~= "off"
    print_("Notes when you learn something " .. (F.char.notes and "on." or "off."))
  elseif cmd == "ignore" or cmd == "unignore" then
    local fk, sk = parseFormSpell(rest)
    if not fk then print_("Usage: /forms " .. cmd .. " <cat|prowl|bear|moonkin> <spell>"); return end
    if not sk then print_("Formwise does not know that spell."); return end
    local names = F.Names()
    if cmd == "ignore" then
      F.char.ignore[fk .. ":" .. sk] = true
      print_(string.format("%s is no longer expected on the %s bar.", names[sk], F.BY_KEY[fk].label))
    else
      F.char.ignore[fk .. ":" .. sk] = nil
      print_(string.format("%s is expected on the %s bar again.", names[sk], F.BY_KEY[fk].label))
    end
    if F.Refresh then F.Refresh() end
  elseif cmd == "ignored" then
    local list = {}
    for k in pairs(F.char.ignore) do list[#list + 1] = k end
    table.sort(list)
    print_(#list > 0 and ("Ignored: " .. table.concat(list, ", ")) or "Nothing ignored.")
  elseif cmd == "bars" then
    if rest:lower() == "reset" then F.char.offsets = {}; print_("Bar slots back to the classic layout; Formwise looks again next time you shift.")
    else
      for _, f in ipairs(F.FORMS) do
        local a, b = F.Slots(f.key)
        local seen = F.char.offsets and F.char.offsets[f.key]
        print_(string.format("%s: slots %d-%d%s", f.label, a, b, seen and "" or " |cff888888(classic default, not seen yet)|r"))
      end
      if F.ProwlSeparate() == false then print_("Stealth uses your cat bar on this client.") end
    end
  else help() end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Events
function F.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then F.Init(); return end
  if not F.char or F.char.paused or not F.IsDruid() then return end
  if e == "LEARNED_SPELL_IN_TAB" or e == "LEARNED_SPELL_IN_SKILL_LINE" or e == "SPELLS_CHANGED" then
    -- SPELLS_CHANGED comes in bursts (forms, zoning): one look per burst
    if C_Timer and C_Timer.After then
      if not F.scheduled then
        F.scheduled = true
        C_Timer.After(1, function() F.scheduled = false; F.Check(); if F.Refresh then F.Refresh() end end)
      end
    else F.Check() end
  elseif e == "UPDATE_SHAPESHIFT_FORM" or e == "UPDATE_BONUS_ACTIONBAR" or e == "UPDATE_STEALTH" then
    F.Observe()
  elseif e == "ACTIONBAR_SLOT_CHANGED" then
    if F.Refresh then F.Refresh() end
  elseif e == "PLAYER_REGEN_ENABLED" then
    if pending then F.Check() end
  end
end

-- Saved data rebuilt into fresh tables: bar offsets 1-9, ignores of known form:spell pairs, known spell keys.
function F.Sanitize(rawDB, rawChar)
  local db, c = {}, {}
  rawDB = type(rawDB) == "table" and rawDB or {}
  rawChar = type(rawChar) == "table" and rawChar or {}
  local p = rawDB.pos
  if type(p) == "table" and type(p[1]) == "string" and #p[1] <= 20 then
    db.pos = { p[1], type(p[2]) == "string" and #p[2] <= 20 and p[2] or p[1], tonumber(p[3]) or 0, tonumber(p[4]) or 0 }
  end
  c.paused = rawChar.paused == true or nil
  c.notes = rawChar.notes ~= false
  c.offsets = {}
  for key, o in pairs(type(rawChar.offsets) == "table" and rawChar.offsets or {}) do
    if F.BY_KEY[key] and type(o) == "number" and o >= 1 and o <= 9 and o == math.floor(o) then c.offsets[key] = o end
  end
  c.ignore = {}
  for k, v in pairs(type(rawChar.ignore) == "table" and rawChar.ignore or {}) do
    local fk, sk
    if type(k) == "string" then fk, sk = k:match("^(%a+):(.+)$") end
    if fk and F.BY_KEY[fk] and F.GROUP[sk] and v == true then c.ignore[k] = true end
  end
  if type(rawChar.seen) == "table" then
    c.seen = {}
    for k, v in pairs(rawChar.seen) do if F.GROUP[k] and v == true then c.seen[k] = true end end
  end
  return db, c
end

function F.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= F.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "FORMWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or anySecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function F.Init()
  FormwiseDB, FormwiseCharDB = F.Sanitize(FormwiseDB, FormwiseCharDB)
  F.db = FormwiseDB
  F.char = FormwiseCharDB
  F.ResetNames()
  -- /formwise always; the short /forms only when nothing else uses it
  SLASH_FORMWISE1 = "/formwise"
  if F.SlashFree("/forms") then SLASH_FORMWISE2 = "/forms"; F.CMD = "/forms" else SLASH_FORMWISE2 = nil; F.CMD = "/formwise" end
  SlashCmdList.FORMWISE = F.Slash
  -- quiet login: remember what is known now, say nothing
  if not F.char.paused then F.Seed() end
end

-- Marks everything known now as seen, without a note (login, /forms on). An empty spellbook (not loaded yet)
-- leaves the list alone, so the first real look is silent too.
function F.Seed()
  if not F.char or not F.IsDruid() then return end
  local kk = F.KnownKeys()
  if next(kk) == nil then return end
  F.char.seen = F.char.seen or {}
  for k in pairs(kk) do F.char.seen[k] = true end
end

F.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED",
  "UPDATE_SHAPESHIFT_FORM", "UPDATE_BONUS_ACTIONBAR", "UPDATE_STEALTH", "ACTIONBAR_SLOT_CHANGED", "PLAYER_REGEN_ENABLED" }) do
  pcall(F.frame.RegisterEvent, F.frame, e)
end
F.frame:SetScript("OnEvent", F.OnEvent)
