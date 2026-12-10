-- Coinward: keeps gold from strangers out of your bags until you decide.
-- WoW: Forever bans and economy holds hit players who *received* RMT gold, and anyone can mail you gold: "Open All"
-- takes it with the auction money, and a coins-only mail is deleted the moment the gold is taken, so the proof is gone.
-- * At the mailbox Coinward finds every mail with gold from someone who is not your character, friend, guild mate
--   or a name you trust. It covers "Open All" while such mail is there and lists it: Return, Trust or Take
--   (Return and Take need a second click).
-- * The open letter's coin button is covered the same way, and a trade where a stranger gives you gold for nothing
--   gets a cover on the Trade button above your limit.
-- * A record on your own computer: who sent what, when you returned it, gold you mailed, trades with gold, COD mails
--   sent today. One click turns it into plain text for an appeal or a ticket.
-- Out-of-combat mail and trade APIs only: nothing is sent or clicked for you, nothing protected is touched.
Coinward = {}
local C = Coinward
C.VERSION = "0.1.2"
C.MAX_LOG = 300
C.CONFIRM_WINDOW = 5      -- seconds a first click on Return / Take / Accept anyway stays armed
C.SEND_WAIT = 30          -- seconds a sent mail may wait for the server's "sent" answer
C.TRADE_WAIT = 5          -- seconds after the trade window closed in which "Trade complete" still counts
C.SEEN_DAYS = 31          -- mail lives 30 days; a remembered mail that is gone longer than this is forgotten
C.MAX_ROWS = 8            -- mails listed in the mailbox panel
C.OPEN_ALL_BUTTONS = { "OpenAllMail", "MailroomButton", "PostalOpenAllButton" }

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
local session = { combat = false, mail = false, flagged = {}, allow = {}, armed = nil, trade = nil, sending = nil,
  reviewClosed = false, announced = false }
C.session = session

local function now() return (time and time()) or 0 end
local function clockNow() return (GetTime and num(GetTime())) or 0 end
C.CMD = "/cw"
-- Messages say "/cw"; when another addon owns /cw, they say "/coinward" instead.
local function say(msg)
  if C.CMD ~= "/cw" then msg = msg:gsub("/cw", C.CMD) end
  if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffe0b060Coinward:|r " .. msg) end
end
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
local function render() if C.Render then pcall(C.Render) end end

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

local function stamp(t) return (date and t and date("%Y-%m-%d %H:%M", t)) or "" end
C.stamp = stamp

-- Names ------------------------------------------------------------------------------------------------------------------
-- Your realm as it appears in "Name-Realm" (no spaces).
function C.Realm()
  local r = str(call(GetNormalizedRealmName))
  if not r then r = str(call(GetRealmName)); r = r and r:gsub("%s", "") end
  return r or ""
end

-- "Bob" / "Bob-Doomhowl" / "Bob - Doomhowl" -> "Bob-Doomhowl" (the realm is yours when none is given).
function C.Full(name)
  name = str(name)
  if not name then return nil end
  name = name:gsub("%s", "")
  if name == "" then return nil end
  if not name:find("-", 1, true) then
    local r = C.Realm()
    if r ~= "" then name = name .. "-" .. r end
  end
  return name
end

function C.Key(name) local f = C.Full(name); return f and f:lower() end

-- "Bob-Doomhowl" -> "Bob" when the realm is yours, else unchanged.
function C.Short(name)
  local f = C.Full(name)
  if not f then return "?" end
  local n, r = f:match("^(.-)%-(.*)$")
  if n and r == C.Realm() then return n end
  return f
end

function C.Me()
  local n = str(call(UnitName, "player"))
  return n and C.Full(n)
end

-- Why a name is trusted: "you", "your character", "trusted", "friend", "Battle.net friend", "guild"; nil = stranger.
function C.FriendNames()
  local out = {}
  local F = C_FriendList
  if F and F.GetNumFriends and F.GetFriendInfoByIndex then
    local n = num(call(F.GetNumFriends)) or 0
    for i = 1, math.min(n, 200) do
      local info = call(F.GetFriendInfoByIndex, i)
      local k = type(info) == "table" and C.Key(info.name)
      if k then out[k] = true end
    end
  end
  return out
end

function C.BnetNames()
  local out = {}
  local B = C_BattleNet
  if not (B and B.GetFriendAccountInfo and BNGetNumFriends) then return out end
  local n = num((call(BNGetNumFriends))) or 0
  for i = 1, math.min(n, 300) do
    local acc = call(B.GetFriendAccountInfo, i)
    local g = type(acc) == "table" and type(acc.gameAccountInfo) == "table" and acc.gameAccountInfo
    if g then
      local cn, rn = str(g.characterName), str(g.realmName)
      if cn then
        local k = C.Key(rn and (cn .. "-" .. rn:gsub("%s", "")) or cn)
        if k then out[k] = true end
      end
    end
  end
  return out
end

function C.InGuild(name)
  local full = C.Full(name)
  if not full then return false end
  if not (IsInGuild and IsInGuild()) then return false end
  local G = C_GuildInfo
  if G and G.MemberExistsByName then
    local short = C.Short(full)
    if call(G.MemberExistsByName, short) == true or call(G.MemberExistsByName, full) == true then return true end
  end
  if GetNumGuildMembers and GetGuildRosterInfo then
    local n = num((call(GetNumGuildMembers))) or 0
    local want = full:lower()
    for i = 1, math.min(n, 1000) do
      local k = C.Key((call(GetGuildRosterInfo, i)))
      if k == want then return true end
    end
  end
  return false
