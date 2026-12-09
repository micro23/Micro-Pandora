# Native Pandora sign-in preview

The native backend uses Pandora’s device authorization flow. In Settings, **Sign in with Pandora** opens Pandora in the listener’s browser with the pairing code filled in when Pandora supplies a complete link. The player also displays the code in case Pandora asks for it. The desktop plugin uses stock Omarchy tools for playback. The configured player keeps its access token in memory and stores its refresh token and device ID in the desktop keyring so it can reconnect after a restart.

The sign-in service in `server/pandora_sign_in.py` requests device codes, exchanges refresh tokens for new access tokens, and forwards sign-out requests to Pandora’s revocation endpoint. The service keeps the application secret server-side and stores no account data between requests. It receives the refresh token during renewal and revocation, and sends those responses with caching disabled. The desktop app polls Pandora directly for device authorization and sends playback requests to Pandora. [Pandora device authorization](https://developer.pandora.com/docs/reference/graphql-api/authentication-using-oauth2/device-flow-grant/) · [Pandora token renewal](https://developer.pandora.com/docs/reference/graphql-api/authentication-using-oauth2/refresh-token-grant/) · [Pandora token revocation](https://developer.pandora.com/docs/reference/graphql-api/authentication-using-oauth2/revoking-tokens/)

**Sign out** ends local playback, removes the keyring entry, and asks Pandora to revoke the refresh token. If the keyring is locked or the server is unavailable, Settings reports the failure. The player disables automatic restoration for that sign-in origin until the listener pairs again.

## Test with an approved application

The [sign-in service deployment](https://github.com/micro23/Micro-Pandora/tree/pandora-sign-in-service) includes a container and hosting instructions. Set `MICRO_PANDORA_APP_ID` and `MICRO_PANDORA_APP_SECRET` as runtime secrets on the host, and give the service a public HTTPS origin. `GET /healthz` verifies that the service loaded its configuration. Pairing and playing a station verify access to Pandora.

Run `scripts/native-pandora --sign-in-url HTTPS_ORIGIN` to pair and list stations. To try the same flow in an isolated Omarchy shell session, set `MICRO_PANDORA_SIGN_IN_URL` to that origin in the shell’s environment before loading the plugin. Settings opens to Pandora sign-in when the native backend starts without a session.

The service and the player have offline fixture coverage. A live test still needs an approved Pandora application and a running HTTPS endpoint. The regular Micro-Pandora installation currently uses Pithos. [Pandora partner access](https://developer.pandora.com/partners/join/)

## Prepare a native release

Once the sign-in service is deployed, run `scripts/configure-native-release https://YOUR_SIGN_IN_HOST` in the release checkout. It records the public sign-in origin in the manifest and declares the native player’s package dependencies. Keep the application secret in the service’s environment. Commit the manifest so the standard `omarchy plugin add REPOSITORY --enable` path loads the configured player and exposes Pandora sign-in in Settings. The plugin uses Omarchy’s existing packages and desktop keyring. Release the configured commit after testing playback and sign-out with a real account on stock Omarchy.

Publish the configured commit in the listing with **Verify and publish a newer upstream commit**. Once that exact commit is listed, use **Verify the listed snapshot and enable standard installation** to request removal of the manual setup override. A Marketplace maintainer approves this second request. The resulting Copy Install command follows the repository’s default branch, so keep that branch installable through Omarchy. [Marketplace verification form](https://github.com/omacom/omarchy-plugin-marketplace/issues/new?template=verify-plugin.yml)
