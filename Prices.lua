-- Shared item prices, so every module values items the same way.
-- TSM first (its desktop-app data), Auctionator as fallback.
local ADDON, ns = ...

local cache = {}

-- Does a vendor refuse this item, despite its listed vendor price?
function ns.VendorRefuses(itemID)
  return (ns.Data.noVendor and ns.Data.noVendor[itemID]) or (ns.db and ns.db.noVendor and ns.db.noVendor[itemID]) or nil
end

function ns.ClearPriceCache() wipe(cache) end

local function TSMValue(source, itemString)
  local api = TSM_API
  if type(api) ~= "table" or not api.GetCustomPriceValue then return nil end
  local ok, v = pcall(api.GetCustomPriceValue, source, itemString)
  if ok and type(v) == "number" and v > 0 then return v end
  return nil
end
ns.TSMValue = TSMValue

local function ItemString(itemID, itemLink)
  if itemLink and TSM_API and TSM_API.ToItemString then
    local ok, s = pcall(TSM_API.ToItemString, itemLink)
    if ok and type(s) == "string" then return s end
  end
  return "i:" .. itemID
end

-- Per-unit values for one item:
--   net        conservative sale value after the AH cut (lower of the price sources)
--   buy        what buying one on the AH costs (lowest listing, else market)
--   vendor     vendor sell price;  vendorBuy  vendor buy price (thread, salt...) or nil
--   spd        region sold per day (all US Forever houses)
function ns.ItemPrice(itemID, itemLink)
  local key = ItemString(itemID, itemLink)
  local p = cache[key]
  if p then return p end
  local L = ns.Data.liquidity
  local lowest, source
  for _, src in ipairs(L.priceSources) do
    local v = TSMValue(src, key)
    if v and (not lowest or v < lowest) then lowest, source = v, src end
  end
  for _, src in ipairs(not lowest and L.fallbackSources or {}) do
    local v = TSMValue(src, key)
    if v and (not lowest or v < lowest) then lowest, source = v, src end
  end
  if not lowest and Auctionator and Auctionator.API and Auctionator.API.v1 then
    local ok, v = pcall(Auctionator.API.v1.GetAuctionPriceByItemID, "GoblinGuide", itemID)
    if ok and type(v) == "number" and v > 0 then lowest, source = v, "Auctionator" end
  end
  if not lowest and ns.LoggedPrice then
    local v, age = ns.LoggedPrice(itemID)
    if v then
      lowest = v
      source = age == 0 and "your AH log (today)" or string.format("your AH log (%d day%s ago)", age, age == 1 and "" or "s")
    end
  end
  local vendor = TSMValue(L.vendorSource, key)
  if not vendor then
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    vendor = select(11, getInfo(itemID)) or 0
  end
  local refused = ns.VendorRefuses(itemID)
  if refused then vendor = 0 end
  local low, market = TSMValue("DBMinBuyout", key), TSMValue("DBMarket", key)
  -- A price seen at the AH in the last 3 hours beats TSM's file (read at login):
  -- it's what buying costs now, and selling can't beat it.
  local live = ns.live and ns.live[itemID]
  if live and time() - live.at < 3 * 3600 then
    low = live.price
    if not lowest or live.price < lowest then lowest, source = live.price, "live AH" end
  else
    live = nil
  end
  p = {
    net = lowest and math.floor(lowest * (1 - L.ahCut)) or nil,
    buy = low or market or lowest,
    liveAt = live and live.at or nil,
    vendor = vendor,
    vendorBuy = TSMValue("VendorBuy", key),
    spd = TSMValue(L.soldPerDaySource, key),
    source = source,
    vendorRefuses = refused and true or nil,
  }
  cache[key] = p
  return p
end

-------------------------------------------------------------------------------
-- Learning which items vendors refuse: remember the item you last right-clicked
-- at a merchant; if the game answers "doesn't want that item", record it.
-------------------------------------------------------------------------------

local M = { events = { UI_ERROR_MESSAGE = true, MERCHANT_SHOW = true } }
ns.modules.NoVendor = M

local lastSold, lastAt = nil, 0

local function Track(bag, slot)
  if not (MerchantFrame and MerchantFrame:IsShown()) then return end
  local getID = (C_Container and C_Container.GetContainerItemID) or GetContainerItemID
  local ok, id = pcall(getID, bag, slot)
  if ok and id then lastSold, lastAt = id, GetTime() end
end

local hooked = false
function M.OnEvent(event, errorType, message)
  if event == "MERCHANT_SHOW" and not hooked then
    -- Post-hooks only watch the call; they never change or block it.
    if C_Container and C_Container.UseContainerItem then hooksecurefunc(C_Container, "UseContainerItem", Track) end
    if UseContainerItem then hooksecurefunc("UseContainerItem", Track) end
    hooked = true
  elseif event == "UI_ERROR_MESSAGE" and lastSold and GetTime() - lastAt < 2 then
    local refused = (ERR_VENDOR_DOESNT_BUY and message == ERR_VENDOR_DOESNT_BUY)
      or (type(message) == "string" and message:lower():find("want that item"))
    if refused then
      ns.db.noVendor = ns.db.noVendor or {}
      if not ns.db.noVendor[lastSold] then
        ns.db.noVendor[lastSold] = date("%Y-%m-%d") .. " learned: vendor refused it"
        ns.Print(ns.ItemLabel(lastSold) .. ": vendors refuse this item. Goblin Guide won't count its vendor price again.")
        ns.ClearPriceCache()
      end
      lastSold = nil
    end
  end
end
