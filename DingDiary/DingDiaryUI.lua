-- Ding Diary window: the current page, the card of the last level, and every level so far.
local D = DingDiary
local ui, card
local cardToken = 0

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

function D.Lines()
  local c = D.Char()
  D.Tick()
  local p = c.page
  local lines = {}
  lines[#lines + 1] = string.format("|cffffffffLevel %d so far|r  %s, %d quests, %d deaths, +%s", p.level, D.Span(p.played), p.quests, p.deaths, D.Money(p.gold))
  lines[#lines + 1] = " "
  if #c.history == 0 then
    lines[#lines + 1] = "|cff808080Your first page is being written. Ding to see the card.|r"
    return lines
  end
  local fastest, slowest = D.Records(c)
  local maxPlayed = 1
  for _, h in ipairs(c.history) do if (h.played or 0) > maxPlayed then maxPlayed = h.played end end
  lines[#lines + 1] = "|cffffc857Your levels|r"
  for i = #c.history, 1, -1 do
    local h = c.history[i]
    local n = math.max(1, math.floor((h.played or 0) / maxPlayed * 12 + 0.5))
    local bar = string.rep("|", n)
    local mark = (h == fastest and " |cff60ff80fastest|r") or (h == slowest and " |cffff9060slowest|r") or ""
    lines[#lines + 1] = string.format("%2d  |cffffc857%s|r  %s  |cff808080%dq %dd|r%s%s", h.level + 1, bar, D.Span(h.played), h.quests or 0, h.deaths or 0, h.partial and " |cff808080*|r" or "", mark)
  end
  return lines
end

function D.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(table.concat(D.Lines(), "\n"))
  ui.list:SetHeight(math.max(1, ui.text.GetStringHeight and (ui.text:GetStringHeight() + 8) or 300))
end

function D.CreateUI()
  if ui then return end
  ui = CreateFrame("Frame", "DingDiaryFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(330, 360); ui:SetPoint("CENTER", 0, 40); ui:SetFrameStrata("MEDIUM")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  backdrop(ui); ui:Hide()
  tinsert(UISpecialFrames, "DingDiaryFrame")
  ui:SetScript("OnShow", function() D.Refresh() end)
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Ding Diary")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "DingDiaryScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -36); scroll:SetSize(282, 310)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(282, 1)
  scroll:SetScrollChild(ui.list)
  ui.text = ui.list:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 4, -4); ui.text:SetWidth(274); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")
  if ui.text.SetSpacing then ui.text:SetSpacing(3) end
end

-- The level-up card: shows for 12 seconds, click to close.
function D.ShowCard(p, c)
  if not card then
    card = CreateFrame("Button", "DingDiaryCard", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    card:SetSize(300, 130); card:SetPoint("TOP", 0, -160); card:SetFrameStrata("HIGH")
    backdrop(card)
    card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    card.text:SetPoint("TOPLEFT", 14, -12); card.text:SetWidth(272); card.text:SetJustifyH("LEFT")
    if card.text.SetSpacing then card.text:SetSpacing(3) end
    card:SetScript("OnClick", function(self) self:Hide() end)
    card.close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
    card.close:SetSize(22, 22); card.close:SetPoint("TOPRIGHT", -2, -2)
    card.close:SetScript("OnClick", function() card:Hide() end)
    tinsert(UISpecialFrames, "DingDiaryCard")
  end
  local lines = D.Card(p, c)
  card.text:SetText(table.concat(lines, "\n"))
  card:SetHeight(30 + #lines * 17)
  card:Show()
  -- a second ding within 12 s gets its full 12 s: only the newest card's timer hides it
  cardToken = cardToken + 1
  local token = cardToken
  if C_Timer and C_Timer.After then C_Timer.After(12, function() if cardToken == token then card:Hide() end end) end
end

function D.CardFrame() return card end
function D.HideAll() if card then card:Hide() end; if ui then ui:Hide() end end

function D.Show()
  if not ui then D.CreateUI() end
  ui:Show(); D.Refresh()
end

function D.Toggle()
  if not ui then D.CreateUI() end
  if ui:IsShown() then ui:Hide() else D.Show() end
end

function D.Frame() return ui end
