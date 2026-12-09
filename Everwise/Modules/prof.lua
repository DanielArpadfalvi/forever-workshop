-- Professions (from Cooldowner and Skillcap). Crafting cooldowns: when you open a profession window, every recipe that
-- shows a cooldown (Mooncloth, transmutes ...) is noted with when it is ready; at login one line says which are ready on
-- any character. Profession caps: one line, out of combat, when a profession is 5 points from its cap (75, 150, 225) and
-- again when it reaches it, with the rank to learn next and the level it needs. What you have at login is not news.
local _, EW = ...
if type(EW) ~= "table" then EW = rawget(_G, "EverwiseDevNS") or {}; EverwiseDevNS = EW end
local str, num, call, api, isSecret = EW.str, EW.num, EW.call, EW.api, EW.isSecret

local M = EW:RegisterModule({ id = "prof", name = "Professions", tab = "prof", order = 70, standalone = { "Cooldowner", "Skillcap" } })
if not M then return end
M.NEAR = 5               -- "near the cap" this many points before it
M.MAX_CDS = 40           -- cooldown recipes kept per character
M.MAX_RECIPES = 1000     -- recipe rows read (a sanity bound)
M.NOTE_DELAY = 5         -- seconds after login before the ready note

M.PROFESSIONS = { Alchemy = true, Blacksmithing = true, Enchanting = true, Engineering = true, Herbalism = true,
  Leatherworking = true, Mining = true, Skinning = true, Tailoring = true, Cooking = "secondary", ["First Aid"] = "secondary",
  Fishing = "secondary" }
-- skill line IDs, so professions are found on clients in any language
M.IDS = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [182] = "Herbalism",
  [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid",
  [356] = "Fishing" }
M.NEXT = { [75] = { "Journeyman", 10 }, [150] = { "Expert", 20 }, [225] = { "Artisan", 35 } }   -- cap -> next rank, level
M.HOW = {
  Cooking = { [150] = "the Expert Cookbook (bought from a vendor)", [225] = "the Artisan cooking quest (Clamlette Surprise)" },
  ["First Aid"] = { [150] = "the Expert First Aid book (bought from a vendor)", [225] = "the Triage quest (Theramore or Hammerfall)" },
  Fishing = { [150] = "the Expert Fishing book (Old Man Heming, Booty Bay)", [225] = "the Artisan fishing quest (Nat Pagle, Dustwallow Marsh)" },
}

local S = EW.S
local Wall = EW.Wall
local session = {}
M.session = session

