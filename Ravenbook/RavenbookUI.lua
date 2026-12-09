-- Ravenbook window: Plan / Picks / Alts pages. Opens only on /raven; close X and Esc close it.
local R = Ravenbook
local ui
local PAGES = { { key = "plan", label = "Plan" }, { key = "picks", label = "Picks" }, { key = "alts", label = "Alts" } }

function R.PageLines(page)
  if page == "picks" then return R.PickLines() end
  if page == "alts" then return R.AltLines() end
  return (R.PlanLines())
end

function R.CreateUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "RavenbookFrame", UIParent, "BackdropTemplate")
  ui:SetSize(470, 330)
  ui:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true)
  ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", function(self) self:StartMoving() end)
  ui:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    ui:SetBackdropColor(0.07, 0.05, 0.10, 0.95)
    ui:SetBackdropBorderColor(0.62, 0.45, 0.95, 1)
  end
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  ui.title:SetPoint("TOPLEFT", 14, -12)
  ui.title:SetText("Ravenbook")
  ui.close = CreateFrame("Button", nil, ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", -2, -2)
  ui.close:SetScript("OnClick", function() ui:Hide() end)
  ui.tabs = {}
  for i, p in ipairs(PAGES) do
    local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
    b:SetSize(70, 20)
    b:SetPoint("TOPLEFT", 120 + (i - 1) * 74, -10)
    b:SetText(p.label)
    b:SetScript("OnClick", function() ui.page = p.key; R.Refresh() end)
    ui.tabs[p.key] = b
  end
  ui.body = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 14, -42)
  ui.body:SetWidth(442)
  ui.body:SetJustifyH("LEFT")
  ui.body:SetJustifyV("TOP")
  ui.body:SetSpacing(3)
  ui.page = "plan"
  ui:SetScript("OnShow", function() R.Refresh() end)
  ui:Hide()
  if UISpecialFrames then table.insert(UISpecialFrames, "RavenbookFrame") end
  R.ui = ui
  return ui
end

function R.Refresh()
  if not ui or not ui:IsShown() or not R.db then return end
  local lines = R.PageLines(ui.page)
  if ui.page == "plan" and R.IsPaused() then table.insert(lines, 1, "|cff999999Paused on this character (/raven on).|r") end
  ui.body:SetText(table.concat(lines, "\n"))
  local h = ui.body.GetStringHeight and ui.body:GetStringHeight()
  if type(h) == "number" and not R.IsSecret(h) then ui:SetHeight(math.max(160, math.min(560, h + 60))) end
end

function R.Hide() if ui then ui:Hide() end end

function R.Toggle()
  R.CreateUI()
  if ui:IsShown() then ui:Hide() else pcall(R.Snapshot); ui:Show(); R.Refresh() end
end
