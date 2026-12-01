-- /gg assets offline on real data: Syndicator saved data + TSM prices decoded
-- from TradeSkillMaster_AppHelper/AppData.lua (values are base-32 numbers).
-- Approximations: DBMarket ~ realm marketValueRecent; no vendor prices offline.
-- lua tests/real_assets.lua <Syndicator.lua> <AppData.lua>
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
local MAP = { DBMarket = "marketValueRecent", DBMinBuyout = "minBuyout", DBRegionSaleAvg = "regionSale",
              DBRegionMarketAvg = "regionMarketValue" }
TSM_API = {
  ToItemString = function(link) local id = link and link:match("Hitem:(%d+)") return id and ("i:" .. id) end,
  GetCustomPriceValue = function(src, s)
    local d = tsm[s] or tsm[s:match("^i:%d+")]
    if not d then return nil end
    if src == "DBRegionSoldPerDay" then return d.regionSoldPerDay and math.floor(d.regionSoldPerDay / 1000) end
    return MAP[src] and d[MAP[src]] or nil
  end }
local handlers = {}
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function(_, _, fn) handlers[#handlers + 1] = fn end } end
SlashCmdList = {}; wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
time = os.time; date = os.date; GetMoneyString = nil
GetItemInfo = function() return nil end
Syndicator = { API = {
  GetAllCharacters = function() local t = {} for k in pairs(SYNDICATOR_DATA.Characters) do t[#t + 1] = k end return t end,
  GetByCharacterFullName = function(n) return SYNDICATOR_DATA.Characters[n] end } }
local ns = {}
for _, f in ipairs({ "Data/Cooldowns.lua", "Data/Liquidity.lua", "Core.lua", "Characters.lua", "Inventory.lua", "Probe.lua", "Auctions.lua", "Assets.lua" }) do
  assert(loadfile(f))("GoblinGuide", ns)
end
handlers[1](nil, "ADDON_LOADED", "GoblinGuide")
SlashCmdList.GOBLINGUIDE("assets " .. (arg[3] or "15"))
