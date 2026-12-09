-- Loadward window, copy box and the reminder next to the auction house, vendor and mailbox.
-- The window opens only when you ask (/ldw). The reminder shows itself when one of those windows opens and a loaded
-- addon was turned on, added or updated recently (/ldw auto off turns that off); closing it keeps it closed for the
-- rest of the session, and "Got it" confirms the list. Every frame has a close button and closes on Esc, nothing opens
-- in combat (the reminder hides when combat starts), and frames are only redrawn while shown. No timers.
local L = Loadward
local ui, panel, copy
local GREY, WHITE, RED, GREEN, YELLOW, GOLD = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cffd8b060"
-- The money marker is only a guess from words in the addon's own name, title or notes; every view that shows it says so.
L.HINT_NOTE = "\"May buy, sell or send\" is only a hint from words in the addon's own name or notes, not a finding."
function L.AnyHint(rows)
  for _, r in ipairs(rows or {}) do if r.money and L.RISK[r.kind] then return true end end
  return false
end
L.KIND_COLOR = { on = RED, new = YELLOW, fails = RED, updated = WHITE, newoff = GREY, off = GREY, removed = GREY }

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
  b:SetSize(w or 110, 22)
  b:SetText(text)
  return b
end

-- Text ------------------------------------------------------------------------------------------------------------------------
local function rowLine(row)
  local c = L.KIND_COLOR[row.kind] or WHITE
  local s = c .. L.KIND_LABEL[row.kind] .. "|r  " .. WHITE .. row.title .. "|r"
  if row.title ~= row.name then s = s .. GREY .. " (" .. row.name .. ")|r" end
  if row.from and row.to and row.from ~= row.to then s = s .. "  " .. GREY .. row.from .. " -> |r" .. row.to
  elseif row.kind == "removed" and row.from then s = s .. "  " .. GREY .. row.from .. "|r"
  elseif row.to then s = s .. "  " .. GREY .. row.to .. "|r" end
  if row.kind == "on" then s = s .. GREY .. "  was off on this character|r" end
  if row.note then s = s .. "  " .. RED .. row.note .. "|r" end
  if row.money and L.RISK[row.kind] then s = s .. "  " .. GOLD .. "[may buy, sell or send]|r" end
  if row.first then s = s .. GREY .. "  - noticed " .. L.DateText(row.first) .. "|r" end
  return s
end
L.RowLine = rowLine

