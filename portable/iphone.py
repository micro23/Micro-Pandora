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
from tempfile import TemporaryDirectory
from urllib.request import urlretrieve

from PIL import Image

from iphone_signing import (CARPLAY_AUDIO, bundle_identity, check_provisioning, check_upgrade, check_widget_entry,
                            device_udid, read_profile, set_manual_profile)
from stage import HERE, ROOT, assemble

MEDIA_SYMBOLS = ("registerCommands", "updatePhoneNowPlaying", "updatePhoneSpectrum",
                 "registerRadioAudio", "radioSelect", "radioPlay", "radioPause", "radioVolume", "radioSpectrum", "radioOutput")
CARPLAY_SYMBOLS = ("registerCarPlayActionHandler", "updateCarPlayStations", "updateCarPlayState",
                   "prepareCarVideo", "carVideoClock", "stopCarVideo", "radioCarVideo")
CARPLAY_ROLE = "CPTemplateApplicationSceneSessionRoleApplication"
CARPLAY_DELEGATE = "MicroPandoraCarPlaySceneDelegate"
WIDGET_SYMBOLS = ("registerWidgetHandler", "updateWidgetState")
WIDGET_GROUP = "$(AppIdentifierPrefix)io.github.micro23.micro-pandora.widget-state"
# Keep the app and extension on the same build in every device configuration.
IOS_BUILD = "38"


def check_carplay_bundle(app):
    """Check the actual compiled app, including symbols found by ctypes at runtime."""
    info = plistlib.loads((app / "Info.plist").read_bytes())
    manifest = json.loads((ROOT / "manifest.json").read_text())
    if info["CFBundleIdentifier"] != manifest["id"]:
        raise ValueError("This is not the Micro-Pandora app.")
    manifest = info.get("UIApplicationSceneManifest", {})
    if manifest.get("UIApplicationSupportsMultipleScenes") is not True:
        raise ValueError("CarPlay requires multiple scenes.")
    scenes = manifest.get("UISceneConfigurations", {})
    if not any(scene.get("UISceneClassName") == "CPTemplateApplicationScene"
               and scene.get("UISceneDelegateClassName") == CARPLAY_DELEGATE
               for scene in scenes.get(CARPLAY_ROLE, [])):
        raise ValueError("Missing the CarPlay scene. Generate the iPhone project with --carplay.")
    exe = app / info["CFBundleExecutable"]
    exports = subprocess.check_output(["xcrun", "dyld_info", "-exports", exe], text=True).split()
    for name in MEDIA_SYMBOLS + CARPLAY_SYMBOLS:
        if "_" + name not in exports:
            raise ValueError(f"Missing native function {name}. Check Release stripping settings.")
    classes = subprocess.check_output(["xcrun", "dyld_info", "-objc", exe], text=True)
    if f"@interface {CARPLAY_DELEGATE} " not in classes:
        raise ValueError("The CarPlay scene delegate is missing from the executable.")
    return info


def check_profile(bundle, info, *, carplay=False, device=None, previous=None):
    identity = bundle_identity(bundle)
    signed, _ = identity
    profile = read_profile(bundle / "embedded.mobileprovision")
    check_provisioning(profile, info["CFBundleIdentifier"], carplay=carplay, device=device, identity=identity)
    if carplay and signed.get(CARPLAY_AUDIO) is not True:
        raise ValueError("The app signature is missing CarPlay Audio.")
    if previous:
        check_upgrade(identity, bundle_identity(previous))
    return signed


