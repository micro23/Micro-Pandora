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
    float crest;
    if (immersive>.5) {
        crest=.491+.38*x+.072*sin(x*11.-phase*.41)+.039*cos(x*18.-phase*.24)
            +.067*note+.058*pressure;
    } else {
        crest=.345+.09*sin(13.6*x-phase*.67)+.051*cos(28.*x+phase*.44)
             +.019*sin(56.*x-phase*.38)+.145*low+.235*note+.122*pressure;
    }
    // Advect each octave through a different part of the flow. Fine ridges
    // keep their own direction as a broader curl turns underneath them.
    vec2 q=vec2(u*8.4,y*mix(4.3,7.4,smoothstep(.75,1.7,fieldSize.y/max(1.,fieldSize.x))));
    vec2 wind=vec2(lattice(q*.62+vec2(3.6,-phase*.38)),
                   lattice(q*.56+vec2(14.8,phase*.27)))-.5;
    vec2 swirl=q+wind*.89;
    float eddy=lattice(swirl*1.49+vec2(phase*.25,4.3))-.5;
    float curl=lattice((q+wind*.52)*3.31+vec2(8.4,-phase*.16))-.5;
    float drift=lattice(q*7.1+wind*2.9+vec2(34.5,phase*.23))-.5;
    float grain=lattice(q*14.3+vec2(eddy,curl)*2.7+vec2(phase*.12,12.))-.5;
    // The last octave breaks up the silhouette without sharpening the entire cloud.
    float flakes=lattice(q*32.2+vec2(drift,grain)*2.25+vec2(29.,phase*.31))-.5;
    float fold=.15*wind.x+.15*eddy+.071*curl+.036*drift+.021*grain+.009*flakes;
    float d=y-crest+fold;
    float aa=clamp(fwidth(d)*.42,.001,.007);
    float power=clamp(.77*note+.48*kick+.36*low,0.,1.);
    // The illuminated strands follow the slow current. Higher octaves
    // modulate their intensity rather than closing each crest into a ring.
    float spine=y-crest+.116*wind.x+.073*eddy+.032*curl+.016*drift+.009*grain;
    float split=.23*wind.y-.054*eddy+.033*curl+.013*drift;
    float upper=d+.41*wind.x-.18*wind.y+.090*eddy-.12*curl-.026*grain;
    float lower=d-.11-.35*wind.y+.12*eddy+.060*curl;
    float core=blade(spine,.0027+.002*highs,aa);
    float vein=blade(spine+split,.0039,aa);
    float arc=blade(spine+.28*wind.x-.16*wind.y+.039*eddy,.0035,aa);
    float outskirts=smoothstep(.05,.44,abs(x));
    float taper=smoothstep(-.36,.32,.11+.61*eddy+.38*wind.y+.58*curl+.41*drift);
    float ember=core*vein+arc*max(core,vein);
    float hot=(core*(.45+.49*taper)+vein*(.68-.47*taper)+arc*.48*taper)*
              (.74+.66*power+.39*nebulaAttacks.y);
    float luminous=blade(spine-.067*drift-.016*flakes,.0035,aa);
    float dustLane=blade(upper+.123*curl-.094*grain,.012,aa);
    float smolder=blade(lower-.19*eddy+.12*curl,.012,aa);
    float wisp=blade(d+.23*wind.x-.17*wind.y+.41*eddy-.14*drift-.046*grain,.004,aa);
    hot=hot*max(.07,.73+.81*drift+.54*grain+.69*flakes)
        +luminous*(.32+.53*eddy)+.14*dustLane+.09*smolder+.17*wisp;
    float haze=blade(d,.078+.041*low,aa);
    float vapor=blade(upper,.049+.028*mid,aa);
    float mist=blade(lower,.037+.022*highs,aa);
    vec2 uv=vec2(u+.036*wind.x,.5-d/(1.+.24*low)+.07*wind.y);
    float painted=texture(cloudMap,clamp(uv,0.,1.)).a;
    float dust=texture(dustMap,clamp(vec2(u+.024*wind.y,.58-1.34*d+.12*wind.x),0.,1.)).a;
    float plume=smoothstep(-.34,.36,.51*eddy+.65*curl+.42*drift+.24*grain);
    float textureLight=.08+.84*plume+.31*grain+.41*flakes;
    float inner=1.-smoothstep(.08,.33,abs(x));
    float turbulence=.51+.37*eddy+.43*drift;
    float cloud=(.48*haze+.44*vapor+.41*mist+.37*painted+.18*dust)*max(.08,textureLight);
    cloud+=.23*dustLane*plume+.18*smolder*plume+.13*wisp;
    float spill=blade(d+split,.046,aa)*(.15+.34*turbulence);
    float body=cloud*(.73+.32*power)+spill+.10*haze;
    float feather=blade(upper-.13*eddy+.07*drift,.017,aa);
    hot+=feather*(.13+.17*nebulaAttacks.z)*plume+.25*spill;
    // A broad envelope lights the knot even when the fine filaments separate.
    float knot=inner*blade(spine-.11*wind.y,.103,aa);
    body+=knot*.19;
    hot+=knot*(.061+.12*power);
    // A strand shears off from the bright intersection and trails away
    // diagonally. A second, thinner edge gets brighter on a high attack.
    if(immersive>.5 && x>-.16) {
        float fade=smoothstep(-.16,.07,x)*(1.-smoothstep(.28,.49,x));
        float axis=.497-.58*x+.051*sin(x*19.+phase*.63)+.046*mid+.063*note;
        float path=y-axis+.115*wind.y+.061*eddy+.022*curl+.014*drift+.008*grain;
        float tributary=blade(path,.004,aa);
        float spray=blade(path+.27*wind.x-.052*curl,.006,aa);
        float fog=blade(path+.051*eddy+.069*drift+.047*grain,.066,aa);
        float sliver=blade(path+.108*wind.x+.036*eddy-.009*grain,.002,aa);
        body+=fade*(fog*max(.04,.19+.68*plume+.39*grain+.27*flakes)+.24*spray+.36*sliver);
        hot+=fade*max(.12,.81+.61*drift+.60*grain+.57*flakes)
            *(tributary*(.27+.54*taper)+spray*(.17+.25*highs)+sliver*(.22+.38*drift)+.11*fog);
        ember+=fade*tributary*(core+vein);
    }
    // Localized flares brighten only where two independent strands meet.
    float flare=blade(spine,.008,aa)*blade(split,.023,aa);
    hot+=ember*(1.84+.91*power)+flare*(.67+.39*highs);
    body*=1.-.28*inner;
    float hue=clamp(u+.043*wind.x+.021*eddy,0.,1.);
    vec3 pigment=texture(paletteStrip,vec2(hue,1./6.)).rgb;
    vec3 shine=texture(paletteStrip,vec2(hue,5./6.)).rgb;
    float peak=max(.20,max(pigment.r,max(pigment.g,pigment.b)));
    vec3 smoke=pigment*(.26+.66/peak);
    smoke=mix(smoke,vec3(.015,.32,1.),.61*outskirts);
    smoke=mix(smoke,vec3(.72,.98,.38),.51*inner*plume);
    vec3 light=mix(shine,smoke,.34);
    light=mix(light,vec3(.18,.72,1.),.45*outskirts);
    vec3 rgb=smoke*body+light*hot+vec3(.84,.98,1.)*hot*hot*.74;
    rgb+=vec3(.26,.59,1.)*vapor*(.05+.13*plume);
    rgb+=vec3(.80,.97,1.)*hot*.47*inner;
    // A pinprick, a variable core or a diffraction glint per cell.
    float sparkle=0.;
    if(immersive>.5) {
        vec2 grid=pos/13.;
        vec2 cell=floor(grid);
        float seed=hash(cell);
        if(seed>.67) {
            vec2 ray=abs(fract(grid)-.18-.64*vec2(hash(cell+12.),hash(cell-7.)));
            float size=smoothstep(.74,1.,seed);
            float star=exp(-dot(ray,ray)*(830.-597.*size-64.*highs));
            if (seed>.985) {
                float glint=exp(-min(ray.x,ray.y)*47.-max(ray.x,ray.y)*8.);
                star+=2.72*glint;
            }
            sparkle=star*(.21+1.69*size*size)*(.83+.56*highs+.21*kick);
        }
    }
    rgb+=mix(light,vec3(1.),.75)*sparkle;
    float alpha=min(1.,body+1.37*hot+sparkle);
    // One shoulder for all wavelengths keeps star halos and album hues intact.
    float excess=max(0.,max(rgb.r,max(rgb.g,rgb.b))-.65);
    rgb*= (.65+.35*excess/(.35+excess))/(.65+excess);
    fragColor=vec4(min(rgb,vec3(alpha)),alpha)*frame*mix(.41,1.,playing)*qt_Opacity;
}
