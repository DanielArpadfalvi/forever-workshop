-- Accents: say it like a pirate, a dwarf, a goblin, a murloc, a bard or a gnome.
-- /pirate Hello friend, is this your gold?  ->  "Ahoy matey, be this yer doubloons? Arr!"
-- The message goes to the channel your chat box is set to (or name one: /pirate p Hi).
-- English only. Nothing is sent unless you type the command yourself.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local AC = {}
_G.Accents = AC
AC.VERSION = "0.1.2"

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7ee0d4Accents:|r " .. msg) end

AC.STYLES = {
  pirate = {
    words = { hello = "ahoy", hi = "ahoy", hey = "ahoy", my = "me", you = "ye", your = "yer", is = "be", are = "be",
      yes = "aye", friend = "matey", friends = "hearties", gold = "doubloons", money = "booty", the = "th'",
      stop = "avast", look = "behold", wow = "shiver me timbers", boss = "cap'n", leader = "cap'n", tank = "first mate",
      quickly = "smartly", food = "grub", drink = "grog", water = "grog", treasure = "booty", loot = "plunder" },
    tails = { " Arr!", " Yo ho!", ", savvy?", " Arr, matey!" },
  },
  dwarf = {
    words = { my = "me", you = "ye", no = "nae", ["not"] = "nae", little = "wee", small = "wee", friend = "lad",
      friends = "lads", yes = "aye", ["don't"] = "dinnae", ["can't"] = "cannae", know = "ken", beer = "ale",
      drink = "ale", the = "tha", what = "wot", myself = "meself", boy = "laddie", girl = "lass" },
    tails = { " By me beard!", " Fer Khaz Modan!", " Now, where's me ale?", "" },
  },
  goblin = {
    words = { friend = "pal", friends = "pals", yes = "deal", help = "service", free = "almost free",
      gold = "cold hard gold", money = "moolah", quest = "business opportunity", group = "partnership",
      loot = "merchandise", thanks = "pleasure doing business", hello = "hey there, valued customer" },
    tails = { " Time is money!", " ...for a small fee.", " No refunds!", " Tell your friends!" },
  },
  bard = {
    words = { you = "thou", your = "thy", yours = "thine", are = "art", hello = "well met", hi = "well met",
      yes = "aye", no = "nay", my = "mine", friend = "good companion", friends = "good companions",
      before = "ere", here = "hither", there = "thither", maybe = "perchance", really = "verily",
      quickly = "with haste", bye = "fare thee well", goodbye = "fare thee well" },
    heads = { "Hark! ", "Lo! ", "Pray, ", "" },
    tails = { " So sings the bard.", "", " Huzzah!" },
  },
  gnome = {
    words = { fix = "recalibrate", fixed = "recalibrated", broken = "suboptimally assembled", big = "statistically significant",
      fast = "high-velocity", run = "accelerate", go = "deploy", idea = "hypothesis", plan = "schematic",
      problem = "engineering challenge", yes = "affirmative", no = "negative", boom = "unscheduled disassembly",
      think = "calculate", maybe = "probably (73.2%)" },
    heads = { "By my calculations, ", "Fascinating! ", "", "Per the schematics, " },
    tails = { " (calibrating...)", " Science!", " Results may vary.", "" },
  },
}

local MURLOC = { "mrgl", "grgl", "mrrgl", "glrrm", "mmmrgl", "rwlwl", "blrrgl", "mrglrgl" }

local function matchCase(src, word)
  if src:upper() == src and #src > 1 then return word:upper() end
  if src:sub(1, 1):upper() == src:sub(1, 1) then return word:sub(1, 1):upper() .. word:sub(2) end
  return word
end

local function pick(list, seed) return list[(seed % #list) + 1] end

local function seedOf(text)
  local h = 0
  for i = 1, #text do h = (h * 31 + text:byte(i)) % 1000003 end
  return h
end

function AC.Transform(style, text)
  text = text or ""
  local seed = seedOf(text)
  if style == "murloc" then
    local i = 0
    local out = text:gsub("[%a']+", function(w)
      i = i + 1
      local m = pick(MURLOC, seed + i * 7)
      if #w > 6 then m = m .. "rgl" end
      return matchCase(w, m)
    end)
    return out .. ((seed % 3 == 0) and " Aaaaughibbrgubugbugrguburgle!" or "")
  end
  local s = AC.STYLES[style]
  if not s then return nil end
  local out = text:gsub("[%a']+", function(w)
    local rep = s.words[w:lower()]
    return rep and matchCase(w, rep) or w
  end)
  if s.heads then
    local head = pick(s.heads, seed)
    if head ~= "" then out = head .. out:sub(1, 1):lower() .. out:sub(2) end
  end
  if s.tails then
    local tail = pick(s.tails, seed + 1)
    out = out:gsub("[%s]+$", "")
    if tail:sub(1, 1) == "," then
      out = out:gsub("[%.!%?,;:]+$", "")        -- "doubloons, savvy?" not "doubloons!, savvy?"
    elseif tail ~= "" and not out:match("[%.!%?]$") then
      out = out .. "."                           -- "assembled. Science!"
    end
    out = out .. tail
  end
  return out
end

local CHANNELS = { s = "SAY", say = "SAY", y = "YELL", yell = "YELL", p = "PARTY", party = "PARTY",
  g = "GUILD", guild = "GUILD", r = "RAID", raid = "RAID", i = "INSTANCE_CHAT", e = "EMOTE", emote = "EMOTE" }
local ALLOWED = { SAY = true, YELL = true, PARTY = true, GUILD = true, RAID = true, INSTANCE_CHAT = true, EMOTE = true, OFFICER = true }

function AC.Channel(input)
  local first, rest = input:match("^%s*(%S+)%s+(.+)$")
  if first and CHANNELS[first:lower()] then return CHANNELS[first:lower()], rest end
  local current = DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox and DEFAULT_CHAT_FRAME.editBox:GetAttribute("chatType")
  if current and ALLOWED[current] then return current, input end
  return "SAY", input
end

function AC.Speak(style, input)
  if not input or input:match("^%s*$") then
    say(("usage: /%s [s|p|g|r|y] your message. Try: /%s Hello friend!"):format(style, style))
    return
  end
  local channel, text = AC.Channel(input)
  local out = AC.Transform(style, text)
  if not out then return end
  if #out > 255 then out = out:sub(1, 252) .. "..." end
  SendChatMessage(out, channel)
  return out, channel
end

for _, style in ipairs({ "pirate", "dwarf", "goblin", "murloc", "bard", "gnome" }) do
  local key = "ACCENTS_" .. style:upper()
  _G["SLASH_" .. key .. "1"] = "/" .. style
  SlashCmdList[key] = function(input) AC.Speak(style, input) end
end

SLASH_ACCENTS1 = "/accents"
SlashCmdList.ACCENTS = function(input)
  local style, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  if style ~= "" and (AC.STYLES[style] or style == "murloc") and rest ~= "" then
    say("preview: " .. AC.Transform(style, rest))
  else
    say("v" .. AC.VERSION .. ": /pirate /dwarf /goblin /murloc /bard /gnome <message>. Preview without sending: /accents pirate Hello!")
  end
end
