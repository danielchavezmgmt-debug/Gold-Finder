# Gold Finder

Version 0.11.0-dev · World of Warcraft Forever · Interface 16001

The complete addon is in GoldFinder/. No custom artwork or external libraries are required. This version uses native UI components and awaits in-game verification.

- /goldfinder opens the character window. The minimap coin toggles it.
- /goldfinder demo opens isolated synthetic examples.
- Character mode reads available money for the current budget. Manual limits reset at login or UI reload. Balance changes do not create transactions.
- WoW saves presentation preferences and keeps ledger data per character. No balance history or synthetic investments are saved.
- Run your own native Auction House search, click Arm item scan before selecting an equipment result, check the name and ID, then click Scan ID. Only one complete search of up to 128 auctions is supported. Results expire after 15 seconds. No addon queries or retries.
- Only single nonstacking weapon and armor buyouts with verified cached vendor values are considered. Compare the indicated spread with the actual listing and merchant before acting. Results can change.
- Open Record purchase to prepare a draft, then confirm only after purchasing manually. All transactions remain manual. No transaction observation, market or disenchant pricing.

## Notices

Copyright © 2026 Gold Finder contributors. All rights reserved. No software license is granted by this repository.

World of Warcraft is a trademark of Blizzard Entertainment, Inc. This independent project is unaffiliated with Blizzard Entertainment. No third-party addon code or game assets are bundled.
