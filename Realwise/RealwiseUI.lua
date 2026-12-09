-- Realwise window and tooltip lines. The window opens only when you ask (/reals), has a close button, closes on Esc,
-- never opens in combat and is only redrawn while it is open (no timers).
local R = Realwise
local ui
local GREY, WHITE, RED, GREEN, YELLOW, GOLD = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cffd8b040"
R.view = { tab = "today" }
R.ROWS = 30   -- vendor rows with a goal button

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

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if type(c) == "table" and type(c.colorStr) == "string" then return "|c" .. c.colorStr end
  return WHITE
end

-- Text ---------------------------------------------------------------------------------------------------------------------
function R.TodayTabText()
  local db, now = R.db, R.WallNow()
  local bal, cap = R.Balance()
  local out = {}
  local lines, rows = R.TodayHeader(db, R.session.key, now, bal, cap)
  out[#out + 1] = WHITE .. lines[1] .. "|r"
  for i = 2, #lines do out[#out + 1] = GREY .. lines[i] .. "|r" end
  if #rows > 0 then
    for _, r in ipairs(rows) do
      out[#out + 1] = ""
      local over = R.Overflow(r.open, bal, cap)
      local head = string.format("%s%s|r  %s", r.open > 0 and YELLOW or GREY, r.name,
        r.open > 0 and (R.Reals(r.open) .. " open") or "done today")
      if over and over > 0 then head = head .. RED .. string.format("  (%d over the cap)", over) .. "|r" end
      out[#out + 1] = head
      for _, b in ipairs(r.bosses) do
        if b.paidAt then
          out[#out + 1] = GREY .. string.format("   paid %s  %s  (%s)", R.Clock(b.paidAt), b.name, R.Reals(b.amt)) .. "|r"
        else
          out[#out + 1] = GREEN .. string.format("   open   %s  (%s)", b.name, R.Reals(b.amt)) .. "|r"
        end
      end
      if r.id and R.GUIDE[r.id] and r.total < R.GUIDE[r.id] then
        out[#out + 1] = GREY .. string.format("   Players report about %d for a full clear; Realwise has seen %d so far.", R.GUIDE[r.id], r.total) .. "|r"
      end
    end
  end
  local c = R.Char()
  local pace, days = R.Pace(c, now)
  local goals = R.GoalRows(db, c, bal, R.HaveItem)
  if #goals > 0 then
    out[#out + 1] = ""
    out[#out + 1] = WHITE .. "Goals|r"
    for _, g in ipairs(goals) do out[#out + 1] = ((g.need == 0) and GREEN or YELLOW) .. "   " .. R.GoalLine(g, pace, cap) .. "|r" end
    if not pace then
      out[#out + 1] = GREY .. string.format("   Pace: not enough data (%s with Reals so far, %d needed).", R.plural(days, "day"), R.MIN_SAMPLES) .. "|r"
    else
      out[#out + 1] = GREY .. string.format("   Pace: about %.1f Reals a day over your last %s with Reals.", pace, R.plural(days, "day")) .. "|r"
    end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Realwise learns a boss the first time its loot offers you a Real, and marks it paid when you take it. Instance resets do not refresh Reals.|r"
  return table.concat(out, "\n")
end

function R.CharsTabText()
  local now = R.WallNow()
  local rows = R.CharRows(R.db, now)
  local out = {}
  if #rows == 0 then return GREY .. "No character seen yet.|r" end
  out[#out + 1] = WHITE .. string.format("Known bosses pay %s a day in total.", R.Reals(R.KnownDailyMax(R.db))) .. "|r"
  out[#out + 1] = ""
  for _, r in ipairs(rows) do
    out[#out + 1] = classColor(r.class) .. r.name .. "|r" .. GREY .. (r.level and (" " .. r.level) or "") .. "|r  " .. R.BalanceText(r.bal, r.cap)
    local parts = {}
    if r.today > 0 then parts[#parts + 1] = "+" .. r.today .. " today" end
    if r.tooLow then parts[#parts + 1] = "below level " .. R.db.minLevel .. " (the lowest that has looted a Real)"
    elseif r.open then
      local over = R.Overflow(r.open, r.bal, r.cap)
      parts[#parts + 1] = R.Reals(r.open) .. " still open" .. ((over and over > 0) and (RED .. " (" .. over .. " over the cap)" .. GREY) or "")
    end
    if r.key ~= R.session.key and r.at then parts[#parts + 1] = "seen " .. R.Duration(now - r.at) .. " ago" end
    if #parts > 0 then out[#out + 1] = GREY .. "   " .. table.concat(parts, ", ") .. "|r" end
    for _, g in ipairs(r.goals) do out[#out + 1] = YELLOW .. "   " .. R.GoalLine(g, r.pace, r.cap) .. "|r" end
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Other characters are shown as of their last login; their paid bosses free up at each daily reset by themselves.|r"
  return table.concat(out, "\n")
end

function R.ShopList()
  local list = {}
  for id, s in pairs(R.db.shop) do list[#list + 1] = { id = id, name = s.name, cost = s.cost, prev = s.prev } end
  table.sort(list, function(a, b) if a.cost ~= b.cost then return a.cost > b.cost end return a.name < b.name end)
  return list
end

-- Window ---------------------------------------------------------------------------------------------------------------------
function R.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "RealwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(480, 440)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "RealwiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Realwise " .. GOLD .. "- Tarnished Undermine Reals|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.tabs = {}
  local x = 12
  for _, t in ipairs({ { "today", "Today" }, { "chars", "Characters" }, { "shop", "Vendor" } }) do
    local b = button(ui, t[2], 100, function() R.view.tab = t[1]; R.Render() end)
    b:SetPoint("TOPLEFT", x, -32)
    b.key = t[1]
    ui.tabs[#ui.tabs + 1] = b
    x = x + 104
  end
  local scroll = CreateFrame("ScrollFrame", "RealwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -62); scroll:SetPoint("BOTTOMRIGHT", -32, 16)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(430, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(430); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui.rows = {}
  for i = 1, R.ROWS do
    local row = CreateFrame("Frame", nil, child)
    row:SetSize(430, 22)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * 24)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 70, 0); row.text:SetWidth(360); row.text:SetJustifyH("LEFT")
    row.btn = button(row, "Goal", 64, function(self)
      local id = self.itemID
      if not id then return end
      if R.IsGoal(id) then R.RemoveGoal(id) else
        local ok, why = R.AddGoal(id)
        if not ok and why then R.say(why .. ".") end
      end
      R.Render()
    end)
    row.btn:SetPoint("LEFT", 0, 0)
    row:Hide()
    ui.rows[i] = row
  end
  ui:SetScript("OnShow", function() R.ReadBalance(); R.Render() end)
  return ui
end

function R.IsShown() return ui ~= nil and ui:IsShown() and true or false end

-- Redraw only while the window is open.
function R.Render()
  if not ui or not ui:IsShown() then return false end
  local tab = R.view.tab
  for _, row in ipairs(ui.rows) do row:Hide() end
  if tab == "chars" then
    ui.body:SetText(R.CharsTabText())
  elseif tab == "shop" then
    local list = R.ShopList()
    if #list == 0 then
      ui.body:SetText(GREY .. "No vendor items yet. Open Pix Xizzix, the Undermine Trader in Booty Bay, once: Realwise reads the prices from the vendor's own list.|r")
    else
      ui.body:SetText("")
      local fit = (#list > R.ROWS) and (R.ROWS - 1) or #list
      for i = 1, fit do
        local e, row = list[i], ui.rows[i]
        local goal = R.IsGoal(e.id)
        row.btn.itemID = e.id
        row.btn:SetText(goal and "Drop" or "Goal")
        row.btn:Show()
        row.text:SetText((goal and YELLOW or WHITE) .. e.name .. "|r  " .. GREY .. R.Reals(e.cost)
          .. (e.prev and (" (was " .. e.prev .. ")") or "") .. "|r")
        row:Show()
      end
      if fit < #list then
        local row = ui.rows[R.ROWS]
        row.btn.itemID = nil
        row.btn:Hide()
        row.text:SetText(GREY .. (#list - fit) .. " more: /reals shop lists them all, /reals goal <name> adds one.|r")
        row:Show()
      end
    end
  else
    ui.body:SetText(R.TodayTabText())
  end
  for _, b in ipairs(ui.tabs) do
    if b.LockHighlight and b.UnlockHighlight then if b.key == tab then b:LockHighlight() else b:UnlockHighlight() end end
  end
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  if tab == "shop" and #R.ShopList() > 0 then h = math.min(#R.ShopList(), R.ROWS) * 24 end
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function R.Toggle()
  if R.InCombat() and not R.IsShown() then R.say("after combat."); return end
  R.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

function R.HideAll() if ui then ui:Hide() end end

-- Tooltips ---------------------------------------------------------------------------------------------------------------------
local function addLines(tt, lines)
  if not lines then return false end
  for _, l in ipairs(lines) do tt:AddLine(l, 0.85, 0.69, 0.25) end
  return true
end

function R.OnItemTooltip(tt)
  if not tt or type(tt.GetItem) ~= "function" then return false end
  local ok, _, link = pcall(tt.GetItem, tt)
  if not ok then return false end
  local kind, id = R.ParseLink(R.str(link))
  if kind ~= "item" then return false end
  return addLines(tt, R.ItemTooltipLines(id))
end

function R.OnUnitTooltip(tt)
  if not tt or type(tt.GetUnit) ~= "function" or R.InCombat() then return false end
  local ok, _, unit = pcall(tt.GetUnit, tt)
  if not ok or not R.str(unit) then return false end
  local guid = R.call(rawget(_G, "UnitGUID"), unit)
  local line = R.UnitTooltipLine(guid)
  if not line then return false end
  -- a boss Realwise knows without a name yet learns it here
  local npc = R.NpcFromGUID(guid)
  local b = npc and R.db.bosses[npc]
  if b and not b.name then b.name = R.str(R.call(rawget(_G, "UnitName"), unit)) end
  tt:AddLine(line, 0.85, 0.69, 0.25)
  return true
end

function R.OnCurrencyTooltip(tt, data)
  local id = type(data) == "table" and R.num(data.id)
  local cur = R.db and R.db.cur
  if not id or not cur or cur.kind ~= "currency" or cur.id ~= id then return false end
  return addLines(tt, R.CurrencyTooltipLines())
end

local hooked = false
function R.HookTooltips()
  if hooked then return end
  hooked = true
  local T = rawget(_G, "TooltipDataProcessor")
  local types = Enum and Enum.TooltipDataType
  if T and T.AddTooltipPostCall and types then
    if types.Item then T.AddTooltipPostCall(types.Item, function(tt) pcall(R.OnItemTooltip, tt) end) end
    if types.Unit then T.AddTooltipPostCall(types.Unit, function(tt) pcall(R.OnUnitTooltip, tt) end) end
    if types.Currency then T.AddTooltipPostCall(types.Currency, function(tt, data) pcall(R.OnCurrencyTooltip, tt, data) end) end
    return
  end
  for _, tt in ipairs({ GameTooltip, rawget(_G, "ItemRefTooltip") }) do
    if tt and tt.HookScript then
      pcall(tt.HookScript, tt, "OnTooltipSetItem", function(self) pcall(R.OnItemTooltip, self) end)
      pcall(tt.HookScript, tt, "OnTooltipSetUnit", function(self) pcall(R.OnUnitTooltip, self) end)
    end
  end
end

local listening = false
function R.InitUI()
  R.HookTooltips()
  if listening then return end
  listening = true
  R.OnChange(function(what)
    if what == "paused" and R.Paused() then R.HideAll(); return end
    if R.InCombat() and what == "data" then return end
    R.Render()
  end)
end
