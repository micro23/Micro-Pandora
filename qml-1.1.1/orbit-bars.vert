#version 440

layout(location=0) in vec4 qt_Vertex;
layout(location=1) in vec2 qt_MultiTexCoord0;

layout(location=0) out vec2 facet;
layout(location=1) out float pigmentU;
layout(location=2) out float bridge;
layout(location=3) out float drive;

layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 geometry;                 // center x, center y, half-width, half-height
    vec4 motion;                   // seconds, seesaw tilt, rise scale, beat
    float nearPass;
    vec4 b0; vec4 b1; vec4 b2; vec4 b3; vec4 b4; vec4 b5; vec4 b6;
    vec4 b7; vec4 b8; vec4 b9; vec4 b10; vec4 b11; vec4 b12; vec4 b13;
    vec4 glowColor;
};

float band(int i) {
    // Qt also packages this shader as GLSL 1.20 and GLES 1.00.
    // In those profiles integer remainder is unavailable; all these
    // indices are small nonnegative integers, exact in float.
    int n=int(clamp(float(i),0.,55.)), k=int(mod(float(n),4.));
    switch(n/4) {
        case 0:return b0[k]; case 1:return b1[k]; case 2:return b2[k]; case 3:return b3[k];
        case 4:return b4[k]; case 5:return b5[k]; case 6:return b6[k]; case 7:return b7[k];
        case 8:return b8[k]; case 9:return b9[k]; case 10:return b10[k]; case 11:return b11[k];
        case 12:return b12[k]; default:return b13[k];
    }
}
vec2 projected(float angle,float r) {
    float x=cos(angle)*r;
    return vec2(x, .29*sin(angle)*r-motion.y*x);
}

void main() {
    // Each group of four mesh columns has a bar and two duplicate endpoints.
    // A connecting cell is ignored by the fragment shader (hint: bridge = 1).
    int column=int(floor(qt_MultiTexCoord0.x*999.+.5));
    int role=int(mod(float(column),4.));
    int bar=int(min(249.,float(column/4+(role==3?1:0))));
    bool right=role==1 || role==2;
    bridge=role>=2?1.:0.;
    int id, stride;
    float radius, thickness, count, lead, area, depth;
    bool inner=bar>=133;
    if(bar<68)       {id=bar;    radius=1.;   thickness=.045; count=68.; lead=.21; area=0.;   stride=53; depth=1.;}
    else if(!inner)  {id=bar-68; radius=.94;  thickness=.043; count=65.; lead=.62; area=136.; stride=49; depth=.88;}
    else if(bar<194) {id=bar-133;radius=.828; thickness=.044; count=61.; lead=.37; area=266.; stride=47; depth=.82;}
    else             {id=bar-194;radius=.766; thickness=.044; count=56.; lead=.77; area=388.; stride=43; depth=.72;}

    float travel=.5+lead+motion.x*(inner?-1./54.:1./36.)*count*2.;
    float slot=float(id)+(nearPass>.5?0.:count);
    float theta=(slot+fract(travel))*3.14159265/count;
    float identity=mod(slot-floor(travel)+count*144., count*2.);
    float march=1.-abs(2.*identity/(count*2.)-1.);
    float character=fract((identity+17.*lead)*.618033989);
    float frequency=clamp(march*55.+(character-.5)*4.,0.,55.);
    int bin=int(min(54.,frequency));
    float inputLevel=mix(band(bin),band(bin+1),frequency-float(bin));
    float detail=max(0.,inputLevel-.5*(band(bin-2)+band(bin+3)));
    float low=1.-march;
    float loud=clamp(1.19*inputLevel+.38*detail-.022,0.,1.);
    drive=clamp((loud+motion.w*(.035+.22*low*low))*mix(.64,1.23,character),0.,1.);
    float rank=mod(identity*float(stride),count*2.);
    pigmentU=(area+rank+.5)/1000.;

    // Geometry is tilted; bar extrusion remains vertical in screen space.
    float halfPitch=3.14159265/count*(inner?.306:.329);
    float end=theta+(right?-halfPitch:halfPitch)*(nearPass>.5?1.:-1.);
    float row=floor(qt_MultiTexCoord0.y*2.+.5);
    vec2 point=projected(end,radius-(row>1.5?thickness:0.));
    if(row>.5) point.y-=.014+motion.z*drive*depth;
    facet=vec2(right?1.:0.,row*.5);
    gl_Position=qt_Matrix*vec4(geometry.xy+point*geometry.zw,qt_Vertex.z,qt_Vertex.w);
}
