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
- **Payouts**: sold auctions pay out an hour later. Goblin Guide notes each
  sale from the chat message (no need to be at the AH), counts down to the
  mail, and tells you in chat when the gold reaches a character's mailbox,
  including sales that paid out while you were logged out.
- **Expiring listings**: listings count down to when they end (from your last
  AH visit), the plan shows what ends soon, and chat tells you when one
  expires back to a mailbox.
- **Path**: progress to the next wallet tier, plus a list of long-term
  milestones (professions, levels, cooldown recipes).
- **Assets, Auctions, Ledger, Market and Characters tabs**: net worth by
  character, undercut listings, sales history read from AH mail, price
  ranges, and professions per character.

## Requirements

Only the WoW Forever client (interface 16001). Goblin Guide works on its own:
it records each character's bags, bank and mail itself, remembers every price
you see at the auction house for a week (browse or search for what you hold),
and posts one stack per item as a test when it has no sales data.

### Addons that make it better

| Addon | Adds |
| --- | --- |
| [TradeSkillMaster](https://tradeskillmaster.com) + its desktop app | Prices for every item without scanning, region sales rates, vendor prices. The biggest upgrade. |
| Goldwright + its data pack | Proven sales per day on your own house (better sell amounts), 30 days of price history (buy and sell zones from day one), the best hours to post. |
| [Syndicator](https://www.curseforge.com/wow/addons/syndicator) | Your other characters' items without logging in to them, including anything from before Goblin Guide was installed. |
| Auctionator | Lasting scan prices without TSM, `/gg shop` shopping lists, and its Cancelling tab for undercut listings. |

## Install

Copy or clone this folder to
`World of Warcraft/_forever_/Interface/AddOns/GoblinGuide` and restart the
game. The plan's first row is a **setup checklist** (`/gg setup` opens it):
log in on each character, visit the bank and mailbox once, and open each
crafting profession window once. It disappears when everything is seen.

## Commands

| Command | Does |
| --- | --- |
| `/gg` | Open or close the window (the minimap button does the same) |
| `/gg plan`, `assets`, `auctions`, `characters`, `status` | Open a tab |
| `/gg setup` | What's left to set up, and which addons feed prices |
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
lua tests/test_standalone.lua   # no other addons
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
