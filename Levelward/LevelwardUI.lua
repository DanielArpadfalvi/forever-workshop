-- Levelward windows: the guard beside the quest window (and the cover over its Complete button) and the main window
-- (room, quest log, recent XP, characters). Every window has a close button and closes on Esc. Nothing opens by
-- itself in combat.
local L = Levelward
local guard, shield, ui
local GREY, GOLD, WHITE, RED, TAN, GREEN, YELLOW, BLUE = "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cffc8a060", "|cff40c040", "|cffffd060", "|cff7fb0e0"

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

-- Guard text -------------------------------------------------------------------------------------------------------------------
function L.GuardTitle(cur)
  if cur.verdict == "ding" then return RED .. "This quest passes your level cap|r" end
  if cur.verdict == "margin" then return YELLOW .. "This quest eats your margin|r" end
  if cur.verdict == "unknown" then return YELLOW .. "Quest XP unknown|r" end
  return GREEN .. "Safe to turn in|r"
end

function L.GuardText(cur)
  local s = cur.s or L.State()
  local out = { WHITE .. (cur.title or (cur.qid and ("Quest " .. cur.qid)) or "This quest") .. "|r", "" }
  out[#out + 1] = TAN .. "Quest XP:|r " .. (cur.xp and L.Num(cur.xp) or "unknown")
  if s.active then
    out[#out + 1] = TAN .. "Your room:|r " .. (s.exact and "" or "about ") .. L.Num(s.room) .. " XP"
      .. (s.reason == "at" and (" at level " .. s.cap) or (" before you pass " .. s.cap))
    if (s.margin or 0) > 0 then out[#out + 1] = TAN .. "Margin:|r " .. L.Num(s.margin) .. " XP" end
  end
  out[#out + 1] = ""
  if cur.verdict == "ding" then
    out[#out + 1] = string.format("Turning it in makes you level %d or higher, and a level cannot be undone. "
      .. "Keep the quest in your log until you want the level (or hand it in on another character).", (s.cap or 0) + 1)
  elseif cur.verdict == "margin" then
    out[#out + 1] = string.format("You would stay at %d with %s XP left, less than the %s XP margin you asked for.",
      s.cap or 0, L.Num((s.room or 0) - (cur.xp or 0)), L.Num(s.margin or 0))
  elseif cur.verdict == "unknown" then
    out[#out + 1] = "The game does not show this quest's XP. Levelward does not block it."
  end
  if cur.override then out[#out + 1] = YELLOW .. "Unblocked: the Complete button works.|r"
  elseif cur.blocked then out[#out + 1] = GREY .. "The Complete button is covered until you choose Turn in anyway.|r"
  elseif L.Blocks(cur.verdict) and not cur.sample then out[#out + 1] = GREY .. "Blocking is off (/lvw block on).|r" end
  if cur.sample then out[#out + 1] = GREY .. "(A sample: nothing is stored.)|r" end
  return table.concat(out, "\n")
end

-- Guard panel --------------------------------------------------------------------------------------------------------------------
function L.BuildGuard()
  if guard then return guard end
  guard = CreateFrame("Frame", "LevelwardGuard", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  guard:SetSize(300, 230)
  guard:SetFrameStrata("DIALOG")
  movable(guard); backdrop(guard)
  guard:Hide()
  tinsert(UISpecialFrames, "LevelwardGuard")
  guard.title = guard:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  guard.title:SetPoint("TOPLEFT", 12, -10); guard.title:SetWidth(250); guard.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, guard, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  guard.text = guard:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  guard.text:SetPoint("TOPLEFT", 12, -32); guard.text:SetWidth(276); guard.text:SetJustifyH("LEFT"); guard.text:SetJustifyV("TOP")
  guard.keep = button(guard, "Keep the quest", 136, function()
    if guard.cur and guard.cur.sample then guard:Hide(); return end
    L.KeepQuest()
  end)
  guard.keep:SetPoint("BOTTOMLEFT", 10, 10)
  guard.anyway = button(guard, "Turn in anyway", 140, function()
    local cur = guard.cur
    if not cur then return end
    if cur.sample then
      cur.armed = cur.armed and nil or 0
      L.UpdateGuard()
      return
    end
    L.Override(cur)
  end)
  guard.anyway:SetPoint("LEFT", guard.keep, "RIGHT", 4, 0)
  return guard
end

function L.CompleteButton() return _G.QuestFrameCompleteQuestButton end

function L.BuildShield()
  if shield then return shield end
  local target = L.CompleteButton()
  if not target then return nil end
  shield = CreateFrame("Button", "LevelwardShield", target:GetParent() or UIParent)
  shield:SetAllPoints(target)
  shield:SetFrameStrata("DIALOG")
  if shield.SetFrameLevel and target.GetFrameLevel then shield:SetFrameLevel((tonumber(target:GetFrameLevel()) or 1) + 10) end
  shield:EnableMouse(true)
  local bg = shield:CreateTexture(nil, "OVERLAY")
  bg:SetAllPoints(shield)
  if bg.SetColorTexture then bg:SetColorTexture(0.05, 0.12, 0.35, 0.88) end
  shield.label = shield:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  shield.label:SetPoint("CENTER", 0, 0)
  shield.label:SetText("Levelward: level cap")
  shield:SetScript("OnClick", function()
    local cur = L.session.cur
    if cur and not L.InCombat() then L.ShowGuard(cur) end
  end)
  shield:SetScript("OnEnter", function(self)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Levelward")
      GameTooltip:AddLine("This quest would take you past your level cap. Click for details.", 1, 1, 1, true)
      GameTooltip:Show()
    end
  end)
  shield:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  shield:Hide()
  return shield
end

function L.UpdateShield()
  local cur = L.session.cur
  local want = cur and cur.blocked and not cur.override and not cur.turned and not cur.sample
  if want then
    local s = L.BuildShield()
    if s then
      s.label:SetText(cur.verdict == "margin" and "Levelward: margin" or "Levelward: level cap")
      s:Show()
    end
  elseif shield then
    shield:Hide()
  end
end

function L.UpdateGuard()
  if not guard or not guard.cur then return end
  local cur = guard.cur
  guard.title:SetText("Levelward: " .. L.GuardTitle(cur))
  guard.text:SetText(L.GuardText(cur))
  local h = (guard.text.GetStringHeight and tonumber(guard.text:GetStringHeight())) or 160
  guard:SetHeight(math.max(140, h + 80))
  if cur.override then guard.anyway:SetText("Unblocked"); guard.anyway:Disable()
  elseif cur.armed then guard.anyway:SetText("Click again to confirm"); guard.anyway:Enable()
  else guard.anyway:SetText("Turn in anyway"); guard.anyway:Enable() end
  if L.Blocks(cur.verdict) and (cur.blocked or cur.sample) then guard.anyway:Show() else guard.anyway:Hide() end
  guard.keep:SetText(cur.sample and "Close sample" or "Keep the quest")
end

function L.ShowGuard(cur)
  if not cur or L.Paused() or L.InCombat() then return false end
  L.BuildGuard()
  guard.cur = cur
  guard:ClearAllPoints()
  local qf = _G.QuestFrame
  if not cur.sample and qf and qf.IsShown and qf:IsShown() then
    guard:SetPoint("TOPLEFT", qf, "TOPRIGHT", 4, -20)
  else
    guard:SetPoint("TOP", UIParent, "TOP", 0, -140)
  end
  L.UpdateGuard()
  guard:Show()
  L.UpdateShield()
  return true
end

function L.HideGuard()
  if guard then guard:Hide(); guard.cur = nil end
  if shield then shield:Hide() end
end

-- A fight: the guard panel steps aside (the cover stays: it explains itself on mouse-over); a window you opened stays.
function L.HideForCombat()
  if guard then guard:Hide() end
end

-- Main window -----------------------------------------------------------------------------------------------------------------------
local VERDICT = { ok = GREEN .. "safe|r", margin = YELLOW .. "margin|r", ding = RED .. "past the cap|r", unknown = GREY .. "XP unknown|r", free = "" }

-- A bar of the room: "[#########-----]" relative to the level's XP. "|" is the escape character of game text, so each
-- bar is written "||".
function L.RoomBar(s, width)
  width = width or 30
  if not (s.active and s.max and s.max > 0 and s.reason == "at") then return "" end
  local used = math.max(0, math.min(width, math.floor((s.xp or 0) / s.max * width + 0.5)))
  return GREY .. "[" .. "|r" .. YELLOW .. string.rep("||", used) .. "|r" .. GREEN .. string.rep("||", width - used) .. "|r" .. GREY .. "]|r"
end

function L.MainText()
  local s = L.State()
  local out = {}
  out[#out + 1] = GOLD .. "Room|r"
  out[#out + 1] = "  " .. L.RoomText(s) .. "."
  if s.active then
    if s.reason == "at" then out[#out + 1] = "  " .. L.RoomBar(s) .. GREY .. "  " .. L.Num(s.xp) .. " / " .. L.Num(s.max) .. " XP|r" end
    if not s.exact then out[#out + 1] = GREY .. "  (\"about\": levels you have not reached yet use the original game's XP table.)|r" end
    if s.rested > 0 then out[#out + 1] = YELLOW .. "  Rested: " .. L.Num(s.rested) .. " bonus XP waiting, kills give extra.|r" end
    if L.LastKill() then
      local k = L.LastKill()
      out[#out + 1] = GREY .. "  Last kill: " .. (k.name or "?") .. ", " .. L.Num(k.xp) .. " XP.|r"
    end
    if L.me.bgXP then out[#out + 1] = GREY .. "  Last battleground: " .. L.Num(L.me.bgXP) .. " XP.|r" end
  end
  if L.me.broken then
    local b = L.me.broken
    out[#out + 1] = RED .. string.format("  Passed the cap on %s (level %d): %s %s(%s XP).|r", when(b.t), b.level or 0,
      L.SourceName(b.src), b.what and ("'" .. b.what .. "' ") or "", L.Num(b.xp or 0))
  end
  if (L.me.saves or 0) > 0 then out[#out + 1] = GREY .. "  Quests kept back so far: " .. L.me.saves .. ".|r" end

  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Quest log|r"
  if L.InCombat() then
    out[#out + 1] = GREY .. "  (after combat)|r"
  else
    local rows = L.QuestRows(s)
    if #rows == 0 then out[#out + 1] = GREY .. "  empty|r" end
    for _, r in ipairs(rows) do
      out[#out + 1] = string.format("  %s%s%s  %s", r.complete and (GREEN .. "* |r") or "  ", r.title or ("Quest " .. r.id),
        GREY .. " (" .. (r.xp and L.Num(r.xp) or "?") .. " XP)|r", VERDICT[r.verdict] or "")
    end
    if s.active and #rows > 0 then
      local pick, total = L.BestSet(rows, s.safe)
      if #pick > 0 then
        local names = {}
        for _, r in ipairs(pick) do names[#names + 1] = r.title or ("Quest " .. r.id) end
        out[#out + 1] = BLUE .. string.format("  Safe to hand in now: %s (%s XP).|r", table.concat(names, ", "), L.Num(total))
      else
        local any = false
        for _, r in ipairs(rows) do if r.complete then any = true end end
        if any then out[#out + 1] = YELLOW .. "  No finished quest fits in your room.|r" end
      end
    end
  end

  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Recent XP|r"
  if #L.me.log == 0 then out[#out + 1] = GREY .. "  none yet|r" end
  for i = 1, math.min(12, #L.me.log) do
    local e = L.me.log[i]
    out[#out + 1] = string.format("  %s%s|r  %s  %s%s", GREY, when(e.t), L.SourceName(e.src), L.Num(e.xp) .. " XP", e.what and (GREY .. "  " .. e.what .. "|r") or "")
  end

  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Your characters|r"
  for _, r in ipairs(L.AltRows()) do out[#out + 1] = "  " .. L.AltLine(r.c) end
  return table.concat(out, "\n")
end

function L.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.header:SetText(L.StatusLine())
  ui.text:SetText(L.MainText())
  ui.child:SetHeight(math.max(1, (ui.text.GetStringHeight and tonumber(ui.text:GetStringHeight()) or 300) + 10))
  local s = L.State()
  if s.level and L.me.cap ~= s.level then ui.capHere:Enable() else ui.capHere:Disable() end
  if L.me.cap then ui.capOff:Enable() else ui.capOff:Disable() end
end

function L.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "LevelwardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(560, 440)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "LevelwardFrame")
  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Levelward")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.header = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.header:SetPoint("TOPLEFT", 110, -14); ui.header:SetWidth(410); ui.header:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "LevelwardScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -50); scroll:SetSize(510, 340)
  ui.child = CreateFrame("Frame", nil, scroll); ui.child:SetSize(510, 1)
  scroll:SetScrollChild(ui.child)
  ui.text = ui.child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 0, 0); ui.text:SetWidth(500); ui.text:SetJustifyH("LEFT"); ui.text:SetJustifyV("TOP")

  ui.capHere = button(ui, "Cap at this level", 130, function() L.SetCap("here") end)
  ui.capHere:SetPoint("BOTTOMLEFT", 12, 12)
  ui.capOff = button(ui, "No cap", 80, function() L.SetCap("off") end)
  ui.capOff:SetPoint("LEFT", ui.capHere, "RIGHT", 4, 0)
  ui.refresh = button(ui, "Refresh", 80, function() L.Refresh() end)
  ui.refresh:SetPoint("LEFT", ui.capOff, "RIGHT", 4, 0)
  local help = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  help:SetPoint("LEFT", ui.refresh, "RIGHT", 10, 0); help:SetWidth(250); help:SetJustifyH("LEFT")
  help:SetText(GREY .. "* = finished. /lvw cap <level> for another level, /lvw help for all.|r")
  ui:SetScript("OnShow", L.Refresh)
  return ui
end

function L.Show()
  if L.Paused() then L.say("paused - /lvw on to resume"); return end
  if L.InCombat() then L.say("the window opens after combat."); return end
  L.BuildUI()
  ui:Show(); L.Refresh()
end
function L.Toggle()
  L.BuildUI()
  if ui:IsShown() then ui:Hide() else L.Show() end
end

function L.HideAll()
  L.HideGuard()
  if ui then ui:Hide() end
end

L.OnChange(function(what)
  if what == "guard" or what == "opts" or what == "cap" then
    if guard and guard:IsShown() then L.UpdateGuard() end
    L.UpdateShield()
  end
  if not L.InCombat() then L.Refresh() end
end)
