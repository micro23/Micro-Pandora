# Native Pandora sign-in preview

The native backend uses Pandora’s device authorization flow. The player displays a pairing code and opens Pandora in the listener’s browser. The listener enters the code and signs in on Pandora’s site. The desktop plugin uses stock Omarchy tools for playback and keeps the access and refresh tokens in memory for the running session.

The sign-in service in `server/pandora_sign_in.py` provides the two requests that require the Pandora application secret. It requests a device code and exchanges a refresh token for a new access token. The desktop app polls Pandora directly for device authorization and sends playback requests to Pandora. The service stores no account data between requests. It receives the refresh token during renewal and returns that response with caching disabled. [Pandora device authorization](https://developer.pandora.com/docs/reference/graphql-api/authentication-using-oauth2/device-flow-grant/) · [Pandora token renewal](https://developer.pandora.com/docs/reference/graphql-api/authentication-using-oauth2/refresh-token-grant/)

## Test with an approved application

Use `server.pandora_sign_in:application` as the WSGI application. Set `MICRO_PANDORA_APP_ID` and `MICRO_PANDORA_APP_SECRET` in the server’s environment. Keep request bodies and authorization data out of logs. The service needs its own HTTPS origin and request rate limits for a public deployment.

Run `scripts/native-pandora --sign-in-url HTTPS_ORIGIN` to pair and list stations. To try the same flow in an isolated Omarchy shell session, set `MICRO_PANDORA_SIGN_IN_URL` to that origin in the shell’s environment before loading the plugin. Settings opens to Pandora sign-in when the native backend starts without a session.

The service and the player have offline fixture coverage. A live test still needs an approved Pandora application and a running HTTPS endpoint. The regular Micro-Pandora installation currently uses Pithos. [Pandora partner access](https://developer.pandora.com/partners/join/)
