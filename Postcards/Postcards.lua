-- Postcards: framed, captioned screenshots of the places you visit.
-- /postcard [caption] hides the UI, draws a postcard frame with the place, date and
-- a stamp, takes a screenshot and brings the UI back. Out of combat only.

local PC = {}
_G.Postcards = PC
PC.VERSION = "0.1.6"
PC.CMD = "/postcard"   -- the command shown in help; /postcards when another addon already owns /postcard

-- Is a slash command free (not used by the game or another addon)?
function PC.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.POSTCARDS then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "POSTCARDS" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /postcards always; the short /postcard only when nothing else uses it
function PC.RegisterSlash()
  SLASH_POSTCARDS1 = "/postcards"
  if PC.SlashFree("/postcard") then SLASH_POSTCARDS2 = "/postcard"; PC.CMD = "/postcard" else SLASH_POSTCARDS2 = nil; PC.CMD = "/postcards" end
end
local MAX_ALBUM = 200
PC.ALBUM_ROWS = 20   -- text rows that fit in the album window

local DEFAULTS = { prompt = true, style = "parchment", sound = true, visited = {}, album = {} }

PC.STYLES = {
  parchment = { border = { 0.94, 0.88, 0.74 }, line = { 0.55, 0.36, 0.20 }, ink = { 0.30, 0.18, 0.08 }, stamp = { 0.72, 0.16, 0.14 } },
  dusk      = { border = { 0.12, 0.10, 0.20 }, line = { 0.95, 0.70, 0.35 }, ink = { 0.98, 0.86, 0.62 }, stamp = { 0.95, 0.55, 0.20 } },
  snow      = { border = { 0.97, 0.98, 1.00 }, line = { 0.35, 0.55, 0.75 }, ink = { 0.12, 0.25, 0.40 }, stamp = { 0.20, 0.45, 0.70 } },
}

local db
local overlay, pending, uiWasShown
local takeId = 0

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cfff0c060Postcards:|r " .. msg) end

-- Paused on this character (/postcard off): no new-place prompt and no sound.
function PC.Paused() return PostcardsCharDB and PostcardsCharDB.paused and true or false end

local function setFont(fs, path, size, fallback)
  local ok = pcall(fs.SetFont, fs, path, size, "")
  if not ok or not fs:GetFont() then fs:SetFontObject(fallback) end
end

local function place()
  local zone = GetRealZoneText and GetRealZoneText() or ""
  local sub = GetSubZoneText and GetSubZoneText() or ""
  if sub == zone then sub = "" end
  return zone, sub
end

-- The postcard overlay (parented to WorldFrame so it stays when the UI is hidden) -----------------
local function solid(parent, layer, r, g, b, a)
  local t = parent:CreateTexture(nil, layer)
  t:SetColorTexture(r, g, b, a or 1)
  return t
end

