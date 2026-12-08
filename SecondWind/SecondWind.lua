-- Second Wind: spirit healer or corpse run?
-- When you release and when you talk to the spirit healer, Second Wind shows what the spirit healer would cost:
-- which equipped items would break or turn red from the durability loss, how long resurrection sickness lasts at
-- your level, and how far your corpse is, with a rough run time. It never clicks anything for you.
SecondWind = {}
local S = SecondWind
S.VERSION = "0.1.0"
S.LOSS = 0.25        -- durability lost on every equipped item
S.GHOST_SPEED = 7    -- yards per second, rough
S.LOW = 0.2          -- below this share the item shows yellow/red in the game

local defaults = { announce = true, deaths = 0, runs = 0, healers = 0 }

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
    local c, m = GetInventoryItemDurability(slot)
    if c and m and m > 0 then
      local a = math.max(0, c - math.floor(m * S.LOSS))
      local name = S.SLOTS[slot]
      local link = GetInventoryItemLink and GetInventoryItemLink("player", slot)
      if link then name = link end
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
  local map = C_Map.GetBestMapForUnit("player")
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
  local level = UnitLevel("player") or 1
  local d = S.Durability()
  local dist = S.CorpseDistance()
  local r = {
    level = level, sick = S.SicknessMinutes(level), dur = d,
    dist = dist, run = dist and (dist / S.GHOST_SPEED) or nil,
  }
  -- Recommendation: run back unless the run is clearly longer than the sickness and nothing would break.
  if not dist then r.advice = "unknown"
  elseif #d.broken > 0 then r.advice = "run"
  elseif r.sick == 0 and #d.low == 0 then r.advice = (r.run > 60) and "healer" or "run"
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
  if #r.dur.low > 0 then lines[#lines + 1] = "  |cffffd060Would turn red: " .. itemList(r.dur.low, 4) .. "|r" end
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
  if #r.dur.low > 0 then parts[#parts + 1] = "red: " .. itemList(r.dur.low, 3) end
  local corpse = r.dist and string.format("corpse %d yd (~%s)", math.floor(r.dist + 0.5), span(r.run)) or "corpse distance unknown"
  local adv = r.advice == "run" and " Run back." or (r.advice == "healer" and " Spirit healer is faster." or "")
  return "Spirit healer: " .. table.concat(parts, ", ") .. ". " .. corpse .. "." .. adv, r
end

local function help()
  print_("/wind  window  ·  /wind check  ·  /wind stats  ·  /wind announce on|off")
end

function S.Slash(msg)
  local cmd, arg = (msg or ""):lower():match("^%s*(%S*)%s*(.-)%s*$")
  if cmd == "" then if S.Toggle then S.Toggle() end
  elseif cmd == "check" then print_((S.Summary()))
  elseif cmd == "stats" then
    print_(string.format("Deaths: %d. Corpse runs: %d. Spirit healer: %d.", S.db.deaths, S.db.runs, S.db.healers))
  elseif cmd == "announce" then
    S.db.announce = arg ~= "off"; print_("Messages on release " .. (S.db.announce and "on" or "off"))
  else help() end
end

local released = false
function S.OnEvent(_, e, ...)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "PLAYER_DEAD" then
    S.db.deaths = S.db.deaths + 1
    released = false
  elseif e == "PLAYER_ALIVE" then
    -- fires on release (now a ghost) and on some resurrections
    if UnitIsGhost and UnitIsGhost("player") then
      released = true
      if S.db.announce then print_((S.Summary())) end
      if S.Refresh then S.Refresh() end
    end
  elseif e == "CONFIRM_XP_LOSS" then
    -- talking to the spirit healer
    if S.Show then S.Show() end
    S.atHealer = true
  elseif e == "PLAYER_UNGHOST" then
    if S.atHealer then S.db.healers = S.db.healers + 1 else S.db.runs = S.db.runs + 1 end
    S.atHealer, released = false, false
    if S.Hide then S.Hide() end
  end
end

function S.Init()
  SecondWindDB = SecondWindDB or {}
  for k, v in pairs(defaults) do if SecondWindDB[k] == nil then SecondWindDB[k] = v end end
  S.db = SecondWindDB
  SLASH_SECONDWIND1 = "/wind"; SLASH_SECONDWIND2 = "/secondwind"
  SlashCmdList.SECONDWIND = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST", "CONFIRM_XP_LOSS" }) do S.frame:RegisterEvent(e) end
S.frame:SetScript("OnEvent", S.OnEvent)
