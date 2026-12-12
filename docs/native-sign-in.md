# Pandora account and privacy

[![Pandora sign-in and connection test in Micro-Pandora](screenshots/sign-in.webp)](screenshots/sign-in.webp)

## Sign in

Open **Settings → Pandora account**. Enter the email and password for your Pandora account and choose **Sign in with Pandora**. **Check connection** contacts Pandora without submitting your credentials. A successful connection check confirms reachability only.

Micro-Pandora uses an [unofficial Pandora interface](https://6xq.net/pandora-apidoc/rest/). Pandora controls regional availability, account verification, stream access, ratings, and skip limits. If Pandora requests an extra verification step the player cannot complete, follow the account guidance from Pandora. [Troubleshooting](troubleshooting.md)

## What the player stores

The player sends your credentials directly to Pandora over HTTPS. It does not save your password or read your browser profile. When the desktop keyring is usable, Micro-Pandora can save a session token and device identifier to resume listening after a restart. Otherwise the session lasts until you sign out or the service exits.

**Sign out** stops playback, asks the keyring to forget the saved session, and requests sign-out from Pandora. Read any warning if the keyring is locked or Pandora is unreachable. Local preferences and station pins live on your desktop. See [Uninstall](uninstall.md) for optional cleanup.

## What goes online

| Service | When and why |
| --- | --- |
| Pandora and its media hosts | Account access, station search and creation, track feedback, artwork, and streaming. |
| [LRCLIB](https://lrclib.net/) | With lyrics enabled and the full player open, the player sends the artist, title, album, and track duration to find lyrics. Turning lyrics off or closing the player cancels lookups. |
| GitHub | The app reads the latest public release information during a manual or automatic update check. |

Lyrics and automatic release checks are enabled by default. You can disable either in **Settings**. Visualization runs locally on the player’s audio stream.
