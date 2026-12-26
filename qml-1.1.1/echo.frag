#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(binding = 2) uniform sampler2D glassMap;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    float skyPad;
    vec4 motion;   // progress, phase, bass, playing
    vec4 wave;     // high, flash, waveAge, beatStrength
    vec4 lyric;    // lyricPulse, lyricPresence, vocal, recorded row mask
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

float square(float x) { return x * x; }

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 1.0 / 6.0)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.5)); }
vec4 shineAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 5.0 / 6.0)); }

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

float sampleSlice(int slice, float xNorm, out float slope)
{
    float pos = clamp(xNorm, 0.0, 0.9999) * 15.0;
    int i0 = int(floor(pos));
    float f = fract(pos);
    float left = sliceBand(slice, i0);
    float right = sliceBand(slice, i0 + 1);
    float prev = sliceBand(slice, i0 > 0 ? i0 - 1 : 0);
    float next = sliceBand(slice, i0 < 14 ? i0 + 2 : 15);
    // Smooth both ends, including the tangent, so consecutive
    // rows join into rolling terrain even on an isolated FFT spike.
    vec2 ends = vec2(left,right)*.76 + vec2(prev+right,left+next)*.12;
    left = ends.x;
    right = ends.y;
    float a = 0.5 * (-prev + 3.0 * left - 3.0 * right + next);
    float b = 0.5 * (2.0 * prev - 5.0 * left + 4.0 * right - next);
    float c = 0.5 * (right - prev);
    slope = 15.0 * ((3.0 * a * f + 2.0 * b) * f + c);
    return clamp(((a * f + b) * f + c) * f + left, 0.0, 1.0);
}