def check_widget_bundle(app, *, signed=False, carplay=False, device=None, previous=None):
    """Check extension embedding, native exports, shortcuts and private-group isolation."""
    info = plistlib.loads((app / "Info.plist").read_bytes())
    app_id = json.loads((ROOT / "manifest.json").read_text())["id"]
    widget = app / "PlugIns" / "MicroPandoraWidgets.appex"
    if not widget.is_dir():
        raise ValueError("Missing MicroPandoraWidgets.appex. Regenerate with --widgets or --carplay.")
    child = plistlib.loads((widget / "Info.plist").read_bytes())
    if info["CFBundleIdentifier"] != app_id or child["CFBundleIdentifier"] != app_id + ".widgets":
        raise ValueError("Unexpected app or widget identifier.")
    if child["NSExtension"]["NSExtensionPointIdentifier"] != "com.apple.widgetkit-extension":
        raise ValueError("Missing the WidgetKit extension point.")
    binary = widget / child["CFBundleExecutable"]
    check_widget_entry(
        subprocess.check_output(["xcrun", "otool", "-l", binary], text=True),
        subprocess.check_output(["xcrun", "otool", "-Iv", binary], text=True),
        subprocess.check_output(["xcrun", "dyld_info", "-exports", "-imports", binary], text=True))
    contents = binary.read_bytes()
    for kind in ("Dial", "Player", "Drive", "Stations", "Recents", "Listen", "Skip"):
        if ("MicroPandora." + kind).encode() not in contents:
            raise ValueError(f"Missing widget or control identifier for {kind}.")
    if info.get("NSSupportsLiveActivities") is not True:
        raise ValueError("Missing Live Activity support.")
    if any(info[key] != child[key] for key in ("CFBundleShortVersionString", "CFBundleVersion")):
        raise ValueError("The app and widget versions must match.")
    exports = subprocess.check_output(["xcrun", "dyld_info", "-exports", app / info["CFBundleExecutable"]],
                                      text=True).split()
    if not all("_" + symbol in exports for symbol in MEDIA_SYMBOLS + WIDGET_SYMBOLS):
        raise ValueError("Missing native media or widget functions.")
    for bundle, data in ((app, info), (widget, child)):
        metadata = json.loads((bundle / "Metadata.appintents" / "extract.actionsdata").read_bytes())
        if not {"PlayerIntent", "RadioIntent"}.issubset(metadata["actions"]):
            raise ValueError("Missing App Intent metadata.")
        if bundle == app and not metadata.get("autoShortcuts"):
            raise ValueError("Missing radio shortcuts.")
        if int(info["CFBundleVersion"].split(".")[0]) >= 15:
            names = {"PlayerIntent", "RadioIntent"}
            if bundle == app:
                names.add("PlayStationIntent")
                shortcuts = {item["actionIdentifier"] for item in metadata["autoShortcuts"]}
                if not {"PlayStationIntent", "RadioIntent"}.issubset(shortcuts):
                    raise ValueError("Missing station selection or radio shortcut.")
            for name in names:
                protocols = metadata["actions"].get(name, {}).get("systemProtocols", [])
                if not {"AudioStarting", "SessionStarting"}.issubset(p.rsplit(".", 1)[-1] for p in protocols):
                    raise ValueError(f"{name} needs audio and Live Activity support.")
        if signed:
            prior = previous / bundle.relative_to(app) if previous else None
            entitlements = check_profile(bundle, data, carplay=carplay and bundle == app,
                                         device=device, previous=prior)
            identifier = entitlements["application-identifier"]
            prefix = identifier.split(".", 1)[0] + "."
            group = WIDGET_GROUP.replace("$(AppIdentifierPrefix)", prefix)
            if (data["WidgetAccessGroup"] != group or info["WidgetAccessGroup"] != group
                    or entitlements.get("keychain-access-groups") != [identifier, group]):
                raise ValueError("Invalid private or shared widget Keychain group.")
    return info


def verify_export(ipa, *, carplay, device=None, previous=None):
    """Reject incorrectly provisioned sideload exports before installation."""
    with TemporaryDirectory() as directory:
        if ipa.is_dir():
            app = ipa
        else:
            subprocess.run(["ditto", "-x", "-k", ipa, directory], check=True)
            app, = (Path(directory) / "Payload").glob("*.app")
        subprocess.run(["codesign", "--verify", "--deep", "--strict", app], check=True)
        if carplay:
            info = check_carplay_bundle(app)
        info = check_widget_bundle(app, signed=True, carplay=carplay, device=device, previous=previous)
        flavor = "CarPlay Audio, WidgetKit" if carplay else "WidgetKit"
        print(f"Verified {flavor} and signing for Micro-Pandora "
              f"{info['CFBundleShortVersionString']} ({info['CFBundleVersion']}).")


