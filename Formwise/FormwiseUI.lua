-- Formwise window: one block per form bar you have (Cat, Prowl, Bear, Moonkin) with what is missing, what can't
-- be used in that form, and a button that fills the empty slots of that bar. Opens only with /forms, closes with
-- the X or Esc, redraws while open when your spells or bars change. The button is the only thing that changes
-- your bars, and it never overwrites a slot.
local F = Formwise
local ui
local W = 400
local BLOCKS = 4

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 20); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

local function makeBlock(i)
  local b = {}
  b.head = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  b.head:SetJustifyH("LEFT")
  b.body = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.body:SetJustifyH("LEFT"); b.body:SetJustifyV("TOP"); b.body:SetWidth(W - 130)
  b.fill = button(ui, "Fill empty slots", 110, function() if b.key then F.PlaceAndSay(b.key) end end)
  ui.blocks[i] = b
  return b
end

function F.BuildUI()
  if ui or not CreateFrame or not UIParent then return ui end
  ui = CreateFrame("Frame", "FormwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  F.ui = ui
  ui:SetSize(W, 300)
  ui:SetFrameStrata("DIALOG")
  ui:SetClampedToScreen(true)
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", function(self) self:StartMoving() end)
  ui:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if self.SetUserPlaced then self:SetUserPlaced(false) end
    local point, _, rel, x, y = self:GetPoint()
    if point and F.db then F.db.pos = { point, rel or point, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) } end
  end)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  if UISpecialFrames then tinsert(UISpecialFrames, "FormwiseFrame") end
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Formwise")
  ui.title = title
  ui.close = CreateFrame("Button", "FormwiseFrameClose", ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", 0, 0)
  ui.close:SetScript("OnClick", function() ui:Hide() end)
  ui.sub = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.sub:SetPoint("TOPLEFT", 12, -32); ui.sub:SetWidth(W - 24); ui.sub:SetJustifyH("LEFT")
  ui.sub:SetText("Your druid form bars, checked against the abilities you know.")
  ui.foot = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.foot:SetWidth(W - 24); ui.foot:SetJustifyH("LEFT")
  ui.blocks = {}
  for i = 1, BLOCKS do makeBlock(i) end
  F.ApplyPosition()
  return ui
end

function F.ApplyPosition()
  if not ui then return end
  ui:ClearAllPoints()
  local p = F.db and F.db.pos
  if p and p[1] then ui:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
  else ui:SetPoint("CENTER", UIParent, "CENTER", 0, 60) end
end

-- Text of each block, also what the tests read: { key, head, body }
function F.WindowLines()
  local out = {}
  for _, a in ipairs(F.AuditAll()) do
    local head = string.format("%s bar  |cff888888slots %d-%d, %d/12 used%s|r", a.label, a.first, a.last, a.used,
      a.ignored > 0 and string.format(", %d ignored", a.ignored) or "")
    out[#out + 1] = { key = a.key, head = head, body = table.concat(F.Describe(a), "\n"), missing = #a.missing, empty = a.empty }
  end
  return out
end

function F.Refresh()
  if not ui or not ui:IsShown() then return end
  local lines = F.WindowLines()
  local y = 52
  for i = 1, BLOCKS do
    local b, l = ui.blocks[i], lines[i]
    if l then
      b.key = l.key
      b.head:ClearAllPoints(); b.head:SetPoint("TOPLEFT", 12, -y); b.head:SetText(l.head); b.head:Show()
      b.body:ClearAllPoints(); b.body:SetPoint("TOPLEFT", 16, -(y + 16)); b.body:SetText(l.body); b.body:Show()
      b.fill:ClearAllPoints(); b.fill:SetPoint("TOPRIGHT", -12, -(y + 12))
      local canFill = l.missing > 0 and l.empty > 0 and not F.InCombat()
      if b.fill.SetEnabled then b.fill:SetEnabled(canFill) end
      b.fill:Show()
      local h = (b.body.GetStringHeight and b.body:GetStringHeight()) or 12
      if type(h) ~= "number" or h < 12 then h = 12 end
      if h > 60 then h = 60 end
      y = y + 22 + h + 10
    else
      b.key = nil
      b.head:Hide(); b.body:Hide(); b.fill:Hide()
    end
  end
  if #lines == 0 then
    ui.blocks[1].head:ClearAllPoints(); ui.blocks[1].head:SetPoint("TOPLEFT", 12, -y)
    ui.blocks[1].head:SetText("No form bars yet: you learn Bear Form at level 10."); ui.blocks[1].head:Show()
    y = y + 24
  end
  local foot = "Fill only uses empty slots and never works in combat.  /forms ignore <form> <spell> stops expecting one."
  if F.Forms().prowl and F.ProwlSeparate() == nil then
    foot = "Prowl once out of combat so Formwise can confirm your stealth bar.\n" .. foot
  end
  ui.foot:ClearAllPoints(); ui.foot:SetPoint("TOPLEFT", 12, -y); ui.foot:SetText(foot)
  ui.shownBlocks = #lines
  ui:SetHeight(y + 44)
end

function F.ShowWindow()
  F.BuildUI()
  if not ui then return F.Report() end
  if ui:IsShown() then ui:Hide(); return end
  ui:Show()
  F.Refresh()
end

function F.HideWindow() if ui then ui:Hide() end end
