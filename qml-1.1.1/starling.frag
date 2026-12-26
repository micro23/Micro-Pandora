#version 440
layout(location=0) in vec2 sheetUV;
layout(location=1) in vec3 plumage;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 viewport; // width, height, common wingspan, bird count
    vec4 clockData; // elapsed, travel, wing phase, air
    vec4 steering; // bass, mids, wave age, strength
    vec4 trail; // previous age, strength, light background, sky
    vec4 tint0;
    vec4 tint1;
    vec4 tint2;
    vec4 tint3;
    vec4 tint4;
};
layout(binding=1) uniform sampler2D wingMap;
void main() {
    float mask = texture(wingMap, sheetUV).a;
    // Preserve thin bills and pointed primaries when sampling a small mip.
    float coverage = min(1., mask * 1.34) * qt_Opacity;
    fragColor = vec4(min(plumage, vec3(1.))*coverage,coverage);
}
