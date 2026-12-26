#version 300 es
precision highp float;
in vec2 qt_TexCoord0;
out vec4 fragColor;
uniform sampler2D paletteStrip,noiseMap,dustMap,cloudMap;
uniform vec2 fieldSize;
uniform vec4 geom;          // title center, protected title width, free height, center
uniform vec4 motion;        // playback clock, bass, mids, highs (smoothed audio)
uniform vec4 nebulaAttacks;  // kick, vocal, treble accent, travelling beat age
uniform vec4 lowerBands,upperBands;
uniform float playing,immersive,qt_Opacity;
#ifdef NEBULA_FULLSCREEN
uniform highp sampler2D nebulaColumns;
uniform int viewportX;
#endif

float lattice(vec2 p) {
    vec2 f=fract(p);
    return texture(noiseMap,(floor(p)+f*f*(3.-2.*f)+.5)/256.).a;
}
float band(int i) { return i<4 ? lowerBands[i] : upperBands[i-4]; }
float audioAt(float u) {
    float n=clamp(u,0.,.9999)*7.;
    int i=int(n);
    float f=fract(n);
    return mix(band(i),band(i+1),f*f*(3.-2.*f));
}
float blade(float d,float width,float spread) {
    return exp(-abs(d)/(width+spread));
}

// These signals depend only on the native pixel column. Fullscreen evaluates
// them in a one-row pass; the embedded shader retains the same equations.
vec2 columnShape(float u) {
    float low=clamp(motion.y,0.,1.)*playing;
    float kick=clamp(nebulaAttacks.x,0.,1.)*playing;
    float phase=motion.x*.21;
    float x=u-.5;
    float note=min(1.,audioAt(u)*1.48)*playing;
    float beatAge=clamp(nebulaAttacks.w,0.,1.);
    float radius=.04+.49*beatAge;
    float waveOffset=(abs(x)-radius)/.118;
    float pressure=kick*(1.-beatAge)*exp(-waveOffset*waveOffset);
    float crest=.345+.09*sin(13.6*x-phase*.67)+.051*cos(28.*x+phase*.44)
                +.019*sin(56.*x-phase*.38)+.145*low+.235*note+.122*pressure;
    return vec2(note,crest);
}

