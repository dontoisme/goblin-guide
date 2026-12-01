local ME = os.getenv("GG_CHAR") or error("set GG_CHAR to the name of one of your characters")
-- Auto-progress offline: simulated mailbox, posts and reposts tick plan steps off.
-- lua tests/test_progress.lua <Syndicator.lua> <AppData.lua> <GoblinGuide.lua>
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
local function clean(v) return (tostring(v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H[^|]*|h", ""):gsub("|h", ""):gsub("|r", "")) end
local planTab
for _, t in ipairs(ns.UI.Tabs()) do if t.key == "plan" then planTab = t end end
local function show(title)
  local head, lines = planTab.build()
  print("--- " .. title)
  for _, tile in ipairs(head.tiles) do io.write("[" .. clean(tile[1]) .. ": " .. clean(tile[2]) .. "] ") end
  print()
  for _, l in ipairs(lines) do
    if l.header then print("  == " .. clean(l.header))
    else print(string.format("   %s %s | %s", l.checkId and (planTab.isChecked(l.checkId) and "[x]" or "[ ]") or "   ",
      clean(l.cells[1]), clean(l.cells[2]))) end
  end
end
local function fire(ev, ...) for _, h in ipairs(handlers) do h(nil, ev, ...) end end
show("start")
-- The test character empties the mailbox.
fire("MAIL_SHOW"); inbox = 0; fire("MAIL_INBOX_UPDATE"); fire("MAIL_CLOSED")
show("after the test character empties the mailbox")
-- The test character posts the planned Rockshard Pellets in two stacks.
local d = GoblinGuideDB.plan.done
local want = d.planned["post:12662"] and d.planned["post:12662"].n
local pellets
for id in pairs(d.planned) do if id:match("^post:") then pellets = pellets or tonumber(id:match("%d+")) end end
print("planned post ids:"); for id, p in pairs(d.planned) do print("  ", id, p.n) end
local id = 0
for k in pairs(d.planned) do local x = k:match("^post:(%d+)") if x then id = tonumber(x) want = d.planned[k].n break end end
hooks.PostCommodity({ id = id }, 1, math.floor(want / 2), 100)
show("after posting half of item " .. id .. " (" .. math.floor(want / 2) .. " of " .. want .. ")")
hooks.PostCommodity({ id = id }, 1, want - math.floor(want / 2), 100)
-- The test character reposts each undercut listing.
local fixRow
for k in pairs(d.planned) do if k == "fix:" .. ME then fixRow = k end end
for _, c in pairs(GoblinGuideDB.chars) do
  if c.name == ME and c.auctions then
    for _, l in ipairs(c.auctions.list) do hooks.PostItem({ id = l.itemID }, 1, 1) end
  end
end
show("after posting the rest and reposting the test character's listings")
-- Untick a step: it comes back and isn't auto-ticked again.
planTab.setChecked("mail:" .. ME, false)
show("after unticking the mailbox step")
print("errors logged:", #GoblinGuideDB.errors)
for _, e in ipairs(GoblinGuideDB.errors) do print("  ", e) end
