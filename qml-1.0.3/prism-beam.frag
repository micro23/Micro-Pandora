#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 pigment;
    float strength;
    float endLight;
    float fadeIn;
};

void main() {
    float along = qt_TexCoord0.x;
    float across = (qt_TexCoord0.y - 0.5) * 4.5;
    float width = mix(0.88, 1.13, smoothstep(0.0, 0.8, along));
    float d = across / width;
    float core = exp(-d * d * 5.8);
    float fringe = exp(-d * d * 1.2);
    float haze = exp(-d * d * 0.48);
    float tip = mix(1.0 - smoothstep(0.56, 1.0, along), 1.0, endLight);
    float entry = mix(1.0, smoothstep(0.0, 0.18, along), fadeIn);
    float exposure = (0.73 + 0.27 * strength) * tip * entry;
    float alpha = clamp(core + 0.49 * fringe + 0.11 * haze, 0.0, 1.0) * exposure;
    vec3 light = mix(pigment.rgb, vec3(1.0), core * (0.12 + 0.25 * (1.0 - along)));
    fragColor = vec4(light * alpha, alpha) * qt_Opacity;
}
