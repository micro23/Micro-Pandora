#!/usr/bin/env python3
"""Apply verified Micro-Pandora upgrades to an explicit, private ADB device list."""
import argparse
import datetime as dt
import fcntl
import hashlib
import ipaddress
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "portable/tv"))
from stage_https_mirror import apk_sdk, check_file, read_tool
from updates import TV_NAMES, TV_SIGNER, TV_PACKAGE as PACKAGE, choose_mirror


def command(*args, timeout=20):
    result = subprocess.run(args, capture_output=True, text=True, timeout=timeout)
    if result.returncode:
        raise RuntimeError("command failed; check ADB authorization and connectivity")
    return result.stdout.strip()


def address(value):
    host, port = value.split(":")
    ip = ipaddress.IPv4Address(host)
    if not ip.is_private or ip.is_loopback or ip.is_link_local or port != "5555":
        raise ValueError("expected a private LAN ADB address on port 5555")
    return value


def find_tv(adb, target):
    endpoint = address(target["address"])
    # Never scan the LAN or authorize a new device. If DHCP changed, use
    # only transports this host already knows and match the hardware again.
    devices = command(adb, "devices", "-l")
    if not re.search(r"^" + re.escape(endpoint) + r"\s+device\s", devices, re.M):
        try:
            command(adb, "connect", endpoint, timeout=8)
        except (RuntimeError, subprocess.TimeoutExpired):
            pass
        devices = command(adb, "devices", "-l")
    rows = re.findall(r"^([\d.]+:5555)\s+device\s+.*?transport_id:(\d+)", devices, re.M)
    for host, transport in sorted(rows, key=lambda pair: pair[0] != endpoint):
        run = Device(adb, transport)
        try:
            if run.matches(target):
                return run
        except (RuntimeError, subprocess.TimeoutExpired):
            continue
    raise RuntimeError("offline, unauthorized or hardware mismatch")


class Device:
    def __init__(self, adb, transport):
        self.prefix = [adb, "-t", transport]

    def shell(self, *args):
        return command(*self.prefix, "shell", *args)

    def matches(self, target):
        return (self.shell("getprop", "ro.serialno") == target["serial"]
                and self.shell("getprop", "ro.product.model") == target["model"])

    def inventory(self):
        paths = self.shell("pm", "path", PACKAGE).splitlines()
        if len(paths) != 1 or not re.fullmatch(r"package:/data/app/[-A-Za-z0-9_=./+~]+/base\.apk", paths[0]):
            raise ValueError("requires an existing standalone installation")
        package = self.shell("dumpsys", "package", PACKAGE)
        codes = re.findall(r"^\s*versionCode=(\d+)\b", package, re.M)
        abis = re.findall(r"^\s*primaryCpuAbi=(\S+)", package, re.M)
        if len(codes) != 1 or len(abis) != 1 or abis[0] not in TV_NAMES:
            raise ValueError("unsupported package or CPU")
        sdk = int(self.shell("getprop", "ro.build.version.sdk"))
        return int(codes[0]), abis[0], sdk, paths[0][8:]

    def idle(self):
        # Nougat's toolbox ps lists all processes by default and rejects -A.
        # Never mistake an error or an empty/truncated listing for an idle TV.
        legacy = int(self.shell("getprop", "ro.build.version.sdk")) < 26
        processes = self.shell("ps") if legacy else self.shell("ps", "-A")
        if (not re.match(r"USER\s+PID\s+PPID\b", processes)
                or not re.search(r"^root\s+1\s+0\s+", processes, re.M)):
            raise ValueError("cannot verify running apps")
        rows = [line.split() for line in processes.splitlines()
                if re.search(r"\s" + re.escape(PACKAGE) + r"(?::\S+)?\s*$", line)]
        if not rows:
            return True
        # Android retains stopped activities in memory. Only allow a single
        # main process explicitly classified as cached by ActivityManager.
        # A playing service, another process or an unfamiliar state defers.
        if len(rows) != 1 or rows[0][-1] != PACKAGE or not rows[0][1].isdigit():
            return False
        pid = rows[0][1]
        details = self.shell("dumpsys", "activity", "processes")
        matches = [line for line in details.splitlines()
                   if re.search(r"\bProc\s+#.*\b" + pid + ":" + re.escape(PACKAGE) + r"/", line)]
        return (len(matches) == 1 and bool(re.search(r":\s+cch\s", matches[0]))
                and matches[0].rstrip().endswith(("(cch-act)", "(cch-empty)")))

    def installed_digest(self, path):
        if int(self.shell("getprop", "ro.build.version.sdk")) < 26:
            # Older Fire OS has neither sha256sum nor a toybox equivalent.
            with tempfile.TemporaryDirectory() as tmp:
                apk = Path(tmp) / "installed.apk"
                command(*self.prefix, "pull", path, str(apk), timeout=100)
                return hashlib.sha256(apk.read_bytes()).hexdigest()
        result = self.shell("sha256sum", path)
        match = re.fullmatch(r"([0-9a-f]{64})\s+" + re.escape(path), result)
        if not match:
            raise ValueError("cannot verify installed file")
        return match.group(1)

    def verify_installed(self, path, tools):
        with tempfile.TemporaryDirectory() as tmp:
            apk = Path(tmp) / "base.apk"
            command(*self.prefix, "pull", path, str(apk), timeout=100)
            actual = read_tool(tools / "apksigner", "verify", "--print-certs", str(apk))
            certs = re.findall(r"^Signer #\d+ certificate SHA-256 digest: ([0-9a-f]+)$", actual, re.M)
            pkg = read_tool(tools / "aapt2", "dump", "badging", str(apk))
            if certs != [TV_SIGNER] or not pkg.startswith(f"package: name='{PACKAGE}' "):
                raise ValueError("installed app has a different package or certificate")

    def install(self, apk):
        result = command(*self.prefix, "install", "-r", str(apk), timeout=150)
        if "Success" not in result.splitlines():
            raise RuntimeError("Android did not confirm the upgrade")


