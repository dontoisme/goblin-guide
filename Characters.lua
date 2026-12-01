-- Per-character inputs: gold, professions and skill, known recipes, cooldowns.
-- Recipes and recipe cooldowns can only be read with the profession window
-- open (plan), so they're cached whenever it opens, with a "synced" time.
local ADDON, ns = ...

local M = { events = {
  PLAYER_MONEY = true, SKILL_LINES_CHANGED = true, TRADE_SKILL_SHOW = true,
  TRADE_SKILL_LIST_UPDATE = true, BAG_UPDATE_COOLDOWN = true, NEW_RECIPE_LEARNED = true,
} }
ns.modules.Characters = M

local function SaveBasics()
  local c = ns.Char()
  c.name = UnitName("player")
  c.realm = GetRealmName and GetRealmName()
  c.class = select(2, UnitClass("player"))
  c.level = UnitLevel("player")
  c.faction = UnitFactionGroup and UnitFactionGroup("player")
  c.money = GetMoney()
  c.seen = time()
end

-- Professions and skill: the spellbook list first, the skill pane as fallback.
local function SaveProfessions()
  local c = ns.Char()
  local profs, source = {}, nil
  if GetProfessions and GetProfessionInfo then
    local ok, p1, p2, p3, p4, p5, p6 = pcall(GetProfessions)
    if ok then
      for _, index in ipairs({ p1, p2, p3, p4, p5, p6 }) do
        if index then
          local name, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(index)
          if name then
            profs[name] = { skill = rank, max = maxRank, skillLine = skillLine }
            source = "GetProfessions"
          end
        end
      end
    end
  end
  if not source and GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader, _, rank, _, _, maxRank = GetSkillLineInfo(i)
      if name and not isHeader and maxRank and maxRank > 1 then
        profs[name] = { skill = rank, max = maxRank }
        source = "GetSkillLineInfo"
      end
    end
  end
  -- An empty read (API not ready at login) keeps the last known list.
  if not source and c.professions and next(c.professions) then return end
  c.professions = profs
  c.professionSource = source
end

-- Item cooldowns from the data table (e.g. Salt Shaker), if the item is owned.
local function SaveItemCooldowns()
  local c = ns.Char()
  local getCD = (C_Container and C_Container.GetItemCooldown) or GetItemCooldown
  local count = (C_Item and C_Item.GetItemCount) or GetItemCount
  if not getCD then return end
  for itemID, info in pairs(ns.Data.itemCooldowns) do
    if count and (count(itemID, true) or 0) > 0 then
      local start, duration = getCD(itemID)
      local key = "item:" .. itemID
      local entry = { kind = "item", name = info.name, raw = { start = start, duration = duration } }
      if start and duration and start > 0 and duration > 0 then
        entry.readyAt = time() + (start + duration - GetTime())
      else
        entry.readyAt = 0   -- ready now
      end
      c.cooldowns[key] = entry
    end
  end
end

