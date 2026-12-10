-- Keyward: dungeon keys and attunements for WoW: Forever, for every character and for your group.
-- Reads bags, keyring, bank and quests; shows chain progress; tells the group who carries which key;
-- warns before you abandon a quest that holds a key. It never posts to chat unless you type /kw tell.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

-- The Forever client hides some values from addons during combat ("secret" values): they cannot be
-- compared, joined or used in arithmetic. Events carrying one are skipped instead of raising errors.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local K = _G.Keyward
K.VERSION = "0.1.7"
K.CMD = "/kw"   -- the command shown in help; /keyward when another addon already owns /kw

-- Is a slash command free (not used by the game or another addon)?
function K.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.KEYWARD then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "KEYWARD" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /keyward always; the short /kw only when nothing else uses it
function K.RegisterSlash()
  SLASH_KEYWARD1 = "/keyward"
  if K.SlashFree("/kw") then SLASH_KEYWARD2 = "/kw"; K.CMD = "/kw" else SLASH_KEYWARD2 = nil; K.CMD = "/keyward" end
end
K.PREFIX = "KEYWARD"
K.PROTO = 1
K.SEND_GAP = 5
K.STALE = 900

local db, me
local session = { party = {}, log = {}, lastSend = -1000, dirty = {}, entered = nil }
K.session = session

local function now() return GetTime() end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7fc8f8Keyward:|r " .. msg) end
K.say = say
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function InCombat() return InCombatLockdown and InCombatLockdown() or false end
local function SendAddon(msg, kind, target)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if f then f(K.PREFIX, msg, kind, target) end
end

