#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D paletteStrip;
layout(binding = 2) uniform sampler2D weatherMap;
layout(binding = 3) uniform sampler2D dustProfile;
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
    vec2 globeSpin;
    float outerRingTurns;
};

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 1.0 / 6.0)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.5)); }
vec4 shineAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 5.0 / 6.0)); }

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
    float rim = 1.36 + 0.11 * motion.y + 0.11 * amp;
    float dw = max(fwidth(r), aa);
    // Radial optical depth is measured across the illuminated ansae. The
    // same profile wraps around the ellipse, stretched by each audio band.
    float outer = rim + 0.085;
    float q = r / outer;
    float wake = exp(-abs(r - (0.72 + pulse.x * 0.98)) / (0.030 + dw)) * pulse.y * (1.0 - pulse.x);
    // The three dust ripples travel with the outer ring, while their amplitude
    // still follows the audio. The separate moon and audio phase are unchanged.
    float phase = q + 0.003 * (amp + 0.6 * wake) * sin(3.0 * (angle - outerRingTurns * 6.283185307));
    float density = texture(dustProfile, vec2(clamp((phase - 0.40) / 0.65, 0.0, 1.0), 0.5)).a;
    // Resolve subpixel ringlets by their projected width. Steep portions of
    // the ellipse retain a fine gleam without becoming wide glowing hoops.
    float pixel = max(aa, fwidth(q)) * 0.52;
    float innerEdge = exp(-abs(q - 0.450) / (0.0023 + pixel)) * 0.005 / (0.004 + pixel);
    float outerEdge = exp(-abs(q - 1.0) / (0.002 + pixel)) * 0.005 / (0.004 + pixel);
    float ringAlpha = 1.0 - exp(-density * (1.11 + 0.40 * amp + 0.52 * wake));
    ringAlpha = clamp(ringAlpha + 0.61 * innerEdge + (0.34 + 0.25 * attacks.z) * outerEdge, 0.0, 0.95);
    float radius = 0.34 + motion.x * 0.078 + attacks.x * 0.015;
    vec3 sunDir = normalize(vec3(-0.83, -0.56, 0.24));
    // Trace a ray from the ring plane toward the sun to find the globe's shadow.
    vec3 ringP = vec3(p, plane.y * sqrt(1.0 - flatten * flatten));
    float toward = dot(ringP, sunDir);
    float clearance = length(ringP - min(0.0, toward) * sunDir);
    float sunlight = smoothstep(radius * 0.70, radius * 1.15, clearance);
    float beltU = 0.5 + 0.5 * plane.x / rim;
    float frontScatter = smoothstep(-0.32, 0.42, sin(angle)) * (1.0 - abs(cos(angle)));
    vec3 pigment = paletteAt(beltU).rgb;
    vec3 edgeInk = inkAt(beltU).rgb;
    vec3 grain = mix(pigment, edgeInk, 0.44 + 0.46 * density);
    grain *= (0.50 + 0.50 * sunlight) * (0.80 + 0.23 * density);
    grain = mix(grain, shineAt(beltU).rgb, 0.21 * frontScatter);
    float relief = max(0.0, density - texture(dustProfile,
        vec2(clamp((phase - 0.409) / 0.65, 0.0, 1.0), 0.5)).a);
    float scattered = 0.23 * density * density + 0.65 * innerEdge + 0.30 * wake;
    grain = mix(grain, shineAt(beltU).rgb, clamp(scattered * (0.36 + 0.64 * frontScatter), 0.0, 0.86));
    grain += inkAt(beltU).rgb * (0.52 * relief + 0.19 * outerEdge);
    // Forward scattering is strongest at the shoulders of the dust bands.
    // Concentrate the brightest pigment in these thin arcs, leaving clear
    // sightlines to the cloud bands behind the near side of the disc.
    float shoulder = exp(-abs(q - 0.456) / (0.006 + pixel))
                   + 0.43 * exp(-abs(q - 0.625) / (0.010 + pixel))
                   + 0.24 * exp(-abs(q - 0.895) / (0.009 + pixel));
    grain *= 1.12 + 0.22 * density;
    grain = mix(grain, shineAt(beltU).rgb, clamp(0.49 * shoulder, 0.0, 0.62));
    ringAlpha = min(0.96, ringAlpha + shoulder * 0.18);
    vec4 rings = vec4(grain * ringAlpha, ringAlpha);

    float dist = length(p);
    float body = 1.0 - smoothstep(radius - aa, radius + aa, dist);
    vec2 xy = p / radius;
    vec3 normal = vec3(xy, sqrt(max(0.0, 1.0 - dot(xy, xy))));
    // The low-cost TV fallback uses the same fixed-center local-X roll.
    vec3 camera = vec3(normal.x,-normal.y,normal.z);
    vec3 local = vec3(.923879533*camera.x+.382683432*camera.y, .923879533*camera.y-.382683432*camera.x, camera.z);
    vec3 surface = vec3(local.x, globeSpin.x*local.y+globeSpin.y*local.z,
                                 globeSpin.x*local.z-globeSpin.y*local.y);
    float latitude = asin(clamp(surface.y,-1.,1.));
    float longitude = atan(surface.x, surface.z + 1e-7);
    vec2 uv = vec2(fract(0.451 + longitude*0.159154943),
                   0.50 - latitude*0.318309886);
    // Chart landmarks are neutral luminance, with color coming from the album.
    float cloud = texture(weatherMap, uv).r;
    // A slight broadening of the albedo transition keeps the storm ribbons
    // continuous where a very dominant album swatch meets a narrow accent.
    float materialU = 0.09 + 0.40 * cloud;
    vec3 pigmentBands = (paletteAt(materialU - 0.025).rgb + 2.0 * paletteAt(materialU).rgb
                       + paletteAt(materialU + 0.025).rgb) * 0.25;
    vec3 mineral = mix(pigmentBands, inkAt(materialU).rgb, 0.34);
    mineral *= 0.75 + 0.31 * cloud;
    float ridge = clamp((cloud - texture(weatherMap, uv - vec2(0.0013, 0.0035)).r) * 2.2, 0.0, 0.24);
    mineral = mix(mineral, shineAt(materialU).rgb, ridge);
    float day = dot(normal, sunDir);
    float diffuse = smoothstep(-0.37, 0.75, day);
    float limb = pow(1.0 - normal.z, 2.1);
    vec3 lit = mineral * (0.23 + diffuse * 0.96)
             + (1.0 - diffuse) * paletteAt(materialU).rgb * 0.065;
    lit = mix(lit, shineAt(materialU).rgb, limb * smoothstep(-0.04, 0.68, day) * 0.95);
    // The rings also cast a narrow shadow on the globe, just behind the near band.
    float planeSlope = sqrt(1.0 - flatten * flatten) / flatten;
    vec3 onSphere = radius * normal;
    float rayT = (planeSlope * onSphere.y - onSphere.z) / (sunDir.z - planeSlope * sunDir.y);
    vec3 crossing = onSphere + rayT * sunDir;
    float shadowR = length(vec2(crossing.x, crossing.y / flatten));
    lit *= 1.0 - 0.39 * step(0.0, rayT) * smoothstep(0.70, 0.78, shadowR) * (1.0 - smoothstep(1.28, 1.48, shadowR));
    float glow = exp(-abs(dist - radius) / 0.026) * (0.07 + 0.37 * smoothstep(0.2, 0.9, day));
    vec4 halo = shineAt(materialU) * glow;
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
    float moonSun = clamp(dot(moonNormal, vec3(-0.60, -0.69, 0.40)), 0.0, 1.0);
    vec4 moonInk = inkAt(0.5 + 0.44 * cos(moonAngle));
    vec3 moonRGB = mix(moonInk.rgb * 0.14, moonInk.rgb, moonSun);
    moonRGB = mix(moonRGB, shineAt(0.5 + 0.44 * cos(moonAngle)).rgb, pow(1.0 - moonNormal.z, 2.0) * moonSun * 0.90);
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
