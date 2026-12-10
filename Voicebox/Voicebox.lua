-- Voicebox: chat gets the game's own voice lines. When someone says "hi", "ty", "lol", "gg",
-- "oom" or "help" in chat, you hear the matching WoW voice emote in the speaker's race and gender:
-- a dwarf woman's hello, a tauren's laugh, a gnome's "I need healing!". No computer voices.

local VB = {}
_G.Voicebox = VB
VB.VERSION = "0.2.6"
VB.CMD = "/vb"   -- the command shown in help; /voicebox when another addon already owns /vb

-- Is a slash command free (not used by the game or another addon)?
function VB.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.VOICEBOX then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "VOICEBOX" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /voicebox always; the short /vb only when nothing else uses it
function VB.RegisterSlash()
  SLASH_VOICEBOX1 = "/voicebox"
  if VB.SlashFree("/vb") then SLASH_VOICEBOX2 = "/vb"; VB.CMD = "/vb" else SLASH_VOICEBOX2 = nil; VB.CMD = "/voicebox" end
end

local DEFAULTS = {
  enabled = true, self = true, combat = false, sound = "Dialog",
  channels = { SAY = true, YELL = true, PARTY = true, RAID = false, GUILD = false, WHISPER = false, EMOTE = true, INSTANCE = false },
  muted = {},   -- [name] = true
}
local db
local cdb   -- per character: { paused = true }
function VB.Paused() return cdb ~= nil and cdb.paused == true end

