-- Pacekeeper window: pace summary, a progress bar of bosses, the boss list and break controls.
local P = Pacekeeper
local ui

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

function P.Lines()
  local lines = {}
  local p = P.Pace()
  if not p then
    lines[#lines + 1] = "|cff808080No raid night running. It starts when you enter a raid or pull a boss, or with /pace start.|r"
    lines[#lines + 1] = " "
    lines[#lines + 1] = "Planned end: |cffffffff" .. P.db.endAt .. "|r  (/pace end 23:30)"
  else
    lines[#lines + 1] = string.format("|cffffffff%s|r  started %s, planned end %s", p.raid, P.clock(p.start), p.endAt and P.clock(p.endAt) or "?")
    local bar = {}
    local total = p.total or math.max(p.kills, 1)
    for i = 1, total do bar[#bar + 1] = (i <= p.kills) and "|cff8fd0ff#|r" or "|cff505050#|r" end
    lines[#lines + 1] = table.concat(bar, " ") .. string.format("  %d/%s", p.kills, p.total or "?")
    if p.avg then lines[#lines + 1] = string.format("Average %s per boss (breaks left out)", P.span(p.avg)) end
    if p.finish then
      local color = (p.over and p.over > 60) and "|cffff7060" or "|cff60ff80"
      local tail = ""
      if p.over then tail = p.over > 60 and (" (" .. P.span(p.over) .. " over)") or " (on pace)" end
      lines[#lines + 1] = string.format("Projected finish %s%s%s|r", color, P.clock(p.finish), tail)
    elseif not p.total then
      lines[#lines + 1] = "|cffffd060Boss count unknown: /pace bosses 8|r"
    else
      lines[#lines + 1] = "|cff808080Projection after the first kill.|r"
    end
    lines[#lines + 1] = string.format("Wipes: %d", p.wipes)
    local left = P.BreakLeft()
    if left then lines[#lines + 1] = string.format("|cffffd060Break: %s left, back at %s|r", P.span(left), P.clock(P.db.night.breakUntil)) end
    lines[#lines + 1] = " "
    for i, k in ipairs(P.db.night.kills) do
      lines[#lines + 1] = string.format("%d. %s  |cff808080%s, %s%s|r", i, k.name, P.clock(k.t), k.dur and P.span(k.dur) or "?", k.wipes > 0 and (", " .. k.wipes .. " wipes") or "")
    end
  end
  if #P.db.history > 0 then
    lines[#lines + 1] = " "
    lines[#lines + 1] = "|cff8fd0ffLast nights|r"
    for i = 1, math.min(3, #P.db.history) do
      local h = P.db.history[i]
      lines[#lines + 1] = string.format("%s %s  %d/%s, %d wipes, %s", date("%m-%d", h.start), h.raid, h.kills, h.total or "?", h.wipes, P.span(h.stop - h.start))
    end
  end
  return lines
end

function P.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(table.concat(P.Lines(), "\n"))
  ui.list:SetHeight(math.max(1, ui.text.GetStringHeight and (ui.text:GetStringHeight() + 8) or 300))
  ui.breakBtn:SetText(P.BreakLeft() and "End break" or ("Break " .. P.db.breakLen .. "m"))
  ui.postBtn:SetShown(IsInGroup())
end

local ticks = 0
function P.UITick()
  ticks = ticks + 1
  if ticks % 5 == 0 then P.Refresh() end
end

function P.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "PacekeeperFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(330, 320)
  ui:SetPoint("CENTER", 300, 60)
  ui:SetFrameStrata("MEDIUM")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving)
  ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "PacekeeperFrame")
  ui:SetScript("OnShow", function() P.Refresh() end)

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Pacekeeper")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

  local scroll = CreateFrame("ScrollFrame", "PacekeeperScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -36); scroll:SetSize(282, 240)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(282, 1)
  scroll:SetScrollChild(ui.list)
  ui.text = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 4, -4); ui.text:SetWidth(274); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(3) end

  ui.breakBtn = button(ui, "Break 5m", 90, function()
    if InCombatLockdown() then return end
    if P.BreakLeft() then
      P.EndBreak()
      if IsInGroup() and C_ChatInfo then C_ChatInfo.SendAddonMessage(P.PREFIX, "E", IsInRaid() and "RAID" or "PARTY") end
    else
      P.AnnounceBreak(P.db.breakLen)
    end
    P.Refresh()
  end)
  ui.breakBtn:SetPoint("BOTTOMLEFT", 12, 12)
  ui.postBtn = button(ui, "Post pace", 84, function() P.Slash("post") end)
  ui.postBtn:SetPoint("LEFT", ui.breakBtn, "RIGHT", 4, 0)
  ui.stopBtn = button(ui, "End night", 84, function() P.Slash("stop") end)
  ui.stopBtn:SetPoint("LEFT", ui.postBtn, "RIGHT", 4, 0)
end

function P.Show()
  if not ui then P.CreateUI() end
  ui:Show(); P.Refresh()
end

function P.Toggle()
  if not ui then P.CreateUI() end
  if ui:IsShown() then ui:Hide() else P.Show() end
end

function P.Frame() return ui end
