-- Voicebox: hear chat read aloud in a voice that fits each character's race and gender.
-- Uses the game's own text-to-speech (C_VoiceChat.SpeakText) and the voices installed on your
-- computer. Male and female voices are told apart by name; each race gets its own voice (when
-- you have several) and its own speed: gnomes chatter fast, tauren take their time.

local VB = {}
_G.Voicebox = VB
VB.VERSION = "0.1.1"

local DEFAULTS = {
  enabled = true, self = true, combat = false, volume = 100, rate = 0, maxLen = 200,
  channels = { SAY = true, YELL = true, PARTY = true, RAID = false, GUILD = false, WHISPER = false, EMOTE = true, INSTANCE = false },
  map = {},     -- ["Dwarf-female"] = voiceID chosen by you
  muted = {},   -- [name] = true
}
local db

-- Race character: speed (-10..10) and, as a tie-breaker, which voice it prefers.
VB.RACES = {
  Human = 0, Dwarf = -1, NightElf = -1, Gnome = 3, Draenei = -1, Worgen = -2,
  Orc = -2, Scourge = -1, Tauren = -3, Troll = 0, BloodElf = 1, Goblin = 2, Pandaren = -1,
}
local RACE_NAMES = { nightelf = "NightElf", undead = "Scourge", scourge = "Scourge", bloodelf = "BloodElf" }

local EVENTS = {
  CHAT_MSG_SAY = "SAY", CHAT_MSG_YELL = "YELL", CHAT_MSG_PARTY = "PARTY", CHAT_MSG_PARTY_LEADER = "PARTY",
  CHAT_MSG_RAID = "RAID", CHAT_MSG_RAID_LEADER = "RAID", CHAT_MSG_GUILD = "GUILD", CHAT_MSG_WHISPER = "WHISPER",
  CHAT_MSG_EMOTE = "EMOTE", CHAT_MSG_INSTANCE_CHAT = "INSTANCE", CHAT_MSG_INSTANCE_CHAT_LEADER = "INSTANCE",
}

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc9a7ffVoicebox:|r " .. msg) end

-- Voices -------------------------------------------------------------------------------------
local FEMALE = { "zira", "hazel", "susan", "aria", "jenny", "eva", "linda", "heera", "catherine", "hedda", "helena",
  "julie", "hortense", "elsa", "paulina", "sabina", "female", "woman", "samantha", "karen", "moira", "tessa", "fiona" }
local MALE = { "david", "mark", "george", "james", "guy", "ryan", "richard", "sean", "ravi", "stefan", "pablo",
  "paul", "cosimo", "male", "man", "daniel", "alex", "fred", "thomas", "oliver" }

function VB.Gender(name)
  local n = (name or ""):lower()
  for _, k in ipairs(FEMALE) do if n:find(k, 1, true) then return "female" end end
  for _, k in ipairs(MALE) do if n:find(k, 1, true) then return "male" end end
  return nil
end

function VB.Voices()
  local list = (C_VoiceChat and C_VoiceChat.GetTtsVoices and C_VoiceChat.GetTtsVoices()) or {}
  local out = { male = {}, female = {}, all = list }
  for _, v in ipairs(list) do
    local g = VB.Gender(v.name)
    if g then table.insert(out[g], v) end
  end
  -- unknown names still count: fill an empty side from the rest
  for _, g in ipairs({ "male", "female" }) do
    if #out[g] == 0 then for _, v in ipairs(list) do out[g][#out[g] + 1] = v end end
  end
  return out
end

local function raceIndex(race)
  local h = 0
  for i = 1, #race do h = (h * 31 + race:byte(i)) % 9973 end
  return h
end

