-- The Goblin Guide window: one movable frame with tabs (see UX.md).
-- Each tab registers how to build its content:
--   ns.UI.RegisterTab{ key, title, order, columns = { {title, width, justify}, ... },
--     build = function() return head, lines end,
--     toolbar = function(frame, anchor) ... return { buttons } end,   -- optional
--     isChecked / setChecked = function(id[, value]) end }             -- optional checkboxes
--     build is called as build(filter); clicking a tile with a filter key sets it.
-- head: { tiles = { {label, value, tooltipLines, filterKey}, ... }, note = "one short line" }  (or a string)
-- lines: { header = "Section" } or { cells = {...}, itemID, why = {...}, checkId, dim,
--          detail = { title, columns, build = function() return head, lines end },   -- click: drill down
--          onClick = function() end }                                                 -- click: action
local ADDON, ns = ...

local UI = {}
ns.UI = UI

local ROWS, ROW_H, WIDTH = 15, 22, 840
local TOP = 132          -- where rows start, below tabs, tiles and column headers
local MAX_TILES, MAX_COLS = 6, 9
local tabs, tabButtons = {}, {}
local frame, note, colHeaders, rows, tiles = nil, nil, {}, {}, {}
local active, lines, offset = nil, {}, 0
local toolbars = {}
local underline, backButton
local detail          -- the drill-down view open on top of the active tab, if any

-- The view being shown: a drill-down if one is open, else the tab.
local function View() return detail or active end

