#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 geom;    // protectedCenterPx, protectedWidthPx, centerHeightPx, axisYPx
    vec4 motion;  // targetCenterPx, phase, flash, playing
    vec4 audio;   // bass, mid, high, midAccent
    vec4 wave;    // waveAge, beatStrength, highAccent, 0
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
    vec4 tone0;
    vec4 tone1;
    vec4 tone2;
    vec4 tone3;
    vec4 tone4;
};

float bandAt(int idx)
{
    int i = clamp(idx, 0, 15);
    int q = i / 4;
    int c = i - q * 4;
    vec4 v = q == 0 ? b0 : q == 1 ? b1 : q == 2 ? b2 : b3;
    return v[c];
}

float smoothBand(float xNorm)
{
    float pos = clamp(xNorm, 0.0, 1.0) * 15.0;
    int i0 = clamp(int(floor(pos)), 0, 14);
    float f = fract(pos);
    f = f * f * (3.0 - 2.0 * f);
    return mix(bandAt(i0), bandAt(i0 + 1), f);
}

vec3 paletteAt(float t)
{
    float s = clamp(t, 0.0, 1.0) * 4.0;
    int i = clamp(int(floor(s)), 0, 3);
    float f = fract(s);
    vec3 a = i == 0 ? tone0.rgb : i == 1 ? tone1.rgb : i == 2 ? tone2.rgb : tone3.rgb;
    vec3 b = i == 0 ? tone1.rgb : i == 1 ? tone2.rgb : i == 2 ? tone3.rgb : tone4.rgb;
    return mix(a, b, f);
}

float limitAt(float xPx)
{
    float center = geom.x;
    float protW = geom.y;
    float cH = geom.z;
    float axisY = geom.w;
    float side = xPx < center ? center - protW * 0.5 : fieldSize.x - (center + protW * 0.5);
    float maxUp = max(16.0, axisY * 0.78);
    if (side <= 0.0) return min(maxUp, cH * 0.62);
    float gap = abs(xPx - center) - protW * 0.5;
    float shoulder = min(max(64.0, fieldSize.x * 0.08), side * 0.60);
    float p = clamp(gap / max(1.0, shoulder), 0.0, 1.0);
    float eased = p * p * (3.0 - 2.0 * p);
    return min(maxUp, mix(cH * 0.68, fieldSize.y * 0.68, eased));
}

float softLine(float dist, float thickness)
{
    return 1.0 - smoothstep(thickness * 0.30, thickness, abs(dist));
}

void main()
{
    vec2 px = qt_TexCoord0 * fieldSize;
    float axisY = geom.w;
    float playing = motion.w;
    float phase = motion.y;
    float flash = motion.z;
    float bass = audio.x;
    float mid = audio.y;
    float high = audio.z;
    float midAccent = audio.w;
    float highAccent = wave.z;

    float edgeFade = smoothstep(0.0, 0.07, qt_TexCoord0.x) * (1.0 - smoothstep(0.93, 1.0, qt_TexCoord0.x));
    float limit = playing > 0.5 ? limitAt(px.x) : geom.z * 0.24;
    float maxDown = max(12.0, fieldSize.y - axisY - 4.0);

    // Symmetrical multi-band harmonic carrier waves centered on targetCenterX
    float u = qt_TexCoord0.x;
    float targetU = clamp(motion.x / max(1.0, fieldSize.x), 0.1, 0.9);
    float symU = abs(u - targetU) / max(targetU, 1.0 - targetU);
    float spec = playing > 0.5 ? smoothBand(u) : 0.14 + 0.06 * sin(u * 12.56);
    float specMir = playing > 0.5 ? smoothBand(1.0 - u) : spec;
    float env = mix(spec, (spec + specMir) * 0.5, 0.25);

    float wave1 = 0.72 + 0.28 * sin(u * 14.0 - phase * 1.45) * cos(symU * 4.5 + phase * 0.6);
    float wave2 = 0.66 + 0.34 * sin(u * 23.0 + phase * 2.05);
    float wave3 = 0.50 + 0.50 * sin(u * 38.0 - phase * 3.25);

    float ampMain = max(3.0, limit * (0.14 + env * 0.86) * (0.62 + 0.38 * wave1 + 0.15 * flash));
    float ampMid = max(2.0, limit * (0.10 + (env * 0.55 + mid * 0.45) * 0.76) * (0.52 + 0.48 * wave2 + 0.18 * midAccent));
    float ampHigh = max(1.5, limit * (0.06 + (high * 0.65 + env * 0.35) * 0.56) * (0.40 + 0.60 * wave3 + 0.24 * highAccent));

    float dy = px.y - axisY;
    float absDy = abs(dy);
    float isBelow = step(0.0, dy);
    float mirrorScale = mix(1.0, min(0.56, maxDown / max(1.0, limit)), isBelow);

    float hMain = ampMain * mirrorScale;
    float hMid = ampMid * mirrorScale;
    float hHigh = ampHigh * mirrorScale;

    vec3 colA = paletteAt(u);
    vec3 colB = paletteAt(clamp(1.0 - u * 0.7 + 0.15, 0.0, 1.0));
    vec3 bright = mix(colA, vec3(1.0), 0.58);

    // Translucent volumetric aurora fill
    float fillMask = 1.0 - smoothstep(hMain - 4.0, hMain + 4.0, absDy);
    float vNorm = clamp(absDy / max(1.0, hMain), 0.0, 1.0);
    float mirrorAtten = mix(1.0, 0.42, isBelow);
    vec3 light = colA * fillMask * (0.11 + 0.26 * (1.0 - vNorm * 0.60) + 0.18 * env) * mirrorAtten * mix(0.45, 1.0, playing);

    // Primary luminous ribbon filament + glow
    float dMain = absDy - hMain;
    light += mix(colA, vec3(1.0), 0.50) * softLine(dMain, 2.2) * (0.55 + 0.45 * env) * mirrorAtten * mix(0.40, 1.0, playing);
    light += colA * exp(-abs(dMain) * 0.09) * (0.20 + 0.30 * bass) * mirrorAtten * playing;

    // Secondary counter-weaving mid filament
    float dMid = absDy - hMid;
    light += mix(colB, vec3(1.0), 0.42) * softLine(dMid, 1.65) * (0.40 + 0.50 * mid + 0.25 * midAccent) * mirrorAtten * mix(0.30, 1.0, playing);
    light += colB * exp(-abs(dMid) * 0.12) * (0.14 + 0.22 * mid) * mirrorAtten * playing;

    // High-frequency overtone shimmer
    float dHigh = absDy - hHigh;
    light += bright * softLine(dHigh, 1.25) * (0.20 + 0.55 * high + 0.40 * highAccent) * mirrorAtten * playing;

    // Mirror horizon axis with expanding kick pulse
    float axisLine = softLine(dy, 1.4);
    float axisGlow = exp(-absDy * 0.16) * 0.24;
    float centerDist = abs(px.x - motion.x) / max(1.0, fieldSize.x * 0.5);
    float shock = (1.0 - smoothstep(0.0, 0.14, abs(centerDist - wave.x * 1.18)))
                * wave.y * (1.0 - wave.x) * (1.0 - smoothstep(0.0, 12.0, absDy));
    light += mix(colA, vec3(1.0), 0.42) * (axisLine * (0.45 + 0.45 * bass) + axisGlow * (0.35 + 0.65 * bass));
    light += mix(tone2.rgb, vec3(1.0), 0.68) * shock * 0.85 * playing;

    light *= edgeFade;
    float alpha = clamp(max(light.r, max(light.g, light.b)), 0.0, 1.0);
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
