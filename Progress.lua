-- Progress: notices what you did and ticks Today's Plan off by itself.
-- Goblin Guide only watches (events and post-hooks); it never acts.
--
--   mailbox emptied           -> "Empty the mailbox" and "Collect sold auctions" for that character
--   item posted (any AH UI)   -> "Post N X" once N are posted today; "Repost undercut" once each is reposted
--   recipe crafted            -> "Craft N X" / "Buy mats ... craft N" once N are crafted today
--   sold to a vendor          -> "Sell junk" once every character holding junk has visited a vendor
--   cooldown used             -> "<cooldown> is ready"
--
-- After any of these (and bag, money or auction changes) the plan rebuilds a
-- couple of seconds later, and the window redraws if it's open.
local ADDON, ns = ...

local M = { events = {
  MAIL_SHOW = true, MAIL_INBOX_UPDATE = true, MAIL_CLOSED = true,
  MERCHANT_SHOW = true, MERCHANT_CLOSED = true,
  BAG_UPDATE_DELAYED = true, PLAYER_MONEY = true, BAG_UPDATE_COOLDOWN = true,
  OWNED_AUCTIONS_UPDATED = true, AUCTION_HOUSE_CLOSED = true,
  UNIT_SPELLCAST_SUCCEEDED = true, PLAYER_REGEN_ENABLED = true,
} }
ns.modules.Progress = M

local P = {}
ns.Progress = P

local function Me() return UnitName("player") or "?" end
local function Today() return date("%Y-%m-%d") end

-- Today's activity log. Resets at local midnight, like the checkmarks.
function P.Log()
  local l = ns.db.log
  if not l or l.day ~= Today() then
    l = { day = Today(), mail = {}, posts = {}, crafts = {}, vendored = {} }
    ns.db.log = l
  end
  return l
end

local function Bump(t, k1, k2, n)
  t[k1] = t[k1] or {}
  t[k1][k2] = (t[k1][k2] or 0) + n
end

-------------------------------------------------------------------------------
-- Rules: is a plan step done? row = what the plan showed (char, n, items,
-- chars, recipeID, itemID), planned = { n } as first planned today.
-------------------------------------------------------------------------------

local function CharKeyOf(short)
  for key in pairs(ns.db.chars) do
    if key:match("^[^%-]+") == short then return key end
  end
end

function P.IsDone(id, row, planned)
  local log = P.Log()
  local kind = id:match("^([^:]+)")
  local char = row and row.char
  local want = (planned and planned.n) or (row and row.n) or 1
  if kind == "mail" or kind == "sold" then
    return log.mail[char] ~= nil
  elseif kind == "fix" then
    local posted = log.posts[char] or {}
    for _, itemID in ipairs(row.items or {}) do
      if not posted[itemID] then return false end
    end
    return row.items ~= nil and #row.items > 0
  elseif kind == "post" then
    -- "post:ID:Char" counts that character's posts; old "post:ID" counts anyone's.
    local total = 0
    if id:match("^post:%d+:") and char then
      total = (log.posts[char] or {})[row.itemID] or 0
    else
      for _, items in pairs(log.posts) do total = total + (items[row.itemID] or 0) end
    end
    return total >= want, total
  elseif kind == "craft" or kind == "buycraft" then
    local c = log.crafts[char]
    local made = c and c[row.recipeID] or 0
    return made >= want, made
  elseif kind == "vendor" then
    if not row.chars or #row.chars == 0 then return false end
    for _, c in ipairs(row.chars) do
      if not log.vendored[c] then return false end
    end
    return true
  elseif kind == "cd" then
    local key = CharKeyOf(char)
    local cd = key and ns.db.chars[key].cooldowns and ns.db.chars[key].cooldowns[row.cdKey]
    return cd ~= nil and (cd.readyAt or 0) > time()
  end
  return false
end

-------------------------------------------------------------------------------
-- Watching
-------------------------------------------------------------------------------

local function ItemIDAt(location)
  if not (location and C_Item and C_Item.GetItemID) then return nil end
  local ok, id = pcall(C_Item.GetItemID, location)
  return ok and id or nil
end

