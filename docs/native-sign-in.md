# Listen in Micro-Pandora after signing in

The built-in player requires a publisher sign-in service and Pandora-approved application credentials. When **Sign in with Pandora** appears in Settings, you can authorize the player once and close the browser. The unconfigured development build uses the installed Pithos client for playback. [First run](first-run.md)

## Sign in and play

[![Micro-Pandora account settings with a Sign in with Pandora button in a publisher-configured build](screenshots/native-sign-in.webp)](screenshots/native-sign-in.webp)

1. Open the player and choose **Settings → Playback source → Micro-Pandora**, or leave the source on **Automatic** in a configured build.
2. Select **Sign in with Pandora**. Your default browser opens Pandora’s authorization page. If you already use Pandora in that browser, you can use your existing login to approve the player. If Pandora asks for a code, use the one shown in Micro-Pandora.
3. After the player connects, close the authorization tab. Choose a station in Micro-Pandora. Press **Esc** from Now Playing to hide the panel and keep listening from the Omarchy bar.
4. The desktop keyring saves the refresh token so you can return to your stations after restarting. If the keyring is unavailable, the player tells you it can remember this sign-in only for the current session. To disconnect the account, use **Settings → Sign out**.

A saved **Pandora web** preference from an older release selects the available local player. If your updated build enables OAuth, select **Sign in with Pandora** to grant the built-in player its own access. Resuming playback, switching stations, and rating tracks use that authorization inside Micro-Pandora.

The browser keeps its own cookies. The project’s sign-in service receives the refresh token when it renews or revokes the session. Pandora issues a separate OAuth token for Micro-Pandora to read the listener’s stations and request audio. The player sends playback and feedback events to Pandora and respects the actions available for each item.

## Publishing an OAuth-enabled build

Pandora requires an approved application ID and secret for device authorization and refresh. The publisher sets up one sign-in service for all installations and keeps the application secret there. Listeners need only their Pandora account and the usual desktop tools. Pandora currently lists partner applications as closed. [Application requirements](https://developer.pandora.com/docs/key-concepts/applications/) · [Device flow](https://developer.pandora.com/docs/reference/graphql-api/authentication-using-oauth2/device-flow-grant/) · [Partner access](https://developer.pandora.com/partners/join/)

Once the service is deployed with approved credentials, run `scripts/configure-native-release` with its public HTTPS origin in the release checkout. The script writes the origin to the plugin manifest and updates the desktop requirements. Run `scripts/test.sh` and verify sign-in, playback with the browser closed, session restore, and sign-out against Pandora before publishing. Review the requirements for the approved application with Pandora. [Sign-in service and deployment instructions](../publisher/README.md)
