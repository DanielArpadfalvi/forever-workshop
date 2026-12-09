-- Aimward window and copy box.
-- Opens only when you ask (/aim). Four views: Check (can your buffs go to an NPC, with a fix button per cause), Settings
-- (every watched setting, its meaning, the game default, your value and who changed it last), Changes (since last time
-- and the log) and Misfires. Every frame has a close button and closes on Esc; nothing opens in combat and the window
-- hides when a fight starts; it is only redrawn while shown. No timers.
local L = Aimward
local ui, copy
local GREY, WHITE, RED, GREEN, YELLOW, BLUE = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cff80c0ff"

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
  b:SetSize(w or 110, 22)
  b:SetText(text)
  return b
end
-- Text from saved data or other addons is shown as text: a "|" can never start an escape sequence.
local function esc(s) return (tostring(s or ""):gsub("|", "||")) end

-- Views ------------------------------------------------------------------------------------------------------------------------
L.VIEWS = { "check", "settings", "changes", "misfires" }
L.VIEW_LABEL = { check = "Check", settings = "Settings", changes = "Changes", misfires = "Misfires" }

function L.CheckText()
  local lines, kind, findings = L.CheckLines()
  local c = kind == "bad" and RED or kind == "ok" and GREEN or YELLOW
  local out = { c .. esc(lines[1]) .. "|r", "" }
  local any = false
  for _, f in ipairs(findings) do
    if f.state == true then
      any = true
      local tag = f.rule.level == "cause" and (RED .. "cause|r") or f.rule.level == "reported" and (YELLOW .. "reported by players|r") or (GREY .. "good to know|r")
      local s = "   " .. tag .. "  " .. WHITE .. esc(f.text) .. "|r"
      if f.misfires > 0 then s = s .. "  " .. RED .. "Seen on this character: " .. L.Times(f.misfires) .. ".|r" end
      out[#out + 1] = s
    elseif f.state == nil and L.NPC_CAUSES[f.rule.id] then
      out[#out + 1] = "   " .. GREY .. (f.known and ("cannot tell whether " .. f.rule.c .. " is active: the gamepad setting cannot be read")
        or ("cannot read " .. f.rule.c .. " on this client")) .. "|r"
    end
  end
  if not any then out[#out + 1] = GREY .. "   No targeting setting worth a note is on.|r" end
  local diffs = L.MineDiffs()
  if #diffs > 0 then
    out[#out + 1] = ""
    out[#out + 1] = YELLOW .. L.plural(#diffs, "setting") .. " differ from the values you saved:|r"
    for i, d in ipairs(diffs) do
      if i > 6 then out[#out + 1] = GREY .. "   and " .. (#diffs - 6) .. " more (Settings)|r"; break end
      out[#out + 1] = "   " .. esc(d.c) .. ": " .. esc(L.Meaning(d.c, d.now)) .. GREY .. ", yours " .. esc(L.Meaning(d.c, d.want)) .. "|r"
    end
  end
  local login = L.LoginLines()
  if #login > 0 then
    out[#out + 1] = ""
    out[#out + 1] = YELLOW .. "Changed since you last played this character:|r"
    for i, l in ipairs(login) do
      if i > 6 then out[#out + 1] = GREY .. "   and " .. (#login - 6) .. " more (Changes)|r"; break end
      out[#out + 1] = "   " .. esc(l)
    end
  end
  local m = L.MisfireLines(3)
  if #m > 0 then
    out[#out + 1] = ""
    out[#out + 1] = YELLOW .. "Latest buffs and heals that went to an NPC:|r"
    for _, l in ipairs(m) do out[#out + 1] = "   " .. esc(l) end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "A fix button changes that one setting, only when you click it, and never in combat. A macro such as /cast [@target,help,nodead][@player] Spell also keeps a buff off NPCs.|r"
  return table.concat(out, "\n")
end

function L.SettingsText()
  local out = {}
  local rows = L.SettingRows()
  for _, g in ipairs(L.GROUPS) do
    out[#out + 1] = BLUE .. g.label .. "|r"
    for _, r in ipairs(rows) do
      if r.e.g == g.id then
        local c = r.missing and GREY or r.changed and YELLOW or WHITE
        out[#out + 1] = "   " .. c .. esc(L.SettingText(r)) .. "|r"
      end
    end
    out[#out + 1] = ""
  end
  out[#out + 1] = GREY .. "Yellow: not the game default. Defaults come from the game itself. \"Not on this client\": the game does not have that setting.|r"
  return table.concat(out, "\n")
end

function L.ChangesText()
  local out = {}
  local login = L.LoginLines()
  if L.session.baselineDone then
    out[#out + 1] = WHITE .. "Since you last played this character:|r"
    if #login == 0 then out[#out + 1] = GREY .. "   nothing changed|r" end
    for _, l in ipairs(login) do out[#out + 1] = "   " .. esc(l) end
    out[#out + 1] = ""
  end
  local lines = L.ChangeLines(120, true)
  out[#out + 1] = WHITE .. "Change log, this character (newest first)|r"
  if #lines == 0 then out[#out + 1] = GREY .. "   nothing written down yet|r" end
  for _, l in ipairs(lines) do out[#out + 1] = "   " .. esc(l) end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "\"by\" is read from the call stack when the change happens. A change made before Aimward loaded, by the game itself or by an addon that loads earlier, cannot be named.|r"
  return table.concat(out, "\n")
end

function L.MisfiresText()
  local out = { WHITE .. "Buffs and heals that went to an NPC, out of combat (newest first)|r" }
  local lines = L.MisfireLines(100)
  if #lines == 0 then out[#out + 1] = GREY .. "   none recorded on this character|r" end
  for _, l in ipairs(lines) do out[#out + 1] = "   " .. esc(l) end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Recorded only when you had no friendly target, the spell is a helpful one, and its target was an NPC that was your soft target, your interact target or under your mouse. Fights are not watched.|r"
  return table.concat(out, "\n")
end

-- Fix buttons for the active causes, NPC causes first.
function L.FixChoices()
  local out = {}
  local findings = L.Diagnose()
  for pass = 1, 2 do
    for _, f in ipairs(findings) do
      local npc = L.NPC_CAUSES[f.rule.id] == true
      if f.state == true and f.rule.fix and ((pass == 1) == npc) then out[#out + 1] = f.rule end
    end
  end
  return out
end

-- Window ---------------------------------------------------------------------------------------------------------------------
function L.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "AimwardFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(600, 460)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "AimwardFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Aimward " .. BLUE .. "- where do your spells go?|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.tabs = {}
  local prev
  for _, v in ipairs(L.VIEWS) do
    local b = button(ui, L.VIEW_LABEL[v], 90)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 12, -30) end
    b:SetScript("OnClick", function() ui.view = v; L.Render() end)
    ui.tabs[v] = b
    prev = b
  end
  local scroll = CreateFrame("ScrollFrame", "AimwardScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -60); scroll:SetPoint("BOTTOMRIGHT", -32, 72)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(550, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(550); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  -- two fix buttons (Check view), then the general buttons
  ui.fix = {}
  for i = 1, 2 do
    local b = button(ui, "Fix", 180)
    if i == 1 then b:SetPoint("BOTTOMLEFT", 12, 40) else b:SetPoint("LEFT", ui.fix[1], "RIGHT", 8, 0) end
    b:SetScript("OnClick", function(self)
      local rule = self.rule   -- the redraw after the change can clear it
      if not rule then return end
      local ok, why, v = L.Fix(rule.id)
      if ok then L.say(rule.c .. " is now " .. L.Meaning(rule.c, v) .. ".")
      elseif why == "combat" then L.say("after combat.")
      else L.say("not changed: the game did not take the new value.") end
      L.Render()
    end)
    b:Hide()
    ui.fix[i] = b
  end
  ui.mine = button(ui, "Save as mine", 120)
  ui.mine:SetPoint("BOTTOMLEFT", 12, 12)
  ui.mine:SetScript("OnClick", function()
    if L.InCombat() then L.say("after combat."); return end
    local n = L.RememberMine()
    L.say(n > 0 and ("remembered " .. L.plural(n, "setting") .. " as yours.") or "nothing could be read; your saved values were kept.")
    L.Render()
  end)
  ui.put = button(ui, "Put mine back", 120)
  ui.put:SetPoint("LEFT", ui.mine, "RIGHT", 8, 0)
  ui.put:SetScript("OnClick", function()
    local done, refused = L.PutBack("self")
    if not done then L.say("after combat."); return end
    L.say("put back " .. L.plural(#done, "setting") .. (#refused > 0 and ("; the game refused " .. table.concat(refused, ", ")) or "") .. ".")
    L.Render()
  end)
  ui.copyb = button(ui, "Copy report", 110)
  ui.copyb:SetPoint("LEFT", ui.put, "RIGHT", 8, 0)
  ui.copyb:SetScript("OnClick", function() L.ShowCopy() end)
  ui.view = "check"
  ui:SetScript("OnShow", function() L.Render() end)
  return ui
end

function L.IsShown() return ui ~= nil and ui:IsShown() and true or false end
function L.GetUI() return ui end

function L.Render()
  if not ui or not ui:IsShown() then return false end
  local v = ui.view or "check"
  local text = v == "settings" and L.SettingsText() or v == "changes" and L.ChangesText() or v == "misfires" and L.MisfiresText() or L.CheckText()
  ui.body:SetText(text)
  for name, b in pairs(ui.tabs) do if b.SetEnabled then b:SetEnabled(name ~= v) end end
  local choices = v == "check" and L.FixChoices() or {}
  for i, b in ipairs(ui.fix) do
    local r = choices[i]
    b.rule = r
    if r then b:SetText(r.fixLabel); b:Show() else b:Hide() end
  end
  local diffs = L.MineDiffs()
  if ui.put.SetEnabled then ui.put:SetEnabled(#diffs > 0 and not L.InCombat()) end
  ui.put:SetText(#diffs > 0 and ("Put mine back (" .. #diffs .. ")") or "Put mine back")
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function L.Toggle(view)
  if L.InCombat() and not L.IsShown() then L.say("after combat."); return end
  L.BuildUI()
  if ui:IsShown() and not view then ui:Hide() else ui.view = view or "check"; if ui:IsShown() then L.Render() else ui:Show() end end
end

-- Copy box ----------------------------------------------------------------------------------------------------------------------
function L.BuildCopy()
  if copy then return copy end
  copy = CreateFrame("Frame", "AimwardCopy", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  copy:SetSize(500, 320)
  copy:SetPoint("CENTER", 0, 0)
  copy:SetFrameStrata("DIALOG")
  movable(copy); backdrop(copy)
  copy:Hide()
  tinsert(UISpecialFrames, "AimwardCopy")
  local t = copy:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  t:SetPoint("TOPLEFT", 10, -8)
  t:SetText("Aimward - press Ctrl+C to copy")
  local close = CreateFrame("Button", nil, copy, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "AimwardCopyScroll", copy, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 10, -28); scroll:SetPoint("BOTTOMRIGHT", -30, 10)
  local edit = CreateFrame("EditBox", nil, scroll)
  edit:SetMultiLine(true); edit:SetAutoFocus(false); edit:SetFontObject("GameFontHighlightSmall"); edit:SetWidth(450)
  edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  -- the text is for copying only: typing puts it back
  edit:SetScript("OnTextChanged", function(self, user) if user then self:SetText(copy.text or ""); self:HighlightText() end end)
  scroll:SetScrollChild(edit)
  copy.edit = edit
  return copy
end

function L.ShowCopy()
  if L.InCombat() then L.say("after combat."); return false end
  L.BuildCopy()
  copy.text = L.CopyText()
  copy.edit:SetText(copy.text)
  copy:Show()
  copy.edit:SetFocus()
  copy.edit:HighlightText()
  return true
end
function L.CopyShown() return copy ~= nil and copy:IsShown() and true or false end

local listening = false
function L.InitUI()
  if listening then return end
  listening = true
  L.OnChange(function(what)
    if what == "paused" then
      if L.Paused() then if ui then ui:Hide() end; if copy then copy:Hide() end end
      return
    end
    if what == "combat" then
      if L.InCombat() then
        if ui then ui:Hide() end
        if copy then copy:Hide() end
      end
      return
    end
    if L.InCombat() then return end
    L.Render()
  end)
end
