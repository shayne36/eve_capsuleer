# EVE Capsuleer Privacy Policy

Last updated December 24, 2026

EVE Capsuleer is an independent Android companion app developed by shayne36. You can explore sample skills in demo mode without linking an EVE Online character. If you link a character, the app connects directly to EVE services and stores character data on your device. It does not create a separate EVE Capsuleer account or send your character records to a developer-operated server.

## Signing in and granting access

EVE Online handles sign-in in your browser. EVE Capsuleer uses OAuth with PKCE and receives authorization tokens. The app does not receive your EVE password. Adding a pilot through Manage Characters requests the full set of supported permissions together, including permission to change in-game waypoints. Review the permissions before approving. You can cancel and keep using demo mode.

## What the app accesses and why

- Pilot details. Character IDs, names, portraits, affiliations, skills, training queues, implants, clones and jump fatigue help you manage pilots, plan training and schedule reminders.
- In-game activity. Ship, fitting, structure and solar system details support route planning and ship displays. The app uses in-game locations, not your phone's GPS. It sends waypoint changes to EVE only when you confirm them.
- Inventory and industry. Assets, ISK wallet balances and transactions, market orders, contracts, mining records, industry jobs and planetary colonies power reports and alerts. Wallet data refers to in-game currency.
- Communications and social features. The app retrieves EVE Mail headers and message bodies, calendar events, in-game contacts, labels and standings. These records can include other players' names and messages.
- Corporation reports. Where your EVE roles permit, the app retrieves corporation information such as membership, divisions and wallet balances to display reports.
- Your choices. The app keeps preferences, skill plans, jump bridges, imported fittings and reminder schedules on your device. You can paste fitting text from the clipboard or copy and share a fitting through Android.

## Background checks and visible information

With a saved pilot, Android checks authorized training queues, colonies, calendar entries and mail headers about once an hour by default, even when the app is closed. Under Home menu → Settings → Background sync, you can change the interval or limit automatic checks to Wi-Fi. The app checks network availability to apply these choices. Removing the last pilot cancels scheduled checks.

If you enable alerts or add the widget, others who can see your screen may see pilot names, training details, event information or message counts. Mail alerts omit subjects, senders and message bodies. You can change notification visibility in Android settings and remove the widget from your home screen.

## Who receives information

EVE Capsuleer uses HTTPS to contact EVE Online sign-in, game API, image, static data and status services. Depending on the request, these services receive your IP address, technical request details, relevant identifiers and, for protected requests, authorization credentials. Requests for public information can occur even without a linked pilot.

The app has no advertising or third-party analytics SDKs. The developer does not sell your data or use it for targeted advertising. If you share a fitting, the app you select receives that text. Clipboard copies, external sites, EVE Online and Google Play are subject to their own privacy practices.

## Storage, retention and deletion

Android secure storage holds the pilot roster and refresh tokens. Short-lived access tokens stay in memory. The app encrypts private cached API responses with an Android Keystore key. Mail bodies, event descriptions and role-restricted corporation reports are excluded from that database. Android app storage also holds widget and alert details, including pilot names and schedules.

Cached data can remain until the app replaces or evicts it, Android reclaims space or you clear it. Saved sign-ins remain until removed or app data is erased. Some local items, including plans and imported fittings, can remain until you delete them or clear app storage.

- Clear downloads. Open Home menu → Settings → Cache management → Clear cache. This clears downloaded copies and images across pilots while keeping sign-ins, plans, imported fittings, settings and alerts.
- Disconnect a pilot. In Home menu → Manage Characters, remove the pilot. This removes the local sign-in, private cache, jump bridge list and scheduled alerts for that pilot.
- Revoke access. Use Authorized Applications in your EVE account to withdraw the EVE authorization. Removing a local sign-in alone does not revoke it.
- Erase all local app data. In Android settings, open Apps → EVE Capsuleer → Storage → Clear storage, or uninstall the app. Menu names vary by device. This does not delete your EVE account, game records, external copies you shared or separate tester correspondence.

## Testing and support

If you volunteer for a closed test, the developer uses the Google Play email address you provide to manage test access through Google Play Console. The app does not need that email to connect a pilot. Feedback, screenshots and messages you choose to send are used to investigate problems and respond to you. Please redact private game information and never send passwords or authorization tokens.

The developer removes tester addresses from active lists when testing ends or you withdraw, and deletes private support correspondence when the issue is resolved unless retention is legally required. Google Play, Discord and other services you use may retain their own records under their policies.

## Contact and changes

For private questions, tester withdrawal or deletion requests, use the support email under App support on the EVE Capsuleer Google Play listing, or reply privately to your test invitation. For general questions, contact shayne36 through [EVE Capsuleer GitHub Issues](https://github.com/shayne36/eve_capsuleer/issues). Issues are public. Do not include personal information or private screenshots.

This page will be updated when the app's data practices change. The date above identifies the latest revision.
