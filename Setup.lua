-- Setup checklist: what Goblin Guide still needs to see before the plan is
-- complete (each character's bank, mailbox and profession windows), and which
-- optional addons are feeding it prices and sales. Shown as a row at the top
-- of the plan while something is left; `/gg setup` opens the full list.
local ADDON, ns = ...

-- Gathering professions have no recipe window worth reading.
local GATHERING = { Herbalism = true, Mining = true, Skinning = true, Fishing = true }
local GATHER_LINES = { [182] = true, [186] = true, [393] = true, [356] = true }

local function Count(t)
  local n = 0
  local function walk(x, depth)
    for _, v in pairs(x) do
      if type(v) == "table" then
        if v.itemID then n = n + 1 elseif depth < 3 then walk(v, depth + 1) end
      end
    end
  end
  if type(t) == "table" then walk(t, 0) end
  return n
end

local function Short(key) return key:match("^[^%-]+") end

-- Returns rows { done, text, who, how, todo } and the number of open to-dos.
-- todo = true: something to do in game. Otherwise an optional extra.
function ns.SetupChecks()
  local rows, open = {}, 0
  local function add(r)
    rows[#rows + 1] = r
    if r.todo and not r.done then open = open + 1 end
  end

  -- Inventory
  local source = ns.InventorySource and ns.InventorySource() or "Goblin Guide"
  local own = source ~= "Syndicator"
  local synBank = {}
  if not own then
    for _, e in ipairs(ns.InventoryChars()) do
      local short = (e[2].details and e[2].details.character or e[1]):match("^[^%s%-]+")
      synBank[short] = Count(e[2].bank) + Count(e[2].bankTabs)
    end
  end

  local keys = {}
  for key in pairs(ns.db.chars) do keys[#keys + 1] = key end
  table.sort(keys)
  for _, key in ipairs(keys) do
    local c = ns.db.chars[key]
    local who = c.name or Short(key)
    local at = c.inv and c.inv.at or {}
    if own then
      add({ todo = true, done = at.bank ~= nil, who = who, text = "Visit the bank",
            how = "The game only shows the bank while it's open. Once is enough; it updates on each visit." })
      add({ todo = true, done = at.mail ~= nil, who = who, text = "Open the mailbox",
            how = "Items waiting in the mail count toward the plan." })
    else
      add({ todo = true, done = (synBank[who] or 0) > 0, who = who, text = "Visit the bank",
            how = "Syndicator records the bank when it's opened (or the bank is empty)." })
    end
    local names = {}
    for name in pairs(c.professions or {}) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      local p = c.professions[name]
      if not (GATHERING[name] or GATHER_LINES[p.skillLine or 0]) then
        local r = c.recipes and c.recipes[name]
        add({ todo = true, done = r ~= nil, who = who, text = "Open the " .. name .. " window",
              how = r and string.format("%d recipes read.", r.count or 0)
                or "Recipes can only be read with the profession window open. Once is enough; new recipes update it." })
      end
    end
  end

  -- Optional addons
  local tsm = ns.TSMValue and ns.TSMValue("DBMarket", "i:2589") ~= nil   -- Linen Cloth
  local auctionator = Auctionator and Auctionator.API and Auctionator.API.v1 and true or false
  local logged = ns.LoggedPriceCount and ns.LoggedPriceCount() or 0
  local maxDays = ns.Data.liquidity.logMaxDays
  add({ done = tsm or auctionator or logged > 0, who = "",
        text = tsm and "Prices: TSM" or auctionator and "Prices: Auctionator scans"
          or string.format("Prices: your AH log (%d item%s)", logged, logged == 1 and "" or "s"),
        how = tsm and "TSM's desktop app keeps prices for every item."
          or auctionator and "Run a scan at the AH now and then. TSM with its desktop app prices everything without scanning."
          or string.format("Search the AH for what you hold: each price you see is kept for %d days. "
            .. "TSM (with its desktop app) or Auctionator price everything without searching.", maxDays) })
  local gw = ns.GoldwrightPack and ns.GoldwrightPack() ~= nil
  local spd = ns.TSMValue and ns.TSMValue(ns.Data.liquidity.soldPerDaySource, "i:2589") ~= nil
  add({ done = gw or spd, who = "",
        text = gw and "Sales: Goldwright (your house)" or spd and "Sales: TSM (region)" or "Sales: guessed",
        how = gw and "Sell amounts come from proven sales on your house."
          or spd and "Region sales from TSM users. Goldwright adds proven sales on your house."
          or "Without sales data the plan posts one stack per item as a test. TSM or Goldwright add real sales." })
  add({ done = true, who = "",
        text = "Inventory: " .. source,
        how = own and "Log in once on each character. Syndicator, if installed, also knows items from before Goblin Guide."
          or "Syndicator tracks every character's items." })
  return rows, open
end

local function Detail()
  return {
    title = "Setup",
    columns = { { "", 40 }, { "Step", 300 }, { "Who", 110 }, { "How / why", 520 } },
    build = function()
      local rows, open = ns.SetupChecks()
      local out = {}
      local header
      for _, r in ipairs(rows) do
        local h = r.todo and "In game, once per character" or "Data sources  |cffaaaaaa(optional addons)|r"
        if h ~= header then out[#out + 1] = { header = h }; header = h end
        out[#out + 1] = { cells = { r.done and "|cff00ff00ok|r" or (r.todo and "|cffffd100to do|r" or "|cffaaaaaa-|r"),
          r.text, r.who, "|cffaaaaaa" .. r.how .. "|r" } }
      end
      return { tiles = { { "Left to do", tostring(open) },
                         { "Inventory", ns.InventorySource and ns.InventorySource() or "?" } },
               note = "Everything here is read automatically as you play; nothing to configure." }, out
    end,
  }
end
ns.SetupDetail = Detail

-- The plan's top row while something is left to do, else nil.
function ns.SetupRow()
  local rows, open = ns.SetupChecks()
  if open == 0 then return nil end
  local first = {}
  for _, r in ipairs(rows) do
    if r.todo and not r.done and #first < 2 then first[#first + 1] = r.who .. ": " .. r.text:lower() end
  end
  local why = { "Setup", "Goblin Guide fills these in as you play:" }
  for _, r in ipairs(rows) do
    if r.todo and not r.done and #why < 8 then why[#why + 1] = r.who .. ": " .. r.text end
  end
  why[#why + 1] = "Click for the full list and which addons feed prices."
  return {
    section = "Path", id = "setup", info = true, gold = 0, minutes = 0,
    text = string.format("|cffffd100Setup:|r %d left  |cffaaaaaa(%s%s)|r", open, table.concat(first, ", "),
      open > #first and ", ..." or ""),
    why = why, detail = Detail(),
  }
end

ns.commands.setup = function()
  ns.UI.Open("plan")
  ns.UI.ShowDetail(Detail())
end
