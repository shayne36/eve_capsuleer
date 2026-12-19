# Evanova and EVE Capsuleer

Reviewed on the Android emulator on 18 December 2026. This comparison covers visible navigation and controls. A visible command does not establish that its backend works. The Capsuleer column includes the local Character Details changes.

## Character screen

| Evanova interaction | Current EVE Capsuleer behavior | Suggested change |
| --- | --- | --- |
| Tap a pilot to open a compact page with a portrait, corporation and refresh time | Available from both Home tabs | Keep the active pilot and refresh behavior |
| Read the current system, custom ship name and hull type | Character details shows the system, accessible dock name, custom ship name, hull and docking state | Keep the system visible when the dock name is unavailable |
| Tap the financial and skill summary to reach Attributes, Clones and History | A separate row opens Attributes, Clones and Implants. The summary still expands skill statistics | Review History separately |
| Read jump fatigue, activation time, last jump, five attributes, remap information and implants | The pilot sheet shows fatigue, last jump, attributes, remaps and implants | The fatigue endpoint does not supply a separate jump activation timer |
| Tap training to reach Training and Skills | Expandable queue and a Skills shortcut, with plans, alerts and a widget | Keep the inline queue and add direct navigation to Skills |
| Scroll horizontally across character shortcuts | Scrollable shortcuts and a drawer open Assets, Wallet, Skills, Training, Pilot sheet, Plans, Alerts, Market, Contracts, Industry, Planetary, Mail, Fittings, Social, Calendar, Database and Routes. The drawer also links to Characters and Corporations | Add new destinations as they become available |
| Open character settings and background controls | Per-pilot choice of ship illustration, current hull or plain background | Keep the built-in illustration available offline |

## Character shortcuts

| Section | Observed in Evanova | Capsuleer coverage |
| --- | --- | --- |
| Assets | Locations and Categories | Search by location, container, item or category. Both views include last known systems |
| Wallet | Journal, Transactions and a History control | Journal, transactions and an interactive 30-day balance chart with daily income and spending |
| Mails | Shortcut visible | Read-only folders, unread counts, older messages, a formatted viewer and optional per-pilot alerts |
| Fittings | Import from clipboard, export to clipboard and share commands | Searchable EVE fittings with grouped slots and bays, local EFT imports per character, clipboard export and Android sharing |
| Market | Buy and Sell | Active orders by expiry, with separate values for personal orders and orders placed for a corporation |
| Contracts | All, Outstanding, Current and a sort control | All three filters. Current shows contracts in progress. Sort by issue date, deadline, reward or price. Expand for details and item lists |
| Industry | Jobs and Mining | Open jobs and history, live countdowns, mining by day or material with solar systems and quantities |
| Planetary | Colonies and Extractors | Tap a colony to inspect storage, installations, factory recipes and routes. Extractors include resources, countdowns, per-pilot expiry reminders and background updates. |
| Social | Contacts, Standings and Agents | Searchable personal contacts with label and status filters, color-coded NPC standings, and expandable details for agents in the pilot’s standings |
| Calendar | Calendar with a list control | Month and agenda views with read-only event details and optional reminders for each pilot |
| Database | Database listed in the drawer | Search ships and items, browse categories and groups, inspect attributes and bonuses, and compare pilot skills with item requirements |
| Routes | Routes listed in the drawer | Offline stargate routing, per-pilot jump bridge lists, security preferences, optional stops and confirmed in-game waypoint changes |

## App navigation and preferences

Evanova's drawer lists Characters, Corporations, Fittings, Database, Skills, Routes, Server, About and Settings. Capsuleer uses a bottom navigation bar with Home, Skills, Wallet, Assets and More. Home already groups pilots by corporation and provides optional role-based reports. Corporation report parity was not verified.

Evanova settings include language, EVE time, update frequency, metered network handling, notifications, automatic notification dismissal, drawer behavior and backgrounds. Capsuleer supports queue alerts and widget configuration. More → Settings offers local or EVE time, automatic training queue updates and a Wi-Fi-only option.

Capsuleer shows Tranquility's status and player count on Home. Tap the row or open More → Server status for EVE time, uptime, build and the separate game server, login and ESI reports. This screen works without a pilot.

## Suggested implementation order

