"""Stage an opt-in, temporary desktop Pandora session beside the silent preview."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED
import argparse
import platform
import shutil
import subprocess
import sys
import tempfile

from stage import ROOT, assemble

APP = ROOT / "build" / "winamp-session"
NAME = "Winamp-Session"


def edit(path, before, after):
    text = path.read_text(encoding="utf-8")
    if text.count(before) != 1:
        raise ValueError(f"Review the preview adaptation of {path.name}")
    path.write_text(text.replace(before, after), encoding="utf-8")


def replace_block(path, start, end, replacement):
    text = path.read_text(encoding="utf-8")
    first = text.index(start)
    edit(path, text[first:text.index(end, first)], replacement)


def stage():
    # Never alter the regular player stage, the sealed releases or the sample app.
    app = assemble(destination=APP)
    assets = app / "assets"
    player = assets / "player"
    main = app / "main.py"
    tasks = app / "tasks.py"
    settings = player / "PlayerSettings.qml"
    edit(main, 'app.setApplicationName("Micro-Pandora")', 'app.setApplicationName("Winamp Session")')
    edit(main, '"io.github.micro23.MicroPandora"', '"io.github.micro23.WinampSession"')
    edit(main, 'def create(app, mobile, client=None):', 'def create(app, mobile, profile, client=None):')
    replace_block(main, '    state = Path(QStandardPaths.', '    tv = is_tv()', '''    state = profile / "state"
    cache = profile / "cache"
''')
    # Avoid taking ownership of hardware media keys and update handoffs.
    replace_block(main, '    host.tray = None if mobile', '    def layout(maximized):',
                  '    host.tray = None\n    app.setQuitOnLastWindowClosed(True)\n\n')
    replace_block(main, '    # The menu bar view', '    return engine, host', '')
    replace_block(main, 'def update_marker():', 'def is_android():', '')
    edit(main, '    sys.exit(main())', '    raise SystemExit("Use the Winamp Session launcher.")')
    edit(tasks, 'from vault import vault', '')
    replace_block(tasks, '    def nativeLinuxUpdateAvailable(self):', '    def __init__(self, state, cache, mobile,',
                  '    def nativeLinuxUpdateAvailable(self):\n        return False\n\n')
    edit(tasks, 'session_store=None if "--smoke-test" in sys.argv else vault(state),',
         'session_store=None,')
    replace_block(tasks, '    def update(self, options):', '    def background(self, options):',
                  '    def update(self, options):\n        raise ValueError("Updates are disabled in Winamp Session.")\n\n')
    edit(app / "native_pandora_rest_session.py",
         'Signed in for this session. Secure storage could not save your sign-in.',
         'Signed in until you quit Winamp Session.')
    edit(player / "Service.qml", 'currentVersion: root.manifest ? String(root.manifest.version || "") : ""',
         'currentVersion: ""')
    edit(player / "Panel.qml", 'readonly property var updater: service ? service.updater : null',
         'readonly property var updater: null')
    # After a confirmed pick, leave the full search page. The docked playlist
    # still follows its own auto-hide preference.
    edit(player / "Service.qml", 'if (autoHideStations) stationPickPlaying()',
         'if (autoHideStations || themeMode === "winamp") stationPickPlaying()')
    edit(player / "Panel.qml", '      root.hidePickedStationDrawer()',
         '      if (root.service.autoHideStations) root.hidePickedStationDrawer()')
    edit(player / "Panel.qml", 'title: "Micro-Pandora"', 'title: "Winamp Session"')
    edit(settings, 'title: "Pandora account"', 'title: "Winamp Session  /  Pandora"')
    edit(settings, 'keepSignedIn.checked))', 'false))')
    replace_block(settings, '          visible: root.directSignIn && root.playback.keepSignedIn !== undefined',
                  '          text: "Keep me signed in"', '''          visible: false
          checked: false
          enabled: false
''')
    replace_block(settings, '            : root.service.connected ? (root.playback.keepSignedIn',
                  '            : root.nativeBackend.checkingConnection', '''            : root.service.connected ? "This preview uses your live Pandora account. Quit to end the local session."
''')
    edit(settings, 'Micro-Pandora sends your login directly to Pandora and saves the session in your secure system storage when available.',
         'Sign in directly with Pandora. This preview forgets your sign-in when you quit. Ratings and station edits affect your Pandora account.')
    edit(assets / "Desktop.qml", 'function hide(id) { panel.close() }', 'function hide(id) { quitPlayer() }')
    replace_block(assets / "Desktop.qml", '  function hideToTray() {', '  function summon(',
                  '  function hideToTray() { quitPlayer() }\n')
    replace_block(assets / "imports/Quickshell/FloatingWindow.qml", '  onClosing: function(event) {',
                  '  property real implicitWidth:', '  onClosing: AppPlatform.requestQuit()\n')
    for name in ("release_update.py", "windows_update.py", "vault.py"):
        (app / name).unlink()
    shutil.copy2(Path(__file__).with_name("session_player.py"), app)
    if sys.platform == "darwin":
        launcher = ROOT / "build/Winamp Session.command"
        launcher.write_text('#!/bin/zsh\nset -eu\ncd "${0:A:h:h}"\n'
                            'exec ./build/preview-python/bin/python -B build/winamp-session/session_player.py\n')
        launcher.chmod(0o755)
    return app


def windows(app):
    # Reuse only the interpreter, dependencies and EQ library of our tested sample.
    source = ROOT / "build/Winamp-Preview-Windows-x64.zip"
    target = ROOT / "build/Winamp-Session-Windows-x64.zip"
    with ZipFile(source) as old, ZipFile(target, "w", ZIP_DEFLATED) as output:
        for name in old.namelist():
            relative = name.removeprefix("Winamp-Preview/")
            if relative.startswith("runtime/") or relative == "app/winamp_eq.dll":
                output.writestr(NAME + "/" + relative, old.read(name))
        for file in app.rglob("*"):
            if file.is_file() and file.suffix not in (".pyc", ".dylib", ".so"):
                output.write(file, NAME + "/app/" + file.relative_to(app).as_posix())
        output.writestr(NAME + "/Winamp Session.cmd",
            '@echo off\r\ncd /d "%~dp0"\r\nstart "" "runtime\\pythonw.exe" -B "app\\session_player.py"\r\n')
        for entry in ("runtime/pythonw.exe", "app/winamp_eq.dll", "app/session_player.py"):
            output.getinfo(NAME + "/" + entry)
    return target


def linux(app):
    if sys.platform != "linux" or platform.machine() != "x86_64":
        raise SystemExit("Build the Linux session on Linux")
    if not (app / "libwinamp_eq.so").is_file():
        raise RuntimeError("Install a C compiler and restage before packaging the Linux session.")
    with tempfile.TemporaryDirectory() as folder:
        subprocess.run([sys.executable, "-m", "PyInstaller", "--name", NAME,
            "--distpath", folder, "--specpath", folder, "--workpath", folder + "/work",
            "--add-data", f"{app / 'assets'}:assets", "--add-binary", f"{app / 'libwinamp_eq.so'}:.",
            str(app / "session_player.py")], cwd=app, check=True)
        return shutil.make_archive(str(ROOT / "build/Winamp-Session-Linux-x64"), "gztar", folder, NAME)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=("stage", "windows", "linux"), default="stage", nargs="?")
    target = parser.parse_args().target
    app = stage()
    print(windows(app) if target == "windows" else linux(app) if target == "linux" else app)
