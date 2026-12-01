-- Market timing: is now a time to buy or to sell? Compares today's price with
-- the item's normal price (TSM), and the date with the event calendar. Feeds
-- Today's Plan every day: a countdown tile, a one-line banner, "Hold" for raid
-- items that should wait for raid week, a sell-zone note on posts, and a short
-- watch list of raid mats. Advice only: Scrapper and Peddler never speculate.
local ADDON, ns = ...

local function Money(c) return ns.Money(c) end
local DAY = 86400

local function DayNumber(ymd)
  local y, m, d = ymd:match("^(%d+)-(%d+)-(%d+)$")
  return math.floor(time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }) / DAY)
end
local function TodayNumber()
  local t = date("*t")
  return math.floor(time({ year = t.year, month = t.month, day = t.day, hour = 12 }) / DAY)
end

-- The next event (or one that just happened, within its flood window).
-- Returns event, daysUntil (negative = days since), phase "prep"|"week"|"flood"|nil.
function ns.CalendarNow()
  local C = ns.Data.calendar
  local today = TodayNumber()
  local best, bestDays
  for _, e in ipairs(C.events) do
    local days = DayNumber(e.date) - today
    if days >= -C.floodDays and (not best or math.abs(days) < math.abs(bestDays)) then best, bestDays = e, days end
  end
  if not best then return nil end
  local phase
  if bestDays > C.sellAllBefore and bestDays <= C.prepDays then phase = "prep"
  elseif bestDays >= -2 and bestDays <= C.sellAllBefore then phase = "week"
  elseif bestDays < -2 then phase = "flood" end
  return best, bestDays, phase
end

local ZONE_TEXT = {
  spike = "|cffff8000spiking|r", sell = "|cffffd100sell zone|r",
  normal = "|cffaaaaaain range|r", buy = "|cff00ccffbuy zone|r",
}
function ns.ZoneText(b)
  if not b or not b.zone then return b and b.thin and "|cff777777thin market|r" or "|cff777777no signal|r" end
  return string.format("%s %.1fx", ZONE_TEXT[b.zone], b.ratio)
end

function ns.TrendText(b)
  if not b.trend then return "" end
  local arrow = ({ up = "|cff00ff00up|r", down = "|cffff5555down|r", flat = "|cffaaaaaaflat|r" })[b.trend]
  return string.format("%s %+.0f%%", arrow, b.trendPct or 0)
end

local function BandLine(b)
  if not b.zone then return b.thin and "Too few sales to judge its price." or "Not enough price data." end
  return string.format("Now %s vs a normal %s (%.1fx: %s). Buy under %s, sell over %s.", Money(b.cur), Money(b.normal),
    b.ratio, ({ spike = "a spike", sell = "a sell zone", normal = "normal", buy = "a buy zone" })[b.zone],
    Money(b.buyUnder), Money(b.sellOver))
end
ns.BandLine = BandLine

-- Should an owned item wait instead of being posted today? Only raid items in
-- the run-up, and only while their price is not already high.
function ns.HoldReason(itemID, link)
  local tag = ns.Data.raidDemand[itemID]
  if not tag then return nil end
  local e, days, phase = ns.CalendarNow()
  if phase ~= "prep" then return nil end
  local b = ns.PriceBand(itemID)
  if b.zone == "sell" or b.zone == "spike" then return nil end
  return string.format("%s. %s Raid demand usually peaks in the last days before %s (%s, in %d days): "
    .. "Goblin Guide will put it back in the plan %d day%s before.", tag, BandLine(b), e.name, e.date, days,
    ns.Data.calendar.sellAllBefore, ns.Data.calendar.sellAllBefore == 1 and "" or "s")
end

-- A note added to a post step's "why" about the timing.
function ns.PostTimingNote(itemID, link)
  local b = ns.PriceBand(itemID)
  local _, days, phase = ns.CalendarNow()
  if b.zone == "spike" or b.zone == "sell" then
    local raid = ns.Data.raidDemand[itemID]
    return "|cffffd100Good time to sell:|r " .. BandLine(b)
      .. (raid and phase == "prep" and " Raid run-up demand is already priced in; take it." or "")
  elseif ns.Data.raidDemand[itemID] and phase == "week" then
    return "|cffffd100Raid week:|r demand peaks now. " .. BandLine(b)
  elseif ns.Data.raidDemand[itemID] and phase == "flood" then
    return "|cffffd100After raid launch:|r farmed mats usually flood in and prices slide. Sell rather than wait. " .. BandLine(b)
  elseif b.zone == "buy" then
    return "Below its normal price (" .. string.format("%.1fx", b.ratio) .. "), but it isn't expected to rise soon."
  end
end

