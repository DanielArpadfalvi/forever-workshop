-- Stackwise: will this consumable actually do anything right now?
-- WoW: Forever changed the stacking rules (one flask; elixirs, jujus and scrolls "1 per stat, only the highest counts",
-- also against Fortitude / Arcane Intellect / Divine Spirit; one Well Fed; one alcohol; one Blasted Lands buff), and the
-- guides disagree on what is confirmed. Raids opened Dec 9 and consumables are expensive.
-- * Item tooltips (out of combat): adds / partly wasted / wasted / replaces / refreshes, against the buffs you have now.
-- * /stk: your consumable buffs per stat (which one counts, which one is wasted), every consumable in your bags with a
--   verdict, and a Use button (out of combat, a click).
-- * After you use one: a receipt, and a check against your own character sheet (UnitStat etc., out of combat) that
--   learns how this client really stacks, so the verdicts follow Forever rather than a guide.
-- Effects and amounts are read from the client's own tooltips. Nothing is sent unless you press Share.
Stackwise = {}
local S = Stackwise
S.VERSION = "0.1.2"
S.SETTLE = 1.2          -- seconds after a use before the stats are compared
S.FOOD_WAIT = 40        -- seconds to wait for Well Fed after you start eating
S.LOG_MAX = 40
S.SPELLS_MAX = 400
S.MAX_TEXT = 300

-- Secret values (12.x) are treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v then return v end end
S.isSecret, S.str, S.num = isSecret, str, num
S.Now = function() return (GetTime and num(GetTime())) or 0 end

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
S.call = call

local db, me
local session = { combat = false, memo = {}, auraMemo = {}, bagSpells = {}, pending = nil, equipSeq = 0, base = nil, auras = nil }
S.session = session

local function now() return (time and time()) or 0 end
local function clock() return (GetTime and num(GetTime())) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff8fb3ffStackwise:|r " .. msg) end end
S.say = say
function S.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
S.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end end
local function render() if S.Render then pcall(S.Render) end end
local function lower(s) return s and s:lower() or "" end

-- Stats -------------------------------------------------------------------------------------------------------------------
S.STAT_ORDER = { "str", "agi", "sta", "int", "spi", "ap", "rap", "sp", "heal", "crit", "scrit", "hit", "dodge", "armor",
  "hp", "mp5", "hp5", "fire", "frost", "nature", "shadow", "arcane", "resall" }
S.STAT_LABEL = { str = "Strength", agi = "Agility", sta = "Stamina", int = "Intellect", spi = "Spirit", ap = "Attack Power",
  rap = "Ranged Attack Power", sp = "Spell Damage", heal = "Healing", crit = "% Crit", scrit = "% Spell Crit", hit = "% Hit",
  dodge = "% Dodge", armor = "Armor", hp = "Max Health", mp5 = "Mana per 5 sec", hp5 = "Health per 5 sec",
  fire = "Fire Resistance", frost = "Frost Resistance", nature = "Nature Resistance", shadow = "Shadow Resistance",
  arcane = "Arcane Resistance", resall = "All Resistances" }
S.PERCENT = { crit = true, scrit = true, hit = true, dodge = true }
-- Longest phrases first, so "ranged attack power" is not read as "attack power".
S.PHRASES = {
  { "damage and healing done by magical spells and effects", { "sp", "heal" } },
  { "damage done by magical spells and effects", { "sp" } },
  { "healing done by magical spells and effects", { "heal" } },
  { "healing done by spells and effects", { "heal" } },
  { "critical strike chance with spells", { "scrit" } },
  { "chance to get a critical strike with spells", { "scrit" } },
  { "spell critical strike chance", { "scrit" } },
  { "chance to get a critical strike", { "crit" } },
  { "critical strike chance", { "crit" } },
  { "ranged attack power", { "rap" } },
  { "resistance to all schools of magic", { "resall" } },
  { "all resistances", { "resall" } },
  { "fire resistance", { "fire" } }, { "frost resistance", { "frost" } }, { "nature resistance", { "nature" } },
  { "shadow resistance", { "shadow" } }, { "arcane resistance", { "arcane" } },
  { "attack power", { "ap" } },
  { "spell damage", { "sp" } }, { "spell power", { "sp", "heal" } },
  { "healing", { "heal" } },
  { "maximum health", { "hp" } }, { "max health", { "hp" } },
  { "chance to hit", { "hit" } },
  { "chance to dodge", { "dodge" } },
  { "strength", { "str" } }, { "agility", { "agi" } }, { "stamina", { "sta" } }, { "intellect", { "int" } },
  { "spirit", { "spi" } }, { "armor", { "armor" } },
}