def candidates(root, tools):
    manifest = json.loads((root / "latest.json").read_text())
    ready = {}
    for abi, name in TV_NAMES.items():
        version, _, size, digest = choose_mirror(manifest, 0, 100, abi)
        file = root / "releases" / manifest["tag"] / name
        if file.resolve() != file or not root.is_absolute():
            raise ValueError("expected a real private mirror path")
        check_file(file, {"size": size, "digest": "sha256:" + digest})
        minimum = apk_sdk(file, tools, manifest["tag"], version, [abi])
        if minimum != manifest["minSdk"]:
            raise ValueError("APK SDK differs from manifest")
        ready[abi] = file, version, digest, minimum
    return ready


def update(device, target, ready, tools, apply=False, audit=False):
    if not device.matches(target):
        raise ValueError("unexpected TV")
    current, abi, sdk, path = inventory = device.inventory()
    file, version, digest, minimum = ready[abi]
    if sdk < minimum:
        raise ValueError("Android version too old for this update")
    if current > version:
        return f"newer build {current} already installed"
    if current == version:
        if audit and device.installed_digest(path) != digest:
            # Existing universal installations need not match the split bytes.
            device.verify_installed(path, tools)
            return f"current {current}, alternate signed artifact"
        return f"current {current}" + (", exact APK verified" if audit else "")
    if not device.idle():
        return f"deferred {current}, player running"
    device.verify_installed(path, tools)
    if not apply:
        return f"verified {current} -> {version}, audit only"
    # Recheck the transport, previous install and player immediately before
    # replacing it. Never clear data, permit downgrades or grant permissions.
    if not device.matches(target) or device.inventory() != inventory:
        raise ValueError("device or installed app changed")
    if hashlib.sha256(file.read_bytes()).hexdigest() != digest:
        raise ValueError("candidate changed")
    if not device.idle():
        return f"deferred {current}, player started"
    device.install(file)
    if not device.matches(target):
        raise ValueError("device changed during install")
    new, cpu, _, installed = device.inventory()
    if (new, cpu) != (version, abi) or device.installed_digest(installed) != digest:
        raise ValueError("installed version, CPU or APK verification failed")
    return f"upgraded {current} -> {new}, exact APK verified"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("config", type=Path)
    parser.add_argument("--apply", action="store_true", help="permit verified in-place upgrades")
    parser.add_argument("--audit", action="store_true", help="also verify already-current installed APKs")
    parser.add_argument("--only", help="single configured device label")
    args = parser.parse_args()
    folder = args.config.parent
    with (folder / "fleet.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        if (folder / "PAUSE").exists():
            print("TV installation paused")
            return
        cfg = json.loads(args.config.read_text())
        tools = Path(cfg["tools"])
        ready = candidates(Path(cfg["mirror"]), tools)
        targets = cfg["devices"]
        if args.only:
            targets = {args.only: targets[args.only]}
        failures = 0
        for name, target in targets.items():
            if target.get("enabled") is not True:
                continue
            try:
                if not target["serial"] or not target["model"]:
                    raise ValueError("missing serial or model")
                device = find_tv(cfg["adb"], target)
                status = update(device, target, ready, tools, args.apply, args.audit)
            except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
                failures += 1
                status = str(error) if isinstance(error, (ValueError, RuntimeError)) else type(error).__name__
            print(dt.datetime.now().astimezone().isoformat(timespec="seconds"), name, status, flush=True)
        if failures:
            raise SystemExit(1)


if __name__ == "__main__":
    main()
