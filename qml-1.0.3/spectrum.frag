#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 geom;    // protectedCenterPx, protectedWidthPx, centerHeightPx, floorYPx
    vec4 motion;  // targetCenterPx, phase, flash, playing
    vec4 wave;    // waveAge, beatStrength, bass, high
    vec4 lyric;   // lyricPulse, lyricPresence, vocal, 0
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
    vec4 b4;
    vec4 b5;
    vec4 b6;
    vec4 b7;
    vec4 p0;
    vec4 p1;
    vec4 p2;
    vec4 p3;
    vec4 p4;
    vec4 p5;
    vec4 p6;
    vec4 p7;
};

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.25)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.75)); }

float bandAt(int idx)
{
    int q = idx / 4;
    int c = idx - q * 4;
    vec4 v = q == 0 ? b0 : q == 1 ? b1 : q == 2 ? b2 : q == 3 ? b3
           : q == 4 ? b4 : q == 5 ? b5 : q == 6 ? b6 : b7;
    return c == 0 ? v.x : c == 1 ? v.y : c == 2 ? v.z : v.w;
}

float peakAt(int idx)
{
    int q = idx / 4;
    int c = idx - q * 4;
    vec4 v = q == 0 ? p0 : q == 1 ? p1 : q == 2 ? p2 : q == 3 ? p3
           : q == 4 ? p4 : q == 5 ? p5 : q == 6 ? p6 : p7;
    return c == 0 ? v.x : c == 1 ? v.y : c == 2 ? v.z : v.w;
}

float limitAt(float xPx)
{
    float center = geom.x;
    float protW = geom.y;
    float cH = geom.z;
    float floorY = geom.w;
    float side = xPx < center ? center - protW * 0.5 : fieldSize.x - (center + protW * 0.5);
    float maxBar = max(12.0, floorY - 8.0);
    if (side <= 0.0) return min(maxBar, cH * 0.86);
    float gap = abs(xPx - center) - protW * 0.5;
    float shoulder = min(max(64.0, fieldSize.x * 0.08), side * 0.60);
    float p = clamp(gap / max(1.0, shoulder), 0.0, 1.0);
    float eased = p * p * (3.0 - 2.0 * p);
    float raw = mix(cH, fieldSize.y, eased);
    return min(maxBar, raw * 0.88);
}

float smoothBand(float pos)
{
    float x = clamp(pos, 0.0, 30.9999);
    int i0 = int(floor(x));
    int i1 = i0 + 1;
    float f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(bandAt(i0), bandAt(i1), f);
}

