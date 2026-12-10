-- Ankhwise: a shaman's Reincarnation and totem-kit keeper.
-- * Reincarnation: is it ready, and when will it be? The cooldown is remembered across logouts.
-- * Ankhs: how many you carry against the stock you want; at a vendor that sells them, one button tops you up.
-- * Totem tools: Earth, Fire, Water and Air Totem must be in your bags to drop that element's totems. Ankhwise
--   knows which elements you use (from your spellbook), says when one is missing or sitting in the bank, and warns
--   once when one leaves your bags.
-- * Group: shamans with Ankhwise share their Reincarnation state by addon message, so anyone in the group (the raid
--   leader too, any class) can see who can self-res after a wipe.
-- Everything is read out of combat; nothing is cast or used for you.
Ankhwise = {}
local A = Ankhwise
A.VERSION = "0.1.1"
A.PREFIX = "Ankhwise"
A.ANKH = 17030
A.REINC = 20608
A.REINC_IDS = { [20608] = true, [21169] = true }   -- the spell, and the self-resurrection it casts
A.REINC_LEVEL = 30
A.REINC_CD = 3600                                    -- one hour; Improved Reincarnation shortens it (learned from the client)
A.ELEMENTS = { "earth", "fire", "water", "air" }
A.TOOLS = {
  earth = { id = 5175, name = "Earth Totem", quest = "Call of Earth", level = 4, color = "c08040",
    spells = { 8071, 2484, 5730, 8075, 8143 } },
  fire = { id = 5176, name = "Fire Totem", quest = "Call of Fire", level = 10, color = "ff6030",
    spells = { 3599, 1535, 8181, 8190, 8227 } },
  water = { id = 5177, name = "Water Totem", quest = "Call of Water", level = 20, color = "40a0ff",
    spells = { 5394, 8166, 5675, 8184, 8170, 16190 } },
  air = { id = 5178, name = "Air Totem", quest = "Call of Air", level = 30, color = "c0e0ff",
    spells = { 8177, 10595, 8512, 6495, 15107, 8835, 25908 } },
}
A.SHARE_GAP = 2        -- seconds between two status messages
A.ANSWER_GAP = 10      -- answer a group question at most this often
A.PEER_TTL = 4 * 3600  -- forget a shaman's status after this long

local DEFAULTS = { auto = true, warn = true, vendor = true, share = true, sound = false, tools = true, ankhs = 3 }
local unpack = unpack or table.unpack

local peers = {}       -- short name -> { ready, left, at, ankhs, kit, known }
A.peers = peers
local queue = {}       -- chat notes waiting for the end of combat
local lastShare, lastPayload, lastAnswer = -100, nil, -100

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff40c0a0Ankhwise|r " .. msg) end
A.say = say

-- Values the 12.x client hides ("secret") count as unknown; a failing call counts as unknown too.
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) and true or false end
A.secret = secret
local function clean(okk, ...)
  if not okk then return nil end
  local n = select("#", ...)
  local out = {}
  for i = 1, n do
    local v = select(i, ...)
    if secret(v) then v = nil end
    out[i] = v
  end
  return unpack(out, 1, n)
end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return clean(pcall(f, ...))
end
A.call = call
local function api(ns, name) return (type(ns) == "table" and ns[name]) or _G[name] end
local function num(v) if type(v) == "number" and not secret(v) then return v end end
local function inCombat() return InCombatLockdown and InCombatLockdown() and true or false end
A.InCombat = inCombat

local function shortName(name)
  if type(name) ~= "string" or secret(name) or name == "" then return nil end
  if Ambiguate then
    local s = call(Ambiguate, name, "none")
    if type(s) == "string" then return s end
  end
  return (name:gsub("%-.*$", ""))
end
A.shortName = shortName

-- Paused on this character (/ankh off): nothing opens, prints, plays or is sent on its own.
function A.IsPaused() return AnkhwiseCharDB ~= nil and AnkhwiseCharDB.paused == true end

-- Spellbook and bags ---------------------------------------------------------------------------------------------------
-- true / false, or nil when the client cannot say.
function A.Known(id)
  local f = IsPlayerSpell or api(C_SpellBook, "IsSpellKnown") or IsSpellKnown
  local r = call(f, id)
  if r == nil then return nil end
  return r and true or false
end

function A.Level() return num(call(UnitLevel, "player")) or 1 end

