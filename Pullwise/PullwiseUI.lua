-- Pullwise windows: the target card and the /pull window.
-- Both have a close button and close on Esc. Nothing opens or redraws in combat; both hide when a fight starts.
-- The card follows your target out of combat; closed by hand it stays closed until /pull card on. The window is
-- redrawn only while it is open.
local W = Pullwise
local card, ui
local GREY, WHITE, RED, YELLOW, GREEN, BLUE = "|cff909090", "|cffffffff", "|cffff7060", "|cffffd060", "|cff80e080", "|cff8fc0e0"
local VCOLOR = { ready = GREEN, fine = YELLOW, rest = RED }

local function backdrop(f)
  if f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
end

local function savePos(f, which)
  if not W.db or not f.GetPoint then return end
  local ok, point, _, _, x, y = pcall(f.GetPoint, f)
  if ok and type(point) == "string" and type(x) == "number" and type(y) == "number" then
    W.db.pos[which] = { point = point, x = x, y = y }
  end
end

local function movable(f, which)
  f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos(self, which) end)
  f:SetClampedToScreen(true)
end

local function place(f, which, point, x, y)
  local p = W.db and W.db.pos[which]
  f:ClearAllPoints()
  if p then f:SetPoint(p.point, UIParent, p.point, p.x, p.y) else f:SetPoint(point, UIParent, point, x, y) end
end

local function window(name, w, h, which, strata)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  f:SetFrameStrata(strata or "DIALOG")
  movable(f, which); backdrop(f)
  f:Hide()
  tinsert(UISpecialFrames, name)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10); f.title:SetWidth(w - 50); f.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  f.close = close
  return f
end

local function fit(f, fs, minH, extra)
  local h = (fs.GetStringHeight and tonumber(fs:GetStringHeight())) or 80
  f:SetHeight(math.max(minH, h + extra))
end

-- Target card ----------------------------------------------------------------------------------------------------------------
local hiding = false
local function hideCard()
  if card and card:IsShown() then hiding = true; card:Hide(); hiding = false end
end

