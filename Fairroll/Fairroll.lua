-- Fairroll: a shared loot rule for your group, a check of every Need against it, and a log of who rolled what.
-- Reads the game's own loot roll messages and item data. It only tells you; it posts to group chat
-- only when you type /fr tell (the rule itself, never a name).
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
local F = _G.Fairroll
F.VERSION = "0.1.7"
F.CMD = "/fr"   -- the command shown in help; /fairroll when another addon already owns /fr

-- Is a slash command free (not used by the game or another addon)?
function F.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.FAIRROLL then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "FAIRROLL" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /fairroll always; the short /fr only when nothing else uses it
function F.RegisterSlash()
  SLASH_FAIRROLL1 = "/fairroll"
  if F.SlashFree("/fr") then SLASH_FAIRROLL2 = "/fr"; F.CMD = "/fr" else SLASH_FAIRROLL2 = nil; F.CMD = "/fairroll" end
end
F.PREFIX = "FAIRROLL"
F.PROTO = 1
F.SEND_GAP = 5
F.MAX_RUNS = 30
F.MAX_ROLLS = 200
F.MAX_PLAYERS = 500
F.RUN_IDLE = 2 * 3600

local db, me
local session = { roster = {}, open = {}, lastSend = -1000, groupRule = nil, run = nil, judgeLater = {} }
F.session = session

local function now() return GetTime() end
local function stamp() return time and time() or 0 end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0b050Fairroll:|r " .. msg) end
-- Paused on this character (/fr off): rolls are still logged quietly, but nothing is shown, said or sent.
function F.Paused() return me ~= nil and me.paused == true end
-- Lines Fairroll prints by itself after group events; /fr quiet silences them.
local function note(msg) if not F.Paused() and not (db and db.opts.quiet) then say(msg) end end
F.say = say
local function api(ns, name) return (ns and ns[name]) or _G[name] end

local function shortName(name)
  if not name then return nil end
  if Ambiguate then return Ambiguate(name, "none") end
  return (name:gsub("%-.*$", ""))
end
F.shortName = shortName

