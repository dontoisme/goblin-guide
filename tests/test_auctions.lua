-- /gg auctions with Grizzle's listings from the screenshot and fake TSM prices.
local handlers = {}
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function(_, _, fn) handlers[#handlers + 1] = fn end } end
SlashCmdList = {}; time = os.time; date = os.date; GetMoneyString = nil
UnitName = function() return "Grizzle" end; GetRealmName = function() return "" end
UnitFactionGroup = function() return "Alliance" end
local function key(id) return { itemID = id } end
local L = {   -- item, qty, unit buyout (per unit), status, hours left
  { 9999, "Aurora Cowl", 1, 6900, 0, 24 }, { 9998, "Burnished Cloak", 1, 400, 0, 19 },
  { 4499, "Pattern: Linen Reagent Bag", 1, 598, 0, 22 }, { 4499, "Pattern: Linen Reagent Bag", 1, 598, 0, 22 },
  { 4499, "Pattern: Linen Reagent Bag", 1, 598, 1, 22 },   -- one sold
  { 1711, "Scroll of Stamina II", 1, 476, 0, 24 }, { 4404, "Silver Contact", 370, 39, 0, 22 },
  { 4404, "Silver Contact", 486, 39, 0, 22 }, { 9997, "Stonemason Cloak", 1, 405, 0, 19 },
}
C_AuctionHouse = {
  GetNumOwnedAuctions = function() return #L end,
  GetOwnedAuctionInfo = function(i) local a = L[i]
    return { itemKey = key(a[1]), itemLink = "[" .. a[2] .. "]", quantity = a[3], buyoutAmount = a[4], status = a[5], timeLeftSeconds = a[6] * 3600 } end,
}
local fake = { [9999] = { 5000, 5200 }, [9998] = { 400, 380 }, [4499] = { 598, 650 }, [1711] = { 450, 470 },
               [4404] = { 37, 36 }, [9997] = { 500, 300 } }   -- { lowest, market }
TSM_API = { GetCustomPriceValue = function(src, s)
  local f = fake[tonumber(s:match("i:(%d+)"))]; if not f then return nil end
  if src == "DBMinBuyout" then return f[1] elseif src == "DBMarket" then return f[2] elseif src == "DBRegionSoldPerDay" then return 42 end end }
local ns = {}
for _, f in ipairs({ "Data/Cooldowns.lua", "Data/Liquidity.lua", "Core.lua", "UI.lua", "Characters.lua", "Inventory.lua", "Auctions.lua" }) do
  assert(loadfile(f))("GoblinGuide", ns)
end
handlers[1](nil, "ADDON_LOADED", "GoblinGuide")
handlers[1](nil, "OWNED_AUCTIONS_UPDATED")
SlashCmdList.GOBLINGUIDE("chat auctions")
