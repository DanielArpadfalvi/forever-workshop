-- EscortCheck: a ready check for escort quests.
-- Before you accept an escort, see which party members already have the quest,
-- ask them to pick it up, and get a loud alert when someone else starts one.
-- Uses only out-of-combat quest and group APIs.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local EC = {}
_G.EscortCheck = EC
EC.VERSION = "0.1.7"
EC.CMD = "/ec"   -- the command shown in help; /escortcheck when another addon already owns /ec

-- Is a slash command free (not used by the game or another addon)?
function EC.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.ESCORTCHECK then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "ESCORTCHECK" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /escortcheck always; the short /ec only when nothing else uses it
function EC.RegisterSlash()
  SLASH_ESCORTCHECK1 = "/escortcheck"
  if EC.SlashFree("/ec") then SLASH_ESCORTCHECK2 = "/ec"; EC.CMD = "/ec" else SLASH_ESCORTCHECK2 = nil; EC.CMD = "/escortcheck" end
end

local PREFIX = "EscortCheck"
-- auto: open the party window by itself on an escort quest; quiet: no chat lines after group events.
local DEFAULTS = { enabled = true, sound = true, auto = true, quiet = false, known = {}, ignored = {} }

-- Phrases that usually mean "keep this NPC alive while walking somewhere".
EC.PATTERNS = {
  "escort", "protect me", "protect h[ie][mr]", "accompany", "bodyguard",
  "safely to", "safely out", "safely back", "keep h[ie][mr] alive", "keep me alive",
  "see me safely", "guide me", "lead me", "follow me",
}

local db
local lastQuest -- { id = number, title = string }: the quest window read last
local shownQuest -- the quest the escort window is about (reading another quest later does not change it)
local replies = {} -- [playerName] = "READY" | "WAIT" | "HAVE" | "NEED"
local dismissed = {} -- [questID] = true: the player closed the window for this quest, so it does not pop up again this session

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0a040EscortCheck:|r " .. msg) end

-- The 12.x client can hand out hidden ("secret") values; they are treated as unknown.
local function secret(v) return issecretvalue and issecretvalue(v) end
local function text(v) if not secret(v) and type(v) == "string" and v ~= "" then return v end end
EC.Text = text

-- Paused on this character (/ec off): no windows, alerts, sounds, chat lines or replies.
function EC.Paused() return type(EscortCheckCharDB) == "table" and EscortCheckCharDB.paused == true end
local function note(msg) if db and not db.quiet then say(msg) end end

-- Detection ---------------------------------------------------------------------
function EC.LooksLikeEscort(questID, ...)
  if questID and db then
    if db.ignored[questID] then return false end
    if db.known[questID] then return true end
  end
  for i = 1, select("#", ...) do
    local text = select(i, ...)
    if type(text) == "string" and text ~= "" then
      local lower = text:lower()
      for _, p in ipairs(EC.PATTERNS) do
        if lower:find(p) then return true end
      end
    end
  end
  return false
end

-- Party status -----------------------------------------------------------------------
local function unitHasQuest(unit, questID)
  if C_QuestLog and C_QuestLog.IsUnitOnQuest then
    local ok, has = pcall(C_QuestLog.IsUnitOnQuest, unit, questID)
    if ok and not secret(has) then return has and true or false end
  end
  return nil -- unknown
end

function EC.PartyStatus(questID)
  local list = {}
  for i = 1, 4 do
    local unit = "party" .. i
    if UnitExists(unit) then
      local name = text(UnitName(unit))
      local nearby = true
      if UnitInRange then
        local ok, inRange, checked = pcall(UnitInRange, unit)
        if ok and not secret(inRange) and not secret(checked) and checked then nearby = inRange and true or false end
      end
      local online = true
      if UnitIsConnected then
        local ok, c = pcall(UnitIsConnected, unit)
        if ok and not secret(c) then online = c and true or false end
      end
      list[#list + 1] = {
        name = name or ("Party member " .. i),
        has = unitHasQuest(unit, questID),
        online = online,
        nearby = nearby,
        reply = name and replies[name],
      }
    end
  end
  return list
