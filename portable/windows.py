"""Build a portable Windows x64 distribution, including CPython and Qt."""
import hashlib
from io import BytesIO
import shutil
import struct
import subprocess
import sys
from urllib.request import urlretrieve
from zipfile import ZIP_DEFLATED, ZIP_STORED, ZipFile

from PIL import Image

from compact import windows_runtime
from stage import ROOT, HERE, assemble


def package_compression(path):
    # Large player textures are compressed already. Let the Windows launcher
    # copy them directly instead of inflating another layer on first launch.
    if path.suffix.lower() in {".jpg", ".jpeg", ".png", ".webp"} and path.stat().st_size >= 96 * 1024:
        return ZIP_STORED
    return ZIP_DEFLATED


def icon_resource(image, resource):
    """Wrap the ICO directory and its images in a Win32 .res for the cross linker."""
    stream = BytesIO()
    with Image.open(image) as logo:
        logo.save(stream, format="ICO")
    ico = stream.getvalue()

    def entry(kind, index, payload):
        header = struct.pack("<IIHHHHIHHII", len(payload), 32, 0xffff, kind, 0xffff,
                             index, 0, 0x30 if kind else 0, 0, 0, 0)
        return header + payload + bytes(-len(payload) % 4)

    data = bytearray(entry(0, 0, b""))
    group = bytearray(ico[:6])
    for i in range(int.from_bytes(ico[4:6], "little")):
        start = 6 + i * 16
        length, offset = struct.unpack_from("<II", ico, start + 8)
        data.extend(entry(3, i + 1, ico[offset:offset + length]))  # RT_ICON
        group.extend(ico[start:start + 12] + struct.pack("<H", i + 1))
    data.extend(entry(14, 1, group))  # RT_GROUP_ICON
    resource.write_bytes(data)


def build():
    source = assemble(build_mac_media=False, destination=ROOT / "build" / "windows-stage")
    wheels = ROOT / "build" / "wheels"
    wheels.mkdir(exist_ok=True)
    python = wheels / "python-3.13.9-embed-amd64.zip"
    if not python.exists():
        urlretrieve("https://www.python.org/ftp/python/3.13.9/" + python.name, python)
    subprocess.run([sys.executable, "-m", "pip", "download", "--only-binary=:all:", "--platform",
                    "win_amd64", "--python-version", "3.13", "--dest", str(wheels),
                    "PySide6_Addons==6.12.1", "tinytag==2.3.4"], check=True)
    folder = ROOT / "build" / "windows" / "Micro-Pandora"
    if folder.exists():
        shutil.rmtree(folder)
    runtime = folder / "runtime"
    shutil.copytree(source, folder / "app", ignore=shutil.ignore_patterns("__pycache__", "*.dylib"))
    subprocess.run([sys.executable, "-m", "ziglang", "cc", "-target", "x86_64-windows-gnu",
                    "-O2", "-shared", str(ROOT / "portable" / "winamp_eq.c"),
                    "-o", str(folder / "app" / "winamp_eq.dll")], check=True)
    # Zig also writes linker and debug files beside the DLL. Neither belongs
    # in the standalone app or the two Windows distribution formats.
    for extra in ("winamp_eq.lib", "winamp_eq.pdb"):
        (folder / "app" / extra).unlink(missing_ok=True)
    with ZipFile(python) as archive:
        archive.extractall(runtime)
    for package in ("pyside6_addons", "pyside6_essentials", "shiboken6"):
        wheel, = wheels.glob(f"{package}-6.12.1-*-win_amd64.whl")
        with ZipFile(wheel) as archive:
            archive.extractall(runtime)
    with ZipFile(wheels / "tinytag-2.3.4-py3-none-any.whl") as archive:
        archive.extractall(runtime)
    (runtime / "python313._pth").write_text("python313.zip\n.\n../app\nimport site\n")
    windows_runtime(runtime)
    resource = folder.parent / "player.res"
    icon_resource(source / "assets" / "micro-pandora.png", resource)
    subprocess.run([sys.executable, "-m", "ziglang", "cc", "-target", "x86_64-windows-gnu",
                    "-municode", "-Wl,--subsystem,windows", "-Os", "-s", str(HERE / "launcher.c"),
                    str(resource), "-o", str(folder / "Micro-Pandora.exe")], cwd=folder.parent, check=True)
    (ROOT / "dist").mkdir(exist_ok=True)
    # Keep the folder archive for older updaters that validate its layout.
    shutil.make_archive(str(ROOT / "dist" / "Micro-Pandora-Windows-x64"), "zip", folder.parent, folder.name)
    single = ROOT / "dist" / "Micro-Pandora-Windows-x64.exe"
    single.unlink(missing_ok=True)
    # Favor fast verification and decompression on the first run of each
    # package. The launcher's extra code is tiny next to the bundled runtime.
    subprocess.run([sys.executable, "-m", "ziglang", "build-exe", str(HERE / "single.zig"),
                    str(resource), "-target", "x86_64-windows-gnu", "-O", "ReleaseFast",
                    "-fstrip", "--subsystem", "windows", "-luser32", "-femit-bin=" + str(single)],
                   cwd=folder.parent, check=True)
    with ZipFile(single, "a", compression=ZIP_DEFLATED, compresslevel=9) as archive:
        # Reserve a fixed-size ZIP comment for the launcher's package key.
        archive.comment = b"0" * 64
        for directory in (folder / "app", runtime):
            for path in sorted(directory.rglob("*")):
                if path.is_file():
                    archive.write(path, path.relative_to(folder).as_posix(),
                                  compress_type=package_compression(path))

    with single.open("r+b") as stream:
        payload = stream.read()[:-64]
        stream.seek(-64, 2)
        stream.write(hashlib.sha256(payload).hexdigest().encode("ascii"))


if __name__ == "__main__":
    build()
