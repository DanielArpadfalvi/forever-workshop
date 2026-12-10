-- Assignwise: raid assignments written as plain lines ("{skull}: Tankone"), checked against the roster,
-- sent to the raid by addon message, and shown to every player as "your job". Posts to chat or whispers only on click.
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
local A = _G.Assignwise
A.VERSION = "0.1.5"

local db
local state = { incoming = {}, acks = {}, sentId = nil, sentTo = {}, queue = {}, pumping = false, lastAnswer = {}, wasInGroup = false, myIds = {} }
A.state = state

local function now() return GetTime() end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7fb2ffAssignwise:|r " .. msg) end
A.say = say
-- Paused on this character (/assign off): nothing pops up, prints or plays on its own and plans from the raid
-- are not taken in; /assign still opens the window and every command still works.
function A.IsPaused() return AssignwiseCharDB and AssignwiseCharDB.paused == true end
local function api(ns, name) return (ns and ns[name]) or _G[name] end

local function trim(s) return (s or ""):gsub("^%s+", ""):gsub("%s+$", "") end
A.trim = trim

local function shortName(name)
  if not name then return nil end
  if Ambiguate then return Ambiguate(name, "none") end
  return (name:gsub("%-.*$", ""))
end
A.shortName = shortName

-- Lowercase that also folds accented Latin capitals (UTF-8 C3 80-9E), so "ÁRNYÉK" and "Árnyék" match.
local function lower(s)
  return (s:lower():gsub("\195([\128-\158])", function(c)
    local b = c:byte()
    if b == 151 then return "\195" .. c end
    return "\195" .. string.char(b + 32)
  end))
end
A.Lower = lower
local function key(name) return lower(shortName(name) or "") end

-- Parsing --------------------------------------------------------------------------------------------------------------
-- A token that can stand in a names list: one word made of letters (accents allowed), a class word, a group, or "all".
local function groupOf(tok)
  local g = tok:match("^[gG](%d)$") or tok:lower():match("^group%s*(%d)$")
  g = tonumber(g)
  if g and g >= 1 and g <= 8 then return g end
end

function A.Token(raw)
  local tok = trim(raw)
  local note = tok:match("%((.-)%)%s*$")
  if note then tok = trim(tok:gsub("%s*%(.-%)%s*$", "")) end
  if tok == "" then return nil end
  local low = lower(tok)
  if A.ALL_WORDS[low] then return { kind = "all", text = tok, note = note } end
  if A.CLASS_WORDS[low] then return { kind = "class", class = A.CLASS_WORDS[low], text = tok, note = note } end
  local g = groupOf(tok)
  if g then return { kind = "group", group = g, text = tok, note = note } end
  if tok:find("^[%a\128-\255][%a\128-\255']*$") and #tok <= 24 then return { kind = "name", name = tok, key = low, text = tok, note = note } end
  return nil
end

