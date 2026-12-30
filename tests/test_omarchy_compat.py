import json
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
SYSTEM_UI = Path("/usr/share/omarchy/shell/Ui")
PORTABLE_UI = ROOT / "portable/imports/qs/Ui"

PROP_DECL_RE = re.compile(r"^\s*(?:readonly\s+)?property\s+\w+\s+(\w+)\s*:", re.M)
BARE_COLOR_RE = re.compile(r"(?<![\w.])Color\s*\.")
PORTABLE_ONLY_ASSIGNMENTS = (
    (re.compile(r"\bcenterInk\s*:"), "OpticalGlyph.centerInk"),
    (re.compile(r"\bopticalIcon\s*:"), "Button.opticalIcon"),
    (re.compile(r"\b_borderSpec\s*:"), "Button._borderSpec"),
)


def active_qml_dir():
    manifest = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))
    return ROOT / Path(manifest["entryPoints"]["panel"]).parent


def strip_comment(line):
    return line.split("//", 1)[0]


def declared_properties(qml_path):
    return set(PROP_DECL_RE.findall(qml_path.read_text(encoding="utf-8")))


class OmarchyCompatTests(unittest.TestCase):
    def test_manifest_meets_marketplace_limits(self):
        manifest = json.loads((ROOT / "manifest.json").read_text(encoding="utf-8"))
        self.assertEqual(manifest.get("schemaVersion"), 1)
        limits = {
            "id": 128,
            "name": 120,
            "version": 64,
            "author": 120,
            "description": 500,
            "license": 120,
        }
        for field, limit in limits.items():
            value = manifest.get(field)
            if field == "license" and value is None:
                continue
            self.assertIsInstance(value, str, f"manifest field {field!r} must be a string")
            normalized = value.strip()
            self.assertTrue(normalized, f"manifest field {field!r} must not be empty")
            self.assertIsNone(re.search(r"[\u0000-\u001f\u007f-\u009f]", normalized), f"{field!r} contains control chars")
            self.assertLessEqual(len(normalized), limit, f"manifest {field!r} is {len(normalized)} chars (limit {limit})")
        self.assertEqual(manifest["id"], manifest["id"].lower())
        self.assertFalse(manifest["id"].startswith("omarchy."))
        section = manifest.get("barWidget", {}).get("defaultSection")
        if section is not None:
            self.assertIn(section, {"left", "centerBegin", "center", "centerEnd", "tray", "right"})
        for entry in manifest.get("entryPoints", {}).values():
            self.assertTrue((ROOT / entry).is_file(), f"missing entry point: {entry}")

    def test_no_portable_only_ui_properties_in_plugin_qml(self):
        qml_dir = active_qml_dir()
        bad = []
        for path in sorted(qml_dir.glob("*.qml")):
            for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                code = strip_comment(line)
                for pattern, label in PORTABLE_ONLY_ASSIGNMENTS:
                    if pattern.search(code):
                        bad.append(f"{path.name}:{n} uses {label}")
        self.assertEqual(bad, [], "Portable-only qs.Ui properties used: " + ", ".join(bad))

    def test_every_text_item_sets_plain_text_format(self):
        qml_dir = active_qml_dir()
        bad = []
        for path in sorted(qml_dir.glob("*.qml")):
            lines = path.read_text(encoding="utf-8").split("\n")
            for i, line in enumerate(lines):
                if not re.match(r"^\s*Text\s*\{\s*$", line):
                    continue
                depth, j, has = 1, i + 1, False
                while j < len(lines) and depth > 0:
                    if depth == 1 and re.match(r"^\s*textFormat\s*:", lines[j]):
                        has = True
                    depth += lines[j].count("{") - lines[j].count("}")
                    j += 1
                if not has:
                    bad.append(f"{path.name}:{i + 1}")
        self.assertEqual(bad, [], "Text items without textFormat: " + ", ".join(bad))

    def test_qml_palette_references_are_qualified(self):
        folders = (*ROOT.glob("qml-*"), ROOT / "mini", ROOT / "portable/imports", ROOT / "portable/runtime", ROOT / "tests")
        bad = []
        for folder in folders:
            if not folder.is_dir():
                continue
            for path in sorted(folder.rglob("*.qml")):
                for n, line in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
                    if BARE_COLOR_RE.search(strip_comment(line)):
                        bad.append(f"{path.relative_to(ROOT)}:{n}")
        self.assertEqual(bad, [], "Use Commons.Color instead of bare Color in " + ", ".join(bad))

    def test_portable_optical_glyph_matches_installed_omarchy_shell(self):
        system_glyph = SYSTEM_UI / "OpticalGlyph.qml"
        portable_glyph = PORTABLE_UI / "OpticalGlyph.qml"
        if not system_glyph.is_file() or not portable_glyph.is_file():
            self.skipTest("Stock Omarchy shell UI is not installed on this host")
        extra = sorted(declared_properties(portable_glyph) - declared_properties(system_glyph))
        self.assertEqual(
            extra,
            [],
            "portable/imports/qs/Ui/OpticalGlyph.qml declares properties missing in Omarchy: " + ", ".join(extra),
        )

    def test_plugin_optical_glyph_assignments_exist_in_installed_omarchy_shell(self):
        system_glyph = SYSTEM_UI / "OpticalGlyph.qml"
        if not system_glyph.is_file():
            self.skipTest("Stock Omarchy shell UI is not installed on this host")
        allowed = declared_properties(system_glyph) | {
            "id", "objectName", "anchors", "x", "y", "z", "width", "height",
            "implicitWidth", "implicitHeight", "visible", "enabled", "opacity",
            "scale", "rotation", "transformOrigin", "clip", "smooth", "antialiasing",
            "Layout", "Accessible",
        }
        assign_re = re.compile(r"^\s*([A-Za-z_]\w*)(?:\.\w+)?\s*:")
        bad = []
        for path in sorted(active_qml_dir().glob("*.qml")):
            lines = path.read_text(encoding="utf-8").splitlines()
            for i, line in enumerate(lines):
                if not re.match(r"^\s*OpticalGlyph\s*\{\s*$", strip_comment(line)):
                    continue
                depth, j = 1, i + 1
                while j < len(lines) and depth > 0:
                    code = strip_comment(lines[j])
                    if depth == 1:
                        match = assign_re.match(code)
                        if match and match.group(1) not in allowed:
                            bad.append(f"{path.name}:{j + 1} assigns OpticalGlyph.{match.group(1)}")
                    depth += code.count("{") - code.count("}")
                    j += 1
        self.assertEqual(bad, [], "Unknown OpticalGlyph properties for Omarchy: " + ", ".join(bad))


if __name__ == "__main__":
    unittest.main()
