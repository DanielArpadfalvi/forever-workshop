-- Trainward windows: the train card, the /trains window and the report box.
-- Every window has a close button and closes on Esc. Nothing opens in combat; the card hides when a fight starts.
-- A card you close stays closed for the trains it showed; a new train brings it back. The /trains window is
-- redrawn only while it is open.
local W = Trainward
local card, ui, report
local GREY, WHITE, RED, YELLOW, ORANGE = "|cff909090", "|cffffffff", "|cffff7060", "|cffffd060", "|cffd08040"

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

local function window(name, w, h, strata)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  f:SetFrameStrata(strata or "DIALOG")
  movable(f); backdrop(f)
  f:Hide()
  tinsert(UISpecialFrames, name)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10); f.title:SetWidth(w - 50); f.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  f.close = close
  return f
end

local function fit(f, fs, minH, extra)
  local h = (fs.GetStringHeight and tonumber(fs:GetStringHeight())) or 80
  f:SetHeight(math.max(minH, h + extra))
end

-- Train card ---------------------------------------------------------------------------------------------------------------
local hiding = false
local function hideCard()
  if card and card:IsShown() then hiding = true; card:Hide(); hiding = false end
end

function W.ShowAlert(list, sample)
  if not card or W.InCombat() then return end
  if not sample and (W.Paused() or not W.db.opts.alert) then return end
  card.keys = {}
  if not sample then for _, tr in ipairs(list) do card.keys[#card.keys + 1] = tr.key end end
  card.sample = sample == true
  card.title:SetText(sample and "Trainward: sample card" or "Train nearby")
  local text = ORANGE .. W.AlertText(list) .. "|r"
  text = text .. "\n" .. GREY .. (sample and "This is only a sample. /trains alert off hides real cards."
    or "Step away from their path, or get ready. Esc closes.") .. "|r"
  card.text:SetText(text)
  fit(card, card.text, 70, 40)
  if not card:IsShown() then card:Show() end
  W.session.alertShown = true
end

function W.HideAlert()
  hideCard()
  W.session.alertShown = false
end

-- Closing the card by hand (X or Esc) keeps it closed for the trains it showed.
local function onCardHide()
  if hiding or not card then return end
  -- OnHide also fires when UIParent hides (Alt+Z, a cinematic): the card is still "shown" then, and that is no choice
  if card:IsShown() then return end
  if not card.sample then
    for _, key in ipairs(card.keys or {}) do W.session.dismissed[key] = true end
  end
  W.session.alertShown = false
end

-- /trains window -------------------------------------------------------------------------------------------------------------
function W.WindowText()
  local db = W.db
  local out = {}
  out[#out + 1] = YELLOW .. W.StatusLine() .. ".|r"
  out[#out + 1] = ""
  if #db.log == 0 then
    out[#out + 1] = GREY .. "No incidents yet. When a fight starts while a train is in view or a few seconds after it, it is logged here.|r"
  else
    out[#out + 1] = WHITE .. "Incidents (latest first):|r"
    for i = 1, math.min(12, #db.log) do
      local inc = db.log[i]
      local hit = inc.trains[1] and (inc.trains[1].hits or 0) > 0
      out[#out + 1] = (hit and RED or GREY) .. W.LogLine(i) .. "|r"
    end
    if #db.log > 12 then out[#out + 1] = GREY .. "...and " .. W.plural(#db.log - 12, "older incident") .. " (/trains log, /trains report <n>)|r" end
  end
  local list = {}
  for key, r in pairs(db.runners) do if (r.seen or 0) > 0 or (r.fights or 0) > 0 then list[#list + 1] = { key = key, r = r } end end
  table.sort(list, function(a, b)
    if (a.r.fights or 0) ~= (b.r.fights or 0) then return (a.r.fights or 0) > (b.r.fights or 0) end
    if (a.r.seen or 0) ~= (b.r.seen or 0) then return (a.r.seen or 0) > (b.r.seen or 0) end
    return a.key < b.key
  end)
  if #list > 0 then
    out[#out + 1] = ""
    out[#out + 1] = WHITE .. "Players seen with trains:|r"
    for i, e in ipairs(list) do
      if i > 6 then break end
      out[#out + 1] = GREY .. (e.r.name or e.key) .. ": " .. W.RunnerLine(e.key) .. "|r"
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Trainward reads nameplates out of combat only. A logged fight is not proof that anyone meant it.|r"
  return table.concat(out, "\n")
end

local function render()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(W.WindowText())
  fit(ui, ui.text, 160, 80)
end

function W.Changed() render() end

function W.Toggle()
  if not ui then return end
  if ui:IsShown() then ui:Hide(); return end
  if W.InCombat() then return end
  ui:Show()
  render()
end

-- Report box -------------------------------------------------------------------------------------------------------------------
function W.ShowReport(text)
  if not report or W.InCombat() or type(text) ~= "string" then return end
  report.edit:SetText(text)
  report:Show()
  report.edit:SetFocus()
  report.edit:HighlightText()
end

function W.HideForCombat()
  hideCard()
  if ui and ui:IsShown() then ui:Hide() end
  if report and report:IsShown() then report:Hide() end
end

function W.HideAll() W.HideForCombat(); W.session.alertShown = false end

function W.InitUI()
  card = window("TrainwardAlert", 330, 90, "HIGH")
  card:SetPoint("TOP", UIParent, "TOP", 0, -140)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  card.text:SetPoint("TOPLEFT", 12, -30); card.text:SetWidth(306); card.text:SetJustifyH("LEFT"); card.text:SetJustifyV("TOP")
  card:SetScript("OnHide", onCardHide)
  W.card = card

  ui = window("TrainwardFrame", 460, 260)
  ui:SetPoint("CENTER")
  ui.title:SetText("Trainward " .. W.VERSION)
  ui.text = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 12, -32); ui.text:SetWidth(436); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  ui.reportBtn = button(ui, "Report latest", 120, function()
    if #W.db.log > 0 then W.ShowReport(W.ReportText(1)) end
  end)
  ui.reportBtn:SetPoint("BOTTOMLEFT", 12, 10)
  ui.closeBtn = button(ui, "Close", 80, function() ui:Hide() end)
  ui.closeBtn:SetPoint("BOTTOMRIGHT", -12, 10)
  W.ui = ui

  report = window("TrainwardReport", 480, 300)
  report:SetPoint("CENTER", 0, 40)
  report.title:SetText("Trainward report - Ctrl+C to copy")
  local scroll = CreateFrame("ScrollFrame", "TrainwardReportScroll", report, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -32); scroll:SetPoint("BOTTOMRIGHT", -30, 12)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true); edit:SetFontObject("ChatFontNormal"); edit:SetWidth(430)
  edit:SetAutoFocus(false)
  edit:SetScript("OnEscapePressed", function() report:Hide() end)
  scroll:SetScrollChild(edit)
  report.edit = edit
  W.report = report
end
