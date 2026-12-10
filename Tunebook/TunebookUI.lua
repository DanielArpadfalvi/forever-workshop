-- Tunebook window: the log of changes, filters, a copyable Markdown report and "same for you?" buttons.
local P = Tunebook
local ui, rep
local FILTERS = { { "all", "All", 60 }, { "mine", "This character", 104 }, { "spells", "Spells", 60 }, { "talents", "Talents", 64 },
  { "pet", "Pet", 46 }, { "added", "Added / removed", 112 }, { "builds", "Client", 56 } }
local GREY, GREEN = "|cff909090", "|cff40c040"
local KIND_COLOR = { spell = "|cff80c0ff", talent = "|cffe0a0ff", pet = "|cffffd060", new = "|cff80e080", gone = "|cffff8060", build = "|cffb0b0b0" }
P.SHOW_MAX = 200

-- The text of the log for a filter (also used by the tests).
function P.LogText(filter)
  local list = P.Entries(filter)
  if #list == 0 then
    if #P.db.journal == 0 then
      return GREY .. "Nothing has changed yet.\n\nTunebook remembers what your client says about your spells, racials, talents " ..
        "and pet abilities (text, numbers, cost, cast time, range, cooldown). When something is different at a later look, " ..
        "the same on a second read, and nothing on your side explains it (level, talents, gear, form, buffs, a trainer), " ..
        "it is written here with the day it was noticed.|r"
    end
    return GREY .. "Nothing in this group.|r"
  end
  local out = {}
  local seen = P.db.seenUpTo or 0
  local me = P.CharKey()
  for i, e in ipairs(list) do
    if i > P.SHOW_MAX then out[#out + 1] = GREY .. string.format("... %d older changes (/tune report has them all)", #list - P.SHOW_MAX) .. "|r"; break end
    local tag = (KIND_COLOR[e.k] or "") .. (P.KIND_NAME[e.k] or e.k) .. "|r"
    local new = ((e.no or 0) > seen) and (GREEN .. " new|r") or ""
    local others = 0
    if type(e.chars) == "table" then for c in pairs(e.chars) do if c ~= me then others = others + 1 end end end
    local extra = ""
    if e.k ~= "build" then
      if not P.Concerns(e) then extra = GREY .. "  (another character)|r"
      elseif others > 0 then extra = GREY .. string.format("  (also on %d other character%s)", others, others == 1 and "" or "s") .. "|r" end
    end
    out[#out + 1] = string.format("%s%s|r  %s%s  %s%s", GREY, P.Day(e.t), tag, new, P.Line(e), extra)
  end
  return table.concat(out, "\n")
end

function P.Refresh()
  if not ui or not ui:IsShown() then return end
  local s, t, p, j = P.Stats()
  local last = P.char and P.char.last and ("last look " .. P.Day(P.char.last)) or "no look yet"
  ui.header:SetText(string.format("%s  ·  %s, %s, %s remembered  ·  %s", P.Count(j, "change"), P.Count(s, "spell"), P.Count(t, "talent"),
    P.Count(p, "pet ability", "pet abilities"), last))
  ui.detail:SetText(P.LogText(ui.filter))
  ui.child:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for key, b in pairs(ui.tabs) do if key == ui.filter then b:LockHighlight() else b:UnlockHighlight() end end
  ui.status:SetText(ui.msg or "")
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

local function button(parent, text, w)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text)
  return b
end

-- A share button: only ever sends on a click.
function P.ShareClick(want)
  local n, info = P.Share(want, ui and ui.filter or "all")
  if ui then
    ui.msg = n and string.format("Asked %s about %s.", (info:lower():gsub("_", " ")), P.Count(n, "change")) or info
    P.Refresh()
  end
  return n, info
end

function P.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "TunebookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(660, 440)
  ui:SetPoint("CENTER", 100, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui)
  backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "TunebookFrame")
  ui.tabs, ui.filter = {}, "all"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Tunebook")
  ui.close = CreateFrame("Button", "TunebookFrameClose", ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -16)

  local x = 12
  for _, f in ipairs(FILTERS) do
    local key, label, w = f[1], f[2], f[3]
    local b = button(ui, label, w)
    b:SetHeight(20)
    b:SetPoint("TOPLEFT", x, -36); x = x + w + 4
    b:SetScript("OnClick", function() ui.filter = key; ui.msg = nil; P.Refresh() end)
    ui.tabs[key] = b
  end

  local scroll = CreateFrame("ScrollFrame", "TunebookScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -64); scroll:SetSize(610, 312)
  ui.child = CreateFrame("Frame", nil, scroll); ui.child:SetSize(610, 1)
  scroll:SetScrollChild(ui.child)
  ui.detail = ui.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(604); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")
  if ui.detail.SetSpacing then ui.detail:SetSpacing(2) end

  ui.report = button(ui, "Report", 80); ui.report:SetPoint("BOTTOMRIGHT", -12, 12)
  ui.report:SetScript("OnClick", function() P.ShowReport(ui.filter) end)
  ui.guild = button(ui, "Ask guild", 86); ui.guild:SetPoint("RIGHT", ui.report, "LEFT", -6, 0)
  ui.guild:SetScript("OnClick", function() P.ShareClick("guild") end)
  ui.party = button(ui, "Ask group", 86); ui.party:SetPoint("RIGHT", ui.guild, "LEFT", -6, 0)
  ui.party:SetScript("OnClick", function() P.ShareClick("party") end)
  ui.check = button(ui, "Look again", 92); ui.check:SetPoint("RIGHT", ui.party, "LEFT", -6, 0)
  ui.check:SetScript("OnClick", function()
    local res, why = P.Scan("manual")
    ui.msg = res and (res.found > 0 and (P.Count(res.found, "new change") .. ".") or "No unexplained change.") or (why == "combat" and "After the fight." or "Paused.")
    P.Refresh()
  end)
  ui.status = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.status:SetPoint("BOTTOMLEFT", 14, 40); ui.status:SetWidth(600); ui.status:SetJustifyH("LEFT")
  local hint = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 14, 18); hint:SetWidth(300); hint:SetJustifyH("LEFT")
  hint:SetText("Changes your own level, talents, gear or buffs explain are left out.")

  ui:SetScript("OnShow", function() P.Refresh() end)
  ui:SetScript("OnHide", function()
    if ui:IsShown() then return end   -- Alt+Z hid the whole UI; the window was not closed
    if ui.auto then P.autoClosed = true end   -- closed after it opened by itself: no more auto-opening this session
    ui.auto = nil
    ui.msg = nil
  end)
  return ui
end

-- auto = true when Tunebook opens the window by itself.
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
    rep = CreateFrame("Frame", "TunebookReportFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    rep:SetSize(620, 360); rep:SetPoint("CENTER", 0, 0); rep:SetFrameStrata("FULLSCREEN_DIALOG")
    movable(rep); backdrop(rep); rep:Hide()
    tinsert(UISpecialFrames, "TunebookReportFrame")
    local title = rep:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 12, -10); title:SetText("Tunebook report: Ctrl+C to copy, paste it on the forums")
    rep.close = CreateFrame("Button", "TunebookReportClose", rep, "UIPanelCloseButton"); rep.close:SetPoint("TOPRIGHT", 0, 0)
    local scroll = CreateFrame("ScrollFrame", "TunebookReportScroll", rep, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(570, 310)
    rep.box = CreateFrame("EditBox", nil, scroll)
    rep.box:SetMultiLine(true); rep.box:SetAutoFocus(false); rep.box:SetFontObject("ChatFontNormal")
    rep.box:SetWidth(560)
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
