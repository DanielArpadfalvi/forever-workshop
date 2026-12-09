-- Bags (Stowwise core): free slots in your general bags, and the room you can make right now by merging partial
-- stacks, moving items into an emptier special bag, and selling gray items (with their vendor value).
-- Read-only: nothing is moved, sold or clicked. On 12.x bag 5 is the reagent bag; free space counts general bags only.
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, bool, call, api, isSecret = EW.str, EW.num, EW.bool, EW.call, EW.api, EW.isSecret

local M = EW:RegisterModule({ id = "bags", name = "Bag space", tab = "gear", order = 40, standalone = { "Stowwise" } })
if not M then return end
M.MAX_SLOTS = 200        -- slots read per container (a sanity bound)
M.SCAN_DELAY = 0.3       -- bags are read this long after the last change
M.WARN_AT = 3            -- default: a notice at this many free general slots or fewer
M.REARM = 3              -- ... and again only after this many more are free
M.CONTAINER_CLASS = { [1] = true, [11] = true }   -- bags and quivers never go into a special bag
M.KEY_FAMILY = 256

local S = EW.S
local session = { info = {} }
M.session = session

-- Bit test without relying on a bit library: is any bit of a also set in b?
function M.Band(a, b)
  a, b = num(a), num(b)
  if not a or not b or a <= 0 or b <= 0 then return 0 end
  local lib = rawget(_G, "bit")
  if type(lib) == "table" and type(lib.band) == "function" then
    local r = num(call(lib.band, a, b))
    if r then return r end
  end
  local r, p = 0, 1
  a, b = math.floor(a), math.floor(b)
  while a > 0 and b > 0 do
    if a % 2 == 1 and b % 2 == 1 then r = r + p end
    a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2
  end
  return r
end

function M.IdFromLink(link)
  local s = str(link)
  local id = s and tonumber(s:match("item:(%d+)"))
  if id and id > 0 then return id end
end

local function isLoadingName(s)
  s = str(s)
  if not s then return true end
  local r = rawget(_G, "RETRIEVING_ITEM_INFO")
  return type(r) == "string" and not isSecret(r) and r ~= "" and s:find(r, 1, true) ~= nil
end

-- Item facts, cached once loaded. info.loaded=false means "unknown, ask again later".
function M.ItemInfo(id)
  id = num(id)
  if not id or id <= 0 then return nil end
  local c = session.info[id]
  if c and c.loaded then return c end
  local info = { id = id, loaded = false }
  local name, quality, maxStack, price, classID, subClassID, reagent, _
  local f = api("C_Item", "GetItemInfo")
  if f then name, _, quality, _, _, _, _, maxStack, _, _, price, classID, subClassID, _, _, _, reagent = call(f, id) end
  local inst = api("C_Item", "GetItemInfoInstant")
  if inst then
    local _, _, _, _, _, cid, scid = call(inst, id)
    classID, subClassID = num(classID) or num(cid), num(subClassID) or num(scid)
  end
  info.classID = num(classID)
  name = str(name)
  if name and not isLoadingName(name) and num(maxStack) and maxStack >= 1 then
    info.name, info.maxStack, info.quality, info.price, info.reagent = name, math.floor(maxStack), num(quality), num(price), bool(reagent)
    local fam = api("C_Item", "GetItemFamily")
    info.family = fam and num(call(fam, id)) or nil
    info.loaded = true
  else
    session.infoWaiting = true
    local req = api("C_Item", "RequestLoadItemDataByID")
    if req then call(req, id) end
  end
  session.info[id] = info
  return info
end

-- Containers ----------------------------------------------------------------------------------------------------------
local function numSlots(bag)
  local n = num(call(api("C_Container", "GetContainerNumSlots"), bag))
  if not n or n < 0 then return 0 end
  return math.min(math.floor(n), M.MAX_SLOTS)
end

