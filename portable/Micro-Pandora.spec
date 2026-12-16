import json
import ssl
import sys
sys.path.insert(0, SPECPATH)
from compact import mac_bundle
from pathlib import Path

source = Path(SPECPATH).parent / "build" / "app"
assets = source / "assets"
manifest = json.loads((assets / "manifest.json").read_text())
name = manifest["name"]
icon = str(assets / "micro-pandora.png")
# Some Python distributions load an additional certificate policy beside ssl.py
# when creating any TLS context. PyInstaller only collects the Python module.
data_files = [(str(assets), "assets")]
policy = Path(ssl.__file__).with_name("codex-rejected-cas.pem")
if policy.is_file():
    data_files.append((str(policy), "."))
analysis = Analysis([str(source / "main.py")],
                    binaries=[(str(source / "media.dylib"), ".")],
                    datas=data_files)
mac_bundle(analysis)
exe = EXE(PYZ(analysis.pure), analysis.scripts, [], exclude_binaries=True,
          name=name, console=False, icon=[icon])
collected = COLLECT(exe, analysis.binaries, analysis.datas, name=name)
app = BUNDLE(collected, name=name + ".app", icon=icon, bundle_identifier=manifest["id"],
             version=manifest["version"], info_plist={"LSMinimumSystemVersion": "26.0", "CFBundleVersion": manifest["version"]})
