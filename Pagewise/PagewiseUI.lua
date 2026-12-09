-- Pagewise windows: the main window (/pages) and the card next to Barnil Stonepot's dialog. Both have a close button,
-- close on Esc, never open in combat, sit below the game's popups (strata HIGH, popups are DIALOG) and redraw only while
-- shown. The card never touches the dialog: it only sits beside it. Tooltip lines on pages read your counts live.
local M = Pagewise
local ui, card
local GREY, WHITE, GREEN, RED, GOLD, YELLOW = "|cff909090", "|cffffffff", "|cff40c040", "|cffff6060", "|cffe0b050", "|cffffe070"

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
local function stateColor(st)
  if st.state == "ready" then return GREEN end
  if st.state == "made" or st.state == "book" then return st.lost and RED or GREY end
  if st.state == "fetch" then return YELLOW end
  if st.state == "unknown" then return GREY end
  return WHITE
end
M.StateColor = stateColor

-- Main window text ------------------------------------------------------------------------------------------------------
function M.WindowText()
  local _, a = M.Current()
  local out = { GOLD .. "The Green Hills of Stranglethorn|r " .. GREY .. "(" .. M.NPC .. ")|r" }
  for _, st in ipairs(a.chapters) do out[#out + 1] = stateColor(st) .. M.esc(M.ChapterLine(st)) .. "|r" end
  local b = M.BookLine(a)
  if b then out[#out + 1] = (a.bookReady == "ready" and GREEN or WHITE) .. M.esc(b) .. "|r" end
  -- per page
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Pages|r"
  for _, st in ipairs(a.chapters) do
    local cells = {}
    for _, e in ipairs(st.pages) do
      local c
      if e.total == nil then c = GREY .. e.n .. "?|r"
      elseif e.need == 1 and e.total == 0 then c = RED .. e.n .. "|r"
      elseif e.need == 1 and e.b == 0 then c = YELLOW .. e.n .. "|r"
      elseif e.total > 0 then c = GREEN .. e.n .. (e.total > 1 and ("x" .. e.total) or "") .. "|r"
      else c = GREY .. e.n .. "|r" end
      cells[#cells + 1] = c
    end
    out[#out + 1] = "  " .. st.ch.roman .. ":  " .. table.concat(cells, "  ")
  end
  out[#out + 1] = GREY .. "  green: you have it, yellow: in bank or mail, red: missing, grey: not needed|r"
  local c = M.db.chars[M.CharKey()]
  if c and c.m then
    out[#out + 1] = GREY .. "  Mail counted as of your last mailbox visit (" .. M.Age(c.m.t) .. ")" .. (c.m.part and " (the inbox had more mail than it showed)" or "") .. ".|r"
  end
  local sp = M.SpareText(a)
  if sp then out[#out + 1] = ""; out[#out + 1] = M.esc(sp) end
  -- alts that hold what you miss
  local offers = {}
  for _, n in ipairs(a.missing) do
    local pg = M.PageByNum[n]
    for _, x in ipairs(M.AltSpares(pg.id)) do
      offers[#offers + 1] = "  page " .. n .. ": " .. M.esc(M.Short(x.k)) .. " (" .. M.Age(x.t) .. ")" .. (x.f and M.MyFaction() and x.f ~= M.MyFaction() and " (other faction)" or "")
    end
  end
  if #offers > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. "Your other characters have spares you need|r"
    for _, l in ipairs(offers) do out[#out + 1] = l end
  end
  -- swaps
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. "Swaps with your guild and group|r"
  if not M.me.share then
    out[#out + 1] = GREY .. "Sharing is off. /pages share on, then Ask: players with Pagewise and sharing on answer with page numbers.|r"
  else
    local list = M.Matches(a)
    if #list == 0 then out[#out + 1] = GREY .. "No swaps known yet. Press Ask.|r" end
    for _, m in ipairs(list) do out[#out + 1] = "  " .. M.MatchLine(m) end
  end
  -- characters
  local alts = M.Alts()
  if #alts > 0 then
    out[#out + 1] = ""
    out[#out + 1] = GOLD .. "Your characters|r"
    for _, e in ipairs(alts) do out[#out + 1] = "  " .. M.AltLine(e) end
  end
  out[#out + 1] = ""
  local o = M.db.opts
  out[#out + 1] = GREY .. string.format("New-page line %s, card %s, tooltip %s, sharing %s. /pages help for commands.",
    o.alert and "on" or "off", o.card and "on" or "off", o.tip and "on" or "off", M.me.share and "on" or "off") .. "|r"
  return table.concat(out, "\n")
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

function M.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "PagewiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(500, 440)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "PagewiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Pagewise " .. GREY .. "- Green Hills of Stranglethorn pages|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "PagewiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(450, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(450); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  -- buttons: nothing is sent without a click, and the chat line is only put into the chat box
  ui.ask = button(ui, "Ask guild/group", 130, function() M.Ask(); M.Render() end)
  ui.ask:SetPoint("BOTTOMLEFT", 12, 12)
  ui.lf = button(ui, "LF line to chat", 130, function()
    local _, a = M.Current()
    local line = M.LFLine(a)
    if line then M.PutInChat(line) else M.say("you are not missing any page you know of.") end
  end)
  ui.lf:SetPoint("LEFT", ui.ask, "RIGHT", 8, 0)
  ui:SetScript("OnShow", function() M.Render() end)
  return ui
end

-- Redraw only while the window is open.
function M.Render()
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(M.WindowText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  if ui.ask.SetEnabled then ui.ask:SetEnabled(M.me.share == true) end
  return true
end

function M.Toggle()
  if M.InCombat() then return false end
  M.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
  return true
end
function M.WindowShown() return ui ~= nil and ui:IsShown() end

-- Card next to Barnil's dialog --------------------------------------------------------------------------------------------
local function npcFrame()
  local q = rawget(_G, "QuestFrame")
  if type(q) == "table" and q.IsShown and q:IsShown() then return q end
  local g = rawget(_G, "GossipFrame")
  if type(g) == "table" and g.IsShown and g:IsShown() then return g end
end

function M.BuildCard()
  if card then return card end
  card = CreateFrame("Frame", "PagewiseCard", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  card:SetSize(300, 150)
  card:SetFrameStrata("HIGH")
  backdrop(card)
  card:Hide()
  tinsert(UISpecialFrames, "PagewiseCard")
  card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.title:SetPoint("TOPLEFT", 10, -8)
  card.title:SetText("Pagewise " .. GREY .. "- your book|r")
  local close = CreateFrame("Button", nil, card, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  card.body = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.body:SetPoint("TOPLEFT", 10, -28); card.body:SetWidth(280); card.body:SetJustifyH("LEFT"); card.body:SetJustifyV("TOP")
  -- Closed by you (X or Esc) = stays closed for this visit. Hidden with the whole UI (Alt+Z) or by Pagewise = not a choice.
  card:SetScript("OnHide", function()
    if M.session.cardHiding then return end
    local parentShown = not (UIParent and UIParent.IsShown) or UIParent:IsShown()
    if parentShown then M.session.cardDismissed = M.Now() end
  end)
  return card
end

function M.RenderCard()
  if not card or not card:IsShown() then return false end
  local lines, a = M.CardLines()
  local out = {}
  for i, l in ipairs(lines) do
    local st = a.chapters[i]
    out[#out + 1] = (st and stateColor(st) or WHITE) .. M.esc(l) .. "|r"
  end
  card.body:SetText(table.concat(out, "\n"))
  local h = (card.body.GetStringHeight and tonumber(card.body:GetStringHeight())) or 110
  card:SetHeight(math.max(60, h + 40))
  return true
end

function M.ShowCard()
  if M.Paused() or M.InCombat() or not M.db.opts.card then return false end
  -- Closed by you: it stays closed while you keep talking (gossip -> quest page -> gossip). A new visit, more than
  -- CARD_GAP seconds after the dialog closed, starts fresh.
  local s = M.session
  if s.cardDismissed then
    local closed = s.npcClosedAt
    if closed and closed >= s.cardDismissed and M.Now() - closed > M.CARD_GAP then s.cardDismissed = nil
    else return false end
  end
  M.BuildCard()
  local anchor = npcFrame()
  card:ClearAllPoints()
  if anchor then card:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, 0) else card:SetPoint("CENTER", 300, 80) end
  card:Show()
  M.RenderCard()
  return true
end
function M.HideCard()
  if not card or not card:IsShown() then return false end
  M.session.cardHiding = true
  card:Hide()
  M.session.cardHiding = nil
  return true
end
function M.RefreshCard() return M.RenderCard() end
function M.CardShown() return card ~= nil and card:IsShown() end

function M.HideAll()
  if ui then ui:Hide() end
  M.HideCard()
end

-- Tooltip -----------------------------------------------------------------------------------------------------------------
local function addLines(tt, itemID)
  local lines = M.TooltipLines(itemID)
  if not lines or #lines == 0 or not tt.AddLine then return end
  tt:AddLine(" ")
  for i, l in ipairs(lines) do tt:AddLine((i == 1 and (GOLD .. "Pagewise:|r ") or "") .. l, 0.85, 0.85, 0.85, true) end
  if tt.Show then tt:Show() end
end
M.AddTooltipLines = addLines

local function idFromTooltip(tt, data)
  local id = data and M.num(data.id)
  if id then return id end
  if tt and tt.GetItem then
    local _, link = M.call(tt.GetItem, tt)
    link = M.str(link)
    return link and tonumber(link:match("item:(%d+)")) or nil
  end
end
M.IdFromTooltip = idFromTooltip

function M.HookTooltips()
  local P = rawget(_G, "TooltipDataProcessor")
  local E = Enum and Enum.TooltipDataType
  if P and P.AddTooltipPostCall and E and E.Item then
    P.AddTooltipPostCall(E.Item, function(tt, data)
      if tt ~= GameTooltip and tt ~= ItemRefTooltip then return end
      pcall(function() local id = idFromTooltip(tt, data); if id then addLines(tt, id) end end)
    end)
    return "processor"
  end
  if GameTooltip and GameTooltip.HookScript then
    local ok = pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetItem", function(tt)
      pcall(function() local id = idFromTooltip(tt); if id then addLines(tt, id) end end)
    end)
    if ok then return "script" end
  end
  return nil
end

function M.InitUI()
  if M.uiReady then return end   -- once, even if the addon is initialised again
  M.uiReady = true
  M.tooltipMode = M.HookTooltips()
  M.OnChange(function(what)
    if what == "data" or what == "opts" or what == "partners" then M.Render(); M.RenderCard() end
  end)
end
