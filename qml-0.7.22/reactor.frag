#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 drive; // bass, mids, high, phase
    vec2 pulse; // age, strength
    vec2 accents; // mid and treble onsets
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
    float midShape = (0.60 + 0.40 * sin(x * 20.0 + phase * 1.45));
    float swing = knot * (0.24 + 0.59 * mid + 0.28 * accents.x * midShape + 0.29 * burst);
    float ribbon = carrier * swing;
    float offset = knot * (0.29 + 0.33 * bass + 0.28 * mid + 0.16 * burst);
    float a = y - ribbon - offset;
    float b = y + ribbon + offset;
    float c = y + 0.64 * ribbon - 0.48 * offset;
    float d = y - 0.64 * ribbon + 0.48 * offset;

    float softWidth = 0.12 + 0.11 * bass + 0.12 * mid;
    float hotWidth = 0.022 + 0.014 * mid + 0.012 * high;
    float glowA = filament(a, softWidth) + 0.58 * filament(c, softWidth * 0.67);
    float glowB = filament(b, softWidth) + 0.58 * filament(d, softWidth * 0.67);
    float lineA = filament(a, hotWidth) + 0.62 * filament(c, hotWidth * 0.72);
    float lineB = filament(b, hotWidth) + 0.62 * filament(d, hotWidth * 0.72);

    // The outer spark trains respond to upper frequencies independently.
    // Onsets briefly throw a second row of sparks beyond the filaments.
    float outer = abs(y) - offset - 0.13 - 0.084 * carrier;
    float cell = fract(x * 28.0 - phase * 0.55) - 0.5;
    float strays = fract(x * 41.0 - phase * 0.85 + 0.25) - 0.5;
    float sparks = filament(cell, 0.19) * filament(outer, 0.035 + high * 0.035)
                   * (0.66 * high + 1.20 * accents.y);
    sparks += filament(strays, 0.14) * filament(outer - 0.09 - 0.11 * accents.y, 0.035)
              * accents.y * smoothstep(0.14, 0.49, x) * 0.93;

    float midThread = filament(abs(y - ribbon * 0.28) - offset * 0.48, 0.017 + mid * 0.016)
                      * (0.22 * mid + 0.45 * accents.x * midShape);
    float coreShape = x * (6.0 - 1.2 * bass) + abs(y) * (1.9 - 0.43 * bass);
    float core = filament(coreShape, 0.94) * (0.22 + bass * 0.55);
    float rim = filament(coreShape - 0.54 - 0.23 * bass, 0.040) * (0.30 + bass * 0.40);
    float aperture = smoothstep(0.015, 0.18, x);
    float power = 0.53 + 0.59 * mid + 0.32 * accents.x + 0.53 * burst;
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
                  + hot * (0.15 * (lineA + lineB))) * power * aperture
                  + (warm * midThread + mix(cold, hot, 0.68) * sparks) * aperture
                  + hot * (core * 0.48 + rim + charge * 0.37 + innerRim * 0.50 + packets * 0.83)) * edge;
    float alpha = min(1.0, (max(light.r, max(light.g, light.b)) + 0.14 * (glowA + glowB) * edge));
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
