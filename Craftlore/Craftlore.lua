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
C.VERSION = "0.2.5"
C.MIN_CRAFTS = 3     -- crafts near a skill level before a chance is shown
C.POINT_WINDOW = 3   -- seconds after a craft that a skill-up counts for it
C.NEAR = 5           -- skill levels around yours used for the estimate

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

-- Someone else's profession (a chat link, a guild member's list, an NPC crafter) shows their skill, not ours.
-- An unreadable answer counts as "not ours" too.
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

-- Enchanting uses the craft window (GetCraftDisplaySkillLine), everything else the trade skill window.
function C.CurrentSkill(kind)
  if C.ForeignWindow() then return nil end
  if craftOpen and kind ~= "trade" and GetCraftDisplaySkillLine then
    local name, rank, max = GetCraftDisplaySkillLine()
    if name and name ~= "UNKNOWN" then return name, rank, max end
  end
  if not GetTradeSkillLine then
    -- Forever client: the open profession comes from C_TradeSkillUI.
    local U = C_TradeSkillUI
    if not (U and U.GetBaseProfessionInfo) then return nil end
    local p = U.GetChildProfessionInfo and U.GetChildProfessionInfo()
    if not (p and p.professionName and p.professionName ~= "") then p = U.GetBaseProfessionInfo() end
    if not (p and type(p.professionName) == "string" and p.professionName ~= "") then return nil end
    if type(p.skillLevel) ~= "number" or p.skillLevel <= 0 then return nil end   -- skill not known yet
    return p.professionName, p.skillLevel, p.maxSkillLevel or 0
  end
  local name, rank, max = GetTradeSkillLine()
  if not name or name == "UNKNOWN" or type(rank) ~= "number" or rank <= 0 then return nil end
  return name, rank, max
end

