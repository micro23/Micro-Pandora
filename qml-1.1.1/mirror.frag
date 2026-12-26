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

// A packet and its reflection use the exact same height function. With
// zero slope at either end, overlapping packets glide through each other.
float foldAt(float u, float center, float radius) {
    return 1.0 - smoothstep(0.0, radius, abs(u - center));
}

float sq(float v) { return v * v; }

// The outer edge, the travelling highlight and the fine inner strands
// all follow the same contour, including at steep points on a tall stage.
vec3 silk(float y, float h, float slope, float roll, vec3 dye, vec3 rim, float detail) {
    float normal = inversesqrt(1.0 + slope * slope);
    float dist = (h - y) * normal;
    float edge = abs(dist);
    float depth = clamp(y / max(1., h), 0., 1.);
    float veil = smoothstep(-.9, .9, dist) * smoothstep(0., .38, depth);
    float width = max(1., h * normal);
    float count = mix(10., 29., detail);
    float twist = depth + roll * depth * (1. - depth);
    float split = twist + .42 * depth * (1. - depth) * (1. - roll);
    float pitch = width / count;
    float line = abs(fract(twist * count + .5) - .5) * pitch;
    float fibers = (1. - smoothstep(.0, .93, line)) * smoothstep(1.08, 2.45, pitch);
    float braid = abs(fract(split * count + .5) - .5) * pitch;
    fibers += .63 * (1. - smoothstep(.0, .80, braid)) * smoothstep(1.6, 3., pitch);
    float gloss = exp(-sq((depth - .63 - .24 * roll) * 6.));
    float glossEdge = exp(-edge * .21);
    float seam = 1. - smoothstep(.16, 1.11, edge);
    vec3 fabric = dye * (.075 + .16 * sq(depth) + .12 * gloss)
                + rim * fibers * (.155 + .16 * gloss);
    return (fabric * veil + dye * (.23 * glossEdge + .047 * exp(-edge * .055))
            + rim * seam * (.81 + .13 * roll)) * smoothstep(.3, 4., h);
}

