-- Rulewise windows: the note card, the rulebook (/rules) and the copy box.
-- Every window has a close button and closes on Esc. Nothing opens in combat; a note hides when a fight starts and
-- comes back after it. Closing a note (X, Esc or "Got it") marks it seen; "Later" keeps it for the next time.
-- The rulebook is redrawn only while it is open.
local W = Rulewise
local card, book, copy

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

local function window(name, w, h, strata)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  f:SetFrameStrata(strata or "DIALOG")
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
  local h = (fs.GetStringHeight and tonumber(fs:GetStringHeight())) or 80
  f:SetHeight(math.max(minH, h + extra))
end

-- Note card ----------------------------------------------------------------------------------------------------------------
local hiding = false
local answering = false
local function hideCard()
  if card and card:IsShown() then hiding = true; card:Hide(); hiding = false end
end

local function render()
  if not card or not card:IsShown() or not card.rule then return end
  local r = card.rule
  card.title:SetText("Forever: " .. r.title)
  local text = W.NoteText(r, card.ctx)
  local waiting = W.Waiting()
  if waiting > 0 then text = text .. "\n" .. W.GREY .. W.plural(waiting, "more note") .. " after this one.|r" end
  card.text:SetText(text)
  fit(card, card.text, 110, 70)
end

function W.ShowNote(rule, ctx, manual)
  if not card or W.InCombat() then return end
  card.rule, card.ctx, card.manual = rule, ctx or {}, manual == true
  local ask = rawget(_G, "RequestRaidInfo")
  if rule.live == "saved" and type(ask) == "function" then pcall(ask) end
  if not card:IsShown() then card:Show() end
  render()
end

-- Redraws what is open (new live data, a changed seen-state).
function W.Refresh()
  render()
  if book and book:IsShown() then
    book.text:SetText(W.BookText())
    local h = (book.text.GetStringHeight and tonumber(book.text:GetStringHeight())) or 400
    book.child:SetHeight(math.max(100, h + 10))
  end
end
W.Changed = W.Refresh

function W.HideNote() hideCard() end

-- Answering a note: "seen" or "later". The card closes first, then the next note may show.
local function answer(how)
  if answering then return end
  answering = true
  hideCard()
  card.rule = nil
  W.Answer(how)
  answering = false
end

-- Closing the card by hand (X or Esc) marks the note seen.
local function onCardHide()
  if hiding or answering or not card then return end
  -- OnHide also fires when UIParent hides (Alt+Z, a cinematic); the card is still "shown" then and comes back with it
  if card:IsShown() then return end
  card.rule = nil
  answering = true
  W.Answer("seen")
  answering = false
end

-- Rulebook ---------------------------------------------------------------------------------------------------------------
function W.ToggleBook()
  if not book then return end
  if book:IsShown() then book:Hide(); return end
  if W.InCombat() then return end
  book:Show()
  W.Refresh()
end

-- Copy box ---------------------------------------------------------------------------------------------------------------
function W.ShowCopy(text)
  if not copy or W.InCombat() or type(text) ~= "string" then return end
  copy.edit:SetText(text)
  copy:Show()
  copy.edit:SetFocus()
  copy.edit:HighlightText()
end

function W.HideForCombat()
  hideCard()
  if book and book:IsShown() then book:Hide() end
  if copy and copy:IsShown() then copy:Hide() end
end

function W.HideAll()
  W.HideForCombat()
  if card then card.rule = nil end
end

function W.InitUI()
  card = window("RulewiseNote", 360, 130, "HIGH")
  card:SetPoint("TOP", UIParent, "TOP", 0, -170)
  card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  card.text:SetPoint("TOPLEFT", 12, -30); card.text:SetWidth(336); card.text:SetJustifyH("LEFT"); card.text:SetJustifyV("TOP")
  card:SetScript("OnHide", onCardHide)
  card.gotIt = button(card, "Got it", 80, function() answer("seen") end)
  card.gotIt:SetPoint("BOTTOMLEFT", 12, 10)
  card.later = button(card, "Later", 70, function() answer("later") end)
  card.later:SetPoint("LEFT", card.gotIt, "RIGHT", 6, 0)
  card.copyBtn = button(card, "Copy", 70, function()
    if card.rule then W.ShowCopy(W.CopyText(card.rule, card.ctx)) end
  end)
  card.copyBtn:SetPoint("BOTTOMRIGHT", -12, 10)
  W.card = card

  book = window("RulewiseFrame", 520, 440)
  book:SetPoint("CENTER")
  book.title:SetText("Rulewise " .. W.VERSION .. ": what Forever does differently")
  local scroll = CreateFrame("ScrollFrame", "RulewiseFrameScroll", book, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -32); scroll:SetPoint("BOTTOMRIGHT", -30, 42)
  local child = CreateFrame("Frame", nil, scroll)
  child:SetSize(470, 400)
  scroll:SetScrollChild(child)
  book.text = child:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  book.text:SetPoint("TOPLEFT", 0, 0); book.text:SetWidth(466); book.text:SetJustifyH("LEFT"); book.text:SetJustifyV("TOP")
  book.child = child
  book.tourBtn = button(book, "Tour new notes", 130, function() book:Hide(); W.Tour() end)
  book.tourBtn:SetPoint("BOTTOMLEFT", 12, 12)
  book.closeBtn = button(book, "Close", 80, function() book:Hide() end)
  book.closeBtn:SetPoint("BOTTOMRIGHT", -12, 12)
  W.book = book

  copy = window("RulewiseCopy", 460, 220)
  copy:SetPoint("CENTER", 0, 60)
  copy.title:SetText("Rulewise - Ctrl+C to copy, then paste where you like")
  local cs = CreateFrame("ScrollFrame", "RulewiseCopyScroll", copy, "UIPanelScrollFrameTemplate")
  cs:SetPoint("TOPLEFT", 12, -32); cs:SetPoint("BOTTOMRIGHT", -30, 12)
  local edit = CreateFrame("EditBox", nil, cs)
  edit:SetMultiLine(true); edit:SetFontObject("ChatFontNormal"); edit:SetWidth(410)
  edit:SetAutoFocus(false)
  edit:SetScript("OnEscapePressed", function() copy:Hide() end)
  cs:SetScrollChild(edit)
  copy.edit = edit
  W.copy = copy
end
