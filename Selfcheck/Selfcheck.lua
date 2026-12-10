-- Selfcheck: did I forget my own buffs?
-- Out of combat, Selfcheck looks for the self-buffs your class can cast and you have learned (Arcane Intellect, an armor,
-- Inner Fire, Mark of the Wild, an aspect, ...). If one is missing it says so in one line, at most every few minutes per
-- buff. A buff from someone else counts too. It never casts anything for you.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetSpellInfo = GetSpellInfo or function(id) if id and C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end end
local UnitBuff = UnitBuff or function(unit, i)
  local a = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
  if not a then return nil end
  local function hide(v) if issecretvalue and issecretvalue(v) then return nil end return v end
  -- a hidden name stays a (blank) string so aura loops go on to the next aura
  return hide(a.name) or "", a.icon, hide(a.applications), a.dispelName, hide(a.duration), hide(a.expirationTime), hide(a.sourceUnit), nil, nil, hide(a.spellId)
end
Selfcheck = {}
local S = Selfcheck
S.VERSION = "0.1.5"
S.REPEAT = 300        -- seconds before the same missing buff is mentioned again
S.QUIET = 20          -- seconds after login or /reload with no reminders (buffs are still loading, chat stays quiet)

-- Each group is satisfied by any of its spells. Spell IDs are rank 1; names come from the game in your language.
S.CLASS = {
  MAGE = { { 1459 }, { 168, 7302, 6117 } },                       -- Arcane Intellect; Frost / Ice / Mage Armor
  PRIEST = { { 1243 }, { 588 } },                                 -- Power Word: Fortitude; Inner Fire
  DRUID = { { 1126 }, { 467 } },                                  -- Mark of the Wild; Thorns
  WARLOCK = { { 687, 706 } },                                     -- Demon Skin / Demon Armor
  SHAMAN = { { 324 } },                                           -- Lightning Shield
  HUNTER = { { 13165, 13163, 13161, 5118, 13159, 20043 }, { 19506 } },   -- an aspect (Hawk, Monkey, Beast, Cheetah, Pack, Wild); Trueshot Aura
  PALADIN = { { 19740, 19742, 20217, 1038, 20911, 19977 } },      -- any blessing
}

-- Raid-wide versions cast by others also count (by the first spell of a group): Arcane Brilliance, Prayer of
-- Fortitude, Gift of the Wild, the Greater Blessings. They are never suggested.
S.ALSO = { [1459] = { 23028 }, [1243] = { 21562 }, [1126] = { 21849 },
  [19740] = { 25782, 25894, 25898, 25899, 25890, 25895 } }

local defaults = { on = true, skip = {} }
local lastSaid = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffa0c0ffSelfcheck|r " .. msg) end
S.print = print_

local function spellName(id) local n = GetSpellInfo(id); return n end
-- 11.2 removed IsPlayerSpell and IsSpellKnown; C_SpellBook.IsSpellKnown replaces them (looked up at call time).
local function known(id)
  if C_SpellBook and C_SpellBook.IsSpellKnown then
    local ok, v = pcall(C_SpellBook.IsSpellKnown, id)
    if ok and v ~= nil and not (issecretvalue and issecretvalue(v)) then return v and true or false end
  end
  if IsPlayerSpell then return IsPlayerSpell(id) end
  return IsSpellKnown and IsSpellKnown(id)
end

