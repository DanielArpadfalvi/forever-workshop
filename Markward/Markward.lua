-- Markward: did that battleground pay you what it usually does?
-- On WoW: Forever every battleground pays Marks of Honor, reputation with its battleground faction and honor. Players
-- keep reporting matches that paid less (Alterac Valley wins without marks, a Darkspear Islands flag win with one rep
-- tick missing), and a Mark of Honor is Unique (30): marks that do not fit are not carried.
-- * Before a match Markward reads your marks, the battleground's reputation and your honor out in the world; after the
--   match it reads them again and shows what the match paid.
-- * It compares that with what the same battleground and result usually paid you (your own history), or with the
--   reported rule (3 marks for a win, 1 for a loss) until you have 3 of your own. Shortfalls get a neutral note and a
--   plain-text note you can copy into a ticket.
-- * When you queue, it warns if your marks for that battleground would go over 30.
-- * Tooltips on Mark of Honor items: how many you hold, how many fit, what a win or loss usually gives, and alts.
-- Read-only: bags, reputation and currency reads outside battlegrounds, no item moves, no protected calls, no chat posts,
-- no addon messages, no combat log.
Markward = {}
local M = Markward
M.VERSION = "0.1.1"
M.CAP = 30                -- every Mark of Honor is Unique (30) on Forever (Wowhead Forever item data, Dec 2026)
M.MAX_MATCHES = 300
M.MAX_CHARS = 50
M.MIN_SAMPLES = 3         -- own matches needed before "usual" comes from your history
M.USUAL_LAST = 10         -- the newest matches used for "usual"
M.QUIET = 10              -- seconds after login or /reload with nothing in chat
M.BASE_TTL = 2 * 3600     -- a "before" reading older than this is not used
M.FINAL_DELAY = 3         -- seconds after leaving before the "after" reading
M.FINAL_TRIES = 3
M.STALE = 15 * 60         -- a match not seen for this long before the "after" reading: amounts unknown
M.LATE_DAYS = 7           -- marks that arrive later are matched to short matches this recent
M.RESUME = 4 * 3600       -- a saved match in progress older than this is dropped at login
M.LATE_JOIN = 120         -- entered a match that had already run this long: joined late, no verdict
M.REP_SPREAD = 0.2        -- reputation is judged only when your usual varies by at most this share of the median
M.REP_TOL = 0.05          -- and only when it is lower than your lowest by more than this share

-- The battlegrounds. Mark item IDs and the classic faction IDs are fixed; the Darkspear Islands factions come from
-- Wowhead's Forever data and are only used when the game's own faction name matches (verify = true).
M.BGS = {
  { key = "WSG", name = "Warsong Gulch", mark = 20558, inst = 489,
    rep = { Horde = { id = 889, name = "Warsong Outriders" }, Alliance = { id = 890, name = "Silverwing Sentinels" } } },
  { key = "AB", name = "Arathi Basin", mark = 20559, inst = 529,
    rep = { Horde = { id = 510, name = "The Defilers" }, Alliance = { id = 509, name = "The League of Arathor" } } },
  { key = "AV", name = "Alterac Valley", mark = 20560, inst = 30,
    rep = { Horde = { id = 729, name = "Frostwolf Clan" }, Alliance = { id = 730, name = "Stormpike Guard" } } },
  { key = "DI", name = "Darkspear Islands", alt = { "Darkspear Isles" }, mark = 274895, verify = true,
    rep = { Horde = { id = 2798, name = "Darkspear Raiders" }, Alliance = { id = 2799, name = "Theramore Expeditionary Force" } } },
}
-- The reported rule until you have your own history: players on the Forever forum report 3 marks for a win and 1 for a
-- loss ("if you win and get 3 marks", t/2444206; "2 honor and a mark for a 20 minute loss", t/2439949).
M.RULE = { win = 3, loss = 1 }
M.RULE_SOURCE = "reported by players on the Forever forum"
M.HONOR_IDS = { 1792, 1901, 392 }

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v)
  if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end
end
M.isSecret, M.str, M.num = isSecret, str, num
local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
M.call = call

local db, me
local session = { combat = false, notes = {}, loginAt = nil, capNoted = {}, snapToken = 0, finalToken = 0,
  bagToken = 0, flushToken = 0 }
M.session = session

local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
M.esc = esc
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffe0b050Markward:|r " .. msg) end end
M.say = say
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
M.plural = plural
local function signed(n) if not n then return "?" end return (n >= 0 and "+" or "") .. n end
M.signed = signed
function M.Now() return num(call(time)) or 0 end
function M.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown ~= nil and InCombatLockdown() == true
end
M.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end

-- Chat notes wait for the end of a fight and for the quiet window after login or /reload.
local function quietLeft()
  if not session.loginAt then return 0 end
  return math.max(0, session.loginAt + M.QUIET - M.Now())
