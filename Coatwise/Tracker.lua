-- Coatwise tracker: a small movable panel with one row per weapon hand: the weapon's icon, a bar for the time
-- left, the time and the charges. Green while fine, yellow under 3 minutes or at 5 charges, red for a while after
-- a coating wore off. Shown only while something is coated unless /coat show always. Display only: it never
-- applies a coating, never clicks anything and never sends anything.
local C = Coatwise

C.GONE_FOR = 600        -- seconds a "wore off" row stays up in auto mode
C.ROW_H = 18
C.WIDTH = 150

local HANDS = { "main", "off" }
local SLOT = { main = 16, off = 17 }
local LABEL = { main = "Main", off = "Off" }
local COLOR = { ok = { 0.25, 0.8, 0.3 }, soon = { 0.95, 0.75, 0.15 }, gone = { 0.85, 0.2, 0.15 }, none = { 0.4, 0.4, 0.4 } }
C.COLOR = COLOR

local view = { main = {}, off = {} }    -- per hand: full (longest time seen since applied), left, goneAt
local last, lastAt                      -- last readable C.Read() result and when it was read

local function clock() return (GetTime and GetTime()) or 0 end

-- Short time for the tracker: "24m" from 10 minutes up, "9:05" below.
function C.Short(s)
  s = math.max(0, math.floor(s or 0))
  if s >= 600 then return math.floor(s / 60) .. "m" end
  return string.format("%d:%02d", math.floor(s / 60), s % 60)
end

-- What one row shows: nil (no row) or { state, text, frac }.
function C.RowInfo(hand, cur, mode, t)
  local v = view[hand]
  if cur and cur.has then
    if not v.full or v.left == nil or cur.left > v.left + 30 then v.full = cur.left end
    if cur.left > v.full then v.full = cur.left end
    v.left, v.goneAt = cur.left, nil
    local low = cur.charges > 0 and cur.charges <= C.LOW_CHARGES
    local stateName = ((cur.left > 0 and cur.left < C.SOON) or low) and "soon" or "ok"
    local text = cur.left > 0 and C.Short(cur.left) or ""
    if cur.charges > 0 then text = text .. (text ~= "" and "  " or "") .. cur.charges .. "x" end
    local frac = (v.full and v.full > 0) and math.min(1, cur.left / v.full) or 1
    return { state = stateName, text = text, frac = frac }
  end
  if cur and v.left ~= nil then v.goneAt = v.goneAt or t end
  v.full, v.left = nil, nil
  if v.goneAt and t - v.goneAt < C.GONE_FOR then return { state = "gone", text = "wore off", frac = 0 } end
  if mode == "always" then return { state = "none", text = "none", frac = 0 } end
  return nil
end

