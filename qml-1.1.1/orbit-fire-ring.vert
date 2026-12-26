#version 440
// Fire TV 1.4.38 assets/saturn-disc.vert, using Qt's GridMesh instead of
// gl_InstanceID. Screen Y is inverted after projecting the whole face.
layout(location=0) in vec4 qt_Vertex;
layout(location=1) in vec2 qt_MultiTexCoord0;
layout(location=0) out vec3 tint;
layout(location=1) out vec2 facetUV;
layout(location=2) out vec3 wallDriveFace;
layout(location=3) out float pigmentIndex;
layout(location=4) out float bridge;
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
float band(int i) {
    int n=int(clamp(float(i),0.,55.)), k=int(mod(float(n),4.));
    switch(n/4) {
        case 0:return b0[k]; case 1:return b1[k]; case 2:return b2[k]; case 3:return b3[k];
        case 4:return b4[k]; case 5:return b5[k]; case 6:return b6[k]; case 7:return b7[k];
        case 8:return b8[k]; case 9:return b9[k]; case 10:return b10[k]; case 11:return b11[k];
        case 12:return b12[k]; default:return b13[k];
    }
}
vec2 project(vec2 point){ return vec2(point.x, point.y*.29 + motion.y*point.x); }
void main() {
    int col=int(floor(qt_MultiTexCoord0.x*2999.+.5));
    int role=int(mod(float(col),4.));
    int faceSlot=int(min(749.,float(col/4+(role==3?1:0))));
    int id=faceSlot/3, face=faceSlot-id*3;
    bool right=role==1 || role==2;
    float row=step(.5, qt_MultiTexCoord0.y);
    bridge=role>=2?1.:0.;
    bool inner=id>=133;
    int ix;
    float count,radius,thickness,sweepOffset,weightStart,stride;
    if      (id<68)  { ix=id;     count=68.;radius=1.0; thickness=.045;sweepOffset=.21;weightStart=0.;  stride=53.; }
    else if (id<133) { ix=id-68;  count=65.;radius=.94; thickness=.043;sweepOffset=.62;weightStart=136.;stride=49.; }
    else if (id<194) { ix=id-133; count=61.;radius=.828;thickness=.044;sweepOffset=.37;weightStart=266.;stride=47.; }
    else             { ix=id-194; count=56.;radius=.766;thickness=.044;sweepOffset=.77;weightStart=388.;stride=43.; }
    thickness *= .59;
    float travel=.5+sweepOffset+motion.x*(inner?-1./54.:1./36.)*count*2.;
    float slot=nearPass*count+float(ix);
    float cell=slot+fract(travel);
    float barId=mod(slot-floor(travel)+count*144.,count*2.);
    float identity=barId/(count*2.);
    float rank=mod(barId*stride,count*2.);
    pigmentIndex=(min(511.,floor((weightStart+rank+.5)*512./500.))+.5)/512.;
    float march=1.-abs(2.*identity-1.);
    float pitch=3.14159265/count;
    float theta=cell*pitch;
    float halfPitch=pitch*(inner?.242:.269);
    float a=theta-halfPitch,b=theta+halfPitch;
    float character=fract((barId+17.*sweepOffset)*.618033989);
    float frequency=clamp(march*55.+(character-.5)*4.,0.,55.);
    int bin=int(min(54.,frequency));
    float main=mix(band(bin),band(bin+1),frequency-float(bin));
    float shoulder=.5*(band(bin-2)+band(bin+3));
    float detail=max(0.,main-shoulder);
    float loud=clamp(1.19*main+.38*detail-.022,0.,1.);
    float kick=motion.w*(.035+.22*(1.-march)*(1.-march));
    float peak=clamp((loud+kick)*mix(.64,1.23,character),0.,1.);
    float depthGain=radius>.965?1.:radius>.90?.88:radius>.80?.82:.72;
    float lift=.0065+motion.z*peak*depthGain*.82;
    vec2 q0=project(vec2(cos(a),sin(a))*(radius-thickness));
    vec2 q1=project(vec2(cos(b),sin(b))*(radius-thickness));
    vec2 q2=project(vec2(cos(b),sin(b))*radius);
    vec2 q3=project(vec2(cos(a),sin(a))*radius);
    vec2 xy;
    if(face==0) xy=right?q2:q3;
    else if(face==1) xy=right?q3:q0;
    else xy=row>.5?(right?q1:q0):(right?q2:q3);
    float top=face==2?1.:row;
    xy.y+=top*lift;
    gl_Position=qt_Matrix*vec4(geometry.xy+vec2(xy.x,-xy.y)*geometry.zw,qt_Vertex.z,qt_Vertex.w);
    wallDriveFace=vec3(top,peak,float(face));
    facetUV=vec2(right?1.:0.,row);
    // Identity is constant across a facet. Evaluate the traveling highlight
    // per vertex instead of running a trigonometric function at every pixel.
    float tracer = pow(.5+.5*cos(6.283185*(identity*3.-.30)),14.);
    tint=vec3(tracer,inner?.52:1.,nearPass);
}