end

function EC.Missing(list)
  local out = {}
  for _, m in ipairs(list) do
    -- 0.1.6: an unreadable quest log plus a NEED answer is still missing
    if (m.has == false and m.reply ~= "HAVE") or (m.has == nil and m.reply == "NEED") then out[#out + 1] = m.name end
  end
  return out
end

-- Online members whose quest log could not be read and who have not answered yet.
function EC.Unknown(list)
  local out = {}
  for _, m in ipairs(list) do
    if m.online and m.has == nil and not m.reply then out[#out + 1] = m.name end
  end
  return out
end

-- UI -------------------------------------------------------------------------------
local frame, rows, askBtn

local function statusText(m)
  if not m.online then return "|cff888888offline|r" end
  local s
  -- 0.1.6: "Ready" is an answer, not proof of the quest: a log that says no still shows "needs it"
  if m.has == true or m.reply == "HAVE" then s = "|cff60d060has it|r"
  elseif m.has == false or m.reply == "NEED" then s = "|cffff5050needs it|r"
  elseif m.reply == "READY" then s = "|cff60d060has it|r"
  else s = "|cffc0c0c0unknown|r" end
  if m.reply == "READY" then s = s .. "  |cff60d060ready|r"
  elseif m.reply == "WAIT" then s = s .. "  |cffffb040wait!|r" end
  if not m.nearby then s = s .. "  |cffffb040far away|r" end
  return s
end

function EC.Refresh()
  if not frame or not shownQuest then return end
  frame.title:SetText("Escort: " .. (shownQuest.title or "?"))
  local list = EC.PartyStatus(shownQuest.id)
  for i = 1, 4 do
    local m = list[i]
    if m then rows[i]:SetText(m.name .. "  " .. statusText(m)) else rows[i]:SetText("") end
  end
  local missing, unknown = EC.Missing(list), EC.Unknown(list)
  if #list == 0 then
    frame.summary:SetText("You are not in a party.")
  elseif #missing == 0 and #unknown > 0 then
    frame.summary:SetText("|cffffb040Could not check: " .. table.concat(unknown, ", ") .. ". Ask the party.|r")
  elseif #missing == 0 then
    frame.summary:SetText("|cff60d060Everyone can join. Go ahead!|r")
  else
    frame.summary:SetText("|cffff5050Missing: " .. table.concat(missing, ", ") .. "|r")
  end
end

local function button(parent, text, x, onClick)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(108, 24)
  b:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 12)
  b:SetText(text)
  b:SetScript("OnClick", onClick)
  return b
end

local function buildFrame()
  if frame then return end
  frame = CreateFrame("Frame", "EscortCheckFrame", UIParent, "BasicFrameTemplateWithInset")
  frame:SetSize(360, 214)
  frame:SetPoint("CENTER", UIParent, "CENTER", 0, 160)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
  frame:SetFrameStrata("DIALOG")
  tinsert(UISpecialFrames, "EscortCheckFrame")

  frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  frame.title:SetPoint("TOP", frame, "TOP", 0, -5)

  local hint = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  hint:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -32)
  hint:SetText("This looks like an escort quest. Your party:")

  rows = {}
  for i = 1, 4 do
    local fs = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("TOPLEFT", frame, "TOPLEFT", 22, -32 - i * 20)
    fs:SetJustifyH("LEFT")
    rows[i] = fs
  end
  frame.summary = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  frame.summary:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -142)
  frame.summary:SetWidth(330)
  frame.summary:SetJustifyH("LEFT")

  askBtn = button(frame, "Ask party", 14, function() EC.AskParty() end)
  button(frame, "Not an escort", 126, function()
    if shownQuest and shownQuest.id and shownQuest.id > 0 then db.ignored[shownQuest.id] = true; db.known[shownQuest.id] = nil end
    frame:Hide()
    say("ok, I won't flag this quest again.")
  end)
  button(frame, "Close", 238, function() frame:Hide() end)
  -- Closing the window (Close, the X or Esc) keeps it closed for this quest until /ec show.
  -- 0.1.6: Alt+Z hides UIParent and fires OnHide too, but the window is still "shown": that is not a close.
  frame:SetScript("OnHide", function(self)
    if self:IsShown() then return end
    if shownQuest and shownQuest.id then dismissed[shownQuest.id] = true end
  end)

  frame:SetScript("OnUpdate", function(self, elapsed)
    self.t = (self.t or 0) + elapsed
    if self.t > 1 then self.t = 0; EC.Refresh() end
  end)
  frame:Hide()
