-- Minimap button: left-click toggles the window, right-click opens Today's
-- Plan, drag to move it around the minimap's edge. /gg icon cycles the icon.
-- Forever's game files don't have the retail goblin icons (tested 2026-11-30:
-- blank), so these are classic-era icons other Forever addons already show.
local ADDON, ns = ...

ns.ICONS = {
  "Interface\\Icons\\Trade_Engineering",
  "Interface\\Icons\\INV_Misc_Wrench_01",
  "Interface\\Icons\\INV_Misc_Gear_01",
  "Interface\\Icons\\INV_Gizmo_02",
  "Interface\\Icons\\INV_Misc_Spyglass_03",
  "Interface\\Icons\\INV_Misc_Book_11",
  "Interface\\Icons\\INV_Misc_Note_02",
  "Interface\\Icons\\INV_Misc_Map02",
}

local M = {}
ns.modules.Minimap = M

local button

local function Settings()
  ns.db.minimap = ns.db.minimap or { angle = 200, hide = false }
  local s = ns.db.minimap
  s.icon = nil   -- v0.4.0 stored an index into the old list
  local found
  for i, path in ipairs(ns.ICONS) do if path == s.iconPath then found = i end end
  s.iconIndex = found or 1
  return s
end

local function Place()
  local a = math.rad(Settings().angle)
  local r = (Minimap:GetWidth() / 2) + 6
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end

function ns.SetIcon(index)
  local s = Settings()
  local i = ((index - 1) % #ns.ICONS) + 1
  s.iconPath = ns.ICONS[i]
  s.iconIndex = i
  if button then button.icon:SetTexture(s.iconPath) end
  return s.iconPath
end

local function Create()
  if button or not Minimap then return end
  button = CreateFrame("Button", "GoblinGuideMinimapButton", Minimap)
  button:SetSize(31, 31)
  button:SetFrameStrata("MEDIUM")
  button:SetFrameLevel(8)
  button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  button:RegisterForDrag("LeftButton")
  button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

  local icon = button:CreateTexture(nil, "BACKGROUND")
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 7, -6)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  button.icon = icon
  local border = button:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  ns.SetIcon(Settings().iconIndex)

  button:SetScript("OnClick", function(_, mouse)
    if mouse == "RightButton" then ns.UI.Open("plan") else ns.UI.Toggle() end
  end)
  button:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local px, py = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      Settings().angle = math.deg(math.atan2(py / scale - my, px / scale - mx))
      Place()
    end)
  end)
  button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  button:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("Goblin Guide")
    GameTooltip:AddLine("Left-click: open or close", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Right-click: Today's Plan", 0.8, 0.8, 0.8)
    GameTooltip:AddLine("Drag: move around the minimap", 0.8, 0.8, 0.8)
    GameTooltip:Show()
  end)
  button:SetScript("OnLeave", function() GameTooltip:Hide() end)
  Place()
  button:SetShown(not Settings().hide)
end

function M.OnLogin() Create() end

ns.commands.icon = function()
  local path = ns.SetIcon(Settings().iconIndex + 1)
  ns.Print("minimap icon: " .. path:match("[^\\\\]+$") .. "  (/gg icon again for the next one)")
end

ns.commands.minimap = function()
  local s = Settings()
  s.hide = not s.hide
  Create()
  if button then button:SetShown(not s.hide) end
  ns.Print("minimap button " .. (s.hide and "hidden" or "shown") .. ".")
end
