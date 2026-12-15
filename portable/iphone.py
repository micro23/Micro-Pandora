"""Generate the device project with matching Qt for iOS wheels."""
import argparse
from pathlib import Path
import plistlib
import json
from uuid import uuid4
import shutil
import os
import PySide6
import subprocess
import sys
from urllib.request import urlretrieve

from PIL import Image

from stage import HERE, ROOT, assemble


def link_media(project, carplay):
    """Embed Qt's FFmpeg XCFrameworks alongside Python and link system media controls."""
    pbx = project / "project.pbxproj"
    config = json.loads(subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(pbx)]))
    objects = config["objects"]

    def section(kind, name=None):
        return next(item for item in objects.values() if item["isa"] == kind
                    and (name is None or item.get("name") == name))

    def add(kind, **fields):
        key = uuid4().hex[:24].upper()
        objects[key] = {"isa": kind, **fields}
        return key

    catalog = project.parent / "Assets.xcassets"
    icons = catalog / "AppIcon.appiconset"
    icons.mkdir(parents=True, exist_ok=True)
    info = {"author": "xcode", "version": 1}
    (catalog / "Contents.json").write_text(json.dumps({"info": info}))
    with Image.open(ROOT / "helpers" / "micro-pandora.png") as logo:
        opaque = Image.new("RGB", logo.size, "#152736")
        opaque.paste(logo, mask=logo.getchannel("A"))
        opaque.resize((1024, 1024), Image.Resampling.LANCZOS).save(icons / "Player.png")
    (icons / "Contents.json").write_text(json.dumps({
        "images": [{"filename": "Player.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"}],
        "info": info,
    }))
    assets = add("PBXFileReference", lastKnownFileType="folder.assetcatalog",
                 path=catalog.name, sourceTree="SOURCE_ROOT")
    objects[section("PBXProject")["mainGroup"]]["children"].append(assets)
    section("PBXResourcesBuildPhase")["files"].append(add("PBXBuildFile", fileRef=assets))

    # Qt is statically linked. Copying its build directory would also put
    # unselected simulator binaries inside the signed application's resources.
    packages = section("PBXShellScriptBuildPhase", "Copy PySide6 Packages")
    packages["shellScript"] = packages["shellScript"].replace(
        "rsync -a --delete", "rsync -a --delete --exclude='/Qt/lib/'", 1)
    python_phase = section("PBXShellScriptBuildPhase", "Process Python libraries")
    python_phase["shellScript"] = python_phase["shellScript"].replace(
        "set -e\n", 'set -e\nEXPANDED_CODE_SIGN_IDENTITY="${EXPANDED_CODE_SIGN_IDENTITY:--}"\n', 1)

    libs = project.parent / "_wheels" / "PySide6" / "Qt" / "lib" / "ffmpeg"
    frameworks = sorted(libs.glob("*.xcframework"))
    if len(frameworks) != 5:
        raise RuntimeError("Incomplete Qt FFmpeg kit")
    for library in frameworks:
        metadata = library / "Info.plist"
        details = plistlib.loads(metadata.read_bytes())
        for variant in details.get("AvailableLibraries", []):
            symbols = variant.get("DebugSymbolsPath")
            if symbols and not (library / variant["LibraryIdentifier"] / symbols).exists():
                variant.pop("DebugSymbolsPath")
        metadata.write_bytes(plistlib.dumps(details))
        ref = add("PBXFileReference", lastKnownFileType="wrapper.xcframework",
                  name=library.name, path=str(library), sourceTree="<absolute>")
        section("PBXGroup", "Frameworks")["children"].append(ref)
        section("PBXFrameworksBuildPhase")["files"].append(add("PBXBuildFile", fileRef=ref))
        section("PBXCopyFilesBuildPhase", "Embed Frameworks")["files"].append(
            add("PBXBuildFile", fileRef=ref, settings={"ATTRIBUTES": ["CodeSignOnCopy", "RemoveHeadersOnCopy"]}))
    # Build the Objective-C bridges as ARC translation units. The Qt launcher
    # is Objective-C++ and would otherwise mangle ctypes entry point names.
    sources = ["media.m"]
    symbols = ["registerCommands", "updateNowPlaying"]
    flags = " -framework MediaPlayer -framework AVFAudio -framework Network -Wl,-export_dynamic"
    if carplay:
        sources.append("carplay.m")
        symbols += ["registerCarPlayActionHandler", "updateCarPlayStations", "updateCarPlayState"]
        flags += " -framework CarPlay"
        entitlements = {"com.apple.developer.carplay-audio": True}
        (project.parent / "MicroPandora.entitlements").write_bytes(plistlib.dumps(entitlements))
    for name in sources:
        ref = add("PBXFileReference", lastKnownFileType="sourcecode.c.objc",
                  name=name, path=str(HERE / name), sourceTree="<absolute>")
        objects[section("PBXProject")["mainGroup"]]["children"].append(ref)
        section("PBXSourcesBuildPhase")["files"].append(add(
            "PBXBuildFile", fileRef=ref, settings={"COMPILER_FLAGS": "-fobjc-arc -fvisibility=default"}))
    for name in symbols:
        flags += f" -Wl,-u,_{name} -Wl,-exported_symbol,_{name}"
    for item in objects.values():
        settings = item.get("buildSettings", {})
        if "OTHER_LDFLAGS" in settings:
            settings["OTHER_LDFLAGS"] += flags
        if "INFOPLIST_FILE" in settings:
            settings["TARGETED_DEVICE_FAMILY"] = "1"
            if carplay:
                settings["CODE_SIGN_ENTITLEMENTS"] = "MicroPandora.entitlements"
    pbx.write_bytes(plistlib.dumps(config))


