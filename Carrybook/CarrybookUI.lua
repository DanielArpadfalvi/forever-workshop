-- Carrybook window: the open run (who paid, who still owes, who left), the buttons to add customers and to remind them,
-- and a ledger page with old debts, recent runs and averages. It opens only from /cb, never in combat, has a close
-- button and closes on Esc. It is redrawn only while it is shown.
local C = Carrybook
local ui
local GREY, WHITE, RED, GREEN, YELLOW, BLUE = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cff70c0e0"
C.ROWS = 10

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function button(parent, text, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function fontString(parent, width, template)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetWidth(width); fs:SetJustifyH("LEFT"); fs:SetJustifyV("TOP")
  return fs
end

local function editBox(parent, w)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w, 20); e:SetAutoFocus(false)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return e
end

-- Text for one customer row: name, price and state.
function C.RowText(c)
  local l, o = C.Left(c), C.Over(c)
  local state
  if l > 0 then
    state = (C.Net(c) > 0 and YELLOW or RED) .. C.Money(l) .. " open|r"
  elseif o > 0 then
    state = GREEN .. "paid|r " .. GREY .. "(+" .. C.Money(o) .. ")|r"
  else
    state = GREEN .. "paid|r"
  end
  if (c.forgiven or 0) > 0 then state = state .. GREY .. " (" .. C.Money(c.forgiven) .. " forgiven)|r" end
  local name = (c.left and GREY or WHITE) .. c.name .. "|r"
  local where = c.left and (GREY .. " left " .. C.Ago(c.left) .. "|r") or ""
  return name .. GREY .. "  " .. C.Money(c.price) .. ", paid " .. C.Money(C.Net(c)) .. "|r  " .. state .. where
end

