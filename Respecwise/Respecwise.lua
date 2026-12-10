-- Respecwise: what your next respec costs, and when it gets cheaper.
-- WoW: Forever charges for unlearning talents: 1g, 5g, 10g, then 5g more each time up to 50g. The price drops back one
-- step for every week without a respec, counted from your last respec (not from the weekly reset). The game never shows
-- the price until the trainer asks, and the forum is full of "is it 7 days or Tuesday? how much? does it ever go down?".
-- Respecwise:
-- * reads the real price every time the trainer's confirmation shows it, and notices when you pay it;
-- * keeps a per-character clock: price now, the date of each step down, and when it is back at the bottom;
-- * beside the trainer's confirmation it shows what waiting would save, the dual-spec catch (both specs share one
--   price) and the legacy-talent catch (with the Talented perk the class talents must be unlearned first);
-- * plans: "/rsp when 5" (the date it is 5g or less), "/rsp plan 3" (three respecs now or one a week);
-- * learns the rule from what it sees (the price steps and the length of a step), so a hotfix to the rule shows up;
-- * lists every character and its price, and keeps a receipt of what you paid.
-- Out-of-combat trainer and money events only: no combat log, nothing sent, nothing clicked for you.
Respecwise = {}
local R = Respecwise
R.VERSION = "0.1.2"
R.DAY = 86400
R.WEEK = 7 * 86400              -- the step length players report; replaced by what is learned
R.MAX_HISTORY = 60
R.MAX_SAMPLES = 20
R.PENDING_LIFE = 600            -- seconds a price seen at the trainer waits for the payment
R.INTENT_LIFE = 30              -- seconds a clicked gossip option names the kind of the next confirmation
R.HINT_GAP = 300                -- seconds between two trainer hints of the same kind
local GOLD = 10000

-- Price steps in copper. Talents: the classic ladder (Forever: 1g first, 5g second, 10g, ... 50g). Legacy talents: 10g
-- is all that is known; pet talents: nothing known. Every price seen at a trainer is added to its ladder.
R.KINDS = { "talents", "legacy", "pet" }
R.DEFAULT_TIERS = {
  talents = { 1 * GOLD, 5 * GOLD, 10 * GOLD, 15 * GOLD, 20 * GOLD, 25 * GOLD, 30 * GOLD, 35 * GOLD, 40 * GOLD, 45 * GOLD, 50 * GOLD },
  legacy = { 10 * GOLD },
  pet = {},
}
R.CAP_KNOWN = { talents = true }   -- the top of the ladder is known (50g); for the others "at least"
R.KIND_NAME = { talents = "class talents", legacy = "legacy talents", pet = "pet talents" }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
R.isSecret, R.str, R.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
R.call = call

local db, me
local session = { combat = false, pending = nil, intent = nil, hinted = {}, lastMoney = nil }
R.session = session

-- Server time when the client has it (the price clock runs on the server), else the local clock.
function R.Now()
  local t = num(call(GetServerTime))
  if t and t > 0 then return t end
  return num(time and call(time)) or 0
end
local now = R.Now
local function clockNow() return num(call(GetTime)) or 0 end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffc9a0ffRespecwise:|r " .. msg) end end
R.say = say
function R.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and call(InCombatLockdown) == true or false
end
R.InCombat = inCombat
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
R.plural = plural