-- Recipes of the open profession window, with outputs, reagents and cooldowns.
local function SaveRecipes()
  local api = C_TradeSkillUI
  if not (api and api.GetAllRecipeIDs and api.GetRecipeInfo) then return end
  if api.IsTradeSkillReady and not api.IsTradeSkillReady() then return end
  for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
    if api[name] and api[name]() then return end   -- someone else's window
  end
  local prof = "?"
  if api.GetBaseProfessionInfo then
    local ok, info = pcall(api.GetBaseProfessionInfo)
    if ok and type(info) == "table" and info.professionName then prof = info.professionName end
  end
  local ok, ids = pcall(api.GetAllRecipeIDs)
  if not ok or type(ids) ~= "table" then return end

  local c = ns.Char()
  local list = {}
  local learned = 0
  for _, recipeID in ipairs(ids) do
    local okInfo, info = pcall(api.GetRecipeInfo, recipeID)
    if okInfo and type(info) == "table" and info.learned then
      learned = learned + 1
      local r = { name = info.name }
      if api.GetRecipeSchematic then
        local okS, s = pcall(api.GetRecipeSchematic, recipeID, false)
        if okS and type(s) == "table" then
          r.out = s.outputItemID
          r.qMin, r.qMax = s.quantityMin, s.quantityMax
          r.reagents = {}
          for _, slot in ipairs(s.reagentSlotSchematics or {}) do
            local first = slot.reagents and slot.reagents[1]
            if first and first.itemID then
              r.reagents[#r.reagents + 1] = { first.itemID, slot.quantityRequired }
            end
          end
        end
      end
      if api.GetRecipeCooldown then
        local okC, cd, isDay, charges, maxCharges = pcall(api.GetRecipeCooldown, recipeID)
        if okC and cd and cd > 0 then
          r.cd = { cd, isDay, charges, maxCharges }
          c.cooldowns["recipe:" .. recipeID] = {
            kind = "recipe", name = info.name, profession = prof, readyAt = time() + cd,
            raw = { cd = cd, isDay = isDay, charges = charges, maxCharges = maxCharges },
          }
        elseif okC then
          -- No cooldown running: if the data table says this recipe has one, it's ready.
          for _, rule in ipairs(ns.Data.recipeCooldowns) do
            if info.name and info.name:match(rule.match) then
              c.cooldowns["recipe:" .. recipeID] = { kind = "recipe", name = info.name, profession = prof, readyAt = 0 }
            end
          end
        end
      end
      list[recipeID] = r
    end
  end
  c.recipes[prof] = { synced = time(), count = learned, list = list }
end

function M.OnLogin()
  SaveBasics()
  SaveProfessions()
  SaveItemCooldowns()
end

local pending = false
function M.OnEvent(event)
  if event == "PLAYER_MONEY" then
    SaveBasics()
  elseif event == "SKILL_LINES_CHANGED" then
    SaveProfessions()
  elseif event == "BAG_UPDATE_COOLDOWN" then
    SaveItemCooldowns()
  elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_LIST_UPDATE" or event == "NEW_RECIPE_LEARNED" then
    -- The list event fires in bursts; read once after it settles.
    if pending then return end
    pending = true
    C_Timer.After(0.5, function()
      pending = false
      ns.Safe("recipes", SaveRecipes)
      ns.Safe("professions", SaveProfessions)
    end)
  end
end

-------------------------------------------------------------------------------
-- /gg: wallet across characters and cooldowns
-------------------------------------------------------------------------------

local function Ready(readyAt)
  local left = (readyAt or 0) - time()
  if left <= 0 then return "|cff00ff00ready|r" end
  if left < 3600 then return string.format("in %d min", math.ceil(left / 60)) end
  return string.format("in %.1f h", left / 3600)
end

ns.chat.wallet = function()
  SaveBasics()
  local total, lines = 0, {}
  for key, c in pairs(ns.db.chars) do
    total = total + (c.money or 0)
    local profs = {}
    for name, p in pairs(c.professions or {}) do
      profs[#profs + 1] = string.format("%s %s/%s", name, tostring(p.skill), tostring(p.max))
    end
    table.sort(profs)
    lines[#lines + 1] = string.format("  %s (%s %s): %s  |cffaaaaaa%s|r", key, tostring(c.level or "?"),
      tostring(c.class or "?"), ns.Money(c.money), table.concat(profs, ", "))
  end
  table.sort(lines)
  ns.Print("gold across " .. #lines .. " character(s): " .. ns.Money(total))
  for _, l in ipairs(lines) do print(l) end
  local cds = {}
  for key, c in pairs(ns.db.chars) do
    for _, cd in pairs(c.cooldowns or {}) do
      cds[#cds + 1] = { key = key, cd = cd }
    end
  end
  table.sort(cds, function(a, b) return (a.cd.readyAt or 0) < (b.cd.readyAt or 0) end)
  if #cds == 0 then
    print("  No cooldowns seen yet. Open each profession window once on each character.")
  else
    print("  Cooldowns:")
    for _, e in ipairs(cds) do
      print(string.format("    %s: %s %s", e.key, e.cd.name or "?", Ready(e.cd.readyAt)))
    end
  end
  for key, c in pairs(ns.db.chars) do
    for prof, r in pairs(c.recipes or {}) do
      print(string.format("  %s %s: %d recipes, synced %s", key, prof, r.count or 0, date("%m-%d %H:%M", r.synced)))
    end
  end
end

-------------------------------------------------------------------------------
-- Characters tab
-------------------------------------------------------------------------------

ns.UI.RegisterTab({
  key = "characters", title = "Characters", order = 4,
  columns = { { "Character", 120 }, { "Level", 100 }, { "Gold", 90, "RIGHT" }, { "Professions", 470 } },
  build = function()
    SaveBasics()
    local out, total, keys = { { header = "Characters" } }, 0, {}
    for key in pairs(ns.db.chars) do keys[#keys + 1] = key end
    table.sort(keys)
    for _, key in ipairs(keys) do
      local c = ns.db.chars[key]
      total = total + (c.money or 0)
      local profs, full = {}, {}
      for name, p in pairs(c.professions or {}) do
        profs[#profs + 1] = string.format("%s %s", name, tostring(p.skill))
        full[#full + 1] = string.format("%s %s / %s", name, tostring(p.skill), tostring(p.max))
      end
      table.sort(profs)
      table.sort(full)
      local class = c.class or "?"
      local why = { key:match("^[^%-]+"), "Last seen " .. date("%m-%d %H:%M", c.seen or 0) }
      for _, f in ipairs(full) do why[#why + 1] = f end
      out[#out + 1] = { cells = { key:match("^[^%-]+"), string.format("%s %s", tostring(c.level or "?"),
        class:sub(1, 1) .. class:sub(2):lower()), ns.Money(c.money), table.concat(profs, ", ") }, why = why }
    end
    out[#out + 1] = { header = "Cooldowns" }
    local cds = {}
    for key, c in pairs(ns.db.chars) do
      for _, cd in pairs(c.cooldowns or {}) do cds[#cds + 1] = { key = key, cd = cd } end
    end
    table.sort(cds, function(a, b) return (a.cd.readyAt or 0) < (b.cd.readyAt or 0) end)
    if #cds == 0 then
      out[#out + 1] = { cells = { "|cffaaaaaanone yet|r", "", "", "|cffaaaaaaThey appear once a character has a cooldown recipe or item.|r" } }
    end
    for _, e in ipairs(cds) do
      out[#out + 1] = { cells = { e.key:match("^[^%-]+"), "", "", (e.cd.name or "?") .. "  " .. Ready(e.cd.readyAt) } }
    end
    out[#out + 1] = { header = "Recipes   |cffaaaaaarecorded when a profession window opens|r" }
    for _, key in ipairs(keys) do
      local c = ns.db.chars[key]
      local parts, why, newest = {}, { key:match("^[^%-]+") .. " recipes" }, 0
      local profNames = {}
      for prof in pairs(c.recipes or {}) do profNames[#profNames + 1] = prof end
      table.sort(profNames)
      for _, prof in ipairs(profNames) do
        local r = c.recipes[prof]
        if (r.count or 0) > 0 then parts[#parts + 1] = string.format("%s %d", prof, r.count) end
        why[#why + 1] = string.format("%s: %d, synced %s", prof, r.count or 0, date("%m-%d %H:%M", r.synced or 0))
        newest = math.max(newest, r.synced or 0)
      end
      out[#out + 1] = { cells = { key:match("^[^%-]+"),
        newest > 0 and ("|cffaaaaaa" .. date("%m-%d %H:%M", newest) .. "|r") or "|cffff5555never|r", "",
        #parts > 0 and table.concat(parts, ", ") or "|cffaaaaaaOpen each profession window once on this character.|r" },
        why = why }
    end
    return { tiles = { { "Characters", tostring(#keys) }, { "Gold on hand", ns.Money(total) } } }, out
  end,
})