end
M.QuietLeft = quietLeft
function M.Note(msg)
  if M.Paused() then return false end
  if inCombat() or quietLeft() > 0 then
    session.notes[#session.notes + 1] = msg
    if not inCombat() then
      session.flushToken = session.flushToken + 1
      local tok = session.flushToken
      after(quietLeft() + 0.5, function() if tok == session.flushToken then M.FlushNotes() end end)
    end
    return false
  end
  say(msg)
  return true
end
function M.FlushNotes()
  if inCombat() or quietLeft() > 0 or M.Paused() then return 0 end
  local list = session.notes
  session.notes = {}
  for _, m in ipairs(list) do say(m) end
  return #list
end

-- Battlegrounds ---------------------------------------------------------------------------------------------------------
function M.BgByKey(k) for _, b in ipairs(M.BGS) do if b.key == k then return b end end end
function M.BgByName(name)
  name = str(name)
  if not name then return nil end
  for _, b in ipairs(M.BGS) do
    if b.name == name then return b end
    for _, a in ipairs(b.alt or {}) do if a == name then return b end end
  end
end
function M.BgByInstance(id)
  id = num(id)
  if not id then return nil end
  for _, b in ipairs(M.BGS) do if b.inst == id then return b end end
end
function M.BgByMark(itemID)
  itemID = num(itemID)
  for _, b in ipairs(M.BGS) do if b.mark == itemID then return b end end
end

function M.MyFaction()
  local f = str(call(UnitFactionGroup, "player"))
  if f == "Horde" or f == "Alliance" then return f end
end

function M.CharKey()
  local name, realm = call(UnitFullName, "player")
  name = str(name) or str(call(UnitName, "player")) or "?"
  realm = str(realm) or str(call(GetNormalizedRealmName)) or str(call(GetRealmName)) or ""
  realm = realm:gsub("[%s%-]", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end

-- Reads -------------------------------------------------------------------------------------------------------------------
-- Marks: in your bags (what a match adds to) and in total with the bank (what Unique (30) counts). nil = unknown.
local function itemCount(id, bank)
  local C = C_Item
  local f = (C and C.GetItemCount) or rawget(_G, "GetItemCount")
  local n = num(call(f, id, bank and true or false))
  if n and n >= 0 then return math.floor(n) end
end
M.ItemCount = itemCount
function M.MarkCounts(bg)
  local bags = itemCount(bg.mark, false)
  local total = itemCount(bg.mark, true)
  if total and bags and total < bags then total = nil end
  return bags, total
end

-- Reputation with a battleground's faction: { v = value, exalted = bool, name = string }, nil when unknown.
function M.RepRead(def)
  if not def then return nil end
  local R = C_Reputation
  local name, v, reaction, top
  if R and R.GetFactionDataByID then
    local d = call(R.GetFactionDataByID, def.id)
    if type(d) == "table" then
      name, v, reaction, top = str(d.name), num(d.currentStanding), num(d.reaction), num(d.nextReactionThreshold)
    end
  end
  if v == nil and rawget(_G, "GetFactionInfoByID") then
    local n, _, standing, _, barMax, value = call(GetFactionInfoByID, def.id)
    name, v, reaction, top = str(n), num(value), num(standing), num(barMax)
  end
  if v == nil then return nil end
  return { v = v, exalted = (reaction ~= nil and reaction >= 8) or false, name = name }
end
-- The faction for this battleground and side; a "verify" faction is used only when the game's name matches.
function M.RepDef(bg, faction)
  local def = bg and faction and bg.rep[faction]
  return def
end
function M.Rep(bg, faction)
  local def = M.RepDef(bg, faction)
  local r = M.RepRead(def)
  if r and bg.verify and r.name ~= def.name then return nil end
  return r
end

-- Honor is a currency; different clients expose it differently: try them in turn. Returns quantity, max (0 = none).
function M.Honor()
  local C = C_CurrencyInfo
  local legacy = rawget(_G, "GetHonorCurrency")
  if legacy then
    local v = num(call(legacy))
    if v then return v, 0 end
  end
  if not (C and C.GetCurrencyInfo) then return nil end
  local ids = {}
  local K = Constants and Constants.CurrencyConsts
  if K then ids[#ids + 1] = K.CLASSIC_HONOR_CURRENCY_ID; ids[#ids + 1] = K.HONOR_CURRENCY_ID end
  for _, id in ipairs(M.HONOR_IDS) do ids[#ids + 1] = id end
  for _, id in ipairs(ids) do
    if num(id) then
      local info = call(C.GetCurrencyInfo, id)
      if type(info) == "table" then
        local q, name = num(info.quantity), str(info.name)
        if q and (not name or name:lower():find("honor", 1, true)) then return q, num(info.maxQuantity) or 0 end
      end
    end
  end
end

-- Free slots in the general bags (bag 0-4, family 0); the 12.x reagent bag and profession bags do not count.
function M.FreeSlots()
  local C = C_Container
  local f = (C and C.GetContainerNumFreeSlots) or rawget(_G, "GetContainerNumFreeSlots")
  if not f then return nil end
  local last = num(rawget(_G, "NUM_BAG_SLOTS")) or 4
  if last > 4 then last = 4 end
  local total = 0
  for bag = 0, last do
    local free, family = call(f, bag)
    free, family = num(free), num(family)
    if free == nil then return nil end
    if family == nil or family == 0 then total = total + free end
  end
  return total
end

-- One reading of everything a match can pay. Parts that cannot be read stay nil (unknown, never zero).
function M.Snapshot(faction)
  faction = faction or M.MyFaction()
  local s = { t = M.Now(), char = M.CharKey(), faction = faction, marks = {}, rep = {} }
  for _, bg in ipairs(M.BGS) do
    local bags, total = M.MarkCounts(bg)
    if bags then s.marks[bg.key] = { b = bags, t = total } end
    local r = M.Rep(bg, faction)
    if r then s.rep[bg.key] = { v = r.v, x = r.exalted or nil } end
  end
  local h, hmax = M.Honor()
  s.honor, s.hmax = h, hmax
  s.free = M.FreeSlots()
  return s
end

-- What a match paid: after minus before, part by part. A part unknown on either side stays unknown.
function M.Diff(before, after, bgKey)
  local got = {}
  if not (before and after) then return got end
  local b, a = before.marks and before.marks[bgKey], after.marks and after.marks[bgKey]
  if b and a and num(b.b) and num(a.b) then got.marks = a.b - b.b end
  local rb, ra = before.rep and before.rep[bgKey], after.rep and after.rep[bgKey]
  if rb and ra and num(rb.v) and num(ra.v) then got.rep = ra.v - rb.v end
  if num(before.honor) and num(after.honor) then got.honor = after.honor - before.honor end
  return got
end

-- Usual pay -------------------------------------------------------------------------------------------------------------
local function median(list)
  local s = {}
  for i, v in ipairs(list) do s[i] = v end
  table.sort(s)
  local n = #s
  if n == 0 then return nil end
  if n % 2 == 1 then return s[(n + 1) / 2] end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end
M.Median = median

-- Matches that can teach "usual": same battleground and result, amounts known, not limited by a cap.
local function teaches(m, bgKey, result, kind, char, skip)
  if m == skip or m.bg ~= bgKey or m.result ~= result or type(m.got) ~= "table" then return false end
  if m.lj then return false end   -- joined late: not a full match
  if kind == "marks" then
    -- full bags or marks that came later: what the bags showed is not what the match paid
    local v = m.v and m.v.marks
    if v == "full" or v == "late" then return false end
    return num(m.got.marks) ~= nil and m.got.marks >= 0 and not (m.cap and m.cap.marks)
  end
  if kind == "rep" then
    return num(m.got.rep) ~= nil and m.got.rep >= 0 and not (m.cap and m.cap.rep) and (char == nil or m.char == char)
  end
  return false
end

-- { n, med, lo, hi } from your newest matches, or nil with fewer than M.MIN_SAMPLES.
-- Marks are the same for everyone; reputation is per character (racials and bonuses differ).
-- Matches already flagged short (or low) do not teach "usual", so one bad match cannot hide the next. But M.CHANGED_RUN
-- flagged matches in a row mean the amount has most likely changed: from there on only that run and newer matches count.
M.CHANGED_RUN = 5
local FLAG = { marks = "short", rep = "low" }
function M.Usual(bgKey, result, kind, char, skip)
  if not db then return nil end
  local vals, run, changed = {}, {}, false
  for _, m in ipairs(db.matches) do
    if teaches(m, bgKey, result, kind, char, skip) then
      -- short only against the player-reported rule is not an anomaly in your own history: it teaches
      local flagged = m.v and m.v[kind] == FLAG[kind] and not (kind == "marks" and m.u and m.u.msrc == "rule")
      if flagged then
        run[#run + 1] = m.got[kind]
      else
        if #run >= M.CHANGED_RUN then break end   -- older matches belong to the old amount
        run = {}
        vals[#vals + 1] = m.got[kind]
        if #vals >= M.USUAL_LAST then break end
      end
    end
  end
  if #run >= M.CHANGED_RUN then
    changed = true
    for _, v in ipairs(run) do if #vals < M.USUAL_LAST then vals[#vals + 1] = v end end
  end
  if #vals < M.MIN_SAMPLES then return nil, #vals end
  local lo, hi = vals[1], vals[1]
  for _, v in ipairs(vals) do if v < lo then lo = v end if v > hi then hi = v end end
  return { n = #vals, med = median(vals), lo = lo, hi = hi, changed = changed }, #vals
end

-- Expected marks for a battleground and result: { v, src = "mine"|"rule", n }.
function M.ExpectedMarks(bgKey, result, skip)
  local u, n = M.Usual(bgKey, result, "marks", nil, skip)
  if u then return { v = math.floor(u.med), src = "mine", n = u.n } end
  if M.RULE[result] then return { v = M.RULE[result], src = "rule", n = n or 0 } end
  return nil
end

-- The verdict for one finished match. Sets m.v (marks, rep) and m.u (what usual was).
-- marks: ok | short | capped | nodata | unknown | none (left early or unknown result)
-- rep: ok | low | capped | nodata | unknown | none
function M.Judge(m)
  m.v, m.u, m.cap = { marks = "none", rep = "none" }, {}, m.cap or {}
  local bg = M.BgByKey(m.bg)
  if not bg or (m.result ~= "win" and m.result ~= "loss") then
    if not bg then m.v.marks, m.v.rep = "unknown", "unknown" end
    return m
  end
  -- joined a match already under way: less than a full match is expected, so no verdict
  if m.lj then return m end
  local got = m.got or {}
  -- marks
  local exp = M.ExpectedMarks(m.bg, m.result, m)
  local before = m.before and num(m.before.mt) or (m.before and num(m.before.mb))
  if got.marks == nil or got.marks < 0 then
    m.v.marks = "unknown"
  elseif not exp then
    m.v.marks = "nodata"
  else
    m.u.marks, m.u.msrc, m.u.mn = exp.v, exp.src, exp.n
    local room = before and math.max(0, M.CAP - before) or nil
    if got.marks >= exp.v then
      m.v.marks = "ok"
    elseif room and got.marks >= room and room < exp.v then
      m.v.marks, m.cap.marks = "capped", true
    elseif m.free == 0 then
      -- no free bag slot at the end: the rest may come by mail, so this is not called short
      m.v.marks = "full"
    else
      m.v.marks = "short"
    end
  end
  -- reputation
  if got.rep == nil or got.rep < 0 then
    m.v.rep = "unknown"
  elseif (m.before and m.before.rx) or (m.after and m.after.rx) then
    -- exalted before, or reached during the match: the bar stops, so less is not a shortfall
    m.v.rep, m.cap.rep = "capped", true
  else
    local u, n = M.Usual(m.bg, m.result, "rep", m.char, m)
    if not u then
      m.v.rep, m.u.rn = "nodata", n or 0
    else
      m.u.rlo, m.u.rhi, m.u.rn = u.lo, u.hi, u.n
      if u.hi - u.lo > math.abs(u.med) * M.REP_SPREAD then
        -- your own matches here pay different amounts (objectives, length): lower than your lowest says nothing
        m.v.rep = "varies"
      else
        m.v.rep = (got.rep < u.lo - math.max(1, math.abs(u.med) * M.REP_TOL)) and "low" or "ok"
      end
    end
  end
  return m
end

-- Text ----------------------------------------------------------------------------------------------------------------
local RESULT_WORD = { win = "win", loss = "loss", draw = "draw", left = "left early", ["?"] = "result unknown" }
M.RESULT_WORD = RESULT_WORD
function M.MapName(m)
  local bg = M.BgByKey(m.bg)
  return bg and bg.name or esc(m.map or "a battleground")
end
function M.RepName(m)
  local bg = M.BgByKey(m.bg)
  local def = bg and m.faction and bg.rep[m.faction]
  return def and def.name or "reputation"
end

local function marksText(m)
  local g = m.got and m.got.marks
  if g == nil then return "marks unknown" end
  local s = plural(g, "mark")
  local v = m.v and m.v.marks
  if v == "short" then
    s = s .. ", usually " .. m.u.marks .. " for a " .. m.result .. " here"
    if m.u.msrc == "rule" then s = s .. " (" .. M.RULE_SOURCE .. ")" end
    if (m.late or 0) > 0 then s = s .. "; " .. m.late .. " arrived later" end
  elseif v == "capped" then
    s = s .. " (all that fit: Unique " .. M.CAP .. ")"
  elseif v == "full" then
    s = s .. " (your bags were full at the end: the rest may come by mail)"
  elseif v == "late" then
    s = s .. " (" .. (m.late or 0) .. " more arrived later)"
  end
  return (g >= 0 and "+" or "") .. s
end
local function repText(m)
  local g = m.got and m.got.rep
  if g == nil then return nil end
  local s = signed(g) .. " " .. M.RepName(m)
  if m.v and m.v.rep == "low" then
    s = s .. ", lower than " .. (m.u.rn == 1 and "your last " or ("any of your last " .. m.u.rn .. " ")) ..
      (m.result == "win" and "wins" or "losses") .. " here (" .. m.u.rlo .. (m.u.rhi ~= m.u.rlo and ("-" .. m.u.rhi) or "") .. ")"
  elseif m.v and m.v.rep == "capped" then
    s = s .. " (exalted)"
  end
  return s
end
function M.Short(m) return (m.v and (m.v.marks == "short" or m.v.rep == "low")) and true or false end

-- One chat line for a finished match.
function M.Line(m)
  local parts = { marksText(m) }
  local r = repText(m)
  if r then parts[#parts + 1] = r end
  if m.got and m.got.honor then
    parts[#parts + 1] = signed(m.got.honor) .. " honor" .. ((m.hcap and " (honor cap reached)") or "")
  end
  local line = M.MapName(m) .. " " .. (RESULT_WORD[m.result] or "?") .. ": " .. table.concat(parts, ", ") .. "."
  if M.Short(m) then
    line = line .. " /mkw ticket for a note you can copy."
  elseif m.v and m.v.marks == "ok" and (m.v.rep == "ok" or m.v.rep == "capped") then
    line = line .. " As usual."
  end
  return line
end

-- Plain text for a ticket: only your own character and what this client read. No other player is named.
function M.TicketText(m)
  local L = {}
  local function add(s) L[#L + 1] = s end
  add("Battleground reward note, recorded by the Markward addon on my own client. It reads my bags, my reputation")
  add("and my honor before the match (out in the world) and again after it.")
  add("Character: " .. (m.char or "?") .. (m.level and (", level " .. m.level) or "") .. (m.faction and (", " .. m.faction) or ""))
  local when = call(date, "%Y-%m-%d %H:%M", m.t) or "?"
  add("When: " .. when .. " (local time)" .. (m.dur and (", about " .. math.max(1, math.floor(m.dur / 60 + 0.5)) .. " min") or ""))
  add("Battleground: " .. M.MapName(m) .. ", result: " .. (RESULT_WORD[m.result] or "?") ..
    ((m.result == "win" or m.result == "loss") and " (as the game reported at the end of the match)" or ""))
  local b, a = m.before or {}, m.after or {}
  if m.got and m.got.marks ~= nil then
    local s = "Marks of Honor in my bags: " .. (b.mb or "?") .. " before, " .. (a.mb or "?") .. " after (" .. signed(m.got.marks) .. ")."
    if m.u and m.u.marks then
      s = s .. " Usual for a " .. m.result .. " here: +" .. m.u.marks ..
        (m.u.msrc == "mine" and (" (my last " .. m.u.mn .. ")") or (" (" .. M.RULE_SOURCE .. ")"))
    end
    add(s)
    if b.mt then add("Marks I held in total before (bags and bank): " .. b.mt .. " of " .. M.CAP .. ".") end
  else
    add("Marks of Honor: could not be read.")
  end
  if m.got and m.got.rep ~= nil then
    local s = "Reputation (" .. M.RepName(m) .. "): " .. signed(m.got.rep) .. "."
    if m.u and m.u.rlo then s = s .. " My last " .. m.u.rn .. " " .. (m.result == "win" and "wins" or "losses") ..
      " here: " .. signed(m.u.rlo) .. (m.u.rhi ~= m.u.rlo and (" to " .. signed(m.u.rhi)) or "") .. "." end
    add(s)
  end
  if m.got and m.got.honor ~= nil then add("Honor: " .. signed(m.got.honor) .. ".") end
  if m.free ~= nil then add("Free general bag slots at the end: " .. m.free .. ".") end
  if (m.late or 0) > 0 then add("Later, outside a battleground: " .. m.late .. " more of these marks arrived (for example by mail).") end
  return table.concat(L, "\n")
end

-- Match lifecycle -------------------------------------------------------------------------------------------------------
local function instanceNow()
  local inside, kind = call(IsInInstance)
  if isSecret(inside) or isSecret(kind) then return nil, true end
  if not inside or kind ~= "pvp" then return nil end
  local name, _, _, _, _, _, _, instanceID = call(GetInstanceInfo)
  name = str(name)
  local bg = M.BgByInstance(instanceID) or M.BgByName(name) or M.BgByName(str(call(GetZoneText)))
  return { bg = bg, map = name or (bg and bg.name) or "?", id = num(instanceID) }
end
M.InstanceNow = instanceNow

-- Seconds the match has run, if the client says.
function M.RunTime()
  local P = C_PvP
  local d = P and P.GetActiveMatchDuration and num(call(P.GetActiveMatchDuration))
  if d and d >= 0 then return math.floor(d) end
  local ms = num(call(GetBattlefieldInstanceRunTime))
  if ms and ms >= 0 then return math.floor(ms / 1000) end
end

-- Winner: 0 Horde, 1 Alliance, 255 draw (the game's own encoding).
function M.Winner()
  local P = C_PvP
  local w = P and P.GetActiveMatchWinner and num(call(P.GetActiveMatchWinner))
  if w == nil then w = num(call(GetBattlefieldWinner)) end
  if w == 0 or w == 1 or w == 255 then return w end
end
function M.Result(winner, faction)
  if winner == 255 then return "draw" end
  if winner == nil or faction == nil then return nil end
  local mine = faction == "Horde" and 0 or 1
  return winner == mine and "win" or "loss"
end

-- Queued for a battleground right now (any slot queued or invited)?
function M.Queues()
  local out = {}
  local n = num(call(GetMaxBattlefieldID)) or 3
  for i = 1, math.min(n, 5) do
    local status, map = call(GetBattlefieldStatus, i)
    status, map = str(status), str(map)
    if status == "queued" or status == "confirm" then out[#out + 1] = { slot = i, status = status, map = map } end
  end
  return out
end

-- The "before" reading, kept while you are queued and out in the world.
-- force: the last reading before the loading screen is taken even in combat (reads only, nothing shown).
local function snapNow(force)
  if M.Paused() or (inCombat() and not force) then return nil end
  local inst, unsure = instanceNow()
  if inst or unsure then return nil end
  local s = M.Snapshot()
  me.base = s
  M.Remember(s)
  return s
end
M.SnapNow = snapNow
function M.RequestSnap()
  if M.Paused() or (me and me.cur) then return end
  if #M.Queues() == 0 then return end
  session.snapToken = session.snapToken + 1
  local tok = session.snapToken
  after(1, function() if tok == session.snapToken then snapNow() end end)
end

-- Compact before/after record kept with a match.
local function slim(s, bgKey)
  if not s then return nil end
  local r = {}
  local mk = s.marks and s.marks[bgKey]
  if mk then r.mb, r.mt = mk.b, mk.t end
  local rp = s.rep and s.rep[bgKey]
  if rp then r.rv, r.rx = rp.v, rp.x end
  r.h = s.honor
  return r
end

function M.StartMatch(inst, now)
  now = now or M.Now()
  local faction = M.MyFaction()
  local cur = { t = now, seen = now, bg = inst.bg and inst.bg.key or nil, map = inst.map, char = M.CharKey(),
    level = num(call(UnitLevel, "player")), faction = faction }
  local base = me.base
  local run = M.RunTime()
  if run ~= nil and run > M.LATE_JOIN then cur.lj = true end
  -- marks gained in this match must not later look like marks that "arrived later": the after reading sets this again
  me.last, me.lastT = {}, {}
  if base and base.char == cur.char and num(base.t) and now - base.t <= M.BASE_TTL and now >= base.t then
    cur.base, cur.baseFrom = base, "world"
  else
    -- no reading from the world: one taken now still counts if the match has not started yet
    if run ~= nil and run <= 60 and not inCombat() then
      cur.base, cur.baseFrom = M.Snapshot(faction), "inside"
    end
  end
  me.base = nil
  me.cur = cur
  M.Changed("live")
  return cur
end

function M.CheckComplete()
  local cur = me and me.cur
  if not cur then return false end
  cur.seen = M.Now()
  if cur.done then
    -- "complete" can come before the winner is readable: keep trying while still inside
    if cur.winner == nil then cur.winner = M.Winner() end
    return true
  end
  local P = C_PvP
  local complete = P and P.IsMatchComplete and call(P.IsMatchComplete) == true
  local w = M.Winner()
  if complete or w ~= nil then
    cur.done = true
    cur.winner = w
    cur.dur = M.RunTime() or (M.Now() - cur.t)
    return true
  end
  return false
end

-- Turns the match in progress into a history entry, from the "after" reading (nil = amounts unknown).
function M.Finish(afterSnap, now)
  local cur = me.cur
  if not cur then return nil end
  me.cur = nil
  now = now or M.Now()
  local m = { t = cur.t, bg = cur.bg, map = cur.map, char = cur.char, level = cur.level, faction = cur.faction,
    lj = cur.lj or nil }
  if cur.done then
    m.result = M.Result(cur.winner, cur.faction) or "?"
    m.dur = cur.dur
  else
    m.result = "left"
    m.dur = math.max(0, (cur.seen or now) - cur.t)
  end
  if cur.bg and cur.base and afterSnap then
    m.before, m.after = slim(cur.base, cur.bg), slim(afterSnap, cur.bg)
    m.got = M.Diff(cur.base, afterSnap, cur.bg)
    m.free = num(afterSnap.free)
    if num(afterSnap.honor) and num(afterSnap.hmax) and afterSnap.hmax > 0 and afterSnap.honor >= afterSnap.hmax then m.hcap = true end
  else
    m.got = {}
    if cur.base and afterSnap and num(cur.base.honor) and num(afterSnap.honor) then m.got.honor = afterSnap.honor - cur.base.honor end
  end
  M.Judge(m)
  table.insert(db.matches, 1, m)
  for i = #db.matches, M.MAX_MATCHES + 1, -1 do db.matches[i] = nil end
  if afterSnap then M.Remember(afterSnap, true) end
  M.Changed("data")
  return m
end

-- After leaving: wait a moment, read again (a few tries if a read fails), then finish and say what the match paid.
function M.AfterLeave(try)
  try = try or 1
  if not me or not me.cur then return end
  if inCombat() then session.finalPending = true; return end
  -- already inside the next battleground: OnWorld has dealt with it
  local inst, unsure = instanceNow()
  if inst or unsure then return end
  local cur = me.cur
  local stale = M.Now() - (cur.seen or cur.t) > M.STALE
  local s = (not stale) and M.Snapshot(cur.faction) or nil
  local missing = s and cur.bg and (s.marks[cur.bg] == nil) or false
  if s == nil and not stale and try < M.FINAL_TRIES then return M.ScheduleFinal(try + 1) end
  if missing and try < M.FINAL_TRIES then return M.ScheduleFinal(try + 1) end
  local m = M.Finish(s)
  if m and m.result ~= "left" and db.opts.line ~= "off" then
    -- full bags at the end also get the line (default "short" too): it is the mailbox hint for the missing marks
    if db.opts.line == "all" or M.Short(m) or (m.v and m.v.marks == "full") then M.Note(M.Line(m)) end
  end
  return m
end
function M.ScheduleFinal(try)
  session.finalToken = session.finalToken + 1
  local tok = session.finalToken
  after(M.FINAL_DELAY, function() if tok == session.finalToken then M.AfterLeave(try) end end)
end

-- Where you are now: entering a battleground starts a match, coming out of one finishes it.
function M.OnWorld()
  if not me or M.Paused() then return end
  local inst, unsure = instanceNow()
  if unsure then return end
  local cur = me.cur
  if inst then
    if cur and cur.out then
      -- you came out of the last one but its "after" reading never ran: its amounts are unknown
      M.Finish(nil)
      cur = nil
    end
    if not cur then M.StartMatch(inst) else cur.seen = M.Now() end
    M.CheckComplete()
  elseif cur then
    cur.out = true
    M.ScheduleFinal(1)
  else
    M.RequestSnap()
  end
end

-- Mark cap warning when you queue -------------------------------------------------------------------------------------------
function M.CapText(bg, total, result)
  result = result or "win"
  local exp = M.ExpectedMarks(bg.key, result)
  local gain = exp and exp.v or M.RULE.win
  local room = math.max(0, M.CAP - total)
  if room >= gain then return nil end
  local s = "you hold " .. total .. " of " .. M.CAP .. " " .. bg.name .. " marks (Unique " .. M.CAP .. "). A win usually gives " .. gain
  if room == 0 then s = s .. ", and none of them would fit." else s = s .. ", so only " .. room .. " would fit." end
  return s .. " Mark turn-in quests take 3 marks."
end

-- silent: queues already running at login or /reload are noted without a chat line.
function M.OnStatus(silent)
  if not me or M.Paused() then return end
  -- a status event that arrives inside the login quiet window (before or after PLAYER_ENTERING_WORLD) is a running queue
  if quietLeft() > 0 then silent = true end
  local seen = {}
  for _, q in ipairs(M.Queues()) do
    local bg = q.map and M.BgByName(q.map)
    if bg then
      seen[bg.key] = true
      if q.status == "queued" and not session.capNoted[bg.key] then
        session.capNoted[bg.key] = true
        if db.opts.cap and not silent then
          local _, total = M.MarkCounts(bg)
          local t = total or itemCount(bg.mark, false)
          local text = t and M.CapText(bg, t)
          if text then M.Note(text) end
        end
      end
    end
  end
  for k in pairs(session.capNoted) do if not seen[k] then session.capNoted[k] = nil end end
end

-- Marks that arrive later (mail, quest) and your characters -----------------------------------------------------------------
-- setLast: only the "after" reading sets the counts that later arrivals are measured from. A "before" reading must not,
-- or marks arriving by mail while you are queued would be absorbed by it and never credited.
function M.Remember(s, setLast)
  if not s or not db then return end
  local key = s.char or M.CharKey()
  local c = db.chars[key] or {}
  c.f, c.t = s.faction or c.f, s.t
  c.lv = num(call(UnitLevel, "player")) or c.lv
  c.m = type(c.m) == "table" and c.m or {}
  for _, bg in ipairs(M.BGS) do
    local mk = s.marks and s.marks[bg.key]
    -- a failed read keeps the old value
    if mk then c.m[bg.key] = mk.t or mk.b end
  end
  db.chars[key] = c
  if setLast then
    me.last, me.lastT = me.last or {}, me.lastT or {}
    for _, bg in ipairs(M.BGS) do
      local mk = s.marks and s.marks[bg.key]
      if mk then me.last[bg.key], me.lastT[bg.key] = mk.b, mk.t end
    end
  end
  M.TrimChars()
end

function M.TrimChars()
  local keys = {}
  for k, c in pairs(db.chars) do keys[#keys + 1] = { k = k, t = num(c.t) or 0 } end
  if #keys <= M.MAX_CHARS then return end
  table.sort(keys, function(a, b) return a.t > b.t end)
  for i = M.MAX_CHARS + 1, #keys do db.chars[keys[i].k] = nil end
end

-- Outside battlegrounds: a rise in your bag marks goes to your recent short matches for that battleground.
function M.OnBags()
  if not me or M.Paused() or me.cur or inCombat() then return end
  local inst, unsure = instanceNow()
  if inst or unsure then return end
  local key = M.CharKey()
  local now = M.Now()
  for _, bg in ipairs(M.BGS) do
    local bags, total = M.MarkCounts(bg)
    -- bags and bank together when both are known, so taking marks out of the bank is not an arrival
    local old, new = me.lastT and me.lastT[bg.key], total
    if not (old and new) then old, new = me.last and me.last[bg.key], bags end
    if new and old and new > old then
      local inc = new - old
      for i = #db.matches, 1, -1 do
        local m = db.matches[i]
        if inc <= 0 then break end
        local v = m.v and m.v.marks
        if m.char == key and m.bg == bg.key and (v == "short" or v == "full") and now - (m.t or 0) <= M.LATE_DAYS * 86400 then
          local owed = ((m.u and m.u.marks) or 0) - ((m.got and m.got.marks) or 0) - (m.late or 0)
          if owed > 0 then
            local take = math.min(owed, inc)
            m.late = (m.late or 0) + take
            inc = inc - take
            -- everything usual has arrived after all: the match is no longer short
            if take >= owed then m.v.marks = "late" end
          end
        end
      end
    end
    if bags then
      me.last, me.lastT = me.last or {}, me.lastT or {}
      me.last[bg.key], me.lastT[bg.key] = bags, total
      local c = db.chars[key]
      if c and type(c.m) == "table" then c.m[bg.key] = total or bags; c.t = now end
    end
  end
  M.Changed("data")
end
function M.RequestBags()
  session.bagToken = session.bagToken + 1
  local tok = session.bagToken
  after(1, function() if tok == session.bagToken then M.OnBags() end end)
end

-- Summaries -----------------------------------------------------------------------------------------------------------------
function M.UsualLines()
  local out = {}
  for _, bg in ipairs(M.BGS) do
    for _, res in ipairs({ "win", "loss" }) do
      local e = M.ExpectedMarks(bg.key, res)
      local u = M.Usual(bg.key, res, "rep", M.CharKey())
      local s = bg.name .. " " .. res .. ": "
      if e and e.src == "mine" then s = s .. "+" .. e.v .. " marks (your last " .. e.n .. ")"
      elseif e then s = s .. "+" .. e.v .. " marks (" .. M.RULE_SOURCE .. ")" end
      if u then
        s = s .. ", reputation " .. signed(u.lo) .. (u.hi ~= u.lo and (" to " .. signed(u.hi)) or "") .. " (your last " .. u.n .. ")"
      else
        s = s .. ", reputation: not enough data yet"
      end
      out[#out + 1] = s
    end
  end
  return out
end

function M.MarksLine(c)
  local parts = {}
  for _, bg in ipairs(M.BGS) do
    local n = c and type(c.m) == "table" and num(c.m[bg.key])
    parts[#parts + 1] = bg.key .. " " .. (n and (n .. "/" .. M.CAP .. (n >= M.CAP and " full" or "")) or "?")
  end
  return table.concat(parts, "  ")
end

function M.CharList()
  local list = {}
  for k, c in pairs(db.chars) do list[#list + 1] = { k = k, c = c } end
  table.sort(list, function(a, b) return (num(a.c.t) or 0) > (num(b.c.t) or 0) end)
  return list
end

-- Tooltip lines for a Mark of Honor item: read live.
function M.TooltipLines(itemID)
  local bg = M.BgByMark(itemID)
  if not bg or not db or not db.opts.tip or M.Paused() then return nil end
  local out = {}
  local bags, total = M.MarkCounts(bg)
  if total then
    local bank = total - (bags or 0)
    out[#out + 1] = "You hold " .. total .. " of " .. M.CAP .. (bank > 0 and (" (" .. bank .. " in the bank)") or "") ..
      (total >= M.CAP and ": full." or (": room for " .. (M.CAP - total) .. "."))
  elseif bags then
    out[#out + 1] = bags .. " in your bags (bank unknown), at most " .. M.CAP .. " in total."
  end
  local w, l = M.ExpectedMarks(bg.key, "win"), M.ExpectedMarks(bg.key, "loss")
  if w and l then
    out[#out + 1] = "A win usually gives " .. w.v .. ", a loss " .. l.v ..
      ((w.src == "mine" and l.src == "mine") and " (your own matches)." or (" (" .. M.RULE_SOURCE .. ")."))
  end
  local me_ = M.CharKey()
  local alts = {}
  for _, e in ipairs(M.CharList()) do
    local n = e.k ~= me_ and type(e.c.m) == "table" and num(e.c.m[bg.key])
    if n and n > 0 then alts[#alts + 1] = esc(e.k) .. " " .. n end
    if #alts >= 4 then break end
  end
  if #alts > 0 then out[#out + 1] = "Your other characters: " .. table.concat(alts, ", ") .. "." end
  return out
end

-- Listeners (the UI) ----------------------------------------------------------------------------------------------------
local listeners = {}
function M.OnChange(fn) listeners[#listeners + 1] = fn end
function M.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

-- Saved variables ---------------------------------------------------------------------------------------------------------
M.DEFAULTS = { cap = true, tip = true }
M.LINES = { short = true, all = true, off = true }
local VERDICTS = { ok = true, short = true, capped = true, nodata = true, unknown = true, none = true, low = true,
  full = true, late = true, varies = true }
local RESULTS = { win = true, loss = true, draw = true, left = true, ["?"] = true }

local function cleanSlim(r)
  if type(r) ~= "table" then return nil end
  local o = {}
  for _, k in ipairs({ "mb", "mt", "rv", "h" }) do if num(r[k]) then o[k] = r[k] end end
  if r.rx == true then o.rx = true end
  return o
end
local function cleanMatch(m)
  if type(m) ~= "table" or not num(m.t) or not RESULTS[m.result] then return nil end
  local o = { t = m.t, result = m.result }
  if m.bg and M.BgByKey(m.bg) then o.bg = m.bg end
  if type(m.map) == "string" and #m.map <= 60 then o.map = m.map end
  if type(m.char) == "string" and #m.char <= 60 then o.char = m.char end
  if m.faction == "Horde" or m.faction == "Alliance" then o.faction = m.faction end
  if num(m.level) then o.level = m.level end
  if num(m.dur) and m.dur >= 0 then o.dur = m.dur end
  if num(m.free) then o.free = m.free end
  if num(m.late) and m.late > 0 then o.late = math.floor(m.late) end
  if m.hcap == true then o.hcap = true end
  if m.lj == true then o.lj = true end
  o.before, o.after = cleanSlim(m.before), cleanSlim(m.after)
  o.got = {}
  if type(m.got) == "table" then for _, k in ipairs({ "marks", "rep", "honor" }) do if num(m.got[k]) then o.got[k] = m.got[k] end end end
  o.cap = {}
  if type(m.cap) == "table" then o.cap.marks, o.cap.rep = m.cap.marks == true or nil, m.cap.rep == true or nil end
  o.v = { marks = "none", rep = "none" }
  if type(m.v) == "table" then
    if VERDICTS[m.v.marks] then o.v.marks = m.v.marks end
    if VERDICTS[m.v.rep] then o.v.rep = m.v.rep end
  end
  o.u = {}
  if type(m.u) == "table" then
    for _, k in ipairs({ "marks", "mn", "rlo", "rhi", "rn" }) do if num(m.u[k]) then o.u[k] = m.u[k] end end
    if m.u.msrc == "mine" or m.u.msrc == "rule" then o.u.msrc = m.u.msrc end
  end
  if o.v.marks == "short" and not o.u.marks then o.v.marks = "unknown" end
  if o.v.rep == "low" and not o.u.rlo then o.v.rep = "unknown" end
  return o
end

function M.Sanitize(raw)
  local d = type(raw) == "table" and raw or {}
  d.v = 1
  d.opts = type(d.opts) == "table" and d.opts or {}
  for k, v in pairs(M.DEFAULTS) do if type(d.opts[k]) ~= "boolean" then d.opts[k] = v end end
  if not M.LINES[d.opts.line] then d.opts.line = "short" end
  local list = {}
  if type(d.matches) == "table" then
    for _, m in ipairs(d.matches) do
      local c = cleanMatch(m)
      if c then list[#list + 1] = c end
      if #list >= M.MAX_MATCHES then break end
    end
  end
  d.matches = list
  local chars = {}
  local n = 0
  if type(d.chars) == "table" then
    for k, c in pairs(d.chars) do
      if type(k) == "string" and #k <= 60 and type(c) == "table" then
        local o = { t = num(c.t) or 0, m = {} }
        if c.f == "Horde" or c.f == "Alliance" then o.f = c.f end
        if num(c.lv) then o.lv = c.lv end
        if type(c.m) == "table" then
          for _, bg in ipairs(M.BGS) do local v = num(c.m[bg.key]); if v and v >= 0 then o.m[bg.key] = math.floor(v) end end
        end
        chars[k] = o
        n = n + 1
      end
    end
  end
  d.chars = chars
  if n > M.MAX_CHARS then
    local keys = {}
    for k, c in pairs(chars) do keys[#keys + 1] = { k = k, t = c.t } end
    table.sort(keys, function(x, y) return x.t > y.t end)
    for i = M.MAX_CHARS + 1, #keys do chars[keys[i].k] = nil end
  end
  return d
end

local function cleanSnap(s)
  if type(s) ~= "table" or not num(s.t) then return nil end
  local o = { t = s.t, char = type(s.char) == "string" and s.char or nil, marks = {}, rep = {} }
  if s.faction == "Horde" or s.faction == "Alliance" then o.faction = s.faction end
  for _, bg in ipairs(M.BGS) do
    local mk = type(s.marks) == "table" and s.marks[bg.key]
    if type(mk) == "table" and num(mk.b) then o.marks[bg.key] = { b = mk.b, t = num(mk.t) } end
    local rp = type(s.rep) == "table" and s.rep[bg.key]
    if type(rp) == "table" and num(rp.v) then o.rep[bg.key] = { v = rp.v, x = rp.x == true or nil } end
  end
  o.honor, o.hmax, o.free = num(s.honor), num(s.hmax), num(s.free)
  return o
end

function M.SanitizeChar(raw, now)
  local c = type(raw) == "table" and raw or {}
  if c.paused ~= true then c.paused = nil end
  c.base = cleanSnap(c.base)
  if type(c.cur) == "table" and num(c.cur.t) and now - c.cur.t <= M.RESUME and now >= c.cur.t then
    local cur = c.cur
    cur.base = cleanSnap(cur.base)
    if cur.bg and not M.BgByKey(cur.bg) then cur.bg = nil end
    if cur.faction ~= "Horde" and cur.faction ~= "Alliance" then cur.faction = nil end
    cur.seen = num(cur.seen) or cur.t
    if cur.done ~= true then cur.done = nil end
    if cur.out ~= true then cur.out = nil end
    cur.winner = num(cur.winner)
    -- copied into the finished match and used in text and arithmetic: keep only well-formed values
    if not (type(cur.char) == "string" and #cur.char <= 60) then cur.char = nil end
    if not (type(cur.map) == "string" and #cur.map <= 60) then cur.map = nil end
    cur.level = num(cur.level)
    cur.dur = num(cur.dur) and cur.dur >= 0 and cur.dur or nil
    if cur.lj ~= true then cur.lj = nil end
  else
    c.cur = nil
  end
  for _, k in ipairs({ "last", "lastT" }) do
    local out = {}
    if type(c[k]) == "table" then
      for _, bg in ipairs(M.BGS) do local v = num(c[k][bg.key]); if v and v >= 0 then out[bg.key] = v end end
    end
    c[k] = out
  end
  return c
end

function M.Init()
  MarkwardDB = M.Sanitize(MarkwardDB)
  db = MarkwardDB
  MarkwardCharDB = M.SanitizeChar(MarkwardCharDB, M.Now())
  me = MarkwardCharDB
  M.db, M.me = db, me
end

function M.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if M.HideAll then M.HideAll() end
    session.notes = {}
    me.cur, me.base = nil, nil
    me.last, me.lastT = {}, {}   -- marks gained while paused are not "arrivals" for old matches
    say("paused on this character: no readings, notes or tooltip lines. /mkw on to resume.")
  else
    say("on: battleground rewards are checked again.")
    M.OnWorld()
  end
  M.Changed("paused")
end

-- A sample match for /mkw test: invented numbers, nothing stored.
function M.Sample()
  local m = { t = M.Now() - 900, bg = "DI", map = "Darkspear Islands", char = M.CharKey(), faction = M.MyFaction() or "Horde",
    level = 60, result = "win", dur = 840, free = 0, got = { marks = 0, rep = 90, honor = 412 },
    before = { mb = 12, mt = 12, rv = 4000, h = 9000 }, after = { mb = 12, mt = 12, rv = 4090, h = 9412 },
    v = { marks = "short", rep = "low" }, u = { marks = 3, msrc = "rule", mn = 0, rlo = 100, rhi = 110, rn = 4 }, cap = {} }
  return m
end

-- Slash ------------------------------------------------------------------------------------------------------------------
M.HELP = {
  "/mkw - open the window: your marks, your last matches and what they paid, what is usual",
  "/mkw last [n] - your last matches in chat   /mkw usual - what each battleground usually pays",
  "/mkw ticket [n] - a plain-text note about match n (newest short match if left out) to copy into a ticket",
  "/mkw marks - Mark of Honor counts on all your characters",
  "/mkw line short|all|off - a chat line after a match: only when it paid less (default), always, or never",
  "/mkw cap on|off - warn when you queue and your marks would go over 30   /mkw tip on|off - tooltip lines on marks",
  "/mkw test - a sample line and note (nothing is stored)   /mkw forget last - drop the newest match",
  "/mkw clear - forget all matches   /mkw off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function M.Find(n)
  n = tonumber(n)
  if n then return db.matches[math.floor(n)] end
  for _, m in ipairs(db.matches) do if M.Short(m) then return m end end
  return db.matches[1]
end

function M.ListLine(i, m)
  local when = call(date, "%m-%d %H:%M", m.t) or "?"
  return i .. ". " .. when .. " " .. M.Line(m)
end

function M.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then M.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then M.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(M.HELP) do say(l) end
  elseif M.Paused() then say("paused - /mkw on to resume")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    if M.Toggle then M.Toggle() else for _, l in ipairs(M.UsualLines()) do say(l) end end
  elseif cmd == "last" then
    local n = math.max(1, math.min(20, tonumber(arg) or 5))
    if #db.matches == 0 then say("no battleground recorded yet.") end
    for i = 1, math.min(n, #db.matches) do say(M.ListLine(i, db.matches[i])) end
  elseif cmd == "usual" then
    for _, l in ipairs(M.UsualLines()) do say(l) end
  elseif cmd == "marks" then
    local list = M.CharList()
    if #list == 0 then say("no marks read yet.") end
    for _, e in ipairs(list) do say(esc(e.k) .. ": " .. M.MarksLine(e.c)) end
  elseif cmd == "ticket" then
    if inCombat() then say("after combat."); return end
    local m = M.Find(arg ~= "" and arg or nil)
    if not m then say("no battleground recorded yet."); return end
    if not (M.ShowTicket and M.ShowTicket(m)) then for l in M.TicketText(m):gmatch("[^\n]+") do say(esc(l)) end end
  elseif cmd == "line" then
    if M.LINES[arg] then db.opts.line = arg; say("line after a match: " .. arg .. ".")
    else say("usage: /mkw line short|all|off (now " .. db.opts.line .. ")") end
    M.Changed("opts")
  elseif cmd == "test" then
    local m = M.Sample()
    say("sample: " .. M.Line(m))
    if not inCombat() and M.ShowTicket then M.ShowTicket(m) end
  elseif cmd == "forget" then
    if arg == "last" and db.matches[1] then table.remove(db.matches, 1); say("newest match forgotten."); M.Changed("data")
    else say("usage: /mkw forget last") end
  elseif cmd == "clear" then
    if arg == "confirm" or arg == "yes" then
      if session.clearAsked and M.Now() - session.clearAsked <= 60 then
        db.matches = {}; session.clearAsked = nil
        say("all recorded matches forgotten."); M.Changed("data")
      else say("type /mkw clear first.") end
    else
      session.clearAsked = M.Now()
      say("this forgets every recorded match on every character. Type /mkw clear confirm within a minute to do it.")
    end
  elseif M.DEFAULTS[cmd] ~= nil then
    db.opts[cmd] = onOff(arg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    M.Changed("opts")
  else
    for _, l in ipairs(M.HELP) do say(l) end
  end
end

-- True when another addon already registered this command (SLASH_<KEY>1..9 globals).
function M.SlashTaken(cmd)
  for key in pairs(SlashCmdList) do
    if key ~= "MARKWARD" and type(key) == "string" then
      for i = 1, 9 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if v == nil then break end
        if type(v) == "string" and v:lower() == cmd then return true end
      end
    end
  end
  return false
end

-- Event frame ------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
M.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_LEAVING_WORLD",
  "UPDATE_BATTLEFIELD_STATUS", "PVP_MATCH_COMPLETE", "UPDATE_BATTLEFIELD_SCORE", "BAG_UPDATE_DELAYED", "UPDATE_FACTION",
  "CURRENCY_DISPLAY_UPDATE", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local function inPvp()
  local inst, unsure = instanceNow()
  return inst ~= nil or unsure == true
end

function M.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Markward" then return end
    M.Init()
    SLASH_MARKWARD1 = "/markward"
    if not M.SlashTaken("/mkw") then SLASH_MARKWARD2 = "/mkw" end
    SlashCmdList.MARKWARD = M.Slash
    if M.InitUI then M.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.loginAt = M.Now()
    session.combat = inCombat()
    return
  end
  -- the combat flag is kept up to date even while paused
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true; return end
  if event == "PLAYER_REGEN_ENABLED" then
    session.combat = false
    if M.Paused() then return end
    M.FlushNotes()
    if session.finalPending then session.finalPending = nil; M.ScheduleFinal(1) end
    M.RequestSnap()
    return
  end
  if M.Paused() then return end
  if event == "PLAYER_ENTERING_WORLD" then
    local isLogin, isReload = ...
    local fresh = not isSecret(isLogin) and not isSecret(isReload) and (isLogin == true or isReload == true)
    if fresh then session.loginAt = M.Now() end
    M.OnWorld()
    if not me.cur then M.OnStatus(fresh) end
  elseif event == "PLAYER_LEAVING_WORLD" then
    -- the last chance for a "before" reading out in the world
    if not me.cur and #M.Queues() > 0 then snapNow(true) end
  elseif event == "UPDATE_BATTLEFIELD_STATUS" or event == "PVP_MATCH_COMPLETE" or event == "UPDATE_BATTLEFIELD_SCORE" then
    if me.cur and inPvp() then M.CheckComplete() return end
    if event == "UPDATE_BATTLEFIELD_STATUS" then M.OnStatus(); M.RequestSnap() end
  elseif event == "BAG_UPDATE_DELAYED" then
    if me.cur then return end
    M.RequestSnap()
    M.RequestBags()
  elseif event == "UPDATE_FACTION" or event == "CURRENCY_DISPLAY_UPDATE" then
    if not me.cur then M.RequestSnap() end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(M.OnEvent, ...)
  if not ok and M.debug then say("error: " .. tostring(err)) end
end)
