-- Gapwise window and tooltip line.
-- Window (/gap): the dungeon in focus with its enemy levels, one row per group member with their share of kill XP
-- compared to solo, the verdict, and buttons: browse dungeons, LFG line (into your chat box), Tell group (party
-- message on your click). Never opens by itself. Tooltip: one line on enemies out of combat, by default only
-- while you are in a group.
local C = Gapwise
local ui
local ROW_H = 15
local MAX_ROWS = 10
local WIDTH = 400

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

-- Text of one member row: share of solo kill XP and the reason when it is cut.
function C.RowText(r)
  local reason = r.share.reason
  if reason == "max" then return "|cff999999max level|r" end
  if reason == "none" or not r.pct then return "-" end
  local color = r.pct >= 60 and "|cff60ff60" or (r.pct > 0 and "|cffffd060" or "|cffff6040")
  local txt = color .. r.pct .. "% of solo|r"
  if reason ~= "ok" then txt = txt .. " |cff999999(" .. C.REASON[reason] .. ")|r" end
  return txt
end

-- Steps the planned dungeon through the list (dir +1 / -1). Not while you are inside one.
function C.StepPlan(dir)
  local list = C.AllDungeons()
  if #list == 0 then return nil end
  local idx = 0
  if C.plan then
    for i, d in ipairs(list) do if d.name == C.plan.name then idx = i end end
  else
    -- start near the group's lowest leveling member
    local low = C.RefLevel(C.Roster(), nil) or 1
    for i, d in ipairs(list) do if C.Range(d).hi >= low then idx = i - (dir > 0 and 1 or 0); break end end
  end
  idx = idx + dir
  if idx < 1 then idx = #list elseif idx > #list then idx = 1 end
  C.plan = list[idx]
  C.ResetAlerts()
  C.RefreshWindow()
  return C.plan
end

function C.ApplyPosition()
  if not ui then return end
  ui:ClearAllPoints()
  local p = C.db and C.db.pos
  if p and p[1] then ui:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
  else ui:SetPoint("CENTER", UIParent, "CENTER", 0, 80) end
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Frame", nil, ui)
  r:SetSize(WIDTH - 24, ROW_H)
  r:SetPoint("TOPLEFT", ui.rowAnchor, "BOTTOMLEFT", 0, -(i - 1) * ROW_H)
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.name:SetPoint("LEFT", 2, 0); r.name:SetWidth(170); r.name:SetJustifyH("LEFT")
  r.level = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.level:SetPoint("LEFT", 176, 0); r.level:SetWidth(24); r.level:SetJustifyH("RIGHT")
  r.info = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.info:SetPoint("RIGHT", -2, 0); r.info:SetWidth(170); r.info:SetJustifyH("RIGHT")
  ui.rows[i] = r
  return r
end

