-- Lfgwise: tell me when someone looks for a group for my dungeon.
-- Pick the dungeons you want ("/lfg add sm", "/lfg add brd"). When a message in a public channel (LookingForGroup,
-- General, Trade, World...) names one of them together with an LFG word (LFM, LFG, LF1M, need...), Lfgwise repeats it
-- in your chat, highlighted, with the sender's name as a link: click it to whisper. Each sender is shown once in two
-- minutes. In combat the lines wait until the fight is over. Nothing is sent for you.
-- /lfw off pauses it on this character, /lfw sound off keeps it silent.
-- The Forever client hides some chat payloads ("secret" values); those messages are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Lfgwise = {}
local L = Lfgwise
L.VERSION = "0.1.2"
L.CMD = "/lfw"   -- the command shown in help; /lfgwise when another addon already owns /lfw

-- Is a slash command free (not used by the game or another addon)?
function L.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.LFGWISE then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "LFGWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /lfgwise always; the short /lfw only when nothing else uses it
function L.RegisterSlash()
  SLASH_LFGWISE1 = "/lfgwise"
  if L.SlashFree("/lfw") then SLASH_LFGWISE2 = "/lfw"; L.CMD = "/lfw" else SLASH_LFGWISE2 = nil; L.CMD = "/lfgwise" end
end
L.QUIET = 120

-- key = { display name, aliases (lower case) }
L.DUNGEONS = {
  rfc = { "Ragefire Chasm", { "rfc", "ragefire" } }, wc = { "Wailing Caverns", { "wc", "wailing" } },
  vc = { "Deadmines", { "vc", "deadmines", "deadmine" } }, sfk = { "Shadowfang Keep", { "sfk", "shadowfang" } },
  bfd = { "Blackfathom Deeps", { "bfd", "blackfathom" } }, stocks = { "The Stockade", { "stocks", "stockade", "stockades" } },
  gnomer = { "Gnomeregan", { "gnomer", "gnomeregan", "gnome" } }, rfk = { "Razorfen Kraul", { "rfk", "kraul" } },
  sm = { "Scarlet Monastery", { "sm", "scarlet", "gy", "lib", "library", "arm", "armory", "armoury", "cath", "cathedral" } },
  rfd = { "Razorfen Downs", { "rfd", "downs" } }, ulda = { "Uldaman", { "ulda", "uld", "uldaman" } },
  zf = { "Zul'Farrak", { "zf", "zul'farrak", "zulfarrak", "farrak" } }, mara = { "Maraudon", { "mara", "maraudon" } },
  st = { "Sunken Temple", { "st", "sunken", "temple" } }, brd = { "Blackrock Depths", { "brd", "depths", "emp", "arena" } },
  lbrs = { "Lower Blackrock Spire", { "lbrs" } }, ubrs = { "Upper Blackrock Spire", { "ubrs" } },
  dme = { "Dire Maul", { "dme", "dmw", "dmn", "dire maul", "diremaul", "tribute" } },
  scholo = { "Scholomance", { "scholo", "scholomance", "scholo" } }, strat = { "Stratholme", { "strat", "stratholme", "strath", "ud strat", "live strat" } },
  ony = { "Onyxia's Lair", { "ony", "onyxia" } }, mc = { "Molten Core", { "mc", "molten core" } },
  zg = { "Zul'Gurub", { "zg", "zul'gurub", "zulgurub" } },
}
L.LFG = { "lfm", "lfg", "lf", "lf1m", "lf2m", "lf3m", "lf4m", "need", "needs", "looking for", "lf%d+m", "lfw" }

local defaults = { watch = {}, on = true, sound = true }
local seen = {}
local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff60c0ffLfgwise|r " .. msg) end
L.print = print_
-- Paused on this character (/lfw off), or switched off for every character by an older version.
local function paused() return (LfgwiseCharDB and LfgwiseCharDB.paused) or (L.db and not L.db.on) or false end
L.IsPaused = paused

local function word(text, w) return text:find("%f[%w']" .. w .. "%f[^%w']") ~= nil end

function L.IsLfg(text)
  for _, w in ipairs(L.LFG) do if word(text, w) then return true end end
  return false
end

