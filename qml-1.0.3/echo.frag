#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    float skyPad;
    vec4 motion;   // progress, phase, bass, playing
    vec4 wave;     // high, flash, waveAge, beatStrength
    vec4 lyric;    // lyricPulse, lyricPresence, vocal, 0
    vec4 rear0;
    vec4 rear1;
    vec4 rear2;
    vec4 rear3;
    vec4 rear4;
    vec4 rear5;
    vec4 rear6;
    vec4 rear7;
    vec4 s0a;
    vec4 s0b;
    vec4 s0c;
    vec4 s0d;
    vec4 s1a;
    vec4 s1b;
    vec4 s1c;
    vec4 s1d;
    vec4 s2a;
    vec4 s2b;
    vec4 s2c;
    vec4 s2d;
    vec4 s3a;
    vec4 s3b;
    vec4 s3c;
    vec4 s3d;
    vec4 s4a;
    vec4 s4b;
    vec4 s4c;
    vec4 s4d;
    vec4 s5a;
    vec4 s5b;
    vec4 s5c;
    vec4 s5d;
    vec4 s6a;
    vec4 s6b;
    vec4 s6c;
    vec4 s6d;
};

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.25)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.75)); }

float sliceBand(int slice, int bin)
{
    vec4 v;
    if (slice == 1) v = bin < 4 ? s0a : bin < 8 ? s0b : bin < 12 ? s0c : s0d;
    else if (slice == 2) v = bin < 4 ? s1a : bin < 8 ? s1b : bin < 12 ? s1c : s1d;
    else if (slice == 3) v = bin < 4 ? s2a : bin < 8 ? s2b : bin < 12 ? s2c : s2d;
    else if (slice == 4) v = bin < 4 ? s3a : bin < 8 ? s3b : bin < 12 ? s3c : s3d;
    else if (slice == 5) v = bin < 4 ? s4a : bin < 8 ? s4b : bin < 12 ? s4c : s4d;
    else if (slice == 6) v = bin < 4 ? s5a : bin < 8 ? s5b : bin < 12 ? s5c : s5d;
    else v = bin < 4 ? s6a : bin < 8 ? s6b : bin < 12 ? s6c : s6d;
    int c = bin - (bin / 4) * 4;
    return c == 0 ? v.x : c == 1 ? v.y : c == 2 ? v.z : v.w;
}

float sampleSlice(int slice, float xNorm)
{
    float pos = clamp(xNorm, 0.0, 0.9999) * 15.0;
    int i0 = int(floor(pos));
    float f = fract(pos);
    f = f * f * (3.0 - 2.0 * f);
    return mix(sliceBand(slice, i0), sliceBand(slice, i0 + 1), f);
}

