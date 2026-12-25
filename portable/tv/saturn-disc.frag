#version 300 es
precision mediump float;
flat in mediump float tracer;
flat in mediump float nearSide;
flat in vec3 pigment;
in float wall;
flat in mediump float level;
flat in mediump float layer;
in vec2 facetUV;
out vec4 color;
void main(){
    // Tracer and lane properties are constant across a bar; the vertex
    // pass evaluates them once per vertex instead of once per covered pixel.
    // Obsidian stays neutral-dark, with just enough reflection to show its shape.
    vec3 hue=pigment*.96+vec3(.023);
    vec3 highlight=mix(hue,vec3(1.),.34);
    float shade=layer>1.9?1.12:(layer>.9?.63:.81);
    float top=pow(wall,1.7);
    vec3 lit=hue*(.47 + .50*top + .49*level)*shade;
    lit+=mix(hue,highlight,.36)*.68*top*(.16+.54*level);
    lit+=mix(highlight,hue,.38)*tracer*top*(.17+.32*level);
    vec2 footprint=max(fwidth(facetUV),vec2(.001));
    vec2 edgeDist=min(facetUV,1.-facetUV);
    // Keep the front bevel visible at television viewing distance.
    vec2 bevel=max(vec2(.086),min(.24*footprint,vec2(.32)));
    float rim=1.-smoothstep(0.,1.,min(edgeDist.x/bevel.x,edgeDist.y/bevel.y));
    vec3 prism=mix(hue,vec3(1.),.42);
    lit+=prism*rim*(.22+.18*level+.19*step(1.9,layer));
    // Glancing light along the outer wall. Only one edge of the glass
    // catches it, so the tops and the inner facets keep the cover material.
    float glint=(1.-smoothstep(0.,.13,wall))*(1.-step(.5,layer));
    lit+=glint*mix(hue,vec3(.28,.87,1.),.74)*(.50+.40*nearSide);
    float opacity=(.75+.12*nearSide+.085*level)*mix(.78,1.,wall);
    // Fade exposed boundaries, never the joins between side, wall and top.
    vec2 outside=vec2(layer>.5 && layer<1.5?facetUV.x:1.-facetUV.x,
                     layer>1.5?1.-facetUV.y:facetUV.y);
    vec2 aa=clamp(.5 + outside/min(.80*footprint,.22),0.,1.);
    color=vec4(lit*opacity,opacity)*(aa.x*aa.y);
}
