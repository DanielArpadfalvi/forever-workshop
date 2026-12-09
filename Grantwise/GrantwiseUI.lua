-- Grantwise windows: the main window (/grant) and the ticket text box. Both have a close button, close on Esc, never
-- open in combat, sit at strata HIGH (below the game's popups) and redraw only while shown. Nothing opens by itself.
local M = Grantwise
local ui, ticket
local GREY, WHITE, GREEN, RED, GOLD, YELLOW = "|cff909090", "|cffffffff", "|cff40c040", "|cffff6060", "|cffe0b050", "|cffffe070"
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
local function stateColor(s)
  if s.st == "ok" then return s.late and YELLOW or GREEN end
  if s.st == "miss" then return RED end
  if s.st == "cast" then return GREY end
  return YELLOW
end
M.StateColor = stateColor

-- Main window text ------------------------------------------------------------------------------------------------------
function M.WindowText()
  local out = { GOLD .. "Spells promised by quests on this character|r" }
  local checks = M.me.checks
  if #checks == 0 then
    out[#out + 1] = GREY .. "None yet. Grantwise checks every quest whose reward panel says you will learn a spell or recipe.|r"
  end
  for i = 1, math.min(#checks, 15) do
    local r = checks[i]
    out[#out + 1] = M.CheckLine(r) .. GREY .. " (level " .. tostring(r.lvl or "?") .. ")|r"
    for _, s in ipairs(r.spells) do
      out[#out + 1] = "    " .. stateColor(s) .. esc(M.sname(s)) .. "|r: " .. M.SpellState(s, r)
    end
  end
  if #checks > 15 then out[#out + 1] = GREY .. "  and " .. M.plural(#checks - 15, "older check") .. " (/grant last 20)|r" end
  local gaps = M.Gaps()
  if #gaps > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. "Reported problems that match this character|r"
    for _, g in ipairs(gaps) do out[#out + 1] = YELLOW .. esc(g.text) .. "|r" end
  end
  -- no spellbook reads in combat (an option typed in combat redraws the window)
  local hints = M.InCombat() and {} or M.Hints()
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Spells quests promised your other characters of this class|r"
  if M.InCombat() then
    out[#out + 1] = GREY .. "Shown after combat.|r"
  elseif #hints == 0 then
    out[#out + 1] = GREY .. "Nothing this character is missing. (Only quests your characters turned in with Grantwise on are known.)|r"
  end
  for i = 1, math.min(#hints, 12) do out[#out + 1] = WHITE .. M.HintLine(hints[i]) .. "|r" end
  out[#out + 1] = ""
  local o = M.db.opts
  out[#out + 1] = GREY .. string.format("Missing line %s, late line %s, level-up hints %s, sound %s%s. /grant help for commands.",
    o.alert and "on" or "off", o.late and "on" or "off", o.ding and "on" or "off", o.sound and "on" or "off",
    M.Paused() and ", paused on this character" or "") .. "|r"
  return table.concat(out, "\n")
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
  ui = CreateFrame("Frame", "GrantwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(520, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "GrantwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Grantwise " .. GREY .. "- did the quest teach you the spell?|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "GrantwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(470, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(470); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.check = button(ui, "Check again", 110, function()
    if M.InCombat() then return end
    M.session.bookSeen = M.session.bookSeen or M.BookReadyHint()
    M.Rescan("button")
    M.Render()
  end)
  ui.check:SetPoint("BOTTOMLEFT", 12, 12)
  ui.ticket = button(ui, "Ticket text", 110, function()
    local r = M.LatestProblem()
    if r or #M.Gaps() > 0 then M.ShowTicket(M.TicketText(r)) else M.say("no missing or late spell to report.") end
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
  ticket = CreateFrame("Frame", "GrantwiseTicket", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ticket:SetSize(480, 260)
  ticket:SetPoint("CENTER", 0, 0)
  ticket:SetFrameStrata("HIGH")
  movable(ticket); backdrop(ticket)
  ticket:Hide()
  tinsert(UISpecialFrames, "GrantwiseTicket")
  ticket.title = ticket:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ticket.title:SetPoint("TOPLEFT", 12, -10)
  ticket.title:SetText("Grantwise " .. GREY .. "- ticket text (Ctrl+A, Ctrl+C)|r")
  local close = CreateFrame("Button", nil, ticket, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "GrantwiseTicketScroll", ticket, "UIPanelScrollFrameTemplate")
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
    if what == "checks" or what == "opts" or what == "paused" then M.Render() end
  end)
end
