-- Spike probe: which APIs and helper addons this client has. Saved to
-- GoblinGuideDB.probe so it can be read outside the game, and printed by
-- /gg probe. Answers the plan's "verify in game" checklist where an API can.
local ADDON, ns = ...

local M = { events = { AUCTION_HOUSE_SHOW = true } }
ns.modules.Probe = M

local FUNCTIONS = {
  -- professions / recipes / cooldowns
  "GetProfessions", "GetProfessionInfo", "GetNumSkillLines", "GetSkillLineInfo",
  "C_TradeSkillUI.GetAllRecipeIDs", "C_TradeSkillUI.GetRecipeInfo", "C_TradeSkillUI.GetRecipeSchematic",
  "C_TradeSkillUI.GetRecipeCooldown", "C_TradeSkillUI.GetBaseProfessionInfo", "C_TradeSkillUI.OpenTradeSkill",
  "C_TradeSkillUI.GetRecipeOutputItemData", "GetTradeSkillCooldown", "GetNumTradeSkills",
  -- items / containers
  "C_Container.GetItemCooldown", "GetItemCooldown", "C_Item.GetItemCount", "C_Item.GetItemInfo",
  -- auction house
  "C_AuctionHouse.ReplicateItems", "C_AuctionHouse.GetReplicateItemInfo",
  "C_AuctionHouse.CalculateCommodityDeposit", "C_AuctionHouse.CalculateItemDeposit",
  "C_AuctionHouse.GetItemCommodityStatus", "C_AuctionHouse.PostCommodity", "C_AuctionHouse.PostItem",
  "C_AuctionHouse.StartCommoditiesPurchase", "C_AuctionHouse.GetAuctionItemSubClasses",
  -- money / misc
  "GetMoney", "GetMoneyString", "GetCoinTextureString", "C_DateAndTime.GetSecondsUntilWeeklyReset",
  "C_DateAndTime.GetCurrentCalendarTime", "C_Calendar.GetNumDayEvents",
}

local ADDONS = {   -- helper addons and what the plan wants from them
  { "Syndicator", "inventory across bags, bank, mail and alts", function() return Syndicator and Syndicator.API end },
  { "Auctionator", "fallback prices", function() return Auctionator and Auctionator.API and Auctionator.API.v1 end },
  { "TradeSkillMaster", "fallback prices", function() return TSM_API end },
  { "ForeverProfit", "plan: extend vs build?", function() return nil end },
  { "Goldwright", "daily price history, hourly prices, house sales", function() return _G.Goldwright end },
}

-- TSM: which price sources exist and which actually have data, on a few
-- common items. The market data comes from the TSM desktop app via the
-- TradeSkillMaster_AppHelper addon.
local TSM_SOURCES = {
  "DBMarket", "DBMinBuyout", "DBHistorical", "DBRecent",
  "DBRegionMarketAvg", "DBRegionHistorical", "DBRegionSaleAvg", "DBRegionSaleRate", "DBRegionSoldPerDay",
  "VendorSell",
}
local TSM_ITEMS = {
  [2589] = "Linen Cloth", [4304] = "Thick Leather", [8170] = "Rugged Leather",
  [6372] = "Swim Speed Potion", [12360] = "Arcanite Bar", [15846] = "Salt Shaker",
}

local function ProbeTSM()
  local api = TSM_API
  if type(api) ~= "table" or type(api.GetCustomPriceValue) ~= "function" then return nil end
  local t = { time = time(), sources = {}, values = {}, keys = {} }
  if api.GetPriceSourceKeys then
    local keys = {}
    if pcall(api.GetPriceSourceKeys, keys) then
      table.sort(keys)
      t.keys = keys
    end
  end
  for _, src in ipairs(TSM_SOURCES) do
    local hits = 0
    for itemID in pairs(TSM_ITEMS) do
      local ok, v = pcall(api.GetCustomPriceValue, src, "i:" .. itemID)
      if ok and v then
        hits = hits + 1
        t.values[itemID] = t.values[itemID] or {}
        t.values[itemID][src] = v
      end
    end
    t.sources[src] = hits
  end
  local appHelper = (C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded)("TradeSkillMaster_AppHelper")
  t.appHelper = appHelper and true or false
  return t
