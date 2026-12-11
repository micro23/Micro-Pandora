#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 center;
    vec2 radius;
    vec2 fieldSize;
    vec4 motion; // phase, lift, flash, tilt
    vec4 wave;   // age, strength, treble, playing
    vec4 audio;  // bass, mids, older wave age, older wave strength
    vec4 guideTone;
    vec4 edgeTone;
    vec4 tipTone;
    vec4 highlightTone;
    vec4 lowerBands;
    vec4 upperBands;
};

float softLine(float d, float width)
{
    return 1.0 - smoothstep(width * 0.25, width, abs(d));
}

float outline(float distance, float pixels)
{
    return softLine(distance, max(0.0001, fwidth(distance)) * pixels);
}

vec3 ink(vec4 tone, float highlight)
{
    return mix(tone.rgb, vec3(1.0), highlight);
}

float frequency(int bin)
{
    return bin < 4 ? lowerBands[bin] : upperBands[bin - 4];
}

vec3 comet(vec2 pixel, float angle, vec2 axes, vec2 point, float headAngle,
           float trailLength, float strength, vec3 tint)
{
    float behind = mod(headAngle - angle, 6.2831853);
    float trail = 1.0 - smoothstep(0.0, trailLength, behind);
    float ring = length(point);
    float streak = outline(ring - 1.0, 2.3) * trail;
    float haze = softLine(ring - 1.0, 0.085) * trail;
    vec2 head = vec2(cos(headAngle), sin(headAngle)) * axes;
    float distance = length(vec2(abs(pixel.x), pixel.y) - head);
    return strength * (tint * (streak * 0.96 + haze * 0.44
           + softLine(distance, 18.0) * 0.52)
           + mix(tint, vec3(1.0), 0.78) * softLine(distance, 5.2));
}

float aftershock(float r, float age, float strength)
{
    float dist = r - mix(0.40, 1.62, age * (2.0 - age));
    return (outline(dist, 2.8) + 0.36 * softLine(dist, 0.09))
           * strength * (1.0 - age) * (1.0 - age * 0.55);
}

