-- Resistwise window and tooltip lines. The window opens only when you ask (/resist), has a close button, closes on Esc,
-- and is only redrawn while it is open (no timers). Nothing opens by itself, in combat or out of it.
local R = Resistwise
local ui
local GREY, WHITE, RED, GREEN, YELLOW, ORANGE = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cffff9f60"
R.view = { school = "fire", mode = "mine" }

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
function R.MineText(plan)
  if not plan then return GREY .. "Nothing to show yet.|r" end
  local s = plan.school
  local out = {}
  if plan.estimated then
    out[#out + 1] = WHITE .. string.format("%s from your gear: %d", s.name, plan.gear) .. "|r"
    out[#out + 1] = GREY .. "Your total could not be read (it is hidden in combat); buffs and auras are not in this number.|r"
  else
    out[#out + 1] = WHITE .. string.format("%s now: %d", s.name, plan.current) .. "|r"
    if plan.other < 0 then
      out[#out + 1] = GREY .. string.format("from the gear you wear (enchants included) %d, %d less from other sources (a debuff such as a curse, or worn gear that gives nothing right now)",
        plan.gear, -plan.other) .. "|r"
    else
      out[#out + 1] = GREY .. string.format("from the gear you wear (enchants included) %d, from other sources %d (buffs, auras, totems, talents, race)",
        plan.gear, plan.other) .. "|r"
    end
  end
  if #plan.steps > 0 then
    out[#out + 1] = GREEN .. string.format("With what you own: up to %d (+%d).", plan.possible, plan.possible - plan.current) .. "|r"
  else
    out[#out + 1] = GREY .. "Nothing in your bags or bank raises it." .. "|r"
  end
  local t = R.TargetLine(plan)
  if t then out[#out + 1] = ((plan.current >= (plan.target or 0)) and GREEN or (plan.reach and YELLOW or RED)) .. t .. "|r" end
  local lvl = R.BossLevel()
  local nowM, posM = R.Mitigation(plan.current, lvl), R.Mitigation(plan.possible, lvl)
  local est = string.format("Classic estimate against a level %d enemy: about %s less %s damage on average now", lvl, R.Pct(nowM), s.name:lower())
  if plan.possible > plan.current then est = est .. string.format(", %s at %d", R.Pct(posM), plan.possible) end
  out[#out + 1] = GREY .. est .. ". Forever has not published its formula, so treat it as a rough guide.|r"
  out[#out + 1] = ""
  if #plan.steps > 0 then
    out[#out + 1] = WHITE .. "Swaps, biggest gain first:|r"
    for i, st in ipairs(plan.steps) do
      local inTarget = plan.target and plan.toTarget and i <= plan.toTarget and plan.current < plan.target
      local fromBank = (st.item and st.item.where == "bank") or (st.oh and st.oh.where == "bank")
      local c = fromBank and YELLOW or WHITE
      out[#out + 1] = c .. "  " .. R.StepLine(st, s.key) .. (inTarget and (GREEN .. "  - for your target") or "") .. "|r"
    end
    out[#out + 1] = GREY .. "Yellow: in your bank. Resistwise never equips anything; swap by hand and check the other stats.|r"
    out[#out + 1] = ""
  end
  local n, known = R.ConsumableCount(s.key)
  if R.CONSUMABLES[s.key] then
    out[#out + 1] = (known and GREY or YELLOW) .. string.format("%s protection potions and Juju in your bags: %s.", s.name,
      known and tostring(n) or "unknown") .. "|r"
  end
  for _, note in ipairs(R.Notes(plan)) do out[#out + 1] = YELLOW .. note .. "|r" end
  return table.concat(out, "\n")
end

function R.GroupText(schoolKey)
  local out = {}
  local s = R.BY_KEY[schoolKey]
  if not R.InGroup() then
    out[#out + 1] = GREY .. "You are not in a group. In a group, 'Ask group' collects the numbers of everyone who has Resistwise with sharing on.|r"
    return table.concat(out, "\n")
  end
  out[#out + 1] = WHITE .. R.GroupLine(schoolKey) .. "|r"
  if R.session.query then out[#out + 1] = YELLOW .. "Collecting answers (up to a minute)...|r" end
  out[#out + 1] = ""
  local target = R.me.targets[schoolKey]
  local rows = R.GroupRows(schoolKey)
  local missing = {}
  for _, r in ipairs(rows) do
    if r.answered then
      local c = r.below and RED or WHITE
      local line = string.format("%s%-16s|r  %s now %d, up to %d with own gear", c, r.name .. (r.self and " (you)" or ""), s.name, r.now, r.pos)
      if target and r.below and r.pos >= target then line = line .. GREEN .. "  - can reach " .. target .. "|r" end
      out[#out + 1] = line
    else
      missing[#missing + 1] = r.name
    end
  end
  if #missing > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GREY .. "No answer: " .. table.concat(missing, ", ") .. "|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Only numbers are shared, and only by players who turned sharing on (/resist share on).|r"
  return table.concat(out, "\n")
end

-- Window ---------------------------------------------------------------------------------------------------------------------
function R.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "ResistwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(470, 420)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "ResistwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Resistwise " .. ORANGE .. "- resistances you have and could have|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.schoolButtons = {}
  local x = 12
  for _, s in ipairs(R.SCHOOLS) do
    local b = button(ui, s.name, 70, function() R.view.school = s.key; R.Render() end)
    b:SetPoint("TOPLEFT", x, -32)
    b.key = s.key
    ui.schoolButtons[#ui.schoolButtons + 1] = b
    x = x + 74
  end
  local scroll = CreateFrame("ScrollFrame", "ResistwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -62); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(420, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(420); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.mode = button(ui, "Group", 90, function()
    R.view.mode = (R.view.mode == "mine") and "group" or "mine"
    R.Render()
  end)
  ui.mode:SetPoint("BOTTOMLEFT", 10, 10)
  ui.ask = button(ui, "Ask group", 100, function() R.Ask(); R.Render() end)
  ui.ask:SetPoint("LEFT", ui.mode, "RIGHT", 6, 0)
  ui.status = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.status:SetPoint("BOTTOMRIGHT", -12, 16); ui.status:SetWidth(230); ui.status:SetJustifyH("RIGHT")
  ui:SetScript("OnShow", function() R.Compute(); R.Render() end)
  return ui
end

function R.IsShown() return ui ~= nil and ui:IsShown() and true or false end

-- Redraw only while the window is open.
function R.Render()
  if not ui or not ui:IsShown() then return false end
  local key = R.view.school
  if R.view.mode == "group" then
    ui.body:SetText(R.GroupText(key))
    ui.mode:SetText("My numbers")
  else
    local plan = (not R.InCombat()) and R.GetPlan(key) or R.session.plans[key]
    ui.body:SetText(plan and R.MineText(plan) or (GREY .. "In combat: the numbers update after the fight.|r"))
    ui.mode:SetText("Group")
  end
  for _, b in ipairs(ui.schoolButtons) do
    if b.LockHighlight and b.UnlockHighlight then if b.key == key then b:LockHighlight() else b:UnlockHighlight() end end
  end
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  ui.status:SetText(GREY .. (R.db.opts.share and "sharing on" or "sharing off") .. "|r")
  return true
end

function R.Toggle()
  if R.InCombat() and not R.IsShown() then R.say("after combat."); return end
  R.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

function R.HideAll() if ui then ui:Hide() end end

-- The window is something you opened yourself: it stays in combat, but is not redrawn there.
function R.HideForCombat() end

-- Tooltip ---------------------------------------------------------------------------------------------------------------------
function R.OnTooltip(tt)
  if tt ~= GameTooltip and tt ~= _G.ItemRefTooltip then return end
  if not tt or type(tt.GetItem) ~= "function" then return end
  local ok, _, link = pcall(tt.GetItem, tt)
  if not ok then return end
  local line = R.TooltipText(R.str(link))
  if not line then return end
  tt:AddLine(line, 1, 0.62, 0.38)
  return true
end

local hooked = false
function R.HookTooltip()
  if hooked then return end
  hooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) pcall(R.OnTooltip, tt) end)
    return
  end
  for _, tt in ipairs({ GameTooltip, _G.ItemRefTooltip }) do
    if tt and tt.HookScript then
      pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) pcall(R.OnTooltip, self) end)
    end
  end
end

function R.InitUI()
  R.HookTooltip()
  R.OnChange(function(what)
    if what == "paused" and R.Paused() then R.HideAll(); return end
    if R.InCombat() and what == "data" then return end
    R.Render()
  end)
end
