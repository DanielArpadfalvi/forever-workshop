-- Assignwise windows: the planner (plans, editor, roster check, send/post/whisper) and the small "your job" frame.
local A = Assignwise
local ui, job
local GREY, GOLD, RED, GREEN, TEAL, WHITE = "|cff909090", "|cffd4a017", "|cffff7060", "|cff60d060", "|cff70c0a0", "|cffffffff"
local CLASS = { WARRIOR = "c79c6e", PALADIN = "f58cba", HUNTER = "abd473", ROGUE = "fff569", PRIEST = "ffffff",
  SHAMAN = "0070de", MAGE = "69ccf0", WARLOCK = "9482c9", DRUID = "ff7d0a" }
local CLASS_NAMES = { WARRIOR = "warrior", PALADIN = "paladin", HUNTER = "hunter", ROGUE = "rogue", PRIEST = "priest",
  SHAMAN = "shaman", MAGE = "mage", WARLOCK = "warlock", DRUID = "druid" }

-- Text of the check panel for the active plan.
function A.CheckText(name)
  local text = name and A.db.plans[name]
  if not text then return GREY .. "No plan. Start one with a template button.|r" end
  local plan = A.Parse(text)
  local out = {}
  if not A.GroupKind() then
    out[#out + 1] = GREY .. "Not in a group: names are checked when you are.|r"
  else
    local res = A.Check(plan)
    if #res.unknown > 0 then out[#out + 1] = RED .. "Not in the group: " .. table.concat(res.unknown, ", ") .. "|r" end
    if #res.offline > 0 then out[#out + 1] = GOLD .. "Offline: " .. table.concat(res.offline, ", ") .. "|r" end
    if #res.open > 0 then out[#out + 1] = GOLD .. "Open: " .. table.concat(res.open, ", ") .. "|r" end
    if #res.empty > 0 then out[#out + 1] = GOLD .. "Nobody in the group for: " .. table.concat(res.empty, ", ") .. "|r" end
    if #res.unassigned > 0 then
      local parts = {}
      for c, n in pairs(res.counts) do parts[#parts + 1] = n .. " " .. (CLASS_NAMES[c] or c:lower()) end
      table.sort(parts)
      out[#out + 1] = GREY .. "No job: " .. table.concat(res.unassigned, ", ") .. " (" .. table.concat(parts, ", ") .. ")|r"
    end
    if #out == 0 then out[#out + 1] = GREEN .. "Everyone has a job and every name is in the group.|r" end
    if A.state.sentName then
      local have, without = A.AckSummary()
      out[#out + 1] = TEAL .. string.format("Sent \"%s\": %d have it", A.state.sentName, have) .. (#without > 0 and ("; without the addon: " .. table.concat(without, ", ")) or "") .. "|r"
    end
  end
  return table.concat(out, "\n")
end

-- The received plan, your lines highlighted.
function A.CurrentText()
  local r = A.db.received
  if not r then return GREY .. "No assignments received yet. When your raid leader sends them, they appear here.|r" end
  local me = A.Me()
  local out = { TEAL .. r.name .. "|r" .. GREY .. "  from " .. (r.from or "?") .. "|r", "" }
  for _, l in ipairs(A.Parse(r.text).lines) do
    local mine = false
    if l.kind == "assign" then for _, t in ipairs(l.tokens) do if A.Matches(t, me) then mine = true end end end
    if l.kind == "all" then mine = true end
    local s = A.Icons(l.raw)
    if l.kind == "assign" then
      -- color names by class when they are in the group
      local roster = {}
      for _, m in ipairs(A.Roster()) do roster[m.key] = m end
      local label, rest = l.raw:match("^(.-):%s*(.*)$")
      rest = rest:gsub("([%a\128-\255][%a\128-\255']*)", function(w)
        local m = roster[w:lower()]
        if m and CLASS[m.class or ""] then return "|cff" .. CLASS[m.class] .. w .. "|r" end
      end)
      s = A.Icons(label) .. ": " .. rest
    end
    out[#out + 1] = mine and (GOLD .. "> |r" .. WHITE .. s .. "|r") or ("  " .. s)
  end
  return table.concat(out, "\n")
end

local function button(parent, label, width, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(width, 22); b:SetText(label); b:SetScript("OnClick", onClick)
  return b
end

function A.Refresh()
  A.RefreshJob()
  if not ui or not ui:IsShown() then return end
  local names = A.PlanNames()
  local maxOff = math.max(0, #names - #ui.planButtons)
  ui.planOffset = math.min(math.max(ui.planOffset or 0, 0), maxOff)
  for i, b in ipairs(ui.planButtons) do
    local n = names[i + ui.planOffset]
    if n then b:SetText(n); b.plan = n; b:Show(); if n == A.db.active then b:LockHighlight() else b:UnlockHighlight() end
    else b:Hide() end
  end
  local editing = ui.tab == "Plans"
  for _, w in ipairs(ui.planWidgets) do if editing then w:Show() else w:Hide() end end
  for _, w in ipairs(ui.currentWidgets) do if editing then w:Hide() else w:Show() end end
  for name, b in pairs(ui.tabs) do if name == ui.tab then b:LockHighlight() else b:UnlockHighlight() end end
  if editing then
    local text = A.db.active and A.db.plans[A.db.active] or ""
    if not ui.edit:HasFocus() or ui.editPlan ~= A.db.active then ui.edit:SetText(text) end
    ui.editPlan = A.db.active
    ui.check:SetText(A.CheckText(A.db.active))
    local lead = A.IsLead()
    for _, b in ipairs(ui.leadButtons) do if lead and A.db.active then b:Enable() else b:Disable() end end
    if A.db.active then ui.delete:Enable() else ui.delete:Disable() end
  else
    ui.current:SetText(A.CurrentText())
    ui.currentChild:SetHeight(math.max(1, (ui.current.GetStringHeight and ui.current:GetStringHeight() or 300) + 10))
  end
end

function A.BuildUI()
  if ui then return end
  ui = CreateFrame("Frame", "AssignwiseFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  ui:SetSize(620, 460)
  ui:SetPoint("CENTER", 0, 40)
  ui:SetFrameStrata("DIALOG")
  ui:SetMovable(true); ui:EnableMouse(true); ui:RegisterForDrag("LeftButton")
  ui:SetScript("OnDragStart", ui.StartMoving); ui:SetScript("OnDragStop", ui.StopMovingOrSizing)
  ui:SetClampedToScreen(true)
  if ui.SetBackdrop then
    ui:SetBackdrop({ bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  ui:Hide()
  tinsert(UISpecialFrames, "AssignwiseFrame")
  ui.tab = A.IsLead() and "Plans" or "Current"
  ui.planButtons, ui.planWidgets, ui.currentWidgets, ui.leadButtons, ui.tabs = {}, {}, {}, {}, {}

  local title = ui:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 12, -10); title:SetText("Assignwise")
  local close = CreateFrame("Button", nil, ui, "UIPanelCloseButton"); close:SetPoint("TOPRIGHT", 0, 0)
  local x = 130
  for _, name in ipairs({ "Plans", "Current" }) do
    local b = button(ui, name, 80, function() ui.tab = name; A.Refresh() end)
    b:SetPoint("TOPLEFT", x, -8); x = x + 84
    ui.tabs[name] = b
  end

  -- Plans tab: list on the left, editor, check panel, buttons.
  for i = 1, 10 do
    local b = button(ui, "", 120, function(self) A.db.active = self.plan; A.Refresh() end)
    b:SetPoint("TOPLEFT", 12, -40 - (i - 1) * 24)
    -- More than 10 plans: scroll the list with the mouse wheel.
    if b.EnableMouseWheel then
      b:EnableMouseWheel(true)
      b:SetScript("OnMouseWheel", function(_, delta) A.ScrollPlans(-delta) end)
    end
    ui.planButtons[i] = b
  end
  local ty = -290
  for _, t in ipairs(A.TEMPLATES) do
    local b = button(ui, "+ " .. t.name, 120, function()
      local base, n = t.name, 1
      local name = base
      while A.db.plans[name] do n = n + 1; name = base .. " " .. n end
      A.NewPlan(name, t.name); A.Refresh()
    end)
    b:SetPoint("TOPLEFT", 12, ty); ty = ty - 24
    ui.planWidgets[#ui.planWidgets + 1] = b
  end
  -- Deleting takes a second click within 3 seconds.
  ui.delete = button(ui, "Delete plan", 120, function(self)
    if not A.db.active then return end
    local t = GetTime and GetTime() or 0
    if self.armed and t - self.armed <= 3 then
      self.armed = nil; self:SetText("Delete plan")
      A.DeletePlan(A.db.active); A.Refresh()
    else
      self.armed = t; self:SetText("Click to confirm")
      if C_Timer and C_Timer.After then C_Timer.After(3, function() if self.armed == t then self.armed = nil; self:SetText("Delete plan") end end) end
    end
  end)
  ui.delete:SetPoint("TOPLEFT", 12, ty - 6)
  ui.planWidgets[#ui.planWidgets + 1] = ui.delete
  for _, b in ipairs(ui.planButtons) do ui.planWidgets[#ui.planWidgets + 1] = b end

  local escroll = CreateFrame("ScrollFrame", "AssignwiseEditScroll", ui, "UIPanelScrollFrameTemplate")
  escroll:SetPoint("TOPLEFT", 146, -40); escroll:SetSize(440, 230)
  ui.edit = CreateFrame("EditBox", "AssignwiseEdit", escroll)
  ui.edit:SetMultiLine(true); ui.edit:SetAutoFocus(false); ui.edit:SetFontObject(ChatFontNormal or GameFontHighlight)
  ui.edit:SetWidth(430); ui.edit:SetMaxLetters(4000)
  ui.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  ui.edit:SetScript("OnTextChanged", function(self, userInput)
    if userInput and A.db.active then A.db.plans[A.db.active] = self:GetText(); ui.check:SetText(A.CheckText(A.db.active)) end
  end)
  escroll:SetScrollChild(ui.edit)
  escroll:EnableMouse(true)
  escroll:SetScript("OnMouseDown", function() ui.edit:SetFocus() end)
  ui.planWidgets[#ui.planWidgets + 1] = escroll

  ui.check = ui:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  ui.check:SetPoint("TOPLEFT", 146, -280); ui.check:SetWidth(450); ui.check:SetJustifyH("LEFT"); ui.check:SetJustifyV("TOP")
  ui.planWidgets[#ui.planWidgets + 1] = ui.check

  local send = button(ui, "Send to raid", 110, function() A.Send(A.db.active); A.Refresh() end)
  send:SetPoint("BOTTOMLEFT", 146, 12)
  local post = button(ui, "Post in chat", 110, function() A.Post(A.db.active) end)
  post:SetPoint("BOTTOMLEFT", 260, 12)
  local whisper = button(ui, "Whisper missing", 130, function() local n = A.WhisperMissing(); A.say(n > 0 and ("Whispering " .. n .. " players.") or "Nobody to whisper.") end)
  whisper:SetPoint("BOTTOMLEFT", 374, 12)
  ui.leadButtons = { send, post, whisper }
  for _, b in ipairs(ui.leadButtons) do ui.planWidgets[#ui.planWidgets + 1] = b end
  local hint = ui:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("BOTTOMLEFT", 146, 40); hint:SetWidth(450); hint:SetJustifyH("LEFT")
  hint:SetText("One line each: {skull}: Name, Name (note)  ·  classes: priests  ·  groups: g1  ·  Everyone: text")
  ui.planWidgets[#ui.planWidgets + 1] = hint

  -- Current tab: the received plan.
  local cscroll = CreateFrame("ScrollFrame", "AssignwiseCurrentScroll", ui, "UIPanelScrollFrameTemplate")
  cscroll:SetPoint("TOPLEFT", 12, -40); cscroll:SetSize(570, 370)
  ui.currentChild = CreateFrame("Frame", nil, cscroll); ui.currentChild:SetSize(570, 1)
  cscroll:SetScrollChild(ui.currentChild)
  ui.current = ui.currentChild:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  ui.current:SetPoint("TOPLEFT", 0, 0); ui.current:SetWidth(560); ui.current:SetJustifyH("LEFT"); ui.current:SetJustifyV("TOP")
  ui.currentWidgets = { cscroll }

  ui:SetScript("OnShow", A.Refresh)
end

-- The small "your job" frame.
function A.BuildJob()
  if job then return end
  job = CreateFrame("Frame", "AssignwiseJobFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  job:SetSize(260, 40)
  job:SetPoint("TOP", 0, -120)
  job:SetMovable(true); job:EnableMouse(true); job:RegisterForDrag("LeftButton")
  job:SetScript("OnDragStart", job.StartMoving); job:SetScript("OnDragStop", job.StopMovingOrSizing)
  job:SetClampedToScreen(true)
  if job.SetBackdrop then
    job:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", tile = true, tileSize = 16, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    if job.SetBackdropColor then job:SetBackdropColor(0, 0, 0, 0.7) end
  end
  job.text = job:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  job.text:SetPoint("TOPLEFT", 8, -8); job.text:SetWidth(230); job.text:SetJustifyH("LEFT")
  -- Closing it (right-click, the x, or Esc) keeps it hidden until a new plan arrives.
  local function dismiss()
    local r = A.db.received
    job.dismissed = r and (r.id or r.at or r.name) or true
  end
  job:SetScript("OnMouseUp", function(_, btn)
    if btn == "RightButton" then
      dismiss()
      job:Hide()
    elseif A.Show then A.Show("Current") end
  end)
  -- (IsShown stays true when only the whole UI is hidden, e.g. Alt+Z: that is not a close)
  job:SetScript("OnHide", function() if not job.hiding and not job:IsShown() then dismiss() end end)
  local close = CreateFrame("Button", "AssignwiseJobFrameClose", job)
  close:SetSize(16, 16); close:SetPoint("TOPRIGHT", -2, -2)
  close:SetNormalFontObject("GameFontHighlightSmall"); close:SetText("x")
  close:SetScript("OnClick", function() dismiss(); job:Hide() end)
  job.close = close
  tinsert(UISpecialFrames, "AssignwiseJobFrame")
  job.hiding = true; job:Hide(); job.hiding = nil
end

-- Hides the job frame without counting it as closed by the player.
local function hideJob()
  if not job then return end
  job.hiding = true; job:Hide(); job.hiding = nil
end

-- /assign off: every window goes away at once.
function A.HideAll()
  hideJob()
  if ui then ui:Hide() end
end

function A.JobText()
  local r = A.db.received
  if not r then return nil end
  local mine = A.LinesFor(A.Parse(r.text), A.Me())
  if #mine == 0 then return nil end
  local t = { GOLD .. "Your job|r " .. GREY .. "(" .. r.name .. ")|r" }
  for _, e in ipairs(mine) do t[#t + 1] = A.Icons(A.LineText(e)) end
  return table.concat(t, "\n")
end

function A.ScrollPlans(step)
  if not ui then return end
  ui.planOffset = (ui.planOffset or 0) + step
  A.Refresh()
end

function A.RefreshJob(force)
  local text = A.db and A.db.showFrame and not A.IsPaused() and A.GroupKind() and A.JobText()
  if not text then hideJob() return end
  if not job then A.BuildJob() end
  local r = A.db.received
  local current = r and (r.id or r.at or r.name) or true
  if job.dismissed ~= nil and not force then
    if job.dismissed == current then hideJob() return end
    job.dismissed = nil
  end
  if force then job.dismissed = nil end
  job.text:SetText(text)
  local h = job.text.GetStringHeight and job.text:GetStringHeight() or 40
  job:SetHeight(math.max(30, (h or 40) + 16))
  job:Show()
end
function A.ShowJob() A.RefreshJob(true) end

function A.Show(tab) if not ui then A.BuildUI() end; if tab then ui.tab = tab end; ui:Show(); A.Refresh() end
function A.Toggle() if not ui then A.BuildUI() end; if ui:IsShown() then ui:Hide() else A.Show() end end
A.OnChange(function() A.Refresh() end)
