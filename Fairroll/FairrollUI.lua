-- Fairroll window: runs on the left; Rolls / Players / Rule tabs on the right. Unit tooltips show what you have seen.
local F = Fairroll
local ui
local ROW_H = 14
local TABS = { "Rolls", "Players", "Rule" }
local GREEN, GREY, GOLD, WHITE, RED, TAN = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060"
local CHOICE_COLOR = { need = GOLD, greed = WHITE, pass = GREY }

local function when(t)
  if not t or t == 0 or not date then return "" end
  return date("%m-%d %H:%M", t)
end

local function runLabel(run)
  return string.format("%s %s(%d)|r", run.zone or "?", GREY, #run.rolls)
end

local function rollsText(run)
  if not run then return GREY .. "No rolls seen yet. Fairroll starts a run when you enter a dungeon or the first roll starts.|r" end
  local out = { TAN .. (run.zone or "?") .. "|r  " .. GREY .. when(run.start) .. "|r", "" }
  local summary = F.RunSummary(run)
  if #summary > 0 then
    out[#out + 1] = GOLD .. "Who got what|r"
    for _, s in ipairs(summary) do
      out[#out + 1] = string.format("%s: %d won, %d Need%s%s", s.name, s.wins, s.needs, s.needs == 1 and "" or "s",
        s.flagged > 0 and (RED .. string.format(", %d against the rule", s.flagged) .. "|r") or "")
    end
    out[#out + 1] = ""
  end
  for i = #run.rolls, 1, -1 do
    local r = run.rolls[i]
    local result = r.winner and (GREEN .. "won by " .. r.winner .. "|r") or (r.allPassed and (GREY .. "everyone passed|r") or (GREY .. "rolling|r"))
    out[#out + 1] = (r.link or r.item) .. "  " .. result
    local names = {}
    for name in pairs(r.choices) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      local c = r.choices[name]
      local line = string.format("   %s%s %s%s|r", CHOICE_COLOR[c.c] or WHITE, name, c.c, c.num and (" " .. c.num) or "")
      if c.why then line = line .. RED .. "  " .. c.why .. "|r" end
      out[#out + 1] = line
    end
  end
  return table.concat(out, "\n")
end

local function playersText()
  local list = F.Players()
  local out = { TAN .. "Players you rolled with|r", GREY .. "Only what you saw in your own groups. Nobody else sees this.|r", "" }
  if #list == 0 then out[#out + 1] = GREY .. "Nobody yet.|r" end
  for _, e in ipairs(list) do
    local p = e.rec
    local cname = p.class and F.CLASSES[p.class] and F.CLASSES[p.class].name or "?"
    local head = string.format("%s%s|r %s(%s)|r  %d Need%s, %d won", WHITE, e.name, GREY, cname, p.needs or 0, (p.needs or 0) == 1 and "" or "s", p.wins or 0)
    if (p.flagged or 0) > 0 then head = head .. RED .. string.format(", %d against the rule", p.flagged) .. "|r" end
    out[#out + 1] = head
    for _, r in ipairs(p.recent or {}) do
      out[#out + 1] = string.format("   %s%s: %s|r", GREY, r.item, r.why)
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. Fairroll.CMD .. " forget <name> deletes a record.|r"
  return table.concat(out, "\n")
end

local function ruleText()
  local rule = F.Rule()
  local out = { TAN .. "Loot rule|r", "" }
  out[#out + 1] = GOLD .. F.RULES[rule].name .. "|r"
  out[#out + 1] = F.RULES[rule].text
  local by = F.RuleBy()
  if by then out[#out + 1] = GREY .. "Set by the group leader, " .. by .. ".|r"
  elseif F.groupKind() then out[#out + 1] = GREY .. "Your own rule. The leader's rule replaces it when the leader runs Fairroll.|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Pick one|r (" .. Fairroll.CMD .. " rule <name>)"
  for _, k in ipairs(F.RULE_ORDER) do
    out[#out + 1] = string.format("%s%s|r: %s", k == rule and GREEN or WHITE, k, F.RULES[k].text)
  end
  out[#out + 1] = ""
  out[#out + 1] = Fairroll.CMD .. " tell posts the rule in group chat. Only the rule: Fairroll never posts names."
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Gear by class|r"
  local order = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
  for _, cls in ipairs(order) do
    local c = F.CLASSES[cls]
    local armor = F.ARMOR_NAMES[c.best] .. (c.bestAt and (", " .. F.ARMOR_NAMES[c.bestAt[2]] .. " from " .. c.bestAt[1]) or "")
    out[#out + 1] = string.format("%s: %s", c.name, armor)
  end
  return table.concat(out, "\n")
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(190, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(186); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) if self.runIndex then ui.selected = self.runIndex; ui.tab = "Rolls"; F.Refresh() end end)
  ui.rows[i] = r
  return r
end

function F.Refresh()
  if not ui or not ui:IsShown() then return end
  local runs = F.me.runs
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
  ui.header:SetText(string.format("Rule: %s%s", F.RULES[F.Rule()].name, F.RuleBy() and (" (leader " .. F.RuleBy() .. ")") or ""))
  local text
  if ui.tab == "Players" then text = playersText()
  elseif ui.tab == "Rule" then text = ruleText()
  else text = rollsText(runs[ui.selected]) end
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
end

function F.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "FairrollFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(580, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "FairrollFrame")
  ui.rows, ui.tabs, ui.tab = {}, {}, "Rolls"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Fairroll")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -16)

  local scroll = CreateFrame("ScrollFrame", "FairrollListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(192, 330)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(192, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "FairrollDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 230, -40); dscroll:SetSize(316, 330)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(316, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(310); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  local x = 12
  for _, name in ipairs(TABS) do
    local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
    b:SetSize(90, 22); b:SetText(name)
    b:SetScript("OnClick", function() ui.tab = name; F.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 12); x = x + 94
    ui.tabs[name] = b
  end
  ui:SetScript("OnShow", F.Refresh)
end

function F.Show() if not ui then F.BuildUI() end; ui:Show(); F.Refresh() end
function F.Hide() if ui then ui:Hide() end end
function F.Toggle() if not ui then F.BuildUI() end; if ui:IsShown() then ui:Hide() else F.Show() end end
F.OnChange(function() F.Refresh() end)

-- Unit tooltips: what you have seen from this player.
local function addUnit(tt)
  if not F.db or not F.db.opts.tooltip or F.Paused() or not tt or not tt.GetUnit then return end
  local name, unit = tt:GetUnit()
  if not name or (issecretvalue and issecretvalue(name)) or (unit and UnitIsPlayer and not UnitIsPlayer(unit)) then return end
  local line = F.PlayerLine(F.shortName(name))
  if line then tt:AddLine("Fairroll: " .. line, 0.88, 0.69, 0.31, true) end
end
F.AddUnitLines = addUnit

function F.HookTooltip()
  if F.tooltipHooked then return end
  F.tooltipHooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) addUnit(tt) end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetUnit", addUnit)
  end
end
