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
  float litEdge=smoothstep(-.35,.65,dot(normalize(p+vec2(.0001)),vec2(-.64,.77)));
  float area=clamp(.5+.30*p.x+.16*p.y+.020*sin(p.y*13.+p.x*4.),0.,1.);
  vec3 mineral=texture(paletteStrip,vec2(area,.875)).rgb+vec3(.025);
  // Blue atmospheric scattering is strongest at a grazing angle.
  // Keep the album hue in the illuminated cloud tops.
  mineral=mix(mineral,vec3(.045,.39,.78),.51);
  vec3 rimTone=mix(mineral,vec3(.37,.88,1.),.74);
  vec3 cloud=texture(uAtmosphere,materialUV).rgb;
  // A shallow second cloud deck breaks up the dark side. Both
  // maps rotate with the surface, so the highlights cannot slide over it.
  vec2 gustUV = materialUV;
  gustUV.x = fract(gustUV.x+.29+.06*sin(gustUV.y*23.));
  gustUV.y = .50+.29*sin(10.*gustUV.y+.19*cloud.r);
  float gust = texture(uAtmosphere,gustUV).g;
  float day=clamp(dot(n,vec3(-.66,.55,.51)),0.,1.);
  float ember=clamp(dot(n,vec3(.30,-.35,.15)),0.,1.);
  float shoulder=(1.-n.z)*(1.-n.z);
  float atlas=mix(dot(cloud,vec3(.299,.587,.114)),gust,.18);
  float streak=smoothstep(.38,.76,atlas);
  atlas=clamp((atlas-.45)*1.58+.45,0.,1.);
  // A second narrow atmospheric layer traces the day/night boundary.
  float glancing=shoulder*shoulder;
  float scatter=glancing*(.28+.47*litEdge+.29*ember);
  vec3 cloudTone=mix(mineral,mix(mineral,vec3(1.),.34),streak*.57);
  vec3 lit=cloudTone*(.13+1.24*atlas)*(.19+day*1.12);
  vec3 dusk=mineral*(.02+.20*atlas)+rimTone*(.01+.12*ember+.24*smoothstep(.36,.78,gust));
  vec3 body=mix(dusk,lit,smoothstep(.00,.60,day))+mineral*ember*.095;
  body+=rimTone*shoulder*(.78+.88*litEdge+.15*sphereGeometry.w)+scatter*vec3(.38,.76,1.);
  float coverage = smoothstep(0.,max(.11,1.12 * fwidth(n.z)), n.z);
  fragColor = vec4(body * coverage, coverage) * qt_Opacity;
}
