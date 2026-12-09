-- Heraldwise window and countdown bar.
-- The bar shows itself when a turn-in is announced (/herald bar off turns that off), never in combat (it waits), never in
-- the quiet seconds after login, and once closed by hand it stays closed for that announcement. The window opens only when
-- asked. Both have a close button and close on Esc; text is redrawn only while shown, and the refresh runs only then.
local H = Heraldwise
local bar, ui
local GREY, WHITE, RED, GREEN, YELLOW, ORANGE, GOLD = "|cff909090", "|cffffffff", "|cffff6050", "|cff50d050", "|cffffd060", "|cffff9a40", "|cffe0a050"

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
local function enable(b, on)
  if b.SetEnabled then b:SetEnabled(on and true or false) end
end

-- Colors: time left on a buff (green above 30 min, yellow above 10, orange below); time to a turn-in (red under 1 min).
function H.LeftColor(left)
  if not left then return GREY end
  if left > 1800 then return GREEN elseif left > 600 then return YELLOW end
  return ORANGE
end
function H.SoonColor(left)
  if not left then return YELLOW end
  if left > 300 then return WHITE elseif left > 60 then return ORANGE end
  return RED
end

-- Bar --------------------------------------------------------------------------------------------------------------------------
function H.BarText(now)
  now = now or H.Now()
  local a = H.Next(now)
  if not a then return "", "" end
  local left = a.at - now
  local head = H.SoonColor(left) .. H.BuffShort(a.buff) .. (a.city and (" - " .. H.CityName(a.city)) or "") .. "  " ..
    (left > 0 and H.Clock(left) or "due now") .. "|r"
  local city = H.CurrentCity()
  local where
  if city then where = GREEN .. "You are in " .. H.CityName(city) .. ": stay in the city.|r"
  elseif city == false then where = ORANGE .. "Not in a capital city.|r"
  else where = GREY .. "Be in a capital city of your faction.|r" end
  return head, where .. " " .. GREY .. "(" .. H.AnnSource(a) .. ")|r"
end

local function placeBar()
  bar:ClearAllPoints()
  local p = H.db and H.db.pos
  if p then bar:SetPoint(p.point, UIParent, p.rel or p.point, p.x, p.y)
  else bar:SetPoint("TOP", UIParent, "TOP", 0, -190) end
end

function H.BuildBar()
  if bar then return bar end
  bar = CreateFrame("Frame", "HeraldwiseBar", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  bar:SetSize(340, 56)
  bar:SetFrameStrata("MEDIUM")
  movable(bar); backdrop(bar)
  bar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local point, _, rel, x, y = self:GetPoint()
    if H.db and type(point) == "string" and H.num(x) and H.num(y) then
      H.db.pos = { point = point, rel = type(rel) == "string" and rel or point, x = x, y = y }
    end
  end)
  bar:Hide()
  tinsert(UISpecialFrames, "HeraldwiseBar")
  bar.head = bar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  bar.head:SetPoint("TOPLEFT", 10, -9); bar.head:SetWidth(300); bar.head:SetJustifyH("LEFT")
  bar.line = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  bar.line:SetPoint("TOPLEFT", 10, -28); bar.line:SetWidth(320); bar.line:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, bar, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() H.CloseBarByHand() end)
  bar.close = close
  bar:SetScript("OnMouseUp", function(_, btn) if btn == "RightButton" then H.ShowWindow() end end)
  bar:SetScript("OnHide", function()
    if bar.hiding then return end
    -- Esc counts as closing it by hand; Alt+Z (the whole UI hidden) does not
    local parentShown = not UIParent.IsShown or UIParent:IsShown()
    if parentShown then H.MarkClosed() end
  end)
  bar.elapsed = 0
  bar:SetScript("OnUpdate", function(self, el)
    self.elapsed = (self.elapsed or 0) + (H.num(el) or 0)
    if self.elapsed < 1 then return end
    self.elapsed = 0
    H.RenderBar()
  end)
  placeBar()
  return bar
end

function H.MarkClosed()
  local a = H.Next()
  if a then H.session.closedFor = H.AlertId(a, 0) end
end
function H.CloseBarByHand() H.MarkClosed(); H.HideBar() end
function H.BarShown() return bar ~= nil and bar:IsShown() and true or false end

function H.RenderBar(now)
  if not bar or not bar:IsShown() then return false end
  if not H.Next(now) or H.Paused() then H.HideBar(); return false end
  local head, line = H.BarText(now)
  bar.head:SetText(head)
  bar.line:SetText(line)
  return true