def add_widgets(project, config, add, manifest):
    """Embed a standalone native WidgetKit extension. Keep Qt/Python in the app."""
    objects = config["objects"]
    root = objects[config["rootObject"]]
    host = objects[root["targets"][0]]
    target_name = "MicroPandoraWidgets"
    name = target_name + ".appex"
    ref = add("PBXFileReference", explicitFileType="wrapper.app-extension", path=name,
              sourceTree="BUILT_PRODUCTS_DIR", includeInIndex="0")
    objects[root["productRefGroup"]]["children"].append(ref)
    files = {}
    shared = ("Playback.swift", "LiveStation.swift")
    for file in (*shared, "WidgetArtwork.swift", "WidgetBridge.swift", "Widgets.swift"):
        files[file] = add("PBXFileReference", lastKnownFileType="sourcecode.swift", name=file,
                          path=str(HERE / "widgets" / file), sourceTree="<absolute>")
    objects[root["mainGroup"]]["children"].append(add(
        "PBXGroup", name="Widgets", children=list(files.values()), sourceTree="<group>"))
    host_sources = next(objects[k] for k in host["buildPhases"] if objects[k]["isa"] == "PBXSourcesBuildPhase")
    for file in (*shared, "WidgetArtwork.swift", "WidgetBridge.swift"):
        host_sources["files"].append(add("PBXBuildFile", fileRef=files[file]))
    sources = [add("PBXBuildFile", fileRef=files[file]) for file in (*shared, "WidgetArtwork.swift", "Widgets.swift")]
    phases = [add(kind, buildActionMask="2147483647", files=items, runOnlyForDeploymentPostprocessing="0")
              for kind, items in (("PBXSourcesBuildPhase", sources), ("PBXFrameworksBuildPhase", []),
                                  ("PBXResourcesBuildPhase", []))]
    widget_info = {
        "CFBundleDisplayName": "Micro-Pandora", "CFBundleExecutable": "$(EXECUTABLE_NAME)",
        "CFBundleIdentifier": "$(PRODUCT_BUNDLE_IDENTIFIER)", "CFBundleName": "$(PRODUCT_NAME)",
        "CFBundlePackageType": "XPC!", "CFBundleInfoDictionaryVersion": "6.0",
        "CFBundleShortVersionString": manifest["version"], "CFBundleVersion": IOS_BUILD,
        "WidgetAccessGroup": WIDGET_GROUP,
        "NSExtension": {"NSExtensionPointIdentifier": "com.apple.widgetkit-extension"},
    }
    (project.parent / "Widgets-Info.plist").write_bytes(plistlib.dumps(widget_info))
    settings = {
        # The Qt project sets a custom entry at project level. Restore Xcode's
        # app-extension bootstrap, and keep the Swift WidgetBundle entry that
        # Foundation calls after setting up the extension process.
        "APPLICATION_EXTENSION_API_ONLY": "YES", "SKIP_INSTALL": "YES",
        "LD_ENTRY_POINT": "_NSExtensionMain", "OTHER_LDFLAGS": "-Wl,-u,_main",
        "INFOPLIST_FILE": "Widgets-Info.plist", "SWIFT_VERSION": "6.0",
        "IPHONEOS_DEPLOYMENT_TARGET": "18.0",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "WIDGET_EXTENSION", "TARGETED_DEVICE_FAMILY": "1",
        "CODE_SIGN_STYLE": "Automatic", "CODE_SIGN_ENTITLEMENTS": "Widgets.entitlements",
        "PRODUCT_BUNDLE_IDENTIFIER": manifest["id"] + ".widgets", "PRODUCT_NAME": "$(TARGET_NAME)",
        "LD_RUNPATH_SEARCH_PATHS": ["@executable_path/Frameworks", "@executable_path/../../Frameworks"],
    }
    configurations = [add("XCBuildConfiguration", name=mode, buildSettings=settings)
                      for mode in ("Debug", "Release")]
    configs = add("XCConfigurationList", buildConfigurations=configurations,
                  defaultConfigurationIsVisible="0", defaultConfigurationName="Release")
    target = add("PBXNativeTarget", buildConfigurationList=configs, buildPhases=phases, buildRules=[],
                 dependencies=[], name=target_name, productName=target_name, productReference=ref,
                 productType="com.apple.product-type.app-extension")
    root["targets"].append(target)
    proxy = add("PBXContainerItemProxy", containerPortal=config["rootObject"], proxyType="1",
                remoteGlobalIDString=target, remoteInfo=target_name)
    host["dependencies"].append(add("PBXTargetDependency", target=target, targetProxy=proxy))
    copy = add("PBXBuildFile", fileRef=ref, settings={"ATTRIBUTES": ["RemoveHeadersOnCopy"]})
    host["buildPhases"].append(add("PBXCopyFilesBuildPhase", name="Embed App Extensions",
        buildActionMask="2147483647", dstPath="", dstSubfolderSpec="13", files=[copy],
        runOnlyForDeploymentPostprocessing="0"))


