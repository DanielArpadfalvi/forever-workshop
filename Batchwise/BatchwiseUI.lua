-- Batchwise windows: the progress panel (during and after a batch), the plan strip under the profession window, the
-- main window (batch log and receipts) and a copy box for ticket text. Every window has a close button and closes on
-- Esc. Nothing opens by itself in combat, and a panel you closed stays closed for that batch.
local B = Batchwise
local panel, strip, ui, copy
local ROW_H = 14
local GREY, GOLD, WHITE, RED, TAN, GREEN, YELLOW = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060", "|cff40c040", "|cffffd060"
local closedFor = {}        -- batch id -> true: you closed the panel during that batch
B.closedFor = closedFor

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
  b:SetSize(w, 22); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function profFrame()
  local f = _G.ProfessionsFrame
  if f and f.IsShown and f:IsShown() then return f end
  f = _G.TradeSkillFrame
  if f and f.IsShown and f:IsShown() then return f end
  return nil
end
B.ProfessionFrame = profFrame

-- Progress panel ----------------------------------------------------------------------------------------------------------
function B.ProgressText(b)
  local r = b.recipe
  local out = { WHITE .. r.name .. "|r" .. (r.outID and r.maxMade > 1 and (GREY .. " (" .. r.minMade .. "-" .. r.maxMade .. " each)|r") or "") }
  out[#out + 1] = GOLD .. b.done .. " / " .. b.want .. "|r crafted"
  local left = B.Left(b)
  out[#out + 1] = left and ("About " .. B.Duration(left) .. " left") or (GREY .. "Time left: known after the first craft|r")
  for _, w in ipairs(b.warn or {}) do out[#out + 1] = YELLOW .. "! " .. w .. "|r" end
  if b.interrupts and b.interrupts > 0 and not b.ending then out[#out + 1] = GREY .. "Interrupted casts: " .. b.interrupts .. "|r" end
  if b.ending then out[#out + 1] = GREY .. "Checking your bags...|r" end
  if b.sample then out[#out + 1] = GREY .. "Sample panel: nothing is stored.|r" end
  return table.concat(out, "\n")
end

function B.ResultText(rc)
  local out = { WHITE .. (rc.name or "?") .. "|r" }
  if rc.reason == "finished" then out[#out + 1] = GREEN .. "Finished: " .. rc.done .. " / " .. rc.want .. "|r"
  else out[#out + 1] = YELLOW .. "Stopped at " .. rc.done .. " / " .. rc.want .. ": " .. B.ReasonText(rc.reason) .. "|r" end
  if rc.err and rc.reason ~= "finished" then out[#out + 1] = GREY .. "Game message: " .. rc.err .. "|r" end
  if rc.secs and rc.secs > 0 then out[#out + 1] = GREY .. "Took " .. B.Duration(rc.secs) .. "|r" end
  if rc.state == "short" then out[#out + 1] = RED .. B.plural(rc.lost, "craft") .. " used the materials but gave no item.|r"
  elseif rc.state == "wasted" then out[#out + 1] = RED .. "Materials gone for " .. B.plural(rc.wasted, "craft") .. " that never finished.|r"
  elseif rc.state == "ok" then out[#out + 1] = GREEN .. "Bag check: every craft gave its item.|r"
  elseif rc.state == "unchecked" and rc.why then out[#out + 1] = GREY .. "Bag check skipped: " .. rc.why .. ".|r" end
  local tips = {
    bags = "Make room in your bags, then press Create All again.",
    materials = "Restock the materials (/bw plan shows how many you can make).",
    moving = "Moving, jumping or mounting stops the batch: stay still until it ends.",
    station = "Stand next to the crafting station for the whole batch.",
    combat = "A fight stopped it. Start the rest when you are safe.",
    closed = "Closing the profession window stops the batch.",
    interrupted = "Something interrupted the cast (moving, a key, a spell).",
  }
  if tips[rc.reason] then out[#out + 1] = GREY .. B.CmdText(tips[rc.reason]) .. "|r" end
  return table.concat(out, "\n")
end

function B.BuildPanel()
  if panel then return panel end
  panel = CreateFrame("Frame", "BatchwiseProgress", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  panel:SetSize(260, 150)
  panel:SetPoint("TOP", UIParent, "TOP", 0, -120)
  panel:SetFrameStrata("DIALOG")
  movable(panel); backdrop(panel)
  panel:Hide()
  tinsert(UISpecialFrames, "BatchwiseProgress")
  panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  panel.title:SetPoint("TOPLEFT", 12, -10); panel.title:SetText("Batchwise")
  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() B.ClosePanel() end)
  panel:SetScript("OnHide", function(self)
    -- Esc or the close button: the panel stays closed for the rest of this batch. Alt+Z (the whole UI hidden) also
    -- fires OnHide, but the panel itself is still shown then: that is not a close.
    if self:IsShown() then return end
    if self.b and not self.b.sample and not self.b.final then closedFor[self.b.id] = true end
  end)
  panel.bar = panel:CreateTexture(nil, "ARTWORK")
  panel.bar:SetPoint("TOPLEFT", 12, -30); panel.bar:SetHeight(6)
  if panel.bar.SetColorTexture then panel.bar:SetColorTexture(0.3, 0.6, 1, 0.8) end
  panel.text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  panel.text:SetPoint("TOPLEFT", 12, -42); panel.text:SetWidth(236); panel.text:SetJustifyH("LEFT"); panel.text:SetJustifyV("TOP")
  panel.log = button(panel, "Log", 60, function() B.Show() end)
  panel.log:SetPoint("BOTTOMLEFT", 10, 10)
  panel.ticket = button(panel, "Ticket text", 90, function() if panel.rc then B.ShowTicket(panel.rc) end end)
  panel.ticket:SetPoint("LEFT", panel.log, "RIGHT", 4, 0)
  panel.elapsed = 0
  panel:SetScript("OnUpdate", function(self, dt)
    self.elapsed = self.elapsed + (tonumber(dt) or 0)
    if self.elapsed < 0.5 then return end
    self.elapsed = 0
    if self.b and not self.rc then B.UpdatePanel() end
  end)
  return panel
end

function B.UpdatePanel()
  if not panel or not panel:IsShown() then return end
  local text, frac
  if panel.rc then
    text = B.ResultText(panel.rc)
    frac = panel.rc.want > 0 and (panel.rc.done / panel.rc.want) or 0
    if panel.rc.problem then panel.ticket:Show() else panel.ticket:Hide() end
  elseif panel.b then
    text = B.ProgressText(panel.b)
    frac = panel.b.want > 0 and (panel.b.done / panel.b.want) or 0
    panel.ticket:Hide()
  else
    return
  end
  panel.text:SetText(text)
  panel.bar:SetWidth(math.max(1, 236 * math.min(1, frac)))
  local h = (panel.text.GetStringHeight and tonumber(panel.text:GetStringHeight())) or 90
  panel:SetHeight(math.max(110, h + 84))
end

-- Show the panel for a running batch. manual = you asked (/bw test): shown even with auto off.
function B.ShowProgress(b, manual)
  if not b or B.Paused() or B.InCombat() then return false end
  if not manual then
    if not B.db.opts.auto or b.want < B.db.opts.min or closedFor[b.id] then return false end
  end
  B.BuildPanel()
  panel.b, panel.rc = b, nil
  panel:Show()
  B.UpdatePanel()
  return true
end

-- The batch is over: the panel switches to the result, unless you closed it during the batch.
function B.ShowResult(rc)
  if B.Paused() or B.InCombat() then return false end
  local mine = panel and panel.b and panel.b.id == rc.id
  if closedFor[rc.id] then return false end
  if not mine and not (B.db.opts.auto and (rc.want >= B.db.opts.min or rc.problem)) then return false end
  B.BuildPanel()
  panel.b, panel.rc = nil, rc
  panel:Show()
  B.UpdatePanel()
  return true
end

function B.ClosePanel()
  if panel then panel:Hide() end
end

-- Plan strip ---------------------------------------------------------------------------------------------------------------
function B.BuildStrip()
  if strip then return strip end
  strip = CreateFrame("Frame", "BatchwiseStrip", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  strip:SetSize(420, 26)
  strip:SetFrameStrata("DIALOG")
  backdrop(strip)
  strip:Hide()
  strip.text = strip:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  strip.text:SetPoint("LEFT", 8, 0); strip.text:SetWidth(384); strip.text:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, strip, "UIPanelCloseButton"); close:SetPoint("RIGHT", 2, 0)
  close:SetScript("OnClick", function()
    B.session.stripClosed = true      -- until /bw strip on or the next login
    strip:Hide()
  end)
  return strip
end

function B.UpdateStrip()
  local host = profFrame()
  local want = host and B.db and B.db.opts.strip and not B.session.stripClosed and not B.Paused() and not B.InCombat()
  local r = want and B.Selected()
  if not r then if strip then strip:Hide() end; return end
  B.BuildStrip()
  local p = B.Plan(r)
  local line = GOLD .. "Batchwise|r " .. GREY .. r.name .. ":|r " .. B.PlanLine(r, p)
  local w = B.PlanWarnings(r, B.Plan(r, p.mats))
  if #w > 0 then line = line .. YELLOW .. " - " .. w[1] .. "|r" end
  strip.text:SetText(line)
  strip.recipeKey = r.key
  strip:ClearAllPoints()
  strip:SetPoint("TOP", host, "BOTTOM", 0, -2)
  strip:Show()
end

-- Main window ---------------------------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(216, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(212); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) if self.sel then ui.selected = self.sel; B.Refresh() end end)
  ui.rows[i] = r
  return r
end

function B.ReceiptView(rc)
  local text = B.ResultText(rc) .. "\n\n" .. GREY .. B.TicketText(rc) .. "|r"
  return text
end

function B.Refresh()
  if not ui or not ui:IsShown() then return end
  local entries = {}
  local b = B.session.batch
  if b then entries[#entries + 1] = { sel = "now", batch = b, label = GOLD .. "Now: |r" .. b.recipe.name .. " " .. b.done .. "/" .. b.want } end
  for _, rc in ipairs(B.me.log) do
    local mark = rc.problem and (RED .. "! |r") or (rc.reason ~= "finished" and (YELLOW .. "~ |r") or "")
    entries[#entries + 1] = { sel = "b" .. rc.id, receipt = rc,
      label = mark .. GREY .. when(rc.t) .. "|r " .. (rc.name or "?") .. GREY .. " " .. rc.done .. "/" .. rc.want .. "|r" }
  end
  if #entries == 0 then entries[#entries + 1] = { label = GREY .. "No batches yet. Press Create All in a profession window.|r" } end
  local chosen
  for _, e in ipairs(entries) do if e.sel and e.sel == ui.selected then chosen = e end end
  if not chosen then
    for _, e in ipairs(entries) do if e.sel then chosen = e; ui.selected = e.sel; break end end
  end
  local y = 0
  for n, e in ipairs(entries) do
    local row = getRow(n)
    row.sel = e.sel
    row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    row.text:SetText((e.sel and e.sel == ui.selected and (GOLD .. "> |r") or "") .. e.label)
    row:Show()
  end
  for j = #entries + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))
  ui.header:SetText(B.StatusLine())
  local detail
  if chosen and chosen.receipt then detail = B.ReceiptView(chosen.receipt)
  elseif chosen and chosen.batch then detail = B.ProgressText(chosen.batch)
  else detail = GREY .. "Batchwise watches every Create All: materials, bag room and time before you start, progress while it runs, "
    .. "and why it stopped. After each batch it checks that every craft gave its item.|r" end
  ui.detail:SetText(detail)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and tonumber(ui.detail:GetStringHeight()) or 300) + 10))
  ui.current = chosen
  if chosen and chosen.receipt then ui.copy:Enable() else ui.copy:Disable() end
end

function B.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "BatchwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(680, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "BatchwiseFrame")
  ui.rows = {}
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Batchwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -10); ui.header:SetWidth(530); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "BatchwiseListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -44); scroll:SetSize(216, 324)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(216, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "BatchwiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 256, -44); dscroll:SetSize(390, 324)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(390, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(384); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  ui.copy = button(ui, "Copy ticket text", 120, function()
    local c = ui.current
    -- The list may have changed since the click: act on the receipt with this ID, not on a row number.
    local rc = c and c.receipt and B.FindReceipt(c.receipt.id)
    if rc then B.ShowTicket(rc) end
  end)
  ui.copy:SetPoint("BOTTOMLEFT", 12, 12)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.copy, "RIGHT", 10, 0); help:SetWidth(520); help:SetJustifyH("LEFT")
  help:SetText(GREY .. B.CmdText("! = a craft gave no item or materials vanished, ~ = stopped early. /bw help for options. Batchwise never crafts for you.") .. "|r")
  ui:SetScript("OnShow", B.Refresh)
  return ui
end

function B.Show()
  if B.Paused() then B.say("paused - /bw on to resume"); return end
  if B.InCombat() then B.say("the window opens after combat."); return end
  B.BuildUI()
  ui:Show(); B.Refresh()
end
function B.Toggle()
  B.BuildUI()
  if ui:IsShown() then ui:Hide() else B.Show() end
end

-- Copy box ------------------------------------------------------------------------------------------------------------------
function B.BuildCopy()
  if copy then return copy end
  copy = CreateFrame("Frame", "BatchwiseCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  copy:SetSize(580, 300)
  copy:SetPoint("CENTER", 0, 0)
  copy:SetFrameStrata("FULLSCREEN_DIALOG")
  movable(copy); backdrop(copy)
  copy:Hide()
  tinsert(UISpecialFrames, "BatchwiseCopy")
  local title = copy:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Batchwise ticket text: Ctrl+A, Ctrl+C to copy")
  local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "BatchwiseCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(530, 250)
  copy.edit = CreateFrame("EditBox", nil, scroll)
  copy.edit:SetMultiLine(true); copy.edit:SetAutoFocus(false); copy.edit:SetFontObject(GameFontHighlightSmall)
  copy.edit:SetWidth(520)
  copy.edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  scroll:SetScrollChild(copy.edit)
  return copy
end

function B.ShowTicket(rc)
  if B.InCombat() then B.say("the ticket text opens after combat."); return true end
  B.BuildCopy()
  copy.edit:SetText(B.TicketText(rc))
  copy:Show()
  copy.edit:SetFocus(); copy.edit:HighlightText()
  return true
end

-- Combat and pause ------------------------------------------------------------------------------------------------------------
-- A fight: the panels that open by themselves step aside (the batch stops anyway); a window you opened stays open.
function B.HideForCombat()
  if panel and panel:IsShown() then
    local b = panel.b
    panel.b = nil          -- hidden by the fight, not by you: the result may show again after combat
    panel:Hide()
    panel.b = b
  end
  if strip then strip:Hide() end
  if copy then copy:Hide() end
end

function B.HideAll()
  if panel then panel.b = nil; panel.rc = nil; panel:Hide() end
  if strip then strip:Hide() end
  if ui then ui:Hide() end
  if copy then copy:Hide() end
end

B.OnChange(function(what)
  if what == "start" then
    local b = B.session.batch
    if b then B.ShowProgress(b) end
  elseif what == "progress" or what == "ending" then
    if panel and panel:IsShown() and panel.b and not panel.rc then B.UpdatePanel() end
  elseif what == "discard" then
    if panel and panel:IsShown() and panel.b and not panel.b.sample and not panel.rc then panel.b = nil; panel:Hide() end
  elseif what == "strip" then
    if B.db.opts.strip then B.session.stripClosed = nil end
  end
  if what == "close" then
    if strip then strip:Hide() end
  else
    B.UpdateStrip()
  end
  B.Refresh()
end)
