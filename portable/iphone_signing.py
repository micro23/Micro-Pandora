"""Check local Apple development profiles without printing device or account details."""
from datetime import datetime, timezone
import json
from pathlib import Path
import plistlib
import re
import subprocess
from tempfile import TemporaryDirectory

CARPLAY_AUDIO = "com.apple.developer.carplay-audio"


def check_widget_entry(load_commands, indirect, symbols):
    """Verify Foundation initializes the extension before the Swift WidgetBundle."""
    base = re.search(r"segname __TEXT\s+vmaddr (0x[0-9a-fA-F]+)", load_commands)
    start = re.search(r"cmd LC_MAIN\s+cmdsize \d+\s+entryoff (\d+)", load_commands)
    stubs = re.findall(r"^\s*(0x[\da-fA-F]+)\s+\d+\s+_NSExtensionMain\s*$", indirect, re.M)
    if not base or not start or int(base[1], 16) + int(start[1]) not in {int(s, 16) for s in stubs}:
        raise ValueError("WidgetKit extension must start through _NSExtensionMain.")
    if not re.search(r"\s_main\s*$", symbols, re.M) or not re.search(r"WidgetBundle\w+main\w+.*from WidgetKit", symbols):
        raise ValueError("Missing the Swift WidgetBundle entry in the linked extension.")


def read_profile(path):
    return plistlib.loads(subprocess.check_output(
        ["security", "cms", "-D", "-i", path], stderr=subprocess.DEVNULL))


def device_udid(name):
    with TemporaryDirectory() as directory:
        details = Path(directory) / "device.json"
        result = subprocess.run(["xcrun", "devicectl", "device", "info", "details", "--device", name,
                                 "--json-output", details, "--timeout", "20"], capture_output=True)
        if result.returncode:
            raise ValueError("Cannot query the selected iPhone. Check the connection and pairing.")
        return json.loads(details.read_bytes())["result"]["hardwareProperties"]["udid"]


def bundle_identity(bundle):
    """Return the app's actual signer and access groups, independent of profile renewal."""
    entitlements = plistlib.loads(subprocess.check_output(
        ["codesign", "-d", "--entitlements", "-", "--xml", bundle], stderr=subprocess.DEVNULL))
    with TemporaryDirectory() as directory:
        prefix = Path(directory) / "signer"
        subprocess.run(["codesign", "-d", f"--extract-certificates={prefix}", bundle],
                       check=True, stderr=subprocess.DEVNULL)
        certificate = (prefix.parent / "signer0").read_bytes()
    return entitlements, certificate


def check_provisioning(profile, bundle_id, *, carplay=False, device=None, identity=None):
    allowed = profile["Entitlements"]
    identifier = allowed.get("application-identifier", "")
    prefix, _, app_id = identifier.partition(".")
    if not prefix or app_id != bundle_id or prefix not in profile["ApplicationIdentifierPrefix"]:
        raise ValueError("The provisioning profile does not match the required bundle ID.")
    if profile["ExpirationDate"] <= datetime.now(timezone.utc).replace(tzinfo=None):
        raise ValueError("The provisioning profile has expired.")
    if carplay and allowed.get(CARPLAY_AUDIO) is not True:
        raise ValueError("The provisioning profile is missing CarPlay Audio.")
    if device and device not in profile.get("ProvisionedDevices", []):
        raise ValueError("The selected iPhone is missing from the provisioning profile.")
    if identity:
        signed, certificate = identity
        if (signed["application-identifier"] != identifier or
                signed["com.apple.developer.team-identifier"] not in profile["TeamIdentifier"]):
            raise ValueError("The profile does not match the app's signing team and identifier.")
        if certificate not in profile["DeveloperCertificates"]:
            raise ValueError("The app's signing certificate is missing from the provisioning profile.")


def check_upgrade(current, previous):
    signed, certificate = current
    old, old_certificate = previous
    if certificate != old_certificate or any(signed.get(key) != old.get(key) for key in (
            "application-identifier", "com.apple.developer.team-identifier", "keychain-access-groups")):
        raise ValueError("The update changes the signing identity or Keychain access groups.")


def set_manual_profile(objects, profile, bundle_id):
    """Select the host profile only. The extension has a separate App ID and profile."""
    for obj in objects.values():
        settings = obj.get("buildSettings", {})
        product = settings.get("PRODUCT_BUNDLE_IDENTIFIER")
        if product in (bundle_id, bundle_id + ".widgets"):
            settings["DEVELOPMENT_TEAM"] = profile["TeamIdentifier"][0]
        if product == bundle_id:
            settings.update(CODE_SIGN_STYLE="Manual", CODE_SIGN_IDENTITY="Apple Development",
                            PROVISIONING_PROFILE_SPECIFIER=profile["UUID"])
