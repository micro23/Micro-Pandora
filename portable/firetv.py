"""Build an arm64 Fire TV APK from the shared Qt Quick player."""
import os
from pathlib import Path
import re
import json
import shutil
import subprocess
import sys
from urllib.request import urlretrieve
import zipfile

from PIL import Image, ImageDraw, ImageFont

from stage import HERE, ROOT, STAGE, assemble

QT_VERSION = "6.12.1"
WHEELS = ROOT / "build" / "wheels"
PROJECT = ROOT / "build" / "firetv"
OUTPUT = ROOT / "dist" / "firetv"
ARCH = "android_aarch64"
ANDROID_SDK = Path.home() / ".buildozer" / "android" / "platform" / "android-sdk"
ANDROID_API = 35
ANDROID_BUILD_TOOLS = "36.0.0"


def download_wheel(package):
    WHEELS.mkdir(parents=True, exist_ok=True)
    name = f"{package}-{QT_VERSION}-{QT_VERSION}-cp310-abi3-{ARCH}.whl"
    target = WHEELS / name
    if not target.exists():
        urlretrieve(f"https://download.qt.io/official_releases/QtForPython/{package}/{name}", target)
    with zipfile.ZipFile(target) as wheel:
        if not wheel.namelist():
            raise RuntimeError(f"The downloaded Android wheel is empty: {name}")
    return target


