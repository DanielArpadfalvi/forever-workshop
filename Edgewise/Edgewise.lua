-- Edgewise: is my weapon skill behind?
-- A new weapon type starts at a low skill, and a low weapon skill means more misses, glancing blows and resists.
-- Edgewise tells you once, out of combat, when the skill of a weapon you have equipped is 15 or more points behind its
-- maximum. /edge lists all your weapon skills, the gap and how many points you gained this session.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetNumSkillLines = GetNumSkillLines or (C_SkillInfo and C_SkillInfo.GetNumSkillLines)
local GetSkillLineInfo = GetSkillLineInfo or (C_SkillInfo and C_SkillInfo.GetSkillLineInfo and function(i)
  local d = C_SkillInfo.GetSkillLineInfo(i)
  if not d then return nil end
  return d.name, d.isHeader, not d.isCollapsed, d.rank, d.tempPoints, d.modifier, d.maxRank, d.isAbandonable,
    d.stepCost, d.rankCost, d.minLevel, d.costType, d.description
end)
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetSpellInfo = GetSpellInfo or function(id) if id and C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end end
Edgewise = {}
local E = Edgewise
E.VERSION = "0.1.5"
E.GAP = 15

-- Weapon item subclass -> spell ID of the matching weapon skill (the spell name equals the skill name in any language).
E.SUBCLASS = { [0] = 196, [1] = 197, [2] = 264, [3] = 266, [4] = 198, [5] = 199, [6] = 200, [7] = 201, [8] = 202,
  [10] = 227, [13] = 15590, [15] = 1180, [16] = 2567, [18] = 5011, [19] = 5009 }
E.SLOTS = { 16, 17, 18 }

local start = {}       -- skill name -> rank at login
local startTime
local warned = {}      -- per character, saved (a /reload does not repeat the warnings)

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd0d0e0Edgewise|r " .. msg) end
E.print = print_

local weaponNames
local function names()
  if weaponNames then return weaponNames end
  weaponNames = {}
  for _, id in pairs(E.SUBCLASS) do local n = GetSpellInfo(id); if n then weaponNames[n] = true end end
  return weaponNames
end

-- The weapon skill spells are named like the skill line, except the one-handed ones in some clients: the spell is
-- "One-Handed Swords" (or "Einhandschwerter") while the skill line is "Swords" ("Schwerter"). A skill line matches a
-- spell by the same name, or as the end of the spell's name; the longest such skill line wins.
local function suffixOf(spellName, skillName)
  local a, b = spellName:lower(), skillName:lower()
  return #a > #b and a:sub(-#b) == b
end
function E.IsWeaponSkill(name)
  local w = names()
  if w[name] then return true end
  for n in pairs(w) do if suffixOf(n, name) then return true end end
  return false
