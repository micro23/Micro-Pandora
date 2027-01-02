"""Assemble the standalone app directly from the current plugin entry points."""
import json
from pathlib import Path
import shutil
import subprocess
import sys

import certifi

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
STAGE = ROOT / "build" / "app"


def assemble(*, build_mac_media=True, destination=STAGE):
    manifest = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))
    source = ROOT / Path(manifest["entryPoints"]["panel"]).parent
    if destination.exists():
        shutil.rmtree(destination)
    assets = destination / "assets"
    assets.mkdir(parents=True)
    for name in ("imports", "fonts"):
        shutil.copytree(HERE / name, assets / name)
    for name in ("mini", "qml-1.0.3/mini", "qml-1.1.0/mini"):
        shutil.copytree(ROOT / name, assets / name)
    shutil.copytree(source, assets / "player")
    for name in ("LICENSE", "manifest.json", "helpers/micro-pandora.png"):
        shutil.copy(ROOT / name, assets)
    shutil.copy(HERE / "Omarchy-LICENSE", assets)
    shutil.copy(ROOT / "helpers" / "radio_stations.json", assets)
    shutil.copytree(ROOT / "helpers/radio_marks", assets / "radio_marks")
    shutil.copy(certifi.where(), assets / "cacert.pem")
    for name in ("native_pandora", "native_pandora_bridge", "native_pandora_rest",
                 "native_pandora_session", "native_pandora_rest_session",
                 "live_radio", "radio_logos", "radio_bridge", "radio_metadata", "radio_session",
                 "native_pandora_pulse", "native_pandora_art", "cover_art", "pins_store", "station_art_cache", "station_library"):
        shutil.copy(ROOT / "helpers" / (name + ".py"), destination)
    for name in ("lyrics", "release-update", "spectrum-feed"):
        shutil.copy(ROOT / "helpers" / name, destination / (name.replace("-", "_") + ".py"))
    for file in (HERE / "runtime").iterdir():
        if file.suffix == ".py":
            shutil.copy(file, destination)
        elif file.suffix == ".qml":
            shutil.copy(file, assets)

    # Only adapt references that depend on the Omarchy host or its platform.
    def adapt(name, edits):
        file = assets / "player" / (name + ".qml")
        text = file.read_text(encoding="utf-8")
        for before, after in edits:
            if before not in text:
                raise ValueError(f"{name} no longer contains {before!r}")
            text = text.replace(before, after)
        file.write_text(text,encoding="utf-8",newline="\n")

    adapt("BarWidget", [("root.QsWindow.window", "root.Window.window"),
                        ("root.QsWindow ?", "root.Window.window ?"),
                        ("id: popup", "id: popup\n    cardColor: surface")])
    adapt("PlayerSettings", [
        ("Add Micro-Pandora to the Omarchy launcher to open the player from app search.",
         "Open the folder containing Micro-Pandora to add it to your launcher."),
        ('text: "Add to app launcher"', 'text: "Show in folder"'),
        ("Layout.row: layout.launcherRow", "visible: !AppPlatform.mobile && !root.macDesktop\n      Layout.row: layout.launcherRow"),
        ("desktop keyring", "secure system storage"),
    ])
    adapt("Service", [
        ("property alias useOmarchyTheme: viewPreferences.useOmarchyTheme",
         "property alias themeMode: viewPreferences.themeMode\n  readonly property bool useOmarchyTheme: themeMode !== \"album\"\n  onThemeModeChanged: AppPlatform.setThemeMode(themeMode)"),
        ("property bool useOmarchyTheme: false", "property bool useOmarchyTheme: false\n    property string themeMode: \"album\""),
    ])
    adapt("AccountController", [
        ('"Micro-Pandora is available in the app launcher."', '"Opened the application folder."')])
    adapt("Panel", [
        ('function applyPreferredScreen() {',
         'function applyPreferredScreen() {\n    if (window.cocoa || window.windowsDesktop) return'),
        ('if (root.service && typeof root.service.pinWindowToPreferredScreen',
         'if (!window.cocoa && !window.windowsDesktop && root.service && typeof root.service.pinWindowToPreferredScreen'),
    ])
    for name in ("Service", "UpdateController", "NativePandoraController"):
        adapt(name, [('"file://" + Quickshell.stateDir', 'AppPlatform.stateUrl')])
    if build_mac_media and sys.platform == "darwin":
        subprocess.run(["clang", "-dynamiclib", "-O2", "-mmacosx-version-min=26.0", "-fobjc-arc", "-framework", "Foundation",
                        "-framework", "Accelerate", "-framework", "ImageIO", str(HERE / "mac_spectrum.c"), str(HERE / "winamp_eq.c"),
                        "-framework", "MediaPlayer", "-framework", "AppKit", str(HERE / "media.m"), str(HERE / "status.m"),
                        "-o", str(destination / "media.dylib")], check=True)
    if build_mac_media and sys.platform == "linux" and shutil.which("cc"):
        linux_eq(destination)
    return destination


def linux_eq(destination):
    # A bare winamp_eq.so shadows winamp_eq.py during Python imports.
    subprocess.run(["cc", "-O2", "-shared", "-fPIC", str(HERE / "winamp_eq.c"),
                    "-o", str(destination / "libwinamp_eq.so"), "-lm"], check=True)


if __name__ == "__main__":
    print(assemble())
