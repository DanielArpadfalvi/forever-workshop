-- Mogward windows: the Buy back card beside the merchant, the warning beside the delete box, the main window (looks to
-- keep and the record) and a copy box for report text. Every window has a close button and closes on Esc.
-- Nothing opens by itself in combat.
local M = Mogward
local soldCard, delWarn, ui, copy
local ROW_H = 16
local GREY, GOLD, WHITE, ORANGE, GREEN, BLUE = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff8030", "|cff40c040", "|cff70b0ff"

local function when(t) return (date and t and date("%m-%d %H:%M", t)) or "" end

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

local function window(name, w, h, strata)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  f:SetFrameStrata(strata or "DIALOG")
  movable(f); backdrop(f)
  f:Hide()
  tinsert(UISpecialFrames, name)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10); f.title:SetWidth(w - 40); f.title:SetJustifyH("LEFT")
  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); f.close:SetPoint("TOPRIGHT", 0, 0)
  return f
end

local function shown(f) return f ~= nil and f.IsShown ~= nil and f:IsShown() and true or false end
local function hideQuietly(f) if f and f:IsShown() then M.quietHide = true; f:Hide(); M.quietHide = nil end end

function M.Sound()
  if M.db and M.db.opts.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
end

-- Short label for a list row.
function M.ShortVerdict(v)
  local k = v and v.kind
  if k == "new" then return GOLD .. "collect now|r"
  elseif k == "skill" then return ORANGE .. "needs " .. (v.skill or "a skill") .. "|r"
  elseif k == "level" then return ORANGE .. "at level " .. (v.levelAt or 40) .. "|r"
  elseif k == "alt" then return BLUE .. "for an alt|r"
  elseif k == "blocked" then return ORANGE .. "can't collect|r"
  elseif k == "have" or k == "look" then return GREEN .. "collected|r"
  elseif k == "loading" then return GREY .. "checking|r" end
  return GREY .. tostring(k) .. "|r"
end

-- Buy back card -------------------------------------------------------------------------------------------------------------
local function soldRow(i)
  local r = soldCard.rows[i]
  if r then return r end
  r = CreateFrame("Frame", nil, soldCard)
  r:SetSize(330, 30)
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(240); r.text:SetJustifyH("LEFT")
  r.buy = button(r, "Buy back", 80, function(self)
    local e = self:GetParent().entry
    if not e then return end
    if e.sample then M.say("sample: this would buy " .. e.link .. " back from the merchant.")
    else M.BuyBack(e.key) end
    M.UpdateSold()
  end)
  r.buy:SetPoint("RIGHT", r, "RIGHT", -2, 0)
  soldCard.rows[i] = r
  return r
end

function M.BuildSold()
  if soldCard then return soldCard end
  soldCard = window("MogwardSold", 350, 160)
  soldCard.rows = {}
  soldCard.text = soldCard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  soldCard.text:SetPoint("BOTTOMLEFT", 12, 36); soldCard.text:SetWidth(326); soldCard.text:SetJustifyH("LEFT")
  soldCard.ok = button(soldCard, "Keep them sold", 120, function() soldCard:Hide() end)
  soldCard.ok:SetPoint("BOTTOMLEFT", 10, 10)
  soldCard:SetScript("OnHide", function()
    -- still "shown" means the whole UI was hidden (Alt+Z, a cinematic): not an answer
    if soldCard:IsShown() then return end
    -- closing the card (X, Esc, the button) is the answer: these entries stop asking
    if not M.quietHide and not soldCard.sample then M.DismissSold() end
    soldCard.sample = nil
  end)
  return soldCard
end

function M.SoldList() return soldCard and soldCard.sample or M.OpenSold() end

