#version 300 es
precision mediump float;
in vec3 tint;
flat in vec3 pigment;
in float wall;
in float level;
in float layer;
in vec2 facetUV;
out vec4 color;
void main(){
    float u=tint.x;
    float hueFlow=.5+.5*cos(6.283185*(u-.16));
    float tracer=pow(.5+.5*cos(6.283185*(u*3.-.30)),14.);
    float nearSide=tint.z;
    // Obsidian stays neutral-dark, with just enough reflection to show its shape.
    vec3 hue=pigment*.96+vec3(.023);
    vec3 highlight=mix(hue,vec3(1.),.34);
    float shade=layer>1.9?1.12:(layer>.9?.55:.78);
    float top=pow(wall,1.7);
    vec3 lit=hue*(.47 + .50*top + .49*level)*shade;
    lit+=mix(hue,highlight,.36)*.68*top*(.16+.54*level);
    lit+=mix(highlight,hue,.38)*tracer*top*(.17+.32*level);
    vec2 edgeDist=min(facetUV,1.-facetUV);
    float rim=1.-smoothstep(0.,.086,min(edgeDist.x,edgeDist.y));
    vec3 prism=mix(hue,vec3(1.),.42);
    lit+=prism*rim*(.17+.25*level+.17*step(1.9,layer));
    float opacity=(.75+.12*nearSide+.085*level)*mix(.78,1.,wall);
    color=vec4(lit*opacity,opacity);
}
