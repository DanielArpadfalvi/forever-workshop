-- Craftward windows: the card next to the game's unlearn popup, and the main window (every character's professions and
-- what each would cost to unlearn). Both have a close button and close on Esc. Nothing opens in combat. The card never
-- touches the popup: it sits under it and goes away with it.
local C = Craftward
local card, ui
local ROW_H = 14
local GREY, GOLD, WHITE, YELLOW, TAN = "|cff909090", "|cffd4a017", "|cffffffff", "|cffffd060", "|cffc8a060"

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

-- Text lines with a little colour: the first line is the heading, list lines (two spaces) are grey.
local function colour(lines)
  local out = {}
  for i, l in ipairs(lines) do
    l = C.Plain(l)
    if i == 1 then out[#out + 1] = WHITE .. l .. "|r"
    elseif l:sub(1, 2) == "  " then out[#out + 1] = GREY .. l .. "|r"
    elseif l:find("recipe items", 1, true) or l:find("None of your other", 1, true) or l:find("Gear that needs", 1, true) then
      out[#out + 1] = YELLOW .. l .. "|r"
    else out[#out + 1] = l end
  end
  return table.concat(out, "\n")
end
C.Colour = colour

-- The card --------------------------------------------------------------------------------------------------------------------
local hookedDialogs = {}

local function onDialogHide(self)
  -- Alt+Z hides the whole interface (and fires OnHide): the card hides with it and comes back with it
  if not card or card.dialog ~= self then return end
  local parent = rawget(_G, "UIParent")
  if parent and parent.IsShown and not parent:IsShown() then return end
  card:Hide()
end

local function onDialogShow(self)
  -- the game reuses popup frames: another popup in this frame is not ours
  if card and card.dialog == self and card:IsShown() and self.which ~= card.which then card:Hide() end
end

function C.BuildCard()
  if card then return card end
  card = CreateFrame("Frame", "CraftwardCard", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  card:SetSize(420, 120)
  -- below the popups' DIALOG strata: the game stacks a second popup right under the first, where the card sits, and that
  -- popup (and its buttons) must stay on top of the card
  card:SetFrameStrata("HIGH")
  backdrop(card)
  card:Hide()
  tinsert(UISpecialFrames, "CraftwardCard")
  card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.title:SetPoint("TOPLEFT", 12, -10); card.title:SetWidth(370); card.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, card, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() card:Hide() end)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.text:SetPoint("TOPLEFT", 12, -30); card.text:SetWidth(396); card.text:SetJustifyH("LEFT"); card.text:SetJustifyV("TOP")
  card.foot = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.foot:SetPoint("BOTTOMLEFT", 12, 10); card.foot:SetWidth(396); card.foot:SetJustifyH("LEFT")
  card.foot:SetText(GREY .. "Craftward only informs: Accept and Cancel are the game's. /cward for every profession.|r")
  return card
end

-- prof: your profession's key (nil: could not tell). which: the popup's name. sample: /cward test.
function C.ShowCard(prof, which, text, sample)
  if C.Paused() or C.InCombat() then return false end
  C.BuildCard()
  local lines
  if sample then
    lines = C.AuditLines(C.SampleAudit())
    card.title:SetText(GOLD .. "Craftward|r - sample: before you unlearn Blacksmithing")
  elseif prof then
    local a = C.Audit(C.session.key, prof)
    lines = C.AuditLines(a)
    card.title:SetText(GOLD .. "Craftward|r - before you unlearn " .. C.Plain((a and a.name) or prof))
  else
    lines = { "Which profession?", "Craftward could not tell which profession this popup is about" .. (text and (" (" .. text .. ")") or "")
      .. ". Type /cward <profession> to see what you would lose." }
    card.title:SetText(GOLD .. "Craftward|r")
  end
  card.text:SetText(colour(lines))
  local h = (card.text.GetStringHeight and tonumber(card.text:GetStringHeight())) or 120
  card:SetHeight(math.max(90, h + 62))
  card:ClearAllPoints()
  card.which, card.dialog = which, nil
  local find = rawget(_G, "StaticPopup_FindVisible")
  local dialog = (not sample and type(find) == "function") and C.call(find, which) or nil
  if type(dialog) == "table" and dialog.IsShown and dialog:IsShown() then
    card.dialog = dialog
    card:SetPoint("TOP", dialog, "BOTTOM", 0, -6)
    if not hookedDialogs[dialog] and dialog.HookScript then
      hookedDialogs[dialog] = true
      dialog:HookScript("OnHide", onDialogHide)
      dialog:HookScript("OnShow", onDialogShow)
    end
  else
    card:SetPoint("TOP", UIParent, "TOP", 0, -260)
  end
  card.prof, card.sample = prof, sample
  card:Show()
  return true
end

-- Main window ---------------------------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(206, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(202); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) if self.sel then ui.selected = self.sel; C.Refresh() end end)
  ui.rows[i] = r
  return r
end

function C.Entries()
  local entries = {}
  for _, e in ipairs(C.CharList()) do
    local you = e.key == C.session.key
    -- another character's data is as old as its last login
    local age = (not you) and (e.at and (" (seen " .. C.Age(C.now() - e.at) .. " ago)") or " (last seen unknown)") or ""
    entries[#entries + 1] = { label = GOLD .. C.Plain(C.ShortName(e.key)) .. "|r" .. (you and (GREY .. " (you)|r") or (GREY .. age .. "|r")) }
    for _, p in ipairs(e.list) do
      entries[#entries + 1] = { sel = e.key .. "|" .. p.key, key = e.key, prof = p.key,
        label = "  " .. C.Plain(p.name) .. GREY .. (p.rank and (" " .. p.rank) or "") .. " (" .. p.n .. ")|r" }
    end
    for i, d in ipairs(e.dropped) do
      entries[#entries + 1] = { sel = e.key .. "|d" .. i, key = e.key, dropped = d,
        label = "  " .. TAN .. "~ " .. C.Plain(d.name) .. "|r" .. GREY .. " (unlearned)|r" }
    end
    if #e.list == 0 and #e.dropped == 0 then entries[#entries + 1] = { label = GREY .. "  no professions read yet|r" } end
  end
  return entries
end

function C.DroppedLines(d)
  local out = { d.name .. " (unlearned " .. C.stamp(d.at) .. (d.rank and (", skill was " .. d.rank) or "") .. ")" }
  out[#out + 1] = C.plural(d.n or 0, "recipe") .. " known then."
  if #d.fromItem > 0 then
    out[#out + 1] = "From recipe items (to find or buy again):"
    out[#out + 1] = "  " .. C.Join(d.fromItem)
  end
  if #d.recipes > 0 then
    out[#out + 1] = "All recipes:"
    out[#out + 1] = "  " .. C.Join(d.recipes)
  end
  return out
end

function C.Refresh()
  if not ui or not ui:IsShown() then return end
  local entries = C.Entries()
  local chosen
  for _, e in ipairs(entries) do if e.sel and e.sel == ui.selected then chosen = e end end
  if not chosen then
    for _, e in ipairs(entries) do if e.sel and e.key == C.session.key then chosen = e; break end end
    if not chosen then for _, e in ipairs(entries) do if e.sel then chosen = e; break end end end
    ui.selected = chosen and chosen.sel or nil
  end
  local y = 0
  for n, e in ipairs(entries) do
    local row = getRow(n)
    row.sel = e.sel
    row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    row.text:SetText((e.sel and e.sel == ui.selected and (GOLD .. "> |r") or "") .. e.label)
    row:Show()
  end
  for j = #entries + 1, #ui.rows do ui.rows[j]:Hide() end
  ui.list:SetHeight(math.max(1, y))
  ui.header:SetText(GREY .. C.Plain(C.StatusLine()) .. "|r")
  local text
  if chosen and chosen.dropped then text = colour(C.DroppedLines(chosen.dropped))
  elseif chosen then text = colour(C.AuditLines(C.Audit(chosen.key, chosen.prof)))
  else text = GREY .. "Open each profession window once (and visit a trainer) so Craftward can list what unlearning would cost you.|r" end
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and tonumber(ui.detail:GetStringHeight()) or 300) + 10))
  ui.current = chosen
end

function C.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "CraftwardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(680, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "CraftwardFrame")
  ui.rows = {}
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Craftward")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -14); ui.header:SetWidth(530); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "CraftwardListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -44); scroll:SetSize(206, 334)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(206, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "CraftwardDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 246, -44); dscroll:SetSize(400, 334)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(400, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(394); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("BOTTOMLEFT", 12, 14); help:SetWidth(650); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "Recipes are read when a profession window is open; sources when you learn from an item or a trainer. ~ = unlearned. /cward help|r")
  ui:SetScript("OnShow", C.Refresh)
  return ui
end

function C.Show()
  if C.Paused() then C.say("paused on this character. /cward on to resume."); return end
  if C.InCombat() then C.say("after combat."); return end
  C.BuildUI()
  ui:Show(); C.Refresh()
end
function C.Toggle()
  C.BuildUI()
  if ui:IsShown() then ui:Hide() else C.Show() end
end

-- Combat and pause ------------------------------------------------------------------------------------------------------------
-- A fight: the card steps aside (the popup stays the game's); the window you opened stays open.
function C.HideForCombat()
  if card then card:Hide() end
end

function C.HideAll()
  if card then card:Hide() end
  if ui then ui:Hide() end
end

C.OnChange(function(what)
  if what == "paused" and C.Paused() then C.HideAll(); return end
  -- the card shows what was true when it opened; a scan or a bag change while it is up refreshes it
  if card and card:IsShown() and card.prof and not card.sample and (what == "scan" or what == "learned" or what == "trainer") then
    C.ShowCard(card.prof, card.which)
  end
  C.Refresh()
end)
