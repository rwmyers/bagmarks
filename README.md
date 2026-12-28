# BagMarks

<img src="logo.svg" alt="BagMarks logo" width="120">

A World of Warcraft addon for tagging the items in your bags as junk, for the Auction House, or for disenchanting.

## Features

- **JUNK** items are sold automatically when you open a vendor. Grey items with a sell price count as junk by default.
- **AH** and **DE** tags remind you what to list and what to disenchant.
- Soulbound gear your character can't use is tagged automatically: DE for enchanters, JUNK for everyone else.
- Tags show as a coloured tint and label on the bag slot, and as a line in the item tooltip.
- Buttons beside the backpack disenchant the next DE item (enchanters) or cast Comprehend Scroll on the next scroll (mages). They are hidden in combat.
- Works with the default bags and with EllesmereUI Bags.

Tags are stored per item and shared by all characters on your account. Everything above can be changed in the options window.

## Installation

Put the files in a folder named `BagMarks` inside your `Interface\AddOns` folder, then restart the game.

## Usage

**Alt + Right-click** a bag item to cycle its tag: none, JUNK, AH, DE, then none again. Tags that don't apply to an item are skipped. To keep a grey item from being sold, cycle it to unmarked.

| Command | What it does |
| --- | --- |
| `/bmk` | Open or close the options window |
| `/bmk list` | List tagged items |
| `/bmk sell` | Sell junk now (a vendor must be open) |
| `/bmk clear junk`, `ah`, `de` or `all` | Clear those tags |
| `/bmk help` | Show the commands in chat |

`/bagmarks` works too.

## License

[MIT](LICENSE)