-- The game's voice emote sound kits, [race ID] = { male, female } (EmotesTextSound table).
VB.LINES = {
  HELLO = {[1]={6162,6134},[2]={6360,6351},[3]={6107,6094},[4]={6180,6171},[5]={6414,6405},[6]={6378,6369},[7]={6125,6116},[8]={6396,6387},[9]={19135,19244},[10]={9662,9635},[11]={9712,9687},[22]={19343,19434}},
  BYE = {[1]={6163,6135},[2]={6361,6352},[3]={6108,6095},[4]={6181,6172},[5]={6415,6406},[6]={6379,6370},[7]={6126,6117},[8]={6397,6388},[9]={19133,19242},[10]={9654,9636},[11]={9704,9679},[22]={19340,19431}},
  THANK = {[1]={6166,6138},[2]={6364,6355},[3]={6111,6102},[4]={6184,6175},[5]={6418,6409},[6]={6382,6373},[7]={6129,6120},[8]={6400,6391},[9]={19146,19256},[10]={9671,9639},[11]={9721,9696},[22]={19356,19443}},
  YW = {[1]={6167,6139},[2]={6365,6356},[3]={6112,6103},[4]={6185,6176},[5]={6419,6410},[6]={6383,6374},[7]={6130,6121},[8]={6401,6392},[9]={19152,19260},[10]={9674,9640},[11]={9724,9699},[22]={19360,19450}},
  NOD = {[1]={6164,6136},[2]={6362,6353},[3]={6109,6098},[4]={6182,6173},[5]={6416,6407},[6]={6380,6371},[7]={6127,6118},[8]={6398,6389},[9]={19140,19250},[10]={9666,9637},[11]={9716,9691},[22]={19350,19438}},
  NO = {[1]={6165,6137},[2]={6363,6354},[3]={6110,6100},[4]={6183,6174},[5]={6417,6408},[6]={6381,6372},[7]={6128,6119},[8]={6399,6390},[9]={19139,19249},[10]={9665,9638},[11]={9715,9690},[22]={19349,19437}},
  LAUGH = {[1]={6923,6918},[2]={6943,6938},[3]={6903,6894},[4]={6933,6928},[5]={6974,6969},[6]={6953,6948},[7]={6913,6908},[8]={6963,6958},[9]={23330,19248},[10]={9652,9648},[11]={9702,9677},[22]={19348,23319}},
  CHEER = {[1]={2677,2689},[2]={2701,2713},[3]={2725,2737},[4]={2749,2761},[5]={2773,2785},[6]={2797,2810},[7]={2835,2847},[8]={2859,2871},[9]={19089,19202},[10]={9656,9632},[11]={9706,9681},[22]={19296,19517}},
  CONGRATULATE = {[1]={6168,6141},[2]={6366,6357},[3]={6113,6104},[4]={6186,6177},[5]={6420,6411},[6]={6384,6375},[7]={6131,6122},[8]={6402,6393},[9]={19091,19199},[10]={9657,9641},[11]={9707,9682},[22]={19299,19378}},
  HELPME = {[1]={2668,2680},[2]={2692,2704},[3]={2716,2728},[4]={2740,2752},[5]={2764,2776},[6]={2788,2801},[7]={2826,2838},[8]={2850,2862},[9]={19136,19245},[10]={9663,9623},[11]={9713,9688},[22]={19344,19435}},
  HEALME = {[1]={2676,2688},[2]={2700,2712},[3]={2724,2736},[4]={2748,2760},[5]={2772,2784},[6]={2796,2809},[7]={2834,2846},[8]={2858,2870},[9]={19134,19243},[10]={9661,9631},[11]={9711,9686},[22]={19341,19433}},
  OOM = {[1]={2673,2685},[2]={2697,2709},[3]={2721,2733},[4]={2745,2757},[5]={2769,2781},[6]={2793,2806},[7]={2831,2843},[8]={2855,2867},[9]={19142,19252},[10]={9667,9628},[11]={9717,9692},[22]={19352,19440}},
  INCOMING = {[1]={2669,2681},[2]={2693,2705},[3]={2717,2729},[4]={2741,2753},[5]={2765,2777},[6]={2789,2802},[7]={2827,2839},[8]={2851,2863},[9]={19137,19246},[10]={9664,9624},[11]={9714,9689},[22]={19346,19516}},
  CHARGE = {[1]={2670,2682},[2]={2694,2706},[3]={2718,2730},[4]={2742,2754},[5]={2766,2778},[6]={2790,2803},[7]={2828,2840},[8]={2852,2864},[9]={19088,19198},[10]={9655,9625},[11]={9705,9680},[22]={19296,19373}},
  FLEE = {[1]={2671,2683},[2]={2695,2707},[3]={2719,2731},[4]={2743,2755},[5]={2767,2779},[6]={2791,2804},[7]={2829,2841},[8]={2853,2865},[9]={19130,19239},[10]={9658,9626},[11]={9708,9683},[22]={19337,19426}},
  ATTACKMYTARGET = {[1]={2672,2684},[2]={2696,2708},[3]={2720,2732},[4]={2744,2756},[5]={2768,2780},[6]={2792,2805},[7]={2830,2842},[8]={2854,2866},[9]={19086,19197},[10]={9653,9627},[11]={9703,9678},[22]={19295,19366}},
  FOLLOW = {[1]={2674,2686},[2]={2698,2710},[3]={2722,2734},[4]={2746,2758},[5]={2770,2782},[6]={2794,2807},[7]={2832,2844},[8]={2856,2868},[9]={19132,19241},[10]={9660,9629},[11]={9710,9685},[22]={19339,19429}},
  WAIT = {[1]={2675,2687},[2]={2699,2711},[3]={2723,2735},[4]={2747,2759},[5]={2771,2783},[6]={2795,2808},[7]={2833,2845},[8]={2857,2869},[9]={19148,19258},[10]={9673,9630},[11]={9723,9698},[22]={19358,19446}},
  OPENFIRE = {[1]={2678,2690},[2]={2702,2714},[3]={2726,2738},[4]={2750,2762},[5]={2774,2786},[6]={2799,2811},[7]={2836,2848},[8]={2860,2872},[9]={19141,19251},[10]={9668,9633},[11]={9718,9693},[22]={19351,19439}},
  CRY = {[1]={6921,6916},[2]={6941,6936},[3]={6901,6895},[4]={6931,6926},[5]={6972,6967},[6]={6951,6946},[7]={6911,6906},[8]={6961,6956},[9]={19092,19200},[10]={9651,9647},[11]={9701,9676},[22]={23326,23321}},
  SIGH = {[1]={7914,7894},[2]={7922,7921},[3]={7918,7917},[4]={7916,7915},[5]={7928,7927},[6]={7926,7925},[7]={7920,7919},[8]={7924,7923},[9]={7918,10577},[10]={10575,10573},[11]={10579,10577},[22]={7922,26567}},
  OOPS = {[1]={67830,67825},[2]={67845,67840},[3]={77005,77014},[4]={76957,67835},[5]={67880,67875},[6]={67865,67860},[7]={77023,67810},[8]={76987,67870},[9]={67820,67815},[10]={67795,67790},[11]={67805,67800},[22]={67890,67885}},
  APOLOGIZE = {[1]={67831,67826},[2]={67846,67841},[3]={77006,77015},[4]={76958,67836},[5]={67881,67876},[6]={67866,67861},[7]={77024,67811},[8]={76988,67871},[9]={67821,67816},[10]={67796,67791},[11]={67806,67801},[22]={67891,67886}},
  WHOA = {[1]={67834,67829},[2]={67849,67844},[3]={77009,77018},[4]={76961,67839},[5]={67884,67879},[6]={67869,67864},[7]={77027,67814},[8]={76991,67874},[9]={67824,67819},[10]={67799,67794},[11]={67809,67804},[22]={67894,67889}},
  ROAR = {[1]={25256,25255},[2]={25260,25259},[3]={25252,25251},[4]={25258,25257},[5]={25266,25265},[6]={25262,25261},[7]={25254,25253},[8]={25264,25263},[9]={19144,19254},[10]={25268,25267},[11]={25270,25269},[22]={21448,22449}},
  CHICKEN = {[1]={6919,6914},[2]={6939,6934},[3]={6899,6896},[4]={6929,6924},[5]={6970,6965},[6]={6949,6944},[7]={6909,6904},[8]={6959,6954},[9]={19090,19201},[10]={9650,9646},[11]={9700,9675},[22]={23327,23322}},
  KISS = {[1]={6922,6917},[2]={6942,6937},[3]={6902,6898},[4]={6932,6927},[5]={6973,6968},[6]={6952,6947},[7]={6912,6907},[8]={6962,6957},[9]={19138,19247},[10]={9874,9873},[11]={9876,9875},[22]={23325,23320}},
  FLIRT = {[1]={6169,6142},[2]={6367,6358},[3]={6114,6105},[4]={6187,6178},[5]={6421,6412},[6]={6385,6376},[7]={6132,6123},[8]={6403,6394},[9]={19131,19240},[10]={9659,9642},[11]={9709,9684},[22]={19338,19428}},
  JOKE = {[1]={6170,6143},[2]={6368,6359},[3]={6115,6106},[4]={6188,6179},[5]={6422,6413},[6]={6386,6377},[7]={6133,6124},[8]={6404,6395},[9]={19145,19255},[10]={9670,9643},[11]={9720,9695},[22]={19355,19441}},
  TAUNT = {[1]={67832,67827},[2]={67847,67842},[3]={77007,77016},[4]={76959,67837},[5]={67882,67877},[6]={67867,67862},[7]={77025,67812},[8]={76989,67872},[9]={67822,67817},[10]={67797,67792},[11]={67807,67802},[22]={67892,67887}},
  BORED = {[1]={7952,7951},[2]={7956,7955},[3]={7948,7947},[4]={7954,7953},[5]={7961,7962},[6]={7958,7957},[7]={7950,7949},[8]={7960,7959},[9]={26556,26557},[10]={10026,10025},[11]={10029,10027},[22]={26554,26555}},
  YAWN = {[1]={7932,7931},[2]={7940,7939},[3]={7936,7935},[4]={7934,7933},[5]={7942,7941},[6]={7946,7945},[7]={7938,7937},[8]={7944,7943},[9]={10576,10578},[10]={10576,10574},[11]={10580,10578},[22]={7940,7939}},
  FORTHEALLIANCE = {[1]={74681,74679},[3]={77004,77013},[4]={76956,62739},[7]={77022,62736},[11]={62735,62734},[22]={74687,74682}},
  FORTHEHORDE = {[2]={62741,62740},[5]={62748,62747},[6]={74674,62746},[8]={76986,74691},[9]={62738,62737},[10]={62733,62732}},
}

