-- Pointwise: unspent talent points, and getting your build back after a respec.
-- Out of combat, one line after a level up (and at login) when you have unspent talent points. /points shows your
-- points per tree. /points save <name> stores your current build; after a respec, /points next <name> lists the talents
-- still missing from it, top tier first. Nothing is learned for you. Per character.
Pointwise = {}
local P = Pointwise
P.VERSION = "0.1.1"
P.MIN_LEVEL = 10

local defaults = { chars = {}, remind = true }
local pending

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff60d0a0Pointwise|r " .. msg) end
P.print = print_

function P.Unspent()
  local n = UnitCharacterPoints and UnitCharacterPoints("player")
  return n or 0
end

-- Tab name and points spent, for both the classic and the newer return layout.
function P.Tab(t)
  local a, b, c, _, e = GetTalentTabInfo(t)
  if type(a) == "number" then return b, e or 0 end   -- id, name, description, icon, pointsSpent
  return a, c or 0                                    -- name, icon, pointsSpent
end

-- Current build: { [tab] = { [index] = { name, tier, rank, max } } }
function P.Build()
  local out = {}
  for t = 1, (GetNumTalentTabs and GetNumTalentTabs() or 0) do
    out[t] = {}
    for i = 1, (GetNumTalents and GetNumTalents(t) or 0) do
      local name, _, tier, _, rank, max = GetTalentInfo(t, i)
      if name then out[t][i] = { name = name, tier = tier or 0, rank = rank or 0, max = max or 0 } end
    end
  end
  return out
end

function P.Save(name)
  local b = P.Build()
  local plan, total = {}, 0
  for t, list in pairs(b) do
    for i, tl in pairs(list) do if tl.rank > 0 then plan[t .. ":" .. i] = tl.rank; total = total + tl.rank end end
  end
  P.char.builds[name] = { ranks = plan, total = total }
  return total
end

-- Talents where the current rank is below the saved one: { tab, index, name, tier, rank, want }, by tier then tab.
function P.Next(name)
  local plan = P.char.builds[name]
  if not plan then return nil end
  local b, out = P.Build(), {}
  for key, want in pairs(plan.ranks) do
    local t, i = key:match("^(%d+):(%d+)$")
    t, i = tonumber(t), tonumber(i)
    local tl = b[t] and b[t][i]
    if tl and tl.rank < want then out[#out + 1] = { tab = t, index = i, name = tl.name, tier = tl.tier, rank = tl.rank, want = want } end
  end
  table.sort(out, function(a, c)
    if a.tier ~= c.tier then return a.tier < c.tier end
    if a.tab ~= c.tab then return a.tab < c.tab end
    return a.index < c.index
  end)
  return out
end

function P.Remind()
  pending = nil
  if not P.db.remind or (UnitLevel("player") or 0) < P.MIN_LEVEL then return false end
  local n = P.Unspent()
  if n <= 0 then return false end
  if InCombatLockdown and InCombatLockdown() then pending = true; return false end
  print_(string.format("|cffffd060%d unspent talent point%s|r. Press N to spend %s.", n, n == 1 and "" or "s", n == 1 and "it" or "them"))
  return true
end

local function help() print_("/points  trees  ·  /points save <name>  ·  /points next <name>  ·  /points builds  ·  /points remind on|off") end

function P.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  local bname = rest ~= "" and rest:lower() or "default"
  if cmd == "help" then help()
  elseif not (GetNumTalentTabs and GetTalentInfo) and (cmd == "" or cmd == "save" or cmd == "next") then
    -- Forever client: no talent-tree functions for addons, so only the reminder works.
    local n = P.Unspent()
    print_("This client does not show talent trees to addons, so builds cannot be read or saved; the unspent-point reminder still works." .. (n > 0 and string.format("  |cffffd060(%d unspent)|r", n) or ""))
  elseif cmd == "remind" then P.db.remind = rest:lower() ~= "off"; print_("Reminder " .. (P.db.remind and "on" or "off"))
  elseif cmd == "save" then
    local n = P.Save(bname)
    print_(string.format("Saved build \"%s\" (%d points).", bname, n))
  elseif cmd == "builds" then
    local any = false
    for n, b in pairs(P.char.builds) do any = true; print_(string.format("   %s: %d points", n, b.total)) end
    if not any then print_("No saved builds. /points save <name> stores the current one.") end
  elseif cmd == "forget" then
    if P.char.builds[bname] then P.char.builds[bname] = nil; print_("Forgot \"" .. bname .. "\".") else print_("No build \"" .. bname .. "\".") end
  elseif cmd == "next" then
    local list = P.Next(bname)
    if not list then print_("No build \"" .. bname .. "\". /points builds lists them."); return end
    if #list == 0 then print_("Your talents match \"" .. bname .. "\"."); return end
    local parts = {}
    for i, e in ipairs(list) do
      if i > 6 then break end
      parts[#parts + 1] = string.format("%s %d/%d", e.name, e.rank, e.want)
    end
    local left = 0
    for _, e in ipairs(list) do left = left + (e.want - e.rank) end
    print_(string.format("To match \"%s\" (%d point%s): %s%s", bname, left, left == 1 and "" or "s", table.concat(parts, ", "), #list > 6 and ", ..." or ""))
  elseif cmd == "" then
    local parts = {}
    for t = 1, (GetNumTalentTabs and GetNumTalentTabs() or 0) do
      local name, spent = P.Tab(t)
      parts[#parts + 1] = string.format("%s %d", name or ("Tree " .. t), spent or 0)
    end
    local n = P.Unspent()
    print_(table.concat(parts, " / ") .. (n > 0 and string.format("  |cffffd060(%d unspent)|r", n) or ""))
  else help() end
end

function P.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then P.Init()
  elseif e == "PLAYER_LEVEL_UP" then
    if C_Timer and C_Timer.After then C_Timer.After(1, P.Remind) else P.Remind() end
  elseif e == "PLAYER_REGEN_ENABLED" then if pending then P.Remind() end
  end
end

function P.Init()
  PointwiseDB = PointwiseDB or {}
  for k, v in pairs(defaults) do if PointwiseDB[k] == nil then PointwiseDB[k] = (type(v) == "table") and {} or v end end
  P.db = PointwiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  P.db.chars[key] = P.db.chars[key] or { builds = {} }
  P.char = P.db.chars[key]
  SLASH_POINTWISE1 = "/points"; SLASH_POINTWISE2 = "/pointwise"
  SlashCmdList.POINTWISE = P.Slash
  if C_Timer and C_Timer.After then C_Timer.After(8, P.Remind) else P.Remind() end
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_LEVEL_UP", "PLAYER_REGEN_ENABLED" }) do P.frame:RegisterEvent(e) end
P.frame:SetScript("OnEvent", P.OnEvent)
