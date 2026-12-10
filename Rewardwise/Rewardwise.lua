-- Rewardwise: which quest reward is worth the most?
-- When a quest lets you choose a reward, each choice gets its vendor price on the button and the most valuable one a
-- gold mark, and one line sums them up. Handy when none of the rewards is for you. Nothing is chosen for you.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
Rewardwise = {}
local R = Rewardwise
R.VERSION = "0.1.4"
R.RETRIES = 3

local defaults = { line = true, tags = true }
local tags = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffd060Rewardwise|r " .. msg) end
R.print = print_

function R.Money(c)
  c = math.floor(c or 0)
  local g, s, cp = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  if g > 0 then return string.format("%dg %02ds", g, s) elseif s > 0 then return string.format("%ds %02dc", s, cp) end
  return cp .. "c"
end

-- Choices: { index, link, name, count, value }, value nil when the item is not cached yet; best index.
-- No best while any price is unknown: the unknown one may be worth more.
function R.Choices()
  local out, best, missing = {}, nil, false
  for i = 1, (GetNumQuestChoices and GetNumQuestChoices() or 0) do
    local name, _, count = GetQuestItemInfo("choice", i)
    local link = GetQuestItemLink("choice", i)
    local price = link and select(11, GetItemInfo(link))
    if price == nil then missing = true end
    local e = { index = i, link = link, name = name or "?", count = (count and count > 0) and count or 1, value = price and price * ((count and count > 0) and count or 1) }
    out[#out + 1] = e
    if e.value and e.value > 0 and (not best or e.value > out[best].value) then best = i end
  end
  if missing then best = nil end
  return out, best, missing
end

local function button(i)
  local f = QuestInfoRewardsFrame
  if f and f.RewardButtons and f.RewardButtons[i] then return f.RewardButtons[i] end
  return _G["QuestInfoRewardsFrameQuestInfoItem" .. i] or _G["QuestInfoItem" .. i]
end
R.Button = button

local function tag(i, text)
  local b = button(i)
  if not b or not b.CreateFontString then return nil end
  local fs = tags[b]
  if not fs then
    fs = b:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    fs:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -4, 4)
    tags[b] = fs
  end
  fs:SetText(text); fs:Show()
  return fs
end

function R.ClearTags() for _, fs in pairs(tags) do fs:Hide() end end

-- Bumped whenever a reward window opens or closes: a retry for an older window is dropped.
R.window = 0
function R.Show(try, window)
  try = try or 0
  if window and window ~= R.window then return 0 end
  if R.Paused() then return 0 end
  local list, best, missing = R.Choices()
  if #list < 2 then return 0 end
  if missing and try < R.RETRIES and C_Timer and C_Timer.After then
    local w = R.window
    C_Timer.After(0.4, function() R.Show(try + 1, w) end)
    return 0
  end
  if R.db.tags then
    for _, e in ipairs(list) do
      local text = e.value == nil and "?" or (e.value == 0 and "|cff888888no value|r" or R.Money(e.value))
      if e.index == best then text = "|cffffd700$ " .. text .. "|r" end
      tag(e.index, text)
    end
  end
  if R.db.line and not (InCombatLockdown and InCombatLockdown()) then
    local parts = {}
    for _, e in ipairs(list) do
      local v = e.value == nil and "?" or (e.value == 0 and "no value" or R.Money(e.value))
      parts[#parts + 1] = (e.index == best and "|cffffd700" or "") .. (e.link or e.name) .. ((e.count > 1) and (" x" .. e.count) or "") .. " " .. v .. (e.index == best and "|r" or "")
    end
    print_("Vendor value: " .. table.concat(parts, ", ") .. (missing and " (some prices not loaded, no pick)" or ""))
  end
  return #list, best
end

-- Paused on this character (/reward off): no prices on the buttons and no chat line.
function R.Paused() return R.char and R.char.paused and true or false end

R.CMD = "/rewardwise"
local function help()
  local c = R.CMD
  print_(c .. " line on|off  the chat line  ·  " .. c .. " tags on|off  prices on the buttons")
  print_(c .. " off  pause on this character  ·  " .. c .. " on  resume")
end

-- A short slash command is claimed only when nothing else uses it.
function R.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= R.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "REWARDWISE" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function R.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then R.char.paused = true; R.ClearTags(); print_("paused on this character. " .. R.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then R.char.paused = nil; print_("on again for this character.")
  elseif cmd == "" and R.Paused() then print_("paused – " .. R.CMD .. " on to resume")
  elseif cmd == "line" then R.db.line = arg ~= "off"; print_("Chat line " .. (R.db.line and "on" or "off"))
  elseif cmd == "tags" then R.db.tags = arg ~= "off"; if not R.db.tags then R.ClearTags() end; print_("Button prices " .. (R.db.tags and "on" or "off"))
  else help() end
end

function R.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then R.Init()
  elseif e == "QUEST_COMPLETE" then R.window = R.window + 1; R.ClearTags(); R.Show()
  elseif e == "QUEST_FINISHED" then R.window = R.window + 1; R.ClearTags()
  end
end

function R.Init()
  if type(RewardwiseDB) ~= "table" then RewardwiseDB = {} end
  for k in pairs(defaults) do if type(RewardwiseDB[k]) ~= "boolean" then RewardwiseDB[k] = nil end end
  for k, v in pairs(defaults) do if RewardwiseDB[k] == nil then RewardwiseDB[k] = v end end
  R.db = RewardwiseDB
  if type(RewardwiseCharDB) ~= "table" then RewardwiseCharDB = {} end
  R.char = RewardwiseCharDB
  -- /rewardwise always; the short /reward only when no other addon or the game uses it
  SLASH_REWARDWISE1 = "/rewardwise"; R.CMD = "/rewardwise"
  SlashCmdList.REWARDWISE = R.Slash
  if SLASH_REWARDWISE2 == "/reward" or R.SlashFree("/reward") then SLASH_REWARDWISE2 = "/reward"; R.CMD = "/reward" end
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "QUEST_COMPLETE", "QUEST_FINISHED" }) do R.frame:RegisterEvent(e) end
R.frame:SetScript("OnEvent", R.OnEvent)