#ifdef NEBULA_COLUMN_PASS
void main() {
    // Exact 16-bit packing into core GLES3 RGBA8. Crest's possible maximum
    // is just above 1, so use its [0,2] range, not the note's [0,1] range.
    vec2 v=columnShape(qt_TexCoord0.x)*vec2(1.,.5);
    uvec2 p=uvec2(round(clamp(v,0.,1.)*65535.));
    fragColor=vec4(p.x>>8,p.x&255u,p.y>>8,p.y&255u)/255.;
}
#else
void main() {
    float u=qt_TexCoord0.x;
    vec2 pos=qt_TexCoord0*fieldSize;
    float low=clamp(motion.y,0.,1.)*playing;
    float mid=clamp(motion.z,0.,1.)*playing;
    float highs=clamp(motion.w,0.,1.)*playing;
    float kick=clamp(nebulaAttacks.x,0.,1.)*playing;
    float phase=motion.x*.21;
    float x=u-.5;
#ifdef NEBULA_FULLSCREEN
    float y=(fieldSize.y-pos.y)/max(1.,fieldSize.y*.92);
#else
    float protected=geom.y>0. ? 1.-smoothstep(geom.y*.25,geom.y*.74+1.,abs(pos.x-geom.x)) : 0.;
    float panelHeight=mix(min(fieldSize.y*.76,geom.z*1.76),geom.z*1.21,protected);
    float y=(fieldSize.y-pos.y)/max(1.,mix(panelHeight,fieldSize.y*.92,immersive));
#endif
    float frame=smoothstep(.008,.095,min(u,1.-u))*smoothstep(.01,.14,y)*
                (1.-smoothstep(.84,1.06,y));
    if(frame<.001) { fragColor=vec4(0.); return; }

#ifdef NEBULA_FULLSCREEN
    vec4 coefficients=texelFetch(nebulaColumns,ivec2(int(gl_FragCoord.x)-viewportX,0),0);
    vec2 shape=(coefficients.rb*256.+coefficients.ga)*(255./65535.)*vec2(1.,2.);
#else
    vec2 shape=columnShape(u);
#endif
    float note=shape.x,crest=shape.y;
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
    float plumes=.52+.48*sin(25.*x+phase*.46+flow.y*2.);
    plumes*=plumes*plumes;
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
    float painted=texture(cloudMap,clamp(cloudUV,0.,1.)).r;
    float material=painted*(.78+.37*roll)*exp(-abs(delta-.037)/.535);
    float power=clamp(.80*note+.55*kick+.20*low,0.,1.);
    float mass=(veil*.64+top*.32+wisps*.31+under*.30+material*1.08)*(.84+.25*power);
    // A fine traveling core on the existing silk ridge. Squaring silk
    // keeps its width tied to pixel coverage without another exponential.
    float spine=silk*silk*smoothstep(.39,.83,rag);
    float hot=(silk*.20+nearby*.29+top*.30+wisps*.38+grains*.92+material*material*.83)
              *(.46+.91*power)+spine*(.13+.37*power);

    // Blurred CDF row: the cloud blends the actual cover colors in soft layers
    // rather than drawing the hard assignments intended for discrete bars.
    float hue=clamp(1.-abs(2.*(u+.053*flow.x+.031*(roll-.5))-1.),0.,1.);
    vec3 pigment=texture(paletteStrip,vec2(hue,.875)).rgb;
    vec3 crestTone=texture(paletteStrip,vec2(clamp(hue+.16+.19*(roll-.5),0.,1.),.875)).rgb;
    pigment=mix(pigment,vec3(.20,.22,.26),.055);
    // Retain saturated wisps on dark covers and keep crest detail on white.
    float peak=max(pigment.r,max(pigment.g,pigment.b));
    // Keep the soft cover ramp through the cloud, with a scattering floor
    // for near-black records and a more pronounced cool outer veil.
    vec3 smoke=max(vec3(0.),pigment*1.38-.38*peak)*(1.11+.47*(1.-peak))+vec3(.012,.056,.133)*(1.-peak);
    // Let a green accent cut through the white-hot core and keep
    // the dark teal in the outer cloud visible at viewing distance.
    vec3 edge=mix(crestTone,smoke,.42);
    smoke+=vec3(.0,.36,.19)*max(.0,pigment.b-pigment.r);
    edge=max(vec3(.0),edge*1.62-.62*max(edge.g,max(edge.b,edge.r)));
    vec3 light=mix(edge,vec3(.82,.96,1.),.19+.27*power);
    // Split a few filaments away from the core using the existing eddies.
    // Their paths cross in the gaps between plumes. No extra texture reads.
    float fork=(delta-.058-.25*(rag-.44)-.13*flow.x)/(.012+aa);
    float branch=(delta+.12+.32*(roll-.41)+.14*flow.y)/(.018+aa);
    float tracer=nearby*nearby*(.61+.71*dust)+top*top*.44;
    float strands=(.18+.65*coil)/(1.+fork*fork)+(.29+.42*rag)/(1.+branch*branch);
    hot=hot*.82+tracer*(.24+.50*power);
    mass+=strands*(.18+.23*mid);
    hot+=strands*(.20+.38*highs);
    float visibility=frame*mix(.41,1.,playing);
    vec3 rgb=smoke*mass+light*hot;
    // Roll off highlights on pale covers before white can erase the filaments.
    rgb=rgb/(1.+.78*max(0.,max(rgb.r,max(rgb.g,rgb.b))-.54));
    // Retain the fine, brighter thread along the crest after tone mapping.
    rgb=mix(rgb,vec3(.89,.97,1.),min(.67,.28*spine+.13*silk*silk));
    float alpha=min(1.,mass+hot);
    fragColor=vec4(min(rgb,vec3(alpha)),alpha)*visibility*qt_Opacity;
}
#endif
