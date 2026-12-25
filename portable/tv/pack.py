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
    for name in "native_pandora native_pandora_pulse native_pandora_rest native_pandora_rest_session native_pandora_session native_pandora_art cover_art station_art_cache".split():
        f.write(s / "helpers" / (name + ".py"), name + ".py")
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
for p in qml.glob("*.png"):
    put(p, out / "assets" / p.name)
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
        code = code.replace(
            "void main() {",
            """uniform sampler2D plate;
uniform bool drawPlate;
uniform sampler2D paletteStrip;
uniform float colorBand;
void main() {
    if (drawPlate) {
        fragColor = texture(plate, qt_TexCoord0);
        return;
    }""",
        )
        code = code.replace(
            "vec3 light = mix(pigment.rgb",
            """vec3 material = pigment.rgb;
    if (colorBand >= 0.0) {
        // Allocate each ray one eighth of the palette; divide the ray's
        // width at any fractional color boundary so small accents survive.
        float crossRay = (colorBand + clamp(d * 0.42 + 0.5, 0.0, 1.0)) / 8.0;
        float stripe = 1.0 - abs(2.0 * crossRay - 1.0);
        vec3 cover = texture(paletteStrip, vec2(stripe, 0.125)).rgb;
        float chroma = max(cover.r, max(cover.g, cover.b)) - min(cover.r, min(cover.g, cover.b));
        material = mix(pigment.rgb, cover, 0.30 + 0.46 * smoothstep(0.04, 0.36, chroma));
    }
    vec3 light = mix(material""",
        )
        if "vec3 light = mix(material" not in code or "uniform bool drawPlate" not in code:
            raise ValueError("Prism shader interface changed; update the TV conversion")
    if p.stem == "orbit":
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
                "halo = shineAt(materialU) * glow; }",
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
                "moonlight = vec4(moonRGB, 1.0) * moon + moonInk * moonGlow; }",
            )
        )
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
