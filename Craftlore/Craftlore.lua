-- Craftlore: how likely is a skill point from this recipe at my skill?
-- Each craft is recorded with your skill at that moment; a "Your skill in X has increased" right after it counts as a
-- point for that recipe. /craft then ranks the recipes you have made by their chance near your current skill.
-- Learned from your own crafting, account-wide.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetSpellInfo = GetSpellInfo or function(id) if id and C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end end
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Craftlore = {}
local C = Craftlore
C.VERSION = "0.2.2"
C.POINT_WINDOW = 3   -- seconds after a craft that a skill-up counts for it
C.NEAR = 5           -- skill levels around yours used for the estimate

local defaults = { recipes = {} }
local pending        -- last craft: { name, rank, t }
local tradeOpen, craftOpen = false, false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffd9a066Craftlore|r " .. msg) end
C.print = print_

local function pattern(fmt)
  fmt = fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
  fmt = fmt:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
  return "^" .. fmt .. "$"
end

function C.ParseSkillUp(msg)
  local fmt = SKILL_RANK_UP or "Your skill in %s has increased to %d."
  local skill, rank = msg:match(pattern(fmt))
  if skill then return skill, tonumber(rank) end
end

-- Enchanting uses the craft window (GetCraftDisplaySkillLine), everything else the trade skill window.
function C.CurrentSkill()
  if craftOpen and GetCraftDisplaySkillLine then
    local name, rank, max = GetCraftDisplaySkillLine()
    if name and name ~= "UNKNOWN" then return name, rank, max end
  end
  if not GetTradeSkillLine then
    -- Forever client: the open profession comes from C_TradeSkillUI.
    local U = C_TradeSkillUI
    if not (U and U.GetBaseProfessionInfo) then return nil end
    local p = U.GetChildProfessionInfo and U.GetChildProfessionInfo()
    if not (p and p.professionName and p.professionName ~= "") then p = U.GetBaseProfessionInfo() end
    if not (p and p.professionName and p.professionName ~= "") then return nil end
    return p.professionName, p.skillLevel or 0, p.maxSkillLevel or 0
  end
  local name, rank, max = GetTradeSkillLine()
  if not name or name == "UNKNOWN" then return nil end
  return name, rank, max
end

function C.OnCraft(recipe)
  local prof, rank = C.CurrentSkill()
  if not prof or not recipe then return end
  local r = C.db.recipes[recipe] or { prof = prof, at = {} }
  C.db.recipes[recipe] = r
  r.prof = prof
  local b = r.at[rank] or { n = 0, ups = 0 }
  r.at[rank] = b
  b.n = b.n + 1
  pending = { name = recipe, rank = rank, t = GetTime() }
end

function C.OnSkillUp(skill)
  if not pending or GetTime() - pending.t > C.POINT_WINDOW then return false end
  local r = C.db.recipes[pending.name]
  if not r or r.prof ~= skill then return false end
  local b = r.at[pending.rank]
  b.ups = b.ups + 1
  pending = nil
  return true
end

-- Chance of a point near a skill level: crafts and points within NEAR levels.
function C.Chance(recipe, rank)
  local r = C.db.recipes[recipe]
  if not r then return nil end
  local n, ups = 0, 0
  for at, b in pairs(r.at) do
    if math.abs(at - rank) <= C.NEAR then n, ups = n + b.n, ups + b.ups end
  end
  if n == 0 then return nil end
  return ups / n, n, ups
end

-- Highest skill where this recipe still gave a point.
function C.LastPoint(recipe)
  local r = C.db.recipes[recipe]
  local best
  for at, b in pairs(r and r.at or {}) do if b.ups > 0 and (not best or at > best) then best = at end end
  return best
end

