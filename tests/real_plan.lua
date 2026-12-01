-- /gg assets offline on real data: Syndicator saved data + TSM prices decoded
-- from TradeSkillMaster_AppHelper/AppData.lua (values are base-32 numbers).
-- Approximations: DBMarket ~ realm marketValueRecent; no vendor prices offline.
-- lua tests/real_plan.lua <Syndicator.lua> <AppData.lua> <GoblinGuide.lua> [minutes]
dofile(arg[1])
local tsm = {}   -- itemString -> { field = value }
local function b32(s) return tonumber(s, 32) end
for tag, body in io.open(arg[2]):read("a"):gmatch('LoadData%("([%w_]+)","[^"]*",%[%[(.-)%]%]%)') do
  local fieldList, dataList = body:match("fields={(.-)}"), body:match("data={(.*)}")
  local fields = {}
  if fieldList then for f in fieldList:gmatch('"(%w+)"') do fields[#fields + 1] = f end end
  for entry in (fieldList and dataList or ""):gmatch("{(.-)}") do
    local vals = {}
    for v in entry:gmatch("[^,]+") do vals[#vals + 1] = v end
    local key = vals[1]:gsub('"', "")
    key = key:match("^%d+$") and ("i:" .. key) or key
    tsm[key] = tsm[key] or {}
    for i = 2, #fields do if vals[i] then tsm[key][fields[i]] = b32(vals[i]) end end
  end
end
local MAP = { DBMarket = "marketValue", DBRecent = "marketValueRecent", DBMinBuyout = "minBuyout",
              DBRegionSaleAvg = "regionSale", DBRegionMarketAvg = "regionMarketValue",
              DBHistorical = "historical", DBRegionHistorical = "regionHistorical" }
-- Vendor buy prices aren't in TSM's data file; approximate the common ones.
local VENDOR_BUY = { [2320] = 10, [2321] = 100, [4291] = 500, [2678] = 10, [2692] = 40, [159] = 5,
                     [4289] = 50, [30817] = 25, [2324] = 25, [2604] = 50, [6260] = 50, [4340] = 350 }
TSM_API = {
  ToItemString = function(link) local id = link and link:match("Hitem:(%d+)") return id and ("i:" .. id) end,
  GetCustomPriceValue = function(src, s)
    local d = tsm[s] or tsm[s:match("^i:%d+")]
    if src == "VendorBuy" then return VENDOR_BUY[tonumber(s:match("i:(%d+)"))] end
    if not d then return nil end
    if src == "DBRegionSoldPerDay" then return d.regionSoldPerDay and math.floor(d.regionSoldPerDay / 1000) end
    return MAP[src] and d[MAP[src]] or nil
  end }
local handlers = {}
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function(_, _, fn) handlers[#handlers + 1] = fn end } end
SlashCmdList = {}; wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
time = os.time; date = os.date; hooksecurefunc = function() end; InCombatLockdown = function() return false end; GetMoneyString = nil
GetItemInfo = function() return nil end
Syndicator = { API = {
  GetAllCharacters = function() local t = {} for k in pairs(SYNDICATOR_DATA.Characters) do t[#t + 1] = k end return t end,
  GetByCharacterFullName = function(n) return SYNDICATOR_DATA.Characters[n] end } }
dofile(arg[3])   -- GoblinGuideDB: recipes, cooldowns, listings
local ns = {}
for _, f in ipairs({ "Data/Cooldowns.lua", "Data/Liquidity.lua", "Data/Plan.lua", "Data/Calendar.lua", "Core.lua", "Characters.lua", "Inventory.lua", "Probe.lua", "Prices.lua", "Auctions.lua", "Assets.lua", "Market.lua", "Plan.lua", "Progress.lua", "Setup.lua" }) do
  assert(loadfile(f))("GoblinGuide", ns)
end
handlers[1](nil, "ADDON_LOADED", "GoblinGuide")
GoblinGuideDB.plan = { minutes = tonumber(arg[4]) or 15 }
local plan = assert(ns.BuildPlan())
local function clean(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
print(string.format("%s, liquid %s, gold %s. Budget %s. Plan +%s in %.1f of %d min, spending %s.",
  plan.tier.name, ns.Money(plan.liquid), ns.Money(plan.gold), ns.Money(plan.budget),
  ns.Money(plan.gold_total), plan.minutes_used, plan.minutes, ns.Money(plan.spent)))
local last
for _, st in ipairs(plan.steps) do
  if st.section ~= last then print("== " .. st.section) last = st.section end
  print(string.format("  [%s] %s  %s  %.1f min", st.char or "-", clean(st.text),
    (st.gold or 0) > 0 and ("+" .. ns.Money(st.gold)) or "", st.minutes or 0))
  if os.getenv("WHY") then for _, w in ipairs(st.why or {}) do print("        " .. w) end end
end
