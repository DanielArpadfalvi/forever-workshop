-- Cuewise: the big center text and a settings window with large, simple controls.
local C = Cuewise
local big, ui

-- Big text -------------------------------------------------------------------------------------------------------------------
local function buildBig()
  big = CreateFrame("Frame", "CuewiseBig", UIParent)
  big:SetSize(900, 120)
  big:SetPoint("CENTER", 0, 180)
  big:SetFrameStrata("HIGH")
  big.text = big:CreateFontString(nil, "OVERLAY")
  big.text:SetPoint("CENTER")
  big.text:SetWidth(880)
  -- A small x dismisses the cue early; only the x takes the mouse, the rest of the text stays click-through.
  local x = CreateFrame("Button", nil, big, "UIPanelCloseButton")
  x:SetSize(24, 24); x:SetPoint("TOPRIGHT", -2, -2)
  x:SetScript("OnClick", function() big:Hide() end)
  big.close = x
  tinsert(UISpecialFrames, "CuewiseBig")
  big:Hide()
  big:SetScript("OnUpdate", function(self, elapsed)
    self.left = (self.left or 0) - elapsed
    if self.left <= 0 then self:Hide()
    elseif self.left < 0.6 then self:SetAlpha(self.left / 0.6) end
  end)
end

function C.ShowBig(text)
  if not big then buildBig() end
  local col = C.COLORS[C.db.colors] or C.COLORS.yellow
  big.text:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", C.db.textSize, "THICKOUTLINE")
  big.text:SetTextColor(col[1], col[2], col[3])
  big.text:SetText(text)
  big.left = 3
  big:SetAlpha(1)
  big:Show()
end

-- Settings window ----------------------------------------------------------------------------------------------------------------
local TOGGLES = {
  { "plates", "Mark quest mobs above their nameplates" },
  { "mouseover", "Cue what the cursor touches" },
  { "gather", "Include herbs, ores and fishing pools" },
  { "progress", "Cue quest progress and quests ready to turn in" },
  { "sound", "Play a sound with every cue" },
  { "speech", "Read cues aloud" },
}

function C.Refresh()
  if not ui or not ui:IsShown() then return end
  for _, b in ipairs(ui.toggles) do
    local on = C.db[b.key]
    b:SetText((on and "|cff40ff40ON|r  " or "|cffff6060OFF|r  ") .. b.label)
  end
  ui.sizeText:SetText("Text size " .. C.db.textSize .. "   Marker size " .. C.db.markerSize .. "   Color " .. C.db.colors)
  C.Rebuild()
  local names = {}
  for _, t in pairs(C.state.targets) do names[#names + 1] = t.name end
  table.sort(names)
  ui.targets:SetText(#names > 0 and ("Looking for: " .. table.concat(names, ", ")) or "No quest targets right now.")
end

local function button(parent, label, w, h, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h); b:SetText(label); b:SetScript("OnClick", onClick)
  local fs = b.GetFontString and b:GetFontString()
  if type(fs) == "table" and fs.SetFont then fs:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 16, "") end
  return b
end

function C.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "CuewiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(560, 470)
  ui:SetPoint("CENTER", 0, 0)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "CuewiseFrame")

  local title = ui:CreateFontString(nil, "OVERLAY")
  title:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 24, "OUTLINE")
  title:SetTextColor(1, 0.92, 0.1)
  title:SetPoint("TOPLEFT", 14, -12); title:SetText("Cuewise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

  ui.toggles = {}
  local y = -50
  for _, t in ipairs(TOGGLES) do
    local key = t[1]
    local b = button(ui, t[2], 520, 34, function() C.Slash(key) end)
    b.key, b.label = key, t[2]
    b:SetPoint("TOPLEFT", 20, y); y = y - 40
    ui.toggles[#ui.toggles + 1] = b
  end

  ui.sizeText = ui:CreateFontString(nil, "OVERLAY")
  ui.sizeText:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 16, "")
  ui.sizeText:SetPoint("TOPLEFT", 20, y - 6)
  y = y - 34
  local x = 20
  for _, spec in ipairs({ { "Text -", "size", -4 }, { "Text +", "size", 4 }, { "Marker -", "marker", -4 }, { "Marker +", "marker", 4 } }) do
    local b = button(ui, spec[1], 120, 32, function()
      local key = spec[2] == "size" and "textSize" or "markerSize"
      C.Slash(spec[2] .. " " .. math.max(20, math.min(80, C.db[key] + spec[3])))
    end)
    b:SetPoint("TOPLEFT", x, y); x = x + 128
  end
  y = y - 40
  x = 20
  for _, col in ipairs({ "yellow", "cyan", "white" }) do
    local b = button(ui, col, 120, 32, function() C.Slash("color " .. col) end)
    b:SetPoint("TOPLEFT", x, y); x = x + 128
  end
  local test = button(ui, "Test cue", 120, 32, function() C.Slash("test") end)
  test:SetPoint("TOPLEFT", x, y)

  ui.targets = ui:CreateFontString(nil, "OVERLAY")
  ui.targets:SetFont(STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF", 14, "")
  ui.targets:SetPoint("TOPLEFT", 20, y - 44); ui.targets:SetWidth(520); ui.targets:SetJustifyH("LEFT")
  ui:SetScript("OnShow", C.Refresh)
end

function C.HideAll() if big then big:Hide() end; if ui then ui:Hide() end end
function C.Show() if not ui then C.BuildUI() end; ui:Show(); C.Refresh() end
function C.Toggle() if not ui then C.BuildUI() end; if ui:IsShown() then ui:Hide() else C.Show() end end
C.OnChange(function() C.Refresh() end)