local function Posted(location, quantity)
  local id = ItemIDAt(location)
  if not id then return end
  local log, me = P.Log(), Me()
  Bump(log.posts, me, id, quantity or 1)
  ns.db.lastPost = ns.db.lastPost or {}
  ns.db.lastPost[me] = ns.db.lastPost[me] or {}
  ns.db.lastPost[me][id] = time()
  P.Soon()
end

-- Crafts: counted from successful casts of a known recipe. If the client's
-- recipe IDs don't match cast spell IDs, the CraftRecipe request is used instead.
local castSeen = false
local function KnownRecipe(spellID)
  local c = ns.db.chars[ns.CharKey()]
  for _, r in pairs(c and c.recipes or {}) do
    if r.list and r.list[spellID] then return true end
  end
end

local hooked = {}
local function Hook(tbl, name, fn)
  local key = tostring(tbl) .. name
  if hooked[key] or type(tbl) ~= "table" or type(tbl[name]) ~= "function" then return end
  hooksecurefunc(tbl, name, function(...) ns.Safe("progress " .. name, fn, ...) end)
  hooked[key] = true
end

local function HookAll()
  if C_AuctionHouse then
    Hook(C_AuctionHouse, "PostCommodity", function(location, _, quantity) Posted(location, quantity) end)
    Hook(C_AuctionHouse, "PostItem", function(location, _, quantity) Posted(location, quantity) end)
  end
  if C_TradeSkillUI then
    Hook(C_TradeSkillUI, "CraftRecipe", function(recipeID, numCasts)
      if castSeen then return end
      Bump(P.Log().crafts, Me(), recipeID, numCasts or 1)
      P.Soon()
    end)
  end
end

local function Vendored()
  if MerchantFrame and MerchantFrame:IsShown() then
    P.Log().vendored[Me()] = time()
  end
end

local mailLoaded = false
local function MailChecked()
  if not (mailLoaded and GetInboxNumItems) then return end
  if (GetInboxNumItems() or 0) > 0 then return end
  local log = P.Log()
  if not log.mail[Me()] then log.mail[Me()] = time() end
  -- Sold auctions' gold has been collected: drop them from the saved listings.
  local a = ns.Char().auctions
  if a and a.list then
    local keep = {}
    for _, l in ipairs(a.list) do if l.status ~= 1 then keep[#keep + 1] = l end end
    a.list = keep
  end
  P.Soon()
end

-------------------------------------------------------------------------------
-- Rebuilding: a couple of seconds after things settle, never in combat.
-------------------------------------------------------------------------------

local pending = false
function P.Soon()
  if pending then return end
  pending = true
  C_Timer.After(2, function()
    pending = false
    if InCombatLockdown and InCombatLockdown() then P.wantAfterCombat = true return end
    if ns.PlanCheck then ns.Safe("plan check", ns.PlanCheck) end
    if ns.UI.IsShown() then ns.UI.Refresh() end
  end)
end

function M.OnLogin()
  ns.loginTime = time()
  HookAll()
  C_Timer.After(5, function() if ns.PlanCheck then ns.Safe("plan check", ns.PlanCheck) end end)
end

function M.OnEvent(event, unit, _, spellID)
  if event == "MAIL_SHOW" then
    mailLoaded = false
  elseif event == "MAIL_INBOX_UPDATE" then
    mailLoaded = true
    MailChecked()
  elseif event == "MAIL_CLOSED" then
    MailChecked()
    mailLoaded = false
  elseif event == "MERCHANT_SHOW" then
    if C_Container then Hook(C_Container, "UseContainerItem", Vendored) end
    if C_MerchantFrame then Hook(C_MerchantFrame, "SellAllJunkItems", Vendored) end
    if UseContainerItem and not hooked.global then
      hooksecurefunc("UseContainerItem", Vendored)
      hooked.global = true
    end
    HookAll()   -- the AH and profession APIs may load on demand
  elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
    if unit == "player" and spellID and KnownRecipe(spellID) then
      castSeen = true
      Bump(P.Log().crafts, Me(), spellID, 1)
      P.Soon()
    end
  elseif event == "PLAYER_REGEN_ENABLED" then
    if P.wantAfterCombat then P.wantAfterCombat = nil; P.Soon() end
  else
    if event == "OWNED_AUCTIONS_UPDATED" or event == "AUCTION_HOUSE_CLOSED" then HookAll() end
    P.Soon()
  end
end