-- voiceID and rate for a race + gender ("male"/"female")
function VB.VoiceFor(race, gender)
  race = race or "Human"; gender = gender or "male"
  local rate = (VB.RACES[race] or 0) + (db and db.rate or 0)
  local override = db and db.map[race .. "-" .. gender]
  if override then return override, rate end
  local voices = VB.Voices()[gender]
  if #voices == 0 then return nil, rate end
  return voices[(raceIndex(race) % #voices) + 1].voiceID, rate
end

-- Text clean-up ---------------------------------------------------------------------------------
-- Letters may repeat twice, punctuation once ("sooooo!!!" -> "soo!").
function VB.Collapse(t)
  local out, last, run = {}, nil, 0
  for i = 1, #t do
    local ch = t:sub(i, i)
    if ch == last then run = run + 1 else last, run = ch, 1 end
    local limit = ch:match("%a") and 2 or (ch:match("[!%?%.]") and 1 or 99)
    if run <= limit then out[#out + 1] = ch end
  end
  return table.concat(out)
end

local ICONS ={ star = "", circle = "", diamond = "", triangle = "", moon = "", square = "", cross = "", x = "", skull = "", rt1 = "", rt8 = "" }
function VB.Clean(text)
  local t = text or ""
  t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  t = t:gsub("|H.-|h%[?(.-)%]?|h", "%1")          -- item / spell links -> their name
  t = t:gsub("|T.-|t", ""):gsub("|A.-|a", "")       -- textures
  t = t:gsub("{(%w+)}", function(k) return ICONS[k:lower()] or ("{" .. k .. "}") end)
  t = t:gsub("https?://%S+", "a link"):gsub("www%.%S+", "a link")
  t = VB.Collapse(t)                                -- "loooool!!!" -> "lool!"
  t = t:gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
  return t
end

-- Speaking ----------------------------------------------------------------------------------------
local queue = {}
local nextAt = 0
VB.queue = queue
local MIN_GAP = 1.0   -- each SpeakText call can hitch the client a little, so keep them apart
local MAX_QUEUE = 4

function VB.Speak(text, voiceID, rate, loud)
  if not (C_VoiceChat and C_VoiceChat.SpeakText) or not voiceID then return false end
  local volume = math.min(100, (db and db.volume or 100) + (loud and 15 or 0))
  rate = math.max(-10, math.min(10, rate or 0))
  if db and db.legacy then
    local dest = Enum and Enum.VoiceTtsDestination and Enum.VoiceTtsDestination.LocalPlayback or 1
    C_VoiceChat.SpeakText(voiceID, text, dest, rate, volume)
  else
    C_VoiceChat.SpeakText(voiceID, text, rate, volume, false)
  end
  return true
end

function VB.Pump()
  if #queue == 0 or GetTime() < nextAt then return end
  if not db.combat and InCombatLockdown and InCombatLockdown() then return end
  local item = table.remove(queue, 1)
  if VB.Speak(item.text, item.voice, item.rate, item.loud) then nextAt = GetTime() + MIN_GAP end
end

local function isSecret(v) return issecretvalue and issecretvalue(v) end

-- Who said it: race and gender from the sender's GUID (works for anyone in chat range).
function VB.Speaker(guid, name)
  if guid and not isSecret(guid) and GetPlayerInfoByGUID then
    local _, _, _, race, sex = GetPlayerInfoByGUID(guid)
    if race then return race, (sex == 3) and "female" or "male" end
  end
  if name and UnitName("player") == name then
    local _, race = UnitRace("player")
    return race, (UnitSex and UnitSex("player") == 3) and "female" or "male"
  end
  return "Human", "male"
end

function VB.OnChat(kind, text, sender, guid)
  if not db.enabled or not db.channels[kind] then return end
  if isSecret(text) or isSecret(sender) then return end   -- Forever hides some chat in combat
  if not db.combat and InCombatLockdown and InCombatLockdown() then return end
  local me = guid and UnitGUID("player") == guid
  if me and not db.self then return end
  local short = sender and sender:match("^[^-]+") or sender
  if short and db.muted[short:lower()] then return end
  local clean = VB.Clean(text)
  if clean == "" then return end
  if kind == "EMOTE" then clean = (short or "") .. " " .. clean end
  if #clean > db.maxLen then clean = clean:sub(1, db.maxLen) .. "..." end
  local race, gender = VB.Speaker(guid, short)
  local voice, rate = VB.VoiceFor(race, gender)
  if not voice then return end
  if #queue >= MAX_QUEUE then table.remove(queue, 1) end   -- drop the oldest, never fall behind
  queue[#queue + 1] = { text = clean, voice = voice, rate = rate + (kind == "YELL" and 1 or 0), loud = (kind == "YELL") }
  VB.Pump()
end

-- Events ---------------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
for e in pairs(EVENTS) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= "Voicebox" then return end
    VoiceboxDB = VoiceboxDB or {}
    db = VoiceboxDB
    for k, v in pairs(DEFAULTS) do
      if db[k] == nil then
        if type(v) == "table" then db[k] = {}; for a, b in pairs(v) do db[k][a] = b end else db[k] = v end
      end
    end
    if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(0.25, VB.Pump) end
    return
  end
  if not db then return end
  local text, sender = ...
  local guid = select(12, ...)
  VB.OnChat(EVENTS[event], text, sender, guid)
end)

-- Slash commands -----------------------------------------------------------------------------------
local function normRace(r)
  if not r or r == "" then return nil end
  local k = r:lower():gsub("[%s_%-]", "")
  if RACE_NAMES[k] then return RACE_NAMES[k] end
  for name in pairs(VB.RACES) do if name:lower() == k then return name end end
  return nil
end

SLASH_VOICEBOX1 = "/vb"
SLASH_VOICEBOX2 = "/voicebox"
SlashCmdList.VOICEBOX = function(input)
  local cmd, a, b, c = (input or ""):match("^%s*(%S*)%s*(%S*)%s*(%S*)%s*(%S*)")
  cmd = cmd:lower()
  if cmd == "toggle" then
    db.enabled = not db.enabled; say("reading chat " .. (db.enabled and "on" or "off"))
  elseif cmd == "me" then
    db.self = not db.self; say("your own messages " .. (db.self and "on" or "off"))
  elseif cmd == "channel" and a ~= "" then
    local k = a:upper()
    if db.channels[k] == nil then say("channels: say, yell, party, raid, guild, whisper, emote, instance"); return end
    db.channels[k] = not db.channels[k]; say(a:lower() .. " " .. (db.channels[k] and "on" or "off"))
  elseif cmd == "voices" then
    local v = VB.Voices()
    if #v.all == 0 then say("no text-to-speech voices found. Install a voice in your system's speech settings."); return end
    for i, x in ipairs(v.all) do say(("%d. %s (%s)"):format(i, x.name, VB.Gender(x.name) or "?")) end
    say("assign one: /vb set dwarf female <number>")
  elseif cmd == "set" then
    local race, gender, n = normRace(a), b:lower(), tonumber(c)
    local all = VB.Voices().all
    if not race or (gender ~= "male" and gender ~= "female") or not n or not all[n] then
      say("usage: /vb set <race> <male|female> <number from /vb voices>"); return
    end
    db.map[race .. "-" .. gender] = all[n].voiceID
    say(("%s %s now uses %s"):format(race, gender, all[n].name))
  elseif cmd == "reset" then
    db.map = {}; say("voices back to automatic")
  elseif cmd == "volume" and tonumber(a) then
    db.volume = math.max(0, math.min(100, tonumber(a))); say("volume " .. db.volume)
  elseif cmd == "speed" and tonumber(a) then
    db.rate = math.max(-5, math.min(5, tonumber(a))); say("speed " .. db.rate)
  elseif cmd == "mute" and a ~= "" then
    db.muted[a:lower()] = true; say("muted " .. a)
  elseif cmd == "unmute" and a ~= "" then
    db.muted[a:lower()] = nil; say("unmuted " .. a)
  elseif cmd == "combat" then
    db.combat = not db.combat; say("reading in combat " .. (db.combat and "on" or "off"))
  elseif cmd == "legacy" then
    db.legacy = not db.legacy; say("old speech call " .. (db.legacy and "on" or "off") .. " (only if you hear nothing)")
  elseif cmd == "stop" then
    for i = #queue, 1, -1 do queue[i] = nil end
    if C_VoiceChat and C_VoiceChat.StopSpeakingText then C_VoiceChat.StopSpeakingText() end
  elseif cmd == "test" then
    local race = normRace(a)
    if not race then local _, r = UnitRace("player"); race = r end
    local gender = (b == "female" or b == "male") and b or ((UnitSex and UnitSex("player") == 3) and "female" or "male")
    local voice, rate = VB.VoiceFor(race, gender)
    if not voice then say("no text-to-speech voices found."); return end
    VB.Speak(("Hello! This is how a %s %s sounds in Voicebox."):format(gender, race == "Scourge" and "Undead" or race), voice, rate)
  else
    say("v" .. VB.VERSION .. ": /vb test [race] [male|female] | voices | set <race> <gender> <n> | reset | channel <name> | me | volume <0-100> | speed <-5..5> | mute <name> | unmute <name> | combat | stop | toggle")
  end
end
