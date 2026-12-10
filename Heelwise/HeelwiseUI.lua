-- Heelwise checklist window: where you are, the pet's stance and autocast against this place's setup, the aspect.
-- Opens by itself (out of combat) only when something new is wrong, never again in a place where you closed it.
local H = Heelwise
local ui
local ROWS = 9
local autoShown = false   -- opened by itself: hidden again when a fight starts
local hiding = false      -- our own Hide, not the player's

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

function H.CreateUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "HeelwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(320, 74 + ROWS * 16)
  ui:SetFrameStrata("MEDIUM")
  ui:SetClampedToScreen(true)
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", function(f) f:StartMoving() end)
  ui:SetScript("OnDragStop", function(f)
    f:StopMovingOrSizing()
    local p, _, rp, x, y = f:GetPoint()
    if p and type(x) == "number" and type(y) == "number" then H.db.pos = { p, rp, math.floor(x + 0.5), math.floor(y + 0.5) } end
  end)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  local pos = H.db.pos
  if pos then ui:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else ui:SetPoint("CENTER", UIParent, "CENTER", 260, 80) end
  tinsert(UISpecialFrames, "HeelwiseFrame")
  ui:Hide()
  ui:SetScript("OnHide", function(f)
    if f:IsShown() then return end   -- Alt+Z hid the whole interface: not a close by hand
    if not hiding then H.ClosedByHand() end
    autoShown = false
  end)

  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Heelwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() ui:Hide() end)
  ui.close = close

  ui.rows = {}
  for i = 1, ROWS do
    local r = {}
    r.label = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.label:SetPoint("TOPLEFT", 14, -32 - (i - 1) * 16); r.label:SetWidth(100); r.label:SetJustifyH("LEFT")
    r.value = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.value:SetPoint("TOPLEFT", 116, -32 - (i - 1) * 16); r.value:SetWidth(190); r.value:SetJustifyH("LEFT")
    ui.rows[i] = r
  end
  ui.check = button(ui, "Check again", 100, function() H.Update("manual") end)
  ui.check:SetPoint("BOTTOMLEFT", 12, 10)
  ui.save = button(ui, "Save this setup", 120, function() H.Slash("save") end)
  ui.save:SetPoint("BOTTOMRIGHT", -12, 10)
  H.ui = ui
  return ui
end

function H.RefreshUI()
  if not ui or not ui:IsShown() then return end
  local last = H.last
  if not last then return end
  local rows = H.Rows(last.ctx, last.pet, last.issues)
  ui.title:SetText(H.IsPaused() and "Heelwise |cff999999(paused)|r" or "Heelwise")
  for i = 1, ROWS do
    local r, d = ui.rows[i], rows[i]
    if d then
      r.label:SetText(d.label)
      r.value:SetText((d.ok and "|cff60ff60" or "|cffff6060") .. d.value .. "|r")
      r.label:Show(); r.value:Show()
    else
      r.label:SetText(""); r.value:SetText(""); r.label:Hide(); r.value:Hide()
    end
  end
  ui.shownRows = math.min(#rows, ROWS)
end

-- auto: opened by itself (only out of combat, never while paused).
function H.ShowUI(auto)
  if not ui then H.CreateUI() end
  if auto and (H.IsPaused() or H.call(InCombatLockdown)) then return end
  if ui:IsShown() then H.RefreshUI(); return end
  autoShown = auto and true or false
  ui:Show()
  if not H.last then H.Update("manual") end
  H.RefreshUI()
end

function H.HideUI()
  if not ui or not ui:IsShown() then return end
  hiding = true; ui:Hide(); hiding = false
end

-- A fight starts: a window that opened by itself gets out of the way.
function H.HideAuto() if autoShown then H.HideUI() end end

function H.ToggleUI()
  if ui and ui:IsShown() then ui:Hide()
  else H.Update("manual"); H.ShowUI(false) end
end
