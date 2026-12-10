-- Clown Suit: how ridiculous is your levelling outfit?
-- Scores your equipped gear (0 = runway, 100 = full clown) for armor below your
-- class's best type, clashing "of the ..." suffixes, ancient items, empty slots
-- and broken gear, then tells you what to swap. Out of combat only.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local CS = {}
_G.ClownSuit = CS
CS.VERSION = "0.1.8"
CS.CMD = "/clown"   -- the command shown in help; /clownsuit when another addon already owns /clown

-- Is a slash command free (not used by the game or another addon)?
function CS.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.CLOWNSUIT then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "CLOWNSUIT" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /clownsuit always; the short /clown only when nothing else uses it
function CS.RegisterSlash()
  SLASH_CLOWNSUIT1 = "/clownsuit"
  if CS.SlashFree("/clown") then SLASH_CLOWNSUIT2 = "/clown"; CS.CMD = "/clown" else SLASH_CLOWNSUIT2 = nil; CS.CMD = "/clownsuit" end
end
local DEFAULTS = { autoCheck = true }
local db

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffff7ad9Clown Suit:|r " .. msg) end

CS.SLOTS = {
  { id = 1, name = "Head", armor = true }, { id = 2, name = "Neck" }, { id = 3, name = "Shoulder", armor = true },
  { id = 5, name = "Chest", armor = true }, { id = 6, name = "Waist", armor = true }, { id = 7, name = "Legs", armor = true },
  { id = 8, name = "Feet", armor = true }, { id = 9, name = "Wrist", armor = true }, { id = 10, name = "Hands", armor = true },
  { id = 11, name = "Finger" }, { id = 12, name = "Finger" }, { id = 13, name = "Trinket" }, { id = 14, name = "Trinket" },
  { id = 15, name = "Back" }, { id = 16, name = "Main hand" },
}
local ARMOR_NAMES = { [1] = "cloth", [2] = "leather", [3] = "mail", [4] = "plate" }
-- Head and shoulder items are rare before the mid twenties; an empty slot there is normal.
CS.EMPTY_FROM = { [1] = 25, [3] = 25 }

-- Random-enchant suffixes ("Leggings of the Monkey", "Ring of Stamina"). Named items such
-- as "Belt of Arugal" are not suffixes and do not count.
CS.ANIMALS = { Bear = true, Eagle = true, Owl = true, Monkey = true, Tiger = true, Falcon = true, Gorilla = true,
  Boar = true, Wolf = true, Whale = true }
CS.STATS = { Strength = true, Agility = true, Stamina = true, Intellect = true, Spirit = true, Power = true,
  Healing = true, Defense = true, Marksmanship = true, Blocking = true, Sorcery = true, Regeneration = true,
  Concentration = true, Nimbleness = true, Toughness = true, Restoration = true }
function CS.Suffix(name)
  local animal = name:match(" of the (%a+)$")
  if animal and CS.ANIMALS[animal] then return animal, true end
  local stat = name:match(" of (%a+)$")
  if stat and CS.STATS[stat] then return stat, false end
  local wrath = name:match(" of (%a+ Wrath)$") or name:match(" of (%a+ Resistance)$")
  if wrath then return wrath, false end
end

-- Best armor type per class (and the level it unlocks).
CS.BEST = {
  WARRIOR = { 3, 40, 4 }, PALADIN = { 3, 40, 4 }, HUNTER = { 2, 40, 3 }, SHAMAN = { 2, 40, 3 },
  ROGUE = { 2 }, DRUID = { 2 }, MAGE = { 1 }, PRIEST = { 1 }, WARLOCK = { 1 },
}
function CS.BestArmor(class, level)
  local b = CS.BEST[class]
  if not b then return nil end
  if b[2] and level >= b[2] then return b[3] end
  return b[1]
end