-- Does this character use the element? Any known totem of it says yes; when the spellbook cannot be read, the
-- level of the element's class quest decides.
function A.ElementInUse(key)
  local t = A.TOOLS[key]
  local unknown = false
  for _, id in ipairs(t.spells) do
    local k = A.Known(id)
    if k then return true end
    if k == nil then unknown = true end
  end
  if unknown then return A.Level() >= t.level end
  return false
end

function A.ReincKnown()
  local k = A.Known(A.REINC)
  if k == nil then return A.Level() >= A.REINC_LEVEL end
  return k
end

-- Items in the bags (bank = true adds the bank), or nil when the client gives no answer.
function A.Count(id, bank)
  local f = api(C_Item, "GetItemCount")
  local n = call(f, id, bank and true or false)
  return num(n)
end

-- Reincarnation cooldown ------------------------------------------------------------------------------------------------
local function cooldown(id)
  local f = api(C_Spell, "GetSpellCooldown")
  if not f then return nil end
  local okk, a, b = pcall(f, id)
  if not okk then return nil end
  if type(a) == "table" then
    local okt, s, d = pcall(function() return a.startTime, a.duration end)
    if not okt then return nil end
    return num(s), num(d)
  end
  return num(a), num(b)
end
A.Cooldown = cooldown

-- Read the real cooldown out of combat and remember it on wall-clock time, so it survives a logout.
function A.Sync()
  if inCombat() or not A.char then return false end
  local start, dur = cooldown(A.REINC)
  if not start or not dur then return false end
  if dur > 2 and start > 0 then
    local left = start + dur - GetTime()
    if left > 0 then
      A.char.reincReady = time() + math.floor(left + 0.5)
      if dur >= 60 then A.char.reincCd = dur end
      return true
    end
  end
  if dur == 0 then A.char.reincReady = nil end
  return true
end

-- Seconds until Reincarnation is ready (0 = ready), or nil when it is not learned.
function A.ReincLeft()
  if not A.ReincKnown() then return nil end
  local r = A.char and A.char.reincReady
  if r and r > time() then return r - time() end
  return 0
end

function A.Mins(s)
  s = math.max(0, s or 0)
  local m = math.ceil(s / 60)
  if m >= 60 then return string.format("%d h %d min", math.floor(m / 60), m % 60) end
  return m .. " min"
end

function A.OnCast(unit, _, spellId)
  if secret(unit) or secret(spellId) or unit ~= "player" or not A.REINC_IDS[spellId] then return false end
  if not A.char then return false end
  A.char.reincReady = time() + (A.char.reincCd or A.REINC_CD)
  A.readyNoted = false
  if C_Timer and C_Timer.After then C_Timer.After(1, function() A.Sync(); A.Share(true) end) end
  A.Share(true)
  return true
end

-- Called every few seconds: one line when Reincarnation comes off cooldown (never at login, never in combat).
function A.Tick()
  if not A.char then return end
  local r = A.char.reincReady
  if r and time() >= r then
    A.char.reincReady = nil
    if A.shaman and A.db.warn and not A.IsPaused() then A.Note("Reincarnation is ready again.") end
    A.Share(true)
  end
  if A.Refresh then A.Refresh() end
end

