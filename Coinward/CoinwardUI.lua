-- Coinward windows: the mailbox panel (stranger gold: Return, Trust, Take), the covers over Open All, the letter's coin
-- button and the Trade button, the trade panel, the main window (your record) and a copy box for report text.
-- Every window has a close button and closes on Esc. Nothing opens by itself in combat.
local C = Coinward
local review, tradePanel, ui, copy
local shields = {}
local ROW_H = 14
local GREY, GOLD, WHITE, RED, TAN, GREEN, YELLOW = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060", "|cff40c040", "|cffffd060"

local function when(t) return (date and t and date("%m-%d %H:%M", t)) or "" end

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function movable(f)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
end

local function button(parent, text, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 20); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function window(name, w, h, strata)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  f:SetFrameStrata(strata or "DIALOG")
  movable(f); backdrop(f)
  f:Hide()
  tinsert(UISpecialFrames, name)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10); f.title:SetWidth(w - 40); f.title:SetJustifyH("LEFT")
  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); f.close:SetPoint("TOPRIGHT", 0, 0)
  return f
end

local function shown(f) return f ~= nil and f.IsShown ~= nil and f:IsShown() and true or false end

function C.Sound()
  if C.db and C.db.opts.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
end

-- Mailbox panel --------------------------------------------------------------------------------------------------------
local function ago(t)
  local n = C.num(t)
  if not n then return "" end
  local m = math.max(0, math.floor(((time and time() or n) - n) / 60))
  if m < 1 then return "just now" elseif m < 60 then return m .. " min ago" end
  local h = math.floor(m / 60)
  if h < 48 then return h .. " h ago" end
  return math.floor(h / 24) .. " days ago"
end

function C.RowText(m)
  local who = m.sender and C.Short(m.sender) or (RED .. "unknown sender|r")
  local sub = (m.subject ~= "" and m.subject) and (GREY .. " \"" .. m.subject:sub(1, 24) .. "\"|r") or ""
  return WHITE .. who .. "|r  " .. GOLD .. C.Money(m.money) .. "|r" .. sub .. "\n" .. GREY .. "first seen " .. ago(m.firstSeen)
    .. (m.hasItem and ", has an item" or "") .. "|r"
end

local function reviewRow(i)
  local r = review.rows[i]
  if r then return r end
  r = CreateFrame("Frame", nil, review)
  r:SetSize(356, 30)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(176); r.text:SetJustifyH("LEFT")
  r.ret = button(r, "Return", 60, function(self) C.RowAction(self:GetParent(), "return") end)
  r.ret:SetPoint("LEFT", r, "LEFT", 180, 0)
  r.trust = button(r, "Trust", 52, function(self) C.RowAction(self:GetParent(), "trust") end)
  r.trust:SetPoint("LEFT", r.ret, "RIGHT", 2, 0)
  r.take = button(r, "Take", 56, function(self) C.RowAction(self:GetParent(), "take") end)
  r.take:SetPoint("LEFT", r.trust, "RIGHT", 2, 0)
  review.rows[i] = r
  return r
end

function C.RowAction(row, what)
  local m = row and row.mail
  if not m then return end
  if m.sample then
    if what == "trust" then C.say("sample: Trust adds the sender to your trusted names.")
    elseif C.Confirm(what .. ":" .. m.key) then C.say("sample: the second click would " .. what .. " this mail.") end
    C.UpdateReview()
    return
  end
  if what == "return" then C.ReturnMail(m)
  elseif what == "take" then C.TakeMail(m)
  elseif what == "trust" then C.TrustSender(m) end
  C.UpdateReview()
end