-- Text helpers --------------------------------------------------------------------------------------------------------------
-- 152000 -> "15g 20s", 500 -> "5s", 0 -> "free"
function R.Money(c)
  c = num(c)
  if not c then return "?" end
  if c <= 0 then return "free" end
  c = math.floor(c + 0.5)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if cp > 0 and g == 0 then out[#out + 1] = cp .. "c" end
  return table.concat(out, " ")
end

-- "15", "15g", "15.5", "2g50s", "50s" -> copper
function R.ParseMoney(s)
  s = str(s)
  if not s then return nil end
  s = s:lower():gsub("%s+", "")
  if s:match("^%d+%.?%d*$") then return math.floor(tonumber(s) * GOLD + 0.5) end
  local total, any = 0, false
  for n, unit in s:gmatch("(%d+%.?%d*)([gsc])") do
    any = true
    local v = tonumber(n)
    total = total + (unit == "g" and v * GOLD or unit == "s" and v * 100 or v)
  end
  if not any then return nil end
  local stripped = s:gsub("%d+%.?%d*[gsc]", "")
  if stripped ~= "" then return nil end
  return math.floor(total + 0.5)
end

-- seconds -> "2d 5h", "5h 10m", "12m", "under a minute"
function R.Dur(sec)
  sec = num(sec)
  if not sec then return "?" end
  if sec < 60 then return "under a minute" end
  local d, h, m = math.floor(sec / 86400), math.floor(sec / 3600) % 24, math.floor(sec / 60) % 60
  if d > 0 then return d .. "d" .. (h > 0 and (" " .. h .. "h") or "") end
  if h > 0 then return h .. "h" .. (m > 0 and (" " .. m .. "m") or "") end
  return m .. "m"
end

function R.When(t)
  t = num(t)
  if not (t and date) then return "?" end
  return call(date, "%m-%d %H:%M", t) or "?"
end

function R.KindName(kind) return R.KIND_NAME[kind] or tostring(kind or "talents") end

-- The game ---------------------------------------------------------------------------------------------------------------------
function R.Money_() return num(call(GetMoney)) end

function R.CharKey()
  local name = str(call(UnitName, "player")) or "?"
  local realm = str(call(GetRealmName)) or ""
  return name .. "-" .. realm, name
end

-- Unspent class talent points (12.x: GetNumUnspentTalents; classic: GetUnspentTalentPoints / UnitCharacterPoints).
function R.Unspent()
  local v = num(call(GetNumUnspentTalents))
  if v then return v end
  v = num(call(GetUnspentTalentPoints))
  if v then return v end
  return num(call(UnitCharacterPoints, "player"))
end

-- Active spec group (1 or 2) and how many the character has (dual spec bought or not).
function R.SpecGroup()
  local S = C_SpecializationInfo
  local g = S and num(call(S.GetActiveSpecGroup))
  if not g then g = num(call(GetActiveTalentGroup)) end
  return g or 1
end
function R.NumGroups()
  local n = num(call(GetNumSpecGroups))
  if not n then n = num(call(GetNumTalentGroups)) end
  return n or 1
end

-- 12.x clients (Forever): talents live in C_Traits / C_ClassTalents. Points per tree (a single tree split into
-- sub-trees counts per sub-tree), in the order the client lists them; nil when any read fails or looks odd.
local function traitBuild()
  local CT, T = C_ClassTalents, C_Traits
  if not (CT and T and T.GetConfigInfo and T.GetTreeNodes and T.GetNodeInfo) then return nil end
  local cfg = num(call(CT.GetActiveConfigID))
  if not cfg then return nil end
  local info = call(T.GetConfigInfo, cfg)
  local trees = type(info) == "table" and type(info.treeIDs) == "table" and info.treeIDs
  if not trees or #trees == 0 then return nil end
  local spent, order = {}, {}
  for ti, tree in ipairs(trees) do
    local nodes = call(T.GetTreeNodes, tree)
    if type(nodes) ~= "table" then return nil end
    for _, nodeID in ipairs(nodes) do
      local n = call(T.GetNodeInfo, cfg, nodeID)
      if type(n) ~= "table" then return nil end   -- a failed read: no build rather than a wrong one
      if num(n.ID) and n.ID ~= 0 and n.isVisible ~= false and (num(n.maxRanks) or 0) > 0 then
        local sub = #trees == 1 and num(n.subTreeID)
        local k = sub and ("s" .. sub) or ("t" .. ti)
        local r = num(n.ranksPurchased) or num(n.currentRank)
        if r == nil then return nil end
        if not spent[k] then spent[k] = 0; order[#order + 1] = k end
        spent[k] = spent[k] + r
      end
    end
  end
  if #order == 0 or #order > 5 then return nil end
  local parts = {}
  for i, k in ipairs(order) do parts[i] = tostring(spent[k]) end
  return table.concat(parts, "/")
end

-- "31/20/0": points per talent tree (classic talent API, else C_Traits; nil where the client has neither).
function R.Build()
  local n = num(call(GetNumTalentTabs))
  if not n or n < 1 then return rest(pcall(traitBuild)) end
  local parts = {}
  for t = 1, math.min(n, 5) do
    local a, _, c, _, e = call(GetTalentTabInfo, t)
    -- classic: name, icon, pointsSpent, ...; Wrath-style builds: id, name, description, icon, pointsSpent
    local spent
    if type(a) == "number" then spent = num(e) else spent = num(c) end
    if spent == nil then return nil end
    parts[#parts + 1] = tostring(spent)
  end
  return table.concat(parts, "/")
end

-- Which kind of respec a text is about (a gossip option or a confirmation text). nil: not a respec.
function R.Classify(text)
  text = str(text)
  if not text then return nil end
  local t = text:lower()
  if t:find("purchase", 1, true) or t:find("buy", 1, true) or t:find("dual", 1, true) or t:find("activate", 1, true) then return nil end
  local undo = t:find("unlearn", 1, true) or t:find("reset", 1, true) or t:find("forget", 1, true) or t:find("erase", 1, true)
    or t:find("untrain", 1, true) or t:find("wipe", 1, true) or t:find("respec", 1, true)
  if not undo then return nil end
  if t:find("legacy", 1, true) then return "legacy" end
  if t:find("pet", 1, true) then return "pet" end
  if t:find("talent", 1, true) or t:find("respec", 1, true) then return "talents" end
  return nil
end

-- The ladder and the learned rule (account-wide, per kind) -----------------------------------------------------------------------
function R.Model(kind)
  kind = kind or "talents"
  local m = db.model[kind]
  if not m then
    m = { tiers = {}, samples = {}, n = 0 }
    for i, c in ipairs(R.DEFAULT_TIERS[kind] or {}) do m.tiers[i] = c end
    db.model[kind] = m
  end
  return m
end

-- Index of a price on the ladder; a price not on it is added (ladders are learned).
function R.TierOf(kind, cost, add)
  cost = num(cost)
  if not cost or cost <= 0 then return nil end
  local m = R.Model(kind)
  for i, c in ipairs(m.tiers) do if c == cost then return i end end
  if add == false then return nil end
  local pos = #m.tiers + 1
  for i, c in ipairs(m.tiers) do if cost < c then pos = i; break end end
  table.insert(m.tiers, pos, cost)
  if #m.tiers > 30 then table.remove(m.tiers) end
  m.learnedTier = true
  return pos
end

-- The length of one step down: what players report (7 days), kept inside the bounds learned from what was seen.
function R.Interval(kind)
  local m = R.Model(kind)
  local est = num(m.fixed) or R.WEEK
  local lo, hi = num(m.lo), num(m.hi)
  if hi and est > hi then est = hi end
  if lo and est <= lo then est = hi or (lo + 3600) end
  return math.max(3600, est)
end

-- The price of a track at time t. Returns copper, tier index, how sure ("exact" = seen/paid with a known clock,
-- "about" = the clock's start is unknown), or nil when nothing is known.
function R.TierAt(kind, tr, t)
  if not (tr and num(tr.k) and num(tr.t)) then return nil end
  local I = R.Interval(kind)
  local steps = math.floor(math.max(0, (t or now()) - tr.t) / I)
  return math.max(1, tr.k - steps), steps
end

function R.Track(kind) return me and me.tracks[kind or "talents"] end

function R.Price(kind, t, tr)
  kind = kind or "talents"
  tr = tr or R.Track(kind)
  local m = R.Model(kind)
  if not tr then return nil end
  local k = R.TierAt(kind, tr, t)
  if not k then return nil end
  local c = m.tiers[math.min(k, #m.tiers)]
  if not c then return nil end
  return c, k, tr.phase == "respec" and "exact" or "about"
end

-- Index of the price after paying at tier k (one step up; the top of a known ladder stays).
function R.NextTier(kind, k)
  local m = R.Model(kind)
  if k < #m.tiers then return k + 1, true end
  return k, R.CAP_KNOWN[kind] == true
end

-- When the price is at or below `limit` copper: a time (now if already), nil if never known.
function R.WhenAtMost(kind, limit, tr)
  kind = kind or "talents"
  tr = tr or R.Track(kind)
  local m = R.Model(kind)
  if not (tr and num(tr.k) and num(tr.t)) then return nil end
  local j = nil
  for i, c in ipairs(m.tiers) do if c <= limit then j = i end end
  if not j then return nil end
  local t = now()
  local k = R.TierAt(kind, tr, t)
  if k <= j then return t end
  return tr.t + (tr.k - j) * R.Interval(kind)
end

-- The next steps down from now: { {t=, c=}, ... } until the bottom (at most `max` steps).
function R.Schedule(kind, max, tr)
  kind = kind or "talents"
  tr = tr or R.Track(kind)
  local out = {}
  local c, k = R.Price(kind, nil, tr)
  if not c then return out end
  local m, I = R.Model(kind), R.Interval(kind)
  for j = k - 1, math.max(1, k - (max or 12)), -1 do
    out[#out + 1] = { t = tr.t + (tr.k - j) * I, c = m.tiers[j], k = j }
  end
  return out
end

-- Learning from a price seen at time t ------------------------------------------------------------------------------------------
-- A track whose clock started at a recorded respec (phase "respec") and had a known step tells how long a step is:
-- d steps down in e seconds means e/(d+1) < step <= e/d (no bound from above when d = 0, none from below at the bottom).
function R.LearnStep(kind, tr, j, t)
  if not (tr and tr.phase == "respec" and num(tr.k) and num(tr.t)) then return nil end
  local e, d = t - tr.t, tr.k - j
  if e <= 0 or d < 0 then return nil end
  local m = R.Model(kind)
  local lo, hi = nil, nil
  if j > 1 then lo = e / (d + 1) end
  if d >= 1 then hi = e / d end
  if not lo and not hi then return nil end
  local newLo = lo and math.max(num(m.lo) or 0, lo) or m.lo
  local newHi = hi and math.min(num(m.hi) or math.huge, hi) or m.hi
  if newLo and newHi and newLo >= newHi then
    -- what was learned before does not fit: the rule changed (a hotfix); start over from this sighting
    m.lo, m.hi, m.conflicts = lo, hi, (m.conflicts or 0) + 1
  else
    m.lo, m.hi = newLo, newHi
  end
  m.n = (m.n or 0) + 1
  table.insert(m.samples, 1, { t = t, e = e, d = d, j = j })
  while #m.samples > R.MAX_SAMPLES do table.remove(m.samples) end
  return true
end

-- A price seen at the trainer (the confirmation shows it). Corrects the clock only where it disagrees.
function R.Seen(kind, cost, t, quiet)
  kind = kind or "talents"
  cost, t = num(cost), t or now()
  if not (me and cost) then return nil end
  local tr = me.tracks[kind]
  if cost <= 0 then
    if tr then tr.lastSeen = { c = 0, t = t } end
    return "free"
  end
  local j = R.TierOf(kind, cost)
  local m = R.Model(kind)
  m.seen = (m.seen or 0) + 1
  local verdict
  if not tr then
    tr = { k = j, t = t, phase = "seen" }
    me.tracks[kind] = tr
    verdict = "new"
  else
    local predicted = R.TierAt(kind, tr, t)
    R.LearnStep(kind, tr, j, t)
    if predicted == j then
      verdict = "match"
    else
      verdict = (predicted and j < predicted) and "lower" or "higher"
      if tr.phase == "respec" and j <= tr.k then
        -- keep the clock's start (the respec), fix the steps so that the price at t is the one seen
        tr.k = j + math.floor(math.max(0, t - tr.t) / R.Interval(kind))
      else
        tr.k, tr.t, tr.phase = j, t, "seen"
      end
    end
  end
  tr.lastSeen = { c = cost, t = t }
  if not quiet then R.SaveAlt(); R.Changed("seen") end
  return verdict
end

-- A respec was paid at time t. The price goes one step up and the clock starts again.
function R.Paid(kind, cost, t, extra)
  kind = kind or "talents"
  cost, t = num(cost) or 0, t or now()
  if not me then return nil end
  local e = { t = t, kind = kind, cost = cost, group = extra and extra.group, groups = extra and extra.groups,
    build = extra and extra.build, manual = extra and extra.manual or nil }
  if cost <= 0 then
    e.free = true
  else
    local old = me.tracks[kind]
    local justSeen = old and old.lastSeen and old.lastSeen.c == cost and math.abs(t - (old.lastSeen.t or 0)) < R.PENDING_LIFE
    if not justSeen then R.Seen(kind, cost, t, true) end   -- the confirmation already taught this price
    local tr = me.tracks[kind]
    local j = R.TierOf(kind, cost)
    local k2, sure = R.NextTier(kind, j)
    tr.k, tr.t, tr.phase, tr.atTop = k2, t, "respec", (k2 == j and not sure) or nil
    tr.paid, tr.paidAt = cost, t
    me.spent[kind] = (me.spent[kind] or 0) + cost
    e.next = R.Model(kind).tiers[k2]
  end
  table.insert(me.history, 1, e)
  while #me.history > R.MAX_HISTORY do table.remove(me.history) end
  R.SaveAlt()
  R.Changed("paid")
  return e
end

-- The trainer --------------------------------------------------------------------------------------------------------------------
-- A gossip option clicked: remember what kind of respec the next confirmation is about.
function R.OnGossipSelect(optionID)
  optionID = num(optionID)
  if not optionID then return end
  local G = C_GossipInfo
  local opts = G and call(G.GetOptions)
  if type(opts) ~= "table" then return end
  for _, o in ipairs(opts) do
    if type(o) == "table" and num(o.gossipOptionID) == optionID then
      local kind = R.Classify(o.name)
      if kind then session.intent = { kind = kind, at = clockNow() } end
      return
    end
  end
end

function R.OnGossipSelectIndex(index)
  index = num(index)
  if not index then return end
  local G = C_GossipInfo
  local opts = G and call(G.GetOptions)
  local o = type(opts) == "table" and opts[index]
  local kind = type(o) == "table" and R.Classify(o.name)
  if kind then session.intent = { kind = kind, at = clockNow() } end
end

-- The respec options the open gossip window offers: { kind = true }.
function R.GossipKinds()
  local out, any = {}, false
  local G = C_GossipInfo
  local opts = G and call(G.GetOptions)
  if type(opts) == "table" then
    for _, o in ipairs(opts) do
      local kind = type(o) == "table" and R.Classify(o.name)
      if kind then out[kind] = true; any = true end
    end
  elseif GetGossipOptions then
    local list = { call(GetGossipOptions) }
    for i = 1, #list do
      local kind = R.Classify(list[i])
      if kind then out[kind] = true; any = true end
    end
  end
  return out, any
end

-- The kind of a CONFIRM_TALENT_WIPE: the option just clicked names it; else the respec type (12.x passes one).
function R.WipeKind(respecType)
  local it = session.intent
  if it and clockNow() - (it.at or 0) <= R.INTENT_LIFE then return it.kind end
  respecType = num(respecType)
  if respecType == nil or respecType == 0 or respecType == 1 then return "talents" end
  return nil
end

-- The trainer shows a price: note it, wait for the payment, show the advisor.
function R.OnConfirm(kind, cost, source)
  cost = num(cost)
  if not (me and kind and cost) then return nil end
  local t = now()
  local before = R.Price(kind, t)
  local verdict = R.Seen(kind, cost, t, true)
  session.pending = {
    kind = kind, cost = cost, at = clockNow(), t = t, money = R.Money_(), points = R.Unspent(), source = source,
    build = R.Build(), group = R.SpecGroup(), groups = R.NumGroups(), verdict = verdict, expected = before,
  }
  session.intent = nil
  session.lastMoney = session.pending.money
  R.SaveAlt()
  R.Changed("confirm")
  if not R.Paused() and not inCombat() and R.ShowAdvisor and db.opts.auto then
    R.ShowAdvisor(session.pending)
  elseif not R.Paused() and not inCombat() and not db.opts.auto then
    say(R.ConfirmLine(session.pending))
  end
  return session.pending
end

function R.OnTalentWipe(cost, respecType)
  local kind = R.WipeKind(respecType)
  if not kind then
    -- a respec type Respecwise does not know: still a price to remember, under its own name
    respecType = num(respecType)
    if not respecType then return end
    kind = "type" .. respecType
    R.KIND_NAME[kind] = R.KIND_NAME[kind] or ("respec type " .. respecType)
  end
  return R.OnConfirm(kind, cost, "wipe")
end

function R.OnGossipConfirm(_, text, cost)
  local kind = R.Classify(text)
  if not kind then return end
  return R.OnConfirm(kind, cost, "gossip")
end

-- Did the pending respec go through? Money down by exactly the price, or (free ones) the points came back.
function R.CheckPaid(reason)
  local p = session.pending
  if not p then return nil end
  if clockNow() - p.at > R.PENDING_LIFE then session.pending = nil; return nil end
  local money = R.Money_()
  local prev = session.lastMoney
  if money then session.lastMoney = money end
  local paid = false
  if p.cost > 0 and money and ((p.money and p.money - money == p.cost) or (reason == "money" and prev and prev - money == p.cost)) then
    paid = true
  end
  if not paid and p.kind ~= "pet" and (reason == "points" or reason == "reset") then
    local pts = R.Unspent()
    local up = pts and p.points and pts > p.points
    if up and (p.cost == 0 or (p.money and money and p.money - money >= p.cost)) then paid = true end
  end
  if not paid then return nil end
  session.pending = nil
  local e = R.Paid(p.kind, p.cost, now(), { group = p.group, groups = p.groups, build = p.build })
  session.receipt = e
  if R.ShowReceipt and not R.Paused() then R.ShowReceipt(e) end
  return e
end

-- Another window where money is spent (trainer, vendor, mail, ...) opened after the confirmation: the player answered it.
-- If it was cancelled ("Cancel is fine"), a later purchase of exactly the same price (a spell at the same trainer) must not
-- be taken for the respec. A payment already made is still recognised first; a confirmation still on screen is kept.
R.ANSWER_GAP = 2
function R.OnOtherWindow()
  local p = session.pending
  if not p then return nil end
  if clockNow() - (p.at or 0) < R.ANSWER_GAP then return nil end
  if R.CheckPaid("money") then return nil end
  if R.CanSeePopups and R.CanSeePopups() and R.VisiblePopup then
    local _, which = R.VisiblePopup()
    if which then return nil end
  end
  session.pending = nil
  return true
end

-- Talents reset by the game (a hotfix refund): logged as free, the price does not move.
function R.OnInvoluntaryReset(isPet)
  if not me then return end
  if session.pending and R.CheckPaid("reset") then return end
  local kind = (isPet == true) and "pet" or "talents"
  local last = me.history[1]
  if last and last.byGame and last.kind == kind and now() - last.t < 60 then return end   -- the event comes in bursts
  table.insert(me.history, 1, { t = now(), kind = kind, cost = 0, free = true, byGame = true })
  while #me.history > R.MAX_HISTORY do table.remove(me.history) end
  R.Changed("free")
end

-- A trainer gossip window with a respec option: one quiet line with the price (opt-in hint, never in combat).
function R.OnGossipShow()
  if not me or R.Paused() or inCombat() or not db.opts.hint then return nil end
  local kinds, any = R.GossipKinds()
  if not any then return nil end
  local lines = {}
  for _, kind in ipairs(R.KINDS) do
    if kinds[kind] and clockNow() - (session.hinted[kind] or -1e9) >= R.HINT_GAP then
      session.hinted[kind] = clockNow()
      lines[#lines + 1] = R.HintLine(kind)
    end
  end
  for _, l in ipairs(lines) do say(l) end
  return lines
end

-- Lines ---------------------------------------------------------------------------------------------------------------------------
function R.PriceText(kind, tr)
  local c, k, sure = R.Price(kind, nil, tr)
  if not c then return nil end
  return (sure == "exact" and "" or "about ") .. R.Money(c), c, k, sure
end

-- "15g now; 10g on 12-11 14:00 (in 2d 3h); back to 1g on 12-30"
function R.ClockText(kind, tr)
  tr = tr or R.Track(kind)
  local p, c = R.PriceText(kind, tr)
  if not p then return nil end
  local out = p .. " now"
  local sched = R.Schedule(kind, 20, tr)
  local t = now()
  local sure = tr.phase == "respec"
  if #sched > 0 then
    local s1 = sched[1]
    out = out .. string.format("; %s %s %s (in %s)", R.Money(s1.c), sure and "on" or "by", R.When(s1.t), R.Dur(s1.t - t))
    local last = sched[#sched]
    if #sched > 1 then out = out .. string.format("; down to %s %s %s", R.Money(last.c), sure and "on" or "by", R.When(last.t)) end
  elseif c then
    out = out .. " (the lowest price)"
  end
  return out
end

function R.HintLine(kind)
  local text = R.ClockText(kind)
  if not text then
    return string.format("unlearning %s: price not seen yet. The trainer's confirmation shows it; Respecwise remembers it from then on.", R.KindName(kind))
  end
  return "unlearning " .. R.KindName(kind) .. ": " .. text .. "."
end

-- What the price was and what it will be after paying, with the catches.
function R.Advice(p)
  local kind, cost = p.kind, p.cost
  local out = {}
  local tr = R.Track(kind)
  local m = R.Model(kind)
  out.cost = cost
  if p.sample then
    return { cost = cost, next = 20 * GOLD, nextSure = true, wait = p.sampleWait, sure = true, dual = true, spent = 21 * GOLD, sample = true }
  end
  if cost <= 0 then out.free = true; out.wait = {}; return out end
  local j = R.TierOf(kind, cost, false)
  if j then
    local k2, sure = R.NextTier(kind, j)
    out.next, out.nextSure, out.atTop = m.tiers[k2], sure, (k2 == j)
  end
  -- waiting: the steps down from now
  out.wait = {}
  local t = now()
  for _, s in ipairs(R.Schedule(kind, 3, tr)) do
    out.wait[#out.wait + 1] = { c = s.c, t = s.t, save = cost - s.c, inSec = s.t - t }
  end
  out.sure = tr and tr.phase == "respec"
  if p.expected and p.expected ~= cost then out.surprise = p.expected end
  if kind == "talents" and (p.groups or 1) > 1 then out.dual = true end
  if kind == "legacy" then
    -- the "Talented" perk: class talents (both specs) must be unlearned first
    local tc = R.Price("talents")
    if tc then
      local tj = R.TierOf("talents", tc, false)
      local second = tj and R.Model("talents").tiers[(R.NextTier("talents", tj))] or tc
      out.legacyTalents = { first = tc, second = second, groups = p.groups or 1 }
    end
  end
  if kind == "talents" then
    local spent = me and me.spent.talents or 0
    if spent > 0 then out.spent = spent end
  end
  return out
end

function R.ConfirmLine(p)
  local a = R.Advice(p)
  if a.free then return "this respec is free." end
  local parts = { "this respec costs " .. R.Money(p.cost) }
  if a.next then parts[#parts + 1] = "the next one " .. (a.nextSure and "" or "at least ") .. R.Money(a.next) end
  if a.wait[1] then
    local w = a.wait[1]
    parts[#parts + 1] = string.format("waiting %s makes it %s (saves %s)", R.Dur(w.inSec), R.Money(w.c), R.Money(w.save))
  end
  if a.dual then parts[#parts + 1] = "both specs share this price" end
  return table.concat(parts, "; ") .. "."
end

-- Plans -----------------------------------------------------------------------------------------------------------------------------
-- n respecs: all now, one per step (the price climbs one and falls back one in between), or from the bottom.
function R.Plan(kind, n)
  kind = kind or "talents"
  n = math.max(1, math.min(20, math.floor(num(n) or 1)))
  local c, k = R.Price(kind)
  local m = R.Model(kind)
  if not c then return nil end
  local res = { n = n, now = 0, steps = {}, weekly = c * n, unknown = false }
  local j = k
  for i = 1, n do
    local price = m.tiers[j]
    res.steps[i] = price
    res.now = res.now + price
    local j2, sure = R.NextTier(kind, j)
    if j2 == j and not sure then res.unknown = true end
    j = j2
  end
  local bottomAt = R.WhenAtMost(kind, m.tiers[1])
  res.bottom, res.bottomAt = m.tiers[1] * n, bottomAt
  res.interval = R.Interval(kind)
  return res
end

function R.PlanLines(kind, n)
  local p = R.Plan(kind, n)
  if not p then return { "the price of unlearning " .. R.KindName(kind) .. " is not known yet: see it once at the trainer, or /rsp seen <gold>." } end
  local parts = {}
  for _, s in ipairs(p.steps) do parts[#parts + 1] = R.Money(s) end
  local out = {}
  out[#out + 1] = string.format("%s now: %s = %s%s.", plural(p.n, "respec"), table.concat(parts, " + "), R.Money(p.now), p.unknown and " (at least)" or "")
  if p.n > 1 then
    out[#out + 1] = string.format("one every %s: %d x %s = %s (the price climbs one step and falls back before the next).",
      R.Dur(p.interval), p.n, R.Money(p.steps[1]), R.Money(p.weekly))
  end
  if p.bottomAt and p.bottomAt > now() then
    out[#out + 1] = string.format("from %s (back at %s), one every %s: %s.", R.When(p.bottomAt), R.Money(p.bottom / p.n), R.Dur(p.interval), R.Money(p.bottom))
  end
  return out
end

-- Characters -------------------------------------------------------------------------------------------------------------------------
function R.SaveAlt()
  if not (db and me) then return end
  local key, name = R.CharKey()
  local _, class = call(UnitClass, "player")
  local c = db.chars[key] or {}
  c.name, c.class, c.level, c.t = name, str(class), num(call(UnitLevel, "player")), now()
  c.groups = R.NumGroups()
  c.tracks = {}
  for kind, tr in pairs(me.tracks) do
    if type(tr) == "table" then c.tracks[kind] = { k = tr.k, t = tr.t, phase = tr.phase } end
  end
  c.spent = 0
  for _, v in pairs(me.spent) do c.spent = c.spent + (num(v) or 0) end
  db.chars[key] = c
end

function R.AltRows()
  local rows = {}
  for key, c in pairs(db.chars) do if type(c) == "table" then rows[#rows + 1] = { key = key, c = c } end end
  table.sort(rows, function(a, b) return (a.c.t or 0) > (b.c.t or 0) end)
  return rows
end

function R.AltLine(c)
  local line = (c.name or "?") .. (c.level and (" (" .. c.level .. ")") or "")
  local tr = c.tracks and c.tracks.talents
  local text = tr and R.ClockText("talents", tr)
  if text then line = line .. ": " .. text else line = line .. ": talents price not seen yet" end
  local lg = c.tracks and c.tracks.legacy
  local lt = lg and R.PriceText("legacy", lg)
  if lt then line = line .. "; legacy " .. lt end
  if (c.groups or 1) > 1 then line = line .. " (dual spec)" end
  if (c.spent or 0) > 0 then line = line .. ", paid so far " .. R.Money(c.spent) end
  return line
end

function R.StatusLine()
  local parts = {}
  local any = false
  for _, kind in ipairs(R.KINDS) do
    local text = R.ClockText(kind)
    if text then any = true; parts[#parts + 1] = R.KindName(kind) .. ": " .. text end
  end
  if not any then parts[1] = "no respec price seen yet on this character (the trainer's confirmation shows it, or /rsp seen <gold>)" end
  if R.Paused() then parts[#parts + 1] = "paused" end
  return table.concat(parts, " | ") .. "."
end

-- Manual entries ----------------------------------------------------------------------------------------------------------------------
-- "/rsp seen 15 [legacy|pet]": the trainer asks this much now (for respecs before Respecwise).
-- "/rsp paid 15 [days ago] [legacy|pet]": you paid this much, n days ago (default now).
local function kindArg(words)
  for i, w in ipairs(words) do
    for _, k in ipairs(R.KINDS) do
      if w == k or w == k:gsub("s$", "") or (k == "legacy" and w == "leg") then table.remove(words, i); return k end
    end
  end
  return "talents"
end
R.kindArg = kindArg

local function split(s)
  local out = {}
  for w in (s or ""):gmatch("%S+") do out[#out + 1] = w:lower() end
  return out
end

function R.ManualSeen(arg)
  local w = split(arg)
  local kind = kindArg(w)
  local c = R.ParseMoney(w[1])
  if not c or c <= 0 or c > 1000 * GOLD then say("usage: /rsp seen <gold> [legacy|pet] - the price the trainer asks now"); return end
  local v = R.Seen(kind, c, now())
  say(string.format("noted: unlearning %s costs %s now%s. %s", R.KindName(kind), R.Money(c),
    v == "match" and " (as expected)" or "", R.HintLine(kind)))
  return v
end

function R.ManualPaid(arg)
  local w = split(arg)
  local kind = kindArg(w)
  local c = R.ParseMoney(w[1])
  local days = tonumber(w[2] or "0")
  if not c or c <= 0 or c > 1000 * GOLD or not days or days < 0 or days > 365 then
    say("usage: /rsp paid <gold> [days ago] [legacy|pet] - a respec you paid (before Respecwise, or one it missed)"); return
  end
  local t = now() - math.floor(days * R.DAY)
  local tr = me.tracks[kind]
  if tr and tr.phase == "respec" and num(tr.t) and tr.t > t then
    say("you already have a later respec on record (" .. R.When(tr.t) .. "); only the newest one sets the clock."); return
  end
  local e = R.Paid(kind, c, t, { group = R.SpecGroup(), groups = R.NumGroups(), manual = true })
  say(string.format("noted: %s paid for %s on %s. %s", R.Money(c), R.KindName(kind), R.When(t), R.HintLine(kind)))
  return e
end

function R.WhenCommand(arg)
  local w = split(arg)
  local kind = kindArg(w)
  local c = R.ParseMoney(w[1])
  if not c then say("usage: /rsp when <gold> [legacy|pet] - the date unlearning costs this much or less"); return end
  local t = R.WhenAtMost(kind, c)
  if not R.Track(kind) then say(R.HintLine(kind)); return end
  if not t then say(string.format("unlearning %s never costs %s or less (lowest known price %s).", R.KindName(kind), R.Money(c), R.Money(R.Model(kind).tiers[1]))); return end
  if t <= now() then say(string.format("unlearning %s already costs %s or less: %s.", R.KindName(kind), R.Money(c), (R.PriceText(kind)))); return end
  local sure = R.Track(kind).phase == "respec"
  say(string.format("unlearning %s costs %s or less %s %s (in %s), if you do not respec before.", R.KindName(kind), R.Money(c),
    sure and "from" or "by", R.When(t), R.Dur(t - now())))
  return t
end

-- Changes and init -------------------------------------------------------------------------------------------------------------------
local listeners = {}
function R.OnChange(fn) listeners[#listeners + 1] = fn end
function R.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

R.DEFAULTS = { auto = true, hint = true, sound = false }

local function cleanTiers(list)
  local out, seen = {}, {}
  if type(list) == "table" then
    for _, c in ipairs(list) do
      if type(c) == "number" and c > 0 and not seen[c] then seen[c] = true; out[#out + 1] = math.floor(c) end
    end
  end
  table.sort(out)
  return out
end

function R.Init()
  RespecwiseDB = type(RespecwiseDB) == "table" and RespecwiseDB or {}
  db = RespecwiseDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(R.DEFAULTS) do if type(db.opts[k]) ~= "boolean" then db.opts[k] = v end end
  db.model = type(db.model) == "table" and db.model or {}
  for kind, m in pairs(db.model) do
    if type(kind) ~= "string" or type(m) ~= "table" then
      db.model[kind] = nil
    else
      m.tiers = cleanTiers(m.tiers)
      if #m.tiers == 0 and R.DEFAULT_TIERS[kind] then for i, c in ipairs(R.DEFAULT_TIERS[kind]) do m.tiers[i] = c end end
      m.samples = type(m.samples) == "table" and m.samples or {}
      if type(m.lo) ~= "number" or m.lo <= 0 then m.lo = nil end
      if type(m.hi) ~= "number" or m.hi <= 0 then m.hi = nil end
      if type(m.fixed) ~= "number" or m.fixed < 3600 then m.fixed = nil end
      if type(m.n) ~= "number" then m.n = 0 end
    end
  end
  db.chars = type(db.chars) == "table" and db.chars or {}
  for k, v in pairs(db.chars) do
    if type(k) ~= "string" or type(v) ~= "table" then
      db.chars[k] = nil
    else
      if type(v.name) ~= "string" then v.name = nil end
      if type(v.level) ~= "number" then v.level = nil end
      if type(v.spent) ~= "number" then v.spent = nil end
      if type(v.groups) ~= "number" then v.groups = nil end
      if type(v.t) ~= "number" then v.t = nil end
      if type(v.tracks) ~= "table" then v.tracks = nil
      else
        for kind, tr in pairs(v.tracks) do
          if type(tr) ~= "table" or type(tr.k) ~= "number" or type(tr.t) ~= "number" or tr.k < 1 then v.tracks[kind] = nil end
        end
      end
    end
  end
  RespecwiseCharDB = type(RespecwiseCharDB) == "table" and RespecwiseCharDB or {}
  me = RespecwiseCharDB
  me.tracks = type(me.tracks) == "table" and me.tracks or {}
  for kind, tr in pairs(me.tracks) do
    if type(kind) ~= "string" or type(tr) ~= "table" or type(tr.k) ~= "number" or type(tr.t) ~= "number" or tr.k < 1 then
      me.tracks[kind] = nil
    else
      tr.k = math.floor(tr.k)
      if tr.phase ~= "respec" then tr.phase = "seen" end
    end
  end
  me.history = type(me.history) == "table" and me.history or {}
  for i = #me.history, 1, -1 do
    local e = me.history[i]
    if type(e) ~= "table" or type(e.t) ~= "number" or type(e.cost) ~= "number" then table.remove(me.history, i)
    else
      if type(e.build) ~= "string" then e.build = nil end
      if type(e.kind) ~= "string" then e.kind = "talents" end
      if type(e.group) ~= "number" then e.group = nil end
      if type(e.groups) ~= "number" then e.groups = nil end
    end
  end
  while #me.history > R.MAX_HISTORY do table.remove(me.history) end
  me.spent = type(me.spent) == "table" and me.spent or {}
  for k, v in pairs(me.spent) do if type(v) ~= "number" then me.spent[k] = nil end end
  R.db, R.me = db, me
end

function R.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if R.HideAll then R.HideAll() end
    say("paused on this character: nothing shows by itself (prices are still noted). /rsp on to resume.")
  else
    say("on. " .. R.StatusLine())
  end
  R.Changed("paused")
end

function R.OnCombat(on)
  session.combat = on
  if on and R.HideForCombat then R.HideForCombat() end
end

-- Slash -----------------------------------------------------------------------------------------------------------------------------
R.HELP = {
  "/rsp - open the window (price clock, plan, receipts, your characters, what was learned)",
  "/rsp status - the price now and when it drops   /rsp alts - every character's price",
  "/rsp when <gold> [legacy|pet] - the date it costs this much or less",
  "/rsp plan <n> [legacy|pet] - n respecs now, one a week, or from the bottom",
  "/rsp seen <gold> [legacy|pet] - the price the trainer asks now (for respecs before Respecwise)",
  "/rsp paid <gold> [days ago] [legacy|pet] - add a respec it did not see",
  "/rsp history - what you paid   /rsp model - the rule as learned   /rsp test - a sample panel",
  "/rsp auto on|off - the panel beside the trainer's confirmation (off: a chat line)   /rsp hint on|off - one line at the trainer",
  "/rsp sound on|off   /rsp off | on - pause or resume on this character   /rsp forget - clear this character's clock and receipts",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function R.HistoryLines(n)
  local out = {}
  for i = 1, math.min(n or 10, #me.history) do
    local e = me.history[i]
    local what = e.free and (e.byGame and "talents reset by the game (free)" or "free respec")
      or (R.Money(e.cost) .. " for " .. R.KindName(e.kind))
    local extra = {}
    if e.build then extra[#extra + 1] = "was " .. e.build end
    if (e.groups or 1) > 1 and e.group then extra[#extra + 1] = "spec " .. e.group end
    if e.manual then extra[#extra + 1] = "added by hand" end
    out[#out + 1] = string.format("%s  %s%s", R.When(e.t), what, #extra > 0 and (" (" .. table.concat(extra, ", ") .. ")") or "")
  end
  return out
end

function R.ModelLines(kind)
  kind = kind or "talents"
  local m = R.Model(kind)
  local out = {}
  local tiers = {}
  for _, c in ipairs(m.tiers) do tiers[#tiers + 1] = R.Money(c) end
  out[#out + 1] = R.KindName(kind) .. " price steps: " .. (#tiers > 0 and table.concat(tiers, ", ") or "none seen yet")
    .. (R.CAP_KNOWN[kind] and "" or " (the top is not known)")
  local I = R.Interval(kind)
  local bounds = ""
  if m.lo or m.hi then
    bounds = string.format(" (seen: longer than %s%s)", R.Dur(m.lo or 0), m.hi and (", at most " .. R.Dur(m.hi)) or "")
  end
  out[#out + 1] = string.format("one step down every %s without a respec, counted from the respec%s; %s.", R.Dur(I), bounds,
    (m.n or 0) > 0 and (plural(m.n, "check") .. " against prices seen") or "not checked against a price yet")
  if (m.conflicts or 0) > 0 then out[#out + 1] = "the rule changed at least once (" .. plural(m.conflicts, "sighting") .. " did not fit the earlier ones)." end
  return out
end

function R.Slash(input)
  if not me then return end
  local cmd, arg = ((input or ""):match("^%s*(.-)%s*$")):match("^(%S*)%s*(.-)$")
  cmd, arg = (cmd or ""):lower(), (arg or "")
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then R.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then R.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(R.HELP) do say(l) end
  elseif cmd == "" and R.Paused() then say("paused - /rsp on to resume")
  elseif cmd == "" or cmd == "show" then
    if R.Toggle then R.Toggle() else say(R.StatusLine()) end
  elseif cmd == "status" then say(R.StatusLine())
  elseif cmd == "when" then R.WhenCommand(larg)
  elseif cmd == "plan" then
    local w = split(larg)
    local kind = kindArg(w)
    for _, l in ipairs(R.PlanLines(kind, tonumber(w[1] or "1") or 1)) do say(l) end
  elseif cmd == "seen" or cmd == "set" then R.ManualSeen(larg)
  elseif cmd == "paid" then R.ManualPaid(larg)
  elseif cmd == "history" or cmd == "log" then
    if #me.history == 0 then say("no respecs recorded yet on this character.") end
    for _, l in ipairs(R.HistoryLines(math.max(1, math.min(R.MAX_HISTORY, tonumber(larg) or 10)))) do say(l) end
  elseif cmd == "alts" or cmd == "chars" then
    R.SaveAlt()
    for _, r in ipairs(R.AltRows()) do say(R.AltLine(r.c)) end
  elseif cmd == "model" or cmd == "rule" then
    for _, kind in ipairs(R.KINDS) do for _, l in ipairs(R.ModelLines(kind)) do say(l) end end
  elseif cmd == "test" then
    if R.Paused() then say("paused - /rsp on to resume"); return end
    if inCombat() then say("after combat."); return end
    local p = R.Sample()
    if not (R.ShowAdvisor and R.ShowAdvisor(p)) then say("sample: " .. R.ConfirmLine(p)) end
  elseif cmd == "auto" or cmd == "hint" or cmd == "sound" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    R.Changed("opts")
  elseif cmd == "forget" then
    if larg ~= "yes" then say("this clears this character's price clock and receipts. Type /rsp forget yes to do it."); return end
    me.tracks, me.history, me.spent = {}, {}, {}
    session.pending = nil
    R.SaveAlt()
    say("cleared this character's price clock and receipts.")
    R.Changed("forget")
  else
    for _, l in ipairs(R.HELP) do say(l) end
  end
end

-- A sample confirmation for /rsp test (nothing stored): 15g now, the next step in 2 days.
function R.Sample()
  return { sample = true, kind = "talents", cost = 15 * GOLD, groups = 2, group = 1, at = clockNow(), t = now(),
    sampleWait = { { c = 10 * GOLD, inSec = 2 * R.DAY + 3 * 3600, save = 5 * GOLD }, { c = 5 * GOLD, inSec = 9 * R.DAY + 3 * 3600, save = 10 * GOLD } } }
end

-- Event frame ------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
R.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_LOGOUT", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "CONFIRM_TALENT_WIPE", "CONFIRM_PET_UNLEARN", "GOSSIP_CONFIRM", "GOSSIP_SHOW", "GOSSIP_CLOSED", "PLAYER_MONEY",
  "CHARACTER_POINTS_CHANGED", "PLAYER_TALENT_UPDATE", "TALENTS_INVOLUNTARILY_RESET", "ACTIVE_TALENT_GROUP_CHANGED",
  "TRAINER_SHOW", "MERCHANT_SHOW", "MAIL_SHOW", "AUCTION_HOUSE_SHOW", "TRADE_SHOW" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local hooked = false
function R.Hook()
  if hooked or not hooksecurefunc then return end
  local G = C_GossipInfo
  if G and type(G.SelectOption) == "function" then
    pcall(hooksecurefunc, G, "SelectOption", function(id) pcall(R.OnGossipSelect, id) end)
    hooked = true
  end
  if G and type(G.SelectOptionByIndex) == "function" then
    pcall(hooksecurefunc, G, "SelectOptionByIndex", function(i) pcall(R.OnGossipSelectIndex, i) end)
    hooked = true
  end
end

-- Is a slash command free (not used by the game or another addon)?
function R.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "RESPECWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function R.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Respecwise" then return end
    R.Init()
    -- /respecwise always; the short /rsp only when no other addon or the game uses it
    SLASH_RESPECWISE1 = "/respecwise"
    if R.SlashFree("/rsp") then SLASH_RESPECWISE2 = "/rsp" else SLASH_RESPECWISE2 = nil end
    SlashCmdList.RESPECWISE = R.Slash
    R.Hook()
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and call(InCombatLockdown) == true or false
    R.SaveAlt()
  elseif event == "PLAYER_LOGOUT" then R.SaveAlt()
  elseif event == "PLAYER_REGEN_DISABLED" then R.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then R.OnCombat(false)
  elseif event == "CONFIRM_TALENT_WIPE" then R.OnTalentWipe(...)
  elseif event == "CONFIRM_PET_UNLEARN" then R.OnConfirm("pet", (...), "pet")
  elseif event == "GOSSIP_CONFIRM" then R.OnGossipConfirm(...)
  elseif event == "GOSSIP_SHOW" then R.OnOtherWindow(); R.OnGossipShow()
  elseif event == "TRAINER_SHOW" or event == "MERCHANT_SHOW" or event == "MAIL_SHOW" or event == "AUCTION_HOUSE_SHOW"
    or event == "TRADE_SHOW" then R.OnOtherWindow()
  elseif event == "GOSSIP_CLOSED" then session.intent = nil
  elseif event == "PLAYER_MONEY" then
    if session.pending then R.CheckPaid("money") else session.lastMoney = R.Money_() end
  elseif event == "CHARACTER_POINTS_CHANGED" or event == "PLAYER_TALENT_UPDATE" then R.CheckPaid("points")
  elseif event == "TALENTS_INVOLUNTARILY_RESET" then R.OnInvoluntaryReset((...))
  elseif event == "ACTIVE_TALENT_GROUP_CHANGED" then R.SaveAlt()
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(R.OnEvent, ...)
  if not ok and R.debug then say("error: " .. tostring(err)) end
end)
