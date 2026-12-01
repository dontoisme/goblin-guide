-- Small runtime fixes to other addons, applied from here so their own files
-- stay untouched (their updates don't undo the fix, and switching it off is
-- one command).
--
-- Goldwright: price random-suffix gear by the base item.
--   Goldwright looks up "id:bonus" keys first, so "Soldier's Girdle of Magic"
--   is priced from that one suffix: often 1-6 listings, where one overpriced
--   listing becomes the "min price" and a swingy listing average the "avg".
--   With this on, suffix keys return nothing whenever the base item has data,
--   so Goldwright falls back to the base item (all suffixes together) and labels
--   it "(any suffix)" itself. Every Goldwright view goes through GW.ItemData
--   (tooltip, sell panel, charts, shopping), so they all follow.
--   /gg gwsuffix switches it (takes effect after /reload).
local ADDON, ns = ...

local M = {}
ns.modules.Patches = M

local function GoldwrightBaseItem()
  local GW = _G.Goldwright
  if type(GW) ~= "table" or type(GW.ItemData) ~= "function" or GW.goblinGuideBaseItem then return false end
  local original = GW.ItemData
  GW.ItemData = function(key, ...)
    if type(key) == "string" then
      local base = tonumber(key:match("^(%d+):"))
      if base and original(base) then return nil end   -- base item known: use it instead
    end
    return original(key, ...)
  end
  GW.goblinGuideBaseItem = true
  if GW.ResetCache then pcall(GW.ResetCache) end
  return true
end

function M.OnLogin()
  if type(_G.Goldwright) ~= "table" or ns.db.goldwrightBaseItem == false then return end
  ns.Safe("Goldwright base-item patch", GoldwrightBaseItem)
  if _G.Goldwright.goblinGuideBaseItem then
    ns.Print("Goldwright now prices random-suffix gear by the base item. /gg gwsuffix switches back.")
  else
    ns.Print("|cffff5555couldn't patch Goldwright|r (it may have changed): its suffix prices are unchanged.")
  end
end

ns.commands.gwsuffix = function()
  if ns.db.goldwrightBaseItem == false then ns.db.goldwrightBaseItem = nil else ns.db.goldwrightBaseItem = false end
  local on = ns.db.goldwrightBaseItem ~= false
  ns.Print("Goldwright prices random-suffix gear by " .. (on and "the base item (all suffixes together)" or "each exact suffix (Goldwright's default)")
    .. ". /reload to apply.")
end

-- For the Status tab.
function ns.PatchStatus()
  local GW = _G.Goldwright
  if type(GW) ~= "table" then return nil end
  return { goldwrightBaseItem = GW.goblinGuideBaseItem and true or false, wanted = ns.db.goldwrightBaseItem ~= false }
end
