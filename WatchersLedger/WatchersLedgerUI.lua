-- Watchers Ledger window: You / Group / Alts tabs, report, sync and door-target buttons.
local L = WatchersLedger
local ui
local mode = "you"
local TARGETS = { 5, 6, 7, 8 }

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

function L.Refresh()
  if not ui or not ui:IsShown() then return end
  local lines
  if mode == "group" then lines = L.GroupLines()
  elseif mode == "alts" then lines = L.AltLines()
  else lines = L.YouLines() end
  ui.text:SetText(table.concat(lines, "\n"))
  ui.list:SetHeight(math.max(1, ui.text.GetStringHeight and (ui.text:GetStringHeight() + 8) or 300))
  for key, b in pairs(ui.tabs) do
    if b.LockHighlight then if key == mode then b:LockHighlight() else b:UnlockHighlight() end end
  end
  ui.targetBtn:SetText("Door: " .. L.StandingName(L.db.target))
  ui.reportBtn:SetShown(mode == "group")
  ui.syncBtn:SetShown(mode == "group")
end

function L.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "WatchersLedgerFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(380, 420)
  ui:SetPoint("CENTER", -260, 40)
  ui:SetFrameStrata("MEDIUM")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving)
  ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "WatchersLedgerFrame")
  ui:SetScript("OnShow", function() L.Refresh() end)

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Watchers Ledger")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

  ui.tabs = {}
  local x = 12
  for _, def in ipairs({ { "you", "You" }, { "group", "Group" }, { "alts", "Alts" } }) do
    local key = def[1]
    local b = button(ui, def[2], 80, function() mode = key; if key == "group" then L.Query() end; L.Refresh() end)
    b:SetPoint("TOPLEFT", x, -34); x = x + 84
    ui.tabs[key] = b
  end
  ui.targetBtn = button(ui, "Door: Honored", 100, function()
    local cur = L.db.target
    local nextT = TARGETS[1]
    for i, t in ipairs(TARGETS) do if t == cur then nextT = TARGETS[i % #TARGETS + 1] end end
    L.db.target = nextT
    L.Refresh()
  end)
  ui.targetBtn:SetPoint("TOPLEFT", x, -34)
  ui.targetBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Door target")
    GameTooltip:AddLine("The standing the Brooch is assumed to need.", 1, 1, 1, true)
    GameTooltip:AddLine("Blizzard has not said which one; click to change.", 1, 1, 1, true)
    if L.db.reforgedAt then
      GameTooltip:AddLine("A brooch appeared at " .. L.StandingName(L.db.reforgedAt.reaction) .. ".", 0.5, 0.9, 0.5, true)
    end
    GameTooltip:Show()
  end)
  ui.targetBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

  local scroll = CreateFrame("ScrollFrame", "WatchersLedgerScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -64); scroll:SetSize(330, 312)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(330, 1)
  scroll:SetScrollChild(ui.list)
  ui.text = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 4, -4); ui.text:SetWidth(320); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(2) end

  ui.reportBtn = button(ui, "Report to group", 120, function() L.Report() end)
  ui.reportBtn:SetPoint("BOTTOMLEFT", 12, 12)
  ui.syncBtn = button(ui, "Sync", 70, function() L.Query(); L.Broadcast(true) end)
  ui.syncBtn:SetPoint("LEFT", ui.reportBtn, "RIGHT", 4, 0)
  local foot = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  foot:SetPoint("BOTTOMRIGHT", -14, 18); foot:SetText((L.CMD or "/watchersledger") .. " help")
end

function L.Show(which)
  if not ui then L.CreateUI() end
  if which then mode = which end
  ui:Show(); L.Refresh()
end

function L.Toggle()
  if not ui then L.CreateUI() end
  if ui:IsShown() then ui:Hide() else L.Show() end
end

function L.Frame() return ui end
