-- Hailwise windows: the invite card, the "they answered" card, the /hw window and the player tooltip line.
-- Every window has a close button and closes on Esc. Nothing opens in combat; cards hidden by a fight come back after
-- it if they are still waiting. The /hw window is redrawn only while it is open (no timers).
local W = Hailwise
local card, askCard, ui
local GREY, WHITE, RED, GREEN, YELLOW, GOLD = "|cff909090", "|cffffffff", "|cffff7060", "|cff40c040", "|cffffd060", "|cffe0b060"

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

local function fontString(parent, template, width)
  local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
  fs:SetWidth(width); fs:SetJustifyH("LEFT"); fs:SetJustifyV("TOP")
  return fs
end

local function window(name, w, h, strata)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  -- HIGH: below the game's popups, so a second popup stacked under the invite popup is never covered by the card
  f:SetFrameStrata(strata or "HIGH")
  movable(f); backdrop(f)
  f:Hide()
  tinsert(UISpecialFrames, name)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", 12, -10); f.title:SetWidth(w - 50); f.title:SetJustifyH("LEFT")
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  f.close = close
  return f
end

local function fit(f, fs, minH, extra)
  local h = (fs.GetStringHeight and tonumber(fs:GetStringHeight())) or 120
  f:SetHeight(math.max(minH, h + extra))
end

local function upperFirst(s) return (tostring(s or ""):gsub("^%l", string.upper)) end

local VERDICT_COLOR = { group = GREEN, helps = GREEN, some = YELLOW, neutral = YELLOW, dungeon = GREY, unknown = GREY,
  no = RED, done = GREY }
local VERDICT_TAG = { group = "group quest", helps = "a group helps", some = "a little", neutral = "no faster",
  dungeon = "dungeon", unknown = "not sure", no = "no help", done = "done" }
W.VERDICT_TAG = VERDICT_TAG

function W.VerdictLine(v)
  local c = VERDICT_COLOR[v.verdict] or WHITE
  return c .. "[" .. (VERDICT_TAG[v.verdict] or v.verdict) .. "]|r " .. WHITE .. (v.q.title or ("Quest " .. tostring(v.q.id))) .. "|r"
    .. GREY .. " - " .. W.Reason(v) .. "|r"
end

-- Invite card ---------------------------------------------------------------------------------------------------------------
W.SHORT_LABELS = { "Almost done", "Just farming", "Half AFK" }

function W.ReplyLabel(i)
  local text = W.db.replies[i] or ""
  if text == W.DEFAULT_REPLIES[i] then return W.SHORT_LABELS[i] end
  local cut = W.Cut(text, 16)
  if #cut < #text then return W.trim(cut) .. "..." end
  return cut
end

