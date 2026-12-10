-- Tunebook: what changed in your spells since you last logged in?
-- Forever tunes classes in hotfixes, often without a note or with notes posted days later ("Touch of the Grave 5% ->
-- 4%", "Mend Pet 245 -> 306 per tick", a racial or a talent quietly reworded, a spell that suddenly appears or is
-- gone). Tunebook remembers what your own client says about your spells, racials, talents and pet abilities: the
-- tooltip text with its numbers, the cost, cast time, range and cooldown. When something is different later, and
-- nothing on your side explains it (no level up, no talent, gear, form or stat change, no trainer visit), it goes
-- into a dated log as a likely hotfix. Differences that your own changes explain only move the baseline, quietly.
-- A new value is believed only when it is read twice. Login is quiet: one chat line comes a minute later, out of
-- combat, and only for changes that concern this character. /tune shows the log, with a Markdown report and a
-- button that asks your party or guild whether they see the same. Nothing is shipped: it learns from the moment you
-- install it, and nothing is sent anywhere unless you press a button.
Tunebook = {}
local P = Tunebook
P.VERSION = "0.1.1"
P.CMD = "/tune"
P.CONFIRM_SECS = 30        -- a new value must be read again this much later (or in a later session)
P.SCAN_DELAY = 8           -- first look after login, once the spell data is loaded
P.RESCAN_DELAY = 3         -- debounce for spellbook / talent / gear events
P.MIN_GAP = 20             -- at most one routine look per this many seconds
P.ALERT_DELAY = 60         -- quiet login: no chat line before this many seconds after login
P.JOURNAL_MAX = 500
P.CHAT_MAX = 3             -- changes listed in the chat line, the rest is "+N more"
P.SHARE_GAP = 10           -- seconds between two shares
P.SANE_SHARE = 0.5         -- a read with fewer than half the spells of the last one is incomplete
P.TOOLTIP_DAYS = 30

local defaults = { alerts = true, auto = false, tooltip = true, sound = false }

local function print_(msg)
  -- when another addon owns /tune, every hint names /tunebook instead
  if P.CMD ~= "/tune" then msg = msg:gsub("/tune([%s%)%.,])", P.CMD .. "%1"):gsub("/tune$", P.CMD) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff7fb8ffTunebook|r " .. msg)
end
P.print = print_

local function secret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
P.Secret = secret
local function num(v) if type(v) == "number" and not secret(v) and v == v then return v end end
local function str(v) if type(v) == "string" and not secret(v) and v ~= "" then return v end end
local function now() return (GetTime and GetTime()) or 0 end
local function stamp() return (time and time()) or 0 end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  local okk, a, b, c, d, e, f2, g = pcall(f, ...)
  if okk then return a, b, c, d, e, f2, g end
end
P.call = call
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end

-- Small stable hash (djb2) for context parts, so a record keeps 8 characters instead of the whole gear list.
function P.Hash(s)
  s = tostring(s or "")
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 2147483647 end
  return string.format("%08x", h)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Text: normalising tooltip text and describing what changed in it.
function P.Norm(s)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|n", " "):gsub("[\r\n]+", " ")
  local n
  repeat s, n = s:gsub("(%d),(%d%d%d)", "%1%2") until n == 0
  s = s:gsub("%s+", " "):match("^%s*(.-)%s*$")
  return s ~= "" and s or nil
end

