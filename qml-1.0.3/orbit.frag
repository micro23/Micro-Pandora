#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 motion;  // bass, midrange, treble, audio phase
    vec4 attacks; // kick, midrange attack, treble attack, lyric cue
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
    vec4 planet;
    vec4 belt;
    vec4 ice;
};

float band(int index) {
    vec4 v = index < 4 ? b0 : index < 8 ? b1 : index < 12 ? b2 : b3;
    int lane = index - (index / 4) * 4;
    return lane == 0 ? v.x : lane == 1 ? v.y : lane == 2 ? v.z : v.w;
}

void main() {
    float scale = max(1.0, min(fieldSize.y, fieldSize.x / 3.8));
    vec2 p = (qt_TexCoord0 - vec2(0.5, 0.51)) * fieldSize / scale;
    p = mat2(0.9945, 0.1048, -0.1048, 0.9945) * p;
    float aa = 1.2 / scale;
    float flatten = 0.16 + 0.05 * motion.y;
    vec2 plane = p / vec2(1.0, flatten);
    float r = length(plane);
    float angle = atan(plane.y, plane.x + 1e-8);
    // Both faces of the disc sweep from low to high, meeting at the tips.
    float u = abs(angle) / 3.141593;
    float bin = u * 15.0;
    // GLSL ES 1.00 has only floating-point overloads of min().
    int i = int(min(bin, 14.0));
    float amp = mix(band(i), band(i + 1), smoothstep(0.0, 1.0, bin - float(i)));
    float rim = 1.12 + 0.14 * motion.y + 0.47 * amp;
    float dw = max(fwidth(r), aa);
    float inner = smoothstep(0.70 - dw, 0.70 + dw, r);
    float outer = 1.0 - smoothstep(rim - dw, rim + dw, r);
    float ridges = 0.5 + 0.5 * cos(r * 81.0 - amp * 8.0);
    float dust = inner * outer * (0.16 + 0.45 * ridges * ridges + 0.38 * amp);
    float edge = exp(-abs(r - rim) / (1.4 * dw));
    float ticks = pow(0.5 + 0.5 * cos(112.0 * angle), 7.0);
    float sparks = ticks * exp(-abs(r - rim - 0.044 - 0.10 * amp) / (1.5 * dw));
    vec3 cold = mix(ice.rgb, vec3(1.0), 0.36);
    vec3 rings = mix(belt.rgb, ice.rgb, u) * dust
               + cold * (edge * (0.27 + amp * 0.7)
               + sparks * (0.14 + 0.65 * amp + 0.75 * attacks.z));
    rings *= 0.76 + 0.24 * smoothstep(-0.1, 0.2, plane.y);

    float radius = 0.22 + motion.x * 0.10 + attacks.x * 0.025;
    float dist = length(p);
    float body = 1.0 - smoothstep(radius - aa, radius + aa, dist);
    vec2 xy = p / radius;
    vec3 normal = vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
    float sun = max(0.0, dot(normal, vec3(-0.52, -0.61, 0.59)));
    float latitude = xy.y + normal.z * 0.22;
    float cloud = sin(latitude * 18.0 + 1.1 * sin(xy.x * 3.0 + motion.w) * (0.16 + motion.y));
    vec3 surface = mix(planet.rgb, belt.rgb, 0.29 + 0.21 * cloud);
    surface = surface * (0.12 + 0.97 * sun) + cold * pow(sun, 8.0) * (0.40 + 0.3 * attacks.w);
    float limb = pow(1.0 - normal.z, 3.0);
    surface += mix(ice.rgb, planet.rgb, 0.45) * limb * (0.24 + 0.26 * motion.z);
    vec3 halo = planet.rgb * exp(-abs(dist - radius) / 0.055) * (0.16 + 0.45 * attacks.x);
    vec3 light = mix(halo + rings, surface, body);
    // The near half of the disc crosses the planet, revealing the orbital plane.
    float front = body * smoothstep(-aa, aa, p.y);
    light = light * (1.0 - front * dust * 0.65) + rings * front;
    light += cold * edge * attacks.y * 0.22;
    float alpha = max(body, clamp(max(light.r, max(light.g, light.b)), 0.0, 1.0));
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
