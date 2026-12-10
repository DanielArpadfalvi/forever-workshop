-- Pug-szótár: a chat rövidítései és szlengje magyarul.
-- Ha valaki azt írja, hogy "LF1M heal, oom, brb", a sor végére kis szürke magyarázat kerül:
-- (LF1M = még 1 embert keresnek; OOM = elfogyott a manája). Amit már tudsz, azt
-- megjelölheted (/szotar ismerem oom), és többé nem magyarázza.

-- The 12.x client moved ChatFrame_AddMessageEventFilter to ChatFrameUtil; the old name is only a
-- deprecation fallback (loadDeprecationFallbacks), so ChatFrameUtil is tried first.
local function AddChatFilter(event, fn)
  local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if add then add(event, fn) return true end
  return false
end

local P = {}
_G.PugSzotar = P
P.VERSION = "0.1.5"
local db
local seen = {}   -- [szó] = mikor magyarázta utoljára

local function S(s)
  if (Ekezetfix and Ekezetfix.active) or (db and db.ekezet) then return s end
  return (s:gsub("ő", "ö"):gsub("ű", "ü"):gsub("Ő", "Ö"):gsub("Ű", "Ü"))
end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(S("|cffc58cffPug-szótár:|r " .. msg)) end

-- Szünet ezen a karakteren (/szotar off): nincs magyarázat a chatben. A /szotar ki|be minden karakterre szól.
function P.Paused() return PugSzotarCharDB and PugSzotarCharDB.paused and true or false end

