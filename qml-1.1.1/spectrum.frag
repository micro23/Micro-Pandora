#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(binding = 2) uniform sampler2D glassMap;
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

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 1.0 / 6.0)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.5)); }
vec4 shineAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 5.0 / 6.0)); }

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

void main()
{
    vec2 px = qt_TexCoord0 * fieldSize;
    float floorY = geom.w;
    float playing = motion.w;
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
    float level = playing > 0.5 ? bandAt(idx) : 0.08 + 0.04 * sin(float(idx) * 0.45);
    float peak = playing > 0.5 ? peakAt(idx) : level;
    // A shallow knee opens up quieter harmonics while silence stays zero.
    // Use the decaying peak to hold a little height on the glass.
    // The cap and its star always travel with the column.
    level = mix(level,max(level,peak),.42);
    level *= 1.42 - 0.42 * level;

    float barH = max(3.0, colLimit * level);
    float halfW = max(1.25, slotWidth * (0.145 + level * 0.112));

    float barU = (float(idx) + 0.5) / 32.0;
    // Vocal/lyric crest wave weaving cleanly across the columns
    float vocalBoost = clamp(vocal * 0.55 + lyricPulse * 0.65, 0.0, 1.0);
    float f = abs(fract(bandPos)-.5);
    int neighbor = cellX < 0. ? (idx>0 ? idx-1 : 0) : (idx<31 ? idx+1 : 31);
    float envRaw = playing > .5 ? mix(bandAt(idx),bandAt(neighbor),f*f*(3.-2.*f))
                                 : .08 + .04*sin(bandPos*.45);
    float envLevel = envRaw * (1.24 - 0.24 * envRaw);
    float envY = floorY - max(3.0, limit * envLevel * 0.90);
    // Empty sky is usually the majority of the full-screen meter. Skip
    // palette and glass lookups beyond the last visible bloom texel.
    if (px.y < min(floorY - barH, envY) - 46.0) {
        fragColor = vec4(0.0);
        return;
    }
    // A pair of narrow satellite facets interpolate the real neighboring
    // bins. Fade them out at narrow pitches instead of aliasing on a phone.
    float fine = smoothstep(10.,20.,slotWidth);
    float wingX = abs(abs(cellX)-.362*slotWidth);
    float wingLevel = (.64*envLevel+.36*level)*(.33+.23*step(0.,cellX));
    float wingH = min(colLimit,2.+colLimit*wingLevel);
    float wing = (1.-smoothstep(.034*slotWidth,.067*slotWidth+1.,wingX))*fine;
    vec4 colTone = paletteAt(barU);
    vec4 envTone = paletteAt(qt_TexCoord0.x);
    vec4 tipHighlight = inkAt(barU);

    vec4 coloredGlint = shineAt(barU);
    float waterY = px.y-floorY;
    if (waterY>1.5) {
        // Project each live glass face into the available water. Keep the
        // waterline anchored and let bass bend the distant ends most.
        float extent = max(1.,fieldSize.y-floorY);
        float water = waterY/extent;
        float scale = min(1.,.96*extent/max(1.,colLimit));
        float height = barH*scale;
        float pulse = clamp(.6*bass+.4*motion.z,0.,1.);
        float phase = waterY/(1.+.002*waterY);
        float swell = sin(.32*phase + 1.4*sin(.019*px.x+.053*phase) - motion.y*1.6);
        float ripple = sin(.83*phase+.85*swell+motion.y*1.2);
        float drift = water*(.06+.12*pulse);
        float x = abs(cellX + slotWidth*drift*(swell+.38*ripple));
        float depth = waterY*(1.+(.012+.025*pulse)*ripple);
        float blur = 1.+water*3.;
        float face = 1.-smoothstep(halfW-blur,halfW+blur,x);
        float rim = exp(-abs(x-.78*halfW)/blur);
        float body = 1.-smoothstep(height-blur,height+blur,depth);
        float tip = exp(-abs(depth-height)/(1.5+blur));
        float side = exp(-abs(x-.362*slotWidth)/blur)*fine
                   * (1.-smoothstep(-blur,blur,depth-wingH*scale));
        float shimmer = .76+.18*ripple+.06*swell;
        vec4 lake = (colTone*.46+tipHighlight*.24)*face*body;
        lake += coloredGlint*(.44*rim*body+.34*side);
        lake += tipHighlight*tip*(.45+.55*level+.32*pulse)*(face+.3*rim);
        float fade = (1.-.48*water)*(1.-smoothstep(.94,1.,water));
        lake *= fade*shimmer*playing;
        lake += tipHighlight*(.16*exp(-waterY*.19));
        fragColor = min(vec4(1.),lake)*qt_Opacity;
        return;
    }

    float underEnv = (1.0 - smoothstep(floorY - 4.0, floorY + 2.0, px.y)) * smoothstep(envY - 2.0, envY + 6.0, px.y);
    float envHeightNorm = clamp((floorY - px.y) / max(1.0, floorY - envY), 0.0, 1.0);
    vec4 light = envTone * underEnv * (0.018 + 0.040 * envLevel + 0.025 * envHeightNorm) * (0.42 + 0.58 * playing);

    float envDist = abs(px.y - envY);
    float envLine = 1.0 - smoothstep(0.6, 2.1 + 1.2 * vocalBoost, envDist);
    float envBloom = exp(-envDist * 0.078) * (0.24 + 0.30 * vocalBoost);
    vec4 crestCol = mix(envTone, inkAt(qt_TexCoord0.x), 0.22 + 0.48 * vocalBoost);
    light += crestCol
           * (envLine * (0.035 + 0.09 * vocalBoost) + envBloom * (0.08 * vocalBoost + 0.09 * envLevel))
           * mix(0.32, 1.0, playing);

    // A slender glass face, one bevel and a clean song-colored edge on each meter.
    float barTop = floorY - barH;
    float across = cellX / (2.0 * halfW) + 0.5;
    // The tile holds only light intensity, sampled from six prism faces in
    // the art target. Its channels describe the solid face and its reflection.
    float faceU = clamp(idx < 16 ? across : 1.0 - across, 0.0, 1.0);
    // A short, rounded return meets the front plane at the top of the glass.
    float corner = clamp((abs(cellX) / halfW - 0.79) / 0.21, 0.0, 1.0);
    float crownDepth = min(1.25, min(halfW * 0.21, barH * 0.023));
    float crownY = barTop + crownDepth * (1.0 - sqrt(max(0.0, 1.0 - corner * corner)));
    float downFace = clamp((px.y - crownY) / max(1.0, floorY - crownY), 0.0, 1.0);
    float barDist = max(abs(cellX) - halfW, max(crownY - px.y, px.y - floorY));
    float barBody = 1.0 - smoothstep(-0.65, 0.8, barDist);
    float plate = texture(glassMap, vec2((0.5 + 47.0 * faceU) / 192.0, downFace)).r;
    float polish = clamp(0.065 + 1.5 * plate, 0.0, 1.0) * (1.0 - 0.46 * downFace * (1.0 - downFace));
    float facet = 0.32 * smoothstep(0.62, 0.91, plate) + 0.26 * smoothstep(0.84, 1.0, plate);
    vec4 pigment = mix(colTone, tipHighlight, 0.38);
    float sideDistance = abs(faceU - 0.088) * 2.0 * halfW;
    float leadingEdge = (1.0 - smoothstep(0.22, 1.12, sideDistance))
                      * (0.27 + 0.24 * abs(2.0 * downFace - 1.0));
    float returnEdge = (1.0 - smoothstep(0.12, 0.90, abs(faceU - 0.71) * 2.0 * halfW))
                     * (0.12 + 0.16 * downFace);
    // Grazing light travels down the face after an attack. Keep the
    // bevel narrow so the original pigment survives on wide displays.
    float frost = (1.0 - downFace) * (1.0 - downFace);
    float bevel = 1.0 - smoothstep(0.25, 1.25, abs(abs(cellX) - halfW));
    vec4 glass = mix(pigment, coloredGlint,
                     clamp(facet + leadingEdge + returnEdge + 0.29 * frost + 0.28 * bevel, 0.0, 0.96));
    light = light * (1.0 - barBody * 0.94) + glass * barBody * polish * mix(0.35, 1.0, playing);

    // A thin silvered rear edge, with a narrow dark center panel.
    float silver = 1.-smoothstep(.12,1.18, abs(abs(cellX)-.83*halfW));
    float returnLight = (silver*.64 + .23*bevel) * (.56 + .44*frost) * barBody;
    light = mix(light, coloredGlint, returnLight*playing);
    float crestDist = length(vec2(max(0.0, abs(cellX) - halfW), px.y - crownY));
    float bloomRadius = 3.0 + min(6.0, min(slotWidth * 0.30, barH * 0.08));
    float warmBloom = exp(-crestDist / bloomRadius) * (0.11 + 0.21 * level);
    light += mix(pigment, coloredGlint, 0.36) * warmBloom * playing;

    // At high energy, bloom over both corners of the same physical face.
    if (playing > 0.5 && level > 0.045) {
        float peakY = crownY;
        float pd = length(vec2(max(0.0, abs(cellX) - halfW * 0.95), px.y - peakY));
        float glintY = abs(px.y - peakY);
        float flare = exp(-glintY * 0.64) * (1.0 - smoothstep(0.0, 0.50, abs(cellX) / slotWidth));
        float star = exp(-abs(cellX) * 0.66 - glintY * 0.46);
        float cap = 1.0 - smoothstep(0.68, 1.7, pd);
        float capPower = smoothstep(.025, .6, level);
        float point = exp(-0.16 * (cellX * cellX + glintY * glintY));
        float sparkle = exp(-abs(cellX)*1.34 - glintY*.135);
        float rim = smoothstep(.04,.62,level) * (.62+.38*wave.y);
        light.rgb += coloredGlint.rgb*(.94*flare + star + sparkle*rim);
        light.a = max(light.a, max(flare,star));
        light = mix(light, mix(coloredGlint, vec4(1.), 0.82), point);
        light += mix(tipHighlight, coloredGlint, 0.82) * capPower * (cap + exp(-pd * 0.31) * 0.37);
    }

    float gap = abs(floorY-px.y-wingH);
    float thin = wing * smoothstep(-1.,1.,px.y - floorY + wingH);
    light += mix(tipHighlight,coloredGlint,.32) * thin * playing * (.46 + .42*wingLevel);
    light += coloredGlint * wing * exp(-.62*gap) * playing * (.42+.54*wingLevel);

    // Horizon rail + kick shockwave
    float railDist = abs(px.y - floorY);
    float rail = 1.0 - smoothstep(0.4, 1.6, railDist);
    float railGlow = exp(-railDist * 0.135) * 0.38;
    float centerDist = abs(px.x - motion.x) / max(1.0, fieldSize.x * 0.5);
    float shock = (1.0 - smoothstep(0.0, 0.15, abs(centerDist - wave.x * 1.15)))
                * wave.y * (1.0 - wave.x) * (1.0 - smoothstep(0.0, 14.0, railDist));
    light += tipHighlight * (rail * (0.63 + 0.32 * bass)
                           + railGlow * (0.33 + 0.32 * bass + 0.35 * level));
    light += tipHighlight * shock * 0.85 * playing;

    // Fade the surrounding glow at the sides, while keeping the outer bars legible.
    light *= mix(0.80, 1.0, edgeFade) * smoothstep(0.0, 0.009, min(qt_TexCoord0.x, 1.0 - qt_TexCoord0.x));
    // The top is a flat cut facet. Its short slanted joint is visible where
    // the front meets the darker side face, even on a compact column.
    float joint = smoothstep(0.66, 0.94, faceU) * min(2.2, halfW * 0.32);
    float capLine = (1.0 - smoothstep(0.30, 1.15, abs(px.y - crownY - joint))) * barBody;
    light = mix(light, mix(tipHighlight, coloredGlint, 0.63), capLine * playing * (0.56 + 0.42 * plate));
    // Soft shoulder on overlapping highlights, retaining the hue.
    float focus = abs(px.y-crownY);
    float rays = exp(-.126*focus-abs(cellX)*.64) + exp(-.87*focus-abs(cellX)*.085);
    float halo = exp(-abs(px.y - crownY)*.11 - abs(cellX)/max(3.,halfW)) * playing;
    light /= max(1.0, light.a);
    light.rgb += (vec3(.31)+.69*coloredGlint.rgb) *
                 (halo*(.11+.58*level)+rays*.95*sqrt(level)*playing);
    light.rgb += mix(coloredGlint.rgb,vec3(1.),.49)*(.64*silver+.33*bevel)*barBody*playing;
    light.rgb += tipHighlight.rgb*(.48*rail+.29*railGlow)*playing;
    light.a = min(1.,max(light.a,max(light.r,max(light.g,light.b))));
    vec3 excess = max(light.rgb - .76, vec3(0.));
    light.rgb = min(light.rgb, vec3(.76)) + (.24 * excess) / (.24 + excess);
    fragColor = light * qt_Opacity;
}