function C.BuildReview()
  if review then return review end
  review = window("CoinwardReview", 376, 200)
  review.rows = {}
  review.text = review:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  review.text:SetPoint("BOTTOMLEFT", 12, 36); review.text:SetWidth(352); review.text:SetJustifyH("LEFT")
  review.openAll = button(review, "Open All anyway", 130, function()
    if review.sample then
      if C.Confirm("openall-sample") then C.say("sample: the second click lifts the cover over Open All.") end
      C.UpdateReview()
      return
    end
    C.AllowOpenAll(); C.UpdateReview()
  end)
  review.openAll:SetPoint("BOTTOMLEFT", 10, 10)
  review.report = button(review, "Record", 70, function() C.Show() end)
  review.report:SetPoint("LEFT", review.openAll, "RIGHT", 4, 0)
  review:SetScript("OnHide", function()
    if not C.quietHide then C.session.reviewClosed = true end
    review.sample = nil
    C.Disarm()
  end)
  return review
end

local function hideQuietly(f) if f and f:IsShown() then C.quietHide = true; f:Hide(); C.quietHide = nil end end

function C.ReviewList() return review and review.sample or C.session.flagged end

function C.UpdateReview()
  if not shown(review) then return end
  local list = C.ReviewList()
  if #list == 0 then hideQuietly(review); return end
  review.title:SetText("Coinward: " .. GOLD .. C.plural(#list, "mail") .. " with gold from strangers|r" .. (review.sample and (GREY .. " (sample)|r") or ""))
  local y = -34
  for i = 1, math.min(#list, C.MAX_ROWS) do
    local m = list[i]
    local r = reviewRow(i)
    r.mail = m
    r:ClearAllPoints(); r:SetPoint("TOPLEFT", 10, y); y = y - 32
    r.text:SetText(C.RowText(m))
    r.ret:SetText(C.Armed("return:" .. m.key) and "Sure?" or "Return")
    r.take:SetText(C.Armed("take:" .. m.key) and "Sure?" or "Take")
    if m.sender then r.trust:Enable() else r.trust:Disable() end
    r:Show()
  end
  for j = math.min(#list, C.MAX_ROWS) + 1, #review.rows do review.rows[j]:Hide(); review.rows[j].mail = nil end
  local more = #list > C.MAX_ROWS and (GREY .. "+" .. (#list - C.MAX_ROWS) .. " more after these are handled.|r\n") or ""
  local cover = C.db.opts.block and "Open All is covered while these are here." or ("Covers are off (" .. C.CMD .. " block on).")
  review.text:SetText(more .. GREY .. "Gold sent by someone who is not your character, friend or guild mate. If it came from a gold "
    .. "seller, taking it can put your account at risk. Return sends it back (two clicks). " .. cover .. "|r")
  local armed = C.Armed(review.sample and "openall-sample" or "openall")
  review.openAll:SetText(armed and "Click again" or "Open All anyway")
  review:SetHeight(-y + 96)
end

-- list: a sample list for /cw test; nil = the stranger mail in the open mailbox.
function C.ShowReview(list)
  if C.Paused() or C.InCombat() then return false end
  if not list and #C.session.flagged == 0 then return false end
  C.BuildReview()
  review.sample = list
  review:ClearAllPoints()
  local mf = _G.MailFrame
  if not list and shown(mf) then review:SetPoint("TOPLEFT", mf, "TOPRIGHT", 4, -20)
  else review:SetPoint("TOP", UIParent, "TOP", 0, -140) end
  review:Show()
  review.sample = list   -- OnShow scripts must not clear it
  C.UpdateReview()
  return true
end

-- Covers -------------------------------------------------------------------------------------------------------------------
local function shield(key, label, tip, onClick)
  local s = shields[key]
  if s then return s end
  s = CreateFrame("Button", "CoinwardShield" .. key, UIParent)
  s:SetFrameStrata("DIALOG")
  s:EnableMouse(true)
  local bg = s:CreateTexture(nil, "OVERLAY")
  bg:SetAllPoints(s)
  if bg.SetColorTexture then bg:SetColorTexture(0.35, 0.22, 0.02, 0.9) end
  s.label = s:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  s.label:SetPoint("CENTER", 0, 0)
  s.label:SetText(label)
  s:SetScript("OnClick", onClick)
  s:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Coinward")
      GameTooltip:AddLine(tip, 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  s:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  s:Hide()
  shields[key] = s
  return s
end

local function place(s, target)
  if s.target ~= target then
    s:ClearAllPoints(); s:SetAllPoints(target)
    if target.GetParent and target:GetParent() then s:SetParent(target:GetParent()) end
    s:SetFrameStrata("DIALOG")
    if s.SetFrameLevel and target.GetFrameLevel then s:SetFrameLevel((tonumber(target:GetFrameLevel()) or 1) + 10) end
    s.target = target
  end
end

-- show: wanted now; a cover only appears out of combat, and one already up stays (it explains itself on mouse-over).
local function setShield(s, target, show)
  if show and target and shown(target) then
    if not s:IsShown() and C.InCombat() then return end
    place(s, target)
    s:Show()
  else
    s:Hide()
  end
end

-- The Open All button that is on screen (Blizzard's, or the one a mail addon put up instead).
function C.OpenAllTarget()
  for _, n in ipairs(C.OPEN_ALL_BUTTONS) do
    local b = _G[n]
    if type(b) == "table" and shown(b) then return b, n end
  end
  return nil
end

function C.UpdateShields()
  local s = C.session
  local on = not C.Paused() and C.db and C.db.opts.block
  -- Open All
  local wantAll = on and s.mail and #s.flagged > 0
  for _, n in ipairs(C.OPEN_ALL_BUTTONS) do
    local b = _G[n]
    if type(b) == "table" then
      local sh = shield("All" .. n, "Coinward: stranger gold", "There is gold from someone you don't know in this mailbox. Click to review it: "
        .. "Return, Trust or Take. \"Open All anyway\" lifts this cover.", function()
          if not C.ShowReview() then C.say(C.MailLine(C.session.flagged)) end
          C.Sound()
        end)
      setShield(sh, b, wantAll)
    elseif shields["All" .. n] then shields["All" .. n]:Hide() end
  end
  -- the open letter's coins
  local entry = on and s.mail and C.OpenMailEntry()
  local coin = _G.OpenMailMoneyButton
  if type(coin) == "table" or shields.Coin then
    local sh = shield("Coin", "!", "Gold from someone you don't know. Click twice to take it, or use Return.", function()
      local m = C.OpenMailEntry()
      if m then C.TakeMail(m) end
      C.UpdateShields()
    end)
    setShield(sh, coin, entry ~= nil and entry ~= false)
    if sh:IsShown() then sh.label:SetText(entry and C.Armed("take:" .. entry.key) and "Sure?" or "!") end
  end
  -- the Trade button
  local tradeBtn = _G.TradeFrameTradeButton
  if type(tradeBtn) == "table" or shields.Trade then
    local tr = s.trade
    local sh = shield("Trade", "Coinward: check", "A stranger gives you gold for nothing. Look at the panel beside the trade window.", function()
      C.ShowTradePanel()
    end)
    setShield(sh, tradeBtn, tr ~= nil and tr.covered == true)
  end
end

-- Trade panel ----------------------------------------------------------------------------------------------------------------
function C.TradeText(tr)
  local r = tr.read
  local who = r.who and C.Short(r.who) or "Someone"
  local out = { WHITE .. who .. "|r " .. GREY .. "(not your character, friend or guild mate)|r gives you " .. GOLD .. C.Money(r.got) .. "|r"
    .. ((#r.gotItems > 0) and (" and " .. table.concat(r.gotItems, ", ")) or "") .. " and you give nothing.", "" }
  out[#out + 1] = GREY .. "Gold handed out by strangers is how gold sellers deliver (and how ban baiting works). A tip for "
    .. "a portal, summon or enchant is fine: write what it is for, it goes in your record.|r"
  if tr.okAmount then out[#out + 1] = YELLOW .. "Cover lifted for up to " .. C.Money(tr.okAmount) .. ". More gold covers it again.|r" end
  return table.concat(out, "\n")
end

function C.BuildTradePanel()
  if tradePanel then return tradePanel end
  tradePanel = window("CoinwardTrade", 300, 190)
  tradePanel.text = tradePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tradePanel.text:SetPoint("TOPLEFT", 12, -32); tradePanel.text:SetWidth(276); tradePanel.text:SetJustifyH("LEFT"); tradePanel.text:SetJustifyV("TOP")
  tradePanel.note = CreateFrame("EditBox", "CoinwardTradeNote", tradePanel, "InputBoxTemplate")
  tradePanel.note:SetSize(200, 20); tradePanel.note:SetPoint("BOTTOMLEFT", 18, 38)
  tradePanel.note:SetAutoFocus(false); tradePanel.note:SetMaxLetters(120)
  tradePanel.note:SetScript("OnTextChanged", function(self) C.SetTradeNote(self:GetText()) end)
  tradePanel.note:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  tradePanel.noteLabel = tradePanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tradePanel.noteLabel:SetPoint("BOTTOMLEFT", tradePanel.note, "TOPLEFT", -4, 2); tradePanel.noteLabel:SetText(GREY .. "What is it for?|r")
  tradePanel.anyway = button(tradePanel, "Accept anyway", 130, function() C.AcceptTradeAnyway(); C.UpdateTradePanel() end)
  tradePanel.anyway:SetPoint("BOTTOMLEFT", 10, 10)
  return tradePanel
end

function C.UpdateTradePanel()
  if not shown(tradePanel) then return end
  local tr = C.session.trade
  if not tr or tr.closed or not tr.read or C.Paused() then hideQuietly(tradePanel); return end
  tradePanel.title:SetText("Coinward: " .. YELLOW .. "gold from a stranger|r")
  tradePanel.text:SetText(C.TradeText(tr))
  if tr.okAmount and not tr.covered then tradePanel.anyway:SetText("Cover lifted"); tradePanel.anyway:Disable()
  elseif C.Armed("trade") then tradePanel.anyway:SetText("Click again"); tradePanel.anyway:Enable()
  else tradePanel.anyway:SetText("Accept anyway"); tradePanel.anyway:Enable() end
  local h = (tradePanel.text.GetStringHeight and tonumber(tradePanel.text:GetStringHeight())) or 100
  tradePanel:SetHeight(math.max(170, h + 110))
end

function C.ShowTradePanel()
  local tr = C.session.trade
  if not tr or not tr.read or tr.closed or C.Paused() or C.InCombat() then return false end
  C.BuildTradePanel()
  tradePanel:ClearAllPoints()
  local tf = _G.TradeFrame
  if shown(tf) then tradePanel:SetPoint("TOPLEFT", tf, "TOPRIGHT", 4, -20) else tradePanel:SetPoint("TOP", UIParent, "TOP", 0, -140) end
  if tradePanel.trade ~= tr then tradePanel.trade = tr; tradePanel.note:SetText(tr.note or "") end
  tradePanel:Show()
  C.UpdateTradePanel()
  return true
end

-- A newly covered trade shows the panel once (or one chat line with /cw auto off).
function C.UpdateTrade()
  local tr = C.session.trade
  if not tr or tr.closed or C.Paused() then hideQuietly(tradePanel); return end
  if tr.covered and not tr.told and not C.InCombat() then
    tr.told = true
    if C.db.opts.auto and C.ShowTradePanel() then C.Sound()
    else C.say((tr.read.who and C.Short(tr.read.who) or "Someone") .. " gives you " .. C.Money(tr.read.got) .. " for nothing; the Trade button is covered. Click it to check.") end
  end
  C.UpdateTradePanel()
end

-- Main window ---------------------------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(236, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(232); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) if self.idx then ui.selected = self.idx; C.Refresh() end end)
  ui.rows[i] = r
  return r
end

local MARK = { arrived = RED .. "! |r", taken = RED .. "$ |r", returned = GREEN .. "< |r", trade = TAN .. "= |r",
  sent = GREY .. "> |r", cod = GREY .. "> |r" }

function C.EntryView(e)
  local out = { GOLD .. when(e.t) .. "|r", "", C.EntryLine(e), "" }
  local k = e.kind
  if k == "arrived" then out[#out + 1] = GREY .. "Coinward saw this mail in your mailbox. Return it or trust the sender at the mailbox.|r"
  elseif k == "taken" then out[#out + 1] = YELLOW .. "You took this gold. If you don't know the sender, keep this record: it shows when and how.|r"
  elseif k == "returned" then out[#out + 1] = GREEN .. "Sent back to the sender.|r"
  elseif k == "trade" and not e.why then out[#out + 1] = GREY .. "A trade with someone you don't know. A note (" .. C.CMD .. " note) says what it was for.|r" end
  return table.concat(out, "\n")
end

function C.Refresh()
  if not shown(ui) then return end
  local log = C.me.log
  if ui.selected and not log[ui.selected] then ui.selected = nil end
  if not ui.selected and #log > 0 then ui.selected = 1 end
  local y = 0
  for i, e in ipairs(log) do
    local row = getRow(i)
    row.idx = i
    row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    local label = (MARK[e.kind] or "  ") .. GREY .. when(e.t) .. "|r " .. C.EntryLine(e):sub(1, 40)
    row.text:SetText((i == ui.selected and (GOLD .. "> |r") or "") .. label)
    row:Show()
  end
  for j = #log + 1, #ui.rows do ui.rows[j]:Hide(); ui.rows[j].idx = nil end
  ui.list:SetHeight(math.max(1, y))
  ui.header:SetText(C.StatusLine())
  local e = ui.selected and log[ui.selected]
  local trusted = C.TrustedList()
  local foot = "\n\n" .. TAN .. "Trusted names|r " .. GREY .. "(besides your characters" .. (C.db.opts.friends and ", friends" or "")
    .. (C.db.opts.guild and ", guild" or "") .. "):|r " .. (#trusted > 0 and table.concat(trusted, ", ") or GREY .. "none|r")
  ui.detail:SetText((e and C.EntryView(e) or (GREY .. "Nothing recorded yet. Coinward notes gold from strangers, what you did with it, gold you mailed and trades with gold.|r")) .. foot)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and tonumber(ui.detail:GetStringHeight()) or 300) + 10))
  ui.current = e
  local hasWho = e and e.who and e.who ~= "?"
  if hasWho and not C.TrustReason(e.who) then ui.trust:Enable() else ui.trust:Disable() end
  if hasWho and C.db.trusted[C.Key(e.who)] then ui.untrust:Enable() else ui.untrust:Disable() end
  if hasWho and (e.kind == "arrived" or e.kind == "returned" or e.kind == "taken") then ui.tell:Enable() else ui.tell:Disable() end
end

function C.BuildUI()
  if ui then return ui end
  ui = window("CoinwardFrame", 700, 430)
  ui:SetPoint("CENTER", 0, 40)
  ui.title:SetText("Coinward")
  ui.rows = {}
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 90, -12); ui.header:SetWidth(570); ui.header:SetJustifyH("LEFT")
  local scroll = CreateFrame("ScrollFrame", "CoinwardListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(236, 340)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(236, 1)
  scroll:SetScrollChild(ui.list)
  local dscroll = CreateFrame("ScrollFrame", "CoinwardDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 278, -40); dscroll:SetSize(390, 340)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(390, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(384); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")
  ui.copy = button(ui, "Copy report", 100, function() C.ShowReport(C.ReportText(30)) end)
  ui.copy:SetPoint("BOTTOMLEFT", 12, 12)
  ui.trust = button(ui, "Trust name", 90, function() if ui.current then C.Trust(ui.current.who, "from the record"); C.Render() end end)
  ui.trust:SetPoint("LEFT", ui.copy, "RIGHT", 4, 0)
  ui.untrust = button(ui, "Untrust", 70, function() if ui.current then C.Untrust(ui.current.who); C.Render() end end)
  ui.untrust:SetPoint("LEFT", ui.trust, "RIGHT", 4, 0)
  ui.tell = button(ui, "Whisper sender", 110, function() if ui.current then C.TellSender(ui.current) end end)
  ui.tell:SetPoint("LEFT", ui.untrust, "RIGHT", 4, 0)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.tell, "RIGHT", 10, 0); help:SetWidth(270); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "! arrived  < returned  $ taken  = trade  > you sent. Kept on this computer only.|r")
  ui:SetScript("OnShow", C.Refresh)
  return ui
end

function C.Show()
  if C.Paused() then C.say("paused - /cw on to resume"); return end
  if C.InCombat() then C.say("the window opens after combat."); return end
  C.BuildUI()
  ui:Show(); C.Refresh()
end
function C.Toggle()
  C.BuildUI()
  if ui:IsShown() then ui:Hide() else C.Show() end
end

-- Copy box ------------------------------------------------------------------------------------------------------------------
function C.BuildCopy()
  if copy then return copy end
  copy = window("CoinwardCopy", 600, 340, "FULLSCREEN_DIALOG")
  copy:SetPoint("CENTER", 0, 0)
  copy.title:SetText("Coinward report: Ctrl+A, Ctrl+C to copy")
  local scroll = CreateFrame("ScrollFrame", "CoinwardCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(550, 290)
  copy.edit = CreateFrame("EditBox", nil, scroll)
  copy.edit:SetMultiLine(true); copy.edit:SetAutoFocus(false); copy.edit:SetFontObject(GameFontHighlightSmall)
  copy.edit:SetWidth(540)
  copy.edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  scroll:SetScrollChild(copy.edit)
  return copy
end

function C.ShowReport(text)
  if C.InCombat() then C.say("the report opens after combat."); return true end
  C.BuildCopy()
  copy.edit:SetText(text)
  copy:Show()
  copy.edit:SetFocus(); copy.edit:HighlightText()
  return true
end

-- Everything ---------------------------------------------------------------------------------------------------------------
function C.HideAll()
  hideQuietly(review)
  hideQuietly(tradePanel)
  if ui then ui:Hide() end
  if copy then copy:Hide() end
  for _, s in pairs(shields) do s:Hide() end
end

-- A fight: panels that opened by themselves step aside (the mailbox panel may come back after it); covers stay.
function C.HideForCombat()
  hideQuietly(review)
  hideQuietly(tradePanel)
  if copy then copy:Hide() end
end

local hooked, clickHooked = false, false
local function hookFrames()
  -- Clicking another letter while one is open does not hide and show OpenMailFrame again, so the coin cover must
  -- follow the click itself (a post-hook: Blizzard's code runs untouched).
  if not clickHooked and type(_G.InboxFrame_OnClick) == "function" and type(hooksecurefunc) == "function" then
    clickHooked = true
    hooksecurefunc("InboxFrame_OnClick", function() pcall(C.Render) end)
  end
  if hooked then return end
  local of = _G.OpenMailFrame
  if type(of) == "table" and of.HookScript then
    hooked = true
    of:HookScript("OnShow", function() C.Render() end)
    of:HookScript("OnHide", function() C.Disarm(); C.Render() end)
  end
end

function C.Render()
  if not C.me then return end
  hookFrames()
  if C.Paused() then C.HideAll(); return end
  local s = C.session
  if not s.mail and review and not review.sample then hideQuietly(review) end
  C.UpdateShields()
  C.UpdateReview()
  C.UpdateTrade()
  C.Refresh()
end
