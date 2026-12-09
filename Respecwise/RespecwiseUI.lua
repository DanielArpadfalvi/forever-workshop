-- Respecwise windows: the advisor beside the trainer's confirmation (what this respec costs, what waiting saves, the
-- dual-spec and legacy catches, then a receipt) and the main window (price clock, plan, receipts, characters, rule).
-- Every window has a close button and closes on Esc. Nothing opens by itself in combat, and nothing is clicked for you:
-- the game's own Accept and Cancel buttons stay the only way to pay.
local R = Respecwise
local adv, ui
local GREY, GOLD, WHITE, RED, TAN, GREEN, YELLOW, BLUE = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060", "|cff40c040", "|cffffd060", "|cffc9a0ff"
R.POPUPS = { "CONFIRM_TALENT_WIPE", "CONFIRM_PET_UNLEARN", "GOSSIP_CONFIRM" }
R.RECEIPT_TIME = 12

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

-- The confirmation popup on screen (12.x and classic share StaticPopup_FindVisible / StaticPopup_Visible).
function R.VisiblePopup()
  for _, which in ipairs(R.POPUPS) do
    local d = StaticPopup_FindVisible and R.call(StaticPopup_FindVisible, which)
    if d then return d, which end
    if StaticPopup_Visible and R.call(StaticPopup_Visible, which) then return nil, which end
  end
  return nil, nil
end
function R.CanSeePopups() return StaticPopup_FindVisible ~= nil or StaticPopup_Visible ~= nil end

-- Advisor text -------------------------------------------------------------------------------------------------------------------
function R.AdvisorTitle(p)
  if p.receipt then return GREEN .. "Paid|r" end
  if p.cost <= 0 then return GREEN .. "This respec is free|r" end
  return WHITE .. "Unlearning " .. R.KindName(p.kind) .. ": " .. R.Money(p.cost) .. "|r"
end

