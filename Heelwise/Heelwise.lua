-- Heelwise: is my pet set up right for where I am?
-- For hunters. Your pet's stance and autocast (Growl above all) want one setup when you play alone and another in a
-- dungeon with a tank. Heelwise keeps a solo and a group setup for this character and, out of combat, tells you in one
-- line when the pet does not match the place: Growl still on next to a tank, Aggressive stance in a dungeon, Growl
-- left off after the group broke up, Aspect of the Pack or the Cheetah dazing the party, no pet (or a dead one) at the
-- ready check. Nothing is clicked, cast or changed for you; right-click on the pet bar fixes autocast.
-- The checklist window lives in HeelwiseUI.lua.
Heelwise = {}
local H = Heelwise
H.VERSION = "0.1.1"
H.SLOTS = 10                    -- pet action bar
H.QUIET = 10                    -- seconds after login / reload: remember what is wrong, say nothing
H.ENTER_DELAY = 4               -- after a loading screen the pet comes back a moment later
H.CALL_PET = 883
H.GROWL_IDS = { [2649] = true, [14916] = true, [14917] = true, [14918] = true, [14919] = true, [14920] = true, [14921] = true }
H.DAZE_IDS = { [13159] = "Aspect of the Pack", [5118] = "Aspect of the Cheetah" }
H.CHEETAH = 5118                -- dazes only the hunter; the Pack dazes the whole party
H.STANCES = { PET_MODE_AGGRESSIVE = "aggressive", PET_MODE_DEFENSIVE = "defensive", PET_MODE_PASSIVE = "passive", PET_MODE_ASSIST = "assist",
  PET_MODE_DEFENSIVEASSIST = "defensive" }
H.STANCE_NAME = { aggressive = "Aggressive", defensive = "Defensive", passive = "Passive", assist = "Assist" }
H.GROWL = "@growl"              -- Growl's key in a setup, whatever the client calls it

local defaults = { warn = true, auto = true, sound = false, aspect = true, pet = true, where = "instance" }
local warned = {}               -- issue key -> true: said once in this place, until it is fixed
local lastKey                   -- the current place (solo / group in a dungeon with a tank ...)
local closedKey                 -- the window was closed by hand in this place: it does not open again by itself here
local pending                   -- a check that came in combat: { strong, force }
local quietUntil = 0

