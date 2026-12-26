#version 440

layout(location=0) in vec2 facet;
layout(location=1) in float pigmentU;
layout(location=2) in float bridge;
layout(location=3) in float drive;
layout(location=0) out vec4 fragColor;

layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 geometry;
    vec4 motion;
    float nearPass;
    vec4 b0; vec4 b1; vec4 b2; vec4 b3; vec4 b4; vec4 b5; vec4 b6;
    vec4 b7; vec4 b8; vec4 b9; vec4 b10; vec4 b11; vec4 b12; vec4 b13;
    vec4 glowColor;
};
layout(binding=1) uniform sampler2D paletteStrip;

void main() {
    vec2 footprint=max(fwidth(facet),vec2(.001));
    if(bridge>.5) discard;
    // Palette lookup stays in the fragment stage so even GL 2.1 / ES 2
    // hardware without vertex texture fetch can draw the Orbit rings.
    vec3 mineral=texture(paletteStrip,vec2(pigmentU,1./6.)).rgb*.96+vec3(.025);
    float high=clamp(facet.y*2.,0.,1.);
    float face=step(.5,facet.y);
    float side=min(facet.x,1.-facet.x);
    float rim=1.-smoothstep(.01,.12,min(side,min(abs(facet.y-.5)*3.,1.-facet.y)));
    vec3 shade=mineral*(.49+.44*high+.41*drive+.19*face);
    shade+=mix(mineral,vec3(1.),.34)*(.23*rim+.22*face+.12*drive*high);
    float rail = 1.-smoothstep(.0,.08,facet.y);
    float light = rail*.92+.28*rim+.30*face*drive;
    shade += mix(mineral,glowColor.rgb,.56)*light + glowColor.rgb*.08;
    float alpha=(.49+.11*nearPass+.12*drive)*(.65+.35*high);
    // Keep the glass faces translucent and only fade their rasterized edges.
    // Do not soften the interior crease at facet.y == .5.
    vec2 edge=min(facet,1.-facet);
    vec2 aa=clamp(.5 + edge/min(.80*footprint,.22),0.,1.);
    fragColor=vec4(shade*alpha,alpha)*(qt_Opacity*aa.x*aa.y);
}