end

local function Lookup(path)
  local t = _G
  for part in path:gmatch("[^.]+") do
    if type(t) ~= "table" then return nil end
    t = t[part]
  end
  return t
end

local function AddOnState(name)
  local isLoaded = (C_AddOns and C_AddOns.IsAddOnLoaded or IsAddOnLoaded)
  local getInfo = (C_AddOns and C_AddOns.GetAddOnInfo or GetAddOnInfo)
  if isLoaded and isLoaded(name) then return "loaded" end
  if getInfo then
    local ok, _, title, _, _, reason = pcall(getInfo, name)
    if ok and title and reason ~= "MISSING" then return "installed, not loaded" end
  end
  return "missing"
end

local function Run()
  local p = ns.db.probe
  p.time = time()
  p.build = { GetBuildInfo() }
  p.functions = {}
  for _, path in ipairs(FUNCTIONS) do
    p.functions[path] = type(Lookup(path)) == "function"
  end
  p.addons = {}
  for _, a in ipairs(ADDONS) do
    p.addons[a[1]] = { state = AddOnState(a[1]), api = a[3]() and true or false, use = a[2] }
  end
  local okT, tsm = pcall(ProbeTSM)
  p.tsm = okT and tsm or { error = tostring(tsm) }
  if C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset then
    local ok, s = pcall(C_DateAndTime.GetSecondsUntilWeeklyReset)
    if ok and s then p.weeklyResetAt = time() + s end
  end
  return p
end

-- Auction durations: the plan asks 2/8/24h vs 12/24/48h. With the AH open,
-- ask the deposit for each duration index; the indexes that answer exist.
local function ProbeAuctionHouse()
  local p = ns.db.probe
  p.ah = p.ah or {}
  local calc = C_AuctionHouse and C_AuctionHouse.CalculateCommodityDeposit
  if calc then
    local deposits = {}
    for duration = 1, 3 do
      local ok, d = pcall(calc, 2589, duration, 1)   -- Linen Cloth, any stackable works
      deposits[duration] = ok and d or ("error: " .. tostring(d))
    end
    p.ah.commodityDeposits = deposits
  end
  -- Blizzard's sell frame labels its duration choices; record them if present.
  local labels = {}
  for i, g in ipairs({ "AUCTION_DURATION_ONE", "AUCTION_DURATION_TWO", "AUCTION_DURATION_THREE" }) do
    labels[i] = tostring(_G[g])
  end
  p.ah.durationLabels = labels
  p.ah.time = time()
end

ns.RunProbe = function() return Run() end

function M.OnLogin()
  Run()
  -- TSM loads its market data a little after login; probe again shortly.
  C_Timer.After(15, function() ns.Safe("probe", Run) end)
end

function M.OnEvent(event)
  if event == "AUCTION_HOUSE_SHOW" then ProbeAuctionHouse() end
end

