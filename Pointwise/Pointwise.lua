-- Pointwise: unspent talent points, and getting your build back after a respec.
-- Reads talents through the classic functions or, on the Forever client, C_Traits.
-- Out of combat, one line after a level up (and at login) when you have unspent talent points. /points shows your
-- points per tree. /points save <name> stores your current build; after a respec, /points next <name> lists the talents
-- still missing from it, top tier first. Nothing is learned for you. Per character.
Pointwise = {}
local P = Pointwise
P.VERSION = "0.2.6"
P.CMD = "/points"   -- the command shown in help; /pointwise when another addon already owns /points

-- Is a slash command free (not used by the game or another addon)?
function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.POINTWISE then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "POINTWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /pointwise always; the short /points only when nothing else uses it
function P.RegisterSlash()
  SLASH_POINTWISE1 = "/pointwise"
  if P.SlashFree("/points") then SLASH_POINTWISE2 = "/points"; P.CMD = "/points" else SLASH_POINTWISE2 = nil; P.CMD = "/pointwise" end
end
P.MIN_LEVEL = 10

local pending

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff60d0a0Pointwise|r " .. msg) end
P.print = print_

-- Paused on this character (/points off): no reminders. Kept in this character's entry.
function P.Paused() return P.char and P.char.paused and true or false end

-- Forever client: talents live in C_Traits / C_ClassTalents (one config, nodes with ranks). Every call is
-- protected, so a missing or different function only means "no talent data", never a Lua error.
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  local ok, a = pcall(f, ...)
  if ok and not (issecretvalue and issecretvalue(a)) then return a end
end

