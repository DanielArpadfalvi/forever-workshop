-- Ékezetfix: ő és ű a chatben, a tooltipeken és a neveken.
-- A játék alap betűtípusaiból hiányzik az ő/ű (Ő/Ű), ezért a magyar szöveg hibásan jelenik meg.
-- Az addon egy szabad licencű (SIL OFL) betűtípusra cseréli a fontot ott, ahol magyar szöveg
-- szokott lenni: chat, tooltip, névtáblák. A teljes felület cseréje külön kapcsolható.

local EF = {}
_G.Ekezetfix = EF
EF.VERSION = "0.1.2"
local PATH = "Interface\\AddOns\\Ekezetfix\\fonts\\"
EF.FONTS = { text = PATH .. "Carlito-Regular.ttf", bold = PATH .. "FiraSans-Medium.ttf" }
EF.SAMPLE = "Árvíztűrő tükörfúrógép - ŐŰ őű"
local DEFAULTS = { chat = true, tooltip = true, names = true, ui = false, scale = 1.0 }
local db

-- Csoportonként a játék betű-objektumai. "bold" a címekhez és nevekhez, "text" a folyó szöveghez.
EF.GROUPS = {
  chat = { text = { "ChatFontNormal", "ChatFontSmall", "ChatFontLarge", "ChatBubbleFont" } },
  tooltip = { text = { "GameTooltipText", "GameTooltipTextSmall", "Tooltip_Med", "Tooltip_Small" },
              bold = { "GameTooltipHeaderText" } },
  names = { bold = { "SystemFont_NamePlate", "SystemFont_NamePlateFixed", "SystemFont_LargeNamePlate",
                     "SystemFont_LargeNamePlateFixed", "SystemFont_NamePlateCastBar" } },
}
EF.LABEL = { chat = "chat", tooltip = "tooltip", names = "névtáblák", ui = "teljes felület" }

local orig = {}   -- [betű-objektum neve] = { file, size, flags }
EF.orig = orig

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff6fc2ffÉkezetfix:|r " .. msg) end

-- Ezen a karakteren kikapcsolva (/ekezet off): az eredeti betűk maradnak.
function EF.Paused() return type(EkezetfixCharDB) == "table" and EkezetfixCharDB.paused == true end

local function setObj(name, which)
  local o = _G[name]
  if type(o) ~= "table" or not o.GetFont or not o.SetFont then return false end
  local file, size, flags = o:GetFont()
  if not orig[name] then
    if not size then return false end
    orig[name] = { file, size, flags or "" }
  end
  local b = orig[name]
  return (pcall(o.SetFont, o, EF.FONTS[which], b[2] * (db.scale or 1), b[3]))
end

local function restoreObj(name)
  local o, b = _G[name], orig[name]
  if type(o) == "table" and b and o.SetFont then pcall(o.SetFont, o, b[1], b[2], b[3]) end
end

local function eachInGroup(group, fn)
  for which, list in pairs(EF.GROUPS[group] or {}) do
    for _, name in ipairs(list) do fn(name, which) end
  end
end

