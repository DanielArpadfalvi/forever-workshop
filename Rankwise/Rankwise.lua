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
R.VERSION = "0.1.2"
R.SLOTS = 120

local defaults = { chars = {}, notify = true }
local pending, lastNote

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffb0a0ffRankwise|r " .. msg) end
R.print = print_

local function rankOf(sub) return sub and tonumber(sub:match("(%d+)")) end
R.RankOf = rankOf

-- Highest known rank per spell name: name -> { rank, id }
function R.Known()
  local out = {}
  for t = 1, (GetNumSpellTabs and GetNumSpellTabs() or 0) do
    local _, _, offset, num = GetSpellTabInfo(t)
    for i = offset + 1, offset + (num or 0) do
      local name, sub = GetSpellBookItemName(i, BOOKTYPE_SPELL or "spell")
      local _, id = GetSpellBookItemInfo(i, BOOKTYPE_SPELL or "spell")
      local r = rankOf(sub)
      if name and r and id and (not out[name] or r > out[name].rank) then out[name] = { rank = r, id = id } end
    end
  end
  return out
end

-- Buttons with a lower rank: { slot, name, rank, best, id }
function R.Outdated()
  local known, out = R.Known(), {}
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

function R.Notify()
  pending = nil
  if not R.db.notify then return 0 end
  if InCombatLockdown and InCombatLockdown() then pending = true; return 0 end
  local list = R.Outdated()
  local text = describe(list)
  if #list == 0 or text == lastNote then lastNote = (#list == 0) and nil or lastNote; return 0 end
  lastNote = text
  print_(string.format("|cffffd060%d button%s use an old rank|r: %s. Type /ranks fix to update.", #list, #list == 1 and "" or "s", text))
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
  lastNote = nil
  print_(#list > 0 and string.format("Updated %d button%s.", #list, #list == 1 and "" or "s") or "All buttons use your highest ranks.")
  return #list
end

local function help() print_("/ranks  old ranks on your bars  ·  /ranks fix  ·  /ranks keep <spell>  ·  /ranks unkeep <spell>  ·  /ranks notify on|off") end

function R.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "help" then help()
  elseif cmd == "fix" then R.Fix()
  elseif cmd == "notify" then R.db.notify = rest:lower() ~= "off"; print_("Notes " .. (R.db.notify and "on" or "off"))
  elseif cmd == "keep" and rest ~= "" then R.char.keep[rest:lower()] = true; print_("Leaving " .. rest .. " at its rank.")
  elseif cmd == "unkeep" and rest ~= "" then R.char.keep[rest:lower()] = nil; print_(rest .. " is checked again.")
  elseif cmd == "" then
    local list = R.Outdated()
    if #list == 0 then print_("All buttons use your highest ranks.")
    else
      for _, e in ipairs(list) do print_(string.format("   slot %d: %s rank %d (you know %d)", e.slot, e.name, e.rank, e.best)) end
      print_("Type /ranks fix to update them.")
    end
    local kept = {}
    for n in pairs(R.char.keep) do kept[#kept + 1] = n end
    if #kept > 0 then table.sort(kept); print_("|cff888888Kept on purpose: " .. table.concat(kept, ", ") .. "|r") end
  else help() end
end

function R.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then R.Init()
  elseif e == "LEARNED_SPELL_IN_TAB" or e == "LEARNED_SPELL_IN_SKILL_LINE" or e == "SPELLS_CHANGED" then
    if C_Timer and C_Timer.After then C_Timer.After(1, R.Notify) else R.Notify() end
  elseif e == "PLAYER_REGEN_ENABLED" then if pending then R.Notify() end
  end
end

function R.Init()
  RankwiseDB = RankwiseDB or {}
  for k, v in pairs(defaults) do if RankwiseDB[k] == nil then RankwiseDB[k] = (type(v) == "table") and {} or v end end
  R.db = RankwiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  R.db.chars[key] = R.db.chars[key] or { keep = {} }
  R.char = R.db.chars[key]
  SLASH_RANKWISE1 = "/ranks"; SLASH_RANKWISE2 = "/rankwise"
  SlashCmdList.RANKWISE = R.Slash
end

R.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "LEARNED_SPELL_IN_TAB", "LEARNED_SPELL_IN_SKILL_LINE", "SPELLS_CHANGED", "PLAYER_REGEN_ENABLED" }) do pcall(R.frame.RegisterEvent, R.frame, e) end
R.frame:SetScript("OnEvent", R.OnEvent)
