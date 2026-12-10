-- Stashbook: which of my characters has this item, in bags or bank?
-- Your bags are counted whenever they change, your bank each time you open it. Item tooltips then show how many each
-- character on this realm holds ("Me 12 (bank 10), Alt 5"), and /stash <name> searches all of them. Account-wide,
-- nothing is sent.
Stashbook = {}
local S = Stashbook
S.VERSION = "0.1.4"
-- Bag numbers. The 12.x client names them in Enum.BagIndex (and has a reagent bag and bank tabs); older clients
-- use 0-4 for bags and -1 plus 5-10 for the bank.
function S.BagLists()
  local B = Enum and Enum.BagIndex
  if type(B) == "table" and B.Backpack then
    -- one number can have two names (the retail reagent bag 5 next to the classic first bank bag 5): each number is
    -- counted once; carried bags and the keyring first, then the bank, then the reagent bag if its number is free
    local where = {}
    for name, v in pairs(B) do
      if type(v) == "number" and type(name) == "string" then
        if name == "Backpack" or name:match("^Bag_%d+$") or name == "Keyring" then where[v] = "bags"
        elseif (name == "Bank" or name == "Reagentbank" or name:match("^BankBag_%d+$") or name:match("^CharacterBankTab_%d+$"))
          and where[v] ~= "bags" then where[v] = "bank" end
      end
    end
    if B.ReagentBag and not where[B.ReagentBag] then where[B.ReagentBag] = "bags" end
    local bags, bank = {}, {}
    for v, w in pairs(where) do if w == "bags" then bags[#bags + 1] = v else bank[#bank + 1] = v end end
    table.sort(bags); table.sort(bank)
    return bags, bank
  end
  local bank = { -1 }
  for i = 1, (NUM_BANKBAGSLOTS or 6) do bank[#bank + 1] = 4 + i end
  local bags = { 0, 1, 2, 3, 4 }
  if KEYRING_CONTAINER then table.insert(bags, 1, KEYRING_CONTAINER) end
  return bags, bank
end

local key, realm
local bankOpen = false

S.cmd = "/stashbook"   -- the short /stash only when nothing else uses it
local function print_(msg)
  if S.cmd ~= "/stash" then msg = msg:gsub("/stash%f[%W]", S.cmd) end
  DEFAULT_CHAT_FRAME:AddMessage("|cffe0b060Stashbook|r " .. msg)
end
S.print = print_

local function numSlots(bag)
  if C_Container and C_Container.GetContainerNumSlots then return C_Container.GetContainerNumSlots(bag) end
  return GetContainerNumSlots and GetContainerNumSlots(bag) or 0
end
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) end
-- id, count, link of a slot; nil for an empty slot; false when the slot cannot be read (hidden or broken values)
local function slotItem(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if not ok then return false end
    if info == nil then return nil end
    if type(info) ~= "table" then return false end
    local id, count, link = info.itemID, info.stackCount, info.hyperlink
    if secret(id) or secret(count) or type(id) ~= "number" then return false end
    if secret(link) or type(link) ~= "string" then link = nil end
    return id, (type(count) == "number" and count > 0) and count or 1, link
  end
  if not GetContainerItemInfo then return nil end
  local ok, _, count, _, _, _, _, link, _, _, id = pcall(GetContainerItemInfo, bag, slot)
  if not ok or secret(id) or secret(count) then return false end
  if id == nil then return nil end
  if secret(link) or type(link) ~= "string" then link = nil end
  return id, (type(count) == "number" and count > 0) and count or 1, link
end

-- item counts and the number of slots seen (0: the bags could not be read yet), or nil when any bag or slot
-- could not be read: a partial count must not replace a full one
local function scan(bags)
  local out, slots = {}, 0
  for _, bag in ipairs(bags) do
    local okn, n = pcall(numSlots, bag)
    if not okn or secret(n) then return nil, 0 end
    n = (type(n) == "number") and n or 0
    slots = slots + n
    for slot = 1, n do
      local id, count, link = slotItem(bag, slot)
      if id == false then return nil, 0 end
      if id then
        out[id] = (out[id] or 0) + (count or 1)
        local name = link and link:match("%[(.-)%]")
        if name then S.db.names[id] = name end
      end
    end
  end
  return out, slots
end

-- An empty read (right after login, or a bank that is not really open) must not wipe what was counted before.
function S.ScanBags()
  if not S.char then return nil end
  local bags = S.BagLists()
  local out, slots = scan(bags)
  if out and slots > 0 then S.char.bags = out end
  return S.char.bags
end
function S.ScanBank()
  if not S.char then return nil end
  if bankOpen then
    local _, bank = S.BagLists()
    local out, slots = scan(bank)
    if out and slots > 0 then S.char.bank = out; S.char.bankSeen = time() end
  end
  return S.char.bank
end

-- Holders of an item on this realm: { name, bags, bank, here }, current character first, then most first.
function S.Holders(id)
  local out = {}
  for k, c in pairs(S.db.chars) do
    if c.realm == realm then
      local b, k2 = (c.bags and c.bags[id]) or 0, (c.bank and c.bank[id]) or 0
      if b + k2 > 0 then out[#out + 1] = { name = c.name, bags = b, bank = k2, here = k == key, class = c.class } end
    end
  end
  table.sort(out, function(a, b)
    if a.here ~= b.here then return a.here end
    if a.bags + a.bank ~= b.bags + b.bank then return a.bags + a.bank > b.bags + b.bank end
    return a.name < b.name
  end)
  return out
end

local function colored(h)
  local c = RAID_CLASS_COLORS and h.class and RAID_CLASS_COLORS[h.class]
  if not c then return h.name end
  return string.format("|cff%02x%02x%02x%s|r", math.floor(c.r * 255), math.floor(c.g * 255), math.floor(c.b * 255), h.name)
end

function S.Describe(h)
  local n = h.bags + h.bank
  if h.bank > 0 and h.bags > 0 then return string.format("%s %d (bank %d)", colored(h), n, h.bank) end
  if h.bank > 0 then return string.format("%s %d (bank)", colored(h), n) end
  return string.format("%s %d", colored(h), n)
end

-- Tooltip lines for an item: nil when only the current character holds it in its bags (nothing new to tell).
function S.TooltipText(id)
  local list = S.Holders(id)
  if #list == 0 then return nil end
  if #list == 1 and list[1].here and list[1].bank == 0 then return nil end
  local parts, total = {}, 0
  for _, h in ipairs(list) do parts[#parts + 1] = S.Describe(h); total = total + h.bags + h.bank end
  return (#list > 1 and string.format("Total %d: ", total) or "") .. table.concat(parts, ", ")
end

-- Paused on this character (/stash off): bags are still counted quietly, but no tooltip lines.
function S.Paused() return S.charDB ~= nil and S.charDB.paused == true end

local function onTooltip(tip, data)
  if not S.db or not S.db.tooltip or S.Paused() then return end
  local id = data and data.id
  if not id and tip.GetItem then
    local _, link = tip:GetItem()
    id = link and tonumber(link:match("item:(%d+)"))
  end
  local text = id and S.TooltipText(id)
  if text then tip:AddLine(text, 0.88, 0.69, 0.38, true) end
end
S.OnTooltip = onTooltip

local function help()
  print_("/stash <item name>  who holds it  ·  /stash tooltip on|off  ·  /stash forget <Name>")
  print_("/stash off  pause on this character (bags are still counted, no tooltip lines)  ·  /stash on  resume")
end

function S.Slash(msg)
  local text = (msg or ""):match("^%s*(.-)%s*$")
  local cmd, rest = text:match("^(%S*)%s*(.-)$")
  local lc = cmd:lower()
  if lc == "off" or lc == "pause" then S.charDB.paused = true; print_("Paused on this character. /stash on to resume.")
  elseif lc == "on" or lc == "resume" then S.charDB.paused = nil; print_("On again: item tooltips show who holds the item.")
  elseif lc == "" and S.Paused() then print_("Paused – /stash on to resume.")
  elseif lc == "" or lc == "help" then help()
  elseif lc == "tooltip" then S.db.tooltip = rest:lower() ~= "off"; print_("Tooltip " .. (S.db.tooltip and "on" or "off"))
  elseif lc == "forget" then
    local k = rest .. "-" .. realm
    for ck in pairs(S.db.chars) do if ck:lower() == k:lower() then k = ck end end
    if not S.db.chars[k] or k == key then print_("No other character called " .. rest .. " on this realm."); return end
    S.db.chars[k] = nil; print_("Forgot " .. rest .. ".")
  else
    local id = tonumber(text:match("item:(%d+)"))
    local q = (text:match("%[(.-)%]") or text):lower()
    local found = {}
    for iid, name in pairs(S.db.names) do
      if (id and iid == id) or (not id and name:lower():find(q, 1, true)) then
        if #S.Holders(iid) > 0 then found[#found + 1] = iid end
      end
    end
    if #found == 0 then print_("\"" .. q .. "\" is not in any bags or bank Stashbook has seen (a bank counts once you open it on that character)."); return end
    table.sort(found, function(a, b) return S.db.names[a] < S.db.names[b] end)
    for i, iid in ipairs(found) do
      if i > 8 then print_(string.format("   ...and %d more; type more of the name.", #found - 8)); break end
      local parts = {}
      for _, h in ipairs(S.Holders(iid)) do parts[#parts + 1] = S.Describe(h) end
      print_(string.format("%s: %s", S.db.names[iid], table.concat(parts, ", ")))
    end
  end
end

function S.OnEvent(_, e)
  if e == "PLAYER_LOGIN" then S.Init()
  elseif not S.char then return
  elseif e == "BAG_UPDATE_DELAYED" then S.ScanBags(); S.ScanBank()
  elseif e == "BANKFRAME_OPENED" then bankOpen = true; S.ScanBank()
  elseif e == "PLAYERBANKSLOTS_CHANGED" or e == "PLAYERREAGENTBANKSLOTS_CHANGED" then S.ScanBank()
  elseif e == "BANKFRAME_CLOSED" then bankOpen = false
  end
end

local function counts(t)
  local out = {}
  if type(t) ~= "table" then return out end
  for id, n in pairs(t) do
    if type(id) == "number" and id > 0 and type(n) == "number" and n == n and n > 0 and n < 1e9 then out[id] = math.floor(n) end
  end
  return out
end

-- A fresh, checked copy of the saved data: anything damaged or of the wrong type is dropped, not trusted.
function S.Sanitize(src)
  local out = { chars = {}, names = {}, tooltip = true }
  if type(src) ~= "table" then return out end
  if src.tooltip == false then out.tooltip = false end
  if type(src.names) == "table" then
    for id, name in pairs(src.names) do
      if type(id) == "number" and type(name) == "string" and name ~= "" then out.names[id] = name:sub(1, 120) end
    end
  end
  if type(src.chars) == "table" then
    for k, c in pairs(src.chars) do
      if type(k) == "string" and type(c) == "table" and type(c.name) == "string" and type(c.realm) == "string" then
        out.chars[k] = { name = c.name, realm = c.realm, class = type(c.class) == "string" and c.class or nil,
          bags = counts(c.bags), bank = counts(c.bank), bankSeen = type(c.bankSeen) == "number" and c.bankSeen or nil }
      end
    end
  end
  return out
end

-- Is a slash command already used by the game or another addon?
function S.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for k in pairs(SlashCmdList or {}) do
    if k ~= "STASHBOOK" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. k .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end

function S.Init()
  StashbookDB = S.Sanitize(StashbookDB)
  S.db = StashbookDB
  if type(StashbookCharDB) ~= "table" then StashbookCharDB = {} end
  StashbookCharDB = { paused = StashbookCharDB.paused == true or nil }
  S.charDB = StashbookCharDB   -- S.char is this character's bag counts in StashbookDB
  realm = GetRealmName and GetRealmName() or "?"
  key = (UnitName("player") or "?") .. "-" .. realm
  S.db.chars[key] = S.db.chars[key] or { bags = {}, bank = {} }
  S.char = S.db.chars[key]
  S.char.name, S.char.realm = UnitName("player"), realm
  S.char.class = select(2, UnitClass("player"))
  S.ScanBags()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, onTooltip)
  else
    for _, tip in ipairs({ GameTooltip, ItemRefTooltip }) do
      if tip and tip.HookScript then pcall(tip.HookScript, tip, "OnTooltipSetItem", onTooltip) end
    end
  end
  -- "/stashbook" always; the short "/stash" only if no other addon (or the game) already uses it
  SLASH_STASHBOOK1 = "/stashbook"
  if SLASH_STASHBOOK2 == nil and not S.SlashTaken("/stash") then SLASH_STASHBOOK2 = "/stash" end
  S.cmd = (SLASH_STASHBOOK2 == "/stash") and "/stash" or "/stashbook"
  SlashCmdList.STASHBOOK = S.Slash
end

S.frame = CreateFrame("Frame")
for _, e in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "BANKFRAME_OPENED", "BANKFRAME_CLOSED", "PLAYERBANKSLOTS_CHANGED" }) do S.frame:RegisterEvent(e) end
pcall(S.frame.RegisterEvent, S.frame, "PLAYERREAGENTBANKSLOTS_CHANGED")
S.frame:SetScript("OnEvent", S.OnEvent)
