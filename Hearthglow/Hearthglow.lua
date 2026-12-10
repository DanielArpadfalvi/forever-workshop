-- Hearthglow: a cozy rest companion for levelling.
-- * Going AFK out in the wild? A gentle reminder to rest at a campfire or inn first.
-- * Campfire and tent buffs: a heads-up two minutes before they fade.
-- * Welcome back: how much rested XP you gathered while away or logged out.
-- Reads auras only out of combat; everything else is XP and resting state.

local HG = {}
_G.Hearthglow = HG
HG.VERSION = "0.1.6"

local DEFAULTS = {
  enabled = true, afkReminder = true, fadeWarning = true, welcome = true, widget = true, sound = true,
  warnSeconds = 120,
  keywords = { "campfire", "cozy", "warmth", "tent", "hearth" },
}
local CHAR_DEFAULTS = { logoutRest = nil, logoutTime = nil, logoutLevel = nil, lifetimeRest = 0, campfires = 0 }

local db, cdb
local afkStartRest
local warned = {}
local hadFire = false

-- Values the 12.x client hides ("secret") are treated as unknown.
local function secret(v) return issecretvalue and issecretvalue(v) end
local function str(v) if not secret(v) and type(v) == "string" and v ~= "" then return v end end
local function num(v) if not secret(v) and type(v) == "number" then return v end end

local function say(msg)
  -- without the short command (taken by something else), point to the long one
  if SLASH_HEARTHGLOW1 and SLASH_HEARTHGLOW2 ~= "/hg" then msg = msg:gsub("/hg%f[%W]", "/hearthglow") end
  DEFAULT_CHAT_FRAME:AddMessage("|cffffa860Hearthglow:|r " .. msg)
end
-- Paused on this character with /hg off: nothing shows up on its own until /hg on.
local function paused() return cdb and cdb.paused and true or false end
HG.IsPaused = paused

local function maxLevel()
  if GetMaxPlayerLevel then return GetMaxPlayerLevel() end
  return 60
end
-- The 12.x client can report the expansion's level cap (80) instead of this realm's 60: ask whether XP still
-- counts, as Campwise does; at 60 with no XP and no rested XP the character is at the cap.
local function levelling()
  -- 12.x: the global moved to GameRulesUtil.IsPlayerAtEffectiveMaxLevel; the old global is the classic path.
  local atMax = (GameRulesUtil and GameRulesUtil.IsPlayerAtEffectiveMaxLevel) or IsPlayerAtEffectiveMaxLevel
  if atMax then
    local ok, v = pcall(atMax)
    if ok and v == true then return false end
  end
  if IsXPUserDisabled and IsXPUserDisabled() then return false end
  local level = num(UnitLevel("player")) or 0
  if level >= maxLevel() then return false end
  if level >= 60 and (num(UnitXP and UnitXP("player")) or 0) == 0 and not num(GetXPExhaustion and GetXPExhaustion()) then return false end
  return true
end
HG.Levelling = levelling
local function isResting() return IsResting and IsResting() and true or false end
local function rest() return num(GetXPExhaustion and GetXPExhaustion()) or 0 end
local function bubble() return math.max(1, (num(UnitXPMax and UnitXPMax("player")) or 1) / 20) end

function HG.Bubbles(amount) return amount / bubble() end

function HG.FormatRest(amount)
  local b = HG.Bubbles(amount)
  return ("%.1f bubbles (%d%% of a level)"):format(b, math.floor(b * 5 + 0.5))
end

-- Toast -------------------------------------------------------------------------------
local toast
-- force: shown on request (/hg test) even while paused
function HG.Toast(text, force)
  if paused() and not force then return end
  if not toast then
    toast = CreateFrame("Frame", "HearthglowToast", UIParent, "BackdropTemplate")
    toast:SetSize(420, 58)
    toast:SetPoint("TOP", UIParent, "TOP", 0, -140)
    if toast.SetBackdrop then
      toast:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
      toast:SetBackdropColor(0.16, 0.08, 0.03, 0.92)
      toast:SetBackdropBorderColor(1, 0.66, 0.35, 1)
    end
    toast.text = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    toast.text:SetPoint("CENTER")
    toast.text:SetWidth(390)
    toast:SetScript("OnUpdate", function(self, e)
      self.left = self.left - e
      if self.left < 1 then self:SetAlpha(math.max(self.left, 0)) end
      if self.left <= 0 then self:Hide() end
    end)
    -- click it (or its x) to dismiss it early
    toast:EnableMouse(true)
    toast:SetScript("OnMouseUp", function(self) self:Hide() end)
    toast.close = CreateFrame("Button", nil, toast, "UIPanelCloseButton")
    toast.close:SetPoint("TOPRIGHT", -2, -2)
    toast.close:SetScript("OnClick", function() toast:Hide() end)
    HG.toast = toast
  end
  toast.text:SetText(text)
  toast.left = 8
  toast:SetAlpha(1)
  toast:Show()
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_QUEST_LOG_OPEN or 875, "Master") end
end

