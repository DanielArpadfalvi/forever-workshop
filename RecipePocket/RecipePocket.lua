-- Recipe Pocket: which of your characters knows, or can learn, a recipe.
-- Leaves the profession window alone. It remembers what each character knows when
-- you open their profession window, then adds one or two lines to item tooltips.
-- Forever client (12.x engine): these functions moved into C_ namespaces; the old globals are used where they still exist.
local GetNumSkillLines = GetNumSkillLines or (C_SkillInfo and C_SkillInfo.GetNumSkillLines)
local GetSkillLineInfo = GetSkillLineInfo or (C_SkillInfo and C_SkillInfo.GetSkillLineInfo and function(i)
  local d = C_SkillInfo.GetSkillLineInfo(i)
  if not d then return nil end
  return d.name, d.isHeader, not d.isCollapsed, d.rank, d.tempPoints, d.modifier, d.maxRank, d.isAbandonable,
    d.stepCost, d.rankCost, d.minLevel, d.costType, d.description
end)

local RP = {}
_G.RecipePocket = RP
RP.VERSION = "0.1.6"
local db, me

local function say(msg)
  if SLASH_RECIPEPOCKET1 and SLASH_RECIPEPOCKET2 ~= "/rp" then msg = msg:gsub("/rp%f[%W]", "/recipepocket") end
  DEFAULT_CHAT_FRAME:AddMessage("|cff7ad1ffRecipe Pocket:|r " .. msg)
end
-- Text the 12.x client hides ("secret") is skipped.
local function text(v) if not (issecretvalue and issecretvalue(v)) and type(v) == "string" and v ~= "" then return v end end

local function charKey()
  local name, realm = UnitName("player")
  return name .. "-" .. (realm and realm ~= "" and realm or (GetRealmName and GetRealmName() or "?"))
end

local function char()
  local c = db.chars[me]
  if not c then
    local _, class = UnitClass("player")
    c = { class = class, profs = {}, recipes = {}, scanned = {} }
    db.chars[me] = c
  end
  return c
end

local function short(key) return (key:match("^([^%-]+)")) end
RP.Short = short

-- Profession skill levels ------------------------------------------------------------------
function RP.ScanSkills()
  local c = char()
  -- built fresh each time, so a profession you unlearned disappears
  local profs, found = {}, 0
  if GetProfessions and GetProfessionInfo then
    local list = { GetProfessions() }
    for i = 1, 6 do
      local idx = list[i]
      if idx then
        local name, _, rank, max = GetProfessionInfo(idx)
        name = text(name)
        if name then profs[name] = { rank = rank, max = max }; db.profNames[name] = true; found = found + 1 end
      end
    end
    if found > 0 then c.profs = profs end -- an empty read right after login is not "no professions"
  elseif GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, header, _, rank, _, _, max = GetSkillLineInfo(i)
      if name and not header and max and max > 1 and RP.IsProfession(name) then profs[name] = { rank = rank, max = max }; found = found + 1 end
    end
    -- a cold or collapsed skill list reads empty: keep what we had rather than wiping it
    if found > 0 then c.profs = profs end
  end
end

RP.PROFESSIONS = { "Alchemy", "Blacksmithing", "Enchanting", "Engineering", "Leatherworking", "Tailoring",
  "Cooking", "First Aid", "Fishing", "Jewelcrafting", "Mining", "Herbalism", "Skinning", "Poisons" }
-- English names, plus any profession name the game itself reported for one of your
-- characters (so a German or French client works too).
function RP.IsProfession(name)
  for _, p in ipairs(RP.PROFESSIONS) do if p == name then return true end end
  if db and db.profNames and db.profNames[name] then return true end
  return false
end

-- Known recipes, read when the profession window opens -------------------------------------
local function remember(profName, recipeName, itemID)
  recipeName, profName = text(recipeName), text(profName)
  if not recipeName then return end
  if profName then db.profNames[profName] = true end
  local c = char()
  c.recipes[recipeName:lower()] = profName or "?"
  if profName then c.scanned[profName] = true end
  if itemID then
    db.crafts[itemID] = db.crafts[itemID] or {}
    db.crafts[itemID][me] = profName or "?"
  end
end

local function itemIDFromLink(link)
  link = text(link)
  return link and tonumber(link:match("item:(%d+)")) or nil
end

-- A profession window that is not your own: another player's chat link, a guild crafter list or an NPC crafter.
-- Its recipes are theirs, never "known by" you.
local function viewingOthers()
  local U = type(C_TradeSkillUI) == "table" and C_TradeSkillUI or {}
  local checks = { U.IsTradeSkillLinked or false, U.IsTradeSkillGuild or false, U.IsTradeSkillGuildMember or false,
                   U.IsNPCCrafting or false, rawget(_G, "IsTradeSkillLinked") or false }
  for _, f in ipairs(checks) do
    if type(f) == "function" then
      local ok, v = pcall(f)
      if ok and ((issecretvalue and issecretvalue(v)) or v == true) then return true end -- unreadable: do not record
    end
  end
  return false
