-- Second Wind: spirit healer or corpse run?
-- When you release and when you talk to the spirit healer, Second Wind shows what the spirit healer would cost:
-- which equipped items would break or turn red from the durability loss, how long resurrection sickness lasts at
-- your level, and how far your corpse is, with a rough run time. It never clicks anything for you.
SecondWind = {}
local S = SecondWind
S.VERSION = "0.1.4"
S.LOSS = 0.25        -- durability lost on every equipped item
S.GHOST_SPEED = 7    -- yards per second, rough
S.LOW = 0.2          -- at or below this share a damaged item shows yellow in the game (red is broken)

local defaults = { announce = true, auto = true, deaths = 0, runs = 0, healers = 0, rezzes = 0 }
S.SICKNESS_ID = 15007
S.WINDOW = 120       -- seconds: the spirit healer talk or a res offer counts for the next coming back to life
S.DELAY = 1.5        -- after release the game moves you to the graveyard; read the distance from there

local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
local function num(v) if type(v) == "number" and not secret(v) then return v end end

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cff8fe3d0Second Wind|r " .. msg) end
S.print = print_

S.SLOTS = { [1] = "Head", [3] = "Shoulder", [5] = "Chest", [6] = "Waist", [7] = "Legs", [8] = "Feet", [9] = "Wrist",
  [10] = "Hands", [16] = "Main Hand", [17] = "Off Hand", [18] = "Ranged" }
S.ORDER = { 1, 3, 5, 6, 7, 8, 9, 10, 16, 17, 18 }

-- Resurrection sickness in minutes (original game rules; Forever may differ).
function S.SicknessMinutes(level)
  level = level or 1
  if level <= 10 then return 0 end
  if level < 20 then return level - 10 end
  return 10
end