local function freeSlots(bag)
  local f = api("C_Container", "GetContainerNumFreeSlots")
  if not f then return nil, nil end
  local free, fam = call(f, bag)
  return num(free), num(fam)
end

-- One slot: false when it holds something unreadable (secret or not loaded), true + nil when empty.
local function slotItem(bag, slot)
  local C = rawget(_G, "C_Container")
  local f = type(C) == "table" and C.GetContainerItemInfo
  if type(f) == "function" then
    local ok, r = pcall(f, bag, slot)
    if not ok then return false end
    if r == nil then return true, nil end
    if isSecret(r) or type(r) ~= "table" then return false end
    local id = num(r.itemID) or M.IdFromLink(r.hyperlink)
    if not id then return false end
    return true, { id = id, count = math.max(1, math.floor(num(r.stackCount) or 1)), quality = num(r.quality),
      noValue = bool(r.hasNoValue), locked = bool(r.isLocked) == true, bound = bool(r.isBound) == true }
  end
  local g = rawget(_G, "GetContainerItemInfo")
  if type(g) == "function" then
    local ok, icon, count, locked, quality, _, _, link, _, noValue, id, bound = pcall(g, bag, slot)
    if not ok then return false end
    if icon == nil and link == nil and id == nil then return true, nil end
    id = num(id) or M.IdFromLink(link)
    if not id then return false end
    return true, { id = id, count = math.max(1, math.floor(num(count) or 1)), quality = num(quality), noValue = bool(noValue),
      locked = bool(locked) == true or num(locked) == 1, bound = bool(bound) == true or num(bound) == 1 }
  end
  return false
end

function M.BagName(bag)
  if bag == 0 then return "Backpack" end
  return str(call(api("C_Container", "GetBagName"), bag)) or ("bag " .. tostring(bag))
end

function M.ReagentBagID()
  local e = rawget(_G, "Enum")
  local id = type(e) == "table" and type(e.BagIndex) == "table" and num(e.BagIndex.ReagentBag)
  if id then return id end
  local total, base = num(rawget(_G, "NUM_TOTAL_EQUIPPED_BAG_SLOTS")), num(rawget(_G, "NUM_BAG_SLOTS"))
  if total and base and total > base then return base + 1 end
end

function M.KeyringID()
  local e = rawget(_G, "Enum")
  local id = type(e) == "table" and type(e.BagIndex) == "table" and num(e.BagIndex.Keyring)
  return id or num(rawget(_G, "KEYRING_CONTAINER"))
end

