-- Fixbook windows: the main window (/fixes) with its lists, and the copy box.
-- Both have a close button and close on Esc. Nothing opens in combat, and both hide when a fight starts.
-- The window is drawn only while it is shown; changes while it is open redraw it at most every F.REDRAW seconds.
local F = Fixbook
local win, copy
local current = "you"

local function backdrop(fr)
  if fr.SetBackdrop then
    fr:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function button(parent, text, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function window(name, w, h)
  local fr = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  fr:SetSize(w, h)
  fr:SetFrameStrata("HIGH")   -- below the game's popups (DIALOG)
  fr:SetMovable(true); fr:EnableMouse(true); fr:RegisterForDrag("LeftButton")
  fr:SetScript("OnDragStart", fr.StartMoving); fr:SetScript("OnDragStop", fr.StopMovingOrSizing)
  fr:SetClampedToScreen(true)
  backdrop(fr)
  fr:Hide()
  tinsert(UISpecialFrames, name)
  fr.title = fr:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  fr.title:SetPoint("TOPLEFT", 12, -10); fr.title:SetWidth(w - 50); fr.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, fr, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  fr.close = close
  return fr
end

-- Draws the current list (only while the window is shown).
local function render()
  if not win or not win:IsShown() then return end
  local text, counts, _, ctx = F.ViewText(current, win.snap)
  win.text:SetText(text)
  local h = (win.text.GetStringHeight and tonumber(win.text:GetStringHeight())) or 400
  win.child:SetHeight(math.max(100, h + 10))
  win.title:SetText("Fixbook " .. F.VERSION .. ": " .. F.VIEW_TITLES[current])
  for view, b in pairs(win.tabs) do
    local label = F.VIEW_TITLES[view]
    if counts and view == "you" then label = label .. " (" .. counts.you .. ")"
    elseif counts and view == "todo" then label = label .. " (" .. (counts.todo + counts.check) .. ")" end
    b:SetText(view == current and ("> " .. label) or label)
  end
  if ctx and counts then F.SaveSummary(ctx, counts) end
  win.drawn = text
end
F.Render = render

-- Something changed: redraw soon, and only if the window is open (no timers while it is closed).
function F.Changed()
  if not win or not win:IsShown() or win.pending then return end
  win.pending = true
  F.session.drawToken = F.session.drawToken + 1
  local tok = F.session.drawToken
  if not (C_Timer and C_Timer.After) then win.pending = false; render(); return end
  C_Timer.After(F.REDRAW, function()
    if tok ~= F.session.drawToken then return end
    win.pending = false
    if F.InCombat() then return end
    render()
  end)
end

function F.Show(view)
  if not win or F.InCombat() then return false end
  if view and F.VIEW_TITLES[view] then current = view end
  if not win:IsShown() then
    win:Show()
    win.snap = F.SnapNew()
  end
  render()
  return true
end

-- /fixes alone toggles the window; /fixes <list> opens that list.
function F.Toggle(view)
  if not win then return end
  if win:IsShown() and (not view or view == current) then win:Hide(); return end
  F.Show(view)
end

function F.ShowCopy(text)
  if not copy or F.InCombat() or type(text) ~= "string" then return end
  copy.edit:SetText(text)
  copy:Show()
  copy.edit:SetFocus()
  copy.edit:HighlightText()
end

function F.HideForCombat()
  if win and win:IsShown() then win:Hide() end
  if copy and copy:IsShown() then copy:Hide() end
end
F.HideAll = F.HideForCombat

function F.InitUI()
  win = window("FixbookFrame", 600, 470)
  win:SetPoint("CENTER")
  win.tabs = {}
  local x = 12
  local widths = { you = 96, todo = 82, here = 62, everyone = 104, all = 92, alts = 58 }
  for _, view in ipairs(F.VIEWS) do
    local b = button(win, F.VIEW_TITLES[view], widths[view] or 80, function()
      current = view
      render()
    end)
    b:SetPoint("TOPLEFT", x, -30)
    x = x + (widths[view] or 80) + 4
    win.tabs[view] = b
  end
  local scroll = CreateFrame("ScrollFrame", "FixbookFrameScroll", win, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -58); scroll:SetPoint("BOTTOMRIGHT", -30, 42)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(550, 400)
  scroll:SetScrollChild(child)
  win.text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.text:SetPoint("TOPLEFT", 0, 0); win.text:SetWidth(546); win.text:SetJustifyH("LEFT"); win.text:SetJustifyV("TOP")
  win.child = child
  win.copyBtn = button(win, "Copy this list", 120, function()
    if win.drawn then F.ShowCopy(F.Plain(win.drawn)) end
  end)
  win.copyBtn:SetPoint("BOTTOMLEFT", 12, 12)
  win.closeBtn = button(win, "Close", 80, function() win:Hide() end)
  win.closeBtn:SetPoint("BOTTOMRIGHT", -12, 12)
  -- the [new] tags last while the window is open; a later open starts without them
  win:SetScript("OnHide", function()
    win.pending = false
    F.session.drawToken = F.session.drawToken + 1
    -- OnHide also fires when the whole UI hides (Alt+Z): the window is still "shown" then and keeps its tags
    if win:IsShown() then return end
    win.snap = nil
  end)
  F.win = win

  copy = window("FixbookCopy", 480, 240)
  copy:SetPoint("CENTER", 0, 60)
  copy.title:SetText("Fixbook - Ctrl+C to copy, then paste where you like")
  local cs = CreateFrame("ScrollFrame", "FixbookCopyScroll", copy, "UIPanelScrollFrameTemplate")
  cs:SetPoint("TOPLEFT", 12, -32); cs:SetPoint("BOTTOMRIGHT", -30, 12)
  local edit = CreateFrame("EditBox", nil, cs)
  edit:SetMultiLine(true); edit:SetFontObject("ChatFontNormal"); edit:SetWidth(430)
  edit:SetAutoFocus(false)
  edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  cs:SetScrollChild(edit)
  copy.edit = edit
  F.copy = copy
end
