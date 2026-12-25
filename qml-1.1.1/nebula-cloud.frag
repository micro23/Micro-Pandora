#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(binding = 2) uniform sampler2D noiseMap;
layout(binding = 3) uniform sampler2D dustMap;
layout(binding = 4) uniform sampler2D cloudMap;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 geom;          // titleMask title center / width, free height, target center
    vec4 motion;        // phase, bass, mids, highs
    vec4 nebulaAttacks;  // kick, vocal, treble accent, traveling beat age
    vec4 lowerBands;
    vec4 upperBands;
    float playing;
    float immersive;
};

float lattice(vec2 p) {
    vec2 f=fract(p);
    vec2 cell=mod(floor(p),256.);
    return texture(noiseMap,(cell+f*f*(3.-2.*f)+1.5)/258.).a;
}
float band(int i) { return i<4 ? lowerBands[i] : upperBands[i-4]; }
float audioAt(float u) {
    float n=clamp(u,0.,.9999)*7.;
    int i=int(n);
    float f=fract(n);
    return mix(band(i),band(i+1),f*f*(3.-2.*f));
}
float hash(vec2 p) {
    p=fract(p*vec2(123.34,456.21));
    p+=dot(p,p+45.32);
    return fract(p.x*p.y);
}
float blade(float d,float width,float spread) {
    return exp(-abs(d)/(width+spread));
}

