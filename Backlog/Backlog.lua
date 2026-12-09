-- Backlog: whispers you missed while away or fighting.
-- Whispers that arrive while you are AFK or in combat are put aside. When you are back (no longer AFK, or the fight is
-- over) one line tells you how many came in and from whom; /backlog shows them with the time. Nothing is answered or
-- sent for you. Per character, the last 50 are kept.
Backlog = {}
local B = Backlog
B.VERSION = "0.1.2"
B.MAX = 50

local defaults = { notify = true, chars = {} }

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffff80ffBacklog|r " .. msg) end
B.print = print_

local function away() return (UnitIsAFK and UnitIsAFK("player")) or (InCombatLockdown and InCombatLockdown()) end
B.Away = away

function B.List() return B.char.list end

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end

-- Paused on this character (/backlog off): whispers are not put aside and no back message is shown.
function B.IsPaused() return B.char and B.char.paused == true end

function B.OnWhisper(msg, sender)
  if not B.char or B.IsPaused() or not away() then return false end
  -- in combat the game can hide whisper text or sender (secret values): note that one came in, without the hidden parts
  if secret(sender) then sender = "?" end
  if secret(msg) then msg = "(hidden by the game in combat)" end
  if type(sender) ~= "string" or sender == "" then return false end
  if type(msg) ~= "string" then msg = "" end
  local why = (UnitIsAFK and UnitIsAFK("player")) and "afk" or "combat"
  table.insert(B.char.list, { from = sender, text = msg or "", t = time(), why = why, new = true })
  while #B.char.list > B.MAX do table.remove(B.char.list, 1) end
  return true
end

function B.Unread()
  local out = {}
  for _, w in ipairs(B.char.list) do if w.new then out[#out + 1] = w end end
  return out
end

local function short(name) return (name:gsub("%-.*$", "")) end

-- Back from AFK or combat: one line with the senders.
function B.Back()
  if not B.db or B.IsPaused() or away() or not B.db.notify then return 0 end
  local unread = B.Unread()
  local fresh = {}
  for _, w in ipairs(unread) do if not w.told then fresh[#fresh + 1] = w; w.told = true end end
  if #fresh == 0 then return 0 end
  local count, order = {}, {}
  for _, w in ipairs(fresh) do
    if not count[w.from] then count[w.from] = 0; order[#order + 1] = w.from end
    count[w.from] = count[w.from] + 1
  end
  local parts = {}
  for _, who in ipairs(order) do parts[#parts + 1] = count[who] > 1 and string.format("%s (%d)", short(who), count[who]) or short(who) end
  print_(string.format("%d whisper%s while you were away: |cffffffff%s|r. /backlog to read.", #fresh, #fresh == 1 and "" or "s", table.concat(parts, ", ")))
  return #fresh
end

local function show(w)
  print_(string.format("   %s |cffff80ff[%s]|r%s: %s", date("%H:%M", w.t), short(w.from), w.why == "combat" and " (in combat)" or "", w.text))
end

local function help()
  print_("/backlog  unread whispers  ·  /backlog all  the last 20  ·  /backlog clear  ·  /backlog notify on|off")
  print_("/backlog off|on  pause or resume on this character (while paused, whispers are not put aside)")
end

function B.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then B.char.paused = true; print_("paused on this character; /backlog on to resume.")
  elseif cmd == "on" or cmd == "resume" then B.char.paused = nil; print_("on: whispers while you are away or fighting are put aside again.")
  elseif cmd == "" and B.IsPaused() then print_("paused – /backlog on to resume")
  elseif cmd == "notify" then B.db.notify = arg ~= "off"; print_("Back message " .. (B.db.notify and "on" or "off"))
  elseif cmd == "clear" then B.char.list = {}; print_("Cleared.")
  elseif cmd == "all" then
    local l = B.char.list
    if #l == 0 then print_("No whispers saved."); return end
    for i = math.max(1, #l - 19), #l do show(l[i]); l[i].new = nil end
  elseif cmd == "" then
    local unread = B.Unread()
    if #unread == 0 then print_("No unread whispers. /backlog all shows older ones."); return end
    for _, w in ipairs(unread) do show(w); w.new = nil end
  else help() end
end

function B.OnEvent(_, e, a1, a2)
  if e == "PLAYER_LOGIN" then B.Init()
  elseif e == "CHAT_MSG_WHISPER" then B.OnWhisper(a1, a2)
  elseif e == "PLAYER_REGEN_ENABLED" then B.Back()
  elseif e == "PLAYER_FLAGS_CHANGED" then if not secret(a1) and a1 == "player" then B.Back() end
  end
end

function B.Init()
  BacklogDB = BacklogDB or {}
  for k, v in pairs(defaults) do if BacklogDB[k] == nil then BacklogDB[k] = (type(v) == "table") and {} or v end end
  B.db = BacklogDB
  local key = (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?")
  B.db.chars[key] = B.db.chars[key] or { list = {} }
  B.char = B.db.chars[key]
  SLASH_BACKLOG1 = "/backlog"; SLASH_BACKLOG2 = "/missed"
  SlashCmdList.BACKLOG = B.Slash
end

B.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "CHAT_MSG_WHISPER", "PLAYER_REGEN_ENABLED", "PLAYER_FLAGS_CHANGED" }) do B.frame:RegisterEvent(e) end
B.frame:SetScript("OnEvent", B.OnEvent)