void main()
{
    vec2 px = qt_TexCoord0 * fieldSize;
    float floorY = geom.w;
    float playing = motion.w;
    float phase = motion.y;
    float flash = motion.z;
    float bass = wave.z;
    float lyricPulse = lyric.x;
    float vocal = lyric.z;
    float edgeFade = smoothstep(0.0, 0.06, qt_TexCoord0.x) * (1.0 - smoothstep(0.94, 1.0, qt_TexCoord0.x));

    float slotWidth = fieldSize.x / 32.0;
    float bandPos = clamp(qt_TexCoord0.x, 0.0, 0.9999) * 32.0;
    int idx = int(floor(bandPos));
    float cellX = (fract(bandPos) - 0.5) * slotWidth;

    float limit = playing > 0.5 ? limitAt(px.x) : geom.z * 0.25;
    float colCenterX = (float(idx) + 0.5) * slotWidth;
    float colLimit = playing > 0.5 ? limitAt(colCenterX) : geom.z * 0.25;
    float rawLevel = playing > 0.5 ? bandAt(idx) : 0.08 + 0.04 * sin(float(idx) * 0.45);
    float level = rawLevel;
    float peak = playing > 0.5 ? pow(peakAt(idx), 1.08) : level;

    float barH = max(3.0, colLimit * level);
    float peakH = max(barH, colLimit * peak);
    float halfW = max(1.6, slotWidth * (0.20 + level * 0.14));

    float barU = (idx == 15 || idx == 16) ? 0.5 : (float(idx) + 0.5) / 32.0;
    vec4 colTone = paletteAt(barU);
    vec4 envTone = paletteAt(qt_TexCoord0.x);
    vec4 tipHighlight = inkAt(barU);

    // Vocal/lyric crest wave weaving cleanly across the columns
    float vocalBoost = clamp(vocal * 0.55 + lyricPulse * 0.65, 0.0, 1.0);
    float envRaw = playing > 0.5 ? smoothBand(bandPos - 0.5) : 0.08 + 0.04 * sin(bandPos * 0.45);
    float envLevel = envRaw;
    float envY = floorY - max(3.0, limit * envLevel * 0.90);
    float underEnv = (1.0 - smoothstep(floorY - 4.0, floorY + 2.0, px.y)) * smoothstep(envY - 2.0, envY + 6.0, px.y);
    float envHeightNorm = clamp((floorY - px.y) / max(1.0, floorY - envY), 0.0, 1.0);
    vec4 light = envTone * underEnv * (0.04 + 0.13 * envLevel + 0.12 * envHeightNorm) * (0.42 + 0.58 * playing);

    float envDist = abs(px.y - envY);
    float envLine = 1.0 - smoothstep(0.6, 2.1 + 1.2 * vocalBoost, envDist);
    float envBloom = exp(-envDist * 0.078) * (0.24 + 0.30 * vocalBoost);
    vec4 crestCol = mix(envTone, inkAt(qt_TexCoord0.x), 0.22 + 0.48 * vocalBoost);
    light += crestCol
           * (envLine * (0.38 + 0.50 * envLevel + 0.36 * vocalBoost) + envBloom * (0.25 * vocalBoost + envLevel))
           * mix(0.32, 1.0, playing);

    // Richly saturated album-colored columns without whitewash
    float barTop = floorY - barH;
    float dyTop = max(0.0, barTop - px.y);
    float dyBot = max(0.0, px.y - floorY);
    float dxBar = max(0.0, abs(cellX) - halfW + 1.5);
    float barDist = length(vec2(dxBar, max(dyTop, dyBot))) - 1.5;

    float barBody = 1.0 - smoothstep(-0.8, 0.9, barDist);
    float vFrac = clamp((floorY - px.y) / max(1.0, barH), 0.0, 1.0);
    float tipGlow = pow(vFrac, 1.65);
    float rib = 0.88 + 0.12 * sin(px.y * 0.68 - phase * 3.2 + float(idx) * 0.35);
    vec4 barCol = mix(colTone, tipHighlight, 0.42 + 0.58 * tipGlow);
    light += barCol * barBody * (0.56 + 0.44 * tipGlow + 0.16 * level) * rib * mix(0.30, 1.0, playing);

    float halo = exp(-max(0.0, barDist) * 0.11) * (1.0 - smoothstep(floorY - 3.0, floorY + 3.0, px.y))
               * smoothstep(barTop - 24.0, barTop + 6.0, px.y);
    light += colTone * halo * (0.12 + 0.28 * level + 0.16 * flash) * playing;

    // Floating peak ember cap
    if (playing > 0.5 && peakH - barH > 4.0 && level > 0.08) {
        float peakY = floorY - peakH;
        float pd = length(vec2(max(0.0, abs(cellX) - halfW * 0.95), (px.y - peakY) * 1.45));
        float cap = 1.0 - smoothstep(0.6, 2.1, pd);
        float capGlow = exp(-pd * 0.28) * 0.38;
        light += tipHighlight * (cap * 0.90 + capGlow);
    }

    // Mirrored floor reflection
    if (px.y > floorY) {
        float depth = px.y - floorY;
        float refMax = max(10.0, min(fieldSize.y - floorY, barH * 0.42));
        float refFade = (1.0 - smoothstep(0.0, refMax, depth)) * 0.28;
        float refMask = (1.0 - smoothstep(-1.0, 1.5, abs(cellX) - halfW))
                      * step(depth, barH * 0.45);
        light += colTone * refMask * refFade * (0.32 + 0.68 * level) * mix(0.28, 1.0, playing);
    }

    // Horizon rail + kick shockwave
    float railDist = abs(px.y - floorY);
    float rail = 1.0 - smoothstep(0.4, 1.6, railDist);
    float railGlow = exp(-railDist * 0.14) * 0.24;
    float centerDist = abs(px.x - motion.x) / max(1.0, fieldSize.x * 0.5);
    float shock = (1.0 - smoothstep(0.0, 0.15, abs(centerDist - wave.x * 1.15)))
                * wave.y * (1.0 - wave.x) * (1.0 - smoothstep(0.0, 14.0, railDist));
    light += inkAt(qt_TexCoord0.x) * (rail * (0.42 + 0.45 * bass) + railGlow * (0.35 + 0.65 * bass));
    light += tipHighlight * shock * 0.85 * playing;

    // Fade the surrounding glow at the sides, while keeping the outer bars legible.
    light *= mix(0.80, 1.0, edgeFade) * smoothstep(0.0, 0.009, min(qt_TexCoord0.x, 1.0 - qt_TexCoord0.x));
    float capLine = (1.0 - smoothstep(0.6, 2.2, abs(px.y - barTop)))
                  * (1.0 - smoothstep(halfW - 1.0, halfW + 1.0, abs(cellX)));
    light = mix(light, tipHighlight, capLine * playing * 0.88);
    fragColor = light / max(1.0, light.a) * qt_Opacity;
}