-- A "teljes felület" a játék összes betű-objektumát kiszolgálja (GetFonts), a számokat kivéve.
local function uiFonts()
  local out = {}
  if not GetFonts then return out end
  for _, name in ipairs(GetFonts()) do
    if type(name) == "string" and not name:find("Number") and not name:find("Damage") and not name:find("Combat") then
      out[#out + 1] = { name, (name:find("Header") or name:find("Large") or name:find("Huge") or name:find("Title")) and "bold" or "text" }
    end
  end
  return out
end

function EF.ApplyChatFrames()
  if not db or not db.chat or EF.Paused() then return 0 end
  local n = 0
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local cf = _G["ChatFrame" .. i]
    if type(cf) == "table" and cf.GetFont and cf.SetFont then
      local key = "ChatFrame" .. i
      local file, size, flags = cf:GetFont()
      if size then
        if not orig[key] and file ~= EF.FONTS.text then orig[key] = { file, size, flags or "" } end
        -- A chat méretét a játékos állítja: csak a betűtípust cseréljük, a méretet nem.
        if pcall(cf.SetFont, cf, EF.FONTS.text, size, flags or "") then n = n + 1 end
      end
    end
  end
  return n
end

function EF.Apply()
  if EF.Paused() then EF.active, EF.count = false, 0; return 0 end
  local count = 0
  for group in pairs(EF.GROUPS) do
    if db[group] then eachInGroup(group, function(name, which) if setObj(name, which) then count = count + 1 end end) end
  end
  if db.ui then for _, e in ipairs(uiFonts()) do if setObj(e[1], e[2]) then count = count + 1 end end end
  if db.names then
    if not EF.origNameFont then EF.origNameFont = { unit = UNIT_NAME_FONT, plate = NAMEPLATE_FONT } end
    -- A fejek feletti nevek: ezt a játék a betöltéskor olvassa, ezért itt kell beállítani.
    UNIT_NAME_FONT = EF.FONTS.bold
    NAMEPLATE_FONT = EF.FONTS.bold
  end
  count = count + EF.ApplyChatFrames()
  EF.active = db.chat and true or false
  EF.count = count
  return count
end

-- Kikapcsolt csoport: az eredeti betűt visszaállítja (a fejek feletti nevekhez /reload kell).
function EF.Restore(group)
  if group == "ui" then for _, e in ipairs(uiFonts()) do restoreObj(e[1]) end
  else eachInGroup(group, restoreObj) end
  if group == "chat" then
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
      local cf, b = _G["ChatFrame" .. i], orig["ChatFrame" .. i]
      if type(cf) == "table" and b then
        local _, size = cf:GetFont()
        pcall(cf.SetFont, cf, b[1], size or b[2], b[3])
      end
    end
  end
end

-- Kikapcsoláskor minden csoport visszakapja az eredeti betűt (a fejek feletti nevekhez /reload kell).
function EF.RestoreAll()
  for _, g in ipairs({ "chat", "tooltip", "names", "ui" }) do EF.Restore(g) end
  if EF.origNameFont then UNIT_NAME_FONT, NAMEPLATE_FONT = EF.origNameFont.unit, EF.origNameFont.plate end
  EF.active = false
end

-- Diagnosztika: hány képpont széles az "ő" egy betűtípusban. Ha 0, a betű hiányzik belőle.
function EF.GlyphWidth(file, ch)
  if not EF.probe then
    EF.probe = UIParent:CreateFontString(nil, "OVERLAY")
    if EF.probe.SetAlpha then EF.probe:SetAlpha(0) end
  end
  if not file or not pcall(EF.probe.SetFont, EF.probe, file, 14, "") then return nil end
  EF.probe:SetText(ch or "ő")
  return EF.probe.GetStringWidth and EF.probe:GetStringWidth() or nil
end

local card
function EF.ShowCard()
  if not card then
    card = CreateFrame("Frame", "EkezetfixCard", UIParent, "BackdropTemplate")
    card:SetSize(380, 112); card:SetPoint("CENTER", 0, 120); card:SetFrameStrata("DIALOG")
    if card.SetBackdrop then
      card:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14, insets = { left = 4, right = 4, top = 4, bottom = 4 } })
      card:SetBackdropColor(0, 0, 0, 0.85)
    end
    card:EnableMouse(true); card:SetScript("OnMouseUp", function(self) self:Hide() end)
    card.close = CreateFrame("Button", nil, card, "UIPanelCloseButton")
    card.close:SetSize(24, 24); card.close:SetPoint("TOPRIGHT", -2, -2)
    card.close:SetScript("OnClick", function() card:Hide() end)
    card.title = card:CreateFontString(nil, "OVERLAY"); card.title:SetPoint("TOPLEFT", 12, -10)
    card.before = card:CreateFontString(nil, "OVERLAY"); card.before:SetPoint("TOPLEFT", 12, -34)
    card.after = card:CreateFontString(nil, "OVERLAY"); card.after:SetPoint("TOPLEFT", 12, -58)
    card.hint = card:CreateFontString(nil, "OVERLAY"); card.hint:SetPoint("TOPLEFT", 12, -84)
    if UISpecialFrames then tinsert(UISpecialFrames, "EkezetfixCard") end
  end
  local origFile = (orig.ChatFontNormal and orig.ChatFontNormal[1]) or "Fonts\\FRIZQT__.TTF"
  pcall(card.title.SetFont, card.title, EF.FONTS.bold, 14, "")
  pcall(card.before.SetFont, card.before, origFile, 14, "")
  pcall(card.after.SetFont, card.after, EF.FONTS.text, 15, "")
  pcall(card.hint.SetFont, card.hint, EF.FONTS.text, 12, "")
  card.title:SetText("|cff6fc2ffÉkezetfix|r - így néz ki a magyar szöveg")
  card.before:SetText("|cffbbbbbbEredeti betű:|r " .. EF.SAMPLE)
  card.after:SetText("|cff7cff7cÉkezetfix:|r " .. EF.SAMPLE)
  card.hint:SetText("|cff999999Kattints a bezáráshoz. Beállítás: /ekezet help|r")
  card:Show()
end

function EF.Card() return card end

