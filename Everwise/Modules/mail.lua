-- Mail and restock (from Mailclock and Restock). Each time you open a mailbox, that character's letters are remembered:
-- when each expires and whether it holds items or gold. At login, one line per character with items or gold expiring
-- within 3 days. And a restock list: how many of an item you want to carry; at a vendor that sells something you are
-- short of, one line says what and what it costs. Read only: it never takes mail and never buys anything.
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, call, api, isSecret = EW.str, EW.num, EW.call, EW.api, EW.isSecret

local M = EW:RegisterModule({ id = "mail", name = "Mail and restock", tab = "mail", order = 60, standalone = { "Mailclock", "Restock" } })
if not M then return end
M.SOON = 3 * 86400        -- the login note covers letters expiring within this
M.MAX_LETTERS = 100       -- letters remembered per character
M.MAX_LIST = 50           -- items on the restock list
M.NOTE_DELAY = 5          -- seconds after login before the mail note
M.MAX_MERCHANT = 200      -- merchant slots read (a sanity bound)

local S = EW.S
local Wall = EW.Wall
local session = {}
M.session = session

local function display(key)
  local realm = EW.MyRealm()
  if realm and key:sub(-#realm - 1) == "-" .. realm then return (key:gsub("%-.*$", "")) end
  return key
end
M.Display = display

-- "30 min", "5 h", "2.5 days"
function M.Span(s)
  if s < 3600 then return math.max(1, math.floor(s / 60)) .. " min" end
  if s < 86400 then return math.floor(s / 3600) .. " h" end
  return string.format("%.1f days", s / 86400)
end

-- Mailbox (Mailclock) --------------------------------------------------------------------------------------------------
-- Reads the open inbox into this character's record. Any unreadable letter skips the whole read: what was known stays.
function M.Scan(now)
  now = now or Wall()
  local n, total = call(api(nil, "GetInboxNumItems"))
  n, total = num(n), num(total)
  if not n or n < 0 then return nil end
  n = math.min(math.floor(n), M.MAX_LETTERS)
  total = (total and total >= n) and math.floor(total) or n
  local f = api(nil, "GetInboxHeaderInfo")
  if not f then return nil end
  local mail = {}
  for i = 1, n do
    local ok, _, _, _, _, money, cod, daysLeft, hasItem = pcall(f, i)
    if not ok or not num(daysLeft) or isSecret(money) or isSecret(cod) or isSecret(hasItem) then return nil end
    local items = 0
    if hasItem then items = math.max(0, math.floor(num(hasItem) or 1)) end
    mail[#mail + 1] = { exp = now + math.floor(daysLeft * 86400), items = items, money = math.max(0, num(money) or 0), cod = math.max(0, num(cod) or 0) }
  end
  table.sort(mail, function(a, b) return a.exp < b.exp end)
  -- the mailbox shows at most 50 letters; the rest wait on the server and their expiry is not known yet
  M.c.mail, M.c.checked, M.c.more = mail, now, math.max(0, total - n)
  EW:Changed("mail")
  EW:Changed("alts")
  return mail
end

local function valuable(m) return m.items > 0 or m.money > 0 end

-- One character's remembered mailbox: count, valuable, items, money, first (earliest valuable expiry), gone.
-- With limit, only letters expiring before then count.
function M.MailSummary(c, now, limit)
  now = now or Wall()
  local s = { count = 0, valuable = 0, items = 0, money = 0, first = nil, gone = 0 }
  for _, m in ipairs(type(c) == "table" and c.mail or {}) do
    if m.exp <= now then s.gone = s.gone + 1
    elseif not limit or m.exp <= limit then
      s.count = s.count + 1
      if valuable(m) then
        s.valuable = s.valuable + 1; s.items = s.items + m.items; s.money = s.money + m.money
        if not s.first or m.exp < s.first then s.first = m.exp end
      end
    end
  end
  return s
end

function M.What(s)
  local parts = {}
  if s.items > 0 then parts[#parts + 1] = EW.Plural(s.items, "item") end
  if s.money > 0 then parts[#parts + 1] = EW.Money(s.money) end
  return table.concat(parts, " and ")
end

-- Characters with items or gold expiring soon: { key, s }, soonest first.
function M.Soon(now)
  now = now or Wall()
  local out = {}
  for k, c in pairs(EW:Chars()) do
    local s = M.MailSummary(c.m and c.m.mail, now, now + M.SOON)
    if s.first then out[#out + 1] = { key = k, s = s } end
  end
  table.sort(out, function(a, b) if a.s.first ~= b.s.first then return a.s.first < b.s.first end return a.key < b.key end)
  return out
end

function M.NoteText(e, now)
  local who = e.key == EW.key and "You have" or (display(e.key) .. " has")
  return string.format("%s mail with %s expiring in %s.", who, M.What(e.s), M.Span(e.s.first - (now or Wall())))
end

function M.LoginNote(now)
  now = now or Wall()
  local soon = M.Soon(now)
  for _, e in ipairs(soon) do EW:Notify("mail", "expire:" .. e.key, M.NoteText(e, now)) end
  return #soon
end

-- Restock (read only) ----------------------------------------------------------------------------------------------------
local function idFromLink(s)
  s = str(s)
  local id = s and tonumber(s:match("item:(%d+)"))
  if id and id > 0 then return id end
end
M.IdFromLink = idFromLink

-- How many you carry (bags and reagent bag): nil when it cannot be read (unknown, not zero).
function M.Have(id)
  local n = num(call(api("C_Item", "GetItemCount"), id))
  if n and n >= 0 then return math.floor(n) end
end

local function merchantInfo(i)
  local C = rawget(_G, "C_MerchantFrame")
  if type(C) == "table" and type(C.GetItemInfo) == "function" then
    local t = call(C.GetItemInfo, i)
    if type(t) ~= "table" or isSecret(t) then return nil end
    return str(t.name), num(t.price), num(t.stackCount), num(t.numAvailable), t.hasExtendedCost == true
  end
  local name, _, price, batch, available, _, _, extended = call(api(nil, "GetMerchantItemInfo"), i)
  return str(name), num(price), num(batch), num(available), extended == true
end

-- What this vendor sells that you are short of: { id, name, need, buys, batch, cost (nil = unknown) }; items that cost
-- tokens or other items come back in the second list.
function M.Shopping()
  local out, tokens = {}, {}
  local n = num(call(api(nil, "GetMerchantNumItems"))) or 0
  for i = 1, math.min(math.floor(n), M.MAX_MERCHANT) do
    local id = idFromLink(call(api(nil, "GetMerchantItemLink"), i))
    local want = id and M.p.list[id]
    local have = want and M.Have(id)
    if want and have and want.count - have > 0 then
      local need = want.count - have
      local name, price, batch, available, extended = merchantInfo(i)
      batch = (batch and batch > 0) and math.floor(batch) or 1
      local buys = math.ceil(need / batch)
      if available and available >= 0 then buys = math.min(buys, math.floor(available)) end
      if extended then tokens[#tokens + 1] = name or want.name
      elseif buys > 0 then
        out[#out + 1] = { id = id, name = name or want.name, need = need, buys = buys, batch = batch, cost = price and buys * price or nil }
      end
    end
  end
  return out, tokens
end

function M.ShoppingText(list)
  local parts, total, unknown = {}, 0, false
  for _, e in ipairs(list) do
    parts[#parts + 1] = string.format("%s x%d", e.name, e.need)
    if e.cost then total = total + e.cost else unknown = true end
  end
  local cost = unknown and (total > 0 and ("at least " .. EW.Money(total)) or "cost not readable") or EW.Money(total)
  return string.format("Short of: %s (%s here).", table.concat(parts, ", "), cost)
end

-- One note per vendor visit.
function M.OnMerchant()
  if session.noted or not EW:ServiceOpen("merchant") or next(M.p.list) == nil then return 0 end
  local list, tokens = M.Shopping()
  if #list == 0 and #tokens == 0 then return 0 end
  session.noted = true
  if #list > 0 then EW:Notify("mail", "restock", M.ShoppingText(list)) end
  if #tokens > 0 then EW:Notify("mail", "restock-tokens", "Short of " .. table.concat(tokens, ", ") .. ": sold for tokens or items here.") end
  return #list
end

-- An item to add: a link, a name the client knows, or an item the open vendor sells.
function M.Lookup(text)
  local id = idFromLink(text)
  if id then return id, text:match("%[(.-)%]") or ("item " .. id) end
  local name, link = call(api("C_Item", "GetItemInfo"), text)
  if str(link) and idFromLink(link) then return idFromLink(link), str(name) or text end
  if EW:ServiceOpen("merchant") then
    local n = num(call(api(nil, "GetMerchantNumItems"))) or 0
    for i = 1, math.min(math.floor(n), M.MAX_MERCHANT) do
      local nm = merchantInfo(i)
      if nm and nm:lower() == text:lower() then return idFromLink(call(api(nil, "GetMerchantItemLink"), i)), nm end
    end
  end
end

-- An item on the list: by link, exact name, then part of a name; several partial matches come back as a list.
function M.Find(text)
  local list = M.p.list
  local linked = idFromLink(text)
  if linked then return list[linked] and linked, list[linked] and list[linked].name end
  local low = text:lower()
  for id, w in pairs(list) do if w.name:lower() == low then return id, w.name end end
  local found = {}
  for id, w in pairs(list) do if w.name:lower():find(low, 1, true) then found[#found + 1] = { id, w.name } end end
  if #found == 1 then return found[1][1], found[1][2] end
  if #found > 1 then
    local names = {}
    for _, f in ipairs(found) do names[#names + 1] = f[2] end
    table.sort(names)
    return nil, nil, names
  end
end

local function listCount() local n = 0; for _ in pairs(M.p.list) do n = n + 1 end; return n end

-- Saved data ---------------------------------------------------------------------------------------------------------------
function M:Sanitize(kind, old)
  old = old or {}
  if kind == "char" then
    local mail = S.list(old.mail, M.MAX_LETTERS, function(m)
      if type(m) ~= "table" or not S.time(m.exp) then return nil end
      return { exp = S.time(m.exp), items = S.int(m.items, 0, 1000) or 0, money = S.int(m.money, 0, 1e13) or 0, cod = S.int(m.cod, 0, 1e13) or 0 }
    end)
    table.sort(mail, function(a, b) return a.exp < b.exp end)
    return { mail = mail, checked = S.time(old.checked), more = S.int(old.more, 0, 100000) or 0 }
  elseif kind == "private" then
    local list, n = {}, 0
    if type(old.list) == "table" then
      local ids = {}
      for id in pairs(old.list) do if S.int(id, 1, 1e8) == id then ids[#ids + 1] = id end end
      table.sort(ids)
      for _, id in ipairs(ids) do
        local w = old.list[id]
        local name, count = type(w) == "table" and S.str(w.name, 100), type(w) == "table" and S.int(w.count, 1, 100000)
        if name and count and n < M.MAX_LIST then list[id] = { name = name, count = count }; n = n + 1 end
      end
    end
    return { list = list }
  end
  return {}
end

function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  EW:On("MAIL_INBOX_UPDATE", M, function()
    -- an update with no mailbox open (another addon checking the inbox, a late event) can read empty:
    -- an empty read only counts while the mailbox is open
    local frame = rawget(_G, "MailFrame")
    local shown = EW:ServiceOpen("mail") or (type(frame) == "table" and call(frame.IsShown, frame) == true)
    local n = num(call(api(nil, "GetInboxNumItems"))) or 0
    if shown or n > 0 then M.Scan() end
  end)
  EW:On("PLAYER_ENTERING_WORLD", M, function(_, _, initial, reloading)
    -- the note is for logging in, not for every /reload or loading screen
    if session.loginSeen or initial ~= true or reloading == true then return end
    session.loginSeen = true
    EW:After("mail:note", M.NOTE_DELAY, function() M.LoginNote() end)
  end)
  EW:On("MERCHANT_SHOW", M, function() session.noted = nil; EW:After("mail:merchant", 0.3, M.OnMerchant) end)
  EW:On("MERCHANT_UPDATE", M, function() if not session.noted then EW:After("mail:merchant", 0.3, M.OnMerchant) end end)
  EW:On("MERCHANT_CLOSED", M, function() session.noted = nil; EW:Cancel("mail:merchant") end)
  EW:On("BAG_UPDATE_DELAYED", M, function() EW:Changed("mail") end)
end

-- Summary, window, slash ---------------------------------------------------------------------------------------------------
function M:Summary()
  local soon = M.Soon()
  if #soon == 0 then return nil end
  local e = soon[1]
  local line = string.format("Mail: %s expiring in %s on %s", M.What(e.s), M.Span(e.s.first - Wall()), e.key == EW.key and "this character" or display(e.key))
  if #soon > 1 then line = line .. string.format(" (and %s)", EW.Plural(#soon - 1, "more character")) end
  return line .. "."
end

function M.MailboxLines(now)
  now = now or Wall()
  local list = {}
  for k, c in pairs(EW:Chars()) do
    local mc = c.m and c.m.mail
    if mc and mc.checked then list[#list + 1] = { key = k, s = M.MailSummary(mc, now), mc = mc } end
  end
  table.sort(list, function(a, b)
    if (a.s.first ~= nil) ~= (b.s.first ~= nil) then return a.s.first ~= nil end
    if a.s.first and b.s.first and a.s.first ~= b.s.first then return a.s.first < b.s.first end
    return a.key < b.key
  end)
  local out = {}
  for _, e in ipairs(list) do
    local s = e.s
    local line
    if s.count == 0 then line = "empty"
    elseif s.valuable == 0 then line = EW.Plural(s.count, "letter") .. ", nothing attached"
    else line = string.format("%s, %s, first expires in %s", EW.Plural(s.count, "letter"), M.What(s), M.Span(s.first - now)) end
    if s.gone > 0 then line = line .. string.format(" (%d expired since)", s.gone) end
    if (e.mc.more or 0) > 0 then line = line .. string.format("; %d more waiting on the server", e.mc.more) end
    local d = math.floor((now - e.mc.checked) / 86400)
    out[#out + 1] = string.format("%s: %s  (checked %s)", display(e.key), line, d <= 0 and "today" or (d .. "d ago"))
  end
  return out
end

function M.ListLines()
  local ids = {}
  for id in pairs(M.p.list) do ids[#ids + 1] = id end
  table.sort(ids, function(a, b) return M.p.list[a].name < M.p.list[b].name end)
  local out = {}
  for _, id in ipairs(ids) do
    local w = M.p.list[id]
    local have = M.Have(id)
    out[#out + 1] = { id = id, text = string.format("%s: %s of %d%s", w.name, have and tostring(have) or "?", w.count,
      (have and have < w.count) and "  (short " .. (w.count - have) .. ")" or "") }
  end
  return out
end

function M:Render(v)
  v:Line("Mailboxes")
  local lines = M.MailboxLines()
  if #lines == 0 then v:Muted("No mailbox seen yet: open one on each character.") end
  for _, l in ipairs(lines) do v:Line("   " .. l) end
  v:Blank()
  v:Line("Restock list (checked at vendors; nothing is bought for you)")
  local items = M.ListLines()
  if #items == 0 then v:Muted("Empty. /ew mail add <item> <count>, for example /ew mail add Rough Arrow 400.") end
  for _, it in ipairs(items) do
    v:Line("   " .. it.text, { { "Remove", function() M.p.list[it.id] = nil end } })
  end
end

M.HELP = {
  "/ew mail - every character's mailbox and your restock list",
  "/ew mail add <item> <count> - keep that many (link, name, or an item the open vendor sells)   /ew mail remove <item>",
}

function M:Slash(input)
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, rest = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" or cmd == "list" then
    local lines = M.MailboxLines()
    if #lines == 0 then EW:Say("no mailbox seen yet: open one on each character.") end
    for _, l in ipairs(lines) do EW:Say(l) end
    for _, it in ipairs(M.ListLines()) do EW:Say("   " .. it.text) end
  elseif cmd == "add" then
    local item, count = rest:match("^(.-)%s+(%d+)$")
    count = tonumber(count)
    if not item or item == "" or not count or count < 1 or count > 100000 then EW:Say("usage: /ew mail add <item> <count>"); return end
    local id, name = M.Lookup(item)
    if not id then EW:Say("unknown item \"" .. item .. "\". Shift-click it, or open a vendor that sells it."); return end
    if not M.p.list[id] and listCount() >= M.MAX_LIST then EW:Say("the list is full (" .. M.MAX_LIST .. " items)."); return end
    M.p.list[id] = { name = EW.Cut(name, 100), count = count }
    EW:Say(string.format("keep %d %s.", count, name))
    EW:Changed("mail")
  elseif cmd == "remove" then
    if rest == "" then EW:Say("usage: /ew mail remove <item>"); return end
    local id, name, several = M.Find(rest)
    if several then EW:Say("which one? " .. table.concat(several, ", ")); return end
    if not id then EW:Say("not on your list: " .. rest); return end
    M.p.list[id] = nil
    EW:Say("removed " .. name .. ".")
    EW:Changed("mail")
  else for _, l in ipairs(M.HELP) do EW:Say(l) end end
end
