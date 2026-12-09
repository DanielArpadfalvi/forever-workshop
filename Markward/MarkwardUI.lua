-- Markward windows: the main window (/mkw) and the ticket note box (/mkw ticket). Both have a close button, close on
-- Esc, never open in combat, sit below the game's popups (strata HIGH) and redraw only while shown, when data changes.
-- Tooltip lines on Mark of Honor items read your counts live.
local M = Markward
local ui, tk
local GREY, WHITE, GREEN, RED, GOLD = "|cff909090", "|cffffffff", "|cff40c040", "|cffff6060", "|cffe0b050"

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
  local out = { GOLD .. "Your Marks of Honor|r" }
  local key = M.CharKey()
  local c = M.db.chars[key]
  out[#out + 1] = c and M.MarksLine(c) or (GREY .. "Not read yet: queue for a battleground or open your bags.|r")
  out[#out + 1] = GREY .. "Each mark is Unique (" .. M.CAP .. "): marks over that are not carried.|r"
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Your last matches|r"
  local n = 0
  for i, m in ipairs(M.db.matches) do
    if m.char == key then
      n = n + 1
      local col = (M.Short(m) and RED) or ((m.v and m.v.marks == "ok") and GREEN) or WHITE
      out[#out + 1] = col .. M.ListLine(i, m) .. "|r"
      if n >= 12 then break end
    end
  end
  if n == 0 then out[#out + 1] = GREY .. "Nothing recorded on this character yet. Play a battleground and Markward reads what it paid.|r" end
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "What is usual|r"
  for _, l in ipairs(M.UsualLines()) do out[#out + 1] = l end
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Your characters|r"
  for _, e in ipairs(M.CharList()) do out[#out + 1] = M.esc(e.k) .. ":  " .. M.MarksLine(e.c) end
  out[#out + 1] = ""
  local o = M.db.opts
  out[#out + 1] = GREY .. string.format("Line after a match: %s. Queue warning %s, tooltip %s. /mkw ticket [n] for a note, /mkw help for commands.",
    o.line, o.cap and "on" or "off", o.tip and "on" or "off") .. "|r"
  return table.concat(out, "\n")
end

function M.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "MarkwardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(520, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "MarkwardFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Markward " .. GREY .. "- what your battlegrounds paid|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "MarkwardScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 14)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(470, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(470); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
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

-- Ticket note box -------------------------------------------------------------------------------------------------------
function M.BuildTicket()
  if tk then return tk end
  tk = CreateFrame("Frame", "MarkwardTicket", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  tk:SetSize(520, 260)
  tk:SetPoint("CENTER", 0, -40)
  tk:SetFrameStrata("HIGH")
  movable(tk); backdrop(tk)
  tk:Hide()
  tinsert(UISpecialFrames, "MarkwardTicket")
  tk.title = tk:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  tk.title:SetPoint("TOPLEFT", 12, -10)
  tk.title:SetText("Markward " .. GREY .. "- note for a ticket (Ctrl+A, Ctrl+C)|r")
  local close = CreateFrame("Button", nil, tk, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "MarkwardTicketScroll", tk, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 14)
  local box = CreateFrame("EditBox", "MarkwardTicketBox", scroll)
  box:SetMultiLine(true); box:SetAutoFocus(false); box:SetFontObject("ChatFontNormal"); box:SetWidth(470)
  box:SetScript("OnEscapePressed", function() tk:Hide() end)
  -- never keep the keyboard once the box is gone (Esc via UISpecialFrames, the X, Alt+Z)
  tk:SetScript("OnHide", function() if box.ClearFocus then box:ClearFocus() end end)
  -- the text is ours: typing into the box does not change the stored match, and the text comes back on show
  box:SetScript("OnTextChanged", function(self, user) if user and tk.text then self:SetText(tk.text) end end)
  scroll:SetScrollChild(box)
  tk.box = box
  return tk
end

function M.ShowTicket(m)
  if not m or M.InCombat() then return false end
  M.BuildTicket()
  tk.text = M.TicketText(m)
  tk.box:SetText(tk.text)
  tk:Show()
  if tk.box.HighlightText then tk.box:HighlightText() end
  if tk.box.SetFocus then tk.box:SetFocus() end
  return true
end
function M.TicketShown() return tk ~= nil and tk:IsShown() end

function M.HideAll()
  if ui then ui:Hide() end
  if tk then tk:Hide() end
end

-- Tooltip -----------------------------------------------------------------------------------------------------------------
local function addLines(tt, itemID)
  local lines = M.TooltipLines(itemID)
  if not lines or #lines == 0 or not tt.AddLine then return end
  tt:AddLine(" ")
  for i, l in ipairs(lines) do tt:AddLine((i == 1 and (GOLD .. "Markward:|r ") or "") .. l, 0.85, 0.85, 0.85, true) end
  if tt.Show then tt:Show() end
end
M.AddTooltipLines = addLines

local function idFromTooltip(tt, data)
  local id = data and M.num(data.id)
  if id then return id end
  if tt and tt.GetItem then
    local _, link = M.call(tt.GetItem, tt)
    link = M.str(link)
    return link and tonumber(link:match("item:(%d+)")) or nil
  end
end

function M.HookTooltips()
  local P = rawget(_G, "TooltipDataProcessor")
  local E = Enum and Enum.TooltipDataType
  if P and P.AddTooltipPostCall and E and E.Item then
    P.AddTooltipPostCall(E.Item, function(tt, data)
      if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
      pcall(function() local id = idFromTooltip(tt, data); if id then addLines(tt, id) end end)
    end)
    return "processor"
  end
  if GameTooltip and GameTooltip.HookScript then
    local ok = pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tt)
      pcall(function() local id = idFromTooltip(tt); if id then addLines(tt, id) end end)
    end)
    if ok then return "script" end
  end
  return nil
end

function M.InitUI()
  if M.uiReady then return end   -- once, even if the addon is initialised again
  M.uiReady = true
  M.tooltipMode = M.HookTooltips()
  M.OnChange(function(what)
    if what == "data" or what == "opts" or what == "live" then M.Render() end
  end)
end
