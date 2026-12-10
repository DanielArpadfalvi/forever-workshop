-- Tallywise: do you really have enough for every quest that needs the same item?
-- Two quests that both ask for 10 Linen Cloth both show "10/10" with only 10 cloth in your bags. Turn one in and the
-- other drops back to 0/10, often after you have left the zone. A turn-in can also take an item another quest still
-- needs as its usable quest item, and that quest is then stuck.
-- * Tallywise adds up what every quest in your log needs per item, compares it with your bags and names the shortfall
--   ("looks done, 10 short").
-- * In the quest window it says, before you click, which other quest loses progress or its quest item.
-- * Item tooltips get one line per quest that needs the item; /tally lists every shared item.
-- Read-only: quest log, quest window and bag counts out of combat. Nothing is sent, moved, clicked or automated.
Tallywise = {}
local W = Tallywise
W.VERSION = "0.1.1"
W.MAX_LOG = 200          -- quest log rows read at most
W.MAX_OBJ = 12           -- objectives per quest
W.MAX_REQ = 12           -- required items per turn-in window
W.DEBOUNCE = 0.5         -- quest log / bag changes are read this long after the last one
W.MIN_GAP = 1            -- and never more often than this
W.ALERT_GAP = 30         -- seconds between two alerts about the same item
W.MAX_MUTE = 200         -- muted items kept
W.MAX_TEXT = 80          -- longest item name kept in saved variables
W.TIP_QUESTS = 4         -- quests listed in a tooltip
W.LOGIN_GRACE = 30       -- seconds after login before a log that is still loading becomes the baseline anyway

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v then return v end end
W.isSecret, W.str, W.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
W.call = call

local db, me
local session = { combat = false, pending = false, last = nil, logSeen = false, baseline = false, loaded = false, dirty = false,
  win = nil, alerted = {}, turnedIn = {} }
W.session = session
W.snap = { quests = {}, loading = 0 }
W.groups = {}
W.list = {}

local function clockNow() return (GetTime and num(GetTime())) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff8fc0e0Tallywise:|r " .. msg) end end
W.say = say
function W.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
W.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
W.plural = plural

-- Text helpers ----------------------------------------------------------------------------------------------------------
-- Strip colours, links, textures: "|cff..|Hitem:..|h[Linen Cloth]|h|r" -> "[Linen Cloth]".
function W.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  return s
end

local function trim(s) return (s:gsub("%s+", " "):match("^%s*(.-)%s*$")) end

-- Item names are compared by this key: plain, trimmed, single spaces, lower case.
function W.Norm(s)
  s = str(s)
  if not s then return nil end
  s = trim(W.Plain(s)):lower()
  if s == "" then return nil end
  return s
end

-- "Retrieving item information" (or an empty name) means the client has not loaded the item yet: unknown, not absent.
function W.IsLoadingText(s)
  s = str(s)
  if not s then return true end
  local r = rawget(_G, "RETRIEVING_ITEM_INFO")
  if type(r) == "string" and not isSecret(r) and r ~= "" and s:find(r, 1, true) then return true end
  return s:lower():find("retrieving item information", 1, true) ~= nil
end

-- A trailing "(Optional)" / "(Complete)" is not part of the item name.
local TAILS = { optional = true, complete = true, completed = true }

-- Objective text -> name, have, need, loading.
-- Classic: "Linen Cloth: 3/10". 12.x: "3/10 Linen Cloth". Numbers from the API win over numbers in the text.
function W.ParseObjective(text, fulfilled, required)
  local have, need = num(fulfilled), num(required)
  local t = str(text)
  if not t then return nil, have, need, true end
  t = trim(W.Plain(t))
  local tail = t:match("%s*%((%a+)%)$")
  if tail and TAILS[tail:lower()] then t = trim(t:gsub("%s*%(%a+%)$", "")) end
  local name, a, b = t:match("^(.-)%s*:%s*(%d+)%s*/%s*(%d+)$")
  if not name then a, b, name = t:match("^(%d+)%s*/%s*(%d+)%s+(.+)$") end
  if not name then
    -- "3/10" with no name: the item is not loaded yet
    a, b = t:match("^(%d+)%s*/%s*(%d+)$")
    if a then name = "" end
  end
  if name then
    have = have or tonumber(a)
    need = need or tonumber(b)
  else
    name = t
  end
  name = trim(name or "")
  if name == "" or W.IsLoadingText(name) then return nil, have, need, true end
  return name, have, need, false
end

function W.IdFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("item:(%d+)"))
end

function W.NameFromLink(link)
  local s = str(link)
  if not s then return nil end
  local n = W.Plain(s):match("%[(.-)%]")
  if n and n ~= "" and not W.IsLoadingText(n) then return n end
  return nil
end

