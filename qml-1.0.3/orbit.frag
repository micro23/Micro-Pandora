#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 motion;  // bass, midrange, treble, audio phase
    vec4 attacks; // kick, midrange attack, treble attack, lyric cue
    vec2 pulse;   // age and strength of the traveling bass wave
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
};

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.25)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.75)); }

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
    float drift = angle * 3.0 - motion.w * 1.35;
    float spiral = sin(drift + (r - 1.0) * 6.0);
    float ridges = 0.5 + 0.5 * cos(r * 78.0 - amp * 8.0 + spiral * 2.0);
    float wake = exp(-abs(r - (0.70 + pulse.x * 1.02)) / (0.034 + dw))
               * pulse.y * (1.0 - pulse.x) * inner * outer;
    float dust = inner * outer * (0.16 + 0.45 * ridges * ridges + 0.38 * amp);
    float edge = exp(-abs(r - rim) / (1.4 * dw));
    float ticks = pow(0.5 + 0.5 * cos(112.0 * angle - motion.w * 2.0), 7.0);
    float sparks = ticks * exp(-abs(r - rim - 0.044 - 0.10 * amp) / (1.5 * dw));
    float beltU = 0.5 + 0.5 * plane.x / rim;
    vec4 cold = inkAt(beltU);
    vec4 rings = paletteAt(beltU) * dust
               + cold * (wake + dust * (0.12 + 0.35 * amp) * pow(0.5 + 0.5 * cos(drift), 4.0))
               + cold * (edge * (0.27 + amp * 0.7)
               + sparks * (0.14 + 0.65 * amp + 0.75 * attacks.z));
    rings *= 0.76 + 0.24 * smoothstep(-0.1, 0.2, plane.y);

    float radius = 0.27 + motion.x * 0.09 + attacks.x * 0.025;
    float dist = length(p);
    float body = 1.0 - smoothstep(radius - aa, radius + aa, dist);
    vec2 xy = p / radius;
    vec3 normal = vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
    float sun = max(0.0, dot(normal, vec3(-0.52, -0.61, 0.59)));
    float latitude = xy.y + normal.z * 0.22;
    float longitude = atan(normal.x, max(normal.z, 0.001)) + motion.w * 0.55;
    float jet = sin(latitude * 9.0 + 2.1 * sin(longitude * 2.0 + latitude * 3.0));
    float cloud = sin(latitude * 19.0 + jet * (1.3 + motion.y));
    vec4 surface = paletteAt(0.5 + latitude * 0.32 + cloud * 0.07);
    surface = surface * (0.12 + 0.97 * sun) + inkAt(0.5) * pow(sun, 8.0) * (0.40 + 0.3 * attacks.w);
    float aurora = exp(-abs(latitude + 0.30 + 0.18 * jet) * 14.0);
    surface += inkAt(0.5 + 0.45 * sin(longitude)) * aurora * (0.16 + 0.54 * motion.z + 0.30 * attacks.z)
             * smoothstep(0.0, 0.30, normal.z);
    float limb = pow(1.0 - normal.z, 3.0);
    surface += inkAt(0.5 + latitude * 0.32) * limb * (0.24 + 0.26 * motion.z);
    vec4 halo = inkAt(0.5) * exp(-abs(dist - radius) / 0.055) * (0.16 + 0.45 * attacks.x);
    // The moon follows a second inclined ellipse. Its tapered trail follows the
    // same path, with each fragment occluded independently on the far side.
    float moonAngle = motion.w * 0.88 + 0.70;
    vec2 orbit = vec2(1.42, 0.22);
    vec2 orbitPoint = vec2(p.x, p.y + 0.10 * p.x) / orbit;
    float theta = atan(orbitPoint.y, orbitPoint.x + 1e-8);
    float age = mod(moonAngle - theta, 6.283185);
    float trailFade = (1.0 - smoothstep(0.0, 1.5, age)) * smoothstep(0.0, 0.06, age);
    float radialDist = abs(length(orbitPoint) - 1.0) / max(1.0, length(vec2(cos(theta), sin(theta)) / orbit));
    float trail = exp(-radialDist / (aa + 0.009 * trailFade)) * trailFade;
    vec4 tail = inkAt(0.5 + 0.46 * cos(theta)) * trail * (0.44 + 0.42 * motion.z);
    float depth = sin(moonAngle);
    vec2 moonCenter = orbit * vec2(cos(moonAngle), depth);
    moonCenter.y -= 0.10 * moonCenter.x;
    vec2 delta = p - moonCenter;
    float moonRadius = 0.060 + 0.016 * depth + 0.015 * motion.x;
    float moonDist = length(delta);
    float moon = 1.0 - smoothstep(moonRadius - aa, moonRadius + aa, moonDist);
    vec2 moonXY = delta / moonRadius;
    vec3 moonNormal = vec3(moonXY, sqrt(max(0.0, 1.0 - dot(moonXY, moonXY))));
    float moonSun = clamp(dot(moonNormal, vec3(-0.56, -0.54, 0.63)), 0.0, 1.0);
    vec4 moonInk = inkAt(0.5 + 0.44 * cos(moonAngle));
    vec3 moonRGB = mix(paletteAt(0.5 - 0.35 * depth).rgb * 0.18, moonInk.rgb, 0.20 + 0.80 * moonSun);
    float moonGlow = exp(-abs(moonDist - moonRadius) / 0.024) * (0.28 + 0.40 * attacks.z);
    vec4 moonlight = vec4(moonRGB, 1.0) * moon + moonInk * moonGlow;

    surface.a = max(surface.a, 1.0);
    vec4 light = mix(halo + rings, surface, body);
    // The near half of the disc crosses the planet, revealing the orbital plane.
    float front = body * smoothstep(-aa, aa, p.y);
    light = light * (1.0 - front * dust * 0.65) + rings * front;
    light += cold * edge * attacks.y * 0.22;
    float moonVisible = 1.0 - body * (1.0 - smoothstep(-0.06, 0.06, depth));
    light += tail * (1.0 - body * (1.0 - smoothstep(-0.06, 0.06, sin(theta))));
    light = light * (1.0 - moon * moonVisible) + moonlight * moonVisible;
    fragColor = light / max(1.0, light.a) * qt_Opacity;
}
