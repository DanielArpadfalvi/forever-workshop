-- Petwise: is my pet happy, and what does it eat?
-- For hunters. When your pet's happiness drops (content, then unhappy), one line tells you, out of combat. Every time
-- you feed your pet and its happiness goes up, the food you used is remembered for that pet, so /petwise can list the
-- foods in your bags it accepts. Nothing is cast or fed for you.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetPetHappiness = GetPetHappiness or (C_PetInfo and C_PetInfo.GetPetHappiness)
Petwise = {}
local P = Petwise
P.VERSION = "0.1.6"
P.WINDOW = 30            -- seconds between using a food and the happiness rise
P.FEED_SPELL = 6991      -- Feed Pet
P.FEED_LOCK = 25         -- happiness keeps rising for the whole feeding effect: one food per feeding
P.STATE = { "unhappy", "content", "happy" }
P.MAX_PETS = 200        -- remembered pets (hunters tame many to learn abilities)
P.MAX_FOODS = 100       -- foods per pet

local defaults = { warn = true, pets = {} }
local last = {}          -- id -> bag count
local used = {}          -- id -> { t, name }
local lastHappy
local lastRaw            -- raw happiness points (0 - 1050000): they rise while the pet eats, long before the face changes
local pending

local function print_(msg) DEFAULT_CHAT_FRAME:AddMessage("|cffc0a070Petwise|r " .. msg) end
P.print = print_

-- Paused on this character (/petwise off): no warnings; foods are still learned silently.
function P.Paused() return PetwiseCharDB and PetwiseCharDB.paused and true or false end

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end
local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if info then return info.itemID, info.stackCount, info.hyperlink end
    return nil
  end
  if not GetContainerItemInfo then return nil end
  local _, count, _, _, _, _, link, _, _, id = GetContainerItemInfo(bag, slot)
  return id, count, link
end

function P.Counts()
  local out, names = {}, {}
  for bag = 0, 4 do
    for slot = 1, numSlots(bag) or 0 do
      local id, count, link = slotItem(bag, slot)
      if id then out[id] = (out[id] or 0) + (count or 1); names[id] = names[id] or (link and link:match("%[(.-)%]")) end
    end
  end
  return out, names
end

-- Note consumables that went down: they may have been fed to the pet.
function P.Bags(now)
  now = now or GetTime()
  local counts, names = P.Counts()
  for id, before in pairs(last) do
    if (counts[id] or 0) < before then
      local classID = GetItemInfo and select(12, GetItemInfo(id))
      -- consumables, and trade goods: most raw meats hunters feed (Stringy Wolf Meat, Chunk of Boar Meat) are trade goods
      if classID == nil or classID == 0 or classID == 7 then used[id] = { t = now, name = names[id] or (P.names and P.names[id]) } end
    end
  end
  last = counts
  P.names = P.names or {}
  for id, n in pairs(names) do P.names[id] = n end
end

local function secret(v) return issecretvalue and issecretvalue(v) end

-- Foods are kept per hunter and pet ("Me-Realm|Wolf"): two hunters with pets of the same name no longer share a list.
function P.Key(name)
  return (UnitName("player") or "?") .. "-" .. (GetRealmName and GetRealmName() or "?") .. "|" .. name
end

function P.Pet()
  if not P.db or not (UnitExists and UnitExists("pet")) then return nil end
  local name = UnitName("pet")
  if type(name) ~= "string" or secret(name) then return nil end
  local key = P.Key(name)
  if not P.db.pets[key] then
    local old = P.db.pets[name]   -- 0.1.2 and older: by pet name only
    if type(old) == "table" and old.foods then P.db.pets[key] = { foods = old.foods }; P.db.pets[name] = nil
    else P.db.pets[key] = { foods = {} } end
  end
  return name, P.db.pets[key]
end

function P.Raw()
  if not UnitPower then return nil end
  local kind = (Enum and Enum.PowerType and Enum.PowerType.Happiness) or 4
  local ok, v = pcall(UnitPower, "pet", kind)
  if ok and type(v) == "number" and not secret(v) and v > 0 then return v end
  return nil
