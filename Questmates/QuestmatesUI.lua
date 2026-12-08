-- Questmates window: the group quest board.
local M = Questmates
local ui

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

function M.Lines()
  local lines = {}
  if not IsInGroup() then
    lines[#lines + 1] = "|cff808080Join a group and press Check. Everyone with Questmates shares their quest log.|r"
    return lines
  end
  local b = M.Board()
  if #b.known <= 1 then
    lines[#lines + 1] = "|cffffd060Press Check to ask the group.|r"
  end
  if #b.unknown > 0 then lines[#lines + 1] = "|cff808080No Questmates (or no answer yet): " .. table.concat(b.unknown, ", ") .. "|r" end
  lines[#lines + 1] = " "
  for _, r in ipairs(b.rows) do
    local everyone = #r.missing == 0
    lines[#lines + 1] = string.format("%s%s|r  |cff808080%d/%d|r", everyone and "|cff60ff80" or "|cffffffff", r.title or ("Quest " .. r.id), #r.has, #b.known)
    local parts = {}
    for _, n in ipairs(r.has) do
      local done = false
      for _, d in ipairs(r.done) do if d == n then done = true end end
      parts[#parts + 1] = done and ("|cff60ff80" .. n .. " done|r") or n
    end
    lines[#lines + 1] = "   " .. table.concat(parts, ", ")
    if #r.missing > 0 then lines[#lines + 1] = "   |cffff9060Missing: " .. table.concat(r.missing, ", ") .. "|r" end
  end
  if #b.rows == 0 and #b.known > 1 then lines[#lines + 1] = "|cff808080Nobody has a quest.|r" end
  return lines
end

function M.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(table.concat(M.Lines(), "\n"))
  ui.list:SetHeight(math.max(1, ui.text.GetStringHeight and (ui.text:GetStringHeight() + 8) or 300))
  local n = IsInGroup() and #M.Shareable() or 0
  ui.shareBtn:SetText(n > 0 and ("Share " .. n) or "Share")
end

function M.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "QuestmatesFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(340, 380); ui:SetPoint("CENTER", 260, 20); ui:SetFrameStrata("MEDIUM")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "QuestmatesFrame")
  ui:SetScript("OnShow", function() M.Refresh() end)
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Questmates")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "QuestmatesScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -36); scroll:SetSize(292, 300)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(292, 1)
  scroll:SetScrollChild(ui.list)
  ui.text = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 4, -4); ui.text:SetWidth(284); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(2) end
  ui.checkBtn = button(ui, "Check", 90, function() M.Ask() end)
  ui.checkBtn:SetPoint("BOTTOMLEFT", 12, 12)
  ui.shareBtn = button(ui, "Share", 100, function() M.ShareMissing() end)
  ui.shareBtn:SetPoint("LEFT", ui.checkBtn, "RIGHT", 4, 0)
end

function M.Show()
  if not ui then M.CreateUI() end
  ui:Show(); M.Refresh()
end

function M.Toggle()
  if not ui then M.CreateUI() end
  if ui:IsShown() then ui:Hide() else M.Show() end
end

function M.Frame() return ui end
