-- Hearthglow: a cozy rest companion for levelling.
-- * Going AFK out in the wild? A gentle reminder to rest at a campfire or inn first.
-- * Campfire and tent buffs: a heads-up two minutes before they fade.
-- * Welcome back: how much rested XP you gathered while away or logged out.
-- Reads auras only out of combat; everything else is XP and resting state.

local HG = {}
_G.Hearthglow = HG
HG.VERSION = "0.1.1"

local DEFAULTS = {
  enabled = true, afkReminder = true, fadeWarning = true, welcome = true, widget = true, sound = true,
  warnSeconds = 120,
  keywords = { "campfire", "cozy", "warmth", "tent", "hearth" },
}
local CHAR_DEFAULTS = { logoutRest = nil, logoutTime = nil, logoutLevel = nil, lifetimeRest = 0, campfires = 0 }

local db, cdb
local afkStartRest
local warned = {}
local fireSeen = {}

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffffa860Hearthglow:|r " .. msg) end

local function maxLevel()
  if GetMaxPlayerLevel then return GetMaxPlayerLevel() end
  return 60
end
local function levelling() return UnitLevel("player") < maxLevel() end
local function rest() return GetXPExhaustion() or 0 end
local function bubble() return math.max(1, (UnitXPMax("player") or 1) / 20) end

function HG.Bubbles(amount) return amount / bubble() end

function HG.FormatRest(amount)
  local b = HG.Bubbles(amount)
  return ("%.1f bubbles (%d%% of a level)"):format(b, math.floor(b * 5 + 0.5))
end

-- Toast -------------------------------------------------------------------------------
local toast
function HG.Toast(text)
  if not toast then
    toast = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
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
  end
  toast.text:SetText(text)
  toast.left = 8
  toast:SetAlpha(1)
  toast:Show()
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_QUEST_LOG_OPEN or 875, "Master") end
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
    if not ok or not name then break end
    if type(name) == "string" then
      local lower = name:lower()
      for _, kw in ipairs(db.keywords) do
        if lower:find(kw, 1, true) then
          out[#out + 1] = { name = name, expires = expires or 0, id = spellId or name }
          break
        end
      end
    end
  end
  return out
end

function HG.CheckFades()
  local now = GetTime()
  local auras = HG.CozyAuras()
  for _, a in ipairs(auras) do
    local key = tostring(a.id) .. ":" .. tostring(math.floor(a.expires))
    if not fireSeen[key] then
      fireSeen[key] = true
      if a.name:lower():find("campfire", 1, true) then cdb.campfires = (cdb.campfires or 0) + 1 end
    end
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
  if not db.widget then widget:Hide(); return end
  widget:Show()
  local lines = {}
  if levelling() then
    local r = rest()
    lines[1] = (r > 0) and ("Rested: " .. HG.FormatRest(r)) or "Not rested"
  else
    lines[1] = "Max level: enjoy the fire"
  end
  lines[2] = IsResting() and "|cff90e090Resting|r" or "|cffb0a090Out in the wild|r"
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
  widget:SetScript("OnUpdate", function(self, e)
    self.t = (self.t or 0) + e
    if self.t >= 5 then self.t = 0; HG.UpdateWidget(); HG.CheckFades() end
  end)
end

-- AFK and welcome back -----------------------------------------------------------------------------
function HG.OnAFKChanged()
  local afk = UnitIsAFK("player")
  if afk then
    afkStartRest = rest()
    if db.afkReminder and levelling() and not IsResting() and not UnitAffectingCombat("player") then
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
        local away = hours >= 1 and (" in %d hours away"):format(hours) or ""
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

-- Events --------------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("PLAYER_FLAGS_CHANGED")
ev:RegisterEvent("PLAYER_LOGOUT")
ev:RegisterEvent("PLAYER_UPDATE_RESTING")
ev:SetScript("OnEvent", function(_, event, arg1, arg2)
  if event == "ADDON_LOADED" then
    if arg1 ~= "Hearthglow" then return end
    HearthglowDB = HearthglowDB or {}
    HearthglowCharDB = HearthglowCharDB or {}
    db, cdb = HearthglowDB, HearthglowCharDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = v end end
    for k, v in pairs(CHAR_DEFAULTS) do if cdb[k] == nil then cdb[k] = v end end
    buildWidget()
    return
  end
  if not db then return end
  if event == "PLAYER_LOGOUT" then HG.OnLogout(); return end
  if not db.enabled then return end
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
SLASH_HEARTHGLOW1 = "/hearthglow"
SLASH_HEARTHGLOW2 = "/hg"
local toggles = { afk = "afkReminder", fade = "fadeWarning", welcome = "welcome", widget = "widget", sound = "sound", toggle = "enabled" }
SlashCmdList.HEARTHGLOW = function(input)
  local cmd, rest_ = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = (cmd or ""):lower()
  if toggles[cmd] then
    local key = toggles[cmd]
    db[key] = not db[key]
    say(key .. " " .. (db[key] and "on" or "off"))
    HG.UpdateWidget()
  elseif cmd == "keyword" and rest_ ~= "" then
    table.insert(db.keywords, rest_:lower()); say("watching buffs containing \"" .. rest_:lower() .. "\"")
  elseif cmd == "stats" then
    say(("rested XP gathered with Hearthglow: %s. Campfires enjoyed: %d."):format(HG.FormatRest(cdb.lifetimeRest or 0), cdb.campfires or 0))
  elseif cmd == "test" then
    HG.Toast("Welcome back, traveller. The fire kept you warm: +2.5 bubbles (13% of a level).")
  else
    say("v" .. HG.VERSION .. " commands:")
    say("/hg stats: rested XP and campfires so far")
    say("/hg afk | fade | welcome | widget | sound | toggle: switch features")
    say("/hg keyword <word>: also watch buffs with this word")
  end
end
