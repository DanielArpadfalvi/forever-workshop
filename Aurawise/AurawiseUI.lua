-- Aurawise window: one row per paladin (group, aura, judgement, Divine Intervention, Lay on Hands),
-- the problems the plan has, and the buttons to fill, share, post and whisper it.
local A = Aurawise
local ui
local ROW_H = 20

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cfff58cba"
end

-- next / previous key in a list, with "none" (nil) at the end
local function cycle(list, cur, back)
  local keys = {}
  for _, x in ipairs(list) do keys[#keys + 1] = x.key end
  keys[#keys + 1] = false
  local idx = #keys
  for i, k in ipairs(keys) do if k == (cur or false) then idx = i end end
  idx = back and (idx - 2) % #keys + 1 or idx % #keys + 1
  return keys[idx] or nil
end
A.Cycle = cycle

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Frame", nil, ui)
  r:SetSize(470, ROW_H)
  r:SetPoint("TOPLEFT", 12, -78 - (i - 1) * ROW_H)
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.name:SetPoint("LEFT", 2, 0); r.name:SetWidth(120); r.name:SetJustifyH("LEFT")
  r.aura = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
  r.aura:SetSize(96, 18); r.aura:SetPoint("LEFT", 124, 0)
  r.aura:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.aura:SetScript("OnClick", function(_, mouse)
    local plan = A.Plan()
    plan.aura[r.pal] = cycle(A.AURAS, plan.aura[r.pal], mouse == "RightButton")
    A.SetPlan(plan, A.Me())
  end)
  r.judge = CreateFrame("Button", nil, r, "UIPanelButtonTemplate")
  r.judge:SetSize(76, 18); r.judge:SetPoint("LEFT", 224, 0)
  r.judge:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.judge:SetScript("OnClick", function(_, mouse)
    local plan = A.Plan()
    plan.judge[r.pal] = cycle(A.JUDGES, plan.judge[r.pal], mouse == "RightButton")
    A.SetPlan(plan, A.Me())
  end)
  r.info = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.info:SetPoint("LEFT", 306, 0); r.info:SetWidth(164); r.info:SetJustifyH("LEFT")
  ui.rows[i] = r
  return r
end

-- The text of one row (also used by the tests).
function A.RowText(p, plan, current)
  local i = A.Info(p.name)
  local name = (IsInRaid and IsInRaid() and ("|cff999999G" .. p.group .. "|r ") or "") .. classColor("PALADIN") .. p.name .. "|r"
    .. ((p.name == A.Me() or A.info[p.name]) and "" or " |cff999999(no addon)|r")
  local bits = {}
  if plan.di[p.name] then
    local warn = i and (i.symbols == 0 or (i.diLeft or 0) > 0)
    bits[#bits + 1] = (warn and "|cffff6060" or "|cff8fce00") .. "DI>" .. plan.di[p.name] .. "|r"
  end
  if plan.loh[p.name] then
    local cd = i and (i.lohLeft or 0) > 0
    bits[#bits + 1] = (cd and "|cffffa040" or "|cff8fce00") .. "LoH>" .. plan.loh[p.name] .. "|r"
  end
  local cur = current and current(p.name)
  local want = plan.aura[p.name]
  if cur and want and cur ~= want then bits[#bits + 1] = "|cffff6060now " .. A.AURA[cur].short .. "|r"
  elseif cur and not want then bits[#bits + 1] = "|cff999999now " .. A.AURA[cur].short .. "|r" end
  return name, table.concat(bits, " ")
end

function A.Refresh()
  if not ui or not ui:IsShown() then return end
  local roster = A.Roster()
  local plan = A.Plan()
  local current = A.CurrentFn()
  local pals = A.Paladins(roster)
  local prof = A.PROFILES[A.db.profile] or A.PROFILES.raid
  ui.profile:SetText(prof.label)
  ui.by:SetText(plan.by and ("plan by " .. plan.by) or "")
  for i, p in ipairs(pals) do
    if i > 16 then break end
    local r = getRow(i)
    r.pal = p.name
    local name, info = A.RowText(p, plan, current)
    r.name:SetText(name)
    r.aura:SetText(plan.aura[p.name] and A.AURA[plan.aura[p.name]].short or "-")
    r.judge:SetText(plan.judge[p.name] and A.JUDGE[plan.judge[p.name]].short or "-")
    r.info:SetText(info)
    r:Show()
  end
  for i = math.min(#pals, 16) + 1, #ui.rows do ui.rows[i]:Hide() end
  ui.empty:SetShown(#pals == 0)
  local issues = A.Check(plan, roster, current)
  local lines = {}
  for i, it in ipairs(issues) do
    if i > 8 then lines[#lines + 1] = ("|cff999999... %d more: /aw check|r"):format(#issues - 8); break end
    lines[#lines + 1] = (it.level == "warn" and "|cffff8040! " or "|cffbbbbbb- ") .. it.text .. "|r"
  end
  ui.issues:SetText(#lines > 0 and table.concat(lines, "\n") or "|cff8fce00The plan looks fine.|r")
  ui.me:SetText(A.Status())
end

function A.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "AurawiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(496, 560)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "AurawiseFrame")
  ui.rows = {}

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Aurawise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.by = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.by:SetPoint("LEFT", title, "RIGHT", 10, 0)

  local fill = button(ui, "Fill", 60, function() A.Fill() end)
  fill:SetPoint("TOPLEFT", 12, -34)
  ui.profile = button(ui, "Melee raid", 100, function()
    local idx = 1
    for i, k in ipairs(A.PROFILE_ORDER) do if k == A.db.profile then idx = i end end
    A.db.profile = A.PROFILE_ORDER[idx % #A.PROFILE_ORDER + 1]
    local plan = A.Plan(); plan.profile = A.db.profile; A.SetPlan(plan, A.Me())
  end)
  ui.profile:SetPoint("LEFT", fill, "RIGHT", 4, 0)
  local clear = button(ui, "Clear", 60, function() A.SetPlan(A.NewPlan(A.db.profile), A.Me()) end)
  clear:SetPoint("LEFT", ui.profile, "RIGHT", 4, 0)

  local head = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  head:SetPoint("TOPLEFT", 14, -62)
  head:SetText("Paladin                          Aura                    Judgement         Saved for")

  ui.empty = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.empty:SetPoint("TOPLEFT", 14, -84); ui.empty:SetWidth(460); ui.empty:SetJustifyH("LEFT")
  ui.empty:SetText("No paladins in your group yet. Join a party or raid; paladins with Aurawise also share what they know and their cooldowns.")

  ui.issues = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.issues:SetPoint("TOPLEFT", 14, -408); ui.issues:SetWidth(466); ui.issues:SetJustifyH("LEFT")

  ui.me = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.me:SetPoint("BOTTOMLEFT", 14, 40); ui.me:SetWidth(466); ui.me:SetJustifyH("LEFT")

  local send = button(ui, "Send to group", 110, function() if A.SendPlan() > 0 then A.say("plan sent to the group's Aurawise.") end end)
  send:SetPoint("BOTTOMLEFT", 12, 10)
  local post = button(ui, "Post to chat", 100, function() A.Post() end)
  post:SetPoint("LEFT", send, "RIGHT", 4, 0)
  local whisper = button(ui, "Whisper the rest", 124, function()
    local n = A.WhisperDuties(); A.say(("whispered %d paladin%s without Aurawise."):format(n, n == 1 and "" or "s"))
  end)
  whisper:SetPoint("LEFT", post, "RIGHT", 4, 0)
  local foot = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  foot:SetPoint("LEFT", whisper, "RIGHT", 8, 0); foot:SetWidth(120); foot:SetJustifyH("LEFT")
  foot:SetText("Click/right-click to change. /aw help")

  ui:SetScript("OnShow", A.Refresh)
  ui:SetScript("OnHide", function() A.closedAt = GetTime() end)
end

function A.Show() if not ui then A.BuildUI() end; ui:Show(); A.Refresh() end
function A.Hide() if ui then ui:Hide() end end
function A.Toggle() if not ui then A.BuildUI() end; if ui:IsShown() then ui:Hide() else A.Show() end end
function A.IsShown() return ui ~= nil and ui:IsShown() end

-- A new plan opens the sheet: never in combat, never while paused, not again soon after you closed it.
function A.AutoOpen()
  if not A.db or not A.db.autoOpen or A.Paused() then return false end
  if InCombatLockdown and InCombatLockdown() then return false end
  if A.IsShown() then A.Refresh(); return false end
  if A.closedAt and GetTime() - A.closedAt < A.REOPEN_GAP then return false end
  A.Show()
  return true
end
