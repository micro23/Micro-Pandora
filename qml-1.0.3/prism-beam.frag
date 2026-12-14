#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 pigment;
    float strength;
    float endLight;
    vec2 wave;
    float fadeIn;
};

void main() {
    float along = qt_TexCoord0.x;
    float across = (qt_TexCoord0.y - 0.5) * 4.5;
    float width = mix(0.88, 1.13, smoothstep(0.0, 0.8, along));
    float delta = (along - wave.x) / 0.095;
    float packet = exp(-delta * delta) * wave.y * sin(3.141593 * wave.x);
    float d = across / (width * (1.0 + 0.90 * packet));
    float core = exp(-d * d * 5.8);
    float fringe = exp(-d * d * 1.2);
    float haze = exp(-d * d * 0.48);
    float tip = mix(1.0 - smoothstep(0.69, 1.0, along), 1.0, endLight);
    float entry = mix(1.0, smoothstep(0.0, 0.18, along), fadeIn);
    float exposure = (0.73 + 0.27 * strength) * tip * entry;
    float alpha = clamp(core + mix(0.50, 0.26, fadeIn) * fringe + mix(0.11, 0.045, fadeIn) * haze, 0.0, 1.0) * exposure;
    vec3 light = mix(pigment.rgb, vec3(1.0), core * (0.12 + 0.25 * (1.0 - along)));
    light = mix(light, vec3(1.0), 0.69 * packet * core);
    alpha = min(1.0, alpha + packet * fringe * 0.60);
    fragColor = vec4(light * alpha, alpha) * qt_Opacity;
}
