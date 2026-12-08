-- Attendwise window: nights on the left; the selected night or the player stats on the right; a CSV export box.
local A = Attendwise
local ui, box
local ROW_H = 14
local GREEN, GREY, GOLD, WHITE, RED, LILAC = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffb0a0f0"
local STATUS = { attended = GREEN .. "attended|r", bench = LILAC .. "bench|r", partial = GOLD .. "partial|r", absent = RED .. "absent|r" }

local function nightText(rec)
  if not rec then return GREY .. "No nights yet. Recording starts by itself when you enter a raid instance in a raid group, or with /attend start.|r" end
  local out = { LILAC .. A.RaidLine(rec) .. "|r", "" }
  if #rec.bosses > 0 then
    local b = {}
    for _, boss in ipairs(rec.bosses) do b[#b + 1] = boss.name .. " " .. GREY .. "(" .. #boss.present .. ")|r" end
    out[#out + 1] = "Bosses: " .. table.concat(b, ", ")
    out[#out + 1] = ""
  end
  for _, n in ipairs(A.Names(rec)) do
    local st = A.Status(rec, n)
    local notes = {}
    if st.late then notes[#notes + 1] = "late" end
    if st.early then notes[#notes + 1] = "left early" end
    if st.bosses > 0 then notes[#notes + 1] = st.bosses .. " boss" .. (st.bosses == 1 and "" or "es") end
    out[#out + 1] = string.format("%s  %s %s%d%%%s|r", n, STATUS[st.status] or st.status, GREY, st.pct, #notes > 0 and (", " .. table.concat(notes, ", ")) or "")
  end
  return table.concat(out, "\n")
end

local function statsText()
  local list, raids = A.Stats()
  local out = { LILAC .. string.format("%d night%s in the last %d weeks", #raids, #raids == 1 and "" or "s", A.db.opts.weeks) .. "|r",
    GREY .. string.format("Attended: online for %d%% of the night%s.", A.db.opts.credit, A.db.opts.benchCounts and "; the bench counts" or "") .. "|r", "" }
  for _, p in ipairs(list) do
    local col = p.pct >= 75 and GREEN or (p.pct >= 50 and GOLD or RED)
    local notes = {}
    if p.bench > 0 then notes[#notes + 1] = "bench " .. p.bench end
    if p.late > 0 then notes[#notes + 1] = "late " .. p.late end
    if p.early > 0 then notes[#notes + 1] = "left early " .. p.early end
    out[#out + 1] = string.format("%s  %s%d%%|r %s(%d/%d)%s|r", p.name, col, p.pct, GREY, p.attended, p.total, #notes > 0 and (", " .. table.concat(notes, ", ")) or "")
  end
  if #list == 0 then out[#out + 1] = GREY .. "Nothing recorded yet.|r" end
  return table.concat(out, "\n")
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(170, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(166); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) ui.selected = self.recId; ui.tab = "Night"; A.Refresh() end)
  ui.rows[i] = r
  return r
end

function A.Refresh()
  if not ui or not ui:IsShown() then return end
  local raids = A.db.raids
  local y = 0
  local n = 0
  for i = #raids, 1, -1 do
    n = n + 1
    local rec = raids[i]
    local r = getRow(n)
    r.recId = rec.id
    r:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    local sel = ui.selected == rec.id
    r.text:SetText((sel and GOLD or WHITE) .. A.Date(rec.started):sub(6) .. " " .. rec.name .. "|r" .. (rec.ended and "" or (GREEN .. " rec|r")))
    r:Show()
  end
  for j = n + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))
  local cur = A.Current()
  ui.header:SetText(cur and (GREEN .. "Recording " .. cur.name .. "|r " .. GREY .. "(" .. cur.snaps .. " snapshots, bench " .. (function() local c = 0; for _ in pairs(cur.bench) do c = c + 1 end; return c end)() .. ")|r") or (GREY .. "Not recording|r"))
  if not A.Find(ui.selected or -1) and #raids > 0 then ui.selected = raids[#raids].id end
  local text = ui.tab == "Players" and statsText() or nightText(A.Find(ui.selected or -1))
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
  ui.startButton:SetText(cur and "End" or "Start")
end

local function buildBox()
  box = CreateFrame("Frame", "AttendwiseBox", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  box:SetSize(480, 300); box:SetPoint("CENTER", 0, 60); box:SetFrameStrata("FULLSCREEN_DIALOG")
  box:EnableMouse(true)
  if box.SetBackdrop then
    box:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  tinsert(UISpecialFrames, "AttendwiseBox")
  local t = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t:SetPoint("TOPLEFT", 12, -10); t:SetText("Attendance CSV - Ctrl+C to copy")
  local close = CreateFrame("Button", nil, box, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "AttendwiseBoxScroll", box, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -32); scroll:SetSize(430, 250)
  box.edit = CreateFrame("EditBox", nil, scroll)
  box.edit:SetMultiLine(true); box.edit:SetAutoFocus(false); box.edit:SetFontObject(ChatFontNormal)
  box.edit:SetWidth(420); box.edit:SetHeight(250)
  box.edit:SetScript("OnEscapePressed", function() box:Hide() end)
  scroll:SetScrollChild(box.edit)
  box:Hide()
end

function A.ShowExport(text)
  if not box then buildBox() end
  box.edit:SetText(text or A.ExportCSV())
  box:Show(); box.edit:SetFocus(); box.edit:HighlightText()
end

local function button(label, width, onClick)
  local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
  b:SetSize(width, 22); b:SetText(label); b:SetScript("OnClick", onClick)
  return b
end

function A.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "AttendwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(600, 430)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "AttendwiseFrame")
  ui.rows, ui.tabs, ui.tab = {}, {}, "Night"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Attendwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 130, -16)

  local scroll = CreateFrame("ScrollFrame", "AttendwiseListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(172, 320)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(172, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "AttendwiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 212, -40); dscroll:SetSize(354, 320)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(354, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(348); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  local x = 12
  for _, name in ipairs({ "Night", "Players" }) do
    local b = button(name, 84, function() ui.tab = name; A.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 12); x = x + 88
    ui.tabs[name] = b
  end
  ui.startButton = button("Start", 84, function() if A.Current() then A.Slash("end") else A.Slash("start") end end)
  ui.startButton:SetPoint("BOTTOMLEFT", 212, 12)
  local export = button("Export CSV", 100, function() A.ShowExport() end)
  export:SetPoint("BOTTOMLEFT", 300, 12)
  ui:SetScript("OnShow", A.Refresh)
end

function A.Show() if not ui then A.BuildUI() end; ui:Show(); A.Refresh() end
function A.Toggle() if not ui then A.BuildUI() end; if ui:IsShown() then ui:Hide() else A.Show() end end
A.OnChange(function() A.Refresh() end)