function C.Ranking(prof, rank)
  local out = {}
  for name, r in pairs(C.db.recipes) do
    if r.prof == prof then
      local ch, n, ups = C.Chance(name, rank)
      if ch then out[#out + 1] = { name = name, chance = ch, n = n, ups = ups } end
    end
  end
  table.sort(out, function(a, b)
    if a.chance ~= b.chance then return a.chance > b.chance end
    return a.n > b.n
  end)
  return out
end

local function pct(x) return math.floor(x * 100 + 0.5) .. "%" end
C.Pct = pct

local function help() print_("/craft  best recipes near your skill (open your profession first)  ·  /craft <recipe>  its history  ·  /craft forget") end

function C.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd = text:lower()
  if cmd == "help" then help()
  elseif cmd == "forget" then C.db.recipes = {}; print_("Forgot all crafts.")
  elseif cmd == "" then
    local prof, rank = C.CurrentSkill()
    if not prof then
      prof, rank = C.db.lastProf, C.db.lastRank
      if not prof then print_("Open a profession window first."); help(); return end
    end
    local list = C.Ranking(prof, rank)
    if #list == 0 then print_(string.format("No crafts recorded near %s %d yet.", prof, rank)); return end
    print_(string.format("%s %d: chance of a point per craft, from your crafts near this skill:", prof, rank))
    for i, e in ipairs(list) do
      if i > 8 then break end
      local per = e.chance > 0 and string.format(", about %.1f crafts per point", 1 / e.chance) or ", no points lately"
      print_(string.format("   %s: |cffffffff%s|r (%d of %d)%s", e.name, pct(e.chance), e.ups, e.n, per))
    end
  else
    local found
    for name in pairs(C.db.recipes) do if name:lower():find(cmd, 1, true) then found = name; break end end
    if not found then print_("No crafts of \"" .. text .. "\" recorded."); return end
    local r = C.db.recipes[found]
    local ranks = {}
    for at in pairs(r.at) do ranks[#ranks + 1] = at end
    table.sort(ranks)
    local last = C.LastPoint(found)
    print_(string.format("|cffffffff%s|r (%s)%s", found, r.prof, last and (", last point at " .. last) or ", no points yet"))
    local from = math.max(1, #ranks - 7)
    for i = from, #ranks do
      local b = r.at[ranks[i]]
      print_(string.format("   at %d: %d of %d gave a point", ranks[i], b.ups, b.n))
    end
  end
end

function C.OnEvent(_, e, a1, a2, a3)
  if hasSecret(a1, a2, a3) then return end
  if e == "PLAYER_LOGIN" then C.Init()
  elseif e == "TRADE_SKILL_SHOW" then tradeOpen = true
  elseif e == "TRADE_SKILL_CLOSE" then tradeOpen = false
  elseif e == "CRAFT_SHOW" then craftOpen = true
  elseif e == "CRAFT_CLOSE" then craftOpen = false
  elseif e == "TRADE_SKILL_UPDATE" or e == "CRAFT_UPDATE" then
    local prof, rank = C.CurrentSkill()
    if prof then C.db.lastProf, C.db.lastRank = prof, rank end
  elseif e == "UNIT_SPELLCAST_SUCCEEDED" and a1 == "player" and (tradeOpen or craftOpen) then
    local spellID = a3 or a2
    local name = spellID and GetSpellInfo and GetSpellInfo(spellID)
    if name then C.OnCraft(name) end
  elseif e == "CHAT_MSG_SKILL" then
    local skill = C.ParseSkillUp(a1 or "")
    if skill then C.OnSkillUp(skill) end
  end
end

function C.Init()
  CraftloreDB = CraftloreDB or {}
  for k, v in pairs(defaults) do if CraftloreDB[k] == nil then CraftloreDB[k] = (type(v) == "table") and {} or v end end
  C.db = CraftloreDB
  SLASH_CRAFTLORE1 = "/craft"; SLASH_CRAFTLORE2 = "/craftlore"
  SlashCmdList.CRAFTLORE = C.Slash
end

C.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_UPDATE", "CRAFT_SHOW", "CRAFT_CLOSE", "CRAFT_UPDATE", "UNIT_SPELLCAST_SUCCEEDED", "CHAT_MSG_SKILL" }) do pcall(C.frame.RegisterEvent, C.frame, e) end
C.frame:SetScript("OnEvent", C.OnEvent)
