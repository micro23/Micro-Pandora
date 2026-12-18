"""Run the CarPlay profile checks with synthetic data on any development machine."""
from datetime import datetime, timedelta, timezone
import unittest

from portable.iphone_signing import (CARPLAY_AUDIO, check_provisioning, check_upgrade,
                                     check_widget_entry, set_manual_profile)


class SigningTests(unittest.TestCase):
    def setUp(self):
        self.bundle = "example.player"
        self.entitlements = {"application-identifier": "PREFIX." + self.bundle,
                             "com.apple.developer.team-identifier": "TEAM",
                             "keychain-access-groups": ["private", "shared"]}
        self.profile = {
            "ApplicationIdentifierPrefix": ["PREFIX"], "TeamIdentifier": ["TEAM"],
            "Entitlements": {**self.entitlements, CARPLAY_AUDIO: True},
            "ExpirationDate": datetime.now(timezone.utc).replace(tzinfo=None) + timedelta(days=1),
            "DeveloperCertificates": [b"current"], "ProvisionedDevices": ["phone"],
            "UUID": "manual-host",
        }

    def check(self):
        check_provisioning(self.profile, self.bundle, carplay=True, device="phone",
                           identity=(self.entitlements, b"current"))

    def test_upgrade_to_carplay_does_not_require_entitlement_in_previous_build(self):
        self.check()
        check_upgrade(({**self.entitlements, CARPLAY_AUDIO: True}, b"current"),
                      (self.entitlements, b"current"))

    def test_widget_profile_alone_cannot_authorize_an_icon(self):
        del self.profile["Entitlements"][CARPLAY_AUDIO]
        check_provisioning(self.profile, self.bundle)
        with self.assertRaisesRegex(ValueError, "CarPlay Audio"):
            self.check()

    def test_widget_needs_foundation_startup_and_swift_bundle(self):
        loads = "segname __TEXT\n vmaddr 0x100000000\n cmd LC_MAIN\n cmdsize 24\n entryoff 4096\n"
        stub = "0x100001000  7 _NSExtensionMain\n0x100004000  7 _NSExtensionMain\n"
        swift = "  0x003000  _main\n  0x001E _$s7SwiftUI12WidgetBundleP0C3KitE4mainyyFZ (from WidgetKit)"
        check_widget_entry(loads, stub, swift)
        for invalid in ((loads.replace("4096", "12288"), stub, swift), (loads, "", swift),
                        (loads, stub, swift.splitlines()[0]), (loads, stub, swift.splitlines()[1])):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                check_widget_entry(*invalid)

    def test_reject_substitutions(self):
        for key, value in [
                ("ApplicationIdentifierPrefix", ["OTHER"]), ("TeamIdentifier", ["OTHER"]),
                ("DeveloperCertificates", [b"replacement"]), ("ProvisionedDevices", ["other"]),
                ("ExpirationDate", datetime(2020, 1, 1)),
                ("Entitlements", {"application-identifier": "PREFIX.*", CARPLAY_AUDIO: True})]:
            with self.subTest(field=key):
                old = self.profile[key]
                self.profile[key] = value
                with self.assertRaises(ValueError):
                    self.check()
                self.profile[key] = old

    def test_identity_and_access_group_order_must_survive_an_update(self):
        previous = self.entitlements, b"current"
        changed = {**self.entitlements, "keychain-access-groups": ["shared", "private"]}
        for current in [(changed, b"current"), (self.entitlements, b"replacement")]:
            with self.assertRaises(ValueError):
                check_upgrade(current, previous)

    def test_profile_selects_host_only(self):
        host = {"PRODUCT_BUNDLE_IDENTIFIER": self.bundle}
        child = {"PRODUCT_BUNDLE_IDENTIFIER": self.bundle + ".widgets", "CODE_SIGN_STYLE": "Automatic"}
        objects = {"host": {"buildSettings": host}, "child": {"buildSettings": child}, "group": {}}
        set_manual_profile(objects, self.profile, self.bundle)
        self.assertEqual(host["PROVISIONING_PROFILE_SPECIFIER"], self.profile["UUID"])
        self.assertEqual(host["CODE_SIGN_STYLE"], "Manual")
        self.assertEqual(host["DEVELOPMENT_TEAM"], child["DEVELOPMENT_TEAM"])
        self.assertEqual(child["CODE_SIGN_STYLE"], "Automatic")
        self.assertNotIn("PROVISIONING_PROFILE_SPECIFIER", child)
