#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 optics;
    vec4 music;   // energy, bass hit, phase, combined impact
    vec4 spread;  // warm/cool radii in pixels, mid and high hits
    vec4 lowerBands;
    vec4 upperBands;
    vec4 lowTravel;
    vec4 highTravel;
    vec4 lowAttack;
    vec4 highAttack;
    vec4 pigment;
};

// All distances are measured in units of the glass width, with the apex
// at the origin. The same optical construction runs on Qt and GLES.
const vec3 ice = vec3(0.47, 0.79, 1.0);
const vec3 white = vec3(1.0, 1.0, 1.0);
const float entryX = -0.2688;
const float entryY = 0.4648;
float sq(float v) { return v*v; }
float glow(float d, float r) { return 1.0 / (1.0 + sq(d/r)); }

float streak(vec2 p, vec2 a, vec2 b, float r) {
    vec2 ab = b-a;
    vec2 d = p - a - ab*clamp(dot(p-a,ab)/dot(ab,ab),0.0,1.0);
    return 1.0 / (1.0 + dot(d,d)/(r*r));
}

vec3 glint(vec2 d, float px) {
    float r2 = dot(d,d);
    float horizontal = glow(d.y,px) * glow(d.x,0.046);
    float slant = glow(d.x+0.58*d.y,1.1*px) * glow(d.y,0.025);
    return white*(1.8/(1.0+r2/sq(0.006+px))+horizontal+slant)
        + ice*0.45/(1.0+r2/0.0016);
}

// A continuous spectrum, not eight disconnected bars. Violet is the
// short-wave end. Interpolate adjacent frequency bins at every wavelength.
vec3 spectral(float u) {
    vec3 c = mix(vec3(1.,.09,.015),vec3(1.,.46,.016),smoothstep(.035,.20,u));
    c = mix(c,vec3(1.,.91,.085),smoothstep(.19,.32,u));
    c = mix(c,vec3(.075,1.,.31),smoothstep(.31,.46,u));
    c = mix(c,vec3(.02,.87,1.),smoothstep(.45,.6,u));
    c = mix(c,vec3(.035,.27,1.),smoothstep(.59,.76,u));
    return mix(c,vec3(.35,.074,1.),smoothstep(.75,.99,u));
}

float sampleBands(vec4 a, vec4 b, float band) {
    vec4 l = max(vec4(0.),1.0-abs(band-vec4(0.,1.,2.,3.)));
    vec4 h = max(vec4(0.),1.0-abs(band-vec4(4.,5.,6.,7.)));
    return dot(l,a)+dot(h,b);
}

// Blend light from adjacent rays, never their clocks. A resting neighbor
// at age 1 must not pull a freshly launched wave to the end of the fan.
float front(float band, float t) {
    float age = sampleBands(lowTravel,highTravel,band);
    float hit = sampleBands(lowAttack,highAttack,band);
    float distance = t-age;
    return hit*(1.-smoothstep(.72,1.,age))*exp2(-360.*sq(distance));
}

vec3 fan(vec2 p, float halfWidth, float halfHeight, float size, float px) {
    float x = p.x;
    float mouth = .083 + .063*music.x + .044*spread.z;
    float inside = clamp(x/0.2688,0.,1.);
    float t = max(0.,x-.2688) / max(.01,halfWidth-.2688);
    float mid = mix(entryY,.415-.235*halfHeight,t);
    float radius = (p.y > mid ? spread.x : spread.y)/size;
    float halfFan = mix(.415*mouth*inside,radius,t);

    float v = (mid-p.y)/max(2.*px,halfFan);
    if (abs(v) > 1.9 && x > .42) return vec3(0.);
    float u = clamp(.5+.5*v,0.,1.);
    float band = u*7.;
    float energy = min(1.,1.28*sampleBands(lowerBands,upperBands,band));
    float lo = floor(band);
    float flash = mix(front(lo,t), front(min(7.,lo+1.),t), fract(band));
    float end = .78+.38*energy;
    float edge = abs(v);
    float haze = glow(max(0.,edge-.88),.235);
    float core = 1.-smoothstep(.88,1.10,edge);
    float reach = 1.-smoothstep(.26+.18*energy,end,t);
    float fade = 1.-smoothstep(.97,1.08,t);
    vec3 dye = spectral(u);
    // Narrow shafts travel inside a broader, continuously lit volume.
    // Filter them at the split, where individual rays are sub-pixel.
    float fringes = sin(50.*u+.5*sin(9.*u+music.z));
    float shafts = .5+.5*cos(43.9823*u+.21*fringes);
    float filament = sq(sq(shafts))*smoothstep(4.*px,28.*px,halfFan);
    float dust = .5+.5*sin(236.*u+fringes+.34*sin(music.z+t*5.));
    float intensity = (.57+1.02*energy+1.65*flash)*(.69+.94*filament+.21*dust);
    float focus = glow(x-.2688,.09);
    vec3 emission = mix(dye,white,.07+.23*focus+.16*flash+.28*(1.-inside));
    vec3 light = emission * (core*intensity*(.29+1.35*reach) + .20*haze);
    light += dye*(.31+.51*energy)*filament*core*reach;
    light += ice*.10*glow(p.y-entryY,.050)*focus;
    // Secondary thin caustics inside the continuous spectrum.
    float edgeLight = glow(abs(v)-.82,.022) + .64*glow(v+.34,.028);
    light += dye * core * (.29+1.15*flash) * edgeLight;
    return light * fade * smoothstep(-.01,.005,x);
}

