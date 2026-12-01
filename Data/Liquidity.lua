-- How Goblin Guide values what you own. Tunable data, not code (plan).
local ADDON, ns = ...

ns.Data = ns.Data or {}

ns.Data.liquidity = {
  ahCut = 0.05,           -- faction AH cut
  expirySoonHours = 3,    -- listings ending within this show in the plan and the Auctions 'ending soon' filter
  payoutDelay = 3600,     -- a sale's gold reaches the mailbox an hour later (sold listings count down from 60 min)
  -- An item counts as "sellable" (liquid) when TSM's region sold-per-day is
  -- at least this. Region = all US Forever auction houses, so your own house
  -- sells only a share of it. Unverified starting point; tune from the ledger.
  fastSoldPerDay = 20,
  -- Price sources, conservative first: the lower of these is used (plan:
  -- "the lower of market value and recent sale price, after the AH cut").
  -- Your house's own prices: the lower of its market value and its latest scan.
  -- (Region sale averages run far below the house for low-level mats, e.g.
  -- Light Leather 36c region vs 80c here, which made crafting look better than
  -- selling the leather. They're only a fallback now.)
  priceSources = { "DBMarket", "DBRecent" },
  fallbackSources = { "DBRegionSaleAvg", "DBRegionMarketAvg" },
  soldPerDaySource = "DBRegionSoldPerDay",   -- raw units/day (verified 2026-11-30: Linen 10612)
  vendorSource = "VendorSell",
  -- Without TSM or Auctionator: your own log of AH prices (lowest listing you
  -- saw each day). Median of the last logDays entries, none older than logMaxDays.
  logDays = 3,
  logMaxDays = 7,
}

-- Items Forever lists a vendor price for but vendors refuse ("doesn't want
-- that item"). Goblin Guide also learns these itself when a vendor refuses one
-- (GoblinGuideDB.noVendor); this list covers ones known before that.
--
-- TEMPORARY: Blizzard's 2026-11-25 hotfix made "all Rogue Poisons and Blinding
-- Powder temporarily bind-on-pickup, while we work to fix a bug" (quoted by
-- community sites; Blizzard forum bug report "Rogue poisons have a vendor
-- price, but cannot be sold"). Remove these once that's fixed. IDs are the
-- classic ones; poisons Forever added with new IDs get learned on first refusal.
local HOTFIX = "Rogue poisons/Blinding Powder: bind-on-pickup since the 2026-11-25 hotfix (temporary)"
ns.Data.noVendor = {}
for _, id in ipairs({
  5530,                                   -- Blinding Powder
  6947, 6949, 6950, 8926, 8927, 8928,     -- Instant Poison I-VI
  2892, 2893, 8984, 8985, 20844,          -- Deadly Poison I-V
  3775, 3776,                             -- Crippling Poison I-II
  5237, 6951, 9186,                       -- Mind-numbing Poison I-III
  10918, 10920, 10921, 10922,             -- Wound Poison I-IV
}) do ns.Data.noVendor[id] = HOTFIX end
