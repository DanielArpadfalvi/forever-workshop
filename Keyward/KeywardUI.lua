-- Keyward window: dungeons on the left, details on the right; Dungeon / Group / Alts tabs.
local K = Keyward
local ui
local ROW_H = 18
local TABS = { "Dungeon", "Group", "Alts" }
local GREEN, GREY, GOLD, WHITE, BLUE = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cff7fc8f8"

local MARK = { bags = GREEN .. "+|r", bank = GOLD .. "b|r", done = GOLD .. "?|r", chain = GOLD .. ">|r", none = GREY .. "-|r", free = GREY .. " |r" }

local function groupText()
  local out = { BLUE .. "Your group|r", "" }
  if not K.groupKind() then
    out[#out + 1] = "You are not in a group. Group members with Keyward share their keys here automatically."
    return table.concat(out, "\n")
  end
  K.PruneParty()
  for _, inst in ipairs(K.INSTANCES) do
    if #inst.items > 0 then
      local g = K.GroupStatus(inst)
      local color = (inst.need == "nice") and GREY or (g.ok and GREEN or WHITE)
      out[#out + 1] = color .. K.GroupLine(inst) .. "|r"
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Only keys in bags or on the keyring count: a key in the bank does not open a door.|r"
  return table.concat(out, "\n")
end

local function altsText()
  local out = { BLUE .. "Your characters|r", "" }
  for _, a in ipairs(K.Alts()) do
    local have, partial = {}, {}
    for _, inst in ipairs(K.INSTANCES) do
      local st = K.Status(a.rec, inst)
      if st == "bags" then have[#have + 1] = inst.short
      elseif st == "bank" then have[#have + 1] = inst.short .. " (bank)"
      elseif st == "chain" then partial[#partial + 1] = inst.short end
    end
    out[#out + 1] = string.format("%s%s|r %s(%s %s)|r", WHITE, a.key, GREY, (a.rec.class or "?"):lower(), a.rec.level or "?")
    out[#out + 1] = "  " .. (#have > 0 and (GREEN .. table.concat(have, ", ") .. "|r") or (GREY .. "no keys yet|r"))
    if #partial > 0 then out[#out + 1] = "  " .. GOLD .. "in progress: " .. table.concat(partial, ", ") .. "|r" end
    local other = K.OtherKeys(a.rec)
    if #other > 0 then out[#out + 1] = "  other keys: " .. table.concat(other, ", ") end
  end
  return table.concat(out, "\n")
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(200, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 4, 0); r.text:SetWidth(194); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) ui.selected = self.inst; ui.tab = "Dungeon"; K.Refresh() end)
  ui.rows[i] = r
  return r
end

function K.Refresh()
  if not ui or not ui:IsShown() then return end
  local me = K.Me()
  ui.selected = ui.selected or K.INSTANCES[1].key
  local ready, total = 0, 0
  for i, inst in ipairs(K.INSTANCES) do
    local st = K.Status(me, inst)
    if #inst.items > 0 and inst.need ~= "nice" then
      total = total + 1
      if st == "bags" then ready = ready + 1 end
    end
    local row = getRow(i)
    row.inst = inst.key
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    local color = (inst.key == ui.selected) and GOLD or WHITE
    row.text:SetText(string.format("%s %s%s|r", MARK[st] or " ", color, inst.name))
    row:Show()
  end
  ui.header:SetText(string.format("Ready to open %d of %d locked doors", ready, total))
  local text
  if ui.tab == "Group" then text = groupText()
  elseif ui.tab == "Alts" then text = altsText()
  else
    local inst = K.BY_KEY[ui.selected]
    local lines = K.DetailLines(inst)
    lines[1] = BLUE .. lines[1] .. "|r"
    text = table.concat(lines, "\n\n")
  end
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do
    if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end
  end
end

function K.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "KeywardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(560, 400)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "KeywardFrame")
  ui.rows, ui.tabs, ui.tab = {}, {}, "Dungeon"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Keyward")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -16)

  ui.list = CreateFrame("Frame", nil, ui)
  ui.list:SetPoint("TOPLEFT", 12, -42); ui.list:SetSize(200, #K.INSTANCES * ROW_H)

  local dscroll = CreateFrame("ScrollFrame", "KeywardDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 226, -42); dscroll:SetSize(300, 310)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(300, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(294); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  local x = 12
  for _, name in ipairs(TABS) do
    local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
    b:SetSize(90, 22); b:SetText(name)
    b:SetScript("OnClick", function() ui.tab = name; if name == "Group" then K.Query(true) end; K.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 12); x = x + 94
    ui.tabs[name] = b
  end
  local legend = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  legend:SetPoint("BOTTOMRIGHT", -14, 18)
  legend:SetText(GREEN .. "+|r carried  " .. GOLD .. "b|r bank  " .. GOLD .. ">|r in progress")
  ui:SetScript("OnShow", K.Refresh)
end

function K.Show() if not ui then K.BuildUI() end; ui:Show(); K.Refresh() end
function K.Toggle() if not ui then K.BuildUI() end; if ui:IsShown() then ui:Hide() else K.Show() end end
function K.Hide() if ui then ui:Hide() end end
K.OnChange(function() K.Refresh() end)

local function addLines(tt)
  if not K.db or not K.db.opts.tooltip or K.IsPaused() or not tt or not tt.GetItem then return end
  if (GameTooltip or ItemRefTooltip) and tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
  local name, link = tt:GetItem()
  if not name and link then name = link:match("%[(.-)%]") end
  for _, line in ipairs(K.TooltipLines(name)) do tt:AddLine(line, 0.5, 0.78, 0.97) end
end

function K.HookTooltip()
  if K.tooltipHooked then return end
  K.tooltipHooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) addLines(tt) end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", addLines)
  end
end
