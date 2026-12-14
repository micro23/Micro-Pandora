#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 glintColor;
    vec4 geom;    // protectedCenterPx, protectedWidthPx, centerHeightPx, axisYPx
    vec4 motion;  // targetCenterPx, phase, flash, playing
    vec4 audio;   // bass, mid, high, midAccent
    vec4 wave;    // waveAge, beatStrength, highAccent, 0
    vec4 lyric;   // lyricPulse, lyricPresence, vocal, 0
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
};

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.25)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.75)); }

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
    float prev = bandAt(i0 > 0 ? i0 - 1 : 0);
    float left = bandAt(i0);
    float right = bandAt(i0 + 1);
    float next = bandAt(i0 < 14 ? i0 + 2 : 15);
    // A continuous tangent through successive bands keeps the peaks rounded.
    float a = 0.5 * (-prev + 3.0 * left - 3.0 * right + next);
    float b = 0.5 * (2.0 * prev - 5.0 * left + 4.0 * right - next);
    return clamp(((a * f + b) * f + 0.5 * (right - prev)) * f + left, 0.0, 1.0);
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

// Each fold has two distinct edges. Its width varies along the fabric, so
// the highlights converge where the ribbon turns edge-on.
vec4 silk(float y, float crest, float span, vec4 tone, vec4 ink, float strength)
{
    float distance = crest - y;
    float normalY = inversesqrt(1.0 + dFdx(crest) * dFdx(crest));
    float face = clamp(distance / max(1.0, span), 0.0, 1.0);
    float mask = smoothstep(-1.0, 1.0, distance * normalY)
               * (1.0 - smoothstep(-1.0, 1.0, (distance - span) * normalY));
    float top = abs(distance) * normalY;
    float lower = abs(distance - span) * normalY;
    float filament = abs(distance - span * 0.19) * normalY;
    float material = mask * (0.12 + 0.43 * pow(1.0 - face, 1.8) + 0.07 * face);
    float rim = 0.93 * softLine(top, 1.35) + 0.12 * softLine(lower, 1.2)
              + 0.10 * softLine(filament, 1.00);
    return strength * (mix(tone, ink, 0.33) * material
                     + ink * (rim + 0.28 * exp(-top / 5.0)));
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
    float mirrorScale = mix(1.0, min(0.60, maxDown / max(1.0, limit)), isBelow);

    float hMain = ampMain * mirrorScale;
    float hVocal = ampVocal * mirrorScale;
    float hHigh = ampHigh * mirrorScale;

    vec4 colA = paletteAt(u);
    vec4 edge = inkAt(u);

    float fold = 0.5 + 0.5 * sin(u * 14.0 - phase * 0.78);
    float twist = 0.5 + 0.5 * cos(u * 20.0 + phase * 0.65);
    float widthMain = min(hMain * 0.91, (3.0 + limit * (0.15 + 0.38 * fold) * (0.64 + 0.36 * env)) * mirrorScale);
    float widthVocal = min(hVocal * 0.88, (2.0 + limit * (0.11 + 0.30 * twist) * (0.62 + 0.38 * vocalDrive)) * mirrorScale);
    float widthHigh = min(hHigh * 0.80, (1.0 + limit * (0.025 + 0.085 * fold)) * mirrorScale);

    // The folds share a translucent veil. The crests stay distinct while the
    // fabric between the leading edges catches the same light as the cover.
    float inside = clamp((hMain - absDy) / max(1.0, hMain), 0.0, 1.0);
    float veil = smoothstep(0.0, 0.08, inside) * (1.0 - smoothstep(0.48, 1.0, inside));
    float gloss = exp(-pow((inside - 0.21 - 0.18 * fold) * 2.8, 2.0)) * veil;
    vec4 reflectedLight = mix(edge, glintColor, 0.15 + 0.24 * vocalFocus);
    vec4 light = mix(colA, reflectedLight, 0.33)
               * (veil * (0.10 + 0.10 * env) + gloss * (0.075 + 0.10 * vocalDrive));
    light += silk(absDy, hHigh, widthHigh, colA, edge,
                  (0.28 + 0.30 * high + 0.17 * highAccent) * mix(1.0, 0.36, isBelow));
    light += silk(absDy, hVocal, widthVocal, colA, reflectedLight,
                  (0.50 + 0.37 * vocalDrive + 0.12 * midAccent) * mix(1.0, 0.70, isBelow));
    light += silk(absDy, hMain, widthMain, colA, reflectedLight, 0.76 + 0.35 * env);
    // Fine threads travel through the body of the main fold and cross
    // as its two faces turn. Keep their reflection low under the horizon.
    float weaveA = 0.38 + 0.26 * sin(u * 16.0 - phase * 0.78);
    float weaveB = 0.52 + 0.27 * cos(u * 20.0 + phase * 0.61);
    float strandA = absDy - (hMain - widthMain * weaveA);
    float strandB = absDy - (hMain - widthMain * weaveB);
    float threads = exp(-abs(strandA) / 1.25) * (0.20 + 0.10 * env)
                  + exp(-abs(strandB) / 1.60) * (0.12 + 0.12 * vocalDrive);
    light += reflectedLight * threads * smoothstep(3.0, 11.0, widthMain) * mix(1.0, 0.38, isBelow);
    light *= mix(1.0, 0.49, isBelow) * mix(0.38, 1.0, playing);

    // Mirror horizon axis with kick shockwave
    float axisLine = softLine(dy, 1.4);
    float axisGlow = exp(-absDy * 0.16) * 0.22;
    float centerDist = abs(px.x - motion.x) / max(1.0, fieldSize.x * 0.5);
    float shock = (1.0 - smoothstep(0.0, 0.14, abs(centerDist - wave.x * 1.18)))
                * wave.y * (1.0 - wave.x) * (1.0 - smoothstep(0.0, 12.0, absDy));
    light += edge * (axisLine * (0.45 + 0.45 * bass) + axisGlow * (0.30 + 0.65 * bass));
    light += edge * shock * 0.85 * playing;

    light *= edgeFade;
    fragColor = light / max(1.0, light.a) * qt_Opacity;
}
