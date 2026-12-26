# Gold Finder

Version 0.13.1-dev · World of Warcraft Forever · Interface 16001

The complete addon is in GoldFinder/. No custom artwork or external libraries are required. This version uses native UI components and awaits in-game verification.

- /goldfinder opens the character window. The minimap coin toggles it.
- /goldfinder demo opens isolated synthetic examples.
- No dependency on other addons. Scan Market is disabled pending reliable native request attribution. Last scan has no data on a new installation. Settings controls vendor hints on supported native equipment tooltips.
- Character mode reads available money for the current budget. Manual limits reset at login or UI reload. Balance changes do not create transactions.
- WoW saves presentation preferences and keeps ledger data per character. No balance history or synthetic investments are saved.
- Run your own native Auction House search, click Deep Dive before selecting an equipment result, check the name and ID, then click Scan ID. Only one complete search of up to 128 auctions is supported. Results expire after 15 seconds. No addon queries or retries.
- Only single nonstacking weapon and armor buyouts with verified cached vendor values are considered. Compare the indicated spread with the actual listing and merchant before acting. Results can change.
- Open Record purchase to prepare a draft, then confirm only after purchasing manually. All transactions remain manual. No transaction observation, market or disenchant pricing.

## Optional passive diagnostics

Open the Auction House and choose Options in character mode. Start Diagnostics only when ready to observe. The observer records elapsed times, shared readiness and aggregate auction counts. It sends no auction requests. Finish Diagnostics takes the final sample. Automatic stops include closure, 180 seconds or 65,536 notifications. Last observed means no fresh final sample. Review the temporary log before restarting, reloading or logging out. Stable counts do not prove that a scan finished. No chat scripts or security changes are needed.

## Notices

Copyright © 2026 Gold Finder contributors. All rights reserved. No software license is granted by this repository.

World of Warcraft is a trademark of Blizzard Entertainment, Inc. This independent project is unaffiliated with Blizzard Entertainment. No third-party addon code or game assets are bundled.
