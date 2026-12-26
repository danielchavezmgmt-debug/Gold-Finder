# Gold Finder

Version 0.10.0-dev · World of Warcraft Forever · Interface 16001

The complete addon is in GoldFinder/. No custom artwork or external libraries are required. This version uses native UI components and awaits in-game verification.

- /goldfinder opens the character window. The minimap coin toggles it.
- /goldfinder demo opens isolated synthetic examples.
- Character mode reads available money for the current budget. Manual limits reset at login or UI reload. Balance changes do not create transactions.
- WoW saves presentation preferences and keeps ledger data per character. No balance history or synthetic investments are saved.
- Auction House visibility events only invalidate local state. Live scans, new live recommendations, automatic transaction observation and automated gameplay are disabled.

Replace an old GoldFinder directory completely when updating. The Art directory from 0.9.1-dev is obsolete.

## Notices

Copyright © 2026 Gold Finder contributors. All rights reserved. No software license is granted by this repository.

World of Warcraft is a trademark of Blizzard Entertainment, Inc. This independent project is unaffiliated with Blizzard Entertainment. No third-party addon code or game assets are bundled.
