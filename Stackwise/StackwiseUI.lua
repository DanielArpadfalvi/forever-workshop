-- Stackwise window (/stk): your consumable buffs and which of them count, every consumable in your bags with a verdict,
-- a Use button for the selected one (a secure item button: a real click, out of combat), Share, and the last receipts.
-- It has a close button, closes on Esc, never opens by itself and closes when a fight starts.
local S = Stackwise
local ui
local ROW_H = 16
local GREY, GOLD, WHITE, RED, GREEN, ORANGE, BLUE = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff6050", "|cff50e050", "|cffffa040", "|cff8fb3ff"
local KIND_COLOR = { adds = GREEN, partly = ORANGE, wasted = RED, maybe = ORANGE, replaces = ORANGE, refresh = BLUE,
  unknown = GREY, cooldown = ORANGE, ready = GREEN, loading = GREY }
local KIND_WORD = { adds = "adds", partly = "partly", wasted = "wasted", maybe = "maybe", replaces = "replaces",
  refresh = "refresh", unknown = "?", cooldown = "cooldown", ready = "ready" }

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

local function shown(f) return f ~= nil and f.IsShown ~= nil and f:IsShown() and true or false end

function S.Sound()
  if S.db and S.db.opts.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
end

-- Rows ------------------------------------------------------------------------------------------------------------------------
local function rowKind(r)
  if r.loading then return "loading" end
  if r.v.kind == "cooldown" and not (r.cd and r.cd > 0) then return "ready" end
  return r.v.kind
end
S.RowKind = rowKind

function S.RowText(r, selected)
  local kind = rowKind(r)
  local mark = selected and (GOLD .. "> |r") or ""
  local word = r.loading and "reading..." or KIND_WORD[kind] or kind
  return mark .. WHITE .. (r.name or "?"):sub(1, 26) .. "|r " .. GREY .. "x" .. (r.count or 1) .. "|r  " .. (KIND_COLOR[kind] or GREY) .. word .. "|r"
end

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(250, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(246); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self)
    if self.key and self.key ~= ui.selectedKey then ui.selectedKey = self.key; S.Refresh() end
  end)
  ui.rows[i] = r
  return r
end