-- Durability after a spirit healer res, item by item.
function S.Durability()
  local items, broken, low = {}, {}, {}
  local cur, max, after = 0, 0, 0
  for _, slot in ipairs(S.ORDER) do
    local okd, c, m = pcall(GetInventoryItemDurability, slot)
    c, m = okd and num(c), okd and num(m)
    if c and m and m > 0 then
      local a = math.max(0, c - math.floor(m * S.LOSS))
      local name = S.SLOTS[slot]
      local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
      if type(link) == "string" and not secret(link) then name = link end
      local it = { slot = slot, name = name, cur = c, max = m, after = a }
      items[#items + 1] = it
      cur, max, after = cur + c, max + m, after + a
      if a == 0 and c > 0 then broken[#broken + 1] = it
      elseif a > 0 and a / m <= S.LOW and c / m > S.LOW then low[#low + 1] = it end
    end
  end
  return {
    items = items, broken = broken, low = low,
    pctNow = max > 0 and math.floor(cur / max * 100 + 0.5) or 100,
    pctAfter = max > 0 and math.floor(after / max * 100 + 0.5) or 100,
  }
end

local function xy(v)
  if not v then return nil end
  if v.GetXY then return v:GetXY() end
  return v.x, v.y
end

-- Yards from you to your corpse, or nil when unknown.
function S.CorpseDistance()
  if not (C_Map and C_Map.GetBestMapForUnit and C_DeathInfo and C_DeathInfo.GetCorpseMapPosition) then return nil end
  local ok, d = pcall(S.RawDistance)
  if ok and num(d) then return d end
  return nil
end

function S.RawDistance()
  local map = C_Map.GetBestMapForUnit("player")
  if not map or secret(map) then return nil end
  if not map then return nil end
  local corpse = C_DeathInfo.GetCorpseMapPosition(map)
  local me = C_Map.GetPlayerMapPosition and C_Map.GetPlayerMapPosition(map, "player")
  if not corpse or not me then return nil end
  local c1, w1 = C_Map.GetWorldPosFromMapPos(map, corpse)
  local c2, w2 = C_Map.GetWorldPosFromMapPos(map, me)
  if not w1 or not w2 or c1 ~= c2 then return nil end
  local x1, y1 = xy(w1)
  local x2, y2 = xy(w2)
  if not x1 or not x2 then return nil end
  return math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2)
end

local function span(sec)
  sec = math.floor(sec + 0.5)
  if sec < 60 then return sec .. "s" end
  local m, s = math.floor(sec / 60), sec % 60
  return s > 0 and string.format("%dm %ds", m, s) or (m .. "m")
end
S.span = span

-- The comparison, as data.
function S.Compare()
  local level = num(UnitLevel("player")) or 1
  local d = S.Durability()
  local dist = S.CorpseDistance()
  local r = {
    level = level, sick = S.SicknessMinutes(level), dur = d,
    dist = dist, run = dist and (dist / S.GHOST_SPEED) or nil,
  }
  -- Recommendation: run back unless the run is clearly longer than the sickness and nothing would break.
  if not dist then r.advice = "unknown"
  elseif #d.broken > 0 then r.advice = "run"
  elseif r.sick == 0 then
    -- no sickness: the healer only costs durability, worth it for a long run when nothing turns yellow
    r.advice = (#d.low == 0 and r.run > 60) and "healer" or "run"
  elseif r.run > r.sick * 60 then r.advice = "healer"
  else r.advice = "run" end
  return r
end

local function itemList(list, max)
  local out = {}
  for i, it in ipairs(list) do
    if i > max then out[#out + 1] = "+" .. (#list - max); break end
    out[#out + 1] = it.name
  end
  return table.concat(out, ", ")
end
S.itemList = itemList

function S.Lines()
  local r = S.Compare()
  local lines = {}
  lines[#lines + 1] = "|cffffffffSpirit healer|r"
  if r.sick > 0 then
    lines[#lines + 1] = string.format("  Resurrection sickness: |cffff7060%d min|r at level %d", r.sick, r.level)
  else
    lines[#lines + 1] = string.format("  No resurrection sickness at level %d", r.level)
  end
  lines[#lines + 1] = string.format("  Durability %d%% -> |cffffd060%d%%|r", r.dur.pctNow, r.dur.pctAfter)
  if #r.dur.broken > 0 then lines[#lines + 1] = "  |cffff7060Would break: " .. itemList(r.dur.broken, 4) .. "|r" end
  if #r.dur.low > 0 then lines[#lines + 1] = "  |cffffd060Would turn yellow: " .. itemList(r.dur.low, 4) .. "|r" end
  lines[#lines + 1] = "|cffffffffCorpse run|r"
  if r.dist then
    lines[#lines + 1] = string.format("  %d yards, about %s", math.floor(r.dist + 0.5), span(r.run))
  else
    lines[#lines + 1] = "  |cff808080Distance unknown (another map, or not released yet)|r"
  end
  local adv = { run = "|cff60ff80Run back.|r", healer = "|cffffd060The spirit healer is faster.|r", unknown = "" }
  if adv[r.advice] ~= "" then lines[#lines + 1] = adv[r.advice] end
  return lines, r
end

-- One chat line.
function S.Summary()
  local r = S.Compare()
  local parts = {}
  parts[#parts + 1] = r.sick > 0 and (r.sick .. " min sickness") or "no sickness"
  parts[#parts + 1] = string.format("durability %d%% -> %d%%", r.dur.pctNow, r.dur.pctAfter)
  if #r.dur.broken > 0 then parts[#parts + 1] = "|cffff7060breaks " .. itemList(r.dur.broken, 3) .. "|r" end
  if #r.dur.low > 0 then parts[#parts + 1] = "yellow: " .. itemList(r.dur.low, 3) end
  local corpse = r.dist and string.format("corpse %d yd (~%s)", math.floor(r.dist + 0.5), span(r.run)) or "corpse distance unknown"
  local adv = r.advice == "run" and " Run back." or (r.advice == "healer" and " Spirit healer is faster." or "")
  return "Spirit healer: " .. table.concat(parts, ", ") .. ". " .. corpse .. "." .. adv, r
end

-- Paused on this character (/wind off): deaths are still counted quietly, but nothing is shown or said.
function S.Paused() return S.char ~= nil and S.char.paused == true end

-- the command the player can type: /wind, or /secondwind when another addon owns /wind
local function c(text) return (text:gsub("/wind", S.CMD or "/wind")) end

local function help()
  print_(c("/wind  window  ·  /wind check  ·  /wind stats  ·  /wind announce on|off"))
  print_(c("/wind off|on  pause on this character  ·  /wind auto off|on  open the card at the spirit healer by itself"))
end

function S.Slash(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "off" or cmd == "pause" then
    S.char.paused = true
    if S.Hide then S.Hide() end
    print_(c("Paused on this character. /wind on to resume."))
  elseif cmd == "on" or cmd == "resume" then S.char.paused = nil; print_("On again.")
  elseif cmd == "auto" then
    S.db.auto = arg ~= "off"; print_(c("Card at the spirit healer " .. (S.db.auto and "opens by itself" or "only with /wind")))
  elseif cmd == "" and S.Paused() then print_(c("Paused – /wind on to resume."))
  elseif cmd == "" then if S.Toggle then S.Toggle() end
  elseif cmd == "check" then print_((S.Summary()))
  elseif cmd == "stats" then
    print_(string.format("Deaths: %d. Corpse runs: %d. Spirit healer: %d. Resurrected as a ghost: %d.", S.db.deaths, S.db.runs, S.db.healers, S.db.rezzes))
  elseif cmd == "announce" then
    S.db.announce = arg ~= "off"; print_("Messages on release " .. (S.db.announce and "on" or "off"))
  else help() end
end

-- Does the player have resurrection sickness? nil when the game does not say.
function S.Sick()
  if C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID then
    local ok, a = pcall(C_UnitAuras.GetPlayerAuraBySpellID, S.SICKNESS_ID)
    if ok then return a ~= nil end
    return nil
  end
  if UnitDebuff then
    for i = 1, 40 do
      local name, _, _, _, _, _, _, _, _, id = UnitDebuff("player", i)
      if not name then return false end
      if num(id) == S.SICKNESS_ID then return true end
    end
    return false
  end
  return nil
end

-- How did we come back? "healer", "rez" (someone resurrected you) or "run".
function S.HowBack(now, level)
  -- with the accept hooked, only a res you accepted counts; a declined or expired offer does not
  local rezAt = S.hooked and S.acceptedAt or (not S.hooked and S.rezAt) or nil
  if rezAt and now - rezAt <= S.WINDOW then
    if not (S.healerAt and S.healerAt > rezAt) then return "rez" end
  end
  if S.healerAt and now - S.healerAt <= S.WINDOW then
    -- talking to the spirit healer and walking away is still a corpse run; sickness (above level 10) tells them apart
    local sick = S.Sick()
    if sick == nil or sick or S.SicknessMinutes(level) == 0 then return "healer" end
  end
  return "run"
end

local function inBattleground()
  local ok, inside, kind = pcall(IsInInstance)
  return ok and inside and (kind == "pvp" or kind == "arena")
end

function S.Announce()
  if not (UnitIsGhost and UnitIsGhost("player")) then return end
  if S.Paused() then return end
  if S.db.announce and not inBattleground() then print_((S.Summary())) end
  if S.Refresh then S.Refresh() end
end

local released = false
local function count(how)
  if how == "healer" then S.db.healers = S.db.healers + 1
  elseif how == "rez" then S.db.rezzes = S.db.rezzes + 1
  else S.db.runs = S.db.runs + 1 end
end
local function reset() S.healerAt, S.rezAt, S.acceptedAt, released = nil, nil, nil, false end

function S.OnEvent(_, e, ...)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "PLAYER_DEAD" then
    S.db.deaths = S.db.deaths + 1
    released = false
    S.dismissed = nil   -- a new death: the card may open again
  elseif e == "PLAYER_ALIVE" then
    -- fires on release (now a ghost) and on some resurrections
    if UnitIsGhost and UnitIsGhost("player") and not released then
      released = true
      S.healerAt, S.rezAt = nil, nil
      if C_Timer and C_Timer.After then C_Timer.After(S.DELAY, S.Announce) else S.Announce() end
    end
  elseif e == "CONFIRM_XP_LOSS" then
    -- talking to the spirit healer; a card the player closed stays closed until the next death
    if S.Show and S.db.auto and not S.Paused() and not S.dismissed then S.Show() end
    S.healerAt = GetTime()
  elseif e == "RESURRECT_REQUEST" then
    S.rezAt = GetTime()
  elseif e == "PLAYER_UNGHOST" then
    if S.Hide then S.Hide() end
    -- a battleground spirit guide brings everyone back in waves: not a corpse run
    if inBattleground() then reset(); return end
    local level = num(UnitLevel("player")) or 1
    local how = S.HowBack(GetTime(), level)
    if how == "run" and S.healerAt and GetTime() - S.healerAt <= S.WINDOW and C_Timer and C_Timer.After then
      -- the Resurrection Sickness aura can arrive a moment after the unghost: look again before deciding
      local healerAt = S.healerAt
      C_Timer.After(1, function()
        local keep = S.healerAt
        S.healerAt = healerAt
        count(S.HowBack(GetTime(), level))
        S.healerAt = keep
      end)
      reset()
      return
    end
    count(how)
    reset()
  end
end

-- Is a slash command free (not used by the game or another addon)?
function S.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= S.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "SECONDWIND" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or (issecretvalue and issecretvalue(v)) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function S.Init()
  if type(SecondWindDB) ~= "table" then SecondWindDB = {} end
  -- saved values of the wrong type (a damaged file) fall back to the defaults; counts are whole and not negative
  for k, v in pairs(defaults) do
    local cur = SecondWindDB[k]
    if type(cur) ~= type(v) or (type(v) == "number" and (cur ~= cur or cur < 0 or cur >= 2^31)) then SecondWindDB[k] = v
    elseif type(v) == "number" then SecondWindDB[k] = math.floor(cur) end
  end
  S.db = SecondWindDB
  if type(SecondWindCharDB) ~= "table" then SecondWindCharDB = {} end
  if SecondWindCharDB.paused ~= true then SecondWindCharDB.paused = nil end
  S.char = SecondWindCharDB
  if hooksecurefunc and AcceptResurrect and not S.hooked then
    S.hooked = true
    hooksecurefunc("AcceptResurrect", function() S.acceptedAt = GetTime() end)
    if DeclineResurrect then hooksecurefunc("DeclineResurrect", function() S.rezAt = nil end) end
  end
  -- /secondwind always; the short /wind only when nothing else uses it
  SLASH_SECONDWIND1 = "/secondwind"
  if S.SlashFree("/wind") then SLASH_SECONDWIND2 = "/wind"; S.CMD = "/wind" else SLASH_SECONDWIND2 = nil; S.CMD = "/secondwind" end
  SlashCmdList.SECONDWIND = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "CONFIRM_XP_LOSS", "RESURRECT_REQUEST" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
