# EVE Capsuleer

This standalone Flutter app opens in demo mode until you add a character. The Android sign-in flow uses the system browser, OAuth 2.0 with PKCE, and CCP's ESI skills endpoint. No dedicated server is needed.

## Home

**Characters** lists saved pilots with their portraits, corporations, skill points and training status. **Corporations** groups pilots by their current corporation. Tap a saved pilot on either tab to make them active and open **Character details**. Expand the training queue there or open Skills, Wallet or Assets for that pilot. Back returns to Home with the selected pilot still active. Pull down or tap refresh on Home to update the roster.

On the character page, swipe the bottom shortcuts to open Assets, Wallet, Skills, Training, Pilot sheet, Plans, Alerts, Market or Contracts. The menu beside Refresh lists the same tools and links to the Characters and Corporations tabs on Home. Back from any tool returns to the selected character. Training opens the expanded queue. You can also expand the queue and skill statistics directly on the character page.

Finish times and the last successful skill update use the device's local time. The background is illustrative. The pilot's actual ship and docking status appear when location and ship access is granted.

To include balances, location and ship type, enable `esi-wallet.read_character_wallet.v1`, `esi-location.read_location.v1` and `esi-location.read_ship_type.v1` alongside the two skills permissions in [CCP My Applications](https://developers.eveonline.com/applications). Tap **Wallet, location & ship** on a pilot and approve access for that same pilot. These additional permissions are not required for ordinary sign-in. Home shows a station name when available, otherwise the solar system.

## Pilot sheet

Open a saved pilot and tap **Attributes, clones & implants**, or choose **Pilot sheet** in the character menu. The five attributes, bonus remaps and remap dates use the existing skills permission. Pull down on any tab to refresh. Dates use device time.

To add private details, enable the desired permissions in [CCP My Applications](https://developers.eveonline.com/applications). Tap **Choose permissions**, select one or more sections, and authorize the same pilot with EVE. Existing permissions are included.

| Section | Read-only permission | What appears |
| --- | --- | --- |
| Jump fatigue | `esi-characters.read_fatigue.v1` | Current fatigue countdown, expiry and last jump when available |
| Clones | `esi-clones.read_clones.v1` | Home station, clone jump and home change dates, jump clone locations and installed implants |
| Implants | `esi-clones.read_implants.v1` | Implants in the active body |

Expand a jump clone to see its implants. Structure locations use the same optional private names and public last-known systems as Assets. The active pilot's fatigue also appears on Character Details. An unavailable section can be retried independently of its authorization.

## Market orders

Open **Market** on a character or **More → Market Orders** for the active pilot. Enable `esi-markets.read_character_orders.v1` in [CCP My Applications](https://developers.eveonline.com/applications), tap **Authorize with EVE** and select that pilot. This read-only permission is independent of the pilot sheet.

**Buy** and **Sell** list active orders by earliest expiry in device time. The value at the top adds up each unit price multiplied by the quantity still open. Tap an order for its issue date, order ID and any applicable range, minimum quantity and escrow. Pull down to refresh.

If the pilot placed orders for a corporation, use **Personal** and **Corporation** to view them separately. The corporation view covers only orders placed by this pilot. Private structure names use existing structure access when available. Other locations can show a last known system or an ID.

## Contracts

Enable `esi-contracts.read_character_contracts.v1` in [CCP My Applications](https://developers.eveonline.com/applications). Open **Contracts** from a character or **More → Contracts** for the active pilot. Tap **Authorize with EVE** and select the same pilot. Access is read-only.

**All** shows contracts the pilot issued, accepted or was assigned. [CCP's character contracts endpoint](https://developers.eveonline.com/api-explorer#/operations/GetCharactersCharacterIdContracts) includes the last 30 days and older contracts still in progress. **Outstanding** shows offers awaiting acceptance. **Current** shows contracts in progress.

Tap the sort control to order by issue date, earliest deadline, highest reward or highest price. Deadlines use the offer expiry for outstanding contracts and the acceptance date plus the completion period for active deliveries. Dates use device time. Pull down to refresh.

Expand a contract for participants, dates and amounts. For exchanges and auctions, **View items** lists what the issuer offers and requests. Courier contracts show the pickup and delivery locations when available.

## Personal wallet

Choose a character on Home and open **Wallet**. If prompted, tap **Authorize with EVE** and select that same character. The app registration needs `esi-wallet.read_character_wallet.v1` in [CCP My Applications](https://developers.eveonline.com/applications). Pilots who already approved Home details can use Wallet immediately. Wallet access alone also shows the balance on Home and leaves location and ship access optional.

**Journal** lists credits and debits with descriptions and resulting balances when supplied. **Transactions** shows market purchases and sales with quantities, unit prices and signed totals before fees. Times are UTC. Pull down to refresh or tap **Load older entries** at the bottom of a list. Wallet history stays in memory only.

## Personal assets

Enable `esi-assets.read_assets.v1` for the app in [CCP My Applications](https://developers.eveonline.com/applications). Select a pilot on Home, open **Assets** and tap **Authorize with EVE** for that same pilot. This adds read-only inventory access alongside existing permissions.

Expand a location to see stacks, quantities and storage paths. Search by item, location or container to expand matching groups automatically. Pull down to refresh all inventory pages. Items inside ships and containers appear under their outer location. Public name lookups use only type, station and system IDs.

For numbered locations, enable `esi-universe.read_structures.v1` in [CCP My Applications](https://developers.eveonline.com/applications). In **Assets**, tap **Resolve locations** and authorize the same pilot. The app checks each unresolved location against EVE's structure endpoint. The permission lets the app request names but does not change the pilot's access to a structure. Inaccessible or missing structures keep their IDs. Structure names are kept in the current pilot's inventory view, separate from public names.

On each load and refresh, Assets checks every unresolved structure for a **last known system**. This includes new locations, pilots without structure permissions and locations skipped when EVE interrupts lookups. For authorized pilots, the app first checks systems EVE returned to that pilot during this session. For missing matches it downloads the [EVE Ref public structures directory](https://docs.everef.net/datasets/structures) and matches IDs locally. It sends no pilot credentials or inventory IDs to EVE Ref. The public directory is cached in memory for six hours. Historical matches do not confirm current access. Search by system name or location ID. Unmatched locations keep their numeric ID.

For large inventories, Assets shows page progress and groups stacks in the background. Search waits briefly for typing to pause. Leaving the tab stops further inventory page requests after the current page finishes.

## Corporations

On **Home → Corporations**, each profile shows the ticker, member count, saved pilots, CEO, alliance, founding date and tax rates when available. Public details require no extra permissions.

Expand a player corporation and tap **Corporation reports**. Select a saved member and a report. Tap **Authorize with EVE** and sign in as the selected pilot. EVE Capsuleer uses [EVE SSO](https://developers.eveonline.com/docs/services/sso/) for read-only access. No legacy corporation key is needed. The app registration owner must enable each desired permission in [CCP My Applications](https://developers.eveonline.com/applications).

| Report | Required access | ESI permission |
| --- | --- | --- |
| Members | Corporation member | `esi-corporations.read_corporation_membership.v1` |
| Wallet balances | Accountant or Junior Accountant | `esi-wallet.read_corporation_wallets.v1` |
| Division names | Director | `esi-corporations.read_divisions.v1` |

Use **Load report** for a previously authorized pilot. EVE checks access on each request. Switching pilots or reports clears the displayed results.

## Skills

Expand a category to see its skills and their levels. Search by category, skill name or ID. Category counts and SP totals reflect the selected view and search. New skill IDs without a known group appear under **Other skills**.

- **Trained** shows skills with a trained level or invested SP.
- **Can train** includes new skills and partially trained skills below level 5 whose prerequisites are met by the pilot's active levels. Skills with reduced active levels are excluded. Skillbooks and clone limits can still affect training.
- **All skills** includes the published catalog and any additional skills returned for the pilot. Each unfulfilled prerequisite is listed with its required level.

To update the bundled catalog, download CCP's [JSON Lines static data](https://developers.eveonline.com/static-data). Extract `_sde.jsonl`, `groups.jsonl`, `types.jsonl`, `dogmaAttributes.jsonl` and `typeDogma.jsonl` into `build/`, then run `dart tool/update_skill_groups.dart` from the project root.

Each row shows invested SP and flags any difference between trained and active levels. The header shows total and unallocated SP. Demo mode shows a sample of three skills.

Home and Skills share one character skills response. Opening Skills resolves missing names through the public ESI universe names endpoint using only skill IDs. Names stay in memory. If lookup fails, the list shows IDs and **Retry lookup** retries without refreshing the character. The refresh icon reloads character skills.

## Skill plans

Open **More > Skill plans** or the checklist icon on Skills. Use the folder button to create named plans. Add a skill and pick its target level, or tap a skill below level five in the skills list. Tap a goal to edit it, use the up arrow to prioritize it, or remove it with the cross.

The training order includes missing prerequisites and counts shared levels once. Remaining SP uses the last loaded character sheet, including partially trained skills. Plans are local to the pilot and device, stay available after reconnecting the same pilot, and never change the queue in EVE. Demo plans are separate.

## Training queue

Each queue entry shows five boxes. Cyan shows completed levels, and an amber outline marks the target. Only the level currently training pulses. With reduced motion enabled it stays highlighted.

Every sign-in requests read-only access to skills and the training queue. The app loads all saved pilots at startup and on Home refresh. Signing in, switching pilots or refreshing Skills loads that pilot's queue. Pilots saved before queue access was granted can still see their skills. Tap **Sign in** on Home or Skills and select the same pilot to approve queue access once.

On Home or Skills, expand the training card to see upcoming levels and remaining queue time. The progress bar shows elapsed time in the current training interval. Countdowns use the device clock and the latest schedule returned by ESI. Refresh after changing the queue in EVE or when the schedule ends. Entries without a finish time appear as paused or unscheduled.

## Android alerts and widget

Open **More > Queue alerts & widget**. Each pilot can receive completion alerts or a reminder 15 minutes, one hour, six hours or one day before the last scheduled level finishes. Alerts start off. Use **Send test notification** to check Android permission without changing either setting.

Use **Add widget** or the launcher's Widgets menu. Long-press the placed widget and drag the handles to resize it horizontally or vertically. Text scales down to fit the available space. The skill and countdown take priority, with the pilot, progress bar and last sync time shown when space allows. Exact sizes depend on your launcher.

The widget follows the active pilot. The countdown shows days followed by hours, minutes and seconds. For example, `2d 1:03:45` means two days, one hour, three minutes and 45 seconds. Android ticks the clock locally. The progress bar refreshes when the widget updates. Tapping the widget opens EVE Capsuleer.

The app saves the pilot name, skill titles and schedule in Android app storage for these features. Only the app handles EVE credentials. Each pilot's schedule updates when their queue loads successfully. Switching pilots keeps the other pilot's scheduled alerts. Removing a sign-in clears its alerts and schedule. Refresh after changes in EVE, since the widget and reminders do not poll ESI in the background. Android may delay alarms, especially in battery-saving modes.

## CCP registration reference

This project already includes the public EVE Capsuleer Client ID in lib/eve_sso.dart. You can skip registration and go straight to running the app. Follow these steps only if registering a separate application.

1. Open [My Applications](https://developers.eveonline.com/applications) in a browser and sign in to EVE. Review the developer agreement if prompted.
2. Choose the option to create a new application. Use **EVE Capsuleer** as the name and describe it as a personal Flutter companion for switching characters and viewing skill points.
3. If asked for a connection type, choose **Authentication & API Access**. Select both `esi-skills.read_skills.v1` and `esi-skills.read_skillqueue.v1`.
4. Paste the exact callback URI below. Keep the spelling and punctuation, with no trailing slash.

   ```text
   eveauth-capsuleer://sso/callback
   ```

5. Save and open the application details. Copy the **Client ID**. Leave any secret on CCP's site. Never paste passwords, client secrets, tokens or browser callback URLs containing codes into source files, chat or GitHub.

## Run on the Android emulator

Start the Pixel emulator, select it in VS Code and press F5. You can also run this PowerShell command from the project folder.

```powershell
& "$HOME\development\flutter\bin\flutter.bat" run -d emulator-5554
```

If the emulator number changes, use `& "$HOME\development\flutter\bin\flutter.bat" devices` to see the current ID. To use a separate CCP registration, append `--dart-define=EVE_CLIENT_ID=YOUR_CLIENT_ID` with its public ID to the run command.

## Android sign-in checklist

Live testing on the emulator confirmed sign-in, reopening the app with a saved character, switching characters and viewing skill points. Automatic renewal after token expiry still needs a separate check.

- Open **More > Manage Characters**. Tap the EVE login button. Check that the browser is on login.eveonline.com before entering credentials. Cancel once and confirm the existing roster stays intact.
- Try again, pick a character and approve skills and training queue access. Expect the app to reopen. Return to **Home** and compare the character name, total SP and training queue with EVE.
- Add another character. Use CCP's account switch or sign out in the browser if you need a different account. Each approval covers one character. Tap either name to switch. Signing in again with the same character should update its entry.
- Close and reopen the installed app and check that the selected character and SP return. Try the refresh icon. Remove a character and confirm the other remains. Removing the last one should restore the demo.
- Removal forgets a sign-in on this device. To revoke CCP access too, use **Authorized Applications** on the EVE developer site.

A refresh token is a long-lived credential used to request a short-lived access token. Android secure storage holds the roster and refresh tokens. Access tokens stay in memory. If the browser returns to a closed app or access was revoked, sign in again. If the browser fails to return, compare the callback with both lib/eve_sso.dart and android/app/src/main/AndroidManifest.xml.

## Development checks

```powershell
& "$HOME\development\flutter\bin\flutter.bat" analyze
& "$HOME\development\flutter\bin\flutter.bat" test
```

Automated tests use simulated CCP responses and storage. They do not prove a live login or device encryption. This checkout contains Android only. iPhone platform setup and testing remain future work.

See [CCP SSO and login button artwork](https://developers.eveonline.com/docs/services/sso/) and [ESI overview](https://developers.eveonline.com/docs/services/esi/overview/).
