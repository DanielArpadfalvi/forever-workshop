-- Gyorsmondat: magyarul választod ki, angolul megy ki.
-- Egy panel gombokkal ("Bocs, mennem kell", "Várjatok, iszom"), kattintásra a helyes angol
-- mondat megy a csoportnak (kazamatában az instance chatbe, raidben a raidnek, egyébként say).
-- Jobb klikk: beírja a chatbe szerkesztésre, nem küldi el. Saját mondatok: /gy add.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local G = {}
_G.Gyorsmondat = G
G.VERSION = "0.1.4"
local db

local function S(s)
  if (Ekezetfix and Ekezetfix.active) or (db and db.ekezet) then return s end
  return (s:gsub("ő", "ö"):gsub("ű", "ü"):gsub("Ő", "Ö"):gsub("Ű", "Ü"))
end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(S("|cffffb347Gyorsmondat:|r " .. msg)) end

-- { magyar felirat, angol mondat }. {t} = a célpontod neve (ha nincs, kimarad).
G.CATEGORIES = {
  { "Köszönés", {
    { "Sziasztok!", "Hi everyone!" },
    { "Köszi a csoportot!", "Thanks for the group!" },
    { "Köszi!", "Thanks, {t}!" },
    { "Szívesen", "You're welcome!" },
    { "Jó játékot!", "Have fun, everyone!" },
    { "Bocsi, nem beszélek jól angolul", "Sorry, my English is not very good. I'll do my best!" },
    { "Magyar vagyok", "I'm from Hungary." },
    { "Jó éjt, mentem!", "Good night, I'm off. Thanks for the run!" },
  } },
  { "Csoport", {
    { "Jöhetek?", "Can I join? Please invite me." },
    { "Hívj meg!", "Inv please." },
    { "Van még hely?", "Do you still have a free spot?" },
    { "Kell még ember?", "Do you need anyone else?" },
    { "Ki a tank?", "Who is tanking?" },
    { "Ki gyógyít?", "Who is healing?" },
    { "Én tankolok", "I can tank." },
    { "Én gyógyítok", "I can heal." },
    { "Ezt a questet csinálod?", "Are you on this quest too? Want to group up?" },
    { "Megosztod a questet?", "Can you share the quest, please?" },
    { "Hol találkozunk?", "Where should we meet?" },
    { "Megyek, úton vagyok", "On my way!" },
  } },
  { "Harc", {
    { "Várjatok, iszom", "Wait please, I need to drink (low mana)." },
    { "Elfogyott a manám", "I'm out of mana!" },
    { "Kész vagyok", "Ready!" },
    { "Mehet", "Let's go!" },
    { "Lassabban, kérlek", "Please slow down a bit, I can't keep up." },
    { "Ne húzz többet!", "Please don't pull more, we can't handle it." },
    { "Engem üt, segítsetek!", "It's on me, help!" },
    { "Ezt CC-zem", "I'll crowd-control this one." },
    { "Először ezt öljük", "Kill this one first." },
    { "Hol a tank?", "Where is the tank?" },
    { "Feltámasztanál?", "Can someone resurrect me, please?" },
    { "Bocs, az én hibám", "Sorry, my fault." },
  } },
  { "Zsákmány", {
    { "Need-elhetek rá?", "Can I need on this? It's an upgrade for me." },
    { "Nekem nem kell", "I don't need it, go ahead." },
    { "Kinek kell?", "Does anyone need this?" },
    { "Ez fejlesztés nekem", "This is an upgrade for me." },
    { "Csak greed", "Greed only for me." },
    { "Elcserélnéd?", "Would you trade it to me? I can pay." },
  } },
  { "Távozás", {
    { "Mindjárt jövök", "Brb, one minute please." },
    { "Itt vagyok", "Back, sorry!" },
    { "Mennem kell, bocs", "Sorry, I have to go. Thanks for the group!" },
    { "Még egy bosst vállalok", "I can stay for one more boss." },
    { "Kiesett a net", "Sorry, I got disconnected." },
    { "Laggol a gépem", "Sorry, I'm lagging." },
  } },
  { "Kereskedés", {
    { "Mennyiért adod?", "How much for it?" },
    { "Olcsóbban adnád?", "Would you take a lower price?" },
    { "Megveszem", "Deal, I'll buy it." },
    { "Drága", "Sorry, that's too expensive for me." },
    { "Elkészítenéd?", "Can you craft this for me? I have the mats." },
    { "Van nálam alapanyag", "I have all the materials." },
  } },
}