// Signed distances to the cut faces. A second, offset triangle forms the
// back surface, seen through the glass and through its narrow right facet.
vec3 glass(vec2 p, float px, vec3 tint, out float coverage) {
    vec2 q = p-vec2(.086,.058);
    float left = .866*p.x+.5*p.y;
    float right = -.866*p.x+.5*p.y;
    float foot = .83-p.y;
    float d = min(min(left,right),foot);
    float rear = min(.5*q.y-.866*abs(q.x),.83-q.y);
    float side = min(min(.5*q.y-.866*q.x, .866*p.x-.5*p.y),
                     min(p.y-.663*p.x,.83-.018*(p.x-.48)-p.y));
    float face = smoothstep(-px,px,d);
    float facet = smoothstep(-px,px,side);
    float edge = max(face,facet);
    float prismSeam = .866*p.x-.5*p.y;
    coverage = edge*.78;
    // Separate the wavelengths very slightly as soon as they enter the
    // glass. A bright white core remains visible until the wider split.
    float pathLength = clamp((p.x-entryX)/-entryX,0.,1.);
    float fringe = (p.y-entryY)/(.002+.013*pathLength+px);
    float ripple = .5+.5*sin(music.z*.7+4.2*p.y-2.1*p.x);
    float bevel = min(left*.82,right);
    float gleam = glow(p.y-.25+.10*ripple,.093)+.63*glow(p.y-.73,.06);
    vec3 c = (vec3(.008,.023,.048)+tint*.021)*face;
    c += facet*(ice*(.027+.12*glow(side,.012))+.13*tint*gleam);
    c += face*(ice*(.043*glow(right,.082)+.036*glow(d,.098))+
               tint*(.11*glow(p.x+.68*p.y-.12,.045)+.06*glow(p.x-.91*p.y+.06,.029)));
    // Specular ribbons on the shallow bevels and the rear cut.
    c += edge*(ice*.25*glow(rear,.003+px)+tint*.18*glow(rear,.024));
    float blade = smoothstep(.0,.010,left)*(1.-smoothstep(.030,.033,left));
    float cut = smoothstep(.31,.82,p.y)*glow(p.x+.41,.039);
    c += face * blade * (ice*(.045+.135*gleam)+vec3(.035,.13,.20)*cut);
    c += face*(.047+.21*gleam)*ice*glow(bevel-.019,.006);
    c += face*(.063+.39*gleam)*ice*glow(bevel-.030,.00085+px*.42);
    c += ice*(.14+.24*gleam)*glow(d,.006);
    c += white*(.71+1.52*gleam)*glow(d,.00065+px*.65);
    c += facet*(.53*ice+.17*white)*glow(side,.001+px);
    c += face*(.33*ice*glow(foot-.018,.008)+.64*white*glow(foot-.026,.001+px*.58));
    c += face*.36*pathLength*(1.-smoothstep(-.007,.005,p.x))*glow(fringe,1.)*
         spectral(clamp(.5-.5*fringe,0.,1.));
    // Secondary paths reflect from the right surface down onto the foot.
    float k = clamp((p.y-entryY)/(.83-entryY),0.,1.);
    float path = .269-.21*k;
    float w = .032+.092*k;
    float rel = (p.x-path)/w;
    c += face*smoothstep(0.,.04,k)*glow(rel,1.)*(.022+(.17+.38*music.y)*k*k)*spectral(.5-rel*.48);
    c += face*tint*(.12*glow(left-.048,.024)+.19*glow(right-.054,.013))*gleam;
    // Triangular chamfers on the polished corners catch small spectral flecks.
    vec2 f = vec2(abs(p.x),p.y);
    float corner = smoothstep(.32,.44,f.x)*smoothstep(.63,.825,f.y);
    float cutLine = f.y+.57*f.x-1.048;
    c += face*corner*(ice*.20+white*.72*glow(cutLine,.002+px));
    c += facet*(.12+.34*gleam)*glow(prismSeam-.024,.024)*vec3(.12,.52,.96);
    c += facet*glow(p.y-.79,.031)*spectral(clamp(.5+(p.y-.798)*22.,0.,1.))*.88;
    c += face*ice*.44*streak(p,vec2(-.478,.828),vec2(-.33,.784),.001+px);
    c += face*ice*.36*streak(p,vec2(-.45,.778),vec2(-.397,.83),.001+px);
    c += face*ice*.27*streak(p,vec2(.478,.828),vec2(.377,.80),.001+px);
    // Each wall returns a different slice of the spectrum. Intersections
    // use the same face distances as the silhouette to avoid floating edges.
    float bevelDepth = min(left,right);
    float bevelMask = face * (1.-smoothstep(.052,.062,bevelDepth));
    float facets = fract(p.y*4.65 + .57*sign(p.x) + bevelDepth*9.5);
    float innerCut = min(abs(left-.077), abs(right-.07));
    float sweep = abs(p.x + p.y*.76 - .19);
    c += face * (ice*.20*glow(innerCut,.002+px)+white*.15*glow(sweep,.004+px));
    float caustic = glow(p.y + .42*p.x-.36,.067);
    c += face * caustic * spectral(.48+(p.y + .42*p.x-.36)*6.0)*.27;
    float ghost = p.x+.22-.36*(p.y-.46);
    c += face * ice * (.26*glow(ghost,.007)+.085*glow(ghost,.031));
    float prismHue = clamp(.51 + 7.*(bevelDepth-.03) + .36*(facets-.5),0.,1.);
    vec3 dispersion = spectral(prismHue);
    float internal = glow(bevelDepth - .055,px*.69+.0012);
    float cuts = glow(facets-.15,.084)+.46*glow(facets-.86,.032);
    c += bevelMask * (ice*.053 + (white*.91+.51*dispersion)*cuts*(.45+gleam) + .10*dispersion);
    c += bevelMask * (white*.45+.31*dispersion)*glow(facets-.50,.016);
    c += face * (ice*.34+.66*white*gleam) * internal;
    c += facet * (.33*white+.39*dispersion) * glow(p.y+.85*p.x-.94,.034);
    float under = glow(foot-.046,.0018+px);
    c += face * under * (ice*.36+white*.40*gleam);
    // Second internal reflection meets the bottom face at the caustic.
    float bounce = p.x+.269*(1.-k);
    c += face * k * spectral(clamp(.5-5.*bounce,0.,1.)) * glow(bounce,.054) * .39;
    c += face * k * k * spectral(clamp(.5-4.*rel,0.,1.)) * glow(rel,.56) * .51;
    c += glint(p,px)*1.15 + glint(p-vec2(-.478,.83),px)*.75 + glint(p-vec2(.48,.83),px)*.84;
    return c;
}