1. Completed character shortcuts and the drawer for existing destinations.
2. Added the pilot sheet, including attributes, fatigue, implants and clones. Unavailable data is distinct from a confirmed empty result.
3. Added Market Orders with Buy and Sell tabs. On the emulator, a live pilot with no active orders successfully authorized, refreshed and reopened both empty lists. Automated tests cover populated orders, partial fills, separate corporate totals, denied access and pilot switching.
4. Added character contracts. On the emulator, a live pilot with no contracts opened all three tabs, changed the sort selection and refreshed. Contracts and Market Orders both reopened without another sign-in. Automated tests cover populated lists, multiple pages, filters, sorting, item details, denied access and pilot switching.
5. Added Industry. On the emulator, an authorized pilot with no jobs or mining records opened both tabs, switched between views and refreshed. Automated tests cover populated results, job progress, history, multiple mining pages, missing names, denied access and pilot switching.
6. Added asset categories and wallet history. Verified category browsing with a large live inventory and the empty wallet history view with a live pilot. Automated tests cover multi-page journals, daily totals and chart selection.
7. Added a saved time preference for app timestamps, wallet history, widget sync times and queue warnings. Mining keeps EVE’s UTC dates. Review remaining tools individually before estimating them.
8. Added Android background queue sync for all saved pilots. Settings shows the last result and lets users choose the interval and restrict automatic updates to Wi-Fi.
9. Added separate solar system and dock names, custom ship names with hull types, and a saved background choice per pilot. Verified the live hull render, illustration and plain background on the emulator. Tests cover failed lookups, restricted structures and switching pilots.
10. Added Planetary Industry. Verified colony names, system names, upgrade levels, expired programs and resources with a live pilot. Automated tests cover active programs, alert timing, unavailable layouts and pilot permissions.
11. Verified per-building inventories, used and free space, factory inputs and outputs, and routes on live colonies. Tests cover missing volumes, storage totals, refresh, retry and pilot isolation.
12. Verified EVE Mail on the emulator with a live pilot, including Inbox, Sent and All mail. One unavailable sender still displays as an ID without hiding the other sender names. Automated tests cover folder selection, paging, message display, link confirmation, pilot isolation and alert filtering.
13. Verified Fittings with a live pilot on the emulator. The list showed ship names and a saved fit showed low, medium and high slots, rigs, drones and cargo. Automated tests use sample fittings to check search, EFT formatting, clipboard import and export, the Android share request, pilot isolation and reconnecting.
14. Verified Social on the emulator with a live pilot. Contacts and NPC standings showed names and ratings, sorting worked in both directions, and an expanded agent showed level, corporation and location. Automated tests cover labels, paging, failed refresh, retry, partial access and switching pilots.
15. Verified Calendar on the emulator with a live pilot. Month marked upcoming event dates and Agenda showed invitations across months after refresh. Reminders stayed off. Automated tests use sample invitations to cover pagination, cached summaries, date selection, event details, pilot access and reminder timing.
16. Verified Database on the emulator with a Rifter search, ship rendering, bonuses, fitting stats and a live pilot’s skill levels. Tests cover browsing without a pilot, searching by name or ID, opening a type from Assets, switching pilots and adding a missing skill to a local plan.
17. Verified Routes on the emulator with a live pilot’s reported system. After waypoint authorization, the confirmation dialog offered **Add waypoint** and **Set destination**. Cancel returned to the planned route without sending a command. Automated tests use a mock EVE client for both write actions. The bundled map matched ESI jump counts for Jita to Amarr in all three modes on build 3857798.

18. Checked the jump bridge editor and import preview on the emulator. Automated tests use sample connections for direction handling, duplicate merging, pilot isolation, removal, stargate-only routing and a mock departure-structure waypoint.

19. Verified the live Tranquility count and service reports on the emulator. Automated tests cover VIP access, maintenance, outages, stale counts, retry delays and pausing updates when the screen is hidden.

## Performance checks

On 19 December 2026, the Android emulator displayed the saved roster and kept inventory totals consistent between Locations, Categories and a return to Assets after switching tabs. The profile build completed these checks without the skipped-frame messages seen at debug startup. Physical device performance remains unverified.

The simulated large inventory has 100,000 stacks across 1,000 stations, 5,000 bundled types and one unknown type. Public name lookups fell from seven requests to two. Tests also cover reopening Assets during a cancelled download and displaying saved pilots while sign-in is pending.

## Planned for the next release

Add a full fitting editor so pilots can choose a hull and create their own ship fits from scratch in EVE Capsuleer.
