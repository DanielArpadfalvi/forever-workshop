-- Cratewise: fill your Waylaid Supply Crates in WoW: Forever.
-- Finds the crates in your bags and bank, shows which bundle you can fill right now (from bags, bank or an alt),
-- notices new crates as you loot them, adds crate lines to material tooltips and tracks Merchant's Favor toward a goal.
-- It only reads; it never moves, buys or mails anything.

-- The Forever client hides some values from addons during combat ("secret" values): they cannot be
-- compared, joined or used in arithmetic. Events carrying one are skipped instead of raising errors.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local C = _G.Cratewise
C.VERSION = "0.1.5"
C.CMD = "/crate"   -- the command shown in help; /cratewise when another addon already owns /crate

-- Is a slash command free (not used by the game or another addon)?
function C.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.CRATEWISE then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "CRATEWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /cratewise always; the short /crate only when nothing else uses it
function C.RegisterSlash()
  SLASH_CRATEWISE1 = "/cratewise"
  if C.SlashFree("/crate") then SLASH_CRATEWISE2 = "/crate"; C.CMD = "/crate" else SLASH_CRATEWISE2 = nil; C.CMD = "/cratewise" end
end
local db, me
local session = { dirty = {}, scanned = false }
C.session = session

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc8a060Cratewise:|r " .. msg) end
C.say = say
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function InCombat() return InCombatLockdown and InCombatLockdown() or false end
local function nowTime() return time and time() or 0 end

