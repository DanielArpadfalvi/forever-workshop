-- Trainwise window: what to train now, the next levels, a savings goal and your characters.
local W = Trainwise
local ui

function W.Lines()
  local lines = {}
  local c = W.Me()
  if not c.scanned then
    lines[#lines + 1] = "|cff808080Visit your class trainer once. Trainwise reads the trainer's full list, including spells for later levels, and keeps it.|r"
  else
    local list, total = W.Pending(c)
    local afford = (c.money or 0) >= total
    lines[#lines + 1] = string.format("|cffffffffLevel %d|r  you have %s", c.level or 0, W.Money(c.money or 0))
    if #list > 0 then
      lines[#lines + 1] = string.format("|cff9fd36bTrain now|r  %s%s|r", afford and "|cff60ff80" or "|cffff7060", W.Money(total))
      for _, s in ipairs(list) do
        lines[#lines + 1] = string.format("  %s  |cff808080%s|r", W.Label(s), W.Money(s.cost))
      end
    else
      lines[#lines + 1] = "|cff60ff80Nothing to train now.|r"
    end
    lines[#lines + 1] = " "
    lines[#lines + 1] = "|cff9fd36bComing up|r"
    local up = W.Upcoming(6, c)
    if #up == 0 then lines[#lines + 1] = "|cff808080Nothing more on your trainer's list.|r" end
    for _, u in ipairs(up) do
      lines[#lines + 1] = string.format("  Level %d  |cff808080%s|r  %s", u.level, W.Money(u.total), W.Names(u.spells, 3))
    end
    if #up > 0 then
      local last = up[#up].level
      lines[#lines + 1] = string.format("|cff808080Save %s to train everything through level %d.|r", W.Money(W.CostThrough(last, c)), last)
    end
  end
  lines[#lines + 1] = " "
  lines[#lines + 1] = "|cff9fd36bYour characters|r"
  for _, l in ipairs(W.AltLines()) do lines[#lines + 1] = l end
  return lines
end

function W.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(table.concat(W.Lines(), "\n"))
  ui.list:SetHeight(math.max(1, ui.text.GetStringHeight and (ui.text:GetStringHeight() + 8) or 300))
end

function W.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "TrainwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(330, 360)
  ui:SetPoint("CENTER", 240, 40)
  ui:SetFrameStrata("MEDIUM")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving)
  ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "TrainwiseFrame")
  ui:SetScript("OnShow", function() W.Refresh() end)

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Trainwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

  local scroll = CreateFrame("ScrollFrame", "TrainwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -36); scroll:SetSize(282, 310)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(282, 1)
  scroll:SetScrollChild(ui.list)
  ui.text = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 4, -4); ui.text:SetWidth(274); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(3) end
end

function W.Show()
  if not ui then W.CreateUI() end
  ui:Show(); W.Refresh()
end

function W.Toggle()
  if not ui then W.CreateUI() end
  if ui:IsShown() then ui:Hide() else W.Show() end
end

function W.Frame() return ui end