local function buildOverlay()
  overlay = CreateFrame("Frame", "PostcardsOverlay", WorldFrame)
  overlay:SetAllPoints(WorldFrame)
  overlay:SetFrameStrata("FULLSCREEN_DIALOG")
  local B = 26 -- border thickness
  overlay.edges = {
    top = solid(overlay, "BACKGROUND", 1, 1, 1), bottom = solid(overlay, "BACKGROUND", 1, 1, 1),
    left = solid(overlay, "BACKGROUND", 1, 1, 1), right = solid(overlay, "BACKGROUND", 1, 1, 1),
  }
  local e = overlay.edges
  e.top:SetPoint("TOPLEFT"); e.top:SetPoint("TOPRIGHT"); e.top:SetHeight(B)
  e.bottom:SetPoint("BOTTOMLEFT"); e.bottom:SetPoint("BOTTOMRIGHT"); e.bottom:SetHeight(B * 5)
  e.left:SetPoint("TOPLEFT"); e.left:SetPoint("BOTTOMLEFT"); e.left:SetWidth(B)
  e.right:SetPoint("TOPRIGHT"); e.right:SetPoint("BOTTOMRIGHT"); e.right:SetWidth(B)

  -- thin inner line around the picture
  overlay.lines = {}
  for i, side in ipairs({ "top", "bottom", "left", "right" }) do
    overlay.lines[i] = solid(overlay, "BORDER", 0, 0, 0)
  end
  local l = overlay.lines
  l[1]:SetPoint("TOPLEFT", B, -B); l[1]:SetPoint("TOPRIGHT", -B, -B); l[1]:SetHeight(2)
  l[2]:SetPoint("BOTTOMLEFT", B, B * 5); l[2]:SetPoint("BOTTOMRIGHT", -B, B * 5); l[2]:SetHeight(2)
  l[3]:SetPoint("TOPLEFT", B, -B); l[3]:SetPoint("BOTTOMLEFT", B, B * 5); l[3]:SetWidth(2)
  l[4]:SetPoint("TOPRIGHT", -B, -B); l[4]:SetPoint("BOTTOMRIGHT", -B, B * 5); l[4]:SetWidth(2)

  overlay.greet = overlay:CreateFontString(nil, "OVERLAY")
  setFont(overlay.greet, "Fonts\\FRIZQT__.TTF", 15, GameFontNormal)
  overlay.greet:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", B + 8, B * 3.6)
  overlay.zone = overlay:CreateFontString(nil, "OVERLAY")
  setFont(overlay.zone, "Fonts\\MORPHEUS.TTF", 40, GameFontNormalHuge)
  overlay.zone:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", B + 6, B * 1.9)
  overlay.caption = overlay:CreateFontString(nil, "OVERLAY")
  setFont(overlay.caption, "Fonts\\FRIZQT__.TTF", 16, GameFontHighlight)
  overlay.caption:SetPoint("BOTTOMLEFT", overlay, "BOTTOMLEFT", B + 8, B * 0.9)
  overlay.caption:SetJustifyH("LEFT")

  -- stamp
  overlay.stamp = CreateFrame("Frame", nil, overlay)
  overlay.stamp:SetSize(92, 92)
  overlay.stamp:SetPoint("BOTTOMRIGHT", overlay, "BOTTOMRIGHT", -B - 14, B * 0.6)
  overlay.stampBg = solid(overlay.stamp, "ARTWORK", 1, 1, 1)
  overlay.stampBg:SetAllPoints()
  overlay.stampInner = solid(overlay.stamp, "ARTWORK", 1, 1, 1)
  overlay.stampInner:SetPoint("TOPLEFT", 6, -6); overlay.stampInner:SetPoint("BOTTOMRIGHT", -6, 6)
  overlay.stampText = overlay.stamp:CreateFontString(nil, "OVERLAY")
  setFont(overlay.stampText, "Fonts\\MORPHEUS.TTF", 34, GameFontNormalHuge)
  overlay.stampText:SetPoint("CENTER", 0, 6)
  overlay.stampSub = overlay.stamp:CreateFontString(nil, "OVERLAY")
  setFont(overlay.stampSub, "Fonts\\FRIZQT__.TTF", 11, GameFontNormalSmall)
  overlay.stampSub:SetPoint("BOTTOM", 0, 12)

  overlay.postmark = overlay:CreateFontString(nil, "OVERLAY")
  setFont(overlay.postmark, "Fonts\\FRIZQT__.TTF", 13, GameFontNormalSmall)
  overlay.postmark:SetPoint("RIGHT", overlay.stamp, "LEFT", -18, 10)
  overlay.postmark:SetJustifyH("RIGHT")
  overlay:Hide()
end

-- First letter of a place name, also when it starts with an accented letter ("Ödland").
function PC.Initial(name)
  local c = (name or ""):match("^[^%w\128-\255]*([%w\192-\255][\128-\191]*)")
  return c and c:upper() or "?"
end

function PC.Paint(card)
  if not overlay then buildOverlay() end
  local s = PC.STYLES[db.style] or PC.STYLES.parchment
  for _, t in pairs(overlay.edges) do t:SetColorTexture(s.border[1], s.border[2], s.border[3], 1) end
  for _, t in ipairs(overlay.lines) do t:SetColorTexture(s.line[1], s.line[2], s.line[3], 1) end
  overlay.stampBg:SetColorTexture(s.stamp[1], s.stamp[2], s.stamp[3], 1)
  overlay.stampInner:SetColorTexture(s.border[1], s.border[2], s.border[3], 1)
  for _, fs in ipairs({ overlay.greet, overlay.zone, overlay.caption, overlay.postmark, overlay.stampSub }) do
    fs:SetTextColor(s.ink[1], s.ink[2], s.ink[3])
  end
  overlay.stampText:SetTextColor(s.stamp[1], s.stamp[2], s.stamp[3])
  overlay.greet:SetText(card.sub ~= "" and ("Greetings from " .. card.sub .. ",") or "Greetings from")
  overlay.zone:SetText(card.zone)
  overlay.caption:SetText(card.caption ~= "" and ("\"" .. card.caption .. "\"") or "")
  overlay.stampText:SetText(PC.Initial(card.zone))
  overlay.stampSub:SetText("LVL " .. card.level)
  overlay.postmark:SetText(date("%d %b %Y", card.ts) .. "\n" .. card.who)
