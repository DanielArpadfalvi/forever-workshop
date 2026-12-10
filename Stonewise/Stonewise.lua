-- Stonewise: who in the group has a soulstone, and for how long?
-- Watches the Soulstone Resurrection buff on you and your group (by spell id, so it works in any language).
-- /stones lists who holds one, who placed it and the minutes left; useful for raid leaders and healers too.
-- For warlocks: one line out of combat when a stone you placed is gone, saying whether it ran out or was used.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local UnitBuff = UnitBuff or function(unit, i)
  local a = C_UnitAuras and C_UnitAuras.GetAuraDataByIndex and C_UnitAuras.GetAuraDataByIndex(unit, i, "HELPFUL")
  if not a then return nil end
  local function hide(v) if issecretvalue and issecretvalue(v) then return nil end return v end
  -- a hidden name stays a (blank) string so aura loops go on to the next aura
  return hide(a.name) or "", a.icon, hide(a.applications), a.dispelName, hide(a.duration), hide(a.expirationTime), hide(a.sourceUnit), nil, nil, hide(a.spellId)
end
-- The Forever client hides some event payloads ("secret" values); events carrying one are skipped.
local function hasSecret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
Stonewise = {}
local S = Stonewise
S.VERSION = "0.1.5"
S.IDS = { [20707] = true, [20762] = true, [20763] = true, [20764] = true, [20765] = true }

local defaults = { notify = true }
local stones = {}      -- holder name -> { by, expires }
local queue = {}
S.SCAN_GAP = 0.5       -- a raid fires many aura events: at most two full scans a second
local lastScan, dirty = -1, false

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc080ffStonewise|r " .. msg) end
S.print = print_