end

function EC.Show(questID, title)
  buildFrame()
  if questID then dismissed[questID] = nil end
  if not shownQuest or shownQuest.id ~= questID then replies = {} end
  shownQuest = { id = questID, title = title }
  EC.Refresh()
  frame:Show()
end

-- Asking the party (button click only) ---------------------------------------------------
-- 0.1.6: an instance group (group finder, battleground) has no PARTY channel; it uses INSTANCE_CHAT.
function EC.Channel()
  if not (IsInGroup and IsInGroup()) then return nil end
  local home, inst = LE_PARTY_CATEGORY_HOME or 1, LE_PARTY_CATEGORY_INSTANCE or 2
  if IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return "PARTY"
end
local function sendAddon(msg)
  local ch = EC.Channel()
  if ch and C_ChatInfo and C_ChatInfo.SendAddonMessage then pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, ch) end
end

function EC.AskParty()
  if not shownQuest then return end
  local channel = EC.Channel()
  if not channel then say("you are not in a party."); return end
  local missing = EC.Missing(EC.PartyStatus(shownQuest.id))
  local msg
  if #missing == 0 then
    msg = ("[EscortCheck] Starting the escort \"%s\" in a few seconds, stay close!"):format(shownQuest.title)
  else
    msg = ("[EscortCheck] I'm about to start the escort \"%s\". %s, please pick it up first. Say when you're ready!")
      :format(shownQuest.title, table.concat(missing, ", "))
  end
  -- 0.1.6: chat can be locked (encounters); say so instead of raising an error
  local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  local okL, locked = false, false
  if lock then okL, locked = pcall(lock) end
  if okL and locked == true then
    say("chat is locked right now; try Ask party again in a moment.")
  elseif not pcall(SendChatMessage, msg:gsub("|", "||"), channel) then
    say("the game did not send the party note.")
  end
  sendAddon("ASK\t" .. tostring(shownQuest.id) .. "\t" .. (shownQuest.title:gsub("\t", " ")))
end

-- Someone else asked: show a small prompt with Ready / Wait.
local prompt
local lastReply = { key = nil, t = -100 }
local function showPrompt(sender, questID, title)
  if not prompt then
    prompt = CreateFrame("Frame", "EscortCheckPrompt", UIParent, "BasicFrameTemplateWithInset")
    prompt:SetSize(320, 120)
    prompt:SetPoint("CENTER", UIParent, "CENTER", 0, 220)
    prompt:SetFrameStrata("DIALOG")
    tinsert(UISpecialFrames, "EscortCheckPrompt")
    prompt.text = prompt:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    prompt.text:SetPoint("TOPLEFT", prompt, "TOPLEFT", 16, -32)
    prompt.text:SetWidth(290)
    prompt.text:SetJustifyH("LEFT")
    local function reply(word)
      return function()
        sendAddon(word)
        prompt:Hide()
      end
    end
    local r = button(prompt, "Ready", 40, reply("READY"))
    local w = button(prompt, "Wait for me", 170, reply("WAIT"))
    r:SetSize(110, 24); w:SetSize(110, 24)
  end
  local has
  if questID and C_QuestLog and C_QuestLog.IsOnQuest then
    local ok, v = pcall(C_QuestLog.IsOnQuest, questID)
    if ok and not secret(v) then has = v and true or false end
  end
  local line = (has == nil and "|cffffd100Could not check your quest log.|r")
    or (has and "|cff60d060You have it.|r") or "|cffff5050You don't have it yet: grab it from the NPC!|r"
  prompt.text:SetText(("%s wants to start the escort \"%s\".\n%s"):format(sender, title, line))
  prompt:Show()
  -- unknown: no answer rather than a wrong one; 0.1.6: the same answer is not repeated within 3 seconds
  if has ~= nil then
    local ans, t = has and "HAVE" or "NEED", GetTime and GetTime() or 0
    local key = tostring(questID) .. ans
    if not (lastReply.key == key and t - lastReply.t < 3) then
      lastReply.key, lastReply.t = key, t
      sendAddon(ans)
    end
  end
