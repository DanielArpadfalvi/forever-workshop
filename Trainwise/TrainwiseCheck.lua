-- Trainwise purchase check: you paid a trainer, is the spell in your spellbook?
-- Forever players report gold taken at a class trainer with the spell never learned, and trained ranks missing
-- from the spellbook later. This file notices both, quietly. It only reads game state and writes to your own
-- chat window: it never buys, casts or clicks anything.
local W = Trainwise
local P = {}
W.Check = P

local QUIET_LOGIN = 10      -- seconds after login or /reload: nothing is printed
local TIMEOUT = 10          -- seconds after a purchase before it is judged
local WATCH_CONFIRM = 20    -- a spell missing at login must still be missing this much later
local WATCH_GIVEUP = 180    -- the login comparison gives up after this long without a clean read
local MAX_ISSUES = 10
local ISSUE_DAYS = 30
local PENDING_DAYS = 7
local MAX_BOOK = 1000       -- spellbook items read at most
local MAX_SEEN = 200        -- spellbook-watch problems remembered as already reported

-- Secret-safe readers: a hidden or unreadable value is "unknown" (nil), never "none" or 0.
local function sec(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end
local function anySecret(...)
  for i = 1, select("#", ...) do if sec((select(i, ...))) then return true end end
  return false
end
local function str(v) if not sec(v) and type(v) == "string" and v ~= "" then return v end end
local function num(v) if not sec(v) and type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function call(f, ...) if type(f) ~= "function" then return false end return pcall(f, ...) end
local function rankNum(r) r = str(r); return r and tonumber(r:match("(%d+)")) or nil end
local function safe(s) return (tostring(s or "?"):gsub("|", "||")) end
local function label(name, rank) return rank and (name .. " (" .. rank .. ")") or name end
P.RankNum = rankNum

local function now() return GetTime() end

P.pending = {}            -- purchases waiting for a verdict (paid ones are saved at logout)
P.loginAt = nil
P.inCombat = false
P.sawSpells = false       -- a SPELLS_CHANGED arrived since login
P.talentDirty = false     -- talents or spec changed since login: the login comparison is skipped
P.watchDone = false
P.recheckDone = false

local function me() return W.db and W.Me() or nil end

function P.Zone()
  for _, f in ipairs({ GetRealZoneText, GetZoneText }) do
    local ok, z = call(f)
    if ok and str(z) then return z end
  end
end

function P.SpecGroup()
  local f = (C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup) or GetActiveSpecGroup
  local ok, g = call(f)
  return ok and num(g) or nil
end

function P.Money()
  local ok, m = call(GetMoney)
  return ok and num(m) or nil
end

function P.InCombat()
  if P.inCombat then return true end
  local ok, v = call(InCombatLockdown)
  return ok and v == true
end

-- May a line go to chat now? Never in combat, never in the first seconds after login, never while paused.
function P.CanSpeak()
  local c = me()
  if not c or c.paused then return false end
  if P.InCombat() then return false end
  if not P.loginAt or now() < P.loginAt + QUIET_LOGIN then return false end
  return true
end

-- Read the spellbook: { [name] = { rn = highest rank number, unk = some rank text unreadable, talent = true } }.
-- Returns nil if anything is hidden or fails: a partial read is never used to call a spell missing.
-- A spell shown only under another spec counts as present with an unknown rank (never "missing"), and a flyout
-- (a folder of spells whose members are not read here) is noted under the FLYOUT key.
local FLYOUT = {}
P.FLYOUT = FLYOUT
function P.ReadBook()
  local out, seen = {}, 0
  local spellType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Spell
  local flyoutType = Enum and Enum.SpellBookItemType and Enum.SpellBookItemType.Flyout
  local function add(name, sub, kind, id, offSpec, talent)
    if anySecret(name, sub, kind, id, offSpec, talent) then return false end
    if kind == nil then return false end
    if kind == "FLYOUT" or (flyoutType ~= nil and kind == flyoutType) or (flyoutType == nil and kind == 4) then
      out[FLYOUT] = true
      return true
    end
    local isSpell = kind == "SPELL" or (spellType ~= nil and kind == spellType) or (spellType == nil and kind == 1)
    if not isSpell then return true end                       -- future spells, pet actions
    name = str(name)
    if not name then return false end
    if offSpec == true then                                   -- the other spec: present, rank not used
      local e = out[name] or { rn = 0 }
      e.unk = true
      out[name] = e
      return true
    end
    if sub == nil and num(id) and C_Spell and C_Spell.GetSpellSubtext then
      local ok, s = pcall(C_Spell.GetSpellSubtext, id)
      if not ok or sec(s) then return false end
      sub = s
    end
    local e = out[name] or { rn = 0 }
    out[name] = e
    local rn = rankNum(sub)
    if rn then
      if rn > e.rn then e.rn = rn end
    elseif str(sub) then
      e.unk = true                    -- some other text ("Passive", "Racial"): rank unknown
    else
      e.plain = true                  -- no rank text at all
    end
    if talent == true then e.talent = true end
    seen = seen + 1
    return true
  end
  local B = C_SpellBook
  if B and B.GetNumSpellBookSkillLines and B.GetSpellBookSkillLineInfo and B.GetSpellBookItemInfo then
    local bank = (Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player) or 0
    local ok, lines = pcall(B.GetNumSpellBookSkillLines)
    lines = ok and num(lines)
    if not lines then return nil end
    local items = 0
    for l = 1, math.min(lines, 50) do
      local ok2, info = pcall(B.GetSpellBookSkillLineInfo, l)
      if not ok2 or type(info) ~= "table" or sec(info) then return nil end
      local off, n = num(info.itemIndexOffset), num(info.numSpellBookItems)
      if not off or not n then return nil end
      local offSpec = info.offSpecID
      if sec(offSpec) then return nil end
      local lineOff = num(offSpec) ~= nil and offSpec ~= 0
      do
        for i = off + 1, off + n do
          items = items + 1
          if items > MAX_BOOK then return nil end
          local ok3, it = pcall(B.GetSpellBookItemInfo, i, bank)
          if not ok3 or type(it) ~= "table" or sec(it) then return nil end
          local name, sub
          if B.GetSpellBookItemName then
            local ok4, a, b = pcall(B.GetSpellBookItemName, i, bank)
            if not ok4 then return nil end
            name, sub = a, b
          end
          if name == nil then name, sub = it.name, it.subName end
          local talent
          if B.IsClassTalentSpellBookItem then
            local ok5, v = pcall(B.IsClassTalentSpellBookItem, i, bank)
            if ok5 then talent = v end
          end
          local isOff = it.isOffSpec
          if sec(isOff) then return nil end
          if not add(name, sub, it.itemType, it.spellID or it.actionID, lineOff or isOff == true, talent) then return nil end
        end
      end
    end
  elseif GetNumSpellTabs and GetSpellTabInfo and GetSpellBookItemName and GetSpellBookItemInfo then
    local ok, tabs = pcall(GetNumSpellTabs)
    tabs = ok and num(tabs)
    if not tabs then return nil end
    local items = 0
    for t = 1, math.min(tabs, 50) do
      local ok2, _, _, off, n, _, offSpec = pcall(GetSpellTabInfo, t)
      if not ok2 or anySecret(off, n, offSpec) then return nil end
      off, n = num(off), num(n)
      if not off or not n then return nil end
      local tabOff = num(offSpec) ~= nil and offSpec ~= 0
      for i = off + 1, off + n do
        items = items + 1
        if items > MAX_BOOK then return nil end
        local ok3, name, sub = pcall(GetSpellBookItemName, i, "spell")
        local ok4, kind, id = pcall(GetSpellBookItemInfo, i, "spell")
        if not ok3 or not ok4 then return nil end
        if not add(name, sub, kind, id, tabOff) then return nil end
      end
    end
  else
    return nil
  end
  if seen == 0 then return nil end   -- an empty spellbook is a loading spellbook
  return out
end

-- The spellbook read used for verdicts: it must already show at least 3 spells from your class trainer's list,
-- otherwise it is still loading (or nothing is known about your class yet) and nothing is judged.
function P.ReadClassBook()
  local c = me()
  local book = P.ReadBook()
  if not book or not c then return nil end
  local n = 0
  for name in pairs(P.WatchNames(c, true)) do if book[name] then n = n + 1; if n >= 3 then return book end end end
  return nil
end

-- Does the game know a spell by this name? true / false / nil (cannot tell). Name lookups only find your own spells.
function P.KnownByName(name)
  local f = (C_Spell and C_Spell.GetSpellInfo) or GetSpellInfo
  if type(f) ~= "function" or not str(name) then return nil end
  local ok, info = pcall(f, name)
  if not ok or sec(info) then return nil end
  return info ~= nil
end

-- Is this name (at this rank or higher) in the spellbook read? true / false / nil (cannot tell).
-- A name absent from the read only counts as missing for a ranked spell ("Rank N"): passives, proficiencies,
-- riding and other unranked services may never be listed in the spellbook as such. A flyout in the read, or a
-- name the game still knows, also means "cannot tell".
function P.Has(book, name, rank)
  if not book then return nil end
  local e = book[name]
  if not e then
    if not rankNum(rank) or book[FLYOUT] then return nil end
    if P.KnownByName(name) ~= false then return nil end
    return false
  end
  local want = rankNum(rank)
  if not want then return true end
  if e.rn >= want then return true end
  -- DISABLED until the spellbook's rank text is confirmed in game on the 12.x client: a name that is present
  -- but reads a lower rank may be stale or base-rank text, so it is "cannot tell", never "missing".
  -- (Was: unreadable rank text -> nil, otherwise false.)
  return nil
end

------------------------------------------------------------------------------------------------------------------
-- Purchases
------------------------------------------------------------------------------------------------------------------

-- Post-hook of BuyTrainerService(index): record what was bought. Wrapped in pcall by the caller.
function P.Record(index)
  local c = me()
  if not c or c.checkOff or not W.atClassTrainer then return end
  if not num(index) then return end
  local ok, name, rank, category = pcall(GetTrainerServiceInfo, index)
  if not ok or anySecret(name, rank, category) then return end
  name, rank = str(name), str(rank)
  if not name or category ~= "available" then return end   -- the game refuses the rest: nothing is paid
  local okc, cost = call(GetTrainerServiceCost, index)
  cost = okc and num(cost) or nil
  if not cost or cost <= 0 then return end                 -- free or unknown cost: there is no gold to miss
  local have = P.Money()
  if have and have < cost then return end                  -- cannot afford it: the game refuses, nothing is paid
  local key = name .. "|" .. (rank or "")
  for _, p in ipairs(P.pending) do
    if p.key == key and not p.done then return end         -- a second click on the same spell: one record
  end
  if P.lastMoney == nil then P.lastMoney = P.Money() end
  P.pending[#P.pending + 1] = { key = key, name = name, rank = rank, cost = cost, t = time(), at = now(),
    trainer = W.trainerName, zone = P.Zone() }
  P.Schedule(TIMEOUT + 0.5)
end

function P.OnBuy(...) pcall(P.Record, ...) end

-- PLAYER_MONEY: a drop of exactly the price marks that purchase paid. Anything else is not a payment.
function P.OnMoney()
  local m = P.Money()
  if m == nil then P.lastMoney = nil; return end
  local before = P.lastMoney
  P.lastMoney = m
  if not before or m >= before then return end
  local drop = before - m
  local open, sum = {}, 0
  for _, p in ipairs(P.pending) do
    if not p.paid and not p.done and not p.old then open[#open + 1] = p; sum = sum + p.cost end
  end
  -- Several open purchases with this price: the drop cannot say which one was paid (a refused click on one
  -- and a paid click on another look the same), so they are all marked ambiguous until each has its own drop.
  local same = {}
  for _, p in ipairs(open) do if p.cost == drop then same[#same + 1] = p end end
  if #same > 0 then
    same[1].paid = true
    for _, p in ipairs(P.pending) do
      if p.cost == drop and not p.done and not p.old then
        if #same > 1 then p.amb = true elseif p.paid then p.amb = nil end
      end
    end
    return
  end
  if #open > 1 and sum == drop then for _, p in ipairs(open) do p.paid = true end end
end

-- A spell was learned: matching purchases (and issues) are settled. No rank text counts as a match.
-- A learn event that matches no purchase by name (hidden name, or a spellbook name that differs from the trainer's)
-- settles the oldest recent purchase instead: a doubt never becomes a "not learned" line.
local function settleRecent()
  for _, p in ipairs(P.pending) do
    if not p.learned and not p.old and now() - p.at <= 30 then p.learned = true; return end
  end
end
function P.OnLearnedSpell(spellID)
  if not num(spellID) then settleRecent(); return end
  local name
  if C_Spell and C_Spell.GetSpellName then
    local ok, n = pcall(C_Spell.GetSpellName, spellID); if ok then name = n end
  end
  if name == nil and GetSpellInfo then
    local ok, n = pcall(GetSpellInfo, spellID)
    if ok then name = (type(n) == "table" and not sec(n)) and n.name or n end
  end
  name = str(name)
  if not name then settleRecent(); return end
  local sub
  local f = (C_Spell and C_Spell.GetSpellSubtext) or GetSpellSubtext
  if f then local ok, s = pcall(f, spellID); if ok and str(s) then sub = s end end
  local function match(rec) return rec.name == name and (not sub or not rec.rank or rec.rank == sub) end
  local hit = false
  for _, p in ipairs(P.pending) do if match(p) then p.learned = true; hit = true end end
  if not hit then settleRecent() end
  local c = me()
  for _, is in ipairs(c and c.issues or {}) do if is.kind == "purchase" and match(is) then is.resolved = true end end
end

-- After a trainer scan: a purchase listed as "used" was learned.
function P.FromList(spells)
  for _, p in ipairs(P.pending) do
    local s = spells and spells[p.key]
    if s and s.learned then p.learned = true end
  end
end

local function addIssue(c, is)
  c.issues = c.issues or {}
  table.insert(c.issues, is)
  while #c.issues > MAX_ISSUES do table.remove(c.issues, 1) end
end

-- Judge every purchase whose time is up. Needs: the timeout, a SPELLS_CHANGED since the purchase, gold taken,
-- and a clean spellbook read without the spell.
function P.JudgePurchases()
  local c = me()
  if not c then return end
  local quiet = not P.loginAt or now() < P.loginAt + QUIET_LOGIN
  local book, bookRead
  local keep = {}
  for _, p in ipairs(P.pending) do
    local due = p.old or now() >= p.at + TIMEOUT
    if p.learned then
      p.done = true
    elseif due and (not p.paid or p.amb) then
      p.done = true                               -- no deduction seen, or not sure whose it was: nothing is said
    elseif due and p.changed and not quiet then
      if not bookRead then book = P.ReadClassBook(); bookRead = true end
      local has = P.Has(book, p.name, p.rank)
      if has == true then
        p.done = true
      elseif has == false then
        p.done = true
        addIssue(c, { kind = "purchase", key = p.key, name = p.name, rank = p.rank, cost = p.cost, t = p.t,
          trainer = p.trainer, zone = p.zone, afterRelog = p.old or nil })
      end                                         -- nil: cannot tell yet, wait for the next change
    end
    if not p.done then keep[#keep + 1] = p end
  end
  P.pending = keep
end

------------------------------------------------------------------------------------------------------------------
-- Spellbook watch (off by default): class spells at their highest rank, compared with the last logout.
------------------------------------------------------------------------------------------------------------------

-- Names on your class trainer's list that are safe to watch: talent-tied entries (with an ability requirement)
-- are left out, because unlearning a talent removes them.
function P.WatchNames(c, all)
  local names, tied = {}, {}
  for _, s in pairs(c.spells or {}) do
    if type(s) == "table" and type(s.name) == "string" then
      if s.req then tied[s.name] = true else names[s.name] = true end
    end
  end
  for n in pairs(tied) do if all then names[n] = true else names[n] = nil end end
  return names
end

function P.Snapshot()
  local c = me()
  if not c or not c.watchOn then return false end
  if not P.watchDone then return false end         -- the last logout's list is not replaced before it is compared
  local book = P.ReadBook()
  if not book then return false end                -- a failed read never replaces the stored list
  local spells, n = {}, 0
  for name in pairs(P.WatchNames(c)) do
    local e = book[name]
    if e and not e.talent and not e.unk then
      spells[name] = e.rn > 0 and e.rn or 0
      n = n + 1
    end
  end
  if n == 0 then return false end
  c.book = { taken = time(), spec = P.SpecGroup(), spells = spells }
  return true
end

local function watchLabel(name, rn) return rn and rn > 0 and (name .. " (Rank " .. rn .. ")") or name end

-- One comparison. Returns a list of { name, rn } missing now, or nil if it cannot tell.
function P.WatchCompare(c)
  local prev = c.book and c.book.spells
  if not prev then return nil end
  local book = P.ReadBook()
  if not book then return nil end
  local total, present, missing = 0, 0, {}
  for name, rn in pairs(prev) do
    total = total + 1
    local e = book[name]
    if not e then
      missing[#missing + 1] = { name = name, rn = rn }
    else
      present = present + 1
      if rn > 0 and e.rn < rn and not e.unk and not e.plain then missing[#missing + 1] = { name = name, rn = rn } end
    end
  end
  -- a spellbook that is still loading looks like a mass loss: then nothing is said
  if total < 3 or present < 3 or #missing * 2 > total then return nil end
  table.sort(missing, function(a, b) return a.name < b.name end)
  return missing
end

function P.Watch()
  local c = me()
  if P.watchDone or not c then return end
  if not c.watchOn or not (c.book and c.book.spells) then P.watchDone = true; return end
  if P.talentDirty then P.watchDone = true; return end
  local saved, cur = c.book.spec, P.SpecGroup()
  if saved and cur ~= saved then P.watchDone = true; return end
  if now() > (P.loginAt or 0) + WATCH_GIVEUP then P.watchDone = true; return end
  if not P.sawSpells or now() < (P.loginAt or 0) + QUIET_LOGIN or P.InCombat() then return end
  local missing = P.WatchCompare(c)
  if not missing then P.Schedule(WATCH_CONFIRM); return end
  if not P.watchFirst then
    if #missing == 0 then P.watchDone = true; return end
    P.watchFirst = { at = now(), set = {} }
    for _, m in ipairs(missing) do P.watchFirst.set[m.name .. "|" .. m.rn] = true end
    P.Schedule(WATCH_CONFIRM + 0.5)
    return
  end
  if now() < P.watchFirst.at + WATCH_CONFIRM then return end
  P.watchDone = true
  c.watchSeen = c.watchSeen or {}
  local stillThere = {}
  for _, m in ipairs(missing) do stillThere[m.name .. "|" .. m.rn] = true end
  for k in pairs(c.watchSeen) do
    local name = k:match("^(.-)|")
    if not stillThere[k] and name and c.book.spells[name] then c.watchSeen[k] = nil end   -- back again: may be reported anew
  end
  for _, m in ipairs(missing) do
    local k = m.name .. "|" .. m.rn
    if P.watchFirst.set[k] and not c.watchSeen[k] then
      c.watchSeen[k] = true
      addIssue(c, { kind = "watch", key = k, name = m.name, rank = m.rn > 0 and ("Rank " .. m.rn) or nil,
        since = c.book.taken, t = time(), zone = P.Zone() })
    end
  end
end

-- After a relog, problems already reported are checked again, silently: learned now -> resolved,
-- still missing -> the ticket says so.
function P.Recheck()
  local c = me()
  if P.recheckDone or not c then return end
  if not P.sawSpells or now() < (P.loginAt or 0) + QUIET_LOGIN then return end
  local open = false
  for _, is in ipairs(c.issues or {}) do if is.prior and not is.resolved then open = true end end
  if not open then P.recheckDone = true; return end
  local book = P.ReadClassBook()
  if not book then return end
  P.recheckDone = true
  for _, is in ipairs(c.issues or {}) do
    if is.prior and not is.resolved then
      local has = P.Has(book, is.name, is.rank)
      if has == true then is.resolved = true elseif has == false then is.afterRelog = true end
    end
  end
end

------------------------------------------------------------------------------------------------------------------
-- Output
------------------------------------------------------------------------------------------------------------------

local function list(items, max)
  local out = {}
  for i, s in ipairs(items) do
    if i > max then out[#out + 1] = "+" .. (#items - max) .. " more"; break end
    out[#out + 1] = s
  end
  return table.concat(out, ", ")
end

-- Print each new problem once: one line for the purchases, one for the spellbook watch.
function P.Flush()
  local c = me()
  if not c or not P.CanSpeak() then return end
  local buys, lost, paid, where = {}, {}, 0, nil
  local book, bookRead
  for _, is in ipairs(c.issues or {}) do
    if not is.reported and not is.resolved then
      -- a problem kept from an earlier session (not printed then) is printed only after a fresh, clean read
      -- still shows it missing: the relog may have fixed it, and a spellbook that is still loading proves nothing
      local has
      if is.kind == "purchase" or is.prior then
        if not bookRead then book = P.ReadClassBook(); bookRead = true end
        has = P.Has(book, is.name, is.rank)
      end
      if has == true then
        is.resolved = true                                  -- learned in the meantime
      elseif is.prior and has ~= false then
        -- cannot tell yet: wait for the next read
      elseif is.kind == "purchase" then
        if not c.checkOff then                              -- purchase lines off: kept for /tw ticket, not printed
          is.reported = true
          buys[#buys + 1] = safe(label(is.name, is.rank)); paid = paid + (is.cost or 0)
          where = where or is.trainer
        end
      elseif is.kind == "watch" then
        is.reported = true
        lost[#lost + 1] = safe(label(is.name, is.rank))
      end
    end
  end
  local one = " Relog first; if it is still missing, " .. W.CMD .. " ticket gives you text for a ticket."
  local many = " Relog first; if they are still missing, " .. W.CMD .. " ticket gives you text for a ticket."
  if #buys == 1 then
    W.print(string.format("You paid %s for %s%s, but it is not in your spellbook.%s", W.Money(paid), buys[1],
      where and (" at " .. safe(where)) or "", one))
  elseif #buys > 1 then
    W.print(string.format("You paid %s in total for %s, but they are not in your spellbook.%s", W.Money(paid),
      list(buys, 4), many))
  end
  if #lost == 1 then
    W.print(string.format("%s was in your spellbook at your last logout and is missing now.%s", lost[1], one))
  elseif #lost > 1 then
    W.print(string.format("%s were in your spellbook at your last logout and are missing now.%s", list(lost, 4), many))
  end
end

local running = false
function P.Run()
  if running or not W.db then return end
  running = true
  pcall(P.JudgePurchases)
  pcall(P.Recheck)
  pcall(P.Watch)
  pcall(P.Flush)
  running = false
end

-- Timers only poke Run, which is idempotent: a stale timer does nothing harmful. No timer runs while idle,
-- and a timer already due sooner covers a later request.
-- A timer due earlier does not cover a later request (its Run finds the later work not yet due), so only a timer
-- due at about the same moment does.
P.timers = {}
function P.Schedule(delay)
  if not (C_Timer and C_Timer.After) then return end
  local t = now()
  local due = t + delay
  local n = 0
  for d in pairs(P.timers) do
    if d < t - 1 then P.timers[d] = nil                      -- fired long ago (or never): forget it
    elseif math.abs(d - due) < 0.5 then return
    else n = n + 1 end
  end
  if n >= 20 then return end
  P.timers[due] = true
  if not pcall(C_Timer.After, delay, function() P.timers[due] = nil; P.Run() end) then P.timers[due] = nil end
end

function P.Open()
  local c = me()
  local n = 0
  for _, is in ipairs(c and c.issues or {}) do if not is.resolved then n = n + 1 end end
  return n
end

local function stamp(t)
  local ok, s = pcall(date, "%Y-%m-%d %H:%M", t)
  return ok and type(s) == "string" and s or "?"
end

-- Text for a support ticket. No character name, only the spell, the price, the time, the trainer and the zone.
function P.TicketText()
  local c = me()
  local out = {}
  for _, is in ipairs(c and c.issues or {}) do
    if not is.resolved then
      if #out > 0 then out[#out + 1] = "" end
      if is.kind == "purchase" then
        out[#out + 1] = "Class trainer: gold was taken but the spell was not learned."
        out[#out + 1] = "Spell: " .. is.name
        out[#out + 1] = "Rank: " .. (is.rank or "none shown")
        out[#out + 1] = "Cost: " .. W.Money(is.cost or 0)
        out[#out + 1] = "Time: " .. stamp(is.t) .. " (my local time)"
        out[#out + 1] = "Trainer: " .. (is.trainer or "unknown")
        out[#out + 1] = "Zone: " .. (is.zone or "unknown")
        out[#out + 1] = is.afterRelog and "The spell is still not in my spellbook after relogging."
          or "The spell is not in my spellbook."
      else
        out[#out + 1] = "A trained spell is missing from my spellbook."
        out[#out + 1] = "Spell: " .. is.name
        out[#out + 1] = "Rank: " .. (is.rank or "none shown")
        out[#out + 1] = "In my spellbook on: " .. stamp(is.since) .. " (my local time)"
        out[#out + 1] = "Missing since: " .. stamp(is.t) .. " (my local time)"
        out[#out + 1] = "Zone: " .. (is.zone or "unknown")
        if is.afterRelog then out[#out + 1] = "It is still missing after relogging." end
      end
    end
  end
  return table.concat(out, "\n")
end

------------------------------------------------------------------------------------------------------------------
-- Saved data, events and commands
------------------------------------------------------------------------------------------------------------------

-- Sanitize on load into fresh tables, with caps.
function P.Load(c)
  local cutoff = time() - ISSUE_DAYS * 86400
  local issues = {}
  for _, is in ipairs(type(c.issues) == "table" and c.issues or {}) do
    if type(is) == "table" and type(is.name) == "string" and (is.kind == "purchase" or is.kind == "watch")
      and type(is.t) == "number" and is.t >= cutoff then
      issues[#issues + 1] = { kind = is.kind, key = tostring(is.key or is.name), name = is.name,
        rank = type(is.rank) == "string" and is.rank or nil, cost = num(is.cost) and is.cost > 0 and is.cost or nil,
        t = is.t, since = type(is.since) == "number" and is.since or nil,
        trainer = type(is.trainer) == "string" and is.trainer or nil, zone = type(is.zone) == "string" and is.zone or nil,
        reported = is.reported == true or nil, resolved = is.resolved == true or nil,
        afterRelog = is.afterRelog == true or nil, prior = true }
    end
  end
  while #issues > MAX_ISSUES do table.remove(issues, 1) end
  c.issues = issues
  -- paid purchases from the last session are judged after this login; unpaid ones are dropped
  P.pending = {}
  local pcut = time() - PENDING_DAYS * 86400
  for _, p in ipairs(type(c.pending) == "table" and c.pending or {}) do
    if type(p) == "table" and p.paid == true and type(p.name) == "string" and num(p.cost) and p.cost > 0
      and type(p.t) == "number" and p.t >= pcut and #P.pending < MAX_ISSUES then
      P.pending[#P.pending + 1] = { key = p.name .. "|" .. (type(p.rank) == "string" and p.rank or ""), name = p.name,
        rank = type(p.rank) == "string" and p.rank or nil, cost = p.cost, t = p.t, at = 0, paid = true, old = true,
        trainer = type(p.trainer) == "string" and p.trainer or nil, zone = type(p.zone) == "string" and p.zone or nil }
    end
  end
  c.pending = nil
  local seen, ns = {}, 0
  for k, v in pairs(type(c.watchSeen) == "table" and c.watchSeen or {}) do
    if type(k) == "string" and #k <= 200 and v == true and ns < MAX_SEEN then seen[k] = true; ns = ns + 1 end
  end
  c.watchSeen = seen
  if type(c.book) == "table" and type(c.book.spells) == "table" then
    local spells, nb = {}, 0
    for name, rn in pairs(c.book.spells) do
      if type(name) == "string" and #name <= 200 and type(rn) == "number" and rn >= 0 and rn < 100 and nb < MAX_BOOK then
        spells[name] = math.floor(rn); nb = nb + 1
      end
    end
    c.book = { taken = type(c.book.taken) == "number" and c.book.taken or nil,
      spec = type(c.book.spec) == "number" and c.book.spec or nil, spells = spells }
  else
    c.book = nil
  end
  c.checkOff = c.checkOff == true or nil
  c.watchOn = c.watchOn == true or nil
end

function P.Init()
  local c = me()
  if not c then return end
  P.Load(c)
  P.loginAt = now()
  P.sawSpells, P.talentDirty, P.watchDone, P.recheckDone, P.watchFirst = false, false, false, false, nil
  P.lastMoney = P.Money()
  for _, p in ipairs(P.pending) do p.changed = false end
  if #P.pending > 0 or P.Open() > 0 or c.watchOn then P.Schedule(QUIET_LOGIN + 0.5) end
end

function P.SaveOnLogout()
  local c = me()
  if not c then return end
  pcall(P.Snapshot)
  local keep = {}
  for _, p in ipairs(P.pending) do
    if p.paid and not p.amb and not p.done and not p.learned then
      keep[#keep + 1] = { name = p.name, rank = p.rank, cost = p.cost, t = p.t, paid = true, trainer = p.trainer, zone = p.zone }
    end
  end
  c.pending = #keep > 0 and keep or nil
end

local TALENT_EVENTS = { ACTIVE_TALENT_GROUP_CHANGED = true, TALENTS_INVOLUNTARILY_RESET = true,
  SPEC_INVOLUNTARILY_CHANGED = true, CONFIRM_TALENT_WIPE = true, PLAYER_SPECIALIZATION_CHANGED = true }
P.TALENT_EVENTS = TALENT_EVENTS

-- Called first from Trainwise's event handler, with the raw arguments (they may be secret).
function P.Event(e, ...)
  if not W.db then return end
  -- combat and talent state first, even when the arguments are hidden
  if e == "PLAYER_REGEN_DISABLED" then P.inCombat = true; return end
  if e == "PLAYER_REGEN_ENABLED" then P.inCombat = false; P.Run(); return end
  if TALENT_EVENTS[e] then P.talentDirty = true; return end
  if e == "CHARACTER_POINTS_CHANGED" then
    local change = num((...))
    -- spending a point adds spells; points coming back (a respec) or anything unreadable may remove them.
    -- One point right after a level up is the level's new point.
    if change == nil or change > 1 or (change > 0 and not (P.levelAt and now() - P.levelAt < 5)) then P.talentDirty = true end
    return
  end
  if e == "PLAYER_LEVEL_UP" then P.levelAt = now(); return end
  if e == "PLAYER_LOGOUT" then P.SaveOnLogout(); return end
  if e == "TRAINER_SHOW" then
    local ok, n = call(UnitName, "npc")
    W.trainerName = ok and str(n) or nil
    W.atClassTrainer = false
    return
  end
  if e == "TRAINER_CLOSED" then W.atClassTrainer = false; W.trainerName = nil; return end
  if e == "PLAYER_MONEY" then P.OnMoney(); return end
  if e == "LEARNED_SPELL_IN_TAB" or e == "LEARNED_SPELL_IN_SKILL_LINE" then
    P.OnLearnedSpell((...)); P.Run(); return
  end
  if e == "SPELLS_CHANGED" then
    P.sawSpells = true
    local t = now()
    for _, p in ipairs(P.pending) do if p.old or t >= p.at then p.changed = true end end
    P.Run()
  end
end

function P.Slash(cmd, arg)
  local c = W.Me()
  if cmd == "check" then
    if arg == "off" then c.checkOff = true; P.pending = {}; W.print("Purchase check off on this character.")
    elseif arg == "on" then c.checkOff = nil; W.print("Purchase check on.")
    else W.print("Purchase check " .. (c.checkOff and "off" or "on") .. ". " .. (P.Open() == 1 and "1 open problem." or P.Open() .. " open problems.") .. " " .. W.CMD .. " check on|off") end
    return true
  elseif cmd == "watch" then
    if arg == "on" and c.watchOn then W.print("Spellbook watch is already on.")
    elseif arg == "on" then
      c.watchOn = true
      P.watchDone = true                    -- nothing to compare this session; the list is kept from now on
      local okSnap = P.Snapshot()
      W.print("Spellbook watch on. Trainwise compares your trained class spells with the last logout" ..
        (okSnap and "." or " (the list is taken at logout)."))
    elseif arg == "off" then c.watchOn = nil; c.book = nil; W.print("Spellbook watch off.")
    else W.print("Spellbook watch " .. (c.watchOn and "on" or "off") .. ". " .. W.CMD .. " watch on|off") end
    return true
  elseif cmd == "ticket" then
    if arg == "clear" then c.issues = {}; c.watchSeen = {}; W.print("Problem list cleared."); return true end
    local text = P.TicketText()
    if text == "" then W.print("No open trainer or spellbook problems recorded."); return true end
    if P.InCombat() then W.print("After combat."); return true end
    if W.ShowTicket then W.ShowTicket(text) else for l in text:gmatch("[^\n]+") do W.print(safe(l)) end end
    return true
  end
  return false
end

if hooksecurefunc and BuyTrainerService then pcall(hooksecurefunc, "BuyTrainerService", P.OnBuy) end
for _, e in ipairs({ "SPELLS_CHANGED", "TRAINER_CLOSED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT",
  "CHARACTER_POINTS_CHANGED", "ACTIVE_TALENT_GROUP_CHANGED", "TALENTS_INVOLUNTARILY_RESET", "SPEC_INVOLUNTARILY_CHANGED",
  "CONFIRM_TALENT_WIPE", "PLAYER_SPECIALIZATION_CHANGED" }) do
  pcall(W.frame.RegisterEvent, W.frame, e)
end
