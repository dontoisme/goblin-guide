local ME = os.getenv("GG_CHAR") or error("set GG_CHAR to the name of one of your characters")
-- /gg assets offline on real data: Syndicator saved data + TSM prices decoded
-- from TradeSkillMaster_AppHelper/AppData.lua (values are base-32 numbers).
-- Approximations: DBMarket ~ realm marketValueRecent; no vendor prices offline.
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
IsShiftKeyDown = function() return false end; time = os.time; date = os.date; hooksecurefunc = function() end; InCombatLockdown = function() return false end; GetMoneyString = nil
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
GoblinGuideDB.plan = { minutes = tonumber(os.getenv("MIN") or 15), mine = os.getenv("MINE") and true or nil }
for _, h in ipairs(handlers) do h(nil, "PLAYER_LOGIN") end
local function clean(v) return (tostring(v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cnIQ%d:", ""):gsub("|H[^|]*|h", ""):gsub("|h", ""):gsub("|r", "")) end
for _, tab in ipairs(ns.UI.Tabs()) do
  ns.UI.Open(tab.key)   -- exercises the window code with stub frames
  local head, lines = tab.build()
  print(("######## %s tab (%d lines)"):format(tab.title, #lines))
  if type(head) == "table" then
    local t = {}
    for _, tile in ipairs(head.tiles or {}) do t[#t + 1] = clean(tile[1]) .. ": " .. clean(tile[2]) end
    print("  [" .. table.concat(t, "]  [") .. "]")
    if head.note then print("  note: " .. clean(head.note)) end
  else print(clean(head)) end
  for i = 1, math.min(#lines, tonumber(os.getenv("N") or 6)) do
    local l = lines[i]
    if l.header then print("  == " .. clean(l.header)) else
      local cells = {}
      for c = 1, #tab.columns do cells[#cells + 1] = clean(l.cells[c] or "") end
      print("   | " .. table.concat(cells, " | "))
    end
  end
end

local function tabOf(key) for _, t in ipairs(ns.UI.Tabs()) do if t.key == key then return t end end end
local function show(title, head, ls, n)
  print("--- " .. title .. " (" .. #ls .. " lines)")
  if type(head) == "table" then
    local t = {}
    for _, tile in ipairs(head.tiles or {}) do t[#t + 1] = clean(tile[1]) .. ": " .. clean(tile[2]) end
    print("  [" .. table.concat(t, "]  [") .. "]")
  end
  for i = 1, math.min(#ls, n or 5) do
    local l = ls[i]
    if l.header then print("  == " .. clean(l.header)) else
      local c = {} for _, v in ipairs(l.cells) do c[#c + 1] = clean(v) end
      print("   | " .. table.concat(c, " | "))
    end
  end
end
print("\n######## DRILL-DOWNS AND FILTERS")
local _, planLines = tabOf("plan").build()
for _, l in ipairs(planLines) do
  if l.detail then
    ns.UI.ShowDetail(l.detail)            -- exercises the window path
    local h, ls = l.detail.build()
    show("Plan detail: " .. l.detail.title, h, ls, 6)
  end
  if l.onClick then print("--- Plan step has a click action: " .. clean(l.cells[2])) end
end
for _, f in ipairs({ "sellable", "vendor", "onAH" }) do
  local h, ls = tabOf("assets").build(f)
  show("Assets filtered: " .. f, h, ls, 4)
end
local _, assetLines = tabOf("assets").build()
for _, l in ipairs(assetLines) do
  if l.detail then local h, ls = l.detail.build() show("Assets detail: " .. l.detail.title, h, ls, 4) break end
end
local h, ls = tabOf("auctions").build("undercut")
show("Auctions filtered: undercut", h, ls, 8)
local clickable
for _, l in ipairs(ls) do if l.onClick then clickable = l break end end
print("--- click a listing with the AH closed:")
AuctionHouseFrame = nil
clickable.onClick()
print("--- the AH opens:")
AuctionHouseFrame = stub(); AuctionHouseFrame.IsShown = function() return true end
local selected
AuctionHouseFrame.SelectBrowseResult = function(_, r) selected = r.itemKey.itemID end
C_AuctionHouse = C_AuctionHouse or {}; C_AuctionHouse.MakeItemKey = function(id) return { itemID = id } end
for _, hnd in ipairs(handlers) do hnd(nil, "AUCTION_HOUSE_SHOW") end
print("   opened item in AH:", selected)
selected = nil
clickable.onClick()
print("--- click with the AH already open -> opened:", selected)
print("\n######## NEW FILTERS")
for _, l in ipairs(planLines) do
  if l.detail and l.detail.title == "Sell to a vendor" then
    local h = l.detail.build()
    local first = h.tiles[1]
    local h2, ls2 = l.detail.build(first[4])
    show("Vendor detail filtered to " .. first[4], h2, ls2, 4)
    local _, all = l.detail.build()
    print("   unfiltered lines:", #all, " filtered lines:", #ls2)
  end
end
for _, l in ipairs(assetLines) do
  if l.detail then
    local h, ls = l.detail.build("sellable")
    show("Character detail filtered: sellable", h, ls, 3)
    local _, all = l.detail.build()
    print("   unfiltered:", #all, " sellable only:", #ls)
    break
  end
end
local h3, ls3 = tabOf("auctions").build("cheapest")
show("Auctions filtered: cheapest", h3, ls3, 4)
for _, f in ipairs({ "apis", "tsm", "errors" }) do
  local h4, ls4 = tabOf("status").build(f)
  show("Status filtered: " .. f, h4, ls4, 3)
end
SlashCmdList.GOBLINGUIDE("")        -- toggle
SlashCmdList.GOBLINGUIDE("icon")
SlashCmdList.GOBLINGUIDE("help")
print("errors logged:", #GoblinGuideDB.errors)