function M.UpdateSold()
  if not shown(soldCard) then return end
  local list = M.SoldList()
  if #list == 0 or M.Paused() or (not soldCard.sample and not M.session.merchant) then hideQuietly(soldCard); return end
  soldCard.title:SetText("Mogward: " .. GOLD .. "sold without the look|r" .. (soldCard.sample and (GREY .. " (sample)|r") or ""))
  local y = -34
  local max = math.min(#list, 6)
  for i = 1, max do
    local e = list[#list - i + 1]   -- newest first
    local r = soldRow(i)
    r.entry = e
    r:ClearAllPoints(); r:SetPoint("TOPLEFT", 10, y); y = y - 32
    r.text:SetText(WHITE .. e.link .. "|r\n" .. M.ShortVerdict(e.v))
    r:Show()
  end
  for j = max + 1, #soldCard.rows do soldCard.rows[j]:Hide(); soldCard.rows[j].entry = nil end
  soldCard.text:SetText((#list > 6 and (GREY .. "+" .. (#list - 6) .. " more after these.|r\n") or "") .. GREY
    .. "Their looks are not in your collection. Buy back costs what the merchant paid you.|r")
  soldCard:SetHeight(-y + 70)
end

-- list: a sample list for /mw test; nil = the items sold at this merchant.
function M.ShowSold(list)
  if M.Paused() or M.InCombat() then return false end
  if not list and #M.OpenSold() == 0 then return false end
  M.BuildSold()
  soldCard.sample = list
  soldCard:ClearAllPoints()
  local mf = _G.MerchantFrame
  if not list and shown(mf) then soldCard:SetPoint("TOPLEFT", mf, "TOPRIGHT", 4, -20)
  else soldCard:SetPoint("TOP", UIParent, "TOP", 0, -140) end
  soldCard:Show()
  soldCard.sample = list
  M.UpdateSold()
  return true
end

-- Delete warning ----------------------------------------------------------------------------------------------------------------
-- The game's delete box itself (by its exact popup name), not whatever popup happens to be first on screen.
M.DELETE_POPUPS = { "DELETE_ITEM", "DELETE_GOOD_ITEM", "DELETE_QUEST_ITEM", "DELETE_GOOD_QUEST_ITEM" }
function M.DeletePopup()
  local find = rawget(_G, "StaticPopup_FindVisible")
  if type(find) ~= "function" then return nil end
  for _, which in ipairs(M.DELETE_POPUPS) do
    local d = M.call(find, which)
    if type(d) == "table" and shown(d) then return d end
  end
  return nil
end

function M.BuildDeleteWarn()
  if delWarn then return delWarn end
  delWarn = window("MogwardDelete", 320, 84, "FULLSCREEN_DIALOG")
  delWarn.text = delWarn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  delWarn.text:SetPoint("TOPLEFT", 12, -30); delWarn.text:SetWidth(296); delWarn.text:SetJustifyH("LEFT")
  return delWarn
end

function M.ShowDeleteWarn(d)
  if not d or M.Paused() or M.InCombat() then return false end
  M.BuildDeleteWarn()
  delWarn.title:SetText("Mogward: " .. ORANGE .. "this look is not collected|r")
  delWarn.text:SetText(WHITE .. d.link .. "|r\n" .. (M.VerdictText(d.v) or "") .. ".\n" .. GREY .. "Deleting it loses the look.|r")
  delWarn:ClearAllPoints()
  local pop = M.DeletePopup()
  if pop then delWarn:SetPoint("BOTTOM", pop, "TOP", 0, 6) else delWarn:SetPoint("TOP", UIParent, "TOP", 0, -100) end
  delWarn:Show()
  return true
end

function M.HideDeleteWarn() if delWarn then delWarn:Hide() end end

-- Main window ---------------------------------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(270, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(266); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self)
    if self.key ~= nil then
      ui.selected[ui.tab] = self.key
      M.session.armed = nil
      M.Refresh()
    end
  end)
  ui.rows[i] = r
  return r
end

local MARK = { notsaved = ORANGE .. "! |r", removed = ORANGE .. "- |r", missing = ORANGE .. "? |r", unverified = GREY .. "? |r",
  sold = GOLD .. "$ |r", boughtback = GREEN .. "< |r", deleted = ORANGE .. "x |r", collected = GREEN .. "+ |r" }

function M.KeepView(e)
  local v = e.v
  local out = { WHITE .. e.link .. "|r", "", (M.VerdictText(v) or "") .. ".", "" }
  out[#out + 1] = GREY .. (e.where == "bank" and "In your bank (as last seen)." or "In your bags.") .. "|r"
  if v.kind == "new" then
    out[#out + 1] = GREY .. "Wear it once and the look is yours; \"Wear to collect\" does it and \"Put back\" puts your old item on again."
      .. ((v.bind == 2 or v.bind == 3) and " Wearing binds it to you." or "") .. "|r"
  elseif v.kind == "skill" then
    out[#out + 1] = GREY .. "Forever does not save a look until you can use the item. Keep it until you have learned "
      .. (v.skill or "the skill") .. ", then wear it once. Mogward tells you when that happens.|r"
  elseif v.kind == "level" then
    out[#out + 1] = GREY .. "Keep it until level " .. (v.levelAt or 40) .. " and the " .. (v.skill or "armor") .. " skill, then wear it once.|r"
  elseif v.kind == "alt" or v.kind == "blocked" then
    out[#out + 1] = GREY .. "This character can't collect it" .. (v.alt and ", another of your characters can: mail it to one that can wear it." or ".") .. "|r"
  end
  return table.concat(out, "\n")
end

function M.LogView(e)
  local out = { GOLD .. when(e.t) .. "|r" .. ((e.who and e.who ~= "?") and (GREY .. "  " .. e.who .. "|r") or ""), "", M.EntryLine(e), "" }
  local ids = {}
  if e.id then ids[#ids + 1] = "item " .. e.id end
  if e.src then ids[#ids + 1] = "appearance source " .. e.src end
  if #ids > 0 then out[#out + 1] = GREY .. table.concat(ids, ", ") .. "|r" end
  if M.REPORT_KINDS[e.kind] then out[#out + 1] = GREY .. "\"Copy report\" turns these into text for a ticket or a bug report.|r" end
  return table.concat(out, "\n")
end

function M.Refresh()
  if not shown(ui) then return end
  local tab = ui.tab
  local entries = {}
  if tab == "keep" then entries = M.KeepList() else entries = M.db.log end
  local sel = ui.selected[tab]
  local current
  local y = 0
  for i, e in ipairs(entries) do
    local key = (tab == "keep") and e.key or e
    if sel == nil then sel = key; ui.selected[tab] = key end
    if key == sel then current = e end
    local row = getRow(i)
    row.key = key
    row:ClearAllPoints(); row:SetPoint("TOPLEFT", 0, -y); y = y + ROW_H
    local label
    if tab == "keep" then label = M.Plain(e.link) .. "  " .. M.ShortVerdict(e.v) .. (e.where == "bank" and (GREY .. " (bank)|r") or "")
    else label = (MARK[e.kind] or "  ") .. GREY .. when(e.t) .. "|r " .. M.Plain(e.link or (e.name and ("[" .. e.name .. "]")) or ("item:" .. (e.id or "?"))) end
    row.text:SetText((key == sel and (GOLD .. "> |r") or "") .. label)
    row:Show()
  end
  for j = #entries + 1, #ui.rows do ui.rows[j]:Hide(); ui.rows[j].key = nil end
  if not current and #entries > 0 and sel ~= nil then
    -- the selected entry is gone (sold, worn, trimmed): pick the first one and draw again
    ui.selected[tab] = nil
    return M.Refresh()
  end
  ui.list:SetHeight(math.max(1, y))
  ui.header:SetText(M.StatusLine())
  ui.keepTab:SetText(tab == "keep" and (GOLD .. "Looks to keep|r") or "Looks to keep")
  ui.logTab:SetText(tab == "log" and (GOLD .. "Record|r") or "Record")
  local text
  if current then text = (tab == "keep") and M.KeepView(current) or M.LogView(current)
  elseif tab == "keep" then text = GREY .. "No uncollected looks in your bags" .. (M.db.opts.quality > 0 and (" (quality " .. M.db.opts.quality .. " and up)") or "") .. ". Items you can't collect yet show up here, with the skill or level they wait for.|r"
  else text = GREY .. "Nothing recorded yet. Mogward records looks the game announced but did not save, looks that left your collection, and items you sold or deleted without their look.|r" end
  local w = M.session.wearing
  if w and not w.done then
    text = text .. "\n\n" .. GOLD .. "Worn to collect:|r " .. w.link .. (w.collected and (GREEN .. " collected|r") or (w.checked and (ORANGE .. " not saved|r") or (GREY .. " checking...|r")))
  end
  ui.detail:SetText(text)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and tonumber(ui.detail:GetStringHeight()) or 300) + 10))
  ui.current = current
  local canWear = tab == "keep" and current and current.where == "bags" and current.v.kind == "new" and not M.InCombat()
    and not (w and not w.done)
  if canWear then ui.wear:Enable() else ui.wear:Disable() end
  ui.wear:SetText((current and current.key and M.Armed("wear:" .. current.key)) and "Click again" or "Wear to collect")
  if w and not w.done and not M.InCombat() then ui.back:Enable() else ui.back:Disable() end
end

function M.BuildUI()
  if ui then return ui end
  ui = window("MogwardFrame", 700, 430)
  ui:SetPoint("CENTER", 0, 40)
  ui.title:SetText("Mogward")
  ui.rows, ui.selected, ui.tab = {}, {}, "keep"
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 90, -12); ui.header:SetWidth(570); ui.header:SetJustifyH("LEFT")
  ui.keepTab = button(ui, "Looks to keep", 120, function() M.ShowTab("keep") end)
  ui.keepTab:SetPoint("TOPLEFT", 12, -32)
  ui.logTab = button(ui, "Record", 90, function() M.ShowTab("log") end)
  ui.logTab:SetPoint("LEFT", ui.keepTab, "RIGHT", 4, 0)
  local scroll = CreateFrame("ScrollFrame", "MogwardListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -58); scroll:SetSize(270, 322)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(270, 1)
  scroll:SetScrollChild(ui.list)
  local dscroll = CreateFrame("ScrollFrame", "MogwardDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 310, -58); dscroll:SetSize(360, 322)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(360, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(354); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")
  ui.wear = button(ui, "Wear to collect", 120, function()
    if ui.current then M.WearToCollect(ui.current) end
    M.Refresh()
  end)
  ui.wear:SetPoint("BOTTOMLEFT", 12, 12)
  ui.back = button(ui, "Put back", 80, function() M.PutBack(); M.Refresh() end)
  ui.back:SetPoint("LEFT", ui.wear, "RIGHT", 4, 0)
  ui.copy = button(ui, "Copy report", 100, function() M.ShowReport(M.ReportText(30)) end)
  ui.copy:SetPoint("LEFT", ui.back, "RIGHT", 4, 0)
  ui.audit = button(ui, "Audit", 70, function() M.Slash("audit") end)
  ui.audit:SetPoint("LEFT", ui.copy, "RIGHT", 4, 0)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.audit, "RIGHT", 10, 0); help:SetWidth(270); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "! not saved  - left  ? missing  $ sold  < bought back  x deleted. Kept on this computer only.|r")
  ui:SetScript("OnShow", function() M.Refresh() end)
  ui:SetScript("OnHide", function() M.session.armed = nil end)
  return ui
end

function M.ShowTab(tab)
  if not ui then return end
  ui.tab = (tab == "log") and "log" or "keep"
  M.session.armed = nil
  M.Refresh()
end

function M.Show(tab)
  if M.Paused() then M.say("paused - /mw on to resume"); return end
  if M.InCombat() then M.say("the window opens after combat."); return end
  M.BuildUI()
  if tab then ui.tab = tab end
  ui:Show(); M.Refresh()
end
function M.Toggle(tab)
  M.BuildUI()
  if ui:IsShown() and (not tab or tab == ui.tab) then ui:Hide() else M.Show(tab) end
end

-- Copy box ------------------------------------------------------------------------------------------------------------------------
function M.BuildCopy()
  if copy then return copy end
  copy = window("MogwardCopy", 600, 340, "FULLSCREEN_DIALOG")
  copy:SetPoint("CENTER", 0, 0)
  copy.title:SetText("Mogward report: Ctrl+A, Ctrl+C to copy")
  local scroll = CreateFrame("ScrollFrame", "MogwardCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(550, 290)
  copy.edit = CreateFrame("EditBox", nil, scroll)
  copy.edit:SetMultiLine(true); copy.edit:SetAutoFocus(false); copy.edit:SetFontObject(GameFontHighlightSmall)
  copy.edit:SetWidth(540)
  copy.edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  scroll:SetScrollChild(copy.edit)
  return copy
end

function M.ShowReport(text)
  if M.InCombat() then M.say("the report opens after combat."); return true end
  M.BuildCopy()
  copy.edit:SetText(text)
  copy:Show()
  copy.edit:SetFocus(); copy.edit:HighlightText()
  return true
end

-- Everything --------------------------------------------------------------------------------------------------------------------------
function M.HideAll()
  hideQuietly(soldCard)
  if delWarn then delWarn:Hide() end
  if ui then ui:Hide() end
  if copy then copy:Hide() end
end

-- A fight: cards that opened by themselves step aside (the Buy back card comes back at the next merchant visit).
function M.HideForCombat()
  hideQuietly(soldCard)
  if delWarn then delWarn:Hide() end
  if copy then copy:Hide() end
  if ui and ui:IsShown() then M.Refresh() end
end

function M.Render()
  if not M.me then return end
  if M.Paused() then M.HideAll(); return end
  if not M.session.merchant and soldCard and not soldCard.sample then hideQuietly(soldCard) end
  M.UpdateSold()
  M.Refresh()
end