def banner_file(path):
    image = Image.new("RGB", (320, 180), "#17141b")
    icon = Image.open(ROOT / "helpers" / "micro-pandora.png").convert("RGBA")
    icon.thumbnail((116, 116), Image.Resampling.LANCZOS)
    image.paste(icon, (30, (180 - icon.height) // 2), icon)
    draw = ImageDraw.Draw(image)
    font_path = "/System/Library/Fonts/Supplemental/Arial.ttf"
    font = ImageFont.truetype(font_path, 30) if Path(font_path).exists() else ImageFont.load_default()
    draw.text((168, 73), "Micro-Pandora", fill="#f4e9f1", font=font, anchor="lm")
    path.parent.mkdir(parents=True, exist_ok=True)
    image.save(path)


def hook_source():
    return HERE / "firetv_hook.py"


def configure_buildozer_hook():
    """Have python-for-android add the Fire TV home-screen launch metadata."""
    deploy_scripts = Path(__import__("PySide6").__file__).parent / "scripts"
    if str(deploy_scripts) not in sys.path:
        sys.path.insert(0, str(deploy_scripts))
    from deploy_lib.android.buildozer import Buildozer
    import deploy_lib.android.android_config as android_config_module
    from deploy_lib.android.android_config import AndroidConfig

    original_download_ndk = android_config_module.download_android_ndk

    def download_ndk_and_remove_archive(cache):
        ndk_path = original_download_ndk(cache)
        cached_zip = ndk_path.parent / f"{ndk_path.name}-darwin.zip"
        cached_zip.unlink(missing_ok=True)
        return ndk_path

    android_config_module.download_android_ndk = download_ndk_and_remove_archive

    original = Buildozer.initialize

    def initialize(pysidedeploy_config):
        original(pysidedeploy_config=pysidedeploy_config)
        spec = PROJECT / "buildozer.spec"
        text = spec.read_text()
        app_version = json.loads((ROOT / "manifest.json").read_text())["version"]
        text, replaced = re.subn(r"(?m)^version = .*?$", f"version = {app_version}", text, count=1)
        if replaced != 1:
            raise RuntimeError("Could not set the Fire TV package version from manifest.json")
        text, replaced = re.subn(r"(?m)^package\.name = .*?$", "package.name = micropandora", text, count=1)
        if replaced != 1:
            raise RuntimeError("Could not set a valid Fire TV Android package name")
        text, replaced = re.subn(r"(?m)^package\.domain = .*?$", "package.domain = org.micro23", text, count=1)
        if replaced != 1:
            raise RuntimeError("Could not set the Fire TV Android package domain")
        text = text.replace("[app]\n", f"[app]\nandroid.skip_update = True\np4a.hook = {hook_source()}\n", 1)
        spec.write_text(text)

    Buildozer.initialize = staticmethod(initialize)


def prepare_android_sdk():
    """Install the stable SDK components expected by the pinned Qt build."""
    managers = (ANDROID_SDK / "cmdline-tools" / "latest" / "bin" / "sdkmanager",
                ANDROID_SDK / "cmdline-tools" / "bin" / "sdkmanager",
                ANDROID_SDK / "tools" / "bin" / "sdkmanager")
    manager = next((path for path in managers if path.exists()), None)
    if manager is None:
        deploy_scripts = Path(__import__("PySide6").__file__).parent / "scripts"
        if str(deploy_scripts) not in sys.path:
            sys.path.insert(0, str(deploy_scripts))
        from deploy_lib.android.android_utilities import download_android_commandlinetools
        download_android_commandlinetools(ANDROID_SDK.parent)
        manager = next(path for path in managers if path.exists())
    packages = (ANDROID_SDK / "platform-tools", ANDROID_SDK / "platforms" / f"android-{ANDROID_API}",
                ANDROID_SDK / "build-tools" / ANDROID_BUILD_TOOLS)
    if not all(path.exists() for path in packages):
        subprocess.run([str(manager), f"--sdk_root={ANDROID_SDK}", "--install", "platform-tools",
                        f"platforms;android-{ANDROID_API}", f"build-tools;{ANDROID_BUILD_TOOLS}"], check=True)


def tv_controls(project):
    """Remove desktop actions from the legacy Qt TV copy only."""
    player = project / "assets" / "player"
    panel = player / "Panel.qml"
    text = panel.read_text()
    for name in ("showMiniButton", "tileWindowButton", "showShortcutsButton", "closePlayerButton"):
        field = f'objectName: "{name}"'
        text = text.replace(field, field + "\n                    visible: false")
    panel.write_text(text)
    settings = player / "PlayerSettings.qml"
    text = settings.read_text().replace("visible: !AppPlatform.mobile\n      Layout.row: layout.launcherRow",
                                        "visible: false\n      Layout.row: layout.launcherRow")
    settings.write_text(text.replace("visible: !!root.updater\n", "visible: false\n"))


def build():
    assemble()
    if PROJECT.exists():
        for child in PROJECT.iterdir():
            if child.name == ".buildozer":
                continue
            shutil.rmtree(child) if child.is_dir() else child.unlink()
    else:
        PROJECT.mkdir(parents=True)
    shutil.copytree(STAGE, PROJECT, dirs_exist_ok=True,
                    ignore=shutil.ignore_patterns("*.dylib", "__pycache__", "*.pyc"))
    tv_controls(PROJECT)
    icon = PROJECT / "assets" / "micro-pandora.png"
    banner_file(HERE / "firetv-banner.png")
    wheel_pyside = download_wheel("pyside6")
    wheel_shiboken = download_wheel("shiboken6")

    java_home = os.environ.get("JAVA_HOME", "")
    if not java_home:
        for candidate in (Path("/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home"),
                          Path("/usr/local/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home")):
            if (candidate / "bin" / "java").exists():
                java_home = str(candidate)
                break
    if not java_home:
        raise RuntimeError("Install JDK 17 or set JAVA_HOME before building the Fire TV app.")
    os.environ["JAVA_HOME"] = java_home
    os.environ["PATH"] = os.pathsep.join((str(Path(java_home) / "bin"),
                                          str(Path(sys.executable).parent),
                                          os.environ.get("PATH", "")))
    os.environ.setdefault("VIRTUAL_ENV", str(Path(sys.executable).parent.parent))
    os.environ.setdefault("PYTHONFORANDROID_PREREQUISITES_INSTALL_INTERACTIVE", "0")
    prepare_android_sdk()

    config = PROJECT / "pysidedeploy.spec"
    config.write_text(f"""[app]
title = Micro-Pandora
project_dir = {PROJECT}
input_file = main.py
exec_directory = {OUTPUT}
icon = {icon}

[python]
packages = buildozer==1.6.0,cython==0.29.33
android_packages = buildozer==1.6.0,cython==0.29.33

[qt]
modules =

[android]
wheel_pyside = {wheel_pyside}
wheel_shiboken = {wheel_shiboken}

[buildozer]
mode = debug
arch = arm64-v8a
sdk_path = {ANDROID_SDK}
""")
    configure_buildozer_hook()
    deploy_scripts = Path(__import__("PySide6").__file__).parent / "scripts"
    sys.path.insert(0, str(deploy_scripts))
    import android_deploy
    OUTPUT.mkdir(parents=True, exist_ok=True)
    os.chdir(PROJECT)
    android_deploy.main(name="Micro-Pandora", pyside_wheel=wheel_pyside,
                        shiboken_wheel=wheel_shiboken, config_file=config,
                        keep_deployment_files=True, force=True,
                        extra_modules_grouped="Multimedia,Network,Quick,QuickControls2")
    app_version = json.loads((ROOT / "manifest.json").read_text())["version"]
    apks = [path for path in OUTPUT.glob("*.apk") if f"-{app_version}-" in path.name]
    if len(apks) != 1:
        raise RuntimeError(f"Expected one installable Fire TV APK in {OUTPUT}; found {len(apks)}")
    apk = apks[0]
    print(f"Fire TV APK: {apk}")


if __name__ == "__main__":
    build()
