-- Claimward windows: the guard beside the quest window (and the cover over its Complete button), the main window
-- (quests in your log and receipts) and a copy box for ticket text. Every window has a close button and closes on
-- Esc. Nothing opens by itself in combat.
local C = Claimward
local guard, shield, ui, copy
local ROW_H = 14
local GREY, GOLD, WHITE, RED, TAN, GREEN, YELLOW = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060", "|cff40c040", "|cffffd060"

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
  b:SetSize(w, 22); b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function sound()
  if C.db and C.db.opts.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
end

-- Guard text --------------------------------------------------------------------------------------------------------------
local TITLES = {
  missing = RED .. "Rewards missing|r", loading = YELLOW .. "Rewards still loading|r", unloaded = RED .. "A reward never loaded|r",
  soft = YELLOW .. "Check the rewards|r", ok = GREEN .. "Rewards complete|r", none = GREY .. "Nothing to compare|r",
}

function C.GuardTitle(cur) return TITLES[cur.v.state] or cur.v.state end

function C.GuardText(cur)
  local v = cur.v
  local out = { WHITE .. C.QuestName(cur) .. "|r" }
  local exp = cur.exp
  if exp and exp.choices and #exp.choices > 0 then
    out[#out + 1] = GREY .. "Choices seen " .. C.SourceText(C.Keys(exp.sources)) .. ":|r"
    for _, e in ipairs(exp.choices) do
      local gone = false
      for _, m in ipairs(v.missing) do if C.Key(m) == C.Key(e) then gone = true end end
      if C.Key(e) then out[#out + 1] = (gone and (RED .. "  x ") or (GREEN .. "  + ")) .. C.EntryLabel(e) .. "|r" end
    end
    if (v.unnamedMissing or 0) > 0 then out[#out + 1] = RED .. "  x " .. C.plural(v.unnamedMissing, "more choice") .. "|r" end
  end
  if #(v.missingRewards or {}) > 0 then
    out[#out + 1] = GREY .. "Always-given rewards seen earlier:|r"
    for _, e in ipairs(v.missingRewards) do out[#out + 1] = RED .. "  x " .. C.EntryLabel(e) .. "|r" end
  end
  out[#out + 1] = ""
  if v.state == "missing" then
    out[#out + 1] = "The window shows " .. C.plural(#(cur.choices or {}), "choice") .. ". If you complete now, the missing "
      .. "rewards are gone for good. Close the window and talk to the quest giver again: for some players that brought them back."
  elseif v.state == "loading" then
    out[#out + 1] = "The game is still loading " .. C.plural(v.loadingCount, "reward") .. " (\"Retrieving item information\"). "
      .. "Claimward waits up to " .. C.LOAD_WAIT .. " seconds and checks again."
  elseif v.state == "unloaded" then
    out[#out + 1] = "A reward still shows no item after " .. C.LOAD_WAIT .. " seconds. Some players who completed such "
      .. "quests got no item. Close the window and talk again, or relog first."
  elseif v.state == "soft" then
    out[#out + 1] = "Your " .. C.ClassName(v.softClass) .. " saw " .. C.ListLabels(v.missing) .. " here. Rewards can "
      .. "differ by class, so nothing is blocked; reopen the window if you expected it."
  elseif v.state == "ok" then
    out[#out + 1] = GREEN .. "All expected rewards are in the window now.|r"
  end
  if cur.override then out[#out + 1] = YELLOW .. "Unblocked: the Complete button works. Claimward keeps a receipt.|r"
  elseif cur.blocked then out[#out + 1] = GREY .. "The Complete button is covered until the rewards are back or you choose Complete anyway.|r"
  elseif C.Blocks(v.state) and not cur.sample then out[#out + 1] = GREY .. "Blocking is off (/claim block on).|r" end
  if (cur.tries or 1) > 1 then out[#out + 1] = GREY .. "Window opened " .. cur.tries .. " times.|r" end
  return table.concat(out, "\n")
end

-- Guard panel -----------------------------------------------------------------------------------------------------------
function C.BuildGuard()
  if guard then return guard end
  guard = CreateFrame("Frame", "ClaimwardGuard", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  guard:SetSize(300, 260)
  guard:SetFrameStrata("DIALOG")
  movable(guard); backdrop(guard)
  guard:Hide()
  tinsert(UISpecialFrames, "ClaimwardGuard")
  guard.title = guard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  guard.title:SetPoint("TOPLEFT", 12, -10); guard.title:SetWidth(250); guard.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, guard, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  guard.text = guard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  guard.text:SetPoint("TOPLEFT", 12, -32); guard.text:SetWidth(276); guard.text:SetJustifyH("LEFT"); guard.text:SetJustifyV("TOP")
  guard.retry = button(guard, "Close and talk again", 140, function()
    if guard.cur and guard.cur.sample then guard:Hide(); return end
    C.Retry()
  end)
  guard.retry:SetPoint("BOTTOMLEFT", 10, 10)
  guard.anyway = button(guard, "Complete anyway", 136, function()
    local cur = guard.cur
    if not cur then return end
    if cur.sample then
      cur.armed = cur.armed and nil or 0
      C.UpdateGuard()
      return
    end
    C.Override(cur)
  end)
  guard.anyway:SetPoint("LEFT", guard.retry, "RIGHT", 4, 0)
  return guard
end

-- The cover over the quest window's Complete button.
function C.CompleteButton()
  return _G.QuestFrameCompleteQuestButton
end

function C.BuildShield()
  if shield then return shield end
  local target = C.CompleteButton()
  if not target then return nil end
  shield = CreateFrame("Button", "ClaimwardShield", target:GetParent() or UIParent)
  shield:SetAllPoints(target)
  shield:SetFrameStrata("DIALOG")
  if shield.SetFrameLevel and target.GetFrameLevel then shield:SetFrameLevel((tonumber(target:GetFrameLevel()) or 1) + 10) end
  shield:EnableMouse(true)
  local bg = shield:CreateTexture(nil, "OVERLAY")
  bg:SetAllPoints(shield)
  if bg.SetColorTexture then bg:SetColorTexture(0.35, 0.02, 0.02, 0.85) end
  shield.label = shield:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  shield.label:SetPoint("CENTER", 0, 0)
  shield.label:SetText("Claimward: wait")
  shield:SetScript("OnClick", function()
    local cur = C.session.cur
    if cur and not C.InCombat() then C.ShowGuard(cur); sound() end
  end)
  shield:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Claimward")
      GameTooltip:AddLine("Rewards are missing or still loading. Click for details.", 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  shield:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  shield:Hide()
  return shield
end

function C.UpdateShield()
  local cur = C.session.cur
  local want = cur and cur.blocked and not cur.override and not cur.turned and not cur.sample
  if want then
    local s = C.BuildShield()
    if s then
      s.label:SetText(cur.v.state == "loading" and "Claimward: loading..." or "Claimward: rewards missing")
      s:Show()
    end
  elseif shield then
    shield:Hide()
  end
end

function C.UpdateGuard()
  if not guard or not guard.cur then return end
  local cur = guard.cur
  guard.title:SetText("Claimward: " .. C.GuardTitle(cur))
  guard.text:SetText(C.GuardText(cur))
  local h = (guard.text.GetStringHeight and tonumber(guard.text:GetStringHeight())) or 180
  guard:SetHeight(math.max(140, h + 80))
  if cur.override then guard.anyway:SetText("Unblocked"); guard.anyway:Disable()
  elseif cur.armed then guard.anyway:SetText("Click again to confirm"); guard.anyway:Enable()
  else guard.anyway:SetText("Complete anyway"); guard.anyway:Enable() end
  local problem = C.Blocks(cur.v.state)
  if problem and (cur.blocked or cur.sample) then guard.anyway:Show() else guard.anyway:Hide() end
  guard.retry:SetText(cur.sample and "Close sample" or "Close and talk again")
end

function C.ShowGuard(cur)
  if not cur or C.Paused() or C.InCombat() then return false end
  C.BuildGuard()
  guard.cur = cur
  guard:ClearAllPoints()
  local qf = _G.QuestFrame
  if not cur.sample and qf and qf.IsShown and qf:IsShown() then
    guard:SetPoint("TOPLEFT", qf, "TOPRIGHT", 4, -20)
  else
    guard:SetPoint("TOP", UIParent, "TOP", 0, -140)
  end
  C.UpdateGuard()
  guard:Show()
  C.UpdateShield()
  return true
end

function C.HideGuard()
  if guard then guard:Hide(); guard.cur = nil end
  if shield then shield:Hide() end
end

-- A fight: the panels that opened by themselves step aside; the cover over Complete stays (it explains itself on
-- mouse-over) and a window you opened yourself stays open.
function C.HideForCombat()
  if guard then guard:Hide() end
  if copy then copy:Hide() end
end

-- Main window ---------------------------------------------------------------------------------------------------------------
local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(196, ROW_H)
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.text:SetPoint("LEFT", 2, 0); r.text:SetWidth(192); r.text:SetJustifyH("LEFT")
  r:SetScript("OnClick", function(self) if self.sel then ui.selected = self.sel; C.Refresh() end end)
  ui.rows[i] = r
  return r
end

-- Text for one quest in the log.
function C.QuestView(row)
  local out = { GOLD .. (row.title or ("Quest " .. row.id)) .. "|r  " .. GREY .. "(quest ID " .. row.id .. ")|r", "" }
  local exp = C.Expected(row.id)
  if not exp or (#exp.choices == 0 and #exp.rewards == 0) then
    out[#out + 1] = GREY .. "No reward items listed for this quest.|r"
    return table.concat(out, "\n")
  end
  if #exp.choices > 0 then
    out[#out + 1] = TAN .. "Reward choices|r " .. GREY .. "(seen " .. C.SourceText(C.Keys(exp.sources)) .. ")|r"
    for _, e in ipairs(exp.choices) do out[#out + 1] = "  " .. (C.Key(e) and C.EntryLabel(e) or (RED .. "a reward still loading|r")) end
  end
  if #exp.rewards > 0 then
    out[#out + 1] = TAN .. "Always given|r"
    for _, e in ipairs(exp.rewards) do out[#out + 1] = "  " .. (C.Key(e) and C.EntryLabel(e) or (RED .. "a reward still loading|r")) end
  end
  if exp.money and exp.money > 0 then out[#out + 1] = TAN .. "Gold|r  " .. C.Money(exp.money) end
  out[#out + 1] = ""
  if row.loading > 0 then
    out[#out + 1] = RED .. "Some rewards are still unknown to the game client. Some players who turned such quests in got no item: wait, reopen the window or relog first.|r"
  else
    out[#out + 1] = GREY .. "At the turn-in Claimward checks that the window shows all of these.|r"
  end
  return table.concat(out, "\n")
end

function C.ReceiptView(r)
  local text = C.TicketText(r)
  text = text:gsub("\n(Missing from the window:[^\n]*)", "\n" .. RED .. "%1|r")
  text = text:gsub("\n(Shown but not received:[^\n]*)", "\n" .. RED .. "%1|r")
  text = text:gsub("\n(Problem:[^\n]*)", "\n" .. RED .. "%1|r")
  return text
end

function C.Refresh()
  if not ui or not ui:IsShown() then return end
  local entries = {}
  local logRows = C.LogRows()
  entries[#entries + 1] = { label = TAN .. "In your quest log|r" }
  local any = false
  for _, row in ipairs(logRows) do
    if #row.choices > 0 or row.loading > 0 then
      any = true
      local mark = row.loading > 0 and (RED .. "! |r") or (row.complete and (GREEN .. "* |r") or "")
      entries[#entries + 1] = { sel = "q" .. row.id, row = row,
        label = mark .. (row.title or ("Quest " .. row.id)) .. GREY .. " (" .. #row.choices .. ")|r" }
    end
  end
  if not any then entries[#entries + 1] = { label = GREY .. "  no reward choices|r" } end
  entries[#entries + 1] = { label = "" }
  entries[#entries + 1] = { label = TAN .. "Receipts|r" }
  for i, r in ipairs(C.me.receipts) do
    entries[#entries + 1] = { sel = "r" .. i, receipt = r,
      label = (r.problem and (RED .. "! |r") or "") .. GREY .. when(r.t) .. "|r " .. (r.title or ("#" .. tostring(r.qid))) }
  end
  if #C.me.receipts == 0 then entries[#entries + 1] = { label = GREY .. "  none yet|r" } end
  local chosen
  for _, e in ipairs(entries) do if e.sel and e.sel == ui.selected then chosen = e end end
  if not chosen then
    for _, e in ipairs(entries) do if e.sel then chosen = e; ui.selected = e.sel; break end end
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
  ui.header:SetText(C.StatusLine())
  local detail
  if chosen and chosen.receipt then detail = C.ReceiptView(chosen.receipt)
  elseif chosen and chosen.row then detail = C.QuestView(chosen.row)
  else detail = GREY .. "Claimward remembers each quest's reward choices and checks them at the turn-in.|r" end
  ui.detail:SetText(detail)
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and tonumber(ui.detail:GetStringHeight()) or 300) + 10))
  ui.current = chosen
  if chosen and chosen.receipt then ui.copy:Enable() else ui.copy:Disable() end
end

function C.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "ClaimwardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(660, 430)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "ClaimwardFrame")
  ui.rows = {}
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Claimward")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -14); ui.header:SetWidth(510); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "ClaimwardListScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -44); scroll:SetSize(196, 334)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(196, 1)
  scroll:SetScrollChild(ui.list)

  local dscroll = CreateFrame("ScrollFrame", "ClaimwardDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 236, -44); dscroll:SetSize(390, 334)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(390, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(384); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  ui.copy = button(ui, "Copy ticket text", 120, function()
    if ui.current and ui.current.receipt then C.ShowTicket(ui.current.receipt) end
  end)
  ui.copy:SetPoint("BOTTOMLEFT", 12, 12)
  ui.rescan = button(ui, "Read quest log", 110, function() C.ScanLog(true); C.Refresh() end)
  ui.rescan:SetPoint("LEFT", ui.copy, "RIGHT", 4, 0)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.rescan, "RIGHT", 10, 0); help:SetWidth(390); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "! = a problem or a reward still loading, * = ready to turn in. Claimward never picks a reward for you.|r")
  ui:SetScript("OnShow", C.Refresh)
  return ui
end

function C.Show()
  if C.Paused() then C.say("paused - /claim on to resume"); return end
  if C.InCombat() then C.say("the window opens after combat."); return end
  C.BuildUI()
  ui:Show(); C.Refresh()
end
function C.Toggle()
  C.BuildUI()
  if ui:IsShown() then ui:Hide() else C.Show() end
end

-- Copy box ------------------------------------------------------------------------------------------------------------------
function C.BuildCopy()
  if copy then return copy end
  copy = CreateFrame("Frame", "ClaimwardCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  copy:SetSize(580, 320)
  copy:SetPoint("CENTER", 0, 0)
  copy:SetFrameStrata("FULLSCREEN_DIALOG")
  movable(copy); backdrop(copy)
  copy:Hide()
  tinsert(UISpecialFrames, "ClaimwardCopy")
  local title = copy:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Claimward ticket text: Ctrl+A, Ctrl+C to copy")
  local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "ClaimwardCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetSize(530, 270)
  copy.edit = CreateFrame("EditBox", nil, scroll)
  copy.edit:SetMultiLine(true); copy.edit:SetAutoFocus(false); copy.edit:SetFontObject(GameFontHighlightSmall)
  copy.edit:SetWidth(520)
  copy.edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  scroll:SetScrollChild(copy.edit)
  return copy
end

function C.ShowTicket(r)
  if C.InCombat() then C.say("the ticket text opens after combat."); return true end
  C.BuildCopy()
  copy.edit:SetText(C.TicketText(r))
  copy:Show()
  copy.edit:SetFocus(); copy.edit:HighlightText()
  return true
end

function C.HideAll()
  C.HideGuard()
  if ui then ui:Hide() end
  if copy then copy:Hide() end
end

C.OnChange(function(what)
  if what == "guard" or what == "opts" then
    if guard and guard:IsShown() then C.UpdateGuard() end
    C.UpdateShield()
  end
  C.Refresh()
end)
