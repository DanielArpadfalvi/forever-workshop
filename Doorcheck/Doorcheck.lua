-- Doorcheck: who in the group can enter tonight's raid?
-- Onyxia's Lair needs the Drakefire Amulet in the bags of every player who zones in; every Forever raid needs level 60.
-- Group data travels as hidden addon messages. Chat is written only on /dc post or the Post button.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end
Doorcheck = {}
local D = Doorcheck
D.VERSION = "0.2.5"
D.REPAIR = 30  -- lowest item durability (%) that still counts as fine
D.BAGS = 4     -- free bag slots below this: "bags almost full"
D.PREFIX = "DOORC"
D.AMULET = 16309                 -- Drakefire Amulet
D.ATTUNE_QUESTS = { 6502, 6602 } -- final attunement quests (Alliance, Horde); a fallback, the amulet is the main signal

D.RAIDS = {
  ony    = { key = "ony",    name = "Onyxia's Lair",    short = "Onyxia",       level = 60, amulet = true, size = 40 },
  hyjal  = { key = "hyjal",  name = "Hyjal Summit",     short = "Hyjal",        level = 60, size = 20 },
  barrow = { key = "barrow", name = "The Barrow Deeps", short = "Barrow Deeps", level = 60, size = 10 },
}
D.ORDER = { "ony", "hyjal", "barrow" }

local defaults = { raid = "ony", bankWarn = true, chars = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd8a657Doorcheck|r " .. msg) end
D.print = print_

local function itemCount(id, bank)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id, bank) or 0 end
  if GetItemCount then return GetItemCount(id, bank) or 0 end
  return 0
end

local function questDone(id)
  if C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted then return C_QuestLog.IsQuestFlaggedCompleted(id) end
  if IsQuestFlaggedCompleted then return IsQuestFlaggedCompleted(id) end
  return false
end

-- Early after login UnitFullName can leave the realm out; fill it in so one character keeps one entry.
local function realmOf(r)
  if r and r ~= "" and not (issecretvalue and issecretvalue(r)) then return r end
  return (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName() or ""):gsub("%s", "")
end
function D.MyName()
  local n, r = UnitFullName("player")
  return n, (n or "?") .. "-" .. (realmOf(r) or "")
end

-- Paused on this character (/dc off): no reminders and no replies to the group's checks.
function D.Paused()
  local _, full = D.MyName()
  return D.db ~= nil and type(D.db.paused) == "table" and D.db.paused[full] == true
end

-- My own state: level, where the amulet is ("bags", "bank", "none") and whether I am attuned.
function D.MyState()
  local bags = itemCount(D.AMULET, false)
  local all = itemCount(D.AMULET, true)
  local amulet = bags > 0 and "bags" or (all > 0 and "bank" or "none")
  local attuned = amulet ~= "none"
  if not attuned then
    for _, q in ipairs(D.ATTUNE_QUESTS) do if questDone(q) then attuned = true end end
  end
  return { level = UnitLevel("player") or 0, amulet = amulet, attuned = attuned, dur = D.LowestDurability(), free = D.FreeSlots() }
end

-- Lowest durability of the equipped items, in percent (100 when nothing wears).
function D.LowestDurability()
  local low = 100
  if not GetInventoryItemDurability then return low end
  for slot = 1, 18 do
    local c, m = GetInventoryItemDurability(slot)
    if c and m and m > 0 then low = math.min(low, math.floor(c / m * 100)) end
  end
  return low
end

-- Free slots in the backpack and bags.
function D.FreeSlots()
  local free = 0
  local fn = (C_Container and C_Container.GetContainerNumFreeSlots) or GetContainerNumFreeSlots
  if not fn then return 99 end
  for bag = 0, 4 do
    local n, family = fn(bag)
    if n and (family == nil or family == 0) then free = free + n end
  end
  return free
end

-- Remember this character for the alts view.
function D.SaveMe()
  local _, full = D.MyName()
  local s = D.MyState()
  local _, class = UnitClass and UnitClass("player")
  local short = full:match("^(.-%-)")
  if short and short ~= full then D.db.chars[short] = nil end -- left over from a login without the realm
  D.db.chars[full] = { level = s.level, amulet = s.amulet, attuned = s.attuned, class = class, seen = time() }
  return s
end

local function plain(v) return type(v) == "string" and not (issecretvalue and issecretvalue(v)) and v or nil end

