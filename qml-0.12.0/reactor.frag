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
    vec4 lyric;   // lyricPulse, lyricPresence, vocal, 0
};

float filament(float distance, float width)
{
    return 1.0 - smoothstep(width * 0.25, width, abs(distance));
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
               * (1.0 - smoothstep(0.66, 1.0, abs(y)));

    float bass = drive.x;
    float mid = drive.y;
    float high = drive.z;
    float phase = drive.w;
    float lyricPulse = lyric.x;
    float lyricPresence = lyric.y;
    float vocal = lyric.z;

    float totalEnergy = clamp(bass * 0.45 + mid * 0.35 + high * 0.20, 0.0, 1.0);
    float spec = frequency(x);

    // Taper smoothly from the center aperture out to the horizontal tips
    float envWindow = smoothstep(0.015, 0.18, x) * (1.0 - smoothstep(0.56, 0.98, x));
    float calmAmp = 0.018 + 0.024 * totalEnergy;
    float waveCarrier = sin(x * 10.5 - phase * 1.45);
    float harmonicCarrier = sin(x * 17.5 + phase * 1.95);

    // Kick shock packet travels outward along the strands only on real kicks
    float packetPos = pulse.x * 1.05;
    float packetEnv = pulse.y * (1.0 - pulse.x) * exp(-abs(x - packetPos) * 8.0);

    // Primary and counter-harmonic waveforms driven directly by spectrum & vocals
    float primaryAmp = envWindow * (calmAmp + 0.46 * pow(spec, 1.08) + 0.22 * mid + 0.24 * packetEnv);
    float waveA = waveCarrier * primaryAmp;
    float waveB = -waveA * (0.86 + 0.14 * harmonicCarrier);

    // Vocal/lyric resonance thread glides gently through the center spine
    float vocalDrive = clamp(vocal * 0.65 + lyricPulse * 0.72 + lyricPresence * 0.25, 0.0, 1.0);
    float vocalFocus = exp(-x * x * 1.8);
    float vocalWave = sin(x * 15.0 - phase * 2.35 - lyricPulse * 1.4) * smoothstep(0.0, 0.12, x) * (1.0 - smoothstep(0.50, 0.94, x))
                    * (0.014 + 0.22 * vocalDrive * (0.65 + 0.35 * vocalFocus));

    float lineW = 0.014 + 0.008 * totalEnergy;
    float glowW = 0.055 + 0.045 * totalEnergy + 0.035 * packetEnv;

    float strandA = filament(y - waveA, lineW);
    float strandB = filament(y - waveB, lineW);
    float bloomA = exp(-abs(y - waveA) / glowW) * (0.14 + 0.44 * spec + 0.28 * packetEnv);
    float bloomB = exp(-abs(y - waveB) / glowW) * (0.14 + 0.44 * spec + 0.28 * packetEnv);

    float vocalLine = filament(y - vocalWave, 0.012 + 0.010 * vocalDrive) * (0.14 + 0.85 * vocalDrive);
    float vocalBloom = exp(-abs(y - vocalWave) / (0.042 + 0.018 * lyricPulse)) * 0.32 * vocalDrive;

    // Delicate pinpoint treble sparkles along the crests ONLY on real high-frequency transients
    float crestDist = min(abs(y - waveA), abs(y - waveB));
    float sparkGate = clamp(accents.y * 0.85 + max(0.0, high - 0.28) * 0.8, 0.0, 1.0);
    float sparkCell = fract(x * 22.0 - phase * 0.75) - 0.5;
    float sparkle = exp(-sparkCell * sparkCell * 42.0) * exp(-crestDist * crestDist * 750.0)
                  * envWindow * sparkGate * 0.95;

    // Refined central containment orb + single kick shockwave ring (kept compact vertically)
    float coreDist = length(vec2(x * 2.4, y * 1.45));
    float coreRadius = 0.12 + 0.15 * bass + 0.07 * lyricPulse;
    float coreOrb = exp(-coreDist * coreDist / max(0.005, coreRadius * coreRadius * 0.45)) * (0.14 + 0.62 * bass + 0.25 * lyricPulse);
    float coreRing = filament(coreDist - coreRadius, 0.015 + 0.010 * bass) * (0.24 + 0.62 * bass + 0.32 * lyricPulse);
    float shockRing = filament(coreDist - (0.14 + pulse.x * 0.72), 0.017) * pulse.y * (1.0 - pulse.x) * 0.85;

    // Richly contrasting album-cover colors gliding seamlessly across the ribbons
    vec3 toneA = mix(lowTone.rgb, coreTone.rgb, clamp(x * 0.85, 0.0, 0.65));
    vec3 toneB = mix(highTone.rgb, coreTone.rgb, clamp((1.0 - x) * 0.35 + 0.15 * mid, 0.0, 0.50));
    vec3 toneC = mix(coreTone.rgb, lowTone.rgb, 0.32);
    vec3 crestA = mix(toneA, vec3(1.0), 0.18);
    vec3 crestB = mix(toneB, vec3(1.0), 0.18);
    vec3 crestC = mix(toneC, vec3(1.0), 0.28);

    float activeBoost = 0.22 + 0.78 * clamp(totalEnergy * 1.35 + lyricPulse * 0.35, 0.0, 1.0);
    vec3 light = toneA * bloomA
               + toneB * bloomB
               + crestA * strandA * (0.38 + 0.68 * spec + 0.45 * packetEnv) * activeBoost
               + crestB * strandB * (0.38 + 0.68 * spec + 0.45 * packetEnv) * activeBoost
               + crestC * (vocalLine + vocalBloom)
               + mix(toneB, vec3(1.0), 0.45) * sparkle
               + toneC * coreOrb
               + crestC * (coreRing + shockRing);

    light *= edge;
    float alpha = clamp(max(light.r, max(light.g, light.b)), 0.0, 1.0);
    fragColor = vec4(min(light, vec3(alpha)), alpha) * qt_Opacity;
}
