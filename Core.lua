-- Goblin Guide core: saved data, events, slash command.
-- Phase 1 (spike): collect the inputs the plan needs and verify which APIs the
-- Forever client has. No buying, posting or crafting, ever (plan: hard rule).
local ADDON, ns = ...

ns.modules = {}   -- modules register { OnLogin, OnEvent(event, ...), events = {...} }

function ns.Print(msg) print("|cff33ff99Goblin Guide:|r " .. msg) end

-- Money as compact colored text (UX.md): "19g 82s", "82s 94c", "94c".
-- Copper is dropped once a value is 1g or more.
local G, S, C = "|cffffd100g|r", "|cffc7c7cfs|r", "|cffeda55fc|r"
function ns.Money(c)
  c = math.floor((c or 0) + 0.5)
  local neg = c < 0
  c = math.abs(c)
  local g, s, cc = math.floor(c / 10000), math.floor(c / 100) % 100, c % 100
  local t
  if g > 0 then t = g .. G .. " " .. s .. S
  elseif s > 0 then t = s .. S .. " " .. cc .. C
  else t = cc .. C end
  return neg and ("-" .. t) or t
end

-- An item's name in its quality color. If the game hasn't loaded the item
-- yet, asks for it; the window redraws when it arrives (GET_ITEM_INFO_RECEIVED).
function ns.ItemLabel(itemID, link)
  if link and link:find("%[") then return link end
  local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local name, itemLink = getInfo(itemID)
  if itemLink then return itemLink end
  if name then return name end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
  return "|cffaaaaaaitem " .. itemID .. "|r"
end

-- Forever has no realms (GetRealmName() is empty), so characters are keyed by
-- name and faction: "Grizzle-Alliance".
function ns.CharKey()
  local realm = GetRealmName and GetRealmName() or ""
  if realm == "" then realm = (UnitFactionGroup and UnitFactionGroup("player")) or "?" end
  return (UnitName("player") or "?") .. "-" .. realm
end

-- This character's record in the account-wide saved data.
function ns.Char()
  local key = ns.CharKey()
  local c = ns.db.chars[key]
  if not c then
    c = { professions = {}, recipes = {}, cooldowns = {} }
    ns.db.chars[key] = c
  end
  return c
end

-- Run fn safely; errors go to chat (error popups may be off) and the probe log.
function ns.Safe(label, fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then
    ns.Print("|cffff5555error in " .. label .. ":|r " .. tostring(err))
    if ns.db then
      local log = ns.db.errors
      log[#log + 1] = date("%Y-%m-%d %H:%M:%S") .. " " .. label .. ": " .. tostring(err)
      while #log > 30 do table.remove(log, 1) end
    end
  end
  return ok
end

local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:RegisterEvent("PLAYER_LOGIN")

local function Dispatch(event, ...)
  for name, m in pairs(ns.modules) do
    if m.OnEvent and m.events and m.events[event] then
      ns.Safe(name .. " " .. event, m.OnEvent, event, ...)
    end
  end
end

f:SetScript("OnEvent", function(_, event, arg1, ...)
  if event == "ADDON_LOADED" and arg1 == ADDON then
    GoblinGuideDB = GoblinGuideDB or {}
    local db = GoblinGuideDB
    db.chars = db.chars or {}
    db.errors = db.errors or {}
    db.probe = db.probe or {}
    ns.db = db
    -- v0.1.0 saved characters as "Name-" (empty realm): move them to "Name-Faction".
    local old = {}
    for key, c in pairs(db.chars) do
      local name = key:match("^(.-)%-$")
      if name and c.faction then old[#old + 1] = { key, name .. "-" .. c.faction, c } end
    end
    for _, o in ipairs(old) do   -- changed after the loop: adding keys mid-pairs isn't safe
      db.chars[o[2]] = db.chars[o[2]] or o[3]
      db.chars[o[1]] = nil
    end
    -- Every module's events go through this frame. Unknown event names are
    -- skipped (pcall) instead of aborting the file.
    for _, m in pairs(ns.modules) do
      for ev in pairs(m.events or {}) do pcall(f.RegisterEvent, f, ev) end
    end
  elseif event == "PLAYER_LOGIN" then
    for name, m in pairs(ns.modules) do
      if m.OnLogin then ns.Safe(name .. " login", m.OnLogin) end
    end
    ns.Print("loaded. /gg or the minimap button opens the window.")
  else
    Dispatch(event, arg1, ...)
  end
end)

SLASH_GOBLINGUIDE1 = "/gg"
SLASH_GOBLINGUIDE2 = "/goblinguide"
ns.commands = {}
ns.chat = {}      -- the old chat printouts: /gg chat wallet|assets|auctions|probe
SlashCmdList.GOBLINGUIDE = function(msg)
  msg = msg or ""
  local cmd, rest = msg:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "" then
    ns.UI.Toggle()
  elseif cmd == "chat" then
    local name, arg = rest:match("^(%S*)%s*(.-)$")
    if ns.chat[name] then ns.Safe("/gg chat " .. name, ns.chat[name], arg)
    else ns.Print("/gg chat wallet | assets | auctions | probe") end
  elseif ns.commands[cmd] then
    ns.Safe("/gg " .. cmd, ns.commands[cmd], rest)
  elseif cmd == "help" then
    ns.Print("/gg opens the window.  /gg plan | assets | auctions | characters | status opens a tab.")
    print("  /gg setup (what's left to set up), /gg minutes 10|30|60, /gg me (only this character's steps), /gg gwsuffix (Goldwright: base item vs exact suffix), /gg icon (next minimap icon), /gg minimap (show/hide button), /gg chat <name>")
  else
    ns.UI.Open(cmd)   -- a tab name, or the last tab if unknown
  end
end
