-- Quest items (from Tallywise): what every quest in your log needs per item, against what you carry (and own with
-- the bank), with an item several quests share counted once. Two quests that both ask for 10 Linen Cloth both show
-- "10/10" with only 10 in your bags; Everwise names the shortfall, and at a turn-in says which other quest loses
-- progress or its usable quest item. Read-only; a quest log that has not loaded is "unknown", never "nothing needed".
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, call, api, isSecret = EW.str, EW.num, EW.call, EW.api, EW.isSecret

local M = EW:RegisterModule({ id = "tally", name = "Quest items", tab = "level", order = 20, standalone = { "Tallywise" } })
if not M then return end
M.MAX_LOG = 200          -- quest log rows read at most
M.MAX_OBJ = 12           -- objectives per quest
M.MAX_REQ = 12           -- required items per turn-in window
M.DEBOUNCE = 0.5         -- log / bag changes are read this long after the last one
M.MIN_GAP = 1            -- and never more often than this
M.MAX_MUTE = 200
M.MAX_TEXT = 80
M.LOGIN_GRACE = 30       -- after login a still-loading log becomes the baseline after this many seconds anyway

local session = {}
M.session = session
M.snap = { quests = {}, byId = {}, loading = 0 }
M.groups, M.list = {}, {}

local function plural(n, w) return EW.Plural(n, w) end
local function trim(s) return (s:gsub("%s+", " "):match("^%s*(.-)%s*$")) end
local function clock() return EW.Now() end

-- Text -----------------------------------------------------------------------------------------------------------------
function M.Norm(s)
  s = str(s)
  if not s then return nil end
  s = trim(EW.Plain(s)):lower()
  if s == "" then return nil end
  return s
end

-- "Retrieving item information" (or an empty name) means the client has not loaded the item yet: unknown.
function M.IsLoadingText(s)
  s = str(s)
  if not s then return true end
  local r = rawget(_G, "RETRIEVING_ITEM_INFO")
  if type(r) == "string" and not isSecret(r) and r ~= "" and s:find(r, 1, true) then return true end
  return s:lower():find("retrieving item information", 1, true) ~= nil
end

local TAILS = { optional = true, complete = true, completed = true }
-- Objective text -> name, have, need, loading. Classic "Linen Cloth: 3/10", 12.x "3/10 Linen Cloth". API numbers win.
function M.ParseObjective(text, fulfilled, required)
  local have, need = num(fulfilled), num(required)
  local t = str(text)
  if not t then return nil, have, need, true end
  t = trim(EW.Plain(t))
  local tail = t:match("%s*%((%a+)%)$")
  if tail and TAILS[tail:lower()] then t = trim(t:gsub("%s*%(%a+%)$", "")) end
  local name, a, b = t:match("^(.-)%s*:%s*(%d+)%s*/%s*(%d+)$")
  if not name then a, b, name = t:match("^(%d+)%s*/%s*(%d+)%s+(.+)$") end
  if not name then
    a, b = t:match("^(%d+)%s*/%s*(%d+)$")
    if a then name = "" end
  end
  if name then have, need = have or tonumber(a), need or tonumber(b) else name = t end
  name = trim(name or "")
  if name == "" or M.IsLoadingText(name) then return nil, have, need, true end
  return name, have, need, false
end

function M.IdFromLink(link)
  local s = str(link)
  return s and tonumber(s:match("item:(%d+)")) or nil
end
function M.NameFromLink(link)
  local s = str(link)
  if not s then return nil end
  local n = EW.Plain(s):match("%[(.-)%]")
  if n and n ~= "" and not M.IsLoadingText(n) then return n end
end
function M.ItemName(id)
  id = num(id)
  if not id then return nil end
  local n = str(call(api("C_Item", "GetItemNameByID"), id))
  if not n then n = str((call(api("C_Item", "GetItemInfo"), id))) end
  if n and M.IsLoadingText(n) then n = nil end
  return n
end
function M.RequestItem(id)
  id = num(id)
  if not id then return end
  local req = api("C_Item", "RequestLoadItemDataByID")
  if req then call(req, id) else call(api("C_Item", "GetItemInfo"), id) end
end