function L.WindowText()
  local s = L.session
  local out = { WHITE .. L.SummaryLine() .. "|r" }
  local from, to = L.ClientChanged(s.base, s.scan)
  if from then out[#out + 1] = YELLOW .. "The game client changed: " .. from .. " -> " .. to .. "|r" .. GREY .. " (addons can behave differently after a client patch)|r" end
  local rows = s.rows or {}
  local lastKind
  for i, row in ipairs(rows) do
    if i > 200 then out[#out + 1] = GREY .. "   " .. (#rows - 200) .. " more: /ldw copy|r"; break end
    if row.kind ~= lastKind then
      out[#out + 1] = ""
      lastKind = row.kind
    end
    out[#out + 1] = "   " .. rowLine(row)
  end
  out[#out + 1] = ""
  if #rows > 0 then
    out[#out + 1] = GREY .. "Turned on and new addons run as soon as they load. If you did not expect one, check its settings before you buy, sell or mail anything, or turn it off in the AddOns list.|r"
    if L.AnyHint(rows) then out[#out + 1] = GREY .. L.HINT_NOTE .. "|r" end
    out[#out + 1] = GREY .. "\"Got it\" makes this list the new starting point for this character.|r"
  end
  out[#out + 1] = GREY .. "Loadward only reads the addon list: it never turns an addon on or off.|r"
  return table.concat(out, "\n")
end

function L.HistoryText()
  local lines = L.HistoryLines(100)
  if #lines == 0 then return GREY .. "No changes recorded yet. Changes are recorded the first time Loadward notices them.|r" end
  local out = { WHITE .. "Recent changes, all characters (newest first)|r", "" }
  for _, l in ipairs(lines) do out[#out + 1] = "   " .. l end
  return table.concat(out, "\n")
end

function L.PanelText(rows)
  local out = {}
  local s = L.session
  local since = s.base and L.DateText(s.base.at) or "?"
  out[#out + 1] = WHITE .. "Addons changed since " .. since .. ":|r"
  for i, row in ipairs(rows) do
    if i > L.PANEL_ROWS then out[#out + 1] = GREY .. "   and " .. (#rows - L.PANEL_ROWS) .. " more: /ldw|r"; break end
    local c = L.KIND_COLOR[row.kind] or WHITE
    local line = "   " .. c .. L.KIND_LABEL[row.kind] .. "|r " .. row.title
    if row.kind == "updated" and row.to then line = line .. GREY .. " " .. row.to .. "|r" end
    if row.money then line = line .. " " .. GOLD .. "[may buy, sell or send]|r" end
    out[#out + 1] = line
  end
  out[#out + 1] = GREY .. "Check their settings before you buy, sell or mail anything.|r"
  if L.AnyHint(rows) then out[#out + 1] = GREY .. L.HINT_NOTE .. "|r" end
  return table.concat(out, "\n")
end

-- Window ---------------------------------------------------------------------------------------------------------------------
function L.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "LoadwardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(560, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "LoadwardFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Loadward " .. GOLD .. "- what changed in your addons|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "LoadwardScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(510, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(510); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.seen = button(ui, "Got it", 100)
  ui.seen:SetPoint("BOTTOMLEFT", 12, 12)
  ui.seen:SetScript("OnClick", function()
    local ok, why = L.MarkSeen()
    if not ok then L.say("not done: " .. tostring(why) .. ".") end
  end)
  ui.hist = button(ui, "History", 100)
  ui.hist:SetPoint("LEFT", ui.seen, "RIGHT", 8, 0)
  ui.hist:SetScript("OnClick", function() ui.mode = (ui.mode == "history") and "changes" or "history"; L.Render() end)
  ui.copy = button(ui, "Copy as text", 110)
  ui.copy:SetPoint("LEFT", ui.hist, "RIGHT", 8, 0)
  ui.copy:SetScript("OnClick", function() L.ShowCopy() end)
  ui.mode = "changes"
  ui:SetScript("OnShow", function() L.Render() end)
  return ui
end

function L.IsShown() return ui ~= nil and ui:IsShown() and true or false end

function L.Render()
  if not ui or not ui:IsShown() then return false end
  local history = ui.mode == "history"
  ui.body:SetText(history and L.HistoryText() or L.WindowText())
  ui.hist:SetText(history and "Changes" or "History")
  local rows = L.session.rows
  if ui.seen.SetEnabled then ui.seen:SetEnabled(not history and rows ~= nil and #rows > 0) end
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function L.Toggle()
  if L.InCombat() and not L.IsShown() then L.say("after combat."); return end
  L.BuildUI()
  if ui:IsShown() then ui:Hide() else ui.mode = "changes"; ui:Show() end
end

-- Copy box ----------------------------------------------------------------------------------------------------------------------
function L.BuildCopy()
  if copy then return copy end
  copy = CreateFrame("Frame", "LoadwardCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  copy:SetSize(480, 300)
  copy:SetPoint("CENTER", 0, 0)
  copy:SetFrameStrata("DIALOG")
  movable(copy); backdrop(copy)
  copy:Hide()
  tinsert(UISpecialFrames, "LoadwardCopy")
  local t = copy:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t:SetPoint("TOPLEFT", 10, -8)
  t:SetText("Loadward - press Ctrl+C to copy")
  local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "LoadwardCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -28); scroll:SetPoint("BOTTOMRIGHT", -30, 10)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true); edit:SetAutoFocus(false); edit:SetFontObject("GameFontHighlightSmall"); edit:SetWidth(430)
  edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  -- the text is for copying only: typing puts it back
  edit:SetScript("OnTextChanged", function(self, user) if user then self:SetText(copy.text or ""); self:HighlightText() end end)
  scroll:SetScrollChild(edit)
  copy.edit = edit
  return copy
end

function L.ShowCopy()
  if L.InCombat() then L.say("after combat."); return false end
  L.BuildCopy()
  copy.text = L.CopyText()
  copy.edit:SetText(copy.text)
  copy:Show()
  copy.edit:SetFocus()
  copy.edit:HighlightText()
  return true
end

-- Reminder next to the auction house, vendor and mailbox ------------------------------------------------------------------------
-- The exact frame of each window; if it is not there the reminder sits near the top of the screen.
L.HOSTS = { auction = { "AuctionHouseFrame", "AuctionFrame" }, merchant = { "MerchantFrame" }, mail = { "MailFrame" } }

function L.BuildPanel()
  if panel then return panel end
  panel = CreateFrame("Frame", "LoadwardPanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  panel:SetSize(300, 130)
  -- below the Blizzard windows (MEDIUM): the letter that opens right of the mailbox, or a window opened next to the
  -- vendor, is drawn over the reminder instead of under it
  panel:SetFrameStrata("LOW")
  movable(panel); backdrop(panel)
  panel:Hide()
  tinsert(UISpecialFrames, "LoadwardPanel")
  panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  panel.title:SetPoint("TOPLEFT", 10, -8)
  panel.title:SetText("Loadward")
  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() L.session.panelClosed = true; L.HidePanel() end)
  panel.body = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  panel.body:SetPoint("TOPLEFT", 10, -24); panel.body:SetWidth(280); panel.body:SetJustifyH("LEFT"); panel.body:SetJustifyV("TOP")
  panel.got = button(panel, "Got it", 80)
  panel.got:SetPoint("BOTTOMLEFT", 10, 8)
  panel.got:SetScript("OnClick", function()
    local ok, why = L.MarkSeen()
    if not ok then L.say("not done: " .. tostring(why) .. ".") end
    L.HidePanel()
  end)
  panel.more = button(panel, "Details", 80)
  panel.more:SetPoint("LEFT", panel.got, "RIGHT", 6, 0)
  panel.more:SetScript("OnClick", function() L.BuildUI(); ui.mode = "changes"; if not ui:IsShown() then ui:Show() else L.Render() end end)
  panel:SetScript("OnHide", function()
    -- Esc while the window is still open counts as closing it by hand; our own hide and Alt+Z (the whole UI hidden) do not
    if panel.hiding then return end
    -- Esc closes the host window first and our panel in the same key press: that closes the window, not the reminder
    local host = panel.host and rawget(_G, panel.host)
    if type(host) == "table" and not L.isSecret(host) and type(host.IsShown) == "function" and not host:IsShown() then return end
    local parentShown = not UIParent.IsShown or UIParent:IsShown()
    if parentShown and L.OpenService() then L.session.panelClosed = true end
  end)
  return panel
end

function L.PanelShown() return panel ~= nil and panel:IsShown() and true or false end

local function anchorPanel(where)
  panel:ClearAllPoints()
  local placed = false
  for _, name in ipairs(L.HOSTS[where] or {}) do
    local host = rawget(_G, name)
    -- anchored even while the host is still hidden (it shows right after the event); the parent stays UIParent
    if type(host) == "table" and not L.isSecret(host) then
      placed = pcall(panel.SetPoint, panel, "TOPLEFT", host, "TOPRIGHT", 6, 0)
      if placed then panel.host = name; break end
    end
  end
  if not placed then panel.host = nil; panel:SetPoint("TOP", UIParent, "TOP", 0, -120) end
end

function L.RenderPanel()
  if not panel or not panel:IsShown() then return false end
  local rows = L.PanelRows()
  if #rows == 0 then L.HidePanel(); return false end
  panel.body:SetText(L.PanelText(rows))
  local h = (panel.body.GetStringHeight and tonumber(panel.body:GetStringHeight())) or 80
  panel:SetHeight(math.max(70, math.min(280, h + 62)))
  return true
end

function L.ShowPanel()
  local db = L.db
  if not db or not db.opts.auto or L.Paused() or L.InCombat() or L.session.panelClosed then return false end
  local where = L.OpenService()
  if not where then return false end
  if #L.PanelRows() == 0 then return false end
  L.BuildPanel()
  anchorPanel(where)
  panel:Show()
  L.RenderPanel()
  return true
end

function L.HidePanel()
  if panel and panel:IsShown() then
    panel.hiding = true
    panel:Hide()
    panel.hiding = nil
  end
end

local listening = false
function L.InitUI()
  if listening then return end
  listening = true
  L.OnChange(function(what)
    if what == "paused" then
      if L.Paused() then
        L.HidePanel()
        if ui then ui:Hide() end
        if copy then copy:Hide() end
      else
        L.ShowPanel()
      end
      return
    end
    if what == "combat" then
      if L.InCombat() then
        L.session.panelAfterCombat = L.PanelShown() or nil
        L.HidePanel()
        if copy then copy:Hide() end
      elseif L.session.panelAfterCombat then
        L.session.panelAfterCombat = nil
        L.ShowPanel()
      end
      L.Render()
      return
    end
    if what == "serviceOpen" then
      if not L.ShowPanel() then L.RenderPanel() end
      return
    end
    if what == "serviceClosed" then
      if L.OpenService() then
        if L.PanelShown() then anchorPanel(L.OpenService()) end
        L.RenderPanel()
      else
        L.HidePanel()
        L.session.panelAfterCombat = nil
      end
      return
    end
    if what == "opts" then
      if L.db and not L.db.opts.auto then L.HidePanel() end
      L.Render()
      return
    end
    if what == "seen" then L.HidePanel() end
    if L.InCombat() then return end
    L.RenderPanel()
    L.Render()
  end)
end
