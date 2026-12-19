# Personal Music Sources on desktop
In the standalone Micro-Pandora desktop player's settings, open **Music Sources…**. Choose a
music folder (including a mounted USB drive), pick individual music files, or add a direct HTTPS
audio link or standard UTF-8 .m3u playlist. Select the resulting item under Stations to start
playback. Love a track to add it to **Music Favorites**; select Pandora in Music Sources to return
to your original library and account. The app does not copy the files or upload their details.
A removed USB drive becomes playable again when mounted on its original path. Embedded track
metadata and cover art are used when available; available formats depend on Qt's system codecs.

Online playlists can reference supported audio files on their own HTTPS origin (not HLS live
streams or cross-server links). The desktop app does not connect to authenticated third-party
music services or synchronize source lists or favorites between computers. Personal sources are
supported by the standalone desktop runtime (macOS, Windows, Linux), not the separately hosted
Omarchy shell plugin or mobile app.

Developers: run portable/stage.py and portable/check_music_sources.py in the same Qt environment.
The regression uses test music and never connects to an actual account.