void main()
{
    vec2 axes = max(radius * fieldSize, vec2(1.0));
    vec2 pixel = (qt_TexCoord0 - center) * fieldSize;
    vec2 p = pixel / axes;
    float r = length(p);
    float phase = motion.x;
    float turns = phase / 6.2831853;
    float lift = motion.y;
    float flash = motion.z;
    float tilt = motion.w;
    float bass = audio.x;
    float mids = audio.y;
    float high = wave.z;

    // Mirrored geometry and palette keep the visual weight centered.
    float theta = atan(p.y, abs(p.x) + 0.0001);
    float front = smoothstep(-0.30, 0.48, p.y);
    vec3 cool = ink(edgeTone, 0.14);
    vec3 warm = ink(tipTone, 0.22);
    vec3 bright = ink(highlightTone, 0.52);
    vec3 guide = ink(guideTone, 0.20);
    vec3 rail = mix(cool, warm, smoothstep(0.10, 0.95, abs(p.x)));
    rail = mix(rail, bright, 0.15 + front * 0.26);

    // Precessing 3D inclined secondary orbital plane
    float cs = cos(tilt * 0.85);
    float sn = sin(tilt * 0.85);
    vec2 tilted = vec2(p.x * cs - p.y * sn, p.x * sn + p.y * cs);
    float rTilted = length(vec2(tilted.x * 0.86, tilted.y * 1.18));

    // Underlit deck and a shallow front lip make the ring lift read in depth.
    vec2 floorPoint = vec2(p.x, p.y - (0.58 + 0.70 * lift));
    float deck = length(floorPoint / vec2(1.15, 0.50));
    float lip = length(vec2(p.x, p.y - 0.12) / vec2(1.0, 0.98));
    vec3 light = rail * (0.070 * (1.0 - smoothstep(0.22, 1.05, r))
                 + outline(r - 1.0, 1.65) * (0.42 + front * 0.48 + flash * 0.30)
                 + outline(r - 0.76, 1.35) * (0.30 + front * 0.30)
                 + outline(r - 0.52, 1.20) * (0.25 + front * 0.22)
                 + outline(r - 1.17, 1.20) * 0.25
                 + outline(lip - 1.0, 1.1) * front * 0.35);
    light += mix(cool, bright, 0.35) * outline(rTilted - 0.90, 1.35) * (0.20 + 0.30 * mids + 0.25 * flash);
    light += cool * (outline(deck - 0.94, 1.2) * 0.28
                     + outline(deck - 1.15, 1.2) * 0.14
                     + (1.0 - smoothstep(0.18, 1.35, deck)) * (0.09 + 0.14 * flash));

    // 36 interpolated spectrum pillars around the ring with glowing tips
    float slot = (theta + 1.5707963) * (36.0 / 3.1415927);
    float bin = mod(floor(slot) * (8.0 / 36.0) + turns * 4.0, 8.0);
    int lo = int(floor(bin));
    float band = mix(frequency(lo), frequency(lo == 7 ? 0 : lo + 1), fract(bin));
    float energy = smoothstep(0.032, 0.85, band);
    float extent = 1.06 + energy * (0.32 + 0.14 * front) + flash * 0.055;
    float stem = softLine(fract(slot) - 0.5, 0.16 + 0.10 * energy);
    float cap = outline(r - (extent - 0.008), 1.95) * stem;
    float body = stem * smoothstep(1.002, 1.035, r) * (1.0 - smoothstep(extent - 0.028, extent, r));
    vec3 bandTone = mix(warm, cool, smoothstep(0.0, 7.0, bin));
    light += bandTone * body * (0.18 + energy * (0.58 + front * 0.38));
    light += bright * cap * energy * (0.42 + front * 0.52);

    // Outer orbital halo bloom along the active pillars
    float corona = exp(-max(0.0, r - 1.02) * 4.5) * smoothstep(0.95, 1.04, r) * (0.08 + 0.22 * energy);
    light += bandTone * corona;

    light += comet(pixel, theta, axes, p, 1.49 * sin(phase * 1.12 + 0.8),
                   0.82 + bass * 0.72, 0.82 + bass * 0.30, warm);
    light += comet(pixel, theta, axes * 0.76, p / 0.76, 1.48 * sin(-phase * 1.54 - 0.45),
                   0.64 + mids * 0.58, 0.74 + mids * 0.38, cool);
    light += comet(pixel, theta, axes * 0.52, p / 0.52, 1.45 * sin(phase * 2.05 + 0.15),
                   0.48 + high * 0.56, 0.64 + high * 0.45, guide);

    light += mix(guide, bright, 0.52) * aftershock(r, wave.x, wave.y) * 1.24;
    light += cool * aftershock(r, audio.z, audio.w) * 0.75;

    // A compact gyroscope in screen space stays round on wide stages, with lens flare on kicks.
    float coreSize = clamp(axes.y * (0.58 + 0.17 * bass), 14.0, 68.0);
    vec2 core = pixel / coreSize;
    float coreR = length(core);
    float coreA = length(vec2(core.x * 0.77, (core.y + core.x * (0.65 + tilt)) * 2.45));
    float coreB = length(vec2(core.x * 0.77, (core.y - core.x * (0.65 + tilt)) * 2.45));
    float coreRings = outline(coreA - 1.0, 1.65) + outline(coreB - 1.0, 1.65);
    float flareH = exp(-abs(core.y) * 10.0) * exp(-abs(core.x) * (2.2 - flash * 1.0)) * (0.14 + flash * 0.75);
    float flareV = exp(-abs(core.x) * 10.0) * exp(-abs(core.y) * (2.6 - flash * 1.0)) * (0.10 + flash * 0.55);
    light += mix(warm, bright, flash * 0.50) * coreRings * (0.62 + flash * 0.48);
    light += guide * softLine(coreR, 1.04 + flash * 0.22) * (0.32 + flash * 0.60);
    light += bright * (softLine(coreR, 0.22 + bass * 0.12) * (0.88 + flash * 0.55) + flareH + flareV);

    // Treble lights a small, continuous field of orbiting sparks.
    float dustSlot = (theta + 1.5707963) * 6.4 - turns * 6.0;
    float dustId = mod(floor(dustSlot), 28.0);
    float bandSeed = fract(dustId * 0.6180339 + 0.37);
    float drift = fract(turns * 2.0 + bandSeed);
    float spark = softLine(fract(dustSlot) - 0.5, 0.115)
                * softLine(r - (1.14 + drift * 0.40), 0.038)
                * smoothstep(0.0, 0.22, drift) * (1.0 - smoothstep(0.60, 1.0, drift));
    light += bright * spark * (0.12 + 1.75 * high + flash * 0.55);

    float bounds = 1.0 - smoothstep(0.91, 1.0, abs(qt_TexCoord0.x * 2.0 - 1.0));
    bounds *= smoothstep(0.0, 0.045, qt_TexCoord0.y)
              * (1.0 - smoothstep(0.96, 1.0, qt_TexCoord0.y));
    light *= bounds * mix(0.40, 1.0, wave.w);
    float alpha = clamp(max(light.r, max(light.g, light.b)), 0.0, 1.0);
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
