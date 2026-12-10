-- Phasebook frames: the mark bar with its timer bars, the window, and the text-string box.
-- All plain frames, created once at login; nothing secure or protected. The mark bar and the timer bars may show
-- during a pull (that is their job); the window and the box never open in combat and close when it starts.
local P = Phasebook
local bar, ui, box
local GREY, WHITE, YELLOW, GREEN, RED, PURPLE = "|cff909090", "|cffffffff", "|cffffd060", "|cff80e080", "|cffff7060", "|cffc8a0ff"
local ROWS, BOSS_ROWS = 14, 13
local MAX_BARS = 8
local UI = { tab = "timers", offset = 0, bossOffset = 0, armed = nil }
P.ui = UI

local function inCombat() return P.InCombat() end
local function uiHidden() return UIParent and UIParent.IsShown and not UIParent:IsShown() end

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function savePos(f, which)
  if not P.db or not f.GetPoint then return end
  local ok, point, _, _, x, y = pcall(f.GetPoint, f)
  if ok and type(point) == "string" and type(x) == "number" and type(y) == "number" then
    P.db.pos[which] = { point = point, x = x, y = y }
  end
end

local function place(f, which, point, x, y)
  local p = P.db and P.db.pos[which]
  f:ClearAllPoints()
  if p then f:SetPoint(p.point, UIParent, p.point, p.x, p.y) else f:SetPoint(point, UIParent, point, x, y) end
end

-- Dragging only out of combat.
local function movable(f, which, handle)
  handle = handle or f
  f:SetMovable(true); f:SetClampedToScreen(true)
  handle:EnableMouse(true); handle:RegisterForDrag("LeftButton")
  handle:SetScript("OnDragStart", function() if not inCombat() then f:StartMoving() end end)
  handle:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePos(f, which) end)
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

local function setShown(f, v) if v then f:Show() else f:Hide() end end

-- Mark bar and timer bars ------------------------------------------------------------------------------------------------------
local hidingBar = false
local function hideBar()
  if bar and bar:IsShown() then hidingBar = true; bar:Hide(); hidingBar = false end
end

local function inGroupContent()
  local inInst, kind = P.call(IsInInstance)
  if P.isSecret(inInst) or P.isSecret(kind) then return false end
  return inInst == true and (kind == "party" or kind == "raid")
end

-- The bar boss: the one being pulled, else the last one pulled.
function P.BarBoss()
  local db = P.db
  if not db then return nil end
  local id = (db.live and db.live.id) or db.lastBoss
  return id and P.Boss(id)
end

function P.ButtonsWanted()
  local db = P.db
  if not db or P.Paused() or P.session.barClosed or db.bar == "off" then return false end
  if db.bar == "on" then return true end
  return (db.live ~= nil and not db.live.outAt) or inGroupContent()
end

function P.TimersWanted()
  local db = P.db
  return db ~= nil and db.live ~= nil and not db.live.outAt and db.timers and not P.Paused()
end

local function keyText(k)
  local key = P.call(GetBindingKey, "PHASEBOOK_MARK" .. k)
  if type(key) == "string" and not P.isSecret(key) and key ~= "" then return " " .. GREY .. "[" .. P.Cut(key, 10) .. "]|r" end
  return ""
end

function P.ButtonText(k)
  local boss = P.BarBoss()
  local label = boss and boss.labels[k] or P.DefaultLabel(k)
  return P.Cut(label, 14) .. keyText(k)
end

-- Timer bars: drawn from P.CurrentBars(); called by the throttled OnUpdate that only runs during a pull.
function P.DrawTimers()
  if not bar then return {} end
  local bars = P.TimersWanted() and P.TimerTick() or {}
  for i = 1, MAX_BARS do
    local tb, b = bar.timers[i], bars[i]
    if b then
      local full = 30
      tb:SetMinMaxValues(0, full)
      tb:SetValue(math.max(0, full - math.min(full, b.left)))
      tb.label:SetText(P.Cut(b.label, 20))
      tb.time:SetText(P.BarTime(b))
      if b.left <= P.SOUND_AT then tb:SetStatusBarColor(0.9, 0.4, 0.3) else tb:SetStatusBarColor(0.55, 0.4, 0.85) end
      tb:Show()
    else
      tb:Hide()
    end
  end
  return bars
end

