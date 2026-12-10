-- Deedbook: a record of what your addons do in your name.
-- WoW: Forever players get silenced and suspended for automated whispers, invites and trades, and forum threads ask
-- "which of my addons is inviting people?" with no way to find out. Deedbook watches the outgoing actions (chat,
-- whispers, group invites, trades, guild and friend actions, mail, item deletion...) with post-hooks, and writes down
-- which addon made each call, to whom, and whether you clicked or typed first or the addon did it on its own.
-- * The worst pattern gets a quiet note out of combat: an addon whispering, inviting or trading with a stranger by
--   itself a few seconds after that stranger spoke in public chat (the chat-scanning "bot" pattern).
-- * Addon messages are counted per addon and prefix (hidden whispers to strangers included), and the game's own
--   "an AddOn was blocked" blames are counted too.
-- * Deedbook sends nothing, blocks nothing and clicks nothing. It can turn an addon off for this character, but
--   only when you press the button twice (the change applies after a reload you also start yourself).
Deedbook = {}
local D = Deedbook
D.VERSION = "0.1.1"
D.SELF = "Deedbook"
D.MAX_LOG = 400
D.CLICK_WINDOW = 0.6      -- seconds: a call this soon after a mouse click counts as "after your click"
D.QUEUE_WINDOW = 10       -- seconds: a later call by an addon you just clicked counts as "queued after your click"
D.REPLY_WINDOW = 8        -- seconds: an automatic whisper/invite this soon after the target spoke counts as a reply
D.HEARD_MAX = 60          -- public chat lines remembered (name and time only)
D.CONFIRM_WAIT = 10       -- seconds the game's answer to an invite or whisper is waited for
D.TEXT_MAX = 80           -- bytes of message text kept in a record
D.ARM_WINDOW = 10         -- seconds a first click on "Turn off" stays armed
D.RESAMPLE = 50           -- addon messages per prefix between two stack reads
D.MAX_BLOCKED = 100

-- The 12.x client hides some values from addons ("secret" values). Anything secret is treated as unknown.
local function isSecret(v) return issecretvalue ~= nil and issecretvalue(v) == true end
local function str(v) if type(v) == "string" and not isSecret(v) and v ~= "" then return v end return nil end
local function num(v) if type(v) == "number" and not isSecret(v) and v == v then return v end return nil end
D.isSecret, D.str, D.num = isSecret, str, num

local function rest(ok, ...) if ok then return ... end end
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  return rest(pcall(f, ...))
end
D.call = call

local db, me
local session = { combat = false, lastClick = nil, lastManual = {}, heard = {}, expect = {}, tick = nil, notified = {},
  queued = {}, mine = 0, amsg = {}, prefixOwner = {}, ctlPrefix = {}, ctlSeen = {}, ctlPending = {}, ctlHooked = {}, relCache = {},
  armed = nil, disabled = {} }
D.session = session

local function now() return (time and time()) or 0 end
local function clockNow() return (GetTime and num(GetTime())) or 0 end
-- The short /deeds is only claimed when no other addon uses it; texts then name the long /deedbook instead.
D.CMD = "/deeds"
function D.CmdText(s)
  if D.CMD == "/deeds" or type(s) ~= "string" then return s end
  return (s:gsub("/deeds%f[%A]", D.CMD))
end
local function say(msg) if DEFAULT_CHAT_FRAME then DEFAULT_CHAT_FRAME:AddMessage("|cff9fc0e0Deedbook:|r " .. D.CmdText(msg)) end end
D.say = say
function D.Paused() return me ~= nil and me.paused == true end
local function inCombat()
  if session.combat then return true end
  return InCombatLockdown and InCombatLockdown() and true or false
end
D.InCombat = inCombat
local function after(sec, fn) if C_Timer and C_Timer.After then C_Timer.After(sec, fn) end end
local function plural(n, word) return n .. " " .. word .. (n == 1 and "" or "s") end
D.plural = plural
local function render() if D.Render then pcall(D.Render) end end
local renderPending = false
-- Many calls in a row (an addon message burst) redraw the window once.
function D.RequestRender()
  if renderPending or (D.IsOpen and not D.IsOpen()) then return end
  if not (C_Timer and C_Timer.After) then render(); return end
  renderPending = true
  after(0.2, function() renderPending = false; render() end)
end

-- Text ---------------------------------------------------------------------------------------------------------------------
-- Colour codes, links and textures out: what a reader would see.
function D.Plain(s)
  s = str(s)
  if not s then return nil end
  s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  s = s:gsub("||", "|")
  return s
end

-- At most n bytes, never in the middle of a UTF-8 character.
function D.Cut(s, n)
  s = str(s)
  if not s then return nil end
  n = math.floor(num(n) or D.TEXT_MAX)
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end   -- the next byte starts a character: cut here
    i = i - 1
  end
  return s:sub(1, i) .. "..."
end

local function stamp(t) return (date and t and date("%m-%d %H:%M", t)) or "" end
D.stamp = stamp

-- Names --------------------------------------------------------------------------------------------------------------------
function D.Realm()
  local r = str(call(GetNormalizedRealmName))
  if not r then r = str(call(GetRealmName)); r = r and r:gsub("%s", "") end
  return r or ""
end

-- "Bob" / "Bob-Doomhowl" / "Bob - Doomhowl" -> "Bob-Doomhowl" (the realm is yours when none is given).
function D.Full(name)
  name = D.Plain(name)
  if not name then return nil end
  name = name:gsub("%s", "")
  if name == "" or #name > 60 then return nil end
  if not name:find("-", 1, true) then
    local r = D.Realm()
    if r ~= "" then name = name .. "-" .. r end
  else
    -- Character names have no hyphen; realm names are compared normalized ("Azjol-Nerub" -> "AzjolNerub").
    local n, r = name:match("^([^%-]+)%-(.*)$")
    if n then name = n .. "-" .. (r:gsub("%-", "")) end
  end
  return name
end
function D.Key(name) local f = D.Full(name); return f and f:lower() end
function D.Short(name)
  local f = D.Full(name)
  if not f then return "?" end
  local n, r = f:match("^(.-)%-(.*)$")
  if n and r == D.Realm() then return n end
  return f
end
function D.Me() local n = str(call(UnitName, "player")); return n and D.Full(n) end

local UNIT_TOKENS = { player = true, target = true, focus = true, mouseover = true, npc = true, pet = true }
-- Trade and duel calls take a unit token ("target") or a name.
function D.UnitOrName(v)
  v = str(v)
  if not v then return nil end
  local low = v:lower()
  if UNIT_TOKENS[low] or low:match("^party%d$") or low:match("^raid%d+$") or low:match("^nameplate%d+$") then
    local n, r = call(UnitName, low)
    n, r = str(n), str(r)
    if not n then return nil end
    return r and (n .. "-" .. r) or n
  end
  return v
end

-- Who a name is to you ---------------------------------------------------------------------------------------------------
function D.InGroup(key)
  local n = num(call(GetNumGroupMembers)) or 0
  if n <= 0 then return false end
  local raid = IsInRaid and call(IsInRaid) == true
  for i = 1, math.min(n, 40) do
    local unit = raid and ("raid" .. i) or ("party" .. i)
    local nm, rl = call(UnitName, unit)
    nm, rl = str(nm), str(rl)
    if nm and D.Key(rl and (nm .. "-" .. rl) or nm) == key then return true end
  end
  return false
end

function D.IsFriend(name, key)
  local F = C_FriendList
  if F and F.GetFriendInfo then
    local info = call(F.GetFriendInfo, D.Short(name))
    if type(info) == "table" and str(info.name) then return true end
  end
  if F and F.GetNumFriends and F.GetFriendInfoByIndex then
    local n = num(call(F.GetNumFriends)) or 0
    for i = 1, math.min(n, 200) do
      local info = call(F.GetFriendInfoByIndex, i)
      if type(info) == "table" and D.Key(info.name) == key then return true end
    end
  end
  return false
end

-- The friends list arrives from the server after login (FRIENDLIST_UPDATE); until then an empty list proves nothing.
function D.FriendsReady()
  if session.friendsReady then return true end
  local F = C_FriendList
  if F and F.GetNumFriends and (num((call(F.GetNumFriends))) or 0) > 0 then session.friendsReady = true end
  return session.friendsReady == true
