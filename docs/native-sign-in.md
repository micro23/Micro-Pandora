# Pandora account and privacy

[![Pandora sign-in and connection test in Micro-Pandora](screenshots/v1.4.73/sign-in.webp)](screenshots/v1.4.73/sign-in.webp)

## Sign in

Open **Preferences → Pandora account**. Enter the email and password for your Pandora account and choose **Sign in with Pandora**. **Check connection** contacts Pandora without submitting your credentials. A successful connection check confirms reachability only.

Micro-Pandora uses an [unofficial Pandora interface](https://6xq.net/pandora-apidoc/rest/). Pandora controls regional availability, account verification, stream access, ratings, and skip limits. If Pandora requests an extra verification step the player cannot complete, follow the account guidance from Pandora. [Troubleshooting](troubleshooting.md)

## What the player stores

Micro-Pandora sends your credentials directly to Pandora over HTTPS. It does not read your browser profile. By default, the desktop keyring stores a session token and device identifier. The player tries the saved token first after a restart.

**Keep me signed in** is on by default. While it is checked, the player also saves your email and password in the same keyring entry. When Pandora rejects the session, the player can then sign in again automatically, including between songs. Uncheck it before signing in to store only the temporary session token. If the keyring is unavailable, you can still listen for the current session. The player never saves a copy of your login in a settings file.

**Sign out** stops playback, asks the keyring to forget both the session and any saved login, and requests sign-out from Pandora. Read any warning if the keyring is locked or Pandora is unreachable. Local preferences and station pins live on your desktop. See [Uninstall](uninstall.md) for optional cleanup.

## What goes online

| Service | When and why |
| --- | --- |
| Pandora and its media hosts | Account access, station search and creation, track feedback, artwork, and streaming. |
| [LRCLIB](https://lrclib.net/) | With lyrics enabled and the full player open, the player sends the artist, title, album, and track duration to find lyrics. Turning lyrics off or closing the player cancels lookups. |
| GitHub | The app reads the latest public release information during a manual or automatic update check. |

Lyrics and automatic release checks are enabled by default. You can disable either in **Preferences**. Visualization runs locally on the player’s audio stream.
