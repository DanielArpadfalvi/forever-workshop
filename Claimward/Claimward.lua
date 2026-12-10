-- Claimward: guards your quest reward choice.
-- WoW: Forever players keep losing quest rewards to a dialog bug: the turn-in window shows one choice instead of three
-- (or shows "Retrieving item information"), and completing the quest gives the wrong item for good.
-- * Claimward remembers each quest's reward choices when you accept it and from your quest log (and, account-wide,
--   what your other characters of the same class saw).
-- * When the turn-in window shows fewer choices than that, it covers the Complete button and says which rewards are
--   missing. Closing the window and talking to the quest giver again brought them back for some players. "Complete anyway"
--   is always one confirmed click away.
-- * After every turn-in it checks that the reward item and the gold really arrived, and keeps a receipt you can
--   copy into a support ticket.
-- Out-of-combat quest, item and money APIs only: no combat log, nothing sent, nothing automated.
Claimward = {}
local C = Claimward
C.VERSION = "0.1.1"
C.MAX_RECEIPTS = 60
C.EXPECT_DAYS = 90        -- a remembered quest that never came back is forgotten after this many days
C.LOAD_WAIT = 10          -- seconds to wait for "Retrieving item information" before calling a reward unloaded
C.RECHECK = 0.5           -- seconds between re-reads while rewards load
C.LOAD_NOTICE = 2         -- rewards still loading after this long get the panel (before: only the cover)
C.FINISH_WAIT = 2.5       -- seconds after the turn-in before checking what arrived
C.CONFIRM_WINDOW = 5      -- seconds the "click again" of Complete anyway stays armed
C.SCAN_DELAY = 2          -- quest log changes are read this long after the last one
C.SCAN_GAP = 20           -- and never more often than this
C.MAX_ITEMS = 12          -- reward rows read per list

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v then return v end end
C.isSecret, C.str, C.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
C.call = call

local db, me
local session = { combat = false, detail = {}, cur = nil, scanPending = false, scanDirty = false, retries = {} }
C.session = session

local function now() return (time and time()) or 0 end
local function clockNow() return (GetTime and num(GetTime())) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffe0b060Claimward:|r " .. msg) end end
C.say = say
function C.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
C.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
C.plural = plural

-- Formatting ------------------------------------------------------------------------------------------------------------
function C.Money(c)
  c = math.floor(math.abs(num(c) or 0))
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "c" end
  return table.concat(out, " ")
end

-- Strip colours and hyperlinks: "[Eye of the Beast]".
function C.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
  return s
end

local function stamp(t) return (date and t and date("%Y-%m-%d %H:%M", t)) or "" end
C.stamp = stamp

function C.IdFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("item:(%d+)"))
end

-- Item name from the client cache (nil while it is still loading).
function C.ItemName(id)
  id = num(id)
  if not id then return nil end
  local I = C_Item
  local n
  if I and I.GetItemNameByID then n = str(call(I.GetItemNameByID, id)) end
  if not n and I and I.GetItemInfo then n = str((call(I.GetItemInfo, id))) end
  if not n and GetItemInfo then n = str((call(GetItemInfo, id))) end
  return n
end

function C.RequestItem(id)
  id = num(id)
  if not id then return end
  if C_Item and C_Item.RequestLoadItemDataByID then call(C_Item.RequestLoadItemDataByID, id)
  elseif GetItemInfo then call(GetItemInfo, id) end
end

-- Items of one kind in your bags (not the bank). nil when the client cannot say (unknown is not zero).
function C.CountItem(id)
  id = num(id)
  if not id then return nil end
  local n
  if C_Item and C_Item.GetItemCount then n = num(call(C_Item.GetItemCount, id)) end
  if not n and GetItemCount then n = num(call(GetItemCount, id)) end
  return n
end

local function money() return num(call(GetMoney)) end

-- "Eye of the Beast (13968)" or "an item still loading".
function C.EntryLabel(e)
  if not e then return "?" end
  local name = e.name or C.ItemName(e.id)
  if name and e.id then return name .. " (" .. e.id .. ")" end
  if name then return name end
  if e.id then return "item " .. e.id end
  return "an item that never loaded"
end

