-- Good Company: after a dungeon, thank the people who made it a good run.
-- One click whispers a kind line; if they also use Good Company, the kudos are
-- counted in their collection. Uses only out-of-combat group and chat APIs.
-- SendChatMessage lives in C_ChatInfo on the 12.x engine; looked up at call time.
local function SendChatMessage(...)
  local f = (C_ChatInfo and C_ChatInfo.SendChatMessage) or _G.SendChatMessage
  if f then return f(...) end
end

local GC = {}
_G.GoodCompany = GC
GC.VERSION = "0.1.6"

local PREFIX = "GoodCompany"
local MIN_RUN = 8 * 60      -- seconds inside together before we offer the card
local KEEP_RUN = 2 * 3600   -- a saved run older than this is not resumed after /reload
local PARTY_FRESH = 15 * 60 -- the group as seen outside counts for a run started this soon after
local MAX_LOG = 100
local MATES_KEEP = 2 * 3600 -- kudos are accepted from the group of a run that ended this recently
local RATE = 600            -- one kudos per person per kind every 10 minutes
local DEFAULTS = { enabled = true, whisper = true, signature = true, sound = true,
  received = {}, given = {}, log = {}, lastFrom = {} }

GC.KINDS = {
  { key = "heals", label = "Heals",   long = "Great heals",        line = "Thanks for the great heals in %s!" },
  { key = "tank",  label = "Tanking", long = "Solid tanking",      line = "Thanks for the solid tanking in %s!" },
  { key = "fun",   label = "Fun",     long = "Great company",      line = "That %s run was a lot of fun, thanks for the good company!" },
  { key = "help",  label = "Helpful", long = "Patient & helpful",  line = "Thanks for being patient and helpful in %s!" },
}
local KIND = {}
for _, k in ipairs(GC.KINDS) do KIND[k.key] = k end

local db
local run -- { place, start, members = { [fullName] = { name, class } } }

-- Paused on this character (/gc off): no card, no toast, no sound; kudos sent to you are still counted quietly.
function GC.IsPaused() return type(GoodCompanyCharDB) == "table" and GoodCompanyCharDB.paused == true end

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff7fd0a0Good Company:|r " .. msg) end

-- The 12.x client can hide names inside instances ("secret" values); those members are skipped.
local function secret(v) return issecretvalue and issecretvalue(v) end
local function text(v) if not secret(v) and type(v) == "string" and v ~= "" then return v end end

local function fullName(unit)
  local name, realm = UnitName(unit)
  name, realm = text(name), text(realm)
  if not name then return nil end
  if realm then return name .. "-" .. realm end
  return name
end

local function inPartyInstance()
  if not IsInInstance then return false end
  local inside, kind = IsInInstance()
  return inside and (kind == "party" or kind == "raid")
end

local function instanceName()
  if GetInstanceInfo then
    local name = GetInstanceInfo()
    if name and name ~= "" then return name end
  end
  return GetRealZoneText and GetRealZoneText() or "the dungeon"
end

-- Run tracking -----------------------------------------------------------------------
-- Names can be hidden inside instances, so the group is also read outside (on every roster
-- change and when leaving) and merged into the run.
local function snapshotInto(members)
  for i = 1, 4 do
    local unit = "party" .. i
    if UnitExists(unit) then
      local fn = fullName(unit)
      if fn then
        local _, class = UnitClass(unit)
        members[fn] = { name = fn:match("^[^-]+"), class = text(class) }
      end
    end
  end
end

function GC.SnapshotGroup()
  if run then snapshotInto(run.members); run.seen = time() end
  if db and not inPartyInstance() and GetNumGroupMembers() > 0 then
    local party = { at = time(), members = {} }
    snapshotInto(party.members)
    if next(party.members) then db.party = party end
  end
end

local function setRun(r)
  run = r
  if db then db.run = r end
end

local function isDead()
  if not UnitIsDeadOrGhost then return false end
  local ok, v = pcall(UnitIsDeadOrGhost, "player")
  return ok and not secret(v) and v and true or false
end