function UI.RegisterTab(def)
  tabs[#tabs + 1] = def
  table.sort(tabs, function(a, b) return (a.order or 99) < (b.order or 99) end)
end

function UI.Tabs() return tabs end   -- read-only, for tests

local function Tab(key)
  for _, t in ipairs(tabs) do if t.key == key then return t end end
end

local function LayoutColumns(tab)
  local x = tab.isChecked and 26 or 4
  for i = 1, MAX_COLS do
    local c = tab.columns[i]
    local h = colHeaders[i]
    for _, row in ipairs(rows) do
      local fs = row.cells[i]
      fs:ClearAllPoints()
      if c then
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(c[2])
        fs:SetJustifyH(c[3] or "LEFT")
      end
    end
    if c then
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", 14 + x, -(TOP - 18))
      h:SetWidth(c[2])
      h:SetJustifyH(c[3] or "LEFT")
      h:SetText(c[1])
      h:Show()
      x = x + c[2] + 8
    else
      h:Hide()
    end
  end
end

function UI.Draw()
  if not (frame and active) then return end
  local view = View()
  for i, row in ipairs(rows) do
    local l = lines[offset + i]
    row.line = l
    if not l then
      row:Hide()
    else
      row:Show()
      row.more:SetShown(not l.header and (l.detail or l.onClick) and true or false)
      if l.header then
        row.bar:Show()
        row.stripe:Hide()
        row.check:Hide()
        row.title:SetText(l.header)
        row.title:Show()
        for c = 1, MAX_COLS do row.cells[c]:Hide() end
      else
        row.bar:Hide()
        row.title:Hide()
        row.stripe:SetShown((offset + i) % 2 == 0)
        local checkable = view.isChecked and l.checkId
        row.check:SetShown(checkable and true or false)
        local checked = checkable and view.isChecked(l.checkId)
        if checkable then row.check:SetChecked(checked and true or false) end
        for c = 1, MAX_COLS do
          local fs = row.cells[c]
          if view.columns[c] then
            local text = l.cells and l.cells[c]
            text = text == nil and "" or tostring(text)
            if (checked or l.dim) and text ~= "" then
              text = "|cff777777" .. text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") .. "|r"
            end
            fs:SetText(text)
            fs:Show()
          else
            fs:Hide()
          end
        end
      end
    end
  end
end

local function ShowHead(head, view)
  for _, t in ipairs(tiles) do t:Hide() end
  if type(head) ~= "table" then
    note:SetText(head or "")
    return
  end
  local n = math.min(#(head.tiles or {}), MAX_TILES)
  local w = n > 0 and math.floor((WIDTH - 28 - (n - 1) * 8) / n) or 0
  for i = 1, n do
    local t, d = tiles[i], head.tiles[i]
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", 14 + (i - 1) * (w + 8), -60)
    t:SetWidth(w)
    t.label:SetText(d[1])
    t.value:SetText(d[2])
    t.tip = d[3]
    t.filterKey = d[4]
    local on = d[4] ~= nil and view.filter == d[4]
    t:SetBackdropColor(on and 1 or 1, on and 0.82 or 1, on and 0 or 1, on and 0.22 or 0.05)
    t:Show()
  end
  note:SetText(head.note or "")
end

function UI.Refresh()
  if not (frame and active) then return end
  local view = View()
  local ok, head, built = pcall(view.build, view.filter)
  if not ok then
    ns.Safe("tab " .. (view.key or "detail"), error, head)
    head, built = "|cffff5555Couldn't build this view:|r " .. tostring(head), {}
  end
  if detail and type(head) == "table" then
    head.note = "|cffffd100" .. (detail.title or "") .. "|r" .. (head.note and ("   |cffaaaaaa" .. head.note .. "|r") or "")
  elseif detail then
    head = "|cffffd100" .. (detail.title or "") .. "|r   " .. tostring(head or "")
  end
  ShowHead(head, view)
  backButton:SetShown(detail ~= nil)
  -- The tab's own buttons (e.g. 10m/30m/60m) give way to Back in a drill-down.
  for k, bar in pairs(toolbars) do
    for _, b in ipairs(bar) do b:SetShown(k == active.key and detail == nil) end
  end
  lines = built or {}
  offset = math.max(0, math.min(offset, #lines - ROWS))
  LayoutColumns(view)
  UI.Draw()
end

-- Opens a drill-down on top of the current tab; Back returns to the tab.
function UI.ShowDetail(def)
  detail = def
  offset = 0
  UI.Refresh()
end

local function Select(key)
  local tab = Tab(key) or tabs[1]
  active = tab
  detail = nil
  offset = 0
  ns.db.ui = ns.db.ui or {}
  ns.db.ui.tab = tab.key
  for k, b in pairs(tabButtons) do
    if k == tab.key then
      underline:ClearAllPoints()
      underline:SetPoint("TOPLEFT", b, "BOTTOMLEFT", 4, 1)
      underline:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", -4, 1)
      b:GetFontString():SetTextColor(1, 1, 1)
    else
      b:GetFontString():SetTextColor(1, 0.82, 0)
    end
  end
  for k, bar in pairs(toolbars) do
    for _, b in ipairs(bar) do b:SetShown(k == tab.key) end
  end
  UI.Refresh()
end

local function Tooltip(owner, lines_, itemID)
  if not (lines_ or itemID) then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if itemID then
    GameTooltip:SetItemByID(itemID)
    if lines_ then GameTooltip:AddLine(" ") end
  end
  for i, w in ipairs(lines_ or {}) do
    if i == 1 and not itemID then GameTooltip:AddLine(w, 1, 0.82, 0, true)
    else GameTooltip:AddLine(w, 0.9, 0.9, 0.9, true) end
  end
  GameTooltip:Show()
end

local function Create()
  if frame then return end
  frame = CreateFrame("Frame", "GoblinGuideFrame", UIParent, "BackdropTemplate")
  frame:SetSize(WIDTH, TOP + ROWS * ROW_H + 14)
  frame:SetFrameStrata("HIGH")
  frame:SetClampedToScreen(true)
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    ns.db.ui = ns.db.ui or {}
    ns.db.ui.pos = { p, rp, x, y }
  end)
  local pos = ns.db.ui and ns.db.ui.pos
  if pos then frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else frame:SetPoint("CENTER") end
  -- Opaque: nothing from the game shows through (UX.md).
  frame:SetBackdrop({
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    edgeSize = 14, insets = { left = 3, right = 3, top = 3, bottom = 3 },
  })
  frame:SetBackdropColor(0.07, 0.07, 0.09, 1)
  frame:SetBackdropBorderColor(0.6, 0.5, 0.25, 1)
  tinsert(UISpecialFrames, "GoblinGuideFrame")   -- Esc closes it

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 14, -10)
  title:SetText("Goblin Guide")
  local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 0, 0)
  local refresh = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  refresh:SetSize(74, 22)
  refresh:SetPoint("TOPRIGHT", -14, -30)
  refresh:SetText("Refresh")
  refresh:SetScript("OnClick", function()
    if ns.PlanCheck then ns.Safe("plan check", ns.PlanCheck) end
    UI.Refresh()
  end)
  refresh:SetScript("OnEnter", function(self)
    Tooltip(self, { "Refresh", "The window already updates itself after mail, bag, auction and craft changes.",
      "TSM prices only change on /reload or login (the TSM app downloads new data a few times a day)." })
  end)
  refresh:SetScript("OnLeave", function() GameTooltip:Hide() end)
  backButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  backButton:SetSize(74, 22)
  backButton:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
  backButton:SetText("< Back")
  backButton:SetScript("OnClick", function() detail = nil; offset = 0; UI.Refresh() end)
  backButton:Hide()

  underline = frame:CreateTexture(nil, "OVERLAY")
  underline:SetHeight(2)
  underline:SetColorTexture(1, 0.82, 0, 1)

  local prev
  for _, t in ipairs(tabs) do
    local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    b:SetSize(74, 24)   -- 7 tabs + the Plan toolbar fit on one line
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", 12, -30) end
    b:SetText(t.title)
    b:SetScript("OnClick", function() Select(t.key) end)
    tabButtons[t.key] = b
    prev = b
    if t.toolbar then toolbars[t.key] = t.toolbar(frame, refresh) or {} end
  end

  -- Stat tiles.
  for i = 1, MAX_TILES do
    local t = CreateFrame("Frame", nil, frame, "BackdropTemplate")
    t:SetHeight(40)
    t:SetBackdrop({ bgFile = "Interface\\ChatFrame\\ChatFrameBackground" })
    t:SetBackdropColor(1, 1, 1, 0.05)
    t.hover = t:CreateTexture(nil, "ARTWORK")
    t.hover:SetAllPoints()
    t.hover:SetColorTexture(1, 1, 1, 0.07)
    t.hover:Hide()
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    t.label:SetPoint("TOPLEFT", 8, -5)
    t.value = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    t.value:SetPoint("BOTTOMLEFT", 8, 5)
    t:EnableMouse(true)
    t:SetScript("OnEnter", function(self)
      if self.filterKey then self.hover:Show() end
      local tip = self.tip and { unpack(self.tip) } or (self.filterKey and { self.label:GetText() }) or nil
      if tip and self.filterKey then
        local view = View()
        tip[#tip + 1] = view.filter == self.filterKey and "Click to show everything again." or "Click to show only these."
      end
      if tip then Tooltip(self, tip) end
    end)
    t:SetScript("OnMouseUp", function(self)
      if not self.filterKey then return end
      local view = View()
      view.filter = (view.filter ~= self.filterKey) and self.filterKey or nil
      offset = 0
      UI.Refresh()
    end)
    t:SetScript("OnLeave", function(self) self.hover:Hide(); GameTooltip:Hide() end)
    t:Hide()
    tiles[i] = t
  end

  note = frame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  note:SetPoint("TOPLEFT", 14, -(TOP - 34))
  note:SetWidth(WIDTH - 28)
  note:SetJustifyH("LEFT")
  note:SetWordWrap(false)

  for i = 1, MAX_COLS do
    colHeaders[i] = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  end

  for i = 1, ROWS do
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(WIDTH - 28, ROW_H)
    row:SetPoint("TOPLEFT", 14, -TOP - (i - 1) * ROW_H)
    row:EnableMouse(true)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.035)
    row.bar = row:CreateTexture(nil, "BACKGROUND")
    row.bar:SetAllPoints()
    row.bar:SetColorTexture(0.55, 0.42, 0.1, 0.35)
    row.more = row:CreateTexture(nil, "OVERLAY")
    row.more:SetSize(14, 14)
    row.more:SetPoint("RIGHT", -2, 0)
    row.more:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
    row.more:Hide()
    row.title = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    row.title:SetPoint("LEFT", 6, 0)
    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    local check = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    check:SetSize(22, 22)
    check:SetPoint("LEFT", 0, 0)
    check:SetScript("OnClick", function(self)
      local l = row.line
      if l and l.checkId and active.setChecked then
        active.setChecked(l.checkId, self:GetChecked() and true or false)
        UI.Draw()
      end
    end)
    row.check = check
    row.cells = {}
    for c = 1, MAX_COLS do
      local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
      fs:SetWordWrap(false)
      row.cells[c] = fs
    end
    row:SetScript("OnEnter", function(self)
      local l = self.line
      if l and not l.header then
        local why = l.why
        local searchID = not l.noSearch and (l.searchID or l.itemID)
        if l.detail or l.onClick then
          why = why and { unpack(why) } or {}
          why[#why + 1] = "|cff00ccff" .. (l.clickHint or (l.detail and "Click for details." or "Click to open.")) .. "|r"
          if searchID and l.detail then why[#why + 1] = "|cff00ccffShift-click to search it in the auction house.|r" end
        elseif searchID and ns.ShowInAH then
          why = why and { unpack(why) } or {}
          why[#why + 1] = "|cff00ccffClick to search it in the auction house.|r"
        end
        Tooltip(self, why, l.itemID)
      end
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:SetScript("OnMouseUp", function(self, button)
      local l = self.line
      if button ~= "LeftButton" or not l or l.header then return end
      local searchID = not l.noSearch and (l.searchID or l.itemID)
      if searchID and ns.ShowInAH and (IsShiftKeyDown() or not (l.detail or l.onClick)) then
        ns.ShowInAH(searchID)   -- shift-click, or a plain item row: search it at the AH
      elseif l.detail then
        GameTooltip:Hide()
        UI.ShowDetail(l.detail)
      elseif l.onClick then
        l.onClick()
      end
    end)
    rows[i] = row
  end

  frame:EnableMouseWheel(true)
  frame:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(0, math.min(offset - delta * 3, #lines - ROWS))
    UI.Draw()
  end)

  -- Item names that weren't loaded yet arrive later: redraw once they settle.
  local pending = false
  frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")
  frame:SetScript("OnEvent", function()
    if pending or not frame:IsShown() then return end
    pending = true
    C_Timer.After(0.5, function() pending = false; UI.Refresh() end)
  end)
  frame:Hide()
end

-- Opens the window on a tab (or the last one used), optionally with a filter.
function UI.Open(key, filter)
  Create()
  frame:Show()
  local tab = Tab(key or (ns.db.ui and ns.db.ui.tab) or "plan")
  if tab and filter ~= nil then tab.filter = filter end
  Select(tab and tab.key or "plan")
end

function UI.Toggle()
  Create()
  if frame:IsShown() then frame:Hide() else UI.Open() end
end

function UI.IsShown(key)
  return frame and frame:IsShown() and active and (not key or active.key == key)
end
