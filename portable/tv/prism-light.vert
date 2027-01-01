#version 300 es
// Sweep a mesh in wavelength/distance space. Cost depends on the number of
// audio bands and moving light fronts, not the number of fullscreen pixels.
uniform vec4 optics, music, spread;
uniform vec4 lowerBands, upperBands, lowTravel, highTravel, lowAttack, highAttack;
uniform bool incoming;
out mediump vec4 light;
const float entry = .4648;
float sq(float x) { return x*x; }
float glow(float d, float r) { return 1./(1.+sq(d/r)); }
float level(vec4 a, vec4 b, float i) {
    vec4 l = max(vec4(0.),1.-abs(i-vec4(0.,1.,2.,3.)));
    vec4 h = max(vec4(0.),1.-abs(i-vec4(4.,5.,6.,7.)));
    return dot(l,a)+dot(h,b);
}
float front(float band, float t) {
    float age = level(lowTravel,highTravel,band);
    return level(lowAttack,highAttack,band)*(1.-smoothstep(.72,1.,age))*exp2(-360.*sq(t-age));
}
vec3 spectral(float u) {
    vec3 c = mix(vec3(1.,.06,.005),vec3(1.,.41,.01),smoothstep(.03,.2,u));
    c = mix(c,vec3(1.,.95,.03),smoothstep(.19,.32,u));
    c = mix(c,vec3(.04,1.,.19),smoothstep(.31,.46,u));
    c = mix(c,vec3(.01,.86,1.),smoothstep(.45,.6,u));
    c = mix(c,vec3(.025,.23,1.),smoothstep(.59,.76,u));
    return mix(c,vec3(.33,.05,1.),smoothstep(.75,.99,u));
}
void main() {
    vec2 view = .5*optics.xy/optics.z;
    int col = gl_InstanceID + (gl_VertexID & 1);
    float row = float(gl_VertexID >> 1);
    vec2 p;
    vec3 c;
    if (incoming) {
        // Concentrate samples around the sub-pixel core of the white ray.
        float t = max(0.,1.-float(col)/20.);
        float v = row/16.-1.;
        float d = v*(1.2+25.*sq(v));
        float packet = music.w*glow(t-.22,.26);
        float r = .0013+.53/optics.z+.0013*music.x+.0035*music.w;
        p = vec2(col==21 ? -.25 : mix(-.2688,-view.x,t),entry+t*.43*view.y+d*r);
        c = vec3(1.72*glow(d,1.))+vec3(.47,.79,1.)*(.38*glow(d,3.)+.13*glow(d,12.));
        c *= (1.10+.39*music.x+1.25*packet)*(1.-smoothstep(.78,1.,abs(v)));
    } else {
        // Four strips inside the prism, 28 beyond the exit face. Twenty
        // samples per band plus a soft outer halo on either side.
        float t = max(0.,float(col-4)/28.);
        float inside = min(1.,float(col)/4.);
        float v = (row-84.)/70.;
        float radius = (v<0. ? spread.x : spread.y)/optics.z;
        // A narrow cone starts under the entrance flare. The exit points
        // sit on y=sqrt(3)*x, so the bend follows the angled glass face.
        float mouth = .027+.021*music.x+.018*spread.z;
        float exitX = (entry-v*mouth)*.57735;
        float halfFan = mix(mix(.0018,mouth,inside),radius,t);
        float endY = .452 - (.32+.060*music.y)*view.y;
        p = vec2(mix(mix(-.257,exitX,inside),view.x,t),mix(entry,endY,t)-v*halfFan);
        float u = clamp(.5+.5*v,0.,1.);
        float band = u*7.;
        float energy = min(1.,1.28*level(lowerBands,upperBands,band));
        float lo = floor(band);
        float flash = mix(front(lo,t),front(min(7.,lo+1.),t),fract(band));
        float striae = sin(59.*u+.65*sin(11.*u+music.z));
        float filament = sq(sq(.5+.5*cos(43.9823*u+.47*striae)));
        float thread = .5+.5*sin(183.*u+.73*striae+music.z*.6);
        filament *= smoothstep(2.,20.,halfFan*optics.z);
        float reach = 1.-smoothstep(.35+.24*energy,.99+.11*energy,t);
        float focus = glow(p.x-.2688,.09);
        float core = 1.-smoothstep(.87,1.12,abs(v));
        vec3 dye = spectral(u);
        float hueGain = .92+.26*smoothstep(.09,.42,u)-.29*smoothstep(.73,1.,u);
        vec3 emission = mix(dye,vec3(1.),.018+.13*focus+.14*flash+.76*sq(1.-inside));
        c = emission*(.57+1.02*energy+1.65*flash)*(.61+.93*filament+.23*thread)*core*(.34+1.09*reach);
        c += dye*((.14+.27*energy)*filament*core*reach+.10*(1.-smoothstep(.85,1.2,abs(v))));
        // Highlight thin interior rays without breaking the continuous fan.
        c += dye*core*(.29+.31*flash)*(glow(abs(v)-.82,.028)+.55*glow(v+.34,.023));
        c *= hueGain*(1.-smoothstep(.94,1.04,t));
        c *= .72+.28*inside;
    }
    // Keep the incident halo from ending in a vertical edge at the split.
    if (incoming && col==21) c *= .15;
    vec2 clip = (p-vec2(0.,.452))/vec2(view.x,-view.y);
    vec3 rgb = (1.-exp2(-1.46*c))*(1.-smoothstep(.9,1.,abs(clip.y)));
    light = vec4(rgb,max(rgb.r,max(rgb.g,rgb.b)));
    gl_Position = vec4(clip,0.,1.);
}
