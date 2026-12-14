#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(binding = 1) uniform sampler2D paletteStrip;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec3 drive;    // bass, mid, phase
    vec4 pulses;   // age and strength of the two latest kicks
    vec3 accents;  // kick flash, mid onset, high onset
    vec4 b0;
    vec4 b1;
    vec4 b2;
    vec4 b3;
};

const float TAU = 6.2831853;
vec4 surface(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.25)); }
vec4 rim(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.75)); }

float band(float position) {
    int i = int(clamp(position, 0.0, 0.9999) * 16.0);
    vec4 group = i < 4 ? b0 : i < 8 ? b1 : i < 12 ? b2 : b3;
    int n = i - (i / 4) * 4;
    return n == 0 ? group.x : n == 1 ? group.y : n == 2 ? group.z : group.w;
}

float packet(float x, vec2 pulse) {
    float d = (x - pulse.x * 1.12) / 0.12;
    return exp(-d * d) * pulse.y * (1.0 - pulse.x);
}

void main() {
    float h = max(1.0, min(fieldSize.y, fieldSize.x / 3.2));
    vec2 p = (qt_TexCoord0 - 0.5) * fieldSize / h;
    float aa = 1.1 / h;
    float radius = length(p);
    float angle = atan(p.y, p.x + 1e-8);
    float endX = min(3.9, fieldSize.x / (2.0 * h) - 0.035);
    float x = abs(p.x);
    float u = clamp((x - 0.40) / (endX - 0.40), 0.0, 1.0);
    float hit = max(packet(u, pulses.xy), 0.72 * packet(u, pulses.zw));
    float tone = 0.5 + 0.5 * p.x / endX;
    vec4 light = vec4(0.0);

    // Each coil has its own pitch bin. A kick travels from the diaphragm to
    // the tips, while the midrange twists the coil bank around its axis.
    if (x > 0.40 && x < endX) {
        float index = floor(min(0.9999, u) * 12.0);
        float station = (index + 0.5) / 12.0;
        float energy = band(p.x < 0.0 ? 0.5 * (1.0 - station) : 0.5 + 0.5 * station);
        float charge = max(packet(station, pulses.xy), 0.72 * packet(station, pulses.zw));
        float twist = sin(station * 5.7 - drive.z * 1.2 + sign(p.x) * 0.8);
        float extent = (0.16 + 0.15 * energy + 0.13 * charge) * (1.0 - 0.55 * station);
        float centerY = twist * (0.020 + 0.095 * drive.y) * sin(station * 3.14159);
        float cy = (p.y - centerY) / extent;
        float cx = (fract(u * 12.0) - 0.5 - clamp(cy, -1.2, 1.2) * twist * (0.08 + 0.09 * drive.y)) / 0.24;
        vec2 coil = vec2(cx, cy);
        float dist = length(coil);
        float edge = clamp(fwidth(dist), 0.035, 0.32);
        float face = 1.0 - smoothstep(1.0 - edge, 1.0 + edge, dist);
        float ring = exp(-abs(dist - 0.90) / (edge + 0.065));
        float inner = exp(-abs(dist - 0.68) / (edge + 0.03));
        float sheen = clamp(0.53 - cy * 0.35 - cx * 0.22, 0.0, 1.0);
        light += surface(tone) * face * (0.08 + 0.42 * sheen + 0.28 * energy);
        light += rim(tone) * (ring * (0.45 + 0.42 * energy + 1.1 * charge) + 0.30 * inner * sheen);
        float taper = (1.0 - 0.80 * u) * smoothstep(0.0, 0.065, 1.0 - u);
        float carrier = sin(u * 9.0 - drive.z * 1.65 + sign(p.x) * 0.65) * sin(u * 3.14159);
        float streamY = carrier * (0.014 + 0.11 * drive.y) * taper;
        float beamDist = abs(p.y - streamY);
        float beam = exp(-beamDist / (aa + 0.007 + 0.016 * hit));
        float vapor = exp(-beamDist / (0.032 + 0.061 * hit));
        light += rim(tone) * beam * taper * (0.19 + 0.53 * drive.y + hit);
        light += surface(tone) * vapor * taper * (0.14 + 0.34 * drive.x + 0.65 * hit);

        // Short treble attacks throw a pair of sparks clear of the coil.
        float flight = accents.z * (0.04 + 0.10 * fract(index * 0.618));
        vec2 sparks = vec2((fract(u * 12.0) - 0.5) * (endX - 0.40) / 12.0,
                           abs(p.y - centerY) - extent - flight);
        light += rim(tone) * exp(-length(sparks) / (0.006 + aa)) * accents.z * 2.8;
    }

    // A curved seven-blade iris surrounds the central lamp. The outer ring
    // meters sixteen frequency bands, folding at the seam.
    float aperture = 0.072 + 0.087 * drive.x + 0.042 * accents.x;
    float rotation = drive.z * 0.43 + 0.45 * accents.y;
    float turn = angle / TAU;
    float radialTone = 0.5 - 0.5 * cos(angle);
    float perimeter = 0.315 + 0.025 * drive.x;
    float depth = clamp((radius - aperture) / (perimeter - aperture), 0.0, 1.0);
    float blade = fract(turn * 7.0 + depth * (0.85 + drive.y * 0.28) - rotation);
    float bladeBody = smoothstep(aperture - aa, aperture + aa, radius)
                    * (1.0 - smoothstep(perimeter - aa, perimeter + aa, radius));
    float vaneTone = 0.50 + 0.47 * cos(angle + depth * 2.0);
    light += surface(vaneTone) * bladeBody * (0.22 + 0.72 * blade);
    light += rim(vaneTone) * bladeBody * pow(blade, 8.0) * (0.38 + 0.58 * drive.y);
    float cone = 1.0 - smoothstep(aperture - aa, aperture + aa, radius);
    float lamp = exp(-radius * radius / (0.003 + 0.010 * drive.x));
    light += surface(0.5) * cone * 0.26 + rim(0.5) * lamp * (0.44 + drive.x + accents.x);
    light += rim(radialTone) * exp(-abs(radius - aperture) / (0.008 + aa)) * (0.62 + 0.5 * drive.x);
    float level = band(radialTone);
    float segment = smoothstep(0.035, 0.16, abs(fract(turn * 40.0 + 0.5) - 0.5));
    float meter = smoothstep(perimeter + 0.012 - aa, perimeter + 0.012 + aa, radius)
                * (1.0 - smoothstep(perimeter + 0.031 + 0.073 * level - aa, perimeter + 0.031 + 0.073 * level + aa, radius));
    light += rim(radialTone) * meter * segment * (0.35 + 0.73 * level);
    light += rim(radialTone) * exp(-abs(radius - perimeter) / (aa + 0.010)) * (0.30 + 0.45 * drive.x);
    fragColor = light / max(1.0, light.a) * qt_Opacity;
}