function P.TraitConfig()
  local CT, T = C_ClassTalents, C_Traits
  if not (T and T.GetConfigInfo and T.GetTreeNodes and T.GetNodeInfo) then return nil end
  local id = CT and call(CT.GetActiveConfigID)
  if not id then return nil end
  local info = call(T.GetConfigInfo, id)
  if not (info and type(info.treeIDs) == "table" and #info.treeIDs > 0) then return nil end
  return id, info.treeIDs
end

local function nodeName(cfg, node)
  local T = C_Traits
  local entry = node.entryIDs and node.entryIDs[1]
  local e = entry and call(T.GetEntryInfo, cfg, entry)
  local def = e and e.definitionID and call(T.GetDefinitionInfo, e.definitionID)
  if not def then return nil end
  if type(def.overrideName) == "string" and def.overrideName ~= "" then return def.overrideName end
  local sid = def.spellID or def.overriddenSpellID
  if not sid then return nil end
  return (C_Spell and C_Spell.GetSpellName and call(C_Spell.GetSpellName, sid)) or (GetSpellInfo and call(GetSpellInfo, sid))
end

-- { tabs = { { name, spent, talents = { {key, name, tier, rank, max, x} } } } } from C_Traits, or nil.
-- Trees are the config's tree IDs; a single tree split into sub-trees is split the same way. Tiers are the
-- distinct rows (posY) of each tree, top first.
function P.TraitBuild()
  local cfg, trees = P.TraitConfig()
  if not cfg then return nil end
  local T = C_Traits
  local groups, order = {}, {}
  local function group(k, name)
    if not groups[k] then groups[k] = { name = name, talents = {} }; order[#order + 1] = k end
    return groups[k]
  end
  for ti, tree in ipairs(trees) do
    for _, nodeID in ipairs(call(T.GetTreeNodes, tree) or {}) do
      local n = call(T.GetNodeInfo, cfg, nodeID)
      if n and n.ID and n.ID ~= 0 and n.isVisible ~= false and (n.maxRanks or 0) > 0 then
        local name = nodeName(cfg, n)
        if name then
          local k, gname = "t" .. ti, nil
          if #trees == 1 and n.subTreeID then
            k = "s" .. n.subTreeID
            local st = T.GetSubTreeInfo and call(T.GetSubTreeInfo, cfg, n.subTreeID)
            gname = st and st.name
          end
          local g = group(k, gname)
          g.talents[#g.talents + 1] = { key = "n" .. n.ID, name = name, y = n.posY or 0, x = n.posX or 0,
            rank = n.ranksPurchased or n.currentRank or 0, max = n.maxRanks or 0 }
        end
      end
    end
  end
  if #order == 0 then return nil end
  local out = { tabs = {} }
  for i, k in ipairs(order) do
    local g = groups[k]
    local rows, seen = {}, {}
    for _, tl in ipairs(g.talents) do if not seen[tl.y] then seen[tl.y] = true; rows[#rows + 1] = tl.y end end
    table.sort(rows)
    local tierOf, spent = {}, 0
    for r, y in ipairs(rows) do tierOf[y] = r end
    for _, tl in ipairs(g.talents) do tl.tier = tierOf[tl.y]; spent = spent + tl.rank end
    table.sort(g.talents, function(a, b) if a.tier ~= b.tier then return a.tier < b.tier end return a.x < b.x end)
    out.tabs[i] = { name = g.name or ("Tree " .. i), spent = spent, talents = g.talents }
  end
  return out, cfg, trees
end

function P.Unspent()
  local n = UnitCharacterPoints and call(UnitCharacterPoints, "player")
  if type(n) == "number" then return n end
  local cfg, trees = P.TraitConfig()
  if cfg and C_Traits.GetTreeCurrencyInfo then
    local c = call(C_Traits.GetTreeCurrencyInfo, cfg, trees[1], false)
    local first = type(c) == "table" and c[1]
    if first and type(first.quantity) == "number" then return first.quantity end
  end
  return 0
end

function P.HasTrees()
  if GetNumTalentTabs and GetTalentInfo and (call(GetNumTalentTabs) or 0) > 0 then return true end
  return P.TraitBuild() ~= nil
end

-- Tab name and points spent, for both the classic and the newer return layout.
function P.Tab(t)
  local a, b, c, _, e = GetTalentTabInfo(t)
  if type(a) == "number" then return b, e or 0 end   -- id, name, description, icon, pointsSpent
  return a, c or 0                                    -- name, icon, pointsSpent
end

-- Current build: { [tab] = { [index] = { key, name, tier, rank, max } } }. Keys are "tab:index" with the classic
-- functions and "n<nodeID>" with C_Traits; a saved build only matches the kind it was saved from.
function P.Build()
  local out = {}
  if GetNumTalentTabs and GetTalentInfo and (call(GetNumTalentTabs) or 0) > 0 then
    for t = 1, GetNumTalentTabs() do
      out[t] = {}
      for i = 1, (GetNumTalents and GetNumTalents(t) or 0) do
        local name, _, tier, _, rank, max = GetTalentInfo(t, i)
        if name then out[t][i] = { key = t .. ":" .. i, name = name, tier = tier or 0, rank = rank or 0, max = max or 0 } end
      end
    end
    return out
  end
  local tb = P.TraitBuild()
  if tb then for t, tab in ipairs(tb.tabs) do out[t] = tab.talents end end
  return out
end

-- Tree names and points spent: { {name, spent} }.
function P.Trees()
  local out = {}
  if GetNumTalentTabs and GetTalentTabInfo and (call(GetNumTalentTabs) or 0) > 0 then
    for t = 1, GetNumTalentTabs() do
      local name, spent = P.Tab(t)
      out[t] = { name = name or ("Tree " .. t), spent = spent or 0 }
    end
    return out
  end
  local tb = P.TraitBuild()
  if tb then for t, tab in ipairs(tb.tabs) do out[t] = { name = tab.name, spent = tab.spent } end end
  return out
end

function P.Save(name, force)
  local b = P.Build()
  local plan, names, total = {}, {}, 0
  for _, list in pairs(b) do
    for _, tl in pairs(list) do if tl.rank > 0 then plan[tl.key] = tl.rank; names[tl.key] = tl.name; total = total + tl.rank end end
  end
  -- right after a respec nothing is spent: never overwrite a saved build with an empty one by accident
  local old = P.char.builds[name]
  if total == 0 and old and (old.total or 0) > 0 and not force then return nil, old.total end
  P.char.builds[name] = { ranks = plan, names = names, total = total }
  return total
end

-- Talents where the current rank is below the saved one: { tab, index, name, tier, rank, want }, by tier then tab.
-- Second value: how many saved talents could not be found in the trees the client shows now (a build saved while the
-- client read talents another way, or one that changed). They are matched by name where possible.
function P.Next(name)
  local plan = P.char.builds[name]
  if not plan then return nil end
  local b, out, byKey, byName = P.Build(), {}, {}, {}
  for t, list in pairs(b) do
    for i, tl in pairs(list) do
      byKey[tl.key] = { t, i, tl }
      if tl.name then byName[tl.name] = byName[tl.name] or { t, i, tl } end
    end
  end
  local missing = 0
  for key, want in pairs(plan.ranks) do
    local hit = byKey[key] or (plan.names and plan.names[key] and byName[plan.names[key]])
    local tl = hit and hit[3]
    if not tl then missing = missing + 1
    elseif tl.rank < want then out[#out + 1] = { tab = hit[1], index = hit[2], name = tl.name, tier = tl.tier, rank = tl.rank, want = want } end
  end
  table.sort(out, function(a, c)
    if a.tier ~= c.tier then return a.tier < c.tier end
    if a.tab ~= c.tab then return a.tab < c.tab end
    return a.index < c.index
  end)
  return out, missing
end

function P.Remind()
  pending = nil
  if P.Paused() then return false end
  if not P.db.remind or (UnitLevel("player") or 0) < P.MIN_LEVEL then return false end
  local n = P.Unspent()
  if n <= 0 then return false end
  if InCombatLockdown and InCombatLockdown() then pending = true; return false end
  print_(string.format("|cffffd060%d unspent talent point%s|r. Press N to spend %s.", n, n == 1 and "" or "s", n == 1 and "it" or "them"))
  return true
end

local function help()
  print_(P.CMD .. "  trees  ·  " .. P.CMD .. " save <name>  ·  " .. P.CMD .. " next <name>  ·  " .. P.CMD .. " builds  ·  " .. P.CMD .. " remind on|off")
  print_(P.CMD .. " off  pause Pointwise on this character (no reminders)  ·  " .. P.CMD .. " on  resume")
end

function P.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  local bname = rest ~= "" and rest:lower() or "default"
  if cmd == "off" or cmd == "pause" then
    P.char.paused = true; pending = nil
    print_("Paused on this character. " .. P.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    P.char.paused = false
    print_("Resumed.")
  elseif cmd == "" and P.Paused() then print_("paused – " .. P.CMD .. " on to resume")
  elseif cmd == "help" then help()
  elseif (cmd == "" or cmd == "save" or cmd == "next") and not P.HasTrees() then
    -- No talent data yet (for example before the talent window was ever opened); the reminder still works.
    local n = P.Unspent()
    print_("No talent trees to read right now. Open the talent window (N) once, then try again." .. (n > 0 and string.format("  |cffffd060(%d unspent)|r", n) or ""))
  elseif cmd == "remind" then P.db.remind = rest:lower() ~= "off"; print_("Reminder " .. (P.db.remind and "on" or "off"))
  elseif cmd == "save" then
    local n, had = P.Save(bname)
    if not n then
      print_(string.format("No talent points are spent right now, so \"%s\" (%d points) was kept. Spend your points first, or save under another name.", bname, had))
    else
      print_(string.format("Saved build \"%s\" (%d points).", bname, n))
    end
  elseif cmd == "builds" then
    local names = {}
    for n in pairs(P.char.builds) do names[#names + 1] = n end
    table.sort(names)
    for _, n in ipairs(names) do print_(string.format("   %s: %d points", n, P.char.builds[n].total)) end
    if #names == 0 then print_("No saved builds. " .. P.CMD .. " save <name> stores the current one.") end
  elseif cmd == "forget" then
    if P.char.builds[bname] then P.char.builds[bname] = nil; print_("Forgot \"" .. bname .. "\".") else print_("No build \"" .. bname .. "\".") end
  elseif cmd == "next" then
    local list, missing = P.Next(bname)
    if not list then print_("No build \"" .. bname .. "\". " .. P.CMD .. " builds lists them."); return end
    local note = missing > 0 and string.format(" |cffff8040%d saved talent%s not found in your trees now|r: save the build again after spending.", missing, missing == 1 and " was" or "s were") or ""
    if #list == 0 then
      if missing > 0 then print_("Cannot tell if your talents match \"" .. bname .. "\":" .. note) else print_("Your talents match \"" .. bname .. "\".") end
      return
    end
    local parts = {}
    for i, e in ipairs(list) do
      if i > 6 then break end
      parts[#parts + 1] = string.format("%s %d/%d", e.name, e.rank, e.want)
    end
    local left = 0
    for _, e in ipairs(list) do left = left + (e.want - e.rank) end
    print_(string.format("To match \"%s\" (%d point%s): %s%s", bname, left, left == 1 and "" or "s", table.concat(parts, ", "), #list > 6 and ", ..." or "") .. note)
  elseif cmd == "" then
    local parts = {}
    for _, tr in ipairs(P.Trees()) do parts[#parts + 1] = string.format("%s %d", tr.name, tr.spent) end
    local n = P.Unspent()
    print_(table.concat(parts, " / ") .. (n > 0 and string.format("  |cffffd060(%d unspent)|r", n) or ""))
  else help() end
end

function P.OnEvent(_, e, initial, reloading)
  if e == "PLAYER_LOGIN" then P.Init()
  elseif e == "PLAYER_ENTERING_WORLD" then if reloading == true then P.reloaded = true end
  elseif e == "PLAYER_LEVEL_UP" then
    if C_Timer and C_Timer.After then C_Timer.After(1, P.Remind) else P.Remind() end
  elseif e == "PLAYER_REGEN_ENABLED" then if pending then P.Remind() end
  end
end

-- Saved data from disk is checked (0.2.5): a fresh table with only known fields of the right type, so a damaged or
-- older file cannot break login, /points save or /points builds.
function P.Sanitize(old)
  old = type(old) == "table" and old or {}
  local out = { remind = old.remind ~= false, chars = {} }
  for key, c in pairs(type(old.chars) == "table" and old.chars or {}) do
    if type(key) == "string" and type(c) == "table" then
      local nc = { paused = c.paused == true or nil, builds = {} }
      for name, b in pairs(type(c.builds) == "table" and c.builds or {}) do
        if type(name) == "string" and type(b) == "table" and type(b.ranks) == "table" then
          local ranks, names, total = {}, {}, 0
          for k, r in pairs(b.ranks) do
            if type(k) == "string" and type(r) == "number" and r == r and r >= 1 and r < 100 then
              r = math.floor(r)
              ranks[k] = r; total = total + r
              if type(b.names) == "table" and type(b.names[k]) == "string" then names[k] = b.names[k] end
            end
          end
          nc.builds[name] = { ranks = ranks, names = names, total = total }
        end
      end
      out.chars[key] = nc
    end
  end
  return out
end

function P.Init()
  PointwiseDB = P.Sanitize(PointwiseDB)
  P.db = PointwiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  P.db.chars[key] = P.db.chars[key] or { builds = {} }
  P.char = P.db.chars[key]
  P.RegisterSlash()
  SlashCmdList.POINTWISE = P.Slash
  -- the reminder is for a real login, not every /reload
  local function remind() if not P.reloaded then P.Remind() end end
  if C_Timer and C_Timer.After then C_Timer.After(8, remind) else remind() end
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED", "PLAYER_ENTERING_WORLD" }) do P.frame:RegisterEvent(e) end
P.frame:SetScript("OnEvent", P.OnEvent)
