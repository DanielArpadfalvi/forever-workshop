-- Deedbook windows: the record (tabs: Addons, Log, Blocked) and a copy box for the report.
-- Both have a close button and close on Esc. Nothing opens by itself.
local D = Deedbook
local ui, copy
local ROWS, ROW_H = 16, 18
local GREY, WHITE, RED, YELLOW, BLUE, GREEN = "|cff909090", "|cffffffff", "|cffff6050", "|cffffd060", "|cff9fc0e0", "|cff60d060"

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

local function shown(f) return f ~= nil and f:IsShown() and true or false end
function D.IsOpen() return shown(ui) end
function D.OwnBox(f) return copy ~= nil and f ~= nil and f == copy.edit end

-- What a row shows ---------------------------------------------------------------------------------------------------------------
local RISK_COLOR = { high = RED, watch = YELLOW, ok = GREY }

function D.LogRowText(e, names)
  local c = RISK_COLOR[e.risk] or GREY
  local mark = e.risk == "high" and "! " or (e.risk == "watch" and "? " or "  ")
  return c .. mark .. "|r" .. GREY .. D.stamp(e.t) .. "|r  " .. WHITE .. (e.addon or "?") .. "|r" .. (e.via and (GREY .. " via " .. e.via .. "|r") or "")
    .. "  " .. c .. D.Describe(e, names) .. "|r" .. GREY .. " - " .. D.TriggerText(e) .. "|r"
end

function D.AddonRowText(r)
  local c = r.high > 0 and RED or (r.auto > 0 and YELLOW or WHITE)
  return c .. r.addon .. "|r" .. (r.via and (GREY .. " (via " .. r.via .. ")|r") or "") .. GREY .. "  " .. D.SummaryLine(r) .. "|r"
end

function D.BlockedRowText(b)
  return WHITE .. b.addon .. "|r" .. GREY .. " -> " .. "|r" .. b.fn .. "()" .. GREY .. ": " .. D.plural(b.n, "time") .. " ("
    .. b.kind .. "), last " .. D.stamp(b.last) .. "|r"
end