local function finish()
  local finished = run
  setRun(nil)
  if not finished then return end
  snapshotInto(finished.members)
  -- remembered for a while, so their kudos still count after the group breaks up
  local names = {}
  for fn in pairs(finished.members) do names[fn] = true end
  if db and next(names) then db.mates = { at = time(), names = names } end
  if time() - finished.start >= MIN_RUN and next(finished.members) then
    GC.ShowCard(finished)
  end
end
GC.Finish = finish

function GC.CheckInstance()
  local inside = inPartyInstance()
  if inside and run and run.place ~= instanceName() then finish() end -- on to another dungeon
  if inside and run then
    run.outside = nil
  elseif inside and GetNumGroupMembers() > 0 then
    setRun({ place = instanceName(), start = time(), members = {} })
    if db.party and time() - (db.party.at or 0) <= PARTY_FRESH then
      for k, v in pairs(db.party.members) do run.members[k] = v end
    end
    GC.SnapshotGroup()
  elseif not inside and run then
    -- released after a wipe: the graveyard is outside, but the run goes on
    if isDead() then run.outside = run.outside or time(); return end
    finish()
  end
end

-- A group that breaks up ends the run (the card still comes when it was long enough).
function GC.OnRoster()
  if run and GetNumGroupMembers() == 0 and not inPartyInstance() then finish(); return end
  GC.SnapshotGroup()
end

-- Sending kudos -------------------------------------------------------------------------
-- Returns true when the thank-you went out. During a chat lockdown (an encounter running) nothing is sent.
function GC.Send(target, kindKey, place)
  local k = KIND[kindKey]
  if not k or not target then return false end
  local CI = C_ChatInfo
  if CI and CI.InChatMessagingLockdown then
    local okL, locked = pcall(CI.InChatMessagingLockdown)
    if okL and locked == true then
      say("chat is locked right now (an encounter is running); nothing was sent. Try again in a moment.")
      return false
    end
  end
  if db.whisper then
    local line = k.line:format(place or "the dungeon")
    if db.signature then line = line .. " (Good Company)" end
    if not pcall(SendChatMessage, line, "WHISPER", nil, target) then say("the whisper could not be sent."); return false end
  end
  if CI and CI.SendAddonMessage then
    pcall(CI.SendAddonMessage, PREFIX, "K\t" .. kindKey .. "\t" .. (place or ""), "WHISPER", target)
  end
  db.given[kindKey] = (db.given[kindKey] or 0) + 1
  return true
end

-- Receiving kudos ------------------------------------------------------------------------
local toast
local function showToast(text)
  if not toast then
    toast = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    toast:SetSize(380, 54)
    toast:SetPoint("TOP", UIParent, "TOP", 0, -120)
    if toast.SetBackdrop then
      toast:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 } })
      toast:SetBackdropColor(0.05, 0.12, 0.09, 0.92)
      toast:SetBackdropBorderColor(0.5, 0.85, 0.65, 1)
    end
    toast.text = toast:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    toast.text:SetPoint("CENTER")
    toast.text:SetWidth(350)
    -- a click dismisses it early
    toast:EnableMouse(true)
    toast:SetScript("OnMouseUp", function(self) self:Hide() end)
    GC.toast = toast
    toast:SetScript("OnUpdate", function(self, e)
      self.left = self.left - e
      if self.left < 1 then self:SetAlpha(math.max(self.left, 0)) end
      if self.left <= 0 then self:Hide() end
    end)
  end
  toast.text:SetText(text)
  toast.left = 7
  toast:SetAlpha(1)
  toast:Show()
end

-- Place names arrive from other players: no escape codes, bounded length, cut on a UTF-8 boundary.
local function cleanPlace(p)
  if type(p) ~= "string" then return "" end
  p = p:gsub("[%c|]", "")
  if #p > 60 then
    local cut = 60
    while cut > 0 and p:byte(cut + 1) and p:byte(cut + 1) >= 128 and p:byte(cut + 1) < 192 do cut = cut - 1 end
    p = p:sub(1, cut)
  end
  return p
end
GC.CleanPlace = cleanPlace