function S.DetailText(r)
  if not r then
    return GREY .. "No consumables in your bags. Elixirs, flasks, buff food, scrolls, jujus, potions and the like show up here.|r"
  end
  local out = { (r.link or r.name) .. GREY .. "  x" .. (r.count or 1) .. "|r", "" }
  if r.loading then
    out[#out + 1] = GREY .. "The game has not sent this item's details yet; it is read again in a moment. Not judged until then.|r"
    return table.concat(out, "\n")
  end
  if r.c.stats then out[#out + 1] = GREY .. "Effect: " .. S.EffectText(r.c.stats) .. "|r" end
  out[#out + 1] = GREY .. "Kind: " .. S.CATS[r.c.cat].label .. "|r"
  out[#out + 1] = ""
  for _, l in ipairs(S.VerdictLines(r.c, r.v, r.cd)) do out[#out + 1] = (KIND_COLOR[l.kind] or GREY) .. l.text .. "|r" end
  return table.concat(out, "\n")
end

function S.BuffText()
  local lines = S.SummaryLines()
  for i, l in ipairs(lines) do
    if l:find("WASTED", 1, true) then lines[i] = RED .. l .. "|r"
    elseif l:find(" - partly:", 1, true) then lines[i] = ORANGE .. l .. "|r"
    else lines[i] = WHITE .. l .. "|r" end
  end
  return table.concat(lines, "\n")
end

function S.ReceiptText()
  local me = S.me
  if not me or #me.log == 0 then return GREY .. "No uses recorded yet. Use a consumable out of combat: Stackwise writes what it did.|r" end
  local out = {}
  for i = 1, math.min(3, #me.log) do
    local e = me.log[i]
    out[#out + 1] = GREY .. ((date and date("%H:%M", e.at)) or "") .. "|r " .. tostring(e.name or e.item) .. ": " .. tostring(e.text)
  end
  return table.concat(out, "\n")
end

-- The Use button --------------------------------------------------------------------------------------------------------------
-- Points the secure item button at the selected row's bag slot (out of combat only; the game forbids it in combat).
function S.ConfigureUse(r)
  if not ui or not ui.use then return false end
  if S.InCombat() then return false end
  local usable = r and not r.loading and r.c and not (r.v.kind == "cooldown" and r.cd and r.cd > 0)
  local bag, slot
  if usable then bag, slot = S.Locate(r) end
  if bag then
    ui.use:SetAttribute("type", "item")
    ui.use:SetAttribute("item", bag .. " " .. slot)
    ui.use.row, ui.use.bag, ui.use.slot = r, bag, slot
    ui.use:Enable()
  else
    ui.use:SetAttribute("type", nil)
    ui.use:SetAttribute("item", nil)
    ui.use.row, ui.use.bag, ui.use.slot = nil, nil, nil
    ui.use:Disable()
  end
  return bag ~= nil
end

-- Right before the click is handled: the slot must still hold exactly that item (same link), or nothing is used.
function S.UsePreClick(btn)
  if S.InCombat() or S.Paused() then return end
  local r = btn.row
  if not r then btn:SetAttribute("type", nil); return end
  -- The button takes both the down and the up event, and PreClick runs for each; the item used on the first one
  -- is locked (or gone, if it was the last) by the second. That is not "not in your bags".
  local t = S.Now()
  local bag, slot = S.Locate({ id = r.id, link = r.link, bag = btn.bag, slot = btn.slot }, true)
  if not bag then bag, slot = S.Locate(r) end
  if bag then btn.okAt = t end
  if not bag and btn.okAt and t - btn.okAt < 1 and btn.bag and not S.ItemAt(btn.bag, btn.slot) then
    btn:SetAttribute("type", nil)
    btn.okAt = nil
    return
  end
  if not bag then
    btn:SetAttribute("type", nil)
    S.say((r.link or r.name) .. " is not in your bags any more; nothing was used.")
    btn.stale = true   -- the list is read again after this click (PostClick), never before the click is handled
    return
  end
  if bag ~= btn.bag or slot ~= btn.slot then
    btn:SetAttribute("item", bag .. " " .. slot)
    btn.bag, btn.slot = bag, slot
  end
end

function S.UsePostClick(btn)
  if btn.stale then btn.stale = nil; S.Refresh() end
end

-- Window ------------------------------------------------------------------------------------------------------------------------
function S.Refresh()
  if not shown(ui) or S.InCombat() then return end
  local auras = S.ReadAuras()
  local rows = S.ScanBags(auras)
  ui.data = rows
  local found
  for _, r in ipairs(rows) do if r.key == ui.selectedKey then found = r end end
  if not found then ui.selectedKey = rows[1] and rows[1].key or nil; found = rows[1] end
  ui.current = found
  local y = 0
  for i, r in ipairs(rows) do
    local row = getRow(i)
    row.key = r.key
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    row.text:SetText(S.RowText(r, r.key == ui.selectedKey))
    row:Show()
  end
  for j = #rows + 1, #ui.rows do ui.rows[j]:Hide(); ui.rows[j].key = nil end
  ui.list:SetHeight(math.max(1, y))
  ui.header:SetText(GREY .. S.StatusLine() .. "|r")
  ui.buffs:SetText(S.BuffText())
  ui.detail:SetText(S.DetailText(found))
  ui.receipts:SetText(S.ReceiptText())
  S.ConfigureUse(found)
end

function S.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "StackwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(640, 460)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "StackwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10); ui.title:SetText("Stackwise")
  ui.close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); ui.close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 90, -12); ui.header:SetWidth(510); ui.header:SetJustifyH("LEFT")
  ui.rows = {}

  local onYou = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  onYou:SetPoint("TOPLEFT", 12, -34); onYou:SetText("On you now")
  ui.buffs = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.buffs:SetPoint("TOPLEFT", 12, -48); ui.buffs:SetWidth(612); ui.buffs:SetJustifyH("LEFT"); ui.buffs:SetJustifyV("TOP")
  ui.buffs:SetHeight(88)

  local inBags = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  inBags:SetPoint("TOPLEFT", 12, -142); inBags:SetText("In your bags")
  local scroll = CreateFrame("ScrollFrame", "StackwiseListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -158); scroll:SetSize(250, 200)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(250, 1)
  scroll:SetScrollChild(ui.list)

  ui.detail = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 290, -158); ui.detail:SetWidth(330); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  -- a secure item button: the game uses the item on your click; Stackwise only says which bag slot
  ui.use = CreateFrame("Button", "StackwiseUseButton", ui, "SecureActionButtonTemplate,UIPanelButtonTemplate")
  ui.use:SetSize(110, 22); ui.use:SetText("Use selected")
  ui.use:SetPoint("TOPLEFT", 290, -330)
  if ui.use.RegisterForClicks then ui.use:RegisterForClicks("AnyUp", "AnyDown") end
  ui.use:SetScript("PreClick", S.UsePreClick)
  ui.use:SetScript("PostClick", S.UsePostClick)
  ui.use:Disable()

  ui.share = button(ui, "Share", 70, function() S.Share() end)
  ui.share:SetPoint("LEFT", ui.use, "RIGHT", 6, 0)
  ui.refresh = button(ui, "Read again", 90, function() S.Refresh() end)
  ui.refresh:SetPoint("LEFT", ui.share, "RIGHT", 6, 0)

  local rec = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  rec:SetPoint("TOPLEFT", 12, -372); rec:SetText("Last uses")
  ui.receipts = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.receipts:SetPoint("TOPLEFT", 12, -386); ui.receipts:SetWidth(612); ui.receipts:SetJustifyH("LEFT"); ui.receipts:SetJustifyV("TOP")
  local foot = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  foot:SetPoint("BOTTOMLEFT", 12, 10); foot:SetWidth(612); foot:SetJustifyH("LEFT")
  foot:SetText(GREY .. "Only the highest buff per stat counts for elixirs, jujus, scrolls and Fortitude/Intellect/Spirit; one flask, "
    .. "one Well Fed, one alcohol. Amounts come from your client's tooltips.|r")
  ui:SetScript("OnShow", S.Refresh)
  return ui
end

function S.Show()
  if S.Paused() then S.say("paused - /stk on to resume"); return end
  if S.InCombat() then S.say("the window opens after combat."); return end
  S.BuildUI()
  ui:Show(); S.Refresh()
end

function S.Toggle()
  if ui and ui:IsShown() then
    if S.InCombat() then return end
    ui:Hide()
  else S.Show() end
end

function S.HideAll()
  if ui and ui:IsShown() and not (InCombatLockdown and InCombatLockdown()) then ui:Hide() end
end

-- A fight starts (PLAYER_REGEN_DISABLED comes before the lockdown): the window closes.
function S.HideForCombat()
  if ui and ui:IsShown() then ui:Hide() end
end

function S.Render()
  if not S.me then return end
  if S.Paused() then S.HideAll(); return end
  if not S.InCombat() then S.Refresh() end
end