end

function D.IsBnetFriend(key)
  local B = C_BattleNet
  if not (B and B.GetFriendAccountInfo and BNGetNumFriends) then return false end
  local n = num((call(BNGetNumFriends))) or 0
  for i = 1, math.min(n, 300) do
    local acc = call(B.GetFriendAccountInfo, i)
    local g = type(acc) == "table" and type(acc.gameAccountInfo) == "table" and acc.gameAccountInfo
    if g then
      local cn, rn = str(g.characterName), str(g.realmName)
      if cn and D.Key(rn and (cn .. "-" .. rn) or cn) == key then return true end
    end
  end
  return false
end

-- true / false, or nil when the guild roster is not loaded yet (unknown is never "stranger").
function D.InGuild(name, key)
  if not (IsInGuild and call(IsInGuild)) then return false end
  local G = C_GuildInfo
  if G and G.MemberExistsByName then
    if call(G.MemberExistsByName, D.Short(name)) == true or call(G.MemberExistsByName, D.Full(name)) == true then return true end
  end
  local n = num((call(GetNumGuildMembers))) or 0
  if n <= 0 then return nil end
  if GetGuildRosterInfo then
    for i = 1, math.min(n, 1000) do
      if D.Key((call(GetGuildRosterInfo, i))) == key then return true end
    end
  end
  return false
end

-- "you", "your character", "group", "friend", "Battle.net friend", "guild", "stranger" or "unknown".
function D.Relation(name)
  local key = D.Key(name)
  if not key then return nil end
  local c = session.relCache[key]
  local t = clockNow()
  if c and t - c.t < 30 then return c.rel end
  local rel
  if key == (D.Me() or ""):lower() then rel = "you"
  elseif db.chars[key] then rel = "your character"
  elseif D.InGroup(key) then rel = "group"
  elseif D.IsFriend(name, key) then rel = "friend"
  elseif D.IsBnetFriend(key) then rel = "Battle.net friend"
  else
    local g = D.InGuild(name, key)
    if g == true then rel = "guild" elseif g == nil or not D.FriendsReady() then rel = "unknown" else rel = "stranger" end
  end
  session.relCache[key] = { t = t, rel = rel }
  return rel
end
function D.ForgetRelations() session.relCache = {} end

-- Who made the call: the call stack ---------------------------------------------------------------------------------------
-- Libraries are shared code: the first copy loaded runs for every addon, so its folder says little about the caller.
D.LIBS = { "chatthrottlelib", "acecomm", "acetimer", "aceevent", "acebucket", "aceconsole", "aceaddon", "libstub",
  "callbackhandler", "libdeflate", "libserialize", "libsharedmedia", "libdatabroker" }
-- Only the chat input box, slash commands and macros count as typing. Chat *display* code (where an addon's chat filter
-- runs when a message arrives) does not: answering incoming chat by itself is exactly what is being looked for.
D.CHAT_INPUT = { "ChatFrameEditBox", "ChatEdit_", "ExecuteChatLine", "RunMacro", "MacroText", "Blizzard_Macro", "SecureCmd" }

-- One stack line -> kind ("self", "addon", "lib", "blizzard", "script", "c", "other"), folder, path inside the folder.
function D.ParseFrame(line)
  local l = (str(line) or ""):gsub("\\", "/")
  local folder, path = l:match("[Ii][Nn][Tt][Ee][Rr][Ff][Aa][Cc][Ee]/[Aa][Dd][Dd][Oo][Nn][Ss]/([^/%]\"<>:]+)/([^:%]\">]*)")
  if folder then
    if folder:lower() == D.SELF:lower() then return "self", folder end
    if folder:match("^Blizzard_") then return "blizzard", folder, path end
    local low = (path or ""):lower()
    local isLib = low:find("^libs?/") ~= nil or low:find("/libs?/") ~= nil
    if not isLib then for _, n in ipairs(D.LIBS) do if low:find(n, 1, true) then isLib = true; break end end end
    return isLib and "lib" or "addon", folder, path
  end
  if l:find("[Ii]nterface/[Ff]rame[Xx][Mm][Ll]/") or l:find("[Ii]nterface/[Ss]hared[Xx][Mm][Ll]/") then return "blizzard", "FrameXML", l end
  if l:find('%[string "%*:') then return "other" end            -- an inline XML script: says nothing about who
  if l:find('%[string "') then return "script" end              -- /run, a macro or loadstring code
  if l:find("%[C%]") then return "c" end
  return "other"
end

function D.LibName(path)
  local low = (path or ""):lower()
  if low:find("chatthrottlelib", 1, true) then return "ChatThrottleLib" end
  if low:find("acecomm", 1, true) then return "AceComm" end
  if low:find("acetimer", 1, true) then return "AceTimer" end
  local seg = (path or ""):match("[Ll][Ii][Bb][Ss]?/([^/]+)/") or (path or ""):match("([^/]+)%.lua$")
  return seg or "a library"
end

local function chatInput(line)
  for _, n in ipairs(D.CHAT_INPUT) do if line:find(n, 1, true) then return true end end
  return false
end

-- -> { addon, via, sure, typed, game, script }
-- addon: the first addon folder on the stack that is not a library; else the library's host (via = library name, not
-- sure); else "a script or macro"; else the game's own UI (game = true).
function D.Attribute(stack)
  local actor, libHost, libPath, blizz, script, typed
  for line in (str(stack) or ""):gmatch("[^\n]+") do
    local kind, folder, path = D.ParseFrame(line)
    if kind == "addon" then
      if not actor then actor = folder end
    elseif kind == "lib" then
      if not actor and not libHost then libHost, libPath = folder, path end
    elseif kind == "blizzard" then
      blizz = true
      if chatInput(line) then typed = true end
    elseif kind == "script" then
      script = true
    end
  end
  local a = { typed = typed == true }
  if actor then a.addon, a.sure = actor, true
  elseif libHost then a.addon, a.via, a.sure = libHost, D.LibName(libPath), false
  elseif script then a.addon, a.script, a.sure = "a script or macro", true, false
  elseif blizz then a.addon, a.game, a.sure = "game UI", true, true
  else a.addon, a.sure = "unknown", false end
  return a
end

local function readStack()
  if type(debugstack) ~= "function" then return "" end
  return str(call(debugstack, 2, 40, 12)) or ""
end
D.ReadStack = readStack

-- Click, typing, or nothing ------------------------------------------------------------------------------------------------
function D.OnMouse() session.lastClick = clockNow() end

local function typingNow()
  if type(GetCurrentKeyBoardFocus) ~= "function" then return false end
  local f = call(GetCurrentKeyBoardFocus)
  if f == nil or f == false then return false end
  -- Deedbook's own report box takes the keyboard when it opens: reading the report is not typing what an addon sends
  if D.OwnBox and D.OwnBox(f) then return false end
  return true
end

-- "typed", "click", "queued" (soon after you used this addon) or "auto" (no click or typing seen).
function D.Trigger(attr, clock)
  if attr.typed or typingNow() then return "typed" end
  local lc = session.lastClick
  if lc and clock - lc >= 0 and clock - lc <= D.CLICK_WINDOW then return "click" end
  local m = session.lastManual[attr.addon]
  if m and clock - m <= D.QUEUE_WINDOW and lc and clock - lc <= D.QUEUE_WINDOW then return "queued" end
  return "auto"
end

