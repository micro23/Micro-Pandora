#version 440
layout(location=0) in vec2 materialUV;
layout(location=1) in vec3 cameraNormal;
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
  // Source: TV 1.4.38 saturn-globe.frag. The 3D mesh supplies its
  // sphere normal and rotated atlas UV; retain TV's fixed camera light,
  // broad spiral storm colors and contrast rather than adding painted lines.
  vec2 p = n.xy * (.935 + .024 * sphereGeometry.w);
  float area=clamp(.5+.30*p.x+.16*p.y+.020*sin(p.y*13.+p.x*4.),0.,1.);
  vec3 mineral=texture(paletteStrip,vec2(area,.875)).rgb+vec3(.025);
  vec3 rimTone=mix(mineral,vec3(.52,.95,1.),.56);
  vec3 cloud=texture(uAtmosphere,materialUV).rgb;
  float day=clamp(dot(n,vec3(-.66,.55,.51)),0.,1.);
  float ember=clamp(dot(n,vec3(.30,-.35,.15)),0.,1.);
  float shoulder=(1.-n.z)*(1.-n.z);
  float atlas=dot(cloud,vec3(.299,.587,.114));
  float streak=smoothstep(.31,.79,atlas);
  vec3 cloudTone=mix(mineral,mix(mineral,vec3(1.),.34),streak*.57);
  vec3 lit=cloudTone*(.24+.91*atlas)*(.28+day*1.02);
  vec3 dusk=mineral*(.075+.19*atlas)+rimTone*(.036+.11*ember);
  vec3 body=mix(dusk,lit,smoothstep(.05,.70,day))+mineral*ember*.095;
  float litEdge=smoothstep(-.35,.65,dot(normalize(p+vec2(.0001)),vec2(-.64,.77)));
  body+=rimTone*shoulder*(.30+.74*litEdge+.15*sphereGeometry.w);
  float coverage = smoothstep(0.,max(.11,1.12 * fwidth(n.z)), n.z);
  fragColor = vec4(body * coverage, coverage) * qt_Opacity;
}
