#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 drive;   // bass, mids, high, phase
    vec2 pulse;   // age, strength
    vec2 accents; // mid and treble onsets
    vec4 lowTone;
    vec4 highTone;
    vec4 coreTone;
    vec4 lowerBands;
    vec4 upperBands;
};

float filament(float distance, float width)
{
    return 1.0 - smoothstep(width * 0.30, width, abs(distance));
}

float bandVal(int idx)
{
    vec4 v = idx < 4 ? lowerBands : upperBands;
    int c = idx >= 4 ? idx - 4 : idx;
    return c == 0 ? v.x : c == 1 ? v.y : c == 2 ? v.z : v.w;
}

float frequency(float t)
{
    float s = clamp(t, 0.0, 0.9999) * 7.0;
    int i0 = int(floor(s));
    int i1 = i0 + 1;
    float f = fract(s);
    return mix(bandVal(i0), bandVal(i1), f * f * (3.0 - 2.0 * f));
}

void main()
{
    vec2 p = qt_TexCoord0 * 2.0 - 1.0;
    float x = abs(p.x);
    float y = -p.y;
    float edge = (1.0 - smoothstep(0.68, 1.0, x))
               * (1.0 - smoothstep(0.72, 1.0, abs(y)));
    float bass = drive.x;
    float mid = drive.y;
    float high = drive.z;
    float phase = drive.w;

    float spec = frequency(x);
    float carrier = sin(x * 13.5 - phase * 1.65);
    float counter = sin(x * 19.5 + phase * 2.15);
    float knot = 0.11 + 0.48 * sin(x * 3.07);
    float burst = pulse.y * (1.0 - pulse.x)
                * filament(x - pulse.x * 1.15, 0.21);
    float midShape = 0.58 + 0.42 * sin(x * 20.0 + phase * 1.45);
    float swing = knot * (0.24 + 0.56 * mid + 0.38 * spec + 0.28 * accents.x * midShape + 0.32 * burst);
    float ribbon = carrier * swing;
    float subRibbon = counter * knot * (0.14 + 0.36 * spec + 0.24 * high);
    float offset = knot * (0.27 + 0.32 * bass + 0.26 * mid + 0.22 * spec + 0.18 * burst);

    float a = y - ribbon - offset;
    float b = y + ribbon + offset;
    float c = y + 0.62 * ribbon - 0.46 * offset + subRibbon * 0.35;
    float d = y - 0.62 * ribbon + 0.46 * offset - subRibbon * 0.35;

    float softWidth = 0.13 + 0.12 * bass + 0.13 * mid;
    float hotWidth = 0.022 + 0.014 * mid + 0.012 * high;
    float glowA = filament(a, softWidth) + 0.62 * filament(c, softWidth * 0.68);
    float glowB = filament(b, softWidth) + 0.62 * filament(d, softWidth * 0.68);
    float lineA = filament(a, hotWidth) + 0.66 * filament(c, hotWidth * 0.72);
    float lineB = filament(b, hotWidth) + 0.66 * filament(d, hotWidth * 0.72);

    // Ionized plasma micro-arcs and outer spark trains
    float outer = abs(y) - offset - 0.14 - 0.09 * carrier;
    float cell = fract(x * 28.0 - phase * 0.62) - 0.5;
    float strays = fract(x * 43.0 - phase * 0.95 + 0.25) - 0.5;
    float sparks = filament(cell, 0.20) * filament(outer, 0.036 + high * 0.036)
                   * (0.68 * high + 1.25 * accents.y);
    sparks += filament(strays, 0.15) * filament(outer - 0.09 - 0.12 * accents.y, 0.034)
              * accents.y * smoothstep(0.12, 0.49, x) * 0.98;

    // Harmonic bridge thread + snare discharge arcs across the axis
    float arcNoise = sin(x * 52.0 + phase * 6.0) * sin(x * 29.0 - phase * 4.2);
    float arc = filament(y - arcNoise * 0.12 * (0.2 + accents.x + accents.y), 0.016)
              * (0.22 * mid + 0.65 * accents.x) * smoothstep(0.08, 0.35, x);
    float midThread = filament(abs(y - ribbon * 0.28) - offset * 0.48, 0.018 + mid * 0.017)
                      * (0.24 * mid + 0.48 * accents.x * midShape);

    // Multi-layered central containment core & rotating shock rings
    float coreShape = x * (5.6 - 1.2 * bass) + abs(y) * (1.85 - 0.44 * bass);
    float core = filament(coreShape, 0.96) * (0.24 + bass * 0.58);
    float rim = filament(coreShape - 0.54 - 0.25 * bass, 0.042) * (0.34 + bass * 0.44);
    float outerRim = filament(coreShape - 0.80 - 0.30 * pulse.y * (1.0 - pulse.x), 0.036)
                   * (0.18 + pulse.y * (1.0 - pulse.x) * 0.68);
    float innerRim = filament(coreShape - 0.30, 0.048) * (0.30 + bass * 0.66);
    float aperture = smoothstep(0.012, 0.17, x);
    float power = 0.55 + 0.60 * mid + 0.34 * accents.x + 0.56 * burst;
    float charge = (0.44 + 0.90 * bass) * (1.0 - smoothstep(0.01, 0.18, x))
                 * filament(y, 0.22 + 0.22 * bass);
    float packets = filament(x - pulse.x * 1.15, 0.058) * pulse.y
                  * (1.0 - pulse.x) * (filament(a, 0.16) + filament(b, 0.16));

    vec3 cold = mix(lowTone.rgb, vec3(1.0), 0.16);
    vec3 warm = mix(highTone.rgb, vec3(1.0), 0.18);
    vec3 hot = mix(coreTone.rgb, vec3(1.0), 0.72);
    vec3 light = ((cold * (0.30 * glowA + 0.68 * lineA)
                  + warm * (0.30 * glowB + 0.68 * lineB)
                  + hot * (0.18 * (lineA + lineB))) * power * aperture
                  + (warm * midThread + mix(cold, hot, 0.72) * sparks + hot * arc) * aperture
                  + hot * (core * 0.52 + rim + outerRim + charge * 0.40 + innerRim * 0.54 + packets * 0.88)) * edge;
    float alpha = min(1.0, (max(light.r, max(light.g, light.b)) + 0.15 * (glowA + glowB) * edge));
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
