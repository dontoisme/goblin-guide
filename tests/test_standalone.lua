-- Goblin Guide on its own: no Syndicator, no TSM, no Goldwright. Its own
-- inventory record, Auctionator prices only, guessed sell amounts, and the
-- setup checklist. Synthetic data; run from the addon folder:
--   lua tests/test_standalone.lua
local handlers = {}
local function stub()
  return setmetatable({}, { __index = function(t, k)
    if k == "SetScript" then return function(self, name, fn) if name == "OnEvent" then handlers[#handlers + 1] = fn end end end
    if k == "GetWidth" then return function() return 140 end end
    if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
    if k == "CreateFontString" or k == "CreateTexture" or k == "GetFontString" then return function() return stub() end end
    return function() return nil end
  end })
end
CreateFrame = function() return stub() end
UIParent = stub(); Minimap = stub(); UISpecialFrames = {}; tinsert = table.insert
GameTooltip = stub(); GetBuildInfo = function() return "1.60.1", "71139", "", 16001 end
local me = "Grizzle"
UnitName = function() return me end; GetRealmName = function() return "" end
UnitFactionGroup = function() return "Alliance" end; UnitClass = function() return "Warrior", "WARRIOR" end
UnitLevel = function() return 20 end; GetMoney = function() return 52000 end; GetTime = os.clock
C_Timer = { After = function(_, fn) fn() end }
SlashCmdList = {}; wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
IsShiftKeyDown = function() return false end; time = os.time; date = os.date; InCombatLockdown = function() return false end
local STACK = { [2589] = 20, [2318] = 20, [2770] = 20, [6948] = 1 }
local VENDOR = { [4865] = 300, [5498] = 250 }
GetItemInfo = function(id) return "item" .. id, nil, 1, nil, nil, nil, nil, STACK[id] or 1, nil, nil, VENDOR[id] or 0 end
local hooks = {}
hooksecurefunc = function(a, b, c) if type(a) == "string" then hooks[a] = b else hooks[b] = c end end
SendMail = function() end
local sendItems = {}
GetSendMailItem = function(i) local it = sendItems[i] if it then return "item", it[1], nil, it[2], 1 end end
GetSendMailItemLink = function(i) return sendItems[i] and ("|Hitem:" .. sendItems[i][1] .. "|h") or nil end
GetProfessions = function() return nil end

-- Containers: 0-4 bags, 6-7 bank tabs.
Enum = { BagIndex = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5,
                      CharacterBankTab_1 = 6, CharacterBankTab_2 = 7 } }
local slots = {
  [0] = { { itemID = 2589, stackCount = 20 }, { itemID = 2589, stackCount = 15 }, { itemID = 2318, stackCount = 12 },
          { itemID = 6948, stackCount = 1, isBound = true },
          { itemID = 4865, stackCount = 5, quality = 0 }, { itemID = 5498, stackCount = 2, quality = 0 } },
  [6] = { { itemID = 2770, stackCount = 40 } },
}
C_Container = {
  GetContainerNumSlots = function(bag) return slots[bag] and 16 or 0 end,
  GetContainerItemInfo = function(bag, slot)
    local it = slots[bag] and slots[bag][slot]
    if it then return { itemID = it.itemID, stackCount = it.stackCount, isBound = it.isBound, quality = it.quality or 1,
                        hyperlink = "|Hitem:" .. it.itemID .. "|h" } end
  end,
}
-- Auctionator knows Linen, Light Leather and Copper Ore.
local AH = { [2589] = 30, [2318] = 150, [2770] = 40 }
Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return AH[id] end } } }

GoblinGuideDB = nil
local ns = {}
for _, f in ipairs({ "Data/Cooldowns.lua", "Data/Liquidity.lua", "Data/Plan.lua", "Data/Calendar.lua", "Core.lua", "Patches.lua",
  "UI.lua", "Characters.lua", "Inventory.lua", "Probe.lua", "Prices.lua", "Auctions.lua", "Assets.lua", "PriceHistory.lua",
  "Market.lua", "Ledger.lua", "Methods.lua", "Plan.lua", "Progress.lua", "Setup.lua", "Minimap.lua" }) do
  assert(loadfile(f))("GoblinGuide", ns)
