import hashlib
import sys
import json
import shutil
import zipfile as z
from pathlib import Path as P


def put(src, dst):
    dst.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dst)


if P.cwd() != P(__file__).resolve().parent:
    raise SystemExit("Run from portable/tv via build.sh")
s = P(__file__).resolve().parents[2]
qml = (
    s / P(json.loads((s / "manifest.json").read_text())["entryPoints"]["panel"]).parent
)
d = P("deps")
abis = ("armeabi-v7a", "arm64-v8a")
target = sys.argv[1] if len(sys.argv) > 1 else "tv"
if target not in (*abis, "tv"):
    raise ValueError("Unknown Android target")
out = P("build") / target
if out.exists():
    shutil.rmtree(out)

a = out / "assets/chaquopy"
put(d / "bootstrap-3.11.imy", a / "bootstrap.imy")
# Leave codecs, TLS, networking and the Chaquopy bootstrap intact.
with z.ZipFile(d / "stdlib-pyc.zip") as src, z.ZipFile(a / "stdlib-common.imy", "w", 8) as dest:
    for member in src.namelist():
        if member.split("/")[0] not in {"lib2to3", "distutils", "unittest", "idlelib", "tkinter", "turtledemo"}:
            dest.writestr(member, src.read(member))
with z.ZipFile(d / "certifi.whl") as ca:
    (a / "cacert.pem").write_bytes(ca.read("certifi/cacert.pem"))
    (out / "assets/certifi-LICENSE.txt").write_bytes(
        ca.read(next(n for n in ca.namelist() if n.endswith("/LICENSE")))
    )
for abi in abis if target == "tv" else (target,):
    b = a / "bootstrap-native" / abi
    put(d / f"chaquopy-3.11-{abi}.so", b / "java/chaquopy.so")
    put(
        d / f"libchaquopy_java-3.11-{abi}.so", out / "lib" / abi / "libchaquopy_java.so"
    )
    with (
        z.ZipFile(d / (abi + ".zip")) as src,
        z.ZipFile(a / ("stdlib-" + abi + ".imy"), "w", 8) as f,
    ):
        for n in src.namelist():
            if not n.endswith(".so"):
                continue
            name = P(n).name
            if n.startswith("jniLibs/"):
                (out / "lib" / abi / name).write_bytes(src.read(n))
            elif (
                name.split(".")[0]
                in "_bz2 _ctypes _datetime _lzma _random _sha512 _struct binascii math mmap zlib".split()
            ):
                (b / name).write_bytes(src.read(n))
            else:
                f.writestr(name, src.read(n))
    for t in [abi, "common"] if abi == "armeabi-v7a" or target == abi else [abi]:
        with z.ZipFile(a / ("requirements-" + t + ".imy"), "w") as f:
            f.writestr("empty.txt", "")
with z.ZipFile(a / "app.imy", "w", 8) as f:
    for name in "native_pandora native_pandora_pulse native_pandora_rest native_pandora_rest_session native_pandora_session native_pandora_art cover_art station_art_cache station_library live_radio pins_store radio_logos radio_metadata".split():
        f.write(s / "helpers" / (name + ".py"), name + ".py")
    # Merge TV-only markets without changing the desktop directory or saved IDs.
    shared = s / "helpers/radio_marks"
    marks = json.loads((shared / "index.json").read_text())
    catalog = {row["id"]: row for row in json.loads((s / "helpers/radio_stations.json").read_text())}
    directory = json.loads(P("radio-directory.json").read_text())
    top = directory["top"]
    if (len(top) != 100 or len(set(top)) != 100 or len(directory["metros"]) != 50
            or any(len(keys) != 5 or len(set(keys)) != 5 for keys in directory["metros"].values())):
        raise ValueError("Incomplete TV radio directory")
    listed = set()
    for row in directory["stations"]:
        if row["id"] in listed or not row["url"].startswith("https://") or "?" in row["url"]:
            raise ValueError("Duplicate ID or nonpublic stream for " + row["id"])
        listed.add(row["id"])
        name = row.pop("mark")
        if P(name).name != name or not (P("radio-marks") / name).is_file():
            raise ValueError("Missing TV mark for " + row["id"])
        marks[hashlib.sha256(row["logo"].encode("ascii")).hexdigest()] = name
        catalog[row["id"]] = row
    # Preserve existing search order. Separate market lists reference canonical rows.
    groups = {"nationwide": list(dict.fromkeys(
        [key for key, row in catalog.items() if row["scope"] == "national"] + top)),
        **directory["metros"]}
    if any(key not in listed for keys in groups.values() for key in keys):
        raise ValueError("Unknown TV station")
    f.writestr("radio_groups.json", json.dumps(groups))
    # The saved-library reader can skip unrelated records in this line format.
    f.writestr("radio_stations.json", "[\n" + ",\n".join(
        json.dumps(row, ensure_ascii=False, separators=(",", ":")) for row in catalog.values()) + "\n]\n")
    f.writestr("radio_marks/index.json", json.dumps(marks))
    for name in sorted(set(marks.values())):
        file = shared / name
        f.write(file if file.is_file() else P("radio-marks") / name, "radio_marks/" + name)
    f.write(s / "helpers/lyrics", "lyrics.py")
    f.write("engine.py", "engine.py")
    f.write("updates.py", "updates.py")
