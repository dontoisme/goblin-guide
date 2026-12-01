-- Your own auctions, with the prices you're asking. The game reports them when
-- the AH's Auctions tab is opened (OWNED_AUCTIONS_UPDATED); Goblin Guide only
-- listens, it never queries or cancels.
--
-- buyoutAmount is per unit for stackables (Auctionator compares it straight to
-- commodity unit prices) and per item otherwise, so unit = buyoutAmount.
--
-- /gg auctions compares each listing with TSM's hourly realm data:
--   cheapest      your price is at or below the lowest listing TSM saw
--   undercut      someone listed lower (TSM's lowest is below yours)
--   high          more than 25% above market value: may not sell
-- TSM is hourly, so for a live check use Auctionator's Cancelling tab.
local ADDON, ns = ...

local M = { events = { OWNED_AUCTIONS_UPDATED = true, AUCTION_HOUSE_SHOW = true,
  CHAT_MSG_SYSTEM = true, MAIL_SHOW = true, MAIL_CLOSED = true, MAIL_INBOX_UPDATE = true } }
ns.modules.Auctions = M

local HIGH = 1.25   -- "high" when asking more than this times market value

local function Save()
  local api = C_AuctionHouse
  if not (api and api.GetNumOwnedAuctions and api.GetOwnedAuctionInfo) then return end
  local list = {}
  for i = 1, api.GetNumOwnedAuctions() or 0 do
    local a = api.GetOwnedAuctionInfo(i)
    if a and a.itemKey then
      list[#list + 1] = {
        itemID = a.itemKey.itemID, link = a.itemLink, qty = a.quantity or 1, auctionID = a.auctionID,
        unit = a.buyoutAmount, bid = a.bidAmount, status = a.status,   -- status 1 = sold
        endsAt = a.timeLeftSeconds and (time() + a.timeLeftSeconds) or nil,
      }
    end
  end
  ns.Char().auctions = { time = time(), list = list }
  if ns.SyncPayouts then ns.SyncPayouts(ns.CharKey(), list) end
end

-------------------------------------------------------------------------------
-- Payouts: when the gold from a sale reaches the mailbox, so you don't have to
-- be at the AH to know. A sale pays out an hour later (seen 2026-12-01: sold
-- listings report under 60 minutes left, counting down to the mail).
--   at the AH    sold listings give the exact time
--   anywhere     "A buyer has been found for your auction of X" in chat:
--                the sale time + payoutDelay, refined at the next AH visit
-- A payout is cleared once that character opens the mailbox after it arrived.
-- ns.db.payouts = { { char, itemID, name, qty, money, dueAt, exact, auctionID, told } }
-------------------------------------------------------------------------------

local function Payouts()
  ns.db.payouts = ns.db.payouts or {}
  return ns.db.payouts
end

local function NameOf(link) return link and link:match("%[(.-)%]") end

function ns.SyncPayouts(key, list)
  local cut = ns.Data.liquidity.ahCut
  local pays = Payouts()
  for _, l in ipairs(list) do
    if l.status == 1 and l.endsAt and l.endsAt > time() - 60 then
      local money = l.unit and math.floor(l.unit * (1 - cut)) or nil   -- sold: unit is the whole listing
      local match
      for _, p in ipairs(pays) do
        if p.char == key and l.auctionID and p.auctionID == l.auctionID then match = p break end
      end
      if not match then
        -- A sale first heard about in chat: the closest unconfirmed one of this item.
        local best
        for _, p in ipairs(pays) do
          if p.char == key and not p.exact and p.itemID == l.itemID and math.abs(p.dueAt - l.endsAt) < 20 * 60
             and (not best or math.abs(p.dueAt - l.endsAt) < math.abs(best.dueAt - l.endsAt)) then
            best = p
          end
        end
        match = best
      end
      if not match then
        match = { char = key }
        pays[#pays + 1] = match
      end
      match.itemID, match.name, match.qty = l.itemID, NameOf(l.link) or match.name, l.qty
      match.money, match.dueAt, match.exact, match.auctionID = money or match.money, l.endsAt, true, l.auctionID
    end
  end
end

-- "A buyer has been found for your auction of %s."
local soldPattern
local function SoldPattern()
  if soldPattern == nil then
    local fmt = ERR_AUCTION_SOLD_S
    soldPattern = fmt and ("^" .. fmt:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1"):gsub("%%%%s", "(.+)") .. "$") or false
  end
  return soldPattern or nil
end

local function HeardSale(msg)
  local pat = SoldPattern()
  local name = pat and msg and msg:match(pat)
  if not name then return end
  local key = ns.CharKey()
  local itemID = ns.ItemIDByName and ns.ItemIDByName(name, key)
  -- Estimate the gold from this character's listing of it (the whole listing).
  local qty, money
  local c = ns.db.chars[key]
  for _, l in ipairs(c and c.auctions and c.auctions.list or {}) do
    if l.status ~= 1 and (l.itemID == itemID or NameOf(l.link) == name) then
      qty = l.qty
      money = l.unit and math.floor(l.unit * (l.qty or 1) * (1 - ns.Data.liquidity.ahCut))
      itemID = itemID or l.itemID
      break
    end
  end
  local pays = Payouts()
  pays[#pays + 1] = { char = key, itemID = itemID, name = name, qty = qty, money = money,
                      dueAt = time() + ns.Data.liquidity.payoutDelay, exact = false }
  if ns.UI.IsShown() then ns.UI.Refresh() end
end

local mailOpen = false
local function MailboxSeen()
  if not mailOpen then return end
  local key, now = ns.CharKey(), time()
  local keep = {}
  for _, p in ipairs(Payouts()) do
    if not (p.char == key and p.dueAt <= now) then keep[#keep + 1] = p end
  end
  ns.db.payouts = keep
  -- Expired listings came back in this mail: they're off the AH now.
  local c = ns.db.chars[key]
  if c and c.auctions and c.auctions.list then
    local list = {}
    for _, l in ipairs(c.auctions.list) do
      if l.status == 1 or not l.endsAt or l.endsAt > now then list[#list + 1] = l end
    end
    c.auctions.list = list
  end
end

local function Short(key) return key and key:match("^[^%-]+") or "?" end

local function Clock(t) return date("%H:%M", t) end
local function Wait(t)
  local s = t - time()
  if s <= 0 then return "now" end
  local m = math.ceil(s / 60)
  return m >= 60 and string.format("%dh %dm", math.floor(m / 60), m % 60) or (m .. "m")
end
ns.PayoutWait = Wait

-- { list = sorted by dueAt, onWay, inMail (copper), next = first payout still on the way }
function ns.PayoutSummary()
  local now, cutoff = time(), time() - 30 * 86400   -- mail keeps 30 days
  local keep, list = {}, {}
  for _, p in ipairs(Payouts()) do
    if p.dueAt > cutoff then keep[#keep + 1] = p; list[#list + 1] = p end
  end
  ns.db.payouts = keep
  table.sort(list, function(a, b) return a.dueAt < b.dueAt end)
  local out = { list = list, onWay = 0, inMail = 0 }
  for _, p in ipairs(list) do
    if p.dueAt > now then
      out.onWay = out.onWay + (p.money or 0)
      out.next = out.next or p
    else
      out.inMail = out.inMail + (p.money or 0)
    end
  end
  return out
end

local function What(p)
  return string.format("%s%s", p.qty and (p.qty .. " ") or "", p.name or (p.itemID and ns.ItemLabel(p.itemID)) or "?")
end

-- Listings that end soon, and expired ones waiting in a mailbox (an expired
-- listing goes straight back to the mail). Times come from the listings saved
-- at your last AH visit, so they count down anywhere.
-- { soon = { {char, l} } sorted by endsAt, back = { {char, l} }, next }
function ns.ExpirySummary()
  local now = time()
  local out = { soon = {}, back = {} }
  for key, c in pairs(ns.db.chars) do
    for _, l in ipairs(c.auctions and c.auctions.list or {}) do
      if l.status ~= 1 and l.endsAt then
        if l.endsAt > now then out.soon[#out.soon + 1] = { char = key, l = l }
        else out.back[#out.back + 1] = { char = key, l = l } end
      end
    end
  end
  table.sort(out.soon, function(a, b) return a.l.endsAt < b.l.endsAt end)
  table.sort(out.back, function(a, b) return a.l.endsAt < b.l.endsAt end)
  out.next = out.soon[1]
  return out
end

local function ListingName(l)
  return string.format("%d %s", l.qty or 1, NameOf(l.link) or (l.itemID and ns.ItemLabel(l.itemID)) or "?")
end

-- The plan's Collect row for expiries: listings back in a mailbox, and the
-- next one to end within soonHours.
function ns.ExpiryRow()
  local e = ns.ExpirySummary()
  local soonLimit = time() + ns.Data.liquidity.expirySoonHours * 3600
  local soon = {}
  for _, x in ipairs(e.soon) do if x.l.endsAt <= soonLimit then soon[#soon + 1] = x end end
  if #e.back == 0 and #soon == 0 then return nil end
  local bits, byChar, order = {}, {}, {}
  for _, x in ipairs(e.back) do
    local who = Short(x.char)
    if not byChar[who] then byChar[who] = 0; order[#order + 1] = who end
    byChar[who] = byChar[who] + 1
  end
  for _, who in ipairs(order) do
    bits[#bits + 1] = string.format("%d back in %s's mailbox", byChar[who], who)
  end
  if soon[1] then
    bits[#bits + 1] = string.format("next ends: %s (%s) at %s (%s)", ListingName(soon[1].l), Short(soon[1].char),
      Clock(soon[1].l.endsAt), Wait(soon[1].l.endsAt))
  end
  local why = { "Expiring listings", "An expired listing goes back to the mailbox; post it again or sell it elsewhere." }
  for _, x in ipairs(e.back) do
    if #why > 9 then break end
    why[#why + 1] = string.format("%s: %s, back in the mailbox", Short(x.char), ListingName(x.l))
  end
  for _, x in ipairs(soon) do
    if #why > 12 then break end
    why[#why + 1] = string.format("%s: %s ends at %s (%s)", Short(x.char), ListingName(x.l), Clock(x.l.endsAt), Wait(x.l.endsAt))
  end
  why[#why + 1] = "Click for the list."
  return { section = "Collect", id = "expiring", info = true, gold = 0, minutes = 0,
           text = "Expiring: " .. table.concat(bits, "; "), why = why,
           onClick = function() ns.UI.Open("auctions", "expiring") end }
end

-- Says in chat when a payout reaches a mailbox (also ones that arrived while
-- you were logged out), and keeps an open Auctions tab counting down.
local function Tick()
  local now, told = time(), {}
  for _, p in ipairs(Payouts()) do
    if p.dueAt <= now and not p.told then
      p.told = true
      local who = Short(p.char)
      told[who] = told[who] or { money = 0, items = {} }
      told[who].money = told[who].money + (p.money or 0)
      told[who].items[#told[who].items + 1] = What(p)
    end
  end
  for who, t in pairs(told) do
    ns.Print(string.format("%s from %s is in %s's mailbox.", t.money > 0 and ns.Money(t.money) or "Gold",
      table.concat(t.items, ", "), who))
  end
  local back = {}
  for _, x in ipairs(ns.ExpirySummary().back) do
    if not x.l.told then
      x.l.told = true
      local who = Short(x.char)
      back[who] = back[who] or {}
      back[who][#back[who] + 1] = ListingName(x.l)
      told[who] = told[who] or true
    end
  end
  for who, items in pairs(back) do
    ns.Print(string.format("Expired, back in %s's mailbox: %s.", who, table.concat(items, ", ")))
  end
  if next(told) and ns.UI.IsShown() then ns.UI.Refresh()
  elseif ns.UI.IsShown("auctions") then ns.UI.Refresh() end
end

function M.OnLogin()
  if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(20, function() ns.Safe("payouts", Tick) end) end
  C_Timer.After(8, function() ns.Safe("payouts", Tick) end)
end

-- The plan's Collect row while gold is on the way or waiting in a mailbox.
function ns.PayoutRow()
  local s = ns.PayoutSummary()
  if #s.list == 0 then return nil end
  local Money, bits = ns.Money, {}
  local mailChars, seen = {}, {}
  for _, p in ipairs(s.list) do
    if p.dueAt <= time() and not seen[p.char] then seen[p.char] = true; mailChars[#mailChars + 1] = Short(p.char) end
  end
  if s.inMail > 0 or #mailChars > 0 then
    bits[#bits + 1] = string.format("%s waiting in %s's mailbox", Money(s.inMail), table.concat(mailChars, ", "))
  end
  if s.next then
    bits[#bits + 1] = string.format("%s on the way, next %s at %s (%s)", Money(s.onWay), Short(s.next.char),
      Clock(s.next.dueAt), Wait(s.next.dueAt))
  end
  local why = { "Payouts", "Sold auctions pay out an hour after the sale." }
  for i, p in ipairs(s.list) do
    if i > 8 then why[#why + 1] = string.format("... and %d more", #s.list - 8) break end
    why[#why + 1] = string.format("%s: %s  %s  %s", Short(p.char), What(p), p.money and Money(p.money) or "?",
      p.dueAt <= time() and "in the mailbox" or ("at " .. Clock(p.dueAt) .. (p.exact and "" or " (about)")))
  end
  why[#why + 1] = "Click for the list."
  return { section = "Collect", id = "payouts", info = true, gold = 0, minutes = 0,
           text = "Payouts: " .. table.concat(bits, "; "), why = why,
           onClick = function() ns.UI.Open("auctions", "sold") end }
end

-- Open an item in the auction house's Buy view, so your listing shows among
-- everyone else's. Addons can't open the AH themselves (only talking to an
-- auctioneer does), so when it's closed the item waits until it opens.
local pendingItem

local function Search(itemID)
  local name = ns.ItemLabel(itemID)
  local ok = pcall(AuctionHouseFrame.SelectBrowseResult, AuctionHouseFrame, {
    itemKey = C_AuctionHouse.MakeItemKey(itemID), minPrice = 0, totalQuantity = 0, containsOwnerItem = true,
  })
  if not ok and AuctionHouseFrame.SearchBar then
    -- Fallback: type the name into the AH search box.
    local plain = name:match("%[(.-)%]") or name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    ok = pcall(function()
      AuctionHouseFrame.SearchBar:SetSearchText(plain)
      AuctionHouseFrame.SearchBar:StartSearch()
    end)
  end
  if not ok then ns.Print("Couldn't open " .. name .. " in the auction house; search for it by name.") end
end

function ns.ShowInAH(itemID)
  if AuctionHouseFrame and AuctionHouseFrame:IsShown() then
    Search(itemID)
  else
    pendingItem = itemID
    ns.Print("Talk to an auctioneer: Goblin Guide will open " .. ns.ItemLabel(itemID) .. " when the auction house opens.")
  end
end

function M.OnEvent(event, msg)
  if event == "OWNED_AUCTIONS_UPDATED" then
    Save()
  elseif event == "CHAT_MSG_SYSTEM" then
    HeardSale(msg)
  elseif event == "MAIL_SHOW" then
    mailOpen = true
  elseif event == "MAIL_CLOSED" then
    MailboxSeen()
    mailOpen = false
  elseif event == "MAIL_INBOX_UPDATE" then
    MailboxSeen()
  elseif event == "AUCTION_HOUSE_SHOW" and pendingItem then
    local id = pendingItem
    pendingItem = nil
    C_Timer.After(0.5, function() ns.Safe("open in AH", Search, id) end)   -- let the AH frame finish opening
  end
end

local function TSM(source, itemID, link)
  local api = TSM_API
  if type(api) ~= "table" or not api.GetCustomPriceValue then return nil end
  local key = "i:" .. itemID
  if link and api.ToItemString then
    local ok, s = pcall(api.ToItemString, link)
    if ok and s then key = s end
  end
  local ok, v = pcall(api.GetCustomPriceValue, source, key)
  return ok and type(v) == "number" and v > 0 and v or nil
end

-- Summary of every character's saved listings, used by /gg auctions and /gg assets.
function ns.AuctionSummary()
  local cut = ns.Data.liquidity.ahCut
  local out = { chars = {}, asking = 0, soldPending = 0, listings = 0 }
  for key, c in pairs(ns.db.chars) do
    local a = c.auctions
    if a and a.list and #a.list > 0 then
      local entry = { key = key, time = a.time, lines = {} }
      local short = key:match("^[^%-]+")
      local posted = ns.db.lastPost and ns.db.lastPost[short] or {}
      for _, l in ipairs(a.list) do
        -- Active listings report a per-unit price; sold ones (status 1) report
        -- the whole listing's total (seen 2026-12-01: 300 Rockshard Pellets
        -- "1g 44s" = 48c each; 2 Scrolls of Intellect IV "11s 76c" = the 5s 88c
        -- each the sale mail paid).
        local total = l.unit and (l.status == 1 and l.unit or l.unit * l.qty)
        local net = total and math.floor(total * (1 - cut)) or 0
        local line = { l = l, net = net, each = total and total / math.max(l.qty or 1, 1) }
        if l.status == 1 then
          line.state = "sold"
          out.soldPending = out.soldPending + net
        else
          out.listings = out.listings + 1
          out.asking = out.asking + net
          local low = TSM("DBMinBuyout", l.itemID, l.link)
          local live = ns.live and ns.live[l.itemID]
          if live and time() - live.at < 3 * 3600 then low = live.price; line.lowLive = true end
          local market = TSM("DBMarket", l.itemID, l.link)
          line.low, line.market = low, market
          line.spd = TSM("DBRegionSoldPerDay", l.itemID, l.link)
          local fresh = line.lowLive and ns.live[l.itemID].at or ns.loginTime or math.huge
          if l.unit and low and low < l.unit and (posted[l.itemID] or 0) >= fresh then
            -- Posted since TSM's data was loaded: you saw the live price, TSM didn't.
            line.state = "reposted"
          elseif l.unit and low and low < l.unit then
            line.state = "undercut"
          elseif l.unit and market and l.unit > market * HIGH then
            line.state = "high"
          elseif l.unit and low then
            line.state = "cheapest"
          else
            line.state = "unknown"
          end
        end
        entry.lines[#entry.lines + 1] = line
      end
      out.chars[#out.chars + 1] = entry
    end
  end
  return out
end

local STATE = {
  sold = "|cff00ff00sold, gold in mail|r",
  cheapest = "|cff00ff00cheapest|r",
  undercut = "|cffff5555undercut|r",
  reposted = "|cff00ff00reposted|r",
  high = "|cffffd100high|r",
  unknown = "|cffaaaaaano TSM price|r",
}

local function Left(endsAt)
  if not endsAt then return "" end
  if endsAt <= time() then return " expired" end
  return " " .. ns.PayoutWait(endsAt) .. " left"
end

ns.chat.auctions = function()
  local s = ns.AuctionSummary()
  local money = ns.Money
  if #s.chars == 0 then
    ns.Print("no listings recorded yet. Open the AH's Auctions tab on each character once.")
    return
  end
  ns.Print(string.format("%d listings, %s after the cut if they all sell.  Sold, gold waiting in mail: %s.",
    s.listings, money(s.asking), money(s.soldPending)))
  for _, e in ipairs(s.chars) do
    print(string.format("  %s  |cffaaaaaa(seen %s)|r", e.key, date("%m-%d %H:%M", e.time)))
    for _, line in ipairs(e.lines) do
      local l = line.l
      local vs = ""
      if line.state ~= "sold" then
        local bits = {}
        if line.low then bits[#bits + 1] = "lowest " .. money(line.low) end
        if line.market then bits[#bits + 1] = "market " .. money(line.market) end
        if line.spd then bits[#bits + 1] = line.spd .. "/day region" end
        if #bits > 0 then vs = "  |cffaaaaaa" .. table.concat(bits, ", ") .. "|r" end
      end
      print(string.format("    %s x%d @ %s  %s%s%s", l.link or ("item " .. l.itemID), l.qty,
        l.unit and money(l.unit) or "?", STATE[line.state], line.state == "sold" and "" or Left(l.endsAt), vs))
    end
  end
  print("  TSM prices are hourly; Auctionator's Cancelling tab checks live and cancels undercut listings.")
end

-------------------------------------------------------------------------------
-- Auctions tab
-------------------------------------------------------------------------------

local function PayoutTile()
  local p = ns.PayoutSummary()
  local money = ns.Money
  local value = p.next and (money(p.onWay) .. "  |cffaaaaaa" .. ns.PayoutWait(p.next.dueAt) .. "|r")
    or (p.inMail > 0 and ("|cff00ff00" .. money(p.inMail) .. " in mail|r")) or money(0)
  return { "Payouts", value, { "Payouts", "Sold auctions pay out an hour after the sale.",
    "On the way: " .. money(p.onWay) .. (p.next and (", next at " .. date("%H:%M", p.next.dueAt)) or ""),
    "In mailboxes: " .. money(p.inMail), "Click to list them." }, "sold" }
end

-- Payout rows, soonest first: shown at the top, or alone with the Payouts filter.
local function PayoutLines(filter)
  local out = {}
  if filter and filter ~= "sold" then return out end
  local p = ns.PayoutSummary()
  if #p.list == 0 then
    if filter == "sold" then out[1] = { header = "No sales waiting to pay out." } end
    return out
  end
  local money, now = ns.Money, time()
  out[#out + 1] = { header = "Payouts   |cffaaaaaa" .. money(p.onWay) .. " on the way, " .. money(p.inMail) .. " in mailboxes|r" }
  for _, x in ipairs(p.list) do
    local arrived = x.dueAt <= now
    out[#out + 1] = {
      cells = { x.itemID and ns.ItemLabel(x.itemID) or (x.name or "?"), x.qty or "?",
                x.money and ((x.exact and "" or "~") .. money(x.money)) or "?",
                (arrived and "|cff00ff00in the mailbox|r " or ("|cffffd100" .. date("%H:%M", x.dueAt) .. "|r ")) ..
                  "|cff88ccff" .. (x.char:match("^[^%-]+") or "") .. "|r",
                "", "", arrived and "" or ns.PayoutWait(x.dueAt) },
      itemID = x.itemID,
      why = { "Payout", arrived and "In the mailbox: collect it on " .. (x.char:match("^[^%-]+") or "?") .. "."
                or string.format("Arrives at %s (in %s)%s.", date("%H:%M", x.dueAt), ns.PayoutWait(x.dueAt),
                  x.exact and "" or ", about: heard in chat, exact time at your next AH visit"),
              x.exact and nil or "The amount is the whole listing's price; a partial sale pays less." },
    }
  end
  return out
end

local function ListingsTile(n)
  local e = ns.ExpirySummary()
  local value = tostring(n)
  if #e.back > 0 then value = value .. "  |cffff5555" .. #e.back .. " expired|r"
  elseif e.next then value = value .. "  |cffaaaaaa" .. ns.PayoutWait(e.next.l.endsAt) .. "|r" end
  return { "Listings", value, { "Listings", "Active listings, from your last AH visit on each character.",
    e.next and string.format("Next to end: %s at %s (in %s).", ListingName(e.next.l), date("%H:%M", e.next.l.endsAt),
      ns.PayoutWait(e.next.l.endsAt)) or nil,
    #e.back > 0 and (#e.back .. " expired and back in the mail; opening that mailbox clears them.") or nil,
    "Click for listings ending within " .. ns.Data.liquidity.expirySoonHours .. "h, and expired ones." }, "expiring" }
end

local FILTER_TITLE = { undercut = "Undercut", high = "Priced high", sold = "Payouts", expiring = "Ending soon", cheapest = "Cheapest" }

ns.UI.RegisterTab({
  key = "auctions", title = "Auctions", order = 3,
  columns = { { "Item", 250 }, { "Qty", 50, "RIGHT" }, { "Your price", 90, "RIGHT" }, { "Status", 110 },
              { "Lowest", 85, "RIGHT" }, { "Market", 85, "RIGHT" }, { "Left", 70, "RIGHT" } },
  build = function(filter)
    local s = ns.AuctionSummary()
    local money = ns.Money
    if #s.chars == 0 and #ns.PayoutSummary().list == 0 then
      return "No listings recorded yet. Open the AH's Auctions tab once on each character.", {}
    end
    local count = { undercut = 0, high = 0, sold = 0, cheapest = 0, reposted = 0 }
    for _, e in ipairs(s.chars) do
      for _, line in ipairs(e.lines) do count[line.state] = (count[line.state] or 0) + 1 end
    end
    local head = { tiles = {
      ListingsTile(s.listings),
      { "If they all sell", money(s.asking), { "If they all sell", "What you'd receive after the 5% cut." } },
      { "Cheapest", "|cff00ff00" .. (count.cheapest + count.reposted) .. "|r", { "Cheapest", "Nobody is listed below you.",
          count.reposted > 0 and (count.reposted .. " reposted since login: TSM's lowest price is older than your repost.") or nil }, "cheapest" },
      { "Undercut", (count.undercut > 0 and "|cffff5555" or "|cff00ff00") .. count.undercut .. "|r", nil, "undercut" },
      { "Priced high", (count.high > 0 and "|cffffd100" or "") .. count.high .. (count.high > 0 and "|r" or ""),
        { "Priced high", "More than 25% above TSM's market value: may not sell." }, "high" },
      PayoutTile(),
    }, note = "Click a listing to see it in the auction house. Prices are TSM's hourly data; Auctionator's Cancelling tab checks live." }
    local out = PayoutLines(filter)
    for _, e in ipairs(s.chars) do
      local section = {}
      for _, line in ipairs(e.lines) do
        -- Sold listings are shown as payouts above.
        local ends = line.l.endsAt
        local expiring = ends and ends <= time() + ns.Data.liquidity.expirySoonHours * 3600
        if line.state ~= "sold" and (not filter or line.state == filter or (filter == "cheapest" and line.state == "reposted")
            or (filter == "expiring" and expiring)) then
          local l = line.l
          section[#section + 1] = {
            cells = { ns.ItemLabel(l.itemID, l.link), l.qty, line.each and money(line.each) or "?", STATE[line.state],
                      line.low and money(line.low) or "", line.market and money(line.market) or "",
                      (l.endsAt and l.endsAt <= time()) and "|cffff5555in mail|r"
                        or (Left(l.endsAt):gsub(" left", ""):gsub("^ ", "")) },
            itemID = l.itemID,
            onClick = function() ns.ShowInAH(l.itemID) end,
            clickHint = "Click to see it in the auction house.",
            why = { string.format("You receive %s after the cut if it sells.", money(line.net)),
                    line.spd and string.format("Sells ~%d a day across all US Forever houses.", line.spd) or nil,
                    line.state == "undercut" and "Someone is cheaper (TSM, hourly). Auctionator's Cancelling tab checks live and cancels." or nil,
                    line.state == "reposted" and "You reposted this after TSM's data loaded, so its 'lowest' is out of date. /reload picks up newer TSM data." or nil },
          }
        end
      end
      if #section > 0 then
        out[#out + 1] = { header = e.key:match("^[^%-]+") .. (filter and ("   " .. FILTER_TITLE[filter]) or "") ..
          "   |cffaaaaaalistings seen " .. date("%m-%d %H:%M", e.time) .. "|r" }
        for _, row in ipairs(section) do out[#out + 1] = row end
      end
    end
    if #out == 0 then out[1] = { header = "None right now." } end
    return head, out
  end,
})
