-- Muster window: raid picker, live counts, roster with waitlist, LFM line and raid tools.
local M = Muster
local ui
local ROW_H = 16

local ROLE_TAG = { tank = "|cff6fa8dcTANK|r", heal = "|cff8fce00HEAL|r", dps = "|cffe06666DPS|r" }
local STATUS_TEXT = {
  joined = "", invited = "|cffe0b050invited|r", offered = "|cffe0b050offered|r",
  waitlist = "|cff999999waitlist|r", asked = "|cff999999asked role|r",
}
local STATUS_ORDER = { joined = 1, invited = 2, offered = 3, waitlist = 4, asked = 5 }
local ROLE_ORDER = { tank = 1, heal = 2, dps = 3 }

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

local function visibleRows()
  local s = M.Session()
  local list = {}
  if not s then return list end
  for _, name in ipairs(s.order) do
    local m = s.members[name]
    if STATUS_ORDER[m.status] then list[#list + 1] = m end
  end
  table.sort(list, function(a, b)
    local sa, sb = STATUS_ORDER[a.status], STATUS_ORDER[b.status]
    if sa ~= sb then return sa < sb end
    local ra, rb = ROLE_ORDER[a.role] or 4, ROLE_ORDER[b.role] or 4
    if ra ~= rb then return ra < rb end
    if a.status == "waitlist" or a.status == "offered" then return a.ts < b.ts end
    return a.name < b.name
  end)
  return list
end

local function rowTooltip(row)
  local m = row.member
  if not m then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:AddLine(m.name)
  if m.level then GameTooltip:AddLine(("Level %d %s"):format(m.level, m.class and m.class:lower() or ""), 1, 1, 1) end
  local seen = M.db.seen[m.name]
  if seen then GameTooltip:AddLine(("Raided with you %d time%s (last as %s)."):format(seen.n, seen.n == 1 and "" or "s", seen.role or "?"), 0.6, 0.9, 0.6) end
  if M.db.blocked[m.name] then GameTooltip:AddLine("Blocked: " .. M.db.blocked[m.name], 1, 0.4, 0.4) end
  if M.Raid().amulet then
    local a = m.amulet == true and "yes" or (m.amulet == false and "|cffff6060no|r" or "unknown")
    GameTooltip:AddLine("Drakefire Amulet: " .. a .. (m.amuletSource and (" (" .. m.amuletSource .. ")") or ""), 1, 1, 1)
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine("Click: change role", 0.7, 0.7, 0.7)
  if m.status == "invited" or m.status == "offered" or m.status == "waitlist" then GameTooltip:AddLine("Ctrl-click: invite now", 0.7, 0.7, 0.7) end
  GameTooltip:AddLine("Right-click: remove   Shift-right-click: block", 0.7, 0.7, 0.7)
  GameTooltip:Show()
end

local function rowClick(row, mouse)
  local m = row.member
  if not m then return end
  if mouse == "RightButton" then
    if IsShiftKeyDown() then M.Block(m.name, "blocked from the Muster window"); M.say(m.name .. " blocked.")
    else M.Remove(m.name) end
  elseif IsControlKeyDown() then
    M.InviteNow(m)
  else
    M.CycleRole(m.name)
  end
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(330, ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.role = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.role:SetPoint("LEFT", 2, 0); r.role:SetWidth(36); r.role:SetJustifyH("LEFT")
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.name:SetPoint("LEFT", 40, 0); r.name:SetWidth(170); r.name:SetJustifyH("LEFT")
  r.info = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.info:SetPoint("RIGHT", -2, 0); r.info:SetWidth(120); r.info:SetJustifyH("RIGHT")
  r:SetScript("OnClick", rowClick)
  r:SetScript("OnEnter", rowTooltip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ui.rows[i] = r
  return r
end

function M.Refresh()
  if not ui or not ui:IsShown() then return end
  local s = M.Session()
  local r = M.Raid()
  for key, b in pairs(ui.raidButtons) do
    if (s and s.raid or M.db.raid) == key then b:LockHighlight() else b:UnlockHighlight() end
  end
  if not s then
    ui.status:SetText("Pick a raid and press Start.")
    ui.counts:SetText("")
    ui.toggle:SetText("Start")
  else
    ui.toggle:SetText(s.recruiting and "Pause" or "Resume")
    ui.status:SetText(("%s · %s"):format(r.name, s.recruiting and "|cff8fce00recruiting|r" or "|cff999999paused|r"))
    local need, c = M.Needs()
    local parts = {}
    for _, role in ipairs(M.ROLES) do
      local color = c[role] >= r.comp[role] and "|cff8fce00" or "|cffffffff"
      local wait = c.waiting[role] > 0 and (" |cff999999+" .. c.waiting[role] .. "|r") or ""
      parts[#parts + 1] = ("%s %s%d/%d|r%s"):format(ROLE_TAG[role], color, c[role], r.comp[role], wait)
    end
    if c.unknown > 0 then parts[#parts + 1] = ("? %d"):format(c.unknown) end
    ui.counts:SetText(table.concat(parts, "   ") .. ("   |cffe0b050%d/%d|r"):format(c.total, r.size))
  end

  local rows = visibleRows()
  for i, m in ipairs(rows) do
    local row = getRow(i)
    row.member = m
    row.role:SetText(ROLE_TAG[m.role] or "|cff999999?|r")
    local seen = M.db.seen[m.name] and (" |cff8fce00(" .. M.db.seen[m.name].n .. "x)|r") or ""
    local off = (m.status == "joined" and m.online == false) and " |cff999999offline|r" or ""
    row.name:SetText(classColor(m.class) .. m.name .. "|r" .. seen .. off)
    local info = STATUS_TEXT[m.status] or ""
    if m.status == "invited" and m.manual then info = "|cffff9900needs invite|r" end
    if m.status == "joined" and r.amulet then
      info = m.amulet == true and "|cff8fce00amulet|r" or (m.amulet == false and "|cffff6060no amulet|r" or "|cff999999amulet ?|r")
    end
    if m.status == "joined" and m.group and M.Raid().size > 5 then info = info .. ("  |cff999999g%d|r"):format(m.group) end
    row.info:SetText(info)
    row:Show()
  end
  for i = #rows + 1, #ui.rows do ui.rows[i]:Hide(); ui.rows[i].member = nil end
  ui.list:SetHeight(math.max(1, #rows * ROW_H))
  ui.empty:SetShown(#rows == 0)

  if not ui.ad:HasFocus() then ui.ad:SetText(s and M.AdText() or "") ; ui.ad:SetCursorPosition(0) end
  local posted = s and s.posted and math.floor(GetTime() - s.posted)
  ui.postInfo:SetText(posted and ("posted %s ago"):format(posted < 60 and (posted .. "s") or (math.floor(posted / 60) .. "m")) or ("to " .. tostring(M.db.channel)))
  ui.amuletBtn:SetShown(r.amulet == true)
  ui.askBtn:SetShown(r.amulet == true)
end

function M.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "MusterFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(370, 520)
  ui:SetPoint("CENTER", 260, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "MusterFrame")
  ui.rows = {}

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Muster")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

  ui.raidButtons = {}
  local x = 12
  for _, key in ipairs(M.RAID_ORDER) do
    local r = M.RAIDS[key]
    local label = key == "custom" and "Custom" or (r.short .. " " .. r.size)
    local b = button(ui, label, key == "custom" and 64 or 92, function()
      local s = M.Session()
      if s then s.raid = key; M.db.raid = key; M.OfferFreeSpots(); M.Changed() else M.db.raid = key; M.Changed() end
    end)
    b:SetPoint("TOPLEFT", x, -34); x = x + (key == "custom" and 66 or 94)
    ui.raidButtons[key] = b
  end

  ui.toggle = button(ui, "Start", 80, function()
    local s = M.Session()
    if not s then M.NewSession(M.db.raid)
    elseif s.recruiting then M.Stop()
    else s.recruiting = true; M.OfferFreeSpots(); M.Changed() end
  end)
  ui.toggle:SetPoint("TOPLEFT", 12, -60)
  local finish = button(ui, "Finish", 70, function()
    local n = M.Finish()
    if n then M.say(("raid saved (%d players remembered)."):format(n)) end
  end)
  finish:SetPoint("LEFT", ui.toggle, "RIGHT", 4, 0)
  ui.status = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.status:SetPoint("LEFT", finish, "RIGHT", 8, 0); ui.status:SetWidth(190); ui.status:SetJustifyH("LEFT")

  ui.counts = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  ui.counts:SetPoint("TOPLEFT", 14, -90); ui.counts:SetWidth(340); ui.counts:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "MusterScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -110); scroll:SetSize(320, 250)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(330, 1)
  scroll:SetScrollChild(ui.list)
  ui.empty = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 4, -6); ui.empty:SetWidth(310); ui.empty:SetJustifyH("LEFT")
  ui.empty:SetText("Nobody yet. Players who whisper you 'inv' and a role (tank, heal, dps) show up here; people already in your group are listed automatically.")

  local adLabel = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  adLabel:SetPoint("TOPLEFT", 14, -368); adLabel:SetText("LFM line (updates as people join)")
  ui.ad = CreateFrame("EditBox", nil, ui, "InputBoxTemplate")
  ui.ad:SetPoint("TOPLEFT", 18, -384); ui.ad:SetSize(336, 20); ui.ad:SetAutoFocus(false)
  ui.ad:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
  ui.ad:SetScript("OnEditFocusGained", function(e) e:HighlightText() end)
  ui.ad:SetScript("OnEditFocusLost", function() M.Changed() end)
  local post = button(ui, "Post LFM", 90, function() M.PostAd() end)
  post:SetPoint("TOPLEFT", 12, -410)
  ui.postInfo = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.postInfo:SetPoint("LEFT", post, "RIGHT", 8, 0)

  local comp = button(ui, "Announce comp", 112, function() M.AnnounceComp() end)
  comp:SetPoint("TOPLEFT", 12, -440)
  local arrange = button(ui, "Arrange groups", 112, function() M.Arrange(true) end)
  arrange:SetPoint("LEFT", comp, "RIGHT", 4, 0)
  local inviteHeld = button(ui, "Invite held", 112, function()
    local s = M.Session(); if not s then return end
    for _, name in ipairs(s.order) do
      local m = s.members[name]
      if m.status == "invited" and m.manual then M.InviteNow(m) end
    end
  end)
  inviteHeld:SetPoint("LEFT", arrange, "RIGHT", 4, 0)
  ui.amuletBtn = button(ui, "Check amulets", 112, function() M.CheckAmulets() end)
  ui.amuletBtn:SetPoint("TOPLEFT", 12, -466)
  ui.askBtn = button(ui, "Ask the unknowns", 130, function()
    local n = M.WhisperAmuletUnknowns(); M.say(("asked %d player%s about the amulet."):format(n, n == 1 and "" or "s"))
  end)
  ui.askBtn:SetPoint("LEFT", ui.amuletBtn, "RIGHT", 4, 0)

  local foot = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  foot:SetPoint("BOTTOMLEFT", 14, 10); foot:SetWidth(340); foot:SetJustifyH("LEFT")
  foot:SetText("Hover a name for options. /muster help for settings.")

  ui:SetScript("OnShow", M.Refresh)
  -- the "posted Xs ago" text ticks while the window is open
  local acc = 0
  ui:SetScript("OnUpdate", function(_, dt) acc = acc + dt; if acc > 5 then acc = 0; if not ui.ad:HasFocus() then M.Refresh() end end end)
end

function M.Show() if not ui then M.BuildUI() end; ui:Show(); M.Refresh() end
function M.Toggle() if not ui then M.BuildUI() end; if ui:IsShown() then ui:Hide() else M.Show() end end
function M.Hide() if ui then ui:Hide() end end
