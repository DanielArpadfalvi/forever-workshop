-- Cooldowner: which crafting cooldowns are ready, on all my characters?
-- When you open a profession window, Cooldowner notes every recipe that has a cooldown (Mooncloth, transmutes and the
-- like) and when it will be ready. When you log in, it tells you once which ones are ready on any character, and /cds
-- lists them all. Account-wide; only recipes that have shown a cooldown are tracked.
Cooldowner = {}
local C = Cooldowner
C.VERSION = "0.1.7"


local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffb0e0a0Cooldowner|r " .. msg) end
C.print = print_

function C.Key() return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") end

-- Someone else's profession (a chat link, a guild member's list, an NPC crafter) is not this character's: its
-- recipes and cooldowns must not be stored as ours. An unreadable answer counts as "not ours" too.
function C.ForeignWindow()
  local U = C_TradeSkillUI
  local checks = { U and U.IsTradeSkillLinked, U and U.IsTradeSkillGuild, U and U.IsNPCCrafting, IsTradeSkillLinked }
  for i = 1, 4 do
    local f = checks[i]
    if f then
      local ok, v = pcall(f)
      if not ok or (issecretvalue and issecretvalue(v)) then return true end
      if v then return true end
    end
  end
  return false
end

-- Read the open trade skill (or craft) window and store cooldown recipes for this character.
function C.Scan(now)
  if C.ForeignWindow() then return 0 end
  now = now or time()
  local me = C.db.chars[C.Key()] or {}
  C.db.chars[C.Key()] = me
  local n = 0
  if GetNumTradeSkills then
    for i = 1, GetNumTradeSkills() do
      local name, kind = GetTradeSkillInfo(i)
      if name and kind ~= "header" then
        local cd = GetTradeSkillCooldown and GetTradeSkillCooldown(i)
        if cd and cd > 0 then
          me[name] = now + math.floor(cd); n = n + 1
        elseif me[name] then
          me[name] = math.min(me[name], now)   -- known cooldown recipe, ready now
        end
      end
    end
  elseif C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs and C_TradeSkillUI.GetRecipeInfo then
    -- Forever client: recipes by ID, cooldown in seconds from C_TradeSkillUI.
    for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
      local info = C_TradeSkillUI.GetRecipeInfo(id)
      local name = info and info.learned and info.name
      if name then
        local cd = C_TradeSkillUI.GetRecipeCooldown and C_TradeSkillUI.GetRecipeCooldown(id)
        if type(cd) == "number" and cd > 0 then
          me[name] = now + math.floor(cd); n = n + 1
        elseif me[name] then
          me[name] = math.min(me[name], now)
        end
      end
    end
  end
  return n
end

-- Recipes that share one cooldown are shown as one line: all alchemy transmutes run on the same timer.
function C.Family(recipe)
  if recipe:match("^Transmute") then return "Transmute" end
  return recipe
end

-- All tracked cooldowns: { char, recipe, readyAt, ready }, ready ones first.
function C.List(now)
  now = now or time()
  local out, seen = {}, {}
  for char, recipes in pairs(C.db.chars) do
    for recipe, at in pairs(recipes) do
      local fam = C.Family(recipe)
      local k = char .. "\0" .. fam
      local e = seen[k]
      if not e then
        e = { char = char, recipe = fam, at = at }
        seen[k] = e; out[#out + 1] = e
      elseif at > e.at then e.at = at end   -- shared timer: the latest use counts
    end
  end
  for _, e in ipairs(out) do e.ready = e.at <= now end
  table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end if a.char ~= b.char then return a.char < b.char end return a.recipe < b.recipe end)
  return out
end

function C.Left(sec)
  if sec <= 0 then return "ready" end
  local h, m = math.floor(sec / 3600), math.floor(sec / 60) % 60
  if h >= 24 then return string.format("%dd %dh", math.floor(h / 24), h % 24) end
  if h > 0 then return string.format("%dh %dm", h, m) end
  return string.format("%dm", math.max(1, m))
end