vec3 reflection(vec2 p, float px, vec3 tint) {
    float depth = max(0.,p.y-.83);
    float u = p.x+.15*depth;
    float x = u/(1.+.72*depth);
    float fade = (1.-smoothstep(.03,.45,depth))*smoothstep(.815,.835,p.y)*(1.-smoothstep(.49,.747,abs(x)));
    float edge = abs(x)-.48+.59*depth;
    float blur = .003+depth*.065+px;
    float caustic = .469 - .88*depth + .011*sin(28.*depth+.9*music.z);
    vec3 reflected = ice*(.42*glow(edge,blur)+.16*glow(edge+.03,blur*2.));
    reflected += tint*(.22*glow(x+.26,.08)+.16*glow(x-.34,.075));
    reflected += spectral(clamp(.50-(x-caustic)*3.65,0.,1.))*glow(x-caustic,.077+depth*.31)*(.51+.30*music.x);
    reflected += ice*(.22*glow(depth,.024)+.28*glow(depth,.005))*glow(u,.418);
    float shimmer = .92+.06*sin(119.*depth+3.*sin(x*27.)+music.z);
    float reflectedWall = abs(p.x) - .48 + .63*depth;
    float nearEdge = glow(reflectedWall, .003+px+depth*.025);
    float insideEdge = glow(reflectedWall+.056,.003+px+depth*.066);
    float ghost = glow(reflectedWall+.025,.018+depth*.04);
    reflected += ice*(1.40*nearEdge+.95*insideEdge+.42*ghost);
    reflected += spectral(.49-3.6*x) * glow(x-.02,.09+depth*.21) * (.40+.31*music.x);
    reflected += tint*.54*glow(depth,.007)*glow(x,.65);
    return reflected * fade * (.82+.32*music.x+.90*music.y)*shimmer;
}