end

function P.Happiness()
  if not GetPetHappiness then return nil end
  local ok, h = pcall(GetPetHappiness)
  if ok and type(h) == "number" and not secret(h) and h >= 1 and h <= 3 then return h end
  return nil
end

-- Forever client: C_PetInfo.CanPetEatItem answers for any item, so bag foods are known without feeding first.
-- Returns true/false, or nil when the client cannot tell.
function P.CanEat(id)
  local f = C_PetInfo and C_PetInfo.CanPetEatItem
  if not f then return nil end
  local ok, r = pcall(f, id)
  if ok and type(r) == "boolean" then return r end
  return nil
end

function P.OnHappiness(now)
  if not P.db then return end
  now = now or GetTime()
  local h = P.Happiness()
  if not h then lastHappy, lastRaw = nil, nil; return end
  local raw = P.Raw()
  local rose = (lastHappy and h > lastHappy) or (raw and lastRaw and raw > lastRaw)
  lastRaw = raw
  local name, pet = P.Pet()
  if rose and pet and now >= (P.lockUntil or 0) then
    -- with the Feed Pet cast seen, the food is what left the bags at that moment (not water drunk afterwards)
    local fed = P.fedAt and now - P.fedAt <= P.WINDOW and P.fedAt or nil
    local best, bt
    for id, u in pairs(used) do
      local fits = now - u.t <= P.WINDOW and (not fed or math.abs(u.t - fed) <= 3)
      if fits and (not bt or u.t > bt) then best, bt = id, u.t end
    end
    if best then
      pet.foods[best] = used[best].name or (P.names and P.names[best]) or ("Item " .. best); used[best] = nil
      P.lockUntil, P.fedAt = now + P.FEED_LOCK, nil
    end
  end
  if lastHappy and h < lastHappy then pending = h end
  lastHappy = h
  P.Warn()
end

function P.Warn()
  if not P.db then return false end
  if not pending or not P.db.warn or P.Paused() then pending = nil; return false end
  if InCombatLockdown and InCombatLockdown() then return false end
  local h = pending
  pending = nil
  -- the drop may no longer hold after the fight: the pet died, was dismissed or was fed
  local cur = P.Happiness()
  if not cur or cur > h then return false end
  local name = UnitName("pet")
  if type(name) ~= "string" or secret(name) then name = "Your pet" end
  if h == 1 then print_(string.format("|cffff6040%s is unhappy|r: it deals less damage and may run away. Feed it.", name))
  else print_(string.format("|cffffd060%s is only content|r: feed it soon.", name)) end
  return true
end

local function help()
  print_("/petwise  pet status and foods it accepts  ·  /petwise warn on|off  ·  /petwise forget [all]")
  print_("/petwise off  pause on this character (no warnings; foods still learned quietly)  ·  /petwise on  resume")
end

