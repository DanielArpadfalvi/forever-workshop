-- Fitwise windows: the small pre-pull notice and the gear window (/fitwise).
-- Every window has a close button and closes on Esc. Nothing opens in combat; closing the notice dismisses that notice
-- for a while (a hidden interface - Alt+Z - is not a dismissal).
local F = Fitwise
local bar, ui
local ROW_H = 16
local GREY, GOLD, WHITE, RED, GREEN, ORANGE, TEAL = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff6050", "|cff50e050", "|cffffa040", "|cff8fc96a"

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function button(parent, text, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 20); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function window(name, w, h, strata)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  f:SetFrameStrata(strata or "DIALOG")
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetClampedToScreen(true)
  backdrop(f)
  f:Hide()
  tinsert(UISpecialFrames, name)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10); f.title:SetWidth(w - 40); f.title:SetJustifyH("LEFT")
  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); f.close:SetPoint("TOPRIGHT", 0, 0)
  return f
end

local function shown(f) return f ~= nil and f.IsShown ~= nil and f:IsShown() and true or false end
local function hideQuietly(f) if shown(f) then F.quietHide = true; f:Hide(); F.quietHide = nil end end

-- The notice -----------------------------------------------------------------------------------------------------------
function F.NoticeText(n)
  local out = {}
  if #n.fits > 0 then
    out[#out + 1] = GREEN .. "In your bags, fits now:|r"
    for _, p in ipairs(n.fits) do out[#out + 1] = "  " .. (p.link or "?") .. GREY .. " - " .. F.CondText(p.parse) .. "|r" end
  end
  if #n.wasted > 0 then
    out[#out + 1] = ORANGE .. "Worn, its bonus does nothing against this target:|r"
    for _, p in ipairs(n.wasted) do out[#out + 1] = "  " .. (p.link or "?") .. GREY .. " - " .. F.CondText(p.parse) .. "|r" end
  end
  return table.concat(out, "\n")
end

function F.BuildBar()
  if bar then return bar end
  bar = window("FitwiseNotice", 330, 90, "MEDIUM")
  bar:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    if F.db and self.GetPoint then
      local point, _, rel, x, y = self:GetPoint()
      if type(point) == "string" and type(x) == "number" and type(y) == "number" then
        F.db.pos = { point = point, rel = type(rel) == "string" and rel or point, x = x, y = y }
      end
    end
  end)
  bar.text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  bar.text:SetPoint("TOPLEFT", 12, -30); bar.text:SetWidth(306); bar.text:SetJustifyH("LEFT"); bar.text:SetJustifyV("TOP")
  -- X or Esc: this notice stays away for a while. Alt+Z hides UIParent: the frame still counts as shown then.
  bar:SetScript("OnHide", function(self)
    if F.quietHide then return end
    if self.IsShown and self:IsShown() then return end
    F.Dismiss()
  end)
  return bar
end

function F.ShowNotice(n)
  if not n or F.Paused() or F.InCombat() then return false end
  F.BuildBar()
  bar:ClearAllPoints()
  local pos = F.db and F.db.pos
  if pos then bar:SetPoint(pos.point, UIParent, pos.rel, pos.x, pos.y) else bar:SetPoint("TOP", UIParent, "TOP", 0, -180) end
  bar.notice = n
  bar.title:SetText("Fitwise: " .. WHITE .. n.title .. "|r")
  bar.text:SetText(F.NoticeText(n))
  local h = (bar.text.GetStringHeight and tonumber(bar.text:GetStringHeight())) or 60
  bar:SetHeight(math.max(70, h + 44))
  bar:Show()
  return true
end

function F.HideNotice() hideQuietly(bar) end
function F.NoticeShown() return shown(bar) end

-- The gear window -------------------------------------------------------------------------------------------------------
local VERDICT_COLOR = { fetch = GREEN, bank = ORANGE, rare = ORANGE, keep = WHITE, info = WHITE, nodata = GREY, unknown = GREY }
local WHERE = { worn = "worn", bags = "bags", bank = "bank" }

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(260, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(256); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self)
    if self.uid and self.uid ~= ui.selected then ui.selected = self.uid; F.Refresh() end
  end)
  ui.rows[i] = r
  return r
end

local function uidOf(p) return (p.where or "?") .. ":" .. (F.CopyKey(p.link) or tostring(p.id)) .. ":" .. tostring(p.bag) .. ":" .. tostring(p.slot) end
F.UidOf = uidOf

function F.PieceView(p)
  local out = { (p.link or "?") .. GREY .. "  (" .. (WHERE[p.where] or p.where) .. ")|r", "" }
  out[#out + 1] = TEAL .. "Condition:|r " .. F.CondText(p.parse)
  for _, t in ipairs(p.parse.texts) do out[#out + 1] = GREY .. "  \"" .. t .. "\"|r" end
  for _, t in ipairs(p.parse.other) do out[#out + 1] = GREY .. "  \"" .. t .. "\" (not checked)|r" end
  out[#out + 1] = ""
  local now = p.fits == "fits" and (GREEN .. "fits right now|r") or (p.fits == "unknown" and (ORANGE .. "can't tell here|r"))
    or (p.fits == "idle" and (GREY .. "needs a target to tell|r")) or (GREY .. "does not fit here|r")
  out[#out + 1] = TEAL .. "Now:|r " .. now
  out[#out + 1] = TEAL .. "Your fights:|r " .. (VERDICT_COLOR[p.verdict.code] or WHITE) .. p.verdict.text .. "|r"
  if p.parse.unusable then out[#out + 1] = RED .. "You can't use it yet (red text on its tooltip).|r" end
  if p.where == "bank" and F.me and F.me.bankAt then out[#out + 1] = GREY .. "Bank as of your last visit.|r" end
  if p.ignored then out[#out + 1] = ""; out[#out + 1] = ORANGE .. "Left out of notices on this character.|r" end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Fitwise only reads: it never equips, moves or sells anything.|r"
  return table.concat(out, "\n")
end

function F.Refresh()
  if not shown(ui) or F.InCombat() then return end
  local ctx = F.Context()
  local list = F.Collection(ctx)
  local found = false
  for _, p in ipairs(list) do if uidOf(p) == ui.selected then found = true end end
  if not found then ui.selected = list[1] and uidOf(list[1]) or nil end
  local y = 0
  for i, p in ipairs(list) do
    local row = getRow(i)
    row.uid = uidOf(p)
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    local mark = row.uid == ui.selected and (GOLD .. "> |r") or ""
    local tag = p.fits == "fits" and (GREEN .. " fits|r") or ""
    local code = p.verdict.code
    if code == "bank" then tag = tag .. ORANGE .. " bank it|r"
    elseif code == "fetch" then tag = tag .. GREEN .. " fetch|r"
    elseif code == "rare" then tag = tag .. ORANGE .. " rarely|r" end
    row.text:SetText(mark .. (p.ignored and GREY or WHITE) .. (F.NameOf(p.link) or "?"):sub(1, 28) .. "|r " .. GREY .. (WHERE[p.where] or "") .. "|r" .. tag)
    row:Show()
  end
  for j = #list + 1, #ui.rows do ui.rows[j]:Hide(); ui.rows[j].uid = nil end
  ui.list:SetHeight(math.max(1, y))
  local head = F.StatusLine()
  if ctx.target and ctx.target.attackable then head = head .. " - target: " .. (ctx.target.typeLabel or "?") end
  ui.header:SetText(GREY .. head .. "|r")
  local cur
  for _, p in ipairs(list) do if uidOf(p) == ui.selected then cur = p end end
  ui.current = cur
  ui.detail:SetText(cur and F.PieceView(cur) or (GREY .. "No conditional gear on this character yet. Worn gear and bags are "
    .. "read now, the bank when you open it. A piece counts when its own tooltip names a creature type, a race or a zone.|r"))
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and tonumber(ui.detail:GetStringHeight()) or 300) + 10))
  if cur and cur.id then ui.ignore:Enable(); ui.ignore:SetText(cur.ignored and "Include again" or "Leave out")
  else ui.ignore:Disable() end
end

function F.BuildUI()
  if ui then return ui end
  ui = window("FitwiseFrame", 700, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui.title:SetText("Fitwise")
  ui.rows = {}
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 80, -12); ui.header:SetWidth(580); ui.header:SetJustifyH("LEFT")
  local scroll = CreateFrame("ScrollFrame", "FitwiseListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(260, 330)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(260, 1)
  scroll:SetScrollChild(ui.list)
  local dscroll = CreateFrame("ScrollFrame", "FitwiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 300, -40); dscroll:SetSize(370, 330)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(370, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(364); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")
  ui.ignore = button(ui, "Leave out", 110, function()
    local cur = ui.current
    if not cur or not cur.id or not F.me then return end
    F.SetIgnored(cur.id, not cur.ignored)
    F.Schedule()
    F.Refresh()
  end)
  ui.ignore:SetPoint("BOTTOMLEFT", 12, 12)
  ui.scan = button(ui, "Read again", 100, function() F.Slash("scan") end)
  ui.scan:SetPoint("LEFT", ui.ignore, "RIGHT", 4, 0)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.scan, "RIGHT", 10, 0); help:SetWidth(440); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "Fights are counted at the start of combat (target and place). Kept on this computer only.|r")
  ui:SetScript("OnShow", F.Refresh)
  return ui
end

function F.Show()
  if F.Paused() then F.say("paused - /fitwise on to resume"); return end
  if F.InCombat() then F.say("the window opens after combat."); return end
  F.BuildUI()
  ui:Show(); F.Refresh()
end

function F.Toggle()
  if shown(ui) then ui:Hide() else F.Show() end
end

function F.HideAll()
  hideQuietly(bar)
  if ui then ui:Hide() end
end

-- A fight: both windows step aside. The notice comes back after combat if it still applies.
function F.HideForCombat()
  hideQuietly(bar)
  if ui then ui:Hide() end
end

function F.Render()
  if not F.me then return end
  if F.Paused() then F.HideAll(); return end
  F.Refresh()
end
