-- Everwise window: one movable window with a tab per area, the Home "Today" card and notice list, the Settings tab,
-- and a small minimap button. Tabs are drawn only while the window is open; data changes redraw at most every 0.5 s.
-- Never opened in combat; closes with Esc, its X and Alt+Z (it is a child of UIParent).
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, call = EW.str, EW.num, EW.call

local UI = {}
EW.UI = UI
UI.TABS = {
  { id = "home", label = "Home" }, { id = "level", label = "Levelling" }, { id = "gear", label = "Gear" },
  { id = "money", label = "Money" }, { id = "mail", label = "Mail & Vendors" }, { id = "prof", label = "Professions" },
  { id = "group", label = "Group" }, { id = "alts", label = "Alts" }, { id = "settings", label = "Settings" },
}
UI.tab = "home"
UI.RENDER_GAP = 0.5
UI.WIDTH, UI.HEIGHT, UI.SIDE = 620, 460, 120
UI.renders = 0

-- View: what a tab shows, as a list of items the layout turns into font strings and buttons. Modules get one in
-- Render(mod, view) and call view:Header / Line / Muted / Blank / Button. Buttons on a line: Line(text, { {label, fn} }).
local View = {}
View.__index = View
function View:Add(kind, text, buttons)
  local it = { kind = kind, text = text ~= nil and tostring(text) or "", buttons = buttons }
  self.items[#self.items + 1] = it
  return it
end
function View:Header(text) return self:Add("header", text) end
function View:Line(text, buttons) return self:Add("line", text, buttons) end
function View:Muted(text, buttons) return self:Add("muted", text, buttons) end
function View:Blank() return self:Add("blank", "") end
function View:Button(label, fn) return self:Add("line", "", { { label, fn } }) end
function View:Text()
  local out = {}
  for _, it in ipairs(self.items) do out[#out + 1] = it.text end
  return table.concat(out, "\n")
end
function UI.NewView() return setmetatable({ items = {} }, View) end

-- Tab contents -------------------------------------------------------------------------------------------------------
function UI.ModulesOn(tab)
  local out = {}
  for _, m in ipairs(EW.list) do if m.tab == tab then out[#out + 1] = m end end
  return out
end

local function summaryLines(m)
  if not m.enabled or not m.Summary then return {} end
  local ok, r = pcall(m.Summary, m)
  if not ok then EW:Error(m.id .. " Summary", r); return {} end
  if type(r) == "string" then return { r } end
  if type(r) == "table" then
    local out = {}
    for _, l in ipairs(r) do if type(l) == "string" and l ~= "" then out[#out + 1] = l end end
    return out
  end
  return {}
end
UI.SummaryLines = summaryLines

-- Every enabled module's Summary() lines, in module order.
function UI.Today()
  local out = {}
  for _, m in ipairs(EW.list) do
    for _, l in ipairs(summaryLines(m)) do out[#out + 1] = l end
  end
  return out
end

function UI.RenderHome(v)
  v:Header("Today")
  local lines = UI.Today()
  if #lines == 0 then v:Muted("Nothing to report yet.") end
  for _, l in ipairs(lines) do v:Line(l) end
  if EW:Paused() then v:Muted("Paused on this character: notices stay here, nothing goes to chat. /ew on to resume.") end
  v:Blank()
  local list = EW:Notices()
  v:Header("Notices")
  if #list == 0 then v:Muted("No notices yet.") end
  for i, n in ipairs(list) do
    local at = str(call(date, "%H:%M", n.t)) or ""
    v:Line("|cff909090" .. at .. "|r  " .. n.text)
    if i >= EW.MAX_NOTICES then break end
  end
  if #list > 0 then v:Button("Clear notices", function() EW:ClearNotices() end) end
end

function UI.RenderSettings(v)
  v:Header("Modules")
  for _, m in ipairs(EW.list) do
    local buttons = {
      { m.enabled and "Turn off" or "Turn on", function() EW:SetModuleState(m.id, m.enabled and "off" or "on") end },
      { EW:ChatOn(m.id) and "Chat: on" or "Chat: off", function() EW:SetChat(m.id, not EW:ChatOn(m.id)); EW:Changed("settings") end },
    }
    if EW:ModuleState(m.id) then buttons[#buttons + 1] = { "Auto", function() EW:SetModuleState(m.id, "auto") end } end
    v:Line(string.format("%s: %s", m.name, EW:StateText(m)), buttons)
  end
  v:Muted("A module whose standalone addon is loaded stays off (no double notices); \"Turn on\" forces it.")
  v:Blank()
  v:Header("General")
  local mm = EW.db and EW.db.opts.minimap.show
  v:Line("Minimap button: " .. (mm and "shown" or "hidden"), { { mm and "Hide" or "Show", function() EW:Slash("minimap " .. (mm and "off" or "on")) end } })
  local paused = EW:Paused()
  v:Line("This character: " .. (paused and "paused (no chat notices)" or "on"), { { paused and "Resume" or "Pause", function() EW:Slash(paused and "on" or "off") end } })
  v:Muted("Everwise " .. EW.VERSION .. " - /ew help lists every command.")
end

function UI.RenderModule(m, v)
  v:Header(m.name)
  if not m.enabled then
    if EW:ModuleState(m.id) == "off" then
      v:Muted("Turned off. /ew module " .. m.id .. " on (or Settings) to turn it back on.")
    elseif m.handledBy then
      v:Muted("Handled by " .. m.handledBy .. ", which is loaded. /ew module " .. m.id .. " on to use Everwise's instead.")
    else
      v:Muted("Off.")
    end
    return
  end
  if m.Render then
    local ok, err = pcall(m.Render, m, v)
    if not ok then EW:Error(m.id .. " Render", err); v:Muted("Could not draw this part.") end
  else
    v:Muted(m.stub and "Coming soon." or "Nothing to show.")
  end
end

function UI.Build(tab)
  local v = UI.NewView()
  if tab == "home" then UI.RenderHome(v)
  elseif tab == "settings" then UI.RenderSettings(v)
  else
    local mods = UI.ModulesOn(tab)
    if #mods == 0 then v:Muted("Coming soon.") end
    for i, m in ipairs(mods) do
      if i > 1 then v:Blank() end
      UI.RenderModule(m, v)
    end
  end
  return v
end

-- Window -------------------------------------------------------------------------------------------------------------------
local win, content, tabButtons = nil, nil, {}
local pool = { fs = {}, btn = {} }

function UI.Frame() return win end
function UI.IsShown() return win ~= nil and win:IsShown() == true end

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

function UI.SelectTab(id)
  for _, t in ipairs(UI.TABS) do if t.id == id then UI.tab = id end end
  for tid, b in pairs(tabButtons) do
    if tid == UI.tab then if b.LockHighlight then b:LockHighlight() end elseif b.UnlockHighlight then b:UnlockHighlight() end
  end
  UI.Render()
end

function UI.Create()
  if win then return win end
  win = CreateFrame("Frame", "EverwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  win:SetSize(UI.WIDTH, UI.HEIGHT)
  win:SetPoint("CENTER", 0, 40)
  win:SetFrameStrata("MEDIUM")
  win:SetMovable(true); win:EnableMouse(true); win:SetClampedToScreen(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", function(self) self:StartMoving() end)
  win:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  backdrop(win)
  win:Hide()
  tinsert(UISpecialFrames, "EverwiseFrame")
  win:SetScript("OnShow", function() UI.Render() end)
  local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 14, -12)
  title:SetText("Everwise")
  local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", -2, -2)
  close:SetScript("OnClick", function() win:Hide() end)
  win.close = close
  for i, t in ipairs(UI.TABS) do
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    b:SetSize(UI.SIDE - 16, 24)
    b:SetPoint("TOPLEFT", 10, -40 - (i - 1) * 28)
    b:SetText(t.label)
    b:SetScript("OnClick", function() UI.SelectTab(t.id) end)
    tabButtons[t.id] = b
  end
  local scroll = CreateFrame("ScrollFrame", "EverwiseScroll", win, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", UI.SIDE, -40)
  scroll:SetPoint("BOTTOMRIGHT", -32, 14)
  content = CreateFrame("Frame", nil, scroll)
  content:SetSize(UI.WIDTH - UI.SIDE - 50, 1)
  scroll:SetScrollChild(content)
  win.scroll, win.content = scroll, content
  return win
end

local function acquire(kind, i)
  local list = pool[kind]
  local o = list[i]
  if not o then
    if kind == "fs" then
      o = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      o:SetJustifyH("LEFT"); o:SetJustifyV("TOP")
      if o.SetWordWrap then o:SetWordWrap(true) end
    else
      o = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
      o:SetHeight(20)
    end
    list[i] = o
  end
  o:Show()
  return o
end

-- Lays a view out in the content frame: text lines down the left, a line's buttons to its right.
function UI.Layout(v)
  if not content then return end
  local width = UI.WIDTH - UI.SIDE - 50
  local y, nfs, nbtn = -4, 0, 0
  for _, it in ipairs(v.items) do
    if it.kind == "blank" then
      y = y - 8
    else
      local nb = it.buttons and #it.buttons or 0
      local bw = 0
      for j = nb, 1, -1 do
        local spec = it.buttons[j]
        nbtn = nbtn + 1
        local b = acquire("btn", nbtn)
        local w = math.max(60, 14 + 7 * #tostring(spec[1]))
        b:SetWidth(w)
        b:ClearAllPoints()
        b:SetPoint("TOPRIGHT", content, "TOPLEFT", width - bw, y + 2)
        b:SetText(spec[1])
        b:SetScript("OnClick", function() local ok, err = pcall(spec[2]); if not ok then EW:Error("button", err) end; UI.Render() end)
        bw = bw + w + 4
      end
      nfs = nfs + 1
      local fs = acquire("fs", nfs)
      fs:SetFontObject(it.kind == "header" and "GameFontNormal" or "GameFontHighlightSmall")
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", content, "TOPLEFT", 2, y)
      fs:SetWidth(width - bw - 4)
      fs:SetText(it.kind == "muted" and ("|cff909090" .. it.text .. "|r") or it.text)
      local h = num(fs.GetStringHeight and fs:GetStringHeight()) or 14
      h = math.max(h, nb > 0 and 20 or 12)
      if h > 400 then h = 14 end
      y = y - h - (it.kind == "header" and 6 or 4)
    end
  end
  for i = nfs + 1, #pool.fs do pool.fs[i]:Hide() end
  for i = nbtn + 1, #pool.btn do pool.btn[i]:Hide() end
  content:SetHeight(math.max(1, -y + 8))
end

-- Draws the visible tab; nothing while the window is closed.
function UI.Render()
  if not UI.IsShown() then return false end
  local v = UI.Build(UI.tab)
  UI.lastView = v
  UI.renders = UI.renders + 1
  UI.Layout(v)
  return true
end

-- Data changed (id: a module id, "home", "settings" or nil for everything): redraw the visible tab, throttled.
function UI.Changed(id)
  if UI.IsShown() then
    local m = id and EW.modules[id]
    if id == nil or UI.tab == "home" or id == UI.tab or (m and m.tab == UI.tab) then
      EW:Throttle("ui:render", UI.RENDER_GAP, UI.Render)
    end
  end
  if UI.button and UI.button.tipOpen then
    EW:Throttle("ui:tip", UI.RENDER_GAP, function() if UI.button and UI.button.tipOpen then UI.UpdateTooltip() end end)
  end
end

-- Asked for in combat: one pending open, done when combat ends (a second toggle in combat cancels it).
function UI.Show(tab)
  if EW:InCombat() then
    UI.pendingOpen = { tab = tab }
    EW:Say("the window opens after combat.")
    return false
  end
  UI.pendingOpen = nil
  UI.Create()
  if tab then UI.tab = tab end
  win:Show()
  UI.SelectTab(UI.tab)
  return true
end

function UI.AfterCombat()
  local p = UI.pendingOpen
  UI.pendingOpen = nil
  if p and not EW:InCombat() then UI.Show(p.tab) end
end

function UI.Toggle(tab)
  if UI.pendingOpen and EW:InCombat() then UI.pendingOpen = nil; EW:Say("the window will not open after combat."); return false end
  if UI.IsShown() and (not tab or tab == UI.tab) then win:Hide(); return false end
  return UI.Show(tab)
end

function UI.HideForCombat() if win and win:IsShown() then win:Hide() end end

-- Minimap button --------------------------------------------------------------------------------------------------------
local atan2 = math.atan2 or function(y, x) return math.atan(y, x) end
UI.RADIUS = 80

function UI.PlaceMinimap()
  local b, mm = UI.button, rawget(_G, "Minimap")
  if not b or not mm or not EW.db then return end
  local a = math.rad(EW.db.opts.minimap.angle or 200)
  b:ClearAllPoints()
  b:SetPoint("CENTER", mm, "CENTER", math.cos(a) * UI.RADIUS, math.sin(a) * UI.RADIUS)
end

-- Angle in degrees of the cursor around the minimap centre; nil when it cannot be read.
function UI.CursorAngle()
  local mm = rawget(_G, "Minimap")
  if not mm or not mm.GetCenter then return nil end
  local mx, my = mm:GetCenter()
  local cx, cy = call(rawget(_G, "GetCursorPosition"))
  local scale = num(mm.GetEffectiveScale and mm:GetEffectiveScale()) or 1
  mx, my, cx, cy = num(mx), num(my), num(cx), num(cy)
  if not (mx and my and cx and cy) or scale <= 0 then return nil end
  return math.deg(atan2(cy / scale - my, cx / scale - mx)) % 360
end

function UI.DragUpdate()
  local a = UI.CursorAngle()
  if a and EW.db then EW.db.opts.minimap.angle = a; UI.PlaceMinimap() end
end

function UI.UpdateTooltip()
  local b, tip = UI.button, rawget(_G, "GameTooltip")
  if not b or not tip or not tip.SetOwner then return end
  tip:SetOwner(b, "ANCHOR_LEFT")
  tip:AddLine("Everwise")
  local lines = UI.Today()
  for i, l in ipairs(lines) do if i <= 10 then tip:AddLine(l, 1, 1, 1, true) end end
  if #lines == 0 then tip:AddLine("Nothing to report yet.", 0.6, 0.6, 0.6) end
  tip:AddLine("Click: open  -  Right-click: settings  -  Drag: move", 0.6, 0.6, 0.6)
  tip:Show()
end

function UI.CreateMinimapButton()
  local mm = rawget(_G, "Minimap")
  if UI.button or not mm then return UI.button end
  local b = CreateFrame("Button", nil, mm)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture("Interface\\Icons\\INV_Misc_Book_09")
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 7, -6)
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then UI.Toggle("settings") else UI.Toggle() end
  end)
  -- the drag follows the cursor only while dragging: no OnUpdate otherwise
  b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", UI.DragUpdate) end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil); UI.DragUpdate() end)
  b:SetScript("OnEnter", function(self) self.tipOpen = true; UI.UpdateTooltip() end)
  b:SetScript("OnLeave", function(self) self.tipOpen = nil; local tip = rawget(_G, "GameTooltip"); if tip and tip.Hide then tip:Hide() end end)
  UI.button = b
  UI.PlaceMinimap()
  return b
end

function UI.SetMinimapShown()
  if not EW.db then return end
  local want = EW.db.opts.minimap.show == true
  if want and not UI.button then UI.CreateMinimapButton() end
  if UI.button then
    if want then UI.button:Show() else UI.button:Hide() end
  end
end

function UI.Init()
  UI.SetMinimapShown()
end
