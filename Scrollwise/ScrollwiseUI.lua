-- Scrollwise window (/scroll) and tooltip lines.
-- One window with three tabs: Overview, Characters, Log. It has a close button, closes on Esc, never opens in combat
-- and hides when a fight starts. It is redrawn only while it is open.
local S = Scrollwise
local ui

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function button(parent, text, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

S.TABS = { { key = "overview", text = "Overview" }, { key = "alts", text = "Characters" }, { key = "log", text = "Log" } }

function S.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "ScrollwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(500, 430)
  ui:SetPoint("CENTER")
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "ScrollwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Scrollwise " .. S.VERSION .. ": your mage scrolls")
  ui.close = CreateFrame("Button", nil, ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "ScrollwiseFrameScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -30, 42)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(450, 380)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(446); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.tabs = {}
  local prev
  for _, t in ipairs(S.TABS) do
    local b = button(ui, t.text, 100, function() ui.tab = t.key; S.Render() end)
    b.key = t.key
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("BOTTOMLEFT", 12, 12) end
    prev = b
    ui.tabs[#ui.tabs + 1] = b
  end
  ui.closeBtn = button(ui, "Close", 80, function() ui:Hide() end)
  ui.closeBtn:SetPoint("BOTTOMRIGHT", -12, 12)
  ui.tab = "overview"
  S.ui = ui
  return ui
end

function S.IsShown() return ui ~= nil and ui:IsShown() end

-- Redraws the open window. Returns true when it drew.
function S.Render()
  if not ui or not ui:IsShown() then return false end
  local text
  if ui.tab == "alts" then text = S.AltsText()
  elseif ui.tab == "log" then text = S.LogText()
  else text = S.OverviewText() end
  ui.body:SetText(text)
  for _, b in ipairs(ui.tabs) do
    if b.LockHighlight and b.UnlockHighlight then if b.key == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
  end
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

-- Opens on a tab, or closes when that tab is already showing. Never opens in combat.
function S.Toggle(tab)
  S.BuildUI()
  tab = tab or "overview"
  if ui:IsShown() and ui.tab == tab then ui:Hide(); return false end
  if S.InCombat() then S.say("after combat."); return false end
  ui.tab = tab
  ui:Show()
  S.Render()
  return true
end

function S.HideForCombat() if ui and ui:IsShown() then ui:Hide() end end
S.HideAll = S.HideForCombat

-- Tooltips ---------------------------------------------------------------------------------------------------------------------
local function itemId(tt, data)
  local id = type(data) == "table" and S.num(data.id) or nil
  if id then return id end
  if not tt or type(tt.GetItem) ~= "function" then return nil end
  local ok, _, link = pcall(tt.GetItem, tt)
  link = ok and S.str(link) or nil
  return link and tonumber(link:match("item:(%d+)")) or nil
end

function S.OnItemTooltip(tt, data)
  if not tt or type(tt.AddLine) ~= "function" then return false end
  local lines = S.TooltipLines(itemId(tt, data))
  if not lines then return false end
  for _, l in ipairs(lines) do tt:AddLine(l, 0.69, 0.55, 0.94, true) end
  return true
end

local hooked = false
function S.HookTooltips()
  if hooked then return end
  hooked = true
  local P = rawget(_G, "TooltipDataProcessor")
  local types = Enum and Enum.TooltipDataType
  if P and P.AddTooltipPostCall and types and types.Item then
    P.AddTooltipPostCall(types.Item, function(tt, data) pcall(S.OnItemTooltip, tt, data) end)
    return
  end
  for _, tt in ipairs({ GameTooltip, rawget(_G, "ItemRefTooltip") }) do
    if tt and tt.HookScript then
      pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) pcall(S.OnItemTooltip, self) end)
    end
  end
end

local listening = false
function S.InitUI()
  S.BuildUI()
  S.HookTooltips()
  if listening then return end
  listening = true
  S.OnChange(function(what)
    if what == "paused" and S.Paused() then S.HideAll(); return end
    if S.InCombat() then return end
    S.Render()
  end)
end
