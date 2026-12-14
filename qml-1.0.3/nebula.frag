#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 geom;       // protectedCenterPx, protectedWidthPx, centerHeightPx, targetCenterPx
    vec4 motion;     // phase, flash, bass, playing
    vec4 audio;      // mid, high, midAccent, highAccent
    vec4 lyric;      // lyricPulse, lyricPresence, vocal, 0
    vec4 wave;       // current and previous bass onset, age/strength pairs
    vec4 lowerBands;
    vec4 upperBands;
    vec4 shadowTone;
    vec4 glintTone;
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

float shock(float distance, vec2 event) {
    float delta = (distance - 1.38 * event.x) / (0.065 + 0.065 * event.x);
    return exp(-delta * delta) * sqrt(event.y) * (1.0 - event.x);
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
    float energyDrive = clamp(bass * 0.40 + mid * 0.35 + spec * 0.25 + vocal * 0.12, 0.0, 1.0);
    float mask = stageEnvelope(px, clamp(0.28 + energyDrive * 0.72, 0.0, 1.0));
    if (mask <= 0.001) {
        fragColor = vec4(0.0);
        return;
    }

    vec2 uv = (px - vec2(geom.w, fieldSize.y * 0.86)) / max(120.0, min(fieldSize.x * 0.55, fieldSize.y * 0.95));
    float t = phase * 0.085;
    float distance = length(uv * vec2(0.90, 1.16));
    float kick = max(shock(distance, wave.xy), 0.70 * shock(distance, wave.zw)) * playing;

    vec2 q = vec2(
        fbm(uv * 1.75 + vec2(t * 0.52, -t * 0.34)),
        fbm(uv * 1.75 + vec2(-t * 0.40 + 4.1, t * 0.46 + 2.3))
    );
    // Slow drift carries the cloud. Notes change its light and breadth.
    vec2 displaced = uv - uv / max(distance, 0.035) * kick * 0.12;
    vec2 warp = displaced * 2.0 + (1.02 + 0.12 * mid + 0.08 * bass) * q;
    float n1 = fbm(warp + vec2(t * 0.25, -t * 0.62));
    // Lift the same folds on a melodic phrase and settle them as it decays.
    float lift = mid * 0.18 + midAccent * 0.13 + lyricPulse * 0.055;
    float n2 = fbm((warp + vec2(0.0, lift)) * 1.65 - vec2(t * 0.45, t * 0.30) + 3.2);

    // Curtains tighten when calm and open into rich flowing ribbons on beats & lyrics
    float curtainA = pow(exp(-abs(n1 - 0.52) * (8.2 - 3.0 * spec - 1.6 * bass)), 1.65);
    float vocalDrive = clamp(vocal * 0.60 + lyricPulse * 0.75 + lyricPresence * 0.28, 0.0, 1.0);
    float curtainB = pow(exp(-abs(n2 - 0.48) * (9.2 - 2.6 * mid - 2.0 * vocalDrive)), 1.75);
    float cloud = smoothstep(0.34, 0.86, n1 * 0.60 + n2 * 0.40);

    float u = qt_TexCoord0.x + (n1 - 0.5) * 0.20;
    vec4 colA = paletteAt(u);
    float v = 1.0 - qt_TexCoord0.x + (n2 - 0.5) * 0.20;
    vec4 colB = inkAt(v);

    float activeBoost = 0.20 + 0.80 * energyDrive;
    vec4 light = colA * cloud * (0.06 + 0.24 * bass + 0.26 * spec)
               + inkAt(u) * curtainA * (0.14 + 0.62 * spec + 0.24 * flash) * activeBoost
               + colB * curtainB * (0.12 + 0.50 * mid + 0.58 * vocalDrive + 0.32 * midAccent) * activeBoost;

    float halo = exp(-dot(uv * vec2(0.95, 1.3), uv * vec2(0.95, 1.3)) * 2.0);
    light += colA * halo * cloud * (0.45 * bass + 0.10 * flash);

    // The moving front lights the existing wisps as it travels out from the lower center.
    vec4 waveLight = mix(inkAt(u), glintTone, 0.67);
    light += waveLight * kick * (0.63 + 1.45 * curtainA + 0.75 * cloud);
    float foldY = 0.84 - 0.17 * mid - 0.09 * midAccent + (n2 - 0.48) * 0.27;
    float fold = exp(-abs(qt_TexCoord0.y - foldY) / 0.030);
    light += mix(colB, glintTone, 0.36) * fold * (0.35 + 0.65 * curtainB)
           * (0.12 + 0.95 * mid + 0.48 * midAccent) * playing;

    // Stars stay in place as the curtain passes behind them.
    vec2 starGrid = uv * 14.0;
    vec2 cell = floor(starGrid);
    vec2 f = fract(starGrid) - 0.5;
    float rnd = hash21(cell);
    vec2 offset = (vec2(rnd, hash21(cell + 17.3)) - 0.5) * 0.65;
    float starDist = length(f - offset);
    float twinkle = 0.84 + 0.16 * sin(t * 0.8 + rnd * 40.0);
    float trebleHit = 1.0 - exp(-5.0 * highAccent);
    float bright = smoothstep(0.56, 0.94, rnd);
    float star = exp(-starDist * starDist * (120.0 - 60.0 * trebleHit)) * bright
               * (0.035 + 0.22 * high + 1.75 * trebleHit) * twinkle;
    vec2 rays = abs(f - offset);
    float glint = exp(-min(rays.x, rays.y) * 80.0 - max(rays.x, rays.y) * 9.0);
    star += glint * bright * trebleHit * 1.8;
    // Fine folds catch the sibilants and cymbals across the curtain.
    float fringe = exp(-abs(n2 - 0.52) * 35.0);
    light += (mix(colB, glintTone, 0.70) * star + colB * fringe * (0.55 * high + 0.17 * highAccent)) * playing;

    // Preserve deep album cover saturation
    light = light / (1.0 + light.a * 0.45);
    light *= mask * mix(0.26, 1.0, playing);
    vec4 cloudColor = light / max(1.0, light.a);
    // A soft shadow behind the front keeps a sepia or pale cloud distinct
    // from the enlarged cover, without putting a panel behind the visualizer.
    float wake = max(shock(distance + 0.14, wave.xy), 0.70 * shock(distance + 0.14, wave.zw));
    float foldShadow = exp(-abs(qt_TexCoord0.y - foldY - 0.040) / 0.040);
    float shadow = mask * playing * (0.46 * wake * (1.0 - kick) + 0.18 * mid * foldShadow);
    fragColor = mix(cloudColor, shadowTone, clamp(shadow, 0.0, 0.62)) * qt_Opacity;
}