end

-- 0.1.6: only party members, on a group channel; titles are cut and shown as plain text;
-- nothing pops up in combat (it waits until combat ends).
local GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }
local pendingAsk = nil
function EC.IsPartyMember(short)
  for i = 1, 4 do
    local unit = "party" .. i
    if UnitExists(unit) then
      local n = text(UnitName(unit))
      if n and n == short then return true end
    end
  end
  return false
end
function EC.OnAsk(short, questID, title)
  title = title or "?"
  if #title > 80 then  -- cut on a UTF-8 character boundary, then escape
    local cut = 80
    while cut > 1 and title:byte(cut + 1) and title:byte(cut + 1) >= 128 and title:byte(cut + 1) < 192 do cut = cut - 1 end
    title = title:sub(1, cut) .. "..."
  end
  title = title:gsub("|", "||")
  if InCombatLockdown and InCombatLockdown() then pendingAsk = { short, questID, title }; return end
  showPrompt(short, questID, title)
end
function EC.FlushAsk()
  local p = pendingAsk
  pendingAsk = nil
  if p and EC.IsPartyMember(p[1]) then showPrompt(p[1], p[2], p[3]) end
end

-- Big alert when someone starts an escort ----------------------------------------------
local alert
function EC.Alert(text)
  if not alert then
    alert = CreateFrame("Frame", "EscortCheckAlert", UIParent)
    alert:SetSize(700, 60)
    alert:SetPoint("TOP", UIParent, "TOP", 0, -160)
    -- a small x dismisses the alert early; Esc too
    alert.close = CreateFrame("Button", nil, alert, "UIPanelCloseButton")
    alert.close:SetSize(24, 24); alert.close:SetPoint("TOPRIGHT", -2, -2)
    alert.close:SetScript("OnClick", function() alert:Hide() end)
    tinsert(UISpecialFrames, "EscortCheckAlert")
    alert.text = alert:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    alert.text:SetPoint("CENTER")
    alert:SetScript("OnUpdate", function(self, elapsed)
      self.left = (self.left or 0) - elapsed
      if self.left <= 0 then self:Hide() end
    end)
  end
  alert.text:SetText(text)
  alert.left = 6
  alert:Show()
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.RAID_WARNING or 8959, "Master") end
end

function EC.HideAll()
  if frame then frame:Hide() end
  if prompt then prompt:Hide() end
  if alert then alert:Hide() end
end
function EC.AlertFrame() return alert end

-- Events ------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
EC.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("QUEST_DETAIL")
ev:RegisterEvent("QUEST_ACCEPT_CONFIRM")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("PLAYER_REGEN_ENABLED")

