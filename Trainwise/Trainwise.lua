-- Trainwise: what can I train, and what will it cost?
-- Forever reworked spell ranks, so Trainwise does not ship a spell list. It learns your class trainer's list
-- from the game when you visit a trainer, and tells you at every level up what is new and what it costs.
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Trainwise = {}
local W = Trainwise
W.VERSION = "0.2.1"
W.CMD = "/tw"   -- the command shown in help; /trainwise when another addon already owns /tw

local defaults = { notify = true, chars = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff9fd36bTrainwise|r " .. msg) end
W.print = print_

function W.Money(c)
  c = math.floor(c or 0)
  local g, s, k = math.floor(c / 10000), math.floor(c % 10000 / 100), c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "c" end
  return table.concat(out, " ")
end

-- Early after login UnitFullName can leave the realm out; fill it in so one character keeps one entry.
local function realmOf(r)
  if r and r ~= "" and not (issecretvalue and issecretvalue(r)) then return r end
  return (GetNormalizedRealmName and GetNormalizedRealmName()) or (GetRealmName and GetRealmName() or ""):gsub("%s", "")
end
function W.Key()
  local n, r = UnitFullName("player")
  return (n or "?") .. "-" .. (realmOf(r) or "")
end

function W.Me()
  local key = W.Key()
  local c = W.db.chars[key]
  -- an entry saved without the realm ("Name-") by 0.1.1 is taken over
  local short = key:match("^(.-%-)")
  if short and short ~= key and W.db.chars[short] then
    if not c then c = W.db.chars[short]; W.db.chars[key] = c end
    W.db.chars[short] = nil
  end
  if not c then
    c = { spells = {} }
    W.db.chars[key] = c
  end
  local _, class = UnitClass("player")
  c.class = class
  local lvl = UnitLevel("player")
  if type(lvl) == "number" and not hasSecret(lvl) then c.level = lvl end
  c.level = c.level or 1
  c.money = GetMoney and GetMoney() or c.money
  c.seen = time()
  return c
end

-- Is this list from your class trainer? Weapon masters (no ranks) and pet trainers (pet abilities, not in your
-- spellbook) use the same window and must not replace your class spells.
local function knownSpell(name)
  local f = (C_Spell and C_Spell.GetSpellInfo) or GetSpellInfo
  if not f then return nil end
  local ok, info = pcall(f, name)
  return ok and info ~= nil
end
function W.IsClassList(spells)
  local ranked, known = false, false
  for _, sp in pairs(spells) do
    if sp.rank then ranked = true end
    if knownSpell(sp.name) then known = true end
  end
  if not ranked then return false end           -- weapon master: weapon skills have no ranks
  if known then return true end
  -- only hunters meet ranked lists that are not theirs (pet trainers); they always know a spell of their class list
  local _, class = UnitClass("player")
  return class ~= "HUNTER"
end

-- Read the trainer window with every filter on, then put the filters back.
local scanning = false
function W.Scan()
  if scanning then return false end
  if IsTradeskillTrainer and IsTradeskillTrainer() then W.atClassTrainer = false; return false end
  if not GetNumTrainerServices then return false end
  scanning = true
  local saved = {}
  local types = { "available", "unavailable", "used" }
  if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
    for _, t in ipairs(types) do
      local v = GetTrainerServiceTypeFilter(t)
      saved[t] = (v == true or v == 1)
      if not saved[t] then SetTrainerServiceTypeFilter(t, 1); W.ignoreUntil = GetTime() + 1 end
    end
  end
  local spells = {}
  local count = 0
  for i = 1, GetNumTrainerServices() do
    local name, rank, category = GetTrainerServiceInfo(i)
    if name and category ~= "header" then
      local level = GetTrainerServiceLevelReq and GetTrainerServiceLevelReq(i) or 0
      local cost = GetTrainerServiceCost and GetTrainerServiceCost(i) or 0
      local key = name .. "|" .. (rank or "")
      -- an ability requirement marks a talent-tied rank (unlearning the talent removes it): the spellbook watch skips it
      local okReq, req = pcall(GetTrainerServiceNumAbilityReq or function() return 0 end, i)
      req = okReq and type(req) == "number" and not hasSecret(req) and req > 0 or nil
      spells[key] = { name = name, rank = (rank ~= "" and rank) or nil, level = level or 0, cost = cost or 0, learned = category == "used", req = req }
      count = count + 1
    end
  end
  if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
    for _, t in ipairs(types) do
      if not saved[t] then SetTrainerServiceTypeFilter(t, 0) end
    end
  end
  scanning = false
  if count == 0 or not W.IsClassList(spells) then W.atClassTrainer = false; return false end
  W.atClassTrainer = true
  if W.Check then W.Check.FromList(spells) end
  local c = W.Me()
  c.spells = spells
  c.scanned = time()
  if W.Refresh then W.Refresh() end
  return true
end

local function label(s) return s.rank and (s.name .. " (" .. s.rank .. ")") or s.name end
W.Label = label

local function sorted(list)
  table.sort(list, function(a, b)
    if a.level ~= b.level then return a.level < b.level end
    return label(a) < label(b)
  end)
  return list
end

-- Spells you can train now.
function W.Pending(c)
  c = c or W.Me()
  local out, total = {}, 0
  for _, s in pairs(c.spells or {}) do
    if not s.learned and s.level <= (c.level or 1) then out[#out + 1] = s; total = total + s.cost end
  end
  return sorted(out), total
end

-- Spells that unlock at one exact level.
function W.AtLevel(level, c)
  c = c or W.Me()
  local out, total = {}, 0
  for _, s in pairs(c.spells or {}) do
    if not s.learned and s.level == level then out[#out + 1] = s; total = total + s.cost end
  end
  return sorted(out), total
end

-- Upcoming levels with something to train: { {level, spells, total}, ... }
function W.Upcoming(n, c)
  c = c or W.Me()
  local byLevel = {}
  for _, s in pairs(c.spells or {}) do
    if not s.learned and s.level > (c.level or 1) then
      byLevel[s.level] = byLevel[s.level] or { level = s.level, spells = {}, total = 0 }
      table.insert(byLevel[s.level].spells, s)
      byLevel[s.level].total = byLevel[s.level].total + s.cost
    end
  end
  local out = {}
  for _, v in pairs(byLevel) do sorted(v.spells); out[#out + 1] = v end
  table.sort(out, function(a, b) return a.level < b.level end)
  while n and #out > n do table.remove(out) end
  return out
end

-- Gold needed to train everything up to a level, pending included.
function W.CostThrough(level, c)
  c = c or W.Me()
  local total = 0
  for _, s in pairs(c.spells or {}) do
    if not s.learned and s.level <= level then total = total + s.cost end
  end
  return total
end

local function names(list, max)
  local out = {}
  for i, s in ipairs(list) do
    if i > max then out[#out + 1] = "+" .. (#list - max) .. " more"; break end
    out[#out + 1] = label(s)
  end
  return table.concat(out, ", ")
end
W.Names = names

function W.PendingLine()
  local c = W.Me()
  if not c.scanned then return "Visit your class trainer once and Trainwise will remember the list." end
  local list, total = W.Pending(c)
  if #list == 0 then
    local up = W.Upcoming(1, c)[1]
    if up then return string.format("Nothing to train now. Next: level %d, %d spells, %s.", up.level, #up.spells, W.Money(up.total)) end
    return "Nothing to train now."
  end
  local afford = (c.money or 0) >= total and "|cff60ff80" or "|cffff7060"
  return string.format("%d to train: %s. Cost %s%s|r (you have %s).", #list, names(list, 4), afford, W.Money(total), W.Money(c.money or 0))
end

function W.OnLevelUp(newLevel)
  local c = W.Me()
  c.level = newLevel or c.level
  if not W.db.notify or c.paused then return end
  if not c.scanned then
    print_("Level " .. c.level .. ". " .. W.PendingLine())
    return
  end
  local list, total = W.AtLevel(c.level, c)
  if #list > 0 then
    print_(string.format("Level %d: new at your trainer: %s (%s).", c.level, names(list, 5), W.Money(total)))
  end
  local all, allTotal = W.Pending(c)
  if #all > #list then
    print_(string.format("Waiting in total: %d spells, %s.", #all, W.Money(allTotal)))
  elseif #list == 0 then
    print_("Level " .. c.level .. ": nothing new at your trainer.")
  end
end

-- A spell was learned: mark that rank as learned. Other ranks of the same spell stay pending (you may have skipped one).
-- Without the rank text, only the lowest pending rank is marked.
function W.OnLearned(spellID)
  if not W.db then return end
  local name = GetSpellInfo and GetSpellInfo(spellID)
  if type(name) == "table" then name = name.name end
  if C_Spell and C_Spell.GetSpellName and not name then name = C_Spell.GetSpellName(spellID) end
  if type(name) ~= "string" or hasSecret(name) then return end
  local sub = (C_Spell and C_Spell.GetSpellSubtext and C_Spell.GetSpellSubtext(spellID)) or (GetSpellSubtext and GetSpellSubtext(spellID))
  if hasSecret(sub) or sub == "" then sub = nil end
  local c = W.Me()
  local lowest
  for _, s in pairs(c.spells or {}) do
    if s.name == name and not s.learned then
      if sub and s.rank then
        if s.rank == sub then s.learned = true end
      elseif not s.rank then
        s.learned = true
      elseif s.level <= (c.level or 1) and (not lowest or s.level < lowest.level) then
        lowest = s
      end
    end
  end
  if lowest and not sub then lowest.learned = true end
  if W.Refresh then W.Refresh() end
end

function W.AltLines()
  local out, keys = {}, {}
  for k in pairs(W.db.chars) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local c = W.db.chars[k]
    local who = Ambiguate(k, "none")
    if not c.scanned then
      out[#out + 1] = string.format("%s  %d  |cff808080no trainer visit yet|r", who, c.level or 0)
    else
      local list, total = W.Pending(c)
      if #list > 0 then
        out[#out + 1] = string.format("%s  %d  |cffffd060%d to train, %s|r", who, c.level or 0, #list, W.Money(total))
      else
        out[#out + 1] = string.format("%s  %d  |cff60ff80up to date|r", who, c.level or 0)
      end
    end
  end
  return out
end

local function help()
  print_(W.CMD .. "  window  ·  " .. W.CMD .. " list  ·  " .. W.CMD .. " next  ·  " .. W.CMD .. " save 30 (cost through level 30)  ·  " .. W.CMD .. " alts  ·  " .. W.CMD .. " notify on|off")
  print_(W.CMD .. " check on|off  purchase check on this character  ·  " .. W.CMD .. " watch on|off  spellbook watch (off by default)  ·  " .. W.CMD .. " ticket  text for a ticket")
  print_(W.CMD .. " off  pauses Trainwise messages on this character (trainer lists are still read quietly)  ·  " .. W.CMD .. " on  resumes")
end

-- Paused per character: no level-up or login messages; trainer visits are still read silently.
function W.Paused() return W.db ~= nil and W.Me().paused == true end

function W.Slash(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if W.Check and W.db and W.Check.Slash(cmd, arg) then return end
  if cmd == "off" or cmd == "pause" then
    W.Me().paused = true
    local f = W.Frame and W.Frame()
    if f and f:IsShown() then f:Hide() end
    print_("Paused on this character. " .. W.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then W.Me().paused = nil; print_("Resumed.")
  elseif cmd == "" then
    if W.Paused() then print_("paused – " .. W.CMD .. " on to resume") end
    if W.Toggle then W.Toggle() end
  elseif cmd == "list" or cmd == "status" then print_(W.PendingLine())
  elseif cmd == "next" then
    local up = W.Upcoming(5)
    if #up == 0 then print_(W.Me().scanned and "Nothing more on your trainer's list." or W.PendingLine()) end
    for _, u in ipairs(up) do print_(string.format("Level %d: %s (%s)", u.level, names(u.spells, 4), W.Money(u.total))) end
  elseif cmd == "save" then
    local lvl = tonumber(arg)
    if not lvl then print_("Usage: " .. W.CMD .. " save 30"); return end
    print_(string.format("Everything through level %d: %s.", lvl, W.Money(W.CostThrough(lvl))))
  elseif cmd == "alts" then for _, l in ipairs(W.AltLines()) do print_(l) end
  elseif cmd == "notify" then
    W.db.notify = arg ~= "off"; print_("Level-up messages " .. (W.db.notify and "on" or "off"))
  else help() end
end

local announced = false
function W.OnEvent(_, e, ...)
  -- the purchase check reads combat, talent, money and trainer state first; it guards hidden values itself
  if W.Check and W.db then pcall(W.Check.Event, e, ...) end
  -- a level up is never skipped: if the new level is hidden, ask the game for it
  if e == "PLAYER_LEVEL_UP" then
    if not W.db then return end
    local level = ...
    if hasSecret(level) or type(level) ~= "number" then level = UnitLevel("player") end
    if type(level) == "number" and not hasSecret(level) then W.OnLevelUp(level) end
    return
  end
  if hasSecret(...) then return end
  if e == "PLAYER_LOGIN" then W.Init()
  elseif e == "TRAINER_SHOW" then W.Scan()
  elseif e == "TRAINER_UPDATE" then
    -- our own filter flips fire TRAINER_UPDATE (maybe later): don't let a scan trigger the next one
    if GetTime() >= (W.ignoreUntil or 0) then W.Scan() end
  elseif e == "PLAYER_LEVEL_UP" then W.OnLevelUp(...)
  elseif e == "LEARNED_SPELL_IN_TAB" or e == "LEARNED_SPELL_IN_SKILL_LINE" then W.OnLearned(...)
  elseif e == "PLAYER_MONEY" then if W.db then W.Me() end
  elseif e == "PLAYER_ENTERING_WORLD" then
    if not announced and W.db and W.db.notify and not W.Paused() then
      announced = true
      local c = W.Me()
      if c.scanned and #(W.Pending(c)) > 0 then print_(W.PendingLine()) end
    end
  end
end

-- Is a slash command free (not used by the game or another addon)?
function W.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= W.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "TRAINWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or hasSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function W.Init()
  TrainwiseDB = TrainwiseDB or {}
  for k, v in pairs(defaults) do if TrainwiseDB[k] == nil then TrainwiseDB[k] = (type(v) == "table") and {} or v end end
  W.db = TrainwiseDB
  W.Me()
  -- /trainwise always; the short /tw only when nothing else uses it
  SLASH_TRAINWISE1 = "/trainwise"
  if W.SlashFree("/tw") then SLASH_TRAINWISE2 = "/tw"; W.CMD = "/tw" else SLASH_TRAINWISE2 = nil; W.CMD = "/trainwise" end
  SlashCmdList.TRAINWISE = W.Slash
  if W.Check then pcall(W.Check.Init) end
end

W.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "TRAINER_SHOW", "TRAINER_UPDATE", "PLAYER_LEVEL_UP", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "PLAYER_MONEY" }) do
  pcall(W.frame.RegisterEvent, W.frame, e)
end
W.frame:SetScript("OnEvent", W.OnEvent)
