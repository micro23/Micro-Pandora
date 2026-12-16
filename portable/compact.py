"""Package the Qt Basic style, player modules and their native dependencies."""
from pathlib import Path

BINDINGS = {"QtCore", "QtGui", "QtQml", "QtQuick", "QtQuickControls2", "QtNetwork",
            "QtMultimedia", "QtWidgets", "QtOpenGL", "QtConcurrent", "QtDBus", "QtMultimediaWidgets"}


def qt_asset(path):
    parts = path.split("/")
    if path.endswith((".qmltypes", ".qmlproject")) or "designer" in parts:
        return False
    if parts[0] == "plugins":
        return parts[1] in {"platforms", "imageformats", "iconengines", "multimedia",
                            "networkinformation", "styles", "tls", "platforminputcontexts"}
    if parts[0] != "qml":
        return False
    if parts[1] in {"QtCore", "QtQml", "QtNetwork"}:
        return True
    if parts[1] != "QtQuick":
        return False
    if len(parts) <= 3 or parts[2] in {"Layouts", "Shapes", "Templates", "Effects", "Window"}:
        return True
    return parts[2] == "Controls" and (len(parts) == 4 or parts[3] in {"Basic", "impl"})


def mac_bundle(analysis):
    from macholib.MachO import MachO

    prefix = "PySide6/Qt/"
    libraries = {Path(dest).name: src for dest, src, kind in analysis.binaries
                 if dest.startswith(prefix + "lib/") and kind == "BINARY"}
    required = set()

    def trace(src):
        for header in MachO(str(src)).headers:
            for _, _, dep in header.walkRelocatables():
                key = Path(dep).name
                if key in libraries and key not in required:
                    required.add(key)
                    trace(libraries[key])

    for dest, src, kind in analysis.binaries:
        if kind == "BINARY" and dest.startswith("PySide6/") and (
                not dest.startswith(prefix) or qt_asset(dest[len(prefix):])):
            trace(src)

    def keep(entry):
        dest, _, kind = entry
        if not dest.startswith(prefix):
            return kind != "SYMLINK" or not dest.startswith("Qt") or dest in required
        relative = dest[len(prefix):]
        if relative.startswith("lib/"):
            lib = relative.split("/")[1].removesuffix(".framework")
            return lib in required
        return qt_asset(relative)

    analysis.binaries = list(filter(keep, analysis.binaries))
    analysis.datas = list(filter(keep, analysis.datas))


def windows_runtime(runtime):
    import pefile
    root = runtime / "PySide6"
    files = [p for p in root.rglob("*") if p.is_file()]
    libs = {p.name.lower(): p for p in root.glob("*.dll")}
    keep = set()
    def trace(file):
        if file in keep:
            return
        keep.add(file)
        if file.suffix.lower() not in (".dll", ".pyd"):
            return
        with pefile.PE(str(file), fast_load=True) as pe:
            pe.parse_data_directories(directories=[1, 13])
            for group in ("DIRECTORY_ENTRY_IMPORT", "DIRECTORY_ENTRY_DELAY_IMPORT"):
                for entry in getattr(pe, group, []):
                    dep = libs.get(entry.dll.decode().lower())
                    if dep:
                        trace(dep)

    for file in files:
        if file.parent == root:
            if (file.suffix == ".pyd" and file.stem in BINDINGS or
                file.suffix == ".py" or file.suffix == ".dll" and file.name.lower().startswith(
                    ("msvcp", "vcruntime", "pyside6", "avcodec-", "avformat-", "avutil-", "swresample-", "swscale-"))):
                trace(file)
        elif qt_asset(file.relative_to(root).as_posix()) or "support" in file.relative_to(root).parts:
            trace(file)
    for file in files:
        if file not in keep or file.name == "qpdf.dll":
            file.unlink()
    for name in ("_sqlite3.pyd", "sqlite3.dll", "python.cat"):
        (runtime / name).unlink(missing_ok=True)
