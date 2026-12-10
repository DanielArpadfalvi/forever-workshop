-- Feastwise board: characters x steps, a "still open" filter, and the selected character's details below.
-- Opens only out of combat, closes on Esc and the X, is draggable and remembers where it was put.
local F = Feastwise
local ui
local ROW_H, NAME_W, COL_W, MAX_COLS = 14, 112, 46, 12
local GREEN, GREY, GOLD, WHITE, ORANGE, TAN = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffff9933", "|cffc8a060"
local CELL = { done = GREEN .. "done|r", log = GOLD .. "log|r", open = ORANGE .. "open|r", low = GREY .. "low|r", unknown = GREY .. "?|r" }
local WORD = { done = GREEN .. "done|r", log = GOLD .. "in the log|r", open = ORANGE .. "open|r", low = GREY .. "level too low|r", unknown = GREY .. "unknown|r" }
F.CELL = CELL
-- Another character's level is the one saved at its last login: it may have levelled since.
local LOW_OLD = GREY .. "low*|r"
function F.CellText(st, current)
  if st == "low" and not current then return LOW_OLD end
  return CELL[st] or ""
end

local function stamp() return time and time() or 0 end
local function ago(t)
  local s = math.max(0, stamp() - (t or 0))
  if s < 3600 then return "less than an hour ago" end
  if s < 86400 then return F.Plural(math.floor(s / 3600), "hour") .. " ago" end
  return F.Plural(math.floor(s / 86400), "day") .. " ago"
end

-- Rows of the board for the current holiday (pure: also used by the tests).
function F.BoardRows(h, w, onlyOpen)
  local season = w and F.db.seasons[F.SeasonKey(h, w.season)]
  local steps = F.Steps(h, "quest")
  local presents = F.Steps(h, "present")
  local rows = {}
  local chars = F.Characters()
  -- Same name on two realms: show the realm too.
  local count = {}
  for _, ch in ipairs(chars) do local n = (ch.name or ""):lower(); count[n] = (count[n] or 0) + 1 end
  for _, ch in ipairs(chars) do
    local sc = season and season.chars[ch.key] or {}
    local cells, open = {}, 0
    for i, s in ipairs(steps) do
      local st = F.State(h, s, ch.key, sc, w)
      cells[i] = st
      if st == "open" or st == "log" then open = open + 1 end
    end
    local got = 0
    for _, p in ipairs(presents) do if F.State(h, p, ch.key, sc, w) == "done" then got = got + 1 end end
    if not onlyOpen or open > 0 then
      local name = ch.name
      if count[(ch.name or ""):lower()] > 1 then name = ch.name .. "-" .. (ch.rec.realm or ch.key:match("%-(.+)$") or "?") end
      rows[#rows + 1] = { key = ch.key, name = name, level = ch.rec.level, cells = cells, open = open, gifts = got,
        current = ch.key == F.key, seen = ch.rec.seen }
    end
  end
  return rows, steps
end