end
function E.SkillFor(spellName, skills)
  if skills[spellName] then return spellName end
  local best
  for name in pairs(skills) do
    if suffixOf(spellName, name) and (not best or #name > #best) then best = name end
  end
  return best or spellName
end

-- Weapon skills the character has: name -> { rank, max }.
-- Also says whether a section of the skill panel is collapsed: its rows are then hidden, not missing.
function E.Skills()
  local out, collapsed = {}, false
  if not (GetNumSkillLines and GetSkillLineInfo) then return out, false end   -- this client has no skill-line list
  for i = 1, GetNumSkillLines() do
    local name, isHeader, isExpanded, rank, _, _, max = GetSkillLineInfo(i)
    if isHeader and not isExpanded then collapsed = true end
    if not isHeader and type(name) == "string" and E.IsWeaponSkill(name) then out[name] = { rank = rank or 0, max = max or 0 } end
  end
  return out, collapsed
end

-- Skill names of the weapons you hold.
function E.Equipped(skills)
  skills = skills or E.Skills()
  local out = {}
  for _, slot in ipairs(E.SLOTS) do
    local link = GetInventoryItemLink("player", slot)
    if link then
      local classID, subID = select(12, GetItemInfo(link))
      local spell = classID == 2 and E.SUBCLASS[subID]
      local n = spell and GetSpellInfo(spell)
      if type(n) == "table" then n = n.name end
      if type(n) == "string" then out[#out + 1] = E.SkillFor(n, skills) end
    end
  end
  return out
end

-- Paused on this character (/edge off): no warnings.
function E.Paused() return type(EdgewiseCharDB) == "table" and EdgewiseCharDB.paused == true end

function E.Check()
  if not E.db or not E.db.warn or E.Paused() or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local skills, n = E.Skills(), 0
  for _, name in ipairs(E.Equipped(skills)) do
    local s = skills[name]
    if s and s.max - s.rank >= E.GAP and not warned[name] then
      warned[name] = true
      n = n + 1
      print_(string.format("Your |cffffffff%s|r skill is %d/%d: expect more misses until it catches up. It rises as you hit with it.", name, s.rank, s.max))
    end
  end
  return n
end

local function help()
  print_("/edge  your weapon skills  ·  /edge warn on|off")
  print_("/edge off | on  pause or resume the skill warnings on this character")
end

function E.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "warn" then E.db.warn = arg ~= "off"; print_("Warnings " .. (E.db.warn and "on" or "off"))
  elseif cmd == "off" or cmd == "pause" then EdgewiseCharDB.paused = true; print_("paused on this character. /edge on to resume.")
  elseif cmd == "on" or cmd == "resume" then EdgewiseCharDB.paused = nil; print_("on.")
  elseif cmd == "" and E.Paused() then print_("paused – /edge on to resume (/edge list shows your skills)")
  elseif cmd == "" or cmd == "list" then
    local skills, collapsed = E.Skills()
    local held = {}
    for _, n in ipairs(E.Equipped(skills)) do held[n] = true end
    local list = {}
    for name, s in pairs(skills) do list[#list + 1] = { name = name, rank = s.rank, max = s.max } end
    if #list == 0 then
      if not GetNumSkillLines then print_("This client gives addons no skill list, so Edgewise has nothing to track.")
      elseif collapsed then print_("A section of your skill panel is collapsed, so Edgewise cannot see your weapon skills. Expand Weapon Skills in the skill panel and try again.")
      else print_("No weapon skills found.") end
      return
    end
    table.sort(list, function(a, b) if (a.max - a.rank) ~= (b.max - b.rank) then return (a.max - a.rank) > (b.max - b.rank) end return a.name < b.name end)
    local mins = startTime and (GetTime() - startTime) / 60 or 0
    print_("Weapon skills, furthest behind first:")
    for _, e in ipairs(list) do
      local gap = e.max - e.rank
      local col = gap >= E.GAP and "|cffff8040" or (gap > 0 and "|cffffff80" or "|cff80ff80")
      local gained = start[e.name] and e.rank - start[e.name] or 0
      local rate = ""
      if gained > 0 then
        rate = mins >= 5 and string.format(", +%d this session (%.0f/hour)", gained, gained / mins * 60) or string.format(", +%d this session", gained)
      end
      print_(string.format("   %s%s%s %d/%d|r%s", held[e.name] and "> " or "", col, e.name, e.rank, e.max, rate))
    end
    if collapsed then print_("   (a section of your skill panel is collapsed: expand it to see every weapon skill)") end
  else help() end
end

function E.OnEvent(_, e, a1)
  if e == "PLAYER_LOGIN" then E.Init()
  elseif not E.db then return
  elseif e == "PLAYER_REGEN_ENABLED" then E.Check()
  elseif e == "PLAYER_EQUIPMENT_CHANGED" then if a1 == 16 or a1 == 17 or a1 == 18 then E.Check() end
  elseif e == "PLAYER_LEVEL_UP" then for k in pairs(warned) do warned[k] = nil end
  end
end

-- Saved data from an older version or a hand-edited file: keep only well-formed entries.
function E.Sanitize(db)
  local out = { warn = true, warned = {} }
  if type(db) ~= "table" then return out end
  if db.warn == false then out.warn = false end
  if type(db.warned) == "table" then
    for key, list in pairs(db.warned) do
      if type(key) == "string" and type(list) == "table" then
        local w = {}
        for name, v in pairs(list) do if type(name) == "string" and v == true then w[name] = true end end
        out.warned[key] = w
      end
    end
  end
  return out
end

-- "/edge" only when no other addon uses it; "/edgewise" always.
function E.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.EDGEWISE then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "EDGEWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function E.Init()
  EdgewiseDB = E.Sanitize(EdgewiseDB)
  E.db = EdgewiseDB
  if type(EdgewiseCharDB) ~= "table" then EdgewiseCharDB = {} end
  local key = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  E.db.warned[key] = E.db.warned[key] or {}
  warned = E.db.warned[key]
  for name, s in pairs(E.Skills()) do start[name] = s.rank end
  startTime = GetTime()
  SlashCmdList.EDGEWISE = E.Slash
  SLASH_EDGEWISE1 = "/edgewise"
  if not E.SlashTaken("/edge") then SLASH_EDGEWISE2 = "/edge" end
end

E.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_LEVEL_UP" }) do E.frame:RegisterEvent(e) end
E.frame:SetScript("OnEvent", E.OnEvent)
