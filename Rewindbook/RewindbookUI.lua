-- Rewindbook windows: the main window (journal and reports), the card after a rollback, and a copy box for the
-- ticket text. Every window has a close button and closes on Esc. Nothing opens in combat.
local R = Rewindbook
local ui, card, copy
local ROW_H = 14
local GREY, GOLD, WHITE, RED, TAN, GREEN = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060", "|cff40c040"
local KIND_LABEL = { rollback = "Rollback", changed = "Missing", bank = "Bank", unsaved = "Unsaved", sample = "Sample" }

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

-- Text for the right side ------------------------------------------------------------------------------------------------
function R.JournalText(limit)
  local j = (R.me and R.me.journal) or {}
  if #j == 0 then return GREY .. "The journal is empty. Rewindbook notes what changes on this character from the next login on.|r" end
  limit = limit or 150
  local out = { TAN .. "Journal, newest first|r  " .. GREY .. "(times: your clock; [played time])|r", "" }
  for i = #j, math.max(1, #j - limit + 1), -1 do
    local e = j[i]
    local color = WHITE
    if e.k == "login" or e.k == "logout" or e.k == "zone" or e.k == "flight" or e.k == "land" then color = GREY
    elseif (e.k == "item" or e.k == "money") and e.n and e.n < 0 then color = TAN end
    out[#out + 1] = color .. R.EntryLine(e) .. "|r"
  end
  if #j > limit then out[#out + 1] = GREY .. string.format("and %d older line%s (%s last 50)", #j - limit, (#j - limit) == 1 and "" or "s", R.CMD or "/rewind") .. "|r" end
  return table.concat(out, "\n")
end

function R.ReportView(r)
  if not r then return GREY .. "No report yet.|r" end
  local text = R.ReportText(r)
  text = text:gsub("\n(Missing now, compared to [^\n]*)", "\n" .. RED .. "%1|r")
  text = text:gsub("\nMissing from the bank:", "\n" .. RED .. "Missing from the bank:|r")
  return text
end

-- Main window --------------------------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(176, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(172); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) ui.selected = self.index; R.Refresh() end)
  ui.rows[i] = r
  return r
end

-- Selection 0 is the journal, 1.. the reports.
function R.SelectedReport()
  local reps = (R.me and R.me.reports) or {}
  if not ui or not ui.selected or ui.selected == 0 then return nil end
  return reps[ui.selected]
end