-- Mondat előkészítése: {t} cseréje a célpont nevére, vagy kihagyása.
function G.Fill(text, targetName)
  if targetName and targetName ~= "" then return (text:gsub("{t}", targetName)) end
  text = text:gsub(",? ?{t}", "")
  return (text:gsub("%s+([!%.%?,])", "%1"):gsub("%s%s+", " "))
end

local function targetName()
  if UnitExists and UnitExists("target") and UnitIsPlayer and UnitIsPlayer("target") then
    local n = UnitName("target")
    if n and not (issecretvalue and issecretvalue(n)) then return n end
  end
end

-- UTF-8-safe cut to n bytes: never ends in half a letter.
function G.Cut(s, n)
  if #s <= n then return s end
  local i = n
  while i > 0 do
    local b = s:byte(i + 1)
    if not b or b < 128 or b >= 192 then break end
    i = i - 1
  end
  -- byte i+1 starts a letter (or is ASCII): everything up to i is whole letters
  return s:sub(1, i)
end

-- 12.x: during a boss encounter the game blocks chat sent by addons.
local function chatLocked()
  local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not lock then return false end
  local ok, locked = pcall(lock)
  if not ok or (issecretvalue and issecretvalue(locked)) then return false end
  return locked == true
end
G.ChatLocked = chatLocked

-- Hová menjen: kazamatában instance chat, raidben raid, csoportban party, egyébként say.
function G.Channel()
  if IsInGroup and LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then return "INSTANCE_CHAT" end
  if IsInRaid and IsInRaid() then return "RAID" end
  if IsInGroup and IsInGroup() then return "PARTY" end
  return "SAY"
end

-- Csoportban azonnal megy a csoportnak. Egyedül soha nem küld magától /say-be: megnyitja a chatsort a mondattal,
-- és te döntöd el, elküldöd-e (Enter). / In a group it goes to the group; alone it never posts to /say by itself.
-- Harc közben (boss) a játék nem enged addonból üzenni: ilyenkor a chatsorba teszi, és te küldöd el.
-- Ha a játék mégsem küldi el, szól, és nem számolja elküldöttnek.
function G.Send(entry, fromClick)
  local channel = G.Channel()
  if channel == "SAY" then return G.Insert(entry, fromClick), "edit" end
  local text = G.Cut(G.Fill(entry[2], targetName()), 255)
  if text:find("{t}") or text == "" then return end
  if chatLocked() then
    if G.Insert(entry, fromClick, true) then
      say("harc közben a játék nem enged addonból üzenni: beírtam a chatsorba, nyomj Entert.")
    else
      say("harc közben a játék nem enged addonból üzenni. Nem ment ki semmi, próbáld újra a harc után.")
    end
    return nil, "locked"
  end
  if not pcall(SendChatMessage, text, channel) then
    say("a játék nem küldte el az üzenetet.")
    return nil, "failed"
  end
  db.sent = (db.sent or 0) + 1
  return text
end

-- Az aktív vagy a küldésre kiválasztott chatsorban lévő, még el nem küldött szöveg.
local function typedText()
  local U = ChatFrameUtil
  local fns = { (U and U.GetActiveWindow) or _G.ChatEdit_GetActiveWindow, (U and U.ChooseBoxForSend) or _G.ChatEdit_ChooseBoxForSend }
  for i = 1, 2 do
    if fns[i] then
      local okB, box = pcall(fns[i])
      if okB and type(box) == "table" and type(box.GetText) == "function" then
        local okT, t = pcall(box.GetText, box)
        if not okT or (issecretvalue and issecretvalue(t)) or (type(t) == "string" and t:find("%S")) then return true end
      end
    end
  end
  return false
end

-- Kattintásra nem írja felül, amit már begépeltél a chatsorba (parancsból a sorban maga a parancs áll).
function G.Insert(entry, fromClick, quiet)
  local text = G.Cut(G.Fill(entry[2], targetName()), 255)
  if fromClick and typedText() then
    if not quiet then say("a chatsorodban már van szöveg: küldd el vagy töröld, és kattints újra.") end
    return nil
  end
  local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or _G.ChatFrame_OpenChat
  if not open or not pcall(open, text) then
    if not quiet then say("nem sikerült megnyitni a chatsort.") end
    return nil
  end
  return text
