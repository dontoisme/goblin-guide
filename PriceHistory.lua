-- Price ranges: what's normal for an item, what's a good price to buy under
-- and to sell over, and where today's price sits. Merges every source we have:
--
--   live AH      prices Goblin Guide sees while you browse/search the AH (no /reload needed)
--   Auctionator  its latest scan (updates live when Auctionator scans)
--   Goldwright   30 daily typical prices per item and faction (its data pack; daily file)
--   TSM          DBMarket / DBRecent / DBHistorical (desktop-app file; read at login)
--   own log      GoblinGuideDB.priceLog: one price per item per day, kept 35 days
--
-- Files written by desktop apps (TSM, Goldwright) are only read when the game
-- loads addons, so those parts change on login or /reload. The live sources
-- don't: today's price updates as soon as you look at the AH.
local ADDON, ns = ...

local M = { events = {
  AUCTION_HOUSE_BROWSE_RESULTS_UPDATED = true, AUCTION_HOUSE_BROWSE_RESULTS_ADDED = true,
  COMMODITY_SEARCH_RESULTS_UPDATED = true,
} }
ns.modules.PriceHistory = M

local DAY = 86400
local KEEP_DAYS = 35
local LIVE_HOURS = 3        -- a live AH price counts as "now" for this long

local function UtcDay(t) return math.floor((t or time()) / DAY) end

-------------------------------------------------------------------------------
-- Own daily log
-------------------------------------------------------------------------------

ns.live = {}   -- [itemID] = { price, at, units } seen at the AH this session

local function Log()
  ns.db.priceLog = ns.db.priceLog or {}
  return ns.db.priceLog
end

-- Keeps the day's lowest observed price.
local function Record(itemID, price)
  if not (itemID and price and price > 0) then return end
  local log = Log()
  local e = log[itemID]
  if not e then e = {} log[itemID] = e end
  local d = UtcDay()
  if not e[d] or price < e[d] then e[d] = price end
end
ns.RecordPrice = Record

