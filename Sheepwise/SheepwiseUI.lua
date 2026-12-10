-- Sheepwise window (the Polymorph sheet for a place) and the tooltip line.
local S = Sheepwise
local ui
local ROWS = 14
local ROW_H = 18

local CODE_TEXT = {
  Y = "|cff80ff80sheep|r", N = "|cffff7070no|r", IMMUNE = "|cffff7070immune|r",
  BOSS = "|cffffcc50boss|r", ["?"] = "|cffccccccunknown|r",
}
S.CODE_TEXT = CODE_TEXT

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

local function levels(m)
  if m.boss then return "??" end
  if m.lo and m.hi and m.lo ~= m.hi then return m.lo .. "-" .. m.hi end
  if m.lo then return tostring(m.lo) end
  return ""
end

-- The text of one sheet row (also used by the tests).
function S.RowText(r)
  local m = r.m
  local tags = {}
  if m.elite then tags[#tags + 1] = "elite" end
  if (m.poly or 0) > 0 then tags[#tags + 1] = ("sheeped %dx"):format(m.poly) end
  if m.shared then tags[#tags + 1] = "shared" end
  local lv = levels(m)
  return ("%s  %s%s  |cff999999%s%s|r"):format(CODE_TEXT[r.code] or r.code, r.name, lv ~= "" and (" (" .. lv .. ")") or "",
    m.t or "", #tags > 0 and (" \194\183 " .. table.concat(tags, ", ")) or "")
end

local function rowTooltip(row)
  local r = row.data
  if not r or not GameTooltip then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:AddLine(r.name)
  local c = S.COLORS[r.code] or { 1, 1, 1 }
  GameTooltip:AddLine(r.why, c[1], c[2], c[3])
  GameTooltip:AddLine(("Seen %d times."):format(r.m.seen or 0), 1, 1, 1)
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Right-click: note it immune / sheepable / automatic", 0.7, 0.7, 0.7)
  GameTooltip:Show()
end

local function rowClick(row, mouse)
  local r = row.data
  if not r or mouse ~= "RightButton" then return end
  S.CycleOverride(ui.zone, r.name)
  S.RefreshSheet()
end

local function build()
  ui = CreateFrame("Frame", "SheepwiseFrame", UIParent, "BackdropTemplate")
  S.ui = ui
  ui:SetSize(380, 120 + ROWS * ROW_H)
  ui:SetPoint("CENTER", UIParent, "CENTER", 260, 40)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    ui:SetBackdropColor(0.08, 0.06, 0.14, 0.94)
    ui:SetBackdropBorderColor(0.75, 0.6, 1, 1)
  end
  ui:SetMovable(true); ui:EnableMouse(true); ui:SetClampedToScreen(true)
  ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving)
  ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetFrameStrata("MEDIUM")
  ui:Hide()
  -- Esc closes it
  if UISpecialFrames then table.insert(UISpecialFrames, "SheepwiseFrame") end
  -- closing an auto-opened sheet keeps it closed for that place this session
  ui:SetScript("OnHide", function()
    if ui:IsShown() then return end   -- the whole interface was hidden (Alt+Z): not a close
    if ui.zone and ui.auto then S.closedFor[ui.zone] = true end
    S.ReleaseMark()
  end)

  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Sheepwise")
  ui.close = CreateFrame("Button", nil, ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", -2, -2)
  ui.close:SetScript("OnClick", function() ui:Hide() end)

  ui.zoneText = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  ui.zoneText:SetPoint("TOPLEFT", 36, -32)
  ui.zoneText:SetWidth(300)
  ui.prevZone = button(ui, "<", 22, function() S.StepZone(-1) end)
  ui.prevZone:SetPoint("TOPLEFT", 10, -28)
  ui.nextZone = button(ui, ">", 22, function() S.StepZone(1) end)
  ui.nextZone:SetPoint("TOPRIGHT", -10, -28)

  ui.rows = {}
  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, ui)
    row:SetSize(356, ROW_H)
    row:SetPoint("TOPLEFT", 12, -54 - (i - 1) * ROW_H)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 2, 0)
    row.text:SetWidth(352)
    row.text:SetJustifyH("LEFT")
    row:SetScript("OnEnter", rowTooltip)
    row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    row:SetScript("OnClick", rowClick)
    ui.rows[i] = row
  end
  ui.empty = ui:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  ui.empty:SetPoint("TOP", 0, -80)
  ui.empty:SetWidth(330)

  ui.page = 1
  ui.prevPage = button(ui, "Up", 44, function() ui.page = math.max(1, ui.page - 1); S.RefreshSheet() end)
  ui.prevPage:SetPoint("BOTTOMRIGHT", -60, 38)
  ui.nextPage = button(ui, "Down", 50, function() ui.page = ui.page + 1; S.RefreshSheet() end)
  ui.nextPage:SetPoint("BOTTOMRIGHT", -8, 38)
  ui.summary = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.summary:SetPoint("BOTTOMLEFT", 12, 44)

  ui.mark = button(ui, "Mark target", 110, function() S.MarkTarget() end)
  ui.mark:SetPoint("BOTTOMLEFT", 10, 10)
  ui.tell = button(ui, "Tell group", 110, function() S.Tell() end)
  ui.tell:SetPoint("BOTTOM", 0, 10)
  ui.share = button(ui, "Share sheet", 110, function() S.Share(ui.zone) end)
  ui.share:SetPoint("BOTTOMRIGHT", -10, 10)
end

function S.RefreshSheet()
  if not ui or not ui:IsShown() then return end
  local rows = S.Rows(ui.zone)
  local pages = math.max(1, math.ceil(#rows / ROWS))
  if ui.page > pages then ui.page = pages end
  local first = (ui.page - 1) * ROWS
  for i = 1, ROWS do
    local row, r = ui.rows[i], rows[first + i]
    row.data = r
    if r then row.text:SetText(S.RowText(r)); row:Show() else row.text:SetText(""); row:Hide() end
  end
  local current = S.Where()
  ui.zoneText:SetText((ui.zone or "?") .. ((ui.zone and ui.zone == current) and "  |cff80ff80(here)|r" or ""))
  if #rows == 0 then
    ui.empty:SetText("Nothing noted here yet. Mouse over or target mobs out of combat" ..
      (S.db.world and "." or " inside a dungeon (/sheep world on for outdoor zones)."))
  else
    ui.empty:SetText("")
  end
  local yes = S.ZoneSummary(ui.zone)
  ui.summary:SetText(("%d of %d can be sheeped%s"):format(yes, #rows, pages > 1 and ("  \194\183 page %d/%d"):format(ui.page, pages) or ""))
  ui.view = rows
end

-- Opens the sheet for a place (default: where you are). auto = opened by Sheepwise itself.
function S.OpenSheet(zone, auto)
  if not S.db then return end
  if auto and S.IsPaused() then return end
  if S.InCombat() then if not auto then S.say("the sheet opens out of combat.") end return end
  if not ui then build() end
  ui.zone = zone or S.Where()
  ui.auto = auto and true or false
  ui.page = 1
  ui:Show()
  S.PlaceMark()
  S.RefreshSheet()
end

-- 12.x engine: SetRaidTarget is protected, so the Mark button there is a secure "raidtarget" button armed by
-- S.ArmMark. It hangs off UIParent and is anchored to the sheet only out of combat (protection spreads to a protected
-- frame's parent and anchors), so the sheet itself can still be moved and closed during a fight.
local secureMark
local function lockdown() return InCombatLockdown and InCombatLockdown() and true or false end
local function markButton()
  if secureMark then return secureMark end
  secureMark = CreateFrame("Button", "SheepwiseMarkButton", UIParent, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  secureMark:SetSize(110, 22); secureMark:SetText("Mark target")
  secureMark:RegisterForClicks("AnyUp", "AnyDown")
  secureMark:SetScript("PreClick", function(self, _, down) S.ArmMark(self, down) end)
  secureMark:Hide()
  S.secureMark = secureMark
  return secureMark
end

-- Out of combat: puts the secure Mark button on the shown sheet (12.x engine only). Returns true when placed.
function S.PlaceMark()
  if not ui or not S.MarkProtected() or lockdown() then return false end
  if not ui:IsShown() then S.ReleaseMark(); return false end
  local m = markButton()
  ui.mark:Hide()
  m:ClearAllPoints()
  m:SetPoint("BOTTOMLEFT", ui, "BOTTOMLEFT", 10, 10)
  m:SetFrameStrata(ui:GetFrameStrata() or "MEDIUM")
  m:SetFrameLevel((ui:GetFrameLevel() or 1) + 10)
  m:Show()
  return true
end

-- Takes the secure Mark button off the sheet; only possible out of combat (PLAYER_REGEN_DISABLED still is).
function S.ReleaseMark()
  if not secureMark or lockdown() then return false end
  secureMark:Hide()
  secureMark:ClearAllPoints()
  return true
end

function S.CloseSheet() if ui then ui:Hide() end end
function S.ToggleSheet()
  if ui and ui:IsShown() then ui:Hide() else S.OpenSheet() end
end

-- < and >: walk through the places on your sheets.
function S.StepZone(dir)
  if not ui then return end
  local list = S.ZoneList(S.Where())
  if #list == 0 then return end
  local idx = 0
  for i, z in ipairs(list) do if z == ui.zone then idx = i end end
  idx = ((idx - 1 + dir) % #list) + 1
  ui.zone = list[idx]
  ui.auto = false
  ui.page = 1
  S.RefreshSheet()
end

-- Tooltip line ---------------------------------------------------------------------------------------------------------
function S.AddUnitLine(tt)
  if not tt or not tt.GetUnit then return end
  local ok, _, unit = pcall(tt.GetUnit, tt)
  if not ok then return end
  unit = S.str(unit)
  if not unit then return end
  local ok2, text, r, g, b = pcall(S.TooltipText, unit)
  if ok2 and text then
    tt:AddLine(text, r, g, b)
    if tt.Show then tt:Show() end
  end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) S.AddUnitLine(tt) end)
elseif GameTooltip and GameTooltip.HookScript then
  GameTooltip:HookScript("OnTooltipSetUnit", S.AddUnitLine)
end
