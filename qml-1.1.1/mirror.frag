#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 geom;    // protectedCenterPx, protectedWidthPx, centerHeightPx, axisYPx
    vec4 motion;  // targetCenterPx, phase, flash, playing
    vec4 audio;   // bass, mid, high, midAccent
    vec4 wave;    // waveAge, beatStrength, highAccent, 0
    vec4 lyric;   // lyricPulse, lyricPresence, vocal, panoramic
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
};

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 1.0 / 6.0)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.5)); }
vec4 shineAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 5.0 / 6.0)); }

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

float square(float value) { return value * value; }

float softLine(float dist, float thickness)
{
    return 1.0 - smoothstep(thickness * 0.30, thickness, abs(dist));
}

// Each fold has two distinct edges. Its width varies along the fabric, so
// the highlights converge where the ribbon turns edge-on.
vec4 silk(float y, float crest, float span, vec4 tone, vec4 ink, float strength, float slope)
{
    float distance = crest - y;
    float normalY = inversesqrt(1.0 + slope * slope);
    float facing = 0.52 + 0.48 * slope * normalY;
    float face = clamp(distance / max(1.0, span), 0.0, 1.0);
    float mask = smoothstep(-1.0, 1.0, distance * normalY)
               * (1.0 - smoothstep(-1.0, 1.0, (distance - span) * normalY));
    float top = abs(distance) * normalY;
    float lower = abs(distance - span) * normalY;
    float material = mask * (0.09 + (0.31 + 0.24 * facing) * square(1.0 - face)
                          + 0.13 * (1.0 - facing) * face * face);
    float rim = (0.70 + 0.38 * facing) * softLine(top, 1.35) + (0.12 + 0.15 * (1.0 - facing)) * softLine(lower, 1.15);
    return strength * (mix(tone, ink, 0.42) * material
                     + ink * (rim + (0.19 + 0.18 * facing) * exp(-top / 5.0)));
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
    float voiceCenter = targetU + (0.074 * (mid - bass) + 0.055 * sin(phase * 0.61) * vocalDrive) * playing;
    float voiceU = (u - voiceCenter) / max(targetU, 1.0 - targetU);
    float anchored = 0.68 + 0.32 * sin(abs(voiceU) * 14.0 - phase * 2.2);
    float traveling = 0.69 + 0.31 * cos(voiceU * 12.3 - phase * 1.35 + 0.42 * specMir);
    float vocalRipple = mix(anchored, traveling, 0.44) + 0.06 * vocalFocus * vocalDrive;

    float lane = min(1.0, abs(voiceU) * 2.00);
    float widthDrive = lyric.w * playing * lane * (2.0 - lane)
                     * (0.18 + 0.25 * bass + 0.17 * vocalDrive);
    float ampMain = max(3.0, limit * (0.08 + env * 0.87 + widthDrive) * (wave1 + 0.14 * flash));
    float ampVocal = max(2.0, limit * (0.05 + widthDrive * 0.82 + (mid * 0.42 + vocalDrive * 0.58) * (0.45 + 0.55 * vocalFocus)) * vocalRipple);
    float voiceKnot = exp(-square((u - voiceCenter) / (0.105 + 0.075 * mid)));
    ampVocal += limit * 0.145 * voiceKnot * vocalDrive * playing;
    // A high note lifts a separate, fine silk edge through the midrange fold.
    float trebleBand = mix(high, specMir, 0.34);
    float ampHigh = max(1.5, limit * (0.04 + widthDrive * 0.85 + trebleBand * (0.56 + 0.22 * highAccent))
                  * (0.60 + 0.40 * sin(u * 25.0 - phase * 2.8)));

    // The two planes meet at a shared, slowly traveling knot.
    float pinch = mix(1.0, 0.04 + 0.96 * smoothstep(0.0, 1.0, abs(voiceU) * 6.0), lyric.w * playing);
    float glide = .5+.5*cos(voiceU*7.4+phase*.82);
    ampMain += limit*lyric.w*playing*(.082+.31*glide);
    ampVocal += limit*lyric.w*playing*(.09+.30*(1.-glide));
    ampHigh += limit*lyric.w*playing*(.05+.17*(.5+.5*sin(voiceU*9.2-phase*.71)));
    // A soft knee preserves curved crests on a sustained bass note.
    float excessHeight = max(0.,ampMain-.78*limit);
    ampMain -= excessHeight*excessHeight / max(1.,excessHeight + .37*limit);
    ampMain *= pinch;
    ampVocal *= pinch;
    ampHigh *= pinch;
    float dy = px.y - axisY;
    float absDy = abs(dy);
    // A second horizon catches the ribbon's reflected light. Only the
    // landscape below the lowest fold uses the water projection.
    float horizon = min(maxDown*.392,limit*.43);
    float depth = max(0.,dy - horizon);
    float water = smoothstep(.0,max(3.,.031*maxDown),depth)*lyric.w;
    // Compress the wave spacing in the distance, with independent
    // cross-currents to avoid a repeating horizontal comb.
    float lakeV = depth / (1.+.006*depth);
    float ripple = sin(.88*lakeV + 1.56*sin(.027*px.x - phase + lakeV*.46) + phase*.38);
    float shimmer = sin(1.63*lakeV - phase*.93 + 1.74*ripple + u*13.);
    float stretch = depth / max(1.,maxDown-horizon);
    float surface = abs(.52*depth + .094*limit*(.17+stretch)*(shimmer+ripple));
    float isBelow = step(0.0, dy);
    float mirrorScale = mix(1.0, min(0.60 + lyric.w * 0.40, maxDown / max(1.0, limit)), isBelow);

    // The lower ribbon is foreshortened by its approach to the water.
    // This avoids folding the image back on itself at the horizon.
    mirrorScale *= mix(1.,.63,isBelow*lyric.w);
    // A thread with independent phase travels through both banks.
    // It crosses the axial gap without brightening the whole horizon.
    float strand = limit*.24*sin(voiceU*8.2-phase*.93)*lyric.w;
    float hMain = ampMain * mirrorScale;
    float hVocal = ampVocal * mirrorScale;
    float hHigh = ampHigh * mirrorScale;
    // Compress only the lowest tips near the water. Cropping the whole
    // reflection to one horizon made loud notes look like sliced peaks.
    if (isBelow*lyric.w>.5) {
        vec3 heights = vec3(hMain, hVocal, hHigh);
        vec3 over = max(vec3(0.),heights-.59*horizon);
        heights -= over*over / (over+max(.1,.37*horizon));
        hMain = heights.x;
        hVocal = heights.y;
        hHigh = heights.z;
    }

    // Evaluate derivatives in a uniform branch. Slopes are in logical
    // coordinates even on a Retina display or a scaled desktop.
    vec3 slopes = dFdx(vec3(hMain, hVocal, hHigh)) / max(0.001, dFdx(px.x));
    vec3 reach = vec3(hMain, hVocal, hHigh)
               + sqrt(1.0 + slopes * slopes) * vec3(27.0, max(27.0, 0.28 * limit), 27.0);
    vec2 centerRay = vec2((u - voiceCenter) * fieldSize.x, dy * 1.25);
    float glowRadius = max(0.08 * fieldSize.x, 1.0);
    float focusDist = dot(centerRay, centerRay) / square(glowRadius);
    if (absDy > max(reach.x, max(reach.y, reach.z)) && (lyric.w < 0.5 || focusDist > 1.0) && (lyric.w < .5 || dy < horizon - 34.)) {
        fragColor = vec4(0.0);
        return;
    }
    if (water > .0) {
        // Reflected radiance only. Avoid re-evaluating every silk strand,
        // glow and grain for the water portion of the screen.
        vec3 waterColor = inkAt(u).rgb;
        vec3 glimmer = shineAt(u).rgb;
        float wavelet = .5+.5*shimmer;
        float flare = wavelet*wavelet * (.6+.4*ripple) * (.78+.22*cos(px.x*.081+depth*.19));
        float streak = exp(-abs(voiceU)*11.);
        float fray = abs(surface-hMain);
        float fringe = exp(-fray/max(1.8,.11*horizon)) + .22*exp(-fray/max(3.,.65*horizon));
        float tail = exp(-abs(surface-hVocal)/max(1.8,.10*horizon));
        float reflected = (fringe+.53*tail)*(.16+1.22*flare) + .081*wavelet;
        float beam = exp(-surface/max(2.,horizon))*(.31+1.64*flare);
        vec3 rgb = (waterColor*reflected + glimmer*beam*streak)
                 * edgeFade * (1.-.58*stretch)*water*playing;
        rgb += glimmer * (.035+.41*streak)*exp(-.13*depth);
        rgb = min(rgb,vec3(1.));
        fragColor = vec4(rgb,max(rgb.r,max(rgb.g,rgb.b)))*qt_Opacity;
        return;
    }
    vec4 colA = paletteAt(u);
    vec4 edge = inkAt(u);
    vec4 glint = shineAt(u);

    float fold = 0.5 + 0.5 * sin(u * 14.0 - phase * 0.78);
    float twist = 0.5 + 0.5 * cos(u * 20.0 + phase * 0.65);
    float widthMain = min(hMain * 0.91, (3.0 + limit * (0.15 + 0.38 * fold) * (0.64 + 0.36 * env)) * mirrorScale);
    widthMain = min(hMain * 0.93, widthMain + voiceKnot * min(hMain * 0.28, max(0.0, hMain - hVocal) * 0.70));
    float widthVocal = min(hVocal * 0.88, (2.0 + limit * (0.11 + 0.30 * twist) * (0.62 + 0.38 * vocalDrive)) * mirrorScale);
    float widthHigh = min(hHigh * 0.80, (1.0 + limit * (0.025 + 0.085 * fold)) * mirrorScale);

    // The folds share a translucent veil. The crests stay distinct while the
    // fabric between the leading edges catches the same light as the cover.
    float inside = clamp((hMain - absDy) / max(1.0, hMain), 0.0, 1.0);
    float veil = smoothstep(0.0, 0.08, inside) * (1.0 - smoothstep(0.48, 1.0, inside));
    float gloss = exp(-square((inside - 0.21 - 0.18 * fold) * 2.8)) * veil;
    vec4 reflectedLight = mix(edge, glint, 0.34 + 0.26 * vocalFocus);
    vec4 light = mix(colA, reflectedLight, 0.33)
               * (veil * (0.10 + 0.10 * env) + gloss * (0.075 + 0.10 * vocalDrive));
    // The upper and vocal folds share a translucent field near their crossing.
    // Its warm body follows their actual separation; both near edges stay crisp.
    float gap = max(2.0, hMain - hVocal);
    float cavity = (absDy - hVocal) / gap;
    float bridge = smoothstep(-0.16, 0.22, cavity) * (1.0 - smoothstep(0.72, 1.10, cavity));
    float core = exp(-square((absDy - hVocal) / max(2.2, gap * 0.20)));
    light += mix(colA, reflectedLight, 0.45) * bridge * voiceKnot * (0.14 + 0.10 * vocalDrive);
    light += reflectedLight * core * voiceKnot * (0.10 + 0.18 * vocalDrive);
    float throat = clamp(absDy / max(1.0, hVocal), 0.0, 1.0);
    light += colA * smoothstep(-1.0, 1.5, hVocal - absDy) * (0.10 + 0.19 * throat)
           * voiceKnot * (0.45 + 0.55 * vocalDrive);
    light += silk(absDy, hHigh, widthHigh, colA, glint,
                  (0.34 + 0.30 * high + 0.17 * highAccent) * mix(1.0, 0.36, isBelow), slopes.z);
    light += silk(absDy, hVocal, widthVocal, colA, reflectedLight,
                  (0.62 + 0.32 * vocalDrive + 0.12 * midAccent) * mix(1.0, 0.70, isBelow), slopes.y);
    light += silk(absDy, hMain, widthMain, colA, reflectedLight, 0.89 + 0.27 * env, slopes.x);
    // Fine threads travel through the body of the main fold and cross
    // as its two faces turn. Keep their reflection low under the horizon.
    float weaveA = 0.38 + 0.26 * sin(u * 16.0 - phase * 0.78);
    float weaveB = 0.49 + 0.30 * cos(u * 19.0 + phase * 0.61);
    float strandA = absDy - (hMain - widthMain * weaveA);
    float strandB = absDy - mix(hMain - widthMain * weaveB, hVocal - widthVocal * 0.20,
                               0.23 + 0.15 * sin(voiceU * 6.0 - phase * 0.73));
    float trace = abs(dy-strand*smoothstep(0.,.37,abs(voiceU)));
    light += mix(edge, glint, .42) * (exp(-trace*.87)*.47+exp(-trace*.14)*.15)
           * lyric.w * playing * smoothstep(.04,.29,abs(voiceU));
    float threads = exp(-abs(strandA) / 1.65) * (0.18 + 0.10 * env)
                  + exp(-abs(strandB) / 2.10) * (0.14 + 0.13 * vocalDrive);
    // The highlights follow the fabric and come together at its turning edge.
    float crossing = mix(weaveA, weaveB, 0.5);
    float glimmer = exp(-abs(absDy - hMain + widthMain * crossing) / 0.87);
    light += (reflectedLight * threads + glint * glimmer * (0.12 + 0.15 * flash))
             * smoothstep(3.0, 11.0, widthMain) * mix(1.0, 0.38, isBelow);
    // Analytic threads remain sharp in wide folds and fade where the
    // silk turns edge-on. Avoid undersampling when the slope grows steep.
    float fiberPitch = widthMain / 8.0;
    float fiberV = (hMain - absDy) / max(1.0, widthMain);
    float fiber = abs(fract(fiberV * 8.0 + 0.22 * fold) - 0.5) * fiberPitch;
    float footprint = sqrt(1.0 + slopes.x * slopes.x);
    float threadsAA = (1.0 - smoothstep(0.0, footprint, fiber))
                    * smoothstep(2.0, 4.0, fiberPitch / footprint) * veil;
    light += glint * threadsAA * mix(0.21, 0.12, isBelow);
    float voiceSlope = slopes.y;
    float vocalDist = abs(absDy - hVocal) * inversesqrt(1.0 + voiceSlope * voiceSlope);
    float litSeam = (1.0 - smoothstep(0.55, 2.10, vocalDist)) * voiceKnot
                  * (0.72 + 0.28 * vocalDrive);
    float shoulder = exp(-vocalDist / max(2.2, limit * 0.055)) * voiceKnot * (0.16 + 0.24 * vocalDrive);
    light += reflectedLight * shoulder;
    light = mix(light, mix(edge, glint, 0.90), litSeam);
    float reflection = (0.38 + 0.20 * exp(-absDy / max(4.0, maxDown * 0.64)) + 0.13 * litSeam)
                     * (0.84 + 0.17 * vocalFocus + 0.06 * env);
    light *= mix(1.0, reflection + 0.23 * lyric.w, isBelow) * mix(0.38, 1.0, playing);

    // Mirror horizon axis with kick shockwave
    float axisLine = softLine(dy, 1.4) * (1.-.95*lyric.w);
    float axisGlow = exp(-abs(dy) * 0.16) * (0.31-.284*lyric.w);
    float centerDist = abs(px.x - motion.x) / max(1.0, fieldSize.x * 0.5);
    float shock = (1.0 - smoothstep(0.0, 0.14, abs(centerDist - wave.x * 1.18)))
                * wave.y * (1.0 - wave.x) * (1.0 - smoothstep(0.0, 12.0, absDy));
    light += edge * (axisLine * (0.32 + 0.35 * bass) + axisGlow * (0.30 + 0.65 * bass));
    light += edge * shock * (0.85-.72*lyric.w) * playing;
    float caustic = exp(-square((u - voiceCenter) / (0.034 + 0.025 * vocalDrive)));
    light += reflectedLight * exp(-absDy / 3.7) * voiceKnot * (0.12 + 0.18 * vocalDrive) * playing;
    light = mix(light, glint, caustic * exp(-absDy / 1.6) * (0.55 + 0.35 * bass) * playing);

    float pool = exp(-6.0 * focusDist) * (0.43 + 0.25 * vocalDrive);
    light += glint * pool * playing * lyric.w * .72;
    light = mix(light, glint, 0.64 * voiceKnot * axisLine * playing);
    // Stars around the vocal knot use a stable grid. Let treble brighten
    // the same points instead of generating new positions every frame.
    vec2 grain = centerRay / max(3.,fieldSize.x*.006);
    vec2 cell = floor(grain);
    vec3 seed = fract(cell.xyx * vec3(.1031,.1030,.0973));
    seed += dot(seed, seed.yzx + 33.33);
    vec2 noise = fract((seed.xx+seed.yz)*seed.zy);
    vec2 grainOffset = fract(grain)-(.18+.64*noise);
    float star = exp(-dot(grainOffset,grainOffset)*104.)*step(.78,noise.x)
               * exp(-.39*focusDist) * (1.45+.82*highAccent);
    light /= max(1.,light.a);
    vec3 rim = mix(edge.rgb,glint.rgb,.24);
    float lightLine = exp(-abs(absDy-hMain)/max(1.,footprint*1.7));
    float crossingGlow = exp(-abs(strandB)*.26)+.65*exp(-abs(strandA)*.31);
    light.rgb += (.52*lightLine+.35*crossingGlow+.31*gloss)*rim*playing;
    light.rgb += (star+glowRadius*.005*exp(-abs(dy)*.14-abs(centerRay.x)*.063))*glint.rgb*playing*lyric.w;
    light.a = clamp(max(light.a,max(light.r,max(light.g,light.b))),0.,1.);
    light *= edgeFade * (1.-lyric.w*smoothstep(.90*horizon,horizon,dy));
    light += glint * (.028+.29*exp(-abs(voiceU)*11.)) * exp(-.13*abs(horizon-dy)) * lyric.w;
    // Soft shoulder on overlapping highlights, retaining the hue.
    light /= max(1.0, light.a);
    vec3 excess = max(light.rgb - .76, vec3(0.));
    light.rgb = min(light.rgb, vec3(.76)) + (.24 * excess) / (.24 + excess);
    fragColor = light * qt_Opacity;
}
