-- Learning items vendors refuse: right-click at a merchant, the game says no.
local handlers, hooks = {}, {}
CreateFrame = function() return { RegisterEvent = function() end, SetScript = function(_, n, fn) if n == "OnEvent" then handlers[#handlers + 1] = fn end end } end
SlashCmdList = {}; wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
date = os.date; time = os.time; local now = 100; GetTime = function() return now end
hooksecurefunc = function(a, b, c)
  local t, name, fn = a, b, c
  if type(a) == "string" then t, name, fn = _G, a, b end
  local orig = t[name]
  t[name] = function(...) local r = orig(...) fn(...) return r end
end
MerchantFrame = { IsShown = function() return true end }
C_Container = { UseContainerItem = function() end, GetContainerItemID = function(bag, slot) return bag == 0 and slot == 3 and 4242 or nil end }
C_Item = { GetItemInfo = function(id) return "Odd Trinket", "[Odd Trinket]", 1, nil, nil, nil, nil, nil, nil, nil, 77 end }
ERR_VENDOR_DOESNT_BUY = "The merchant doesn't want that item."
local ns = {}
for _, f in ipairs({ "Data/Cooldowns.lua", "Data/Liquidity.lua", "Data/Plan.lua", "Core.lua", "Prices.lua" }) do assert(loadfile(f))("GoblinGuide", ns) end
local function fire(...) for _, h in ipairs(handlers) do h(nil, ...) end end
fire("ADDON_LOADED", "GoblinGuide")
print("before: vendor value", ns.ItemPrice(4242).vendor, "| Blinding Powder vendor", ns.ItemPrice(5530).vendor)
fire("MERCHANT_SHOW")
C_Container.UseContainerItem(0, 3)        -- right-click the item at the vendor
now = now + 0.2
fire("UI_ERROR_MESSAGE", 1, ERR_VENDOR_DOESNT_BUY)
print("after:  vendor value", ns.ItemPrice(4242).vendor, "| learned:", GoblinGuideDB.noVendor[4242])
C_Container.UseContainerItem(0, 1); now = now + 5
fire("UI_ERROR_MESSAGE", 1, ERR_VENDOR_DOESNT_BUY)   -- too late / other item: nothing new
local n = 0 for _ in pairs(GoblinGuideDB.noVendor) do n = n + 1 end
print("learned entries:", n)
