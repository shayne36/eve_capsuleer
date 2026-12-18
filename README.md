# EVE Capsuleer

This standalone Flutter app opens in demo mode until you add a character. The Android sign-in flow uses the system browser, OAuth 2.0 with PKCE, and CCP's ESI skills endpoint. No dedicated server is needed.

## CCP registration reference

This project already includes the public EVE Capsuleer Client ID in lib/eve_sso.dart. You can skip registration and go straight to running the app. Follow these steps only if registering a separate application.

1. Open [My Applications](https://developers.eveonline.com/applications) in a browser and sign in to EVE. Review the developer agreement if prompted.
2. Choose the option to create a new application. Use **EVE Capsuleer** as the name and describe it as a personal Flutter companion for switching characters and viewing skill points.
3. If asked for a connection type, choose **Authentication & API Access**. Select only `esi-skills.read_skills.v1`. This allows reading character skills for the Home total. The signed login token already identifies your character. Wallet, assets and the training queue can wait until their screens are ready.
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
- Try again, pick a character and approve skills access. Expect the app to reopen. Return to **Home** and compare the character name and total SP with EVE.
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
