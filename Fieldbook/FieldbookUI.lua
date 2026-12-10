-- Fieldbook window: History (one line per match), a match's full scoreboard, and Stats per map.
local F = Fieldbook
local UI = {}
F.UI = UI

local ROWS, BOARD_ROWS = 16, 18
local W, H = 900, 500
local view = "history"         -- history | detail | stats
local offset, boardOffset = 0, 0
local filter = { scope = "char", result = nil, map = nil }
local sortKey, sortDesc = "hk", true
local current                  -- the match shown in detail
local main

local function hex(r, g, b) local f = math.floor; return string.format("|cff%02x%02x%02x", f(r * 255 + 0.5), f(g * 255 + 0.5), f(b * 255 + 0.5)) end
local function classColor(token)
  local c = token and RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
  if c and c.r then return hex(c.r, c.g, c.b) end
  return "|cffe0e0e0"
end
local FACTION = { [0] = "|cffff4040H|r", [1] = "|cff4080ffA|r" }

local function when(t)
  local ok, s = pcall(date, "%m-%d %H:%M", t or 0)
  return ok and s or "?"
end

function UI.Filter()
  local f = { result = filter.result, map = filter.map }
  if filter.scope == "char" then f.char = F.CharKey() end
  return f
end

-- Small helpers ---------------------------------------------------------------------------------
local function text(parent, size, justify)
  local fs = parent:CreateFontString(nil, "OVERLAY", size == "small" and "GameFontHighlightSmall" or "GameFontHighlight")
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  return fs
end

local function button(parent, label, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22)
  b:SetText(label)
  b:SetScript("OnClick", onClick)
  return b
end

-- A row of cells at fixed x offsets: cols = { {w, justify}, ... }
local function cells(row, cols, size)
  local list, x = {}, 6
  for i, c in ipairs(cols) do
    local fs = text(row, size, c[2])
    fs:SetPoint("LEFT", row, "LEFT", x, 0)
    fs:SetWidth(c[1] - 6)
    list[i] = fs
    x = x + c[1]
  end
  return list
end

local function setCells(list, values)
  for i, fs in ipairs(list) do fs:SetText(values[i] or "") end
end

-- History ---------------------------------------------------------------------------------------
local HIST_COLS = { { 82 }, { 44 }, { 34, "CENTER" }, { 52, "RIGHT" }, { 62, "RIGHT" }, { 36, "RIGHT" }, { 40, "RIGHT" },
  { 34, "RIGHT" }, { 62, "RIGHT" }, { 62, "RIGHT" }, { 330 } }
local HIST_HEAD = { "Date", "Map", "Result", "Time", "Honor", "KB", "HK", "D", "Damage", "Healing", "Map stats" }

