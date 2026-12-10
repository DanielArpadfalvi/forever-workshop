-- Pactbook window and item tooltips. The window shows P.Lines(); its buttons only print checks
-- or, on a click, post the ritual plan to party/raid. Closes with the X or Esc.
local P = Pactbook
local ui

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

function P.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "PactbookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  P.ui = ui
  ui:SetSize(420, 500)
  ui:SetPoint("CENTER", 240, 30)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "PactbookFrame")

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Pactbook")
  ui.close = CreateFrame("Button", "PactbookFrameClose", ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", 0, 0)

  local scroll = CreateFrame("ScrollFrame", "PactbookScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -36); scroll:SetSize(372, 400)
  ui.content = CreateFrame("Frame", nil, scroll); ui.content:SetSize(372, 1)
  scroll:SetScrollChild(ui.content)
  ui.text = ui.content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 0, 0); ui.text:SetWidth(368); ui.text:SetJustifyH("LEFT")
  if ui.text.SetSpacing then ui.text:SetSpacing(2) end

  ui.ritual = button(ui, "Ritual check", 110, function() P.Slash("ritual") end)
  ui.ritual:SetPoint("BOTTOMLEFT", 12, 12)
  ui.post = button(ui, "Post plan to group", 140, function() P.PostPlan() end)
  ui.post:SetPoint("LEFT", ui.ritual, "RIGHT", 4, 0)
  ui.ask = button(ui, "Ask group", 90, function()
    if P.Query() then P.say("asked the warlocks in your group (addon message).")
    else P.say("Not in a group, or sync is off (/pact sync on).") end
  end)
  ui.ask:SetPoint("LEFT", ui.post, "RIGHT", 4, 0)

  ui:SetScript("OnShow", function() P.Refresh() end)
  -- closed at a chain NPC (X or Esc): do not open again at that NPC this session
  ui:SetScript("OnHide", function()
    if ui:IsShown() then return end   -- Alt+Z hid the whole UI; the window was not closed
    if P.session.npc then P.session.dismissed[P.session.npc] = true; P.session.npc = nil end
  end)
  return ui
end

function P.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(table.concat(P.Lines(), "\n"))
  local h = ui.text.GetStringHeight and ui.text:GetStringHeight() or 400
  if type(h) ~= "number" then h = 400 end
  ui.content:SetHeight(math.max(1, h))
  ui.post:SetShown(P.groupKind() ~= nil)
end

-- auto = opened by talking to a chain NPC (P.OnNpc); a manual open clears that link.
function P.Show(auto)
  P.BuildUI()
  if not auto then P.session.npc = nil end
  ui:Show(); P.Refresh()
end
function P.Hide() if ui then ui:Hide() end end
function P.Toggle()
  P.BuildUI()
  if ui:IsShown() then ui:Hide() else P.Show() end
end

-- Tooltips ---------------------------------------------------------------------------------------------
local function addLines(tt, id)
  local okk, lines = pcall(P.TooltipLines, id)
  if not okk or not lines then return end
  for _, l in ipairs(lines) do tt:AddLine(l, 0.58, 0.51, 0.79) end
end

local function idFromLink(link)
  if type(link) ~= "string" or P.isSecret(link) then return nil end
  return tonumber(link:match("item:(%d+)"))
end

function P.HookTooltip()
  if P.hooked then return end
  P.hooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      if tt ~= GameTooltip then return end
      local id = type(data) == "table" and data.id or nil
      if id == nil and tt.GetItem then local _, link = tt:GetItem(); id = idFromLink(link) end
      if P.isSecret(id) then return end
      addLines(tt, id)
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tt)
      local _, link = tt:GetItem()
      addLines(tt, idFromLink(link))
    end)
  end
end
