-- Magyar LFG: csoportkereső a magyar játékosoknak.
-- Egy közös csatornán (MagyarLFG) a hirdetések szabott formában mennek ki, így az addon
-- rendezett listába teszi őket: mit, milyen szerepre, milyen szinten, hány fővel, mióta.
-- Addon nélkül is olvasható, mert sima chatüzenet. Csak kattintásra vagy parancsra küld.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

-- The 12.x client moved ChatFrame_AddMessageEventFilter to ChatFrameUtil; the old name is only a
-- deprecation fallback (loadDeprecationFallbacks), so ChatFrameUtil is tried first.
local function AddChatFilter(event, fn)
  local add = (ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter) or ChatFrame_AddMessageEventFilter
  if add then add(event, fn) return true end
  return false
end

local L = {}
_G.MagyarLFG = L
L.VERSION = "0.1.6"
L.CHANNEL = "MagyarLFG"
L.TAG = "[MLFG]"
local DEFAULTS = { autojoin = true, hide = true, notify = true, sound = true, roles = {}, ttl = 1800, ekezet = false }
local db
L.list = {}      -- [szerző] = hirdetés
local lastPost = -1000

local function S(s)
  if (Ekezetfix and Ekezetfix.active) or (db and db.ekezet) then return s end
  return (s:gsub("ő", "ö"):gsub("ű", "ü"):gsub("Ő", "Ö"):gsub("Ű", "Ü"))
end
local function say(msg) DEFAULT_CHAT_FRAME:AddMessage(S("|cff47a447Magyar LFG:|r " .. msg)) end
local function short(name) return (name or ""):match("^([^%-]+)") or name end
-- /mlfg ki: szünetel ezen a karakteren (nincs értesítés, hang, automatikus belépés); a hirdetéseket csendben gyűjti.
local function paused() return MagyarLFGCharDB and MagyarLFGCharDB.paused and true or false end
L.IsPaused = paused

-- Ékezetek nélküli kisbetűs alak a mezőnevek felismeréséhez.
local ACC = { ["á"] = "a", ["é"] = "e", ["í"] = "i", ["ó"] = "o", ["ö"] = "o", ["ő"] = "o", ["ú"] = "u", ["ü"] = "u", ["ű"] = "u",
  ["Á"] = "a", ["É"] = "e", ["Í"] = "i", ["Ó"] = "o", ["Ö"] = "o", ["Ő"] = "o", ["Ú"] = "u", ["Ü"] = "u", ["Ű"] = "u" }
local function norm(s)
  s = s:gsub("[\195\197][\128-\191]", function(c) return ACC[c] or c end)
  return s:lower()
end
L.norm = norm

