-- Muster: a pick-up raid builder for WoW: Forever.
-- Whisper "inv heal" and Muster invites you into the right slot, keeps a waitlist per role,
-- offers freed spots to the next in line, writes a live LFM line and checks Onyxia amulets.
-- Nothing is posted to public channels without a click.

-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
local M = {}
_G.Muster = M
M.VERSION = "0.1.5"
M.PREFIX = "MUSTER"
M.AMULET_ID = 16309 -- Drakefire Amulet
M.AMULET_NAME = "Drakefire Amulet"
M.INVITE_TIMEOUT = 120 -- seconds a pending invite holds a spot
M.OFFER_TIMEOUT = 120  -- seconds a waitlisted player has to answer an offered spot
M.REPLY_GAP = 15       -- never whisper the same player twice within this many seconds

M.RAIDS = {
  barrow = { key = "barrow", name = "The Barrow Deeps", short = "Barrow Deeps", size = 10, comp = { tank = 2, heal = 3, dps = 5 } },
  hyjal  = { key = "hyjal",  name = "Hyjal Summit",     short = "Hyjal",        size = 20, comp = { tank = 3, heal = 5, dps = 12 } },
  onyxia = { key = "onyxia", name = "Onyxia's Lair",    short = "Onyxia",       size = 40, comp = { tank = 4, heal = 10, dps = 26 }, amulet = true },
  custom = { key = "custom", name = "Custom raid",      short = "Raid",         size = 20, comp = { tank = 3, heal = 5, dps = 12 } },
}
M.RAID_ORDER = { "barrow", "hyjal", "onyxia", "custom" }
M.ROLES = { "tank", "heal", "dps" }
M.ROLE_LABEL = { tank = "tank", heal = "heal", dps = "dps" }

local DEFAULTS = {
  raid = "hyjal",
  keywords = { "inv", "invite", "+" },
  autoInvite = true,
  autoReply = true,
  roleOnly = true,       -- a short whisper that is only a role ("heal") counts as a request while recruiting
  channel = "LookingForGroup",
  adExtra = "",
  custom = { size = 20, tank = 3, heal = 5, dps = 12, name = "Custom raid" },
  blocked = {},          -- [name] = note
  seen = {},             -- [name] = { n = raids together, last = time, role }
  history = {},          -- { { raid, at, names = {...} } }
  window = {},
}

local db
local session          -- see M.NewSession
local lastReply = {}   -- [name] = GetTime()
local asked = {}       -- [name] = GetTime() we asked for a role (kept in session.asked so a reload keeps it)
local amuletAsked = {} -- [name] = true, whispered about the amulet (kept in session.amuletAsked)
M.STALE_AFTER = 3 * 3600 -- a saved session untouched this long is a finished raid, not one to resume

local function now() return GetTime() end
local function plain(v) if v == nil or (issecretvalue and issecretvalue(v)) then return nil end return v end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0b050Muster:|r " .. msg) end
M.say = say
-- /muster off pauses Muster on this character: whispers are ignored, nothing is sent or offered, the window closes.
local function paused() return MusterCharDB and MusterCharDB.paused and true or false end
M.IsPaused = paused

local function copy(t)
  if type(t) ~= "table" then return t end
  local c = {}
  for k, v in pairs(t) do c[k] = copy(v) end
  return c
end

-- API that moved between client generations -----------------------------------------------
local function api(ns, name) return (ns and ns[name]) or _G[name] end
local function Invite(name) local f = api(C_PartyInfo, "InviteUnit"); if f then f(name) end end
local function ToRaid() local f = api(C_PartyInfo, "ConvertToRaid"); if f then f() end end
local function ItemCount(id)
  local f = (C_Item and C_Item.GetItemCount) or GetItemCount
  return f and (f(id) or 0) or 0
end
local function InGroup() return IsInGroup and IsInGroup() end
local function InRaid() return IsInRaid and IsInRaid() end

-- Chat is locked during some encounters on the 12.x client: nothing can be sent then.
local function Lockdown()
  local f = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not f then return false end
  local ok, v = pcall(f)
  return ok and v == true
end
M.Lockdown = Lockdown

-- The group's own channel: INSTANCE_CHAT in an instance group (dungeon finder, battleground), else RAID or PARTY.
local function GroupChannel()
  if not InGroup() then return nil end
  local inst, home = LE_PARTY_CATEGORY_INSTANCE, LE_PARTY_CATEGORY_HOME
  if inst and home and IsInGroup(inst) and not IsInGroup(home) then return "INSTANCE_CHAT" end
  return InRaid() and "RAID" or "PARTY"
end
M.GroupChannel = GroupChannel

-- true when the message went out
local function Send(text, kind, target, chan)
  if Lockdown() then return false end
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or SendChatMessage
  if not f then return false end
  return (pcall(f, text, kind, nil, target or chan))
end
local function SendAddon(msg, kind, target)
  if not kind or Lockdown() then return false end
  local f = api(C_ChatInfo, "SendAddonMessage")
  if not f then return false end
  local ok, res = pcall(f, M.PREFIX, msg, kind, target)
  if not ok then return false end
  -- newer clients answer with an Enum.SendAddonMessageResult (Success = 0), older ones with true/false or nothing
  if type(res) == "number" then
    local success = (Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success) or 0
    return res == success
  end
  return res ~= false
end

-- Cut a chat line to the 255-byte limit without splitting a UTF-8 letter (accented names, a Hungarian ad text).
local function cut(text, max)
  max = max or 255
  if #text <= max then return text end
  local t = text:sub(1, max - 3):gsub("[\192-\255][\128-\191]*$", ""):gsub("|+$", "")
  return t .. "..."
end
M.Cut = cut
local function CanInvite()
  if not InGroup() then return true end
  return UnitIsGroupLeader("player") or (InRaid() and UnitIsGroupAssistant and UnitIsGroupAssistant("player")) or false
end
M.CanInvite = CanInvite

-- Names: whispers arrive as "Name-Realm"; units on our own realm come without the realm.
function M.Norm(name)
  if not name or name == "" then return nil end
  if Ambiguate then return Ambiguate(name, "none") end
  local realm = GetNormalizedRealmName and GetNormalizedRealmName()
  if realm then name = name:gsub("%-" .. realm:gsub("%p", "%%%0") .. "$", "") end
  return name
end

