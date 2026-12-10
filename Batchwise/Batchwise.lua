-- Batchwise: watches your "Create All" crafting.
-- WoW: Forever made crafting slow (30 seconds or more per craft for many recipes) and tied many recipes to a station
-- (spinning wheel, tanning rack, campfire). Players press "Create All", walk away, and come back to find the batch
-- stopped after three crafts: bags full, out of a reagent, moved, a mob, the window closed. Some lost the materials of a
-- craft that never finished (forum, Dec 2026: "Mooncloth craft failed - materials consumed, no item received").
-- * Before you start: how many you have materials for, how many results fit in your bags, how long the batch takes
--   (learned from your own crafts) and whether the station requirement is met.
-- * While it runs: a small progress panel with the time left.
-- * When it ends: one chat line, an optional sound and taskbar flash, and the reason it stopped early.
-- * After every batch: a bag check that each finished craft gave its item, and that no materials vanished for a craft
--   that never finished. Problems get a receipt you can copy into a support ticket.
-- Out-of-combat profession, spellcast and bag APIs only: no combat log, nothing sent, nothing crafted for you.
Batchwise = {}
local B = Batchwise
B.VERSION = "0.1.2"
B.MAX_LOG = 80            -- receipts kept per character
B.START_WAIT = 4          -- seconds for the first cast to start after "Create"; no cast -> nothing is logged
B.GAP = 3                 -- seconds without a new cast after a craft before the batch counts as stopped
B.GAP_MAX = 10            -- longest wait while the game still says the recipe is repeating
B.SETTLE = 1.5            -- seconds for the bags to settle before the bag check
B.ERR_WINDOW = 3          -- an error message counts for the batch only this close to one of its casts
B.DUR_SAMPLES = 8         -- craft durations remembered per recipe
B.MAX_REAGENTS = 8
B.MAX_COUNT = 10000

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
B.isSecret, B.str, B.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
B.call = call

local db, me
local session = { combat = false, batch = nil, sel = nil, resultSupported = false, pendingSay = {} }
B.session = session

local function now() return (time and time()) or 0 end
local function clockNow() return (GetTime and num(GetTime())) or 0 end
-- The short /bw is claimed only when no other addon uses it; messages then name the command that works.
B.CMD = "/batchwise"
local function cmdText(msg)
  msg = tostring(msg)
  if B.CMD ~= "/bw" then msg = msg:gsub("/bw%f[^%w]", B.CMD) end
  return msg
end
B.CmdText = cmdText
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff80c0ffBatchwise:|r " .. cmdText(msg)) end end
B.say = say
function B.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
B.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
B.plural = plural

-- Formatting ------------------------------------------------------------------------------------------------------------
function B.Duration(s)
  s = num(s)
  if not s then return "?" end
  s = math.max(0, math.floor(s + 0.5))
  if s < 60 then return s .. "s" end
  local h, m, sec = math.floor(s / 3600), math.floor(s / 60) % 60, s % 60
  if h > 0 then return h .. "h " .. m .. "m" end
  return m .. "m" .. (sec > 0 and (" " .. sec .. "s") or "")
end

local function stamp(t) return (date and t and date("%Y-%m-%d %H:%M", t)) or "" end
B.stamp = stamp

function B.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
  return s
end

function B.IdFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("|Hitem:(%d+)") or s:match("^item:(%d+)"))
end

function B.SpellFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("enchant:(%d+)") or s:match("spell:(%d+)"))
end

-- Items -------------------------------------------------------------------------------------------------------------------
function B.ItemName(id)
  id = num(id)
  if not id then return nil end
  local I = C_Item
  local n
  if I and I.GetItemNameByID then n = str(call(I.GetItemNameByID, id)) end
  if not n and I and I.GetItemInfo then n = str((call(I.GetItemInfo, id))) end
  if not n and GetItemInfo then n = str((call(GetItemInfo, id))) end
  return n
end

-- Stack size and "is a crafting reagent" (nil while the item is still loading).
function B.ItemStack(id)
  id = num(id)
  if not id then return nil end
  local I = C_Item
  local stack
  if I and I.GetItemMaxStackSizeByID then stack = num(call(I.GetItemMaxStackSizeByID, id)) end
  if not stack then
    local f = (I and I.GetItemInfo) or GetItemInfo
    if f then stack = num((select(8, call(f, id)))) end
  end
  if stack and stack >= 1 then return math.floor(stack) end
  return nil
end

function B.IsReagent(id)
  id = num(id)
  if not id then return false end
  local f = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not f then return false end
  return (select(17, call(f, id))) == true
end

-- Count in your bags (nil when the client will not say).
function B.Count(id)
  id = num(id)
  if not id then return nil end
  if C_Item and C_Item.GetItemCount then return num(call(C_Item.GetItemCount, id)) end
  if GetItemCount then return num(call(GetItemCount, id)) end
  return nil
end

-- A reagent may have several accepted items (quality tiers on the 12.x client): their counts add up.
function B.CountAny(ids)
  local total = 0
  for _, id in ipairs(ids or {}) do
    local c = B.Count(id)
    if c == nil then return nil end
    total = total + c
  end
  return total
end

-- Free slots in the bags that take any item (and in the reagent bag when the result is a crafting reagent).
function B.FreeSlots(reagentToo)
  local f = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  if not f then return nil end
  local bags = num(NUM_BAG_SLOTS) or 4
  local free, any = 0, false
  for bag = 0, bags do
    local n, family = call(f, bag)
    n, family = num(n), num(family)
    if n then
      any = true
      if family == nil or family == 0 then free = free + n end
    end
  end
  if reagentToo then
    local n = num((call(f, bags + 1)))
    if n then free = free + n end
  end
  if not any then return nil end
  return free
end

-- Recipes -------------------------------------------------------------------------------------------------------------------
-- A recipe: { key, recipeID (12.x) or index (classic), spell, name, outID, outName, minMade, maxMade,
--   reagents = { { ids = { itemID, ... }, n = per craft, name } }, castMs, reqs = { { name, met } }, link (exact output link) }.
local function T_U() return C_TradeSkillUI end