function W.CardColored(c)
  local lines = {}
  local i = 0
  for line in W.CardText(c):gmatch("[^\n]+") do
    i = i + 1
    if i == 1 then lines[#lines + 1] = WHITE .. line .. "|r"
    elseif c.verdict and line:find(W.VERDICT_TEXT[c.verdict], 1, true) == 1 then lines[#lines + 1] = (VCOLOR[c.verdict] or WHITE) .. line .. "|r"
    else lines[#lines + 1] = GREY .. line .. "|r" end
  end
  return table.concat(lines, "\n")
end

function W.ShowCard(c, sample)
  if not card or W.InCombat() or not c then return end
  if not sample and (W.Paused() or not W.me.opts.widget or W.session.widgetClosed) then return end
  card.sample = sample == true
  card.title:SetText(sample and "Pullwise: sample card" or "Pullwise")
  local text = W.CardColored(c)
  if sample then text = text .. "\n" .. GREY .. "Only a sample. /pull card off hides the real one.|r" end
  card.text:SetText(W.CmdText(text))
  fit(card, card.text, 60, 34)
  if not card:IsShown() then card:Show() end
end

-- Your target now: a card when there is something to say (at least one clean fight with it, or a type estimate).
function W.UpdateCard()
  if not card then return end
  if W.InCombat() or W.Paused() or not W.me.opts.widget or W.session.widgetClosed then
    if not (card.sample and card:IsShown()) then hideCard() end
    return
  end
  local c = W.ReadCreature("target")
  local info = c and W.Card(c)
  if not info or (not info.s and (info.own or 0) == 0 and (info.adds or 0) == 0) then
    if not card.sample then hideCard() end
    return
  end
  W.ShowCard(info, false)
end

local function onCardHide()
  if hiding or not card then return end
  if card.sample then card.sample = false; return end
  -- Alt+Z hides the whole interface, which also fires OnHide: that is not a close by hand
  if UIParent and UIParent.IsShown and not UIParent:IsShown() then return end
  -- closed by hand: stays closed until /pull card on
  W.session.widgetClosed = true
  W.say("card hidden until you type /pull card on.")
end

-- /pull window -----------------------------------------------------------------------------------------------------------------
function W.WindowText(sortBy)
  local out = {}
  out[#out + 1] = YELLOW .. W.StatusLine() .. ".|r"
  local c = W.ReadCreature("target")
  if c then
    out[#out + 1] = ""
    out[#out + 1] = WHITE .. "Your target:|r"
    out[#out + 1] = W.CardColored(W.Card(c))
  end
  out[#out + 1] = ""
  local list = W.List(sortBy)
  if #list == 0 then
    out[#out + 1] = GREY .. "No fights yet. Fight a creature alone, and Pullwise notes what it cost you.|r"
  else
    out[#out + 1] = WHITE .. (sortBy == "cost" and "Creatures, most costly first" or "Creatures, latest fight first") .. " (near your level; health is the median fight, worst in brackets):|r"
    for i, e in ipairs(list) do
      if i > 18 then out[#out + 1] = GREY .. "...and " .. W.plural(#list - 18, "more creature") .. " (/pull who <name>)|r"; break end
      local color = (e.s.n >= W.MIN_N and e.s.hpMax and e.s.hpMax >= 75) and RED or GREY
      out[#out + 1] = color .. W.ListLine(e) .. "|r"
    end
  end
  local skips = W.SkipLines()
  if #skips > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GREY .. "Not used (only solo fights with one creature and a clear end count): " .. table.concat(skips, ", ") .. ".|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "Health and mana are read before and after each fight, never during it. Your gear, buffs and luck change the next fight; these are your past fights, not a promise.|r"
  return W.CmdText(table.concat(out, "\n"))
end

function W.RedrawWindow()
  if not ui or not ui:IsShown() then return end
  ui.text:SetText(W.WindowText(ui.sortBy))
  if ui.child and ui.text.GetStringHeight then ui.child:SetHeight(math.max(100, (tonumber(ui.text:GetStringHeight()) or 100) + 10)) end
end

function W.Toggle()
  if not ui then return end
  if ui:IsShown() then ui:Hide(); return end
  if W.InCombat() then return end
  ui:Show()
  W.RedrawWindow()
end

-- Hooks the logic calls -------------------------------------------------------------------------------------------------------------
function W.Refresh()
  if W.InCombat() then return end
  W.UpdateCard()
  W.RedrawWindow()
end
function W.Changed() W.Refresh() end
function W.HideForCombat()
  hideCard()
  if card then card.sample = false end
  if ui and ui:IsShown() then ui:Hide() end
end
function W.HideAll() W.HideForCombat() end

function W.InitUI()
  card = window("PullwiseCard", 300, 90, "card", "HIGH")
  place(card, "card", "CENTER", 260, -120)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.text:SetPoint("TOPLEFT", 12, -28); card.text:SetWidth(276); card.text:SetJustifyH("LEFT")
  card:SetScript("OnHide", onCardHide)
  W.cardFrame = card

  ui = window("PullwiseFrame", 520, 420, "main")
  place(ui, "main", "CENTER", 0, 40)
  ui.title:SetText("Pullwise " .. W.VERSION .. ": what your fights cost you")
  local scroll = CreateFrame("ScrollFrame", nil, ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -32); scroll:SetPoint("BOTTOMRIGHT", -30, 40)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(470, 360)
  scroll:SetScrollChild(child)
  ui.child = child
  ui.text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.text:SetPoint("TOPLEFT", 0, 0); ui.text:SetWidth(470); ui.text:SetJustifyH("LEFT")
  local sort = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
  sort:SetSize(150, 22); sort:SetPoint("BOTTOMLEFT", 12, 12); sort:SetText("Sort: latest")
  sort:SetScript("OnClick", function()
    ui.sortBy = ui.sortBy == "cost" and nil or "cost"
    sort:SetText(ui.sortBy == "cost" and "Sort: most costly" or "Sort: latest")
    W.RedrawWindow()
  end)
  ui.sort = sort
  local closeB = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
  closeB:SetSize(80, 22); closeB:SetPoint("BOTTOMRIGHT", -12, 12); closeB:SetText("Close")
  closeB:SetScript("OnClick", function() ui:Hide() end)
  W.uiFrame = ui
end