end
RP.ViewingOthers = viewingOthers

function RP.ScanRecipes()
  local count = 0
  if viewingOthers() then return 0 end
  if C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs then
    local profName
    if C_TradeSkillUI.GetBaseProfessionInfo then
      local info = C_TradeSkillUI.GetBaseProfessionInfo()
      profName = info and info.professionName
    end
    for _, id in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
      local info = C_TradeSkillUI.GetRecipeInfo(id)
      if info and info.learned then
        local itemID
        if C_TradeSkillUI.GetRecipeOutputItemData then
          local ok, out = pcall(C_TradeSkillUI.GetRecipeOutputItemData, id)
          itemID = ok and out and out.itemID or nil
        end
        if not itemID and C_TradeSkillUI.GetRecipeItemLink then
          itemID = itemIDFromLink(C_TradeSkillUI.GetRecipeItemLink(id))
        end
        remember(profName, info.name, itemID); count = count + 1
      end
    end
  elseif GetNumTradeSkills and GetTradeSkillInfo then
    local profName = GetTradeSkillLine and GetTradeSkillLine()
    for i = 1, GetNumTradeSkills() do
      local name, kind = GetTradeSkillInfo(i)
      if name and kind ~= "header" and kind ~= "subheader" then
        remember(profName, name, itemIDFromLink(GetTradeSkillItemLink and GetTradeSkillItemLink(i)))
        count = count + 1
      end
    end
  end
  if GetNumCrafts and GetCraftInfo and count == 0 then -- old-style Enchanting window
    local profName = GetCraftDisplaySkillLine and GetCraftDisplaySkillLine()
    for i = 1, GetNumCrafts() do
      local name, _, kind = GetCraftInfo(i)
      if name and kind ~= "header" then remember(profName, name); count = count + 1 end
    end
  end
  RP.ScanSkills()
  return count
end

-- Tooltip logic ------------------------------------------------------------------------------
-- "Plans: Iron Buckle" -> "iron buckle"
function RP.RecipeName(itemName)
  itemName = text(itemName)
  if not itemName then return nil end
  local rest = itemName:match("^[^:]+:%s*(.+)$")
  return (rest or itemName):lower()
end

-- Turn the client's "Requires %s (%d)" into a pattern.
function RP.RequirePattern()
  local fmt = ITEM_MIN_SKILL or "Requires %s (%d)"
  local p = fmt:gsub("([%(%)%.%-%+%[%]%^%$%*%?])", "%%%1"):gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
  return "^" .. p .. "$"
end

-- Has this character's window for this profession been read? (Older saves have no "scanned" list: a recipe
-- stored under the profession proves it was read.)
function RP.Checked(c, prof)
  if c.scanned and c.scanned[prof] then return true end
  for _, p in pairs(c.recipes) do if p == prof then return true end end
  return false
end

-- A fresh, clean saved table: characters without the expected fields are repaired, junk is dropped.
function RP.Sanitize(src)
  src = type(src) == "table" and src or {}
  local out = { chars = {}, crafts = {}, profNames = {} }
  if type(src.chars) == "table" then
    for k, c in pairs(src.chars) do
      if type(k) == "string" and type(c) == "table" then
        local n = { class = type(c.class) == "string" and c.class or nil, profs = {}, recipes = {}, scanned = {} }
        if type(c.profs) == "table" then
          for p, s in pairs(c.profs) do
            if type(p) == "string" and type(s) == "table" then
              n.profs[p] = { rank = type(s.rank) == "number" and s.rank or nil, max = type(s.max) == "number" and s.max or nil }
            end
          end
        end
        if type(c.recipes) == "table" then
          for r, p in pairs(c.recipes) do if type(r) == "string" and type(p) == "string" then n.recipes[r] = p end end
        end
        if type(c.scanned) == "table" then
          for p, v in pairs(c.scanned) do if type(p) == "string" and v == true then n.scanned[p] = true end end
        end
        out.chars[k] = n
      end
    end
  end
  if type(src.crafts) == "table" then
    for id, who in pairs(src.crafts) do
      if type(id) == "number" and type(who) == "table" then
        local w = {}
        for k, p in pairs(who) do if type(k) == "string" and type(p) == "string" and out.chars[k] then w[k] = p end end
        if next(w) then out.crafts[id] = w end
      end
    end
  end
  if type(src.profNames) == "table" then
    for p, v in pairs(src.profNames) do if type(p) == "string" and v == true then out.profNames[p] = true end end
  end
  return out
