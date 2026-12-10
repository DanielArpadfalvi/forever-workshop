-- Prepwise window: the last raid check (problems first), your own state, and the profile buttons.
local P = Prepwise
local ui
local GREEN, GREY, GOLD, WHITE, RED, TEAL = "|cff40c040", "|cff909090", "|cffd4a017", "|cffffffff", "|cffff7060", "|cff70c0a0"
local CLASS = { WARRIOR = "c79c6e", PALADIN = "f58cba", HUNTER = "abd473", ROGUE = "fff569", PRIEST = "ffffff",
  SHAMAN = "0070de", MAGE = "69ccf0", WARLOCK = "9482c9", DRUID = "ff7d0a" }

local function nameText(r)
  local c = CLASS[r.class or ""]
  return c and ("|cff" .. c .. r.name .. "|r") or r.name
end

local function raidText()
  local res = P.session.last
  if not res then return GREY .. "No check yet. Click Check, or it runs by itself when your ready check ends.|r" end
  local out = { TEAL .. P.SummaryLine(res) .. "|r", "" }
  for _, r in ipairs(res.rows) do
    if r.offline then
      out[#out + 1] = nameText(r) .. GREY .. (r.hidden and "  buffs hidden right now|r" or (r.far and "  out of range|r" or "  offline|r"))
    else
      local bits = {}
      if #r.miss > 0 then bits[#bits + 1] = RED .. "missing " .. P.MissingText(r.miss) .. "|r" end
      if #r.lost > 0 then bits[#bits + 1] = GOLD .. "lost " .. table.concat(r.lost, ", ") .. "|r" end
      for _, b in ipairs(r.soon) do bits[#bits + 1] = GOLD .. b.name .. " " .. P.Minutes(b.left) .. "|r" end
      if #bits == 0 then bits[1] = GREEN .. "ready|r" end
      local have = {}
      for _, b in ipairs(r.scan.list) do have[#have + 1] = b.name end
      out[#out + 1] = nameText(r) .. "  " .. table.concat(bits, "; ")
      if #have > 0 then out[#out + 1] = GREY .. "   " .. table.concat(have, ", ") .. "|r" end
      if r.stock then
        out[#out + 1] = GREY .. string.format("   carries %d flask, %d elixir, %d food, %d other", r.stock.flask, r.stock.elixir, r.stock.food, r.stock.other) .. "|r"
      end
    end
  end
  return table.concat(out, "\n")
end

local function selfText()
  local out = { TEAL .. "You|r  " .. GREY .. "(profile " .. P.Profile() .. ": " .. P.PROFILE_NOTES[P.Profile()] .. ")|r", "" }
  local lines = P.SelfLines()
  if #lines == 0 then out[#out + 1] = GREEN .. "Ready.|r" end
  for _, l in ipairs(lines) do out[#out + 1] = l end
  local s = P.Stock()
  out[#out + 1] = ""
  out[#out + 1] = string.format("In your bags: %d flask%s, %d elixir%s, %d raid food, %d other.", s.flask, s.flask == 1 and "" or "s", s.elixir, s.elixir == 1 and "" or "s", s.food, s.other)
  local lost = P.session.lost
  if lost and #lost > 0 then
    local names = {}
    for _, b in ipairs(lost) do names[#names + 1] = b.item or b.name end
    out[#out + 1] = GOLD .. "Fell off at your last death: " .. table.concat(names, ", ") .. "|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = GREY .. "World buffs end when you enter a Forever raid, so Prepwise does not ask for them. Elixirs and food end when you die; flasks stay.|r"
  return table.concat(out, "\n")
end

function P.Refresh()
  if not ui or not ui:IsShown() then return end
  ui.detail:SetText(ui.tab == "You" and selfText() or raidText())
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
  for name, b in pairs(ui.profiles) do if name == P.Profile() then b:LockHighlight() else b:UnlockHighlight() end end
  local lead = P.IsLead()
  for _, b in ipairs(ui.leadButtons) do if lead then b:Enable() else b:Disable() end end
end

local function button(label, width, onClick)
  local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
  b:SetSize(width, 22); b:SetText(label); b:SetScript("OnClick", onClick)
  return b
end

function P.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "PrepwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(480, 430)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "PrepwiseFrame")
  ui.tabs, ui.profiles, ui.tab, ui.leadButtons = {}, {}, "Raid", {}

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Prepwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

  local x = 120
  for _, name in ipairs(P.PROFILE_ORDER) do
    local b = button(name, 76, function() P.Slash("profile " .. name) end)
    b:SetPoint("TOPLEFT", x, -8); x = x + 80
    ui.profiles[name] = b
  end

  local dscroll = CreateFrame("ScrollFrame", "PrepwiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 12, -40); dscroll:SetSize(430, 310)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(430, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(424); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  x = 12
  for _, name in ipairs({ "Raid", "You" }) do
    local b = button(name, 70, function() ui.tab = name; P.Refresh() end)
    b:SetPoint("BOTTOMLEFT", x, 40); x = x + 74
    ui.tabs[name] = b
  end
  local check = button("Check", 84, function() P.Check(); ui.tab = "Raid"; P.Refresh() end)
  check:SetPoint("BOTTOMLEFT", 12, 12)
  local post = button("Post counts", 100, function() P.Post() end)
  post:SetPoint("BOTTOMLEFT", 100, 12)
  local whisper = button("Whisper missing", 120, function() P.WhisperMissing() end)
  whisper:SetPoint("BOTTOMLEFT", 204, 12)
  ui.leadButtons = { post, whisper }
  ui:SetScript("OnShow", P.Refresh)
end

function P.Show() if not ui then P.BuildUI() end; ui:Show(); P.Refresh() end
function P.Toggle() if not ui then P.BuildUI() end; if ui:IsShown() then ui:Hide() else P.Show() end end
P.OnChange(function() P.Refresh() end)