function EF.Status()
  local on = {}
  for _, g in ipairs({ "chat", "tooltip", "names", "ui" }) do
    on[#on + 1] = EF.LABEL[g] .. ": " .. (db[g] and "|cff7cff7cbe|r" or "|cffff6b6bki|r")
  end
  say(table.concat(on, ", ") .. (", méret: %d%%"):format(math.floor((db.scale or 1) * 100 + 0.5)))
  local origFile = orig.ChatFontNormal and orig.ChatFontNormal[1]
  local w = origFile and EF.GlyphWidth(origFile, "ő")
  if w == 0 then say("Az eredeti chatbetűből hiányzik az ő, tehát az Ékezetfix tényleg kell.")
  elseif w and w > 0 then say("Az eredeti chatbetű valószínűleg ismeri az ő-t. Ha mégis rosszul látod, maradjon bekapcsolva.") end
  say("Próbaszöveg: " .. EF.SAMPLE)
end

local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("UPDATE_CHAT_WINDOWS")
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "Ekezetfix" then return end
    if type(EkezetfixDB) ~= "table" then EkezetfixDB = {} end
    if type(EkezetfixCharDB) ~= "table" then EkezetfixCharDB = {} end
    db = EkezetfixDB
    -- A mentett adat sérült is lehet: rossz típusú beállítás helyett az alapérték, a méret 0,8 és 1,4 között.
    for k, v in pairs(DEFAULTS) do if type(db[k]) ~= type(v) then db[k] = v end end
    if not (db.scale >= 0.8 and db.scale <= 1.4) then db.scale = 1.0 end
    EF.db = db
    EF.Apply()
  elseif not db then return
  elseif event == "PLAYER_LOGIN" then
    EF.Apply()
    -- Ha a játékos a chat betűméretét állítja, a betűtípus maradjon a miénk.
    if hooksecurefunc and FCF_SetChatWindowFontSize then hooksecurefunc("FCF_SetChatWindowFontSize", function() EF.ApplyChatFrames() end) end
  else
    EF.ApplyChatFrames()
  end
end)

-- Szabad-e egy perjeles parancs (nem használja a játék vagy más addon)?
function EF.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "EKEZETFIX" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- A /ekezetfix mindig működik, a rövid /ekezet csak akkor, ha más nem használja.
SLASH_EKEZETFIX1 = "/ekezetfix"
if EF.SlashFree("/ekezet") then SLASH_EKEZETFIX2 = "/ekezet" end
SlashCmdList.EKEZETFIX = function(input)
  local cmd, rest = (input or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  local alias = { chat = "chat", tooltip = "tooltip", nevek = "names", ["nevek"] = "names", ui = "ui", minden = "ui" }
  if cmd == "névtáblák" or cmd == "nevtablak" or cmd == "nev" then cmd = "nevek" end
  local group = alias[cmd]
  if cmd == "off" or cmd == "ki" or cmd == "pause" then
    EkezetfixCharDB.paused = true
    EF.RestoreAll()
    if card then card:Hide() end
    say("kikapcsolva ezen a karakteren (a fejek feletti nevekhez /reload kell). Visszakapcsolás: /ekezet on")
  elseif cmd == "on" or cmd == "be" or cmd == "resume" then
    EkezetfixCharDB.paused = nil
    EF.Apply()
    say("bekapcsolva." .. (db.names and " (a fejek feletti nevekhez /reload kell)" or ""))
  elseif EF.Paused() and cmd == "" then
    say("kikapcsolva – /ekezet on a visszakapcsoláshoz")
  elseif group then
    db[group] = not db[group]
    if db[group] then EF.Apply() else EF.Restore(group); EF.Apply() end
    say(EF.LABEL[group] .. ": " .. (db[group] and "be" or "ki") .. (group == "names" and " (a fejek feletti nevekhez /reload kell)" or ""))
  elseif cmd == "meret" or cmd == "méret" then
    local pct = tonumber(rest)
    if not pct or pct < 80 or pct > 140 then say("méret 80 és 140 között: /ekezet meret 110"); return end
    db.scale = pct / 100
    EF.Apply()
    say(("méret: %d%%"):format(pct))
  elseif cmd == "allapot" or cmd == "állapot" then EF.Status()
  elseif cmd == "help" then
    say("v" .. EF.VERSION .. ": /ekezet (próbakártya) | allapot | chat | tooltip | nevek | minden | meret <80-140>")
    say("/ekezet off | on: kikapcsolás / visszakapcsolás ezen a karakteren (off alatt az eredeti betűk látszanak)")
  else
    EF.ShowCard()
    EF.Status()
  end
end