-- Does a buff name contain a keyword at the start of a word? ("tent" matches "Tent", not "Potent")
function HG.MatchesKeyword(name)
  local lower = " " .. name:lower():gsub("[^%w%s]", " ")
  for _, kw in ipairs(db.keywords) do
    if lower:find(" " .. kw, 1, true) then return true end
  end
  return false
end

-- Aura scanning (out of combat only) -------------------------------------------------------
local function auraAt(i)
  if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
    local a = C_UnitAuras.GetAuraDataByIndex("player", i, "HELPFUL")
    if a then return a.name, a.expirationTime, a.spellId end
    return nil
  end
  if UnitBuff then
    local name, _, _, _, _, expires, _, _, _, spellId = UnitBuff("player", i)
    return name, expires, spellId
  end
end

function HG.CozyAuras()
  local out = {}
  if InCombatLockdown and InCombatLockdown() then return out end
  for i = 1, 40 do
    local ok, name, expires, spellId = pcall(auraAt, i)
    if not ok then break end
    -- a hidden (secret) aura is skipped; it is not the end of the list, and comparing it with nil could error
    if not secret(name) and name == nil then break end
    name = str(name)
    if name and HG.MatchesKeyword(name) then
      out[#out + 1] = { name = name, expires = num(expires) or 0, id = num(spellId) or name }
    end
  end
  return out
end

function HG.CheckFades()
  local now = GetTime()
  local auras = HG.CozyAuras()
  if InCombatLockdown and InCombatLockdown() then return auras end
  -- a campfire counts once when you sit down at it, not every time its buff refreshes
  local fire = false
  for _, a in ipairs(auras) do if a.name:lower():find("fire", 1, true) then fire = true end end
  if fire and not hadFire then cdb.campfires = (cdb.campfires or 0) + 1 end
  hadFire = fire
  for _, a in ipairs(auras) do
    local key = tostring(a.id) .. ":" .. tostring(math.floor(a.expires))
    if db.fadeWarning and a.expires > 0 then
      local left = a.expires - now
      if left > 0 and left <= db.warnSeconds and not warned[key] then
        warned[key] = true
        HG.Toast(("|cffffa860%s|r fades in %d min. Time to stoke the fire?"):format(a.name, math.max(1, math.floor(left / 60 + 0.5))))
      end
    end
  end
  return auras
end

-- Widget ------------------------------------------------------------------------------------
local widget
function HG.UpdateWidget()
  if not widget then return end
  if not db.widget or paused() then widget:Hide(); return end
  widget:Show()
  local lines = {}
  if levelling() then
    local r = rest()
    lines[1] = (r > 0) and ("Rested: " .. HG.FormatRest(r)) or "Not rested"
  else
    lines[1] = "Max level: enjoy the fire"
  end
  lines[2] = isResting() and "|cff90e090Resting|r" or "|cffb0a090Out in the wild|r"
  local auras = HG.CozyAuras()
  if auras[1] then
    local left = auras[1].expires > 0 and math.max(0, auras[1].expires - GetTime()) or 0
    lines[3] = left > 0 and ("%s: %d min"):format(auras[1].name, math.floor(left / 60 + 0.5)) or auras[1].name
  end
  widget.text:SetText(table.concat(lines, "\n"))
end

local function buildWidget()
  widget = CreateFrame("Frame", "HearthglowWidget", UIParent, "BackdropTemplate")
  widget:SetSize(210, 56)
  widget:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -220, -12)
  if widget.SetBackdrop then
    widget:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 12,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    widget:SetBackdropColor(0.12, 0.06, 0.03, 0.8)
    widget:SetBackdropBorderColor(0.9, 0.55, 0.25, 0.9)
  end
  widget:SetMovable(true); widget:EnableMouse(true)
  widget:RegisterForDrag("LeftButton")
  widget:SetScript("OnDragStart", widget.StartMoving)
  widget:SetScript("OnDragStop", widget.StopMovingOrSizing)
  widget.text = widget:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  widget.text:SetPoint("LEFT", widget, "LEFT", 10, 0)
  widget.text:SetJustifyH("LEFT")
  -- small x: hides the widget until /hg show (remembered)
  local close = CreateFrame("Button", nil, widget)
  close:SetSize(14, 14)
  close:SetPoint("TOPRIGHT", widget, "TOPRIGHT", -3, -3)
  close.text = close:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  close.text:SetPoint("CENTER")
  close.text:SetText("x")
  close:SetScript("OnClick", function()
    db.widget = false
    HG.UpdateWidget()
    say("widget hidden. /hg show brings it back.")
  end)
  widget.close = close
