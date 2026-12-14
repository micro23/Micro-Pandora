#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 geom;       // protectedCenterPx, protectedWidthPx, centerHeightPx, targetCenterPx
    vec4 motion;     // phase, bass, midrange, treble
    float playing;
    vec4 lowerBands;
    vec4 upperBands;
};

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.25)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.75)); }

float hash21(vec2 p)
{
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p)
{
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 3; i++) {
        v += a * noise(p);
        p = rot * p * 2.04 + vec2(1.7, 9.2);
        a *= 0.5;
    }
    return v;
}

float bandVal(int idx)
{
    vec4 v = idx < 4 ? lowerBands : upperBands;
    int c = idx >= 4 ? idx - 4 : idx;
    return c == 0 ? v.x : c == 1 ? v.y : c == 2 ? v.z : v.w;
}

float bandAt(float t)
{
    float s = clamp(t, 0.0, 0.9999) * 7.0;
    int i0 = int(floor(s));
    int i1 = i0 + 1;
    float f = fract(s);
    return mix(bandVal(i0), bandVal(i1), f * f * (3.0 - 2.0 * f));
}

float stageEnvelope(vec2 px, float breathReach)
{
    float center = geom.x;
    float protW = max(140.0, geom.y);
    float cH = geom.z;
    vec2 coverCenter = vec2(center, (fieldSize.y - cH) * 0.42);
    vec2 coverRadius = vec2(protW * 0.56, max(120.0, (fieldSize.y - cH) * 0.54));
    float coverDist = length((px - coverCenter) / coverRadius);
    float clearCover = smoothstep(0.75, 1.48, coverDist);

    // Aurora rises taller when energy & vocals swell
    float topStart = mix(0.45, 0.04, breathReach);
    float topEnd = mix(0.72, 0.30, breathReach);
    float topFade = smoothstep(topStart, topEnd, qt_TexCoord0.y);
    float bottomFade = smoothstep(0.0, 42.0, fieldSize.y - px.y);
    float sideFade = smoothstep(0.0, 0.15, qt_TexCoord0.x) * (1.0 - smoothstep(0.85, 1.0, qt_TexCoord0.x));
    return clearCover * topFade * bottomFade * sideFade;
}

void main()
{
    vec2 px = qt_TexCoord0 * fieldSize;
    float phase = motion.x;
    float bass = motion.y, mid = motion.z, high = motion.w;
    float spec = bandAt(qt_TexCoord0.x);
    float mask = stageEnvelope(px, 0.43 + 0.17 * mid);
    if (mask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 uv = (px - vec2(geom.w, fieldSize.y * 0.86)) / max(120.0, min(fieldSize.x * 0.55, fieldSize.y * 0.95));
    float t = phase * 0.085;
    // Sustained low notes push the cloud outward; the shader keeps its light steady.
    uv.x /= 1.0 + 0.20 * bass;
    uv.y += 0.11 * mid;

    vec2 q = vec2(
        fbm(uv * 1.75 + vec2(t * 0.52, -t * 0.34)),
        fbm(uv * 1.75 + vec2(-t * 0.40 + 4.1, t * 0.46 + 2.3))
    );
    // Slow drift carries the cloud. Sustained notes bend its folds.
    vec2 warp = uv * 2.0 + (1.02 + 0.10 * mid) * q;
    float n1 = fbm(warp + vec2(t * 0.25, -t * 0.62));
    float n2 = fbm((warp + vec2(0.0, mid * 0.12)) * 1.65 - vec2(t * 0.45, t * 0.30) + 3.2);
    float curtainA = exp(-abs(n1 - 0.52) * (12.5 - 1.8 * spec));
    float curtainB = exp(-abs(n2 - 0.48) * (16.0 - 2.0 * mid));
    float cloud = smoothstep(0.34, 0.86, n1 * 0.60 + n2 * 0.40);

    float u = qt_TexCoord0.x + (n1 - 0.5) * 0.15;
    vec4 base = paletteAt(u);
    vec4 edge = inkAt(qt_TexCoord0.x + (n2 - 0.5) * 0.15);
    vec4 light = base * cloud * 0.24 + inkAt(u) * curtainA * 0.36 + edge * curtainB * 0.38;
    float foldY = 0.84 - mid * 0.12 + (n2 - 0.48) * 0.26;
    light += edge * exp(-abs(qt_TexCoord0.y - foldY) / 0.045) * curtainB * 0.28;

    // Stars hold their brightness. High frequencies gently stretch them.
    vec2 starGrid = (px - vec2(geom.w, fieldSize.y * 0.86)) /
                    max(120.0, min(fieldSize.x * 0.55, fieldSize.y * 0.95)) * 14.0;
    vec2 cell = floor(starGrid);
    float seed = hash21(cell);
    vec2 offset = (vec2(seed, hash21(cell + 17.3)) - 0.5) * 0.65;
    vec2 star = fract(starGrid) - 0.5 - offset;
    star.y /= 1.0 + 0.35 * high;
    light += edge * exp(-dot(star, star) * 150.0) * smoothstep(0.64, 0.96, seed) * 0.34;
    light *= mask * mix(0.30, 1.0, playing);
    fragColor = light / max(1.0, light.a) * qt_Opacity;
}
