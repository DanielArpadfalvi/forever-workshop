-- Cratewise data: WoW: Forever Waylaid Supply Crates.
-- Compiled 2026-12-08 from WoW Handbook (Merchant's Favor guide) and Zockify (Waylaid Crates, updated 30 Nov 2026);
-- both list the same 30 crates. Each crate takes ONE of its bundles. Favor values per tier come from Zockify only.

local C = {}
_G.Cratewise = C

C.TIERS = {
  Apprentice = { level = 10, favor = { 5, 10 } },
  Journeyman = { level = 10, favor = { 10, 20 } },
  Expert = { level = 20, favor = { 15, 30 } },
  Artisan = { level = 35, favor = { 20, 40 } },
}
C.TIER_ORDER = { "Apprentice", "Journeyman", "Expert", "Artisan" }

-- { name suffix after "Waylaid Crate: ", tier, category, bundles = { { item, count }, ... } }
C.CRATES = {
  { "Apprentice Herbs", "Apprentice", "Herbs", { { "Peacebloom", 20 }, { "Silverleaf", 20 }, { "Earthroot", 10 }, { "Mageroyal", 10 }, { "Briarthorn", 10 } } },
  { "Journeyman Herbs", "Journeyman", "Herbs", { { "Stranglekelp", 10 }, { "Bruiseweed", 10 }, { "Wild Steelbloom", 10 }, { "Grave Moss", 10 }, { "Kingsblood", 10 } } },
  { "Earthly Expert Herbs", "Expert", "Herbs", { { "Liferoot", 20 }, { "Fadeleaf", 10 }, { "Goldthorn", 10 }, { "Khadgar's Whisker", 10 } } },
  { "Flowering Expert Herbs", "Expert", "Herbs", { { "Wintersbite", 10 }, { "Firebloom", 10 }, { "Purple Lotus", 20 }, { "Arthas' Tears", 10 } } },
  { "Earthly Artisan Herbs", "Artisan", "Herbs", { { "Golden Sansam", 10 }, { "Sungrass", 20 }, { "Blindweed", 10 }, { "Ghost Mushroom", 10 }, { "Gromsblood", 10 } } },
  { "Flowering Artisan Herbs", "Artisan", "Herbs", { { "Dreamfoil", 20 }, { "Mountain Silversage", 20 }, { "Plaguebloom", 20 }, { "Icecap", 20 } } },
  { "Apprentice Ore", "Apprentice", "Ore", { { "Copper Ore", 20 }, { "Tin Ore", 20 } } },
  { "Journeyman Ore", "Journeyman", "Ore", { { "Silver Ore", 10 }, { "Iron Ore", 20 } } },
  { "Expert Ore", "Expert", "Ore", { { "Gold Ore", 10 }, { "Mithril Ore", 20 } } },
  { "Artisan Ore", "Artisan", "Ore", { { "Truesilver Ore", 10 }, { "Thorium Ore", 20 }, { "Dark Iron Ore", 20 } } },
  { "Apprentice Textiles", "Apprentice", "Textiles", { { "Linen Cloth", 40 }, { "Light Leather", 20 } } },
  { "Journeyman Textiles", "Journeyman", "Textiles", { { "Wool Cloth", 20 }, { "Silk Cloth", 40 }, { "Medium Leather", 20 } } },
  { "Expert Textiles", "Expert", "Textiles", { { "Mageweave Cloth", 40 }, { "Heavy Leather", 20 } } },
  { "Artisan Textiles", "Artisan", "Textiles", { { "Runecloth", 40 }, { "Thick Leather", 20 }, { "Rugged Leather", 20 } } },
  { "Apprentice Curiosities", "Apprentice", "Curiosities", { { "Strange Dust", 20 }, { "Greater Magic Essence", 4 }, { "Small Glimmering Shard", 6 }, { "Large Glimmering Shard", 2 } } },
  { "Journeyman Curiosities", "Journeyman", "Curiosities", { { "Soul Dust", 20 }, { "Greater Astral Essence", 4 }, { "Small Glowing Shard", 6 }, { "Large Glowing Shard", 2 } } },
  { "Expert Curiosities", "Expert", "Curiosities", { { "Vision Dust", 20 }, { "Greater Mystic Essence", 4 }, { "Small Radiant Shard", 6 }, { "Large Radiant Shard", 2 } } },
  { "Artisan Curiosities", "Artisan", "Curiosities", { { "Dream Dust", 20 }, { "Greater Nether Essence", 4 }, { "Small Brilliant Shard", 6 }, { "Large Brilliant Shard", 2 } } },
  { "Apprentice Fabrics", "Apprentice", "Fabrics", { { "Cured Light Hide", 2 }, { "Bolt of Linen Cloth", 20 } } },
  { "Journeyman Fabrics", "Journeyman", "Fabrics", { { "Bolt of Woolen Cloth", 6 }, { "Bolt of Silk Cloth", 10 }, { "Cured Medium Hide", 2 } } },
  { "Expert Fabrics", "Expert", "Fabrics", { { "Bolt of Mageweave", 8 }, { "Cured Heavy Hide", 2 } } },
  { "Artisan Fabrics", "Artisan", "Fabrics", { { "Bolt of Runecloth", 8 }, { "Cured Thick Hide", 2 } } },
  { "Apprentice Ingots", "Apprentice", "Ingots", { { "Copper Bar", 20 }, { "Tin Bar", 20 }, { "Bronze Bar", 10 } } },
  { "Journeyman Ingots", "Journeyman", "Ingots", { { "Silver Bar", 10 }, { "Iron Bar", 20 } } },
  { "Expert Ingots", "Expert", "Ingots", { { "Mithril Bar", 20 }, { "Steel Bar", 15 }, { "Gold Bar", 10 } } },
  { "Artisan Ingots", "Artisan", "Ingots", { { "Dark Iron Bar", 2 }, { "Truesilver Bar", 10 }, { "Thorium Bar", 20 } } },
  { "Apprentice Parts", "Apprentice", "Parts", { { "Handful of Copper Bolts", 16 }, { "Copper Tube", 16 }, { "Copper Modulator", 4 } } },
  { "Journeyman Parts", "Journeyman", "Parts", { { "Bronze Tube", 8 }, { "Whirring Bronze Gizmo", 7 }, { "Bronze Framework", 4 }, { "Gold Power Core", 45 } } },
  { "Expert Parts", "Expert", "Parts", { { "Iron Strut", 8 }, { "Mithril Tube", 5 }, { "Unstable Trigger", 12 }, { "Mithril Casing", 5 } } },
  { "Artisan Parts", "Artisan", "Parts", { { "Thorium Widget", 5 }, { "Truesilver Transformer", 5 }, { "Thorium Tube", 2 } } },
}

C.TURNIN = {
  Alliance = { npc = "Marcy Baker", where = "Three Corners camp, Redridge Mountains (9.8, 71.0)", faction = "Azeroth Commerce Authority" },
  Horde = { npc = "Dokimi", where = "camp west of the Crossroads, The Barrens (50.2, 29.4)", faction = "Durotar Supply and Logistics" },
}

-- Merchant's Favor goals (Handbook). rep = standing needed with the supply faction.
C.GOALS = {
  { key = "kodo", name = "Reins of the Pack Kodo", cost = 6000, rep = "Exalted", note = "level 60 and Journeyman Riding" },
  { key = "mule", name = "Packmule Treat", cost = 1500, rep = "Revered" },
  { key = "license", name = "Advertising License Application", cost = 1200, rep = "Honored" },
  { key = "cert", name = "Profession Certification", cost = 1000, rep = "Neutral", note = "account-wide title, one per profession" },
  { key = "tabard", name = "Supply faction tabard", cost = 200, rep = "Exalted", note = "plus 5 gold" },
}

C.FAVOR_NAME = "Merchant's Favor"
C.CHECK = "Crate contents and Favor per tier come from beta-era guides; the crate's own label in game always wins."
