-- Pitchwise window. Opens only when you ask (/pitch), has a close button, closes on Esc, never opens in combat and is
-- only redrawn while it is open. The buttons put the line into your chat box; you press Enter to send it.
local P = Pitchwise
local ui
local GREY, WHITE, RED, GREEN, YELLOW, BLUE = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cff8fc0e8"
P.view = { tab = "card" }
P.KIND_COLOR = { block = RED, fix = YELLOW, ok = GREEN, info = GREY }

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

-- Text ---------------------------------------------------------------------------------------------------------------------
function P.CardTabText()
  local s = P.Current()
  if not s then return GREY .. "Nothing read yet: open the window again after combat.|r" end
  local d, now = P.CurrentDest(), P.WallNow()
  local lines, checks, v = P.CardLines(s, d, now)
  local out = {}
  out[#out + 1] = (v == "block" and RED or (v == "fix" and YELLOW or GREEN)) .. lines[1] .. "|r"
  out[#out + 1] = ""
  for _, kind in ipairs({ "block", "fix", "ok", "info" }) do
    for _, c in ipairs(checks) do
      if c.kind == kind then out[#out + 1] = P.KIND_COLOR[kind] .. "  " .. P.MARK[kind] .. "  |r" .. c.text end
    end
  end
  if P.session.bagsStale then
    out[#out + 1] = ""
    out[#out + 1] = GREY .. "Some bag slots could not be read just now (an item loading or being moved); the last full read is shown.|r"
  end
  return table.concat(out, "\n")
end

function P.CharsTabText()
  local d, now = P.CurrentDest(), P.WallNow()
  local rows = P.CharRows(d, now)
  if #rows == 0 then return GREY .. "No character seen yet.|r" end
  local out = { WHITE .. d.name .. "|r" .. GREY .. " - every character as of its last login|r", "" }
  for _, r in ipairs(rows) do
    local col = r.verdict == "block" and RED or (r.verdict == "fix" and YELLOW or GREEN)
    out[#out + 1] = col .. P.CharLine(r, d, now) .. "|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "A character is read when you open Pitchwise on it and when it logs out.|r"
  return table.concat(out, "\n")
end

-- Window ---------------------------------------------------------------------------------------------------------------------
function P.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "PitchwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(540, 470)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "PitchwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Pitchwise " .. BLUE .. "- ready to apply?|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  -- destinations
  ui.dests = {}
  for i, d in ipairs(P.DEST) do
    local b = button(ui, d.short, 56, function() P.SetDest(d); P.Render() end)
    b:SetPoint("TOPLEFT", 12 + (i - 1) * 58, -32)
    b.key = d.key
    ui.dests[#ui.dests + 1] = b
  end
  ui.tabs = {}
  local x = 12
  for _, t in ipairs({ { "card", "This character" }, { "chars", "All characters" } }) do
    local b = button(ui, t[2], 120, function() P.view.tab = t[1]; P.Render() end)
    b:SetPoint("TOPLEFT", x, -58)
    b.key = t[1]
    ui.tabs[#ui.tabs + 1] = b
    x = x + 124
  end
  local scroll = CreateFrame("ScrollFrame", "PitchwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -86); scroll:SetPoint("BOTTOMRIGHT", -32, 96)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(490, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(490); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  -- the line and what to do with it
  ui.lineLabel = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  ui.lineLabel:SetPoint("BOTTOMLEFT", 12, 78)
  ui.lineLabel:SetText("Your line (only what the game confirms):")
  ui.line = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.line:SetPoint("BOTTOMLEFT", 12, 40); ui.line:SetWidth(516); ui.line:SetJustifyH("LEFT"); ui.line:SetJustifyV("TOP")
  ui.line:SetHeight(34)
  ui.toChat = button(ui, "Chat box", 100, function() P.Offer("chat") end)
  ui.toChat:SetPoint("BOTTOMLEFT", 12, 12)
  ui.toTarget = button(ui, "Whisper target", 120, function() P.Offer("target") end)
  ui.toTarget:SetPoint("LEFT", ui.toChat, "RIGHT", 6, 0)
  ui.toReply = button(ui, "Reply to last whisper", 150, function() P.Offer("reply") end)
  ui.toReply:SetPoint("LEFT", ui.toTarget, "RIGHT", 6, 0)
  ui.hint = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.hint:SetPoint("LEFT", ui.toReply, "RIGHT", 8, 0)
  ui.hint:SetText("You press Enter.")
  ui:SetScript("OnShow", function() P.Snapshot(); P.Render() end)
  return ui
end

function P.IsShown() return ui ~= nil and ui:IsShown() and true or false end

-- Redraw only while the window is open.
function P.Render()
  if not ui or not ui:IsShown() then return false end
  local d = P.CurrentDest()
  if P.view.tab == "chars" then ui.body:SetText(P.CharsTabText()) else ui.body:SetText(P.CardTabText()) end
  local s = P.Current()
  ui.line:SetText(s and (WHITE .. P.Line(s, d, P.WallNow()) .. "|r") or (GREY .. "after combat|r"))
  local target = P.TargetName()
  ui.toTarget:SetText(target and ("Whisper " .. target) or "Whisper target")
  if target then ui.toTarget:Enable() else ui.toTarget:Disable() end
  for _, b in ipairs(ui.dests) do
    if b.LockHighlight and b.UnlockHighlight then if b.key == d.key then b:LockHighlight() else b:UnlockHighlight() end end
  end
  for _, b in ipairs(ui.tabs) do
    if b.LockHighlight and b.UnlockHighlight then if b.key == P.view.tab then b:LockHighlight() else b:UnlockHighlight() end end
  end
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function P.Toggle()
  if P.InCombat() and not P.IsShown() then P.say("after combat."); return end
  P.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

function P.HideAll() if ui then ui:Hide() end end

local listening = false
function P.InitUI()
  if listening then return end
  listening = true
  P.OnChange(function(what)
    if what == "paused" and P.Paused() then P.HideAll(); return end
    if P.InCombat() and (what == "data" or what == "target") then return end
    P.Render()
  end)
end