function C.HeaderText(run)
  if not run then return GREY .. "No run is open. Name the service, set a price and press Start." .. "|r" end
  local open, n = C.OpenTotal(run)
  local mins = math.floor((C.now() - run.start) / 60)
  local parts = { WHITE .. run.label .. "|r" .. GREY .. " (open " .. mins .. " min)|r" }
  if (run.price or 0) > 0 then parts[#parts + 1] = C.Money(run.price) .. " each" end
  parts[#parts + 1] = C.plural(#run.cust, "customer")
  parts[#parts + 1] = GREEN .. C.Money(C.Collected(run)) .. " collected|r"
  if n > 0 then parts[#parts + 1] = YELLOW .. C.Money(open) .. " open|r" end
  return table.concat(parts, GREY .. "  ·  |r")
end

function C.LedgerText()
  local out = {}
  local list, total = C.Owed(false)
  out[#out + 1] = BLUE .. "Still owed to you|r" .. (total > 0 and (GREY .. " (" .. C.Money(total) .. ")|r") or "")
  if #list == 0 then out[#out + 1] = GREY .. "  nobody owes you anything|r" end
  for i, o in ipairs(list) do
    if i > 8 then out[#out + 1] = GREY .. "  +" .. (#list - 8) .. " more (/cb owed)|r"; break end
    out[#out + 1] = "  " .. WHITE .. o.name .. "|r  " .. YELLOW .. C.Money(o.amt) .. "|r" .. GREY .. "  " .. o.label .. ", " .. C.Ago(o.t) .. "|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = BLUE .. "Recent runs|r"
  local runs = C.Runs()
  if #runs == 0 then out[#out + 1] = GREY .. "  none yet|r" end
  for i = #runs, math.max(1, #runs - 4), -1 do
    out[#out + 1] = "  " .. GREY .. C.Ago(runs[i].start) .. "|r  " .. C.Summary(runs[i]) .. (runs[i].stop and "" or (GREEN .. " (open)|r"))
  end
  local st = C.Stats()
  if #st > 0 then
    out[#out + 1] = ""
    out[#out + 1] = BLUE .. "Per service|r"
    for i, s in ipairs(st) do if i <= 5 then out[#out + 1] = "  " .. C.StatLine(s) end end
  end
  return table.concat(out, "\n")
end

function C.CrewText(run)
  if not run or #run.crew == 0 then return "" end
  local s = C.Split(run)
  local parts = {}
  for _, r in ipairs(s.rows) do
    local tail = r.owe > 0 and (YELLOW .. "pay " .. C.Money(r.owe) .. "|r") or (GREEN .. "settled|r")
    parts[#parts + 1] = WHITE .. r.name .. "|r " .. GREY .. C.Money(r.due) .. "|r " .. tail
  end
  return GREY .. "Crew: |r" .. table.concat(parts, GREY .. "  ·  |r") .. GREY .. "  ·  you " .. C.Money(s.mine) .. "|r"
end

local function build()
  local f = CreateFrame("Frame", "CarrybookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(500, 400)
  f:SetPoint("CENTER", 0, 80)
  f:SetFrameStrata("HIGH")
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
  backdrop(f)
  f:Hide()
  tinsert(UISpecialFrames, "CarrybookFrame")
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10)
  f.title:SetText("Carrybook")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  f.closeButton = close

  f.header = fontString(f, 470)
  f.header:SetPoint("TOPLEFT", 12, -30)

  f.rows = {}
  for i = 1, C.ROWS do
    local row = CreateFrame("Frame", nil, f)
    row:SetSize(476, 22)
    row:SetPoint("TOPLEFT", 12, -50 - (i - 1) * 23)
    row.text = fontString(row, 380)
    row.text:SetPoint("LEFT", 0, 0)
    row.remind = button(row, "Remind", 70, function(self) if self.who then C.Remind(self.who) end end)
    row.remind:SetPoint("RIGHT", 0, 0)
    row:Hide()
    f.rows[i] = row
  end

  f.ledger = fontString(f, 470)
  f.ledger:SetPoint("TOPLEFT", 12, -50)
  f.ledger:Hide()

  f.more = fontString(f, 470)
  f.more:SetPoint("TOPLEFT", 12, -50 - C.ROWS * 23)
  f.crew = fontString(f, 470)
  f.crew:SetPoint("BOTTOMLEFT", 12, 66)

  -- no run open: name and price, then Start
  f.labelBox = editBox(f, 210); f.labelBox:SetPoint("BOTTOMLEFT", 20, 38)
  f.priceBox = editBox(f, 70); f.priceBox:SetPoint("LEFT", f.labelBox, "RIGHT", 12, 0)
  f.labelHint = fontString(f, 300); f.labelHint:SetPoint("BOTTOMLEFT", 16, 60)
  f.labelHint:SetText(GREY .. "Service (e.g. SFK quest run)                      Price|r")
  f.start = button(f, "Start", 80, function()
    local price = nil
    local p = C.trim(f.priceBox:GetText() or "")
    if p ~= "" then
      price = C.ParseMoney(p, false, true)
      if not price then C.say("price not understood: " .. p); return end
    end
    local run, err = C.Start(f.labelBox:GetText(), price)
    if not run then C.say(err) end
    f.labelBox:ClearFocus(); f.priceBox:ClearFocus()
  end)
  f.start:SetPoint("LEFT", f.priceBox, "RIGHT", 10, 0)

  -- run open
  f.addTarget = button(f, "Add target", 100, function() local c, err = C.AddUnit("target"); if not c then C.say(err) end end)
  f.addTarget:SetPoint("BOTTOMLEFT", 12, 12)
  f.addGroup = button(f, "Add group", 100, function() C.Slash("group") end)
  f.addGroup:SetPoint("LEFT", f.addTarget, "RIGHT", 4, 0)
  f.post = button(f, "Post price", 100, function() local t = C.PriceText(); if t then C.Send(t, "GROUP") end end)
  f.post:SetPoint("LEFT", f.addGroup, "RIGHT", 4, 0)
  f.finish = button(f, "End run", 80, function() local run = C.End(); if run then C.say("closed. " .. C.Summary(run)) end end)
  f.finish:SetPoint("LEFT", f.post, "RIGHT", 4, 0)
  f.toggle = button(f, "Ledger", 80, function() f.showLedger = not f.showLedger; C.Refresh() end)
  f.toggle:SetPoint("BOTTOMRIGHT", -12, 12)

  f:SetScript("OnShow", function() C.Refresh() end)
  return f
end

function C.Refresh()
  if not ui or not ui:IsShown() then return end
  local run = C.Open()
  ui.header:SetText(C.HeaderText(run))
  local ledger = ui.showLedger or not run
  ui.toggle:SetText(ui.showLedger and "Run" or "Ledger")
  if ledger then
    ui.ledger:SetText(C.LedgerText()); ui.ledger:Show()
    for _, row in ipairs(ui.rows) do row:Hide() end
    ui.more:SetText("")
  else
    ui.ledger:Hide()
    local shown = 0
    for i, row in ipairs(ui.rows) do
      local c = run.cust[i]
      if c then
        row.text:SetText(C.RowText(c))
        row.remind.who = c.name
        if C.Left(c) > 0 then row.remind:Enable() else row.remind:Disable() end
        row:Show()
        shown = shown + 1
      else
        row.remind.who = nil
        row:Hide()
      end
    end
    if #run.cust == 0 then ui.more:SetText(GREY .. "No customers yet: target one and press Add target, or Add group.|r")
    elseif #run.cust > shown then ui.more:SetText(GREY .. "+" .. (#run.cust - shown) .. " more (/cb list)|r")
    else ui.more:SetText("") end
  end
  ui.crew:SetText(run and C.CrewText(run) or "")
  for _, w in ipairs({ ui.labelBox, ui.priceBox, ui.start, ui.labelHint }) do if run then w:Hide() else w:Show() end end
  for _, w in ipairs({ ui.addTarget, ui.addGroup, ui.post, ui.finish }) do if run then w:Show() else w:Hide() end end
end

function C.ToggleWindow()
  if not ui then return end
  if ui:IsShown() then ui:Hide(); return end
  if C.InCombat() then C.say("the window opens after the fight."); return end
  ui:Show()
end

function C.InitUI()
  ui = build()
  C.ui = ui
  C.OnChanged = function() C.Refresh() end
end
