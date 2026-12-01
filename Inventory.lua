-- Inventory: Goblin Guide's own record of what each character holds, so the
-- plan works without Syndicator. Saved per character under chars[key].inv in
-- the same shape Syndicator uses (sections > containers > item records), so
-- Assets reads either one the same way.
--
--   bags      read on login and whenever they change
--   bank      only readable while the bank is open: visit it once per character
--   mail      read when the mailbox opens; mail you send to your own
--             characters is added to theirs right away
--   equipped  shown, never counted
--
-- Item record: { itemID, itemCount, itemLink, quality, isBound }
local ADDON, ns = ...

local M = { events = {
  PLAYER_ENTERING_WORLD = true, BAG_UPDATE_DELAYED = true, BAG_UPDATE = true,
  BANKFRAME_OPENED = true, BANKFRAME_CLOSED = true, PLAYERBANKSLOTS_CHANGED = true,
  MAIL_SHOW = true, MAIL_CLOSED = true, MAIL_INBOX_UPDATE = true, PLAYER_EQUIPMENT_CHANGED = true,
} }
ns.modules.Inventory = M

local E = Enum and Enum.BagIndex

-- Container IDs. Forever runs the modern client: character bank tabs, a
-- reagent bag and a keyring. The numbers are the classic fallback.
local function BagIDs()
  if E and E.Backpack then
    local ids = {}
    for _, k in ipairs({ "Backpack", "Bag_1", "Bag_2", "Bag_3", "Bag_4", "ReagentBag", "Keyring" }) do
      if E[k] then ids[#ids + 1] = E[k] end
    end
    return ids
  end
  return { 0, 1, 2, 3, 4 }
end

local function BankIDs()
  local ids = {}
  if E and E.CharacterBankTab_1 then
    for i = 1, 9 do
      if E["CharacterBankTab_" .. i] then ids[#ids + 1] = E["CharacterBankTab_" .. i] end
    end
    return ids
  end
  ids[1] = (E and E.Bank) or -1
  local base = NUM_BAG_SLOTS or 4
  for i = 1, NUM_BANKBAGSLOTS or 7 do ids[#ids + 1] = base + i end
  return ids
end

local function Inv()
  local c = ns.Char()
  c.inv = c.inv or { bags = {}, bank = {}, mail = {}, equipped = {}, at = {} }
  c.inv.at = c.inv.at or {}
  return c.inv
end

local function ReadContainer(bagID)
  local C = C_Container
  if not (C and C.GetContainerNumSlots and C.GetContainerItemInfo) then return nil end
  local ok, n = pcall(C.GetContainerNumSlots, bagID)
  if not ok or not n or n == 0 then return nil end
  local list = {}
  for slot = 1, n do
    local info = C.GetContainerItemInfo(bagID, slot)
    if info and info.itemID then
      list[#list + 1] = { itemID = info.itemID, itemCount = info.stackCount or 1, itemLink = info.hyperlink,
                          quality = info.quality, isBound = info.isBound or nil }
    end
  end
  return list
end

local function ScanBags()
  local inv = Inv()
  inv.bags = {}
  for i, id in ipairs(BagIDs()) do inv.bags[i] = ReadContainer(id) or {} end
  inv.at.bags = time()
end

local bankOpen = false
local function ScanBank()
  if not bankOpen then return end
  local inv = Inv()
  inv.bank = {}
  for i, id in ipairs(BankIDs()) do inv.bank[i] = ReadContainer(id) or {} end
  inv.at.bank = time()
end

local mailOpen = false
local function ScanMail()
  if not (mailOpen and GetInboxNumItems and GetInboxItem) then return end
  local inv = Inv()
  local list = {}
  local per = ATTACHMENTS_MAX_RECEIVE or 16
  for m = 1, GetInboxNumItems() or 0 do
    for a = 1, per do
      local _, itemID, _, count, quality = GetInboxItem(m, a)
      if itemID then
        list[#list + 1] = { itemID = itemID, itemCount = count or 1, quality = quality,
                            itemLink = GetInboxItemLink and GetInboxItemLink(m, a) or nil }
      end
    end
  end
  inv.mail = { list }
  inv.at.mail = time()
end

local function ScanEquipped()
  if not GetInventoryItemID then return end
  local inv = Inv()
  local list = {}
  for slot = 1, 19 do
    local id = GetInventoryItemID("player", slot)
    if id then list[#list + 1] = { itemID = id, itemCount = 1, itemLink = GetInventoryItemLink("player", slot), isBound = true } end
  end
  inv.equipped = { list }
end

-- Mail sent to one of your own characters shows up in their mailbox at once
-- (and leaves your bags, which the bag scan sees).
local function OwnKey(recipient)
  local short = recipient and recipient:match("^[^%-]+")
  if not short then return nil end
  short = short:lower()
  for key, c in pairs(ns.db.chars) do
    if (c.name or key:match("^[^%-]+")):lower() == short then return key end
  end
end

local function HookSendMail()
  if not (hooksecurefunc and SendMail and GetSendMailItem) then return end
  hooksecurefunc("SendMail", function(recipient)
    local key = OwnKey(recipient)
    if not key or key == ns.CharKey() then return end
    local items = {}
    for i = 1, ATTACHMENTS_MAX_SEND or 12 do
      local _, itemID, _, count, quality = GetSendMailItem(i)
      if itemID then
        items[#items + 1] = { itemID = itemID, itemCount = count or 1, quality = quality,
                              itemLink = GetSendMailItemLink and GetSendMailItemLink(i) or nil }
      end
    end
    if #items == 0 then return end
    local c = ns.db.chars[key]
    c.inv = c.inv or { bags = {}, bank = {}, mail = {}, equipped = {}, at = {} }
    c.inv.mail = c.inv.mail or {}
    c.inv.mail[#c.inv.mail + 1] = items
  end)
end

local pending = false
local function Later(fn)
  if pending then return end
  pending = true
  C_Timer.After(0.5, function() pending = false; ns.Safe("inventory", fn) end)
end

function M.OnLogin()
  HookSendMail()
end

function M.OnEvent(event, arg1)
  if event == "PLAYER_ENTERING_WORLD" then
    ScanBags(); ScanEquipped()
  elseif event == "BAG_UPDATE_DELAYED" then
    Later(function() ScanBags(); ScanBank() end)
  elseif event == "BAG_UPDATE" or event == "PLAYERBANKSLOTS_CHANGED" then
    if bankOpen then Later(function() ScanBags(); ScanBank() end) end
  elseif event == "BANKFRAME_OPENED" then
    bankOpen = true
    ScanBank()
  elseif event == "BANKFRAME_CLOSED" then
    bankOpen = false
  elseif event == "MAIL_SHOW" then
    mailOpen = true
  elseif event == "MAIL_CLOSED" then
    mailOpen = false
  elseif event == "MAIL_INBOX_UPDATE" then
    ScanMail()
  elseif event == "PLAYER_EQUIPMENT_CHANGED" then
    ScanEquipped()
  end
end

-- Characters in Syndicator's shape: { { fullName, data }, ... }. Syndicator
-- when it's loaded (it also knows items from before Goblin Guide was installed),
-- else Goblin Guide's own record.
function ns.InventorySource()
  local api = Syndicator and Syndicator.API
  if api and api.GetAllCharacters and api.GetByCharacterFullName then return "Syndicator" end
  return "Goblin Guide"
end

function ns.InventoryChars()
  local out = {}
  local api = Syndicator and Syndicator.API
  if api and api.GetAllCharacters and api.GetByCharacterFullName then
    for _, fullName in ipairs(api.GetAllCharacters()) do
      local data = api.GetByCharacterFullName(fullName)
      if data then out[#out + 1] = { fullName, data } end
    end
    return out
  end
  for key, c in pairs(ns.db.chars) do
    local inv = c.inv
    if inv then
      local auctions = {}
      for _, a in ipairs(c.auctions and c.auctions.list or {}) do
        if a.status ~= 1 then
          auctions[#auctions + 1] = { itemID = a.itemID, itemCount = a.qty or 1, itemLink = a.link }
        end
      end
      out[#out + 1] = { key, {
        money = c.money, details = { character = c.name or key:match("^[^%-]+") },
        bags = inv.bags, bank = inv.bank, mail = inv.mail, equipped = inv.equipped,
        auctions = { auctions },
      } }
    end
  end
  return out
end
