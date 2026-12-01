-- Extra plan methods (PLAN.md strategy engine) and the AH helpers around them:
--   pattern flips   Peddler+: recipes a vendor sells for less than the AH pays
--   dip-buys        Merchant+: items below their usual low, relist at normal
--   shopping list   sends the plan's Buy steps to an Auctionator shopping list
--   post advice     market type (deep / thin / yours) and the best hours to post
-- All advice: every purchase and post is still your click.
local ADDON, ns = ...

local function Money(c) return ns.Money(c) end

local function Name(itemID)
  local get = (C_Item and C_Item.GetItemNameByID) or nil
  local n = get and get(itemID)
  if not n then
    local info = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    n = info and info(itemID)
  end
  return n
end

-------------------------------------------------------------------------------
-- Pattern flips
-------------------------------------------------------------------------------

local recipeItems   -- recipe items Goldwright has prices for (found once per session)
local function RecipeItems()
  if recipeItems then return recipeItems end
  recipeItems = {}
  local pack = ns.GoldwrightPack and ns.GoldwrightPack()
  local instant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
  if not (pack and pack.items and instant) then return recipeItems end
  for id in pairs(pack.items) do
    if type(id) == "number" then
      local ok, _, _, _, _, _, classID = pcall(instant, id)
      if ok and classID == 9 then recipeItems[#recipeItems + 1] = id end   -- 9 = Recipe
    end
  end
  return recipeItems
end

local function PatternFlips(cands, plan)
  local P = ns.Data.plan
  for _, id in ipairs(RecipeItems()) do
    local vendor = ns.TSMValue("VendorBuy", "i:" .. id)
    local house = ns.HouseSoldPerDay(id)
    if vendor and house and house >= P.minFlipSoldPerDay then
      local b = ns.PriceBand(id)
      local sell = (b.normal and b.cur) and math.min(b.normal, b.cur) or b.normal or b.cur
      local net = sell and sell * (1 - ns.Data.liquidity.ahCut)
      local profit = net and (net - vendor)
      if profit and profit >= P.minFlipGold and profit >= vendor * P.minFlipMargin then
        local maxUnits = math.max(1, math.min(3, math.floor(house * P.daysHeld * P.houseCapture)))
        cands[#cands + 1] = {
          section = "Buy", id = "flip:" .. id, itemID = id, dedupe = "flip:" .. id,
          unitGold = profit, unitShow = profit, unitBuy = vendor, unitMinutes = 0.5,
          baseMinutes = P.minutesVendorTrip + P.minutesPost, maxUnits = maxUnits,
          describe = function(n)
            return string.format("Pattern flip: buy %d %s from a vendor (%s), post at ~%s", n, ns.ItemLabel(id),
              Money(vendor), Money(sell))
          end,
          why = {
            string.format("A vendor sells it for %s (TSM's vendor price); it sells for %s on your AH.", Money(vendor), Money(sell)),
            string.format("About %s profit each after the 5%% cut; ~%.1f sell a day on your house.", Money(profit), house),
            "Many pattern vendors only stock one or two at a time; check Wowhead for where it's sold.",
          },
        }
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Dip-buys
-------------------------------------------------------------------------------

local function DipBuys(cands, plan, holdings)
  local P = ns.Data.plan
  local spec = plan.liquid * plan.tier.speculation
  local _, _, phase = ns.CalendarNow()
  local pool = {}
  for id in pairs(ns.db.priceLog or {}) do pool[id] = true end
  for id in pairs(ns.Data.raidDemand) do pool[id] = true end
  for id in pairs(holdings or {}) do pool[id] = true end
  for id in pairs(pool) do
    local b = ns.PriceBand(id)
    -- Below its usual low, not sliding, and not a raid mat in the post-launch flood.
    if b.zone == "buy" and b.trend ~= "down" and not (phase == "flood" and ns.Data.raidDemand[id]) then
      local net = b.normal * (1 - ns.Data.liquidity.ahCut)
      local profit = net - b.cur
      local house = ns.HouseSoldPerDay(id)
      if profit >= b.cur * P.minDipMargin and house then
        local maxUnits = math.min(math.floor(spec / b.cur), math.floor(house * P.daysHeld * P.houseCapture))
        if maxUnits >= 1 then
          cands[#cands + 1] = {
            section = "Buy", id = "dip:" .. id, itemID = id, dedupe = "dip:" .. id,
            unitGold = profit, unitShow = profit, unitBuy = b.cur, unitMinutes = 0.02,
            baseMinutes = P.minutesBuyItem + P.minutesPost, maxUnits = maxUnits,
            shopPerUnit = { { id, 1, b.buyUnder } },
            describe = function(n)
              return string.format("Dip-buy %d %s under %s, relist at ~%s", n, ns.ItemLabel(id), Money(b.buyUnder), Money(b.normal))
            end,
            why = { ns.BandLine(b), string.format("Relisting at normal earns ~%s each after the cut.", Money(profit)),
              string.format("Speculation: your tier may hold up to %s in buy-low positions.", Money(spec)),
              "Skips items that are still falling, and raid mats after launch." },
          }
        end
      end
    end
  end
end

-------------------------------------------------------------------------------
-- Raid consumable cycle: before an event, craft the consumables raid week
-- buys and hold them (the Hold section keeps them until the sell window,
-- Market.lua). Every tier crafts from its own mats; Peddler+ may buy mats,
-- but never ones already in a sell zone or spiking.
-------------------------------------------------------------------------------

local raidStatus   -- why the cycle had nothing, for the Timing row

local function RaidCycle(cands, plan, holdings, listed)
  local P, R, C = ns.Data.plan, ns.Data.raidCycle, ns.Data.calendar
  raidStatus = nil
  local e, days = ns.CalendarNow()
  if not (e and R) then return end
  if days <= C.sellAllBefore or days > R.startDays then return end
  local cut = ns.Data.liquidity.ahCut
  local canBuy = plan.tier.methods and plan.tier.methods.raidBuy
  local known, made, highNotes = 0, 0, {}
  for key, c in pairs(ns.db.chars) do
    local crafter = key:match("^[^%-]+")
    for prof, r in pairs(c.recipes or {}) do
      for recipeID, rec in pairs(r.list or {}) do
        local tag = rec.out and ns.Data.raidDemand[rec.out]
        if tag and rec.reagents and #rec.reagents > 0 then
          known = known + 1
          local b = ns.PriceBand(rec.out)
          local op = ns.ItemPrice(rec.out)
          local normal = b.normal or op.net and op.net / (1 - cut)
          if normal then
            local expect = normal * R.expectLift
            if b.sellOver then expect = math.min(expect, math.max(b.sellOver, normal)) end
            local outQty = ((rec.qMin or 1) + (rec.qMax or rec.qMin or 1)) / 2
            local value = expect * (1 - cut) * outQty
            local house = ns.HouseSoldPerDay(rec.out) or (op.spd and op.spd * P.houseShare) or 0
            local already = (holdings[rec.out] and holdings[rec.out].count or 0) + (listed and listed[rec.out] or 0)
            local demand = math.floor((house * P.houseCapture * R.sellDays - already) / outQty)
            if demand >= 1 then
              local owned, raw, buy, vendor, buyOK, uses, shop = math.huge, 0, 0, 0, true, {}, {}
              local high = {}
              for _, rg in ipairs(rec.reagents) do
                local id, need = rg[1], rg[2]
                local rp = ns.ItemPrice(id)
                if rp.vendorBuy then
                  vendor = vendor + need * rp.vendorBuy
                else
                  local h = holdings[id]
                  owned = math.min(owned, math.floor((h and h.count or 0) / need))
                  raw = raw + need * (rp.net or rp.vendor or 0)
                  uses[id] = need
                  local mb = ns.PriceBand(id)
                  if mb.zone == "sell" or mb.zone == "spike" then high[#high + 1] = ns.ItemLabel(id) end
                  if rp.buy then
                    buy = buy + need * rp.buy
                    shop[#shop + 1] = { id, need, mb.buyUnder or rp.buy }
                  else buyOK = false end
                end
              end
              local name = rec.name or ns.ItemLabel(rec.out)
              local timing = string.format("%s: %s in %d days. Expected raid-week price ~%s each (normal %s x %.2f, "
                .. "capped at the sell-over edge; a guess in Data/Plan.lua raidCycle).", tag, e.name, days,
                Money(expect), Money(normal), R.expectLift)
              local weekly = "Weekly rhythm: mats are usually cheapest Saturday-Sunday, consumables sell best around the Tuesday reset."
              -- From your own mats: gain over selling the mats raw today.
              local gain = value - raw - vendor
              if owned ~= math.huge and owned >= 1 and gain >= P.minGainPerCraft then
                made = made + 1
                cands[#cands + 1] = {
                  section = "Craft", id = "raidcraft:" .. crafter .. ":" .. recipeID, char = crafter, recipeID = recipeID,
                  dedupe = rec.out, unitGold = gain, unitMinutes = P.minutesPerCraft, unitBuy = vendor,
                  baseMinutes = P.minutesCraftBatch, maxUnits = math.min(owned, demand), perUnitUses = uses,
                  describe = function(n)
                    return string.format("Raid prep: craft %d %s from your mats, keep them for raid week", n, name)
                  end,
                  why = { timing, string.format("Gain over selling the mats raw today: %s a craft.", Money(gain)),
                    string.format("Aims at %d raid days of your share of sales.", R.sellDays),
                    "They show under Hold until the sell window opens, then in Post.", weekly },
                }
              end
              -- Buying the mats (Peddler+), only when none of them is already high.
              local profit = value - buy - vendor
              if canBuy and buyOK and buy > 0 and #high == 0 and profit >= (buy + vendor) * R.minMargin then
                local maxUnits = demand
                if plan.tier.speculation then
                  maxUnits = math.min(maxUnits, math.floor(plan.liquid * plan.tier.speculation / (buy + vendor)))
                end
                if maxUnits >= 1 then
                  made = made + 1
                  cands[#cands + 1] = {
                    section = "Buy", id = "raidbuy:" .. crafter .. ":" .. recipeID, char = crafter, recipeID = recipeID,
                    dedupe = rec.out, unitGold = profit, unitShow = profit, unitBuy = buy + vendor,
                    unitMinutes = P.minutesPerCraft, baseMinutes = P.minutesCraftBatch + #shop * P.minutesBuyItem,
                    maxUnits = maxUnits, shopPerUnit = shop,
                    describe = function(n)
                      return string.format("Raid prep: buy mats and craft %d %s, keep them for raid week", n, name)
                    end,
                    why = { timing, string.format("Mats cost ~%s a craft; expected ~%s after the cut: ~%s profit.",
                      Money(buy + vendor), Money(value), Money(profit)),
                      string.format("Needs at least %d%% over cost: it's a bet that raid week lifts the price.", R.minMargin * 100),
                      "None of the mats is in a sell zone right now.", weekly },
                  }
                end
              elseif canBuy and #high > 0 then
                highNotes[#highNotes + 1] = name .. ": mats are high now (" .. table.concat(high, ", ") .. "), so no buying."
              end
            end
          end
        end
      end
    end
  end
  if made > 0 then
    raidStatus = nil
  elseif #highNotes > 0 then
    raidStatus = table.concat(highNotes, " ")
  elseif known > 0 then
    raidStatus = string.format("You know %d raid-consumable recipe%s, but none pays right now from your mats or at today's prices.",
      known, known == 1 and "" or "s")
  else
    raidStatus = "None of your characters knows a raid-consumable recipe (Alchemy potions and elixirs, "
      .. "Blacksmithing sharpening stones, Leatherworking Rugged Armor Kits). Open a profession window to sync recipes."
  end
end

function ns.RaidCycleRow()
  local e, days = ns.CalendarNow()
  if not (raidStatus and e and days > ns.Data.calendar.sellAllBefore) then return nil end
  return { section = "Timing", id = "raidcycle", info = true, gold = 0, minutes = 0,
    text = "|cffaaaaaaRaid prep crafts: nothing to make yet|r",
    why = { "Raid consumable cycle", raidStatus,
      "When a character knows one, Goblin Guide suggests crafting it before " .. e.name
        .. " and holding it for raid week (Peddler+ may also buy the mats)." } }
end

function ns.TierSteps(cands, plan, holdings, listed)
  local m = plan.tier.methods or {}
  if m.patternFlips then PatternFlips(cands, plan) end
  if m.dipBuys and plan.tier.speculation then DipBuys(cands, plan, holdings) end
  RaidCycle(cands, plan, holdings, listed)
end

-------------------------------------------------------------------------------
-- Path to the next wallet tier: progress, pace and what it unlocks.
-- Pace: your liquid gold's measured daily change (saved each day). Today's
-- plan isn't a pace: posting items already counted as liquid doesn't grow it.
-------------------------------------------------------------------------------

local function RecordWealth(liquid)
  ns.db.wealth = ns.db.wealth or {}
  local day = date("%Y-%m-%d")
  ns.db.wealth[day] = liquid
  local cutoff = date("%Y-%m-%d", time() - 60 * 86400)
  for d in pairs(ns.db.wealth) do if d < cutoff then ns.db.wealth[d] = nil end end
end

local function Pace(plan)
  local days = {}
  for d in pairs(ns.db.wealth or {}) do
    if d >= date("%Y-%m-%d", time() - 14 * 86400) then days[#days + 1] = d end
  end
  table.sort(days)
  if #days >= 3 then
    local function T(d) local y, m, dd = d:match("(%d+)-(%d+)-(%d+)") return time({ year = y, month = m, day = dd, hour = 12 }) end
    local span = (T(days[#days]) - T(days[1])) / 86400
    if span >= 2 then
      return (ns.db.wealth[days[#days]] - ns.db.wealth[days[1]]) / span,
        string.format("your liquid gold's change over the last %d days", span)
    end
  end
  -- No estimate before then: the plan's gold mostly turns items already
  -- counted as liquid into gold, which doesn't move liquid gold.
  return nil, string.format("needs 3 days of history (%d so far); Goblin Guide saves your liquid gold each day", #days)
end

-- Milestones (Data/Plan.lua, GOBLIN_PATH.md): checked against saved
-- character data. Returns done, progress text, who.
local function CharData(short)
  for key, c in pairs(ns.db.chars) do
    if key:match("^[^%-]+") == short then return c end
  end
end

local function Prof(c, skillLine)
  for _, p in pairs(c and c.professions or {}) do
    if type(p) == "table" and p.skillLine == skillLine then return p end
  end
end

local function CheckMilestone(m, plan)
  ns.db.milestones = ns.db.milestones or {}
  if ns.db.milestones[m.id] then return true, "ticked", m.char end
  if m.manual then return false, "click to tick", m.char end
  if m.liquid then
    return plan.liquid >= m.liquid, Money(plan.liquid) .. " / " .. Money(m.liquid)
  end
  if m.item then
    local h = ns.Holdings and select(1, ns.Holdings())
    local n = h and h[m.item] and h[m.item].count or 0
    return n > 0, n > 0 and "you have one" or "not yet"
  end
  local chars = {}
  if m.char then chars[1] = m.char
  else
    for key in pairs(ns.db.chars) do chars[#chars + 1] = key:match("^[^%-]+") end
    table.sort(chars)   -- ties go to the same character every time
  end
  local best, bestText, bestWho, bestScore = false, "not seen yet", m.char, -math.huge
  for _, who in ipairs(chars) do
    local c = CharData(who)
    local done, text, score = false, "not seen yet", 0
    if c then
      if m.level then
        local lv = c.level or 0
        done, text, score = lv >= m.level, string.format("level %d / %d", lv, m.level), lv
      elseif m.skill then
        local p = Prof(c, m.skill)
        if not p then text = "not learned"
        elseif m.max then done, text, score = (p.max or 0) >= m.max, string.format("can train to %d / %d", p.max or 0, m.max), p.max or 0
        else done, text, score = (p.skill or 0) >= m.min, string.format("%d / %d", p.skill or 0, m.min), p.skill or 0 end
      elseif m.has then
        local missing = 0
        for _, line in ipairs(m.has) do if not Prof(c, line) then missing = missing + 1 end end
        done, text, score = missing == 0, missing == 0 and "done" or string.format("%d to learn", missing), -missing
      elseif m.recipe then
        local found = false
        for _, r in pairs(c.recipes or {}) do
          for _, rec in pairs(r.list or {}) do
            if rec.name and rec.name:find(m.recipe, 1, true) then found = true end
          end
        end
        done, text = found, found and "learned" or "not learned (open the profession window to sync)"
      end
    end
    if done or score > bestScore then best, bestText, bestWho, bestScore = done, text, who, score end
    if done then break end
  end
  return best, bestText, bestWho
end

-- { m, done, text, who } for every milestone, in order.
function ns.Milestones(plan)
  local out = {}
  for _, m in ipairs(ns.Data.milestones or {}) do
    local ok, done, text, who = pcall(CheckMilestone, m, plan)
    if not ok then done, text = false, "?" end
    out[#out + 1] = { m = m, done = done, text = text, who = who }
  end
  return out
end

local function MilestoneLines(plan)
  local out = { { header = "Milestones  |cffaaaaaa(GOBLIN_PATH.md; they tick themselves off; click a manual one to tick it)|r" } }
  for i, r in ipairs(ns.Milestones(plan)) do
    local m = r.m
    out[#out + 1] = {
      cells = { r.done and "|cff00ff00done|r" or string.format("%d.", i), (r.done and "|cffaaaaaa" or "") .. m.text .. (r.done and "|r" or ""),
        r.who and ("|cff88ccff" .. r.who .. "|r") or "|cffaaaaaaanyone|r", r.text, "|cffaaaaaa" .. (m.unlocks or "") .. "|r" },
      why = { m.text, "Unlocks: " .. (m.unlocks or "-"), "Progress: " .. r.text,
        (m.manual or ns.db.milestones[m.id]) and "Click to tick or untick." or "Ticks itself off from your characters' saved data." },
      onClick = (m.manual or ns.db.milestones[m.id]) and function()
        ns.db.milestones[m.id] = (not ns.db.milestones[m.id]) or nil
        ns.UI.Refresh()
      end or nil,
      clickHint = (m.manual or ns.db.milestones[m.id]) and (ns.db.milestones[m.id] and "Click to untick." or "Click to tick.") or nil,
    }
  end
  return out
end

function ns.TierPath(plan)
  RecordWealth(plan.liquid)
  local tiers = ns.Data.tiers
  local idx = 1
  for i, t in ipairs(tiers) do if t == plan.tier then idx = i end end
  local nextT = tiers[idx + 1]
  local floor = idx > 1 and tiers[idx - 1].upTo or 0
  local goal = plan.tier.upTo
  local pct = nextT and math.max(0, math.min(1, (plan.liquid - floor) / (goal - floor))) or 1
  local pace, paceSrc = Pace(plan)
  local eta
  if nextT and pace and pace > 0 then eta = math.ceil((goal - plan.liquid) / pace) end
  local text
  if nextT then
    text = string.format("Path: %s |cffaaaaaa->|r %s  %s of %s liquid (%d%%)%s", plan.tier.name, nextT.name,
      Money(plan.liquid), Money(goal), math.floor(pct * 100),
      eta and string.format("  |cffaaaaaa~%d day%s at %s/day|r", eta, eta == 1 and "" or "s", Money(math.floor(pace)))
        or (pace and pace <= 0) and "  |cffff5555shrinking lately|r" or "")
  else
    text = string.format("Path: %s, the top tier  |cffaaaaaa(%s liquid)|r", plan.tier.name, Money(plan.liquid))
  end
  plan.tierPct, plan.tierEta = pct, eta
  local nextLines, doneN, total = {}, 0, 0
  for _, r in ipairs(ns.Milestones(plan)) do
    total = total + 1
    if r.done then doneN = doneN + 1
    elseif #nextLines < 3 then nextLines[#nextLines + 1] = r end
  end
  local first = nextLines[1]
  plan.milestoneRow = first and {
    section = "Path", id = "milestone", info = true, gold = 0, minutes = 0,
    text = string.format("Next: %s%s  |cffaaaaaa(%s)  %d of %d milestones|r", first.who and (first.who .. ": ") or "",
      first.m.text, first.text, doneN, total),
    why = (function()
      local w = { "Next milestones" }
      for i, r in ipairs(nextLines) do
        w[#w + 1] = string.format("%d. %s%s (%s): %s", i, r.who and (r.who .. ": ") or "", r.m.text, r.text, r.m.unlocks or "")
      end
      w[#w + 1] = "Click for the full list."
      return w
    end)(),
  } or nil
  local row = {
    section = "Path", id = "path", info = true, gold = 0, minutes = 0, text = text,
    why = { "Path to the next wallet tier",
      "Liquid gold = gold on hand + items that sell fast (Assets tab).",
      nextT and ("Next: " .. nextT.name .. " unlocks " .. (nextT.unlocks or "more methods") .. ".") or nil,
      pace and string.format("Pace: %s a day, from %s.", Money(math.floor(pace)), paceSrc) or ("Pace: " .. paceSrc .. "."),
      "What grows liquid gold: crafting (adds value), selling slow items and junk (not counted as liquid),",
      "and buying low. Posting fast sellers mostly turns items you already count into gold.",
      "Click for the milestones and every tier." },
    detail = {
      title = "Path to full goblin",
      columns = { { "", 40 }, { "Step", 330 }, { "Who", 80 }, { "Progress", 150 }, { "Unlocks", 360 } },
      build = function()
        local out = MilestoneLines(plan)
        out[#out + 1] = { header = "Wallet tiers  |cffaaaaaa(liquid gold)|r" }
        for i, t in ipairs(tiers) do
          local from = i > 1 and tiers[i - 1].upTo or 0
          local state
          if i < idx then state = "|cff00ff00done|r"
          elseif i == idx then state = "|cffffd100you|r"
          elseif i == idx + 1 then state = eta and ("~" .. eta .. "d") or "next" else state = "" end
          out[#out + 1] = { cells = { state, t.name, "", (from > 0 and Money(from) or "0") .. "+", "|cffaaaaaa" .. (t.unlocks or "") .. "|r" } }
        end
        return { tiles = {
          { "Tier", plan.tier.name }, { "Liquid", Money(plan.liquid) },
          { "Progress", nextT and string.format("%d%%", math.floor(pct * 100)) or "top" },
          { "Pace", pace and (Money(math.floor(pace)) .. "/day") or "-", { "Pace", paceSrc } },
          { "ETA", eta and (eta .. " days") or "-" } },
          note = "Milestones, tiers and unlocks live in Data/Plan.lua." }, out
      end,
    },
  }
  if plan.milestoneRow then plan.milestoneRow.detail = row.detail end
  return row
end

-------------------------------------------------------------------------------
-- Auctionator shopping list from the plan's Buy steps
-------------------------------------------------------------------------------

local LIST = "Goblin Guide"

local function Export(plan)
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.CreateShoppingList and api.ConvertToSearchString) then
    ns.Print("Auctionator isn't loaded.") return
  end
  local wanted = {}
  for _, s in ipairs(plan.steps) do
    if s.section == "Buy" and s.n and s.shopPerUnit then
      for _, e in ipairs(s.shopPerUnit) do
        local w = wanted[e[1]] or { qty = 0, max = 0 }
        w.qty = w.qty + e[2] * s.n
        w.max = math.max(w.max, math.floor(e[3] * 1.10))   -- 10% slack over the planned price
        wanted[e[1]] = w
      end
    end
  end
  local strings, missing = {}, 0
  for id, w in pairs(wanted) do
    local name = Name(id)
    if name then
      strings[#strings + 1] = api.ConvertToSearchString("GoblinGuide",
        { searchString = name, isExact = true, maxPrice = w.max, quantity = w.qty })
    else
      missing = missing + 1
      if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
    end
  end
  if #strings == 0 then ns.Print("Nothing to buy in today's plan.") return end
  api.CreateShoppingList("GoblinGuide", LIST, strings)
  ns.Print(string.format("Auctionator shopping list '%s': %d item%s with max prices.%s", LIST, #strings,
    #strings == 1 and "" or "s", missing > 0 and (" " .. missing .. " still loading; click again in a moment.") or ""))
end

-- An info row under the Buy section that sends the list.
function ns.ShoppingRow(plan)
  local n = 0
  for _, s in ipairs(plan.steps) do if s.section == "Buy" and s.n and s.shopPerUnit then n = n + 1 end end
  if n == 0 or not (Auctionator and Auctionator.API) then return nil end
  return { section = "Buy", id = "shop", info = true, gold = 0, minutes = 0,
    text = string.format("|cff00ccffSend %d buy step%s to an Auctionator shopping list|r", n, n == 1 and "" or "s"),
    why = { "Creates (or replaces) the Auctionator shopping list 'Goblin Guide'",
            "with each material, the quantity and a max price 10% over the plan's price.",
            "At the AH, Auctionator's Shopping tab searches it in one click; buying stays your click." },
    onClick = function() ns.Safe("shopping list", Export, plan) end, clickHint = "Click to send it." }
end

ns.commands.shop = function()
  local plan = ns.BuildPlan()
  if plan then Export(plan) end
end

-------------------------------------------------------------------------------
-- Post advice: market type and best hours
-------------------------------------------------------------------------------

function ns.PostHowNote(itemID)
  local bits = {}
  local m = ns.MarketType and ns.MarketType(itemID)
  if m then bits[#bits + 1] = m.tactic end
  local best = ns.BestHours and ns.BestHours(itemID)
  if best then
    bits[#bits + 1] = string.format("Prices run highest around %s your time (+%.0f%% over the day's median, last 14 days).",
      ns.HoursText(best), best.premium * 100)
  end
  if #bits == 0 then return nil end
  return table.concat(bits, " ")
end
