#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 drive; // bass, mids, high, phase
    vec2 pulse; // age, strength
    vec4 lowTone;
    vec4 highTone;
    vec4 coreTone;
};

float filament(float distance, float width)
{
    return 1.0 - smoothstep(width * 0.32, width, abs(distance));
}

void main()
{
    vec2 p = qt_TexCoord0 * 2.0 - 1.0;
    float x = abs(p.x);
    float y = -p.y;
    float edge = (1.0 - smoothstep(0.68, 1.0, x))
               * (1.0 - smoothstep(0.70, 1.0, abs(y)));
    float bass = drive.x;
    float mid = drive.y;
    float high = drive.z;
    float phase = drive.w;

    // Two strands twist around one another. The bass kick travels down them
    // as a separate envelope, so quieter notes keep their own motion.
    float carrier = sin(x * 14.0 - phase * 1.5);
    float knot = 0.11 + 0.47 * sin(x * 3.07);
    float burst = pulse.y * (1.0 - pulse.x)
                * filament(x - pulse.x * 1.13, 0.19);
    float swing = knot * (0.23 + 0.50 * mid + 0.37 * burst);
    float ribbon = carrier * swing;
    float offset = knot * (0.34 + 0.42 * bass + 0.19 * burst);
    float a = y - ribbon - offset;
    float b = y + ribbon + offset;
    float c = y + 0.64 * ribbon - 0.48 * offset;
    float d = y - 0.64 * ribbon + 0.48 * offset;

    float softWidth = 0.14 + 0.13 * bass;
    float hotWidth = 0.023 + 0.017 * high;
    float glowA = filament(a, softWidth) + 0.58 * filament(c, softWidth * 0.67);
    float glowB = filament(b, softWidth) + 0.58 * filament(d, softWidth * 0.67);
    float lineA = filament(a, hotWidth) + 0.62 * filament(c, hotWidth * 0.72);
    float lineB = filament(b, hotWidth) + 0.62 * filament(d, hotWidth * 0.72);

    float cell = abs(fract(x * 33.0 - phase * 0.45) - 0.5);
    float sparks = (1.0 - smoothstep(0.035, 0.18, cell)) * high
                 * filament(abs(y) - offset - 0.15 - 0.11 * carrier, 0.032);
    float coreShape = x * (6.0 - 1.2 * bass) + abs(y) * (1.9 - 0.43 * bass);
    float core = filament(coreShape, 0.94) * (0.22 + bass * 0.55);
    float rim = filament(coreShape - 0.54 - 0.23 * bass, 0.040) * (0.30 + bass * 0.40);
    float aperture = smoothstep(0.015, 0.18, x);
    float power = 0.59 + 0.39 * mid + 0.72 * burst;
    float charge = (0.40 + 0.85 * bass) * (1.0 - smoothstep(0.01, 0.18, x))
                 * filament(y, 0.22 + 0.20 * bass);
    float innerRim = filament(coreShape - 0.31, 0.047) * (0.27 + bass * 0.64);
    float packets = filament(x - pulse.x * 1.13, 0.055) * pulse.y
                  * (1.0 - pulse.x) * (filament(a, 0.15) + filament(b, 0.15));

    vec3 cold = mix(lowTone.rgb, vec3(1.0), 0.16);
    vec3 warm = mix(highTone.rgb, vec3(1.0), 0.16);
    vec3 hot = mix(coreTone.rgb, vec3(1.0), 0.68);
    vec3 light = ((cold * (0.28 * glowA + 0.64 * lineA)
                  + warm * (0.28 * glowB + 0.64 * lineB)
                  + hot * (0.15 * (lineA + lineB) + 0.74 * sparks)) * power * aperture
                  + hot * (core * 0.48 + rim + charge * 0.37 + innerRim * 0.50 + packets * 0.83)) * edge;
    float alpha = min(1.0, (max(light.r, max(light.g, light.b)) + 0.14 * (glowA + glowB) * edge));
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
