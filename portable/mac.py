"""Build a local test bundle or prepare a Developer ID distribution stage."""
import json
import platform
import subprocess
import sys

from mac_developer_id import finish_stage
from stage import HERE, ROOT, assemble


def build():
    if "--release" in sys.argv:
        raise SystemExit("Use --prepare-developer-id and sign the exact stage with mac_developer_id.py.")
    assemble()
    subprocess.run([sys.executable, "-m", "PyInstaller", "--noconfirm", str(HERE / "Micro-Pandora.spec")],
                   cwd=ROOT, check=True)
    app = ROOT / "dist" / "Micro-Pandora.app"
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    if "--prepare-developer-id" in sys.argv:
        version = json.loads((ROOT / "manifest.json").read_text())["version"]
        finish_stage(app.resolve(), version)
        print(f"Prepared unsigned distribution stage: {app}")
        return
    subprocess.run([str(app / "Contents" / "MacOS" / "Micro-Pandora"), "--smoke-test"],
                   check=True, timeout=20)
    subprocess.run(["ditto", "-c", "-k", "--keepParent", str(app),
                    str(app.parent / f"Micro-Pandora-macOS-{platform.machine()}.zip")], check=True)


if __name__ == "__main__":
    build()
