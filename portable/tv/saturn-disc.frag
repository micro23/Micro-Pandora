#version 300 es
precision mediump float;
flat in mediump float tracer;
flat in mediump float nearSide;
flat in vec3 pigment;
in float wall;
flat in mediump float level;
flat in mediump float layer;
in vec2 facetUV;
uniform mediump vec4 uOrbitGlow;
out vec4 color;
void main(){
    bool cover=uOrbitGlow.a>0.;
    if(layer>2.5){
        float a=1.-abs(wall);
        float light=a*(.73+.18*nearSide+.09*tracer)*level;
        vec3 shine=cover ? mix(pigment,vec3(1.),.80) : vec3(.87,.98,1.);
        color=vec4(mix(pigment,shine,tracer),1.)*light;
        return;
    }
    // Tracer and lane properties are constant across a bar; the vertex
    // pass evaluates them once per vertex instead of once per covered pixel.
    // Obsidian stays neutral-dark, with just enough reflection to show its shape.
    float peak=max(pigment.r,max(pigment.g,pigment.b));
    vec3 ambient=cover ? vec3(.055) : vec3(.032,.059,.082);
    vec3 hue=pigment*(.85+.33*(1.-peak))+ambient*(1.-peak);
    vec3 highlight=mix(hue,vec3(1.),.34);
    float shade=layer>1.9?1.12:(layer>.9?.63:.81);
    float top=wall*(.21+.79*wall);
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
    lit+=glint*mix(hue,cover ? uOrbitGlow.rgb : vec3(.28,.87,1.),.74)*(.50+.40*nearSide);
    // Continuous basal highlight stitches the facets into illuminated
    // orbital lanes while a narrow blade of light catches each raised cap.
    vec3 seam=mix(hue,cover ? uOrbitGlow.rgb : vec3(.26,.74,1.),.60);
    float footing=1.-smoothstep(.0,.16,wall);
    float crest=smoothstep(.89,1.,wall);
    lit+=seam*footing*(.68+.51*tracer);
    lit+=highlight*crest*(.11+.34*level+.14*tracer);
    // Transparent quiet prisms leave the far ellipse and sky visible.
    float opacity=(.29+.12*nearSide+.52*level)*mix(.71,1.,wall);
    opacity=max(opacity,footing*(.55+.27*nearSide));
    // Fade exposed boundaries, never the joins between side, wall and top.
    vec2 outside=vec2(layer>.5 && layer<1.5?facetUV.x:1.-facetUV.x,
                     layer>1.5?1.-facetUV.y:facetUV.y);
    vec2 aa=clamp(.5 + outside/min(.80*footprint,.22),0.,1.);
    color=vec4(lit*opacity,opacity)*(aa.x*aa.y);
}
