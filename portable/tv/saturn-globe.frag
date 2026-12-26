#version 300 es
precision mediump float;
in vec2 localUV;
out vec4 color;
uniform sampler2D uAtmosphere;
uniform vec4 uDrive;
uniform float uPixel;
uniform highp vec2 globeSpin;
uniform sampler2D paletteStrip;
uniform vec4 uOrbitGlow;
void main(){
  vec2 p=localUV*1.22;
  float distance=length(p);
  float beat=uDrive.y;
  float radius=.935 + .024*beat;
  float edgeWidth=max(uPixel,1.14*fwidth(distance));
  float litEdge=smoothstep(-.35,.65,dot(normalize(p+vec2(.0001)), vec2(-.64,.77)));
  float halo=exp(-abs(distance-radius)*27.)*(.27+.44*litEdge+.10*beat);
  float area=clamp(.5+.30*p.x+.16*p.y+.020*sin(p.y*13.+p.x*4.),0.,1.);
  vec3 mineral=texture(paletteStrip,vec2(area,.875)).rgb+vec3(.025);
  bool cover=uOrbitGlow.a>0.;
  vec3 rimTone=cover ? uOrbitGlow.rgb : mix(mineral,vec3(.25,.77,1.),.68);
  if (distance > radius+edgeWidth) {
    vec3 rim=rimTone*halo;
    color=vec4(rim,halo);
    return;
  }
  vec2 v=p/radius;
  float z=sqrt(max(0.,1.-dot(v,v)));
  vec3 n=vec3(v,z);
  // Spin only the spherical surface chart around its tilted axis. The
  // original fixed light, silhouette and audio-driven rings do not rotate.
  // Camera-space lighting stays on n. Only the atlas normal rolls
  // about the tilted local X axis at the center of this 3D sphere.
  vec3 local = vec3(.923879533*n.x+.382683432*n.y, .923879533*n.y-.382683432*n.x, n.z);
  vec3 surface = vec3(local.x, globeSpin.x*local.y+globeSpin.y*local.z,
                               globeSpin.x*local.z-globeSpin.y*local.y);
  float longitude = atan(surface.x, surface.z + 1e-7);
  float latitude = asin(clamp(surface.y,-1.,1.));
  float u = .50 + longitude*.159154943;
  vec2 uv = vec2(fract(u),.5-latitude*.318309886);
  vec3 cloud=texture(uAtmosphere,uv).rgb;
  float day=clamp(dot(n,vec3(-.66,.55,.51)),0.,1.);
  float ember=clamp(dot(n,vec3(.30,-.35,.15)),0.,1.);
  float shoulder=(1.-z)*(1.-z);
  // The texture supplies the storm shapes and fine contrast, not a fixed color.
  float atlas=dot(cloud,vec3(.299,.587,.114));
  float streak=smoothstep(.31,.79,atlas);
  vec3 shadow=mix(mineral,cover ? rimTone*.30 : vec3(.047,.23,.42),.31);
  vec3 highlight=cover ? mix(rimTone,vec3(1.),.82) : vec3(.82,.97,1.);
  vec3 cloudTone=mix(shadow,highlight,streak*streak*.62);
  vec3 lit=cloudTone*(.22+1.22*atlas)*(.28+day*1.15);
  vec3 dusk=mineral*(.075+.19*atlas)+rimTone*(.036+.11*ember);
  vec3 base=mix(dusk,lit,smoothstep(.05,.70,day))+mineral*ember*.095;
  base+=rimTone*shoulder*(.46+.96*litEdge+.21*beat);
  // Grazing light follows the limb. Keep the nightside dark enough for
  // the moving cloud bands to remain visible through the lower rim.
  base+=rimTone*shoulder*shoulder*(.40+.63*litEdge);
  float opaque=1.-smoothstep(radius-edgeWidth,radius+edgeWidth,distance);
  color=vec4(base*opaque+rimTone*halo*(1.-opaque),opaque+halo*(1.-opaque));
}
