#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 center;
    vec2 radius;
    vec4 motion; // phase, lift, flash, tilt
    vec4 wave;   // age, strength, treble, playing
    vec4 guideTone;
    vec4 edgeTone;
    vec4 tipTone;
    vec4 lowerBands;
    vec4 upperBands;
};

float lineAt(float d, float softness)
{
    return 1.0 - smoothstep(softness * 0.3, softness, abs(d));
}

void main()
{
    vec2 p = (qt_TexCoord0 - center) / max(radius, vec2(0.001));
    float r = length(p);
    // Mirror the sweep around the focal point, like the existing Orbit.
    float a = atan(p.y, abs(p.x) + 0.0001);
    float aa = max(0.008, fwidth(r) * 1.24);
    float angle = a * 1.35 + motion.x;
    float sweep = pow(0.5 + 0.5 * cos(angle), 8.0);
    float follow = pow(0.5 + 0.5 * cos(angle - 0.45), 4.0);

    float rings = lineAt(r - 0.66, aa) * 0.22
                + lineAt(r - 0.83, aa) * 0.33
                + lineAt(r - 1.00, aa) * (0.38 + sweep * 0.57)
                + lineAt(r - 1.16, aa) * 0.18;
    float glow = lineAt(r - 1.00, 0.13) * (0.06 + follow * 0.20)
               + lineAt(r - 0.66, 0.08) * sweep * 0.15;

    // Each orbital tick picks a measured band. Its length changes with
    // the spectrum while the geometry and the palette stay stable.
    float u = clamp((a + 1.570796) / 3.141592, 0.0, 0.999);
    float bin = floor(u * 8.0);
    int i = int(mod(bin, 4.0));
    float level = bin < 4.0 ? lowerBands[i] : upperBands[i];
    float tick = lineAt(fract(u * 28.0) - 0.5, 0.13)
               * smoothstep(1.03, 1.08, r)
               * (1.0 - smoothstep(1.09 + level * 0.42, 1.14 + level * 0.42, r));

    float ripple = lineAt(r - (0.54 + 0.91 * wave.x), aa * 2.0)
                 * wave.y * (1.0 - wave.x);
    vec2 core = p + vec2(0.0, 0.52);
    float tilt = motion.w;
    float coreA = length(vec2(core.x * 3.9, (core.y + core.x * (0.9 + tilt)) * 2.4));
    float coreB = length(vec2(core.x * 3.9, (core.y - core.x * (0.9 - tilt)) * 2.4));
    float aperture = (lineAt(coreA - 0.70, aa * 2.5) + lineAt(coreB - 0.70, aa * 2.5))
                   * (0.30 + motion.z * 0.38);
    float coreLight = lineAt(length(core * vec2(3.1, 1.7)), 0.54) * (0.21 + motion.z * 0.30);

    vec3 guide = mix(guideTone.rgb, vec3(1.0), 0.12);
    vec3 edge = mix(edgeTone.rgb, vec3(1.0), 0.25);
    vec3 tip = mix(tipTone.rgb, vec3(1.0), 0.48);
    vec3 color = (guide * (rings * 0.52 + glow)
                + edge * (tick * (0.19 + level * 0.47) + ripple * 0.62)
                + tip * (aperture + coreLight + lineAt(r - 1.0, aa) * sweep * 0.22))
                * (0.48 + 0.52 * wave.w);
    float alpha = min(1.0, max(color.r, max(color.g, color.b)));
    fragColor = vec4(min(color, vec3(alpha)), alpha) * qt_Opacity;
}
