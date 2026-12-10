-- Guildwise: what happened in the guild while I was away?
-- At each login Guildwise compares the guild roster with the one it saw last time on this character: who joined,
-- who left, who was promoted or demoted, who levelled up. One line sums it up (out of combat); /gnews lists it all.
-- Reads the roster only; nothing is sent, nothing is changed.
Guildwise = {}
local G = Guildwise
G.VERSION = "0.1.4"

local done = false       -- compared once this session
local queue = {}

-- Paused on this character: the roster is still compared quietly, but nothing is printed at login.
function G.IsPaused() return type(GuildwiseCharDB) == "table" and GuildwiseCharDB.paused == true end

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff40d060Guildwise|r " .. msg) end
G.print = print_

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function str(v) if type(v) == "string" and v ~= "" and not secret(v) then return v end end
local function num(v) if type(v) == "number" and not secret(v) then return v end end
local function strip(n) n = str(n); return n and (n:match("^([^%-]+)") or n) end

-- name -> { r = rank name, ri = rank index, l = level }, or nil if the roster is not complete yet.
function G.Read()
  local total = GetNumGuildMembers and num(GetNumGuildMembers()) or 0
  if total == 0 then return nil end
  local out, n = {}, 0
  for i = 1, total do
    local ok, name, rank, ri, level = pcall(GetGuildRosterInfo, i)
    name = ok and strip(name)
    if name then out[name] = { r = str(rank), ri = num(ri), l = num(level) }; n = n + 1 end
  end
  if n < total then return nil end
  return out, n
end