-- "Heals 245 health every 3 sec." -> skeleton "Heals # health every # sec.", numbers { "245", "3" }.
function P.Split(s)
  local nums = {}
  local skel = (s or ""):gsub("%d[%d%.]*", function(n)
    local dot = n:match("%.+$") or ""
    nums[#nums + 1] = n:sub(1, #n - #dot)
    return "#" .. dot
  end)
  return skel, nums
end

local function fmtNum(x)
  if x == math.floor(x) then return tostring(math.floor(x)) end
  return (string.format("%.2f", x):gsub("0+$", ""):gsub("%.$", ""))
end
P.FmtNum = fmtNum

function P.Percent(o, v)
  o, v = tonumber(o), tonumber(v)
  if not o or not v or o == 0 then return "" end
  local p = (v - o) / o * 100
  local r = math.floor(math.abs(p) + 0.5)
  if r == 0 then return "" end
  return string.format(" (%s%d%%)", p > 0 and "+" or "-", r)
end

-- "1 spell", "3 spells"
function P.Count(n, one, many) return n .. " " .. (n == 1 and one or (many or (one .. "s"))) end

local function words(s) local out = {}; for w in (s or ""):gmatch("%S+") do out[#out + 1] = w end; return out end
local function clip(s, n) if #s > n then return s:sub(1, n - 3) .. "..." end return s end
P.Clip = clip

-- What changed between two normalised texts, as short parts: { "heals 245 -> 306 (+25%)", ... } and a flag that is
-- true when only numbers moved (the wording is the same).
function P.DiffText(old, new)
  old, new = old or "", new or ""
  local so, no = P.Split(old)
  local sn, nn = P.Split(new)
  local parts = {}
  if so == sn and #no == #nn then
    -- the text in front of each number: the last three words of the skeleton piece before it
    local pieces, last = {}, 1
    for i = 1, #sn do
      if sn:sub(i, i) == "#" then pieces[#pieces + 1] = sn:sub(last, i - 1); last = i + 1 end
    end
    pieces[#pieces + 1] = sn:sub(last)
    for i = 1, #nn do
      if no[i] ~= nn[i] then
        -- up to three words, never reaching back past the previous number
        local w = words(pieces[i])
        local ctx = {}
        for j = #w, math.max(1, #w - 2), -1 do
          if w[j]:find("#", 1, true) then break end
          table.insert(ctx, 1, w[j])
        end
        local unit = (pieces[i + 1] or ""):match("^%%") and "%" or ""
        local front = table.concat(ctx, " "):match("^[%p%s]*(.-)%s*$")
        parts[#parts + 1] = (front ~= "" and (front .. " ") or "") .. no[i] .. unit .. " -> " .. nn[i] .. unit .. P.Percent(no[i], nn[i])
      end
    end
    return parts, true
  end
  local wo, wn = words(old), words(new)
  local pre = 0
  while pre < #wo and pre < #wn and wo[pre + 1] == wn[pre + 1] do pre = pre + 1 end
  local suf = 0
  while suf < #wo - pre and suf < #wn - pre and wo[#wo - suf] == wn[#wn - suf] do suf = suf + 1 end
  local gone, added = {}, {}
  for i = pre + 1, #wo - suf do gone[#gone + 1] = wo[i] end
  for i = pre + 1, #wn - suf do added[#added + 1] = wn[i] end
  local g, a = clip(table.concat(gone, " "), 70), clip(table.concat(added, " "), 70)
  if g ~= "" and a ~= "" then parts[1] = "\"" .. g .. "\" -> \"" .. a .. "\""
  elseif a ~= "" then parts[1] = "added \"" .. a .. "\""
  elseif g ~= "" then parts[1] = "removed \"" .. g .. "\""
  else parts[1] = "wording changed" end
  return parts, false
end

local function secs(ms)
  ms = tonumber(ms) or 0
  if ms <= 0 then return "instant" end
  local s = ms / 1000
  if s >= 60 and s % 60 == 0 then return fmtNum(s / 60) .. " min" end
  return fmtNum(math.floor(s * 10 + 0.5) / 10) .. " sec"
end
P.Secs = secs

P.FIELD_NAME = { d = "text", c = "cost", ct = "cast time", rg = "range", cd = "cooldown" }

-- One change as a short phrase (without the spell name).
function P.Summary(e)
  if e.k == "new" then return e.tal and "new talent in the tree" or "appeared in your spellbook"
  elseif e.k == "gone" then return e.tal and "no longer in the talent tree" or "is no longer in your spellbook"
  elseif e.k == "build" then return "client build " .. tostring(e.o) .. " -> " .. tostring(e.v) end
  if e.f == "d" then
    local parts = P.DiffText(e.o, e.v)
    return table.concat(parts, "; ")
  elseif e.f == "ct" or e.f == "cd" then
    return P.FIELD_NAME[e.f] .. " " .. secs(e.o) .. " -> " .. secs(e.v)
  elseif e.f == "rg" then
    return "range " .. tostring(e.o) .. " -> " .. tostring(e.v) .. " yd"
  elseif e.f == "c" then
    local o, v = tostring(e.o), tostring(e.v)
    local on, vn = tonumber(o:match("^(%d+)")), tonumber(v:match("^(%d+)"))
    return "cost " .. o .. " -> " .. v .. ((on and vn and o:gsub("^%d+", "") == v:gsub("^%d+", "")) and P.Percent(on, vn) or "")
  end
  return tostring(e.o) .. " -> " .. tostring(e.v)
end

function P.Label(e)
  if e.k == "build" then return "Client" end
  local n = e.n or "?"
  if e.r and e.r ~= "" then n = n .. " (" .. e.r .. ")" end
  return n
end

function P.Line(e) return P.Label(e) .. ": " .. P.Summary(e) end

function P.Day(t)
  t = num(t)
  if not t or t <= 0 or not date then return "?" end
  local okk, d = pcall(date, "%Y-%m-%d", t)
  return okk and d or "?"
end

-- ---------------------------------------------------------------------------------------------------------------
-- API wrappers: modern (12.x) first, classic globals as the fallback. Every read is protected and secret-safe.
local function spellName(id)
  local n = C_Spell and C_Spell.GetSpellName and call(C_Spell.GetSpellName, id)
  if str(n) then return n end
  if GetSpellInfo then return str((call(GetSpellInfo, id))) end
end

local function spellSub(id)
  local f = (C_Spell and C_Spell.GetSpellSubtext) or GetSpellSubtext
  return str((call(f, id)))
end

local function spellDesc(id)
  local f = (C_Spell and C_Spell.GetSpellDescription) or GetSpellDescription
  return P.Norm((call(f, id)))
end

-- cast time (ms), max range (yd)
local function spellTimes(id)
  if C_Spell and C_Spell.GetSpellInfo then
    local info = call(C_Spell.GetSpellInfo, id)
    if type(info) == "table" then return num(info.castTime), num(info.maxRange) end
  end
  if GetSpellInfo then
    local _, _, _, ct, _, maxR = call(GetSpellInfo, id)
    return num(ct), num(maxR)
  end
end

-- "120 mana", "35 rage", "8% mana" (several costs joined with " + ")
local function spellCost(id)
  local f = (C_Spell and C_Spell.GetSpellPowerCost) or GetSpellPowerCost
  local list = call(f, id)
  if type(list) ~= "table" then return nil end
  local out = {}
  for _, p in ipairs(list) do
    if type(p) == "table" then
      local cost, pct = num(p.cost) or num(p.minCost), num(p.costPercent)
      local name = str(p.name) or (num(p.type) and ("power" .. p.type)) or "power"
      name = name:lower():gsub("_", " ")
      if cost and cost > 0 then out[#out + 1] = fmtNum(cost) .. " " .. name
      elseif pct and pct > 0 then out[#out + 1] = fmtNum(pct) .. "% " .. name end
    end
  end
  if #out == 0 then return nil end
  return table.concat(out, " + ")
end

local function baseCooldown(id)
  local ms = num((call(GetSpellBaseCooldown, id)))
  return ms
end

-- Spellbook skill lines (tabs): { {name, offset, count} }.
function P.Tabs()
  local out = {}
  local B = C_SpellBook
  if B and B.GetNumSpellBookSkillLines and B.GetSpellBookSkillLineInfo then
    for t = 1, num(call(B.GetNumSpellBookSkillLines)) or 0 do
      local info = call(B.GetSpellBookSkillLineInfo, t)
      if type(info) == "table" and not info.shouldHide then
        out[#out + 1] = { name = str(info.name) or ("Tab " .. t), offset = num(info.itemIndexOffset) or 0, count = num(info.numSpellBookItems) or 0 }
      end
    end
    return out
  end
  if GetNumSpellTabs and GetSpellTabInfo then
    for t = 1, num(call(GetNumSpellTabs)) or 0 do
      local name, _, offset, count = call(GetSpellTabInfo, t)
      out[#out + 1] = { name = str(name) or ("Tab " .. t), offset = num(offset) or 0, count = num(count) or 0 }
    end
  end
  return out
end

local SPELL_TYPES = { SPELL = true, spell = true, PETACTION = true, petaction = true }
-- The spell at a spellbook slot, or nil (future spells, flyouts and empty slots are skipped).
function P.BookSpell(i, pet)
  local B = C_SpellBook
  if B and B.GetSpellBookItemInfo then
    local bank = Enum and Enum.SpellBookSpellBank and (pet and Enum.SpellBookSpellBank.Pet or Enum.SpellBookSpellBank.Player) or (pet and 1 or 0)
    local info = call(B.GetSpellBookItemInfo, i, bank)
    if type(info) ~= "table" then return nil end
    local kind = info.itemType
    local T_ = Enum and Enum.SpellBookItemType
    local okType = SPELL_TYPES[kind] or (T_ and (kind == T_.Spell or kind == T_.PetAction)) or (not T_ and (kind == 1 or kind == 3))
    if not okType then return nil end
    local id = num(info.spellID) or num(info.actionID)
    if id and id > 16777215 then id = id % 16777216 end
    return id
  end
  if GetSpellBookItemInfo then
    local kind, id = call(GetSpellBookItemInfo, i, pet and "pet" or "spell")
    if not SPELL_TYPES[kind] then return nil end
    id = num(id)
    if id and id > 16777215 then id = id % 16777216 end
    return id
  end
end

function P.PetSpellCount()
  local f = (C_SpellBook and C_SpellBook.HasPetSpells) or HasPetSpells
  return num((call(f))) or 0
end

-- Context of a read: anything on your side that can change a tooltip number.
function P.Context()
  local parts = {}
  parts.lv = tostring(num(UnitLevel and call(UnitLevel, "player")) or 0)
  local gear = {}
  for slot = 1, 19 do
    local link = str(GetInventoryItemLink and call(GetInventoryItemLink, "player", slot))
    gear[#gear + 1] = link and (link:match("item:([%-%d:]+)") or link) or "-"
  end
  parts.gear = P.Hash(table.concat(gear, ","))
  parts.form = tostring(num(GetShapeshiftFormID and call(GetShapeshiftFormID)) or 0)
  local st = {}
  if UnitAttackPower then local b, p, n = call(UnitAttackPower, "player"); st[#st + 1] = (num(b) or 0) + (num(p) or 0) + (num(n) or 0) end
  if UnitRangedAttackPower then local b, p, n = call(UnitRangedAttackPower, "player"); st[#st + 1] = (num(b) or 0) + (num(p) or 0) + (num(n) or 0) end
  if GetSpellBonusDamage then for school = 2, 7 do st[#st + 1] = num(call(GetSpellBonusDamage, school)) or 0 end end
  if GetSpellBonusHealing then st[#st + 1] = num(call(GetSpellBonusHealing)) or 0 end
  if UnitStat then for s = 1, 5 do st[#st + 1] = num((call(UnitStat, "player", s))) or 0 end end
  if GetHaste then st[#st + 1] = math.floor((num(call(GetHaste)) or 0) * 10) end
  for i, v in ipairs(st) do st[i] = fmtNum(math.floor(v)) end
  parts.stats = P.Hash(table.concat(st, ","))
  return parts
end

P.PART_NAME = { lv = "level", tal = "talents", gear = "gear", form = "form", stats = "stats or buffs", pet = "pet" }
local PLAYER_PARTS = { "lv", "tal", "gear", "form", "stats" }
local function sigOf(parts, withPet)
  local t = {}
  for _, k in ipairs(PLAYER_PARTS) do t[#t + 1] = parts[k] or "" end
  if withPet then t[#t + 1] = parts.pet or "" end
  return P.Hash(table.concat(t, "|"))
end
P.SigOf = sigOf

-- Which parts differ between two remembered contexts: { lv = true, ... }, or nil when nothing does. An unknown
-- context counts as "?" (treated like a level or talent change: it explains anything).
local ALL_PARTS = { "lv", "tal", "gear", "form", "stats", "pet" }
function P.Diff(oldSig, newSig, withPet)
  if oldSig == newSig then return nil end
  local ctx = P.char and P.char.ctx or {}
  return P.DiffParts(ctx[oldSig], ctx[newSig], withPet)
end

function P.DiffParts(a, b, withPet)
  if type(a) ~= "table" or type(b) ~= "table" then return { ["?"] = true } end
  local out, any = {}, false
  for _, k in ipairs(ALL_PARTS) do
    if (k ~= "pet" or withPet) and (a[k] or "") ~= (b[k] or "") then out[k] = true; any = true end
  end
  return any and out or nil
end

function P.WhyText(diff)
  if not diff then return nil end
  if diff["?"] then return "your setup" end
  local out = {}
  for _, k in ipairs(ALL_PARTS) do if diff[k] then out[#out + 1] = P.PART_NAME[k] end end
  return #out > 0 and table.concat(out, ", ") or "your setup"
end

-- ---------------------------------------------------------------------------------------------------------------
-- Talents: the classic functions with a scanning tooltip, or C_Traits on the Forever client.
local scanTip
local function tipText()
  if not scanTip then
    if not CreateFrame then return nil end
    local okk, tip = pcall(CreateFrame, "GameTooltip", "TunebookScanTip", nil, "GameTooltipTemplate")
    if not okk or not tip then return nil end
    scanTip = tip
  end
  return scanTip
end

function P.TalentTipText(tab, index)
  local tip = tipText()
  if not tip or not tip.SetTalent then return nil end
  if tip.SetOwner then pcall(tip.SetOwner, tip, WorldFrame or UIParent, "ANCHOR_NONE") end
  if tip.ClearLines then pcall(tip.ClearLines, tip) end
  if not pcall(tip.SetTalent, tip, tab, index) then return nil end
  local n = num(tip.NumLines and call(tip.NumLines, tip)) or 0
  local out = {}
  for i = 2, n do   -- line 1 is the name
    local fs = _G["TunebookScanTipTextLeft" .. i]
    local t = fs and fs.GetText and str((call(fs.GetText, fs)))
    if t then out[#out + 1] = t end
  end
  if #out == 0 then return nil end
  return P.Norm(table.concat(out, " "))
end

-- { list = { {key, name, rank, max, d} }, sig = "<ranks hash>" } or nil when the client gives no talent data.
function P.ReadTalents()
  if GetNumTalentTabs and GetTalentInfo and (num(call(GetNumTalentTabs)) or 0) > 0 then
    local list, ranks = {}, {}
    for t = 1, num(call(GetNumTalentTabs)) or 0 do
      for i = 1, num(GetNumTalents and call(GetNumTalents, t)) or 0 do
        local name, _, _, _, rank, max = call(GetTalentInfo, t, i)
        name = str(name)
        if name then
          rank = num(rank) or 0
          list[#list + 1] = { key = "t" .. t .. ":" .. i, n = name, rank = rank, max = num(max) or 0, d = P.TalentTipText(t, i) }
          ranks[#ranks + 1] = rank
        end
      end
    end
    if #list == 0 then return nil end
    return { list = list, sig = P.Hash(table.concat(ranks, ",")) }
  end
  local CT, TR = C_ClassTalents, C_Traits
  if not (TR and TR.GetConfigInfo and TR.GetTreeNodes and TR.GetNodeInfo) then return nil end
  local cfg = CT and num(call(CT.GetActiveConfigID))
  local info = cfg and call(TR.GetConfigInfo, cfg)
  if type(info) ~= "table" or type(info.treeIDs) ~= "table" then return nil end
  local list, ranks = {}, {}
  for _, tree in ipairs(info.treeIDs) do
    for _, nodeID in ipairs(call(TR.GetTreeNodes, tree) or {}) do
      local n = call(TR.GetNodeInfo, cfg, nodeID)
      if type(n) == "table" and num(n.ID) and n.ID ~= 0 and n.isVisible ~= false and (num(n.maxRanks) or 0) > 0 then
        local entry = type(n.entryIDs) == "table" and n.entryIDs[1]
        local e = entry and call(TR.GetEntryInfo, cfg, entry)
        local def = type(e) == "table" and num(e.definitionID) and call(TR.GetDefinitionInfo, e.definitionID)
        local sid = type(def) == "table" and (num(def.spellID) or num(def.overriddenSpellID))
        local name = (type(def) == "table" and str(def.overrideName)) or (sid and spellName(sid))
        if name then
          local rank = num(n.ranksPurchased) or num(n.currentRank) or 0
          list[#list + 1] = { key = "n" .. n.ID, n = name, rank = rank, max = num(n.maxRanks) or 0, d = sid and spellDesc(sid), sid = sid }
          ranks[#ranks + 1] = rank
        end
      end
    end
  end
  if #list == 0 then return nil end
  return { list = list, sig = P.Hash(table.concat(ranks, ",")) }
end

-- ---------------------------------------------------------------------------------------------------------------
-- Reading your spellbook.
-- { list = { {key, id, n, r, tab, d, c, ct, rg, cd} }, tabs = { [name] = true }, missing = n }
function P.ReadSpells()
  local list, tabs, seen, missing = {}, {}, {}, 0
  for _, tab in ipairs(P.Tabs()) do
    tabs[tab.name] = true
    for i = tab.offset + 1, tab.offset + tab.count do
      local id = P.BookSpell(i, false)
      if id and not seen[id] then
        seen[id] = true
        local rec = P.ReadSpell(id, "s" .. id)
        if rec then rec.tab = tab.name; list[#list + 1] = rec else missing = missing + 1 end
      end
    end
  end
  return { list = list, tabs = tabs, missing = missing }
end

function P.ReadPetSpells(family)
  local out = {}
  local n = P.PetSpellCount()
  local seen = {}
  for i = 1, n do
    local id = P.BookSpell(i, true)
    if id and not seen[id] then
      seen[id] = true
      local rec = P.ReadSpell(id, "p" .. (family or "?") .. ":" .. id)
      if rec then out[#out + 1] = rec end
    end
  end
  return out
end

function P.ReadSpell(id, key)
  local name = spellName(id)
  if not name then return nil end
  local d = spellDesc(id)
  if not d and C_Spell and C_Spell.RequestLoadSpellData then pcall(C_Spell.RequestLoadSpellData, id) end
  local ct, rg = spellTimes(id)
  return { key = key, id = id, n = name, r = spellSub(id), d = d, c = spellCost(id), ct = ct and math.floor(ct / 100 + 0.5) * 100,
    rg = rg and math.floor(rg + 0.5), cd = baseCooldown(id) }
end

local function petFamily()
  if not (UnitExists and call(UnitExists, "pet")) then return nil end
  local fam = str(UnitCreatureFamily and call(UnitCreatureFamily, "pet")) or str(UnitName and call(UnitName, "pet")) or "pet"
  local lv = num(UnitLevel and call(UnitLevel, "pet")) or 0
  local ap = 0
  if UnitAttackPower then local b, p, n = call(UnitAttackPower, "pet"); ap = (num(b) or 0) + (num(p) or 0) + (num(n) or 0) end
  return fam, fam .. ":" .. lv .. ":" .. math.floor(ap)
end

-- ---------------------------------------------------------------------------------------------------------------
-- The core rule: the first value is a baseline; a different value is only believed when it is read again later.
-- why = what on your side changed since the baseline was read (nil = nothing: a likely hotfix).
-- Returns "skip", "baseline", "same", "reverted", "pending", "confirmed" (old value, why) or "moved" (explained).
function P.Observe(rec, field, value, why)
  if value == nil then return "skip" end
  local cur = rec[field]
  if cur == nil then rec[field] = value; return "baseline" end
  local pend = type(rec.pend) == "table" and rec.pend[field] or nil
  if value == cur then
    if pend then rec.pend[field] = nil; if next(rec.pend) == nil then rec.pend = nil end; return "reverted" end
    return "same"
  end
  -- an instant cast is a buff that can last longer than a confirm window (Presence of Mind, Nature's Swiftness): never
  -- believed, and a baseline read while one was up is simply replaced by the real cast time
  if field == "ct" then
    if value == 0 then return "skip" end
    if cur == 0 then rec[field] = value; return "baseline" end
  end
  if why and not pend then rec[field] = value; return "moved", cur, why end
  if pend and pend.v == value and (pend.s ~= P.session or now() - (pend.at or 0) >= P.CONFIRM_SECS) then
    rec.pend[field] = nil
    if next(rec.pend) == nil then rec.pend = nil end
    rec[field] = value
    if pend.why then return "moved", cur, pend.why end
    return "confirmed", cur
  end
  if not pend or pend.v ~= value then
    if type(rec.pend) ~= "table" then rec.pend = {} end
    rec.pend[field] = { v = value, at = now(), s = P.session, why = why }
    P.pendingAny = true
  end
  return "pending"
end

-- ---------------------------------------------------------------------------------------------------------------
-- The log (account-wide; the same change seen by another of your characters is one entry).
function P.CharKey()
  local name = str(UnitName and call(UnitName, "player")) or "?"
  local realm = str(GetRealmName and call(GetRealmName))
  return realm and (name .. "-" .. realm) or name
end

local function sameEntry(a, b)
  return a.k == b.k and a.key == b.key and a.f == b.f and a.o == b.o and a.v == b.v
end

-- Adds a change; returns the entry and true when it is new (false when another character already logged it).
function P.AddEntry(e)
  local db = P.db
  local me = P.CharKey()
  for i = #db.journal, math.max(1, #db.journal - 300), -1 do
    local old = db.journal[i]
    if sameEntry(old, e) then
      old.chars = type(old.chars) == "table" and old.chars or {}
      local fresh = not old.chars[me]
      old.chars[me] = true
      return old, false, fresh
    end
  end
  db.nextId = (db.nextId or 0) + 1
  e.no, e.t, e.b = db.nextId, e.t or stamp(), e.b or P.build
  e.chars = { [me] = true }
  db.journal[#db.journal + 1] = e
  while #db.journal > P.JOURNAL_MAX do table.remove(db.journal, 1) end
  if P.OnChange then P.OnChange() end
  return e, true
end

function P.Concerns(e) return type(e.chars) == "table" and e.chars[P.CharKey()] == true end

function P.Ignored(name)
  return type(name) == "string" and P.db and P.db.ignore[name:lower()] == true
end

local function logChange(kind, rec, field, old, new, extra)
  if P.Ignored(rec.n) then return end
  local e = { k = kind, key = rec.key, id = rec.id, n = rec.n, r = rec.r, f = field, o = old, v = new }
  if extra then for k, v in pairs(extra) do e[k] = v end end
  local entry, isNew = P.AddEntry(e)
  if isNew then
    entry.q = P.CharKey()
    P.found = (P.found or 0) + 1
  end
  return entry
end

-- ---------------------------------------------------------------------------------------------------------------
-- A scan: compare what the client shows now with what this character saw last time.
-- Level, talent and pet changes explain any difference. Gear, form and stat changes (buffs) explain a difference
-- only in values that are known to follow them: a value that stayed the same through two such changes is "static",
-- and a later difference in it is reported even if your buffs are not the same as last time.
local FIELDS = { "d", "c", "ct", "rg", "cd" }
P.FIELDS = FIELDS
P.STATIC_AFTER = 2

local function compare(store, rec, sig, withPet)
  local old = store[rec.key]
  if not old then
    old = { n = rec.n, r = rec.r, id = rec.id, tab = rec.tab, x = sig, t = stamp() }
    store[rec.key] = old
    for _, f in ipairs(FIELDS) do if rec[f] ~= nil then old[f] = rec[f] end end
    return "baseline"
  end
  old.n, old.r, old.id, old.tab, old.miss = rec.n, rec.r or old.r, rec.id, rec.tab or old.tab, nil
  local diff = P.Diff(old.x, sig, withPet)
  local hard, soft = false, false
  if diff then
    for k in pairs(diff) do
      if k == "lv" or k == "tal" or k == "pet" or k == "?" then hard = true else soft = true end
    end
  end
  local whyAll = P.WhyText(diff)
  for _, f in ipairs(FIELDS) do
    local why
    if hard then why = whyAll
    elseif soft and not ((old.st and (old.st[f] or 0) >= P.STATIC_AFTER) and not (old.dy and old.dy[f])) then why = whyAll end
    local res, prev = P.Observe(old, f, rec[f], why)
    if res == "confirmed" then
      logChange(rec.kind or "spell", { key = rec.key, id = rec.id, n = rec.n, r = rec.r }, f, prev, rec[f])
    elseif res == "moved" then
      P.moved = (P.moved or 0) + 1
      if soft and not hard then old.dy = old.dy or {}; old.dy[f] = true end
    elseif res == "same" and soft and not hard then
      old.st = old.st or {}
      old.st[f] = math.min(9, (old.st[f] or 0) + 1)
    end
  end
  if not old.pend then old.x = sig end
  return "seen"
end
P.Compare = compare

-- Learning something (trainer, quest, talent, profession) explains a spell that appears or disappears.
function P.NoteLearned() if P.char then P.char.learned = true end end

local function missConfirmed(old)
  return old.miss and (old.miss.s ~= P.session or now() - (old.miss.at or 0) >= P.CONFIRM_SECS)
end

function P.Scan(reason)
  if not P.db or not P.char or P.Paused() then return nil, "paused" end
  if inCombat() then P.dirty = true; return nil, "combat" end
  P.dirty, P.scanQueued = nil, nil
  local char = P.char
  local first = (char.scans or 0) == 0
  local parts = P.Context()
  local tal = P.ReadTalents()
  parts.tal = tal and tal.sig or ""
  local fam, petPart = petFamily()
  parts.pet = petPart or ""
  local sig, psig = sigOf(parts, false), sigOf(parts, true)
  char.ctx[sig] = parts
  char.ctx[psig] = parts
  local spells = P.ReadSpells()
  local found0 = P.found or 0
  -- the spellbook itself only changes with your level, your talents or something you learned
  local bookDiff = (not first) and P.DiffParts(char.lastParts, parts) or nil
  local bookWhy = bookDiff and (bookDiff["?"] or bookDiff.lv or bookDiff.tal) and true or false
  local learned = char.learned and true or false
  local quietBook = first or learned or bookWhy
  local count = #spells.list
  local sane = first or count >= math.floor((char.count or 0) * P.SANE_SHARE)

  -- 1. spells you have now
  local names, present = {}, {}
  for _, rec in ipairs(spells.list) do names[rec.n] = true; present[rec.key] = true end
  for _, rec in ipairs(spells.list) do
    local old = char.spells[rec.key]
    if not old and not quietBook and (sane or char.gone[rec.key]) then
      -- in the book now, not at the last look, and you learned nothing: a spell you were given (or given back)
      logChange("new", rec, nil, nil, nil)
    end
    char.gone[rec.key] = nil
    rec.kind = "spell"
    compare(char.spells, rec, sig, false)
  end

  -- 2. spells you had: gone only when the name is gone too (a hidden lower rank is not a removal), read twice
  if sane and not first then
    for key, old in pairs(char.spells) do
      if not present[key] then
        if names[old.n] or quietBook or (old.tab and not spells.tabs[old.tab]) then
          char.spells[key] = nil
        elseif missConfirmed(old) then
          logChange("gone", { key = key, id = old.id, n = old.n, r = old.r }, nil, nil, nil)
          char.gone[key] = stamp()
          char.spells[key] = nil
        elseif not old.miss then
          old.miss = { at = now(), s = P.session }
          P.pendingAny = true
        end
      end
    end
  end

  -- 3. talents: text changes, and talents that appear in or leave the tree (not something a respec does)
  if tal then
    local talSane = first or #tal.list >= math.floor((char.talCount or 0) * 0.8)
    local keys = {}
    for _, t in ipairs(tal.list) do
      keys[t.key] = true
      local old = char.talents[t.key]
      if not old and not first and talSane and (char.talCount or 0) > 0 then
        logChange("new", { key = t.key, n = t.n, id = t.sid }, nil, nil, nil, { tal = true })
      end
      compare(char.talents, { key = t.key, n = t.n, d = t.d, id = t.sid, kind = "talent" }, sig, false)
      char.talents[t.key].rank = t.rank
    end
    if talSane and not first then
      for key, old in pairs(char.talents) do
        if not keys[key] then
          if missConfirmed(old) then
            logChange("gone", { key = key, n = old.n, id = old.id }, nil, nil, nil, { tal = true })
            char.talents[key] = nil
          elseif not old.miss then
            old.miss = { at = now(), s = P.session }
            P.pendingAny = true
          end
        end
      end
    end
    if talSane then char.talCount = #tal.list end
  end

  -- 4. pet abilities (per pet family): only their text and numbers
  if fam then
    for _, rec in ipairs(P.ReadPetSpells(fam)) do
      rec.kind = "pet"
      compare(char.pet, rec, psig, true)
    end
  end

  -- keep only the contexts records still point at
  local used = { [sig] = true, [psig] = true }
  for _, store in ipairs({ char.spells, char.talents, char.pet }) do for _, r in pairs(store) do if r.x then used[r.x] = true end end end
  for k in pairs(char.ctx) do if not used[k] then char.ctx[k] = nil end end

  if sane then char.count = count end
  char.lastParts = parts
  char.scans = (char.scans or 0) + 1
  char.last = stamp()
  char.learned = nil
  P.sessionScans = (P.sessionScans or 0) + 1
  P.lastScanAt = now()
  P.lastScan = { spells = count, talents = tal and #tal.list or 0, pet = fam and P.PetSpellCount() or 0,
    found = (P.found or 0) - found0, first = first, sane = sane }
  if P.pendingAny then P.pendingAny = nil; P.ScheduleRecheck() end
  if (P.found or 0) > found0 then P.QueueDelivery() end
  return P.lastScan
end

function P.ScheduleRecheck()
  if P.recheckQueued then return end
  P.recheckQueued = true
  after(P.CONFIRM_SECS + 1, function() P.recheckQueued = nil; P.Scan("recheck") end)
end

function P.RequestScan(reason, delay)
  if P.scanQueued then return end
  P.scanQueued = true
  -- routine events (SPELLS_CHANGED fires often) never cause more than one look per MIN_GAP seconds
  if not delay and P.lastScanAt and reason ~= "learned" then
    delay = math.max(P.RESCAN_DELAY, P.lastScanAt + P.MIN_GAP - now())
  end
  after(delay or P.RESCAN_DELAY, function() P.scanQueued = nil; P.Scan(reason) end)
end

-- ---------------------------------------------------------------------------------------------------------------
-- Telling you: one chat line, never at login, never in combat.
function P.Queued()
  local me, out = P.CharKey(), {}
  for _, e in ipairs(P.db.journal) do if e.q == me then out[#out + 1] = e end end
  return out
end

function P.QueueDelivery()
  if P.deliverQueued then return end
  P.deliverQueued = true
  local wait = math.max(1, (P.loginAt or 0) + P.ALERT_DELAY - now())
  after(wait, function() P.deliverQueued = nil; P.Deliver() end)
end

function P.Deliver()
  if not P.db or P.Paused() then return 0 end
  if inCombat() then P.deliverAfterCombat = true; return 0 end
  if now() < (P.loginAt or 0) + P.ALERT_DELAY then P.QueueDelivery(); return 0 end
  local list = P.Queued()
  if #list == 0 then return 0 end
  for _, e in ipairs(list) do e.q = nil end
  if P.db.alerts then
    local bits = {}
    for i = 1, math.min(P.CHAT_MAX, #list) do bits[#bits + 1] = P.Line(list[i]) end
    local more = #list > P.CHAT_MAX and string.format(" (+%d more)", #list - P.CHAT_MAX) or ""
    print_(string.format("%d %s since your last look, with nothing changed on your side (likely a hotfix): %s%s. /tune for details.",
      #list, #list == 1 and "change" or "changes", table.concat(bits, " · "), more))
    if P.db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081) end
  end
  if P.db.auto and not P.autoClosed and P.Show then P.Show(true) end
  return #list
end

-- ---------------------------------------------------------------------------------------------------------------
-- The window's list, the report and sharing.
P.KIND_NAME = { spell = "Spell", talent = "Talent", pet = "Pet", new = "Added", gone = "Removed", build = "Client" }
local GROUP = { spells = { spell = true }, talents = { talent = true }, pet = { pet = true }, added = { new = true, gone = true }, builds = { build = true } }
P.GROUP = GROUP

-- Entries newest first. filter: nil/"all", "mine", or a group above.
function P.Entries(filter, days)
  local out = {}
  local since = days and (stamp() - days * 86400) or nil
  for i = #P.db.journal, 1, -1 do
    local e = P.db.journal[i]
    local okk = (not filter or filter == "all") or (filter == "mine" and P.Concerns(e)) or (GROUP[filter] and GROUP[filter][e.k])
    if okk and (not since or (e.t or 0) >= since) then out[#out + 1] = e end
  end
  return out
end

function P.MarkSeen() if P.db then P.db.seenUpTo = P.db.nextId or 0 end end

local function cell(s) return (tostring(s or ""):gsub("|", "/")) end
function P.Report(filter, days)
  local list = P.Entries(filter, days)
  local out = {
    "Tunebook: spell, talent and pet changes my WoW: Forever client showed with nothing changed on my side",
    "",
    "| Noticed | Kind | Spell | Change | Client build |",
    "|---|---|---|---|---|",
  }
  for _, e in ipairs(list) do
    out[#out + 1] = string.format("| %s | %s | %s | %s | %s |", P.Day(e.t), P.KIND_NAME[e.k] or e.k, cell(P.Label(e)),
      cell(P.Summary(e)), cell(e.b or "?"))
  end
  if #list == 0 then out[#out + 1] = "| - | - | nothing noticed yet | | |" end
  out[#out + 1] = ""
  out[#out + 1] = "\"Noticed\" is the first time my client showed the new value, not the hour it was changed. Read twice, with the same level, talents, gear, form and stats."
  return table.concat(out, "\n"), #list
end

-- Chat lines asking others whether they see the same (max 3, each under 255 characters).
function P.ShareLines(list)
  local out = {}
  for i = 1, math.min(3, #list) do
    local e = list[i]
    if e.k ~= "build" then
      out[#out + 1] = clip("Tunebook: " .. P.Line(e) .. " (noticed " .. P.Day(e.t) .. "). Same for you?", 250)
    end
  end
  return out
end

function P.ShareChannel(want)
  local inRaid = IsInRaid and call(IsInRaid)
  local inGroup = IsInGroup and call(IsInGroup)
  local inGuild = IsInGuild and call(IsInGuild)
  if want == "guild" then return inGuild and "GUILD" or nil end
  -- an instance-only group (battleground, dungeon finder) talks in INSTANCE_CHAT
  local inst, home = rawget(_G, "LE_PARTY_CATEGORY_INSTANCE"), rawget(_G, "LE_PARTY_CATEGORY_HOME")
  local instOnly = inst and home and IsInGroup and call(IsInGroup, inst) == true and call(IsInGroup, home) ~= true
  local groupCh = instOnly and "INSTANCE_CHAT" or (inRaid and "RAID") or (inGroup and "PARTY") or nil
  if want == "party" or want == "group" then return groupCh end
  if groupCh then return groupCh elseif inGuild then return "GUILD" end
end

function P.ChatLockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if type(f) ~= "function" then return false end
  return call(f) == true
end

local function send(msg, channel)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if type(f) ~= "function" then return false end
  return pcall(f, msg, channel)
end

-- Only from a button or a command you type. Returns the number of lines sent, or nil and a reason.
function P.Share(want, filter)
  local channel = P.ShareChannel(want)
  if not channel then return nil, want == "guild" and "You are not in a guild." or "You are not in a group." end
  if P.lastShare and now() - P.lastShare < P.SHARE_GAP then return nil, "Just shared; wait a few seconds." end
  if P.ChatLockdown() then return nil, "Chat is locked right now (encounter in progress); nothing was sent." end
  local list = P.Entries(filter or "all")
  local mine = {}
  for _, e in ipairs(list) do if e.k ~= "build" then mine[#mine + 1] = e end end
  local lines = P.ShareLines(mine)
  if #lines == 0 then return nil, "Nothing to share yet." end
  local n = 0
  -- a "|" the chat would read as an escape code is sent as "/"
  for _, l in ipairs(lines) do if send((l:gsub("|", "/")), channel) then n = n + 1 end end
  P.lastShare = now()
  if n == 0 then return nil, "The message could not be sent." end
  return n, channel
end

-- Recent change for a spell (by spell ID) for the tooltip.
function P.TooltipLines(id)
  local out = {}
  id = num(id)
  if not id or not P.db or not P.db.tooltip then return out end
  local since = stamp() - P.TOOLTIP_DAYS * 86400
  for i = #P.db.journal, 1, -1 do
    local e = P.db.journal[i]
    if e.id == id and (e.t or 0) >= since and e.k ~= "build" then
      out[#out + 1] = P.Day(e.t) .. ": " .. P.Summary(e)
      if #out >= 3 then break end
    end
  end
  return out
end

function P.AddToTooltip(tt, id)
  if not P.db or P.Paused() then return end
  local lines = P.TooltipLines(id)
  if #lines == 0 or not tt or not tt.AddLine then return end
  for _, l in ipairs(lines) do pcall(tt.AddLine, tt, "Tunebook " .. l, 0.5, 0.72, 1) end
  if tt.Show then pcall(tt.Show, tt) end
end

-- Find remembered spells/talents by (part of a) name: { {store, key, rec} }.
function P.Find(text)
  local low = (text or ""):lower():match("^%s*(.-)%s*$")
  local out = {}
  if low == "" or not P.char then return out end
  for _, kind in ipairs({ "spells", "talents", "pet" }) do
    for key, rec in pairs(P.char[kind]) do
      if type(rec.n) == "string" and rec.n:lower():find(low, 1, true) then out[#out + 1] = { kind = kind, key = key, rec = rec } end
    end
  end
  table.sort(out, function(a, b) if a.rec.n ~= b.rec.n then return a.rec.n < b.rec.n end return a.key < b.key end)
  return out
end

function P.Stats()
  local c = P.char or {}
  local s, t, p = 0, 0, 0
  for _ in pairs(c.spells or {}) do s = s + 1 end
  for _ in pairs(c.talents or {}) do t = t + 1 end
  for _ in pairs(c.pet or {}) do p = p + 1 end
  return s, t, p, #P.db.journal
end

-- ---------------------------------------------------------------------------------------------------------------
-- Pausing, settings, slash command.
function P.Paused() return type(TunebookCharDB) == "table" and TunebookCharDB.paused == true end

function P.SetPaused(p)
  if type(TunebookCharDB) ~= "table" then TunebookCharDB = {} end
  TunebookCharDB.paused = p and true or nil
  if p and P.Hide then P.Hide() end
  print_(p and "paused on this character: nothing is read or shown. /tune on to resume." or "on again.")
  if not p then P.RequestScan("resume") end
end

local function help()
  print_("/tune  open the log  ·  /tune recent [n]  last changes in chat  ·  /tune spell <name>  what Tunebook knows about a spell")
  print_("/tune check  look again now  ·  /tune report  a Markdown table to share  ·  /tune share party|guild  ask whether they see the same")
  print_("/tune ignore|unignore <spell name>  ·  /tune stats  ·  /tune forget confirm  (this character's baseline)  ·  /tune forget all confirm")
  print_("/tune alerts on|off  chat line  ·  /tune auto on|off  open the log by itself  ·  /tune tooltip on|off  ·  /tune sound on|off  ·  /tune off|on  pause on this character")
end
P.Help = help

local function onoff(arg, cur) if arg == "on" then return true elseif arg == "off" then return false end return not cur end

function P.Slash(msg)
  msg = type(msg) == "string" and msg or ""
  local text = msg:match("^%s*(.-)%s*$")
  local cmd, rawArg = text:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local arg = (rawArg or ""):lower()
  if not P.db then return end
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then P.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then P.SetPaused(false)
  elseif P.Paused() and cmd ~= "stats" and cmd ~= "report" then print_("paused on this character – /tune on to resume")
  elseif cmd == "" then
    if P.Toggle then P.Toggle() end
  elseif cmd == "recent" then
    local n = math.max(1, math.min(30, math.floor(tonumber(arg) or 10)))
    local list = P.Entries()
    if #list == 0 then print_("No change noticed yet. Tunebook compares each login with the last one.") end
    for i = 1, math.min(n, #list) do print_(P.Day(list[i].t) .. "  " .. P.Line(list[i])) end
    P.MarkSeen()
  elseif cmd == "spell" then
    local hits = P.Find(rawArg)
    if #hits == 0 then print_("Tunebook has not seen a spell called \"" .. rawArg .. "\" on this character."); return end
    for i = 1, math.min(4, #hits) do
      local r = hits[i].rec
      local bits = {}
      if r.c then bits[#bits + 1] = r.c end
      if r.ct then bits[#bits + 1] = "cast " .. secs(r.ct) end
      if r.rg and r.rg > 0 then bits[#bits + 1] = r.rg .. " yd" end
      if r.cd and r.cd > 0 then bits[#bits + 1] = "cooldown " .. secs(r.cd) end
      print_(string.format("%s%s [%s]: %s", r.n, (r.r and r.r ~= "") and (" (" .. r.r .. ")") or "", hits[i].kind,
        #bits > 0 and table.concat(bits, ", ") or "-"))
      if r.d then print_("   " .. clip(r.d, 220)) end
      local shownN, older = 0, 0
      for _, e in ipairs(P.Entries()) do
        if e.key == hits[i].key then
          if shownN < 5 then shownN = shownN + 1; print_("   " .. P.Day(e.t) .. "  " .. P.Summary(e)) else older = older + 1 end
        end
      end
      if older > 0 then print_(string.format("   (+%d older, see /tune)", older)) end
    end
    if #hits > 4 then print_(string.format("   ... and %d more; be more specific.", #hits - 4)) end
  elseif cmd == "check" then
    local res, why = P.Scan("manual")
    if not res then print_(why == "combat" and "In combat: Tunebook looks again when the fight is over." or "Not now."); return end
    print_(string.format("Looked at %s, %s and %s: %s.", P.Count(res.spells, "spell"), P.Count(res.talents, "talent"),
      P.Count(res.pet, "pet ability", "pet abilities"), res.found > 0 and (P.Count(res.found, "new change") .. ", see /tune") or "no unexplained change"))
    P.Deliver()
  elseif cmd == "report" then
    if P.ShowReport then P.ShowReport() end
  elseif cmd == "share" then
    local n, info = P.Share(arg ~= "" and arg or nil)
    if n then print_(string.format("Asked %s about %s.", (info:lower():gsub("_", " ")), P.Count(n, "change"))) else print_(info) end
  elseif cmd == "ignore" or cmd == "unignore" then
    if arg == "" then print_("Which spell? /tune ignore <spell name>"); return end
    P.db.ignore[arg] = cmd == "ignore" or nil
    print_((cmd == "ignore" and "Ignoring " or "Watching again: ") .. rawArg .. ".")
  elseif cmd == "stats" then
    local s, t, p, j = P.Stats()
    print_(string.format("This character: %s, %s and %s remembered. %s in the log.", P.Count(s, "spell"), P.Count(t, "talent"),
      P.Count(p, "pet ability", "pet abilities"), P.Count(j, "change")))
    if P.char and P.char.last then print_("Last look: " .. P.Day(P.char.last) .. ". Values moved by your own changes this session: " .. (P.moved or 0) .. ".") end
  elseif cmd == "alerts" or cmd == "auto" or cmd == "tooltip" or cmd == "sound" then
    P.db[cmd] = onoff(arg, P.db[cmd])
    if cmd == "auto" and P.db.auto then P.autoClosed = nil end
    local what = { alerts = "Chat line about changes", auto = "Opening the log by itself", tooltip = "Tooltip lines", sound = "Sound with the chat line" }
    print_(what[cmd] .. ": " .. (P.db[cmd] and "on" or "off") .. ".")
  elseif cmd == "forget" then
    if arg == "confirm" then
      TunebookCharDB = { paused = TunebookCharDB and TunebookCharDB.paused }
      P.SetupChar()
      print_("Forgot this character's baseline. The next look starts fresh.")
    elseif arg == "all confirm" then
      local keep = { alerts = P.db.alerts, auto = P.db.auto, tooltip = P.db.tooltip, sound = P.db.sound }
      TunebookDB = keep
      TunebookCharDB = { paused = TunebookCharDB and TunebookCharDB.paused }
      P.Setup()
      print_("Forgot the whole log and this character's baseline.")
    else
      print_("/tune forget confirm clears this character's baseline; /tune forget all confirm also clears the log.")
    end
  else help() end
end

-- ---------------------------------------------------------------------------------------------------------------
-- Setup and events.
function P.SetupChar()
  if type(TunebookCharDB) ~= "table" then TunebookCharDB = {} end
  local c = TunebookCharDB
  for _, k in ipairs({ "spells", "talents", "pet", "gone", "ctx" }) do if type(c[k]) ~= "table" then c[k] = {} end end
  -- records are rebuilt: only tables under string keys, and their helper tables only when they are tables
  for _, k in ipairs({ "spells", "talents", "pet", "ctx" }) do
    local clean = {}
    for key, r in pairs(c[k]) do
      if type(key) == "string" and type(r) == "table" then
        for _, sub in ipairs({ "pend", "st", "dy", "miss" }) do if r[sub] ~= nil and type(r[sub]) ~= "table" then r[sub] = nil end end
        clean[key] = r
      end
    end
    c[k] = clean
  end
  local gone = {}
  for key, t in pairs(c.gone) do if type(key) == "string" and type(t) == "number" then gone[key] = t end end
  c.gone = gone
  if c.lastParts ~= nil and type(c.lastParts) ~= "table" then c.lastParts = nil end
  for _, k in ipairs({ "scans", "count", "talCount", "last" }) do if c[k] ~= nil and type(c[k]) ~= "number" then c[k] = nil end end
  if c.paused ~= true then c.paused = nil end
  P.char = c
end

function P.Setup()
  if type(TunebookDB) ~= "table" then TunebookDB = {} end
  local db = TunebookDB
  for k, v in pairs(defaults) do if type(db[k]) ~= "boolean" then db[k] = v end end
  for _, k in ipairs({ "journal", "ignore" }) do if type(db[k]) ~= "table" then db[k] = {} end end
  local clean = {}
  for _, e in ipairs(db.journal) do
    if type(e) == "table" and type(e.k) == "string" then
      if type(e.t) ~= "number" then e.t = nil end
      if e.chars ~= nil and type(e.chars) ~= "table" then e.chars = nil end
      if e.q ~= nil and type(e.q) ~= "string" then e.q = nil end
      clean[#clean + 1] = e
    end
  end
  while #clean > P.JOURNAL_MAX do table.remove(clean, 1) end
  db.journal = clean
  local ignore = {}
  for k, v in pairs(db.ignore) do if type(k) == "string" and v == true then ignore[k] = true end end
  db.ignore = ignore
  if type(db.nextId) ~= "number" then db.nextId = 0 end
  for _, e in ipairs(db.journal) do if type(e.no) ~= "number" then db.nextId = db.nextId + 1; e.no = db.nextId end end
  if type(db.seenUpTo) ~= "number" then db.seenUpTo = db.nextId end
  db.session = (type(db.session) == "number" and db.session or 0) + 1
  P.session = db.session
  P.db = db
  P.SetupChar()
  -- the client build: a new one is worth a line in the log (it tells a patch from a hotfix)
  local version, build = call(GetBuildInfo)
  build = str(build) or (num(build) and tostring(build))
  P.build = build and ((str(version) and (version .. ".") or "") .. build) or nil
  if P.build then
    if db.build and db.build ~= P.build then
      P.AddEntry({ k = "build", key = "build", n = "Client", o = db.build, v = P.build })
    end
    db.build = P.build
  end
end

local function hookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Spell then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Spell, function(tt, data)
      if tt == GameTooltip or tt == ItemRefTooltip then P.AddToTooltip(tt, type(data) == "table" and data.id or nil) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetSpell", function(tt)
      local okk, _, id = pcall(tt.GetSpell, tt)
      if okk then P.AddToTooltip(tt, id) end
    end)
  end
end

function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= P.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "TUNEBOOK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function P.Init()
  if P.ready then return end
  P.ready = true
  P.Setup()
  P.loginAt = now()
  hookTooltips()
  -- /tunebook always; the short /tune only when nothing else uses it
  SLASH_TUNEBOOK1 = "/tunebook"
  if P.SlashFree("/tune") then SLASH_TUNEBOOK2 = "/tune"; P.CMD = "/tune" else SLASH_TUNEBOOK2 = nil; P.CMD = "/tunebook" end
  SlashCmdList.TUNEBOOK = P.Slash
  -- spell data fills in after login: the first look is a few seconds later, and quiet either way
  P.RequestScan("login", P.SCAN_DELAY)
end

local LEARN = { LEARNED_SPELL_IN_SKILL_LINE = true, LEARNED_SPELL_IN_TAB = true, SKILL_LINES_CHANGED = true,
  PLAYER_LEVEL_UP = true, TRAINER_SHOW = true, CHARACTER_POINTS_CHANGED = true, PLAYER_TALENT_UPDATE = true,
  TRAIT_CONFIG_UPDATED = true, UNLEARNED_SPELL_IN_SKILL_LINE = true }
-- (shapeshifting is not a reason to look again: the form is part of the context of the next look anyway)
local RESCAN = { SPELLS_CHANGED = true, PLAYER_EQUIPMENT_CHANGED = true, UNIT_PET = true, SPELL_DATA_LOAD_RESULT = true }

function P.OnEvent(_, e, a1)
  if e == "PLAYER_LOGIN" then P.Init(); return end
  if not P.db or not P.char then return end
  if e == "PLAYER_LOGOUT" then return end   -- the learned flag (if set) stays in the saved variables
  if P.Paused() then return end
  if e == "UNIT_PET" and (secret(a1) or a1 ~= "player") then return end
  if e == "PLAYER_REGEN_ENABLED" then
    if P.dirty then P.RequestScan("combat") end
    if P.deliverAfterCombat then P.deliverAfterCombat = nil; P.Deliver() end
    return
  end
  if LEARN[e] then
    -- the client fires several of these while logging in; only what happens after the first look counts
    if P.sessionScans and P.sessionScans > 0 then P.NoteLearned() end
    P.RequestScan("learned")
    return
  end
  if RESCAN[e] then
    if inCombat() then P.dirty = true; return end
    P.RequestScan(e)
  end
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_REGEN_ENABLED", "SPELLS_CHANGED", "PLAYER_EQUIPMENT_CHANGED",
  "UNIT_PET", "SPELL_DATA_LOAD_RESULT", "LEARNED_SPELL_IN_SKILL_LINE", "UNLEARNED_SPELL_IN_SKILL_LINE",
  "SKILL_LINES_CHANGED", "PLAYER_LEVEL_UP", "TRAINER_SHOW", "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE",
  "TRAIT_CONFIG_UPDATED" }) do
  pcall(P.frame.RegisterEvent, P.frame, e)   -- events the client does not know are skipped
end
P.frame:SetScript("OnEvent", P.OnEvent)