void main()
{
    vec2 px = qt_TexCoord0 * vec2(fieldSize.x, fieldSize.y + skyPad) - vec2(0.0, skyPad);
    float progress = motion.x;
    float bass = motion.z;
    float playing = motion.w;
    float lyricPulse = lyric.x;
    float vocal = lyric.z;

    float horizonY = fieldSize.y * 0.40;
    float floorH = max(1.0, fieldSize.y - horizonY);
    float edgeFade = smoothstep(0.0, 0.08, qt_TexCoord0.x) * (1.0 - smoothstep(0.92, 1.0, qt_TexCoord0.x));

    float vDepth = clamp((px.y - horizonY) / floorH, 0.0, 1.0);
    float perspScale = mix(0.46, 1.24, vDepth);
    float worldX = (qt_TexCoord0.x - 0.5) / max(0.25, perspScale) + 0.5;
    float inGrid = smoothstep(0.0, 0.04, worldX) * (1.0 - smoothstep(0.96, 1.0, worldX));

    vec4 light = vec4(0.0);
    vec4 horTone = inkAt(qt_TexCoord0.x);

    // A shallow wash at the foot of the columns leaves space between their silhouettes.
    float aboveHorizon = abs(horizonY - px.y);
    float backlight = exp(-aboveHorizon / max(3.0, floorH * 0.12))
                    * (1.0 - smoothstep(0.27, 0.43, abs(qt_TexCoord0.x - 0.5)));
    light += horTone * backlight * (0.055 + 0.12 * bass) * playing;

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
        float bH = mix(2.0, max(2.0, (horizonY + skyPad) * .92), bVal * (2.0 - bVal));
        float face = fract(barPos) - 0.5;
        float cellAA = clamp(32.0 / max(1.0, fieldSize.x * 0.78), 0.02, 0.22);
        float pillar = (1.0 - smoothstep(0.28 - cellAA, 0.28 + cellAA, abs(face)))
                     * (1.0 - smoothstep(bH - 1.0, bH + 1.0, horizonY - px.y));
        float barU = (float(bi) + 0.5) / 32.0;
        float faceU = clamp(face / 0.56 + 0.5, 0.0, 1.0);
        float downFace = clamp((px.y - horizonY + bH) / bH, 0.0, 1.0);
        float plate = texture(glassMap, vec2((0.5 + 47.0 * (bi < 16 ? faceU : 1.0 - faceU)) / 192.0, downFace)).r;
        float polish = clamp(0.09 + 1.42 * plate, 0.0, 1.0);
        float facet = 0.34 * smoothstep(0.60, 0.91, plate) + 0.25 * smoothstep(0.85, 1.0, plate);
        vec4 pigment = mix(paletteAt(barU), inkAt(barU), 0.38);
        vec4 glint = shineAt(barU);
        float edge = 1.0 - smoothstep(0.0, 0.12, min(faceU, 1.0 - faceU));
        float crown = 1.0 - smoothstep(0.5, 1.8, abs(px.y - horizonY + bH));
        facet = min(1.0, facet + 0.23 * edge + 0.64 * crown + 0.22 * square(1.0 - downFace));
        light += mix(pigment, glint, facet) * pillar * polish * mix(0.30, 1.0, playing);
        float crestDist = length(vec2(max(0.0, abs(face) - 0.28) * fieldSize.x * 0.78 / 32.0,
                                     px.y - horizonY + bH));
        float spark = abs(px.y-horizonY+bH);
        float cap = (exp(-spark*.18-abs(face)*5.)+1.8*exp(-spark*.73-abs(face)*1.8))*bVal;
        float spine = exp(-abs(abs(face)-.22)*28.)*pillar;
        float sideHeight = .14*bH + 2.*wave.y*(1.-wave.z);
        float wing = (1.-smoothstep(.03,.075,abs(abs(face)-.41)))*(1.-smoothstep(sideHeight,sideHeight+1.4,horizonY-px.y));
        light += glint * wing * .72 * playing;
        light.rgb += glint.rgb * (1.08*cap + .29*spine);
        light.rgb += vec3(.89,.96,1.) * (2.15*cap + .20*spine) * playing;
        light.a = max(light.a,max(cap,spine));
        light += glint * exp(-crestDist / max(2.5, fieldSize.y * 0.018)) * (0.06 + 0.18 * bVal) * playing;
    }

    vec4 gridLight = vec4(0.0);
    float gridVisibility = 1.0;
    // Perspective floor grid lines
    if (px.y >= horizonY) {
        float railCoord = worldX * 24.0;
        float railDist = abs(fract(railCoord) - 0.5) / max(0.001, fwidth(railCoord));
        float railLine = (1.0 - smoothstep(0.25, 1.05, railDist)) * (.35+.65*inGrid);
        float depthCoord = sqrt(vDepth) * 16.0 - 2.0*progress;
        float crossDist = abs(fract(depthCoord) - 0.5) / max(0.001, fwidth(depthCoord));
        float crossLine = (1.0 - smoothstep(0.25, 1.05, crossDist)) * (.46+.54*inGrid);
        float gridFade = smoothstep(0.0, 0.14, vDepth) * (1.0 - smoothstep(.89, 1.04, vDepth));
        vec4 gridCol = mix(paletteAt(worldX), inkAt(worldX), 0.55);
        gridLight = gridCol * (railLine * 0.46 + crossLine * 0.32) * gridFade * mix(0.32, 1.0, playing);
    }

    // The nearest two history rows cast a reflection onto the floor.
    // Limit these texture reads to the reflective region only.
    if (vDepth > 0.46 && inGrid > 0.0 && lyric.w > 0.0) {
        float lane = clamp((qt_TexCoord0.x - 0.09) / 0.82, 0.0, 1.0) * 15.0;
        int bin = int(floor(lane + 0.5));
        float lift = mix(sliceBand(7, bin), sliceBand(6, bin), progress);
        float pool = exp(-square((vDepth - 0.79) / 0.17) - square((lane - float(bin)) * 1.9));
        gridLight += horTone * pool * playing * (0.16 + 0.42 * lift) * inGrid;
    }

    // 7 scrolling 3D mountain ridges painted back-to-front with crisp album hues & lyric highlight
    float ridgeAlpha = 0.0;
    for (int i = 0; i < 7; i++) {
        if (mod(floor(lyric.w / exp2(float(i))), 2.0) < 0.5) continue;
        float d = clamp((float(i) + progress) / 7.0, 0.0, 1.0);
        float pPersp = pow(d, 1.35);
        float baseY = horizonY + floorH * (0.055 + 0.85 * pPersp);
        // Ridges are drawn from back to front. Skip samples outside each
        // row before fetching its 16-bin profile and three palette colors.
        float amplitude = floorH * (0.38 + 0.34 * d);
        if (px.y < baseY - floorH * 0.014 - amplitude - 24.0) continue;
        float rowScale = mix(0.56, 1.10, d);
        float rowU = (qt_TexCoord0.x - 0.5) / rowScale + 0.5;
        if (rowU < 0.0 || rowU > 1.0) continue;

        // Analytic normal distance can exaggerate the vertical reach of a
        // steep flank. Keep the glow local to that row on the floor.
        if (px.y > baseY + 24.0) continue;
        float rowEdge = smoothstep(0.0, 0.115, min(rowU, 1.0 - rowU));
        float slope;
        // Keep the full bass and treble bins inside the slope; outside the
        // measured span the relief curves away into a short, feathered skirt.
        float bandU = clamp((rowU - 0.055) / 0.89, 0.0, 1.0);
        float smoothedAmp = sampleSlice(i + 1, bandU, slope);
        float edgeU = clamp(min(rowU, 1.0 - rowU) / 0.115, 0.0, 1.0);
        float skirt = 0.78 + 0.22 * edgeU * edgeU * (3.0 - 2.0 * edgeU);
        float skirtSlope = 1.32 * edgeU * (1.0 - edgeU) * sign(0.5 - rowU) / 0.115;
        slope = slope * skirt / 0.89 + smoothedAmp * skirtSlope;
        smoothedAmp *= skirt;
        float ridgeH = floorH * 0.014 + smoothedAmp * amplitude;
        float crestY = baseY - ridgeH;

        float ridgeDist = px.y - crestY;
        // Light catches the steep side of a hill and rolls away down its face.
        float gradient = slope * amplitude / max(1.0, rowScale * fieldSize.x);
        float normalY = inversesqrt(1.0 + gradient * gradient);
        float normalDist = ridgeDist * normalY;
        if (normalDist < -24.0) continue;
        float facing = clamp(0.55 + 0.46 * gradient * normalY, 0.0, 1.0);
        float bodyMask = smoothstep(-1.0, 1.0, normalDist)
                       * (1.0 - smoothstep(baseY - 2.0, baseY + 2.0, px.y)) * rowEdge;
        float line = 1.0 - smoothstep(0.35, 1.25 + 0.48 * d, abs(normalDist));
        float lip = exp(-max(0.0, normalDist) / max(2.0, floorH * 0.045));
        float descent = clamp(ridgeDist / max(1.0, ridgeH), 0.0, 1.0);
        float depthFade = smoothstep(0.0, 0.054, d) * (1.0 - smoothstep(0.86, 1.0, d));

        vec4 rTone = paletteAt(rowU);
        vec4 rInk = inkAt(rowU);
        float vocalWave = (1.0 - d * 0.75) * exp(-square((rowU - 0.5) * 2.2)) * (lyricPulse * 0.75 + vocal * 0.35);
        // The steeper windward slope reflects the key light, while adjoining
        // faces stay translucent enough to see the next ridge crossing them.
        float crown = square(square(normalY)) * normalY * smoothstep(0.12, 0.76, smoothedAmp);
        float browWidth = max(2.4, min(floorH * 0.081, ridgeH * 0.30));
        float belowRim = max(0.0, normalDist);
        float shoulder = exp(-square(belowRim / browWidth));
        float shade = (0.19 + 0.36 * facing) * pow(1.0 - descent, 1.18)
                    + shoulder * (0.15 + 0.22 * facing) + 0.075 * lip;
        vec4 litRim = mix(rInk, shineAt(rowU), 0.43 + 0.37 * crown);
        vec4 slopeCol = mix(mix(rTone, rInk, 0.52), litRim, 0.12 * shoulder * crown) * shade * .65;
        // Wrap the projected grid onto the face of each rolling ridge.
        // Analytic footprints keep the close spacing stable on steep slopes.
        float pitch = max(4.,rowScale * fieldSize.x / 79.);
        float meshX = pitch*abs(fract(rowU * 79. + .5)-.5);
        float meshY = abs(fract(ridgeDist/7. + .5)-.5) * 7. * normalY;
        float horizontal = (1.-smoothstep(.20,.95,meshY))*smoothstep(.21,.64,normalY);
        float vertical = 1.-smoothstep(.18,1.12,meshX);
        float mesh = (vertical + .92*horizontal) * smoothstep(5.,26.,ridgeH);
        slopeCol += litRim * (.36+.27*shoulder) * mesh * (1.-.68*descent);
        float localBloom = exp(-abs(normalDist) / clamp(floorH * 0.042, 2.0, 5.5))
                         * (0.14 + 0.20 * crown + 0.16 * facing);
        // Fade the glow into the base rather than letting a near-vertical
        // ridge project light down through the next row.
        localBloom *= 1.0 - smoothstep(0.0, 24.0, px.y - baseY);
        vec4 ridgeGlow = litRim * (line * (0.78 + 0.28 * smoothedAmp + 0.16 * vocalWave)
                                + exp(-abs(normalDist) * 0.42) * (0.12 + 0.23 * crown) + localBloom) * rowEdge;
        float shine = exp(-square((rowU - 0.5) * 21.0) - abs(normalDist) * 0.40);
        ridgeGlow += litRim * shine * (0.49 + 0.38 * d);
        float distant = 0.83 + 0.36 * d;
        ridgeGlow.rgb += rInk.rgb * (.54*line + .21*shoulder*bodyMask) * rowEdge;
        float flank = smoothstep(0.02, 0.26, min(rowU, 1.0 - rowU));
        float occ = bodyMask * depthFade * (0.29 + 0.39 * flank + 0.18 * lip);
        gridVisibility *= 1.0 - bodyMask * depthFade * 0.94 * (1.0 - smoothstep(0.46, 0.95, descent));
        light = light * (1.0 - occ)
              + (slopeCol * bodyMask + ridgeGlow) * depthFade * distant * mix(0.28, 1.0, playing);
        float rimCoverage = line * rowEdge * depthFade * (0.53 + 0.24 * smoothedAmp);
        light = mix(light, litRim, rimCoverage * playing * .78);
        float highlight = exp(-abs(normalDist)*.61) * rowEdge * depthFade;
        light.rgb += mix(litRim.rgb,vec3(1.),.57) * highlight * playing
                   * (.41+.82*crown+1.10*exp(-abs(rowU-.5)*83.));
        ridgeAlpha = max(ridgeAlpha, occ);
    }

    light += gridLight * gridVisibility;
    float returnBeam = exp(-abs(worldX-.5)*225.)*vDepth*.43*(1.-smoothstep(.89,1.,vDepth));
    light.rgb += vec3(.49,.72,.89) * returnBeam * gridVisibility;
    light *= edgeFade;
    light.a = max(light.a, ridgeAlpha * 0.36 * edgeFade);
    // Soft shoulder on overlapping highlights, retaining the hue.
    light /= max(1.0, light.a);
    vec3 excess = max(light.rgb - .76, vec3(0.));
    light.rgb = min(light.rgb, vec3(.76)) + (.24 * excess) / (.24 + excess);
    fragColor = light * qt_Opacity;
}
