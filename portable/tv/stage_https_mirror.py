#!/usr/bin/env python3
"""Validate published TV APKs and stage an offline HTTPS mirror candidate."""
import argparse
import hashlib
import json
import re
import shutil
import subprocess
from pathlib import Path

from updates import ASSET, MAX_SIZE, REPO, TV_NAMES, TV_PACKAGE, TV_SIGNER, choose_mirror

TV_TAG = re.compile(r"tv-v([1-9][0-9]{0,2})\.(0|[1-9][0-9]?)\.(0|[1-9][0-9]?)")
GITHUB = f"https://github.com/{REPO}/releases"


def read_tool(exe, *args):
    return subprocess.check_output([str(exe), *args], text=True, timeout=90)


def release_code(release):
    tag = release["tag_name"]
    exact = TV_TAG.fullmatch(tag)
    if (not exact or release["draft"] is not False or release["prerelease"] is not False
            or not release.get("published_at") or release["html_url"] != f"{GITHUB}/tag/{tag}"):
        raise ValueError("Not a stable official TV release")
    return sum(a * b for a, b in zip(map(int, exact.groups()), (1000000, 10000, 100)))


def asset_info(release, name):
    matches = [a for a in release["assets"] if a["name"] == name]
    if len(matches) != 1:
        raise ValueError(f"Missing or duplicated release asset: {name}")
    asset = matches[0]
    if (asset.get("state") != "uploaded" or type(asset.get("size")) is not int
            or not 0 < asset["size"] <= (4096 if name == "SHA256SUMS" else MAX_SIZE)
            or not re.fullmatch(r"sha256:[0-9a-f]{64}", asset.get("digest") or "")
            or asset["browser_download_url"] != f"{GITHUB}/download/{release['tag_name']}/{name}"):
        raise ValueError(f"Unexpected release asset metadata: {name}")
    return asset


def check_file(path, asset):
    if path.is_symlink() or not path.is_file() or path.stat().st_size != asset["size"]:
        raise ValueError(f"Unexpected file or size: {path.name}")
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(65536), b""):
            digest.update(chunk)
    if f"sha256:{digest.hexdigest()}" != asset["digest"]:
        raise ValueError(f"File differs from GitHub digest: {path.name}")


def apk_sdk(path, tools, tag, code, abis):
    certificates = read_tool(tools / "apksigner", "verify", "--print-certs", str(path))
    signers = re.findall(r"^Signer #[0-9]+ certificate SHA-256 digest: ([0-9a-f]+)$", certificates, re.M)
    if signers != [TV_SIGNER]:
        raise ValueError(f"TV release signer mismatch: {path.name}")
    badging = read_tool(tools / "aapt2", "dump", "badging", str(path))
    package = f"package: name='{TV_PACKAGE}' versionCode='{code}' versionName='{tag[4:]}-tv'"
    native = re.findall(r"^native-code: (.+)$", badging, re.M)
    sdk = re.findall(r"^(?:minSdkVersion|sdkVersion):'(\d+)'$", badging, re.M)
    if (not badging.startswith(package) or len(native) != 1
            or sorted(native[0].split()) != sorted(f"'{abi}'" for abi in abis)
            or len(sdk) != 1):
        raise ValueError(f"APK package, version, ABI or SDK mismatch: {path.name}")
    return int(sdk[0])


def stage(release, downloads, new_stage, tools, *, universal=False):
    code = release_code(release)
    tag = release["tag_name"]
    manifest = dict(schema=1, package=TV_PACKAGE, certificateSha256=TV_SIGNER,
                    versionCode=code, tag=tag, variants={})
    minimums = set()
    if universal:
        check_file(downloads / ASSET, asset_info(release, ASSET))
        minimums.add(apk_sdk(downloads / ASSET, tools, tag, code, TV_NAMES))
    for abi, filename in TV_NAMES.items():
        asset = asset_info(release, filename)
        path = downloads / filename
        check_file(path, asset)
        minimums.add(apk_sdk(path, tools, tag, code, [abi]))
        manifest["variants"][abi] = dict(filename=filename, size=asset["size"], sha256=asset["digest"][7:])
    if len(minimums) != 1:
        raise ValueError("Inconsistent minimum SDK")
    manifest["minSdk"] = minimums.pop()
    for abi in TV_NAMES:
        if not choose_mirror(manifest, 0, 24, abi):
            raise ValueError("TV update must still support both ARM variants on API 24")
    new_stage.mkdir(mode=0o700)
    files = new_stage / "releases" / tag
    files.parent.mkdir(mode=0o700)
    files.mkdir(mode=0o700)
    for filename in TV_NAMES.values():
        shutil.copyfile(downloads / filename, files / filename)
        check_file(files / filename, asset_info(release, filename))
        (files / filename).chmod(0o644)
    latest = new_stage / "latest.json"
    latest.write_text(json.dumps(manifest, indent=2) + "\n")
    latest.chmod(0o644)
    return manifest


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("release_json", "downloads", "new_stage", "build_tools"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    release = json.loads(args.release_json.read_text())
    stage(release, args.downloads, args.new_stage, args.build_tools)


if __name__ == "__main__":
    main()
