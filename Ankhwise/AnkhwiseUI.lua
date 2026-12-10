-- Ankhwise card: Reincarnation and Ankhs, the four totem tools, the group's shamans, and the buttons.
-- Close it with the X or Esc. When it opened on its own and you close it, it stays closed for the same problems.
local A = Ankhwise
local card

local function button(parent, text, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

function A.ApplyPosition()
  if not card then return end
  card:ClearAllPoints()
  local p = A.db and A.db.pos
  if p and p[1] then card:SetPoint(p[1], UIParent, p[1], p[2] or 0, p[3] or 0)
  else card:SetPoint("CENTER", UIParent, "CENTER", 260, 60) end
end

function A.BuildCard()
  if card then return card end
  card = CreateFrame("Frame", "AnkhwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  A.card = card
  card:SetSize(340, 300)
  card:SetFrameStrata("DIALOG")
  card:SetClampedToScreen(true)
  card:SetMovable(true); card:EnableMouse(true); card:RegisterForDrag("LeftButton")
  card:SetScript("OnDragStart", card.StartMoving)
  card:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, _, x, y = self:GetPoint()
    if type(point) == "string" then A.db.pos = { point, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) } end
  end)
  if card.SetBackdrop then
    card:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    card:SetBackdropBorderColor(0.25, 0.75, 0.63, 1)
  end
  card:Hide()
  tinsert(UISpecialFrames, "AnkhwiseFrame")

  local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10)
  title:SetText("Ankhwise")
  card.close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
  card.close:SetPoint("TOPRIGHT", 0, 0)

  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.text:SetPoint("TOPLEFT", 14, -38)
  card.text:SetWidth(312)
  card.text:SetJustifyH("LEFT")
  card.text:SetJustifyV("TOP")

  card.buy = button(card, "Buy Ankhs", 150, function()
    local n = A.BuyAnkhs()
    if n > 0 then A.say(string.format("buying %d Ankh%s.", n, n == 1 and "" or "s")) end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, A.Refresh) else A.Refresh() end
  end)
  card.buy:SetPoint("BOTTOMLEFT", 12, 40)
  card.ask = button(card, "Ask group", 100, function() if not A.Ask() then A.say("not in a group.") end end)
  card.ask:SetPoint("BOTTOMLEFT", 12, 12)
  card.tell = button(card, "Tell group", 100, function() A.Tell() end)
  card.tell:SetPoint("LEFT", card.ask, "RIGHT", 6, 0)

  -- closed by the player (X or Esc) after opening on its own: remember, so the same problems do not reopen it
  card:SetScript("OnHide", function()
    if card:IsShown() then return end   -- the whole interface was hidden (Alt+Z): not a close
    if card.auto and not card.closingByAddon then A.OnClosedByUser(card.sig) end
    card.auto, card.closingByAddon = nil, nil
    A.cardReason = nil
  end)
  -- timers count down while it is open
  local elapsed = 0
  card:SetScript("OnUpdate", function(_, e)
    elapsed = elapsed + (e or 0)
    if elapsed < 1 then return end
    elapsed = 0
    A.Refresh()
  end)
  A.ApplyPosition()
  return card
end

function A.Refresh()
  if not card or not card:IsShown() then return end
  local kit = A.Kit()
  card.sig = kit.sig
  card.text:SetText(A.CardText(kit))
  local n = A.ToBuy()
  if n > 0 then
    card.buy:SetText(string.format("Buy %d Ankh%s", n, n == 1 and "" or "s"))
    card.buy:Show()
  else card.buy:Hide() end
  local inGroup = A.Channel() ~= nil
  if inGroup then card.ask:Enable(); card.tell:Enable() else card.ask:Disable(); card.tell:Disable() end
  local h = (card.text.GetStringHeight and card.text:GetStringHeight()) or 200
  if type(h) ~= "number" then h = 200 end
  card:SetHeight(math.max(160, h + 110))
end

-- reason: "instance", "readycheck", "merchant" (opened on its own) or nil (asked for)
function A.ShowCard(reason, kit)
  if A.InCombat() then return false end
  A.BuildCard()
  card.auto = reason ~= nil
  A.cardReason = reason
  card.sig = (kit or A.Kit()).sig
  card:Show()
  A.Refresh()
  return true
end

function A.HideCard()
  if card and card:IsShown() then
    card.closingByAddon = true
    card:Hide()
  end
end

function A.ToggleCard()
  if card and card:IsShown() then A.HideCard() else A.ShowCard(nil) end
end
