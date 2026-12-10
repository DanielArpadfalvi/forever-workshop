-- Mailroom: empty the mailbox in one click and get a receipt.
-- Takes gold and items one at a time, waits for the server between steps, retries
-- after "Internal mail error" instead of stopping, never touches COD or GM mail,
-- and tells you what came in: auction sales, expired auctions, gold from players.

local MR = {}
_G.Mailroom = MR
MR.VERSION = "0.1.4"
local DEFAULTS = { receipts = {} }
local STEP = 0.35       -- seconds between mailbox actions
local MAX_RETRY = 3
local MAX_TRIES = 8     -- the same take tried this often without success: leave it in the mail (unique item, gold cap...)
MR.MAX_TRIES = MAX_TRIES
local db

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc9a66bMailroom:|r " .. msg) end
-- /mr off pauses Mailroom on this character: no Collect all button, Blizzard's own Open All stays.
local function paused() return MailroomCharDB and MailroomCharDB.paused and true or false end
MR.IsPaused = paused

function MR.Money(c)
  c = math.floor(c or 0)
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return ("%dg %ds %dc"):format(g, s, k) end
  if s > 0 then return ("%ds %dc"):format(s, k) end
  return k .. "c"
end

-- Subject -> kind, using the client's own strings so it works in every language.
local function prefix(fmt) return fmt and fmt:match("^(.-)%%s") end
function MR.Kind(subject)
  subject = subject or ""
  local list = {
    { "sold", AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s" },
    { "expired", AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s" },
    { "won", AUCTION_WON_MAIL_SUBJECT or "Auction won: %s" },
    { "outbid", AUCTION_OUTBID_MAIL_SUBJECT or "Outbid on %s" },
    { "cancelled", AUCTION_REMOVED_MAIL_SUBJECT or "Auction cancelled: %s" },
  }
  for _, k in ipairs(list) do
    local p = prefix(k[2])
    if p and p ~= "" and subject:sub(1, #p) == p then return k[1], subject:sub(#p + 1) end
  end
  return "player"
end

-- Run state ----------------------------------------------------------------------------------
local run          -- { index, retries, receipt, pending, pendingItem }
local mailOpen = false

local function newReceipt()
  return { at = time(), gold = 0, items = 0, sold = 0, soldGold = 0, expired = 0, won = 0, outbid = 0,
    cancelled = 0, fromPlayers = {}, skipped = 0, soldNames = {} }
end

function MR.Finish(reason)
  if not run then return end
  if run.pending then MR.CheckPaid() end
  if run.pendingItem then MR.CheckItem() end
  local r = run.receipt
  r.skipped = MR.CountSkipped()
  run = nil
  if MR.button then MR.button:SetText("Collect all") end
  db.receipts[#db.receipts + 1] = r
  while #db.receipts > 20 do table.remove(db.receipts, 1) end
  for _, line in ipairs(MR.ReceiptLines(r)) do say(line) end
  if reason then say(reason) end
  -- the client loads at most 50 mails; the rest wait on the server
  local shown, total = GetInboxNumItems()
  if not reason and type(total) == "number" and type(shown) == "number" and total > shown then
    local more = total - shown
    say(("%d more mail%s waiting on the server. Close and reopen the mailbox, then click again."):format(more, more == 1 and " is" or "s are"))
  end
end

-- Mail left alone on purpose: cash on delivery and mail from Blizzard.
function MR.CountSkipped()
  local n = 0
  for i = 1, GetInboxNumItems() do
    local _, _, sender, subject, _, cod, _, _, _, _, _, _, isGM = GetInboxHeaderInfo(i)
    if (sender or subject) and ((cod and cod > 0) or isGM) then n = n + 1 end
  end
  return n
end

function MR.ReceiptLines(r)
  local out = { ("Collected %s and %d item%s."):format(MR.Money(r.gold), r.items, r.items == 1 and "" or "s") }
  if r.sold > 0 then out[#out + 1] = ("Auctions sold: %d for %s%s"):format(r.sold, MR.Money(r.soldGold),
    #r.soldNames > 0 and (" (" .. table.concat(r.soldNames, ", ", 1, math.min(5, #r.soldNames)) .. (#r.soldNames > 5 and ", ..." or "") .. ")") or "") end
  if r.expired > 0 then out[#out + 1] = ("Auctions expired: %d (items back in your bags)"):format(r.expired) end
  if r.won > 0 then out[#out + 1] = ("Auctions won: %d"):format(r.won) end
  if r.outbid > 0 then out[#out + 1] = ("Outbid refunds: %d"):format(r.outbid) end
  if r.cancelled > 0 then out[#out + 1] = ("Cancelled auctions: %d"):format(r.cancelled) end
  local senders = {}
  for name, c in pairs(r.fromPlayers) do senders[#senders + 1] = name .. " " .. MR.Money(c) end
  table.sort(senders)
  if #senders > 0 then out[#out + 1] = "Gold from players: " .. table.concat(senders, ", ") end
  if r.skipped > 0 then out[#out + 1] = ("Left alone: %d (cash on delivery or from Blizzard)"):format(r.skipped) end
  if (r.stuck or 0) > 0 then out[#out + 1] = ("Left in the mail: %d the game would not hand over"):format(r.stuck) end
  return out
end

local function freeSlots()
  if not (C_Container and C_Container.GetContainerNumFreeSlots) and not GetContainerNumFreeSlots then return 99 end
  local f = C_Container and C_Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots
  local n = 0
  for bag = 0, 4 do n = n + (f(bag) or 0) end
  -- the reagent bag takes trade goods too; if an item does not fit there, ERR_INV_FULL still stops the run
  local reagent = Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag
  if reagent then n = n + (f(reagent) or 0) end
  return n
end
MR.FreeSlots = freeSlots

-- Counts every attempt at one take, whatever error the server gives (or none at all).
local function tries(k)
  run.tries[k] = (run.tries[k] or 0) + 1
  return run.tries[k]
end

-- One action per step: highest index first, so taking mail never shifts what is left.
function MR.Step(token)
  if not run or (token and token ~= run) then return end   -- a timer left over from a stopped run
  if run.index < 1 then MR.Finish(); return end
  if run.pending then MR.CheckPaid() end
  if run.pendingItem then MR.CheckItem() end
  local i = run.index
  local _, _, sender, subject, money, cod, _, hasItem, _, _, _, _, isGM = GetInboxHeaderInfo(i)
  if not subject and not sender then run.index = i - 1; return MR.Next() end
  -- Mail is taken from the last one down, so a mail keeps its number until it is gone:
  -- the number tells two mails with the same subject apart.
  local key = i .. "|" .. tostring(sender) .. "|" .. tostring(subject)
  if (cod and cod > 0) or isGM then   -- counted at the end (they move up when mail below them is taken)
    run.index = i - 1; return MR.Next()
  end
  local kind, what = MR.Kind(subject)
  -- what was given up on is remembered by sender and subject: the mail moves down when mail below it goes
  local ckey = tostring(sender) .. "|" .. tostring(subject)
  if money and money > 0 and not run.skip[ckey .. "|money"] then
    if tries(key .. "|money") > MAX_TRIES then
      run.skip[ckey .. "|money"] = true
      run.receipt.stuck = (run.receipt.stuck or 0) + 1
      say(("the gold in \"%s\" could not be taken (gold cap?), so it stays in the mail."):format(tostring(subject)))
      return MR.Next()
    end
    run.pending = { i = i, money = money, kind = kind, sender = sender, subject = subject, what = what }
    TakeInboxMoney(i)
    return MR.Next()
  end
  if hasItem then
    if freeSlots() < 1 then MR.Finish("your bags are full, so I stopped. Make room and click again."); return end
    for a = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
      local name = GetInboxItem(i, a)
      local akey = ckey .. "|" .. a .. "|" .. tostring(name)
      if name and not run.skip[akey] and tries(key .. "|" .. akey) > MAX_TRIES then
        run.skip[akey] = true
        run.receipt.stuck = (run.receipt.stuck or 0) + 1
        say(("%s could not be taken (unique, or you carry the most allowed), so it stays in the mail."):format(name))
      elseif name and not run.skip[akey] then
        local r = run.receipt
        run.pendingItem = { i = i, a = a, name = name }   -- counted once it has left the mail
        if not run.counted[key] then
          run.counted[key] = true
          if kind == "expired" then r.expired = r.expired + 1
          elseif kind == "won" then r.won = r.won + 1
          elseif kind == "cancelled" then r.cancelled = r.cancelled + 1 end
        end
        TakeInboxItem(i, a)
        return MR.Next()
      end
    end
  end
  run.index = i - 1
  return MR.Next()
end

-- Count gold only once the server has actually handed it over.
function MR.CheckPaid()
  local p = run.pending
  run.pending = nil
  local _, _, sender, subject, money = GetInboxHeaderInfo(p.i)
  if subject == p.subject and sender == p.sender and money and money > 0 then return end -- not taken yet
  local r = run.receipt
  r.gold = r.gold + p.money
  if p.kind == "sold" then r.sold = r.sold + 1; r.soldGold = r.soldGold + p.money; r.soldNames[#r.soldNames + 1] = p.what
  elseif p.kind == "outbid" then r.outbid = r.outbid + 1
  elseif p.kind == "player" and p.sender then r.fromPlayers[p.sender] = (r.fromPlayers[p.sender] or 0) + p.money end
end

function MR.CheckItem()
  local p = run.pendingItem
  run.pendingItem = nil
  if GetInboxItem(p.i, p.a) == p.name then
    local _, _, sender = GetInboxHeaderInfo(p.i)
    if sender ~= nil then return end -- still there: not taken yet, the next step tries again
  end
  run.receipt.items = run.receipt.items + 1
end

function MR.Next()
  local token = run
  C_Timer.After(STEP, function() MR.Step(token) end)
end

function MR.Start()
  if run then MR.Finish("stopped."); return end
  if not mailOpen then say("open a mailbox first."); return end
  local n = GetInboxNumItems()
  if n == 0 then say("the mailbox is empty."); return end
  run = { index = n, retries = 0, receipt = newReceipt(), counted = {}, tries = {}, skip = {} }
  if MR.button then MR.button:SetText("Stop") end
  MR.Step()
end

-- "Internal mail error" and friends: wait a little and try the same mail again.
function MR.OnError(msg)
  if not run then return end
  if type(msg) ~= "string" or (issecretvalue and issecretvalue(msg)) then return end
  if msg == ERR_INV_FULL or (msg and msg:lower():find("inventory is full")) then
    MR.Finish("your bags are full, so I stopped. Make room and click again."); return
  end
  if msg == ERR_MAIL_DATABASE_ERROR or (msg and msg:lower():find("mail")) then
    if run.errIndex ~= run.index then run.errIndex, run.retries = run.index, 0 end
    run.retries = run.retries + 1
    if run.retries > MAX_RETRY then
      run.retries = 0
      run.index = run.index - 1
      say("the server keeps refusing one mail, skipping it.")
    end
  end
end

function MR.Last()
  local r = db.receipts[#db.receipts]
  if not r then say("no receipt yet."); return end
  say("last receipt (" .. date("%Y-%m-%d %H:%M", r.at) .. "):")
  for _, line in ipairs(MR.ReceiptLines(r)) do say(line) end
end

local function makeButton()
  if paused() then return end
  if MR.button then
    -- shown again after /mr on
    if not MR.button:IsShown() then MR.button:Show(); if OpenAllMail and OpenAllMail.Hide then OpenAllMail:Hide() end end
    return
  end
  if not InboxFrame then return end
  local b = CreateFrame("Button", "MailroomButton", InboxFrame, "UIPanelButtonTemplate")
  b:SetSize(110, 22)
  b:SetPoint("TOPRIGHT", InboxFrame, "TOPRIGHT", -50, -30)
  b:SetText("Collect all")
  b:SetScript("OnClick", MR.Start)
  MR.button = b
  -- Blizzard's own Open All button can raise "Internal mail error"; ours replaces it.
  if OpenAllMail and OpenAllMail.Hide then OpenAllMail:Hide() end
end

-- Saved receipts come back as a fresh, checked list: a broken entry is dropped instead of breaking /mr.
local function count(v) return (type(v) == "number" and v == v and v >= 0 and v < 1e15) and math.floor(v) or 0 end
function MR.CleanReceipts(list)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, r in ipairs(list) do
    if type(r) == "table" and type(r.at) == "number" and r.at == r.at and r.at > 0 and r.at < 1e10 then
      local c = { at = r.at, fromPlayers = {}, soldNames = {} }
      for _, k in ipairs({ "gold", "items", "sold", "soldGold", "expired", "won", "outbid", "cancelled", "skipped", "stuck" }) do c[k] = count(r[k]) end
      if type(r.fromPlayers) == "table" then
        local n = 0
        for name, g in pairs(r.fromPlayers) do
          if n >= 50 then break end
          if type(name) == "string" and name ~= "" and #name <= 64 and count(g) > 0 then c.fromPlayers[name] = count(g); n = n + 1 end
        end
      end
      if type(r.soldNames) == "table" then
        for _, s in ipairs(r.soldNames) do
          if #c.soldNames >= 50 then break end
          if type(s) == "string" then c.soldNames[#c.soldNames + 1] = s:sub(1, 100) end
        end
      end
      out[#out + 1] = c
    end
  end
  while #out > 20 do table.remove(out, 1) end
  return out
end

-- /mailroom always; the short /mr only when no other addon or the game uses it.
function MR.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.MAILROOM then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "MAILROOM" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end
MR.CMD = "/mailroom"
local function claimSlash()
  SLASH_MAILROOM1 = "/mailroom"
  if MR.SlashFree("/mr") then SLASH_MAILROOM2 = "/mr"; MR.CMD = "/mr" else SLASH_MAILROOM2 = nil; MR.CMD = "/mailroom" end
end

local ev = CreateFrame("Frame")
MR.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("MAIL_SHOW")
ev:RegisterEvent("MAIL_CLOSED")
ev:RegisterEvent("UI_ERROR_MESSAGE")
ev:SetScript("OnEvent", function(_, event, a1, a2)
  if event == "ADDON_LOADED" then
    if a1 ~= "Mailroom" then return end
    if type(MailroomDB) ~= "table" then MailroomDB = {} end
    db = MailroomDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = type(v) == "table" and {} or v end end
    db.receipts = MR.CleanReceipts(db.receipts)
    if type(MailroomCharDB) ~= "table" then MailroomCharDB = {} end
    claimSlash()
  elseif event == "MAIL_SHOW" then
    mailOpen = true
    makeButton()
  elseif event == "MAIL_CLOSED" then
    mailOpen = false
    if run then MR.Finish("mailbox closed, stopped.") end
  elseif event == "UI_ERROR_MESSAGE" then
    MR.OnError(type(a2) == "string" and a2 or a1)
  end
end)

SLASH_MAILROOM1 = "/mailroom"
SlashCmdList.MAILROOM = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if cmd == "off" or cmd == "pause" then
    if run then MR.Finish("stopped.") end
    MailroomCharDB.paused = true
    if MR.button then
      MR.button:Hide()
      if OpenAllMail and OpenAllMail.Show then OpenAllMail:Show() end
    end
    say("paused on this character: no Collect all button. " .. MR.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    MailroomCharDB.paused = nil
    if mailOpen then makeButton() end
    say("on again.")
  elseif cmd == "" and paused() then say("paused \226\128\147 " .. MR.CMD .. " on to resume")
  elseif cmd == "go" then MR.Start()
  elseif cmd == "help" then
    say("v" .. MR.VERSION .. ": click Collect all at a mailbox. " .. MR.CMD .. " (last receipt) | go")
    say(MR.CMD .. " off | on: pause or resume Mailroom on this character")
  else MR.Last() end
end