-- Adds the countdown tile, banner, and the raid-mat watch list (info rows).
function ns.MarketTiming(plan, holdings)
  ns.ClearBandCache()
  local e, days, phase = ns.CalendarNow()
  if not e then return end
  local C = ns.Data.calendar
  local when = days > 1 and (days .. " days") or days == 1 and "tomorrow" or days == 0 and "today"
    or (-days .. " days ago")
  local phaseText = ({
    prep = "Run-up: raid mats climb. Sell what's already spiking; hold the rest for the last days.",
    week = "Raid week: sell raid consumables and mats you hold now.",
    flood = "After launch: farmed mats usually flood the AH and prices slide. Sell, don't stock up; watch for buy zones.",
  })[phase] or "Raid timing doesn't affect today's plan yet."
  plan.eventTile = { e.name, when, { e.name .. " (" .. e.date .. ")", e.detail, phaseText,
    "Dates live in Data/Calendar.lua." } }

  -- Watch list: raid items with a clear signal, strongest first.
  local watch = {}
  for itemID, tag in pairs(ns.Data.raidDemand) do
    local b = ns.PriceBand(itemID)
    if b.zone and b.zone ~= "normal" then watch[#watch + 1] = { id = itemID, tag = tag, b = b } end
  end
  table.sort(watch, function(a, b) return a.b.ratio > b.b.ratio end)
  local up, down = 0, 0
  for _, w in ipairs(watch) do
    if w.b.zone == "buy" then down = down + 1 else up = up + 1 end
  end
  local speculate = plan.tier.speculation
  if phase then
    local advice
    if up > 0 and (phase == "prep" or phase == "week") then
      advice = string.format("%s %s: %d raid items are above normal. Sell into it; %s.", e.name, when, up,
        speculate and "buy only in buy zones, within your speculation limit"
          or "don't buy raid mats now (your tier doesn't speculate, and they tend to fall after launch)")
    elseif phase == "flood" then
      advice = string.format("%s %s: watch for buy zones as farmed mats flood in.", e.name, when)
    else
      advice = string.format("%s %s. %s", e.name, when, phaseText)
    end
    plan.banner = "|cffffd100" .. advice .. "|r"
  end

  local shown = 0
  for _, w in ipairs(watch) do
    if shown >= 5 then break end
    shown = shown + 1
    local held = holdings and holdings[w.id] and holdings[w.id].count or 0
    local verb = (w.b.zone == "buy") and (speculate and "Buy zone" or "Below normal")
      or (held > 0 and "Sell yours" or "Don't buy")
    plan.steps[#plan.steps + 1] = {
      section = "Timing", id = "watch:" .. w.id, info = true, itemID = w.id, gold = 0, minutes = 0,
      text = string.format("%s: %s  %s%s", verb, ns.ItemLabel(w.id), ns.ZoneText(w.b),
        held > 0 and ("  |cffaaaaaa(you hold " .. held .. ")|r") or ""),
      why = { w.tag, BandLine(w.b),
        "Normal: " .. (w.b.normalSource or "?") .. ". Range: " .. (w.b.rangeSource or "?") .. ".",
        held > 0 and "You hold some: the Post section prices them; sell while it's high." or
          "Information only: Goblin Guide doesn't suggest buying raid mats at your wallet tier." },
    }
  end
end

-------------------------------------------------------------------------------
-- Market tab: price ranges for what you hold and for raid items.
-------------------------------------------------------------------------------

local function DayLabel(d) return date("!%b %d", d * DAY) end

local function RowWhy(b, tag)
  local why = { tag or "Price range" }
  why[#why + 1] = BandLine(b)
  if b.cur then why[#why + 1] = "Now: " .. Money(b.cur) .. " (" .. (b.curSource or "?") .. ")." end
  if b.normal then why[#why + 1] = "Normal: " .. (b.normalSource or "?") .. "." end
  if b.rangeSource then why[#why + 1] = "Range: " .. b.rangeSource .. "." end
  if b.trend then why[#why + 1] = "Trend: last 7 days vs the 7 before, " .. ns.TrendText(b) .. "." end
  if #(b.days or {}) > 0 then
    local parts = {}
    for i = math.max(1, #b.days - 6), #b.days do
      parts[#parts + 1] = DayLabel(b.days[i][1]) .. " " .. Money(b.days[i][2])
    end
    why[#why + 1] = "Recent days: " .. table.concat(parts, ", ")
  end
  local sold = {}
  if b.spd then sold[#sold + 1] = b.spd .. "/day across the region (TSM)" end
  if b.houseSoldPerDay then sold[#sold + 1] = string.format("%.1f/day on your house (Goldwright)", b.houseSoldPerDay) end
  if #sold > 0 then why[#why + 1] = "Sells " .. table.concat(sold, ", ") .. "." end
  local how = ns.PostHowNote and ns.PostHowNote(b.itemID)
  if how then why[#why + 1] = how end
  return why
end

local FILTERS = { sell = { sell = true, spike = true }, buy = { buy = true }, raid = "raid", mine = "mine" }

ns.UI.RegisterTab({
  key = "market", title = "Market", order = 3.5,
  columns = { { "Item", 180 }, { "Now", 64, "RIGHT" }, { "Normal", 64, "RIGHT" }, { "Buy under", 64, "RIGHT" },
              { "Sell over", 64, "RIGHT" }, { "Zone", 100 }, { "Trend", 64 }, { "Market", 58 }, { "Held", 44, "RIGHT" } },
  build = function(filter)
    ns.ClearBandCache()
    local holdings = ns.Holdings() or {}
    local rows, seen = {}, {}
    local function Add(itemID, link, kind)
      if seen[itemID] then return end
      local b = ns.PriceBand(itemID)
      if not b.normal then return end
      seen[itemID] = true
      local h = holdings[itemID]
      rows[#rows + 1] = { id = itemID, link = link, b = b, kind = kind, held = h and h.count or 0,
                          market = ns.MarketType and ns.MarketType(itemID) }
    end
    for itemID, h in pairs(holdings) do
      if h.count > 0 and (h.quality or 1) > 0 then Add(itemID, h.link, "mine") end
    end
    for itemID in pairs(ns.Data.raidDemand) do Add(itemID, nil, "raid") end

    local count = { sell = 0, buy = 0, raid = 0, mine = 0 }
    for _, r in ipairs(rows) do
      if r.b.zone == "sell" or r.b.zone == "spike" then count.sell = count.sell + 1 end
      if r.b.zone == "buy" then count.buy = count.buy + 1 end
      if ns.Data.raidDemand[r.id] then count.raid = count.raid + 1 end
      if r.held > 0 then count.mine = count.mine + 1 end
    end
    local src = ns.PriceSources()
    local gwText = src.goldwright and string.format("Goldwright pack %s (%s)", src.goldwright.version or "?",
      src.goldwright.snapshotAt and date("%b %d %H:%M", src.goldwright.snapshotAt) or "?") or "Goldwright: not loaded"
    local head = { tiles = {
      { "Sources", string.format("%d live", src.live), { "Where prices come from",
          string.format("Live AH: %d items seen in the last 3 h (updates as you browse; no /reload).", src.live),
          "Auctionator: " .. (src.auctionator and "its latest scan, live after each scan" or "not loaded"),
          gwText .. ": 30 days of daily prices (a daily file: newer data on /reload).",
          "TSM: " .. (src.tsm and "averages from the desktop app (read at login or /reload)" or "not loaded"),
          string.format("Own log: %d items, %d priced today. It fills in as you visit the AH.", src.logged, src.loggedToday) } },
      { "Sell zone", "|cffffd100" .. count.sell .. "|r", { "Sell zone", "Now above the item's usual high (or spiking)." }, "sell" },
      { "Buy zone", "|cff00ccff" .. count.buy .. "|r", { "Buy zone", "Now below the item's usual low." }, "buy" },
      { "Raid items", tostring(count.raid), { "Raid items", "Mats and consumables raid week moves." }, "raid" },
      { "Yours", tostring(count.mine), { "Yours", "Items in your bags, banks and mail." }, "mine" },
    }, note = "Hover a row for the sources and recent daily prices. Click to see it in the auction house." }

    local out = {}
    local function Section(title, pick)
      local list = {}
      for _, r in ipairs(rows) do
        local f = FILTERS[filter]
        local ok = not filter or (type(f) == "table" and f[r.b.zone]) or (filter == "raid" and ns.Data.raidDemand[r.id])
          or (filter == "mine" and r.held > 0)
        if ok and pick(r) then list[#list + 1] = r end
      end
      table.sort(list, function(a, c) return (a.b.ratio or 0) > (c.b.ratio or 0) end)
      if #list == 0 then return end
      out[#out + 1] = { header = title }
      for _, r in ipairs(list) do
        local b = r.b
        out[#out + 1] = {
          cells = { ns.ItemLabel(r.id, r.link), b.cur and Money(b.cur) or "", Money(b.normal), Money(b.buyUnder),
                    Money(b.sellOver), ns.ZoneText(b), ns.TrendText(b), r.market and r.market.label or "",
                    r.held > 0 and r.held or "" },
          itemID = r.id, why = RowWhy(b, ns.Data.raidDemand[r.id]),
          onClick = function() ns.ShowInAH(r.id) end, clickHint = "Click to see it in the auction house.",
        }
      end
    end
    Section("Yours", function(r) return r.held > 0 end)
    Section("Raid items", function(r) return r.held == 0 and ns.Data.raidDemand[r.id] end)
    if #out == 0 then out[1] = { header = "Nothing here yet." } end
    return head, out
  end,
})
