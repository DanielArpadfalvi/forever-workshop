-- Talk Keys: talk to NPCs with the keyboard, safely.
-- Space accepts, continues and completes; 1-9 pick a line or quest. A small numbered
-- card next to the dialog shows what each key does, and a quest reward is never taken
-- on one press: the first press picks it, Space (or the same number) confirms.
-- Out of combat only, and never while you are typing.

local TK = {}
_G.TalkKeys = TK
TK.VERSION = "0.1.4"
local DEFAULTS = { enabled = true, card = true }
local db
local cdb             -- per character: { paused = true }
local dismissed       -- the player closed the card for the current conversation
local mode            -- "gossip" | "greeting" | "detail" | "progress" | "reward"
local entries = {}    -- { label, fn }
local pickedReward
local modeAt = -10    -- when the current dialog opened
local GUARD = 0.3     -- keys pressed this soon after a new dialog are ignored (a held Space must not run through a chain)

local function say(msg)
  if SLASH_TALKKEYS2 ~= "/tk" then msg = msg:gsub("/tk ", "/talkkeys ") end  -- /tk belongs to another addon
  DEFAULT_CHAT_FRAME:AddMessage("|cffd0a0ffTalk Keys:|r " .. msg)
end

local function typing()
  local eb = (ChatEdit_GetActiveWindow and ChatEdit_GetActiveWindow()) or (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus())
  return eb ~= nil
end

