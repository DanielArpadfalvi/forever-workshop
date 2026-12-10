-- Burnbook report window: tonight, this raid week, the last nights and the plan for the next raid.
-- Opens only when you ask (/burnbook), never in combat; it steps aside when combat starts and comes back after it
-- if it was open. Close X and Esc close it; Alt+Z (the whole interface hidden) is not a close. Draggable, the
-- position is kept. Redrawn only while shown. No timers.
local B = Burnbook
local ui
local GREY, WHITE, GOLD, ORANGE = "|cff909090", "|cffffffff", "|cffd4a017", "|cffe0703c"

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

function B.WindowText()
  if not B.char then return "" end
  local out = {}
  for _, l in ipairs(B.ReportLines()) do
    if l == "" then out[#out + 1] = ""
    elseif l:find("^   ") then out[#out + 1] = GREY .. l .. "|r"
    elseif l:find("^Next raid") then out[#out + 1] = GOLD .. l .. "|r"
    else out[#out + 1] = WHITE .. l .. "|r" end
  end
  local prices = B.PriceLines()
  if #prices > 0 then
    out[#out + 1] = ""
    out[#out + 1] = WHITE .. "Prices used (today's prices, for every night):|r"
    for i, l in ipairs(prices) do
      if i > 20 then out[#out + 1] = GREY .. "   " .. (#prices - 20) .. " more: " .. B.CMD .. " prices|r"; break end
      out[#out + 1] = GREY .. l .. "|r"
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Only drops in your bags that nothing else explains are counted. A use with no price is not counted as zero. Burnbook never searches or buys at the auction house.|r"
  return table.concat(out, "\n")
end

local function savePos(self)
  local ok, point, _, rel, x, y = pcall(self.GetPoint, self)
  if ok and type(point) == "string" and B.num(x) and B.num(y) then
    B.db.pos = { point = point, rel = type(rel) == "string" and rel or point, x = x, y = y }
  end
end

local function place()
  ui:ClearAllPoints()
  local p = B.db and B.db.pos
  if p then ui:SetPoint(p.point, UIParent, p.rel, p.x, p.y) else ui:SetPoint("CENTER", UIParent, "CENTER", 0, 40) end
end

function B.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "BurnbookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(520, 460)
  ui:SetFrameStrata("HIGH")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton"); ui:SetClampedToScreen(true)
  ui:SetScript("OnDragStart", ui.StartMoving)
  ui:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self) end)
  backdrop(ui)
  place()
  ui:Hide()
  tinsert(UISpecialFrames, "BurnbookFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Burnbook " .. ORANGE .. "- what your raid nights cost|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 0, 0)
  ui.close = close
  local scroll = CreateFrame("ScrollFrame", "BurnbookScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 14)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(470, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(470); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui:SetScript("OnShow", function() B.Render() end)
  ui:SetScript("OnHide", function(self)
    -- Alt+Z hides the whole interface and fires OnHide, but the window is still "shown": that is not a close
    if self:IsShown() then return end
    if not B.session.hidingForCombat then B.session.reopenAfterCombat = nil end
    self.body:SetText("")   -- nothing kept or redrawn while closed
  end)
  return ui
end

function B.IsShown() return ui ~= nil and ui:IsShown() and true or false end

function B.Render()
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(B.WindowText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function B.ToggleWindow()
  if B.IsShown() then ui:Hide(); return end
  if B.InCombat() then B.say("the window opens after combat."); return end
  B.BuildUI()
  ui:Show()
end

function B.HideWindow()
  B.session.reopenAfterCombat = nil
  if ui and ui:IsShown() then ui:Hide() end
end

function B.InitUI()
  B.OnChange(function(what)
    if what == "combat" then
      if B.InCombat() then
        if B.IsShown() then
          B.session.hidingForCombat = true
          ui:Hide()
          B.session.hidingForCombat = nil
          B.session.reopenAfterCombat = true
        end
      elseif B.session.reopenAfterCombat then
        B.session.reopenAfterCombat = nil
        if not B.Paused() and ui then ui:Show() end
      end
      return
    end
    if B.InCombat() then return end
    B.Render()
  end)
end
