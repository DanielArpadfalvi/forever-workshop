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
AC.VERSION = "0.1.4"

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

-- Item, spell and quest links, color codes and raid icons ({skull}) must reach the server
-- untouched, or the message is refused. Split the text into plain parts and such codes.
local PROTECT = { "|c%x%x%x%x%x%x%x%x|H.-|h.-|h|r", "|cn[^:|]*:|H.-|h.-|h|r", "|H.-|h.-|h", "|c%x%x%x%x%x%x%x%x", "|cn[^:|]*:", "|r", "{[^{}]*}" }
function AC.Pieces(text)
  local out, i = {}, 1
  while i <= #text do
    local bs, be
    for _, p in ipairs(PROTECT) do
      local a, b = text:find(p, i)
      if a and (not bs or a < bs or (a == bs and b > be)) then bs, be = a, b end
    end
    if not bs then out[#out + 1] = { text:sub(i), true }; break end
    if bs > i then out[#out + 1] = { text:sub(i, bs - 1), true } end
    out[#out + 1] = { text:sub(bs, be), false }
    i = be + 1
  end
  return out
end

-- gsub over the plain parts only.
local function plainGsub(text, pattern, fn)
  local parts = {}
  for _, piece in ipairs(AC.Pieces(text)) do
    parts[#parts + 1] = piece[2] and piece[1]:gsub(pattern, fn) or piece[1]
  end
  return table.concat(parts)
end

-- Cuts to at most max bytes without splitting a link or a UTF-8 character, at a space if it can.
function AC.Cut(text, max)
  if #text <= max then return text end
  local limit = max - 3
  local safe, space, pos = 0, 0, 0
  for _, piece in ipairs(AC.Pieces(text)) do
    local s = piece[1]
    if piece[2] then
      for k = 1, #s do
        if pos + k > limit then break end
        local nb = s:byte(k + 1)
        if not nb or nb < 128 or nb >= 192 then safe = pos + k end
        if s:sub(k + 1, k + 1) == " " then space = pos + k end
      end
    elseif pos + #s <= limit then safe = pos + #s end
    pos = pos + #s
    if pos >= limit then break end
  end
  local cut = (space > 0 and space >= limit - 40) and space or safe
  return (text:sub(1, cut):gsub("%s+$", "")) .. "..."
end

function AC.Transform(style, text)
  text = text or ""
  local seed = seedOf(text)
  if style == "murloc" then
    local i = 0
    local out = plainGsub(text, "[%a']+", function(w)
      i = i + 1
      local m = pick(MURLOC, seed + i * 7)
      if #w > 6 then m = m .. "rgl" end
      return matchCase(w, m)
    end)
    return out .. ((seed % 3 == 0) and " Aaaaughibbrgubugbugrguburgle!" or "")
  end
  local s = AC.STYLES[style]
  if not s then return nil end
  local out = plainGsub(text, "[%a']+", function(w)
    local rep = s.words[w:lower()]
    return rep and matchCase(w, rep) or w
  end)
  if s.heads then
    local head = pick(s.heads, seed)
    if head ~= "" then
      -- "Hark! hello" but keep "I", "LFG" and links as they are
      local first = out:match("^[%a']+")
      if first and first ~= "I" and not first:match("^I'") and not (#first > 1 and first:upper() == first) then
        out = out:sub(1, 1):lower() .. out:sub(2)
      end
      out = head .. out
    end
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

-- Channel words. Single letters that are also ordinary first words ("I", "y'all", "e") are left out,
-- and a leading slash form ("/p", "/raid") is accepted too, so "/pirate I need a drink" stays a sentence.
local CHANNELS = { s = "SAY", say = "SAY", yell = "YELL", p = "PARTY", party = "PARTY",
  g = "GUILD", guild = "GUILD", raid = "RAID", instance = "INSTANCE_CHAT", emote = "EMOTE", o = "OFFICER", officer = "OFFICER",
  ["/s"] = "SAY", ["/y"] = "YELL", ["/p"] = "PARTY", ["/g"] = "GUILD", ["/r"] = "RAID", ["/ra"] = "RAID",
  ["/i"] = "INSTANCE_CHAT", ["/e"] = "EMOTE", ["/o"] = "OFFICER" }
local ALLOWED = { SAY = true, YELL = true, PARTY = true, GUILD = true, RAID = true, INSTANCE_CHAT = true, EMOTE = true, OFFICER = true }
AC.CHANNELS = CHANNELS

-- Returns the channel and text, or nil when the open chat type cannot carry the line
-- (a whisper or a numbered channel): then nothing is sent rather than guessing a public channel.
function AC.Channel(input)
  local first, rest = input:match("^%s*(%S+)%s+(.+)$")
  if first and CHANNELS[first:lower()] then return CHANNELS[first:lower()], rest end
  local current = DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.editBox and DEFAULT_CHAT_FRAME.editBox:GetAttribute("chatType")
  if current == nil or current == "" then return "SAY", input end
  if ALLOWED[current] then return current, input end
  return nil, input, current
end

function AC.Speak(style, input)
  if not input or input:match("^%s*$") then
    say(("usage: /%s [s|p|g|raid|instance|yell|emote] your message. Try: /%s p Hello friend!"):format(style, style))
    return
  end
  local channel, text, current = AC.Channel(input)
  local out = AC.Transform(style, text)
  if not out then return end
  out = AC.Cut(out, 255)
  if not channel then
    say(("your chat is set to %s, which accents cannot use. Not sent - start with a channel, e.g. /%s p ..."):format(
      tostring(current):lower(), style))
    say("preview: " .. out)
    return out, nil
  end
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