function C.ListLabels(list, sep)
  local out = {}
  for _, e in ipairs(list or {}) do out[#out + 1] = C.EntryLabel(e) end
  return table.concat(out, sep or ", ")
end

-- Reward lists ------------------------------------------------------------------------------------------------------------
-- An entry: { id = itemID, name = "Eye of the Beast", n = 1, link = "|cff...", loading = true while the name is unknown }.
local function makeEntry(name, count, id, link)
  name, link = str(name), str(link)
  id = num(id) or C.IdFromLink(link)
  if not name and link then
    local plain = C.Plain(link):match("^%[(.*)%]$")
    if plain and plain ~= "" then name = plain end
  end
  if not name and id then name = C.ItemName(id) end
  if not id and not name then return { loading = true, n = 1 } end
  return { id = id, name = name, n = math.max(1, math.floor(num(count) or 1)), link = link, loading = (name == nil) or nil }
end
C.MakeEntry = makeEntry

-- The open quest window: kind "choice" (pick one) or "reward" (always given).
function C.ReadOffer(kind)
  local n = num(call(kind == "choice" and GetNumQuestChoices or GetNumQuestRewards)) or 0
  local out = {}
  for i = 1, math.min(math.max(0, math.floor(n)), C.MAX_ITEMS) do
    local name, _, count, _, _, id = call(GetQuestItemInfo, kind, i)
    out[#out + 1] = makeEntry(name, count, id, call(GetQuestItemLink, kind, i))
  end
  return out
end

-- Index in the quest log for a quest ID (nil when it is not there).
function C.LogIndex(qid)
  qid = num(qid)
  if not qid then return nil end
  local Q = C_QuestLog
  if Q and Q.GetLogIndexForQuestID then
    local i = num(call(Q.GetLogIndexForQuestID, qid))
    if i and i > 0 then return i end
    return nil
  end
  if GetQuestLogIndexByID then
    local i = num(call(GetQuestLogIndexByID, qid))
    if i and i > 0 then return i end
  end
  return nil
end

-- Every quest in the log: { { id = questID, title = "..." }, ... }.
function C.LogQuests()
  local out = {}
  local Q = C_QuestLog
  if Q and Q.GetNumQuestLogEntries and Q.GetInfo then
    local n = num((call(Q.GetNumQuestLogEntries))) or 0
    for i = 1, math.min(n, 200) do
      local info = call(Q.GetInfo, i)
      if type(info) == "table" and not info.isHeader then
        local id = num(info.questID)
        if id and id > 0 then out[#out + 1] = { id = id, title = str(info.title), index = i } end
      end
    end
    return out
  end
  if GetNumQuestLogEntries and GetQuestLogTitle then
    local n = num((call(GetNumQuestLogEntries))) or 0
    for i = 1, math.min(n, 200) do
      local title, _, _, isHeader, _, _, _, id = call(GetQuestLogTitle, i)
      id = num(id)
      if not isHeader and id and id > 0 then out[#out + 1] = { id = id, title = str(title), index = i } end
    end
  end
  return out
end

-- Reads the rewards the quest log lists for a quest. The log reads the selected quest, so the selection is put back.
function C.ReadLog(qid)
  qid = num(qid)
  local idx = C.LogIndex(qid)
  if not idx then return nil end
  local Q = C_QuestLog
  local restore
  if Q and Q.SetSelectedQuest then
    local prev = num(call(Q.GetSelectedQuest))
    call(Q.SetSelectedQuest, qid)
    restore = function() if prev and prev ~= qid then call(Q.SetSelectedQuest, prev) end end   -- 0: nothing was selected
  elseif SelectQuestLogEntry then
    local prev = num(call(GetQuestLogSelection))
    call(SelectQuestLogEntry, idx)
    restore = function() if prev and prev ~= idx then call(SelectQuestLogEntry, prev) end end
  else
    return nil
  end
  local out = { choices = {}, rewards = {} }
  local nc = num(call(GetNumQuestLogChoices, qid, true)) or 0
  for i = 1, math.min(math.max(0, math.floor(nc)), C.MAX_ITEMS) do
    local name, _, count, _, _, id = call(GetQuestLogChoiceInfo, i, qid)
    out.choices[#out.choices + 1] = makeEntry(name, count, id, call(GetQuestLogItemLink, "choice", i, qid))
  end
  local nr = num(call(GetNumQuestLogRewards, qid)) or 0
  for i = 1, math.min(math.max(0, math.floor(nr)), C.MAX_ITEMS) do
    local name, _, count, _, _, id = call(GetQuestLogRewardInfo, i, qid)
    out.rewards[#out.rewards + 1] = makeEntry(name, count, id, call(GetQuestLogItemLink, "reward", i, qid))
  end
  out.money = num(call(GetQuestLogRewardMoney, qid))
  restore()
  return out
end

-- Matching ----------------------------------------------------------------------------------------------------------------
local function key(e)
  if type(e) ~= "table" then return nil end
  if num(e.id) then return "i" .. e.id end
  if str(e.name) then return "n" .. e.name:lower() end
  return nil
end
C.Key = key

-- Stored copies: only what is needed later (no links with colour codes beyond the plain one).
local function slim(e) return { id = num(e.id), name = str(e.name), n = num(e.n) or 1 } end

-- Union of two lists by item: a buggy (shorter) view never shrinks what was seen. Unnamed entries count by position.
function C.Union(a, b)
  local out, seen = {}, {}
  local unnamedA, unnamedB = 0, 0
  for _, e in ipairs(a or {}) do
    local k = key(e)
    if k then
      if not seen[k] then seen[k] = #out + 1; out[#out + 1] = slim(e)
      elseif not out[seen[k]].name and str(e.name) then out[seen[k]].name = e.name end
    else unnamedA = unnamedA + 1 end
  end
  for _, e in ipairs(b or {}) do
    local k = key(e)
    if k then
      if not seen[k] then seen[k] = #out + 1; out[#out + 1] = slim(e)
      elseif not out[seen[k]].name and str(e.name) then out[seen[k]].name = e.name end
    else unnamedB = unnamedB + 1 end
  end
  -- an item known by id in one list and by name only in the other is one item
  for i = #out, 1, -1 do
    local e = out[i]
    if not e.id and e.name then
      for j, o in ipairs(out) do
        if j ~= i and o.id and o.name and o.name:lower() == e.name:lower() then table.remove(out, i); break end
      end
    end
  end
  -- entries without id and name (still loading when seen) only matter if they make the list longer
  local named = #out
  local la, lb = #(a or {}), #(b or {})
  local longest = math.max(la, lb)
  for _ = 1, math.max(0, longest - named, 0) do out[#out + 1] = { n = 1 } end
  return out
end

-- Remember: own expectation per character (hard evidence) and class knowledge account-wide.
function C.Remember(qid, title, data, src)
  qid = num(qid)
  if not (me and qid and type(data) == "table") then return end
  local choices, rewards = data.choices or {}, data.rewards or {}
  local e = me.expect[qid]
  if not e then
    e = { choices = {}, rewards = {}, t = now(), src = src }
    me.expect[qid] = e
  end
  e.title = str(title) or e.title
  e.choices = C.Union(e.choices, choices)
  e.rewards = C.Union(e.rewards, rewards)
  if num(data.money) and data.money > (e.money or 0) then e.money = data.money end
  e.t = now()
  e.srcs = e.srcs or {}
  if src then e.srcs[src] = true end
  C.Learn(qid, title, choices)
end

function C.Learn(qid, title, choices)
  if not (db and db.opts.learn) then return end
  qid = num(qid)
  if not qid or type(choices) ~= "table" or #choices == 0 then return end
  local cls = C.MyClass()
  if not cls then return end
  local k = db.known[qid] or {}
  db.known[qid] = k
  k.title = str(title) or k.title
  local rec = k[cls] or { choices = {} }
  rec.choices = C.Union(rec.choices, choices)
  rec.t = now()
  k[cls] = rec
end

function C.MyClass()
  local _, cls = call(UnitClass, "player")
  return str(cls)
end

-- What should the turn-in window show? { choices, rewards, money, hard = own or same-class evidence, sources, soft }.
function C.Expected(qid)
  qid = num(qid)
  if not qid or not me then return nil end
  local own = me.expect[qid]
  local cls = C.MyClass()
  local k = db and db.known[qid]
  local mine = k and cls and k[cls]
  if not own and not mine then
    -- other classes only: a hint, never a block (rewards can differ by class)
    if k then
      local best, bestCls
      for c, rec in pairs(k) do
        if type(rec) == "table" and type(rec.choices) == "table" and (not best or #rec.choices > #best) then best, bestCls = rec.choices, c end
      end
      if best and #best > 0 then return { choices = {}, rewards = {}, hard = false, sources = {}, soft = { class = bestCls, choices = best } } end
    end
    return nil
  end
  local exp = { choices = {}, rewards = {}, hard = true, sources = {} }
  if own then
    exp.choices = C.Union(exp.choices, own.choices)
    exp.rewards = C.Union(exp.rewards, own.rewards)
    exp.money = own.money
    for s in pairs(own.srcs or {}) do exp.sources[s] = true end
    if own.src then exp.sources[own.src] = true end
    exp.title = own.title
  end
  if mine then
    exp.choices = C.Union(exp.choices, mine.choices)
    exp.sources.class = true
  end
  exp.title = exp.title or (k and k.title)
  return exp
end

-- Compare what the window shows with what was expected.
-- state: "ok", "missing" (an expected reward is not in the window), "loading" (a shown reward has no data yet),
--        "unloaded" (still loading after the wait), "soft" (another class saw more; a note only), "none" (nothing known).
function C.Compare(exp, choices, rewards, waited)
  choices, rewards = choices or {}, rewards or {}
  local v = { state = "ok", missing = {}, missingRewards = {}, unnamedMissing = 0, loadingCount = 0 }
  for _, e in ipairs(choices) do if e.loading then v.loadingCount = v.loadingCount + 1 end end
  for _, e in ipairs(rewards) do if e.loading then v.loadingCount = v.loadingCount + 1 end end
  local shown = {}
  for _, e in ipairs(choices) do local k = key(e); if k then shown[k] = true end end
  for _, e in ipairs(rewards) do local k = key(e); if k then shown[k] = true end end
  -- a shown entry known only by name still matches an expected one with id and the same name
  local shownNames = {}
  for _, e in ipairs(choices) do if str(e.name) then shownNames[e.name:lower()] = true end end
  for _, e in ipairs(rewards) do if str(e.name) then shownNames[e.name:lower()] = true end end
  local function isShown(e)
    local k = key(e)
    if k and shown[k] then return true end
    if str(e.name) and shownNames[e.name:lower()] then return true end
    return false
  end
  if exp and (#(exp.choices or {}) > 0 or #(exp.rewards or {}) > 0) then
    local unnamed = 0
    for _, e in ipairs(exp.choices or {}) do
      if key(e) then
        if not isShown(e) then v.missing[#v.missing + 1] = e end
      else unnamed = unnamed + 1 end
    end
    for _, e in ipairs(exp.rewards or {}) do
      if key(e) and not isShown(e) then v.missingRewards[#v.missingRewards + 1] = e end
    end
    -- unnamed expected choices: count them against shown choices that matched nothing expected
    if unnamed > 0 then
      local extra = 0
      for _, e in ipairs(choices) do
        local matched = false
        for _, x in ipairs(exp.choices) do if key(x) and (key(x) == key(e) or (str(x.name) and str(e.name) and x.name:lower() == e.name:lower())) then matched = true end end
        if not matched then extra = extra + 1 end
      end
      if extra < unnamed then v.unnamedMissing = unnamed - extra end
    end
    if exp.hard then
      if #v.missing > 0 or #v.missingRewards > 0 or v.unnamedMissing > 0 then v.state = "missing" end
    elseif #v.missing > 0 then v.state = "soft" end
  elseif exp and exp.soft then
    local m = {}
    for _, e in ipairs(exp.soft.choices) do if key(e) and not isShown(e) then m[#m + 1] = e end end
    if #m > 0 then v.state, v.missing, v.softClass = "soft", m, exp.soft.class end
  else
    v.state = "none"
  end
  if exp and not exp.hard and exp.soft and v.state == "soft" then v.softClass = exp.soft.class end
  if v.state ~= "missing" and v.loadingCount > 0 then v.state = waited and "unloaded" or "loading" end
  return v
end

-- Does this state stop the Complete button?
function C.Blocks(state) return state == "missing" or state == "loading" or state == "unloaded" end

-- The turn-in window ----------------------------------------------------------------------------------------------------
local function snapshotCounts(cur)
  local counts = {}
  -- false: the count could not be read (it is read again later, and never taken as 0)
  local function add(list) for _, e in ipairs(list or {}) do if e.id and not counts[e.id] then counts[e.id] = C.CountItem(e.id) or false end end end
  add(cur.choices); add(cur.rewards)
  if cur.exp then add(cur.exp.choices); add(cur.exp.rewards) end
  return counts
end

function C.ReadWindow(cur)
  cur.choices = C.ReadOffer("choice")
  cur.rewards = C.ReadOffer("reward")
  cur.money = num(call(GetRewardMoney)) or cur.money
  for _, e in ipairs(cur.choices) do if e.loading and e.id then C.RequestItem(e.id) end end
  for _, e in ipairs(cur.rewards) do if e.loading and e.id then C.RequestItem(e.id) end end
end

function C.Evaluate(cur)
  local waited = (clockNow() - (cur.opened or 0)) >= C.LOAD_WAIT
  cur.v = C.Compare(cur.exp, cur.choices, cur.rewards, waited)
  return cur.v
end

function C.OnQuestComplete()
  if not me then return end
  local qid = num(call(GetQuestID))
  if qid and qid <= 0 then qid = nil end
  -- the client can send this again for the same open window: read it again instead of counting a new try
  local open = session.cur
  if open and not open.turned and not open.closed and open.qid == qid then
    C.Recheck(open)
    return open
  end
  local cur = {
    qid = qid, title = str(call(GetTitleText)), npc = str(call(UnitName, "npc")) or str(call(UnitName, "questnpc")),
    zone = str(call(GetRealZoneText)) or str(call(GetZoneText)), t = now(), opened = clockNow(), blocked = false,
  }
  if qid then
    session.retries[qid] = (session.retries[qid] or 0) + 1
    cur.tries = session.retries[qid]
    -- the quest is still in the log: its reward list there is evidence too
    local log = C.ReadLog(qid)
    if log then C.Remember(qid, cur.title, log, "log") end
  end
  C.ReadWindow(cur)
  cur.exp = C.Expected(qid)
  cur.before = snapshotCounts(cur)
  cur.moneyBefore = money()
  session.cur = cur
  C.Evaluate(cur)
  -- the window is evidence as well: a correct full list teaches the other characters of this class
  if qid and cur.v.state ~= "missing" and #cur.choices > 0 then C.Learn(qid, cur.title, cur.choices) end
  C.Decide(cur, true)
  if cur.v.state == "loading" then C.ScheduleRecheck(cur) end
  return cur
end

-- Show, block or just note what was found. first: the window just opened (sound and chat only then).
function C.Decide(cur, first)
  if not cur or not cur.v then return end
  local state = cur.v.state
  local problem = C.Blocks(state)
  if C.Paused() then cur.blocked = false; return end
  if inCombat() then
    -- nothing new is covered or shown in combat; a cover that was already there stays (judged again after the fight)
    if first and problem then say(C.ChatLine(cur)) end
    return
  end
  cur.blocked = problem and db.opts.block and not cur.override or false
  -- most rewards load within a second: only the Complete button is covered at first, the panel waits
  local quietLoading = state == "loading" and (clockNow() - (cur.opened or 0)) < C.LOAD_NOTICE
  if (problem or state == "soft") and not quietLoading then
    -- shown (or told) once per state: a panel you closed stays closed until something changes
    if cur.toldState ~= state then
      cur.toldState = state
      if db.opts.auto and C.ShowGuard then C.ShowGuard(cur) else say(C.ChatLine(cur)) end
      if (state == "missing" or state == "unloaded") and db.opts.sound and PlaySound then
        call(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959)
      end
    end
  elseif not problem then
    cur.toldState = nil
    if C.HideGuard then C.HideGuard() end
  end
  C.Changed("guard")
end

function C.ScheduleRecheck(cur)
  if cur.recheckPending then return end
  cur.recheckPending = true
  after(C.RECHECK, function()
    cur.recheckPending = false
    if session.cur ~= cur or cur.turned or cur.closed then return end
    C.Recheck(cur)
  end)
end

-- Item data arrived (or a timer): read the window again.
function C.Recheck(cur)
  cur = cur or session.cur
  if not cur or cur.turned or cur.closed then return end
  C.ReadWindow(cur)
  local before = cur.v and cur.v.state
  C.Evaluate(cur)
  if cur.qid and cur.v.state ~= "missing" and #cur.choices > 0 then C.Learn(cur.qid, cur.title, cur.choices) end
  for _, list in ipairs({ cur.choices, cur.rewards }) do
    for _, e in ipairs(list) do if e.id and not cur.before[e.id] then cur.before[e.id] = C.CountItem(e.id) or false end end
  end
  if cur.v.state ~= before or C.Blocks(cur.v.state) then C.Decide(cur, false) end
  if cur.v.state == "loading" then C.ScheduleRecheck(cur) end
end

-- "Complete anyway": the first click arms, a second click within a few seconds unblocks.
function C.Override(cur)
  cur = cur or session.cur
  if not cur then return false end
  local t = clockNow()
  if cur.armed and t - cur.armed <= C.CONFIRM_WINDOW then
    cur.override, cur.blocked, cur.armed = true, false, nil
    C.Changed("guard")
    return true
  end
  cur.armed = t
  C.Changed("guard")
  return false
end

-- "Close and talk again": closes the quest window; the quest giver's next window is checked afresh.
function C.Retry()
  local cur = session.cur
  if cur then cur.retried = true end
  if CloseQuest then call(CloseQuest) end
end

function C.OnQuestFinished()
  local cur = session.cur
  if C.HideGuard then C.HideGuard() end
  if cur and not cur.turned then
    cur.closed, cur.closedAt = true, clockNow()
    session.last = cur          -- the turn-in event can come just after the window closed
    session.cur = nil
  end
  C.Changed("guard")
end

-- Turned in: wait a moment, then check what arrived.
function C.OnTurnedIn(qid, xp, moneyReward)
  qid = num(qid)
  if not me or not qid then return end
  local cur = session.cur
  if cur and cur.qid ~= qid then cur = nil end
  if not cur and session.last and session.last.qid == qid and clockNow() - (session.last.closedAt or 0) <= 5 then
    cur = session.last
  end
  session.last = nil
  if not cur then
    -- turned in without the window we watched (an addon or an auto pop-up): only a remembered quest matters
    local exp = C.Expected(qid)
    local e = me.expect[qid]
    me.expect[qid] = nil
    session.retries[qid] = nil
    if not (exp and exp.hard and #exp.choices >= 2) then return end
    cur = { qid = qid, title = exp.title, t = now(), exp = exp, choices = nil, rewards = nil, unseen = true,
      v = { state = "none", missing = {}, missingRewards = {}, unnamedMissing = 0, loadingCount = 0 } }
    cur.before = snapshotCounts(cur)
    cur.moneyBefore = money()
    if e and e.money then cur.money = e.money end
  end
  cur.turned = true
  cur.whileBlocked = cur.blocked and not cur.override or nil
  cur.moneyEvent = num(moneyReward)
  cur.xp = num(xp)
  if session.cur == cur then session.cur = nil end
  me.expect[qid] = nil
  session.retries[qid] = nil
  if C.HideGuard then C.HideGuard() end
  if cur.unseen then
    -- nothing to compare against what arrived before the turn-in: record what is expected
    C.Finish(cur)
  else
    after(C.FINISH_WAIT, function() C.Finish(cur) end)
  end
end

-- Build the receipt: what was expected, shown and received.
function C.Finish(cur)
  if cur.finished then return end
  cur.finished = true
  local r = {
    t = cur.t, qid = cur.qid, title = cur.title, npc = cur.npc, zone = cur.zone, tries = cur.tries,
    char = C.CharLine(), state = cur.v and cur.v.state or "none",
    expected = cur.exp and cur.exp.choices and #cur.exp.choices > 0 and C.SlimList(cur.exp.choices) or nil,
    expectedRewards = cur.exp and cur.exp.rewards and #cur.exp.rewards > 0 and C.SlimList(cur.exp.rewards) or nil,
    sources = cur.exp and cur.exp.sources and C.Keys(cur.exp.sources) or nil,
    shown = cur.choices and C.SlimList(cur.choices) or nil, shownRewards = cur.rewards and C.SlimList(cur.rewards) or nil,
    missing = cur.v and #cur.v.missing > 0 and C.SlimList(cur.v.missing) or nil,
    override = cur.override or nil, whileBlocked = cur.whileBlocked, unseen = cur.unseen, flags = {},
  }
  -- what arrived
  local got, unknown = {}, {}
  if cur.before and not cur.unseen then
    for id, was in pairs(cur.before) do
      local c = num(was) and C.CountItem(id)
      if c then
        local d = c - was
        if d > 0 then got[#got + 1] = { id = id, n = d, name = C.ItemName(id) } end
      else
        unknown[id] = true   -- the count could not be read before or after: that is not "nothing arrived"
      end
    end
    table.sort(got, function(a, b) return a.id < b.id end)
  end
  r.received = got
  local function gotId(id) for _, g in ipairs(got) do if g.id == id then return g.n end end return 0 end
  local function known(id) return cur.before ~= nil and cur.before[id] ~= nil and not unknown[id] end
  if not cur.unseen then
    -- the item you picked (or the only one) should be in the bags now
    local choiceIds, anyChoice, anyUnknown = 0, false, false
    for _, e in ipairs(cur.choices or {}) do
      if e.id then
        choiceIds = choiceIds + 1
        if gotId(e.id) > 0 then anyChoice = true end
        if not known(e.id) then anyUnknown = true end
      end
    end
    if choiceIds > 0 and not anyChoice and not anyUnknown then r.flags[#r.flags + 1] = "nochoice" end
    for _, e in ipairs(cur.rewards or {}) do
      if e.id and known(e.id) and gotId(e.id) < (e.n or 1) then
        r.notReceived = r.notReceived or {}
        r.notReceived[#r.notReceived + 1] = slim(e)
      end
    end
    if r.notReceived then r.flags[#r.flags + 1] = "reward" end
    -- gold: the turn-in event says what the server paid; the window said what it would
    local expectMoney = cur.money
    local paid = cur.moneyEvent
    local m = money()
    if cur.moneyBefore and m then r.moneyGot = m - cur.moneyBefore end
    r.moneyExpected = expectMoney
    if expectMoney and expectMoney > 0 then
      if (paid and paid < expectMoney) or (r.moneyGot and r.moneyGot < expectMoney) then r.flags[#r.flags + 1] = "money" end
    end
  end
  if r.state == "missing" then table.insert(r.flags, 1, "missing") end
  if r.state == "unloaded" then table.insert(r.flags, 1, "unloaded") end
  if cur.unseen then r.flags[#r.flags + 1] = "unseen" end
  r.problem = #r.flags > 0 and not (#r.flags == 1 and r.flags[1] == "unseen") or nil
  -- keep receipts for quests with choices and for every problem
  local keep = r.problem or (r.expected and #r.expected >= 2) or (r.shown and #r.shown >= 2) or cur.unseen
  if keep then
    table.insert(me.receipts, 1, r)
    while #me.receipts > C.MAX_RECEIPTS do table.remove(me.receipts) end
  end
  if r.problem and not C.Paused() then
    if inCombat() then session.pendingSay = C.ReceiptLine(r) else say(C.ReceiptLine(r)) end
  end
  C.Changed("receipt")
  return r
end

function C.SlimList(list)
  local out = {}
  for _, e in ipairs(list or {}) do out[#out + 1] = slim(e) end
  return out
end
function C.Keys(t)
  local out = {}
  for k in pairs(t or {}) do out[#out + 1] = k end
  table.sort(out)
  return out
end

function C.CharLine()
  local name = str(call(UnitName, "player")) or "?"
  local realm = str(call(GetRealmName))
  local cls = str((call(UnitClass, "player"))) or ""
  local lvl = num(call(UnitLevel, "player"))
  return name .. (realm and (" - " .. realm) or "") .. " (" .. cls .. (lvl and (", level " .. lvl) or "") .. ")"
end

-- Text ------------------------------------------------------------------------------------------------------------------
local SOURCE_LABEL = { offer = "when you accepted it", log = "in your quest log", class = "on your other characters of this class" }
function C.SourceText(sources)
  local out = {}
  for _, s in ipairs(sources or {}) do if SOURCE_LABEL[s] then out[#out + 1] = SOURCE_LABEL[s] end end
  if #out == 0 then return "earlier" end
  return table.concat(out, ", ")
end

function C.QuestName(cur)
  local t = cur.title or (cur.qid and ("quest " .. cur.qid)) or "this quest"
  return t
end

-- One line for chat about the open window.
function C.ChatLine(cur)
  local v = cur.v
  local q = C.QuestName(cur)
  if v.state == "missing" then
    local m = #v.missing > 0 and C.ListLabels(v.missing) or (#v.missingRewards > 0 and C.ListLabels(v.missingRewards))
      or plural(v.unnamedMissing, "reward")
    return string.format("%s: the window is missing %s. Close it and talk to the quest giver again before you complete.", q, m)
  elseif v.state == "loading" then
    local what = v.loadingCount == 1 and "1 reward is" or (v.loadingCount .. " rewards are")
    return string.format("%s: %s still loading (\"Retrieving item information\"). Wait a moment before you complete.", q, what)
  elseif v.state == "unloaded" then
    return string.format("%s: a reward never loaded. Some players lost such rewards: close the window and talk again, or relog.", q)
  elseif v.state == "soft" then
    return string.format("%s: your %s saw %s too (rewards can differ by class).", q, C.ClassName(v.softClass), C.ListLabels(v.missing))
  end
  return q .. ": rewards look complete."
end

function C.ClassName(cls)
  if not cls then return "other character" end
  local t = LOCALIZED_CLASS_NAMES_MALE
  local n = type(t) == "table" and str(t[cls])
  return (n or (cls:sub(1, 1) .. cls:sub(2):lower())) .. " characters"
end

local FLAG_TEXT = {
  missing = "rewards were missing from the window", unloaded = "a reward never loaded",
  nochoice = "the chosen reward did not arrive", reward = "a reward item did not arrive",
  money = "less gold than promised", unseen = "turned in without a window to check",
}
function C.FlagText(r)
  local out = {}
  for _, f in ipairs(r.flags or {}) do out[#out + 1] = FLAG_TEXT[f] or f end
  return table.concat(out, "; ")
end

function C.ReceiptLine(r)
  local q = r.title or ("quest " .. tostring(r.qid))
  if not r.problem then return q .. ": all fine." end
  return string.format("%s: %s. /claim ticket gives text for a support ticket.", q, C.FlagText(r))
end

-- Plain text for a support ticket.
function C.TicketText(r)
  if not r then return "No receipt yet." end
  local L = {}
  L[#L + 1] = "Quest reward problem - WoW: Forever"
  L[#L + 1] = "Character: " .. (r.char or "?")
  L[#L + 1] = "Time: " .. stamp(r.t) .. " (my local time)"
  L[#L + 1] = "Quest: " .. (r.title or "?") .. (r.qid and (" (quest ID " .. r.qid .. ")") or "")
    .. (r.npc and (", turned in at " .. r.npc) or "") .. (r.zone and (", " .. r.zone) or "")
  if r.expected then
    L[#L + 1] = "Reward choices listed earlier (" .. C.SourceText(r.sources) .. "): " .. C.ListLabels(r.expected)
  end
  if r.shown then
    L[#L + 1] = "Choices shown in the turn-in window: " .. (#r.shown > 0 and C.ListLabels(r.shown) or "none")
  end
  if r.shownRewards and #r.shownRewards > 0 then L[#L + 1] = "Fixed rewards shown: " .. C.ListLabels(r.shownRewards) end
  if r.missing then L[#L + 1] = "Missing from the window: " .. C.ListLabels(r.missing) end
  if r.notReceived then L[#L + 1] = "Shown but not received: " .. C.ListLabels(r.notReceived) end
  if r.received and #r.received > 0 then
    local g = {}
    for _, e in ipairs(r.received) do g[#g + 1] = C.EntryLabel(e) .. (e.n and e.n > 1 and (" x" .. e.n) or "") end
    L[#L + 1] = "Received: " .. table.concat(g, ", ")
  elseif not r.unseen then
    L[#L + 1] = "Received: no reward item"
  end
  if r.moneyExpected and r.moneyExpected > 0 then
    L[#L + 1] = "Gold: promised " .. C.Money(r.moneyExpected) .. ", received " .. (r.moneyGot and C.Money(math.max(0, r.moneyGot)) or "unknown")
  end
  if (r.tries or 1) > 1 then L[#L + 1] = string.format("I opened the turn-in window %d times.", r.tries) end
  if r.override then L[#L + 1] = "I completed the quest knowing rewards were missing." end
  if r.whileBlocked then L[#L + 1] = "The quest was completed while the window still showed rewards missing (another addon or key binding)." end
  if r.unseen then L[#L + 1] = "The quest was turned in without a window my addon could check." end
  if r.problem then
    L[#L + 1] = "Problem: " .. C.FlagText(r) .. "."
    L[#L + 1] = "Request: please grant the intended reward or let me exchange it."
  end
  L[#L + 1] = "(Recorded on my computer by the Claimward addon.)"
  return table.concat(L, "\n")
end

-- The newest receipt with a problem, else the newest.
function C.LatestReceipt()
  for _, r in ipairs(me.receipts) do if r.problem then return r end end
  return me.receipts[1]
end

-- Quest log check -------------------------------------------------------------------------------------------------------
-- Rows for the log: { id, title, choices, loading = entries still unknown to the client }.
function C.LogRows()
  local rows = {}
  for _, q in ipairs(C.LogQuests()) do
    local e = me.expect[q.id]
    local exp = C.Expected(q.id)
    local choices = exp and exp.choices or (e and e.choices) or {}
    local loading = 0
    for _, x in ipairs(choices) do if not x.name and not C.ItemName(x.id) then loading = loading + 1 end end
    if exp and exp.rewards then for _, x in ipairs(exp.rewards) do if not x.name and not C.ItemName(x.id) then loading = loading + 1 end end end
    rows[#rows + 1] = { id = q.id, title = q.title or (e and e.title), choices = choices, loading = loading,
      complete = C.IsComplete(q.id), hard = exp and exp.hard }
  end
  table.sort(rows, function(a, b)
    if (a.complete and 1 or 0) ~= (b.complete and 1 or 0) then return a.complete and true or false end
    if #a.choices ~= #b.choices then return #a.choices > #b.choices end
    return (a.title or "") < (b.title or "")
  end)
  return rows
end

function C.IsComplete(qid)
  if C_QuestLog and C_QuestLog.IsComplete then return call(C_QuestLog.IsComplete, qid) == true end
  local idx = C.LogIndex(qid)
  if idx and GetQuestLogTitle then
    local _, _, _, _, _, done = call(GetQuestLogTitle, idx)
    return done == 1 or done == true
  end
  return false
end

-- Does a remembered quest need another look in the log? (new, or entries the client had not loaded yet)
function C.NeedsRead(qid)
  local e = me.expect[qid]
  if not e then return true end
  if e.logT == nil then return true end
  for _, list in ipairs({ e.choices, e.rewards }) do
    for _, x in ipairs(list or {}) do if not x.id or not x.name then return true end end
  end
  return false
end

-- Reads the quests in the log (out of combat) and remembers their reward lists. Only new quests and quests whose
-- rewards were still loading are read again, so the frequent log updates stay cheap. force: read every quest.
function C.ScanLog(force)
  if not me then return 0 end
  if inCombat() then session.scanDirty = true; return 0 end
  local n = 0
  for _, q in ipairs(C.LogQuests()) do
    if force or C.NeedsRead(q.id) then
      local log = C.ReadLog(q.id)
      if log then
        if #log.choices > 0 or #log.rewards > 0 or (log.money or 0) > 0 then
          C.Remember(q.id, q.title, log, "log")
          n = n + 1
        end
        local e = me.expect[q.id]
        if not e then
          -- nothing to guard: note that it was read, so it is not read on every log update
          e = { choices = {}, rewards = {}, t = now(), title = q.title, srcs = {} }
          me.expect[q.id] = e
        end
        e.logT = now()
      end
    end
  end
  session.scanDirty = false
  session.lastScan = clockNow()
  return n
end

function C.ScheduleScan()
  if session.scanPending then return end
  session.scanPending = true
  -- at most one read every SCAN_GAP seconds, however often the log changes
  local delay = C.SCAN_DELAY
  if session.lastScan and clockNow() - session.lastScan < C.SCAN_GAP then delay = C.SCAN_GAP - (clockNow() - session.lastScan) end
  after(delay, function()
    session.scanPending = false
    C.ScanLog()
  end)
end

-- The quest giver's offer before you accept: kept until you accept.
function C.OnQuestDetail()
  if not me then return end
  local qid = num(call(GetQuestID))
  if not qid or qid <= 0 then return end
  session.detail[qid] = { title = str(call(GetTitleText)), choices = C.ReadOffer("choice"), rewards = C.ReadOffer("reward"),
    money = num(call(GetRewardMoney)) }
  for _, e in ipairs(session.detail[qid].choices) do if e.loading and e.id then C.RequestItem(e.id) end end
end

-- QUEST_ACCEPTED: classic sends (logIndex, questID), the 12.x client (questID).
function C.OnQuestAccepted(a, b)
  if not me then return end
  local qid = num(b) or num(a)
  if not qid then return end
  local d = session.detail[qid]
  if d then
    C.Remember(qid, d.title, d, "offer")
    session.detail[qid] = nil
  end
  after(1, function()
    if inCombat() then session.scanDirty = true; return end
    local log = C.ReadLog(qid)
    if log then C.Remember(qid, d and d.title, log, "log") end
  end)
end

-- Item data arrived: names for remembered entries, and a re-check of an open window.
function C.OnItemInfo(id)
  id = num(id)
  if session.cur and not session.cur.turned then C.Recheck(session.cur) end
  if not id or not me then return end
  local name
  for _, e in pairs(me.expect) do
    for _, list in ipairs({ e.choices, e.rewards }) do
      for _, x in ipairs(list or {}) do
        if x.id == id and not x.name then name = name or C.ItemName(id); x.name = name end
      end
    end
  end
end

function C.Prune()
  local cut = now() - C.EXPECT_DAYS * 86400
  for qid, e in pairs(me.expect) do
    if type(e) ~= "table" or type(e.choices) ~= "table" or (num(e.t) or 0) < cut then me.expect[qid] = nil end
  end
end

-- Status and sample -----------------------------------------------------------------------------------------------------
function C.StatusLine()
  local n, withChoices = 0, 0
  for _, e in pairs(me.expect) do
    if #e.choices > 0 or #e.rewards > 0 then n = n + 1 end
    if #e.choices >= 2 then withChoices = withChoices + 1 end
  end
  local problems = 0
  for _, r in ipairs(me.receipts) do if r.problem then problems = problems + 1 end end
  local known = 0
  for _ in pairs(db.known) do known = known + 1 end
  local parts = {
    string.format("watching %s (%d with a choice)", plural(n, "quest"), withChoices),
    plural(#me.receipts, "receipt") .. (problems > 0 and (", " .. problems .. " with a problem") or ""),
    plural(known, "quest") .. " known account-wide",
    "block " .. (db.opts.block and "on" or "off"),
  }
  if C.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, ", ") .. "."
end

function C.Sample()
  local exp = { choices = { { id = 13968, name = "Eye of the Beast" }, { id = 13966, name = "Mark of Tyranny" },
    { id = 13965, name = "Blackhand's Breadth" } }, rewards = {}, hard = true, sources = { offer = true, log = true } }
  local cur = { sample = true, qid = 4974, title = "For the Horde!", npc = "Thrall", t = now(), opened = clockNow(), exp = exp,
    choices = { { id = 13966, name = "Mark of Tyranny", n = 1 } }, rewards = {}, before = {} }
  cur.v = C.Compare(exp, cur.choices, cur.rewards)
  return cur
end

-- Changes and init ------------------------------------------------------------------------------------------------------
local listeners = {}
function C.OnChange(fn) listeners[#listeners + 1] = fn end
function C.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

C.DEFAULTS = { auto = true, block = true, sound = true, learn = true }

local function validList(l)
  if type(l) ~= "table" then return {} end
  local out = {}
  for _, e in ipairs(l) do if type(e) == "table" then out[#out + 1] = { id = num(e.id), name = str(e.name), n = num(e.n) or 1 } end end
  return out
end

-- A saved receipt rebuilt from checked fields (nil when it is not a receipt).
local FLAGS = { missing = true, unloaded = true, nochoice = true, reward = true, money = true, unseen = true }
function C.CleanReceipt(r)
  if type(r) ~= "table" or type(r.flags) ~= "table" then return nil end
  local function list(l) if type(l) == "table" then return validList(l) end end
  local c = {
    t = num(r.t), qid = num(r.qid), title = str(r.title), npc = str(r.npc), zone = str(r.zone), tries = num(r.tries),
    char = str(r.char), state = str(r.state) or "none", expected = list(r.expected), expectedRewards = list(r.expectedRewards),
    shown = list(r.shown), shownRewards = list(r.shownRewards), missing = list(r.missing), notReceived = list(r.notReceived),
    received = list(r.received) or {}, moneyGot = num(r.moneyGot), moneyExpected = num(r.moneyExpected),
    override = r.override == true or nil, whileBlocked = r.whileBlocked == true or nil, unseen = r.unseen == true or nil,
    problem = r.problem == true or nil, flags = {},
  }
  for _, f in ipairs(r.flags) do if FLAGS[f] then c.flags[#c.flags + 1] = f end end
  if type(r.sources) == "table" then
    c.sources = {}
    for _, s in ipairs(r.sources) do if type(s) == "string" then c.sources[#c.sources + 1] = s end end
  end
  return c
end

function C.Init()
  ClaimwardDB = type(ClaimwardDB) == "table" and ClaimwardDB or {}
  db = ClaimwardDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(C.DEFAULTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  db.known = type(db.known) == "table" and db.known or {}
  for qid, k in pairs(db.known) do
    if type(qid) ~= "number" or type(k) ~= "table" then db.known[qid] = nil
    else
      for cls, rec in pairs(k) do
        if cls ~= "title" then
          if type(rec) ~= "table" then k[cls] = nil else rec.choices = validList(rec.choices) end
        end
      end
    end
  end
  ClaimwardCharDB = type(ClaimwardCharDB) == "table" and ClaimwardCharDB or {}
  me = ClaimwardCharDB
  me.expect = type(me.expect) == "table" and me.expect or {}
  for qid, e in pairs(me.expect) do
    if type(qid) ~= "number" or type(e) ~= "table" then me.expect[qid] = nil
    else e.choices, e.rewards = validList(e.choices), validList(e.rewards) end
  end
  local oldReceipts = type(me.receipts) == "table" and me.receipts or {}
  me.receipts = {}
  for _, r in ipairs(oldReceipts) do
    local clean = C.CleanReceipt(r)
    if clean and #me.receipts < C.MAX_RECEIPTS then me.receipts[#me.receipts + 1] = clean end
  end
  for _, k in pairs(db.known) do if type(k.title) ~= "string" then k.title = nil end end
  for _, e in pairs(me.expect) do
    if type(e.title) ~= "string" then e.title = nil end
    if type(e.money) ~= "number" then e.money = nil end
    if type(e.srcs) ~= "table" then e.srcs = nil end
    if type(e.src) ~= "string" then e.src = nil end
  end
  C.Prune()
  C.db, C.me = db, me
end

function C.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if C.HideAll then C.HideAll() end
    say("paused on this character: the Complete button is not guarded and nothing shows by itself. /claim on to resume.")
  else
    say("on: quest rewards are guarded again.")
  end
  C.Changed("paused")
end

function C.OnCombat(on)
  session.combat = on
  if on then
    if C.HideForCombat then C.HideForCombat() end
  else
    if session.scanDirty then C.ScheduleScan() end
    -- a turn-in window still open after the fight: judge it again (cover and panel follow the current state)
    local cur = session.cur
    if cur and not cur.turned and not cur.closed and cur.v then C.Decide(cur, false) end
    if session.pendingSay then local m = session.pendingSay; session.pendingSay = nil; if not C.Paused() then say(m) end end
  end
end

-- Slash -----------------------------------------------------------------------------------------------------------------
C.HELP = {
  "/claim - open the window (quests in your log and receipts)",
  "/claim check - quests in your log with reward choices, and rewards still loading",
  "/claim last [n] - the last receipts in chat   /claim ticket [n] - support ticket text (default: newest problem)",
  "/claim test - show a sample guard (nothing is stored)   /claim status",
  "/claim block on|off - cover the Complete button when rewards are missing (off: warning only)",
  "/claim auto on|off - the warning panel (off: one chat line)   /claim sound on|off",
  "/claim learn on|off - share reward lists between your characters of the same class",
  "/claim forget <questID> - forget a quest's remembered rewards (if Blizzard changed them)",
  "/claim off | on - pause or resume on this character   /claim clear - delete this character's receipts",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function C.Slash(input)
  if not me then return end
  local cmd, arg = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd, arg = (cmd or ""):lower(), (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then C.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then C.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(C.HELP) do say(l) end
  elseif cmd == "" and C.Paused() then say("paused - /claim on to resume")
  elseif cmd == "" or cmd == "show" then
    if C.Toggle then C.Toggle() else say(C.StatusLine()) end
  elseif cmd == "status" then say(C.StatusLine())
  elseif cmd == "check" then C.CheckCommand()
  elseif cmd == "last" or cmd == "receipts" then
    local n = math.max(1, math.min(20, tonumber(arg) or 5))
    if #me.receipts == 0 then say("no receipts yet: they are kept for quests with a reward choice and for every problem."); return end
    for i = 1, math.min(n, #me.receipts) do
      local r = me.receipts[i]
      say(string.format("%d. %s %s", i, stamp(r.t), C.ReceiptLine(r)))
    end
  elseif cmd == "ticket" or cmd == "report" then
    local i = tonumber(arg)
    local r = i and me.receipts[i] or (not i and C.LatestReceipt())
    if not r then say("no receipt" .. (i and (" #" .. i) or " yet") .. "."); return end
    if not (C.ShowTicket and C.ShowTicket(r)) then for line in C.TicketText(r):gmatch("[^\n]+") do say(line) end end
  elseif cmd == "test" then
    if C.Paused() then say("paused - /claim on to resume"); return end
    if inCombat() then say("after combat."); return end
    local cur = C.Sample()
    if not (C.ShowGuard and db.opts.auto and C.ShowGuard(cur)) then say("sample: " .. C.ChatLine(cur)) end
  elseif cmd == "block" or cmd == "auto" or cmd == "sound" or cmd == "learn" then
    db.opts[cmd] = onOff(arg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if session.cur and not session.cur.turned then C.Decide(session.cur, false) end
    C.Changed("opts")
  elseif cmd == "forget" then
    local qid = tonumber(arg)
    if not qid then say("usage: /claim forget <questID>"); return end
    local had = me.expect[qid] ~= nil or db.known[qid] ~= nil
    me.expect[qid], db.known[qid] = nil, nil
    say(had and ("forgot the rewards of quest " .. qid .. ".") or ("nothing remembered for quest " .. qid .. "."))
    C.Changed("forget")
  elseif cmd == "clear" then
    local n = #me.receipts
    for i = n, 1, -1 do me.receipts[i] = nil end
    say("deleted " .. plural(n, "receipt") .. ".")
    C.Changed("clear")
  else
    for _, l in ipairs(C.HELP) do say(l) end
  end
end

function C.CheckCommand()
  if inCombat() then say("after combat."); return end
  C.ScanLog()
  local rows = C.LogRows()
  local shown = 0
  for _, r in ipairs(rows) do
    if #r.choices >= 2 or r.loading > 0 then
      shown = shown + 1
      local line = (r.title or ("quest " .. r.id)) .. ": " .. plural(#r.choices, "choice")
      if r.loading > 0 then line = line .. " |cffff7060(" .. plural(r.loading, "reward") .. " still loading: wait or relog before you turn it in)|r" end
      if r.complete then line = line .. " - ready to turn in" end
      say(line)
    end
  end
  if shown == 0 then say(#rows > 0 and "no quest in your log offers a reward choice." or "your quest log is empty.") end
end

-- "/claim" only if no other addon uses it; "/claimward" always.
function C.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "CLAIMWARD" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function C.RegisterSlash(claim)
  SLASH_CLAIMWARD1 = "/claimward"
  if claim and SLASH_CLAIMWARD2 == nil and not C.SlashTaken("/claim") then SLASH_CLAIMWARD2 = "/claim" end
  SlashCmdList.CLAIMWARD = C.Slash
end

-- Event frame -----------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
C.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "QUEST_DETAIL",
  "QUEST_ACCEPTED", "QUEST_COMPLETE", "QUEST_FINISHED", "QUEST_TURNED_IN", "QUEST_LOG_UPDATE", "QUEST_ITEM_UPDATE",
  "GET_ITEM_INFO_RECEIVED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function C.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Claimward" then return end
    C.Init()
    C.RegisterSlash()
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    C.RegisterSlash(true)   -- every addon is loaded now: claim /claim if it is still free
    after(5, C.ScanLog)
  elseif event == "PLAYER_REGEN_DISABLED" then C.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then C.OnCombat(false)
  elseif event == "QUEST_DETAIL" then C.OnQuestDetail()
  elseif event == "QUEST_ACCEPTED" then C.OnQuestAccepted(...)
  elseif event == "QUEST_COMPLETE" then C.OnQuestComplete()
  elseif event == "QUEST_FINISHED" then C.OnQuestFinished()
  elseif event == "QUEST_TURNED_IN" then C.OnTurnedIn(...)
  elseif event == "QUEST_LOG_UPDATE" then C.ScheduleScan()
  elseif event == "QUEST_ITEM_UPDATE" then if session.cur then C.Recheck(session.cur) end
  elseif event == "GET_ITEM_INFO_RECEIVED" then C.OnItemInfo((...))
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(C.OnEvent, ...)
  if not ok and C.debug then say("error: " .. tostring(err)) end
end)
