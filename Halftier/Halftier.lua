-- Halftier: Tier 0.5 (Dungeon Set 2) planner and tracker for WoW: Forever.
-- Knows the 29 steps, reads your quest log for the step you are on, counts materials in bags and
-- bank, adds up the gold you still need, checks keys, reputation and Tier 0 pieces, and shows your
-- party which dungeons help the most people. It never clicks, buys or posts anything for you.

-- The Forever client hides some values from addons during combat ("secret" values): they cannot be
-- compared, joined or used in arithmetic. Events carrying one are skipped instead of raising errors.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local H = _G.Halftier
H.VERSION = "0.1.9"
H.CMD = "/half"   -- the command shown in help; /halftier when another addon already owns /half

-- Is a slash command free (not used by the game or another addon)?
function H.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.HALFTIER then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "HALFTIER" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /halftier always; the short /half only when nothing else uses it
function H.RegisterSlash()
  SLASH_HALFTIER1 = "/halftier"
  if H.SlashFree("/half") then SLASH_HALFTIER2 = "/half"; H.CMD = "/half" else SLASH_HALFTIER2 = nil; H.CMD = "/halftier" end
end
H.PREFIX = "HALFTIER"
H.PROTO = 1
H.SEND_GAP = 5      -- seconds between our party broadcasts
H.STALE = 600       -- party entries older than this are dropped

local db, me        -- db = HalftierDB (account), me = this character's record
local session = { log = {}, ids = {}, bags = {}, dirty = {}, party = {}, lastSend = -1000, greeted = false }
H.session = session

local function now() return GetTime() end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd4a017Halftier:|r " .. msg) end
H.say = say

-- API that moved between client generations ---------------------------------------------------
local function api(ns, name) return (ns and ns[name]) or _G[name] end
H.api = api

local function SendAddon(msg, kind, target)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if f then f(H.PREFIX, msg, kind, target) end
end

local function InCombat() return InCombatLockdown and InCombatLockdown() or false end

