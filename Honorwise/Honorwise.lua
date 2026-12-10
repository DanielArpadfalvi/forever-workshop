-- Honorwise: is this player still worth honor today?
-- Honorable kills of the same player lose value each time on the same day: 10% less per repeated kill
-- (100%, 90%, ... 10%, then nothing from the 11th kill), the patch 1.12 rule Classic has used since January 2020.
-- The "Estimated Honor Points" in the kill line ignore this reduction, so the daily total applies it.
-- Honorwise counts your honorable kills per player from the game's own "dies, honorable kill" lines, shows on enemy
-- player tooltips how many times you killed them today and what the next kill is worth, and tells you once, out of
-- combat, when someone is worth nothing more. /honor: today's kills, estimated honor and the players you farm most.
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Honorwise = {}
local H = Honorwise
H.VERSION = "0.1.5"

local queue = {}

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffe0c040Honorwise|r " .. msg) end
H.print = print_
-- /honor off pauses the tooltip line and notes on this character; kills are still counted silently.
local function paused() return HonorwiseCharDB and HonorwiseCharDB.paused and true or false end
H.IsPaused = paused

-- Next kill value in percent after n kills today (1.12 / Classic: -10% per repeated kill, nothing after 10).
H.STEP, H.CAP = 10, 10
function H.Next(n) return math.max(0, 100 - H.STEP * (n or 0)) end