function UI.HistoryValues(m)
  local me = F.Me(m)
  local extra = {}
  if me then
    for i, name in ipairs(F.Cols(m)) do
      local v = me.s and me.s[i]
      if v and v ~= 0 then extra[#extra + 1] = name .. " " .. F.Num(v) end
    end
  end
  local mapStats = #extra > 0 and table.concat(extra, ", ") or (m.result == "left" and "|cff9aa0b4left before the end|r" or "")
  if filter.scope == "all" and m.char then mapStats = "|cff9aa0b4" .. (m.char:gsub("%-.*$", "")) .. "|r  " .. mapStats end
  return { when(m.t), F.Short(m.map), F.ResultTag(m.result), F.Clock(m.dur), m.honor and F.Num(m.honor) or "?",
    me and F.Num(me.kb) or "", me and F.Num(me.hk) or "", me and F.Num(me.d) or "",
    me and F.Num(me.dmg) or "", me and F.Num(me.heal) or "", mapStats }
end

-- Scoreboard ------------------------------------------------------------------------------------
function UI.BoardColumns(m)
  local cols = { { key = "n", label = "Name", w = 150 }, { key = "f", label = "", w = 22 } }
  for _, b in ipairs(F.BASE) do cols[#cols + 1] = { key = b.key, label = b.short, w = (b.key == "dmg" or b.key == "heal") and 66 or 52 } end
  for i, name in ipairs(F.Cols(m)) do
    if i <= 6 then cols[#cols + 1] = { stat = i, label = name, w = 78 } end
  end
  return cols
end

-- Rows sorted by the chosen column; ties keep the game's order.
function UI.SortedRows(m)
  local rows = {}
  if not (m and m.board) then return rows end
  for i, r in ipairs(m.board.rows) do rows[#rows + 1] = { r = r, i = i } end
  local function val(e)
    local r = e.r
    if sortKey == "n" then return r.n or "" end
    if type(sortKey) == "number" then return r.s and r.s[sortKey] or -1 end
    return r[sortKey] or -1
  end
  table.sort(rows, function(a, b)
    local va, vb = val(a), val(b)
    if va ~= vb then
      if type(va) ~= type(vb) then return tostring(va) < tostring(vb) end
      if sortKey == "n" then return va < vb end
      if sortDesc then return va > vb else return va < vb end
    end
    return a.i < b.i
  end)
  return rows
end

function UI.BoardValues(m, e)
  local r = e.r
  local cols = UI.BoardColumns(m)
  local out = {}
  local mine = m.board and m.board.me == e.i
  for i, c in ipairs(cols) do
    local v
    if c.key == "n" then
      v = classColor(r.c) .. (r.n or "?") .. "|r"
      if mine then v = "|cffffd100>|r " .. v end
    elseif c.key == "f" then v = FACTION[r.f] or ""
    elseif c.stat then v = r.s and r.s[c.stat] ~= nil and F.Num(r.s[c.stat]) or "-"
    else v = r[c.key] ~= nil and F.Num(r[c.key]) or "-" end
    out[i] = v
  end
  return out
end

-- Stats -----------------------------------------------------------------------------------------
local STAT_COLS = { { 170 }, { 54, "RIGHT" }, { 70, "RIGHT" }, { 56, "RIGHT" }, { 66, "RIGHT" }, { 76, "RIGHT" },
  { 70, "RIGHT" }, { 56, "RIGHT" }, { 56, "RIGHT" }, { 56, "RIGHT" }, { 64, "RIGHT" } }
local STAT_HEAD = { "Battleground", "Games", "W-L", "Win %", "Avg time", "Honor/hour", "Avg honor", "Avg KB", "Avg HK",
  "Avg D", "Best HK" }

function UI.StatValues(b)
  local per = function(k)
    local n = b.n and b.n[k] or b.rows
    return n > 0 and string.format("%.1f", b[k] / n) or "-"
  end
  return { b.map, tostring(b.games), b.win .. "-" .. (b.loss + b.left),
    b.rate and (math.floor(b.rate * 100 + 0.5) .. "%") or "-",
    b.games > 0 and F.Clock(b.time / b.games) or "-",
    b.honorHour and F.Num(b.honorHour) or "-",
    b.honorGames > 0 and F.Num(b.honor / b.honorGames) or "-",
    per("kb"), per("hk"), per("d"), (b.n and b.n.hk or b.rows) > 0 and tostring(b.bestHK) or "-" }
end

-- Window ----------------------------------------------------------------------------------------
local function build()
  main = CreateFrame("Frame", "FieldbookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  main:SetSize(W, H)
  main:SetPoint("CENTER")
  main:SetFrameStrata("HIGH")
  main:SetMovable(true); main:EnableMouse(true); main:SetClampedToScreen(true)
  main:RegisterForDrag("LeftButton")
  main:SetScript("OnDragStart", main.StartMoving)
  main:SetScript("OnDragStop", main.StopMovingOrSizing)
  if main.SetBackdrop then
    main:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 16, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
    main:SetBackdropColor(0.05, 0.06, 0.09, 0.95)
    main:SetBackdropBorderColor(0.55, 0.42, 0.18, 1)
  end
  main:Hide()
  tinsert(UISpecialFrames, "FieldbookFrame")

  local title = main:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 14, -12)
  title:SetText("Fieldbook |cff9aa0b4Battleground History|r")
  local close = CreateFrame("Button", nil, main, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -2, -2)

  -- tabs and filters
  UI.tabHistory = button(main, "History", 80, function() view = "history"; UI.Refresh() end)
  UI.tabHistory:SetPoint("TOPLEFT", 12, -38)
  UI.tabStats = button(main, "Stats", 70, function() view = "stats"; UI.Refresh() end)
  UI.tabStats:SetPoint("LEFT", UI.tabHistory, "RIGHT", 4, 0)
  UI.scopeBtn = button(main, "This character", 116, function()
    filter.scope = filter.scope == "char" and "all" or "char"; filter.map = nil; offset = 0; UI.Refresh() end)
  UI.scopeBtn:SetPoint("LEFT", UI.tabStats, "RIGHT", 18, 0)
  UI.resultBtn = button(main, "All results", 96, function()
    filter.result = ({ [false] = "win", win = "loss", loss = "left", left = false })[filter.result or false] or nil
    offset = 0; UI.Refresh() end)
  UI.resultBtn:SetPoint("LEFT", UI.scopeBtn, "RIGHT", 4, 0)
  UI.mapBtn = button(main, "All maps", 130, function()
    local maps = F.Maps(UI.Filter())
    local nextMap
    if not filter.map then nextMap = maps[1] else
      for i, m in ipairs(maps) do if m == filter.map then nextMap = maps[i + 1] end end
    end
    filter.map = nextMap; offset = 0; UI.Refresh() end)
  UI.mapBtn:SetPoint("LEFT", UI.resultBtn, "RIGHT", 4, 0)
  UI.summary = text(main, nil, "RIGHT")
  UI.summary:SetPoint("TOPRIGHT", -34, -42)
  UI.summary:SetWidth(300)

  -- list area
  local area = CreateFrame("Frame", nil, main)
  area:SetPoint("TOPLEFT", 10, -68); area:SetPoint("BOTTOMRIGHT", -10, 30)
  area:EnableMouseWheel(true)
  area:SetScript("OnMouseWheel", function(_, delta) UI.Scroll(-delta * 3) end)
  UI.area = area

  UI.head = CreateFrame("Frame", nil, area)
  UI.head:SetPoint("TOPLEFT"); UI.head:SetPoint("TOPRIGHT"); UI.head:SetHeight(20)

  UI.rows = {}
  for i = 1, math.max(ROWS, BOARD_ROWS) do
    local r = CreateFrame("Button", nil, area)
    r:SetHeight(21)
    r:SetPoint("TOPLEFT", 0, -22 - (i - 1) * 21); r:SetPoint("RIGHT", area, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(); hl:SetColorTexture(1, 0.82, 0.3, 0.10)
    local bg = r:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(); bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.03 or 0)
    r.bg = bg
    r:SetScript("OnClick", function(self) if self.match then UI.ShowMatch(self.match) end end)
    UI.rows[i] = r
  end

  UI.foot = text(main, "small", "LEFT")
  UI.foot:SetPoint("BOTTOMLEFT", 14, 10)
  UI.foot:SetWidth(W - 160)
  UI.back = button(main, "Back", 70, function() view = "history"; UI.Refresh() end)
  UI.back:SetPoint("BOTTOMRIGHT", -12, 6)
end

-- Header cells, rebuilt when the layout changes; header buttons sort the scoreboard.
local function setHeader(cols, labels, sortable)
  UI.headCells = UI.headCells or {}
  for _, c in ipairs(UI.headCells) do c:Hide() end
  local x = 6
  for i, c in ipairs(cols) do
    local b = UI.headCells[i]
    if not b then
      b = CreateFrame("Button", nil, UI.head)
      b.fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
      b.fs:SetAllPoints()
      UI.headCells[i] = b
    end
    b:ClearAllPoints()
    b:SetPoint("LEFT", UI.head, "LEFT", x, 0)
    b:SetSize(c[1] - 6, 20)
    b.fs:SetJustifyH(c[2] or "LEFT")
    b.fs:SetText(labels[i] or "")
    b:SetScript("OnClick", sortable and sortable[i] and function() UI.Sort(sortable[i]) end or nil)
    b:Show()
    x = x + c[1]
  end
end

local function rowCells(r, cols)
  if r.layout ~= cols then
    if r.cells then for _, fs in ipairs(r.cells) do fs:Hide() end end
    r.cellsBy = r.cellsBy or {}
    r.cellsBy[cols] = r.cellsBy[cols] or cells(r, cols)
    r.cells = r.cellsBy[cols]
    for _, fs in ipairs(r.cells) do fs:Show() end
    r.layout = cols
  end
  return r.cells
end

function UI.Scroll(delta)
  if view == "detail" then boardOffset = math.max(0, boardOffset + delta)
  elseif view == "history" then offset = math.max(0, offset + delta) end
  UI.Refresh()
end

function UI.Sort(key)
  if sortKey == key then sortDesc = not sortDesc else sortKey = key; sortDesc = key ~= "n" end
  boardOffset = 0
  UI.Refresh()
end

function UI.ShowMatch(m)
  current = m; view = "detail"; boardOffset = 0
  UI.Refresh()
end

local boardLayouts = {}
function UI.Refresh()
  if not main or not main:IsShown() then return end
  local f = UI.Filter()
  UI.scopeBtn:SetText(filter.scope == "char" and "This character" or "All characters")
  UI.resultBtn:SetText(({ win = "Wins", loss = "Losses", left = "Left early" })[filter.result] or "All results")
  UI.mapBtn:SetText(filter.map and F.Short(filter.map) .. ": " .. filter.map or "All maps")
  local _, all = F.Stats(f)
  local streak = F.Streak(f)
  UI.summary:SetText(all.games > 0 and string.format("%d games · %s win · %s honor/hour%s", all.games,
    all.rate and (math.floor(all.rate * 100 + 0.5) .. "%") or "-", all.honorHour and F.Num(all.honorHour) or "?",
    streak and (" · streak " .. streak) or "") or "")
  UI.back:SetShown(view == "detail")
  for _, r in ipairs(UI.rows) do r:Hide(); r.match = nil end

  if view == "history" then
    setHeader(HIST_COLS, HIST_HEAD)
    local list = F.Matches(f)
    offset = math.min(offset, math.max(0, #list - ROWS))
    for i = 1, ROWS do
      local m = list[offset + i]
      local r = UI.rows[i]
      if m then
        setCells(rowCells(r, HIST_COLS), UI.HistoryValues(m))
        r.match = m; r:Show()
      end
    end
    UI.foot:SetText(#list == 0 and "No battlegrounds recorded yet. Finish one and it appears here." or
      string.format("%d-%d of %d · click a game for its full scoreboard · mouse wheel scrolls", math.min(#list, offset + 1),
        math.min(#list, offset + ROWS), #list))
  elseif view == "stats" then
    setHeader(STAT_COLS, STAT_HEAD)
    local list, total = F.Stats(f)
    local rows = {}
    if total.games > 0 then rows[1] = total end
    for _, b in ipairs(list) do rows[#rows + 1] = b end
    for i = 1, math.min(#rows, ROWS) do
      local r = UI.rows[i]
      local v = UI.StatValues(rows[i])
      if i == 1 then v[1] = "|cffffd100" .. v[1] .. "|r" end
      setCells(rowCells(r, STAT_COLS), v); r:Show()
    end
    UI.foot:SetText(total.games == 0 and "No battlegrounds recorded yet." or
      "Losses include games left early. Honor/hour counts time inside the battleground.")
  elseif view == "detail" and current then
    local m = current
    local bcols = UI.BoardColumns(m)
    local key = table.concat((function() local t = {} for i, c in ipairs(bcols) do t[i] = c.label .. c.w end return t end)(), "|")
    boardLayouts[key] = boardLayouts[key] or (function()
      local t = {}
      for i, c in ipairs(bcols) do t[i] = { c.w, (c.key == "n" or c.key == "f") and "LEFT" or "RIGHT" } end
      return t
    end)()
    local layout = boardLayouts[key]
    local labels, sortable = {}, {}
    for i, c in ipairs(bcols) do
      local active = (c.stat and sortKey == c.stat) or (c.key and sortKey == c.key)
      labels[i] = c.label .. (active and (sortDesc and " v" or " ^") or "")
      sortable[i] = c.stat or (c.key ~= "f" and c.key) or nil
    end
    setHeader(layout, labels, sortable)
    local rows = UI.SortedRows(m)
    boardOffset = math.min(boardOffset, math.max(0, #rows - BOARD_ROWS))
    for i = 1, BOARD_ROWS do
      local e = rows[boardOffset + i]
      local r = UI.rows[i]
      if e then setCells(rowCells(r, layout), UI.BoardValues(m, e)); r:Show() end
    end
    local head = string.format("%s · %s · %s · %s · %s honor", F.ResultTag(m.result, true), m.map or "?", when(m.t),
      F.Clock(m.dur), m.honor and ("+" .. F.Num(m.honor)) or "?")
    if m.char then head = head .. " · " .. m.char end
    if #rows == 0 then
      local me = F.Me(m)
      head = head .. (me and "  ·  only your own row is kept for older games: " .. F.Line(m) or "  ·  no scoreboard was available")
    elseif m.board and m.board.secret then
      head = head .. "  ·  some values were hidden by the game"
    end
    UI.foot:SetText(head)
  end
end

function UI.Show()
  if not main then build() end
  main:Show()
  UI.Refresh()
end
function UI.Hide()
  if main then main:Hide() end
end
function UI.Toggle()
  if main and main:IsShown() then main:Hide() else UI.Show() end
end
