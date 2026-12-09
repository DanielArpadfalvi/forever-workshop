-- Reservewise window: Reserves (by item) / Players / Session tabs, an import-export box and tooltip lines.
local R = Reservewise
local ui, box
local TABS = { "Reserves", "Players", "Session" }
local GREEN, GREY, GOLD, WHITE, RED, TAN = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffd08040"

local function headerText(sess)
  if not sess then return GREY .. "No session. /sr start ony 1 opens one.|r" end
  local who = R.IsOwner() and "your session" or ("shared by " .. (sess.owner or "?"))
  return string.format("%s%s|r  %d per player, %s  %s(%s)|r", TAN, sess.raid, sess.limit,
    sess.locked and (RED .. "locked|r") or (GREEN .. "open|r"), GREY, who)
end

local function reservesText(sess)
  if not sess then return GREY .. "Start a session with /sr start <raid> [per player], or join a raid whose leader runs Reservewise.|r" end
  local out = {}
  local groups = R.ByItem(sess)
  if #groups == 0 then out[#out + 1] = GREY .. "No reserves yet.|r" end
  for _, g in ipairs(groups) do
    local col = #g.players > 1 and GOLD or WHITE
    out[#out + 1] = string.format("%s  %s(%d)|r", R.ItemText(g.item), col, #g.players)
    out[#out + 1] = GREY .. "   " .. table.concat(g.players, ", ") .. "|r"
  end
  if sess.won and #sess.won > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. "Awarded|r"
    for _, w in ipairs(sess.won) do
      out[#out + 1] = string.format("%s -> %s%s", w.item, w.player, w.roll and (GREY .. " (" .. w.roll .. ")|r") or GREY .. " (only reserve)|r")
    end
  end
  local roll = R.session.roll
  if roll then
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. "Rolling: |r" .. R.ItemText(roll.item)
    for _, p in ipairs(roll.order) do
      local v = roll.rolls[p]
      out[#out + 1] = string.format("   %s: %s", p, v and (WHITE .. v .. "|r") or (GREY .. "waiting|r"))
    end
  end
  return table.concat(out, "\n")
end

local function playersText(sess)
  if not sess then return GREY .. "No session.|r" end
  local out = {}
  local names = {}
  for p in pairs(sess.reserves) do names[#names + 1] = p end
  table.sort(names)
  local roster = R.Roster()
  for _, p in ipairs(names) do
    local items = {}
    for _, it in ipairs(sess.reserves[p]) do items[#items + 1] = it.name end
    out[#out + 1] = string.format("%s%s|r: %s", roster[p] and WHITE or GREY, p, table.concat(items, ", "))
  end
  if #names == 0 then out[#out + 1] = GREY .. "Nobody has reserved yet.|r" end
  local missing = R.Missing(sess)
  out[#out + 1] = ""
  if #missing > 0 then
    out[#out + 1] = GOLD .. "No reserve yet (" .. #missing .. "):|r " .. table.concat(missing, ", ")
  else
    out[#out + 1] = GREEN .. "Everyone in the group has reserved.|r"
  end
  out[#out + 1] = GREY .. "Grey names have reserves but are not in the group now.|r"
  return table.concat(out, "\n")
end

local function sessionText(sess)
  local out = {}
  if R.IsOwner() then
    local s = R.db.session
    out[#out + 1] = "Whisper replies: " .. (R.db.opts.whisper and GREEN .. "on|r" or GREY .. "off|r") .. "   Roll time: " .. R.db.opts.rollTime .. " s"
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. "Log|r"
    for i = #s.log, math.max(1, #s.log - 40), -1 do
      local e = s.log[i]
      out[#out + 1] = GREY .. (date and date("%H:%M", e.t) or "") .. "|r " .. e.text
    end
  elseif sess then
    out[#out + 1] = "You see " .. (sess.owner or "?") .. "'s list. Reserve by whispering them 'sr [item]'."
  else
    out[#out + 1] = "Raid leaders: /sr start <raid> [per player] opens a session. Raiders whisper you 'sr [item]' and get an answer, with or without the addon."
    out[#out + 1] = ""
    out[#out + 1] = "Already collected reserves on softres.it? Open a session, then Import and paste its CSV export."
    if R.db.last then
      out[#out + 1] = ""
      out[#out + 1] = GREY .. "Last session: " .. R.db.last.raid .. ". Export still shows its list.|r"
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "/sr help lists every command.|r"
  return table.concat(out, "\n")
end

function R.Refresh()
  if not ui or not ui:IsShown() then return end
  local sess = R.Active()
  ui.header:SetText(headerText(sess))
  local text
  if ui.tab == "Players" then text = playersText(sess)
  elseif ui.tab == "Session" then text = sessionText(sess)
  else text = reservesText(sess) end
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
  local owner = R.IsOwner()
  for _, b in ipairs(ui.ownerButtons) do if owner then b:Enable() else b:Disable() end end
  ui.lockButton:SetText(owner and R.db.session.locked and "Unlock" or "Lock")
end

-- Import / export box ------------------------------------------------------------------------------------------------
local function buildBox()
  box = CreateFrame("Frame", "ReservewiseBox", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  box:SetSize(460, 300); box:SetPoint("CENTER", 0, 60); box:SetFrameStrata("FULLSCREEN_DIALOG")
  box:EnableMouse(true); box:SetMovable(true); box:RegisterForDrag("LeftButton")
  box:SetScript("OnDragStart", box.StartMoving); box:SetScript("OnDragStop", box.StopMovingOrSizing)
  if box.SetBackdrop then
    box:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  tinsert(UISpecialFrames, "ReservewiseBox")
  box.title = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  box.title:SetPoint("TOPLEFT", 12, -10)
  local close = CreateFrame("Button", nil, box, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "ReservewiseBoxScroll", box, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -32); scroll:SetSize(410, 220)
  box.edit = CreateFrame("EditBox", nil, scroll)
  box.edit:SetMultiLine(true); box.edit:SetAutoFocus(false); box.edit:SetFontObject(ChatFontNormal)
  box.edit:SetWidth(400); box.edit:SetHeight(220)
  box.edit:SetScript("OnEscapePressed", function() box:Hide() end)
  scroll:SetScrollChild(box.edit)
  box.ok = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
  box.ok:SetSize(100, 22); box.ok:SetPoint("BOTTOMRIGHT", -12, 12); box.ok:SetText("Import")
  box.ok:SetScript("OnClick", function()
    local added, skipped = R.ImportCSV(box.edit:GetText())
    R.say(string.format("Imported %d reserve%s.", added, added == 1 and "" or "s"))
    for i = 1, math.min(#skipped, 10) do R.say("  skipped " .. skipped[i]) end
    if #skipped > 10 then R.say(string.format("  and %d more skipped", #skipped - 10)) end
    box:Hide()
  end)
  box.note = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  box.note:SetPoint("BOTTOMLEFT", 12, 18); box.note:SetWidth(320); box.note:SetJustifyH("LEFT")
  box:Hide()
end

function R.ShowImport()
  if not R.IsOwner() then R.say("Open a session first: /sr start <raid>.") return end
  if not box then buildBox() end
  box.title:SetText("Import soft reserves")
  box.note:SetText("Paste the softres.it CSV export (or Player,Item lines).")
  box.edit:SetText("")
  box.ok:Show()
  box:Show(); box.edit:SetFocus()
end

function R.ShowExport()
  local text = R.ExportText()
  if text == "" then R.say("Nothing to export.") return end
  if not box then buildBox() end
  box.title:SetText("Export soft reserves")
  box.note:SetText("Ctrl+C copies the selected text.")
  box.edit:SetText(text)
  box.ok:Hide()
  box:Show(); box.edit:SetFocus(); box.edit:HighlightText()
end

-- Main window ------------------------------------------------------------------------------------------------------------
local function button(label, width, onClick)
  local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
  b:SetSize(width, 22); b:SetText(label); b:SetScript("OnClick", onClick)
  return b
end

function R.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "ReservewiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(460, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "ReservewiseFrame")
  ui.tabs, ui.tab, ui.ownerButtons = {}, "Reserves", {}

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Reservewise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 12, -34); ui.header:SetWidth(430); ui.header:SetJustifyH("LEFT")

  local dscroll = CreateFrame("ScrollFrame", "ReservewiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 12, -54); dscroll:SetSize(410, 290)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(410, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(404); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  local x = 12
  for _, name in ipairs(TABS) do
    local b = button(name, 84, function() ui.tab = name; R.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 40); x = x + 88
    ui.tabs[name] = b
  end
  local announce = button("Announce", 84, function() R.Slash("announce") end)
  announce:SetPoint("BOTTOMLEFT", 12, 12)
  ui.lockButton = button("Lock", 84, function() R.Slash(R.db.session and R.db.session.locked and "unlock" or "lock") end)
  ui.lockButton:SetPoint("BOTTOMLEFT", 100, 12)
  local import = button("Import", 84, function() R.ShowImport() end)
  import:SetPoint("BOTTOMLEFT", 188, 12)
  local export = button("Export", 84, function() R.ShowExport() end)
  export:SetPoint("BOTTOMLEFT", 276, 12)
  ui.ownerButtons = { announce, ui.lockButton, import }
  ui:SetScript("OnShow", R.Refresh)
end

function R.Show() if not ui then R.BuildUI() end; ui:Show(); R.Refresh() end
function R.HideUI() if ui then ui:Hide() end; if box then box:Hide() end end
function R.Toggle() if not ui then R.BuildUI() end; if ui:IsShown() then ui:Hide() else R.Show() end end
R.OnChange(function() R.Refresh() end)

-- Tooltip ----------------------------------------------------------------------------------------------------------------
local function addLines(tt)
  if not R.db or not tt or not tt.GetItem then return end
  if (GameTooltip or ItemRefTooltip) and tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
  local name, link = tt:GetItem()
  if not name and link then name = link:match("%[(.-)%]") end
  if not name and not link then return end
  for _, line in ipairs(R.TooltipLines(name, link)) do tt:AddLine(line, 0.82, 0.5, 0.25) end
end

function R.HookTooltip()
  if R.tooltipHooked then return end
  R.tooltipHooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) addLines(tt) end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", addLines)
  end
end