-- Global string -> pattern; %s and %d become captures, in order.
function H.Pattern(fmt)
  local mark, kinds = string.char(1), {}
  local p = fmt:gsub("%%(%d)%$([sd])", function(_, k) kinds[#kinds + 1] = k; return mark end)
  p = p:gsub("%%([sd])", function(k) kinds[#kinds + 1] = k; return mark end)
  p = p:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
  local i = 0
  p = p:gsub(mark, function() i = i + 1; return kinds[i] == "d" and "(%d+)" or "(.-)" end)
  return "^" .. p .. "$"
end

function H.Build()
  H.pats = {}
  for _, f in ipairs({ COMBATLOG_HONORGAIN or "%s dies, honorable kill Rank: %s (Estimated Honor Points: %d)",
                       COMBATLOG_HONORGAIN_NO_RANK or "%s dies, honorable kill (Estimated Honor Points: %d)" }) do
    H.pats[#H.pats + 1] = H.Pattern(f)
  end
end

-- name, honor points, or nil.
function H.Parse(msg)
  for _, p in ipairs(H.pats) do
    local caps = { msg:match(p) }
    if #caps >= 2 then return caps[1], tonumber(caps[#caps]) or 0 end
  end
  return nil
end

function H.Day()
  local d = H.db.day
  local now = time()
  if now >= (d.ends or 0) then
    local left = (C_DateAndTime and C_DateAndTime.GetSecondsUntilDailyReset and C_DateAndTime.GetSecondsUntilDailyReset()) or (GetQuestResetTime and GetQuestResetTime()) or 0
    if left <= 0 then left = 86400 - (now % 86400) end
    H.db.day = { kills = {}, honor = 0, n = 0, ends = now + left }
    d = H.db.day
  end
  return d
end

local function secret(v) return issecretvalue and issecretvalue(v) end
local function strip(n)
  if type(n) ~= "string" or secret(n) then return nil end
  return n:match("^([^%-]+)") or n
end

function H.Kill(name, honor)
  name = strip(name)
  if not name or not H.db then return 0 end
  local d = H.Day()
  local n = (d.kills[name] or 0) + 1
  d.kills[name] = n
  -- the kill line's estimate ignores diminishing returns: this kill is worth Next(n - 1) percent of it
  d.n, d.honor = d.n + 1, d.honor + (honor or 0) * H.Next(n - 1) / 100
  if n == H.CAP and H.db.notify and not paused() then
    queue[#queue + 1] = string.format("%s killed %d times today: |cffff6060no more honor from them|r until the daily reset.", name, n)
  end
  H.Flush()
  return n
end

function H.Flush()
  if paused() then queue = {}; return 0 end
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  return k
end

function H.TipText(name)
  name = strip(name)
  if not name then return nil end
  local n = H.Day().kills[name] or 0
  if n == 0 then return nil end
  local nx = H.Next(n)
  return string.format("Honorable kills today: %d (next: %s)", n, nx > 0 and (nx .. "% honor") or "no honor"), nx
end

function H.OnTooltip(tip)
  if not H.db or not H.db.tooltip or paused() then return end
  local _, unit = tip:GetUnit()
  if not unit or secret(unit) then return end
  local okP, isP = pcall(UnitIsPlayer, unit)
  if not okP or secret(isP) then return end
  local okE, enemy = pcall(function() return UnitIsEnemy and UnitIsEnemy("player", unit) end)
  if not okE or secret(enemy) then return end
  if not isP or not enemy then return end
  if not unit or not UnitIsPlayer(unit) or not (UnitIsEnemy and UnitIsEnemy("player", unit)) then return end
  local text, nx = H.TipText(UnitName(unit))
  if text then
    if nx > 0 then tip:AddLine(text, 0.9, 0.8, 0.3) else tip:AddLine(text, 1, 0.4, 0.4) end
    tip:Show()
  end
end

local function help()
  print_("/honor  today's kills  ·  /honor tooltip on|off  ·  /honor notify on|off")
  print_("/honor off | on  pause or resume the tooltip line and notes on this character (kills are still counted quietly)")
end

function H.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    HonorwiseCharDB.paused = true; queue = {}
    print_("paused on this character. /honor on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    HonorwiseCharDB.paused = nil
    print_("on again.")
  elseif cmd == "" and paused() then print_("paused – /honor on to resume")
  elseif cmd == "help" then help()
  elseif cmd == "tooltip" then H.db.tooltip = arg ~= "off"; print_("Tooltip line " .. (H.db.tooltip and "on" or "off"))
  elseif cmd == "notify" then H.db.notify = arg ~= "off"; print_("Notes " .. (H.db.notify and "on" or "off"))
  elseif cmd == "" then
    local d = H.Day()
    if d.n == 0 then print_("No honorable kills today."); return end
    local list = {}
    for name, n in pairs(d.kills) do list[#list + 1] = { name = name, n = n } end
    table.sort(list, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.name < b.name end)
    local parts, spent = {}, 0
    for i, e in ipairs(list) do
      if e.n >= H.CAP then spent = spent + 1 end
      if i <= 5 then parts[#parts + 1] = string.format("%s %d", e.name, e.n) end
    end
    print_(string.format("Today: %d honorable kills on %d players, about %d honor. Reset in %d h.", d.n, #list, math.floor(d.honor + 0.5),
      math.max(0, math.floor((d.ends - time()) / 3600 + 0.5))))
    print_(string.format("   Most killed: %s%s", table.concat(parts, ", "), spent > 0 and string.format("  (%d worth no more honor)", spent) or ""))
  else help() end
end

function H.OnEvent(_, e, msg)
  if hasSecret(msg) then return end
  if e == "PLAYER_LOGIN" then H.Init()
  elseif e == "CHAT_MSG_COMBAT_HONOR_GAIN" then
    local name, honor = H.Parse(msg or "")
    if name then H.Kill(name, honor) end
  elseif e == "PLAYER_REGEN_ENABLED" then H.Flush()
  end
end

-- Saved data is rebuilt from known fields with the right types; anything else is dropped.
local function num(v, lo) return (type(v) == "number" and v == v and v >= lo and v < 1e12) and v or nil end
function H.Sanitize(db)
  db = type(db) == "table" and db or {}
  local out = { notify = db.notify ~= false, tooltip = db.tooltip ~= false }
  local d = type(db.day) == "table" and db.day or {}
  local day = { kills = {}, honor = num(d.honor, 0) or 0, n = 0, ends = num(d.ends, 0) or 0 }
  if type(d.kills) == "table" then
    local count = 0
    for name, k in pairs(d.kills) do
      k = num(k, 1)
      if type(name) == "string" and name ~= "" and #name <= 64 and k and count < 2000 then
        day.kills[name] = math.floor(k); day.n = day.n + day.kills[name]; count = count + 1
      end
    end
  end
  day.n = math.max(day.n, math.floor(num(d.n, 0) or 0))
  out.day = day
  return out
end

-- "/honor" only if no other addon uses it; "/honorwise" always.
function H.SlashTaken(cmd)
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= H.Slash then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "HONORWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function H.Init()
  HonorwiseDB = H.Sanitize(HonorwiseDB)
  H.db = HonorwiseDB
  if type(HonorwiseCharDB) ~= "table" then HonorwiseCharDB = {} end
  H.Build()
  H.frame:RegisterEvent("CHAT_MSG_COMBAT_HONOR_GAIN"); H.frame:RegisterEvent("PLAYER_REGEN_ENABLED")
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tip) if tip == GameTooltip then H.OnTooltip(tip) end end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetUnit", H.OnTooltip)
  end
  SLASH_HONORWISE1 = "/honorwise"
  if SLASH_HONORWISE2 == nil and not H.SlashTaken("/honor") then SLASH_HONORWISE2 = "/honor" end
  SlashCmdList.HONORWISE = H.Slash
end

H.frame = CreateFrame("Frame")
H.frame:RegisterEvent("PLAYER_LOGIN")
H.frame:SetScript("OnEvent", H.OnEvent)