-- Kit check --------------------------------------------------------------------------------------------------------------
function A.Kit()
  local kit = { tools = {}, problems = {}, want = A.db.ankhs }
  if A.db.tools then
    for _, key in ipairs(A.ELEMENTS) do
      local t = A.TOOLS[key]
      local row = { key = key, name = t.name, needed = A.ElementInUse(key), have = A.Count(t.id) }
      local all = A.Count(t.id, true)
      row.bank = row.have ~= nil and all ~= nil and all > row.have
      kit.tools[#kit.tools + 1] = row
      if row.needed and row.have == 0 then
        kit.problems[#kit.problems + 1] = t.name .. " missing" .. (row.bank and " (it is in your bank)" or "")
      end
    end
  end
  kit.reinc = A.ReincKnown()
  kit.ankhs = A.Count(A.ANKH)
  kit.left = A.ReincLeft()
  if kit.reinc and kit.ankhs then
    if kit.ankhs == 0 then kit.problems[#kit.problems + 1] = "No Ankh: Reincarnation cannot be used"
    elseif kit.ankhs < kit.want then
      kit.problems[#kit.problems + 1] = string.format("Only %d Ankh%s (you want %d)", kit.ankhs, kit.ankhs == 1 and "" or "s", kit.want)
    end
  end
  kit.ok = #kit.problems == 0
  kit.sig = table.concat(kit.problems, "|")
  return kit
end

local function c(hex, s) return "|cff" .. hex .. s .. "|r" end
A.color = c

function A.ReincText(kit)
  if not kit.reinc then return "Reincarnation: " .. c("909090", "not learned yet (shaman trainer, level " .. A.REINC_LEVEL .. ")") end
  local ankh = kit.ankhs and string.format("   Ankhs: %s / %d", kit.ankhs == 0 and c("ff5050", "0") or tostring(kit.ankhs), kit.want) or ""
  if (kit.left or 0) > 0 then return "Reincarnation: " .. c("ffd060", "in " .. A.Mins(kit.left)) .. ankh end
  return "Reincarnation: " .. c("60ff60", "ready") .. ankh
end

function A.ToolText(row)
  local t = A.TOOLS[row.key]
  local label = c(t.color, t.name)
  if not row.needed then return label .. ": " .. c("909090", string.format("not needed yet (%s, level %d)", t.quest, t.level)) end
  if row.have == nil then return label .. ": " .. c("909090", "unknown") end
  if row.have > 0 then return label .. ": " .. c("60ff60", "in your bags") end
  if row.bank then return label .. ": " .. c("ffd060", "in your bank, not in your bags") end
  return label .. ": " .. c("ff5050", "missing") .. c("909090", string.format(" (from %s, or ask your shaman trainer)", t.quest))
end

-- The card's text, top to bottom.
function A.CardText(kit)
  kit = kit or A.Kit()
  local lines = {}
  if A.shaman then
    lines[#lines + 1] = A.ReincText(kit)
    if A.db.tools then
      lines[#lines + 1] = " "
      for _, row in ipairs(kit.tools) do lines[#lines + 1] = A.ToolText(row) end
    end
  else
    lines[#lines + 1] = c("909090", "Not a shaman: only the group list is shown.")
  end
  local group = A.GroupLines()
  if #group > 0 then
    lines[#lines + 1] = " "
    lines[#lines + 1] = c("ffd100", "Shamans in your group")
    for _, l in ipairs(group) do lines[#lines + 1] = l end
  end
  return table.concat(lines, "\n")
end

-- Bags: one line when a needed totem tool leaves them ------------------------------------------------------------------
function A.CheckBags(silent)
  if not A.shaman or not A.char then return 0 end
  A.char.had = A.char.had or {}
  local n = 0
  for _, key in ipairs(A.ELEMENTS) do
    local t = A.TOOLS[key]
    local have = A.Count(t.id)
    if have ~= nil then
      local had = A.char.had[key]
      if had and have == 0 and not silent and A.db.tools and A.db.warn and not A.IsPaused() and A.ElementInUse(key) then
        local all = A.Count(t.id, true)
        A.Note(string.format("Your %s left your bags: %s totems cannot be dropped without it%s.",
          t.name, t.name:match("^(%a+)"), (all and all > 0) and " (it is in your bank now)" or ""))
        n = n + 1
      end
      A.char.had[key] = have > 0 or nil
    end
  end
  local ankhs = A.Count(A.ANKH)
  if ankhs ~= A.lastAnkhs then
    A.lastAnkhs = ankhs
    if not silent then A.Share() end
  end
  if A.Refresh then A.Refresh() end
  return n
end

function A.Note(msg)
  queue[#queue + 1] = msg
  return A.Flush()
end

function A.Flush()
  if A.IsPaused() then queue = {}; return 0 end
  if #queue == 0 or inCombat() then return 0 end
  local n = #queue
  for _, m in ipairs(queue) do say(m) end
  queue = {}
  return n
end

-- Group sharing ----------------------------------------------------------------------------------------------------------
-- INSTANCE_CHAT in an instance-only group (battleground, dungeon finder), else RAID or PARTY.
local function channel()
  local kind
  if call(IsInRaid) then kind = "RAID" elseif call(IsInGroup) then kind = "PARTY" else return nil end
  local i = call(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2)
  local h = call(IsInGroup, LE_PARTY_CATEGORY_HOME or 1)
  if i == true and h == false then return "INSTANCE_CHAT" end
  return kind
end
A.Channel = channel
A.GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
function A.Lockdown()
  local f = api(C_ChatInfo, "InChatMessagingLockdown")
  if type(f) ~= "function" then return false end
  local okk, v = pcall(f)
  return okk and v == true
end

-- S:1:<ready 0|1>:<seconds left>:<ankhs or ->:<kit ok 0|1>:<reincarnation known 0|1>
function A.Payload(kit)
  kit = kit or A.Kit()
  local left = math.floor(kit.left or 0)
  return string.format("S:1:%d:%d:%s:%d:%d", left > 0 and 0 or 1, left, kit.ankhs and tostring(kit.ankhs) or "-",
    kit.ok and 1 or 0, kit.reinc and 1 or 0)
end

function A.Decode(msg)
  if type(msg) ~= "string" or secret(msg) then return nil end
  local ready, left, ankhs, kit, known = msg:match("^S:1:([01]):(%d+):([%d%-]+):([01]):([01])")
  if not ready then return nil end
  left = math.min(tonumber(left) or 0, 7200)
  return { ready = ready == "1" and left == 0, left = left, ankhs = tonumber(ankhs), kit = kit == "1", known = known == "1" }
end

local function send(msg, ch)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f or not ch then return false end
  return pcall(f, A.PREFIX, msg, ch) and true or false
end

-- Send my status when it changed (or force). Shamans only, in a group, not paused, sharing on.
function A.Share(force)
  if not A.shaman or not A.db or not A.db.share or A.IsPaused() then return false end
  local ch = channel()
  if not ch then return false end
  local kit = A.Kit()
  local payload = A.Payload(kit)
  -- the seconds-left field alone changing is not news; a new state or a cast is
  local key = payload:gsub("^(S:1:%d):%d+", "%1")
  if not force and key == lastPayload then return false end
  if GetTime() - lastShare < A.SHARE_GAP and not force then return false end
  lastShare, lastPayload = GetTime(), key
  return send(payload, ch)
end

function A.Ask()
  local ch = channel()
  if not ch then return false end
  return send("Q", ch)
end

function A.OnAddonMessage(prefix, msg, ch, sender)
  if secret(prefix) or prefix ~= A.PREFIX or type(msg) ~= "string" or secret(msg) then return end
  if secret(ch) or not A.GROUP_CHANNELS[ch] then return end   -- no whispers: only the group's own channel
  local from = shortName(sender)
  if not from then return end
  local me = shortName(call(UnitName, "player"))
  if from == me then return end
  local members = A.Roster()
  if not members or not members[from] then return end      -- current group members only
  if msg == "Q" then
    if A.shaman and not A.IsPaused() and A.db.share and GetTime() - lastAnswer >= A.ANSWER_GAP then
      lastAnswer = GetTime()
      send(A.Payload(), channel())
    end
    return
  end
  local s = A.Decode(msg)
  if not s then return end
  s.at = time()
  peers[from] = s
  if A.Refresh then A.Refresh() end
end

-- Names in the group now, or nil when they cannot be read (then nobody is dropped).
function A.Roster()
  local set, units = {}, {}
  if call(IsInRaid) then
    for i = 1, num(call(GetNumGroupMembers)) or 0 do units[#units + 1] = "raid" .. i end
  else
    for i = 1, 4 do units[#units + 1] = "party" .. i end
  end
  for _, u in ipairs(units) do
    if call(UnitExists, u) then
      local okk, name = pcall(UnitName, u)
      if not okk or secret(name) then return nil end
      name = shortName(name)
      if name then set[name] = true end
    end
  end
  return set
end

function A.Prune()
  local set = A.Roster()
  local now = time()
  for name, p in pairs(peers) do
    if (set and not set[name]) or now - (p.at or 0) > A.PEER_TTL then peers[name] = nil end
  end
end

-- Peers (and me, when I am a shaman), soonest-ready first.
function A.Peers()
  local out, now = {}, time()
  for name, p in pairs(peers) do
    local left = math.max(0, (p.left or 0) - (now - (p.at or now)))
    out[#out + 1] = { name = name, known = p.known, left = left, ankhs = p.ankhs, kit = p.kit }
  end
  if A.shaman and #out > 0 then
    local kit = A.Kit()
    out[#out + 1] = { name = shortName(call(UnitName, "player")) or "you", known = kit.reinc, left = kit.left or 0,
      ankhs = kit.ankhs, kit = kit.ok, me = true }
  end
  local function rank(e)
    if not e.known then return 3 end
    if e.ankhs == 0 then return 2 end
    return e.left > 0 and 1 or 0
  end
  table.sort(out, function(a, b)
    if rank(a) ~= rank(b) then return rank(a) < rank(b) end
    if a.left ~= b.left then return a.left < b.left end
    return a.name < b.name
  end)
  return out
end

function A.PeerText(e, plain)
  local col = function(hex, s) return plain and s or c(hex, s) end
  local state
  if not e.known then state = col("909090", "no Reincarnation yet")
  elseif e.ankhs == 0 then state = col("ff5050", "no Ankh")
  elseif e.left > 0 then state = col("ffd060", "in " .. A.Mins(e.left))
  else state = col("60ff60", "ready") end
  local extra = {}
  if e.known and e.ankhs and e.ankhs > 0 then extra[#extra + 1] = e.ankhs .. " Ankh" .. (e.ankhs == 1 and "" or "s") end
  if e.kit == false and not plain then extra[#extra + 1] = c("ff9040", "kit incomplete") end
  return string.format("%s: %s%s", e.name, state, #extra > 0 and (" (" .. table.concat(extra, ", ") .. ")") or "")
end

function A.GroupLines()
  local out = {}
  for _, e in ipairs(A.Peers()) do out[#out + 1] = A.PeerText(e) end
  return out
end

-- One plain line for party or raid chat (names stay inside the group).
function A.Summary()
  local list = A.Peers()
  if #list == 0 and A.shaman then
    local kit = A.Kit()
    list = { { name = shortName(call(UnitName, "player")) or "me", known = kit.reinc, left = kit.left or 0, ankhs = kit.ankhs } }
  end
  if #list == 0 then return nil end
  local parts = {}
  for _, e in ipairs(list) do parts[#parts + 1] = A.PeerText(e, true) end
  return "Reincarnation: " .. table.concat(parts, "; ")
end

function A.Tell()
  local line = A.Summary()
  if not line then say("No shaman status to tell yet: /ankh ask first."); return false end
  local ch = channel()
  if not ch then say(line); return false end
  if A.Lockdown() then say("chat is locked right now (boss fight); try again after it."); return false end
  local f = api(C_ChatInfo, "SendChatMessage")
  if not f then return false end
  return pcall(f, line, ch) and true or false
end

-- Merchant ---------------------------------------------------------------------------------------------------------------
-- Index of the Ankh in the open merchant's list, or nil.
function A.MerchantAnkh()
  local count = num(call(GetMerchantNumItems or api(C_MerchantFrame, "GetNumItems"))) or 0
  for i = 1, math.min(count, 200) do
    local id = num(call(GetMerchantItemID, i))
    if not id then
      local link = call(GetMerchantItemLink, i)
      id = type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
    end
    if id == A.ANKH then return i end
  end
  return nil
end

-- How many Ankhs to buy to reach the wanted stock here, or 0.
function A.ToBuy()
  if not A.shaman or not A.merchantIndex or not A.ReincKnown() then return 0 end
  local have = A.Count(A.ANKH)
  if not have then return 0 end
  return math.max(0, A.db.ankhs - have)
end

-- Only ever called from the card's button (a click). The Ankh's place in the list is looked up again at the click
-- (a merchant filter change moves items), and one click buys at most one stack.
function A.BuyAnkhs()
  if not A.merchantIndex then return 0 end
  A.merchantIndex = A.MerchantAnkh()
  local n = A.ToBuy()
  if n <= 0 or inCombat() then return 0 end
  local stack = num(call(GetMerchantItemMaxStack, A.merchantIndex))
  if stack and stack >= 1 then n = math.min(n, stack) end
  local f = BuyMerchantItem
  if type(f) ~= "function" then return 0 end
  if not pcall(f, A.merchantIndex, n) then return 0 end
  return n
end

function A.OnMerchant(open)
  if not open then
    A.merchantIndex = nil
    if A.HideCard and A.cardReason == "merchant" then A.HideCard() end
    return false
  end
  A.merchantIndex = A.shaman and A.MerchantAnkh() or nil
  if not A.merchantIndex or A.IsPaused() or not A.db.vendor or inCombat() then return false end
  if A.ToBuy() <= 0 then return false end
  if A.ShowCard then A.ShowCard("merchant") end
  return true
end

-- Auto-open --------------------------------------------------------------------------------------------------------------
-- Before a dungeon or a ready check: the card opens only when something is wrong, never in combat, and not again for
-- the same problems once you closed it.
function A.MaybeOpen(reason)
  if not A.shaman or A.IsPaused() or not A.db.auto then return false end
  if inCombat() then A.pending = reason; return false end
  local kit = A.Kit()
  if kit.ok then return false end
  if A.char.closedSig == kit.sig then return false end
  if A.ShowCard then A.ShowCard(reason, kit) end
  if A.db.sound and PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.RAID_WARNING or 8959, "Master") end
  return true
end

function A.OnClosedByUser(sig)
  if A.char and sig then A.char.closedSig = sig end
end

-- Slash commands ---------------------------------------------------------------------------------------------------------
local function help()
  say("v" .. A.VERSION .. "  /ankh  the card (Reincarnation, Ankhs, totem tools, group)  ·  /ankh group  who can self-res, in chat")
  say("/ankh ask  ask the group's shamans  ·  /ankh tell  post the list to party/raid  ·  /ankh ankhs <0-20>  stock you want")
  say("/ankh auto on|off  open before dungeons and ready checks  ·  /ankh vendor on|off  the Ankh button at vendors")
  say("/ankh warn on|off  notes (totem left your bags, Reincarnation ready)  ·  /ankh tools on|off  ·  /ankh share on|off  ·  /ankh sound on|off")
  say("/ankh off|on  pause or resume on this character  ·  /ankh reset  window position")
end
A.Help = help

local TOGGLES = { auto = "auto", vendor = "vendor", warn = "warn", tools = "tools", share = "share", sound = "sound" }

function A.Slash(msg)
  local cmd, arg = (((msg or ""):match("^%s*(.-)%s*$")):lower()):match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then
    A.char.paused = true; queue = {}
    if A.HideCard then A.HideCard() end
    say("paused on this character; /ankh on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    A.char.paused = nil
    A.CheckBags(true)
    say("on again.")
    A.Share(true)
  elseif cmd == "" and A.IsPaused() then say("paused – /ankh on to resume")
  elseif cmd == "" or cmd == "show" then
    if A.ToggleCard then A.ToggleCard() else say(A.CardText()) end
  elseif cmd == "group" then
    A.Prune()
    local lines = A.GroupLines()
    if #lines == 0 then say("No shaman status from your group yet (they need Ankhwise; /ankh ask)."); return end
    for _, l in ipairs(lines) do say(l) end
  elseif cmd == "ask" then
    if A.Ask() then say("asked the group's shamans.") else say("not in a group.") end
  elseif cmd == "tell" then A.Tell()
  elseif cmd == "ankhs" then
    local n = tonumber(arg)
    if n and n >= 0 and n <= 20 and n == math.floor(n) then
      A.db.ankhs = n; say("Ankh stock you want: " .. n .. ".")
      if A.Refresh then A.Refresh() end
    else say("Ankhs you want to carry: a whole number from 0 to 20, e.g. /ankh ankhs 3 (now " .. A.db.ankhs .. ").") end
  elseif TOGGLES[cmd] then
    local key = TOGGLES[cmd]
    if arg == "on" then A.db[key] = true elseif arg == "off" then A.db[key] = false else A.db[key] = not A.db[key] end
    say(cmd .. " " .. (A.db[key] and "on" or "off") .. ".")
    if key == "auto" and A.db.auto then A.char.closedSig = nil end
    if A.Refresh then A.Refresh() end
  elseif cmd == "reset" then
    A.db.pos = nil
    if A.ApplyPosition then A.ApplyPosition() end
    say("window moved back to its starting place.")
  else help() end
end

-- Events -----------------------------------------------------------------------------------------------------------------
-- Is a slash command free (not used by the game or another addon)?
function A.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= A.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "ANKHWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Saved data is checked on load into fresh tables: wrong types and out-of-range values go back to the defaults.
function A.Sanitize(db, cdb)
  db = type(db) == "table" and db or {}
  cdb = type(cdb) == "table" and cdb or {}
  local d = {}
  for k, v in pairs(DEFAULTS) do
    if type(db[k]) == type(v) then d[k] = db[k] else d[k] = v end
  end
  if d.ankhs ~= d.ankhs or d.ankhs < 0 or d.ankhs > 20 or d.ankhs ~= math.floor(d.ankhs) then d.ankhs = DEFAULTS.ankhs end
  local p = db.pos
  if type(p) == "table" and type(p[1]) == "string" and #p[1] <= 20 and (p[2] == nil or type(p[2]) == "number") and (p[3] == nil or type(p[3]) == "number") then
    d.pos = { p[1], p[2], p[3] }
  end
  local c = {}
  if cdb.paused == true then c.paused = true end
  local function n(v) return type(v) == "number" and v == v and v > 0 and v < 1e10 end
  if n(cdb.reincReady) then c.reincReady = cdb.reincReady end
  if n(cdb.reincCd) and cdb.reincCd >= 60 and cdb.reincCd <= 7200 then c.reincCd = cdb.reincCd end
  if type(cdb.closedSig) == "string" and #cdb.closedSig <= 500 then c.closedSig = cdb.closedSig end
  if type(cdb.had) == "table" then
    c.had = {}
    for _, key in ipairs(A.ELEMENTS) do if cdb.had[key] == true then c.had[key] = true end end
  end
  return d, c
end

function A.Init()
  AnkhwiseDB, AnkhwiseCharDB = A.Sanitize(AnkhwiseDB, AnkhwiseCharDB)
  A.db, A.char = AnkhwiseDB, AnkhwiseCharDB
  local _, class = call(UnitClass, "player")
  A.shaman = class == "SHAMAN"
  -- a cooldown that ran out while logged out is simply over: no note at login
  if A.char.reincReady and A.char.reincReady <= time() then A.char.reincReady = nil end
  local reg = api(C_ChatInfo, "RegisterAddonMessagePrefix")
  if reg then pcall(reg, A.PREFIX) end
  -- /ankhwise always; the short /ankh only when nothing else uses it.
  SLASH_ANKHWISE1 = "/ankhwise"
  if A.SlashFree("/ankh") then SLASH_ANKHWISE2 = "/ankh" end
  SlashCmdList.ANKHWISE = A.Slash
  if not A.ticker and C_Timer and C_Timer.NewTicker then A.ticker = C_Timer.NewTicker(5, A.Tick) end
  A.ready = true
end

local function onEvent(_, e, a1, a2, a3, a4)
  if e == "PLAYER_LOGIN" then
    A.Init()
    return
  end
  if not A.ready then return end
  if e == "PLAYER_ENTERING_WORLD" then
    A.Sync()
    A.CheckBags(true)
    local okk, inside, kind = pcall(IsInInstance)
    if okk and not secret(inside) and not secret(kind) and inside and (kind == "party" or kind == "raid") then
      A.MaybeOpen("instance")
    end
  elseif e == "UNIT_SPELLCAST_SUCCEEDED" then A.OnCast(a1, a2, a3)
  elseif e == "BAG_UPDATE_DELAYED" then
    if not inCombat() then A.CheckBags() end
  elseif e == "PLAYER_REGEN_ENABLED" then
    A.Flush()
    A.Sync()
    A.CheckBags()
    if A.pending then local r = A.pending; A.pending = nil; A.MaybeOpen(r) end
  elseif e == "READY_CHECK" then A.MaybeOpen("readycheck")
  elseif e == "MERCHANT_SHOW" then A.OnMerchant(true)
  elseif e == "MERCHANT_CLOSED" then A.OnMerchant(false)
  elseif e == "GROUP_ROSTER_UPDATE" then
    A.Prune()
    if channel() then A.Share() else lastPayload = nil end
    if A.Refresh then A.Refresh() end
  elseif e == "CHAT_MSG_ADDON" then A.OnAddonMessage(a1, a2, a3, a4)
  end
end
A.OnEvent = onEvent

A.frame = CreateFrame("Frame")
for _, ev in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "UNIT_SPELLCAST_SUCCEEDED", "BAG_UPDATE_DELAYED",
  "PLAYER_REGEN_ENABLED", "READY_CHECK", "MERCHANT_SHOW", "MERCHANT_CLOSED", "GROUP_ROSTER_UPDATE", "CHAT_MSG_ADDON" }) do
  A.frame:RegisterEvent(ev)
end
A.frame:SetScript("OnEvent", onEvent)