end

function C.TrustReason(name)
  local k = C.Key(name)
  if not k then return nil end
  if k == (C.Me() or ""):lower() then return "you" end
  if db.chars[k] then return "your character" end
  if db.trusted[k] then return "trusted" end
  if db.opts.friends then
    if C.FriendNames()[k] then return "friend" end
    if C.BnetNames()[k] then return "Battle.net friend" end
  end
  if db.opts.guild and C.InGuild(name) then return "guild" end
  return nil
end

-- Mailbox ----------------------------------------------------------------------------------------------------------------
-- One mail: { i, sender, subject, money, cod, days, hasItem, returned, canReply, gm, invoice }.
function C.ReadMail(i)
  i = num(i)
  if not i or not GetInboxHeaderInfo then return nil end
  local _, _, sender, subject, money, cod, days, hasItem, _, wasReturned, _, canReply, isGM = call(GetInboxHeaderInfo, i)
  local m = { i = i, sender = str(sender), subject = str(subject) or "", money = num(money) or 0, cod = num(cod) or 0,
    days = num(days) or 0, hasItem = (num(hasItem) or 0) > 0 or hasItem == true, returned = wasReturned == true,
    canReply = canReply, gm = isGM == true }
  m.invoice = str((call(GetInboxInvoiceInfo, i)))
  m.secretMoney = isSecret(money)
  return m
end

-- "stranger" (flagged), "unknown" (sender not loaded: flagged too), or why it is fine.
function C.Classify(m)
  if not m then return "none" end
  if m.secretMoney then return "hidden" end
  if m.money <= 0 then return "none" end
  if m.cod > 0 then return "cod" end
  if m.gm then return "system" end
  if m.invoice then return "auction" end
  if m.canReply == false then return "system" end
  if m.returned then return "returned" end
  if not m.sender then return "unknown" end
  if m.sender:find(" ", 1, true) then return "system" end   -- "Auction House", "The Postmaster": player names have no spaces
  local why = C.TrustReason(m.sender)
  if why then return "trusted", why end
  return "stranger"
end

function C.Flags(kind) return kind == "stranger" or kind == "unknown" end

-- A mail's identity that survives other mails being taken: sender, gold, subject and expiry to the hour.
function C.MailKey(m)
  local expires = math.floor((now() + (m.days or 0) * 86400) / 3600)
  return (m.sender or "?") .. "|" .. (m.money or 0) .. "|" .. (m.subject or "") .. "|" .. expires
end
-- A remembered key may end in "#2", "#3": identical mails from one sender are remembered one by one.
local function keyBase(k) return ((k:gsub("#%d+$", "")):gsub("|%-?%d+$", "")) end
local function keyHour(k) return tonumber((k:gsub("#%d+$", "")):match("|(%-?%d+)$")) or 0 end
-- The same mail read an hour later can round to the next hour.
function C.SameMail(a, b)
  if not a or not b then return false end
  return keyBase(a) == keyBase(b) and math.abs(keyHour(a) - keyHour(b)) <= 1
end

-- claimed: remembered keys already matched to another mail in this scan (so two identical mails are two records).
function C.Seen(key, claimed)
  if me.seen[key] and not (claimed and claimed[key]) then return key, me.seen[key] end
  for k, t in pairs(me.seen) do if not (claimed and claimed[k]) and C.SameMail(k, key) then return k, t end end
  return nil
end

