-- Patchbook window: the log of changes, filters, and a copyable Markdown report.
local P = Patchbook
local ui, rep
local FILTERS = { { "all", "All" }, { "mine", "Mine" }, { "prices", "Sell prices" }, { "merchants", "Merchants" }, { "trainers", "Trainers" }, { "recipes", "Recipes" } }
local GREY, GOLD, GREEN, TAN = "|cff909090", "|cffd4a017", "|cff40c040", "|cffc8a060"
local KIND_COLOR = { sell = "|cffffd060", ilvl = "|cffb0b0ff", req = "|cffb0b0ff", buy = "|cff80e080", train = "|cff80c0ff", recipe = "|cffe0a0ff" }
P.SHOW_MAX = 200

-- The text of the log for a filter (also used by the tests).
function P.LogText(filter)
  local list = P.Entries(filter)
  if #list == 0 then
    if #P.db.journal == 0 then
      return GREY .. "Nothing has changed yet.\n\nPatchbook learns from what your client shows: items in your bags and bank, " ..
        "items you hover, merchants, trainers and your profession windows. When a value is different later, and the " ..
        "same on a second read, it is written here with the day it was noticed.|r"
    end
    return GREY .. "Nothing in this group.|r"
  end
  local out = {}
  local seen = P.db.seenUpTo or 0
  for i, e in ipairs(list) do
    if i > P.SHOW_MAX then out[#out + 1] = GREY .. "... " .. P.plural(#list - P.SHOW_MAX, "older change") .. " (" .. P.CMD .. " report has them all)|r"; break end
    local tag = (KIND_COLOR[e.k] or "") .. (P.KIND_NAME[e.k] or e.k) .. "|r"
    local new = ((e.no or 0) > seen and P.Concerns(e)) and (GREEN .. " new|r") or ""
    local quiet = (not P.Concerns(e)) and (GREY .. "  (not yours)|r") or ""
    out[#out + 1] = string.format("%s%s|r  %s%s  %s%s", GREY, P.Day(e.t), tag, new, P.Line(e), quiet)
  end
  return table.concat(out, "\n")
end

function P.Refresh()
  if not ui or not ui:IsShown() then return end
  local it, m, t, r, j = P.Stats()
  ui.header:SetText(string.format("%s  ·  watching %s, %s, %s, %s", P.plural(j, "change"), P.plural(it, "item"),
    P.plural(m, "merchant"), P.plural(t, "trainer"), P.plural(r, "recipe")))
  ui.detail:SetText(P.LogText(ui.filter))
  ui.child:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for key, b in pairs(ui.tabs) do if key == ui.filter then b:LockHighlight() else b:UnlockHighlight() end end
end
P.OnChange = function() P.Refresh() end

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

function P.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "PatchbookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(640, 430)
  ui:SetPoint("CENTER", 120, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui)
  backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "PatchbookFrame")
  ui.tabs, ui.filter = {}, "all"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Patchbook")
  ui.close = CreateFrame("Button", "PatchbookFrameClose", ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 120, -16)

  local x = 12
  for _, f in ipairs(FILTERS) do
    local key, label = f[1], f[2]
    local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
    b:SetSize(key == "merchants" and 84 or 78, 20); b:SetText(label)
    b:SetPoint("TOPLEFT", x, -36); x = x + (key == "merchants" and 88 or 82)
    b:SetScript("OnClick", function() ui.filter = key; P.Refresh() end)
    ui.tabs[key] = b
  end

  local scroll = CreateFrame("ScrollFrame", "PatchbookScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -64); scroll:SetSize(590, 318)
  ui.child = CreateFrame("Frame", nil, scroll); ui.child:SetSize(590, 1)
  scroll:SetScrollChild(ui.child)
  ui.detail = ui.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(584); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")
  if ui.detail.SetSpacing then ui.detail:SetSpacing(2) end

  ui.report = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
  ui.report:SetSize(110, 22); ui.report:SetText("Report"); ui.report:SetPoint("BOTTOMRIGHT", -12, 12)
  ui.report:SetScript("OnClick", function() P.ShowReport(ui.filter) end)
  local hint = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 14, 18); hint:SetWidth(480); hint:SetJustifyH("LEFT")
  hint:SetText("Noticed = the first time your client showed the new value. Discounts from your reputation are left out.")

  ui:SetScript("OnShow", function() P.Refresh() end)
  ui:SetScript("OnHide", function()
    -- Alt+Z hides UIParent (and this window with it): that is not the player closing the log
    if UIParent and UIParent.IsShown and not UIParent:IsShown() then return end
    if ui.auto then P.autoClosed = true end   -- closed after it opened by itself: no more auto-opening this session
    ui.auto = nil
  end)
  return ui
end

-- auto = true when Patchbook opens the window by itself.
function P.Show(auto)
  if auto and (P.Paused() or (InCombatLockdown and InCombatLockdown())) then return end
  P.BuildUI()
  if ui:IsShown() then P.Refresh(); P.MarkSeen(); return end
  ui.auto = auto and true or nil
  ui:Show()
  P.Refresh()
  P.MarkSeen()
end
function P.Hide() if ui and ui:IsShown() then ui:Hide() end end
function P.Toggle() P.BuildUI(); if ui:IsShown() then ui:Hide() else P.Show() end end
function P.IsShown() return ui ~= nil and ui:IsShown() end
function P.Window() return ui end

function P.ShowReport(filter)
  if not rep then
    rep = CreateFrame("Frame", "PatchbookReportFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    rep:SetSize(600, 360); rep:SetPoint("CENTER", 0, 0); rep:SetFrameStrata("FULLSCREEN_DIALOG")
    movable(rep); backdrop(rep); rep:Hide()
    tinsert(UISpecialFrames, "PatchbookReportFrame")
    local title = rep:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10); title:SetText("Patchbook report: Ctrl+C to copy, paste it on the forums")
    rep.close = CreateFrame("Button", "PatchbookReportClose", rep, "UIPanelCloseButton"); rep.close:SetPoint("TOPRIGHT", 0, 0)
    local scroll = CreateFrame("ScrollFrame", "PatchbookReportScroll", rep, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(550, 310)
    rep.box = CreateFrame("EditBox", nil, scroll)
    rep.box:SetMultiLine(true); rep.box:SetAutoFocus(false); rep.box:SetFontObject("ChatFontNormal")
    rep.box:SetWidth(540)
    rep.box:SetScript("OnEscapePressed", function() rep:Hide() end)
    scroll:SetScrollChild(rep.box)
  end
  local text = P.Report(filter)
  rep.box:SetText(text)
  rep:Show()
  if rep.box.HighlightText then rep.box:HighlightText(); rep.box:SetFocus() end
  return text
end
function P.ReportFrame() return rep end