-- "Name" for players of our realm, "Name-Realm" for others: the same key fullName() builds from a unit.
local function normalize(sender)
  local base, realm = sender:match("^([^-]+)%-(.+)$")
  if not base then return sender end
  local mine = GetNormalizedRealmName and GetNormalizedRealmName()
  if mine == nil or secret(mine) or realm == mine then return base end
  return sender
end

-- Kudos count only from someone in the group now, or in the group of a run that ended recently.
function GC.IsMate(sender)
  local key = normalize(sender)
  for i = 1, 4 do
    local unit = "party" .. i
    if UnitExists(unit) and fullName(unit) == key then return true end
  end
  local m = db.mates
  if type(m) == "table" and type(m.at) == "number" and time() - m.at <= MATES_KEEP and type(m.names) == "table"
    and m.names[key] then return true end
  if run and type(run.members) == "table" and run.members[key] then return true end
  return false
end

local function pruneLastFrom(now)
  for key, t in pairs(db.lastFrom) do
    if type(t) ~= "number" or now - t >= RATE or now < t then db.lastFrom[key] = nil end
  end
end

function GC.Receive(sender, kindKey, place)
  local k = KIND[kindKey]
  if not k then return false end
  local now = time()
  -- One kudos per person per kind every 10 minutes keeps the counts honest.
  local key = sender .. ":" .. kindKey
  if db.lastFrom[key] and now - db.lastFrom[key] < RATE then return false end
  if not GC.IsMate(sender) then return false end
  pruneLastFrom(now)
  db.lastFrom[key] = now
  place = cleanPlace(place)
  db.received[kindKey] = (db.received[kindKey] or 0) + 1
  table.insert(db.log, 1, { from = sender, kind = kindKey, place = place, ts = now })
  while #db.log > MAX_LOG do table.remove(db.log) end
  if GC.IsPaused() then return true end
  local short = sender:match("^[^-]+") or sender
  local where = (place and place ~= "") and (" in " .. place) or ""
  showToast(("|cff7fd0a0%s|r from %s%s"):format(k.long, short, where))
  if db.sound and PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.UI_QUEST_ROLLING_FORWARD_01 or SOUNDKIT.IG_QUEST_LIST_COMPLETE or 618, "Master") end
  return true
end

function GC.Total(t)
  local n = 0
  for _, v in pairs(t) do n = n + v end
  return n
end

-- The thank-you card -------------------------------------------------------------------------
local card
local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c and c.colorStr then return "|c" .. c.colorStr end
  return "|cffffffff"
end

function GC.HideAll()
  if card then card:Hide() end
  if toast then toast:Hide() end
end

function GC.ShowCard(r)
  if not card then
    card = CreateFrame("Frame", "GoodCompanyCard", UIParent, "BasicFrameTemplateWithInset")
    card:SetSize(430, 210)
    card:SetPoint("CENTER", UIParent, "CENTER", 0, 120)
    card:SetMovable(true); card:EnableMouse(true)
    card:RegisterForDrag("LeftButton")
    card:SetScript("OnDragStart", card.StartMoving)
    card:SetScript("OnDragStop", card.StopMovingOrSizing)
    card:SetFrameStrata("DIALOG")
    tinsert(UISpecialFrames, "GoodCompanyCard")
    card.title = card:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    card.title:SetPoint("TOP", card, "TOP", 0, -5)
    card.sub = card:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    card.sub:SetPoint("TOPLEFT", card, "TOPLEFT", 16, -32)
    card.sub:SetText("Who made this a good run? One click sends a thank-you.")
    card.rows = {}
    for i = 1, 4 do
      local row = CreateFrame("Frame", nil, card)
      row:SetSize(400, 26)
      row:SetPoint("TOPLEFT", card, "TOPLEFT", 14, -50 - (i - 1) * 32)
      row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      row.name:SetPoint("LEFT", row, "LEFT", 2, 0)
      row.name:SetWidth(120); row.name:SetJustifyH("LEFT")
      row.buttons = {}
      for j, k in ipairs(GC.KINDS) do
        local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        b:SetSize(66, 22)
        b:SetPoint("LEFT", row, "LEFT", 124 + (j - 1) * 68, 0)
        b:SetText(k.label)
        b:SetScript("OnClick", function()
          if not card.test and not GC.Send(row.target, k.key, card.place) then return end
          for _, other in ipairs(row.buttons) do other:Disable() end
          row.name:SetText(row.name:GetText() .. " |cff7fd0a0thanked|r")
        end)
        row.buttons[j] = b
      end
      card.rows[i] = row
    end
  end
  card.place = r.place
  card.test = r.test
  card.title:SetText("Good company in " .. (r.place or "the dungeon") .. "?")
  local i = 0
  for fn, m in pairs(r.members) do
    i = i + 1
    if i > 4 then break end
    local row = card.rows[i]
    row.target = fn
    row.name:SetText(classColor(m.class) .. (m.name or fn) .. "|r")
    for _, b in ipairs(row.buttons) do b:Enable() end
    row:Show()
  end
  for j = i + 1, 4 do card.rows[j]:Hide() end
  card:Show()
