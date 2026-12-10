-- Rankwise: are my action bars still using an old spell rank?
-- When you learn a new rank, buttons that hold the old one stay on it. Out of combat, Rankwise tells you which buttons
-- use a lower rank than you know, and /ranks fix replaces them with the highest rank, only when you type it. Spells you
-- keep at a low rank on purpose can be left alone with /ranks keep <spell>. Per character.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetSpellInfo = GetSpellInfo or function(id) if id and C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end end
local BOOK = C_SpellBook and C_SpellBook.GetNumSpellBookSkillLines and C_SpellBook
local BANK = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
local GetNumSpellTabs = GetNumSpellTabs or (BOOK and function() return (BOOK.GetNumSpellBookSkillLines()) end)
local GetSpellTabInfo = GetSpellTabInfo or (BOOK and function(t)
  local l = BOOK.GetSpellBookSkillLineInfo(t)
  if l then return l.name, l.iconID, l.itemIndexOffset or 0, l.numSpellBookItems or 0 end
end)
local GetSpellBookItemName = GetSpellBookItemName or (BOOK and function(i) return BOOK.GetSpellBookItemName(i, BANK) end)
local GetSpellBookItemInfo = GetSpellBookItemInfo or (BOOK and function(i)
  local info = BOOK.GetSpellBookItemInfo(i, BANK)
  if info then return info.itemType, info.spellID or info.actionID end
end)
local GetSpellSubtext = GetSpellSubtext or (C_Spell and C_Spell.GetSpellSubtext)
Rankwise = {}
local R = Rankwise
R.VERSION = "0.1.7"
R.CMD = "/ranks"   -- the command shown in help; /rankwise when another addon already owns /ranks

-- Is a slash command free (not used by the game or another addon)?
function R.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.RANKWISE then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "RANKWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /rankwise always; the short /ranks only when nothing else uses it
function R.RegisterSlash()
  SLASH_RANKWISE1 = "/rankwise"
  if R.SlashFree("/ranks") then SLASH_RANKWISE2 = "/ranks"; R.CMD = "/ranks" else SLASH_RANKWISE2 = nil; R.CMD = "/rankwise" end
end
R.SLOTS = 180   -- the 12.x client has up to 180 action slots (extra bars)

local defaults = { chars = {}, notify = true }
local pending

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffb0a0ffRankwise|r " .. msg) end
R.print = print_

local function rankOf(sub) return sub and tonumber(sub:match("(%d+)")) end
R.RankOf = rankOf

-- Only learned spells count: the spellbook also lists ranks you can learn later ("future spells").
local function learned(kind, id)
  if kind == "FUTURESPELL" or kind == "PETACTION" or kind == "FLYOUT" then return false end
  local T = Enum and Enum.SpellBookItemType
  if type(kind) == "number" then
    if T then return kind == T.Spell end
    return kind == 1
  end
  if IsSpellKnown and id then
    local ok, known = pcall(IsSpellKnown, id)
    if ok and known == false then return false end
  end
  return true
end
R.Learned = learned

-- Highest known rank per spell name: name -> { rank, id }
function R.Known()
  local out = {}
  for t = 1, (GetNumSpellTabs and GetNumSpellTabs() or 0) do
    local _, _, offset, num = GetSpellTabInfo(t)
    for i = offset + 1, offset + (num or 0) do
      local name, sub = GetSpellBookItemName(i, BOOKTYPE_SPELL or "spell")
      local kind, id = GetSpellBookItemInfo(i, BOOKTYPE_SPELL or "spell")
      local r = rankOf(sub)
      if name and r and id and learned(kind, id) and (not out[name] or r > out[name].rank) then out[name] = { rank = r, id = id } end
    end
  end
  return out
end

