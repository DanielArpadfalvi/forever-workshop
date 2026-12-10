-- Setward: don't lose a set bonus by accident.
-- WoW: Forever, Dec 9: the rank 9 epic PvP boots are not part of the blue PvP set, so "upgrading" them silently drops the
-- 2-piece bonus (+20 Stamina / 40 AP). Tier 1 sets went live the same day. The game shows the set on the item, but never
-- what you are about to lose.
-- * Item tooltips: what wearing this item does to your sets ("breaks Lieutenant Commander's Battlegear (2): +20 Stamina",
--   "completes Cenarion Raiment (3): ..."), per ring/trinket slot, and which slot keeps your bonuses.
-- * After a swap that cost a bonus: one small card (out of combat) with Swap back and Keep.
-- * /setward: every set you own a piece of (worn, bags, bank): active bonuses, the next one, the bag piece that gets it.
-- Bonus thresholds are learned from the game's own tooltips (locale-independent: the client's own format strings), so
-- Forever's reworked sets are read as they are now. Out-of-combat APIs only; nothing is sent; nothing protected is called.
Setward = {}
local S = Setward
S.VERSION = "0.1.2"
S.DEBOUNCE = 0.3          -- seconds: several slots change at once in a gear swap
S.ALERT_TTL = 900         -- seconds an unanswered "bonus lost" card stays valid
S.MIN_THRESHOLD = 2       -- set bonuses start at 2 pieces
S.MAX_TEXT = 90

-- Secret values (12.x) are treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v then return v end end
S.isSecret, S.str, S.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
S.call = call

local db, me
local session = { combat = false, equip = nil, alert = nil, alertSeq = 0, memo = {}, token = 0, bankOpen = false }
S.session = session

local function now() return (time and time()) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff70c0a0Setward:|r " .. msg) end end
S.say = say
function S.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
S.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
S.plural = plural
local function render() if S.Render then pcall(S.Render) end end

-- Slots ------------------------------------------------------------------------------------------------------------------
S.SLOT_NAMES = { [1] = "Head", [2] = "Neck", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet",
  [9] = "Wrist", [10] = "Hands", [11] = "Finger 1", [12] = "Finger 2", [13] = "Trinket 1", [14] = "Trinket 2",
  [15] = "Back", [16] = "Main hand", [17] = "Off hand", [18] = "Ranged" }
S.SLOTS = { 1, 2, 3, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18 }
S.LOC = {
  INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 }, INVTYPE_ROBE = { 5 },
  INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 }, INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 },
  INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 }, INVTYPE_CLOAK = { 15 },
  INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 }, INVTYPE_WEAPONMAINHAND = { 16 },
  INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_HOLDABLE = { 17 },
  INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
function S.SlotName(s) return S.SLOT_NAMES[s] or ("slot " .. tostring(s)) end

