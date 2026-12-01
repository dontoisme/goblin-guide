# Goblin Guide: WoW Forever AH Addon Plan

Nov 30, 2026

## Vision and principles

Goblin Guide is a WoW: Forever addon that looks at your professions, known recipes, cooldowns, gold and alts, then hands you a ranked, time-boxed plan: what to buy, craft and post today, and why. Profit lists like ForeverProfit tell you which crafts make money. Goblin Guide decides which ones *you* should do, given your wallet, your free minutes and where the raid calendar is.

**Principles**

- **Gold per minute of attention, not gold per craft.** The ranking unit is expected net gold divided by the minutes it costs you. A busy player should see 10–15 minute plans.
- **Wallet-aware.** Never recommend a position the player can't afford or can't absorb if it goes to zero. Speculation is capped at 20–25% of liquid gold.
- **Explain every recommendation.** Each line shows the margin math, the sell-through it assumes and the risk. Guided means teaching the goblin mindset, not just issuing orders.
- **Calendar-aware.** Raid launch (December 9), weekly resets and phase announcements change what's worth doing. The plan shifts between buy windows and sell windows.
- **Gates over commodities.** Cooldowns, bottleneck crafts, rep-locked patterns and thin markets rank above being the 400th Mongoose seller.
- **Data, not code, for the economy.** Blizzard hotfixes Forever weekly, so cooldown timers, fees, vendor caps and method rules live in versioned data tables that can change without a rewrite.
- **Inside Blizzard's lines.** Free addon, every buy, post and craft is a player click, no automation.

## Inputs and data model

The addon builds one account-wide picture of the player's earning capacity from seven inputs, most of them read automatically.