-- Buttons with a lower rank: { slot, name, rank, best, id }
function R.Outdated()
  local known, out = R.Known(), {}
  if not GetActionInfo then return out end
  for slot = 1, R.SLOTS do
    local kind, id = GetActionInfo(slot)
    if kind == "spell" and id then
      local name = GetSpellInfo(id)
      local r = rankOf(GetSpellSubtext and GetSpellSubtext(id))
      local k = name and known[name]
      if k and r and r < k.rank and not R.char.keep[name:lower()] then
        out[#out + 1] = { slot = slot, name = name, rank = r, best = k.rank, id = k.id }
      end
    end
  end
  return out
end

local function describe(list)
  local seen, parts = {}, {}
  for _, e in ipairs(list) do
    if not seen[e.name] then seen[e.name] = true; parts[#parts + 1] = string.format("%s (%d -> %d)", e.name, e.rank, e.best) end
  end
  return table.concat(parts, ", ")
end

-- The last note is saved per character, so a /reload or the next login does not repeat it.
function R.Notify()
  pending = nil
  if not R.db or not R.char or not R.db.notify or R.char.paused then return 0 end
  if InCombatLockdown and InCombatLockdown() then pending = true; return 0 end
  local list = R.Outdated()
  local text = describe(list)
  if #list == 0 or text == R.char.lastNote then R.char.lastNote = (#list == 0) and nil or R.char.lastNote; return 0 end
  R.char.lastNote = text
  print_(string.format("|cffffd060%d button%s use an old rank|r: %s. Type " .. R.CMD .. " fix to update.", #list, #list == 1 and "" or "s", text))
  return #list
end

function R.Fix()
  if InCombatLockdown and InCombatLockdown() then print_("Not in combat."); return 0 end
  local list = R.Outdated()
  if CursorHasItem and CursorHasItem() or (GetCursorInfo and GetCursorInfo()) then print_("Your cursor is holding something; put it down first."); return 0 end
  for _, e in ipairs(list) do
    ((C_Spell and C_Spell.PickupSpell) or PickupSpell)(e.id)
    PlaceAction(e.slot)
    ClearCursor()
  end
  R.char.lastNote = nil
  print_(#list > 0 and string.format("Updated %d button%s.", #list, #list == 1 and "" or "s") or "All buttons use your highest ranks.")
  return #list
end

local function help()
  print_(R.CMD .. "  old ranks on your bars  ·  " .. R.CMD .. " fix  ·  " .. R.CMD .. " keep <spell>  ·  " .. R.CMD .. " unkeep <spell>  ·  " .. R.CMD .. " notify on|off")
  print_(R.CMD .. " off  pause Rankwise on this character (no notes)  ·  " .. R.CMD .. " on  resume")
end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then
    R.char.paused = true; pending = nil
    print_("paused on this character. " .. R.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    R.char.paused = nil
    print_("on again for this character.")
  elseif cmd == "" and R.char.paused then print_("paused – " .. R.CMD .. " on to resume")
  elseif cmd == "fix" then R.Fix()
  elseif cmd == "notify" then R.db.notify = rest:lower() ~= "off"; print_("Notes " .. (R.db.notify and "on" or "off"))
  elseif cmd == "keep" and rest ~= "" then R.char.keep[rest:lower()] = true; print_("Leaving " .. rest .. " at its rank.")
  elseif cmd == "unkeep" and rest ~= "" then R.char.keep[rest:lower()] = nil; print_(rest .. " is checked again.")
  elseif cmd == "" then
    local list = R.Outdated()
    if #list == 0 then print_("All buttons use your highest ranks.")
    else
      for _, e in ipairs(list) do print_(string.format("   slot %d: %s rank %d (you know %d)", e.slot, e.name, e.rank, e.best)) end
      print_("Type " .. R.CMD .. " fix to update them.")
    end
    local kept = {}
    for n in pairs(R.char.keep) do kept[#kept + 1] = n end
    if #kept > 0 then table.sort(kept); print_("|cff888888Kept on purpose: " .. table.concat(kept, ", ") .. "|r") end
  else help() end
end

function R.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then R.Init()
  elseif R.char and R.char.paused then return
  elseif e == "LEARNED_SPELL_IN_TAB" or e == "LEARNED_SPELL_IN_SKILL_LINE" or e == "SPELLS_CHANGED" then
    -- SPELLS_CHANGED comes in bursts (forms, mounts, zoning): one scan per burst
    if C_Timer and C_Timer.After then
      if not R.scheduled then
        R.scheduled = true
        C_Timer.After(1, function() R.scheduled = false; R.Notify() end)
      end
    else R.Notify() end
  elseif e == "PLAYER_REGEN_ENABLED" then if pending then R.Notify() end
  end
end

function R.Init()
  -- 0.1.6: saved data is checked on load; a damaged entry is reset instead of breaking every login.
  if type(RankwiseDB) ~= "table" then RankwiseDB = {} end
  for k, v in pairs(defaults) do if type(RankwiseDB[k]) ~= type(v) then RankwiseDB[k] = (type(v) == "table") and {} or v end end
  R.db = RankwiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  if type(R.db.chars[key]) ~= "table" then R.db.chars[key] = { keep = {} } end
  R.char = R.db.chars[key]
  if type(R.char.keep) ~= "table" then R.char.keep = {} end
  for name, v in pairs(R.char.keep) do if type(name) ~= "string" or v ~= true then R.char.keep[name] = nil end end
  if type(R.char.lastNote) ~= "string" then R.char.lastNote = nil end
  if R.char.paused ~= true then R.char.paused = nil end
  R.RegisterSlash()
  SlashCmdList.RANKWISE = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED" }) do pcall(R.frame.RegisterEvent, R.frame, e) end
R.frame:SetScript("OnEvent", R.OnEvent)