(a / "build.json").write_text(
    json.dumps(
        dict(
            python_version="3.11",
            extract_packages=[],
            assets={
                str(p.relative_to(a)): hashlib.sha1(p.read_bytes()).hexdigest()
                for p in a.rglob("*")
                if p.is_file()
            },
        )
    )
)
put(s / "helpers/micro-pandora.png", out / "res/drawable-nodpi/icon.png")
put(s / "portable/firetv-banner.png", out / "res/drawable-nodpi/banner.png")
for feedback_icon in P("feedback-icons").glob("*.xml"):
    put(feedback_icon, out / "res/drawable" / feedback_icon.name)
put(s / "LICENSE", out / "assets/LICENSE.txt")
import re

for p in (s / "portable/fonts").iterdir():
    put(p, out / "assets" / p.name)
for p in (qml / "winamp").iterdir():
    put(p, out / "assets/winamp" / p.name)
for p in qml.glob("*.png"):
    if p.name != "prism-glass.png":
        put(p, out / "assets" / p.name)
put(qml / "starling-sky.jpg", out / "assets/starling-sky.jpg")
put(P("contours.frag"), out / "assets/contours.frag")
for name in ("saturn-disc.vert", "saturn-disc.frag", "saturn-globe.frag"):
    put(P(name), out / "assets" / name)
put(qml / "orbit-spin-albedo.jpg", out / "assets/saturn-albedo.jpg")
put(P("nebula-tv.frag"),out / "assets/nebula.frag")
put(P("nebula-density.jpg"),out / "assets/nebula-density.jpg")
for p in qml.glob("*.frag"):
    if p.stem not in {"orbit", "prism-beam"}:
        continue

    code = p.read_text().replace(
        "#version 440", "#version 300 es\nprecision highp float;\nprecision highp int;"
    )
    code = re.sub(r"layout\(.*?\) (in |out |uniform sampler)", r"\1", code)
    code = re.sub(
        r"layout\(std140.*?\{(.*?)\};",
        lambda m: re.sub(r"\n    (vec|float|mat)", r"\nuniform \1", m[1]),
        code,
        flags=re.S,
    )
    if p.stem == "prism-beam":
        put(P("prism-plate.png"), out / "assets/prism-plate.png")
        put(P("prism-light.vert"), out / "assets/prism-light.vert")
        uniforms = {"optics", "music", "spread", "lowerBands", "upperBands",
                    "lowTravel", "highTravel", "lowAttack", "highAttack", "pigment"}
        if set(re.findall(r"uniform vec4 (\w+);", code)) != uniforms:
            raise ValueError("Prism shader inputs must match Field.Renderer.prism")
    if p.stem == "orbit":
        # Match Saturn's light on the legacy GLES path. Leave the material
        # swatches and the original no-cover lighting intact.
        code = code.replace("void main() {", "uniform vec4 uOrbitGlow;\nvoid main() {")
        code = code.replace(
            "    lit = mix(lit, shineAt(materialU).rgb, limb",
            "    vec4 limbLight = uOrbitGlow.a > 0.0 ? uOrbitGlow : shineAt(materialU);\n"
            "    lit = mix(lit, limbLight.rgb, limb",
        )
        # Only fragments near the planet need cloud, atmosphere and shadow sampling.
        code = (
            code.replace(
                "    vec2 xy = p / radius;",
                """
    vec3 lit = vec3(0.0);
    vec4 halo = vec4(0.0);
    if (dist < radius + 0.17) {
    vec2 xy = p / radius;""",
            )
            .replace("vec3 lit = mineral", "lit = mineral")
            .replace(
                "vec4 halo = shineAt(materialU) * glow;",
                "halo = limbLight * glow; }",
            )
        )
        # Derivatives are computed before branching. Skip optical calculations
        # outside the ring plane, and skip moon lighting on distant fragments.
        for prefix in ("float radius =", "vec3 sunDir =", "float pixel ="):
            line = next(
                line for line in code.splitlines() if line.strip().startswith(prefix)
            )
            code = code.replace(line, "").replace(
                "    float wake =", line + "\n    float wake ="
            )
        code = (
            code.replace(
                "    float wake =",
                """
    float ringAlpha = 0.0;
    vec4 rings = vec4(0.0);
    if (q > 0.32 && q < 1.14) {
    float wake =""",
            )
            .replace("float ringAlpha = 1.0", "ringAlpha = 1.0")
            .replace(
                "vec4 rings = vec4(grain * ringAlpha, ringAlpha);",
                "rings = vec4(grain * ringAlpha, ringAlpha); }",
            )
            .replace(
                "    vec2 moonXY =",
                """
    vec4 moonlight = vec4(0.0);
    if (moonDist < moonRadius + 0.16) {
    vec2 moonXY =""",
            )
            .replace(
                "vec4 moonlight = vec4(moonRGB, 1.0) * moon + moonInk * moonGlow;",
                "moonlight = vec4(moonRGB, 1.0) * moon + (uOrbitGlow.a > 0.0 ? uOrbitGlow : moonInk) * moonGlow; }",
            )
        )
        if code.count("limbLight") != 3 or code.count("uOrbitGlow") != 5:
            raise ValueError("Orbit fallback lighting must follow the Saturn cover glow")
    if p.stem == "orbit":
        # Existing base, ink and shine rows now share the atlas with a new
        # smoothed fourth row. Sample each existing row at its new center.
        rows = {"1.0 / 6.0": "0.125", "0.5": "0.375", "5.0 / 6.0": "0.625"}
        code = re.sub(
            r"(texture\(paletteStrip, vec2\()clamp\(t, 0.0, 1.0\), (1.0 / 6.0|0.5|5.0 / 6.0)",
            lambda m: m[1] + "1.0 - abs(2.0 * clamp(t, 0.0, 1.0) - 1.0), " + rows[m[2]],
            code,
        )
    (out / "assets" / p.name).write_text(code)