end

-- Brings the interface back only if it was showing before the postcard (Alt+Z stays as you left it).
local function restoreUI()
  if overlay then overlay:Hide() end
  if uiWasShown and not UIParent:IsShown() then UIParent:Show() end
  uiWasShown = nil
end

function PC.Take(caption)
  if InCombatLockdown and InCombatLockdown() then say("not in combat, the postcard can wait!"); return false end
  if pending then return false end
  local zone, sub = place()
  local card = {
    zone = zone ~= "" and zone or "Somewhere in Azeroth", sub = sub,
    caption = PC.Caption(caption), ts = time(), level = UnitLevel("player"),
    who = (UnitName("player") or "") .. ", " .. (select(1, UnitRace("player")) or ""),
  }
  PC.Paint(card)
  pending = card
  takeId = takeId + 1
  local id = takeId
  uiWasShown = UIParent:IsShown()
  UIParent:Hide()
  overlay:Show()
  C_Timer.After(0.25, function() if pending == card then Screenshot() end end)
  -- safety net: if the game never reports the screenshot, put everything back (only for this postcard)
  C_Timer.After(4, function() if pending == card and takeId == id then pending = nil; restoreUI() end end)
  return true
end

function PC.Saved(ok)
  local card = pending
  if not card then return end   -- a screenshot you took yourself: not ours, change nothing
  pending = nil
  restoreUI()
  if ok then
    table.insert(db.album, 1, { zone = card.zone, sub = card.sub, caption = card.caption, ts = card.ts, level = card.level })
    while #db.album > MAX_ALBUM do table.remove(db.album) end
    say(("postcard from %s saved to your Screenshots folder (%s)."):format(card.zone, date("%Y-%m-%d %H:%M", card.ts)))
  else
    say("the screenshot failed, try again.")
  end
end

-- New-zone prompt ----------------------------------------------------------------------------------
local prompt
local function buildPrompt()
  prompt = CreateFrame("Frame", "PostcardsPrompt", UIParent, "BasicFrameTemplateWithInset")
  prompt:SetSize(330, 132)
  prompt:SetPoint("TOP", UIParent, "TOP", 0, -110)
  prompt:SetFrameStrata("DIALOG")
  tinsert(UISpecialFrames, "PostcardsPrompt")
  prompt.title = prompt:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  prompt.title:SetPoint("TOP", 0, -5)
  prompt.text = prompt:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  prompt.text:SetPoint("TOPLEFT", 16, -32)
  prompt.text:SetText("Send a postcard from here? Add a caption:")
  prompt.edit = CreateFrame("EditBox", nil, prompt, "InputBoxTemplate")
  prompt.edit:SetSize(290, 22)
  prompt.edit:SetPoint("TOPLEFT", 20, -54)
  prompt.edit:SetAutoFocus(false)
  prompt.edit:SetMaxLetters(80)
  local function go()
    local caption = prompt.edit:GetText() or ""
    prompt.edit:SetText("")
    prompt.edit:ClearFocus()
    prompt:Hide()
    C_Timer.After(0.1, function() PC.Take(caption) end)
  end
  prompt.edit:SetScript("OnEnterPressed", go)
  prompt.edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  local take = CreateFrame("Button", nil, prompt, "UIPanelButtonTemplate")
  take:SetSize(140, 24); take:SetPoint("BOTTOMLEFT", 16, 12); take:SetText("Take postcard"); take:SetScript("OnClick", go)
  local later = CreateFrame("Button", nil, prompt, "UIPanelButtonTemplate")
  later:SetSize(140, 24); later:SetPoint("BOTTOMRIGHT", -16, 12); later:SetText("Not now")
  later:SetScript("OnClick", function() prompt:Hide() end)
  prompt:SetScript("OnUpdate", function(self, e)
    if self.edit:HasFocus() then return end
    self.left = self.left - e
    if self.left <= 0 then self:Hide() end
  end)
