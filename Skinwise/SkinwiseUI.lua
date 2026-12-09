-- Skinwise window, ticket box and tooltip lines. The window opens only when you ask (/skin), has a close button, closes
-- on Esc and is redrawn only while it is open (no timers). Nothing opens by itself or in combat.
local S = Skinwise
local ui, ticket
local GREY, WHITE, RED, GREEN, YELLOW, ORANGE = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cffd9a066"
S.view = { mode = "mine" }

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

-- Text ------------------------------------------------------------------------------------------------------------------
function S.MineText(plan)
  if not plan then return GREY .. "Nothing to show yet.|r" end
  local out = {}
  if plan.unknown then
    out[#out + 1] = YELLOW .. S.SkillLine(plan) .. "|r"
    return table.concat(out, "\n")
  end
  if plan.none then
    out[#out + 1] = WHITE .. S.SkillLine(plan) .. "|r"
    out[#out + 1] = GREY .. "/skin alts shows which of your characters can skin a raid boss.|r"
    return table.concat(out, "\n")
  end
  out[#out + 1] = WHITE .. S.SkillLine(plan) .. "|r"
  local worn = S.WornBonusItems()
  if #worn > 0 then
    local parts = {}
    for _, it in ipairs(worn) do parts[#parts + 1] = it.name .. " +" .. it.bonus end
    out[#out + 1] = GREY .. "Worn: " .. table.concat(parts, ", ") .. "|r"
  end
  out[#out + 1] = ""
  local levels = {}
  for _, l in ipairs(S.LEVELS) do levels[#levels + 1] = l end
  if S.BossLevel() ~= S.BOSS_LEVEL then levels[#levels + 1] = S.BossLevel() end
  local short = false
  for _, l in ipairs(levels) do
    local text, v = S.LevelLine(plan, l)
    local c = (v.state == "ready" and GREEN) or (v.state == "swap" and (v.bank and YELLOW or WHITE)) or RED
    if v.state == "short" then short = true end
    out[#out + 1] = c .. text .. "|r"
  end
  if #plan.steps > 0 then
    out[#out + 1] = ""
    out[#out + 1] = WHITE .. "Swaps, biggest gain first:|r"
    for _, st in ipairs(plan.steps) do
      local fromBank = st.bank and st.bank > 0
      local line = "  +" .. st.gain .. "  " .. (S.GROUP_NAMES[st.group] or "Slot") .. ": " .. S.SwapText({ st }):gsub(" %+%d+$", "")
      if st.from and st.from ~= st.mh and st.from ~= st.item then
        line = line .. " instead of " .. st.from.name
        if st.from.enchant then line = line .. " (its enchant comes off with it)" end
      end
      out[#out + 1] = (fromBank and YELLOW or WHITE) .. line .. "|r"
    end
    out[#out + 1] = GREY .. "Yellow: in your bank. Skinwise never equips anything. Forever players report the bonus counts only while the item is worn, so equip it before you open the corpse.|r"
  end
  if short then
    out[#out + 1] = ""
    out[#out + 1] = GREY .. "Known ways to raise it (classic sources; Forever may have more):|r"
    for _, h in ipairs(S.HINTS) do out[#out + 1] = GREY .. "  " .. h .. "|r" end
  end
  local notes = S.Notes(plan)
  if #notes > 0 then out[#out + 1] = "" end
  for _, n in ipairs(notes) do out[#out + 1] = YELLOW .. n .. "|r" end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Rule used: level 21 and up needs level x 5 (61 = 305, 62 = 310, 63 = 315). A hidden-level (??) boss counts as level "
    .. S.BossLevel() .. " (/skin bosslevel). Forever players report a corpse can be skinned only once.|r"
  return table.concat(out, "\n")
end

local STATE_TEXT = { ready = "can skin now", swap = "can with a swap", short = "short", none = "no Skinning", noanswer = "no answer" }

function S.GroupText()
  local out = {}
  if not S.InGroup() then
    out[#out + 1] = GREY .. "You are not in a group. In a group, 'Ask group' collects the Skinning of everyone who has Skinwise with sharing on.|r"
    return table.concat(out, "\n")
  end
  out[#out + 1] = WHITE .. S.GroupLine() .. "|r"
  if S.session.query then out[#out + 1] = YELLOW .. "Collecting answers (up to a minute)...|r" end
  out[#out + 1] = ""
  local rows = S.GroupRows()
  local missing = {}
  for _, r in ipairs(rows) do
    if r.state == "noanswer" then missing[#missing + 1] = r.name
    else
      local c = (r.state == "ready" and GREEN) or (r.state == "swap" and YELLOW) or GREY
      local line = c .. r.name .. (r.self and " (you)" or "") .. "|r  " .. STATE_TEXT[r.state]
      if r.now then line = line .. string.format(" (%d now, up to %d)", r.now, r.possible) end
      out[#out + 1] = line
    end
  end
  if #missing > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GREY .. "No answer: " .. table.concat(missing, ", ") .. "|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Only Skinning numbers are shared, and only by players who turned sharing on (/skin share on). Nothing is posted to chat.|r"
  return table.concat(out, "\n")
end

function S.AltsText()
  local rows = S.AltRows()
  if #rows == 0 then return GREY .. "No characters stored yet. Each character is stored when Skinwise reads it cleanly.|r" end
  local out = { WHITE .. "Your characters (raid boss = level " .. S.BossLevel() .. ", needs " .. S.Required(S.BossLevel()) .. "):|r" }
  for _, r in ipairs(rows) do out[#out + 1] = "  " .. S.AltLine(r) end
  out[#out + 1] = GREY .. "Numbers as of each character's last login; the age is shown.|r"
  return table.concat(out, "\n")
end

function S.SeenText()
  local rows = {}
  for k, e in pairs(S.db.seen) do rows[#rows + 1] = { k = k, e = e } end
  if #rows == 0 then return GREY .. "No skinnable corpses seen yet. Hover one: its level and requirement are noted here.|r" end
  table.sort(rows, function(a, b) if a.e.level ~= b.e.level then return a.e.level > b.e.level end return a.k < b.k end)
  local out = { WHITE .. "Skinnable corpses you have seen (highest first):|r" }
  for _, r in ipairs(rows) do
    out[#out + 1] = string.format("  %s: level %d%s, needs %d%s  %s", r.k, r.e.level, r.e.assumed and " (hidden)" or "", r.e.req,
      r.e.zone and (", " .. r.e.zone) or "", GREY .. S.AgeText(r.e.at) .. "|r")
  end
  return table.concat(out, "\n")
end

-- Window -------------------------------------------------------------------------------------------------------------------
local MODES = { { "mine", "You" }, { "group", "Group" }, { "alts", "Alts" }, { "seen", "Seen" } }

function S.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "SkinwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(480, 430)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "SkinwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Skinwise " .. ORANGE .. "- can you skin it, and who can|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.modeButtons = {}
  local x = 12
  for _, m in ipairs(MODES) do
    local b = button(ui, m[2], 70, function() S.view.mode = m[1]; S.Render() end)
    b:SetPoint("TOPLEFT", x, -32)
    b.key = m[1]
    ui.modeButtons[#ui.modeButtons + 1] = b
    x = x + 74
  end
  local scroll = CreateFrame("ScrollFrame", "SkinwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -62); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(430, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(430); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.ask = button(ui, "Ask group", 100, function() S.Ask(); S.view.mode = "group"; S.Render() end)
  ui.ask:SetPoint("BOTTOMLEFT", 10, 10)
  ui.ticket = button(ui, "Ticket text", 100, function() S.ShowTicket() end)
  ui.ticket:SetPoint("LEFT", ui.ask, "RIGHT", 6, 0)
  ui.status = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.status:SetPoint("BOTTOMRIGHT", -12, 16); ui.status:SetWidth(220); ui.status:SetJustifyH("RIGHT")
  ui:SetScript("OnShow", function() if not S.InCombat() then S.Compute() end; S.Render() end)
  return ui
end

function S.IsShown() return ui ~= nil and ui:IsShown() and true or false end

function S.Render()
  if not ui or not ui:IsShown() then return false end
  local mode = S.view.mode
  local text
  if mode == "group" then text = S.GroupText()
  elseif mode == "alts" then text = S.AltsText()
  elseif mode == "seen" then text = S.SeenText()
  else
    local plan = S.session.plan
    if not S.InCombat() then plan = S.Compute() end
    text = plan and S.MineText(plan) or (GREY .. "In combat: the numbers update after the fight.|r")
  end
  ui.body:SetText(text)
  for _, b in ipairs(ui.modeButtons) do
    if b.LockHighlight and b.UnlockHighlight then if b.key == mode then b:LockHighlight() else b:UnlockHighlight() end end
  end
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  ui.status:SetText(GREY .. (S.db.opts.share and "sharing on" or "sharing off") .. "|r")
  return true
end

function S.Toggle()
  if S.InCombat() and not S.IsShown() then S.say("after combat."); return end
  S.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

-- Ticket box: the text in a box to copy (Ctrl+C). Nothing is sent anywhere.
function S.ShowTicket()
  if S.InCombat() then S.say("after combat."); return end
  if not ticket then
    ticket = CreateFrame("Frame", "SkinwiseTicketFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    ticket:SetSize(440, 220)
    ticket:SetPoint("CENTER", 0, -60)
    ticket:SetFrameStrata("HIGH")
    movable(ticket); backdrop(ticket)
    ticket:Hide()
    tinsert(UISpecialFrames, "SkinwiseTicketFrame")
    local t = ticket:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("TOPLEFT", 12, -10)
    t:SetText("Skinwise ticket text " .. GREY .. "(Ctrl+C to copy)|r")
    local close = CreateFrame("Button", nil, ticket, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
    local eb = CreateFrame("EditBox", nil, ticket)
    eb:SetMultiLine(true); eb:SetAutoFocus(false); eb:SetFontObject("ChatFontNormal")
    eb:SetPoint("TOPLEFT", 12, -34); eb:SetPoint("BOTTOMRIGHT", -12, 12)
    eb:SetScript("OnEscapePressed", function() ticket:Hide() end)
    ticket.box = eb
  end
  local text = S.TicketText()
  ticket.box:SetText(text)
  ticket.text = text
  ticket:Show()
  if ticket.box.HighlightText then ticket.box:HighlightText() end
  if ticket.box.SetFocus then ticket.box:SetFocus() end
end

function S.TicketShown() return ticket ~= nil and ticket:IsShown() and true or false end

function S.HideAll()
  if ui then ui:Hide() end
  if ticket then ticket:Hide() end
end

-- Tooltip --------------------------------------------------------------------------------------------------------------------
local function tooltipLines(tt, data)
  local out = {}
  if type(data) == "table" and type(data.lines) == "table" then
    for i = 1, math.min(#data.lines, 30) do
      local l = data.lines[i]
      if type(l) == "table" then out[#out + 1] = l.leftText end
    end
    if #out > 0 then return out end
  end
  local name = tt.GetName and tt:GetName()
  if type(name) == "string" and not S.isSecret(name) then
    for i = 1, 30 do
      local fs = _G[name .. "TextLeft" .. i]
      if not fs then break end
      out[#out + 1] = fs.GetText and fs:GetText() or nil
    end
  end
  return out
end

function S.OnUnitTooltip(tt, data)
  if tt ~= GameTooltip then return end
  if type(tt.GetUnit) ~= "function" then return end
  local ok, _, unit = pcall(tt.GetUnit, tt)
  if not ok then return end
  unit = S.str(unit)
  if not unit then return end
  local line = S.UnitLine(unit, tooltipLines(tt, data))
  if not line then return end
  tt:AddLine(line, 0.85, 0.63, 0.4, true)
  return true
end

local hooked = false
function S.HookTooltip()
  if hooked then return end
  hooked = true
  -- the 12.x client has no OnTooltipSetUnit; it uses TooltipDataProcessor
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt, data) pcall(S.OnUnitTooltip, tt, data) end)
    return
  end
  if GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(self) pcall(S.OnUnitTooltip, self) end)
  end
end

function S.InitUI()
  S.HookTooltip()
  S.OnChange(function(what)
    if what == "paused" and S.Paused() then S.HideAll(); return end
    if S.InCombat() and what == "data" then return end
    S.Render()
  end)
end
