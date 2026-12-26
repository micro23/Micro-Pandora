#!/usr/bin/env python3
"""Build and publish an independently signed Micro-Pandora desktop update feed."""
import argparse
import base64
import fcntl
import hashlib
import json
import os
import re
from pathlib import Path
import runpy
import shutil
import subprocess
import tempfile

from check_release import check, version, RELEASES

CLIENT = runpy.run_path(str(Path(__file__).resolve().parents[1] / "helpers/release-update"))


def digest(path):
    if path.is_symlink() or not path.is_file():
        raise ValueError("Expected a regular release file")
    sha = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            sha.update(block)
    return "sha256:" + sha.hexdigest()


def verify_files(directory, release):
    if directory.is_symlink() or not directory.is_dir():
        raise ValueError("Invalid local release directory")
    rows = release["assets"] + [release["bundle"]]
    if {row["name"] for row in rows} != {p.name for p in directory.iterdir()}:
        raise ValueError("Unexpected or missing release file")
    for row in rows:
        local = directory / row["name"]
        if local.stat().st_size != row["size"] or digest(local) != row["digest"]:
            raise ValueError("File differs from manifest: " + row["name"])


def prepare(metadata, assets, repo, stage):
    meta = json.loads(metadata.read_text())
    tag, sha = meta["tag_name"], meta["target_commitish"]
    version(tag)
    if len(meta["assets"]) != 9 or not re.fullmatch("[0-9a-f]{40}", sha):
        raise ValueError("Expected complete release from an exact commit")

    def git(*args):
        return subprocess.check_output(["git", "-C", str(repo), *args]).decode().strip()

    ref = "refs/tags/" + tag
    if git("rev-parse", "--is-shallow-repository") != "false" or git("rev-parse", ref + "^{commit}") != sha:
        raise ValueError("Use the complete public history and the matching tag")
    if json.loads(git("show", sha + ":manifest.json"))["version"] != tag[1:]:
        raise ValueError("Release version differs from tag")
    # A draft allows staging before publication. A direct, offline release
    # uses the same verified asset list and checksums as a published one.
    check(meta, tag, sha, assets, previous="v0.0.0" if meta["draft"] else None)
    release = dict(schema=1, tag_name=tag, target_commitish=sha, draft=False,
                   prerelease=False, published_at=meta.get("published_at") or meta["created_at"], assets=[])
    stage.mkdir(mode=0o700)
    folder = stage / tag
    folder.mkdir()
    for row in sorted(meta["assets"], key=lambda item: item["name"]):
        name = row["name"]
        item = {key: row[key] for key in ("name", "state", "size", "digest")}
        item["browser_download_url"] = f"{RELEASES}/download/{tag}/{name}"
        release["assets"].append(item)
        shutil.copyfile(assets / name, folder / name)
    bundle = folder / CLIENT["PLUGIN_BUNDLE"]
    git("bundle", "create", str(bundle.resolve()), ref)
    release["bundle"] = dict(name=bundle.name, size=bundle.stat().st_size, digest=digest(bundle))
    verify_files(folder, release)
    body = json.dumps(release, sort_keys=True, separators=(",", ":")).encode()
    (stage / "to-sign").write_bytes(CLIENT["FEED_CONTEXT"] + body)
    print(f"Verified {tag} at {sha}. Sign only the reviewed to-sign file.")


def seal(stage, signature):
    contents = (stage / "to-sign").read_bytes()
    if not contents.startswith(CLIENT["FEED_CONTEXT"]):
        raise ValueError("Wrong update channel")
    body = contents[len(CLIENT["FEED_CONTEXT"]):]
    envelope = json.dumps({"payload": base64.b64encode(body).decode(),
                           "signature": base64.b64encode(signature.read_bytes()).decode()}).encode()
    release = CLIENT["verified_mirror"](envelope)
    verify_files(stage / release["tag_name"], release)
    (stage / "latest.json").write_bytes(envelope)
    print("Signature and local files verified for", release["tag_name"])


def publish(stage, root):
    # Neither private staging files nor unswitched data are exposed as latest.
    root.mkdir(mode=0o700, exist_ok=True)
    fd = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        latest = root / "latest.json"
        releases = root / "releases"
        if latest.is_symlink() or releases.is_symlink():
            raise ValueError("Unexpected mirror link")
        releases.mkdir(exist_ok=True)
        data = (stage / "latest.json").read_bytes()
        release = CLIENT["verified_mirror"](data)
        tag = release["tag_name"]
        if latest.exists():
            old = CLIENT["verified_mirror"](latest.read_bytes())
            if version(old["tag_name"]) > version(tag) or (old["tag_name"] == tag and old != release):
                raise ValueError("Cannot downgrade or replace published bytes")
        final = releases / tag
        if final.is_symlink():
            raise ValueError("Unexpected release directory link")
        with tempfile.TemporaryDirectory(dir=root.parent) as tmp:
            temp = Path(tmp)
            if not final.exists():
                verify_files(stage / tag, release)
                shutil.copytree(stage / tag, temp / tag, symlinks=True)
                verify_files(temp / tag, release)
                (temp / tag).rename(final)
            verify_files(final, release)
            (temp / "latest.json").write_bytes(data)
            (temp / "latest.json").replace(latest)
        print("Published signed desktop release", tag)
    finally:
        os.close(fd)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(required=True)
    for fn, fields in ((prepare, "metadata assets repo stage"), (seal, "stage signature"),
                       (publish, "stage root")):
        args = modes.add_parser(fn.__name__)
        for field in fields.split():
            args.add_argument(field, type=Path)
        args.set_defaults(fn=fn)
    values = vars(parser.parse_args())
    fn = values.pop("fn")
    fn(**values)


if __name__ == "__main__":
    main()
