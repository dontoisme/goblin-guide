-- Offline run of Goblin Guide's spike with stubbed WoW functions.
-- lua tests/test_spike.lua   (from the GoblinGuide folder)
local handlers = {}
CreateFrame = function() return { RegisterEvent = function() end,
  SetScript = function(_, _, fn) handlers[#handlers + 1] = fn end } end
local function fire(e, ...) for _, h in ipairs(handlers) do h(nil, e, ...) end end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function runTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
UnitName = function() return "Grizzle" end
GetRealmName = function() return "" end
UnitClass = function() return "Warrior", "WARRIOR" end
UnitLevel = function() return 22 end
UnitFactionGroup = function() return "Alliance" end
GetMoney = function() return 55920 end
GetTime = function() return 1000 end
time = os.time; date = os.date
GetMoneyString = nil
GetBuildInfo = function() return "1.60.1", "71139", "Nov 2026", 16001 end
GetProfessions = function() return 1, 2 end
GetProfessionInfo = function(i)
  if i == 1 then return "Alchemy", nil, 180, 225, nil, nil, 171 end
  return "Herbalism", nil, 200, 225, nil, nil, 182 end
C_Container = { GetItemCooldown = function() return 900, 3600, 1 end }
C_Item = { GetItemCount = function(id) return id == 15846 and 1 or 0 end }
C_AddOns = { IsAddOnLoaded = function(n) return n == "Auctionator" end,
  GetAddOnInfo = function(n) return n, (n ~= "ForeverProfit") and n or nil, nil, false, n == "ForeverProfit" and "MISSING" or "DISABLED" end }
Auctionator = { API = { v1 = {} } }
C_TradeSkillUI = {
  IsTradeSkillReady = function() return true end,
  GetBaseProfessionInfo = function() return { professionName = "Alchemy" } end,
  GetAllRecipeIDs = function() return { 101, 102, 103 } end,
  GetRecipeInfo = function(id) return ({ [101] = { name = "Transmute: Arcanite", learned = true },
    [102] = { name = "Swim Speed Potion", learned = true }, [103] = { name = "Unknown", learned = false } })[id] end,
  GetRecipeSchematic = function(id) return { outputItemID = id * 10, quantityMin = 1, quantityMax = 1,
    reagentSlotSchematics = { { reagents = { { itemID = 3820 } }, quantityRequired = 2 } } } end,
  GetRecipeCooldown = function(id) if id == 101 then return 20 * 3600, true, 0, 1 end return 0 end,
}
SlashCmdList = {}
-- Fake TSM: only realm data and vendor price, no region data.
TSM_API = {
  GetPriceSourceKeys = function(r) for _, k in ipairs({ "DBMarket", "DBMinBuyout", "VendorSell" }) do r[#r + 1] = k end end,
  GetCustomPriceValue = function(src, item)
    if src == "DBMarket" then return 120 elseif src == "VendorSell" and item == "i:2589" then return 13 end
    return nil end,
}

local ns = {}
for _, f in ipairs({ "Data/Cooldowns.lua", "Core.lua", "UI.lua", "Characters.lua", "Inventory.lua", "Probe.lua" }) do
  assert(loadfile(f))("GoblinGuide", ns)
end
fire("ADDON_LOADED", "GoblinGuide")
fire("PLAYER_LOGIN")
fire("TRADE_SKILL_SHOW"); fire("TRADE_SKILL_LIST_UPDATE"); runTimers()
SlashCmdList.GOBLINGUIDE("chat wallet")
SlashCmdList.GOBLINGUIDE("chat probe")
local c = GoblinGuideDB.chars["Grizzle-Alliance"]
local n = 0 for _ in pairs(c.recipes.Alchemy.list) do n = n + 1 end
print("saved Alchemy recipes:", n, "| errors logged:", #GoblinGuideDB.errors)
