-- Epitaph: every death gets a tombstone and a fitting epitaph.
-- Reads only what is on screen when you die (zone, level, your target, falling or
-- swimming), so it works with Forever's combat restrictions.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local EP = {}
_G.Epitaph = EP
EP.VERSION = "0.1.7"
EP.CMD = "/rip"   -- the command shown in help; /epitaph when another addon already owns /rip

-- Is a slash command free (not used by the game or another addon)?
function EP.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.EPITAPH then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "EPITAPH" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- /epitaph always; the short /rip only when nothing else uses it
function EP.RegisterSlash()
  SLASH_EPITAPH1 = "/epitaph"
  if EP.SlashFree("/rip") then SLASH_EPITAPH2 = "/rip"; EP.CMD = "/rip" else SLASH_EPITAPH2 = nil; EP.CMD = "/epitaph" end
end
local MAX_GRAVES = 300
local DEFAULTS = { enabled = true, sound = true, graves = {} }

-- {name} {killer} {zone} {level} {class} {n}
EP.LINES = {
  killer = {
    "{killer} sends their regards.",
    "Thought {killer} looked friendly. {killer} disagreed.",
    "Bravely ran towards {killer}. Less bravely stopped running.",
    "Here lies {name}, who said \"I can take {killer}.\"",
    "{killer}: 1, {name}: 0.",
    "Survived by {killer}, who is doing fine.",
    "Asked {killer} for directions.",
    "Pulled {killer}. {killer} pulled harder.",
    "Last words: \"It's only {killer}.\"",
    "Will be remembered by {killer} as lunch.",
  },
  fall = {
    "Discovered that {zone} has gravity.",
    "Took the scenic route down.",
    "Thought it was a short drop.",
    "Here lies {name}. Most of {name}.",
    "Forgot the parachute. Forgot to own a parachute.",
    "The ground in {zone} was faster.",
  },
  water = {
    "Held their breath. Not long enough.",
    "Went for a swim in {zone}. Still swimming, technically.",
    "Was looking for the Murloc village. Found it.",
  },
  generic = {
    "Level {level} {class}. Gone, but not forgotten until the spirit healer.",
    "Died doing what they loved: standing in {zone}.",
    "Here lies {name}, death number {n}. Practice makes perfect.",
    "Should have rested at that campfire.",
    "Was certain the healer had mana.",
    "\"Brb\", they said.",
    "Pressed the wrong button. Repeatedly.",
    "Their repair bill will be legendary.",
    "Loved by all. Pulled by too many.",
    "Took the long way back to the corpse. Twice.",
  },
}

local db
local stone, lastGrave

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffb0b0c0Epitaph:|r " .. msg) end

-- Paused on this character (/rip off): deaths are still written to the graveyard, but no tombstone and no sound.
function EP.Paused() return type(EpitaphCharDB) == "table" and EpitaphCharDB.paused == true end

function EP.Fill(line, ctx)
  return (line:gsub("{(%a+)}", function(k) return tostring(ctx[k] or "?") end))
end

