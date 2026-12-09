-- Tallywise windows: the note beside the quest window, the main list (/tally) and the tooltip lines.
-- Every window has a close button and closes on Esc. Nothing opens by itself in combat, and the list is only
-- redrawn while it is open (no timers).
local W = Tallywise
local panel, ui
local GREY, WHITE, RED, GREEN, YELLOW, BLUE = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cff8fc0e0"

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

local function button(parent, text, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

-- Panel text ----------------------------------------------------------------------------------------------------------------
local STATE_COLOR = { trap = RED, short = YELLOW, unsure = YELLOW, ok = GREEN, single = GREY }

function W.PanelText(win)
  local pred = win.pred
  local out = { WHITE .. "Turning in " .. W.QName(pred.title, pred.qid) .. "|r" }
  if #(pred.takes or {}) > 0 then
    local t = {}
    for _, x in ipairs(pred.takes) do t[#t + 1] = x.n .. " " .. (x.name or "?") end
    out[#out + 1] = GREY .. "takes " .. table.concat(t, ", ") .. " from your bags.|r"
  end
  out[#out + 1] = ""
  for _, e in ipairs(W.Visible(pred.effects)) do
    out[#out + 1] = (e.wasDone or e.kind == "special") and (RED .. "- " .. W.EffectLine(e) .. "|r") or (YELLOW .. "- " .. W.EffectLine(e) .. "|r")
  end
  out[#out + 1] = ""
  local any = false
  for _, e in ipairs(pred.effects) do if e.maybe then any = true end end
  if any then out[#out + 1] = GREY .. "\"may\": every quest shows the item as full, so the exact count in your bags is not known.|r" end
  out[#out + 1] = GREY .. "Nothing is blocked: complete it if that is what you want. /tally mute <item> silences an item.|r"
  return table.concat(out, "\n")
end

-- The note beside the quest window --------------------------------------------------------------------------------------------
function W.BuildPanel()
  if panel then return panel end
  panel = CreateFrame("Frame", "TallywisePanel", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  panel:SetSize(280, 180)
  panel:SetFrameStrata("DIALOG")
  movable(panel); backdrop(panel)
  panel:Hide()
  tinsert(UISpecialFrames, "TallywisePanel")
  panel.title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  panel.title:SetPoint("TOPLEFT", 12, -10); panel.title:SetWidth(230); panel.title:SetJustifyH("LEFT")
  panel.title:SetText("Tallywise: another quest needs this")
  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  panel.text = panel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  panel.text:SetPoint("TOPLEFT", 12, -32); panel.text:SetWidth(256); panel.text:SetJustifyH("LEFT"); panel.text:SetJustifyV("TOP")
  -- closing it (X or Esc) is remembered for this window: it does not come back until the quest window opens again
  panel:SetScript("OnHide", function(self)
    local win = W.session.win
    if self.win and win == self.win and not self.quiet then win.closed = true end
    self.quiet = nil
  end)
  return panel
end

function W.UpdatePanel()
  if not panel or not panel:IsShown() or not panel.win or not panel.win.pred then return end
  panel.text:SetText(W.PanelText(panel.win))
  local h = (panel.text.GetStringHeight and tonumber(panel.text:GetStringHeight())) or 120
  panel:SetHeight(math.max(100, h + 50))
end

function W.ShowPanel(win)
  if not win or not win.pred or W.Paused() or W.InCombat() then return false end
  W.BuildPanel()
  panel.win = win
  panel:ClearAllPoints()
  local qf = _G.QuestFrame
  if not win.sample and qf and qf.IsShown and qf:IsShown() then
    panel:SetPoint("TOPLEFT", qf, "TOPRIGHT", 4, -20)
  else
    panel:SetPoint("TOP", UIParent, "TOP", 0, -140)
  end
  panel:Show()
  W.UpdatePanel()
  return true
end

function W.HidePanel()
  if panel and panel:IsShown() then panel.quiet = true; panel:Hide() end
  if panel then panel.win = nil end
end

-- Main window -----------------------------------------------------------------------------------------------------------------
function W.ListText()
  local out = {}
  local list = W.SortedShared(W.groups, W.db.opts.all)
  local shown = 0
  for _, g in ipairs(list) do
    if not W.Muted(g.key) then
      shown = shown + 1
      local c = STATE_COLOR[g.state] or WHITE
      out[#out + 1] = c .. W.GroupLine(g) .. "|r"
      for _, u in ipairs(g.uses) do
        local mark = u.have >= u.need and (GREEN .. "done") or (YELLOW .. (u.need - u.have) .. " to go")
        out[#out + 1] = string.format("   %s%s|r  %d/%d  %s|r", GREY, W.QName(u.title, u.qid), u.have, u.need, mark)
      end
      if g.state == "trap" or g.state == "short" then
        out[#out + 1] = GREY .. "   Turn in one and the others drop back: collect " .. g.short .. " more first.|r"
      end
      out[#out + 1] = ""
    end
  end
  if shown == 0 then
    out[#out + 1] = GREY .. ((#(W.snap.quests or {}) > 0) and "No item in your quest log is needed by more than one quest."
      or "Your quest log is empty, or the game has not loaded it yet.") .. "|r"
  end
  if (W.snap.loading or 0) > 0 then
    out[#out + 1] = YELLOW .. W.plural(W.snap.loading, "objective") .. " still loading: counts may be incomplete.|r"
  end
  return table.concat(out, "\n")
end

function W.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "TallywiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(440, 380)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "TallywiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Tallywise " .. BLUE .. "- items your quests share|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "TallywiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(390, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(390); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.status = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.status:SetPoint("BOTTOMLEFT", 12, 16); ui.status:SetWidth(250); ui.status:SetJustifyH("LEFT")
  ui.all = button(ui, "", 150, function()
    W.db.opts.all = not W.db.opts.all
    W.Changed("opts")
  end)
  ui.all:SetPoint("BOTTOMRIGHT", -10, 10)
  ui:SetScript("OnShow", function() W.Render() end)
  return ui
end

-- Redraw only while the window is open.
function W.Render()
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(W.ListText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  ui.status:SetText(GREY .. W.StatusLine() .. "|r")
  ui.all:SetText(W.db.opts.all and "Shared items only" or "All quest items")
  return true
end

function W.Toggle()
  W.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

function W.HideAll()
  W.HidePanel()
  if ui then ui:Hide() end
end

-- Only the note is hidden in combat: the list is something you opened yourself.
function W.HideForCombat() W.HidePanel() end

-- Tooltip ---------------------------------------------------------------------------------------------------------------------
function W.OnTooltip(tt)
  if tt ~= GameTooltip and tt ~= _G.ItemRefTooltip then return end
  if not tt or type(tt.GetItem) ~= "function" then return end
  local ok, name = pcall(tt.GetItem, tt)
  if not ok then return end
  local lines = W.TooltipLines(W.str(name))
  if not lines then return end
  for _, l in ipairs(lines) do tt:AddLine(l[1], l[2], l[3], l[4]) end
  return true
end

local hooked = false
function W.HookTooltip()
  if hooked then return end
  hooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) pcall(W.OnTooltip, tt) end)
    return
  end
  for _, tt in ipairs({ GameTooltip, _G.ItemRefTooltip }) do
    if tt and tt.HookScript then
      pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) pcall(W.OnTooltip, self) end)
    end
  end
end

function W.InitUI()
  W.HookTooltip()
  W.OnChange(function(what)
    W.Render()
    if what == "paused" and W.Paused() then W.HideAll() end
  end)
end
