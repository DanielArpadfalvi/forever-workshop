-- Stancewise window: one column per stance with the abilities your role needs there.
-- Red: missing from that stance's bar. Grey: on that stance's page but it cannot be used in that stance.
-- Yellow: on the bar without a key. Green: ready. Left-click a row (out of combat) puts the spell on your cursor so
-- you can drop it on the bar yourself; right-click ignores it. Nothing is placed, cast or changed for you.
local S = Stancewise
local ui
local ROW_H, COL_W, ROWS = 17, 176, 18

local COLOR = { missing = "|cffff6060", misplaced = "|cff9a9a9a", nokey = "|cffffd060", ok = "|cff70d070" }
local STATUS_TEXT = { missing = "missing", misplaced = "wrong stance", nokey = "no key", ok = "" }

-- Puts a spell on the cursor so the player can drop it on a bar. Out of combat only.
function S.Pickup(id)
  if S.InCombat() or type(id) ~= "number" then return false end
  local f = (C_Spell and C_Spell.PickupSpell) or PickupSpell
  if not f then return false end
  return (pcall(f, id))
end

local function rowTooltip(row)
  local r = row.data
  if not r or not GameTooltip then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:AddLine(r.name)
  local st = S.STANCE[row.stance].label
  if r.status == "missing" then
    GameTooltip:AddLine("Not reachable in " .. st .. " Stance.", 1, 0.4, 0.4)
    GameTooltip:AddLine("Switch to " .. st .. " Stance, then click here and drop it on your main bar,", 1, 1, 1, true)
    GameTooltip:AddLine("or drop it on a bar that does not swap with stance.", 1, 1, 1, true)
  elseif r.status == "misplaced" then
    GameTooltip:AddLine(("On your %s bar (button %d), but it cannot be used in %s Stance."):format(st, (r.slot - 1) % 12 + 1, st), 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine("If it works there on Forever, cast it once in that stance and Stancewise learns it.", 0.7, 0.7, 0.7, true)
  elseif r.status == "nokey" then
    GameTooltip:AddLine("On a bar, but its button has no key bound.", 1, 0.85, 0.4, true)
  else
    GameTooltip:AddLine("Ready" .. (r.bind and (" (key " .. r.bind .. ")") or "") .. ".", 0.5, 0.9, 0.5)
  end
  GameTooltip:AddLine(r.imp >= 2 and "Core for your role." or (r.imp == 1 and "Useful for your role." or " "), 0.7, 0.7, 0.7)
  GameTooltip:AddLine("Click: pick up  ·  Right-click: ignore", 0.6, 0.6, 0.6)
  GameTooltip:Show()
end

local function rowClick(row, mouse)
  local r = row.data
  if not r then return end
  if mouse == "RightButton" then
    S.cdb.ignore[r.key] = true
    S.say(r.name .. " ignored. /stance unignore " .. r.name:lower() .. " brings it back.")
    S.Refresh()
  elseif not S.Pickup(r.id) then
    S.say("not in combat; try again after the fight.")
  end
end

local function getRow(col, i)
  local r = col.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, col)
  r:SetSize(COL_W - 6, ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.icon = r:CreateTexture(nil, "ARTWORK"); r.icon:SetSize(ROW_H - 2, ROW_H - 2); r.icon:SetPoint("LEFT", 1, 0)
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.name:SetPoint("LEFT", ROW_H + 2, 0)
  r.name:SetWidth(100); r.name:SetJustifyH("LEFT")
  r.info = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.info:SetPoint("RIGHT", -2, 0)
  r.info:SetWidth(70); r.info:SetJustifyH("RIGHT")
  r:SetScript("OnClick", rowClick)
  r:SetScript("OnEnter", rowTooltip)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  col.rows[i] = r
  return r
end

-- What a column shows: header text and the rows (missing first). Pure, for the tests.
function S.ColumnView(res, st, current)
  local s = res.stances[st]
  local label = (S.SpellName(S.STANCE[st].id) or (S.STANCE[st].label .. " Stance"))
  if not s.known then return { header = "|cff808080" .. label .. "|r", note = "not learned yet", rows = {} } end
  local bad = 0
  for _, r in ipairs(s.rows) do if r.status == "missing" or r.status == "misplaced" then bad = bad + 1 end end
  local head = (bad > 0 and "|cffff8060" or "|cff70d070") .. label .. "|r"
  local note
  if (res.pages[st] or 0) == 0 then note = "its bar is empty"
  elseif bad > 0 then note = bad .. " to fix"
  elseif #s.rows == 0 then note = "nothing needed here"
  else note = "ready" end
  if current == st then note = note .. " · you are here" end
  return { header = head, note = note, rows = s.rows }
end

function S.Refresh()
  if not ui or not ui:IsShown() then return end
  if S.InCombat() then return end
  local res = S.Audit()
  ui.res = res
  local cur = S.CurrentStance()
  for key, b in pairs(ui.roleButtons) do
    if (S.cdb.role or "auto") == key then b:LockHighlight() else b:UnlockHighlight() end
  end
  ui.roleText:SetText("Checking for: |cffffffff" .. S.ROLE_LABEL[res.role] .. "|r" .. (S.cdb.role == "auto" and " (from your stance)" or ""))
  for _, st in ipairs(S.STANCES) do
    local col = ui.cols[st]
    local v = S.ColumnView(res, st, cur)
    col.header:SetText(v.header)
    col.note:SetText(v.note)
    local shown = 0
    for i, r in ipairs(v.rows) do
      if i > ROWS then break end
      local row = getRow(col, i)
      row.data, row.stance = r, st
      row.icon:SetTexture(S.SpellIcon(r.id) or 134400)
      row.name:SetText(COLOR[r.status] .. r.name .. "|r")
      local info = STATUS_TEXT[r.status]
      if r.status == "ok" and r.bind then info = "|cff808080" .. r.bind .. "|r" end
      row.info:SetText(info ~= "" and (COLOR[r.status] .. info .. "|r") or "")
      row:Show()
      shown = i
    end
    for i = shown + 1, #col.rows do col.rows[i]:Hide(); col.rows[i].data = nil end
    col.more:SetText(#v.rows > ROWS and ("+" .. (#v.rows - ROWS) .. " more: /stance check") or "")
  end
  local foot = {}
  local total = res.missing + res.misplaced
  foot[#foot + 1] = total == 0 and "|cff70d070Every ability your role needs is on the right stance bar.|r"
    or ("|cffff8060%d missing, %d on a stance where it cannot be used.|r"):format(res.missing, res.misplaced)
  local note = S.ShieldNote(res)
  if note then foot[#foot + 1] = "|cffffd060" .. note .. "|r" end
  if res.custom then foot[#foot + 1] = "|cff9a9a9aBars from " .. res.custom .. ": key checks skipped.|r" end
  ui.foot:SetText(table.concat(foot, "\n"))
  ui.sig = S.Signature(res)
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 20); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

function S.BuildUI()
  if ui then return ui end
  ui = CreateFrame("Frame", "StancewiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  S.ui = ui
  ui:SetSize(COL_W * 3 + 30, 470)
  ui:SetPoint("CENTER", 0, 60)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "StancewiseFrame")

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Stancewise")
  ui.close = CreateFrame("Button", "StancewiseFrameClose", ui, "UIPanelCloseButton")
  ui.close:SetPoint("TOPRIGHT", 0, 0)
  ui.close:SetScript("OnClick", function() ui:Hide() end)

  ui.roleButtons = {}
  local x = 12
  for _, key in ipairs({ "tank", "arms", "fury", "auto" }) do
    local b = button(ui, key == "auto" and "Auto" or S.ROLE_LABEL[key], 60, function() S.Slash("role " .. key) end)
    b:SetPoint("TOPLEFT", x, -34); x = x + 62
    ui.roleButtons[key] = b
  end
  ui.roleText = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.roleText:SetPoint("LEFT", ui.roleButtons.auto, "RIGHT", 10, 0)

  ui.cols = {}
  for i, st in ipairs(S.STANCES) do
    local col = CreateFrame("Frame", nil, ui)
    col:SetSize(COL_W - 6, ROW_H * ROWS)
    col:SetPoint("TOPLEFT", 12 + (i - 1) * (COL_W + 2), -96)
    col.rows = {}
    col.header = ui:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    col.header:SetPoint("BOTTOMLEFT", col, "TOPLEFT", 2, 16)
    col.note = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    col.note:SetPoint("BOTTOMLEFT", col, "TOPLEFT", 2, 3)
    col.more = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    col.more:SetPoint("TOPLEFT", col, "BOTTOMLEFT", 2, -2)
    ui.cols[st] = col
  end

  ui.foot = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.foot:SetPoint("BOTTOMLEFT", 14, 30); ui.foot:SetWidth(COL_W * 3); ui.foot:SetJustifyH("LEFT")
  local hint = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 14, 12); hint:SetWidth(COL_W * 3); hint:SetJustifyH("LEFT")
  hint:SetText("Click an ability to pick it up, right-click to ignore it. Each stance edits its own main bar. /stance help")

  ui:SetScript("OnShow", function() S.Refresh() end)
  -- Closing remembers the problems it showed: the window does not open on its own again for the same ones.
  ui:SetScript("OnHide", function()
    if S.cdb then S.cdb.closedSig = ui.sig or S.cdb.closedSig end
    S.autoOpened = false
  end)
  return ui
end

-- auto: opened by Stancewise itself (after a trainer), not by the player.
function S.Show(auto)
  if S.InCombat() then return false end
  S.BuildUI()
  S.autoOpened = auto and true or false
  ui:Show()
  S.Refresh()
  if auto and S.db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPEN) or 850) end
  return true
end

function S.Hide() if ui and ui:IsShown() then ui:Hide() end end
function S.Toggle()
  S.BuildUI()
  if ui:IsShown() then ui:Hide() else S.Show(false) end
end
function S.IsShown() return ui ~= nil and ui:IsShown() == true end
