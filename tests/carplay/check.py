"""Compile the iOS source, then exercise the native template logic on macOS."""
from pathlib import Path
import math
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
import wave

HERE = Path(__file__).resolve().parent
SOURCE = HERE.parents[1] / "portable/carplay.m"


def check():
    with TemporaryDirectory() as scratch:
        work = Path(scratch)
        subprocess.run(["xcrun", "--sdk", "iphoneos", "clang", "-target", "arm64-apple-ios18.0",
                        "-fobjc-arc", "-fsyntax-only", "-DMICROPANDORA_CARPLAY=1", "-Wno-deprecated-declarations", SOURCE,
                        *[SOURCE.parent / name for name in ("carstyle.m", "carvideo.m", "media.m", "movie.m", "visualizer.m",
                                                       "iphone_audio.m", "iphone_spectrum.m")]], check=True)
        # macOS always takes the wildcard branch of an iOS availability check.
        # Exercise both paths in a temporary copy while retaining the real SDK
        # compile above as the authority on API names, types and availability.
        source = SOURCE.read_text().replace("@available(iOS 26.4, *)", "!legacy")
        source = source.replace("@available(iOS 26.0, *)", "!legacy").replace("@available(iOS 27.0, *)", "searchSupported")
        (work / "carplay.m").write_text("static int legacy, searchSupported;\n" + source)
        binary = work / "check"
        subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc", "-I", HERE, "-I", work, "-I", SOURCE.parent,
                        "-framework", "Foundation", "-framework", "CoreMedia", "-framework", "CoreGraphics",
                        HERE / "main.m", "-o", binary], check=True)
        subprocess.run([binary], check=True)
        waveform = work / "cold-start.wav"
        with wave.open(str(waveform), "wb") as output:
            output.setparams((2, 2, 32000, 0, "NONE", ""))
            samples = (int(12000 * math.sin(2 * math.pi * 440 * i / 32000)) for i in range(64000))
            output.writeframes(b"".join(struct.pack("<hh", sample, -sample) for sample in samples))
        subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-fobjc-arc",
                        "-I", SOURCE.parent, "-framework", "Foundation",
                        "-framework", "AudioToolbox", "-framework", "Accelerate",
                        HERE / "cold_spectrum.m", SOURCE.parent / "iphone_spectrum.m",
                        "-o", binary], check=True)
        subprocess.run([binary, waveform], check=True, timeout=5)
        if "--movies" in sys.argv:
            # The hardware encoder needs access to the host's video service.
            frameworks = ["Foundation", "CoreMedia", "CoreGraphics", "CoreText", "Accelerate",
                          "AVFoundation", "AVFAudio", "CoreVideo", "ImageIO", "CoreAudio"]
            subprocess.run(["xcrun", "--sdk", "macosx", "clang", "-O2", "-fobjc-arc",
                            "-Wno-deprecated-declarations", "-I", SOURCE.parent,
                            *[arg for name in frameworks for arg in ("-framework", name)],
                            SOURCE.parent / "visualizer.m", SOURCE.parent / "movie.m",
                            HERE / "visualizer.m", "-o", binary], check=True)
            tone = work / "test.wav"
            with wave.open(str(tone), "wb") as output:
                output.setparams((2, 2, 44100, 0, "NONE", ""))
                output.writeframes(b"".join(struct.pack("<h", int(18000 * math.sin(i / 16))) * 2
                                            for i in range(44100 * 3)))
            subprocess.run([binary, tone], check=True, timeout=45)


if __name__ == "__main__":
    check()