void main() {
    float u=qt_TexCoord0.x;
    vec2 pos=qt_TexCoord0*fieldSize;
    float low=clamp(motion.y,0.,1.)*playing;
    float mid=clamp(motion.z,0.,1.)*playing;
    float highs=clamp(motion.w,0.,1.)*playing;
    float kick=clamp(nebulaAttacks.x,0.,1.)*playing;
    float phase=motion.x*.21;
    float x=u-.5;
    float note=min(1.,audioAt(u)*1.48)*playing;
    float titleMask=geom.y>0. ? 1.-smoothstep(geom.y*.25,geom.y*.74+1.,abs(pos.x-geom.x)) : 0.;
    float panelHeight=mix(min(fieldSize.y*.76,geom.z*1.76),geom.z*1.21,titleMask);
    float y=(fieldSize.y-pos.y)/max(1.,mix(panelHeight,fieldSize.y*.92,immersive));
    float frame=smoothstep(.008,.095,min(u,1.-u))*smoothstep(.01,.14,y)*
                (1.-smoothstep(.84,1.06,y));
    if(frame<.001) { fragColor=vec4(0.); return; }

    // Bass swells the entire gas bank. Individual notes lift different parts
    // of the crest, with a low-frequency pressure wave moving to the edges.
    float beatAge=clamp(nebulaAttacks.w,0.,1.);
    float radius=.04+.49*beatAge;
    float waveOffset=(abs(x)-radius)/.118;
    float pressure=kick*(1.-beatAge)*exp(-waveOffset*waveOffset);
    float crest=.345+.09*sin(13.6*x-phase*.67)+.051*cos(28.*x+phase*.44)
                +.019*sin(56.*x-phase*.38)+.145*low+.235*note+.122*pressure;
    if (immersive>.5) {
        crest=.48+.29*x+.14*sin(x*8.-phase*.48)+.055*cos(x*16.-phase*.34)
            +.07*note+.05*pressure;
    }
    float body=.62+.36*low+.22*mid;
    vec2 dxy=vec2(u*8.7,y*3.9);
    vec2 flow=vec2(lattice(dxy*.72+vec2(3.6,-phase*.43)),
                   lattice(dxy*.69+vec2(14.8,phase*.37)))-.5;
    vec2 bend=dxy+flow*1.51;
    float roll=lattice(bend*1.25+vec2(phase*.30,4.3));
    float rag=lattice(bend*2.9+vec2(8.4,-phase*.22));
    float coil=lattice(bend*5.3+vec2(34.5,phase*.09));
    float fold=.10*(roll-.5)+.043*(rag-.5)+.012*(coil-.5);
    float delta=y-crest+fold;
    float aa=clamp(fwidth(delta),.0025,.024);
    vec2 dustUV=vec2(u+.037*flow.x+.013*sin(phase*.69+y*7.),.57-delta*1.82+.09*roll);
    float dust=texture(dustMap,clamp(dustUV,0.,1.)).a;
    float column=.40+.60*smoothstep(.20,.81,roll+.27*rag);
    float plume=.52+.48*sin(25.*x+phase*.46+flow.y*2.);
    float plumes=plume*plume*plume;
    float loft=.092+.129*plumes+.115*mid+.065*note;
    float shelf=delta-loft-.056*flow.y;
    float veil=exp(-abs(delta-.017)/(body*(.10+.026*roll)))*
               (.27+.27*roll+.11*rag);
    float silk=blade(delta,.006+note*.008,aa)*(.72+.51*roll+.36*nebulaAttacks.y);
    float nearby=blade(delta-.047-.024*rag,.018+note*.016,aa)*(.29+.37*rag);
    float top=blade(shelf,.034+highs*.016,aa)*column*(.42+.58*plumes);
    float wisps=blade(shelf-.058-.041*flow.x,.027,aa)*plumes*(.21+.44*rag);
    float under=blade(delta+.073+.031*coil,.049,aa)*(.24+.31*roll);
    float grains=coil*dust*exp(-abs(delta-.010)/.145)*
                 (.096+.19*highs+.13*nebulaAttacks.z);
    vec2 cloudUV=vec2(u+.033*flow.x+.010*sin(phase*.62+y*7.),
                       .5-delta/(body*1.22)+.035*flow.y);
    float painted=texture(cloudMap,clamp(cloudUV,0.,1.)).a;
    float material=painted*(.78+.37*roll)*exp(-abs(delta-.037)/.535);
    float power=clamp(.80*note+.55*kick+.20*low,0.,1.);
    float mass=(veil*.64+top*.32+wisps*.31+under*.30+material*1.08)*(.84+.25*power);
    float spine=blade(delta,.0035+note*.003,aa*.7)*smoothstep(.48,.87,rag);
    float hot=(silk*.20+nearby*.29+top*.30+wisps*.38+grains*.92+material*material*.83)
              *(.44+.91*power)+spine*power*.28;

    // The Qt strip already mirrors the weighted cover palette outside-in.
    // Vary the sampler slightly through the vapor without folding that ramp a second time.
    float hue=clamp(u+.025*flow.x+.012*(roll-.5),0.,1.);
    vec3 pigment=texture(paletteStrip,vec2(hue,1./6.)).rgb;
    vec3 crestTone=texture(paletteStrip,vec2(hue,5./6.)).rgb;
    pigment=mix(pigment,vec3(.20,.22,.26),.055);
    // Reuse the warped noise and its derivatives for fine strands.
    // The high-frequency veil stays attached to the audio-driven crest.
    float filament=blade(delta+.079*flow.y-.047*rag,.0055,aa)*(.27+.66*coil);
    hot+=filament*(.24+.36*power)+spine*.22;
    if (immersive>.5) {
        // Fold a second current through the same advected field, reusing
        // the noise samples and keeping crossings luminous and irregular.
        float stream=y-(.52-.52*x+.14*sin(x*11.+phase*.37)+.06*mid-.055*note)
                    -.17*flow.y+.082*(rag-.5)+.027*(coil-.5);
        float turbulence=.45+.75*smoothstep(.25,.72,roll);
        float width2=clamp(fwidth(stream),.0025,.021);
        float cloud=blade(stream,.071,width2)*turbulence;
        float trace=blade(stream-.024*flow.x,.006,width2)*(.42+.58*coil);
        float knot=exp(-14.*abs(stream)-16.*abs(delta));
        mass+=cloud*.50;
        float braid=blade(stream+.056*flow.x+.041*(rag-.5),.011,width2);
        hot+=trace*(.28+.36*power)+braid*(.12+.23*rag)+cloud*.15+knot*.32;
    }
    float peak=max(.2,max(pigment.r,max(pigment.g,pigment.b)));
    vec3 smoke=pigment*mix(.95,.83/peak,.71);
    vec3 light=mix(mix(crestTone,smoke,.42),vec3(1.),.09+.35*power);
    float sparkle=0.;
    if(immersive>.5) {
        vec2 grid=pos/21.;
        vec2 cell=floor(grid);
        float seed=hash(cell);
        vec2 st=fract(grid)-vec2(.21+.58*hash(cell+12.),.22+.57*hash(cell-7.));
        float core=exp(-dot(st,st)*(570.-220.*highs));
        sparkle=core*smoothstep(.84,.995,seed)*(.07+.18*highs)*(1.-.57*min(1.,mass));
    }
    float visibility=frame*mix(.41,1.,playing);
    vec3 rgb=smoke*mass+light*(hot+sparkle);
    float alpha=min(1.,mass+hot+sparkle);
    // A chord can stack both folds, dust and the illuminated crest.
    // Compress all channels by the same amount to retain the album hue.
    float excess=max(0.,max(rgb.r,max(rgb.g,rgb.b))-.56);
    rgb*= (.56+.44*excess/(.44+excess))/(.56+excess);
    fragColor=vec4(min(rgb,vec3(alpha)),alpha)*visibility*qt_Opacity;
}
