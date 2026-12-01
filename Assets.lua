-- Assets: what every character owns and what it's worth, split into liquid
-- and not. Items come from Syndicator (bags, bank, mail, equipped and your
-- own auctions, for all characters); prices from TSM, Auctionator as fallback.
--
-- Buckets:
--   gold      gold on hand
--   sellable  tradeable, priced, sells fast enough (region sold/day)
--   slow      tradeable and priced, but rarely sells: counted, not liquid
--   vendor    soulbound, unpriced, or worth more to a vendor than on the AH
--   onAH      your active auctions, valued like inventory
--   equipped  shown, not counted
local ADDON, ns = ...

local M = {}
ns.modules.Assets = M

-- Forever runs the modern client: Syndicator keeps the bank under bankTabs
-- (verified 2026-11-30); "bank" stays for older layouts.
local SECTIONS = { "bags", "bank", "bankTabs", "mail", "auctions", "equipped" }

-------------------------------------------------------------------------------
-- Prices
-------------------------------------------------------------------------------

local Price = function(itemID, link) return ns.ItemPrice(itemID, link) end

-------------------------------------------------------------------------------
-- Walking Syndicator's data
-------------------------------------------------------------------------------

-- Calls fn(item) for every item record under t (Syndicator nests bags > slots).
local function EachItem(t, fn, depth)
  depth = depth or 0
  for _, v in pairs(t) do
    if type(v) == "table" then
      if v.itemID then fn(v) elseif depth < 3 then EachItem(v, fn, depth + 1) end
    end
  end
end

local function Classify(item, section)
  if section == "bankTabs" then section = "bank" end
  local count = item.itemCount or 1
  local p = Price(item.itemID, item.itemLink)
  local L = ns.Data.liquidity
  if section == "equipped" then return "equipped", count * (p.net or p.vendor or 0), p end
  if item.isBound or not p.net or p.net <= (p.vendor or 0) then
    return "vendor", count * (p.vendor or 0), p
  end
  local value = count * p.net
  if section == "auctions" then return "onAH", value, p end
  if (p.spd or 0) >= L.fastSoldPerDay then return "sellable", value, p end
  return "slow", value, p
end

local BUCKETS = { "gold", "sellable", "slow", "vendor", "onAH", "equipped" }
local COUNTED = { gold = true, sellable = true, slow = true, vendor = true, onAH = true }