-- Race file names (UnitRace / GetPlayerInfoByGUID) to race IDs.
VB.RACE_IDS = { Human = 1, Orc = 2, Dwarf = 3, NightElf = 4, Scourge = 5, Tauren = 6, Gnome = 7, Troll = 8,
  Goblin = 9, BloodElf = 10, Draenei = 11, Worgen = 22 }
local RACE_ALIASES = { undead = "Scourge", scourge = "Scourge", nightelf = "NightElf", elf = "NightElf", bloodelf = "BloodElf" }

-- What triggers which line. Phrases are matched as whole words; the earliest one in the message wins,
-- and of two starting at the same word the longer one ("hey there" over "hey").
VB.WORDS = {
  { "HELLO", { "hi", "hello", "hey", "heya", "hiya", "yo", "sup", "howdy", "greetings", "hail", "o/", "hai", "morning", "evening" } },
  { "BYE", { "bye", "cya", "gtg", "g2g", "goodbye", "farewell", "later", "laters", "gn", "good night", "see you", "see ya", "\\o" } },
  { "THANK", { "ty", "thx", "thanks", "thank you", "thank", "tyvm", "tyty", "tnx", "thanx", "cheers" } },
  { "YW", { "yw", "np", "no problem", "you're welcome", "youre welcome", "no worries" } },
  { "LAUGH", { "lol", "lmao", "lmfao", "rofl", "haha", "hehe", "xd", "kek", "lul", ":d" } },
  { "CONGRATULATE", { "grats", "gratz", "congrats", "congratulations", "gz", "grtz" } },
  { "CHEER", { "gg", "woo", "woohoo", "yay", "ding", "nice", "awesome", "huzzah", "wp", "well done" } },
  { "APOLOGIZE", { "sorry", "sry", "soz", "apologies", "my apologies" } },
  { "OOPS", { "oops", "whoops", "oopsie", "my bad", "mb" } },
  { "HEALME", { "heal", "heals", "heal me", "need heal", "need heals", "healz", "heal pls", "heal plz" } },
  { "OOM", { "oom", "out of mana", "no mana", "drinking" } },
  { "HELPME", { "help", "halp", "help me", "save me", "sos" } },
  { "INCOMING", { "inc", "incoming", "adds", "patrol" } },
  { "FLEE", { "run", "flee", "run away", "wipe", "wiping", "retreat" } },
  { "CHARGE", { "charge", "pull", "pulling", "go go", "gogo", "leeroy", "lets go", "let's go" } },
  { "ATTACKMYTARGET", { "attack", "kill it", "focus", "assist" } },
  { "OPENFIRE", { "open fire", "fire at will" } },
  { "FOLLOW", { "follow", "follow me", "this way", "over here" } },
  { "WAIT", { "wait", "brb", "sec", "1 sec", "one sec", "hold", "hold on", "afk", "1 min" } },
  { "NOD", { "yes", "yeah", "yep", "yup", "ye", "ok", "okay", "kk", "k", "sure", "agreed", "aye", "indeed" } },
  { "NO", { "no", "nope", "nah", "nty", "no thanks" } },
  { "WHOA", { "whoa", "woah", "wow", "omg", "wtf", "holy", "dang", "damn", "yikes" } },
  { "CRY", { ":(", ":'(", "sad", "rip", "cry", "crying", "nooo", "noo" } },
  { "SIGH", { "sigh", "ugh", "-_-", "meh", "smh", "ffs" } },
  { "KISS", { "kiss", "<3", ":*", "xoxo", "love you", "ily", "mwah" } },
  { "FLIRT", { ";)", "cutie", "handsome", "hey there", "gorgeous" } },
  { "JOKE", { "joke", "jk", "kidding" } },
  { "TAUNT", { "noob", "ez", "come at me", "bring it", "scrub" } },
  { "CHICKEN", { "chicken", "coward", "bawk", "scared" } },
  { "ROAR", { "rawr", "roar", "grr", "grrr", "raaah" } },
  { "BORED", { "bored", "boring", "zzz" } },
  { "YAWN", { "yawn", "tired", "sleepy" } },
  { "FORTHEALLIANCE", { "for the alliance" } },
  { "FORTHEHORDE", { "for the horde", "lok'tar", "loktar", "lok tar" } },
}
-- Words that repeat letters ("hahaha", "lololol", "heyyy", "nooooo") count too.
local STRETCH = { { "^ha[ha]*$", "LAUGH" }, { "^he[he]*h[e]+$", "LAUGH" }, { "^lo[lo]*l$", "LAUGH" }, { "^xd+$", "LAUGH" },
  { "^he+y+$", "HELLO" }, { "^hi+$", "HELLO" }, { "^no+$", "NO" }, { "^ye+s+$", "NOD" }, { "^wo+$", "CHEER" },
  { "^ya+y+$", "CHEER" }, { "^gg+$", "CHEER" }, { "^wo+a+h?$", "WHOA" }, { "^ugh+$", "SIGH" }, { "^z+$", "BORED" } }

