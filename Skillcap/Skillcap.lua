-- Skillcap: is my profession about to hit its cap?
-- Professions stop at 75, 150 and 225 until you learn the next rank, and crafting or gathering at the cap gives no
-- points. Out of combat, one line tells you when a profession is 5 points from its cap and again when it reaches it,
-- with the rank to learn next and the level it needs. /skillcap lists all your professions.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
-- (looked up when used, so a client that fills these in late is still read)
local function skillApi()
  local num = GetNumSkillLines or (C_SkillInfo and C_SkillInfo.GetNumSkillLines)
  local info = GetSkillLineInfo or (C_SkillInfo and C_SkillInfo.GetSkillLineInfo and function(i)
    local d = C_SkillInfo.GetSkillLineInfo(i)
    if not d then return nil end
    return d.name, d.isHeader, not d.isCollapsed, d.rank, d.tempPoints, d.modifier, d.maxRank, d.isAbandonable,
      d.stepCost, d.rankCost, d.minLevel, d.costType, d.description
  end)
  return num, info
end
Skillcap = {}
local S = Skillcap
S.VERSION = "0.1.6"
S.NEAR = 5

S.PROFESSIONS = { Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Herbalism = true,
  Leatherworking = true, Mining = true, Skinning = true, Tailoring = true, Cooking = "secondary", ["First Aid"] = "secondary",
  Fishing = "secondary" }
-- Skill line IDs, so professions are found on clients in any language.
S.IDS = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [182] = "Herbalism",
  [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid",
  [356] = "Fishing" }
-- cap -> next rank, required level
S.NEXT = { [75] = { "Journeyman", 10 }, [150] = { "Expert", 20 }, [225] = { "Artisan", 35 } }
S.HOW = {
  Cooking = { [150] = "the Expert Cookbook (bought from a vendor)", [225] = "the Artisan cooking quest (Clamlette Surprise)" },
  ["First Aid"] = { [150] = "the Expert First Aid book (bought from a vendor)", [225] = "the Triage quest (Theramore or Hammerfall)" },
  Fishing = { [150] = "the Expert Fishing book (Old Man Heming, Booty Bay)", [225] = "the Artisan fishing quest (Nat Pagle, Dustwallow Marsh)" },
}

local defaults = { warn = true, chars = {} }
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0c080Skillcap|r " .. msg) end
S.print = print_

