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
    manifest = json.loads((ROOT / "manifest.json").read_text())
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
    shutil.copy(certifi.where(), assets / "cacert.pem")
    for name in ("native_pandora", "native_pandora_bridge", "native_pandora_rest",
                 "native_pandora_session", "native_pandora_rest_session",
                 "native_pandora_pulse", "native_pandora_art", "cover_art", "pins_store"):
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
        text = file.read_text()
        for before, after in edits:
            if before not in text:
                raise ValueError(f"{name} no longer contains {before!r}")
            text = text.replace(before, after)
        file.write_text(text)

    adapt("NativePandoraController", [("backend.signal(15)", "backend.running = false"),
                                      ("signal(15)", "running = false")])
    adapt("BarWidget", [("root.QsWindow.window", "root.Window.window"),
                        ("root.QsWindow ?", "root.Window.window ?"),
                        ('tooltipText: "Close Micro-Pandora"', 'tooltipText: Qt.platform.os === "osx" ? "Hide mini player" : "Close Micro-Pandora"'),
                        ('onClicked: root.stopAndClose()', 'onClicked: if (Qt.platform.os === "osx") root.close(); else root.stopAndClose()'),
                        ("id: popup", "id: popup\n    cardColor: surface")])
    adapt("ModePicker", [("width: Style.space(329)", "width: AppPlatform.mobile ? Math.min(329, root.Window.window.width - 26) : Style.space(329)"),
                         ("x: LayoutMirroring.enabled ? 0 : Math.min(0, root.width - width)",
                          "x: AppPlatform.mobile ? (root.Window.window.width - width) / 2 - root.mapToItem(null, 0, 0).x : LayoutMirroring.enabled ? 0 : Math.min(0, root.width - width)")])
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
        ('enabled: window.cocoa', 'enabled: window.cocoa || (window.windowsDesktop && window.visibility !== Window.FullScreen)'),
        ('tooltipText: "Close Micro-Pandora"', 'tooltipText: window.cocoa ? "Hide player" : "Close Micro-Pandora"'),
        ('onClicked: root.stopAndClose()', 'onClicked: if (window.cocoa) root.requestClose(); else root.stopAndClose()'),
        ('tooltipText: tiled ? "Float in the middle" : "Tile with your windows"',
         'tooltipText: tiled ? "Restore window" : "Maximize window"'),
        ('readonly property bool tiled: !!(root.service && root.service.windowTiled)',
         'readonly property bool tiled: window.cocoa || window.windowsDesktop ? window.expanded : !!(root.service && root.service.windowTiled)'),
        ('onClicked: if (root.service) root.service.setWindowTiled(!tiled)',
         'onClicked: if (window.cocoa || window.windowsDesktop) window.toggleZoom(); else if (root.service) root.service.setWindowTiled(!tiled)'),
        ('if (ctrl && event.key === Qt.Key_Slash) {', '''if (window.cocoa && window.visibility === Window.FullScreen && event.key === Qt.Key_Escape) {
          window.showNormal()
          event.accepted = true
          return
        }

        if (ctrl && event.key === Qt.Key_Slash) {'''),
    ])
    for name in ("Service", "UpdateController", "NativePandoraController"):
        adapt(name, [('"file://" + Quickshell.stateDir', 'AppPlatform.stateUrl')])
    if build_mac_media and sys.platform == "darwin":
        subprocess.run(["clang", "-dynamiclib", "-mmacosx-version-min=14.4", "-fobjc-arc", "-framework", "Foundation",
                        "-framework", "MediaPlayer", "-framework", "AppKit", str(HERE / "media.m"), str(HERE / "status.m"),
                        "-o", str(destination / "media.dylib")], check=True)
    return destination


if __name__ == "__main__":
    print(assemble())
