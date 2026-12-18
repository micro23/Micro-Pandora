"""Compile the iOS source, then exercise the native template logic on macOS."""
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / "portable/carplay.m"


def check():
    with TemporaryDirectory() as scratch:
        work = Path(scratch)
        subprocess.run(["xcrun", "--sdk", "iphoneos", "clang", "-target", "arm64-apple-ios18.0",
                        "-fobjc-arc", "-fsyntax-only", SOURCE], check=True)
        # macOS always takes the wildcard branch of an iOS availability check.
        # Exercise both paths in a temporary copy while retaining the real SDK
        # compile above as the authority on API names, types and availability.
        source = SOURCE.read_text().replace("@available(iOS 26.4, *)", "!legacy")
        (work / "carplay.m").write_text("static int legacy;\n" + source)
        binary = work / "check"
        subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-I", HERE, "-I", work,
                        "-framework", "Foundation", "-framework", "CoreMedia", "-framework", "CoreGraphics",
                        HERE / "main.m", "-o", binary], check=True)
        subprocess.run([binary], check=True)


if __name__ == "__main__":
    check()
