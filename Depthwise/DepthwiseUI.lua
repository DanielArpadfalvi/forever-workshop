-- Depthwise windows: the main window (/depth) and the recruitment line box (/depth recruit). Both have a close button,
-- close on Esc, never open in combat, sit at strata HIGH and redraw only while shown, when the data or settings change.
local M = Depthwise
local ui, cp
local GREY, WHITE, GREEN, RED, BLUE = "|cff909090", "|cffffffff", "|cff40c040", "|cffff6060", "|cff70b0e0"

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end
local function movable(f)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
end

local function ago(t, now) return M.Ago(t, now) end

-- Main window text ------------------------------------------------------------------------------------------------------
function M.WindowText()
  local now = M.Now()
  local g = M.Guild(false)
  local out = {}
  if not g then
    if M.call(IsInGuild) ~= true then
      out[#out + 1] = GREY .. "You are not in a guild. Data kept for other guilds shows again on a character in that guild.|r"
    else
      out[#out + 1] = GREY .. "No roster read yet. Depthwise reads the guild roster when the game sends it; open the guild window once if it takes long.|r"
    end
    return table.concat(out, "\n")
  end
  local s = M.CachedSummary(g, now)
  out[#out + 1] = BLUE .. "Raid teams for " .. M.esc(g.name or "your guild") .. "|r  " .. GREY .. "(roster read " .. ago(g.lastRead, now) .. ")|r"
  for _, l in ipairs(M.SummaryLines(s, now)) do out[#out + 1] = WHITE .. M.esc(l) .. "|r" end
  out[#out + 1] = ""
  out[#out + 1] = BLUE .. "Active 60s by class|r"
  local parts, missing = {}, {}
  for _, c in ipairs(M.CLASS_ORDER) do
    local n = s.classes[c]
    if n then parts[#parts + 1] = M.CLASS_NAMES[c] .. " " .. n else missing[#missing + 1] = M.CLASS_NAMES[c] end
  end
  if s.classes["?"] then parts[#parts + 1] = "class unknown " .. s.classes["?"] end
  out[#out + 1] = #parts > 0 and table.concat(parts, ", ") or (GREY .. "nobody yet|r")
  if #missing > 0 and #parts > 0 then out[#out + 1] = GREY .. "None at 60: " .. table.concat(missing, ", ") .. " (some classes may not exist for your faction).|r" end
  out[#out + 1] = ""
  out[#out + 1] = BLUE .. "How these numbers are counted|r"
  local notes = {}
  if s.undeclaredHybrids > 0 then
    notes[#notes + 1] = M.plural(s.undeclaredHybrids, "hybrid") .. " at 60 declared no role and " .. (s.undeclaredHybrids == 1 and "is" or "are")
      .. " counted as able to tank or heal by class. A note word (tank, healer, dps) or /depth role makes it firm."
  end
  if s.unknown > 0 then notes[#notes + 1] = M.plural(s.unknown, "member") .. " with unknown activity " .. (s.unknown == 1 and "is" or "are") .. " counted as active." end
  if s.altsUnknown > 0 then notes[#notes + 1] = M.plural(s.altsUnknown, "alt") .. " without a known main " .. (s.altsUnknown == 1 and "is" or "are") .. " counted as a separate player; /depth alt links them." end
  if s.away > 0 then notes[#notes + 1] = M.plural(s.away, "60") .. " not online in the last " .. M.plural(M.db.opts.active, "day") .. " " .. (s.away == 1 and "is" or "are") .. " left out." end
  if s.excluded > 0 then notes[#notes + 1] = M.plural(s.excluded, "member") .. " in left-out ranks." end
  notes[#notes + 1] = "Forecasts use each member's own pace over the last 14 days, as you saw it. They are ranges, not promises."
  local cal = M.CalibratedLevels()
  notes[#notes + 1] = "Level weights: the classic experience curve" .. (cal > 0 and (", corrected for " .. M.plural(cal, "level") .. " by your own characters") or "") .. "."
  for _, l in ipairs(notes) do out[#out + 1] = GREY .. "- " .. l .. "|r" end
  out[#out + 1] = ""
  out[#out + 1] = BLUE .. "Close to 60 (level 40+, active)|r"
  local soon = M.SoonLines(g, now)
  if #soon == 0 then out[#out + 1] = GREY .. "nobody|r" end
  for i, l in ipairs(soon) do
    if i > 15 then out[#out + 1] = GREY .. "/depth soon for the full list|r"; break end
    out[#out + 1] = l
  end
  out[#out + 1] = ""
  local parts2 = {}
  for _, sz in ipairs(M.SIZES) do local t, h = M.Need(sz); parts2[#parts2 + 1] = string.format("%d: %dT %dH", sz, t, h) end
  out[#out + 1] = GREY .. "Minimums " .. table.concat(parts2, ", ") .. " (/depth need). Active = online in the last "
    .. M.plural(M.db.opts.active, "day") .. ". /depth help for all commands.|r"
  return table.concat(out, "\n")
end

function M.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "DepthwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(560, 460)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "DepthwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Depthwise " .. GREY .. "- can your guild field its raids?|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local rec = CreateFrame("Button", "DepthwiseRecruitButton", ui, "UIPanelButtonTemplate")
  rec:SetSize(130, 20); rec:SetPoint("BOTTOMRIGHT", -12, 10); rec:SetText("Recruitment line")
  rec:SetScript("OnClick", function() M.Slash("recruit") end)
  ui.recruit = rec
  local scroll = CreateFrame("ScrollFrame", "DepthwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 36)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(510, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(510); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui:SetScript("OnShow", function() M.Render() end)
  return ui
end

-- Redraw only while the window is open, and never in combat (the summary is real work): once combat ends instead.
function M.Render()
  if not ui or not ui:IsShown() then return false end
  if M.InCombat() then ui.dirty = true; return false end
  ui.dirty = nil
  ui.body:SetText(M.WindowText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function M.RenderLater()
  if ui and ui.dirty then return M.Render() end
  return false
end

function M.Toggle()
  if M.InCombat() then return false end
  M.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
  return true
end
function M.WindowShown() return ui ~= nil and ui:IsShown() end

-- Recruitment line box ---------------------------------------------------------------------------------------------------
function M.BuildCopy()
  if cp then return cp end
  cp = CreateFrame("Frame", "DepthwiseCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  cp:SetSize(520, 110)
  cp:SetPoint("CENTER", 0, -60)
  cp:SetFrameStrata("HIGH")
  movable(cp); backdrop(cp)
  cp:Hide()
  tinsert(UISpecialFrames, "DepthwiseCopy")
  cp.title = cp:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  cp.title:SetPoint("TOPLEFT", 12, -10)
  cp.title:SetText("Depthwise " .. GREY .. "- recruitment line (Ctrl+C, then paste where you want it)|r")
  local close = CreateFrame("Button", nil, cp, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local box = CreateFrame("EditBox", "DepthwiseCopyBox", cp)
  box:SetMultiLine(true); box:SetAutoFocus(false); box:SetFontObject("ChatFontNormal"); box:SetWidth(490)
  box:SetPoint("TOPLEFT", 14, -36); box:SetPoint("BOTTOMRIGHT", -14, 12)
  box:SetScript("OnEscapePressed", function() cp:Hide() end)
  -- never keep the keyboard once the box is gone (Esc via UISpecialFrames, the X, Alt+Z)
  cp:SetScript("OnHide", function() if box.ClearFocus then box:ClearFocus() end end)
  -- the text is ours: typing into the box does not change it
  box:SetScript("OnTextChanged", function(self, user) if user and cp.text then self:SetText(cp.text) end end)
  cp.box = box
  return cp
end

function M.ShowCopy(text)
  if not text or M.InCombat() then return false end
  M.BuildCopy()
  cp.text = text
  cp.box:SetText(text)
  cp:Show()
  if cp.box.HighlightText then cp.box:HighlightText() end
  if cp.box.SetFocus then cp.box:SetFocus() end
  return true
end
function M.CopyShown() return cp ~= nil and cp:IsShown() end

function M.HideAll()
  if ui then ui:Hide() end
  if cp then cp:Hide() end
end

function M.InitUI()
  if M.uiReady then return end
  M.uiReady = true
  M.OnChange(function() M.Render() end)
end
