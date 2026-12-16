"""Portable Windows updates. The replacement process needs no Qt or installed Python."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
from zipfile import ZipFile

ASSET = "Micro-Pandora-Windows-x64.zip"
EXE = "Micro-Pandora.exe"
PARTS = ("app", "runtime", EXE)
ROOT = Path(__file__).resolve().parent.parent


def prepare(cache, install=False):
    import release_update as releases

    release = releases.latest_release()
    version = release["tag_name"][1:]
    local = json.loads((ROOT / "app/assets/manifest.json").read_text("utf-8"))
    saved = cache / ASSET
    if releases.version_key(version) <= releases.version_key(local["version"]):
        saved.unlink(missing_ok=True)
        if install:
            raise ValueError("No newer Windows release is available.")
        return version
    asset = next((a for a in release["assets"] if a.get("name") == ASSET), {})
    url = f"https://github.com/micro23/Micro-Pandora/releases/download/v{version}/{ASSET}"
    if asset.get("browser_download_url") != url or not asset.get("digest"):
        raise ValueError("No verified Windows download is available yet. Try again later.")

    def verified(stream):
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
        stream.seek(0)
        return "sha256:" + digest == asset["digest"]

    cache.mkdir(parents=True, exist_ok=True)

    def use_cached():
        if not saved.is_file():
            return False
        with saved.open("rb") as stream:
            if not verified(stream):
                return False
            if install:
                with ZipFile(stream) as archive:
                    stage(archive, version, local["id"])
        return True

    if install and (not (ROOT / EXE).is_file() or Path(sys.executable).resolve().parent != ROOT / "runtime"):
        raise ValueError("Open the extracted Windows app to install updates.")
    if not use_cached():
        with tempfile.TemporaryDirectory(dir=cache) as temp:
            incoming = Path(temp) / ASSET
            releases.download_asset(release, ASSET, incoming)
            incoming.replace(saved)
        if install and not use_cached():
            raise ValueError("The downloaded update changed. Check for updates again.")
    return "Restarting Micro-Pandora…" if install else version


def unpack(archive, folder, version, identity):
    if sum(f.file_size for f in archive.infolist()) > 2 * 1024**3:
        raise ValueError("Windows package is too large.")
    for entry in archive.infolist():
        parts = entry.filename.rstrip("/").split("/")
        if (parts[0] != "Micro-Pandora" or (len(parts) > 1 and parts[1] not in PARTS)
                or any(not p or p.endswith((".", " ")) or "\\" in p or ":" in p for p in parts)):
            raise ValueError("Unexpected Windows archive path.")
    archive.extractall(folder)
    new = folder / "Micro-Pandora"
    info = json.loads((new / "app/assets/manifest.json").read_text("utf-8"))
    if (info.get("id") != identity or info.get("version") != version
            or not all((new / path).is_file() for path in (EXE, "runtime/pythonw.exe", "app/main.py"))):
        raise ValueError("Windows package does not match this release.")


def stage(archive, version, identity):
    # Keep all renames on the same volume. Never replace the entire user folder.
    work = Path(tempfile.mkdtemp(prefix=".mp-update-", dir=ROOT))
    try:
        unpack(archive, work, version, identity)
        runner = work / "runner"
        runner.mkdir()
        for file in (ROOT / "runtime").iterdir():
            if file.is_file():
                shutil.copyfile(file, runner / file.name)
        script = runner / "apply.py"
        shutil.copyfile(__file__, script)
        process = subprocess.Popen([runner / "pythonw.exe", "-B", script, str(os.getpid())],
                                   cwd=work, close_fds=True)
        for _ in range(200):
            if (work / "ready").exists():
                return
            if process.poll() is not None:
                break
            time.sleep(.05)
        process.kill()
        process.wait()
        raise ValueError("The Windows updater could not start. Try again.")
    except Exception:
        shutil.rmtree(work, ignore_errors=True)
        raise


def swap(root, work, launch):
    backup = work / "previous"
    backup.mkdir()
    previous, installed = [], []
    try:
        for name in PARTS:
            (root / name).rename(backup / name)
            previous.append(name)
        for name in PARTS:
            (work / "Micro-Pandora" / name).rename(root / name)
            installed.append(name)
        launch([root / EXE], cwd=root)
    except OSError:
        for name in reversed(installed):
            (root / name).rename(work / "Micro-Pandora" / name)
        for name in reversed(previous):
            (backup / name).rename(root / name)
        backup.rmdir()
        raise
    shutil.rmtree(backup, ignore_errors=True)


def apply(work, pid):
    import _winapi
    import ctypes
    try:
        handle = _winapi.OpenProcess(0x00100000, False, pid)  # SYNCHRONIZE
        (work / "ready").touch()
        if _winapi.WaitForSingleObject(handle, 60000) != 0:
            raise TimeoutError("Close Micro-Pandora and retry the update.")
        _winapi.CloseHandle(handle)
        # A scanner may briefly hold a DLL after the player has exited.
        for attempt in range(10):
            try:
                swap(work.parent, work, subprocess.Popen)
                break
            except PermissionError:
                if attempt == 9 or (work / "previous").exists():
                    raise
                time.sleep(.4)
    except OSError as error:
        ctypes.windll.user32.MessageBoxW(None, f"Could not update Micro-Pandora. {error}", "Micro-Pandora", 16)
    finally:
        (work / "finished").touch()


def cleanup():
    for work in ROOT.glob(".mp-update-*"):
        if ((work / "finished").is_file() and (work / "runner/apply.py").is_file()
                and not (work / "previous").exists()):
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    apply(ROOT, int(sys.argv[1]))
