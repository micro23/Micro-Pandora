#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D paletteStrip;
layout(binding = 2) uniform sampler2D weatherMap;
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
    float rim = 1.33 + 0.11 * motion.y + 0.13 * amp;
    float dw = max(fwidth(r), aa);
    float lane = (r - 0.72) / (rim - 0.72);
    float annulus = smoothstep(0.72 - dw, 0.72 + dw, r) * (1.0 - smoothstep(rim - dw, rim + dw, r));
    float edge = exp(-abs(r - rim) / (dw * 1.1));
    float innerEdge = exp(-abs(r - 0.72) / (dw * 1.1));
    float division = smoothstep(0.015, 0.045, abs(lane - 0.71));
    float flow = lane + 0.009 * sin(3.0 * angle - motion.w * 0.36);
    float grooves = 0.50 + 0.28 * cos(flow * 23.0 - amp * 0.45)
                    + 0.16 * cos(flow * 51.0 + 1.2) + 0.06 * cos(flow * 129.0);
    float dust = smoothstep(-0.02, 0.13, lane) * (1.0 - smoothstep(0.81, 1.01, lane));
    float wake = exp(-abs(r - (0.72 + pulse.x * 0.98)) / (0.030 + dw)) * pulse.y * (1.0 - pulse.x);
    float density = (0.40 + 0.21 * dust + 0.085 * grooves + 0.12 * amp + 0.15 * wake)
                  * mix(0.36, 1.0, division);
    float outerRing = exp(-abs(r - rim - 0.085) / (dw * 0.85));
    float ringAlpha = clamp(annulus * density + 0.51 * innerEdge + 0.39 * edge
                            + (0.34 + 0.20 * attacks.z) * outerRing, 0.0, 0.93);
    float radius = 0.34 + motion.x * 0.078 + attacks.x * 0.015;
    vec3 sunDir = normalize(vec3(-0.83, -0.56, 0.24));
    // Trace a ray from the ring plane toward the sun to find the globe's shadow.
    vec3 ringP = vec3(p, plane.y * sqrt(1.0 - flatten * flatten));
    float toward = dot(ringP, sunDir);
    float clearance = length(ringP - min(0.0, toward) * sunDir);
    float sunlight = smoothstep(radius * 0.70, radius * 1.15, clearance);
    float beltU = 0.5 + 0.5 * plane.x / rim;
    vec3 grain = mix(paletteAt(beltU).rgb, inkAt(beltU).rgb, 0.52 + 0.35 * grooves);
    grain *= (0.58 + 0.42 * sunlight) * (0.82 + 0.15 * grooves);
    float forwardLight = 1.0 - smoothstep(0.04, 0.60, abs(plane.x) / rim);
    grain = mix(grain, inkAt(0.5).rgb, forwardLight * smoothstep(0.0, 0.23, p.y) * 0.22);
    grain = mix(grain, inkAt(beltU).rgb, clamp(0.74 * innerEdge + 0.32 * wake + 0.32 * edge, 0.0, 0.80));
    float ringLight = 0.48 * innerEdge + 0.23 * edge + 0.12 * pow(grooves, 4.0);
    grain = mix(grain, inkAt(0.50).rgb, ringLight * (0.2 + 0.8 * (1.0 - abs(plane.x / rim))));
    // Dust catches the light along the inner shoulder and a pair of fine lanes.
    float strand = exp(-abs(lane - 0.07) / (0.010 + dw))
                 + exp(-abs(lane - 0.43) / (0.013 + dw)) * 0.58;
    grain = mix(grain, inkAt(beltU).rgb * 1.16, annulus * clamp(strand, 0.0, 1.0) * 0.73);
    vec4 rings = vec4(grain * ringAlpha, ringAlpha);

    float dist = length(p);
    float body = 1.0 - smoothstep(radius - aa, radius + aa, dist);
    vec2 xy = p / radius;
    vec3 normal = vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
    float latitude = clamp(xy.y + 0.095 * xy.x + normal.z * 0.025, -1.0, 1.0);
    float longitude = atan(normal.x, max(0.001, normal.z));
    vec2 uv = vec2(fract(0.451 + motion.w * 0.019 + longitude * 0.214),
                   0.50 + asin(latitude) / 3.141593);
    // The wrapped chart contains only cloud density. Every surface pigment,
    // including the spiral storm and its fine filaments, comes from the cover.
    float cloud = 1.0 - texture(weatherMap, uv).a;
    float materialU = 0.09 + 0.40 * cloud;
    vec3 mineral = mix(paletteAt(materialU).rgb, inkAt(materialU).rgb, 0.42);
    mineral *= 0.70 + 0.36 * cloud;
    float ridge = clamp((cloud - (1.0 - texture(weatherMap, uv - vec2(0.0013, 0.0035)).a)) * 3.0, 0.0, 0.30);
    mineral = mix(mineral, inkAt(0.5).rgb, ridge);
    float day = dot(normal, sunDir);
    float diffuse = smoothstep(-0.37, 0.75, day);
    float limb = pow(1.0 - normal.z, 2.1);
    vec3 lit = mineral * (0.23 + diffuse * 0.96)
             + (1.0 - diffuse) * paletteAt(0.19).rgb * 0.065;
    lit = mix(lit, inkAt(0.5).rgb, limb * smoothstep(-0.04, 0.68, day) * 0.95);
    // The rings also cast a narrow shadow on the globe, just behind the near band.
    float planeSlope = sqrt(1.0 - flatten * flatten) / flatten;
    vec3 onSphere = radius * normal;
    float rayT = (planeSlope * onSphere.y - onSphere.z) / (sunDir.z - planeSlope * sunDir.y);
    vec3 crossing = onSphere + rayT * sunDir;
    float shadowR = length(vec2(crossing.x, crossing.y / flatten));
    lit *= 1.0 - 0.39 * step(0.0, rayT) * smoothstep(0.70, 0.78, shadowR) * (1.0 - smoothstep(1.28, 1.48, shadowR));
    float glow = exp(-abs(dist - radius) / 0.026) * (0.07 + 0.37 * smoothstep(0.2, 0.9, day));
    vec4 halo = inkAt(0.5) * glow;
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
    vec3 moonRGB = mix(moonInk.rgb * 0.12, moonInk.rgb, moonSun * moonSun);
    moonRGB = mix(moonRGB, inkAt(0.5).rgb, pow(1.0 - moonNormal.z, 2.0) * moonSun * 0.90);
    float moonGlow = exp(-abs(moonDist - moonRadius) / 0.024) * (0.11 + 0.22 * attacks.z);
    vec4 moonlight = vec4(moonRGB, 1.0) * moon + moonInk * moonGlow;

    vec4 light = rings + halo * (1.0 - rings.a);
    light = mix(light, vec4(lit, 1.0), body);
    float front = body * smoothstep(-aa, aa, p.y);
    light = rings * front + light * (1.0 - ringAlpha * front);
    float moonVisible = 1.0 - body * (1.0 - smoothstep(-0.06, 0.06, depth));
    light += tail * (1.0 - body * (1.0 - smoothstep(-0.06, 0.06, sin(theta))));
    light = light * (1.0 - moon * moonVisible) + moonlight * moonVisible;
    fragColor = light / max(1.0, light.a) * qt_Opacity;
}