function C.CreateWindow()
  if ui or not CreateFrame or not UIParent then return ui end
  ui = CreateFrame("Frame", "GapwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  C.window = ui
  ui:SetSize(WIDTH, 300)
  ui:SetFrameStrata("DIALOG")
  ui:SetClampedToScreen(true)
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", function(self) self:StartMoving() end)
  ui:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if self.SetUserPlaced then self:SetUserPlaced(false) end
    local point, _, rel, x, y = self:GetPoint()
    if point then C.db.pos = { point, rel or point, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) } end
  end)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  tinsert(UISpecialFrames, "GapwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Gapwise: does this group cost XP?")
  local close = CreateFrame("Button", "GapwiseFrameClose", ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.close = close
  ui.context = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.context:SetPoint("TOPLEFT", 12, -30); ui.context:SetWidth(WIDTH - 24); ui.context:SetJustifyH("LEFT")
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ui.header:SetPoint("TOPLEFT", ui.context, "BOTTOMLEFT", 0, -8); ui.header:SetWidth(WIDTH - 24); ui.header:SetJustifyH("LEFT")
  ui.rowAnchor = ui.header
  ui.rows = {}
  ui.more = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.verdict = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.verdict:SetWidth(WIDTH - 24); ui.verdict:SetJustifyH("LEFT")
  if ui.verdict.SetSpacing then ui.verdict:SetSpacing(2) end
  ui.prev = button(ui, "<", 26, function() C.StepPlan(-1) end)
  ui.prev:SetPoint("BOTTOMLEFT", 10, 10)
  ui.nextB = button(ui, ">", 26, function() C.StepPlan(1) end)
  ui.nextB:SetPoint("LEFT", ui.prev, "RIGHT", 2, 0)
  ui.clear = button(ui, "Clear plan", 80, function() C.plan = nil; C.RefreshWindow() end)
  ui.clear:SetPoint("LEFT", ui.nextB, "RIGHT", 4, 0)
  ui.tell = button(ui, "Tell group", 84, function() C.Tell() end)
  ui.tell:SetPoint("BOTTOMRIGHT", -10, 10)
  ui.lfg = button(ui, "LFG line", 76, function() C.OpenChat(C.LfgLine()) end)
  ui.lfg:SetPoint("RIGHT", ui.tell, "LEFT", -4, 0)
  ui:SetScript("OnShow", function() C.RefreshWindow() end)
  C.ApplyPosition()
  ui:Hide()
  return ui
end

function C.RefreshWindow()
  if not ui or not ui:IsShown() or not C.db then return end
  local s = C.Summary()
  C.lastSummary = s
  if s.target then
    ui.context:SetText(string.format("%s%s: %s", s.target.here and "Here: " or "Planned: ", s.target.name, C.RangeText(s.range)))
  else
    ui.context:SetText("No dungeon in focus: use < > to plan one, or enter a dungeon.")
  end
  ui.header:SetText(s.ref and string.format("Member, level, kill XP compared to solo (enemy level %d)", s.ref) or "Member, level")
  local shown = math.min(#s.rows, MAX_ROWS)
  for i = 1, shown do
    local r, row = getRow(i), s.rows[i]
    r.name:SetText(classColor(row.member.class) .. row.member.name .. "|r" .. (row.member.me and " |cff999999(you)|r" or ""))
    r.level:SetText(tostring(row.member.level))
    r.info:SetText(C.RowText(row))
    r:Show()
  end
  for i = shown + 1, #ui.rows do ui.rows[i]:Hide() end
  local last = shown > 0 and ui.rows[shown] or ui.header
  if #s.rows > MAX_ROWS then
    ui.more:SetText(string.format("... and %d more", #s.rows - MAX_ROWS))
    ui.more:ClearAllPoints(); ui.more:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 2, -2); ui.more:Show()
    last = ui.more
  else ui.more:Hide() end
  ui.verdict:ClearAllPoints(); ui.verdict:SetPoint("TOPLEFT", last, "BOTTOMLEFT", 0, -10)
  ui.verdict:SetText(table.concat(s.lines, "\n"))
  local inside = s.target and s.target.here
  ui.prev:SetEnabled(not inside); ui.nextB:SetEnabled(not inside); ui.clear:SetEnabled(C.plan ~= nil and not inside)
  ui.lfg:SetEnabled(s.target ~= nil and s.range ~= nil)
  ui.tell:SetEnabled(#s.members > 1)
  local h = 30 + 14 + 8 + 14 + shown * ROW_H + (#s.rows > MAX_ROWS and 14 or 0) + 10 + (ui.verdict:GetStringHeight() or 40) + 44
  ui:SetHeight(math.max(160, h))
end

function C.ToggleWindow()
  C.CreateWindow()
  if not ui then C.PrintSummary(); return end
  if ui:IsShown() then ui:Hide() else ui:Show(); C.RefreshWindow() end
end

function C.HideWindow() if ui then ui:Hide() end end

---------------------------------------------------------------------------------------------------------------
-- Tooltip line on enemies
---------------------------------------------------------------------------------------------------------------
local ELITE = { elite = true, rareelite = true, worldboss = true }

-- Your measured share of the classic solo value for the calibration of absolute numbers (nil until 10 kills).
local function calibration(instance)
  local b = C.db.stats[instance and "dungeon_solo" or "world_solo"]
  if b and b.n >= 10 and b.solo > 0 then return b.got / b.solo end
  return nil
end

-- The line for an enemy unit, or nil.
function C.TooltipLine(unit)
  if not C.db or C.IsPaused() or C.db.tooltip == "off" then return nil end
  if InCombatLockdown and InCombatLockdown() then return nil end
  local safe = C.safe
  if not unit or safe(UnitIsPlayer, unit) ~= false or safe(UnitCanAttack, "player", unit) ~= true then return nil end
  local level = safe(UnitLevel, unit)
  if type(level) ~= "number" or level <= 0 then return nil end
  local members = C.Roster()
  local me = C.Me(members)
  if not me then return nil end
  local grouped = #members > 1
  if not grouped and C.db.tooltip ~= "always" then return nil end
  local ctx = C.Context()
  local elite = ELITE[safe(UnitClassification, unit) or ""] and true or false
  local sh = C.Share(members, me, level, elite, ctx)
  if sh.reason == "max" or sh.reason == "grey" or sh.reason == "none" then return nil end
  if sh.reason == "gap" then
    return string.format("Gapwise: no XP in this group (%s is level %d, 12-level rule)", sh.by.me and "you are" or sh.by.name, sh.by.level)
  end
  local cal = calibration(ctx.instance)
  local amount = cal and string.format("~%d XP, ", math.floor(sh.xp * cal + 0.5)) or ""
  if sh.reason == "greyhigh" then
    return string.format("Gapwise: %shalf share (grey to %s, %d)", amount, sh.by.name, sh.by.level)
  end
  if not grouped then
    return cal and string.format("Gapwise: ~%d XP", math.floor(sh.xp * cal + 0.5)) or string.format("Gapwise: ~%d XP (classic value)", sh.xp)
  end
  return string.format("Gapwise: %sabout %d%% of your solo XP in this group", amount, math.floor(sh.xp / sh.solo * 100 + 0.5))
end

local function addUnit(tt)
  if not tt or not tt.GetUnit then return end
  local okk, _, unit = pcall(tt.GetUnit, tt)
  if not okk or type(unit) ~= "string" or C.secret(unit) then return end
  local okLine, line = pcall(C.TooltipLine, unit)
  if okLine and line then tt:AddLine(line, 0.5, 0.83, 1, true) end
end
C.AddUnitLines = addUnit

function C.HookTooltip()
  if C.tooltipHooked then return end
  C.tooltipHooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) addUnit(tt) end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetUnit", addUnit)
  end
end

function C.InitUI()
  C.HookTooltip()
end