local function say(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffabd473Heelwise|r " .. msg) end
H.say = say

local function pack(...) return { n = select("#", ...), ... } end
local unpack_ = unpack or table.unpack

local function secret(...)
  if issecretvalue == nil then return false end
  for i = 1, select("#", ...) do if issecretvalue((select(i, ...))) then return true end end
  return false
end
H.secret = secret

-- Calls a client function that may be missing or fail; hidden ("secret") answers come back as nil.
local function call(f, ...)
  if type(f) ~= "function" then return nil end
  local r = pack(pcall(f, ...))
  if not r[1] then return nil end
  for i = 2, r.n do if secret(r[i]) then r[i] = nil end end
  return unpack_(r, 2, r.n)
end
H.call = call

local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then local n = call(C_Spell.GetSpellName, id); if type(n) == "string" then return n end end
  if GetSpellInfo then local n = call(GetSpellInfo, id); if type(n) == "string" then return n end end
  return nil
end

function H.IsPaused() return HeelwiseCharDB and HeelwiseCharDB.paused == true end

-- ---------------------------------------------------------------- reading the pet
-- One pet bar slot. Classic clients answer name, subtext, texture, isToken, isActive, autoCastAllowed,
-- autoCastEnabled; the 12.x engine answers name, texture, isToken, isActive, autoCastAllowed, autoCastEnabled, spellID.
function H.ReadSlot(i)
  if type(GetPetActionInfo) ~= "function" then return nil end
  local r = pack(pcall(GetPetActionInfo, i))
  if not r[1] then return nil end
  for k = 2, r.n do if secret(r[k]) then return nil end end
  local name = r[2]
  if type(name) ~= "string" or name == "" then return nil end
  local isToken, isActive, allowed, enabled, spellID
  if type(r[4]) == "string" or type(r[4]) == "number" then
    isToken, isActive, allowed, enabled = r[5], r[6], r[7], r[8]
  else
    isToken, isActive, allowed, enabled, spellID = r[4], r[5], r[6], r[7], r[8]
  end
  return { name = name, token = isToken and true or false, active = isActive and true or false,
    allowed = allowed and true or false, enabled = enabled and true or false,
    spellID = type(spellID) == "number" and spellID or nil }
end

function H.IsGrowl(slot)
  if slot.spellID and H.GROWL_IDS[slot.spellID] then return true end
  return slot.name == (spellName(2649) or "Growl")
end

-- The pet as far as the client shows it: nil when even its presence is hidden.
function H.ReadPet()
  local exists = call(UnitExists, "pet")
  if exists == nil and type(UnitExists) == "function" then
    local okk, v = pcall(UnitExists, "pet")
    if not okk or secret(v) then return nil end
  end
  if not exists then return { out = false } end
  local pet = { out = true, dead = call(UnitIsDead, "pet") and true or false, abilities = {}, read = false }
  for i = 1, H.SLOTS do
    local s = H.ReadSlot(i)
    if s then
      pet.read = true
      if s.token then
        if s.active and H.STANCES[s.name] then pet.stance = H.STANCES[s.name] end
      elseif s.allowed then
        pet.abilities[H.IsGrowl(s) and H.GROWL or s.name] = { name = s.name, on = s.enabled }
      end
    end
  end
  return pet
end

-- ---------------------------------------------------------------- where am I
-- Somebody else tanks: a member marked as tank, or (when nobody marked roles) a warrior in the group.
function H.TankInGroup()
  local raid = call(IsInRaid) and true or false
  local n = call(GetNumGroupMembers)
  if type(n) ~= "number" then return false end
  local prefix, count = raid and "raid" or "party", raid and n or n - 1
  if count > 40 then count = 40 end
  local warrior = false
  for i = 1, count do
    local u = prefix .. i
    if not call(UnitIsUnit, u, "player") then
      local role = call(UnitGroupRolesAssigned, u)
      if role == "TANK" then return true end
      local _, class = call(UnitClass, u)
      if class == "WARRIOR" then warrior = true end
    end
  end
  return warrior
end

-- kind: "solo" (not grouped), "group" (grouped in a dungeon or raid; anywhere with /heel groups everywhere),
-- "none" (grouped out in the world: nothing is checked there by default).
function H.Context()
  local inInst, ikind = call(IsInInstance)
  local instance = inInst and (ikind == "party" or ikind == "raid") and ikind or nil
  local grouped = call(IsInGroup) and true or false
  local ctx = { instance = instance, grouped = grouped }
  if not grouped then ctx.kind = "solo"
  elseif instance or (H.db and H.db.where == "everywhere") then ctx.kind = "group"
  else ctx.kind = "none" end
  if ctx.kind == "group" then ctx.tank = H.TankInGroup() end
  ctx.key = ctx.kind .. "|" .. (instance or "") .. "|" .. (ctx.tank and "tank" or "")
  return ctx
end

function H.DazeAspect()
  for i = 1, 40 do
    local name, sid
    if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
      local a = call(C_UnitAuras.GetAuraDataByIndex, "player", i, "HELPFUL")
      if type(a) ~= "table" then break end
      local okk, n, s = pcall(function() return a.name, a.spellId end)
      if okk and not secret(n, s) then name, sid = n, s end
    elseif UnitBuff then
      local r = pack(call(UnitBuff, "player", i))
      if r[1] == nil and r.n <= 1 then break end
      name, sid = r[1], r[10]
      if name == nil then break end
    else break end
    if sid and H.DAZE_IDS[sid] then return name or H.DAZE_IDS[sid], sid end
    if name then
      for id, fallback in pairs(H.DAZE_IDS) do
        if name == (spellName(id) or fallback) then return name, id end
      end
    end
  end
  return nil
end

local function knowsCallPet()
  local f = IsSpellKnown or (C_SpellBook and C_SpellBook.IsSpellKnown)
  if type(f) == "function" then
    local k = call(f, H.CALL_PET)
    if k ~= nil then return k and true or false end
  end
  local lvl = call(UnitLevel, "player")
  return type(lvl) ~= "number" or lvl >= 10
end

-- ---------------------------------------------------------------- setups
function H.DefaultProfile(kind)
  if kind == "solo" then return { avoid = { passive = true }, auto = { [H.GROWL] = true } } end
  return { avoid = { aggressive = true }, auto = { [H.GROWL] = false } }
end

function H.Profile(kind)
  local p = HeelwiseCharDB and HeelwiseCharDB.profiles and HeelwiseCharDB.profiles[kind]
  return p or H.DefaultProfile(kind), p ~= nil
end

-- The pet's stance and every autocast ability as they are now become this place's setup.
function H.SaveProfile(kind)
  local pet = H.ReadPet()
  if not pet or not pet.out or not pet.read then return false end
  local p = { stance = pet.stance, auto = {}, names = {} }
  for key, ab in pairs(pet.abilities) do p.auto[key] = ab.on; p.names[key] = ab.name end
  HeelwiseCharDB.profiles = HeelwiseCharDB.profiles or {}
  HeelwiseCharDB.profiles[kind] = p
  return true, p
end

local function onOff(v) return v and "|cff60ff60on|r" or "|cffff6060off|r" end
H.OnOff = onOff

function H.DescribeProfile(kind)
  local p, saved = H.Profile(kind)
  local parts = {}
  if p.stance then parts[#parts + 1] = "stance " .. H.STANCE_NAME[p.stance]
  elseif p.avoid then
    for st in pairs(p.avoid) do parts[#parts + 1] = "not " .. H.STANCE_NAME[st] end
  end
  local keys = {}
  for key in pairs(p.auto or {}) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local label = key == H.GROWL and "Growl" or ((p.names and p.names[key]) or key)
    parts[#parts + 1] = label .. " " .. (p.auto[key] and "on" or "off") .. ((kind == "group" and key == H.GROWL) and " (with a tank)" or "")
  end
  return (saved and "saved" or "default") .. ": " .. (#parts > 0 and table.concat(parts, ", ") or "nothing")
end

-- ---------------------------------------------------------------- what is wrong
local PLACE = { solo = "solo", group = "group" }

-- Issues for this place: { key, text, row }. strong: also whether a pet is out at all (instance entry, ready check, /heel check).
function H.Evaluate(ctx, pet, strong)
  local out = {}
  if ctx.kind ~= "solo" and ctx.kind ~= "group" then return out end
  local p = H.Profile(ctx.kind)
  if pet and pet.out and not pet.dead and pet.read then
    local st = pet.stance
    if st and ((p.stance and st ~= p.stance) or (not p.stance and p.avoid and p.avoid[st])) then
      local text
      if st == "aggressive" and ctx.kind == "group" then
        text = "Your pet is on |cffff6060Aggressive|r: it will pull packs on its own. Set it to Defensive on the pet bar."
      elseif st == "passive" and ctx.kind == "solo" then
        text = "Your pet is on |cffff6060Passive|r: it will not help you when something attacks you."
      else
        text = ("Your pet is on %s; your %s setup has %s."):format(H.STANCE_NAME[st] or st, PLACE[ctx.kind],
          p.stance and H.STANCE_NAME[p.stance] or "something else")
      end
      out[#out + 1] = { key = "stance", text = text, row = "stance" }
    end
    local keys = {}
    for key in pairs(p.auto or {}) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
      local want, ab = p.auto[key], pet.abilities[key]
      local applies = not (ctx.kind == "group" and key == H.GROWL and not ctx.tank)
      if ab and applies and ab.on ~= want then
        local text
        if key == H.GROWL and ab.on and ctx.kind == "group" then
          text = "|cffff6060Growl autocast is on|r with a tank in the group: it pulls threat off the tank. Right-click Growl on the pet bar."
        elseif key == H.GROWL and not ab.on and ctx.kind == "solo" then
          text = "|cffff6060Growl autocast is off|r while you play alone: your pet will not hold threat. Right-click Growl on the pet bar."
        else
          text = ("%s autocast is %s; your %s setup has it %s. Right-click it on the pet bar."):format(ab.name, ab.on and "on" or "off",
            PLACE[ctx.kind], want and "on" or "off")
        end
        out[#out + 1] = { key = "auto:" .. key, text = text, row = key }
      end
    end
  end
  if ctx.kind == "group" then
    if H.db and H.db.aspect then
      local a, aid = H.DazeAspect()
      if a then
        local who = aid == H.CHEETAH and "you are dazed when hit" or "everyone near you in the group is dazed when hit"
        out[#out + 1] = { key = "aspect:" .. a, row = "aspect", value = a,
          text = ("|cffff6060%s|r is on: %s. Switch to Hawk before the pull."):format(a, who) }
      end
    end
    if strong and H.db and H.db.pet and pet and knowsCallPet() and not call(IsMounted) and not call(UnitOnTaxi, "player")
       and not call(UnitIsDeadOrGhost, "player") then
      if not pet.out then
        out[#out + 1] = { key = "nopet", row = "pet", text = "No pet out. Call Pet before the pull." }
      elseif pet.dead then
        out[#out + 1] = { key = "deadpet", row = "pet", text = "Your pet is |cffff6060dead|r: Revive Pet before the pull." }
      end
    end
  end
  return out
end

-- Rows for the checklist window: { label, value, ok }.
function H.Rows(ctx, pet, issues)
  local bad = {}
  for _, it in ipairs(issues or {}) do bad[it.row] = it end
  local rows = {}
  local where
  if ctx.kind == "solo" then where = "Solo"
  elseif ctx.kind == "group" then
    where = (ctx.instance == "raid" and "Raid" or (ctx.instance and "Dungeon" or "Group")) .. (ctx.tank and ", tank in group" or ", no other tank")
  else where = "Group in the world (not checked)" end
  rows[#rows + 1] = { label = "Where", value = where, ok = true }
  if ctx.kind == "none" then return rows end
  if not pet then rows[#rows + 1] = { label = "Pet", value = "hidden right now", ok = true }; return rows end
  rows[#rows + 1] = { label = "Pet", value = not pet.out and "none out" or (pet.dead and "dead" or "out"), ok = not bad.pet }
  if pet.out and pet.read then
    rows[#rows + 1] = { label = "Stance", value = pet.stance and H.STANCE_NAME[pet.stance] or "?", ok = not bad.stance }
    local p = H.Profile(ctx.kind)
    local keys = {}
    for key in pairs(p.auto or {}) do if pet.abilities[key] then keys[#keys + 1] = key end end
    table.sort(keys)
    for _, key in ipairs(keys) do
      local ab = pet.abilities[key]
      local note = (ctx.kind == "group" and key == H.GROWL and not ctx.tank) and " (no tank: either way)" or ""
      rows[#rows + 1] = { label = ab.name, value = "autocast " .. (ab.on and "on" or "off") .. note, ok = not bad[key] }
    end
  end
  if ctx.kind == "group" and H.db and H.db.aspect then
    rows[#rows + 1] = { label = "Aspect", value = bad.aspect and bad.aspect.value or "no Pack or Cheetah", ok = not bad.aspect }
  end
  return rows
end

-- ---------------------------------------------------------------- checks
local STRONG = { ready = true, enter = true, manual = true }

-- reason: login, enter, context, ready, pet, bar, regen, manual. Returns how many lines were new.
function H.Update(reason, strongOverride)
  if not H.db or not H.isHunter then return 0 end
  local ctx = H.Context()
  local changed = ctx.key ~= lastKey
  if changed then warned = {}; lastKey = ctx.key end
  if H.IsPaused() then if H.RefreshUI then H.RefreshUI() end; return 0 end
  local strong = strongOverride or STRONG[reason] or (reason == "context" and changed) or false
  local pet = H.ReadPet()
  local issues = H.Evaluate(ctx, pet, strong)
  H.last = { ctx = ctx, pet = pet, issues = issues }
  local now = {}
  for _, it in ipairs(issues) do now[it.key] = true end
  for k in pairs(warned) do if not now[k] then warned[k] = nil end end
  if reason == "login" or GetTime() < quietUntil then
    for k in pairs(now) do warned[k] = true end
    if H.RefreshUI then H.RefreshUI() end
    return 0
  end
  if call(InCombatLockdown) then
    if #issues > 0 or reason == "ready" then
      pending = pending or {}
      pending.strong = pending.strong or strong
      pending.force = pending.force or reason == "ready"
    end
    return 0
  end
  local force = reason == "ready" or reason == "manual"
  local fresh = {}
  for _, it in ipairs(issues) do
    if force or not warned[it.key] then fresh[#fresh + 1] = it end
    warned[it.key] = true
  end
  if H.RefreshUI then H.RefreshUI() end
  if reason == "manual" then return #fresh end
  if #fresh == 0 then return 0 end
  if H.db.warn then for _, it in ipairs(fresh) do say(it.text) end end
  if H.db.sound and PlaySound then pcall(PlaySound, (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959, "Master") end
  if H.db.auto and closedKey ~= ctx.key and H.ShowUI then H.ShowUI(true) end
  return #fresh
end

function H.Flush()
  if not pending or call(InCombatLockdown) then return 0 end
  local p = pending
  pending = nil
  return H.Update(p.force and "ready" or "regen", p.strong)
end

-- The window was closed by hand: not again by itself in this place.
function H.ClosedByHand() closedKey = lastKey end
function H.Pending() return pending end

-- Used after /reload and in tests: the next loading screen counts as a new place.
function H.ResetState() warned, lastKey, closedKey, pending = {}, nil, nil, nil end

function H.SetPaused(p)
  HeelwiseCharDB.paused = p and true or nil
  pending = nil
  warned = {}
  if p then
    if H.HideUI then H.HideUI() end
    say("paused on this character; /heel on to resume.")
  else
    say("on: pet checks are back.")
    quietUntil = 0
    -- what is wrong right now is remembered, not repeated: /heel check lists it
    local ctx = H.Context()
    lastKey = ctx.key
    for _, it in ipairs(H.Evaluate(ctx, H.ReadPet(), false)) do warned[it.key] = true end
  end
  if H.RefreshUI then H.RefreshUI() end
end

-- ---------------------------------------------------------------- slash
local function help()
  say("/heel  the checklist window  ·  /heel check  what is wrong here, in chat  ·  /heel save [solo|group]  the pet's setup now becomes that place's setup")
  say("/heel setups  show both  ·  /heel reset [solo|group]  back to the default  ·  /heel groups instance|everywhere  where group rules apply")
  say("/heel warn|auto|sound|aspect|pet on|off  chat lines, window opening by itself, a sound, the daze-aspect check, the no-pet check")
  say("/heel off|on  pause or resume on this character  ·  /heel help")
end

local TOGGLES = {
  warn = { "warn", "Chat lines" }, auto = { "auto", "Opening the window by itself" }, sound = { "sound", "Sound" },
  aspect = { "aspect", "Aspect of the Pack / Cheetah check" }, pet = { "pet", "No-pet / dead-pet check at the ready check" },
}

function H.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "help" then help(); return end
  if not H.isHunter then say("watches hunter pets; this character is not a hunter."); return end
  if cmd == "off" or cmd == "pause" then H.SetPaused(true)
  elseif cmd == "on" or cmd == "resume" then H.SetPaused(false)
  elseif cmd == "" and H.IsPaused() then say("paused \226\128\147 /heel on to resume")
  elseif cmd == "" then if H.ToggleUI then H.ToggleUI() end
  elseif cmd == "check" then
    local ctx = H.Context()
    if ctx.kind == "none" then say("You are grouped out in the world: nothing is checked here (/heel groups everywhere changes that)."); return end
    H.Update("manual")
    local issues = H.last and H.last.issues or {}
    if #issues == 0 then
      local pet = H.last and H.last.pet
      if pet and pet.out and not pet.read then say("The client does not show your pet bar right now; try again in a moment.")
      else say(("All good for %s play."):format(ctx.kind)) end
    else for _, it in ipairs(issues) do say(it.text) end end
  elseif cmd == "save" then
    local kind = (arg == "solo" or arg == "group") and arg or nil
    if not kind then
      local ctx = H.Context()
      kind = ctx.kind ~= "none" and ctx.kind or nil
    end
    if not kind then say("Say which one: /heel save solo or /heel save group."); return end
    if call(InCombatLockdown) then say("Out of combat, please."); return end
    local okk = H.SaveProfile(kind)
    if okk then
      say(("Saved as your %s setup \226\128\148 %s"):format(kind, H.DescribeProfile(kind)))
      warned = {}
      H.Update("context")
    else say("Call your pet first: the setup is read from its pet bar.") end
  elseif cmd == "setups" or cmd == "setup" or cmd == "profiles" or cmd == "profile" then
    say("Solo " .. H.DescribeProfile("solo"))
    say("Group " .. H.DescribeProfile("group"))
  elseif cmd == "reset" then
    HeelwiseCharDB.profiles = HeelwiseCharDB.profiles or {}
    if arg == "solo" or arg == "group" then HeelwiseCharDB.profiles[arg] = nil; say(("The %s setup is back to the default."):format(arg))
    else HeelwiseCharDB.profiles = {}; say("Both setups are back to the default.") end
    warned = {}
    if H.RefreshUI then H.RefreshUI() end
  elseif cmd == "groups" then
    if arg == "instance" or arg == "everywhere" then H.db.where = arg end
    say(H.db.where == "everywhere" and "Group rules apply in every group." or "Group rules apply in dungeons and raids (/heel groups everywhere for every group).")
    warned = {}
    if H.RefreshUI then H.RefreshUI() end
  elseif TOGGLES[cmd] then
    local t = TOGGLES[cmd]
    if arg == "on" then H.db[t[1]] = true elseif arg == "off" then H.db[t[1]] = false else H.db[t[1]] = not H.db[t[1]] end
    say(t[2] .. ": " .. onOff(H.db[t[1]]) .. ".")
    if H.RefreshUI then H.RefreshUI() end
  else help() end
end

-- ---------------------------------------------------------------- events
local function after(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end
end

function H.OnEvent(_, e, a1, a2)
  if e == "PLAYER_LOGIN" then H.Init(); return end
  if not H.db or not H.isHunter then return end
  if e == "PLAYER_ENTERING_WORLD" then
    if secret(a1, a2) or a1 == true or a2 == true then
      quietUntil = GetTime() + H.QUIET
      H.Update("login")
    else
      after(H.ENTER_DELAY, function() H.Update("enter") end)
    end
  elseif e == "GROUP_ROSTER_UPDATE" then H.Update("context")
  elseif e == "READY_CHECK" then H.Update("ready")
  elseif e == "UNIT_PET" then if not secret(a1) and a1 == "player" then H.Update("pet") end
  elseif e == "PET_BAR_UPDATE" then H.Update("bar")
  elseif e == "PLAYER_REGEN_DISABLED" then if H.HideAuto then H.HideAuto() end
  elseif e == "PLAYER_REGEN_ENABLED" then H.Flush()
  end
end

-- A saved setup from disk: only known stances and plain ability keys survive (fresh table).
function H.SanitizeProfile(p)
  if type(p) ~= "table" then return nil end
  local out = { auto = {}, names = {} }
  if type(p.stance) == "string" and H.STANCE_NAME[p.stance] then out.stance = p.stance end
  if type(p.avoid) == "table" then
    for st, v in pairs(p.avoid) do
      if H.STANCE_NAME[st] and v == true then out.avoid = out.avoid or {}; out.avoid[st] = true end
    end
  end
  local n = 0
  if type(p.auto) == "table" then
    for k, v in pairs(p.auto) do
      if type(k) == "string" and #k <= 64 and type(v) == "boolean" and n < 20 then
        out.auto[k] = v; n = n + 1
        local nm = type(p.names) == "table" and p.names[k]
        if type(nm) == "string" and #nm <= 64 then out.names[k] = nm end
      end
    end
  end
  return out
end

function H.Sanitize()
  HeelwiseDB = type(HeelwiseDB) == "table" and HeelwiseDB or {}
  for k, v in pairs(defaults) do if type(HeelwiseDB[k]) ~= type(v) then HeelwiseDB[k] = v end end
  if HeelwiseDB.where ~= "instance" and HeelwiseDB.where ~= "everywhere" then HeelwiseDB.where = "instance" end
  local pos = HeelwiseDB.pos
  if pos ~= nil and not (type(pos) == "table" and type(pos[1]) == "string" and type(pos[2]) == "string"
      and type(pos[3]) == "number" and type(pos[4]) == "number" and math.abs(pos[3]) < 5000 and math.abs(pos[4]) < 5000) then
    HeelwiseDB.pos = nil
  end
  HeelwiseCharDB = type(HeelwiseCharDB) == "table" and HeelwiseCharDB or {}
  if HeelwiseCharDB.paused ~= true then HeelwiseCharDB.paused = nil end
  local old = type(HeelwiseCharDB.profiles) == "table" and HeelwiseCharDB.profiles or {}
  HeelwiseCharDB.profiles = { solo = H.SanitizeProfile(old.solo), group = H.SanitizeProfile(old.group) }
end

-- Is a slash command free (not used by the game or another addon)?
function H.SlashFree(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil and hash[cmd:upper()] ~= H.Slash then return false end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "HEELWISE" and type(k) == "string" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" or secret(v) then break end
        if v:lower() == cmd then return false end
      end
    end
  end
  return true
end

function H.Init()
  H.Sanitize()
  H.db = HeelwiseDB
  local _, class = call(UnitClass, "player")
  H.isHunter = class == "HUNTER"
  -- /heelwise always; the short /heel only when nothing else uses it.
  SLASH_HEELWISE1 = "/heelwise"
  if H.SlashFree("/heel") then SLASH_HEELWISE2 = "/heel" else SLASH_HEELWISE2 = nil end
  SlashCmdList.HEELWISE = H.Slash
  if not H.isHunter then return end
  for _, ev in ipairs({ "PLAYER_ENTERING_WORLD", "GROUP_ROSTER_UPDATE", "READY_CHECK", "UNIT_PET", "PET_BAR_UPDATE",
    "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do H.frame:RegisterEvent(ev) end
  if H.CreateUI then H.CreateUI() end
  quietUntil = GetTime() + H.QUIET
  H.Update("login")
end

H.frame = CreateFrame("Frame")
H.frame:RegisterEvent("PLAYER_LOGIN")
H.frame:SetScript("OnEvent", H.OnEvent)