-- Public chat heard: name and time only, for the "answered public chat by itself" check -------------------------------------
function D.Heard(sender, where)
  local k = D.Key(sender)
  if not k or k == (D.Me() or ""):lower() then return end
  local h = session.heard
  h[#h + 1] = { k = k, t = clockNow(), where = where }
  while #h > D.HEARD_MAX do table.remove(h, 1) end
end

-- "whisper" when they whispered you in the last few seconds before the call (an answer to you, even if they also spoke
-- in public), else "public" when they spoke in public chat.
function D.Replied(who, clock)
  local k = D.Key(who)
  if not k then return nil end
  local found
  for i = #session.heard, 1, -1 do
    local h = session.heard[i]
    if h.k == k and h.t <= clock and clock - h.t <= D.REPLY_WINDOW then
      if h.where == "whisper" then return "whisper" end
      found = found or h.where
    end
  end
  return found
end

-- What is watched -----------------------------------------------------------------------------------------------------------
-- who/text/chan/money: argument positions. family: aliases of one action (old global and its C_ namespace twin).
D.WATCH = {
  { ns = "C_ChatInfo", fn = "SendChatMessage", kind = "chat", text = 1, chan = 2, who = 4, family = "chat" },
  { fn = "SendChatMessage", kind = "chat", text = 1, chan = 2, who = 4, family = "chat" },
  { ns = "C_BattleNet", fn = "SendWhisper", kind = "bnwhisper", text = 2, family = "bnw" },
  { fn = "BNSendWhisper", kind = "bnwhisper", text = 2, family = "bnw" },
  { ns = "C_ChatInfo", fn = "PerformEmote", kind = "emote", text = 1, who = 2, family = "emote" },
  { fn = "DoEmote", kind = "emote", text = 1, who = 2, family = "emote" },
  -- (12.x: the Lua C_PartyInfo.InviteUnit calls C_PartyInfo.ConfirmInviteUnit unless it asks first: one family, so
  -- that one invite is one record.) Invite, kick and promote also take a unit token ("target").
  { ns = "C_PartyInfo", fn = "InviteUnit", kind = "invite", who = 1, unit = true, family = "invite" },
  { fn = "InviteUnit", kind = "invite", who = 1, unit = true, family = "invite" },
  { fn = "InviteToGroup", kind = "invite", who = 1, unit = true, family = "invite" },
  { ns = "C_PartyInfo", fn = "ConfirmInviteUnit", kind = "invite", who = 1, unit = true, family = "invite", variant = "confirm" },
  { ns = "C_PartyInfo", fn = "RequestInviteFromUnit", kind = "askinvite", who = 1, family = "askinvite" },
  { ns = "C_PartyInfo", fn = "UninviteUnit", kind = "kick", who = 1, unit = true, family = "kick" },
  { fn = "UninviteUnit", kind = "kick", who = 1, unit = true, family = "kick" },
  { ns = "C_PartyInfo", fn = "LeaveParty", kind = "leave", family = "leave" },
  { fn = "LeaveParty", kind = "leave", family = "leave" },
  { ns = "C_PartyInfo", fn = "PromoteToLeader", kind = "promote", who = 1, unit = true, family = "promote" },
  { fn = "PromoteToLeader", kind = "promote", who = 1, unit = true, family = "promote" },
  { ns = "C_PartyInfo", fn = "ConvertToRaid", kind = "toraid", family = "toraid" },
  { fn = "ConvertToRaid", kind = "toraid", family = "toraid" },
  { ns = "C_PartyInfo", fn = "SetLootMethod", kind = "loot", text = 1, who = 2, family = "loot" },
  { fn = "SetLootMethod", kind = "loot", text = 1, who = 2, family = "loot" },
  { fn = "ResetInstances", kind = "reset", family = "reset" },
  { fn = "AcceptGroup", kind = "acceptgroup", family = "acceptgroup" },
  { fn = "DeclineGroup", kind = "declinegroup", family = "declinegroup" },
  { fn = "InitiateTrade", kind = "trade", who = 1, unit = true, family = "trade" },
  { fn = "AcceptTrade", kind = "accepttrade", family = "accepttrade" },
  { ns = "C_TradeInfo", fn = "SetTradeMoney", kind = "trademoney", money = 1, family = "trademoney" },
  { fn = "SetTradeMoney", kind = "trademoney", money = 1, family = "trademoney" },
  { ns = "C_FriendList", fn = "AddFriend", kind = "friend", who = 1, family = "friend" },
  { fn = "AddFriend", kind = "friend", who = 1, family = "friend" },
  { ns = "C_FriendList", fn = "AddIgnore", kind = "ignore", who = 1, family = "ignore" },
  { fn = "AddIgnore", kind = "ignore", who = 1, family = "ignore" },
  { ns = "C_FriendList", fn = "SendWho", kind = "who", text = 1, family = "who" },
  { fn = "SendWho", kind = "who", text = 1, family = "who" },
  { ns = "C_GuildInfo", fn = "Invite", kind = "guildinvite", who = 1, family = "guildinvite" },
  { fn = "GuildInvite", kind = "guildinvite", who = 1, family = "guildinvite" },
  { fn = "SendMail", kind = "mail", who = 1, text = 2, family = "mail" },
  { fn = "ReturnInboxItem", kind = "mailreturn", family = "mailreturn" },
  { fn = "DeleteInboxItem", kind = "maildelete", family = "maildelete" },
  { fn = "DeleteCursorItem", kind = "delete", family = "delete" },
  { fn = "StartDuel", kind = "duel", who = 1, unit = true, family = "duel" },
  { fn = "AcceptDuel", kind = "acceptduel", family = "acceptduel" },
  { ns = "C_SummonInfo", fn = "ConfirmSummon", kind = "summon", family = "summon" },
  { fn = "AcceptResurrect", kind = "rez", family = "rez" },
  { ns = "C_AuctionHouse", fn = "PlaceBid", kind = "bid", family = "bid" },
  { fn = "PlaceAuctionBid", kind = "bid", family = "bid" },
  { fn = "Logout", kind = "logout", family = "logout" },
  { fn = "Quit", kind = "logout", family = "logout" },
}
D.AMSG = {
  { ns = "C_ChatInfo", fn = "SendAddonMessage", family = "amsg" },
  { ns = "C_ChatInfo", fn = "SendAddonMessageLogged", family = "amsglog" },
  { fn = "SendAddonMessage", family = "amsg" },
}

-- out: the action reaches another player (a stranger getting it by itself is what gets flagged).
D.KINDS = {
  chat = { label = "message" }, bnwhisper = { label = "Battle.net whisper" }, emote = { label = "emote" },
  invite = { label = "group invite", out = true }, askinvite = { label = "asked to join a group", out = true },
  kick = { label = "removed from the group", group = true }, leave = { label = "left the group", group = true },
  promote = { label = "made group leader", group = true }, toraid = { label = "made the group a raid", group = true },
  loot = { label = "changed the loot method", group = true }, reset = { label = "reset instances", group = true },
  acceptgroup = { label = "accepted a group invite" }, declinegroup = { label = "declined a group invite" },
  trade = { label = "opened a trade", out = true }, accepttrade = { label = "pressed Trade (accept)" },
  trademoney = { label = "put gold in a trade" }, friend = { label = "added a friend" }, ignore = { label = "ignored a player" },
  who = { label = "/who search" }, guildinvite = { label = "guild invite", out = true }, mail = { label = "sent mail", out = true },
  mailreturn = { label = "returned a mail" }, maildelete = { label = "deleted a mail" }, delete = { label = "destroyed an item" },
  duel = { label = "duel request", out = true }, acceptduel = { label = "accepted a duel" },
  summon = { label = "accepted a summon" }, rez = { label = "accepted a resurrection" }, bid = { label = "auction bid or buyout" },
  logout = { label = "logout / quit" },
}
D.PUBLIC_CHAT = { SAY = "/say", YELL = "/yell", EMOTE = "/emote", CHANNEL = "a public channel" }
D.GROUP_CHAT = { PARTY = "party", RAID = "raid", RAID_WARNING = "raid warning", INSTANCE_CHAT = "instance", GUILD = "guild",
  OFFICER = "officer" }
D.RISKY_ALWAYS = { accepttrade = true, trademoney = true, delete = true, bid = true, guildinvite = true, maildelete = true }
D.WATCH_ALWAYS = { acceptgroup = true, kick = true, leave = true, promote = true, loot = true, reset = true, logout = true,
  toraid = true, mail = true, friend = true, ignore = true, who = true }

-- "high" (gets a note), "watch" (shown in the window) or "ok".
function D.Risk(e)
  if e.trigger ~= "auto" then return "ok" end
  local stranger = e.rel == "stranger"
  if e.kind == "chat" then
    if D.PUBLIC_CHAT[e.chan or ""] then return "high" end
    if e.chan == "WHISPER" then
      if stranger and e.replied == "public" then return "high" end
      if stranger and e.replied ~= "whisper" then return "watch" end
    end
    return "ok"
  end
  if e.kind == "emote" then return e.who and stranger and "watch" or "ok" end
  if D.RISKY_ALWAYS[e.kind] then return "high" end
  local k = D.KINDS[e.kind]
  if k and k.out then
    if stranger and e.replied == "public" then return "high" end
    if stranger and e.replied ~= "whisper" then return "watch" end
    if e.kind == "mail" then return "watch" end
    return "ok"
  end
  if D.WATCH_ALWAYS[e.kind] then return "watch" end
  return "ok"
end

-- Recording ----------------------------------------------------------------------------------------------------------------
function D.Add(e)
  me.seq = (me.seq or 0) + 1
  e.id = me.seq
  e.t = e.t or now()
  table.insert(me.log, 1, e)
  while #me.log > D.MAX_LOG do table.remove(me.log) end
  return e
end

-- A wrapper alias (the old global calling its C_ twin, or the other way round) fires both hooks in the same frame for one
-- call: the second hook of a pair is an echo. Two real calls by one addon in the same frame are both kept.
function D.IsEcho(w, sig, clock)
  local tick = session.tick
  if not tick or tick.t ~= clock then tick = { t = clock, c = {} }; session.tick = tick end
  local variant = w.variant or w.ns or "G"
  local fam = tick.c[w.family .. "|" .. sig]
  if not fam then fam = {}; tick.c[w.family .. "|" .. sig] = fam end
  fam[variant] = (fam[variant] or 0) + 1
  for v, n in pairs(fam) do
    if v ~= variant and fam[variant] <= n then return true end
  end
  return false
end

local function arg(args, i) if i then return args[i] end end

-- Called by every post-hook. args are the call's own arguments.
function D.OnCall(w, ...)
  if not me or D.Paused() then return end
  local args = { ... }
  local clock = clockNow()
  local kind = w.kind
  local rawWho, rawText, rawChan = arg(args, w.who), arg(args, w.text), arg(args, w.chan)
  local who
  if w.unit then who = D.UnitOrName(rawWho) else who = str(rawWho) end
  local chan = str(rawChan) and str(rawChan):upper() or nil
  if kind == "chat" and type(rawChan) == "nil" then chan = "SAY" end   -- the game's default chat type (a hidden one stays unknown)
  local text = D.Plain(rawText)
  local channelName
  if kind == "chat" and chan == "CHANNEL" then
    local cnum = num(rawWho) or tonumber(str(rawWho) or "")
    who = nil
    local a, b = call(GetChannelName, cnum or rawWho)
    channelName = (num(a) and str(b)) or str(a) or (cnum and ("channel " .. math.floor(cnum))) or "a channel"
  elseif kind == "chat" and chan ~= "WHISPER" then
    who = nil
  end
  local sig = (who or "") .. "|" .. (chan or "") .. "|" .. (text or "") .. "|" .. tostring(num(arg(args, w.money)) or "")
  if D.IsEcho(w, sig, clock) then return end
  local attr = D.Attribute(readStack())
  local trigger
  if attr.via == "ChatThrottleLib" and kind == "chat" then
    local p = D.TakeCtlPending(text, chan, who, clock)
    if p then attr = p.attr; trigger = p.trigger; attr.queuedVia = "ChatThrottleLib" end
  end
  -- Your own clicks and typing in the game's UI, and macros you run, are yours: counted, not recorded (unless asked).
  if attr.game or (attr.script and attr.typed) then
    session.mine = session.mine + 1
    if not db.opts.mine then return end
  end
  local e = { addon = attr.addon, via = attr.via or attr.queuedVia, sure = attr.sure, kind = kind, chan = chan,
    channelName = channelName, clock = clock }
  local whoKey
  if who then
    e.rel = D.Relation(who)
    if db.opts.names then e.who = D.Full(who) end
    whoKey = D.Key(who)
  elseif isSecret(rawWho) then
    e.hidden = true
  end
  if text and (db.opts.text or kind == "who" or kind == "loot") then e.text = D.Cut(text, (kind == "who" or kind == "loot") and 40 or D.TEXT_MAX) end
  local money = num(arg(args, w.money))
  if money then e.money = math.floor(money) end
  e.trigger = trigger or D.Trigger(attr, clock)
  if who then e.replied = D.Replied(who, clock) end
  e.risk = D.Risk(e)
  if e.trigger == "typed" or e.trigger == "click" then session.lastManual[attr.addon] = clock end
  if attr.game then e.game = true end
  D.Add(e)
  D.Expect(e, whoKey)
  if e.risk == "high" then D.Notify(e) end
  D.RequestRender()
end

-- Did it happen? The game answers invites and whispers ------------------------------------------------------------------------
local function fmtPattern(fmt)
  fmt = str(fmt)
  if not fmt then return nil end
  local p = fmt:gsub("%%%d?%$?s", "\001"):gsub("%%%d?%$?d", "\002")   -- "%s" and "%1$s" are the name
  p = p:gsub("([%%%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
  p = p:gsub("\001", "(.+)"):gsub("\002", "%%d+")
  return "^" .. p .. "$"
end
D.fmtPattern = fmtPattern

-- The game's own strings when they exist, English otherwise.
function D.SystemPatterns()
  local G = _G
  return {
    { fmtPattern(G.ERR_INVITE_PLAYER_S or "You have invited %s to join your group."), "done", nil, "invite" },
    { fmtPattern(G.ERR_ALREADY_IN_GROUP_S or "%s is already in a group."), "failed", "already in a group", "invite" },
    { fmtPattern(G.ERR_BAD_PLAYER_NAME_S or "Cannot find player '%s'."), "failed", "no such player", "any" },
    { fmtPattern(G.ERR_CHAT_PLAYER_NOT_FOUND_S or "No player named '%s' is currently playing."), "failed", "not online", "any" },
  }
end

-- The name key lives only in this short session list (a record keeps no name when names are off).
function D.Expect(e, key)
  if not key then return end
  local isWhisper = e.kind == "chat" and e.chan == "WHISPER"
  if not (e.kind == "invite" or isWhisper) then return end
  e.result = "sent"
  local x = session.expect
  x[#x + 1] = { e = e, k = key, what = isWhisper and "whisper" or "invite", t = e.clock }
  while #x > 50 do table.remove(x, 1) end
end

local function settle(k, what, result, reason)
  local t = clockNow()
  for i, x in ipairs(session.expect) do
    if x.k == k and (what == "any" or x.what == what) and t - x.t <= D.CONFIRM_WAIT then
      x.e.result, x.e.reason = result, reason
      table.remove(session.expect, i)
      D.RequestRender()
      return true
    end
  end
  return false
end

function D.OnSystem(msg)
  msg = D.Plain(msg)
  if not msg or #session.expect == 0 then return end
  for _, p in ipairs(D.SystemPatterns()) do
    local name = p[1] and msg:match(p[1])
    if name then
      local k = D.Key(name)
      if k and settle(k, p[4], p[2], p[3]) then return end
    end
  end
end

function D.OnWhisperInform(target)
  local k = D.Key(target)
  if k then settle(k, "whisper", "done") end
end

-- Addon messages: counted, not logged one by one -----------------------------------------------------------------------------
function D.AmsgOwner(prefix)
  local o = session.prefixOwner[prefix]
  if o and o.n % D.RESAMPLE ~= 0 then o.n = o.n + 1; return o.attr end
  local attr = D.Attribute(readStack())
  if attr.via and session.ctlPrefix[prefix] then attr = session.ctlPrefix[prefix] end
  if not o then o = { n = 0 }; session.prefixOwner[prefix] = o end
  o.attr, o.n = attr, o.n + 1
  return attr
end

function D.OnAddonMessage(prefix, text, chatType, target)
  if not me or D.Paused() or not db.opts.amsg then return end
  prefix = str(prefix) or "?"
  if #prefix > 16 then prefix = prefix:sub(1, 16) end
  local attr = D.AmsgOwner(prefix)
  local name = attr.addon
  local s = session.amsg[name]
  if not s then
    s = { n = 0, prefixes = {}, chans = {}, targets = {}, ntargets = 0, strangers = {}, nstrangers = 0, via = attr.via,
      minute = -1, inMinute = 0, peak = 0, game = attr.game }
    session.amsg[name] = s
  end
  s.n = s.n + 1
  s.prefixes[prefix] = (s.prefixes[prefix] or 0) + 1
  local ct = (str(chatType) or "?"):upper()
  s.chans[ct] = (s.chans[ct] or 0) + 1
  local t = clockNow()
  local minute = math.floor(t / 60)
  if minute ~= s.minute then s.minute, s.inMinute = minute, 0 end
  s.inMinute = s.inMinute + 1
  if s.inMinute > s.peak then s.peak = s.inMinute end
  s.last = now()
  if ct == "WHISPER" then
    local k = D.Key(target)
    if k and not s.targets[k] and s.ntargets < 300 then
      s.targets[k] = true
      s.ntargets = s.ntargets + 1
      if D.Relation(target) == "stranger" then s.strangers[k] = true; s.nstrangers = s.nstrangers + 1 end
    end
  end
  local tot = me.amsg[name] or { n = 0 }
  tot.n = tot.n + 1
  tot.last = now()
  me.amsg[name] = tot
  D.RequestRender()
end

-- The addon-message post-hook: cheap exits first, then one call through an alias pair is counted once.
function D.OnAmsgCall(w, prefix, text, chatType, target)
  if not me or D.Paused() or not db.opts.amsg then return end
  if D.IsEcho(w, "amsg|" .. tostring(str(prefix)) .. "|" .. tostring(str(text)) .. "|" .. tostring(str(target)), clockNow()) then return end
  return D.OnAddonMessage(prefix, text, chatType, target)
end

-- ChatThrottleLib queues messages and sends them later from its own timer; the real caller is only on the stack when
-- the message is queued, so the queue calls are watched too.
function D.OnCtl(method, a, b, c, d, e)
  if not me or D.Paused() then return end
  if method == "SendAddonMessage" then
    -- Raid addons queue hundreds of these a second: the stack is read once per prefix, then every RESAMPLE messages.
    if not db.opts.amsg then return end
    local prefix = str(a)
    if not prefix then return end
    prefix = prefix:sub(1, 16)
    local seen = session.ctlSeen[prefix] or 0
    session.ctlSeen[prefix] = seen + 1
    if session.ctlPrefix[prefix] and seen % D.RESAMPLE ~= 0 then return end
    local attr = D.Attribute(readStack())
    if not attr.via then session.ctlPrefix[prefix] = attr end
  else
    -- (prefix, text, chattype, language, destination); only a whisper's destination is a player (as in D.OnCall)
    local attr = D.Attribute(readStack())
    local clock = clockNow()
    local chan = str(c) and str(c):upper()
    if type(c) == "nil" then chan = "SAY" end
    local p = session.ctlPending
    p[#p + 1] = { text = D.Plain(b), chan = chan, who = chan == "WHISPER" and str(e) or nil, attr = attr,
      trigger = D.Trigger(attr, clock), t = clock }
    while #p > 100 do table.remove(p, 1) end
  end
end

function D.TakeCtlPending(text, chan, who, clock)
  for i, p in ipairs(session.ctlPending) do
    if clock - p.t <= 120 and p.text == text and p.chan == chan and (p.who or "") == (who or "") then
      table.remove(session.ctlPending, i)
      return p
    end
  end
end

function D.HookCtl()
  local ctl = rawget(_G, "ChatThrottleLib")
  if type(ctl) ~= "table" or type(hooksecurefunc) ~= "function" then return end
  for _, m in ipairs({ "SendAddonMessage", "SendChatMessage" }) do
    local cur = rawget(ctl, m)
    if type(cur) == "function" and session.ctlHooked[m] ~= cur then
      local method = m
      if pcall(hooksecurefunc, ctl, m, function(_, _, a, b, c, d, e) pcall(D.OnCtl, method, a, b, c, d, e) end) then
        session.ctlHooked[m] = rawget(ctl, m)
      end
    end
  end
end

-- The game's own blame: "AddOn X has been blocked from an action" ---------------------------------------------------------------
function D.OnBlocked(kind, addon, fn)
  if not me or D.Paused() then return end
  addon = str(addon) or (kind:find("MACRO") and "a macro") or "unknown"
  fn = str(fn) or "?"
  local key = addon .. ":" .. fn
  local b = me.blocked[key]
  if not b then
    local n = 0
    for _ in pairs(me.blocked) do n = n + 1 end
    if n >= D.MAX_BLOCKED then return end
    b = { addon = addon, fn = fn:sub(1, 60), n = 0, kind = kind:find("FORBIDDEN") and "forbidden" or "blocked" }
    me.blocked[key] = b
  end
  b.n = b.n + 1
  b.last = now()
  D.RequestRender()
end

function D.BlockedList()
  local out = {}
  for _, b in pairs(me.blocked) do out[#out + 1] = b end
  table.sort(out, function(a, b) if a.n ~= b.n then return a.n > b.n end return (a.addon .. a.fn) < (b.addon .. b.fn) end)
  return out
end

-- Notes ----------------------------------------------------------------------------------------------------------------------
D.REL_TEXT = { you = "yourself", ["your character"] = "your other character", group = "a group member", friend = "a friend",
  ["Battle.net friend"] = "a Battle.net friend", guild = "a guild member", stranger = "a stranger",
  unknown = "someone (friends or guild list not loaded yet)" }

function D.Trusted(addon) return addon ~= nil and db.trusted[addon:lower()] ~= nil end

function D.Describe(e, names)
  local k = D.KINDS[e.kind] or { label = e.kind or "?" }
  local s
  if e.kind == "chat" then
    if e.chan == "WHISPER" then s = "whisper"
    elseif e.chan == "CHANNEL" then s = "message in " .. (e.channelName or "a public channel")
    elseif D.PUBLIC_CHAT[e.chan or ""] then s = D.PUBLIC_CHAT[e.chan] .. " message"
    elseif D.GROUP_CHAT[e.chan or ""] then s = D.GROUP_CHAT[e.chan] .. " chat message"
    else s = "chat message (" .. tostring(e.chan or "?") .. ")" end
  elseif e.kind == "loot" then s = "changed the loot method" .. (e.text and (" to " .. e.text) or "")
  else s = k.label end
  if e.rel then
    local who = D.REL_TEXT[e.rel] or e.rel
    local name = (names and e.who) and D.Short(e.who) or nil
    s = s .. (e.kind == "loot" and ", master looter " or " to ") .. (name and (name .. " (" .. who .. ")") or who)
  elseif e.hidden then s = s .. " to a hidden name" end
  if e.money then s = s .. " (" .. D.Money(e.money) .. ")" end
  return s
end

function D.TriggerText(e)
  if e.trigger == "typed" then return "you typed it"
  elseif e.trigger == "click" then return "after your click"
  elseif e.trigger == "queued" then return "queued after your click" end
  local s = "on its own (no click or typing seen)"
  if e.replied == "public" then s = "on its own, seconds after they spoke in public chat"
  elseif e.replied == "whisper" then s = "on its own, after they whispered you" end
  return s
end

function D.ResultText(e)
  if e.result == "done" then return "the game confirmed it"
  elseif e.result == "failed" then return "failed" .. (e.reason and (": " .. e.reason) or "")
  elseif e.result == "sent" then return "no answer from the game" end
  return nil
end

function D.Money(c)
  c = math.floor(math.abs(num(c) or 0))
  local g, s, k = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local out = {}
  if g > 0 then out[#out + 1] = g .. "g" end
  if s > 0 then out[#out + 1] = s .. "s" end
  if k > 0 or #out == 0 then out[#out + 1] = k .. "c" end
  return table.concat(out, " ")
end

function D.NoteText(e)
  return (e.via and (e.addon .. " (via " .. e.via .. ")") or e.addon) .. ": " .. D.Describe(e, true) .. ", " .. D.TriggerText(e) .. "."
end

-- One chat line per addon and kind of action per session; in combat it waits.
function D.Notify(e)
  if not db.opts.alert or D.Trusted(e.addon) then return end
  local key = (e.addon or "?") .. "|" .. (e.kind or "?") .. "|" .. (e.chan or "")
  if session.notified[key] then return end
  session.notified[key] = true
  local line = D.NoteText(e) .. " /deeds shows the record; /deeds trust " .. (e.addon or "?") .. " stops these notes."
  if inCombat() then
    if #session.queued < 5 then session.queued[#session.queued + 1] = line end
    return
  end
  say(line)
  if db.opts.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959) end
end

-- Summaries --------------------------------------------------------------------------------------------------------------------
-- One row per addon that did anything: logged actions, addon messages this session and the game's blames.
function D.Summary()
  local rows, by = {}, {}
  local function row(name)
    local r = by[name]
    if not r then
      r = { addon = name, n = 0, auto = 0, high = 0, watch = 0, kinds = {}, last = 0, amsg = 0, amsgTotal = 0, strangers = 0,
        blocked = 0, trusted = D.Trusted(name) }
      by[name] = r
      rows[#rows + 1] = r
    end
    return r
  end
  for _, e in ipairs(me.log) do
    local r = row(e.addon or "unknown")
    r.n = r.n + 1
    if e.trigger == "auto" then r.auto = r.auto + 1 end
    if e.risk == "high" then r.high = r.high + 1 elseif e.risk == "watch" then r.watch = r.watch + 1 end
    r.kinds[e.kind] = (r.kinds[e.kind] or 0) + 1
    if (e.t or 0) > r.last then r.last = e.t end
    if e.via then r.via = e.via end
  end
  for name, s in pairs(session.amsg) do
    local r = row(name)
    r.amsg, r.strangers, r.peak, r.prefixes = s.n, s.nstrangers, s.peak, s.prefixes
    if (s.last or 0) > r.last then r.last = s.last end
  end
  for name, t in pairs(me.amsg) do
    local r = by[name]
    if r then r.amsgTotal = t.n end
  end
  for _, b in pairs(me.blocked) do
    local r = row(b.addon)
    r.blocked = r.blocked + b.n
  end
  table.sort(rows, function(a, b)
    if a.high ~= b.high then return a.high > b.high end
    if a.auto ~= b.auto then return a.auto > b.auto end
    if a.last ~= b.last then return a.last > b.last end
    return a.addon < b.addon
  end)
  return rows
end

function D.SummaryLine(r)
  local parts = {}
  if r.n > 0 then
    parts[#parts + 1] = plural(r.n, "action")
    if r.auto > 0 then parts[#parts + 1] = r.auto .. " on its own" end
    if r.high > 0 then parts[#parts + 1] = r.high .. " flagged" end
  end
  if r.amsg > 0 then
    parts[#parts + 1] = plural(r.amsg, "addon message") .. " this session"
    if r.strangers > 0 then parts[#parts + 1] = "hidden whispers to " .. plural(r.strangers, "stranger") end
  end
  if r.blocked > 0 then parts[#parts + 1] = "blocked by the game " .. plural(r.blocked, "time") end
  if r.trusted then parts[#parts + 1] = "trusted" end
  if #parts == 0 then parts[1] = "nothing yet" end
  return table.concat(parts, ", ")
end

-- The log with filters: { addon = name, auto = true, flagged = true }.
function D.Filtered(f)
  f = f or {}
  local out = {}
  for _, e in ipairs(me.log) do
    if (not f.addon or e.addon == f.addon) and (not f.auto or e.trigger == "auto")
      and (not f.flagged or e.risk == "high" or e.risk == "watch") then
      out[#out + 1] = e
    end
  end
  return out
end

function D.EntryLine(e, names)
  local s = stamp(e.t) .. "  " .. (e.via and (e.addon .. " via " .. e.via) or e.addon or "?") .. ": " .. D.Describe(e, names)
    .. " - " .. D.TriggerText(e)
  local r = D.ResultText(e)
  if r then s = s .. " - " .. r end
  if e.text and e.kind == "chat" then s = s .. " - \"" .. e.text .. "\"" end
  return s
end

-- Loaded addons (12.x C_AddOns, classic globals as fallback).
function D.LoadedAddons()
  local A = C_AddOns
  local count = (A and A.GetNumAddOns) or GetNumAddOns
  local info = (A and A.GetAddOnInfo) or GetAddOnInfo
  local loaded = (A and A.IsAddOnLoaded) or IsAddOnLoaded
  local n = num((call(count))) or 0
  local out = {}
  for i = 1, math.min(n, 500) do
    local name = str((call(info, i)))
    if name and not name:match("^Blizzard_") and call(loaded, name) then out[#out + 1] = name end
  end
  return out
end

function D.AddonExists(name)
  name = str(name)
  if not name then return nil end
  local A = C_AddOns
  local info = (A and A.GetAddOnInfo) or GetAddOnInfo
  local real = str((call(info, name)))
  return real
end

-- Finds the addon name as written ("leatrix_plus" -> "Leatrix_Plus") among loaded addons and the record.
function D.FindAddon(name)
  name = str(name)
  if not name then return nil end
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  local low = name:lower()
  for _, n in ipairs(D.LoadedAddons()) do if n:lower() == low then return n end end
  for _, r in ipairs(D.Summary()) do if r.addon:lower() == low then return r.addon end end
  return D.AddonExists(name)
end

-- Report ------------------------------------------------------------------------------------------------------------------------
function D.ReportText(names)
  local lines = { "Deedbook report, " .. stamp(now()) .. " (my local time), WoW: Forever, Deedbook " .. D.VERSION,
    "What my addons did in my name: who made each call and whether I clicked or typed first.", "" }
  local rows = D.Summary()
  lines[#lines + 1] = "Addons (" .. #D.LoadedAddons() .. " loaded):"
  if #rows == 0 then lines[#lines + 1] = "- nothing recorded" end
  for _, r in ipairs(rows) do lines[#lines + 1] = "- " .. r.addon .. ": " .. D.SummaryLine(r) end
  lines[#lines + 1] = ""
  local list = D.Filtered({ flagged = true })
  lines[#lines + 1] = "Actions done without a click or typing that reached other players or my items (newest first):"
  if #list == 0 then lines[#lines + 1] = "- none" end
  for i = 1, math.min(#list, 40) do lines[#lines + 1] = "- " .. D.EntryLine(list[i], names) end
  local bl = D.BlockedList()
  if #bl > 0 then
    lines[#lines + 1] = ""
    lines[#lines + 1] = "The game blocked these (its blame can point at the wrong addon when code is shared):"
    for i = 1, math.min(#bl, 20) do
      local b = bl[i]
      lines[#lines + 1] = "- " .. b.addon .. " -> " .. b.fn .. "(): " .. plural(b.n, "time") .. " (" .. b.kind .. ")"
    end
  end
  lines[#lines + 1] = ""
  lines[#lines + 1] = names and "Player names are included." or "Player names are left out (\"a stranger\", \"guild\")."
  lines[#lines + 1] = "Recorded by Deedbook on my own computer; nothing was sent anywhere."
  return table.concat(lines, "\n")
end

function D.StatusLine()
  local parts = { D.Paused() and "paused" or "on" }
  local high, auto = 0, 0
  for _, e in ipairs(me.log) do
    if e.risk == "high" then high = high + 1 end
    if e.trigger == "auto" then auto = auto + 1 end
  end
  parts[#parts + 1] = plural(#me.log, "record") .. " (" .. auto .. " on their own, " .. high .. " flagged)"
  local acted = 0
  for _, r in ipairs(D.Summary()) do if r.n > 0 or r.amsg > 0 then acted = acted + 1 end end
  parts[#parts + 1] = plural(acted, "addon") .. " acted"
  parts[#parts + 1] = plural(D.HookCount(), "action") .. " watched"
  if session.mine > 0 and not db.opts.mine then parts[#parts + 1] = session.mine .. " of your own (not recorded)" end
  if not db.opts.alert then parts[#parts + 1] = "notes off" end
  return table.concat(parts, " - ")
end

-- Sample records for /deeds test: shown, never stored.
function D.Sample()
  local t = now()
  return {
    { id = -1, t = t, addon = "ChatScanner", kind = "invite", rel = "stranger", who = "Bob-Elsewhere", trigger = "auto",
      replied = "public", risk = "high", result = "done", sample = true },
    { id = -2, t = t - 30, addon = "ChatScanner", kind = "chat", chan = "WHISPER", rel = "stranger", who = "Bob-Elsewhere",
      trigger = "auto", replied = "public", risk = "high", text = "inv for portal?", result = "done", sample = true },
    { id = -3, t = t - 60, addon = "RaidHelper", kind = "chat", chan = "RAID", trigger = "click", risk = "ok", sample = true,
      text = "Pull in 10" },
    { id = -4, t = t - 90, addon = "AutoAccept", kind = "acceptgroup", trigger = "auto", risk = "watch", sample = true },
  }
end

-- Turning an addon off for this character (two clicks, out of combat; applies after a reload) ---------------------------------
function D.CanDisable(name)
  if not name or name == "game UI" or name == "unknown" or name == "a script or macro" then return false, "not an addon" end
  if name:lower() == D.SELF:lower() then return false, "that is Deedbook itself" end
  if name:lower():match("^blizzard_") then return false, "a part of the game" end
  local real = D.AddonExists(name)
  if not real then return false, "no installed addon with that name" end
  if real:lower() == D.SELF:lower() or real:lower():match("^blizzard_") then return false, "a part of the game" end
  return true
end

function D.ArmDisable(name)
  if inCombat() then say("after combat."); return false end
  local okk, why = D.CanDisable(name)
  if not okk then say("cannot turn off " .. tostring(name) .. ": " .. why .. "."); return false end
  local t = clockNow()
  local a = session.armed
  if a and a.name == name and t - a.t <= D.ARM_WINDOW then
    session.armed = nil
    return D.Disable(name)
  end
  session.armed = { name = name, t = t }
  say("press again within " .. D.ARM_WINDOW .. " s to turn " .. name .. " off on this character (it stays loaded until you reload).")
  render()
  return false
end

function D.Armed(name)
  local a = session.armed
  return a ~= nil and a.name == name and clockNow() - a.t <= D.ARM_WINDOW
end

function D.Disable(name)
  if inCombat() then say("after combat."); return false end
  local A = C_AddOns
  local fn = (A and A.DisableAddOn) or DisableAddOn
  if type(fn) ~= "function" then say("this client cannot turn addons off from an addon; use the AddOns button."); return false end
  -- C_AddOns.DisableAddOn(name or index, character): no character means every character, so never call it without one.
  local who = str(call(UnitName, "player"))
  if not who then say("cannot tell which character this is; use the AddOns button."); return false end
  local okk = pcall(fn, name, who)
  if not okk then say("the game refused to turn " .. name .. " off."); return false end
  session.disabled[name] = true
  me.disabled = me.disabled or {}
  me.disabled[name] = now()
  say(name .. " is off for this character from the next reload. /deeds reload (or the Reload button) applies it; /deeds enable " .. name .. " undoes it.")
  render()
  return true
end

function D.Enable(name)
  if inCombat() then say("after combat."); return false end
  local A = C_AddOns
  local fn = (A and A.EnableAddOn) or EnableAddOn
  if not D.AddonExists(name) then say("no installed addon called " .. tostring(name) .. "."); return false end
  local who = str(call(UnitName, "player"))
  if type(fn) ~= "function" or not who or not pcall(fn, name, who) then say("the game refused."); return false end
  session.disabled[name] = nil
  if me.disabled then me.disabled[name] = nil end
  say(name .. " is on again from the next reload.")
  render()
  return true
end

function D.Reload()
  if inCombat() then say("after combat."); return false end
  local fn = (C_UI and C_UI.Reload) or ReloadUI
  if type(fn) ~= "function" then return false end
  pcall(fn)
  return true
end

-- Settings and init --------------------------------------------------------------------------------------------------------------
D.DEFAULTS = { alert = true, sound = false, mine = false, amsg = true, names = true, text = true }

D.TEXT_FIELDS = { "via", "who", "chan", "channelName", "text", "rel", "trigger", "risk", "replied", "result", "reason" }

function D.Init()
  DeedbookDB = type(DeedbookDB) == "table" and DeedbookDB or {}
  db = DeedbookDB
  db.opts = type(db.opts) == "table" and db.opts or {}
  for k, v in pairs(D.DEFAULTS) do if type(db.opts[k]) ~= type(v) then db.opts[k] = v end end
  db.trusted = type(db.trusted) == "table" and db.trusted or {}
  for k, v in pairs(db.trusted) do if type(k) ~= "string" or type(v) ~= "string" then db.trusted[k] = nil end end
  db.chars = type(db.chars) == "table" and db.chars or {}
  DeedbookCharDB = type(DeedbookCharDB) == "table" and DeedbookCharDB or {}
  me = DeedbookCharDB
  me.log = type(me.log) == "table" and me.log or {}
  for i = #me.log, 1, -1 do
    local e = me.log[i]
    if type(e) ~= "table" or type(e.t) ~= "number" or type(e.kind) ~= "string" or type(e.addon) ~= "string" then table.remove(me.log, i)
    else
      -- fields that end up in text: a wrong type would break /deeds log and the report
      for _, k in ipairs(D.TEXT_FIELDS) do if e[k] ~= nil and type(e[k]) ~= "string" then e[k] = nil end end
      if e.money ~= nil and type(e.money) ~= "number" then e.money = nil end
      if e.text then e.text = D.Cut(e.text, D.TEXT_MAX) end
      e.addon = D.Cut(e.addon, 60) or "unknown"
    end
  end
  while #me.log > D.MAX_LOG do table.remove(me.log) end
  me.seq = type(me.seq) == "number" and me.seq or 0
  for _, e in ipairs(me.log) do if type(e.id) == "number" and e.id > me.seq then me.seq = e.id end end
  me.blocked = type(me.blocked) == "table" and me.blocked or {}
  for k, b in pairs(me.blocked) do
    if type(k) ~= "string" or type(b) ~= "table" or type(b.n) ~= "number" or type(b.addon) ~= "string" or type(b.fn) ~= "string" then me.blocked[k] = nil
    else
      if type(b.kind) ~= "string" then b.kind = "blocked" end
      if type(b.last) ~= "number" then b.last = nil end
    end
  end
  me.amsg = type(me.amsg) == "table" and me.amsg or {}
  for k, v in pairs(me.amsg) do if type(k) ~= "string" or type(v) ~= "table" or type(v.n) ~= "number" then me.amsg[k] = nil end end
  if type(me.disabled) ~= "table" then me.disabled = nil end
  D.db, D.me = db, me
end

function D.RememberMe()
  local k = D.Key(D.Me())
  if k then db.chars[k] = now() end
end

-- Hooks ---------------------------------------------------------------------------------------------------------------------------
function D.HookCount() return session.hookCount or 0 end

function D.InstallHooks()
  if D.hooked or type(hooksecurefunc) ~= "function" then return end
  D.hooked = true
  local n = 0
  -- hooksecurefunc wraps one name, not the function: an old global that is the very same function as its C_ twin
  -- (a deprecation alias) needs its own hook, or calls through that name go unseen. A call through one name fires one
  -- hook; a wrapper that calls the other name fires both, and D.IsEcho drops the second.
  local function install(w, handler)
    local tbl = _G
    if w.ns then tbl = rawget(_G, w.ns) end
    if type(tbl) ~= "table" then return end
    local fn = tbl[w.fn]
    if type(fn) ~= "function" then return end
    local okk
    if w.ns then okk = pcall(hooksecurefunc, tbl, w.fn, handler) else okk = pcall(hooksecurefunc, w.fn, handler) end
    if okk then n = n + 1 end
  end
  for _, w in ipairs(D.WATCH) do
    local watch = w
    install(w, function(...)
      local okk, err = pcall(D.OnCall, watch, ...)
      if not okk and D.debug then say("error: " .. tostring(err)) end
    end)
  end
  for _, w in ipairs(D.AMSG) do
    local watch = w
    install(w, function(...)
      local okk, err = pcall(D.OnAmsgCall, watch, ...)
      if not okk and D.debug then say("error: " .. tostring(err)) end
    end)
  end
  session.hookCount = n
end

-- Combat ------------------------------------------------------------------------------------------------------------------------
function D.OnCombat(on)
  session.combat = on
  if not on and #session.queued > 0 then
    local q = session.queued
    session.queued = {}
    if not D.Paused() then for _, l in ipairs(q) do say(l) end end
  end
end

function D.SetPaused(p)
  me.paused = p and true or nil
  session.armed = nil
  session.queued = {}
  if p then
    if D.HideAll then D.HideAll() end
    say("paused on this character: nothing is recorded and nothing shows by itself. /deeds on to resume.")
  else
    say("on: watching what your addons do in your name.")
  end
  render()
end

-- Slash ---------------------------------------------------------------------------------------------------------------------------
D.HELP = {
  "/deeds - the window: what each addon did in your name   /deeds log [n] - newest records in chat",
  "/deeds addon <name> - one addon's summary   /deeds report [names] - copyable text (names left out unless asked)",
  "/deeds trust <addon> | untrust <addon> | trusted - no notes for an addon you know (still recorded)",
  "/deeds disable <addon> (twice) - turn an addon off on this character   /deeds enable <addon>   /deeds reload",
  "/deeds alert on|off - the chat note for flagged actions   /deeds sound on|off   /deeds amsg on|off - count addon messages",
  "/deeds names on|off - keep player names (off: only stranger/guild/friend)   /deeds text on|off - keep message text",
  "/deeds mine on|off - also record what you do through the game's own UI",
  "/deeds test - sample records   /deeds status   /deeds off | on - pause or resume on this character   /deeds clear",
}

local function onOff(a, cur)
  if a == "on" then return true elseif a == "off" then return false end
  return not cur
end

function D.Slash(input)
  if not me then return end
  local raw = (str(input) or ""):match("^%s*(.-)%s*$")
  local cmd, arg1 = raw:match("^(%S*)%s*(.-)$")
  cmd = (cmd or ""):lower()
  local larg = (arg1 or ""):lower()
  if cmd == "off" or cmd == "pause" then D.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then D.SetPaused(false)
  elseif cmd == "help" or cmd == "?" then for _, l in ipairs(D.HELP) do say(l) end
  elseif cmd == "status" then say(D.StatusLine())
  elseif cmd == "" and D.Paused() then say("paused - /deeds on to resume")
  elseif cmd == "" or cmd == "show" then
    if D.Toggle then D.Toggle() else say(D.StatusLine()) end
  elseif cmd == "log" or cmd == "last" then
    local n = math.max(1, math.min(30, math.floor(tonumber(arg1) or 8)))
    if #me.log == 0 then say("nothing recorded yet."); return end
    for i = 1, math.min(n, #me.log) do say(D.EntryLine(me.log[i], db.opts.names)) end
  elseif cmd == "addon" then
    local name = D.FindAddon(arg1)
    if not name then say("usage: /deeds addon <name> - " .. (arg1 ~= "" and ("no addon called " .. arg1) or "which addon?")); return end
    for _, r in ipairs(D.Summary()) do
      if r.addon == name then say(name .. ": " .. D.SummaryLine(r)); return end
    end
    say(name .. ": nothing recorded.")
  elseif cmd == "report" or cmd == "ticket" then
    local text = D.ReportText(larg == "names")
    if not (D.ShowReport and D.ShowReport(text)) then for line in text:gmatch("[^\n]+") do say(line) end end
  elseif cmd == "trust" or cmd == "untrust" then
    local name = D.FindAddon(arg1) or str(arg1)
    if not name then say("usage: /deeds " .. cmd .. " <addon>"); return end
    if cmd == "trust" then db.trusted[name:lower()] = name; say("no more notes for " .. name .. " (it is still recorded).")
    else
      local had = db.trusted[name:lower()]
      db.trusted[name:lower()] = nil
      say(had and ("notes for " .. name .. " are back.") or (name .. " was not trusted."))
    end
    render()
  elseif cmd == "trusted" then
    local l = {}
    for _, v in pairs(db.trusted) do l[#l + 1] = v end
    table.sort(l)
    say(#l == 0 and "no trusted addons." or ("trusted: " .. table.concat(l, ", ")))
  elseif cmd == "disable" then
    if arg1 == "" then say("usage: /deeds disable <addon> (twice)"); return end
    D.ArmDisable(D.FindAddon(arg1) or arg1)
  elseif cmd == "enable" then
    if arg1 == "" then say("usage: /deeds enable <addon>"); return end
    D.Enable(D.AddonExists(arg1) or arg1)
  elseif cmd == "reload" then D.Reload()
  elseif cmd == "alert" or cmd == "sound" or cmd == "mine" or cmd == "amsg" or cmd == "names" or cmd == "text" then
    db.opts[cmd] = onOff(larg, db.opts[cmd])
    say(cmd .. " " .. (db.opts[cmd] and "on" or "off") .. ".")
    if cmd == "alert" and db.opts.alert then session.notified = {} end
    render()
  elseif cmd == "test" then
    if D.Paused() then say("paused - /deeds on to resume"); return end
    if inCombat() then say("after combat."); return end
    if not (D.ShowSample and D.ShowSample()) then for _, e in ipairs(D.Sample()) do say("sample: " .. D.EntryLine(e, true)) end end
  elseif cmd == "clear" then
    local n = #me.log
    for i = n, 1, -1 do me.log[i] = nil end
    for k in pairs(me.blocked) do me.blocked[k] = nil end
    for k in pairs(me.amsg) do me.amsg[k] = nil end
    session.amsg, session.notified = {}, {}
    say("deleted " .. plural(n, "record") .. " on this character.")
    render()
  else
    for _, l in ipairs(D.HELP) do say(l) end
  end
end

-- Is a slash command free (not used by the game or another addon)?
function D.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= D.Slash then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "DEEDBOOK" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or isSecret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Events --------------------------------------------------------------------------------------------------------------------------
local f = CreateFrame("Frame")
D.eventFrame = f
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "GLOBAL_MOUSE_DOWN",
  "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_CHANNEL", "CHAT_MSG_WHISPER", "CHAT_MSG_SYSTEM", "CHAT_MSG_WHISPER_INFORM",
  "ADDON_ACTION_BLOCKED", "ADDON_ACTION_FORBIDDEN", "MACRO_ACTION_BLOCKED", "MACRO_ACTION_FORBIDDEN",
  "GROUP_ROSTER_UPDATE", "FRIENDLIST_UPDATE", "GUILD_ROSTER_UPDATE" }) do
  pcall(f.RegisterEvent, f, e)   -- an event this client does not know is skipped
end

function D.OnEvent(_, event, ...)
  if event == "ADDON_LOADED" then
    local name = ...
    if str(name) == D.SELF then
      D.Init()
      -- /deedbook always; the short /deeds only when no other addon (or the game) uses it
      SLASH_DEEDBOOK1 = "/deedbook"
      if D.SlashFree("/deeds") then SLASH_DEEDBOOK2 = "/deeds"; D.CMD = "/deeds" else SLASH_DEEDBOOK2 = nil; D.CMD = "/deedbook" end
      SlashCmdList.DEEDBOOK = D.Slash
      D.InstallHooks()
    end
    if me then D.HookCtl() end   -- a newer ChatThrottleLib may arrive with any addon
    return
  end
  if not me then return end
  if event == "PLAYER_LOGIN" then
    session.combat = InCombatLockdown and InCombatLockdown() and true or false
    D.RememberMe()
    D.HookCtl()
  elseif event == "PLAYER_REGEN_DISABLED" then D.OnCombat(true)
  elseif event == "PLAYER_REGEN_ENABLED" then D.OnCombat(false)
  elseif event == "GLOBAL_MOUSE_DOWN" then D.OnMouse()
  elseif event == "GROUP_ROSTER_UPDATE" or event == "FRIENDLIST_UPDATE" or event == "GUILD_ROSTER_UPDATE" then
    if event == "FRIENDLIST_UPDATE" then session.friendsReady = true end
    D.ForgetRelations()
  elseif D.Paused() then return
  elseif event == "CHAT_MSG_SAY" or event == "CHAT_MSG_YELL" or event == "CHAT_MSG_CHANNEL" then
    local _, sender = ...
    D.Heard(sender, "public")
  elseif event == "CHAT_MSG_WHISPER" then
    local _, sender = ...
    D.Heard(sender, "whisper")
  elseif event == "CHAT_MSG_SYSTEM" then D.OnSystem((...))
  elseif event == "CHAT_MSG_WHISPER_INFORM" then
    local _, target = ...
    D.OnWhisperInform(target)
  elseif event == "ADDON_ACTION_BLOCKED" or event == "ADDON_ACTION_FORBIDDEN" then
    local addon, fn = ...
    D.OnBlocked(event, addon, fn)
  elseif event == "MACRO_ACTION_BLOCKED" or event == "MACRO_ACTION_FORBIDDEN" then
    D.OnBlocked(event, nil, (...))
  end
end
f:SetScript("OnEvent", function(...)
  local okk, err = pcall(D.OnEvent, ...)
  if not okk and D.debug then say("error: " .. tostring(err)) end
end)
