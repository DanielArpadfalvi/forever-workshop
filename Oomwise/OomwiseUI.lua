-- Oomwise window (/oom) and the spell tooltip line.
-- One window with three tabs: Plan, Fights, Forms. It has a close button, closes on Esc, never opens in combat
-- and hides when a fight starts. It is redrawn only while it is open.
local O = Oomwise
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

O.TABS = { { key = "plan", text = "Plan" }, { key = "fights", text = "Fights" }, { key = "forms", text = "Forms" } }

function O.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "OomwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(520, 440)
  ui:SetPoint("CENTER")
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "OomwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Oomwise " .. O.VERSION .. ": how long your mana lasts")
  ui.close = CreateFrame("Button", nil, ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "OomwiseFrameScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -30, 42)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(470, 390)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(466); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.tabs = {}
  local prev
  for _, t in ipairs(O.TABS) do
    local b = button(ui, t.text, 90, function() ui.tab = t.key; O.Render() end)
    b.key = t.key
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("BOTTOMLEFT", 12, 12) end
    prev = b
    ui.tabs[#ui.tabs + 1] = b
  end
  ui.closeBtn = button(ui, "Close", 80, function() ui:Hide() end)
  ui.closeBtn:SetPoint("BOTTOMRIGHT", -12, 12)
  ui.tab = "plan"
  O.ui = ui
  return ui
end

function O.IsShown() return ui ~= nil and ui:IsShown() end

-- Redraws the open window. Returns true when it drew.
function O.Render()
  if not ui or not ui:IsShown() then return false end
  local text
  if ui.tab == "fights" then text = O.FightsText()
  elseif ui.tab == "forms" then text = O.FormsText()
  else text = O.PlanText() end
  ui.body:SetText(text)
  for _, b in ipairs(ui.tabs) do
    if b.LockHighlight and b.UnlockHighlight then if b.key == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
  end
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

-- Opens on a tab, or closes when that tab is already showing. Never opens in combat.
function O.Toggle(tab)
  O.BuildUI()
  tab = tab or "plan"
  if ui:IsShown() and ui.tab == tab then ui:Hide(); return false end
  if O.InCombat() then O.say("after combat."); return false end
  ui.tab = tab
  ui:Show()
  O.Render()
  return true
end

function O.HideForCombat() if ui and ui:IsShown() then ui:Hide() end end
O.HideAll = O.HideForCombat

-- Spell tooltips ----------------------------------------------------------------------------------------------------------------
local function spellId(tt, data)
  local id = type(data) == "table" and O.num(data.id) or nil
  if id then return id end
  if not tt or type(tt.GetSpell) ~= "function" then return nil end
  local ok, _, sid = pcall(tt.GetSpell, tt)
  return ok and O.num(sid) or nil
end

function O.OnSpellTooltip(tt, data)
  if not tt or type(tt.AddLine) ~= "function" then return false end
  local line = O.SpellTipLine(spellId(tt, data))
  if not line then return false end
  tt:AddLine(line, 0.31, 0.66, 1, true)
  return true
end

local hooked = false
function O.HookTooltips()
  if hooked then return end
  hooked = true
  local P = rawget(_G, "TooltipDataProcessor")
  local types = Enum and Enum.TooltipDataType
  if P and P.AddTooltipPostCall and types and types.Spell then
    P.AddTooltipPostCall(types.Spell, function(tt, data) pcall(O.OnSpellTooltip, tt, data) end)
    return
  end
  if GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetSpell", function(self) pcall(O.OnSpellTooltip, self) end)
  end
end

local listening = false
function O.InitUI()
  O.BuildUI()
  O.HookTooltips()
  if listening then return end
  listening = true
  O.OnChange(function(what)
    if what == "paused" and O.Paused() then O.HideAll(); return end
    if O.InCombat() then return end
    O.Render()
  end)
end
