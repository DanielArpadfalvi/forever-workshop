-- Rewindbook: a witness for server rollbacks.
-- * Keeps a short journal of what changes on your character (items in bags and on you, gold, experience, skills,
--   spells learned, quests turned in, mail sent, trades, flights) with the time and your played time.
-- * At logout it notes your bags, gold, experience and skills. At the next login it asks the server for your played
--   time: if the played time went BACK, the server rolled the character back, and Rewindbook shows what is missing
--   now and which journal entries fell into the lost minutes. A bank that differs from the last visit is flagged too.
-- * Everything ends in a plain report you can copy into a support ticket. Nothing is sent anywhere; nothing is posted.
-- Built only on bag, money, experience, skill, quest and chat events out of combat: no combat log.
Rewindbook = {}
local R = Rewindbook
R.VERSION = "0.1.1"
R.MAX_JOURNAL = 500
R.MAX_REPORTS = 20
R.JOURNAL_DAYS = 7
R.MERGE = 60            -- the same kind of change within this many seconds becomes one journal line
R.ROLLBACK_MIN = 30     -- played time this many seconds lower than at logout is a rollback
R.STALE = 120           -- played time this much higher means the last session was not saved by the addon (crash)
R.PLAYED_WAIT = 15      -- seconds to wait for the played-time answer before checking without it
R.CTX_LINGER = 3        -- a window that just closed still explains bag changes for this long
R.RECENT = 3600         -- without played time, spells and quests from this long before logout are re-checked

-- The 12.x client hides some values from addons during combat ("secret" values). Anything secret is unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
R.isSecret = isSecret
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) then return v end end
R.str, R.num = str, num

-- pcall that also accepts a missing function (returns false).
local function safeCall(f, ...)
  if type(f) ~= "function" then return false end
  return pcall(f, ...)
end
local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end

local db, me
local session = { ctx = {}, linger = {}, combat = false, dirty = false, checked = false }
R.session = session

local function now() return (time and time()) or 0 end
-- Lines that name /rewind say /rewindbook instead when /rewind belongs to another addon.
local function say(msg)
  if R.CMD and R.CMD ~= "/rewind" then msg = msg:gsub("/rewind", R.CMD):gsub(R.CMD .. "book", R.CMD) end
  DEFAULT_CHAT_FRAME:AddMessage("|cff9fd0a0Rewindbook:|r " .. msg)
end
R.say = say
function R.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
R.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end

-- Formatting -------------------------------------------------------------------------------------------------------
function R.Money(c)
  c = math.floor(math.abs(num(c) or 0))
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "c" end
  return table.concat(out, " ")
end

