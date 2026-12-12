# Native sign-in

## Experimental direct sign-in

The [development preview](install.md#development-preview) uses the built-in player by default. Right-click the music note, enter your Pandora email and password and choose **Sign in with Pandora**. If sign-in succeeds, choose a station. FFmpeg plays the audio locally.

Direct sign-in uses a [community-documented Pandora REST API](https://6xq.net/pandora-apidoc/rest/). Live compatibility is unverified. Pandora may change the interface or reject unsupported clients. The app shows errors in the panel and does not launch a browser or switch to Pithos.

Select **Check connection** to test the first step without sending your email or password. The player requests its own temporary cookie from Pandora. It never accesses a browser profile. A successful check only confirms that Pandora issued this cookie. [Sign-in troubleshooting](troubleshooting.md#pandora-declined-sign-in-or-playback)

### Credentials and saved sessions

- Micro-Pandora sends your email and password only to `www.pandora.com` over HTTPS. It rejects redirects during sign-in and never saves the password.
- The optional desktop keyring keeps the session token with a generated device identifier. If the keyring is unavailable, you may need to sign in again after a restart.
- **Settings → Sign out** asks the keyring to remove the saved session and requests sign-out from Pandora. Check the panel for errors before removing the plugin.
- [Pithos](pithos.md) has its own account and keyring storage. Select it explicitly under **Settings → Playback source** if you want to use it.

## Publisher-configured OAuth

[![Publisher-configured account settings](screenshots/native-sign-in.webp)](screenshots/native-sign-in.webp)

1. Choose **Sign in with Pandora** to display an activation address and device code.
2. Visit the displayed Pandora address in a browser where you are signed in, for example on your phone. Confirm the account, enter the code and approve Micro-Pandora. Pandora can ask you to authenticate again. The player receives its own authorization through [Pandora’s device flow](https://developer.pandora.com/docs/reference/graphql-api/authentication-using-oauth2/device-flow-grant/).
3. Once connected, choose a station in the player. Use **Settings → Sign out** to request revocation.

This option uses a publisher-operated sign-in service. The desktop keyring can save the OAuth refresh token. The service receives that token for renewal and revocation.

## Publishing an OAuth-enabled build

Deploy the [sign-in service](../publisher/README.md) with the credentials for an [approved Pandora application](https://developer.pandora.com/docs/key-concepts/applications/). Run `scripts/configure-native-release` with its public HTTPS origin in the release checkout. The script sets the sign-in origin in the manifest. Run `scripts/test.sh`, then verify device pairing, playback, session restore and sign-out against Pandora before publishing.
