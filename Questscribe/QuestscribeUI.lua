-- Questscribe window: recording state, recent quests, and a copy box for exports.
local Q = Questscribe
local ui, box

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

function Q.Lines()
  local lines = {}
  if Q.db.active then
    local ch = Q.db.chains[Q.db.active]
    lines[#lines + 1] = string.format("|cffff6060Recording|r |cffffffff%s|r  %d entries", Q.db.active, ch and #ch.steps or 0)
  else
    lines[#lines + 1] = "|cff808080Not recording a chain. /scribe start Onyxia attunement|r"
  end
  local names = Q.ChainNames()
  if #names > 0 then
    lines[#lines + 1] = "Chains: " .. table.concat(names, ", ")
  end
  lines[#lines + 1] = " "
  lines[#lines + 1] = "|cffc9a0ffRecent quests|r"
  local n = 0
  for i = #Q.db.log, 1, -1 do
    local e = Q.db.log[i]
    n = n + 1
    if n > 25 then break end
    lines[#lines + 1] = string.format("%s %s  |cff808080%s, %s|r", e.kind == "accept" and "|cff60ff80+|r" or "|cffffd060v|r", e.title or "?", e.npc or "?", e.sub or e.zone or "?")
  end
  if #Q.db.log == 0 then lines[#lines + 1] = "|cff808080Accept or turn in a quest and it shows up here.|r" end
  return lines
end

function Q.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(table.concat(Q.Lines(), "\n"))
  ui.list:SetHeight(math.max(1, ui.text.GetStringHeight and (ui.text:GetStringHeight() + 8) or 300))
  ui.recBtn:SetText(Q.db.active and "Stop" or "Start...")
end

function Q.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "QuestscribeFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(340, 360); ui:SetPoint("CENTER", -200, 40); ui:SetFrameStrata("MEDIUM")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  backdrop(ui); ui:Hide()
  tinsert(UISpecialFrames, "QuestscribeFrame")
  ui:SetScript("OnShow", function() Q.Refresh() end)
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Questscribe")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "QuestscribeScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -36); scroll:SetSize(292, 280)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(292, 1)
  scroll:SetScrollChild(ui.list)
  ui.text = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 4, -4); ui.text:SetWidth(284); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(3) end
  ui.recBtn = button(ui, "Start...", 90, function()
    if Q.db.active then Q.Stop() else Q.print("Type /scribe start <chain name>") end
  end)
  ui.recBtn:SetPoint("BOTTOMLEFT", 12, 12)
  ui.expBtn = button(ui, "Export", 90, function() Q.Slash("export") end)
  ui.expBtn:SetPoint("LEFT", ui.recBtn, "RIGHT", 4, 0)
end

-- A copy box: the text is selected, Ctrl+C copies it.
function Q.ShowExport(text)
  if not box then
    box = CreateFrame("Frame", "QuestscribeExport", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    box:SetSize(460, 320); box:SetPoint("CENTER"); box:SetFrameStrata("DIALOG")
    backdrop(box)
    tinsert(UISpecialFrames, "QuestscribeExport")
    local close = CreateFrame("Button", nil, box, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
    local scroll = CreateFrame("ScrollFrame", "QuestscribeExportScroll", box, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -28); scroll:SetSize(416, 276)
    box.edit = CreateFrame("EditBox", nil, scroll)
    box.edit:SetMultiLine(true); box.edit:SetAutoFocus(true); box.edit:SetWidth(410)
    if box.edit.SetFontObject then box.edit:SetFontObject("ChatFontNormal") end
    box.edit:SetScript("OnEscapePressed", function() box:Hide() end)
    scroll:SetScrollChild(box.edit)
  end
  box.edit:SetText(text)
  box:Show()
  box.edit:HighlightText()
  box.edit:SetFocus()
end

function Q.ExportFrame() return box end

function Q.Show()
  if not ui then Q.CreateUI() end
  ui:Show(); Q.Refresh()
end

function Q.Toggle()
  if not ui then Q.CreateUI() end
  if ui:IsShown() then ui:Hide() else Q.Show() end
end

function Q.Frame() return ui end