-- Szerepek: a hirdetésben magyarul, a gépnek egységesen.
L.ROLES = { tank = "tank", heal = "heal", healer = "heal", gyogyito = "heal", dps = "dps", dd = "dps", sebzo = "dps" }
L.ROLE_LABEL = { tank = "tank", heal = "heal", dps = "dps" }
local function parseRoles(s)
  local out, seen = {}, {}
  for w in norm(s or ""):gmatch("[%a]+") do
    local r = L.ROLES[w]
    if r and not seen[r] then seen[r] = true; out[#out + 1] = r end
  end
  return out
end
L.parseRoles = parseRoles

-- Formátum:
--   [MLFG] Csoport: Deadmines | Keresünk: tank, heal | Szint: 18-22 | Létszám: 3/5 | megjegyzés
--   [MLFG] Játékos: Deadmines | Szerep: heal | Szint: 20 | megjegyzés
--   [MLFG] Betelt
function L.Parse(msg)
  if type(msg) ~= "string" then return nil end
  local body = msg:match("^%s*%[MLFG%]%s*(.-)%s*$")
  if not body then return nil end
  if norm(body):match("^betelt") then return { kind = "closed" } end
  local e = { need = {}, note = "" }
  local notes = {}
  for part in (body .. "|"):gmatch("%s*(.-)%s*|") do
    local key, val = part:match("^([^:]+):%s*(.*)$")
    local k = key and norm(key)
    if k == "csoport" then e.kind = "group"; e.goal = val
    elseif k == "jatekos" then e.kind = "player"; e.goal = val
    elseif k == "keresunk" or k == "szerep" then e.need = parseRoles(val)
    elseif k == "szint" then e.level = val
    elseif k == "letszam" then e.size = val
    elseif part ~= "" then notes[#notes + 1] = part end
  end
  if not e.kind or not e.goal or e.goal == "" then return nil end
  e.note = table.concat(notes, " | ")
  return e
end

-- "|" would break the message (and the field separator), so it becomes "/".
local function clean(s) return ((s or ""):gsub("|", "/")) end
-- cut to at most n bytes without splitting an accented letter (a letter that fits whole is kept)
local function cut(s, n)
  if #s <= n then return s end
  if n <= 0 then return "" end
  s = s:sub(1, n)
  local i = n
  while i > 0 do
    local b = s:byte(i)
    if b < 128 then return s end            -- ends on a plain ASCII byte
    if b >= 192 then break end              -- found the lead byte of the last letter
    i = i - 1
  end
  if i == 0 then return s end
  local lead = s:byte(i)
  local need = lead >= 240 and 4 or lead >= 224 and 3 or 2
  if n - i + 1 < need then return s:sub(1, i - 1) end
  return s
end
L.Cut = cut
L.GOAL_MAX = 80

function L.Format(kind, goal, roles, level, size, note)
  local labels = {}
  for _, r in ipairs(roles or {}) do labels[#labels + 1] = L.ROLE_LABEL[r] or r end
  local parts
  if kind == "group" then
    parts = { "Csoport: " .. cut(clean(goal), L.GOAL_MAX) }
    if #labels > 0 then parts[#parts + 1] = "Keresünk: " .. table.concat(labels, ", ") end
    if level and level ~= "" then parts[#parts + 1] = "Szint: " .. level end
    if size and size ~= "" then parts[#parts + 1] = "Létszám: " .. size end
  else
    parts = { "Játékos: " .. cut(clean(goal), L.GOAL_MAX) }
    if #labels > 0 then parts[#parts + 1] = "Szerep: " .. table.concat(labels, ", ") end
    if level and level ~= "" then parts[#parts + 1] = "Szint: " .. level end
  end
  local text = L.TAG .. " " .. table.concat(parts, " | ")
  if note and note ~= "" then
    -- the game allows 255 characters: the note is shortened to fit
    local room = 255 - #text - 3
    note = clean(note)
    note = cut(note, room)
    if note ~= "" then text = text .. " | " .. note end
  end
  return cut(text, 255)
end

local function matchesMyRole(e)
  if e.kind ~= "group" then return false end
  for _, r in ipairs(e.need) do if db.roles[r] then return true end end
  return false
end

function L.Receive(msg, author)
  local e = L.Parse(msg)
  if not e or not author or author == "" then return nil end
  if e.kind == "closed" then L.list[author] = nil; L.Refresh(); return e end
  -- a hand-typed line may be longer than ours: keep the shown goal short (whole letters only)
  e.goal = cut(e.goal, L.GOAL_MAX)
  e.author = author
  L.Prune()
  e.t = time()
  local isNew = not L.list[author] or L.list[author].goal ~= e.goal
  L.list[author] = e
  local me = UnitName and UnitName("player")
  if db.notify and not paused() and isNew and short(author) ~= me then
    local fit = matchesMyRole(e)
    if e.kind == "group" then
      say(("%s|Hplayer:%s|h[%s]|h csoportot visz: |cffffffff%s|r%s. /mlfg"):format(fit and "|cff7cff7c(Neked szól!)|r " or "",
        author, short(author), e.goal, #e.need > 0 and (" - keres: " .. table.concat(e.need, ", ")) or ""))
    else
      say(("|Hplayer:%s|h[%s]|h csoportot keres: |cffffffff%s|r%s. /mlfg"):format(author, short(author), e.goal,
        #e.need > 0 and (" (" .. table.concat(e.need, ", ") .. ")") or ""))
    end
    if fit and db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.READY_CHECK) or 8960) end
  end
  L.Refresh()
  return e
end

function L.Prune()
  local now = time()
  for k, e in pairs(L.list) do if now - e.t > db.ttl then L.list[k] = nil end end
end

function L.Sorted()
  L.Prune()
  local out = {}
  for _, e in pairs(L.list) do out[#out + 1] = e end
  table.sort(out, function(a, b)
    local fa, fb = matchesMyRole(a), matchesMyRole(b)
    if fa ~= fb then return fa end
    return a.t > b.t
  end)
  return out
end

local function plain(v) return type(v) == "string" and not (issecretvalue and issecretvalue(v)) and v or nil end
local function isOurChannel(...)
  -- a hidden (secret) channel name is not ours: comparing it would raise an error
  local base = plain(select(9, ...))
  local full = plain(select(4, ...))
  if base and base:lower() == L.CHANNEL:lower() then return true end
  return full ~= nil and full:lower():find(L.CHANNEL:lower(), 1, true) ~= nil
end
L.isOurChannel = isOurChannel

-- Küldés ------------------------------------------------------------------------------------------
function L.ChannelIndex()
  local id = GetChannelName and GetChannelName(L.CHANNEL)
  if type(id) == "number" and id > 0 then return id end
end

function L.Send(text, urgent)
  local id = L.ChannelIndex()
  if not id then
    say("még nem vagy bent a csatornában. Belépek, utána próbáld újra.")
    L.Join(); return false
  end
  local now = GetTime()
  -- a "Betelt" (full) notice always goes out at once: it ends your own ad
  if not urgent and now - lastPost < 30 then
    say(("várj még %d mp-et a következő hirdetésig."):format(math.ceil(30 - (now - lastPost)))); return false
  end
  local lockdown = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if lockdown then
    local okL, locked = pcall(lockdown)
    if not okL or locked then say("a játék most nem enged chatüzenetet küldeni. Próbáld újra kicsit később."); return false end
  end
  if not pcall(SendChatMessage, text, "CHANNEL", nil, id) then
    say("a hirdetést nem sikerült elküldeni. Próbáld újra.")
    return false
  end
  if not urgent then lastPost = now end
  return true
end

local function groupSize()
  local n = GetNumGroupMembers and GetNumGroupMembers() or 0
  return n > 0 and n or 1
end

function L.PostGroup(goal, roles, note)
  if not goal or goal == "" then say("mit viszel? /mlfg csoport Deadmines tank heal"); return end
  local lvl = UnitLevel and UnitLevel("player") or 0
  -- WoW: Forever caps at level 60 (even if the client reports a higher maximum)
  local level = lvl > 0 and ("%d-%d"):format(math.max(1, math.min(lvl, 60) - 3), math.min(60, lvl + 3)) or ""
  local max = (IsInRaid and IsInRaid()) and 40 or 5
  return L.Send(L.Format("group", goal, roles, level, ("%d/%d"):format(groupSize(), max), note))
end

function L.PostPlayer(goal, roles, note)
  if not goal or goal == "" then say("mire keresel csoportot? /mlfg keresek Deadmines heal"); return end
  if #roles == 0 then for r in pairs(db.roles) do roles[#roles + 1] = r end table.sort(roles) end
  local lvl = UnitLevel and UnitLevel("player") or 0
  return L.Send(L.Format("player", goal, roles, lvl > 0 and tostring(lvl) or "", nil, note))
end

function L.Close() return L.Send(L.TAG .. " Betelt", true) end

function L.Join()
  if JoinChannelByName then pcall(JoinChannelByName, L.CHANNEL) end
end

-- Jelentkezés: a suttogást csak előkészíti, az Enter a tiéd.
function L.Apply(e)
  if not e then return end
  -- OpenChat would overwrite text you have typed but not sent yet
  local U = ChatFrameUtil
  local getters = { (U and U.GetActiveWindow) or ChatEdit_GetActiveWindow, (U and U.ChooseBoxForSend) or ChatEdit_ChooseBoxForSend }
  for i = 1, 2 do
    local fn = getters[i]
    local okB, box = false, nil
    if type(fn) == "function" then okB, box = pcall(fn) end
    if okB and type(box) == "table" and type(box.GetText) == "function" then
      local okT, t = pcall(box.GetText, box)
      if not okT or (issecretvalue and issecretvalue(t)) or (type(t) == "string" and t:find("%S")) then
        say("a chatablakban szöveg van. Előbb küldd el vagy töröld, aztán kattints újra.")
        return
      end
    end
  end
  local roles = {}
  for r in pairs(db.roles) do roles[#roles + 1] = r end
  table.sort(roles)
  local text
  if e.kind == "group" then
    text = ("Szia! Láttam a hirdetésed (%s), jönnék%s."):format(e.goal, #roles > 0 and (" " .. table.concat(roles, "/") .. "-ként") or "")
  else
    text = ("Szia! Láttam, hogy csoportot keresel (%s). Nálunk van hely, jössz?"):format(e.goal)
  end
  -- the 12.x client moved ChatFrame_OpenChat to ChatFrameUtil.OpenChat
  local open = ChatFrame_OpenChat or (ChatFrameUtil and ChatFrameUtil.OpenChat)
  if open then open(("/w %s %s"):format(e.author, text)) end
  return text
end

-- Ablak -------------------------------------------------------------------------------------------
local win
local ROWS = 9

local function age(t)
  local m = math.floor((time() - t) / 60)
  if m < 1 then return "most" end
  return m .. " perce"
end

function L.Refresh()
  if not win or not win:IsShown() then return end
  local list = L.Sorted()
  for i = 1, ROWS do
    local row, e = win.rows[i], list[i]
    row.entry = e
    if e then
      local fit = matchesMyRole(e)
      local who = short(e.author)
      local what = e.kind == "group" and "|cff7cc7ffCSOPORT|r" or "|cffffd27cJÁTÉKOS|r"
      local need = #e.need > 0 and table.concat(e.need, ", ") or "-"
      row.text:SetText(S(("%s%s |cffffffff%s|r  %s: %s  %s%s  |cff999999%s, %s|r"):format(
        fit and "|cff7cff7c>|r " or "", what, e.goal, e.kind == "group" and "keres" or "szerep", need,
        e.level and ("szint " .. e.level .. "  ") or "", e.size and (e.size .. "  ") or "", who, age(e.t))))
      row.btn:SetShown(who ~= (UnitName and UnitName("player")))   -- no "apply" on your own ad
      row:Show()
    else
      row:Hide()
    end
  end
  win.empty:SetShown(#list == 0)
  local id = L.ChannelIndex()
  win.status:SetText(S(id and ("Csatorna: /%d %s"):format(id, L.CHANNEL) or "Nem vagy bent a csatornában - kattints a Belépés gombra."))
end

local function button(parent, label, w, x, y, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 22); b:SetPoint("BOTTOMLEFT", x, y); b:SetText(S(label)); b:SetScript("OnClick", fn)
  return b
end

local function editbox(parent, w, x, y, label)
  local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
  e:SetSize(w, 20); e:SetPoint("BOTTOMLEFT", x, y); e:SetAutoFocus(false)
  local l = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  l:SetPoint("BOTTOMLEFT", e, "TOPLEFT", -2, 2); l:SetText(S(label))
  return e
end

function L.Window()
  if win then win:SetShown(not win:IsShown()); L.Refresh(); return win end
  win = CreateFrame("Frame", "MagyarLFGFrame", UIParent, "BasicFrameTemplateWithInset")
  win:SetSize(520, 380); win:SetPoint("CENTER"); win:SetFrameStrata("HIGH")
  win:SetMovable(true); win:EnableMouse(true); win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving); win:SetScript("OnDragStop", win.StopMovingOrSizing)
  if UISpecialFrames then tinsert(UISpecialFrames, "MagyarLFGFrame") end
  win.title = win:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  win.title:SetPoint("TOP", 0, -5); win.title:SetText(S("Magyar LFG - magyar csoportok"))
  win.rows = {}
  for i = 1, ROWS do
    local row = CreateFrame("Button", nil, win)
    row:SetSize(490, 20); row:SetPoint("TOPLEFT", 14, -30 - (i - 1) * 22)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", 2, 0); row.text:SetWidth(400); row.text:SetJustifyH("LEFT")
    row.btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.btn:SetSize(80, 18); row.btn:SetPoint("RIGHT", 0, 0); row.btn:SetText(S("Jelentkezem"))
    row.btn:SetScript("OnClick", function() L.Apply(row.entry) end)
    win.rows[i] = row
  end
  win.empty = win:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  win.empty:SetPoint("TOP", 0, -80); win.empty:SetText(S("Most nincs hirdetés. Adj fel egyet lent!"))
  win.status = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  win.status:SetPoint("BOTTOMLEFT", 16, 112)

  -- Hirdetés feladása
  win.goal = editbox(win, 150, 20, 72, "Cél (pl. Deadmines, quest, raid)")
  win.note = editbox(win, 200, 186, 72, "Megjegyzés (nem kötelező)")
  win.checks = {}
  local x = 400
  for _, r in ipairs({ "tank", "heal", "dps" }) do
    local c = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
    c:SetSize(22, 22); c:SetPoint("BOTTOMLEFT", x, 70)
    local l = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    l:SetPoint("BOTTOM", c, "TOP", 0, 0); l:SetText(r)
    win.checks[r] = c; x = x + 34
  end
  local function roles()
    local out = {}
    for _, r in ipairs({ "tank", "heal", "dps" }) do if win.checks[r]:GetChecked() then out[#out + 1] = r end end
    return out
  end
  button(win, "Csoportot viszek", 130, 16, 38, function() L.PostGroup(win.goal:GetText(), roles(), win.note:GetText()) end)
  button(win, "Csoportot keresek", 130, 150, 38, function() L.PostPlayer(win.goal:GetText(), roles(), win.note:GetText()) end)
  button(win, "Betelt", 70, 284, 38, function() L.Close() end)
  button(win, "Belépés", 70, 358, 38, function() L.Join(); C_Timer.After(1, L.Refresh) end)
  win.hint = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  win.hint:SetPoint("BOTTOMLEFT", 18, 16)
  win.hint:SetText(S("Csoportnál a pipa = kit keresel, keresésnél = mit játszol. A hirdetés 30 percig él."))
  win:Show()
  L.Refresh()
  return win
end

-- Események és chatszűrő ------------------------------------------------------------------------------
local function filter(_, event, msg, author, ...)
  if not db or not db.hide or type(msg) ~= "string" then return false end
  if issecretvalue and issecretvalue(msg) then return false end
  if isOurChannel(msg, author, ...) and msg:find("^%s*%[MLFG%]") then return true end
  return false
end
L.Filter = filter

local ev = CreateFrame("Frame")
L.events = ev
for _, e in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "CHAT_MSG_CHANNEL" }) do ev:RegisterEvent(e) end
ev:SetScript("OnEvent", function(_, event, msg, author, ...)
  if event == "PLAYER_LOGIN" then
    -- the short /mlfg only when the game or another addon does not use it (every addon has loaded by now)
    if SLASH_MAGYARLFG2 == nil and L.SlashFree("/mlfg") then SLASH_MAGYARLFG2 = "/mlfg" end
    return
  end
  if event == "ADDON_LOADED" then
    if msg ~= "MagyarLFG" then return end
    if type(MagyarLFGDB) ~= "table" then MagyarLFGDB = {} end
    db = MagyarLFGDB
    -- damaged or foreign saved values fall back to the defaults
    for k, v in pairs(DEFAULTS) do if type(db[k]) ~= type(v) then db[k] = type(v) == "table" and {} or v end end
    local roles = {}
    for _, r in pairs(L.ROLES) do if db.roles[r] == true then roles[r] = true end end
    db.roles = roles
    if db.ttl < 60 or db.ttl > 7200 then db.ttl = DEFAULTS.ttl end
    L.db = db
    if type(MagyarLFGCharDB) ~= "table" then MagyarLFGCharDB = {} end
    AddChatFilter("CHAT_MSG_CHANNEL", filter)
  elseif not db then return
  elseif event == "PLAYER_ENTERING_WORLD" then
    if db.autojoin and not paused() and not L.ChannelIndex() then C_Timer.After(6, function() if not paused() then L.Join() end end) end
  elseif event == "CHAT_MSG_CHANNEL" then
    if issecretvalue and (issecretvalue(msg) or issecretvalue(author)) then return end
    if isOurChannel(msg, author, ...) then L.Receive(msg, author) end
  end
end)
if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(30, function() if db then L.Refresh() end end) end

-- Is a slash command free (not used by the game or another addon)?
function L.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.MAGYARLFG then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "MAGYARLFG" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

SLASH_MAGYARLFG1 = "/magyarlfg"
SlashCmdList.MAGYARLFG = function(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = norm(cmd)
  local function split(s)
    -- "Deadmines tank heal - megjegyzés": a szerepek a cél végéről, a " - " utáni rész megjegyzés.
    local main, note = s:match("^(.-)%s+%-%s+(.*)$")
    main = main or s
    local words, roles = {}, {}
    for w in main:gmatch("%S+") do
      local r = L.ROLES[norm(w)]
      if r then roles[#roles + 1] = r else words[#words + 1] = w end
    end
    return table.concat(words, " "), roles, note
  end
  if cmd == "off" or cmd == "ki" or cmd == "pause" then
    MagyarLFGCharDB.paused = true
    if win then win:Hide() end
    say("szünetel ezen a karakteren. /mlfg on: újra bekapcsol.")
  elseif cmd == "on" or cmd == "be" or cmd == "resume" then
    MagyarLFGCharDB.paused = nil
    say("újra bekapcsolva.")
  elseif cmd == "" and paused() then
    say("szünetel – /mlfg on a folytatáshoz")
  elseif cmd == "hang" or cmd == "sound" then
    db.sound = not db.sound; say("hang, ha a te szerepedet keresik: " .. (db.sound and "be" or "ki"))
  elseif cmd == "csoport" or cmd == "viszek" then L.PostGroup(split(rest))
  elseif cmd == "keresek" or cmd == "lfg" then L.PostPlayer(split(rest))
  elseif cmd == "betelt" then L.Close()
  elseif cmd == "join" or cmd == "belepes" then L.Join(); say("belépés a " .. L.CHANNEL .. " csatornába.")
  elseif cmd == "szerepem" then
    db.roles = {}
    for _, r in ipairs(parseRoles(rest)) do db.roles[r] = true end
    local t = {}
    for r in pairs(db.roles) do t[#t + 1] = r end
    table.sort(t)
    say(#t > 0 and ("szereped: %s. Ha ilyet keresnek, szólok."):format(table.concat(t, ", ")) or "szerep törölve. Megadás: /mlfg szerepem heal dps")
  elseif cmd == "csend" then db.notify = not db.notify; say("értesítés új hirdetésről: " .. (db.notify and "be" or "ki"))
  elseif cmd == "nyers" then db.hide = not db.hide; say("a nyers [MLFG] sorok a chatben: " .. (db.hide and "rejtve" or "látszanak"))
  elseif cmd == "ekezet" then db.ekezet = not db.ekezet; say(db.ekezet and "ő és ű betűk bekapcsolva" or "ő/ű helyett ö/ü (vagy telepítsd az Ékezetfixet)")
  elseif cmd == "autojoin" then
    db.autojoin = not db.autojoin
    say("automatikus belépés a " .. L.CHANNEL .. " csatornába: " .. (db.autojoin and "be" or "ki (belépni: /mlfg join)"))
  elseif cmd == "help" then
    if SLASH_MAGYARLFG2 == nil then say("az /mlfg-t egy másik addon használja, itt a /magyarlfg működik.") end
    say("v" .. L.VERSION .. ": /mlfg (ablak) | csoport <cél> [tank heal dps] [- megj] | keresek <cél> [szerep] | betelt | szerepem <szerepek> | join | autojoin | csend | nyers")
    say("/mlfg off | on: szünet vagy újraindítás ezen a karakteren | hang: hangjelzés ki/be | ekezet: ő/ű betűk")
  else L.Window() end
end