-- Group roster as units.
function D.Units()
  local units = {}
  if IsInRaid() then
    for i = 1, GetNumGroupMembers() do units[#units + 1] = "raid" .. i end
  else
    units[1] = "player"
    for i = 1, GetNumSubgroupMembers() do units[#units + 1] = "party" .. i end
  end
  return units
end

-- The group's own channel: INSTANCE_CHAT in an instance group (dungeon finder, battleground), else RAID or PARTY.
local function channel()
  local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
  if inst and home and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return IsInRaid() and "RAID" or "PARTY"
end
D.Channel = channel
local GROUP_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }

-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
function D.Lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end

-- Hidden addon message: never during chat lockdown, never an error; true when the client took it.
local function sendAddon(msg, kind)
  local f = C_ChatInfo and C_ChatInfo.SendAddonMessage
  if not f or not kind or D.Lockdown() then return false end
  local ok, res = pcall(f, D.PREFIX, msg, kind)
  return ok and (res == nil or res == true or res == 0)
end
D.SendAddon = sendAddon

-- Is this (short) name in my group right now?
function D.InGroup(who)
  if type(who) ~= "string" or who == "" then return false end
  for _, u in ipairs(D.Units()) do
    local n = plain(UnitName(u))
    if n and n == who then return true end
  end
  return false
end

-- Cut to at most max bytes without splitting a UTF-8 character.
function D.Cut(text, max)
  if #text <= max then return text end
  local cut = text:sub(1, max - 3):gsub("[\192-\255][\128-\191]*$", "")
  return cut .. "..."
end

-- Replies collected by the last check: name -> state
D.replies = {}
D.lastCheck = nil

local AMU = { bags = "b", bank = "k", none = "n" }
local UMA = { b = "bags", k = "bank", n = "none" }

function D.Encode(s) return string.format("R:%d:%s:%d:%s:%d:%d", s.level, AMU[s.amulet] or "n", s.attuned and 1 or 0, D.VERSION, s.dur or 100, math.min(s.free or 99, 99)) end
function D.Decode(msg)
  local lvl, a, att, rest = msg:match("^R:(%d+):(%a):(%d):?(.*)$")
  if not lvl then return nil end
  local ver, dur, free = rest:match("^([^:]*):(%d+):(%d+)$")
  if not ver then ver = rest end
  return { level = tonumber(lvl), amulet = UMA[a] or "none", attuned = att == "1", ver = ver, dur = tonumber(dur), free = tonumber(free) }
end

-- Ask the group. My own state goes into the table directly.
function D.Check(raidKey)
  if raidKey and D.RAIDS[raidKey] then D.db.raid = raidKey end
  D.replies = {}
  D.lastCheck = GetTime()
  local me = D.MyName()
  D.replies[me] = D.SaveMe()
  if IsInGroup() and not sendAddon("Q:" .. D.db.raid, channel()) and D.Lockdown() then
    print_("Chat is locked right now (boss fight); the group was not asked. Try again after the fight.")
  end
  if D.Refresh then D.Refresh() end
end

-- Readiness of one group member for a raid: returns status, detail.
-- status: "ready", "bank", "noamulet", "level", "offline", "noaddon", "unknown"

function D.Status(unit, raid)
  local name = plain(UnitName(unit))
  if UnitIsConnected and not UnitIsConnected(unit) then return "offline" end
  local r = name and D.replies[name]
  local level = (r and r.level) or (UnitLevel and UnitLevel(unit)) or 0
  if level > 0 and level < raid.level then return "level", level end
  if not raid.amulet then return "ready", level end
  if not r then return "noaddon", level end
  if r.amulet == "bags" then return "ready", level end
  if r.amulet == "bank" then return "bank", level end
  return "noamulet", level
end

-- Board: one row per member, and counts per status.
function D.Board(raidKey)
  local raid = D.RAIDS[raidKey or D.db.raid] or D.RAIDS.ony
  local rows, counts, groups, notes = {}, {}, {}, {}
  for _, u in ipairs(D.Units()) do
    local name = plain(UnitName(u))   -- a name the game hides inside instances is left out
    if name then
      local st, lvl = D.Status(u, raid)
      local r = D.replies[name]
      local row = { name = name, status = st, level = lvl, dur = r and r.dur, free = r and r.free }
      rows[#rows + 1] = row
      if row.dur and row.dur < D.REPAIR then notes.repair = notes.repair or {}; table.insert(notes.repair, name) end
      if row.free and row.free < D.BAGS then notes.bags = notes.bags or {}; table.insert(notes.bags, name) end
      counts[st] = (counts[st] or 0) + 1
      groups[st] = groups[st] or {}
      table.insert(groups[st], name)
    end
  end
  table.sort(rows, function(a, b)
    if (a.status == "ready") ~= (b.status == "ready") then return b.status == "ready" end
    return a.name < b.name
  end)
  return { raid = raid, rows = rows, counts = counts, groups = groups, notes = notes, total = #rows }
end

local LABEL = {
  bank = "Amulet in the bank", noamulet = "No amulet", level = "Under level 60",
  offline = "Offline", noaddon = "No Doorcheck (amulet unknown)",
}
D.LABEL = LABEL

-- One line for chat.
function D.SummaryLine(raidKey)
  local b = D.Board(raidKey)
  local parts = { string.format("[Doorcheck] %s: %d/%d ready", b.raid.short, b.counts.ready or 0, b.total) }
  for _, st in ipairs({ "bank", "noamulet", "level", "offline", "noaddon" }) do
    local g = b.groups[st]
    if g then
      table.sort(g)
      parts[#parts + 1] = LABEL[st] .. ": " .. table.concat(g, ", ")
    end
  end
  if b.notes.repair then table.sort(b.notes.repair); parts[#parts + 1] = "Needs repair: " .. table.concat(b.notes.repair, ", ") end
  if b.notes.bags then table.sort(b.notes.bags); parts[#parts + 1] = "Bags almost full: " .. table.concat(b.notes.bags, ", ") end
  return table.concat(parts, ". ")
end

function D.Post()
  if not IsInGroup() then print_("You are not in a group."); return end
  if InCombatLockdown() then return end
  if D.Lockdown() then print_("Chat is locked right now (boss fight); nothing was posted."); return end
  local line = D.Cut(D.SummaryLine(), 250)
  if not pcall(SendChatMessage, line, channel()) then print_("The game did not accept the message.") end
end

-- Reminder when the amulet sits in the bank: on opening the bank (once a day) and when a leader checks Onyxia.
local function warnBank(reason)
  local s = D.MyState()
  if s.amulet ~= "bank" then return false end
  local msg = "Your Drakefire Amulet is in the bank. Take it out: Onyxia's Lair only lets you in with it in your bags."
  print_("|cffff7060" .. msg .. "|r")
  if reason == "check" and UIErrorsFrame and UIErrorsFrame.AddMessage then UIErrorsFrame:AddMessage(msg, 1, 0.45, 0.35) end
  return true
end
D.WarnBank = warnBank

local lastReply = 0
-- Addon messages are untrusted: group channels only, bounded, and only from players in my group.
function D.OnAddon(prefix, msg, kind, sender)
  if prefix ~= D.PREFIX or not D.db then return end
  if type(msg) ~= "string" or type(sender) ~= "string" or not GROUP_CHANNELS[kind] then return end
  if issecretvalue and (issecretvalue(msg) or issecretvalue(sender)) then return end
  if #msg > 255 then return end
  local who = Ambiguate(sender, "none")
  if who ~= D.MyName() and not D.InGroup(who) then return end
  local q = msg:match("^Q:?(%a*)$")
  if q and D.Paused() then return end
  if q then
    if q ~= "" and D.RAIDS[q] then D.db.raid = q end
    local me = D.MyName()
    if who ~= me then
      local s = D.SaveMe()
      D.replies[me] = s   -- my own row on my board, also when someone else ran the check
      if GetTime() - lastReply >= 2 then
        lastReply = GetTime()
        sendAddon(D.Encode(s), kind)
      end
      if (q == "" or q == "ony") and D.db.bankWarn then warnBank("check") end
    end
    return
  end
  local r = D.Decode(msg)
  if r then
    D.replies[who] = r
    if D.Refresh then D.Refresh() end
  end
end

function D.AltLines()
  local out = {}
  local names = {}
  for n in pairs(D.db.chars) do names[#names + 1] = n end
  table.sort(names)
  for _, n in ipairs(names) do
    local c = D.db.chars[n]
    local amu = c.amulet == "bags" and "|cff60ff80amulet in bags|r" or c.amulet == "bank" and "|cffffd060amulet in bank|r"
      or (c.attuned and "|cffffd060attuned, no amulet|r" or "|cff808080not attuned|r")
    out[#out + 1] = string.format("%s  %d  %s", Ambiguate(n, "none"), c.level or 0, amu)
  end
  return out
end

local function help()
  local c = D.CMD or "/doorcheck"
  print_(c .. "  window  ·  " .. c .. " check [ony|hyjal|barrow]  ·  " .. c .. " post  ·  " .. c .. " alts  ·  " .. c .. " raid ony  ·  " .. c .. " bankwarn on|off")
  print_(c .. " off | on  pause or resume Doorcheck on this character (no reminders, no replies to group checks)")
end

function D.Slash(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "off" or cmd == "pause" or cmd == "on" or cmd == "resume" then
    local _, full = D.MyName()
    D.db.paused = type(D.db.paused) == "table" and D.db.paused or {}
    D.db.paused[full] = (cmd == "off" or cmd == "pause") or nil
    if D.db.paused[full] then
      if D.Frame and D.Frame() then D.Frame():Hide() end
      print_("paused on this character. " .. (D.CMD or "/doorcheck") .. " on to resume.")
    else print_("on.") end
  elseif cmd == "" and D.Paused() then print_("paused – " .. (D.CMD or "/doorcheck") .. " on to resume")
  elseif cmd == "" or cmd == "show" then if D.Toggle then D.Toggle() end
  elseif cmd == "check" then D.Check(arg ~= "" and arg or nil); print_(D.SummaryLine():gsub("^%[Doorcheck%] ", ""))
  elseif cmd == "post" then D.Post()
  elseif cmd == "status" then print_(D.SummaryLine():gsub("^%[Doorcheck%] ", ""))
  elseif cmd == "alts" then
    D.SaveMe()
    for _, l in ipairs(D.AltLines()) do print_(l) end
  elseif cmd == "raid" then
    if D.RAIDS[arg] then D.db.raid = arg; print_("Raid: " .. D.RAIDS[arg].name); if D.Refresh then D.Refresh() end
    else print_("Raids: ony, hyjal, barrow") end
  elseif cmd == "bankwarn" then
    D.db.bankWarn = arg ~= "off"; print_("Bank reminder " .. (D.db.bankWarn and "on" or "off"))
  else help() end
end

local lastBankDay
function D.OnEvent(_, e, ...)
  if e == "PLAYER_LOGIN" then D.Init()
  elseif e == "CHAT_MSG_ADDON" then D.OnAddon(...)
  elseif e == "BANKFRAME_OPENED" then
    local day = date("%Y-%m-%d")
    if D.db.bankWarn and not D.Paused() and lastBankDay ~= day and IsInGroup() then
      if warnBank("bank") then lastBankDay = day end
    end
  elseif e == "BANKFRAME_CLOSED" or e == "BAG_UPDATE_DELAYED" or e == "PLAYER_LEVEL_UP" then
    if D.db then D.SaveMe() end
    if e ~= "PLAYER_LEVEL_UP" then
      local me = D.MyName()
      if D.replies[me] then D.replies[me] = D.MyState() end
      if D.Refresh then D.Refresh() end
    end
  elseif e == "GROUP_ROSTER_UPDATE" then
    if D.Refresh then D.Refresh() end
  end
end

-- Saved data is untrusted too: a fresh, checked copy, at most MAX_CHARS characters (newest first).
D.MAX_CHARS = 200
function D.Sanitize(db)
  local out = { raid = (type(db.raid) == "string" and D.RAIDS[db.raid]) and db.raid or "ony", bankWarn = db.bankWarn ~= false,
    chars = {}, paused = {} }
  local list = {}
  for k, c in pairs(type(db.chars) == "table" and db.chars or {}) do
    if type(k) == "string" and k ~= "" and type(c) == "table" then
      local lvl = tonumber(c.level)
      list[#list + 1] = { k = k, v = {
        level = (lvl and lvl >= 0 and lvl <= 200) and math.floor(lvl) or 0,
        amulet = AMU[c.amulet] and c.amulet or "none",
        attuned = c.attuned == true,
        class = type(c.class) == "string" and c.class or nil,
        seen = tonumber(c.seen) or 0 } }
    end
  end
  table.sort(list, function(a, b) if a.v.seen ~= b.v.seen then return a.v.seen > b.v.seen end return a.k < b.k end)
  for i = 1, math.min(#list, D.MAX_CHARS) do out.chars[list[i].k] = list[i].v end
  for k, v in pairs(type(db.paused) == "table" and db.paused or {}) do
    if type(k) == "string" and v == true then out.paused[k] = true end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function D.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= D.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "DOORCHECK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function D.Init()
  DoorcheckDB = D.Sanitize(type(DoorcheckDB) == "table" and DoorcheckDB or {})
  D.db = DoorcheckDB
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then pcall(C_ChatInfo.RegisterAddonMessagePrefix, D.PREFIX) end
  D.SaveMe()
  -- /doorcheck always; the short /dc only when nothing else uses it
  SLASH_DOORCHECK1 = "/doorcheck"
  if D.SlashFree("/dc") then SLASH_DOORCHECK2 = "/dc"; D.CMD = "/dc" else SLASH_DOORCHECK2 = nil; D.CMD = "/doorcheck" end
  SlashCmdList.DOORCHECK = D.Slash
end

D.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_ADDON", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "BAG_UPDATE_DELAYED", "PLAYER_LEVEL_UP", "GROUP_ROSTER_UPDATE" }) do
  D.frame:RegisterEvent(e)
end
D.frame:SetScript("OnEvent", D.OnEvent)
