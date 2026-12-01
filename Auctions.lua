-- Your own auctions, with the prices you're asking. The game reports them when
-- the AH's Auctions tab is opened (OWNED_AUCTIONS_UPDATED); Goblin Guide only
-- listens, it never queries or cancels.
--
-- buyoutAmount is per unit for stackables (Auctionator compares it straight to
-- commodity unit prices) and per item otherwise, so unit = buyoutAmount.
--
-- /gg auctions compares each listing with TSM's hourly realm data:
--   cheapest      your price is at or below the lowest listing TSM saw
--   undercut      someone listed lower (TSM's lowest is below yours)
--   high          more than 25% above market value: may not sell
-- TSM is hourly, so for a live check use Auctionator's Cancelling tab.
local ADDON, ns = ...

local M = { events = { OWNED_AUCTIONS_UPDATED = true, AUCTION_HOUSE_SHOW = true } }
ns.modules.Auctions = M

local HIGH = 1.25   -- "high" when asking more than this times market value

local function Save()
  local api = C_AuctionHouse
  if not (api and api.GetNumOwnedAuctions and api.GetOwnedAuctionInfo) then return end
  local list = {}
  for i = 1, api.GetNumOwnedAuctions() or 0 do
    local a = api.GetOwnedAuctionInfo(i)
    if a and a.itemKey then
      list[#list + 1] = {
        itemID = a.itemKey.itemID, link = a.itemLink, qty = a.quantity or 1,
        unit = a.buyoutAmount, bid = a.bidAmount, status = a.status,   -- status 1 = sold
        endsAt = a.timeLeftSeconds and (time() + a.timeLeftSeconds) or nil,
      }
    end
  end
  ns.Char().auctions = { time = time(), list = list }
end

-- Open an item in the auction house's Buy view, so your listing shows among
-- everyone else's. Addons can't open the AH themselves (only talking to an
-- auctioneer does), so when it's closed the item waits until it opens.
local pendingItem

local function Search(itemID)
  local name = ns.ItemLabel(itemID)
  local ok = pcall(AuctionHouseFrame.SelectBrowseResult, AuctionHouseFrame, {
    itemKey = C_AuctionHouse.MakeItemKey(itemID), minPrice = 0, totalQuantity = 0, containsOwnerItem = true,
  })
  if not ok and AuctionHouseFrame.SearchBar then
    -- Fallback: type the name into the AH search box.
    local plain = name:match("%[(.-)%]") or name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    ok = pcall(function()
      AuctionHouseFrame.SearchBar:SetSearchText(plain)
      AuctionHouseFrame.SearchBar:StartSearch()
    end)
  end
  if not ok then ns.Print("Couldn't open " .. name .. " in the auction house; search for it by name.") end
end

function ns.ShowInAH(itemID)
  if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
    Search(itemID)
  else
    pendingItem = itemID
    ns.Print("Talk to an auctioneer: Goblin Guide will open " .. ns.ItemLabel(itemID) .. " when the auction house opens.")
  end
end

function M.OnEvent(event)
  if event == "OWNED_AUCTIONS_UPDATED" then
    Save()
  elseif event == "AUCTION_HOUSE_SHOW" and pendingItem then
    local id = pendingItem
    pendingItem = nil
    C_Timer.After(0.5, function() ns.Safe("open in AH", Search, id) end)   -- let the AH frame finish opening
  end
end

local function TSM(source, itemID, link)
  local api = TSM_API
  if type(api) ~= "table" or not api.GetCustomPriceValue then return nil end
  local key = "i:" .. itemID
  if link and api.ToItemString then
    local ok, s = pcall(api.ToItemString, link)
    if ok and s then key = s end
  end
  local ok, v = pcall(api.GetCustomPriceValue, source, key)
  return ok and type(v) == "number" and v > 0 and v or nil
end

-- Summary of every character's saved listings, used by /gg auctions and /gg assets.
function ns.AuctionSummary()
  local cut = ns.Data.liquidity.ahCut
  local out = { chars = {}, asking = 0, soldPending = 0, listings = 0 }
  for key, c in pairs(ns.db.chars) do
    local a = c.auctions
    if a and a.list and #a.list > 0 then
      local entry = { key = key, time = a.time, lines = {} }
      local short = key:match("^[^%-]+")
      local posted = ns.db.lastPost and ns.db.lastPost[short] or {}
      for _, l in ipairs(a.list) do
        -- Active listings report a per-unit price; sold ones (status 1) report
        -- the whole listing's total (seen 2026-12-01: 300 Rockshard Pellets
        -- "1g 44s" = 48c each; 2 Scrolls of Intellect IV "11s 76c" = the 5s 88c
        -- each the sale mail paid).
        local total = l.unit and (l.status == 1 and l.unit or l.unit * l.qty)
        local net = total and math.floor(total * (1 - cut)) or 0
        local line = { l = l, net = net, each = total and total / math.max(l.qty or 1, 1) }
        if l.status == 1 then
          line.state = "sold"
          out.soldPending = out.soldPending + net
        else
          out.listings = out.listings + 1
          out.asking = out.asking + net
          local low = TSM("DBMinBuyout", l.itemID, l.link)
          local live = ns.live and ns.live[l.itemID]
          if live and time() - live.at < 3 * 3600 then low = live.price; line.lowLive = true end
          local market = TSM("DBMarket", l.itemID, l.link)
          line.low, line.market = low, market
          line.spd = TSM("DBRegionSoldPerDay", l.itemID, l.link)
          local fresh = line.lowLive and ns.live[l.itemID].at or ns.loginTime or math.huge
          if l.unit and low and low < l.unit and (posted[l.itemID] or 0) >= fresh then
            -- Posted since TSM's data was loaded: you saw the live price, TSM didn't.
            line.state = "reposted"
          elseif l.unit and low and low < l.unit then
            line.state = "undercut"
          elseif l.unit and market and l.unit > market * HIGH then
            line.state = "high"
          elseif l.unit and low then
            line.state = "cheapest"
          else
            line.state = "unknown"
          end
        end
        entry.lines[#entry.lines + 1] = line
      end
      out.chars[#out.chars + 1] = entry
    end
  end
  return out
end

local STATE = {
  sold = "|cff00ff00sold, gold in mail|r",
  cheapest = "|cff00ff00cheapest|r",
  undercut = "|cffff5555undercut|r",
  reposted = "|cff00ff00reposted|r",
  high = "|cffffd100high|r",
  unknown = "|cffaaaaaano TSM price|r",
}

local function Left(endsAt)
  if not endsAt then return "" end
  local s = endsAt - time()
  if s <= 0 then return " expired" end
  return string.format(" %dh left", math.ceil(s / 3600))
end

ns.chat.auctions = function()
  local s = ns.AuctionSummary()
  local money = ns.Money
  if #s.chars == 0 then
    ns.Print("no listings recorded yet. Open the AH's Auctions tab on each character once.")
    return
  end
  ns.Print(string.format("%d listings, %s after the cut if they all sell.  Sold, gold waiting in mail: %s.",
    s.listings, money(s.asking), money(s.soldPending)))
  for _, e in ipairs(s.chars) do
    print(string.format("  %s  |cffaaaaaa(seen %s)|r", e.key, date("%m-%d %H:%M", e.time)))
    for _, line in ipairs(e.lines) do
      local l = line.l
      local vs = ""
      if line.state ~= "sold" then
        local bits = {}
        if line.low then bits[#bits + 1] = "lowest " .. money(line.low) end
        if line.market then bits[#bits + 1] = "market " .. money(line.market) end
        if line.spd then bits[#bits + 1] = line.spd .. "/day region" end
        if #bits > 0 then vs = "  |cffaaaaaa" .. table.concat(bits, ", ") .. "|r" end
      end
      print(string.format("    %s x%d @ %s  %s%s%s", l.link or ("item " .. l.itemID), l.qty,
        l.unit and money(l.unit) or "?", STATE[line.state], line.state == "sold" and "" or Left(l.endsAt), vs))
    end
  end
  print("  TSM prices are hourly; Auctionator's Cancelling tab checks live and cancels undercut listings.")
end

-------------------------------------------------------------------------------
-- Auctions tab
-------------------------------------------------------------------------------

local FILTER_TITLE = { undercut = "Undercut", high = "Priced high", sold = "Sold, gold in mail", cheapest = "Cheapest" }

ns.UI.RegisterTab({
  key = "auctions", title = "Auctions", order = 3,
  columns = { { "Item", 250 }, { "Qty", 50, "RIGHT" }, { "Your price", 90, "RIGHT" }, { "Status", 110 },
              { "Lowest", 85, "RIGHT" }, { "Market", 85, "RIGHT" }, { "Left", 50, "RIGHT" } },
  build = function(filter)
    local s = ns.AuctionSummary()
    local money = ns.Money
    if #s.chars == 0 then
      return "No listings recorded yet. Open the AH's Auctions tab once on each character.", {}
    end
    local count = { undercut = 0, high = 0, sold = 0, cheapest = 0, reposted = 0 }
    for _, e in ipairs(s.chars) do
      for _, line in ipairs(e.lines) do count[line.state] = (count[line.state] or 0) + 1 end
    end
    local head = { tiles = {
      { "Listings", tostring(s.listings) },
      { "If they all sell", money(s.asking), { "If they all sell", "What you'd receive after the 5% cut." } },
      { "Cheapest", "|cff00ff00" .. (count.cheapest + count.reposted) .. "|r", { "Cheapest", "Nobody is listed below you.",
          count.reposted > 0 and (count.reposted .. " reposted since login: TSM's lowest price is older than your repost.") or nil }, "cheapest" },
      { "Undercut", (count.undercut > 0 and "|cffff5555" or "|cff00ff00") .. count.undercut .. "|r", nil, "undercut" },
      { "Priced high", (count.high > 0 and "|cffffd100" or "") .. count.high .. (count.high > 0 and "|r" or ""),
        { "Priced high", "More than 25% above TSM's market value: may not sell." }, "high" },
      { "Sold, in mail", money(s.soldPending), nil, "sold" },
    }, note = "Click a listing to see it in the auction house. Prices are TSM's hourly data; Auctionator's Cancelling tab checks live." }
    local out = {}
    for _, e in ipairs(s.chars) do
      local section = {}
      for _, line in ipairs(e.lines) do
        if not filter or line.state == filter or (filter == "cheapest" and line.state == "reposted") then
          local l = line.l
          section[#section + 1] = {
            cells = { ns.ItemLabel(l.itemID, l.link), l.qty, line.each and money(line.each) or "?", STATE[line.state],
                      line.low and money(line.low) or "", line.market and money(line.market) or "",
                      line.state == "sold" and "" or (Left(l.endsAt):gsub(" left", ""):gsub("^ ", "")) },
            itemID = l.itemID,
            onClick = function() ns.ShowInAH(l.itemID) end,
            clickHint = "Click to see it in the auction house.",
            why = { string.format("You receive %s after the cut if it sells.", money(line.net)),
                    line.spd and string.format("Sells ~%d a day across all US Forever houses.", line.spd) or nil,
                    line.state == "undercut" and "Someone is cheaper (TSM, hourly). Auctionator's Cancelling tab checks live and cancels." or nil,
                    line.state == "reposted" and "You reposted this after TSM's data loaded, so its 'lowest' is out of date. /reload picks up newer TSM data." or nil },
          }
        end
      end
      if #section > 0 then
        out[#out + 1] = { header = e.key:match("^[^%-]+") .. (filter and ("   " .. FILTER_TITLE[filter]) or "") ..
          "   |cffaaaaaalistings seen " .. date("%m-%d %H:%M", e.time) .. "|r" }
        for _, row in ipairs(section) do out[#out + 1] = row end
      end
    end
    if #out == 0 then out[1] = { header = "None right now." } end
    return head, out
  end,
})
