"""Collect offline host measurements and let tvcheck validate and report them."""
import argparse
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


HERE = Path(__file__).resolve().parent
TV = HERE.parents[1]
JAVA_PACKAGE = "org.micro23.micropandora.tv32."


def capture(name, command, destination):
    # wait4 reports this child's CPU and high-water memory, not the largest
    # compiler or benchmark that happened to run earlier in this process.
    with tempfile.TemporaryFile() as log:
        started = time.monotonic_ns()
        with subprocess.Popen(command, stdout=log) as child:
            _, status, usage = os.wait4(child.pid, 0)
            child.returncode = os.waitstatus_to_exitcode(status)
            if child.returncode:
                raise subprocess.CalledProcessError(child.returncode, command)
        elapsed_us = (time.monotonic_ns() - started) // 1000
        cpu_us = round((usage.ru_utime + usage.ru_stime) * 1_000_000)
        kib = usage.ru_maxrss // 1024 if sys.platform == "darwin" else usage.ru_maxrss
        log.seek(0)
        destination.write(log.read().decode("utf-8"))
        destination.write(f"resource {name} {kib} {cpu_us} {elapsed_us}\n")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--save", type=Path, help="save validated measurements to a new file")
    parser.add_argument("--baseline", type=Path, help="compare with an earlier measurement")
    parser.add_argument("--compat-only", action="store_true", help="only test TV policy routing")
    args = parser.parse_args()
    if args.compat_only and args.baseline:
        parser.error("--baseline needs the complete suite")
    if sys.platform not in {"darwin", "linux"}:
        parser.error("process accounting requires macOS or Linux")
    if args.save and args.save.exists():
        parser.error("choose a new output file")
    sdk = Path(os.environ.get("ANDROID_JAR", Path(os.environ.get("ANDROID_HOME", "")) /
                               "platforms/android-35/android.jar"))
    chaquopy = TV / "deps/chaquopy_java.jar"
    if not args.compat_only and not (sdk.is_file() and chaquopy.is_file()):
        parser.error("set ANDROID_HOME or ANDROID_JAR and prepare portable/tv/deps with fetch.sh")

    with tempfile.TemporaryDirectory(prefix="tvcheck-") as tmp:
        work = Path(tmp)
        binary = work / "tvcheck"
        subprocess.run(["blood", "build", "-o", binary], cwd=HERE, check=True)
        sources = [HERE / "CompatibilityProbe.java"]
        if args.compat_only:
            sources += [TV / (name + ".java") for name in (
                "TvCompatibility", "UpdateInstallPolicy", "DirectPresentationPolicy",
                "OrbitComparison", "Shuffle")]
        else:
            sources += sorted(TV.glob("*.java"))
            sources += [TV / "tests/render" / (name + ".java")
                        for name in ("AudioBench", "ContourBench", "VisualizerBench")]
        cp = os.pathsep.join(map(str, (work, sdk, chaquopy))) if not args.compat_only else str(work)
        subprocess.run(["javac", "-J-XX:ActiveProcessorCount=2", "--release", "8",
                        "-encoding", "UTF-8", "-cp", cp, "-d", work, *sources], check=True)
        java = ["java", "-Xbatch", "-XX:ActiveProcessorCount=2", "-Xmx256m", "-cp", cp]
        data = work / "results.txt"
        with data.open("w", encoding="utf-8") as out:
            if args.compat_only:
                subprocess.run([*java, JAVA_PACKAGE + "CompatibilityProbe"], stdout=out, check=True)
            else:
                out.write("tvcheck 1\n")
                capture("compat", [*java, JAVA_PACKAGE + "CompatibilityProbe"], out)
                capture("audio", [*java, JAVA_PACKAGE + "AudioBench"], out)
                capture("visual", [*java, JAVA_PACKAGE + "VisualizerBench"], out)
                capture("library", [sys.executable, TV.parent / "bench_library.py"], out)
        cmd = [binary, "--compat" if args.compat_only else "--bench"]
        if args.baseline:
            cmd.append(args.baseline)
        subprocess.run([*cmd, data], check=True)
        if args.save:
            with args.save.open("xb") as target:
                target.write(data.read_bytes())


if __name__ == "__main__":
    main()