end

function GC.CardForCurrentGroup()
  local r = { place = run and run.place or (GetRealZoneText and GetRealZoneText()) or "the world", start = time(), members = {} }
  local saved = run
  run = r
  GC.SnapshotGroup()
  run = saved
  if next(r.members) then GC.ShowCard(r) else say("you are not in a party.") end
end

-- Saved data ------------------------------------------------------------------------------------
local function count(v) return (type(v) == "number" and v == v and v >= 0 and v < 1e9) and math.floor(v) or nil end

-- Builds a clean copy of the saved data: wrong types dropped, the log capped, stale rate-limit keys gone.
function GC.Sanitize(src)
  src = type(src) == "table" and src or {}
  local out = {}
  for k, v in pairs(DEFAULTS) do
    if type(v) == "boolean" then
      if type(src[k]) == "boolean" then out[k] = src[k] else out[k] = v end
    end
  end
  out.received, out.given = {}, {}
  for _, kk in ipairs(GC.KINDS) do
    out.received[kk.key] = type(src.received) == "table" and count(src.received[kk.key]) or nil
    out.given[kk.key] = type(src.given) == "table" and count(src.given[kk.key]) or nil
  end
  out.log = {}
  if type(src.log) == "table" then
    for _, e in ipairs(src.log) do
      if #out.log >= MAX_LOG then break end
      if type(e) == "table" and type(e.from) == "string" and KIND[e.kind] and type(e.ts) == "number" then
        out.log[#out.log + 1] = { from = e.from, kind = e.kind, place = cleanPlace(e.place), ts = e.ts }
      end
    end
  end
  out.lastFrom = {}
  local now = type(time) == "function" and time() or 0
  if type(src.lastFrom) == "table" then
    for key, t in pairs(src.lastFrom) do
      if type(key) == "string" and type(t) == "number" and t <= now and now - t < RATE then out.lastFrom[key] = t end
    end
  end
  if type(src.party) == "table" and type(src.party.at) == "number" and type(src.party.members) == "table" then out.party = src.party end
  if type(src.mates) == "table" and type(src.mates.at) == "number" and type(src.mates.names) == "table"
    and now - src.mates.at <= MATES_KEEP then out.mates = src.mates end
  out.run = src.run -- checked when it is resumed
  return out
end

-- Is a slash command free (not used by the game or another addon)?
function GC.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= SlashCmdList.GOODCOMPANY then return false end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "GOODCOMPANY" and type(key) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

-- Events ---------------------------------------------------------------------------------------
local ev = CreateFrame("Frame")
GC.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("PLAYER_ENTERING_WORLD")
ev:RegisterEvent("ZONE_CHANGED_NEW_AREA")
ev:RegisterEvent("GROUP_ROSTER_UPDATE")
ev:RegisterEvent("CHAT_MSG_ADDON")
ev:SetScript("OnEvent", function(_, event, ...)
  if event == "ADDON_LOADED" then
    if ... ~= "GoodCompany" then return end
    GoodCompanyDB = GC.Sanitize(GoodCompanyDB)
    db = GoodCompanyDB
    GoodCompanyCharDB = type(GoodCompanyCharDB) == "table" and GoodCompanyCharDB or {}
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then C_ChatInfo.RegisterAddonMessagePrefix(PREFIX) end
    -- a run from before /reload goes on
    local r = db.run
    if type(r) == "table" and type(r.members) == "table" and type(r.start) == "number"
      and (r.seen == nil or type(r.seen) == "number") and time() - (r.seen or r.start) <= KEEP_RUN then run = r
    else db.run = nil end
    return
  end
  if event == "PLAYER_LOGIN" then
    -- the short /gc only when the game or another addon does not use it (every addon has loaded by now)
    if SLASH_GOODCOMPANY2 == nil and GC.SlashFree("/gc") then SLASH_GOODCOMPANY2 = "/gc" end
    return
  end
  if not db then return end
  -- /gc toggle turns off only the card after dungeons: kudos sent to you are still counted
  if not db.enabled and event ~= "CHAT_MSG_ADDON" then return end
  if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
    if not GC.IsPaused() then GC.CheckInstance() end
  elseif event == "GROUP_ROSTER_UPDATE" then
    if not GC.IsPaused() then GC.OnRoster() end
  elseif event == "CHAT_MSG_ADDON" then
    local prefix, msg, channel, sender = ...
    if secret(prefix) or prefix ~= PREFIX then return end
    if secret(channel) or channel ~= "WHISPER" then return end -- kudos are only ever whispered
    msg, sender = text(msg), text(sender)
    if not msg or not sender then return end
    local kind, kindKey, place = strsplit("\t", msg)
    if kind == "K" then GC.Receive(sender, kindKey, place) end
  end
end)

-- Slash commands -------------------------------------------------------------------------------------
SLASH_GOODCOMPANY1 = "/goodcompany"
SlashCmdList.GOODCOMPANY = function(input)
  local cmd = (input or ""):lower():match("^%s*(%S*)")
  if type(GoodCompanyCharDB) ~= "table" then GoodCompanyCharDB = {} end
  if cmd == "off" or cmd == "pause" then
    GoodCompanyCharDB.paused = true; GC.HideAll(); setRun(nil)
    say("paused on this character (no card, toast or sound). /gc on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    GoodCompanyCharDB.paused = nil; say("on again for this character.")
  elseif cmd == "" and GC.IsPaused() then
    say("paused – /gc on to resume")
  elseif cmd == "help" then
    say("commands: /gc card | stats | whisper | signature | sound | toggle (card after dungeons) | test")
    say("/gc off pauses Good Company on this character, /gc on resumes it.")
  elseif cmd == "card" then
    GC.CardForCurrentGroup()
  elseif cmd == "stats" or cmd == "" then
    say(("you have received %d kudos and given %d."):format(GC.Total(db.received), GC.Total(db.given)))
    for _, k in ipairs(GC.KINDS) do
      say(("  %s: %d received, %d given"):format(k.long, db.received[k.key] or 0, db.given[k.key] or 0))
    end
    for i = 1, math.min(5, #db.log) do
      local e = db.log[i]
      say(("  %s: %s from %s %s"):format(date("%b %d", e.ts), KIND[e.kind] and KIND[e.kind].long or e.kind,
        e.from:match("^[^-]+") or e.from, (e.place and e.place ~= "") and ("in " .. e.place) or ""))
    end
    if cmd == "" then say("commands: /gc card | stats | whisper | signature | sound | toggle | test | off | on | help") end
  elseif cmd == "whisper" then
    db.whisper = not db.whisper; say("thank-you whispers " .. (db.whisper and "on" or "off"))
  elseif cmd == "signature" then
    db.signature = not db.signature; say("\"(Good Company)\" signature " .. (db.signature and "on" or "off"))
  elseif cmd == "sound" then
    db.sound = not db.sound; say("sound " .. (db.sound and "on" or "off"))
  elseif cmd == "toggle" then
    db.enabled = not db.enabled; say("card after dungeons " .. (db.enabled and "on" or "off"))
  elseif cmd == "test" then
    showToast("|cff7fd0a0Great heals|r from Testfriend in The Deadmines")
    GC.ShowCard({ test = true, place = "The Deadmines", members = {
      ["Aldren"] = { name = "Aldren", class = "PRIEST" }, ["Brakka"] = { name = "Brakka", class = "WARRIOR" } } })
  else
    say("unknown command. Try /gc")
  end
end
