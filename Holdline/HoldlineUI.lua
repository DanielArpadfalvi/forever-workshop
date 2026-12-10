-- Holdline window and tooltip line. The window opens only when you ask (/holdline), never in combat, has a close button,
-- closes on Esc, and is only redrawn while it is open (no timers while idle).
local H = Holdline
local ui
local GREY, WHITE, RED, GREEN, YELLOW, BLUE = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cff7fb2ff"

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
local function pct(v) return string.format("%.1f%%", v or 0) end

function H.TableText(plan, av, stale)
  local out = {}
  local lvl = plan.level or H.EnemyLevel()
  if not av then
    out[#out + 1] = GREY .. "Attack table: your dodge, parry and block chances are not readable right now.|r"
    return out
  end
  local shield = H.HasShield(H.session.inv)
  local t = H.AttackTable(plan.current, av, lvl, H.PlayerLevel(), 0, shield)
  if not t then return out end
  out[#out + 1] = WHITE .. string.format("Estimated attack table, level %d enemy%s:", lvl, stale and " (from before the fight)" or "") .. "|r"
  out[#out + 1] = "  " .. H.TableLine(t)
  local notes = {}
  if t.critFree then notes[#notes + 1] = GREEN .. "no crits" .. "|r"
  else notes[#notes + 1] = YELLOW .. "crit " .. pct(t.raw.crit) .. " before the table is full|r" end
  if t.crushPossible then
    if t.uncrushable then notes[#notes + 1] = GREEN .. "no crushing blows" .. "|r"
    else notes[#notes + 1] = "crushing " .. pct(t.crush) end
  end
  out[#out + 1] = "  " .. table.concat(notes, ", ")
  if H.PlayerClass() == "WARRIOR" and shield then
    local sb = H.AttackTable(plan.current, av, lvl, H.PlayerLevel(), 75, true)
    out[#out + 1] = "  " .. GREY .. "With Shield Block up (+75% block):|r " .. H.TableLine(sb)
  end
  out[#out + 1] = GREY .. "Classic formulas; Forever has not published its own, so these are estimates. Guilds differ on how much the defense target matters: some say block from Shield Block (or Holy Shield) pushes crits and crushing blows off the table while it is up, others want no crits at any time. Both views are shown; the choice is yours and your raid's.|r"
  return out
end

function H.WindowText(plan)
  if not plan then
    if H.InCombat() then return GREY .. "In combat: the numbers update after the fight.|r" end
    return GREY .. "Nothing to show yet.|r"
  end
  local out = {}
  local reached = plan.need <= 0
  out[#out + 1] = (reached and GREEN or WHITE) .. H.HeadLine(plan) .. "|r"
  if not plan.estimated and plan.base and plan.gearApi then
    out[#out + 1] = GREY .. string.format("Base %d (skill and talents) + %d from gear.", plan.base, plan.gearApi) .. "|r"
  end
  local t, custom = H.Target()
  if custom then
    out[#out + 1] = GREY .. string.format("Your own target. Against a level %d enemy no crits land at %d (/holdline target off).", plan.level, H.CapFor(plan.level)) .. "|r"
  else
    out[#out + 1] = GREY .. string.format("%d defense: a level %d enemy can no longer land a critical strike (classic formula: 5%% minus 0.04%% per point above its skill of %d).", t, plan.level, 5 * plan.level) .. "|r"
  end
  local tl = H.TargetLine(plan)
  if tl then out[#out + 1] = (plan.reach and YELLOW or RED) .. tl .. "|r" end
  out[#out + 1] = ""
  if plan.need > 0 and plan.reach and #plan.steps > 0 then
    out[#out + 1] = WHITE .. "Cheapest way to the target (fewest lost points):|r"
    for _, o in ipairs(plan.steps) do out[#out + 1] = (o.bank and YELLOW or GREEN) .. "  " .. H.StepLine(o) .. "|r" end
    out[#out + 1] = ""
  end
  if #plan.best > 0 then
    out[#out + 1] = WHITE .. string.format("Best defense swap per slot (all of them: %d):", plan.possible) .. "|r"
    for _, o in ipairs(plan.best) do out[#out + 1] = (o.bank and YELLOW or WHITE) .. "  " .. H.StepLine(o) .. "|r" end
    out[#out + 1] = GREY .. "Yellow: in your bank. Lost points: Sta, Str and Agi count 1 each, 1% hit, dodge, parry or block 10, 10 armor 1.|r"
  elseif (plan.loading or 0) > 0 or (plan.blocked or 0) > 0 or plan.incomplete then
    out[#out + 1] = GREY .. "No defense swap found yet: some items are not readable yet (see below).|r"
  else
    out[#out + 1] = GREY .. "Nothing in your bags or bank adds defense over what you wear.|r"
  end
  if #plan.enchants > 0 then
    out[#out + 1] = ""
    out[#out + 1] = WHITE .. "Enchants (+5 Defense each since the Dec 9 hotfix):|r"
    for _, en in ipairs(plan.enchants) do out[#out + 1] = "  " .. H.EnchantLine(en) end
  end
  out[#out + 1] = ""
  for _, l in ipairs(H.TableText(plan, plan.av, H.InCombat())) do out[#out + 1] = l end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Armor potions and elixirs (Greater Stoneshield, Superior Defense) add armor, not defense: they do not change the crit numbers.|r"
  out[#out + 1] = GREY .. "Holdline never equips anything. Swap by hand; Gearwise (/gearwise save <name>) can keep the set once you wear it.|r"
  for _, n in ipairs(H.Notes(plan)) do out[#out + 1] = YELLOW .. n .. "|r" end
  return table.concat(out, "\n")
end

-- Window ---------------------------------------------------------------------------------------------------------------------
function H.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "HoldlineFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(560, 460)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "HoldlineFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Holdline " .. BLUE .. "- defense for raid tanking|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "HoldlineScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(510, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(510); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.level = button(ui, "Enemy level 63", 130, function()
    if H.InCombat() then return end
    local l = H.EnemyLevel() - 1
    if l < H.MIN_LEVEL then l = H.MAX_LEVEL end
    H.me.level = (l ~= H.DEFAULT_LEVEL) and l or nil
    H.session.plan = nil
    H.Render()
  end)
  ui.level:SetPoint("BOTTOMLEFT", 10, 10)
  ui.status = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.status:SetPoint("BOTTOMRIGHT", -12, 16); ui.status:SetWidth(330); ui.status:SetJustifyH("RIGHT")
  ui:SetScript("OnShow", function() H.Render() end)
  return ui
end

function H.IsShown() return ui ~= nil and ui:IsShown() and true or false end

-- Redraw only while the window is open; in combat the last plan stays (it is not read again there).
function H.Render()
  if not ui or not ui:IsShown() then return false end
  local plan = H.GetPlan()
  ui.body:SetText(H.WindowText(plan))
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  ui.level:SetText("Enemy level " .. H.EnemyLevel())
  local _, custom = H.Target()
  ui.status:SetText(GREY .. (custom and "own target" or "target from enemy level") .. " - /holdline help|r")
  return true
end

function H.Toggle()
  if H.InCombat() and not H.IsShown() then H.say("after combat."); return end
  H.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

function H.HideAll() if ui then ui:Hide() end end

-- Tooltip ---------------------------------------------------------------------------------------------------------------------
function H.OnTooltip(tt)
  if tt ~= GameTooltip and tt ~= _G.ItemRefTooltip then return end
  if not tt or type(tt.GetItem) ~= "function" then return end
  local ok, _, link = pcall(tt.GetItem, tt)
  if not ok then return end
  local line = H.TooltipText(H.str(link))
  if not line then return end
  tt:AddLine(line, 0.5, 0.7, 1)
  return true
end

local hooked = false
function H.HookTooltip()
  if hooked then return end
  hooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt) pcall(H.OnTooltip, tt) end)
    return
  end
  for _, tt in ipairs({ GameTooltip, _G.ItemRefTooltip }) do
    if tt and tt.HookScript then
      pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) pcall(H.OnTooltip, self) end)
    end
  end
end

function H.InitUI()
  H.HookTooltip()
  H.OnChange(function(what)
    if what == "paused" and H.Paused() then H.HideAll(); return end
    if H.InCombat() then return end
    H.Render()
  end)
end