ev:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= "EscortCheck" then return end
    EscortCheckDB = EscortCheckDB or {}
    db = EscortCheckDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = (type(v) == "table") and {} or v end end
    if type(EscortCheckCharDB) ~= "table" then EscortCheckCharDB = {} end
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
  elseif not db or not db.enabled or EC.Paused() then
    return
  elseif event == "QUEST_DETAIL" then
    local id = GetQuestID and GetQuestID() or nil
    if secret(id) or type(id) ~= "number" or id <= 0 then id = nil end
    local title = text(GetTitleText and GetTitleText()) or "?"
    if id then lastQuest = { id = id, title = title } end
    local grouped = (IsInGroup and IsInGroup()) and true or false
    local fighting = InCombatLockdown and InCombatLockdown()   -- 0.1.6: nothing opens by itself in combat
    if grouped and db.auto and not fighting and not (id and dismissed[id]) and EC.LooksLikeEscort(id, text(GetQuestText and GetQuestText()), text(GetObjectiveText and GetObjectiveText()), title) then
      EC.Show(id, title)
    end
  elseif event == "QUEST_ACCEPT_CONFIRM" then
    local who, title = ...
    who, title = text(who) or "A party member", text(title) or "an escort quest"
    EC.Alert(("%s started the escort: %s"):format(who, title))
    note(("%s started \"%s\". Accept the popup now to join!"):format(who, title))
  elseif event == "CHAT_MSG_ADDON" then
    local prefix, msg, channel, sender = ...
    if secret(prefix) or prefix ~= PREFIX then return end
    if secret(channel) or (channel ~= nil and not GROUP_CHANNELS[channel]) then return end
    msg, sender = text(msg), text(sender)
    if not msg or not sender then return end
    local short = sender:match("^[^-]+") or sender
    if short == UnitName("player") then return end
    if not EC.IsPartyMember(short) then return end
    local kind, qid, title = strsplit("\t", msg)
    if kind == "ASK" then
      EC.OnAsk(short, tonumber(qid), title)
    elseif kind == "READY" or kind == "WAIT" or kind == "HAVE" or kind == "NEED" then
      -- READY/WAIT are answers and win over the automatic HAVE/NEED.
      if not ((kind == "HAVE" or kind == "NEED") and (replies[short] == "READY" or replies[short] == "WAIT")) then
        replies[short] = kind
      end
      if kind == "WAIT" then note(short .. " asks you to wait.") end
      EC.Refresh()
    end
  elseif event == "GROUP_ROSTER_UPDATE" then
    EC.Refresh()
  elseif event == "PLAYER_REGEN_ENABLED" then
    EC.FlushAsk()
  end
end)

-- Slash commands -------------------------------------------------------------------------------
EC.RegisterSlash()
SlashCmdList.ESCORTCHECK = function(input)
  local cmd, arg = (input or ""):lower():match("^%s*(%S*)%s*(%S*)")
  if cmd == "off" or cmd == "pause" then
    EscortCheckCharDB.paused = true
    EC.HideAll()
    say("paused on this character. " .. EC.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    EscortCheckCharDB.paused = nil
    say("on.")
  elseif cmd == "" and EC.Paused() then
    say("paused – " .. EC.CMD .. " on to resume")
  elseif cmd == "auto" or cmd == "quiet" then
    local key = cmd
    if arg == "on" then db[key] = true elseif arg == "off" then db[key] = false else db[key] = not db[key] end
    say((key == "auto" and "open the window by itself " or "quiet (no chat lines) ") .. (db[key] and "on" or "off"))
  elseif cmd == "toggle" then
    db.enabled = not db.enabled; say("checks " .. (db.enabled and "on" or "off"))
  elseif cmd == "sound" then
    db.sound = not db.sound; say("sound " .. (db.sound and "on" or "off"))
  elseif cmd == "mark" then
    if lastQuest and lastQuest.id and lastQuest.id > 0 then db.known[lastQuest.id] = true; db.ignored[lastQuest.id] = nil; say("\"" .. lastQuest.title .. "\" marked as escort.")
    else say("open a quest first.") end
  elseif cmd == "unmark" then
    if lastQuest and lastQuest.id and lastQuest.id > 0 then db.ignored[lastQuest.id] = true; db.known[lastQuest.id] = nil; say("\"" .. lastQuest.title .. "\" will not be flagged.")
    else say("open a quest first.") end
  elseif cmd == "show" then
    if lastQuest then EC.Show(lastQuest.id, lastQuest.title) else say("no quest seen yet.") end
  elseif cmd == "test" then
    EC.Show(0, "Test Escort")
    EC.Alert("Test: Someone started the escort: Test Escort")
  else
    say("v" .. EC.VERSION .. " commands:")
    say(EC.CMD .. " show: party status for the last quest you opened")
    say(EC.CMD .. " mark | unmark: flag the last quest as escort / never flag it")
    say(EC.CMD .. " toggle | sound | test")
    say(EC.CMD .. " off | on: pause on this character  ·  " .. EC.CMD .. " auto: open the window by itself  ·  " .. EC.CMD .. " quiet: no chat lines")
  end
end
