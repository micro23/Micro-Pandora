"""Build the Mac application with the project identity when available."""
import platform
import subprocess
import sys

from sign_mac import STORE, sign_release
from stage import HERE, ROOT, assemble


def build():
    assemble()
    subprocess.run([sys.executable, "-m", "PyInstaller", "--noconfirm", str(HERE / "Micro-Pandora.spec")],
                   cwd=ROOT, check=True)
    app = ROOT / "dist" / "Micro-Pandora.app"
    if STORE.exists() or "--release" in sys.argv:
        sign_release(app, helper=True)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)
    subprocess.run([str(app / "Contents" / "MacOS" / "Micro-Pandora"), "--smoke-test",
                    *(["--require-keychain"] if "--release" in sys.argv else [])],
                   check=True, timeout=20)
    subprocess.run(["ditto", "-c", "-k", "--keepParent", str(app),
                    str(app.parent / f"Micro-Pandora-macOS-{platform.machine()}.zip")], check=True)


if __name__ == "__main__":
    build()