-- Price from your own log when nothing else has one (no TSM, no Auctionator):
-- the median of the last few logged days within the last week, so one odd
-- cheap listing doesn't set it. Returns price, days since the newest entry.
function ns.LoggedPrice(itemID)
  local e = ns.db and ns.db.priceLog and ns.db.priceLog[itemID]
  if not e then return nil end
  local L = ns.Data.liquidity
  local today = UtcDay()
  local days = {}
  for d in pairs(e) do
    if today - d <= L.logMaxDays then days[#days + 1] = d end
  end
  if #days == 0 then return nil end
  table.sort(days, function(a, b) return a > b end)
  local vals = {}
  for i = 1, math.min(#days, L.logDays) do vals[#vals + 1] = e[days[i]] end
  table.sort(vals)
  return vals[math.floor((#vals + 1) / 2)], today - days[1]
end

-- How many items have a usable logged price (setup checklist).
function ns.LoggedPriceCount()
  local n = 0
  for itemID in pairs(ns.db and ns.db.priceLog or {}) do
    if ns.LoggedPrice(itemID) then n = n + 1 end
  end
  return n
end

local function Prune()
  local cutoff = UtcDay() - KEEP_DAYS
  for id, e in pairs(Log()) do
    local any = false
    for d in pairs(e) do
      if d < cutoff then e[d] = nil else any = true end
    end
    if not any then Log()[id] = nil end
  end
end

local function Seen(itemID, price, units)
  if not (itemID and price and price > 0) then return end
  local l = ns.live[itemID]
  local now = time()
  -- A new search replaces an old one; within one search keep the lowest.
  if not l or now - l.at > 60 or price < l.price then
    ns.live[itemID] = { price = price, at = now, units = units }
  end
  Record(itemID, price)
end

function M.OnEvent(event, arg1)
  local AH = C_AuctionHouse
  if not AH then return end
  if event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
    local itemID = arg1
    local n = AH.GetNumCommoditySearchResults and AH.GetNumCommoditySearchResults(itemID) or 0
    if n > 0 then
      -- Every listing tier, cheapest first, without your own units (you can't buy those).
      local tiers = {}
      for i = 1, n do
        local r = AH.GetCommoditySearchResultInfo(itemID, i)
        if r and r.unitPrice and r.quantity then
          local q = r.quantity - (r.numOwnerItems or 0)
          if q > 0 then tiers[#tiers + 1] = { r.unitPrice, q } end
        end
      end
      local units = AH.GetCommoditySearchResultsQuantity and AH.GetCommoditySearchResultsQuantity(itemID)
      if tiers[1] then
        Seen(itemID, tiers[1][1], units)
        ns.live[itemID].tiers = tiers
        ns.live[itemID].full = AH.HasFullCommoditySearchResults and AH.HasFullCommoditySearchResults(itemID) or nil
      end
    end
  elseif AH.GetBrowseResults then
    -- Browse rows carry the lowest per-unit price for each item.
    for _, r in ipairs(AH.GetBrowseResults() or {}) do
      if r.itemKey and r.itemKey.itemID and (r.itemKey.itemSuffix or 0) == 0 then
        Seen(r.itemKey.itemID, r.minPrice, r.totalQuantity)
      end
    end
  end
  ns.ClearBandCache()
  if ns.ClearPriceCache then ns.ClearPriceCache() end
  -- New live prices: redraw the window (and re-plan) shortly.
  if ns.Progress and ns.Progress.Soon then ns.Progress.Soon() end
end

function M.OnLogin()
  Prune()
end

-- What buying qty units costs now, walking up the live listing tiers.
-- Returns total, avgUnit, topUnit (the most expensive unit you'd buy), covered
-- (units the seen tiers hold) or nil without live depth. Units beyond the seen
-- tiers are priced at the last tier.
function ns.LiveCost(itemID, qty)
  local l = ns.live[itemID]
  if not (l and l.tiers and time() - l.at < LIVE_HOURS * 3600) or qty <= 0 then return nil end
  local total, left, top, covered = 0, qty, 0, 0
  for _, t in ipairs(l.tiers) do
    local take = math.min(left, t[2])
    total, left, top, covered = total + take * t[1], left - take, t[1], covered + take
    if left == 0 then break end
  end
  if left > 0 then total = total + left * top end
  return total, total / qty, top, covered
end

-------------------------------------------------------------------------------
-- Goldwright's data pack
-------------------------------------------------------------------------------

local gw, gwSide, gwTried
local function Goldwright()
  if gwTried then return gw, gwSide end
  gwTried = true
  local P = ns.Data.priceBand
  if not P.useGoldwright then return nil end
  -- Goldwright knows which pack fits this character (region + ruleset); reuse
  -- its loaded copy so the data is in memory only once.
  local GW = _G.Goldwright
  if type(GW) == "table" and GW.LoadPack then
    local ok, pack = pcall(GW.LoadPack)
    if ok and type(pack) == "table" then
      gw = pack
      local okH, h = pcall(GW.House)
      gwSide = okH and h and h.side or nil
    end
  end
  if not gw and GoldwrightData then gw = GoldwrightData[P.goldwrightKey] end
  if not gw then
    local load = (C_AddOns and C_AddOns.LoadAddOn) or LoadAddOn
    if load then pcall(load, "GoldwrightData_" .. P.goldwrightKey) end
    gw = GoldwrightData and GoldwrightData[P.goldwrightKey] or nil
  end
  if gw and gw.schema ~= 1 then gw = nil end   -- a format we don't know
  gwSide = gwSide or ((UnitFactionGroup and UnitFactionGroup("player") == "Horde") and "H" or "A")
  return gw, gwSide
end

local function B36(s) return (s and s ~= "") and tonumber(s, 36) or nil end
local function Split(s)
  local t = {}
  for v in (s .. ","):gmatch("([^,]*),") do t[#t + 1] = v end
  return t
end

-- Goldwright's daily series as { [utcDay] = price }, plus its item summary.
local function GoldwrightItem(itemID)
  local pack, side = Goldwright()
  if not pack then return nil end
  local out, info = {}, nil
  local h = pack.hist and pack.hist[itemID]
  h = h and h[side]
  if h then
    local first = UtcDay(pack.histFrom)
    for i, v in ipairs(Split(h)) do
      local p = B36(v)
      if p and p > 0 then out[first + i - 1] = p end
    end
  end
  local it = pack.items and pack.items[itemID]
  it = it and it[side]
  if it then
    local f = Split(it)
    -- Sold per day: "proven" sales (stackables bought or swept) rather than
    -- the estimate, which also counts early cancels. Gear never has proven
    -- sales (one item per listing), so a 0 there means "use the estimate".
    local proven, est = B36(f[9]), B36(f[8])
    local spd = (proven and proven > 0) and proven or est
    info = { mv = B36(f[1]), min = B36(f[2]), units = B36(f[3]), baitUnits = B36(f[5]),
             avg7 = B36(f[6]), avg30 = B36(f[7]), proven = proven and proven > 0 or false,
             soldPerDay = spd and spd / 10 or nil }
  end
  return out, info
end

-- Units sold per day on your own house (Goldwright), or nil.
function ns.HouseSoldPerDay(itemID)
  local _, info = GoldwrightItem(itemID)
  return info and info.soldPerDay, info
end

-- Hours of the day (your local time) when an item sells for the most, from
-- Goldwright's last-14-days price by hour. Returns { from, to, premium } when
-- the best 3-hour window beats the day's median by at least 8%, else nil.
local hoursCache = {}
function ns.BestHours(itemID)
  if hoursCache[itemID] ~= nil then return hoursCache[itemID] or nil end
  hoursCache[itemID] = false
  local pack, side = Goldwright()
  local h = pack and pack.hours and pack.hours[itemID]
  h = h and h[side]
  if not h then return nil end
  local fields, prices = Split((h:match("^([^/]*)") or "")), {}
  if #fields < 24 then return nil end
  for i = 1, 24 do prices[i] = B36(fields[i]) end
  local list = {}
  for i = 1, 24 do if prices[i] then list[#list + 1] = prices[i] end end
  if #list < 20 then return nil end
  table.sort(list)
  local median = list[math.floor(#list / 2) + 1]
  local best, bestAt = 0, nil
  for i = 1, 24 do
    local a, b, c = prices[i], prices[i % 24 + 1], prices[(i + 1) % 24 + 1]
    if a and b and c and (a + b + c) / 3 > best then best, bestAt = (a + b + c) / 3, i - 1 end
  end
  if not bestAt or median <= 0 or best < median * 1.08 then return nil end
  -- UTC hour -> local hour.
  local now = time()
  local offset = math.floor((time(date("*t", now)) - time(date("!*t", now))) / 3600 + 0.5)
  local from = (bestAt + offset) % 24
  local r = { from = from, to = (from + 3) % 24, premium = best / median - 1 }
  hoursCache[itemID] = r
  return r
end

function ns.HoursText(r)
  if not r then return nil end
  local function H(x) return (x % 12 == 0 and 12 or x % 12) .. (x < 12 and "am" or "pm") end
  return string.format("%s-%s", H(r.from), H(r.to))
end

-- Market type (PLAN.md AH overlays): deep, thin or near-monopoly, with the tactic.
--   deep       plenty listed and selling: undercut by 1c, post in volume
--   thin       little sells: price to value (normal), don't race down
--   yours      your listings are most of what's up: you set the price
--   normal     otherwise: undercut by a small step
function ns.MarketType(itemID)
  local spd, info = ns.HouseSoldPerDay(itemID)
  if not info then return nil end
  local units = info.units or 0
  local mine = 0
  for _, c in pairs(ns.db.chars) do
    for _, l in ipairs(c.auctions and c.auctions.list or {}) do
      if l.itemID == itemID and l.status ~= 1 then mine = mine + (l.qty or 1) end
    end
  end
  local r = { units = units, spd = spd, mine = mine, supplyDays = (spd and spd > 0) and units / spd or nil }
  if units > 0 and mine >= units * 0.5 then
    r.kind, r.label, r.tactic = "yours", "|cffff8000yours|r", "Your listings are most of the market: set the price near 'sell over' and don't undercut yourself."
  elseif (spd or 0) < 1 or units < 5 then
    r.kind, r.label, r.tactic = "thin", "|cffaaaaaathin|r", "Thin market: few sales. Price to value (around normal) and wait; racing down just loses gold."
  elseif (spd or 0) >= 20 and units >= 20 then
    r.kind, r.label, r.tactic = "deep", "|cff00ccffdeep|r", "Deep market: lots listed and selling. Undercut the lowest by 1c and post in volume."
  else
    r.kind, r.label, r.tactic = "normal", "normal", "Undercut the lowest by a small step; don't go below 'buy under'."
  end
  return r
end

function ns.GoldwrightPack() return Goldwright() end

function ns.GoldwrightStatus()
  local pack = Goldwright()
  if not pack then return nil end
  return { version = pack.version, snapshotAt = pack.snapshotAt, key = pack.key }
end

-------------------------------------------------------------------------------
-- The band
-------------------------------------------------------------------------------

local function Median(list)
  if #list == 0 then return nil end
  local t = {}
  for i, v in ipairs(list) do t[i] = v end
  table.sort(t)
  local m = (#t + 1) / 2
  return (t[math.floor(m)] + t[math.ceil(m)]) / 2
end

local function Percentile(list, q)
  local t = {}
  for i, v in ipairs(list) do t[i] = v end
  table.sort(t)
  local pos = 1 + (#t - 1) * q
  local lo, hi = math.floor(pos), math.ceil(pos)
  return t[lo] + (t[hi] - t[lo]) * (pos - lo)
end

local function Mean(list)
  if #list == 0 then return nil end
  local s = 0
  for _, v in ipairs(list) do s = s + v end
  return s / #list
end

local function TSM(src, itemID) return ns.TSMValue and ns.TSMValue(src, "i:" .. itemID) or nil end

local function Auctionator(itemID)
  local api = _G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1
  if not (api and api.GetAuctionPriceByItemID) then return nil end
  local ok, price = pcall(api.GetAuctionPriceByItemID, "GoblinGuide", itemID)
  if not (ok and type(price) == "number" and price > 0) then return nil end
  local okA, age = pcall(api.GetAuctionAgeByItemID, "GoblinGuide", itemID)
  return price, okA and age or nil
end

local cache = {}
function ns.ClearBandCache() wipe(cache) end

-- Band for one item:
--   cur, curSource       today's price and where it came from
--   normal, normalSource median of the last 14 daily prices (or TSM's average)
--   buyUnder, sellOver   the item's own low and high range (25th / 75th percentile
--                        of 30 days), or normal x 0.85 / x 1.20 with too little history
--   spike                clearly above the range
--   ratio, zone          cur / normal; "buy" | "normal" | "sell" | "spike" | nil (no signal)
--   trend                last 7 days vs the 7 before: "up" | "down" | "flat"
--   days                 { {day, price}, ... } oldest first;  spd  units sold per day
function ns.PriceBand(itemID)
  if cache[itemID] then return cache[itemID] end
  local B = ns.Data.priceBand
  local b = { itemID = itemID }
  cache[itemID] = b

  -- Today's price, freshest source first.
  local live = ns.live[itemID]
  if live and time() - live.at < LIVE_HOURS * 3600 then
    b.cur, b.curSource, b.curAt = live.price, "live AH", live.at
  end
  local aPrice, aAge = Auctionator(itemID)
  if not b.cur and aPrice and aAge == 0 then
    b.cur, b.curSource = aPrice, "Auctionator scan today"
    Record(itemID, aPrice)
  end
  if not b.cur then
    local m, r = TSM("DBMarket", itemID), TSM("DBRecent", itemID)
    local v = (m and r) and math.min(m, r) or m or r
    if v then b.cur, b.curSource = v, "TSM (loaded at login)" end
  end
  local gwDays, gwInfo = GoldwrightItem(itemID)
  if not b.cur and gwInfo and (gwInfo.min or gwInfo.mv) then
    b.cur, b.curSource = gwInfo.min or gwInfo.mv, "Goldwright (daily file)"
  end

  -- Daily series: own log first, Goldwright for days we didn't see.
  local own = Log()[itemID] or {}
  local today = UtcDay()
  local series, sources = {}, {}
  for d = today - 29, today do
    local p = own[d] or (gwDays and gwDays[d])
    if p then
      series[#series + 1] = { d, p }
      sources[own[d] and "own" or "gw"] = true
    end
  end
  b.days = series
  b.historySources = sources
  local last30, last14, last7, prev7 = {}, {}, {}, {}
  for _, e in ipairs(series) do
    local age = today - e[1]
    last30[#last30 + 1] = e[2]
    if age < 14 then last14[#last14 + 1] = e[2] end
    if age < 7 then last7[#last7 + 1] = e[2] elseif age < 14 then prev7[#prev7 + 1] = e[2] end
  end

  if #last14 >= B.minDaysForMedian then
    b.normal, b.normalSource = Median(last14), string.format("median of %d daily prices (last 14 days)", #last14)
  else
    local h = TSM(B.normalSource, itemID) or TSM(B.normalFallback, itemID)
    if h then b.normal, b.normalSource = h, "TSM historical average (since Nov 9, includes launch prices)" end
  end

  if b.normal then
    if #last30 >= B.minDaysForRange then
      b.buyUnder, b.sellOver = Percentile(last30, 0.25), Percentile(last30, 0.75)
      b.rangeSource = string.format("the item's own low and high: 25th and 75th percentile of %d days", #last30)
    else
      b.buyUnder, b.sellOver = b.normal * B.buyBelow, b.normal * B.sellAbove
      b.rangeSource = "too little history for its own range: normal x" .. B.buyBelow .. " and x" .. B.sellAbove
    end
    -- A buy and a later sell must clear the AH cut and deposit (~10%).
    b.buyUnder = math.min(b.buyUnder, b.normal * 0.97)
    b.sellOver = math.max(b.sellOver, b.buyUnder * B.minSpread, b.normal * 1.03)
    b.spike = math.max(b.normal * B.spikeAbove, b.sellOver * 1.15)
  end

  local m7, p7 = Mean(last7), Mean(prev7)
  if m7 and p7 and #last7 >= 3 and #prev7 >= 3 then
    b.trend = m7 > p7 * 1.10 and "up" or m7 < p7 * 0.90 and "down" or "flat"
    b.trendPct = (m7 / p7 - 1) * 100
  end

  b.spd = TSM(ns.Data.liquidity.soldPerDaySource, itemID)
  b.houseSoldPerDay = gwInfo and gwInfo.soldPerDay
  local traded = (b.spd or 0) >= B.minSoldPerDay or (b.houseSoldPerDay or 0) >= B.minHouseSoldPerDay
  if b.cur and b.normal and traded then
    b.ratio = b.cur / b.normal
    if b.cur >= b.spike then b.zone = "spike"
    elseif b.cur >= b.sellOver then b.zone = "sell"
    elseif b.cur <= b.buyUnder then b.zone = "buy"
    else b.zone = "normal" end
  elseif b.cur and b.normal then
    b.ratio = b.cur / b.normal
    b.thin = true
  end
  return b
end

-- Where today's prices come from, for the Market tab and Status.
function ns.PriceSources()
  local liveCount = 0
  for _, l in pairs(ns.live) do if time() - l.at < LIVE_HOURS * 3600 then liveCount = liveCount + 1 end end
  local logged, loggedToday = 0, 0
  local today = UtcDay()
  for _, e in pairs(Log()) do
    logged = logged + 1
    if e[today] then loggedToday = loggedToday + 1 end
  end
  return {
    live = liveCount, logged = logged, loggedToday = loggedToday,
    auctionator = (_G.Auctionator and _G.Auctionator.API and _G.Auctionator.API.v1) and true or false,
    tsm = (type(TSM_API) == "table") and true or false,
    goldwright = ns.GoldwrightStatus(),
  }
end

-------------------------------------------------------------------------------
-- Item tooltips: one line with the range.
-------------------------------------------------------------------------------

local function TooltipLine(tooltip, itemID)
  if not itemID then return end
  local b = ns.PriceBand(itemID)
  if not b.normal then return end
  local money = ns.Money
  tooltip:AddLine(string.format("|cff33ff99Goblin Guide|r  buy < %s   normal %s   sell > %s",
    money(b.buyUnder), money(b.normal), money(b.sellOver)), 0.9, 0.9, 0.9)
  if b.cur then
    tooltip:AddLine(string.format("  now %s  %s%s", money(b.cur), ns.ZoneText(b),
      b.trend and ("  " .. ns.TrendText(b)) or ""), 0.9, 0.9, 0.9)
  end
end

local tooltipHooked = false
function M.HookTooltips()
  if tooltipHooked or not ns.Data.priceBand.tooltip then return end
  tooltipHooked = true
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
      ns.Safe("tooltip", TooltipLine, tooltip, data and data.id)
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
      local _, link = tooltip:GetItem()
      local id = link and tonumber(link:match("item:(%d+)"))
      ns.Safe("tooltip", TooltipLine, tooltip, id)
    end)
  end
end

local baseLogin = M.OnLogin
function M.OnLogin()
  baseLogin()
  M.HookTooltips()
end
