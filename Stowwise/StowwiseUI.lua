-- Stowwise window, the small mailbox/bank panel and tooltip lines.
-- The window opens only when you ask (/stow). The panel shows itself at a mailbox or banker (/stow auto off turns
-- that off) and stays closed for that visit once you close it. Both have a close button, close on Esc, never open in
-- combat (they hide when combat starts) and are only redrawn while shown. No timers.
local S = Stowwise
local ui, panel
local GREY, WHITE, RED, GREEN, YELLOW, TEAL = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cff8fc0a0"

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function movable(f)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
end

-- Text ------------------------------------------------------------------------------------------------------------------------
function S.WindowText()
  local r, model = S.Report()
  local out = {}
  if not r then return GREY .. "Bags not read yet: try again after combat.|r" end
  local sum = S.SummaryLines(r)
  for i, l in ipairs(sum) do out[#out + 1] = (i == 1 and WHITE or (l:find("^You can make") and GREEN or GREY)) .. l .. "|r" end
  out[#out + 1] = GREY .. S.PaceText(r.general.free, S.ClockNow()) .. "|r"
  for _, sec in ipairs(S.DetailSections(r)) do
    out[#out + 1] = ""
    out[#out + 1] = YELLOW .. sec.title .. "|r"
    for i, l in ipairs(sec.lines) do
      if i > 25 then out[#out + 1] = GREY .. "   " .. (#sec.lines - 25) .. " more|r"; break end
      out[#out + 1] = "   " .. l
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = YELLOW .. "Mail and bank|r"
  if S.session.mailOpen and model then
    for _, l in ipairs(S.InboxText(S.InboxPlan(model, S.Inbox()))) do out[#out + 1] = "   " .. l end
  else
    out[#out + 1] = GREY .. "   At a mailbox, Stowwise tells you whether the inbox fits your bags.|r"
  end
  for _, l in ipairs(S.BankText(r, S.MyBank(), S.session.bankOpen)) do out[#out + 1] = "   " .. l end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Stowwise only reads your bags: it never moves, sells or deletes anything. Merge by dragging one stack onto another.|r"
  return table.concat(out, "\n")
end

function S.PanelText()
  local r, model = S.Report()
  if not r or not model then return GREY .. "Bags not read yet.|r" end
  local out = {}
  if S.session.mailOpen then
    for i, l in ipairs(S.InboxText(S.InboxPlan(model, S.Inbox()))) do
      local color = (l:find("will stay", 1, true) and RED) or (i == 1 and WHITE) or GREY
      out[#out + 1] = color .. l .. "|r"
    end
  end
  if S.session.bankOpen then
    for i, l in ipairs(S.BankText(r, S.MyBank(), true)) do out[#out + 1] = (i == 1 and WHITE or GREY) .. l .. "|r" end
  end
  if r.room > 0 then out[#out + 1] = GREEN .. "You can make " .. S.plural(r.room, "bag slot") .. " by merging or moving: /stow|r" end
  return table.concat(out, "\n")
end

-- Window ---------------------------------------------------------------------------------------------------------------------
function S.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "StowwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(500, 460)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "StowwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Stowwise " .. TEAL .. "- where your bag space goes|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "StowwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 16)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(450, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(450); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui:SetScript("OnShow", function() S.Render() end)
  return ui
end

function S.IsShown() return ui ~= nil and ui:IsShown() and true or false end

function S.Render()
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(S.WindowText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function S.Toggle()
  if S.InCombat() and not S.IsShown() then S.say("after combat."); return end
  S.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

-- Mailbox / bank panel ---------------------------------------------------------------------------------------------------------
function S.BuildPanel()
  if panel then return panel end
  panel = CreateFrame("Frame", "StowwisePanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  panel:SetSize(300, 120)
  panel:SetFrameStrata("HIGH")
  movable(panel); backdrop(panel)
  panel:Hide()
  tinsert(UISpecialFrames, "StowwisePanel")
  panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  panel.title:SetPoint("TOPLEFT", 10, -8)
  panel.title:SetText("Stowwise")
  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  -- closing it by hand keeps it closed for the rest of this visit
  close:SetScript("OnClick", function() S.session.panelClosed = true; panel:Hide() end)
  panel.body = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  panel.body:SetPoint("TOPLEFT", 10, -24); panel.body:SetWidth(280); panel.body:SetJustifyH("LEFT"); panel.body:SetJustifyV("TOP")
  panel:SetScript("OnHide", function(self)
    -- Esc counts as closing it by hand, while the mailbox or bank is still open. Alt+Z (the whole UI hidden) also fires
    -- OnHide, but the panel itself is still shown then: that is not a close.
    if self:IsShown() then return end
    if S.session.mailOpen or S.session.bankOpen then S.session.panelClosed = true end
  end)
  return panel
end

function S.PanelShown() return panel ~= nil and panel:IsShown() and true or false end

local function anchorPanel()
  local host = (S.session.mailOpen and rawget(_G, "MailFrame")) or (S.session.bankOpen and rawget(_G, "BankFrame")) or nil
  panel:ClearAllPoints()
  local placed = false
  -- anchored even while the host is still hidden (it shows right after the event); the panel's parent stays UIParent
  if type(host) == "table" and not S.isSecret(host) then
    placed = pcall(panel.SetPoint, panel, "TOPLEFT", host, "TOPRIGHT", 6, 0)
  end
  if not placed then panel:SetPoint("TOP", UIParent, "TOP", 0, -120) end
end

function S.RenderPanel()
  if not panel or not panel:IsShown() then return false end
  panel.body:SetText(S.PanelText())
  local h = (panel.body.GetStringHeight and tonumber(panel.body:GetStringHeight())) or 80
  panel:SetHeight(math.max(50, math.min(260, h + 34)))
  return true
end

function S.ShowPanel()
  local db = S.db
  if not db or not db.opts.auto or S.Paused() or S.InCombat() or S.session.panelClosed then return false end
  if not S.session.mailOpen and not S.session.bankOpen then return false end
  S.BuildPanel()
  anchorPanel()
  panel:Show()
  S.RenderPanel()
  return true
end

function S.HidePanel()
  if panel and panel:IsShown() then
    local keep = S.session.panelClosed
    panel:Hide()
    S.session.panelClosed = keep
  end
end

-- combat = true: only the panel (it opened by itself) hides for the fight and may come back after it; a window you
-- opened stays, but is not redrawn until the fight is over
function S.HideAll(combat)
  if combat then
    S.session.panelAfterCombat = S.PanelShown() or nil
    S.HidePanel()
    return
  end
  if ui then ui:Hide() end
  S.HidePanel()
end

-- Tooltips ---------------------------------------------------------------------------------------------------------------------
function S.OnItemTooltip(tt)
  if not tt or type(tt.GetItem) ~= "function" or S.InCombat() then return false end
  local ok, _, link = pcall(tt.GetItem, tt)
  if not ok then return false end
  local id = S.IdFromLink(S.str(link))
  if not id then return false end
  local lines = S.ItemTooltipLines(id)
  if not lines or #lines == 0 then return false end
  for _, l in ipairs(lines) do tt:AddLine(l, 0.56, 0.75, 0.63) end
  return true
end

local hooked = false
function S.HookTooltips()
  if hooked then return end
  hooked = true
  local T = rawget(_G, "TooltipDataProcessor")
  local types = Enum and Enum.TooltipDataType
  if T and T.AddTooltipPostCall and types and types.Item then
    T.AddTooltipPostCall(types.Item, function(tt) pcall(S.OnItemTooltip, tt) end)
    return
  end
  for _, tt in ipairs({ GameTooltip, rawget(_G, "ItemRefTooltip") }) do
    if tt and tt.HookScript then pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) pcall(S.OnItemTooltip, self) end) end
  end
end

local listening = false
function S.InitUI()
  S.HookTooltips()
  if listening then return end
  listening = true
  S.OnChange(function(what)
    if what == "paused" then
      if S.Paused() then S.HideAll() else S.ShowPanel() end
      return
    end
    if what == "mailOpen" or what == "bankOpen" then
      S.session.panelClosed = nil
      if not S.ShowPanel() then S.RenderPanel() end
      S.Render()
      return
    end
    if what == "mailClosed" or what == "bankClosed" then
      if not S.session.mailOpen and not S.session.bankOpen then
        S.HidePanel()
        S.session.panelClosed = nil
      else
        S.RenderPanel()
      end
      S.Render()
      return
    end
    if what == "combat" then
      if not S.InCombat() and S.session.panelAfterCombat then
        S.session.panelAfterCombat = nil
        S.ShowPanel()
      end
      return
    end
    if what == "opts" then
      if S.db and not S.db.opts.auto then S.HidePanel() end
      S.RenderPanel(); S.Render()
      return
    end
    if S.InCombat() then return end
    S.RenderPanel()
    S.Render()
  end)
end
