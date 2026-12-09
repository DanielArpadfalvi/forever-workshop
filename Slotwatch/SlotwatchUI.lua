-- Slotwatch window: your count as pips, the next free slot, recent instances and the group board.
local S = Slotwatch
local ui

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

local function colorFor(d)
  if not d then return "|cff808080" end
  if d.capped or d.used >= d.cap then return "|cffff6060" end
  if d.cap - d.used <= 2 then return "|cffffd060" end
  return "|cff60ff80"
end

function S.Lines()
  local db = S.db
  local used, wait, day, capped = S.Status()
  local lines = {}
  local pips = {}
  for i = 1, db.hourCap do pips[#pips + 1] = (i <= used) and "|cffd9b45a#|r" or "|cff505050#|r" end
  lines[#lines + 1] = "|cffffffffThis hour:|r " .. table.concat(pips, " ") .. string.format("  %d/%d", used, db.hourCap)
  if capped then
    lines[#lines + 1] = "|cffff6060The server said you are at the cap.|r"
  end
  if wait > 0 then
    lines[#lines + 1] = string.format("Next free slot at |cffffffff%s|r (in %s)", S.clock(time() + wait), S.span(wait))
  else
    lines[#lines + 1] = string.format("|cff60ff80%d slot%s free now|r", db.hourCap - used, db.hourCap - used == 1 and "" or "s")
  end
  if db.dayCap > 0 then lines[#lines + 1] = string.format("Today: %d/%d", day, db.dayCap) end

  lines[#lines + 1] = " "
  lines[#lines + 1] = "|cffd9b45aGroup|r"
  if not IsInGroup() then
    lines[#lines + 1] = "|cff808080Not in a group.|r"
  else
    for _, r in ipairs(S.Roster()) do
      local d = r.data
      if d then
        local s = string.format("%s%s|r  %d/%d", colorFor(d), r.name, d.used, d.cap)
        if d.capped or d.used >= d.cap then s = s .. "  free in " .. S.span(d.wait) end
        lines[#lines + 1] = s
      else
        lines[#lines + 1] = "|cff808080" .. r.name .. "  no Slotwatch|r"
      end
    end
  end

  lines[#lines + 1] = " "
  lines[#lines + 1] = "|cffd9b45aLast hour|r"
  local any = false
  for i = #db.entries, 1, -1 do
    local e = db.entries[i]
    if time() - e.t < S.HOUR then
      any = true
      lines[#lines + 1] = string.format("%s  %s  |cff808080%s, frees at %s|r", S.clock(e.t), e.name, e.char or "?", S.clock(e.t + S.HOUR))
    end
  end
  if not any then lines[#lines + 1] = "|cff808080No instances in the last hour.|r" end
  return lines
end

function S.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(table.concat(S.Lines(), "\n"))
  ui.list:SetHeight(math.max(1, ui.text.GetStringHeight and (ui.text:GetStringHeight() + 8) or 300))
  local lead = not IsInGroup() or UnitIsGroupLeader("player")
  ui.resetBtn:SetShown(lead)
  ui.postBtn:SetShown(IsInGroup())
  ui.checkBtn:SetShown(IsInGroup())
end

local ticks = 0
function S.Tick()
  ticks = ticks + 1
  if ticks % 15 == 0 then S.Refresh() end
end

function S.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "SlotwatchFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(340, 360)
  ui:SetPoint("CENTER", 260, 40)
  ui:SetFrameStrata("MEDIUM")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving)
  ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "SlotwatchFrame")
  ui:SetScript("OnShow", function() S.Refresh() end)

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Slotwatch")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.close = close

  local scroll = CreateFrame("ScrollFrame", "SlotwatchScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -36); scroll:SetSize(292, 280)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(292, 1)
  scroll:SetScrollChild(ui.list)
  ui.text = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 4, -4); ui.text:SetWidth(284); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(3) end

  ui.checkBtn = button(ui, "Check group", 96, function() S.Query(); C_Timer.After(2, S.Refresh) end)
  ui.checkBtn:SetPoint("BOTTOMLEFT", 12, 12)
  ui.postBtn = button(ui, "Post", 56, function() S.Slash("post") end)
  ui.postBtn:SetPoint("LEFT", ui.checkBtn, "RIGHT", 4, 0)
  ui.resetBtn = button(ui, "Reset instances", 116, function() S.ResetRequest(); S.Refresh() end)
  ui.resetBtn:SetPoint("LEFT", ui.postBtn, "RIGHT", 4, 0)
  ui.resetBtn:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine("Reset instances")
    GameTooltip:AddLine("Warns first if someone in the group could not enter a fresh instance. Click again within 10 seconds to reset anyway.", 1, 1, 1, true)
    GameTooltip:Show()
  end)
  ui.resetBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

function S.Show()
  if not ui then S.CreateUI() end
  ui:Show(); S.Refresh()
end

function S.Hide() if ui then ui:Hide() end end

function S.Toggle()
  if not ui then S.CreateUI() end
  if ui:IsShown() then ui:Hide() else S.Show() end
end

function S.Frame() return ui end
