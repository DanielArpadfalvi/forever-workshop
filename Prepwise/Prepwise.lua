-- Prepwise: raid consumable check for WoW: Forever.
-- Reads everyone's buffs (no addon needed on their side), checks them against the raid's profile, flags buffs about
-- to run out and what was lost since the last check (elixirs and food fall off on death), and reminds you
-- yourself after a resurrection which consumables to take again, with how many you still carry.
-- Writes to raid chat only on /prep post (counts, never names) and whispers only on /prep whisper.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

-- The Forever client hides some values from addons during combat ("secret" values): they cannot be
-- compared, joined or used in arithmetic. Events carrying one are skipped instead of raising errors.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local P = _G.Prepwise
P.VERSION = "0.1.5"
P.PREFIX = "PREPWISE"
P.WHISPER_GAP = 0.3

local db
local session = { last = nil, previous = nil, stock = {}, groupProfile = nil, mine = nil, lost = nil, wasDead = false }
P.session = session

local function now() return GetTime() end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff70c0a0Prepwise:|r " .. msg) end
P.say = say
-- Paused on this character (/prep off): no reminders, no automatic checks, no answers to the leader's queries.
function P.Paused() return PrepwiseCharDB and PrepwiseCharDB.paused and true or false end
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function shortName(n) if not n then return nil end if Ambiguate then return Ambiguate(n, "none") end return (n:gsub("%-.*$", "")) end
P.shortName = shortName

-- Buffs ------------------------------------------------------------------------------------------------------------
-- Category of a buff name, and the item that gives it.
function P.Classify(name)
  if type(name) ~= "string" or name == "" then return nil end
  local e = P.BUFFS[name] or (db and db.extra[name])
  if e then return e[1], e[2] end
  if name:find("^Flask of ") then return "flask", name end
  if name:find("Elixir") then return "elixir", name end
  if name:find("Well Fed") then return "food" end
end

local function auraAt(unit, i)
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    local a = C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
    if not a then return nil end
    if isSecret(a.name) then return "", nil end
    return a.name, (not isSecret(a.expirationTime)) and a.expirationTime or nil
  end
  if UnitBuff then
    local name, _, _, _, _, expires = UnitBuff(unit, i)
    if name ~= nil and isSecret(name) then return "", nil end
    return name, (not isSecret(expires)) and expires or nil
  end
end