function S.Skills()
  local out = {}
  local GetNumSkillLines, GetSkillLineInfo = skillApi()
  if not GetNumSkillLines and GetProfessions and GetProfessionInfo then
    -- Forever client: professions come from GetProfessions (some slots may be empty).
    local slots = { GetProfessions() }
    for k = 1, 6 do
      local idx = slots[k]
      if idx then
        local name, _, rank, maxRank, _, _, line = GetProfessionInfo(idx)
        local known = S.IDS[line] or (name and S.PROFESSIONS[name] and name)
        if name and known then out[#out + 1] = { name = known, label = name, rank = rank or 0, max = maxRank or 0 } end
      end
    end
    return out
  end
  -- Older list: entries under the Professions and Secondary Skills headers (by the client's own words), or known English names.
  local function plainHeader(h) return type(h) == "string" and (h:gsub("[:：]%s*$", "")):lower() or nil end
  local profHeaders = {}
  for _, h in ipairs({ TRADE_SKILLS, SECONDARY_SKILLS, PROFESSIONS_PRIMARY, PROFESSIONS_SECONDARY }) do
    local k = plainHeader(h)
    if k then profHeaders[k] = true end
  end
  local under = false
  for i = 1, (GetNumSkillLines and GetNumSkillLines() or 0) do
    local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
    if isHeader then under = profHeaders[plainHeader(name) or ""] or false
    elseif name and (S.PROFESSIONS[name] or under) then
      out[#out + 1] = { name = name, label = name, rank = rank or 0, max = maxRank or 0 }
    end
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
  return string.format("learn %s %s at a trainer%s", nxt[1], p.label or p.name, need)
end

-- What was already said is saved per character. A profession seen for the first time (at login, or later when the
-- client's skill list was still empty at login) is not news: its state is noted without a message.
local function seed(p, warned)
  local k = p.name .. p.max
  if p.rank >= p.max then warned[k] = "cap" elseif p.rank >= p.max - S.NEAR then warned[k] = "near" end
end

function S.Check()
  if not S.db or not S.char then return 0 end
  local warned, seen = S.char.warned, S.char.seen
  local skills = S.Skills()
  -- A profession that was dropped forgets what was said about it, so learning it again warns again.
  if #skills > 0 then
    local have = {}
    for _, p in ipairs(skills) do have[p.name] = true end
    for name in pairs(seen) do
      if not have[name] then
        seen[name] = nil
        for _, max in ipairs({ 75, 150, 225, 300 }) do warned[name .. max] = nil end
      end
    end
  end
  for _, p in ipairs(skills) do
    local nxt = S.NEXT[p.max]
    if not seen[p.name] then
      seen[p.name] = true
      seed(p, warned)
    elseif nxt then
      local k = p.name .. p.max
      if p.rank >= p.max and warned[k] ~= "cap" then
        warned[k] = "cap"
        queue[#queue + 1] = string.format("|cffffd060%s %d/%d|r: at the cap, no more points until you %s.", p.label or p.name, p.rank, p.max, S.Advice(p))
      elseif p.rank >= p.max - S.NEAR and p.rank < p.max and not warned[k] then
        warned[k] = "near"
        queue[#queue + 1] = string.format("%s %d/%d: %d point%s to the cap; then %s.", p.label or p.name, p.rank, p.max, p.max - p.rank, p.max - p.rank == 1 and "" or "s", S.Advice(p))
      end
    end
  end
  return S.Flush()
end

-- Paused on this character (/skillcap off): skills are still followed quietly, but nothing is said.
function S.Paused() return S.char ~= nil and S.char.paused == true end

function S.Flush()
  if not S.db then return 0 end
  if S.Paused() then queue = {}; return 0 end
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local n = #queue
  if S.db.warn then for _, m in ipairs(queue) do print_(m) end end
  queue = {}
  return n
end

local function help() print_("/skillcap  your professions and their caps  ·  /skillcap warn on|off  ·  /skillcap off|on  pause on this character") end

function S.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then S.char.paused = true; queue = {}; print_("Paused on this character. /skillcap on to resume.")
  elseif cmd == "on" or cmd == "resume" then S.char.paused = nil; print_("On again: a note before a profession hits its cap.")
  elseif cmd == "" and S.Paused() then print_("Paused – /skillcap on to resume.")
  elseif cmd == "warn" then S.db.warn = arg ~= "off"; print_("Warnings " .. (S.db.warn and "on" or "off"))
  elseif cmd == "" then
    local list = S.Skills()
    if #list == 0 then print_("No professions learned."); return end
    for _, p in ipairs(list) do
      local adv = S.Advice(p)
      local state = not adv and "max rank" or (p.rank >= p.max and "|cffffd060capped|r" or string.format("%d to the cap", p.max - p.rank))
      print_(string.format("   %s %d/%d: %s%s", p.label or p.name, p.rank, p.max, state, adv and ("; next: " .. adv) or ""))
    end
  else help() end
end

function S.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "SKILL_LINES_CHANGED" or e == "PLAYER_REGEN_ENABLED" then S.Check()
  end
end

function S.Init()
  -- Saved data is checked on load: a damaged or hand-edited file must not break the addon.
  if type(SkillcapDB) ~= "table" then SkillcapDB = {} end
  if type(SkillcapDB.warn) ~= "boolean" then SkillcapDB.warn = defaults.warn end
  if type(SkillcapDB.chars) ~= "table" then SkillcapDB.chars = {} end
  for k, c in pairs(SkillcapDB.chars) do
    if type(k) ~= "string" or type(c) ~= "table" then SkillcapDB.chars[k] = nil end
  end
  S.db = SkillcapDB
  local key = (UnitName and UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  S.db.chars[key] = S.db.chars[key] or {}
  S.char = S.db.chars[key]
  if S.char.paused ~= true then S.char.paused = nil end
  for _, field in ipairs({ "warned", "seen" }) do
    local old, new = S.char[field], {}
    if type(old) == "table" then
      for k, v in pairs(old) do
        if type(k) == "string" and #k <= 64 and (v == true or v == "near" or v == "cap") then new[k] = v end
      end
    end
    S.char[field] = new
  end
  -- Known state at login is not news: only changes during play are announced.
  for _, p in ipairs(S.Skills()) do
    if not S.char.seen[p.name] then S.char.seen[p.name] = true; seed(p, S.char.warned) end
  end
  SLASH_SKILLCAP1 = "/skillcap"
  SlashCmdList.SKILLCAP = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "SKILL_LINES_CHANGED", "PLAYER_REGEN_ENABLED" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