function EP.Pick(kind, ctx, avoid)
  local list = EP.LINES[kind] or EP.LINES.generic
  local line
  for _ = 1, 5 do
    line = EP.Fill(list[math.random(#list)], ctx)
    if line ~= avoid then break end
  end
  return line
end

-- Names the 12.x client hides ("secret" values) are treated as unknown.
local function text(v)
  if issecretvalue and issecretvalue(v) then return nil end
  if type(v) == "string" and v ~= "" then return v end
end
EP.Text = text

-- In instances the game can hide ("secret") whether the target exists or is hostile; testing such a value errors
-- in the death handler and would lose the grave. Hidden means "no killer known".
function EP.HostileTarget()
  local ok, hostile = pcall(function()
    local exists = UnitExists("target")
    if issecretvalue and issecretvalue(exists) then return false end
    if not exists then return false end
    local can = UnitCanAttack("player", "target")
    if issecretvalue and issecretvalue(can) then return false end
    return can and true or false
  end)
  return ok and hostile
end

-- This character's next death number. The graveyard is shared by the whole account and keeps only the
-- last MAX_GRAVES, so its length is neither this character's count nor a running count (0.1.6).
function EP.NextNumber()
  local c = EpitaphCharDB
  if type(c) ~= "table" then return #db.graves + 1 end
  if type(c.deaths) ~= "number" or c.deaths ~= c.deaths or c.deaths < 0 then
    local me, n = text(UnitName("player")), 0
    if me then for _, g in ipairs(db.graves) do if g.name == me then n = n + 1 end end end
    c.deaths = n
  end
  return math.floor(c.deaths) + 1
end

function EP.Context()
  local ctx = {
    name = text(UnitName("player")) or "Adventurer",
    level = UnitLevel("player"),
    class = (UnitClass("player")),
    zone = (GetSubZoneText and GetSubZoneText() ~= "" and GetSubZoneText()) or (GetRealZoneText and GetRealZoneText()) or "Azeroth",
    n = EP.NextNumber(),
    ts = time(),
  }
  local kind = "generic"
  if IsFalling and IsFalling() then kind = "fall"
  elseif IsSwimming and IsSwimming() then kind = "water"
  elseif EP.HostileTarget() and text(UnitName("target")) then
    ctx.killer = text(UnitName("target"))
    kind = "killer"
  end
  ctx.kind = kind
  return ctx
end

-- Tombstone ----------------------------------------------------------------------------
local function solid(parent, layer, r, g, b, a)
  local t = parent:CreateTexture(nil, layer)
  t:SetColorTexture(r, g, b, a or 1)
  return t
end

local function button(parent, text, x, w, fn)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, 24)
  b:SetPoint("BOTTOM", parent, "BOTTOM", x, 18)
  b:SetText(text)
  b:SetScript("OnClick", fn)
  return b
end

local function buildStone()
  stone = CreateFrame("Frame", "EpitaphStone", UIParent)
  stone:SetSize(300, 330)
  stone:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
  stone:SetFrameStrata("DIALOG")
  stone:SetMovable(true); stone:EnableMouse(true)
  stone:RegisterForDrag("LeftButton")
  stone:SetScript("OnDragStart", stone.StartMoving)
  stone:SetScript("OnDragStop", stone.StopMovingOrSizing)
  -- the stone: a slab with a rounded-looking top made of stacked bars
  local body = solid(stone, "BACKGROUND", 0.42, 0.43, 0.47)
  body:SetPoint("TOPLEFT", 0, -60); body:SetPoint("BOTTOMRIGHT", 0, 0)
  for i, inset in ipairs({ 64, 34, 16, 6 }) do
    local cap = solid(stone, "BACKGROUND", 0.42, 0.43, 0.47)
    cap:SetPoint("TOPLEFT", inset, -(i - 1) * 15); cap:SetPoint("TOPRIGHT", -inset, -(i - 1) * 15); cap:SetHeight(16)
  end
  local shade = solid(stone, "BORDER", 0, 0, 0, 0.18)
  shade:SetPoint("TOPRIGHT", 0, -60); shade:SetPoint("BOTTOMRIGHT"); shade:SetWidth(22)
  local grass = solid(stone, "ARTWORK", 0.24, 0.42, 0.2)
  grass:SetPoint("BOTTOMLEFT", -12, -6); grass:SetPoint("BOTTOMRIGHT", 12, -6); grass:SetHeight(14)

  stone.rip = stone:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  stone.rip:SetPoint("TOP", 0, -22); stone.rip:SetText("R.I.P."); stone.rip:SetTextColor(0.15, 0.15, 0.18)
  stone.name = stone:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  stone.name:SetPoint("TOP", 0, -70); stone.name:SetTextColor(0.1, 0.1, 0.12)
  stone.dates = stone:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  stone.dates:SetPoint("TOP", 0, -96); stone.dates:SetTextColor(0.18, 0.18, 0.2)
  stone.text = stone:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  stone.text:SetPoint("TOP", 0, -126); stone.text:SetWidth(250); stone.text:SetTextColor(0.08, 0.08, 0.1)
  stone.where = stone:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  stone.where:SetPoint("BOTTOM", 0, 56); stone.where:SetWidth(260); stone.where:SetTextColor(0.2, 0.2, 0.22)

  button(stone, "Share", -96, 84, function() EP.Share() end)
  button(stone, "Another", 0, 84, function() EP.Reroll() end)
  button(stone, "Close", 96, 84, function() stone:Hide() end)
  tinsert(UISpecialFrames, "EpitaphStone")
  stone:Hide()
end

function EP.ShowStone(g)
  if not stone then buildStone() end
  lastGrave = g
  stone.name:SetText("Here lies " .. g.name)
  stone.dates:SetText(("Level %d %s · %s"):format(g.level or 0, g.class or "", date("%d %b %Y", g.ts)))
  stone.text:SetText("\"" .. g.line .. "\"")
  stone.where:SetText(("%s · death #%d"):format(g.zone or "", g.n or 0))
  stone:Show()
end

function EP.Reroll()
  if not lastGrave then return end
  lastGrave.line = EP.Pick(lastGrave.kind, lastGrave, lastGrave.line)
  EP.ShowStone(lastGrave)
end

function EP.ShareText(g)
  return ("[Epitaph] Here lies %s, level %d: \"%s\""):format(g.name, g.level or 0, g.line)
end

-- Your party, or instance chat when you are only in an instance group (a battleground); nil when alone.
function EP.GroupChannel()
  if not IsInGroup then return nil end
  local okH, home = pcall(IsInGroup, LE_PARTY_CATEGORY_HOME or 1)
  if okH and home == true then return "PARTY" end
  local okI, inst = pcall(IsInGroup, LE_PARTY_CATEGORY_INSTANCE or 2)
  if okI and inst == true then return "INSTANCE_CHAT" end
  return nil
end

local function chatLocked()
  local lock = C_ChatInfo and C_ChatInfo.InChatMessagingLockdown
  if not lock then return false end
  local ok, locked = pcall(lock)
  if not ok or (issecretvalue and issecretvalue(locked)) then return false end
  return locked == true
end

-- Only to your group: the epitaph can name another player, so it never goes to /say.
function EP.Share()
  if not lastGrave then return end
  local channel = EP.GroupChannel()
  if not channel then
    say("you are not in a group, so nothing was sent. " .. EP.ShareText(lastGrave))
    return
  end
  if chatLocked() then say("chat is locked right now (boss encounter), so nothing was sent. Try again after the fight."); return end
  if not pcall(SendChatMessage, EP.ShareText(lastGrave), channel) then say("the game did not send your epitaph.") end
end

function EP.OnDeath()
  local ctx = EP.Context()
  ctx.line = EP.Pick(ctx.kind, ctx)
  table.insert(db.graves, ctx)
  while #db.graves > MAX_GRAVES do table.remove(db.graves, 1) end
  if type(EpitaphCharDB) == "table" then EpitaphCharDB.deaths = ctx.n end
  db.total = (db.total or 0) + 1
  if EP.Paused() then return end
  EP.ShowStone(ctx)
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_QUEST_FAILED or 847, "Master") end
end

-- Graveyard statistics ------------------------------------------------------------------
function EP.Stats()
  local zones, killers = {}, {}
  for _, g in ipairs(db.graves) do
    if g.zone then zones[g.zone] = (zones[g.zone] or 0) + 1 end
    if g.killer then killers[g.killer] = (killers[g.killer] or 0) + 1 end
  end
  local function top(t)
    local best, n = nil, 0
    for k, v in pairs(t) do if v > n then best, n = k, v end end
    return best, n
  end
  local z, zn = top(zones)
  local k, kn = top(killers)
  return { deaths = math.max(db.total or 0, #db.graves), zone = z, zoneN = zn, killer = k, killerN = kn }
end

-- Events ----------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
EP.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_DEAD")
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "Epitaph" then return end
    EpitaphDB = EpitaphDB or {}
    db = EpitaphDB
    for k, v in pairs(DEFAULTS) do if db[k] == nil then db[k] = (type(v) == "table") and {} or v end end
    if type(EpitaphCharDB) ~= "table" then EpitaphCharDB = {} end
    -- 0.1.6: a fresh, capped graveyard of well-formed graves only (a bad entry broke /rip list and /rip last)
    local clean = {}
    if type(db.graves) == "table" then
      for _, g in ipairs(db.graves) do
        if type(g) == "table" and type(g.line) == "string" and type(g.name) == "string"
          and (g.level == nil or type(g.level) == "number") and (g.ts == nil or type(g.ts) == "number")
          and (g.n == nil or type(g.n) == "number") then
          clean[#clean + 1] = g
        end
      end
    end
    while #clean > MAX_GRAVES do table.remove(clean, 1) end
    db.graves = clean
    if type(db.total) ~= "number" or db.total ~= db.total or db.total < #clean then db.total = #clean end
  elseif event == "PLAYER_DEAD" and db and db.enabled then
    EP.OnDeath()
  end
end)

EP.RegisterSlash()
SlashCmdList.EPITAPH = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if cmd == "off" or cmd == "pause" then
    EpitaphCharDB.paused = true
    if stone then stone:Hide() end
    say("paused on this character. " .. EP.CMD .. " on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    EpitaphCharDB.paused = nil
    say("on.")
  elseif cmd == "" and EP.Paused() then
    say("paused – " .. EP.CMD .. " on to resume")
  elseif cmd == "last" then
    if db.graves[#db.graves] then EP.ShowStone(db.graves[#db.graves]) else say("no graves yet. Keep it that way!") end
  elseif cmd == "list" or cmd == "graveyard" then
    local s = EP.Stats()
    say(("%d deaths. Favourite place to die: %s (%d). Nemesis: %s (%d)."):format(s.deaths, s.zone or "-", s.zoneN or 0, s.killer or "-", s.killerN or 0))
    for i = #db.graves, math.max(1, #db.graves - 9), -1 do
      local g = db.graves[i]
      say(("  %s, lvl %d, %s: \"%s\""):format(date("%Y-%m-%d", g.ts), g.level or 0, g.zone or "", g.line))
    end
  elseif cmd == "test" then
    local ctx = EP.Context()
    ctx.kind = "killer"; ctx.killer = ctx.killer or "a Kobold Miner"
    ctx.line = EP.Pick("killer", ctx)
    EP.ShowStone(ctx)
  elseif cmd == "toggle" then
    db.enabled = not db.enabled; say("tombstones " .. (db.enabled and "on" or "off"))
  elseif cmd == "sound" then
    db.sound = not db.sound; say("sound " .. (db.sound and "on" or "off"))
  else
    say("v" .. EP.VERSION .. ": " .. EP.CMD .. " last | list | test | toggle | sound")
    say(EP.CMD .. " off | on - pause or resume tombstones and sound on this character (deaths are still noted quietly)")
  end
end
