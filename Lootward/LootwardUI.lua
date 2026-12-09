-- Lootward windows: the log (runs on the left, changes or items on the right), the card after a flagged change,
-- and a copy box for the report. Every window has a close button and closes on Esc. Nothing opens in combat.
local L = Lootward
local ui, card, copy
local ROW_H = 14
local GREEN, GREY, GOLD, WHITE, RED, TAN, BLUE = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060", "|cff7fc8ff"
local SEV_COLOR = { alert = RED, note = GOLD, ok = WHITE, own = GREY }

local function when(t) return (date and t and date("%m-%d %H:%M", t)) or "" end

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

local function runLabel(run)
  local c = L.Counts(run)
  local flag = c.alert > 0 and (RED .. " !" .. c.alert .. "|r") or ""
  return string.format("%s %s%s|r%s", run.zone or "?", GREY, when(run.start), flag)
end

-- Text for the right side ----------------------------------------------------------------------------------------------
function L.ChangesText(run)
  if not run then return GREY .. "No group run yet. Lootward starts watching when you join a group.|r" end
  local out = { TAN .. (run.zone or "?") .. "|r  " .. GREY .. when(run.start) .. (run.ended and (" - " .. when(run.ended)) or "  (now)") .. "|r" }
  out[#out + 1] = GREY .. "Loot at the start: |r" .. L.Describe(run.baseline)
  if run.pledge then out[#out + 1] = GREEN .. "Pledged by " .. (run.pledge.by or "?") .. ": " .. L.Describe(run.pledge) .. "|r" end
  out[#out + 1] = ""
  local events = {}
  for _, c in ipairs(run.changes) do
    local color = (c.kind == "loot") and (SEV_COLOR[c.severity or "ok"] or WHITE) or (c.kind == "pledge" and GREEN or GREY)
    events[#events + 1] = { t = c.t, o = 1, text = color .. L.ChangeLine(c) .. "|r" }
  end
  for _, k in ipairs(run.kills) do
    events[#events + 1] = { t = k.t, o = 2, text = BLUE .. string.format("%s killed", k.name) .. "|r " .. GREY .. "(" .. L.Describe(k.state) .. ")|r" }
  end
  table.sort(events, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.o < b.o end)
  if #events == 0 then out[#out + 1] = GREY .. "No loot changes and no boss kills so far.|r" end
  for _, e in ipairs(events) do out[#out + 1] = e.text end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Red: flagged (in combat, during a fight, right after a kill, switched back, or against a pledge). Gold: worth a look.|r"
  return table.concat(out, "\n")
end

function L.ItemsText(run)
  if not run then return GREY .. "No group run yet.|r" end
  local out = { TAN .. "Items (Uncommon and better, or the group's threshold)|r", "" }
  local looters = L.LooterSummary(run)
  for _, s in ipairs(looters) do
    out[#out + 1] = string.format("%sMaster looter %s|r handed out %d, kept %s%d|r", GOLD, s.name, s.given,
      (s.kept > 0 and s.kept * 2 > s.given) and RED or WHITE, s.kept)
  end
  if #looters > 0 then out[#out + 1] = "" end
  if #run.items == 0 then out[#out + 1] = GREY .. "Nothing recorded yet.|r" end
  for i = #run.items, 1, -1 do
    local it = run.items[i]
    out[#out + 1] = (it.kept and RED or WHITE) .. L.ItemLine(it) .. "|r"
  end
  if (run.hidden or 0) > 0 then out[#out + 1] = GREY .. string.format("%d loot line(s) were hidden by the game during combat.", run.hidden) .. "|r" end
  return table.concat(out, "\n")
end

-- Main window ------------------------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(196, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(192); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) if self.runIndex then ui.selected = self.runIndex; L.Refresh() end end)
  ui.rows[i] = r
  return r
end

function L.SelectedRun()
  local runs = L.me and L.me.runs or {}
  if not ui or not ui.selected or not runs[ui.selected] then return runs[1] end
  return runs[ui.selected]
end

function L.Refresh()
  if not ui or not ui:IsShown() then return end
  local runs = L.me.runs
  if not ui.selected or not runs[ui.selected] then ui.selected = 1 end
  local y = 0
  for i, run in ipairs(runs) do
    local r = getRow(i)
    r.runIndex = i
    r:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    r.text:SetText((i == ui.selected and GOLD or WHITE) .. runLabel(run))
    r:Show()
  end
  for j = #runs + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))
  ui.header:SetText(L.StatusLine())
  local run = runs[ui.selected]
  ui.detail:SetText(ui.tab == "Items" and L.ItemsText(run) or L.ChangesText(run))
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
  if ui.tell then
    -- Tell group speaks only about the run in progress; Copy report works for every run
    if L.CanTell(run) then ui.tell:Enable() else ui.tell:Disable() end
  end
  if ui.pledge then
    if L.IsLeader() then
      ui.pledge:Show()
      ui.pledge:SetText(L.session.pledge and L.session.mine and "Withdraw pledge" or "Pledge setup")
    else ui.pledge:Hide() end
  end
end

function L.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "LootwardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(620, 430)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "LootwardFrame")
  ui.rows, ui.tabs, ui.tab = {}, {}, "Changes"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Lootward")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -12); ui.header:SetWidth(470); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "LootwardListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -44); scroll:SetSize(196, 334)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(196, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "LootwardDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 236, -44); dscroll:SetSize(350, 334)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(350, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(344); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  local x = 12
  for _, name in ipairs({ "Changes", "Items" }) do
    local b = button(ui, name, 80, function() ui.tab = name; L.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 12); x = x + 84
    ui.tabs[name] = b
  end
  ui.tell = button(ui, "Tell group", 96, function()
    local ok, msg = L.Tell(L.SelectedRun())
    if not ok then L.say(msg) end
  end)
  ui.tell:SetPoint("BOTTOMLEFT", x + 16, 12)
  ui.copy = button(ui, "Copy report", 100, function() L.ShowReport(L.SelectedRun()) end)
  ui.copy:SetPoint("LEFT", ui.tell, "RIGHT", 4, 0)
  ui.pledge = button(ui, "Pledge setup", 116, function()
    local on = not (L.session.pledge and L.session.mine)
    local ok, msg = L.Pledge(on)
    if not ok then L.say(msg) end
    L.Refresh()
  end)
  ui.pledge:SetPoint("LEFT", ui.copy, "RIGHT", 4, 0)
  ui:SetScript("OnShow", L.Refresh)
  return ui
end

function L.Show()
  if L.Paused() then L.say("paused - /lw on to resume"); return end
  L.BuildUI(); ui:Show(); L.Refresh()
end
function L.Toggle()
  L.BuildUI()
  if ui:IsShown() then ui:Hide() else L.Show() end
end

-- The card after a flagged change -------------------------------------------------------------------------------------------
function L.BuildCard()
  if card then return card end
  card = CreateFrame("Frame", "LootwardNotice", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  card:SetSize(380, 190)
  card:SetPoint("TOP", 0, -140)
  card:SetFrameStrata("DIALOG")
  movable(card); backdrop(card)
  card:Hide()
  tinsert(UISpecialFrames, "LootwardNotice")
  local title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Lootward: the loot setting changed")
  local close = CreateFrame("Button", nil, card, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.text:SetPoint("TOPLEFT", 12, -32); card.text:SetWidth(356); card.text:SetJustifyH("LEFT"); card.text:SetJustifyV("TOP")
  card.tell = button(card, "Tell group", 100, function()
    local ok, msg = L.Tell(L.session.run, card.rec)
    if not ok then L.say(msg) end
  end)
  card.tell:SetPoint("BOTTOMLEFT", 12, 12)
  card.copy = button(card, "Copy report", 100, function() L.ShowReport(L.session.run or (L.me and L.me.runs[1])) end)
  card.copy:SetPoint("LEFT", card.tell, "RIGHT", 4, 0)
  card.log = button(card, "Open log", 90, function() card:Hide(); L.Show() end)
  card.log:SetPoint("LEFT", card.copy, "RIGHT", 4, 0)
  return card
end

function L.CardText(list)
  local out = {}
  local run = L.session.run or (L.me and L.me.runs[1])
  for i = math.max(1, #list - 2), #list do out[#out + 1] = L.AlertLine(list[i]) end
  local last = list[#list]
  local items = (last and last.flip) and {} or L.ItemsAfter(run, last and last.t or 0)
  if last and last.flip and run then
    for _, it in ipairs(run.items) do if it.t >= last.flip.start and it.t <= last.t then items[#items + 1] = it end end
  end
  if #items > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. (last.flip and "Handed out in between:" or "Handed out since:") .. "|r"
    for i = 1, math.min(4, #items) do
      local it = items[i]
      out[#out + 1] = string.format("%s %s%s", it.who or "?", it.link or "?", it.kept and (RED .. " (kept by the looter)|r") or "")
    end
    if #items > 4 then out[#out + 1] = GREY .. string.format("and %d more", #items - 4) .. "|r" end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Tell group posts one line without names. /lw auto off: a chat line instead of this card.|r"
  return table.concat(out, "\n")
end

function L.ShowNotice(list)
  if L.Paused() or L.InCombat() or not list or #list == 0 then return false end
  L.BuildCard()
  card.rec = list[#list]
  card.text:SetText(L.CardText(list))
  card:Show()
  return true
end

-- Report copy box ----------------------------------------------------------------------------------------------------------
function L.BuildCopy()
  if copy then return copy end
  copy = CreateFrame("Frame", "LootwardCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  copy:SetSize(560, 360)
  copy:SetPoint("CENTER", 0, 0)
  copy:SetFrameStrata("FULLSCREEN_DIALOG")
  movable(copy); backdrop(copy)
  copy:Hide()
  tinsert(UISpecialFrames, "LootwardCopy")
  local title = copy:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Lootward report: Ctrl+A, Ctrl+C to copy")
  local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "LootwardCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(510, 310)
  copy.edit = CreateFrame("EditBox", nil, scroll)
  copy.edit:SetMultiLine(true); copy.edit:SetAutoFocus(false); copy.edit:SetFontObject(GameFontHighlightSmall)
  copy.edit:SetWidth(500)
  copy.edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  scroll:SetScrollChild(copy.edit)
  return copy
end

function L.ShowReport(run)
  if L.InCombat() then L.say("the report opens after combat."); return false end
  L.BuildCopy()
  copy.edit:SetText(L.Report(run))
  copy:Show()
  copy.edit:SetFocus(); copy.edit:HighlightText()
  return true
end

function L.HideAll()
  if ui then ui:Hide() end
  if card then card:Hide() end
  if copy then copy:Hide() end
end

L.OnChange(function(what)
  if what == "clear" and ui then ui.selected = 1 end
  L.Refresh()
end)

-- The card steps aside when a fight starts (called from the logic file's combat handler).
function L.HideCard() if card and card:IsShown() then card:Hide() end end
