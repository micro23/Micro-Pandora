#version 300 es
precision highp float;
uniform vec2 uSize;
uniform mediump vec4 uDrive;
uniform mediump vec4 uOrbitGlow;
uniform vec4 uBands[14];
uniform float uAspect;
uniform float uFace;
uniform float uSeconds;
uniform float uRise;
uniform float uTilt;
uniform mediump sampler2D paletteStrip;
flat out mediump float tracer;
flat out mediump float nearSide;
flat out vec3 pigment;
out float wall;
flat out mediump float level;
flat out mediump float layer;
out vec2 facetUV;
float band(int i) {
    return uBands[clamp(i/4,0,13)][clamp(i%4,0,3)];
}
vec2 project(vec2 point){
    return vec2(point.x,point.y*uAspect + uTilt*point.x);
}
mediump float reflectionTracer(mediump float u){
    precision mediump float;
    return pow(.5+.5*cos(6.283185*(u*3.-.30)),14.);
}
void main(){
    int id=gl_InstanceID;
    if(uFace>1.5){
        float side=uFace-2.;
        float u=float(gl_VertexID/2)/160.;
        float a=(side+u)*3.14159265;
        vec2 unit=vec2(cos(a),sin(a));
        vec2 normal=normalize(vec2(unit.x*uAspect-unit.y*uTilt,unit.y));
        float across=float(gl_VertexID%2)*2.-1.;
        float radius=id==0?1.006:.88;
        vec2 xy=project(unit*radius)+normal*across*vec2(.0035,.0095);
        gl_Position=vec4(xy*uSize,0.,1.);
        nearSide=side;
        level=id==0?1.:.51;
        layer=3.;
        wall=across;
        facetUV=vec2(0.);
        tracer=reflectionTracer(u+uSeconds*.041);
        pigment=uOrbitGlow.a>0. ? uOrbitGlow.rgb : vec3(.26,.78,1.);
        return;
    }
    bool inner=id>=133;
    int ix;
    float count,radius,thickness,sweepOffset,weightStart;
    int stride;
    if      (id<68)  { ix=id;     count=68.;radius=1.0; thickness=.045;sweepOffset=.21;weightStart=0.;  stride=53; }
    else if (id<133) { ix=id-68;  count=65.;radius=.94; thickness=.043;sweepOffset=.62;weightStart=136.;stride=49; }
    else if (id<194) { ix=id-133; count=61.;radius=.828;thickness=.044;sweepOffset=.37;weightStart=266.;stride=47; }
    else             { ix=id-194; count=56.;radius=.766;thickness=.044;sweepOffset=.77;weightStart=388.;stride=43; }
    // Track each bar's identity as it passes from far side to near side.
    // Slot offsets wrap only at the side tips, never across the globe.
    float travel=.5+sweepOffset+uSeconds*(inner?-1./54.:1./36.)*count*2.;
    float slot=uFace*count+float(ix);
    float cell=slot+fract(travel);
    float barId=mod(slot-floor(travel)+count*144.,count*2.);
    float identity=barId/(count*2.);
    // Reserve weighted positions from the outer lane inward. At a boundary
    // interleave its two colors around the lane, rather than forming a wedge.
    // Each stride is coprime to its lane's total, so every position occurs once.
    int rank=(int(barId)*stride)%int(count*2.);
    int paletteIndex=min(511,int((weightStart+float(rank)+.5)*512./500.));
    pigment=texelFetch(paletteStrip,ivec2(paletteIndex,0),0).rgb;
    float march=1.-abs(2.*identity-1.);
    float pitch=3.14159265/count;
    float theta=cell*pitch;
    float halfPitch=pitch*(inner?.373:.427);
    float a=theta-halfPitch,b=theta+halfPitch;
    // Each rotating bar keeps its own frequency and sensitivity around the full disc.
    // A deterministic offset gives nearby bars distinct heights, without flickering.
    float character=fract((barId+17.*sweepOffset)*.618033989);
    float frequency=clamp(march*55.+(character-.5)*4.,0.,55.);
    int bin=min(54,int(frequency));
    float main=mix(band(bin),band(bin+1),frequency-float(bin));
    float shoulder=.5*(band(max(0,bin-2))+band(min(55,bin+3)));
    float detail=max(0.,main-shoulder);
    float loud=clamp(1.06*main+.39*detail-.064,0.,1.);
    float kick=uDrive.y*(.035+.22*(1.-march)*(1.-march));
    float peak=clamp((loud+kick)*mix(.64,1.23,character),0.,1.);
    float depthGain=radius>.965?1.:radius>.90?.88:radius>.80?.82:.72;
    // Height moves along screen vertical, never tangentially.
    float lift=.009+uRise*peak*(.21+.79*peak)*depthGain;
    vec2 q0=project(vec2(cos(a),sin(a))*(radius-thickness));
    vec2 q1=project(vec2(cos(b),sin(b))*(radius-thickness));
    vec2 q2=project(vec2(cos(b),sin(b))*radius);
    vec2 q3=project(vec2(cos(a),sin(a))*radius);
#ifdef ORBIT_INDEXED_RINGS
    int face=gl_VertexID/4;
    int corner=gl_VertexID%4;
#else
    int face=gl_VertexID/6;
    int k=gl_VertexID%6;
    int corner=k==0||k==3?0:(k==1?1:(k==5?3:2));
#endif
    vec2 xy;
    float top=0.;
    if(face==0){
      xy=corner==0||corner==3?q3:q2;
      top=corner>=2?1.:0.;
    }else if(face==1){
      xy=corner==0||corner==3?q0:q3;
      top=corner>=2?1.:0.;
    }else{
      xy=corner==0?q3:corner==1?q2:corner==2?q1:q0;
      top=1.;
    }
    xy.y+=top*lift;
    gl_Position=vec4(xy*uSize,0.,1.);
    wall=top;
    layer=float(face);
    facetUV=vec2(corner==1||corner==2?1.:0.,corner>=2?1.:0.);
    level=peak;
    tracer=reflectionTracer(identity);
    nearSide=uFace;
}
