#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(binding = 1) uniform sampler2D paletteStrip;
layout(binding = 2) uniform sampler2D dustMap;
layout(std140, binding = 0) uniform Params {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 fieldSize;
    vec4 geom;       // protectedCenterPx, protectedWidthPx, centerHeightPx, targetCenterPx
    vec4 motion;     // phase, bass, midrange, treble
    float playing;
    vec4 lowerBands;
    vec4 upperBands;
};

vec4 paletteAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 1.0 / 6.0)); }
vec4 inkAt(float t) { return texture(paletteStrip, vec2(clamp(t, 0.0, 1.0), 0.5)); }

float hash21(vec2 p)
{
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

float noise(vec2 p)
{
    vec2 i = floor(p);
    vec2 f = fract(p);
    vec2 u = f * f * (3.0 - 2.0 * f);
    float a = hash21(i);
    float b = hash21(i + vec2(1.0, 0.0));
    float c = hash21(i + vec2(0.0, 1.0));
    float d = hash21(i + vec2(1.0, 1.0));
    return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p)
{
    float v = 0.0;
    float a = 0.5;
    mat2 rot = mat2(0.80, 0.60, -0.60, 0.80);
    for (int i = 0; i < 3; i++) {
        v += a * noise(p);
        p = rot * p * 2.04 + vec2(1.7, 9.2);
        a *= 0.5;
    }
    return v;
}

float bandVal(int idx)
{
    vec4 v = idx < 4 ? lowerBands : upperBands;
    int c = idx >= 4 ? idx - 4 : idx;
    return c == 0 ? v.x : c == 1 ? v.y : c == 2 ? v.z : v.w;
}

float bandAt(float t)
{
    float s = clamp(t, 0.0, 0.9999) * 7.0;
    int i0 = int(floor(s));
    int i1 = i0 + 1;
    float f = fract(s);
    return mix(bandVal(i0), bandVal(i1), f * f * (3.0 - 2.0 * f));
}

// The crest follows one broad cloud bank. Smaller folds run in parallel
// immediately above it, then drift apart into diffuse vapor.
void main()
{
    vec2 px = qt_TexCoord0 * fieldSize;
    float u = qt_TexCoord0.x;
    float cH = max(1.0, geom.z);
    float altitude = (fieldSize.y - px.y) / cH;
    float side = smoothstep(0.0, 0.09, min(u, 1.0 - u));
    float bottom = smoothstep(0.0, 0.085, altitude);
    float upper = 1.0 - smoothstep(0.91, 1.25, altitude);
    float mask = side * bottom * upper;
    if (mask < 0.001) { fragColor = vec4(0.0); return; }

    float t = motion.x * 0.15;
    float x = (px.x - geom.w) / max(fieldSize.x, 1.0) / (0.83 + 0.24 * motion.y) + 0.5;
    float crest = 0.25 + 0.16 * motion.z - 0.062 * cos((x - 0.5) * 11.7)
                + 0.065 * cos(t + 15.4 * x) + 0.038 * sin(28.0 * x - t * 0.65)
                + 0.023 * sin(47.0 * x + t * 0.47);
    float height = altitude - crest;
    // Warp a single contour field at every depth. Isolines that approach
    // one another form thin billowing knots rather than a stack of stripes.
    vec2 domain = vec2(x * 7.8, altitude * 2.65);
    vec2 flow = vec2(fbm(domain * 0.61 + vec2(t * 0.18, 2.3)),
                     fbm(domain * 0.76 + vec2(5.8, -t * 0.17))) - 0.5;
    vec2 curl = domain + 1.35 * flow;
    float billow = fbm(curl + vec2(0.21 * t, -0.12 * t));
    float eddy = fbm(curl * 2.2 + vec2(-0.17 * t, 4.3));
    float grain = noise(curl * 6.2 + 3.4 * flow);
    float d = height + 0.42 * (billow - 0.5) + 0.115 * (eddy - 0.5) + 0.021 * (grain - 0.5);
    float center = 1.0 - smoothstep(0.042, 0.205, abs(x - 0.5));
    // In the center the luminous dust follows a shallow trough. A
    // single-valued spine keeps it narrow as neighboring vapor folds turn.
    float trough = (x - 0.467 - 0.012 * sin(t * 0.3)) / 0.079;
    float spine = 0.195 + 0.16 * motion.z + 0.122 * (1.0 - exp(-trough * trough))
                + 0.018 * sin((x - 0.51) * 62.0 - t * 0.29)
                + 0.006 * sin((x - 0.49) * 109.0 + t * 0.52);
    d = mix(d, altitude - spine, 0.95 * center);
    float aa = min(0.031, max(0.0025, length(vec2(dFdx(d), dFdy(d)))));
    float dispersion = (0.64 + 0.62 * billow) * (0.84 + 0.16 * cos(x * 10.5 - t * 0.23));
    float hot = exp(-pow((x - 0.50 - 0.022 * sin(t * 0.42)) / 0.095, 2.0));
    float edgeLight = exp(-abs(d) / (aa + 0.004)) * (0.46 + 0.32 * eddy + 0.27 * hot);
    float bloom = exp(-abs(d) / mix(0.058, 0.037, center)) * (0.28 + 0.12 * billow);
    float turn = 0.022 + 0.026 * sin((x - 0.48) * 49.0 + t * 0.28);
    float curlLight = exp(-abs(d - turn) / (aa + 0.002)) * 0.29
                    * exp(-pow((x - 0.51) / 0.080, 2.0)) * (0.72 + 0.28 * eddy);
    // Two plumes rise from the same bank. Crumple these upper folds around
    // their own centers so their curls split, dissolve and rejoin the lip.
    vec2 lobes = (vec2(x) - vec2(0.28, 0.70) - 0.018 * sin(t * 0.29 + vec2(1.2, 3.7))) / vec2(0.14, 0.13);
    float shoulders = dot(exp(-lobes * lobes), vec2(1.0));
    float lift = 0.020 + 0.25 * shoulders + 0.56 * flow.y + 0.19 * (billow - 0.44);
    float farFold = d - lift - 0.22 * (eddy - 0.48) - 0.046 * (grain - 0.5);
    float vapor = fbm(curl * 1.83 + vec2(0.12 * t, 8.7));
    float islands = shoulders * smoothstep(0.25, 0.63, 0.64 * vapor + 0.36 * eddy)
                  * (0.48 + 0.65 * smoothstep(0.26, 0.68, vapor + 0.21 * (grain - 0.5)));
    float branch = farFold - 0.102 * (0.4 + shoulders) + 0.24 * (vapor - 0.48);
    float receding = (exp(-abs(farFold) / 0.027) * 0.88
                    + exp(-abs(branch) / 0.039) * 0.44
                    + exp(-abs(farFold) / 0.094) * 0.52) * islands;
    float floorFold = exp(-abs(d + 0.14 + 0.21 * flow.x) / 0.033) * (0.10 + 0.21 * islands);
    float smoke = exp(-abs(d - 0.082) / 0.19) * smoothstep(0.25, 0.80, billow * 0.64 + eddy * 0.36);
    float channel = 1.0 - 0.72 * exp(-abs(d - 0.038) / 0.020);
    float spec = bandAt(u);
    float clouds = (smoke * 0.69 + bloom * 0.49 + receding * 0.29) * channel;
    float filaments = (edgeLight + curlLight + bloom + receding + floorFold) * dispersion
                    + smoke * (0.07 + 0.08 * spec);
    vec4 base = paletteAt(u), ink = inkAt(u);
    // Only the density of the illustrated cloud is stored. Register its
    // central crest to the procedural bank, and let slow shear carry its
    // smaller tendrils along the same current. The album supplies all light.
    vec2 dustUv = vec2(u + 0.031 * flow.x + 0.012 * sin(t * 0.17 + altitude * 4.2),
                       0.65 - d * 1.64 + 0.067 * (eddy - 0.48));
    float dust = texture(dustMap, clamp(dustUv, 0.0, 1.0)).a;
    // The density mask contains fine-scale light only. Keep the luminous
    // lip narrow and let the dark lane immediately below it show through.
    dust *= smoothstep(-0.095, -0.015, d) * (1.0 - 0.40 * hot);
    vec4 light = base * (clouds * 0.74 + dust * 0.12)
               + ink * (filaments * 0.81 + dust * 0.64);

    // Two-dimensional cell coordinates anchor each star. Haze veils the
    // distant stars. Treble stretches the rare bright points vertically.
    float cellSize = clamp(cH * 0.122, 15.0, 38.0);
    vec2 starGrid = (px - vec2(geom.w, fieldSize.y)) / cellSize;
    vec2 cell = floor(starGrid);
    float seed = hash21(cell);
    vec2 offset = (vec2(hash21(cell + 17.3), hash21(cell - 7.9)) - 0.5) * 0.73;
    vec2 star = (fract(starGrid) - 0.5 - offset) * cellSize;
    star.y /= 1.0 + 0.42 * motion.w;
    float inCore = exp(-pow((u - 0.5) / 0.18, 2.0));
    float bright = smoothstep(0.72 + 0.13 * inCore, 0.99, seed) * (1.0 - 0.70 * inCore);
    float point = exp(-dot(star, star) / (0.27 + 0.43 * bright));
    float halo = exp(-dot(star, star) / 5.8) * 0.115 * bright;
    light += ink * (point + halo) * bright * (0.84 - 0.45 * smoke);
    light *= mask * mix(0.30, 1.0, playing);
    fragColor = light / max(1.0, light.a) * qt_Opacity;
}