local function plain(s) return ((s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")) end
F.plain = plain

-- Messages ------------------------------------------------------------------------------------------------
-- Newer clients start loot-roll lines with a loot-history link ("|HlootHistory:12|h[Loot]|h: ...").
local HISTORY = "^|HlootHistory:[^|]*|h.-|h:%s*"
function F.StripHistory(s) return (s:gsub(HISTORY, "")) end

-- Pattern for a format string, plus which argument each capture is ("%2$s" formats reorder them).
function F.ToPattern(fmt)
  fmt = F.StripHistory(fmt)
  local order, n = {}, 0
  for pos in fmt:gmatch("%%(%d?)%$?[sd]") do
    n = n + 1
    order[n] = tonumber(pos) or n
  end
  fmt = fmt:gsub("%%%d%$", "%%")
  local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  p = p:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$", order
end

local patterns
local function buildPatterns()
  patterns = {}
  for _, row in ipairs(F.MESSAGE_ORDER) do
    local fmt = _G[row[1]] or F.MESSAGES[row[1]]
    if type(fmt) == "string" then
      local pat, order = F.ToPattern(fmt)
      patterns[#patterns + 1] = { pat = pat, order = order, kind = row[2], fields = row[3] }
    end
  end
end
F.BuildPatterns = buildPatterns

-- Parse one CHAT_MSG_LOOT line: { kind = need|greed|pass|auto|won|allpass|roll, who, item, num } or nil.
function F.Parse(msg)
  if not patterns then buildPatterns() end
  if type(msg) ~= "string" or isSecret(msg) then return nil end
  msg = F.StripHistory(msg)
  for _, p in ipairs(patterns) do
    local cap = { msg:match(p.pat) }
    if cap[1] then
      local arg = {}
      for i, v in ipairs(cap) do arg[p.order[i] or i] = v end
      local a, b, c = arg[1], arg[2], arg[3]
      local out = { kind = p.kind }
      if p.fields == "self" then out.who, out.item, out.self = UnitName("player"), a, true
      elseif p.fields == "item" then out.item = a
      elseif p.fields == "who,item" then out.who, out.item = shortName(a), b
      elseif p.fields == "num,item,who" then out.num, out.item, out.who = tonumber(a), b, shortName(c) end
      if out.who == UnitName("player") then out.self = true end
      return out
    end
  end
end

-- Items -----------------------------------------------------------------------------------------------------
function F.ItemID(link)
  if type(link) ~= "string" then return nil end
  return tonumber(link:match("item:(%d+)"))
end
function F.ItemName(link)
  if type(link) ~= "string" then return "?" end
  return link:match("%[(.-)%]") or link
end
local function itemKey(link) return F.ItemID(link) or F.ItemName(link) end

local STAT_KEYS = { str = "ITEM_MOD_STRENGTH_SHORT", agi = "ITEM_MOD_AGILITY_SHORT", int = "ITEM_MOD_INTELLECT_SHORT",
  spi = "ITEM_MOD_SPIRIT_SHORT" }

-- What Fairroll needs to know about an item, or nil while the client has not loaded it.
function F.Facts(link)
  if not link then return nil end
  local getInfo = api(C_Item, "GetItemInfo")
  if not getInfo then return nil end
  local name, _, quality, _, _, _, _, _, equipLoc, _, _, classID, subID, bind = getInfo(link)
  if not name then return nil end
  local stats = {}
  local getStats = api(C_Item, "GetItemStats")
  local raw = getStats and getStats(link)
  if raw then for k, key in pairs(STAT_KEYS) do stats[k] = (raw[key] or 0) > 0 end end
  return { name = name, quality = quality or 1, equipLoc = equipLoc or "", classID = classID, subID = subID,
    bind = bind, stats = stats }
end

-- Rules --------------------------------------------------------------------------------------------------------
function F.Rule()
  local r = session.groupRule and session.groupRule.rule or db.opts.rule
  if not F.RULES[r] then r = F.DEFAULT_RULE end
  return r
end
function F.RuleBy() return session.groupRule and session.groupRule.by end

local function bestArmor(c, level)
  if c.bestAt and type(level) == "number" and not isSecret(level) and level >= c.bestAt[1] then return c.bestAt[2] end
  return c.best
end
F.BestArmor = bestArmor

-- Why a Need on this item breaks the rule for this class, as a list of { code, text }. Empty = fair.
-- facts nil (item not loaded) or an unknown class give no reasons: Fairroll never guesses.
function F.Judge(facts, class, level, rule)
  local out = {}
  local c = F.CLASSES[class or ""]
  rule = F.RULES[rule or F.Rule()] or F.RULES[F.DEFAULT_RULE]
  if not facts or not c then return out end
  local flags = rule.flags
  local cname = c.name
  if facts.classID == F.ARMOR then
    local sub = facts.subID
    if c.armor[sub] == nil and F.ARMOR_NAMES[sub] then
      if flags.cannot then out[#out + 1] = { "cannot", cname .. "s cannot use " .. F.ARMOR_NAMES[sub] } end
    elseif sub and sub >= 1 and sub <= 4 and not F.ANY_TYPE_SLOT[facts.equipLoc] then
      local best = bestArmor(c, level)
      if sub < best and flags.armor then
        out[#out + 1] = { "armor", string.format("%s wears %s, this is %s", cname, F.ARMOR_NAMES[best], F.ARMOR_NAMES[sub]) }
      end
    end
  elseif facts.classID == F.WEAPON then
    local sub = facts.subID
    if sub and not F.ANY_WEAPON[sub] and not c.weapons[sub] and F.WEAPON_NAMES[sub] then
      if flags.cannot then out[#out + 1] = { "cannot", cname .. "s cannot use " .. F.WEAPON_NAMES[sub] } end
    end
  end
  if flags.stats and (facts.classID == F.ARMOR or facts.classID == F.WEAPON) and #out == 0 then
    local s = facts.stats or {}
    local caster = (s.int or s.spi) and not (s.str or s.agi)
    local melee = (s.str or s.agi) and not (s.int or s.spi)
    if c.role == "melee" and caster then out[#out + 1] = { "stats", "caster stats (Intellect/Spirit) on a " .. cname }
    elseif c.role == "caster" and melee then out[#out + 1] = { "stats", "melee stats (Strength/Agility) on a " .. cname } end
  end
  if flags.boe and facts.bind == 2 and (facts.classID == F.ARMOR or facts.classID == F.WEAPON) then
    out[#out + 1] = { "boe", "Bind on Equip: the rule is Greed" }
  end
  return out
end

function F.WhyText(reasons)
  local t = {}
  for _, r in ipairs(reasons) do t[#t + 1] = r[2] end
  return table.concat(t, "; ")
end

-- Group ----------------------------------------------------------------------------------------------------------
local function groupKind()
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end
F.groupKind = groupKind

-- 0.1.6: the channel to talk to the group on. An instance group (battleground, group finder) has no
-- PARTY or RAID channel: it uses INSTANCE_CHAT.
local function chatChannel()
  local kind = groupKind()
  if not kind then return nil end
  if IsInGroup and IsInGroup(LE_PARTY_CATEGORY_INSTANCE or 2) then return "INSTANCE_CHAT" end
  return kind
end
F.chatChannel = chatChannel
F.GROUP_CHANNELS = { PARTY = true, RAID = true, INSTANCE_CHAT = true }

-- 0.1.6: true while the client blocks addon chat (boss encounters on the 12.x engine).
local function chatLocked()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local okk, locked = pcall(f)
  return okk and locked == true
end
F.ChatLocked = chatLocked

function F.ScanRoster()
  local roster = {}
  local myName = UnitName("player")
  local _, myClass = UnitClass("player")
  roster[myName or "?"] = { class = myClass, level = UnitLevel("player"), unit = "player" }
  local kind = groupKind()
  if kind then
    local n = GetNumGroupMembers and GetNumGroupMembers() or 0
    for i = 1, n do
      local unit = (kind == "RAID") and ("raid" .. i) or ("party" .. i)
      local name = UnitName(unit)
      if name and not isSecret(name) and name ~= myName then
        local _, class = UnitClass(unit)
        roster[shortName(name)] = { class = class, level = UnitLevel(unit), unit = unit }
      end
    end
  end
  session.roster = roster
  return roster
end

function F.ClassOf(name)
  local r = session.roster[name]
  if r and r.class then return r.class, r.level end
  local p = db.players[name]
  if p then return p.class, p.level end
end

local function isLeader(name)
  if not groupKind() then return false end
  local f = UnitIsGroupLeader
  if not f then return false end
  if name == UnitName("player") then return f("player") and true or false end
  local r = session.roster[name]
  return r and r.unit and f(r.unit) and true or false
end
F.IsLeader = isLeader

local function SendAddon(msg, kind)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f or not kind or chatLocked() then return false end
  return (pcall(f, F.PREFIX, msg, kind))
end

function F.Broadcast(force)
  local kind = groupKind()
  if not kind or not db.opts.sync or F.Paused() or not isLeader(UnitName("player")) then return false end
  if not force and now() - session.lastSend < F.SEND_GAP then
    if not session.sendPending and C_Timer and C_Timer.After then
      session.sendPending = true
      C_Timer.After(F.SEND_GAP, function() session.sendPending = false; F.Broadcast(true) end)
    end
    return false
  end
  session.lastSend = now()
  return SendAddon("R:" .. F.PROTO .. ":" .. db.opts.rule, chatChannel())
end

function F.Query()
  local kind = groupKind()
  if not kind or not db.opts.sync or F.Paused() then return false end
  if session.lastQuery and now() - session.lastQuery < 30 then return false end
  session.lastQuery = now()
  return SendAddon("Q", chatChannel())
end

function F.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= F.PREFIX or type(msg) ~= "string" or F.Paused() then return end
  -- 0.1.6: group channels only (never whispers), and only from someone in the current group.
  if not F.GROUP_CHANNELS[channel] or type(sender) ~= "string" or #msg > 64 then return end
  local who = shortName(sender)
  if not who or who == UnitName("player") or not session.roster[who] then return end
  if msg == "Q" then F.Broadcast(); return end
  local proto, rule = msg:match("^R:(%d+):(%w+)$")
  if not proto or not F.RULES[rule] or not db.opts.sync then return end
  if not isLeader(who) then return end
  local old = session.groupRule
  session.groupRule = { rule = rule, by = who }
  if not old or old.rule ~= rule or old.by ~= who then
    note(string.format("%s set the group's loot rule: %s.", who, F.RULES[rule].name))
    F.Changed("rule")
  end
end

-- Leaving the group or a new leader drops the shared rule.
function F.CheckGroupRule()
  local g = session.groupRule
  if not g then return end
  if not groupKind() or not session.roster[g.by] or not isLeader(g.by) then
    session.groupRule = nil
    F.Changed("rule")
  end
end

-- Who in the group could Need this item under the rule.
function F.FairFor(facts, rule)
  local list = {}
  for name, r in pairs(session.roster) do
    if r.class and F.CLASSES[r.class] and #F.Judge(facts, r.class, r.level, rule) == 0 then list[#list + 1] = name end
  end
  table.sort(list)
  return list
end

function F.RuleLine(rule)
  rule = rule or F.Rule()
  return "Loot rule: " .. F.RULES[rule].name .. ". " .. F.RULES[rule].text
end

-- Runs and rolls -----------------------------------------------------------------------------------------------
local function zoneName()
  local inInst, kind = false, nil
  if IsInInstance then inInst, kind = IsInInstance() end
  local zone = (inInst and GetInstanceInfo and GetInstanceInfo()) or (GetRealZoneText and GetRealZoneText()) or "?"
  return zone, inInst and (kind == "party" or kind == "raid")
end

function F.CurrentRun(create)
  local run = session.run
  -- After a /reload the run in progress is still the newest saved one: carry on with it.
  if not run and me and me.runs[1] then
    local r = me.runs[1]
    if r.inside and r.zone == zoneName() and stamp() - (r.last or r.start) <= F.RUN_IDLE then run = r end
  end
  if run and stamp() - (run.last or run.start) > F.RUN_IDLE then run = nil end
  if run or not create then session.run = run; return run end
  local zone = zoneName()
  run = { zone = zone, start = stamp(), last = stamp(), rolls = {} }
  table.insert(me.runs, 1, run)
  while #me.runs > F.MAX_RUNS do table.remove(me.runs) end
  session.run = run
  return run
end

-- Entering an instance starts a run there; leaving it ends the run.
function F.OnZone()
  local zone, inside = zoneName()
  local run = session.run or (inside and F.CurrentRun(false))
  if inside then
    if not run or run.zone ~= zone or stamp() - (run.last or run.start) > F.RUN_IDLE then
      session.run = nil
      run = F.CurrentRun(true)
    end
  elseif run and run.inside then
    run.inside = nil
    session.run = nil
  end
  if session.run then session.run.inside = inside or nil end
end

local function newRoll(run, link, rollID)
  local facts = F.Facts(link)
  local roll = { link = link, item = F.ItemName(link), key = itemKey(link), t = stamp(), choices = {}, id = rollID,
    quality = facts and facts.quality, bind = facts and facts.bind }
  run.rolls[#run.rolls + 1] = roll
  while #run.rolls > F.MAX_ROLLS do table.remove(run.rolls, 1) end
  run.last = stamp()
  return roll
end

-- The newest unfinished roll for this item that fits the test.
local function findRoll(run, key, test)
  if not run then return nil end
  for i = #run.rolls, 1, -1 do
    local r = run.rolls[i]
    if r.key == key and not r.done and (not test or test(r)) then return r end
  end
end

local function playerRec(name, class, level)
  local p = db.players[name]
  if not p then
    p = { needs = 0, flagged = 0, wins = 0, recent = {} }
    db.players[name] = p
  end
  p.class = class or p.class
  p.level = level or p.level
  p.seen = stamp()
  return p
end
F.PlayerRec = playerRec

function F.PrunePlayers()
  local list = {}
  for name, p in pairs(db.players) do list[#list + 1] = { name = name, seen = p.seen or 0 } end
  if #list <= F.MAX_PLAYERS then return end
  table.sort(list, function(a, b) return a.seen > b.seen end)
  for i = F.MAX_PLAYERS + 1, #list do db.players[list[i].name] = nil end
end

local function judgeChoice(roll, name, choice, retry)
  local class, level = F.ClassOf(name)
  choice.class = class
  local facts = F.Facts(roll.link)
  if not facts then
    if not retry then session.judgeLater[#session.judgeLater + 1] = { roll = roll, name = name, tries = 0 } end
    choice.pending = true
    return false
  end
  roll.quality, roll.bind = facts.quality, facts.bind
  choice.pending = nil
  local reasons = F.Judge(facts, class, level, roll.rule)
  if #reasons > 0 then choice.why = F.WhyText(reasons); choice.codes = {}
    for _, r in ipairs(reasons) do choice.codes[#choice.codes + 1] = r[1] end
  end
  return true
end

local function reportNeed(roll, name, choice)
  local p = playerRec(name, choice.class)
  p.needs = p.needs + 1
  if choice.why then
    p.flagged = p.flagged + 1
    table.insert(p.recent, 1, { item = roll.item, why = choice.why, t = stamp() })
    while #p.recent > 5 do table.remove(p.recent) end
    if name == UnitName("player") then
      note(string.format("Heads-up: your Need on %s breaks the group's rule (%s).", roll.link or roll.item, choice.why))
    elseif db.opts.watch then
      local cname = choice.class and F.CLASSES[choice.class] and F.CLASSES[choice.class].name or "?"
      note(string.format("%s (%s) rolled Need on %s: %s.", name, cname, roll.link or roll.item, choice.why))
    end
  end
end

-- Items the client had not loaded yet get judged a moment later.
function F.JudgeLater()
  local list = session.judgeLater
  session.judgeLater = {}
  for _, e in ipairs(list) do
    local choice = e.roll.choices[e.name]
    if choice and choice.pending then
      if judgeChoice(e.roll, e.name, choice, true) then
        reportNeed(e.roll, e.name, choice)
      elseif e.tries < 5 then
        e.tries = e.tries + 1
        session.judgeLater[#session.judgeLater + 1] = e
      else
        -- Still unknown: count the Need without judging it.
        choice.pending = nil
        reportNeed(e.roll, e.name, choice)
      end
    end
  end
  if #session.judgeLater > 0 and C_Timer and C_Timer.After then C_Timer.After(1, F.JudgeLater) end
  F.Changed("rolls")
end

-- One loot message.
function F.OnLoot(msg)
  local m = F.Parse(msg)
  if not m or m.kind == "auto" then return m end
  local link = m.item
  local key = itemKey(link)
  if m.kind == "need" or m.kind == "greed" or m.kind == "pass" then
    local run = F.CurrentRun(true)
    local roll = findRoll(run, key, function(r) return r.choices[m.who] == nil end) or newRoll(run, link)
    roll.rule = roll.rule or F.Rule()
    local choice = { c = m.kind }
    roll.choices[m.who] = choice
    run.last = stamp()
    if m.kind == "need" then
      local pendingBefore = #session.judgeLater
      if judgeChoice(roll, m.who, choice) then
        reportNeed(roll, m.who, choice)
      elseif pendingBefore == 0 and C_Timer and C_Timer.After then
        C_Timer.After(1, F.JudgeLater)
      end
    else
      playerRec(m.who, F.ClassOf(m.who))
    end
  elseif m.kind == "roll" then
    local roll = findRoll(session.run, key, function(r) return r.choices[m.who] and not r.choices[m.who].num end)
    if roll then roll.choices[m.who].num = m.num end
  elseif m.kind == "won" then
    local roll = findRoll(session.run, key, function(r) return r.choices[m.who] ~= nil end) or findRoll(session.run, key)
    if roll then
      roll.winner, roll.done = m.who, true
      local choice = roll.choices[m.who]
      if choice then
        local p = playerRec(m.who, choice.class)
        p.wins = p.wins + 1
        if choice.c == "need" then p.needWins = (p.needWins or 0) + 1 end
      end
      if roll.id then session.open[roll.id] = nil end
    end
  elseif m.kind == "allpass" then
    local roll = findRoll(session.run, key)
    if roll then roll.done, roll.allPassed = true, true; if roll.id then session.open[roll.id] = nil end end
  end
  F.Changed("rolls")
  return m
end

-- Roll windows -----------------------------------------------------------------------------------------------------
-- What the roll window should say for you, and who else could fairly Need it.
function F.HintFor(link)
  local facts = F.Facts(link)
  if not facts then return nil end
  local rule = F.Rule()
  local _, myClass = UnitClass("player")
  local mine = F.Judge(facts, myClass, UnitLevel("player"), rule)
  local fair = F.FairFor(facts, rule)
  local text
  if rule == "ffa" then
    text = "Free for all"
  elseif #mine == 0 then
    text = "|cff40c040Need fits you|r"
  else
    text = "|cffff7060Greed: " .. F.WhyText(mine) .. "|r"
  end
  if rule ~= "ffa" and groupKind() then
    local others = {}
    for _, n in ipairs(fair) do if n ~= UnitName("player") then others[#others + 1] = n end end
    text = text .. "\n" .. (#others > 0 and ("Fair Need: " .. table.concat(others, ", ")) or "No one else should Need")
  end
  return text, #mine == 0, fair
end

function F.OnStartRoll(rollID)
  local link = GetLootRollItemLink and GetLootRollItemLink(rollID)
  if not link then return end
  local run = F.CurrentRun(true)
  local roll = newRoll(run, link, rollID)
  roll.rule = F.Rule()
  session.open[rollID] = roll
  local text, fits = F.HintFor(link)
  if F.Paused() then F.Changed("rolls"); return end
  if not text and C_Timer and C_Timer.After then
    C_Timer.After(0.5, function() if session.open[rollID] then F.ShowHint(rollID, F.HintFor(link)) end end)
  else
    if not F.ShowHint(rollID, text) and C_Timer and C_Timer.After then
      -- The game may open the roll window after this event; try once more.
      C_Timer.After(0.2, function() if session.open[rollID] then F.ShowHint(rollID, text) end end)
    end
    if db.opts.hint and roll.quality and roll.quality >= 2 and F.Rule() ~= "ffa" and not fits then
      note(string.format("%s: %s", link, (plain(text):gsub("\n", ". "))))
    end
  end
  F.Changed("rolls")
end

function F.ShowHint(rollID, text)
  if not text or F.Paused() then return end
  for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
    local frame = _G["GroupLootFrame" .. i]
    if frame and frame.rollID == rollID then
      if not frame.fairrollText then
        -- Beside the window, so stacked roll windows never cover it.
        frame.fairrollText = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        frame.fairrollText:SetPoint("LEFT", frame, "RIGHT", 6, 0)
        frame.fairrollText:SetWidth(190)
        frame.fairrollText:SetJustifyH("LEFT")
      end
      frame.fairrollText:SetText(text)
      frame.fairrollText:Show()
      return frame
    end
  end
end

-- Hides every hint beside the roll windows (used when pausing).
function F.HideHints()
  for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
    local frame = _G["GroupLootFrame" .. i]
    if frame and frame.fairrollText then frame.fairrollText:Hide() end
  end
end

function F.OnCancelRoll(rollID)
  for i = 1, (NUM_GROUP_LOOT_FRAMES or 4) do
    local frame = _G["GroupLootFrame" .. i]
    if frame and frame.rollID == rollID and frame.fairrollText then frame.fairrollText:Hide() end
  end
end

-- Summaries -------------------------------------------------------------------------------------------------------
function F.RunSummary(run)
  local wins, needs, flagged = {}, {}, {}
  for _, r in ipairs(run.rolls) do
    if r.winner then wins[r.winner] = (wins[r.winner] or 0) + 1 end
    for name, c in pairs(r.choices) do
      if c.c == "need" then needs[name] = (needs[name] or 0) + 1 end
      if c.why then flagged[name] = (flagged[name] or 0) + 1 end
    end
  end
  local names = {}
  for name in pairs(needs) do names[name] = true end
  for name in pairs(wins) do names[name] = true end
  local list = {}
  for name in pairs(names) do list[#list + 1] = { name = name, wins = wins[name] or 0, needs = needs[name] or 0, flagged = flagged[name] or 0 } end
  table.sort(list, function(a, b) if a.wins ~= b.wins then return a.wins > b.wins end return a.name < b.name end)
  return list
end

function F.PlayerLine(name)
  local p = db.players[name]
  if not p or (p.needs or 0) == 0 then return nil end
  local line = string.format("%d Need%s seen", p.needs, p.needs == 1 and "" or "s")
  if p.flagged > 0 then
    line = line .. string.format(", %d against the rule", p.flagged)
    if p.recent[1] then line = line .. string.format(" (last: %s, %s)", p.recent[1].item, p.recent[1].why) end
  else
    line = line .. ", all fair"
  end
  return line
end

function F.Players()
  local list = {}
  for name, p in pairs(db.players) do
    if (p.needs or 0) > 0 or (p.wins or 0) > 0 then list[#list + 1] = { name = name, rec = p } end
  end
  table.sort(list, function(a, b)
    if a.rec.flagged ~= b.rec.flagged then return a.rec.flagged > b.rec.flagged end
    if a.rec.needs ~= b.rec.needs then return a.rec.needs > b.rec.needs end
    return a.name < b.name
  end)
  return list
end

function F.RollLine(r)
  local parts = {}
  local order = {}
  for name in pairs(r.choices) do order[#order + 1] = name end
  table.sort(order, function(a, b)
    local ca, cb = r.choices[a], r.choices[b]
    local rank = { need = 1, greed = 2, pass = 3 }
    if rank[ca.c] ~= rank[cb.c] then return rank[ca.c] < rank[cb.c] end
    return a < b
  end)
  for _, name in ipairs(order) do
    local c = r.choices[name]
    parts[#parts + 1] = string.format("%s %s%s%s", name, c.c, c.num and (" " .. c.num) or "", c.why and " (!)" or "")
  end
  local result = r.winner and ("won by " .. r.winner) or (r.allPassed and "everyone passed" or "open")
  return string.format("%s: %s. %s", r.item, result, table.concat(parts, ", "))
end

-- Init, changes -----------------------------------------------------------------------------------------------------
local listeners = {}
function F.OnChange(fn) listeners[#listeners + 1] = fn end
function F.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

local function charKey()
  local name = UnitName("player") or "?"
  local realm = (GetNormalizedRealmName and GetNormalizedRealmName()) or ""
  realm = realm:gsub("%s", "")
  return realm ~= "" and (name .. "-" .. realm) or name
end

function F.Init()
  FairrollDB = FairrollDB or {}
  db = FairrollDB
  db.chars = db.chars or {}
  db.players = db.players or {}
  db.opts = db.opts or {}
  for k, v in pairs({ watch = true, hint = true, tooltip = true, sync = true, quiet = false, rule = F.DEFAULT_RULE }) do
    if db.opts[k] == nil then db.opts[k] = v end
  end
  if not F.RULES[db.opts.rule] then db.opts.rule = F.DEFAULT_RULE end
  local key = charKey()
  db.chars[key] = db.chars[key] or {}
  me = db.chars[key]
  me.runs = me.runs or {}
  F.db, F.me = db, me
  buildPatterns()
  F.PrunePlayers()
end

-- Slash ---------------------------------------------------------------------------------------------------------------
local function HELP() return {   -- built on use, so it names the command that works
  F.CMD .. " - open the window",
  F.CMD .. " rule [use|main|boe|ffa] - show or set the loot rule (the leader's rule is shared with the group)",
  F.CMD .. " tell - post the rule in party or raid chat",
  F.CMD .. " last - the last rolls of this run",
  F.CMD .. " player <name> - what you have seen from a player",
  F.CMD .. " forget <name> - delete a player's record",
  F.CMD .. " watch | hint | tooltip | sync - toggle Need alerts, roll hints, unit tooltips, group sharing",
  F.CMD .. " off | on - pause or resume Fairroll on this character (rolls are still logged quietly); " .. F.CMD .. " quiet - no chat lines",
} end

function F.FindRule(text)
  text = (text or ""):lower()
  if F.RULES[text] then return text end
  for _, k in ipairs(F.RULE_ORDER) do
    if F.RULES[k].name:lower():find(text, 1, true) and text ~= "" then return k end
  end
end

function F.Slash(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    me.paused = true
    F.HideHints()
    if F.Hide then F.Hide() end
    say("paused on this character. " .. F.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    me.paused = nil
    say("on.")
  elseif cmd == "" and F.Paused() then
    say("paused – " .. F.CMD .. " on to resume")
  elseif cmd == "" or cmd == "show" then
    if F.Toggle then F.Toggle() else F.Slash("rule") end
  elseif cmd == "rule" then
    if rest == "" then
      say(F.RuleLine() .. (F.RuleBy() and (" (set by " .. F.RuleBy() .. ")") or ""))
      return
    end
    local r = F.FindRule(rest)
    if not r then say("Rules: use, main, boe, ffa.") return end
    db.opts.rule = r
    if groupKind() and isLeader(UnitName("player")) then
      session.groupRule = nil
      F.Broadcast(true)
      say("Group rule set: " .. F.RULES[r].name .. ". Members with Fairroll see it; " .. F.CMD .. " tell posts it in chat.")
    elseif session.groupRule then
      say("Your own rule is now " .. F.RULES[r].name .. ", but the leader's rule (" .. F.RULES[session.groupRule.rule].name .. ") applies in this group.")
    else
      say("Rule set: " .. F.RULES[r].name .. ".")
    end
    F.Changed("rule")
  elseif cmd == "tell" then
    local kind = chatChannel()
    if not kind then say("You are not in a group.") return end
    if chatLocked() then say("Chat is locked right now (boss encounter); nothing was posted. Try again after the fight.") return end
    if not pcall(SendChatMessage, "[Fairroll] " .. F.RuleLine(), kind) then say("The game did not post the rule.") end
  elseif cmd == "last" then
    local run = session.run or me.runs[1]
    if not run or #run.rolls == 0 then say("No rolls seen yet.") return end
    say(run.zone .. ":")
    for i = math.max(1, #run.rolls - 4), #run.rolls do say("  " .. F.RollLine(run.rolls[i])) end
  elseif cmd == "player" then
    local name = rest:gsub("^%l", string.upper)
    local line = F.PlayerLine(name)
    say(name .. ": " .. (line or "no Need rolls seen."))
  elseif cmd == "forget" then
    local name = rest:gsub("^%l", string.upper)
    if db.players[name] then db.players[name] = nil; say("Forgot " .. name .. "."); F.Changed("players")
    else say("No record for " .. name .. ".") end
  elseif cmd == "watch" or cmd == "hint" or cmd == "tooltip" or cmd == "sync" or cmd == "quiet" then
    db.opts[cmd] = not db.opts[cmd]
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "sync" and not db.opts.sync then session.groupRule = nil; F.Changed("rule") end
  else
    for _, l in ipairs(HELP()) do say(l) end
  end
end

-- Events ------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
F.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "GROUP_ROSTER_UPDATE",
  "PARTY_LEADER_CHANGED", "CHAT_MSG_ADDON", "CHAT_MSG_LOOT", "START_LOOT_ROLL", "CANCEL_LOOT_ROLL", "PLAYER_LEVEL_UP" }) do
  f:RegisterEvent(e)
end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Fairroll" then
      F.Init()
      if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(F.PREFIX) end
      F.RegisterSlash()
      SlashCmdList.FAIRROLL = F.Slash
      if F.HookTooltip then F.HookTooltip() end
    end
  elseif not me then
    return
  elseif event == "PLAYER_LOGIN" then
    F.ScanRoster()
  elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    F.ScanRoster()
    F.OnZone()
  elseif event == "GROUP_ROSTER_UPDATE" or event == "PARTY_LEADER_CHANGED" then
    local wasGrouped = session.grouped
    F.ScanRoster()
    session.grouped = groupKind() and true or false
    F.CheckGroupRule()
    if session.grouped then
      if isLeader(UnitName("player")) then F.Broadcast() elseif not session.groupRule then F.Query() end
    end
    if wasGrouped and not session.grouped then session.lastQuery = nil end
    F.Changed("group")
  elseif event == "CHAT_MSG_ADDON" then
    F.OnAddonMessage(...)
  elseif event == "CHAT_MSG_LOOT" then
    F.OnLoot(...)
  elseif event == "START_LOOT_ROLL" then
    F.OnStartRoll(...)
  elseif event == "CANCEL_LOOT_ROLL" then
    F.OnCancelRoll(...)
  elseif event == "PLAYER_LEVEL_UP" then
    local r = session.roster[UnitName("player") or "?"]
    if r then r.level = ... or r.level end
  end
end)
