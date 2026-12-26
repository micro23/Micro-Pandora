#!/usr/bin/env python3
"""Run an isolated TV release check and an idle upgrade pass on a trusted host."""
from datetime import datetime
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
MIRROR_SYNC = HERE.parent / "portable/tv/sync_https_mirror.py"


def run(config):
    settings = json.loads(config.read_text())
    directory = config.parent
    if (directory / "PAUSE").exists():
        print("Service paused")
        return 0
    # Only the mirror verifier can authorize a cached feed during an outage.
    # A failed check or timeout never falls through to the installer.
    for script, args, timeout in (
        (MIRROR_SYNC, [settings["mirror"], settings["tools"], "--managed"], 600),
        (HERE / "tv_fleet.py", [config, "--apply"], 1200),
    ):
        try:
            result = subprocess.run([sys.executable, "-B", script, *args],
                                    text=True, capture_output=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            print(script.name, "timed out")
            return 1
        print(result.stdout.strip())
        if result.returncode:
            print(script.name, "failed", result.returncode)
            if result.stderr:
                print(result.stderr.strip().splitlines()[-1][:300])
            return 1
    return 0


def main():
    os.umask(0o077)
    config = Path(sys.argv[1]).resolve()
    history = config.parent / "history.log"
    if history.exists() and history.stat().st_size > 512 * 1024:
        history.replace(config.parent / "previous.log")
    with tempfile.NamedTemporaryFile("w", dir=config.parent, delete=False) as log:
        sys.stdout = log
        print("Checking", datetime.now().astimezone().isoformat(timespec="seconds"))
        try:
            status = run(config)
        except (OSError, ValueError, KeyError) as error:
            print("Check failed", type(error).__name__)
            status = 1
        finally:
            sys.stdout = sys.__stdout__
    current = config.parent / "status.log"
    Path(log.name).replace(current)
    with history.open("a") as archive:
        archive.write(current.read_text())
    return status


if __name__ == "__main__":
    raise SystemExit(main())
