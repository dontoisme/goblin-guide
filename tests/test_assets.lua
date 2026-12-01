-- /gg assets on real Syndicator saved data with made-up TSM prices.
-- lua tests/test_assets.lua <path to SavedVariables/Syndicator.lua>
dofile(arg[1])
local handlers = {}
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function(_, _, fn) handlers[#handlers + 1] = fn end } end
SlashCmdList = {}; wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
time = os.time; date = os.date; GetMoneyString = nil
GetItemInfo = function(id) return "x", nil, nil, nil, nil, nil, nil, nil, nil, nil, 5 end   -- vendor 5c
Syndicator = { API = {
  GetAllCharacters = function() local t = {} for k in pairs(SYNDICATOR_DATA.Characters) do t[#t + 1] = k end return t end,
  GetByCharacterFullName = function(n) return SYNDICATOR_DATA.Characters[n] end } }
-- Fake TSM: items with even IDs sell fast, odd slowly; price 100c per 1000 of itemID.
TSM_API = {
  ToItemString = function(link) return link:match("Hitem:(%d+)") and ("i:" .. link:match("Hitem:(%d+)")) end,
  GetCustomPriceValue = function(src, s)
    local id = tonumber(s:match("i:(%d+)"))
    if src == "DBMarket" then return 100 + id % 1000 end
    if src == "DBRegionSaleAvg" then return 90 + id % 1000 end
    if src == "DBRegionSoldPerDay" then return id % 2 == 0 and 500 or 3 end
    if src == "VendorSell" then return 5 end
  end }
local ns = {}
for _, f in ipairs({ "Data/Cooldowns.lua", "Data/Liquidity.lua", "Core.lua", "UI.lua", "Characters.lua", "Inventory.lua", "Probe.lua", "Prices.lua", "Assets.lua" }) do
  assert(loadfile(f))("GoblinGuide", ns)
end
handlers[1](nil, "ADDON_LOADED", "GoblinGuide")
SlashCmdList.GOBLINGUIDE("chat assets 6")
local r = ns.ComputeAssets()
local sum = r.total.gold + r.total.sellable + r.total.slow + r.total.vendor + r.total.onAH
print("check worth = sum of counted buckets:", sum == r.total.worth, "| liquid = gold + sellable:", r.total.liquid == r.total.gold + r.total.sellable)
