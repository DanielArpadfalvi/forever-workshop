-- Pugbook: have I grouped with this player before?
-- Every group you are in is remembered for each member: when, and which instances you entered together. Add your own
-- note ("great tank", "left after first wipe"). When someone you met joins again, Pugbook tells only you, out of
-- combat, and their tooltip shows the history. Nothing is sent to anyone. Account-wide.
Pugbook = {}
local B = Pugbook
B.VERSION = "0.1.1"
B.MAX_PLACES = 6
B.SESSION_GAP = 900   -- a /reload or a short relog in the same group keeps the group session (no double count, no repeat greeting)

local defaults = { greet = true, players = {} }
local group = nil        -- current group session: { id, members = { name = true } }
local pendingGreet = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff9fd0a0Pugbook|r " .. msg) end
B.print = print_

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

local function fullName(unit)
  local name, realm = UnitName(unit)
  if secret(name) or type(name) ~= "string" or name == "" or name == UNKNOWNOBJECT or name == "Unknown" then return nil end
  if secret(realm) then realm = nil end
  if realm and realm ~= "" then return name .. "-" .. realm end
  return name
end
B.FullName = fullName

function B.Units()
  local out = {}
  if IsInRaid and IsInRaid() then
    for i = 1, GetNumGroupMembers() do out[#out + 1] = "raid" .. i end
  else
    for i = 1, GetNumSubgroupMembers and GetNumSubgroupMembers() or 4 do out[#out + 1] = "party" .. i end
  end
  return out
end

function B.Ago(sec)
  if sec < 3600 then return "earlier today" end
  local d = math.floor(sec / 86400)
  if d < 1 then return "today" elseif d == 1 then return "yesterday" end
  return d .. " days ago"
end

function B.Summary(p, now)
  now = now or time()
  local parts = { string.format("grouped %dx", p.groups) }
  local last = p.places[#p.places]
  if last then parts[#parts + 1] = "last " .. last.zone .. " " .. B.Ago(now - last.t)
  elseif p.last then parts[#parts + 1] = "last " .. B.Ago(now - p.last) end
  local s = table.concat(parts, ", ")
  if p.note then s = s .. ' · "' .. p.note .. '"' end
  return s
end

-- Look at the roster: start or end a group session, add new members.
function B.Roster()
  local inGroup = IsInGroup and IsInGroup()
  if not inGroup then group = nil; B.db.session = nil; return 0 end
  local now = time()
  if not group then group = { members = {} } end
  group.seen = now
  B.db.session = group
  local added = 0
  local me = UnitName("player")
  for _, unit in ipairs(B.Units()) do
    local name = UnitExists(unit) and fullName(unit)
    if name and name ~= me and not group.members[name] then
      group.members[name] = true
      local p = B.db.players[name]
      local metBefore = p ~= nil
      if not p then p = { groups = 0, places = {} }; B.db.players[name] = p end
      if metBefore and B.db.greet then pendingGreet[name] = true end
      p.prevLast = p.last
      p.groups, p.last = p.groups + 1, now
      local _, class = UnitClass(unit)
      local level = UnitLevel(unit)
      if secret(class) then class = nil end
      if secret(level) or type(level) ~= "number" or level <= 0 then level = nil end
      p.class, p.level = class or p.class, level or p.level
      added = added + 1
    end
  end
  B.Greet()
  return added
end

-- Tell only you about members you met before; never in combat.
function B.Greet()
  if InCombatLockdown and InCombatLockdown() then return end
  for name in pairs(pendingGreet) do
    local p = B.db.players[name]
    pendingGreet[name] = nil
    if p then
      local prev = { groups = p.groups - 1, places = p.places, note = p.note, last = p.prevLast }
      print_(string.format("Met before: |cffffffff%s|r (%s)", name, B.Summary(prev)))
    end
  end
end

-- Entering an instance: add it to every member still in the group (not to those who already left).
function B.EnterZone()
  if not group then return end
  local inInstance, kind = IsInInstance()
  if not inInstance or (kind ~= "party" and kind ~= "raid") then return end
  local zone = GetRealZoneText and GetRealZoneText() or GetZoneText()
  if secret(zone) or type(zone) ~= "string" or zone == "" then return end
  local now = time()
  local here = {}
  for _, unit in ipairs(B.Units()) do
    local name = UnitExists(unit) and fullName(unit)
    if name and group.members[name] then here[name] = true end
  end
  for name in pairs(here) do
    local p = B.db.players[name]
    if p then
      local last = p.places[#p.places]
      if not (last and last.zone == zone and now - last.t < 4 * 3600) then
        table.insert(p.places, { zone = zone, t = now })
        while #p.places > B.MAX_PLACES do table.remove(p.places, 1) end
      end
    end
  end
end

function B.Find(text)
  text = (text or ""):match("^%s*(.-)%s*$"):lower()
  if text == "" then return nil end
  for name in pairs(B.db.players) do if name:lower() == text then return name end end
  for name in pairs(B.db.players) do if name:lower():find(text, 1, true) == 1 then return name end end
end

function B.TooltipUnit(tt)
  if not B.db or not tt or not tt.GetUnit then return end
  local okU, _, unit = pcall(tt.GetUnit, tt)
  if not okU or not unit or secret(unit) or not UnitIsPlayer(unit) then return end
  local name = fullName(unit)
  local p = name and B.db.players[name]
  if p then tt:AddLine("Pugbook: " .. B.Summary(p), 0.62, 0.82, 0.63) end
end

local function help() print_("/pugbook  recent players  ·  /pugbook <name>  history  ·  /pugbook note <name> <text>  ·  /pugbook greet on|off  ·  /pugbook forget <name>") end

function B.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  local lc = cmd:lower()
  if lc == "help" then help()
  elseif lc == "greet" then B.db.greet = rest:lower() ~= "off"; print_("Join messages " .. (B.db.greet and "on" or "off"))
  elseif lc == "note" then
    local who, note = rest:match("^(%S+)%s*(.-)$")
    local name = who and B.Find(who)
    if not name then print_("No player called \"" .. tostring(who) .. "\" in your book."); return end
    B.db.players[name].note = note ~= "" and note or nil
    print_(note ~= "" and ("Note for " .. name .. " saved.") or ("Note for " .. name .. " removed."))
  elseif lc == "forget" then
    local name = B.Find(rest)
    if rest == "" then print_("Whom? /pugbook forget <name>"); return end
    if name then B.db.players[name] = nil; print_("Forgot " .. name .. ".") else print_("Not in your book: " .. rest) end
  elseif text == "" then
    local list = {}
    for name, p in pairs(B.db.players) do list[#list + 1] = { name = name, p = p } end
    if #list == 0 then print_("Nobody yet. Players are added when you group with them."); return end
    table.sort(list, function(a, b) return (a.p.last or 0) > (b.p.last or 0) end)
    print_(string.format("%d players in your book, latest first:", #list))
    for i, e in ipairs(list) do
      if i > 10 then break end
      print_(string.format("   %s: %s", e.name, B.Summary(e.p)))
    end
  else
    local name = B.Find(text)
    if not name then print_("No player called \"" .. text .. "\" in your book."); return end
    local p = B.db.players[name]
    print_(string.format("|cffffffff%s|r (%s %s): %s", name, p.class or "?", p.level or "?", B.Summary(p)))
    for i = #p.places, 1, -1 do print_(string.format("   %s, %s", p.places[i].zone, B.Ago(time() - p.places[i].t))) end
  end
end

function B.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then B.Init()
  elseif e == "GROUP_ROSTER_UPDATE" then B.Roster()
  elseif e == "PLAYER_ENTERING_WORLD" or e == "ZONE_CHANGED_NEW_AREA" then B.Roster(); B.EnterZone()
  elseif e == "PLAYER_REGEN_ENABLED" then B.Greet()
  elseif e == "PLAYER_LOGOUT" then if group then group.seen = time() end
  end
end

function B.Init()
  PugbookDB = PugbookDB or {}
  for k, v in pairs(defaults) do if PugbookDB[k] == nil then PugbookDB[k] = (type(v) == "table") and {} or v end end
  B.db = PugbookDB
  -- a group session from just before a /reload goes on
  local s = B.db.session
  if type(s) == "table" and type(s.members) == "table" and time() - (s.seen or 0) <= B.SESSION_GAP then group = s
  else B.db.session = nil end
  -- the Forever client (12.x) has no OnTooltipSetUnit; it uses TooltipDataProcessor
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tt) if tt == GameTooltip then B.TooltipUnit(tt) end end)
  elseif GameTooltip and GameTooltip.HookScript then
    pcall(GameTooltip.HookScript, GameTooltip, "OnTooltipSetUnit", B.TooltipUnit)
  end
  SLASH_PUGBOOK1 = "/pugbook"; SLASH_PUGBOOK2 = "/pbook"
  SlashCmdList.PUGBOOK = B.Slash
end

B.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "ZONE_CHANGED_NEW_AREA", "PLAYER_REGEN_ENABLED", "PLAYER_LOGOUT" }) do B.frame:RegisterEvent(e) end
B.frame:SetScript("OnEvent", B.OnEvent)
