-- Benchwise window: tonight's pool with who plays and who sits (and why), the click actions,
-- and the ledger of earlier nights.
local B = Benchwise
local ui
local ROW_H = 16
local ROWS_MAX = 60

local ROLE_TAG = { tank = "|cff6fa8dcTANK|r", heal = "|cff8fce00HEAL|r", dps = "|cffe06666DPS|r" }
local STATE_TAG = { play = "|cff8fce00plays|r", sit = "|cffe0b050sits|r", out = "|cff999999out|r" }
local ROLE_ORDER = { tank = 1, heal = 2, dps = 3 }

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end

local function button(parent, text, w, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetText(text); b:SetScript("OnClick", onClick)
  return b
end

-- Rows for tonight: plays (by role), then sits (next up first), then out.
function B.TonightRows()
  local s = B.Session()
  if not s then return {}, nil end
  local plan = B.Plan()
  local rows = {}
  local playing = {}
  for _, name in ipairs(plan.play) do playing[#playing + 1] = name end
  table.sort(playing, function(a, b)
    local ea, eb = s.pool[a], s.pool[b]
    local ra, rb = ROLE_ORDER[ea.role] or 4, ROLE_ORDER[eb.role] or 4
    if ra ~= rb then return ra < rb end
    return a < b
  end)
  for _, name in ipairs(playing) do rows[#rows + 1] = { name = name, state = "play" } end
  for _, name in ipairs(plan.sit) do rows[#rows + 1] = { name = name, state = "sit" } end
  for _, name in ipairs(plan.out) do rows[#rows + 1] = { name = name, state = "out" } end
  return rows, plan
end

local function rowTooltip(row)
  local name = row.key
  local s = B.Session()
  if not name then return end
  GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
  GameTooltip:AddLine(name)
  local st = B.Stats(name)
  GameTooltip:AddLine(("Played %d, sat %d of %d recorded nights."):format(st.played, st.sat, st.nights), 1, 1, 1)
  if st.streak > 0 then GameTooltip:AddLine(("Sat the last %d time%s: plays first."):format(st.streak, st.streak == 1 and "" or "s"), 0.6, 0.9, 0.6) end
  if ui.mode == "tonight" and s and s.pool[name] then
    local e = s.pool[name]
    if row.reason then GameTooltip:AddLine("Why: " .. row.reason, 0.9, 0.8, 0.5, true) end
    if e.guess then GameTooltip:AddLine("Role is a guess from the class: click to set it.", 1, 0.6, 0.3, true) end
    if e.lock and e.lock.killed and e.lock.killed > 0 then
      GameTooltip:AddLine(("Saved: %d/%d bosses%s"):format(e.lock.killed, e.lock.total or 0, e.lock.blocked and " (another ID)" or " (same ID as you)"), 1, 1, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: role   Shift-click: core   Ctrl-click: plays / sits / auto", 0.7, 0.7, 0.7, true)
    GameTooltip:AddLine("Alt-click: offers to sit   Right-click: not here tonight   Shift-right-click: remove", 0.7, 0.7, 0.7, true)
  end
  GameTooltip:Show()
end

-- Row clicks act on the name the row showed, and only if that player is still in the pool.
local function rowClick(row, mouse)
  local name = row.key
  local s = B.Session()
  if ui.mode ~= "tonight" or not name or not s or not s.pool[name] then B.Refresh(); return end
  if mouse == "RightButton" then
    if IsShiftKeyDown() then B.Remove(name) else B.Toggle(name, "away") end
  elseif IsShiftKeyDown() then B.Toggle(name, "core")
  elseif IsControlKeyDown() then B.CycleForce(name)
  elseif IsAltKeyDown and IsAltKeyDown() then B.Toggle(name, "offer")
  else B.CycleRole(name) end
end
B.RowClick = rowClick

local function getRow(i)
  local r = ui.rows[i]
  if r then return r end
  r = CreateFrame("Button", nil, ui.list)
  r:SetSize(392, ROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
  r.role = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.role:SetPoint("LEFT", 2, 0); r.role:SetWidth(36); r.role:SetJustifyH("LEFT")
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.name:SetPoint("LEFT", 40, 0); r.name:SetWidth(150); r.name:SetJustifyH("LEFT")
  r.hist = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.hist:SetPoint("LEFT", 192, 0); r.hist:SetWidth(60); r.hist:SetJustifyH("LEFT")
  r.info = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall"); r.info:SetPoint("RIGHT", -2, 0); r.info:SetWidth(140); r.info:SetJustifyH("RIGHT")
  r:SetScript("OnClick", rowClick)
  r:SetScript("OnEnter", rowTooltip)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  ui.rows[i] = r
  return r
end

local function shortReason(text)
  if not text then return "" end
  if #text > 26 then return text:sub(1, 25) .. "\226\128\166" end
  return text
end

local function setArmed(btn, armed, label, armedLabel)
  btn:SetText(armed and armedLabel or label)
end

function B.Refresh()
  if not ui or not ui:IsShown() then return end
  local s = B.Session()
  local raid = B.RaidDef()
  for key, b in pairs(ui.raidButtons) do
    if raid.key == key then b:LockHighlight() else b:UnlockHighlight() end
  end
  local _, ledgerKey = B.Ledger()
  local shown = 0
  if ui.mode == "ledger" then
    ui.modeBtn:SetText("Tonight")
    local rows = B.LedgerRows()
    ui.status:SetText(("Ledger '%s': %s."):format(ledgerKey, B.Plural(#B.Ledger().nights, "recorded night")))
    ui.counts:SetText("Owed players (sat last time) are at the top.")
    for i, r in ipairs(rows) do
      if i > ROWS_MAX then break end
      local row = getRow(i)
      row.key, row.reason = r.name, nil
      row.role:SetText(ROLE_TAG[r.role] or "")
      row.name:SetText(classColor(r.class) .. r.name .. "|r")
      row.hist:SetText(("%d/%d"):format(r.sat, r.nights))
      row.info:SetText(r.streak > 0 and ("|cff8fce00owed|r (sat " .. r.streak .. ")") or (r.lastSat and date and ("sat " .. date("%b %d", r.lastSat)) or ""))
      row:Show()
      shown = i
    end
    ui.empty:SetText("No nights recorded yet. Confirm a night to start the rotation.")
  else
    ui.modeBtn:SetText("Ledger")
    local rows, plan = B.TonightRows()
    if not s then
      ui.status:SetText("Pick a raid to start tonight's pool.")
      ui.counts:SetText("")
    else
      ui.status:SetText(("%s (%d) \194\183 %d play \194\183 %d sit \194\183 ledger '%s'%s"):format(raid.short, raid.size, #plan.play, #plan.sit, ledgerKey,
        s.confirmed and " \194\183 |cff8fce00recorded|r" or ""))
      local parts = {}
      for _, role in ipairs(B.ROLES) do
        local want = raid.comp[role]
        local color = (want and plan.counts[role] < want) and "|cffff6060" or "|cffffffff"
        parts[#parts + 1] = ROLE_TAG[role] .. " " .. color .. plan.counts[role] .. (want and ("/" .. want) or "") .. "|r"
      end
      local short = {}
      if plan.short.tank then short[#short + 1] = B.Plural(plan.short.tank, "tank") end
      if plan.short.heal then short[#short + 1] = B.Plural(plan.short.heal, "healer") end
      if plan.short.total then short[#short + 1] = B.Plural(plan.short.total, "player") end
      local q = B.QueryPending()
      ui.counts:SetText(table.concat(parts, "   ") .. (#short > 0 and ("   |cffff6060short: " .. table.concat(short, ", ") .. "|r") or "")
        .. (q and ("   |cff999999checking saves (" .. q.answers .. ")|r") or ""))
    end
    for i, r in ipairs(rows) do
      if i > ROWS_MAX then break end
      local e = s.pool[r.name]
      local row = getRow(i)
      row.key, row.reason = r.name, plan.reason[r.name]
      row.role:SetText((ROLE_TAG[e.role] or "") .. (e.guess and "|cffff9933?|r" or ""))
      local flags = (e.core and " |cff8fce00core|r" or "") .. (e.offer and " |cff999999offers|r" or "")
        .. (e.force and (" |cffe0b050" .. e.force .. "!|r") or "") .. (e.lock and e.lock.blocked and " |cffff6060saved|r" or "")
      row.name:SetText(classColor(e.class) .. r.name .. "|r" .. flags)
      local st = B.Stats(r.name)
      row.hist:SetText(st.nights > 0 and ("sat %d/%d"):format(st.sat, st.nights) or "|cff999999new|r")
      row.info:SetText(STATE_TAG[r.state] .. " |cff999999" .. shortReason(plan.reason[r.name]) .. "|r")
      row:Show()
      shown = i
    end
    ui.empty:SetText(s and "Nobody in the pool. Join a group, press + Guild, or /bench add <name>." or "Pick a raid above: your group joins tonight's pool.")
  end
  for i = shown + 1, #ui.rows do ui.rows[i]:Hide(); ui.rows[i].key = nil end
  ui.list:SetHeight(math.max(1, shown * ROW_H))
  ui.empty:SetShown(shown == 0)
  setArmed(ui.confirmBtn, B.Armed("confirm"), s and s.confirmed and "Re-record" or "Confirm night", "|cffff9933Click to record|r")
  setArmed(ui.undoBtn, B.Armed("undo"), "Undo last", "|cffff9933Click to undo|r")
end

function B.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "BenchwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(430, 520)
  ui:SetPoint("CENTER", 200, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "BenchwiseFrame")
  ui.rows = {}
  ui.mode = "tonight"

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Benchwise: who sits tonight?")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)

  ui.raidButtons = {}
  local x = 12
  for _, key in ipairs(B.RAID_ORDER) do
    local r = B.RAIDS[key]
    local label = key == "custom" and "Custom" or (r.short .. " " .. r.size)
    local w = key == "custom" and 70 or 104
    local b = button(ui, label, w, function()
      if B.Session() then B.SetRaid(key) else B.NewSession(key) end
    end)
    b:SetPoint("TOPLEFT", x, -34); x = x + w + 2
    ui.raidButtons[key] = b
  end

  ui.status = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.status:SetPoint("TOPLEFT", 14, -62); ui.status:SetWidth(400); ui.status:SetJustifyH("LEFT")
  ui.counts = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.counts:SetPoint("TOPLEFT", 14, -78); ui.counts:SetWidth(400); ui.counts:SetJustifyH("LEFT")

  local scroll = CreateFrame("ScrollFrame", "BenchwiseScroll", ui, "UIPanelScrollFrameTemplate")
  scroll:SetPoint("TOPLEFT", 12, -96); scroll:SetSize(380, 290)
  ui.list = CreateFrame("Frame", nil, scroll); ui.list:SetSize(392, 1)
  scroll:SetScrollChild(ui.list)
  ui.empty = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  ui.empty:SetPoint("TOPLEFT", scroll, "TOPLEFT", 4, -6); ui.empty:SetWidth(370); ui.empty:SetJustifyH("LEFT")

  -- pool buttons
  local fromGroup = button(ui, "From group", 96, function()
    if not B.Session() then B.NewSession() else B.ScanGroup(); B.Changed() end
  end)
  fromGroup:SetPoint("TOPLEFT", 12, -394)
  local guild = button(ui, "+ Guild 60s", 96, function()
    if not B.Session() then B.NewSession() end
    if not (IsInGuild and IsInGuild()) then B.say("you are not in a guild."); return end
    local n = B.ScanGuild()
    if n == 0 then B.WantGuild() else B.say(("%s from the guild joined tonight's pool."):format(B.Plural(n, "online level-60 member"))) end
  end)
  guild:SetPoint("LEFT", fromGroup, "RIGHT", 4, 0)
  local locks = button(ui, "Check saves", 96, function()
    local n, why = B.AskLockouts()
    if why == "custom" then B.say("save checks work for Barrow Deeps, Hyjal and Onyxia.")
    elseif not why and n == 0 then B.say(B.NO_ASK_TEXT) end
  end)
  locks:SetPoint("LEFT", guild, "RIGHT", 4, 0)
  ui.modeBtn = button(ui, "Ledger", 96, function()
    ui.mode = (ui.mode == "ledger") and "tonight" or "ledger"
    B.Refresh()
  end)
  ui.modeBtn:SetPoint("LEFT", locks, "RIGHT", 4, 0)

  -- click actions
  local whisper = button(ui, "Whisper sitters", 122, function()
    local n, extra = B.WhisperSitters()
    if extra == "nosession" or extra == "lockdown" or extra == "combat" then return end
    B.say(("whispered %s.%s"):format(B.Plural(n, "player"), type(extra) == "number" and (" " .. extra .. " left: click again.") or ""))
  end)
  whisper:SetPoint("TOPLEFT", 12, -420)
  local announce = button(ui, "Announce", 96, function()
    local _, why = B.Announce()
    if why == "nochannel" then B.say("not in a group or guild: nothing to post to.") end
  end)
  announce:SetPoint("LEFT", whisper, "RIGHT", 4, 0)
  local invite = button(ui, "Invite players", 122, function()
    B.say(B.InviteText(B.InviteIn()))
  end)
  invite:SetPoint("LEFT", announce, "RIGHT", 4, 0)

  ui.confirmBtn = button(ui, "Confirm night", 122, function()
    if not B.Session() then return end
    if B.Armed("confirm") then
      local night = B.Confirm()
      if night then B.say(("recorded: %d played, %d sat."):format(#night.played, #night.sat)) end
    else B.ArmConfirm() end
  end)
  ui.confirmBtn:SetPoint("TOPLEFT", 12, -446)
  ui.undoBtn = button(ui, "Undo last", 96, function()
    if B.Armed("undo") then
      local night = B.Undo()
      if night then B.say("removed the last recorded night.") end
    elseif not B.ArmUndo() then B.say("no recorded nights.") end
  end)
  ui.undoBtn:SetPoint("LEFT", ui.confirmBtn, "RIGHT", 4, 0)
  local split = button(ui, "Two groups?", 122, function() SlashCmdList.BENCHWISE("split") end)
  split:SetPoint("LEFT", ui.undoBtn, "RIGHT", 4, 0)

  local foot = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  foot:SetPoint("BOTTOMLEFT", 14, 12); foot:SetWidth(400); foot:SetJustifyH("LEFT")
  foot:SetText("Whoever sat last time plays first. Hover a name for why and for the clicks. Nothing is recorded until you confirm. /bench help")

  ui:SetScript("OnShow", B.Refresh)
  -- closing the window (X or Esc) disarms the two-click buttons and stops a running save check
  -- (Alt+Z hides the whole interface and fires OnHide too: that is not closing the window)
  ui:SetScript("OnHide", function()
    if UIParent and UIParent.IsShown and UIParent:IsShown() == false then return end
    B.CancelPending()
  end)
end

function B.Show() if not ui then B.BuildUI() end; ui:Show(); B.Refresh() end
function B.ToggleWindow() if not ui then B.BuildUI() end; if ui:IsShown() then ui:Hide() else B.Show() end end
function B.Hide() if ui then ui:Hide() end end
function B.UI() return ui end
