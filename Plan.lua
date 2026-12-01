-- Today's Plan: a short, ordered checklist sized to your minutes, ranked by
-- gold per minute of attention (PLAN.md). This first version covers the
-- Scrapper tier: collect, cooldowns, craft from what you own (only when it
-- beats selling the materials raw), buy-and-craft within the position cap,
-- post what sells, vendor the rest. No automation: every step is your click.
local ADDON, ns = ...

local M = {}
ns.modules.Plan = M

local P   -- ns.Data.plan, set at build time

local function Money(c) return ns.Money(c) end

local function ItemName(itemID, link) return ns.ItemLabel(itemID, link) end

-- Units of an item you can expect to sell while you hold it. With Goldwright,
-- from your own house's proven sales per day; otherwise from TSM's region
-- figure (which only counts TSM users' sales, so it's far lower).
-- With neither (no TSM, no Goldwright), posting gets a guess: one stack, at
-- most P.guessPostUnits, so the plan still sells things and the Ledger learns
-- what moves. Crafts never plan on a guess (guess = false).
local function GuessCap(itemID)
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local stack = getInfo and select(8, getInfo(itemID)) or 1
  return math.max(1, math.min(stack or 1, P.guessPostUnits))
end

local function SellCap(spd, itemID, guess)
  local house = itemID and ns.HouseSoldPerDay and ns.HouseSoldPerDay(itemID)
  if house then return math.floor(house * P.houseCapture * P.daysHeld) end
  if not spd then return guess and itemID and GuessCap(itemID) or 0 end
  return math.floor(spd * P.houseShare * P.daysHeld)
end

local function SalesText(spd, itemID)
  local house = itemID and ns.HouseSoldPerDay and ns.HouseSoldPerDay(itemID)
  if house then
    return string.format("sells ~%d/day on your house (Goldwright); planning for %d over %d days (%d%% of that)",
      math.floor(house + 0.5), SellCap(spd, itemID), P.daysHeld, math.floor(P.houseCapture * 100 + 0.5))
  end
  if not spd then
    return string.format("no sales data for this item (TSM or Goldwright add it); posting %d as a test",
      SellCap(spd, itemID, true))
  end
  return string.format("sells ~%d/day across the region (TSM users); planning for %d over %d days here",
    spd or 0, SellCap(spd, itemID), P.daysHeld)
end

