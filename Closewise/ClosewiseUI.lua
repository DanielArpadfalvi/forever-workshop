-- Closewise countdown bar, window and copy box.
-- The bar shows itself when a shutdown notice comes (/closing auto off turns that off), but never in combat (it waits for
-- the fight to end) and never in the first seconds after login. Closing it keeps it closed for that notice. The window
-- opens only when you ask. Every frame has a close button and closes on Esc; text is redrawn only while a frame is shown,
-- and the once-a-second refresh runs only while one is shown.
local C = Closewise
local bar, ui, copy
local GREY, WHITE, RED, GREEN, YELLOW, ORANGE, GOLD = "|cff909090", "|cffffffff", "|cffff6050", "|cff50d050", "|cffffd060", "|cffff9a40", "|cffe0a050"
C.TONE_COLOR = { good = GREEN, warn = YELLOW, bad = RED, info = GREY }

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end
local function movable(f)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetClampedToScreen(true)
end
local function button(parent, text, w)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w or 100, 20)
  b:SetText(text)
  return b
end

-- Color of the countdown: calm above 10 minutes, orange above 2, red below.
function C.LeftColor(left)
  if not left then return YELLOW end
  if left > 600 then return WHITE elseif left > 120 then return ORANGE end
  return RED
end

-- Bar ------------------------------------------------------------------------------------------------------------------------
function C.BarText(now)
  local a = C.Active()
  if not a then return "", "" end
  local left = C.Left(now)
  local head = C.LeftColor(left) .. (C.Headline(now) or "") .. "|r"
  local top = C.TopAdvice(now)
  local line = top and ((C.TONE_COLOR[top[2]] or GREY) .. top[1] .. "|r") or ""
  return head, line
end

local function placeBar()
  bar:ClearAllPoints()
  local p = C.db and C.db.pos
  if p then bar:SetPoint(p.point, UIParent, p.rel or p.point, p.x, p.y)
  else bar:SetPoint("TOP", UIParent, "TOP", 0, -150) end
end

function C.BuildBar()
  if bar then return bar end
  bar = CreateFrame("Frame", "ClosewiseBar", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  bar:SetSize(360, 78)
  bar:SetFrameStrata("HIGH")
  movable(bar); backdrop(bar)
  bar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    if C.db and type(point) == "string" and C.num(x) and C.num(y) then
      C.db.pos = { point = point, rel = type(rel) == "string" and rel or point, x = x, y = y }
    end
  end)
  bar:Hide()
  tinsert(UISpecialFrames, "ClosewiseBar")
  bar.head = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  bar.head:SetPoint("TOPLEFT", 10, -8); bar.head:SetWidth(320); bar.head:SetJustifyH("LEFT")
  bar.line = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  bar.line:SetPoint("TOPLEFT", 10, -28); bar.line:SetWidth(340); bar.line:SetJustifyH("LEFT"); bar.line:SetJustifyV("TOP")
  local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() C.CloseBarByHand() end)
  bar.close = close
  bar.more = button(bar, "Details", 80)
  bar.more:SetPoint("BOTTOMLEFT", 8, 6)
  bar.more:SetScript("OnClick", function() C.ShowWindow() end)
  bar.tell = button(bar, "Tell group", 90)
  bar.tell:SetPoint("LEFT", bar.more, "RIGHT", 6, 0)
  bar.tell:SetScript("OnClick", function() C.TellGroup() end)
  bar:SetScript("OnHide", function()
    if bar.hiding then return end
    -- Esc counts as closing it by hand; Alt+Z (the whole UI hidden) does not
    local parentShown = not UIParent.IsShown or UIParent:IsShown()
    if parentShown then C.MarkClosed() end
  end)
  bar.elapsed = 0
  bar:SetScript("OnUpdate", function(self, el)
    self.elapsed = (self.elapsed or 0) + (C.num(el) or 0)
    if self.elapsed < 0.5 then return end
    self.elapsed = 0
    C.RenderBar(nil, true)
  end)
  placeBar()
  return bar
end

function C.MarkClosed()
  local a = C.Active()
  if a then C.session.closedFor = a.first end
end
function C.CloseBarByHand()
  C.MarkClosed()
  C.HideBar()
end

