-- Weekwise window: characters on the left; Board / This week / Chores tabs on the right.
local W = Weekwise
local ui
local ROW_H = 14
local TABS = { "Board", "This week", "Chores" }
local GREEN, GREY, GOLD, WHITE, RED, TAN = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060"
local STATE = {
  done = GREEN .. "done|r", open = GOLD .. "open|r", skip = GREY .. "skipped|r", low = GREY .. "level too low|r",
}

local function stamp() return time and time() or 0 end

local function stateText(rec, chore)
  local st, l = W.State(rec, chore)
  if st == "log" then
    return (l.complete and GREEN or GOLD) .. string.format("in the log, %d/%d%s|r", l.have, l.need, l.complete and ", ready to turn in" or "")
  end
  return STATE[st] or st
end

-- Craftsman's Writs on one character: a count, not a chore (one-time quests since the 2026-12-08 hotfix).
function W.WritLine(rec)
  local w = type(rec.writs) == "table" and rec.writs or nil
  if not w then return "Craftsman's Writs: " .. GREY .. "not seen since Weekwise 0.1.5|r" end
  local parts = { string.format("%d turned in", tonumber(w.n) or 0) }
  if (w.inLog or 0) > 0 then
    parts[#parts + 1] = string.format("%d in the log%s", w.inLog, (w.ready or 0) > 0 and (", " .. w.ready .. " ready") or "")
  end
  return "Craftsman's Writs: " .. table.concat(parts, ", ") .. GREY .. " (since Weekwise 0.1.5)|r"
end

local function charText(key)
  local rec = W.db.chars[key]
  if not rec then return "" end
  local out = { TAN .. key .. "|r  " .. GREY .. "level " .. (rec.level or "?") .. "|r", "" }
  for _, c in ipairs(W.VisibleChores()) do
    out[#out + 1] = string.format("%s (%s): %s", c.name, W.PeriodName(c), stateText(rec, c))
    local l = rec.log[c.key]
    if l and #l.missing > 0 then
      for _, m in ipairs(l.missing) do out[#out + 1] = GREY .. "   - " .. m .. "|r" end
    end
  end
  out[#out + 1] = W.WritLine(rec)
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Raids|r"
  for _, r in ipairs(W.RAIDS) do
    local l = W.LockFor(rec, r.name)
    out[#out + 1] = string.format("%s: %s", r.name, l and (RED .. string.format("saved %d/%d, resets in %s", l.progress or 0, l.total or 0, W.Duration(l.resetAt - stamp())) .. "|r") or (GREEN .. "free|r"))
  end
  local other = {}
  for _, l in ipairs(W.Locks(rec)) do
    local known = false
    for _, r in ipairs(W.RAIDS) do if W.SameRaid(r.name, l.name) then known = true end end
    if not known then other[#other + 1] = l.name .. " (" .. W.Duration(l.resetAt - stamp()) .. ")" end
  end
  if #other > 0 then out[#out + 1] = "Also saved: " .. table.concat(other, ", ") end
  if key ~= W.key then out[#out + 1] = ""; out[#out + 1] = GREY .. "As of this character's last login.|r" end
  return table.concat(out, "\n")
end

local function weekText()
  local out = { TAN .. "This week|r", "" }
  local wAt, dAt = W.ResetAt("weekly"), W.ResetAt("daily")
  out[#out + 1] = "Weekly reset in " .. (wAt and W.Duration(wAt - stamp()) or "?") .. ", daily reset in " .. (dAt and W.Duration(dAt - stamp()) or "?") .. "."
  out[#out + 1] = ""
  local v = W.WeekVariant()
  out[#out + 1] = GOLD .. "In Demand|r (Pix Xizzix, Booty Bay)"
  if v then
    out[#out + 1] = v.name .. ": " .. table.concat(v.dungeons, ", ")
    if v.keys then out[#out + 1] = GREY .. v.keys .. "|r" end
  else
    out[#out + 1] = GREY .. "Not seen yet this week. It shows here once a character has the quest.|r"
  end
  out[#out + 1] = GREY .. "Variants: " .. (function()
    local n = {}
    for _, x in ipairs(W.VARIANTS) do n[#n + 1] = x.name end
    return table.concat(n, ", ")
  end)() .. "|r"
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Raids free|r"
  for _, r in ipairs(W.RAIDS) do
    local free = {}
    for _, ch in ipairs(W.Characters()) do
      if (ch.rec.level or 0) >= 60 and not W.LockFor(ch.rec, r.name) then free[#free + 1] = ch.name end
    end
    out[#out + 1] = string.format("%s (%d): %s", r.name, r.size, #free > 0 and table.concat(free, ", ") or GREY .. "nobody|r")
  end
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Events|r (realm time)"
  for _, ev in ipairs(W.EVENTS) do out[#out + 1] = W.EventLine(ev) .. GREY .. "  " .. ev.where .. "|r" end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. W.CHECK .. "|r"
  return table.concat(out, "\n")
end

local function choresText()
  local out = { TAN .. "Chores|r", "" }
  for _, c in ipairs(W.Chores()) do
    local hidden = W.db.hiddenChores[c.key]
    out[#out + 1] = string.format("%s%s|r %s(%s%s)|r", hidden and GREY or WHITE, c.name, GREY, W.PeriodName(c), c.learnedFrom and ", learned" or "")
    if c.npc then
      out[#out + 1] = GREY .. string.format("   %s%s. Level %d. %s", c.npc, c.where and (", " .. c.where) or "", c.level or 1, c.reward or "") .. "|r"
    end
    if c.note then out[#out + 1] = GREY .. "   " .. c.note .. "|r" end
    local open, inLog, done = W.Open(c)
    out[#out + 1] = string.format("   done on %d, open on %d%s", done, #open, #inLog > 0 and (", in the log on " .. #inLog) or "")
  end
  out[#out + 1] = ""
  out[#out + 1] = WHITE .. "Craftsman's Writs|r " .. GREY .. "(one-time, counted)|r"
  out[#out + 1] = GREY .. "   " .. W.WRIT.note .. "|r"
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Any quest the game marks daily or weekly is added after you turn it in once. " .. Weekwise.CMD .. " remove <chore> drops a learned one or hides a built-in one; " .. Weekwise.CMD .. " skip <chore> skips it on one character.|r"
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
  r:SetScript("OnClick", function(self) if self.charKey then ui.selected = self.charKey; ui.tab = "Board"; W.Refresh() end end)
  ui.rows[i] = r
  return r
end

function W.Refresh()
  if not ui or not ui:IsShown() then return end
  local chars = W.Characters()
  if not ui.selected or not W.db.chars[ui.selected] or W.db.hiddenChars[ui.selected] then ui.selected = W.key end
  local y = 0
  for i, ch in ipairs(chars) do
    local r = getRow(i)
    r.charKey = ch.key
    r:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    local done, total = W.CountFor(ch.rec)
    local color = done >= total and GREEN or GOLD
    r.text:SetText((ch.key == ui.selected and GOLD or WHITE) .. ch.name .. "|r " .. GREY .. (ch.rec.level or "?") .. "|r  " .. color .. done .. "/" .. total .. "|r")
    r:Show()
  end
  for j = #chars + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))
  local wAt = W.ResetAt("weekly")
  ui.header:SetText("Weekly reset in " .. (wAt and W.Duration(wAt - stamp()) or "?"))
  local text
  if ui.tab == "This week" then text = weekText()
  elseif ui.tab == "Chores" then text = choresText()
  else text = charText(ui.selected) end
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
end

function W.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "WeekwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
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
  tinsert(UISpecialFrames, "WeekwiseFrame")
  ui.rows, ui.tabs, ui.tab = {}, {}, "Board"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Weekwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 120, -16)

  local scroll = CreateFrame("ScrollFrame", "WeekwiseListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(192, 330)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(192, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "WeekwiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 230, -40); dscroll:SetSize(316, 330)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(316, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(310); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  local x = 12
  for _, name in ipairs(TABS) do
    local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
    b:SetSize(90, 22); b:SetText(name)
    b:SetScript("OnClick", function() ui.tab = name; W.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 12); x = x + 94
    ui.tabs[name] = b
  end
  ui:SetScript("OnShow", W.Refresh)
end

function W.Show() if not ui then W.BuildUI() end; ui:Show(); W.Refresh() end
function W.Toggle() if not ui then W.BuildUI() end; if ui:IsShown() then ui:Hide() else W.Show() end end
W.OnChange(function() W.Refresh() end)