local elapsedSince = 0
local function onUpdate(_, dt)
  elapsedSince = elapsedSince + (dt or 0)
  if elapsedSince < 0.1 then return end
  elapsedSince = 0
  P.DrawTimers()
end

-- Shows or hides the bar and starts or stops the timer updates. The OnUpdate script exists only during a pull.
function P.RefreshBar()
  if not bar then return end
  local buttons, timers = P.ButtonsWanted(), P.TimersWanted()
  local n = P.db and P.db.buttons or P.DEFAULT_BUTTONS
  for k = 1, P.MAX_LABELS do
    local b = bar.buttons[k]
    if buttons and k <= n then b:SetText(P.ButtonText(k)); b:Show() else b:Hide() end
  end
  setShown(bar.handle, buttons)
  if timers then
    if not bar:GetScript("OnUpdate") then elapsedSince = 0; bar:SetScript("OnUpdate", onUpdate) end
  elseif bar:GetScript("OnUpdate") then
    bar:SetScript("OnUpdate", nil)
  end
  if buttons or timers then
    if not bar:IsShown() then bar:Show() end
    P.DrawTimers()
  else
    hideBar()
    for i = 1, MAX_BARS do bar.timers[i]:Hide() end
  end
end

function P.Flash(slot)
  local b = bar and bar.buttons[slot]
  if not b then return end
  b:LockHighlight()
  local after = P.api("C_Timer", "After")
  if after then after(0.3, function() b:UnlockHighlight() end) else b:UnlockHighlight() end
end

local function onBarHide()
  if hidingBar then return end
  -- Alt+Z hides the whole interface, which also fires OnHide: that is not a close by hand
  if uiHidden() then return end
  P.session.barClosed = true
  P.say("mark bar hidden. Timer bars still show during pulls. " .. P.cmd .. " bar on brings the buttons back.")
end

local function buildBar()
  bar = CreateFrame("Frame", "PhasebookBar", UIParent)
  bar:SetSize(4 * 92 + 16, 40)
  bar:SetFrameStrata("MEDIUM")
  place(bar, "bar", "CENTER", 0, -180)
  bar.handle = CreateFrame("Frame", nil, bar)
  bar.handle:SetSize(120, 14); bar.handle:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, -14)
  local title = bar.handle:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  title:SetPoint("LEFT", 2, 0); title:SetText("Phasebook")
  movable(bar, "bar", bar.handle)
  local close = CreateFrame("Button", nil, bar.handle)
  close:SetSize(14, 14); close:SetPoint("LEFT", title, "RIGHT", 4, 0)
  close:SetNormalFontObject("GameFontHighlightSmall"); close:SetText("x")
  close:SetScript("OnClick", function() bar:Hide() end)
  bar.close = close
  bar.buttons = {}
  for k = 1, P.MAX_LABELS do
    local b = CreateFrame("Button", "PhasebookMark" .. k, bar, "UIPanelButtonTemplate")
    b:SetSize(90, 22)
    b:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", ((k - 1) % 4) * 92, -math.floor((k - 1) / 4) * 24)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(_, which)
      if which == "RightButton" then
        if not inCombat() then P.Show(P.BarBoss() and P.BarBoss().id, "labels") end
      else
        P.Mark(k)
      end
    end)
    b:Hide()
    bar.buttons[k] = b
  end
  bar.timers = {}
  for i = 1, MAX_BARS do
    local tb = CreateFrame("StatusBar", nil, bar)
    tb:SetSize(240, 16)
    tb:SetPoint("BOTTOMLEFT", bar, "TOPLEFT", 0, 4 + (i - 1) * 18)
    tb:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    tb.label = tb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tb.label:SetPoint("LEFT", 4, 0)
    tb.time = tb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    tb.time:SetPoint("RIGHT", -4, 0)
    tb:Hide()
    bar.timers[i] = tb
  end
  bar:SetScript("OnHide", onBarHide)
  hidingBar = true; bar:Hide(); hidingBar = false
  P.barFrame = bar
end

-- Window --------------------------------------------------------------------------------------------------------------------------------
local function bossName(id)
  local b = id and P.Boss(id)
  return b and b.name or "?"
end

