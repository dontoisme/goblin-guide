-- Today's Plan tuning. Data, not code (plan). Values marked "guess" are
-- starting points to correct from real results (the future ledger).
local ADDON, ns = ...

ns.Data = ns.Data or {}

-- Wallet tiers (PLAN.md). Liquid gold = gold on hand + fast-selling items.
ns.Data.tiers = {
  -- positionCap: share of gold on hand the plan may spend in a day.
  -- perItem: most of your liquid gold one item may tie up (nil = no extra cap).
  -- speculation: share of liquid gold for buy-low-sell-later (false = never).
  -- methods: extra step types this tier unlocks (Methods.lua).
  -- unlocks: what reaching this tier adds, shown on the Path row (Plan tab).
  { name = "Scrapper", upTo = 50 * 10000,   positionCap = 0.50, speculation = false,
    unlocks = "Sell what you gather, crafts from your own mats, cooldowns, raid prep crafts from your mats" },
  { name = "Peddler",  upTo = 250 * 10000,  positionCap = 0.50, perItem = 0.25, speculation = false,
    methods = { patternFlips = true, raidBuy = true },
    unlocks = "Pattern flips, buying mats for raid prep crafts, one item may use 25% of liquid gold" },
  { name = "Merchant", upTo = 1000 * 10000, positionCap = 0.50, perItem = 0.15, speculation = 0.25,
    methods = { patternFlips = true, dipBuys = true, raidBuy = true },
    unlocks = "Dip-buys (buy below the usual low, relist at normal), 25% of liquid gold for speculation" },
  { name = "Tycoon",   upTo = math.huge,    positionCap = 0.50, perItem = 0.10, speculation = 0.25,
    methods = { patternFlips = true, dipBuys = true, raidBuy = true },
    unlocks = "Smaller per-item cap (10%) to spread bigger positions; multi-alt operations later" },
}

-- Raid consumable cycle (Methods.lua): craft raid-week consumables ahead of an
-- event and hold them; mats bought only at Peddler+ and never in a sell zone.
ns.Data.raidCycle = {
  expectLift = 1.10,   -- guess: raid-week price vs normal (capped at the sell-over edge)
  sellDays = 3,        -- days of raid-week demand one stock-up aims to cover
  minMargin = 0.20,    -- bought mats: profit must beat 20% of cost (it's a bet on the date)
  startDays = 21,      -- start suggesting prep crafts this many days before the event
}

ns.Data.plan = {
  minutes = 15,            -- default time budget; /gg minutes 10|30|60
  -- Sell-through: TSM sold/day covers every US Forever house. Your house's
  -- share and how long a listing has to sell are both guesses.
  houseShare = 0.05,       -- guess (used only without Goldwright data)
  -- With Goldwright: your share of your house's proven sales per day while a
  -- listing is up. Guess; the Ledger's sell-through rate shows if it's too high.
  houseCapture = 0.05,
  guessPostUnits = 20,     -- no sales data at all: post one stack, at most this many
  daysHeld = 2,            -- a 24h listing, reposted once
  minStepGold = 500,       -- skip steps worth less than 5s
  minGainPerCraft = 5,     -- craft only if it beats selling the mats raw by 5c a craft
  minCraftGoldPerMinute = 1000, -- crafts and buys must gain at least 10s per minute they take (raised from 5s on 2026-12-01)
  maxBuyCrafts = 40,       -- cap on buy-and-craft batches
  -- Attention minutes per action (guesses).
  minutesCollect = 1,      -- open a mailbox
  minutesCooldown = 2,     -- log the character over, craft the cooldown
  minutesPost = 0.5,       -- post one item stack/type
  minutesFixListing = 1,   -- cancel and repost an undercut listing
  minutesMail = 1.5,       -- mail materials to the character who uses them
  minutesVendor = 1,       -- vendor run
  minutesCraftBatch = 1,   -- open the profession, start a batch
  minutesPerCraft = 0.05,  -- each craft in the batch (3s cast)
  minutesBuyItem = 0.5,    -- buy one material on the AH
  minutesVendorTrip = 3,   -- walk to a vendor for a pattern flip (guess)
  -- Pattern flips (Peddler+): buy a recipe from a vendor, sell it on the AH.
  minFlipGold = 2000,      -- at least 20s profit a pattern
  minFlipMargin = 0.25,    -- and 25% over the vendor price
  minFlipSoldPerDay = 0.3, -- house sales a day (Goldwright)
  -- Dip-buys (Merchant+): buy below the item's usual low, relist at normal.
  minDipMargin = 0.12,     -- normal after the cut must beat the buy price by 12%
}

-- Long-term milestones, shown on the Path row in order. Generic: each check
-- passes for whichever character is furthest along. Override the list with
-- your own (char = "Name" pins a step to one character) in Local.lua; see
-- Local.example.lua.
-- Checks, ticked automatically from saved character data:
--   liquid = copper            liquid gold at least this
--   level = n                  char (or any character, if char is nil) at level n
--   skill = skillLine, min = n char's profession skill at least n (max = n: trained up to n)
--   has = { skillLine, ... }   char has all these professions
--   recipe = "name text"       char knows a recipe whose name contains this
--   item = itemID              anyone holds one (bags, bank, mail)
--   manual = true              you click it in the Path view to tick it
-- Skill lines: 165 Leatherworking, 393 Skinning, 171 Alchemy, 197 Tailoring,
-- 333 Enchanting, 186 Mining, 182 Herbalism.
ns.Data.milestones = {
  { id = "stock", text = "Sell your stock into the raid run-up; reach Peddler", liquid = 50 * 10000,
    unlocks = "Pattern flips; buying mats for raid prep crafts" },
  { id = "skin150", text = "A skinner trains Skinning past 75", skill = 393, max = 150,
    unlocks = "Keeps leather coming while leveling" },
  { id = "tailench", text = "A character with Tailoring + Enchanting", has = { 197, 333 },
    unlocks = "Uses every character's cloth and green items; later Mooncloth and enchanting mats" },
  { id = "alch", text = "A character with Alchemy", has = { 171 },
    unlocks = "Alchemy leveled on your gatherer's herbs; later the Arcanite transmute" },
  { id = "level40", text = "Get one character to level 40", level = 40,
    unlocks = "Riding and a mount" },
  { id = "mount", text = "Buy riding and a mount (check your trainer's price)", manual = true,
    unlocks = "Gathering about twice as fast" },
  { id = "lw250", text = "Leatherworking 250", skill = 165, min = 250,
    unlocks = "Rugged Armor Kits and the Salt Shaker" },
  { id = "shaker", text = "Get a Salt Shaker", item = 15846,
    unlocks = "Cured Rugged Hide cooldown" },
  { id = "moon", text = "Tailoring 250 and learn Mooncloth", recipe = "Mooncloth",
    unlocks = "Mooncloth cooldown" },
  { id = "arcanite", text = "Alchemy 275 and learn Transmute: Arcanite", recipe = "Arcanite",
    unlocks = "Arcanite cooldown: with the other two, a steady daily income" },
  { id = "level60", text = "A gatherer to level 60", level = 60,
    unlocks = "Thorium, Arcane Crystals, Dreamfoil, Plaguebloom, Black Lotus" },
  { id = "merchant", text = "Reach Merchant (250g liquid)", liquid = 250 * 10000,
    unlocks = "Dip-buys and trading the raid and weekly cycle" },
}