end

function PC.Suggest(zone)
  if not prompt then buildPrompt() end
  prompt.title:SetText("New place: " .. zone)
  prompt.left = 25
  prompt:Show()
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.MAP_PING or 3175, "Master") end
end

function PC.OnZone()
  if PC.Paused() then return end
  local zone = place()
  if not zone or zone == "" then return end
  if db.visited[zone] then return end
  db.visited[zone] = time()
  if db.prompt and not (InCombatLockdown and InCombatLockdown()) then PC.Suggest(zone) end
end

-- A fresh, checked copy of the saved data: damaged entries are dropped, the album is capped.
function PC.Sanitize(src)
  local out = {}
  for k, v in pairs(DEFAULTS) do out[k] = (type(v) == "table") and {} or v end
  if type(src) ~= "table" then return out end
  if type(src.prompt) == "boolean" then out.prompt = src.prompt end
  if type(src.sound) == "boolean" then out.sound = src.sound end
  if type(src.style) == "string" and PC.STYLES[src.style] then out.style = src.style end
  if type(src.visited) == "table" then
    for zone, t in pairs(src.visited) do
      if type(zone) == "string" and zone ~= "" and type(t) == "number" then out.visited[zone] = t end
    end
  end
  if type(src.album) == "table" then
    for _, c in ipairs(src.album) do
      if #out.album >= MAX_ALBUM then break end
      if type(c) == "table" and type(c.zone) == "string" and type(c.ts) == "number" then
        out.album[#out.album + 1] = { zone = c.zone, sub = (type(c.sub) == "string") and c.sub or "",
          caption = (type(c.caption) == "string") and PC.Caption(c.caption) or "",
          ts = c.ts, level = (type(c.level) == "number" and c.level == c.level) and math.floor(c.level) or 0 }
      end
    end
  end
  return out
end

