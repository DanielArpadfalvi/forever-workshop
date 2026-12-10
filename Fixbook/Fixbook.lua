-- Fixbook: which of this week's Forever hotfixes concern you, and is there something to do?
-- WoW: Forever changes almost every day through hotfixes that are only posted on the forum; the game itself shows
-- none of it, and some item and spell tooltips stay out of date ("Tooltip will be updated at a later date").
-- Fixbook carries the hotfix notes of December 1-9, 2026 as short dated entries and reads your own character:
-- * For you: the entries that concern this character, each with the reason (your class or race, a profession and its
--   rank, an item in your bags, bank or gear, a quest in your log, the zone you are in).
-- * To do: live checks where a hotfix needs you to act (missing Apprentice Riding, Mooncloth Boots, a lost quest
--   item and the NPC who replaces it, a quest that can now be handed in somewhere else).
-- * Tooltips: one line on the items and spells a hotfix changed, and a note where Blizzard says the game's own
--   tooltip is not updated yet.
-- * Here: one quiet line when you enter a zone or dungeon a recent hotfix touched (off with /fixes notify off).
-- * Alts: how many entries and checks each of your characters has, with the age of that data.
-- Read-only: no chat or addon messages, no item or cursor use, no protected calls, no chat hooks. Unknown stays unknown.
Fixbook = Fixbook or {}
local F = Fixbook
F.VERSION = "0.1.1"
F.CAP = 60                   -- Forever's level cap, even when the client says more
F.STALE_DAYS = 14            -- after this many days the notes say newer hotfixes are missing
F.SETTLE = 3                 -- seconds after a loading screen before the zone is read
F.REDRAW = 0.5               -- seconds between two redraws of the open window
F.LOGIN_QUIET = 10           -- seconds after login or /reload without zone lines
F.MAX_ALTS = 60
F.MAX_BANK = 200
F.MAX_STR = 80
F.RIDING_SPELL = 33388       -- Apprentice Riding
F.RIDING_LEVEL = 40
-- level 40 class mounts (and the level 60 ones): Summon Warhorse / Charger, Summon Felsteed / Dreadsteed
F.CLASS_MOUNTS = { PALADIN = { 13819, 23214, 34769, 34767 }, WARLOCK = { 5784, 23161 } }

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
F.isSecret, F.str, F.num, F.bool = isSecret, str, num, bool

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
-- a yes/no read: nil when the call failed or the answer is hidden (unknown is never "no")
local function ask(f, ...)
  if type(f) ~= "function" then return nil end
  local ok, v = pcall(f, ...)
  if not ok then return nil end
  return bool(v)
end
F.call, F.ask = call, ask
local function G(name) return rawget(_G, name) end
local function NS(ns, fn) local t = rawget(_G, ns); return type(t) == "table" and t[fn] or nil end

local db, me
local session = { combat = false, token = 0, zoneToken = 0, drawToken = 0, quietUntil = nil, ctx = nil, dirty = true,
  bankOpen = false, newSnap = nil, clearAsk = nil }
F.session = session

local function clockNow() return num(call(G("GetTime"))) or 0 end
local function now() return num(call(G("time"))) or 0 end
F.clockNow, F.now = clockNow, now
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cffe0b050Fixbook:|r " .. msg) end end
F.say = say
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word, many) return n .. " " .. (n == 1 and word or (many or (word .. "s"))) end
F.plural = plural

function F.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return ask(G("InCombatLockdown")) == true
end
F.InCombat = inCombat

-- Text ---------------------------------------------------------------------------------------------------------------
-- Cuts a string to at most n bytes without splitting a UTF-8 character.
function F.Cut(s, n)
  s = tostring(s or "")
  n = math.max(0, math.floor(n or 0))
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  return s:sub(1, i)
end
local function trim(s) return (tostring(s or ""):gsub("%s+", " "):match("^%s*(.-)%s*$")) end
F.trim = trim

-- A name for comparing: lower case, curly apostrophes made straight, spaces squeezed.
function F.Norm(s)
  s = str(s)
  if not s then return nil end
  s = s:gsub("\226\128\153", "'"):gsub("\226\128\152", "'")
  s = trim(s):lower()
  if s == "" then return nil end
  return s
end
local norm = F.Norm

-- Plain text for the copy box: no colour codes, links or textures, and no "|" left at all.
function F.Plain(s)
  s = tostring(s or "")
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|T.-|t", "")
  s = s:gsub("|n", "\n"):gsub("|", "/")
  return s
end

function F.Ago(sec)
  sec = num(sec)
  if not sec or sec < 0 then return "at an unknown time" end
  if sec < 60 then return "just now" end
  if sec < 3600 then return plural(math.floor(sec / 60), "minute") .. " ago" end
  if sec < 86400 then return plural(math.floor(sec / 3600), "hour") .. " ago" end
  return plural(math.floor(sec / 86400), "day") .. " ago"
end

local MONTHS = { "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec" }
function F.ShortDate(d)
  local y, m, day = tostring(d or ""):match("^(%d+)%-(%d+)%-(%d+)$")
  m, day = tonumber(m), tonumber(day)
  if not y or not MONTHS[m or 0] then return tostring(d or "?") end
  return MONTHS[m] .. " " .. day
end

-- Indexes --------------------------------------------------------------------------------------------------------------
F.BY_ID = {}
F.TIP_ITEMS = {}     -- [normalized item name] = { { entry, text }, ... }
F.TIP_SPELLS = {}
F.TRACKED = {}       -- [normalized item name] = true: the only item names Fixbook looks for or stores
F.CRAFTING = { alchemy = true, blacksmithing = true, enchanting = true, engineering = true, leatherworking = true,
  tailoring = true, jewelcrafting = true, inscription = true }
F.PROF_IDS = { [171] = "alchemy", [164] = "blacksmithing", [333] = "enchanting", [202] = "engineering",
  [165] = "leatherworking", [197] = "tailoring", [755] = "jewelcrafting", [773] = "inscription", [185] = "cooking",
  [129] = "first aid", [356] = "fishing", [186] = "mining", [182] = "herbalism", [393] = "skinning" }
F.PROF_NAMES = {}
for _, n in pairs(F.PROF_IDS) do F.PROF_NAMES[n] = true end

