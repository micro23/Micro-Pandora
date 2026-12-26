#version 440
layout(location=0) in vec4 qt_Vertex;
layout(location=1) in vec2 qt_MultiTexCoord0;
layout(location=0) out vec2 sheetUV;
layout(location=1) out vec3 plumage;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 viewport; // width, height, common wingspan, bird count
    vec4 clockData; // elapsed, travel, wing phase, air
    vec4 steering; // bass, mids, wave age, strength
    vec4 trail; // previous age, strength, light background, sky
    vec4 tint0;
    vec4 tint1;
    vec4 tint2;
    vec4 tint3;
    vec4 tint4;
};

float pulse(float u, vec2 hit) {
    float dist = (abs(u) - hit.x * 1.09) / .29;
    return hit.y * max(0., 1. - hit.x) * exp(-dist * dist);
}
vec2 bankLimit(vec2 p) {
    vec2 d = max(vec2(0.), abs(p - .5) - .33);
    return p - sign(p - .5) * d*d / (.14 + d);
}

void main() {
    // Three mesh columns make a quad split on its diagonal. Both endpoints
    // collapse to a single corner, so the strips between birds have zero area.
    float col = floor(qt_MultiTexCoord0.x * (3. * viewport.w - 1.) + .5);
    float id = floor(col / 3.);
    float side = col - id * 3.;
    float row = step(.5, qt_MultiTexCoord0.y);
    vec2 uv = side < .5 ? vec2(0.) : side > 1.5 ? vec2(1.) : vec2(1. - row, row);

    // Low-discrepancy starting positions retain neighbors when the flock
    // resizes. Project a slowly rolling elliptical stream across the stage.
    vec4 seed = fract((id + 1.) * vec4(.61803399,.41421356,.73205081,.32471796));
    // Decorrelate wing and bank phases from the radial sequence so
    // the flocks never form the same visible diagonals on each turn.
    vec3 scramble = fract((id + 1.) * vec3(.1031,.1030,.0973));
    scramble += dot(scramble, scramble.yzx + 33.33);
    seed.zw = fract((scramble.xx+scramble.yz)*scramble.zy);
    float depth = 2. * seed.z - 1.;
    float t = clockData.x, air = clockData.w;
    float bass = steering.x, mid = steering.y;
    float speed = 1. + .04 * (seed.y-.5);
    float radius = sqrt(seed.y);
    float angle = 6.283185 * seed.x + clockData.y * speed + .25 * radius * sin(.41*t);
    vec2 arc = radius * vec2(cos(angle), sin(angle));
    // Successive shears preserve the projected area. Rotate the
    // cross section gently instead of collapsing it at the tight turns.
    float bank = .61 * cos(.52*t);
    float crosswind = arc.y + .24*depth*sin(bank);
    float lift = .148 + .058 * mid + .019 * sin(.71*t);
    float sweep = .61*t + .48*sin(.86*t);
    float span = .405 + .022*bass + .016*cos(.81*t);
    float sweepX = arc.x + .076*crosswind*cos(2.2*arc.y+.43*t);
    float fold = sweepX * (3.11 + .69 * mid) - sweep;
    float sn = sin(fold), cs = cos(fold);
    float kick = max(pulse(sweepX, steering.zw), .65*pulse(sweepX, trail.xy));
    float spread = .177 + .042*abs(arc.x) + .022*bass + .026*cs + .074*kick;
    float glide = seed.w * 6.283185;
    vec2 pos = vec2(.5 + .025*sin(.73*t) + span*sweepX + .006*cos(glide+.82*t),
                    .485 + .035*cos(.76*t) + lift*sn + crosswind*spread
                         + .027*cos(2.*fold+.36*t) + .035*depth + .009*sin(glide+1.31*t));
    pos = bankLimit(pos);
    pos.y = mix(pos.y, .029 + .859*pos.y, trail.w);

    // Screen-space tangent of the bank. The basis is orthonormal even on
    // a narrow phone, so pitch and depth never change the common wingspan.
    float omega = speed * (.42 + .31*bass);
    float du = -arc.y * omega;
    float df = du*(3.11 + .69*mid) - .61 - .413*cos(.86*t);
    vec2 velocity = vec2(du*span+.018*cos(.73*t),
                         lift*cs*df + arc.x*omega*spread - .027*sin(.76*t)
                         -.027*sin(2.*fold+.36*t)*(2.*df+.36));
    vec2 axis = velocity * viewport.xy;
    axis = dot(axis,axis) > .0001 ? normalize(axis) : vec2(1.,0.);
    vec2 up = vec2(-axis.y,axis.x) * (axis.x < 0. ? -1. : 1.);
    vec2 offset = (uv - .5) * viewport.z;
    gl_Position = qt_Matrix * vec4(pos*viewport.xy + axis*offset.x + up*offset.y, qt_Vertex.zw);

    float flap = sin(clockData.z + 6.283185*fract(id*.23606798) + .8*sin(glide + 2.1*t));
    float rest = max(0.,cos(glide + 1.54*t)) * (.65 - .36*air);
    float frame = floor(8.5 + 8.*flap*(1.-rest));
    float pose = floor(2. + 1.45*sin(fold + .57*depth));
    sheetUV = (vec2(frame, pose + 4.) + (.5 + 95.*uv)/96.) / vec2(17.,8.);
    float u = 8.*min(pos.x,1.-pos.x);
    vec3 lo = mix(tint0.rgb,tint1.rgb,min(1.,u));
    vec3 hi = mix(tint3.rgb,tint4.rgb,max(0.,u-3.));
    vec3 pigment = mix(mix(lo,tint2.rgb,clamp(u-1.,0.,1.)),hi,clamp(u-2.,0.,1.));
    float beam = clamp(.94 + .16*cs + .26*kick + .16*air, .63, 1.36);
    vec3 shifted = pigment * vec3(1.08,1.18,.72);
    pigment = mix(pigment,shifted,smoothstep(.5,.96,u*.25)*(1.-trail.z));
    plumage = mix(pigment * beam,vec3(1.), (.09 + .13*kick) * (1.-trail.z));
}
