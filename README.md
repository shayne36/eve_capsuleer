# EVE Capsuleer

This standalone Flutter app opens in demo mode until you add a character. The Android sign-in flow uses the system browser, OAuth 2.0 with PKCE, and Fenris Creations’ ESI skills endpoint. No dedicated server is needed.

[Privacy Policy](docs/privacy-policy.md)

## Fenris Creations copyright and trademarks

EVE Capsuleer is an independent third-party companion app. Fenris Creations does not endorse or sponsor it.

Fenris Creations hf. owns the EVE Online game data, artwork, and related materials used in this app, including derivative works of those materials.

© 2014 Fenris Creations hf. All rights reserved. “EVE”, “EVE Online”, “CCP”, and all related logos and images are trademarks or registered trademarks of Fenris Creations hf.

This notice is available offline under **Home menu → Copyright and trademarks**. See the [Fenris Creations announcement](https://www.eveonline.com/news/view/a-new-era) and section 7 of the [EVE Developer License Agreement](https://developers.eveonline.com/license-agreement).

## Adding a character

Open a character on Home for pilot tools and corporation reports. Use the menu in the upper left of Home for character management, Database, Routes, server status, settings and notices. Tap **Demo Capsuleer** to explore sample skills before signing in.

Open **Home menu → Manage Characters** and sign in with EVE. Adding a pilot here requests all 24 supported permissions in one sign-in. This includes permission to change in-game waypoints. Capsuleer only sends waypoint changes you confirm in Routes. EVE checks the character's corporation roles when loading reports. The app saves the character after verifying the requested permissions.

Previously saved characters keep their existing access. Use the prompts on individual screens to add missing permissions, or sign in through **Manage Characters** with the same character to request all permissions together.

## Home

Home shows saved pilots and any cached details before sign-in finishes. It loads each pilot's skills and queue while the next pilot signs in. Character selection becomes available when the roster refresh finishes.

**Characters** lists saved pilots with their portraits, corporations, skill points and training status. **Corporations** groups pilots by their current corporation. Tap a saved pilot on either tab to make them active and open **Character details**. Expand the training queue there or open Skills, Wallet or Assets for that pilot. Back returns to Home with the selected pilot still active. Pull down or tap refresh on Home to update the roster.

On the character page, swipe the bottom shortcuts to open Assets, Wallet, Skills, Training, Pilot sheet, Plans, Alerts, Market, Contracts, Industry, Planetary, Mail, Fittings, Social, Calendar or Routes. The menu beside Refresh also includes Database and links to the Characters and Corporations tabs on Home. Back from any tool returns to the selected character. Training opens the expanded queue. You can also expand the queue and skill statistics directly on the character page.

New sign-ins include wallet, location and ship access. On an older pilot, tap **Wallet, location & ship** or **Location & ship** on Home and approve access for that same pilot. Home shows the dock name when available, otherwise the solar system. Home and Character details show the ship’s custom name and hull type.

Character details lists the system separately from the station or structure and shows whether the pilot is docked or in space. Private structure names are requested only with that pilot's existing structure access. An unavailable dock name leaves the system and docking status visible.

If an older pilot needs access, tap **Authorize with EVE** beside the portrait and select that same pilot. If EVE temporarily fails to return location or ship data, use **Retry location and ship**. The details that loaded successfully stay visible.

Tap the **Character background** icon beside Refresh on Character details. Choose **Ship illustration** (the default), **Current ship** or **Plain background**. Each pilot's choice is saved separately on this device. Current ship uses the hull type from the last character refresh and loads its standard render from [Fenris Creations’s image service](https://developers.eveonline.com/blog/from-image-server-to-a-whole-new-image-service). It falls back to the illustration when ship access or the image is unavailable. Refresh the character after switching ships.

## Server status

Tap **Tranquility** on Home or open **Home menu → Server status**. You can check the player count, VIP access, server uptime, build and current EVE time without signing in. The player count comes from ESI and counts connected characters. The [EVE Online status page](https://status.eveonline.com/) supplies separate reports for the game server, login and ESI.

The app checks about once a minute while Home or Server status is visible. Pull down or tap Refresh to check again. Each source has its own cache lifetime. If the player count cannot be refreshed, Home hides it and the details screen shows the last known count and when it was checked. This history stays in memory only. A failed connection alone does not indicate a server outage.

## Time display

In **Home menu → Settings**, choose **Local time** (the default) or **EVE time (UTC)**. Both clocks display the current date and time. The choice is saved on this device for all pilots. It applies to training schedules, character updates, the pilot sheet, market orders, contracts, industry jobs, wallet entries, widget sync timestamps and queue warning messages.

Changing the clock also changes which wallet entries fall on each calendar day. Countdown durations and alert delivery times stay the same. Mining keeps the UTC dates supplied by EVE because individual mining times are unavailable.

## Pilot sheet

Open a saved pilot and tap **Attributes, clones & implants**, or choose **Pilot sheet** in the character menu. The five attributes, bonus remaps and remap dates use the existing skills permission. Pull down on any tab to refresh.

On an older pilot with missing permissions, tap **Choose permissions**, select one or more sections, and authorize the same pilot with EVE. Existing permissions are included.

| Section | Read-only permission | What appears |
| --- | --- | --- |
| Jump fatigue | `esi-characters.read_fatigue.v1` | Current fatigue countdown, expiry and last jump when available |
| Clones | `esi-clones.read_clones.v1` | Home station, clone jump and home change dates, jump clone locations and installed implants |
| Implants | `esi-clones.read_implants.v1` | Implants in the active body |

Expand a jump clone to see its implants. Structure locations use the same optional private names and public last-known systems as Assets. The active pilot's fatigue also appears on Character Details. An unavailable section can be retried independently of its authorization.

## Market orders

Open **Market** on a character. If prompted, tap **Authorize with EVE** and select that pilot.

**Buy** and **Sell** list active orders by earliest expiry. The value at the top adds up each unit price multiplied by the quantity still open. Tap an order for its issue date, order ID and any applicable range, minimum quantity and escrow. Pull down to refresh.

If the pilot placed orders for a corporation, use **Personal** and **Corporation** to view them separately. The corporation view covers only orders placed by this pilot. Private structure names use existing structure access when available. Other locations can show a last known system or an ID.

## Contracts

Open **Contracts** from a character. If prompted, tap **Authorize with EVE** and select the same pilot.

**All** shows contracts the pilot issued, accepted or was assigned. [Fenris Creations’ character contracts endpoint](https://developers.eveonline.com/api-explorer#/operations/GetCharactersCharacterIdContracts) includes the last 30 days and older contracts still in progress. **Outstanding** shows offers awaiting acceptance. **Current** shows contracts in progress.

Tap the sort control to order by issue date, earliest deadline, highest reward or highest price. Deadlines use the offer expiry for outstanding contracts and the acceptance date plus the completion period for active deliveries. Pull down to refresh.

Expand a contract for participants, dates and amounts. For exchanges and auctions, **View items** lists what the issuer offers and requests. Courier contracts show the pickup and delivery locations when available.

## Industry

Open **Industry** on a character. If prompted, tap **Authorize with EVE** to add both jobs and mining. Select the pilot named in the header. If the browser lists pilots from a different account, choose **Switch User**. Pull down on either tab to refresh its data.

**Jobs → Open** shows jobs ready for delivery first, then active and paused work. Active jobs show a countdown and progress bar. Refresh at the scheduled end to check delivery status. **History** shows the most recent finished, cancelled and reverted jobs returned by EVE. Expand a job for its facility, blueprint, installation cost and any invention details.

**Mining** shows the last 30 days from the pilot’s mining ledger. Choose **By day** or **By material** and expand a row for the solar systems and quantities. The totals count units. Dates follow the UTC days reported by EVE.

## Planetary Industry

Tap **Planetary** on the character page. If prompted, authorize the same pilot. The EVE permission is named `esi-planets.manage_planets.v1`. Capsuleer reads colony and extractor information and never starts or changes a program.

**Colonies** lists planet and system names, planet type, command center level, pin count, active extractors and the last colony change. Planet names use [Fenris Creations’s static data service](https://developers.eveonline.com/blog/the-sde-over-http-static-data-dynamically). Planet IDs remain visible if the lookup fails.

Tap any planet in **Colonies** to open two views. The planet and solar system stay visible above both lists as you scroll. Match a facility across tabs using its name and EVE pin ID. Pull down or tap Refresh to reload the layout and contents from EVE.

- **Storage** shows total capacity and a separate breakdown for each storage facility, launchpad and command center. Each row shows the quantity and volume of the item. Used volume is the sum of each quantity multiplied by the item’s unit volume. The app shows unavailable usage when contents or unit volumes are missing.
- **Installations** lists all buildings, including processors and extractor control units. Expand a building to see its inventory, routes and production cycle when available. Items held in a processor appear here and do not count toward storage usage. Numbers beside identical building names distinguish them within the colony.

Building capacities, item volumes and production schematics come from Fenris Creations’s public static data. They load when you open the planet. The app caches each downloaded layout and its contents for that pilot.

**Extractors** shows active programs in order of expiry, followed by expired programs and extractors without a scheduled end. The remaining time updates every second. Resource, head count, cycle duration and units per cycle appear when available. Pull down or tap Refresh after restarting programs in EVE.

**Alert before expiry** defaults to Off for each pilot. Choose 15 minutes, 1 hour, 6 hours or 1 day. Android saves program identifiers, labels and deadlines for reminders. Successful layout checks replace that planet’s schedule. A failed check keeps its previous reminders. Removing a pilot or turning off extractor alerts clears that pilot’s extractor schedule. Android may delay delivery.

## EVE Mail

Tap **Mail** on a character page. Existing pilots can add `esi-mail.read_mail.v1` by selecting the same character in EVE. New sign-ins include it automatically.

The folder menu shows **All mail** and the labels EVE returns for that pilot, with unread counts. The inbox opens first when available. Pull down to refresh or tap **Load older mail** at the end of a full page.

Tap a subject to load the message body and recipients. Capsuleer displays EVE’s read status without changing it. Web links show their destination for confirmation before opening externally. In-game links appear as text. The viewer skips remote images.

The bell toggles new mail alerts for this pilot. Alerts start off. Enabling them skips the existing backlog. Each scheduled check looks for new unread incoming messages among the latest 50 headers. If more than 50 messages arrive between checks, the alert count can be low. Android stores the latest mail ID and shows the pilot name and message count. Message bodies, subjects and senders stay out of notifications.

## Fittings

Tap **Fittings** on the character page.

- **EVE** lists the pilot’s saved fittings by ship and fitting name. Existing pilots can add `esi-fittings.read_fittings.v1` by selecting the same pilot in EVE. Search by ship, fitting or item name. Pull down or use Refresh to check for changes.
- Tap a fitting to see its hull, description, occupied slots, drones, fighters and cargo. The copy and share buttons use the [EFT clipboard format](https://developers.eveonline.com/docs/guides/fitting/). Both are disabled if a name or fitting section cannot be represented. Share opens Android’s chooser.
- **On device → Import from clipboard** opens a text editor. Use **Paste EFT**, review one fit and tap **Save on device**. You can type or edit the text before saving. Capsuleer checks the header and keeps the original module lines, including charges and offline flags. It does not simulate the fit or verify module compatibility.

Local fits use secure storage on the device, separately for each character. They remain available if you remove and later reconnect that character. Use the trash icon and confirm to remove a local copy. The app never writes to the character’s fittings in EVE.

## Routes

Open **Home menu → Routes** or tap **Routes** on a character page. Select a start system and destination by name or system ID. For a pilot with location access, the planner starts from the last reported system. Tap **Use location** to check again. Manual planning works offline without signing in.

**Shortest** minimizes jumps. **Safer** favors high-security systems. **Less secure** favors low-security systems. The planner uses [Fenris Creations’s route calculation guide](https://developers.eveonline.com/docs/guides/route-calculation/) with the default security penalty of 50. The security breakdown counts systems entered, excluding the start. Check every leg before traveling. The planner combines static stargates with the enabled jump bridges you supply. It excludes temporary connections, wormholes and your personal avoidance settings.

Tap **Add stop** to plan via another system. Tap the arrows beside the start to reverse the entire trip. These edits stay on the planning screen.

**Send to EVE** selects the destination. Tapping a system in the results selects that system instead. Saved pilots can authorize `esi-ui.write_waypoint.v1` here. After authorization, tap again and choose an action.

- **Add waypoint** appends the selected system to the pilot’s current route.
- **Set destination** clears existing waypoints and sets the selected system as the new destination.

Each confirmation sends one target. EVE calculates the path using its own settings. If EVE does not confirm the change, check the in-game route before trying again.

To update the map, extract `_sde.jsonl`, `mapRegions.jsonl`, `mapSolarSystems.jsonl` and `mapStargates.jsonl` from [Fenris Creations’s static data export](https://developers.eveonline.com/static-data) into `build/catalog-sde`. Run `dart tool/update_route_map.dart build/catalog-sde` and rebuild the app.

### Jump bridges

Open **Routes → Jump bridges** for the current pilot. Select **Add bridge**, choose the entry and exit systems, and turn off **Both directions** if you can travel only one way. Tap **Add to list**, then **Save**. The list is stored locally in secure storage for that pilot. Removing the pilot deletes their list. Guest planning uses a separate local list.

To import an alliance list, tap **Paste list**, paste one connection per line, and select **Preview**. Use system names or IDs. The following formats use placeholders.

| Format | Result |
| --- | --- |
| `From <-> To` or `From,To` | Both directions |
| `From -> To` or `From → To` | One direction |
| `StructureID From → To` | One direction with the departure structure as a waypoint target |

Supply a second line with the opposite direction and the other structure ID if available. A zero ID means the structure is unknown. Fix any flagged lines, then select **Merge bridges** and **Save**. Duplicate pairs merge without re-enabling disabled connections. Use the switch next to a pair to disable that bridge, or the switch on Routes to compare with a stargate-only route.

Each crossing counts as one jump. Tap its highlighted row to send the entry structure or, if its ID is unknown, the entry system. Confirm each target separately and cross the bridge manually. Sending the final destination alone does not send bridge waypoints. The app does not discover or verify links, access rights, fuel or operating status. Confirm availability in EVE before traveling.

## Item and ship database

Open **Home menu → Database** or choose **Database** from the character menu. Browse a category and group, or search by English name or numeric type ID. Search within a category to narrow results. Tap an item in **Assets** to open that type directly. Back returns to your previous list.

**Overview** shows the description, physical properties and bonuses when available. **Attributes** lists base stats before pilot skills or fittings. **Skills** compares direct requirements with your selected pilot’s active levels. The five boxes show trained levels, with the required level outlined. Use **Add to skill plan** to choose a target level in a local plan. The planner includes prerequisites.

The bundled catalog works offline and needs no EVE sign-in. Ship renders and item icons load on demand and use the image cache. The catalog reflects the EVE data build shown in Database. New or unpublished items may be missing.

To refresh the catalog, extract these JSON Lines tables from [Fenris Creations’s static data export](https://developers.eveonline.com/static-data) into one folder. Use the same build as the skill catalog.

- `_sde`, `categories`, `groups`, `types`, `races`, `metaGroups`
- `dogmaAttributes`, `dogmaAttributeCategories`, `dogmaUnits`, `typeDogma`, `typeBonus`

Keep the `.jsonl` extensions. Run `dart tool/update_item_database.dart build/catalog-sde` from the project root, replacing the folder as needed. Rebuild the app to include the updated `assets/item_database.bin`.

## Calendar

Tap **Calendar** on a character page. New sign-ins include `esi-calendar.read_calendar_events.v1`. For a saved pilot, select the same character in EVE to add read-only access.

**Month** marks dates with upcoming invitations. Tap a day to filter the list, then tap it again to see the whole month. **Today** returns to the current month. **Agenda** lists upcoming events across all months. Both views follow the local or EVE time preference. Tap an event to load its organizer, duration, end time and description. Capsuleer shows your response without sending an RSVP.

**Remind me** starts off for each pilot. Choose 15 minutes, 30 minutes, 1 hour or 1 day before upcoming events. Declined invitations are skipped. Android stores event IDs and start times for reminders and shows the pilot and start time in notifications. If an event is already within the reminder window, the reminder can appear immediately. Android may delay delivery. Pull down to refresh after invitations change.

## Social

Tap **Social** on a character page. Existing pilots can add both read-only permissions by selecting the same character in EVE. New sign-ins include them automatically.

- **Contacts** shows the pilot’s personal ratings, contact types, labels and any watched or blocked flags reported by EVE. Search by name, ID or label. Filter by contact type, watched or blocked status, or a label.
- **Standings** shows the standings that factions, NPC corporations and agents have toward the pilot. Select a type to narrow the list. Positive standings are green with a plus sign, negative standings are red with a minus sign, and neutral standings are gray.
- **Agents** lists agents with a standing toward this pilot. Expand one to look up its corporation, location, level, division and locator status where available. The app requests public NPC data from Fenris Creations only when you open an agent.

Use the sort menu for name, highest standing or lowest standing. Tap Refresh or pull down to update. Standings and Agents share a single report. If a name cannot be resolved, the ID remains visible. Capsuleer caches social reports for the pilot and makes no edits in EVE.

## Personal wallet

Choose a character on Home and open **Wallet**. If prompted, tap **Authorize with EVE** and select that same character. The app registration needs `esi-wallet.read_character_wallet.v1` in [My Applications](https://developers.eveonline.com/applications). Pilots who already approved Home details can use Wallet immediately. Wallet access alone also shows the balance on Home and leaves location and ship access optional.

**Journal** lists credits and debits with descriptions and resulting balances when supplied. **Transactions** shows market purchases and sales with quantities, unit prices and signed totals before fees. Pull down to refresh or tap **Load older entries** at the bottom of a list. Downloaded wallet pages are cached for that pilot.

**History** loads the remaining journal pages for the last 30 days and groups activity by day using your selected clock. Tap or drag across the chart to inspect the last reported balance on a given day. Each daily row lists income, spending and the last known balance. Days without entries are omitted. Missing balances have no chart point, and days with missing amounts show a message instead of incomplete totals.

## Personal assets

Select a pilot on Home and open **Assets**. If prompted, tap **Authorize with EVE** for that same pilot.

Choose **Locations** or **Categories** to browse the same inventory without reloading it. Expand a category to see items sorted by name, with the location, container path and quantity for each stack. Search by item, location or container in either view, or by category name in Categories. Items inside ships and containers retain their outer location. Pull down to refresh all inventory pages. Public name lookups use only type, station and system IDs.

Categories come from a bundled index of EVE item types. New or unknown types appear under **Uncategorized**. To regenerate the index, extract `_sde.jsonl`, `categories.jsonl`, `groups.jsonl` and `types.jsonl` from [Fenris Creations’ JSON Lines static data](https://developers.eveonline.com/static-data) into `build/` and run `dart tool/update_asset_categories.dart`.

For numbered locations, enable `esi-universe.read_structures.v1` in [My Applications](https://developers.eveonline.com/applications). In **Assets**, tap **Resolve locations** and authorize the same pilot. The app checks each unresolved location against EVE's structure endpoint. The permission lets the app request names but does not change the pilot's access to a structure. Inaccessible or missing structures keep their IDs. Structure names are cached separately for each pilot.

On each load and refresh, Assets checks every unresolved structure for a **last known system**. This includes new locations, pilots without structure permissions and locations skipped when EVE interrupts lookups. For authorized pilots, the app first checks systems EVE returned to that pilot during this session. For missing matches it downloads the [EVE Ref public structures directory](https://docs.everef.net/datasets/structures) and matches IDs locally. It sends no pilot credentials or inventory IDs to EVE Ref. The public directory is cached for six hours. Historical matches do not confirm current access. Search by system name or location ID. Unmatched locations keep their numeric ID.

For large inventories, Assets shows page progress and groups stacks in the background. With more than 1,000 distinct item types, it uses the bundled item database for known types and asks EVE for the remaining names. Station and system lookups run alongside item lookups. If the database cannot load, EVE supplies the names.

Search waits briefly for typing to pause. Leaving the tab stops further inventory page requests after the current page finishes. If you return during that request, the new view can restart the interrupted load.

## Corporations

On **Home → Corporations**, each profile shows the ticker, member count, saved pilots, CEO, alliance, founding date and tax rates when available. Public details require no extra permissions.

Tap **Corporation reports** on a character page to use that pilot. To choose among saved members, expand a player corporation on Home and tap **Corporation reports**. Select a saved member and a report. If prompted, tap **Authorize with EVE** and sign in as the selected pilot. EVE Capsuleer uses [EVE SSO](https://developers.eveonline.com/docs/services/sso/) for read-only access. No legacy corporation key is needed.

| Report | Required access | ESI permission |
| --- | --- | --- |
| Members | Corporation member | `esi-corporations.read_corporation_membership.v1` |
| Wallet balances | Accountant or Junior Accountant | `esi-wallet.read_corporation_wallets.v1` |
| Division names | Director | `esi-corporations.read_divisions.v1` |

Use **Load report** for a previously authorized pilot. EVE checks access on each request. Switching pilots or reports clears the displayed results.

## Skills

Expand a category to see its skills and their levels. Search by category, skill name or ID. Category counts and SP totals reflect the selected view and search. New skill IDs without a known group appear under **Other skills**.

Each skill shows estimated SP/hr beside its invested SP or **Untrained** label when the pilot and skill attributes are available. The rate uses the pilot’s current attributes and assumes full speed unless the active queue entry indicates half speed. For level V skills, the rate is shown for comparison.

- **Trained** shows skills with a trained level or invested SP.
- **Can train** includes new skills and partially trained skills below level 5 whose prerequisites are met by the pilot's active levels. Skills with reduced active levels are excluded. Skillbooks and clone limits can still affect training.
- **All skills** includes the published catalog and any additional skills returned for the pilot. Each unfulfilled prerequisite is listed with its required level.

To update the bundled catalog, download Fenris Creations’ [JSON Lines static data](https://developers.eveonline.com/static-data). Extract `_sde.jsonl`, `groups.jsonl`, `types.jsonl`, `dogmaAttributes.jsonl` and `typeDogma.jsonl` into `build/`, then run `dart tool/update_skill_groups.dart` from the project root.

Each row shows invested SP and flags any difference between trained and active levels. The header shows total and unallocated SP. Demo mode shows a sample of three skills.

Home and Skills share one character skills response. Opening Skills resolves missing names through the public ESI universe names endpoint using only skill IDs. Public names are cached on the device. If lookup fails, the list shows IDs and **Retry lookup** retries without refreshing the character. The refresh icon reloads character skills.

## Skill plans

Open **Character menu → Skill plans** or the checklist icon on Skills. Use the folder button to create named plans. Add a skill and pick its target level, or tap a skill below level five in the skills list. Tap a goal to edit it, use the up arrow to prioritize it, or remove it with the cross.

The training order includes missing prerequisites and counts shared levels once. Remaining SP uses the last loaded character sheet, including partially trained skills. Plans are local to the pilot and device, stay available after reconnecting the same pilot, and never change the queue in EVE. Demo plans are separate.

## Training queue

Each queue entry shows five boxes. Cyan shows completed levels, and an amber outline marks the target. Only the level currently training pulses. With reduced motion enabled it stays highlighted.

Every sign-in requests read-only access to skills and the training queue. The app loads all saved pilots at startup and on Home refresh. Signing in, switching pilots or refreshing Skills loads that pilot's queue. Pilots saved before queue access was granted can still see their skills. Tap **Sign in** on Home or Skills and select the same pilot to approve queue access once.

Home and Skills show the scheduled completion date and time alongside a live countdown. Expand the training card to see both for upcoming levels and the whole queue. The progress bar shows elapsed time in the current training interval. Countdowns use the device clock and the latest schedule returned by ESI. Refresh after changing the queue in EVE or when the schedule ends. Entries without a finish time appear as paused or unscheduled.

Each level shows SP left and estimated SP per hour. Capsuleer uses the pilot’s current primary and secondary attributes for that skill. The full rate is 60 times the primary value plus 30 times the secondary value. Capsuleer uses half that rate when the scheduled duration matches half-speed training. The estimate assumes current attributes stay in effect.

SP left counts down from the training start SP to the target level using the scheduled interval. When those values are missing, Capsuleer uses the latest skill sheet and level thresholds where possible. The queue total appears when every pending level has a known SP balance.

## Android alerts and widget

Open **Character menu → Queue alerts & widget**. Each pilot can receive completion alerts or a reminder 15 minutes, one hour, six hours or one day before the last scheduled level finishes. Alerts start off. Use **Send test notification** to check Android permission without changing either setting.

Use **Add widget** or the launcher's Widgets menu. Long-press the placed widget and drag the handles to resize it horizontally or vertically. Text scales down to fit the available space. The skill and completion countdown take priority, with the finish date and time, pilot, progress bar and last sync time shown when space allows. Exact sizes depend on your launcher.

The widget follows the active pilot. The countdown shows days followed by hours, minutes and seconds. For example, `2d 1:03:45` means two days, one hour, three minutes and 45 seconds. Android ticks the clock locally. The progress bar refreshes when the widget updates. Tapping the widget opens EVE Capsuleer.

The app saves the pilot name, skill titles and schedule in Android app storage for these features. Only the app handles EVE credentials. Switching pilots keeps the other pilot's scheduled alerts. Removing a sign-in clears its alerts and schedule.

### Cache management

**Home menu → Settings → Cache management** shows downloaded data size and the most recent save in each category across all pilots. Use the refresh icon to update these totals. **Clear cache** removes saved copies and cached images. It preserves sign-ins, plans, imported fittings, preferences, widget schedules and alerts. Data already open may remain visible until you leave the screen. Open the relevant screen online to populate the cache again.

Home can display data from a previous launch while it renews sign-ins. If a connection fails, a banner identifies offline or older data. Refresh Home after reconnecting. Offline access depends on what each pilot previously downloaded and a saved permissions record valid for up to 30 days. Android may reclaim cache space. Mail bodies, event descriptions, role-restricted corporation reports and sign-in credentials are excluded from this database.

The Android app uses SQLite in its cache directory. Private responses are separated by pilot and encrypted with an Android Keystore key. Removing a pilot removes that pilot’s private cache. The database limits saved payloads to 128 MiB total and 64 MiB per response. Images and public reference data can be shared. Asset pages replace the previous inventory together after a successful download. The most recently grouped inventory can also be reused from memory.

| Data | Normal reuse interval |
| --- | --- |
| Character details, skills and queue | 5 minutes |
| Wallet, mail headers, calendar summaries, market, contracts, fittings and industry | 15 minutes |
| Planetary Industry | 30 minutes |
| Assets and Social | 1 hour |
| Public structure directory | 6 hours |
| Names, structure lookups, static data and images | 7 days |

These intervals apply when opening a screen. A manual refresh checks earlier when EVE’s cache headers allow it. The background job below continues to use its own schedule. Failed background requests do not publish expired cache entries as new alert schedules.

### Background sync

Android automatically checks training queues, authorized planetary colonies, calendars and mail headers about once an hour, even when the app is closed. In **Home menu → Settings → Background sync**, choose 15 minutes, 30 minutes, 1 hour or 6 hours. Turn on **Wi-Fi only** to restrict automatic checks. You can still refresh manually on mobile data. Settings shows separate counts for queue, planetary, calendar and mail updates.

A successful check updates that pilot’s alert schedule and the active pilot’s widget. If a check fails, the last known schedule stays in place. An empty queue returned by EVE clears that schedule. The background worker uses existing sign-ins and skips large downloads such as assets. Removing the last pilot cancels the job.

Android may delay checks and alerts to save battery. After force-stopping the app, open it again to resume updates. Pull down on Home for an immediate refresh after editing a queue in EVE.

## EVE registration reference

The private APK uses the same EVE registration and callback as the development build. In [My Applications](https://developers.eveonline.com/applications), keep the 24 scopes listed below for Capsuleer. After development, disable other ESI scopes on that registration if no other client uses it. Changes affect every build that shares the client ID.

Run `dart run tool/check_esi_scopes.dart --list` to compare the sign-in list with the [ESI specification](https://esi.evetech.net/meta/openapi.json) for the app's [compatibility date](https://developers.eveonline.com/docs/services/esi/overview/). It checks 34 authenticated routes and prints the scopes to keep alongside the other scopes in the specification. It cannot inspect or edit a private registration. Update the route inventory in the tool when adding authenticated calls.

The only game change Capsuleer sends is a waypoint or destination confirmed in Routes. Both planetary read endpoints require `esi-planets.manage_planets.v1`. Capsuleer only reads colonies and layouts. Corporation reports also require the appropriate membership or role in EVE. Public server status and offline routing require no sign-in.

This project already includes the public EVE Capsuleer Client ID in lib/eve_sso.dart. You can skip registration and go straight to running the app. Follow these steps only if registering a separate application.

1. Open [My Applications](https://developers.eveonline.com/applications) in a browser and sign in to EVE. Review the developer agreement if prompted.
2. Choose the option to create a new application. Use **EVE Capsuleer** as the name and describe it as a personal Flutter companion for switching characters and viewing skill points.
3. Choose **Authentication & API Access** and enable all of the following scopes. A missing scope can prevent new sign-ins.

   ```text
   esi-skills.read_skills.v1
   esi-skills.read_skillqueue.v1
   esi-wallet.read_character_wallet.v1
   esi-location.read_location.v1
   esi-location.read_ship_type.v1
   esi-assets.read_assets.v1
   esi-universe.read_structures.v1
   esi-characters.read_fatigue.v1
   esi-clones.read_clones.v1
   esi-clones.read_implants.v1
   esi-markets.read_character_orders.v1
   esi-contracts.read_character_contracts.v1
   esi-industry.read_character_jobs.v1
   esi-industry.read_character_mining.v1
   esi-planets.manage_planets.v1
   esi-mail.read_mail.v1
   esi-calendar.read_calendar_events.v1
   esi-ui.write_waypoint.v1
   esi-fittings.read_fittings.v1
   esi-characters.read_contacts.v1
   esi-characters.read_standings.v1
   esi-corporations.read_corporation_membership.v1
   esi-wallet.read_corporation_wallets.v1
   esi-corporations.read_divisions.v1
   ```

4. Paste the exact callback URI below. Keep the spelling and punctuation, with no trailing slash.

   ```text
   eveauth-capsuleer://sso/callback
   ```

5. Save and open the application details. Copy the **Client ID**. Leave any secret on Fenris Creations’ site. Never paste passwords, client secrets, tokens or browser callback URLs containing codes into source files, chat or GitHub.

## Run on the Android emulator

Start the Pixel emulator, select it in VS Code and press F5. You can also run this PowerShell command from the project folder.

```powershell
& "$HOME\development\flutter\bin\flutter.bat" run -d emulator-5554
```

If the emulator number changes, use `& "$HOME\development\flutter\bin\flutter.bat" devices` to see the current ID. To use a separate EVE registration, append `--dart-define=EVE_CLIENT_ID=YOUR_CLIENT_ID` with its public ID to the run command.

## Android sign-in checklist

Live testing on the emulator confirmed sign-in, reopening the app with a saved character, switching characters and viewing skill points. Automatic renewal after token expiry still needs a separate check.

- Open **Home menu → Manage Characters**. Tap the EVE login button. Check that the browser is on login.eveonline.com before entering credentials. Cancel once and confirm the existing roster stays intact.
- Try again, pick a character and review the full permission list, including waypoint access. After approval, return to **Home** and compare the character name, total SP and training queue with EVE. Verify that Wallet, Assets, Pilot sheet, Market, Contracts and Industry open without separate approvals.
- Add another character. Use Fenris Creations’ account switch or sign out in the browser if you need a different account. Each approval covers one character. Tap either name to switch. Signing in again with the same character should update its entry.
- Close and reopen the installed app and check that the selected character and SP return. Try the refresh icon. Remove a character and confirm the other remains. Removing the last one should restore the demo.
- Removal forgets a sign-in on this device. To revoke EVE access too, use **Authorized Applications** on the EVE developer site.

A refresh token is a long-lived credential used to request a short-lived access token. Android secure storage holds the roster and refresh tokens. Access tokens stay in memory. If the browser returns to a closed app or access was revoked, sign in again. If the browser fails to return, compare the callback with both lib/eve_sso.dart and android/app/src/main/AndroidManifest.xml.

## Private Android testing

Install the signed APK on the test phone, approve installation from the chosen file manager if Android prompts, then open **EVE Capsuleer**. You can check Tranquility, browse the database and try offline routing before adding a character. To connect a pilot, use **Home menu → Manage Characters**. Review the requested permissions on EVE's sign-in screen.

The private APK uses `io.github.shayne36.evecapsuleer` and has its own accounts, cache and settings. Development builds keep `com.example.eve_capsuleer`. Both use the same callback scheme. If installed together, select the build that started sign-in when Android prompts. A separate test device avoids this ambiguity.

For updates, keep the same app ID and signing key and increment the build number in `pubspec.yaml`. Install the next APK over the previous one to keep its data. The [Android signing key](https://docs.flutter.dev/deployment/android#sign-the-app) and password file live outside the repository in `~/.android/eve-capsuleer/`. Store an encrypted backup of **both** `capsuleer.p12` and `key.properties`. Keep them private. Send testers only the APK and its checksum.

On another build machine, restore those files first. For a completely new signing identity on Windows, `tool/new_private_signing_key.ps1` creates the files once and refuses to replace an existing directory. A different key cannot update the current private installation.

```powershell
dart run tool/check_esi_scopes.dart --list
flutter analyze
flutter test
flutter build apk --release
Get-FileHash build/app/outputs/flutter-apk/app-release.apk -Algorithm SHA256
```

## Development checks

```powershell
& "$HOME\development\flutter\bin\flutter.bat" analyze
& "$HOME\development\flutter\bin\flutter.bat" test
```

Automated tests use simulated EVE API responses and storage. They do not prove a live login or device encryption. This checkout contains Android only. iPhone platform setup and testing remain future work.

See [EVE SSO and login button artwork](https://developers.eveonline.com/docs/services/sso/) and [ESI overview](https://developers.eveonline.com/docs/services/esi/overview/).