end

-- lines: tooltip text lines. Returns list of strings to add.
function RP.RecipeLines(itemName, lines)
  local recipe = RP.RecipeName(itemName)
  if not recipe then return {} end
  local pat = RP.RequirePattern()
  local prof, need
  for _, l in ipairs(lines) do
    l = text(l)
    local p, n
    if l then p, n = l:match(pat) end
    if p and RP.IsProfession(p) then prof, need = p, tonumber(n) end
  end
  if not prof then return {} end
  need = need or 0
  local known, can, later, unchecked = {}, {}, {}, {}
  local keys = {}
  for k in pairs(db.chars) do keys[#keys + 1] = k end
  table.sort(keys)
  for _, k in ipairs(keys) do
    local c = db.chars[k]
    if c.recipes[recipe] then known[#known + 1] = short(k)
    elseif c.profs[prof] then
      local rank = c.profs[prof].rank
      if type(rank) ~= "number" then
        unchecked[#unchecked + 1] = short(k) -- skill not read: unknown, not 0
      elseif rank < need then
        later[#later + 1] = ("%s (%d/%d)"):format(short(k), rank, need)
      elseif RP.Checked(c, prof) then
        can[#can + 1] = short(k)
      else
        -- this profession's window was never opened on that character: they may already know it
        unchecked[#unchecked + 1] = short(k)
      end
    end
  end
  local out = {}
  if #known > 0 then out[#out + 1] = "|cff7ad1ffKnown by:|r " .. table.concat(known, ", ") end
  if #can > 0 then out[#out + 1] = "|cff66ff66Can learn now:|r " .. table.concat(can, ", ") end
  if #later > 0 then out[#out + 1] = "|cffffd100Can learn later:|r " .. table.concat(later, ", ") end
  if #unchecked > 0 then
    out[#out + 1] = "|cffaaaaaaNot checked yet:|r " .. table.concat(unchecked, ", ") .. " |cff999999(open their " .. prof .. " window once)|r"
  end
  -- only what Recipe Pocket has seen: a character it never read is not proof of "nobody"
  if #out == 0 then out[1] = "|cff999999Recipe Pocket has not seen " .. prof .. " on your characters.|r" end
  return out
end

function RP.CraftLine(itemID)
  local who = itemID and db.crafts[itemID]
  if not who then return nil end
  local list = {}
  for k, prof in pairs(who) do list[#list + 1] = short(k) .. " (" .. prof .. ")" end
  table.sort(list)
  return "|cff7ad1ffYou can craft this:|r " .. table.concat(list, ", ")
end

-- Paused on this character (/rp off): no tooltip lines; recipes are still remembered when a profession window opens.
function RP.Paused() return type(RecipePocketCharDB) == "table" and RecipePocketCharDB.paused and true or false end

local function onTooltip(tip)
  if not db or not tip.GetItem or RP.Paused() then return end
  local name, link = tip:GetItem()
  link = text(link)
  if not link then return end
  local itemID = itemIDFromLink(link)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local classID = select(12, getInfo(link))
  if classID == 9 then -- recipe
    local lines = {}
    local tipName = tip.GetName and tip:GetName()
    if not tipName then return end
    for i = 2, tip:NumLines() do
      local fs = _G[tipName .. "TextLeft" .. i]
      local t = fs and fs:GetText()
      if t then lines[#lines + 1] = t end
    end
    for _, l in ipairs(RP.RecipeLines(name, lines)) do tip:AddLine(l) end
  else
    local line = RP.CraftLine(itemID)
    if line then tip:AddLine(line) end
  end
end
RP.OnTooltip = onTooltip

-- Search ---------------------------------------------------------------------------------------
function RP.Search(text)
  text = (text or ""):lower()
  local hits = {}
  for k, c in pairs(db.chars) do
    for r, prof in pairs(c.recipes) do
      if r:find(text, 1, true) then hits[#hits + 1] = ("%s: %s (%s)"):format(short(k), r, prof) end
    end
  end
  table.sort(hits)
  return hits
end

local ev = CreateFrame("Frame")
RP.events = ev
ev:RegisterEvent("ADDON_LOADED")
ev:RegisterEvent("PLAYER_LOGIN")
ev:RegisterEvent("TRADE_SKILL_SHOW")
pcall(ev.RegisterEvent, ev, "TRADE_SKILL_LIST_UPDATE")
pcall(ev.RegisterEvent, ev, "CRAFT_SHOW")
ev:RegisterEvent("SKILL_LINES_CHANGED")
local pending = false
ev:SetScript("OnEvent", function(_, event, arg1)
  if event == "ADDON_LOADED" then
    if arg1 ~= "RecipePocket" then return end
    RecipePocketDB = RP.Sanitize(RecipePocketDB)
    db = RecipePocketDB
    me = charKey()
    if type(RecipePocketCharDB) ~= "table" then RecipePocketCharDB = {} end
    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
      TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip) if tip == GameTooltip or tip == ItemRefTooltip then onTooltip(tip) end end)
    elseif GameTooltip and GameTooltip.HookScript then
      GameTooltip:HookScript("OnTooltipSetItem", onTooltip)
      if ItemRefTooltip then ItemRefTooltip:HookScript("OnTooltipSetItem", onTooltip) end
    end
  elseif not db then return
  elseif event == "PLAYER_LOGIN" or event == "SKILL_LINES_CHANGED" then
    RP.ScanSkills()
  elseif not pending then
    pending = true
    C_Timer.After(0.5, function() pending = false; RP.ScanRecipes() end)
  end
end)

-- "/recipepocket" always; the short "/rp" only if no other addon (or the game) already uses it.
function RP.SlashTaken(cmd)
  cmd = cmd:lower()
  local hash = rawget(_G, "hash_SlashCmdList")
  if type(hash) == "table" and hash[cmd:upper()] ~= nil then return true end
  for key in pairs(SlashCmdList or {}) do
    if key ~= "RECIPEPOCKET" then
      for i = 1, 20 do
        local v = rawget(_G, "SLASH_" .. key .. i)
        if type(v) ~= "string" then break end
        if v:lower() == cmd then return true end
      end
    end
  end
  return false
end
SLASH_RECIPEPOCKET1 = "/recipepocket"
if SLASH_RECIPEPOCKET2 == nil and not RP.SlashTaken("/rp") then SLASH_RECIPEPOCKET2 = "/rp" end
SlashCmdList.RECIPEPOCKET = function(input)
  local cmd, rest = (input or ""):match("^%s*(%S*)%s*(.-)%s*$")
  cmd = cmd:lower()
  if (cmd == "off" or cmd == "pause" or cmd == "on" or cmd == "resume") and rest == "" then
    if type(RecipePocketCharDB) ~= "table" then RecipePocketCharDB = {} end
    RecipePocketCharDB.paused = (cmd == "off" or cmd == "pause") or nil
    say(RecipePocketCharDB.paused and "paused on this character (no tooltip lines). /rp on to resume." or "on again for this character.")
  elseif cmd == "" and RP.Paused() then say("paused – /rp on to resume")
  elseif cmd == "" or cmd == "help" then
    say("v" .. RP.VERSION .. ": open each character's profession window once, then hover any recipe. /rp <name> searches, /rp chars lists characters, /rp forget <name> removes one.")
    say("/rp off pauses the tooltip lines on this character (recipes are still remembered); /rp on resumes.")
  elseif cmd == "chars" then
    local keys = {}
    for k in pairs(db.chars) do keys[#keys + 1] = k end
    table.sort(keys)
    if #keys == 0 then say("no characters yet: open a profession window once on each character.") end
    for _, k in ipairs(keys) do
      local c = db.chars[k]
      local p = {}
      for name, s in pairs(c.profs) do p[#p + 1] = ("%s %s"):format(name, type(s.rank) == "number" and tostring(s.rank) or "?") end
      table.sort(p)
      local n = 0
      for _ in pairs(c.recipes) do n = n + 1 end
      say(("%s: %s, %d recipes"):format(short(k), #p > 0 and table.concat(p, ", ") or "no professions", n))
    end
  elseif cmd == "forget" and rest ~= "" then
    local hit, hits = nil, {}
    for k in pairs(db.chars) do
      if k:lower() == rest:lower() then hit = k; break end
      if short(k):lower() == rest:lower() then hits[#hits + 1] = k end
    end
    if not hit and #hits == 1 then hit = hits[1] end
    if not hit and #hits > 1 then
      table.sort(hits)
      say(("%d characters are called %s: %s. Type /rp forget Name-Realm."):format(#hits, rest, table.concat(hits, ", ")))
    elseif hit then
      db.chars[hit] = nil
      for _, who in pairs(db.crafts) do who[hit] = nil end
      say("forgot " .. hit .. ".")
    else say("no character called " .. rest .. ".") end
  else
    local hits = RP.Search(input:match("^%s*(.-)%s*$"))
    if #hits == 0 then say("no known recipe matches that.") end
    for i = 1, math.min(15, #hits) do say(hits[i]) end
    if #hits > 15 then say(("...and %d more."):format(#hits - 15)) end
  end
end