local function Tier(liquid)
  for _, t in ipairs(ns.Data.tiers) do
    if liquid < t.upTo then return t end
  end
  return ns.Data.tiers[#ns.Data.tiers]
end

local function Others(holders, except)
  local list = {}
  for name, n in pairs(holders) do
    if name ~= except and n > 0 then list[#list + 1] = name end
  end
  table.sort(list)
  return list
end

local function BestHolder(holders)
  local best, n = nil, -1
  for name, c in pairs(holders) do
    if c > n then best, n = name, c end
  end
  return best
end

-- Selling: each character posts its own share, so nothing is mailed just to
-- be posted. The sell limit n is split by how much each holds (biggest holder
-- gets the rounding). A holder whose share is worth less than a step
-- (minStepGold) mails theirs to the biggest holder instead of posting alone.
-- Returns { { char, n, held, mailers = {...} }, ... }, biggest holder first.
local function PostShares(holders, n, unit)
  local names, total = {}, 0
  for c, k in pairs(holders) do
    if k > 0 then names[#names + 1] = c; total = total + k end
  end
  table.sort(names, function(a, b) return holders[a] > holders[b] or (holders[a] == holders[b] and a < b) end)
  if #names == 0 then return {} end
  local big = names[1]
  local posters, mailers, pool = {}, {}, {}
  for i, c in ipairs(names) do
    if i == 1 or math.floor(n * holders[c] / total) * (unit or 0) >= P.minStepGold then
      posters[#posters + 1] = c; pool[c] = holders[c]
    else
      mailers[#mailers + 1] = c; pool[big] = pool[big] + holders[c]
    end
  end
  table.sort(mailers)
  local out, given = {}, 0
  for _, c in ipairs(posters) do
    local k = math.min(pool[c], math.floor(n * pool[c] / total))
    out[#out + 1] = { char = c, n = k, held = pool[c], mailers = c == big and mailers or {} }
    given = given + k
  end
  -- Rounding leftovers go to whoever still has units, biggest first.
  local left = math.min(n, total) - given
  for _, x in ipairs(out) do
    if left <= 0 then break end
    local add = math.min(left, x.held - x.n)
    x.n, left = x.n + add, left - add
  end
  local keep = {}
  for _, x in ipairs(out) do if x.n >= 1 then keep[#keep + 1] = x end end
  return keep
end

local function SplitNote(holders, n, unit)
  local shares = PostShares(holders, n, unit)
  if #shares < 2 then return nil end
  local parts = {}
  for _, x in ipairs(shares) do parts[#parts + 1] = x.char .. " " .. x.n end
  return "Each character posts its own share (" .. table.concat(parts, ", ") .. "): no mailing needed."
end

-- "Grizzle 12, Fizzwick 3" from a holders map.
local function HoldersText(holders)
  local list = {}
  for name, n in pairs(holders or {}) do if n > 0 then list[#list + 1] = name .. " " .. n end end
  table.sort(list)
  return table.concat(list, ", ")
end

-------------------------------------------------------------------------------
-- Candidates. Each step: { section, id, char, text, gold, minutes, buy, why,
-- fixed (always included), uses = { [itemID] = units consumed } }.
-- Flexible steps also carry unitGold / unitMinutes / baseMinutes / unitBuy /
-- maxUnits and a describe(n) so the planner can shrink them to fit.
-------------------------------------------------------------------------------

local function CollectSteps(steps, mail)
  for char, n in pairs(mail) do
    steps[#steps + 1] = { section = "Collect", id = "mail:" .. char, char = char, fixed = true,
      text = string.format("Empty the mailbox (%d item%s)", n, n == 1 and "" or "s"),
      gold = 0, minutes = P.minutesCollect,
      why = { "Mail items only become usable or sellable once they're in your bags." } }
  end
  if ns.AuctionSummary then
    local a = ns.AuctionSummary()
    for _, e in ipairs(a.chars) do
      local sold, undercut = 0, {}
      for _, line in ipairs(e.lines) do
        if line.state == "sold" then sold = sold + line.net end
        if line.state == "undercut" then undercut[#undercut + 1] = line end
      end
      local char = e.key:match("^[^%-]+")
      if sold > 0 then
        steps[#steps + 1] = { section = "Collect", id = "sold:" .. char, char = char, fixed = true,
          text = "Collect " .. Money(sold) .. " from sold auctions", gold = 0, minutes = P.minutesCollect,
          why = { "Already earned: it's waiting in the mailbox." } }
      end
      if #undercut > 0 then
        local why = { "Undercut listings sell last. TSM's hourly data shows someone cheaper on:" }
        for _, line in ipairs(undercut) do
          local l = line.l
          why[#why + 1] = string.format("  %s x%d: yours %s, lowest %s", ItemName(l.itemID, l.link), l.qty,
            Money(l.unit), Money(line.low))
        end
        why[#why + 1] = "Auctionator's Cancelling tab checks live and cancels in one click; then repost 1c under."
        local items = {}
        for _, line in ipairs(undercut) do items[#items + 1] = line.l.itemID end
        steps[#steps + 1] = { section = "Post", id = "fix:" .. char, char = char, fixed = true, items = items,
          text = string.format("Repost %d undercut listing%s (Auctionator: Cancelling tab)", #undercut, #undercut == 1 and "" or "s"),
          gold = 0, minutes = P.minutesFixListing * #undercut, why = why,
          onClick = function() ns.UI.Open("auctions", "undercut") end,
          clickHint = "Click to see them on the Auctions tab." }
      end
    end
  end
end

local function CooldownSteps(steps)
  for key, c in pairs(ns.db.chars) do
    for cdKey, cd in pairs(c.cooldowns or {}) do
      if (cd.readyAt or 0) <= time() then
        local char = key:match("^[^%-]+")
        steps[#steps + 1] = { section = "Cooldowns", id = "cd:" .. char .. ":" .. cdKey, char = char, fixed = true, cdKey = cdKey,
          text = (cd.name or "Cooldown") .. " is ready", gold = 0, minutes = P.minutesCooldown,
          why = { "A cooldown not used today is gone for good. Value estimates come in a later version." } }
      end
    end
  end
end

-- Craft candidates from every recipe Goblin Guide has seen.
local function CraftSteps(steps, holdings, budget, listed)
  for key, c in pairs(ns.db.chars) do
    local crafter = key:match("^[^%-]+")
    for prof, r in pairs(c.recipes or {}) do
      for recipeID, rec in pairs(r.list or {}) do
        if rec.out and rec.reagents and #rec.reagents > 0 then
          local outP = ns.ItemPrice(rec.out)
          local outQty = ((rec.qMin or 1) + (rec.qMax or rec.qMin or 1)) / 2
          -- Room left to sell: the sell cap minus what you already hold or have listed.
          local already = (holdings[rec.out] and holdings[rec.out].count or 0) + (listed and listed[rec.out] or 0)
          local sellCrafts = math.floor((SellCap(outP.spd, rec.out) - already) / outQty)
          if outP.net and outP.net > (outP.vendor or 0) and sellCrafts >= 1 then
            local value = outP.net * outQty
            local ownedCrafts, rawValue, buyCost, vendorCost = math.huge, 0, 0, 0
            local canBuyAll, mailFrom, missing = true, {}, {}
            for _, rg in ipairs(rec.reagents) do
              local id, need = rg[1], rg[2]
              local rp = ns.ItemPrice(id)
              local h = holdings[id]
              if rp.vendorBuy then
                vendorCost = vendorCost + need * rp.vendorBuy   -- bought from a vendor either way
              else
                local have = h and h.count or 0
                ownedCrafts = math.min(ownedCrafts, math.floor(have / need))
                rawValue = rawValue + need * (rp.net or rp.vendor or 0)
                if h then for _, o in ipairs(Others(h.holders, crafter)) do mailFrom[o] = true end end
                if have < need then missing[#missing + 1] = id end
              end
              local unitBuy = rp.vendorBuy or rp.buy
              if unitBuy then buyCost = buyCost + need * unitBuy else canBuyAll = false end
            end
            local name = rec.name or ItemName(rec.out)
            local spdText = SalesText(outP.spd, rec.out)

            -- 1) From what you own: the gain over selling the materials raw.
            local gainOwned = value - rawValue - vendorCost
            if ownedCrafts ~= math.huge and ownedCrafts >= 1 and gainOwned >= P.minGainPerCraft then
              local mails = 0
              for _ in pairs(mailFrom) do mails = mails + 1 end
              local maxN = math.min(ownedCrafts, sellCrafts)
              local uses = {}
              for _, rg in ipairs(rec.reagents) do
                if not ns.ItemPrice(rg[1]).vendorBuy then uses[rg[1]] = rg[2] end
              end
              steps[#steps + 1] = {
                section = "Craft", id = "craft:" .. crafter .. ":" .. recipeID, char = crafter, dedupe = rec.out, recipeID = recipeID,
                mailers = (function() local t = {} for o in pairs(mailFrom) do t[#t + 1] = o end table.sort(t) return t end)(),
                unitGold = gainOwned, unitMinutes = P.minutesPerCraft, unitBuy = vendorCost,   -- shown: gain over selling the mats raw
                baseMinutes = P.minutesCraftBatch + P.minutesPost + mails * P.minutesMail,
                maxUnits = maxN, perUnitUses = uses,
                describe = function(n)
                  local t = string.format("Craft %d %s from your mats, post them  |cffaaaaaa(sell for %s; the gold is the gain over selling the mats)|r",
                    n, name, Money(n * (value - vendorCost)))
                  local from = {}
                  for o in pairs(mailFrom) do from[#from + 1] = o end
                  table.sort(from)
                  if #from > 0 then t = t .. "  |cffaaaaaa(mail from " .. table.concat(from, ", ") .. ")|r" end
                  return t
                end,
                detail = {
                  title = "Craft " .. name .. " (" .. prof .. ")",
                  columns = { { "Material", 260 }, { "Per craft", 80, "RIGHT" }, { "You hold", 80, "RIGHT" }, { "Held by", 330 } },
                  build = function()
                    local out = {}
                    for _, rg in ipairs(rec.reagents) do
                      local h = holdings[rg[1]]
                      local vendor = ns.ItemPrice(rg[1]).vendorBuy
                      out[#out + 1] = { cells = { ItemName(rg[1]), rg[2], vendor and "|cffaaaaaavendor|r" or (h and h.count or 0),
                        vendor and ("Buy from a vendor, " .. Money(vendor) .. " each") or HoldersText(h and h.holders) },
                        itemID = rg[1], noSearch = vendor and true or nil }
                    end
                    return { tiles = { { "Sells for", Money(value) }, { "Mats raw", Money(rawValue) },
                      { "Gain a craft", "|cff00ff00" .. Money(gainOwned) .. "|r" }, { "Crafted by", crafter } } }, out
                  end,
                },
                why = {
                  string.format("Each craft sells for %s after the cut; its materials would sell raw for %s%s.",
                    Money(value), Money(rawValue), vendorCost > 0 and (", plus " .. Money(vendorCost) .. " of vendor mats") or ""),
                  "Gain over selling raw: " .. Money(gainOwned) .. " a craft. That gain is what the Gold column shows:",
                  "selling the materials raw instead is quicker and earns the rest anyway.",
                  "Output " .. spdText .. ".",
                },
              }
            end

            -- 2) Buy every material and craft (only if that alone is profitable).
            -- With live AH depth, each extra craft costs the next listings up: stop
            -- at the last craft that still pays (PriceHistory LiveCost).
            local cap = math.min(sellCrafts, P.maxBuyCrafts)
            local depthN, depthTotal, depthUsed, topPrice = 0, 0, false, {}
            if canBuyAll and buyCost > 0 then
              for k = 1, cap do
                local craft = 0
                for _, rg in ipairs(rec.reagents) do
                  local rp = ns.ItemPrice(rg[1])
                  if rp.vendorBuy then
                    craft = craft + rg[2] * rp.vendorBuy
                  else
                    local now, _, top = ns.LiveCost and ns.LiveCost(rg[1], k * rg[2])
                    local before = (k > 1 and ns.LiveCost(rg[1], (k - 1) * rg[2])) or 0
                    if now then
                      craft, depthUsed = craft + (now - before), true
                      topPrice[rg[1]] = top
                    else
                      craft = craft + rg[2] * rp.buy
                    end
                  end
                end
                if value - craft < P.minGainPerCraft then break end
                depthN, depthTotal = k, depthTotal + craft
              end
            end
            if depthUsed and depthN > 0 then buyCost = depthTotal / depthN end
            local gainBuy = value - buyCost
            if canBuyAll and buyCost > 0 and depthN > 0 and gainBuy >= P.minGainPerCraft and budget > 0 then
              steps[#steps + 1] = {
                section = "Buy", id = "buycraft:" .. crafter .. ":" .. recipeID, char = crafter, dedupe = rec.out, recipeID = recipeID,
                shopPerUnit = (function()
                  local t = {}
                  for _, rg in ipairs(rec.reagents) do
                    local rp = ns.ItemPrice(rg[1])
                    if not rp.vendorBuy and rp.buy then t[#t + 1] = { rg[1], rg[2], topPrice[rg[1]] or rp.buy } end
                  end
                  return t
                end)(),
                unitGold = gainBuy, unitShow = gainBuy, unitMinutes = P.minutesPerCraft, unitBuy = buyCost,
                baseMinutes = P.minutesCraftBatch + P.minutesPost + #rec.reagents * P.minutesBuyItem,
                maxUnits = depthN,
                describe = function(n)
                  local mats = {}
                  for _, rg in ipairs(rec.reagents) do
                    mats[#mats + 1] = (rg[2] * n) .. "x " .. ItemName(rg[1])
                  end
                  return string.format("Buy mats for %s (about %s), craft %d, post them", name, Money(buyCost * n), n)
                end,
                detail = {
                  title = "Buy and craft " .. name,
                  columns = { { "Material", 260 }, { "Per craft", 80, "RIGHT" }, { "Price each", 100, "RIGHT" }, { "Where", 300 } },
                  build = function()
                    local out = {}
                    for _, rg in ipairs(rec.reagents) do
                      local rp = ns.ItemPrice(rg[1])
                      local each = rp.vendorBuy or rp.buy or 0
                      local where = rp.vendorBuy and "vendor"
                        or rp.liveAt and ("auction house, |cff00ff00live|r " .. date("%H:%M", rp.liveAt))
                        or "auction house (TSM, as of login)"
                      local qty = rg[2] * depthN
                      local total, avg, top
                      if not rp.vendorBuy and ns.LiveCost then total, avg, top = ns.LiveCost(rg[1], qty) end
                      if total then
                        each = avg
                        where = string.format("|cff00ff00live|r: %d cost %s, avg %s, up to %s", qty, Money(total), Money(avg), Money(top))
                      end
                      out[#out + 1] = { cells = { ItemName(rg[1]), rg[2], Money(each), where },
                        itemID = rg[1], noSearch = rp.vendorBuy and true or nil }
                    end
                    return { tiles = { { "Mats a craft", Money(buyCost) }, { "Sells for", Money(value) },
                      { "Profit a craft", "|cff00ff00" .. Money(gainBuy) .. "|r" } } }, out
                  end,
                },
                why = {
                  depthUsed and string.format("Materials average %s a craft for %d crafts, buying up the live AH listings; it sells for %s after the cut.",
                    Money(buyCost), depthN, Money(value))
                    or string.format("Materials cost %s a craft at the lowest AH/vendor prices; it sells for %s after the cut.",
                    Money(buyCost), Money(value)),
                  depthUsed and (depthN < cap and ("Stops at " .. depthN .. " crafts: the next one would cost more than it earns.")
                    or (depthN .. " crafts: every one still pays at the live listings (capped by what sells and the batch limit)."))
                    or "Profit: " .. Money(gainBuy) .. " a craft. Open the materials at the AH to price the whole quantity live.",
                  "Output " .. spdText .. ".",
                },
              }
            end
          end
        end
      end
    end
  end
end

-- Post what you hold that sells; vendor what's worth more to a vendor.
local function PostSteps(steps, holdings, consumed, listed, holds)
  local vendorGold, vendorItems, vendorList = 0, 0, {}
  for itemID, h in pairs(holdings) do
    local count = h.count - (consumed[itemID] or 0)
    if count > 0 then
      local p = ns.ItemPrice(itemID, h.link)
      if h.quality == 0 or not p.net or p.net <= (p.vendor or 0) then
        if (p.vendor or 0) > 0 then
          vendorGold = vendorGold + count * p.vendor
          vendorItems = vendorItems + 1
          vendorList[#vendorList + 1] = { itemID = itemID, link = h.link, unit = p.vendor, holders = h.holders }
        end
      else
        -- Units you already have listed use up the same sell-through.
        local n = math.min(count, SellCap(p.spd, itemID, true) - (listed[itemID] or 0))
        local hold = n >= 1 and ns.HoldReason and ns.HoldReason(itemID, h.link)
        if hold then
          holds[#holds + 1] = { section = "Hold", id = "hold:" .. itemID, info = true, itemID = itemID,
            char = BestHolder(h.holders), gold = 0, minutes = 0,
            text = string.format("Keep %d %s for raid week  |cffaaaaaa(worth %s now)|r", count, ItemName(itemID, h.link),
              Money(count * p.net)),
            why = { hold } }
        elseif n >= 1 then
          for _, sh in ipairs(PostShares(h.holders, n, p.net)) do
            local poster, others, k = sh.char, sh.mailers, sh.n
            local name = ItemName(itemID, h.link)
            steps[#steps + 1] = {
              section = "Post", id = "post:" .. itemID .. ":" .. poster, char = poster, itemID = itemID, mailers = others,
              unitGold = p.net, unitMinutes = 0, unitBuy = 0,
              baseMinutes = P.minutesPost + #others * P.minutesMail, maxUnits = k,
              describe = function(m)
                local t = string.format("Post %d %s", m, name)
                local own = sh.held
                if m < own then t = t .. string.format("  |cffaaaaaa(of %d)|r", own) end
                local best = ns.BestHours and ns.BestHours(itemID)
                if best and best.premium >= 0.10 then t = t .. "  |cffffd100best " .. ns.HoursText(best) .. "|r" end
                if #others > 0 then t = t .. "  |cffaaaaaa(mail from " .. table.concat(others, ", ") .. ")|r" end
                return t
              end,
              detail = {
                title = "Post " .. name,
                columns = { { "Character", 200 }, { "Holds", 80, "RIGHT" }, { "Worth", 110, "RIGHT" }, { "Do", 360 } },
                build = function()
                  local out = {}
                  local names = {}
                  for c in pairs(h.holders) do names[#names + 1] = c end
                  table.sort(names, function(a, b) return h.holders[a] > h.holders[b] end)
                  local plan = PostShares(h.holders, n, p.net)
                  local log = ns.Progress and ns.Progress.Log and ns.Progress.Log()
                  local TICK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t "
                  local role, done = {}, {}
                  for _, x in ipairs(plan) do
                    local posted = log and log.posts[x.char] and log.posts[x.char][itemID] or 0
                    if posted >= x.n then
                      role[x.char] = string.format("%s|cff00ff00posted %d|r", TICK, posted)
                      done[x.char] = true
                    elseif posted > 0 then
                      role[x.char] = string.format("Posts %d  |cff00ff00(%d posted)|r", x.n, posted)
                    else
                      role[x.char] = string.format("Posts %d", x.n)
                    end
                    for _, o in ipairs(x.mailers) do role[o] = "Mail to " .. x.char .. " (too few to post alone)" end
                  end
                  for _, c in ipairs(names) do
                    local kk = h.holders[c]
                    out[#out + 1] = { cells = { c, kk, Money(kk * p.net), role[c] or "Keep" }, itemID = itemID,
                                      dim = done[c] or nil }
                  end
                  return { tiles = { { "Each, after the cut", Money(p.net) }, { "Plan to post", tostring(n) },
                    { "Region sells/day", tostring(p.spd or 0) } },
                    note = "Each character posts its own share; the sell limit is split by how much each holds." }, out
                end,
              },
              why = {
                string.format("%s each after the cut (%s).", Money(p.net),
                  (p.source == "DBMarket" or p.source == "DBRecent") and "the lower of TSM market value and recent price"
                  or tostring(p.source or "?"):match("^DB") and ("TSM " .. p.source)
                  or ("price from " .. tostring(p.source or "?"))),
                (SalesText(p.spd, itemID):gsub("^s", "S")) .. ".",
                ns.PostTimingNote and ns.PostTimingNote(itemID, h.link) or nil,
                ns.PostHowNote and ns.PostHowNote(itemID) or nil,
                SplitNote(h.holders, n, p.net),
              },
            }
          end
        end
      end
    end
  end
  if vendorGold >= P.minStepGold then
    local junkChars, seen = {}, {}
    for _, v in ipairs(vendorList) do
      for c, n in pairs(v.holders or {}) do
        if n > 0 and not seen[c] then seen[c] = true; junkChars[#junkChars + 1] = c end
      end
    end
    table.sort(junkChars)
    steps[#steps + 1] = { section = "Post", id = "vendor", char = nil, fixed = false, chars = junkChars,
      unitGold = vendorGold, unitMinutes = 0, unitBuy = 0, baseMinutes = P.minutesVendor, maxUnits = 1,
      describe = function() return string.format("Sell junk to a vendor  |cffaaaaaa(%d kinds)|r", vendorItems) end,
      why = { "Grey items, unsellable items, and items worth more to a vendor than on the AH." },
      detail = {
        title = "Sell to a vendor",
        columns = { { "Item", 300 }, { "Qty", 60, "RIGHT" }, { "Each", 90, "RIGHT" }, { "Value", 100, "RIGHT" } },
        build = function(filter)
          -- vendorList is the list as planned; compare with what's held now, so
          -- rows tick off as you sell (or mail, or use) them.
          local now = ns.Holdings() or {}
          local byChar, totals, left = {}, {}, {}
          for _, v in ipairs(vendorList) do
            for char, n in pairs(v.holders or {}) do
              if n > 0 then
                local h = now[v.itemID]
                local k = math.min(n, h and h.holders[char] or 0)
                byChar[char] = byChar[char] or {}
                table.insert(byChar[char], { v = v, n = n, left = k })
                totals[char] = (totals[char] or 0) + n * v.unit
                left[char] = (left[char] or 0) + k * v.unit
              end
            end
          end
          local chars = {}
          for c in pairs(byChar) do chars[#chars + 1] = c end
          table.sort(chars, function(a, b)
            if (left[a] > 0) ~= (left[b] > 0) then return left[a] > 0 end
            return totals[a] > totals[b]
          end)
          local TICK = "|TInterface\\RaidFrame\\ReadyCheck-Ready:0|t "
          local out, tiles = {}, {}
          for _, c in ipairs(chars) do
            local done = left[c] == 0
            if #tiles < 6 then
              tiles[#tiles + 1] = { c, done and (TICK .. "|cff00ff00sold|r") or Money(left[c]), nil, c }
            end
            if not filter or filter == c then
              out[#out + 1] = { header = c .. "   |cffaaaaaa" .. (done and (TICK .. "all sold, " .. Money(totals[c]))
                or (left[c] < totals[c] and (Money(left[c]) .. " left of " .. Money(totals[c])) or Money(totals[c]))) .. "|r" }
              table.sort(byChar[c], function(a, b)
                if (a.left > 0) ~= (b.left > 0) then return a.left > 0 end
                return a.n * a.v.unit > b.n * b.v.unit
              end)
              for _, e in ipairs(byChar[c]) do
                local cells
                if e.left == 0 then
                  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
                  local name = getInfo and getInfo(e.v.itemID) or ("item " .. e.v.itemID)
                  cells = { TICK .. "|cff777777" .. name .. "|r", "|cff777777" .. e.n .. "|r",
                            "|cff777777" .. Money(e.v.unit):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r",
                            "|cff00ff00sold|r" }
                elseif e.left < e.n then
                  cells = { ItemName(e.v.itemID, e.v.link), string.format("%d |cff777777/ %d|r", e.left, e.n),
                            Money(e.v.unit), Money(e.left * e.v.unit) }
                else
                  cells = { ItemName(e.v.itemID, e.v.link), e.n, Money(e.v.unit), Money(e.n * e.v.unit) }
                end
                out[#out + 1] = { cells = cells, itemID = e.v.itemID }
              end
            end
          end
          return { tiles = tiles, note = "Bags, bank and mail. Rows tick off as you sell. Click a character to see only theirs." }, out
        end,
      },
    }
  end
end

-------------------------------------------------------------------------------
-- Planner: fixed steps first, then greedy by gold per minute within the
-- minute budget and the position cap.
-------------------------------------------------------------------------------

local function Fit(step, minutesLeft, budgetLeft)
  local n = step.maxUnits
  if step.unitMinutes > 0 then
    n = math.min(n, math.floor((minutesLeft - step.baseMinutes) / step.unitMinutes))
  elseif step.baseMinutes > minutesLeft then
    n = 0
  end
  if step.unitBuy > 0 then n = math.min(n, math.floor(budgetLeft / step.unitBuy)) end
  if n < 1 then return nil end
  local gold = n * step.unitGold
  if gold < P.minStepGold then return nil end
  return n, gold, step.baseMinutes + n * step.unitMinutes, n * step.unitBuy
end

local SECTION_ORDER = { Path = -1, Review = 0, Collect = 1, Cooldowns = 2, Buy = 3, Craft = 4, Post = 5, Hold = 6, Timing = 7 }

-- opts.skip: step ids already done today (left out);  opts.minutes: minutes
-- still free today (the budget minus what done steps took).
local lastHoldings   -- from the last plan build, for "mail N X to ..." rows
function ns.BuildPlan(opts)
  opts = opts or {}
  local skip = opts.skip or {}
  P = ns.Data.plan
  ns.ClearPriceCache()
  local holdings, mail, listed = ns.Holdings()
  if not holdings then return nil, "No inventory recorded yet." end
  lastHoldings = holdings
  local assets = ns.ComputeAssets()
  local gold = assets and assets.total.gold or 0
  local liquid = assets and assets.total.liquid or 0
  local tier = Tier(liquid)
  local minutes = opts.minutes or (ns.db.plan and ns.db.plan.minutes) or P.minutes
  local budget = math.floor(gold * tier.positionCap)   -- spend only from gold on hand

  local plan = { tier = tier, liquid = liquid, gold = gold, minutes = minutes, budget = budget,
                 steps = {}, gold_total = 0, minutes_used = 0, spent = 0 }

  -- Fixed steps.
  local fixed = {}
  CollectSteps(fixed, mail or {})
  CooldownSteps(fixed)
  for _, s in ipairs(fixed) do
    if not skip[s.id] then
      plan.steps[#plan.steps + 1] = s
      plan.minutes_used = plan.minutes_used + s.minutes
    end
  end

  -- Crafts and buys first (they decide which materials get used), then posts
  -- of whatever is left.
  local consumed = {}
  local function Greedy(candidates)
    table.sort(candidates, function(a, b)
      local ra = (a.unitGold * a.maxUnits) / (a.baseMinutes + a.unitMinutes * a.maxUnits + 0.01)
      local rb = (b.unitGold * b.maxUnits) / (b.baseMinutes + b.unitMinutes * b.maxUnits + 0.01)
      return ra > rb
    end)
    local seenOutput = {}
    for _, s in ipairs(candidates) do
      if not skip[s.id] and not (s.dedupe and seenOutput[s.dedupe]) then
        -- Materials an earlier craft already used aren't available again.
        local maxUnits = s.maxUnits
        if s.perUnitUses then
          for id, per in pairs(s.perUnitUses) do
            local h = holdings[id]
            local left = (h and h.count or 0) - (consumed[id] or 0)
            maxUnits = math.min(maxUnits, math.floor(left / per))
          end
        end
        -- Higher tiers: one item may only tie up part of your liquid gold.
        if s.unitBuy > 0 and tier.perItem then
          maxUnits = math.min(maxUnits, math.floor(liquid * tier.perItem / s.unitBuy))
        end
        s.maxUnits = maxUnits
        local n, g, mins, spend = Fit(s, minutes - plan.minutes_used, budget - plan.spent)
        -- A craft has to earn its minutes: gain over selling the mats raw, per minute.
        -- Crafts and buys run before posts, so they must earn their minutes or
        -- they'd crowd out quick, valuable posts (gain over raw / profit, per minute).
        if n and s.section ~= "Post" and g / math.max(mins, 0.1) < P.minCraftGoldPerMinute then n = nil end
        if n then
          g = n * (s.unitShow or s.unitGold)   -- shown: what you actually receive (or profit, for buys)
          s.n, s.gold, s.minutes, s.buy = n, g, mins, spend
          s.text = s.describe(n)
          if s.buy > 0 then s.why[#s.why + 1] = "Spends " .. Money(s.buy) .. " of your " .. Money(budget) .. " limit." end
          plan.steps[#plan.steps + 1] = s
          plan.minutes_used = plan.minutes_used + mins
          plan.gold_total = plan.gold_total + g
          plan.spent = plan.spent + spend
          if s.perUnitUses then
            for id, per in pairs(s.perUnitUses) do consumed[id] = (consumed[id] or 0) + per * n end
          end
          if s.dedupe then seenOutput[s.dedupe] = true end
        end
      end
    end
  end

  local crafts = {}
  CraftSteps(crafts, holdings, budget, listed)
  if ns.TierSteps then ns.Safe("tier steps", ns.TierSteps, crafts, plan, holdings, listed) end
  Greedy(crafts)
  local posts, holds = {}, {}
  PostSteps(posts, holdings, consumed, listed or {}, holds)
  Greedy(posts)
  -- Advice rows (not tasks): items held for an event, and the market watch list.
  for _, h in ipairs(holds) do plan.steps[#plan.steps + 1] = h end
  if ns.MarketTiming then ns.Safe("market timing", ns.MarketTiming, plan, holdings) end
  if ns.RaidCycleRow then
    local row = ns.RaidCycleRow()
    if row then plan.steps[#plan.steps + 1] = row end
  end
  if ns.ReviewRows then
    local ok, rows = pcall(ns.ReviewRows)
    if ok then for _, r in ipairs(rows) do plan.steps[#plan.steps + 1] = r end end
  end
  if ns.ShoppingRow then
    local row = ns.ShoppingRow(plan)
    if row then plan.steps[#plan.steps + 1] = row end
  end

  for i, st in ipairs(plan.steps) do st.order = i end
  table.sort(plan.steps, function(a, b)
    local sa, sb = SECTION_ORDER[a.section] or 9, SECTION_ORDER[b.section] or 9
    if sa ~= sb then return sa < sb end
    if (a.gold or 0) ~= (b.gold or 0) then return (a.gold or 0) > (b.gold or 0) end
    return a.order < b.order
  end)
  return plan
end

-------------------------------------------------------------------------------
-- Plan tab
-------------------------------------------------------------------------------

local function Today() return date("%Y-%m-%d") end

-- Today's progress: ids = { [stepId] = snapshot | true }, planned = { [stepId] = { n } }
-- (how much was asked when the step first appeared), off = ids the player
-- unticked (never auto-ticked again today). Resets each day.
local function Day()
  ns.db.plan = ns.db.plan or {}
  local d = ns.db.plan.done
  if not d or d.day ~= Today() then
    if d and d.day and d.ids then
      -- Keep a summary of the finished day for the Review step.
      local gold, n = 0, 0
      for _, v in pairs(d.ids) do
        n = n + 1
        if type(v) == "table" then gold = gold + (v.gold or 0) end
      end
      ns.db.planHistory = ns.db.planHistory or {}
      ns.db.planHistory[d.day] = { doneGold = gold, doneCount = n }
      local cutoff = date("%Y-%m-%d", time() - 60 * 86400)
      for day in pairs(ns.db.planHistory) do if day < cutoff then ns.db.planHistory[day] = nil end end
    end
    d = { day = Today(), ids = {}, planned = {}, off = {} }
    ns.db.plan.done = d
  end
  d.planned = d.planned or {}
  d.off = d.off or {}
  return d
end

-- The last rows the plan showed, so a step that disappears (mailbox emptied,
-- everything posted) can still be recognised as done. Kept for the day.
local lastRows, lastDay = {}, nil

local SNAP = { "section", "char", "text", "gold", "minutes", "n", "items", "chars", "recipeID", "itemID", "cdKey", "mailers" }
local function Snap(s, auto)
  local t = { auto = auto or nil, at = time() }
  for _, k in ipairs(SNAP) do t[k] = s[k] end
  return t
end

local function DoneTotals(ids)
  local minutes, gold, n = 0, 0, 0
  for _, v in pairs(ids) do
    n = n + 1
    if type(v) == "table" then minutes, gold = minutes + (v.minutes or 0), gold + (v.gold or 0) end
  end
  return minutes, gold, n
end

-- Builds the plan for the minutes left today, ticking off anything the
-- activity log says is done. Runs when the tab draws and, in the background,
-- after mail/bag/auction/craft events (Progress.lua).
local function Compute()
  local d = Day()
  if lastDay ~= d.day then lastRows, lastDay = {}, d.day end
  local total = (ns.db.plan and ns.db.plan.minutes) or ns.Data.plan.minutes
  local plan, err
  for _ = 1, 3 do
    local doneMinutes = DoneTotals(d.ids)
    plan, err = ns.BuildPlan({ skip = d.ids, minutes = math.max(0, total - doneMinutes) })
    if not plan then return nil, err end
    local changed, fresh = false, {}
    for _, s in ipairs(plan.steps) do
      fresh[s.id] = true
      if not s.info then   -- info rows (timing advice) aren't tasks
        lastRows[s.id] = Snap(s)
        d.planned[s.id] = d.planned[s.id] or { n = s.n or 1, row = Snap(s) }
        if not d.off[s.id] and ns.Progress and ns.Progress.IsDone(s.id, s, d.planned[s.id]) then
          d.ids[s.id] = Snap(d.planned[s.id].row or s, true)   -- shown as first planned
          changed = true
        end
      end
    end
    for id, row in pairs(lastRows) do
      if not fresh[id] and not d.ids[id] and not d.off[id]
         and ns.Progress and ns.Progress.IsDone(id, row, d.planned[id]) then
        d.ids[id] = Snap(d.planned[id] and d.planned[id].row or row, true)
        changed = true
      end
    end
    if not changed then break end
  end
  plan.total = total
  return plan
end
ns.PlanCheck = function() Compute() end

local function Build()
  local plan, err = Compute()
  if not plan then return "|cffff5555" .. tostring(err) .. "|r", {} end
  local d = Day()
  local doneMinutes, doneGold, doneCount = DoneTotals(d.ids)
  local openCount = 0
  for _, s in ipairs(plan.steps) do if not s.info then openCount = openCount + 1 end end
  plan.dayGold = plan.gold_total + doneGold
  if ns.TierPath then
    local ok, row = pcall(ns.TierPath, plan)
    if ok and row then
      table.insert(plan.steps, 1, row)
      if plan.milestoneRow then table.insert(plan.steps, 2, plan.milestoneRow) end
    elseif not ok then ns.Safe("path", error, row) end
  end
  if ns.PayoutRow then
    local ok, row = pcall(ns.PayoutRow)
    if ok and row then plan.steps[#plan.steps + 1] = row
    elseif not ok then ns.Safe("payouts", error, row) end
  end
  if ns.ExpiryRow then
    local ok, row = pcall(ns.ExpiryRow)
    if ok and row then plan.steps[#plan.steps + 1] = row
    elseif not ok then ns.Safe("expiry", error, row) end
  end
  if ns.SetupRow then
    local ok, row = pcall(ns.SetupRow)
    if ok and row then table.insert(plan.steps, 1, row)
    elseif not ok then ns.Safe("setup", error, row) end
  end
  local nextTier
  for i, t in ipairs(ns.Data.tiers) do
    if t == plan.tier then nextTier = ns.Data.tiers[i + 1] end
  end
  local tiles = {
    { "Wallet tier", plan.tier.name .. ((nextTier and plan.tierPct) and string.format(" |cffaaaaaa%d%%|r", math.floor(plan.tierPct * 100)) or ""),
      { "Wallet tier", "From liquid gold: gold on hand plus items that sell fast.",
        "Liquid now: " .. Money(plan.liquid) .. ".",
        nextTier and (nextTier.name .. " at " .. Money(plan.tier.upTo) .. " liquid"
          .. (plan.tierEta and string.format(", about %d days away", plan.tierEta) or "") .. ".") or nil,
        "The Path row at the top of the plan has the details." } },
    { "Done today", string.format("%d of %d", doneCount, doneCount + openCount), { "Done today",
        "Steps tick themselves off when Goblin Guide sees them happen: mailbox emptied, items posted, crafts made, vendor visited, cooldown used.",
        "Earned from done steps: about " .. Money(doneGold) .. ".", "Untick a step to bring it back." } },
    { "Plan earns", "|cff00ff00+" .. Money(plan.gold_total + doneGold) .. "|r", { "Plan earns",
        "Done: " .. Money(doneGold) .. ".  Still to do: " .. Money(plan.gold_total) .. "." } },
    { "Time", string.format("%.0f of %d min", doneMinutes + plan.minutes_used, plan.total), { "Time",
        string.format("Done: %.0f min. Planned: %.0f min.", doneMinutes, plan.minutes_used),
        "Pick 10m / 30m / 60m for a longer or shorter day." } },
    { "Spending limit", Money(plan.budget), { "Spending limit",
        string.format("%d%% of gold on hand (%s tier rule).", math.floor(plan.tier.positionCap * 100 + 0.5), plan.tier.name),
        "Using " .. Money(plan.spent) .. "." } },
  }
  if plan.eventTile then tiles[#tiles + 1] = plan.eventTile end
  local liveCount = 0
  for _, l in pairs(ns.live or {}) do if time() - l.at < 3 * 3600 then liveCount = liveCount + 1 end end
  local stamp = string.format("|cff777777re-planned %s%s|r   ", date("%H:%M"),
    liveCount > 0 and string.format(", %d live AH price%s", liveCount, liveCount == 1 and "" or "s") or "")
  local head = { tiles = tiles,
    note = stamp .. (plan.banner or "Steps tick off as you do them; the plan refills with what's left. Hover any step for the math.") }

  -- Done snapshots and open steps, merged per section (done first).
  local entries = {}
  for id, v in pairs(d.ids) do
    if type(v) == "table" and v.section then entries[#entries + 1] = { done = true, id = id, s = v } end
  end
  for _, s in ipairs(plan.steps) do entries[#entries + 1] = { id = s.id, s = s } end
  for i, e in ipairs(entries) do e.idx = i end
  table.sort(entries, function(a, b)
    local sa, sb = SECTION_ORDER[a.s.section] or 9, SECTION_ORDER[b.s.section] or 9
    if sa ~= sb then return sa < sb end
    if (a.done or false) ~= (b.done or false) then return a.done == true end
    if (a.s.gold or 0) ~= (b.s.gold or 0) then return (a.s.gold or 0) > (b.s.gold or 0) end
    return a.idx < b.idx
  end)

  -- "Me" mode: only this character's steps. Steps another character does with
  -- your materials become "mail your share"; account-wide advice stays.
  local me = ns.db.plan and ns.db.plan.mine and UnitName("player")
  local hidden = 0
  if me then
    local mine = {}
    for _, e in ipairs(entries) do
      local s = e.s
      local mailer = false
      for _, c in ipairs(s.mailers or {}) do if c == me then mailer = true end end
      local vendorMe = false
      for _, c in ipairs(s.chars or {}) do if c == me then vendorMe = true end end
      if s.char == me or vendorMe or (s.info and not s.char) then
        mine[#mine + 1] = e
      elseif mailer then
        mine[#mine + 1] = { done = e.done, id = e.id, idx = e.idx, mailTo = s.char, s = s }
      else
        hidden = hidden + 1
      end
    end
    entries = mine
    -- Tiles for this character only (wallet tier and spending limit stay account-wide).
    local dn, total, gold, doneGoldMe, mins, doneMins = 0, 0, 0, 0, 0, 0
    for _, e in ipairs(entries) do
      local st = e.s
      if not st.info then
        total = total + 1
        local m = e.mailTo and ns.Data.plan.minutesMail or (st.minutes or 0)
        mins = mins + m
        if e.done then dn, doneMins = dn + 1, doneMins + m end
        if not e.mailTo then
          gold = gold + (st.gold or 0)
          if e.done then doneGoldMe = doneGoldMe + (st.gold or 0) end
        end
      end
    end
    head.tiles[2] = { "Done today", string.format("%d of %d", dn, total), { "Done today: " .. me,
      "Steps for this character, including mailing your materials to others.",
      string.format("Whole plan: %d of %d.", doneCount, doneCount + openCount) } }
    head.tiles[3] = { "Plan earns", "|cff00ff00+" .. Money(gold) .. "|r", { "Plan earns: " .. me,
      "Done: " .. Money(doneGoldMe) .. ".  Still to do: " .. Money(gold - doneGoldMe) .. ".",
      "Whole plan: +" .. Money(plan.gold_total + doneGold) .. "." } }
    head.tiles[4] = { "Time", string.format("%.0f min", mins), { "Time: " .. me,
      string.format("Done: %.0f min. Still to do: %.0f min.", doneMins, mins - doneMins),
      string.format("Whole plan: %.0f of %d min.", doneMinutes + plan.minutes_used, plan.total) } }
    head.note = string.format("|cff88ccffShowing %s's steps only|r (%d for other characters hidden; click Me to show all).   ", me, hidden)
      .. (head.note or "")
  end

  local out, last = {}, nil
  for _, e in ipairs(entries) do
    local s = e.s
    if s.section ~= last then
      out[#out + 1] = { header = s.section }
      last = s.section
    end
    local why, partial
    if e.done then
      why = { s.auto and "Done: Goblin Guide saw it happen." or "Ticked off by you.", s.text,
              "Untick to bring it back into the plan." }
    else
      why = { s.info and "Timing" or "Why this?", s.text }
      for _, w in ipairs(s.why or {}) do why[#why + 1] = w end
      local isDone, progress = false, nil
      if ns.Progress and d.planned[s.id] then isDone, progress = ns.Progress.IsDone(s.id, s, d.planned[s.id]) end
      if type(progress) == "number" and progress > 0 then
        why[#why + 1] = string.format("|cff00ff00Progress today: %d of %d.|r", progress, d.planned[s.id].n)
        partial = string.format("  |cff00ff00%d of %d %s|r", progress, d.planned[s.id].n,
          s.section == "Post" and "posted" or s.section == "Craft" and "made" or "done")
      end
      if (s.gold or 0) > 0 then
        why[#why + 1] = string.format("About +%s for %.1f minutes (%s a minute).",
          Money(s.gold), s.minutes, Money(s.gold / math.max(s.minutes or 0, 0.1)))
      end
    end
    local text = s.text .. (partial or "")
    if e.mailTo then
      local held
      if s.itemID and lastHoldings and lastHoldings[s.itemID] then held = lastHoldings[s.itemID].holders[me] end
      if s.itemID then
        text = string.format("Mail %s%s to %s", held and (held .. " ") or "", ns.ItemLabel(s.itemID), e.mailTo)
      else
        local what = (s.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%s+%(mail from.*$", "")
        text = string.format("Mail your materials to %s  |cffaaaaaa(for: %s)|r", e.mailTo, what)
      end
      why = { "Mail to " .. e.mailTo, e.mailTo .. " does this step with materials you hold:", s.text,
              "It ticks off when " .. e.mailTo .. " finishes it." }
    end
    out[#out + 1] = {
      cells = { e.mailTo and ("|cff88ccff" .. me .. "|r") or s.char and ("|cff88ccff" .. s.char .. "|r") or "|cffaaaaaaanyone|r", text,
                (not e.mailTo and (s.gold or 0) > 0) and ("|cff00ff00+|r" .. Money(s.gold)) or "",
                s.info and "" or string.format("%.1f min", e.mailTo and ns.Data.plan.minutesMail or s.minutes or 0) },
      why = why, checkId = (not s.info and not e.mailTo) and e.id or nil, dim = e.mailTo and e.done or nil,
      detail = (not e.done) and s.detail or nil, onClick = (not e.done) and s.onClick or nil,
      clickHint = s.clickHint, itemID = s.info and s.itemID or nil, searchID = s.itemID,
    }
  end
  if #entries == 0 then
    out[#out + 1] = { header = "Nothing worth doing right now. Try more minutes, or check back after a scan." }
  elseif openCount == 0 then
    out[#out + 1] = { header = "|cff00ff00Today's plan is done.|r  Pick more minutes for more steps." }
  end
  return head, out
end

ns.UI.RegisterTab({
  key = "plan", title = "Plan", order = 1,
  columns = { { "Who", 80 }, { "Step", 520 }, { "Gold", 92, "RIGHT" }, { "Time", 64, "RIGHT" } },
  build = Build,
  isChecked = function(id) return Day().ids[id] and true or false end,
  setChecked = function(id, v)
    local d = Day()
    if v then
      d.ids[id] = lastRows[id] and Snap(lastRows[id]) or true
      d.off[id] = nil
    else
      d.ids[id] = nil
      d.off[id] = true   -- you unticked it: don't auto-tick it again today
    end
    ns.UI.Refresh()      -- the plan refills the freed (or used) minutes
  end,
  toolbar = function(parent, anchor)
    local buttons, prev = {}, anchor
    for _, m in ipairs({ 60, 30, 10 }) do
      local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
      b:SetSize(38, 22)
      b:SetPoint("RIGHT", prev, "LEFT", -2, 0)
      b:SetText(m .. "m")
      b:SetScript("OnClick", function()
        ns.db.plan = ns.db.plan or {}
        ns.db.plan.minutes = m
        ns.UI.Refresh()
      end)
      buttons[#buttons + 1] = b
      prev = b
    end
    -- Me / All: only the logged-in character's steps.
    local me = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    me:SetSize(44, 22)
    me:SetPoint("RIGHT", prev, "LEFT", -6, 0)
    local function Label()
      local on = ns.db.plan and ns.db.plan.mine
      me:SetText(on and "|cff88ccffMe|r" or "All")
    end
    Label()
    me:SetScript("OnClick", function()
      ns.db.plan = ns.db.plan or {}
      ns.db.plan.mine = not ns.db.plan.mine or nil
      Label()
      ns.UI.Refresh()
    end)
    me:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
      GameTooltip:AddLine("Whose steps", 1, 0.82, 0)
      GameTooltip:AddLine("All: every character's steps. Me: only the character you're playing,", 0.9, 0.9, 0.9, true)
      GameTooltip:AddLine("plus 'mail your share' where another character needs your materials.", 0.9, 0.9, 0.9, true)
      GameTooltip:AddLine("Click to switch. /gg me does the same.", 0, 0.8, 1, true)
      GameTooltip:Show()
    end)
    me:SetScript("OnLeave", function() GameTooltip:Hide() end)
    buttons[#buttons + 1] = me
    ns.PlanMeLabel = Label
    return buttons
  end,
})

ns.commands.minutes = function(arg)
  local m = tonumber(arg)
  if not m or m < 1 then ns.Print("usage: /gg minutes 10|30|60") return end
  ns.db.plan = ns.db.plan or {}
  ns.db.plan.minutes = m
  ns.UI.Open("plan")
end

ns.commands.me = function()
  ns.db.plan = ns.db.plan or {}
  ns.db.plan.mine = not ns.db.plan.mine or nil
  if ns.PlanMeLabel then ns.PlanMeLabel() end
  ns.UI.Open("plan")
end