function C.ScanInbox()
  local list = {}
  local n = num((call(GetInboxNumItems))) or 0
  for i = 1, math.min(n, 100) do
    local m = C.ReadMail(i)
    local kind, why = C.Classify(m)
    if m and C.Flags(kind) then
      m.kind, m.why = kind, why
      m.key = C.MailKey(m)
      if not session.allow[keyBase(m.key)] then list[#list + 1] = m end
    end
  end
  return list
end

function C.LogAdd(e)
  e.t = e.t or now()
  table.insert(me.log, 1, e)
  while #me.log > C.MAX_LOG do table.remove(me.log) end
  return e
end

function C.OnInbox()
  if not me or not session.mail then return end
  local list = C.ScanInbox()
  local new, claimed = {}, {}
  for _, m in ipairs(list) do
    local k, firstSeen = C.Seen(m.key, claimed)
    if not k then
      k = m.key
      local n = 1
      while me.seen[k] do n = n + 1; k = m.key .. "#" .. n end
      me.seen[k] = now()
      C.LogAdd({ kind = "arrived", who = m.sender and C.Full(m.sender) or "?", money = m.money, subject = m.subject,
        item = m.hasItem or nil })
      new[#new + 1] = m
    else
      m.firstSeen = firstSeen
    end
    claimed[k] = true
  end
  for _, m in ipairs(list) do if not m.firstSeen then m.firstSeen = now() end end
  session.flagged = list
  if #new > 0 then session.reviewClosed = false end
  C.Announce(list, #new > 0)
  render()
end

-- One chat line when there is gold from strangers and the panel is not shown (combat, auto off).
function C.MailLine(list)
  local parts = {}
  for i, m in ipairs(list) do
    if i > 3 then parts[#parts + 1] = "+" .. (#list - 3) .. " more"; break end
    parts[#parts + 1] = C.Money(m.money) .. " from " .. (m.sender and C.Short(m.sender) or "an unknown sender")
  end
  return plural(#list, "mail") .. " with gold from people you don't know (" .. table.concat(parts, ", ") .. ")."
end

-- Once per mailbox visit, and again only when new stranger gold arrives (not when one is returned or taken).
function C.Announce(list, fresh)
  if #list == 0 or C.Paused() then return end
  if session.announced and not fresh then return end
  local willShow = db.opts.auto and not inCombat() and not session.reviewClosed
  if willShow and C.ShowReview and C.ShowReview() then
    session.announced = true
    if C.Sound then C.Sound() end
    return
  end
  if inCombat() then session.pendingAnnounce = true; return end
  session.announced = true
  local covered = db.opts.block and C.OpenAllTarget and C.OpenAllTarget() and " Open All is covered." or ""
  say(C.MailLine(list) .. covered .. " /cw mail to review.")
end

-- The mail at index i, if it is still the one we listed (indexes move when other mail is taken).
function C.Verify(m)
  if not m then return nil end
  local cur = C.ReadMail(m.i)
  -- the expiry (daysLeft) too: an identical mail sent at another time is not the one that was clicked
  if cur and cur.sender == m.sender and cur.money == m.money and cur.subject == m.subject
    and (not m.key or C.SameMail(C.MailKey(cur), m.key)) then return cur end
  return nil
end

local function busy() return C_Mail and C_Mail.IsCommandPending and call(C_Mail.IsCommandPending) == true end

-- Two clicks: the first arms (for CONFIRM_WINDOW seconds), the second acts. Returns true when it should act.
function C.Confirm(id)
  local a = session.armed
  local t = clockNow()
  if a and a.id == id and t - a.at <= C.CONFIRM_WINDOW then session.armed = nil; return true end
  session.armed = { id = id, at = t }
  render()
  return false
end
function C.Armed(id)
  local a = session.armed
  return a ~= nil and a.id == id and clockNow() - a.at <= C.CONFIRM_WINDOW
end
function C.Disarm() if session.armed then session.armed = nil; render() end end

local function mailAction(m, what)
  if C.Paused() then say("paused - /cw on to resume"); return false end
  if inCombat() then say("after combat."); return false end
  if not session.mail then say("open your mailbox first."); return false end
  if busy() then say("the mailbox is still busy with the last command: try again in a moment."); return false end
  if not C.Verify(m) then
    say("that mail moved in the list; Coinward read the mailbox again. Click once more.")
    session.armed = nil
    C.OnInbox()
    return false
  end
  return true
end

function C.ReturnMail(m)
  if not mailAction(m, "return") then return false end
  if not C.Confirm("return:" .. m.key) then return false end
  call(ReturnInboxItem, m.i)   -- the hook below records it
  return true
end

function C.TakeMail(m)
  if not mailAction(m, "take") then return false end
  if not C.Confirm("take:" .. m.key) then return false end
  session.allow[keyBase(m.key)] = true
  call(TakeInboxMoney, m.i)
  return true
end

function C.TrustSender(m)
  if not m or not m.sender then say("this mail's sender is not known yet; wait a moment and open the mailbox again."); return false end
  C.Trust(m.sender, "from the mailbox")
  C.OnInbox()
  return true
end

-- "Open All anyway": the covers step aside until the mailbox closes (or new stranger mail arrives).
function C.AllowOpenAll()
  if C.Paused() then return false end
  if not C.Confirm("openall") then return false end
  for _, m in ipairs(session.flagged) do session.allow[keyBase(m.key)] = true end
  C.LogAdd({ kind = "openall", money = C.FlaggedMoney(), n = #session.flagged })
  session.flagged = {}
  render()
  return true
end

function C.FlaggedMoney()
  local s = 0
  for _, m in ipairs(session.flagged) do s = s + (m.money or 0) end
  return s
end

-- The flagged mail open in the letter window, if any.
function C.OpenMailEntry()
  local inbox = _G.InboxFrame
  local id = inbox and num(inbox.openMailID)
  local of = _G.OpenMailFrame
  if not id or not (of and of.IsShown and of:IsShown()) then return nil end
  for _, m in ipairs(session.flagged) do if m.i == id then return m end end
  return nil
end

-- Hooks: what really happened to a mail, whichever button or addon did it --------------------------------------------
local function minutesSince(t) if not t then return nil end return math.max(0, math.floor((now() - t) / 60)) end

function C.OnMailTaken(index, how)
  if not me then return end
  local m = C.ReadMail(index)
  local kind = C.Classify(m)
  if not C.Flags(kind) then return end
  local key = C.MailKey(m)
  local _, seenAt = C.Seen(key)
  C.LogAdd({ kind = "taken", who = m.sender and C.Full(m.sender) or "?", money = m.money, subject = m.subject, how = how,
    after = minutesSince(seenAt) })
end

function C.OnMailReturned(index)
  if not me then return end
  local m = C.ReadMail(index)
  local kind = C.Classify(m)
  if not C.Flags(kind) then return end
  local key = C.MailKey(m)
  local k, seenAt = C.Seen(key)
  C.LogAdd({ kind = "returned", who = m.sender and C.Full(m.sender) or "?", money = m.money, subject = m.subject,
    after = minutesSince(seenAt) })
  if k then me.seen[k] = nil end
end

-- SendMail: noted now, recorded when the server says it was sent (MAIL_SEND_SUCCESS), dropped on MAIL_FAILED.
function C.OnSendMail(to)
  if not me then return end
  local money, cod = num(call(GetSendMailMoney)) or 0, num(call(GetSendMailCOD)) or 0
  if money <= 0 and cod <= 0 then session.sending = nil; return end
  session.sending = { to = C.Full(to) or "?", money = money, cod = cod, at = clockNow() }
end

function C.CodToday()
  local cut, n = now() - 86400, 0
  for i = #me.cod, 1, -1 do
    if me.cod[i] < cut then table.remove(me.cod, i) else n = n + 1 end
  end
  return n
end

function C.OnSendResult(okSent)
  local s = session.sending
  session.sending = nil
  if not okSent or not s or clockNow() - s.at > C.SEND_WAIT then return end
  local why = C.TrustReason(s.to)
  if s.cod > 0 then
    me.cod[#me.cod + 1] = now()
    C.LogAdd({ kind = "cod", who = s.to, money = s.cod, why = why })
    local n = C.CodToday()
    if db.opts.codWarn > 0 and n == db.opts.codWarn and not C.Paused() then
      local m = n .. " COD mails sent in 24 hours. Players report accounts flagged after 20 or more COD mails a day "
        .. "(not confirmed by Blizzard). /cw cod off hides this."
      if inCombat() then session.pendingSay = m else say(m) end
    end
  end
  if s.money > 0 then C.LogAdd({ kind = "sent", who = s.to, money = s.money, why = why }) end
  render()
end

-- Trade ------------------------------------------------------------------------------------------------------------------
local function tradeItems(getInfo)
  local out = {}
  if type(getInfo) ~= "function" then return out end
  for i = 1, 6 do   -- slot 7 is "will not be traded"
    local name, _, count = call(getInfo, i)
    name = str(name)
    if name then out[#out + 1] = name .. (((num(count) or 1) > 1) and (" x" .. num(count)) or "") end
  end
  return out
end

function C.ReadTrade()
  local name, realm = call(UnitName, "NPC")
  name, realm = str(name), str(realm)
  local who = name and C.Full(realm and (name .. "-" .. realm) or name) or nil
  return { who = who, got = num(call(GetTargetTradeMoney)) or 0, gave = num(call(GetPlayerTradeMoney)) or 0,
    gotItems = tradeItems(GetTradeTargetItemInfo), gaveItems = tradeItems(GetTradePlayerItemInfo) }
end

-- "gift": they give gold, you give nothing; "sale": they pay for something; "none": no gold comes to you.
function C.TradeKind(r)
  if not r or (r.got or 0) <= 0 then return "none" end
  if #(r.gaveItems or {}) == 0 and (r.gave or 0) <= 0 then return "gift" end
  return "sale"
end

-- Should the Trade button be covered for this trade?
function C.TradeCovered(tr)
  if not tr or tr.closed or C.Paused() or not db.opts.block then return false end
  local r = tr.read
  if not r or tr.why or C.TradeKind(r) ~= "gift" then return false end
  if r.got < db.opts.tradeMin then return false end
  if tr.okAmount and r.got <= tr.okAmount then return false end
  return true
end

function C.OnTradeShow()
  session.trade = { at = clockNow(), note = nil }
  C.OnTradeChanged()
end

function C.OnTradeChanged()
  local tr = session.trade
  if not tr or tr.closed then return end
  local r = C.ReadTrade()
  if not r.who and tr.read then r.who = tr.read.who end   -- a hidden name keeps the one already known
  local was = tr.read
  tr.read = r
  tr.why = r.who and C.TrustReason(r.who) or nil
  -- anything they change after you armed or approved needs a new look
  if was and (was.got ~= r.got or #was.gaveItems ~= #r.gaveItems or was.gave ~= r.gave) then
    if session.armed and session.armed.id == "trade" then session.armed = nil end
    if tr.okAmount and r.got > tr.okAmount then tr.okAmount = nil end
  end
  tr.covered = C.TradeCovered(tr)
  render()
end

function C.AcceptTradeAnyway()
  local tr = session.trade
  if not tr or not tr.read or tr.closed then return false end
  if not C.Confirm("trade") then return false end
  tr.okAmount = tr.read.got
  C.LogAdd({ kind = "approved", who = tr.read.who or "?", money = tr.read.got })
  tr.covered = C.TradeCovered(tr)
  render()
  return true
end

function C.SetTradeNote(text)
  local tr = session.trade
  if not tr then return end
  text = str(text)
  tr.note = text and text:sub(1, 120) or nil
end

function C.OnTradeClosed()
  local tr = session.trade
  if not tr then return end
  tr.closed, tr.closedAt, tr.covered = true, clockNow(), false
  if session.armed and session.armed.id == "trade" then session.armed = nil end
  render()
end

function C.OnTradeComplete()
  local tr = session.trade
  if not tr or not tr.read then return end
  if tr.closed and clockNow() - tr.closedAt > C.TRADE_WAIT then session.trade = nil; return end
  session.trade = nil
  local r = tr.read
  if r.got <= 0 and r.gave <= 0 then render(); return end
  C.LogAdd({ kind = "trade", who = r.who or "?", money = r.got, gave = r.gave, why = tr.why,
    gotItems = (#r.gotItems > 0) and r.gotItems or nil, gaveItems = (#r.gaveItems > 0) and r.gaveItems or nil,
    note = tr.note, tkind = C.TradeKind(r) })
  render()
end

-- Trust ------------------------------------------------------------------------------------------------------------------
function C.Trust(name, why)
  local k = C.Key(name)
  if not k then return false end
  db.trusted[k] = { t = now(), name = C.Full(name) }
  C.LogAdd({ kind = "trusted", who = C.Full(name), note = why })
  return true
end

function C.Untrust(name)
  local k = C.Key(name)
  if not k or not db.trusted[k] then return false end
  db.trusted[k] = nil
  C.LogAdd({ kind = "untrusted", who = C.Full(name) })
  return true
end

function C.TrustedList()
  local out = {}
  for k, v in pairs(db.trusted) do out[#out + 1] = (type(v) == "table" and v.name) or k end
  table.sort(out)
  return out
end

-- Chat: only from a button you press. -------------------------------------------------------------------------------------
-- kind "GROUP" picks instance chat, raid or party. Returns true when the message went out.
function C.Send(msg, kind, target)
  msg = str(msg)
  if not msg then return false end
  local CI = C_ChatInfo
  if CI and CI.InChatMessagingLockdown and call(CI.InChatMessagingLockdown) == true then
    say("chat is locked right now (an encounter or a match is running); nothing was sent.")
    return false
  end
  if kind == "GROUP" then
    local inst = LE_PARTY_CATEGORY_INSTANCE or 2   -- the instance-group category
    if IsInGroup and call(IsInGroup, inst) then kind = "INSTANCE_CHAT"
    elseif IsInRaid and call(IsInRaid) then kind = "RAID"
    elseif IsInGroup and call(IsInGroup) then kind = "PARTY"
    else say("you are not in a group."); return false end
  end
  local send = (CI and CI.SendChatMessage) or SendChatMessage
  if type(send) ~= "function" then return false end
  local ok = pcall(send, msg, kind, nil, target)
  if not ok then say("the message could not be sent.") end
  return ok
end

function C.TellSender(e)
  if not e or not e.who or e.who == "?" then say("no sender to tell."); return false end
  local msg = "Hi, I returned the " .. C.Money(e.money) .. " you mailed me. I don't accept gold I wasn't expecting."
  if e.kind ~= "returned" then msg = "Hi, you sent me " .. C.Money(e.money) .. ". What is it for? I don't accept gold I wasn't expecting." end
  return C.Send(msg, "WHISPER", C.Short(e.who))
end

-- Text -------------------------------------------------------------------------------------------------------------------
function C.EntryLine(e)
  local who = e.who and C.Short(e.who) or "?"
  local m = C.Money(e.money)
  local k = e.kind
  local s
  if k == "arrived" then s = "mail from " .. who .. ": " .. m .. (e.subject ~= "" and e.subject and (" (\"" .. e.subject .. "\")") or "") .. (e.item and ", with an item" or "")
  elseif k == "returned" then s = "returned " .. m .. " to " .. who .. (e.after and (" (" .. e.after .. " min after it was seen)") or "")
  elseif k == "taken" then s = "took " .. m .. " from " .. who .. (e.how == "openall" and " with Open All" or "") .. (e.after and (" (" .. e.after .. " min after it was seen)") or "")
  elseif k == "openall" then s = "Open All allowed with " .. plural(e.n or 0, "stranger mail") .. " (" .. m .. ")"
  elseif k == "sent" then s = "mailed " .. m .. " to " .. who .. (e.why and (" (" .. e.why .. ")") or "")
  elseif k == "cod" then s = "COD mail to " .. who .. " for " .. m
  elseif k == "trade" then
    local got = {}
    if (e.money or 0) > 0 then got[#got + 1] = m end
    for _, it in ipairs(e.gotItems or {}) do got[#got + 1] = it end
    local gave = {}
    if (e.gave or 0) > 0 then gave[#gave + 1] = C.Money(e.gave) end
    for _, it in ipairs(e.gaveItems or {}) do gave[#gave + 1] = it end
    s = "trade with " .. who .. (e.why and (" (" .. e.why .. ")") or " (not a friend, guild mate or your character)")
      .. ": got " .. (#got > 0 and table.concat(got, ", ") or "nothing") .. "; gave " .. (#gave > 0 and table.concat(gave, ", ") or "nothing")
  elseif k == "approved" then s = "trade cover lifted for " .. m .. " from " .. who
  elseif k == "trusted" then s = "trusted " .. who
  elseif k == "untrusted" then s = "stopped trusting " .. who
  else s = tostring(k) end
  if e.note then s = s .. " - note: " .. e.note end
  return s
end

function C.ReportText(days)
  days = math.max(1, math.min(365, num(days) or 30))
  local cut = now() - days * 86400
  local name = C.Me() or "?"
  local lines = { "Coinward record for " .. name .. " (WoW: Forever), " .. stamp(cut) .. " to " .. stamp(now()) .. " (my local time)", "" }
  local strangers, mine = {}, {}
  for i = #me.log, 1, -1 do
    local e = me.log[i]
    if e.t >= cut then
      local outgoing = e.kind == "sent" or e.kind == "cod"
      local fromStranger = e.kind == "arrived" or e.kind == "returned" or e.kind == "taken" or e.kind == "openall"
        or e.kind == "approved" or (e.kind == "trade" and not e.why)
      local line = "- " .. stamp(e.t) .. " " .. C.EntryLine(e)
      if fromStranger then strangers[#strangers + 1] = line
      elseif outgoing or e.kind == "trade" then mine[#mine + 1] = line end
    end
  end
  lines[#lines + 1] = "Gold from players who are not my characters, friends, guild mates or names I trust:"
  if #strangers == 0 then lines[#lines + 1] = "- none recorded" end
  for _, l in ipairs(strangers) do lines[#lines + 1] = l end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "Gold I mailed, COD mails and trades with people I know:"
  if #mine == 0 then lines[#lines + 1] = "- none recorded" end
  for _, l in ipairs(mine) do lines[#lines + 1] = l end
  lines[#lines + 1] = ""
  lines[#lines + 1] = "COD mails sent in the last 24 hours: " .. C.CodToday()
  lines[#lines + 1] = "Recorded by the Coinward addon on my own computer; nothing here was sent anywhere."
  return table.concat(lines, "\n")
end

function C.StatusLine()
  local ret, took, arrived = 0, 0, 0
  for _, e in ipairs(me.log) do
    if e.kind == "returned" then ret = ret + 1 elseif e.kind == "taken" then took = took + 1 elseif e.kind == "arrived" then arrived = arrived + 1 end
  end
  local parts = { C.Paused() and "paused" or "on" }
  parts[#parts + 1] = plural(arrived, "stranger gold mail") .. " seen, " .. ret .. " returned, " .. took .. " taken"
  parts[#parts + 1] = plural(#C.TrustedList(), "trusted name")
  parts[#parts + 1] = "COD today " .. C.CodToday()
  if not db.opts.block then parts[#parts + 1] = "covers off" end
  if not db.opts.auto then parts[#parts + 1] = "panel off" end
  if session.mail and #session.flagged > 0 then parts[#parts + 1] = plural(#session.flagged, "flagged mail") .. " in the mailbox" end
  return table.concat(parts, " - ")
end

-- A sample panel for /cw test: nothing is stored or touched.
function C.Sample()
  return { { i = 0, sender = "Goldseller-Elsewhere", subject = "gift", money = 150000, cod = 0, days = 29.9, kind = "stranger",
    key = "sample1|150000|gift|0", sample = true, firstSeen = now() },
    { i = 0, sender = nil, subject = "", money = 2500, cod = 0, days = 3, kind = "unknown", key = "sample2|2500||0", sample = true,
      firstSeen = now() } }
end

-- Changes and init ------------------------------------------------------------------------------------------------------
C.DEFAULTS = { auto = true, block = true, sound = true, guild = true, friends = true, tradeMin = 10000, codWarn = 15 }

function C.Init()
  CoinwardDB = type(CoinwardDB) == "table" and CoinwardDB or {}
  db = CoinwardDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(C.DEFAULTS) do if type(db.opts[k]) ~= type(v) then db.opts[k] = v end end
  for _, k in ipairs({ "tradeMin", "codWarn" }) do
    local v = num(db.opts[k])
    db.opts[k] = (v and v >= 0 and v < 1e12) and math.floor(v) or C.DEFAULTS[k]
  end
  db.trusted = type(db.trusted) == "table" and db.trusted or {}
  for k, v in pairs(db.trusted) do
    if type(k) ~= "string" or type(v) ~= "table" then db.trusted[k] = nil
    elseif type(v.name) ~= "string" then v.name = nil end
  end
  db.chars = type(db.chars) == "table" and db.chars or {}
  CoinwardCharDB = type(CoinwardCharDB) == "table" and CoinwardCharDB or {}
  me = CoinwardCharDB
  me.log = type(me.log) == "table" and me.log or {}
  for i = #me.log, 1, -1 do
    local e = me.log[i]
    if type(e) ~= "table" or type(e.t) ~= "number" or type(e.kind) ~= "string" then table.remove(me.log, i)
    else
      -- the record view joins these into text: a broken saved value must not break the window or the report
      for _, f in ipairs({ "who", "subject", "note", "why", "how", "tkind" }) do if e[f] ~= nil and type(e[f]) ~= "string" then e[f] = nil end end
      for _, f in ipairs({ "money", "gave", "after", "n" }) do if e[f] ~= nil and num(e[f]) == nil then e[f] = nil end end
      for _, f in ipairs({ "gotItems", "gaveItems" }) do
        if e[f] ~= nil then
          local ok_ = type(e[f]) == "table"
          if ok_ then for _, it in ipairs(e[f]) do if type(it) ~= "string" then ok_ = false end end end
          if not ok_ then e[f] = nil end
        end
      end
    end
  end
  while #me.log > C.MAX_LOG do table.remove(me.log) end
  me.seen = type(me.seen) == "table" and me.seen or {}
  local cut = now() - C.SEEN_DAYS * 86400
  for k, t in pairs(me.seen) do if type(k) ~= "string" or type(t) ~= "number" or t < cut then me.seen[k] = nil end end
  me.cod = type(me.cod) == "table" and me.cod or {}
  for i = #me.cod, 1, -1 do if type(me.cod[i]) ~= "number" then table.remove(me.cod, i) end end
  C.db, C.me = db, me
end

-- Your characters are always trusted (account-wide).
function C.RememberMe()
  local k = C.Key(C.Me())
  if k then db.chars[k] = { t = now() } end
end

function C.SetPaused(p)
  me.paused = p and true or nil
  session.armed = nil
  if p then
    if C.HideAll then C.HideAll() end
    say("paused on this character: nothing is covered and nothing shows by itself (gold you take from strangers is still noted). /cw on to resume.")
  else
    say("on: gold from strangers is guarded again.")
    if session.mail then C.OnInbox() end
  end
  render()
end

function C.OnCombat(on)
  session.combat = on
  if on then
    if C.HideForCombat then C.HideForCombat() end
  else
    if session.pendingSay then local m = session.pendingSay; session.pendingSay = nil; if not C.Paused() then say(m) end end
    if session.pendingAnnounce then session.pendingAnnounce = nil; if session.mail then C.Announce(session.flagged, true) end end
    render()
  end
end

function C.OnMailShow()
  session.mail, session.allow, session.reviewClosed, session.announced = true, {}, false, false
  session.armed = nil
  C.OnInbox()
  after(0.3, render)   -- other mail addons put their Open All buttons up on the same event
end

function C.OnMailClosed()
  session.mail, session.flagged, session.allow, session.armed = false, {}, {}, nil
  render()
end

-- Slash -----------------------------------------------------------------------------------------------------------------
C.HELP = {
  "/cw - the window: your gold record and trusted names   /cw mail - review stranger gold in the open mailbox",
  "/cw report [days] - plain text for an appeal or ticket (default 30 days)   /cw last [n] - newest records in chat",
  "/cw trust <name> | untrust <name> | trusted - names whose gold is never covered (your characters always are)",
  "/cw note <text> - add a note to the newest record (\"portal to Darnassus\")",
  "/cw trade <gold> - cover the Trade button when a stranger gives you this much or more for nothing (0 = any)",
  "/cw cod <n>|off - heads-up at n COD mails in 24 hours   /cw guild on|off   /cw friends on|off - trust them",
  "/cw block on|off - the covers (off: list and chat line only)   /cw auto on|off - the mailbox panel   /cw sound on|off",
  "/cw test - a sample panel   /cw status   /cw off | on - pause or resume on this character   /cw clear - delete this character's record",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function C.Slash(input)
  if not me then return end
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then C.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then C.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(C.HELP) do say(l) end
  elseif cmd == "" and C.Paused() then say("paused - /cw on to resume")
  elseif cmd == "" or cmd == "show" then
    if C.Toggle then C.Toggle() else say(C.StatusLine()) end
  elseif cmd == "status" then say(C.StatusLine())
  elseif cmd == "mail" then
    if C.Paused() then say("paused - /cw on to resume"); return end
    if not session.mail then say("open your mailbox first."); return end
    C.OnInbox()
    if #session.flagged == 0 then say("no gold from strangers in this mailbox."); return end
    session.reviewClosed = false
    if inCombat() or not (C.ShowReview and C.ShowReview()) then say(C.MailLine(session.flagged)) end
  elseif cmd == "report" or cmd == "ticket" then
    local text = C.ReportText(tonumber(arg) or 30)
    if not (C.ShowReport and C.ShowReport(text)) then for line in text:gmatch("[^\n]+") do say(line) end end
  elseif cmd == "last" then
    local n = math.max(1, math.min(20, tonumber(arg) or 5))
    if #me.log == 0 then say("nothing recorded yet."); return end
    for i = 1, math.min(n, #me.log) do say(i .. ". " .. stamp(me.log[i].t) .. " " .. C.EntryLine(me.log[i])) end
  elseif cmd == "trust" then
    if arg == "" then say("usage: /cw trust <name> (Name or Name-Realm)"); return end
    if C.Trust(arg, "by command") then say("trusted " .. C.Full(arg) .. ": gold from this name is not covered.") end
    if session.mail then C.OnInbox() end
    render()
  elseif cmd == "untrust" then
    if arg == "" then say("usage: /cw untrust <name>"); return end
    say(C.Untrust(arg) and ("stopped trusting " .. C.Full(arg) .. ".") or (C.Full(arg) or arg) .. " was not on your trusted list.")
    if session.mail then C.OnInbox() end
    render()
  elseif cmd == "trusted" then
    local l = C.TrustedList()
    say(#l == 0 and "no trusted names (your characters, friends and guild count anyway)." or ("trusted: " .. table.concat(l, ", ")))
  elseif cmd == "note" then
    local e = me.log[1]
    if not e then say("nothing recorded yet."); return end
    if arg == "" then say("usage: /cw note <text>"); return end
    e.note = arg:sub(1, 120)
    say("note added: " .. C.EntryLine(e))
    render()
  elseif cmd == "trade" then
    local g = tonumber(arg)
    if not g or g < 0 then say("usage: /cw trade <gold> - now " .. C.Money(db.opts.tradeMin)); return end
    db.opts.tradeMin = math.floor(g * 10000)
    say(db.opts.tradeMin == 0 and "the Trade button is covered for any gold a stranger gives you for nothing."
      or ("the Trade button is covered when a stranger gives you " .. C.Money(db.opts.tradeMin) .. " or more for nothing."))
    if session.trade then C.OnTradeChanged() end
  elseif cmd == "cod" then
    local n = tonumber(arg)
    if larg == "off" then n = 0 end
    if not n or n < 0 then say("usage: /cw cod <n>|off - now " .. (db.opts.codWarn > 0 and db.opts.codWarn or "off") .. "; sent today: " .. C.CodToday()); return end
    db.opts.codWarn = math.floor(n)
    say(db.opts.codWarn > 0 and ("heads-up at " .. db.opts.codWarn .. " COD mails in 24 hours.") or "COD heads-up off.")
  elseif cmd == "block" or cmd == "auto" or cmd == "sound" or cmd == "guild" or cmd == "friends" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if session.mail then C.OnInbox() end
    if session.trade then C.OnTradeChanged() end
    render()
  elseif cmd == "test" then
    if C.Paused() then say("paused - /cw on to resume"); return end
    if inCombat() then say("after combat."); return end
    if not (C.ShowReview and C.ShowReview(C.Sample())) then say("sample: " .. C.MailLine(C.Sample())) end
  elseif cmd == "clear" then
    local n = #me.log
    for i = n, 1, -1 do me.log[i] = nil end
    for k in pairs(me.seen) do me.seen[k] = nil end
    for i = #me.cod, 1, -1 do me.cod[i] = nil end
    say("deleted " .. plural(n, "record") .. " on this character.")
    render()
  else
    for _, l in ipairs(C.HELP) do say(l) end
  end
end

-- Event frame -----------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
C.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "MAIL_SHOW",
  "MAIL_CLOSED", "MAIL_INBOX_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED", "TRADE_SHOW", "TRADE_CLOSED",
  "TRADE_MONEY_CHANGED", "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "TRADE_ACCEPT_UPDATE",
  "UI_INFO_MESSAGE" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

-- Post-hooks on the mail functions: they run after the call, while the mail is still in the list.
function C.InstallHooks()
  if C.hooked or type(hooksecurefunc) ~= "function" then return end
  C.hooked = true
  local function hook(name, fn)
    if type(_G[name]) == "function" then pcall(hooksecurefunc, name, function(...) pcall(fn, ...) end) end
  end
  hook("TakeInboxMoney", function(i) C.OnMailTaken(i, (C_Mail and session.openingAll) and "openall" or nil) end)
  hook("AutoLootMailItem", function(i) C.OnMailTaken(i, "openall") end)
  hook("ReturnInboxItem", function(i) C.OnMailReturned(i) end)
  hook("SendMail", function(to) C.OnSendMail(to) end)
  if C_Mail and type(C_Mail.SetOpeningAll) == "function" then
    pcall(hooksecurefunc, C_Mail, "SetOpeningAll", function(v) session.openingAll = v and true or nil end)
  end
end

-- Is a slash command free (not used by the game or another addon)?
function C.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= C.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "COINWARD" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function C.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Coinward" then return end
    C.Init()
    -- /coinward always; the short /cw only when no other addon (or the game) uses it
    SLASH_COINWARD1 = "/coinward"
    if C.SlashFree("/cw") then SLASH_COINWARD2 = "/cw"; C.CMD = "/cw" else SLASH_COINWARD2 = nil; C.CMD = "/coinward" end
    SlashCmdList.COINWARD = C.Slash
    C.InstallHooks()
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    C.RememberMe()
  elseif event == "PLAYER_REGEN_DISABLED" then C.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then C.OnCombat(false)
  elseif event == "MAIL_SHOW" then C.OnMailShow()
  elseif event == "MAIL_CLOSED" then C.OnMailClosed()
  elseif event == "MAIL_INBOX_UPDATE" then if session.mail then C.OnInbox() end
  elseif event == "MAIL_SEND_SUCCESS" then C.OnSendResult(true)
  elseif event == "MAIL_FAILED" then C.OnSendResult(false)
  elseif event == "TRADE_SHOW" then C.OnTradeShow()
  elseif event == "TRADE_CLOSED" then C.OnTradeClosed()
  elseif event == "TRADE_MONEY_CHANGED" or event == "TRADE_PLAYER_ITEM_CHANGED" or event == "TRADE_TARGET_ITEM_CHANGED"
    or event == "TRADE_ACCEPT_UPDATE" then C.OnTradeChanged()
  elseif event == "UI_INFO_MESSAGE" then
    local a, b = ...
    local done = str(ERR_TRADE_COMPLETE) or "Trade complete."
    if (str(a) and a == done) or (str(b) and b == done) then C.OnTradeComplete() end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(C.OnEvent, ...)
  if not ok and C.debug then say("error: " .. tostring(err)) end
end)
