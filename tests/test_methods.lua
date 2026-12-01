local ME = os.getenv("GG_CHAR") or error("set GG_CHAR to the name of one of your characters")
-- Ledger, review, best hours, market type, tier methods and the Auctionator export, offline.
-- GW_PACK=../GoldwrightData_US_PvP lua tests/test_methods.lua <Syndicator.lua> <AppData.lua> <GoblinGuide.lua>
-- lua tests/test_ui.lua <Syndicator.lua> <AppData.lua> <GoblinGuide.lua>  (every tab, real data)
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
    if src == "VendorSell" then return ({ [5530] = 125, [2672] = 4, [769] = 4, [3173] = 6 })[tonumber(s:match("i:(%d+)"))] end
    if not d then return nil end
    if src == "DBRegionSoldPerDay" then return d.regionSoldPerDay and math.floor(d.regionSoldPerDay / 1000) end
    return MAP[src] and d[MAP[src]] or nil
  end }
local handlers = {}
local function stub()
  return setmetatable({}, { __index = function(t, k)
    if k == "SetText" then return function(self, v) rawset(self, "_text", v) end end
    if k == "GetText" then return function(self) return rawget(self, "_text") end end
    if k == "IsShown" then return function(self) return rawget(self, "_shown") end end
    if k == "Show" then return function(self) rawset(self, "_shown", true) end end
    if k == "Hide" then return function(self) rawset(self, "_shown", false) end end
    if k == "SetShown" then return function(self, v) rawset(self, "_shown", v and true or false) end end
    if k == "SetScript" then return function(self, name, fn) if name == "OnEvent" then handlers[#handlers + 1] = fn end end end
    if k == "GetWidth" then return function() return 140 end end
    if k == "GetFontString" then return function(self) local f = rawget(self, "_fs") or stub() rawset(self, "_fs", f) return f end end
    if k == "GetChecked" then return function() return false end end
    if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
    if k == "CreateFontString" or k == "CreateTexture" then return function() return stub() end end
    return function() return nil end
  end })
end
CreateFrame = function() return stub() end
UIParent = stub(); Minimap = stub(); UISpecialFrames = {}; tinsert = table.insert
GameTooltip = stub(); GetBuildInfo = function() return "1.60.1", "71139", "", 16001 end
UnitName = function() return ME end; GetRealmName = function() return "" end
UnitFactionGroup = function() return "Alliance" end; UnitClass = function() return "Warrior", "WARRIOR" end
UnitLevel = function() return 22 end; GetMoney = function() return 6812 end; GetTime = os.clock
C_Timer = { After = function(_, fn) fn() end }
GetProfessions = function() return nil end
SlashCmdList = {}; wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
IsShiftKeyDown = function() return false end; time = os.time; date = os.date; InCombatLockdown = function() return false end; GetMoneyString = nil
GetItemInfo = function() return nil end
Syndicator = { API = {
  GetAllCharacters = function() local t = {} for k in pairs(SYNDICATOR_DATA.Characters) do t[#t + 1] = k end return t end,
  GetByCharacterFullName = function(n) return SYNDICATOR_DATA.Characters[n] end } }
dofile(arg[3])   -- GoblinGuideDB: recipes, cooldowns, listings
-- Goldwright's data pack, if GW_PACK points at its folder (e.g. ../GoldwrightData_US_PvP).
if os.getenv("GW_PACK") then
  for _, f in ipairs({ "Data.lua", "Items1.lua", "Items2.lua", "Hist1.lua", "Hours1.lua" }) do dofile(os.getenv("GW_PACK") .. "/" .. f) end
end
local ns = {}
for _, f in ipairs({ "Data/Cooldowns.lua", "Data/Liquidity.lua", "Data/Plan.lua", "Data/Calendar.lua", "Core.lua", "Patches.lua", "UI.lua", "Characters.lua", "Inventory.lua", "Probe.lua", "Prices.lua", "Auctions.lua", "Assets.lua", "PriceHistory.lua", "Market.lua", "Ledger.lua", "Methods.lua", "Plan.lua", "Progress.lua", "Setup.lua", "Minimap.lua" }) do
  assert(loadfile(f))("GoblinGuide", ns)
end
handlers[1](nil, "ADDON_LOADED", "GoblinGuide")
GoblinGuideDB.plan = { minutes = 15 }
local hooks = {}
hooksecurefunc = function(t, name, fn) if type(t) == "table" then hooks[name] = fn end end
C_AuctionHouse = { PostCommodity = function() end, PostItem = function() end }
C_Item = { GetItemID = function(loc) return loc.id end }
C_TradeSkillUI = { CraftRecipe = function() end }
local inbox = 11
GetInboxNumItems = function() return inbox end
GoblinGuideDB.plan.done = nil; GoblinGuideDB.log = nil; GoblinGuideDB.lastPost = nil
for _, h in ipairs(handlers) do h(nil, "PLAYER_LOGIN") end
local function clean(v) return (tostring(v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cnIQ%d:", ""):gsub("|H[^|]*|h", ""):gsub("|h", ""):gsub("|r", "")) end
-- 1) Ledger: a mailbox with a sale (arrived yesterday), an expiry, a purchase and a pending sale.
AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s"; AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s"
local mails = {
  { "Auction successful: Light Leather", 1900, 29, "seller", "Light Leather", 2000, 20, 100, 1 },
  { "Auction successful: Light Leather", 1900, 29.02, "seller", "Light Leather", 2000, 20, 100, 1 },
  { "Auction expired: Silver Contact", 0, 29.9, nil, nil },
  { "Auction won: Copper Ore", 0, 29.95, "buyer", "Copper Ore", 300 },
  { "Sale pending: Peacebloom", 0, 29.99, "seller_temp_invoice", "Peacebloom", 500 },
}
inbox = #mails
GetInboxHeaderInfo = function(i) local m = mails[i] return nil, nil, "Auction House", m[1], m[2], 0, m[3] end
GetInboxInvoiceInfo = function(i) local m = mails[i] return m[4], m[5], "Someone", m[6], m[6], m[7], m[8], nil, nil, nil, m[9] or 1 end
GetInboxItem = function(i) return "Silver Contact", 4404, nil, 20 end
C_Item.GetItemInfoInstant = function(name) return ({ ["Light Leather"] = 2318, ["Copper Ore"] = 2770 })[name] end
GoblinGuideDB.ledger = nil
fire = function(ev, ...) for _, h in ipairs(handlers) do h(nil, ev, ...) end end
fire("MAIL_INBOX_UPDATE"); fire("MAIL_INBOX_UPDATE")   -- twice: no duplicates
print("ledger entries (expect 4):", #GoblinGuideDB.ledger.entries)
for _, e in ipairs(GoblinGuideDB.ledger.entries) do print("  ", e.day, e.kind, e.name, e.itemID, e.qty, e.money) end
-- Move the first sale to yesterday and give it a fast post, then see Review rows.
local y = os.time() - 86400
GoblinGuideDB.ledger.entries[1].t = y; GoblinGuideDB.ledger.entries[1].day = os.date("%Y-%m-%d", y)
GoblinGuideDB.planHistory = { [os.date("%Y-%m-%d", y)] = { doneGold = 15000, doneCount = 4 } }
for _, r in ipairs(ns.ReviewRows()) do print("REVIEW:", clean(r.text)) for _, w in ipairs(r.why) do print("     ", w) end end
local rate, s, e = ns.SellThrough(7) print("sell-through:", rate, s, e)
local _, rows = (function() for _, t in ipairs(ns.UI.Tabs()) do if t.key == "ledger" then return t.build() end end end)()
for _, l in ipairs(rows) do print("  LEDGER", l.header and clean(l.header) or table.concat((function() local c = {} for _, v in ipairs(l.cells) do c[#c+1]=clean(v) end return c end)(), " | ")) end
-- 2) Best hours and market type for a few items.
for _, id in ipairs({ 2589, 2318, 765, 2447, 13463, 8846, 4404, 11630 }) do
  local b, m = ns.BestHours(id), ns.MarketType(id)
  print(id, "best:", b and (ns.HoursText(b) .. string.format(" +%.0f%%", b.premium * 100)) or "-", "market:", m and m.kind,
    m and string.format("units %d sold/day %.0f mine %d", m.units, m.spd or 0, m.mine) or "")
end
-- 3) Tier methods: pretend we're a Merchant with 600g.
GetItemInfoInstant = nil
C_Item.GetItemInfoInstant = function(id) if type(id) == "number" and id >= 2000 and id < 25000 and id % 7 == 0 then return id, "Recipe", "", "", 0, 9 end return id, "", "", "", 0, 0 end
local realTiers = ns.Data.tiers
local merchant = realTiers[3]
ns.Data.tiers = { { name = "Merchant", upTo = math.huge, positionCap = 0.5, perItem = 0.15, speculation = 0.25, methods = merchant.methods } }
local realCompute = ns.ComputeAssets
ns.ComputeAssets = function() local a = realCompute() a.total.gold = 600 * 10000; a.total.liquid = 600 * 10000 return a end
local vendorPrices = {}
local realTSM = TSM_API.GetCustomPriceValue
TSM_API.GetCustomPriceValue = function(src, s)
  if src == "VendorBuy" then local id = tonumber(s:match("i:(%d+)")) if id and id % 7 == 0 and id >= 2000 and id < 25000 then return 50 end end
  return realTSM(src, s)
end
ns.ClearPriceCache(); ns.ClearBandCache()
GoblinGuideDB.plan.minutes = 60
local plan = ns.BuildPlan()
print("tier", plan.tier.name, "liquid", ns.Money(plan.liquid))
local exported
Auctionator = { API = { v1 = {
  ConvertToSearchString = function(_, t) return string.format('"%s";;;;;;;;;%s;;;;;%s', t.searchString, t.maxPrice / 10000, t.quantity) end,
  CreateShoppingList = function(_, name, list) exported = { name = name, list = list } end } } }
C_Item.GetItemNameByID = function(id) return "Item" .. id end
local shopRow = ns.ShoppingRow(plan)
for _, st in ipairs(plan.steps) do if st.section == "Buy" then print("BUY:", clean(st.text), st.n, ns.Money(st.gold or 0)) end end
print("shopping row:", shopRow and clean(shopRow.text))
if shopRow then shopRow.onClick() print("exported to", exported and exported.name, exported and #exported.list) for _, s in ipairs(exported and exported.list or {}) do print("   ", s) end end
ns.Data.tiers = realTiers
-- 4) Raid consumable cycle: stand-in recipes on the test character.
--    Owned mats: 2 Light Leather -> Rugged Armor Kit. Bought mats: Golden Sansam x2 + Silversage -> Major Healing Potion.
local tw
for k, c in pairs(GoblinGuideDB.chars) do if k:match("^" .. ME) then tw = c end end
tw.recipes.Test = { list = {
  [900001] = { name = "Rugged Armor Kit (test)", out = 15564, reagents = { { 2318, 2 } } },
  [900002] = { name = "Major Healing Potion (test)", out = 13446, reagents = { { 13464, 2 }, { 13465, 1 } } },
} }
for _, tierIdx in ipairs({ 1, 3 }) do
  local t = realTiers[tierIdx]
  ns.Data.tiers = { { name = t.name, upTo = math.huge, positionCap = 0.5, perItem = t.perItem, speculation = t.speculation, methods = t.methods } }
  ns.ClearPriceCache(); ns.ClearBandCache()
  local pl = ns.BuildPlan({ minutes = 120 })
  print("RAID CYCLE as", t.name)
  local any = false
  for _, st in ipairs(pl.steps) do
    if st.id:match("^raid") then
      any = true
      print("  ", st.section, clean(st.text), ns.Money(st.gold or 0), st.minutes)
      for _, w in ipairs(st.why or {}) do print("       ", clean(w)) end
    end
  end
  if not any then print("  (none)") end
end
ns.Data.tiers = realTiers
tw.recipes.Test = nil
-- 5) Path panel with 4 days of saved liquid gold.
GoblinGuideDB.wealth = {}
for i = 4, 1, -1 do GoblinGuideDB.wealth[os.date("%Y-%m-%d", os.time() - i * 86400)] = (10 - i) * 10000 end
ns.ComputeAssets = realCompute
local pl = ns.BuildPlan({ minutes = 30 })
pl.dayGold = pl.gold_total
local row = ns.TierPath(pl)
print("PATH:", clean(row.text))
for _, w in ipairs(row.why) do print("     ", clean(w)) end
if pl.milestoneRow then print("NEXT:", clean(pl.milestoneRow.text)) for _, w in ipairs(pl.milestoneRow.why) do print("     ", clean(w)) end end
-- Tick the manual mount milestone by clicking it, then untick.
local _, lines = row.detail.build()
for _, l in ipairs(lines) do if l.onClick and l.cells[2]:find("mount") then l.onClick() end end
print("mount ticked:", GoblinGuideDB.milestones.mount)
_, lines = row.detail.build()
for _, l in ipairs(lines) do print("  ROW", l.header and clean(l.header) or table.concat((function() local c = {} for _, v in ipairs(l.cells) do c[#c+1]=clean(v) end return c end)(), " | ")) end
if os.getenv("DBG") then assert(loadfile(os.getenv("DBG")))(ns) end   -- optional debug script, gets ns
print("errors logged:", #GoblinGuideDB.errors)
for _, e in ipairs(GoblinGuideDB.errors) do print("  ", e) end