function F.BuildIndex()
  F.BY_ID, F.TIP_ITEMS, F.TIP_SPELLS, F.TRACKED = {}, {}, {}, {}
  for i, e in ipairs(F.ENTRIES) do
    e.order = i
    F.BY_ID[e.id] = e
    local w = e.who
    if w and w.items then for _, n in ipairs(w.items) do F.TRACKED[norm(n)] = true end end
    if e.tips then
      for kind, list in pairs(e.tips) do
        local into = kind == "spells" and F.TIP_SPELLS or F.TIP_ITEMS
        for name, text in pairs(list) do
          local k = norm(name)
          into[k] = into[k] or {}
          into[k][#into[k] + 1] = { entry = e, text = text }
          if kind == "items" then F.TRACKED[k] = true end
        end
      end
    end
  end
  for _, list in pairs(F.TIP_ITEMS) do table.sort(list, function(a, b) return a.entry.order < b.entry.order end) end
  for _, list in pairs(F.TIP_SPELLS) do table.sort(list, function(a, b) return a.entry.order < b.entry.order end) end
  F.TRACKED["moonsilver blade"] = true
  F.TRACKED["symbol of life"] = true
  F.TRACKED["the bloody missive"] = true
end

-- Reading the game ------------------------------------------------------------------------------------------------------
function F.Level()
  local l = num(call(G("UnitLevel"), "player"))
  if not l or l <= 0 then return nil end
  return math.min(math.floor(l), F.CAP)
end

function F.Class()
  local ok, _, token = pcall(G("UnitClass") or error, "player")
  if not ok then return nil end
  token = str(token)
  return token and token:upper() or nil
end

function F.Race()
  local ok, loc, file = pcall(G("UnitRace") or error, "player")
  if not ok then return nil end
  return str(file), str(loc)
end

function F.Faction()
  local ok, f = pcall(G("UnitFactionGroup") or error, "player")
  if not ok then return nil end
  f = str(f)
  if f == "Horde" or f == "Alliance" then return f end
  return nil
end

-- Professions: { [normalized name] = rank }, or nil when unreadable.
function F.Professions()
  local out = {}
  local gp, gi = G("GetProfessions"), G("GetProfessionInfo")
  if type(gp) == "function" and type(gi) == "function" then
    local res = { pcall(gp) }
    if not res[1] then return nil end
    -- GetProfessions returns prof1, prof2, archaeology, fishing, cooking: any of them can be nil, so no ipairs
    for i = 2, 6 do
      local idx = res[i]
      if idx ~= nil then
        idx = num(idx)
        if not idx then return nil end
        local ok2, name, _, rank, _, _, _, line = pcall(gi, idx)
        if not ok2 then return nil end
        local key = (num(line) and F.PROF_IDS[num(line)]) or norm(name)
        rank = num(rank)
        if not key or not rank then return nil end
        out[key] = math.floor(rank)
      end
    end
    return out
  end
  -- classic skill lines, or C_SkillInfo rows
  local cn, ci = NS("C_SkillInfo", "GetNumSkillLines"), NS("C_SkillInfo", "GetSkillLineInfo")
  local gn, gl = G("GetNumSkillLines"), G("GetSkillLineInfo")
  local n = num(call(cn or gn))
  if not n or n < 0 then return nil end
  for i = 1, math.min(math.floor(n), 200) do
    local name, header, rank
    if ci then
      local row = call(ci, i)
      if type(row) ~= "table" then return nil end
      name, header, rank = row.name, row.isHeader, row.rank
    else
      local ok, nm, hd, _, rk = pcall(gl, i)
      if not ok then return nil end
      name, header, rank = nm, hd, rk
    end
    local k = norm(name)
    if k and bool(header) ~= true and F.PROF_NAMES[k] then
      rank = num(rank)
      if not rank then return nil end
      out[k] = math.floor(rank)
    end
  end
  return out
end

-- Quest titles in your log: { [normalized title] = true }, complete (false when a collapsed header may hide some),
-- or nil when the log cannot be read.
function F.QuestTitles()
  local out, complete = {}, true
  local cn, ci = NS("C_QuestLog", "GetNumQuestLogEntries"), NS("C_QuestLog", "GetInfo")
  if cn and ci then
    local n = num(call(cn))
    if not n or n < 0 then return nil end
    for i = 1, math.min(math.floor(n), 200) do
      local q = call(ci, i)
      if type(q) ~= "table" then return nil end
      if bool(q.isHeader) == true then
        if bool(q.isCollapsed) == true then complete = false end
      else
        local t = norm(q.title)
        if not t then return nil end
        out[t] = true
      end
    end
    return out, complete
  end
  local gn, gt = G("GetNumQuestLogEntries"), G("GetQuestLogTitle")
  if type(gn) ~= "function" or type(gt) ~= "function" then return nil end
  local n = num(call(gn))
  if not n or n < 0 then return nil end
  for i = 1, math.min(math.floor(n), 200) do
    local ok, title, _, _, header, collapsed = pcall(gt, i)
    if not ok then return nil end
    if bool(header) == true then
      if bool(collapsed) == true then complete = false end
    else
      local t = norm(title)
      if not t then return nil end
      out[t] = true
    end
  end
  return out, complete
end

-- Containers ------------------------------------------------------------------------------------------------------------
local function containerAPI()
  local C = rawget(_G, "C_Container")
  local slots = (C and C.GetContainerNumSlots) or G("GetContainerNumSlots")
  local info = (C and C.GetContainerItemInfo) or G("GetContainerItemInfo")
  local link = (C and C.GetContainerItemLink) or G("GetContainerItemLink")
  return slots, info, link
end

-- Your own bags: backpack, bags 1-4 and the reagent bag (12.x). Never bank bags.
function F.BagIDs()
  local out = {}
  local n = num(G("NUM_BAG_SLOTS")) or 4
  for b = 0, math.min(n, 4) do out[#out + 1] = b end
  local E = G("Enum")
  local r = E and type(E.BagIndex) == "table" and num(E.BagIndex.ReagentBag)
  if r and r > 4 then out[#out + 1] = r end
  return out
end

-- Bank: the classic bank (-1) and bank bags, and on 12.x the purchased character bank tabs. Your bags are skipped.
function F.BankIDs()
  local out, seen = {}, {}
  for _, b in ipairs(F.BagIDs()) do seen[b] = true end
  local function add(b) if b and not seen[b] then seen[b] = true; out[#out + 1] = b end end
  local E = G("Enum")
  add(num(E and type(E.BagIndex) == "table" and E.BagIndex.Bank) or -1)
  local B = G("C_Bank")
  if type(B) == "table" and B.FetchPurchasedBankTabIDs then
    local kind = (E and type(E.BankType) == "table" and E.BankType.Character) or 0
    local ids = call(B.FetchPurchasedBankTabIDs, kind)
    if type(ids) == "table" then for i = 1, math.min(#ids, 12) do add(num(ids[i])) end end
  end
  local first = (num(G("NUM_BAG_SLOTS")) or 4) + 1
  local n = num(G("NUM_BANKBAGSLOTS")) or 7
  for b = first, first + math.min(n, 8) - 1 do add(b) end
  return out
end

-- The item name in a link ("|h[Name]|h"), or nil.
function F.LinkName(link)
  link = str(link)
  if not link then return nil end
  return norm(link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]"))
end
function F.LinkID(link)
  link = str(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end

-- Is the client English? Names in the data are English; elsewhere only the item IDs below can match.
function F.English()
  local l = str(call(G("GetLocale")))
  return l == nil or l == "enUS" or l == "enGB"
end

-- The English name the data knows for an item ID, used only when the client's own name cannot be compared (not loaded
-- yet, or a non-English client). On an English client a different name means a different item, so the ID is not trusted.
local function idName(id, clientName)
  local known = id and F.ITEM_IDS[id]
  if not known then return nil end
  if clientName and F.English() then return nil end
  return norm(known)
end
F.IdName = idName

local function itemNameByID(id)
  id = num(id)
  if not id then return nil end
  local n = str(call(NS("C_Item", "GetItemNameByID"), id))
  if not n then n = str(call(NS("C_Item", "GetItemInfo") or G("GetItemInfo"), id)) end
  n = norm(n)
  if n and (F.TRACKED[n] or F.English()) then return n end
  return idName(id, n) or n
end
F.ItemNameByID = itemNameByID

-- One slot: true plus the tracked name it holds (or nil for an empty or untracked slot); false when unreadable.
local function readSlot(bag, slot)
  local _, info, linkf = containerAPI()
  local ok, a, _, _, _, _, _, l7, _, _, id10 = pcall(info, bag, slot)
  if not ok then return false end
  local link, id
  if type(a) == "table" then link, id = a.hyperlink, a.itemID
  elseif a ~= nil then link, id = l7, id10 end
  if a == nil then return true, nil end
  link = str(link) or str(call(linkf, bag, slot))
  id = num(id) or F.LinkID(link)
  local name = F.LinkName(link)
  if name and not F.TRACKED[name] then name = idName(id, name) or name end
  if not name then name = itemNameByID(id) end
  if not name then return false end
  if F.TRACKED[name] then return true, name end
  return true, nil
end

-- Reads containers: { [name] = true } for tracked names, ok (false when any slot could not be read), slots seen.
function F.ReadContainers(ids)
  local slotsf = containerAPI()
  local out, ok, total = {}, true, 0
  if type(slotsf) ~= "function" then return out, false, 0 end
  for _, bag in ipairs(ids) do
    local n = num(call(slotsf, bag))
    if n == nil then ok = false
    else
      n = math.max(0, math.min(math.floor(n), 200))
      total = total + n
      for slot = 1, n do
        local good, name = readSlot(bag, slot)
        if not good then ok = false elseif name then out[name] = true end
      end
    end
  end
  return out, ok, total
end

function F.ReadEquipped()
  local out, ok = {}, true
  local gl, gi = G("GetInventoryItemLink"), G("GetInventoryItemID")
  if type(gl) ~= "function" then return out, false end
  for slot = 1, 19 do
    local link = str(call(gl, "player", slot))
    local name = F.LinkName(link)
    if name and not F.TRACKED[name] then name = idName(F.LinkID(link), name) or name end
    if name then
      if F.TRACKED[name] then out[name] = true end
    elseif link or num(call(gi, "player", slot)) then
      local nm = itemNameByID(num(call(gi, "player", slot)))
      if nm then if F.TRACKED[nm] then out[nm] = true end else ok = false end
    end
  end
  return out, ok
end

-- Bank cache: read while the bank is open. A read with an unreadable slot keeps the old cache; an empty bank (no
-- slots at all) is not loaded yet.
function F.ScanBank()
  if not me or not session.bankOpen or inCombat() then return false end
  local names, ok, total = F.ReadContainers(F.BankIDs())
  if not ok or total == 0 then return false end
  local keep, n = {}, 0
  for name in pairs(names) do
    if n < F.MAX_BANK then keep[name] = true; n = n + 1 end
  end
  me.bank = { at = now(), names = keep }
  F.MarkDirty()
  return true
end

-- Spells ---------------------------------------------------------------------------------------------------------------
function F.SpellName(id)
  local n = str(call(NS("C_Spell", "GetSpellName"), id))
  if n then return n end
  return str(call(G("GetSpellInfo"), id))
end

-- true / false, or nil when this client cannot tell.
function F.KnowsSpell(id)
  local v = ask(NS("C_SpellBook", "IsSpellKnown"), id)
  if v ~= nil then return v end
  v = ask(G("IsPlayerSpell"), id)
  if v ~= nil then return v end
  return ask(G("IsSpellKnown"), id)
end

-- Zone ------------------------------------------------------------------------------------------------------------------
-- The names of where you are: instance name and zone texts, normalized; empty when nothing could be read.
function F.Where()
  local out = {}
  local function add(s) s = norm(s); if s then out[s] = true end end
  local ok, inside = pcall(G("IsInInstance") or error)
  if ok and bool(inside) == true then
    local ok2, name = pcall(G("GetInstanceInfo") or error)
    if ok2 then add(name) end
  end
  add(call(G("GetRealZoneText")))
  add(call(G("GetZoneText")))
  return out
end

function F.WhereLabel()
  local ok, inside = pcall(G("IsInInstance") or error)
  if ok and bool(inside) == true then
    local ok2, name = pcall(G("GetInstanceInfo") or error)
    if ok2 and str(name) then return str(name) end
  end
  return str(call(G("GetRealZoneText"))) or str(call(G("GetZoneText")))
end

-- The character, read once per change -------------------------------------------------------------------------------------
function F.MarkDirty()
  session.dirty = true
  if F.Changed then F.Changed() end
end

-- ctx: everything the entries are matched against. Fields are nil when unknown.
function F.ReadContext()
  local ctx = { at = now() }
  ctx.level = F.Level()
  ctx.class = F.Class()
  ctx.raceFile, ctx.raceName = F.Race()
  ctx.faction = F.Faction()
  ctx.profs = F.Professions()
  ctx.quests, ctx.questsComplete = F.QuestTitles()
  local bags, bagsOk = F.ReadContainers(F.BagIDs())
  ctx.bags, ctx.bagsOk = bags, bagsOk
  local eq, eqOk = F.ReadEquipped()
  ctx.equip, ctx.equipOk = eq, eqOk
  ctx.bank = me and me.bank or nil
  ctx.where = F.Where()
  ctx.whereLabel = F.WhereLabel()
  ctx.recipes = me and me.recipes or {}
  return ctx
end

-- The current context; read again only when something changed, and never in combat (the last one is kept then).
function F.Context()
  if session.ctx and (not session.dirty or inCombat()) then return session.ctx end
  if inCombat() then return nil end
  session.ctx = F.ReadContext()
  session.dirty = false
  return session.ctx
end

-- Matching ----------------------------------------------------------------------------------------------------------------
local CLASS_NAMES = { WARRIOR = "Warrior", PALADIN = "Paladin", HUNTER = "Hunter", ROGUE = "Rogue", PRIEST = "Priest",
  SHAMAN = "Shaman", MAGE = "Mage", WARLOCK = "Warlock", DRUID = "Druid", DEATHKNIGHT = "Death Knight" }
F.CLASS_NAMES = CLASS_NAMES

local function titleCase(s) return (tostring(s):gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end)) end

-- Does an entry concern this character?
-- Returns state, reasons: "you" (with reasons), "all" (no condition: everyone), "no", or "unknown" (some part could
-- not be read and nothing else matched). Level and faction are filters; the other parts each give a reason.
function F.Match(e, ctx)
  local w = e.who
  if not w then return "all", {} end
  if not ctx then return "unknown", {} end
  local unknown = false
  -- an unreadable filter (level, faction) cannot be passed, so a reason found below does not make it "you"
  local filterUnknown = false
  if w.minLevel then
    if not ctx.level then filterUnknown = true elseif ctx.level < w.minLevel then return "no", {} end
  end
  if w.faction then
    if not ctx.faction then filterUnknown = true elseif ctx.faction ~= w.faction then return "no", {} end
  end
  local reasons = {}
  if w.class then
    if not ctx.class then unknown = true
    else
      for _, c in ipairs(w.class) do
        if c == ctx.class then reasons[#reasons + 1] = "you are a " .. (CLASS_NAMES[c] or titleCase(c:lower())) end
      end
    end
  end
  if w.race then
    if not ctx.raceFile and not ctx.raceName then unknown = true
    else
      for _, r in ipairs(w.race) do
        if r == ctx.raceFile or (ctx.raceName and norm(r) == norm(ctx.raceName)) then
          reasons[#reasons + 1] = "you are " .. (ctx.raceName or r)
          break
        end
      end
    end
  end
  if w.prof then
    if not ctx.profs then unknown = true
    else
      for _, p in ipairs(w.prof) do
        if p == "*" then
          for k, rank in pairs(ctx.profs) do
            if F.CRAFTING[k] then reasons[#reasons + 1] = "you have " .. titleCase(k) .. " " .. rank end
          end
        else
          local rank = ctx.profs[norm(p)]
          if rank then reasons[#reasons + 1] = "you have " .. p .. " " .. rank end
        end
      end
    end
  end
  if w.items then
    local missing = false
    for _, n in ipairs(w.items) do
      local k = norm(n)
      if ctx.equip and ctx.equip[k] then reasons[#reasons + 1] = "you wear " .. n
      elseif ctx.bags and ctx.bags[k] then reasons[#reasons + 1] = "you carry " .. n
      elseif ctx.bank and ctx.bank.names and ctx.bank.names[k] then
        reasons[#reasons + 1] = n .. " is in your bank (seen " .. F.Ago(now() - (ctx.bank.at or 0)) .. ")"
      end
    end
    if not ctx.bagsOk or not ctx.equipOk then missing = true end
    if missing then unknown = true end
  end
  if w.quests then
    if not ctx.quests then unknown = true
    else
      for _, q in ipairs(w.quests) do
        if ctx.quests[norm(q)] then reasons[#reasons + 1] = "\"" .. q .. "\" is in your quest log" end
      end
      if not ctx.questsComplete then unknown = true end
    end
  end
  if w.zones then
    -- no zone name could be read: where you are is unknown, not "elsewhere"
    if type(ctx.where) ~= "table" or next(ctx.where) == nil then unknown = true
    else
      for _, z in ipairs(w.zones) do
        if ctx.where[norm(z)] then reasons[#reasons + 1] = "you are in " .. z; break end
      end
    end
  end
  if filterUnknown then return "unknown", {} end
  if #reasons > 0 then return "you", reasons end
  if unknown then return "unknown", {} end
  return "no", {}
end

-- Was the match only through the zone you are in?
function F.HereOnly(reasons)
  if #reasons == 0 then return false end
  for _, r in ipairs(reasons) do if not r:find("^you are in ") then return false end end
  return true
end

-- Live checks -----------------------------------------------------------------------------------------------------------
-- Each returns { state, text }: "todo" (something to do), "check" (only you can tell), "done", "later" (not yet for
-- your level or rank), "info" (a note for everyone it concerns; not a task) or "unknown" (could not be read).
F.FIXES = {}

-- Where an item is: "equip", "bags", "bank" (cached), or false; nil when the bags could not be read.
function F.ItemPlace(ctx, name)
  local k = norm(name)
  if ctx.equip and ctx.equip[k] then return "equip" end
  if ctx.bags and ctx.bags[k] then return "bags" end
  if ctx.bank and ctx.bank.names and ctx.bank.names[k] then return "bank" end
  -- unreadable bags or gear: the item may be there (the Moonsilver Blade is a weapon you can wield)
  if not ctx.bagsOk or not ctx.equipOk then return nil end
  return false
end

function F.FIXES.riding(ctx)
  if not ctx.level then return { state = "unknown", text = "Your level could not be read." } end
  if ctx.level < F.RIDING_LEVEL then
    return { state = "later", text = "From level " .. F.RIDING_LEVEL .. ", with your class mount." }
  end
  if not F.SpellName(F.RIDING_SPELL) then
    return { state = "unknown", text = "This client does not report Apprentice Riding, so Fixbook cannot check it." }
  end
  local known = F.KnowsSpell(F.RIDING_SPELL)
  if known == nil then return { state = "unknown", text = "Your spellbook could not be read." } end
  if known then return { state = "done", text = "You know Apprentice Riding." } end
  -- Blizzard's fix is for characters who got their class mount: without a known class mount only you can tell
  local mount = false
  for _, id in ipairs(F.CLASS_MOUNTS[ctx.class or ""] or {}) do
    if F.KnowsSpell(id) == true then mount = true; break end
  end
  if not mount then
    return { state = "check", text = "Apprentice Riding is not in your spellbook, and Fixbook does not see your class "
      .. "mount. Blizzard's fix is for characters who completed the level 40 class mount quests: if you did, mounting "
      .. "your class mount should grant it; players report this did not always work (forum, Dec 9; not confirmed by "
      .. "Blizzard)." }
  end
  return { state = "todo", text = "Apprentice Riding is not in your spellbook. If you have done your class mount quests, "
    .. "Blizzard says mounting your class mount now grants it. Players report this did not always work (forum, Dec 9; "
    .. "not confirmed by Blizzard): "
    .. "if it does not, a ticket is the next step." }
end

function F.FIXES.mooncloth(ctx)
  if not ctx.profs then return { state = "unknown", text = "Your professions could not be read." } end
  local rank = ctx.profs.tailoring
  if not rank then return { state = "later", text = "Only for tailors." } end
  if rank <= 240 then
    return { state = "later", text = "Blizzard: Meilosh teaches it again above 240 Tailoring (you have " .. rank .. ")." }
  end
  local r = ctx.recipes and ctx.recipes["mooncloth boots"]
  if not r then
    return { state = "unknown", text = "Open your Tailoring window once so Fixbook can see whether you know Mooncloth Boots." }
  end
  local when = F.Ago(now() - (r.at or 0))
  if r.known then return { state = "done", text = "You know Mooncloth Boots (read " .. when .. ")." } end
  return { state = "check", text = "Fixbook did not see Mooncloth Boots among your Tailoring recipes (read " .. when
    .. "; a search or filter in that window can hide it). If you completed \"Sacred Cloth\", speak with Meilosh." }
end

local function lostItem(ctx, quest, item, fixText)
  if not ctx.quests then return { state = "unknown", text = "Your quest log could not be read." } end
  if not ctx.quests[norm(quest)] then
    if not ctx.questsComplete then
      return { state = "unknown", text = "\"" .. quest .. "\" was not found, but a collapsed quest log header can hide it." }
    end
    return { state = "later", text = "Only while \"" .. quest .. "\" is in your quest log." }
  end
  local place = F.ItemPlace(ctx, item)
  if place == nil then return { state = "unknown", text = "Your bags or gear could not be read right now." } end
  if place == "bank" then return { state = "done", text = item .. " is in your bank." } end
  if place then return { state = "done", text = "You have " .. item .. "." } end
  local bankNote = (ctx.bank and ctx.bank.at) and (" (bank last seen " .. F.Ago(now() - ctx.bank.at) .. ")")
    or " (Fixbook has not seen your bank yet)"
  -- you may not have been given the item yet at this step, so only you can tell whether it is lost
  return { state = "check", text = item .. " is not in your bags or gear" .. bankNote .. ". If you lost it: " .. fixText }
end

function F.FIXES.moonsilver(ctx)
  return lostItem(ctx, "Old Fire-Eye", "Moonsilver Blade", "Ott in Tarren Mill sells a replacement.")
end

function F.FIXES.symbol(ctx)
  return lostItem(ctx, "A Lesson in Divinity", "Symbol of Life",
    "Danitha Morr in Bandarion Keep offers a replacement. Other quests of the same questline are not checked.")
end

function F.FIXES.missive(ctx)
  local place = F.ItemPlace(ctx, "The Bloody Missive")
  if place == nil then return { state = "unknown", text = "Your bags could not be read right now." } end
  if place then return { state = "done", text = "You have The Bloody Missive." } end
  return { state = "info", text = "If you completed \"Elrick, Paladin of the Silver Hand\" and never got or lost "
    .. "The Bloody Missive, Bartender Lillian at the Theramore Inn sells it. Fixbook cannot see completed quests by name." }
end

-- The result of an entry's live check, or of its quest action; nil when it has neither.
function F.Check(e, ctx, state, reasons)
  if not ctx then return nil end
  if e.fix and F.FIXES[e.fix] then
    local ok, r = pcall(F.FIXES[e.fix], ctx)
    if ok and type(r) == "table" then return r end
    return { state = "unknown", text = "This check failed to read the game." }
  end
  if e.act and state == "you" then
    for _, r in ipairs(reasons or {}) do
      if r:find("quest log", 1, true) then return { state = "todo", text = e.act } end
    end
  end
  return nil
end

F.CHECK_RANK = { todo = 1, check = 2, unknown = 3, done = 4, later = 5, info = 6 }

-- The whole picture for this character -------------------------------------------------------------------------------------
-- rows: { entry, state, reasons, check } for every entry; plus counts.
function F.Evaluate(ctx)
  local rows, counts = {}, { you = 0, all = 0, todo = 0, check = 0, here = 0, unknown = 0, new = 0 }
  for _, e in ipairs(F.ENTRIES) do
    local state, reasons = F.Match(e, ctx)
    local row = { entry = e, state = state, reasons = reasons }
    if state == "you" or (e.fix and state ~= "no") then row.check = F.Check(e, ctx, state, reasons) end
    rows[#rows + 1] = row
    if state == "you" then
      if F.HereOnly(reasons) then counts.here = counts.here + 1 else counts.you = counts.you + 1 end
      if not F.Seen(e) then counts.new = counts.new + 1 end
    elseif state == "all" then counts.all = counts.all + 1
    elseif state == "unknown" then counts.unknown = counts.unknown + 1 end
    if row.check and state ~= "no" then
      if row.check.state == "todo" then counts.todo = counts.todo + 1
      elseif row.check.state == "check" then counts.check = counts.check + 1 end
    end
  end
  return rows, counts
end

-- Entries for one view, newest first.
function F.ViewRows(view, rows)
  local out = {}
  for _, r in ipairs(rows) do
    local keep
    if view == "you" then keep = r.state == "you" and not F.HereOnly(r.reasons)
    elseif view == "todo" then keep = r.check ~= nil and r.state ~= "no" and (r.check.state == "todo" or r.check.state == "check" or r.check.state == "unknown")
    elseif view == "here" then
      keep = false
      for _, why in ipairs(r.reasons) do if why:find("^you are in ") then keep = true end end
    elseif view == "everyone" then keep = r.state == "all"
    else keep = true end
    if keep then out[#out + 1] = r end
  end
  table.sort(out, function(a, b)
    if view == "todo" then
      local ra, rb = F.CHECK_RANK[a.check.state] or 9, F.CHECK_RANK[b.check.state] or 9
      if ra ~= rb then return ra < rb end
    end
    if a.entry.date ~= b.entry.date then return a.entry.date > b.entry.date end
    return a.entry.order < b.entry.order
  end)
  return out
end

-- Seen entries (per character) ------------------------------------------------------------------------------------------
function F.Seen(e) return me ~= nil and me.seen[e.id] == true end
function F.MarkSeen(id) if me and F.BY_ID[id] then me.seen[id] = true end end

-- Tooltips ----------------------------------------------------------------------------------------------------------------
F.YELLOW, F.GREY, F.WHITE, F.GREEN, F.RED, F.BLUE = "|cffffd060", "|cff909090", "|cffffffff", "|cff80e080", "|cffff8060", "|cff80c0e0"

-- Lines for a tooltip of an item or spell name (or nil when there are none).
function F.TipLines(kind, name)
  local k = norm(name)
  if not k then return nil end
  local list = (kind == "spell" and F.TIP_SPELLS or F.TIP_ITEMS)[k]
  if not list then return nil end
  local out = {}
  for _, t in ipairs(list) do
    local e = t.entry
    local line = "Fixbook: " .. t.text
    if e.src == "report" then line = line .. " (player report, not confirmed)" end
    out[#out + 1] = line
    if e.stale == "blizzard" then out[#out + 1] = "Blizzard: the game's own tooltip is not updated yet."
    elseif e.stale == "report" then out[#out + 1] = "Players report the game's own tooltip is not updated yet." end
  end
  return out
end

local function tipAllowed() return db ~= nil and db.opts.tooltip and not F.Paused() end

function F.AddTip(tip, kind, name)
  if not tipAllowed() or type(tip) ~= "table" or type(tip.AddLine) ~= "function" then return 0 end
  local lines = F.TipLines(kind, name)
  if not lines then return 0 end
  for i, l in ipairs(lines) do
    if i == 1 or l:find("^Fixbook") then pcall(tip.AddLine, tip, l, 1, 0.82, 0.38, true)
    else pcall(tip.AddLine, tip, l, 0.6, 0.6, 0.6, true) end
  end
  return #lines
end

-- The item tooltip: the name from the tooltip data (12.x) or from the tooltip's item (classic).
function F.OnItemTooltip(tip, data)
  if not tipAllowed() then return end
  local name
  local id = type(data) == "table" and num(data.id) or nil
  if id then name = itemNameByID(id) end
  if not name and type(tip) == "table" and type(tip.GetItem) == "function" then
    local ok, n, link = pcall(tip.GetItem, tip)
    if ok then
      name = norm(n) or F.LinkName(link)
      if name and not F.TIP_ITEMS[name] then name = idName(F.LinkID(link), name) or name end
    end
  end
  if name then F.AddTip(tip, "item", name) end
end

function F.OnSpellTooltip(tip, data)
  if not tipAllowed() then return end
  local name
  local id = type(data) == "table" and num(data.id) or nil
  if id then name = F.SpellName(id) end
  if not name and type(tip) == "table" and type(tip.GetSpell) == "function" then
    local ok, n, a, b = pcall(tip.GetSpell, tip)
    if ok then
      name = str(n)
      local sid = num(b) or num(a)
      if not name and sid then name = F.SpellName(sid) end
    end
  end
  if name then F.AddTip(tip, "spell", name) end
end

function F.InstallTooltips()
  if F.tipHooked then return end
  F.tipHooked = true
  local function want(tip) return tip == G("GameTooltip") or tip == G("ItemRefTooltip") end
  local P, E = G("TooltipDataProcessor"), G("Enum")
  if type(P) == "table" and P.AddTooltipPostCall and E and type(E.TooltipDataType) == "table" then
    if E.TooltipDataType.Item then
      pcall(P.AddTooltipPostCall, E.TooltipDataType.Item, function(tip, data)
        if want(tip) then pcall(F.OnItemTooltip, tip, data) end
      end)
    end
    if E.TooltipDataType.Spell then
      pcall(P.AddTooltipPostCall, E.TooltipDataType.Spell, function(tip, data)
        if want(tip) then pcall(F.OnSpellTooltip, tip, data) end
      end)
    end
    return
  end
  for _, tip in ipairs({ G("GameTooltip"), G("ItemRefTooltip") }) do
    if type(tip) == "table" and tip.HookScript then
      pcall(tip.HookScript, tip, "OnTooltipSetItem", function(t) pcall(F.OnItemTooltip, t) end)
      pcall(tip.HookScript, tip, "OnTooltipSetSpell", function(t) pcall(F.OnSpellTooltip, t) end)
    end
  end
end

-- Recipes: read while a profession window is open -------------------------------------------------------------------------
F.WATCH_RECIPES = { tailoring = { "mooncloth boots" } }

-- The open profession, normalized; nil when unknown.
function F.OpenProfession()
  -- another player's linked list, the guild's list or an NPC's crafting list is not yours
  for _, fname in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
    local fn = NS("C_TradeSkillUI", fname) or (fname ~= "IsNPCCrafting" and G(fname)) or nil
    if fn then
      local ok, v = pcall(fn)
      if not ok or isSecret(v) or v == true or v == 1 then return nil end
    end
  end
  local info = call(NS("C_TradeSkillUI", "GetBaseProfessionInfo"))
  if type(info) == "table" then
    local n = norm(info.professionName)
    if n then return n end
  end
  local n = norm(call(G("GetTradeSkillLine")))
  if n and n ~= "unknown" then return n end
  return nil
end

-- Reads the open profession's recipe list for the watched recipes. A recipe seen is known (or not, by its learned
-- flag); a watched recipe not seen in a whole list is "not seen". Partial or empty lists conclude nothing.
function F.ScanRecipes()
  if not me or inCombat() then return false end
  local prof = F.OpenProfession()
  local watch = prof and F.WATCH_RECIPES[prof]
  if not watch then return false end
  local found, complete, count = {}, true, 0
  local ids = call(NS("C_TradeSkillUI", "GetAllRecipeIDs"))
  local gi = NS("C_TradeSkillUI", "GetRecipeInfo")
  if type(ids) == "table" and gi then
    for i = 1, math.min(#ids, 2000) do
      local r = call(gi, ids[i])
      if type(r) ~= "table" then complete = false
      else
        local n = norm(r.name)
        if n then
          count = count + 1
          local learned = bool(r.learned)
          if learned == nil then complete = false
          elseif learned or found[n] == nil then found[n] = learned end
        else complete = false end
      end
    end
  else
    local gn, gt = G("GetNumTradeSkills"), G("GetTradeSkillInfo")
    local n = num(call(gn))
    if not n or type(gt) ~= "function" then return false end
    for i = 1, math.min(math.floor(n), 2000) do
      local ok, name, kind, _, expanded = pcall(gt, i)
      if not ok then complete = false
      elseif kind == "header" or kind == "subheader" then
        if bool(expanded) == false then complete = false end
      else
        local nm = norm(name)
        if nm then count = count + 1; found[nm] = true else complete = false end
      end
    end
  end
  if count == 0 then return false end
  local t = now()
  for _, w in ipairs(watch) do
    if found[w] ~= nil then me.recipes[w] = { known = found[w], at = t }
    elseif complete then me.recipes[w] = { known = false, at = t } end
  end
  F.MarkDirty()
  return true
end

-- Zone lines ------------------------------------------------------------------------------------------------------------------
function F.LoginQuiet() return session.quietUntil ~= nil and clockNow() < session.quietUntil end
function F.StartLoginQuiet()
  local t = clockNow()
  session.quietUntil = t > 0 and (t + F.LOGIN_QUIET) or nil
end

-- Entries for the zone you are in that this character was not told about yet: one line, then never again for them.
function F.CheckZone()
  if not me or not db or F.Paused() or not db.opts.notify or inCombat() or F.LoginQuiet() then return 0 end
  local where = F.Where()
  local list = {}
  for _, e in ipairs(F.ENTRIES) do
    if e.who and e.who.zones and not me.told[e.id] and not F.Seen(e) then
      local fits = true
      if e.who.faction then
        local fac = F.Faction()
        fits = fac ~= nil and fac == e.who.faction
      end
      if fits then
        for _, z in ipairs(e.who.zones) do
          if where[norm(z)] then list[#list + 1] = e; break end
        end
      end
    end
  end
  if #list == 0 then return 0 end
  for _, e in ipairs(list) do me.told[e.id] = true end
  local label = F.WhereLabel() or "this zone"
  local first = list[1]
  local more = #list > 1 and (" and " .. (#list - 1) .. " more") or ""
  say(plural(#list, "recent hotfix", "recent hotfixes") .. " for " .. label .. ": " .. first.title .. " ("
    .. F.ShortDate(first.date) .. ")" .. more .. ". /fixes here")
  return #list
end

function F.OnZone(quiet)
  session.zoneToken = session.zoneToken + 1
  local tok = session.zoneToken
  F.MarkDirty()
  if quiet then return end
  after(F.SETTLE, function()
    if tok ~= session.zoneToken then return end
    F.CheckZone()
  end)
end

-- Alts --------------------------------------------------------------------------------------------------------------------------
function F.CharKey()
  local name = str(call(G("UnitName"), "player"))
  local realm = str(call(G("GetNormalizedRealmName"))) or (str(call(G("GetRealmName"))) or ""):gsub("[%s%-]", "")
  if not name then return nil end
  if realm == "" then return name end
  return name .. "-" .. realm
end

-- Keeps this character's counts for the alts list. Only a complete read is stored (an unread part is not "nothing").
function F.SaveSummary(ctx, counts)
  if not db or not ctx or not counts then return false end
  if not ctx.class or not ctx.level or not ctx.profs or not ctx.quests or not ctx.bagsOk then return false end
  local key = F.CharKey()
  if not key then return false end
  local t = now()
  if t <= 0 then return false end
  db.chars[key] = { class = ctx.class, level = ctx.level, you = counts.you, todo = counts.todo, check = counts.check, at = t }
  local n, oldest, oldKey = 0, nil, nil
  for k, c in pairs(db.chars) do
    n = n + 1
    if not oldest or c.at < oldest then oldest, oldKey = c.at, k end
  end
  if n > F.MAX_ALTS and oldKey then db.chars[oldKey] = nil end
  return true
end

-- Saved variables ------------------------------------------------------------------------------------------------------------------
F.DEFAULTS = { tooltip = true, notify = true }

function F.Sanitize(raw)
  local d = type(raw) == "table" and raw or {}
  local out = { v = 1, opts = {}, chars = {} }
  local o = type(d.opts) == "table" and d.opts or {}
  for k, v in pairs(F.DEFAULTS) do
    if type(o[k]) == "boolean" then out.opts[k] = o[k] else out.opts[k] = v end
  end
  local n = 0
  if type(d.chars) == "table" then
    for k, c in pairs(d.chars) do
      if n >= F.MAX_ALTS then break end
      if type(k) == "string" and #k <= 64 and type(c) == "table" and type(c.class) == "string" and CLASS_NAMES[c.class] then
        local lv, you, todo, check, at = num(c.level), num(c.you), num(c.todo), num(c.check), num(c.at)
        if lv and you and todo and at and lv >= 1 and lv <= F.CAP and you >= 0 and you <= 1000 and todo >= 0
          and todo <= 1000 and at > 0 then
          out.chars[k] = { class = c.class, level = math.floor(lv), you = math.floor(you), todo = math.floor(todo),
            check = (check and check >= 0 and check <= 1000) and math.floor(check) or 0, at = math.floor(at) }
          n = n + 1
        end
      end
    end
  end
  return out
end

function F.SanitizeChar(raw)
  local d = type(raw) == "table" and raw or {}
  local out = { seen = {}, told = {}, recipes = {} }
  if d.paused == true then out.paused = true end
  for _, key in ipairs({ "seen", "told" }) do
    if type(d[key]) == "table" then
      for id, v in pairs(d[key]) do
        if type(id) == "string" and F.BY_ID[id] and v == true then out[key][id] = true end
      end
    end
  end
  if type(d.bank) == "table" and type(d.bank.names) == "table" then
    local at = num(d.bank.at)
    if at and at > 0 then
      local names, n = {}, 0
      for k, v in pairs(d.bank.names) do
        if n >= F.MAX_BANK then break end
        if type(k) == "string" and v == true and F.TRACKED[k] then names[k] = true; n = n + 1 end
      end
      out.bank = { at = math.floor(at), names = names }
    end
  end
  if type(d.recipes) == "table" then
    for _, list in pairs(F.WATCH_RECIPES) do
      for _, w in ipairs(list) do
        local r = d.recipes[w]
        if type(r) == "table" and type(r.known) == "boolean" and num(r.at) and r.at > 0 then
          out.recipes[w] = { known = r.known, at = math.floor(r.at) }
        end
      end
    end
  end
  return out
end

function F.Init()
  FixbookDB = F.Sanitize(FixbookDB)
  FixbookCharDB = F.SanitizeChar(FixbookCharDB)
  db, me = FixbookDB, FixbookCharDB
  F.db, F.me = db, me
  session.ctx = nil
  session.dirty = true
end

-- Text for the views -----------------------------------------------------------------------------------------------------------------
function F.Stale()
  local t = now()
  return t > 0 and t - F.DATA_AT > F.STALE_DAYS * 86400
end

function F.SourceText(e)
  if e.src == "report" then
    return "Player report, not confirmed by Blizzard" .. (e.ref and (": " .. e.ref) or "") .. "."
  end
  local s = "Blizzard hotfix notes, " .. F.ShortDate(e.date) .. ": " .. F.SOURCE
  if e.ref then s = s .. "; players: " .. e.ref end
  return s .. "."
end

F.CHECK_LABEL = { todo = "To do", check = "Check", done = "Done", later = "Not yet", unknown = "Unknown", info = "Note" }
F.CHECK_COLOUR = { todo = F.RED, check = F.YELLOW, done = F.GREEN, later = F.GREY, unknown = F.GREY, info = F.GREY }

-- The lines of one entry: { text, colour }.
function F.EntryLines(row, isNew)
  local e = row.entry
  local out = {}
  local tag = isNew and (F.GREEN .. "[new] |r") or ""
  local who = ""
  if row.state == "all" then who = F.GREY .. " (everyone)|r"
  elseif row.state == "unknown" then who = F.GREY .. " (could not check whether it concerns you)|r" end
  out[#out + 1] = { tag .. F.YELLOW .. F.ShortDate(e.date) .. "|r  " .. e.title .. who, F.WHITE }
  if row.state == "you" and #row.reasons > 0 then
    out[#out + 1] = { "Why you: " .. table.concat(row.reasons, "; ") .. ".", F.BLUE }
  end
  if row.check then
    local c = row.check
    out[#out + 1] = { (F.CHECK_LABEL[c.state] or "?") .. ": " .. c.text, F.CHECK_COLOUR[c.state] or F.GREY }
  end
  out[#out + 1] = { e.text, F.GREY }
  out[#out + 1] = { F.SourceText(e), F.GREY }
  return out
end

F.VIEWS = { "you", "todo", "here", "everyone", "all", "alts" }
F.VIEW_TITLES = { you = "For you", todo = "To do", here = "Here", everyone = "For everyone", all = "All entries", alts = "Alts" }

function F.StatusLine(counts)
  local parts = {}
  parts[#parts + 1] = F.Paused() and "paused on this character" or "on"
  if counts then
    parts[#parts + 1] = plural(counts.you, "entry", "entries") .. " for you"
    if counts.new > 0 then parts[#parts + 1] = counts.new .. " new" end
    parts[#parts + 1] = plural(counts.todo, "thing") .. " to do"
    if counts.check > 0 then parts[#parts + 1] = plural(counts.check, "thing") .. " to check" end
  else
    parts[#parts + 1] = "your character cannot be read right now"
  end
  parts[#parts + 1] = "hotfixes of Dec 1-" .. F.ShortDate(F.DATA_DATE):match("%d+$") .. ", 2026"
  if F.Stale() then parts[#parts + 1] = "newer hotfixes are not included: update Fixbook" end
  return table.concat(parts, "; ")
end

function F.AltsText()
  local out = {}
  local list = {}
  for k, c in pairs(db.chars) do list[#list + 1] = { key = k, c = c } end
  table.sort(list, function(a, b) return a.key < b.key end)
  if #list == 0 then return { F.GREY .. "No character read yet. Each character is read when you open /fixes on it.|r" } end
  local mine = F.CharKey()
  for _, x in ipairs(list) do
    local c = x.c
    local line = (x.key == mine and (F.GREEN .. "> |r") or "  ") .. F.WHITE .. x.key .. "|r " .. F.GREY .. "("
      .. c.level .. " " .. (CLASS_NAMES[c.class] or c.class) .. ")|r: " .. plural(c.you, "entry", "entries")
      .. ", " .. plural(c.todo, "thing") .. " to do"
    if c.check and c.check > 0 then line = line .. ", " .. c.check .. " to check" end
    out[#out + 1] = line .. F.GREY .. " (read " .. F.Ago(now() - c.at) .. ")|r"
  end
  out[#out + 1] = ""
  out[#out + 1] = F.GREY .. "Counts are from each character's last read; bags, quests and recipes may have changed since.|r"
  return out
end

-- The text of a view. snap: ids that were new when the window opened.
function F.ViewText(view, snap)
  local ctx = F.Context()
  local out = {}
  local rows, counts
  if ctx then rows, counts = F.Evaluate(ctx) end
  out[#out + 1] = F.YELLOW .. F.StatusLine(counts) .. ".|r"
  out[#out + 1] = ""
  if view == "alts" then
    for _, l in ipairs(F.AltsText()) do out[#out + 1] = l end
    return table.concat(out, "\n"), counts, rows, ctx
  end
  if not rows then
    out[#out + 1] = F.GREY .. "Fixbook reads your character out of combat. Try again in a moment.|r"
    return table.concat(out, "\n"), counts, rows, ctx
  end
  local list = F.ViewRows(view, rows)
  if #list == 0 then
    local empty = {
      you = "No entry concerns this character beyond the ones for everyone.",
      todo = "Nothing to do or check for this character.",
      here = "No recent hotfix for " .. (ctx.whereLabel or "this zone") .. ".",
      everyone = "No entry for everyone.",
      all = "No entries.",
    }
    out[#out + 1] = F.GREY .. (empty[view] or "Nothing here.") .. "|r"
  end
  for _, r in ipairs(list) do
    local isNew = snap ~= nil and snap[r.entry.id] == true
    for _, l in ipairs(F.EntryLines(r, isNew)) do out[#out + 1] = l[2] .. l[1] .. "|r" end
    out[#out + 1] = ""
  end
  if view == "you" and counts and counts.unknown > 0 then
    out[#out + 1] = F.GREY .. plural(counts.unknown, "entry", "entries") .. " could not be checked (a part of your "
      .. "character could not be read); they are in All entries.|r"
  end
  out[#out + 1] = F.GREY .. "Fixbook carries Blizzard's WoW: Forever hotfix notes of December 1-9, 2026. Quest, item and "
    .. "zone names are matched in English. Player reports are marked as such.|r"
  return table.concat(out, "\n"), counts, rows, ctx
end

-- One entry as copyable plain text.
function F.CopyText(e)
  local ctx = F.Context()
  local state, reasons = F.Match(e, ctx)
  local row = { entry = e, state = state, reasons = reasons }
  row.check = F.Check(e, ctx, state, reasons)
  local out = { "WoW: Forever hotfix" }
  for _, l in ipairs(F.EntryLines(row, false)) do out[#out + 1] = l[1] end
  return F.Plain(table.concat(out, "\n"))
end

-- Search: exact id or title first, then every word in title, text or date.
function F.Find(query)
  query = trim(str(query) or ""):lower()
  if query == "" then return {} end
  local e = F.BY_ID[query]
  if e then return { e } end
  for _, x in ipairs(F.ENTRIES) do if x.title:lower() == query then return { x } end end
  local hits, words = {}, {}
  for w in query:gmatch("%S+") do words[#words + 1] = w end
  for _, x in ipairs(F.ENTRIES) do
    local hay = (x.id .. " " .. x.title .. " " .. x.text .. " " .. x.cat .. " " .. F.ShortDate(x.date)):lower()
    local all = true
    for _, w in ipairs(words) do if not hay:find(w, 1, true) then all = false; break end end
    if all then hits[#hits + 1] = x end
  end
  return hits
end

-- State changes ------------------------------------------------------------------------------------------------------------------------
function F.SetPaused(p)
  me.paused = p and true or nil
  if p then
    if F.HideAll then F.HideAll() end
    say("paused on this character: no zone lines and no tooltip lines. /fixes on to resume.")
  else
    say("on: tooltip lines and zone lines are back.")
  end
end

-- Opening the window marks this character's entries as seen; the [new] tags stay until it closes.
function F.SnapNew()
  local ctx = F.Context()
  if not ctx then return nil end
  local snap = {}
  local rows = F.Evaluate(ctx)
  for _, r in ipairs(rows) do
    if r.state == "you" and not F.Seen(r.entry) then snap[r.entry.id] = true; F.MarkSeen(r.entry.id) end
  end
  return snap
end

-- Slash ---------------------------------------------------------------------------------------------------------------------------------
F.HELP = {
  "/fixes - the window: hotfixes for this character, with reasons   /fixes status",
  "/fixes you | todo | here | everyone | all | alts - open that list",
  "/fixes find <words> - search   /fixes show <id> - one entry   /fixes copy <id> - copyable text",
  "/fixes tooltip on|off - lines on changed items and spells   /fixes notify on|off - one line in a changed zone",
  "/fixes reset - mark every entry new again   /fixes off | on - pause or resume on this character",
}

local function onOff(arg, cur)
  if arg == "on" then return true elseif arg == "off" then return false end
  return not cur
end

local function listLine(e) return F.ShortDate(e.date) .. ": " .. e.title .. F.GREY .. " (/fixes show " .. e.id .. ")|r" end
F.ListLine = listLine

local function pick(arg)
  local hits = F.Find(arg)
  if #hits == 1 then return hits[1] end
  if #hits == 0 then say("no entry matches \"" .. F.Cut(arg, 40) .. "\". /fixes find <words>"); return nil end
  say(plural(#hits, "entry", "entries") .. " match:")
  for i, e in ipairs(hits) do if i > 8 then break end say(listLine(e)) end
  return nil
end

function F.Slash(input)
  if not me then return end
  local raw = trim(str(input) or "")
  local cmd, arg = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  arg = arg or ""
  local larg = arg:lower()
  if cmd == "off" or cmd == "pause" then F.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then F.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(F.HELP) do say(l) end
  elseif cmd == "status" then
    if inCombat() then say(F.StatusLine(nil) .. "."); return end
    local ctx = F.Context()
    local counts
    if ctx then local _; _, counts = F.Evaluate(ctx) end
    say(F.StatusLine(counts) .. ".")
  elseif cmd == "" or F.VIEW_TITLES[cmd] then
    if inCombat() then say("after combat."); return end
    local view = cmd ~= "" and cmd or nil
    if F.Toggle then F.Toggle(view) else
      local text = F.ViewText(view or "you")
      say(text)
    end
  elseif cmd == "find" then
    if arg == "" then say("usage: /fixes find <words>"); return end
    local hits = F.Find(larg)
    if #hits == 0 then say("no entry matches \"" .. F.Cut(arg, 40) .. "\"."); return end
    for i, e in ipairs(hits) do
      if i > 8 then say("...and " .. plural(#hits - 8, "more entry", "more entries")); break end
      say(listLine(e))
    end
  elseif cmd == "show" or cmd == "copy" then
    if arg == "" then say("usage: /fixes " .. cmd .. " <id or words>"); return end
    local e = pick(larg)
    if not e then return end
    if inCombat() then say("after combat."); return end
    if cmd == "copy" and F.ShowCopy then F.ShowCopy(F.CopyText(e))
    else
      F.MarkSeen(e.id)
      for _, l in ipairs(F.EntryLines((function()
        local ctx = F.Context()
        local st, rs = F.Match(e, ctx)
        return { entry = e, state = st, reasons = rs, check = F.Check(e, ctx, st, rs) }
      end)(), false)) do say(l[2] .. l[1] .. "|r") end
    end
  elseif cmd == "tooltip" or cmd == "notify" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
  elseif cmd == "reset" then
    if larg == "confirm" or (session.clearAsk and clockNow() - session.clearAsk <= 10) then
      session.clearAsk = nil
      me.seen, me.told = {}, {}
      say("every entry is new again on this character.")
      F.MarkDirty()
    else
      session.clearAsk = clockNow()
      say("this marks every entry as new on this character. Type /fixes reset again within 10 s to confirm.")
    end
  elseif cmd == "test" then
    local lines = F.TipLines("item", "Major Healthstone")
    say("sample tooltip line: " .. ((lines and lines[1]) or "?"))
  else
    for _, l in ipairs(F.HELP) do say(l) end
  end
end

-- /fixes is claimed only at login and only if no other addon uses it; /fixbook always.
function F.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = G("hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= F.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "FIXBOOK" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function F.RegisterSlash(claim)
  SLASH_FIXBOOK1 = "/fixbook"
  if claim and SLASH_FIXBOOK2 == nil and not F.SlashTaken("/fixes") then SLASH_FIXBOOK2 = "/fixes" end
  SlashCmdList.FIXBOOK = F.Slash
end

-- Events -----------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
F.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA",
  "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP", "BAG_UPDATE_DELAYED", "PLAYER_EQUIPMENT_CHANGED",
  "QUEST_LOG_UPDATE", "SKILL_LINES_CHANGED", "SPELLS_CHANGED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED",
  "PLAYERBANKSLOTS_CHANGED", "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED", "GET_ITEM_INFO_RECEIVED", "PLAYER_LOGOUT" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

local DIRTY = { BAG_UPDATE_DELAYED = true, PLAYER_EQUIPMENT_CHANGED = true, QUEST_LOG_UPDATE = true,
  SKILL_LINES_CHANGED = true, SPELLS_CHANGED = true, PLAYER_LEVEL_UP = true, NEW_RECIPE_LEARNED = true,
  GET_ITEM_INFO_RECEIVED = true }   -- an item that was still loading can now be named

function F.OnEvent(_, event, ...)
  -- the combat flag first, before any pause or off check
  if event == "PLAYER_REGEN_DISABLED" then session.combat = true
  elseif event == "PLAYER_REGEN_ENABLED" then session.combat = false end
  if event == "ADDON_LOADED" then
    local name = ...
    if isSecret(name) or name ~= "Fixbook" then return end
    F.Init()
    F.StartLoginQuiet()
    F.RegisterSlash(false)
    F.InstallTooltips()
    if F.InitUI then F.InitUI() end
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = ask(G("InCombatLockdown")) == true
    F.StartLoginQuiet()
    F.RegisterSlash(true)
  elseif event == "PLAYER_ENTERING_WORLD" then
    local login, reload = ...
    local quiet = bool(login) == true or bool(reload) == true
    if quiet then F.StartLoginQuiet() end
    F.OnZone(quiet)
  elseif event == "ZONE_CHANGED_NEW_AREA" then F.OnZone(false)
  elseif event == "PLAYER_REGEN_DISABLED" then
    if F.HideForCombat then F.HideForCombat() end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if session.bankOpen then F.ScanBank() end
  elseif DIRTY[event] then
    F.MarkDirty()
    -- an item moved into or out of a bank bag fires only bag events: the bank cache is read again while it is open
    if event == "BAG_UPDATE_DELAYED" and session.bankOpen then F.ScanBank() end
  elseif event == "BANKFRAME_OPENED" then session.bankOpen = true; F.ScanBank()
  elseif event == "PLAYERBANKSLOTS_CHANGED" then if session.bankOpen then F.ScanBank() end
  elseif event == "BANKFRAME_CLOSED" then session.bankOpen = false
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" then F.ScanRecipes()
  elseif event == "PLAYER_LOGOUT" then
    if not inCombat() then
      local ctx = F.ReadContext()
      local _, counts = F.Evaluate(ctx)
      F.SaveSummary(ctx, counts)
    end
  end
end
f:SetScript("OnEvent", function(...)
  local ok, err = pcall(F.OnEvent, ...)
  if not ok and F.debug then say("error: " .. tostring(err)) end
end)

F.BuildIndex()
