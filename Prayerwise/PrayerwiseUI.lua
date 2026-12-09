-- Prayerwise window: coverage per buff, your groups, candles, and one row per thing to do.
-- Rows are standard targeting buttons (click = target that player; on a group row, a member of that group to cast
-- the Prayer on). Nothing is cast. The window never opens in combat and closes when a fight starts; Esc closes it.
local P = Prayerwise
local ui
local ROW_H, MAX_ROWS, WIDTH = 16, 14, 320

local STATE_COLOR = { missing = "|cffff6040", weak = "|cffffa040", soon = "|cffffd060", unknown = "|cff999999" }

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 20); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

-- Text of one row (also used by the tests).
function P.RowText(row)
  if row.kind == "group" then
    local who = row.name and (" |cff999999(target " .. row.name .. ")|r") or ""
    return string.format("|cffd8c8ffg%d|r  %s|cffffd060%d need it|r%s", row.group, row.fam.prayer .. "  ", row.count, who)
  end
  local ps = {}
  for _, p in ipairs(row.problems) do ps[#ps + 1] = (STATE_COLOR[p.state] or "") .. P.ProblemText(p) .. "|r" end
  local far = row.far and " |cff999999(far)|r" or ""
  return string.format("|cffd8c8ffg%d|r  %s%s|r%s  %s", row.group, classColor(row.class), row.name, far, table.concat(ps, ", "))
end

local function rowTooltip(r)
  local row = r.row
  if not row then return end
  GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
  if row.kind == "group" then
    GameTooltip:AddLine(string.format("Group %d: %s", row.group, row.fam.prayer))
    GameTooltip:AddLine(string.format("%d members miss it, have a weaker rank or lose it soon.", row.count), 1, 1, 1, true)
    GameTooltip:AddLine("Click to target " .. (row.name or "a member") .. ", then cast the Prayer yourself.", 0.7, 0.7, 0.7, true)
  else
    GameTooltip:AddLine(row.name)
    for _, p in ipairs(row.problems) do GameTooltip:AddLine(p.fam.label .. ": " .. P.ProblemText(p):gsub("^%S+ ", ""), 1, 1, 1) end
    GameTooltip:AddLine("Click to target.", 0.7, 0.7, 0.7)
  end
  GameTooltip:Show()
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  -- a standard targeting button: the game does the targeting, so it also works the way the game allows
  r = CreateFrame("Button", "PrayerwiseRow" .. i, ui, "SecureActionButtonTemplate")
  r:SetSize(WIDTH - 24, ROW_H)
  r:SetPoint("TOPLEFT", 12, -100 - (i - 1) * ROW_H)
  r:RegisterForClicks("AnyUp", "AnyDown")
  r:SetAttribute("type", "target")
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(WIDTH - 28); r.text:SetJustifyH("LEFT")
  r:SetScript("OnEnter", rowTooltip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ui.rows[i] = r
  return r
end

-- Builds what the window shows; returns it so tests can look without frames.
function P.View()
  local scan = P.Scan()
  local assign = P.Assignments(scan)
  P.RememberRound(assign, scan.fams)
  local v = { scan = scan, assign = assign, rows = P.Todo(scan, assign, P.db.scope) }
  local cov, mine = {}, {}
  for _, fam in ipairs(scan.fams) do
    local c = scan.cover[fam.key]
    local color = c.have >= c.need and "|cff80ff80" or "|cffffd060"
    cov[#cov + 1] = string.format("%s %s%d/%d|r", fam.short, color, c.have, c.need)
    mine[#mine + 1] = fam.short .. " g" .. P.GroupText(P.MyGroups(assign, fam.key))
  end
  v.coverage = #cov > 0 and table.concat(cov, "   ") or "Nothing to track (/prayer fort on)."
  v.mine = "Yours: " .. (#mine > 0 and table.concat(mine, " · ") or "-")
  local others = {}
  for name, peer in pairs(P.peers) do others[#others + 1] = string.format("%s (%d Sacred)", name, peer.sacred or 0) end
  table.sort(others)
  local without = {}
  for _, name in ipairs(scan.priests) do if not P.peers[name] then without[#without + 1] = name end end
  v.priests = (#others > 0 and ("With Prayerwise: " .. table.concat(others, ", ")) or "No other priest with Prayerwise.")
    .. (#without > 0 and ("  |cff999999Without: " .. table.concat(without, ", ") .. "|r") or "")
  v.candles = P.CandleText(P.CandleNeed(assign, scan.fams))
  local unknown = 0
  for _, m in ipairs(scan.members) do for _, s in pairs(m.state) do if s.state == "unknown" then unknown = unknown + 1; break end end end
  v.unknown = unknown
  if #v.rows == 0 then
    v.empty = P.db.scope == "mine" and "|cff80ff80Your groups are covered.|r" or "|cff80ff80Everyone is covered.|r"
  end
  return v
end

function P.Refresh()
  if not ui or not ui:IsShown() then return end
  if P.InCombat() then return end
  if P.IsPaused() or not P.IsPriest() then ui:Hide(); return end
  local v = P.View()
  ui.coverage:SetText(v.coverage)
  ui.mine:SetText(v.mine)
  ui.priests:SetText(v.priests)
  ui.candles:SetText(v.candles ~= "" and v.candles or "|cff999999No group Prayer known: no candles needed.|r")
  local shown = math.min(#v.rows, MAX_ROWS)
  for i = 1, shown do
    local r = getRow(i)
    r.row = v.rows[i]
    r:SetAttribute("unit", v.rows[i].unit)
    r.text:SetText(P.RowText(v.rows[i]))
    r:Show()
  end
  for i = shown + 1, #ui.rows do ui.rows[i].row = nil; ui.rows[i]:Hide() end
  local foot = v.empty or ""
  if #v.rows > MAX_ROWS then foot = string.format("and %d more (/prayer status)", #v.rows - MAX_ROWS) end
  if v.unknown > 0 then foot = foot .. string.format("  |cff999999%d with hidden buffs|r", v.unknown) end
  ui.foot:SetText(foot)
  ui.foot:ClearAllPoints(); ui.foot:SetPoint("TOPLEFT", 14, -104 - shown * ROW_H)
  ui.scopeBtn:SetText(P.db.scope == "mine" and "Show all" or "Show mine")
  ui:SetHeight(150 + shown * ROW_H)
  ui.view = v
end

function P.BuildUI()
  if ui or not CreateFrame or not UIParent then return end
  ui = CreateFrame("Frame", "PrayerwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  P.ui = ui
  ui:SetSize(WIDTH, 170)
  ui:SetPoint("CENTER", 300, 60)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", function(self) self:StartMoving() end)
  ui:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "PrayerwiseFrame")
  ui.rows = {}
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Prayerwise")
  ui.close = CreateFrame("Button", "PrayerwiseFrameClose", ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", 0, 0)
  ui.close:SetScript("OnClick", function() ui:Hide() end)
  local function line(y, font)
    local fs = ui:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", 14, y); fs:SetWidth(WIDTH - 28); fs:SetJustifyH("LEFT")
    return fs
  end
  ui.coverage = line(-32, "GameFontHighlight")
  ui.mine = line(-50)
  ui.candles = line(-64)
  ui.priests = line(-78)
  ui.foot = line(-104, "GameFontDisableSmall")
  ui.scopeBtn = button(ui, "Show all", 90, function()
    P.db.scope = P.db.scope == "mine" and "all" or "mine"; P.Refresh()
  end)
  ui.scopeBtn:SetPoint("BOTTOMLEFT", 10, 10)
  local tell = button(ui, "Tell split", 90, function() if P.Tell() == 0 then P.say("nothing to tell.") end end)
  tell:SetPoint("LEFT", ui.scopeBtn, "RIGHT", 4, 0)
  local refresh = button(ui, "Refresh", 80, function() P.SendHello(); P.Refresh() end)
  refresh:SetPoint("LEFT", tell, "RIGHT", 4, 0)
  ui:SetScript("OnShow", function() P.Refresh() end)
end

function P.Show()
  if P.InCombat() or P.IsPaused() then return false end
  if not ui then P.BuildUI() end
  if not ui then return false end
  ui:Show(); P.Refresh()
  return true
end
function P.Hide() if ui and ui:IsShown() and not P.InCombat() then ui:Hide() end end
function P.IsShown() return ui ~= nil and ui:IsShown() end
function P.Toggle() if P.IsShown() then P.Hide() else P.Show() end end
