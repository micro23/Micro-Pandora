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

LAUNCHER = os.environ.get("MICRO_PANDORA_LAUNCHER")
ASSET = "Micro-Pandora-Windows-x64.exe" if LAUNCHER else "Micro-Pandora-Windows-x64.zip"
EXE = "Micro-Pandora.exe"
PARTS = ("app", "runtime", EXE)
ROOT = Path(__file__).resolve().parent.parent


def prepare(cache, release, *, install=False):
    import release_update as releases

    version = release["tag_name"][1:]
    local = json.loads((ROOT / "app/assets/manifest.json").read_text("utf-8"))
    saved = cache / ASSET
    if releases.version_key(version) <= releases.version_key(local["version"]):
        saved.unlink(missing_ok=True)
        if install:
            raise ValueError("No newer Windows release is available.")
        return version
    asset = releases.release_asset(release, ASSET)
    if not asset:
        raise ValueError("No verified Windows download is available yet. Try again later.")

    def verified(stream):
        digest = hashlib.file_digest(stream, "sha256").hexdigest()
        stream.seek(0)
        return "sha256:" + digest == asset["digest"]

    cache.mkdir(parents=True, exist_ok=True)

    def use_cached():
        if not saved.is_file() or saved.stat().st_size != asset["size"]:
            return False
        with saved.open("rb") as stream:
            if not verified(stream):
                return False
            if install:
                if LAUNCHER:
                    replace_single(stream, version, local["id"], Path(LAUNCHER))
                else:
                    with ZipFile(stream) as archive:
                        stage(archive, version, local["id"])
        return True

    if install and not LAUNCHER and (not (ROOT / EXE).is_file() or Path(sys.executable).resolve().parent != ROOT / "runtime"):
        raise ValueError("Open the extracted Windows app to install updates.")
    if not use_cached():
        with tempfile.TemporaryDirectory(dir=cache) as temp:
            incoming = Path(temp) / ASSET
            releases.download_asset(release, ASSET, incoming)
            incoming.replace(saved)
        if install and not use_cached():
            raise ValueError("The downloaded update changed. Check for updates again.")
    return "Restarting Micro-Pandora…" if install else version


def launch_checked(launch, command, cwd, work, *, detached=False):
    # The single-file launcher hands off to pythonw and exits successfully
    # before the player exists. Wait for the actual Qt event loop.
    marker = work / "player-ready"
    marker.unlink(missing_ok=True)
    process = launch(command, cwd=cwd, close_fds=True,
                     env={**os.environ, "MICRO_PANDORA_UPDATE_READY": str(marker)})
    for attempt in range(301):
        ready = marker.is_file()
        code = process.poll()
        # A crash can leave a fresh marker behind. Only the one-file
        # bootstrapper may exit cleanly before the player is ready.
        if code is not None and (not detached or code != 0):
            break
        if ready:
            return
        if attempt < 300:
            time.sleep(.1)
    if not detached and process.poll() is None:
        # Only the child started directly by this updater may hold the new DLLs.
        process.terminate()
        process.wait()
    raise OSError("The new player did not finish starting.")


def replace_single(stream, version, identity, target):
    # The native launcher exits as soon as the independent Python process starts.
    # Only replace the executable whose digest identifies our running package.
    with target.open("rb") as current:
        if len(ROOT.name) == 64:
            package = current.read()
            matches = (package[-64:] == ROOT.name.encode("ascii")
                       and hashlib.sha256(memoryview(package)[:-64]).hexdigest() == ROOT.name)
        else:
            matches = hashlib.file_digest(current, "sha256").hexdigest()[:24] == ROOT.name
        if not matches:
            raise ValueError("The launcher has changed. Reopen it before updating.")
    with ZipFile(stream) as archive:
        info = json.loads(archive.read("app/assets/manifest.json"))
        if (info.get("id") != identity or info.get("version") != version
                or "runtime/pythonw.exe" not in archive.namelist() or "app/main.py" not in archive.namelist()):
            raise ValueError("Windows executable does not match this release.")
    stream.seek(0)
    work = Path(tempfile.mkdtemp(prefix=".mp-update-", dir=target.parent))
    keep_backup = False
    try:
        new = work / "new.exe"
        old = work / "old.exe"
        with new.open("wb") as output:
            shutil.copyfileobj(stream, output)
        shutil.copyfile(target, old)
        new.replace(target)
        try:
            launch_checked(subprocess.Popen, [target], target.parent, work, detached=True)
        except OSError:
            # A scanner or a still-running launcher can lock the new file.
            # Never clean up the only good executable if rollback also fails.
            keep_backup = True
            try:
                old.replace(target)
            except OSError as error:
                raise OSError(f"Close the player to restore the previous version from {old}") from error
            keep_backup = False
            raise
    finally:
        if not keep_backup:
            shutil.rmtree(work, ignore_errors=True)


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
        # Match launcher.c and retain a handle to the real process for rollback.
        launch_checked(launch, [root / "runtime/pythonw.exe", "-B", root / "app/main.py"], root, work)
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
    if LAUNCHER:
        # Only retire packages marked by our launcher, never adjacent user files.
        import re
        base = Path(os.environ["LOCALAPPDATA"]) / "micro23/Micro-Pandora/Packages"
        if ROOT.parent != base.resolve():
            return
        for folder in base.iterdir():
            if (folder != ROOT and re.fullmatch("(?:[0-9a-f]{24}|[0-9a-f]{64})", folder.name)
                    and not folder.is_symlink() and not folder.is_junction()
                    and (folder / "app/assets/manifest.json").is_file()
                    and (folder / "runtime/pythonw.exe").is_file()
                    and time.time() - folder.stat().st_mtime > 7 * 86400):
                shutil.rmtree(folder, ignore_errors=True)
        return
    for work in ROOT.glob(".mp-update-*"):
        if ((work / "finished").is_file() and (work / "runner/apply.py").is_file()
                and not (work / "previous").exists()):
            shutil.rmtree(work, ignore_errors=True)


if __name__ == "__main__":
    apply(ROOT, int(sys.argv[1]))
