# Signed desktop update mirror

Publish every stable desktop release to both GitHub and the HTTPS mirror. The mirror serves macOS, Windows, Linux and Omarchy. A fresh signed manifest lets clients check for updates without using GitHub REST quota. The [TV service](managed-tv-updates.md) has its own feed.

## Host setup

Keep reviewed copies of `scripts/{desktop_mirror,desktop_freshness,check_release}.py` and `helpers/release-update` together with their relative paths intact. Use a private working directory on a Unix host with Python 3 and the updater's signature verifier. Keep the signing identity off the web server.

Serve only `latest.json` and `releases/<tag>/<filename>` from a dedicated public directory at the HTTPS origin in [the updater](../helpers/release-update). Allow GET and HEAD without redirects or directory listings. Preserve `Date` and `Last-Modified` and revalidate the manifest on every request. The publisher needs a writable private parent on the same filesystem for atomic replacement.

## Checklist for each desktop release

1. Complete the [desktop draft checks](../CONTRIBUTING.md#publish-a-release). Save the release REST response as `release.json` and all nine verified files in `assets/`. Check the version against the current desktop Latest and mirror. Verify that the exact tag in a full, public-only clone at `public.git` resolves to the tested 40-character commit. Omarchy receives the history reachable from this tag.
2. From the operator workspace, run the following with a new staging path. Review the displayed tag and commit, the asset list and the generated Git bundle.

   ```sh
   python3 scripts/desktop_mirror.py prepare release.json assets public.git stage
   ```

3. Verify the desktop feed identity in the encrypted recovery vault. Have the private signer sign the **exact bytes** of `stage/to-sign` with RSA-3072, PKCS#1 v1.5 and SHA-256. Return the raw binary signature as `feed.sig`. Keep the key and restore inputs outside Git. Seal the result using the public key pinned in the client.

   ```sh
   python3 scripts/desktop_mirror.py seal stage feed.sig
   ```

4. Transfer only `stage/latest.json` and the complete `stage/<tag>/` directory to private staging on the host. The directory contains the nine files plus the Git bundle. **Publishing makes the update available immediately**, even if GitHub still shows a draft. When ready, run the following on the host.

   ```sh
   python3 scripts/desktop_mirror.py publish stage public
   ```

5. Complete GitHub publication. Run the hourly check below once, then run `python3 helpers/release-update check` from the tagged checkout. Verify the expected version, each platform's download size and SHA-256, and the Omarchy bundle commit with GitHub unavailable to the test client. Repeat discovery with the mirror unavailable. Keep earlier downloads available for in-flight updates. Ship a higher version for corrections.

## Hourly verification and outages

Schedule this command on the mirror host at startup and hourly. Record its exit status and investigate failures.

```sh
python3 -B scripts/desktop_freshness.py public
```

The job checks the public GitHub Latest redirect and the signed digest of `SHA256SUMS` without spending REST quota. It verifies the signed manifest and every local file before refreshing the manifest timestamp. Use `--api` for a separate comparison against GitHub REST metadata. This job **does not publish new releases**.

If the check fails, leave the timestamp alone. After six hours clients consult GitHub again. During a GitHub outage, a valid older manifest can still upgrade a client behind the signed version. A client already on that version retries later. Downloads can retry the other host with the same pinned size and digest. If both hosts are unreachable, restore connectivity and rerun verification.