-- Text ---------------------------------------------------------------------------------------------
function K.Norm(s)
  if type(s) ~= "string" then return "" end
  s = s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
  s = s:gsub("[^%w%s]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  return s
end

-- Lookups built once ---------------------------------------------------------------------------------
K.BY_KEY, K.ITEM_TO_INST, K.ACCESS = {}, {}, {}
for i, inst in ipairs(K.INSTANCES) do
  inst.index = i
  K.BY_KEY[inst.key] = inst
  for _, item in ipairs(inst.items) do
    K.ITEM_TO_INST[item] = inst
    K.ACCESS[item] = true
  end
end
for _, item in ipairs(K.EXTRA_KEYS) do K.ACCESS[item] = true end

function K.Find(text)
  local t = K.Norm(text)
  if t == "" then return nil end
  for _, inst in ipairs(K.INSTANCES) do
    if K.Norm(inst.key) == t or K.Norm(inst.short) == t then return inst end
  end
  for _, inst in ipairs(K.INSTANCES) do
    if K.Norm(inst.name):find(t, 1, true) then return inst end
  end
end

function K.Steps(chainKey, faction)
  local c = K.CHAINS[chainKey]
  if not c then return {} end
  return c.both or c[faction or "Alliance"] or c.Alliance or {}
end

-- Character records ---------------------------------------------------------------------------------
local function charKey()
  local name = UnitName("player") or "?"
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  realm = realm:gsub("%s", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end
K.charKey = charKey

local function fresh(rec)
  rec.bags = rec.bags or {}     -- access items in bags or keyring (what opens doors)
  rec.bank = rec.bank or {}     -- access items in the bank
  rec.keyring = rec.keyring or {} -- every item on the keyring, known or not
  rec.done = rec.done or {}     -- [questID] = true
  rec.chains = rec.chains or {} -- [chainKey] = { step = n, inLog = name }
  return rec
end

function K.Init()
  KeywardDB = KeywardDB or {}
  db = KeywardDB
  db.chars = db.chars or {}
  db.opts = db.opts or {}
  for k, v in pairs({ tooltip = true, enter = true, sync = true, abandon = true }) do
    if db.opts[k] == nil then db.opts[k] = v end
  end
  local key = charKey()
  db.chars[key] = fresh(db.chars[key] or {})
  me = db.chars[key]
  local _, class = UnitClass("player")
  me.class = class or me.class
  me.faction = (UnitFactionGroup and UnitFactionGroup("player")) or me.faction or "Alliance"
  me.level = UnitLevel("player") or me.level
  K.db, K.me = db, me
end
function K.Me() return me end
-- /kw off pauses Keyward on this character (stored in its own record): no entry line, abandon warning or
-- tooltip lines. Keys are still noted quietly and group sync keeps answering, so /kw on picks up at once.
function K.IsPaused() return me and me.paused and true or false end

-- Containers -------------------------------------------------------------------------------------------
local function linkName(link) return link and link:match("%[(.-)%]") end
local function bagSlots(bag) local f = api(C_Container, "GetContainerNumSlots"); return f and (f(bag) or 0) or 0 end
local function bagItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    return info and info.hyperlink
  end
  if GetContainerItemInfo then return select(7, GetContainerItemInfo(bag, slot)) end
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

local function scan(bags, onItem)
  for _, bag in ipairs(bags) do
    for slot = 1, bagSlots(bag) do
      local name = linkName(bagItem(bag, slot))
      if name then onItem(name, bag) end
    end
  end
end

function K.ScanBags()
  local have, ring = {}, {}
  local bags = enumLists() or { 0, 1, 2, 3, 4 }
  local KR = KEYRING_CONTAINER or (Enum and Enum.BagIndex and Enum.BagIndex.Keyring)
  if not KR and bagSlots(-2) > 0 then KR = -2 end
  if KR then
    local found = false
    for _, b in ipairs(bags) do if b == KR then found = true end end
    if not found then bags[#bags + 1] = KR end
  end
  scan(bags, function(name, bag)
    if K.ACCESS[name] then have[name] = true end
    if KR and bag == KR then ring[name] = true end
  end)
  me.bags, me.keyring = have, ring
  me.updated = time and time() or 0
end

function K.ScanBank()
  -- 0.1.6: a closed bank reads as empty; that must not wipe what was seen there
  if session.bankOpen == false then return end
  local have = {}
  scan(bankList(), function(name) if K.ACCESS[name] then have[name] = true end end)
  me.bank = have
  me.bankSeen = true
end

-- Quests -------------------------------------------------------------------------------------------------
local function logTitles()
  local out = {}
  local numF = api(C_QuestLog, "GetNumQuestLogEntries")
  local n = numF and numF() or 0
  if type(n) ~= "number" then n = 0 end
  for i = 1, n do
    local title, header, id
    if C_QuestLog and C_QuestLog.GetInfo then
      local info = C_QuestLog.GetInfo(i)
      if info then title, header, id = info.title, info.isHeader, info.questID end
    elseif GetQuestLogTitle then
      local t, _, _, isHeader, _, _, _, qid = GetQuestLogTitle(i)
      title, header, id = t, isHeader, qid
    end
    if title and not header then out[#out + 1] = { title = title, id = id } end
  end
  return out
end

-- Where a character stands in a chain: last finished step (by flag), and the step in the log if any.
function K.ChainState(rec, chainKey, inLogSet)
  local steps = K.Steps(chainKey, rec.faction)
  local total = #steps
  local lastDone = 0
  for i, st in ipairs(steps) do
    if st[2] and rec.done[st[2]] then lastDone = i end
  end
  local inLog
  if inLogSet then
    -- 0.1.6: a quest ID in the log decides first (several steps share a title), then the title
    for i, st in ipairs(steps) do
      if i > lastDone and st[2] and inLogSet[st[2]] then inLog = i; break end
    end
    if not inLog then
      for i, st in ipairs(steps) do
        if i > lastDone and inLogSet[K.Norm(st[1])] then inLog = i; break end
      end
    end
  elseif rec.chains[chainKey] then
    inLog = rec.chains[chainKey].inLog
  end
  local current = math.max(lastDone, (inLog or 0) - 1)
  return { total = total, done = total > 0 and lastDone >= total, current = current, inLog = inLog,
           name = inLog and steps[inLog][1] or nil }
end

function K.ScanQuests()
  local set = {}
  for _, e in ipairs(logTitles()) do
    set[K.Norm(e.title)] = true
    if type(e.id) == "number" and e.id > 0 then set[e.id] = true end
  end
  session.log = set
  local flagged = api(C_QuestLog, "IsQuestFlaggedCompleted")
  for key in pairs(K.CHAINS) do
    for _, st in ipairs(K.Steps(key, me.faction)) do
      if st[2] and flagged and flagged(st[2]) then me.done[st[2]] = true end
    end
    local s = K.ChainState(me, key, set)
    me.chains[key] = { inLog = s.inLog }
  end
  -- the Dalaran sewer key only exists while Heart of Disruption is in the log
  local holds = K.CHAINS.dalaran.holds
  me.holdsDalaran = set[K.Norm(holds)] or nil
end

-- Status ------------------------------------------------------------------------------------------------
-- What a character has for an instance: "bags" (ready), "bank", "chain" (in progress), "none", "free" (nothing needed).
function K.Status(rec, inst)
  if #inst.items == 0 then return "free" end
  local inBags, inBank = {}, {}
  for _, item in ipairs(inst.items) do
    if rec.bags[item] then inBags[#inBags + 1] = item
    elseif rec.bank[item] then inBank[#inBank + 1] = item end
  end
  if inst.key == "dalaran" and rec.holdsDalaran and #inBags == 0 then inBags[1] = inst.items[1] end -- 0.1.6: not twice
  if #inBags > 0 then return "bags", inBags end
  if #inBank > 0 then return "bank", inBank end
  if inst.chain then
    local s = K.ChainState(rec, inst.chain)
    if s.done then
      if inst.key == "dalaran" then return "none" end -- the key leaves with the finished quest
      return "done", s
    end
    if s.current > 0 or s.inLog then return "chain", s end
  end
  return "none"
end

function K.StatusText(rec, inst)
  local st, info = K.Status(rec, inst)
  if st == "bags" then return "|cff40c040" .. table.concat(info, ", ") .. "|r", st end
  if st == "bank" then return "|cffd4a017in the bank: " .. table.concat(info, ", ") .. "|r", st end
  if st == "done" then return "|cffd4a017chain done, item not seen|r", st end
  if st == "chain" then
    local where = info.name and (" (" .. info.name .. ")") or ""
    return string.format("|cffd4a017chain step %d/%d%s|r", math.min(info.current + 1, info.total), info.total, where), st
  end
  if st == "free" then return "nothing needed", st end
  return "|cff909090none|r", st
end

-- Group sync ----------------------------------------------------------------------------------------------
function K.Encode(rec)
  local codes = {}
  for _, inst in ipairs(K.INSTANCES) do
    if K.Status(rec, inst) == "bags" then codes[#codes + 1] = inst.key end
  end
  return string.format("K:%d:%s:%s", K.PROTO, rec.class or "?", table.concat(codes, ","))
end

function K.Decode(msg)
  if type(msg) ~= "string" then return nil end
  if msg == "Q" then return { query = true } end
  local proto, class, list = msg:match("^K:(%d+):(%u+):([%w,]*)$")
  if not proto then return nil end
  local have = {}
  for code in list:gmatch("[^,]+") do
    if not K.BY_KEY[code] then return nil end
    have[code] = true
  end
  return { proto = tonumber(proto), class = class, have = have }
end

-- 0.1.6: an instance group (battleground, group finder) talks on INSTANCE_CHAT, not PARTY or RAID.
local function groupKind()
  if not (IsInGroup and IsInGroup()) then return nil end
  local home, inst = LE_PARTY_CATEGORY_HOME or 1, LE_PARTY_CATEGORY_INSTANCE or 2
  if IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  if IsInRaid and IsInRaid() then return "RAID" end
  return "PARTY"
end
local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
K.groupKind = groupKind

function K.Broadcast(force)
  if not db.opts.sync then return false end
  local kind = groupKind()
  if not kind then return false end
  if not force and now() - session.lastSend < K.SEND_GAP then
    if not session.sendPending and C_Timer and C_Timer.After then
      session.sendPending = true
      C_Timer.After(K.SEND_GAP, function() session.sendPending = false; K.Broadcast(true) end)
    end
    return false
  end
  session.lastSend = now()
  SendAddon(K.Encode(me), kind)
  return true
end

function K.Query(force)
  local kind = groupKind()
  if not kind or not db.opts.sync then return false end
  local gap = force and K.SEND_GAP or 30
  if session.lastQuery and now() - session.lastQuery < gap then return false end
  session.lastQuery = now()
  SendAddon("Q", kind)
  K.Broadcast(true)
  return true
end

local function shortName(name)
  if not name then return nil end
  if Ambiguate then return Ambiguate(name, "none") end
  return (name:gsub("%-.*$", ""))
end

function K.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= K.PREFIX then return end
  -- 0.1.6: only group channels, and only from someone in the group right now (a whisper could fake it)
  if channel ~= nil and not GROUP_CHANNELS[channel] then return end
  local who = shortName(sender)
  if not who or who == UnitName("player") then return end
  if not K.IsMember(who) then return end
  local d = K.Decode(msg)
  if not d then return end
  if d.query then K.Broadcast(); return end
  session.party[who] = { class = d.class, have = d.have, t = now() }
  K.Changed("party")
end

-- Chat lines are capped at 255 characters: split a long line at spaces (at most 4 parts, the rest cut).
function K.Chunks(text, max)
  max = max or 250
  local out, cur = {}, ""
  for word in text:gmatch("%S+") do
    if #word > max then word = word:sub(1, max) end
    if cur == "" then cur = word
    elseif #cur + 1 + #word <= max then cur = cur .. " " .. word
    else out[#out + 1] = cur; cur = word end
  end
  if cur ~= "" then out[#out + 1] = cur end
  if #out > 4 then
    for i = #out, 5, -1 do out[i] = nil end
    out[4] = out[4]:sub(1, max - 4) .. " ..."
  end
  return out
end

-- Everyone in the group right now: { name, class, me = bool }.
function K.Members()
  local list = { { name = UnitName("player") or "you", class = me.class, me = true } }
  local kind = groupKind()
  if not kind then return list end
  local n = GetNumGroupMembers and GetNumGroupMembers() or 0
  local raid = IsInRaid and IsInRaid()
  for i = 1, n do
    local unit = raid and ("raid" .. i) or ("party" .. i)
    local name, realm = UnitName(unit)
    if name and not isSecret(name) and name ~= list[1].name then
      -- 0.1.6: someone from another realm is "Name-Realm", as their addon messages are
      if type(realm) == "string" and not isSecret(realm) and realm ~= "" then name = name .. "-" .. realm:gsub("%s", "") end
      local _, class = UnitClass(unit)
      if isSecret(class) then class = nil end
      list[#list + 1] = { name = name, class = class }
    end
  end
  return list
end

function K.IsMember(name)
  for _, m in ipairs(K.Members()) do if not m.me and m.name == name then return true end end
  return false
end

function K.PruneParty()
  local inGroup = {}
  for _, m in ipairs(K.Members()) do inGroup[m.name] = true end
  for name, e in pairs(session.party) do
    if not inGroup[name] or now() - e.t > K.STALE then session.party[name] = nil end
  end
end

-- Group view of one instance.
function K.GroupStatus(inst)
  local r = { holders = {}, missing = {}, unknown = {}, pickers = {}, need = inst.need }
  for _, m in ipairs(K.Members()) do
    local has
    if m.me then has = K.Status(me, inst) == "bags"
    elseif session.party[m.name] then has = session.party[m.name].have[inst.key] and true or false end
    if has == true then r.holders[#r.holders + 1] = m.name
    elseif has == false then r.missing[#r.missing + 1] = m.name
    else r.unknown[#r.unknown + 1] = m.name end
    if inst.pick and m.class == "ROGUE" then r.pickers[#r.pickers + 1] = m.name end
  end
  if #inst.items == 0 then r.ok = true
  elseif inst.need == "each" then r.ok = #r.missing == 0 and #r.unknown == 0
  elseif inst.need == "one" then r.ok = #r.holders > 0
  else r.ok = true end
  return r
end

function K.GroupLine(inst)
  local g = K.GroupStatus(inst)
  local item = inst.items[1] or "nothing"
  if #inst.items == 0 then return inst.name .. ": nothing needed." end
  if inst.need == "each" then
    if g.ok then return string.format("%s: everyone has the %s.", inst.name, item) end
    local parts = {}
    if #g.missing > 0 then parts[#parts + 1] = "missing " .. table.concat(g.missing, ", ") end
    if #g.unknown > 0 then parts[#parts + 1] = "no Keyward (ask): " .. table.concat(g.unknown, ", ") end
    return string.format("%s needs a %s each: %s.", inst.name, item, table.concat(parts, "; "))
  end
  if #g.holders > 0 then
    return string.format("%s: %s (%s) - %s.", inst.name, table.concat(g.holders, ", "), table.concat(inst.items, " / "),
      inst.need == "one" and "the group is covered" or "optional")
  end
  -- 0.1.6: members without Keyward are unknown, so "nobody here" would be a guess
  local line = string.format(#g.unknown > 0 and "%s: nobody who shares keys has the %s" or "%s: nobody here has the %s",
    inst.name, table.concat(inst.items, " or "))
  if #g.pickers > 0 then line = line .. "; " .. table.concat(g.pickers, ", ") .. " may pick the lock (needs Lockpicking)" end
  if inst.bomb then line = line .. "; an Engineer's Seaforium Charge also works" end
  if #g.unknown > 0 then line = line .. "; unknown: " .. table.concat(g.unknown, ", ") end
  return line .. (inst.need == "nice" and " (optional)." or ".")
end

-- Instance entry ------------------------------------------------------------------------------------------------
function K.InstanceByZone(zone)
  if not zone or zone == "" then return nil end
  for _, inst in ipairs(K.INSTANCES) do
    for _, z in ipairs(inst.zone) do if z == zone then return inst end end
  end
end

function K.CheckEntry()
  local inInstance = IsInInstance and IsInInstance()
  if not inInstance then session.entered = nil return end
  local zone = GetInstanceInfo and GetInstanceInfo() or (GetRealZoneText and GetRealZoneText())
  local inst = K.InstanceByZone(zone)
  if not inst or session.entered == inst.key then return end
  session.entered = inst.key
  if not db.opts.enter or K.IsPaused() or inst.need == "nice" or #inst.items == 0 then return end
  K.Query(true)
  local function report() if not K.IsPaused() then say(K.GroupLine(inst)) end end
  if groupKind() and C_Timer and C_Timer.After then C_Timer.After(3, report) else report() end
end

-- Abandon warning -----------------------------------------------------------------------------------------------
function K.AbandonWarning(questName, questID)
  if not questName then return nil end
  local n = K.Norm(questName)
  if n == K.Norm(K.CHAINS.dalaran.holds) then
    return "Abandoning Heart of Disruption removes the Dalaran sewer key from your keyring."
  end
  for key, c in pairs(K.CHAINS) do
    local steps = K.Steps(key, me.faction)
    local at
    for i, st in ipairs(steps) do   -- 0.1.6: the quest ID tells same-named steps apart
      if questID and st[2] == questID then at = i; break end
    end
    if not at then
      for i, st in ipairs(steps) do if K.Norm(st[1]) == n then at = i; break end end
    end
    if at then return string.format("%s is step %d of %d of the %s chain.", questName, at, #steps, c.name) end
  end
end

function K.OnAbandon()
  if not db.opts.abandon or K.IsPaused() then return end
  local name = GetAbandonQuestName and GetAbandonQuestName()
  local id
  -- Newer clients: C_QuestLog.GetAbandonQuest gives the quest ID.
  if C_QuestLog and C_QuestLog.GetAbandonQuest then
    local okI, v = pcall(C_QuestLog.GetAbandonQuest)
    if okI and type(v) == "number" and not isSecret(v) and v > 0 then id = v end
  end
  if (not name or name == "") and id and C_QuestLog.GetTitleForQuestID then
    local title = C_QuestLog.GetTitleForQuestID(id)
    if title and not isSecret(title) then name = title end
  end
  if isSecret(name) then return end
  local w = K.AbandonWarning(name, id)
  if w then say("|cffff6060Careful:|r " .. w) end
end

-- Alts and tooltip -------------------------------------------------------------------------------------------
function K.Alts()
  local list = {}
  for key, rec in pairs(db.chars) do list[#list + 1] = { key = key, rec = fresh(rec) } end
  table.sort(list, function(a, b) return a.key < b.key end)
  return list
end

function K.Holders(inst, exceptMe)
  local out = {}
  for _, a in ipairs(K.Alts()) do
    if not (exceptMe and a.rec == me) then
      local st = K.Status(a.rec, inst)
      if st == "bags" or st == "bank" then out[#out + 1] = a.key:gsub("%-.*$", "") .. (st == "bank" and " (bank)" or "") end
    end
  end
  return out
end

-- Keyring items that are not in Keyward's data (new Forever keys).
function K.OtherKeys(rec)
  local out = {}
  for name in pairs(rec.keyring or {}) do
    if not K.ITEM_TO_INST[name] then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

function K.TooltipLines(itemName)
  if not me or not itemName then return {} end
  local inst = K.ITEM_TO_INST[itemName]
  local lines = {}
  if inst then
    local need = inst.need == "one" and "one per group" or (inst.need == "each" and "everyone needs one" or "optional")
    lines[#lines + 1] = string.format("Keyward: %s - %s (%s)", inst.name, inst.what, need)
    local others = K.Holders(inst, true)
    if #others > 0 then lines[#lines + 1] = "Keyward: also on " .. table.concat(others, ", ") end
  elseif K.ACCESS[itemName] then
    lines[#lines + 1] = "Keyward: a Forever key; Keyward does not know yet what it opens."
  end
  return lines
end

-- Change notification and scanning --------------------------------------------------------------------------
local listeners = {}
function K.OnChange(fn) listeners[#listeners + 1] = fn end
function K.Changed(what)
  if what == "mine" then K.Broadcast() end
  for _, fn in ipairs(listeners) do fn(what) end
end

function K.MarkDirty(what)
  session.dirty[what] = true
  if InCombat() or session.flushPending then return end
  session.flushPending = true
  local function run() session.flushPending = false; K.Flush() end
  if C_Timer and C_Timer.After then C_Timer.After(0.5, run) else run() end
end

function K.Flush()
  if InCombat() then return end
  local d = session.dirty
  session.dirty = {}
  local before = K.Encode(me)
  if d.bags then K.ScanBags() end
  if d.bank then K.ScanBank() end
  if d.quests then K.ScanQuests() end
  me.level = UnitLevel("player") or me.level
  if d.bags or d.bank or d.quests then K.Changed(K.Encode(me) ~= before and "mine" or "scan") end
end

-- Slash ----------------------------------------------------------------------------------------------------
local function HELP() return {   -- built on use, so it names the command that works
  K.CMD .. " - open the window",
  K.CMD .. " status - your keys and attunements",
  K.CMD .. " group - what your group has for every dungeon",
  K.CMD .. " <dungeon> - details, e.g. " .. K.CMD .. " scholo, " .. K.CMD .. " ubrs, " .. K.CMD .. " dm",
  K.CMD .. " tell <dungeon> - post the group line in party or raid chat",
  K.CMD .. " alts - every character's keys",
  K.CMD .. " tooltip | enter | sync | abandon - toggle tooltip lines, entry line, group sync, abandon warning",
  K.CMD .. " off | on - pause or resume Keyward on this character (keys are still noted quietly)",
} end

function K.DetailLines(inst, rec)
  rec = rec or me
  local lines = { string.format("%s (level %s)", inst.name, inst.level) }
  if #inst.items > 0 then
    local need = inst.need == "one" and "One player's key opens it for the group." or
      (inst.need == "each" and "Every player needs their own." or "Optional.")
    lines[#lines + 1] = string.format("%s opens %s. %s", table.concat(inst.items, " / "), inst.what, need)
  else
    lines[#lines + 1] = "No key or attunement needed."
  end
  if inst.pick then lines[#lines + 1] = "A Rogue with enough Lockpicking can open it too." end
  if inst.bomb then lines[#lines + 1] = "An Engineer's Seaforium Charge can open it too." end
  lines[#lines + 1] = "You: " .. (K.StatusText(rec, inst))
  if inst.chain then
    local steps = K.Steps(inst.chain, rec.faction)
    local s = K.ChainState(rec, inst.chain)
    if not s.done and #steps > 0 then
      local nextStep = steps[math.min(s.current + 1, #steps)][1]
      lines[#lines + 1] = string.format("Chain: %s, step %d of %d: %s%s", K.CHAINS[inst.chain].name, math.min(s.current + 1, #steps), #steps, nextStep, s.inLog and " (in your quest log)" or "")
    end
    if K.CHAINS[inst.chain].check then lines[#lines + 1] = "Check: " .. K.CHAINS[inst.chain].check end
  end
  lines[#lines + 1] = "How to get it: " .. (inst.src or "-")
  local others = K.Holders(inst, true)
  if #others > 0 then lines[#lines + 1] = "Your other characters with it: " .. table.concat(others, ", ") end
  if groupKind() then lines[#lines + 1] = "Group: " .. K.GroupLine(inst) end
  if inst.check then lines[#lines + 1] = "Check: " .. inst.check end
  return lines
end

function K.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    me.paused = true
    if K.Hide then K.Hide() end
    say("paused on this character. " .. K.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    me.paused = nil
    say("on again.")
  elseif cmd == "" and K.IsPaused() then
    say("paused \226\128\147 " .. K.CMD .. " on to resume")
  elseif cmd == "" or cmd == "show" then
    if K.Toggle then K.Toggle() else K.Slash("status") end
  elseif cmd == "status" then
    say("Your keys and attunements:")
    for _, inst in ipairs(K.INSTANCES) do
      if #inst.items > 0 then say(string.format("  %s: %s", inst.short, (K.StatusText(me, inst)))) end
    end
    local other = K.OtherKeys(me)
    if #other > 0 then say("  Other keys on your keyring: " .. table.concat(other, ", ")) end
    if not me.bankSeen then say("  Open your bank once so Keyward can count keys stored there.") end
  elseif cmd == "group" then
    if not groupKind() then say("You are not in a group.") return end
    K.PruneParty(); K.Query(true)
    for _, inst in ipairs(K.INSTANCES) do
      if inst.need ~= "nice" then say("  " .. K.GroupLine(inst)) end
    end
  elseif cmd == "tell" then
    local inst = K.Find(rest)
    if not inst then say("Which dungeon? e.g. " .. K.CMD .. " tell scholo") return end
    local kind = groupKind()
    if not kind then say("You are not in a group.") return end
    local line = K.GroupLine(inst):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
    -- 0.1.6: chat can be locked (encounters, combat in instances); say so instead of raising an error
    local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
    if lock then
      local okL, locked = pcall(lock)
      if okL and locked == true then say("chat is locked right now; try " .. K.CMD .. " tell again in a moment.") return end
    end
    for _, part in ipairs(K.Chunks("[Keyward] " .. line:gsub("|", "||"), 250)) do
      if not pcall(SendChatMessage, part, kind) then say("the game did not send the line.") break end
    end
  elseif cmd == "alts" then
    for _, a in ipairs(K.Alts()) do
      local have = {}
      for _, inst in ipairs(K.INSTANCES) do
        local st = K.Status(a.rec, inst)
        if st == "bags" or st == "bank" then have[#have + 1] = inst.short end
      end
      say(string.format("  %s: %s", a.key, #have > 0 and table.concat(have, ", ") or "no keys yet"))
    end
  elseif cmd == "tooltip" or cmd == "enter" or cmd == "sync" or cmd == "abandon" then
    db.opts[cmd] = not db.opts[cmd]
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  elseif cmd == "help" then
    for _, l in ipairs(HELP()) do say(l) end
  else
    local inst = K.Find(input)
    if inst then
      for _, l in ipairs(K.DetailLines(inst)) do say(l) end
    else
      for _, l in ipairs(HELP()) do say(l) end
    end
  end
end

-- Events --------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
K.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "BAG_UPDATE_DELAYED",
  "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED", "QUEST_LOG_UPDATE", "QUEST_TURNED_IN", "GROUP_ROSTER_UPDATE",
  "CHAT_MSG_ADDON", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP" }) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Keyward" then
      K.Init()
      if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(K.PREFIX) end
      K.RegisterSlash()
      SlashCmdList.KEYWARD = K.Slash
      if hooksecurefunc and SetAbandonQuest then hooksecurefunc("SetAbandonQuest", K.OnAbandon)
      elseif hooksecurefunc and C_QuestLog and C_QuestLog.SetAbandonQuest then hooksecurefunc(C_QuestLog, "SetAbandonQuest", K.OnAbandon) end
      if K.HookTooltip then K.HookTooltip() end
    end
  elseif not me then
    return
  elseif event == "PLAYER_LOGIN" then
    K.MarkDirty("bags"); K.MarkDirty("quests")
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    K.MarkDirty("bags")
    K.CheckEntry()
  elseif event == "BAG_UPDATE_DELAYED" then
    K.MarkDirty("bags")
    if session.bankOpen then K.MarkDirty("bank") end -- bank bags and bank tabs only report through BAG_UPDATE
  elseif event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
    if event == "BANKFRAME_OPENED" then session.bankOpen = true end
    K.MarkDirty("bank")
  elseif event == "BANKFRAME_CLOSED" then
    session.bankOpen = false
  elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_TURNED_IN" then
    K.MarkDirty("quests")
  elseif event == "GROUP_ROSTER_UPDATE" then
    K.PruneParty()
    if groupKind() then K.Query() end
    K.Changed("party")
  elseif event == "CHAT_MSG_ADDON" then
    K.OnAddonMessage(...)
  elseif event == "PLAYER_REGEN_ENABLED" then
    if next(session.dirty) then K.Flush() end
  elseif event == "PLAYER_LEVEL_UP" then
    me.level = ... or me.level
  end
end)