function W.InviteText(inv, info, s)
  local out = {}
  local who = {}
  if info.class then who[#who + 1] = info.class end
  who[#who + 1] = info.level and ("level " .. info.level) or "level not shown"
  if info.guild then who[#who + 1] = "<" .. info.guild .. ">" end
  out[#out + 1] = WHITE .. table.concat(who, ", ") .. "|r"
  if info.mob == W.SOME_MOB then
    out[#out + 1] = GREEN .. "Fighting one of your quest mobs.|r"
  elseif info.mob then
    out[#out + 1] = GREEN .. "Fighting your quest mob " .. info.mob
      .. (info.mobQuest and info.mobQuest.title and (" (" .. info.mobQuest.title .. ")") or "") .. ".|r"
  elseif info.unit then
    out[#out + 1] = GREY .. "Near you; not fighting one of your quest mobs right now.|r"
  else
    out[#out + 1] = GREY .. "Not in sight, so what they are doing is unknown.|r"
  end
  if info.youAsked then out[#out + 1] = GREEN .. "You asked them to group.|r"
  elseif info.before and info.before > 0 then out[#out + 1] = GREY .. "Invited you " .. W.plural(info.before, "time") .. " before.|r"
  elseif info.askedBefore then out[#out + 1] = GREY .. "You asked them to group once before.|r" end
  out[#out + 1] = ""
  out[#out + 1] = GOLD .. upperFirst(W.SummaryLine(s)) .. "|r"
  local shown, more = 0, 0
  for _, v in ipairs(s.list) do
    if v.here then
      if shown < 5 then shown = shown + 1; out[#out + 1] = W.VerdictLine(v) else more = more + 1 end
    end
  end
  if more > 0 then out[#out + 1] = GREY .. "+" .. W.plural(more, "more quest") .. " (/hw)|r" end
  if s.collapsed then out[#out + 1] = GREY .. "Some zones are collapsed in your quest log and not counted.|r" end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "A reply below only whispers them. Accept or decline with the game's buttons.|r"
  return table.concat(out, "\n")
end

-- The game's invite popup on screen: the PARTY_INVITE dialog, or the role invite popup (LFGInvitePopup). Only read,
-- never shown, hidden or hooked.
function W.InvitePopup()
  local find = rawget(_G, "StaticPopup_FindVisible")
  if type(find) == "function" then
    local ok, p = pcall(find, "PARTY_INVITE")
    if ok and type(p) == "table" then return p end
  end
  local lfg = rawget(_G, "LFGInvitePopup")
  if type(lfg) == "table" and type(lfg.IsShown) == "function" then
    local ok, on = pcall(lfg.IsShown, lfg)
    if ok and on == true then return lfg end
  end
  return nil
end

-- Declining with the game's button (or Esc, or the popup timing out) fires no event: the card follows the popup instead.
-- Once the popup was seen and is gone, or the invite is older than any popup lives, the invite is over.
local WATCH_EVERY = 0.5
function W.WatchInvite()
  if not card or not card:IsShown() or card.sample then return end
  local inv = card.inv
  if not inv or W.session.invite ~= inv then W.HideInviteCard(); return end
  if W.InvitePopup() then inv.sawPopup = true; return end
  if inv.sawPopup or W.clockNow() - (inv.at or 0) > W.INVITE_TTL then W.ClearInvite(false) end
end

function W.BuildCard()
  if card then return card end
  card = window("HailwiseCard", 330, 240)
  card.text = fontString(card, "GameFontHighlightSmall", 306)
  card.text:SetPoint("TOPLEFT", 12, -32)
  card.replies = {}
  for i = 1, W.REPLIES do
    local b = button(card, "", 100, function()
      if card.sample then W.say("sample: this would whisper \"" .. W.db.replies[i] .. "\"."); return end
      W.Reply(i)
    end)
    b:SetPoint("BOTTOMLEFT", 10 + (i - 1) * 104, 10)
    card.replies[i] = b
  end
  -- closing it yourself (X or Esc) keeps it closed for this invite, even after a fight
  card:SetScript("OnHide", function(self)
    -- Alt+Z hides the whole UI and fires OnHide too, but the card is still shown: not closed by you
    if self:IsShown() then self.quiet = nil; return end
    local inv = W.session.invite
    if self.inv and inv == self.inv and not self.quiet then inv.closed = true end
    self.quiet = nil
  end)
  card:SetScript("OnUpdate", function(self, elapsed)   -- runs only while the card is shown
    self.tick = (self.tick or 0) + (tonumber(elapsed) or 0)
    if self.tick < WATCH_EVERY then return end
    self.tick = 0
    W.WatchInvite()
  end)
  return card
end

function W.DrawCard(inv, info, s)
  W.BuildCard()
  card.inv = inv
  card.title:SetText("Hailwise: " .. (inv.display or "?") .. " invites you")
  card.text:SetText(W.InviteText(inv, info, s))
  for i = 1, W.REPLIES do card.replies[i]:SetText(W.ReplyLabel(i)) end
  card:ClearAllPoints()
  local popup = W.InvitePopup()
  if popup and not inv.sample then inv.sawPopup = true end
  if popup then card:SetPoint("TOP", popup, "BOTTOM", 0, -6) else card:SetPoint("TOP", UIParent, "TOP", 0, -260) end
  card:Show()
  fit(card, card.text, 150, 76)
end

function W.ShowInviteCard(inv)
  if not inv or W.Paused() or W.InCombat() or inv.closed then return false end
  if not inv.sample and W.session.invite ~= inv then return false end
  -- after a fight: the invite may have been declined or have run out meanwhile
  if not inv.sample and ((inv.sawPopup and not W.InvitePopup()) or W.clockNow() - (inv.at or 0) > W.INVITE_TTL) then
    W.ClearInvite(false)
    return false
  end
  local info = W.InviterInfo(inv)
  local s = W.Summary()
  card = W.BuildCard()
  card.sample = nil
  W.DrawCard(inv, info, s)
  if W.db.opts.sound and PlaySound then W.call(PlaySound, (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081) end
  return true
end

function W.ShowSample()
  if W.Paused() then W.say("paused - /hw on to resume"); return false end
  local inv, info, s = W.Sample()
  W.BuildCard()
  card.sample = true
  W.DrawCard(inv, info, s)
  card.title:SetText("Hailwise: " .. inv.display .. " invites you " .. GREY .. "(sample)|r")
  return true
end

function W.HideInviteCard()
  if card and card:IsShown() then card.quiet = true; card:Hide() end
  if card then card.inv = nil; card.sample = nil end
end

-- "They answered" card ------------------------------------------------------------------------------------------------------
function W.BuildAskCard()
  if askCard then return askCard end
  askCard = window("HailwiseAskCard", 300, 140)
  askCard.text = fontString(askCard, "GameFontHighlightSmall", 276)
  askCard.text:SetPoint("TOPLEFT", 12, -32)
  askCard.invite = button(askCard, "Invite", 130, function() W.InviteAsked() end)
  askCard.invite:SetPoint("BOTTOMLEFT", 10, 10)
  askCard.cancel = button(askCard, "Never mind", 130, function() W.CancelAsk(false) end)
  askCard.cancel:SetPoint("BOTTOMRIGHT", -10, 10)
  askCard:SetScript("OnHide", function(self)
    if self:IsShown() then self.quiet = nil; return end   -- Alt+Z, not a close
    local a = W.session.ask
    if self.ask and a == self.ask and not self.quiet then a.closed = true end
    self.quiet = nil
  end)
  return askCard
end

function W.AskText2(a)
  return WHITE .. "\"" .. (a.heard or "") .. "\"|r\n\n" .. GREY .. "You asked about " .. (a.title or "your quest")
    .. ". Invite them if that sounds like a yes.|r"
end

function W.ShowAskCard(a)
  if not a or W.Paused() or W.InCombat() or a.closed or W.session.ask ~= a then return false end
  W.BuildAskCard()
  askCard.ask = a
  askCard.title:SetText("Hailwise: " .. a.display .. " answered")
  askCard.text:SetText(W.AskText2(a))
  askCard.invite:SetText("Invite " .. W.Cut(a.display, 14))
  askCard:ClearAllPoints()
  askCard:SetPoint("TOP", UIParent, "TOP", 0, -200)
  askCard:Show()
  fit(askCard, askCard.text, 110, 70)
  return true
end

function W.HideAskCard()
  if askCard and askCard:IsShown() then askCard.quiet = true; askCard:Hide() end
  if askCard then askCard.ask = nil end
end

-- /hw window ------------------------------------------------------------------------------------------------------------------
W.MECHANICS = "Kill credit is shared with group members near you. Quest drops are shared out between the members, so each of "
  .. "you still needs your own. Things you click or gather are never shared."

function W.ListText()
  local s = W.Summary(nil, W.session.showAll)
  local out = { GOLD .. upperFirst(W.SummaryLine(s)) .. "|r", "" }
  local lastHere = true
  for _, v in ipairs(s.list) do
    if lastHere and not v.here then out[#out + 1] = ""; out[#out + 1] = WHITE .. "Other zones|r"; lastHere = false end
    out[#out + 1] = W.VerdictLine(v)
  end
  if not W.session.showAll and s.elsewhere > 0 then
    out[#out + 1] = ""; out[#out + 1] = GREY .. W.plural(s.elsewhere, "quest") .. " in other zones (button below).|r"
  end
  if s.collapsed then out[#out + 1] = GREY .. "Some zones are collapsed in your quest log; their quests are not counted.|r" end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. W.MECHANICS .. "|r"
  local a = W.session.ask
  if a then out[#out + 1] = ""; out[#out + 1] = YELLOW .. "Waiting for " .. a.display .. " to answer.|r" end
  return table.concat(out, "\n")
end

function W.BuildUI()
  if ui then return ui end
  ui = window("HailwiseFrame", 470, 400, "HIGH")
  ui:SetPoint("CENTER", 0, 40)
  ui.title:SetText("Hailwise " .. GOLD .. "- a group and your quests|r")
  local scroll = CreateFrame("ScrollFrame", "HailwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -34); scroll:SetPoint("BOTTOMRIGHT", -32, 44)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(420, 10)
  scroll:SetScrollChild(child)
  ui.body = fontString(child, "GameFontHighlightSmall", 420)
  ui.body:SetPoint("TOPLEFT", 0, 0)
  ui.child = child
  ui.ask = button(ui, "Ask my target", 140, function() W.Ask("") end)
  ui.ask:SetPoint("BOTTOMLEFT", 10, 10)
  ui.all = button(ui, "", 140, function()
    W.session.showAll = not W.session.showAll
    W.Render()
  end)
  ui.all:SetPoint("BOTTOMRIGHT", -10, 10)
  ui:SetScript("OnShow", function() W.Render() end)
  return ui
end

function W.Render()
  if not ui or not ui:IsShown() then return false end
  ui.body:SetText(W.ListText())
  local h = (ui.body.GetStringHeight and tonumber(ui.body:GetStringHeight())) or 300
  ui.child:SetHeight(math.max(10, h + 4))
  ui.all:SetText(W.session.showAll and "This zone only" or "All zones")
  return true
end

function W.Toggle()
  W.BuildUI()
  if ui:IsShown() then ui:Hide() else ui:Show() end
end

function W.HideAll()
  W.HideInviteCard()
  W.HideAskCard()
  if ui then ui:Hide() end
end

-- In a fight the cards step aside and come back afterwards if still waiting; the /hw window is yours and stays.
function W.HideForCombat()
  local inv = W.session.invite
  if card and card:IsShown() and card.inv and inv == card.inv then inv.deferred = true end
  W.HideInviteCard()
  local a = W.session.ask
  if askCard and askCard:IsShown() and askCard.ask and a == askCard.ask then a.deferred = true end
  W.HideAskCard()
end

-- Tooltip ---------------------------------------------------------------------------------------------------------------------
function W.OnTooltip(tt)
  if tt ~= GameTooltip then return end
  if not tt or type(tt.GetUnit) ~= "function" then return end
  local ok, _, unit = pcall(tt.GetUnit, tt)
  if not ok then return end
  local line = W.TooltipLine(W.str(unit))
  if not line then return end
  tt:AddLine(line, 0.88, 0.69, 0.38)
  return true
end

local hooked = false
function W.HookTooltip()
  if hooked then return end
  hooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Unit then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) pcall(W.OnTooltip, tt) end)
    return
  end
  if GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", function(self) pcall(W.OnTooltip, self) end)
  end
end

function W.InitUI()
  W.HookTooltip()
  W.OnChange(function(what)
    W.Render()
    if what == "paused" and W.Paused() then W.HideAll() end
  end)
end