local function short(char) return (char:gsub("%-.*$", "")) end
-- for display: the realm is dropped only for characters on this realm
local function display(char)
  local realm = GetRealmName and GetRealmName()
  if realm and char:sub(-#realm - 1) == "-" .. realm then return short(char) end
  return char
end
C.Display = display

-- Paused per character (/cds off): no login note; cooldowns are still noted quietly when you open a profession.
function C.IsPaused() return CooldownerCharDB and CooldownerCharDB.paused == true end

function C.LoginNote(now)
  if not C.db.login or C.IsPaused() then return 0 end
  local ready = {}
  for _, e in ipairs(C.List(now)) do if e.ready then ready[#ready + 1] = string.format("%s (%s)", e.recipe, display(e.char)) end end
  if #ready > 0 then print_("Ready: |cffffffff" .. table.concat(ready, ", ") .. "|r") end
  return #ready
end

-- /cds forget <character|recipe>: a full character name, a character name without realm, an exact recipe name, then a
-- part of a recipe name. Several matches are listed instead of one being deleted at random.
function C.Forget(arg)
  local a = (arg or ""):lower()
  if a == "" then print_("Forget what? " .. C.cmd .. " forget <character|recipe>"); return end
  local chars, recipes = {}, {}
  for char in pairs(C.db.chars) do if char:lower() == a then chars[#chars + 1] = char end end
  if #chars == 0 then for char in pairs(C.db.chars) do if short(char):lower() == a then chars[#chars + 1] = char end end end
  if #chars == 1 then C.db.chars[chars[1]] = nil; print_("Forgot " .. chars[1] .. "."); return end
  if #chars > 1 then table.sort(chars); print_("Which one? " .. table.concat(chars, ", ")); return end
  for char, list in pairs(C.db.chars) do
    for recipe in pairs(list) do if recipe:lower() == a then recipes[#recipes + 1] = { char, recipe } end end
  end
  if #recipes == 0 then
    for char, list in pairs(C.db.chars) do
      for recipe in pairs(list) do if recipe:lower():find(a, 1, true) then recipes[#recipes + 1] = { char, recipe } end end
    end
  end
  if #recipes == 0 then print_("Nothing called \"" .. arg .. "\"."); return end
  local names = {}
  for _, r in ipairs(recipes) do names[r[2]] = true end
  local distinct = 0
  for _ in pairs(names) do distinct = distinct + 1 end
  if distinct > 1 then
    local l = {}
    for n in pairs(names) do l[#l + 1] = n end
    table.sort(l)
    print_("Which one? " .. table.concat(l, ", "))
    return
  end
  -- one recipe name: forget it on every character that has it
  local who = {}
  for _, r in ipairs(recipes) do C.db.chars[r[1]][r[2]] = nil; who[#who + 1] = display(r[1]) end
  table.sort(who)
  print_("Forgot " .. recipes[1][2] .. " on " .. table.concat(who, ", ") .. ".")
end

C.cmd = "/cds"
local function help()
  local c = C.cmd
  print_(c .. "  all crafting cooldowns  ·  " .. c .. " login on|off  ·  " .. c .. " forget <character|recipe>")
  print_(c .. " off|on  pause or resume on this character (no login note; cooldowns are still noted quietly)")
end

function C.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then
    CooldownerCharDB = CooldownerCharDB or {}; CooldownerCharDB.paused = true; print_("paused on this character; " .. C.cmd .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    CooldownerCharDB = CooldownerCharDB or {}; CooldownerCharDB.paused = nil; print_("on: the login note is back.")
  elseif cmd == "" and C.IsPaused() then print_("paused – " .. C.cmd .. " on to resume")
  elseif cmd == "login" then C.db.login = arg:lower() ~= "off"; print_("Login message " .. (C.db.login and "on" or "off"))
  elseif cmd == "forget" then C.Forget(arg)
  elseif cmd == "" then
    local list, now = C.List(), time()
    if #list == 0 then print_("No cooldowns yet. Open a profession window that has a cooldown recipe."); return end
    for _, e in ipairs(list) do
      print_(string.format("   %s%s|r  %s, %s", e.ready and "|cff40ff40" or "|cffffd060", C.Left(e.at - now), e.recipe, display(e.char)))
    end
  else help() end
end

-- The ready list is shown once per real login (not after /reload); in combat it waits until the fight is over.
local loginDone, notePending = false, false
local function showNote()
  if InCombatLockdown and InCombatLockdown() then notePending = true; return end
  notePending = false
  C.LoginNote()
end
C.ShowNote = showNote
function C.OnEvent(_, e, a1, a2)
  if e == "PLAYER_LOGIN" then C.Init()
  -- TRADE_SKILL_UPDATE is the classic event; the 12.x client fires TRADE_SKILL_LIST_UPDATE when the recipe list
  -- is ready (after TRADE_SKILL_SHOW) and after a craft starts a cooldown.
  elseif e == "TRADE_SKILL_SHOW" or e == "TRADE_SKILL_UPDATE" or e == "TRADE_SKILL_LIST_UPDATE" then C.Scan()
  elseif e == "PLAYER_REGEN_ENABLED" then if notePending then showNote() end
  elseif e == "PLAYER_ENTERING_WORLD" then
    if loginDone then return end
    loginDone = true
    if a2 == true or a1 == false then return end   -- a /reload, not a login
    if C_Timer and C_Timer.After then C_Timer.After(5, showNote) else showNote() end
  end
end

-- Saved data is rebuilt from scratch: only character names with recipe -> ready-time (a finite number) survive.
function C.Sanitize(src)
  local out = { login = true, chars = {} }
  if type(src) ~= "table" then return out end
  if src.login == false then out.login = false end
  if type(src.chars) == "table" then
    for char, list in pairs(src.chars) do
      if type(char) == "string" and char ~= "" and type(list) == "table" then
        local clean, any = {}, false
        for recipe, at in pairs(list) do
          if type(recipe) == "string" and recipe ~= "" and type(at) == "number" and at == at and at > -math.huge and at < math.huge then
            clean[recipe] = at; any = true
          end
        end
        if any then out.chars[char] = clean end
      end
    end
  end
  return out
end

-- Is a slash command already used by the game or another addon?
function C.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "COOLDOWNER" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function C.Init()
  CooldownerDB = C.Sanitize(CooldownerDB)
  C.db = CooldownerDB
  if type(CooldownerCharDB) ~= "table" then CooldownerCharDB = nil end
  -- the long form always; the short /cds only if nothing else uses it
  SLASH_COOLDOWNER1 = "/cooldowner"; SLASH_COOLDOWNER2 = nil
  if not C.SlashTaken("/cds") then SLASH_COOLDOWNER2 = "/cds"; C.cmd = "/cds" else C.cmd = "/cooldowner" end
  SlashCmdList.COOLDOWNER = C.Slash
end

C.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "PLAYER_REGEN_ENABLED" }) do pcall(C.frame.RegisterEvent, C.frame, e) end
C.frame:SetScript("OnEvent", C.OnEvent)