-- A name the leader typed ("bob", "BOB-Stormrage") written the way the game writes it ("Bob").
function M.TypedName(name)
  if type(name) ~= "string" then return nil end
  name = name:match("^%s*(.-)%s*$")
  if name == "" then return nil end
  local base, realm = name:match("^([^%-]+)(%-.*)$")
  base = base or name
  local first, rest = base:match("^([%z\1-\127\194-\244][\128-\191]*)(.*)$")
  if not first then return M.Norm(name) end
  return M.Norm(first:upper() .. rest:lower() .. (realm or ""))
end

-- Parsing a whisper -------------------------------------------------------------------------
local ROLE_WORDS = {
  tank = { "tank", "tanking", "tanky", "prot", "protection", "bear", "mt", "ot", "maintank", "offtank" },
  heal = { "heal", "heals", "healer", "healz", "healing", "resto", "restoration", "holy", "disc", "discipline",
           "hpal", "hpala", "hpriest", "rdruid", "rsham", "rshaman", "hdruid" },
  dps  = { "dps", "dd", "damage", "melee", "ranged", "caster", "fury", "arms", "ret", "retri", "retribution",
           "shadow", "spriest", "boomkin", "moonkin", "balance", "ele", "elemental", "enh", "enhance",
           "enhancement", "cat", "rogue", "mage", "warlock", "lock", "hunter", "hunt" },
}
local CLASS_WORDS = {
  warrior = "WARRIOR", warr = "WARRIOR", war = "WARRIOR", paladin = "PALADIN", pala = "PALADIN", pally = "PALADIN",
  hunter = "HUNTER", hunt = "HUNTER", rogue = "ROGUE", priest = "PRIEST", shaman = "SHAMAN", sham = "SHAMAN",
  shammy = "SHAMAN", mage = "MAGE", warlock = "WARLOCK", lock = "WARLOCK", druid = "DRUID", dudu = "DRUID",
}
local WORD_ROLE = {}
for role, words in pairs(ROLE_WORDS) do for _, w in ipairs(words) do WORD_ROLE[w] = role end end
-- Words that may sit next to a bare role in a short join whisper ("heal pls", "me resto druid").
local FILLER = { pls = true, plz = true, please = true, lf = true, me = true, i = true, im = true, m = true, am = true,
  can = true, a = true, an = true, as = true, ["or"] = true, ["and"] = true, here = true, spot = true, still = true,
  need = true, u = true, you = true, ty = true, thx = true, hi = true, hey = true, hello = true, lvl = true }
local PURE_DPS = { HUNTER = true, ROGUE = true, MAGE = true, WARLOCK = true }

