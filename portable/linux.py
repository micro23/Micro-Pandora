"""Build a native Linux x86-64 desktop archive, with the Linux Qt runtime."""
import platform
import subprocess
import sys
import tarfile

from stage import HERE, ROOT, assemble, linux_eq


def build():
    if sys.platform != "linux" or platform.machine() != "x86_64":
        raise SystemExit("Build this archive on a Linux x86-64 host.")
    source = assemble(build_mac_media=False)
    linux_eq(source)
    dist = ROOT / "dist"
    work = ROOT / "build" / "linux"
    subprocess.run(
        [sys.executable, "-m", "PyInstaller", "--noconfirm", "--name", "Micro-Pandora",
         "--distpath", str(dist), "--workpath", str(work / "work"),
         "--specpath", str(work), "--add-data", f"{source / 'assets'}:assets",
         "--add-binary", f"{source / 'libwinamp_eq.so'}:.", str(source / "main.py")],
        cwd=ROOT, check=True,
    )
    folder = dist / "Micro-Pandora"
    with tarfile.open(dist / "Micro-Pandora-Linux-x64.tar.gz", "w:gz", compresslevel=6) as archive:
        archive.add(folder, arcname=folder.name)


if __name__ == "__main__":
    build()