-- Stat keys named in a piece of text, in order of appearance (each character used once).
function S.StatsIn(text)
  text = lower(text)
  local used, found = {}, {}
  for _, p in ipairs(S.PHRASES) do
    local init = 1
    while true do
      local a, b = text:find(p[1], init, true)
      if not a then break end
      local free = true
      for i = a, b do if used[i] then free = false; break end end
      if free then
        for i = a, b do used[i] = true end
        for _, k in ipairs(p[2]) do found[#found + 1] = { pos = a, key = k } end
      end
      init = b + 1
    end
  end
  table.sort(found, function(x, y) return x.pos < y.pos end)
  local out, seen = {}, {}
  for _, f in ipairs(found) do if not seen[f.key] then seen[f.key] = true; out[#out + 1] = f.key end end
  return out
end

-- "Increases Agility by 25 and critical strike chance by 2% for 1 hr." -> { agi = 25, crit = 2 }.
-- Understands "increases X [and Y] by N", "X increased by N", "+N X", "gain N X", "restores N mana every 5 sec".
-- Returns nil when nothing could be read (never "no effect").
function S.ParseEffects(text)
  text = str(text)
  if not text then return nil end
  text = lower(text):sub(1, S.MAX_TEXT)
  text = text:gsub("(%d),(%d%d%d)", "%1%2"):gsub("(%d),(%d%d%d)", "%1%2")   -- "1,200" is one number
  local out, any = {}, false
  local function put(k, n)
    if k and n and n > 0 and (not out[k] or n > out[k]) then out[k] = n; any = true end
  end
  for sentence in (text .. "."):gmatch("([^%.]+)%.") do
    -- regeneration: "restores 8 mana every 5 seconds", "regenerate 8 mana per 5 sec"
    local m = sentence:match("(%d+) mana every 5 sec") or sentence:match("(%d+) mana per 5 sec")
    if m then put("mp5", tonumber(m)); sentence = sentence:gsub("%d+ mana every 5 sec%a*", ""):gsub("%d+ mana per 5 sec%a*", "") end
    local h = sentence:match("(%d+) health every 5 sec") or sentence:match("(%d+) health per 5 sec")
    if h then put("hp5", tonumber(h)); sentence = sentence:gsub("%d+ health every 5 sec%a*", ""):gsub("%d+ health per 5 sec%a*", "") end
    -- drop durations so their numbers are not read as amounts
    sentence = sentence:gsub("for %d+ %a+", ""):gsub("lasts? %d+ %a+", "")
    local last = 1
    local pos = 1
    while true do
      -- the next number, with what is written before and after it
      local a, b, plus, n, pct = sentence:find("([%+]?)(%d+)(%%?)", pos)
      if not a then break end
      local before = sentence:sub(last, a - 1)
      local amount = tonumber(n)
      local afterText = sentence:sub(b + 1, b + 60)
      local keys
      if plus == "+" or before:match("gain%s*$") or before:match("grants?%s*$") then
        -- "+25 agility", "gain 12 stamina and spirit": the stats follow the number
        local tail = afterText:match("^(.-)%s+for%s") or afterText:match("^(.-)%s+and%s+%d") or afterText:match("^(.-)%s+and%s+%+") or afterText
        keys = S.StatsIn(tail)
      elseif before:match("by%s+up%s+to%s*$") or before:match("by%s*$") then
        keys = S.StatsIn(before)
      end
      if keys and #keys > 0 then
        for _, k in ipairs(keys) do
          local isPct = S.PERCENT[k] == true
          if isPct == (pct == "%") or (isPct and pct == "") then put(k, amount) end
        end
      end
      last = b + 1
      pos = b + 1
    end
  end
  return any and out or nil
end

function S.EffectText(stats, sep)
  if type(stats) ~= "table" then return "" end
  local parts = {}
  for _, k in ipairs(S.STAT_ORDER) do
    local n = stats[k]
    if n then
      parts[#parts + 1] = S.PERCENT[k] and ("+" .. n .. S.STAT_LABEL[k]) or ("+" .. n .. " " .. S.STAT_LABEL[k])
    end
  end
  return table.concat(parts, sep or ", ")
end

function S.Clock(sec)
  sec = num(sec)
  if not sec then return "?" end
  sec = math.max(0, math.floor(sec + 0.5))
  if sec >= 3600 then
    local h, m = math.floor(sec / 3600), math.floor((sec % 3600) / 60)
    return h .. "h" .. (m > 0 and (" " .. m .. "m") or "")
  end
  if sec >= 60 then return math.floor(sec / 60) .. "m" end
  return sec .. "s"
end

-- Categories --------------------------------------------------------------------------------------------------------------
-- one: only one active at a time (a new one replaces the old). perstat: the highest per stat counts (elixirs, jujus,
-- scrolls and the three class buffs Forever lists). free: no known limit. cd: shares a cooldown, no buff to judge.
S.CATS = {
  flask = { kind = "one", label = "Flask" },
  food = { kind = "one", label = "Well Fed" },
  alcohol = { kind = "one", label = "Alcohol" },
  blasted = { kind = "one", label = "Blasted Lands" },
  elixir = { kind = "perstat", label = "Elixir" },
  juju = { kind = "perstat", label = "Juju" },
  scroll = { kind = "perstat", label = "Scroll" },
  classbuff = { kind = "perstat", label = "Class buff" },
  special = { kind = "free", label = "Other" },
  potion = { kind = "cd", label = "Potion" },
  regen = { kind = "cd", label = "Healthstone / rune" },
}
S.BLASTED = { [8410] = true, [8411] = true, [8412] = true, [8423] = true, [8424] = true }
S.ALCOHOL = { [21151] = true, [21114] = true, [20709] = true, [18269] = true, [18284] = true, [21721] = true }
S.SPECIAL = { [12217] = true }   -- Dragonbreath Chili: stacks with Well Fed
S.CLASS_BUFFS = {   -- names (English client) and classic spell IDs; the stat is read from the buff when possible
  ["Power Word: Fortitude"] = "sta", ["Prayer of Fortitude"] = "sta",
  ["Arcane Intellect"] = "int", ["Arcane Brilliance"] = "int",
  ["Divine Spirit"] = "spi", ["Prayer of Spirit"] = "spi",
}
S.CLASS_BUFF_IDS = { [1243] = "sta", [1244] = "sta", [1245] = "sta", [2791] = "sta", [10937] = "sta", [10938] = "sta",
  [21562] = "sta", [21564] = "sta", [1459] = "int", [1460] = "int", [1461] = "int", [10156] = "int", [10157] = "int",
  [23028] = "int", [14752] = "spi", [14818] = "spi", [14819] = "spi", [27841] = "spi", [27681] = "spi" }
S.FLASK_AURAS = { ["Flask of the Titans"] = true, ["Distilled Wisdom"] = true, ["Supreme Power"] = true,
  ["Chromatic Resistance"] = true, ["Flask of Petrification"] = true }

-- What kind of consumable an item is, from its ID, name and "Use:" text.
function S.Classify(id, name, use)
  local n, u = lower(name), lower(use)
  if id and S.BLASTED[id] then return "blasted" end
  if id and S.SPECIAL[id] then return "special" end
  if id and S.ALCOHOL[id] then return "alcohol" end
  -- drinks named "Flask of ..." (Flask of Stormwind Tawny: "A typical alcoholic beverage.") are alcohol, and the
  -- reagents Flask of Oil / Flask of Mojo have no "Use:" line: neither is a flask
  if u:find("drunk", 1, true) or u:find("alcohol", 1, true) then return "alcohol" end
  if n:find("flask", 1, true) then return u ~= "" and "flask" or nil end
  if u:find("well fed", 1, true) then return "food" end
  if n:find("^scroll of ") then return "scroll" end
  if n:find("^juju ") then return "juju" end
  if n:find("elixir", 1, true) or n:find("firewater", 1, true) then return "elixir" end
  if n:find("potion", 1, true) then return "potion" end
  if n:find("healthstone", 1, true) or n:find("demonic rune", 1, true) or n:find("dark rune", 1, true)
    or n:find("thistle tea", 1, true) or n:find("^mana %a+$") then return "regen" end
  return nil
end

-- Rules: Forever's published table by default, corrected by what your own client showed (db.rules).
-- Two per-stat buffs of the given categories compete for a stat unless your client showed them stacking.
function S.PairKey(a, b, stat)
  if a > b then a, b = b, a end
  return a .. "+" .. b .. ":" .. stat
end
function S.Compete(catA, catB, stat)
  local ca, cb = S.CATS[catA], S.CATS[catB]
  if not ca or not cb or ca.kind ~= "perstat" or cb.kind ~= "perstat" then return false end
  local r = db and db.rules[S.PairKey(catA, catB, stat)]
  if r and (r.stack or 0) > (r.high or 0) then return false end
  return true
end
function S.RuleSeen(catA, catB, stat)
  local r = db and db.rules[S.PairKey(catA, catB, stat)]
  if not r then return nil end
  if (r.stack or 0) > (r.high or 0) then return "stacks" end
  if (r.high or 0) > 0 then return "highest" end
  return nil
end

-- Items ---------------------------------------------------------------------------------------------------------------------
local function idOf(link)
  if type(link) == "number" then return num(link) end
  link = str(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end
S.IdOf = idOf
function S.NameOf(link) link = str(link); return link and link:match("%[(.-)%]") or nil end

local function colorOf(c)
  if type(c) ~= "table" then return nil end
  return num(c.r), num(c.g), num(c.b)
end
function S.LinesFromData(data)
  if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  local out = {}
  for _, line in ipairs(data.lines) do
    if type(line) == "table" then
      local text = line.leftText
      if text == nil and type(line.args) == "table" then
        for _, a in ipairs(line.args) do if type(a) == "table" and a.field == "leftText" then text = a.stringVal end end
      end
      local r, g, b = colorOf(line.leftColor)
      out[#out + 1] = { text = str(text) or "", r = r, g = g, b = b }
    end
  end
  return out
end

local scanTip
local function scanWith(setter, ...)
  if not CreateFrame then return nil end
  if not scanTip then
    scanTip = CreateFrame("GameTooltip", "StackwiseScanTip", nil, "GameTooltipTemplate")
    if not scanTip then return nil end
  end
  call(scanTip.SetOwner, scanTip, WorldFrame or UIParent, "ANCHOR_NONE")
  call(scanTip.ClearLines, scanTip)
  if type(scanTip[setter]) ~= "function" then return nil end
  call(scanTip[setter], scanTip, ...)
  local n = num(call(scanTip.NumLines, scanTip)) or 0
  if n == 0 then return nil end
  local out = {}
  for i = 1, math.min(n, 40) do
    local fs = _G["StackwiseScanTipTextLeft" .. i]
    out[#out + 1] = { text = fs and str(call(fs.GetText, fs)) or "" }
  end
  call(scanTip.Hide, scanTip)
  return out
end

function S.LinesForLink(link)
  link = str(link)
  if not link then return nil end
  local TI = C_TooltipInfo
  if TI and TI.GetHyperlink then return S.LinesFromData(call(TI.GetHyperlink, link)) end
  return scanWith("SetHyperlink", link)
end

-- The text after "Use:" (the client's own label when it has one).
function S.UseText(lines)
  if type(lines) ~= "table" then return nil end
  local label = str(ITEM_SPELL_TRIGGER_ONUSE) or "Use:"
  for _, l in ipairs(lines) do
    local t = str(l.text)
    if t and t:sub(1, #label) == label then return (t:sub(#label + 1):gsub("^%s+", "")) end
  end
  return nil
end

function S.ItemName(item)
  local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name = call(GII, item)
  name = str(name)
  if not name and C_Item and C_Item.GetItemNameByID then name = str(call(C_Item.GetItemNameByID, idOf(item) or item)) end
  return name
end

function S.ItemSpell(id)
  local f = (C_Item and C_Item.GetItemSpell) or GetItemSpell
  local _, spellId = call(f, id)
  return num(spellId)
end

function S.RequestItem(id)
  id = num(id)
  if id and C_Item and C_Item.RequestLoadItemDataByID then call(C_Item.RequestLoadItemDataByID, id) end
end

-- A consumable: { id, name, link, cat, stats, spellId, use } ; false = not a consumable Stackwise judges ;
-- nil = not loaded yet (asked for; never read as "no effect").
function S.Candidate(link, lines)
  local id = idOf(link)
  if not id then return false end
  local memo = session.memo[id]
  if memo ~= nil then
    if memo and link and memo.link ~= link then
      local c = {}
      for k, v in pairs(memo) do c[k] = v end
      c.link = str(link)
      return c
    end
    return memo
  end
  local name = S.ItemName(link)
  if not name then S.RequestItem(id); return nil end
  if not lines then
    if inCombat() then return nil end
    lines = S.LinesForLink(link)
  end
  if not lines or #lines == 0 then S.RequestItem(id); return nil end
  local use = S.UseText(lines)
  local cat = S.Classify(id, name, use)
  if not cat then session.memo[id] = false; return false end
  local c = { id = id, name = name, link = str(link), cat = cat, stats = S.ParseEffects(use), use = use, spellId = S.ItemSpell(id) }
  if c.cat == "food" and not c.stats then
    -- buff food whose effect line could not be read: still food, amounts unknown
    c.unread = true
  end
  session.memo[id] = c
  if c.spellId then S.RememberSpell(c.spellId, c) end
  return c
end

-- spell ID (of the item's use) -> what it is, kept account-wide so a buff is recognised after the bag is empty.
function S.RememberSpell(spellId, c)
  if not db or not spellId then return end
  local rec = db.spells[spellId]
  if not rec then
    local n = 0
    for _ in pairs(db.spells) do n = n + 1 end
    if n >= S.SPELLS_MAX then return end
    rec = {}
    db.spells[spellId] = rec
  end
  rec.cat, rec.name, rec.item = c.cat, c.name, c.id
  if c.stats then rec.stats = c.stats end
  session.auraMemo = {}
end

-- Buffs on you ----------------------------------------------------------------------------------------------------------------
local function auraAt(i)
  local A = C_UnitAuras
  if A and (A.GetBuffDataByIndex or A.GetAuraDataByIndex) then
    local d
    if A.GetBuffDataByIndex then d = call(A.GetBuffDataByIndex, "player", i)
    else d = call(A.GetAuraDataByIndex, "player", i, "HELPFUL") end
    if type(d) ~= "table" then return nil, true end
    return { name = str(d.name), spellId = num(d.spellId), expires = num(d.expirationTime), duration = num(d.duration),
      inst = num(d.auraInstanceID), source = str(d.sourceUnit), index = i }
  end
  if UnitBuff then
    local name, _, _, _, duration, expires, source, _, _, spellId = call(UnitBuff, "player", i)
    if name == nil then return nil, true end
    return { name = str(name), spellId = num(spellId), expires = num(expires), duration = num(duration), source = str(source), index = i }
  end
  return nil, true
end

function S.AuraLines(a)
  local TI = C_TooltipInfo
  if TI and a.inst and TI.GetUnitBuffByAuraInstanceID then
    local l = S.LinesFromData(call(TI.GetUnitBuffByAuraInstanceID, "player", a.inst))
    if l then return l end
  end
  if TI and TI.GetUnitAura then return S.LinesFromData(call(TI.GetUnitAura, "player", a.index, "HELPFUL")) end
  return scanWith("SetUnitBuff", "player", a.index)
end

-- What a buff is: cat and stats, from what Stackwise saw you use, the class buff list, or the buff's own tooltip.
function S.Describe(a, noTooltip)
  local rec = a.spellId and db and db.spells[a.spellId]
  local cat, stats, item
  if rec then cat, stats, item = rec.cat, rec.stats, rec.item end
  if not cat and a.spellId and session.bagSpells[a.spellId] then
    local c = session.bagSpells[a.spellId]
    cat, stats, item = c.cat, c.stats, c.id
  end
  local classStat = (a.spellId and S.CLASS_BUFF_IDS[a.spellId]) or (a.name and S.CLASS_BUFFS[a.name])
  if not cat and classStat then cat = "classbuff" end
  if not cat and a.name then
    if a.name == "Well Fed" or a.name == (str(WELL_FED) or "Well Fed") then cat = "food"
    elseif S.FLASK_AURAS[a.name] or a.name:find("^Flask of ") then cat = "flask"
    elseif a.name:find("^Juju ") then cat = "juju"
    elseif a.name:find("Elixir") then cat = "elixir" end
  end
  if not cat then return nil end
  if (not stats or cat == "food" or cat == "classbuff") and not noTooltip then
    local lines = S.AuraLines(a)
    local text = {}
    for i, l in ipairs(lines or {}) do if i > 1 and str(l.text) then text[#text + 1] = l.text end end
    local parsed = S.ParseEffects(table.concat(text, ". "))
    if parsed then stats = parsed end
  end
  if cat == "classbuff" and not stats and classStat then stats = { [classStat] = false } end   -- stat known, amount not
  return cat, stats, item
end

S.EATING = { Food = true, Drink = true, Refreshment = true }   -- the buff while you eat or drink, not a result

-- Every readable buff: { key, name, spellId, ... }. The key does not depend on the buff's position in the list (the
-- instance ID, or spell+name with a counter for a second copy), so a buff keeps its key when another one comes or goes.
function S.RawAuras()
  local out, seen = {}, {}
  for i = 1, 60 do
    local a, done = auraAt(i)
    if done then break end
    if a and (a.name or a.spellId) then
      local base = a.inst and ("i" .. a.inst) or ((a.spellId or 0) .. ":" .. (a.name or "?"))
      seen[base] = (seen[base] or 0) + 1
      a.key = seen[base] > 1 and (base .. "#" .. seen[base]) or base
      out[#out + 1] = a
    end
  end
  return out
end

-- Consumable buffs on you now: { key, name, spellId, left, cat, stats, item }. Unreadable (secret) buffs are skipped.
function S.ReadAuras(raw)
  local out = {}
  local t = clock()
  for _, a in ipairs(raw or S.RawAuras()) do
   if not S.EATING[a.name or ""] then
    local memoKey = a.key .. ":" .. tostring(a.spellId)
    local m = session.auraMemo[memoKey]
    local cat, stats, item
    if m then cat, stats, item = m.cat, m.stats, m.item
    else
      cat, stats, item = S.Describe(a, inCombat())
      if cat and not inCombat() then session.auraMemo[memoKey] = { cat = cat, stats = stats, item = item } end
    end
    if cat then
      out[#out + 1] = { key = a.key, name = a.name or ("spell " .. a.spellId), spellId = a.spellId, cat = cat, stats = stats,
        item = item, expires = (a.expires and a.expires > 0) and a.expires or nil,
        left = (a.expires and a.expires > 0) and (a.expires - t) or nil }
    end
   end
  end
  return out
end

-- Judging -----------------------------------------------------------------------------------------------------------------------
-- c: a candidate; auras: S.ReadAuras(). Returns
-- { kind = "adds"|"partly"|"wasted"|"maybe"|"replaces"|"refresh"|"unknown"|"cooldown",
--   gains = { stat = n }, lost = { { stat, by = aura, amount } }, beats = { { stat, aura, amount } }, replaces, refresh }
function S.Judge(c, auras)
  local v = { gains = {}, lost = {}, beats = {}, cat = c and c.cat }
  if not c or not c.cat then v.kind = "unknown"; return v end
  local info = S.CATS[c.cat]
  auras = auras or {}
  for _, a in ipairs(auras) do
    if c.spellId and a.spellId == c.spellId then v.refresh = a end
  end
  if info.kind == "cd" then v.kind = "cooldown"; return v end
  if info.kind == "one" then
    if v.refresh then v.kind = "refresh"; return v end
    for _, a in ipairs(auras) do
      if a.cat == c.cat then v.replaces = a; break end
    end
    v.kind = v.replaces and "replaces" or "adds"
    if c.stats then for k, n in pairs(c.stats) do v.gains[k] = n end end
    return v
  end
  if info.kind == "free" then
    v.kind = v.refresh and "refresh" or "adds"
    if c.stats then for k, n in pairs(c.stats) do v.gains[k] = n end end
    return v
  end
  -- per stat: the highest of the competing buffs counts
  if not c.stats then v.kind = v.refresh and "refresh" or "unknown"; return v end
  local gained, lost, maybe = 0, 0, 0
  for _, k in ipairs(S.STAT_ORDER) do
    local n = c.stats[k]
    if n then
      local best, bestN, unknownBy
      for _, a in ipairs(auras) do
        if a ~= v.refresh and a.stats and a.stats[k] ~= nil and S.Compete(c.cat, a.cat, k) then
          local an = a.stats[k]
          if an == false then unknownBy = unknownBy or a
          elseif not bestN or an > bestN then best, bestN = a, an end
        end
      end
      if best and bestN >= n then
        v.lost[#v.lost + 1] = { stat = k, by = best, amount = n, theirs = bestN }
        lost = lost + 1
      elseif unknownBy then   -- a rival of unknown amount may beat it: never counted as a sure gain
        v.lost[#v.lost + 1] = { stat = k, by = unknownBy, amount = n, unsure = true }
        maybe = maybe + 1
      else
        v.gains[k] = n - (bestN or 0)
        if best then v.beats[#v.beats + 1] = { stat = k, aura = best, amount = bestN } end
        gained = gained + 1
      end
    end
  end
  if v.refresh and lost == 0 and maybe == 0 then v.kind = "refresh"
  elseif gained == 0 and lost > 0 then v.kind = "wasted"
  elseif gained == 0 and maybe > 0 then v.kind = "maybe"
  elseif lost > 0 or maybe > 0 then v.kind = "partly"
  else v.kind = "adds" end
  return v
end

-- Which of your active per-stat buffs count: { aura, wins = { stats }, loses = { { stat, to } } } per aura.
-- Ties: the one with more time left counts (the other runs out first anyway).
function S.Standing(auras)
  local out = {}
  for _, a in ipairs(auras) do
    if S.CATS[a.cat] and S.CATS[a.cat].kind == "perstat" and a.stats then
      local row = { aura = a, wins = {}, loses = {} }
      for k, n in pairs(a.stats) do
        if n then
          local beaten
          for _, b in ipairs(auras) do
            if b ~= a and b.stats and b.stats[k] and S.Compete(a.cat, b.cat, k) then
              local bn = b.stats[k]
              if bn > n or (bn == n and (b.left or 1e9) > (a.left or 1e9)) or (bn == n and (b.left or 1e9) == (a.left or 1e9) and b.key < a.key) then
                beaten = b
              end
            end
          end
          if beaten then row.loses[#row.loses + 1] = { stat = k, to = beaten } else row.wins[#row.wins + 1] = k end
        end
      end
      table.sort(row.wins)
      table.sort(row.loses, function(x, y) return x.stat < y.stat end)
      out[#out + 1] = row
    end
  end
  return out
end

-- Wasted buffs right now (every stat beaten): list of rows from S.Standing.
function S.Wasted(auras)
  local out = {}
  for _, r in ipairs(S.Standing(auras or S.ReadAuras())) do
    if #r.wins == 0 and #r.loses > 0 then out[#out + 1] = r end
  end
  return out
end

-- Cooldowns ------------------------------------------------------------------------------------------------------------------------
function S.Cooldown(id, bag, slot)
  local start, dur, enabled
  if bag and slot then
    local f = (C_Container and C_Container.GetContainerItemCooldown) or GetContainerItemCooldown
    start, dur, enabled = call(f, bag, slot)
  end
  if not num(start) and id then
    local f = (C_Item and C_Item.GetItemCooldown) or GetItemCooldown
    start, dur, enabled = call(f, id)
  end
  start, dur = num(start), num(dur)
  if not start or not dur or start <= 0 or dur <= 1.5 then return 0 end
  return math.max(0, start + dur - clock())
end

-- Text ---------------------------------------------------------------------------------------------------------------------------
local function auraTitle(a)
  local s = a.name
  if a.stats then
    local e = S.EffectText(a.stats)
    if e ~= "" then s = s .. " (" .. e .. ")" end
  end
  if a.left then s = s .. ", " .. S.Clock(a.left) .. " left" end
  return s
end
S.AuraTitle = auraTitle

local function statAmount(k, n)
  if n == nil or n == false then return S.STAT_LABEL[k] end
  return "+" .. n .. (S.PERCENT[k] and "" or " ") .. S.STAT_LABEL[k]
end
S.StatAmount = statAmount

S.COLORS = { adds = { 0.3, 1, 0.3 }, partly = { 1, 0.65, 0.2 }, wasted = { 1, 0.35, 0.3 }, maybe = { 1, 0.65, 0.2 },
  replaces = { 1, 0.65, 0.2 }, refresh = { 0.55, 0.75, 1 }, unknown = { 0.7, 0.7, 0.7 }, cooldown = { 1, 0.65, 0.2 },
  ready = { 0.3, 1, 0.3 }, loading = { 0.7, 0.7, 0.7 } }

-- Plain lines (no colour codes) for a verdict.
function S.VerdictLines(c, v, cd)
  local out = {}
  local function add(t, kind) out[#out + 1] = { text = t, kind = kind } end
  if v.kind == "cooldown" then
    if cd and cd > 0 then add("shared cooldown: ready in " .. S.Clock(cd), "cooldown") else add("ready (shares a cooldown with others of its kind)", "ready") end
    return out
  end
  if v.kind == "unknown" then add("can't read what this does; not judged", "unknown"); return out end
  if v.kind == "refresh" then
    add("refreshes " .. auraTitle(v.refresh) .. (v.refresh.left and v.refresh.left > 600 and " - early?" or ""), "refresh")
    return out
  end
  if v.kind == "replaces" then
    add("replaces " .. auraTitle(v.replaces) .. " (one " .. S.CATS[c.cat].label .. " at a time)", "replaces")
    local e = S.EffectText(v.gains)
    if e ~= "" then add("gives " .. e, "adds") end
    return out
  end
  local gains = S.EffectText(v.gains)
  if v.kind == "adds" then
    add(gains ~= "" and ("adds " .. gains) or "stacks with what you have", "adds")
  elseif v.kind == "wasted" then
    add("wasted: only the highest per stat counts", "wasted")
  elseif v.kind == "partly" then
    add("partly wasted: counts " .. gains, "partly")
  elseif v.kind == "maybe" then
    add("may be wasted (the active buff's amount is not readable)", "maybe")
  end
  for _, l in ipairs(v.lost) do
    local seen = S.RuleSeen(c.cat, l.by.cat, l.stat)
    add("  " .. statAmount(l.stat, l.amount) .. ": " .. (l.unsure and "maybe beaten by " or "beaten by ") .. auraTitle(l.by)
      .. (seen == "highest" and " (seen on your character)" or ""), l.unsure and "maybe" or "wasted")
  end
  for _, b in ipairs(v.beats) do
    add("  outdoes " .. b.aura.name .. " (" .. statAmount(b.stat, b.amount) .. "), which stops counting", "partly")
  end
  return out
end

-- Tooltip -----------------------------------------------------------------------------------------------------------------------
function S.TooltipLines(link, lines)
  if inCombat() then return {} end
  local c = S.Candidate(link, lines)
  if not c then return {} end
  local v = S.Judge(c, S.ReadAuras())
  local cd = (v.kind == "cooldown") and S.Cooldown(c.id) or nil
  local out = {}
  for i, l in ipairs(S.VerdictLines(c, v, cd)) do
    local col = S.COLORS[l.kind] or S.COLORS.unknown
    out[#out + 1] = { text = (i == 1 and "Stackwise: " or "") .. l.text, r = col[1], g = col[2], b = col[3] }
  end
  return out
end

function S.OnTooltip(tip, data)
  if not db or not db.opts.tooltip or S.Paused() or not tip or inCombat() then return end
  local link
  if tip.GetItem then local _, l = call(tip.GetItem, tip); link = str(l) end
  if not link and type(data) == "table" then link = str(data.hyperlink) end
  if not link then return end
  local lines = S.LinesFromData(data)
  for _, l in ipairs(S.TooltipLines(link, lines)) do call(tip.AddLine, tip, l.text, l.r, l.g, l.b, true) end
end

-- Bags ------------------------------------------------------------------------------------------------------------------------------
function S.Bags()
  local B = Enum and Enum.BagIndex
  if type(B) == "table" and B.Backpack then
    local bags = {}
    for name, v in pairs(B) do
      if type(v) == "number" and type(name) == "string" and (name == "Backpack" or name:match("^Bag_%d+$")) then bags[#bags + 1] = v end
    end
    table.sort(bags)
    return bags
  end
  local bags = {}
  for i = 0, (NUM_BAG_SLOTS or 4) do bags[#bags + 1] = i end
  return bags
end

local function numSlots(bag)
  local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  return num(call(f, bag)) or 0
end

function S.ItemAt(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = call(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) ~= "table" then return nil end
    local id = num(info.itemID)
    if not id then return nil end
    return { id = id, link = str(info.hyperlink), count = num(info.stackCount) or 1, locked = info.isLocked == true }
  end
  local _, count, locked, _, _, _, link, _, _, id = call(GetContainerItemInfo, bag, slot)
  id = num(id) or idOf(link)
  if not id then return nil end
  return { id = id, link = str(link), count = num(count) or 1, locked = (not isSecret(locked)) and locked == true }
end

-- Consumables in your bags, one row per exact item link (two stacks of one item are one row):
-- { key, link, id, name, count, bag, slot, c, v, cd, loading }.
function S.ScanBags(auras)
  auras = auras or S.ReadAuras()
  local rows, byKey = {}, {}
  for _, bag in ipairs(S.Bags()) do
    for slot = 1, math.min(numSlots(bag), 200) do
      local it = S.ItemAt(bag, slot)
      if it then
        local key = "i:" .. (it.link or tostring(it.id))
        local row = byKey[key]
        if row then
          row.count = row.count + it.count
        else
          local c = S.Candidate(it.link or it.id)
          if c == nil then
            row = { key = key, link = it.link, id = it.id, name = S.NameOf(it.link) or ("item " .. it.id), count = it.count,
              bag = bag, slot = slot, loading = true }
          elseif c then
            row = { key = key, link = it.link, id = it.id, name = c.name, count = it.count, bag = bag, slot = slot, c = c }
            if c.spellId then session.bagSpells[c.spellId] = c end
          end
          if row then byKey[key] = row; rows[#rows + 1] = row end
        end
      end
    end
  end
  local rank = { adds = 1, partly = 2, replaces = 3, cooldown = 4, refresh = 5, maybe = 6, unknown = 7, wasted = 8 }
  for _, r in ipairs(rows) do
    if r.c then
      r.v = S.Judge(r.c, auras)
      if r.v.kind == "cooldown" then r.cd = S.Cooldown(r.id, r.bag, r.slot) end
    end
  end
  table.sort(rows, function(a, b)
    local ra = a.loading and 9 or rank[a.v.kind] or 7
    local rb = b.loading and 9 or rank[b.v.kind] or 7
    if ra ~= rb then return ra < rb end
    if a.name ~= b.name then return a.name < b.name end
    return a.key < b.key
  end)
  return rows
end

-- spell ID -> consumable, for every consumable you carry (kept for the session: the last one of a stack is gone from
-- the bag by the time its buff arrives).
function S.IndexBags()
  if inCombat() then return end
  for _, bag in ipairs(S.Bags()) do
    for slot = 1, math.min(numSlots(bag), 200) do
      local it = S.ItemAt(bag, slot)
      if it then
        local c = S.Candidate(it.link or it.id)
        if c and c.spellId then session.bagSpells[c.spellId] = c end
      end
    end
  end
end

-- The bag slot holding exactly this link now (another item, or another copy with a different link, is not it).
-- allowLocked: the item in its known slot still counts while it is locked (being used right now).
function S.Locate(row, allowLocked)
  if not row then return nil end
  local it = row.bag and S.ItemAt(row.bag, row.slot)
  if it and it.id == row.id and (not row.link or it.link == row.link) and (allowLocked or not it.locked) then return row.bag, row.slot end
  for _, bag in ipairs(S.Bags()) do
    for slot = 1, math.min(numSlots(bag), 200) do
      local x = S.ItemAt(bag, slot)
      if x and x.id == row.id and (not row.link or x.link == row.link) and not x.locked then return bag, slot end
    end
  end
  return nil
end

-- Your character sheet (out of combat only; secret or missing values are left out) ---------------------------------------------
function S.ReadStats()
  if inCombat() then return nil end
  local s = {}
  for i, k in ipairs({ "str", "agi", "sta", "int", "spi" }) do
    local _, eff = call(UnitStat, "player", i)
    s[k] = num(eff)
  end
  local base, pos, neg = call(UnitAttackPower, "player")
  if num(base) and num(pos) and num(neg) then s.ap = base + pos + neg end
  base, pos, neg = call(UnitRangedAttackPower, "player")
  if num(base) and num(pos) and num(neg) then s.rap = base + pos + neg end
  local sp
  for school = 2, 7 do
    local v = num(call(GetSpellBonusDamage, school))
    if v and (not sp or v > sp) then sp = v end
  end
  s.sp = sp
  s.heal = num(call(GetSpellBonusHealing))
  local _, armor = call(UnitArmor, "player")
  s.armor = num(armor)
  for school, k in pairs({ [2] = "fire", [3] = "nature", [4] = "frost", [5] = "shadow", [6] = "arcane" }) do
    local _, total = call(UnitResistance, "player", school)
    s[k] = num(total)
  end
  return s
end

-- The last quiet moment: stats and buffs before a consumable is used (taken out of combat, nothing pending).
-- The one before it is kept too: the game may report the new buff a moment before the cast itself.
-- A few recent snapshots are kept (a buff can be updated more than once before the cast event arrives), and the time
-- each buff was first seen. Stats read right after a gear change or level-up are not trusted (seq -1): the character
-- sheet catches up a moment later.
S.HISTORY = 6
function S.Snapshot()
  if inCombat() or session.pending then return end
  local raw = S.RawAuras()
  local t = clock()
  local settled = t - (session.seqAt or -1e9) >= S.SETTLE
  local snap = { base = S.ReadStats(), raw = raw, auras = S.ReadAuras(raw), at = t, seq = settled and session.equipSeq or -1 }
  local seen, old = {}, session.firstSeen or {}
  for _, a in ipairs(raw) do seen[a.key] = old[a.key] or t end
  session.firstSeen = seen
  session.history = session.history or {}
  table.insert(session.history, 1, snap)
  while #session.history > S.HISTORY do table.remove(session.history) end
  session.base, session.raw, session.auras, session.baseSeq, session.snapAt = snap.base, raw, snap.auras, snap.seq, t
end

-- Snapshot to judge a cast of spellId by: the latest one that does not yet hold this cast's new buff.
function S.BeforeCast(spellId)
  local hist = session.history or {}
  local cur = hist[1]
  if not cur then
    local raw = S.RawAuras()
    return { base = S.ReadStats(), auras = S.ReadAuras(raw), raw = raw, seq = session.equipSeq }
  end
  local t, fresh, any = clock(), {}, false
  for _, a in ipairs(cur.raw or {}) do
    local first = session.firstSeen and session.firstSeen[a.key]
    if a.spellId == spellId and first and t - first < 1 then fresh[a.key] = true; any = true end
  end
  if not any then return cur end
  for _, s in ipairs(hist) do
    local clean = true
    for _, a in ipairs(s.raw or {}) do if fresh[a.key] then clean = false; break end end
    if clean then return s end
  end
  -- every kept snapshot already holds it: judge without it, and do not check the sheet
  local auras, raw = {}, {}
  for _, a in ipairs(cur.auras or {}) do if not fresh[a.key] then auras[#auras + 1] = a end end
  for _, a in ipairs(cur.raw or {}) do if not fresh[a.key] then raw[#raw + 1] = a end end
  return { auras = auras, raw = raw, seq = -1 }
end

-- After a use ----------------------------------------------------------------------------------------------------------------------
-- UNIT_SPELLCAST_SUCCEEDED for you with the spell of a consumable you carry (or have used before): judge it against the
-- buffs you had just before (the new buff is not part of that), then wait for the buff and compare your stats.
function S.OnCast(unit, spellId)
  if unit ~= "player" or not db or S.Paused() then return end
  spellId = num(spellId)
  if not spellId then return end
  local c = session.bagSpells[spellId]
  if not c and not inCombat() then S.IndexBags(); c = session.bagSpells[spellId] end
  if not c then
    local rec = db.spells[spellId]
    if rec and rec.cat then c = { id = rec.item, name = rec.name, cat = rec.cat, stats = rec.stats, spellId = spellId } end
  end
  if not c or not S.CATS[c.cat] or S.CATS[c.cat].kind == "cd" then return end
  if inCombat() then session.pending = nil; return end
  local snap = S.BeforeCast(spellId)
  local before = snap.auras
  session.pending = {
    c = c, spellId = spellId, at = clock(), v = S.Judge(c, before), beforeAuras = before, beforeRaw = snap.raw or {},
    before = snap.base, baseSeq = snap.seq, seq = session.equipSeq,
    food = (c.cat == "food"), deadline = clock() + ((c.cat == "food") and S.FOOD_WAIT or 6),
  }
  local p = session.pending
  after(S.SETTLE, function() S.CheckPending(p) end)
  if p.food then after(S.FOOD_WAIT + 0.5, function() S.CheckPending(p, true) end) end
end

-- The buff that came from this use: same spell, or (food) a new Well Fed.
local function resultAura(p, auras)
  local had = {}
  for _, a in ipairs(p.beforeAuras) do had[a.key] = a end
  local fresh = {}
  for _, a in ipairs(auras) do if not had[a.key] then fresh[#fresh + 1] = a end end
  if p.food then
    -- the meal's own spell is the eating buff; the result is a new Well Fed
    for _, a in ipairs(fresh) do if a.cat == "food" and a.spellId ~= p.spellId then return a, fresh end end
    return nil, fresh
  end
  for _, a in ipairs(fresh) do if a.spellId and a.spellId == p.spellId then return a, fresh end end
  -- a refresh keeps the same buff: same spell, a later expiry
  for _, a in ipairs(auras) do
    local old = had[a.key]
    if old and a.spellId == p.spellId and a.expires and old.expires and a.expires > old.expires + 1 then return a, fresh end
  end
  return nil, fresh
end

function S.ClearPending(why)
  if session.pending then session.pending = nil end
  session.lastCancel = why
end

-- Eating stopped before Well Fed (you stood up or moved): nothing happened, nothing is logged.
function S.EatingStopped(auras)
  local p = session.pending
  if not p or not p.food then return false end
  local eating = false
  for _, a in ipairs(auras or {}) do if a.name == "Food" or a.name == "Refreshment" then eating = true end end
  return not eating
end

function S.CheckPending(p, final)
  if not p or p ~= session.pending then return end
  if inCombat() then S.ClearPending("combat"); return end
  local auras = S.ReadAuras()
  local res, fresh = resultAura(p, auras)
  if not res then
    if p.food and not final and clock() < p.deadline then
      -- still eating: look again after the next buff change (OnAura) or at the deadline
      return
    end
    S.ClearPending("no buff")   -- cancelled, interrupted, or the item gave no buff
    return
  end
  session.pending = nil
  S.Finish(p, res, fresh, auras)
end

-- UNIT_AURA on you while a use is pending.
function S.OnAura()
  local p = session.pending
  if not p then return end
  if inCombat() then S.ClearPending("combat"); return end
  if p.food then
    local raw = S.RawAuras()
    local auras = S.ReadAuras(raw)
    if resultAura(p, auras) then
      after(S.SETTLE, function() S.CheckPending(p, true) end)
    elseif clock() - p.at > 1 and S.EatingStopped(raw) then
      S.ClearPending("stood up")
    end
  end
end

-- Compare: what the rule model predicted vs what your character sheet shows.
function S.Verify(p, res, fresh)
  local before, afterS = p.before, S.ReadStats()
  if not before or not afterS then return nil end
  if p.seq ~= session.equipSeq or p.baseSeq ~= p.seq then return nil end   -- gear changed: the numbers mean nothing
  -- every other buff (consumable or not: a Blessing landing would move the numbers) must be as it was, apart from the
  -- new buff, the one it replaced, and the eating / drinking buff
  local eatingNames = { Food = true, Drink = true, Refreshment = true }
  local allowed = { [res.key] = true }
  if p.v.replaces then allowed[p.v.replaces.key] = true end
  if p.v.refresh then allowed[p.v.refresh.key] = true end
  local nowRaw = S.RawAuras()
  local had, has = {}, {}
  for _, a in ipairs(p.beforeRaw or {}) do had[a.key] = a end
  for _, a in ipairs(nowRaw) do has[a.key] = a end
  for k, a in pairs(has) do if not had[k] and not allowed[k] and not eatingNames[a.name or ""] then return nil end end
  for k, a in pairs(had) do if not has[k] and not allowed[k] and not eatingNames[a.name or ""] then return nil end end
  local stats = (res and res.stats) or p.c.stats
  if not stats then return nil end
  local out = {}
  for k, n in pairs(stats) do
    if n and before[k] and afterS[k] then
      local actual = afterS[k] - before[k]
      local predicted = p.v.gains[k] or 0
      if p.v.replaces and p.v.replaces.stats and p.v.replaces.stats[k] then predicted = n - p.v.replaces.stats[k] end
      if p.v.refresh then predicted = 0 end
      local tol = math.max(1, n * 0.1)
      local obs = { stat = k, actual = actual, predicted = predicted, full = n }
      if math.abs(actual - predicted) <= tol then obs.match = true end
      -- a stat that had a rival: what does the client do?
      local rival
      for _, l in ipairs(p.v.lost) do if l.stat == k and not l.unsure then rival = l.by end end
      for _, b in ipairs(p.v.beats) do if b.stat == k then rival = b.aura end end
      if rival and not p.v.refresh then
        obs.rival = rival
        local stackPred = n
        if math.abs(actual - stackPred) <= tol and math.abs(stackPred - predicted) > tol then obs.rule = "stacks"
        elseif obs.match then obs.rule = "highest" end
      end
      out[#out + 1] = obs
    end
  end
  table.sort(out, function(a, b) return a.stat < b.stat end)
  return out
end

function S.Learn(c, obs)
  if not db or not obs then return end
  for _, o in ipairs(obs) do
    if o.rule and o.rival and o.rival.cat then
      local key = S.PairKey(c.cat, o.rival.cat, o.stat)
      local r = db.rules[key] or { stack = 0, high = 0 }
      if o.rule == "stacks" then r.stack = (r.stack or 0) + 1 else r.high = (r.high or 0) + 1 end
      r.at = now()
      db.rules[key] = r
    end
  end
end

function S.Finish(p, res, fresh, auras)
  local c = p.c
  -- what the buff turned out to be: remembered account-wide
  if res.spellId and res.spellId ~= p.spellId and c.cat ~= "food" then S.RememberSpell(res.spellId, c) end
  if res.spellId and c.cat == "food" and res.stats then
    S.RememberSpell(res.spellId, { cat = "food", name = res.name, id = c.id, stats = res.stats })
  end
  local obs = S.Verify(p, res, fresh)
  S.Learn(c, obs)
  local v = p.v
  local entry = { at = now(), item = c.link or c.name, name = c.name, kind = v.kind, cat = c.cat }
  local parts = {}
  if v.kind == "replaces" then
    parts[#parts + 1] = "replaced " .. v.replaces.name .. (v.replaces.left and (" (" .. S.Clock(v.replaces.left) .. " left)") or "")
    entry.lostTime = v.replaces.left
  elseif v.kind == "refresh" then
    parts[#parts + 1] = "refreshed " .. v.refresh.name .. (v.refresh.left and (" with " .. S.Clock(v.refresh.left) .. " left") or "")
    entry.lostTime = v.refresh.left
  elseif v.kind == "wasted" then
    parts[#parts + 1] = "wasted: " .. (v.lost[1] and v.lost[1].by.name or "a stronger buff") .. " already counts"
  elseif v.kind == "partly" then
    local w = {}
    for _, l in ipairs(v.lost) do w[#w + 1] = statAmount(l.stat, l.amount) end
    parts[#parts + 1] = "partly wasted (" .. table.concat(w, ", ") .. ")"
  elseif v.kind == "adds" or v.kind == "unknown" or v.kind == "maybe" then
    local e = S.EffectText(v.gains)
    parts[#parts + 1] = (e ~= "") and ("added " .. e) or "used"
  end
  if obs then
    local got, rules = {}, {}
    for _, o in ipairs(obs) do
      got[#got + 1] = (o.actual >= 0 and "+" or "") .. o.actual .. (S.PERCENT[o.stat] and "" or " ") .. S.STAT_LABEL[o.stat]
      if o.rule == "stacks" then rules[#rules + 1] = "it stacked with " .. o.rival.name .. " after all"
      elseif o.rule == "highest" then rules[#rules + 1] = "only the highest counted" end
    end
    if #got > 0 then parts[#parts + 1] = "your sheet: " .. table.concat(got, ", ") end
    if #rules > 0 then parts[#parts + 1] = rules[1] end
    entry.checked = true
  end
  entry.text = table.concat(parts, "; ")
  table.insert(me.log, 1, entry)
  while #me.log > S.LOG_MAX do table.remove(me.log) end
  local bad = v.kind == "wasted" or v.kind == "partly" or ((v.kind == "replaces" or v.kind == "refresh") and (v.replaces or v.refresh).left
    and (v.replaces or v.refresh).left > 300)
  local surprise = false
  if obs then for _, o in ipairs(obs) do if o.rule == "stacks" then surprise = true end end end
  if (bad or surprise) and db.opts.notice and not inCombat() and not S.Paused() then
    say((c.link or c.name) .. ": " .. entry.text .. ".")
    if S.Sound then S.Sound() end
  end
  session.lastEntry = entry
  S.Snapshot()
  render()
  return entry
end

-- Sharing (a click only) -----------------------------------------------------------------------------------------------------------
function S.ShareText(auras)
  auras = auras or S.ReadAuras()
  local parts = {}
  local order = { "flask", "elixir", "juju", "scroll", "food", "alcohol", "blasted", "special" }
  for _, cat in ipairs(order) do
    for _, a in ipairs(auras) do
      if a.cat == cat then parts[#parts + 1] = a.name .. (a.left and (" " .. S.Clock(a.left)) or "") end
    end
  end
  local wasted = S.Wasted(auras)
  local msg = "Stackwise: " .. (#parts > 0 and table.concat(parts, ", ") or "no consumable buffs")
  if #wasted > 0 then msg = msg .. " (" .. #wasted .. " not counting)" end
  if #msg > 250 then msg = S.Utf8Cut(msg, 247) .. "..." end
  return msg
end

-- The first n bytes of s, without a broken UTF-8 character at the end (the game rejects invalid chat text).
function S.Utf8Cut(s, n)
  s = s:sub(1, n)
  local i = #s
  while i > 0 and s:byte(i) >= 128 and s:byte(i) < 192 do i = i - 1 end
  if i > 0 and s:byte(i) >= 192 then
    local lead = s:byte(i)
    local need = (lead >= 240 and 4) or (lead >= 224 and 3) or 2
    if #s - i + 1 < need then s = s:sub(1, i - 1) end
  end
  return s
end

function S.Channel()
  local inst = LE_PARTY_CATEGORY_INSTANCE or 2
  if IsInGroup and call(IsInGroup, inst) == true then return "INSTANCE_CHAT" end
  if IsInRaid and call(IsInRaid) == true then return "RAID" end
  if IsInGroup and call(IsInGroup) == true then return "PARTY" end
  return nil
end

-- Called from the Share button's OnClick only.
function S.Share()
  if S.Paused() then say("paused - /stk on to resume"); return false end
  local msg = S.ShareText()
  local ch = S.Channel()
  if not ch then say(msg .. " (not in a group: shown here only)"); return false end
  if C_ChatInfo and C_ChatInfo.InChatMessagingLockdown and call(C_ChatInfo.InChatMessagingLockdown) == true then
    say("chat is locked right now (encounter); not sent: " .. msg)
    return false
  end
  local send = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if type(send) ~= "function" then say("can't send chat on this client."); return false end
  local ok = pcall(send, msg, ch)
  if not ok then say("the game did not send it.") end
  return ok
end

-- Summary -------------------------------------------------------------------------------------------------------------------------
function S.StatusLine()
  local parts = { S.Paused() and "paused" or "on" }
  if not db.opts.tooltip then parts[#parts + 1] = "tooltip off" end
  if not db.opts.notice then parts[#parts + 1] = "notices off" end
  if db.opts.sound then parts[#parts + 1] = "sound on" end
  local n = 0
  for _ in pairs(db.rules) do n = n + 1 end
  parts[#parts + 1] = n .. " stacking check" .. (n == 1 and "" or "s") .. " learned"
  parts[#parts + 1] = #me.log .. " receipt" .. (#me.log == 1 and "" or "s")
  return table.concat(parts, " - ")
end

function S.RuleLines()
  local out = {}
  for key, r in pairs(db.rules) do
    local a, b, stat = key:match("^(%a+)%+(%a+):(%a+)$")
    if a then
      local verdict = (r.stack or 0) > (r.high or 0) and "stack" or "only the highest counts"
      out[#out + 1] = S.CATS[a].label .. " + " .. S.CATS[b].label .. " on " .. S.STAT_LABEL[stat] .. ": " .. verdict
        .. " (seen " .. ((r.stack or 0) + (r.high or 0)) .. "x)"
    end
  end
  table.sort(out)
  return out
end

function S.SummaryLines()
  local auras = S.ReadAuras()
  local out = {}
  if #auras == 0 then out[1] = "no consumable buffs on you." return out end
  local standing = {}
  for _, r in ipairs(S.Standing(auras)) do standing[r.aura] = r end
  for _, a in ipairs(auras) do
    local r = standing[a]
    local tail = ""
    if r and #r.loses > 0 then
      local w = {}
      for _, l in ipairs(r.loses) do w[#w + 1] = S.STAT_LABEL[l.stat] .. " beaten by " .. l.to.name end
      tail = (#r.wins == 0 and " - WASTED: " or " - partly: ") .. table.concat(w, "; ")
    end
    out[#out + 1] = S.CATS[a.cat].label .. ": " .. auraTitle(a) .. tail
  end
  return out
end

-- Init ------------------------------------------------------------------------------------------------------------------------------
S.DEFAULTS = { tooltip = true, notice = true, sound = false }

function S.Init()
  StackwiseDB = type(StackwiseDB) == "table" and StackwiseDB or {}
  db = StackwiseDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(S.DEFAULTS) do if type(db.opts[k]) ~= type(v) then db.opts[k] = v end end
  db.spells = type(db.spells) == "table" and db.spells or {}
  for k, rec in pairs(db.spells) do
    if type(k) ~= "number" or type(rec) ~= "table" or not S.CATS[rec.cat] then db.spells[k] = nil
    elseif rec.stats ~= nil and type(rec.stats) ~= "table" then rec.stats = nil end
  end
  db.rules = type(db.rules) == "table" and db.rules or {}
  for k, r in pairs(db.rules) do
    -- ("x and k:match()" would keep only the first capture and drop every learned rule on load)
    local a, b, stat
    if type(k) == "string" then a, b, stat = k:match("^(%a+)%+(%a+):(%a+)$") end
    if not a or type(r) ~= "table" or not S.CATS[a] or not S.CATS[b] or not S.STAT_LABEL[stat] then db.rules[k] = nil
    else
      -- counters are compared as numbers everywhere: anything else is dropped, not compared
      r.stack = (type(r.stack) == "number" and r.stack == r.stack and r.stack >= 0) and math.floor(r.stack) or 0
      r.high = (type(r.high) == "number" and r.high == r.high and r.high >= 0) and math.floor(r.high) or 0
      if r.at ~= nil and type(r.at) ~= "number" then r.at = nil end
    end
  end
  StackwiseCharDB = type(StackwiseCharDB) == "table" and StackwiseCharDB or {}
  me = StackwiseCharDB
  me.log = type(me.log) == "table" and me.log or {}
  for i = #me.log, 1, -1 do
    local e = me.log[i]
    -- date("%H:%M", e.at) and the receipt text need a number and a string
    if type(e) ~= "table" or type(e.at) ~= "number" or type(e.text) ~= "string" then table.remove(me.log, i) end
  end
  while #me.log > S.LOG_MAX do table.remove(me.log) end
  S.db, S.me = db, me
end

function S.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.pending = nil
    if S.HideAll then S.HideAll() end
    say("paused on this character: no tooltip lines, no receipts. /stk on to resume.")
  else
    say("on.")
    S.Snapshot()
  end
  render()
end

function S.OnCombat(on)
  session.combat = on
  if on then
    S.ClearPending("combat")
    if S.HideForCombat then S.HideForCombat() end
    return
  end
  S.Snapshot()
  render()
end

-- Slash -----------------------------------------------------------------------------------------------------------------------------
S.HELP = {
  "/stk - the window: your consumable buffs (which count, which are wasted) and every consumable in your bags",
  "/stk check - your buffs in chat   /stk bags - your bag consumables with a verdict, in chat",
  "/stk log - what your last uses did   /stk rules - stacking your own character showed",
  "/stk tooltip on|off - the verdict on item tooltips   /stk notice on|off - a chat line when a use was wasted",
  "/stk sound on|off   /stk forget - forget learned buffs and rules   /stk test - a sample verdict",
  "/stk status   /stk off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function S.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then S.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then S.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(S.HELP) do say(l) end
  elseif cmd == "status" then say(S.StatusLine())
  elseif S.Paused() then say("paused - /stk on to resume")
  elseif cmd == "" or cmd == "show" then
    if S.Toggle then S.Toggle() else for _, l in ipairs(S.SummaryLines()) do say(l) end end
  elseif cmd == "check" then
    if inCombat() then say("after combat."); return end
    for _, l in ipairs(S.SummaryLines()) do say(l) end
  elseif cmd == "bags" then
    if inCombat() then say("after combat."); return end
    local rows = S.ScanBags()
    if #rows == 0 then say("no consumables in your bags.") end
    for _, r in ipairs(rows) do
      if r.loading then say(r.name .. ": still loading, ask again in a moment")
      else
        local ls = S.VerdictLines(r.c, r.v, r.cd)
        say((r.link or r.name) .. " x" .. r.count .. ": " .. (ls[1] and ls[1].text or ""))
      end
    end
  elseif cmd == "log" then
    if #me.log == 0 then say("no uses recorded yet.") end
    for i = 1, math.min(#me.log, 10) do
      local e = me.log[i]
      say((date and date("%H:%M", e.at) or "") .. " " .. tostring(e.item) .. ": " .. tostring(e.text))
    end
  elseif cmd == "rules" then
    local ls = S.RuleLines()
    if #ls == 0 then say("nothing learned yet: use a consumable next to a buff of the same stat, out of combat.") end
    for _, l in ipairs(ls) do say(l) end
  elseif cmd == "forget" then
    db.spells, db.rules = {}, {}
    session.memo, session.auraMemo = {}, {}
    say("forgot learned buffs and stacking checks.")
    render()
  elseif cmd == "tooltip" or cmd == "notice" or cmd == "sound" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  elseif cmd == "test" then
    local c = { name = "Elixir of Agility", cat = "elixir", stats = { agi = 15 }, spellId = -1 }
    local fake = { { key = "x", name = "Elixir of the Mongoose", cat = "elixir", stats = { agi = 25, crit = 2 }, left = 2700 } }
    for _, l in ipairs(S.VerdictLines(c, S.Judge(c, fake))) do say("sample: " .. l.text) end
  else
    for _, l in ipairs(S.HELP) do say(l) end
  end
end

-- Events ----------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
S.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UNIT_AURA",
  "UNIT_SPELLCAST_SUCCEEDED", "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "BAG_UPDATE_COOLDOWN",
  "GET_ITEM_INFO_RECEIVED", "PLAYER_LEVEL_UP" }) do
  pcall(f.RegisterEvent, f, e)
end

function S.InstallTooltip()
  if S.tipHooked then return end
  S.tipHooked = true
  local function want(tip) return tip == GameTooltip or tip == ItemRefTooltip end
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    pcall(TooltipDataProcessor.AddTooltipPostCall, Enum.TooltipDataType.Item, function(tip, data)
      if want(tip) then pcall(S.OnTooltip, tip, data) end
    end)
  else
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
      if tip and tip.HookScript then pcall(tip.HookScript, tip, "OnTooltipSetItem", function(t) pcall(S.OnTooltip, t) end) end
    end
  end
end

-- Is a slash command free (not used by the game or another addon)?
function S.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= S.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "STACKWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function S.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Stackwise" then return end
    S.Init()
    -- /stackwise always; the short /stk only when nothing else uses it
    SLASH_STACKWISE1 = "/stackwise"
    if S.SlashFree("/stk") then SLASH_STACKWISE2 = "/stk" else SLASH_STACKWISE2 = nil end
    SlashCmdList.STACKWISE = S.Slash
    S.InstallTooltip()
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    after(3, function() S.IndexBags(); S.Snapshot() end)
  elseif event == "PLAYER_REGEN_DISABLED" then S.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then S.OnCombat(false)
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    local unit, _, spellId = ...
    if isSecret(unit) or unit ~= "player" then return end
    S.OnCast(unit, spellId)
  elseif event == "UNIT_AURA" then
    local unit = ...
    if isSecret(unit) or unit ~= "player" then return end
    if session.pending then S.OnAura() else S.Snapshot(); render() end
  elseif event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYER_LEVEL_UP" then
    -- the character sheet updates a moment after these events (UnitLevel/UnitStat are still old during
    -- PLAYER_LEVEL_UP): take the new baseline once it has settled
    session.equipSeq = session.equipSeq + 1
    session.seqAt = clock()
    after(S.SETTLE + 0.1, function() if not session.pending then S.Snapshot() end end)
  elseif event == "BAG_UPDATE_DELAYED" then
    if not inCombat() then S.IndexBags() end
    render()
  elseif event == "BAG_UPDATE_COOLDOWN" then
    render()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    render()
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(S.OnEvent, ...)
  if not ok and S.debug then say("error: " .. tostring(err)) end
end)