P.DICT = {
  -- csoportkeresés
  lf = "keres (looking for)", lfg = "csoportot keres", lfm = "még embereket keresnek", lfr = "raidkereső / raidtagokat keres",
  wts = "eladná (want to sell)", wtb = "venné (want to buy)", wtt = "cserélne (want to trade)",
  pst = "írj neki suttogásban", inv = "hívj meg a csoportba", invite = "meghívás a csoportba", ["inv'd"] = "meghívott",
  summon = "idehívás (warlock vagy kő)", sum = "idehívás (summon)", port = "teleport (mage)", carry = "végigvisznek valakit",
  boost = "valaki gyorsan felhúz / végigvisz", kick = "kirúgás a csoportból VAGY varázslat megszakítása",
  -- szerepek
  tank = "a csapat pajzsa, ő fogja a szörnyeket", heal = "gyógyító", healer = "gyógyító", dps = "sebző (damage per second)",
  dd = "sebző (damage dealer)", mt = "fő tank (main tank)", ot = "második tank (off tank)", rdps = "távolsági sebző",
  mdps = "közelharci sebző", melee = "közelharci", ranged = "távolsági",
  -- harc
  pull = "a tank elkezdi a harcot, odahúzza a szörnyeket", puller = "aki a szörnyeket húzza", aggro = "a szörny téged üt (a figyelme rajtad van)",
  threat = "fenyegetés: ki mennyire vonzza a szörny figyelmét", taunt = "a tank magára vonja a szörnyet", kite = "futva húzod a szörnyet, hogy ne érjen el",
  cc = "harcképtelenítés (crowd control): bárány, kábítás, altatás", sheep = "báránnyá változtatás (mage CC)", poly = "báránnyá változtatás (polymorph)",
  sap = "rogue-altatás harc előtt", trap = "vadász csapdája (fagyasztó)", shackle = "élőhalott lekötése (priest CC)", banish = "kitiltás (warlock CC)",
  stun = "kábítás", silence = "elnémítás", fear = "megfélemlítés, elfut a cél", interrupt = "varázslat megszakítása", int = "megszakítás (interrupt)",
  aoe = "területi sebzés (sok célpontra)", dot = "sebzés idővel", hot = "gyógyítás idővel", cd = "képesség újratöltési ideje (cooldown)",
  cds = "nagy képességek (cooldownok)", gcd = "általános újratöltés (1,5 mp)", proc = "véletlenszerűen beinduló hatás",
  buff = "erősítő hatás (vagy: erősítették a classt)", buffs = "erősítő hatások", debuff = "rontó hatás", dispel = "hatás leszedése",
  decurse = "átok leszedése", res = "feltámasztás", rez = "feltámasztás", bres = "feltámasztás harc közben", cr = "harci feltámasztás (combat res)",
  wipe = "az egész csapat meghalt", wiped = "az egész csapat meghalt", los = "takarás: menj ki a látóteréből (line of sight)",
  pat = "járőröző szörny (patrol)", patrol = "járőröző szörny", add = "plusz szörny jött be a harcba", adds = "plusz szörnyek a harcban",
  trash = "a bossok közti sima szörnyek", mob = "szörny", mobs = "szörnyek",   tag = "megjelölöd a szörnyet, így a tiéd a zsákmány", ks = "elütötték előled a szörnyet (kill steal)",
  oom = "elfogyott a manája (out of mana)", drink = "iszik, manát tölt, várjatok", lust = "Bloodlust: mindenki gyorsabb 40 mp-ig",
  bl = "Bloodlust: mindenki gyorsabb 40 mp-ig", hero = "Heroism: mindenki gyorsabb 40 mp-ig",     soulstone = "lélekkő: halál után fel tudsz állni", ss = "lélekkő (soulstone)", hs = "Hearthstone: hazatérés kő",
  -- zsákmány
  need = "kell, rá dobok (Need)", greed = "csak eladásra kellene (Greed)", ninja = "elvitte a zsákmányt, ami nem neki járt",
  ninjad = "elvitték a zsákmányt jogtalanul", bis = "a legjobb tárgy erre a helyre (best in slot)",
  boe = "felvételkor nem kötődik, eladható (bind on equip)", bop = "felvételkor hozzád kötődik (bind on pickup)",
  boa = "fiókhoz kötött tárgy", ilvl = "tárgyszint (item level)", gs = "felszerelés pontszám (gear score)", mats = "alapanyagok",
  ah = "aukciósház", gbank = "guild bank", mog = "transmog: kinézet", xmog = "transmog: kinézet", tmog = "transmog: kinézet",
  roll = "dobás a zsákmányért", rolls = "dobások", ms = "fő spec (main spec)", os = "másodlagos spec (off spec)",
  -- játékmenet
  lvl = "szint", xp = "tapasztalati pont", rested = "pihent XP: dupla tapasztalat", grind = "sok szörny ölése egyhelyben",
  farm = "gyűjtögetés ismételt öléssel", fp = "griffes állomás (flight path)",   rep = "hírnév egy frakciónál", achi = "achievement, teljesítmény", achiev = "achievement, teljesítmény", hc = "heroic, nehéz fokozat",
  heroic = "nehéz fokozat", nerf = "gyengítették", op = "túl erős (overpowered)", meta = "a legerősebb, legtöbbek által használt felállás",
  spec = "a karakter specializációja", respec = "spec váltás", talents = "tehetségfa", rotation = "a képességek sorrendje",
  gank = "magasabb szintű ellenfél levadászott", camp = "folyamatosan ott vár és megöl", zerg = "nagy tömeggel letámadni",
  noob = "kezdő (néha sértés)", nub = "kezdő (néha sértés)", newb = "kezdő", alt = "másodlagos karakter",   toon = "karakter", rp = "szerepjáték (role play)", pvp = "játékos a játékos ellen", pve = "játékos a gép ellen",
  bg = "csatatér (battleground)", dung = "kazamata",   reset = "a kazamata újraindítása", lockout = "kizárás: a héten már megölted a bosst",
  -- classok röviden
  lock = "warlock", pala = "paladin", pally = "paladin", sham = "shaman", dk = "death knight", dh = "demon hunter",
  rog = "rogue", warr = "warrior", pri = "priest", dru = "druid", lok = "warlock",
  -- chat
  brb = "mindjárt jövök (be right back)", bbl = "később jövök vissza", afk = "nincs a gépnél", omw = "úton vagyok (on my way)",
  ty = "köszi (thank you)", thx = "köszi", tyvm = "nagyon köszi", np = "szívesen, nincs mit (no problem)", yw = "szívesen",
  gl = "sok sikert (good luck)", hf = "jó szórakozást (have fun)", gg = "jó játék volt (good game)", wp = "szépen játszottál (well played)",
  gj = "szép munka (good job)", gz = "gratula", grats = "gratula", gratz = "gratula", wb = "üdv újra (welcome back)",
  idk = "nem tudom (I don't know)", imo = "szerintem (in my opinion)", irl = "a való életben", ofc = "persze (of course)",
  nvm = "mindegy, hagyd (never mind)", w8 = "várj (wait)", rdy = "kész vagyok (ready)",   asap = "amilyen gyorsan csak lehet", atm = "jelenleg (at the moment)", ttyl = "később beszélünk", gtg = "mennem kell (got to go)",
  g2g = "mennem kell", dc = "kiesett a játékból (disconnect)", lag = "akadozik a net", fps = "képkocka/mp (gép teljesítménye)",
  tbh = "őszintén szólva", smh = "fejcsóválás (ezt nem hiszem el)",
}
-- Számos alakok: LF1M, LF2M, LF3M...
function P.Pattern(w)
  local n = w:match("^lf(%d+)m$")
  if n then return ("még %s embert keresnek"):format(n) end
  return nil