-- Rows to show for a reading (nil reading = keep the last one) and the current mode.
function C.Rows(now, mode, t)
  local out = {}
  for _, hand in ipairs(HANDS) do
    local info = C.RowInfo(hand, now and now[hand], mode, t)
    if info then info.hand = hand; out[#out + 1] = info end
  end
  return out
end

function C.ApplyLayout()
  local f = C.tracker
  if not f then return end
  if f.SetScale then f:SetScale(C.db.scale or 1) end
  f:ClearAllPoints()
  local p = C.db.pos
  if p and p[1] then f:SetPoint(p[1], UIParent, p[2] or p[1], p[3] or 0, p[4] or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, -180) end
end

local function makeRow(f, i)
  local r = CreateFrame("StatusBar", nil, f)
  r:SetSize(C.WIDTH - C.ROW_H - 2, C.ROW_H - 2)
  r:SetPoint("TOPLEFT", f, "TOPLEFT", C.ROW_H + 1, -1 - (i - 1) * C.ROW_H)
  r:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
  r:SetMinMaxValues(0, 1)
  r.bg = r:CreateTexture(nil, "BACKGROUND")
  r.bg:SetAllPoints(r)
  r.bg:SetColorTexture(0, 0, 0, 0.55)
  r.icon = f:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(C.ROW_H - 2, C.ROW_H - 2)
  r.icon:SetPoint("RIGHT", r, "LEFT", -1, 0)
  r.label = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.label:SetPoint("LEFT", r, "LEFT", 4, 0)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  return r
end

function C.CreateTracker()
  if C.tracker or not CreateFrame or not UIParent then return end
  local f = CreateFrame("Frame", "CoatwiseTracker", UIParent)
  C.tracker = f
  f:SetSize(C.WIDTH, C.ROW_H * 2)
  f:SetFrameStrata("MEDIUM")
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) if not C.db.locked then self:StartMoving() end end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if self.SetUserPlaced then self:SetUserPlaced(false) end   -- Coatwise keeps the position itself
    local point, _, rel, x, y = self:GetPoint()
    if point then C.db.pos = { point, rel or point, math.floor((x or 0) + 0.5), math.floor((y or 0) + 0.5) } end
  end)
  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.hint:SetPoint("BOTTOM", f, "TOP", 0, 2)
  f.hint:SetText("Coatwise: drag, then " .. (C.CMD or "/coatwise") .. " lock")
  f.rows = { makeRow(f, 1), makeRow(f, 2) }
  -- small close button: hides the tracker until /coat show (remembered)
  local x = CreateFrame("Button", "CoatwiseTrackerClose", f)
  f.close = x
  x:SetSize(14, 14)
  x:SetPoint("BOTTOMLEFT", f, "TOPRIGHT", -2, -6)
  x:SetNormalFontObject("GameFontHighlightSmall")
  x:SetText("x")
  x:SetScript("OnClick", function()
    C.db.show = "off"; C.db.locked = true
    C.Refresh()
    C.print("Tracker hidden. " .. (C.CMD or "/coatwise") .. " show brings it back.")
  end)
  local acc = 0
  f.onUpdate = function(_, elapsed)
    acc = acc + (elapsed or 0)
    if acc >= 0.5 then acc = 0; C.Refresh() end
  end
  C.SetTicking(not C.IsPaused())
  C.ApplyLayout()
  f:Hide()
end

-- Starts or stops the tracker's OnUpdate (stopped while paused).
function C.SetTicking(on)
  local f = C.tracker
  if f then f:SetScript("OnUpdate", on and f.onUpdate or nil) end
end

-- Redraws the tracker. `now` is a fresh reading when the caller has one; otherwise it reads again.
function C.Refresh(now)
  local f = C.tracker
  if not f or not C.db then return end
  if C.IsPaused() then f:Hide(); return end
  if now == nil then now = C.Read() end
  local t = clock()
  if now then last, lastAt = now, t
  elseif last then
    -- Nothing readable (hidden values in combat): count the last reading down instead of freezing it.
    local gone = t - (lastAt or t)
    now = {}
    for _, hand in ipairs(HANDS) do
      local h = last[hand]
      local left = h.left > 0 and math.max(0, h.left - gone) or 0
      now[hand] = { has = h.has and (h.left == 0 or left > 0), left = left, charges = h.charges }
    end
  end
  local mode = C.db.show or "auto"
  local unlocked = not C.db.locked
  local rows = (mode == "off" and not unlocked) and {} or C.Rows(now, unlocked and "always" or mode, t)
  f:EnableMouse(unlocked)
  f.hint:SetShown(unlocked)
  for i, r in ipairs(f.rows) do
    local info = rows[i]
    if info then
      local c = COLOR[info.state]
      r:SetValue(info.frac)
      r:SetStatusBarColor(c[1], c[2], c[3])
      r.label:SetText(LABEL[info.hand])
      r.text:SetText(info.text)
      r.icon:SetTexture((GetInventoryItemTexture and GetInventoryItemTexture("player", SLOT[info.hand])) or 134400)
      r:Show(); r.icon:Show()
    else
      r:Hide(); r.icon:Hide()
    end
  end
  f.shownRows = #rows
  if #rows > 0 then f:SetHeight(C.ROW_H * #rows); f:Show() else f:Hide() end
end