void main()
{
    vec2 px = qt_TexCoord0 * vec2(fieldSize.x, fieldSize.y + skyPad) - vec2(0.0, skyPad);
    float progress = motion.x;
    float bass = motion.z;
    float playing = motion.w;
    float flash = wave.y;
    float lyricPulse = lyric.x;
    float vocal = lyric.z;

    float horizonY = fieldSize.y * 0.29;
    float floorH = max(1.0, fieldSize.y - horizonY);
    float edgeFade = smoothstep(0.0, 0.08, qt_TexCoord0.x) * (1.0 - smoothstep(0.92, 1.0, qt_TexCoord0.x));

    float vDepth = clamp((px.y - horizonY) / floorH, 0.0, 1.0);
    float perspScale = mix(0.38, 1.0, sqrt(vDepth));
    float worldX = (qt_TexCoord0.x - 0.5) / max(0.25, perspScale) + 0.5;
    float inGrid = smoothstep(0.0, 0.04, worldX) * (1.0 - smoothstep(0.96, 1.0, worldX));

    vec4 light = vec4(0.0);
    vec4 horTone = inkAt(qt_TexCoord0.x);

    // Subtle album-colored sun/aurora behind horizon (restrained so 3D ridges dominate)
    vec2 sunCenter = vec2(fieldSize.x * 0.5, horizonY + 2.0);
    vec2 sunDelta = (px - sunCenter) / vec2(max(40.0, fieldSize.x * 0.13), max(24.0, horizonY * 0.88));
    float sunDist = length(sunDelta);
    float sunBody = (1.0 - smoothstep(0.58, 1.0, sunDist)) * step(px.y, horizonY + 2.0);
    float sunStripes = 0.64 + 0.36 * sin(px.y * 0.55);
    float sunHalo = exp(-sunDist * 1.75) * (0.08 + 0.14 * bass + 0.12 * flash + 0.10 * lyricPulse);
    light += paletteAt(0.5 - sunDelta.y * 0.35)
           * (sunBody * sunStripes * (0.16 + 0.22 * bass) + sunHalo) * mix(0.35, 1.0, playing);

    // Horizon baseline + live 32-band equalizer crown above horizon
    float horDist = abs(px.y - horizonY);
    float horWidth = 1.0 - smoothstep(0.36, 0.44, abs(qt_TexCoord0.x - 0.5));
    float horLine = (1.0 - smoothstep(0.5, 1.7, horDist)) * horWidth;
    float horGlow = exp(-horDist * (0.22 - 0.10 * wave.x)) * horWidth * (0.16 + 0.30 * bass + 0.16 * lyricPulse);
    light += horTone * (horLine * 0.58 + horGlow) * mix(0.40, 1.0, playing);

    if (px.y < horizonY && abs(qt_TexCoord0.x - 0.5) < 0.39) {
        float hu = (qt_TexCoord0.x - 0.11) / 0.78;
        float barPos = clamp(hu, 0.0, 0.9999) * 32.0;
        int bi = int(floor(barPos));
        vec4 group = bi < 4 ? rear0 : bi < 8 ? rear1 : bi < 12 ? rear2 : bi < 16 ? rear3
                   : bi < 20 ? rear4 : bi < 24 ? rear5 : bi < 28 ? rear6 : rear7;
        int lane = bi - 4 * (bi / 4);
        float level = lane == 0 ? group.x : lane == 1 ? group.y : lane == 2 ? group.z : group.w;
        float bVal = playing * level;
        float bH = mix(2.0, max(2.0, horizonY + skyPad - 3.0), bVal * (2.0 - bVal));
        float cell = abs(fract(barPos) - 0.5);
        float pillar = (1.0 - smoothstep(0.24, 0.36, cell))
                     * (1.0 - smoothstep(bH - 2.0, bH + 1.0, horizonY - px.y));
        float barU = (bi == 15 || bi == 16) ? 0.5 : (float(bi) + 0.5) / 32.0;
        vec4 bTone = paletteAt(barU);
        float tip = 1.0 - smoothstep(1.0, 4.0, abs(horizonY - px.y - bH));
        light += mix(bTone, inkAt(barU), 0.45 + 0.55 * tip) * pillar
               * (0.38 + 0.62 * bVal + 0.35 * tip) * mix(0.30, 1.0, playing);
    }

    // Perspective floor grid lines
    if (px.y >= horizonY) {
        float railCoord = worldX * 8.0;
        float railDist = abs(fract(railCoord) - 0.5) / max(0.001, fwidth(railCoord));
        float railLine = (1.0 - smoothstep(0.4, 1.6, railDist)) * inGrid;
        float depthCoord = vDepth * 7.0 - progress;
        float crossDist = abs(fract(depthCoord) - 0.5) / max(0.001, fwidth(depthCoord));
        float crossLine = (1.0 - smoothstep(0.4, 1.6, crossDist)) * inGrid;
        float gridFade = smoothstep(0.0, 0.14, vDepth) * (1.0 - smoothstep(0.84, 1.0, vDepth));
        vec4 gridCol = paletteAt(clamp(worldX, 0.0, 1.0));
        light += gridCol * (railLine * 0.18 + crossLine * 0.13) * gridFade * mix(0.32, 1.0, playing);
    }

    // 7 scrolling 3D mountain ridges painted back-to-front with crisp album hues & lyric highlight
    float ridgeAlpha = 0.0;
    for (int i = 0; i < 7; i++) {
        float d = clamp((float(i) + progress) / 7.0, 0.0, 1.0);
        float pPersp = pow(d, 1.35);
        float baseY = horizonY + floorH * (0.06 + 0.90 * pPersp);
        float rowScale = mix(0.42, 0.96, d);
        float rowU = (qt_TexCoord0.x - 0.5) / rowScale + 0.5;
        if (rowU < 0.0 || rowU > 1.0) continue;

        float rowEdge = smoothstep(0.0, 0.08, rowU) * (1.0 - smoothstep(0.92, 1.0, rowU));
        float smoothedAmp = sampleSlice(i + 1, rowU);
        float ridgeH = floorH * (0.014 + smoothedAmp * (0.38 + 0.34 * d));
        float crestY = baseY - ridgeH;

        float ridgeDist = px.y - crestY;
        float bodyMask = smoothstep(-1.0, 1.5, ridgeDist) * (1.0 - smoothstep(baseY - 4.0, baseY + 4.0, px.y)) * rowEdge;
        float crestLine = (1.0 - smoothstep(0.5, 2.3, abs(ridgeDist))) * rowEdge;
        float crestGlow = exp(-abs(ridgeDist) * 0.15) * (0.18 + 0.40 * smoothedAmp) * rowEdge;
        float slopeShade = 1.0 - clamp(ridgeDist / max(1.0, ridgeH), 0.0, 1.0);
        float rib = 0.86 + 0.14 * cos(rowU * 50.265);
        float depthFade = smoothstep(0.0, 0.12, d) * (1.0 - smoothstep(0.86, 1.0, d));

        vec4 rTone = paletteAt(rowU);
        float vocalWave = (1.0 - d * 0.75) * exp(-pow((rowU - 0.5) * 2.2, 2.0)) * (lyricPulse * 0.75 + vocal * 0.35);
        vec4 slopeCol = rTone * (0.14 + 0.36 * pow(slopeShade, 1.5) + 0.18 * smoothedAmp) * rib;
        vec4 ridgeGlow = inkAt(rowU) * crestLine * (0.50 + 0.54 * smoothedAmp + 0.36 * vocalWave)
                       + rTone * crestGlow;

        float occ = bodyMask * depthFade * 0.85;
        light = light * (1.0 - occ) + (slopeCol * bodyMask + ridgeGlow) * depthFade * mix(0.28, 1.0, playing);
        ridgeAlpha = max(ridgeAlpha, occ);
    }

    light *= edgeFade;
    light.a = max(light.a, ridgeAlpha * 0.55 * edgeFade);
    fragColor = light / max(1.0, light.a) * qt_Opacity;
}
