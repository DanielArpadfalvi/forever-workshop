-- Creditward windows: the main window (/credit) and the ticket text box. Both have a close button, close on Esc, never
-- open in combat, sit at strata HIGH (below the game's popups) and redraw only while shown. Nothing opens by itself.
local M = Creditward
local ui, ticket
local GREY, WHITE, GREEN, RED, GOLD = "|cff909090", "|cffffffff", "|cff40c040", "|cffff6060", "|cffe0b050"
local esc = M.esc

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

-- Main window text ------------------------------------------------------------------------------------------------------
function M.WindowText()
  local out = {}
  local issues = M.me.issues
  local open, notes, settled = {}, {}, {}
  for _, r in ipairs(issues) do
    if r.st == "open" then open[#open + 1] = r elseif r.st == "note" then notes[#notes + 1] = r else settled[#settled + 1] = r end
  end
  out[#out + 1] = GOLD .. "Quest steps that may not have counted|r"
  if #open == 0 then out[#out + 1] = GREY .. "None open. Creditward checks accepts, turn-ins and your quest log while you play.|r" end
  for i = 1, math.min(#open, 10) do
    local r = open[i]
    out[#out + 1] = RED .. M.stamp(r.t) .. "|r " .. WHITE .. M.IssueLine(r) .. "|r" .. (r.qid and (GREY .. " (ID " .. r.qid .. ")|r") or "")
    out[#out + 1] = GREY .. "    What to try: " .. esc(M.ADVICE[r.kind] or "") .. "|r"
  end
  if #notes > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. "Noted (progress or quests lost)|r"
    for i = 1, math.min(#notes, 8) do
      local r = notes[i]
      out[#out + 1] = M.stamp(r.t) .. " " .. WHITE .. M.IssueLine(r) .. "|r" .. (r.qid and (GREY .. " (ID " .. r.qid .. ")|r") or "")
      if i == 1 then out[#out + 1] = GREY .. "    " .. esc(M.ADVICE[r.kind] or "") .. "|r" end
    end
  end
  if #settled > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. "Settled|r"
    for i = 1, math.min(#settled, 8) do
      local r = settled[i]
      out[#out + 1] = GREY .. M.stamp(r.t) .. " " .. M.IssueLine(r) .. "|r " .. (r.st == "fixed" and GREEN .. "settled|r" or M.StateText(r))
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. M.LogLine() .. "|r"
  local o = M.db.opts
  out[#out + 1] = GREY .. string.format("Lines %s, settled lines %s, logout check %s, backwards notes %s, sound %s%s. /credit help for commands.",
    o.alert and "on" or "off", o.fixed and "on" or "off", o.login and "on" or "off", o.back and "on" or "off", o.sound and "on" or "off",
    M.Paused() and ", paused on this character" or "") .. "|r"
  return M.Cmds(table.concat(out, "\n"))
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

function M.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "CreditwardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(540, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "CreditwardFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Creditward " .. GREY .. "- did that quest step count?|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "CreditwardScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(490, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(490); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.check = button(ui, "Check now", 110, function()
    if M.InCombat() then return end
    M.Scan("button")
    M.Render()
  end)
  ui.check:SetPoint("BOTTOMLEFT", 12, 12)
  ui.ticket = button(ui, "Ticket text", 110, function()
    local r = M.LatestOpen()
    if r then M.ShowTicket(M.TicketText(r)) else M.say("no open issue to report.") end
  end)
  ui.ticket:SetPoint("LEFT", ui.check, "RIGHT", 8, 0)
  ui:SetScript("OnShow", function() M.Render() end)
  return ui
end

-- Redraw only while the window is open.
function M.Render()
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(M.WindowText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function M.Toggle()
  if M.InCombat() then return false end
  M.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
  return true
end
function M.WindowShown() return ui ~= nil and ui:IsShown() end

-- Ticket text: a box to select and copy (Ctrl+C). Typing does not change it.
function M.BuildTicket()
  if ticket then return ticket end
  ticket = CreateFrame("Frame", "CreditwardTicket", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ticket:SetSize(480, 280)
  ticket:SetPoint("CENTER", 0, 0)
  ticket:SetFrameStrata("HIGH")
  movable(ticket); backdrop(ticket)
  ticket:Hide()
  tinsert(UISpecialFrames, "CreditwardTicket")
  ticket.title = ticket:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ticket.title:SetPoint("TOPLEFT", 12, -10)
  ticket.title:SetText("Creditward " .. GREY .. "- ticket text (Ctrl+A, Ctrl+C)|r")
  local close = CreateFrame("Button", nil, ticket, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "CreditwardTicketScroll", ticket, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 12)
  local box = CreateFrame("EditBox", nil, scroll)
  box:SetMultiLine(true); box:SetAutoFocus(false); box:SetFontObject(GameFontHighlightSmall); box:SetWidth(420)
  box:SetScript("OnEscapePressed", function() ticket:Hide() end)
  box:SetScript("OnTextChanged", function(self, user) if user and ticket.text then self:SetText(ticket.text); self:HighlightText() end end)
  scroll:SetScrollChild(box)
  ticket.box = box
  return ticket
end

function M.ShowTicket(text)
  if M.InCombat() then return false end
  M.BuildTicket()
  ticket.text = esc(text)
  ticket.box:SetText(ticket.text)
  ticket:Show()
  ticket.box:SetFocus(); ticket.box:HighlightText()
  return true
end
function M.TicketShown() return ticket ~= nil and ticket:IsShown() end

function M.HideAll()
  if ui then ui:Hide() end
  if ticket then ticket:Hide() end
end

function M.InitUI()
  if M.uiReady then return end   -- once, even if the addon is initialised again
  M.uiReady = true
  M.OnChange(function(what)
    if what == "issues" or what == "opts" or what == "paused" or what == "scan" then M.Render() end
  end)
end
