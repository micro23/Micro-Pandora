#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 geom;       // protectedCenterPx, protectedWidthPx, centerHeightPx, targetCenterPx
    vec4 motion;     // phase, flash, bass, playing
    vec4 audio;      // mid, high, midAccent, highAccent
    vec4 wave;       // waveAge, beatStrength, oldWaveAge, oldBeatStrength
    vec4 lyric;      // lyricPulse, lyricPresence, vocal, 0
    vec4 lowerBands;
    vec4 upperBands;
    vec4 tone0;
    vec4 tone1;
    vec4 tone2;
    vec4 tone3;
    vec4 tone4;
};

vec2 hash22(vec2 p)
{
    vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
    p3 += dot(p3, p3.yzx + 33.33);
    return fract((p3.xx + p3.yz) * p3.zy);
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

vec3 paletteAt(float t)
{
    float s = clamp(t, 0.0, 0.9999) * 4.0;
    int i = int(floor(s));
    float f = fract(s);
    vec3 a = i == 0 ? tone0.rgb : i == 1 ? tone1.rgb : i == 2 ? tone2.rgb : tone3.rgb;
    vec3 b = i == 0 ? tone1.rgb : i == 1 ? tone2.rgb : i == 2 ? tone3.rgb : tone4.rgb;
    return mix(a, b, f);
}

float stageEnvelope(vec2 px)
{
    float center = geom.x;
    float protW = max(140.0, geom.y);
    float cH = geom.z;
    vec2 coverCenter = vec2(center, (fieldSize.y - cH) * 0.42);
    vec2 coverRadius = vec2(protW * 0.56, max(120.0, (fieldSize.y - cH) * 0.54));
    float coverDist = length((px - coverCenter) / coverRadius);
    float clearCover = smoothstep(0.75, 1.48, coverDist);

    float topFade = smoothstep(0.06, 0.32, qt_TexCoord0.y);
    float bottomFade = smoothstep(0.0, 42.0, fieldSize.y - px.y);
    float sideFade = smoothstep(0.0, 0.15, qt_TexCoord0.x) * (1.0 - smoothstep(0.85, 1.0, qt_TexCoord0.x));
    return clearCover * topFade * bottomFade * sideFade;
}

void main()
{
    vec2 px = qt_TexCoord0 * fieldSize;
    float phase = motion.x;
    float flash = motion.y;
    float bass = motion.z;
    float playing = motion.w;
    float mid = audio.x;
    float high = audio.y;
    float midAccent = audio.z;
    float highAccent = audio.w;
    float lyricPulse = lyric.x;
    float vocal = lyric.z;

    float mask = stageEnvelope(px);
    if (mask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 origin = vec2(geom.w, fieldSize.y * 1.12);
    vec2 rel = (px - origin) / max(140.0, min(fieldSize.x * 0.50, fieldSize.y * 0.90));

    // Volumetric prismatic light rays modulated directly by spectrum & vocal/lyric swells
    float angle = atan(rel.x, -rel.y);
    float rayCoord = (angle + 1.25) / 2.50;
    float raySpec = playing > 0.5 ? pow(bandAt(rayCoord), 1.18) : 0.10;
    float rayWave = 0.5 + 0.5 * sin(angle * 15.0 - phase * 1.15);
    float rayBeam = pow(rayWave, 2.2) * exp(-length(rel) * (0.72 - 0.24 * bass));
    vec3 rayTone = paletteAt(clamp(rayCoord, 0.0, 1.0));
    vec3 rays = rayTone * rayBeam * (0.06 + 0.62 * raySpec + 0.24 * flash + 0.22 * lyricPulse);

    // Animated 2D Voronoi crystal lattice
    vec2 vp = px / max(48.0, min(fieldSize.x, fieldSize.y) * 0.145);
    vp.y -= phase * 0.16;
    vec2 ip = floor(vp);
    vec2 fp = fract(vp);

    float d1 = 8.0;
    float d2 = 8.0;
    vec2 cellId = vec2(0.0);
    vec2 minVec = vec2(0.0);
    for (int y = -1; y <= 1; y++) {
        for (int x = -1; x <= 1; x++) {
            vec2 neighbor = vec2(float(x), float(y));
            vec2 rnd = hash22(ip + neighbor);
            vec2 pt = neighbor + 0.5 + 0.38 * sin(phase * 0.52 + 6.2831853 * rnd) - fp;
            float dist = dot(pt, pt);
            if (dist < d1) {
                d2 = d1;
                d1 = dist;
                cellId = rnd;
                minVec = pt;
            } else if (dist < d2) {
                d2 = dist;
            }
        }
    }

    float edgeDist = sqrt(d2) - sqrt(d1);
    float edgeLine = 1.0 - smoothstep(0.012, max(0.032, fwidth(edgeDist) * 2.1), edgeDist);
    float edgeGlow = exp(-edgeDist * (8.2 - 2.6 * mid));

    float cellU = clamp(qt_TexCoord0.x + (cellId.x - 0.5) * 0.16, 0.0, 1.0);
    float rawCellBand = playing > 0.5 ? bandAt(cellU) : 0.10;
    float cellBand = playing > 0.5 ? pow(rawCellBand, 1.25) : 0.10;
    vec3 facetTone = paletteAt(cellU);
    vec3 dispTone = paletteAt(fract(cellU + 0.24));

    // Chromatic facet fill gated strictly by local frequency band energy
    float facetTilt = clamp(0.5 + 0.5 * dot(normalize(minVec + 0.001), vec2(0.7, -0.7)), 0.0, 1.0);
    float facetPulse = smoothstep(0.12, 0.88, cellBand + 0.14 * cellId.y);
    vec3 facetFill = mix(facetTone, dispTone, facetTilt * 0.50) * facetTilt
                   * (0.02 + 0.34 * facetPulse + 0.14 * flash);

    // Beat shockwave + lyric shimmer wave across crystal edges
    float rad = length(rel);
    float shock = (1.0 - smoothstep(0.0, 0.16, abs(rad - wave.x * 1.85))) * wave.y * (1.0 - wave.x);
    float lyricRipple = lyricPulse * (exp(-abs(rad - (0.65 + (1.0 - lyricPulse) * 0.95)) * 3.0) * 0.85 + 0.25 * vocal);

    // 4-point diamond star glints on treble & lyric transients
    vec2 centerRel = abs(minVec);
    float glint = exp(-(centerRel.x * 18.0 + centerRel.y * 4.5)) * exp(-(centerRel.y * 18.0 + centerRel.x * 4.5));
    float star = (exp(-length(minVec) * 9.5) + glint * 1.45)
               * smoothstep(0.58, 0.97, cellId.y)
               * (0.06 + 0.65 * high + 0.92 * highAccent + 0.30 * lyricPulse);

    vec3 edgeCol = mix(facetTone, vec3(1.0), 0.26 + 0.24 * shock + 0.18 * lyricRipple);
    vec3 light = rays
               + facetFill
               + edgeCol * edgeLine * (0.14 + 0.78 * cellBand + 0.30 * midAccent + 0.50 * shock + 0.38 * lyricRipple)
               + facetTone * edgeGlow * (0.06 + 0.24 * mid + 0.20 * shock + 0.16 * vocal)
               + mix(dispTone, vec3(1.0), 0.52) * star * playing;

    light = light / (vec3(1.0) + light * 0.35);
    light *= mask * mix(0.24, 1.0, playing);
    float alpha = clamp(max(light.r, max(light.g, light.b)), 0.0, 1.0);
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