-- Rows for the right side: { text, del = function or nil, key = string or nil }.
function P.WindowRows(id, tab)
  local boss = id and P.Boss(id)
  local rows = {}
  if not boss then
    rows[#rows + 1] = { text = GREY .. "No boss yet. Pull a boss, and press a mark key (or click a bar button) when a mechanic happens: Phasebook writes down the time since the pull.|r" }
    return rows
  end
  if tab == "pulls" then
    if #boss.pulls == 0 then rows[#rows + 1] = { text = GREY .. "No pulls kept yet (pulls under " .. P.MIN_PULL .. " seconds are false starts and are not kept).|r" } end
    for i = #boss.pulls, 1, -1 do
      local p = boss.pulls[i]
      local result = p.kill == true and (GREEN .. "kill|r") or (p.kill == false and (RED .. "wipe|r") or (GREY .. "end unknown|r"))
      local when = P.call(date, "%m-%d %H:%M", p.at) or ""
      local text = string.format("#%d  %s  %s%s  %s  %s", p.n, result, p.approx and "~" or "", P.Dur(p.len), GREY .. when .. "|r", P.plural(#p.marks, "mark"))
      rows[#rows + 1] = { text = text, key = "pull" .. p.n, del = function() return P.DeletePull(boss.id, p.n) end }
    end
    return rows
  end
  -- timers tab
  local live = P.db.live
  if live and live.id == boss.id then
    if live.outAt then
      rows[#rows + 1] = { text = YELLOW .. "Pulling now: " .. P.plural(#live.marks, "mark") .. "; timers wait until you are back inside.|r" }
    else
      rows[#rows + 1] = { text = YELLOW .. "Pulling now: " .. P.plural(#live.marks, "mark") .. " so far.|r" }
    end
  end
  local learned = P.LearnedRows(boss)
  if #learned == 0 then
    rows[#rows + 1] = { text = GREY .. "No marks yet. During the next pull, press a mark key or click a bar button when a mechanic happens. Name the slots on the Labels tab first.|r" }
  end
  for _, r in ipairs(learned) do
    local label = r.label
    rows[#rows + 1] = { text = P.RowText(r, boss), key = "label" .. label, del = function() return P.ForgetLabel(boss.id, label) end }
  end
  if #learned > 0 then
    -- two short lines: a data row is one line high and does not wrap
    rows[#rows + 1] = { text = GREY .. "Median of your pulls, then the fastest-slowest pull and how many.|r" }
    rows[#rows + 1] = { text = GREY .. "A timer needs " .. P.MIN_PULLS .. " pulls; it is only as good as your marks.|r" }
  end
  return rows
end

function P.OfferText(o)
  local names = {}
  for i, e in ipairs(o.data.labels) do
    if i > 3 then names[#names + 1] = "..." break end
    names[#names + 1] = e.label
  end
  return string.format("%s%s|r: %s, %s (%s). Accept to use them as timers.", PURPLE, o.from, o.data.name,
    P.plural(#o.data.labels, "timer"), table.concat(names, ", "))
end

local function saveNote()
  if ui and ui.noteFor and ui.note then P.SetNote(ui.noteFor, ui.note:GetText() or "") end
end

-- Puts the selected boss's labels and note into the boxes (only when the selection changes or after a save).
local function loadBoxes(force)
  local id = UI.sel
  local boss = id and P.Boss(id)
  if ui.labelsFor ~= id or force then
    ui.labelsFor = id
    for k = 1, P.MAX_LABELS do ui.labelBoxes[k]:SetText(boss and boss.labels[k] or "") end
  end
  if ui.noteFor ~= id then
    saveNote()
    ui.noteFor = id
    ui.note:SetText(boss and boss.note or "")
  end
end

function P.Redraw()
  if not ui or not ui:IsShown() then return end
  local db = P.db
  if UI.sel and not P.Boss(UI.sel) then UI.sel = nil end
  local list = P.BossList()
  if not UI.sel and list[1] then UI.sel = (db.lastBoss and P.Boss(db.lastBoss) and db.lastBoss) or list[1].id end
  -- offers banner
  local offers = P.Offers()
  local o = offers[#offers]
  ui.offer = o
  if o then
    ui.offerText:SetText(P.OfferText(o) .. (#offers > 1 and (GREY .. "  (+" .. (#offers - 1) .. " more)|r") or ""))
    ui.offerText:Show(); ui.accept:Show(); ui.decline:Show()
  else
    ui.offerText:Hide(); ui.accept:Hide(); ui.decline:Hide()
  end
  -- boss list
  UI.bossOffset = math.max(0, math.min(UI.bossOffset, math.max(0, #list - BOSS_ROWS)))
  for i = 1, BOSS_ROWS do
    local b, btn = list[i + UI.bossOffset], ui.bossButtons[i]
    if b then
      btn.id = b.id
      btn:SetText((b.id == UI.sel and YELLOW or WHITE) .. P.Cut(b.name, 22) .. "|r")
      btn:Show()
    else
      btn.id = nil
      btn:Hide()
    end
  end
  setShown(ui.bossUp, UI.bossOffset > 0)
  setShown(ui.bossDown, UI.bossOffset + BOSS_ROWS < #list)
  -- header
  local boss = UI.sel and P.Boss(UI.sel)
  ui.header:SetText(boss and (WHITE .. boss.name .. "|r " .. GREY .. "(" .. P.plural(#boss.pulls, "pull") .. " kept)|r") or (GREY .. "No boss selected|r"))
  for name, tb in pairs(ui.tabs) do
    if name == UI.tab then tb:LockHighlight() else tb:UnlockHighlight() end
  end
  -- rows
  local isRows = UI.tab == "timers" or UI.tab == "pulls"
  local rows = isRows and P.WindowRows(UI.sel, UI.tab) or {}
  UI.rows = rows
  UI.offset = math.max(0, math.min(UI.offset, math.max(0, #rows - ROWS)))
  local t = P.call(GetTime) or 0
  if UI.armed and t - UI.armed.at > 5 then UI.armed = nil end
  for i = 1, ROWS do
    local r, line = rows[i + UI.offset], ui.lines[i]
    if r then
      local armed = UI.armed and r.key and UI.armed.key == r.key
      line.text:SetText(armed and (RED .. "Click x again to delete:|r " .. r.text) or r.text)
      -- a row with data stays on its one line (the full text is in its tooltip); a lone hint row may wrap downwards
      line.text:SetWordWrap(r.key == nil)
      line.row = r
      line:Show()
      setShown(line.del, r.del ~= nil)
    else
      line.row = nil
      line:Hide()
    end
  end
  setShown(ui.up, isRows and UI.offset > 0)
  setShown(ui.down, isRows and UI.offset + ROWS < #rows)
  -- labels and note
  local isLabels, isNote = UI.tab == "labels", UI.tab == "note"
  loadBoxes(false)
  for k = 1, P.MAX_LABELS do setShown(ui.labelBoxes[k], isLabels and boss ~= nil); setShown(ui.labelNums[k], isLabels and boss ~= nil) end
  setShown(ui.saveLabels, isLabels and boss ~= nil)
  setShown(ui.labelHelp, isLabels)
  ui.labelHelp:SetText(boss and (GREY .. "Mark slot names for this boss. Renaming a slot also renames its past marks. Key bindings: Options > Keybindings > AddOns > Phasebook.|r")
    or (GREY .. "Pull a boss first: labels belong to a boss.|r"))
  setShown(ui.noteScroll, isNote and boss ~= nil)
  setShown(ui.saveNote, isNote and boss ~= nil)
  -- bottom buttons
  ui.reset:SetText((UI.armed and UI.armed.key == "reset") and "Click again: reset" or "Reset boss")
  setShown(ui.share, boss ~= nil and P.IsLead())
end

-- Two-click delete: the first click arms the row for 5 seconds, the second deletes.
function P.ClickDelete(i)
  local line = ui and ui.lines[i]
  local r = line and line.row
  if not r or not r.del then return false end
  if inCombat() then P.say("not in combat.") return false end
  local t = P.call(GetTime) or 0
  if UI.armed and UI.armed.key == r.key and t - UI.armed.at <= 5 then
    UI.armed = nil
    r.del()
  else
    UI.armed = { key = r.key, at = t }
  end
  P.Redraw()
  return true
end

function P.ClickReset()
  if not UI.sel or inCombat() then return false end
  local t = P.call(GetTime) or 0
  if UI.armed and UI.armed.key == "reset" and t - UI.armed.at <= 5 then
    UI.armed = nil
    local name = bossName(UI.sel)
    ui.noteFor = nil   -- the note goes with the boss: nothing to save
    if P.ResetBoss(UI.sel) then P.say("forgot everything for " .. name .. ".") end
    UI.sel = nil
  else
    UI.armed = { key = "reset", at = t }
  end
  P.Redraw()
  return true
end

function P.SaveLabels()
  if not UI.sel or inCombat() then return false end
  local boss = P.Boss(UI.sel)
  if not boss then return false end
  local all = true
  for k = 1, P.MAX_LABELS do
    local text = ui.labelBoxes[k]:GetText() or ""
    if (P.Clean(text) or P.DefaultLabel(k)) ~= boss.labels[k] then
      if not P.SetLabel(UI.sel, k, text) then all = false end
    end
    ui.labelBoxes[k]:ClearFocus()
  end
  loadBoxes(true)
  if all then P.say("labels saved for " .. boss.name .. ".") end
  P.RefreshBar()
  P.Redraw()
  return all
end

function P.SelectBoss(id)
  saveNote()
  UI.sel, UI.offset, UI.armed = id, 0, nil
  P.Redraw()
end

function P.SelectTab(tab)
  if tab ~= "note" then saveNote() end
  UI.tab, UI.offset, UI.armed = tab, 0, nil
  P.Redraw()
end

local function buildWindow()
  ui = CreateFrame("Frame", "PhasebookFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(660, 480)
  ui:SetFrameStrata("DIALOG")
  ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  movable(ui, "main")
  backdrop(ui)
  place(ui, "main", "CENTER", 0, 40)
  ui:Hide()
  tinsert(UISpecialFrames, "PhasebookFrame")
  ui:SetScript("OnHide", function()
    -- also on Esc, the X and Alt+Z: the note is kept and the boxes let go of the keyboard
    saveNote()
    ui.note:ClearFocus()
    for k = 1, P.MAX_LABELS do ui.labelBoxes[k]:ClearFocus() end
    UI.armed = nil
  end)
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10); ui.title:SetText("Phasebook " .. P.VERSION .. ": your own boss timings")
  ui.close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); ui.close:SetPoint("TOPRIGHT", 0, 0)

  -- offer banner
  ui.offerText = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.offerText:SetPoint("TOPLEFT", 12, -32); ui.offerText:SetWidth(470); ui.offerText:SetJustifyH("LEFT")
  ui.accept = button(ui, "Accept", 70, function()
    local ok, boss = P.Accept(ui.offer)
    if ok and boss then UI.sel = boss.id end
    P.Redraw(); P.RefreshBar()
  end)
  ui.accept:SetPoint("TOPRIGHT", -88, -28)
  ui.decline = button(ui, "Decline", 70, function() P.Decline(ui.offer); P.Redraw() end)
  ui.decline:SetPoint("TOPRIGHT", -14, -28)

  -- boss list
  ui.bossButtons = {}
  for i = 1, BOSS_ROWS do
    local b = CreateFrame("Button", nil, ui)
    b:SetSize(180, 22); b:SetPoint("TOPLEFT", 12, -60 - (i - 1) * 24)
    b:SetNormalFontObject("GameFontHighlightSmall"); b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
    b:SetScript("OnClick", function(self) if self.id then P.SelectBoss(self.id) end end)
    ui.bossButtons[i] = b
  end
  ui.bossUp = button(ui, "Up", 50, function() UI.bossOffset = math.max(0, UI.bossOffset - BOSS_ROWS); P.Redraw() end)
  ui.bossUp:SetPoint("TOPLEFT", 12, -60 - BOSS_ROWS * 24)
  ui.bossDown = button(ui, "Down", 50, function() UI.bossOffset = UI.bossOffset + BOSS_ROWS; P.Redraw() end)
  ui.bossDown:SetPoint("LEFT", ui.bossUp, "RIGHT", 4, 0)

  -- right side
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.header:SetPoint("TOPLEFT", 204, -60); ui.header:SetWidth(440); ui.header:SetJustifyH("LEFT")
  ui.tabs = {}
  local tabs = { { "timers", "Timers" }, { "pulls", "Pulls" }, { "labels", "Labels" }, { "note", "Note" } }
  for i, t in ipairs(tabs) do
    local tb = button(ui, t[2], 80, function() P.SelectTab(t[1]) end)
    tb:SetPoint("TOPLEFT", 204 + (i - 1) * 84, -80)
    ui.tabs[t[1]] = tb
  end
  ui.lines = {}
  for i = 1, ROWS do
    local line = CreateFrame("Frame", nil, ui)
    line:SetSize(430, 20); line:SetPoint("TOPLEFT", 204, -108 - (i - 1) * 22)
    line.text = line:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    -- anchored at the top so a wrapping hint grows down into empty rows, never up over the row above
    line.text:SetPoint("TOPLEFT", 0, -4); line.text:SetWidth(404); line.text:SetJustifyH("LEFT")
    line:EnableMouse(true)
    line:SetScript("OnEnter", function(self)
      local tip = rawget(_G, "GameTooltip")
      if not self.row or not tip then return end
      tip:SetOwner(self, "ANCHOR_TOPLEFT")
      tip:SetText(self.row.text, 1, 1, 1, 1, true)
      tip:Show()
    end)
    line:SetScript("OnLeave", function() local tip = rawget(_G, "GameTooltip"); if tip then tip:Hide() end end)
    line.del = CreateFrame("Button", nil, line)
    line.del:SetSize(18, 18); line.del:SetPoint("RIGHT", 0, 0)
    line.del:SetNormalFontObject("GameFontHighlightSmall"); line.del:SetText("x")
    line.del:SetScript("OnClick", function() P.ClickDelete(i) end)
    ui.lines[i] = line
  end
  ui.up = button(ui, "Up", 50, function() UI.offset = math.max(0, UI.offset - ROWS); P.Redraw() end)
  ui.up:SetPoint("TOPRIGHT", -70, -80)
  ui.down = button(ui, "Down", 50, function() UI.offset = UI.offset + ROWS; P.Redraw() end)
  ui.down:SetPoint("TOPRIGHT", -16, -80)

  -- labels tab
  ui.labelBoxes, ui.labelNums = {}, {}
  for k = 1, P.MAX_LABELS do
    local x, y = 204 + ((k - 1) % 2) * 220, -112 - math.floor((k - 1) / 2) * 30
    local n = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    n:SetPoint("TOPLEFT", x, y - 4); n:SetText(k .. ".")
    local e = CreateFrame("EditBox", "PhasebookLabel" .. k, ui, "InputBoxTemplate")
    e:SetSize(180, 22); e:SetPoint("TOPLEFT", x + 18, y); e:SetAutoFocus(false); e:SetMaxLetters(P.MAX_LABEL)
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    e:SetScript("OnEnterPressed", function() P.SaveLabels() end)
    ui.labelBoxes[k], ui.labelNums[k] = e, n
  end
  ui.saveLabels = button(ui, "Save labels", 110, function() P.SaveLabels() end)
  ui.saveLabels:SetPoint("TOPLEFT", 204, -240)
  ui.labelHelp = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.labelHelp:SetPoint("TOPLEFT", 204, -272); ui.labelHelp:SetWidth(430); ui.labelHelp:SetJustifyH("LEFT")

  -- note tab
  ui.noteScroll = CreateFrame("ScrollFrame", "PhasebookNoteScroll", ui, "UIPanelScrollFrameTemplate")
  ui.noteScroll:SetPoint("TOPLEFT", 204, -112); ui.noteScroll:SetSize(410, 270)
  ui.note = CreateFrame("EditBox", "PhasebookNote", ui.noteScroll)
  ui.note:SetMultiLine(true); ui.note:SetAutoFocus(false); ui.note:SetFontObject("GameFontHighlightSmall")
  ui.note:SetWidth(400); ui.note:SetMaxBytes(P.MAX_NOTE)
  ui.note:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  ui.noteScroll:SetScrollChild(ui.note)
  ui.saveNote = button(ui, "Save note", 100, function() saveNote(); ui.note:ClearFocus(); P.say("note saved.") end)
  ui.saveNote:SetPoint("TOPLEFT", 204, -390)

  -- bottom buttons
  ui.share = button(ui, "Share", 80, function() P.Share(UI.sel); P.Redraw() end)
  ui.share:SetPoint("BOTTOMLEFT", 204, 12)
  ui.export = button(ui, "Export", 80, function()
    local text = UI.sel and P.Export(UI.sel)
    if text then P.ShowBox("export", text) else P.say("nothing to export yet: a timer needs " .. P.MIN_PULLS .. " pulls of marks.") end
  end)
  ui.export:SetPoint("LEFT", ui.share, "RIGHT", 4, 0)
  ui.import = button(ui, "Import", 80, function() P.ShowBox("import") end)
  ui.import:SetPoint("LEFT", ui.export, "RIGHT", 4, 0)
  ui.reset = button(ui, "Reset boss", 120, function() P.ClickReset() end)
  ui.reset:SetPoint("BOTTOMRIGHT", -14, 12)
  P.uiFrame = ui
end

-- Text-string box -------------------------------------------------------------------------------------------------------------------------
local function buildBox()
  box = CreateFrame("Frame", "PhasebookBox", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  box:SetSize(440, 200)
  box:SetFrameStrata("DIALOG")
  box:EnableMouse(true)
  movable(box, "box")
  backdrop(box)
  place(box, "box", "CENTER", 0, 120)
  box:Hide()
  tinsert(UISpecialFrames, "PhasebookBox")
  box.title = box:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  box.title:SetPoint("TOPLEFT", 12, -10); box.title:SetWidth(380); box.title:SetJustifyH("LEFT")
  box.closeX = CreateFrame("Button", nil, box, "UIPanelCloseButton"); box.closeX:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "PhasebookBoxScroll", box, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(390, 120)
  box.edit = CreateFrame("EditBox", "PhasebookBoxEdit", scroll)
  box.edit:SetMultiLine(true); box.edit:SetAutoFocus(false); box.edit:SetFontObject("GameFontHighlightSmall")
  box.edit:SetWidth(380); box.edit:SetMaxBytes(P.MAX_EXPORT + 200)
  box.edit:SetScript("OnEscapePressed", function() box:Hide() end)
  scroll:SetScrollChild(box.edit)
  box.go = button(box, "Check", 110, function() P.BoxImport() end)
  box.go:SetPoint("BOTTOMLEFT", 12, 12)
  box:SetScript("OnHide", function() box.edit:ClearFocus() end)
  P.boxFrame = box
end

function P.ShowBox(mode, text)
  if not box or inCombat() then return false end
  box.mode = mode
  if mode == "export" then
    box.title:SetText("Copy this string (Ctrl+C) and share it however you like")
    box.edit:SetText(text or "")
    box.go:Hide()
  else
    box.title:SetText("Paste a Phasebook string (Ctrl+V), then Check")
    box.edit:SetText("")
    box.go:Show()
  end
  box:Show()
  box.edit:SetFocus()
  if mode == "export" then box.edit:HighlightText() end
  return true
end

-- Import: a valid string becomes an offer in the window; nothing changes until Accept.
function P.BoxImport()
  if not box or inCombat() then return false end
  local offer, why = P.Import(box.edit:GetText() or "")
  if not offer then
    P.say("that string was not taken: " .. (P.DECODE_REASONS[why] or why or "?"))
    return false
  end
  box:Hide()
  P.Show(nil, "timers")
  P.say("string checked: " .. offer.data.name .. ", " .. P.plural(#offer.data.labels, "timer") .. ". Click Accept in the window to use it.")
  return true
end

-- Hooks the logic calls -----------------------------------------------------------------------------------------------------------------
function P.Show(id, tab)
  if not ui or inCombat() or P.Paused() then return false end
  -- a pull set aside outside the instance is checked here too (no timer runs while idle)
  if P.CheckLive() ~= "closed" then P.RefreshBar() end
  if id then saveNote(); UI.sel, UI.offset = id, 0 end
  if tab then UI.tab = tab end
  -- a window opened again reloads the boxes from the saved data (Alt+Z keeps it open, and what you typed)
  if not ui:IsShown() then saveNote(); ui.noteFor, ui.labelsFor = nil, nil end
  ui:Show()
  P.Redraw()
  return true
end

function P.Toggle()
  if not ui then return end
  if ui:IsShown() then ui:Hide() return end
  P.Show()
end

function P.Changed(what)
  P.RefreshBar()
  if what == "mark" then return end
  if ui and ui:IsShown() then
    if inCombat() then return end
    P.Redraw()
  end
end

function P.HideForCombat()
  if ui and ui:IsShown() then ui:Hide() end
  if box and box:IsShown() then box:Hide() end
end

function P.HideAll()
  P.HideForCombat()
  hideBar()
  if bar then bar:SetScript("OnUpdate", nil) end
end

function P.InitUI()
  if bar then return end
  buildBar()
  buildWindow()
  buildBox()
  P.RefreshBar()
end
