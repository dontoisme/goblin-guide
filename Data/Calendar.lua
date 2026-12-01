-- Event calendar and market timing (PLAN.md "Calendar"). Data, not code:
-- add future raid unlocks and phases here. Dates are local calendar days.
local ADDON, ns = ...

ns.Data = ns.Data or {}

ns.Data.calendar = {
  events = {
    { date = "2026-12-09", name = "Raids open", tag = "raid",
      detail = "Onyxia's Lair (40, needs the Drakefire Amulet), Hyjal Summit (20) and Barrow Deeps (10). "
        .. "Source: Blizzard's raid overview. No unlock hour published; NA may open with the Tuesday reset on Dec 8." },
  },
  prepDays = 14,       -- days before an event that count as its run-up
  sellAllBefore = 1,   -- held raid items: sell from this many days before the event
  floodDays = 14,      -- days after an event when farmed mats usually flood the AH
  -- Weekly rhythm (classic pattern, unverified on Forever): raid consumables
  -- sell best around the weekly reset, mats are often cheapest on weekends.
  resetWeekday = 3,    -- os.date wday: 1 = Sunday, 3 = Tuesday (NA)
}

-- Price ranges (PriceHistory.lua). Normal = median of the last 14 daily prices
-- (own log, then Goldwright's daily file); range = 25th-75th percentile of 30
-- days. With less history: TSM DBHistorical x buyBelow / sellAbove.
-- Buy and sell edges aren't symmetric: a flip has to beat the 5% cut and deposit.
ns.Data.priceBand = {
  buyBelow = 0.85,
  sellAbove = 1.20,
  spikeAbove = 1.50,
  minSpread = 1.10,          -- sell-over at least 10% above buy-under
  minDaysForMedian = 5,      -- daily prices needed for a median "normal"
  minDaysForRange = 10,      -- daily prices needed for the item's own range
  minSoldPerDay = 20,        -- TSM region sold/day; or...
  minHouseSoldPerDay = 2,    -- ...Goldwright's sold/day on your house. Thinner: no signal.
  normalSource = "DBHistorical", normalFallback = "DBRegionHistorical",
  useGoldwright = true,      -- read Goldwright's data pack if it's installed
  goldwrightKey = "US_PvP",  -- used only if Goldwright itself can't say which pack fits
  tooltip = true,            -- add the range to item tooltips
}

-- Items raid week moves (classic patterns; Blizzard only advises fire
-- resistance for Onyxia). IDs checked against Forever's TSM data 2026-12-01.
ns.Data.raidDemand = {
  -- herbs and mats
  [13463] = "Dreamfoil: Greater Fire Protection, Major Mana",
  [13464] = "Golden Sansam: Major Healing",
  [13465] = "Mountain Silversage: Major Mana, Greater Arcane",
  [13466] = "Plaguebloom: Elixir of Shadow Power, Flask",
  [13467] = "Icecap: Flask of the Titans",
  [13468] = "Black Lotus: flasks",
  [8846]  = "Gromsblood: Elixir of the Mongoose",
  [8838]  = "Sungrass: Elixir of the Giants, Mongoose",
  [8831]  = "Purple Lotus: elixirs",
  [3356]  = "Kingsblood: potions",
  [4625]  = "Firebloom: Elixir of Greater Firepower",
  [7068]  = "Elemental Fire: Greater Fire Protection, fire resistance gear",
  [7078]  = "Essence of Fire: fire resistance gear",
  [7077]  = "Heart of Fire: fire resistance gear",
  [7067]  = "Elemental Earth: Elixir of the Giants",
  [12803] = "Living Essence: Greater Nature Protection",
  [12365] = "Dense Stone: sharpening stones",
  [8170]  = "Rugged Leather: Rugged Armor Kits",
  [3819]  = "Wintersbite: Elixir of Frost Power",
  -- finished consumables
  [13446] = "Major Healing Potion",
  [13444] = "Major Mana Potion",
  [13457] = "Greater Fire Protection Potion (Onyxia)",
  [6049]  = "Fire Protection Potion (Onyxia)",
  [13452] = "Elixir of the Mongoose",
  [9206]  = "Elixir of Giants",
  [13510] = "Flask of the Titans",
  [12404] = "Dense Sharpening Stone",
  [15564] = "Rugged Armor Kit",
}