local EVENTS = {
  CHAT_MSG_SAY = "SAY", CHAT_MSG_YELL = "YELL", CHAT_MSG_PARTY = "PARTY", CHAT_MSG_PARTY_LEADER = "PARTY",
  CHAT_MSG_RAID = "RAID", CHAT_MSG_RAID_LEADER = "RAID", CHAT_MSG_GUILD = "GUILD", CHAT_MSG_WHISPER = "WHISPER",
  CHAT_MSG_EMOTE = "EMOTE", CHAT_MSG_INSTANCE_CHAT = "INSTANCE", CHAT_MSG_INSTANCE_CHAT_LEADER = "INSTANCE",
}

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc9a7ffVoicebox:|r " .. msg) end

-- Text clean-up ---------------------------------------------------------------------------------
function VB.Clean(text)
  local t = text or ""
  t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", "")
  t = t:gsub("|H.-|h%[?(.-)%]?|h", "%1")          -- item / spell links -> their name
  t = t:gsub("|T.-|t", ""):gsub("|A.-|a", "")       -- textures
  t = t:gsub("{%w+}", "")                           -- raid icons
  t = t:gsub("https?://%S+", " "):gsub("www%.%S+", " ")
  return t
end

-- Which voice line a message calls for, or nil.
function VB.Match(text)
  local t = " " .. VB.Clean(text):lower():gsub("’", "'"):gsub("[%.,!%?\"]+", " "):gsub("%s+", " ") .. " "
  local best, bestAt, bestLen = nil, math.huge, 0
  for _, entry in ipairs(VB.WORDS) do
    for _, w in ipairs(entry[2]) do
      local at = t:find(" " .. w .. " ", 1, true)
      if at and (at < bestAt or (at == bestAt and #w > bestLen)) then best, bestAt, bestLen = entry[1], at, #w end
    end
  end
  local pos = 1
  for word in t:gmatch("%S+") do
    local at = t:find(word, pos, true) or pos
    pos = at + #word
    if at >= bestAt then break end
    for _, s in ipairs(STRETCH) do
      if word:match(s[1]) then best, bestAt = s[2], at; break end
    end
  end
  return best
end

-- Sound kit for a line, race and gender; falls back to Human, and between the faction cries.
function VB.KitFor(line, race, gender)
  local set = VB.LINES[line]
  if not set then return nil end
  local id = VB.RACE_IDS[race] or 1
  local r = set[id]
  if not r then
    if line == "FORTHEALLIANCE" then return VB.KitFor("FORTHEHORDE", race, gender) end
    if line == "FORTHEHORDE" then return VB.KitFor("FORTHEALLIANCE", race, gender) end
    r = set[1]
  end
  if not r then return nil end
  local kit = (gender == "female") and r[2] or r[1]
  if not kit or kit == 0 then kit = r[1] end
  return kit
end

-- Playing --------------------------------------------------------------------------------------
local queue = {}
VB.queue = queue
local nextAt, lastHandle = 0, nil
local lastBySender = {}
local MIN_GAP = 0.8        -- between any two lines
local SENDER_GAP = 1.5     -- other players: one line per person per 1.5 s (your own lines always play)
local MAX_QUEUE = 3
local MAX_AGE = 3          -- a queued line older than this is dropped: it belongs to a moment that has passed
VB.MAX_AGE = MAX_AGE
local reported = {}
local soundOffNoted = false

-- PlaySound also says "no" when the player turned sound (or that volume channel) off; that is not a missing sound.
local SOUND_CVAR = { Dialog = "Sound_EnableDialog", SFX = "Sound_EnableSFX" }
function VB.SoundOff()
  if not GetCVarBool then return false end
  local ok, all = pcall(GetCVarBool, "Sound_EnableAllSound")
  if ok and all == false then return true end
  local cv = SOUND_CVAR[(db and db.sound) or "Dialog"]
  if cv then
    local ok2, on = pcall(GetCVarBool, cv)
    if ok2 and on == false then return true end
  end
  return false
end

local function playKit(kit)
  if not kit or not PlaySound then return false end
  local ok, willPlay, handle = pcall(PlaySound, kit, (db and db.sound) or "Dialog")
  if ok and willPlay ~= false then lastHandle = handle; return true end
  return false
end

-- Plays a line; if this client lacks that race's sound, falls back to the human one,
-- then to the other gender. Tells you once per line when nothing plays.
function VB.Play(kit, line, gender)
  if playKit(kit) then return true end
  if line then
    local g2 = (gender == "female") and "male" or "female"
    for _, k in ipairs({ VB.KitFor(line, "Human", gender), VB.KitFor(line, "Human", g2) }) do
      if k ~= kit and playKit(k) then return true end
    end
    if VB.SoundOff() then
      if not soundOffNoted then
        soundOffNoted = true
        say("game sound (or its " .. ((db and db.sound) or "Dialog") .. " channel) is off, so voice lines are silent.")
      end
      return false
    end
    if not reported[line] then
      reported[line] = true
      say(("the game would not play the \"%s\" voice line (sound %s). Tell the author, please."):format(line:lower(), tostring(kit)))
    end
  end
  return false
end

function VB.Pump()
  while #queue > 0 and queue[1].at and GetTime() - queue[1].at > MAX_AGE do table.remove(queue, 1) end
  if VB.Paused() then for i = #queue, 1, -1 do queue[i] = nil end return end
  if #queue == 0 or GetTime() < nextAt then return end
  if db and not db.combat and InCombatLockdown and InCombatLockdown() then return end
  local item = table.remove(queue, 1)
  VB.Play(item.kit, item.line, item.gender)
  nextAt = GetTime() + MIN_GAP
end

local function isSecret(v) return issecretvalue and issecretvalue(v) end

-- Who said it: race and gender from the sender's GUID (works for anyone in chat range).
function VB.Speaker(guid, name)
  if guid and not isSecret(guid) and GetPlayerInfoByGUID then
    local ok, _, _, _, race, sex = pcall(GetPlayerInfoByGUID, guid)
    if ok and race and not isSecret(race) then return race, (not isSecret(sex) and sex == 3) and "female" or "male" end
  end
  if name and UnitName("player") == name then
    local _, race = UnitRace("player")
    return race, (UnitSex and UnitSex("player") == 3) and "female" or "male"
  end
  return "Human", "male"
end

function VB.OnChat(kind, text, sender, guid)
  if not db.enabled or VB.Paused() or not db.channels[kind] then return end
  if isSecret(text) or isSecret(sender) then return end   -- Forever hides some chat in combat
  if type(text) ~= "string" then return end
  if isSecret(guid) or guid == "" then guid = nil end
  if not db.combat and InCombatLockdown and InCombatLockdown() then return end
  local me = guid and UnitGUID("player") == guid
  local short = sender and sender:match("^[^-]+") or sender
  -- 0.2.5: without a readable GUID the name decides, so "/vb me" off also holds then
  local mine
  if guid then mine = me and true or false else mine = (short ~= nil and UnitName("player") == short) end
  if mine and not db.self then return end
  if short and db.muted[short:lower()] then return end
  local line = VB.Match(text)
  if not line then return end
  if not mine then
    local key = (short or "?"):lower()
    if lastBySender[key] and GetTime() - lastBySender[key] < SENDER_GAP then return end
    lastBySender[key] = GetTime()
  end
  local race, gender = VB.Speaker(guid, short)
  local kit = VB.KitFor(line, race, gender)
  if not kit then return end
  if #queue >= MAX_QUEUE then table.remove(queue, 1) end   -- drop the oldest, never fall behind
  queue[#queue + 1] = { kit = kit, line = line, who = short, gender = gender, at = GetTime() }
  VB.Pump()
end

-- Events ---------------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
VB.events = ev
ev:RegisterEvent("ADDON_LOADED")
for e in pairs(EVENTS) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= "Voicebox" then return end
    if type(VoiceboxDB) ~= "table" then VoiceboxDB = {} end
    db = VoiceboxDB
    -- 0.2.5: a damaged or foreign value is replaced instead of breaking every chat line
    for k, v in pairs(DEFAULTS) do
      if db[k] ~= nil and type(db[k]) ~= type(v) then db[k] = nil end
    end
    for k, v in pairs(DEFAULTS) do
      if db[k] == nil then
        if type(v) == "table" then db[k] = {}; for a, b in pairs(v) do db[k][a] = b end else db[k] = v end
      elseif type(v) == "table" and type(db[k]) == "table" then
        for a, b in pairs(v) do if db[k][a] == nil then db[k][a] = b end end -- keys added in a later version
      end
    end
    -- mutes saved with a realm ("name-realm") never matched; keep the name part
    local realmed = {}
    for k in pairs(db.muted) do
      local n = type(k) == "string" and k:match("^([^-]+)%-")
      if n then realmed[k] = n end
    end
    for k, n in pairs(realmed) do db.muted[k] = nil; db.muted[n] = true end
    for k, v in pairs(db.muted) do if type(k) ~= "string" or v ~= true then db.muted[k] = nil end end
    for k in pairs(db.channels) do if DEFAULTS.channels[k] == nil then db.channels[k] = nil end end
    if db.sound ~= "Dialog" and db.sound ~= "Master" and db.sound ~= "SFX" then db.sound = "Dialog" end
    -- settings from 0.1.x (computer voices) are no longer used
    db.map, db.volume, db.rate, db.maxLen, db.legacy = nil, nil, nil, nil, nil
    if type(VoiceboxCharDB) ~= "table" then VoiceboxCharDB = {} end
    cdb = VoiceboxCharDB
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
  if RACE_ALIASES[k] then return RACE_ALIASES[k] end
  for name in pairs(VB.RACE_IDS) do if name:lower() == k then return name end end
  return nil
end

VB.RegisterSlash()
SlashCmdList.VOICEBOX = function(input)
  input = input or ""
  local cmd, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  local a, b, c = rest:match("^(%S*)%s*(%S*)%s*(%S*)")
  if cmd == "off" or cmd == "pause" then
    cdb.paused = true
    for i = #queue, 1, -1 do queue[i] = nil end
    if lastHandle and StopSound then StopSound(lastHandle) end
    say("paused on this character. " .. VB.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    cdb.paused = nil; say("resumed.")
  elseif cmd == "" and VB.Paused() then
    say("paused – " .. VB.CMD .. " on to resume")
  elseif cmd == "toggle" then
    db.enabled = not db.enabled; say("voice lines " .. (db.enabled and "on" or "off"))
  elseif cmd == "me" then
    db.self = not db.self; say("your own messages " .. (db.self and "on" or "off"))
  elseif cmd == "channel" and a ~= "" then
    local k = a:upper()
    if db.channels[k] == nil then say("channels: say, yell, party, raid, guild, whisper, emote, instance"); return end
    db.channels[k] = not db.channels[k]; say(a:lower() .. " " .. (db.channels[k] and "on" or "off"))
  elseif cmd == "mute" and a ~= "" then
    local n = (a:match("^[^-]+") or a):lower() -- chat compares names without the realm
    db.muted[n] = true; say("muted " .. n)
  elseif cmd == "unmute" and a ~= "" then
    local n = (a:match("^[^-]+") or a):lower()
    db.muted[n] = nil; db.muted[a:lower()] = nil; say("unmuted " .. n)
  elseif cmd == "combat" then
    db.combat = not db.combat; say("voice lines in combat " .. (db.combat and "on" or "off"))
  elseif cmd == "sound" then
    local ch = ({ dialog = "Dialog", master = "Master", sfx = "SFX" })[a:lower()]
    if not ch then say("usage: " .. VB.CMD .. " sound dialog|master|sfx (which volume slider controls it)"); return end
    db.sound = ch; say("plays on the " .. ch .. " channel")
  elseif cmd == "stop" then
    for i = #queue, 1, -1 do queue[i] = nil end
    if lastHandle and StopSound then StopSound(lastHandle) end
  elseif cmd == "try" and rest ~= "" then
    local line = VB.Match(rest)
    if not line then say(("\"%s\" has no voice line. " .. VB.CMD .. " words lists them."):format(rest)); return end
    local _, race = UnitRace("player")
    local gender = (UnitSex and UnitSex("player") == 3) and "female" or "male"
    say(("\"%s\" -> %s"):format(rest, line)); VB.Play(VB.KitFor(line, race, gender), line, gender)
  elseif cmd == "words" then
    for _, e in ipairs(VB.WORDS) do say(e[1]:lower() .. ": " .. table.concat(e[2], ", ")) end
  elseif cmd == "test" then
    local race = normRace(a)
    if not race then local _, r = UnitRace("player"); race = r end
    local gender = (b == "female" or b == "male") and b or ((UnitSex and UnitSex("player") == 3) and "female" or "male")
    local line = (c ~= "" and c:upper()) or "HELLO"
    if not VB.LINES[line] then line = "HELLO" end
    say(("%s %s: %s"):format(race == "Scourge" and "Undead" or race, gender, line:lower()))
    VB.Play(VB.KitFor(line, race, gender), line, gender)
  else
    say("v" .. VB.VERSION .. ": chat gets WoW voice lines (hi, ty, lol, gg, oom, help...). " .. VB.CMD .. " test [race] [male|female] [line] | try <text> | words | channel <name> | me | mute <name> | unmute <name> | combat | sound dialog|master|sfx | stop | toggle")
    say(VB.CMD .. " off pauses voice lines on this character, " .. VB.CMD .. " on resumes.")
  end
end