def link_media(project, carplay, widgets, manifest, profile=None):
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

    # QML station images use Qt Network rather than Python's playback loader.
    launcher = (project.parent / "main.mm").read_text()
    for plugin in ("QSecureTransportBackend", "QWebpPlugin", "QJpegPlugin"):
        if f"Q_IMPORT_PLUGIN({plugin})" not in launcher:
            raise RuntimeError(f"Missing iOS station artwork plugin {plugin}")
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
    sources = ["media.m", "iphone_audio.m", "iphone_spectrum.m", "visualizer.m", "movie.m"]
    symbols = MEDIA_SYMBOLS
    entitlements = {}
    flags = " -framework MediaPlayer -framework AVFAudio -framework Network -Wl,-export_dynamic"
    flags += " -framework AVFoundation -framework CoreMedia -framework CoreVideo -framework AudioToolbox -framework Accelerate"
    flags += " -framework CoreText -framework CoreGraphics -framework ImageIO"
    if carplay:
        sources.extend(["carplay.m", "carstyle.m", "carvideo.m"])
        symbols += CARPLAY_SYMBOLS
        flags += " -framework CarPlay"
        entitlements[CARPLAY_AUDIO] = True
    if widgets:
        symbols += WIDGET_SYMBOLS
        # Keep each bundle's private group first. Only the compact widget
        # snapshot is shared. The extension cannot access the Pandora login.
        entitlements["keychain-access-groups"] = ["$(AppIdentifierPrefix)$(PRODUCT_BUNDLE_IDENTIFIER)", WIDGET_GROUP]
        (project.parent / "Widgets.entitlements").write_bytes(plistlib.dumps({
            "keychain-access-groups": entitlements["keychain-access-groups"]}))
    if entitlements:
        (project.parent / "MicroPandora.entitlements").write_bytes(plistlib.dumps(entitlements))
    for name in sources:
        compiler_flags = "-fobjc-arc -fvisibility=default"
        if carplay and name == "iphone_audio.m":
            compiler_flags += " -DMICROPANDORA_CARPLAY=1"
        ref = add("PBXFileReference", lastKnownFileType="sourcecode.c.objc",
                  name=name, path=str(HERE / name), sourceTree="<absolute>")
        objects[section("PBXProject")["mainGroup"]]["children"].append(ref)
        section("PBXSourcesBuildPhase")["files"].append(add(
            "PBXBuildFile", fileRef=ref, settings={"COMPILER_FLAGS": compiler_flags}))
    for name in symbols:
        flags += f" -Wl,-u,_{name} -Wl,-exported_symbol,_{name}"
    for item in objects.values():
        settings = item.get("buildSettings", {})
        if "OTHER_LDFLAGS" in settings:
            settings["OTHER_LDFLAGS"] += flags
        if "INFOPLIST_FILE" in settings:
            settings["TARGETED_DEVICE_FAMILY"] = "1"
            # Archive's post-link strip can remove functions looked up by ctypes.
            if item.get("name") == "Release":
                settings["DEAD_CODE_STRIPPING"] = "YES"
                settings["GCC_OPTIMIZATION_LEVEL"] = "s"
            settings["STRIP_INSTALLED_PRODUCT"] = "NO"
            settings["COPY_PHASE_STRIP"] = "NO"
            if widgets:
                settings["SWIFT_VERSION"] = "6.0"
            if entitlements:
                settings["CODE_SIGN_ENTITLEMENTS"] = "MicroPandora.entitlements"
            if carplay:
                settings["CODE_SIGN_STYLE"] = "Manual"
    if widgets:
        add_widgets(project, config, add, manifest)
    if profile:
        set_manual_profile(objects, profile, manifest["id"])
    pbx.write_bytes(plistlib.dumps(config))


