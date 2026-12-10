-- Craftward: what you would lose if you unlearn a profession, before you click Accept.
-- At level 60 on WoW: Forever many players drop a profession they regret (forum, Dec 2026: "Why is Blacksmithing like
-- this?", "Engineering needs immense buffs", "I dropped LW for alchemy over the weekend"). The game's unlearn popup only
-- asks "are you sure?". Craftward remembers, per character and out of combat:
-- * every recipe you know (read when the profession window is open; linked and guild views are ignored);
-- * where a recipe came from, when it can tell: a recipe item you used (and what you paid a vendor for it), or a trainer;
-- * which trainer recipes it has seen, so it can say which known recipes a trainer teaches again and for how much.
-- When the unlearn popup opens it shows a card next to it: recipes from items you would have to find again, recipes no
-- other character of yours knows, cooldown recipes, gear and tools that need the profession, materials only it uses,
-- and what the profession makes that you can use. /cward shows the same for any profession and character.
-- Read-only: it never clicks, accepts, declines or hides the popup, sends no chat or addon messages and makes no
-- protected calls. Its hooks are post-hooks that only note what you did.
Craftward = {}
local C = Craftward
C.VERSION = "0.1.1"
C.LOGIN_QUIET = 10          -- seconds after login or /reload: no chat lines, no "learned" notes
C.SETTLE = 2                -- seconds after login before the first profession read
C.SCAN_WAIT = 0.5           -- recipe-list updates come in bursts: one read after they stop
C.TRAINER_WAIT = 0.3
C.DROP_RECHECK = 5          -- a profession missing from one read is checked again before it counts as unlearned
C.LEARN_WINDOW = 15         -- seconds between using a recipe item and the "you have learned" event
C.TRAIN_WINDOW = 5          -- seconds between buying at a trainer and the "you have learned" event
C.BUY_WINDOW = 5            -- seconds for a bought recipe item to show up in the bags
C.MAX_RECIPES = 800         -- per profession
C.MAX_REAGENTS = 8          -- per recipe
C.MAX_TOOLS = 24            -- per profession
C.MAX_CHARS = 60
C.MAX_TRAINER = 900         -- trainer recipes remembered per profession
C.MAX_PAID = 400            -- recipe items with a vendor price, per character
C.MAX_PROV = 900            -- recipe sources, per character
C.MAX_DROPPED = 6           -- unlearned-profession snapshots per character
C.MAX_LIST = 12             -- names shown per list in the card
C.RECIPE_CLASS = 9          -- item class "Recipe"
C.BAGS = { 0, 1, 2, 3, 4 }  -- backpack and the general bags (bag 5 is the reagent bag: no gear or tools there)
C.SLOTS = 19                -- equipment slots 1..19

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v and v ~= math.huge and v ~= -math.huge then return v end end
local function bool(v)
  if isSecret(v) then return nil end
  if v == true or v == 1 then return true end
  if v == false or v == 0 or v == nil then return false end
  return nil
end
C.isSecret, C.str, C.num, C.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
local function api(space, name)
  local t = rawget(_G, space)
  local f = type(t) == "table" and t[name] or nil
  if type(f) == "function" then return f end
end
local function glob(name) local f = rawget(_G, name); if type(f) == "function" then return f end end
-- the modern C_ function first, the classic global as a fallback
local function pick(space, name, global) return api(space, name) or glob(global or name) end
C.call, C.api, C.pick = call, api, pick

local db, me, char
local session = { combat = false, quietUntil = 0, scanToken = 0, trainerToken = 0, dropToken = 0, missing = {},
  lastUse = nil, lastTrain = nil, buys = {}, learned = {}, pendingSay = {}, pendingScan = false, hooks = {} }
C.session = session

local function clockNow() return num(call(glob("GetTime"))) or 0 end
local function now() return num(call(glob("time"))) or 0 end
C.clockNow, C.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffd08a3cCraftward:|r " .. msg) end end
C.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
C.plural = plural

function C.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return call(glob("InCombatLockdown")) == true
end
C.InCombat = inCombat
local function quiet() return clockNow() < (session.quietUntil or 0) end
C.Quiet = quiet
function C.StartLoginQuiet() session.quietUntil = clockNow() + C.LOGIN_QUIET end

local listeners = {}
function C.OnChange(fn) listeners[#listeners + 1] = fn end
local function changed(what) for _, fn in ipairs(listeners) do pcall(fn, what) end end
C.Changed = changed

-- A line for chat: held back during combat, dropped while paused.
local function note(line)
  if C.Paused() then return end
  if inCombat() then session.pendingSay[#session.pendingSay + 1] = line else say(line) end
end
C.Note = note

-- Text ------------------------------------------------------------------------------------------------------------------------------
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
C.trim = trim
-- Text typed by you or read from the game, shown in chat: a lone "|" would start an escape code.
function C.Plain(s) return (tostring(s or ""):gsub("|", "||")) end
-- Colour codes and links stripped: "|cffffd000Blacksmithing|r" -> "Blacksmithing".
function C.Strip(s)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
  return trim(s)
end
local function lower(s) s = str(s); return s and trim(s):lower() or nil end
C.lower = lower

-- "a", "a and b", "a, b and c"
function C.Join(list, word)
  word = word or "and"
  local n = #list
  if n == 0 then return "" end
  if n == 1 then return list[1] end
  return table.concat(list, ", ", 1, n - 1) .. " " .. word .. " " .. list[n]
end

-- The first max names, then "and N more".
function C.Some(list, max)
  max = max or C.MAX_LIST
  if #list <= max then return C.Join(list) end
  local out = {}
  for i = 1, max do out[i] = list[i] end
  return table.concat(out, ", ") .. " and " .. (#list - max) .. " more"
end

-- 123456 copper -> "12g 34s 56c" (nil -> "?")
function C.Money(c)
  c = num(c)
  if not c then return "?" end
  c = math.max(0, math.floor(c))
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "c" end
  return table.concat(out, " ")
end

-- Seconds -> "3d 4h", "2h 5m", "12m" (rounded down: never longer than the truth).
function C.Age(secs)
  secs = num(secs)
  if not secs then return "?" end
  secs = math.max(0, math.floor(secs))
  if secs >= 86400 then return math.floor(secs / 86400) .. "d " .. math.floor(secs / 3600) % 24 .. "h" end
  if secs >= 3600 then return math.floor(secs / 3600) .. "h " .. math.floor(secs / 60) % 60 .. "m" end
  return math.floor(secs / 60) .. "m"
end

local function stamp(t) t = num(t); return (date and t and date("%Y-%m-%d", t)) or "?" end
C.stamp = stamp

function C.IdFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("|Hitem:(%d+)") or s:match("^item:(%d+)"))
end
function C.SpellFromLink(link)
  local s = str(link)
  if not s then return nil end
  return tonumber(s:match("|Henchant:(%d+)") or s:match("|Hspell:(%d+)") or s:match("^enchant:(%d+)") or s:match("^spell:(%d+)"))
end

-- Characters ------------------------------------------------------------------------------------------------------------------------
function C.CharKey()
  local name = str(call(glob("UnitName"), "player"))
  local realm = str(call(glob("GetRealmName")))
  if not name or not realm then return nil end
  return name .. "-" .. realm
end
function C.ShortName(key) return (tostring(key or "?"):match("^([^%-]+)")) or "?" end
function C.RealmOf(key) return (tostring(key or ""):match("%-(.+)$")) end

-- Professions -----------------------------------------------------------------------------------------------------------------------
-- English names by skill line, for skill lines that come as numbers and for the skill-list fallback.
C.PROF_LINES = { [171] = "Alchemy", [164] = "Blacksmithing", [333] = "Enchanting", [202] = "Engineering", [182] = "Herbalism",
  [165] = "Leatherworking", [186] = "Mining", [393] = "Skinning", [197] = "Tailoring", [185] = "Cooking", [129] = "First Aid",
  [356] = "Fishing", [755] = "Jewelcrafting", [773] = "Inscription" }
C.PROF_ENGLISH = {}
for _, n in pairs(C.PROF_LINES) do C.PROF_ENGLISH[n:lower()] = true end
C.GATHERING = { herbalism = true, skinning = true, fishing = true }
-- Specialisations named in "Requires ..." lines (English client; the profession's own name is matched on any client).
C.SPECS = {
  blacksmithing = { "armorsmith", "weaponsmith", "master axesmith", "master hammersmith", "master swordsmith" },
  engineering = { "gnomish engineer", "goblin engineer" },
  leatherworking = { "dragonscale leatherworking", "elemental leatherworking", "tribal leatherworking" },
  tailoring = { "mooncloth tailoring", "shadoweave tailoring", "spellfire tailoring" },
}

local function skillLineName(line)
  line = num(line)
  if not line then return nil end
  local U = rawget(_G, "C_TradeSkillUI")
  local n = U and api("C_TradeSkillUI", "GetTradeSkillDisplayName") and str(call(U.GetTradeSkillDisplayName, line))
  return n or C.PROF_LINES[line]
end
C.SkillLineName = skillLineName

-- Your professions now: list of { name, key, rank (base, without gear or buffs), max, line }, or nil when the client did
-- not answer cleanly (a secret or unreadable row skips the whole read: missing is not gone).
function C.ReadProfessions()
  local out, seen, any = {}, {}, false
  local function add(name, rank, max, line)
    local key = lower(name)
    if not key or seen[key] then return end
    seen[key] = true
    out[#out + 1] = { name = trim(name), key = key, rank = rank, max = max, line = line }
  end
  -- 12.x: GetProfessions gives up to six indexes (some may be nil)
  local get, info = glob("GetProfessions"), glob("GetProfessionInfo")
  local fromProfs = false   -- GetProfessions answered with at least one profession
  if get and info then
    local okk, a, b, c, d, e, f6 = pcall(get)
    -- a failed call is an unreadable list, not an empty one (an empty one would count every profession as unlearned)
    if not okk then return nil end
    do
      for _, v in ipairs({ { a }, { b }, { c }, { d }, { e }, { f6 } }) do
        local idx = v[1]
        if isSecret(idx) then return nil end
        if num(idx) then
          local okp, name, _, rank, max, _, _, line = pcall(info, idx)
          if not okp or not str(name) then return nil end
          -- skillLevel is the base rank; the bonus from gear and buffs comes separately (skillModifier)
          add(name, num(rank), num(max), num(line))
          any = true
          fromProfs = true
        end
      end
    end
  end
  -- the skill list: a global on older clients, C_SkillInfo rows on 12.x. Professions sit under the "Professions" and
  -- "Secondary Skills" headers; English names are a fallback.
  local nlines = num(call(pick("C_SkillInfo", "GetNumSkillLines", "GetNumSkillLines")))
  local lineInfo = pick("C_SkillInfo", "GetSkillLineInfo", "GetSkillLineInfo")
  if nlines and lineInfo then
    local heads = { [lower(rawget(_G, "TRADE_SKILLS")) or "professions"] = true, [lower(rawget(_G, "SECONDARY_SKILLS")) or "secondary skills"] = true,
      professions = true, ["secondary skills"] = true }
    local under, collapsed = false, false
    for i = 1, math.min(nlines, 120) do
      local okr, name, isHeader, isExpanded, rank, _, _, max = pcall(lineInfo, i)
      if not okr then return nil end
      if type(name) == "table" and not isSecret(name) then
        local row = name
        name, isHeader, rank, max = row.name or row.skillName, row.isHeader, row.rank or row.skillRank, row.maxRank or row.skillMaxRank
        -- 12.x rows say isCollapsed; a row without either field is taken as open
        if isSecret(row.isCollapsed) or isSecret(row.isExpanded) then return nil end
        if row.isCollapsed ~= nil then isExpanded = not row.isCollapsed else isExpanded = row.isExpanded ~= false end
      end
      if isSecret(name) or isSecret(isHeader) then return nil end
      name = str(name)
      if name then
        local head = bool(isHeader) == true
        if head then
          under = heads[name:lower()] == true
          -- a collapsed profession header hides its rows: they are not gone
          if under and bool(isExpanded) == false then collapsed = true end
        elseif under or C.PROF_ENGLISH[name:lower()] then
          add(name, num(rank), num(max), nil)
          any = true
        end
      end
    end
    -- a collapsed header hides its rows: with no GetProfessions answer the read is unusable; with one, a profession
    -- under the closed header (First Aid, or anything GetProfessions does not list) may still be missing
    if collapsed then
      if not fromProfs then return nil end
      out.incomplete = true
    end
  end
  if not any and not (get and info) and not (nlines and lineInfo) then return nil end
  table.sort(out, function(x, y) return x.key < y.key end)
  return out
end

-- The profession shown in the open profession window: name, rank, max, or nil plus a reason ("linked": another player's
-- or the guild's list, which is not yours).
function C.OpenProfession()
  local U = rawget(_G, "C_TradeSkillUI")
  for _, f in ipairs({ { "C_TradeSkillUI", "IsTradeSkillLinked", "IsTradeSkillLinked" }, { "C_TradeSkillUI", "IsTradeSkillGuild", "IsTradeSkillGuild" },
    { "C_TradeSkillUI", "IsNPCCrafting", nil } }) do
    local fn = f[3] and pick(f[1], f[2], f[3]) or api(f[1], f[2])
    if fn then
      local v = call(fn)
      if isSecret(v) then return nil, "unreadable" end
      if v == true then return nil, "linked" end
    end
  end
  if U and api("C_TradeSkillUI", "GetBaseProfessionInfo") then
    local info = call(U.GetBaseProfessionInfo)
    if type(info) == "table" and str(info.professionName) then
      return trim(info.professionName), num(info.skillLevel), num(info.maxSkillLevel)
    end
  end
  local line = glob("GetTradeSkillLine")
  if line then
    local name, rank, max = call(line)
    if str(name) and name ~= "UNKNOWN" then return trim(name), num(rank), num(max) end
  end
  return nil, "unknown"
end

-- Recipes ---------------------------------------------------------------------------------------------------------------------------
-- A recipe: { n = name, s = spell/recipe ID or nil, o = output item ID or nil, r = { [itemID] = count }, c = true when seen on a
-- cooldown }. Key: "s<ID>" when the ID is known, else "n<lower-case name>".
local function recipeKey(spell, name)
  if num(spell) then return "s" .. math.floor(spell) end
  local n = lower(name)
  return n and ("n" .. n) or nil
end
C.RecipeKey = recipeKey

local function readModernRecipe(U, id)
  local info = call(U.GetRecipeInfo, id)
  if isSecret(info) or type(info) ~= "table" then return nil, true end
  if isSecret(info.learned) or isSecret(info.name) then return nil, true end
  if info.learned ~= true then return nil, false end
  local name = str(info.name)
  if not name then return nil, true end
  local rec = { n = name, s = id, r = {} }
  local sch = api("C_TradeSkillUI", "GetRecipeSchematic") and call(U.GetRecipeSchematic, id, false)
  local out = api("C_TradeSkillUI", "GetRecipeOutputItemData") and call(U.GetRecipeOutputItemData, id)
  if type(out) == "table" then rec.o = num(out.itemID) end
  if type(sch) == "table" then
    rec.o = rec.o or num(sch.outputItemID)
    local k = 0
    for _, slot in ipairs(type(sch.reagentSlotSchematics) == "table" and sch.reagentSlotSchematics or {}) do
      if k >= C.MAX_REAGENTS then break end
      if type(slot) == "table" and slot.required ~= false and type(slot.reagents) == "table" then
        local first = slot.reagents[1]
        local rid = type(first) == "table" and num(first.itemID)
        local n = num(slot.quantityRequired)
        if rid and n and n > 0 then rec.r[rid] = n; k = k + 1 end
      end
    end
  end
  if api("C_TradeSkillUI", "GetRecipeCooldown") then
    local cd = num((call(U.GetRecipeCooldown, id)))
    if cd and cd > 0 then rec.c = true end
  end
  local tools = {}
  if api("C_TradeSkillUI", "GetRecipeRequirements") then
    local reqs = call(U.GetRecipeRequirements, id)
    for _, q in ipairs(type(reqs) == "table" and reqs or {}) do
      if type(q) == "table" and str(q.name) then tools[#tools + 1] = trim(q.name) end
    end
  end
  return rec, false, tools
end

-- Reads the open profession window. Returns scan = { name, key, rank, max, recipes = { [key] = rec }, n, partial, tools }
-- or nil and a reason.
function C.ScanRecipes()
  local name, rank, max = C.OpenProfession()
  if not name then return nil, rank end
  local scan = { name = name, key = lower(name), rank = rank, max = max, recipes = {}, n = 0, partial = false, tools = {} }
  local toolSet = {}
  local function addTools(list)
    for _, t in ipairs(list or {}) do
      local k = t:lower()
      if not toolSet[k] and #scan.tools < C.MAX_TOOLS then toolSet[k] = true; scan.tools[#scan.tools + 1] = t end
    end
  end
  local function add(rec)
    local k = recipeKey(rec.s, rec.n)
    if not k or scan.recipes[k] then return end
    if scan.n >= C.MAX_RECIPES then scan.partial = true; return end
    scan.recipes[k] = rec
    scan.n = scan.n + 1
  end
  local U = rawget(_G, "C_TradeSkillUI")
  -- 12.x: while the list is still loading or switching, a read is not a read
  local ready, changing = api("C_TradeSkillUI", "IsTradeSkillReady"), api("C_TradeSkillUI", "IsDataSourceChanging")
  local rv, cv = ready and call(ready), changing and call(changing)
  if isSecret(rv) or rv == false or isSecret(cv) or cv == true then return nil, "loading" end
  local ids = U and api("C_TradeSkillUI", "GetAllRecipeIDs") and call(U.GetAllRecipeIDs)
  if type(ids) == "table" and api("C_TradeSkillUI", "GetRecipeInfo") then
    for _, id in ipairs(ids) do
      id = num(id)
      if not id then scan.partial = true
      else
        local rec, bad, tools = readModernRecipe(U, id)
        if bad then scan.partial = true end
        if rec then add(rec); addTools(tools) end
      end
    end
    -- no known recipe at all: the list has not arrived yet, so it must not replace the stored one
    if scan.n == 0 then scan.partial = true end
    return scan
  end
  -- classic list: headers, filters and collapsed headers hide recipes, so such a read only adds (partial)
  local numF, infoF = glob("GetNumTradeSkills"), glob("GetTradeSkillInfo")
  local n = num(call(numF))
  if not n or not infoF then return nil, "unknown" end
  for i = 1, math.min(n, C.MAX_RECIPES + 200) do
    local okr, rname, kind, _, expanded = pcall(infoF, i)
    if not okr or isSecret(rname) or isSecret(kind) then scan.partial = true
    else
      rname, kind = str(rname), str(kind)
      if kind == "header" or kind == "subheader" then
        if expanded == false or expanded == 0 then scan.partial = true end
      elseif rname then
        local rec = { n = rname, r = {} }
        rec.s = C.SpellFromLink(call(glob("GetTradeSkillRecipeLink"), i))
        rec.o = C.IdFromLink(call(glob("GetTradeSkillItemLink"), i))
        local nr = num(call(glob("GetTradeSkillNumReagents"), i)) or 0
        local k = 0
        for j = 1, math.min(nr, C.MAX_REAGENTS) do
          local rid = C.IdFromLink(call(glob("GetTradeSkillReagentItemLink"), i, j))
          local _, _, cnt = call(glob("GetTradeSkillReagentInfo"), i, j)
          cnt = num(cnt)
          if rid and cnt and cnt > 0 then rec.r[rid] = cnt; k = k + 1 end
        end
        local cd = num(call(glob("GetTradeSkillCooldown"), i))
        if cd and cd > 0 then rec.c = true end
        local t = { call(glob("GetTradeSkillTools"), i) }
        local tools = {}
        for j = 1, math.min(#t, 8), 2 do if str(t[j]) then tools[#tools + 1] = trim(t[j]) end end
        addTools(tools)
        add(rec)
      end
    end
  end
  -- search text or "have materials" filters hide recipes too
  local nameFilter = str(call(glob("GetTradeSkillItemNameFilter")))
  if nameFilter then scan.partial = true end
  local avail = rawget(_G, "TradeSkillFrameAvailableFilterCheckButton")
  if type(avail) == "table" and type(avail.GetChecked) == "function" and call(avail.GetChecked, avail) then scan.partial = true end
  local inv, sub = glob("GetTradeSkillInvSlotFilter"), glob("GetTradeSkillSubClassFilter")
  if inv and bool(call(inv, 0)) == false then scan.partial = true end
  if sub and bool(call(sub, 0)) == false then scan.partial = true end
  if scan.n == 0 then scan.partial = true end
  return scan
end

-- Storage -----------------------------------------------------------------------------------------------------------------------
local function charRec(key)
  key = key or session.key
  if not key or not db then return nil end
  local c = db.chars[key]
  if not c then
    c = { profs = {}, prov = {}, paid = {}, dropped = {} }
    db.chars[key] = c
  end
  return c
end
C.CharRec = charRec

-- Stores a scan: a full read replaces the recipe list, a partial read (filters, collapsed headers) only adds.
function C.StoreScan(scan)
  if not scan or not char then return false end
  local p = char.profs[scan.key]
  if not p then p = { recipes = {}, tools = {} }; char.profs[scan.key] = p end
  p.name = scan.name
  if scan.rank then p.rank = scan.rank end
  if scan.max then p.max = scan.max end
  if scan.partial and p.at then
    for k, r in pairs(scan.recipes) do
      local old = p.recipes[k]
      if old and old.c then r.c = true end
      p.recipes[k] = r
    end
    p.partial = p.partial or nil
  else
    -- cooldown recipes stay marked: a recipe that is ready reports no cooldown
    for k, r in pairs(scan.recipes) do local old = p.recipes[k]; if old and old.c then r.c = true end end
    p.recipes = scan.recipes
    p.partial = scan.partial or nil
  end
  local n = 0
  for _ in pairs(p.recipes) do n = n + 1 end
  p.n = n
  local seen, tools = {}, {}
  for _, t in ipairs(p.tools or {}) do if not seen[t:lower()] then seen[t:lower()] = true; tools[#tools + 1] = t end end
  for _, t in ipairs(scan.tools or {}) do if not seen[t:lower()] and #tools < C.MAX_TOOLS then seen[t:lower()] = true; tools[#tools + 1] = t end end
  p.tools = tools
  p.at = now()
  p.dropped = nil
  return true
end

-- Reads the open profession window once the list has settled. Not in combat: it runs when combat ends instead.
function C.ScanSoon()
  session.scanToken = session.scanToken + 1
  local tok = session.scanToken
  after(C.SCAN_WAIT, function()
    if tok ~= session.scanToken then return end
    C.ScanNow()
  end)
end

function C.ScanNow()
  if not char or C.Paused() or not session.tradeOpen then return false end
  if inCombat() then session.pendingScan = true; return false end
  local scan = C.ScanRecipes()
  if not scan then return false end
  local okk = C.StoreScan(scan)
  if okk then changed("scan") end
  return okk
end

-- Professions now (ranks, unlearned ones). A profession missing from one read is read again after a pause before it
-- counts as unlearned; any unreadable read is skipped.
function C.CheckProfessions()
  if not char then return end
  local list = C.ReadProfessions()
  if not list then return end
  local have = {}
  for _, p in ipairs(list) do
    have[p.key] = true
    local rec = char.profs[p.key]
    if not rec then rec = { name = p.name, recipes = {}, tools = {}, n = 0 }; char.profs[p.key] = rec end
    rec.name = p.name
    rec.rank, rec.max = p.rank or rec.rank, p.max or rec.max
    rec.line = p.line or rec.line
    rec.listed = true
    session.missing[p.key] = nil
  end
  char.profAt = now()
  -- a list with a closed header proves nothing about what is missing
  if list.incomplete then return end
  -- only a profession this list once showed can go missing from it (a window read alone proves nothing here)
  local missing = {}
  for key, rec in pairs(char.profs) do if not have[key] and rec.listed then missing[#missing + 1] = key end end
  if #missing == 0 then return end
  session.dropToken = session.dropToken + 1
  local tok = session.dropToken
  for _, k in ipairs(missing) do session.missing[k] = session.missing[k] or clockNow() end
  after(C.DROP_RECHECK, function()
    if tok ~= session.dropToken then return end
    C.ConfirmDropped()
  end)
end

function C.ConfirmDropped()
  if not char then return end
  local list = C.ReadProfessions()
  if not list or list.incomplete then return end
  local have = {}
  for _, p in ipairs(list) do have[p.key] = true end
  for key, since in pairs(session.missing) do
    if not have[key] and char.profs[key] and clockNow() - since >= C.DROP_RECHECK - 0.01 then C.MarkDropped(key) end
    session.missing[key] = nil
  end
end

-- Keeps what the profession had, so /cward dropped can list the recipes to find again.
function C.MarkDropped(key)
  local p = char and char.profs[key]
  if not p then return end
  local a = C.Audit(session.key, key, true)
  local fromItem = {}
  for _, e in ipairs(a and a.fromItem or {}) do fromItem[#fromItem + 1] = e.name end
  local snap = { name = p.name or key, key = key, at = now(), rank = p.rank, n = p.n or 0, recipes = {}, fromItem = fromItem }
  local names = {}
  for _, r in pairs(p.recipes or {}) do names[#names + 1] = r.n end
  table.sort(names)
  for i = 1, math.min(#names, C.MAX_RECIPES) do snap.recipes[i] = names[i] end
  table.insert(char.dropped, 1, snap)
  while #char.dropped > C.MAX_DROPPED do table.remove(char.dropped) end
  -- the sources of these recipes now live in the snapshot: freed, or the capped source list fills up for good
  for k, r in pairs(p.recipes or {}) do
    char.prov[k] = nil
    if r.s then char.prov["s" .. r.s] = nil end
    local nk = recipeKey(nil, r.n)
    if nk then char.prov[nk] = nil end
  end
  char.profs[key] = nil
  if not quiet() then
    note("you unlearned " .. C.Plain(snap.name) .. " (" .. plural(snap.n, "recipe") .. (#fromItem > 0 and (", " .. #fromItem .. " from recipe items") or "")
      .. "). /cward dropped lists them.")
  end
  changed("dropped")
end

-- Where recipes came from --------------------------------------------------------------------------------------------------------
local function itemClass(id)
  id = num(id)
  if not id then return nil end
  local f = pick("C_Item", "GetItemInfoInstant", "GetItemInfoInstant")
  if not f then return nil end
  local _, _, _, equipLoc, _, classID, subClassID = call(f, id)
  return num(classID), num(subClassID), str(equipLoc)
end
C.ItemClass = itemClass

local function itemName(id)
  id = num(id)
  if not id then return nil end
  local n = str(call(api("C_Item", "GetItemNameByID"), id))
  if not n then n = str((call(pick("C_Item", "GetItemInfo", "GetItemInfo"), id))) end
  return n
end
C.ItemName = itemName

-- sell price (copper) and bind type: nil while the item is still loading
local function itemSellBind(id)
  local f = pick("C_Item", "GetItemInfo", "GetItemInfo")
  if not f or not num(id) then return nil end
  local r = { call(f, id) }
  if not str(r[1]) then return nil end
  return num(r[11]), num(r[14])
end
C.ItemSellBind = itemSellBind

local function count(id, bank)
  id = num(id)
  if not id then return nil end
  local f = pick("C_Item", "GetItemCount", "GetItemCount")
  if not f then return nil end
  return num(call(f, id, bank and true or false))
end
C.Count = count

local function containerItemID(bag, slot)
  local id = num(call(api("C_Container", "GetContainerItemID"), bag, slot))
  if id then return id end
  return num(call(glob("GetContainerItemID"), bag, slot))
end
C.ContainerItemID = containerItemID

-- Post-hook: you used a bag item. A recipe item is remembered for a few seconds, until the "learned" event comes.
function C.OnUse(bag, slot)
  -- in combat (potions, food...) nothing is looked up: no recipe can be learned there
  if session.combat or not char or C.Paused() then return end
  local id = containerItemID(bag, slot)
  if not id then return end
  local cls = itemClass(id)
  if cls ~= C.RECIPE_CLASS then return end
  session.lastUse = { id = id, t = clockNow() }
end

-- Post-hook: you bought at a vendor. A recipe item's price counts once it is in the bags.
function C.OnBuy(index, qty)
  if not char or C.Paused() then return end
  index = num(index)
  if not index then return end
  local id = C.IdFromLink(call(glob("GetMerchantItemLink"), index)) or num(call(glob("GetMerchantItemID"), index))
  if not id or itemClass(id) ~= C.RECIPE_CLASS then return end
  local price, stack, ext
  local mi = api("C_MerchantFrame", "GetItemInfo")
  if mi then
    local info = call(mi, index)
    if type(info) == "table" then price, stack, ext = num(info.price), num(info.stackCount), bool(info.hasExtendedCost) end
  else
    local r = { call(glob("GetMerchantItemInfo"), index) }
    price, stack, ext = num(r[3]), num(r[4]), bool(r[8])
  end
  local before = count(id)
  if before == nil then return end
  session.buys[#session.buys + 1] = { id = id, price = price, per = (stack and stack > 0) and stack or 1, ext = ext, before = before, t = clockNow() }
end

-- Bags settled: a pending purchase counts only if the item really arrived.
function C.CheckBuys()
  if #session.buys == 0 or not char then return end
  local keep = {}
  for _, b in ipairs(session.buys) do
    local c = count(b.id)
    if c and c > b.before then
      local e = { at = now() }
      if b.price and b.price > 0 then e.p = math.floor(b.price / b.per) end
      if b.ext then e.ext = true end
      char.paid[b.id] = e
    elseif clockNow() - b.t < C.BUY_WINDOW then
      keep[#keep + 1] = b
    end
  end
  session.buys = keep
end

-- Post-hook: you bought a service at a trainer. Read right away: the list redraws afterwards.
function C.OnTrainerBuy(index)
  if not char or C.Paused() then return end
  index = num(index)
  if not index or call(glob("IsTradeskillTrainer")) ~= true then return end
  local name = str((call(glob("GetTrainerServiceInfo"), index)))
  if not name then return end
  local cost = num((call(glob("GetTrainerServiceCost"), index)))
  session.lastTrain = { name = trim(name), cost = cost, t = clockNow() }
end

-- A trainer window: every recipe it lists is remembered for its profession, with the price.
function C.ReadTrainer()
  if not db or C.Paused() then return false end
  local isTS = call(glob("IsTradeskillTrainer"))
  if isTS ~= true then return false end
  local n = num(call(glob("GetNumTrainerServices")))
  if not n then return false end
  local got = 0
  for i = 1, math.min(n, C.MAX_TRAINER) do
    local name, _, kind = call(glob("GetTrainerServiceInfo"), i)
    name, kind = str(name), str(kind)
    if name and kind ~= "header" then
      local line = call(glob("GetTrainerServiceSkillLine"), i)
      local prof = str(line) or skillLineName(line)
      local key = lower(prof)
      if key then
        local t = db.trainers[key]
        if not t then t = { n = 0, r = {} }; db.trainers[key] = t end
        local rk = lower(name)
        if t.r[rk] ~= nil or t.n < C.MAX_TRAINER then
          if t.r[rk] == nil then t.n = t.n + 1 end
          local cost = num((call(glob("GetTrainerServiceCost"), i)))
          t.r[rk] = cost or num(t.r[rk]) or -1     -- -1: listed, price not read
        end
        got = got + 1
      end
    end
  end
  if got > 0 then changed("trainer") end
  return got > 0
end

function C.TrainerSoon()
  session.trainerToken = session.trainerToken + 1
  local tok = session.trainerToken
  after(C.TRAINER_WAIT, function() if tok == session.trainerToken then C.ReadTrainer() end end)
end

-- Does this recipe item name the recipe? "Plans: Thorium Belt" teaches "Thorium Belt". nil name: no evidence.
function C.ItemTeaches(id, recipeLower)
  local n = lower(itemName(id))
  return n ~= nil and recipeLower ~= nil and n:find(recipeLower, 1, true) ~= nil
end

-- A recipe was learned (NEW_RECIPE_LEARNED with its ID, or the system line with its name).
function C.OnLearned(spell, name)
  if not char or C.Paused() then return end
  spell = num(spell)
  name = str(name)
  if not name and spell then
    local U = rawget(_G, "C_TradeSkillUI")
    local info = U and api("C_TradeSkillUI", "GetRecipeInfo") and call(U.GetRecipeInfo, spell)
    name = type(info) == "table" and str(info.name) or nil
    name = name or str(call(api("C_Spell", "GetSpellName"), spell))
  end
  if not spell and not name then return end
  -- the 12.x event and the classic chat line can both come for one recipe
  local nk = lower(name)
  local t = clockNow()
  if nk and session.learned[nk] and t - session.learned[nk] < 3 then return end
  if nk then session.learned[nk] = t end
  if quiet() then return end
  -- a source needs the timing and the name: the trainer service bought, or the recipe item used, must name this recipe
  -- (a recipe item that failed to teach, then a trainer buy, must not turn the trainer recipe into an item recipe)
  if not nk then return end
  local e
  local u, tr = session.lastUse, session.lastTrain
  if tr and t - tr.t >= 0 and t - tr.t <= C.TRAIN_WINDOW and lower(tr.name) == nk then
    e = { k = "trainer", p = tr.cost, at = now() }
    session.lastTrain = nil
  elseif u and t - u.t >= 0 and t - u.t <= C.LEARN_WINDOW and C.ItemTeaches(u.id, nk) then
    e = { k = "item", item = u.id, at = now() }
    local paid = char.paid[u.id]
    if paid then e.p, e.ext = paid.p, paid.ext end
    session.lastUse = nil
  end
  if not e then return end
  C.SetProv(spell, name, e)
  changed("learned")
end

function C.SetProv(spell, name, e)
  local n = 0
  for _ in pairs(char.prov) do n = n + 1 end
  if n >= C.MAX_PROV then return end
  local k1, k2 = spell and recipeKey(spell), name and recipeKey(nil, name)
  if k1 then char.prov[k1] = e end
  if k2 then char.prov[k2] = e end
end

function C.ProvOf(c, key, rec)
  if not c or type(c.prov) ~= "table" then return nil end
  return c.prov[key] or (rec and rec.s and c.prov["s" .. rec.s]) or (rec and rec.n and c.prov[recipeKey(nil, rec.n)])
end

-- Gear and tools -----------------------------------------------------------------------------------------------------------------
-- "Requires Engineering (225)" / "Requires Gnomish Engineer": patterns from the client's own format strings.
local function formatPattern(fmt)
  fmt = str(fmt)
  if not fmt then return nil end
  -- "%1$s" (numbered arguments in some locales) becomes "%s" first
  local p = fmt:gsub("%%%d%$s", "%%s"):gsub("%%%d%$d", "%%d")
  p = p:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "%%d+")
  return "^" .. p .. "$"
end
C.FormatPattern = formatPattern

function C.RequirePatterns()
  local out = {}
  for _, g in ipairs({ "ITEM_MIN_SKILL", "ITEM_REQ_SKILL" }) do
    local p = formatPattern(rawget(_G, g))
    if p then out[#out + 1] = p end
  end
  if #out == 0 then out = { "^Requires (.+) %(%d+%)$", "^Requires (.+)$" } end
  return out
end

-- Does this "Requires ..." skill name belong to the profession?
function C.SkillMatches(skill, profKey)
  skill = lower(C.Strip(skill))
  if not skill or not profKey then return false end
  if skill == profKey or skill:find(profKey, 1, true) then return true end
  for _, s in ipairs(C.SPECS[profKey] or {}) do if skill == s or skill:find(s, 1, true) then return true end end
  return false
end

-- Tooltip lines of an item (equipped: slot; bag: bag, slot). nil: not readable on this client or still loading.
local function tipLines(bag, slot)
  local T = rawget(_G, "C_TooltipInfo")
  if type(T) ~= "table" then return nil end
  local data
  if bag == nil then data = call(T.GetInventoryItem, "player", slot) else data = call(T.GetBagItem, bag, slot) end
  if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
  local out = {}
  for _, l in ipairs(data.lines) do
    if type(l) == "table" then
      if isSecret(l.leftText) then return nil end
      if str(l.leftText) then out[#out + 1] = l.leftText end
    end
  end
  return out
end
C.TipLines = tipLines

-- Items you have on or in your bags that name the profession in a "Requires" line.
-- Returns { list = { { name, where } }, unknown = n, checked = bool }.
function C.GearTies(profKey)
  local res = { list = {}, unknown = 0, checked = rawget(_G, "C_TooltipInfo") ~= nil }
  if not res.checked then return res end
  local pats = C.RequirePatterns()
  local function check(lines, id, where)
    if not lines then res.unknown = res.unknown + 1; return end
    for i = 2, #lines do
      local line = C.Strip(lines[i])
      for _, p in ipairs(pats) do
        local skill = line and line:match(p)
        if skill and C.SkillMatches(skill, profKey) then
          res.list[#res.list + 1] = { name = itemName(id) or ("item " .. id), where = where, id = id }
          return
        end
      end
    end
  end
  for slot = 1, C.SLOTS do
    local id = num(call(glob("GetInventoryItemID"), "player", slot))
    if id then check(tipLines(nil, slot), id, "equipped") end
  end
  for _, bag in ipairs(C.BAGS) do
    local nslots = num(call(pick("C_Container", "GetContainerNumSlots", "GetContainerNumSlots"), bag)) or 0
    for s = 1, math.min(nslots, 40) do
      local id = containerItemID(bag, s)
      if id then
        local cls = itemClass(id)
        -- only things that can carry a skill requirement: gear, tools, recipes are skipped (a recipe "requires" by design)
        if cls ~= C.RECIPE_CLASS and cls ~= 7 then check(tipLines(bag, s), id, "bags") end
      end
    end
  end
  return res
end

-- Tools the profession's recipes ask for that sit in your bags (Blacksmith Hammer, Arclight Spanner...), and that none of
-- your other professions asks for.
function C.ToolsInBags(c, profKey)
  local p = c and c.profs[profKey]
  local out = {}
  if not p then return out end
  local others = {}
  for k, q in pairs(c.profs) do
    if k ~= profKey then for _, t in ipairs(q.tools or {}) do others[t:lower()] = true end end
  end
  local want = {}
  for _, t in ipairs(p.tools or {}) do if not others[t:lower()] then want[t:lower()] = t end end
  local seen = {}
  for _, bag in ipairs(C.BAGS) do
    local nslots = num(call(pick("C_Container", "GetContainerNumSlots", "GetContainerNumSlots"), bag)) or 0
    for s = 1, math.min(nslots, 40) do
      local id = containerItemID(bag, s)
      local n = id and lower(itemName(id))
      if n and want[n] and not seen[n] then seen[n] = true; out[#out + 1] = want[n] end
    end
  end
  table.sort(out)
  return out
end

-- Class rules -------------------------------------------------------------------------------------------------------------------
-- Weapon subclasses by class (classic proficiencies; Forever may differ: an unknown class allows everything).
C.WEAPONS = {
  WARRIOR = { 0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18 }, PALADIN = { 0, 1, 4, 5, 6, 7, 8 },
  HUNTER = { 0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18 }, ROGUE = { 2, 3, 4, 7, 13, 15, 16, 18 },
  PRIEST = { 4, 10, 15, 19 }, SHAMAN = { 0, 1, 4, 5, 10, 13, 15 }, MAGE = { 7, 10, 15, 19 }, WARLOCK = { 7, 10, 15, 19 },
  DRUID = { 4, 5, 10, 13, 15 },
}
for cls, list in pairs(C.WEAPONS) do local set = {}; for _, s in ipairs(list) do set[s] = true end; C.WEAPONS[cls] = set end
C.RELIC = { [7] = "PALADIN", [8] = "DRUID", [9] = "SHAMAN" }

-- Can this class (and level) use an item of this class/subclass? true, false, or nil (unknown -> callers allow).
function C.CanUse(classFile, level, classID, subClassID)
  if not classID or not subClassID then return nil end
  if classID == 2 then
    if subClassID == 14 or subClassID == 20 then return true end
    local set = classFile and C.WEAPONS[classFile]
    if not set then return nil end
    return set[subClassID] == true
  elseif classID == 4 then
    if subClassID == 0 or subClassID == 1 then return true end
    if not classFile or not C.WEAPONS[classFile] then return nil end
    local high = (level == nil) or level >= 40
    if subClassID == 2 then return classFile ~= "MAGE" and classFile ~= "PRIEST" and classFile ~= "WARLOCK" end
    if subClassID == 3 then
      if classFile == "WARRIOR" or classFile == "PALADIN" then return true end
      if classFile == "HUNTER" or classFile == "SHAMAN" then return high end
      return false
    end
    if subClassID == 4 then return (classFile == "WARRIOR" or classFile == "PALADIN") and high end
    if subClassID == 6 then return classFile == "WARRIOR" or classFile == "PALADIN" or classFile == "SHAMAN" end
    if C.RELIC[subClassID] then return C.RELIC[subClassID] == classFile end
    return nil
  end
  return nil
end

-- What the profession makes, by kind. wear: gear this class can use; wearBoP: of those, bind on pickup.
function C.Makes(p, classFile, level)
  local m = { wear = 0, wearBoP = 0, bindUnknown = 0, notYours = 0, consumables = 0, bags = 0, materials = 0, enchants = 0, other = 0, unknown = 0 }
  for _, r in pairs(p and p.recipes or {}) do
    if not r.o then m.enchants = m.enchants + 1
    else
      local cls, sub = itemClass(r.o)
      if not cls then m.unknown = m.unknown + 1
      elseif cls == 2 or cls == 4 then
        local can = C.CanUse(classFile, level, cls, sub)
        if can == false then m.notYours = m.notYours + 1
        else
          m.wear = m.wear + 1
          local _, bind = itemSellBind(r.o)
          if bind == nil then m.bindUnknown = m.bindUnknown + 1 elseif bind == 1 then m.wearBoP = m.wearBoP + 1 end
        end
      elseif cls == 0 then m.consumables = m.consumables + 1
      elseif cls == 1 then m.bags = m.bags + 1
      elseif cls == 7 then m.materials = m.materials + 1
      else m.other = m.other + 1 end
    end
  end
  return m
end

-- The audit --------------------------------------------------------------------------------------------------------------------
local function sameRealmFaction(a, b)
  if C.RealmOf(a) ~= C.RealmOf(b) then return false end
  -- an unknown faction is not the same faction: such a character could not take over the recipes
  local ca, cb = db.chars[a], db.chars[b]
  return ca ~= nil and cb ~= nil and ca.faction ~= nil and ca.faction == cb.faction
end

-- Everything you would lose with this profession. key: character key; profKey: lower-case profession name.
-- light: skip the bag, gear and alt parts (used when a profession is being archived).
function C.Audit(key, profKey, light)
  local c = db and db.chars[key]
  local p = c and c.profs[profKey]
  if not p then return nil end
  local a = { key = key, prof = profKey, name = p.name or profKey, rank = p.rank, max = p.max, at = p.at, n = p.n or 0,
    partial = p.partial, scanned = p.at ~= nil, gathering = C.GATHERING[profKey] == true,
    fromItem = {}, trainer = 0, trainerCost = 0, trainerCostKnown = 0, unseen = 0, unique = 0, uniqueNames = {}, cds = {},
    mine = key == session.key }
  local tr = db.trainers[profKey] and db.trainers[profKey].r
  local recs = {}
  for k, r in pairs(p.recipes or {}) do recs[#recs + 1] = { k = k, r = r } end
  table.sort(recs, function(x, y) return (x.r.n or "") < (y.r.n or "") end)
  for _, e in ipairs(recs) do
    local r = e.r
    local prov = C.ProvOf(c, e.k, r)
    local tcost = tr and tr[lower(r.n) or ""]
    if prov and prov.k == "item" then
      a.fromItem[#a.fromItem + 1] = { name = r.n, item = prov.item, paid = prov.p, ext = prov.ext }
    elseif (prov and prov.k == "trainer") or tcost ~= nil then
      a.trainer = a.trainer + 1
      local cost = (prov and prov.k == "trainer" and num(prov.p)) or (type(tcost) == "number" and tcost >= 0 and tcost) or nil
      if cost then a.trainerCost = a.trainerCost + cost; a.trainerCostKnown = a.trainerCostKnown + 1 end
    else
      a.unseen = a.unseen + 1
    end
    if r.c then a.cds[#a.cds + 1] = r.n end
  end
  a.paidTotal, a.paidKnown = 0, 0
  for _, f in ipairs(a.fromItem) do if f.paid then a.paidTotal = a.paidTotal + f.paid; a.paidKnown = a.paidKnown + 1 end end
  if light then return a end
  -- recipes no other character of yours (same realm and faction) knows
  local alts = {}
  for k2, c2 in pairs(db.chars) do
    if k2 ~= key and sameRealmFaction(key, k2) and type(c2.profs) == "table" then alts[#alts + 1] = { key = k2, c = c2 } end
  end
  table.sort(alts, function(x, y) return x.key < y.key end)
  a.altCount = #alts
  a.altsWith = {}
  for _, alt in ipairs(alts) do
    local q = alt.c.profs[profKey]
    -- alt data is only as fresh as that character's last read: say how old it is
    if q then
      local age = num(q.at) and ("read " .. C.Age(now() - q.at) .. " ago") or "recipes not read"
      a.altsWith[#a.altsWith + 1] = C.ShortName(alt.key) .. (q.rank and (" " .. q.rank) or "") .. " (" .. age .. ")"
    end
  end
  for _, e in ipairs(recs) do
    local known = false
    for _, alt in ipairs(alts) do
      for _, q in pairs(alt.c.profs) do
        local qr = q.recipes or {}
        if qr[e.k] or (e.r.s and qr["s" .. e.r.s]) or qr[recipeKey(nil, e.r.n) or ""] then known = true; break end
      end
      if known then break end
    end
    if not known then a.unique = a.unique + 1; a.uniqueNames[#a.uniqueNames + 1] = e.r.n end
  end
  if a.mine and inCombat() then
    a.combat = true          -- no bag, bank or tooltip reads in combat
  elseif a.mine then
    local classFile = str((select(2, call(glob("UnitClass"), "player"))))
    local level = num(call(glob("UnitLevel"), "player"))
    a.makes = C.Makes(p, classFile, level)
    a.gear = C.GearTies(profKey)
    a.tools = C.ToolsInBags(c, profKey)
    a.mats = C.OnlyMats(c, key, profKey, alts)
  end
  return a
end

-- Materials in your bags and bank that only this profession of yours uses: a material that another profession of yours, or
-- any profession of a same-realm, same-faction alt, also uses keeps its use and is left out. othersUnread: your other
-- crafting professions whose recipes were never read (their materials are not known yet).
function C.OnlyMats(c, key, profKey, alts)
  local res = { list = {}, value = 0, valueUnknown = 0, unknown = 0, othersUnread = 0 }
  local p = c.profs[profKey]
  local others = {}
  local function uses(q) for _, r in pairs(q.recipes or {}) do for id in pairs(r.r or {}) do others[id] = true end end end
  for k, q in pairs(c.profs) do
    if k ~= profKey then
      uses(q)
      if not q.at and not C.GATHERING[k] then res.othersUnread = res.othersUnread + 1 end
    end
  end
  for _, alt in ipairs(alts or {}) do for _, q in pairs(alt.c.profs or {}) do uses(q) end end
  local ids = {}
  for _, r in pairs(p.recipes or {}) do
    for id in pairs(r.r or {}) do if not others[id] then ids[id] = true end end
  end
  local sorted = {}
  for id in pairs(ids) do sorted[#sorted + 1] = id end
  table.sort(sorted)
  for _, id in ipairs(sorted) do
    local n = count(id, true)
    if n == nil then res.unknown = res.unknown + 1
    elseif n > 0 then
      local e = { id = id, name = itemName(id) or ("item " .. id), n = n }
      local sell = itemSellBind(id)
      if sell == nil then res.valueUnknown = res.valueUnknown + 1 else e.value = sell * n; res.value = res.value + e.value end
      res.list[#res.list + 1] = e
    end
  end
  table.sort(res.list, function(x, y) if (x.value or 0) ~= (y.value or 0) then return (x.value or 0) > (y.value or 0) end return x.name < y.name end)
  return res
end

-- The audit as text lines (plain; the window adds colour).
function C.AuditLines(a)
  local out = {}
  if not a then return { "nothing known about this profession yet." } end
  local head = a.name .. (a.rank and (" " .. a.rank .. (a.max and ("/" .. a.max) or "")) or "")
  if a.key ~= session.key then head = head .. " on " .. C.ShortName(a.key) end
  out[#out + 1] = head
  if not a.scanned or a.n == 0 then
    if a.gathering then out[#out + 1] = "A gathering skill: no recipes to lose, only the skill level."
    else out[#out + 1] = "Recipes not read yet: open the " .. a.name .. " window once" .. (a.mine and "" or (" on " .. C.ShortName(a.key))) .. "." end
  else
    local age = a.at and (now() - a.at) or nil
    out[#out + 1] = plural(a.n, "recipe") .. " known" .. (age and (" (read " .. C.Age(age) .. " ago)") or "")
      .. (a.partial and "; the last read was filtered, so a few may be missing" or "") .. "."
    if #a.fromItem > 0 then
      local paid = a.paidKnown > 0 and ("; you paid a vendor " .. C.Money(a.paidTotal) .. " for " .. plural(a.paidKnown, "of them", "of them")) or ""
      out[#out + 1] = plural(#a.fromItem, "recipe") .. " came from recipe items: you would have to find or buy them again" .. paid .. "."
      local names = {}
      for _, f in ipairs(a.fromItem) do names[#names + 1] = f.name .. (f.paid and (" (" .. C.Money(f.paid) .. ")") or (f.ext and " (bought with tokens)" or "")) end
      out[#out + 1] = "  " .. C.Some(names)
    end
    if a.trainer > 0 then
      local cost = a.trainerCostKnown > 0 and (", about " .. C.Money(a.trainerCost) .. " for the " .. a.trainerCostKnown .. " with a price seen") or ""
      out[#out + 1] = plural(a.trainer, "recipe") .. " a trainer teaches" .. cost .. ", once your skill is back up."
    end
    if a.unseen > 0 then
      out[#out + 1] = plural(a.unseen, "recipe") .. " not seen at a trainer yet and not seen learned from an item (they may come from items, quests or reputation)."
    end
    if a.altCount then
      if a.altCount == 0 then
        out[#out + 1] = "No other character of yours on this realm seen yet: log in on them once to compare recipes."
      elseif a.unique > 0 then
        out[#out + 1] = (a.unique == a.n and "None of your other characters knows any of these recipes"
          or ("None of your other characters knows " .. a.unique .. " of them")) .. " (as far as Craftward has read their lists)."
      else
        out[#out + 1] = "Each of these recipes is also known by another character of yours."
      end
      if #a.altsWith > 0 then out[#out + 1] = "Your characters with " .. a.name .. ": " .. C.Join(a.altsWith) .. "." end
    end
    if #a.cds > 0 then out[#out + 1] = "Cooldown recipes: " .. C.Some(a.cds) .. "." end
  end
  if a.combat then out[#out + 1] = "Gear, tools and materials: checked after combat." end
  if a.mine and not a.combat then
    local g = a.gear
    if g and g.checked then
      if #g.list > 0 then
        local names = {}
        for _, e in ipairs(g.list) do names[#names + 1] = e.name .. " (" .. e.where .. ")" end
        out[#out + 1] = "Gear that needs " .. a.name .. ": " .. C.Some(names)
          .. (g.unknown > 0 and ("; " .. plural(g.unknown, "more item") .. " could not be read yet") or "") .. "."
      elseif g.unknown > 0 then
        out[#out + 1] = "Gear: none found, but " .. plural(g.unknown, "item") .. " could not be read yet."
      else
        out[#out + 1] = "Gear: nothing you wear or carry needs " .. a.name .. "."
      end
    elseif g then
      out[#out + 1] = "Gear: not checked on this client."
    end
    if a.tools and #a.tools > 0 then out[#out + 1] = "Tools in your bags only " .. a.name .. " uses: " .. C.Some(a.tools) .. "." end
    local m = a.mats
    if m and (#m.list > 0 or m.unknown > 0) then
      local names = {}
      for _, e in ipairs(m.list) do names[#names + 1] = e.n .. " " .. e.name end
      if #names > 0 then
        local val = m.valueUnknown > 0 and (m.value > 0 and ("at least " .. C.Money(m.value)) or "unknown") or C.Money(m.value)
        out[#out + 1] = "Materials (bags and bank) only " .. a.name .. " uses here, vendor value " .. val .. ": " .. C.Some(names, 8) .. "."
        if (m.othersUnread or 0) > 0 then
          out[#out + 1] = "  " .. plural(m.othersUnread, "other profession") .. " of yours not read yet: some of these may be used there too."
        end
      end
      if m.unknown > 0 then out[#out + 1] = plural(m.unknown, "material") .. " could not be counted." end
    end
    local k = a.makes
    if k and a.n > 0 then
      local parts = {}
      if k.wear > 0 then
        parts[#parts + 1] = plural(k.wear, "item") .. " you can wear or wield" .. (k.wearBoP > 0 and (" (" .. k.wearBoP .. " bind on pickup)") or "")
      end
      if k.notYours > 0 then parts[#parts + 1] = k.notYours .. " your class cannot use" end
      if k.consumables > 0 then parts[#parts + 1] = plural(k.consumables, "consumable") end
      if k.enchants > 0 then parts[#parts + 1] = plural(k.enchants, "recipe") .. " that make no item (enchants and the like)" end
      if k.bags > 0 then parts[#parts + 1] = plural(k.bags, "bag") end
      if k.materials > 0 then parts[#parts + 1] = plural(k.materials, "material") end
      if k.other > 0 then parts[#parts + 1] = k.other .. " other" end
      if k.unknown > 0 then parts[#parts + 1] = k.unknown .. " not loaded yet" end
      if #parts > 0 then out[#out + 1] = "What it makes: " .. C.Join(parts) .. "." end
    end
  end
  return out
end

-- A made-up audit for /cward test (nothing is stored).
function C.SampleAudit()
  return { key = session.key, prof = "blacksmithing", name = "Blacksmithing", rank = 262, max = 300, at = now() - 7200, n = 87, scanned = true,
    mine = true, sample = true, fromItem = { { name = "Lionheart Helm", paid = 1500000 }, { name = "Thorium Belt" }, { name = "Dark Iron Pulverizer", ext = true } },
    paidTotal = 1500000, paidKnown = 1, trainer = 70, trainerCost = 380000, trainerCostKnown = 64, unseen = 14, unique = 12, altCount = 2,
    altsWith = { "Ann 150" }, cds = {}, gear = { checked = true, unknown = 0, list = { { name = "Ornate Mithril Helm", where = "bags" } } },
    tools = { "Blacksmith Hammer" }, mats = { list = { { name = "Thorium Bar", n = 40, value = 24000 } }, value = 24000, valueUnknown = 0, unknown = 0 },
    makes = { wear = 31, wearBoP = 6, bindUnknown = 0, notYours = 22, consumables = 9, bags = 0, materials = 5, enchants = 0, other = 0, unknown = 0 } }
end

-- The unlearn popup -------------------------------------------------------------------------------------------------------------
-- Which of your professions a popup names (its text argument, or a skill line ID).
function C.ProfFromPopup(text, data)
  if not char then return nil end
  local t = lower(C.Strip(text))
  if t then
    if char.profs[t] then return t end
    for k, p in pairs(char.profs) do
      if t:find(k, 1, true) or (p.name and t:find(p.name:lower(), 1, true)) then return k end
    end
  end
  local line = num(data)
  if line then
    for k, p in pairs(char.profs) do if p.line == line then return k end end
    local n = lower(skillLineName(line))
    if n and char.profs[n] then return n end
  end
  return nil
end

-- Post-hook on StaticPopup_Show: an unlearn popup gets a card next to it. The popup itself is never touched.
function C.OnPopup(which, text, _, data)
  -- only the game's profession unlearn popup: other popups (pet or talent unlearns...) carry names and numbers of their
  -- own that can look like a profession or a skill line
  if str(which) ~= "UNLEARN_SKILL" then return end
  if not char or C.Paused() then return end
  local prof = C.ProfFromPopup(text, data)
  if inCombat() then
    say("before you accept: /cward " .. (prof and C.Plain(char.profs[prof].name or prof) or "<profession>") .. " lists what you would lose.")
    return
  end
  if not db.opts.card then return end
  if C.ShowCard then C.ShowCard(prof, which, C.Strip(text)) end
end

-- Hooks -------------------------------------------------------------------------------------------------------------------------
-- Post-hooks only: they note what you did, they never press anything. Each is placed once.
function C.InstallHooks()
  if type(hooksecurefunc) ~= "function" then return end
  local h = session.hooks
  local function hookG(key, name, fn)
    if h[key] or type(rawget(_G, name)) ~= "function" then return end
    h[key] = pcall(hooksecurefunc, name, fn)
  end
  local function hookT(key, space, name, fn)
    local t = rawget(_G, space)
    if h[key] or type(t) ~= "table" or type(t[name]) ~= "function" then return end
    h[key] = pcall(hooksecurefunc, t, name, fn)
  end
  hookT("use", "C_Container", "UseContainerItem", function(bag, slot) pcall(C.OnUse, bag, slot) end)
  hookG("useG", "UseContainerItem", function(bag, slot) pcall(C.OnUse, bag, slot) end)
  hookG("buy", "BuyMerchantItem", function(index, qty) pcall(C.OnBuy, index, qty) end)
  hookG("train", "BuyTrainerService", function(index) pcall(C.OnTrainerBuy, index) end)
  hookG("popup", "StaticPopup_Show", function(which, text, text2, data) pcall(C.OnPopup, which, text, text2, data) end)
end

-- Saved data --------------------------------------------------------------------------------------------------------------------
C.DEFAULTS = { card = true }

local function sanitizeRecipes(t)
  local out, n = {}, 0
  if type(t) ~= "table" then return out, 0 end
  for k, r in pairs(t) do
    if n >= C.MAX_RECIPES then break end
    if type(k) == "string" and (k:match("^s%d+$") or k:match("^n.+")) and type(r) == "table" and type(r.n) == "string" and r.n ~= "" then
      local e = { n = r.n, s = num(r.s), o = num(r.o), c = r.c == true or nil, r = {} }
      local m = 0
      if type(r.r) == "table" then
        for id, c in pairs(r.r) do
          if m >= C.MAX_REAGENTS then break end
          if num(id) and num(c) and c > 0 then e.r[id] = c; m = m + 1 end
        end
      end
      out[k] = e
      n = n + 1
    end
  end
  return out, n
end
C.SanitizeRecipes = sanitizeRecipes

local function sanitizeProf(p)
  if type(p) ~= "table" then return nil end
  local q = { name = type(p.name) == "string" and p.name or nil, rank = num(p.rank), max = num(p.max), line = num(p.line),
    at = num(p.at), partial = p.partial == true or nil, listed = p.listed == true or nil }
  q.recipes, q.n = sanitizeRecipes(p.recipes)
  q.tools = {}
  if type(p.tools) == "table" then
    for _, t in ipairs(p.tools) do if type(t) == "string" and t ~= "" and #q.tools < C.MAX_TOOLS then q.tools[#q.tools + 1] = t end end
  end
  return q
end

function C.Init()
  CraftwardDB = type(CraftwardDB) == "table" and CraftwardDB or {}
  db = CraftwardDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(C.DEFAULTS) do if type(db.opts[k]) ~= type(v) then db.opts[k] = v end end
  db.trainers = type(db.trainers) == "table" and db.trainers or {}
  for k, t in pairs(db.trainers) do
    if type(k) ~= "string" or type(t) ~= "table" then db.trainers[k] = nil
    else
      local r, n = {}, 0
      for rk, cost in pairs(type(t.r) == "table" and t.r or {}) do
        if n >= C.MAX_TRAINER then break end
        if type(rk) == "string" and rk ~= "" and num(cost) then r[rk] = cost; n = n + 1 end
      end
      db.trainers[k] = { n = n, r = r }
    end
  end
  db.chars = type(db.chars) == "table" and db.chars or {}
  local keys = {}
  for key, c in pairs(db.chars) do
    if type(key) ~= "string" or not key:find("-", 1, true) or type(c) ~= "table" then db.chars[key] = nil
    else
      local profs = {}
      for pk, p in pairs(type(c.profs) == "table" and c.profs or {}) do
        local q = type(pk) == "string" and sanitizeProf(p)
        if q then profs[pk] = q end
      end
      c.profs = profs
      local prov, n = {}, 0
      for k, e in pairs(type(c.prov) == "table" and c.prov or {}) do
        if n >= C.MAX_PROV then break end
        if type(k) == "string" and type(e) == "table" and (e.k == "item" or e.k == "trainer") then
          prov[k] = { k = e.k, item = num(e.item), p = num(e.p), ext = e.ext == true or nil, at = num(e.at) }
          n = n + 1
        end
      end
      c.prov = prov
      local paid, m = {}, 0
      for id, e in pairs(type(c.paid) == "table" and c.paid or {}) do
        if m >= C.MAX_PAID then break end
        if num(id) and type(e) == "table" then paid[id] = { p = num(e.p), ext = e.ext == true or nil, at = num(e.at) }; m = m + 1 end
      end
      c.paid = paid
      local dropped = {}
      for _, d in ipairs(type(c.dropped) == "table" and c.dropped or {}) do
        if #dropped >= C.MAX_DROPPED then break end
        if type(d) == "table" and type(d.name) == "string" then
          local e = { name = d.name, key = type(d.key) == "string" and d.key or d.name:lower(), at = num(d.at), rank = num(d.rank), n = num(d.n) or 0, recipes = {}, fromItem = {} }
          for _, r in ipairs(type(d.recipes) == "table" and d.recipes or {}) do if type(r) == "string" and #e.recipes < C.MAX_RECIPES then e.recipes[#e.recipes + 1] = r end end
          for _, r in ipairs(type(d.fromItem) == "table" and d.fromItem or {}) do if type(r) == "string" and #e.fromItem < C.MAX_RECIPES then e.fromItem[#e.fromItem + 1] = r end end
          dropped[#dropped + 1] = e
        end
      end
      c.dropped = dropped
      c.at = num(c.at)
      c.faction = type(c.faction) == "string" and c.faction or nil
      c.class = type(c.class) == "string" and c.class or nil
      keys[#keys + 1] = key
    end
  end
  -- too many characters: the ones not seen for longest go first
  if #keys > C.MAX_CHARS then
    table.sort(keys, function(x, y) return (db.chars[x].at or 0) > (db.chars[y].at or 0) end)
    for i = C.MAX_CHARS + 1, #keys do db.chars[keys[i]] = nil end
  end
  CraftwardCharDB = type(CraftwardCharDB) == "table" and CraftwardCharDB or {}
  me = CraftwardCharDB
  me.paused = me.paused == true or nil
  C.db, C.me = db, me
end

-- Called at login: this character's record.
function C.Bind()
  local key = C.CharKey()
  if not key then return false end
  session.key = key
  char = charRec(key)
  char.at = now()
  char.faction = str((call(glob("UnitFactionGroup"), "player"))) or char.faction
  char.class = str((select(2, call(glob("UnitClass"), "player")))) or char.class
  C.char = char
  return true
end

function C.SetPaused(p)
  me.paused = p and true or nil
  if p then
    session.lastUse, session.lastTrain, session.buys, session.pendingScan = nil, nil, {}, false
    if C.HideAll then C.HideAll() end
    say("paused on this character: nothing is read or shown by itself. /cward on to resume.")
  else
    say("on.")
  end
  changed("paused")
end

-- Status and lists ---------------------------------------------------------------------------------------------------------------
function C.StatusLine()
  local chars, profs, recipes = 0, 0, 0
  for _, c in pairs(db.chars) do
    chars = chars + 1
    for _, p in pairs(c.profs) do profs = profs + 1; recipes = recipes + (p.n or 0) end
  end
  local tr = 0
  for _, t in pairs(db.trainers) do tr = tr + (t.n or 0) end
  local parts = { plural(chars, "character"), plural(profs, "profession"), plural(recipes, "recipe") .. " known",
    plural(tr, "trainer recipe") .. " seen", "popup card " .. (db.opts.card and "on" or "off") }
  if C.Paused() then parts[#parts + 1] = "paused here" end
  return table.concat(parts, ", ")
end

-- Professions of every character: { { key, name, list = { profession lines } } }
function C.CharList()
  local out = {}
  for key, c in pairs(db.chars) do
    local list = {}
    for pk, p in pairs(c.profs) do list[#list + 1] = { key = pk, name = p.name or pk, rank = p.rank, max = p.max, n = p.n or 0, at = p.at } end
    table.sort(list, function(x, y) return x.key < y.key end)
    out[#out + 1] = { key = key, list = list, dropped = c.dropped or {}, at = c.at }
  end
  table.sort(out, function(x, y)
    if (x.key == session.key) ~= (y.key == session.key) then return x.key == session.key end
    return x.key < y.key
  end)
  return out
end

-- A profession named by you ("bs", "blacksmith", "Blacksmithing"): the key on this character, or nil.
C.ALIASES = { bs = "blacksmithing", lw = "leatherworking", eng = "engineering", engi = "engineering", alch = "alchemy", ench = "enchanting",
  tailor = "tailoring", herb = "herbalism", mine = "mining", skin = "skinning", fa = "first aid", fish = "fishing", cook = "cooking" }
function C.FindProf(c, arg)
  arg = lower(arg)
  if not c or not arg then return nil end
  arg = C.ALIASES[arg] or arg
  if c.profs[arg] then return arg end
  for k in pairs(c.profs) do if k:find(arg, 1, true) == 1 then return k end end
  for k in pairs(c.profs) do if k:find(arg, 1, true) then return k end end
  return nil
end

-- A character named by you ("Ann" or "Ann-Realm"), else nil.
function C.FindChar(arg)
  arg = lower(arg)
  if not arg then return nil end
  for key in pairs(db.chars) do if key:lower() == arg then return key end end
  local hit
  for key in pairs(db.chars) do
    if C.ShortName(key):lower() == arg then
      if C.RealmOf(key) == C.RealmOf(session.key) then return key end
      hit = hit or key
    end
  end
  return hit
end

-- Slash ----------------------------------------------------------------------------------------------------------------------
C.HELP = {
  "/cward - the window: every character's professions and what each would cost you to unlearn",
  "/cward <profession> - the same in chat (bs, lw, eng, alch, ench, tailor... or the full name)   /cward <character> <profession>",
  "/cward alts - your characters' professions   /cward dropped - recipes of professions you unlearned",
  "/cward card on|off - the card next to the game's unlearn popup   /cward test - a sample card",
  "/cward status   /cward forget <character> - delete a character's data   /cward off | on - pause or resume here",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

function C.PrintAudit(key, profKey)
  if not C.Paused() and not inCombat() and key == session.key then C.CheckProfessions() end
  local a = C.Audit(key, profKey)
  for _, l in ipairs(C.AuditLines(a)) do say(C.Plain(l)) end
end

function C.Slash(input)
  if not me or not db then return end
  local raw = trim(str(input) or "")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg or ""):lower()
  if cmd == "off" or cmd == "pause" then C.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then C.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(C.HELP) do say(l) end
  elseif cmd == "status" then say(C.StatusLine() .. ".")
  elseif cmd == "card" then
    db.opts.card = onOff(larg, db.opts.card)
    say("popup card " .. (db.opts.card and "on" or "off") .. ".")
  elseif cmd == "test" then
    if C.Paused() then say("paused on this character. /cward on to resume."); return end
    if inCombat() then say("after combat."); return end
    if C.ShowCard then C.ShowCard(nil, "SAMPLE", nil, true) else say("sample: Blacksmithing, 87 recipes, 9 from recipe items.") end
  elseif cmd == "forget" then
    local key = C.FindChar(arg)
    if not key then say("no character called " .. C.Plain(arg) .. "."); return end
    if key == session.key then say("that is you: /cward off pauses this character instead."); return end
    db.chars[key] = nil
    say("forgot " .. C.Plain(key) .. ".")
    changed("forget")
  elseif cmd == "alts" or cmd == "chars" then
    if C.Toggle and not inCombat() and not C.Paused() then C.Toggle("chars"); return end
    for _, e in ipairs(C.CharList()) do
      local parts = {}
      for _, p in ipairs(e.list) do parts[#parts + 1] = p.name .. (p.rank and (" " .. p.rank) or "") .. " (" .. plural(p.n, "recipe") .. ")" end
      say(C.Plain(C.ShortName(e.key)) .. ": " .. (#parts > 0 and C.Plain(C.Join(parts)) or "no professions known"))
    end
  elseif cmd == "dropped" then
    local any = false
    for _, e in ipairs(C.CharList()) do
      for _, d in ipairs(e.dropped) do
        any = true
        say(C.Plain(C.ShortName(e.key)) .. ": " .. C.Plain(d.name) .. " unlearned " .. stamp(d.at) .. ", " .. plural(d.n, "recipe")
          .. (#d.fromItem > 0 and ("; from recipe items: " .. C.Plain(C.Some(d.fromItem))) or ""))
      end
    end
    if not any then say("no unlearned profession recorded.") end
  elseif cmd == "" or cmd == "show" then
    if C.Paused() then say("paused on this character. /cward on to resume."); return end
    if inCombat() then say("after combat."); return end
    C.CheckProfessions()
    if C.Toggle then C.Toggle() else say(C.StatusLine() .. ".") end
  else
    -- "/cward <profession>" or "/cward <character> <profession>"
    local key, prof = session.key, nil
    local c = char
    prof = C.FindProf(c, raw)
    if not prof then
      local k2 = C.FindChar(cmd)
      if k2 then key, c = k2, db.chars[k2]; prof = C.FindProf(c, arg) end
    end
    if not prof then
      say("no profession \"" .. C.Plain(raw) .. "\" known" .. (key ~= session.key and (" on " .. C.Plain(C.ShortName(key))) or "") .. ". /cward help")
      return
    end
    C.PrintAudit(key, prof)
  end
end

-- /cward is claimed only if no other addon uses it; /craftward always.
function C.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= C.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "CRAFTWARD" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function C.RegisterSlash(claim)
  SLASH_CRAFTWARD1 = "/craftward"
  if claim and SLASH_CRAFTWARD2 == nil and not C.SlashTaken("/cward") then SLASH_CRAFTWARD2 = "/cward" end
  SlashCmdList.CRAFTWARD = C.Slash
end

-- Events -------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
C.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED",
  "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "TRADE_SKILL_CLOSE",
  "SKILL_LINES_CHANGED", "NEW_RECIPE_LEARNED", "CHAT_MSG_SYSTEM", "TRAINER_SHOW", "TRAINER_UPDATE", "BAG_UPDATE_DELAYED" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

-- "You have learned how to create a new item: %s." (and the "new spell" / "new ability" lines that some recipes, enchants
-- among them, print instead) as patterns. A line only counts when a recipe item was just used or a trainer recipe bought.
function C.LearnPatterns()
  local out = {}
  for _, g in ipairs({ "ERR_LEARN_RECIPE_S", "ERR_LEARN_SPELL_S", "ERR_LEARN_ABILITY_S" }) do
    local p = formatPattern(rawget(_G, g))
    if p then out[#out + 1] = p end
  end
  return out
end

function C.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Craftward" then return end
    C.Init()
    C.StartLoginQuiet()
    C.RegisterSlash(false)
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = call(glob("InCombatLockdown")) == true
    C.StartLoginQuiet()
    C.RegisterSlash(true)
    C.Bind()
    C.InstallHooks()
    return
  end
  if not char then return end
  if event == "PLAYER_ENTERING_WORLD" then
    local login, reload = ...
    if bool(login) == true or bool(reload) == true then
      C.StartLoginQuiet()
      after(C.SETTLE, function() if not C.Paused() and not inCombat() then C.CheckProfessions() else session.pendingProf = true end end)
    end
    return
  elseif event == "PLAYER_REGEN_DISABLED" then
    if C.HideForCombat then C.HideForCombat() end
    return
  elseif event == "PLAYER_REGEN_ENABLED" then
    local lines = session.pendingSay
    session.pendingSay = {}
    if C.Paused() then return end
    for _, l in ipairs(lines) do say(l) end
    -- a read asked for during combat still happens
    if session.pendingScan then session.pendingScan = false; C.ScanSoon() end
    if session.pendingProf then session.pendingProf = false; C.CheckProfessions() end
    return
  end
  -- whether the profession window is open is tracked even while paused: a stale "open" would read a closed window later
  if event == "TRADE_SKILL_SHOW" then session.tradeOpen = true
  elseif event == "TRADE_SKILL_CLOSE" then session.tradeOpen = false end
  if C.Paused() then return end
  local a1 = ...
  if event == "TRADE_SKILL_SHOW" then
    C.ScanSoon()
  elseif event == "TRADE_SKILL_LIST_UPDATE" or event == "TRADE_SKILL_UPDATE" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" then
    if session.tradeOpen then C.ScanSoon() end
  elseif event == "TRADE_SKILL_CLOSE" then
    session.scanToken = session.scanToken + 1
    session.pendingScan = false
  elseif event == "SKILL_LINES_CHANGED" then
    if inCombat() then session.pendingProf = true else C.CheckProfessions() end
  elseif event == "NEW_RECIPE_LEARNED" then
    C.OnLearned(a1, nil)
  elseif event == "CHAT_MSG_SYSTEM" then
    local msg = str(a1)
    if not msg or #msg > 300 then return end
    -- nothing to link without a recent recipe use or trainer buy: most system lines stop here
    if not session.lastUse and not session.lastTrain then return end
    session.learnPats = session.learnPats or C.LearnPatterns()
    for _, p in ipairs(session.learnPats) do
      local name = msg:match(p)
      if name then C.OnLearned(nil, C.Strip(name)); return end
    end
  elseif event == "TRAINER_SHOW" or event == "TRAINER_UPDATE" then
    C.TrainerSoon()
  elseif event == "BAG_UPDATE_DELAYED" then
    C.CheckBuys()
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(C.OnEvent, ...)
  if not ok and C.debug then say("error: " .. tostring(err)) end
end)