-- "3d 4h 12m 40s" for played time.
function R.Played(sec)
  sec = math.floor(num(sec) or 0)
  if sec < 0 then sec = 0 end
  local d, h, m, s = math.floor(sec / 86400), math.floor(sec / 3600) % 24, math.floor(sec / 60) % 60, sec % 60
  local out = {}
  if d > 0 then out[#out + 1] = d .. "d" end
  if d > 0 or h > 0 then out[#out + 1] = h .. "h" end
  if d > 0 or h > 0 or m > 0 then out[#out + 1] = m .. "m" end
  out[#out + 1] = s .. "s"
  return table.concat(out, " ")
end

-- "4 min 40 s" for a stretch of time.
function R.Duration(sec)
  sec = math.floor(math.abs(num(sec) or 0))
  if sec < 60 then return sec .. " s" end
  if sec < 3600 then
    local m, s = math.floor(sec / 60), sec % 60
    return s > 0 and string.format("%d min %d s", m, s) or string.format("%d min", m)
  end
  local h, m = math.floor(sec / 3600), math.floor(sec / 60) % 60
  return m > 0 and string.format("%d h %d min", h, m) or string.format("%d h", h)
end

function R.Commas(n)
  local s = tostring(math.floor(num(n) or 0))
  local neg = s:sub(1, 1) == "-"
  if neg then s = s:sub(2) end
  local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if out:sub(1, 1) == "," then out = out:sub(2) end
  return (neg and "-" or "") .. out
end

local function clock(t) return (date and t and date("%H:%M:%S", t)) or "" end
local function stampLong(t) return (date and t and date("%Y-%m-%d %H:%M", t)) or "" end
R.clock = clock

-- Strip colours and hyperlinks: "[Linen Cloth]".
function R.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
  return s
end

-- Items ------------------------------------------------------------------------------------------------------------
-- Bag numbers. The 12.x client names them in Enum.BagIndex (and has a reagent bag and bank tabs); older clients use
-- 0-4 for bags (plus the keyring) and -1 plus 5-10 for the bank.
function R.BagLists()
  local B = Enum and Enum.BagIndex
  if type(B) == "table" and B.Backpack then
    local where = {}
    for name, v in pairs(B) do
      if type(v) == "number" and type(name) == "string" then
        if name == "Backpack" or name:match("^Bag_%d+$") or name == "Keyring" then where[v] = "bags"
        elseif (name == "Bank" or name == "Reagentbank" or name:match("^BankBag_%d+$") or name:match("^CharacterBankTab_%d+$"))
          and where[v] ~= "bags" then where[v] = "bank" end
      end
    end
    if B.ReagentBag and not where[B.ReagentBag] then where[B.ReagentBag] = "bags" end
    local bags, bank = {}, {}
    for v, w in pairs(where) do if w == "bags" then bags[#bags + 1] = v else bank[#bank + 1] = v end end
    table.sort(bags); table.sort(bank)
    return bags, bank
  end
  local bank = { -1 }
  for i = 1, (NUM_BANKBAGSLOTS or 6) do bank[#bank + 1] = 4 + i end
  local bags = { 0, 1, 2, 3, 4 }
  if KEYRING_CONTAINER then table.insert(bags, 1, KEYRING_CONTAINER) end
  return bags, bank
end

local function numSlots(bag)
  local n
  if C_Container and C_Container.GetContainerNumSlots then n = call(C_Container.GetContainerNumSlots, bag)
  else n = call(_G.GetContainerNumSlots, bag) end
  return num(n) or 0
end

local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = call(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) ~= "table" then return nil end
    local id = num(info.itemID)
    if not id then return nil end
    return id, num(info.stackCount) or 1, str(info.hyperlink)
  end
  local _, count, _, _, _, _, link, _, _, id = call(_G.GetContainerItemInfo, bag, slot)
  id = num(id)
  if not id and str(link) then id = tonumber(link:match("item:(%d+)")) end
  if not id then return nil end
  return id, num(count) or 1, str(link)
end

-- Item counts in the given bags, the links seen, and the slots read (0: not readable yet).
function R.ScanBags(bags, links)
  local out, slots = {}, 0
  for _, bag in ipairs(bags) do
    local n = numSlots(bag)
    slots = slots + n
    for slot = 1, n do
      local id, count, link = slotItem(bag, slot)
      if id then
        out[id] = (out[id] or 0) + count
        if links and link then links[id] = link end
      end
    end
  end
  return out, slots
end

-- What you wear counts as carried: equipping a piece is not a loss.
function R.ScanEquipped(out, links)
  out = out or {}
  local first, last = num(INVSLOT_FIRST_EQUIPPED) or 1, num(INVSLOT_LAST_EQUIPPED) or 19
  for slot = first, last do
    local id = num(call(GetInventoryItemID, "player", slot))
    if id then
      out[id] = (out[id] or 0) + 1
      if links then
        local link = str(call(GetInventoryItemLink, "player", slot))
        if link then links[id] = link end
      end
    end
  end
  return out
end

-- The bags themselves, sitting in the bag slots, count as carried too: putting a bag on is not a loss.
function R.ScanBagSlots(bags, out, links)
  out = out or {}
  local toInv = (C_Container and C_Container.ContainerIDToInventoryID) or _G.ContainerIDToInventoryID
  for _, bag in ipairs(bags) do
    if bag > 0 then
      local inv = num(call(toInv, bag))
      local id = inv and num(call(GetInventoryItemID, "player", inv))
      if id then
        out[id] = (out[id] or 0) + 1
        if links then
          local link = str(call(GetInventoryItemLink, "player", inv))
          if link then links[id] = link end
        end
      end
    end
  end
  return out
end

-- Bags plus equipped items. Returns nil when the bags cannot be read yet.
function R.ScanCarried(links)
  local bags = R.BagLists()
  local out, slots = R.ScanBags(bags, links)
  if slots == 0 then return nil end
  R.ScanEquipped(out, links)
  R.ScanBagSlots(bags, out, links)
  return out
end

function R.ScanBank(links)
  local _, bank = R.BagLists()
  local out, slots = R.ScanBags(bank, links)
  if slots == 0 then return nil end
  return out
end

local function itemInfoName(id)
  local f = (C_Item and C_Item.GetItemInfo) or _G.GetItemInfo
  local name = call(f, id)
  return str(name)
end

function R.ItemName(id, link)
  if link then local n = str(link) and link:match("%[(.-)%]"); if n then return n end end
  return itemInfoName(id) or ("item " .. tostring(id))
end

function R.ItemText(id, links)
  local link = links and links[id]
  return link or R.ItemName(id)
end

-- Conjured food, water, healthstones and the like vanish by themselves after a while offline: never a loss.
R.CONJURED = { "^Conjured ", "Healthstone$", "^Mana Agate$", "^Mana Jade$", "^Mana Citrine$", "^Mana Ruby$",
  "Soulstone$", "Spellstone$", "Firestone$" }
function R.IsConjured(id, link)
  local name = R.ItemName(id, link)
  for _, p in ipairs(R.CONJURED) do if name:find(p) then return true end end
  if C_TooltipInfo and C_TooltipInfo.GetItemByID and ITEM_CONJURED then
    local data = call(C_TooltipInfo.GetItemByID, id)
    if type(data) == "table" and type(data.lines) == "table" then
      for _, line in ipairs(data.lines) do
        if type(line) == "table" and str(line.leftText) == ITEM_CONJURED then return true end
      end
    end
  end
  return false
end

-- Signed differences between two count tables: { { id, n }, ... } sorted by id.
function R.DiffCounts(old, new)
  old, new = old or {}, new or {}
  local out, seen = {}, {}
  for id, c in pairs(new) do
    seen[id] = true
    local d = c - (old[id] or 0)
    if d ~= 0 then out[#out + 1] = { id = id, n = d } end
  end
  for id, c in pairs(old) do
    if not seen[id] and c ~= 0 then out[#out + 1] = { id = id, n = -c } end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  return out
end

-- Player state -----------------------------------------------------------------------------------------------------
local GetNumSkillLines = _G.GetNumSkillLines or (C_SkillInfo and C_SkillInfo.GetNumSkillLines)
local GetSkillLineInfo = _G.GetSkillLineInfo or (C_SkillInfo and C_SkillInfo.GetSkillLineInfo and function(i)
  local d = C_SkillInfo.GetSkillLineInfo(i)
  if type(d) == "table" then return d.name, d.isHeader, not d.isCollapsed, d.rank, d.tempPoints, d.modifier, d.maxRank end
end)

-- { [skill name] = rank }, or nil when this client gives no skill list.
function R.ReadSkills()
  local out, any = {}, false
  local n = num(call(GetNumSkillLines))
  if n then
    for i = 1, n do
      local name, isHeader, _, rank = call(GetSkillLineInfo, i)
      name, rank = str(name), num(rank)
      if name and not isHeader and rank and rank > 0 then out[name] = rank; any = true end
    end
    if any then return out end
  end
  if GetProfessions and GetProfessionInfo then
    local list = { call(GetProfessions) }
    for i = 1, 6 do
      local idx = num(list[i])
      if idx then
        local name, _, rank = call(GetProfessionInfo, idx)
        name, rank = str(name), num(rank)
        if name and rank then out[name] = rank; any = true end
      end
    end
  end
  if any then return out end
  return nil
end

function R.ReadMoney() return num(call(GetMoney)) end
function R.ReadXP() return num(call(UnitXP, "player")), num(call(UnitLevel, "player")) end

-- Spells and quests: still known / still turned in?
function R.SpellKnown(id)
  id = num(id)
  if not id then return nil end
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, v = safeCall(C_SpellBook.IsSpellKnown, id)
    if ok and type(v) == "boolean" then return v end
  end
  for _, f in ipairs({ _G.IsPlayerSpell, _G.IsSpellKnown }) do
    local ok, v = safeCall(f, id)
    if ok and type(v) == "boolean" then return v end
  end
  return nil
end

function R.QuestDone(id)
  id = num(id)
  if not id then return nil end
  local f = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or _G.IsQuestFlaggedCompleted
  local ok, v = safeCall(f, id)
  if ok and type(v) == "boolean" then return v end
  return nil
end

function R.QuestTitle(id)
  local t = C_QuestLog and C_QuestLog.GetTitleForQuestID and str(call(C_QuestLog.GetTitleForQuestID, id))
  return t or session.questTitle
end

-- Played time --------------------------------------------------------------------------------------------------------
-- The server's /played counter is saved with the character, so a rollback takes it back too.
function R.PlayedNow()
  if not session.playedBase then return nil end
  return session.playedBase + math.floor(((num(call(GetTime)) or 0) - session.playedAt) + 0.5)
end

local function chatFrames()
  local out = {}
  for i = 1, (num(NUM_CHAT_WINDOWS) or 10) do
    local f = _G["ChatFrame" .. i]
    if type(f) == "table" and f.IsEventRegistered then out[#out + 1] = f end
  end
  return out
end

-- Our own login request should not print "Total time played" into chat: the chat frames stop listening until the answer.
local function muteChat()
  session.muted = {}
  for _, f in ipairs(chatFrames()) do
    local ok, reg = pcall(f.IsEventRegistered, f, "TIME_PLAYED_MSG")
    if ok and reg then pcall(f.UnregisterEvent, f, "TIME_PLAYED_MSG"); session.muted[#session.muted + 1] = f end
  end
end
local function unmuteChat()
  for _, f in ipairs(session.muted or {}) do pcall(f.RegisterEvent, f, "TIME_PLAYED_MSG") end
  session.muted = nil
end
R.UnmuteChat = unmuteChat

function R.RequestPlayed()
  if not RequestTimePlayed then return false end
  session.asked = (session.asked or 0) + 1
  muteChat()
  local ok = pcall(RequestTimePlayed)
  if not ok then unmuteChat(); return false end
  after(5, function() if session.muted then unmuteChat() end end)
  return true
end

function R.OnPlayed(total)
  total = num(total)
  if session.muted then unmuteChat() end
  if not total or total < 0 then return end
  local ours = R.PlayedNow()
  session.playedBase, session.playedAt = math.floor(total), num(call(GetTime)) or 0
  if session.waiting then R.TryLoginCheck() end
  if session.hold then R.EndCheckpoint(ours, math.floor(total)) end
end

-- Checkpoints while you play: after a loading screen or a flight the server is asked for the played time again.
-- If it went back while you stayed online, the state before is compared with the state now. Until the answer comes
-- (at most 10 s) bag and gold changes wait, so a rollback is not mistaken for things you used.
function R.Checkpoint()
  if not session.live or session.hold or not RequestTimePlayed then return false end
  session.hold = (session.hold or 0) + 1
  local token = session.hold
  R.RequestPlayed()
  after(10, function() if session.hold == token then R.EndCheckpoint(nil, nil) end end)
  return true
end

function R.EndCheckpoint(ours, server)
  session.hold = nil
  local r
  if ours and server and server - ours <= -R.ROLLBACK_MIN then
    local prev = session.live
    prev.t, prev.p = now(), ours
    local cur = R.TakeState()
    if cur then
      r = R.Compare(prev, cur, server, me.journal)
      for _, e in ipairs(r.events) do e.undone = true end
      r.online = true
      R.Keep(r)
      cur.bank, cur.bankT = prev.bank, prev.bankT
      session.live = cur
      me.snap = cur
      R.Announce(r)
    end
  end
  R.OnBags(); R.OnMoney(); R.OnXP(); R.OnSkills()
  return r
end

-- Context: which window explains a bag or gold change ----------------------------------------------------------------
R.CTX_ORDER = { "trade", "mail", "merchant", "auction", "bank", "craft", "quest", "loot", "taxi" }
R.CTX_LABEL = { trade = "trade", mail = "mailbox", merchant = "vendor", auction = "auction house", bank = "bank",
  craft = "crafting", quest = "quest", loot = "loot", taxi = "flight master" }
function R.SetCtx(name, open)
  session.ctx[name] = open and true or nil
  if not open then session.linger[name] = (num(call(GetTime)) or 0) + R.CTX_LINGER end
end
function R.Context()
  local t = num(call(GetTime)) or 0
  for _, name in ipairs(R.CTX_ORDER) do
    if session.ctx[name] or (session.linger[name] and session.linger[name] >= t) then return name end
  end
  return nil
end

-- Journal ------------------------------------------------------------------------------------------------------------
-- Entries: { t = time, p = played seconds (or nil), k = kind, ... }
--   item { id, n, ctx, link }   move { id, n, to }   money { n, ctx }   xp { n }   level { from, to }
--   skill { name, from, to }    learn { name, spell }   quest { id, title }   mail { to }   trade { with }
--   flight { from }   land { at }   zone { name }   login { }   logout { }
local function mergeable(a, e)
  if not a or a.k ~= e.k or (e.t - a.t) > R.MERGE then return false end
  if e.k == "item" then return a.id == e.id and a.ctx == e.ctx and (a.n > 0) == (e.n > 0)
  elseif e.k == "move" then return a.id == e.id and a.to == e.to
  elseif e.k == "money" then return a.ctx == e.ctx and (a.n > 0) == (e.n > 0)
  elseif e.k == "xp" then return true
  elseif e.k == "skill" then return a.name == e.name end
  return false
end

function R.Note(e)
  if not me then return nil end
  e.t = e.t or now()
  e.p = e.p or R.PlayedNow()
  local j = me.journal
  local last = j[#j]
  if mergeable(last, e) then
    if e.k == "skill" then last.to = e.to else last.n = last.n + e.n end
    last.t, last.p = e.t, e.p or last.p
    if e.link and not last.link then last.link = e.link end
    if (e.k == "item" or e.k == "money" or e.k == "move" or e.k == "xp") and last.n == 0 then table.remove(j) end
    R.Changed("journal")
    return last
  end
  j[#j + 1] = e
  while #j > R.MAX_JOURNAL do table.remove(j, 1) end
  R.Changed("journal")
  return e
end

function R.Prune(t)
  t = t or now()
  local j = me.journal
  local cut = t - R.JOURNAL_DAYS * 86400
  while #j > 0 and (type(j[1]) ~= "table" or (num(j[1].t) or 0) < cut) do table.remove(j, 1) end
end

local function nameOrSomeone(n)
  if db and db.opts.names == false then return "another character" end
  return n or "?"
end

function R.EntryText(e)
  local k = e.k
  if k == "item" then
    local what = (e.link or R.ItemName(e.id)) .. ((math.abs(e.n) ~= 1) and (" x" .. math.abs(e.n)) or "")
    local where = e.ctx and (" (" .. (R.CTX_LABEL[e.ctx] or e.ctx) .. ")") or ""
    return (e.n > 0 and "+ " or "- ") .. what .. where
  elseif k == "move" then
    local what = (e.link or R.ItemName(e.id)) .. ((math.abs(e.n) ~= 1) and (" x" .. math.abs(e.n)) or "")
    return what .. (e.to == "bank" and " put in the bank" or " taken from the bank")
  elseif k == "money" then
    local where = e.ctx and (" (" .. (R.CTX_LABEL[e.ctx] or e.ctx) .. ")") or ""
    return (e.n > 0 and "+ " or "- ") .. R.Money(e.n) .. where
  elseif k == "xp" then return "+ " .. R.Commas(e.n) .. " experience"
  elseif k == "level" then return string.format("Level %d -> %d", e.from or 0, e.to or 0)
  elseif k == "skill" then return string.format("%s %d -> %d", e.name or "?", e.from or 0, e.to or 0)
  elseif k == "learn" then return "Learned " .. (e.name or "?")
  elseif k == "quest" then return "Turned in quest: " .. (e.title or ("#" .. tostring(e.id)))
  elseif k == "mail" then return "Sent mail to " .. nameOrSomeone(e.to)
  elseif k == "trade" then return "Trade completed with " .. nameOrSomeone(e.with)
  elseif k == "flight" then return "Flight started" .. (e.from and (" from " .. e.from) or "")
  elseif k == "land" then return "Flight ended" .. (e.at and (" in " .. e.at) or "")
  elseif k == "zone" then return "Entered " .. (e.name or "?")
  elseif k == "login" then return "Logged in"
  elseif k == "logout" then return "Logged out or reloaded (state saved by Rewindbook)"
  end
  return k or "?"
end

function R.EntryLine(e, bare)
  local p = e.p and (" [" .. R.Played(e.p) .. "]") or ""
  return clock(e.t) .. "  " .. R.EntryText(e) .. p .. ((e.undone and not bare) and " (undone by a rollback)" or "")
end

-- Live tracking ------------------------------------------------------------------------------------------------------
function R.Live() return session.live end

-- Bags changed: diff the carried counts (and the bank when it is open), turn moves between bags and bank into one line.
function R.OnBags(force)
  if not session.live then return end
  if not force and (inCombat() or session.hold) then session.dirty = true; return end
  session.dirty = false
  local links = session.live.links
  local carried = R.ScanCarried(links)
  if not carried then return end
  local bank = session.bankOpen and R.ScanBank(links) or nil
  local dCar = R.DiffCounts(session.live.carried, carried)
  local dBank = bank and session.live.bank and R.DiffCounts(session.live.bank, bank) or {}
  local bankBy = {}
  for _, d in ipairs(dBank) do bankBy[d.id] = d.n end
  local ctx = R.Context()
  for _, d in ipairs(dCar) do
    local b = bankBy[d.id]
    if b and b ~= 0 and (b > 0) ~= (d.n > 0) then
      local moved = math.min(math.abs(b), math.abs(d.n))
      R.Note({ k = "move", id = d.id, n = moved, to = d.n < 0 and "bank" or "bags", link = links[d.id] })
      bankBy[d.id] = b + (b > 0 and -moved or moved)
      local rest = d.n + (d.n > 0 and -moved or moved)
      if rest ~= 0 then R.Note({ k = "item", id = d.id, n = rest, ctx = ctx, link = links[d.id] }) end
    else
      R.Note({ k = "item", id = d.id, n = d.n, ctx = ctx, link = links[d.id] })
    end
  end
  session.live.carried = carried
  if bank then session.live.bank, session.live.bankT = bank, now() end
end

function R.OnMoney()
  if not session.live or session.hold then return end
  local m = R.ReadMoney()
  if not m then return end
  local old = session.live.money
  session.live.money = m
  if old and m ~= old then R.Note({ k = "money", n = m - old, ctx = R.Context() }) end
end

function R.OnXP()
  if not session.live or session.hold then return end
  local xp, level = R.ReadXP()
  if not xp or not level then return end
  local oldXP, oldLevel = session.live.xp, session.live.level
  session.live.xp, session.live.level = xp, level
  if oldLevel and level > oldLevel then
    R.Note({ k = "level", from = oldLevel, to = level })
  elseif oldXP and level == oldLevel and xp > oldXP then
    R.Note({ k = "xp", n = xp - oldXP })
  end
end

function R.OnSkills()
  if not session.live or session.hold then return end
  local skills = R.ReadSkills()
  if not skills then return end
  local old = session.live.skills or {}
  local names = {}
  for name in pairs(skills) do names[#names + 1] = name end
  table.sort(names)
  for _, name in ipairs(names) do
    local was = old[name]
    if was and skills[name] ~= was then R.Note({ k = "skill", name = name, from = was, to = skills[name] }) end
  end
  session.live.skills = skills
end

-- "You have learned a new spell: %s." and friends, built from the client's own strings (any language).
function R.BuildPatterns()
  local function pat(fmt)
    if type(fmt) ~= "string" then return nil end
    local p = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)")
    return "^" .. p .. "$"
  end
  R.LEARN_PATTERNS = {}
  for _, g in ipairs({ "ERR_LEARN_SPELL_S", "ERR_LEARN_ABILITY_S", "ERR_LEARN_RECIPE_S", "ERR_SKILL_GAINED_S" }) do
    local p = pat(_G[g])
    if p then R.LEARN_PATTERNS[#R.LEARN_PATTERNS + 1] = { p = p, skill = (g == "ERR_SKILL_GAINED_S"), recipe = (g == "ERR_LEARN_RECIPE_S") } end
  end
end

function R.OnSystem(msg)
  msg = str(msg)
  if not msg or not session.live then return end
  for _, lp in ipairs(R.LEARN_PATTERNS or {}) do
    local what = msg:match(lp.p)
    if what then
      local spell = tonumber(what:match("|Hspell:(%d+)")) or tonumber(what:match("|Henchant:(%d+)"))
      R.Note({ k = "learn", name = R.Plain(what), spell = spell, skill = lp.skill or nil, recipe = lp.recipe or nil })
      return
    end
  end
end

function R.OnQuestTurnedIn(id)
  id = num(id)
  if not id or not session.live then return end
  R.Note({ k = "quest", id = id, title = R.QuestTitle(id) })
end

local function zoneName()
  return str(call(GetRealZoneText)) or str(call(GetZoneText))
end

function R.OnZone()
  if not session.live then return end
  local z = zoneName()
  if not z or z == session.zone then return end
  session.zone = z
  R.Note({ k = "zone", name = z })
end

function R.OnSendMail(to)
  if not session.live then return end
  to = str(to)
  if db and db.opts.names == false then to = nil end   -- names off: not even stored
  R.Note({ k = "mail", to = to and (to:gsub("%-.*$", "")) or nil })
end

function R.OnInfo(...)
  if not session.live or not ERR_TRADE_COMPLETE then return end
  for i = 1, select("#", ...) do
    local v = select(i, ...)
    if str(v) == ERR_TRADE_COMPLETE then
      R.Note({ k = "trade", with = (db and db.opts.names ~= false) and session.tradeWith or nil })
      return
    end
  end
end

function R.OnTaxi(start)
  if not session.live then return end
  if start then
    local on = call(UnitOnTaxi, "player")
    if on == true and not session.onTaxi then
      session.onTaxi = true
      R.Note({ k = "flight", from = zoneName() })
    end
  elseif session.onTaxi then
    session.onTaxi = false
    R.Note({ k = "land", at = zoneName() })
    R.Checkpoint()
  end
end

-- Snapshot -------------------------------------------------------------------------------------------------------------
function R.TakeState()
  local links = {}
  local carried = R.ScanCarried(links)
  if not carried then return nil end
  local xp, level = R.ReadXP()
  return { t = now(), carried = carried, links = links, money = R.ReadMoney(), xp = xp, level = level, skills = R.ReadSkills() }
end

-- A saved snapshot must look like one (older or damaged files are ignored).
function R.ValidSnap(s)
  return type(s) == "table" and type(s.carried) == "table" and type(s.t) == "number"
end

-- Saved data comes back fresh and checked: a damaged value is dropped instead of silently stopping the login check
-- (every event runs inside pcall, so one bad number would otherwise turn the addon off without a word).
local function fin(v) return type(v) == "number" and v == v and v < math.huge and v > -math.huge and v or nil end
R.fin = fin
local function cleanCounts(t)
  if type(t) ~= "table" then return nil end
  local out = {}
  for id, n in pairs(t) do
    if fin(id) and fin(n) and n > 0 then out[id] = math.floor(n) end
  end
  return out
end

function R.CleanSnap(s)
  if not R.ValidSnap(s) or not fin(s.t) then return nil end
  local out = { t = s.t, carried = cleanCounts(s.carried), links = {} }
  if type(s.links) == "table" then
    for id, l in pairs(s.links) do if fin(id) and type(l) == "string" then out.links[id] = l end end
  end
  out.money, out.xp, out.level, out.p = fin(s.money), fin(s.xp), fin(s.level), fin(s.p)
  if type(s.skills) == "table" then
    out.skills = {}
    for name, rank in pairs(s.skills) do if type(name) == "string" and fin(rank) then out.skills[name] = rank end end
  end
  out.bank = cleanCounts(s.bank)
  out.bankT = out.bank and fin(s.bankT) or nil
  return out
end

-- Journal entries: the numbers each kind does arithmetic or %d formatting on must be numbers.
local NUMERIC = { item = { "id", "n" }, move = { "id", "n" }, money = { "n" }, xp = { "n" }, level = { "from", "to" },
  skill = { "from", "to" }, quest = { "id" } }
local TEXT = { "ctx", "link", "to", "name", "title", "with", "from", "at" }
function R.CleanEntry(e)
  if type(e) ~= "table" or not fin(e.t) or type(e.k) ~= "string" then return nil end
  local out = { t = e.t, k = e.k, p = fin(e.p), undone = (e.undone == true) or nil }
  for _, f in ipairs(NUMERIC[e.k] or {}) do
    if not fin(e[f]) then return nil end
    out[f] = e[f]
  end
  for _, f in ipairs(TEXT) do
    if out[f] == nil and type(e[f]) == "string" then out[f] = e[f]:sub(1, 300) end
  end
  if e.k == "learn" then out.spell, out.skill, out.recipe = fin(e.spell), (e.skill == true) or nil, (e.recipe == true) or nil end
  if e.k == "quest" or e.k == "learn" then out.id = out.id or fin(e.id) end
  return out
end

local function cleanList(list, each, cap)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, v in ipairs(list) do
    local c = each(v)
    if c then out[#out + 1] = c end
  end
  while cap and #out > cap do table.remove(out, 1) end
  return out
end

local function cleanItem(it)
  if type(it) ~= "table" or not fin(it.id) or not fin(it.n) then return nil end
  return { id = it.id, n = it.n, link = type(it.link) == "string" and it.link or nil }
end

function R.CleanReport(r)
  if type(r) ~= "table" or type(r.lost) ~= "table" or type(r.came) ~= "table" or type(r.kind) ~= "string" then return nil end
  local L = r.lost
  local out = { kind = r.kind, t = fin(r.t), from = fin(r.from), back = fin(r.back), pFrom = fin(r.pFrom), pTo = fin(r.pTo),
    online = (r.online == true) or nil, hasLoss = (r.hasLoss == true) or nil, stale = (r.stale == true) or nil,
    char = type(r.char) == "string" and r.char or nil, links = {} }
  if type(r.links) == "table" then
    for id, l in pairs(r.links) do if fin(id) and type(l) == "string" then out.links[id] = l end end
  end
  out.lost = { items = cleanList(L.items, cleanItem), money = fin(L.money), xp = fin(L.xp),
    skills = cleanList(L.skills, function(x)
      if type(x) == "table" and type(x.name) == "string" and fin(x.from) and fin(x.to) then return { name = x.name, from = x.from, to = x.to } end
    end),
    spells = cleanList(L.spells, function(x)
      if type(x) == "table" then return { name = type(x.name) == "string" and x.name or nil, spell = fin(x.spell) } end
    end),
    quests = cleanList(L.quests, function(x)
      if type(x) == "table" and fin(x.id) then return { id = x.id, title = type(x.title) == "string" and x.title or nil } end
    end) }
  if type(L.level) == "table" and fin(L.level.from) and fin(L.level.to) then out.lost.level = { from = L.level.from, to = L.level.to } end
  out.came = { items = cleanList(r.came.items, cleanItem), money = fin(r.came.money) }
  out.events = cleanList(r.events, R.CleanEntry, R.MAX_JOURNAL)
  if out.kind == "rollback" and not out.back then out.back = 0 end
  return out
end

-- Compare: the snapshot from your last logout against what the server gave you now -------------------------------------
-- Returns a report: kind "rollback" (played time went back), "changed" (things are missing, played time fine or
-- unknown), "unsaved" (played time went forward: the last session was not saved, a crash), or "none".
function R.Compare(prev, cur, played, journal)
  local r = { t = now(), from = prev.t, kind = "none", lost = { items = {}, skills = {}, spells = {}, quests = {} },
    came = { items = {} }, events = {} }
  local links = {}
  for id, l in pairs(prev.links or {}) do links[id] = l end
  for id, l in pairs(cur.links or {}) do links[id] = links[id] or l end
  r.links = links
  if prev.p and played then
    r.pFrom, r.pTo = prev.p, played
    local d = played - prev.p
    if d <= -R.ROLLBACK_MIN then r.back = -d
    elseif d > R.STALE then r.stale = true end
  end
  -- items
  for _, d in ipairs(R.DiffCounts(prev.carried, cur.carried)) do
    local link = links[d.id]
    if d.n < 0 then
      if not R.IsConjured(d.id, link) then r.lost.items[#r.lost.items + 1] = { id = d.id, n = -d.n, link = link } end
    else
      r.came.items[#r.came.items + 1] = { id = d.id, n = d.n, link = link }
    end
  end
  -- gold
  if prev.money and cur.money then
    if cur.money < prev.money then r.lost.money = prev.money - cur.money
    elseif cur.money > prev.money then r.came.money = cur.money - prev.money end
  end
  -- level and experience
  if prev.level and cur.level then
    if cur.level < prev.level then
      r.lost.level = { from = prev.level, to = cur.level }
    elseif cur.level == prev.level and prev.xp and cur.xp and cur.xp < prev.xp then
      r.lost.xp = prev.xp - cur.xp
    end
  end
  -- skills (only when both sides could be read)
  if type(prev.skills) == "table" and type(cur.skills) == "table" then
    local names = {}
    for name in pairs(prev.skills) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      local was, is = prev.skills[name], cur.skills[name]
      if not is then r.lost.skills[#r.lost.skills + 1] = { name = name, from = was, to = 0 }
      elseif is < was then r.lost.skills[#r.lost.skills + 1] = { name = name, from = was, to = is } end
    end
  end
  -- journal: the entries that fell into the lost minutes, and spells/quests to re-check
  local check = {}
  for _, e in ipairs(journal or {}) do
    if type(e) == "table" and not e.undone then
      if r.back then
        if e.p and e.p > played and e.k ~= "logout" and e.k ~= "login" then r.events[#r.events + 1] = e; check[#check + 1] = e end
      elseif (num(e.t) or 0) >= (prev.t - R.RECENT) and (num(e.t) or 0) <= prev.t + 5 then
        check[#check + 1] = e
      end
    end
  end
  local L = r.lost
  local basicLoss = (#L.items > 0 or (L.money or 0) > 0 or (L.xp or 0) > 0 or L.level ~= nil or #L.skills > 0)
  -- Spells and quests are only re-checked when something else already shows a rollback: on their own they could be
  -- normal (a daily quest after the reset). Recipes, skills (compared above) and repeatable quests are not re-checked.
  if r.back or basicLoss then
    local seenSpell, seenQuest = {}, {}
    for _, e in ipairs(check) do
      if e.k == "learn" and e.spell and not e.skill and not e.recipe and not seenSpell[e.spell] then
        seenSpell[e.spell] = true
        if R.SpellKnown(e.spell) == false then L.spells[#L.spells + 1] = { name = e.name, spell = e.spell } end
      elseif e.k == "quest" and e.id and not seenQuest[e.id] then
        seenQuest[e.id] = true
        local rep = C_QuestLog and C_QuestLog.IsRepeatableQuest and call(C_QuestLog.IsRepeatableQuest, e.id)
        if rep ~= true and R.QuestDone(e.id) == false then L.quests[#L.quests + 1] = { id = e.id, title = e.title } end
      end
    end
  end
  r.hasLoss = basicLoss or #L.spells > 0 or #L.quests > 0
  if r.back then r.kind = "rollback"
  elseif r.stale then r.kind = "unsaved"
  elseif r.hasLoss then r.kind = "changed" end
  return r
end

-- One-line summary of what is missing.
function R.LossSummary(r, maxItems)
  maxItems = maxItems or 3
  local parts = {}
  local L = r.lost
  for i = 1, math.min(maxItems, #L.items) do
    local it = L.items[i]
    parts[#parts + 1] = (it.link or R.ItemName(it.id)) .. (it.n > 1 and (" x" .. it.n) or "")
  end
  if #L.items > maxItems then parts[#parts + 1] = string.format("%d more item%s", #L.items - maxItems, (#L.items - maxItems) == 1 and "" or "s") end
  if (L.money or 0) > 0 then parts[#parts + 1] = R.Money(L.money) end
  if L.level then parts[#parts + 1] = string.format("level %d -> %d", L.level.from, L.level.to) end
  if (L.xp or 0) > 0 then parts[#parts + 1] = R.Commas(L.xp) .. " experience" end
  for _, s in ipairs(L.skills) do parts[#parts + 1] = string.format("%s %d -> %d", s.name, s.from, s.to) end
  for _, s in ipairs(L.spells) do parts[#parts + 1] = "spell " .. (s.name or "?") end
  for _, q in ipairs(L.quests) do parts[#parts + 1] = "quest " .. (q.title or ("#" .. q.id)) end
  return table.concat(parts, ", ")
end

local function charLine()
  local name = str(call(UnitName, "player")) or "?"
  local realm = str(call(GetRealmName)) or str(call(GetNormalizedRealmName)) or ""
  local level = num(call(UnitLevel, "player"))
  local class = str(call(UnitClass, "player"))
  return string.format("%s%s%s%s", name, realm ~= "" and (" - " .. realm) or "", level and (", level " .. level) or "",
    class and (" " .. class) or "")
end
R.CharLine = charLine

-- The plain text for a support ticket.
function R.ReportText(r)
  if not r then return "Rewindbook: no report yet. A report is made when the server undoes progress on this character." end
  local out = {}
  local title = ({ rollback = "Server rollback report", changed = "Missing since last logout", bank = "Bank differs from last visit",
    unsaved = "Session not saved", sample = "SAMPLE report (made with /rewind test)" })[r.kind] or "Report"
  out[#out + 1] = "Rewindbook - " .. title
  out[#out + 1] = "Character: " .. (r.char or charLine())
  if r.kind == "bank" then
    out[#out + 1] = string.format("Bank opened %s; last bank visit %s.", stampLong(r.t), stampLong(r.from))
  else
    if r.online then
      out[#out + 1] = string.format("Found while online %s, after a loading screen or a flight (your computer's clock).", stampLong(r.t))
    else
      out[#out + 1] = string.format("Logged in %s; last logout %s (your computer's clock).", stampLong(r.t), stampLong(r.from))
    end
  end
  if r.back then
    out[#out + 1] = string.format("Played time went back by %s: %s %s, %s %s.", R.Duration(r.back), R.Played(r.pFrom),
      r.online and "before the loading screen or flight" or "at logout", R.Played(r.pTo), r.online and "after it" or "at this login")
  elseif r.pFrom and r.pTo then
    out[#out + 1] = string.format("Played time: %s at logout, %s at this login.", R.Played(r.pFrom), R.Played(r.pTo))
  end
  if r.kind == "unsaved" then
    out[#out + 1] = "The played time went forward since Rewindbook last saved: the previous session ended without saving"
      .. " (a game crash, or you played without the addon). The differences below may be normal play."
  end
  local L = r.lost
  local lines = {}
  for _, it in ipairs(L.items) do lines[#lines + 1] = string.format("- %s x%d (item %d)", R.Plain(it.link or R.ItemName(it.id)), it.n, it.id) end
  if (L.money or 0) > 0 then lines[#lines + 1] = "- " .. R.Money(L.money) end
  if L.level then lines[#lines + 1] = string.format("- level %d -> %d", L.level.from, L.level.to) end
  if (L.xp or 0) > 0 then lines[#lines + 1] = "- " .. R.Commas(L.xp) .. " experience" end
  for _, s in ipairs(L.skills) do lines[#lines + 1] = string.format("- %s skill %d -> %d", s.name, s.from, s.to) end
  for _, s in ipairs(L.spells) do lines[#lines + 1] = string.format("- spell no longer known: %s%s", R.Plain(s.name or "?"), s.spell and (" (spell " .. s.spell .. ")") or "") end
  for _, q in ipairs(L.quests) do lines[#lines + 1] = string.format("- quest no longer turned in: %s (quest %d)", q.title or "?", q.id) end
  out[#out + 1] = ""
  if #lines > 0 then
    out[#out + 1] = r.kind == "bank" and "Missing from the bank:" or (r.online and "Missing now, compared to before the loading screen or flight:"
      or "Missing now, compared to the last logout:")
    for _, l in ipairs(lines) do out[#out + 1] = l end
  else
    out[#out + 1] = "Nothing is missing from bags, worn items, gold, experience, skills, spells or quests."
  end
  local came = {}
  for _, it in ipairs(r.came.items or {}) do came[#came + 1] = string.format("- %s x%d", R.Plain(it.link or R.ItemName(it.id)), it.n) end
  if (r.came.money or 0) > 0 then came[#came + 1] = "- " .. R.Money(r.came.money) end
  if #came > 0 then
    out[#out + 1] = ""
    out[#out + 1] = r.kind == "bank" and "More in the bank than at the last visit:" or "Back again (used, sold or sent in the lost minutes):"
    for _, l in ipairs(came) do out[#out + 1] = l end
  end
  if #(r.events or {}) > 0 then
    out[#out + 1] = ""
    out[#out + 1] = "What you did in the lost minutes (Rewindbook journal; times are your computer's clock, [played time]):"
    for _, e in ipairs(r.events) do out[#out + 1] = R.Plain(R.EntryLine(e, true)) end
  end
  out[#out + 1] = ""
  out[#out + 1] = "Recorded by Rewindbook from the game's own bag, gold, experience, skill and quest data. Conjured items are left out."
  return table.concat(out, "\n")
end

-- Reports ------------------------------------------------------------------------------------------------------------
function R.Keep(r)
  r.char = r.char or charLine()
  table.insert(me.reports, 1, r)
  while #me.reports > R.MAX_REPORTS do table.remove(me.reports) end
  R.Changed("reports")
  return r
end

function R.Latest() return me and me.reports[1] end

-- What to tell the player about a fresh report: "card", "line" or nil.
function R.Announce(r)
  if not r or (r.kind ~= "rollback" and r.kind ~= "changed" and r.kind ~= "bank") then return nil end
  if R.Paused() then return nil end
  if r.kind == "rollback" and not r.hasLoss then
    say(string.format("the server undid about %s of play on this character; nothing is missing. /rewind for the details.", R.Duration(r.back)))
    return "line"
  end
  if inCombat() then session.pendingCard = r; return "later" end
  if db.opts.sound and PlaySound and SOUNDKIT then pcall(PlaySound, SOUNDKIT.RAID_WARNING or 8959) end
  if db.opts.auto and R.ShowCard then
    if R.ShowCard(r) then return "card" end
  end
  say(R.CardHeadline(r) .. " Missing: " .. R.LossSummary(r, 2) .. ". /rewind report for the ticket text.")
  return "line"
end

function R.CardHeadline(r)
  if r.kind == "rollback" then
    return string.format("the server rolled this character back about %s%s.", R.Duration(r.back), r.online and " while you were online" or "")
  end
  if r.kind == "bank" then return "your bank differs from your last visit." end
  return "things are missing since your last logout."
end

-- Login check: the saved snapshot against the state now, once the bags can be read and the played time is known.
function R.TryLoginCheck()
  if session.checked or not me then return end
  local cur = R.TakeState()
  if not cur then session.waiting = true; return end
  local played = R.PlayedNow()
  if not played and not session.gaveUp then session.waiting = true; return end
  session.waiting = false
  session.checked = true
  local prev = session.prev
  local r
  if R.ValidSnap(prev) then
    r = R.Compare(prev, cur, played, me.journal)
    -- the lost minutes are reported once: a later rollback must not list them again
    for _, e in ipairs(r.events) do e.undone = true end
    if r.kind == "rollback" or r.kind == "changed" or (r.kind == "unsaved" and r.hasLoss) then R.Keep(r) end
  end
  -- from now on the live state is the one saved at logout; the bank stays as last seen
  cur.bank = R.ValidSnap(prev) and type(prev.bank) == "table" and prev.bank or nil
  cur.bankT = R.ValidSnap(prev) and prev.bankT or nil
  session.live = cur
  me.snap = cur
  R.Note({ k = "login" })
  session.zone = nil
  R.OnZone()
  if r then R.Announce(r) end
  R.Changed("login")
  return r
end

function R.GiveUpPlayed()
  if session.checked then return end
  session.gaveUp = true
  R.TryLoginCheck()
end

-- The bank: compared with the last visit the first time it can be read.
function R.OnBankOpen()
  session.bankOpen = true
  R.SetCtx("bank", true)
  if not session.live then return end
  local links = session.live.links
  local bank = R.ScanBank(links)
  if not bank then after(1, function() if session.bankOpen and not session.bankSeen then R.OnBankOpen() end end); return end
  if session.bankSeen then return end
  session.bankSeen = true
  local prev = session.live.bank
  if type(prev) == "table" then
    local r = { t = now(), from = session.live.bankT or 0, kind = "bank", lost = { items = {}, skills = {}, spells = {}, quests = {} },
      came = { items = {} }, events = {}, links = links }
    for _, d in ipairs(R.DiffCounts(prev, bank)) do
      if d.n < 0 then
        if not R.IsConjured(d.id, links[d.id]) then r.lost.items[#r.lost.items + 1] = { id = d.id, n = -d.n, link = links[d.id] } end
      else r.came.items[#r.came.items + 1] = { id = d.id, n = d.n, link = links[d.id] } end
    end
    r.hasLoss = #r.lost.items > 0
    if r.hasLoss then R.Keep(r); R.Announce(r) end
  end
  session.live.bank, session.live.bankT = bank, now()
end

function R.OnBankClose()
  if session.live and session.bankOpen then
    R.OnBags()
    local bank = R.ScanBank(session.live.links)
    if bank then session.live.bank, session.live.bankT = bank, now() end
  end
  session.bankOpen = false
  R.SetCtx("bank", false)
end

function R.OnLogout()
  if not session.live then return end   -- the login check never ran: the old snapshot stays
  -- The snapshot must be the state right now, even after a /reload in combat or during a played-time check:
  -- a stale snapshot would make the next login report the potions you drank as missing.
  session.hold = nil
  R.OnBags(true); R.OnMoney(); R.OnXP(); R.OnSkills()
  session.live.t = now()
  session.live.p = R.PlayedNow()
  R.Note({ k = "logout" })
  me.snap = session.live
end

function R.OnCombat(on)
  session.combat = on
  if on then
    if R.HideCard then R.HideCard() end
  else
    if session.dirty then R.OnBags() end
    if session.pendingCard then local r = session.pendingCard; session.pendingCard = nil; R.Announce(r) end
  end
end

-- A sample for /rewind test: nothing is stored.
function R.Sample()
  local t = now()
  return { kind = "sample", t = t, from = t - 400, back = 280, pFrom = 273160, pTo = 272880, hasLoss = true, char = charLine(),
    lost = { items = { { id = 16711, n = 1, link = "[Shadowcraft Boots]" } }, money = 142005, xp = 3450,
      skills = { { name = "Tailoring", from = 283, to = 281 } }, spells = {}, quests = {} },
    came = { items = { { id = 14047, n = 20, link = "[Runecloth]" } } },
    events = { { t = t - 380, p = 272900, k = "item", id = 14047, n = -20, ctx = "craft", link = "[Runecloth]" },
      { t = t - 300, p = 272990, k = "item", id = 16711, n = 1, ctx = "loot", link = "[Shadowcraft Boots]" } } }
end

function R.StatusLine()
  local played = R.PlayedNow()
  local parts = {}
  parts[#parts + 1] = session.live and "watching" or "waiting for the login check"
  parts[#parts + 1] = played and ("played " .. R.Played(played)) or "played time unknown"
  parts[#parts + 1] = string.format("%d journal line%s", #me.journal, #me.journal == 1 and "" or "s")
  parts[#parts + 1] = string.format("%d report%s", #me.reports, #me.reports == 1 and "" or "s")
  if me.snap and me.snap.bankT then parts[#parts + 1] = "bank last seen " .. stampLong(me.snap.bankT) end
  if R.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, ", ") .. "."
end

-- Changes and init ----------------------------------------------------------------------------------------------------
local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
function R.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

R.DEFAULTS = { auto = true, sound = true, names = true }

function R.Init()
  RewindbookDB = type(RewindbookDB) == "table" and RewindbookDB or {}
  db = RewindbookDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  RewindbookCharDB = type(RewindbookCharDB) == "table" and RewindbookCharDB or {}
  me = RewindbookCharDB
  me.paused = (me.paused == true) or nil
  me.journal = cleanList(me.journal, R.CleanEntry, R.MAX_JOURNAL)
  me.reports = cleanList(me.reports, R.CleanReport)
  while #me.reports > R.MAX_REPORTS do table.remove(me.reports) end
  me.snap = R.CleanSnap(me.snap)
  for k, v in pairs(R.DEFAULTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  R.Prune()
  session.prev = me.snap
  R.db, R.me = db, me
  R.BuildPatterns()
end

function R.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.pendingCard = nil
    if R.HideAll then R.HideAll() end
    say("paused on this character: nothing shows or plays by itself (the journal still runs quietly). /rewind on to resume.")
  else
    say("on.")
  end
  R.Changed("paused")
end

-- Slash ------------------------------------------------------------------------------------------------------------------
R.HELP = {
  "/rewind - open the window (journal and reports)",
  "/rewind report - the latest report as text to copy into a support ticket",
  "/rewind last [n] - the last n journal lines in chat (default 10)",
  "/rewind status - played time, journal size, reports",
  "/rewind test - show a sample card (nothing is stored)",
  "/rewind auto on|off - the card when a rollback is found (off: one chat line)   /rewind sound on|off",
  "/rewind names on|off - names of mail and trade partners in the journal and reports",
  "/rewind off | on - pause or resume on this character   /rewind clear - delete this character's journal and reports",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function R.Slash(input)
  if not me then return end
  local cmd, rest = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd, rest = (cmd or ""):lower(), (rest or ""):lower()
  if cmd == "off" or cmd == "pause" then R.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then R.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(R.HELP) do say(l) end
  elseif cmd == "" and R.Paused() then say("paused - /rewind on to resume")
  elseif cmd == "" or cmd == "show" or cmd == "log" or cmd == "journal" then
    if R.Toggle then R.Toggle() else say(R.StatusLine()) end
  elseif cmd == "status" then say(R.StatusLine())
  elseif cmd == "report" then
    if R.ShowReport then R.ShowReport(R.Latest()) else say(R.ReportText(R.Latest())) end
  elseif cmd == "last" then
    local n = math.max(1, math.min(50, tonumber(rest) or 10))
    local j = me.journal
    if #j == 0 then say("the journal is empty."); return end
    for i = math.max(1, #j - n + 1), #j do say(R.EntryLine(j[i])) end
  elseif cmd == "test" then
    if R.Paused() then say("paused - /rewind on to resume"); return end
    if inCombat() then say("after combat."); return end
    local r = R.Sample()
    if not (R.ShowCard and R.ShowCard(r)) then say("sample: " .. R.CardHeadline(r) .. " Missing: " .. R.LossSummary(r, 2) .. ".") end
  elseif cmd == "auto" or cmd == "sound" or cmd == "names" then
    db.opts[cmd] = onOff(rest, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    R.Changed("opts")
  elseif cmd == "clear" then
    local nj, nr = #me.journal, #me.reports
    for i = #me.journal, 1, -1 do me.journal[i] = nil end
    for i = #me.reports, 1, -1 do me.reports[i] = nil end
    say(string.format("deleted %d journal line%s and %d report%s.", nj, nj == 1 and "" or "s", nr, nr == 1 and "" or "s"))
    R.Changed("clear")
  else
    for _, l in ipairs(R.HELP) do say(l) end
  end
end

-- Is a slash command free (not used by the game or another addon)?
function R.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "REWINDBOOK" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Event frame -------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
R.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LOGOUT", "TIME_PLAYED_MSG",
  "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_MONEY", "PLAYER_XP_UPDATE", "PLAYER_LEVEL_UP",
  "SKILL_LINES_CHANGED", "CHAT_MSG_SYSTEM", "QUEST_TURNED_IN", "QUEST_COMPLETE", "ZONE_CHANGED_NEW_AREA",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED",
  "MERCHANT_SHOW", "MERCHANT_CLOSED", "MAIL_SHOW", "MAIL_CLOSED", "TRADE_SHOW", "TRADE_CLOSED", "UI_INFO_MESSAGE",
  "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "LOOT_OPENED", "LOOT_CLOSED",
  "QUEST_FINISHED", "TAXIMAP_OPENED", "TAXIMAP_CLOSED", "PLAYER_CONTROL_LOST", "PLAYER_CONTROL_GAINED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local CTX_EVENTS = {
  MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false }, MAIL_SHOW = { "mail", true },
  MAIL_CLOSED = { "mail", false }, TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
  AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
  TRADE_SKILL_SHOW = { "craft", true }, TRADE_SKILL_CLOSE = { "craft", false }, LOOT_OPENED = { "loot", true },
  LOOT_CLOSED = { "loot", false }, QUEST_COMPLETE = { "quest", true }, QUEST_FINISHED = { "quest", false },
  TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi", false },
}

function R.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Rewindbook" then return end
    R.Init()
    -- /rewindbook always; the short /rewind only when nothing else uses it
    SLASH_REWINDBOOK1 = "/rewindbook"; SLASH_REWINDBOOK2 = nil
    R.CMD = "/rewindbook"
    if R.SlashFree("/rewind") then SLASH_REWINDBOOK2 = "/rewind"; R.CMD = "/rewind" end
    SlashCmdList.REWINDBOOK = R.Slash
    if hooksecurefunc and SendMail and not R.hooked then R.hooked = true; pcall(hooksecurefunc, "SendMail", function(to) pcall(R.OnSendMail, to) end) end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    R.RequestPlayed()
    after(R.PLAYED_WAIT, R.GiveUpPlayed)
    after(2, R.TryLoginCheck)
  elseif event == "PLAYER_ENTERING_WORLD" then
    if session.checked then R.OnZone(); R.Checkpoint() else R.TryLoginCheck() end
  elseif event == "TIME_PLAYED_MSG" then R.OnPlayed((...))
  elseif event == "PLAYER_LOGOUT" then R.OnLogout()
  elseif event == "BAG_UPDATE_DELAYED" or event == "PLAYER_EQUIPMENT_CHANGED" or event == "PLAYERBANKSLOTS_CHANGED" then
    if session.waiting then R.TryLoginCheck() else R.OnBags() end
  elseif event == "PLAYER_MONEY" then R.OnMoney()
  elseif event == "PLAYER_XP_UPDATE" or event == "PLAYER_LEVEL_UP" then R.OnXP()
  elseif event == "SKILL_LINES_CHANGED" then R.OnSkills()
  elseif event == "CHAT_MSG_SYSTEM" then R.OnSystem((...))
  elseif event == "QUEST_TURNED_IN" then R.OnQuestTurnedIn((...))
  elseif event == "ZONE_CHANGED_NEW_AREA" then R.OnZone()
  elseif event == "PLAYER_REGEN_DISABLED" then R.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then R.OnCombat(false)
  elseif event == "BANKFRAME_OPENED" then R.OnBankOpen()
  elseif event == "BANKFRAME_CLOSED" then R.OnBankClose()
  elseif event == "UI_INFO_MESSAGE" then R.OnInfo(...)
  elseif event == "PLAYER_CONTROL_LOST" then after(1, function() R.OnTaxi(true) end)
  elseif event == "PLAYER_CONTROL_GAINED" then R.OnTaxi(false)
  elseif CTX_EVENTS[event] then
    local c = CTX_EVENTS[event]
    if event == "TRADE_SHOW" then
      local who = str(call(UnitName, "NPC"))
      session.tradeWith = who
    elseif event == "QUEST_COMPLETE" then
      session.questTitle = str(call(GetTitleText))
    end
    -- a closing window may still move items: count them before the window stops explaining them
    if not c[2] then R.OnBags(); R.OnMoney() end
    R.SetCtx(c[1], c[2])
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(R.OnEvent, ...)
  if not ok and R.debug then say("error: " .. tostring(err)) end
end)