void main() {
    vec2 px = qt_TexCoord0 * fieldSize;
    float y = abs(px.y - geom.w);
    float span = max(1., min(geom.w, fieldSize.y - geom.w) - 4.);
    if (y > span + 18.) { fragColor = vec4(0.); return; }
    float phase = motion.y;
    float u = qt_TexCoord0.x;
    float running = motion.w;
    float bass = audio.x, mid = audio.y, high = audio.z;
    float voice = clamp(.65 * lyric.z + .72 * lyric.x + .28 * lyric.y, 0., 1.);
    float energy = clamp(.54 * bass + .34 * mid + .23 * high + .11 * voice, 0., 1.);
    float focus = clamp(motion.x / max(1.,fieldSize.x), .1, .9);
    float offset = (focus - .5) * 4. * u * (1. - u);
    float t = u - .42 * offset;
    float live = smoothBand(u);
    float reverse = smoothBand(1. - u);
    float drift = .026 * sin(phase * .71);
    float breath = .016 * cos(phase * .92);
    float a = foldAt(t, .183 + drift, .144 + .020 * bass);
    float b = foldAt(t, .403 - breath, .088 + .019 * mid);
    float c = foldAt(t, .556 - drift + .018 * voice, .137);
    float d = foldAt(t, .855 + breath, .119 + .022 * high);
    float e = foldAt(t, .742 - .6 * drift, .096);
    float crest = a * (.82 + .17 * bass) + b * (.45 + .26 * mid)
                + c * (.71 + .24 * voice) + d * (.84 + .15 * high);
    float crossFold = .63 * foldAt(t, .315 + breath, .116)
                    + .85 * foldAt(t, .469 + drift, .15)
                    + .66 * foldAt(t, .669 - breath, .139) + .81 * e;
    float sweep = (.5 + .5 * cos(t * 31. - phase * 1.48 + 2.5 * live));
    float strength = mix(.15, .76 + .20 * energy + .09 * motion.z, running);
    float front = crest * strength + running * (.22 * live + .12 * reverse) * (.37 + .63 * crest);
    float back = crossFold * strength * (.58 + .22 * voice) + .22 * reverse * running;
    float treble = (.08 + .58 * sweep) * strength + running * (.24 * live + .14 * high);
    float taper = smoothstep(0., .11, min(u, 1.-u));
    vec3 h = vec3(front, back, treble) * taper;
    vec3 excess = max(vec3(0.), h - .8);
    h = span * (h - excess * excess / (excess + .20));
    vec3 slope = dFdx(h) / max(.001, dFdx(px.x));
    float edgeDistance = abs(h.x - y) * inversesqrt(1. + slope.x * slope.x);
    float limit = max(h.x, max(h.y,h.z));
    if (y > limit + 38. && edgeDistance > 32. && span > 85.) { fragColor = vec4(0.); return; }

    // Draw translucent threads in the current record's palette. Keep the
    // ink saturated instead of accumulating white at every intersection.
    float paletteU = clamp(u + .012 * sin(u * 16. + phase * .26)
                     + .071 * foldAt(u, .72, .14) - .046 * foldAt(u, .45, .105), 0., 1.);
    vec3 edge = inkAt(paletteU).rgb;
    vec3 glint = shineAt(paletteU).rgb;
    vec3 dye = mix(paletteAt(paletteU).rgb, edge, .53);
    // Preserve monochrome records. Pull saturated edges toward the
    // brightest hues already present in the extracted palette.
    float chroma = max(edge.r,max(edge.g,edge.b)) - min(edge.r,min(edge.g,edge.b));
    vec3 rim = mix(edge, glint, .38);
    float cool = max(0., edge.b - edge.r);
    dye.g += .028 * cool;
    rim.g += .20 * cool;
    dye = mix(dye, rim, .25) * (.82 + .36 * chroma);
    rim = mix(rim, vec3(1.), .16 * (1. - chroma));
    float roll = .72 * sin(u * 21. - phase * .97);
    float twist = .74 * cos(u * 17. + phase * .68);
    float detail = smoothstep(55., 330., span);
    vec3 light = silk(y, h.x, slope.x, roll, dye, rim, detail);
    light += silk(y, h.y, slope.y, twist, dye, rim, detail) * (.32 + .39 * e + .13 * audio.w);
    light += silk(y, h.z, slope.z, -roll, dye, edge, detail) * (.145 + .33 * wave.z);
    // Catch a pinpoint on each travelling crest. Its footprint follows
    // the wave, even when a flat vocal note has no measurable slope.
    float sparkle = foldAt(t, .183 + drift + .011*sin(phase*1.44), .019)
                  + foldAt(t, .556 - drift + .018 * voice - .012*cos(phase), .020)
                  + foldAt(t, .855 + breath + .009*sin(phase*1.8), .016);
    float shine = sparkle * (.78 + .22 * cos(phase * 2.8 + 14.*t));
    // Very pale sleeves often have both low chroma and low contrast.
    // Lift their threads while retaining a darker space between the folds.
    light *= .96 + .22 * chroma + .44 * (1. - smoothstep(.42, .90, max(edge.r, max(edge.g, edge.b))));
    float beam = exp(-edgeDistance * 1.24) + .22 * exp(-edgeDistance * .22);
    light += mix(rim, vec3(1.), .6) * shine * beam * (1.48 + .47 * motion.z);
    float beat = wave.y * (1.-wave.x) * foldAt(abs(u-focus), wave.x*.58, .075);
    float crossing = exp(-abs(h.x - h.y) * .16);
    light += rim * ((.78 + .53 * crossing + beat*.43) * exp(-y*1.21) + .11 * exp(-y*.28));
    light *= smoothstep(0.,.06,min(u,1.-u)) * mix(.42,1.,running);

    float peak = max(light.r, max(light.g, light.b));
    // Preserve the hue as highlights approach display white.
    vec3 radiance = light / max(1.,peak);
    radiance = mix(radiance, vec3(1.), min(1., shine * beam * running * 1.48));
    float alpha = min(1., peak*1.08 + shine * beam * running);
    float shade = .33 * (1. - smoothstep(70., 85., span)) * (1. - smoothstep(.16, .63, chroma))
                * (1. - smoothstep(.46 * span, span + 3., y)) * taper;
    fragColor = vec4(radiance, alpha + (1. - alpha) * shade) * qt_Opacity;
}