function P.Slash(msg)
  local cmd, arg = ((msg or ""):match("^%s*(.-)%s*$")):lower():match("^(%S*)%s*(.-)$")
  if cmd == "off" or cmd == "pause" then
    PetwiseCharDB.paused = true; pending = nil
    print_("Paused on this character. /petwise on to resume.")
  elseif cmd == "on" or cmd == "resume" then
    PetwiseCharDB.paused = false
    print_("Resumed.")
  elseif cmd == "" and P.Paused() then print_("paused – /petwise on to resume")
  elseif cmd == "help" then help()
  elseif cmd == "warn" then P.db.warn = arg ~= "off"; print_("Warnings " .. (P.db.warn and "on" or "off"))
  elseif cmd == "forget" and arg == "all" then P.db.pets = {}; print_("Forgot all pets' foods.")
  elseif cmd == "forget" then
    local name = P.Pet()
    if not name then print_("Call the pet whose foods to forget, or /petwise forget all."); return end
    P.db.pets[P.Key(name)] = nil
    print_("Forgot " .. name .. "'s foods.")
  elseif cmd == "" then
    local name, pet = P.Pet()
    if not name then print_("No pet out."); return end
    local h = P.Happiness()
    print_(string.format("%s: %s.", name, h and P.STATE[h] or "?"))
    local counts, names = P.Counts()
    local have, known, listed = {}, 0, {}
    for id, fname in pairs(pet.foods) do
      known = known + 1
      if counts[id] and P.CanEat(id) ~= false then have[#have + 1] = string.format("%s x%d", fname, counts[id]); listed[id] = true end
    end
    local asked = false     -- the client answered "eats it or not" for at least one bag item
    for id, n in pairs(counts) do
      local can = not listed[id] and P.CanEat(id)
      if can ~= nil then asked = true end
      if can then
        known = known + 1
        have[#have + 1] = string.format("%s x%d", names[id] or pet.foods[id] or ("Item " .. id), n)
      end
    end
    table.sort(have)
    if known == 0 and asked then print_("   Nothing in your bags that it eats.")
    elseif known == 0 then print_("   No foods learned yet: feed it once and Petwise remembers what it ate.")
    elseif #have == 0 and known == 1 then print_("   The one food it accepts is not in your bags.")
    elseif #have == 0 then print_(string.format("   None of the %d foods it accepts are in your bags.", known))
    else print_("   In your bags, it eats: |cffffffff" .. table.concat(have, ", ") .. "|r") end
  else help() end
end

function P.OnEvent(_, e, unit, _, spellID)
  if e == "PLAYER_LOGIN" then P.Init()
  elseif not P.db then return
  elseif e == "BAG_UPDATE_DELAYED" then P.Bags()
  elseif e == "UNIT_HAPPINESS" or (e == "UNIT_POWER_UPDATE" and unit == "pet") then P.OnHappiness()
  elseif e == "UNIT_PET" and unit == "player" then lastHappy, lastRaw = P.Happiness(), P.Raw()
  elseif e == "PLAYER_REGEN_ENABLED" then P.Warn()
  elseif e == "UNIT_SPELLCAST_SUCCEEDED" then
    if unit == "player" and not secret(spellID) and spellID == P.FEED_SPELL then P.fedAt = GetTime(); P.lockUntil = nil end
  end
end

-- Saved pets from an older or damaged file: a fresh table with only pets that have learned foods,
-- food ids as positive whole numbers and names as short strings; capped.
function P.CleanPets(pets)
  local out, n = {}, 0
  if type(pets) ~= "table" then return out end
  local keys = {}
  for k, v in pairs(pets) do if type(k) == "string" and k ~= "" and type(v) == "table" and type(v.foods) == "table" then keys[#keys + 1] = k end end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local foods, m = {}, 0
    for id, name in pairs(pets[k].foods) do
      if m < P.MAX_FOODS and type(id) == "number" and id > 0 and id < 1e9 and id == math.floor(id) and type(name) == "string" then
        foods[id] = name:sub(1, 100); m = m + 1
      end
    end
    if m > 0 and n < P.MAX_PETS then out[k] = { foods = foods }; n = n + 1 end
  end
  return out
end

function P.Init()
  if type(PetwiseDB) ~= "table" then PetwiseDB = {} end
  for k, v in pairs(defaults) do if PetwiseDB[k] == nil then PetwiseDB[k] = (type(v) == "table") and {} or v end end
  PetwiseDB.warn = PetwiseDB.warn ~= false
  PetwiseDB.pets = P.CleanPets(PetwiseDB.pets)
  P.db = PetwiseDB
  if type(PetwiseCharDB) ~= "table" then PetwiseCharDB = {} end
  last = P.Counts()
  lastHappy, lastRaw = P.Happiness(), P.Raw()
  SLASH_PETWISE1 = "/petwise"
  SlashCmdList.PETWISE = P.Slash
end

P.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "UNIT_HAPPINESS", "UNIT_POWER_UPDATE", "UNIT_PET", "PLAYER_REGEN_ENABLED", "UNIT_SPELLCAST_SUCCEEDED" }) do pcall(P.frame.RegisterEvent, P.frame, e) end
P.frame:SetScript("OnEvent", P.OnEvent)
