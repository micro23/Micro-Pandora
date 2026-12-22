"""Offline signing-plan tests; no certificate, Keychain, or external service."""
import ast
import json
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import Mock

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "portable"))
from mac_developer_id import (APP_ID, HELPER_ID, HELPER_NAME, TEAM_REQUIREMENT,
                              requirement, sign_app, stage_record, sign_plan)


class DeveloperIDTests(unittest.TestCase):
    def setUp(self):
        stage = Path(self.enterContext(tempfile.TemporaryDirectory())).resolve()
        self.app = stage / "Micro-Pandora.app"
        self.exe = self.app / "Contents/MacOS/Micro-Pandora"
        self.helper = self.app / "Contents/Helpers" / HELPER_NAME
        self.framework = self.app / "Contents/Frameworks/QtCore.framework"
        self.library = self.framework / "Versions/A/QtCore"
        for path in (self.exe, self.helper, self.library):
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"\xcf\xfa\xed\xfe" + b"\0" * 4)
        (self.framework / "QtCore").symlink_to("Versions/A/QtCore")
        self.plist = self.app / "Contents/Info.plist"
        self.plist.write_bytes(plistlib.dumps({"CFBundleIdentifier": APP_ID, "CFBundleExecutable": "Micro-Pandora",
                                               "CFBundleShortVersionString": "1.4.52", "CFBundleVersion": "1.4.52"}))
        self.marker = stage / "micro-pandora-developer-id-stage.json"
        self.marker.write_text(json.dumps(stage_record(self.app, "1.4.52")))
        self.identity = "A" * 40

    def test_nested_code_is_signed_inside_out_and_verified(self):
        runner = Mock()
        sign_app(self.app, "1.4.52", self.identity, run=runner)
        commands = [call.args[0] for call in runner.call_args_list]
        signs = [command for command in commands if "--sign" in command]
        self.assertEqual([Path(command[-1]) for command in signs],
                         [self.helper, self.library, self.framework, self.app])
        self.assertTrue(all("--timestamp" in command and "runtime" in command and "--deep" not in command
                            and "--entitlements" not in command for command in signs))
        self.assertIn("-R=" + requirement(HELPER_ID), commands[1])
        self.assertIn("-R=" + TEAM_REQUIREMENT, commands[-4])
        self.assertEqual(commands[-1], ["/usr/bin/codesign", "--verify", "--strict",
                                        "--deep", "-R=" + requirement(APP_ID), str(self.app)])

    def test_wrong_identity_cannot_reach_nested_runtime(self):
        runner = Mock(side_effect=[None, subprocess.CalledProcessError(1, ["codesign"])])
        with self.assertRaises(subprocess.CalledProcessError):
            sign_app(self.app, "1.4.52", self.identity, run=runner)
        self.assertEqual(runner.call_count, 2)
        self.assertEqual(runner.call_args_list[0].args[0][-1], str(self.helper))

    def test_refuses_bad_stage_before_signing(self):
        runner = Mock()
        with self.assertRaises(ValueError):
            sign_app(self.app, "1.4.53", self.identity, run=runner)
        self.marker.unlink()
        with self.assertRaises(ValueError):
            sign_app(self.app, "1.4.52", self.identity, run=runner)
        runner.assert_not_called()
        (self.framework / "external").symlink_to("/usr/bin/true")
        with self.assertRaises(ValueError):
            sign_plan(self.app)

    def test_release_updater_and_runtime_helper_pin_exact_apple_identity(self):
        updater = ast.parse((ROOT / "helpers/release-update").read_text())
        vault = ast.parse((ROOT / "portable/runtime/vault.py").read_text())
        mac_cls = next(node for node in vault.body if isinstance(node, ast.ClassDef) and node.name == "MacStore")
        for module, name, expected in ((updater, "MAC_REQUIREMENT", requirement(APP_ID)),
                                       (mac_cls, "requirement", requirement(HELPER_ID))):
            value = next(node.value for node in module.body if isinstance(node, ast.Assign)
                         and any(isinstance(target, ast.Name) and target.id == name for target in node.targets))
            self.assertEqual(ast.literal_eval(value), expected)
            self.assertNotIn(" or ", expected)


if __name__ == "__main__":
    unittest.main()