local function display(key)
  local realm = EW.MyRealm()
  if realm and key:sub(-#realm - 1) == "-" .. realm then return (key:gsub("%-.*$", "")) end
  return key
end
M.Display = display

-- Crafting cooldowns (Cooldowner) ----------------------------------------------------------------------------------------
local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end

-- One recipe row: a cooldown in seconds stores when it is ready; none (0 or nil) marks a known cooldown recipe ready
-- now; a hidden value changes nothing.
local function record(cds, name, cd, now)
  if isSecret(cd) then return 0 end
  cd = num(cd)
  if cd and cd > 0 then
    if cds[name] or count(cds) < M.MAX_CDS then cds[name] = now + math.floor(cd); return 1 end
  elseif cds[name] then
    cds[name] = math.min(cds[name], now)
  end
  return 0
end

-- Reads the open profession window. Returns how many recipes are on a cooldown.
function M.Scan(now)
  now = now or Wall()
  local cds = M.c.cds
  local n = 0
  local numF, infoF = api(nil, "GetNumTradeSkills"), api(nil, "GetTradeSkillInfo")
  if numF and infoF then
    local cdF = api(nil, "GetTradeSkillCooldown")
    for i = 1, math.min(math.floor(num(call(numF)) or 0), M.MAX_RECIPES) do
      local name, kind = call(infoF, i)
      name, kind = str(name), str(kind)
      if name and kind ~= "header" and kind ~= "subheader" then n = n + record(cds, EW.Cut(name, 80), call(cdF, i), now) end
    end
  else
    -- 12.x: recipes by ID, the cooldown in seconds from C_TradeSkillUI
    local U = rawget(_G, "C_TradeSkillUI")
    if type(U) ~= "table" or type(U.GetAllRecipeIDs) ~= "function" or type(U.GetRecipeInfo) ~= "function" then return 0 end
    local ids = call(U.GetAllRecipeIDs)
    if type(ids) ~= "table" or isSecret(ids) then return 0 end
    for i, id in ipairs(ids) do
      if i > M.MAX_RECIPES then break end
      local info = call(U.GetRecipeInfo, id)
      local name = type(info) == "table" and not isSecret(info) and info.learned == true and str(info.name)
      if name then n = n + record(cds, EW.Cut(name, 80), call(U.GetRecipeCooldown, id), now) end
    end
  end
  EW:Changed("prof")
  EW:Changed("alts")
  return n
end

-- Recipes that share one cooldown show as one line: all alchemy transmutes run on the same timer.
function M.Family(recipe)
  if recipe:match("^Transmute") then return "Transmute" end
  return recipe
end

-- Cooldowns of one character's record: { recipe, at, ready }, by family.
function M.CharList(cds, now)
  now = now or Wall()
  local out, seen = {}, {}
  for recipe, at in pairs(type(cds) == "table" and cds or {}) do
    local fam = M.Family(recipe)
    local e = seen[fam]
    if not e then e = { recipe = fam, at = at }; seen[fam] = e; out[#out + 1] = e
    elseif at > e.at then e.at = at end   -- shared timer: the latest use counts
  end
  for _, e in ipairs(out) do e.ready = e.at <= now end
  table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end return a.recipe < b.recipe end)
  return out
end

-- Every character's cooldowns: { char, recipe, at, ready }, soonest first.
function M.List(now)
  now = now or Wall()
  local out = {}
  for key, c in pairs(EW:Chars()) do
    for _, e in ipairs(M.CharList(c.m and c.m.prof and c.m.prof.cds, now)) do
      e.char = key
      out[#out + 1] = e
    end
  end
  table.sort(out, function(a, b) if a.at ~= b.at then return a.at < b.at end if a.char ~= b.char then return a.char < b.char end return a.recipe < b.recipe end)
  return out
end

function M.Left(sec)
  if sec <= 0 then return "ready" end
  local h, m = math.floor(sec / 3600), math.floor(sec / 60) % 60
  if h >= 24 then return string.format("%dd %dh", math.floor(h / 24), h % 24) end
  if h > 0 then return string.format("%dh %dm", h, m) end
  return string.format("%dm", math.max(1, m))
end

function M.ReadyText(now)
  local ready = {}
  for _, e in ipairs(M.List(now)) do if e.ready then ready[#ready + 1] = string.format("%s (%s)", e.recipe, display(e.char)) end end
  return #ready > 0 and ("Cooldowns ready: " .. table.concat(ready, ", ") .. ".") or nil, #ready
end

function M.LoginNote(now)
  local text, n = M.ReadyText(now)
  if text then EW:Notify("prof", "ready", text) end
  return n
end

-- Forget a recipe on every character: an exact name first, then part of a name; several names ask which one.
function M.Forget(arg)
  local a = (arg or ""):lower()
  if a == "" then return false, "forget what? /ew prof forget <recipe> (/ew forget <character> forgets a whole character)" end
  local hits = {}
  for key, c in pairs(EW:Chars()) do
    for recipe in pairs(c.m and c.m.prof and c.m.prof.cds or {}) do if recipe:lower() == a then hits[#hits + 1] = { key, recipe } end end
  end
  if #hits == 0 then
    for key, c in pairs(EW:Chars()) do
      for recipe in pairs(c.m and c.m.prof and c.m.prof.cds or {}) do if recipe:lower():find(a, 1, true) then hits[#hits + 1] = { key, recipe } end end
    end
  end
  if #hits == 0 then return false, "no cooldown called \"" .. arg .. "\"." end
  local names, list = {}, {}
  for _, h in ipairs(hits) do if not names[h[2]] then names[h[2]] = true; list[#list + 1] = h[2] end end
  if #list > 1 then table.sort(list); return false, "which one? " .. table.concat(list, ", ") end
  local who = {}
  for _, h in ipairs(hits) do EW:Char(h[1]).m.prof.cds[h[2]] = nil; who[#who + 1] = display(h[1]) end
  table.sort(who)
  EW:Changed("prof")
  return true, "forgot " .. list[1] .. " on " .. table.concat(who, ", ") .. "."
end

-- Profession caps (Skillcap) ----------------------------------------------------------------------------------------------
local function plainHeader(h) return str(h) and (h:gsub("[:：]%s*$", "")):lower() or nil end

-- Your professions { name, label, rank, max } and whether every row could be read.
function M.Skills()
  local out, okAll = {}, true
  local numF, infoF = api("C_SkillInfo", "GetNumSkillLines"), api("C_SkillInfo", "GetSkillLineInfo")
  if numF and infoF then
    -- the skill list: entries under the profession headers (in the client's own words), or known English names
    local heads = {}
    for _, g in ipairs({ "TRADE_SKILLS", "SECONDARY_SKILLS", "PROFESSIONS_PRIMARY", "PROFESSIONS_SECONDARY" }) do
      local k = plainHeader(rawget(_G, g))
      if k then heads[k] = true end
    end
    local under = false
    for i = 1, math.min(math.floor(num(call(numF)) or 0), 200) do
      local name, isHeader, rank, max
      local r = { call(infoF, i) }
      if type(r[1]) == "table" and not isSecret(r[1]) then
        local d = r[1]
        name, isHeader, rank, max = d.name, d.isHeader, d.rank, d.maxRank
      else
        name, isHeader, rank, max = r[1], r[2], r[4], r[7]
      end
      name = str(name)
      if isHeader == true then under = heads[plainHeader(name) or ""] or false
      elseif name and (M.PROFESSIONS[name] or under) then
        rank, max = num(rank), num(max)
        if rank and max then out[#out + 1] = { name = name, label = name, rank = rank, max = max } else okAll = false end
      elseif not name then okAll = false end
    end
    return out, okAll
  end
  local profs, info = api(nil, "GetProfessions"), api(nil, "GetProfessionInfo")
  if profs and info then
    local slots = { call(profs) }
    for k = 1, 6 do
      local idx = num(slots[k])
      if idx then
        local name, _, rank, max, _, _, line = call(info, idx)
        name, rank, max, line = str(name), num(rank), num(max), num(line)
        local known = (line and M.IDS[line]) or (name and M.PROFESSIONS[name] and name)
        if name and known and rank and max then out[#out + 1] = { name = known, label = name, rank = rank, max = max }
        elseif not (name and rank and max) then okAll = false end
      elseif slots[k] ~= nil then okAll = false end
    end
  end
  return out, okAll
end

function M.Advice(p)
  local nxt = M.NEXT[p.max]
  if not nxt then return nil end
  local how = M.HOW[p.name] and M.HOW[p.name][p.max]
  local lvl = num(call(api(nil, "UnitLevel"), "player"))
  local need = (lvl and lvl < nxt[2]) and string.format(" (needs level %d)", nxt[2]) or ""
  if how then return string.format("learn %s from %s%s", nxt[1], how, need) end
  return string.format("learn %s %s at a trainer%s", nxt[1], p.label or p.name, need)
end

-- What was already said is saved per character; a profession seen for the first time is not news.
local function seed(p, warned)
  local k = p.name .. p.max
  if p.rank >= p.max then warned[k] = "cap" elseif p.rank >= p.max - M.NEAR then warned[k] = "near" end
end

function M.Check(silent)
  local warned, seen = M.p.warned, M.p.seen
  local skills, okAll = M.Skills()
  -- a dropped profession forgets what was said about it, so learning it again warns again (only on a full read)
  if #skills > 0 and okAll then
    local have = {}
    for _, p in ipairs(skills) do have[p.name] = true end
    for name in pairs(seen) do
      if not have[name] then
        seen[name] = nil
        for _, max in ipairs({ 75, 150, 225, 300 }) do warned[name .. max] = nil end
      end
    end
  end
  local said = 0
  for _, p in ipairs(skills) do
    local k = p.name .. p.max
    if not seen[p.name] or silent then
      seen[p.name] = true
      if not warned[k] then seed(p, warned) end
    elseif M.NEXT[p.max] then
      if p.rank >= p.max and warned[k] ~= "cap" then
        warned[k] = "cap"
        EW:Notify("prof", "cap:" .. k, string.format("%s %d/%d: at the cap, no more points until you %s.", p.label, p.rank, p.max, M.Advice(p)), "high")
        said = said + 1
      elseif p.rank >= p.max - M.NEAR and p.rank < p.max and not warned[k] then
        warned[k] = "near"
        EW:Notify("prof", "cap:" .. k, string.format("%s %d/%d: %s to the cap; then %s.", p.label, p.rank, p.max,
          EW.Plural(p.max - p.rank, "point"), M.Advice(p)))
        said = said + 1
      end
    end
  end
  EW:Changed("prof")
  return said
end

function M.SkillLine(p)
  local adv = M.Advice(p)
  local state = not adv and "max rank" or (p.rank >= p.max and "at the cap" or string.format("%d to the cap", p.max - p.rank))
  return string.format("%s %d/%d: %s%s", p.label, p.rank, p.max, state, adv and ("; next: " .. adv) or "")
end

-- Saved data -----------------------------------------------------------------------------------------------------------------
function M:Sanitize(kind, old)
  old = old or {}
  if kind == "char" then
    local cds, n = {}, 0
    if type(old.cds) == "table" then
      local keys = {}
      for k, v in pairs(old.cds) do if S.str(k, 80) == k and S.time(v) then keys[#keys + 1] = k end end
      table.sort(keys)
      for _, k in ipairs(keys) do if n < M.MAX_CDS then cds[k] = S.time(old.cds[k]); n = n + 1 end end
    end
    return { cds = cds }
  elseif kind == "private" then
    local warned, seen = {}, {}
    if type(old.warned) == "table" then
      for k, v in pairs(old.warned) do if S.str(k, 60) == k and (v == "near" or v == "cap") then warned[k] = v end end
    end
    if type(old.seen) == "table" then
      for k, v in pairs(old.seen) do if S.str(k, 60) == k and v == true then seen[k] = true end end
    end
    return { warned = warned, seen = seen }
  end
  return {}
end

function M:OnInit()
  for k in pairs(session) do session[k] = nil end
  -- TRADE_SKILL_UPDATE is the classic event; the 12.x client fires TRADE_SKILL_LIST_UPDATE when the recipe list is
  -- ready and after a craft starts a cooldown
  for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE" }) do
    EW:On(e, M, function() EW:After("prof:scan", 0.2, function() M.Scan() end) end)
  end
  EW:On("SKILL_LINES_CHANGED", M, function() EW:After("prof:check", 0.2, function() M.Check() end) end)
  EW:On("PLAYER_ENTERING_WORLD", M, function(_, _, initial, reloading)
    if session.loginSeen or initial ~= true or reloading == true then return end   -- a real login only, not /reload
    session.loginSeen = true
    EW:After("prof:note", M.NOTE_DELAY, function() M.LoginNote() end)
  end)
end

-- What you have at login is not news: it is noted quietly.
function M:OnEnable() M.Check(true) end

-- Summary, window, slash -------------------------------------------------------------------------------------------------------
function M:Summary()
  local out = {}
  local text = M.ReadyText()
  if text then out[#out + 1] = text
  else
    local first = M.List()[1]
    if first then out[#out + 1] = string.format("Next cooldown: %s (%s) in %s.", first.recipe, display(first.char), M.Left(first.at - Wall())) end
  end
  for _, p in ipairs((M.Skills())) do
    if M.NEXT[p.max] and p.rank >= p.max then out[#out + 1] = string.format("%s %d/%d: at the cap.", p.label, p.rank, p.max) end
  end
  return #out > 0 and out or nil
end

function M:Render(v)
  v:Line("Crafting cooldowns (all characters)")
  local list = M.List()
  if #list == 0 then v:Muted("None yet. Open a profession window that has a cooldown recipe.") end
  local now = Wall()
  for _, e in ipairs(list) do v:Line(string.format("   %s  %s, %s", M.Left(e.at - now), e.recipe, display(e.char))) end
  v:Blank()
  v:Line("Your professions")
  local skills = M.Skills()
  if #skills == 0 then v:Muted("No professions learned (or not readable yet).") end
  for _, p in ipairs(skills) do v:Line("   " .. M.SkillLine(p)) end
end

M.HELP = { "/ew prof - crafting cooldowns of all characters and your professions   /ew prof forget <recipe>" }

function M:Slash(input)
  local raw = (input or ""):match("^%s*(.-)%s*$")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  if cmd == "" or cmd == "list" then
    local list, now = M.List(), Wall()
    if #list == 0 then EW:Say("no cooldowns yet. Open a profession window that has a cooldown recipe.") end
    for _, e in ipairs(list) do EW:Say(string.format("   %s  %s, %s", M.Left(e.at - now), e.recipe, display(e.char))) end
    for _, p in ipairs((M.Skills())) do EW:Say("   " .. M.SkillLine(p)) end
  elseif cmd == "forget" then
    local _, msg = M.Forget(arg)
    EW:Say(msg)
  else for _, l in ipairs(M.HELP) do EW:Say(l) end end
end
