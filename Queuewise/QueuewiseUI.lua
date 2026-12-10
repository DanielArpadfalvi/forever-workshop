-- Queuewise windows: the queue card (shown when you queue) and the main window (/qw).
-- Both have a close button and close on Esc. The card never opens in combat and is hidden when a fight starts; closing
-- it is remembered for that queue. Both redraw once a second only while they are open (OnUpdate runs only when shown).
local Q = Queuewise
local card, ui
local GREY, WHITE, GREEN, YELLOW, BLUE = "|cff909090", "|cffffffff", "|cff40c040", "|cffffd060", "|cff7fb8ff"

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

-- Runs fn at most once a second while the frame is shown.
local function ticker(f, fn)
  f.elapsed = 0
  f:SetScript("OnUpdate", function(self, dt)
    self.elapsed = (self.elapsed or 0) + (tonumber(dt) or 0)
    if self.elapsed < 1 then return end
    self.elapsed = 0
    fn()
  end)
end

local function cap(s) return (s:gsub("^%l", string.upper)) end

-- Card ----------------------------------------------------------------------------------------------------------------------
-- The card for one queue (or the sample), as lines.
function Q.CardText(lq)
  local now = Q.Now()
  local out = {}
  if lq.phase == "confirm" then
    out[#out + 1] = GREEN .. "Your invite is open.|r"
    if lq.popWait then out[#out + 1] = GREY .. "It popped after " .. Q.Mins(lq.popWait) .. ".|r" end
    return table.concat(out, "\n")
  end
  local est = Q.Estimate(Q.RecsFor(lq), { w0 = math.max(0, now - (lq.start or now)), hour = Q.HourOf(lq.start or now),
    group = lq.g, now = now })
  out[#out + 1] = WHITE .. "Waiting " .. Q.Clock(now - (lq.start or now)) .. "|r" .. GREY .. "  (" .. lq.bracket ..
    (lq.g and ", as a group" or "") .. ")|r"
  out[#out + 1] = cap(Q.UsualText(est))
  local safe = Q.SafeText(est)
  if safe then out[#out + 1] = YELLOW .. cap(safe) .. "|r" end
  if lq.est then out[#out + 1] = GREY .. "The game's own estimate: " .. Q.Mins(lq.est) .. ".|r" end
  local g = Q.GuildText(lq.map, lq.bracket)
  if g then out[#out + 1] = GREY .. g .. "|r" end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "You can leave: the queue keeps running while you travel, and after the match you come back to where you accepted.|r"
  if lq.sample then out[#out + 1] = BLUE .. "Sample card: invented numbers, nothing is stored.|r" end
  return table.concat(out, "\n")
end

local function cardId(lq) return lq.sample and "sample" or (lq.map .. "@" .. tostring(lq.start)) end

function Q.BuildCard()
  if card then return card end
  card = CreateFrame("Frame", "QueuewiseCard", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  card:SetSize(300, 150)
  card:SetPoint("TOP", UIParent, "TOP", 0, -120)
  card:SetFrameStrata("DIALOG")
  movable(card); backdrop(card)
  card:Hide()
  tinsert(UISpecialFrames, "QueuewiseCard")
  card.title = card:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  card.title:SetPoint("TOPLEFT", 12, -10); card.title:SetWidth(250); card.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, card, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  card.text:SetPoint("TOPLEFT", 12, -32); card.text:SetWidth(276); card.text:SetJustifyH("LEFT"); card.text:SetJustifyV("TOP")
  card.closed = {}
  -- closing it (X or Esc) is remembered for this queue; hiding it for combat is not
  card:SetScript("OnHide", function(self)
    -- still "shown" here means its parent went away (Alt+Z hides the whole interface): not a close
    if self.lq and not self.quiet and not self:IsShown() then self.closed[cardId(self.lq)] = true end
    self.quiet = nil
  end)
  ticker(card, function() Q.UpdateCard() end)
  return card
end

function Q.UpdateCard()
  if not card or not card:IsShown() or not card.lq then return false end
  local lq = card.lq
  if not lq.sample and Q.live[lq.map] ~= lq then
    -- the queue ended (entered, left, replaced): the card goes away quietly
    card.quiet = true; card:Hide(); card.lq = nil
    return false
  end
  card.title:SetText("Queuewise: " .. lq.map)
  card.text:SetText(Q.CardText(lq))
  local h = (card.text.GetStringHeight and tonumber(card.text:GetStringHeight())) or 110
  card:SetHeight(math.max(90, h + 48))
  return true
end

function Q.ShowCard(lq)
  if not lq or Q.Paused() or Q.InCombat() then return false end
  if not lq.sample and not Q.db.opts.auto then return false end
  Q.BuildCard()
  if not lq.sample and card.closed[cardId(lq)] then return false end
  if card:IsShown() then card.quiet = true; card:Hide() end
  card.lq = lq
  card.closed[cardId(lq)] = nil
  card:Show()
  Q.UpdateCard()
  return true
end

function Q.HideCard()
  if card and card:IsShown() then card.quiet = true; card:Hide() end
  if card then card.lq = nil end
end

function Q.CardShown() return card ~= nil and card:IsShown() and card.lq or nil end

-- Main window ---------------------------------------------------------------------------------------------------------------
function Q.WindowText()
  local out = { BLUE .. "Now|r" }
  local live = Q.LiveLines()
  if #live == 0 then out[#out + 1] = GREY .. "Not queued for a battleground.|r" end
  for _, l in ipairs(live) do out[#out + 1] = l end
  local d = Q.DeserterLeft()
  if d then out[#out + 1] = YELLOW .. "Deserter: " .. Q.Mins(d) .. " left.|r" end
  out[#out + 1] = ""
  out[#out + 1] = BLUE .. "Your queue history|r"
  local keys = Q.SortedKeys()
  if #keys == 0 then
    out[#out + 1] = GREY .. "Nothing recorded yet. Queue at a battlemaster and Queuewise starts learning.|r"
  end
  for _, k in ipairs(keys) do
    out[#out + 1] = Q.KeyLine(k)
    local b = Q.BlocksLine(k)
    if b then out[#out + 1] = GREY .. "   " .. b .. "|r" end
  end
  out[#out + 1] = ""
  local opts = Q.db.opts
  out[#out + 1] = GREY .. Q.CmdText(string.format("Card %s, invite sound %s, guild sharing %s. /qw help for commands.",
    opts.auto and "on" or "off", opts.nag and "on" or "off", opts.share and "on" or "off")) .. "|r"
  return table.concat(out, "\n")
end

function Q.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "QueuewiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(460, 380)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("HIGH")
  movable(ui); backdrop(ui)
  ui:Hide()
  tinsert(UISpecialFrames, "QueuewiseFrame")
  ui.title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  ui.title:SetPoint("TOPLEFT", 12, -10)
  ui.title:SetText("Queuewise " .. BLUE .. "- how long your battleground queues take|r")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local scroll = CreateFrame("ScrollFrame", "QueuewiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 14)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(410, 10)
  scroll:SetScrollChild(child)
  ui.body = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.body:SetPoint("TOPLEFT", 0, 0); ui.body:SetWidth(410); ui.body:SetJustifyH("LEFT"); ui.body:SetJustifyV("TOP")
  ui.child = child
  ui:SetScript("OnShow", function() Q.Render() end)
  ticker(ui, function() Q.Render() end)
  return ui
end

-- Redraw only while the window is open.
function Q.Render()
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(Q.WindowText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  return true
end

function Q.Toggle()
  Q.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

function Q.WindowShown() return ui ~= nil and ui:IsShown() end

function Q.HideAll()
  Q.HideCard()
  if card then card.wasShown = nil end   -- paused: nothing comes back after a later fight
  if ui then ui:Hide() end
end

-- The card is hidden in combat and comes back afterwards (unless you closed it); the window is yours and stays.
function Q.HideForCombat()
  if card and card:IsShown() then
    card.wasShown = card.lq
    card.quiet = true
    card:Hide()
  end
end

function Q.ShowAfterCombat()
  if not card then return end
  local lq = card.wasShown
  card.wasShown = nil
  -- a queue made during the fight already got its card back (Q.AfterCombat): the newer one stays
  if card:IsShown() then return end
  if lq and (lq.sample or Q.live[lq.map] == lq) then Q.ShowCard(lq) end
end

function Q.InitUI()
  if Q.uiReady then return end   -- once, even if the addon is initialised again
  Q.uiReady = true
  Q.OnChange(function(what)
    if what == "tick" or what == "data" or what == "live" or what == "guild" or what == "opts" then
      Q.Render()
      Q.UpdateCard()
    end
  end)
end
