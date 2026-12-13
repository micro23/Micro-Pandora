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
    vec4 lyric;   // lyricPulse, lyricPresence, vocal, 0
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
    int q = idx / 4;
    int c = idx - q * 4;
    vec4 v = q == 0 ? b0 : q == 1 ? b1 : q == 2 ? b2 : b3;
    return c == 0 ? v.x : c == 1 ? v.y : c == 2 ? v.z : v.w;
}

float smoothBand(float xNorm)
{
    float pos = clamp(xNorm, 0.0, 0.9999) * 15.0;
    int i0 = int(floor(pos));
    float f = fract(pos);
    f = f * f * (3.0 - 2.0 * f);
    return mix(bandAt(i0), bandAt(i0 + 1), f);
}

vec3 paletteAt(float t)
{
    float s = clamp(t, 0.0, 0.9999) * 4.0;
    int i = int(floor(s));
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
    float lyricPulse = lyric.x;
    float lyricPresence = lyric.y;
    float vocal = lyric.z;

    float edgeFade = smoothstep(0.0, 0.07, qt_TexCoord0.x) * (1.0 - smoothstep(0.93, 1.0, qt_TexCoord0.x));
    float limit = playing > 0.5 ? limitAt(px.x) : geom.z * 0.24;
    float maxDown = max(12.0, fieldSize.y - axisY - 4.0);

    // Direct 16-band spectrum contour centered cleanly on targetCenterX
    float u = qt_TexCoord0.x;
    float targetU = clamp(motion.x / max(1.0, fieldSize.x), 0.1, 0.9);
    float symU = abs(u - targetU) / max(targetU, 1.0 - targetU);
    float spec = playing > 0.5 ? pow(smoothBand(u), 1.10) : 0.12 + 0.05 * sin(u * 12.56);
    float specMir = playing > 0.5 ? pow(smoothBand(1.0 - u), 1.10) : spec;
    float env = mix(spec, (spec + specMir) * 0.5, 0.20);

    float wave1 = 0.84 + 0.16 * sin(u * 11.0 - phase * 1.25) * cos(symU * 3.5 + phase * 0.5);
    float vocalFocus = exp(-symU * symU * 3.2);
    float vocalDrive = clamp(vocal * 0.65 + lyricPulse * 0.72 + lyricPresence * 0.28, 0.0, 1.0);
    float vocalRipple = 0.68 + 0.32 * sin(symU * 14.0 - phase * 2.2);

    float ampMain = max(3.0, limit * (0.08 + env * 0.92) * (wave1 + 0.14 * flash));
    float ampVocal = max(2.0, limit * (0.05 + (mid * 0.42 + vocalDrive * 0.58) * (0.45 + 0.55 * vocalFocus)) * vocalRipple);
    float ampHigh = max(1.5, limit * (0.04 + (high * 0.65 + env * 0.35) * 0.48) * (0.65 + 0.35 * sin(u * 32.0 - phase * 2.8)));

    float dy = px.y - axisY;
    float absDy = abs(dy);
    float isBelow = step(0.0, dy);
    float mirrorScale = mix(1.0, min(0.56, maxDown / max(1.0, limit)), isBelow);

    float hMain = ampMain * mirrorScale;
    float hVocal = ampVocal * mirrorScale;
    float hHigh = ampHigh * mirrorScale;

    vec3 colA = paletteAt(u);
    vec3 colB = paletteAt(clamp(1.0 - u * 0.7 + 0.15, 0.0, 1.0));
    vec3 vocalCol = mix(tone2.rgb, vec3(1.0), 0.22 + 0.15 * lyricPulse);

    // Rich saturated album-cover aurora fill
    float fillMask = 1.0 - smoothstep(hMain - 4.0, hMain + 4.0, absDy);
    float vNorm = clamp(absDy / max(1.0, hMain), 0.0, 1.0);
    float mirrorAtten = mix(1.0, 0.44, isBelow);
    vec3 light = colA * fillMask * (0.14 + 0.28 * (1.0 - vNorm * 0.55) + 0.20 * env) * mirrorAtten * mix(0.40, 1.0, playing);

    // Primary audio-faithful ribbon filament
    float dMain = absDy - hMain;
    light += mix(colA, vec3(1.0), 0.26) * softLine(dMain, 2.2) * (0.48 + 0.52 * env) * mirrorAtten * mix(0.38, 1.0, playing);
    light += colA * exp(-abs(dMain) * 0.09) * (0.18 + 0.28 * bass) * mirrorAtten * playing;

    // Expressive vocal & lyric shimmer strand focused smoothly around center stage
    float dVocal = absDy - hVocal;
    light += vocalCol * softLine(dVocal, 1.8 + 0.9 * lyricPulse) * (0.32 + 0.74 * vocalDrive + 0.28 * midAccent) * mirrorAtten * mix(0.25, 1.0, playing);
    light += mix(tone2.rgb, tone3.rgb, 0.30) * exp(-abs(dVocal) * 0.095) * (0.12 + 0.30 * vocalDrive) * mirrorAtten * playing;

    // Delicate high-frequency overtone thread on treble/hi-hat hits
    float dHigh = absDy - hHigh;
    light += mix(colB, vec3(1.0), 0.30) * softLine(dHigh, 1.2) * (0.16 + 0.52 * high + 0.45 * highAccent) * mirrorAtten * playing;

    // Mirror horizon axis with kick shockwave
    float axisLine = softLine(dy, 1.4);
    float axisGlow = exp(-absDy * 0.16) * 0.22;
    float centerDist = abs(px.x - motion.x) / max(1.0, fieldSize.x * 0.5);
    float shock = (1.0 - smoothstep(0.0, 0.14, abs(centerDist - wave.x * 1.18)))
                * wave.y * (1.0 - wave.x) * (1.0 - smoothstep(0.0, 12.0, absDy));
    light += mix(colA, vec3(1.0), 0.22) * (axisLine * (0.45 + 0.45 * bass) + axisGlow * (0.30 + 0.65 * bass));
    light += mix(tone2.rgb, vec3(1.0), 0.42) * shock * 0.85 * playing;

    light *= edgeFade;
    float alpha = clamp(max(light.r, max(light.g, light.b)), 0.0, 1.0);
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