function R.Refresh()
  if not ui or not ui:IsShown() then return end
  local reps = R.me.reports
  if not ui.selected or (ui.selected > 0 and not reps[ui.selected]) then ui.selected = 0 end
  local labels = { { 0, "Journal (" .. #R.me.journal .. ")" } }
  for i, r in ipairs(reps) do
    local flag = r.kind == "rollback" and RED or (r.kind == "unsaved" and GREY or GOLD)
    labels[#labels + 1] = { i, flag .. (KIND_LABEL[r.kind] or r.kind) .. "|r " .. GREY .. when(r.t) .. "|r" }
  end
  local y = 0
  for n, l in ipairs(labels) do
    local row = getRow(n)
    row.index = l[1]
    row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    row.text:SetText((l[1] == ui.selected and (GOLD .. "> |r") or "") .. l[2])
    row:Show()
  end
  for j = #labels + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))
  ui.header:SetText(R.StatusLine())
  local rep = R.SelectedReport()
  ui.detail:SetText(rep and R.ReportView(rep) or R.JournalText())
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  if ui.copy then if rep then ui.copy:Enable() else ui.copy:Disable() end end
end

function R.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "RewindbookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(640, 430)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "RewindbookFrame")
  ui.rows, ui.selected = {}, 0

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Rewindbook")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 120, -14); ui.header:SetWidth(480); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "RewindbookListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -44); scroll:SetSize(176, 334)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(176, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "RewindbookDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 216, -44); dscroll:SetSize(390, 334)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(390, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(384); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  ui.copy = button(ui, "Copy report", 110, function() R.ShowReport(R.SelectedReport()) end)
  ui.copy:SetPoint("BOTTOMLEFT", 12, 12)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.copy, "RIGHT", 10, 0); help:SetWidth(480); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "A report is made when the server undoes progress. Rewindbook restores nothing: paste the report into a support ticket.|r")
  ui:SetScript("OnShow", R.Refresh)
  return ui
end

function R.Show(index)
  if R.Paused() then R.say("paused - /rewind on to resume"); return end
  if R.InCombat() then R.say("the window opens after combat."); return end
  R.BuildUI()
  if index then ui.selected = index end
  ui:Show(); R.Refresh()
end
function R.Toggle()
  R.BuildUI()
  if ui:IsShown() then ui:Hide() else R.Show() end
end

-- The card after a rollback -------------------------------------------------------------------------------------------------
function R.BuildCard()
  if card then return card end
  card = CreateFrame("Frame", "RewindbookNotice", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  card:SetSize(400, 200)
  card:SetPoint("TOP", 0, -140)
  card:SetFrameStrata("DIALOG")
  movable(card); backdrop(card)
  card:Hide()
  tinsert(UISpecialFrames, "RewindbookNotice")
  card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.title:SetPoint("TOPLEFT", 12, -10); card.title:SetWidth(350); card.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, card, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.text:SetPoint("TOPLEFT", 12, -32); card.text:SetWidth(376); card.text:SetJustifyH("LEFT"); card.text:SetJustifyV("TOP")
  card.copy = button(card, "Copy ticket text", 130, function() R.ShowReport(card.rec) end)
  card.copy:SetPoint("BOTTOMLEFT", 12, 12)
  card.open = button(card, "Open Rewindbook", 130, function()
    card:Hide()
    local idx
    for i, r in ipairs((R.me and R.me.reports) or {}) do if r == card.rec then idx = i end end
    R.Show(idx or 0)
  end)
  card.open:SetPoint("LEFT", card.copy, "RIGHT", 4, 0)
  return card
end

function R.CardText(r)
  local out = {}
  local L = r.lost
  local n = 0
  for _, it in ipairs(L.items) do
    n = n + 1
    if n <= 4 then out[#out + 1] = "- " .. (it.link or R.ItemName(it.id)) .. (it.n > 1 and (" x" .. it.n) or "") end
  end
  if n > 4 then out[#out + 1] = GREY .. string.format("and %d more item%s", n - 4, (n - 4) == 1 and "" or "s") .. "|r" end
  if (L.money or 0) > 0 then out[#out + 1] = "- " .. R.Money(L.money) end
  if L.level then out[#out + 1] = string.format("- level %d -> %d", L.level.from, L.level.to) end
  if (L.xp or 0) > 0 then out[#out + 1] = "- " .. R.Commas(L.xp) .. " experience" end
  for _, s in ipairs(L.skills) do out[#out + 1] = string.format("- %s %d -> %d", s.name, s.from, s.to) end
  for _, s in ipairs(L.spells) do out[#out + 1] = "- spell " .. (s.name or "?") end
  for _, q in ipairs(L.quests) do out[#out + 1] = "- quest " .. (q.title or ("#" .. q.id)) end
  local head = (r.kind == "bank") and "Missing from the bank:" or (r.online and "Missing compared to before:" or "Missing compared to your last logout:")
  table.insert(out, 1, GOLD .. head .. "|r")
  if #(r.events or {}) > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GREY .. string.format("%d journal line%s from the lost minutes are in the report.", #r.events, #r.events == 1 and "" or "s") .. "|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Rewindbook restores nothing; the report is for a support ticket. " .. (R.CMD or "/rewind") .. " auto off: a chat line instead.|r"
  return table.concat(out, "\n")
end

function R.ShowCard(r)
  if R.Paused() or R.InCombat() or not r then return false end
  R.BuildCard()
  card.rec = r
  local head = R.CardHeadline(r)
  card.title:SetText((r.kind == "sample" and "Rewindbook (sample): " or "Rewindbook: ") .. head)
  card.text:SetText(R.CardText(r))
  card:Show()
  return true
end

-- Copy box ------------------------------------------------------------------------------------------------------------------
function R.BuildCopy()
  if copy then return copy end
  copy = CreateFrame("Frame", "RewindbookCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  copy:SetSize(580, 380)
  copy:SetPoint("CENTER", 0, 0)
  copy:SetFrameStrata("FULLSCREEN_DIALOG")
  movable(copy); backdrop(copy)
  copy:Hide()
  tinsert(UISpecialFrames, "RewindbookCopy")
  local title = copy:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Rewindbook report: Ctrl+A, Ctrl+C to copy")
  local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "RewindbookCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(530, 330)
  copy.edit = CreateFrame("EditBox", nil, scroll)
  copy.edit:SetMultiLine(true); copy.edit:SetAutoFocus(false); copy.edit:SetFontObject(GameFontHighlightSmall)
  copy.edit:SetWidth(520)
  copy.edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  scroll:SetScrollChild(copy.edit)
  return copy
end

function R.ShowReport(r)
  if R.InCombat() then R.say("the report opens after combat."); return false end
  R.BuildCopy()
  copy.edit:SetText(R.ReportText(r or R.Latest()))
  copy:Show()
  copy.edit:SetFocus(); copy.edit:HighlightText()
  return true
end

function R.HideAll()
  if ui then ui:Hide() end
  if card then card:Hide() end
  if copy then copy:Hide() end
end

-- The card and the window step aside when a fight starts (called from the logic file's combat handler).
function R.HideCard()
  if card and card:IsShown() then card:Hide() end
  if copy and copy:IsShown() then copy:Hide() end
end

R.OnChange(function(what)
  if what == "clear" and ui then ui.selected = 0 end
  R.Refresh()
end)