-- Watched dungeon keys a message names.
function L.Match(msg)
  local text = " " .. msg:lower() .. " "
  if not L.IsLfg(text) then return nil end
  local hits = {}
  for key in pairs(L.db.watch) do
    local d = L.DUNGEONS[key]
    if d then
      for _, a in ipairs(d[2]) do
        if word(text, a:gsub("'", "%%'")) then hits[#hits + 1] = d[1]; break end
      end
    end
  end
  table.sort(hits)
  return #hits > 0 and hits or nil
end

local function strip(n) return n and (n:match("^([^%-]+)") or n) end

function L.Hear(msg, sender, channel)
  if paused() or not next(L.db.watch) then return nil end
  local name = strip(sender)
  if not name or name == UnitName("player") then return nil end
  local hits = L.Match(msg or "")
  if not hits then return nil end
  local now = GetTime()
  if seen[name] and now - seen[name] < L.QUIET then return nil end
  seen[name] = now
  local chan = channel and channel:match("^%d+%.%s*(.-)%s*$") or channel or "?"
  queue[#queue + 1] = string.format("|cffffd060%s|r  [%s] |Hplayer:%s|h[%s]|h: %s", table.concat(hits, ", "), chan, sender, name, msg)
  while #queue > 5 do table.remove(queue, 1) end
  L.Flush()
  return hits
end

function L.Flush()
  if paused() then queue = {}; return 0 end
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  if L.db.sound and PlaySound then PlaySound((SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081) end
  return k
end

-- Finds a dungeon key from what the user typed: a key or any alias.
function L.Find(s)
  s = (s or ""):lower()
  if L.DUNGEONS[s] then return s end
  for key, d in pairs(L.DUNGEONS) do
    if d[1]:lower() == s then return key end
    for _, a in ipairs(d[2]) do if a == s then return key end end
  end
end

local function watching()
  local out = {}
  for key in pairs(L.db.watch) do if L.DUNGEONS[key] then out[#out + 1] = L.DUNGEONS[key][1] end end
  table.sort(out)
  return out
end

local function help()
  print_(L.CMD .. " add <dungeon>  ·  " .. L.CMD .. " remove <dungeon>  ·  " .. L.CMD .. " (list)  ·  " .. L.CMD .. " clear  ·  " .. L.CMD .. " dungeons")
  print_(L.CMD .. " off | on  pause or resume on this character  ·  " .. L.CMD .. " sound on|off  the alert sound")
end

function L.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "add" or cmd == "remove" then
    local key = L.Find(arg)
    if not key then print_("Unknown dungeon \"" .. arg .. "\". " .. L.CMD .. " dungeons lists them."); return end
    L.db.watch[key] = cmd == "add" or nil
    print_((cmd == "add" and "Watching " or "No longer watching ") .. L.DUNGEONS[key][1] .. ".")
  elseif cmd == "clear" then L.db.watch = {}; print_("Watching nothing.")
  elseif cmd == "off" or cmd == "pause" then
    LfgwiseCharDB.paused = true; queue = {}
    print_("paused on this character. " .. L.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    LfgwiseCharDB.paused = nil; L.db.on = true
    print_("on again.")
  elseif cmd == "sound" then
    if arg == "on" or arg == "off" then L.db.sound = arg == "on" else L.db.sound = not L.db.sound end
    print_("Alert sound " .. (L.db.sound and "on." or "off."))
  elseif cmd == "" and paused() then print_("paused – " .. L.CMD .. " on to resume")
  elseif cmd == "dungeons" then
    local keys = {}
    for k in pairs(L.DUNGEONS) do keys[#keys + 1] = k end
    table.sort(keys)
    print_("Dungeons: " .. table.concat(keys, ", "))
  elseif cmd == "" or cmd == "list" then
    local w = watching()
    print_(#w == 0 and "Watching nothing. Try " .. L.CMD .. " add sm." or ("Watching: " .. table.concat(w, ", ") .. (paused() and " (paused)" or "")))
  else help() end
end

function L.OnEvent(_, e, msg, sender, _, channel)
  if e == "CHAT_MSG_CHANNEL" and hasSecret(msg, sender, channel) then return end
  if e == "PLAYER_LOGIN" then L.Init()
  elseif e == "CHAT_MSG_CHANNEL" then L.Hear(msg, sender, channel)
  elseif e == "PLAYER_REGEN_ENABLED" then L.Flush()
  end
end

function L.Init()
  LfgwiseDB = LfgwiseDB or {}
  for k, v in pairs(defaults) do if LfgwiseDB[k] == nil then LfgwiseDB[k] = (type(v) == "table") and {} or v end end
  L.db = LfgwiseDB
  LfgwiseCharDB = LfgwiseCharDB or {}
  L.frame:RegisterEvent("CHAT_MSG_CHANNEL"); L.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  L.RegisterSlash()
  SlashCmdList.LFGWISE = L.Slash
end

L.frame = CreateFrame("Frame")
L.frame:RegisterEvent("PLAYER_LOGIN")
L.frame:SetScript("OnEvent", L.OnEvent)