-- Builds the account picture. Returns { chars = {...}, total = {...}, items = {...} }.
local function Compute()
  ns.ClearPriceCache()
  local api = Syndicator and Syndicator.API
  if not (api and api.GetAllCharacters and api.GetByCharacterFullName) then
    return nil, "Syndicator isn't loaded."
  end
  local result = { chars = {}, total = {}, items = {} }
  for _, b in ipairs(BUCKETS) do result.total[b] = 0 end
  local byItem = {}   -- "bucket:itemID" -> aggregated line for the top-items list

  for _, fullName in ipairs(api.GetAllCharacters()) do
    local data = api.GetByCharacterFullName(fullName)
    if data and not (data.details and data.details.hidden) then
      local c = { name = fullName, sections = {} }
      for _, b in ipairs(BUCKETS) do c[b] = 0 end
      c.gold = data.money or 0
      for _, section in ipairs(SECTIONS) do
        local n = 0
        if type(data[section]) == "table" then
          EachItem(data[section], function(item)
            n = n + 1
            local bucket, value, p = Classify(item, section)
            c[bucket] = c[bucket] + value
            local k = bucket .. ":" .. item.itemID
            local line = byItem[k]
            if not line then
              line = { itemID = item.itemID, link = item.itemLink, bucket = bucket, count = 0, value = 0,
                       spd = p.spd, unit = p.net or p.vendor, holders = {} }
              byItem[k] = line
            end
            line.count = line.count + (item.itemCount or 1)
            line.value = line.value + value
            local short = fullName:match("^[^%s%-]+")
            line.holders[short] = (line.holders[short] or 0) + (item.itemCount or 1)
          end)
        end
        local name = section == "bankTabs" and "bank" or section
        c.sections[name] = (c.sections[name] or 0) + n
      end
      c.worth = 0
      for b in pairs(COUNTED) do c.worth = c.worth + c[b] end
      for _, b in ipairs(BUCKETS) do result.total[b] = result.total[b] + c[b] end
      result.chars[#result.chars + 1] = c
    end
  end
  result.total.worth = 0
  for b in pairs(COUNTED) do result.total.worth = result.total.worth + result.total[b] end
  result.total.liquid = result.total.gold + result.total.sellable
  for _, line in pairs(byItem) do result.items[#result.items + 1] = line end
  table.sort(result.items, function(a, b) return a.value > b.value end)
  table.sort(result.chars, function(a, b) return a.worth > b.worth end)
  return result
end
ns.ComputeAssets = Compute

-- What the account holds that could be used or sold: bags, bank and mail of
-- every character (not equipped, not on the AH).
--   [itemID] = { count, bound, link, quality, holders = { [shortName] = count } }
-- Also returns mail[shortName] = item count (Collect step) and listed[itemID] =
-- units you already have up on the AH (they use up the sell-through too).
function ns.Holdings()
  local api = Syndicator and Syndicator.API
  if not (api and api.GetAllCharacters and api.GetByCharacterFullName) then return nil end
  local items, mail, listed = {}, {}, {}
  for _, fullName in ipairs(api.GetAllCharacters()) do
    local data = api.GetByCharacterFullName(fullName)
    if data then
      local short = (data.details and data.details.character or fullName):match("^[^%s%-]+")
      if type(data.auctions) == "table" then
        EachItem(data.auctions, function(item)
          listed[item.itemID] = (listed[item.itemID] or 0) + (item.itemCount or 1)
        end)
      end
      for _, section in ipairs({ "bags", "bank", "bankTabs", "mail" }) do
        if type(data[section]) == "table" then
          EachItem(data[section], function(item)
            local n = item.itemCount or 1
            if section == "mail" then mail[short] = (mail[short] or 0) + n end
            local h = items[item.itemID]
            if not h then
              h = { count = 0, bound = 0, link = item.itemLink, quality = item.quality, holders = {} }
              items[item.itemID] = h
            end
            if item.isBound then
              h.bound = h.bound + n
            else
              h.count = h.count + n
              h.holders[short] = (h.holders[short] or 0) + n
            end
          end)
        end
      end
    end
  end
  return items, mail, listed
end

-------------------------------------------------------------------------------
-- /gg assets
-------------------------------------------------------------------------------

local LABEL = { gold = "gold", sellable = "sellable", slow = "slow", vendor = "vendor", onAH = "on AH", equipped = "equipped" }

ns.chat.assets = function(arg)
  local r, err = Compute()
  if not r then ns.Print(err) return end
  local t, money = r.total, ns.Money
  ns.Print(string.format("net worth %s.  Liquid %s (gold %s + sellable %s).",
    money(t.worth), money(t.liquid), money(t.gold), money(t.sellable)))
  print(string.format("  Also: on AH %s, slow sellers %s, vendor value %s.  Equipped %s (not counted).",
    money(t.onAH), money(t.slow), money(t.vendor), money(t.equipped)))
  if ns.AuctionSummary then
    local a = ns.AuctionSummary()
    if a.listings > 0 or a.soldPending > 0 then
      print(string.format("  Your asking prices: %s after the cut for %d listings (/gg auctions).  Sold, gold in mail: %s.",
        money(a.asking), a.listings, money(a.soldPending)))
    end
  end
  for _, c in ipairs(r.chars) do
    local s = c.sections
    print(string.format("  %s: %s  (gold %s, sellable %s, slow %s, vendor %s, on AH %s)  |cffaaaaaabags %d, bank %d, mail %d, auctions %d|r",
      c.name, money(c.worth), money(c.gold), money(c.sellable), money(c.slow), money(c.vendor), money(c.onAH),
      s.bags or 0, s.bank or 0, s.mail or 0, s.auctions or 0))
  end
  local bankless = {}
  for _, c in ipairs(r.chars) do if (c.sections.bank or 0) == 0 then bankless[#bankless + 1] = c.name:match("^[^%s%-]+") end end
  if #bankless > 0 then
    print("  |cffffd100No bank items recorded for " .. table.concat(bankless, ", ") ..
      ". Syndicator records a bank when it's opened: visit the bank once on each.|r")
  end
  local shown = 0
  local limit = tonumber(arg) or 10
  print("  Most valuable (not equipped):")
  for _, line in ipairs(r.items) do
    if line.bucket ~= "equipped" and line.value > 0 then
      local holders = {}
      for h in pairs(line.holders) do holders[#holders + 1] = h end
      table.sort(holders)
      print(string.format("    %s x%d  %s  [%s]%s  |cffaaaaaa%s|r", line.link or ("item " .. line.itemID), line.count,
        money(line.value), LABEL[line.bucket],
        line.spd and string.format(" %d/day region", line.spd) or "", table.concat(holders, ", ")))
      shown = shown + 1
      if shown >= limit then break end
    end
  end
end

-------------------------------------------------------------------------------
-- Assets tab
-------------------------------------------------------------------------------

local KIND = { sellable = "|cff00ff00sellable|r", slow = "|cffffd100slow|r", vendor = "|cffaaaaaavendor|r", onAH = "on AH" }
local FILTER_TITLE = { sellable = "Sellable: items that sell fast", onAH = "Listed on the AH",
                       slow = "Slow sellers", vendor = "Vendor value" }

local function ItemRow(line, count, value)
  local holders = {}
  for h, n in pairs(line.holders) do holders[#holders + 1] = h .. (n ~= line.count and (" " .. n) or "") end
  table.sort(holders)
  return {
    cells = { ns.ItemLabel(line.itemID, line.link), count, ns.Money(value), KIND[line.bucket],
              line.spd and tostring(line.spd) or "|cffaaaaaa-|r", table.concat(holders, ", ") },
    itemID = line.itemID,
    why = { string.format("%d held, %s each by Goblin Guide's conservative value.", line.count,
      ns.Money(line.value / math.max(line.count, 1))),
      line.spd and string.format("Sells ~%d a day across all US Forever houses.", line.spd) or "No TSM sales data." },
  }
end

ns.UI.RegisterTab({
  key = "assets", title = "Assets", order = 2,
  columns = { { "Character / item", 250 }, { "Qty", 50, "RIGHT" }, { "Value", 90, "RIGHT" },
              { "Kind", 80 }, { "Sells/day", 75, "RIGHT" }, { "Held by", 210 } },
  build = function(filter)
    local r, err = Compute()
    if not r then return "|cffff5555" .. tostring(err) .. "|r", {} end
    local t, money = r.total, ns.Money
    local head = { tiles = {
      { "Net worth", money(t.worth), { "Net worth", "Gold, sellable and slow items, vendor value and your listings.",
          "Equipped gear (" .. money(t.equipped) .. ") isn't counted." } },
      { "Liquid", "|cff00ff00" .. money(t.liquid) .. "|r", { "Liquid", "Gold on hand " .. money(t.gold),
          "Items that sell fast " .. money(t.sellable) }, "sellable" },
      { "On the AH", money(t.onAH), nil, "onAH" },
      { "Slow sellers", money(t.slow), nil, "slow" },
      { "Vendor value", money(t.vendor), nil, "vendor" },
    }, note = "Click a tile to filter, a character to see what they hold." }
    local out = {}
    if not filter then
      out[#out + 1] = { header = "Characters" }
      for _, c in ipairs(r.chars) do
        local s = c.sections
        local short = c.name:match("^[^%s%-]+")
        out[#out + 1] = {
          cells = { c.name:match("^[^%-]+"), "", money(c.worth), "", "", string.format("liquid %s", money(c.gold + c.sellable)) },
          why = { short,
            "Gold " .. money(c.gold), "Sellable " .. money(c.sellable), "Slow sellers " .. money(c.slow),
            "Vendor value " .. money(c.vendor), "On the AH " .. money(c.onAH), "Equipped (not counted) " .. money(c.equipped),
            string.format("Recorded: bags %d, bank %d, mail %d, auctions %d", s.bags or 0, s.bank or 0, s.mail or 0, s.auctions or 0),
            (s.bank or 0) == 0 and "No bank items recorded: Syndicator records a bank when it's opened." or nil },
          detail = {
            title = short .. "'s items",
            columns = { { "Item", 250 }, { "Qty", 50, "RIGHT" }, { "Value", 90, "RIGHT" }, { "Kind", 80 },
                        { "Sells/day", 75, "RIGHT" }, { "Also held by", 210 } },
            build = function(kind)
              local lines2 = {}
              for _, line in ipairs(r.items) do
                local n = line.holders[short]
                if n and n > 0 and line.bucket ~= "equipped" and line.value > 0 and (not kind or line.bucket == kind) then
                  local row = ItemRow(line, n, line.value * n / math.max(line.count, 1))
                  local others = {}
                  for h, k in pairs(line.holders) do if h ~= short then others[#others + 1] = h .. " " .. k end end
                  table.sort(others)
                  row.cells[6] = table.concat(others, ", ")
                  lines2[#lines2 + 1] = row
                end
              end
              return { tiles = { { "Worth", money(c.worth) }, { "Gold", money(c.gold) },
                { "Sellable", money(c.sellable), nil, "sellable" }, { "On the AH", money(c.onAH), nil, "onAH" },
                { "Slow", money(c.slow), nil, "slow" }, { "Vendor", money(c.vendor), nil, "vendor" } },
                note = "Click a kind to filter." }, lines2
            end,
          },
        }
      end
    end
    out[#out + 1] = { header = filter and FILTER_TITLE[filter] or "Most valuable (not equipped)" }
    for _, line in ipairs(r.items) do
      if line.bucket ~= "equipped" and line.value > 0 and (not filter or line.bucket == filter) then
        out[#out + 1] = ItemRow(line, line.count, line.value)
      end
    end
    return head, out
  end,
})
