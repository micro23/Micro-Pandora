#!/usr/bin/env python3
"""Create an offline public mirror candidate solely from a stable Micro-Pandora TV release.

Supply a GitHub REST release JSON, matching downloaded assets, and Android build-tools.
Stage in a NEW directory and review before exposing anything. No uploads or secrets.
"""
import argparse
import hashlib
import json
import re
import shutil
import subprocess
from pathlib import Path

from updates import REPO, TV_NAMES, TV_PACKAGE, TV_SIGNER, choose_mirror


def read_tool(exe, *args):
    return subprocess.check_output([str(exe), *args], text=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("release_json", "downloads", "new_stage", "build_tools"):
        parser.add_argument(name, type=Path)
    args = parser.parse_args()
    release = json.loads(args.release_json.read_text())
    tag = release["tag_name"]
    exact = re.fullmatch(r"tv-v([1-9][0-9]{0,2})\.([0-9]{1,2})\.([0-9]{1,2})", tag)
    if (not exact or release["draft"] is not False or release["prerelease"] is not False
            or release["html_url"] != f"https://github.com/{REPO}/releases/tag/{tag}"):
        raise ValueError("Not a stable official TV release")
    code = sum(a * b for a, b in zip(map(int, exact.groups()), (1000000, 10000, 100)))
    manifest = dict(schema=1, package=TV_PACKAGE, certificateSha256=TV_SIGNER,
                    versionCode=code, tag=tag, variants={})
    minimums = set()
    for abi, filename in TV_NAMES.items():
        matches = [a for a in release["assets"] if a["name"] == filename]
        if len(matches) != 1:
            raise ValueError(f"Missing or duplicated release asset for {abi}")
        asset = matches[0]
        path = args.downloads / filename
        if (asset["browser_download_url"] != f"https://github.com/{REPO}/releases/download/{tag}/{filename}"
                or path.is_symlink() or not path.is_file() or path.stat().st_size != asset["size"]):
            raise ValueError("Unexpected file source or size")
        digest = hashlib.sha256()
        with path.open("rb") as handle:
            for chunk in iter(lambda: handle.read(65536), b""):
                digest.update(chunk)
        digest = digest.hexdigest()
        if f"sha256:{digest}" != asset["digest"]:
            raise ValueError("APK differs from GitHub digest")
        badging = read_tool(args.build_tools / "aapt2", "dump", "badging", str(path))
        certificates = read_tool(args.build_tools / "apksigner", "verify", "--print-certs", str(path))
        if (not re.search(fr"^package: name='{re.escape(TV_PACKAGE)}' versionCode='{code}' ", badging, re.M)
                or re.findall(r"^native-code: (.+)$", badging, re.M) != [f"'{abi}'"]
                or re.findall(r"^Signer #[0-9]+ certificate SHA-256 digest: ([0-9a-f]+)$", certificates, re.M) != [TV_SIGNER]):
            raise ValueError("APK identity, build, ABI, or signer mismatch")
        sdk = re.findall(r"^minSdkVersion:'(\d+)'$", badging, re.M)
        if len(sdk) != 1:
            raise ValueError("Missing APK SDK requirement")
        minimums.add(int(sdk[0]))
        manifest["variants"][abi] = dict(filename=filename, size=asset["size"], sha256=digest)
    if len(minimums) != 1:
        raise ValueError("Inconsistent minimum SDK")
    manifest["minSdk"] = minimums.pop()
    for abi in TV_NAMES:
        assert choose_mirror(manifest, 0, manifest["minSdk"], abi)
    args.new_stage.mkdir(mode=0o700)
    files = args.new_stage / "releases" / tag
    files.mkdir(parents=True)
    for filename in TV_NAMES.values():
        shutil.copyfile(args.downloads / filename, files / filename)
    (args.new_stage / "latest.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    main()

