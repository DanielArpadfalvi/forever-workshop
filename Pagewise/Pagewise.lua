-- Pagewise: which Green Hills of Stranglethorn pages do you still need?
-- Barnil Stonepot's book takes 15 pages in four chapters (pages 1, 4, 6, 8 / 10, 11, 14, 16 / 18, 20, 21, 24 /
-- 25, 26, 27). Pages drop all over Stranglethorn, nobody remembers which ones they hold, and the spares sit in bags and
-- banks while other players buy the same page on the auction house (Forever forum, Dec 9: "Whoever wrote the quests for
-- STV and the chapters...", t/2444608).
-- * Counts every page by item ID in your bags, bank and last-seen mailbox, and knows from the quest flags which chapters
--   (and the book) you already handed in, so it can tell needed pages from spares.
-- * Chapter board: ready to hand in, all pages but some in the bank or mail, or exactly which pages are missing.
-- * A short line when a new page lands in your bags: new, or a spare. Never while a mailbox, bank, trade or vendor is open.
-- * Tooltips on pages and chapters, your characters, and a "LF pages" line put into your chat box (you press Enter).
-- * Opt-in swap finder: ask your guild and group who has your missing pages as spares (addon messages, both sides opt in).
-- * A small card next to Barnil's dialog with what you can hand in. It never clicks or accepts anything.
-- Read-only: no item moves, no protected calls, no chat sends by the addon, no combat log.
Pagewise = {}
local M = Pagewise
M.VERSION = "0.1.1"
M.PREFIX = "Pagewise"
M.QUIET = 10              -- seconds after login or /reload with nothing in chat
M.MAX_CHARS = 50
M.MAX_COUNT = 100000
M.SCAN_DELAY = 0.5
M.ASK_WAIT = 6            -- seconds to collect answers after /pages ask
M.ASK_GAP = 30            -- an ask at most this often
M.REPLY_GAP = 30          -- an answer per channel at most this often
M.LATE_REPLY = 60         -- answers to an ask are accepted this long
M.PARTNER_TTL = 30 * 60   -- what another player told us is forgotten after this
M.MAX_PARTNERS = 40
M.MAX_MSG = 120
M.MAX_LINE = 250          -- the "LF pages" line, in bytes
M.MAX_ALERT_LINES = 3
M.CARD_GAP = 5            -- a card you closed comes back on a new visit this many seconds after the dialog closed
M.BUSY_GRACE = 3          -- a trade, bank or mailbox counts as open this long after it closed (items land late)
M.HEARD_GAP = 5           -- one addon message per sender this often is read; the rest are dropped unread

-- Item and quest IDs: Wowhead Forever data (Dec 2026). Pages stack to 10 on Forever and sell for 3s 75c.
M.PAGES = {
  { n = 1, id = 2725, ch = 1 }, { n = 4, id = 2728, ch = 1 }, { n = 6, id = 2730, ch = 1 }, { n = 8, id = 2732, ch = 1 },
  { n = 10, id = 2734, ch = 2 }, { n = 11, id = 2735, ch = 2 }, { n = 14, id = 2738, ch = 2 }, { n = 16, id = 2740, ch = 2 },
  { n = 18, id = 2742, ch = 3 }, { n = 20, id = 2744, ch = 3 }, { n = 21, id = 2745, ch = 3 }, { n = 24, id = 2748, ch = 3 },
  { n = 25, id = 2749, ch = 4 }, { n = 26, id = 2750, ch = 4 }, { n = 27, id = 2751, ch = 4 },
}
M.CHAPTERS = {
  { roman = "I", item = 2756, quest = 339 }, { roman = "II", item = 2757, quest = 340 },
  { roman = "III", item = 2758, quest = 341 }, { roman = "IV", item = 2759, quest = 342 },
}
M.BOOK_QUEST = 338
M.NPC = "Barnil Stonepot"
M.PageByID, M.PageByNum, M.ChapterByItem, M.QUESTS = {}, {}, {}, { [338] = 0 }
for _, p in ipairs(M.PAGES) do M.PageByID[p.id], M.PageByNum[p.n] = p, p end
for i, c in ipairs(M.CHAPTERS) do
  c.i = i
  c.pages = {}
  for _, p in ipairs(M.PAGES) do if p.ch == i then c.pages[#c.pages + 1] = p end end
  M.ChapterByItem[c.item] = c
  M.QUESTS[c.quest] = i
end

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
local function global(name) local v = rawget(_G, name); if type(v) == "function" then return v end end
local function api(ns, name)
  local t = rawget(_G, ns)
  if type(t) == "table" and type(t[name]) == "function" then return t[name] end
end
M.global, M.api = global, api

local db, me
local session = { combat = false, notes = {}, loginAt = nil, busy = {}, base = nil, scanToken = 0, flushToken = 0,
  turnedIn = {}, partners = {}, lastReply = {}, ask = nil, askToken = 0, busyUntil = 0, heard = {}, heardN = 0 }
M.session = session

local function esc(s) return (tostring(s or ""):gsub("|", "||")) end
M.esc = esc
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff9fd36aPagewise:|r " .. msg) end end
M.say = say
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
M.plural = plural
function M.Now() return num(call(time)) or 0 end
function M.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown ~= nil and InCombatLockdown() == true
end
M.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end

-- Listeners (the UI redraws on these).
local listeners = {}
function M.OnChange(fn) listeners[#listeners + 1] = fn end
function M.Changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end

-- "1, 4 and 8"
function M.JoinList(list)
  local n = #list
  if n == 0 then return "" end
  if n == 1 then return tostring(list[1]) end
  local head = {}
  for i = 1, n - 1 do head[i] = tostring(list[i]) end
  return table.concat(head, ", ") .. " and " .. tostring(list[n])
end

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

-- Names -------------------------------------------------------------------------------------------------------------------
function M.MyRealm()
  local _, realm = call(UnitFullName, "player")
  realm = str(realm) or str(call(global("GetNormalizedRealmName"))) or str(call(global("GetRealmName"))) or ""
  return (realm:gsub("[%s%-]", ""))
end
function M.CharKey()
  local name = str((call(UnitFullName, "player"))) or str((call(UnitName, "player"))) or "?"
  local realm = M.MyRealm()
  return realm ~= "" and (name .. "-" .. realm) or name
end
-- "Name", "Name-Realm" or "Name-Some Realm" -> "Name-SomeRealm"; nil for anything unreadable.
function M.Norm(name, realm)
  name = str(name)
  if not name then return nil end
  local n, r = name:match("^([^%-]+)%-(.+)$")
  if not n then n = name; r = str(realm) end
  r = (r or M.MyRealm()):gsub("[%s%-]", "")
  n = n:gsub("%s", "")
  if n == "" then return nil end
  return r ~= "" and (n .. "-" .. r) or n
end
function M.Same(a, b) return a ~= nil and b ~= nil and a:lower() == b:lower() end
function M.Short(full)
  full = str(full) or "?"
  local n, r = full:match("^([^%-]+)%-(.+)$")
  if n and r == M.MyRealm() then return n end
  return full
end

-- Reads -------------------------------------------------------------------------------------------------------------------
-- Counts for one item: b = bags, k = bank, w = warband bank (nil when the client cannot say). nil when the read fails.
local function countFn()
  return api("C_Item", "GetItemCount") or global("GetItemCount")
end
function M.ItemCounts(id)
  local f = countFn()
  if not f then return nil end
  local bags = num(call(f, id, false, false, false, false))
  local bank = num(call(f, id, true, false, true, false))
  if not bags or not bank or bags < 0 or bank < bags then return nil end
  local all = num(call(f, id, true, false, true, true))
  local w = (all and all >= bank) and math.floor(all - bank) or nil
  return { b = math.floor(bags), k = math.floor(bank - bags), w = w }
end

-- true / false from the quest flags, nil when unknown. A quest handed in this session counts as done right away.
function M.QuestDone(qid)
  if session.turnedIn[qid] then return true end
  local v = call(api("C_QuestLog", "IsQuestFlaggedCompleted") or global("IsQuestFlaggedCompleted"), qid)
  if v == true then return true elseif v == false then return false end
  return nil
end

-- Everything Pagewise knows about this character right now. ok = false when any part could not be read.
function M.Read()
  local s = { t = M.Now(), p = {}, c = {}, ok = true }
  for _, pg in ipairs(M.PAGES) do
    local c = M.ItemCounts(pg.id)
    if c then s.p[pg.id] = c else s.ok = false end
  end
  for i, ch in ipairs(M.CHAPTERS) do
    local c = M.ItemCounts(ch.item)
    local d = M.QuestDone(ch.quest)
    s.c[i] = { d = d, h = c and (c.b + c.k + (c.w or 0)) or nil, hb = c and c.b or nil }
    if not c or d == nil then s.ok = false end
  end
  s.bk = M.QuestDone(M.BOOK_QUEST)
  if s.bk == nil then s.ok = false end
  return s
end

-- Mailbox: pages in your inbox, read while it is open. nil when any part could not be read (stored data stays).
function M.ScanMail()
  local n, total = call(global("GetInboxNumItems"))
  n, total = num(n), num(total)
  if not n or n < 0 then return nil end
  local maxA = num(rawget(_G, "ATTACHMENTS_MAX_RECEIVE")) or 16
  local counts = {}
  for i = 1, n do
    local hdr = { call(global("GetInboxHeaderInfo"), i) }
    local items = hdr[8]
    if isSecret(items) then return nil end
    -- daysLeft (field 7) is a number for every real mail: without it the header read failed, not "no items"
    if not num(hdr[7]) then return nil end
    if items == nil then items = 0 end
    if type(items) == "boolean" then items = items and 1 or 0 end
    items = num(items)
    if not items then return nil end
    if items > 0 then
      local seen = 0
      for a = 1, maxA do
        local _, id, _, cnt = call(global("GetInboxItem"), i, a)
        id = num(id)
        if not id then
          local link = str(call(global("GetInboxItemLink"), i, a))
          id = link and tonumber(link:match("item:(%d+)")) or nil
        end
        if id then
          seen = seen + 1
          if M.PageByID[id] then
            cnt = num(cnt)
            if not cnt or cnt < 0 then return nil end
            counts[id] = (counts[id] or 0) + math.floor(cnt)
          end
        end
      end
      if seen < items then return nil end
    end
  end
  return { t = M.Now(), p = counts, part = (total ~= nil and total > n) or nil }, n
end
-- Is the mailbox open right now? An inbox read with no mailbox open (another addon checking the inbox, a late event)
-- can come back empty, and an empty read must not wipe the pages stored at the last visit.
function M.MailOpen()
  if session.busy.mail then return true end
  local E = rawget(_G, "Enum")
  local k = type(E) == "table" and type(E.PlayerInteractionType) == "table" and num(E.PlayerInteractionType.MailInfo)
  if k and session.busy["pim" .. k] then return true end
  local frame = rawget(_G, "MailFrame")
  return type(frame) == "table" and type(frame.IsShown) == "function" and call(frame.IsShown, frame) == true
end

-- Analysis ------------------------------------------------------------------------------------------------------------------
-- rec: { p = { [id] = { b, k, w } }, c = { [i] = { d, h, hb } }, bk, m = { p = { [id] = n } } }.
-- Per page: total held and whether it is needed (1), not needed (0) or unknown (nil).
function M.Analyze(rec)
  rec = rec or {}
  local a = { pages = {}, chapters = {}, missing = {}, spare = {}, unknown = false }
  local book = rec.bk
  local mail = rec.m and rec.m.p or {}
  local made = 0
  for i, ch in ipairs(M.CHAPTERS) do
    local c = (rec.c and rec.c[i]) or {}
    local held = num(c.h)
    local isMade = book == true or c.d == true or (held ~= nil and held > 0)
    local needs = (not isMade) and c.d == false
    local st = { i = i, ch = ch, pages = {}, held = held, heldBags = num(c.hb), done = c.d }
    if book == true then st.state = "book"
    elseif isMade then
      st.state = "made"
      made = made + 1
      if c.d == true and held == 0 and book == false then st.lost = true end
    elseif needs then st.state = "need"
    else st.state = "unknown"; a.unknown = true end
    local have, bagged, missing, away = 0, 0, {}, {}
    for _, pg in ipairs(ch.pages) do
      local cnt = rec.p and rec.p[pg.id]
      local e = { p = pg, n = pg.n, id = pg.id }
      if type(cnt) == "table" and num(cnt.b) then
        e.b, e.k, e.w = cnt.b, num(cnt.k) or 0, num(cnt.w)
        e.m = num(mail[pg.id]) or 0
        e.total = e.b + e.k + (e.w or 0) + e.m
      end
      if st.state == "need" then e.need = 1
      elseif st.state == "made" or st.state == "book" then e.need = 0 end
      if e.total and e.need then e.spare = math.max(0, e.total - e.need) end
      if e.need == 1 then
        if e.total == nil then st.partial = true; a.unknown = true
        elseif e.total == 0 then missing[#missing + 1] = pg.n; a.missing[#a.missing + 1] = pg.n
        else
          have = have + 1
          if e.b > 0 then bagged = bagged + 1 else away[#away + 1] = e end
        end
      end
      if e.spare and e.spare > 0 then a.spare[#a.spare + 1] = { n = pg.n, id = pg.id, count = e.spare } end
      st.pages[#st.pages + 1] = e
      a.pages[pg.id] = e
    end
    st.have, st.bagged, st.missing, st.away = have, bagged, missing, away
    if st.state == "need" and not st.partial then
      if #missing == 0 and bagged == #ch.pages then st.state = "ready"
      elseif #missing == 0 then st.state = "fetch" end
    end
    a.chapters[i] = st
  end
  a.book = book
  a.made = made
  -- The book: all four chapters made and not handed in yet.
  if book == false and made == #M.CHAPTERS then
    local inBags = true
    for _, st in ipairs(a.chapters) do if not (st.heldBags and st.heldBags > 0) then inBags = false end end
    a.bookReady = inBags and "ready" or "fetch"
  end
  return a
end

-- What one page is worth at a vendor (live; nil when the item is not loaded).
function M.SellPrice(id)
  local f = api("C_Item", "GetItemInfo") or global("GetItemInfo")
  local r = { call(f, id) }
  return num(r[11])
end
function M.Money(c)
  c = math.floor(c)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if cp > 0 or #out == 0 then out[#out + 1] = cp .. "c" end
  return table.concat(out, " ")
end
-- Vendor value of all spares: value, or nil when any price is unknown.
function M.SpareValue(a)
  local total = 0
  for _, s in ipairs(a.spare) do
    local p = M.SellPrice(s.id)
    if not p then return nil end
    total = total + p * s.count
  end
  return total
end

-- Text --------------------------------------------------------------------------------------------------------------------
local function where(e)
  local parts = {}
  if (e.k or 0) > 0 then parts[#parts + 1] = "bank" end
  if (e.w or 0) > 0 then parts[#parts + 1] = "warband bank" end
  if (e.m or 0) > 0 then parts[#parts + 1] = "mail" end
  return #parts > 0 and table.concat(parts, "/") or "?"
end
M.Where = where

function M.ChapterLine(st)
  local name = "Chapter " .. st.ch.roman
  if st.state == "book" then return name .. ": done (book handed in)" end
  if st.state == "made" then
    if st.lost then return name .. ": handed in, but the Chapter " .. st.ch.roman .. " item is not in your bags or bank" end
    if st.done == true then return name .. ": handed in" end
    return name .. ": made (you hold the chapter)"
  end
  if st.state == "unknown" then return name .. ": not known yet (quest data not loaded)" end
  local nums = {}
  for _, e in ipairs(st.pages) do nums[#nums + 1] = e.n end
  if st.state == "ready" then return name .. ": ready to hand in (pages " .. M.JoinList(nums) .. " in your bags)" end
  if st.partial then return name .. ": " .. st.have .. " of " .. #st.pages .. " pages known, some counts not readable" end
  if st.state == "fetch" then
    local list = {}
    for _, e in ipairs(st.away) do list[#list + 1] = e.n .. " (" .. where(e) .. ")" end
    return name .. ": all " .. #st.pages .. " pages, but " .. M.JoinList(list) .. (#list == 1 and " is" or " are") .. " not in your bags"
  end
  return name .. ": " .. st.have .. " of " .. #st.pages .. " pages - missing " .. M.JoinList(st.missing)
end

function M.BookLine(a)
  if a.book == true then return "The book is handed in. Every page you hold is a spare." end
  if a.bookReady == "ready" then return "All four chapters are in your bags: hand them in to " .. M.NPC .. " for the book." end
  if a.bookReady == "fetch" then return "All four chapters are made; take the ones in the bank along to " .. M.NPC .. "." end
  if a.unknown then return nil end
  local n = #a.missing
  if n == 0 then return nil end
  return plural(n, "page") .. " still missing: " .. M.JoinList(a.missing) .. "."
end

function M.SummaryLines(a)
  local out = {}
  for _, st in ipairs(a.chapters) do out[#out + 1] = M.ChapterLine(st) end
  local b = M.BookLine(a)
  if b then out[#out + 1] = b end
  local sp = M.SpareText(a)
  if sp then out[#out + 1] = sp end
  return out
end

function M.SpareText(a)
  if #a.spare == 0 then return nil end
  local list, count = {}, 0
  for _, s in ipairs(a.spare) do
    list[#list + 1] = s.count > 1 and (s.n .. " x" .. s.count) or tostring(s.n)
    count = count + s.count
  end
  local v = M.SpareValue(a)
  return "Spares: " .. table.concat(list, ", ") .. " (" .. plural(count, "page") .. (v and (", " .. M.Money(v) .. " at a vendor") or "") .. ")"
end

-- The line for trade chat: put in your chat box, you press Enter. Only page numbers and plain words.
function M.LFLine(a)
  if a.book == true or a.unknown and #a.missing == 0 then return nil end
  if #a.missing == 0 then return nil end
  local line = "LF Green Hills of Stranglethorn page" .. (#a.missing == 1 and " " or "s ") .. table.concat(a.missing, ", ")
  if #a.spare > 0 then
    local sp = {}
    for _, s in ipairs(a.spare) do sp[#sp + 1] = s.n end
    line = line .. " - have spare " .. table.concat(sp, ", ") .. " to swap"
  end
  return M.Utf8Cut(line:gsub("|", "/"), M.MAX_LINE)
end
function M.Utf8Cut(s, limit)
  if #s <= limit then return s end
  local cut = limit
  while cut > 0 do
    local b = s:byte(cut + 1)
    if not b or b < 0x80 or b >= 0xC0 then break end
    cut = cut - 1
  end
  return s:sub(1, cut)
end

-- This character, live.
function M.Current()
  local s = M.Read()
  local c = db and db.chars[M.CharKey()]
  s.m = c and c.m
  return s, M.Analyze(s)
end

-- Your characters ---------------------------------------------------------------------------------------------------------
function M.MyFaction()
  local f = str(call(UnitFactionGroup, "player"))
  if f == "Horde" or f == "Alliance" then return f end
end

-- Only a complete read replaces what is stored; a failed or partial read keeps the old record.
function M.Remember(s)
  if not db or not s or not s.ok then return false end
  local key = M.CharKey()
  local c = db.chars[key] or {}
  c.t, c.p, c.c, c.bk = s.t, s.p, s.c, s.bk
  c.f = M.MyFaction() or c.f
  c.lv = num(call(UnitLevel, "player")) or c.lv
  db.chars[key] = c
  M.TrimChars()
  return true
end
function M.RememberMail(m)
  if not db or not m then return false end
  local key = M.CharKey()
  local c = db.chars[key] or { t = M.Now() }
  c.m = m
  db.chars[key] = c
  return true
end
function M.TrimChars()
  local keys = {}
  for k, c in pairs(db.chars) do keys[#keys + 1] = { k = k, t = num(c.t) or 0 } end
  if #keys <= M.MAX_CHARS then return end
  table.sort(keys, function(x, y) return x.t > y.t end)
  for i = M.MAX_CHARS + 1, #keys do db.chars[keys[i].k] = nil end
end

-- Other characters (not this one), sorted by name.
function M.Alts()
  local out, mine = {}, M.CharKey()
  for k, c in pairs(db and db.chars or {}) do
    if k ~= mine and type(c.p) == "table" then out[#out + 1] = { k = k, c = c, a = M.Analyze(c) } end
  end
  table.sort(out, function(x, y) return x.k < y.k end)
  return out
end
-- Your other characters with a spare of this page.
function M.AltSpares(id)
  local out = {}
  for _, e in ipairs(M.Alts()) do
    local pe = e.a.pages[id]
    if pe and pe.spare and pe.spare > 0 then out[#out + 1] = { k = e.k, count = pe.spare, f = e.c.f, t = e.c.t } end
  end
  return out
end
-- How old a stored reading is: "today", "1 day ago", "12 days ago"; "age unknown" without a time.
function M.Age(t)
  t = num(t)
  if not t or t <= 0 then return "age unknown" end
  local days = math.floor(math.max(0, M.Now() - t) / 86400)
  if days == 0 then return "today" end
  return plural(days, "day") .. " ago"
end
function M.AltLine(e)
  local a = e.a
  local made, held = 0, {}
  for _, st in ipairs(a.chapters) do if st.state == "made" or st.state == "book" then made = made + 1 end end
  for _, pg in ipairs(M.PAGES) do
    local pe = a.pages[pg.id]
    if pe and pe.total and pe.total > 0 then held[#held + 1] = pe.total > 1 and (pg.n .. " x" .. pe.total) or tostring(pg.n) end
  end
  local parts = {}
  if a.book == true then parts[#parts + 1] = "book done"
  else parts[#parts + 1] = made .. "/4 chapters" end
  parts[#parts + 1] = #held > 0 and ("pages " .. table.concat(held, ", ")) or "no pages"
  if #a.spare > 0 then
    local sp = {}
    for _, s in ipairs(a.spare) do sp[#sp + 1] = s.n end
    parts[#parts + 1] = "spare " .. table.concat(sp, ", ")
  end
  parts[#parts + 1] = M.Age(e.c.t)
  return esc(M.Short(e.k)) .. ": " .. table.concat(parts, "; ")
end

-- Tooltips ----------------------------------------------------------------------------------------------------------------
-- Lines for a page or chapter item, read live.
function M.TooltipLines(id)
  id = num(id)
  if not id or not me or M.Paused() or not db or not db.opts.tip then return nil end
  local pg, chap = M.PageByID[id], M.ChapterByItem[id]
  if not pg and not chap then return nil end
  local _, a = M.Current()
  local out = {}
  if pg then
    local st = a.chapters[pg.ch]
    local e = a.pages[id]
    local nums = {}
    for _, x in ipairs(M.CHAPTERS[pg.ch].pages) do nums[#nums + 1] = x.n end
    out[#out + 1] = "Page " .. pg.n .. " of Chapter " .. M.CHAPTERS[pg.ch].roman .. " (pages " .. table.concat(nums, ", ") .. ")"
    if e.total == nil then out[#out + 1] = "Your count: not readable right now"
    elseif e.total == 0 then out[#out + 1] = "You have none"
    else
      local parts = {}
      if e.b > 0 then parts[#parts + 1] = e.b .. " in bags" end
      if e.k > 0 then parts[#parts + 1] = e.k .. " in bank" end
      if (e.w or 0) > 0 then parts[#parts + 1] = e.w .. " in warband bank" end
      if e.m > 0 then parts[#parts + 1] = e.m .. " in mail" end
      out[#out + 1] = "You have " .. table.concat(parts, ", ")
    end
    if st.state == "book" then out[#out + 1] = "Not needed: your book is handed in"
    elseif st.state == "made" then out[#out + 1] = "Not needed: Chapter " .. st.ch.roman .. " is made"
    elseif st.state == "unknown" then out[#out + 1] = "Chapter progress not known yet"
    elseif e.need == 1 then
      if e.total == 0 then out[#out + 1] = "You need this page"
      elseif e.spare and e.spare > 0 then out[#out + 1] = "Needed once; " .. e.spare .. " spare"
      else out[#out + 1] = "Needed for Chapter " .. st.ch.roman end
    end
    local alts = M.AltSpares(id)
    if #alts > 0 then
      local list = {}
      for i, x in ipairs(alts) do if i <= 3 then list[#list + 1] = esc(M.Short(x.k)) .. " " .. x.count .. " (" .. M.Age(x.t) .. ")" end end
      out[#out + 1] = "Spare on: " .. table.concat(list, ", ") .. (#alts > 3 and (" +" .. (#alts - 3)) or "")
    end
    local who = M.PartnersWithSpare(pg.n)
    if #who > 0 then out[#out + 1] = "Spare in your guild/group: " .. esc(M.JoinList(who)) end
  else
    local st = a.chapters[chap.i]
    out[#out + 1] = "Chapter " .. chap.roman .. " of four for " .. M.NPC .. "'s book"
    if a.book == true then out[#out + 1] = "Your book is handed in"
    else out[#out + 1] = "Chapters made: " .. a.made .. " of 4" end
    if st.lost then out[#out + 1] = "Handed in, but this chapter is not in your bags or bank" end
  end
  return out
end

-- New pages ---------------------------------------------------------------------------------------------------------------
-- A window that moves items (mailbox, bank, trade, vendor, auction house, guild bank) is open: changes there are not loot.
function M.Busy()
  for _, v in pairs(session.busy) do if v then return true end end
  -- a trade's pages land as the window closes: the scan that sees them runs just after
  return M.Now() < (session.busyUntil or 0)
end
function M.Totals(s, mail)
  local out = {}
  local mp = mail and mail.p or {}
  for _, pg in ipairs(M.PAGES) do
    local c = s.p[pg.id]
    if c then out[pg.id] = c.b + c.k + (c.w or 0) + (num(mp[pg.id]) or 0) end
  end
  return out
end
-- Compare with the last reading; lines for pages that arrived. The first reading, the quiet window and busy windows only
-- set the baseline.
function M.CheckNew(s, a)
  local c = db and db.chars[M.CharKey()]
  local totals = M.Totals(s, c and c.m)
  local base = session.base
  local silent = base == nil or quietLeft() > 0 or M.Busy() or not db.opts.alert
  local lines = {}
  if not silent then
    for _, pg in ipairs(M.PAGES) do
      local new, old = totals[pg.id], base[pg.id]
      if new and old and new > old then lines[#lines + 1] = M.NewLine(pg, new - old, a) end
    end
  end
  session.base = session.base or {}
  for id, v in pairs(totals) do session.base[id] = v end
  if #lines > M.MAX_ALERT_LINES then
    local extra = #lines - M.MAX_ALERT_LINES
    for i = #lines, M.MAX_ALERT_LINES + 1, -1 do lines[i] = nil end
    lines[#lines + 1] = "+" .. plural(extra, "more page") .. ": /pages"
  end
  for _, l in ipairs(lines) do M.Note(l) end
  return lines
end
function M.NewLine(pg, gained, a)
  local st = a.chapters[pg.ch]
  local e = a.pages[pg.id]
  local head = "Page " .. pg.n .. (gained > 1 and (" x" .. gained) or "") .. " (Chapter " .. st.ch.roman .. ")"
  if st.state == "book" then return head .. ": spare, your book is handed in." end
  if st.state == "made" then return head .. ": spare, Chapter " .. st.ch.roman .. " is already made." end
  if st.state == "unknown" or not e or not e.total then return head .. "." end
  if e.total - gained >= 1 then return head .. ": spare, you already had it." end
  if st.state == "ready" then return head .. ": new. Chapter " .. st.ch.roman .. " is complete - hand it in to " .. M.NPC .. "." end
  if st.state == "fetch" then return head .. ": new. Chapter " .. st.ch.roman .. " is complete with pages from your bank or mail." end
  return head .. ": new. Chapter " .. st.ch.roman .. " " .. st.have .. " of " .. #st.pages .. ", still missing " .. M.JoinList(st.missing) .. "."
end

-- Scanning ----------------------------------------------------------------------------------------------------------------
function M.RequestScan(delay)
  session.scanToken = session.scanToken + 1
  local tok = session.scanToken
  after(delay or M.SCAN_DELAY, function() if tok == session.scanToken then M.Scan() end end)
end
function M.Scan()
  if not me or M.Paused() then return nil end
  if inCombat() then session.scanAfterCombat = true; return nil end
  local s = M.Read()
  M.Remember(s)
  local c = db.chars[M.CharKey()]
  s.m = c and c.m
  local a = M.Analyze(s)
  session.last, session.lastA = s, a
  M.CheckNew(s, a)
  M.Changed("data")
  return s, a
end

-- Swap finder (opt-in addon messages) ----------------------------------------------------------------------------------------
-- Message: "<Q|R>:<spare pages>:<needed pages>", page numbers separated by commas, "-" for none. Q asks, R answers.
local function numList(set)
  local out = {}
  for _, pg in ipairs(M.PAGES) do if set[pg.n] then out[#out + 1] = pg.n end end
  return #out > 0 and table.concat(out, ",") or "-"
end
function M.Encode(kind, a)
  local spare, need = {}, {}
  for _, s in ipairs(a.spare) do spare[s.n] = true end
  for _, n in ipairs(a.missing) do need[n] = true end
  return kind .. ":" .. numList(spare) .. ":" .. numList(need)
end
local function parseList(s)
  local out, count = {}, 0
  if s == "-" then return out end
  for part in s:gmatch("[^,]+") do
    local n = tonumber(part)
    if not n or not part:match("^%d%d?$") or not M.PageByNum[n] then return nil end
    if not out[n] then out[n] = true; count = count + 1 end
    if count > #M.PAGES then return nil end
  end
  return out
end
function M.Decode(msg)
  msg = str(msg)
  if not msg or #msg > M.MAX_MSG then return nil end
  local kind, sp, nd = msg:match("^([QR]):([%d,%-]+):([%d,%-]+)$")
  if not kind then return nil end
  local spare, need = parseList(sp), parseList(nd)
  if not spare or not need then return nil end
  return kind, spare, need
end

local function groupChannel()
  local cat = rawget(_G, "LE_PARTY_CATEGORY_INSTANCE")
  if cat and call(global("IsInGroup"), cat) == true then return "INSTANCE_CHAT" end
  if call(global("IsInRaid")) == true then return "RAID" end
  if call(global("IsInGroup")) == true then return "PARTY" end
end
M.GroupChannel = groupChannel

-- Is this full name in your group right now? true / false, nil when some names could not be read.
function M.InGroup(full)
  if not full then return nil end
  local raid = call(global("IsInRaid")) == true
  local n = num(call(global("GetNumGroupMembers"))) or 0
  local unsure = false
  local units = {}
  if raid then for i = 1, math.min(n, 40) do units[#units + 1] = "raid" .. i end
  else for i = 1, 4 do units[#units + 1] = "party" .. i end end
  for _, u in ipairs(units) do
    local exists = call(global("UnitExists"), u)
    if exists == true then
      local nm, rl = call(UnitName, u)
      if isSecret(nm) or isSecret(rl) then unsure = true
      else
        local key = M.Norm(nm, rl)
        if not key then unsure = true elseif M.Same(key, full) then return true end
      end
    elseif isSecret(exists) then unsure = true end
  end
  if unsure then return nil end
  return false
end
-- Is this full name in your guild? nil while the guild roster is not loaded.
function M.InGuild(full)
  if not full or call(global("IsInGuild")) ~= true then return full and false or nil end
  local n = num(call(global("GetNumGuildMembers")))
  if not n or n <= 0 then return nil end
  local unsure = false
  for i = 1, math.min(n, 1000) do
    local nm = call(global("GetGuildRosterInfo"), i)
    if isSecret(nm) then unsure = true
    else
      local key = M.Norm(nm)
      if key and M.Same(key, full) then return true end
    end
  end
  if unsure then return nil end
  return false
end
-- Who may tell us things on this channel.
function M.Trusted(full, channel)
  if channel == "GUILD" then return M.InGuild(full) == true end
  if channel == "PARTY" or channel == "RAID" or channel == "INSTANCE_CHAT" then return M.InGroup(full) == true end
  return false
end

function M.ChatLocked()
  return call(api("C_ChatInfo", "InChatMessagingLockdown")) == true
end
-- Send one addon message. true only when the client says it went out.
function M.SendAddon(msg, channel)
  local f = api("C_ChatInfo", "SendAddonMessage") or global("SendAddonMessage")
  if not f then return false, "no addon messages in this client" end
  local ok, res = pcall(f, M.PREFIX, msg, channel)
  if not ok then return false, "the client refused" end
  local E = Enum and Enum.SendAddonMessageResult
  if res == true or res == 0 or (E and res == E.Success) then return true end
  if res == nil then return nil, "not confirmed" end
  return false, "the client refused (code " .. tostring(num(res) or "?") .. ")"
end

function M.Channels()
  local out = {}
  if call(global("IsInGuild")) == true then out[#out + 1] = "GUILD" end
  local g = groupChannel()
  if g then out[#out + 1] = g end
  return out
end

function M.Ask()
  if M.Paused() then say("paused - /pages on to resume"); return false end
  if not me.share then say("sharing is off on this character. /pages share on lets you ask (and answer) your guild and group."); return false end
  if inCombat() then say("after combat."); return false end
  local now = M.Now()
  if session.lastAsk and now - session.lastAsk < M.ASK_GAP then
    say("you just asked - wait " .. plural(M.ASK_GAP - (now - session.lastAsk), "second") .. "."); return false
  end
  if M.ChatLocked() then say("chat is locked by the game right now; try again after the fight or encounter."); return false end
  local chans = M.Channels()
  if #chans == 0 then say("not in a guild or group: nobody to ask."); return false end
  local _, a = M.Current()
  local msg = M.Encode("Q", a)
  local sent, notes, unconfirmed = {}, {}, false
  for _, ch in ipairs(chans) do
    local ok, why = M.SendAddon(msg, ch)
    if ok ~= false then sent[#sent + 1] = ch end
    if ok == nil then unconfirmed = true end
    if ok == false then notes[#notes + 1] = ch:lower() .. ": " .. why end
  end
  if #sent == 0 then
    session.ask = nil
    say("could not ask (" .. table.concat(notes, "; ") .. ").")
    return false
  end
  session.lastAsk = now
  session.askToken = session.askToken + 1
  local tok = session.askToken
  session.ask = { t = now, tok = tok, chans = sent }
  local names = {}
  for _, c in ipairs(sent) do names[#names + 1] = c == "GUILD" and "guild" or "group" end
  say((unconfirmed and "asked (the client did not confirm) your " or "asked your ") .. M.JoinList(names) ..
    "; only players with Pagewise and sharing on can answer." .. (#notes > 0 and (" Not sent: " .. table.concat(notes, "; ") .. ".") or ""))
  after(M.ASK_WAIT, function() if session.ask and session.ask.tok == tok then M.AskSummary() end end)
  return true
end

-- Partners: what another player with sharing on told us.
function M.StorePartner(full, channel, spare, need)
  local count = 0
  for _ in pairs(session.partners) do count = count + 1 end
  if not session.partners[full] and count >= M.MAX_PARTNERS then return false end
  session.partners[full] = { t = M.Now(), ch = channel, spare = spare, need = need }
  M.Changed("partners")
  return true
end
function M.PrunePartners()
  local now = M.Now()
  local removed = 0
  for full, p in pairs(session.partners) do
    local drop = now - p.t > M.PARTNER_TTL
    if not drop then
      if p.ch == "GUILD" then drop = M.InGuild(full) == false
      else drop = M.InGroup(full) == false end
    end
    if drop then session.partners[full] = nil; removed = removed + 1 end
  end
  if removed > 0 then M.Changed("partners") end
  return removed
end
function M.PartnersWithSpare(n)
  local out = {}
  local now = M.Now()
  for full, p in pairs(session.partners) do
    if now - p.t <= M.PARTNER_TTL and p.spare[n] then out[#out + 1] = M.Short(full) end
  end
  table.sort(out)
  return out
end
-- Swaps with the players who answered: what they can give you and what you can give them.
function M.Matches(a)
  local out = {}
  local mine = {}
  for _, s in ipairs(a.spare) do mine[s.n] = true end
  local now = M.Now()
  for full, p in pairs(session.partners) do
    if now - p.t <= M.PARTNER_TTL then
      local give, get = {}, {}
      for _, n in ipairs(a.missing) do if p.spare[n] then get[#get + 1] = n end end
      for _, pg in ipairs(M.PAGES) do if p.need[pg.n] and mine[pg.n] then give[#give + 1] = pg.n end end
      if #give > 0 or #get > 0 then out[#out + 1] = { who = M.Short(full), get = get, give = give } end
    end
  end
  table.sort(out, function(x, y) return x.who < y.who end)
  return out
end
function M.MatchLine(m)
  local parts = {}
  if #m.get > 0 then parts[#parts + 1] = "has " .. M.JoinList(m.get) .. " for you" end
  if #m.give > 0 then parts[#parts + 1] = "needs " .. M.JoinList(m.give) .. " (you have spares)" end
  return esc(m.who) .. " " .. table.concat(parts, "; ")
end
function M.AskSummary()
  local ask = session.ask
  if not ask then return nil end
  local answered = 0
  for _, p in pairs(session.partners) do if p.t >= ask.t then answered = answered + 1 end end
  local _, a = M.Current()
  local list = M.Matches(a)
  local line
  if answered == 0 then line = "nobody with Pagewise sharing answered."
  elseif #list == 0 then line = plural(answered, "player") .. " answered; no page swaps with you right now."
  else
    local bits = {}
    for i, m in ipairs(list) do if i <= 3 then bits[#bits + 1] = M.MatchLine(m) end end
    line = plural(answered, "player") .. " answered: " .. table.concat(bits, ". ") .. (#list > 3 and (". +" .. (#list - 3) .. " more in /pages") or "") .. "."
  end
  M.Note(line)
  return line
end

function M.OnAddonMessage(prefix, msg, channel, sender)
  if isSecret(prefix) or prefix ~= M.PREFIX then return "prefix" end
  if not me or M.Paused() or not me.share then return "off" end
  channel = str(channel)
  if channel ~= "GUILD" and channel ~= "PARTY" and channel ~= "RAID" and channel ~= "INSTANCE_CHAT" then return "channel" end
  local full = M.Norm(sender)
  if not full then return "sender" end
  if M.Same(full, M.CharKey()) then return "self" end
  local kind, spare, need = M.Decode(msg)
  if not kind then return "bad" end
  -- cheap checks before the roster scan: answers nobody asked for, and a sender talking faster than HEARD_GAP
  local now = M.Now()
  if kind == "R" and (not session.ask or now - session.ask.t > M.LATE_REPLY) then return "unasked" end
  local lk = full:lower()
  local last = session.heard[lk]
  if last and now - last < M.HEARD_GAP then return "flood" end
  if not last then
    if session.heardN >= 200 then session.heard, session.heardN = {}, 0 end
    session.heardN = session.heardN + 1
  end
  session.heard[lk] = now
  if not M.Trusted(full, channel) then return "untrusted" end
  if kind == "R" then
    M.StorePartner(full, channel, spare, need)
    return "stored"
  end
  M.StorePartner(full, channel, spare, need)
  -- answer once per channel per REPLY_GAP; never in combat or during a chat lockdown
  local key = channel == "GUILD" and "GUILD" or "GROUP"
  if inCombat() or M.ChatLocked() then return "stored" end
  if session.lastReply[key] and now - session.lastReply[key] < M.REPLY_GAP then return "stored" end
  local _, a = M.Current()
  local ok = M.SendAddon(M.Encode("R", a), channel)
  if ok ~= false then session.lastReply[key] = now end
  return ok ~= false and "answered" or "stored"
end

-- Barnil's dialog: which of the book's quests he offers or waits for --------------------------------------------------------
function M.GossipQuestIDs()
  local ids, any = {}, false
  local G = rawget(_G, "C_GossipInfo")
  if type(G) ~= "table" then return ids, false end
  for _, fn in ipairs({ "GetAvailableQuests", "GetActiveQuests" }) do
    local list = call(G[fn])
    if type(list) == "table" then
      for _, q in ipairs(list) do
        local id = type(q) == "table" and num(q.questID) or nil
        if id and M.QUESTS[id] then ids[id] = true; any = true end
      end
    end
  end
  return ids, any
end
function M.GreetingQuestIDs()
  local ids, any = {}, false
  local na = num(call(global("GetNumAvailableQuests"))) or 0
  for i = 1, math.min(na, 30) do
    local r = { call(global("GetAvailableQuestInfo"), i) }
    local id = num(r[5])
    if id and M.QUESTS[id] then ids[id] = true; any = true end
  end
  local nc = num(call(global("GetNumActiveQuests"))) or 0
  for i = 1, math.min(nc, 30) do
    local id = num(call(global("GetActiveQuestID"), i))
    if id and M.QUESTS[id] then ids[id] = true; any = true end
  end
  return ids, any
end
function M.DetailQuestID()
  local id = num(call(global("GetQuestID")))
  if id and M.QUESTS[id] then return id end
end
-- Card text for Barnil: one line per chapter and the book.
function M.CardLines()
  local _, a = M.Current()
  local out = {}
  for _, st in ipairs(a.chapters) do out[#out + 1] = M.ChapterLine(st) end
  local b = M.BookLine(a)
  if b then out[#out + 1] = b end
  return out, a
end

-- SavedVariables ----------------------------------------------------------------------------------------------------------
M.DEFAULTS = { alert = true, card = true, tip = true }
local function cleanCounts(c)
  if type(c) ~= "table" or not num(c.b) or c.b < 0 then return nil end
  local o = { b = math.min(M.MAX_COUNT, math.floor(c.b)), k = 0 }
  if num(c.k) and c.k >= 0 then o.k = math.min(M.MAX_COUNT, math.floor(c.k)) end
  if num(c.w) and c.w >= 0 then o.w = math.min(M.MAX_COUNT, math.floor(c.w)) end
  return o
end
local function bool3(v) if v == true then return true elseif v == false then return false end return nil end
function M.CleanChar(c)
  if type(c) ~= "table" then return nil end
  local o = { t = num(c.t) or 0, p = {}, c = {} }
  if c.f == "Horde" or c.f == "Alliance" then o.f = c.f end
  if num(c.lv) and c.lv >= 1 and c.lv <= 100 then o.lv = math.floor(c.lv) end
  local any = false
  if type(c.p) == "table" then
    for _, pg in ipairs(M.PAGES) do
      local x = cleanCounts(c.p[pg.id])
      if x then o.p[pg.id] = x; any = true end
    end
  end
  if type(c.c) == "table" then
    for i = 1, #M.CHAPTERS do
      local x = c.c[i]
      if type(x) == "table" then
        local h = num(x.h)
        local hb = num(x.hb)
        o.c[i] = { d = bool3(x.d), h = h and h >= 0 and math.min(M.MAX_COUNT, math.floor(h)) or nil,
          hb = hb and hb >= 0 and math.min(M.MAX_COUNT, math.floor(hb)) or nil }
      end
    end
  end
  o.bk = bool3(c.bk)
  if type(c.m) == "table" and num(c.m.t) then
    local m = { t = c.m.t, p = {} }
    if c.m.part == true then m.part = true end
    if type(c.m.p) == "table" then
      for _, pg in ipairs(M.PAGES) do
        local v = num(c.m.p[pg.id])
        if v and v > 0 then m.p[pg.id] = math.min(M.MAX_COUNT, math.floor(v)) end
      end
    end
    o.m = m
  end
  if not any then o.p = nil end
  if not o.p and not o.m then return nil end
  return o
end

function M.Sanitize(raw)
  raw = type(raw) == "table" and raw or {}
  -- a fresh table: keys this version does not know are dropped, not carried forever
  local d = { v = 1, opts = {} }
  local ro = type(raw.opts) == "table" and raw.opts or {}
  for k, v in pairs(M.DEFAULTS) do if type(ro[k]) == "boolean" then d.opts[k] = ro[k] else d.opts[k] = v end end
  local chars = {}
  if type(raw.chars) == "table" then
    for k, c in pairs(raw.chars) do
      if type(k) == "string" and #k <= 60 and not k:find("|", 1, true) then
        local o = M.CleanChar(c)
        if o then chars[k] = o end
      end
    end
  end
  d.chars = chars
  db = d
  M.TrimChars()
  return d
end
function M.SanitizeChar(raw)
  local c = type(raw) == "table" and raw or {}
  if c.paused ~= true then c.paused = nil end
  if c.share ~= true then c.share = nil end
  for k in pairs(c) do if k ~= "paused" and k ~= "share" then c[k] = nil end end
  return c
end

function M.Init()
  PagewiseDB = M.Sanitize(PagewiseDB)
  db = PagewiseDB
  PagewiseCharDB = M.SanitizeChar(PagewiseCharDB)
  me = PagewiseCharDB
  M.db, M.me = db, me
end

function M.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if M.HideAll then M.HideAll() end
    session.notes, session.base, session.ask = {}, nil, nil
    session.partners = {}
    say("paused on this character: no lines, card, tooltip lines or sharing. /pages on to resume.")
  else
    say("on.")
    M.RequestScan()
  end
  M.Changed("paused")
end

function M.SetShare(on)
  if on then
    me.share = true
    local reg = api("C_ChatInfo", "RegisterAddonMessagePrefix") or global("RegisterAddonMessagePrefix")
    call(reg, M.PREFIX)
    say("sharing on for this character: /pages ask asks your guild and group, and you answer their asks with your spare and missing page numbers (nothing else).")
  else
    me.share = nil
    session.partners, session.ask = {}, nil
    say("sharing off: no asks, no answers.")
  end
  M.Changed("opts")
end

-- Sample alert for /pages test (invented, nothing stored).
function M.Sample()
  local rec = { p = {}, c = {}, bk = false }
  for _, pg in ipairs(M.PAGES) do rec.p[pg.id] = { b = 0, k = 0 } end
  for i = 1, 4 do rec.c[i] = { d = false, h = 0, hb = 0 } end
  rec.p[2734].b, rec.p[2735].b, rec.p[2738].b = 1, 1, 1
  local a = M.Analyze(rec)
  return M.NewLine(M.PageByID[2738], 1, a)
end

-- Slash ------------------------------------------------------------------------------------------------------------------
M.HELP = {
  "/pages - window: chapters, missing pages, spares, your characters and swaps",
  "/pages list - the chapters in chat   /pages alts - pages on your other characters",
  "/pages lf - put a \"LF pages ..., have spare ...\" line into your chat box (you press Enter to send it)",
  "/pages share on|off - opt in to swaps with your guild and group (this character)   /pages ask - ask them now",
  "/pages alert on|off - a line when a page lands in your bags   /pages card on|off - the card next to " .. M.NPC,
  "/pages tip on|off - tooltip lines on pages   /pages forget <character> - drop a character's record",
  "/pages test - a sample line (nothing stored)   /pages off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function M.PutInChat(line)
  if not line then return false end
  if M.ChatLocked() then say("chat is locked by the game right now; try again later."); return false end
  -- OpenChat writes into ChooseBoxForSend's box, which can hold unsent text without focus (IM-style chat)
  local boxes = { call(api("ChatFrameUtil", "GetActiveWindow") or global("ChatEdit_GetActiveWindow")),
    call(api("ChatFrameUtil", "ChooseBoxForSend") or global("ChatEdit_ChooseBoxForSend")) }
  for i = 1, 2 do
    local box = boxes[i]
    if box ~= nil then
      local ok, t = false, nil
      if type(box) == "table" and not isSecret(box) and type(box.GetText) == "function" then ok, t = pcall(box.GetText, box) end
      if not ok or isSecret(t) or (type(t) == "string" and t:find("%S")) then
        say("your chat box has text in it; send or clear it first."); return false
      end
    end
  end
  local f = api("ChatFrameUtil", "OpenChat") or global("ChatFrame_OpenChat")
  if not f or not pcall(f, line) then say("could not open the chat box."); return false end
  return true
end

function M.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local argRaw = arg or ""
  arg = argRaw:lower()
  if cmd == "off" or cmd == "pause" then M.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then M.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(M.HELP) do say(l) end
  elseif M.Paused() then say("paused - /pages on to resume")
  elseif cmd == "" or cmd == "show" then
    if inCombat() then say("after combat."); return end
    if M.Toggle then M.Toggle() else for _, l in ipairs(M.SummaryLines(select(2, M.Current()))) do say(esc(l)) end end
  elseif cmd == "list" or cmd == "status" then
    local _, a = M.Current()
    for _, l in ipairs(M.SummaryLines(a)) do say(esc(l)) end
  elseif cmd == "alts" then
    local list = M.Alts()
    if #list == 0 then say("no other characters recorded yet. Log in on them once.") end
    for _, e in ipairs(list) do say(M.AltLine(e)) end
  elseif cmd == "lf" or cmd == "post" then
    if inCombat() then say("after combat."); return end
    local _, a = M.Current()
    local line = M.LFLine(a)
    if not line then say(a.unknown and "not sure yet which pages you need (quest data not loaded)." or "you are not missing any page."); return end
    M.PutInChat(line)
  elseif cmd == "ask" then M.Ask()
  elseif cmd == "share" then M.SetShare(onOff(arg, me.share == true))
  elseif cmd == "test" then say("sample: " .. M.Sample())
  elseif cmd == "forget" then
    local target = M.Norm(argRaw)
    if not target then say("usage: /pages forget <character>"); return end
    local found
    for k in pairs(db.chars) do if M.Same(k, target) then found = k end end
    if found and not M.Same(found, M.CharKey()) then db.chars[found] = nil; say(esc(M.Short(found)) .. " forgotten."); M.Changed("data")
    else say("no other character " .. esc(argRaw) .. " recorded.") end
  elseif M.DEFAULTS[cmd] ~= nil then
    db.opts[cmd] = onOff(arg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "card" and not db.opts.card and M.HideCard then M.HideCard() end
    M.Changed("opts")
  else
    for _, l in ipairs(M.HELP) do say(l) end
  end
end

-- True when another addon already registered this command (SLASH_<KEY>1..9 globals).
function M.SlashTaken(cmd)
  for key in pairs(SlashCmdList) do
    if key ~= "PAGEWISE" and type(key) == "string" then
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
M.BUSY_OPEN = { MAIL_SHOW = "mail", BANKFRAME_OPENED = "bank", MERCHANT_SHOW = "merchant", TRADE_SHOW = "trade",
  AUCTION_HOUSE_SHOW = "ah", GUILDBANKFRAME_OPENED = "gbank" }
M.BUSY_CLOSE = { MAIL_CLOSED = "mail", BANKFRAME_CLOSED = "bank", MERCHANT_CLOSED = "merchant", TRADE_CLOSED = "trade",
  AUCTION_HOUSE_CLOSED = "ah", GUILDBANKFRAME_CLOSED = "gbank" }
local events = { "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED",
  "PLAYER_REGEN_ENABLED", "MAIL_INBOX_UPDATE", "PLAYER_INTERACTION_MANAGER_FRAME_SHOW", "PLAYER_INTERACTION_MANAGER_FRAME_HIDE",
  "QUEST_TURNED_IN", "GOSSIP_SHOW", "GOSSIP_CLOSED", "QUEST_GREETING", "QUEST_DETAIL", "QUEST_PROGRESS", "QUEST_COMPLETE",
  "QUEST_FINISHED", "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "GUILD_ROSTER_UPDATE" }
for e in pairs(M.BUSY_OPEN) do events[#events + 1] = e end
for e in pairs(M.BUSY_CLOSE) do events[#events + 1] = e end
for _, e in ipairs(events) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

-- The card for Barnil: shown on his dialog when one of the book's quests is there.
function M.OnNpc(event)
  if not db.opts.card or inCombat() then return false end
  local any
  if event == "GOSSIP_SHOW" then any = select(2, M.GossipQuestIDs())
  elseif event == "QUEST_GREETING" then any = select(2, M.GreetingQuestIDs())
  else any = M.DetailQuestID() ~= nil end
  if any then
    session.npcOpen = true
    if M.ShowCard then M.ShowCard() end
  elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" then
    -- a different NPC (or one of Barnil's other quests): no card
    session.npcOpen = nil
    if M.HideCard then M.HideCard() end
  end
  return any
end

function M.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Pagewise" then return end
    M.Init()
    SLASH_PAGEWISE1 = "/pagewise"
    if not M.SlashTaken("/pages") then SLASH_PAGEWISE2 = "/pages" end
    SlashCmdList.PAGEWISE = M.Slash
    if me.share then call(api("C_ChatInfo", "RegisterAddonMessagePrefix") or global("RegisterAddonMessagePrefix"), M.PREFIX) end
    if M.InitUI then M.InitUI() end
    return
  end
  if not me then return end
  -- every addon's messages arrive here: ours are told apart first, with nothing else done
  if event == "CHAT_MSG_ADDON" then M.OnAddonMessage(...); return end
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
    if session.scanAfterCombat then session.scanAfterCombat = nil; M.RequestScan() end
    return
  end
  -- windows that move items are tracked even while paused, so resuming does not see a bank visit as loot
  if M.BUSY_OPEN[event] then session.busy[M.BUSY_OPEN[event]] = true end
  if M.BUSY_CLOSE[event] then
    session.busy[M.BUSY_CLOSE[event]] = nil
    session.busyUntil = M.Now() + M.BUSY_GRACE
  end
  if event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW" or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
    local kind = ...
    local k = "pim" .. tostring(num(kind) or "?")
    session.busy[k] = (event == "PLAYER_INTERACTION_MANAGER_FRAME_SHOW") or nil
    if event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then
      session.busyUntil = M.Now() + M.BUSY_GRACE
      if kind == nil then
        for key in pairs(session.busy) do if key:find("^pim") then session.busy[key] = nil end end
      end
    end
  end
  -- a loading screen closes every mailbox, bank, trade and vendor window (also while paused)
  if event == "PLAYER_ENTERING_WORLD" then session.busy = {} end
  if M.Paused() then return end
  if event == "PLAYER_ENTERING_WORLD" then
    local isLogin, isReload = ...
    if not isSecret(isLogin) and not isSecret(isReload) and (isLogin == true or isReload == true) then
      session.loginAt = M.Now()
      session.base = nil
    end
    M.RequestScan(2)
  elseif event == "BAG_UPDATE_DELAYED" then
    M.RequestScan()
  elseif M.BUSY_OPEN[event] or M.BUSY_CLOSE[event] or event:find("^PLAYER_INTERACTION_MANAGER") then
    if event == "MAIL_SHOW" then M.RequestScan() end
    if M.BUSY_CLOSE[event] or event == "PLAYER_INTERACTION_MANAGER_FRAME_HIDE" then M.RequestScan() end
  elseif event == "MAIL_INBOX_UPDATE" then
    local m, n = M.ScanMail()
    if m and (n > 0 or M.MailOpen()) then M.RememberMail(m) end
    M.RequestScan()
  elseif event == "QUEST_TURNED_IN" then
    local qid = num((...))
    if qid and M.QUESTS[qid] then
      session.turnedIn[qid] = true
      M.RequestScan()
      if M.RefreshCard then M.RefreshCard() end
    end
  elseif event == "GOSSIP_SHOW" or event == "QUEST_GREETING" or event == "QUEST_DETAIL" or event == "QUEST_PROGRESS"
    or event == "QUEST_COMPLETE" then
    M.OnNpc(event)
  elseif event == "GOSSIP_CLOSED" or event == "QUEST_FINISHED" then
    session.npcOpen = nil
    session.npcClosedAt = M.Now()
    if M.HideCard then M.HideCard() end
  elseif event == "GROUP_ROSTER_UPDATE" or event == "GUILD_ROSTER_UPDATE" then
    -- roster events come in bursts: prune once, a moment later
    if next(session.partners) then
      session.pruneToken = (session.pruneToken or 0) + 1
      local tok = session.pruneToken
      after(2, function() if tok == session.pruneToken then M.PrunePartners() end end)
    end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(M.OnEvent, ...)
  if not ok and M.debug then say("error: " .. tostring(err)) end
end)