def generate(*, carplay=False, widgets=False, profile=None):
    widgets = widgets or carplay
    target = ROOT / "build" / ("iphone" + ("-carplay" if carplay else "") + ("-widgets" if widgets else ""))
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
    # The deployment scanner cannot infer HTTPS from an Image source binding.
    # Always link the TLS and WebP plugins, even without a direct QtNetwork import.
    for archive in ("plugins/tls/libqsecuretransportbackend.a", "plugins/imageformats/libqwebp.a"):
        if archive not in ios_dependency._QT_PLUGINS:
            ios_dependency._QT_PLUGINS.append(archive)
    ios_dependency._QT_PLUGIN_MODULE_GATE["QtNetwork"] = tuple(
        path for path in ios_dependency._QT_PLUGIN_MODULE_GATE["QtNetwork"]
        if path not in ios_dependency._QT_PLUGINS)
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
    link_media(project, carplay, widgets, manifest, profile)
    info = project.parent / "Info.plist"
    values = plistlib.loads(info.read_bytes())
    # The generic template adds unrelated camera, microphone and personal data permissions.
    values = {k: v for k, v in values.items() if not k.endswith("UsageDescription")}
    values.update(CFBundleDisplayName="Micro-Pandora", UIBackgroundModes=["audio"],
                  CFBundleShortVersionString=manifest["version"], CFBundleVersion=IOS_BUILD,
                  UISupportedInterfaceOrientations=["UIInterfaceOrientationPortrait"])
    if widgets:
        values["WidgetAccessGroup"] = WIDGET_GROUP
        values["NSSupportsLiveActivities"] = True
        restore_link = manifest["id"] + ".widget-restore"
        url_types = [entry for entry in values.get("CFBundleURLTypes", [])
                     if entry.get("CFBundleURLName") != restore_link]
        values["CFBundleURLTypes"] = url_types + [{
            "CFBundleURLRole": "Editor",
            "CFBundleURLName": restore_link,
            "CFBundleURLSchemes": ["micro-pandora"],
        }]
    if carplay:
        scenes = values.setdefault("UIApplicationSceneManifest", {})
        scenes["UIApplicationSupportsMultipleScenes"] = True
        configurations = scenes.setdefault("UISceneConfigurations", {})
        configurations[CARPLAY_ROLE] = [{
            "UISceneClassName": "CPTemplateApplicationScene",
            "UISceneConfigurationName": "CarPlay",
            "UISceneDelegateClassName": CARPLAY_DELEGATE,
        }]
    info.write_bytes(plistlib.dumps(values))
    subprocess.run(["plutil", "-lint", str(project / "project.pbxproj"), str(info)], check=True)
    print(project)
    if widgets:
        print("WidgetKit • sign the app and extension with the same team and shared widget keychain group.")
    if not profile:
        print("CarPlay app • select a provisioning profile with CarPlay Audio." if carplay
              else "Use --carplay for a separate CarPlay Home Screen icon.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--carplay", action="store_true", help="Include the CarPlay audio entitlement, scene and widgets")
    parser.add_argument("--widgets", action="store_true", help="Embed the player and station widgets")
    mode.add_argument("--verify-carplay", type=Path, metavar="IPA", help="Check a signed CarPlay export before installation")
    mode.add_argument("--verify-widgets", type=Path, metavar="IPA", help="Check a signed app and widget extension")
    parser.add_argument("--carplay-profile", type=Path, metavar="FILE",
                        help="Check an installed development profile. With --carplay, select it for the host.")
    parser.add_argument("--device", help="Check coverage of this paired iPhone by name or identifier")
    parser.add_argument("--previous-app", type=Path, metavar="APP",
                        help="Compare the signing identity with a previous signed .app")
    args = parser.parse_args()
    export = args.verify_carplay or args.verify_widgets
    if args.carplay_profile and export:
        parser.error("Use --carplay-profile before building. Export verification checks the embedded profiles.")
    if (args.device or args.previous_app) and not (args.carplay_profile or export):
        parser.error("Use --device and --previous-app with a profile or signed export.")
    try:
        device = device_udid(args.device) if args.device else None
        profile = None
        if export:
            verify_export(export, carplay=bool(args.verify_carplay), device=device, previous=args.previous_app)
        elif args.carplay_profile:
            profile = read_profile(args.carplay_profile)
            check_provisioning(profile, json.loads((ROOT / "manifest.json").read_text())["id"],
                               carplay=True, device=device,
                               identity=bundle_identity(args.previous_app) if args.previous_app else None)
            if profile["Entitlements"].get("get-task-allow") is not True or profile.get("IsXcodeManaged"):
                parser.error("Select a manual iOS development profile for CarPlay.")
            print("CarPlay Audio development profile passed the requested checks.")
    except (ValueError, OSError, KeyError, subprocess.CalledProcessError) as error:
        parser.error(str(error))
    if not export and (not profile or args.carplay):
        generate(carplay=args.carplay, widgets=args.widgets, profile=profile)