function C.BarShown() return bar ~= nil and bar:IsShown() and true or false end

-- tick: the twice-a-second refresh, which redraws the countdown and re-reads the advice only every 5 seconds
function C.RenderBar(now, tick)
  if not bar or not bar:IsShown() then return false end
  if not C.Active() then C.HideBar(); return false end
  local t = C.num(GetTime and GetTime()) or 0
  if tick and bar.lineAt and t - bar.lineAt < 5 then
    local left = C.Left(now)
    bar.head:SetText(C.LeftColor(left) .. (C.Headline(now) or "") .. "|r")
    return true
  end
  local head, line = C.BarText(now)
  bar.lineAt = t
  bar.head:SetText(head)
  bar.line:SetText(line)
  local a = C.Active()
  local canTell = C.GroupChannel() ~= nil and not a.manual
  if canTell then bar.tell:Show() else bar.tell:Hide() end
  return true
end

-- Shows the bar on its own (force: the player asked). Returns true when shown.
function C.ShowBar(force)
  local db, s = C.db, C.session
  if not db or not C.Active() then return false end
  if C.Paused() then return false end
  if not force and not db.opts.auto then return false end
  if C.InCombat() then s.barAfterCombat = true; return false end
  if not force and C.WallNow() < (s.quietUntil or 0) then
    -- one timer for the end of the quiet seconds after login, only while a notice is running
    if not s.quietTimer and C_Timer and C_Timer.After then
      s.quietTimer = true
      C_Timer.After((s.quietUntil - C.WallNow()) + 0.5, function() s.quietTimer = nil; C.Changed("quietEnd") end)
    end
    return false
  end
  if not force and s.closedFor == C.Active().first then return false end
  if force then s.closedFor = nil end
  C.BuildBar()
  bar:Show()
  C.RenderBar()
  return true
end

function C.HideBar()
  if bar and bar:IsShown() then
    bar.hiding = true
    bar:Hide()
    bar.hiding = nil
  end
end

