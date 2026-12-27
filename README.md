# Gold Finder

Version 0.14.4-dev · World of Warcraft Forever · Interface 16001

The complete addon is in GoldFinder/. No custom artwork or external libraries are required. This version uses native UI components and awaits in-game verification.

- /goldfinder opens the character window. The minimap coin toggles it.
- /goldfinder demo opens isolated synthetic examples.
- No dependency on other addons. Scan Market starts one foreground summary browse at the Auction House. Use it once and avoid competing searches. Only necessary continuation pages are requested. Cancel or close the Auction House to stop further work. No automatic retries. A local 901-second minimum applies even after interruption. The latest saved snapshot opens automatically, even outside the Auction House. Settings controls vendor hints on supported native equipment tooltips.
- Character mode reads available money for the current budget. Manual limits reset at login or UI reload. Balance changes do not create transactions.
- WoW saves presentation preferences and keeps ledger data per character. No balance history or synthetic investments are saved.
- Select a market lead and click Check listings, or use Options > Advanced settings > Inspect next AH selection. Choose a matching result manually in WoW, verify the name and ID, then click Confirm ID. Only one complete search of up to 128 auctions is supported. Results expire after 15 seconds. Inspection sends no queries.
- Only supported single-unit comparisons with matching native data and a positive NPC value qualify. Variants require an exact link. Compare the indicated spread with the actual listing and merchant before acting. Results can change.
- Open Record purchase to prepare a draft, then confirm only after purchasing manually. All transactions remain manual. No transaction observation, market or disenchant pricing.

## Scan progress

Watch the indicator beside Scan Market for collected keys. Once the full shared browse arrives, the meter measures validation and vendor analysis. Only a committed snapshot reaches 100%. Options > Scan diagnostics shows the latest valuation and any scan attempt this session. Missing metadata and unsupported items limit coverage. Show metadata separates saved and fresh valuation diagnostics. Loading is limited to four calls per slice, 16 pending and 8192 distinct IDs per login, with a 512 unresolved-attempt ceiling. Never assume a suffix shares the base NPC value. No extra auction queries are made to value items. Opening Options during a scan cancels it. Wait for an outcome first. No separate diagnostics are required.

The bottom bar contains character gold, session budget and Options. Set Minimum profit in Options. The default is 10 silver. Advanced settings include sorting and confidence.

## Summary leads

Opportunities shows shared asking prices. Four completed observations are kept per character. Lowest ask is the advertised floor. Total listed covers the entire item key. Overlapping summaries count once and revisions must agree with the final cache. There is no verified quantity at the floor. Check the actual variant, buyout and NPC value yourself. Unresolved items stay excluded. Stackable summaries require exactly one total unit. Only confirmed single-unit noncommodity buyouts support individual recording. Shared pages cannot prove exclusive ownership or exhaustive market coverage. No transactions are executed.

## Optional passive diagnostics

Open the Auction House and choose Options > Scan diagnostics in character mode. Start Diagnostics only when ready to observe. Active confirms registration for three event types. Shared browse updates and additions are counted separately from replication callbacks and successful replication samples. A summary scan can finish with zero replication events. No scan is required to verify registration. The observer records elapsed times, shared readiness and aggregate auction counts. It sends no auction requests. Finish Diagnostics takes the final sample. Automatic stops include closure, 180 seconds or 65,536 notifications. Last observed means no fresh final sample. Review the temporary log before restarting, reloading or logging out. Stable counts do not prove that a scan finished. No chat scripts or security changes are needed.

## Notices

Copyright © 2026 Gold Finder contributors. All rights reserved. No software license is granted by this repository.

World of Warcraft is a trademark of Blizzard Entertainment, Inc. This independent project is unaffiliated with Blizzard Entertainment. No third-party addon code or game assets are bundled.
