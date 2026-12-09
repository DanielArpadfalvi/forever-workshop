-- Recapwise window: one death at a time, newest first, with the last seconds as a timeline.
local R = Recapwise
local ui
local GREY, GOLD, RED, GREEN, TEAL, WHITE = "|cff909090", "|cffd4a017", "|cffff7060", "|cff60d060", "|cff70c0a0", "|cffffffff"

local function color(line)
  if line:find("^Hint:") then return GOLD .. line .. "|r" end
  return line
end

local function detailText(rec)
  local out = {}
  local lines = R.Detail(rec)
  out[1] = TEAL .. lines[1] .. "|r"
  out[2] = GREY .. string.format("%s  %s%s", date and date("%Y-%m-%d %H:%M", rec.t) or "", rec.zone or "", rec.level and (", level " .. rec.level) or "") .. "|r"
  out[3] = ""
  for i = 2, #lines do out[#out + 1] = color(lines[i]) end
  out[#out + 1] = ""
  out[#out + 1] = WHITE .. "Last seconds|r"
  local tl = R.Timeline(rec, 30)
  if #tl == 0 then out[#out + 1] = GREY .. "Nothing was recorded.|r" end
  for _, l in ipairs(tl) do
    if l:find(" heal ") then l = GREEN .. l .. "|r" elseif l:find("%(crit%)") or l:find("%(crushing%)") then l = RED .. l .. "|r" end
    out[#out + 1] = l
  end
  return table.concat(out, "\n")
end

function R.Refresh()
  if not ui or not ui:IsShown() then return end
  local deaths = R.db.deaths
  if ui.index > #deaths then ui.index = #deaths end
  if ui.index < 1 then ui.index = 1 end
  local rec = deaths[ui.index]
  ui.detail:SetText(rec and detailText(rec) or (GREY .. "No deaths recorded yet.|r"))
  ui.detailChild:SetHeight(math.max(1, (ui.detail.GetStringHeight and ui.detail:GetStringHeight() or 300) + 10))
  ui.count:SetText(#deaths > 0 and string.format("%d of %d", ui.index, #deaths) or "")
  if ui.index > 1 then ui.newer:Enable() else ui.newer:Disable() end
  if ui.index < #deaths then ui.older:Enable() else ui.older:Disable() end
  if rec then ui.share:Enable() else ui.share:Disable() end
  ui.popup:SetText("Popup: " .. (R.db.popup and "on" or "off"))
  ui.party:SetText("Party: " .. (R.db.party and "on" or "off"))
end

local function button(label, width, onClick)
  local b = CreateFrame("Button", nil, ui, "UIPanelButtonTemplate")
  b:SetSize(width, 22); b:SetText(label); b:SetScript("OnClick", onClick)
  return b
end

function R.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "RecapwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(460, 420)
  ui:SetPoint("CENTER", 0, 60)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "RecapwiseFrame")
  ui.index = 1

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Recapwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  ui.count = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.count:SetPoint("TOPRIGHT", -36, -14)

  local dscroll = CreateFrame("ScrollFrame", "RecapwiseDetailScroll", ui, "UIPanelScrollFrameTemplate")
  dscroll:SetPoint("TOPLEFT", 12, -38); dscroll:SetSize(410, 330)
  ui.detailChild = CreateFrame("Frame", nil, dscroll); ui.detailChild:SetSize(410, 1)
  dscroll:SetScrollChild(ui.detailChild)
  ui.detail = ui.detailChild:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.detail:SetPoint("TOPLEFT", 0, 0); ui.detail:SetWidth(404); ui.detail:SetJustifyH("LEFT"); ui.detail:SetJustifyV("TOP")

  ui.newer = button("< Newer", 70, function() ui.index = ui.index - 1; R.Refresh() end)
  ui.newer:SetPoint("BOTTOMLEFT", 12, 12)
  ui.older = button("Older >", 70, function() ui.index = ui.index + 1; R.Refresh() end)
  ui.older:SetPoint("BOTTOMLEFT", 86, 12)
  ui.share = button("Share", 64, function() R.Share(R.db.deaths[ui.index]) end)
  ui.share:SetPoint("BOTTOMLEFT", 166, 12)
  ui.popup = button("Popup", 84, function() R.Slash("popup"); R.Refresh() end)
  ui.popup:SetPoint("BOTTOMLEFT", 238, 12)
  ui.party = button("Party", 84, function() R.Slash("party"); R.Refresh() end)
  ui.party:SetPoint("BOTTOMLEFT", 326, 12)
  ui:SetScript("OnShow", R.Refresh)
end

function R.HideUI() if ui then ui:Hide() end end

-- Opens the window on a given death (the newest when rec is nil).
function R.ShowRecap(rec)
  if not ui then R.BuildUI() end
  ui.index = 1
  if rec then for i, d in ipairs(R.db.deaths) do if d == rec then ui.index = i break end end end
  ui:Show(); R.Refresh()
end

R.OnChange(function(what) if what == "clear" and ui then ui.index = 1 end R.Refresh() end)
