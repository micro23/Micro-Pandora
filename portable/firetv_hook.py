"""Add launcher and input metadata needed by an Amazon Fire TV launcher."""
from pathlib import Path
import shutil
import xml.etree.ElementTree as ET

ANDROID = "http://schemas.android.com/apk/res/android"
ET.register_namespace("android", ANDROID)


def after_apk_build(toolchain):
    project = Path(toolchain._dist.dist_dir) / "src" / "main"
    manifest = project / "AndroidManifest.xml"
    root = ET.parse(manifest).getroot()
    attr = lambda name: f"{{{ANDROID}}}{name}"

    for node in root.findall("uses-feature"):
        if node.get(attr("name")) == "android.software.leanback":
            node.set(attr("required"), "false")
        if node.get(attr("name")) == "android.hardware.touchscreen":
            node.set(attr("required"), "false")
    for name in ("android.software.leanback", "android.hardware.touchscreen"):
        if not any(node.get(attr("name")) == name for node in root.findall("uses-feature")):
            ET.SubElement(root, "uses-feature", {attr("name"): name, attr("required"): "false"})
    if not any(node.get(attr("name")) == "android.permission.INTERNET" for node in root.findall("uses-permission")):
        ET.SubElement(root, "uses-permission", {attr("name"): "android.permission.INTERNET"})

    app = root.find("application")
    app.set(attr("banner"), "@drawable/firetv_banner")
    for activity in app.findall("activity"):
        for intent in activity.findall("intent-filter"):
            actions = {item.get(attr("name")) for item in intent.findall("action")}
            if "android.intent.action.MAIN" not in actions:
                continue
            categories = {item.get(attr("name")) for item in intent.findall("category")}
            if "android.intent.category.LEANBACK_LAUNCHER" not in categories:
                ET.SubElement(intent, "category", {attr("name"): "android.intent.category.LEANBACK_LAUNCHER"})
            activity.set(attr("screenOrientation"), "landscape")

    manifest.write_bytes(ET.tostring(root, encoding="utf-8", xml_declaration=True))
    source = Path(__file__).with_name("firetv-banner.png")
    target = project / "res" / "drawable-nodpi" / "firetv_banner.png"
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)