-- Is this spell a recipe of an open window? Returns "craft" (Enchanting's craft window), "trade", or nil
-- for anything else cast with a window open: a drink, a buff, the spell that opens another profession.
local function sameName(a, b) return type(a) == "string" and type(b) == "string" and a:lower() == b:lower() end
function C.RecipeKind(spellID, name)
  local checked = false
  if craftOpen and GetNumCrafts and GetCraftInfo then
    checked = true
    for i = 1, (GetNumCrafts() or 0) do
      local n, _, kind = GetCraftInfo(i)
      if kind ~= "header" and sameName(n, name) then return "craft" end
    end
  end
  if tradeOpen then
    if GetNumTradeSkills and GetTradeSkillInfo then
      checked = true
      for i = 1, (GetNumTradeSkills() or 0) do
        local n, kind = GetTradeSkillInfo(i)
        if kind ~= "header" and kind ~= "subheader" and sameName(n, name) then return "trade" end
      end
    elseif C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo then
      checked = true
      local U = C_TradeSkillUI
      local ok, info = pcall(U.GetRecipeInfo, spellID)
      if ok and type(info) == "table" and sameName(info.name, name) then return "trade" end
      if U.GetAllRecipeIDs then
        local ok2, ids = pcall(U.GetAllRecipeIDs)
        for _, id in ipairs((ok2 and type(ids) == "table") and ids or {}) do
          local ok3, inf = pcall(U.GetRecipeInfo, id)
          if ok3 and type(inf) == "table" and sameName(inf.name, name) then return "trade" end
        end
      end
    end
  end
  if not checked then return craftOpen and "craft" or "trade" end -- nothing to check against: trust the window
  return nil
end

function C.OnCraft(recipe, kind)
  local prof, rank = C.CurrentSkill(kind)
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
      if ch then out[#out + 1] = { name = name, chance = ch, n = n, ups = ups, few = n < C.MIN_CRAFTS } end
    end
  end
  -- recipes with too few crafts for a chance go last
  table.sort(out, function(a, b)
    if a.few ~= b.few then return b.few end
    if not a.few and a.chance ~= b.chance then return a.chance > b.chance end
    if a.n ~= b.n then return a.n > b.n end
    return a.name < b.name
  end)
  return out
end

local function pct(x) return math.floor(x * 100 + 0.5) .. "%" end
C.Pct = pct

C.cmd = "/craft"
local function help()
  local c = C.cmd
  print_(c .. "  best recipes near your skill (open your profession first)  ·  " .. c .. " <recipe>  its history  ·  " .. c .. " forget")
end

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
      if e.few then
        print_(string.format("   %s: not enough data yet (%d of %d)", e.name, e.ups, e.n))
      else
        local per = e.chance > 0 and string.format(", about %.1f crafts per point", 1 / e.chance) or ", no points lately"
        print_(string.format("   %s: |cffffffff%s|r (%d of %d)%s", e.name, pct(e.chance), e.ups, e.n, per))
      end
    end
  else
    -- an exact name wins; several partial matches are listed instead of picking one
    local found, partial = nil, {}
    for name in pairs(C.db.recipes) do
      if name:lower() == cmd then found = name; break end
      if name:lower():find(cmd, 1, true) then partial[#partial + 1] = name end
    end
    if not found and #partial == 1 then found = partial[1] end
    if not found and #partial > 1 then
      table.sort(partial)
      print_(("\"%s\" matches %d recipes: %s. Type more of the name."):format(text, #partial, table.concat(partial, ", ", 1, math.min(8, #partial))))
      return
    end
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
  -- TRADE_SKILL_UPDATE is the classic event; the 12.x client fires TRADE_SKILL_LIST_UPDATE instead.
  elseif e == "TRADE_SKILL_UPDATE" or e == "TRADE_SKILL_LIST_UPDATE" or e == "CRAFT_UPDATE" then
    local prof, rank = C.CurrentSkill()
    if prof then C.db.lastProf, C.db.lastRank = prof, rank end
  elseif e == "UNIT_SPELLCAST_SUCCEEDED" and a1 == "player" and (tradeOpen or craftOpen) then
    local spellID = a3 or a2
    local name = spellID and GetSpellInfo and GetSpellInfo(spellID)
    local kind = name and C.RecipeKind(spellID, name)
    if kind then C.OnCraft(name, kind) end
  elseif e == "CHAT_MSG_SKILL" then
    local skill = C.ParseSkillUp(a1 or "")
    if skill then C.OnSkillUp(skill) end
  end
end

local function count(v) return type(v) == "number" and v == v and v >= 0 and v < 1e9 and math.floor(v) or nil end
-- Saved data is rebuilt from scratch: recipe -> { prof, at = { [skill] = { n, ups } } } with whole, sane numbers.
function C.Sanitize(src)
  local out = { recipes = {} }
  if type(src) ~= "table" then return out end
  if type(src.lastProf) == "string" and src.lastProf ~= "" and count(src.lastRank) and src.lastRank > 0 then
    out.lastProf, out.lastRank = src.lastProf, count(src.lastRank)
  end
  if type(src.recipes) == "table" then
    for name, r in pairs(src.recipes) do
      if type(name) == "string" and name ~= "" and type(r) == "table" and type(r.prof) == "string" and r.prof ~= "" and type(r.at) == "table" then
        local at, any = {}, false
        for rank, b in pairs(r.at) do
          local n, ups = type(b) == "table" and count(b.n), type(b) == "table" and count(b.ups)
          if count(rank) and rank == math.floor(rank) and n and ups and n > 0 then
            at[rank] = { n = n, ups = math.min(ups, n) }; any = true
          end
        end
        if any then out.recipes[name] = { prof = r.prof, at = at } end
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
    if key ~= "CRAFTLORE" then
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
  CraftloreDB = C.Sanitize(CraftloreDB)
  C.db = CraftloreDB
  -- the long form always; the short /craft only if nothing else uses it
  SLASH_CRAFTLORE1 = "/craftlore"; SLASH_CRAFTLORE2 = nil
  if not C.SlashTaken("/craft") then SLASH_CRAFTLORE2 = "/craft"; C.cmd = "/craft" else C.cmd = "/craftlore" end
  SlashCmdList.CRAFTLORE = C.Slash
end

C.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "TRADE_SKILL_SHOW", "TRADE_SKILL_CLOSE", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "CRAFT_SHOW", "CRAFT_CLOSE", "CRAFT_UPDATE", "UNIT_SPELLCAST_SUCCEEDED", "CHAT_MSG_SKILL" }) do pcall(C.frame.RegisterEvent, C.frame, e) end
C.frame:SetScript("OnEvent", C.OnEvent)
