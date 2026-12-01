# Goblin Guide

A World of Warcraft: **Forever** addon that tells you what to do with the
auction house today. It reads your characters' professions, recipes,
cooldowns, bags, bank, mail and gold, then gives you a short, ranked plan:
what to collect, craft, buy, post and hold, ranked by **gold per minute of
your attention**.

It never acts for you. Every step is something you click yourself; the addon
only reads and suggests.

## What it does

- **Today's Plan**: a time-boxed list (`/gg minutes 10|30|60`) of steps like
  "post 40 Rugged Leather from Grizzle", "craft 3 Armor Kits", "collect mail".
  Each character posts its own share, so you don't spend time mailing items
  around. Steps tick themselves off as you do them.
- **Wallet tiers**: Scrapper, Peddler, Merchant and Tycoon decide how much
  risk the plan may take. It doesn't speculate until you can afford to lose
  the bet.
- **Market timing**: each item's price is compared with its normal range
  (buy zone, sell zone, spike), with a calendar for raid unlocks and the weekly
  cycle. Raid mats are held into the run-up and bought in the post-raid flood.
- **Path**: progress to the next wallet tier, plus a list of long-term
  milestones (professions, levels, cooldown recipes).
- **Assets, Auctions, Ledger, Market and Characters tabs**: net worth by
  character, undercut listings, sales history read from AH mail, price
  ranges, and professions per character.

## Requirements

- The WoW Forever client (interface 16001).
- Optional, but the plan is much better with them:
  - [TradeSkillMaster](https://tradeskillmaster.com) and its desktop app,
    for prices and sales rates.
  - [Syndicator](https://www.curseforge.com/wow/addons/syndicator), for
    inventory across characters.
  - Auctionator, for live scan prices.
  - Goldwright, for house sales history.

## Install

Copy or clone this folder to
`World of Warcraft/_forever_/Interface/AddOns/GoblinGuide` and restart the
game. Log in once on each character, and open each profession window once, so
the addon can learn your recipes.

## Commands

| Command | Does |
| --- | --- |
| `/gg` | Open or close the window (the minimap button does the same) |
| `/gg plan`, `assets`, `auctions`, `characters`, `status` | Open a tab |
| `/gg minutes 10\|30\|60` | How long today's plan should be |
| `/gg me` | Show only the current character's steps |
| `/gg shop` | Export the buy steps as an Auctionator shopping list |
| `/gg icon`, `/gg minimap` | Change or hide the minimap button |
| `/gg help` | List everything |

## Your own milestones

The Path view ships with a generic route to cooldown crafting. To plan around
your own characters, copy `Local.example.lua` to `Local.lua` and edit it.
`Local.lua` is git-ignored and loaded last. New files need a full game
restart, not just `/reload`.

## Status

This is early. Most of it is tested offline against real saved data, but
several in-game hooks are still unverified. Expect rough edges, and please
open an issue if something looks wrong. Design notes are in `PLAN.md` and
`UX.md`.

## Tests

The tests run outside the game with Lua 5.4+ and stub the WoW API. Run them
from the addon folder:

```sh
lua tests/test_spike.lua
lua tests/test_auctions.lua
# These read your own saved data:
SV=../../../WTF/Account/<ACCOUNT>/SavedVariables
GG_CHAR=<one of your characters> GW_PACK=../GoldwrightData_US_PvP \
  lua tests/test_methods.lua "$SV/Syndicator.lua" \
  ../TradeSkillMaster_AppHelper/AppData.lua "$SV/GoblinGuide.lua"
```

## License

MIT
