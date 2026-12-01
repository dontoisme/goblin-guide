-- Ledger: what actually happened at the AH, read from the mailbox (PLAN.md
-- "Ledger"): sales, expiries, cancels and purchases, per character. Feeds the
-- Review (yesterday's real gold vs what the plan expected, plus lessons) and
-- your sell-through rate. Mail is only read, never taken or deleted.
local ADDON, ns = ...

local M = { events = { MAIL_INBOX_UPDATE = true } }
ns.modules.Ledger = M

local KEEP_DAYS = 60
local MAIL_DAYS = 30   -- AH mail lasts 30 days, so arrival = now - (30 - daysLeft)

local function Money(c) return ns.Money(c) end

local function DB()
  ns.db.ledger = ns.db.ledger or { entries = {}, seen = {} }
  return ns.db.ledger
end

-- "Auction expired: %s" -> "^Auction expired: (.+)$" (escaping the rest).
local function SubjectPattern(fmt)
  if type(fmt) ~= "string" then return nil end
  local p = fmt:gsub("([%^%$%(%)%%%.%[%]%*%+%-%?])", "%%%1"):gsub("%%%%s", "(.+)")
  return "^" .. p .. "$"
end

local function ItemIDByName(name, char)
  if not name then return nil end
  if C_Item and C_Item.GetItemInfoInstant then
    local ok, id = pcall(C_Item.GetItemInfoInstant, name)
    if ok and id then return id end
  end
  -- Our own saved listings know names through their links.
  for _, c in pairs(ns.db.chars) do
    for _, l in ipairs(c.auctions and c.auctions.list or {}) do
      if l.link and l.link:find("[" .. name .. "]", 1, true) then return l.itemID end
    end
  end
end
ns.ItemIDByName = ItemIDByName

-- Each mail's arrival time is stable between scans (now - (30 - daysLeft) days),
-- so mails are keyed by character, subject, gold and arrival hour. Identical
-- mails in the same hour (several stacks selling) are told apart by counting:
-- seen[key] = how many such mails were already recorded.
local function Scan()
  if not (GetInboxNumItems and GetInboxHeaderInfo) then return end
  local me = UnitName("player")
  local expired = SubjectPattern(AUCTION_EXPIRED_MAIL_SUBJECT)
  local removed = SubjectPattern(AUCTION_REMOVED_MAIL_SUBJECT)
  local now = time()
  local db = DB()
  local inScan = {}
  for i = 1, GetInboxNumItems() or 0 do
    local _, _, _, subject, money, _, daysLeft = GetInboxHeaderInfo(i)
    if subject and daysLeft then
      local arrived = math.floor(now - (MAIL_DAYS - daysLeft) * 86400)
      local key = me .. "|" .. subject .. "|" .. (money or 0) .. "|" .. math.floor(arrived / 3600)
      inScan[key] = (inScan[key] or 0) + 1
      local seen = db.seen[key]
      local already = type(seen) == "table" and seen.n or (seen and 1 or 0)
      if inScan[key] > already then
        local invoiceType, itemName, _, bid, buyout, deposit, consignment, _, _, _, count
        if GetInboxInvoiceInfo then
          invoiceType, itemName, _, bid, buyout, deposit, consignment, _, _, _, count = GetInboxInvoiceInfo(i)
        end
        local e
        if invoiceType == "seller" then
          e = { kind = "sold", name = itemName, qty = count or 1, money = money or 0, price = buyout or bid,
                deposit = deposit, cut = consignment }
        elseif invoiceType == "buyer" then
          e = { kind = "bought", name = itemName, qty = count or 1, money = bid or buyout or 0 }
        elseif invoiceType == nil then
          local name = expired and subject:match(expired)
          local kind = name and "expired"
          if not name and removed then name = subject:match(removed); kind = name and "cancelled" end
          if name then
            local qty, id = 1, nil
            if GetInboxItem then
              local _, itemID, _, c = GetInboxItem(i, 1)
              id, qty = itemID, c or 1
            end
            e = { kind = kind, name = name, qty = qty, money = 0, itemID = id }
          end
        end
        -- "seller_temp_invoice" = sold but the gold isn't here yet: wait for the real mail.
        if e then
          e.t, e.char = arrived, me
          e.day = date("%Y-%m-%d", arrived)
          e.itemID = e.itemID or ItemIDByName(e.name, me)
          db.entries[#db.entries + 1] = e
          db.seen[key] = { n = inScan[key], t = arrived }
        end
      end
    end
  end
end

local function Prune()
  local db = DB()
  local cutoff = time() - KEEP_DAYS * 86400
  local keep = {}
  for _, e in ipairs(db.entries) do if e.t >= cutoff then keep[#keep + 1] = e end end
  db.entries = keep
  for k, v in pairs(db.seen) do
    if (type(v) == "table" and v.t or v) < cutoff then db.seen[k] = nil end
  end
end

function M.OnLogin() Prune() end
function M.OnEvent() ns.Safe("ledger", Scan) end
ns.LedgerScan = Scan

-------------------------------------------------------------------------------
-- Review
-------------------------------------------------------------------------------

local function Day(offset) return date("%Y-%m-%d", time() + (offset or 0) * 86400) end

-- Totals for one day: sold (gold received), soldUnits, bought, expired, cancelled.
function ns.LedgerDay(day)
  local s = { sold = 0, soldUnits = 0, bought = 0, expired = 0, cancelled = 0, entries = {} }
  for _, e in ipairs(DB().entries) do
    if e.day == day then
      s.entries[#s.entries + 1] = e
      if e.kind == "sold" then s.sold = s.sold + (e.money or 0); s.soldUnits = s.soldUnits + (e.qty or 1)
      elseif e.kind == "bought" then s.bought = s.bought + (e.money or 0)
      elseif e.kind == "expired" then s.expired = s.expired + 1
      elseif e.kind == "cancelled" then s.cancelled = s.cancelled + 1 end
    end
  end
  return s
end

-- Share of listings that sold rather than expired, over the last n days.
function ns.SellThrough(days)
  local cutoff = time() - (days or 7) * 86400
  local sold, expired, byItem = 0, 0, {}
  for _, e in ipairs(DB().entries) do
    if e.t >= cutoff and (e.kind == "sold" or e.kind == "expired") then
      local k = e.itemID or e.name or "?"
      byItem[k] = byItem[k] or { sold = 0, expired = 0, name = e.name, itemID = e.itemID, fast = 0 }
      local b = byItem[k]
      if e.kind == "sold" then
        sold = sold + 1; b.sold = b.sold + 1
        -- Sold within 6 hours of the last post of it on that character?
        local posted = e.itemID and ns.db.lastPost and ns.db.lastPost[e.char] and ns.db.lastPost[e.char][e.itemID]
        if posted and e.t - posted < 6 * 3600 and e.t > posted then b.fast = b.fast + 1 end
      else
        expired = expired + 1; b.expired = b.expired + 1
      end
    end
  end
  local rate = (sold + expired) > 0 and sold / (sold + expired) or nil
  return rate, sold, expired, byItem
end

-- One or two short lessons from the last week.
function ns.Lessons()
  local _, _, _, byItem = ns.SellThrough(7)
  local list = {}
  for _, b in pairs(byItem) do
    local label = b.itemID and ns.ItemLabel(b.itemID) or (b.name or "?")
    if b.expired >= 2 and b.expired > b.sold then
      list[#list + 1] = { score = b.expired, text = string.format("%s expired %d times this week (%d sold): price it lower or post fewer.",
        label, b.expired, b.sold) }
    elseif b.fast >= 2 and b.expired == 0 then
      list[#list + 1] = { score = b.fast, text = string.format("%s sold within 6 hours %d times: try about 10%% higher.", label, b.fast) }
    end
  end
  table.sort(list, function(a, b) return a.score > b.score end)
  return list
end

-- Yesterday vs the plan; added to the top of Today's Plan as info rows.
function ns.ReviewRows()
  local y = Day(-1)
  local s = ns.LedgerDay(y)
  local hist = ns.db.planHistory and ns.db.planHistory[y]
  if s.sold == 0 and s.expired == 0 and not hist then return {} end
  local rows = {}
  local est = hist and hist.doneGold
  local text = string.format("Yesterday: auctions paid %s (%d sold, %d expired)", Money(s.sold), s.soldUnits, s.expired)
  if est and est > 0 then text = text .. string.format("; steps you did were worth ~%s", Money(est)) end
  local rate, sold, expired = ns.SellThrough(7)
  rows[#rows + 1] = { section = "Review", id = "review:" .. y, info = true, gold = 0, minutes = 0, text = text,
    why = { "From your mailbox: sale, expiry and cancel mails (Goblin Guide reads them when a mailbox opens).",
            "Sales pay out an hour or more after they happen, and posts from one day often sell the next,",
            "so yesterday's gold and yesterday's plan won't match exactly.",
            rate and string.format("Last 7 days: %d sold, %d expired (%.0f%% sold).", sold, expired, rate * 100) or nil } }
  for i, l in ipairs(ns.Lessons()) do
    if i > 2 then break end
    rows[#rows + 1] = { section = "Review", id = "lesson:" .. i, info = true, gold = 0, minutes = 0,
      text = "Lesson: " .. l.text, why = { "From the last 7 days of your mailbox." } }
  end
  return rows
end

-------------------------------------------------------------------------------
-- Ledger tab
-------------------------------------------------------------------------------

local KIND = { sold = "|cff00ff00sold|r", bought = "|cff00ccffbought|r", expired = "|cffff5555expired|r",
               cancelled = "|cffaaaaaacancelled|r" }

ns.UI.RegisterTab({
  key = "ledger", title = "Ledger", order = 3.7,
  columns = { { "When", 90 }, { "Who", 80 }, { "What", 90 }, { "Item", 300 }, { "Qty", 50, "RIGHT" }, { "Gold", 100, "RIGHT" } },
  build = function(filter)
    local today, yesterday = ns.LedgerDay(Day(0)), ns.LedgerDay(Day(-1))
    local rate, sold, expired = ns.SellThrough(7)
    local week = 0
    for d = 0, 6 do week = week + ns.LedgerDay(Day(-d)).sold end
    local head = { tiles = {
      { "Today", "|cff00ff00" .. Money(today.sold) .. "|r", { "Today", "Gold from sales that reached the mailbox today." } },
      { "Yesterday", Money(yesterday.sold) },
      { "Last 7 days", Money(week) },
      { "Sell-through", rate and string.format("%.0f%%", rate * 100) or "-", { "Sell-through, last 7 days",
          string.format("%d sold, %d expired.", sold, expired), "Click to see only expiries." }, "expired" },
      { "Sales", tostring(sold), { "Sales, last 7 days", "Click to see only sales." }, "sold" },
    }, note = "Read from sale, expiry, cancel and purchase mails when you open a mailbox. Nothing is taken from the mail." }
    local out, lastDay = {}, nil
    local entries = DB().entries
    for i = #entries, 1, -1 do
      local e = entries[i]
      if not filter or e.kind == filter then
        if e.day ~= lastDay then
          local s = ns.LedgerDay(e.day)
          out[#out + 1] = { header = e.day .. "   |cffaaaaaa" .. Money(s.sold) .. " sold|r" }
          lastDay = e.day
        end
        out[#out + 1] = {
          cells = { date("%H:%M", e.t), "|cff88ccff" .. (e.char or "?") .. "|r", KIND[e.kind] or e.kind,
                    e.itemID and ns.ItemLabel(e.itemID) or (e.name or "?"), e.qty or 1,
                    (e.money or 0) > 0 and Money(e.money) or "" },
          itemID = e.itemID,
          why = e.kind == "sold" and { string.format("Paid %s after the AH cut%s.", Money(e.money or 0),
                  e.deposit and e.deposit > 0 and (" (deposit " .. Money(e.deposit) .. " refunded)") or "") } or nil,
        }
      end
    end
    if #out == 0 then out[1] = { header = "Nothing yet. Open a mailbox with AH mail in it." } end
    return head, out
  end,
})
