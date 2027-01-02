"""Local-only offline Winamp preview archives. Never place on an update feed."""
import argparse
from pathlib import Path
import platform
import shutil
import subprocess
import sys
import tarfile
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from stage import HERE, ROOT, assemble

BUILD = ROOT / "build"
NAME = "Winamp-Preview"


def preview_sources(app):
    # In both packages main.py, the demo and the assets share a directory.
    # Keep the test modules out of the normal stage and disable standalone
    # execution of the account-backed entry point in this copy.
    for name in ("winamp_demo.py", "check.py"):
        shutil.copy2(HERE / name, app)
    (app / "stage.py").write_text(
        "from pathlib import Path\nSTAGE = Path(__file__).resolve().parent\n")
    player = app / "main.py"
    code = player.read_text(encoding="utf-8")
    guard = 'if __name__ == "__main__":\n    sys.exit(main())'
    if not code.rstrip().endswith(guard):
        raise RuntimeError("Check the player entry point before creating a preview")
    player.write_text(code.rsplit(guard, 1)[0], encoding="utf-8")


def linux(work):
    if sys.platform != "linux" or platform.machine() != "x86_64":
        raise SystemExit("Use an x86-64 Linux build host")
    app = assemble(destination=work / "app")
    preview_sources(app)
    subprocess.run([
        sys.executable, "-m", "PyInstaller", "--name", NAME,
        "--distpath", str(work), "--workpath", str(work / "work"),
        "--specpath", str(work), "--add-data", f"{app / 'assets'}:assets",
        "--add-binary", f"{app / 'libwinamp_eq.so'}:.", str(app / "winamp_demo.py"),
    ], cwd=app, check=True)
    target = BUILD / f"{NAME}-Linux-x64.tar.gz"
    with tarfile.open(target, "w:gz", compresslevel=5) as archive:
        archive.add(work / NAME, arcname=NAME)
    return target


def windows(work):
    # Reuse the compact Windows runtime built by windows.py, without copying
    # its player launcher. Stage fresh QML and only bring over the EQ DLL.
    player = BUILD / "windows" / "Micro-Pandora"
    dll = player / "app" / "winamp_eq.dll"
    if not dll.is_file() or dll.stat().st_mtime < (HERE / "winamp_eq.c").stat().st_mtime:
        raise SystemExit("Build the Windows player first with portable/windows.py")
    folder = work / NAME
    app = assemble(destination=folder / "app", build_mac_media=False)
    preview_sources(app)
    shutil.copy2(dll, app)
    runtime = folder / "runtime"
    shutil.copytree(player / "runtime", runtime, ignore=shutil.ignore_patterns("__pycache__"))
    wheel, = (BUILD / "wheels").glob("pyside6_essentials-6.12.1-*-win_amd64.whl")
    with ZipFile(wheel) as archive:
        for file in ("PySide6/QtTest.pyd", "PySide6/Qt6Test.dll"):
            archive.extract(file, runtime)
    launcher = work / "preview.c"
    code = (HERE / "launcher.c").read_text(encoding="utf-8")
    if code.count("main.py") != 1:
        raise RuntimeError("Check the Windows launcher entry point")
    launcher.write_text(code.replace("main.py", "winamp_demo.py").replace("Micro-Pandora", NAME))
    subprocess.run([
        sys.executable, "-m", "ziglang", "cc", "-target", "x86_64-windows-gnu",
        "-municode", "-Wl,--subsystem,windows", "-Os", "-s", str(launcher),
        str(player.parent / "player.res"), "-o", str(folder / (NAME + ".exe")),
    ], cwd=work, check=True)
    # Keep the normal Windows backend by default. Give Wine and machines
    # where the default renderer stalls a per-process OpenGL alternative.
    (folder / "OpenGL Preview.cmd").write_text(
        '@echo off\nsetlocal\nset "QT_QUICK_BACKEND="\nset "QSG_RHI_BACKEND=opengl"\n'
        f'"%~dp0{NAME}.exe"\n', encoding="ascii", newline="\r\n")
    return Path(shutil.make_archive(str(BUILD / f"{NAME}-Windows-x64"), "zip", work, NAME))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("windows", "linux"))
    args = parser.parse_args()
    BUILD.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=BUILD) as directory:
        print((windows if args.target == "windows" else linux)(Path(directory)))
