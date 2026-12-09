-- Oddsbook window: your sources on the left, the chosen one on the right (then vs now, first hour vs later, expected
-- rate, dry streaks, yield). A copy box holds the plain report for a forum post or a ticket.
-- Both windows have a close button and close on Esc. Nothing opens by itself; the window is redrawn only while it is
-- open, at most twice a second after new loot, and never runs a timer while closed.
local O = Oddsbook
local ui, copy
local ROWS = 16
local C = O.C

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
local function button(parent, text, w)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 70, 20)
  b:SetText(text)
  return b
end

O.ui = { sel = nil, offset = 0, filter = nil }
local state = O.ui

-- The rows for the list (pure, so tests can read it).
function O.ListRows()
  local list = O.ListSources(state.filter)
  if state.offset > math.max(0, #list - ROWS) then state.offset = math.max(0, #list - ROWS) end
  if state.offset < 0 then state.offset = 0 end
  local rows = {}
  for i = 1, ROWS do
    local e = list[i + state.offset]
    if e then rows[i] = { key = e.key, text = e.label .. C.GREY .. "  " .. e.n .. "|r", selected = e.key == state.sel } end
  end
  return rows, #list
end

-- Keeps a valid selection: the newest source when none (or a forgotten one) is chosen.
function O.EnsureSel()
  if not state.sel or not O.Source(state.sel) then
    local first = O.ListSources(state.filter)[1]
    state.sel = first and first.key or nil
  end
  return state.sel
end

function O.BodyText()
  O.EnsureSel()
  if not state.sel then
    return C.GREY .. "Nothing recorded yet. Loot a few corpses, nodes or fish and Oddsbook starts counting.\n\n" ..
      "It answers one question: is this bad luck, or did the drop rate change? Pick the day to split at with the " ..
      "buttons above (or /odds since 12-08), and tell it the rate a guide gives with /odds expect <item> <percent>.|r"
  end
  return table.concat(O.DetailLines(state.sel), "\n")
end

function O.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "OddsbookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(760, 460)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "OddsbookFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Oddsbook " .. C.GREY .. "- bad luck, or did the drop rate change?|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.close = close

  -- search
  local search = CreateFrame("EditBox", "OddsbookSearch", ui, "InputBoxTemplate")
  search:SetSize(196, 20); search:SetPoint("TOPLEFT", 18, -34); search:SetAutoFocus(false)
  search:SetScript("OnTextChanged", function(self)
    local t = self:GetText()
    state.filter = (type(t) == "string" and t ~= "") and t or nil
    state.offset = 0
    O.Render()
  end)
  search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  ui.search = search

  -- source list
  ui.rows = {}
  for i = 1, ROWS do
    local b = CreateFrame("Button", nil, ui)
    b:SetSize(210, 22)
    b:SetPoint("TOPLEFT", 12, -58 - (i - 1) * 22)
    b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    b.text:SetPoint("LEFT", 4, 0); b.text:SetWidth(204); b.text:SetJustifyH("LEFT")
    b.hl = b:CreateTexture(nil, "BACKGROUND")
    b.hl:SetAllPoints(); b.hl:SetColorTexture(0.85, 0.65, 0.3, 0.25); b.hl:Hide()
    b:SetScript("OnClick", function(self)
      if self.key then state.sel = self.key; O.Render() end
    end)
    ui.rows[i] = b
  end
  ui:EnableMouseWheel(true)
  ui:SetScript("OnMouseWheel", function(_, delta)
    state.offset = state.offset - (tonumber(delta) or 0) * 3
    O.Render()
  end)

  -- period buttons
  local periods = { { "today", "Today" }, { "3d", "3 days" }, { "7d", "7 days" } }
  ui.periods = {}
  for i, p in ipairs(periods) do
    local b = button(ui, p[2], 62)
    b:SetPoint("TOPLEFT", 236 + (i - 1) * 66, -32)
    b:SetScript("OnClick", function()
      O.db.opts.since = p[1]
      O.Changed("opts")
    end)
    ui.periods[i] = b
  end
  ui.since = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.since:SetPoint("LEFT", ui.periods[#periods], "RIGHT", 8, 0)
  ui.report = button(ui, "Copy report", 96)
  ui.report:SetPoint("TOPRIGHT", -34, -32)
  ui.report:SetScript("OnClick", function()
    if state.sel and O.Source(state.sel) then O.ShowCopy(O.Report(state.sel)) end
  end)

  -- detail
  local scroll = CreateFrame("ScrollFrame", "OddsbookScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 236, -60); scroll:SetPoint("BOTTOMRIGHT", -32, 14)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(490, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(490); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui:SetScript("OnShow", function() O.Render() end)
  return ui
end

-- Redraw only while the window is open.
function O.Render()
  if not ui or not ui:IsShown() then return false end
  O.EnsureSel()
  local rows, total = O.ListRows()
  for i, b in ipairs(ui.rows) do
    local r = rows[i]
    b.key = r and r.key or nil
    b.text:SetText(r and r.text or "")
    if r and r.selected then b.hl:Show() else b.hl:Hide() end
  end
  ui.since:SetText(C.GREY .. "now = since " .. O.SinceLabel() .. "|r")
  ui.body:SetText(O.BodyText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  state.total = total
  return true
end

-- Several loots in a row redraw once.
function O.RenderSoon()
  if not ui or not ui:IsShown() or state.pending then return false end
  state.pending = true
  local after = C_Timer and C_Timer.After
  if not after then state.pending = nil; return O.Render() end
  after(0.5, function() state.pending = nil; O.Render() end)
  return true
end

function O.Toggle()
  O.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end
function O.Open(key)
  O.BuildUI()
  state.sel = key
  state.filter = nil
  if ui.search then ui.search:SetText("") end
  state.filter = nil
  -- scroll the list so the chosen source is visible
  local list = O.ListSources(nil)
  for i, e in ipairs(list) do if e.key == key then state.offset = math.max(0, i - ROWS) end end
  if ui:IsShown() then O.Render() else ui:Show() end
end
function O.WindowShown() return ui ~= nil and ui:IsShown() end

-- Copy box: a plain text report, selected so Ctrl+C copies it.
function O.ShowCopy(text)
  if not text then return false end
  if not copy then
    copy = CreateFrame("Frame", "OddsbookCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    copy:SetSize(560, 320)
    copy:SetPoint("CENTER", 0, 0)
    copy:SetFrameStrata("DIALOG")
    movable(copy); backdrop(copy)
    tinsert(UISpecialFrames, "OddsbookCopy")
    copy.title = copy:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    copy.title:SetPoint("TOPLEFT", 12, -10)
    copy.title:SetText("Oddsbook report " .. C.GREY .. "- Ctrl+C to copy|r")
    local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
    copy.close = close
    local scroll = CreateFrame("ScrollFrame", "OddsbookCopyScroll", copy, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -32); scroll:SetPoint("BOTTOMRIGHT", -32, 12)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true); box:SetAutoFocus(true); box:SetFontObject("ChatFontNormal"); box:SetWidth(500)
    box:SetScript("OnEscapePressed", function() copy:Hide() end)
    scroll:SetScrollChild(box)
    copy.box = box
  end
  copy.box:SetText(text)
  copy.box:HighlightText()
  copy:Show()
  return true
end
function O.CopyShown() return copy ~= nil and copy:IsShown() end

function O.HideAll()
  if ui then ui:Hide() end
  if copy then copy:Hide() end
end

function O.InitUI()
  if O.uiReady then return end
  O.uiReady = true
  O.OnChange(function(what)
    if what == "opts" then O.Render() else O.RenderSoon() end
  end)
end