-- Returns isRequest, role (or nil), classToken (or nil).
function M.ParseRequest(msg, keywords, roleOnly)
  if type(msg) ~= "string" then return false end
  local text = " " .. msg:lower():gsub("[%c]", " ") .. " "
  local words, roles, class = {}, {}, nil
  for w in text:gmatch("[%a]+") do words[#words + 1] = w end
  for _, w in ipairs(words) do
    local r = WORD_ROLE[w]
    if r then roles[r] = (roles[r] or 0) + 1 end
    if CLASS_WORDS[w] and not class then class = CLASS_WORDS[w] end
  end
  local role
  -- "heal or dps" style answers: prefer the role mentioned first in the message
  local firstPos
  for r in pairs(roles) do
    for _, w in ipairs(ROLE_WORDS[r]) do
      local p = text:find("[^%a]" .. w .. "[^%a]")
      if p and (not firstPos or p < firstPos) then firstPos, role = p, r end
    end
  end
  if not role and class and PURE_DPS[class] then role = "dps" end

  local request = false
  for _, k in ipairs(keywords or {}) do
    k = k:lower()
    if k:match("^%a+$") then
      if text:find("[^%a]" .. k .. "[^%a]") then request = true end
    elseif msg:find(k, 1, true) then
      if not (k == "+" and msg:find("%d%+")) then request = true end -- "60+" is not a request
    end
  end
  if not request and roleOnly and role and #words <= 4 and #msg <= 40 then
    -- only when every word is a role, a class or filler: "holy cow lol" and "my cat died" are chat
    local all = true
    for _, w in ipairs(words) do
      if not (WORD_ROLE[w] or CLASS_WORDS[w] or FILLER[w] or w:match("^%d+$")) then all = false; break end
    end
    if all then request = true end
  end
  if text:find(" no ") or text:find(" not ") or text:find(" nvm ") then
    if not text:find("[^%a]inv") then request = false end
  end
  return request, role, class
end

-- Session -----------------------------------------------------------------------------------
function M.Raid(key)
  key = key or (session and session.raid) or (db and db.raid) or "hyjal"
  local r = M.RAIDS[key] or M.RAIDS.hyjal
  if key == "custom" and db then
    local c = db.custom
    r = { key = "custom", name = c.name or "Custom raid", short = c.name or "Raid", size = c.size, comp = { tank = c.tank, heal = c.heal, dps = c.dps } }
  end
  return r
end

local function attach(s)
  session = s
  if s then
    s.asked = s.asked or {}; s.amuletAsked = s.amuletAsked or {}
    asked, amuletAsked = s.asked, s.amuletAsked
  else
    asked, amuletAsked = {}, {}
  end
  if db then db.session = s end
end

function M.NewSession(raidKey)
  attach({ raid = raidKey, recruiting = true, started = now(), wall = time(), members = {}, order = {}, posted = nil })
  db.raid = raidKey
  M.ScanRoster()
  M.Changed()
  return session
end
function M.Session() return session end
function M.SetSession(s) attach(s) end

-- After /reload or a disconnect the saved session comes back. GetTime() keeps counting across a reload;
-- if the computer restarted, it starts again near zero, so the stored stamps are moved along with it.
local STATUSES = { new = true, asked = true, invited = true, offered = true, waitlist = true, joined = true, left = true,
  expired = true, declined = true, busy = true, removed = true, blocked = true }
local STAMPS = { "ts", "invitedAt", "offeredAt", "joinedAt", "leftAt" }
local function finite(v) return type(v) == "number" and v == v and v > -math.huge and v < math.huge end

-- A saved session comes back as a fresh, checked table: broken members are dropped, the order matches the members.
function M.CleanSession(s)
  if type(s) ~= "table" or type(s.members) ~= "table" or type(s.order) ~= "table" then return nil end
  local out = { raid = M.RAIDS[s.raid] and s.raid or "hyjal", recruiting = s.recruiting == true, members = {}, order = {},
    asked = {}, amuletAsked = {} }
  for _, k in ipairs({ "started", "wall", "posted", "lastGT", "lastWall", "amuAskedAt" }) do
    if finite(s[k]) then out[k] = s[k] end
  end
  out.started = out.started or now()
  local n = 0
  for name, m in pairs(s.members) do
    if n >= 400 then break end
    if type(name) == "string" and name ~= "" and #name <= 64 and type(m) == "table" and STATUSES[m.status] then
      local c = { name = name, status = m.status }
      for _, k in ipairs(STAMPS) do if finite(m[k]) then c[k] = m[k] end end
      c.ts = c.ts or out.started
      if M.ROLE_LABEL[m.role] then c.role = m.role end
      if type(m.class) == "string" and #m.class <= 20 then c.class = m.class end
      if finite(m.level) then c.level = m.level end
      if finite(m.group) then c.group = m.group end
      if finite(m.index) then c.index = m.index end
      if type(m.unit) == "string" and #m.unit <= 12 then c.unit = m.unit end
      for _, k in ipairs({ "online", "isMe", "manual" }) do if type(m[k]) == "boolean" then c[k] = m[k] end end
      if type(m.amulet) == "boolean" then c.amulet = m.amulet end
      if m.amuletSource == "whisper" or m.amuletSource == "addon" then c.amuletSource = m.amuletSource end
      if m.addon == true or (type(m.addon) == "string" and #m.addon <= 16) then c.addon = m.addon end
      out.members[name] = c; n = n + 1
    end
  end
  local inOrder = {}
  for _, name in ipairs(s.order) do
    if type(name) == "string" and out.members[name] and not inOrder[name] then inOrder[name] = true; out.order[#out.order + 1] = name end
  end
  local rest = {}
  for name in pairs(out.members) do if not inOrder[name] then rest[#rest + 1] = name end end
  table.sort(rest)
  for _, name in ipairs(rest) do out.order[#out.order + 1] = name end
  for _, k in ipairs({ "asked", "amuletAsked" }) do
    if type(s[k]) == "table" then
      for name, v in pairs(s[k]) do
        if out.members[name] and ((k == "asked" and finite(v)) or (k == "amuletAsked" and v == true)) then out[k][name] = v end
      end
    end
  end
  return out
end

function M.Restore()
  local s = db and M.CleanSession(db.session)
  if not s then
    if db then db.session = nil end
    return nil
  end
  if time() - (s.lastWall or s.wall or 0) > M.STALE_AFTER then
    attach(s)
    local n = M.Finish()
    if n and n > 0 and not paused() and not db.quiet then say(("the %s raid from earlier was saved (%d players remembered)."):format(M.Raid(s.raid).name, n)) end
    return nil
  end
  local shift = 0
  if s.lastGT and now() < s.lastGT then shift = now() - s.lastGT end
  if shift ~= 0 then
    for _, k in ipairs({ "started", "posted", "amuAskedAt" }) do if s[k] then s[k] = s[k] + shift end end
    for _, m in pairs(s.members) do
      for _, k in ipairs(STAMPS) do if m[k] then m[k] = m[k] + shift end end
    end
    for k, v in pairs(s.asked or {}) do s.asked[k] = v + shift end
  end
  attach(s)
  return s
end

function M.Stop()
  if not session then return end
  session.recruiting = false
  M.Changed()
end

local function member(name)
  local m = session.members[name]
  if not m then
    m = { name = name, status = "new", ts = now() }
    session.members[name] = m
    session.order[#session.order + 1] = name
  end
  return m
end
M.Member = function(name) return session and session.members[name] end

-- Who holds a spot: in the group, or invited and not yet expired.
local HOLDS = { joined = true, invited = true }
function M.Counts()
  local c = { tank = 0, heal = 0, dps = 0, unknown = 0, total = 0, waiting = { tank = 0, heal = 0, dps = 0 } }
  if not session then return c end
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if HOLDS[m.status] then
      c.total = c.total + 1
      if m.role then c[m.role] = c[m.role] + 1 else c.unknown = c.unknown + 1 end
    elseif m.status == "waitlist" or m.status == "offered" then
      if m.role then c.waiting[m.role] = c.waiting[m.role] + 1 end
    end
  end
  return c
end

function M.Needs()
  local r, c = M.Raid(), M.Counts()
  local need = {}
  for _, role in ipairs(M.ROLES) do need[role] = math.max(0, r.comp[role] - c[role]) end
  need.total = math.max(0, r.size - c.total)
  return need, c, r
end

function M.Waitlist(role)
  local list = {}
  if not session then return list end
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if (m.status == "waitlist" or m.status == "offered") and (not role or m.role == role) then list[#list + 1] = m end
  end
  table.sort(list, function(a, b) return a.ts < b.ts end)
  return list
end

-- force: an answer the player is waiting for (still never twice in the same second burst).
local function whisper(name, text, force)
  if not db.autoReply or paused() then return false end
  local t = lastReply[name]
  if t and now() - t < (force and 1 or M.REPLY_GAP) then return false end
  lastReply[name] = now()
  return Send(cut("[Muster] " .. text), "WHISPER", name)
end

local function hasWord(text, ...)
  text = " " .. text:lower():gsub("[^%a%+]", " ") .. " "
  for i = 1, select("#", ...) do
    if text:find(" " .. select(i, ...) .. " ", 1, true) then return true end
  end
  return false
end
M.hasWord = hasWord
M.Whisper = whisper

local function countsText(role)
  local need, c, r = M.Needs()
  return ("%d/%d %s, %d/%d total"):format(c[role], r.comp[role], M.ROLE_LABEL[role], c.total, r.size)
end

-- A spot is free for this role if the role and the raid still have room.
local function hasRoom(role)
  local need = M.Needs()
  return need.total > 0 and need[role] > 0
end

function M.InviteMember(m, why)
  m.status = "invited"; m.invitedAt = now()
  local r = M.Raid()
  local extra = r.amulet and " Bring the Drakefire Amulet (bags, not equipped)." or ""
  if db.autoInvite and CanInvite() then
    m.manual = nil
    Invite(m.name)
    whisper(m.name, ("%s for %s as %s (%s).%s"):format(why or "Inviting you", r.name, M.ROLE_LABEL[m.role], countsText(m.role), extra), true)
  else
    m.manual = true -- the leader clicks Invite in the window
    whisper(m.name, ("Spot held for you in %s as %s (%s); invite coming in a moment.%s"):format(r.name, M.ROLE_LABEL[m.role], countsText(m.role), extra), true)
  end
end

-- The leader's own click: invite whatever the auto-invite setting says.
function M.InviteNow(m)
  if not CanInvite() then say("you need to be leader or assistant to invite."); return end
  local wasHeld = m.status == "invited"
  m.status = "invited"; m.invitedAt = now(); m.manual = nil
  Invite(m.name)
  if not wasHeld and m.role then
    whisper(m.name, ("Inviting you to %s as %s."):format(M.Raid().name, M.ROLE_LABEL[m.role]), true)
  end
  M.Changed()
end

-- Main entry: a whisper arrived.
function M.OnWhisper(msg, sender)
  if not session or paused() or type(msg) ~= "string" then return end
  if msg:find("^%[Muster%]") then return end -- another Muster user's automatic reply
  local name = M.Norm(sender)
  if not name or name == M.Norm(UnitName("player")) then return end
  if db.blocked[name] then return end
  local m = session.members[name]
  local lower = msg:lower()
  if amuletAsked[name] and m and m.amulet == nil then
    if hasWord(lower, "no", "nope", "dont", "don", "not") then
      m.amulet = false; m.amuletSource = "whisper"; M.Changed(); return
    elseif hasWord(lower, "yes", "y", "yep", "yeah", "have", "got", "ye", "ya") then
      m.amulet = true; m.amuletSource = "whisper"; M.Changed(); return
    end
  end

  if not session.recruiting or (m and m.status == "joined") then return end
  if m and (m.status == "removed" or m.status == "blocked") then return end -- the leader took them off this run

  if m and m.status == "offered" then
    if lower:find("inv") or hasWord(lower, "yes", "y", "yep", "yea", "yeah", "sure", "ok", "okay", "+") then
      if hasRoom(m.role) then
        M.InviteMember(m, "Spot is yours! Inviting you")
      else
        m.status = "waitlist"; m.offeredAt = nil -- keeps its old ts, so the place in line stays
        whisper(name, "Sorry, that spot was just taken. You keep your place on the waitlist.", true)
      end
      M.Changed()
      return
    elseif hasWord(lower, "no", "nope", "pass", "nah") then
      m.status = "left"
      whisper(name, "No problem, removed you from the waitlist.", true)
      M.OfferFreeSpots()
      M.Changed()
      return
    end
  end
  local isRequest, role, class = M.ParseRequest(msg, db.keywords, db.roleOnly)
  if not isRequest and asked[name] and role then isRequest = true end
  if not isRequest then return end

  m = member(name)
  if m.status == "invited" then
    if role and role ~= m.role then m.role = role end
    whisper(name, "Invite already sent; accept it from the popup (or whisper 'inv' again if it timed out).")
    return
  end
  if class then m.class = m.class or class end
  role = role or m.role
  if not role then
    m.status = "asked"; asked[name] = now()
    whisper(name, "What role? Reply with tank, heal or dps.", true)
    M.Changed()
    return
  end
  asked[name] = nil
  m.role = role
  m.ts = m.status == "waitlist" and m.ts or now()
  if hasRoom(role) then
    M.InviteMember(m)
  else
    m.status = "waitlist"
    local pos = 0
    for i, w in ipairs(M.Waitlist(role)) do if w.name == name then pos = i end end
    local need = M.Needs()
    local why = need.total == 0 and "The raid is full" or (M.ROLE_LABEL[role]:gsub("^%l", string.upper) .. " spots are full")
    whisper(name, ("%s (%s). You're #%d on the %s waitlist; I'll whisper you if a spot opens."):format(why, countsText(role), pos, M.ROLE_LABEL[role]), true)
  end
  M.Changed()
end

-- Free spots go to the longest-waiting player of that role.
function M.OfferFreeSpots()
  if not session or not session.recruiting or paused() then return end
  for _, role in ipairs(M.ROLES) do
    local guard = 0
    while hasRoom(role) and guard < 40 do
      guard = guard + 1
      local nextUp
      for _, w in ipairs(M.Waitlist(role)) do if w.status == "waitlist" then nextUp = w; break end end
      if not nextUp then break end
      -- an open offer already has this spot in mind: wait for the answer before offering it again
      local open = 0
      for _, w in ipairs(M.Waitlist(role)) do if w.status == "offered" then open = open + 1 end end
      local need = M.Needs()
      if not db.autoInvite and (open >= need[role] or open >= need.total) then break end
      if db.autoInvite then
        M.InviteMember(nextUp, "A spot opened up. Inviting you")
      else
        nextUp.status = "offered"; nextUp.offeredAt = now()
        whisper(nextUp.name, ("A %s spot opened for %s. Reply 'inv' within 2 minutes to take it."):format(M.ROLE_LABEL[role], M.Raid().name), true)
        break -- one offer per role at a time; offered players do not hold a spot
      end
    end
  end
end

-- Roster -------------------------------------------------------------------------------------
local function units()
  local list = {}
  if InRaid() then
    for i = 1, GetNumGroupMembers() do list[#list + 1] = { unit = "raid" .. i, index = i } end
  else
    list[1] = { unit = "player" }
    for i = 1, (GetNumSubgroupMembers and GetNumSubgroupMembers() or 0) do list[#list + 1] = { unit = "party" .. i } end
  end
  return list
end

local function guessRole(unit, class)
  local assigned = UnitGroupRolesAssigned and UnitGroupRolesAssigned(unit)
  if assigned == "TANK" then return "tank" elseif assigned == "HEALER" then return "heal" elseif assigned == "DAMAGER" then return "dps" end
  if class and PURE_DPS[class] then return "dps" end
  return nil
end

function M.ScanRoster()
  if not session then return end
  local present, unreadable = {}, false
  for _, u in ipairs(units()) do
    local raw = GetUnitName and GetUnitName(u.unit, true) or UnitName(u.unit)
    if raw ~= nil and issecretvalue and issecretvalue(raw) then raw = nil; unreadable = true end
    -- a roster slot whose name is still loading ("Unknown") is somebody: not a new player, and nobody left
    if raw == nil or raw == "" or raw == (UNKNOWNOBJECT or "Unknown") or raw == "Unknown" then raw = nil; unreadable = true end
    local name = M.Norm(raw)
    if name then
      present[name] = u
      local m = member(name)
      local _, class = UnitClass(u.unit)
      m.class = plain(class) or m.class
      m.level = plain(UnitLevel(u.unit)) or m.level
      m.role = m.role or guessRole(u.unit, m.class)
      m.unit = u.unit; m.index = u.index
      if u.index and GetRaidRosterInfo then
        local _, _, subgroup, _, _, _, _, online = GetRaidRosterInfo(u.index)
        m.group = plain(subgroup); m.online = plain(online)
      else
        m.group = 1; m.online = true
      end
      if m.status ~= "joined" then m.status = "joined"; m.joinedAt = now() end
      m.isMe = UnitIsUnit and UnitIsUnit(u.unit, "player") or (name == M.Norm(UnitName("player")))
    end
  end
  local freed = false
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if not present[name] and not unreadable then -- a hidden name is not someone who left
      m.unit, m.index, m.group = nil, nil, nil
      if m.status == "joined" then m.status = "left"; m.leftAt = now(); freed = true end
    end
  end
  -- A party can only hold five: become a raid as soon as someone else is in.
  if InGroup() and not InRaid() and M.Raid().size > 5 and GetNumGroupMembers() >= 2 and UnitIsGroupLeader("player") then
    ToRaid()
  end
  if freed then M.OfferFreeSpots() end
end

function M.Expire()
  if not session then return end
  local changed = false
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if m.status == "invited" and m.invitedAt and now() - m.invitedAt > M.INVITE_TIMEOUT then
      m.status = "expired"; changed = true
    elseif m.status == "offered" and m.offeredAt and now() - m.offeredAt > M.OFFER_TIMEOUT then
      m.status = "waitlist"; m.ts = now(); changed = true -- back of the line
    elseif m.status == "asked" and asked[name] and now() - asked[name] > 300 then
      m.status = "expired"; asked[name] = nil; changed = true
    end
  end
  if changed then M.OfferFreeSpots(); M.Changed() end
end

-- System messages: declined invites and players already in a group free their spot.
local function pattern(fmt)
  if not fmt then return nil end
  local p = fmt:gsub("([%(%)%.%[%]%*%+%-%?%^%$])", "%%%1"):gsub("%%%%s", "(.+)"):gsub("%%s", "(.+)")
  return "^" .. p .. "$"
end
function M.OnSystem(msg)
  if not session then return end
  for _, key in ipairs({ "ERR_DECLINE_GROUP_S", "ERR_ALREADY_IN_GROUP_S", "ERR_BAD_PLAYER_NAME_S" }) do
    local p = pattern(_G[key])
    local who = p and msg:match(p)
    if who then
      local m = session.members[M.Norm(who)]
      if m and m.status == "invited" then
        m.status = key == "ERR_ALREADY_IN_GROUP_S" and "busy" or "declined"
        if key == "ERR_ALREADY_IN_GROUP_S" then
          whisper(m.name, "You're already in a group. Leave it and whisper 'inv' again.", true)
        end
        M.OfferFreeSpots(); M.Changed()
      end
      return
    end
  end
end

-- The LFM line --------------------------------------------------------------------------------
function M.AdText()
  local need, c, r = M.Needs()
  if need.total == 0 then return ("%s is full (%d/%d). Whisper me to join the waitlist."):format(r.name, c.total, r.size) end
  local parts = {}
  for _, role in ipairs(M.ROLES) do
    if need[role] > 0 then parts[#parts + 1] = ("%d %s"):format(need[role], M.ROLE_LABEL[role]) end
  end
  local text = ("LFM %s %d/%d, need %s."):format(r.name, c.total, r.size, table.concat(parts, ", "))
  if r.amulet then text = text .. " Drakefire Amulet required." end
  if db.adExtra and db.adExtra ~= "" then text = text .. " " .. db.adExtra end
  local kw = db.keywords[1] or "inv"
  text = text .. (" Whisper '%s' + your role."):format(kw)
  return cut(text)
end

-- Must be called from a click: public channels need a hardware event.
function M.PostAd()
  local chan = db.channel or "LookingForGroup"
  local id = tonumber(chan)
  if not id then id = GetChannelName(chan) end
  if not id or id == 0 then
    say(("you're not in a channel called '%s'. Join it, or set another with /muster channel <name or number>."):format(chan))
    return false
  end
  if Lockdown() then say("chat is locked right now (boss fight); press Post LFM again after it."); return false end
  if not Send(M.AdText(), "CHANNEL", nil, id) then say("the LFM line could not be posted."); return false end
  if session then session.posted = now() end
  M.Changed()
  return true
end

function M.AnnounceComp()
  local need, c, r = M.Needs()
  local text = ("[Muster] %s: %d tank, %d heal, %d dps (%d/%d)."):format(r.name, c.tank, c.heal, c.dps, c.total, r.size)
  local missing = {}
  for _, role in ipairs(M.ROLES) do if need[role] > 0 then missing[#missing + 1] = need[role] .. " " .. M.ROLE_LABEL[role] end end
  if #missing > 0 then text = text .. " Still looking for " .. table.concat(missing, ", ") .. "." end
  if r.amulet then
    local without = M.AmuletMissing()
    if #without > 0 then
      local shown = {}
      for i = 1, math.min(8, #without) do shown[i] = without[i] end
      text = text .. " No amulet confirmed: " .. table.concat(shown, ", ") .. (#without > 8 and (" +" .. (#without - 8)) or "") .. "."
    end
  end
  text = cut(text)
  -- only to the group: outside a group the line stays in your own chat (it can name players)
  if not InGroup() then say(text); return text end
  if Lockdown() then say("chat is locked right now (boss fight); press Announce comp again after it."); return text end
  if not Send(text, GroupChannel()) then say("the comp line could not be sent.") end
  return text
end

-- Onyxia amulet check ---------------------------------------------------------------------------
local function bagsHaveAmulet()
  if ItemCount(M.AMULET_ID) > 0 then return true end
  local numSlots = api(C_Container, "GetContainerNumSlots")
  local link = api(C_Container, "GetContainerItemLink")
  if not numSlots or not link then return false end
  for bag = 0, 4 do
    for slot = 1, (numSlots(bag) or 0) do
      local l = link(bag, slot)
      if l and l:find(M.AMULET_NAME, 1, true) then return true end
    end
  end
  return false
end
M.HasAmulet = bagsHaveAmulet

function M.CheckAmulets()
  if not session then return end
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if m.status == "joined" and m.amuletSource ~= "whisper" then m.amulet = nil end
  end
  local me = session.members[M.Norm(UnitName("player"))]
  if me then me.amulet = bagsHaveAmulet(); me.addon = M.VERSION end
  local ch = GroupChannel()
  -- answers are only taken for a short while after we asked
  if ch and SendAddon("AMU?", ch) then session.amuAskedAt = now() end
  M.Changed()
end

-- Joined players with no answer yet get one short whisper, once.
function M.WhisperAmuletUnknowns()
  if not session then return 0 end
  local n = 0
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if m.status == "joined" and m.amulet == nil and not m.isMe and not amuletAsked[name] then
      amuletAsked[name] = true; n = n + 1
      whisper(name, "Quick check for Onyxia: is the Drakefire Amulet in your bags? Reply yes or no.", true)
    end
  end
  return n
end

function M.AmuletMissing()
  local list = {}
  if not session then return list end
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if m.status == "joined" and m.amulet ~= true then list[#list + 1] = name end
  end
  return list
end

-- Is this (normalized) name in my party or raid right now?
function M.InMyGroup(name)
  if not name or not InGroup() then return false end
  for _, u in ipairs(units()) do
    local raw = GetUnitName and GetUnitName(u.unit, true) or UnitName(u.unit)
    if raw ~= nil and not (issecretvalue and issecretvalue(raw)) and M.Norm(raw) == name then return true end
  end
  return false
end

local GROUP_CHANNELS = { RAID = true, PARTY = true, INSTANCE_CHAT = true }
local answered = {}      -- [name] = GetTime() we last answered an AMU? from them
M.ANSWER_GAP = 10        -- one answer per asker per this many seconds
M.ANSWER_WINDOW = 120    -- AMU: answers are taken this long after our own AMU?

-- Addon messages are untrusted: only group members, only on group channels (answers come back by whisper,
-- but only from players in the group, and only after we asked).
function M.OnAddonMessage(prefix, msg, channel, sender)
  if prefix ~= M.PREFIX or type(msg) ~= "string" or type(sender) ~= "string" or #msg > 40 then return end
  local name = M.Norm(sender)
  if not name or name == M.Norm(UnitName("player")) then return end
  if msg == "AMU?" then
    if paused() or not GROUP_CHANNELS[channel] or not M.InMyGroup(name) then return end
    local t = answered[name]
    if t and now() - t < M.ANSWER_GAP then return end
    answered[name] = now()
    SendAddon(("AMU:%d:%s"):format(bagsHaveAmulet() and 1 or 0, M.VERSION), "WHISPER", sender)
    return
  end
  if not session or not (channel == "WHISPER" or GROUP_CHANNELS[channel]) then return end
  if not session.amuAskedAt or now() - session.amuAskedAt > M.ANSWER_WINDOW or now() < session.amuAskedAt then return end
  local has, ver = msg:match("^AMU:([01]):?([%w%.%-]*)$")
  if not has then return end
  local m = session.members[name]
  if m and m.status == "joined" and M.InMyGroup(name) then
    m.amulet = has == "1"; m.amuletSource = "addon"; m.addon = ver ~= "" and ver:sub(1, 16) or true
    M.Changed()
  end
end

-- Group layout -------------------------------------------------------------------------------
-- Tanks one per group from group 1, healers spread round robin, dps fill the gaps.
function M.PlanGroups(list, numGroups)
  local target, load = {}, {}
  for g = 1, numGroups do load[g] = 0 end
  local function place(m, g) if not g then return end target[m.name] = g; load[g] = load[g] + 1 end
  local byRole = { tank = {}, heal = {}, dps = {}, other = {} }
  for _, m in ipairs(list) do local t = byRole[m.role or "other"] or byRole.other; t[#t + 1] = m end
  for _, t in pairs(byRole) do table.sort(t, function(a, b) return a.name < b.name end) end
  local function leastLoaded(from)
    local best
    for g = from or 1, numGroups do if load[g] < 5 and (not best or load[g] < load[best]) then best = g end end
    if not best then for g = 1, numGroups do if load[g] < 5 then best = g; break end end end
    return best
  end
  local g = 1
  for _, m in ipairs(byRole.tank) do
    while g <= numGroups and load[g] >= 5 do g = g + 1 end
    place(m, g <= numGroups and g or leastLoaded()); g = g + 1
    if g > numGroups then g = 1 end
  end
  for _, m in ipairs(byRole.heal) do place(m, leastLoaded()) end
  -- dps fill group by group so the bench stays together at the end
  for _, m in ipairs(byRole.dps) do
    local best
    for gg = 1, numGroups do if load[gg] < 5 then best = gg; break end end
    place(m, best)
  end
  for _, m in ipairs(byRole.other) do
    local best
    for gg = 1, numGroups do if load[gg] < 5 then best = gg; break end end
    place(m, best)
  end
  return target
end

-- One move toward the plan per roster update (the server applies them one at a time).
function M.NextMove(members, target)
  local inGroup = {}
  for _, m in ipairs(members) do inGroup[m.group] = (inGroup[m.group] or 0) + 1 end
  for _, m in ipairs(members) do
    local want = target[m.name]
    if want and m.group ~= want then
      if (inGroup[want] or 0) < 5 then return "move", m, want end
      for _, o in ipairs(members) do
        if o.group == want and target[o.name] ~= want then return "swap", m, o end
      end
    end
  end
end

local arranging = 0
function M.Arrange(start)
  if not session or not InRaid() then return false end
  if InCombatLockdown() then
    if start or arranging > 0 then say("can't move groups in combat. Click Arrange again after the fight.") end
    arranging = 0
    return false
  end
  if not CanInvite() then say("you need to be leader or assistant to move groups."); arranging = 0; return false end
  if start then arranging = 40 end
  if arranging <= 0 then return false end
  arranging = arranging - 1
  local list = {}
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if m.status == "joined" and m.index and m.group then list[#list + 1] = m end
  end
  -- enough groups for everyone even if the raid is bigger than the size set for this run (8 groups at most)
  local numGroups = math.min(8, math.max(1, math.ceil(M.Raid().size / 5), math.ceil(#list / 5)))
  local kind, a, b = M.NextMove(list, M.PlanGroups(list, numGroups))
  if kind == "move" then SetRaidSubgroup(a.index, b)
  elseif kind == "swap" then SwapRaidSubgroup(a.index, b.index)
  else arranging = 0; say("groups arranged."); return false end
  if arranging == 0 then say("stopped after 40 moves; click Arrange again to carry on.") end
  return true
end

-- Book-keeping when the raid is over ----------------------------------------------------------
function M.Finish()
  if not session then return end
  local names = {}
  for _, name in ipairs(session.order) do
    local m = session.members[name]
    if (m.status == "joined" or m.status == "left") and not m.isMe and m.joinedAt then
      names[#names + 1] = name
      local s = db.seen[name] or { n = 0 }
      s.n = s.n + 1; s.last = time(); s.role = m.role; s.class = m.class
      db.seen[name] = s
    end
  end
  table.insert(db.history, 1, { raid = session.raid, at = time(), names = names })
  while #db.history > 30 do table.remove(db.history) end
  M.PruneSeen(db.seen)
  attach(nil)
  M.Changed()
  return #names
end

function M.Block(name, note)
  name = M.TypedName(name)
  if not name then return end
  db.blocked[name] = note or ""
  if session and session.members[name] and session.members[name].status ~= "joined" then session.members[name].status = "blocked" end
  M.Changed()
end
function M.Unblock(name)
  name = M.TypedName(name)
  if not name then return end
  db.blocked[name] = nil
  for k in pairs(db.blocked) do if k:lower() == name:lower() then db.blocked[k] = nil end end -- older lower-case entries
  M.Changed()
end

function M.SetRole(name, role)
  local m = session and session.members[name]
  if not m then return end
  m.role = role
  M.Changed()
end

function M.CycleRole(name)
  local m = session and session.members[name]
  if not m then return end
  local nextRole = { tank = "heal", heal = "dps", dps = "tank" }
  M.SetRole(name, m.role and nextRole[m.role] or "tank")
end

function M.Remove(name)
  local m = session and session.members[name]
  if not m then return end
  if m.status == "joined" then
    local f = api(C_PartyInfo, "UninviteUnit")
    if f and CanInvite() then f(name) end
  end
  m.status = "removed"
  M.OfferFreeSpots()
  M.Changed()
end

-- Manually add someone (target or name) to the list with a role.
function M.Add(name, role)
  if not session then return end
  name = M.TypedName(name)
  if not name then return end
  local m = member(name)
  m.role = role or m.role
  if m.status == "removed" or m.status == "blocked" then m.status = "new" end
  if m.status == "joined" then M.Changed(); return end
  if m.role and hasRoom(m.role) then M.InviteMember(m) else m.status = "waitlist"; m.ts = now() end
  M.Changed()
end

-- Saved settings --------------------------------------------------------------------------------
M.MAX_SEEN = 1000
M.MAX_BLOCKED = 500
M.MAX_KEYWORDS = 20

-- Keep the most recent players only.
function M.PruneSeen(seen)
  local list = {}
  for name, v in pairs(seen) do list[#list + 1] = { name = name, last = v.last or 0 } end
  if #list <= M.MAX_SEEN then return seen end
  table.sort(list, function(a, b) if a.last ~= b.last then return a.last > b.last end return a.name < b.name end)
  for i = M.MAX_SEEN + 1, #list do seen[list[i].name] = nil end
  return seen
end

local function str(v, max) if type(v) == "string" and #v <= max then return v end end

function M.Sanitize(d)
  if type(d) ~= "table" then d = {} end
  local out = {}
  out.raid = M.RAIDS[d.raid] and d.raid or DEFAULTS.raid
  for _, k in ipairs({ "autoInvite", "autoReply", "roleOnly" }) do
    if type(d[k]) == "boolean" then out[k] = d[k] else out[k] = DEFAULTS[k] end
  end
  out.quiet = d.quiet == true or nil
  out.channel = (str(d.channel, 50) and d.channel ~= "") and d.channel or DEFAULTS.channel
  out.adExtra = str(d.adExtra, 200) or ""
  if type(d.keywords) == "table" then
    out.keywords = {}
    for _, k in ipairs(d.keywords) do
      if #out.keywords >= M.MAX_KEYWORDS then break end
      if type(k) == "string" and k ~= "" and #k <= 24 and not k:find("%s") then out.keywords[#out.keywords + 1] = k:lower() end
    end
  else
    out.keywords = copy(DEFAULTS.keywords)
  end
  local c = type(d.custom) == "table" and d.custom or {}
  local function cnt(v) return (finite(v) and v >= 0 and v <= 40) and math.floor(v) or nil end
  local t, h, p = cnt(c.tank), cnt(c.heal), cnt(c.dps)
  if t and h and p and t + h + p >= 1 and t + h + p <= 40 then
    out.custom = { tank = t, heal = h, dps = p, size = t + h + p, name = (str(c.name, 40) and c.name ~= "") and c.name or DEFAULTS.custom.name }
  else
    out.custom = copy(DEFAULTS.custom)
  end
  out.blocked = {}
  local nb = 0
  if type(d.blocked) == "table" then
    for name, note in pairs(d.blocked) do
      if nb >= M.MAX_BLOCKED then break end
      if type(name) == "string" and name ~= "" and #name <= 64 then
        out.blocked[name] = (type(note) == "string" and note:sub(1, 100)) or ""; nb = nb + 1
      end
    end
  end
  out.seen = {}
  if type(d.seen) == "table" then
    for name, v in pairs(d.seen) do
      if type(name) == "string" and name ~= "" and #name <= 64 and type(v) == "table" and finite(v.n) and v.n >= 1 then
        out.seen[name] = { n = math.floor(v.n), last = finite(v.last) and v.last or nil,
          role = M.ROLE_LABEL[v.role] and v.role or nil, class = str(v.class, 20) }
      end
    end
    M.PruneSeen(out.seen)
  end
  out.history = {}
  if type(d.history) == "table" then
    for _, e in ipairs(d.history) do
      if #out.history >= 30 then break end
      if type(e) == "table" and type(e.raid) == "string" and finite(e.at) then
        local names = {}
        if type(e.names) == "table" then
          for _, nm in ipairs(e.names) do if #names < 40 and type(nm) == "string" and #nm <= 64 then names[#names + 1] = nm end end
        end
        out.history[#out.history + 1] = { raid = e.raid, at = e.at, names = names }
      end
    end
  end
  out.window = type(d.window) == "table" and d.window or {}
  out.session = d.session -- checked by M.Restore
  return out
end

-- Change notification -----------------------------------------------------------------------
function M.Changed()
  if session then session.lastGT = now(); session.lastWall = time() end
  if M.Refresh then M.Refresh() end
end

-- Events ----------------------------------------------------------------------------------
local f = CreateFrame("Frame")
M.eventFrame = f
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("CHAT_MSG_WHISPER")
f:RegisterEvent("CHAT_MSG_SYSTEM")
f:RegisterEvent("CHAT_MSG_ADDON")
f:RegisterEvent("GROUP_ROSTER_UPDATE")
f:RegisterEvent("PLAYER_ENTERING_WORLD")
f:SetScript("OnEvent", function(_, event, a1, a2, a3, a4)
  if hasSecret(a1, a2, a3, a4) then return end
  if event == "ADDON_LOADED" then
    if a1 ~= "Muster" then return end
    MusterDB = M.Sanitize(MusterDB)
    db = MusterDB
    M.db = db
    if type(MusterCharDB) ~= "table" then MusterCharDB = {} end
    if MusterCharDB.paused ~= true then MusterCharDB.paused = nil end
    local reg = api(C_ChatInfo, "RegisterAddonMessagePrefix")
    if reg then reg(M.PREFIX) end
    -- the blocked list used to keep names as typed ("bob"); whispers arrive as "Bob"
    local fixed = {}
    for k, v in pairs(db.blocked) do fixed[M.TypedName(k) or k] = v end
    db.blocked = fixed
    if M.Restore() and not paused() and not db.quiet then say(("your %s session is back. /muster done when the raid is over."):format(M.Raid().name)) end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(5, M.Expire) end
    if M.BuildUI then M.BuildUI() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    if session then M.ScanRoster(); M.Changed() end
  elseif event == "CHAT_MSG_WHISPER" then
    M.OnWhisper(a1, a2)
  elseif event == "CHAT_MSG_SYSTEM" then
    M.OnSystem(a1)
  elseif event == "CHAT_MSG_ADDON" then
    M.OnAddonMessage(a1, a2, a3, a4)
  elseif event == "GROUP_ROSTER_UPDATE" then
    if session then
      M.ScanRoster()
      if arranging > 0 then M.Arrange() end
      M.Changed()
    end
  end
end)

-- Slash command ----------------------------------------------------------------------------
local function help()
  say("/muster - open the window")
  say("/muster start barrow|hyjal|onyxia|custom - start recruiting   /muster stop - pause   /muster done - finish and remember the raid")
  say("/muster comp <tank> <heal> <dps> - set the custom raid (size = sum)")
  say("/muster add <name> <role> - add someone   /muster block <name> [note]   /muster unblock <name>")
  say("/muster ad <text> - extra text for the LFM line   /muster channel <name or number>")
  say("/muster keyword add|remove <word>   /muster auto on|off - auto-invite   /muster reply on|off")
  say("/muster off | on - pause or resume Muster on this character   /muster quiet - no 'session is back' line at login")
end

SLASH_MUSTER1 = "/muster"
SlashCmdList.MUSTER = function(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if cmd == "off" or cmd == "pause" then
    MusterCharDB.paused = true
    if M.Hide then M.Hide() end
    say("paused on this character: whispers are ignored and nothing is sent. /muster on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    MusterCharDB.paused = nil
    say("on again.")
    M.OfferFreeSpots()
  elseif paused() and (cmd == "" or cmd == "start") then
    say("paused \226\128\147 /muster on to resume")
  elseif cmd == "show" then
    if M.Show then M.Show() end
  elseif cmd == "quiet" then
    db.quiet = not db.quiet
    say("login line about a saved session " .. (db.quiet and "off" or "on") .. ".")
  elseif cmd == "" then
    if M.Toggle then M.Toggle() end
  elseif cmd == "start" then
    local key = (rest ~= "" and rest:lower()) or db.raid
    if key == "ony" or key == "onyx" then key = "onyxia" elseif key == "bd" or key == "barrow" or key == "barrowdeeps" then key = "barrow" end
    if not M.RAIDS[key] then say("unknown raid. Use barrow, hyjal, onyxia or custom."); return end
    if session then session.raid = key; session.recruiting = true; db.raid = key; M.Changed() else M.NewSession(key) end
    say(("recruiting for %s. Whispers with '%s' + a role get invited."):format(M.Raid().name, db.keywords[1] or "inv"))
    if M.Show then M.Show() end
  elseif cmd == "stop" then
    M.Stop(); say("recruiting paused. Whispers are ignored until /muster start.")
  elseif cmd == "done" or cmd == "finish" then
    if not session then say("no raid in progress."); return end
    local n = M.Finish(); say(("raid saved (%d players remembered)."):format(n or 0))
  elseif cmd == "comp" then
    local t, h, d = rest:match("^(%d+)%s+(%d+)%s+(%d+)")
    if not t then say("usage: /muster comp <tank> <heal> <dps>"); return end
    t, h, d = tonumber(t), tonumber(h), tonumber(d)
    if t + h + d < 1 or t + h + d > 40 then say("a raid has 1 to 40 players."); return end
    db.custom.tank, db.custom.heal, db.custom.dps = t, h, d
    db.custom.size = t + h + d
    say(("custom raid: %d tank, %d heal, %d dps (%d)."):format(db.custom.tank, db.custom.heal, db.custom.dps, db.custom.size))
    M.Changed()
  elseif cmd == "add" then
    local name, role = rest:match("^(%S+)%s*(%a*)")
    if not session then say("start a raid first: /muster start <raid>."); return end
    if name == "%t" or not name then
      if not (UnitExists and UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target")) then
        say("usage: /muster add <name> <tank|heal|dps> (or target a player)."); return
      end
      name = UnitName("target")
      if name == nil or (issecretvalue and issecretvalue(name)) then say("can't read the target's name; type it instead."); return end
    end
    local word = role and role:lower() or ""
    role = WORD_ROLE[word]
    if not role then say(("add %s with a role: /muster add %s tank|heal|dps."):format(name, name)); return end
    M.Add(name, role)
    say(("%s added as %s."):format(M.TypedName(name), M.ROLE_LABEL[role]))
  elseif cmd == "block" then
    local name, note = rest:match("^(%S+)%s*(.*)$")
    if not name then say("usage: /muster block <name> [note]"); return end
    M.Block(name, note); say(M.TypedName(name) .. " blocked: their whispers are ignored.")
  elseif cmd == "unblock" then
    if rest == "" then say("usage: /muster unblock <name>"); return end
    M.Unblock(rest); say(M.TypedName(rest) .. " unblocked.")
  elseif cmd == "ad" then
    db.adExtra = rest; say("LFM line: " .. M.AdText())
  elseif cmd == "channel" then
    if rest == "" then say("channel: " .. tostring(db.channel)) else db.channel = rest; say("LFM channel set to " .. rest .. ".") end
  elseif cmd == "keyword" then
    local op, word = rest:match("^(%a+)%s+(%S+)")
    if op == "add" and #db.keywords >= M.MAX_KEYWORDS then say(("at most %d keywords; remove one first."):format(M.MAX_KEYWORDS))
    elseif op == "add" and #word > 24 then say("keywords are at most 24 letters.")
    elseif op == "add" then table.insert(db.keywords, word:lower())
    elseif op == "remove" then for i = #db.keywords, 1, -1 do if db.keywords[i] == word:lower() then table.remove(db.keywords, i) end end end
    say("keywords: " .. table.concat(db.keywords, ", "))
  elseif cmd == "auto" then
    db.autoInvite = rest ~= "off"; say("auto-invite " .. (db.autoInvite and "on" or "off (offers by whisper, you invite)") .. ".")
  elseif cmd == "reply" then
    db.autoReply = rest ~= "off"; say("auto-replies " .. (db.autoReply and "on" or "off") .. ".")
  else
    help()
  end
end