-- Text helpers --------------------------------------------------------------------------------
function H.Norm(s)
  if type(s) ~= "string" then return "" end
  s = s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
  s = s:gsub("[^%w%s]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  s = s:gsub("^the ", "")
  return s
end

local function hasWord(text, word)
  -- whole-word, case-insensitive; "Elements" must not match "Elementalist"
  local t, w = " " .. H.Norm(text) .. " ", " " .. H.Norm(word) .. " "
  return t:find(w, 1, true) ~= nil
end
H.hasWord = hasWord

function H.Money(copper)
  copper = math.floor(copper or 0)
  local g = math.floor(copper / 10000)
  local s = math.floor((copper % 10000) / 100)
  if g > 0 then return g .. "g" .. (s > 0 and (" " .. s .. "s") or "") end
  return s .. "s"
end

-- Data resolution -----------------------------------------------------------------------------
function H.Resolve(v, faction, class)
  if type(v) == "table" then return v[faction] or v.Alliance end
  if v == "relic1" then return H.RELIC1[class] end
  if v == "relic2" then return H.RELIC2[class] end
  return v
end

function H.QuestNames(step, faction)
  local q = step.quest
  if type(q) == "string" then return { q } end
  if q[faction] or q.Alliance then return { q[faction] or q.Alliance } end
  return q
end

function H.Step(n) return H.STEPS[n] end

function H.Index(faction)
  local idx = {}
  for _, st in ipairs(H.STEPS) do
    for _, name in ipairs(H.QuestNames(st, faction)) do idx[H.Norm(name)] = st.n end
    -- the other faction's name too: an alliance player never sees "Return to Mokvar", but it costs nothing
    if type(st.quest) == "table" and st.quest.Horde then
      idx[H.Norm(st.quest.Horde)] = st.n; idx[H.Norm(st.quest.Alliance)] = st.n
    end
  end
  return idx
end

function H.StepDungeons(st, class)
  if st.boss then
    local key = (st.boss == 1 and H.BOSS1 or H.BOSS2)[class]
    local b = key and H.BOSSES[key]
    return b and { b.dungeon } or {}, b
  end
  return st.dungeon or {}
end

function H.StepItems(st, faction, class)
  local out = {}
  for _, it in ipairs(st.items or {}) do
    local name = H.Resolve(it.name, faction, class)
    if name then
      out[#out + 1] = { name = name, count = it.count, kind = it.kind, src = H.Resolve(it.src, faction, class) }
    end
  end
  return out
end

function H.FeeAfter(done)
  local g = 0
  for _, st in ipairs(H.STEPS) do if st.n > done and st.gold then g = g + st.gold end end
  return g
end

-- Character record ----------------------------------------------------------------------------
local function charKey()
  local name = UnitName("player") or "?"
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName()) or ""
  -- the same spelling as the normalized realm name (no spaces, no hyphens), whether or not that API answers yet
  realm = realm:gsub("[%s%-]", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end
H.charKey = charKey

local function newChar()
  local _, class = UnitClass("player")
  local faction = UnitFactionGroup and UnitFactionGroup("player") or "Alliance"
  return { class = class, faction = faction, done = 0, bank = {}, t0 = {}, t05 = {}, level = UnitLevel("player") or 0 }
end

-- Paused on this character (/half off): no login line, no tooltip lines, no party sync; progress is still tracked quietly.
function H.IsPaused() return me ~= nil and me.paused == true end

function H.Init()
  HalftierDB = HalftierDB or {}
  db = HalftierDB
  db.chars = db.chars or {}
  db.ids = db.ids or {}            -- [faction][step n] = questID learned in game, shared by that faction's characters
  db.opts = db.opts or { greet = true, tooltip = true, party = true }
  local key = charKey()
  if not db.chars[key] then
    -- 0.1.3 and older could save a hyphenated realm with its hyphen: move that record over
    local old = (UnitName("player") or "?") .. "-" .. ((GetRealmName and GetRealmName()) or ""):gsub("%s", "")
    if old ~= key and db.chars[old] then db.chars[key] = db.chars[old]; db.chars[old] = nil end
  end
  db.chars[key] = db.chars[key] or newChar()
  me = db.chars[key]
  local _, class = UnitClass("player")
  me.class = class or me.class
  me.faction = (UnitFactionGroup and UnitFactionGroup("player")) or me.faction
  me.bank = me.bank or {}; me.t0 = me.t0 or {}; me.t05 = me.t05 or {}
  me.done = me.done or 0
  session.index = H.Index(me.faction)
  H.db, H.me = db, me
  -- quest IDs differ between Horde and Alliance: 0.1.3 and older kept one list, which goes to this faction
  local flat = {}
  for k, v in pairs(db.ids) do if type(k) == "number" then flat[k] = v end end
  if next(flat) then
    for k in pairs(flat) do db.ids[k] = nil end
    local mine = H.Ids()
    for k, v in pairs(flat) do if mine[k] == nil then mine[k] = v end end
  end
end

function H.Ids()
  local f = (me and me.faction) or "Alliance"
  db.ids[f] = db.ids[f] or {}
  return db.ids[f]
end

function H.Me() return me end

-- Progress -------------------------------------------------------------------------------------
-- Progress only moves forward by itself. "/half undo" and "/half reset yes" are the only ways back.
function H.MarkDone(n, why)
  n = math.max(0, math.min(#H.STEPS, math.floor(tonumber(n) or 0)))
  if n > (me.done or 0) then
    me.done = n
    me.updated = time and time() or 0
    H.Changed("progress")
    return true
  end
  return false
end

-- Quest log: which chain quest is in the log (the highest one wins; the chain is sequential).
local function logEntries()
  local out = {}
  local numF = api(C_QuestLog, "GetNumQuestLogEntries")
  local n = numF and numF() or 0
  if type(n) ~= "number" then n = 0 end
  for i = 1, n do
    local title, questID, header, complete
    if C_QuestLog and C_QuestLog.GetInfo then
      local info = C_QuestLog.GetInfo(i)
      if info then
        title, questID, header, complete = info.title, info.questID, info.isHeader, info.isComplete
        if complete == nil and questID and C_QuestLog.IsComplete then complete = C_QuestLog.IsComplete(questID) end
      end
    elseif GetQuestLogTitle then
      local t, _, _, isHeader, _, isComplete, _, id = GetQuestLogTitle(i)
      title, questID, header, complete = t, id, isHeader, isComplete
    end
    if title and not header then out[#out + 1] = { index = i, title = title, id = questID, complete = complete } end
  end
  return out
end

function H.Objectives(entry)
  local list = {}
  if entry.id and C_QuestLog and C_QuestLog.GetQuestObjectives then
    for _, o in ipairs(C_QuestLog.GetQuestObjectives(entry.id) or {}) do
      list[#list + 1] = { text = o.text or "", done = o.finished and true or false }
    end
  elseif GetNumQuestLeaderBoards and GetQuestLogLeaderBoard then
    for j = 1, (GetNumQuestLeaderBoards(entry.index) or 0) do
      local text, _, finished = GetQuestLogLeaderBoard(j, entry.index)
      list[#list + 1] = { text = text or "", done = finished and true or false }
    end
  end
  return list
end

function H.ScanQuestLog()
  local found
  session.log = {}
  for _, e in ipairs(logEntries()) do
    local n = session.index[H.Norm(e.title)]
    if n then
      session.log[n] = e
      if e.id and e.id > 0 then session.ids[e.id] = n; H.Ids()[n] = e.id end
      if not found or n > found then found = n end
    end
  end
  me.active = found
  if found then H.MarkDone(found - 1, "log") end
  return found
end

function H.OnTurnedIn(questID)
  local n = session.ids[questID]
  if not n then for step, id in pairs(H.Ids()) do if id == questID then n = step end end end
  if n then H.MarkDone(n, "turnin") end
  return n
end

function H.CheckCompletedIds()
  local f = api(C_QuestLog, "IsQuestFlaggedCompleted")
  if not f then return end
  for n, id in pairs(H.Ids()) do
    if f(id) then H.MarkDone(n, "flag") end
  end
end

-- Bags, bank and gear --------------------------------------------------------------------------
local function linkName(link) return link and link:match("%[(.-)%]") end

local function bagSlots(bag)
  local f = api(C_Container, "GetContainerNumSlots")
  return f and (f(bag) or 0) or 0
end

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

local function equipLoc(link)
  local f = api(C_Item, "GetItemInfoInstant")
  if not f or not link then return nil end
  local _, _, _, loc = f(link)
  return loc
end

-- Which armor slot a linked item fills (nil when it is not a set slot).
function H.SlotOf(link)
  local loc = equipLoc(link)
  if not loc then return nil end
  for slot, def in pairs(H.SLOTS) do if def.loc[loc] then return slot end end
end

local function notePiece(rec, link, name)
  local set = H.SETS[rec.class or ""]
  if not set or not name then return end
  local slot = H.SlotOf(link)
  if not slot then return end
  if hasWord(name, set.t05) then rec.t05[slot] = true
  elseif hasWord(name, set.t0) then rec.t0[slot] = true end
end

local function scanContainers(bags, counts, rec, seen)
  for _, bag in ipairs(bags) do
    for slot = 1, bagSlots(bag) do
      local link, count = bagItem(bag, slot)
      local name = linkName(link)
      if name then
        counts[name] = (counts[name] or 0) + (count or 1)
        notePiece(rec, link, name)
        if seen then seen[name] = true end
      end
    end
  end
end

-- Bag numbers: the 12.x client lists them in Enum.BagIndex (reagent bag 5, bank tabs 6-11); older clients use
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

function H.BagList()
  local bags = enumLists()
  if bags then return bags end
  local list = { 0, 1, 2, 3, 4 }
  if KEYRING_CONTAINER then list[#list + 1] = KEYRING_CONTAINER end
  return list
end

function H.BankList()
  local _, bank = enumLists()
  if bank then return bank end
  local list = { BANK_CONTAINER or -1 }
  local first = (NUM_BAG_SLOTS or 4) + 1
  for b = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do list[#list + 1] = b end
  return list
end

function H.ScanBags()
  -- pieces seen in bags/gear are rebuilt; pieces only in the bank stay from the last bank visit
  local bankT0, bankT05 = me.bankT0 or {}, me.bankT05 or {}
  me.t0, me.t05 = {}, {}
  for s in pairs(bankT0) do me.t0[s] = true end
  for s in pairs(bankT05) do me.t05[s] = true end
  local counts = {}
  scanContainers(H.BagList(), counts, me)
  for _, slot in ipairs(H.SLOT_ORDER) do
    local link = GetInventoryItemLink and GetInventoryItemLink("player", H.SLOTS[slot].id)
    notePiece(me, link, linkName(link))
  end
  session.bags = counts
  me.bags = counts -- saved so /half alts can show what this character carries
  H.InferFromPieces()
  return counts
end

function H.ScanBank()
  local counts = {}
  local rec = { class = me.class, t0 = {}, t05 = {} }
  scanContainers(H.BankList(), counts, rec)
  me.bank = counts
  me.bankSeen = true
  me.bankT0, me.bankT05 = rec.t0, rec.t05
  for s in pairs(rec.t0) do me.t0[s] = true end
  for s in pairs(rec.t05) do me.t05[s] = true end
  H.InferFromPieces()
  return counts
end

-- Has this character's bank been read at least once? Until then an item missing from the bags is unknown, not absent.
function H.BankSeen(rec)
  rec = rec or me
  return rec.bankSeen == true or next(rec.bank or {}) ~= nil
end

function H.Count(name, rec)
  rec = rec or me
  local bags = ((rec == me) and session.bags or rec.bags or {})[name] or 0
  return bags + ((rec.bank or {})[name] or 0), bags
end

-- Owning every Tier 0.5 piece of a stage means that stage was turned in.
function H.InferFromPieces()
  for _, stage in ipairs(H.STAGES) do
    local all = true
    for _, slot in ipairs(stage.slots) do if not me.t05[slot] then all = false end end
    if all then H.MarkDone(stage.turnIn, "pieces") end
  end
end

-- Reputation ------------------------------------------------------------------------------------
function H.Standing(factionName, factionID)
  -- by ID first: works in any client language and under a collapsed header
  if factionID then
    if C_Reputation and C_Reputation.GetFactionDataByID then
      local ok, d = pcall(C_Reputation.GetFactionDataByID, factionID)
      if ok and type(d) == "table" and d.reaction then return d.reaction end
    elseif GetFactionInfoByID then
      local ok, _, _, standing = pcall(GetFactionInfoByID, factionID)
      if ok and standing then return standing end
    end
  end
  if C_Reputation and C_Reputation.GetNumFactions and C_Reputation.GetFactionDataByIndex then
    for i = 1, C_Reputation.GetNumFactions() or 0 do
      local d = C_Reputation.GetFactionDataByIndex(i)
      if d and d.name == factionName then return d.reaction end
    end
  elseif GetNumFactions and GetFactionInfo then
    for i = 1, GetNumFactions() or 0 do
      local name, _, standing = GetFactionInfo(i)
      if name == factionName then return standing end
    end
  end
  return nil
end

-- Planning ---------------------------------------------------------------------------------------
function H.StageOf(done)
  for _, stage in ipairs(H.STAGES) do if done < stage.turnIn then return stage.n end end
  return 5
end

function H.PiecesDone(done)
  local n = 0
  for _, stage in ipairs(H.STAGES) do if done >= stage.turnIn then n = n + #stage.slots end end
  return n
end

-- Everything still needed from step done+1 to the end, merged by item name.
function H.Remaining(rec, uptoStep)
  rec = rec or me
  local done = rec.done or 0
  local merged, order = {}, {}
  for _, st in ipairs(H.STEPS) do
    if st.n > done and (not uptoStep or st.n <= uptoStep) then
      for _, it in ipairs(H.StepItems(st, rec.faction, rec.class)) do
        local m = merged[it.name]
        if not m then
          m = { name = it.name, need = 0, kind = it.kind, src = it.src, steps = {} }
          merged[it.name] = m; order[#order + 1] = m
        end
        m.need = m.need + it.count
        m.steps[#m.steps + 1] = st.n
      end
    end
  end
  for _, m in ipairs(order) do
    m.have = H.Count(m.name, rec)
    m.missing = math.max(0, m.need - m.have)
  end
  return order, merged
end

function H.GoldNeeded(rec)
  rec = rec or me
  local done = rec.done or 0
  local g = H.FeeAfter(done)
  -- fees already paid by owning the bought item
  if done < 19 and H.Count("Hallowed Brazier", rec) > 0 then g = g - 120 end
  if done < 6 and H.Count("Fel Elemental Rod", rec) > 0 then g = g - 40 end
  return math.max(0, g) * 10000
end

-- Checks that block the next steps. Each { ok = true|false|nil, text = string, step = n }; ok == nil means unknown
-- (reputation not readable yet, or the item may be in a bank Halftier has not seen): never shown as "NO".
function H.Checks(rec)
  rec = rec or me
  local done, out = rec.done or 0, {}
  local function add(ok, text, step)
    if ok == nil then out[#out + 1] = { ok = nil, unknown = true, text = text, step = step }
    else out[#out + 1] = { ok = ok and true or false, text = text, step = step } end
  end
  local bankSeen = H.BankSeen(rec)
  -- found in bags or bank: yes; missing but the bank was never read: unknown; otherwise no
  local function have(found, text, step)
    if found then add(true, text, step)
    elseif not bankSeen then add(nil, text .. " (open your bank once so Halftier can look there too)", step)
    else add(false, text, step) end
  end
  if done < 29 then
    local level = (rec == me) and (UnitLevel("player") or 0) or (rec.level or 0)
    add(level >= H.MIN_LEVEL, "Level " .. H.MIN_LEVEL .. " to start (you are " .. level .. ")", 1)
  end
  for _, stage in ipairs(H.STAGES) do
    if done < stage.turnIn then
      for _, slot in ipairs(stage.slots) do
        have(rec.t0[slot] or rec.t05[slot], "Tier 0 " .. H.SLOTS[slot].label .. " for step " .. stage.turnIn, stage.turnIn)
      end
    end
  end
  if done < 19 then
    local st = (rec == me) and H.Standing("Argent Dawn", 529) or rec.adStanding
    if rec == me then rec.adStanding = st end
    local txt = "Argent Dawn Honored for the Hallowed Brazier (step 19)"
    if st == nil then txt = txt .. ": open your reputation panel so Halftier can see it" end
    if st == nil then add(nil, txt, 19) else add(st >= 6, txt, 19) end
  end
  if done < 13 then have(H.Count("Crescent Key", rec) > 0, "Crescent Key for Dire Maul (or a group member's)", 13) end
  if done < 26 then have(H.Count("Seal of Ascension", rec) > 0, "Seal of Ascension for Upper Blackrock Spire (or a group member's)", 26) end
  if done >= 6 and done < 18 then have(H.Count("Extra-Dimensional Ghost Revealer", rec) > 0, "Extra-Dimensional Ghost Revealer (steps 9 and 18)", 9) end
  if done < 5 then have(H.Count("Goblin Rocket Fuel", rec) > 0, "Goblin Rocket Fuel for the distiller (step 4)", 4) end
  if rec == me and done < 29 then
    local need, have = H.GoldNeeded(me), (GetMoney and GetMoney() or 0)
    add(have >= need, "Gold for the remaining fees: " .. H.Money(need) .. " (you have " .. H.Money(have) .. ")", nil)
  end
  return out
end

-- Dungeons needed by the next few undone steps, for party planning.
function H.UpcomingDungeons(done, class, lookahead)
  lookahead = lookahead or 3
  local out, seen, steps = {}, {}, 0
  for _, st in ipairs(H.STEPS) do
    if st.n > done then
      steps = steps + 1
      if steps > lookahead then break end
      local list, boss = H.StepDungeons(st, class)
      for _, d in ipairs(list) do
        if not seen[d] then
          seen[d] = true
          out[#out + 1] = { dungeon = d, step = st.n, why = boss and (boss.name .. " summon") or st.quest }
        end
      end
    end
  end
  return out
end

-- Party sync -------------------------------------------------------------------------------------
function H.Encode(rec)
  return string.format("P:%d:%d:%d:%s", H.PROTO, rec.done or 0, rec.active or 0, rec.class or "?")
end

function H.Decode(msg)
  if type(msg) ~= "string" then return nil end
  if msg == "Q" then return { query = true } end
  local proto, done, active, class = msg:match("^P:(%d+):(%d+):(%d+):(%u+)$")
  if not proto then return nil end
  done, active = tonumber(done), tonumber(active)
  if done > #H.STEPS or active > #H.STEPS or not H.SETS[class] then return nil end
  return { proto = tonumber(proto), done = done, active = active > 0 and active or nil, class = class }
end

-- A battleground or other instance group without a home group talks on INSTANCE_CHAT: PARTY and RAID only reach
-- the home group, and sending there from an instance group fails with a "not in a party/raid" error.
local function groupKind()
  local home, inst = LE_PARTY_CATEGORY_HOME, LE_PARTY_CATEGORY_INSTANCE
  if inst and IsInGroup and IsInGroup(inst) and not (home and IsInGroup(home)) then return "INSTANCE_CHAT" end
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end

function H.Broadcast(force)
  if not db.opts.party or H.IsPaused() then return false end
  local kind = groupKind()
  if not kind then return false end
  if not force and now() - session.lastSend < H.SEND_GAP then
    if not session.sendPending and C_Timer and C_Timer.After then
      session.sendPending = true
      C_Timer.After(H.SEND_GAP, function() session.sendPending = false; H.Broadcast(true) end)
    end
    return false
  end
  session.lastSend = now()
  SendAddon(H.Encode(me), kind)
  return true
end

-- Group members are kept as "Name-Realm": two players with the same name from different realms stay apart, and a
-- member from another realm is matched with the roster (UnitName gives name and realm separately).
local function myRealm()
  local r = GetNormalizedRealmName and GetNormalizedRealmName()
  if type(r) ~= "string" or r == "" then r = ((GetRealmName and GetRealmName()) or ""):gsub("[%s%-]", "") end
  return r
end
local function fullName(name, realm)
  if type(name) ~= "string" or name == "" or (issecretvalue and (issecretvalue(name) or issecretvalue(realm))) then return nil end
  if name:find("-", 1, true) then return name end
  if type(realm) ~= "string" or realm == "" then realm = myRealm() end
  return name .. "-" .. realm
end
H.FullName = fullName
H.GroupKind = groupKind
local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
-- How a member is shown: without the realm when it is yours.
function H.ShowName(full)
  local n, r = tostring(full):match("^(.-)%-(.+)$")
  if n and r == myRealm() then return n end
  return full
end

-- Ask the group for their progress, at most every 30 seconds (forced: every 5).
function H.Query(force)
  local kind = groupKind()
  if not kind or not db.opts.party or H.IsPaused() then return false end
  local gap = force and H.SEND_GAP or 30
  if session.lastQuery and now() - session.lastQuery < gap then return false end
  session.lastQuery = now()
  SendAddon("Q", kind)
  return true
end

function H.OnAddonMessage(prefix, msg, kind, sender)
  if prefix ~= H.PREFIX or not GROUP_CHANNELS[kind] then return end -- group channels only, never whispers
  local who = fullName(sender)
  if not who or who == fullName(UnitName("player")) then return end
  local d = H.Decode(msg)
  if not d then return end
  if d.query then H.Broadcast(); return end
  session.party[who] = { done = d.done, active = d.active, class = d.class, t = now() }
  H.Changed("party")
end

function H.PruneParty()
  local inGroup = {}
  local kind = groupKind()
  if kind then
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    for i = 1, n do
      local unit = (IsInRaid and IsInRaid()) and ("raid" .. i) or ("party" .. i)
      local key = fullName(UnitName(unit))
      if key then inGroup[key] = true end
    end
  end
  for name, e in pairs(session.party) do
    if not inGroup[name] or now() - e.t > H.STALE then session.party[name] = nil end
  end
end

-- Who needs which dungeon soon (you included). Sorted by how many people it helps.
function H.PartyPlan()
  local byDungeon, list = {}, {}
  local function addPerson(name, done, class)
    for _, u in ipairs(H.UpcomingDungeons(done, class, 3)) do
      local e = byDungeon[u.dungeon]
      if not e then e = { dungeon = u.dungeon, people = {} }; byDungeon[u.dungeon] = e; list[#list + 1] = e end
      e.people[#e.people + 1] = { name = name, step = u.step, why = u.why }
    end
  end
  addPerson(UnitName("player") or "you", me.done or 0, me.class)
  local names = {}
  for name in pairs(session.party) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do local e = session.party[name]; addPerson(H.ShowName(name), e.done, e.class) end
  table.sort(list, function(a, b)
    if #a.people ~= #b.people then return #a.people > #b.people end
    return a.dungeon < b.dungeon
  end)
  return list
end

-- Summaries ---------------------------------------------------------------------------------------
function H.NextStep(rec)
  rec = rec or me
  return H.STEPS[(rec.done or 0) + 1]
end

function H.StatusLine()
  local done = me.done or 0
  if done >= #H.STEPS then
    return "Tier 0.5 complete: all 8 pieces. Well done."
  end
  local st = H.NextStep()
  local name = H.QuestNames(st, me.faction)[1]
  local inLog = session.log[st.n] and " (in your quest log)" or ""
  local parts = { string.format("Stage %d/4, step %d/29: %s%s.", st.stage, st.n, name, inLog) }
  local short = {}
  for _, it in ipairs(H.StepItems(st, me.faction, me.class)) do
    local have = H.Count(it.name)
    if have < it.count then short[#short + 1] = string.format("%s %d/%d", it.name, have, it.count) end
  end
  if #short > 0 then parts[#parts + 1] = "Still need: " .. table.concat(short, ", ") .. "." end
  parts[#parts + 1] = string.format("Pieces: %d/8.", H.PiecesDone(done))
  return table.concat(parts, " ")
end

function H.StepDetail(n, rec)
  rec = rec or me
  local st = H.STEPS[n]
  if not st then return {} end
  local lines = {}
  local names = H.QuestNames(st, rec.faction)
  lines[#lines + 1] = string.format("Step %d (stage %d): %s", st.n, st.stage, names[1])
  local npc = st.npc == "faction" and H.START_NPC[rec.faction or "Alliance"] or st.npc
  lines[#lines + 1] = "Quest giver: " .. npc
  if st.where then lines[#lines + 1] = "Where: " .. st.where end
  lines[#lines + 1] = st.text
  local entry = (rec == me) and session.log[n]
  if entry then
    lines[#lines + 1] = "In your quest log" .. (entry.complete and " (ready to turn in)" or "") .. ":"
    for _, o in ipairs(H.Objectives(entry)) do lines[#lines + 1] = (o.done and "  [x] " or "  [ ] ") .. o.text end
  end
  for _, it in ipairs(H.StepItems(st, rec.faction, rec.class)) do
    local have = H.Count(it.name, rec)
    lines[#lines + 1] = string.format("  %s %d/%d%s", it.name, math.min(have, it.count), it.count, it.src and (" - " .. it.src) or "")
  end
  if st.gold then lines[#lines + 1] = "Fee: " .. st.gold .. " gold" end
  local _, boss = H.StepDungeons(st, rec.class)
  if boss then lines[#lines + 1] = "Your class boss: " .. boss.name .. " (" .. boss.dungeon .. ")" end
  if st.dungeon then lines[#lines + 1] = "Dungeon: " .. table.concat(st.dungeon, " or ") end
  for _, need in ipairs(st.needs or {}) do
    lines[#lines + 1] = string.format("Bring: %s (%s)", need, H.Count(need, rec) > 0 and "you have it" or "not found")
  end
  if st.turnIn then
    local stage = H.STAGES[st.turnIn]
    local labels = {}
    for _, slot in ipairs(stage.slots) do labels[#labels + 1] = H.SLOTS[slot].label end
    lines[#lines + 1] = "Turn in Tier 0 " .. table.concat(labels, ", ") .. " for the Tier 0.5 version (pick your spec variant)."
  end
  if st.check then lines[#lines + 1] = "Check: " .. st.check end
  return lines
end

-- Tooltip: one line on items the rest of your chain still needs.
function H.TooltipLines(itemName, link)
  if not me or not itemName or H.IsPaused() then return {} end
  local lines = {}
  local _, merged = H.Remaining(me)
  local m = merged[itemName]
  if m then
    local steps = {}
    for _, n in ipairs(m.steps) do steps[#steps + 1] = tostring(n) end
    lines[#lines + 1] = string.format("Halftier: %d/%d for step %s", math.min(m.have, m.need), m.need, table.concat(steps, ", "))
  end
  local set = H.SETS[me.class or ""]
  if set and link and hasWord(itemName, set.t0) then
    local slot = H.SlotOf(link)
    for _, stage in ipairs(H.STAGES) do
      for _, s in ipairs(stage.slots) do
        if s == slot and (me.done or 0) < stage.turnIn then
          lines[#lines + 1] = string.format("Halftier: keep it, step %d turns it into Tier 0.5", stage.turnIn)
        end
      end
    end
  end
  return lines
end

-- Alts ---------------------------------------------------------------------------------------------
function H.Alts()
  local list = {}
  for key, rec in pairs(db.chars) do
    list[#list + 1] = { key = key, rec = rec }
  end
  table.sort(list, function(a, b)
    if (a.rec.done or 0) ~= (b.rec.done or 0) then return (a.rec.done or 0) > (b.rec.done or 0) end
    return a.key < b.key
  end)
  return list
end

-- Change notification and scanning ------------------------------------------------------------------
local listeners = {}
function H.OnChange(fn) listeners[#listeners + 1] = fn end
function H.Changed(what)
  if what == "progress" then H.Broadcast() end
  for _, fn in ipairs(listeners) do fn(what) end
end

function H.MarkDirty(what)
  session.dirty[what] = true
  if InCombat() then return end
  if session.flushPending then return end
  session.flushPending = true
  local function run() session.flushPending = false; H.Flush() end
  if C_Timer and C_Timer.After then C_Timer.After(0.3, run) else run() end
end

function H.Flush()
  if InCombat() then return end
  local d = session.dirty
  session.dirty = {}
  if d.quests then H.ScanQuestLog() end
  if d.bags then H.ScanBags() end
  if d.bank and session.bankOpen then H.ScanBank() end   -- a closed bank reads empty
  me.level = UnitLevel("player") or me.level
  if d.quests or d.bags or d.bank then H.Changed("scan") end
end

-- Slash commands ------------------------------------------------------------------------------------
local function HELP() return {   -- built on use, so it names the command that works
  H.CMD .. " - open the window",
  H.CMD .. " status - where you are in the chain",
  H.CMD .. " step <n> - details of a step (1-29)",
  H.CMD .. " list - materials still needed",
  H.CMD .. " check - keys, reputation, Tier 0 pieces and gold",
  H.CMD .. " party - which dungeons help your group the most",
  H.CMD .. " alts - all your characters",
  H.CMD .. " done <n> - mark steps up to n done (if you did them before installing)",
  H.CMD .. " undo - step back one",
  H.CMD .. " reset yes - forget this character's progress",
  H.CMD .. " tooltip | greet | sync - toggle tooltip lines, login line, party sync",
  H.CMD .. " off - pause Halftier on this character (progress is still tracked quietly), " .. H.CMD .. " on - resume",
} end

function H.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    me.paused = true
    if H.Hide then H.Hide() end
    say("paused on this character (no login line, tooltip lines or party sync). " .. H.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    me.paused = nil
    say("on again for this character.")
  elseif cmd == "" and H.IsPaused() then
    say("paused – " .. H.CMD .. " on to resume")
  elseif cmd == "" or cmd == "show" then
    if H.Toggle then H.Toggle() else say(H.StatusLine()) end
  elseif cmd == "status" then
    say(H.StatusLine())
  elseif cmd == "step" then
    local n = tonumber(rest) or ((me.done or 0) + 1)
    if not H.STEPS[n] then say("Steps go from 1 to 29.") return end
    for _, l in ipairs(H.StepDetail(n)) do say(l) end
  elseif cmd == "list" then
    local order = H.Remaining(me)
    if #order == 0 then say("Nothing left to collect.") return end
    say("Still needed for the rest of the chain (have/need):")
    for _, m in ipairs(order) do
      if m.missing > 0 then
        say(string.format("  %s %d/%d (%s, step %d)", m.name, m.have, m.need, m.kind == "ah" and "auction house" or (m.src or m.kind), m.steps[1]))
      end
    end
    say("Gold for fees: " .. H.Money(H.GoldNeeded(me)) .. ".")
  elseif cmd == "check" then
    for _, c in ipairs(H.Checks(me)) do say((c.unknown and "|cffffd200??|r " or c.ok and "|cff40c040OK|r " or "|cffff6060NO|r ") .. c.text) end
  elseif cmd == "party" then
    H.PruneParty()
    local plan = H.PartyPlan()
    if #plan == 0 then say("Nobody in your group needs a dungeon for their next steps.") return end
    local others = 0
    for _ in pairs(session.party) do others = others + 1 end
    say(string.format("Next dungeons for you and %d group member(s) with Halftier:", others))
    for _, e in ipairs(plan) do
      local who = {}
      for _, p in ipairs(e.people) do who[#who + 1] = p.name .. " (step " .. p.step .. ")" end
      say(string.format("  %s: %s", e.dungeon, table.concat(who, ", ")))
    end
    H.Query(true)
  elseif cmd == "alts" then
    for _, a in ipairs(H.Alts()) do
      local r = a.rec
      say(string.format("  %s (%s): step %d/29, %d/8 pieces", a.key, (r.class or "?"):lower(), r.done or 0, H.PiecesDone(r.done or 0)))
    end
  elseif cmd == "done" then
    local n = tonumber(rest)
    if not n or n < 0 or n > #H.STEPS then say("Usage: " .. H.CMD .. " done <0-29>") return end
    if n < (me.done or 0) then say("That would go backwards. Use " .. H.CMD .. " undo or " .. H.CMD .. " reset yes.") return end
    H.MarkDone(n, "manual")
    say(H.StatusLine())
  elseif cmd == "undo" then
    me.done = math.max(0, (me.done or 0) - 1)
    H.Changed("progress")
    say(H.StatusLine())
  elseif cmd == "reset" then
    if rest ~= "yes" then say("This forgets this character's progress. Type " .. H.CMD .. " reset yes") return end
    local paused = me.paused
    db.chars[charKey()] = newChar(); me = db.chars[charKey()]; H.me = me
    me.paused = paused
    H.MarkDirty("quests"); H.MarkDirty("bags")
    H.Changed("progress")
    say("Progress reset.")
  elseif cmd == "tooltip" or cmd == "greet" or cmd == "sync" then
    local key = (cmd == "sync") and "party" or cmd
    db.opts[key] = not db.opts[key]
    say(cmd .. " " .. (db.opts[key] and "on" or "off") .. ".")
  else
    for _, l in ipairs(HELP()) do say(l) end
  end
end

-- Events ---------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
H.eventFrame = f
local EVENTS = {
  "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "QUEST_LOG_UPDATE", "QUEST_ACCEPTED",
  "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "BANKFRAME_OPENED",
  "PLAYERBANKSLOTS_CHANGED", "BANKFRAME_CLOSED", "PLAYER_MONEY", "UPDATE_FACTION", "GROUP_ROSTER_UPDATE",
  "CHAT_MSG_ADDON", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP",
}
for _, e in ipairs(EVENTS) do f:RegisterEvent(e) end

function H.Greet()
  if session.greeted or not db.opts.greet or H.IsPaused() then return end
  session.greeted = true
  local done = me.done or 0
  if done >= #H.STEPS then return end
  if done > 0 or me.active then
    say(H.StatusLine() .. " " .. H.CMD .. " for details.")
  elseif (UnitLevel("player") or 0) >= H.MIN_LEVEL and next(me.t0) then
    say("You have Tier 0 pieces: the Tier 0.5 chain starts with " .. H.START_NPC[me.faction or "Alliance"] .. ". " .. H.CMD .. " for the plan.")
  end
end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Halftier" then
      H.Init()
      if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(H.PREFIX) end
      H.RegisterSlash()
      SlashCmdList.HALFTIER = H.Slash
      if H.HookTooltip then H.HookTooltip() end
    end
  elseif not me then
    return
  elseif event == "PLAYER_LOGIN" or event == "PLAYER_ENTERING_WORLD" then
    H.MarkDirty("quests"); H.MarkDirty("bags")
    H.CheckCompletedIds()
    if event == "PLAYER_ENTERING_WORLD" and select(2, ...) == true then H.reloaded = true end
    if event == "PLAYER_LOGIN" and C_Timer and C_Timer.After then
      -- greet on a real login only, not after every /reload
      C_Timer.After(8, function() H.Flush(); if not H.reloaded then H.Greet() end end)
    end
  elseif event == "QUEST_LOG_UPDATE" or event == "QUEST_ACCEPTED" then
    H.MarkDirty("quests")
  elseif event == "QUEST_TURNED_IN" then
    H.OnTurnedIn(...)
    H.MarkDirty("quests")
  elseif event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED" then
    H.MarkDirty("bags")
    if session.bankOpen then H.MarkDirty("bank") end   -- items moved into bank bags
  elseif event == "BANKFRAME_OPENED" or event == "PLAYERBANKSLOTS_CHANGED" then
    if event == "BANKFRAME_OPENED" then session.bankOpen = true end
    H.MarkDirty("bank")
  elseif event == "BANKFRAME_CLOSED" then
    session.bankOpen = false
  elseif event == "PLAYER_MONEY" or event == "UPDATE_FACTION" or event == "PLAYER_LEVEL_UP" then
    H.Changed("misc")
  elseif event == "GROUP_ROSTER_UPDATE" then
    H.PruneParty()
    if groupKind() then H.Broadcast(); H.Query() end
    H.Changed("party")
  elseif event == "CHAT_MSG_ADDON" then
    H.OnAddonMessage(...)
  elseif event == "PLAYER_REGEN_ENABLED" then
    if next(session.dirty) then H.Flush() end
  end
end)