end

function P.Explain(word)
  word = (word or ""):lower()
  return P.DICT[word] or P.Pattern(word)
end

-- Item, spell and quest links are names, not chat: their words are never explained.
local function clean(msg)
  return (msg:gsub("|H.-|h.-|h", " "):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:|]*:", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("{%w+}", " "))
end

-- Egy üzenethez tartozó magyarázatok (legfeljebb db.max, a már ismert és frissen magyarázott szavak nélkül).
function P.Annotate(msg, now)
  if not db or not db.on or P.Paused() or type(msg) ~= "string" then return nil end
  now = now or time()
  local out, used = {}, {}
  for raw in clean(msg):gmatch("[%w']+") do
    local w = raw:lower()
    local text = not used[w] and not db.known[w] and P.Explain(w)
    if text and (db.always or not seen[w] or now - seen[w] >= db.cooldown) then
      used[w] = true
      seen[w] = now
      out[#out + 1] = ("%s = %s"):format(raw:upper() == raw and raw or w, text)
      if #out >= db.max then break end
    end
  end
  if #out == 0 then return nil end
  db.shown = (db.shown or 0) + #out
  return out
end

-- A chatszűrőt minden chatablak külön hívja: soronként (lineID) egyszer számolunk.
local cache = { id = nil, text = nil }
local function filter(_, event, msg, author, ...)
  if not db or not db.on or P.Paused() or type(msg) ~= "string" then return false end
  if issecretvalue and (issecretvalue(msg) or issecretvalue(author)) then return false end
  local lineID = select(9, ...)
  local me = UnitName and UnitName("player")
  if author and me and (author == me or author:match("^([^%-]+)") == me) then return false end
  local text
  if lineID and cache.id == lineID then text = cache.text
  else
    local notes = P.Annotate(msg)
    text = notes and S(" |cff8a8a8a(" .. table.concat(notes, "; ") .. ")|r") or false
    cache.id, cache.text = lineID, text
  end
  if text then return false, msg .. text, author, ... end
  return false
end
P.Filter = filter

P.EVENTS = { "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER", "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID",
  "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING", "CHAT_MSG_GUILD", "CHAT_MSG_CHANNEL", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }

function P.Lookup(q)
  q = (q or ""):lower()
  local exact = P.Explain(q)
  if exact then say(("|cffffffff%s|r = %s%s"):format(q:upper(), exact, db.known[q] and " (ismered)" or "")); return 1 end
  local hits = {}
  for k, v in pairs(P.DICT) do
    if k:find(q, 1, true) == 1 or v:lower():find(q, 1, true) then hits[#hits + 1] = k end
  end
  table.sort(hits)
  if #hits == 0 then say(("nincs ilyen a szótárban: %s"):format(q)); return 0 end
  for i = 1, math.min(8, #hits) do say(("|cffffffff%s|r = %s"):format(hits[i]:upper(), P.DICT[hits[i]])) end
  if #hits > 8 then say(("...és még %d találat."):format(#hits - 8)) end
  return #hits
end

local ev = CreateFrame("Frame")
P.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, _, name)
  if name ~= "PugSzotar" then return end
  PugSzotarDB = P.Sanitize(PugSzotarDB)
  db = PugSzotarDB
  P.db = db
  if type(PugSzotarCharDB) ~= "table" then PugSzotarCharDB = {} end
  for _, e in ipairs(P.EVENTS) do AddChatFilter(e, filter) end
  -- "/szotar" csak ha más addon nem használja; "/pugszotar" mindig működik.
  if SLASH_PUGSZOTAR2 == nil and not P.SlashTaken("/szotar") then SLASH_PUGSZOTAR2 = "/szotar" end
end)

-- Mentett adatok: friss tábla, csak a jó típusú mezőkkel (a chatszűrő minden sorra ezekből számol).
local function num(v, lo, hi, def)
  if type(v) ~= "number" or v ~= v or v < lo or v > hi then return def end
  return v
end
function P.Sanitize(old)
  old = type(old) == "table" and old or {}
  local out = { on = old.on ~= false, always = old.always == true, ekezet = old.ekezet == true, known = {},
    cooldown = num(old.cooldown, 0, 86400, 600), max = math.floor(num(old.max, 1, 10, 2)),
    shown = math.floor(num(old.shown, 0, 1e12, 0)) }
  if type(old.known) == "table" then
    for k, v in pairs(old.known) do
      if type(k) == "string" and v == true and P.Explain(k) then out.known[k] = true end
    end
  end
  return out
end

function P.SlashTaken(cmd)
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.PUGSZOTAR then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "PUGSZOTAR" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

SLASH_PUGSZOTAR1 = "/pugszotar"
SlashCmdList.PUGSZOTAR = function(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd, rest = cmd:lower(), rest:lower()
  if cmd == "off" or cmd == "szunet" then
    PugSzotarCharDB.paused = true; say("szünetel ezen a karakteren. /szotar on a folytatáshoz.")
  elseif cmd == "on" or cmd == "folytat" then
    PugSzotarCharDB.paused = false; say("újra magyarázok ezen a karakteren.")
  elseif cmd == "" and P.Paused() then say("szünetel – /szotar on a folytatáshoz")
  elseif cmd == "ismerem" then
    if not P.Explain(rest) then say("ilyen szó nincs a szótárban: " .. rest); return end
    db.known[rest] = true; say(("%s: megjegyeztem, többé nem magyarázom."):format(rest:upper()))
  elseif cmd == "felejt" then db.known[rest] = nil; say(("%s: újra magyarázom."):format(rest:upper()))
  elseif cmd == "mindig" then db.always = not db.always; say(db.always and "minden előfordulást magyarázok." or "egy szót 10 percenként egyszer magyarázok.")
  elseif cmd == "ki" or cmd == "be" then db.on = cmd == "be"; say("magyarázatok: " .. (db.on and "be" or "ki"))
  elseif cmd == "ekezet" then db.ekezet = not db.ekezet; say(db.ekezet and "ő és ű betűk bekapcsolva" or "ő/ű helyett ö/ü (vagy telepítsd az Ékezetfixet)")
  elseif cmd == "tudom" or cmd == "lista" then
    local t = {}
    for k in pairs(db.known) do t[#t + 1] = k:upper() end
    table.sort(t)
    say(#t > 0 and ("ezeket már ismered (%d): %s"):format(#t, table.concat(t, ", ")) or "még egy szót sem jelöltél ismertnek.")
  elseif cmd == "" or cmd == "help" then
    local n = 0
    for _ in pairs(P.DICT) do n = n + 1 end
    say(("v%s: %d kifejezés, eddig %d magyarázat."):format(P.VERSION, n, db.shown or 0))
    say("/szotar <szó> (keresés) | ismerem <szó> | felejt <szó> | lista | mindig | ki | be (minden karakteren)")
    say("/szotar off – szünet ezen a karakteren | /szotar on – folytatás")
    if SLASH_PUGSZOTAR2 ~= "/szotar" then say("a /szotar-t már egy másik addon használja, írd ki: /pugszotar") end
  else
    P.Lookup(rest ~= "" and (cmd .. " " .. rest) or cmd)
  end
end