function R.AdvisorText(p)
  local out = {}
  if p.receipt then
    local e = p.receipt
    out[#out + 1] = string.format("%s for %s on %s.", R.Money(e.cost), R.KindName(e.kind), R.When(e.t))
    if e.next then out[#out + 1] = TAN .. "Next respec:|r " .. R.Money(e.next) end
    local sched = R.Schedule(e.kind, 1)
    if sched[1] then out[#out + 1] = TAN .. "Back to " .. R.Money(sched[1].c) .. ":|r " .. R.When(sched[1].t) .. " (in " .. R.Dur(sched[1].t - R.Now()) .. ")" end
    if (e.groups or 1) > 1 and e.kind == "talents" then
      out[#out + 1] = YELLOW .. "Your other spec now costs " .. R.Money(e.next or 0) .. " to unlearn too: both specs share one price.|r"
    end
    local spent = R.me and R.me.spent[e.kind]
    if spent and spent > 0 then out[#out + 1] = GREY .. "Paid for " .. R.KindName(e.kind) .. " so far: " .. R.Money(spent) .. ".|r" end
    return table.concat(out, "\n")
  end
  local a = R.Advice(p)
  if a.free then
    out[#out + 1] = "The trainer asks nothing this time. A free respec does not raise the price."
    return table.concat(out, "\n")
  end
  if a.surprise then
    out[#out + 1] = YELLOW .. string.format("Expected %s, the trainer asks %s: the clock is corrected.", R.Money(a.surprise), R.Money(p.cost)) .. "|r"
  end
  if a.next then
    out[#out + 1] = TAN .. "After this one:|r " .. (a.nextSure and "" or "at least ") .. R.Money(a.next)
      .. (a.atTop and a.nextSure and GREY .. " (the top price)|r" or "")
  end
  if #a.wait > 0 then
    out[#out + 1] = ""
    out[#out + 1] = TAN .. "If you wait" .. (a.sure and "" or " (at the latest)") .. ":|r"
    for _, w in ipairs(a.wait) do
      out[#out + 1] = string.format("  %s in %s %s", R.Money(w.c), R.Dur(w.inSec), GREEN .. "(saves " .. R.Money(w.save) .. ")|r")
    end
    out[#out + 1] = GREY .. "One step down per week without a respec, counted from your last one.|r"
  elseif not a.sample then
    out[#out + 1] = GREY .. "This is the lowest price: waiting saves nothing.|r"
  end
  if a.dual then
    out[#out + 1] = ""
    out[#out + 1] = YELLOW .. "Dual spec: both specs share this price. Unlearning one makes the other cost "
      .. R.Money(a.next or p.cost) .. " right after.|r"
  end
  if a.legacyTalents then
    local lt = a.legacyTalents
    local talents = lt.groups > 1 and (lt.first + lt.second) or lt.first
    out[#out + 1] = ""
    out[#out + 1] = YELLOW .. string.format("With the Talented legacy perk the trainer first wants your class talents unlearned%s: %s more, %s in all.|r",
      lt.groups > 1 and " (both specs)" or "", R.Money(talents), R.Money(talents + p.cost))
  end
  if a.spent then out[#out + 1] = GREY .. "Paid for class talents so far: " .. R.Money(a.spent) .. ".|r" end
  if a.sample then out[#out + 1] = GREY .. "(A sample: nothing is stored.)|r" end
  return table.concat(out, "\n")
end

-- Advisor panel -----------------------------------------------------------------------------------------------------------------
function R.BuildAdvisor()
  if adv then return adv end
  adv = CreateFrame("Frame", "RespecwiseAdvisor", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  adv:SetSize(300, 200)
  adv:SetFrameStrata("DIALOG")
  movable(adv); backdrop(adv)
  adv:Hide()
  tinsert(UISpecialFrames, "RespecwiseAdvisor")
  adv.title = adv:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  adv.title:SetPoint("TOPLEFT", 12, -10); adv.title:SetWidth(250); adv.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, adv, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  close:SetScript("OnClick", function() R.CloseAdvisor() end)
  adv.text = adv:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  adv.text:SetPoint("TOPLEFT", 12, -32); adv.text:SetWidth(276); adv.text:SetJustifyH("LEFT"); adv.text:SetJustifyV("TOP")
  adv.more = button(adv, "Price clock", 100, function() R.Show() end)
  adv.more:SetPoint("BOTTOMLEFT", 10, 10)
  -- hides itself when the confirmation is gone (a receipt stays a few seconds)
  adv.elapsed = 0
  adv:SetScript("OnUpdate", function(self, dt)
    self.elapsed = self.elapsed + (tonumber(dt) or 0)
    if self.elapsed < 0.5 then return end
    self.elapsed = 0
    R.AdvisorTick()
  end)
  return adv
end

function R.AdvisorTick()
  if not adv or not adv:IsShown() then return end
  local p = adv.p
  if R.InCombat() then adv:Hide(); return end
  if not p then adv:Hide(); return end
  if p.receipt then
    if (tonumber(R.call(GetTime)) or 0) - (p.shownAt or 0) > R.RECEIPT_TIME then adv:Hide() end
    return
  end
  if p.sample then return end
  if R.CanSeePopups() then
    local dialog, which = R.VisiblePopup()
    if which then
      p.goneAt = nil
      if dialog and adv.anchored ~= dialog then R.PlaceAdvisor() end
    else
      -- the confirmation went away: the payment event may still come (then the receipt shows), else the panel goes
      local t = tonumber(R.call(GetTime)) or 0
      p.goneAt = p.goneAt or t
      if t - p.goneAt > 3 then adv:Hide() end
    end
  end
end

function R.UpdateAdvisor()
  if not adv or not adv.p then return end
  adv.title:SetText("Respecwise: " .. R.AdvisorTitle(adv.p))
  adv.text:SetText(R.AdvisorText(adv.p))
  local h = (adv.text.GetStringHeight and tonumber(adv.text:GetStringHeight())) or 140
  adv:SetHeight(math.max(120, h + 76))
end

function R.PlaceAdvisor()
  adv:ClearAllPoints()
  local dialog = (not adv.p.sample) and R.VisiblePopup() or nil
  adv.anchored = dialog
  if dialog then
    adv:SetPoint("TOP", dialog, "BOTTOM", 0, -6)
  else
    adv:SetPoint("TOP", UIParent, "TOP", 0, -260)
  end
end

-- p: the pending confirmation (R.session.pending) or a sample. Returns true when the panel is shown.
function R.ShowAdvisor(p)
  if not p or R.Paused() or R.InCombat() then return false end
  R.BuildAdvisor()
  adv.p = p
  p.shownAt = tonumber(R.call(GetTime)) or 0
  R.PlaceAdvisor()
  R.UpdateAdvisor()
  adv:Show()
  if R.db.opts.sound and not p.sample and SOUNDKIT and PlaySound then R.call(PlaySound, SOUNDKIT.IG_MAINMENU_OPEN or 850) end
  return true
end

-- After a payment: the same panel turns into a receipt (only if it was showing, or a chat line with auto off).
function R.ShowReceipt(e)
  if not e or R.Paused() then return end
  if R.InCombat() then return end
  -- the panel of this confirmation, unless you closed it (it may have stepped aside when the popup closed)
  if adv and adv.p and not adv.p.sample and not adv.p.receipt and (adv:IsShown() or adv.p.goneAt) then
    adv.p = { receipt = e, kind = e.kind, cost = e.cost }
    adv.p.shownAt = tonumber(R.call(GetTime)) or 0
    R.UpdateAdvisor()
    adv:Show()
  elseif not R.db.opts.auto and not e.free then
    R.say(string.format("paid %s for %s. Next: %s.", R.Money(e.cost), R.KindName(e.kind), e.next and R.Money(e.next) or "?"))
  end
end

function R.CloseAdvisor()
  if adv then adv:Hide(); adv.p = nil end
end

function R.HideForCombat()
  if adv then adv:Hide() end
end

-- Main window -----------------------------------------------------------------------------------------------------------------------
function R.MainText()
  local out = {}
  local any = false
  out[#out + 1] = GOLD .. "This character|r"
  for _, kind in ipairs(R.KINDS) do
    local tr = R.Track(kind)
    if tr then
      any = true
      out[#out + 1] = "  " .. WHITE .. R.KindName(kind) .. ":|r " .. (R.ClockText(kind) or "?")
      local sched = R.Schedule(kind, 12)
      if #sched > 0 then
        local steps = {}
        for _, s in ipairs(sched) do steps[#steps + 1] = R.Money(s.c) .. " " .. GREY .. R.When(s.t) .. "|r" end
        out[#out + 1] = "    " .. table.concat(steps, "  >  ")
      end
      if tr.phase ~= "respec" then
        out[#out + 1] = GREY .. "    (the date of your last respec is unknown, so the dates are the latest it can be; /rsp paid <gold> <days ago> fixes it)|r"
      end
      if tr.lastSeen then out[#out + 1] = GREY .. "    last seen at the trainer: " .. R.Money(tr.lastSeen.c) .. " on " .. R.When(tr.lastSeen.t) .. "|r" end
    end
  end
  if not any then
    out[#out + 1] = GREY .. "  No price seen yet. Ask your class trainer to unlearn your talents and read the price "
      .. "(Cancel is fine), or type /rsp seen <gold>.|r"
  end
  if R.NumGroups() > 1 then out[#out + 1] = YELLOW .. "  Dual spec: both specs share one price.|r" end

  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Plan|r"
  if R.Track("talents") then
    for _, l in ipairs(R.PlanLines("talents", 3)) do out[#out + 1] = "  " .. l end
  else
    out[#out + 1] = GREY .. "  after the first price is seen.|r"
  end

  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Receipts|r"
  local hist = R.HistoryLines(12)
  if #hist == 0 then out[#out + 1] = GREY .. "  none yet|r" end
  for _, l in ipairs(hist) do out[#out + 1] = "  " .. l end
  local total = 0
  for _, v in pairs(R.me.spent) do total = total + v end
  if total > 0 then out[#out + 1] = GREY .. "  In all: " .. R.Money(total) .. ".|r" end

  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Your characters|r"
  for _, r in ipairs(R.AltRows()) do out[#out + 1] = "  " .. R.AltLine(r.c) end

  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "The rule, as seen|r"
  for _, kind in ipairs(R.KINDS) do
    if kind == "talents" or R.Track(kind) then
      for _, l in ipairs(R.ModelLines(kind)) do out[#out + 1] = "  " .. GREY .. l .. "|r" end
    end
  end
  return table.concat(out, "\n")
end

function R.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.header:SetText(R.StatusLine())
  ui.text:SetText(R.MainText())
  ui.child:SetHeight(math.max(1, (ui.text.GetStringHeight and tonumber(ui.text:GetStringHeight()) or 300) + 10))
end

function R.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "RespecwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(580, 440)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "RespecwiseFrame")
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Respecwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 120, -14); ui.header:SetWidth(420); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "RespecwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -50); scroll:SetSize(530, 340)
  ui.child = CreateFrame("Frame", nil, scroll); ui.child:SetSize(530, 1)
  scroll:SetScrollChild(ui.child)
  ui.text = ui.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 0, 0); ui.text:SetWidth(520); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")

  ui.refresh = button(ui, "Refresh", 80, function() R.Refresh() end)
  ui.refresh:SetPoint("BOTTOMLEFT", 12, 12)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.refresh, "RIGHT", 10, 0); help:SetWidth(460); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "/rsp when <gold> - the date it is that cheap.  /rsp plan <n>.  /rsp help for all.|r")
  ui:SetScript("OnShow", R.Refresh)
  return ui
end

function R.Show()
  if R.Paused() then R.say("paused - /rsp on to resume"); return end
  if R.InCombat() then R.say("the window opens after combat."); return end
  R.BuildUI()
  ui:Show(); R.Refresh()
end
function R.Toggle()
  R.BuildUI()
  if ui:IsShown() then ui:Hide() else R.Show() end
end

function R.HideAll()
  R.CloseAdvisor()
  if ui then ui:Hide() end
end

R.OnChange(function(what)
  if adv and adv:IsShown() and adv.p and not adv.p.receipt then R.UpdateAdvisor() end
  if not R.InCombat() then R.Refresh() end
end)
