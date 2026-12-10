-- Cratewise window: all 30 crates on the left (yours on top), bundles on the right; Crate / Favor / Alts tabs.
local C = Cratewise
local ui
local ROW_H = 14
local TABS = { "Crate", "Favor", "Alts" }
local GREEN, GREY, GOLD, WHITE, TAN = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffc8a060"
local STATE_COLOR = { ready = GREEN, bank = GOLD, alts = GOLD, short = GREY }

local function sortedCrates()
  local me = C.Me()
  local held, rest = {}, {}
  for _, def in ipairs(C.CRATES) do
    local bags, bank = C.Have(me, def.name)
    if bags + bank > 0 then held[#held + 1] = def else rest[#rest + 1] = def end
  end
  return held, rest
end

local function crateText(def)
  local me = C.Me()
  local bags, bank = C.Have(me, def.name)
  local out = { TAN .. def.name .. "|r", string.format("%s tier, level %d. Fill it with ONE bundle:", def.tier, C.TIERS[def.tier].level), "" }
  for _, o in ipairs(C.Options(def)) do
    out[#out + 1] = (STATE_COLOR[o.state] or WHITE) .. C.OptionText(o) .. "|r"
  end
  out[#out + 1] = ""
  if bags + bank > 0 then
    out[#out + 1] = string.format("You hold %d%s.", bags + bank, bank > 0 and string.format(" (%d in the bank)", bank) or "")
  else
    out[#out + 1] = GREY .. "You do not hold this crate. It drops from monsters from level " .. C.TIERS[def.tier].level .. ".|r"
  end
  local f = C.TIERS[def.tier].favor
  out[#out + 1] = string.format("Sealed, it is worth %d-%d Merchant's Favor.", f[1], f[2])
  out[#out + 1] = GREY .. C.CHECK .. "|r"
  return table.concat(out, "\n")
end

local function favorText()
  local me = C.Me()
  local out = { TAN .. "Merchant's Favor|r", "" }
  local have = C.Favor()
  out[#out + 1] = have and ("You have " .. have .. " Favor.") or "Favor not visible yet: open your currency tab once."
  local week, days = C.FavorWeek()
  if week > 0 then out[#out + 1] = string.format("Gained in the last 7 days: %d (on %d day%s).", week, days, days == 1 and "" or "s") end
  local sealed, total, notarized = C.Sealed(me)
  if total + notarized > 0 then
    local lo, hi = C.SealedFavor(me)
    local t = C.TURNIN[me.faction] or C.TURNIN.Alliance
    out[#out + 1] = string.format("In your bags: %d sealed crate%s (%d-%d Favor)%s. Turn in at %s, %s.", total, total == 1 and "" or "s", lo, hi,
      notarized > 0 and string.format(" and %d notarized container%s", notarized, notarized == 1 and "" or "s") or "", t.npc, t.where)
  end
  out[#out + 1] = ""
  local g = C.GoalLine()
  out[#out + 1] = g or "No goal set. " .. Cratewise.CMD .. " goal kodo (or mule, license, cert, tabard, a number)."
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "What Favor buys|r"
  for _, goal in ipairs(C.GOALS) do
    out[#out + 1] = string.format("%s: %d (%s)%s", goal.name, goal.cost, goal.rep, goal.note and (", " .. goal.note) or "")
  end
  return table.concat(out, "\n")
end

local function altsText()
  local out = { TAN .. "Your characters|r", "" }
  local keys = {}
  for key in pairs(C.db.chars) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local rec = C.db.chars[key]
    local names = {}
    for _, h in ipairs(C.Held(rec)) do names[#names + 1] = h.def.short .. (h.bags + h.bank > 1 and (" x" .. (h.bags + h.bank)) or "") end
    local _, sealed, notarized = C.Sealed(rec)
    out[#out + 1] = string.format("%s%s|r %s(%s)|r", WHITE, key, GREY, rec.faction or "?")
    out[#out + 1] = "  " .. (#names > 0 and table.concat(names, ", ") or (GREY .. "no crates|r")) ..
      ((sealed + notarized) > 0 and string.format("; %d sealed", sealed + notarized) or "")
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Materials on alts of your faction and realm count in the bundle list; mail them over to fill.|r"
  return table.concat(out, "\n")
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(210, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(206); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) if self.crate then ui.selected = self.crate; ui.tab = "Crate"; C.Refresh() end end)
  ui.rows[i] = r
  return r
end

function C.Refresh()
  if not ui or not ui:IsShown() then return end
  local me = C.Me()
  local held, rest = sortedCrates()
  ui.selected = ui.selected or (held[1] and held[1].name) or C.CRATES[1].name
  local i, y = 0, 0
  local function header(text)
    i = i + 1
    local r = getRow(i); r.crate = nil
    r:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    r.text:SetText(GOLD .. text .. "|r"); r:Show()
  end
  local function crateRow(def)
    i = i + 1
    local r = getRow(i); r.crate = def.name
    r:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    local bags, bank = C.Have(me, def.name)
    local mark = ""
    if bags + bank > 0 then
      local st = C.Options(def)[1].state
      mark = (STATE_COLOR[st] or WHITE) .. (st == "ready" and "+ " or "> ") .. "|r"
    end
    local color = def.name == ui.selected and GOLD or (bags + bank > 0 and WHITE or GREY)
    r.text:SetText(mark .. color .. def.short .. (bags + bank > 1 and (" x" .. (bags + bank)) or "") .. "|r")
    r:Show()
  end
  if #held > 0 then header("Your crates"); for _, def in ipairs(held) do crateRow(def) end end
  header("All crates")
  for _, def in ipairs(rest) do crateRow(def) end
  for j = i + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))

  local ready = 0
  for _, def in ipairs(held) do if C.Options(def)[1].state == "ready" then ready = ready + 1 end end
  local _, sealed, notarized = C.Sealed(me)
  ui.header:SetText(string.format("%d crate%s held, %d ready to fill, %d sealed", #held, #held == 1 and "" or "s", ready, sealed + notarized))

  local text
  if ui.tab == "Favor" then text = favorText()
  elseif ui.tab == "Alts" then text = altsText()
  else text = crateText(C.BY_NAME[ui.selected]) end
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
end

function C.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "CratewiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(560, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "CratewiseFrame")
  ui.rows, ui.tabs, ui.tab = {}, {}, "Crate"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Cratewise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 120, -16)

  local scroll = CreateFrame("ScrollFrame", "CratewiseListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(212, 330)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(212, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "CratewiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 250, -40); dscroll:SetSize(276, 330)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(276, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(270); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  local x = 12
  for _, name in ipairs(TABS) do
    local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
    b:SetSize(90, 22); b:SetText(name)
    b:SetScript("OnClick", function() ui.tab = name; C.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 12); x = x + 94
    ui.tabs[name] = b
  end
  local legend = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  legend:SetPoint("BOTTOMRIGHT", -14, 18)
  legend:SetText(GREEN .. "+|r fill now  " .. GOLD .. ">|r bank or alt needed")
  ui:SetScript("OnShow", C.Refresh)
end

function C.Show() if not ui then C.BuildUI() end; ui:Show(); C.Refresh() end
function C.Hide() if ui then ui:Hide() end end
function C.Toggle() if not ui then C.BuildUI() end; if ui:IsShown() then ui:Hide() else C.Show() end end
C.OnChange(function() C.Refresh() end)

local function addLines(tt)
  if not C.db or not C.db.opts.tooltip or C.Paused() or not tt or not tt.GetItem then return end
  if (GameTooltip or ItemRefTooltip) and tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
  local name, link = tt:GetItem()
  if not name and link then name = link:match("%[(.-)%]") end
  for _, line in ipairs(C.TooltipLines(name)) do tt:AddLine(line, 0.78, 0.63, 0.38) end
end

function C.HookTooltip()
  if C.tooltipHooked then return end
  C.tooltipHooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) addLines(tt) end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", addLines)
  end
end