-- The rows for the current tab: { text, key, data } (key: what a click selects).
function D.Rows(state)
  local out = {}
  local names = D.db and D.db.opts.names
  if state.tab == "addons" then
    for _, r in ipairs(D.Summary()) do out[#out + 1] = { text = D.AddonRowText(r), key = r.addon, data = r } end
  elseif state.tab == "blocked" then
    for _, b in ipairs(D.BlockedList()) do out[#out + 1] = { text = D.BlockedRowText(b), key = b.addon, data = b } end
  else
    local list = state.sample or D.Filtered({ addon = state.addon, auto = state.auto, flagged = state.flagged })
    for _, e in ipairs(list) do out[#out + 1] = { text = D.LogRowText(e, names or e.sample), key = e.addon, data = e, id = e.id } end
  end
  return out
end

-- Window -----------------------------------------------------------------------------------------------------------------------
D.view = { tab = "addons", offset = 0, addon = nil, auto = false, flagged = false, sample = nil }

local function setTab(tab)
  D.view.tab, D.view.offset = tab, 0
  if tab ~= "log" then D.view.sample = nil end
  D.Render()
end
D.SetTab = setTab

function D.SelectAddon(name)
  local v = D.view
  v.sample = nil
  v.addon = name
  v.tab, v.offset = "log", 0
  D.Render()
end

function D.Scroll(delta)
  local v = D.view
  local n = #D.Rows(v)
  v.offset = math.max(0, math.min(math.max(0, n - ROWS), v.offset + delta))
  D.Render()
end

local function rowButton(i)
  local r = CreateFrame("Button", nil, ui.list)
  r:SetSize(592, ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(588); r.text:SetJustifyH("LEFT")
  if r.text.SetWordWrap then r.text:SetWordWrap(false) end
  r:SetScript("OnClick", function(self)
    local row = self.row
    if not row then return end
    if D.view.tab == "addons" or D.view.tab == "blocked" then D.SelectAddon(row.key) end
  end)
  r:SetScript("OnEnter", function(self)
    local row = self.row
    if not (row and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    if D.view.tab == "log" then
      local e = row.data
      GameTooltip:AddLine(D.EntryLine(e, (D.db and D.db.opts.names) or e.sample), 1, 1, 1, true)
      if e.sure == false then GameTooltip:AddLine("The caller was shared library code or a script: the addon named may only host it.", 0.6, 0.6, 0.6, true) end
    elseif D.view.tab == "addons" then
      GameTooltip:AddLine(row.key, 1, 1, 1)
      GameTooltip:AddLine(D.SummaryLine(row.data), 0.8, 0.8, 0.8, true)
      local pf = {}
      for p, n in pairs(row.data.prefixes or {}) do pf[#pf + 1] = p .. " (" .. n .. ")" end
      table.sort(pf)
      if #pf > 0 then GameTooltip:AddLine("Addon message prefixes: " .. table.concat(pf, ", "), 0.6, 0.6, 0.6, true) end
      GameTooltip:AddLine("Click: this addon's records.", 0.6, 0.8, 1)
    else
      GameTooltip:AddLine("The game names the addon it blames; with shared code the blame can be wrong.", 0.8, 0.8, 0.8, true)
    end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  return r
end

function D.Build()
  if ui then return ui end
  ui = window("DeedbookFrame", 620, 470)
  ui:SetPoint("CENTER", 0, 40)
  ui.title:SetText("Deedbook: what your addons did in your name")
  ui.status = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.status:SetPoint("TOPLEFT", 12, -28); ui.status:SetWidth(596); ui.status:SetJustifyH("LEFT")
  ui.tabs = {}
  local prev
  for _, t in ipairs({ { "addons", "Addons" }, { "log", "Log" }, { "blocked", "Blocked" } }) do
    local tab = t[1]
    local b = button(ui, t[2], 80, function() setTab(tab) end)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 10, -46) end
    ui.tabs[tab] = b
    prev = b
  end
  ui.auto = button(ui, "On their own", 104, function() D.view.auto = not D.view.auto; D.view.offset = 0; D.Render() end)
  ui.auto:SetPoint("LEFT", prev, "RIGHT", 16, 0)
  ui.flagged = button(ui, "Flagged", 80, function() D.view.flagged = not D.view.flagged; D.view.offset = 0; D.Render() end)
  ui.flagged:SetPoint("LEFT", ui.auto, "RIGHT", 4, 0)
  ui.allAddons = button(ui, "All addons", 96, function() D.view.addon = nil; D.view.sample = nil; D.view.offset = 0; D.Render() end)
  ui.allAddons:SetPoint("LEFT", ui.flagged, "RIGHT", 4, 0)
  ui.heading = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ui.heading:SetPoint("TOPLEFT", 12, -72); ui.heading:SetWidth(596); ui.heading:SetJustifyH("LEFT")
  ui.list = CreateFrame("Frame", nil, ui)
  ui.list:SetPoint("TOPLEFT", 12, -88); ui.list:SetSize(592, ROWS * ROW_H)
  ui.list:EnableMouseWheel(true)
  ui.list:SetScript("OnMouseWheel", function(_, delta) D.Scroll(-delta * 3) end)
  ui.rows = {}
  for i = 1, ROWS do ui.rows[i] = rowButton(i) end
  ui.empty = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.empty:SetPoint("TOPLEFT", 4, -4); ui.empty:SetWidth(584); ui.empty:SetJustifyH("LEFT")
  ui.up = button(ui, "Up", 44, function() D.Scroll(-ROWS) end)
  ui.up:SetPoint("BOTTOMRIGHT", -10, 36)
  ui.down = button(ui, "Down", 50, function() D.Scroll(ROWS) end)
  ui.down:SetPoint("RIGHT", ui.up, "LEFT", -4, 0)
  ui.page = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.page:SetPoint("RIGHT", ui.down, "LEFT", -8, 0)
  ui.report = button(ui, "Copy report", 100, function() D.ShowReport(D.ReportText(false)) end)
  ui.report:SetPoint("BOTTOMLEFT", 10, 10)
  ui.trust = button(ui, "Trust", 120, function()
    local a = D.view.addon
    if not a then return end
    D.Slash((D.Trusted(a) and "untrust " or "trust ") .. a)
  end)
  ui.trust:SetPoint("LEFT", ui.report, "RIGHT", 4, 0)
  ui.disable = button(ui, "Turn off", 200, function()
    local a = D.view.addon
    if not a then return end
    D.ArmDisable(a)
    if D.Armed(a) and C_Timer and C_Timer.After then C_Timer.After(D.ARM_WINDOW + 0.1, function() D.Render() end) end
    D.Render()
  end)
  ui.disable:SetPoint("LEFT", ui.trust, "RIGHT", 4, 0)
  ui.reload = button(ui, "Reload", 70, function() D.Reload() end)
  ui.reload:SetPoint("LEFT", ui.disable, "RIGHT", 4, 0)
  ui.note = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.note:SetPoint("BOTTOMLEFT", 12, 38); ui.note:SetWidth(440); ui.note:SetJustifyH("LEFT")
  ui:SetScript("OnHide", function() D.view.sample = nil; if GameTooltip then GameTooltip:Hide() end end)
  return ui
end

local function onOffText(label, on) return (on and (GREEN .. "[x] ") or (GREY .. "[ ] ")) .. label .. "|r" end

function D.Render()
  if not shown(ui) or not D.me then return end
  local v = D.view
  ui.status:SetText(GREY .. D.StatusLine() .. "|r")
  for tab, b in pairs(ui.tabs) do
    if tab == v.tab then b:Disable() else b:Enable() end
  end
  local isLog = v.tab == "log"
  ui.auto:SetShown(isLog); ui.flagged:SetShown(isLog); ui.allAddons:SetShown(isLog and (v.addon ~= nil or v.sample ~= nil))
  ui.auto:SetText(onOffText("On their own", v.auto))
  ui.flagged:SetText(onOffText("Flagged", v.flagged))
  -- A selected addon that is gone from the record (cleared) is dropped, so the buttons never act on a stale name.
  -- (Checked against the record and one name lookup, not by listing every installed addon on each redraw.)
  if v.addon and not v.sample then
    local still = D.AddonExists(v.addon) ~= nil
    if not still then for _, r in ipairs(D.Summary()) do if r.addon == v.addon then still = true; break end end end
    if not still then v.addon = nil end
  end
  local heading
  if v.sample then heading = YELLOW .. D.CmdText("Sample records (/deeds test): nothing here is stored.") .. "|r"
  elseif v.tab == "addons" then heading = "Each addon that did something in your name. Click one for its records."
  elseif v.tab == "blocked" then heading = "Actions the game blocked, and the addon it blamed."
  else heading = (v.addon and ("Records of " .. WHITE .. v.addon .. "|r") or "All records") .. " (newest first). "
    .. RED .. "!|r flagged  " .. YELLOW .. "?|r worth a look" end
  ui.heading:SetText(heading)
  local rows = D.Rows(v)
  local n = #rows
  if v.offset > math.max(0, n - ROWS) then v.offset = math.max(0, n - ROWS) end
  for i = 1, ROWS do
    local r = ui.rows[i]
    local row = rows[v.offset + i]
    r.row = row
    if row then r.text:SetText(row.text); r:Show() else r.text:SetText(""); r:Hide() end
  end
  if n == 0 then
    ui.empty:SetText(v.tab == "blocked" and "The game has not blocked any addon action." or
      (v.tab == "addons" and "No addon has done anything in your name yet." or "Nothing matches."))
    ui.empty:Show()
  else ui.empty:Hide() end
  ui.page:SetText(n > 0 and ((v.offset + 1) .. "-" .. math.min(n, v.offset + ROWS) .. " of " .. n) or "")
  if v.offset > 0 then ui.up:Enable() else ui.up:Disable() end
  if v.offset + ROWS < n then ui.down:Enable() else ui.down:Disable() end
  local a = (not v.sample) and v.addon or nil
  local canOff = a and D.CanDisable(a)
  ui.trust:SetShown(a ~= nil)
  ui.disable:SetShown(canOff and true or false)
  if a then ui.trust:SetText(D.Trusted(a) and "Untrust" or "Trust (no notes)") end
  if canOff then
    if D.session.disabled[a] then ui.disable:SetText("Off after reload"); ui.disable:Disable()
    elseif D.Armed(a) then ui.disable:SetText("Press again: turn off"); ui.disable:Enable()
    else ui.disable:SetText("Turn off " .. a); ui.disable:Enable() end
    if D.InCombat() then ui.disable:Disable() end
  end
  local any = next(D.session.disabled) ~= nil
  ui.reload:SetShown(any)
  ui.note:SetText(any and (YELLOW .. "Reload to apply: " .. "|r" .. (function()
    local l = {}
    for k in pairs(D.session.disabled) do l[#l + 1] = k end
    table.sort(l)
    return table.concat(l, ", ")
  end)()) or "")
end

function D.Show()
  D.Build()
  ui:Show()
  D.Render()
  return true
end

function D.Toggle()
  if shown(ui) then ui:Hide() else D.Show() end
end

function D.ShowSample()
  D.Build()
  D.view.sample = D.Sample()
  D.view.tab, D.view.offset = "log", 0
  ui:Show()
  D.Render()
  return true
end

-- Copy box -------------------------------------------------------------------------------------------------------------------
function D.BuildCopy()
  if copy then return copy end
  copy = window("DeedbookCopy", 620, 360, "FULLSCREEN_DIALOG")
  copy:SetPoint("CENTER", 0, 0)
  copy.title:SetText("Deedbook report: Ctrl+A, Ctrl+C to copy")
  local scroll = CreateFrame("ScrollFrame", "DeedbookCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(570, 310)
  copy.edit = CreateFrame("EditBox", nil, scroll)
  copy.edit:SetMultiLine(true); copy.edit:SetAutoFocus(false); copy.edit:SetFontObject(GameFontHighlightSmall)
  copy.edit:SetWidth(560)
  copy.edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  scroll:SetScrollChild(copy.edit)
  return copy
end

function D.ShowReport(text)
  D.BuildCopy()
  copy.edit:SetText(text)
  copy:Show()
  copy.edit:SetFocus(); copy.edit:HighlightText()
  return true
end

function D.HideAll()
  if ui then ui:Hide() end
  if copy then copy:Hide() end
end