local function itemInfo(link)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name, _, quality, itemLevel, reqLevel, _, _, _, equipLoc, _, _, classID, subclassID = getInfo(link)
  return name, quality, reqLevel, equipLoc, classID, subclassID, itemLevel
end

-- Actual (scaled) item level of an equipped item, if the client can tell.
local function actualItemLevel(link, baseLevel)
  local f = (C_Item and C_Item.GetDetailedItemLevelInfo) or GetDetailedItemLevelInfo
  local ok, ilvl = false, nil
  if f then ok, ilvl = pcall(f, link) end
  if ok and type(ilvl) == "number" and ilvl > 0 then return ilvl end
  return baseLevel
end

-- How "old" an item is, as a character level. Items with no level requirement
-- (common in Forever, and scaling items) are judged by their item level instead,
-- which in this era sits about 5 above the level the item was made for.
-- Returns level, isItemLevel; or nil when it cannot tell.
function CS.ItemAge(link, reqLevel, itemLevel)
  if reqLevel and reqLevel > 1 then return reqLevel, false end
  local ilvl = actualItemLevel(link, itemLevel)
  if ilvl and ilvl > 1 then return math.max(1, ilvl - 5), true end
  return nil
end

-- Returns score (0-100), title, list of issues { text, fix }.
function CS.Evaluate()
  local _, class = UnitClass("player")
  local level = UnitLevel("player")
  local best = CS.BestArmor(class, level)
  local issues, score = {}, 0
  local suffixes, nSuffix, empty, animals = {}, 0, 0, 0
  local missing = 0   -- equipped items the client has not loaded yet: the score is incomplete

  for _, s in ipairs(CS.SLOTS) do
    local link = GetInventoryItemLink("player", s.id)
    if not link then
      if level >= (CS.EMPTY_FROM[s.id] or 10) and s.id ~= 2 and s.id < 11 then
        empty = empty + 1
      end
    else
      local name, _, reqLevel, equipLoc, classID, subclassID, itemLevel = itemInfo(link)
      if not name then missing = missing + 1 end
      if name then
        if s.armor and best and classID == 4 and ARMOR_NAMES[subclassID] and subclassID < best and equipLoc ~= "INVTYPE_CLOAK" then
          score = score + 9
          issues[#issues + 1] = { text = ("%s: %s is %s. You can wear %s."):format(s.name, name, ARMOR_NAMES[subclassID], ARMOR_NAMES[best]),
            fix = "Swap it for " .. ARMOR_NAMES[best] .. " at the next quest reward or the auction house." }
        end
        local suffix, isAnimal = CS.Suffix(name)
        if suffix and not suffixes[suffix] then
          suffixes[suffix] = name; nSuffix = nSuffix + 1
          if isAnimal then animals = animals + 1 end
        end
        local age, byItemLevel = CS.ItemAge(link, reqLevel, itemLevel)
        if age and level - age >= 12 then
          score = score + 6
          local what = byItemLevel and ("is item level %d"):format(age + 5) or ("is from level %d"):format(age)
          issues[#issues + 1] = { text = ("%s: %s %s. A relic!"):format(s.name, name, what),
            fix = "Anything from this decade would be an upgrade." }
        end
        if GetInventoryItemDurability then
          local cur, max = GetInventoryItemDurability(s.id)
          if cur and max and max > 0 and cur / max < 0.2 then
            score = score + 4
            issues[#issues + 1] = { text = ("%s: %s is falling apart (%d%%)."):format(s.name, name, math.floor(cur / max * 100)),
              fix = "Visit a repair vendor before it breaks." }
          end
        end
      end
    end
  end
  if empty > 0 then
    score = score + empty * 8
    issues[#issues + 1] = { text = ("%d armor slot%s completely empty."):format(empty, empty > 1 and "s are" or " is"),
      fix = "Even a grey item beats bare skin." }
  end
  if nSuffix >= 3 then
    score = score + (nSuffix - 2) * 7
    local list = {}
    for sfx in pairs(suffixes) do list[#list + 1] = sfx end
    table.sort(list)
    local what = animals == nSuffix and "different animals" or "different suffixes"
    issues[#issues + 1] = { text = ("You are dressed as %d %s: %s."):format(nSuffix, what, table.concat(list, ", ")),
      fix = "Pick the stats your class needs and stick to one or two suffixes." }
  end
  score = math.min(100, score)
  return score, CS.Title(score), issues, missing
end

function CS.Title(score)
  if score == 0 then return "Runway Ready" end
  if score < 15 then return "Mostly Matching" end
  if score < 35 then return "Questing Chic" end
  if score < 60 then return "Hobo Chic" end
  if score < 85 then return "Circus Apprentice" end
  return "Full Clown"
end

CS.ROASTS = {
  { 85, "The circus called. They want their outfit back." },
  { 60, "Murlocs are pointing at you." },
  { 35, "Fashion is subjective. This is objective." },
  { 15, "A few loose threads, but nobody's laughing. Yet." },
  { 1,  "Almost there. One more swap and you're a model." },
  { 0,  "Not a single clashing stitch. Suspicious." },
}
function CS.Roast(score)
  for _, r in ipairs(CS.ROASTS) do
    if score >= r[1] then return r[2] end
  end
  return CS.ROASTS[#CS.ROASTS][2]
end

-- Window -------------------------------------------------------------------------------------
local frame
function CS.Show()
  if InCombatLockdown and InCombatLockdown() then say("not in combat. Fashion can wait."); return end
  local score, title, issues, missing = CS.Evaluate()
  if not frame then
    frame = CreateFrame("Frame", "ClownSuitFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(420, 360)
    frame:SetPoint("CENTER")
    frame:SetMovable(true); frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
    tinsert(UISpecialFrames, "ClownSuitFrame")
    frame.title = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    frame.title:SetPoint("TOP", 0, -5)
    frame.title:SetText("Clown Suit")
    frame.score = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
    frame.score:SetPoint("TOPLEFT", 18, -34)
    frame.rank = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    frame.rank:SetPoint("LEFT", frame.score, "RIGHT", 14, 0)
    frame.roast = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.roast:SetPoint("TOPLEFT", 18, -74); frame.roast:SetWidth(384); frame.roast:SetJustifyH("LEFT")
    frame.body = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    frame.body:SetPoint("TOPLEFT", 18, -100); frame.body:SetWidth(384); frame.body:SetJustifyH("LEFT"); frame.body:SetSpacing(3)
    local share = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    share:SetSize(150, 24); share:SetPoint("BOTTOM", 0, 14); share:SetText("Share my score")
    share:SetScript("OnClick", function() CS.Share() end)
  end
  frame.score:SetText(("|cffff7ad9%d|r/100"):format(score))
  frame.rank:SetText(title)
  frame.roast:SetText(CS.Roast(score))
  local lines = {}
  for i = 1, math.min(8, #issues) do
    lines[#lines + 1] = "|cffffd100" .. issues[i].text .. "|r\n   " .. issues[i].fix
  end
  -- 0.1.7: an item the client has not loaded yet is unknown, not "nothing to fix"
  if missing and missing > 0 then
    table.insert(lines, 1, ("|cff999999%d item%s still loading, so this score is not complete yet. Open it again in a moment.|r")
      :format(missing, missing > 1 and "s are" or " is"))
  elseif #lines == 0 then lines[1] = "Nothing to fix. Go and be beautiful." end
  frame.body:SetText(table.concat(lines, "\n"))
  frame:Show()
end

-- Your group's channel, or nil when you are alone (then nothing is sent: never /say on its own).
function CS.GroupChannel()
  if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
  return nil
end

local function chatLocked()
  local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not lock then return false end
  local ok, locked = pcall(lock)
  if not ok or (issecretvalue and issecretvalue(locked)) then return false end
  return locked == true
end

function CS.Share()
  local score, title, _, missing = CS.Evaluate()
  if missing and missing > 0 then
    say("some of your gear is still loading, so the score is not complete. Nothing was sent; try again in a moment.")
    return
  end
  local line = ("[Clown Suit] My outfit scores %d/100 on the clown scale: %s."):format(score, title)
  local channel = CS.GroupChannel()
  if not channel then say("you are not in a group, so nothing was sent. Your line: " .. line); return end
  if chatLocked() then say("chat is locked right now (boss encounter), so nothing was sent. Try again after the fight."); return end
  if not pcall(SendChatMessage, line, channel) then say("the game did not send your score.") end
end

-- the last score per character (the saved data is shared by the whole account)
local function charKey()
  local name, realm = UnitName("player"), GetRealmName and GetRealmName()
  if type(name) ~= "string" or (issecretvalue and issecretvalue(name)) then return nil end
  if type(realm) ~= "string" or (issecretvalue and issecretvalue(realm)) then realm = "?" end
  return name .. "-" .. realm
end

-- Gentle nudge when an equipment change makes things much worse.
local pending = false
local function recheck()
  pending = false
  if not db.autoCheck or CS.IsPaused() or (InCombatLockdown and InCombatLockdown()) then return end
  local score, title, _, missing = CS.Evaluate()
  if missing and missing > 0 then return end   -- not every item is loaded yet: no nudge, keep the old baseline
  local key = charKey()
  if not key then return end
  db.lastScores = type(db.lastScores) == "table" and db.lastScores or {}
  local last = db.lastScores[key]
  if last and score >= last + 15 then
    say(("that last swap took you to %d/100 (%s). Type " .. CS.CMD .. " to see why."):format(score, title))
  end
  db.lastScores[key] = score
end

-- Paused per character (/clown off): no nudges after swaps; /clown still opens the window when you ask.
function CS.IsPaused() return ClownSuitCharDB and ClownSuitCharDB.paused == true end
function CS.SetPaused(p)
  ClownSuitCharDB = ClownSuitCharDB or {}
  ClownSuitCharDB.paused = p and true or nil
  if p and frame then frame:Hide() end
  say(p and "paused on this character; " .. CS.CMD .. " on to resume." or "on: swap nudges are back.")
end

local ev = CreateFrame("Frame")
CS.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "ClownSuit" then return end
    ClownSuitDB = ClownSuitDB or {}
    db = ClownSuitDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    db.lastScore = nil   -- 0.1.4 kept one score for the whole account
    -- 0.1.7: keep only valid "Name-Realm" = score pairs (a bad value broke every later recheck)
    local clean = {}
    if type(db.lastScores) == "table" then
      for k, v in pairs(db.lastScores) do
        if type(k) == "string" and type(v) == "number" and v == v and v >= 0 and v <= 100 then clean[k] = v end
      end
    end
    db.lastScores = clean
  elseif event == "PLAYER_EQUIPMENT_CHANGED" and db and not pending then
    pending = true
    C_Timer.After(1, recheck)
  end
end)

CS.RegisterSlash()
SlashCmdList.CLOWNSUIT = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if cmd == "share" then CS.Share()
  elseif cmd == "auto" then
    local arg = (input or ""):lower():match("^%s*%S+%s+(%S+)")
    if arg == "on" then db.autoCheck = true elseif arg == "off" then db.autoCheck = false else db.autoCheck = not db.autoCheck end
    say("automatic check " .. (db.autoCheck and "on" or "off"))
  elseif cmd == "off" or cmd == "pause" then CS.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then CS.SetPaused(false)
  elseif cmd == "help" then
    say("v" .. CS.VERSION .. ": " .. CS.CMD .. " (your score) | share | auto on|off (nudge after a bad swap)")
    say(CS.CMD .. " off|on pauses or resumes Clown Suit on this character")
  else
    if CS.IsPaused() and cmd == "" then say("paused – " .. CS.CMD .. " on to resume") end
    CS.Show()
  end
end