function S.Units()
  local out = { "player" }
  if IsInRaid and IsInRaid() then
    for i = 1, (GetNumGroupMembers and GetNumGroupMembers() or 0) do out[#out + 1] = "raid" .. i end
  else
    for i = 1, 4 do out[#out + 1] = "party" .. i end
  end
  return out
end

-- Soulstone on a unit: caster name, expiration time (GetTime based), or nil.
-- nil, true when some aura could not be read: then "no stone" is not certain.
function S.Stone(unit)
  local hidden = false
  for i = 1, 40 do
    local name, _, _, _, _, expires, source, _, _, id = UnitBuff(unit, i)
    if not name then return nil, hidden end
    if issecretvalue and issecretvalue(id) then id = nil end
    if id == nil then hidden = true end
    if issecretvalue and issecretvalue(expires) then expires = nil end
    if id and S.IDS[id] then
      local by = source and UnitName(source)
      if issecretvalue and issecretvalue(by) then by = nil end   -- hidden caster name
      return by or "?", expires or 0
    end
  end
  return nil
end

-- Buffs of a group member who is far away or offline cannot be read: their stone is kept as it was.
local function flag(fn, u)
  if not fn then return true end
  local ok, v = pcall(fn, u)
  if not ok or v == nil or (issecretvalue and issecretvalue(v)) then return true end -- unknown: assume yes
  return v and true or false
end
local function readable(u)
  return flag(UnitIsConnected, u) and flag(UnitIsVisible, u)
end

-- Paused on this character (/stones off): stones are still followed quietly, but nothing is said.
function S.Paused() return S.char ~= nil and S.char.paused == true end

function S.Scan()
  lastScan, dirty = GetTime(), false
  S.frame:SetScript("OnUpdate", nil)
  local seen, present, me, now = {}, {}, UnitName("player"), GetTime()
  for _, u in ipairs(S.Units()) do
    local name = UnitExists(u) and UnitName(u)
    if issecretvalue and issecretvalue(name) then name = nil end   -- hidden names are skipped
    if name and not present[name] then
      present[name] = true
      local by, expires, hidden
      if readable(u) then
        local a, b = S.Stone(u)
        if a then by, expires = a, b else hidden = b end
      end
      if by then
        seen[name] = { by = by, expires = expires }
      elseif hidden and stones[name] then
        seen[name] = stones[name] -- hidden aura ids (in combat or instances): keep the stone we knew about
      elseif not readable(u) and stones[name] and not (stones[name].expires and stones[name].expires > 0 and stones[name].expires < now) then
        seen[name] = stones[name]
      end
    end
  end
  for name, old in pairs(stones) do
    -- someone who left the group took the stone along: nothing to report
    if not seen[name] and present[name] and old.by == me and S.warlock and S.db.notify and not S.Paused() then
      local left = (old.expires or 0) - now
      if old.expires and old.expires > 0 and left <= 15 then
        queue[#queue + 1] = string.format("Your soulstone on %s ran out.", name)
      else
        queue[#queue + 1] = string.format("Your soulstone on %s is gone (used, cancelled or out of range).", name)
      end
    end
  end
  stones = seen
  return S.Flush()
end

function S.Flush()
  if S.Paused() then queue = {}; return 0 end
  if #queue == 0 or (InCombatLockdown and InCombatLockdown()) then return 0 end
  local k = #queue
  for _, m in ipairs(queue) do print_(m) end
  queue = {}
  return k
end

function S.List()
  local out, now = {}, GetTime()
  for name, s in pairs(stones) do
    local mins = (s.expires and s.expires > 0) and math.max(0, math.floor((s.expires - now) / 60 + 0.5)) or nil
    out[#out + 1] = { name = name, by = s.by, mins = mins }
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

local function help() print_("/stones  who has a soulstone  ·  /stones notify on|off  ·  /stones off|on  pause on this character") end

function S.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help()
  elseif cmd == "off" or cmd == "pause" then S.char.paused = true; queue = {}; print_("Paused on this character. /stones on to resume.")
  elseif cmd == "on" or cmd == "resume" then S.char.paused = nil; print_("On again.")
  elseif cmd == "" and S.Paused() then print_("Paused – /stones on to resume.")
  elseif cmd == "notify" then S.db.notify = arg ~= "off"; print_("Soulstone notes " .. (S.db.notify and "on" or "off"))
  elseif cmd == "" then
    S.Scan()
    local list = S.List()
    if #list == 0 then print_("Nobody in your group has a soulstone."); return end
    local parts = {}
    for _, e in ipairs(list) do
      parts[#parts + 1] = string.format("%s (from %s%s)", e.name, e.by, e.mins and (", " .. e.mins .. " min") or "")
    end
    print_("Soulstones: " .. table.concat(parts, ", "))
  else help() end
end

-- Scan now, or a moment later when the last scan was very recent.
function S.Request()
  if GetTime() - lastScan >= S.SCAN_GAP then return S.Scan() end
  if not dirty then
    dirty = true
    S.frame:SetScript("OnUpdate", function()
      if GetTime() - lastScan >= S.SCAN_GAP then S.Scan() end
    end)
  end
end

function S.OnEvent(_, e, unit)
  if hasSecret(unit) then return end
  if e == "PLAYER_LOGIN" then S.Init()
  elseif e == "UNIT_AURA" then
    if unit == "player" or (type(unit) == "string" and (unit:find("^party%d") or unit:find("^raid%d"))) then S.Request() end
  elseif e == "GROUP_ROSTER_UPDATE" then S.Scan()
  elseif e == "PLAYER_REGEN_ENABLED" then S.Flush(); S.Request()   -- auras hidden in combat are readable again
  end
end

-- Saved settings are rebuilt from known fields only (a damaged file cannot break the addon).
function S.Sanitize(db, cdb)
  db = type(db) == "table" and db or {}
  cdb = type(cdb) == "table" and cdb or {}
  local out = {}
  for k, v in pairs(defaults) do
    if type(db[k]) == type(v) then out[k] = db[k] else out[k] = v end
  end
  return out, { paused = cdb.paused == true or nil }
end

-- Is a slash command already used by the game or another addon?
function S.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "STONEWISE" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function S.Init()
  StonewiseDB, StonewiseCharDB = S.Sanitize(StonewiseDB, StonewiseCharDB)
  S.db = StonewiseDB
  S.char = StonewiseCharDB
  local _, class = UnitClass("player")
  S.warlock = class == "WARLOCK"
  for _, ev in ipairs({ "UNIT_AURA", "GROUP_ROSTER_UPDATE", "PLAYER_REGEN_ENABLED" }) do S.frame:RegisterEvent(ev) end
  -- "/stonewise" always; the short "/stones" only if nothing else uses it
  SLASH_STONEWISE1 = "/stonewise"
  if SLASH_STONEWISE2 == nil and not S.SlashTaken("/stones") then SLASH_STONEWISE2 = "/stones" end
  SlashCmdList.STONEWISE = S.Slash
  S.Scan()
end

S.frame = CreateFrame("Frame")
S.frame:RegisterEvent("PLAYER_LOGIN")
S.frame:SetScript("OnEvent", S.OnEvent)