function G.Compare(old, new)
  local d = { joined = {}, left = {}, up = {}, down = {}, levels = {} }
  for name, m in pairs(new) do
    local o = old[name]
    if not o then d.joined[#d.joined + 1] = name
    else
      -- the same rank name at a new index means a rank was added or removed above it, not a promotion
      local sameRank = m.r and o.r and m.r == o.r
      if not sameRank and m.ri and o.ri and m.ri < o.ri then d.up[#d.up + 1] = { name = name, rank = m.r }
      elseif not sameRank and m.ri and o.ri and m.ri > o.ri then d.down[#d.down + 1] = { name = name, rank = m.r } end
      if m.l and o.l and m.l > o.l then d.levels[#d.levels + 1] = { name = name, from = o.l, to = m.l } end
    end
  end
  for name, _ in pairs(old) do if not new[name] then d.left[#d.left + 1] = name end end
  table.sort(d.joined); table.sort(d.left)
  table.sort(d.up, function(a, b) return a.name < b.name end)
  table.sort(d.down, function(a, b) return a.name < b.name end)
  table.sort(d.levels, function(a, b) if a.to ~= b.to then return a.to > b.to end return a.name < b.name end)
  return d
end

local function names(list, f, max)
  local parts = {}
  for i = 1, math.min(#list, max or #list) do parts[#parts + 1] = f and f(list[i]) or list[i] end
  if max and #list > max then parts[#parts + 1] = "..." end
  return table.concat(parts, ", ")
end

function G.Summary(d)
  local parts = {}
  if #d.joined > 0 then parts[#parts + 1] = string.format("%d joined (%s)", #d.joined, names(d.joined, nil, 3)) end
  if #d.left > 0 then parts[#parts + 1] = string.format("%d left (%s)", #d.left, names(d.left, nil, 3)) end
  if #d.up > 0 then parts[#parts + 1] = string.format("%d promoted", #d.up) end
  if #d.down > 0 then parts[#parts + 1] = string.format("%d demoted", #d.down) end
  if #d.levels > 0 then
    local dings = 0
    for _, e in ipairs(d.levels) do if e.to == 60 then dings = dings + 1 end end
    parts[#parts + 1] = string.format("%d levelled up%s", #d.levels, dings > 0 and string.format(" (%d reached 60)", dings) or "")
  end
  if #parts == 0 then return nil end
  return "Since your last visit: " .. table.concat(parts, ", ") .. ". /gnews for details."
end

function G.Key()
  local guild = GetGuildInfo and str(GetGuildInfo("player"))
  local me = str(UnitName("player"))
  if not guild or not me then return nil end
  return (GetRealmName and str(GetRealmName()) or "?") .. "/" .. me .. "/" .. guild
end

function G.Update()
  if done then return nil end
  local key = G.Key()
  if not key then return nil end
  local roster = G.Read()
  if not roster then return nil end
  done = true
  local old = G.db.rosters[key]
  G.db.rosters[key] = roster
  if not old then return nil end
  local d = G.Compare(old, roster)
  d.t = time()
  -- a /reload or a quick relog with nothing new keeps the news from the last real change
  if not G.Summary(d) and G.db.news[key] then return d end
  G.db.news[key] = d
  local s = G.Summary(d)
  if s and G.db.notify and not G.IsPaused() then queue[#queue + 1] = s end
  G.Flush()
  return d
end

function G.Flush()
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  return k
end

function G.Ago(t)
  local s = math.max(0, time() - (t or time()))
  if s < 120 then return "just now" end
  if s < 7200 then return math.floor(s / 60) .. " minutes ago" end
  if s < 172800 then return math.floor(s / 3600) .. " hours ago" end
  return math.floor(s / 86400) .. " days ago"
end

local function help()
  print_("/gnews  what changed in the guild  ·  /gnews notify on|off")
  print_("/gnews off  pauses Guildwise on this character (the roster is still compared quietly)  ·  /gnews on  resumes it")
end

function G.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if type(GuildwiseCharDB) ~= "table" then GuildwiseCharDB = {} end
  if cmd == "off" or cmd == "pause" then
    GuildwiseCharDB.paused = true; queue = {}; print_("Paused on this character. /gnews on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    GuildwiseCharDB.paused = nil; print_("On again for this character.")
  elseif cmd == "" and G.IsPaused() then print_("paused – /gnews on to resume (/gnews list still shows the news)")
  elseif cmd == "help" then help()
  elseif cmd == "notify" then G.db.notify = arg ~= "off"; print_("Login summary " .. (G.db.notify and "on" or "off"))
  elseif cmd == "" or cmd == "list" then
    local key = G.Key()
    local d = key and G.db.news[key]
    if not key then print_("You are not in a guild."); return end
    if not d then print_("Nothing to compare yet; Guildwise remembers the roster from now on."); return end
    if not G.Summary(d) then print_("No changes since your previous visit."); return end
    print_("Changes found " .. G.Ago(d.t) .. ":")
    if #d.joined > 0 then print_("Joined: " .. names(d.joined)) end
    if #d.left > 0 then print_("Left: " .. names(d.left)) end
    if #d.up > 0 then print_("Promoted: " .. names(d.up, function(e) return e.name .. " (" .. (e.rank or "?") .. ")" end)) end
    if #d.down > 0 then print_("Demoted: " .. names(d.down, function(e) return e.name .. " (" .. (e.rank or "?") .. ")" end)) end
    if #d.levels > 0 then print_("Levels: " .. names(d.levels, function(e) return string.format("%s %d->%d", e.name, e.from or 0, e.to or 0) end)) end
  else help() end
end

-- At logout the roster you saw this session becomes the one the next login compares with, so changes you
-- were online for are not reported again as "since your last visit". A failed or partial read keeps the old one.
function G.SaveOnLogout()
  if not done or not G.db then return false end
  local key = G.Key()
  if not key then return false end
  local roster = G.Read()
  if not roster then return false end
  G.db.rosters[key] = roster
  return true
end

function G.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then G.Init()
  elseif e == "GUILD_ROSTER_UPDATE" then G.Update()
  elseif e == "PLAYER_REGEN_ENABLED" then G.Flush()
  elseif e == "PLAYER_LOGOUT" then pcall(G.SaveOnLogout)
  end
end

-- SavedVariables can be old or hand-edited: keep only well-formed entries, in fresh tables.
local function cleanNames(list, isEntry)
  local out = {}
  if type(list) ~= "table" then return out end
  for _, v in ipairs(list) do
    if #out >= 2000 then break end
    if isEntry then
      if type(v) == "table" and type(v.name) == "string" then
        out[#out + 1] = { name = v.name, rank = type(v.rank) == "string" and v.rank or nil,
          from = type(v.from) == "number" and v.from or nil, to = type(v.to) == "number" and v.to or nil }
      end
    elseif type(v) == "string" then out[#out + 1] = v end
  end
  return out
end
function G.Clean(db)
  local out = { notify = true, rosters = {}, news = {} }
  if type(db) ~= "table" then return out end
  out.notify = db.notify ~= false
  if type(db.rosters) == "table" then
    for key, r in pairs(db.rosters) do
      if type(key) == "string" and type(r) == "table" then
        local roster = {}
        for name, m in pairs(r) do
          if type(name) == "string" and type(m) == "table" then
            roster[name] = { r = type(m.r) == "string" and m.r or nil, ri = type(m.ri) == "number" and m.ri or nil,
              l = type(m.l) == "number" and m.l or nil }
          end
        end
        out.rosters[key] = roster
      end
    end
  end
  if type(db.news) == "table" then
    for key, d in pairs(db.news) do
      if type(key) == "string" and type(d) == "table" then
        out.news[key] = { joined = cleanNames(d.joined), left = cleanNames(d.left), up = cleanNames(d.up, true),
          down = cleanNames(d.down, true), levels = cleanNames(d.levels, true), t = type(d.t) == "number" and d.t or nil }
      end
    end
  end
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function G.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= G.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "GUILDWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function G.Init()
  GuildwiseDB = G.Clean(GuildwiseDB)
  G.db = GuildwiseDB
  GuildwiseCharDB = type(GuildwiseCharDB) == "table" and GuildwiseCharDB or {}
  G.frame:RegisterEvent("GUILD_ROSTER_UPDATE"); G.frame:RegisterEvent("PLAYER_REGEN_ENABLED"); G.frame:RegisterEvent("PLAYER_LOGOUT")
  -- /guildwise always; the short /gnews only when nothing else uses it
  SLASH_GUILDWISE1 = "/guildwise"
  if SLASH_GUILDWISE2 == "/gnews" or G.SlashFree("/gnews") then SLASH_GUILDWISE2 = "/gnews" else SLASH_GUILDWISE2 = nil end
  SlashCmdList.GUILDWISE = G.Slash
  if IsInGuild and IsInGuild() then
    if C_GuildInfo and C_GuildInfo.GuildRoster then C_GuildInfo.GuildRoster() elseif GuildRoster then GuildRoster() end
  end
end

G.frame = CreateFrame("Frame")
G.frame:RegisterEvent("PLAYER_LOGIN")
G.frame:SetScript("OnEvent", G.OnEvent)