| Input | Source | How it's read | Used for |
| --- | --- | --- | --- |
| Professions and skill | Each character | Profession API on login; skill level per character | Method eligibility, skill-up vs income mode |
| Known recipes | Each character | Cached whenever the profession window opens (Blizzard requires it open) | Craftable catalog, craft-vs-buy |
| Cooldowns | Each character | Recipe cooldown API, plus a data table (Salt Shaker 71h, transmute 47h shared, Mooncloth 95h) | Cooldown circuit, opportunity cost |
| Wallet | Each character | Gold on hand, summed account-wide | Wallet tier, position sizing |
| Inventory | Bags, bank, mail, alts | Syndicator (Baganator's data layer) | Liquid net worth, "use what you own" crafts |
| Prices and sell-through | Goblin Guide pipeline (hourly Blizzard API dumps); TSM or Auctionator as fallback | Imported data file refreshed hourly; no in-game scanning | Margins, ranking |
| Player settings | Onboarding wizard | Minutes per day, goal (income or skill-ups), risk appetite, home AH (faction or Blackwater) | Plan length, ranking weights |

**Derived values**

- **Liquid gold** = gold on hand + inventory valued at a conservative price (the lower of market value and recent sale price, after the AH cut).
- **Wallet tier** = from liquid gold (see Strategy engine).
- **Item cost** = recursive `min(buy price, cost to craft)`, where owned materials are valued at what they would sell for, not zero, and a cooldown output carries its forgone sale value.
- **Ledger** = every sale, buy, cancel and expiry the addon sees (AH and mail events). This is what lets the plan learn from your own results.

## Strategy engine

The engine is a catalog of method modules. Each module checks whether the player qualifies, lists concrete opportunities, and scores them on one shared scale so the planner can pick the best mix for today's minutes and gold.

**Method catalog (v1)**

| Method | Unlocked by | Min. capital | Example opportunity |
| --- | --- | --- | --- |
| Cooldown circuit | LW 250 + Salt Shaker; Alchemy (transmute); Tailoring 230 (Mooncloth) | \~5g | "Salt Shaker ready on main: 2 Cured Rugged Hides, \~70g" |
| Bottleneck crafts | Cured Rugged Hide, Enchanted Leather in recipes | \~20g | "Craft Red Dragonscale Breastplate from owned hides" |
| Raid-consumable cycle | Alchemy, Cooking, LW kits, Blacksmithing stones | \~50g | "Buy Dreamfoil Sunday, sell flasks Tuesday afternoon" |
| Craft arbitrage | Any profession with a positive-margin recipe | \~10g | "Forceful Thick Armor Kit, +30s each, clears 40/day" |
| Thin-market BoEs | 285–300 recipes, rare patterns | \~100g | "Volcanic Leggings: 3 listed, relist wall at 40/42/44g" |
| Pattern flips | Rep or vendor-limited patterns | \~25g | "Timbermaw Brawlers pattern, 4g from Meilosh" |
| Writ and crate supply | Any profession | \~5g | "Sell Dusky Bracers into writ demand" |
| Dip-buy speculation | Liquid gold above 250g | 20–25% of liquid gold, max | "Essence of Fire near 2-week low ahead of Onyxia" |
| Blackwater arbitrage | Neutral-AH alt | \~100g | Only when spread beats the 15% cut + deposit |

Sniping is left out of v1 on purpose: it rewards constant attention, which is the opposite of what this addon optimizes.

**Scoring**

Each opportunity gets an expected net profit per unit:

```latex
\text{net} = P_{sell}(1 - c) - D \cdot r - C_{make}
```

where P is the sell price you'd actually post at, c is the AH cut (5% faction, 15% Blackwater), D is the deposit, r is the expected number of postings before it sells, and C is the recursive cost to make. Then:

- **Units you can sell** = min(planned quantity, sales per day × days held). A +67g item with no sales history scores below a +30g item that clears 10 a day.
- **Gold per minute** = net × sellable units ÷ attention minutes (travel, crafting clicks, posting).
- **Risk penalty** for price volatility, thin listings, bot-farmed inputs and "hotfix-prone" tags.
- **Calendar boost** when an item's demand tag (for example *fire resist* → Onyxia) matches the next event window.

The planner fills the player's minute budget greedily by gold per minute, without exceeding available capital or the per-item position cap.

**Wallet tiers**

Tiers change what the plan is allowed to suggest, and they give new goblins a progression to chase.

| Tier | Liquid gold | Plan focus | Position cap |
| --- | --- | --- | --- |
| Scrapper | under 50g | Cooldowns, sell own gathering as crafted goods, writ items | 50% of liquid gold, no speculation |
| Peddler | 50–250g | Add armor kits, consumables, pattern flips | 25% per item |
| Merchant | 250–1,000g | Add thin-market BoEs, raid cycle, dip-buys | 15% per item, 25% total speculation |
| Tycoon | over 1,000g | Add buyout-and-relist, multi-alt operations, phase stockpiles | 10% per item, 25% total speculation |

**Calendar**

A data table of event windows drives buy and sell timing: raid launch on December 9, weekly reset (Tuesday NA, Wednesday EU), Sunday–Monday buy windows, and future raid announcements. The addon starts with the Classic pattern as a default and replaces it with your house's own measured day-of-week premium once the pipeline has 3 weeks of data.

## Guided experience

The core screen is **Today's Plan**: a short, ordered checklist sized to the minutes the player set, with estimated gold and minutes on every step.

**Onboarding (once, about 2 minutes)**

1. Detect characters, professions and skill levels; prompt the player to open each profession window once so recipes get cached.
2. Ask three questions: minutes per day (10 / 30 / 60), goal (income, skill-ups, or a blend), risk appetite (cautious / normal / bold).
3. Show the starting wallet tier and the first three unlocks, for example "Get a Salt Shaker → unlocks \~75g every 3 days."

**Today's Plan (each session)**

1. **Collect** — mailbox: sold, expired, bought. Ledger updates automatically.
2. **Cooldowns** — which characters have a cooldown ready, what to make with it and what it's worth. Alt-switch reminders.
3. **Buy** — a shopping list with max prices, exported to Auctionator or TSM so buying is one click per item.
4. **Craft** — a queue in the profession window: materials owned vs to buy, total cost, expected profit.
5. **Post** — what to list, at what price and duration, and which items to hold for the next sell window.
6. **Review** — yesterday's realized profit vs the plan's estimate, and one short lesson ("Your Thick kits sold out in 4 hours; raise the price 10%").

**AH and tooltip overlays**

- Item tooltips: craft-vs-buy verdict, your cost to make, net after cut, sales per day, and "you own 14 across alts."
- AH browse rows: a badge when an item is below your shopping-list max or below its 7-day median.
- Market type label on every item: deep, thin or near-monopoly, with the matching tactic (undercut by 1c, price wall, or price to value).

**Coach panel**

- Progress to the next wallet tier and what it unlocks.
- Event banner: "Raids open in 9 days: fire resistance demand rising. Stock Greater Fire Protection Potions and Volcanic pieces."
- "Why this?" on every plan line expands the margin math and risk.

## Architecture and constraints

Goblin Guide is a Lua addon in three layers, with an optional desktop companion for price history. It leans on existing addons for prices and inventory instead of rebuilding them.

&#91;embedded content: Goblin Guide architecture · 3 layers\]

The pipeline is a standalone service. It runs off-game every hour, and the addon only reads the file it produces, so the addon never scans the auction house.

**Build notes**

- **Client:** Forever runs the modern client (interface 16001) with retail-style `C_AuctionHouse` and mostly 12.1.5 APIs. Classic Era addon code won't load as-is.
- **Prices and volume:** read from the pipeline's data file. TSM or Auctionator price strings are only a fallback when the file is stale or missing.
- **Inventory:** Syndicator for bags, banks, mail and alts.
- **Recipes:** only readable with the profession window open, so cache per character and show a "recipes last synced" date.
- **Hard rules:** no automated buying, posting or crafting; addon stays free.

**Price and volume pipeline**

Blizzard's Game Data API already serves Forever auction data, though it's undocumented: hourly snapshots at `/data/wow/ruleset/{id}/auctions/{houseId}` and `.../commodities` in the `dynamic-forever-us` namespace. Several open-source Forever trackers already run on it.

1. **Fetch (hourly).** A scheduled job (GitHub Actions or a small cloud cron) pulls each house you care about, using `If-Modified-Since` to skip unchanged snapshots. One region is a few dozen calls an hour, far under Blizzard's limits.
2. **Store.** Compressed raw snapshots for reprocessing, plus per-item hourly summaries in SQLite or Postgres.
3. **Estimate sales.** Gear and patterns: an auction ID that disappears while its time left was above Short counts as sold. Commodities: quantity removed at or below market value counts as bought; quantity removed above it counts as cancelled.
4. **Compute.** Per item and house: market value (cheapest 15% of units, outliers trimmed), 7- and 30-day medians, estimated sold per day, days of supply (listed ÷ sold per day), day-of-week index and volatility.
5. **Deliver.** Generate a `GoblinGuide_Data` addon (a Lua table file) for the houses you play. A small sync script drops it into the AddOns folder and the addon reads it at login or `/reload`. The same data can feed a web dashboard.

Risk: the API is undocumented and could change. Players on Blizzard's API forum are still working out how the 15 house IDs (5 sets of Alliance, Horde and Blackwater) map to rulesets, so confirm your house ID in the spike week.

## Roadmap

Build the MVP for one player, you, with a Skinning/Leatherworking main, then widen it to every profession and wallet. Each gate has to pass before the next phase starts.

&#91;embedded content: Roadmap · 4 phases, 3 gates\]

**What each phase ships**

1. **Spike (week 1).** Prototype the recipe, cooldown, money and AH APIs on the Forever client; run the in-game checks in the risks section; stand up the hourly API pipeline now, because sales estimates need weeks of history; use ForeverProfit for a week and decide extend vs build.
2. **MVP (weeks 2–4).** Leatherworking catalog only: Salt Shaker → Cured Rugged Hide circuit, armor kits, Volcanic FR pieces, Dragonscale BoEs. Wallet total across alts, cooldown timers, craft-vs-buy tooltip, and a Today's Plan with collect, cooldowns, craft and post. Aim to have the cooldown tracker live in time for raid week (December 9).
3. **Coach (weeks 5–7).** All method modules and professions, wallet tiers, event calendar, sell-through-weighted scoring, Auctionator/TSM shopping list export, "Why this?" explanations.
4. **Learn and share (week 8 onward).** Ledger and Review step, house-specific day-of-week and median data, family mode (pooled alts and transfer prices for your brothers), a web dashboard on the pipeline data, and a free CurseForge release.

## Risks, open questions and success metrics

**Risks**

| Risk | Mitigation |
| --- | --- |
| Blizzard hotfixes fees, cooldowns or vendor prices weekly | All economy constants in a versioned data table; "last verified" date shown in the UI |
| Price data is stale or wrong for your house | Show data age; fall back to TSM or Auctionator prices when the pipeline file is more than 6 hours old; never rank an item with no recent price |
| Bait listings and spikes distort margins | Use medians, not minimum buyout, for sell prices; flag prices more than 3× the 7-day median |
| Plans overpromise profit | Show realized vs estimated in the Review step; tune the sell-through model from the ledger |
| A dependency breaks after a patch | Adapters per source; addon degrades to fewer features instead of erroring |
| Blizzard changes or drops the undocumented auction API | Keep raw snapshots; fall back to TSM or Auctionator prices; watch Blizzard's API forum |
| Policy | Free forever, no automated buy, post or craft; every action is a player click |

**Mechanics to verify in game before building on them**

- [ ] Auction durations: 2/8/24h or 12/24/48h
- [ ] Commodity-style buying (any quantity) vs fixed stacks
- [ ] Whether all transmutes share one 47h timer
- [ ] Salt Shaker cooldown: per item or per character
- [ ] Whether raid-tier LW pieces (Malleable Essence of Nature) are tradeable
- [ ] Recipe and cooldown APIs available on the Forever client (interface 16001)
- [ ] Whether ForeverProfit already covers enough that Goblin Guide should extend it rather than duplicate it

**Success metrics**

- Realized gold per attention-minute, tracked weekly from the ledger.
- Prediction error: realized vs estimated profit per plan line, target within ±25% after a month.
- Liquid net worth over time, across all alts.
- Plan completion rate: share of plan steps the player actually does (a proxy for whether the plan fits the time budget).
