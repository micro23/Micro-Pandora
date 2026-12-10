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
    float streak = outline(ring - 1.0, 2.1) * trail;
    float haze = softLine(ring - 1.0, 0.072) * trail;
    vec2 head = vec2(cos(headAngle), sin(headAngle)) * axes;
    float distance = length(vec2(abs(pixel.x), pixel.y) - head);
    return strength * (tint * (streak * 0.88 + haze * 0.38
           + softLine(distance, 15.0) * 0.46)
           + mix(tint, vec3(1.0), 0.72) * softLine(distance, 4.7));
}

float aftershock(float r, float age, float strength)
{
    float dist = r - mix(0.42, 1.56, age * (2.0 - age));
    return (outline(dist, 2.6) + 0.32 * softLine(dist, 0.08))
           * strength * (1.0 - age) * (1.0 - age * 0.60);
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
    float bass = audio.x;
    float mids = audio.y;
    float high = wave.z;

    // Mirrored geometry and palette keep the visual weight centered.
    float theta = atan(p.y, abs(p.x) + 0.0001);
    float front = smoothstep(-0.25, 0.43, p.y);
    vec3 cool = ink(edgeTone, 0.13);
    vec3 warm = ink(tipTone, 0.20);
    vec3 bright = ink(highlightTone, 0.46);
    vec3 guide = ink(guideTone, 0.17);
    vec3 rail = mix(cool, warm, smoothstep(0.12, 0.94, abs(p.x)));
    rail = mix(rail, bright, 0.14 + front * 0.23);

    // Underlit deck and a shallow front lip make the ring lift read in depth.
    vec2 floorPoint = vec2(p.x, p.y - (0.58 + 0.70 * lift));
    float deck = length(floorPoint / vec2(1.15, 0.50));
    float lip = length(vec2(p.x, p.y - 0.12) / vec2(1.0, 0.98));
    vec3 light = rail * (0.055 * (1.0 - smoothstep(0.25, 1.0, r))
                 + outline(r - 1.0, 1.55) * (0.38 + front * 0.43 + flash * 0.27)
                 + outline(r - 0.76, 1.25) * (0.27 + front * 0.27)
                 + outline(r - 0.52, 1.15) * (0.23 + front * 0.19)
                 + outline(r - 1.16, 1.15) * 0.23
                 + outline(lip - 1.0, 1.0) * front * 0.32);
    light += cool * (outline(deck - 0.94, 1.2) * 0.26
                     + outline(deck - 1.15, 1.2) * 0.13
                     + (1.0 - smoothstep(0.18, 1.32, deck)) * (0.08 + 0.12 * flash));

    // Sample eight interpolated frequency groups on each half. Change both
    // the height and color of the pillars as the spectrum travels around.
    float slot = (theta + 1.5707963) * (26.0 / 3.1415927);
    float bin = mod(floor(slot) * (8.0 / 26.0) + turns * 4.0, 8.0);
    int lo = int(floor(bin));
    float band = mix(frequency(lo), frequency(lo == 7 ? 0 : lo + 1), fract(bin));
    float energy = smoothstep(0.035, 0.86, band);
    float extent = 1.07 + energy * (0.27 + 0.12 * front) + flash * 0.045;
    float stem = softLine(fract(slot) - 0.5, 0.14 + 0.095 * energy);
    float cap = outline(r - (extent - 0.008), 1.75) * stem;
    float body = stem * smoothstep(1.002, 1.04, r) * (1.0 - smoothstep(extent - 0.028, extent, r));
    vec3 bandTone = mix(warm, cool, smoothstep(0.0, 7.0, bin));
    light += bandTone * body * (0.15 + energy * (0.52 + front * 0.35));
    light += bright * cap * energy * (0.35 + front * 0.46);

    light += comet(pixel, theta, axes, p, 1.49 * sin(phase * 1.12 + 0.8),
                   0.73 + bass * 0.66, 0.75 + bass * 0.27, warm);
    light += comet(pixel, theta, axes * 0.76, p / 0.76, 1.48 * sin(-phase * 1.54 - 0.45),
                   0.58 + mids * 0.54, 0.68 + mids * 0.35, cool);
    light += comet(pixel, theta, axes * 0.52, p / 0.52, 1.45 * sin(phase * 2.05 + 0.15),
                   0.42 + high * 0.53, 0.58 + high * 0.42, guide);

    light += mix(guide, bright, 0.48) * aftershock(r, wave.x, wave.y) * 1.17;
    light += cool * aftershock(r, audio.z, audio.w) * 0.70;

    // A compact gyroscope in screen space stays round on wide stages.
    float coreSize = clamp(axes.y * (0.58 + 0.16 * bass), 13.0, 65.0);
    vec2 core = pixel / coreSize;
    float coreR = length(core);
    float twist = motion.w;
    float coreA = length(vec2(core.x * 0.77, (core.y + core.x * (0.65 + twist)) * 2.45));
    float coreB = length(vec2(core.x * 0.77, (core.y - core.x * (0.65 + twist)) * 2.45));
    float coreRings = outline(coreA - 1.0, 1.55) + outline(coreB - 1.0, 1.55);
    light += mix(warm, bright, flash * 0.45) * coreRings * (0.58 + flash * 0.45);
    light += guide * softLine(coreR, 1.02 + flash * 0.18) * (0.29 + flash * 0.56);
    light += bright * softLine(coreR, 0.21 + bass * 0.11) * (0.82 + flash * 0.50);

    // Treble lights a small, continuous field of orbiting sparks.
    float dustSlot = (theta + 1.5707963) * 5.7 - turns * 6.0;
    float dustId = mod(floor(dustSlot), 24.0);
    float bandSeed = fract(dustId * 0.6180339 + 0.37);
    float drift = fract(turns * 2.0 + bandSeed);
    float spark = softLine(fract(dustSlot) - 0.5, 0.105)
                * softLine(r - (1.15 + drift * 0.36), 0.037)
                * smoothstep(0.0, 0.25, drift) * (1.0 - smoothstep(0.60, 1.0, drift));
    light += bright * spark * (0.1 + 1.60 * high + flash * 0.49);

    float bounds = 1.0 - smoothstep(0.91, 1.0, abs(qt_TexCoord0.x * 2.0 - 1.0));
    bounds *= smoothstep(0.0, 0.045, qt_TexCoord0.y)
              * (1.0 - smoothstep(0.96, 1.0, qt_TexCoord0.y));
    light *= bounds * mix(0.40, 1.0, wave.w);
    float alpha = clamp(max(light.r, max(light.g, light.b)), 0.0, 1.0);
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