function W.ItemName(id)
  id = num(id)
  if not id then return nil end
  local I = C_Item
  local n
  if I and I.GetItemNameByID then n = str(call(I.GetItemNameByID, id)) end
  if not n and I and I.GetItemInfo then n = str((call(I.GetItemInfo, id))) end
  if not n and GetItemInfo then n = str((call(GetItemInfo, id))) end
  if n and W.IsLoadingText(n) then n = nil end
  return n
end

function W.RequestItem(id)
  id = num(id)
  if not id then return end
  if C_Item and C_Item.RequestLoadItemDataByID then call(C_Item.RequestLoadItemDataByID, id)
  elseif GetItemInfo then call(GetItemInfo, id) end
end

-- Bag count by item ID or name (bags only, like the quest objectives count). nil when the client cannot say.
function W.Count(item)
  if item == nil or isSecret(item) then return nil end
  local n
  if C_Item and C_Item.GetItemCount then n = num(call(C_Item.GetItemCount, item)) end
  if n == nil and GetItemCount then n = num(call(GetItemCount, item)) end
  if n and n >= 0 then return math.floor(n) end
  return nil
end

-- Quest log --------------------------------------------------------------------------------------------------------------
-- Rows: { id, title, index, complete }. Headers and hidden entries are skipped.
function W.LogRows()
  local out = {}
  local Q = C_QuestLog
  if Q and Q.GetNumQuestLogEntries and Q.GetInfo then
    local n = num((call(Q.GetNumQuestLogEntries))) or 0
    for i = 1, math.min(n, W.MAX_LOG) do
      local info = call(Q.GetInfo, i)
      if type(info) == "table" and info.isHeader ~= true and info.isHidden ~= true then
        local id = num(info.questID)
        if id and id > 0 then
          local done = Q.IsComplete and call(Q.IsComplete, id) == true or false
          out[#out + 1] = { id = id, title = str(info.title), index = i, complete = done }
        end
      end
    end
    return out
  end
  if GetNumQuestLogEntries and GetQuestLogTitle then
    local n = num((call(GetNumQuestLogEntries))) or 0
    for i = 1, math.min(n, W.MAX_LOG) do
      local title, _, _, isHeader, _, isComplete, _, id = call(GetQuestLogTitle, i)
      id = num(id)
      if isHeader ~= true and isHeader ~= 1 and id and id > 0 then
        out[#out + 1] = { id = id, title = str(title), index = i, complete = (isComplete == 1 or isComplete == true) }
      end
    end
  end
  return out
end

-- Item objectives of one quest: list of { text, have, need } plus how many could not be read yet.
local function readObjectives(row)
  local raw = {}
  local Q = C_QuestLog
  if Q and Q.GetQuestObjectives then
    local list = call(Q.GetQuestObjectives, row.id)
    if type(list) == "table" then
      for j = 1, math.min(#list, W.MAX_OBJ) do
        local o = list[j]
        if type(o) == "table" and str(o.type) == "item" then raw[#raw + 1] = { o.text, o.numFulfilled, o.numRequired, j } end
      end
    end
    return raw
  end
  local n = num(call(GetNumQuestLeaderBoards, row.index)) or 0
  for j = 1, math.min(math.max(0, math.floor(n)), W.MAX_OBJ) do
    if GetQuestObjectiveInfo then
      local text, kind, _, ful, req = call(GetQuestObjectiveInfo, row.id, j, false)
      if str(kind) == "item" then raw[#raw + 1] = { text, ful, req, j } end
    elseif GetQuestLogLeaderBoard then
      local text, kind = call(GetQuestLogLeaderBoard, j, row.index)
      if str(kind) == "item" then raw[#raw + 1] = { text, nil, nil, j } end
    end
  end
  return raw
end

-- The usable quest item a quest gives you (the button in the log), if any: { id, name, key }.
local function readSpecial(row)
  if not GetQuestLogSpecialItemInfo then return nil end
  local link = str(call(GetQuestLogSpecialItemInfo, row.index))
  if not link then return nil end
  local id = W.IdFromLink(link)
  local name = W.NameFromLink(link) or W.ItemName(id)
  if not (id or name) then return nil end
  return { id = id, name = name, key = W.Norm(name) }
end

-- One pass over the log. Objectives the client has not loaded yet are counted in snap.loading (unknown, never "0").
function W.ReadLog()
  local snap = { quests = {}, byId = {}, loading = 0, t = clockNow() }
  -- a quest just turned in can still be in the log for a moment: it consumes nothing any more, so it is skipped
  -- until it has left the log (or is accepted again)
  local gone, still = session.turnedIn, {}
  for _, row in ipairs(W.LogRows()) do
    if gone[row.id] then still[row.id] = true else
    local q = { id = row.id, title = row.title, index = row.index, complete = row.complete, objs = {} }
    for _, r in ipairs(readObjectives(row)) do
      local name, have, need, loading = W.ParseObjective(r[1], r[2], r[3])
      if loading then
        snap.loading = snap.loading + 1
      elseif name and need and need > 0 then
        need = math.floor(need)
        have = math.max(0, math.min(need, math.floor(have or 0)))
        q.objs[#q.objs + 1] = { name = name, key = W.Norm(name), have = have, need = need, j = r[4] }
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

-- Groups: one per item across the log ----------------------------------------------------------------------------------
-- g = { key, name, uses = { { qid, title, have, need } }, total, bag, exact, short, looksDone, shared, state }
-- state: "ok" (enough for all), "trap" (short, but at least one quest shows done), "short", "unsure" (every quest
-- shows done and the bag count is unknown), "single" (one quest only).
local STATE_ORDER = { trap = 1, short = 2, unsure = 3, ok = 4, single = 5 }
W.STATE_ORDER = STATE_ORDER

function W.Settle(g, countFn)
  local total, minOpen, maxHave, qs, nq = 0, nil, 0, {}, 0
  for _, u in ipairs(g.uses) do
    total = total + u.need
    if u.have < u.need then minOpen = minOpen and math.min(minOpen, u.have) or u.have end
    if u.have > maxHave then maxHave = u.have end
    if u.qid == nil or not qs[u.qid] then nq = nq + 1; if u.qid ~= nil then qs[u.qid] = true end end
  end
  g.total = total
  g.nq = nq   -- distinct quests (one quest can have two objectives on the same item)
  g.capped = minOpen == nil
  g.beyond = nil
  if minOpen then
    -- a quest that is not full counts the bags, so the bags hold at least that many. Some objectives count only what
    -- you looted after accepting: a larger count from the bags wins (a smaller one is an uncached name, not news).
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
  return g
end

local function countGroup(g)
  if g.id then
    local c = W.Count(g.id)
    if c then return c end
  end
  return W.Count(g.name)
end
W.CountGroup = countGroup

function W.BuildGroups(snap, countFn)
  local by = {}
  for _, q in ipairs(snap.quests or {}) do
    for _, o in ipairs(q.objs) do
      if o.key then
        local g = by[o.key]
        if not g then g = { key = o.key, name = o.name, uses = {} }; by[o.key] = g end
        g.uses[#g.uses + 1] = { qid = q.id, title = q.title, have = o.have, need = o.need, j = o.j }
      end
    end
    -- the quest's own usable item tells us the item ID for its name
    if q.special and q.special.key and by[q.special.key] then by[q.special.key].id = q.special.id end
  end
  for _, q in ipairs(snap.quests or {}) do
    if q.special and q.special.key and by[q.special.key] and not by[q.special.key].id then by[q.special.key].id = q.special.id end
  end
  for _, g in pairs(by) do W.Settle(g, countFn or countGroup) end
  return by
end

function W.SortedShared(groups, all)
  local out = {}
  for _, g in pairs(groups or {}) do if g.shared or all then out[#out + 1] = g end end
  table.sort(out, function(a, b)
    local sa, sb = STATE_ORDER[a.state] or 9, STATE_ORDER[b.state] or 9
    if sa ~= sb then return sa < sb end
    return a.key < b.key
  end)
  return out
end

function W.Muted(key) return key ~= nil and db ~= nil and db.mute[key] == true end

-- Turn-in prediction ---------------------------------------------------------------------------------------------------
-- What turning in quest qid takes from the bags (its item objectives, plus the window's required items) and what the
-- other quests in the log lose. extra: { { key, name, id, n } } from the quest window, may be nil.
-- effect: { kind = "drop"|"special", item, qid, title, from, to, need, wasDone, maybe }
function W.Predict(qid, extra, snap, groups)
  snap, groups = snap or W.snap, groups or W.groups
  qid = num(qid)
  local q = qid and snap.byId and snap.byId[qid]
  local takes, order = {}, {}
  local function take(key, name, n, id)
    if not key or not n or n <= 0 then return end
    local t = takes[key]
    if not t then t = { key = key, name = name, n = 0, id = id }; takes[key] = t; order[#order + 1] = key end
    t.name = t.name or name
    t.id = t.id or id
    return t
  end
  -- the window's required items are what the hand-in really takes: for those items they win over the objectives
  -- (a quest can show more than it consumes), and two rows of the same item add up
  local winN = {}
  for _, e in ipairs(extra or {}) do
    if e.key then winN[e.key] = (winN[e.key] or 0) + math.max(1, math.floor(num(e.n) or 1)) end
  end
  if q then
    local per = {}
    for _, o in ipairs(q.objs) do per[o.key] = (per[o.key] or 0) + o.need end
    for _, o in ipairs(q.objs) do local t = take(o.key, o.name, 1); if t then t.n = winN[o.key] or per[o.key] end end
  end
  for _, e in ipairs(extra or {}) do
    local t = take(e.key, e.name, 1, num(e.id))
    if t then t.n = winN[e.key] end
  end
  local pred = { qid = qid, title = (q and q.title), takes = {}, effects = {} }
  for _, key in ipairs(order) do
    local t = takes[key]
    pred.takes[#pred.takes + 1] = t
    local g = groups[key]
    local bag, exact
    if g then
      bag, exact = g.bag, g.exact
      if not exact and t.id then local c = W.Count(t.id); if c and c >= bag then bag, exact = c, true end end
    else
      bag = (t.id and W.Count(t.id)) or W.Count(t.name)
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
    -- another quest's usable quest item
    for _, o in ipairs(snap.quests or {}) do
      local s = o.special
      if o.id ~= qid and s and (s.key == key or (s.id and t.id and s.id == t.id)) then
        local have, sure = bag, exact
        if s.id then local c = W.Count(s.id); if c then have, sure = c, true end end
        if have - t.n < 1 then
          pred.effects[#pred.effects + 1] = { kind = "special", item = s.name or t.name, key = key, qid = o.id, title = o.title,
            maybe = not sure or nil }
        end
      end
    end
  end
  return pred
end

function W.Visible(effects)
  local out = {}
  for _, e in ipairs(effects or {}) do if not W.Muted(e.key) then out[#out + 1] = e end end
  return out
end

-- Text --------------------------------------------------------------------------------------------------------------------
local function qname(title, qid) return title or (qid and ("quest " .. qid)) or "a quest" end
W.QName = qname

function W.EffectLine(e)
  local q = qname(e.title, e.qid)
  local may = e.maybe and "may " or ""
  if e.kind == "special" then
    return string.format("%s %slose its quest item %s, and you may not get it back.", q, may, e.item or "?")
  end
  local line = string.format("%s %sdrop%s to %d/%d %s", q, may, e.maybe and "" or "s", e.to, e.need, e.item or "?")
  if e.wasDone then line = line .. " (no longer complete)" end
  return line .. "."
end

function W.ChatLine(pred)
  local effects = W.Visible(pred.effects)
  if #effects == 0 then return qname(pred.title, pred.qid) .. ": no other quest loses anything." end
  local parts = {}
  for _, e in ipairs(effects) do parts[#parts + 1] = W.EffectLine(e) end
  return string.format("turning in %s: %s", qname(pred.title, pred.qid), table.concat(parts, " "))
end

-- "Linen Cloth: 2 quests need 20, you have 10 - 10 short (1 looks done)".
function W.QuestsNeed(n) return plural(n, "quest") .. (n == 1 and " needs" or " need") end
function W.GroupLine(g)
  local have = g.exact and tostring(g.bag) or ("at least " .. g.bag)
  local head = string.format("%s: %s %d, you have %s", g.name, W.QuestsNeed(g.nq or #g.uses), g.total, have)
  if g.state == "ok" then return head .. " - enough for all." end
  if g.state == "unsure" then return head .. " - every quest shows done; the bag count is unknown, so check before you turn one in." end
  if g.state == "single" then return head .. (g.short > 0 and (" - " .. g.short .. " to go.") or " - done.") end
  local line = head .. " - " .. g.short .. " short"
  if g.state == "trap" then line = line .. " (" .. (g.looksDone == #g.uses and "all look" or (g.looksDone .. " look")) .. " done)" end
  return line .. "."
end

-- Tooltip lines: { { text, r, g, b } }, nil when nothing to add.
function W.TooltipLines(itemName)
  if not db or not db.opts.tooltip or W.Paused() then return nil end
  local key = W.Norm(itemName)
  local g = key and W.groups[key]
  if not g or W.Muted(key) or (not g.shared and not db.opts.all) then return nil end
  local out = {}
  local have = g.exact and tostring(g.bag) or ("at least " .. g.bag)
  local r, gg, b = 0.56, 0.75, 0.88
  local status
  if g.state == "ok" then status = "enough for all"
  elseif g.state == "unsure" then status = "count unknown"
  elseif g.state == "single" then status = g.short > 0 and (g.short .. " to go") or "done"
  else status = g.short .. " short"; r, gg, b = 1, 0.45, 0.35 end
  out[#out + 1] = { string.format("Tallywise: %s %d, you have %s (%s)", W.QuestsNeed(g.nq or #g.uses), g.total, have, status), r, gg, b }
  for i, u in ipairs(g.uses) do
    if i > W.TIP_QUESTS then out[#out + 1] = { "  and " .. (#g.uses - W.TIP_QUESTS) .. " more", 0.6, 0.6, 0.6 }; break end
    out[#out + 1] = { string.format("  %s: %d/%d", qname(u.title, u.qid), u.have, u.need), 0.8, 0.8, 0.8 }
  end
  return out
end

-- Rebuild and alerts ---------------------------------------------------------------------------------------------------
local function qidSet(g)
  local s = {}
  for _, u in ipairs(g.uses) do s[u.qid] = true end
  return s
end
local function sameSet(a, b)
  for k in pairs(a) do if not b[k] then return false end end
  for k in pairs(b) do if not a[k] then return false end end
  return true
end

-- Alerts compare the groups from before this change with the new ones (the change itself is not in "prev").
-- "trap": an item became short while a quest shows done. A quest objective that is still loading can only hide a use,
-- so a trap is never overstated. "enough": a short item became enough with the same quests; only said when nothing in
-- either log was still loading (a hidden use could make it wrong).
function W.Alerts(prev, groups, allowEnough)
  local out = {}
  for key, g in pairs(groups) do
    local p = prev[key]
    if g.shared and not W.Muted(key) then
      if g.state == "trap" and (not p or p.state ~= "trap") then
        out[#out + 1] = { kind = "trap", g = g }
      elseif allowEnough and g.state == "ok" and p and (p.state == "short" or p.state == "trap") and sameSet(qidSet(p), qidSet(g)) then
        out[#out + 1] = { kind = "enough", g = g }
      end
    end
  end
  table.sort(out, function(a, b) return a.g.key < b.g.key end)
  return out
end

function W.AlertLine(a)
  local g = a.g
  if a.kind == "enough" then
    return string.format("%s: now enough for all %d quests (%d).", g.name, g.nq or #g.uses, g.total)
  end
  local names, seen = {}, {}
  for _, u in ipairs(g.uses) do
    if not (u.qid and seen[u.qid]) then names[#names + 1] = qname(u.title, u.qid) end
    if u.qid then seen[u.qid] = true end
  end
  return string.format("%s looks done, but %s %d and you have %d: %d short. (%s)", g.name, W.QuestsNeed(g.nq or #g.uses),
    g.total, g.bag, g.short, table.concat(names, ", "))
end

local function tell(alerts)
  if not (db and db.opts.alert) or W.Paused() then return end
  local t = clockNow()
  for _, a in ipairs(alerts) do
    local k = a.g.key .. ":" .. a.kind
    if not session.alerted[k] or t - session.alerted[k] >= W.ALERT_GAP then
      session.alerted[k] = t
      say(W.AlertLine(a))
    end
  end
end

-- Reads the log and rebuilds the groups. Out of combat only (in combat it waits). silent: no alerts.
function W.Rebuild(silent)
  if not me then return false end
  if inCombat() then session.dirty = true; return false end
  session.dirty = false
  session.last = clockNow()
  local snap = W.ReadLog()
  local groups = W.BuildGroups(snap)
  local prev, prevBase, prevLoaded = W.groups, session.baseline, session.loaded
  W.snap, W.groups = snap, groups
  W.list = W.SortedShared(groups, db.opts.all)
  session.needBags = false
  for _, g in pairs(groups) do if g.shared and (g.capped or g.beyond) then session.needBags = true end end
  -- the first read after the log arrived is the baseline: nothing before it is compared (no alerts at login)
  local nowLoaded = snap.loading == 0
  if prevBase and not silent then tell(W.Alerts(prev, groups, prevLoaded and nowLoaded)) end
  -- after login the baseline waits for a fully loaded log (items load over the first seconds), at most LOGIN_GRACE
  -- seconds: items appearing while they load are not news, so nothing is said about them
  session.baseline = session.baseline or (session.logSeen and (nowLoaded or clockNow() >= (session.loginAt or 0) + W.LOGIN_GRACE))
  session.loaded = nowLoaded
  W.Changed("data")
  if session.win and not session.win.closed then W.EvaluateWindow(false) end
  return true
end

function W.Schedule()
  if session.pending or not me then return end
  session.pending = true
  local delay = W.DEBOUNCE
  if session.last and clockNow() - session.last < W.MIN_GAP then delay = math.max(delay, W.MIN_GAP - (clockNow() - session.last)) end
  after(delay, function()
    session.pending = false
    W.Rebuild()
  end)
end

-- The quest window --------------------------------------------------------------------------------------------------------
-- Required items of the open window: { { key, name, id, n } }, plus how many are still loading.
function W.ReadRequired()
  local out, loading = {}, 0
  local n = num(call(GetNumQuestItems)) or 0
  for i = 1, math.min(math.max(0, math.floor(n)), W.MAX_REQ) do
    local name, _, count = call(GetQuestItemInfo, "required", i)
    local link = call(GetQuestItemLink, "required", i)
    local id = W.IdFromLink(link)
    name = str(name)
    if name and W.IsLoadingText(name) then name = nil end
    name = name or W.NameFromLink(link) or W.ItemName(id)
    if name then
      out[#out + 1] = { key = W.Norm(name), name = name, id = id, n = math.max(1, math.floor(num(count) or 1)) }
    else
      loading = loading + 1
      if id then W.RequestItem(id) end
    end
  end
  return out, loading
end

local function windowQuest()
  local qid = num(call(GetQuestID))
  if qid and qid <= 0 then qid = nil end
  return qid
end

function W.QuestIdByTitle(title)
  title = str(title)
  if not title then return nil end
  local found
  for _, q in ipairs(W.snap.quests or {}) do
    if q.title == title then
      if found then return nil end
      found = q.id
    end
  end
  return found
end

-- QUEST_PROGRESS shows the items you hand in; QUEST_COMPLETE shows the rewards (and may no longer list the items).
function W.OnWindow(kind)
  if not me then return end
  local title = str(call(GetTitleText))
  -- no readable quest ID: a title that only one quest in the log has names it, so the quest being turned in is never
  -- warned about as "another quest"
  local qid = windowQuest() or W.QuestIdByTitle(title)
  local win = session.win
  if not (win and win.qid == qid and qid) then
    win = { qid = qid, title = title, required = {}, loading = 0 }
    session.win = win
  end
  local req, loading = W.ReadRequired()
  if #req > 0 or kind == "progress" then win.required, win.loading = req, loading end
  win.kind = kind
  -- the window is a user action: read the log now if it is older than this window
  if not session.last or (clockNow() - session.last) > W.MIN_GAP or session.dirty then W.Rebuild() end
  W.EvaluateWindow(true)
end

function W.EvaluateWindow(first)
  local win = session.win
  if not win then return end
  win.pred = W.Predict(win.qid, win.required)
  if not win.title then win.title = win.pred.title end
  win.pred.title = win.title or win.pred.title
  local effects = W.Visible(win.pred.effects)
  if W.Paused() then return end
  if #effects == 0 then
    if W.HidePanel then W.HidePanel() end
    win.told = nil
    return
  end
  local sig = {}
  for _, e in ipairs(effects) do sig[#sig + 1] = e.kind .. e.qid .. ":" .. (e.to or "") end
  sig = table.concat(sig, ",")
  if win.told == sig then
    if W.UpdatePanel then W.UpdatePanel() end
    return
  end
  win.told = sig
  if inCombat() then
    say(W.ChatLine(win.pred))
    return
  end
  if win.closed then return end
  if db.opts.panel and W.ShowPanel and W.ShowPanel(win) then
    if db.opts.sound and PlaySound then call(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
  else
    say(W.ChatLine(win.pred))
  end
end

function W.OnWindowClosed()
  session.win = nil
  if W.HidePanel then W.HidePanel() end
end

-- QUEST_PROGRESS -> QUEST_COMPLETE -> QUEST_TURNED_IN, and only then QUEST_FINISHED (or the next quest's page): once
-- the quest is handed in, its window has nothing left to predict (the bags already changed, a prediction now would
-- warn about a loss that already happened or name the wrong quest), and the quest itself consumes nothing any more.
function W.OnTurnedIn(qid)
  qid = num(qid)
  if not qid then return end
  session.turnedIn[qid] = true
  local win = session.win
  if win and (win.qid == qid or win.qid == nil) then W.OnWindowClosed() end
end

-- Item data arrived: an open window with loading items, or a log with loading objectives, is read again.
function W.OnItemInfo()
  local win = session.win
  if win and (win.loading or 0) > 0 then
    local req, loading = W.ReadRequired()
    if #req > 0 then win.required, win.loading = req, loading end
    W.EvaluateWindow(false)
  end
  if (W.snap.loading or 0) > 0 then W.Schedule() end
end

-- Planning: what would turning in this quest do? ------------------------------------------------------------------------
-- Finds quests in the log by ID or by a part of the title. Returns a list.
function W.FindQuests(text)
  text = str(text)
  if not text then return {} end
  local id = tonumber(text)
  local out, exact = {}, {}
  local low = trim(text):lower()
  for _, q in ipairs(W.snap.quests or {}) do
    if (id and q.id == id) or (not id and q.title and q.title:lower():find(low, 1, true)) then out[#out + 1] = q end
    if not id and q.title and q.title:lower() == low then exact[#exact + 1] = q end
  end
  -- a full title wins over titles that merely contain it ("Wool Drive" vs "Wool Drive, Part 2")
  if #exact > 0 then return exact end
  return out
end

-- Status, sample ------------------------------------------------------------------------------------------------------------
function W.Counts()
  local c = { shared = 0, trap = 0, short = 0, unsure = 0, ok = 0 }
  for _, g in pairs(W.groups) do
    if g.shared and not W.Muted(g.key) then
      c.shared = c.shared + 1
      if c[g.state] then c[g.state] = c[g.state] + 1 end
    end
  end
  return c
end

function W.StatusLine()
  local c = W.Counts()
  local parts = { plural(#(W.snap.quests or {}), "quest") .. " in your log", plural(c.shared, "shared item") }
  if c.trap > 0 then parts[#parts + 1] = c.trap .. " look done but are short" end
  if c.short > 0 then parts[#parts + 1] = c.short .. " short" end
  if c.unsure > 0 then parts[#parts + 1] = c.unsure .. " to check" end
  if (W.snap.loading or 0) > 0 then parts[#parts + 1] = plural(W.snap.loading, "objective") .. " still loading" end
  local m = 0
  for _ in pairs(db.mute) do m = m + 1 end
  if m > 0 then parts[#parts + 1] = m .. " muted" end
  if W.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, ", ") .. "."
end

function W.Sample()
  local g = { key = "linen cloth", name = "Linen Cloth", uses = {
    { qid = 1, title = "A Donation of Linen", have = 10, need = 10 }, { qid = 2, title = "Bandages for the Front", have = 10, need = 10 } } }
  W.Settle(g, function() return 12 end)
  local pred = { sample = true, qid = 1, title = "A Donation of Linen", takes = { { key = g.key, name = g.name, n = 10 } },
    effects = { { kind = "drop", item = "Linen Cloth", key = g.key, qid = 2, title = "Bandages for the Front", from = 10, to = 2,
      need = 10, wasDone = true } } }
  return { sample = true, qid = 1, title = pred.title, pred = pred, group = g }
end

-- Changes, settings, init ---------------------------------------------------------------------------------------------------
local listeners = {}
function W.OnChange(fn) listeners[#listeners + 1] = fn end
function W.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

W.DEFAULTS = { alert = true, panel = true, tooltip = true, sound = false, all = false }

function W.Init()
  TallywiseDB = type(TallywiseDB) == "table" and TallywiseDB or {}
  db = TallywiseDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(db.opts) do if W.DEFAULTS[k] == nil or type(v) ~= "boolean" then db.opts[k] = nil end end
  for k, v in pairs(W.DEFAULTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  local mute = type(db.mute) == "table" and db.mute or {}
  db.mute = {}
  local n = 0
  for k, v in pairs(mute) do
    if n >= W.MAX_MUTE then break end
    local key = type(k) == "string" and W.Norm(k:sub(1, W.MAX_TEXT)) or nil
    if key and v == true and not db.mute[key] then db.mute[key] = true; n = n + 1 end
  end
  TallywiseCharDB = type(TallywiseCharDB) == "table" and TallywiseCharDB or {}
  me = TallywiseCharDB
  if me.paused ~= true then me.paused = nil end
  for k in pairs(me) do if k ~= "paused" then me[k] = nil end end
  W.db, W.me = db, me
end

function W.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if W.HideAll then W.HideAll() end
    say("paused on this character: no tooltip lines, warnings or alerts. /tally on to resume.")
  else
    say("on: quest item counts are watched again.")
    W.Schedule()
  end
  W.Changed("paused")
end

function W.OnCombat(on)
  session.combat = on
  if on then
    if W.HideForCombat then W.HideForCombat() end
  elseif session.dirty then
    W.Schedule()
  end
end

-- Slash ------------------------------------------------------------------------------------------------------------------
W.HELP = {
  "/tally - open the window (items several quests need, with what you have)",
  "/tally list - the same in chat   /tally status",
  "/tally if <quest name or ID> - what turning in that quest would take from your other quests",
  "/tally mute <item name> | unmute <item name> | mutes - ignore an item you collect on purpose",
  "/tally alert on|off - one chat line when an item looks done but is short, and when it becomes enough",
  "/tally panel on|off - the note beside the quest window (off: one chat line)   /tally sound on|off",
  "/tally tooltip on|off - lines on item tooltips   /tally all on|off - also items only one quest needs",
  "/tally test - show a sample note (nothing is stored)   /tally off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function W.ListToChat()
  local list = W.SortedShared(W.groups, db.opts.all)
  local shown = 0
  for _, g in ipairs(list) do
    if not W.Muted(g.key) then shown = shown + 1; say(W.GroupLine(g)) end
  end
  if shown == 0 then say(#(W.snap.quests or {}) > 0 and "no item in your quest log is needed by more than one quest." or "your quest log is empty.") end
  if (W.snap.loading or 0) > 0 then say(plural(W.snap.loading, "objective") .. " still loading: counts may be incomplete.") end
end

function W.IfCommand(arg)
  if arg == "" then say("usage: /tally if <quest name or ID>"); return end
  local found = W.FindQuests(arg)
  if #found == 0 then say("no quest in your log matches \"" .. arg .. "\"."); return end
  if #found > 1 then
    local names = {}
    for i, q in ipairs(found) do if i <= 5 then names[#names + 1] = qname(q.title, q.id) .. " (" .. q.id .. ")" end end
    say(#found .. " quests match: " .. table.concat(names, ", ") .. ". Use the ID.")
    return
  end
  local pred = W.Predict(found[1].id)
  say(W.ChatLine(pred))
end

function W.Slash(input)
  if not me then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then W.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then W.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(W.HELP) do say(l) end
  elseif cmd == "" and W.Paused() then say("paused - /tally on to resume")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    W.Rebuild(true)
    if W.Toggle then W.Toggle() else W.ListToChat() end
  elseif cmd == "status" then say(W.StatusLine())
  elseif cmd == "list" then
    if inCombat() then say("after combat."); return end
    W.Rebuild(true); W.ListToChat()
  elseif cmd == "if" or cmd == "turnin" then
    if inCombat() then say("after combat."); return end
    W.Rebuild(true); W.IfCommand(arg)
  elseif cmd == "mute" or cmd == "unmute" then
    local key = W.Norm(arg:sub(1, W.MAX_TEXT))
    if not key then say("usage: /tally " .. cmd .. " <item name>"); return end
    if cmd == "mute" then
      local n = 0
      for _ in pairs(db.mute) do n = n + 1 end
      if not db.mute[key] and n >= W.MAX_MUTE then say("you already muted " .. W.MAX_MUTE .. " items: unmute one first."); return end
      db.mute[key] = true
      say("muted \"" .. key .. "\": no warnings, alerts or tooltip lines for it.")
    else
      say(db.mute[key] and ("unmuted \"" .. key .. "\".") or ("\"" .. key .. "\" was not muted."))
      db.mute[key] = nil
    end
    W.Changed("mute")
  elseif cmd == "mutes" then
    local keys = {}
    for k in pairs(db.mute) do keys[#keys + 1] = k end
    table.sort(keys)
    say(#keys > 0 and ("muted: " .. table.concat(keys, ", ")) or "nothing muted.")
  elseif cmd == "test" then
    if W.Paused() then say("paused - /tally on to resume"); return end
    if inCombat() then say("after combat."); return end
    local s = W.Sample()
    if not (W.ShowPanel and W.ShowPanel(s)) then say("sample: " .. W.ChatLine(s.pred)) end
  elseif W.DEFAULTS[cmd] ~= nil then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "all" then W.list = W.SortedShared(W.groups, db.opts.all) end
    if cmd == "panel" and not db.opts.panel and W.HidePanel then W.HidePanel() end
    W.Changed("opts")
  else
    for _, l in ipairs(W.HELP) do say(l) end
  end
end

-- "/tally" only if no other addon uses it; "/tallywise" always.
function W.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "TALLYWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function W.RegisterSlash(claim)
  SLASH_TALLYWISE1 = "/tallywise"
  if claim and SLASH_TALLYWISE2 == nil and not W.SlashTaken("/tally") then SLASH_TALLYWISE2 = "/tally" end
  SlashCmdList.TALLYWISE = W.Slash
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
W.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "QUEST_LOG_UPDATE",
  "QUEST_ACCEPTED", "QUEST_REMOVED", "QUEST_TURNED_IN", "BAG_UPDATE_DELAYED", "QUEST_PROGRESS", "QUEST_COMPLETE",
  "QUEST_FINISHED", "QUEST_DETAIL", "QUEST_GREETING", "QUEST_ITEM_UPDATE", "GET_ITEM_INFO_RECEIVED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function W.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Tallywise" then return end
    W.Init()
    W.RegisterSlash()
    if W.InitUI then W.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    W.RegisterSlash(true)   -- every addon is loaded now: claim /tally if it is still free
    session.loginAt = clockNow()
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    -- the first read is a silent baseline: nothing is said at login
    after(3, function() W.Rebuild(true) end)
  elseif event == "PLAYER_REGEN_DISABLED" then W.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then W.OnCombat(false)
  elseif event == "QUEST_LOG_UPDATE" then
    if not session.logSeen then
      session.logSeen = true
      after(1, function() W.Rebuild(true) end)   -- the first complete log is the baseline
    else
      W.Schedule()
    end
  elseif event == "QUEST_ACCEPTED" or event == "QUEST_REMOVED" or event == "QUEST_TURNED_IN" then
    if event == "QUEST_TURNED_IN" then W.OnTurnedIn((...)) end
    if event == "QUEST_ACCEPTED" then
      -- a repeatable quest taken again counts again (12.x: questID; classic: questLogIndex, questID)
      for i = 1, math.min(select("#", ...), 2) do local id = num((select(i, ...))); if id then session.turnedIn[id] = nil end end
    end
    if session.logSeen then W.Schedule() end
  elseif event == "BAG_UPDATE_DELAYED" then
    -- objective counts follow the bags through QUEST_LOG_UPDATE; the bags matter here only for items every quest
    -- already shows as full (the count beyond the objectives)
    if session.logSeen and session.needBags then W.Schedule() end
  elseif event == "QUEST_PROGRESS" then W.OnWindow("progress")
  elseif event == "QUEST_COMPLETE" then W.OnWindow("complete")
  elseif event == "QUEST_FINISHED" or event == "QUEST_DETAIL" or event == "QUEST_GREETING" then
    -- the quest frame closed, or now shows another page (a follow-up quest, the NPC's list): no hand-in on screen
    W.OnWindowClosed()
  elseif event == "QUEST_ITEM_UPDATE" or event == "GET_ITEM_INFO_RECEIVED" then W.OnItemInfo()
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(W.OnEvent, ...)
  if not ok and W.debug then say("error: " .. tostring(err)) end
end)