end

-- AFK and welcome back -----------------------------------------------------------------------------
-- PLAYER_FLAGS_CHANGED also fires for DND, the PvP timer and other flags: act only when AFK itself changes.
local wasAfk = false
function HG.OnAFKChanged()
  local okA, afk = pcall(UnitIsAFK, "player")
  if not okA or secret(afk) then return end
  afk = afk and true or false
  if afk == wasAfk then return end
  wasAfk = afk
  if afk then
    afkStartRest = rest()
    if db.afkReminder and levelling() and not isResting() and not UnitAffectingCombat("player") then
      local cozy = HG.CozyAuras()
      if not cozy[1] then
        HG.Toast("Stepping away? Light a |cffffa860campfire|r or rest in an inn first: you'll come back to rested XP.")
      end
    end
  elseif afkStartRest then
    local gained = rest() - afkStartRest
    afkStartRest = nil
    if gained > 0 and levelling() then
      cdb.lifetimeRest = (cdb.lifetimeRest or 0) + gained
      if db.welcome then HG.Toast("Welcome back! You rested " .. HG.FormatRest(gained) .. ".") end
    end
  end
end

function HG.OnLogin()
  if cdb.logoutRest and cdb.logoutLevel == UnitLevel("player") and levelling() then
    local gained = rest() - cdb.logoutRest
    if gained > 0 then
      cdb.lifetimeRest = (cdb.lifetimeRest or 0) + gained
      if db.welcome then
        local hours = cdb.logoutTime and math.floor((time() - cdb.logoutTime) / 3600) or 0
        local away = hours >= 1 and (" after %d %s away"):format(hours, hours == 1 and "hour" or "hours") or ""
        HG.Toast("Welcome back, traveller. The fire kept you warm: +" .. HG.FormatRest(gained) .. away .. ".")
      end
    end
  end
end

function HG.OnLogout()
  cdb.logoutRest = rest()
  cdb.logoutTime = time()
  cdb.logoutLevel = UnitLevel("player")
end

-- Saved data: fresh, clean tables (wrong types fall back to the defaults; the keyword list holds words only).
function HG.Sanitize(src, csrc)
  src = type(src) == "table" and src or {}
  csrc = type(csrc) == "table" and csrc or {}
  local out, cout = {}, {}
  for k, v in pairs(DEFAULTS) do
    if type(v) == "boolean" then
      if type(src[k]) == "boolean" then out[k] = src[k] else out[k] = v end
    elseif type(v) == "number" then out[k] = (type(src[k]) == "number" and src[k] == src[k] and src[k] > 0 and src[k] <= 3600) and src[k] or v end
  end
  out.keywords = {}
  local list = type(src.keywords) == "table" and src.keywords or DEFAULTS.keywords
  for _, w in ipairs(list) do
    if type(w) == "string" and w ~= "" and #w <= 40 and #out.keywords < 50 then out.keywords[#out.keywords + 1] = w:lower() end
  end
  for _, k in ipairs({ "logoutRest", "logoutTime", "logoutLevel" }) do
    if type(csrc[k]) == "number" and csrc[k] == csrc[k] and csrc[k] >= 0 then cout[k] = csrc[k] end
  end
  cout.lifetimeRest = (type(csrc.lifetimeRest) == "number" and csrc.lifetimeRest >= 0) and csrc.lifetimeRest or 0
  cout.campfires = (type(csrc.campfires) == "number" and csrc.campfires >= 0) and math.floor(csrc.campfires) or 0
  cout.paused = csrc.paused == true or nil
  return out, cout
