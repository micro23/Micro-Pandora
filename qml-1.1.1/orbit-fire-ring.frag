#version 440
// Fire TV 1.4.38 Saturn raised-bar material and edge lighting.
layout(location=0) in vec3 tint;
layout(location=1) in vec2 facetUV;
layout(location=2) in vec3 wallDriveFace;
layout(location=3) in float pigmentIndex;
layout(location=4) in float bridge;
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
    vec2 footprint=max(fwidth(facetUV),vec2(.001));
    if(bridge>.5) discard;
    float wall=wallDriveFace.x, level=wallDriveFace.y, layer=wallDriveFace.z;
    vec3 pigment=texture(paletteStrip,vec2(pigmentIndex,.125)).rgb;
    float tracer=tint.x;
    float luma=dot(pigment,vec3(.2126,.7152,.0722));
    vec3 hue=pigment*.96+vec3(.023)+glowColor.rgb*.15*(1.-luma);
    vec3 highlight=mix(hue,vec3(1.),.34);
    float shade=layer>1.9?1.12:(layer>.9?.63:.81);
    float top=pow(wall,1.7);
    vec3 lit=hue*(.47+.50*top+.49*level)*shade;
    lit+=mix(hue,highlight,.36)*.68*top*(.16+.54*level);
    lit+=mix(highlight,hue,.38)*tracer*top*(.17+.32*level);
    vec2 edgeDist=min(facetUV,1.-facetUV);
    // A subpixel bevel keeps the narrow front facets visible in shadow.
    vec2 bevel=max(vec2(.086),min(.24*footprint,vec2(.32)));
    float rim=1.-smoothstep(0.,1.,min(edgeDist.x/bevel.x,edgeDist.y/bevel.y));
    vec3 prism=mix(hue,vec3(1.),.42);
    lit+=prism*rim*(.27+.20*level+.14*step(1.9,layer));
    lit+=glowColor.rgb*.64*rim*nearPass*.16;
    float lip = 1.-smoothstep(.0,.075,1.-wall);
    float foot = 1.-smoothstep(.0,.12,wall);
    lit += mix(highlight,mix(glowColor.rgb,vec3(1.),.58),.49) * (lip*(.15+.37*level)+.41*foot);
    lit += prism * (rim*.18 + .20*tracer*level);
    float opacity=(.44+.12*tint.z+.12*level)*mix(.52,1.,wall);
    opacity = max(opacity,.82*max(foot,lip));
    lit += mix(prism,mix(glowColor.rgb,vec3(1.),.74),.58) * (foot*.70+tracer*(lip+.45*rim));
    lit += glowColor.rgb*.54*lip*level;
    vec2 outside=vec2(layer>.5 && layer<1.5?facetUV.x:1.-facetUV.x,
                     layer>1.5?1.-facetUV.y:facetUV.y);
    vec2 aa=clamp(.5+outside/min(.80*footprint,.22),0.,1.);
    fragColor=vec4(lit*opacity,opacity)*(qt_Opacity*aa.x*aa.y);
}
