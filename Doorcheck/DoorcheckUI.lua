-- Doorcheck window: raid picker, the group board and the alts list.
local D = Doorcheck
local ui

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

local COLOR = { ready = "|cff60ff80", bank = "|cffffd060", noamulet = "|cffff7060", level = "|cffff7060", offline = "|cff808080", noaddon = "|cffc0c0c0" }
local SHORT = { ready = "ready", bank = "amulet in bank", noamulet = "no amulet", level = "level", offline = "offline", noaddon = "no addon" }

function D.Lines()
  local lines = {}
  local b = D.Board()
  if IsInGroup() then
    lines[#lines + 1] = string.format("|cffffffff%s|r  %d/%d ready", b.raid.name, b.counts.ready or 0, b.total)
    if b.raid.amulet then lines[#lines + 1] = "|cff808080Drakefire Amulet in the bags, level 60.|r"
    else lines[#lines + 1] = "|cff808080Level 60.|r" end
    if not D.lastCheck and b.raid.amulet then lines[#lines + 1] = "|cffffd060Press Check to ask the group about the amulet.|r" end
    lines[#lines + 1] = " "
    for _, r in ipairs(b.rows) do
      local lvl = (r.level and r.level > 0) and ("  |cff808080" .. r.level .. "|r") or ""
      local note = ""
      if r.dur and r.dur < D.REPAIR then note = note .. "  |cffff9060repair " .. r.dur .. "%|r" end
      if r.free and r.free < D.BAGS then note = note .. "  |cffff9060" .. r.free .. " free slots|r" end
      lines[#lines + 1] = string.format("%s%s|r  %s%s|r%s%s", COLOR[r.status] or "", r.name, COLOR[r.status] or "", SHORT[r.status] or r.status, lvl, note)
    end
  else
    lines[#lines + 1] = "|cff808080Join a group, then press Check.|r"
    local s = D.MyState()
    lines[#lines + 1] = "You: " .. (s.amulet == "bags" and "|cff60ff80amulet in bags|r" or s.amulet == "bank" and "|cffffd060amulet in the bank|r" or "|cffff7060no amulet|r")
  end
  lines[#lines + 1] = " "
  lines[#lines + 1] = "|cffd8a657Your characters|r"
  for _, l in ipairs(D.AltLines()) do lines[#lines + 1] = l end
  return lines
end

function D.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(table.concat(D.Lines(), "\n"))
  ui.list:SetHeight(math.max(1, ui.text.GetStringHeight and (ui.text:GetStringHeight() + 8) or 300))
  for key, btn in pairs(ui.raidBtns) do
    btn:SetText((key == D.db.raid and "> " or "") .. D.RAIDS[key].short)
  end
  ui.postBtn:SetShown(IsInGroup())
end

function D.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "DoorcheckFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(320, 340)
  ui:SetPoint("CENTER", -260, 40)
  ui:SetFrameStrata("MEDIUM")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving)
  ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "DoorcheckFrame")
  ui:SetScript("OnShow", function() D.Refresh() end)

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Doorcheck")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

  ui.raidBtns = {}
  local prev
  for _, key in ipairs(D.ORDER) do
    local b = button(ui, D.RAIDS[key].short, 96, function() D.db.raid = key; D.Refresh() end)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 12, -36) end
    ui.raidBtns[key] = b; prev = b
  end

  local scroll = CreateFrame("ScrollFrame", "DoorcheckScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -64); scroll:SetSize(272, 230)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(272, 1)
  scroll:SetScrollChild(ui.list)
  ui.text = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 4, -4); ui.text:SetWidth(264); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(3) end

  ui.checkBtn = button(ui, "Check", 90, function() D.Check() end)
  ui.checkBtn:SetPoint("BOTTOMLEFT", 12, 12)
  ui.postBtn = button(ui, "Post to group", 110, function() D.Post() end)
  ui.postBtn:SetPoint("LEFT", ui.checkBtn, "RIGHT", 4, 0)
end

function D.Show()
  if not ui then D.CreateUI() end
  ui:Show(); D.Refresh()
end

function D.Toggle()
  if not ui then D.CreateUI() end
  if ui:IsShown() then ui:Hide() else D.Show() end
end

function D.Frame() return ui end
