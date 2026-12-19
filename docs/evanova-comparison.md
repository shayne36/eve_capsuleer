# Evanova and EVE Capsuleer

Reviewed on the Android emulator on 18 December 2026. This comparison covers visible navigation and controls. A visible command does not establish that its backend works. The Capsuleer column includes the local Character Details changes.

## Character screen

| Evanova interaction | Current EVE Capsuleer behavior | Suggested change |
| --- | --- | --- |
| Tap a pilot to open a compact page with a portrait, corporation and refresh time | Available from both Home tabs | Keep the active pilot and refresh behavior |
| Read the current system, custom ship name and hull type | Optional location and ship access shows a station or system, hull and docking state | Keep system and station separate and show the custom ship name alongside the hull |
| Tap the financial and skill summary to reach Attributes, Clones and History | Expands skill statistics and offers optional location access | Add a pilot sheet and keep statistics accessible |
| Read jump fatigue, activation time, last jump, five attributes, remap information and implants | Security status and skill totals are available | Request only the additional permissions needed for each view |
| Tap training to reach Training and Skills | Expandable queue and a Skills shortcut, with plans, alerts and a widget | Keep the inline queue and add direct navigation to Skills |
| Scroll horizontally across character shortcuts | Scrollable shortcuts and a drawer open Assets, Wallet, Skills, Training, Plans and Alerts. The drawer also links to Characters and Corporations | Add new destinations as they become available |
| Open character settings and background controls | Shared ship backdrop | Offer optional per-pilot backgrounds |

## Character shortcuts

| Section | Observed in Evanova | Capsuleer coverage |
| --- | --- | --- |
| Assets | Locations and Categories | Searchable locations, containers and last known systems. Category view is missing |
| Wallet | Journal, Transactions and a History control | Journal and transactions are present. No history chart |
| Mails | Shortcut visible | Missing. Message contents were not opened |
| Fittings | Import from clipboard, export to clipboard and share commands | Missing. No clipboard or share actions were run |
| Market | Buy and Sell | Placeholder under More |
| Contracts | All, Outstanding, Current and a sort control | Placeholder under More |
| Industry | Jobs and Mining | Placeholder under More |
| Planetary | Colonies and Extractors | Missing |
| Social | Contacts, Standings and Agents | Missing |
| Calendar | Calendar with a list control | Missing |

## App navigation and preferences

Evanova's drawer lists Characters, Corporations, Fittings, Database, Skills, Routes, Server, About and Settings. Capsuleer uses a bottom navigation bar with Home, Skills, Wallet, Assets and More. Home already groups pilots by corporation and provides optional role-based reports. Corporation report parity was not verified.

Evanova settings include language, EVE time, update frequency, metered network handling, notifications, automatic notification dismissal, drawer behavior and backgrounds. Capsuleer currently supports queue alerts and widget configuration. Character training dates use local time.

## Suggested implementation order

1. Completed character shortcuts and the drawer for existing destinations.
2. Add the pilot sheet, including attributes, fatigue, implants and clones. Keep unavailable data distinct from a confirmed empty result.
3. Add buy and sell orders, contract filters, industry jobs and mining. Verify empty lists, denied access and pilot switching for each.
4. Add asset categories, wallet history and the EVE time preference. Review the remaining tools individually before estimating them.