-- Window ---------------------------------------------------------------------------------------------------------------------
function C.WindowText(now)
  now = C.num(now) or C.WallNow()
  local out = {}
  local a = C.Active()
  if a then
    local left = C.Left(now)
    out[#out + 1] = C.LeftColor(left) .. (C.Headline(now) or "") .. "|r"
    local info = {}
    if a.manual then info[#info + 1] = "a countdown you set"
    else
      info[#info + 1] = "first seen " .. C.DateText(a.first, "%H:%M")
      if a.len then info[#info + 1] = C.Mins(a.len) .. " notice" end
      if (C.num(a.moved) or 0) > 0 then info[#info + 1] = "moved " .. (a.movedTo or "") .. " " .. C.plural(a.moved, "time") end
    end
    out[#out + 1] = GREY .. table.concat(info, ", ") .. "|r"
    if a.text and not a.manual then out[#out + 1] = GREY .. "Server: \"" .. a.text .. "\"|r" end
    out[#out + 1] = ""
    out[#out + 1] = WHITE .. "What still fits|r"
    for _, l in ipairs(C.Advice(now)) do
      out[#out + 1] = "   " .. (C.TONE_COLOR[l[2]] or GREY) .. "- " .. l[1] .. "|r"
    end
  else
    out[#out + 1] = WHITE .. "No shutdown notice is running.|r"
    out[#out + 1] = GREY .. "When the server announces a shutdown or restart, the countdown appears here and in a small bar.|r"
    out[#out + 1] = GREY .. "Saw the notice before? /closing set <minutes> starts the countdown yourself.|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = WHITE .. "Log|r  " .. GREY .. C.StatsLine(now) .. "|r"
  local lines = C.HistoryLines(15)
  if #lines == 0 then out[#out + 1] = GREY .. "   Nothing logged yet.|r" end
  for _, l in ipairs(lines) do out[#out + 1] = "   " .. l end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Closewise only reads the server's notices and your own state. It never logs you out and sends nothing unless you click \"Tell group\".|r"
  return table.concat(out, "\n")
end

function C.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "ClosewiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(560, 400)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "ClosewiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Closewise " .. GOLD .. "- server shutdown countdown|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "ClosewiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(510, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(510); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.tell = button(ui, "Tell group", 100)
  ui.tell:SetPoint("BOTTOMLEFT", 12, 12)
  ui.tell:SetScript("OnClick", function() C.TellGroup() end)
  ui.bar = button(ui, "Show bar", 100)
  ui.bar:SetPoint("LEFT", ui.tell, "RIGHT", 8, 0)
  ui.bar:SetScript("OnClick", function() C.ShowBar(true) end)
  ui.copy = button(ui, "Copy log", 100)
  ui.copy:SetPoint("LEFT", ui.bar, "RIGHT", 8, 0)
  ui.copy:SetScript("OnClick", function() C.ShowCopy() end)
  ui:SetScript("OnShow", function() C.Render() end)
  ui.elapsed = 0
  ui:SetScript("OnUpdate", function(self, el)
    self.elapsed = (self.elapsed or 0) + (C.num(el) or 0)
    if self.elapsed < 1 then return end
    self.elapsed = 0
    if C.Active() then C.Render() end
  end)
  return ui
end

function C.IsShown() return ui ~= nil and ui:IsShown() and true or false end

function C.Render(now)
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(C.WindowText(now))
  local a = C.Active()
  if ui.tell.SetEnabled then ui.tell:SetEnabled(a ~= nil and not a.manual and C.GroupChannel() ~= nil) end
  if ui.bar.SetEnabled then ui.bar:SetEnabled(a ~= nil) end
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function C.ShowWindow()
  if C.InCombat() and not C.IsShown() then C.say("after combat."); return false end
  C.BuildUI()
  if not ui:IsShown() then ui:Show() else C.Render() end
  return true
end

function C.Toggle()
  if C.IsShown() then ui:Hide(); return end
  C.ShowWindow()
end

-- Copy box ----------------------------------------------------------------------------------------------------------------------
function C.BuildCopy()
  if copy then return copy end
  copy = CreateFrame("Frame", "ClosewiseCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  copy:SetSize(480, 300)
  copy:SetPoint("CENTER", 0, 0)
  copy:SetFrameStrata("DIALOG")
  movable(copy); backdrop(copy)
  copy:Hide()
  tinsert(UISpecialFrames, "ClosewiseCopy")
  local t = copy:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t:SetPoint("TOPLEFT", 10, -8)
  t:SetText("Closewise - press Ctrl+C to copy")
  local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "ClosewiseCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -28); scroll:SetPoint("BOTTOMRIGHT", -30, 10)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true); edit:SetAutoFocus(false); edit:SetFontObject("GameFontHighlightSmall"); edit:SetWidth(430)
  edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  -- the text is for copying only: typing puts it back
  edit:SetScript("OnTextChanged", function(self, user) if user then self:SetText(copy.text or ""); self:HighlightText() end end)
  scroll:SetScrollChild(edit)
  copy.edit = edit
  return copy
end

function C.ShowCopy()
  if C.InCombat() then C.say("after combat."); return false end
  C.BuildCopy()
  copy.text = C.CopyText()
  copy.edit:SetText(copy.text)
  copy:Show()
  copy.edit:SetFocus()
  copy.edit:HighlightText()
  return true
end

-- Changes -----------------------------------------------------------------------------------------------------------------------
local listening = false
function C.InitUI()
  if listening then return end
  listening = true
  C.OnChange(function(what)
    local s = C.session
    if what == "paused" then
      if C.Paused() then
        C.HideBar()
        if ui then ui:Hide() end
        if copy then copy:Hide() end
      else
        C.ShowBar()
      end
      return
    end
    if what == "combat" then
      if not C.InCombat() then
        if s.barAfterCombat then s.barAfterCombat = nil; C.ShowBar() end
        C.Render()
      elseif copy then
        copy:Hide()
      end
      return
    end
    if what == "finish" then
      s.barAfterCombat = nil
      C.HideBar()
      C.Render()
      return
    end
    if what == "notice" or what == "moved" or what == "resume" or what == "mark" or what == "quietEnd" then
      if not C.ShowBar() then C.RenderBar() end
      C.Render()
      return
    end
    if what == "pos" then
      if bar then placeBar() end
      return
    end
    -- repeat, state, where, opts, data
    C.RenderBar()
    C.Render()
  end)
end
