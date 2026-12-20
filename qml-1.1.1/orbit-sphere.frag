#version 440
layout(location=0) in vec2 materialUV;
layout(location=1) in vec3 cameraNormal;
layout(location=2) in vec3 planetNormal;
layout(location=0) out vec4 fragColor;

layout(std140,binding=0) uniform buf {
  mat4 qt_Matrix;
  float qt_Opacity;
  vec4 sphereGeometry;
  vec2 globeSpin;
};
layout(binding=1) uniform sampler2D uAtmosphere;
layout(binding=2) uniform sampler2D paletteStrip;

void main() {
  vec3 n = normalize(cameraNormal);
  if (n.z <= 0.) discard;
  vec3 local = normalize(planetNormal);
  vec3 cloud = texture(uAtmosphere, materialUV).rgb;
  float atlas = dot(cloud, vec3(.299,.587,.114));
  float band = smoothstep(.31,.79,atlas);
  // Geography and pigment are constant in planetary space. Light stays
  // in view space, so land rolls under it rather than spinning the light.
  float hue = clamp(.48 + .28 * local.x + .17 * local.y + .055 * sin(local.z * 7.), 0., 1.);
  vec3 mineral = texture(paletteStrip, vec2(hue,.5)).rgb + vec3(.025);
  float day = clamp(dot(n, normalize(vec3(-.66,.55,.51))), 0., 1.);
  float dusk = .17 + .83 * smoothstep(-.06,.67,day);
  float seam1 = abs(local.y + .11 * sin(materialUV.x * 12.5663706 + .45) - .14);
  float seam2 = abs(dot(local, normalize(vec3(.81,.22,.38))) + .18);
  float crest = 1. - smoothstep(.018,.071,min(seam1,seam2));
  vec3 pigment = mix(mineral, mix(mineral,vec3(1.),.34),band*.62);
  vec3 body = pigment * (.34 + .90 * atlas) * (.36 + .85 * day) * dusk;
  body += mix(mineral,vec3(.83,.91,.99),.46) * crest * (.13 + .24 * day);
  body += mix(mineral,vec3(1.),.12) * (1. - n.z) * (1. - n.z) * (.10 + .18 * day);
  float coverage = smoothstep(0.,max(.11,1.12 * fwidth(n.z)), n.z);
  fragColor = vec4(body * coverage, coverage) * qt_Opacity;
}
