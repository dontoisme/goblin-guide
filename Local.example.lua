-- Copy this file to Local.lua (git-ignored; loaded last by the .toc) to
-- replace the default milestones with your own account's path.
-- char = "Name" pins a step to one character; leave it out for "any character".
-- Checks are documented above ns.Data.milestones in Data/Plan.lua.
local _, ns = ...

ns.Data.milestones = {
  { id = "stock", text = "Sell your stock; reach Peddler", liquid = 50 * 10000,
    unlocks = "Pattern flips" },
  { id = "alt-alch", char = "MyAlt", text = "Learn Alchemy", has = { 171 },
    unlocks = "Transmutes later" },
  { id = "main-lw", char = "MyMain", text = "Leatherworking 250", skill = 165, min = 250,
    unlocks = "Salt Shaker cooldown" },
  { id = "mount", text = "Buy a mount", manual = true, unlocks = "Faster gathering" },
}