-- Album ------------------------------------------------------------------------------------------
local album
function PC.ShowAlbum()
  if not album then
    album = CreateFrame("Frame", "PostcardsAlbum", UIParent, "BasicFrameTemplateWithInset")
    album:SetSize(460, 380)
    album:SetPoint("CENTER")
    album:SetMovable(true); album:EnableMouse(true)
    album:RegisterForDrag("LeftButton")
    album:SetScript("OnDragStart", album.StartMoving)
    album:SetScript("OnDragStop", album.StopMovingOrSizing)
    tinsert(UISpecialFrames, "PostcardsAlbum")
    album.title = album:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    album.title:SetPoint("TOP", 0, -5)
    album.body = album:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    album.body:SetPoint("TOPLEFT", 16, -34)
    album.body:SetWidth(428)
    album.body:SetJustifyH("LEFT")
    album.body:SetSpacing(4)
  end
  local n = 0
  for _ in pairs(db.visited) do n = n + 1 end
  album.title:SetText(("Your postcards: %d sent, %d places visited"):format(#db.album, n))
  -- the window holds about PC.ALBUM_ROWS text rows: a postcard with a caption takes two (a long caption three),
  -- so show as many as fit instead of letting the list run out of the bottom of the window
  local lines, rows, shown = {}, 0, 0
  for i = 1, #db.album do
    local c = db.album[i]
    local need = 1 + ((c.caption ~= "") and ((#c.caption > 60) and 2 or 1) or 0)
    if rows + need > PC.ALBUM_ROWS - ((i < #db.album) and 1 or 0) then break end
    rows, shown = rows + need, i
    local where = c.sub ~= "" and (c.sub .. ", " .. c.zone) or c.zone
    lines[#lines + 1] = ("|cfff0c060%s|r  %s  |cff999999lvl %d|r%s"):format(date("%Y-%m-%d", c.ts), where, c.level,
      c.caption ~= "" and ("\n      \"" .. c.caption .. "\"") or "")
  end
  if #db.album > shown then lines[#lines + 1] = ("|cff999999and %d older postcards|r"):format(#db.album - shown) end
  if #lines == 0 then lines[1] = "No postcards yet. Type " .. PC.CMD .. " somewhere beautiful." end
  album.body:SetText(table.concat(lines, "\n"))
  album:Show()
end

-- Events ----------------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
PC.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("SCREENSHOT_SUCCEEDED")
ev:RegisterEvent("SCREENSHOT_FAILED")
ev:RegisterEvent("PLAYER_REGEN_DISABLED")
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" then
    if arg1 ~= "Postcards" then return end
    PostcardsDB = PC.Sanitize(PostcardsDB)
    db = PostcardsDB
    if type(PostcardsCharDB) ~= "table" then PostcardsCharDB = {} end
    PostcardsCharDB = { paused = PostcardsCharDB.paused == true or nil }
    return
  end
  if not db then return end
  if event == "SCREENSHOT_SUCCEEDED" then PC.Saved(true)
  elseif event == "SCREENSHOT_FAILED" then PC.Saved(false)
  elseif event == "PLAYER_REGEN_DISABLED" then
    if prompt then prompt:Hide() end
    if pending then pending = nil; restoreUI() end
  elseif event == "PLAYER_ENTERING_WORLD" then
    -- Remember where you log in without nagging; only new zones afterwards prompt.
    if arg1 or arg2 then
      local zone = place()
      if zone and zone ~= "" and not db.visited[zone] then db.visited[zone] = time() end
    else
      PC.OnZone()
    end
  elseif event == "ZONE_CHANGED_NEW_AREA" then
    PC.OnZone()
  end
end)

-- Slash commands ----------------------------------------------------------------------------------------
PC.RegisterSlash()
SlashCmdList.POSTCARDS = function(input)
  input = input or ""
  local cmd, rest = input:match("^%s*(%S*)%s*(.-)%s*$")
  local lower = (cmd or ""):lower()
  -- a command is the whole input ("album", "sound", "style dusk"); "Sound of the sea" is a caption
  local whole = rest == ""
  if lower == "style" and not rest:find("%s") then whole = true end   -- "style dusk" (one word after it)
  local onoff = rest:lower()
  if (lower == "prompt" or lower == "sound") and (onoff == "on" or onoff == "off") then whole = true end
  if not whole then lower = "" end
  local function flag(cur) if onoff == "on" then return true elseif onoff == "off" then return false end return not cur end
  if lower == "off" or lower == "pause" then
    PostcardsCharDB.paused = true
    if prompt then prompt:Hide() end
    if album then album:Hide() end
    say("paused on this character (no new-place prompts). " .. PC.CMD .. " on to resume.")
  elseif lower == "on" or lower == "resume" then
    PostcardsCharDB.paused = false
    say("resumed.")
  elseif input:match("^%s*$") and PC.Paused() then say("paused – " .. PC.CMD .. " on to resume")
  elseif lower == "album" then PC.ShowAlbum()
  elseif lower == "style" then
    local s = rest:lower()
    if PC.STYLES[s] then db.style = s; say("style: " .. s) else say("styles: parchment, dusk, snow") end
  elseif lower == "prompt" then
    db.prompt = flag(db.prompt); say("new-zone suggestion " .. (db.prompt and "on" or "off"))
  elseif lower == "sound" then
    db.sound = flag(db.sound); say("sound " .. (db.sound and "on" or "off"))
  elseif lower == "help" then
    say("v" .. PC.VERSION .. ": " .. PC.CMD .. " [caption] takes one; " .. PC.CMD .. " album | style <parchment|dusk|snow> | prompt on|off | sound on|off")
    say(PC.CMD .. " off  pause Postcards on this character (no new-place prompts)  ·  " .. PC.CMD .. " on  resume")
  else
    PC.Take(input:match("^%s*(.-)%s*$"))
  end
end

-- the caption fits on the card: at most 80 characters (as in the prompt box), not cut inside an accented letter
PC.CAPTION_MAX = 80
function PC.Caption(text)
  text = text or ""
  local n, out = 0, {}
  for ch in text:gmatch("[\1-\127\194-\244][\128-\191]*") do
    n = n + 1
    if n > PC.CAPTION_MAX then break end
    out[#out + 1] = ch
  end
  return table.concat(out)
end