-- Your own bags: backpack, bags 1-4, the reagent bag and the key ring. Never a bank bag.
function M.BagIDs()
  local base = num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  local out = {}
  for b = 0, math.max(0, math.min(base, 4)) do out[#out + 1] = b end
  local r = M.ReagentBagID()
  if r and r > base then out[#out + 1] = r end
  local k = M.KeyringID()
  if k then out[#out + 1] = k end
  return out
end

-- { bags = { {bag, slots, free, family, kind, name} }, items = { {bag, slot, id, count, kind, ...} }, ok }.
-- kind: general, reagent, special, keyring. ok=false: some occupied slot could not be read.
function M.ReadBags()
  local model = { bags = {}, items = {}, ok = true }
  local reagent, keyring = M.ReagentBagID(), M.KeyringID()
  for _, bag in ipairs(M.BagIDs()) do
    local n = numSlots(bag)
    if n > 0 then
      local free, fam = freeSlots(bag)
      local kind = "general"
      if keyring and bag == keyring then kind = "keyring"
      elseif reagent and bag == reagent then
        -- the reagent bag slot: a soul or ammo bag there reports its own family; anything else is the reagent bag
        kind = (fam and M.Band(fam, 7) ~= 0) and "special" or "reagent"
      elseif fam and fam > 0 then kind = "special" end
      local entry = { bag = bag, slots = n, free = 0, family = kind == "keyring" and M.KEY_FAMILY or (fam or 0), kind = kind, name = M.BagName(bag) }
      local used = 0
      for slot = 1, n do
        local good, it = slotItem(bag, slot)
        if not good then model.ok = false; used = used + 1
        elseif it then
          it.bag, it.slot, it.kind = bag, slot, kind
          model.items[#model.items + 1] = it
          used = used + 1
        end
      end
      -- the client's own free count wins when it can be read
      entry.free = (free and free >= 0 and free <= n) and math.floor(free) or (n - used)
      model.bags[#model.bags + 1] = entry
    end
  end
  return model
end

function M.Fits(info, entry)
  if not info or not info.loaded then return nil end
  if entry.kind == "general" then return true end
  if info.classID and M.CONTAINER_CLASS[info.classID] then return false end
  if entry.kind == "reagent" then return info.reagent end
  if info.family == nil then return nil end
  return M.Band(info.family, entry.family) ~= 0
end

-- The report: general = { slots, free }, specials, merges, moves, gray = { slots, value, list }, loading, ok, room.
function M.Analyze(model)
  local r = { general = { slots = 0, free = 0 }, specials = {}, merges = {}, moves = {}, gray = { slots = 0, value = 0, list = {} },
    loading = 0, ok = model.ok, room = 0, mergeSlots = 0, moveSlots = 0 }
  for _, b in ipairs(model.bags) do
    if b.kind == "general" then r.general.slots, r.general.free = r.general.slots + b.slots, r.general.free + b.free
    else r.specials[#r.specials + 1] = { name = b.name, kind = b.kind, free = b.free, slots = b.slots, family = b.family } end
  end
  -- general items grouped by what stacks together: same ID and binding; a locked stack is its own group
  local byKey, order, specialRoom = {}, {}, {}
  local function stackKey(it)
    if it.locked then return "locked:" .. it.bag .. ":" .. it.slot end
    return it.bound and (it.id .. ":bound") or it.id
  end
  for _, it in ipairs(model.items) do
    local info = M.ItemInfo(it.id)
    local key = stackKey(it)
    if it.kind == "general" then
      local g = byKey[key]
      if not g then g = { id = it.id, stacks = {}, total = 0, info = info, locked = it.locked }; byKey[key] = g; order[#order + 1] = key end
      g.stacks[#g.stacks + 1] = it.count
      g.total = g.total + it.count
      if it.quality ~= nil then g.quality = it.quality end
      if it.noValue then g.noValue = true end
    elseif info and info.loaded and info.maxStack > 1 and not it.locked then
      specialRoom[key] = (specialRoom[key] or 0) + math.max(0, info.maxStack - it.count)
    end
  end
  local specialFree = {}
  for i, s in ipairs(r.specials) do specialFree[i] = s.free end
  local candidates = {}
  for _, key in ipairs(order) do
    local g = byKey[key]
    local info = g.info
    if not info or not info.loaded then
      r.loading = r.loading + 1
    else
      g.name = info.name
      local nStacks, after = #g.stacks, #g.stacks
      if info.maxStack > 1 and not g.locked then
        local remaining = math.max(0, g.total - (specialRoom[key] or 0))
        after = math.min(nStacks, math.ceil(remaining / info.maxStack))
        if after < nStacks then
          r.merges[#r.merges + 1] = { id = g.id, name = info.name, stacks = nStacks, saves = nStacks - after, intoSpecial = (specialRoom[key] or 0) > 0 }
        end
      end
      g.after = after
      if after > 0 and not g.locked then candidates[#candidates + 1] = g end
      if (g.quality == 0 or info.quality == 0) and not g.noValue and (info.price or 0) > 0 then
        r.gray.slots = r.gray.slots + after
        r.gray.value = r.gray.value + info.price * g.total
        r.gray.list[#r.gray.list + 1] = { id = g.id, name = info.name, slots = after, value = info.price * g.total }
      end
    end
  end
  -- moves into special bags: biggest first, each special slot used once
  table.sort(candidates, function(a, b) if a.after ~= b.after then return a.after > b.after end return (a.name or "") < (b.name or "") end)
  for _, g in ipairs(candidates) do
    local left = g.after
    for i, s in ipairs(r.specials) do
      if left <= 0 then break end
      if specialFree[i] > 0 and M.Fits(g.info, s) == true then
        local take = math.min(left, specialFree[i])
        specialFree[i], left = specialFree[i] - take, left - take
        r.moves[#r.moves + 1] = { id = g.id, name = g.info.name, slots = take, to = s.name }
      end
    end
  end
  local function bySlots(list) table.sort(list, function(a, b) if a.slots ~= b.slots then return a.slots > b.slots end return (a.name or "") < (b.name or "") end) end
  for _, m in ipairs(r.merges) do m.slots = m.saves end
  bySlots(r.merges); bySlots(r.moves); bySlots(r.gray.list)
  for _, m in ipairs(r.merges) do r.mergeSlots = r.mergeSlots + m.saves end
  for _, m in ipairs(r.moves) do r.moveSlots = r.moveSlots + m.slots end
  -- merges and moves never count the same slot twice: a move starts from the stacks left after merging
  r.room = r.mergeSlots + r.moveSlots
  return r
end

-- Scanning ----------------------------------------------------------------------------------------------------------------
-- Never in combat; the first read after login is a silent baseline for the low-space notice.
function M.Scan()
  if EW:InCombat() then session.dirty = true; return false end
  local model = M.ReadBags()
  session.model, session.dirty = model, false
  session.report = M.Analyze(model)
  local g = session.report.general
  if M.c then M.c.free, M.c.slots, M.c.at = g.free, g.slots, EW.Wall() end
  M.CheckLow()
  session.scanned = true
  EW:Changed("bags")
  return true
end

function M.RequestScan()
  session.dirty = true
  if EW:InCombat() then return end
  EW:After("bags:scan", M.SCAN_DELAY, M.Scan)
end

function M.Report()
  if (session.dirty or not session.report) and not EW:InCombat() then M.Scan() end
  return session.report
end

function M.CheckLow()
  local r = session.report
  if not r or r.general.slots == 0 then return false end
  local at = M.g.warnAt
  local free = r.general.free
  if free >= at + M.REARM then session.warned = false; return false end
  if not session.scanned then session.warned = free <= at; return false end   -- the baseline: nothing at login
  if session.warned or free > at or at < 0 or EW:ServiceOpen() then return false end
  session.warned = true
  local msg = free == 0 and "your general bags are full." or (EW.Plural(free, "free bag slot") .. " left.")
  local can = r.room + r.gray.slots
  if can > 0 then msg = msg .. " You can make " .. EW.Plural(can, "slot") .. " now (/ew bags)." end
  EW:Notify("bags", "low", msg:sub(1, 1):upper() .. msg:sub(2))
  return true
end

function M.Lines(r)
  if not r then return { "Bags not read yet (after combat)." } end
  local out = {}
  local g = r.general
  out[#out + 1] = string.format("General bags: %d of %d free%s.", g.free, g.slots, r.ok and "" or " (some slots unreadable)")
  for _, s in ipairs(r.specials) do
    out[#out + 1] = string.format("%s (%s): %d of %d free.", s.name, s.kind == "reagent" and "crafting reagents" or (s.kind == "keyring" and "keys" or "special"), s.free, s.slots)
  end
  if r.room > 0 then
    local parts = {}
    if r.mergeSlots > 0 then parts[#parts + 1] = EW.Plural(r.mergeSlots, "slot") .. " by merging stacks" end
    if r.moveSlots > 0 then parts[#parts + 1] = EW.Plural(r.moveSlots, "slot") .. " by moving items into special bags" end
    out[#out + 1] = "You can make " .. EW.Plural(r.room, "slot") .. " now: " .. table.concat(parts, ", ") .. "."
  else
    out[#out + 1] = "No room to make by merging or moving."
  end
  if r.gray.slots > 0 then out[#out + 1] = "Gray items: " .. EW.Plural(r.gray.slots, "slot") .. ", worth " .. EW.Money(r.gray.value) .. " at a vendor." end
  if r.loading > 0 then out[#out + 1] = EW.Plural(r.loading, "item") .. " still loading; counted once the game knows them." end
  if not r.ok then out[#out + 1] = "Some slots could not be read; the numbers may be low." end
  return out
end

-- Saved data, lifecycle ----------------------------------------------------------------------------------------------------
function M:Sanitize(kind, old)
  old = old or {}
  if kind == "global" then return { warnAt = S.int(old.warnAt, -1, 40) or M.WARN_AT } end
  if kind == "char" then return { free = S.int(old.free, 0, 1000), slots = S.int(old.slots, 0, 1000), at = S.time(old.at) } end
  return {}
end

function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  session.info, session.dirty = {}, true
  EW:On("BAG_UPDATE_DELAYED", M, function() M.RequestScan() end)
  EW:On("BAG_CONTAINER_UPDATE", M, function() M.RequestScan() end)
  -- a scan put off by combat runs after it, also the first one (a login or /reload in combat; Stowwise did the same)
  EW:On("PLAYER_REGEN_ENABLED", M, function() if session.dirty then M.RequestScan() end end)
  EW:On("GET_ITEM_INFO_RECEIVED", M, function()
    local r = session.report
    if (r and r.loading > 0) or session.infoWaiting then session.infoWaiting = nil; M.RequestScan() end
  end)
end

function M:Summary()
  local r = M.Report()
  if not r or r.general.slots == 0 then return nil end
  local parts = { string.format("%d of %d free%s", r.general.free, r.general.slots, r.ok and "" or " (at least)") }
  if r.room > 0 then parts[#parts + 1] = EW.Plural(r.room, "more slot") .. " by merging or moving" end
  if r.gray.slots > 0 then parts[#parts + 1] = "grays " .. EW.Plural(r.gray.slots, "slot") .. ", " .. EW.Money(r.gray.value) end
  return "Bags: " .. table.concat(parts, "; ")
end

function M:Render(v)
  local r = M.Report()
  for _, l in ipairs(M.Lines(r)) do v:Line(l) end
  if not r then return end
  local function section(title, list, fmt)
    if #list == 0 then return end
    v:Blank(); v:Header(title)
    for i, e in ipairs(list) do if i <= 12 then v:Line(fmt(e)) end end
  end
  section("Merge partial stacks", r.merges, function(m) return string.format("%s: %d stacks, frees %s", m.name, m.stacks, EW.Plural(m.saves, "slot")) end)
  section("Move into a special bag with room", r.moves, function(m) return string.format("%s -> %s: %s", m.name, m.to, EW.Plural(m.slots, "slot")) end)
  section("Gray items (sell at any vendor)", r.gray.list, function(e) return string.format("%s: %s, %s", e.name, EW.Plural(e.slots, "slot"), EW.Money(e.value)) end)
end

M.HELP = { "/ew bags - free slots and room you can make   /ew bags warn <0-40>|off - the low-space notice" }

function M:Slash(input)
  local cmd, arg = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "" then
    if EW:InCombat() then EW:Say("after combat."); return end
    for _, l in ipairs(M.Lines(M.Report())) do EW:Say(l) end
  elseif cmd == "warn" then
    local n = tonumber(arg)
    if arg == "off" then M.g.warnAt = -1; EW:Say("low-space notice off.")
    elseif n and n >= 0 and n <= 40 then M.g.warnAt = math.floor(n); session.warned = false; EW:Say("low-space notice at " .. EW.Plural(M.g.warnAt, "free slot") .. " or fewer.")
    else EW:Say("usage: /ew bags warn <0-40>|off") end
  else
    for _, l in ipairs(M.HELP) do EW:Say(l) end
  end
end