-- Items ------------------------------------------------------------------------------------------------------------------
local function idOf(link)
  if type(link) == "number" then return num(link) end
  link = str(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end
S.IdOf = idOf
function S.NameOf(link) link = str(link); return link and link:match("%[(.-)%]") or nil end

-- One copy of an item: the item string (ID, enchant, gems, suffix, unique ID, bonuses) without the link level and
-- specialization fields, which follow you rather than the item.
function S.CopyKey(link)
  link = str(link)
  local s = link and link:match("item:([%-%d:]+)")
  if not s then return nil end
  local f, i = {}, 0
  for part in (s .. ":"):gmatch("([^:]*):") do
    i = i + 1
    f[i] = (i == 9 or i == 10) and "" or part
  end
  return table.concat(f, ":")
end
function S.SameCopy(a, b)
  local ka, kb = S.CopyKey(a), S.CopyKey(b)
  return ka ~= nil and ka == kb
end

-- { id, name, loc, setID } or nil while the client has not loaded the item yet.
function S.ItemInfo(item)
  if item == nil then return nil end
  local GII = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name, link, _, _, _, _, _, _, loc, _, _, _, _, _, _, setID = call(GII, item)
  name, loc = str(name), str(loc)
  local id = idOf(link) or idOf(item)
  if not loc then
    local GIII = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    local iid, _, _, iloc = call(GIII, item)
    loc = str(iloc)
    id = id or num(iid)
  end
  if not name and not loc then return nil end
  return { id = id, name = name, loc = loc, setID = num(setID), cached = name ~= nil }
end

function S.RequestItem(id)
  id = num(id)
  if id and C_Item and C_Item.RequestLoadItemDataByID then call(C_Item.RequestLoadItemDataByID, id) end
end

-- Tooltip lines --------------------------------------------------------------------------------------------------------
-- A line: { text, r, g, b }. From 12.x tooltip data (C_TooltipInfo), or a hidden tooltip on older clients.
local function colorOf(c)
  if type(c) ~= "table" then return nil end
  local r, g, b = c.r, c.g, c.b
  if (r == nil) and c.GetRGB then r, g, b = call(c.GetRGB, c) end
  return num(r), num(g), num(b)
end

function S.LinesFromData(data)
  if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  local out = {}
  for _, line in ipairs(data.lines) do
    if type(line) == "table" then
      local text = line.leftText
      if text == nil and type(line.args) == "table" then   -- tooltip data before 10.1 kept the text in args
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
    scanTip = CreateFrame("GameTooltip", "SetwardScanTip", nil, "GameTooltipTemplate")
    if not scanTip then return nil end
  end
  call(scanTip.SetOwner, scanTip, WorldFrame or UIParent, "ANCHOR_NONE")
  call(scanTip.ClearLines, scanTip)
  if type(scanTip[setter]) ~= "function" then return nil end
  call(scanTip[setter], scanTip, ...)
  local n = num(call(scanTip.NumLines, scanTip)) or 0
  local out = {}
  for i = 1, math.min(n, 60) do
    local fs = _G["SetwardScanTipTextLeft" .. i]
    local text = fs and str(call(fs.GetText, fs)) or ""
    local r, g, b
    if fs and fs.GetTextColor then r, g, b = call(fs.GetTextColor, fs) end
    out[#out + 1] = { text = text, r = num(r), g = num(g), b = num(b) }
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

function S.LinesForSlot(slot)
  local TI = C_TooltipInfo
  if TI and TI.GetInventoryItem then return S.LinesFromData(call(TI.GetInventoryItem, "player", slot)) end
  return scanWith("SetInventoryItem", "player", slot)
end

function S.LinesForBag(bag, slot)
  local TI = C_TooltipInfo
  if TI and TI.GetBagItem then return S.LinesFromData(call(TI.GetBagItem, bag, slot)) end
  return scanWith("SetBagItem", bag, slot)
end

-- Set lines --------------------------------------------------------------------------------------------------------------
-- Lua pattern from one of the client's format strings ("%s (%d/%d)", "(%d) Set: %s").
function S.Pattern(fmt)
  fmt = str(fmt)
  if not fmt then return nil end
  local p = fmt:gsub("%%%d%$", "%%")                       -- "%1$s" -> "%s"
  p = p:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")         -- escape magic characters; "%d" and "%s" stay as they are
  p = p:gsub("%%d", "(%%d+)")
  p = p:gsub("%%s", "(.+)")
  return "^" .. p .. "$"
end

function S.Patterns()
  if session.pats then return session.pats end
  session.pats = {
    name = S.Pattern(ITEM_SET_NAME) or "^(.+) %((%d+)/(%d+)%)$",
    gray = S.Pattern(ITEM_SET_BONUS_GRAY) or "^%((%d+)%) Set: (.+)$",
    active = S.Pattern(ITEM_SET_BONUS) or "^Set: (.+)$",
  }
  return session.pats
end

local function trim(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
local function isGreen(l)
  local r, g, b = num(l.r), num(l.g), num(l.b)
  return r ~= nil and g ~= nil and g > 0.8 and r < 0.6 and (b or 0) < 0.6
end

-- { name, have, total, pieces = { names }, bonuses = { { n = number|nil, text, active } } } or nil.
function S.ParseSet(lines)
  if type(lines) ~= "table" then return nil end
  local P = S.Patterns()
  local set
  for _, l in ipairs(lines) do
    local text = str(l.text) and trim(l.text) or ""
    if not set then
      local name, have, total = text:match(P.name)
      if name and tonumber(have) and tonumber(total) and tonumber(total) >= 2 then
        set = { name = trim(name), have = tonumber(have), total = tonumber(total), pieces = {}, bonuses = {} }
      end
    elseif text ~= "" then
      local n, btext = text:match(P.gray)
      if n then
        set.bonuses[#set.bonuses + 1] = { n = tonumber(n), text = trim(btext), active = isGreen(l) }
      else
        local atext = text:match(P.active)
        if atext then
          set.bonuses[#set.bonuses + 1] = { text = trim(atext), active = true }
        elseif #set.bonuses == 0 and #set.pieces < set.total then
          set.pieces[#set.pieces + 1] = text
        else
          break   -- the set block is over (flavor text, "Sell Price", ...)
        end
      end
    elseif #set.bonuses > 0 then
      break
    end
  end
  if set and #set.bonuses == 0 and #set.pieces == 0 then return nil end
  return set
end

-- Set identity ---------------------------------------------------------------------------------------------------------
-- "s<setID>" when the client gives set IDs, "n:<set name>" read from the item's tooltip otherwise; false = no set.
function S.SetKey(link, lines, slot, bag, bslot)
  local id = idOf(link)
  if id and session.memo[id] ~= nil then return session.memo[id] end
  local info = S.ItemInfo(link)
  -- not loaded yet: ask the server and decide later (a half-loaded item has no set ID yet)
  if not info or not info.cached then S.RequestItem(id or (info and info.id)); return nil end
  if info.setID and info.setID > 0 then
    local key = "s" .. info.setID
    if id then session.memo[id] = key end
    local rec = db and db.sets[key]
    if db and not (rec and rec.name) then
      local nm = C_Item and str(call(C_Item.GetItemSetInfo, info.setID))
      if nm then S.Record(key).name = nm end
    end
    return key
  end
  if info.setID == 0 or (info.cached and not S.LOC[info.loc or ""]) then
    if id then session.memo[id] = false end
    return false
  end
  -- no set IDs in this client: the tooltip names the set
  if not lines and inCombat() then return nil end
  lines = lines or (slot and S.LinesForSlot(slot)) or (bag and S.LinesForBag(bag, bslot)) or S.LinesForLink(link)
  if not lines then return nil end
  local parsed = S.ParseSet(lines)
  local key = parsed and ("n:" .. parsed.name) or false
  if parsed then S.Record(key).name = parsed.name end
  if id and info.cached then session.memo[id] = key end
  return key, parsed
end

-- Learned bonuses ------------------------------------------------------------------------------------------------------
-- db.sets[key] = { name, total, pieces = { names }, order = { bonus texts }, n = { text = pieces }, hi = { text = max } }
function S.Record(key)
  local rec = db.sets[key]
  if not rec then
    rec = { order = {}, n = {}, hi = {}, pieces = {} }
    db.sets[key] = rec
  end
  return rec
end

-- c: pieces worn of this set when the tooltip was read (the "(x/y)" on the tooltip).
function S.Learn(key, parsed, c)
  if not key or not parsed or not db then return end
  local rec = S.Record(key)
  rec.name = parsed.name or rec.name
  rec.total = parsed.total or rec.total
  if #parsed.pieces > 0 then rec.pieces = parsed.pieces end
  c = num(c) or parsed.have
  if #parsed.bonuses >= #rec.order then
    local order = {}
    for _, b in ipairs(parsed.bonuses) do order[#order + 1] = b.text end
    rec.order = order
  end
  -- active bonuses after position i: each needs one more piece than the one before
  local activeAfter = {}
  local cnt = 0
  for i = #parsed.bonuses, 1, -1 do
    activeAfter[i] = cnt
    if parsed.bonuses[i].active then cnt = cnt + 1 end
  end
  for i, b in ipairs(parsed.bonuses) do
    if b.n then rec.n[b.text] = b.n
    elseif b.active and c then
      local hi = c - activeAfter[i]
      if not rec.hi[b.text] or hi < rec.hi[b.text] then rec.hi[b.text] = hi end
    end
  end
  rec.seen = now()
  -- pin down what the order now proves
  for _, b in ipairs(S.Bonuses(key)) do if not b.n and b.lo == b.hi then rec.n[b.text] = b.lo end end
end

-- Bonuses of a set in order: { text, n } when known, { text, lo, hi } when only a range is known.
function S.Bonuses(key)
  local rec = db and db.sets[key]
  if not rec then return {} end
  local out = {}
  local prevLo = S.MIN_THRESHOLD - 1
  for _, text in ipairs(rec.order) do
    local n = rec.n[text]
    local b = { text = text }
    if n then b.n, b.lo, b.hi = n, n, n
    else b.lo, b.hi = math.max(S.MIN_THRESHOLD, prevLo + 1), rec.hi[text] or 99 end
    prevLo = b.lo
    out[#out + 1] = b
  end
  for i = #out - 1, 1, -1 do
    if out[i].hi >= out[i + 1].hi then out[i].hi = out[i + 1].hi - 1 end
  end
  for _, b in ipairs(out) do
    if not b.n and b.lo == b.hi then b.n = b.lo end
    if b.hi < b.lo then b.hi = b.lo end   -- contradicting reads (a hotfix changed the set): keep the safe side
  end
  return out
end

-- "yes" / "no" / "maybe": is the bonus on with c pieces?
function S.State(b, c)
  if b.hi <= c then return "yes" end
  if b.lo > c then return "no" end
  return "maybe"
end

function S.Known(key) local rec = db and db.sets[key]; return rec ~= nil and #rec.order > 0 end
function S.SetName(key)
  local rec = db and db.sets[key]
  if rec and rec.name then return rec.name end
  if type(key) == "string" and key:sub(1, 2) == "n:" then return key:sub(3) end
  return "a set"
end

-- Equipment --------------------------------------------------------------------------------------------------------------
-- slot -> { id, link, key } for what you wear now.
function S.Equipped(noScan)
  local out = {}
  for _, s in ipairs(S.SLOTS) do
    local link = str(call(GetInventoryItemLink, "player", s))
    local id = num(call(GetInventoryItemID, "player", s)) or idOf(link)
    if id then
      local key
      if noScan then key = session.memo[id] else key = S.SetKey(link or id, nil, s) end
      out[s] = { id = id, link = link, key = key or false }
    end
  end
  return out
end

-- set key -> pieces worn (an item worn twice counts once, like the game).
function S.Counts(equip)
  local seen, out = {}, {}
  for _, e in pairs(equip) do
    if e.key and not seen[e.id] then
      seen[e.id] = true
      out[e.key] = (out[e.key] or 0) + 1
    end
  end
  return out
end

-- Read the bonuses of every set you wear from the game's tooltip (out of combat).
function S.LearnWorn(equip)
  if inCombat() or not db then return end
  equip = equip or S.Equipped()
  local counts, done = S.Counts(equip), {}
  for s, e in pairs(equip) do
    if e.key and not done[e.key] then
      done[e.key] = true
      local parsed = S.ParseSet(S.LinesForSlot(s))
      if parsed then S.Learn(e.key, parsed, parsed.have or counts[e.key]) end
    end
  end
end

-- What changes between two equipment states: per set { key, name, from, to, lost, maybe, gained, unknown }.
function S.Diff(old, new)
  local a, b = S.Counts(old), S.Counts(new)
  local keys = {}
  for k in pairs(a) do keys[k] = true end
  for k in pairs(b) do keys[k] = true end
  local out = {}
  for k in pairs(keys) do
    local from, to = a[k] or 0, b[k] or 0
    if from ~= to then
      local d = { key = k, name = S.SetName(k), from = from, to = to, lost = {}, maybe = {}, gained = {} }
      if not S.Known(k) then d.unknown = true end
      for _, bo in ipairs(S.Bonuses(k)) do
        local was, will = S.State(bo, from), S.State(bo, to)
        if was == "yes" and will == "no" then d.lost[#d.lost + 1] = bo
        elseif was == "no" and will == "yes" then d.gained[#d.gained + 1] = bo
        elseif to < from and was ~= "no" and will ~= "yes" then d.maybe[#d.maybe + 1] = bo
        end
      end
      out[#out + 1] = d
    end
  end
  table.sort(out, function(x, y) return x.name < y.name end)
  return out
end

function S.Losses(diffs)
  local n = 0
  for _, d in ipairs(diffs or {}) do n = n + #d.lost + #d.maybe end
  return n
end
function S.Gains(diffs)
  local n = 0
  for _, d in ipairs(diffs or {}) do n = n + #d.gained end
  return n
end

-- Where an item could go: { target, remove = { slots it empties } }.
function S.Options(loc, equip)
  local slots = S.LOC[loc or ""]
  if not slots then return {} end
  local mh = equip[16]
  local mhInfo = mh and S.ItemInfo(mh.link or mh.id)
  local twoHand = mhInfo and mhInfo.loc == "INVTYPE_2HWEAPON"
  local out = {}
  if loc == "INVTYPE_2HWEAPON" then
    out[1] = { target = 16, remove = { 16, 17 } }
  elseif loc == "INVTYPE_WEAPON" then
    out[1] = { target = 16, remove = { 16 } }
    if call(CanDualWield) then out[2] = { target = 17, remove = twoHand and { 17, 16 } or { 17 } } end
  elseif slots[1] == 17 then
    out[1] = { target = 17, remove = twoHand and { 17, 16 } or { 17 } }
  else
    for _, s in ipairs(slots) do out[#out + 1] = { target = s, remove = { s } } end
  end
  return out
end

local function copy(t) local o = {}; for k, v in pairs(t) do o[k] = v end return o end

-- What wearing this item does: { options = { { target, remove, diffs } }, worn = slot? } or nil.
function S.Evaluate(link, lines, equip)
  local id = idOf(link)
  local info = S.ItemInfo(link)
  if not id or not info or not info.loc then return nil end
  equip = equip or S.Equipped(inCombat())
  local key = session.memo[id]
  if key == nil then key = S.SetKey(link, lines) end
  if key == nil then return nil end   -- not loaded yet: say nothing rather than treat a set piece as a plain item
  local cand = { id = id, link = str(link), key = key or false }
  local opts = S.Options(info.loc, equip)
  if #opts == 0 then return nil end
  for _, o in ipairs(opts) do
    local e = equip[o.target]
    if e and e.id == id then return { worn = o.target, options = {} } end
  end
  for _, o in ipairs(opts) do
    local new = copy(equip)
    for _, r in ipairs(o.remove) do new[r] = nil end
    new[o.target] = cand
    o.diffs = S.Diff(equip, new)
  end
  return { options = opts, key = cand.key }
end

-- Text -------------------------------------------------------------------------------------------------------------------
local function short(t) if #t > S.MAX_TEXT then return t:sub(1, S.MAX_TEXT - 3) .. "..." end return t end
function S.BonusLabel(b) return "(" .. (b.n and tostring(b.n) or (b.lo .. "-" .. b.hi)) .. "): " .. short(b.text) end

-- Tooltip lines { text, r, g, b } for one set of diffs.
function S.DiffLines(diffs)
  local out = {}
  for _, d in ipairs(diffs) do
    for _, b in ipairs(d.lost) do out[#out + 1] = { text = "breaks " .. d.name .. " " .. S.BonusLabel(b), r = 1, g = 0.35, b = 0.3 } end
    for _, b in ipairs(d.maybe) do out[#out + 1] = { text = "may break " .. d.name .. " " .. S.BonusLabel(b), r = 1, g = 0.65, b = 0.2 } end
    for _, b in ipairs(d.gained) do out[#out + 1] = { text = "completes " .. d.name .. " " .. S.BonusLabel(b), r = 0.3, g = 1, b = 0.3 } end
    if d.unknown then
      out[#out + 1] = { text = d.name .. ": " .. d.from .. " -> " .. d.to .. " pieces worn (bonuses not read yet: hover a worn piece)",
        r = 0.7, g = 0.7, b = 0.7 }
    end
  end
  return out
end

local function sameLines(a, b)
  if #a ~= #b then return false end
  for i = 1, #a do if a[i].text ~= b[i].text then return false end end
  return true
end

function S.TooltipLines(link, lines)
  local ev = S.Evaluate(link, lines)
  if not ev or #ev.options == 0 then return {} end
  local per, any = {}, false
  for i, o in ipairs(ev.options) do
    per[i] = S.DiffLines(o.diffs)
    if #per[i] > 0 then any = true end
  end
  if not any then return {} end
  local out = {}
  local function add(t, r, g, b) out[#out + 1] = { text = t, r = r, g = g, b = b } end
  local allSame = true
  for i = 2, #per do if not sameLines(per[1], per[i]) then allSame = false end end
  if allSame then
    for _, l in ipairs(per[1]) do add("Setward: " .. l.text, l.r, l.g, l.b) end
  else
    for i, o in ipairs(ev.options) do
      if #per[i] == 0 then add("Setward, in " .. S.SlotName(o.target) .. ": no set bonus changes", 0.7, 0.7, 0.7)
      else for _, l in ipairs(per[i]) do add("Setward, in " .. S.SlotName(o.target) .. ": " .. l.text, l.r, l.g, l.b) end end
    end
    -- the slot that keeps every bonus, when another one costs one
    local safe, costly
    for i, o in ipairs(ev.options) do
      if S.Losses(o.diffs) == 0 then safe = safe or o else costly = true end
    end
    if safe and costly then add("Setward: wear it in " .. S.SlotName(safe.target) .. " to keep your set bonuses", 0.4, 0.8, 1) end
  end
  return out
end

function S.OnTooltip(tip, data)
  if not db or not db.opts.tooltip or S.Paused() or not tip then return end
  local link
  if tip.GetItem then local _, l = call(tip.GetItem, tip); link = str(l) end
  if not link and type(data) == "table" then link = str(data.hyperlink) end
  if not link then return end
  local lines = S.LinesFromData(data)
  if not lines and not inCombat() then lines = S.LinesForLink(link) end
  -- learn from what the game shows (the tooltip counts what you wear)
  if lines then
    local key = S.SetKey(link, lines)
    local parsed = S.ParseSet(lines)
    if key and parsed then S.Learn(key, parsed, parsed.have) end
  end
  for _, l in ipairs(S.TooltipLines(link, lines)) do call(tip.AddLine, tip, l.text, l.r, l.g, l.b, true) end
end

-- Swaps that cost a bonus ---------------------------------------------------------------------------------------------
function S.OnEquipChanged()
  session.token = session.token + 1
  local t = session.token
  after(S.DEBOUNCE, function() if t == session.token then S.CheckChange() end end)
end

-- Is any bonus of this alert still off? (Back to as many pieces as before counts as back.)
local function stillLost(alert, counts)
  for _, d in ipairs(alert.diffs) do
    local c = counts[d.key] or 0
    if c < d.from then
      for _, b in ipairs(d.lost) do if S.State(b, c) ~= "yes" then return true end end
      for _, b in ipairs(d.maybe) do if S.State(b, c) ~= "yes" then return true end end
    end
  end
  return false
end
S.StillLost = stillLost

function S.CheckChange()
  if not me then return end
  if inCombat() then session.dirty = true; return end
  session.dirty = nil
  local old = session.equip
  local new = S.Equipped()
  session.equip = new
  S.LearnWorn(new)
  if old then
    -- pieces not loaded (or read in combat) when the old snapshot was taken: their set is known now
    for _, e in pairs(old) do
      if not e.key then
        local k = session.memo[e.id]
        if k == nil then k = S.SetKey(e.link or e.id) end
        if k then e.key = k end
      end
    end
  end
  if session.alert then session.alert.swapping = nil end
  render()   -- the set window follows what you wear (a ring moved between fingers touches no bag)
  if not old or S.Paused() then return end
  -- a card for an earlier swap goes when that bonus is back (Swap back, or you fixed it yourself)
  local a = session.alert
  if a and not stillLost(a, S.Counts(new)) then S.ClearAlert("restored") end
  local changed, replaced = {}, false
  for _, s in ipairs(S.SLOTS) do
    local o, n = old[s], new[s]
    if (o and o.id) ~= (n and n.id) then
      changed[#changed + 1] = s
      if n then replaced = true end
    end
  end
  if #changed == 0 then return end
  if not replaced and not db.opts.empty then return end   -- taking a piece off is a choice
  local diffs = {}
  for _, d in ipairs(S.Diff(old, new)) do
    if (#d.lost + #d.maybe) > 0 and not (me.ignore[d.key]) then diffs[#diffs + 1] = d end
  end
  if #diffs == 0 then return end
  session.alertSeq = session.alertSeq + 1
  local alert = { seq = session.alertSeq, at = now(), changed = changed, old = {}, new = {}, diffs = diffs }
  for _, s in ipairs(changed) do alert.old[s], alert.new[s] = old[s], new[s] end
  alert.slot = (#changed == 1) and changed[1] or nil
  session.alert, session.pendingAlert = alert, nil   -- an older card waiting for the end of a fight is replaced
  S.Announce(alert)
end

function S.AlertLine(a)
  local parts = {}
  for _, d in ipairs(a.diffs) do
    for _, b in ipairs(d.lost) do parts[#parts + 1] = d.name .. " " .. S.BonusLabel(b) end
    for _, b in ipairs(d.maybe) do parts[#parts + 1] = d.name .. " " .. S.BonusLabel(b) .. " (maybe)" end
  end
  local how = ""
  if a.slot then
    local n = a.new[a.slot]
    how = " by wearing " .. ((n and (n.link or S.NameOf(n.link))) or "nothing") .. " in " .. S.SlotName(a.slot)
  end
  return "set bonus lost" .. how .. ": " .. table.concat(parts, "; ") .. "."
end

function S.Announce(a)
  if S.Paused() or not db.opts.alert or a ~= session.alert then return end
  if inCombat() then session.pendingAlert = true; return end
  if db.opts.auto and S.ShowAlert and S.ShowAlert(a) then
    if S.Sound then S.Sound() end
    return
  end
  say(S.AlertLine(a) .. ((a.slot and S.CanSwapBack(a)) and " /setward back puts the old piece on again." or ""))
end

function S.ClearAlert(why)
  session.alert, session.pendingAlert = nil, nil
  if S.HideAlert then S.HideAlert() end
  render()
end

function S.Expired(a) return a == nil or now() - (a.at or 0) > S.ALERT_TTL end

-- Bags -------------------------------------------------------------------------------------------------------------------
function S.BagLists()
  local B = Enum and Enum.BagIndex
  if type(B) == "table" and B.Backpack then
    local where = {}
    for name, v in pairs(B) do
      if type(v) == "number" and type(name) == "string" then
        if name == "Backpack" or name:match("^Bag_%d+$") then where[v] = "bags"
        elseif (name == "Bank" or name:match("^BankBag_%d+$") or name:match("^CharacterBankTab_%d+$")) and where[v] ~= "bags" then
          where[v] = "bank" end
      end
    end
    local bags, bank = {}, {}
    for v, w in pairs(where) do if w == "bags" then bags[#bags + 1] = v else bank[#bank + 1] = v end end
    table.sort(bags); table.sort(bank)
    return bags, bank
  end
  local bank = { -1 }
  for i = 1, (NUM_BANKBAGSLOTS or 6) do bank[#bank + 1] = (NUM_BAG_SLOTS or 4) + i end
  local bags = {}
  for i = 0, (NUM_BAG_SLOTS or 4) do bags[#bags + 1] = i end
  return bags, bank
end

local function numSlots(bag)
  local f = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots
  return num(call(f, bag)) or 0
end

-- { id, link } of what is in a bag slot.
function S.ItemAt(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = call(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) ~= "table" then return nil end
    local id = num(info.itemID)
    if not id then return nil end
    local locked = info.isLocked
    return { id = id, link = str(info.hyperlink), locked = not isSecret(locked) and locked == true }
  end
  local _, _, locked, _, _, _, link, _, _, id = call(GetContainerItemInfo, bag, slot)
  id = num(id) or idOf(link)
  if not id then return nil end
  return { id = id, link = str(link), locked = not isSecret(locked) and locked == true }
end

-- Set pieces in the given bags: { bag, slot, id, link, key, uid } (uid tells two copies of one item apart).
-- Second result: item ID -> count of wearable items whose set is not known yet (still loading, or read in combat).
function S.ScanPieces(bags)
  local out, unresolved = {}, {}
  for _, bag in ipairs(bags) do
    for slot = 1, math.min(numSlots(bag), 200) do
      local it = S.ItemAt(bag, slot)
      if it then
        local info = S.ItemInfo(it.link or it.id)
        if info and info.loc and S.LOC[info.loc] then
          local key = session.memo[it.id]
          if key == nil and not inCombat() then key = S.SetKey(it.link or it.id, nil, nil, bag, slot) end
          if key then
            out[#out + 1] = { bag = bag, slot = slot, id = it.id, link = it.link, key = key, uid = bag .. ":" .. slot }
          elseif key == nil then
            unresolved[it.id] = (unresolved[it.id] or 0) + 1
          end
        elseif not info then
          unresolved[it.id] = (unresolved[it.id] or 0) + 1
        end
      end
    end
  end
  return out, unresolved
end

function S.BagPieces() local bags = S.BagLists(); return S.ScanPieces(bags) end

-- A piece whose data is still loading is not "gone": what the last visit saw of it is kept, and the bank is read
-- again when the item data arrives.
S.MAX_BANK = 200
function S.ScanBank()
  if not session.bankOpen or not me then return end
  local _, bank = S.BagLists()
  local list = {}
  local pieces, unresolved = S.ScanPieces(bank)
  for _, p in ipairs(pieces) do list[#list + 1] = { id = p.id, link = p.link, key = p.key } end
  for _, old in ipairs(me.bank or {}) do
    local n = type(old) == "table" and unresolved[old.id]
    if n and n > 0 and old.key then
      unresolved[old.id] = n - 1
      list[#list + 1] = old
    end
  end
  while #list > S.MAX_BANK do table.remove(list) end
  me.bank, me.bankAt = list, now()
  session.bankPending = next(unresolved) ~= nil or nil
  render()
end

function S.RescanBankSoon()
  if session.bankTimer then return end
  session.bankTimer = true
  after(0.5, function() session.bankTimer = nil; if session.bankOpen then S.ScanBank() end end)
end

-- Where this exact copy is in your bags (same enchant, suffix, gems: the full item string). Another copy of the
-- same item is not it; only an entry without a link is matched by item ID.
function S.FindInBags(entry)
  if not entry then return nil end
  local bags = S.BagLists()
  for _, bag in ipairs(bags) do
    for slot = 1, math.min(numSlots(bag), 200) do
      local it = S.ItemAt(bag, slot)
      if it and it.id == entry.id and (not entry.link or S.SameCopy(entry.link, it.link)) then return bag, slot, it end
    end
  end
  return nil
end

-- Acting on gear (only from a click, out of combat) -------------------------------------------------------------------
local function held() local v = call(CursorHasItem); return v ~= nil and v ~= false and not isSecret(v) end
local function slotLocked(s) local v = call(IsInventoryItemLocked, s); return v == true and not isSecret(v) end

-- true when the game took the item; false (nothing on the cursor afterwards) when it did not.
local function equipFromBag(bag, slot, target, link)
  local pick = (C_Container and C_Container.PickupContainerItem) or PickupContainerItem
  if type(pick) == "function" and type(EquipCursorItem) == "function" then
    local it = S.ItemAt(bag, slot)
    if not it or it.locked or slotLocked(target) then return false end   -- mid-move, trade, mail: picking it up does nothing
    call(ClearCursor)   -- whatever you held goes back where it came from (it would be swapped into the bag slot)
    call(pick, bag, slot)
    if not held() then return false end
    call(EquipCursorItem, target)
    if held() then call(ClearCursor); return false end   -- the game refused it: put it back, nothing changed
    return true
  end
  local byName = (C_Item and C_Item.EquipItemByName) or EquipItemByName
  if type(byName) == "function" and link then call(byName, link, target); return true end
  return false
end

local function canAct()
  if S.Paused() then say("paused - /setward on to resume"); return false end
  if inCombat() then say("after combat."); return false end
  return true
end

function S.CanSwapBack(a)
  if not a or not a.slot or not a.old[a.slot] then return false end
  return S.FindInBags(a.old[a.slot]) ~= nil
end

function S.SwapBack(a)
  a = a or session.alert
  if not canAct() then return false end
  if not a or a ~= session.alert then say("nothing to swap back."); return false end
  if S.Expired(a) then S.ClearAlert("expired"); say("that swap is too old; nothing was changed."); return false end
  local s = a.slot
  if not s or not a.old[s] then say("several slots changed at once; put the pieces back by hand."); return false end
  -- the slot must still hold what you put on (you may have changed it since)
  local cur = num(call(GetInventoryItemID, "player", s))
  local want = a.new[s] and a.new[s].id
  if cur ~= want then
    say("your " .. S.SlotName(s) .. " changed since; nothing was swapped.")
    S.ClearAlert("moved")
    return false
  end
  local bag, slot, it = S.FindInBags(a.old[s])
  if not bag then say(((a.old[s].link) or "the old piece") .. " is no longer in your bags."); return false end
  if not equipFromBag(bag, slot, s, it.link or a.old[s].link) then
    say("the game did not take " .. (it.link or "the old piece") .. " just now (busy or locked); nothing was changed - try again.")
    render()
    return false
  end
  a.swapping = true   -- until the swap lands (or a moment passes, if the game dropped it)
  after(2, function() if a.swapping then a.swapping = nil; render() end end)
  return true
end

-- Wear a piece from the set window: p = { bag, slot, id, link }, target slot.
function S.Wear(p, target)
  if not canAct() then return false end
  if not p or not target then return false end
  local it = S.ItemAt(p.bag, p.slot)
  if not it or it.id ~= p.id or (p.link and not S.SameCopy(p.link, it.link)) then
    say("that item moved in your bags; the list was read again.")
    render()
    return false
  end
  if not equipFromBag(p.bag, p.slot, target, it.link) then
    say("the game did not take " .. (it.link or "that item") .. " just now (busy or locked); nothing was changed - try again.")
    return false
  end
  return true
end

function S.Keep(a)
  a = a or session.alert
  if a and a == session.alert then S.ClearAlert("kept") end
end

-- The set overview ---------------------------------------------------------------------------------------------------
-- Sets you own a piece of: { key, name, total, worn, bonuses = { { b, state } }, bag = { pieces }, bank = { pieces },
-- missing = { names }, best = { piece, option, gained, lost } }.
function S.Collection()
  local equip = S.Equipped(inCombat())
  local counts = S.Counts(equip)
  local sets = {}
  local function get(key)
    local s = sets[key]
    if not s then
      local rec = db.sets[key]
      s = { key = key, name = S.SetName(key), total = rec and rec.total, worn = counts[key] or 0, wornIds = {}, bag = {}, bank = {} }
      sets[key] = s
    end
    return s
  end
  for slot, e in pairs(equip) do
    if e.key then local s = get(e.key); s.wornIds[e.id] = slot end
  end
  for _, p in ipairs(S.BagPieces()) do
    local s = get(p.key)
    if not s.wornIds[p.id] then s.bag[#s.bag + 1] = p end
  end
  for _, p in ipairs(me.bank or {}) do
    if p.key then local s = get(p.key); if not s.wornIds[p.id] then s.bank[#s.bank + 1] = p end end
  end
  local list = {}
  for key, s in pairs(sets) do
    s.bonuses = {}
    for _, b in ipairs(S.Bonuses(key)) do s.bonuses[#s.bonuses + 1] = { b = b, state = S.State(b, s.worn) } end
    -- missing pieces by name
    local owned = {}
    for id, slot in pairs(s.wornIds) do local e = equip[slot]; local n = e and S.NameOf(e.link); if n then owned[n] = true end end
    for _, p in ipairs(s.bag) do local n = S.NameOf(p.link); if n then owned[n] = true end end
    for _, p in ipairs(s.bank) do local n = S.NameOf(p.link); if n then owned[n] = true end end
    s.missing = {}
    local rec = db.sets[key]
    for _, n in ipairs(rec and rec.pieces or {}) do if not owned[n] then s.missing[#s.missing + 1] = n end end
    -- the best bag piece: most bonuses gained, fewest lost
    for _, p in ipairs(s.bag) do
      local ev = S.Evaluate(p.link or p.id, nil, equip)
      for _, o in ipairs(ev and ev.options or {}) do
        local g, l = S.Gains(o.diffs), S.Losses(o.diffs)
        local score = g * 10 - l * 11
        if not s.best or score > s.best.score then s.best = { piece = p, option = o, gained = g, lost = l, score = score } end
      end
    end
    s.ignored = me.ignore[key] == true
    list[#list + 1] = s
  end
  table.sort(list, function(x, y)
    if x.worn ~= y.worn then return x.worn > y.worn end
    return x.name < y.name
  end)
  return list
end

function S.SetLine(s)
  local on, nextB = {}, nil
  for _, x in ipairs(s.bonuses) do
    if x.state == "yes" then on[#on + 1] = "(" .. (x.b.n or x.b.lo) .. ")"
    elseif not nextB then nextB = x end
  end
  local parts = { s.name .. ": " .. s.worn .. (s.total and ("/" .. s.total) or "") .. " worn" }
  if #s.bonuses == 0 then parts[#parts + 1] = "bonuses not read yet"
  else
    parts[#parts + 1] = (#on > 0 and ("active " .. table.concat(on, " ")) or "no bonus active")
    if nextB then
      local need = (nextB.b.n or nextB.b.lo) - s.worn
      parts[#parts + 1] = "next " .. S.BonusLabel(nextB.b) .. " needs " .. plural(math.max(1, need), "more piece")
    end
  end
  if #s.bag > 0 then parts[#parts + 1] = plural(#s.bag, "piece") .. " in bags" end
  if #s.bank > 0 then parts[#parts + 1] = #s.bank .. " in the bank" end
  if s.ignored then parts[#parts + 1] = "alerts off" end
  return table.concat(parts, " - ")
end

function S.StatusLine()
  local parts = { S.Paused() and "paused" or "on" }
  local n = 0
  for _ in pairs(db.sets) do n = n + 1 end
  parts[#parts + 1] = plural(n, "set") .. " learned"
  if not db.opts.tooltip then parts[#parts + 1] = "tooltip off" end
  if not db.opts.alert then parts[#parts + 1] = "alerts off" end
  if not db.opts.auto then parts[#parts + 1] = "card off (chat line)" end
  if db.opts.empty then parts[#parts + 1] = "also warns when a piece is taken off" end
  if session.alert then parts[#parts + 1] = "a lost bonus is waiting (/setward back or /setward keep)" end
  return table.concat(parts, " - ")
end

-- A sample alert for /setward test: nothing is stored or touched.
function S.Sample()
  return { seq = 0, at = now(), sample = true, slot = 8, changed = { 8 },
    old = { [8] = { id = 0, link = "[Knight-Lieutenant's Leather Boots]" } },
    new = { [8] = { id = 0, link = "[Knight-Captain's Leather Boots]" } },
    diffs = { { key = "sample", name = "Lieutenant Commander's Battlegear", from = 2, to = 1, lost = { { n = 2, lo = 2, hi = 2, text = "+20 Stamina." } },
      maybe = {}, gained = {} } } }
end

-- Init -------------------------------------------------------------------------------------------------------------------
S.DEFAULTS = { tooltip = true, alert = true, auto = true, sound = false, empty = false }

function S.Init()
  SetwardDB = type(SetwardDB) == "table" and SetwardDB or {}
  db = SetwardDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(S.DEFAULTS) do if type(db.opts[k]) ~= type(v) then db.opts[k] = v end end
  db.sets = type(db.sets) == "table" and db.sets or {}
  for k, rec in pairs(db.sets) do
    if type(k) ~= "string" or type(rec) ~= "table" then db.sets[k] = nil
    else
      local order = {}
      for _, t in ipairs(type(rec.order) == "table" and rec.order or {}) do if type(t) == "string" then order[#order + 1] = t end end
      rec.order = order
      for _, f in ipairs({ "n", "hi" }) do
        local m = {}
        if type(rec[f]) == "table" then
          for t, v in pairs(rec[f]) do if type(t) == "string" and type(v) == "number" and v == v then m[t] = v end end
        end
        rec[f] = m
      end
      local pieces = {}
      for _, t in ipairs(type(rec.pieces) == "table" and rec.pieces or {}) do if type(t) == "string" then pieces[#pieces + 1] = t end end
      rec.pieces = pieces
      if type(rec.name) ~= "string" then rec.name = nil end
      if type(rec.total) ~= "number" then rec.total = nil end
    end
  end
  SetwardCharDB = type(SetwardCharDB) == "table" and SetwardCharDB or {}
  me = SetwardCharDB
  me.ignore = type(me.ignore) == "table" and me.ignore or {}
  me.bank = type(me.bank) == "table" and me.bank or {}
  for i = #me.bank, 1, -1 do
    local p = me.bank[i]
    if type(p) ~= "table" or type(p.id) ~= "number" or (type(p.key) ~= "string") then table.remove(me.bank, i)
    elseif type(p.link) ~= "string" then p.link = nil end
  end
  while #me.bank > S.MAX_BANK do table.remove(me.bank) end
  for k, v in pairs(me.ignore) do if type(k) ~= "string" or v ~= true then me.ignore[k] = nil end end
  S.db, S.me = db, me
end

function S.SetPaused(p)
  me.paused = p and true or nil
  if p then
    S.ClearAlert("paused")
    if S.HideAll then S.HideAll() end
    say("paused on this character: no tooltip lines and no cards. /setward on to resume.")
  else
    say("on: your set bonuses are watched again.")
    session.equip = S.Equipped(inCombat())
  end
  render()
end

function S.OnCombat(on)
  session.combat = on
  if on then
    if S.HideForCombat then S.HideForCombat() end
    return
  end
  if session.dirty then S.CheckChange() end
  if session.pendingAlert then
    session.pendingAlert = nil
    local a = session.alert
    if a and not S.Expired(a) and stillLost(a, S.Counts(session.equip or S.Equipped())) then S.Announce(a)
    elseif a then S.ClearAlert("gone") end
  end
end

-- Slash ------------------------------------------------------------------------------------------------------------------
S.HELP = {
  "/setward - your sets: worn pieces, active bonuses, the next one and the bag piece that gets it",
  "/setward check - the same in chat   /setward back - undo the swap that cost a bonus   /setward keep - dismiss it",
  "/setward ignore <set name> | watch <set name> - no alerts for a set you are leaving on purpose",
  "/setward tooltip on|off - the lines on item tooltips   /setward alert on|off - notice after a swap that cost a bonus",
  "/setward auto on|off - the card (off: one chat line)   /setward empty on|off - also when you take a piece off",
  "/setward sound on|off   /setward learn - read your worn sets again   /setward forget - forget learned bonuses",
  "/setward test - a sample card   /setward status   /setward off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

-- A set by (part of) its name, among the sets you own or learned.
function S.FindSet(text)
  text = str(text)
  if not text then return nil end
  text = text:lower()
  local hit
  for key, rec in pairs(db.sets) do
    local nm = (rec.name or ""):lower()
    if nm == text then return key end
    if nm:find(text, 1, true) then hit = hit or key end
  end
  return hit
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
  elseif S.Paused() and cmd ~= "status" then say("paused - /setward on to resume")
  elseif cmd == "" or cmd == "show" then
    if S.Toggle then S.Toggle() else for _, s in ipairs(S.Collection()) do say(S.SetLine(s)) end end
  elseif cmd == "status" then say(S.StatusLine())
  elseif cmd == "check" or cmd == "list" then
    if not inCombat() then session.equip = S.Equipped(); S.LearnWorn(session.equip) end
    local list = S.Collection()
    if #list == 0 then say("you have no set pieces on you (the bank counts once you open it).") end
    for _, s in ipairs(list) do say(S.SetLine(s)) end
  elseif cmd == "back" or cmd == "swap" then
    if not session.alert then say("no swap to undo."); return end
    S.SwapBack(session.alert)
  elseif cmd == "keep" then
    if not session.alert then say("nothing to dismiss."); return end
    S.Keep(session.alert); say("kept.")
  elseif cmd == "ignore" or cmd == "watch" then
    local key = S.FindSet(arg)
    if not key then say("usage: /setward " .. cmd .. " <set name> (a set Setward has read)"); return end
    me.ignore[key] = (cmd == "ignore") or nil
    say(S.SetName(key) .. ": " .. (cmd == "ignore" and "no alerts on this character." or "alerts on."))
    render()
  elseif cmd == "learn" then
    if inCombat() then say("after combat."); return end
    session.memo = {}
    session.equip = S.Equipped()
    S.LearnWorn(session.equip)
    say("read " .. plural(#S.Collection(), "set") .. " again.")
    render()
  elseif cmd == "forget" then
    local n = 0
    for k in pairs(db.sets) do db.sets[k] = nil; n = n + 1 end
    session.memo = {}
    say("forgot the bonuses of " .. plural(n, "set") .. "; they are read again from your tooltips.")
    render()
  elseif cmd == "tooltip" or cmd == "alert" or cmd == "auto" or cmd == "sound" or cmd == "empty" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    render()
  elseif cmd == "test" then
    if inCombat() then say("after combat."); return end
    if not (S.ShowAlert and S.ShowAlert(S.Sample())) then say("sample: " .. S.AlertLine(S.Sample())) end
  else
    for _, l in ipairs(S.HELP) do say(l) end
  end
end

-- Events -----------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
S.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "PLAYER_EQUIPMENT_CHANGED", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
  "GET_ITEM_INFO_RECEIVED" }) do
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
    if k ~= "SETWARD" and type(k) == "string" then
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
    if isSecret(name) or name ~= "Setward" then return end
    S.Init()
    -- /setward always; the short /sward only when no other addon or the game uses it
    SLASH_SETWARD1 = "/setward"
    if S.SlashFree("/sward") then SLASH_SETWARD2 = "/sward" else SLASH_SETWARD2 = nil end
    SlashCmdList.SETWARD = S.Slash
    S.InstallTooltip()
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    after(2, function() if not session.equip then S.CheckChange() end end)
  elseif event == "PLAYER_REGEN_DISABLED" then S.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then S.OnCombat(false)
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then S.OnEquipChanged()
  elseif event == "BAG_UPDATE_DELAYED" then
    if session.bankOpen then S.ScanBank() end
    -- the old piece may have left your bags: the card's Swap back follows
    render()
  elseif event == "BANKFRAME_OPENED" then session.bankOpen = true; S.ScanBank()
  elseif event == "BANKFRAME_CLOSED" then session.bankOpen = false
  elseif event == "PLAYERBANKSLOTS_CHANGED" then S.ScanBank()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    if not session.equip and not inCombat() then S.CheckChange() end
    if session.bankOpen and session.bankPending then S.RescanBankSoon() end
    render()
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(S.OnEvent, ...)
  if not ok and S.debug then say("error: " .. tostring(err)) end
end)
