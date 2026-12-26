# Managed TV updates

This optional service runs on a trusted, signed-in Mac on the same private network as your TVs. It maintains an existing HTTPS mirror and installs a newer stable TV release in place when the player has exited or Android confirms its only process is cached and inactive. It leaves playback alone. The app also checks for updates independently and the TV may ask for approval when installing from the app.

## Setup

1. Prepare the [TV mirror](../portable/tv/README.md) and Android SDK platform-tools and build-tools with a compatible JDK. Use a private network, authorize the host individually on each TV and never expose ADB publicly. The service needs no GitHub login or signing keys.
2. Copy `scripts/tv_service.py`, `scripts/tv_fleet.py` and `portable/tv/{updates,stage_https_mirror,sync_https_mirror}.py` into a private directory preserving their relative paths. Run a reviewed copy outside the checkout. Only the mirror belongs under the web server root.
3. In the private directory create `devices.json` readable only by the operator. Set `adb` to the absolute executable path, `tools` to the build-tools directory, `mirror` to the absolute public mirror directory and `devices` to an object keyed by a short local label. Each entry requires `address` (private IPv4 and port 5555), `serial` (ro.serialno), `model` (ro.product.model) and an explicit boolean `enabled`. Verify these on the actual TV. Keep inventory and logs out of Git and the web root.
4. Run `python3 portable/tv/sync_https_mirror.py /path/to/mirror /path/to/build-tools --dry-run` and `python3 scripts/tv_fleet.py devices.json --audit`. Confirm the device list, installed versions and identities. Use `--only LABEL` for a single TV. The fleet command requires `--apply` to install.
5. Schedule `python3 -B /absolute/path/scripts/tv_service.py /absolute/path/devices.json` with a launch agent at login and every 900 seconds. Set JAVA_HOME and PATH explicitly. This command publishes verified mirror updates and applies upgrades to enabled TVs. For a first rollout enable one TV, verify its installed APK, then enable the rest.

## Monitoring and recovery

Check `status.log` for the last completed check and `history.log` for previous checks. A missing or stale timestamp means the host, network or schedule needs attention. A file named `PAUSE` beside the inventory stops the next run. Remove it to resume. On older Fire OS the host pulls the installed APK into temporary storage and computes SHA-256 locally. Offline TVs and active players wait for a later pass. If a TV changes address and has no matching authorized transport, verify its identity before updating its address. Do not work around a signer or model mismatch by deleting the installed app.

The mirror validates the stable TV channel, APKs and checksums before replacing the manifest. The installer checks hardware, package, signer, ABI, Android version and upgrade direction, then checks the installed version and exact APK digest. It cannot install a missing app, perform downgrades, grant permissions or enroll new devices. Re-run the audit after changing the service or its environment.