def generate(*, carplay=False):
    target = ROOT / "build" / ("iphone-carplay" if carplay else "iphone")
    source = assemble(build_mac_media=False, destination=target.with_name(target.name + "-stage"))
    shutil.copytree(source, target, dirs_exist_ok=True, ignore=shutil.ignore_patterns("*.dylib"))
    shutil.rmtree(source)
    (target / "media.dylib").unlink(missing_ok=True)
    wheels = ROOT / "build" / "wheels"
    wheels.mkdir(exist_ok=True)
    scripts = Path(PySide6.__file__).parent / "scripts"
    sys.path.insert(0, str(scripts))
    os.environ["PATH"] = str(Path(sys.executable).parent) + os.pathsep + os.environ["PATH"]
    import ios_deploy
    from deploy_lib.ios import ios_dependency, IOSConfig
    ios_dependency._QT_PLUGIN_MODULE_GATE["QtMultimedia"] = ("plugins/multimedia/libffmpegmediaplugin.a",)
    # PySide ignores every QML file below a parent named build. The top-level
    # assets folder also carries the fonts, baked shaders and trust store.
    IOSConfig._find_qml_files = lambda cfg: [cfg.project_dir / "assets" / "Phone.qml"]
    # Scan the application only. The deployment folder also contains QML
    # from unrelated Qt modules after the first build.
    from deploy_lib import config
    original_scan = config.run_qmlimportscanner
    config.run_qmlimportscanner = lambda project_dir, dry_run: original_scan(target / "assets", dry_run)
    options = {}
    for package, option in (("pyside6", "pyside"), ("shiboken6", "shiboken")):
        name = f"{package}-6.12.1-6.12.1-cp315-cp315-ios_arm64.whl"
        wheel = wheels / name
        if not wheel.exists():
            urlretrieve(f"https://download.qt.io/official_releases/QtForPython/{package}/{name}", wheel)
        options["wheel_" + option] = wheel
    os.chdir(target)
    (target / "pysidedeploy.spec").unlink(missing_ok=True)
    manifest = json.loads((target / "assets" / "manifest.json").read_text())
    ios_deploy.main(main_file=target / "main.py", name="MicroPandora",
                    bundle_id=manifest["id"], app_version=manifest["version"], **options)
    project, = target.glob("deployment/*/*.xcodeproj")
    link_media(project, carplay)
    info = project.parent / "Info.plist"
    values = plistlib.loads(info.read_bytes())
    # The generic template adds unrelated camera, microphone and personal data permissions.
    values = {k: v for k, v in values.items() if not k.endswith("UsageDescription")}
    values.update(CFBundleDisplayName="Micro-Pandora", UIBackgroundModes=["audio"],
                  UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait"])
    if carplay:
        scenes = values.setdefault("UIApplicationSceneManifest", {})
        scenes["UIApplicationSupportsMultipleScenes"] = True
        configurations = scenes.setdefault("UISceneConfigurations", {})
        configurations["CPTemplateApplicationSceneSessionRoleApplication"] = [{
            "UISceneClassName": "CPTemplateApplicationScene",
            "UISceneConfigurationName": "CarPlay",
            "UISceneDelegateClassName": "MicroPandoraCarPlaySceneDelegate",
        }]
    info.write_bytes(plistlib.dumps(values))
    subprocess.run(["plutil", "-lint", str(project / "project.pbxproj"), str(info)], check=True)
    print(project)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--carplay", action="store_true", help="Include the CarPlay audio entitlement and scene")
    generate(carplay=parser.parse_args().carplay)