ns.chat.probe = function()
  local p = Run()
  local missing, present = {}, 0
  for _, path in ipairs(FUNCTIONS) do
    if p.functions[path] then present = present + 1 else missing[#missing + 1] = path end
  end
  ns.Print(string.format("client %s (build %s, interface %s): %d of %d APIs present.",
    tostring(p.build[1]), tostring(p.build[2]), tostring(p.build[4]), present, #FUNCTIONS))
  if #missing > 0 then print("  Missing: " .. table.concat(missing, ", ")) end
  for _, a in ipairs(ADDONS) do
    local s = p.addons[a[1]]
    print(string.format("  %s: %s%s (%s)", a[1], s.state, s.api and ", API ok" or "", a[2]))
  end
  local tsm = p.tsm
  if tsm and tsm.sources then
    local n = 0
    for itemID in pairs(TSM_ITEMS) do n = n + 1 end
    print(string.format("  TSM: %d price sources; AppHelper (desktop app data) %s.",
      #tsm.keys, tsm.appHelper and "loaded" or "|cffff5555not loaded|r"))
    local parts = {}
    for _, src in ipairs(TSM_SOURCES) do
      local hits = tsm.sources[src] or 0
      parts[#parts + 1] = (hits > 0 and "|cff00ff00" or "|cffff5555") .. src .. " " .. hits .. "/" .. n .. "|r"
    end
    print("    " .. table.concat(parts, ", "))
    local linen = tsm.values[2589]
    if linen then
      local bits = {}
      for _, src in ipairs(TSM_SOURCES) do
        local v = linen[src]
        -- Rate and sold-per-day aren't money; show TSM's raw number (scale unverified).
        if v then bits[#bits + 1] = src .. " " .. ((src:find("Rate") or src:find("SoldPerDay"))
          and ("raw " .. tostring(v)) or ns.Money(v)) end
      end
      print("    Linen Cloth: " .. table.concat(bits, ", "))
    end
  elseif tsm and tsm.error then
    print("  TSM: |cffff5555error|r " .. tsm.error)
  else
    print("  TSM: not loaded.")
  end
  if p.ah and p.ah.durationLabels then
    print("  AH durations: " .. table.concat(p.ah.durationLabels, " / "))
  else
    print("  AH durations: open the auction house once to check.")
  end
  if p.weeklyResetAt then print("  Weekly reset: " .. date("%a %m-%d %H:%M", p.weeklyResetAt)) end
  print("  Saved for review; /reload or log out to write it to disk.")
end

-------------------------------------------------------------------------------
-- Status tab
-------------------------------------------------------------------------------

local function Mark(ok, yes, no) return ok and ("|cff00ff00" .. (yes or "yes") .. "|r") or ("|cffff5555" .. (no or "no") .. "|r") end

ns.UI.RegisterTab({
  key = "status", title = "Status", order = 5,
  columns = { { "Check", 240 }, { "Result", 520 } },
  build = function(filter)
    local p = Run()
    local out = {}
    local function Want(section) return not filter or filter == section end
    local present, missing = 0, {}
    for _, path in ipairs(FUNCTIONS) do
      if p.functions[path] then present = present + 1 else missing[#missing + 1] = path end
    end
    local tsm = p.tsm
    local covered, sources = 0, 0
    if tsm and tsm.sources then
      for _, src in ipairs(TSM_SOURCES) do
        sources = sources + 1
        if (tsm.sources[src] or 0) > 0 then covered = covered + 1 end
      end
    end
    if Want("addons") then out[#out + 1] = { header = "Helper addons" } end
    for _, a in ipairs(Want("addons") and ADDONS or {}) do
      local st = p.addons[a[1]] or { state = "not checked yet" }
      local ok = st.state == "loaded"
      out[#out + 1] = { cells = { a[1], Mark(ok, st.state, st.state) .. (st.api and "  |cff00ff00API ok|r" or "") ..
        "   |cffaaaaaa" .. a[2] .. "|r" } }
    end
    local patch = Want("addons") and ns.PatchStatus and ns.PatchStatus()
    if patch then
      local text = patch.goldwrightBaseItem and "|cff00ff00base item|r (all suffixes together)"
        or patch.wanted and "|cffffd100not applied yet: /reload|r" or "|cffaaaaaaexact suffix (Goldwright's default)|r"
      out[#out + 1] = { cells = { "  Goldwright suffix gear", text .. "   |cffaaaaaa/gg gwsuffix switches|r" },
        why = { "Goldwright prices random-suffix gear", "Goldwright's own way: each exact suffix, often only a few listings,",
          "so one overpriced listing becomes the price. Goblin Guide makes it use the base item instead",
          "(all suffixes together), which is what the AH and TSM show. /gg gwsuffix switches; /reload applies." } }
    end
    if Want("tsm") then out[#out + 1] = { header = "TSM price data   |cffaaaaaa6 test items|r" } end
    if not Want("tsm") then
    elseif tsm and tsm.sources then
      out[#out + 1] = { cells = { "Desktop app data (AppHelper)", Mark(tsm.appHelper, "loaded", "not loaded") } }
      for _, src in ipairs(TSM_SOURCES) do
        local hits = tsm.sources[src] or 0
        out[#out + 1] = { cells = { src, Mark(hits > 0, hits .. " of 6 items", "no data") } }
      end
    else
      out[#out + 1] = { cells = { "TSM", Mark(false, nil, "not loaded") } }
    end
    if Want("game") then out[#out + 1] = { header = "Game" } end
    if not Want("game") then
    elseif p.ah and p.ah.durationLabels then
      out[#out + 1] = { cells = { "Auction durations", table.concat(p.ah.durationLabels, " / ") } }
    end
    if Want("game") and p.weeklyResetAt then out[#out + 1] = { cells = { "Weekly reset", date("%a %m-%d %H:%M", p.weeklyResetAt) } } end
    if filter == "apis" then
      out[#out + 1] = { header = "Missing APIs   |cffaaaaaaGoblin Guide uses the modern replacements|r" }
      for _, m in ipairs(missing) do out[#out + 1] = { cells = { m, "|cffaaaaaanot on this client|r" } } end
      if #missing == 0 then out[#out + 1] = { cells = { Mark(true, "none"), "" } } end
    end
    if Want("game") then out[#out + 1] = { cells = { "Missing APIs", #missing == 0 and Mark(true, "none") or ("|cffaaaaaa" .. #missing .. " (hover)|r") },
      why = { "Missing APIs", table.concat(missing, "\n"), "Goblin Guide uses the modern replacements." } } end
    if Want("vendor") then
      out[#out + 1] = { header = "Vendors refuse   |cffaaaaaanot counted at their vendor price|r" }
      local learned = ns.db.noVendor or {}
      local ids = {}
      for id in pairs(learned) do ids[#ids + 1] = id end
      table.sort(ids)
      for _, id in ipairs(ids) do
        out[#out + 1] = { cells = { ns.ItemLabel(id), "|cffffd100learned|r  |cffaaaaaa" .. learned[id] .. "|r" }, itemID = id,
          onClick = function() learned[id] = nil; ns.ClearPriceCache(); ns.UI.Refresh() end,
          clickHint = "Click to forget it (if vendors take it again)." }
      end
      local known = 0
      for _ in pairs(ns.Data.noVendor or {}) do known = known + 1 end
      out[#out + 1] = { cells = { known .. " known items", "|cffaaaaaarogue poisons and Blinding Powder (2026-11-25 hotfix, temporary)|r" },
        why = { "Known list", "Blizzard made rogue poisons and Blinding Powder bind-on-pickup on 2026-11-25 while fixing a bug.",
                "Edit Data/Liquidity.lua (noVendor) to remove them once that's fixed." } }
    end
    local errs = ns.db.errors or {}
    if Want("errors") then out[#out + 1] = { header = "Recent errors" } end
    if Want("errors") and #errs == 0 then out[#out + 1] = { cells = { Mark(true, "none"), "" } } end
    for i = Want("errors") and #errs or 0, math.max(1, #errs - 9), -1 do
      out[#out + 1] = { cells = { "", "|cffff5555" .. errs[i] .. "|r" }, why = { "Error", errs[i] } }
    end
    return { tiles = {
      { "Client", tostring(p.build[1]) .. "  |cffaaaaaa" .. tostring(p.build[4]) .. "|r" },
      { "APIs", present .. " of " .. #FUNCTIONS, nil, "apis" },
      { "TSM data", Mark(covered == sources and sources > 0, covered .. " of " .. sources .. " sources", covered .. " of " .. sources .. " sources"), nil, "tsm" },
      { "Errors", Mark(#errs == 0, "none", tostring(#errs)), nil, "errors" },
      { "Vendors refuse", tostring((function() local n = 0 for _ in pairs(ns.Data.noVendor or {}) do n = n + 1 end
          for _ in pairs(ns.db.noVendor or {}) do n = n + 1 end return n end)()), nil, "vendor" },
    }, note = "Click a tile to see just that section." }, out
  end,
})