void main() {
    float size = max(1.,optics.z);
    float px = max(.00045,.63/size);
    vec2 halfView = .5*optics.xy/size;
    float room = optics.w/size;
    vec2 p = (qt_TexCoord0*2.-1.)*(halfView+vec2(0.,room))+vec2(0.,.415);
    vec3 tint = mix(ice,pigment.rgb,.36);
    vec3 light = vec3(0.);
    float surface = 0.;
    if (abs(p.x)<.98 && p.y>-.23 && p.y<1.32) {
        // Below the feet only the return path is visible. The atmosphere
        // above the apex needs a small glint instead of every glass facet.
        if (p.y>=-.012 && p.y<.846 && abs(p.x)<.15+.64*p.y) {
            light += glass(p,px,tint,surface);
            float gleam = glow(p.y-.47*p.x-.33,.021+px);
            float cut = glow(abs(p.x)-.58*p.y+.037,.025);
            light += mix(white,ice,.38)*cut*gleam*(.39+.80*music.y);
            // Start separating the transmitted ray at the first interface.
            float travel = clamp((p.x-entryX)/(-entryX),0.,1.);
            float inside = 4.*travel*(1.-travel);
            float spectrum = (p.y-entryY)/(.017+.041*travel);
            light += inside*glow(spectrum,.45)*spectral(.5+.55*spectrum)*.41;
        } else if (p.y<.12) {
            light += glint(p,px)*(1.15+1.65*spread.w);
        }
        if (p.y>.815) {
            float floorHeight = max(.003,halfView.y+room-.415);
            float depth = p.y-.83;
            float falloff = 1.-smoothstep(.38,1.01,depth/min(.39,floorHeight));
            // Dispersion sweeps outwards across the floor where the
            // secondary ray leaves the lower bevel.
            float band = p.x - .49 - depth*1.66;
            float spreadRay = glow(band,.058+.62*max(depth,0.));
            vec3 color = spectral(clamp(.46+band*3.2,0.,1.));
            float streak = glow(depth,.003+px)*glow(p.x,.55)*(1.-smoothstep(.46,.76,abs(p.x)));
            light += (reflection(p,px,tint)*1.26+ice*(.86+.85*music.y)*streak+
                      .39*color*spreadRay*(1.-smoothstep(.63,.975,abs(p.x))))*falloff;
        }
    }
    if (p.x<.01) {
        float t = clamp((entryX-p.x)/max(.01,halfView.x+entryX),0.,1.);
        float dist = p.y-entryY-t*.43*halfView.y;
        float packet = music.w*glow(t-.22,.26);
        float r = .0013+.84*px+.0013*music.x+.0035*music.w;
        float wave = (.92+.42*music.x+1.45*packet)*(1.-smoothstep(.82,1.,t));
        light += (white*glow(dist,r)*1.72 + ice*(.39*glow(dist,r*3.)+.12*glow(dist,r*12.)))*
                 wave*(1.-smoothstep(-.008,.01,p.x));
        vec2 hit = p-vec2(entryX,entryY);
        light += glint(hit,px)*(2.21+1.04*spread.z);
        light += white * (glow(length(hit),.013)*2.42 +
                         .74*glow(hit.x-.53*hit.y,.002+px)*glow(hit.y,.041));
    }
    if (p.x>-.01) light += fan(p,halfView.x,halfView.y,size,px);
    light += glint(p-vec2(0.,entryY),px)*(.25+.63*music.y);
    light += glint(p-vec2(.269,entryY),px)*(.37+1.25*music.w);
    float border = min(qt_TexCoord0.y,1.-qt_TexCoord0.y);
    vec3 rgb = (1.-exp2(-1.46*light))*smoothstep(0.,.035,border);
    fragColor = vec4(rgb,max(surface,max(rgb.r,max(rgb.g,rgb.b))))*qt_Opacity;
}