function F.DetailLines(h, w, ck)
  local season = w and F.db.seasons[F.SeasonKey(h, w.season)]
  local sc = season and season.chars[ck] or {}
  local c = F.db.chars[ck] or {}
  local out = { TAN .. ck .. "|r  " .. GREY .. "level " .. (c.level or "?") .. "|r" }
  for _, s in ipairs(F.Steps(h, "quest")) do
    local st, extra = F.State(h, s, ck, sc, w)
    local tail = ""
    if st == "low" then
      tail = GREY .. string.format(" (guide: level %d%s)", s.level or 0, ck ~= F.key and "; as of last login" or "") .. "|r"
    elseif st == "log" and type(extra) == "table" then
      tail = string.format(" %d/%d%s", extra.have, extra.need, extra.complete and ", ready to hand in" or "")
    elseif st == "unknown" and extra then tail = GREY .. " (" .. extra .. ")|r" end
    out[#out + 1] = s.name .. ": " .. WORD[st] .. tail
    if st == "log" and type(extra) == "table" then
      for _, m in ipairs(extra.missing) do out[#out + 1] = GREY .. "   - " .. m .. "|r" end
    end
    if (st == "open" or st == "log") and s.giver then out[#out + 1] = GREY .. "   " .. s.giver .. (s.note and (". " .. s.note) or "") .. "|r" end
  end
  local got = {}
  for _, p in ipairs(F.Steps(h, "present")) do
    if F.State(h, p, ck, sc, w) == "done" then got[#got + 1] = p.name end
  end
  out[#out + 1] = "Presents: " .. (#got > 0 and table.concat(got, ", ") or (GREY .. "none seen yet|r"))
  if h.presentsNote then out[#out + 1] = GREY .. h.presentsNote .. "|r" end
  if ck == F.key then
    for _, l in ipairs(F.PresentLines(h)) do out[#out + 1] = l end
    local shop = F.Shopping(h, w)
    if #shop > 0 then
      out[#out + 1] = ""
      out[#out + 1] = GOLD .. "Still needed|r"
      for _, l in ipairs(shop) do out[#out + 1] = l end
    end
  else
    out[#out + 1] = GREY .. "As of this character's last login, " .. ago(sc.scanned or c.seen) .. ".|r"
  end
  return out
end

-- The row tooltip: who it is, and how old an alt's level is.
function F.RowTooltipLines(row)
  local out = { row.key, "Level " .. (row.level or "?") }
  if not row.current then
    out[2] = out[2] .. ", as of the last login (" .. ago(row.seen) .. ")"
    out[#out + 1] = "low* = level too low as of that login; it may have levelled since."
  end
  out[#out + 1] = "Click for details."
  return out
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(NAME_W + COL_W * MAX_COLS, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.name:SetPoint("LEFT", 2, 0); r.name:SetWidth(NAME_W - 4); r.name:SetJustifyH("LEFT")
  if r.name.SetWordWrap then r.name:SetWordWrap(false) end   -- a long Name-Realm is cut, not wrapped over the next row
  r.cells = {}
  for c = 1, MAX_COLS do
    local fs = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", NAME_W + (c - 1) * COL_W, 0); fs:SetWidth(COL_W); fs:SetJustifyH("CENTER")
    r.cells[c] = fs
  end
  r:SetScript("OnClick", function(self) if self.charKey then ui.selected = self.charKey; F.Refresh() end end)
  r:SetScript("OnEnter", function(self)
    if not self.row or not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    for i, l in ipairs(F.RowTooltipLines(self.row)) do
      if i == 1 then GameTooltip:SetText(l) else GameTooltip:AddLine(l, 0.8, 0.8, 0.8, true) end
    end
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  ui.rows[i] = r
  return r
end

function F.Refresh()
  if not ui or not ui:IsShown() then return end   -- no redraws while closed
  local h, w = F.Current()
  if not h then ui.header:SetText("Realm date unknown."); return end
  ui.title:SetText("Feastwise: " .. h.name)
  ui.header:SetText(table.concat(F.WindowLines(h, w), "\n"))
  local rows, steps = F.BoardRows(h, w, F.db.opts.onlyOpen)
  for c = 1, MAX_COLS do
    local s = steps[c]
    ui.heads[c]:SetText(s and s.short or (c == #steps + 1 and "Gifts" or ""))
  end
  local y = 0
  local found = false
  for i, row in ipairs(rows) do
    local r = getRow(i)
    r.charKey, r.row = row.key, row
    r:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    if row.key == ui.selected then found = true end
    r.name:SetText((row.key == ui.selected and GOLD or WHITE) .. row.name .. "|r " .. GREY .. (row.level or "?") .. "|r")
    for c = 1, MAX_COLS do
      if row.cells[c] then r.cells[c]:SetText(F.CellText(row.cells[c], row.current))
      elseif c == #steps + 1 then r.cells[c]:SetText(row.gifts > 0 and (GREEN .. row.gifts .. "|r") or CELL.unknown)
      else r.cells[c]:SetText("") end
    end
    r:Show()
  end
  for j = #rows + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))
  if #rows == 0 then
    ui.empty:SetText(F.db.opts.onlyOpen and "No character has an open step (as far as the game has shown)."
      or ("Every character is hidden. " .. F.CMD .. " hide <name> shows one again."))
  else ui.empty:SetText("") end
  if not found then ui.selected = (rows[1] and rows[1].key) or F.key end
  ui.detail:SetText(table.concat(F.DetailLines(h, w, ui.selected), "\n"))
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  ui.filter:SetText(F.db.opts.onlyOpen and "Showing: still open" or "Showing: all")
end

local function savePosition()
  local point, _, _, x, y = ui:GetPoint()
  if type(point) == "string" and type(x) == "number" and type(y) == "number" then
    F.db.window = { point = point, x = math.floor(x + 0.5), y = math.floor(y + 0.5) }
  end
end

function F.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "FeastwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  F.ui = ui
  ui:SetSize(NAME_W + COL_W * 11 + 40, 470)
  local p = F.db.window
  if p then ui:SetPoint(p.point, UIParent, p.point, p.x, p.y) else ui:SetPoint("CENTER", 0, 40) end
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetClampedToScreen(true)
  ui:SetScript("OnDragStart", function(self) self:StartMoving() end)
  ui:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition() end)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "FeastwiseFrame")   -- Esc closes it
  ui.rows, ui.heads = {}, {}

  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  ui.title:SetPoint("TOPLEFT", 12, -10); ui.title:SetText("Feastwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 12, -32); ui.header:SetWidth(NAME_W + COL_W * 11); ui.header:SetJustifyH("LEFT")

  for c = 1, MAX_COLS do
    local fs = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    fs:SetPoint("TOPLEFT", 12 + NAME_W + (c - 1) * COL_W, -92); fs:SetWidth(COL_W); fs:SetJustifyH("CENTER")
    ui.heads[c] = fs
  end
  local scroll = CreateFrame("ScrollFrame", "FeastwiseListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -108); scroll:SetSize(NAME_W + COL_W * 11, 150)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(NAME_W + COL_W * 11, 1)
  scroll:SetScrollChild(ui.list)
  ui.empty = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.empty:SetPoint("TOPLEFT", 14, -112)

  local dscroll = CreateFrame("ScrollFrame", "FeastwiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 12, -268); dscroll:SetSize(NAME_W + COL_W * 11 - 10, 160)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(NAME_W + COL_W * 11 - 10, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(NAME_W + COL_W * 11 - 20)
  ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  ui.filter = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
  ui.filter:SetSize(150, 22); ui.filter:SetPoint("BOTTOMLEFT", 12, 10)
  ui.filter:SetScript("OnClick", function() F.db.opts.onlyOpen = not F.db.opts.onlyOpen; F.Refresh() end)
  local legend = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  legend:SetPoint("BOTTOMLEFT", 172, 16)
  legend:SetText("low = level too low (low*: as of the alt's last login), ? = not shown yet")

  ui:SetScript("OnShow", function() F.Refresh() end)
  ui:SetScript("OnHide", function()
    -- Alt+Z hides the whole interface and fires OnHide too: that is not closing the board.
    if UIParent and UIParent.IsShown and UIParent:IsShown() == false then return end
    if not ui.combatHide then ui.reopenAfterCombat = nil end
  end)
end

-- Nothing opens in combat; a board open when combat starts comes back after it.
function F.Show()
  if F.InCombat() then F.say("the board opens after combat."); return false end
  if not ui then F.BuildUI() end
  ui:Show()
  return true
end
function F.Toggle()
  if ui and ui:IsShown() then ui:Hide(); return end
  F.Show()
end
function F.OnCombat(entering)
  if not ui then return end
  if entering then
    if ui:IsShown() then
      ui.combatHide = true; ui:Hide(); ui.combatHide = nil
      ui.reopenAfterCombat = true
    end
  elseif ui.reopenAfterCombat then
    ui.reopenAfterCombat = nil
    if not F.Paused() then ui:Show() end
  end
end
F.OnChange(function() F.Refresh() end)
