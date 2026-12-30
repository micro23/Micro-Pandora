#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

omarchy plugin validate "$ROOT"
echo "omarchy plugin validate ok"

# Every Text item must say how to render its text. Qt's default (AutoText)
# renders anything that looks like HTML, so Pandora metadata could make the
# shell load remote images. Plain text only.
python3 -IS - "$ROOT" <<'PY'
import json, pathlib, re, sys
root = pathlib.Path(sys.argv[1])
panel = root / json.loads((root / "manifest.json").read_text())["entryPoints"]["panel"]
if not panel.is_file() or panel.parent.parent != root or panel.parent.is_symlink() or panel.is_symlink():
    sys.exit("Invalid or missing panel in manifest.json")
bad = []
for path in sorted(panel.parent.glob("*.qml")):
    lines = path.read_text().split("\n")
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
if bad:
    sys.exit("Text items without textFormat: " + ", ".join(bad))
print("every Text item sets textFormat")

# Marketplace scans the portable shims too. Qt 6.12 shadows the shell palette.
bare_color = re.compile(r"(?<![\w.])Color\s*\.")
bad = []
for folder in (*root.glob("qml-*"), root / "mini", root / "portable/imports", root / "portable/runtime", root / "tests"):
    for path in sorted(folder.rglob("*.qml")):
        for n, line in enumerate(path.read_text().splitlines(), 1):
            if bare_color.search(line.split("//", 1)[0]):
                bad.append(f"{path.relative_to(root)}:{n}")
if bad:
    sys.exit("Use Commons.Color instead of bare Color in " + ", ".join(bad))
print("QML palette references are qualified")

# Portable shims must not introduce properties that stock Omarchy's qs.Ui lacks.
portable_only = [
    (re.compile(r"\bcenterInk\s*:"), "OpticalGlyph.centerInk (missing in Omarchy qs.Ui)"),
    (re.compile(r"\bopticalIcon\s*:"), "Button.opticalIcon (missing in Omarchy qs.Ui)"),
    (re.compile(r"\b_borderSpec\s*:"), "Button._borderSpec (missing in Omarchy qs.Ui)"),
]
drift = []
for path in sorted(panel.parent.glob("*.qml")):
    for n, line in enumerate(path.read_text().splitlines(), 1):
        code = line.split("//", 1)[0]
        for pattern, label in portable_only:
            if pattern.search(code):
                drift.append(f"{path.name}:{n} uses {label}")
if drift:
    sys.exit("Portable-only qs.Ui properties used in plugin QML: " + ", ".join(drift))
print("no portable-only qs.Ui properties used")

# Match omacom/omarchy-plugin-marketplace field limits so refresh never fails.
manifest = json.loads((root / "manifest.json").read_text())
limits = {"id": 128, "name": 120, "version": 64, "author": 120, "description": 500, "license": 120}
for field, limit in limits.items():
    value = manifest.get(field)
    if field == "license" and value is None:
        continue
    if not isinstance(value, str) or not value.strip():
        sys.exit(f"manifest field {field!r} is missing or empty")
    if len(value.strip()) > limit:
        sys.exit(f"manifest field {field!r} is {len(value.strip())} chars (marketplace limit is {limit})")
print("manifest fits marketplace field limits")
PY