end

-- Shows the bar (force: the player asked). Returns true when shown.
function H.ShowBar(force)
  local db, s = H.db, H.session
  if not db or H.Paused() then return false end
  local a = H.Next()
  if not a then return false end
  if not force and not db.opts.bar then return false end
  if H.InCombat() then s.barAfterCombat = true; return false end
  if not force and H.Now() < (s.quietUntil or 0) then
    if not s.quietTimer and C_Timer and C_Timer.After then
      s.quietTimer = true
      C_Timer.After((s.quietUntil - H.Now()) + 0.5, function() s.quietTimer = nil; H.Changed("quietEnd") end)
    end
    return false
  end
  if not force and s.closedFor == H.AlertId(a, 0) then return false end
  if force then s.closedFor = nil end
  H.BuildBar()
  if not bar:IsShown() then bar:Show() end
  H.RenderBar()
  return true
end

function H.HideBar()
  if bar and bar:IsShown() then
    bar.hiding = true
    bar:Hide()
    bar.hiding = nil
  end
end

-- Window --------------------------------------------------------------------------------------------------------------------
function H.WindowText(now)
  now = now or H.Now()
  local out = {}
  local s = H.session
  -- announced turn-ins
  out[#out + 1] = WHITE .. "Announced turn-ins|r"
  local up = H.Upcoming(now)
  if #up == 0 then
    out[#out + 1] = GREY .. "   None. Turn-ins announced by Heraldwise users in your guild or group show up here.|r"
  end
  for _, a in ipairs(up) do
    local left = a.at - now
    out[#out + 1] = "   " .. (a.dropped and GREEN or H.SoonColor(left)) .. H.AnnLine(a, now) .. "|r " .. GREY .. "(" .. H.AnnSource(a) .. ")|r"
  end
  out[#out + 1] = ""
  -- heads
  local heads = H.MyHeads()
  if #heads > 0 then
    out[#out + 1] = WHITE .. "In your bags|r"
    for _, h in ipairs(heads) do
      out[#out + 1] = "   " .. GOLD .. h.name .. "|r: hand it to " .. h.npc .. " in " .. H.CityName(h.city) .. " (\"" .. h.quest .. "\")."
      out[#out + 1] = "   " .. GREY .. H.BuffName(h.buff) .. " then reaches your faction in all six capital cities, but only the players standing in one. " ..
        "Announce it first so your guild can get there.|r"
    end
    out[#out + 1] = ""
  end
  -- your buffs
  out[#out + 1] = WHITE .. "Your world buffs|r"
  local mine = H.MyBuffs()
  if not s.scanned then out[#out + 1] = GREY .. "   Not read yet.|r"
  elseif #mine == 0 then out[#out + 1] = GREY .. "   None right now.|r" end
  for _, b in ipairs(mine) do
    out[#out + 1] = "   " .. H.BuffName(b.key) .. "  " .. H.LeftColor(b.left) .. (b.left and (H.Mins(b.left) .. " left") or "time left unknown") .. "|r"
  end
  if #mine > 0 then
    out[#out + 1] = GREY .. "   In Forever every world buff ends when you die, and does nothing inside a raid (it is removed when you enter).|r"
  end
  local losses = H.me and H.me.losses or {}
  if #losses > 0 then
    local l = losses[#losses]
    out[#out + 1] = GREY .. "   Last lost: " .. H.BuffShort(l.buff) .. (l.why == "death" and " on death" or " entering a raid") ..
      (l.left and (" with " .. H.Mins(l.left) .. " left") or "") .. ", " .. H.Ago(now - l.at) .. ".|r"
  end
  out[#out + 1] = ""
  -- drops seen
  out[#out + 1] = WHITE .. "Drops seen|r " .. GREY .. "(from the buff landing on you" .. ((H.me and H.me.share) and ", and shared by guild and group" or "") .. ")|r"
  for _, l in ipairs(H.LastDrops()) do
    local d = l.last
    out[#out + 1] = "   " .. H.BuffShort(l.key) .. ": " .. (d and (H.Ago(now - d.at) .. (d.city and (" in " .. H.CityName(d.city)) or "") ..
      GREY .. " (" .. (d.src == "you" and "you were there" or ("from your " .. d.src)) .. ")|r") or (GREY .. "none yet|r"))
  end
  local recent = H.RecentDrops(8)
  if #recent > 1 then
    out[#out + 1] = GREY .. "   Earlier:|r"
    for i = 2, #recent do
      local d = recent[i]
      out[#out + 1] = GREY .. "     " .. H.BuffShort(d.buff) .. " " .. H.DateText(d.at) .. (d.city and (", " .. H.CityName(d.city)) or "") .. "|r"
    end
  end
  out[#out + 1] = GREY .. "   " .. H.CadenceLine(now) .. "|r"
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Heraldwise reads your own buffs and bags. It sends nothing to chat unless you click \"Tell guild\" or \"Tell group\".|r"
  return table.concat(out, "\n")
end

function H.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "HeraldwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(540, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "HeraldwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Heraldwise " .. GOLD .. "- world buffs in the capitals|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "HeraldwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 70)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(490, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(490); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  -- row 1: announce (you carry a head)
  ui.ann = {}
  local prev
  for i, m in ipairs({ 5, 10, 15 }) do
    local b = button(ui, "In " .. m .. " min", 80)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("BOTTOMLEFT", 12, 40) end
    b:SetScript("OnClick", function() H.Announce(m) end)
    ui.ann[i] = b
    prev = b
  end
  ui.cancel = button(ui, "Withdraw", 80)
  ui.cancel:SetPoint("LEFT", prev, "RIGHT", 6, 0)
  ui.cancel:SetScript("OnClick", function() H.CancelMine() end)
  -- row 2: chat on a click, the bar
  ui.guild = button(ui, "Tell guild", 90)
  ui.guild:SetPoint("BOTTOMLEFT", 12, 12)
  ui.guild:SetScript("OnClick", function() H.Post("guild") end)
  ui.group = button(ui, "Tell group", 90)
  ui.group:SetPoint("LEFT", ui.guild, "RIGHT", 6, 0)
  ui.group:SetScript("OnClick", function() H.Post("group") end)
  ui.bar = button(ui, "Show bar", 90)
  ui.bar:SetPoint("LEFT", ui.group, "RIGHT", 6, 0)
  ui.bar:SetScript("OnClick", function() H.ShowBar(true) end)
  ui:SetScript("OnShow", function() H.Render() end)
  ui.elapsed = 0
  ui:SetScript("OnUpdate", function(self, el)
    self.elapsed = (self.elapsed or 0) + (H.num(el) or 0)
    if self.elapsed < 1 then return end
    self.elapsed = 0
    if H.Next() then H.Render() end
  end)
  return ui
end

function H.IsShown() return ui ~= nil and ui:IsShown() and true or false end

function H.Render(now)
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(H.WindowText(now))
  local head = H.MyHeads()[1] ~= nil
  local mine = H.MyAnn() ~= nil
  for _, b in ipairs(ui.ann) do
    if head then b:Show() else b:Hide() end
    enable(b, head and not H.InCombat())
  end
  if mine or head then ui.cancel:Show() else ui.cancel:Hide() end
  enable(ui.cancel, mine)
  local any = H.Next() ~= nil
  enable(ui.guild, any and H.call(H.global("IsInGuild")) == true)
  enable(ui.group, any and H.GroupChannel() ~= nil)
  enable(ui.bar, any)
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function H.ShowWindow()
  if H.InCombat() and not H.IsShown() then H.say("after combat."); return false end
  H.BuildUI()
  if not ui:IsShown() then ui:Show() else H.Render() end
  return true
end

function H.Toggle()
  if H.IsShown() then ui:Hide(); return end
  H.ShowWindow()
end

-- Changes ---------------------------------------------------------------------------------------------------------------------
local listening = false
function H.InitUI()
  if listening then return end
  listening = true
  H.OnChange(function(what)
    local s = H.session
    if what == "paused" then
      if H.Paused() then
        H.HideBar()
        if ui then ui:Hide() end
      else
        H.ShowBar()
      end
      return
    end
    if what == "combat" then
      if not H.InCombat() then
        if s.barAfterCombat then s.barAfterCombat = nil; H.ShowBar() end
        H.Render()
      end
      return
    end
    if what == "ann" or what == "tick" or what == "quietEnd" or what == "remind" or what == "resume" then
      if not H.ShowBar() then H.RenderBar() end
      H.Render()
      return
    end
    if what == "opts" then
      if H.db and not H.db.opts.bar then H.HideBar() end
      H.Render()
      return
    end
    -- buffs, drops, heads, zone
    H.RenderBar()
    H.Render()
  end)
end