function B.ReadModern(recipeID)
  recipeID = num(recipeID)
  local U = T_U()
  if not recipeID or not U then return nil end
  local info = U.GetRecipeInfo and call(U.GetRecipeInfo, recipeID)
  local sch = U.GetRecipeSchematic and call(U.GetRecipeSchematic, recipeID, false)
  if type(info) ~= "table" and type(sch) ~= "table" then return nil end
  info, sch = type(info) == "table" and info or {}, type(sch) == "table" and sch or {}
  local r = { key = "s" .. recipeID, recipeID = recipeID, spell = recipeID, name = str(info.name) or str(sch.name), reagents = {}, reqs = {} }
  local out = U.GetRecipeOutputItemData and call(U.GetRecipeOutputItemData, recipeID)
  if type(out) == "table" then
    r.outID = num(out.itemID)
    r.link = str(out.hyperlink)
  end
  r.outID = r.outID or num(sch.outputItemID)
  r.minMade = num(sch.quantityMin) or num(info.quantityMin)
  r.maxMade = num(sch.quantityMax) or num(info.quantityMax)
  if type(sch.reagentSlotSchematics) == "table" then
    for _, slot in ipairs(sch.reagentSlotSchematics) do
      if #r.reagents >= B.MAX_REAGENTS then break end
      if type(slot) == "table" and slot.required ~= false and type(slot.reagents) == "table" then
        local ids = {}
        for _, rg in ipairs(slot.reagents) do
          local id = type(rg) == "table" and num(rg.itemID)
          if id then ids[#ids + 1] = id end
        end
        local n = num(slot.quantityRequired)
        if #ids > 0 and n and n > 0 then r.reagents[#r.reagents + 1] = { ids = ids, n = n, name = B.ItemName(ids[1]) } end
      end
    end
  end
  if U.GetRecipeRequirements then
    local reqs = call(U.GetRecipeRequirements, recipeID)
    if type(reqs) == "table" then
      for _, q in ipairs(reqs) do
        if type(q) == "table" and str(q.name) then r.reqs[#r.reqs + 1] = { name = q.name, met = q.met == true } end
      end
    end
  end
  r.castMs = B.CastMs(recipeID)
  return B.Finish(r)
end

function B.ReadClassic(index)
  index = num(index)
  if not index or not GetTradeSkillInfo then return nil end
  local name, kind = call(GetTradeSkillInfo, index)
  name, kind = str(name), str(kind)
  if not name or kind == "header" or kind == "subheader" then return nil end
  local r = { index = index, name = name, reagents = {}, reqs = {} }
  local recipeLink = GetTradeSkillRecipeLink and str(call(GetTradeSkillRecipeLink, index))
  r.spell = B.SpellFromLink(recipeLink)
  local link = GetTradeSkillItemLink and str(call(GetTradeSkillItemLink, index))
  r.outID = B.IdFromLink(link)
  if r.outID then r.link = link end
  if GetTradeSkillNumMade then
    local lo, hi = call(GetTradeSkillNumMade, index)
    r.minMade, r.maxMade = num(lo), num(hi)
  end
  local nr = GetTradeSkillNumReagents and num(call(GetTradeSkillNumReagents, index)) or 0
  for i = 1, math.min(nr, B.MAX_REAGENTS) do
    local rname, _, count = call(GetTradeSkillReagentInfo, index, i)
    local id = GetTradeSkillReagentItemLink and B.IdFromLink(call(GetTradeSkillReagentItemLink, index, i))
    count = num(count)
    if id and count and count > 0 then r.reagents[#r.reagents + 1] = { ids = { id }, n = count, name = str(rname) } end
  end
  if GetTradeSkillTools then
    local t = { call(GetTradeSkillTools, index) }
    for i = 1, math.min(#t, 8), 2 do
      if str(t[i]) then r.reqs[#r.reqs + 1] = { name = t[i], met = t[i + 1] and true or false } end
    end
  end
  r.key = r.spell and ("s" .. r.spell) or ("n" .. name:lower())
  r.castMs = r.spell and B.CastMs(r.spell) or nil
  return B.Finish(r)
end

function B.CastMs(spell)
  spell = num(spell)
  if not spell then return nil end
  if C_Spell and C_Spell.GetSpellInfo then
    local info = call(C_Spell.GetSpellInfo, spell)
    if type(info) == "table" then return num(info.castTime) end
    return nil
  end
  if GetSpellInfo then return num((select(4, call(GetSpellInfo, spell)))) end
  return nil
end

function B.Finish(r)
  if not r.name then return nil end
  r.minMade = math.max(1, math.floor(r.minMade or 1))
  r.maxMade = math.max(r.minMade, math.floor(r.maxMade or r.minMade))
  if r.outID then r.outName = B.ItemName(r.outID) end
  return r
end

-- The recipe behind a "Create" call: the 12.x recipe ID or the classic list index. A classic index is read right away,
-- so the batch keeps the recipe even if the list is re-sorted later.
function B.Recipe(kind, id)
  if kind == "modern" then return B.ReadModern(id) end
  return B.ReadClassic(id)
end

-- Is this still the same recipe? (classic list indexes move when the list is filtered or re-sorted)
function B.SameRecipe(a, b)
  if not a or not b then return false end
  if a.key ~= b.key then return false end
  if a.link and b.link and a.link ~= b.link then return false end
  return true
end

-- Durations and plans -----------------------------------------------------------------------------------------------------------
-- Seconds per craft: what your own crafts of this recipe took, else the spell's cast time, else nil.
function B.PerCraft(r)
  if not r then return nil end
  local rec = db and db.recipes[r.key]
  if rec and #rec.d > 0 then
    local sum = 0
    for _, d in ipairs(rec.d) do sum = sum + d end
    return sum / #rec.d, "measured"
  end
  if r.castMs and r.castMs > 0 then return r.castMs / 1000 + 0.5, "cast time" end
  return nil
end

function B.Remember(r, secs)
  secs = num(secs)
  if not r or not secs or secs <= 0 or secs > 600 then return end
  local rec = db.recipes[r.key]
  if not rec then rec = { d = {} }; db.recipes[r.key] = rec end
  rec.name = r.name
  rec.d[#rec.d + 1] = math.floor(secs * 10 + 0.5) / 10
  while #rec.d > B.DUR_SAMPLES do table.remove(rec.d, 1) end
end

-- How many crafts the bag materials cover (nil: unknown).
function B.CanMake(r)
  if not r or #r.reagents == 0 then return nil end
  local best
  for _, rg in ipairs(r.reagents) do
    local have = B.CountAny(rg.ids)
    if have == nil then return nil end
    local k = math.floor(have / rg.n)
    if not best or k < best then best = k end
  end
  return best
end

-- How many crafts' results fit in the bags (nil: unknown or the recipe makes no item).
-- Counts free slots and the room left in a partly filled stack; reagents used up may free more slots.
function B.Fits(r)
  if not r or not r.outID then return nil end
  local stack = B.ItemStack(r.outID)
  local free = B.FreeSlots(B.IsReagent(r.outID))
  local have = B.Count(r.outID)
  if not stack or not free or not have then return nil end
  local partial = (have % stack ~= 0) and (stack - have % stack) or 0
  return math.floor((free * stack + partial) / r.maxMade)
end

-- A plan for crafting `want` (default: as many as the materials allow).
function B.Plan(r, want)
  if not r then return nil end
  local p = { mats = B.CanMake(r), fits = B.Fits(r), reqs = r.reqs or {} }
  p.want = num(want) or p.mats
  local per, src = B.PerCraft(r)
  p.per, p.perSource = per, src
  if p.want and per then p.eta = p.want * per end
  p.limit = p.want
  if p.want then
    if p.mats and p.mats < p.limit then p.limit = p.mats end
    if p.fits and p.fits < p.limit then p.limit = p.fits end
  end
  p.missingReq = {}
  for _, q in ipairs(p.reqs) do if not q.met then p.missingReq[#p.missingReq + 1] = q.name end end
  return p
end

-- One line: "materials for 20, bags hold 20+, ~10m for 20, Spinning Wheel ok".
function B.PlanLine(r, p)
  if not r or not p then return "no recipe selected." end
  local parts = {}
  if p.mats then parts[#parts + 1] = "materials for " .. p.mats else parts[#parts + 1] = "materials unknown" end
  if r.outID then
    if p.fits then
      local enough = p.want and p.fits >= p.want
      parts[#parts + 1] = "bags hold " .. (enough and (p.want .. "+") or p.fits)
    else
      parts[#parts + 1] = "bag room unknown"
    end
  end
  if p.want and p.want > 0 then
    if p.eta then parts[#parts + 1] = "~" .. B.Duration(p.eta) .. " for " .. p.want
    else parts[#parts + 1] = "time unknown until your first craft" end
  end
  for _, q in ipairs(p.reqs) do parts[#parts + 1] = q.name .. (q.met and " ok" or " MISSING") end
  return table.concat(parts, ", ")
end

-- Warnings for a batch about to run: what will stop it early.
function B.PlanWarnings(r, p)
  local w = {}
  if not r or not p or not p.want then return w end
  if p.mats and p.mats < p.want then w[#w + 1] = "materials for only " .. p.mats .. " of " .. p.want end
  if p.fits and p.fits < p.want then
    w[#w + 1] = "bags hold about " .. p.fits .. " of " .. p.want .. " results (used-up materials may free a little more)"
  end
  if #p.missingReq > 0 then w[#w + 1] = "needs " .. table.concat(p.missingReq, ", ") end
  return w
end

-- Selection (the recipe picked in the profession window) -------------------------------------------------------------------
function B.OnSelect(kind, id)
  if not me then return end
  local r = B.Recipe(kind, id)
  local prev = session.sel
  session.sel = r and { kind = kind, id = num(id), recipe = r } or nil
  if not (prev and r and B.SameRecipe(prev.recipe, r)) then B.Changed("select") else B.Changed("plan") end
end

-- The recipe shown in the 12.x profession window. The list's "recipe selected" callback does not fire when the window
-- reopens on the recipe it showed last, so the form itself is asked.
function B.FormRecipeID()
  local pf = _G.ProfessionsFrame
  local page = type(pf) == "table" and pf.CraftingPage
  local form = type(page) == "table" and page.SchematicForm
  if type(form) ~= "table" or type(form.GetRecipeInfo) ~= "function" then return nil end
  local info = call(form.GetRecipeInfo, form)
  return type(info) == "table" and num(info.recipeID) or nil
end

-- Re-read the selected recipe (a classic index may now point at another recipe).
function B.Selected()
  local s = session.sel
  local formID = B.FormRecipeID()
  if formID and not (s and s.kind == "modern" and s.id == formID) then
    local r = B.ReadModern(formID)
    session.sel = r and { kind = "modern", id = formID, recipe = r } or nil
    return r
  end
  if not s then return nil end
  local r = B.Recipe(s.kind, s.id)
  if not r or not B.SameRecipe(r, s.recipe) then
    if s.kind == "classic" and GetTradeSkillSelectionIndex then
      local idx = num(call(GetTradeSkillSelectionIndex))
      r = idx and B.ReadClassic(idx)
      if r then s.id, s.recipe = idx, r; return r end
    end
    session.sel = nil
    return nil
  end
  s.recipe = r
  return r
end

-- Batches -----------------------------------------------------------------------------------------------------------------------
local function snapshot(r)
  local s = { out = r.outID and B.Count(r.outID) or nil, reagents = {} }
  for i, rg in ipairs(r.reagents) do s.reagents[i] = B.CountAny(rg.ids) end
  return s
end

-- "Create" / "Create All" was pressed (post-hook: the game already accepted the call).
function B.OnCraftRequest(kind, id, count)
  if not me or B.Paused() then return end
  local r = B.Recipe(kind, id)
  if not r then return end
  count = num(count) or 1
  count = math.max(1, math.min(B.MAX_COUNT, math.floor(count)))
  local old = session.batch
  -- The game refuses a new craft while one is being cast ("Another action is in progress"): the post-hook still runs,
  -- so the running batch is kept and the refused call is ignored.
  if old and not old.ending and (old.casting or B.CastingThis(old)) then return end
  me.seq = (me.seq or 0) + 1
  local b = { id = me.seq, recipe = r, want = count, done = 0, started = clockNow(), t = now(), before = snapshot(r),
    durations = {}, interrupts = 0, results = 0, made = 0, warn = {} }
  b.plan = B.Plan(r, count)
  b.warn = B.PlanWarnings(r, b.plan)
  local ls = session.lastStart
  local started = ls and B.CastMatches(b, ls.spell, ls.name) and clockNow() - ls.at <= 1
  if started then b.castStart = ls.at; b.lastEvent = ls.at end
  if old and not old.ending and not started then
    -- The game may still refuse this call (no materials, no station...): the running batch is replaced only when the
    -- new batch's first cast starts. A new batch that never casts is dropped and the old one goes on.
    session.pending = b
    after(B.START_WAIT, function() if session.pending == b then session.pending = nil end end)
    return
  end
  B.StartBatch(b)
end

function B.StartBatch(b)
  if session.pending == b then session.pending = nil end
  local old = session.batch
  if old and old ~= b then
    if not old.ending then B.EndBatch(old, "replaced", true) else B.Finalize(old, false) end
  end
  session.batch = b
  B.ScheduleGap(b, B.START_WAIT)
  B.Changed("start")
end

function B.CastMatches(b, spell, name)
  if not b then return false end
  spell = num(spell)
  if spell and b.recipe.spell then return spell == b.recipe.spell end
  name = str(name)
  if not name and spell then
    if C_Spell and C_Spell.GetSpellName then name = str(call(C_Spell.GetSpellName, spell))
    elseif GetSpellInfo then name = str((call(GetSpellInfo, spell))) end
  end
  return name ~= nil and name == b.recipe.name
end

function B.ScheduleGap(b, wait)
  b.tok = (b.tok or 0) + 1
  local tok = b.tok
  after(wait, function()
    if session.batch == b and b.tok == tok and not b.ending then B.GapCheck(b) end
  end)
end

-- Is the player casting this batch's recipe right now?
function B.CastingThis(b)
  if not UnitCastingInfo then return false end
  local name, _, _, _, _, _, _, _, spell = call(UnitCastingInfo, "player")
  if not str(name) and not num(spell) then return false end
  return B.CastMatches(b, spell, name)
end

function B.Repeating()
  local U = T_U()
  if U and U.IsRecipeRepeating then return call(U.IsRecipeRepeating) == true end
  if GetTradeskillRepeatCount then return (num(call(GetTradeskillRepeatCount)) or 0) > 1 end
  return false
end

function B.GapCheck(b)
  if B.CastingThis(b) then B.ScheduleGap(b, B.GAP); return end
  local waited = clockNow() - (b.lastEvent or b.started)
  if not b.closed and not b.combat and B.Repeating() and waited < B.GAP_MAX then B.ScheduleGap(b, 1); return end
  if b.done == 0 and not b.castStart then
    -- The game never started a cast (out of range of the station, an error...): nothing happened, nothing is logged.
    session.batch = nil
    B.Changed("discard")
    return
  end
  B.EndBatch(b, B.StopReason(b))
end

function B.OnCastStart(spell, guid)
  spell = num(spell)
  session.lastStart = { spell = spell, at = clockNow() }
  local p = session.pending
  if p and B.CastMatches(p, spell) then B.StartBatch(p) end   -- the game took the new Create: it replaces the old batch
  local b = session.batch
  if not b or b.ending or not B.CastMatches(b, spell) then return end
  b.tok = (b.tok or 0) + 1          -- a pending "stopped?" check is void
  b.castStart, b.lastEvent, b.casting, b.castGUID = clockNow(), clockNow(), true, str(guid)
  B.Changed("progress")
end

function B.OnCastSucceeded(spell)
  spell = num(spell)
  local b = session.batch
  -- Another spell or an item used during the batch (a potion, equipping, disenchanting...) can move items: no bag claim.
  if b and not B.CastMatches(b, spell) then B.Taint("another spell or item was used"); return end
  if not b or b.ending then return end
  if b.combat and not inCombat() then b.combat = nil end   -- a craft finished after the fight: the fight did not stop it
  local t = clockNow()
  -- Cycle time: from the previous craft's end (or this cast's start) to now; it includes the short pause between crafts.
  local from = b.lastDone or b.castStart
  if from then
    local secs = t - from
    if secs > 0 then b.durations[#b.durations + 1] = secs; B.Remember(b.recipe, secs) end
  end
  b.done = b.done + 1
  b.lastDone, b.lastEvent, b.casting, b.castStart = t, t, false, nil
  b.err = nil                        -- an error before a craft that then finished did not stop anything
  if b.done >= b.want then B.EndBatch(b, "finished") else B.ScheduleGap(b, B.GAP) end
  B.Changed("progress")
end

function B.OnCastStopped(spell, how, guid)
  spell = num(spell)
  local b = session.batch
  if not b or b.ending then return end
  if spell and not B.CastMatches(b, spell) then return end
  -- While a craft is being cast, a failure with another cast GUID is a refused extra press, not the running cast.
  guid = str(guid)
  if b.casting and b.castGUID and guid and guid ~= b.castGUID then return end
  if how == "interrupted" or how == "failed" then
    -- A failed repeat between two crafts (bags full, a reagent gone) counts as much as an interrupted cast.
    b.interrupts = b.interrupts + 1
    b.lastStop = how
    b.casting = false
    b.lastEvent = clockNow()
    B.ScheduleGap(b, B.GAP)
  else
    b.casting = false
  end
end

-- The 12.x client reports each crafted result (positive proof the item was made).
function B.OnCraftResult(data)
  if type(data) ~= "table" then return end
  local b = session.batch
  session.resultSupported = true
  if not b or not b.recipe.outID then return end
  local id = num(data.itemID)
  if id and id == b.recipe.outID then b.results = b.results + (num(data.quantity) or 1) end
end

-- Error messages: kind of stop. Only an error close to one of the batch's casts counts (not a coincidence elsewhere).
local ERRS = {
  -- "Bags full" only on the game's own "Inventory is full." ("That bag is full." comes from moving items by hand, and
  -- "You can't carry any more of those items." is the item's own limit, not bag room).
  { "bags", { "ERR_INV_FULL" }, { "inventory is full" } },
  { "limit", { "ERR_ITEM_MAX_COUNT" }, { "carry any more" } },
  { "materials", { "SPELL_FAILED_REAGENTS" }, { "missing reagent" } },
  { "moving", { "SPELL_FAILED_MOVING", "ERR_NOT_WHILE_MOVING" }, { "while moving" } },
  { "station", { "SPELL_FAILED_REQUIRES_SPELL_FOCUS" }, { "^requires " } },
  { "interrupted", { "SPELL_FAILED_INTERRUPTED", "INTERRUPTED" }, { "interrupted" } },
}
function B.ErrorKind(msg)
  msg = str(msg)
  if not msg then return nil end
  local low = msg:lower()
  for _, e in ipairs(ERRS) do
    for _, g in ipairs(e[2]) do
      local s = str(_G[g])
      if s then
        if s == msg then return e[1] end
        if s:find("%%s") then
          local pat = "^" .. s:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", ".+") .. "$"
          if msg:match(pat) then return e[1] end
        end
      end
    end
    for _, p in ipairs(e[3]) do if low:find(p) then return e[1] end end
  end
  return "other"
end

function B.OnError(msg)
  msg = str(msg)
  local b = session.batch
  if not msg or not b or b.ending then return end
  local ref = b.lastEvent or b.started
  if clockNow() - ref > B.ERR_WINDOW and not b.casting then return end
  local kind = B.ErrorKind(msg)
  -- A specific reason ("Can't do that while moving") is not overwritten by a vaguer one ("Interrupted", an unrelated
  -- message), whichever order the client sends them in.
  if b.err and B.ErrRank(kind) < B.ErrRank(b.err.kind) then return end
  b.err = { kind = kind, text = msg }
end

function B.ErrRank(kind)
  if kind == "other" then return 0 elseif kind == "interrupted" then return 1 end
  return 2
end

-- Something else touched the bags (loot, mail, vendor, trade, bank, auction, a deleted item, a quest turn-in, equipping,
-- another spell or item use): the bag check stays silent.
function B.Taint(what)
  local b, p = session.batch, session.pending
  if b then b.tainted = b.tainted or what end
  if p then p.tainted = p.tainted or what end
end

function B.StopReason(b)
  if b.done >= b.want then return "finished" end
  if b.combat then return "combat" end
  if b.err and b.err.kind ~= "other" and b.err.kind ~= "interrupted" then return b.err.kind end
  local can = B.CanMake(b.recipe)
  if can ~= nil and can < 1 then return "materials" end
  if b.closed then return "closed" end
  if b.lastStop or (b.err and b.err.kind == "interrupted") then return "interrupted" end
  return "unknown"
end

B.REASONS = {
  finished = "finished", replaced = "replaced by a new batch", combat = "combat", bags = "bags full",
  materials = "out of materials", moving = "you moved", station = "away from the crafting station",
  closed = "profession window closed", interrupted = "interrupted", unknown = "stopped (reason unknown)",
  limit = "you carry the most of this item allowed",
  cancelled = "tracking paused",
}
function B.ReasonText(reason) return B.REASONS[reason] or tostring(reason) end

-- The batch is over: wait for the bags to settle, then check and keep a receipt.
function B.EndBatch(b, reason, now_)
  if not b or b.ending then return end
  b.ending, b.reason, b.endedAt = true, reason, clockNow()
  b.tok = (b.tok or 0) + 1
  if now_ then B.Finalize(b, false); return end
  after(B.SETTLE, function() if not b.final then B.Finalize(b, true) end end)
  B.Changed("ending")
end

-- Bag check. settled = false: the bags may not have caught up, so only a clean result is reported (never a loss).
function B.Verify(b, settled)
  local r = b.recipe
  local v = { state = "ok", lost = 0, wasted = 0, made = nil }
  local after_ = snapshot(r)
  -- Materials gone: per reagent, used minus what the finished crafts needed.
  local extra, used = nil, {}
  local readable = #r.reagents > 0
  for i, rg in ipairs(r.reagents) do
    local was, is = b.before.reagents[i], after_.reagents[i]
    if was == nil or is == nil then readable = false
    else
      used[i] = was - is
      local over = math.floor((used[i] - b.done * rg.n) / rg.n)
      if extra == nil or over < extra then extra = over end
    end
  end
  v.used = used
  if r.outID and b.before.out and after_.out then v.made = after_.out - b.before.out end
  if b.tainted then v.state = "unchecked"; v.why = "your bags changed for another reason (" .. b.tainted .. ")"; return v end
  if not settled then
    if r.outID and v.made and v.made >= b.done * r.minMade then return v end
    v.state = "unchecked"; v.why = "a new batch started before the bags settled"; return v
  end
  -- Materials used for casts that never finished (the cast was interrupted after the server took them).
  -- Not when the bags hold an item beyond what the counted crafts give: another craft did finish (its success event came
  -- after the batch ended or was missed), so the materials are not proven lost.
  if readable and extra and extra >= 1 then
    local explained = r.outID and (v.made == nil or v.made >= (b.done + 1) * r.minMade)
    if not explained then v.wasted = extra end
  end
  if not r.outID then
    v.state = (v.wasted > 0) and "wasted" or "noitem"
    return v
  end
  if v.made == nil then v.state = "unchecked"; v.why = "the bag count was not readable"; return v end
  local expectMin = b.done * r.minMade
  if v.made < expectMin then
    -- The client's own craft results, when it sends them, are proof the items were made.
    local proven = session.resultSupported and b.results >= expectMin
    -- Only a loss if the materials of those crafts are provably gone too.
    local matsGone = readable
    if readable then
      for i, rg in ipairs(r.reagents) do if (used[i] or 0) < b.done * rg.n then matsGone = false end end
    end
    if not proven and matsGone then
      v.lost = b.done - math.floor(math.max(0, v.made) / r.minMade)
      v.state = "short"
    elseif not proven then
      v.state = "unchecked"; v.why = "fewer items in the bags, but the materials do not add up either"
    end
  end
  if v.state == "ok" and v.wasted > 0 then v.state = "wasted" end
  return v
end

function B.Finalize(b, settled)
  if b.final then return end
  b.final = true
  if session.batch == b then session.batch = nil end
  local v = B.Verify(b, settled)
  local r = b.recipe
  local secs = math.max(0, (b.endedAt or clockNow()) - b.started)
  local rc = {
    id = b.id, t = b.t, name = r.name, spell = r.spell, outID = r.outID, outName = r.outName or (r.outID and B.ItemName(r.outID)),
    want = b.want, done = b.done, minMade = r.minMade, maxMade = r.maxMade, made = v.made, reason = b.reason,
    err = b.err and b.err.text or nil, secs = math.floor(secs + 0.5), state = v.state, lost = v.lost, wasted = v.wasted,
    why = v.why, zone = str(call(GetRealZoneText)), mats = {},
  }
  for i, rg in ipairs(r.reagents) do
    rc.mats[#rc.mats + 1] = { id = rg.ids[1], name = rg.name or B.ItemName(rg.ids[1]), n = rg.n, used = v.used and v.used[i] }
  end
  rc.problem = (v.state == "short" or v.state == "wasted") or nil
  B.Keep(rc)
  B.Today(b.done, secs)
  B.Changed("done")
  B.Alert(rc)
  return rc
end

function B.Keep(rc)
  table.insert(me.log, 1, rc)
  while #me.log > B.MAX_LOG do
    -- Problem receipts outlive plain ones: drop the oldest plain receipt first.
    local drop
    for i = #me.log, 1, -1 do if not me.log[i].problem then drop = i; break end end
    table.remove(me.log, drop or #me.log)
  end
end

function B.Today(crafts, secs)
  local day = (date and date("%Y-%m-%d")) or "?"
  if me.today.day ~= day then me.today = { day = day, crafts = 0, secs = 0, batches = 0 } end
  me.today.crafts = me.today.crafts + (crafts or 0)
  me.today.secs = me.today.secs + math.floor((secs or 0) + 0.5)
  me.today.batches = me.today.batches + 1
end

function B.FindReceipt(id)
  id = num(id)
  for _, rc in ipairs(me.log) do if rc.id == id then return rc end end
  return nil
end

function B.LatestProblem()
  for _, rc in ipairs(me.log) do if rc.problem then return rc end end
  return nil
end

-- Texts -------------------------------------------------------------------------------------------------------------------
function B.ItemLabel(id, name)
  name = name or (id and B.ItemName(id))
  if name and id then return name .. " (" .. id .. ")" end
  return name or (id and ("item " .. id)) or "?"
end

-- "Runecloth Bolt: 14/20, bags full (Inventory is full.)"
function B.ReceiptLine(rc)
  local line = (rc.name or "?") .. ": " .. rc.done .. "/" .. rc.want .. ", " .. B.ReasonText(rc.reason)
  if rc.err and rc.reason ~= "finished" then line = line .. " (" .. rc.err .. ")" end
  if rc.state == "short" then line = line .. " |cffff7060- " .. plural(rc.lost, "craft") .. " gave no item|r"
  elseif rc.state == "wasted" then line = line .. " |cffff7060- materials gone for " .. plural(rc.wasted, "craft") .. " that never finished|r" end
  if rc.secs and rc.secs > 0 then line = line .. ", " .. B.Duration(rc.secs) end
  return line
end

function B.TicketText(rc)
  local out = {}
  local who = str(call(UnitName, "player")) or "?"
  local realm = str(call(GetRealmName)) or "?"
  out[#out + 1] = "WoW: Forever crafting report (written down by the Batchwise addon)"
  out[#out + 1] = "Character: " .. who .. " - " .. realm
  out[#out + 1] = "Date: " .. stamp(rc.t) .. " (local time)" .. (rc.zone and ("   Zone: " .. rc.zone) or "")
  out[#out + 1] = "Recipe: " .. (rc.name or "?") .. (rc.spell and (" (spell " .. rc.spell .. ")") or "")
  out[#out + 1] = "Requested: " .. rc.want .. "   Crafts finished: " .. rc.done .. "   Stopped: " .. B.ReasonText(rc.reason)
    .. (rc.err and (" (\"" .. rc.err .. "\")") or "")
  if rc.outID then
    local expect = rc.done * (rc.minMade or 1)
    out[#out + 1] = "Item: " .. B.ItemLabel(rc.outID, rc.outName) .. "   Expected at least: " .. expect
      .. "   Received: " .. (rc.made and tostring(rc.made) or "unknown")
  end
  if #(rc.mats or {}) > 0 then
    local m = {}
    for _, x in ipairs(rc.mats) do
      m[#m + 1] = (x.used and (x.used .. " x ") or "") .. B.ItemLabel(x.id, x.name) .. " (" .. x.n .. " per craft)"
    end
    out[#out + 1] = "Materials used: " .. table.concat(m, ", ")
  end
  if rc.state == "short" then
    out[#out + 1] = "Problem: " .. plural(rc.lost, "finished craft") .. " used the materials but no item arrived in the bags."
  elseif rc.state == "wasted" then
    out[#out + 1] = "Problem: the materials of " .. plural(rc.wasted, "craft") .. " are gone, but the craft never finished."
  elseif rc.state == "unchecked" then
    out[#out + 1] = "Not checked: " .. (rc.why or "unknown")
  else
    out[#out + 1] = "Bag check: no problem found."
  end
  return table.concat(out, "\n")
end

-- Alerts ------------------------------------------------------------------------------------------------------------------
-- One chat line (deferred until after combat), plus sound and taskbar flash if switched on. Small batches without a
-- problem stay silent.
function B.Alert(rc)
  if B.Paused() then return end
  local early = rc.reason ~= "finished"
  local big = rc.want >= db.opts.min
  if not rc.problem and not big then return end
  if not rc.problem and rc.reason == "replaced" then return end
  if not rc.problem and not early and not db.opts.done then return end
  local line = (rc.problem and "|cffff7060" or (early and "|cffffd060" or "|cff40c040")) .. (early and "stopped" or "done") .. "|r - " .. B.ReceiptLine(rc)
  if rc.problem then line = line .. " /bw ticket" end
  if inCombat() then session.pendingSay[#session.pendingSay + 1] = line else say(line) end
  if db.opts.sound and PlaySound then
    local kit = SOUNDKIT or {}
    local id = (rc.problem or early) and (kit.RAID_WARNING or 8959) or (kit.READY_CHECK or kit.UI_PROFESSIONS_CRAFTING_COMPLETE or 8960)
    pcall(PlaySound, id)
  end
  if db.opts.flash and FlashClientIcon then pcall(FlashClientIcon) end
  if B.ShowResult and not inCombat() then B.ShowResult(rc) end
end

-- Status and sample ---------------------------------------------------------------------------------------------------------
function B.StatusLine()
  local parts = {}
  local b = session.batch
  if b then parts[#parts + 1] = "crafting " .. b.recipe.name .. " " .. b.done .. "/" .. b.want end
  local problems = 0
  for _, rc in ipairs(me.log) do if rc.problem then problems = problems + 1 end end
  parts[#parts + 1] = plural(#me.log, "batch", "batches") .. " logged" .. (problems > 0 and (", " .. problems .. " with a problem") or "")
  if me.today.day == ((date and date("%Y-%m-%d")) or "?") and me.today.crafts > 0 then
    parts[#parts + 1] = "today " .. plural(me.today.crafts, "craft") .. " in " .. B.Duration(me.today.secs)
  end
  local o = db.opts
  parts[#parts + 1] = "panel " .. (o.auto and "on" or "off") .. ", strip " .. (o.strip and "on" or "off") .. ", sound "
    .. (o.sound and "on" or "off") .. ", flash " .. (o.flash and "on" or "off") .. ", alerts from " .. o.min
  if B.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, "; ") .. "."
end

function B.SampleBatch()
  local r = { key = "s3914", spell = 3914, name = "Runecloth Bolt", outID = 14048, outName = "Bolt of Runecloth", minMade = 1, maxMade = 1,
    reagents = { { ids = { 14047 }, n = 4, name = "Runecloth" } }, reqs = { { name = "Spinning Wheel", met = true } } }
  local b = { sample = true, id = 0, recipe = r, want = 20, done = 7, started = clockNow() - 210, t = now(), durations = { 30, 30 },
    before = {}, warn = { "bags hold about 14 of 20 results (used-up materials may free a little more)" }, results = 0, interrupts = 0 }
  b.plan = { want = 20, mats = 20, fits = 14, per = 30, eta = 600, reqs = r.reqs, missingReq = {} }
  return b
end

-- Time left for a running batch (nil: unknown).
function B.Left(b)
  local per
  if #b.durations > 0 then
    local sum = 0
    for _, d in ipairs(b.durations) do sum = sum + d end
    per = sum / #b.durations
  else
    per = B.PerCraft(b.recipe)
  end
  if not per then return nil end
  local left = (b.want - b.done) * per
  local since = b.casting and b.castStart or b.lastDone
  if since then left = left - math.min(per, math.max(0, clockNow() - since)) end
  return math.max(0, left)
end

-- Changes and init ------------------------------------------------------------------------------------------------------
local listeners = {}
function B.OnChange(fn) listeners[#listeners + 1] = fn end
function B.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

B.DEFAULTS = { auto = true, strip = true, sound = true, flash = true, done = true, min = 2 }

function B.Init()
  BatchwiseDB = type(BatchwiseDB) == "table" and BatchwiseDB or {}
  db = BatchwiseDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(B.DEFAULTS) do
    if type(v) == "boolean" and type(db.opts[k]) ~= "boolean" then db.opts[k] = v end
    if type(v) == "number" and (type(db.opts[k]) ~= "number" or db.opts[k] < 1) then db.opts[k] = v end
  end
  db.recipes = type(db.recipes) == "table" and db.recipes or {}
  for k, rec in pairs(db.recipes) do
    if type(k) ~= "string" or type(rec) ~= "table" or type(rec.d) ~= "table" then db.recipes[k] = nil
    else
      for i = #rec.d, 1, -1 do if type(rec.d[i]) ~= "number" or rec.d[i] <= 0 then table.remove(rec.d, i) end end
    end
  end
  BatchwiseCharDB = type(BatchwiseCharDB) == "table" and BatchwiseCharDB or {}
  me = BatchwiseCharDB
  me.log = type(me.log) == "table" and me.log or {}
  for i = #me.log, 1, -1 do
    local rc = me.log[i]
    if type(rc) ~= "table" or type(rc.id) ~= "number" or type(rc.want) ~= "number" or type(rc.done) ~= "number" then table.remove(me.log, i)
    elseif type(rc.mats) ~= "table" then rc.mats = {} end
  end
  me.seq = type(me.seq) == "number" and me.seq or 0
  for _, rc in ipairs(me.log) do if rc.id > me.seq then me.seq = rc.id end end
  me.today = type(me.today) == "table" and me.today or {}
  for _, k in ipairs({ "crafts", "secs", "batches" }) do if type(me.today[k]) ~= "number" then me.today[k] = 0 end end
  B.db, B.me = db, me
end

function B.SetPaused(p)
  me.paused = p and true or nil
  if p then
    local b = session.batch
    if b then b.final = true; b.tok = (b.tok or 0) + 1; session.batch = nil end   -- a pending batch is dropped, not logged
    session.pending = nil
    if B.HideAll then B.HideAll() end
    say("paused on this character: crafting is not watched and nothing shows by itself. /bw on to resume.")
  else
    say("on: your crafting batches are watched again.")
  end
  B.Changed("paused")
end

function B.OnCombat(on)
  session.combat = on
  if on then
    local b = session.batch
    if b and not b.ending then b.combat = true end
    if B.HideForCombat then B.HideForCombat() end
  else
    local lines = session.pendingSay
    session.pendingSay = {}
    if not B.Paused() then for _, l in ipairs(lines) do say(l) end end
    B.Changed("combat")
  end
end

function B.OnTradeClose()
  session.sel = nil
  local b = session.batch
  if b and not b.ending then
    b.closed = true
    b.lastEvent = b.lastEvent or clockNow()
    B.ScheduleGap(b, 1)
  end
  B.Changed("close")
end

-- Hooks -------------------------------------------------------------------------------------------------------------------
-- Post-hooks only: they watch what you pressed, they never press anything.
-- Each hook is placed once; the classic profession window loads on demand, so this runs again when it opens.
function B.InstallHooks()
  if not hooksecurefunc then return end
  local h = session.hooks or {}
  session.hooks = h
  local U = T_U()
  if not h.craft and U and type(U.CraftRecipe) == "function" then
    h.craft = pcall(hooksecurefunc, U, "CraftRecipe", function(recipeID, count) pcall(B.OnCraftRequest, "modern", recipeID, count) end)
  end
  if not h.doTrade and type(_G.DoTradeSkill) == "function" then
    h.doTrade = pcall(hooksecurefunc, "DoTradeSkill", function(index, count) pcall(B.OnCraftRequest, "classic", index, count) end)
  end
  if not h.select and type(_G.TradeSkillFrame_SetSelection) == "function" then
    h.select = pcall(hooksecurefunc, "TradeSkillFrame_SetSelection", function(index) pcall(B.OnSelect, "classic", index) end)
  end
  local reg = _G.EventRegistry
  if not h.registry and type(reg) == "table" and type(reg.RegisterCallback) == "function" then
    h.registry = true
    pcall(reg.RegisterCallback, reg, "ProfessionsRecipeListMixin.Event.OnRecipeSelected", function(_, info)
      if type(info) == "table" then pcall(B.OnSelect, "modern", info.recipeID) end
    end, B)
  end
end

-- Slash -----------------------------------------------------------------------------------------------------------------
B.HELP = {
  "/bw - open the window (batches and receipts)   /bw status",
  "/bw plan - materials, bag room and time for the recipe selected in your profession window",
  "/bw log [n] - the last batches in chat   /bw ticket [n] - support ticket text (default: newest problem)",
  "/bw test - show a sample progress panel (nothing is stored)",
  "/bw auto on|off - the progress panel during a batch   /bw strip on|off - the plan line under the profession window",
  "/bw sound on|off   /bw flash on|off - taskbar flash   /bw done on|off - also alert when a batch finishes",
  "/bw min <n> - alert only for batches of at least n crafts (now: %d)",
  "/bw off | on - pause or resume on this character   /bw clear - delete this character's batch log",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function B.Help()
  for _, l in ipairs(B.HELP) do say((l:gsub("%%d", tostring(db.opts.min)))) end
end

function B.Slash(input)
  if not me then return end
  local cmd, arg = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd, arg = (cmd or ""):lower(), (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then B.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then B.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then B.Help()
  elseif cmd == "" and B.Paused() then say("paused - /bw on to resume")
  elseif cmd == "" or cmd == "show" then
    if B.Toggle then B.Toggle() else say(B.StatusLine()) end
  elseif cmd == "status" then say(B.StatusLine())
  elseif cmd == "plan" then
    local r = B.Selected()
    if not r then say("open your profession window and pick a recipe first."); return end
    local p = B.Plan(r)
    say(r.name .. ": " .. B.PlanLine(r, p))
    for _, w in ipairs(B.PlanWarnings(r, B.Plan(r, p.mats))) do say("  " .. w) end
  elseif cmd == "log" or cmd == "last" then
    local n = math.max(1, math.min(20, tonumber(arg) or 5))
    if #me.log == 0 then say("no batches logged yet."); return end
    for i = 1, math.min(n, #me.log) do say(i .. ". " .. stamp(me.log[i].t) .. " " .. B.ReceiptLine(me.log[i])) end
  elseif cmd == "ticket" or cmd == "report" then
    local i = tonumber(arg)
    local rc = i and me.log[i] or (not i and B.LatestProblem())
    if not rc then say(i and ("no batch #" .. i .. ".") or "no batch with a problem. /bw ticket <n> for any batch in /bw log."); return end
    if not (B.ShowTicket and B.ShowTicket(rc)) then for line in B.TicketText(rc):gmatch("[^\n]+") do say(line) end end
  elseif cmd == "test" then
    if B.Paused() then say("paused - /bw on to resume"); return end
    if inCombat() then say("after combat."); return end
    if not (B.ShowProgress and B.ShowProgress(B.SampleBatch(), true)) then say("sample: Runecloth Bolt 7/20, about 6m 30s left.") end
  elseif cmd == "auto" or cmd == "strip" or cmd == "sound" or cmd == "flash" or cmd == "done" then
    db.opts[cmd] = onOff(arg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    B.Changed(cmd == "strip" and "strip" or "opts")
  elseif cmd == "min" then
    local n = tonumber(arg)
    if not n or n < 1 or n > 1000 then say("usage: /bw min <1-1000> (now " .. db.opts.min .. ")"); return end
    db.opts.min = math.floor(n)
    say("alerts for batches of " .. db.opts.min .. " or more crafts (problems are always reported).")
    B.Changed("opts")
  elseif cmd == "clear" then
    local n = #me.log
    for i = n, 1, -1 do me.log[i] = nil end
    say("deleted " .. plural(n, "batch", "batches") .. " from the log.")
    B.Changed("clear")
  else
    B.Help()
  end
end

-- "/batchwise" always; "/bw" only when no other addon (or the game) uses it.
function B.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= B.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "BATCHWISE" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function B.RegisterSlash(claim)
  SLASH_BATCHWISE1 = "/batchwise"
  if claim and (SLASH_BATCHWISE2 == "/bw" or not B.SlashTaken("/bw")) then SLASH_BATCHWISE2 = "/bw"; B.CMD = "/bw" end
  SlashCmdList.BATCHWISE = B.Slash
end

-- Event frame -----------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
B.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_INTERRUPTED", "UNIT_SPELLCAST_FAILED",
  "UNIT_SPELLCAST_FAILED_QUIET", "UNIT_SPELLCAST_STOP", "UPDATE_TRADESKILL_CAST_STOPPED", "TRADE_SKILL_ITEM_CRAFTED_RESULT",
  "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_LIST_UPDATE", "BAG_UPDATE_DELAYED", "UI_ERROR_MESSAGE",
  "LOOT_OPENED", "MAIL_SHOW", "MERCHANT_SHOW", "TRADE_SHOW", "BANKFRAME_OPENED", "AUCTION_HOUSE_SHOW", "DELETE_ITEM_CONFIRM", "GUILDBANKFRAME_OPENED",
  "QUEST_TURNED_IN", "PLAYER_EQUIPMENT_CHANGED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local TAINT = { LOOT_OPENED = "loot", MAIL_SHOW = "mailbox", MERCHANT_SHOW = "vendor", TRADE_SHOW = "trade",
  BANKFRAME_OPENED = "bank", AUCTION_HOUSE_SHOW = "auction house", DELETE_ITEM_CONFIRM = "an item was deleted",
  GUILDBANKFRAME_OPENED = "guild bank", QUEST_TURNED_IN = "a quest turn-in", PLAYER_EQUIPMENT_CHANGED = "equipment changed" }

-- Bag and list updates come in bursts: the plan line is re-read at most a few times a second.
function B.PlanSoon()
  if not (C_Timer and C_Timer.After) then B.Changed("plan"); return end
  if session.planQueued then return end
  session.planQueued = true
  after(0.25, function() session.planQueued = nil; B.Changed("plan") end)
end

function B.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Batchwise" then return end
    B.Init()
    B.RegisterSlash(false)
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    B.RegisterSlash(true)   -- every addon is loaded now: claim /bw only if it is still free
    B.InstallHooks()
    return
  elseif event == "PLAYER_REGEN_DISABLED" then B.OnCombat(true); return
  elseif event == "PLAYER_REGEN_ENABLED" then B.OnCombat(false); return
  end
  if B.Paused() then return end
  local a1, a2, a3 = ...
  if event == "UNIT_SPELLCAST_START" then if a1 == "player" then B.OnCastStart(a3, a2) end
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then if a1 == "player" then B.OnCastSucceeded(a3) end
  elseif event == "UNIT_SPELLCAST_INTERRUPTED" then if a1 == "player" then B.OnCastStopped(a3, "interrupted", a2) end
  elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_FAILED_QUIET" then if a1 == "player" then B.OnCastStopped(a3, "failed", a2) end
  elseif event == "UNIT_SPELLCAST_STOP" then if a1 == "player" then B.OnCastStopped(a3, "stop", a2) end
  elseif event == "UPDATE_TRADESKILL_CAST_STOPPED" then
    local b = session.batch
    if b and not b.ending then B.ScheduleGap(b, B.GAP) end
  elseif event == "TRADE_SKILL_ITEM_CRAFTED_RESULT" then B.OnCraftResult(a1)
  elseif event == "TRADE_SKILL_SHOW" then B.InstallHooks(); B.Changed("show"); B.PlanSoon()   -- again once the window has drawn
  elseif event == "TRADE_SKILL_CLOSE" then B.OnTradeClose()
  elseif event == "TRADE_SKILL_LIST_UPDATE" or event == "BAG_UPDATE_DELAYED" then B.PlanSoon()
  elseif event == "UI_ERROR_MESSAGE" then B.OnError(str(a2) or str(a1))
  elseif TAINT[event] then B.Taint(TAINT[event])
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(B.OnEvent, ...)
  if not ok and B.debug then say("error: " .. tostring(err)) end
end)
