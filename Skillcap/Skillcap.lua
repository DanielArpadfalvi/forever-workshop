-- Skillcap: is my profession about to hit its cap?
-- Professions stop at 75, 150 and 225 until you learn the next rank, and crafting or gathering at the cap gives no
-- points. Out of combat, one line tells you when a profession is 5 points from its cap and again when it reaches it,
-- with the rank to learn next and the level it needs. /skillcap lists all your professions.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetNumSkillLines = GetNumSkillLines or (C_SkillInfo and C_SkillInfo.GetNumSkillLines)
local GetSkillLineInfo = GetSkillLineInfo or (C_SkillInfo and C_SkillInfo.GetSkillLineInfo and function(i)
  local d = C_SkillInfo.GetSkillLineInfo(i)
  if not d then return nil end
  return d.name, d.isHeader, not d.isCollapsed, d.rank, d.tempPoints, d.modifier, d.maxRank, d.isAbandonable,
    d.stepCost, d.rankCost, d.minLevel, d.costType, d.description
end)
Skillcap = {}
local S = Skillcap
S.VERSION = "0.1.2"
S.NEAR = 5

S.PROFESSIONS = { Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Herbalism = true,
  Leatherworking = true, Mining = true, Skinning = true, Tailoring = true, Cooking = "secondary", ["First Aid"] = "secondary",
  Fishing = "secondary" }
-- cap -> next rank, required level
S.NEXT = { [75] = { "Journeyman", 10 }, [150] = { "Expert", 20 }, [225] = { "Artisan", 35 } }
S.HOW = {
  Cooking = { [150] = "the Expert Cookbook (bought from a vendor)", [225] = "the Artisan cooking quest (Clamlette Surprise)" },
  ["First Aid"] = { [150] = "the Expert First Aid book (bought from a vendor)", [225] = "the Triage quest (Theramore or Hammerfall)" },
  Fishing = { [150] = "the Expert Fishing book (Old Man Heming, Booty Bay)", [225] = "the Artisan fishing quest (Nat Pagle, Dustwallow Marsh)" },
}

local defaults = { warn = true }
local warned = {}
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0c080Skillcap|r " .. msg) end
S.print = print_

function S.Skills()
  local out = {}
  if not GetNumSkillLines and GetProfessions and GetProfessionInfo then
    -- Forever client: professions come from GetProfessions (some slots may be empty).
    local slots = { GetProfessions() }
    for k = 1, 6 do
      local idx = slots[k]
      if idx then
        local name, _, rank, maxRank = GetProfessionInfo(idx)
        if name and S.PROFESSIONS[name] then out[#out + 1] = { name = name, rank = rank or 0, max = maxRank or 0 } end
      end
    end
    return out
  end
  for i = 1, (GetNumSkillLines and GetNumSkillLines() or 0) do
    local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
    if name and not isHeader and S.PROFESSIONS[name] then out[#out + 1] = { name = name, rank = rank or 0, max = maxRank or 0 } end
  end
  return out
end

function S.Advice(p)
  local nxt = S.NEXT[p.max]
  if not nxt then return nil end
  local how = S.HOW[p.name] and S.HOW[p.name][p.max]
  local lvl = UnitLevel("player") or 0
  local need = lvl < nxt[2] and string.format(" |cffff8040(needs level %d)|r", nxt[2]) or ""
  if how then return string.format("learn %s from %s%s", nxt[1], how, need) end
  return string.format("learn %s %s at a trainer%s", nxt[1], p.name, need)
end

function S.Check()
  for _, p in ipairs(S.Skills()) do
    local nxt = S.NEXT[p.max]
    if nxt then
      local k = p.name .. p.max
      if p.rank >= p.max and warned[k] ~= "cap" then
        warned[k] = "cap"
        queue[#queue + 1] = string.format("|cffffd060%s %d/%d|r: at the cap, no more points until you %s.", p.name, p.rank, p.max, S.Advice(p))
      elseif p.rank >= p.max - S.NEAR and p.rank < p.max and not warned[k] then
        warned[k] = "near"
        queue[#queue + 1] = string.format("%s %d/%d: %d point%s to the cap; then %s.", p.name, p.rank, p.max, p.max - p.rank, p.max - p.rank == 1 and "" or "s", S.Advice(p))
      end
    end
  end
  return S.Flush()
end

function S.Flush()
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local n = #queue
  if S.db.warn then for _, m in ipairs(queue) do print_(m) end end
  queue = {}
  return n
end

local function help() print_("/skillcap  your professions and their caps  ·  /skillcap warn on|off") end

function S.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "warn" then S.db.warn = arg ~= "off"; print_("Warnings " .. (S.db.warn and "on" or "off"))
  elseif cmd == "" then
    local list = S.Skills()
    if #list == 0 then print_("No professions learned."); return end
    for _, p in ipairs(list) do
      local adv = S.Advice(p)
      local state = not adv and "max rank" or (p.rank >= p.max and "|cffffd060capped|r" or string.format("%d to the cap", p.max - p.rank))
      print_(string.format("   %s %d/%d: %s%s", p.name, p.rank, p.max, state, adv and ("; next: " .. adv) or ""))
    end
  else help() end
end

function S.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "SKILL_LINES_CHANGED" or e == "PLAYER_REGEN_ENABLED" then S.Check()
  end
end

function S.Init()
  SkillcapDB = SkillcapDB or {}
  for k, v in pairs(defaults) do if SkillcapDB[k] == nil then SkillcapDB[k] = v end end
  S.db = SkillcapDB
  -- Known state at login is not news: only changes during play are announced.
  for _, p in ipairs(S.Skills()) do
    if p.rank >= p.max then warned[p.name .. p.max] = "cap" elseif p.rank >= p.max - S.NEAR then warned[p.name .. p.max] = "near" end
  end
  SLASH_SKILLCAP1 = "/skillcap"
  SlashCmdList.SKILLCAP = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "PLAYER_REGEN_ENABLED" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
