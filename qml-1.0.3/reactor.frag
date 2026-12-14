#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 drive;    // bass, midrange, treble, phase
    vec2 kick;     // age and strength
    vec4 lowerBands;
    vec4 upperBands;
};

float band(int i) {
    vec4 v = i < 4 ? lowerBands : upperBands;
    int k = i - (i / 4) * 4;
    return k == 0 ? v.x : k == 1 ? v.y : k == 2 ? v.z : v.w;
}

// Cross-section through a lenticular pool. Each mound tapers to a point
// and merges smoothly into its neighbors. The kick travels along the skin.
vec3 profile(float x) {
    float taper = sqrt(max(0.0, 1.0 - x*x));
    float p = drive.w;
    float site = x * 4.35 + 0.22 * sin(5.1*x + p*0.35) + 0.085*sin(12.0*x - p*0.48);
    float index = floor(site + 0.5);
    float d = 2.0 * abs(site - index);
    float peak = pow(max(0.0, 1.0 - d*d), 3.0) / (1.0 + 5.0*d*d);
    float level = band(int(clamp(index + 4.0, 0.0, 7.0)));
    float crest = abs(index) < 0.5 ? 0.18 + 0.42*drive.x
                                   : 0.09 + 0.32*level + 0.10*drive.y;
    float wave = (abs(x) - kick.x*1.22) / 0.15;
    float swell = exp(-wave*wave) * kick.y * (1.0 - kick.x);
    float top = taper * (0.092 + 0.032*cos(6.0*x - p*0.39) + crest*peak + 0.12*swell);
    float keel = taper * (0.080 + 0.014*cos(8.0*x + p*0.24) + 0.035*drive.x);
    float seam = 0.69 + taper * 0.036*sin(x*7.4 - p*0.48);
    return vec3(seam, top, keel);
}

void main() {
    float x = (qt_TexCoord0.x - 0.5) / 0.475;
    if (abs(x) >= 1.0) { fragColor = vec4(0.0); return; }
    vec3 s = profile(x);
    float y = s.x - qt_TexCoord0.y;
    float radius = max(0.0001, y > 0.0 ? s.y : s.z);
    float v = clamp(y / radius, -1.0, 1.0);
    float dy = radius - abs(y);
    float aa = max(1.0 / max(fieldSize.y, 1.0), fwidth(dy));
    float coverage = smoothstep(-aa, aa, dy);
    if (coverage <= 0.0) { fragColor = vec4(0.0); return; }

    float front = sqrt(max(0.0, 1.0 - v*v));
    // Surface normal of the swept ellipse, in screen-space proportions.
    // Use the neighboring profile explicitly so the normal remains smooth at the outline.
    vec3 slope = (profile(x + 0.002) - profile(x - 0.002)) / 0.004;
    float tangent = slope.x - v * (y > 0.0 ? slope.y : slope.z);
    float depth = 0.095 * sqrt(max(0.0, 1.0 - x*x));
    vec3 n = normalize(vec3(v*tangent*fieldSize.y/(0.475*max(1.0, fieldSize.x)),
                            v, front*radius/max(0.001, depth)));
    vec3 r = reflect(vec3(0.0, 0.0, -1.0), n);
    float rib = sin(x*52.0 + 7.5*v + drive.w*0.8) * drive.z * 0.055 * front;
    float sky = r.y + 0.28*r.x + rib;
    float broad = smoothstep(-0.54, 0.38, sky);
    float softbox = exp(-pow((sky - 0.61 - 0.12*sin(4.5*x))/0.21, 2.0));
    float line = exp(-pow((sky + 0.31 + 0.21*sin(6.0*x + drive.w*0.21))/0.080, 2.0));
    float rim = pow(1.0 - front, 3.0);
    float t = 0.5 + 0.5*x;
    vec3 pigment = texture(paletteStrip, vec2(t, 0.25)).rgb;
    vec3 polish = texture(paletteStrip, vec2(t, 0.75)).rgb;
    vec3 metal = mix(pigment * (0.31 + 0.64*broad), polish,
                     clamp(softbox*0.92 + line*0.78 + rim*0.68, 0.0, 1.0));
    fragColor = vec4(metal * coverage, coverage) * qt_Opacity;
}