-- Groups the player can cast now: { key, names = { ... } }.
function S.Groups()
  local _, class = UnitClass("player")
  local out = {}
  for _, ids in ipairs(S.CLASS[class] or {}) do
    local names, any = {}, false
    for _, id in ipairs(ids) do
      local n = spellName(id)
      if n then names[#names + 1] = n end
      if known(id) then any = true end
    end
    local also = {}
    for _, id in ipairs(S.ALSO[ids[1]] or {}) do local n = spellName(id); if n then also[#also + 1] = n end end
    if any and #names > 0 and not S.db.skip[names[1]] then out[#out + 1] = { key = names[1], names = names, known = ids, also = also } end
  end
  return out
end

-- Your buffs by name. A hidden (secret) name means the list cannot be trusted: S.hidden is set and no check is made.
function S.Buffs()
  local have = {}
  S.hidden = false
  for i = 1, 40 do
    local name = UnitBuff("player", i)
    if not name then break end
    if name == "" or (issecretvalue and issecretvalue(name)) then S.hidden = true else have[name] = true end
  end
  return have
end

-- Learned names in a group (only those you can cast are suggested).
local function learnedNames(g)
  local out = {}
  for i, id in ipairs(g.known) do if known(id) and g.names[i] then out[#out + 1] = g.names[i] end end
  if #out == 0 then out = g.names end
  return out
end

function S.Missing()
  local have, miss = S.Buffs(), {}
  for _, g in ipairs(S.Groups()) do
    local ok = false
    for _, n in ipairs(g.names) do if have[n] then ok = true; break end end
    for _, n in ipairs(g.also or {}) do if have[n] then ok = true; break end end
    if not ok then miss[#miss + 1] = g end
  end
  return miss
end

local function busy()
  return (InCombatLockdown and InCombatLockdown()) or (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player"))
    or (UnitOnTaxi and UnitOnTaxi("player")) or (IsMounted and IsMounted())
end

-- Paused on this character (/selfcheck off). Before 0.1.3 "off" was for all characters (SelfcheckDB.on = false):
-- such a character starts paused (see Init).
function S.Paused() return S.char ~= nil and S.char.paused == true end

function S.Check(now)
  if not S.db or S.Paused() or busy() then return 0 end
  now = now or GetTime()
  if S.quietUntil and now < S.quietUntil then return 0 end
  local say = {}
  local miss = S.Missing()
  if S.hidden then return 0 end
  for _, g in ipairs(miss) do
    if not lastSaid[g.key] or now - lastSaid[g.key] >= S.REPEAT then
      lastSaid[g.key] = now
      local names = learnedNames(g)
      say[#say + 1] = #names > 1 and table.concat(names, " / ") or names[1]
    end
  end
  if #say > 0 then print_("Missing: |cffffffff" .. table.concat(say, ", ") .. "|r") end
  return #say
end

local function help() print_("/selfcheck  check now  ·  /selfcheck on|off  reminders on this character  ·  /selfcheck skip <buff>  ·  /selfcheck unskip <buff>") end

function S.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, arg = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "help" then help()
  elseif cmd == "on" or cmd == "off" or cmd == "pause" or cmd == "resume" then
    S.char.paused = (cmd == "off" or cmd == "pause")
    print_(S.char.paused and "Reminders off on this character. /selfcheck on to resume." or "Reminders on.")
  elseif cmd == "" and S.Paused() then print_("Paused – /selfcheck on to resume.")
  elseif (cmd == "skip" or cmd == "unskip") and arg == "" then
    local l = {}
    for k in pairs(S.db.skip) do l[#l + 1] = k end
    table.sort(l)
    print_(#l > 0 and ("Not reminding about: " .. table.concat(l, ", ") .. ". /selfcheck unskip <buff> to undo.") or "Usage: /selfcheck skip <buff>")
  elseif cmd == "skip" or cmd == "unskip" then
    local _, class = UnitClass("player")
    for _, ids in ipairs(S.CLASS[class] or {}) do
      for _, id in ipairs(ids) do
        local n = spellName(id)
        if n and n:lower():find(arg:lower(), 1, true) then
          local key = spellName(ids[1]) or n
          S.db.skip[key] = (cmd == "skip") or nil
          print_((cmd == "skip") and ("Not reminding about " .. key .. ".") or ("Reminding about " .. key .. " again."))
          return
        end
      end
    end
    print_("No such buff for your class: " .. arg)
  elseif cmd == "" then
    local miss = S.Missing()
    if S.hidden then print_("Your buffs cannot be read right now (in combat?). Try again in a moment."); return end
    if #miss == 0 then print_("All your buffs are up."); return end
    local names = {}
    for _, g in ipairs(miss) do local l = learnedNames(g); names[#names + 1] = #l > 1 and table.concat(l, " / ") or l[1] end
    print_("Missing: |cffffffff" .. table.concat(names, ", ") .. "|r")
  else help() end
end

local throttle = 0
function S.OnEvent(_, e, unit)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif not S.db then return
  elseif e == "PLAYER_REGEN_ENABLED" then S.Check()
  elseif e == "UNIT_AURA" and unit == "player" then
    local now = GetTime()
    if now - throttle >= 2 then throttle = now; S.Check(now) end
  end
end

-- Saved settings are rebuilt from known fields only (a damaged file cannot break the addon).
function S.Sanitize(db, cdb)
  db = type(db) == "table" and db or {}
  cdb = type(cdb) == "table" and cdb or {}
  local out = { on = db.on ~= false, skip = {} }
  local n = 0
  if type(db.skip) == "table" then
    for k, v in pairs(db.skip) do
      if type(k) == "string" and k ~= "" and #k <= 100 and v == true and n < 100 then out.skip[k] = true; n = n + 1 end
    end
  end
  local paused   -- true, false (turned on again after an old account-wide "off"), or nil
  if type(cdb.paused) == "boolean" then paused = cdb.paused end
  return out, { paused = paused }
end

-- Is a slash command already used by the game or another addon?
function S.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "SELFCHECK" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function S.Init()
  SelfcheckDB, SelfcheckCharDB = S.Sanitize(SelfcheckDB, SelfcheckCharDB)
  S.db = SelfcheckDB
  S.char = SelfcheckCharDB
  S.quietUntil = GetTime() + S.QUIET
  if S.char.paused == nil and S.db.on == false then S.char.paused = true end   -- "off" from before 0.1.3
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(30, function() S.Check() end) end
  -- "/selfcheck" always; the short "/scheck" only if nothing else uses it
  SLASH_SELFCHECK1 = "/selfcheck"
  if SLASH_SELFCHECK2 == nil and not S.SlashTaken("/scheck") then SLASH_SELFCHECK2 = "/scheck" end
  SlashCmdList.SELFCHECK = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "UNIT_AURA" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