-- Count in the bags (bank = true: bags and bank). nil when the client cannot say.
function M.Count(item, bank)
  if item == nil or isSecret(item) then return nil end
  local n = num(call(api("C_Item", "GetItemCount"), item, bank and true or nil))
  if n and n >= 0 then return math.floor(n) end
end

-- Quest log --------------------------------------------------------------------------------------------------------------
function M.LogRows()
  local out = {}
  local Q = rawget(_G, "C_QuestLog")
  if type(Q) == "table" and Q.GetNumQuestLogEntries and Q.GetInfo then
    local n = num((call(Q.GetNumQuestLogEntries))) or 0
    for i = 1, math.min(n, M.MAX_LOG) do
      local info = call(Q.GetInfo, i)
      if type(info) == "table" and info.isHeader ~= true and info.isHidden ~= true then
        local id = num(info.questID)
        if id and id > 0 then
          out[#out + 1] = { id = id, title = str(info.title), index = i, complete = Q.IsComplete and call(Q.IsComplete, id) == true or false }
        end
      end
    end
    return out
  end
  local count, title = api(nil, "GetNumQuestLogEntries"), api(nil, "GetQuestLogTitle")
  if count and title then
    local n = num((call(count))) or 0
    for i = 1, math.min(n, M.MAX_LOG) do
      local t, _, _, isHeader, _, isComplete, _, id = call(title, i)
      id = num(id)
      if isHeader ~= true and isHeader ~= 1 and id and id > 0 then
        out[#out + 1] = { id = id, title = str(t), index = i, complete = (isComplete == 1 or isComplete == true) }
      end
    end
  end
  return out
end

local function readObjectives(row)
  local raw = {}
  local Q = rawget(_G, "C_QuestLog")
  if type(Q) == "table" and Q.GetQuestObjectives then
    local list = call(Q.GetQuestObjectives, row.id)
    if type(list) == "table" and not isSecret(list) then
      for j = 1, math.min(#list, M.MAX_OBJ) do
        local o = list[j]
        if type(o) == "table" and not isSecret(o) and str(o.type) == "item" then raw[#raw + 1] = { o.text, o.numFulfilled, o.numRequired, j } end
      end
    end
    return raw
  end
  local n = num(call(api(nil, "GetNumQuestLeaderBoards"), row.index)) or 0
  local info, board = api(nil, "GetQuestObjectiveInfo"), api(nil, "GetQuestLogLeaderBoard")
  for j = 1, math.min(math.max(0, math.floor(n)), M.MAX_OBJ) do
    if info then
      local text, kind, _, ful, req = call(info, row.id, j, false)
      if str(kind) == "item" then raw[#raw + 1] = { text, ful, req, j } end
    elseif board then
      local text, kind = call(board, j, row.index)
      if str(kind) == "item" then raw[#raw + 1] = { text, nil, nil, j } end
    end
  end
  return raw
end

local function readSpecial(row)
  local f = api(nil, "GetQuestLogSpecialItemInfo")
  if not f then return nil end
  local link = str(call(f, row.index))
  if not link then return nil end
  local id = M.IdFromLink(link)
  local name = M.NameFromLink(link) or M.ItemName(id)
  if not (id or name) then return nil end
  return { id = id, name = name, key = M.Norm(name) }
end

-- One pass over the log. Objectives the client has not loaded are counted in snap.loading (unknown, never "0").
function M.ReadLog()
  local snap = { quests = {}, byId = {}, loading = 0, t = clock() }
  -- a quest just turned in can still be listed for a moment: it consumes nothing any more, so it is skipped
  local gone, still = session.turnedIn, {}
  for _, row in ipairs(M.LogRows()) do
    if gone[row.id] then still[row.id] = true else
      local q = { id = row.id, title = row.title, index = row.index, complete = row.complete, objs = {} }
      for _, r in ipairs(readObjectives(row)) do
        local name, have, need, loading = M.ParseObjective(r[1], r[2], r[3])
        if loading then
          snap.loading = snap.loading + 1
        elseif name and need and need > 0 then
          need = math.floor(need)
          have = math.max(0, math.min(need, math.floor(have or 0)))
          q.objs[#q.objs + 1] = { name = name, key = M.Norm(name), have = have, need = need, j = r[4] }
        end
      end
      q.special = readSpecial(row)
      snap.quests[#snap.quests + 1] = q
      snap.byId[q.id] = q
    end
  end
  for id in pairs(gone) do if not still[id] then gone[id] = nil end end
  return snap
end

-- Groups: one per item across the log --------------------------------------------------------------------------------
-- state: "trap" (short, a quest shows done), "short", "unsure" (every quest shows done, bag count unknown), "ok", "single"
local STATE_ORDER = { trap = 1, short = 2, unsure = 3, ok = 4, single = 5 }
M.STATE_ORDER = STATE_ORDER

function M.Settle(g, countFn, ownFn)
  local total, minOpen, maxHave, qs, nq = 0, nil, 0, {}, 0
  for _, u in ipairs(g.uses) do
    total = total + u.need
    if u.have < u.need then minOpen = minOpen and math.min(minOpen, u.have) or u.have end
    if u.have > maxHave then maxHave = u.have end
    if u.qid == nil or not qs[u.qid] then nq = nq + 1; if u.qid ~= nil then qs[u.qid] = true end end
  end
  g.total, g.nq, g.capped, g.beyond = total, nq, minOpen == nil, nil
  if minOpen then
    -- a quest that is not full counts the bags: they hold at least that many. A larger bag count wins (some quests
    -- count only what you looted after accepting); a smaller one is an uncached name, not news.
    g.bag, g.exact = minOpen, true
    local c = countFn and countFn(g) or nil
    if c and c > minOpen then g.bag, g.beyond = c, true end
  else
    local c = countFn and countFn(g) or nil
    if c and c >= maxHave then g.bag, g.exact = c, true else g.bag, g.exact = maxHave, false end
  end
  g.short = math.max(0, total - g.bag)
  local done = 0
  for _, u in ipairs(g.uses) do if u.have >= u.need then done = done + 1 end end
  g.looksDone = done
  g.shared = nq >= 2
  if not g.shared then g.state = "single"
  elseif g.short == 0 then g.state = "ok"
  elseif not g.exact then g.state = "unsure"
  elseif done > 0 then g.state = "trap"
  else g.state = "short" end
  -- with the bank: what you own, when it is more than you carry
  g.owned = nil
  if g.short > 0 and ownFn then
    local o = ownFn(g)
    if o and o > g.bag then g.owned = o end
  end
  return g
end

local function countGroup(g)
  if g.id then local c = M.Count(g.id); if c then return c end end
  return M.Count(g.name)
end
local function ownGroup(g)
  if g.id then local c = M.Count(g.id, true); if c then return c end end
  return M.Count(g.name, true)
end
M.CountGroup, M.OwnGroup = countGroup, ownGroup

function M.BuildGroups(snap, countFn, ownFn)
  local by = {}
  for _, q in ipairs(snap.quests or {}) do
    for _, o in ipairs(q.objs) do
      if o.key then
        local g = by[o.key]
        if not g then g = { key = o.key, name = o.name, uses = {} }; by[o.key] = g end
        g.uses[#g.uses + 1] = { qid = q.id, title = q.title, have = o.have, need = o.need, j = o.j }
      end
    end
  end
  -- a quest's own usable item tells the item ID for its name
  for _, q in ipairs(snap.quests or {}) do
    if q.special and q.special.key and by[q.special.key] and not by[q.special.key].id then by[q.special.key].id = q.special.id end
  end
  for _, g in pairs(by) do M.Settle(g, countFn or countGroup, ownFn or ownGroup) end
  return by
end

function M.Muted(key) return key ~= nil and M.g ~= nil and M.g.mute[key] == true end

function M.SortedShared(groups, all)
  local out = {}
  for _, g in pairs(groups or {}) do if (g.shared or all) and not M.Muted(g.key) then out[#out + 1] = g end end
  table.sort(out, function(a, b)
    local sa, sb = STATE_ORDER[a.state] or 9, STATE_ORDER[b.state] or 9
    if sa ~= sb then return sa < sb end
    return a.key < b.key
  end)
  return out
end

-- Turn-in prediction ---------------------------------------------------------------------------------------------------
-- What turning in quest qid takes (its item objectives, plus the window's required items) and what other quests lose.
-- extra: { { key, name, id, n } } from the quest window. effect: { kind = "drop"|"special", item, qid, title, from, to,
-- need, wasDone, maybe }
function M.Predict(qid, extra, snap, groups)
  snap, groups = snap or M.snap, groups or M.groups
  qid = num(qid)
  local q = qid and snap.byId and snap.byId[qid]
  local takes, order = {}, {}
  local function take(key, name, id)
    if not key then return end
    local t = takes[key]
    if not t then t = { key = key, name = name, n = 0, id = id }; takes[key] = t; order[#order + 1] = key end
    t.name, t.id = t.name or name, t.id or id
    return t
  end
  -- the window's required items are what the hand-in really takes; two rows of one item add up
  local winN = {}
  for _, e in ipairs(extra or {}) do
    if e.key then winN[e.key] = (winN[e.key] or 0) + math.max(1, math.floor(num(e.n) or 1)) end
  end
  if q then
    local per = {}
    for _, o in ipairs(q.objs) do per[o.key] = (per[o.key] or 0) + o.need end
    for _, o in ipairs(q.objs) do local t = take(o.key, o.name); if t then t.n = winN[o.key] or per[o.key] end end
  end
  for _, e in ipairs(extra or {}) do local t = take(e.key, e.name, num(e.id)); if t then t.n = winN[e.key] end end
  local pred = { qid = qid, title = q and q.title, takes = {}, effects = {} }
  for _, key in ipairs(order) do
    local t = takes[key]
    pred.takes[#pred.takes + 1] = t
    local g = groups[key]
    local bag, exact
    if g then
      bag, exact = g.bag, g.exact
      if not exact and t.id then local c = M.Count(t.id); if c and c >= bag then bag, exact = c, true end end
    else
      bag = (t.id and M.Count(t.id)) or M.Count(t.name)
      exact = bag ~= nil
      bag = bag or t.n
    end
    local left = math.max(0, bag - t.n)
    if g then
      for _, u in ipairs(g.uses) do
        if u.qid ~= qid then
          local to = math.min(left, u.need)
          if to < u.have then
            pred.effects[#pred.effects + 1] = { kind = "drop", item = g.name, key = key, qid = u.qid, title = u.title,
              from = u.have, to = to, need = u.need, wasDone = u.have >= u.need, maybe = not exact or nil }
          end
        end
      end
    end
    for _, o in ipairs(snap.quests or {}) do
      local s = o.special
      if o.id ~= qid and s and (s.key == key or (s.id and t.id and s.id == t.id)) then
        local have, sure = bag, exact
        if s.id then local c = M.Count(s.id); if c then have, sure = c, true end end
        if have - t.n < 1 then
          pred.effects[#pred.effects + 1] = { kind = "special", item = s.name or t.name, key = key, qid = o.id, title = o.title, maybe = not sure or nil }
        end
      end
    end
  end
  return pred
end

function M.Visible(effects)
  local out = {}
  for _, e in ipairs(effects or {}) do if not M.Muted(e.key) then out[#out + 1] = e end end
  return out
end

local function qname(title, qid) return title or (qid and ("quest " .. qid)) or "a quest" end
M.QName = qname

function M.EffectLine(e)
  local q = qname(e.title, e.qid)
  local may = e.maybe and "may " or ""
  if e.kind == "special" then return string.format("%s %slose its quest item %s, and you may not get it back.", q, may, e.item or "?") end
  local line = string.format("%s %sdrop%s to %d/%d %s", q, may, e.maybe and "" or "s", e.to, e.need, e.item or "?")
  if e.wasDone then line = line .. " (no longer complete)" end
  return line .. "."
end

function M.ChatLine(pred)
  local effects = M.Visible(pred.effects)
  if #effects == 0 then return qname(pred.title, pred.qid) .. ": no other quest loses anything." end
  local parts = {}
  for _, e in ipairs(effects) do parts[#parts + 1] = M.EffectLine(e) end
  return string.format("Turning in %s: %s", qname(pred.title, pred.qid), table.concat(parts, " "))
end

function M.QuestsNeed(n) return plural(n, "quest") .. (n == 1 and " needs" or " need") end

function M.GroupLine(g)
  local have = g.exact and tostring(g.bag) or ("at least " .. g.bag)
  local head = string.format("%s: %s %d, you carry %s", g.name, M.QuestsNeed(g.nq or #g.uses), g.total, have)
  local own = g.owned and string.format(" (%d with the bank)", g.owned) or ""
  if g.state == "ok" then return head .. " - enough for all." end
  if g.state == "unsure" then return head .. " - every quest shows done; the bag count is unknown, so check before you turn one in." end
  if g.state == "single" then return head .. own .. (g.short > 0 and (" - " .. g.short .. " to go.") or " - done.") end
  local line = head .. own .. " - " .. g.short .. " short"
  if g.state == "trap" then line = line .. " (" .. (g.looksDone == #g.uses and "all look" or (g.looksDone .. " look")) .. " done)" end
  return line .. "."
end

-- Rebuild and alerts -----------------------------------------------------------------------------------------------------
local function qidSet(g) local s = {}; for _, u in ipairs(g.uses) do s[u.qid] = true end; return s end
local function sameSet(a, b)
  for k in pairs(a) do if not b[k] then return false end end
  for k in pairs(b) do if not a[k] then return false end end
  return true
end

-- Compares the groups from before this change with the new ones. "trap": an item became short while a quest shows
-- done. "enough": a short item became enough with the same quests, only when nothing was loading on either side.
function M.Alerts(prev, groups, allowEnough)
  local out = {}
  for key, g in pairs(groups) do
    local p = prev[key]
    if g.shared and not M.Muted(key) then
      if g.state == "trap" and (not p or p.state ~= "trap") then out[#out + 1] = { kind = "trap", g = g }
      elseif allowEnough and g.state == "ok" and p and (p.state == "short" or p.state == "trap") and sameSet(qidSet(p), qidSet(g)) then
        out[#out + 1] = { kind = "enough", g = g }
      end
    end
  end
  table.sort(out, function(a, b) return a.g.key < b.g.key end)
  return out
end

function M.AlertLine(a)
  local g = a.g
  if a.kind == "enough" then return string.format("%s: now enough for all %d quests (%d).", g.name, g.nq or #g.uses, g.total) end
  local names, seen = {}, {}
  for _, u in ipairs(g.uses) do
    if not (u.qid and seen[u.qid]) then names[#names + 1] = qname(u.title, u.qid) end
    if u.qid then seen[u.qid] = true end
  end
  return string.format("%s looks done, but %s %d and you carry %d: %d short. (%s)", g.name, M.QuestsNeed(g.nq or #g.uses),
    g.total, g.bag, g.short, table.concat(names, ", "))
end

-- Reads the log and rebuilds the groups. Out of combat only (in combat it waits). silent: no alerts.
function M.Rebuild(silent)
  if not M.enabled then return false end
  if EW:InCombat() then session.dirty = true; return false end
  session.dirty = false
  session.last = clock()
  local snap = M.ReadLog()
  local groups = M.BuildGroups(snap)
  local prev, prevBase, prevLoaded = M.groups, session.baseline, session.loaded
  M.snap, M.groups = snap, groups
  M.list = M.SortedShared(groups, M.g.opts.all)
  session.needBags = false
  for _, g in pairs(groups) do if g.shared and (g.capped or g.beyond) then session.needBags = true end end
  local nowLoaded = snap.loading == 0
  if prevBase and not silent and M.g.opts.alert then
    for _, a in ipairs(M.Alerts(prev, groups, prevLoaded and nowLoaded)) do
      EW:Notify("tally", a.kind .. ":" .. a.g.key, M.AlertLine(a))
    end
  end
  -- the first read after the log arrived is the baseline: nothing before it is compared (no alerts at login)
  session.baseline = session.baseline or (session.logSeen and (nowLoaded or clock() >= (session.loginAt or 0) + M.LOGIN_GRACE)) or false
  session.loaded = nowLoaded
  EW:Changed("tally")
  if session.win then M.EvaluateWindow() end
  return true
end

function M.Schedule()
  if not M.enabled then return end
  local delay = M.DEBOUNCE
  if session.last and clock() - session.last < M.MIN_GAP then delay = math.max(delay, M.MIN_GAP - (clock() - session.last)) end
  if EW:Pending("tally:rebuild") then return end
  EW:After("tally:rebuild", delay, function() M.Rebuild() end)
end

-- The quest window -------------------------------------------------------------------------------------------------------
function M.ReadRequired()
  local out, loading = {}, 0
  local n = num(call(api(nil, "GetNumQuestItems"))) or 0
  local info, linkf = api(nil, "GetQuestItemInfo"), api(nil, "GetQuestItemLink")
  for i = 1, math.min(math.max(0, math.floor(n)), M.MAX_REQ) do
    local name, _, count = call(info, "required", i)
    local link = call(linkf, "required", i)
    local id = M.IdFromLink(link)
    name = str(name)
    if name and M.IsLoadingText(name) then name = nil end
    name = name or M.NameFromLink(link) or M.ItemName(id)
    if name then out[#out + 1] = { key = M.Norm(name), name = name, id = id, n = math.max(1, math.floor(num(count) or 1)) }
    else loading = loading + 1; if id then M.RequestItem(id) end end
  end
  return out, loading
end

function M.QuestIdByTitle(title)
  title = str(title)
  if not title then return nil end
  local found
  for _, q in ipairs(M.snap.quests or {}) do
    if q.title == title then
      if found then return nil end
      found = q.id
    end
  end
  return found
end

-- QUEST_PROGRESS shows the items you hand in; QUEST_COMPLETE the rewards (and may no longer list them).
function M.OnWindow(kind)
  local title = str(call(api(nil, "GetTitleText")))
  local qid = num(call(api(nil, "GetQuestID")))
  if qid and qid <= 0 then qid = nil end
  qid = qid or M.QuestIdByTitle(title)
  local win = session.win
  if not (win and win.qid == qid and qid) then
    win = { qid = qid, title = title, required = {}, loading = 0 }
    session.win = win
  end
  local req, loading = M.ReadRequired()
  if #req > 0 or kind == "progress" then win.required, win.loading = req, loading end
  if not session.last or (clock() - session.last) > M.MIN_GAP or session.dirty then
    M.Rebuild()   -- calls EvaluateWindow
  else
    M.EvaluateWindow()
  end
end

-- One notice per window and loss; the same loss is not repeated while the window is open.
function M.EvaluateWindow()
  local win = session.win
  if not win or not M.g.opts.turnin then return end
  win.pred = M.Predict(win.qid, win.required)
  win.pred.title = win.title or win.pred.title
  local effects = M.Visible(win.pred.effects)
  if #effects == 0 then win.told = nil; return end
  local sig = {}
  for _, e in ipairs(effects) do sig[#sig + 1] = e.kind .. e.qid .. ":" .. (e.to or "") end
  sig = table.concat(sig, ",")
  if win.told == sig then return end
  win.told = sig
  EW:Notify("tally", "turnin:" .. tostring(win.qid or win.title), M.ChatLine(win.pred), "high")
end

-- A closed window's warning may be said again the next time the window opens (one notice per window, as in
-- Tallywise), so the core's 10-minute de-duplication is lifted for its key.
function M.OnWindowClosed()
  local win = session.win
  if win and win.told then EW.seen["tally:turnin:" .. tostring(win.qid or win.title)] = nil end
  session.win = nil
end

-- QUEST_PROGRESS -> QUEST_COMPLETE -> QUEST_TURNED_IN: once handed in, the window predicts nothing more, and the
-- quest consumes nothing any more though the log may list it a moment longer.
function M.OnTurnedIn(qid)
  qid = num(qid)
  if not qid then return end
  session.turnedIn[qid] = true
  local win = session.win
  if win and (win.qid == qid or win.qid == nil) then M.OnWindowClosed() end
end

function M.OnItemInfo()
  local win = session.win
  if win and (win.loading or 0) > 0 then
    local req, loading = M.ReadRequired()
    if #req > 0 then win.required, win.loading = req, loading end
    M.EvaluateWindow()
  end
  if (M.snap.loading or 0) > 0 then M.Schedule() end
end

function M.FindQuests(text)
  text = str(text)
  if not text then return {} end
  local id = tonumber(text)
  local out, exact = {}, {}
  local low = trim(text):lower()
  for _, q in ipairs(M.snap.quests or {}) do
    if (id and q.id == id) or (not id and q.title and q.title:lower():find(low, 1, true)) then out[#out + 1] = q end
    if not id and q.title and q.title:lower() == low then exact[#exact + 1] = q end
  end
  if #exact > 0 then return exact end   -- a full title wins over titles that merely contain it
  return out
end

function M.Counts()
  local c = { shared = 0, trap = 0, short = 0, unsure = 0, ok = 0 }
  for _, g in pairs(M.groups) do
    if g.shared and not M.Muted(g.key) then
      c.shared = c.shared + 1
      if c[g.state] then c[g.state] = c[g.state] + 1 end
    end
  end
  return c
end

-- Saved data ----------------------------------------------------------------------------------------------------------
M.DEFAULTS = { alert = true, turnin = true, all = false }
function M:Sanitize(kind, old)
  if kind ~= "global" then return {} end
  old = old or {}
  local o = type(old.opts) == "table" and old.opts or {}
  local out = { opts = {}, mute = {} }
  for k, v in pairs(M.DEFAULTS) do if type(o[k]) == "boolean" then out.opts[k] = o[k] else out.opts[k] = v end end
  local n = 0
  for k, v in pairs(type(old.mute) == "table" and old.mute or {}) do
    if n >= M.MAX_MUTE then break end
    local key = type(k) == "string" and M.Norm(EW.Cut(k, M.MAX_TEXT)) or nil
    if key and v == true and not out.mute[key] then out.mute[key] = true; n = n + 1 end
  end
  return out
end

-- Lifecycle -------------------------------------------------------------------------------------------------------------
function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  session.turnedIn, session.logSeen, session.baseline, session.loaded = {}, false, false, false
  M.snap, M.groups, M.list = { quests = {}, byId = {}, loading = 0 }, {}, {}
  EW:On("QUEST_LOG_UPDATE", M, function()
    if not session.logSeen then
      session.logSeen = true
      EW:After("tally:first", 1, function() M.Rebuild(true) end)   -- the first complete log is the baseline
    else
      M.Schedule()
    end
  end)
  EW:On("QUEST_ACCEPTED", M, function(_, _, ...)
    -- a repeatable quest taken again counts again (12.x: questID; classic: questLogIndex, questID)
    for i = 1, math.min(select("#", ...), 2) do local id = num((select(i, ...))); if id then session.turnedIn[id] = nil end end
    if session.logSeen then M.Schedule() end
  end)
  EW:On("QUEST_REMOVED", M, function() if session.logSeen then M.Schedule() end end)
  EW:On("QUEST_TURNED_IN", M, function(_, _, qid) M.OnTurnedIn(qid); if session.logSeen then M.Schedule() end end)
  -- objective counts follow the bags through QUEST_LOG_UPDATE; bags matter only for items every quest shows full
  EW:On("BAG_UPDATE_DELAYED", M, function() if session.logSeen and session.needBags then M.Schedule() end end)
  EW:On("QUEST_PROGRESS", M, function() M.OnWindow("progress") end)
  EW:On("QUEST_COMPLETE", M, function() M.OnWindow("complete") end)
  for _, e in ipairs({ "QUEST_FINISHED", "QUEST_DETAIL", "QUEST_GREETING" }) do EW:On(e, M, function() M.OnWindowClosed() end) end
  EW:On("QUEST_ITEM_UPDATE", M, function() M.OnItemInfo() end)
  EW:On("GET_ITEM_INFO_RECEIVED", M, function() M.OnItemInfo() end)
  EW:On("PLAYER_REGEN_ENABLED", M, function() if session.dirty then M.Schedule() end end)
end

function M:OnEnable()
  session.loginAt = clock()
  -- the first read is a silent baseline: nothing is said at login
  EW:After("tally:login", 3, function() M.Rebuild(true) end)
end

function M:OnDisable() session.win = nil end

-- Summary, window, slash ---------------------------------------------------------------------------------------------
function M:Summary()
  if not session.logSeen then return "Quest items: quest log not loaded yet." end
  local c = M.Counts()
  if c.shared == 0 then return nil end
  local parts = { plural(c.shared, "shared item") }
  if c.trap > 0 then parts[#parts + 1] = c.trap .. " look done but are short" end
  if c.short > 0 then parts[#parts + 1] = c.short .. " short" end
  if c.unsure > 0 then parts[#parts + 1] = c.unsure .. " to check" end
  if (M.snap.loading or 0) > 0 then parts[#parts + 1] = "some still loading" end
  return "Quest items: " .. table.concat(parts, ", ")
end

function M:Render(v)
  if not session.logSeen then v:Muted("The quest log has not loaded yet: nothing can be said about quest items.") return end
  local list = M.SortedShared(M.groups, M.g.opts.all)
  if #list == 0 then
    v:Muted(#(M.snap.quests or {}) > 0 and "No item in your quest log is needed by more than one quest." or "Your quest log has no quests.")
  end
  for _, g in ipairs(list) do
    v:Line(M.GroupLine(g), { { "Mute", function() M.g.mute[g.key] = true; EW:Changed("tally") end } })
  end
  if (M.snap.loading or 0) > 0 then v:Muted(plural(M.snap.loading, "objective") .. " still loading: counts may be incomplete.") end
  local m = 0
  for _ in pairs(M.g.mute) do m = m + 1 end
  if m > 0 then v:Muted(plural(m, "muted item") .. " (/ew tally mutes).") end
end

M.HELP = {
  "/ew tally - items several quests need, in chat   /ew tally if <quest name or ID> - what that turn-in takes from other quests",
  "/ew tally mute <item> | unmute <item> | mutes   /ew tally alert on|off   /ew tally turnin on|off   /ew tally all on|off",
}

function M:Slash(input)
  local cmd, arg = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd, arg = (cmd or ""):lower(), arg or ""
  local larg = arg:lower()
  if cmd == "" or cmd == "list" then
    if EW:InCombat() then EW:Say("after combat."); return end
    M.Rebuild(true)
    if not session.logSeen then EW:Say("the quest log has not loaded yet."); return end
    local list = M.SortedShared(M.groups, M.g.opts.all)
    for _, g in ipairs(list) do EW:Say(M.GroupLine(g)) end
    if #list == 0 then EW:Say(#(M.snap.quests or {}) > 0 and "no item in your quest log is needed by more than one quest." or "your quest log is empty.") end
    if (M.snap.loading or 0) > 0 then EW:Say(plural(M.snap.loading, "objective") .. " still loading: counts may be incomplete.") end
  elseif cmd == "if" then
    if EW:InCombat() then EW:Say("after combat."); return end
    if arg == "" then EW:Say("usage: /ew tally if <quest name or ID>"); return end
    M.Rebuild(true)
    local found = M.FindQuests(arg)
    if #found == 0 then EW:Say("no quest in your log matches \"" .. arg .. "\"."); return end
    if #found > 1 then
      local names = {}
      for i, q in ipairs(found) do if i <= 5 then names[#names + 1] = qname(q.title, q.id) .. " (" .. q.id .. ")" end end
      EW:Say(#found .. " quests match: " .. table.concat(names, ", ") .. ". Use the ID.")
      return
    end
    EW:Say(M.ChatLine(M.Predict(found[1].id)))
  elseif cmd == "mute" or cmd == "unmute" then
    local key = M.Norm(EW.Cut(arg, M.MAX_TEXT))
    if not key then EW:Say("usage: /ew tally " .. cmd .. " <item name>"); return end
    if cmd == "mute" then
      local n = 0
      for _ in pairs(M.g.mute) do n = n + 1 end
      if not M.g.mute[key] and n >= M.MAX_MUTE then EW:Say("you already muted " .. M.MAX_MUTE .. " items: unmute one first."); return end
      M.g.mute[key] = true
      EW:Say("muted \"" .. key .. "\".")
    else
      EW:Say(M.g.mute[key] and ("unmuted \"" .. key .. "\".") or ("\"" .. key .. "\" was not muted."))
      M.g.mute[key] = nil
    end
    EW:Changed("tally")
  elseif cmd == "mutes" then
    local keys = {}
    for k in pairs(M.g.mute) do keys[#keys + 1] = k end
    table.sort(keys)
    EW:Say(#keys > 0 and ("muted: " .. table.concat(keys, ", ")) or "nothing muted.")
  elseif M.DEFAULTS[cmd] ~= nil then
    if larg == "on" then M.g.opts[cmd] = true elseif larg == "off" then M.g.opts[cmd] = false else M.g.opts[cmd] = not M.g.opts[cmd] end
    EW:Say("tally " .. cmd .. " " .. (M.g.opts[cmd] and "on" or "off") .. ".")
    EW:Changed("tally")
  else
    for _, l in ipairs(M.HELP) do EW:Say(l) end
  end
end
