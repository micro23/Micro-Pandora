import json
from pathlib import Path

source = Path(SPECPATH).parent / "build" / "app"
assets = source / "assets"
manifest = json.loads((assets / "manifest.json").read_text())
name = manifest["name"]
icon = str(assets / "micro-pandora.png")
analysis = Analysis([str(source / "main.py")],
                    binaries=[(str(source / "media.dylib"), ".")],
                    datas=[(str(assets), "assets")])
exe = EXE(PYZ(analysis.pure), analysis.scripts, [], exclude_binaries=True,
          name=name, console=False, icon=[icon])
collected = COLLECT(exe, analysis.binaries, analysis.datas, name=name)
app = BUNDLE(collected, name=name + ".app", icon=icon, bundle_identifier=manifest["id"],
             version=manifest["version"], info_plist={"CFBundleVersion": manifest["version"]})