end
local function fire(ev, ...) for _, h in ipairs(handlers) do h(nil, ev, ...) end end
local function clean(v) return (tostring(v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H[^|]*|h", ""):gsub("|h", ""):gsub("|r", "")) end
local fails = 0
local function check(ok, what) print((ok and "ok   " or "FAIL ") .. what) if not ok then fails = fails + 1 end end

fire("ADDON_LOADED", "GoblinGuide")
fire("PLAYER_LOGIN")
fire("PLAYER_ENTERING_WORLD")
local c = GoblinGuideDB.chars["Grizzle-Alliance"]
c.professions = { Tailoring = { skill = 60, max = 75, skillLine = 197 }, Skinning = { skill = 70, max = 75, skillLine = 393 } }

check(ns.InventorySource() == "Goblin Guide", "inventory source is Goblin Guide's own without Syndicator")
local h = ns.Holdings()
check(h[2589] and h[2589].count == 35, "bags read: 35 Linen Cloth")
check(h[6948] and h[6948].bound == 1 and h[6948].count == 0, "bound item kept out of the sellable count")
check(not h[2770], "bank not read before it's opened")

-- Setup checklist before visiting anything.
local rows, open = ns.SetupChecks()
for _, r in ipairs(rows) do print("  SETUP", r.done and "ok" or (r.todo and "todo" or "-"), r.who, r.text) end
check(open == 3, "3 things to do: bank, mailbox, Tailoring window (got " .. open .. ")")
local row = ns.SetupRow()
check(row and row.text:find("3 left"), "setup row in the plan: " .. clean(row and row.text))

-- Plan with guessed sell amounts.
local plan = ns.BuildPlan({ minutes = 30 })
local posts = {}
for _, s in ipairs(plan.steps) do
  print("  STEP", s.section, clean(s.text))
  if s.section == "Post" and s.itemID then posts[s.itemID] = s end
end
local planTab
for _, t in ipairs(ns.UI.Tabs()) do if t.key == "plan" then planTab = t end end
local _, lines = planTab.build()
local firstText
for _, l in ipairs(lines) do if l.cells then firstText = clean(table.concat(l.cells, " ")) break end end
print("  FIRST ROW", firstText)
check(firstText and firstText:find("Setup: 3 left"), "setup row is the plan tab's first row")
check(posts[2589] and posts[2589].n == 20, "Linen: posts one stack (20) as a test")
check(posts[2318] and posts[2318].n == 12, "Light Leather: posts all 12 (less than a stack)")
local why = posts[2589] and table.concat(posts[2589].why, " ") or ""
check(why:find("no sales data"), "post explains the amount is a guess")

-- Bank, mailbox, profession window.
fire("BANKFRAME_OPENED")
check(ns.Holdings()[2770] and ns.Holdings()[2770].count == 40, "bank read when opened: 40 Copper Ore")
GetInboxNumItems = function() return 1 end
GetInboxItem = function(m, a) if a == 1 then return "Light Leather", 2318, nil, 8, 1 end end
GetInboxItemLink = function() return "|Hitem:2318|h" end
fire("MAIL_INBOX_UPDATE")   -- not open yet: ignored
check(GoblinGuideDB.chars["Grizzle-Alliance"].inv.at.mail == nil, "mail ignored until the mailbox opens")
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE")
local _, mail = ns.Holdings()
check(ns.Holdings()[2318].count == 20 and mail.Grizzle == 8, "mailbox read: 8 more Light Leather")
c.recipes.Tailoring = { synced = os.time(), count = 12, list = {} }
local _, open2 = ns.SetupChecks()
check(open2 == 0 and ns.SetupRow() == nil, "all done: the setup row goes away")

-- Mail to your own alt shows up in their mailbox at once.
GoblinGuideDB.chars["Fizzwick-Alliance"] = { name = "Fizzwick", professions = {}, recipes = {}, cooldowns = {}, money = 0 }
sendItems = { { 2589, 20 } }
hooks.SendMail("Fizzwick", "cloth", "")
local h3 = ns.Holdings()
check(h3[2589].holders.Fizzwick == 20, "mail to an alt counts in their mailbox right away")
local _, open3 = ns.SetupChecks()
check(open3 == 2, "new alt: bank and mailbox to do (got " .. open3 .. ")")

-- Assets without Syndicator.
local a = ns.ComputeAssets()
check(a and a.total.gold == 52000 and #a.chars == 2, "assets: gold and both characters")

-- Vendor list ticks off as you sell.
local vstep
for _, st in ipairs(ns.BuildPlan({ minutes = 30 }).steps) do if st.id == "vendor" then vstep = st end end
check(vstep ~= nil, "vendor step planned for the junk")
local function vrows()
  local head, out = vstep.detail.build()
  local t = {}
  for _, l in ipairs(out) do t[#t + 1] = clean(l.header or table.concat(l.cells, " | ")) end
  return t, head
end
table.remove(slots[0], 5)   -- sell the 5 x item4865
fire("BAG_UPDATE_DELAYED")
local after, head = vrows()
for _, l in ipairs(after) do print("  VENDOR", l) end
check(after[3] and after[3]:find("item4865") and after[3]:find("sold"), "sold row is greyed with a tick, at the bottom")
check(after[1]:find("left of"), "header shows what's left: " .. after[1])
table.remove(slots[0], 5)   -- and the 2 x item5498
fire("BAG_UPDATE_DELAYED")
after, head = vrows()
check(after[1]:find("all sold"), "all sold: " .. after[1])

-- No Auctionator either: prices from your own AH log.
Auctionator = nil
ns.ClearPriceCache()
local today = math.floor(os.time() / 86400)
GoblinGuideDB.priceLog = {
  [2589] = { [today] = 28, [today - 1] = 5, [today - 2] = 32, [today - 3] = 1 },   -- median of last 3 = 28
  [2318] = { [today - 2] = 160 },                                                  -- 2 days old
  [2770] = { [today - 9] = 45 },                                                   -- too old
}
local pl = ns.ItemPrice(2589)
check(pl.net == math.floor(28 * 0.95) and pl.source == "your AH log (today)", "Linen priced from the log's median: " .. tostring(pl.source))
check(ns.ItemPrice(2318).source == "your AH log (2 days ago)", "Light Leather: 2-day-old log price")
check(ns.ItemPrice(2770).net == nil, "a 9-day-old price is too old")
local rows2 = ns.SetupChecks()
local priceRow
for _, r in ipairs(rows2) do if r.text:find("^Prices") then priceRow = r end end
check(priceRow and priceRow.done and priceRow.text == "Prices: your AH log (2 items)", "setup shows the log as the price source: " .. (priceRow and priceRow.text or "?"))
local plan2 = ns.BuildPlan({ minutes = 30 })
local leather
for _, st in ipairs(plan2.steps) do if st.section == "Post" and st.itemID == 2318 then leather = st end end
check(leather and table.concat(leather.why, " "):find("price from your AH log"), "post step names the log as its price")

-- Post list: progress shows inline, and each character ticks off in the detail.
ns.Progress.Log().posts.Grizzle = { [2589] = 8 }
local _, lines2 = planTab.build()
local linenRow
for _, l in ipairs(lines2) do if l.cells and clean(l.cells[2]):find("item2589") then linenRow = clean(l.cells[2]) end end
print("  POSTROW", linenRow)
check(linenRow and linenRow:find("8 of 20 posted"), "plan row shows posting progress")
local pstep
for _, st in ipairs(ns.BuildPlan({ minutes = 30 }).steps) do if st.id == "post:2589:Grizzle" then pstep = st end end
local _, prow = pstep.detail.build()
check(clean(prow[1].cells[4]):find("8 posted"), "post detail: partly posted: " .. clean(prow[1].cells[4]))
ns.Progress.Log().posts.Grizzle[2589] = 20
_, prow = pstep.detail.build()
check(clean(prow[1].cells[4]):find("posted 20") and prow[1].dim, "post detail: ticked and greyed when posted")

-- Payouts: a sale heard in chat, confirmed at the AH, arriving, collected.
ERR_AUCTION_SOLD_S = "A buyer has been found for your auction of %s."
local key = "Grizzle-Alliance"
GoblinGuideDB.chars[key].auctions = { time = os.time(), list = {
  { itemID = 2318, link = "|cffffffff|Hitem:2318|h[Light Leather]|h|r", qty = 12, unit = 150, status = 0 } } }
local t0 = os.time()
time = function() return t0 end
fire("CHAT_MSG_SYSTEM", "A buyer has been found for your auction of Light Leather.")
local ps = ns.PayoutSummary()
check(#ps.list == 1 and ps.list[1].dueAt == t0 + 3600 and ps.list[1].money == math.floor(150 * 12 * 0.95),
  "sale heard in chat: payout due in an hour, money from the listing")
local prow2 = ns.PayoutRow()
print("  PAYROW", clean(prow2.text))
check(prow2.text:find("on the way") and prow2.text:find("1h 0m"), "plan row counts down")
C_AuctionHouse = { GetNumOwnedAuctions = function() return 1 end,
  GetOwnedAuctionInfo = function() return { itemKey = { itemID = 2318 }, itemLink = "|cffffffff|Hitem:2318|h[Light Leather]|h|r",
    quantity = 12, buyoutAmount = 1800, status = 1, timeLeftSeconds = 3000, auctionID = 77 } end,
  PostCommodity = function() end, PostItem = function() end }
time = function() return t0 + 300 end
fire("OWNED_AUCTIONS_UPDATED")
ps = ns.PayoutSummary()
check(#ps.list == 1 and ps.list[1].exact and ps.list[1].dueAt == t0 + 300 + 3000 and ps.list[1].money == math.floor(1800 * 0.95),
  "AH visit confirms it: exact time, no duplicate")
for _, t in ipairs(ns.UI.Tabs()) do if t.key == "auctions" then
  local head, out = t.build("sold")
  for _, l in ipairs(out) do print("  AUCTIONS", clean(l.header or table.concat(l.cells, " | "))) end
  check(out[2] and clean(out[2].cells[4]):find("Grizzle"), "Auctions tab lists the payout")
end end
time = function() return t0 + 3400 end
local printed = {}
local oldPrint = print
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") oldPrint(...) end
-- The payout ticker also runs shortly after login:
fire("PLAYER_LOGIN")
print = oldPrint
local said = table.concat(printed, "\n")
check(said:find("in Grizzle's mailbox"), "chat says when it reaches the mailbox")
ps = ns.PayoutSummary()
check(ps.inMail == math.floor(1800 * 0.95) and not ps.next, "now counted as in the mailbox")
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE"); fire("MAIL_CLOSED")
check(#ns.PayoutSummary().list == 0 and ns.PayoutRow() == nil, "cleared once the mailbox is opened")

-- Expiry: one listing ends in 2h, one already expired; far-off ones stay quiet.
local t1 = t0 + 4000
time = function() return t1 end
GoblinGuideDB.chars[key].auctions = { time = t1, list = {
  { itemID = 2589, link = "|cffffffff|Hitem:2589|h[Linen Cloth]|h|r", qty = 20, unit = 30, status = 0, endsAt = t1 + 2 * 3600 },
  { itemID = 2318, link = "|cffffffff|Hitem:2318|h[Light Leather]|h|r", qty = 5, unit = 150, status = 0, endsAt = t1 - 600 },
  { itemID = 2770, link = "|cffffffff|Hitem:2770|h[Copper Ore]|h|r", qty = 10, unit = 40, status = 0, endsAt = t1 + 20 * 3600 } } }
local er = ns.ExpiryRow()
print("  EXPROW", er and clean(er.text))
check(er and er.text:find("1 back in Grizzle's mailbox") and er.text:find("20 Linen Cloth") and er.text:find("2h 0m"),
  "plan row: expired one back in the mail, next ending with its countdown")
for _, t in ipairs(ns.UI.Tabs()) do if t.key == "auctions" then
  local head, out = t.build("expiring")
  for _, l in ipairs(out) do print("  ENDING", clean(l.header or table.concat(l.cells, " | "))) end
  local names = {}
  for _, l in ipairs(out) do if l.cells then names[#names + 1] = clean(l.cells[1]) .. "=" .. clean(l.cells[7]) end end
  local joined = table.concat(names, " ")
  check(joined:find("%[Light Leather%]=in mail") and joined:find("%[Linen Cloth%]=2h 0m") and not joined:find("Copper"),
    "ending-soon filter: expired and within 3h, not the 20h one")
  check(clean(head.tiles[1][2]):find("1 expired"), "listings tile flags the expiry: " .. clean(head.tiles[1][2]))
end end
printed = {}
print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") oldPrint(...) end
fire("PLAYER_LOGIN")
print = oldPrint
check(table.concat(printed, " "):find("Expired, back in Grizzle's mailbox: 5 Light Leather"), "chat says when a listing expires")
fire("MAIL_SHOW"); fire("MAIL_INBOX_UPDATE"); fire("MAIL_CLOSED")
local left = GoblinGuideDB.chars[key].auctions.list
check(#left == 2 and #ns.ExpirySummary().back == 0, "opening the mailbox clears the expired listing")
time = os.time

print(fails == 0 and "ALL OK" or (fails .. " FAILED"))
os.exit(fails == 0 and 0 or 1)