-- Lookups --------------------------------------------------------------------------------------------
C.BY_NAME, C.USED_BY, C.RELEVANT = {}, {}, {}
for i, c in ipairs(C.CRATES) do
  local def = { index = i, short = c[1], tier = c[2], category = c[3], bundles = {} }
  def.name = "Waylaid Crate: " .. c[1]
  for _, b in ipairs(c[4]) do
    def.bundles[#def.bundles + 1] = { item = b[1], count = b[2] }
    C.USED_BY[b[1]] = C.USED_BY[b[1]] or {}
    table.insert(C.USED_BY[b[1]], { crate = def, count = b[2] })
    C.RELEVANT[b[1]] = true
  end
  C.CRATES[i] = def
  C.BY_NAME[def.name] = def
  C.RELEVANT[def.name] = true
end
C.RELEVANT[C.FAVOR_NAME] = true
C.RELEVANT["Notarized Shipping Container"] = true

function C.SealedTier(name)
  return type(name) == "string" and name:match("^Sealed (%a+) Crate$") or nil
end
local function relevant(name) return C.RELEVANT[name] or C.SealedTier(name) ~= nil end
C.relevant = relevant

function C.Find(text)
  if not text or text == "" then return nil end
  local t = text:lower()
  for _, def in ipairs(C.CRATES) do if def.short:lower() == t or def.name:lower() == t then return def end end
  for _, def in ipairs(C.CRATES) do if def.short:lower():find(t, 1, true) then return def end end
end

-- Characters ----------------------------------------------------------------------------------------
local function charKey()
  local name = UnitName("player") or "?"
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  realm = realm:gsub("%s", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end

function C.Init()
  CratewiseDB = CratewiseDB or {}
  db = CratewiseDB
  db.chars = db.chars or {}
  db.opts = db.opts or {}
  -- login: the login summary is opt-in since 0.1.3 (quiet login).
  for k, v in pairs({ tooltip = true, loot = true, login = false }) do if db.opts[k] == nil then db.opts[k] = v end end
  local key = charKey()
  db.chars[key] = db.chars[key] or {}
  me = db.chars[key]
  me.bags = me.bags or {}; me.bank = me.bank or {}; me.favorLog = me.favorLog or {}
  me.faction = (UnitFactionGroup and UnitFactionGroup("player")) or me.faction or "Alliance"
  me.level = UnitLevel("player") or me.level
  C.db, C.me, C.key = db, me, key
end
function C.Me() return me end
-- Paused on this character (/crate off): nothing shown on its own; crates are still counted silently.
function C.Paused() return me ~= nil and me.paused == true end

-- Containers ----------------------------------------------------------------------------------------
local function linkName(link) return link and link:match("%[(.-)%]") end
local function bagSlots(bag) local f = api(C_Container, "GetContainerNumSlots"); return f and (f(bag) or 0) or 0 end
local function bagItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then return info.hyperlink, info.stackCount or 1 end
    return nil
  end
  if GetContainerItemInfo then
    local _, count, _, _, _, _, link = GetContainerItemInfo(bag, slot)
    return link, count or 1
  end
end
-- Bag numbers: the 12.x client lists them in Enum.BagIndex (reagent bag, bank tabs); older clients use
-- 0-4 for bags and -1 plus 5-10 for the bank.
local function enumLists()
  local B = Enum and Enum.BagIndex
  if type(B) ~= "table" or not B.Backpack then return nil end
  local bags, bank = {}, {}
  for name, v in pairs(B) do
    if type(v) == "number" and type(name) == "string" then
      if name == "Backpack" or name:match("^Bag_%d+$") or name == "ReagentBag" or name == "Keyring" then bags[#bags + 1] = v
      elseif name == "Bank" or name == "Reagentbank" or name:match("^BankBag_%d+$") or name:match("^CharacterBankTab_%d+$") then bank[#bank + 1] = v end
    end
  end
  table.sort(bags); table.sort(bank)
  return bags, bank
end
local function bankList()
  local _, bank = enumLists()
  if bank and #bank > 0 then return bank end
  local list = { BANK_CONTAINER or -1 }
  local first = (NUM_BAG_SLOTS or 4) + 1
  for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do list[#list + 1] = b end
  return list
end

-- Counts of the relevant items, and how many item links were read at all.
local function count(bags)
  local out, seen = {}, 0
  for _, bag in ipairs(bags) do
    for slot = 1, bagSlots(bag) do
      local link, n = bagItem(bag, slot)
      local name = linkName(link)
      if name then seen = seen + 1 end
      if name and relevant(name) then out[name] = (out[name] or 0) + (n or 1) end
    end
  end
  return out, seen
end

local function cratesIn(t)
  local out = {}
  for name, n in pairs(t) do if C.BY_NAME[name] then out[name] = n end end
  return out
end

function C.ScanBags()
  local before = cratesIn(me.bags)
  local bags, seen = count(enumLists() or { 0, 1, 2, 3, 4 })
  -- Right after login the client may not have the bags yet: an empty read is not a real baseline.
  C.RecordFavor()
  if seen == 0 and not session.scanned then return {} end
  me.bags = bags
  me.updated = nowTime()
  local new = {}
  -- Crates taken out of the bank or the mailbox are not new.
  if session.scanned and not session.bankOpen and not session.mailOpen then
    for name, n in pairs(cratesIn(me.bags)) do
      if n > (before[name] or 0) then new[#new + 1] = C.BY_NAME[name] end
    end
  end
  session.scanned = true
  table.sort(new, function(a, b) return a.index < b.index end)
  return new
end

function C.ScanBank()
  -- 0.1.4: only while the bank is open. A delayed scan that runs after the bank closed (closed within the 0.5 s
  -- throttle, or deferred by combat) reads empty bank slots and used to wipe the saved bank counts.
  if not session.bankOpen then return end
  me.bank = count(bankList())
  me.bankSeen = true
end

-- Counting ---------------------------------------------------------------------------------------------
function C.Have(rec, item)
  return (rec.bags[item] or 0), (rec.bank and rec.bank[item] or 0)
end

-- Mail only reaches characters of the same faction on the same (or a connected) realm. 0.1.4: alts on other
-- realms are no longer offered as a source. A key without a realm is unknown and still counts.
local function realmOf(key) return type(key) == "string" and key:match("%-(.+)$") or nil end
local function connectedRealms()
  local f = C_AutoComplete and C_AutoComplete.GetAutoCompleteRealms
  local set = {}
  if type(f) == "function" then
    local ok, list = pcall(f)
    if ok and type(list) == "table" and not isSecret(list) then
      for _, r in ipairs(list) do if type(r) == "string" and not isSecret(r) then set[(r:gsub("%s", ""))] = true end end
    end
  end
  return set
end
function C.SameMailRealm(keyA, keyB, connected)
  local a, b = realmOf(keyA), realmOf(keyB)
  if not a or not b or a == b then return true end
  connected = connected or connectedRealms()
  return connected[a] == true and connected[b] == true
end

-- Other characters of the same faction and realm group (mail only works there).
function C.AltsWith(item, exceptRec)
  local out, total = {}, 0
  local base = exceptRec or me
  local baseKey = C.key
  for key, rec in pairs(db.chars) do if rec == base then baseKey = key end end
  local connected = connectedRealms()
  for key, rec in pairs(db.chars) do
    if rec ~= exceptRec and rec.faction == base.faction and C.SameMailRealm(key, baseKey, connected) then
      local n = (rec.bags and rec.bags[item] or 0) + (rec.bank and rec.bank[item] or 0)
      if n > 0 then out[#out + 1] = { key = key, n = n }; total = total + n end
    end
  end
  table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.key < b.key end)
  return out, total
end

-- Every bundle of a crate with where the materials are. state: ready / bank / alts / short.
local RANK = { ready = 1, bank = 2, alts = 3, short = 4 }
function C.Options(def, rec)
  rec = rec or me
  local out = {}
  for _, b in ipairs(def.bundles) do
    local bags, bank = C.Have(rec, b.item)
    local alts, altTotal = C.AltsWith(b.item, rec)
    local o = { item = b.item, need = b.count, bags = bags, bank = bank, alts = alts, altTotal = altTotal }
    if bags >= b.count then o.state = "ready"
    elseif bags + bank >= b.count then o.state = "bank"
    elseif bags + bank + altTotal >= b.count then o.state = "alts"
    else o.state = "short" end
    o.missing = math.max(0, b.count - bags - bank - altTotal)
    o.fraction = math.min(1, (bags + bank + altTotal) / b.count)
    out[#out + 1] = o
  end
  table.sort(out, function(a, b)
    if RANK[a.state] ~= RANK[b.state] then return RANK[a.state] < RANK[b.state] end
    if a.fraction ~= b.fraction then return a.fraction > b.fraction end
    -- among equal options, use the one that leaves you the most spare
    local sa, sb = a.bags + a.bank - a.need, b.bags + b.bank - b.need
    if sa ~= sb then return sa > sb end
    return a.item < b.item
  end)
  return out
end

function C.OptionText(o)
  if o.state == "ready" then return string.format("%s %d/%d - fill it now", o.item, o.bags, o.need) end
  if o.state == "bank" then return string.format("%s %d/%d (+%d in the bank)", o.item, o.bags, o.need, o.bank) end
  if o.state == "alts" then
    local who = {}
    for i, a in ipairs(o.alts) do if i <= 2 then who[#who + 1] = a.key:gsub("%-.*$", "") .. " " .. a.n end end
    return string.format("%s %d/%d (bank %d, alts: %s)", o.item, o.bags, o.need, o.bank, table.concat(who, ", "))
  end
  return string.format("%s %d/%d, %d short", o.item, o.bags + o.bank + o.altTotal, o.need, o.missing)
end

-- Crates a character holds: { def, bags, bank }.
function C.Held(rec)
  rec = rec or me
  local out = {}
  for _, def in ipairs(C.CRATES) do
    local bags, bank = C.Have(rec, def.name)
    if bags + bank > 0 then out[#out + 1] = { def = def, bags = bags, bank = bank } end
  end
  return out
end

function C.Sealed(rec)
  rec = rec or me
  local out, total = {}, 0
  for _, tier in ipairs(C.TIER_ORDER) do
    local n = (rec.bags["Sealed " .. tier .. " Crate"] or 0)
    if n > 0 then out[#out + 1] = { tier = tier, n = n }; total = total + n end
  end
  local notarized = rec.bags["Notarized Shipping Container"] or 0
  return out, total, notarized
end

function C.SealedFavor(rec)
  local lo, hi = 0, 0
  for _, s in ipairs((C.Sealed(rec))) do
    local f = C.TIERS[s.tier].favor
    lo, hi = lo + f[1] * s.n, hi + f[2] * s.n
  end
  return lo, hi
end

-- Merchant's Favor ------------------------------------------------------------------------------------
-- Forever may show Favor as a currency or as an item; Cratewise reads whichever exists.
function C.Favor()
  if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyListSize and C_CurrencyInfo.GetCurrencyListInfo then
    for i = 1, C_CurrencyInfo.GetCurrencyListSize() or 0 do
      local info = C_CurrencyInfo.GetCurrencyListInfo(i)
      if info and info.name == C.FAVOR_NAME then return info.quantity or 0 end
    end
  elseif GetCurrencyListSize and GetCurrencyListInfo then
    for i = 1, GetCurrencyListSize() or 0 do
      local name, isHeader, _, _, _, n = GetCurrencyListInfo(i)
      if name == C.FAVOR_NAME and not isHeader then return n or 0 end
    end
  end
  if me and me.bags[C.FAVOR_NAME] then return me.bags[C.FAVOR_NAME] end
  return nil
end

local function today() return math.floor(nowTime() / 86400) end
C.today = today

-- Gains per day, kept for 14 days; spending is not counted as negative gain.
function C.RecordFavor()
  local f = C.Favor()
  if f == nil then return end
  if me.favor and f > me.favor then
    local d = today()
    me.favorLog[d] = (me.favorLog[d] or 0) + (f - me.favor)
  end
  me.favor = f
  for d in pairs(me.favorLog) do if d < today() - 13 then me.favorLog[d] = nil end end
end

function C.FavorWeek(rec)
  rec = rec or me
  local sum, days = 0, 0
  for d, n in pairs(rec.favorLog or {}) do
    if d > today() - 7 then sum = sum + n; days = days + 1 end
  end
  return sum, days
end

function C.Goal()
  local g = db.opts.goal
  if not g then return nil end
  if type(g) == "number" then return { key = "custom", name = "your goal", cost = g } end
  for _, goal in ipairs(C.GOALS) do if goal.key == g then return goal end end
end

function C.GoalLine()
  local goal = C.Goal()
  if not goal then return nil end
  local have = C.Favor()
  if have == nil then return string.format("Goal: %s (%d Favor). Open your currency tab so Cratewise can read your Favor.", goal.name, goal.cost) end
  local left = math.max(0, goal.cost - have)
  if left == 0 then return string.format("Goal: %s - you have the %d Favor%s.", goal.name, goal.cost, goal.rep and (" (needs " .. goal.rep .. ")") or "") end
  local tier = "Apprentice"
  for _, t in ipairs(C.TIER_ORDER) do if (me.level or 0) >= C.TIERS[t].level then tier = t end end
  local f = C.TIERS[tier].favor
  local week = C.FavorWeek()
  local pace = ""
  if week > 0 then pace = string.format(" At this week's pace (%d) that is about %d more days.", week, math.ceil(left / (week / 7))) end
  return string.format("Goal: %s %d/%d Favor, %d to go: about %d-%d %s crates.%s", goal.name, have, goal.cost, left,
    math.ceil(left / f[2]), math.ceil(left / f[1]), tier, pace)
end

-- Tooltips ---------------------------------------------------------------------------------------------
function C.TooltipLines(itemName)
  if not me or not itemName then return {} end
  local lines = {}
  local def = C.BY_NAME[itemName]
  if def then
    local opts = C.Options(def)
    local best = opts[1]
    lines[#lines + 1] = "Cratewise: " .. C.OptionText(best)
    if best.state ~= "ready" and opts[2] then lines[#lines + 1] = "Cratewise: or " .. C.OptionText(opts[2]) end
    return lines
  end
  local tier = C.SealedTier(itemName)
  if tier then
    local f = C.TIERS[tier] and C.TIERS[tier].favor
    local t = C.TURNIN[me.faction] or C.TURNIN.Alliance
    if f then lines[#lines + 1] = string.format("Cratewise: %d-%d Merchant's Favor at %s", f[1], f[2], t.npc) end
    return lines
  end
  local uses = C.USED_BY[itemName]
  if uses then
    local held, other = {}, {}
    for _, u in ipairs(uses) do
      local bags, bank = C.Have(me, u.crate.name)
      local label = string.format("%s (%d)", u.crate.short, u.count)
      if bags + bank > 0 then held[#held + 1] = label else other[#other + 1] = label end
    end
    if #held > 0 then lines[#lines + 1] = "Cratewise: fills your " .. table.concat(held, ", ") end
    if #other > 0 then lines[#lines + 1] = "Cratewise: crate material for " .. table.concat(other, ", ") end
  end
  return lines
end

-- Change and scanning ------------------------------------------------------------------------------------
local listeners = {}
function C.OnChange(fn) listeners[#listeners + 1] = fn end
function C.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

function C.AnnounceNew(list)
  if not db.opts.loot or C.Paused() then return end
  for _, def in ipairs(list) do
    local best = C.Options(def)[1]
    say(string.format("New crate: %s. %s", def.short, C.OptionText(best)))
  end
end

function C.MarkDirty(what)
  session.dirty[what] = true
  if InCombat() or session.flushPending then return end
  session.flushPending = true
  local function run() session.flushPending = false; C.Flush() end
  if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end

function C.Flush()
  if InCombat() then return end
  local d = session.dirty
  session.dirty = {}
  local new = {}
  if d.bags then new = C.ScanBags() end
  if d.bank then C.ScanBank() end
  if d.favor then C.RecordFavor() end
  me.level = UnitLevel("player") or me.level
  C.AnnounceNew(new)
  if d.bags or d.bank or d.favor then C.Changed("scan") end
end

function C.LoginLine()
  local _, sealed, notarized = C.Sealed(me)
  local held = C.Held(me)
  local ready = 0
  for _, h in ipairs(held) do if h.bags > 0 and C.Options(h.def)[1].state == "ready" then ready = ready + 1 end end
  local parts = {}
  if ready > 0 then parts[#parts + 1] = string.format("%d crate%s you can fill now", ready, ready == 1 and "" or "s") end
  if sealed + notarized > 0 then
    local t = C.TURNIN[me.faction] or C.TURNIN.Alliance
    parts[#parts + 1] = string.format("%d sealed for %s, %s", sealed + notarized, t.npc, t.where)
  end
  if #parts == 0 then return nil end
  return table.concat(parts, "; ") .. ". " .. C.CMD .. " for details."
end

-- Slash ----------------------------------------------------------------------------------------------------
local function HELP() return {   -- built on use, so it names the command that works
  C.CMD .. " - open the window",
  C.CMD .. " list - your crates and the best bundle for each",
  C.CMD .. " <name> - every bundle of one crate, e.g. " .. C.CMD .. " apprentice herbs",
  C.CMD .. " find <item> - which crates take an item",
  C.CMD .. " goal kodo | mule | license | cert | tabard | <number> | off - Merchant's Favor goal",
  C.CMD .. " alts - crates and sealed crates on all characters",
  C.CMD .. " tooltip | loot | login - toggle tooltip lines, the new-crate message and the login summary",
  C.CMD .. " off | on - pause or resume Cratewise on this character (it keeps counting crates silently)",
} end

function C.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    me.paused = true
    if C.Hide then C.Hide() end
    say("paused on this character. " .. C.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    me.paused = nil
    say("on.")
  elseif cmd == "" and C.Paused() then
    say("paused – " .. C.CMD .. " on to resume")
  elseif cmd == "" or cmd == "show" then
    if C.Toggle then C.Toggle() else C.Slash("list") end
  elseif cmd == "list" then
    local held = C.Held(me)
    if #held == 0 then say("No Waylaid crates in your bags or bank.") end
    for _, h in ipairs(held) do
      local where = h.bank > 0 and (h.bags > 0 and string.format(" (x%d, %d in bank)", h.bags + h.bank, h.bank) or " (in bank)") or (h.bags > 1 and (" (x" .. h.bags .. ")") or "")
      say(string.format("%s%s: %s", h.def.short, where, C.OptionText(C.Options(h.def)[1])))
    end
    local line = C.LoginLine()
    if line then say(line) end
    local g = C.GoalLine()
    if g then say(g) end
    if not me.bankSeen then say("Open your bank once so Cratewise can count what is stored there.") end
  elseif cmd == "find" then
    local uses = C.USED_BY[rest]
    if not uses then
      for name, u in pairs(C.USED_BY) do if name:lower() == rest:lower() then uses = u; rest = name end end
    end
    if not uses then say("No crate takes " .. (rest ~= "" and rest or "that") .. ".") return end
    local list = {}
    for _, u in ipairs(uses) do list[#list + 1] = string.format("%s (%d)", u.crate.short, u.count) end
    say(rest .. ": " .. table.concat(list, ", "))
  elseif cmd == "goal" then
    local r = rest:lower()
    if r == "off" or r == "" then db.opts.goal = nil; say("Goal cleared.") return end
    local n = tonumber(r)
    if n and n > 0 then db.opts.goal = math.floor(n)
    else
      local found
      for _, g in ipairs(C.GOALS) do if g.key == r then found = g.key end end
      if not found then say("Goals: kodo, mule, license, cert, tabard, or a number.") return end
      db.opts.goal = found
    end
    say(C.GoalLine())
    C.Changed("goal")
  elseif cmd == "alts" then
    local keys = {}
    for key in pairs(db.chars) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
      local rec = db.chars[key]
      local held = C.Held(rec)
      local _, sealed, notarized = C.Sealed(rec)
      local names = {}
      for _, h in ipairs(held) do names[#names + 1] = h.def.short end
      say(string.format("  %s: %s%s", key, #names > 0 and table.concat(names, ", ") or "no crates",
        (sealed + notarized) > 0 and string.format(", %d sealed", sealed + notarized) or ""))
    end
  elseif cmd == "tooltip" or cmd == "loot" or cmd == "login" then
    db.opts[cmd] = not db.opts[cmd]
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  else
    local def = C.Find(input)
    if def then
      say(string.format("%s (%s, level %d) - one bundle:", def.name, def.tier, C.TIERS[def.tier].level))
      for _, o in ipairs(C.Options(def)) do say("  " .. C.OptionText(o)) end
    else
      for _, l in ipairs(HELP()) do say(l) end
    end
  end
end

-- Events ------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
C.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "PLAYERBANKSLOTS_CHANGED",
  "BANKFRAME_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "CURRENCY_DISPLAY_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP" }) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Cratewise" then
      C.Init()
      C.RegisterSlash()
      SlashCmdList.CRATEWISE = C.Slash
      if C.HookTooltip then C.HookTooltip() end
    end
  elseif not me then
    return
  elseif event == "PLAYER_LOGIN" then
    C.MarkDirty("bags")
    if C_Timer and C_Timer.After then
      C_Timer.After(6, function()
        if not db.opts.login or C.Paused() then return end
        local l = C.LoginLine(); if l then say(l) end
      end)
    end
  elseif event == "BAG_UPDATE_DELAYED" then
    C.MarkDirty("bags")
    -- Items moved into or out of a bank bag change the bank too.
    if session.bankOpen then C.MarkDirty("bank") end
  elseif event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
    if event == "BANKFRAME_OPENED" then session.bankOpen = true end
    C.MarkDirty("bank")
  elseif event == "BANKFRAME_CLOSED" then
    session.bankOpen = nil
  elseif event == "MAIL_SHOW" then
    session.mailOpen = true
  elseif event == "MAIL_CLOSED" then
    session.mailOpen = nil
  elseif event == "CURRENCY_DISPLAY_UPDATE" then
    C.MarkDirty("favor")
  elseif event == "PLAYER_REGEN_ENABLED" then
    if next(session.dirty) then C.Flush() end
  elseif event == "PLAYER_LEVEL_UP" then
    me.level = ... or me.level
  end
end)
