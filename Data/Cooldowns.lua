-- Economy constants live in data tables, not code (plan: "Data, not code").
-- Every entry is UNVERIFIED on Forever until the spike confirms it; the probe
-- records what the client actually reports so these can be corrected.
local ADDON, ns = ...

ns.Data = ns.Data or {}

ns.Data.version = "2026-11-30 (unverified)"

-- Item-based cooldowns (the item itself has the cooldown).
ns.Data.itemCooldowns = {
  [15846] = { name = "Salt Shaker", hours = 71, profession = "Leatherworking",
              note = "Plan says 71h; per item or per character is unverified" },
}

-- Recipe cooldowns, matched by recipe NAME because Forever uses its own
-- recipe IDs (PRR's saved data shows IDs like 1255143). Patterns are Lua
-- patterns matched against the recipe name.
ns.Data.recipeCooldowns = {
  { match = "^Transmute",  hours = 47, profession = "Alchemy",   group = "transmute",
    note = "Plan: all transmutes share one 47h timer (unverified)" },
  { match = "^Mooncloth$", hours = 95, profession = "Tailoring", note = "Plan: 95h (unverified)" },
}