end

function G.All()
  local out = {}
  for _, c in ipairs(G.CATEGORIES) do for _, e in ipairs(c[2]) do out[#out + 1] = e end end
  for _, e in ipairs(db.custom) do out[#out + 1] = e end
  return out
end

-- Gépelt kereséshez: ékezet és kis-nagybetű nélkül.
local ACC = { ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ö"] = "o", ["ő"] = "o", ["ú"] = "u", ["ü"] = "u", ["ű"] = "u",
  ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ö"] = "o", ["Ő"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ű"] = "u" }
local function norm(s) return (s:gsub("[\195\197][\128-\191]", function(c) return ACC[c] or c end):lower()) end
G.norm = norm

-- Pontos egyezés írásjelek nélkül ("köszi" = "Köszi!"); részlet csak 3 betűtől, hogy egy "a" ne küldjön el bármit.
local function bare(s) return (norm(s):gsub("[%p%s]+$", ""):gsub("^[%p%s]+", "")) end
function G.Find(q)
  q = bare(q)
  if q == "" then return nil end
  local all = G.All()
  for _, e in ipairs(all) do if bare(e[1]) == q then return e end end
  if #q < 3 then return nil end
  for _, e in ipairs(all) do if norm(e[1]):find(q, 1, true) then return e end end
end

G.CHANNEL_NAMES = { INSTANCE_CHAT = "az instance", RAID = "a raid", PARTY = "a party" }

-- Panel -------------------------------------------------------------------------------------------
local win
local PER = 12
G.PER = PER

local function showCategory(i, page)
  if win.cat ~= i then page = page or 1 end
  win.cat = i
  local list = i <= #G.CATEGORIES and G.CATEGORIES[i][2] or db.custom
  local pages = math.max(1, math.ceil(#list / PER))
  page = math.min(math.max(page or win.page or 1, 1), pages)
  win.page = page
  if win.next then
    win.next:SetShown(pages > 1)
    win.next:SetText(("%d/%d >"):format(page, pages))
  end
  for n = 1, PER do
    local b, e = win.buttons[n], list[(page - 1) * PER + n]
    b.entry = e
    if e then b:SetText(S(e[1])); b:Show() else b:Hide() end
  end
  for n, t in ipairs(win.tabs) do if t.LockHighlight then if n == i then t:LockHighlight() else t:UnlockHighlight() end end end
  win.empty:SetShown(#list == 0)
end
G.ShowCategory = function(i, page) if win then showCategory(i, page) end end

function G.Window()
  if win then win:SetShown(not win:IsShown()); return win end
  win = CreateFrame("Frame", "GyorsmondatFrame", UIParent, "BasicFrameTemplateWithInset")
  win:SetSize(474, 300); win:SetPoint("CENTER", 300, 0); win:SetFrameStrata("HIGH")
  win:SetMovable(true); win:EnableMouse(true); win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
  if UISpecialFrames then tinsert(UISpecialFrames, "GyorsmondatFrame") end
  win.title = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  win.title:SetPoint("TOP", 0, -5); win.title:SetText(S("Gyorsmondat - kattints, és angolul megy ki"))
  win.tabs = {}
  local names = {}
  for _, c in ipairs(G.CATEGORIES) do names[#names + 1] = c[1] end
  names[#names + 1] = "Saját"
  for i, name in ipairs(names) do
    local t = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    t:SetSize(64, 20); t:SetPoint("TOPLEFT", 10 + (i - 1) * 66, -28); t:SetText(S(name))
    t:SetScript("OnClick", function() showCategory(i) end)
    win.tabs[i] = t
  end
  win.buttons = {}
  for n = 1, PER do
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    local col, row = (n - 1) % 2, math.floor((n - 1) / 2)
    b:SetSize(222, 24); b:SetPoint("TOPLEFT", 12 + col * 226, -56 - row * 28)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", function(self, mouse)
      if not self.entry then return end
      if mouse == "RightButton" then G.Insert(self.entry, true) else G.Send(self.entry, true) end
    end)
    b:SetScript("OnEnter", function(self)
      if not self.entry or not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(G.Fill(self.entry[2], targetName()), 1, 1, 1, true)
      local ch = G.Channel()
      local left = ch == "SAY" and "Bal klikk: beírja a chatsorba (egyedül nem küld magától, Enterrel te küldöd el)."
        or ("Bal klikk: küldés " .. (G.CHANNEL_NAMES[ch] or ch) .. " chatbe.")
      GameTooltip:AddLine(S(left .. " Jobb klikk: szerkesztés."), 0.6, 0.6, 0.6, true)
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    win.buttons[n] = b
  end
  win.next = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
  win.next:SetSize(60, 20); win.next:SetPoint("BOTTOMRIGHT", -10, 8)
  win.next:SetScript("OnClick", function()
    local list = win.cat <= #G.CATEGORIES and G.CATEGORIES[win.cat][2] or db.custom
    local pages = math.max(1, math.ceil(#list / PER))
    showCategory(win.cat, win.page % pages + 1)
  end)
  win.empty = win:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  win.empty:SetPoint("CENTER", 0, -10)
  win.empty:SetText(S("Még nincs saját mondatod.\n/gy add Felirat = English sentence"))
  showCategory(1)
  win:Show()
  return win
end

local ev = CreateFrame("Frame")
G.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:SetScript("OnEvent", function(_, _, name)
  if name ~= "Gyorsmondat" then return end
  GyorsmondatDB = G.Sanitize(GyorsmondatDB)
  db = GyorsmondatDB
  G.db = db
  -- "/gy" csak ha más addon nem használja; "/gyorsmondat" mindig működik.
  if SLASH_GYORSMONDAT2 == nil and not G.SlashTaken("/gy") then SLASH_GYORSMONDAT2 = "/gy" end
end)

-- Mentett adatok: csak a jó típusú mezők maradnak; a saját mondatok közül a hibásak kimaradnak.
function G.Sanitize(old)
  old = type(old) == "table" and old or {}
  local out = { custom = {}, ekezet = old.ekezet == true, sent = 0 }
  if type(old.sent) == "number" and old.sent == old.sent and old.sent >= 0 and old.sent < 1e12 then out.sent = math.floor(old.sent) end
  if type(old.custom) == "table" then
    for _, e in ipairs(old.custom) do
      if type(e) == "table" and type(e[1]) == "string" and type(e[2]) == "string" and e[1]:find("%S") and e[2]:find("%S") then
        out.custom[#out.custom + 1] = { (e[1]:gsub("|", "")), G.Cut((e[2]:gsub("|", "/")), 255) }
      end
    end
  end
  return out
end

function G.SlashTaken(cmd)
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.GYORSMONDAT then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "GYORSMONDAT" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

SLASH_GYORSMONDAT1 = "/gyorsmondat"
SlashCmdList.GYORSMONDAT = function(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  local c = cmd:lower()
  if c == "add" then
    local label, text = rest:match("^(.-)%s*=%s*(.+)$")
    if not label or label == "" then say("így add meg: /gy add Felirat = English sentence"); return end
    -- a "|" would break the chat message; the game allows 255 characters
    label, text = label:gsub("|", ""), text:gsub("|", "/")
    text = G.Cut(text, 255)
    for _, e in ipairs(db.custom) do if norm(e[1]) == norm(label) then e[2] = text; say("frissítve: " .. e[1]); return end end
    db.custom[#db.custom + 1] = { label, text }
    say(("hozzáadva a Saját fülhöz: %s = %s"):format(label, text))
    if win and win.cat == #G.CATEGORIES + 1 then showCategory(win.cat, win.page) end
  elseif c == "del" or c == "torol" then
    for i, e in ipairs(db.custom) do if norm(e[1]) == norm(rest) then table.remove(db.custom, i); say("törölve: " .. e[1]); return end end
    say("nincs ilyen saját mondat: " .. rest)
  elseif c == "ekezet" then db.ekezet = not db.ekezet; say(db.ekezet and "ő és ű betűk bekapcsolva" or "ő/ű helyett ö/ü (vagy telepítsd az Ékezetfixet)")
  elseif c == "help" then
    say("v" .. G.VERSION .. ": /gy (panel) | /gy <felirat része> (küldés, pl. /gy iszom) | add Felirat = English | del Felirat | ekezet")
    if SLASH_GYORSMONDAT2 ~= "/gy" then say("a /gy-t már egy másik addon használja, írd ki: /gyorsmondat") end
  elseif c == "" then G.Window()
  else
    local q = rest ~= "" and (cmd .. " " .. rest) or cmd
    local e = G.Find(q)
    if e then G.Send(e) else say("nincs ilyen mondat: " .. q .. ". A panel: /gy") end
  end
end