-- Build the numbered list for the current dialog -----------------------------------------------
function TK.Build()
  for k in pairs(entries) do entries[k] = nil end
  pickedReward = nil
  if mode == "gossip" and C_GossipInfo then
    for _, q in ipairs(C_GossipInfo.GetAvailableQuests and C_GossipInfo.GetAvailableQuests() or {}) do
      entries[#entries + 1] = { label = "|cffffd100New:|r " .. (q.title or "?"), fn = function() C_GossipInfo.SelectAvailableQuest(q.questID) end }
    end
    for _, q in ipairs(C_GossipInfo.GetActiveQuests and C_GossipInfo.GetActiveQuests() or {}) do
      local tag = q.isComplete and "|cff66ff66Done:|r " or "|cff999999Active:|r "
      entries[#entries + 1] = { label = tag .. (q.title or "?"), fn = function() C_GossipInfo.SelectActiveQuest(q.questID) end }
    end
    local opts = C_GossipInfo.GetOptions and C_GossipInfo.GetOptions() or {}
    table.sort(opts, function(a, b) return (a.orderIndex or 0) < (b.orderIndex or 0) end)
    for _, o in ipairs(opts) do
      entries[#entries + 1] = { label = o.name or "?", fn = function() C_GossipInfo.SelectOption(o.gossipOptionID) end }
    end
  elseif mode == "greeting" then
    for i = 1, (GetNumAvailableQuests and GetNumAvailableQuests() or 0) do
      entries[#entries + 1] = { label = "|cffffd100New:|r " .. (GetAvailableTitle(i) or "?"), fn = function() SelectAvailableQuest(i) end }
    end
    for i = 1, (GetNumActiveQuests and GetNumActiveQuests() or 0) do
      local title, done = GetActiveTitle(i)
      entries[#entries + 1] = { label = (done and "|cff66ff66Done:|r " or "|cff999999Active:|r ") .. (title or "?"), fn = function() SelectActiveQuest(i) end }
    end
  elseif mode == "reward" then
    for i = 1, (GetNumQuestChoices and GetNumQuestChoices() or 0) do
      local name = GetQuestItemInfo("choice", i)
      entries[#entries + 1] = { label = name or ("Reward " .. i), reward = i }
    end
  end
  TK.Refresh()
end

-- A quest window you opened yourself: from an NPC you are talking to, or straight after a gossip/greeting.
function TK.FromNPC(before)
  if before == "gossip" or before == "greeting" then return true end
  if not (UnitExists and UnitExists("npc")) then return false end
  local isPlayer = UnitIsPlayer and UnitIsPlayer("npc")
  if issecretvalue and issecretvalue(isPlayer) then return false end
  return not isPlayer
end

-- What Space does right now.
function TK.SpaceAction()
  -- a quest a party member shared (or an escort they started) pops up while you run: Space stays a jump
  if mode == "detail" then
    if not TK.detailOwn then return nil end
    return "Accept", AcceptQuest
  end
  if mode == "progress" then
    if IsQuestCompletable and not IsQuestCompletable() then return nil end
    return "Continue", CompleteQuest
  end
  if mode == "reward" then
    local n = GetNumQuestChoices and GetNumQuestChoices() or 0
    if n <= 1 then return "Complete quest", function() GetQuestReward(n) end end
    if pickedReward then return "Take " .. (entries[pickedReward].label or "reward"), function() GetQuestReward(pickedReward) end end
    return nil
  end
  if (mode == "gossip" or mode == "greeting") and #entries == 1 then return entries[1].label, entries[1].fn end
  return nil
end

-- Returns true when the key was used (so it does not reach the game).
function TK.Paused() return cdb ~= nil and cdb.paused == true end

function TK.Press(key)
  if not db or not db.enabled or not mode or TK.Paused() or dismissed then return false end
  if (InCombatLockdown and InCombatLockdown()) or typing() then return false end
  -- Too soon after a new dialog: a key we would use is swallowed without acting, so a quick second
  -- press neither runs through a chain nor falls through to an action button.
  if GetTime and GetTime() - modeAt < GUARD then
    if key == "SPACE" then return TK.SpaceAction() ~= nil end
    local g = tonumber(key)
    return g ~= nil and g >= 1 and g <= 9 and entries[g] ~= nil
  end
  if key == "SPACE" then
    local _, fn = TK.SpaceAction()
    if fn then fn(); return true end
    return false
  end
  local n = tonumber(key)
  if not n or n < 1 or n > 9 or not entries[n] then return false end
  if mode == "reward" then
    if pickedReward == n then GetQuestReward(n); return true end
    pickedReward = n
    TK.Refresh()
    return true
  end
  entries[n].fn()
  return true
end

-- Card --------------------------------------------------------------------------------------------
local card
local hiding          -- our own Hide calls, so OnHide can tell them from Esc
local function hideCard() hiding = true; card:Hide(); hiding = false end
function TK.Refresh()
  -- The card takes keyboard input; it is created (and its key propagation set) only out of combat.
  if not card and InCombatLockdown and InCombatLockdown() then return end
  if not card then
    card = CreateFrame("Frame", "TalkKeysCard", UIParent, "BackdropTemplate")
    card:SetSize(230, 40)
    card:SetFrameStrata("DIALOG")
    if card.SetBackdrop then card:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } }); card:SetBackdropColor(0, 0, 0, 0.75) end
    card.text = card:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    card.text:SetPoint("TOPLEFT", 8, -8); card.text:SetWidth(200); card.text:SetJustifyH("LEFT"); card.text:SetSpacing(3)
    -- close for this conversation: the x button or Esc
    card.close = CreateFrame("Button", nil, card)
    card.close:SetSize(16, 16); card.close:SetPoint("TOPRIGHT", -3, -3)
    card.close:SetNormalFontObject("GameFontNormalSmall"); card.close:SetHighlightFontObject("GameFontHighlightSmall")
    card.close:SetText("x")
    card.close:SetScript("OnClick", function() card:Hide() end)
    card:SetScript("OnHide", function(self) if not hiding and not self:IsShown() then dismissed = true end end)
    if UISpecialFrames then table.insert(UISpecialFrames, "TalkKeysCard") end
    card:EnableKeyboard(true)
    if card.SetPropagateKeyboardInput then pcall(card.SetPropagateKeyboardInput, card, true) end  -- keys reach the game unless we use them
    card:SetScript("OnKeyDown", function(self, key)
      local used = TK.Press(key)
      if self.SetPropagateKeyboardInput and not (InCombatLockdown and InCombatLockdown()) then
        pcall(self.SetPropagateKeyboardInput, self, not used)
      end
    end)
  end
  if not mode or not db.enabled or TK.Paused() or dismissed or (InCombatLockdown and InCombatLockdown()) then hideCard(); return end
  local lines = {}
  for i = 1, math.min(9, #entries) do
    local e = entries[i]
    local mark = (mode == "reward" and pickedReward == i) and "|cff66ff66> |r" or ""
    lines[#lines + 1] = ("%s|cffd0a0ff%d|r  %s"):format(mark, i, e.label)
  end
  local label = TK.SpaceAction()
  if label then lines[#lines + 1] = "|cffd0a0ffSpace|r  " .. label
  elseif mode == "reward" then lines[#lines + 1] = "|cff999999Pick a reward, then Space to take it|r" end
  if #lines == 0 then hideCard(); return end
  if db.card then
    card.text:SetText(table.concat(lines, "\n"))
    card:SetHeight(16 + #lines * 15)
    local anchor = (mode == "gossip" and GossipFrame) or QuestFrame
    card:ClearAllPoints()
    if anchor and anchor.IsShown and anchor:IsShown() then card:SetPoint("TOPLEFT", anchor, "TOPRIGHT", 4, -30)
    else card:SetPoint("LEFT", UIParent, "LEFT", 380, 80) end
    card:SetAlpha(1)
    card.close:Show()
  else
    card:SetAlpha(0) -- keys still work, the card is just invisible
    card.close:Hide() -- an invisible x must not catch clicks
  end
  card:Show()
end

local ev = CreateFrame("Frame")
TK.events = ev
for _, e in ipairs({ "ADDON_LOADED", "GOSSIP_SHOW", "GOSSIP_CLOSED", "QUEST_GREETING", "QUEST_DETAIL",
  "QUEST_PROGRESS", "QUEST_COMPLETE", "QUEST_FINISHED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "TalkKeys" then return end
    -- fresh, typed tables: a damaged or hand-edited file cannot break the keys
    local src = type(TalkKeysDB) == "table" and TalkKeysDB or {}
    db = {}
    for k, v in pairs(DEFAULTS) do if type(src[k]) == "boolean" then db[k] = src[k] else db[k] = v end end
    TalkKeysDB = db
    cdb = { paused = (type(TalkKeysCharDB) == "table" and TalkKeysCharDB.paused == true) or nil }
    TalkKeysCharDB = cdb
    return
  end
  if not db then return end
  local before = mode
  if event == "GOSSIP_SHOW" then mode = "gossip"
  elseif event == "QUEST_GREETING" then mode = "greeting"
  elseif event == "QUEST_DETAIL" then
    mode = "detail"
    TK.detailOwn = TK.FromNPC(before)
  elseif event == "QUEST_PROGRESS" then mode = "progress"
  elseif event == "QUEST_COMPLETE" then mode = "reward"
  -- Picking a quest in a gossip window opens the quest window first and closes the gossip after,
  -- so each "closed" event only ends its own kind of dialog.
  elseif event == "GOSSIP_CLOSED" then if mode == "gossip" then mode = nil end
  elseif event == "QUEST_FINISHED" then if mode ~= "gossip" then mode = nil end
  end
  if not mode then dismissed = nil end   -- the conversation is over: the next one shows the card again
  if mode and (mode ~= before or event ~= "GOSSIP_CLOSED") and event ~= "PLAYER_REGEN_DISABLED" and event ~= "PLAYER_REGEN_ENABLED"
    and event ~= "GOSSIP_CLOSED" and event ~= "QUEST_FINISHED" then
    modeAt = GetTime and GetTime() or 0
  end
  if event == "PLAYER_REGEN_DISABLED" or event == "PLAYER_REGEN_ENABLED" then TK.Refresh() else TK.Build() end
end)

-- "/tk" only if no other addon uses it; "/talkkeys" always.
function TK.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "TALKKEYS" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end
SLASH_TALKKEYS1 = "/talkkeys"
if SLASH_TALKKEYS2 == nil and not TK.SlashTaken("/tk") then SLASH_TALKKEYS2 = "/tk" end
SlashCmdList.TALKKEYS = function(input)
  if not db then return end
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if cmd == "off" or cmd == "pause" then cdb.paused = true; say("paused on this character. /tk on to resume."); TK.Refresh()
  elseif cmd == "on" or cmd == "resume" then cdb.paused = nil; dismissed = nil; say("resumed."); TK.Refresh()
  elseif cmd == "" and TK.Paused() then say("paused – /tk on to resume")
  elseif cmd == "toggle" then db.enabled = not db.enabled; say(db.enabled and "on" or "off"); TK.Refresh()
  elseif cmd == "card" then db.card = not db.card; say("number card " .. (db.card and "shown" or "hidden (keys still work)")); TK.Refresh()
  else say("v" .. TK.VERSION .. ": Space accepts, continues and completes, 1-9 pick. Rewards need two presses. /tk toggle | card")
    say("/tk off pauses Talk Keys on this character, /tk on resumes. Close the number card with x or Esc for one conversation.") end
end
