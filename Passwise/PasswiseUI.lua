-- Passwise windows: the main window (your items, the group's offers, history), the panel beside the trade window,
-- the reminder card and a copy box. Every window has a close button and closes on Esc. Nothing opens in combat,
-- and the countdown only redraws while a window is open.
local P = Passwise
local ui, card, copy, tradeUI
local ROW_H = 16
local GREEN, GREY, GOLD, WHITE, RED, TAN, BLUE = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060", "|cff7fc8ff"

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
  b:SetSize(w, 22); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function enable(b, on) if on then b:Enable() else b:Disable() end end

local function report(ok, msg)
  if not ok and msg then P.say(msg) end
  P.Refresh()
end

local function leftColor(left)
  if not left then return GREY end
  if left <= 300 then return RED end
  if left <= 1200 then return GOLD end
  return GREEN
end

-- Rows (shared by the items and offers lists) -----------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(268, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(264); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self)
    if ui.tab == "Items" then ui.selectedKey = self.key else ui.selectedOffer = self.offer end
    P.Refresh()
  end)
  ui.rows[i] = r
  return r
end

-- The group's offers as one flat list: { holder, id, expires, key }
function P.OfferRows()
  local out = {}
  for holder, o in pairs(P.session.offers) do
    for _, it in ipairs(o.items) do out[#out + 1] = { holder = holder, id = it.id, expires = it.expires, key = holder .. "|" .. it.id } end
  end
  table.sort(out, function(a, b) if a.expires ~= b.expires then return a.expires < b.expires end return a.key < b.key end)
  return out
end

local function selectedRecord()
  local rec = ui and ui.selectedKey and P.Get(ui.selectedKey)
  if rec then return rec end
  return nil
end

local function selectedOffer(rows)
  for _, o in ipairs(rows) do if o.key == ui.selectedOffer then return o end end
end

-- Main window ---------------------------------------------------------------------------------------------------------------------
local function setButtons(mode)
  for _, b in ipairs(ui.itemButtons) do b:SetShown(mode == "Items") end
  for _, b in ipairs(ui.offerButtons) do b:SetShown(mode == "Group") end
  ui.listScroll:SetShown(mode ~= "History")
end

function P.Refresh()
  if not ui or not ui:IsShown() then return end
  local now = (time and time()) or 0
  ui.header:SetText(P.StatusLine())
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
  setButtons(ui.tab)
  local y, n = 0, 0
  if ui.tab == "Items" then
    local recs = P.Records()
    -- the selection follows the exact record; a record that left the list is unselected
    if ui.selectedKey and not P.Get(ui.selectedKey) then ui.selectedKey = nil end
    if not ui.selectedKey and recs[1] then ui.selectedKey = recs[1].key end
    for _, rec in ipairs(recs) do
      n = n + 1
      local r = getRow(n)
      r.key, r.offer = rec.key, nil
      r:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
      local left = P.Left(rec, now)
      local mark = rec.promise and (TAN .. " > " .. P.Short(rec.promise.to) .. "|r") or (rec.offered and (BLUE .. " offered|r") or "")
      r.text:SetText((rec.key == ui.selectedKey and "> " or "") .. leftColor(left) .. P.FormatLeft(left) .. "|r " ..
        (rec.link or "?") .. mark .. (rec.state == "away" and (GREY .. " (away)|r") or ""))
      r:Show()
    end
    if n == 0 then ui.detail:SetText(GREY .. "No items in a loot trade window.\n\nWhen you loot a Bind on Pickup item in a group, the game lets you trade it to the players who were eligible for it, for a limited time. Passwise lists those items here with the time left.|r")
    else
      local rec = selectedRecord()
      local lines = P.Details(rec)
      ui.detail:SetText(table.concat(lines, "\n"))
    end
    local rec = selectedRecord()
    local open = rec and rec.state == "open"
    enable(ui.promise, rec ~= nil); enable(ui.useTarget, rec ~= nil)
    enable(ui.unpromise, rec ~= nil and rec.promise ~= nil)
    enable(ui.remind, open and rec.promise ~= nil)
    enable(ui.offer, open and true or false)
    ui.offer:SetText(rec and rec.offered and "Unoffer" or "Offer")
    enable(ui.announce, #P.Offered() > 0 and P.GroupChannel() ~= nil)
  elseif ui.tab == "Group" then
    local rows = P.OfferRows()
    if ui.selectedOffer and not selectedOffer(rows) then ui.selectedOffer = nil end
    if not ui.selectedOffer and rows[1] then ui.selectedOffer = rows[1].key end
    for _, o in ipairs(rows) do
      n = n + 1
      local r = getRow(n)
      r.key, r.offer = nil, o.key
      r:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
      r.text:SetText((o.key == ui.selectedOffer and "> " or "") .. TAN .. P.Short(o.holder) .. "|r " .. P.ItemLabel(o.id) .. " " ..
        leftColor(o.expires - now) .. P.FormatLeft(o.expires - now) .. "|r")
      r:Show()
    end
    local sel = selectedOffer(rows)
    if n == 0 then
      ui.detail:SetText(GREY .. (P.db.opts.share and "Nothing offered in your group yet. Group members who use Passwise can offer items they won and do not need; they show up here." or P.CmdText("Group sharing is off (/pw share on).")) .. "|r")
    elseif sel then
      local asked = P.session.asked[sel.key]
      ui.detail:SetText(string.format("%s offers %s\nTrade window: %s left.\n\n%s", P.Short(sel.holder), P.ItemLabel(sel.id),
        P.FormatLeft(sel.expires - now), asked and (GREEN .. "You asked for it.|r") or (GREY .. "Ask sends a request to their Passwise. They decide; nothing happens by itself.|r")))
    end
    enable(ui.ask, sel ~= nil)
  else
    local lines = {}
    for _, rec in ipairs(P.me.history) do lines[#lines + 1] = P.HistoryLine(rec) end
    ui.detail:SetText(#lines > 0 and table.concat(lines, "\n") or (GREY .. "Nothing yet. When a trade window ends, Passwise notes what happened: handed to whom (seen in a completed trade), equipped, kept or ran out.|r"))
  end
  for j = n + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
end

function P.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "PasswiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(660, 440)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "PasswiseFrame")
  ui.rows, ui.tabs, ui.tab = {}, {}, "Items"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Passwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -12); ui.header:SetWidth(510); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "PasswiseListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(268, 314)
  ui.listScroll = scroll
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(268, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "PasswiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 306, -40); dscroll:SetSize(320, 270)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(320, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(314); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  -- item actions (right side, under the details)
  ui.name = CreateFrame("EditBox", "PasswiseNameBox", ui, "InputBoxTemplate")
  ui.name:SetSize(110, 20); ui.name:SetPoint("TOPLEFT", 312, -322); ui.name:SetAutoFocus(false)
  ui.name:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  local function promise(who)
    local rec = selectedRecord()
    if not rec then return end
    local ok, res = P.Promise(rec.key, who)
    if ok then ui.name:SetText(""); ui.name:ClearFocus() end
    report(ok, res)
  end
  ui.name:SetScript("OnEnterPressed", function(self) promise(self:GetText()) end)
  ui.promise = button(ui, "Promise", 70, function() promise(ui.name:GetText()) end)
  ui.promise:SetPoint("LEFT", ui.name, "RIGHT", 4, 0)
  ui.useTarget = button(ui, "To target", 76, function() promise("target") end)
  ui.useTarget:SetPoint("LEFT", ui.promise, "RIGHT", 2, 0)
  ui.unpromise = button(ui, "Unpromise", 80, function()
    local rec = selectedRecord(); if rec then report(P.Unpromise(rec.key)) end
  end)
  ui.unpromise:SetPoint("TOPLEFT", 306, -348)
  ui.remind = button(ui, "Whisper", 76, function()
    local rec = selectedRecord(); if rec then report(P.Remind(rec.key)) end
  end)
  ui.remind:SetPoint("LEFT", ui.unpromise, "RIGHT", 2, 0)
  ui.offer = button(ui, "Offer", 70, function()
    local rec = selectedRecord(); if rec then report(P.SetOffered(rec.key, not rec.offered)) end
  end)
  ui.offer:SetPoint("LEFT", ui.remind, "RIGHT", 2, 0)
  ui.announce = button(ui, "Post offers", 90, function() report(P.Announce()) end)
  ui.announce:SetPoint("LEFT", ui.offer, "RIGHT", 2, 0)
  ui.itemButtons = { ui.name, ui.promise, ui.useTarget, ui.unpromise, ui.remind, ui.offer, ui.announce }

  ui.ask = button(ui, "Ask for it", 90, function()
    local sel = selectedOffer(P.OfferRows())
    if sel then report(P.Ask(sel.holder, sel.id)) end
  end)
  ui.ask:SetPoint("TOPLEFT", 312, -322)
  ui.query = button(ui, "Refresh", 76, function() P.Query(); P.Refresh() end)
  ui.query:SetPoint("LEFT", ui.ask, "RIGHT", 4, 0)
  ui.offerButtons = { ui.ask, ui.query }

  local x = 12
  for _, name in ipairs({ "Items", "Group", "History" }) do
    local b = button(ui, name, 76, function()
      ui.tab = name
      if name == "Group" then P.Query() end
      P.Refresh()
    end)
    b:SetPoint("BOTTOMLEFT", x, 12); x = x + 80
    ui.tabs[name] = b
  end
  ui.copy = button(ui, "Copy report", 100, function() P.ShowReport() end)
  ui.copy:SetPoint("BOTTOMRIGHT", -12, 12)
  ui.scan = button(ui, "Scan bags", 90, function() local r, why = P.Scan(true); if not r then P.say(why == "combat" and "after combat." or tostring(why)) end end)
  ui.scan:SetPoint("RIGHT", ui.copy, "LEFT", -4, 0)

  -- the countdown redraws once a second, and only while the window is open (hidden frames get no OnUpdate)
  ui.elapsed = 0
  ui:SetScript("OnUpdate", function(self, el)
    self.elapsed = self.elapsed + (el or 0)
    if self.elapsed >= 1 then self.elapsed = 0; P.Refresh() end
  end)
  ui:SetScript("OnShow", P.Refresh)
  return ui
end

function P.Show()
  if P.Paused() then P.say("paused - /pw on to resume"); return end
  if P.InCombat() then P.say("the window opens after combat."); return end
  P.BuildUI(); ui:Show(); P.Refresh()
end
function P.Toggle()
  P.BuildUI()
  if ui:IsShown() then ui:Hide() else P.Show() end
end
function P.ShowItem(key)
  P.BuildUI()
  ui.tab, ui.selectedKey = "Items", key
  P.Show()
end

-- Reminder card ------------------------------------------------------------------------------------------------------------------------
function P.BuildCard()
  if card then return card end
  card = CreateFrame("Frame", "PasswiseCard", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  card:SetSize(380, 150)
  card:SetPoint("TOP", 0, -160)
  card:SetFrameStrata("DIALOG")
  movable(card); backdrop(card)
  card:Hide()
  tinsert(UISpecialFrames, "PasswiseCard")
  local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Passwise: loot trade window")
  local close = CreateFrame("Button", nil, card, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.text:SetPoint("TOPLEFT", 12, -32); card.text:SetWidth(356); card.text:SetJustifyH("LEFT"); card.text:SetJustifyV("TOP")
  card.remind = button(card, "Whisper them", 110, function()
    local ok, msg = P.Remind(card.key)
    if ok then card:Hide() else P.say(msg) end
  end)
  card.remind:SetPoint("BOTTOMLEFT", 12, 12)
  card.open = button(card, "Open Passwise", 110, function() card:Hide(); P.ShowItem(card.key) end)
  card.open:SetPoint("LEFT", card.remind, "RIGHT", 4, 0)
  return card
end

function P.ShowCard(list)
  if P.Paused() or P.InCombat() or not list or #list == 0 then return false end
  P.BuildCard()
  local lines = {}
  for i = math.max(1, #list - 3), #list do lines[#lines + 1] = list[i].text end
  lines[#lines + 1] = ""
  lines[#lines + 1] = GREY .. P.CmdText("/pw auto off: chat lines instead of this card.") .. "|r"
  card.text:SetText(table.concat(lines, "\n"))
  local last = list[#list]
  card.key = last.key
  local rec = last.key and P.Get(last.key)
  card.remind:SetShown(rec ~= nil and rec.promise ~= nil and rec.state == "open")
  card:Show()
  return true
end

-- Trade panel ------------------------------------------------------------------------------------------------------------------------------
local TRADE_ROWS = 6
function P.BuildTradePanel()
  if tradeUI then return tradeUI end
  tradeUI = CreateFrame("Frame", "PasswiseTrade", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  tradeUI:SetSize(300, 64 + TRADE_ROWS * 24)
  local anchor = rawget(_G, "TradeFrame")
  if anchor then tradeUI:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 0) else tradeUI:SetPoint("CENTER", 300, 0) end
  tradeUI:SetFrameStrata("DIALOG")
  movable(tradeUI); backdrop(tradeUI)
  tradeUI:Hide()
  tinsert(UISpecialFrames, "PasswiseTrade")
  tradeUI.title = tradeUI:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  tradeUI.title:SetPoint("TOPLEFT", 12, -10); tradeUI.title:SetWidth(250); tradeUI.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, tradeUI, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  tradeUI.rows = {}
  for i = 1, TRADE_ROWS do
    local row = CreateFrame("Frame", nil, tradeUI)
    row:SetSize(280, 22); row:SetPoint("TOPLEFT", 10, -10 - i * 24)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 0, 0); row.text:SetWidth(196); row.text:SetJustifyH("LEFT")
    row.put = button(row, "Put in", 70, function(self)
      local key = self:GetParent().key
      if key then report(P.PutInTrade(key)) end
      P.RefreshTrade()
    end)
    row.put:SetPoint("RIGHT", 0, 0)
    tradeUI.rows[i] = row
  end
  tradeUI.note = tradeUI:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  tradeUI.note:SetPoint("BOTTOMLEFT", 12, 10); tradeUI.note:SetWidth(276); tradeUI.note:SetJustifyH("LEFT")
  tradeUI.elapsed = 0
  tradeUI:SetScript("OnUpdate", function(self, el)
    self.elapsed = self.elapsed + (el or 0)
    if self.elapsed >= 1 then self.elapsed = 0; P.RefreshTrade() end
  end)
  return tradeUI
end

function P.RefreshTrade()
  if not tradeUI or not tradeUI:IsShown() then return end
  local tr = P.session.trade
  local target = tr and tr.target
  tradeUI.title:SetText("Tradeable loot" .. (target and (" for " .. P.Short(target)) or ""))
  local list = P.TradeCandidates(target)
  local now = (time and time()) or 0
  for i = 1, TRADE_ROWS do
    local row, c = tradeUI.rows[i], list[i]
    if c then
      row.key = c.rec.key
      local left = P.Left(c.rec, now)
      local color = c.rank == 1 and GREEN or (c.rank == 2 and WHITE or GREY)
      row.text:SetText((c.rec.link or "?") .. " " .. leftColor(left) .. P.FormatLeft(left) .. "|r\n" .. color .. c.why .. "|r")
      row:Show()
    else
      row.key = nil
      row:Hide()
    end
  end
  tradeUI.note:SetText(GREY .. (#list > TRADE_ROWS and P.CmdText(string.format("%d more in /pw. ", #list - TRADE_ROWS)) or "") ..
    "The game decides who is eligible; Passwise only puts the item in.|r")
end

function P.ShowTradePanel()
  if P.Paused() or P.InCombat() then return false end
  if #P.TradeCandidates(P.session.trade and P.session.trade.target) == 0 then return false end
  P.BuildTradePanel()
  tradeUI:Show()
  P.RefreshTrade()
  return true
end
function P.HideTradePanel() if tradeUI then tradeUI:Hide() end end

-- Copy box ---------------------------------------------------------------------------------------------------------------------------------
function P.BuildCopy()
  if copy then return copy end
  copy = CreateFrame("Frame", "PasswiseCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  copy:SetSize(560, 360)
  copy:SetPoint("CENTER", 0, 0)
  copy:SetFrameStrata("FULLSCREEN_DIALOG")
  movable(copy); backdrop(copy)
  copy:Hide()
  tinsert(UISpecialFrames, "PasswiseCopy")
  local title = copy:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Passwise report: Ctrl+A, Ctrl+C to copy")
  local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "PasswiseCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(510, 310)
  copy.edit = CreateFrame("EditBox", nil, scroll)
  copy.edit:SetMultiLine(true); copy.edit:SetAutoFocus(false); copy.edit:SetFontObject(GameFontHighlightSmall)
  copy.edit:SetWidth(500)
  copy.edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  scroll:SetScrollChild(copy.edit)
  return copy
end

function P.ShowReport()
  if P.InCombat() then P.say("the report opens after combat."); return false end
  P.BuildCopy()
  copy.edit:SetText(P.Report())
  copy:Show()
  copy.edit:SetFocus(); copy.edit:HighlightText()
  return true
end

function P.HideAll()
  if ui then ui:Hide() end
  if card then card:Hide() end
  if copy then copy:Hide() end
  if tradeUI then tradeUI:Hide() end
end

-- A fight starts: the card and the trade panel step aside (the main window is the player's own and stays).
function P.HideForCombat()
  if card and card:IsShown() then card:Hide() end
  if tradeUI and tradeUI:IsShown() then tradeUI:Hide() end
end

P.OnChange(function(what)
  if what == "clear" and ui then ui.selectedKey = nil end
  P.Refresh()
  P.RefreshTrade()
end)
