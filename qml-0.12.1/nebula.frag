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
    for (int i = 0; i < 4; i++) {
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

vec3 paletteAt(float t)
{
    float s = clamp(t, 0.0, 0.9999) * 4.0;
    int i = int(floor(s));
    float f = fract(s);
    vec3 a = i == 0 ? tone0.rgb : i == 1 ? tone1.rgb : i == 2 ? tone2.rgb : tone3.rgb;
    vec3 b = i == 0 ? tone1.rgb : i == 1 ? tone2.rgb : i == 2 ? tone3.rgb : tone4.rgb;
    return mix(a, b, f);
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
    float flash = motion.y;
    float bass = motion.z;
    float playing = motion.w;
    float mid = audio.x;
    float high = audio.y;
    float midAccent = audio.z;
    float highAccent = audio.w;
    float lyricPulse = lyric.x;
    float lyricPresence = lyric.y;
    float vocal = lyric.z;

    float spec = playing > 0.5 ? bandAt(qt_TexCoord0.x) : 0.10;
    float energyDrive = clamp(bass * 0.40 + mid * 0.35 + spec * 0.25 + lyricPulse * 0.20, 0.0, 1.0);
    float mask = stageEnvelope(px, clamp(0.28 + energyDrive * 0.72, 0.0, 1.0));
    if (mask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 uv = (px - vec2(geom.w, fieldSize.y * 0.86)) / max(120.0, min(fieldSize.x * 0.55, fieldSize.y * 0.95));
    float t = phase * 0.32;

    vec2 q = vec2(
        fbm(uv * 1.75 + vec2(t * 0.52, -t * 0.34)),
        fbm(uv * 1.75 + vec2(-t * 0.40 + 4.1, t * 0.46 + 2.3))
    );
    vec2 warp = uv * 2.0 + (0.95 + 0.80 * mid + 0.50 * bass) * q;
    float n1 = fbm(warp + vec2(t * 0.25, -t * 0.62));
    float n2 = fbm(warp * 1.65 - vec2(t * 0.45, t * 0.30) + 3.2);

    // Curtains tighten when calm and open into rich flowing ribbons on beats & lyrics
    float curtainA = pow(exp(-abs(n1 - 0.52) * (8.2 - 3.0 * spec - 1.6 * bass)), 1.65);
    float vocalDrive = clamp(vocal * 0.60 + lyricPulse * 0.75 + lyricPresence * 0.28, 0.0, 1.0);
    float curtainB = pow(exp(-abs(n2 - 0.48) * (9.2 - 2.6 * mid - 2.0 * vocalDrive)), 1.75);
    float cloud = smoothstep(0.34, 0.86, n1 * 0.60 + n2 * 0.40);

    vec3 colA = paletteAt(clamp(qt_TexCoord0.x * 0.78 + n1 * 0.28, 0.0, 1.0));
    vec3 colB = paletteAt(clamp(1.0 - qt_TexCoord0.x * 0.72 + n2 * 0.26, 0.0, 1.0));

    float activeBoost = 0.20 + 0.80 * energyDrive;
    vec3 light = colA * cloud * (0.06 + 0.24 * bass + 0.26 * spec)
               + mix(colA, vec3(1.0), 0.16) * curtainA * (0.14 + 0.62 * spec + 0.24 * flash) * activeBoost
               + mix(colB, vec3(1.0), 0.18) * curtainB * (0.12 + 0.50 * mid + 0.58 * vocalDrive + 0.32 * midAccent) * activeBoost;

    // Bass shock-ripples from stage center
    float distR = length(vec2(uv.x * 0.62, uv.y * 1.22));
    float r1 = (1.0 - smoothstep(0.0, 0.13, abs(distR - wave.x * 1.65))) * wave.y * (1.0 - wave.x);
    float r2 = (1.0 - smoothstep(0.0, 0.11, abs(distR - wave.z * 1.55))) * wave.w * (1.0 - wave.z);
    light += mix(colB, vec3(1.0), 0.28) * (r1 * 0.52 + r2 * 0.34) * (0.35 + 0.75 * cloud) * playing;

    // Treble & lyric pinpoint stardust
    vec2 starGrid = uv * 14.0 + q * 1.6 + vec2(0.0, -t * 0.75);
    vec2 cell = floor(starGrid);
    vec2 f = fract(starGrid) - 0.5;
    float rnd = hash21(cell);
    vec2 offset = (vec2(rnd, hash21(cell + 17.3)) - 0.5) * 0.65;
    float starDist = length(f - offset);
    float twinkle = 0.45 + 0.55 * sin(phase * 3.8 + rnd * 40.0);
    float star = exp(-starDist * starDist * 96.0) * smoothstep(0.68, 0.99, rnd)
               * (0.10 + 0.72 * high + 0.92 * highAccent + 0.35 * lyricPulse) * twinkle;
    light += mix(colB, vec3(1.0), 0.52) * star * playing;

    // Preserve deep album cover saturation
    light = light / (vec3(1.0) + light * 0.45);
    light *= mask * mix(0.26, 1.0, playing);
    float alpha = clamp(max(light.r, max(light.g, light.b)), 0.0, 1.0);
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