end

-- Is a slash command already used by the game or another addon?
function HG.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "HEARTHGLOW" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

-- Events --------------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
HG.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_FLAGS_CHANGED")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("PLAYER_UPDATE_RESTING")
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" then
    if arg1 ~= "Hearthglow" then return end
    HearthglowDB, HearthglowCharDB = HG.Sanitize(HearthglowDB, HearthglowCharDB)
    db, cdb = HearthglowDB, HearthglowCharDB
    buildWidget()
    -- runs even while the widget is hidden, so fade warnings keep working
    local elapsed = 0
    ev:SetScript("OnUpdate", function(_, e)
      elapsed = elapsed + e
      if elapsed < 5 then return end
      elapsed = 0
      if not db.enabled or paused() then return end
      HG.UpdateWidget(); HG.CheckFades()
    end)
    return
  end
  if not db then return end
  if event == "PLAYER_LOGOUT" then HG.OnLogout(); return end
  if not db.enabled or paused() then return end
  if event == "PLAYER_ENTERING_WORLD" then
    if arg1 then HG.OnLogin() end -- isInitialLogin
    HG.UpdateWidget()
  elseif event == "PLAYER_FLAGS_CHANGED" then
    if arg1 == "player" then HG.OnAFKChanged() end
  elseif event == "PLAYER_UPDATE_RESTING" then
    HG.UpdateWidget()
  end
end)

-- Slash commands ------------------------------------------------------------------------------------
-- "/hearthglow" always; the short "/hg" only if no other addon (or the game) already uses it
SLASH_HEARTHGLOW1 = "/hearthglow"
if SLASH_HEARTHGLOW2 == nil and not HG.SlashTaken("/hg") then SLASH_HEARTHGLOW2 = "/hg" end
local toggles = { afk = "afkReminder", fade = "fadeWarning", welcome = "welcome", widget = "widget", sound = "sound", toggle = "enabled" }
SlashCmdList.HEARTHGLOW = function(input)
  local cmd, rest_ = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if cmd == "off" or cmd == "pause" then
    cdb.paused = true
    if widget then widget:Hide() end
    if toast then toast:Hide() end
    say("paused on this character. /hg on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    cdb.paused = nil
    say("on again.")
    HG.UpdateWidget()
  elseif cmd == "hide" or cmd == "show" then
    db.widget = (cmd == "show")
    say(db.widget and "widget shown." or "widget hidden. /hg show brings it back.")
    HG.UpdateWidget()
  elseif cmd == "" and paused() then
    say("paused \226\128\147 /hg on to resume")
  elseif toggles[cmd] then
    local key = toggles[cmd]
    db[key] = not db[key]
    say(key .. " " .. (db[key] and "on" or "off"))
    HG.UpdateWidget()
  elseif cmd == "keyword" and rest_ ~= "" then
    local remove, word = rest_:match("^(remove)%s+(.+)$")
    word = (word or rest_):lower()
    for i, kw in ipairs(db.keywords) do
      if kw == word then
        if remove then table.remove(db.keywords, i); say("no longer watching \"" .. word .. "\"") else say("already watching \"" .. word .. "\"") end
        return
      end
    end
    if remove then say("\"" .. word .. "\" was not on the list"); return end
    table.insert(db.keywords, word); say("watching buffs with a word starting \"" .. word .. "\"")
  elseif cmd == "keywords" then
    say("watching buffs with: " .. table.concat(db.keywords, ", "))
  elseif cmd == "stats" then
    say(("rested XP gathered with Hearthglow: %s. Campfires enjoyed: %d."):format(HG.FormatRest(cdb.lifetimeRest or 0), cdb.campfires or 0))
  elseif cmd == "test" then
    HG.Toast("Welcome back, traveller. The fire kept you warm: +2.5 bubbles (13% of a level).", true)
  else
    say("v" .. HG.VERSION .. " commands:")
    say("/hg off | on: pause or resume on this character. /hg hide | show: the widget")
    say("/hg stats: rested XP and campfires so far")
    say("/hg afk | fade | welcome | widget | sound | toggle: switch features")
    say("/hg keyword <word> | keyword remove <word> | keywords: which buffs count as cozy")
  end
end
