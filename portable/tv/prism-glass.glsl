// Appended to the shared optical functions by bake_prism.py. A color-neutral
// plate leaves the album tint and moving light to the live renderer.
void main() {
    vec2 p = (qt_TexCoord0 - .5)*1.4 + vec2(0., .515);
    float px = .00098;
    float coverage;
    vec3 tint = vec3(.51, .77, 1.);
    vec3 c = glass(p, px, tint, coverage);
    // Separate the polished edge from the inner bevel. The brightest cut
    // is by the entrance, followed by the glancing light at the foot.
    float glancing = glow(p.y-.11-.33*p.x,.078)+.82*glow(p.y-.74+.11*p.x,.075);
    c *= vec3(.78,.88,.99)*(.76+.51*glancing);
    c += glint(p-vec2(entryX,entryY),px)*1.97;
    c += glint(p-vec2(.269,entryY),px)*.15;
    if (p.y > .815) {
        float depth = max(0.,p.y-.83);
        vec2 floorPoint = p + vec2(.53*depth,-.13*depth);
        vec3 bounce = reflection(floorPoint,px,tint);
        c += bounce*vec3(.83,1.05,1.19)*(.79+.32*glow(depth-.15,.05));
        coverage = max(coverage,glow(depth,.012)*glow(p.x,.43)*.65);
    }
    float air = glow(p.x+.40-.12*p.y,.048)+.38*glow(p.x+.28-.12*p.y,.03);
    c += vec3(.001,.012,.027)*air*(1.-smoothstep(.1,.59,p.y));
    vec3 rgb = (1.-exp2(-1.46*c))*(1.-smoothstep(.58,.70,abs(p.x)));
    fragColor = vec4(rgb,max(coverage,max(rgb.r,max(rgb.g,rgb.b))));
}