-- Lines: "Label: name, name (note)" assigns; "Label:" with nothing after is an open slot; anything else is a note.
function A.Parse(text)
  local plan = { lines = {} }
  for raw in ((text or "") .. "\n"):gmatch("(.-)\r?\n") do
    local line = trim(raw):sub(1, A.MAX_LINE)
    if line ~= "" and #plan.lines < A.MAX_LINES then
      local label, rest = line:match("^(.-):%s*(.*)$")
      local entry = { raw = line }
      if label and trim(label) ~= "" then
        label = trim(label)
        entry.label = label
        if A.ALL_WORDS[label:lower()] then
          entry.kind, entry.text = "all", rest
        elseif rest == "" then
          entry.kind = "open"
        else
          local tokens, okAll = {}, true
          for part in (rest .. ","):gmatch("([^,/&]*)[,/&]") do
            if trim(part) ~= "" then
              local t = A.Token(part)
              if not t then okAll = false break end
              tokens[#tokens + 1] = t
            end
          end
          if okAll and #tokens > 0 then entry.kind, entry.tokens = "assign", tokens
          else entry.kind, entry.text = "note", rest end
        end
      else
        entry.kind, entry.text = "note", line
      end
      plan.lines[#plan.lines + 1] = entry
    end
  end
  return plan
end

-- Roster ---------------------------------------------------------------------------------------------------------------
function A.GroupKind()
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
end

-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
function A.Lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end

-- The group's own channel: INSTANCE_CHAT in an instance group (dungeon finder, battleground), else RAID or PARTY.
function A.Channel()
  local kind = A.GroupKind()
  if not kind then return nil end
  local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
  if inst and home and IsInGroup and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return kind
end

-- { {name, key, class, group, online, lead} }, yourself included.
function A.Roster()
  local out = {}
  local kind = A.GroupKind()
  if kind == "RAID" then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do
      local name, rank, sub, _, _, class, _, online = GetRaidRosterInfo(i)
      if name and not isSecret(name) then out[#out + 1] = { name = shortName(name), key = key(name), class = class, group = sub or 1, online = online and true or false, lead = (rank or 0) >= 1 } end
    end
  else
    local units = { "player" }
    if kind == "PARTY" then for i = 1, 4 do units[#units + 1] = "party" .. i end end
    for _, u in ipairs(units) do
      local name = UnitName(u)
      if name and not isSecret(name) then
        local _, class = UnitClass(u)
        out[#out + 1] = { name = shortName(name), key = key(name), class = class, group = 1,
          online = (u == "player") or not UnitIsConnected or UnitIsConnected(u) and true or false,
          lead = (UnitIsGroupLeader and UnitIsGroupLeader(u)) or (UnitIsGroupAssistant and UnitIsGroupAssistant(u)) or false }
      end
    end
  end
  return out
end

function A.Me()
  local name = UnitName("player")
  for _, r in ipairs(A.Roster()) do if r.key == key(name) then return r end end
  local _, class = UnitClass("player")
  return { name = name, key = key(name), class = class, group = 1, online = true }
end

local function matches(tok, member)
  if tok.kind == "all" then return true end
  if tok.kind == "class" then return member.class == tok.class end
  if tok.kind == "group" then return member.group == tok.group end
  return tok.key == member.key
end
A.Matches = matches

-- The lines that concern one member: assignments that name them (or their class, group, everyone) and "Everyone:" lines.
function A.LinesFor(plan, member)
  local out = {}
  for _, l in ipairs(plan.lines) do
    if l.kind == "all" then
      out[#out + 1] = { line = l }
    elseif l.kind == "assign" then
      for _, t in ipairs(l.tokens) do
        if matches(t, member) then out[#out + 1] = { line = l, note = t.note, by = t.kind } break end
      end
    end
  end
  return out
end

function A.LineText(entry)
  local l = entry.line or entry
  local s = l.raw
  if entry.note then s = s .. "  (" .. entry.note .. ")" end
  return s
end

-- Problems with a plan against the roster you are in.
function A.Check(plan, roster)
  roster = roster or A.Roster()
  local byKey = {}
  for _, r in ipairs(roster) do byKey[r.key] = r end
  local res = { unknown = {}, offline = {}, open = {}, unassigned = {}, assigned = {}, counts = {}, empty = {} }
  local seenUnknown, seenOffline = {}, {}
  for _, l in ipairs(plan.lines) do
    if l.kind == "open" then res.open[#res.open + 1] = l.label end
    if l.kind == "assign" then
      local any = false
      for _, t in ipairs(l.tokens) do
        if t.kind == "name" then
          local r = byKey[t.key]
          if not r then
            if not seenUnknown[t.key] then seenUnknown[t.key] = true; res.unknown[#res.unknown + 1] = t.name end
          else
            any = true
            res.assigned[r.key] = true
            if not r.online and not seenOffline[r.key] then seenOffline[r.key] = true; res.offline[#res.offline + 1] = r.name end
          end
        else
          for _, r in ipairs(roster) do
            if matches(t, r) then any = true; if t.kind ~= "all" then res.assigned[r.key] = true end end
          end
        end
      end
      if not any then res.empty[#res.empty + 1] = l.label end
    end
  end
  for _, r in ipairs(roster) do
    if not res.assigned[r.key] then
      res.unassigned[#res.unassigned + 1] = r.name
      if r.class then res.counts[r.class] = (res.counts[r.class] or 0) + 1 end
    end
  end
  table.sort(res.unassigned)
  return res
end

-- Display: {skull} -> icon texture.
function A.Icons(s)
  return (s:gsub("{(%w+)}", function(w)
    local i = A.ICONS[w:lower()]
    if i then return "|TInterface\\TargetingFrame\\UI-RaidTargetingIcon_" .. i .. ":0|t" end
  end))
end

-- Sending ---------------------------------------------------------------------------------------------------------------
-- Messages: "H:id:total:plan name" then "C:id:seq:payload" chunks of the lines joined by "^".
A.CHUNK = 230
function A.Encode(name, text, id)
  local lines = {}
  for _, l in ipairs(A.Parse(text).lines) do lines[#lines + 1] = (l.raw:gsub("%^", "")) end
  local body = table.concat(lines, "^")
  local chunks = {}
  local i = 1
  repeat
    chunks[#chunks + 1] = body:sub(i, i + A.CHUNK - 1)
    i = i + A.CHUNK
  until i > #body
  local msgs = { string.format("H:%s:%d:%s", id, #chunks, (name or "Plan"):gsub("[:%^]", ""):sub(1, 40)) }
  for n, c in ipairs(chunks) do msgs[#msgs + 1] = string.format("C:%s:%d:%s", id, n, c) end
  return msgs
end

local function rawSend(msg, kind, target)
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f or not kind or A.Lockdown() then return false end
  local ok, res = pcall(f, A.PREFIX, msg, kind, target)
  return ok and (res == nil or res == true or res == 0)
end

-- Chat lines (posts, whispers): never while chat is locked, and an error never stops the queue.
local function chatSend(msg, kind, lang, target)
  if A.Lockdown() then return false end
  return (pcall(SendChatMessage, msg, kind, lang, target))
end

-- Addon messages are throttled by the client: a few at once, then about one a second.
local function pump()
  local item = table.remove(state.queue, 1)
  if not item then state.pumping = false return end
  pcall(item.fn, unpack(item.args, 1, item.n))   -- one failed send must not stop the queue for good
  if C_Timer and C_Timer.After then
    C_Timer.After(item.gap or 0.3, pump)   -- keeps the gap even when the next message is queued later
  else
    pump()
  end
end
function A.Enqueue(fn, gap, ...)
  state.queue[#state.queue + 1] = { fn = fn, gap = gap, args = { ... }, n = select("#", ...) }
  if not state.pumping then state.pumping = true; pump() end
end

function A.NewId()
  state.counter = (state.counter or 0) + 1
  return string.format("%x%x", math.floor(now() * 10) % 65536, state.counter % 256)
end

function A.IsLead()
  local kind = A.GroupKind()
  if not kind then return false end
  return (UnitIsGroupLeader and UnitIsGroupLeader("player")) or (kind == "RAID" and UnitIsGroupAssistant and UnitIsGroupAssistant("player")) or false
end

local function sendPlan(name, text, kind, target)
  local id = A.NewId()
  state.myIds[id] = true
  local msgs = A.Encode(name, text, id)
  for i, m in ipairs(msgs) do A.Enqueue(rawSend, i >= 4 and 1.1 or 0.2, m, kind, target) end
  return id
end

-- Sends the plan to the group; you see it as everyone else does.
function A.Send(name)
  name = name or db.active
  local text = name and db.plans[name]
  if not text then say("No plan named " .. tostring(name) .. ".") return false end
  local kind = A.GroupKind()
  if not kind then say("You are not in a group.") return false end
  if not A.IsLead() then say("Only the leader or an assistant can send assignments.") return false end
  -- the client limits addon messages in combat: send between pulls
  if InCombatLockdown and InCombatLockdown() then say("In combat: send the plan between pulls.") return false end
  if A.Lockdown() then say("Chat is locked during this encounter: send the plan after it.") return false end
  local id = sendPlan(name, text, A.Channel())
  state.sentId, state.acks, state.sentAt, state.sentName = id, {}, now(), name
  state.acks[key(UnitName("player"))] = true
  -- Kept in the saved variables so a /reload does not forget what was sent and who has it.
  db.sent = { id = id, name = name, acks = state.acks }
  A.Receive(name, text, UnitName("player"), id)
  say(string.format("Sent \"%s\" to the %s.", name, kind == "RAID" and "raid" or "party"))
  A.Changed("sent")
  return id
end

-- Posts the plan to raid or party chat, one line at a time. Only on click.
function A.Post(name)
  name = name or db.active
  local text = name and db.plans[name]
  local kind = A.GroupKind()
  if not text or not kind then say(kind and "Nothing to post." or "You are not in a group.") return 0 end
  if A.Lockdown() then say("Chat is locked during this encounter: post the plan after it.") return 0 end
  local chan = A.Channel()
  local n = 0
  for _, l in ipairs(A.Parse(text).lines) do
    if l.kind ~= "open" then
      A.Enqueue(chatSend, 0.35, l.raw:sub(1, 250), chan)
      n = n + 1
    end
  end
  return n
end

-- Whispers their lines to assigned members who have not confirmed with the addon. Only on click.
function A.WhisperMissing(name)
  name = name or state.sentName or db.active
  local text = name and db.plans[name]
  if not text then return 0 end
  if A.Lockdown() then return 0 end
  local plan = A.Parse(text)
  local n = 0
  for _, r in ipairs(A.Roster()) do
    if r.online and not state.acks[r.key] and r.key ~= key(UnitName("player")) then
      local mine = {}
      for _, e in ipairs(A.LinesFor(plan, r)) do if e.line.kind == "assign" then mine[#mine + 1] = A.LineText(e) end end
      if #mine > 0 then
        local msg = "[Assignwise] Your job: " .. table.concat(mine, " | ")
        A.Enqueue(chatSend, 0.35, msg:sub(1, 250), "WHISPER", nil, r.name)
        n = n + 1
      end
    end
  end
  return n
end

-- Receiving ---------------------------------------------------------------------------------------------------------------
function A.Trusted(sender)
  local k = key(sender)
  if k == key(UnitName("player")) then return true end
  for _, r in ipairs(A.Roster()) do
    if r.key == k then return r.lead end
  end
  return false
end

function A.Receive(name, text, from, id)
  local old = db.received
  db.received = { name = name, text = text, from = shortName(from), id = id, at = time and time() or 0 }
  local plan = A.Parse(text)
  local mine = A.LinesFor(plan, A.Me())
  local oldMine = old and A.LinesFor(A.Parse(old.text), A.Me()) or {}
  local changed = #mine ~= #oldMine
  if not changed then for i = 1, #mine do if A.LineText(mine[i]) ~= A.LineText(oldMine[i]) then changed = true break end end end
  if key(from) ~= key(UnitName("player")) then
    if (changed or not old) and not db.quiet then
      if #mine > 0 then
        say("Your job (" .. name .. "): " .. A.Icons(table.concat((function() local t = {} for _, e in ipairs(mine) do t[#t + 1] = A.LineText(e) end return t end)(), " | ")))
      else
        say("New assignments (" .. name .. "); nothing for you personally. /assign to read them.")
      end
    end
    if (changed or not old) and db.sound and PlaySound then PlaySound(8959) end
  end
  A.Changed("received")
  return mine
end

-- Is this sender in your group right now?
function A.InGroup(sender)
  local k = key(sender)
  for _, r in ipairs(A.Roster()) do if r.key == k then return true end end
  return false
end

-- Addon messages are untrusted: group channels (answers and acks by whisper), bounded length,
-- and only from players in your group.
local CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true, WHISPER = true }
local GROUP_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }
A.MAX_CHUNKS = 40

function A.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= A.PREFIX or type(msg) ~= "string" or type(sender) ~= "string" or #msg > 255 then return end
  if not CHANNELS[channel] then return end
  local from = shortName(sender)
  local me = key(UnitName("player"))
  local typ = msg:sub(1, 1)
  if A.IsPaused() and typ ~= "A" then return end
  if typ == "H" then
    if key(from) == me then return end
    local id, total, name = msg:match("^H:(%w+):(%d+):(.*)$")
    if not id or tonumber(total) < 1 or tonumber(total) > A.MAX_CHUNKS or not A.Trusted(from) then return end
    state.incoming[from] = { id = id, total = tonumber(total), name = name ~= "" and name or "Plan", parts = {}, got = 0, at = now() }
  elseif typ == "C" then
    if key(from) == me then return end
    local id, seq, payload = msg:match("^C:(%w+):(%d+):(.*)$")
    local inc = state.incoming[from]
    if not id or not inc or inc.id ~= id then return end
    seq = tonumber(seq)
    if seq < 1 or seq > inc.total or inc.parts[seq] then return end
    inc.parts[seq] = payload; inc.got = inc.got + 1
    if inc.got == inc.total then
      state.incoming[from] = nil
      local text = table.concat(inc.parts):gsub("%^", "\n")
      A.Receive(inc.name, text, from, id)
      rawSend("A:" .. id, "WHISPER", sender)
    end
  elseif typ == "A" then
    local id = msg:match("^A:(%w+)$")
    if id and state.myIds[id] and A.InGroup(from) then state.acks[key(from)] = true; A.Changed("ack") end
  elseif typ == "Q" then
    -- someone joined and asks for the current plan: the one who sent it answers, at most every 10 s per person
    if key(from) == me or not state.sentName or not A.IsLead() then return end
    if not GROUP_CHANNELS[channel] or not A.InGroup(from) then return end
    if state.lastAnswer[from] and now() - state.lastAnswer[from] < 10 then return end
    state.lastAnswer[from] = now()
    local text = db.plans[state.sentName]
    if text then sendPlan(state.sentName, text, "WHISPER", sender) end
  end
end

function A.AckSummary()
  local have, without = 0, {}
  for _, r in ipairs(A.Roster()) do
    if state.acks[r.key] then have = have + 1 elseif r.online then without[#without + 1] = r.name end
  end
  table.sort(without)
  return have, without
end

-- Plans ---------------------------------------------------------------------------------------------------------------------
function A.PlanNames()
  local t = {}
  for n in pairs(db.plans) do t[#t + 1] = n end
  table.sort(t, function(a, b) return a:lower() < b:lower() end)
  return t
end

function A.NewPlan(name, template)
  name = trim(name)
  if name == "" then return nil end
  name = name:gsub("[:%^]", ""):sub(1, 40)
  if db.plans[name] then db.active = name return name end
  local text = ""
  for _, t in ipairs(A.TEMPLATES) do if t.name:lower() == (template or ""):lower() then text = t.text end end
  if text == "" and template == nil then text = A.TEMPLATES[2].text end
  db.plans[name] = text
  db.active = name
  A.Changed("plans")
  return name
end

function A.SetText(name, text)
  if not db.plans[name] then return false end
  db.plans[name] = text or ""
  A.Changed("text")
  return true
end

function A.DeletePlan(name)
  if not db.plans[name] then return false end
  db.plans[name] = nil
  if db.active == name then db.active = A.PlanNames()[1] end
  A.Changed("plans")
  return true
end

function A.ReadyCheck()
  if not db.readyPopup or not db.received or A.IsPaused() then return end
  local mine = A.LinesFor(A.Parse(db.received.text), A.Me())
  if #mine == 0 then return end
  if A.ShowJob then A.ShowJob(true) end
  local t = {}
  for _, e in ipairs(mine) do t[#t + 1] = A.LineText(e) end
  if db.quiet then return end
  say("Ready check - your job: " .. A.Icons(table.concat(t, " | ")))
end

-- Changes, init, slash ---------------------------------------------------------------------------------------------------
local listeners = {}
function A.OnChange(fn) listeners[#listeners + 1] = fn end
function A.Changed(what) for _, fn in ipairs(listeners) do fn(what) end end

A.MAX_PLANS = 200
A.MAX_TEXT = 8000

-- Saved variables come back as a fresh, checked table: a broken entry is dropped instead of erroring later.
function A.Sanitize(src)
  if type(src) ~= "table" then src = {} end
  local out = { plans = {} }
  for k, v in pairs(A.DEFAULTS) do if type(src[k]) == type(v) then out[k] = src[k] else out[k] = v end end
  if type(src.quiet) == "boolean" then out.quiet = src.quiet end
  local n = 0
  if type(src.plans) == "table" then
    for name, text in pairs(src.plans) do
      if n >= A.MAX_PLANS then break end
      if type(name) == "string" and name ~= "" and #name <= 40 and type(text) == "string" then
        out.plans[name] = text:sub(1, A.MAX_TEXT); n = n + 1
      end
    end
  end
  if type(src.active) == "string" and out.plans[src.active] then out.active = src.active end
  local r = src.received
  if type(r) == "table" and type(r.text) == "string" and type(r.name) == "string" then
    out.received = { name = r.name:sub(1, 40), text = r.text:sub(1, A.MAX_TEXT),
      from = type(r.from) == "string" and r.from or nil, id = type(r.id) == "string" and r.id or nil,
      at = type(r.at) == "number" and r.at or 0 }
  end
  local sent = src.sent
  if type(sent) == "table" and type(sent.id) == "string" and type(sent.name) == "string" and out.plans[sent.name] then
    local acks = {}
    if type(sent.acks) == "table" then
      local c = 0
      for k, v in pairs(sent.acks) do
        if c >= 80 then break end
        if type(k) == "string" and v == true then acks[k] = true; c = c + 1 end
      end
    end
    out.sent = { id = sent.id, name = sent.name, acks = acks }
  end
  return out
end

function A.Init()
  AssignwiseDB = A.Sanitize(AssignwiseDB)
  db = AssignwiseDB
  if type(AssignwiseCharDB) ~= "table" then AssignwiseCharDB = {} end
  A.db = db
  local sent = db.sent
  if type(sent) == "table" and sent.id and sent.name and db.plans[sent.name] then
    state.sentId, state.sentName, state.acks = sent.id, sent.name, sent.acks
    state.myIds[sent.id] = true
  else
    db.sent = nil
  end
  if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(A.PREFIX) end
end

local HELP = {
  "/assign - the window: write plans, check them against the raid, send",
  "/assign new <name> [trash|boss|onyxia] - a new plan from a template",
  "/assign send [name] - send a plan to your raid or party (leader or assistant)",
  "/assign post [name] - post a plan to raid chat, line by line",
  "/assign whisper - whisper their lines to people without the addon",
  "/assign me - your own lines",
  "/assign frame | ready | sound | quiet [on|off] - the job frame, the ready-check reminder, the sound, chat lines",
  "/assign off | on - pause or resume Assignwise on this character",
  "Lines: \"{skull}: Tankone\", \"Heal tanks: Priestone, Druidone\", \"Decurse: mages\", \"Dispel: g1, g2\", \"Everyone: ...\"",
}

function A.Slash(input)
  input = trim(input or "")
  local cmd, rest = input:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "off" or cmd == "pause" or cmd == "on" or cmd == "resume" then
    local p = cmd == "off" or cmd == "pause"
    AssignwiseCharDB = AssignwiseCharDB or {}
    AssignwiseCharDB.paused = p or nil
    if p and A.HideAll then A.HideAll() end
    say(p and "paused on this character; /assign on to resume." or "on: plans from your raid leader are taken in again.")
    if not p then A.Changed("settings") end
  elseif cmd == "" then
    if A.IsPaused() then say("paused – /assign on to resume") end
    if A.Toggle then A.Toggle() end
  elseif cmd == "new" then
    local name, tpl = rest:match("^(.-)%s+(%a+)$")
    local isTpl = false
    for _, t in ipairs(A.TEMPLATES) do if tpl and t.name:lower() == tpl:lower() then isTpl = true end end
    if not isTpl then name, tpl = rest, nil end
    local n = A.NewPlan(name, tpl)
    if n then say("Plan \"" .. n .. "\" ready. Edit it in the window."); if A.Show then A.Show() end else say("Usage: /assign new <name> [trash|boss|onyxia]") end
  elseif cmd == "send" then
    A.Send(rest ~= "" and rest or nil)
  elseif cmd == "post" then
    local n = A.Post(rest ~= "" and rest or nil)
    if n > 0 then say("Posting " .. n .. " lines.") end
  elseif cmd == "whisper" then
    local n = A.WhisperMissing()
    say(n > 0 and ("Whispering " .. n .. " players.") or "Nobody to whisper: everyone with a job has the addon, or nobody has a job.")
  elseif cmd == "me" then
    if not db.received then say("No assignments received yet.") return end
    local mine = A.LinesFor(A.Parse(db.received.text), A.Me())
    if #mine == 0 then say("Nothing for you in \"" .. db.received.name .. "\".") end
    for _, e in ipairs(mine) do say(A.Icons(A.LineText(e))) end
  elseif cmd == "frame" or cmd == "ready" or cmd == "sound" or cmd == "quiet" then
    local k = cmd == "frame" and "showFrame" or (cmd == "ready" and "readyPopup" or (cmd == "sound" and "sound" or "quiet"))
    local arg = rest:lower()
    if arg == "on" then db[k] = true elseif arg == "off" then db[k] = false else db[k] = not db[k] end
    say(cmd .. " " .. (db[k] and "on" or "off") .. ".")
    A.Changed("settings")
  else
    for _, l in ipairs(HELP) do say(l) end
  end
end

-- Is a slash command free (not used by the game or another addon)?
function A.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= A.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "ASSIGNWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Events ------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
A.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "CHAT_MSG_ADDON", "GROUP_ROSTER_UPDATE", "READY_CHECK" }) do f:RegisterEvent(e) end

function A.ClearGroupPlan()
  db.received, db.sent = nil, nil
  state.sentId, state.sentName, state.acks = nil, nil, {}
end

function A.OnRoster()
  local inGroup = A.GroupKind() ~= nil
  if inGroup and not state.wasInGroup then
    -- just joined: ask whoever sent the current plan
    if not A.IsPaused() then rawSend("Q", A.Channel()) end
  elseif not inGroup and state.wasInGroup then
    -- Only a real leave clears the plan: right after login the group may not be known yet.
    A.ClearGroupPlan()
  end
  state.wasInGroup = inGroup
  A.Changed("roster")
end

f:SetScript("OnEvent", function(_, event, ...)
  if hasSecret(...) then return end
  if event == "ADDON_LOADED" then
    if ... == "Assignwise" then
      A.Init()
      -- /assignwise always; the short /assign only when nothing else uses it.
      SLASH_ASSIGNWISE1 = "/assignwise"
      if A.SlashFree("/assign") then SLASH_ASSIGNWISE2 = "/assign" end
      SlashCmdList.ASSIGNWISE = A.Slash
    end
  elseif not db then
    return
  elseif event == "PLAYER_LOGIN" then
    state.wasInGroup = A.GroupKind() ~= nil
    if state.wasInGroup and not db.received and not A.IsPaused() then rawSend("Q", A.Channel()) end
    -- Not in a group a while after login: the plan from the last group is over.
    if not state.wasInGroup and C_Timer and C_Timer.After then
      C_Timer.After(A.LOGIN_GRACE, function() if not A.GroupKind() then A.ClearGroupPlan(); A.Changed("roster") end end)
    elseif not state.wasInGroup then
      A.ClearGroupPlan()
    end
    A.Changed("login")
  elseif event == "CHAT_MSG_ADDON" then
    A.OnAddonMessage(...)
  elseif event == "GROUP_ROSTER_UPDATE" then
    A.OnRoster()
  elseif event == "READY_CHECK" then
    A.ReadyCheck()
  end
end)
