-- Second Wind window: a small card next to the spirit healer dialog.
local S = SecondWind
local ui

function S.Refresh()
  if not ui or not ui:IsShown() then return end
  local lines = S.Lines()
  ui.text:SetText(table.concat(lines, "\n"))
  ui:SetHeight(48 + #lines * 15)
end

function S.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "SecondWindFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(300, 170)
  ui:SetPoint("TOP", 0, -120)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving)
  ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "SecondWindFrame")
  ui:SetScript("OnShow", function() S.Refresh() end)
  -- closed by the player (the X, Esc or /wind): not opened again by itself until the next death
  -- Alt+Z (hiding the whole interface) also fires OnHide: that is not the player closing the card
  ui:SetScript("OnHide", function()
    if S.hiding or (UIParent and UIParent.IsShown and not UIParent:IsShown()) then return end
    S.dismissed = true
  end)
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Second Wind")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.close = close
  ui.text = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 12, -30); ui.text:SetWidth(276); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(3) end
end

function S.Show()
  if not ui then S.CreateUI() end
  ui:Show(); S.Refresh()
end

function S.Hide()
  if not ui then return end
  S.hiding = true; ui:Hide(); S.hiding = nil
end

function S.Toggle()
  if not ui then S.CreateUI() end
  if ui:IsShown() then ui:Hide() else S.dismissed = nil; S.Show() end
end

function S.Frame() return ui end
