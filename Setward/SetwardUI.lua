-- Setward windows: the "set bonus lost" card (Swap back / Keep) and the set window (/setward).
-- Every window has a close button and closes on Esc. Nothing opens by itself in combat; closing the card dismisses it.
local S = Setward
local card, ui
local ROW_H = 16
local GREY, GOLD, WHITE, RED, GREEN, ORANGE, TEAL = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff6050", "|cff50e050", "|cffffa040", "|cff70c0a0"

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

local function button(parent, text, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 20); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function window(name, w, h)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  f:SetFrameStrata("DIALOG")
  movable(f); backdrop(f)
  f:Hide()
  tinsert(UISpecialFrames, name)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10); f.title:SetWidth(w - 40); f.title:SetJustifyH("LEFT")
  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); f.close:SetPoint("TOPRIGHT", 0, 0)
  return f
end

local function shown(f) return f ~= nil and f.IsShown ~= nil and f:IsShown() and true or false end
local function hideQuietly(f) if shown(f) then S.quietHide = true; f:Hide(); S.quietHide = nil end end

function S.Sound()
  if S.db and S.db.opts.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
end

-- The card -----------------------------------------------------------------------------------------------------------------
function S.AlertText(a)
  local out = {}
  if a.slot then
    local o, n = a.old[a.slot], a.new[a.slot]
    out[#out + 1] = WHITE .. ((n and n.link) or "Nothing") .. "|r" .. GREY .. " in " .. S.SlotName(a.slot) .. " replaced|r "
      .. WHITE .. ((o and o.link) or "an empty slot") .. "|r" .. GREY .. ".|r"
  else
    local names = {}
    for _, s in ipairs(a.changed or {}) do names[#names + 1] = S.SlotName(s) end
    out[#out + 1] = GREY .. "Changed at once: " .. table.concat(names, ", ") .. ".|r"
  end
  out[#out + 1] = ""
  for _, d in ipairs(a.diffs) do
    out[#out + 1] = GOLD .. d.name .. "|r " .. GREY .. "(" .. d.from .. " -> " .. d.to .. " pieces)|r"
    for _, b in ipairs(d.lost) do out[#out + 1] = RED .. "  lost " .. S.BonusLabel(b) .. "|r" end
    for _, b in ipairs(d.maybe) do out[#out + 1] = ORANGE .. "  maybe lost " .. S.BonusLabel(b) .. "|r" end
  end
  if a.slot and not a.sample and not S.CanSwapBack(a) then
    out[#out + 1] = ""
    out[#out + 1] = GREY .. "The old piece is not in your bags any more, so it can't be swapped back.|r"
  end
  return table.concat(out, "\n")
end

function S.BuildCard()
  if card then return card end
  card = window("SetwardAlert", 360, 150)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.text:SetPoint("TOPLEFT", 12, -32); card.text:SetWidth(336); card.text:SetJustifyH("LEFT"); card.text:SetJustifyV("TOP")
  card.back = button(card, "Swap back", 100, function()
    local a = card.alert
    if a and a.sample then S.say("sample: Swap back puts the old piece on again (out of combat).") return end
    if a then S.SwapBack(a) end
    S.UpdateCard()
  end)
  card.back:SetPoint("BOTTOMLEFT", 10, 10)
  card.keep = button(card, "Keep", 70, function()
    local a = card.alert
    if a and not a.sample then S.Keep(a) end
    hideQuietly(card)
  end)
  card.keep:SetPoint("LEFT", card.back, "RIGHT", 4, 0)
  card.sets = button(card, "My sets", 80, function() S.Show() end)
  card.sets:SetPoint("LEFT", card.keep, "RIGHT", 4, 0)
  -- closing the card (X, Esc) is the same as Keep: the swap is not offered again
  card:SetScript("OnHide", function()
    -- still "shown" means the whole UI was hidden (Alt+Z, a cinematic): not an answer, the card comes back with it
    if card:IsShown() then return end
    local a = card.alert
    card.alert = nil
    if not S.quietHide and a and not a.sample then S.Keep(a) end
  end)
  return card
end

function S.UpdateCard()
  if not shown(card) then return end
  local a = card.alert
  if not a or (not a.sample and a ~= S.session.alert) then hideQuietly(card); return end
  card.title:SetText("Setward: " .. RED .. "set bonus lost|r" .. (a.sample and (GREY .. " (sample)|r") or ""))
  card.text:SetText(S.AlertText(a))
  if a.sample or (a.slot and S.CanSwapBack(a) and not a.swapping) then card.back:Enable() else card.back:Disable() end
  local h = (card.text.GetStringHeight and tonumber(card.text:GetStringHeight())) or 80
  card:SetHeight(math.max(130, h + 76))
end

function S.ShowAlert(a)
  if not a or S.Paused() or S.InCombat() then return false end
  S.BuildCard()
  if card.alert ~= a then hideQuietly(card) end
  card:ClearAllPoints()
  local cf = _G.CharacterFrame
  if shown(cf) then card:SetPoint("TOPLEFT", cf, "TOPRIGHT", 4, -20) else card:SetPoint("TOP", UIParent, "TOP", 0, -140) end
  card.alert = a
  card:Show()
  card.alert = a   -- OnShow scripts must not clear it
  S.UpdateCard()
  return true
end

function S.HideAlert() hideQuietly(card) end

-- The set window ---------------------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(230, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(226); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self)
    if self.key and self.key ~= ui.selectedKey then ui.selectedKey = self.key; S.Refresh() end
  end)
  ui.rows[i] = r
  return r
end

local function bonusRow(x)
  if x.state == "yes" then return GREEN .. "on  " .. S.BonusLabel(x.b) .. "|r" end
  if x.state == "maybe" then return ORANGE .. "?   " .. S.BonusLabel(x.b) .. "|r" end
  return GREY .. "off " .. S.BonusLabel(x.b) .. "|r"
end

function S.SetView(s)
  local out = { GOLD .. s.name .. "|r  " .. GREY .. s.worn .. (s.total and ("/" .. s.total) or "") .. " worn|r", "" }
  if #s.bonuses == 0 then
    out[#out + 1] = GREY .. "Bonuses not read yet: hover one of its pieces, or wear one. Setward reads them from the game's tooltip.|r"
  else
    for _, x in ipairs(s.bonuses) do out[#out + 1] = bonusRow(x) end
  end
  if s.best then
    local p, o = s.best.piece, s.best.option
    out[#out + 1] = ""
    local what = {}
    local lines = S.DiffLines(o.diffs)
    for _, l in ipairs(lines) do what[#what + 1] = l.text end
    out[#out + 1] = TEAL .. "Best piece in your bags:|r " .. (p.link or ("item " .. p.id)) .. GREY .. " in " .. S.SlotName(o.target) .. "|r"
    out[#out + 1] = (#what > 0 and table.concat(what, "\n") or (GREY .. "no set bonus changes|r"))
  end
  if #s.bag > 0 then
    out[#out + 1] = ""
    out[#out + 1] = TEAL .. "In your bags:|r"
    for _, p in ipairs(s.bag) do out[#out + 1] = "  " .. (p.link or ("item " .. p.id)) end
  end
  if #s.bank > 0 then
    out[#out + 1] = ""
    out[#out + 1] = TEAL .. "In your bank|r " .. GREY .. "(as of your last visit):|r"
    for _, p in ipairs(s.bank) do out[#out + 1] = "  " .. (p.link or ("item " .. p.id)) end
  end
  if #s.missing > 0 then
    out[#out + 1] = ""
    out[#out + 1] = TEAL .. "Not on this character:|r " .. GREY .. table.concat(s.missing, ", ") .. "|r"
  end
  if s.ignored then
    out[#out + 1] = ""
    out[#out + 1] = ORANGE .. "No alerts for this set on this character (Alerts button to turn them on).|r"
  end
  return table.concat(out, "\n")
end

function S.Refresh()
  if not shown(ui) then return end
  local list = S.Collection()
  ui.list_ = list
  local found = false
  for _, s in ipairs(list) do if s.key == ui.selectedKey then found = true end end
  if not found then ui.selectedKey = list[1] and list[1].key or nil end
  local y = 0
  for i, s in ipairs(list) do
    local row = getRow(i)
    row.key = s.key
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    local mark = s.key == ui.selectedKey and (GOLD .. "> |r") or ""
    local on = 0
    for _, x in ipairs(s.bonuses) do if x.state == "yes" then on = on + 1 end end
    row.text:SetText(mark .. (s.worn > 0 and WHITE or GREY) .. s.name:sub(1, 30) .. "|r " .. GREY .. s.worn
      .. (s.total and ("/" .. s.total) or "") .. (on > 0 and (" " .. GREEN .. "+" .. on .. "|r") or "") .. "|r")
    row:Show()
  end
  for j = #list + 1, #ui.rows do ui.rows[j]:Hide(); ui.rows[j].key = nil end
  ui.list:SetHeight(math.max(1, y))
  ui.header:SetText(GREY .. S.StatusLine() .. "|r")
  local cur
  for _, s in ipairs(list) do if s.key == ui.selectedKey then cur = s end end
  ui.current = cur
  ui.detail:SetText(cur and S.SetView(cur) or (GREY .. "No set pieces on this character yet. Bags and worn gear are read now; "
    .. "the bank when you open it. Set bonuses are read from the game's tooltips.|r"))
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and tonumber(ui.detail:GetStringHeight()) or 300) + 10))
  local best = cur and cur.best
  if best and best.gained > 0 and not S.InCombat() then
    ui.wear:SetText(best.lost > 0 and "Wear (costs a bonus)" or "Wear best piece"); ui.wear:Enable()
  else ui.wear:SetText("Wear best piece"); ui.wear:Disable() end
  if cur then
    ui.ignore:SetText(cur.ignored and "Alerts: off" or "Alerts: on"); ui.ignore:Enable()
  else ui.ignore:Disable() end
end

function S.BuildUI()
  if ui then return ui end
  ui = window("SetwardFrame", 680, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui.title:SetText("Setward")
  ui.rows = {}
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 80, -12); ui.header:SetWidth(560); ui.header:SetJustifyH("LEFT")
  local scroll = CreateFrame("ScrollFrame", "SetwardListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -40); scroll:SetSize(230, 330)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(230, 1)
  scroll:SetScrollChild(ui.list)
  local dscroll = CreateFrame("ScrollFrame", "SetwardDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 270, -40); dscroll:SetSize(380, 330)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(380, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(374); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")
  ui.wear = button(ui, "Wear best piece", 150, function()
    local cur = ui.current
    local best = cur and cur.best
    if best then S.Wear(best.piece, best.option.target) end
    S.Refresh()
  end)
  ui.wear:SetPoint("BOTTOMLEFT", 12, 12)
  ui.ignore = button(ui, "Alerts: on", 100, function()
    local cur = ui.current
    if not cur then return end
    S.me.ignore[cur.key] = (not cur.ignored) or nil
    S.Refresh()
  end)
  ui.ignore:SetPoint("LEFT", ui.wear, "RIGHT", 4, 0)
  ui.learn = button(ui, "Read again", 90, function() S.Slash("learn") end)
  ui.learn:SetPoint("LEFT", ui.ignore, "RIGHT", 4, 0)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.learn, "RIGHT", 10, 0); help:SetWidth(300); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "on = active, ? = not sure yet, off = needs more pieces. Kept on this computer only.|r")
  ui:SetScript("OnShow", S.Refresh)
  return ui
end

function S.Show()
  if S.Paused() then S.say("paused - /setward on to resume"); return end
  if S.InCombat() then S.say("the window opens after combat."); return end
  S.BuildUI()
  ui:Show(); S.Refresh()
end

function S.Toggle()
  S.BuildUI()
  if ui:IsShown() then ui:Hide() else S.Show() end
end

-- Everything ---------------------------------------------------------------------------------------------------------------
function S.HideAll()
  hideQuietly(card)
  if ui then ui:Hide() end
end

-- A fight: the card steps aside (it comes back after combat if the bonus is still lost); the set window closes.
function S.HideForCombat()
  if shown(card) and card.alert and not card.alert.sample then S.session.pendingAlert = true end
  hideQuietly(card)
  if ui then ui:Hide() end
end

function S.Render()
  if not S.me then return end
  if S.Paused() then S.HideAll(); return end
  if shown(card) then
    local a = card.alert
    if a and not a.sample and a == S.session.alert and S.Expired(a) then S.ClearAlert("expired")
    elseif a and not a.sample and a ~= S.session.alert then hideQuietly(card)
    else S.UpdateCard() end
  end
  if not S.InCombat() then S.Refresh() end
end
