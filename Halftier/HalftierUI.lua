-- Halftier window: the 29 steps on the left, details on the right, five tabs.
local H = Halftier
local ui
local ROW_H = 15
local TABS = { "Step", "Shopping", "Checks", "Party", "Alts" }

local GREEN, GREY, GOLD, RED, WHITE = "|cff40c040", "|cff909090", "|cffd4a017", "|cffff6060", "|cffffffff"

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

-- Text for each tab --------------------------------------------------------------------------------
local function stepText(n)
  local me = H.Me()
  local lines = H.StepDetail(n)
  if n <= (me.done or 0) then table.insert(lines, 2, GREEN .. "Done.|r") end
  return table.concat(lines, "\n")
end

local function shoppingText()
  local me = H.Me()
  local order = H.Remaining(me)
  local out = { GOLD .. "Still needed for the rest of the chain|r", "" }
  local any = false
  for _, kind in ipairs({ "ah", "vendor", "quest" }) do
    local head = kind == "ah" and "Auction house or farm" or (kind == "vendor" and "Bought from an NPC" or "Quest drops and quest items")
    local rows = {}
    for _, m in ipairs(order) do
      if m.kind == kind then
        local color = m.missing == 0 and GREEN or WHITE
        rows[#rows + 1] = string.format("%s%s %d/%d|r %s(step %d%s)|r", color, m.name, math.min(m.have, m.need), m.need, GREY, m.steps[1], m.src and (", " .. m.src) or "")
      end
    end
    if #rows > 0 then
      any = true
      out[#out + 1] = GOLD .. head .. "|r"
      for _, r in ipairs(rows) do out[#out + 1] = r end
      out[#out + 1] = ""
    end
  end
  if not any then out[#out + 1] = "Nothing left to collect." end
  out[#out + 1] = "Fees still to pay: " .. H.Money(H.GoldNeeded(me))
  out[#out + 1] = GREY .. "Bank items count after you open your bank once.|r"
  return table.concat(out, "\n")
end

local function checksText()
  local out = { GOLD .. "Before the next steps|r", "" }
  for _, c in ipairs(H.Checks(H.Me())) do
    out[#out + 1] = (c.unknown and (GOLD .. "??|r ") or c.ok and (GREEN .. "OK|r ") or (RED .. "NO|r ")) .. c.text
  end
  return table.concat(out, "\n")
end

local function partyText()
  H.PruneParty()
  local out = { GOLD .. "Where your group should go next|r", "" }
  local others = 0
  for _ in pairs(H.session.party) do others = others + 1 end
  for _, e in ipairs(H.PartyPlan()) do
    local who = {}
    for _, p in ipairs(e.people) do who[#who + 1] = p.name .. GREY .. " (" .. p.step .. ")|r" end
    out[#out + 1] = WHITE .. e.dungeon .. "|r: " .. table.concat(who, ", ")
  end
  if #out == 2 then out[#out + 1] = "No dungeon in your next three steps." end
  out[#out + 1] = ""
  if others == 0 then
    out[#out + 1] = GREY .. "Group members with Halftier show up here automatically.|r"
  else
    for name, e in pairs(H.session.party) do
      out[#out + 1] = string.format("%s: step %d/29, %d/8 pieces", H.ShowName and H.ShowName(name) or name, e.done, H.PiecesDone(e.done))
    end
  end
  return table.concat(out, "\n")
end

local function altsText()
  local out = { GOLD .. "Your characters|r", "" }
  for _, a in ipairs(H.Alts()) do
    local r = a.rec
    local next = H.STEPS[(r.done or 0) + 1]
    local where = next and (" - next: " .. H.QuestNames(next, r.faction)[1]) or " - complete"
    out[#out + 1] = string.format("%s %s(%s)|r: step %d/29, %d/8 pieces%s", a.key, GREY, (r.class or "?"):lower(), r.done or 0, H.PiecesDone(r.done or 0), where)
  end
  return table.concat(out, "\n")
end

-- Rows -------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(230, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(226); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self)
    if self.step then ui.selected = self.step; ui.tab = "Step"; H.Refresh() end
  end)
  ui.rows[i] = r
  return r
end

function H.Refresh()
  if not ui or not ui:IsShown() then return end
  local me = H.Me()
  local done = me.done or 0
  local set = H.SETS[me.class or ""]
  ui.header:SetText(string.format("%s%s|r   Pieces %d/8   Step %d/29   Fees left %s",
    GOLD, set and set.name or "Tier 0.5", H.PiecesDone(done), math.min(done + 1, 29), H.Money(H.GoldNeeded(me))))
  ui.selected = ui.selected or math.min(done + 1, 29)

  local i, y = 0, 0
  for _, stage in ipairs(H.STAGES) do
    i = i + 1
    local head = getRow(i)
    head.step = nil
    head:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    head.text:SetText(GOLD .. "Stage " .. stage.n .. ": " .. stage.label .. "|r")
    head:Show()
    for _, st in ipairs(H.STEPS) do
      if st.stage == stage.n then
        i = i + 1
        local row = getRow(i)
        row.step = st.n
        row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
        local mark
        if st.n <= done then mark = GREEN .. "+|r "
        elseif H.session.log[st.n] then mark = GOLD .. ">|r "
        elseif st.n == done + 1 then mark = WHITE .. ">|r "
        else mark = GREY .. "-|r " end
        local name = H.QuestNames(st, me.faction)[1]
        local color = (st.n == ui.selected) and GOLD or (st.n <= done and GREY or WHITE)
        row.text:SetText(string.format("%s%s%2d %s|r", mark, color, st.n, name))
        row:Show()
      end
    end
  end
  for j = i + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))

  local text
  if ui.tab == "Shopping" then text = shoppingText()
  elseif ui.tab == "Checks" then text = checksText()
  elseif ui.tab == "Party" then text = partyText()
  elseif ui.tab == "Alts" then text = altsText()
  else text = stepText(ui.selected) end
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do
    if name == (ui.tab or "Step") then b:LockHighlight() else b:UnlockHighlight() end
  end
end

function H.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "HalftierFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(600, 470)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "HalftierFrame")
  ui.rows, ui.tabs, ui.tab = {}, {}, "Step"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Halftier")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -16); ui.header:SetWidth(450); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "HalftierStepScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(232, 380)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(232, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "HalftierDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 272, -40); dscroll:SetSize(290, 380)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(290, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(284); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")
  if ui.detail.SetSpacing then ui.detail:SetSpacing(2) end

  local x = 12
  for _, name in ipairs(TABS) do
    local b = button(ui, name, 84, function() ui.tab = name; if name == "Party" then H.Query(true) end; H.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 12); x = x + 88
    ui.tabs[name] = b
  end
  local foot = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  foot:SetPoint("BOTTOMRIGHT", -14, 18); foot:SetText(Halftier.CMD .. " help")

  ui:SetScript("OnShow", H.Refresh)
end

function H.Show() if not ui then H.BuildUI() end; ui:Show(); H.Refresh() end
function H.Hide() if ui then ui:Hide() end end
function H.Toggle() if not ui then H.BuildUI() end; if ui:IsShown() then ui:Hide() else H.Show() end end
H.OnChange(function() H.Refresh() end)

-- Tooltip lines ----------------------------------------------------------------------------------
local function addLines(tt)
  if not H.db or not H.db.opts.tooltip or not tt or not tt.GetItem then return end
  local name, link = tt:GetItem()
  if not name and link then name = link:match("%[(.-)%]") end
  for _, line in ipairs(H.TooltipLines(name, link)) do tt:AddLine(line, 0.83, 0.63, 0.09) end
end
H.addTooltipLines = addLines

function H.HookTooltip()
  if H.tooltipHooked then return end
  H.tooltipHooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    -- only the main and the chat-link tooltip: comparison tooltips would get the lines twice
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt)
      if tt == GameTooltip or tt == ItemRefTooltip then addLines(tt) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", addLines)
  end
end
