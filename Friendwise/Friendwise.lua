-- Friendwise: when did I last see my friends online, and how are they doing?
-- Every update of your friend list is remembered: when each friend was last online, their level, class and zone.
-- /fw lists your offline friends with "last seen 3 days ago (level 34, Stranglethorn Vale)". When a friend gains a
-- level, one line tells you, out of combat. Per character (friend lists are per character); nothing is sent.
Friendwise = {}
local F = Friendwise
F.VERSION = "0.1.4"
F.GONE_AFTER = 2   -- updates in a row without a friend before it is forgotten (one can be a partial list)

local queue = {}
local seenOnline = {}   -- friends seen online in this session: only for them is "went offline" a real moment
local listLoaded = false -- a non-empty friend list arrived this session
local missing = {}       -- name -> how many updates in a row it was not in the list

-- Paused on this character: the friend list is still remembered quietly, but no level-up lines.
function F.IsPaused() return F.char ~= nil and F.char.paused == true end

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff80d0ffFriendwise|r " .. msg) end
F.print = print_

-- { name, level, class, area, connected } for each friend.
function F.List()
  local out, partial = {}, false
  if C_FriendList and C_FriendList.GetNumFriends then
    for i = 1, C_FriendList.GetNumFriends() or 0 do
      local f = C_FriendList.GetFriendInfoByIndex(i)
      if type(f) == "table" and type(f.name) == "string" and f.name ~= "" then
        out[#out + 1] = { name = f.name, level = f.level, class = f.className, area = f.area, connected = f.connected }
      else partial = true end
    end
  elseif GetNumFriends then
    for i = 1, GetNumFriends() or 0 do
      local name, level, class, area, connected = GetFriendInfo(i)
      if type(name) == "string" and name ~= "" then out[#out + 1] = { name = name, level = level, class = class, area = area, connected = connected }
      else partial = true end
    end
  end
  return out, partial
end

function F.Update(now)
  if not F.char then return 0 end
  now = now or time()
  local seen = {}
  local list, partial = F.List()
  -- right after login the list can arrive empty before the server has sent it: keep what we know
  if #list == 0 and not listLoaded then return F.Flush() end
  listLoaded = true
  for _, f in ipairs(list) do
    seen[f.name] = true
    local e = F.char.friends[f.name] or {}
    F.char.friends[f.name] = e
    if f.connected then
      -- only a level gained while you watched: at login a friend's level from an earlier session is not a new line
      if seenOnline[f.name] and type(e.level) == "number" and type(f.level) == "number" and f.level > e.level
        and F.db.levels and not F.IsPaused() then
        queue[#queue + 1] = string.format("%s reached level %d.", f.name, f.level)
      end
      e.last = now
      if type(f.level) == "number" and f.level > 0 then e.level = f.level end
      if type(f.class) == "string" and f.class ~= "" then e.class = f.class end
      if type(f.area) == "string" and f.area ~= "" then e.area = f.area end
      e.online = true
      seenOnline[f.name] = true
    else
      -- "online" from an earlier session says nothing about when they left; keep the saved time then
      if e.online and seenOnline[f.name] then e.last = now end
      seenOnline[f.name] = nil
      e.online = false
    end
  end
  -- a friend you removed is gone from every later list; one that is missing only once was a partial list.
  -- An entry that could not be read makes the whole list partial: nobody is counted as missing then.
  if partial then return F.Flush() end
  for name in pairs(F.char.friends) do
    if seen[name] then missing[name] = nil
    else
      missing[name] = (missing[name] or 0) + 1
      if missing[name] >= F.GONE_AFTER then F.char.friends[name] = nil; missing[name] = nil end
    end
  end
  return F.Flush()
end

function F.Flush()
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local n = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  return n
end

local function ago(s)
  if s < 3600 then return "within the hour" end
  if s < 86400 then return math.floor(s / 3600) .. "h ago" end
  local d = math.floor(s / 86400)
  return d .. (d == 1 and " day ago" or " days ago")
end
F.Ago = ago

local function help()
  print_("/fw  friends and when you last saw them  ·  /fw levels on|off")
  print_("/fw off  pauses Friendwise on this character (friends are still remembered quietly)  ·  /fw on  resumes it")
end

function F.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    F.char.paused = true; queue = {}; print_("Paused on this character. /fw on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    F.char.paused = nil; print_("On again for this character.")
  elseif cmd == "" and F.IsPaused() then print_("paused – /fw on to resume (/fw list still lists your friends)")
  elseif cmd == "help" then help()
  elseif cmd == "levels" then F.db.levels = arg ~= "off"; print_("Level-up lines " .. (F.db.levels and "on" or "off"))
  elseif cmd == "" or cmd == "list" then
    local now = time()
    local on, off = {}, {}
    for name, e in pairs(F.char.friends) do
      -- "online" saved in an earlier session is only trusted once this session's list confirms it
      if e.online and seenOnline[name] then on[#on + 1] = name else off[#off + 1] = { name = name, e = e } end
    end
    table.sort(on)
    table.sort(off, function(a, b)
      local la, lb = a.e.last or 0, b.e.last or 0
      if la ~= lb then return la > lb end
      return a.name < b.name
    end)
    if #on + #off == 0 then print_("Your friend list is empty."); return end
    if #on > 0 then print_("Online: |cffffffff" .. table.concat(on, ", ") .. "|r") end
    for _, x in ipairs(off) do
      local e = x.e
      local info = {}
      if e.level then info[#info + 1] = "level " .. e.level end
      if e.area then info[#info + 1] = e.area end
      print_(string.format("   %s: %s%s", x.name, e.last and ("last seen " .. ago(now - e.last)) or "not seen online yet",
        #info > 0 and (" (" .. table.concat(info, ", ") .. ")") or ""))
    end
  else help() end
end

function F.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then F.Init()
  elseif e == "FRIENDLIST_UPDATE" then F.Update()
  elseif e == "PLAYER_REGEN_ENABLED" then F.Flush()
  elseif e == "PLAYER_LOGOUT" then
    -- friends still online were seen until now
    -- (only those this session saw online: a flag left from an earlier session says nothing about now)
    if F.char then for name, f in pairs(F.char.friends) do if f.online and seenOnline[name] then f.last = time() end end end
  end
end

-- SavedVariables can be old or hand-edited: keep only well-formed entries, in fresh tables.
F.MAX_FRIENDS = 200
local function cleanFriend(e)
  if type(e) ~= "table" then return nil end
  local function n(v) if type(v) == "number" and v == v and v > 0 and v < 1e10 then return v end end
  local function s(v) if type(v) == "string" and v ~= "" and #v <= 80 then return v end end
  return { last = n(e.last), level = n(e.level), class = s(e.class), area = s(e.area), online = e.online == true }
end
function F.Clean(db)
  local out = { levels = true, chars = {} }
  if type(db) ~= "table" then return out end
  out.levels = db.levels ~= false
  if type(db.chars) == "table" then
    for key, c in pairs(db.chars) do
      if type(key) == "string" and type(c) == "table" then
        local friends, n = {}, 0
        if type(c.friends) == "table" then
          for name, e in pairs(c.friends) do
            local ce = type(name) == "string" and name ~= "" and #name <= 80 and cleanFriend(e)
            if ce and n < F.MAX_FRIENDS then friends[name] = ce; n = n + 1 end
          end
        end
        out.chars[key] = { friends = friends, paused = c.paused == true or nil }
      end
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function F.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= F.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "FRIENDWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function F.Init()
  FriendwiseDB = F.Clean(FriendwiseDB)
  F.db = FriendwiseDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  F.db.chars[key] = F.db.chars[key] or { friends = {} }
  F.char = F.db.chars[key]
  -- /friendwise always; the short /fw only when nothing else uses it
  SLASH_FRIENDWISE1 = "/friendwise"
  if SLASH_FRIENDWISE2 == "/fw" or F.SlashFree("/fw") then SLASH_FRIENDWISE2 = "/fw" else SLASH_FRIENDWISE2 = nil end
  SlashCmdList.FRIENDWISE = F.Slash
  if C_FriendList and C_FriendList.ShowFriends then C_FriendList.ShowFriends() elseif ShowFriends then ShowFriends() end
end

F.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "FRIENDLIST_UPDATE", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT" }) do F.frame:RegisterEvent(e) end
F.frame:SetScript("OnEvent", F.OnEvent)