-- { cats = {flask=n,...}, list = { {name, cat, item, left} }, dead, hidden }
-- hidden: at least one buff name was a secret value, so the scan is incomplete (unknown, not "missing").
function P.ScanUnit(unit)
  local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost(unit) or false
  local out = { cats = {}, list = {}, dead = (not isSecret(dead)) and dead or false }
  for i = 1, 40 do
    local name, expires = auraAt(unit, i)
    if not name then break end
    if name == "" then out.hidden = true end
    local cat, item = P.Classify(name)
    if cat then
      local left = (expires and expires > 0) and (expires - now()) or nil
      out.cats[cat] = (out.cats[cat] or 0) + 1
      out.list[#out.list + 1] = { name = name, cat = cat, item = item, left = left, ends = left and expires or nil }
    end
  end
  return out
end

-- Profiles ------------------------------------------------------------------------------------------------------------
function P.Profile() return session.groupProfile or db.profile end
function P.Need(profile) return P.PROFILES[profile or P.Profile()] or P.PROFILES.standard end

-- What a scan is missing for the profile: { {cat, have, need} } in category order.
function P.Missing(scan, profile)
  local need, out = P.Need(profile), {}
  for _, cat in ipairs(P.CATS) do
    local n = need[cat]
    if n and (scan.cats[cat] or 0) < n then out[#out + 1] = { cat = cat, have = scan.cats[cat] or 0, need = n } end
  end
  return out
end

function P.MissingText(miss)
  local parts = {}
  for _, m in ipairs(miss) do
    if m.need > 1 then parts[#parts + 1] = string.format("%s (%d of %d)", P.CAT_NAMES[m.cat], m.have, m.need)
    else parts[#parts + 1] = P.CAT_NAMES[m.cat] end
  end
  return table.concat(parts, ", ")
end

-- Buffs ending within the warning window.
function P.Soon(scan)
  local out, limit = {}, db.soon * 60
  for _, b in ipairs(scan.list) do
    if b.left and b.left < limit then out[#out + 1] = b end
  end
  return out
end

function P.Minutes(sec)
  if not sec then return "?" end
  if sec < 60 then return "<1 min" end
  return math.floor(sec / 60) .. " min"
end

-- Bags --------------------------------------------------------------------------------------------------------------------
local function count(item)
  local f = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not f or not item then return 0 end
  return f(item) or 0
end
P.Count = count

-- How many of each category you carry: { flask=n, elixir=n, food=n, other=n }.
function P.Stock()
  local out = { flask = 0, elixir = 0, food = 0, other = 0 }
  local seen = {}
  local function add(cat, item)
    if item and not seen[item] then seen[item] = true; out[cat] = out[cat] + count(item) end
  end
  for _, e in pairs(P.BUFFS) do if e[2] then add(e[1], e[2]) end end
  for _, e in pairs(db.extra) do if e[2] then add(e[1], e[2]) end end
  for _, food in ipairs(P.FOODS) do add("food", food) end
  return out
end

-- Raid ---------------------------------------------------------------------------------------------------------------------
function P.GroupKind()
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end

function P.Units()
  local kind, out = P.GroupKind(), {}
  if kind == "RAID" then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do out[#out + 1] = "raid" .. i end
  else
    out[1] = "player"
    if kind then
      for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 1) - 1 do out[#out + 1] = "party" .. i end
    end
  end
  return out
end

function P.IsLead()
  if not P.GroupKind() then return true end
  return (UnitIsGroupLeader and UnitIsGroupLeader("player")) or (UnitIsGroupAssistant and UnitIsGroupAssistant("player")) or false
end

-- Check everyone. Rows: { name, class, scan, miss, soon, lost, offline, stock } sorted problems first.
function P.Check(profile)
  profile = profile or P.Profile()
  local prev = session.last
  local rows = {}
  for _, unit in ipairs(P.Units()) do
    local name, realm = UnitName(unit)
    if name and not isSecret(name) then
      -- Whispers need the realm for players from another realm.
      local full = (type(realm) == "string" and not isSecret(realm) and realm ~= "") and (name .. "-" .. realm) or name
      name = shortName(name)
      local row = { name = name, full = full, unit = unit, class = select(2, UnitClass(unit)) }
      -- Out of range (another zone, far away in the instance): auras cannot be read, so no verdict.
      local visible = true
      if unit ~= "player" and UnitIsVisible then
        local v = UnitIsVisible(unit)
        if not isSecret(v) and not v then visible = false end
      end
      if UnitIsConnected and not UnitIsConnected(unit) then
        row.offline = true
        row.miss, row.soon, row.lost = {}, {}, {}
      elseif not visible then
        row.offline, row.far = true, true
        row.miss, row.soon, row.lost = {}, {}, {}
      end
      local scan = (not row.offline) and P.ScanUnit(unit) or nil
      if scan and scan.hidden then
        -- The game hid some of this raider's buffs: unknown, never "missing".
        row.offline, row.hidden = true, true
        row.miss, row.soon, row.lost = {}, {}, {}
      elseif scan then
        row.scan = scan
        row.miss = P.Missing(row.scan, profile)
        row.soon = P.Soon(row.scan)
        row.lost = {}
        local old = prev and prev.byName[name]
        if old and old.scan then
          for _, b in ipairs(old.scan.list) do
            local still = false
            for _, c in ipairs(row.scan.list) do if c.name == b.name then still = true end end
            -- A buff that simply ran out since the last check is not "lost".
            if not still and (not b.ends or b.ends > now()) then row.lost[#row.lost + 1] = b.name end
          end
        end
      end
      row.stock = session.stock[name]
      rows[#rows + 1] = row
    end
  end
  local function weight(r)
    if r.offline then return 1 end
    return (#r.miss > 0 and 100 or 0) + (#r.lost > 0 and 10 or 0) + (#r.soon > 0 and 5 or 0)
  end
  table.sort(rows, function(a, b)
    local wa, wb = weight(a), weight(b)
    if wa ~= wb then return wa > wb end
    return a.name < b.name
  end)
  local res = { profile = profile, rows = rows, byName = {}, t = now() }
  for _, r in ipairs(rows) do res.byName[r.name] = r end
  session.previous, session.last = prev, res
  if P.IsLead() and P.GroupKind() then P.SendAddon("P:" .. profile) ; P.SendAddon("Q") end
  P.Changed("check")
  return res
end

function P.Counts(res)
  res = res or session.last
  local c = { total = 0, ready = 0, offline = 0, missing = {}, lost = 0, soon = 0 }
  if not res then return c end
  for _, r in ipairs(res.rows) do
    c.total = c.total + 1
    if r.offline then c.offline = c.offline + 1
    else
      if #r.miss == 0 then c.ready = c.ready + 1 end
      for _, m in ipairs(r.miss) do c.missing[m.cat] = (c.missing[m.cat] or 0) + 1 end
      if #r.lost > 0 then c.lost = c.lost + 1 end
      if #r.soon > 0 then c.soon = c.soon + 1 end
    end
  end
  return c
end

-- One line for raid chat: counts only, no names.
function P.SummaryLine(res)
  res = res or session.last
  if not res then return nil end
  local c = P.Counts(res)
  local parts = { string.format("Consumables (%s): %d/%d ready", res.profile, c.ready, c.total - c.offline) }
  for _, cat in ipairs(P.CATS) do
    if c.missing[cat] then parts[#parts + 1] = string.format("%d without %s", c.missing[cat], P.CAT_NAMES[cat]) end
  end
  if c.soon > 0 then parts[#parts + 1] = string.format("%d with buffs ending in %d min", c.soon, db.soon) end
  return table.concat(parts, ", ") .. "."
end

function P.RowLine(r)
  if r.offline then return r.name .. (r.hidden and ": buffs hidden by the game right now" or (r.far and ": out of range" or ": offline")) end
  local parts = {}
  if #r.miss > 0 then parts[#parts + 1] = "missing " .. P.MissingText(r.miss) end
  if #r.lost > 0 then parts[#parts + 1] = "lost " .. table.concat(r.lost, ", ") end
  for _, b in ipairs(r.soon) do parts[#parts + 1] = string.format("%s ends in %s", b.name, P.Minutes(b.left)) end
  if r.stock then
    local s = r.stock
    parts[#parts + 1] = string.format("carries %d flask%s, %d elixir%s, %d food", s.flask, s.flask == 1 and "" or "s", s.elixir, s.elixir == 1 and "" or "s", s.food)
  end
  if #parts == 0 then return r.name .. ": ready" end
  return r.name .. ": " .. table.concat(parts, "; ")
end

function P.Report(res)
  res = res or session.last
  if not res then say("No check yet. /prep check") return end
  say(P.SummaryLine(res))
  local shown = 0
  for _, r in ipairs(res.rows) do
    if r.offline or #r.miss > 0 or #r.lost > 0 or #r.soon > 0 then
      say("  " .. P.RowLine(r)); shown = shown + 1
    end
  end
  if shown == 0 then say("  Everyone is ready.") end
end

-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
function P.Lockdown()
  local fn = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not fn then return false end
  local ok, v = pcall(fn)
  return ok and v == true
end

-- The group's own channel: INSTANCE_CHAT in an instance group (dungeon finder, battleground), else RAID or PARTY.
function P.Channel()
  local kind = P.GroupKind()
  if not kind then return nil end
  local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
  if inst and home and IsInGroup and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return kind
end

-- Chat lines: never during a chat lockdown, and an error never escapes.
local function chatSend(msg, kind, target)
  if P.Lockdown() then return false end
  return (pcall(SendChatMessage, msg, kind, nil, target))
end

function P.Post()
  local line = P.SummaryLine()
  if not line then say("No check yet. /prep check") return false end
  local kind = P.Channel()
  if not kind then say(line) return false end
  if P.Lockdown() then say("Chat is locked during this fight; post again afterwards.") return false end
  return chatSend("[Prepwise] " .. line, kind)
end

-- Whisper the raiders who miss something. Only on the leader's command.
function P.WhisperMissing()
  local res = session.last
  if not res then say("No check yet. /prep check") return 0 end
  local list = {}
  for _, r in ipairs(res.rows) do
    if not r.offline and #r.miss > 0 and r.name ~= shortName(UnitName("player")) then
      list[#list + 1] = { r.full or r.name, string.format("[Prepwise] Tonight's raid asks for %s. You are missing: %s.", P.PROFILE_NOTES[res.profile] or res.profile, P.MissingText(r.miss)) }
    end
  end
  if #list > 0 and P.Lockdown() then say("Chat is locked during this fight; whisper again afterwards.") return 0 end
  local i = 0
  local function nextOne()
    i = i + 1
    local w = list[i]
    if not w then return end
    chatSend(w[2], "WHISPER", w[1])
    if C_Timer and C_Timer.After then C_Timer.After(P.WHISPER_GAP, nextOne) else nextOne() end
  end
  nextOne()
  say(string.format("Whispered %d raider%s.", #list, #list == 1 and "" or "s"))
  return #list
end

-- You -------------------------------------------------------------------------------------------------------------------------
function P.SelfLines(profile)
  local scan = P.ScanUnit("player")
  if scan.hidden then return { "Some of your buffs are hidden by the game right now; check again after the fight." }, {} end
  local miss = P.Missing(scan, profile)
  local lines = {}
  local stock = P.Stock()
  for _, m in ipairs(miss) do
    local have = stock[m.cat] or 0
    lines[#lines + 1] = string.format("Missing %s%s. %s", P.CAT_NAMES[m.cat], m.need > 1 and string.format(" (%d of %d)", m.have, m.need) or "",
      have > 0 and string.format("You carry %d.", have) or "You carry none.")
  end
  for _, b in ipairs(P.Soon(scan)) do
    local n = b.item and count(b.item) or 0
    lines[#lines + 1] = string.format("%s ends in %s.%s", b.name, P.Minutes(b.left), n > 0 and string.format(" You carry %d.", n) or "")
  end
  return lines, miss
end

function P.SelfCheck(reason)
  local lines = P.SelfLines()
  if #lines == 0 then
    if reason == "slash" then say("You are ready for " .. P.Profile() .. " (" .. P.PROFILE_NOTES[P.Profile()] .. ").") end
    return lines
  end
  say((reason == "ready" and "Ready check: " or "") .. "for " .. P.Profile() .. " you need " .. P.PROFILE_NOTES[P.Profile()] .. ".")
  for _, l in ipairs(lines) do say("  " .. l) end
  return lines
end

-- Keep the consumables you have while alive; after a resurrection, list the ones that fell off.
function P.Remember()
  if UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") then return end
  -- At the moment of death the buffs can leave before the game marks you dead.
  local hp = UnitHealth and UnitHealth("player")
  if hp ~= nil and not isSecret(hp) and hp <= 0 then return end
  local scan = P.ScanUnit("player")
  -- A partly hidden scan is not "these are all my buffs": keep the last full one.
  if scan.hidden then return end
  session.mine = scan.list
  db.mine = { who = UnitName("player"), list = scan.list }
end

function P.OnDeathChange()
  local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
  if dead then
    session.wasDead = true
    db.wasDead = UnitName("player")
    return nil
  end
  if not session.wasDead then P.Remember(); return nil end
  local scan = P.ScanUnit("player")
  -- Buffs hidden by the game right now: no verdict yet, ask again at the next change.
  if scan.hidden then return nil end
  session.wasDead = false
  db.wasDead = nil
  local before = session.mine or {}
  local lost = {}
  for _, b in ipairs(before) do
    local still = false
    for _, c in ipairs(scan.list) do if c.name == b.name then still = true end end
    if not still and (not b.ends or b.ends > now()) then lost[#lost + 1] = b end
  end
  session.lost = lost
  if #lost > 0 and db.afterDeath then
    local parts = {}
    for _, b in ipairs(lost) do
      local n = b.item and count(b.item) or 0
      parts[#parts + 1] = b.item and string.format("%s (%d in bags)", b.item, n) or b.name
    end
    say("Fell off when you died: " .. table.concat(parts, ", ") .. ".")
  end
  session.mine = scan.list
  return lost
end

-- Addon messages -------------------------------------------------------------------------------------------------------------
function P.SendAddon(msg)
  local kind = P.Channel()
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not kind or not f or P.Lockdown() then return false end
  local ok, res = pcall(f, P.PREFIX, msg, kind)
  return ok and (res == nil or res == true or res == 0)
end

-- The unit of a current group member by short name, or nil.
local function memberUnit(name)
  if not P.GroupKind() then return nil end
  for _, unit in ipairs(P.Units()) do
    local un = UnitName(unit)
    if un and not isSecret(un) and shortName(un) == name then return unit end
  end
end
P.MemberUnit = memberUnit

local function trusted(name)
  local unit = memberUnit(name)
  if not unit then return false end
  return (UnitIsGroupLeader and UnitIsGroupLeader(unit)) or (UnitIsGroupAssistant and UnitIsGroupAssistant(unit)) or false
end
P.Trusted = trusted

-- Addon messages are untrusted: group channels only, short, and from current group members.
local GROUP_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }

function P.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= P.PREFIX or type(msg) ~= "string" or type(sender) ~= "string" or #msg > 64 then return end
  if not GROUP_CHANNELS[channel] then return end
  local who = shortName(sender)
  if not who or who == shortName(UnitName("player")) then return end
  if msg == "Q" then
    if trusted(who) then
      local s = P.Stock()
      P.SendAddon(string.format("B:%d:%d:%d:%d", s.flask, s.elixir, s.food, s.other))
    end
    return
  end
  local prof = msg:match("^P:(%a+)$")
  if prof then
    if trusted(who) and P.PROFILES[prof] then
      if session.groupProfile ~= prof then session.groupProfile = prof; P.Changed("profile") end
    end
    return
  end
  local f, e, fo, o = msg:match("^B:(%d%d?%d?%d?):(%d%d?%d?%d?):(%d%d?%d?%d?):(%d%d?%d?%d?)$")
  if f and memberUnit(who) then
    session.stock[who] = { flask = tonumber(f), elixir = tonumber(e), food = tonumber(fo), other = tonumber(o) }
    if session.last and session.last.byName[who] then session.last.byName[who].stock = session.stock[who] end
    P.Changed("stock")
  end
end

-- Changes ---------------------------------------------------------------------------------------------------------------------
local listeners = {}
function P.OnChange(fn) listeners[#listeners + 1] = fn end
function P.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

P.MAX_EXTRA = 100
function P.Init()
  if type(PrepwiseDB) ~= "table" then PrepwiseDB = {} end
  db = PrepwiseDB
  -- Saved data is untrusted: keep only well-formed taught buffs, capped, and valid settings.
  local extra, n = {}, 0
  if type(db.extra) == "table" then
    for name, e in pairs(db.extra) do
      if n < P.MAX_EXTRA and type(name) == "string" and name ~= "" and #name <= 100 and type(e) == "table"
        and type(e[1]) == "string" and P.CAT_NAMES[e[1]] and (e[2] == nil or (type(e[2]) == "string" and #e[2] <= 100)) then
        extra[name] = { e[1], e[2] }; n = n + 1
      end
    end
  end
  db.extra = extra
  for k, v in pairs(P.DEFAULTS) do if type(db[k]) ~= type(v) then db[k] = v end end
  if db.soon < 1 or db.soon > 120 or db.soon ~= db.soon then db.soon = P.DEFAULTS.soon end
  db.soon = math.floor(db.soon)
  if type(db.mine) ~= "table" or type(db.mine.list) ~= "table" or #db.mine.list > 40 then db.mine = nil end
  if type(db.wasDead) ~= "string" then db.wasDead = nil end
  if not P.PROFILES[db.profile] then db.profile = "standard" end
  P.db = db
  if type(PrepwiseCharDB) ~= "table" then PrepwiseCharDB = {} end
end

function P.CountExtra() local n = 0; for _ in pairs(db.extra) do n = n + 1 end; return n end

-- Is a slash command free (not used by the game or another addon)?
function P.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= P.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "PREPWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Slash -------------------------------------------------------------------------------------------------------------------------
local HELP = {
  "/prep - open the window",
  "/prep check - check the raid's consumables; /prep report prints the last check",
  "/prep me - check your own",
  "/prep profile light | standard | full - what the raid needs (leader's choice goes to everyone)",
  "/prep post - counts to raid chat (no names); /prep whisper - tell the raiders who miss something",
  "/prep soon <minutes> - flag buffs ending sooner than this",
  "/prep add <flask|elixir|food|other> <buff name> [= item] - teach a consumable; /prep forget <buff name>",
  "/prep readycheck | death | auto - toggle the reminders",
  "/prep off - pause Prepwise on this character (no reminders or automatic checks); /prep on - resume",
}

function P.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    PrepwiseCharDB.paused = true
    if _G.PrepwiseFrame then _G.PrepwiseFrame:Hide() end
    say("Paused on this character. /prep on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    PrepwiseCharDB.paused = false
    session.wasDead = false
    P.Remember()
    say("Resumed.")
  elseif cmd == "" and P.Paused() then
    say("paused – /prep on to resume")
  elseif cmd == "" or cmd == "show" then
    if P.Toggle then P.Toggle() else P.Slash("check") end
  elseif cmd == "check" then
    P.Check(); P.Report()
  elseif cmd == "report" then
    P.Report()
  elseif cmd == "me" then
    P.SelfCheck("slash")
  elseif cmd == "profile" then
    local p = rest:lower()
    if not P.PROFILES[p] then say("Profiles: light (" .. P.PROFILE_NOTES.light .. "), standard (" .. P.PROFILE_NOTES.standard .. "), full (" .. P.PROFILE_NOTES.full .. "). Now: " .. P.Profile() .. ".") return end
    db.profile = p
    if P.IsLead() then
      session.groupProfile = nil
      P.SendAddon("P:" .. p)
      say("Profile: " .. p .. " (" .. P.PROFILE_NOTES[p] .. ").")
    else
      say("Your profile is " .. p .. ", but the raid leader's choice (" .. (session.groupProfile or p) .. ") wins in this group.")
    end
    P.Changed("profile")
  elseif cmd == "post" then
    P.Post()
  elseif cmd == "whisper" then
    P.WhisperMissing()
  elseif cmd == "soon" then
    local n = tonumber(rest)
    if not n or n < 1 or n > 120 then say("/prep soon <1-120 minutes>. Now " .. db.soon .. ".") return end
    db.soon = math.floor(n)
    say("Buffs ending within " .. db.soon .. " min are flagged.")
  elseif cmd == "add" then
    local cat, buff = rest:match("^(%a+)%s+(.+)$")
    cat = cat and cat:lower()
    if not cat or not P.CAT_NAMES[cat] then say("/prep add <flask|elixir|food|other> <buff name> [= item name]") return end
    local name, item = buff:match("^(.-)%s*=%s*(.+)$")
    name = name or buff
    if name == "" or #name > 100 or (item and #item > 100) then say("Buff and item names are at most 100 letters.") return end
    if not db.extra[name] and P.CountExtra() >= P.MAX_EXTRA then say("You have taught " .. P.MAX_EXTRA .. " buffs; /prep forget one first.") return end
    db.extra[name] = { cat, item }
    say(string.format("%s counts as %s%s.", name, P.CAT_NAMES[cat], item and (" (item: " .. item .. ")") or ""))
  elseif cmd == "forget" then
    if db.extra[rest] then db.extra[rest] = nil; say("Forgot " .. rest .. ".") else say("Not one you added: " .. rest) end
  elseif cmd == "readycheck" or cmd == "death" or cmd == "auto" then
    local key = ({ readycheck = "selfCheck", death = "afterDeath", auto = "autoReport" })[cmd]
    db[key] = not db[key]
    say(cmd .. " " .. (db[key] and "on" or "off") .. ".")
  else
    for _, l in ipairs(HELP) do say(l) end
  end
end

-- Events ---------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
P.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "CHAT_MSG_ADDON", "READY_CHECK", "READY_CHECK_FINISHED",
  "UNIT_AURA", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "GROUP_ROSTER_UPDATE" }) do f:RegisterEvent(e) end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Prepwise" then
      P.Init()
      if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(P.PREFIX) end
      -- /prepwise always; the short /prep only when nothing else uses it.
      SLASH_PREPWISE1 = "/prepwise"
      if P.SlashFree("/prep") then SLASH_PREPWISE2 = "/prep" end
      SlashCmdList.PREPWISE = P.Slash
    end
  elseif not db or P.Paused() then
    return
  elseif event == "PLAYER_LOGIN" then
    -- A /reload while dead: carry the buffs and the death over, so "Fell off" still shows after the rez.
    local dead = UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")
    if isSecret(dead) then dead = false end
    local who = UnitName("player")
    if dead or (db.wasDead and db.wasDead == who) then
      session.wasDead = true
      session.mine = session.mine or (type(db.mine) == "table" and db.mine.who == who and db.mine.list) or nil
      if not dead then P.OnDeathChange() end
    else
      P.Remember()
    end
  elseif event == "CHAT_MSG_ADDON" then
    P.OnAddonMessage(...)
  elseif event == "READY_CHECK" then
    if db.selfCheck then P.SelfCheck("ready") end
  elseif event == "READY_CHECK_FINISHED" then
    if db.autoReport and P.IsLead() and P.GroupKind() then P.Check(); P.Report() end
  elseif event == "UNIT_AURA" then
    if ... == "player" then
      if session.wasDead and not (UnitIsDeadOrGhost and UnitIsDeadOrGhost("player")) then P.OnDeathChange() else P.Remember() end
    end
  elseif event == "PLAYER_DEAD" or event == "PLAYER_ALIVE" or event == "PLAYER_UNGHOST" then
    P.OnDeathChange()
  elseif event == "GROUP_ROSTER_UPDATE" then
    if not P.GroupKind() then session.groupProfile = nil; session.stock = {}
    else
      -- Drop the bag counts of players who left.
      for name in pairs(session.stock) do if not memberUnit(name) then session.stock[name] = nil end end
    end
  end
end)
